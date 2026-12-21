/* The real Steam behind mp_steam_api (steam_flat.h): SteamworksApi.cs in C, over the loader's mp_host. Layouts and constants
 * as in SteamFlat.cs (checked there against Steamworks.NET 2024.8.0, same SDK headers), x64 only. */
#include "steam_flat.h"
#include "mp_err.h"
#include "monocypher.h"
#include "plat.h"
#include <string.h>

#define FRIEND_FLAG_IMMEDIATE  4       /* EFriendFlags */
#define SEND_FLAGS             (8 | 32) /* k_nSteamNetworkingSend_Reliable | AutoRestartBrokenSession */
/* PF-12: Steam encrypts and authenticates every message itself (AES-GCM, keys bound to Steam-certified SteamIDs, which the
 * join proof binds too); nothing here turns that off (no k_ESteamNetworkingConfig_Unencrypted), so no second seal. */
#define RESULT_OK              1
#define RESULT_LIMIT_EXCEEDED  25
#define SEND_RATE              (1024 * 1024)   /* SteamworksApi.RaiseSendRate: the 2 MB world in about 2 s, not 8 */
#define CFG_SEND_RATE_MIN 10
#define CFG_SEND_RATE_MAX 11
#define CFG_SCOPE_GLOBAL  1
#define CFG_TYPE_INT32    1
#define IDENTITY_BYTES    136
#define MSG_DATA          0             /* SteamNetworkingMessage_t: m_pData, m_cbSize, m_conn, m_identityPeer */
#define MSG_SIZE          8
#define MSG_IDENTITY      16
#define FAILED_END_REASON 180           /* SteamNetworkingMessagesSessionFailed_t: m_info.m_eEndReason */
#define END_MISC_TIMEOUT  5003          /* k_ESteamNetConnectionEnd_Misc_Timeout */
#define JOIN_TEXT         8             /* GameRichPresenceJoinRequested_t: the friend, then char[256] */
#define JOIN_TEXT_MAX     256u
#define CB_PER_CALL       32u
#define EMPTY_SKIPS       64            /* empty messages skipped per recv call */

enum {
    F_USER, F_FRIENDS, F_APPS, F_MSGS, F_UTILS,
    F_GET_ID, F_COUNT, F_BY_INDEX, F_GAME, F_NAME, F_STATE, F_HAS, F_SET_RP, F_CLEAR_RP, F_INVITE, F_LAUNCH,
    F_SEND, F_RECV, F_ACCEPT, F_CLOSE, F_RELAY, F_CONFIG, F_RELEASE, F_ID_SET, F_ID_GET
};
static const char *const NAMES[MP_STEAM_FLAT_FNS] = {
    "SteamAPI_SteamUser_v023", "SteamAPI_SteamFriends_v018", "SteamAPI_SteamApps_v009",
    "SteamAPI_SteamNetworkingMessages_SteamAPI_v002", "SteamAPI_SteamNetworkingUtils_SteamAPI_v004",
    "SteamAPI_ISteamUser_GetSteamID", "SteamAPI_ISteamFriends_GetFriendCount", "SteamAPI_ISteamFriends_GetFriendByIndex",
    "SteamAPI_ISteamFriends_GetFriendGamePlayed", "SteamAPI_ISteamFriends_GetFriendPersonaName",
    "SteamAPI_ISteamFriends_GetFriendPersonaState", "SteamAPI_ISteamFriends_HasFriend", "SteamAPI_ISteamFriends_SetRichPresence",
    "SteamAPI_ISteamFriends_ClearRichPresence", "SteamAPI_ISteamFriends_InviteUserToGame", "SteamAPI_ISteamApps_GetLaunchCommandLine",
    "SteamAPI_ISteamNetworkingMessages_SendMessageToUser", "SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel",
    "SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser", "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser",
    "SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess", "SteamAPI_ISteamNetworkingUtils_SetConfigValue",
    "SteamAPI_SteamNetworkingMessage_t_Release", "SteamAPI_SteamNetworkingIdentity_SetSteamID64",
    "SteamAPI_SteamNetworkingIdentity_GetSteamID64",
};

/* the flat signatures (bool is one byte in Steam's C ABI) */
typedef void *(*fn_iface)(void);
typedef uint64_t (*fn_get_id)(void *);
typedef int (*fn_count)(void *, int);
typedef uint64_t (*fn_by_index)(void *, int, int);
typedef uint8_t (*fn_game)(void *, uint64_t, void *);
typedef const char *(*fn_name)(void *, uint64_t);
typedef int (*fn_state)(void *, uint64_t);
typedef uint8_t (*fn_has)(void *, uint64_t, int);
typedef uint8_t (*fn_set_rp)(void *, const char *, const char *);
typedef void (*fn_clear_rp)(void *);
typedef uint8_t (*fn_invite)(void *, uint64_t, const char *);
typedef int (*fn_launch)(void *, char *, int);
typedef int (*fn_send)(void *, const void *, const void *, uint32_t, int, int);
typedef int (*fn_recv)(void *, int, void **, int);
typedef uint8_t (*fn_session)(void *, const void *);
typedef void (*fn_relay)(void *);
typedef uint8_t (*fn_config)(void *, int, int, intptr_t, int, const void *);
typedef void (*fn_release)(void *);
typedef void (*fn_id_set)(void *, uint64_t);
typedef uint64_t (*fn_id_get)(const void *);
#define FN(f, idx, T) ((T)(f)->fn[idx])

/* 1 = steam_mu held and the interfaces there; steam_leave must follow. 0 = do not call Steam. */
static int enter(mp_steam_flat *f)
{
    if (!f->fn[F_USER] || f->ifaces < 0 || !f->host->steam_enter(f->host->ctx))
        return 0;
    if (f->ifaces == 0) {
        f->user = FN(f, F_USER, fn_iface)();
        f->friends = FN(f, F_FRIENDS, fn_iface)();
        f->apps = FN(f, F_APPS, fn_iface)();
        f->msgs = FN(f, F_MSGS, fn_iface)();
        f->utils = FN(f, F_UTILS, fn_iface)();
        if (!f->user || !f->friends || !f->apps || !f->msgs || !f->utils) {
            f->ifaces = -1;
            f->host->steam_leave(f->host->ctx);
            mp_logf(f->log, MP_LOG_ERROR, "steam: Steam gave no interface, Steam stays off");
            return 0;
        }
        f->ifaces = 1;
        FN(f, F_RELAY, fn_relay)(f->utils);
        int rate = SEND_RATE;
        for (int c = CFG_SEND_RATE_MIN; c <= CFG_SEND_RATE_MAX; c++)
            if (!FN(f, F_CONFIG, fn_config)(f->utils, c, CFG_SCOPE_GLOBAL, 0, CFG_TYPE_INT32, &rate))
                mp_logf(f->log, MP_LOG_WARN, "steam: Steam did not take the send rate setting %d", c);
    }
    return 1;
}
static void leave(mp_steam_flat *f) { f->host->steam_leave(f->host->ctx); }

static void forget(mp_steam_flat *f, uint64_t id)
{
    for (unsigned i = 0; i < f->naccepted; i++)
        if (f->accepted[i] == id) {
            f->accepted[i] = f->accepted[--f->naccepted];
            return;
        }
}

static void close_id(mp_steam_flat *f, uint64_t id)   /* under the lock */
{
    uint8_t ident[IDENTITY_BYTES];
    FN(f, F_ID_SET, fn_id_set)(ident, id);
    FN(f, F_CLOSE, fn_session)(f->msgs, ident);
    forget(f, id);
}

static void on_request(mp_steam_flat *f, const mpnet_cb *cb)
{
    if (cb->len < IDENTITY_BYTES)
        return;
    uint64_t ident[IDENTITY_BYTES / 8];   /* cb->data is only 4-aligned, the identity holds a uint64 */
    memcpy(ident, cb->data, IDENTITY_BYTES);
    uint64_t id = FN(f, F_ID_GET, fn_id_get)(ident);
    int known = 0;
    for (unsigned i = 0; i < f->naccepted; i++)
        known |= f->accepted[i] == id;
    int is_friend = id && !f->closing && FN(f, F_HAS, fn_has)(f->friends, id, FRIEND_FLAG_IMMEDIATE);
    if (is_friend && (known || f->naccepted < MP_STEAM_FLAT_ACCEPTED)) {
        if (!known)
            f->accepted[f->naccepted++] = id;
        FN(f, F_ACCEPT, fn_session)(f->msgs, ident);
        return;
    }
    FN(f, F_CLOSE, fn_session)(f->msgs, ident);   /* closed, not left to lapse: a pending request is a session too at Shutdown */
    mp_logf(f->log, MP_LOG_INFO, "steam: closed a session request%s",
            f->closing ? " (stopping)" : is_friend ? " (too many open)" : " from someone who is not a Steam friend");
}

static void on_join(mp_steam_flat *f, const mpnet_cb *cb)
{
    if (cb->len <= JOIN_TEXT || f->njoin == MP_STEAM_FLAT_JOINS)
        return;
    uint32_t room = cb->len - JOIN_TEXT < JOIN_TEXT_MAX ? cb->len - JOIN_TEXT : JOIN_TEXT_MAX, n = 0;
    while (n < room && cb->data[JOIN_TEXT + n])
        n++;
    if (n > MP_INVITE_MAX_CHARS)
        return;   /* longer than any connect string of ours (SteamInvite.MaxChars) */
    memcpy(&f->join_from[f->njoin], cb->data, 8);
    memcpy(f->join_connect[f->njoin], cb->data + JOIN_TEXT, n);
    f->join_connect[f->njoin++][n] = 0;
}

/* The callbacks the loader copied since last time. Under the lock (accept and close are Steam calls). */
static void take_callbacks(mp_steam_flat *f)
{
    mpnet_cb cb;
    for (unsigned k = 0; k < CB_PER_CALL && f->host->cb_take(f->host->ctx, &cb); k++) {
        if (cb.dropped != f->cb_dropped) {
            mp_logf(f->log, MP_LOG_WARN, "steam: %u Steam callback(s) lost, the loader's ring was full", cb.dropped - f->cb_dropped);
            f->cb_dropped = cb.dropped;
        }
        if (cb.id == MPNET_CB_SESSION_REQUEST)
            on_request(f, &cb);
        else if (cb.id == MPNET_CB_JOIN_REQUESTED)
            on_join(f, &cb);
        else if (cb.id == MPNET_CB_SESSION_FAILED && cb.len >= FAILED_END_REASON + 4) {
            int32_t why;
            uint64_t ident[IDENTITY_BYTES / 8];
            memcpy(&why, cb.data + FAILED_END_REASON, 4);
            memcpy(ident, cb.data, IDENTITY_BYTES);   /* SteamNetConnectionInfo_t starts with the remote identity */
            forget(f, FN(f, F_ID_GET, fn_id_get)(ident));   /* Steam ended it: its slot is free again */
            if (why == END_MISC_TIMEOUT)   /* the usual one: a friend whose game has no co-op, or a slow line; not an error of ours */
                mp_logf(f->log, MP_LOG_INFO, "steam: no answer over Steam in time (Steam's timeout, end reason %d); co-op tries again by itself", (int)why);
            else
                mp_logf(f->log, MP_LOG_WARN, "steam: a Steam session failed, end reason %d", (int)why);
        }
        crypto_wipe(&cb, sizeof cb);   /* a join text carries the host's token */
    }
}

/* ---- mp_steam_api ---- */
static uint64_t fl_my_id(void *c)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    uint64_t id = FN(f, F_GET_ID, fn_get_id)(f->user);
    leave(f);
    return id;
}

static int fl_send(void *c, uint64_t to, const uint8_t *data, uint32_t len)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return MP_E_IO;
    uint8_t ident[IDENTITY_BYTES];
    FN(f, F_ID_SET, fn_id_set)(ident, to);
    int r = FN(f, F_SEND, fn_send)(f->msgs, ident, data, len, SEND_FLAGS, 0);
    leave(f);
    if (r == RESULT_OK)
        return MP_OK;
    if (r == RESULT_LIMIT_EXCEEDED)
        return MP_E_FULL;
    mp_logf(f->log, MP_LOG_ERROR, "steam: send failed, EResult %d", r);
    return MP_E_IO;
}

static long fl_recv(void *c, uint64_t *from, uint8_t *buf, uint32_t cap)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return MP_E_AGAIN;
    take_callbacks(f);
    long r = MP_E_AGAIN;
    for (int k = 0; k < EMPTY_SKIPS && r == MP_E_AGAIN; k++) {
        void *m = NULL;
        if (FN(f, F_RECV, fn_recv)(f->msgs, 0, &m, 1) != 1 || !m)
            break;
        const uint8_t *mb = m;
        void *data;
        int32_t size;
        memcpy(&data, mb + MSG_DATA, sizeof data);
        memcpy(&size, mb + MSG_SIZE, 4);
        *from = FN(f, F_ID_GET, fn_id_get)(mb + MSG_IDENTITY);
        if (size > 0 && (uint32_t)size > cap)
            r = MP_E_LIMIT;
        else if (size > 0 && data) {
            memcpy(buf, data, (size_t)size);
            r = size;
        }
        FN(f, F_RELEASE, fn_release)(m);
    }
    leave(f);
    return r;
}

static unsigned fl_friends(void *c, mp_steam_friend *out, unsigned cap)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    int n = FN(f, F_COUNT, fn_count)(f->friends, FRIEND_FLAG_IMMEDIATE);
    unsigned k = 0;
    for (int i = 0; i < n && k < cap; i++) {
        uint64_t id = FN(f, F_BY_INDEX, fn_by_index)(f->friends, i, FRIEND_FLAG_IMMEDIATE);
        uint8_t game[24] = { 0 };
        uint64_t gid = 0;
        if (FN(f, F_GAME, fn_game)(f->friends, id, game))
            memcpy(&gid, game, 8);   /* CGameID: the app is its low 24 bits */
        memset(&out[k], 0, sizeof out[k]);
        out[k].id = id;
        out[k].app = (uint32_t)(gid & 0xFFFFFFu);
        out[k++].online = FN(f, F_STATE, fn_state)(f->friends, id) != 0;   /* EPersonaState 0 = offline */
    }
    leave(f);
    return k;
}

static int fl_is_friend(void *c, uint64_t id)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    int r = FN(f, F_HAS, fn_has)(f->friends, id, FRIEND_FLAG_IMMEDIATE) != 0;
    leave(f);
    return r;
}

static size_t fl_name_of(void *c, uint64_t id, uint8_t *out, size_t cap)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    const char *s = FN(f, F_NAME, fn_name)(f->friends, id);
    size_t n = 0;
    while (s && n < cap && s[n])
        n++;
    if (n)
        memcpy(out, s, n);
    leave(f);
    return n;
}

static int fl_presence(void *c, const char *key, const char *value)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    int r = 1;
    if (!key)
        FN(f, F_CLEAR_RP, fn_clear_rp)(f->friends);
    else
        r = FN(f, F_SET_RP, fn_set_rp)(f->friends, key, value) != 0;
    leave(f);
    return r;
}

static int fl_invite(void *c, uint64_t friend_id, const char *connect)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    int r = FN(f, F_INVITE, fn_invite)(f->friends, friend_id, connect) != 0;
    leave(f);
    return r;
}

static int fl_join(void *c, uint64_t *friend_id, char *connect, size_t cap)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return 0;
    take_callbacks(f);
    leave(f);
    if (!f->njoin || cap == 0)
        return 0;
    *friend_id = f->join_from[0];
    size_t n = strlen(f->join_connect[0]);
    n = n < cap - 1 ? n : cap - 1;
    memcpy(connect, f->join_connect[0], n);
    connect[n] = 0;
    memmove(f->join_from, f->join_from + 1, (f->njoin - 1) * sizeof *f->join_from);
    memmove(f->join_connect, f->join_connect + 1, (f->njoin - 1) * sizeof *f->join_connect);
    f->njoin--;
    crypto_wipe(f->join_connect[f->njoin], sizeof f->join_connect[0]);
    return 1;
}

static size_t fl_launch(void *c, char *out, size_t cap)
{
    mp_steam_flat *f = c;
    if (cap == 0 || cap > 0x7FFFFFFF || !enter(f))
        return 0;
    int r = FN(f, F_LAUNCH, fn_launch)(f->apps, out, (int)cap);
    leave(f);
    size_t n = 0;
    while (r > 0 && n + 1 < cap && out[n])
        n++;
    /* An invitation that started the game: Steam hands its connect string to GetLaunchCommandLine only with the app's "launch
     * command line" setting, else it is on the game's own command line (AP-43 cold start). Both go to the strict parser. */
    if (n && n + 1 < cap)
        out[n++] = ' ';
    return n + plat_cmdline(out + n, cap - n);
}

static void fl_close(void *c, uint64_t id)
{
    mp_steam_flat *f = c;
    if (!enter(f))
        return;
    close_id(f, id);
    leave(f);
}

int mp_steam_flat_init(mp_steam_flat *f, const mp_host *host, const mp_log *log, mp_steam_api *api)
{
    if (!f || !host || !host->steam_sym || !host->steam_enter || !host->steam_leave || !host->cb_take || !api)
        return MP_E_ARG;
    memset(f, 0, sizeof *f);
    f->host = host;
    f->log = log;
    mp_steam_api a = { f, fl_my_id, fl_send, fl_recv, fl_friends, fl_is_friend, fl_name_of, fl_presence, fl_invite, fl_join, fl_launch, fl_close };
    *api = a;
    for (unsigned i = 0; i < MP_STEAM_FLAT_FNS; i++)
        if (!(f->fn[i] = host->steam_sym(host->ctx, NAMES[i]))) {
            mp_logf(log, MP_LOG_ERROR, "steam: the game's Steam library lacks %s, Steam stays off", NAMES[i]);
            f->fn[F_USER] = NULL;   /* enter() answers 0 from now on */
            return MP_E_IO;
        }
    return MP_OK;
}

void mp_steam_flat_close_all(mp_steam_flat *f)
{
    if (!f || !enter(f))
        return;
    f->closing = 1;
    take_callbacks(f);   /* requests still in the loader's ring: closed, or they are pending sessions at Shutdown */
    unsigned n = f->naccepted;
    while (f->naccepted)
        close_id(f, f->accepted[f->naccepted - 1]);
    leave(f);
    if (n)
        mp_logf(f->log, MP_LOG_INFO, "steam: closed %u accepted Steam session(s)", n);
}

static mp_steam_flat g_flat;
static mp_steam_api g_api;
static int g_on;

const mp_steam_api *mp_steam_flat_source(const mp_host *host)
{
    if (!g_on && host && host->steam_init == 0 && mp_steam_flat_init(&g_flat, host, &host->log, &g_api) == MP_OK)
        g_on = 1;
    return g_on ? &g_api : NULL;
}

void mp_steam_flat_stop(void)
{
    if (g_on)
        mp_steam_flat_close_all(&g_flat);
}
