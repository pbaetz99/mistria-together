/* The Steam side of the session (plan S17b, see sess.h): Steam/SteamInviteListener.cs (the guest's wait), the invitation half
 * of Steam/SteamInviteHost.cs (friends list, requests and acks; rich presence and the tokens are steam.c's), InviteStore and
 * SteamPartnerPin, with the same files in the mod's folder as the relay (mod/gml/MpInvite.gml reads them). No SteamID and no
 * token ever goes into a file the game reads or into a log line: the game names a row of the list or an invitation number. */
#include "sess.h"
#include "crypto.h"
#include "monocypher.h"
#include "mp_err.h"
#include <string.h>

static const mp_log *LOG(const mp_sess *s) { return s->cfg.log; }

static int path(const mp_sess *s, const char *name, char *out) { return mp_files_path(s->cfg.files, name, "", out); }

static void drop(const mp_sess *s, const char *name)
{
    char p[PLAT_PATH_MAX];
    if (path(s, name, p) == MP_OK)
        (void)plat_file_remove(p);
}

static int write_text(const mp_sess *s, const char *name, const char *text, size_t len)
{
    char p[PLAT_PATH_MAX];
    return path(s, name, p) == MP_OK ? plat_file_write_atomic(p, text, len, 0) : MP_E_LIMIT;
}

/* small writer over s->fbuf; full = the text did not fit */
typedef struct wr { char *b; size_t n, cap; int full; } wr;

static void w_raw(wr *w, const char *t, size_t k)
{
    if (w->n + k >= w->cap) {
        w->full = 1;
        return;
    }
    memcpy(w->b + w->n, t, k);
    w->n += k;
    w->b[w->n] = 0;
}

static void w_str(wr *w, const char *t) { w_raw(w, t, strlen(t)); }

static void w_u64(wr *w, uint64_t u)
{
    char d[24];
    int k = 0;
    do d[k++] = (char)('0' + u % 10); while ((u /= 10) > 0);
    while (k > 0)
        w_raw(w, &d[--k], 1);
}

static void w_num(wr *w, int64_t v)
{
    if (v < 0)
        w_raw(w, "-", 1);
    w_u64(w, v < 0 ? (uint64_t)0 - (uint64_t)v : (uint64_t)v);
}

/* a cleaned Steam name (no control characters left, mp_invite_clean_name) as a JSON string */
static void w_name(wr *w, const char *name)
{
    w_raw(w, "\"", 1);
    for (const char *p = name; *p; p++) {
        if (*p == '"' || *p == '\\')
            w_raw(w, "\\", 1);
        w_raw(w, p, 1);
    }
    w_raw(w, "\"", 1);
}

static void name_of(const mp_sess *s, uint64_t id, char out[MP_INVITE_NAME_MAX + 1])
{
    uint8_t raw[MP_INVITE_NAME_IN_MAX];
    const mp_steam_api *a = s->cfg.steam_api;
    size_t n = a->name_of(a->ctx, id, raw, sizeof raw);
    mp_invite_clean_name(raw, n < sizeof raw ? n : sizeof raw, out, MP_INVITE_NAME_MAX + 1);
}

/* ---------- SteamPartnerPin: steam_partner.txt, a decimal id ---------- */

void mp_sess_pin_load(mp_sess *s)
{
    char p[PLAT_PATH_MAX], t[32];
    s->pin = 0;
    if (s->pin_void || path(s, "steam_partner.txt", p) != MP_OK)
        return;
    long n = plat_file_read(p, t, sizeof t - 1);
    uint64_t v = 0;
    int digits = 0;
    for (long i = 0; i < n && digits <= 20; i++) {
        if (t[i] >= '0' && t[i] <= '9') {
            if (v > (UINT64_MAX - 9) / 10)
                return;   /* too long: no preference, like a file that does not parse */
            v = v * 10 + (uint64_t)(t[i] - '0');
            digits++;
        } else if (t[i] != ' ' && t[i] != '\n' && t[i] != '\r' && t[i] != '\t') {
            return;
        }
    }
    s->pin = digits ? v : 0;
}

void mp_sess_pin_save(mp_sess *s, uint64_t id)
{
    if (!id || id == s->pin)
        return;
    s->pin = id;
    s->pin_void = 0;
    char t[24];
    wr w = { t, 0, sizeof t, 0 };
    w_u64(&w, id);
    if (write_text(s, "steam_partner.txt", t, w.n) != MP_OK)
        mp_logf(LOG(s), MP_LOG_ERROR, "[STEAM] Could not remember the partner.");
    if (s->role == MP_SESS_HOST && s->t && s->t == s->cfg.steam)
        (void)mp_steam_host_rule(s->t, s->join_rule == MP_JOIN_INVITE, s->pin);
}

void mp_sess_pin_forget(mp_sess *s)
{
    s->pin = 0;
    s->pin_void = 1;
    if (write_text(s, "steam_partner.txt", "", 0) != MP_OK)
        mp_logf(LOG(s), MP_LOG_ERROR, "[STEAM] Could not forget the partner.");
    if (s->t && s->t == s->cfg.steam)
        (void)mp_steam_host_forget(s->t);
}

/* ---------- the guest's wait (SteamInviteListener, InviteStore) ---------- */

static void show_invite(mp_sess *s, uint64_t host, const char *token, int has_token, int click)
{
    unsigned slot = 0;
    for (unsigned i = 0; i < MP_SESS_INVITES; i++) {   /* a free or run-out slot, else the oldest */
        if (!s->inv[i].seq || s->now >= s->inv[i].expires) {
            slot = i;
            break;
        }
        if (s->inv[i].seq < s->inv[slot].seq)
            slot = i;
    }
    int64_t unix_s = (int64_t)(plat_wall_ms() / 1000u);
    s->inv_last = s->inv_last + 1 > unix_s ? s->inv_last + 1 : unix_s;   /* rises, also over a restart of the game */
    crypto_wipe(&s->inv[slot], sizeof s->inv[slot]);
    s->inv[slot].seq = s->inv_last;
    s->inv[slot].host = host;
    s->inv[slot].expires = s->now + MP_INVITE_TOKEN_LIFE_MS;
    s->inv[slot].has_token = has_token ? 1 : 0;
    if (has_token)
        memcpy(s->inv[slot].token, token, MP_INVITE_TOKEN_CHARS + 1);
    char name[MP_INVITE_NAME_MAX + 1];
    name_of(s, host, name);
    wr w = { s->fbuf, 0, sizeof s->fbuf, 0 };
    w_str(&w, "{\"seq\":");
    w_num(&w, s->inv_last);
    w_str(&w, ",\"from\":");
    w_name(&w, name);
    w_str(&w, has_token ? ",\"token\":true" : ",\"token\":false");
    w_str(&w, click ? ",\"click\":true}" : ",\"click\":false}");   /* click: her own Join in Steam, not a launch link */
    if (!w.full && write_text(s, "steam_invite.json", s->fbuf, w.n) == MP_OK)
        s->inv_shown = s->inv_last;
    mp_logf(LOG(s), MP_LOG_INFO, "[STEAM] %s invited us to their farm%s.", name, has_token ? " (with a token)" : "");
}

/* invitations that ran out: their token goes, and the shown file once its invitation is gone */
static void forget_old(mp_sess *s)
{
    for (unsigned i = 0; i < MP_SESS_INVITES; i++)
        if (s->inv[i].seq && s->now >= s->inv[i].expires)
            crypto_wipe(&s->inv[i], sizeof s->inv[i]);   /* a token that ran out stays nowhere */
    if (s->inv_shown) {
        int live = 0;
        for (unsigned i = 0; i < MP_SESS_INVITES; i++)
            live |= s->inv[i].seq == s->inv_shown && s->now < s->inv[i].expires;
        if (!live) {
            drop(s, "steam_invite.json");
            s->inv_shown = 0;
        }
    }
}

/* the launch line once, then the join requests Steam passed on ("Join" in Steam's chat, overlay or friends list) */
static void take_invite(mp_sess *s, const mp_steam_api *a)
{
    uint64_t host;
    char token[MP_INVITE_TOKEN_CHARS + 1];
    int has_token, was = s->launch_seen;
    if (mp_steam_join_poll(a, LOG(s), &s->launch_seen, &host, token, &has_token) == 1)
        show_invite(s, host, token, has_token, was == s->launch_seen);   /* the launch line is read once, at the first poll */
    crypto_wipe(token, sizeof token);
}

void mp_sess_wait_tick(mp_sess *s)
{
    const mp_steam_api *a = s->cfg.steam_api;
    if (s->now < s->wait_at)
        return;
    if (!s->wait_at)
        drop(s, "steam_invite.json");   /* one a crash left: it would show an invitation that can only run out */
    s->wait_at = s->now + MP_SESS_WAIT_POLL_MS;
    forget_old(s);
    /* the game's status row: can an invitation arrive at all */
    const char *detail = a && a->my_id(a->ctx) ? "steam_waiting" : "steam_off";
    if (detail != s->wait_detail) {
        s->wait_detail = detail;
        (void)mp_status_set(s->cfg.files, "idle", "off", 0, detail);
    }
    if (!a)
        return;
    /* messages that arrive with no session are read and dropped (SteamRuntime.Poll of the listener), so none is left
     * waiting from an old link and nothing piles up in Steam */
    for (unsigned k = 0; k < 64; k++) {
        uint64_t from;
        if (a->recv(a->ctx, &from, s->pkt, (uint32_t)sizeof s->pkt) == MP_E_AGAIN)
            break;
    }
    take_invite(s, a);
}

void mp_sess_join_invites_tick(mp_sess *s)
{
    const mp_steam_api *a = s->cfg.steam_api;
    if (!a || s->now < s->wait_at)
        return;
    if (!s->wait_at)
        drop(s, "steam_invite.json");   /* one left over must not switch this join */
    s->wait_at = s->now + MP_SESS_WAIT_POLL_MS;
    forget_old(s);
    take_invite(s, a);   /* the game switches the join to it (MpInvite.gml); the transport reads its own messages */
}

void mp_sess_wait_end(mp_sess *s)
{
    if (s->inv_shown)
        drop(s, "steam_invite.json");
    s->inv_shown = 0;
    s->wait_detail = NULL;
    s->wait_at = 0;
}

int mp_sess_invite_take(mp_sess *s, int64_t seq, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token)
{
    for (unsigned i = 0; i < MP_SESS_INVITES; i++)
        if (seq > 0 && s->inv[i].seq == seq && s->now < s->inv[i].expires) {
            *host = s->inv[i].host;
            *has_token = s->inv[i].has_token;
            memcpy(token, s->inv[i].token, MP_INVITE_TOKEN_CHARS + 1);
            return 1;
        }
    return 0;
}

/* ---------- the host's invitations (SteamInviteHost) ---------- */

static int name_before(const char *a, const char *b)   /* shortcut: ASCII case folding only, OrdinalIgnoreCase folds all */
{
    for (;; a++, b++) {
        char x = *a >= 'a' && *a <= 'z' ? (char)(*a - 32) : *a, y = *b >= 'a' && *b <= 'z' ? (char)(*b - 32) : *b;
        if (x != y || !x)
            return (unsigned char)x < (unsigned char)y;
    }
}

typedef struct fr_row { uint64_t id; uint8_t playing; char name[MP_INVITE_NAME_MAX + 1]; } fr_row;

/* steam_friends.json: in the game first, then the others online. shortcut: with more than 30 such friends the first 30 of
 * Steam's list are taken and sorted, not the 30 first by name as in C#; the game shows 10 rows anyway. */
static void publish_friends(mp_sess *s, const mp_steam_api *a)
{
    unsigned n = a->friends(a->ctx, s->friends, MP_STEAM_FRIENDS_MAX);
    if (n > MP_STEAM_FRIENDS_MAX)
        n = MP_STEAM_FRIENDS_MAX;
    fr_row row[MP_SESS_FRIENDS_LIST];
    unsigned k = 0;
    for (int pass = 0; pass < 2; pass++)
        for (unsigned i = 0; i < n && k < MP_SESS_FRIENDS_LIST; i++) {
            const mp_steam_friend *f = &s->friends[i];
            int playing = f->app == MP_STEAM_GAME_APP;
            if (pass == 0 ? !playing : playing || (!f->online && !f->app))   /* offline ones cannot use an invitation */
                continue;
            row[k].id = f->id;
            row[k].playing = (uint8_t)playing;
            name_of(s, f->id, row[k].name);
            k++;
        }
    for (unsigned i = 1; i < k; i++)   /* insertion sort of at most 30: playing first, by name, by id */
        for (unsigned j = i; j > 0; j--) {
            const fr_row *x = &row[j], *y = &row[j - 1];
            int swap = x->playing != y->playing ? x->playing
                     : strcmp(x->name, y->name) ? name_before(x->name, y->name) : x->id < y->id;
            if (!swap)
                break;
            fr_row tmp = row[j];
            row[j] = row[j - 1];
            row[j - 1] = tmp;
        }
    /* the list as the game sees it, ids included: unchanged means no new file and no new rev */
    wr hw = { s->fbuf, 0, sizeof s->fbuf, 0 };   /* hashed field by field: no padding bytes in it */
    for (unsigned i = 0; i < k; i++) {
        w_u64(&hw, row[i].id);
        w_str(&hw, row[i].playing ? "+" : "-");
        w_str(&hw, row[i].name);
        w_raw(&hw, "", 1);
    }
    uint8_t h[32];
    mp_sha256(h, (const uint8_t *)s->fbuf, hw.n);
    if (s->fr_has && memcmp(h, s->fr_sha, sizeof h) == 0)
        return;
    wr w = { s->fbuf, 0, sizeof s->fbuf, 0 };
    w_str(&w, "{\"rev\":");
    w_num(&w, s->fr_rev + 1);
    w_str(&w, ",\"friends\":[");
    for (unsigned i = 0; i < k; i++) {
        w_str(&w, i ? ",{\"name\":" : "{\"name\":");
        w_name(&w, row[i].name);
        w_str(&w, row[i].playing ? ",\"online\":true,\"playing\":true}" : ",\"online\":true,\"playing\":false}");
    }
    w_str(&w, "]}");
    if (w.full || write_text(s, "steam_friends.json", s->fbuf, w.n) != MP_OK)
        return;   /* tried again at the next list turn */
    memcpy(s->fr_sha, h, sizeof h);
    s->fr_has = 1;
    s->fr_rev++;
    s->fr_n = k;
    for (unsigned i = 0; i < k; i++)
        s->fr_ids[i] = row[i].id;
}

static void ack(mp_sess *s, int64_t seq, int ok, const char *name, const char *why)
{
    wr w = { s->fbuf, 0, sizeof s->fbuf, 0 };
    w_str(&w, "{\"seq\":");
    w_num(&w, seq);
    w_str(&w, ok ? ",\"ok\":true,\"name\":" : ",\"ok\":false,\"name\":");
    w_name(&w, name);
    w_str(&w, ",\"why\":");
    w_name(&w, why);
    w_str(&w, "}");
    if (!w.full)
        (void)write_text(s, "steam_invite_ack.json", s->fbuf, w.n);
}

static void answer_request(mp_sess *s)
{
    char p[PLAT_PATH_MAX];
    uint8_t buf[MP_SESS_REQ_MAX + 1];
    if (path(s, "steam_invite_req.json", p) != MP_OK)
        return;
    long n = plat_file_read(p, buf, sizeof buf);
    if (n == MP_E_LIMIT)
        n = (long)sizeof buf;   /* too big: unreadable, removed below */
    else if (n < 0)
        return;   /* no request */
    static const char *const names[3] = { "rev", "index", "seq" };
    mp_json_val f[3];
    int64_t rev = 0, index = -1, seq = 0;
    int parsed = n <= (long)MP_SESS_REQ_MAX && mp_json_check(buf, (size_t)n, 0, names, 3, f) == MP_OK &&
                 mp_json_trunc(buf, &f[0], INT64_MIN, INT64_MAX, &rev) == MP_OK &&
                 mp_json_trunc(buf, &f[1], INT64_MIN, INT64_MAX, &index) == MP_OK &&
                 mp_json_trunc(buf, &f[2], INT64_MIN, INT64_MAX, &seq) == MP_OK;
    if (!parsed && n <= (long)MP_SESS_REQ_MAX) {
        /* the game writes in two steps: a read in between sees an empty or cut file; it gets a moment */
        if (!s->req_bad_since)
            s->req_bad_since = s->now;
        if (s->now - s->req_bad_since < MP_SESS_REQ_GRACE_MS)
            return;
    }
    s->req_bad_since = 0;
    (void)plat_file_remove(p);
    if (!parsed) {
        mp_logf(LOG(s), MP_LOG_ERROR, "[STEAM] Ignored an unreadable invite request.");
        return;
    }
    if (rev != s->fr_rev || index < 0 || index >= (int64_t)s->fr_n) {
        ack(s, seq, 0, "", "stale");
        return;
    }
    uint64_t id = s->fr_ids[index];
    char name[MP_INVITE_NAME_MAX + 1];
    name_of(s, id, name);
    int r = mp_steam_invite(s->t, id);   /* the token stays in steam.c */
    ack(s, seq, r == MP_OK, name, r == MP_OK ? "" : "steam");
}

void mp_sess_host_invites_tick(mp_sess *s)
{
    const mp_steam_api *a = s->cfg.steam_api;
    if (!a || !s->t || s->t != s->cfg.steam || !a->my_id(a->ctx)) {
        /* Steam is not up: no list (the game reads "no file" as "no Steam"); a new list once it is */
        if (s->fr_has)
            mp_sess_host_invites_stop(s);
        return;
    }
    if (s->now >= s->fr_at) {
        s->fr_at = s->now + MP_SESS_LIST_EVERY_MS;
        publish_friends(s, a);
    }
    if (s->now >= s->req_at) {
        s->req_at = s->now + MP_SESS_REQ_EVERY_MS;
        answer_request(s);
    }
}

void mp_sess_host_invites_stop(mp_sess *s)
{
    drop(s, "steam_friends.json");
    drop(s, "steam_invite_req.json");
    drop(s, "steam_invite_ack.json");
    s->fr_has = 0;
    s->fr_n = 0;
    s->fr_at = s->req_at = s->req_bad_since = 0;
}

/* ---------- the join's keys ---------- */

int mp_sess_join_keys(mp_sess *s, const mp_auto_act *act)
{
    char tok[MP_INVITE_TOKEN_CHARS + 1];
    int has_tok = 0;
    s->key_token = 0;
    if (act->want.invite > 0) {
        if (!s->cfg.steam_api) {   /* no Steam here: no invitation could have come */
            (void)mp_status_set(s->cfg.files, "error", "join", 0, "steam_off");
            return 0;
        }
        if (!mp_sess_invite_take(s, act->want.invite, &s->target.steam_id, tok, &has_tok)) {
            /* ten minutes passed or the game was restarted: say so instead of a join to nobody in particular */
            mp_logf(LOG(s), MP_LOG_ERROR, "[STEAM] That invitation ran out before the join started.");
            (void)mp_status_set(s->cfg.files, "error", "join", 0, "invite_expired");
            return 0;
        }
        if (has_tok) {
            s->key_len = mp_invite_key_for(s->key, tok);
            s->key_token = 1;
            crypto_wipe(tok, sizeof tok);
            if (!mp_sess_make_key(s->spare, &s->spare_len, act->want.code))
                s->spare_len = 0;
            return 1;
        }
    }
    if (mp_sess_make_key(s->key, &s->key_len, act->want.code))
        return 1;
    /* no code means anyone who can reach the port could join: do not connect at all */
    mp_logf(LOG(s), MP_LOG_ERROR, "[CLIENT] No join code set; set an invite code in the Co-op menu.");
    (void)mp_status_set(s->cfg.files, "error", "join", 0, "code_needed");
    return 0;
}
