/* steam_flat.c (S12b): the real Steam adapter over an in-memory flat API (fake_* below: the functions the game's library
 * exports, as the loader's steam_sym would hand them out) and a loader-like mp_host (steam_enter/leave, a ring of 16 for
 * cb_take, filled only when the test "pumps" a frame). Cases: connect and stay connected while the game pumps once a second,
 * what the adapter does with 1251/1252/337, the shutdown order (transport stop, then close_all: no session left open), Steam
 * dead after the Shutdown hook (no call at all), a library that lacks a function. Every Steam call must sit between
 * steam_enter and steam_leave. Test ids are small numbers, never real SteamIDs (I8). */
#include "../codec.h"
#include "../mp_err.h"
#include "../steam_flat.h"
#include "mp_test.h"
#include <stdlib.h>
#include <string.h>

/* the freestanding Windows libc has no strstr */
static int contains(const char *s, const char *w)
{
    for (size_t n = strlen(w); *s; s++)
        if (!strncmp(s, w, n))
            return 1;
    return 0;
}

#define GAME MP_STEAM_GAME_APP
#define KEY  "momi-mp/steam-code-1234"
#define IDA  1001u
#define IDB  2002u
#define IDC  3003u     /* a friend of A who asks for a session A's transport never reads */
#define IDS  4004u     /* not a friend */
#define NQ   64

/* ================================================================ in-memory flat Steam */
typedef struct fq { uint64_t from; uint32_t len; uint8_t *d; } fq;
typedef struct fnode {
    uint64_t id;
    const char *name;
    uint64_t friends[4];
    unsigned nf;
    uint64_t open[8], asked[8], closed[16];
    unsigned nopen, nasked, nclosed;
    fq inbox[NQ], pend[NQ];
    unsigned qn, pn;
    mpnet_cb cbpend[32];
    unsigned cbn;
    mpnet_cb ring[MPNET_CB_RING_SLOTS];      /* the loader's ring */
    unsigned rh, rn;
    uint32_t dropped;
    int dead, in, outside, nested;          /* steam_enter answers 0; inside enter/leave; Steam calls outside; nested enters */
    unsigned calls, accepts, relay_inits, config_sets, presence_sets, presence_clears, invites;
    int config_other;                       /* a SetConfigValue other than the send rate (10, 11) */
    char launch[64];
    mp_host host;
} fnode;

static fnode N[2];
static unsigned free_calls;                 /* identity and message functions: they take no interface */
static int missing;                         /* steam_sym answers NULL for one name */
static const char *missing_name;

static fnode *by_id(uint64_t id) { for (unsigned i = 0; i < 2; i++) if (N[i].id == id) return &N[i]; return NULL; }
static fnode *self_of(void *self) { fnode *n = self; n->calls++; if (!n->in) n->outside++; return n; }
static int in_any(void) { return N[0].in || N[1].in; }
static int has(const uint64_t *l, unsigned n, uint64_t id) { for (unsigned i = 0; i < n; i++) if (l[i] == id) return 1; return 0; }
static void drop_id(uint64_t *l, unsigned *n, uint64_t id) { for (unsigned i = 0; i < *n; i++) if (l[i] == id) { l[i] = l[--*n]; return; } }

static void id_put(uint8_t *ident, uint64_t id) { memset(ident, 0, 136); ident[0] = 16; ident[4] = 8; memcpy(ident + 8, &id, 8); }
static uint64_t id_take(const uint8_t *ident) { uint64_t v; memcpy(&v, ident + 8, 8); return v; }

static void post(fnode *to, int32_t id, const uint8_t *data, uint32_t len)
{
    if (to->cbn == 32)
        return;
    mpnet_cb *c = &to->cbpend[to->cbn++];
    memset(c, 0, sizeof *c);
    c->id = id;
    c->len = len > MPNET_CB_DATA_MAX ? MPNET_CB_DATA_MAX : len;
    memcpy(c->data, data, c->len);
}
static void post_request(fnode *to, uint64_t from) { uint8_t ident[136]; id_put(ident, from); post(to, MPNET_CB_SESSION_REQUEST, ident, 136); }

/* one frame of the game's pump: what Steam has goes into the loader's ring (full: dropped and counted, like shim.c) */
static void frame(fnode *n)
{
    for (unsigned i = 0; i < n->cbn; i++) {
        if (n->rn == MPNET_CB_RING_SLOTS) { n->dropped++; continue; }
        n->ring[(n->rh + n->rn++) % MPNET_CB_RING_SLOTS] = n->cbpend[i];
    }
    n->cbn = 0;
}

static void *a_user(void) { return &N[0]; }
static void *b_user(void) { return &N[1]; }
static uint64_t f_get_id(void *self) { return self_of(self)->id; }
static int f_count(void *self, int flags) { fnode *n = self_of(self); (void)flags; return (int)n->nf; }
static uint64_t f_by_index(void *self, int i, int flags) { fnode *n = self_of(self); (void)flags; return i >= 0 && (unsigned)i < n->nf ? n->friends[i] : 0; }
static uint8_t f_game(void *self, uint64_t id, void *info) { (void)self_of(self); uint64_t g = GAME; (void)id; memset(info, 0, 24); memcpy(info, &g, 8); return 1; }
static const char *f_name(void *self, uint64_t id) { (void)self_of(self); fnode *o = by_id(id); return o ? o->name : id == IDC ? "Cee" : "Stranger"; }
static int f_state(void *self, uint64_t id) { (void)self_of(self); (void)id; return 1; }
static uint8_t f_has(void *self, uint64_t id, int flags) { fnode *n = self_of(self); (void)flags; return (uint8_t)has(n->friends, n->nf, id); }
static uint8_t f_set_rp(void *self, const char *k, const char *v) { fnode *n = self_of(self); (void)k; (void)v; n->presence_sets++; return 1; }
static void f_clear_rp(void *self) { self_of(self)->presence_clears++; }
static uint8_t f_invite(void *self, uint64_t id, const char *c)
{
    fnode *n = self_of(self), *o = by_id(id);
    if (!o || strlen(c) > 255)
        return 0;
    uint8_t d[264] = { 0 };
    memcpy(d, &n->id, 8);
    memcpy(d + 8, c, strlen(c));
    post(o, MPNET_CB_JOIN_REQUESTED, d, sizeof d);
    n->invites++;
    return 1;
}
static int f_launch(void *self, char *out, int cap) { fnode *n = self_of(self); int k = (int)strlen(n->launch); if (k >= cap) return 0; memcpy(out, n->launch, (size_t)k + 1); return k + 1; }
static int f_send(void *self, const void *ident, const void *data, uint32_t len, int flags, int ch)
{
    fnode *n = self_of(self), *o = by_id(id_take(ident));
    (void)flags;
    if (!o || ch != 0 || len == 0)
        return 2;                            /* k_EResultFail */
    if (!has(n->open, n->nopen, o->id) && n->nopen < 8)
        n->open[n->nopen++] = o->id;         /* sending opens the session from our side */
    int known = has(o->open, o->nopen, n->id);
    fq *q = known ? &o->inbox[o->qn] : &o->pend[o->pn];
    if ((known ? o->qn : o->pn) == NQ)
        return 25;                           /* k_EResultLimitExceeded */
    q->from = n->id;
    q->len = len;
    q->d = malloc(len);
    memcpy(q->d, data, len);
    if (known)
        o->qn++;
    else {
        o->pn++;
        if (!has(o->asked, o->nasked, n->id) && o->nasked < 8) {
            o->asked[o->nasked++] = n->id;
            post_request(o, n->id);
        }
    }
    return 1;
}
typedef struct fmsg { void *data; int32_t size; uint32_t conn; uint8_t ident[136]; } fmsg;   /* SteamNetworkingMessage_t, as far as read */
static int f_recv(void *self, int ch, void **out, int max)
{
    fnode *n = self_of(self);
    if (ch != 0 || max < 1 || n->qn == 0)
        return 0;
    fmsg *m = calloc(1, sizeof *m);
    m->data = n->inbox[0].d;
    m->size = (int32_t)n->inbox[0].len;
    id_put(m->ident, n->inbox[0].from);
    memmove(n->inbox, n->inbox + 1, --n->qn * sizeof *n->inbox);
    out[0] = m;
    return 1;
}
static void f_release(void *m) { free_calls++; if (!in_any()) N[0].outside++; free(((fmsg *)m)->data); free(m); }
static uint8_t f_accept(void *self, const void *ident)
{
    fnode *n = self_of(self);
    uint64_t id = id_take(ident);
    drop_id(n->asked, &n->nasked, id);
    if (!has(n->open, n->nopen, id) && n->nopen < 8)
        n->open[n->nopen++] = id;
    for (unsigned i = 0; i < n->pn;)
        if (n->pend[i].from == id && n->qn < NQ) {
            n->inbox[n->qn++] = n->pend[i];
            memmove(n->pend + i, n->pend + i + 1, (--n->pn - i) * sizeof *n->pend);
        } else
            i++;
    n->accepts++;
    return 1;
}
static uint8_t f_close(void *self, const void *ident)
{
    fnode *n = self_of(self);
    uint64_t id = id_take(ident);
    drop_id(n->open, &n->nopen, id);
    drop_id(n->asked, &n->nasked, id);
    if (n->nclosed < 16)
        n->closed[n->nclosed++] = id;
    return 1;
}
static void f_init_relay(void *self) { self_of(self)->relay_inits++; }
/* PF-12: Steam seals messages itself (AES-GCM, Steam-certified identities); only the send rate may be set, never
 * k_ESteamNetworkingConfig_Unencrypted (34) or anything else */
static uint8_t f_config(void *self, int what, int scope, intptr_t obj, int type, const void *v)
{
    (void)scope; (void)obj; (void)type; (void)v;
    self_of(self)->config_sets++;
    self_of(self)->config_other |= what != 10 && what != 11;
    return 1;
}
static void f_id_set(void *ident, uint64_t id) { free_calls++; if (!in_any()) N[0].outside++; id_put(ident, id); }
static uint64_t f_id_get(const void *ident) { free_calls++; if (!in_any()) N[0].outside++; return id_take(ident); }

static const struct { const char *name; void *a, *b; } SYMS[] = {
    { "SteamAPI_SteamUser_v023", (void *)a_user, (void *)b_user },
    { "SteamAPI_SteamFriends_v018", (void *)a_user, (void *)b_user },
    { "SteamAPI_SteamApps_v009", (void *)a_user, (void *)b_user },
    { "SteamAPI_SteamNetworkingMessages_SteamAPI_v002", (void *)a_user, (void *)b_user },
    { "SteamAPI_SteamNetworkingUtils_SteamAPI_v004", (void *)a_user, (void *)b_user },
    { "SteamAPI_ISteamUser_GetSteamID", (void *)f_get_id, NULL },
    { "SteamAPI_ISteamFriends_GetFriendCount", (void *)f_count, NULL },
    { "SteamAPI_ISteamFriends_GetFriendByIndex", (void *)f_by_index, NULL },
    { "SteamAPI_ISteamFriends_GetFriendGamePlayed", (void *)f_game, NULL },
    { "SteamAPI_ISteamFriends_GetFriendPersonaName", (void *)f_name, NULL },
    { "SteamAPI_ISteamFriends_GetFriendPersonaState", (void *)f_state, NULL },
    { "SteamAPI_ISteamFriends_HasFriend", (void *)f_has, NULL },
    { "SteamAPI_ISteamFriends_SetRichPresence", (void *)f_set_rp, NULL },
    { "SteamAPI_ISteamFriends_ClearRichPresence", (void *)f_clear_rp, NULL },
    { "SteamAPI_ISteamFriends_InviteUserToGame", (void *)f_invite, NULL },
    { "SteamAPI_ISteamApps_GetLaunchCommandLine", (void *)f_launch, NULL },
    { "SteamAPI_ISteamNetworkingMessages_SendMessageToUser", (void *)f_send, NULL },
    { "SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel", (void *)f_recv, NULL },
    { "SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser", (void *)f_accept, NULL },
    { "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser", (void *)f_close, NULL },
    { "SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess", (void *)f_init_relay, NULL },
    { "SteamAPI_ISteamNetworkingUtils_SetConfigValue", (void *)f_config, NULL },
    { "SteamAPI_SteamNetworkingMessage_t_Release", (void *)f_release, NULL },
    { "SteamAPI_SteamNetworkingIdentity_SetSteamID64", (void *)f_id_set, NULL },
    { "SteamAPI_SteamNetworkingIdentity_GetSteamID64", (void *)f_id_get, NULL },
};

/* ---- the loader side (mp_host) ---- */
static void *h_sym(void *ctx, const char *name)
{
    fnode *n = ctx;
    if (missing && !strcmp(name, missing_name))
        return NULL;
    for (unsigned i = 0; i < sizeof SYMS / sizeof *SYMS; i++)
        if (!strcmp(SYMS[i].name, name))
            return SYMS[i].b && n == &N[1] ? SYMS[i].b : SYMS[i].a;
    return NULL;
}
static int h_enter(void *ctx) { fnode *n = ctx; if (n->in) n->nested++; if (n->dead) return 0; n->in = 1; return 1; }
static void h_leave(void *ctx) { ((fnode *)ctx)->in = 0; }
static int h_take(void *ctx, mpnet_cb *out)
{
    fnode *n = ctx;
    if (!n->rn)
        return 0;
    *out = n->ring[n->rh];
    out->dropped = n->dropped;
    n->rh = (n->rh + 1) % MPNET_CB_RING_SLOTS;
    n->rn--;
    return 1;
}

static char logbuf[8192];
static void sink(void *ctx, int level, const char *line)
{
    (void)ctx; (void)level;
    size_t k = strlen(logbuf), n = strlen(line);
    if (k + n + 2 < sizeof logbuf) { memcpy(logbuf + k, line, n); logbuf[k + n] = '\n'; logbuf[k + n + 1] = 0; }
}
static int logged(const char *s)   /* no strstr in the Windows test runtime */
{
    size_t n = strlen(s);
    for (const char *p = logbuf; *p; p++)
        if (!strncmp(p, s, n))
            return 1;
    return 0;
}
static const mp_log LOG = { sink, NULL, MP_LOG_DEBUG };

static void reset(void)
{
    for (unsigned i = 0; i < 2; i++) {
        for (unsigned k = 0; k < N[i].qn; k++) free(N[i].inbox[k].d);
        for (unsigned k = 0; k < N[i].pn; k++) free(N[i].pend[k].d);
    }
    memset(N, 0, sizeof N);
    N[0].id = IDA; N[0].name = "Anna"; N[0].friends[0] = IDB; N[0].friends[1] = IDC; N[0].nf = 2;
    N[1].id = IDB; N[1].name = "Bea"; N[1].friends[0] = IDA; N[1].nf = 1;
    snprintf(N[1].launch, sizeof N[1].launch, "+connect_lobby 1");
    for (unsigned i = 0; i < 2; i++) {
        mp_host *h = &N[i].host;
        h->abi = MPNET_ABI; h->ctx = &N[i]; h->steam_sym = h_sym; h->steam_enter = h_enter; h->steam_leave = h_leave; h->cb_take = h_take;
        h->log = LOG; h->data_dir = "/nowhere";
    }
    free_calls = 0;
    missing = 0;
    logbuf[0] = 0;
}

/* ---- a transport over an adapter ---- */
typedef struct end { mp_steam_flat f; mp_steam_api api; mp_transport t; void *mem; unsigned nconn, nclosed, npkt; uint32_t peer; } end;
static uint64_t clock_ms = 5000;

static void open_end(end *e, fnode *n)
{
    memset(e, 0, sizeof *e);
    MP_CHECK(mp_steam_flat_init(&e->f, &n->host, &LOG, &e->api) == MP_OK);
    mp_steam_cfg cfg;
    mp_steam_cfg_default(&cfg);
    cfg.api = &e->api;
    cfg.seed = 7;
    cfg.log = &LOG;
    size_t need = mp_steam_mem_bytes(&cfg);
    e->mem = aligned_alloc(16, (need + 15) & ~(size_t)15);
    MP_CHECK(mp_steam_init(&e->t, e->mem, need, &cfg) == MP_OK);
}
static void drain(end *e)
{
    mp_tr_event ev;
    e->t.ops->tick(&e->t, clock_ms);
    while (e->t.ops->next(&e->t, &ev)) {
        if (ev.type == MP_EV_CONNECTED) { e->nconn++; e->peer = ev.peer; }
        else if (ev.type == MP_EV_CLOSED) e->nclosed++;
        else if (ev.type == MP_EV_PACKET) e->npkt++;
    }
}
/* both ends for ms of fake time in 10 ms steps; the game pumps once every pump_ms (1000: a window on no screen) */
static void run(end *a, end *b, unsigned ms, unsigned pump_ms)
{
    for (unsigned t = 0; t < ms; t += 10) {
        clock_ms += 10;
        if (clock_ms % pump_ms == 0) { frame(&N[0]); frame(&N[1]); }
        drain(a);
        drain(b);
    }
}

/* ================================================================ cases */
static void connects_with_one_frame_a_second_and_closes_everything(void)
{
    reset();
    end h, j;
    open_end(&h, &N[0]);
    open_end(&j, &N[1]);
    mp_tr_target at = { 0 }, to = { 0 };
    MP_CHECK(h.t.ops->listen(&h.t, &at, KEY, strlen(KEY)) == MP_OK);
    h.t.ops->set_room(&h.t, 1);
    MP_CHECK(j.t.ops->connect(&j.t, &to, KEY, strlen(KEY)) == MP_OK);
    run(&h, &j, 3000, 1000);
    MP_CHECK(h.nconn == 1 && j.nconn == 1);                    /* the request waited up to a second for its frame */
    MP_CHECK(N[0].accepts == 1 && has(N[0].open, N[0].nopen, IDB));
    MP_CHECK(N[0].relay_inits == 1 && N[0].config_sets == 2 && !N[0].config_other && N[0].presence_sets >= 1);
    uint8_t p[5] = { MP_PKT_JSON, '{', '}', ' ', ' ' };
    MP_CHECK(j.t.ops->send(&j.t, j.peer, MP_SEND_STATE, p, sizeof p) == MP_OK);
    run(&h, &j, 15000, 1000);                                   /* pings carry the link through 15 s of 1 frame/s */
    MP_CHECK(h.npkt == 1 && h.nclosed == 0 && j.nclosed == 0);

    /* a friend whose request A accepted but whose messages the transport never reads, and a stranger */
    post_request(&N[0], IDC);
    post_request(&N[0], IDS);
    frame(&N[0]);
    run(&h, &j, 20, 1000);
    MP_CHECK(has(N[0].open, N[0].nopen, IDC) && !has(N[0].open, N[0].nopen, IDS) && has(N[0].closed, N[0].nclosed, IDS));
    MP_CHECK(N[0].outside == 0 && N[1].outside == 0 && N[0].nested == 0 && N[1].nested == 0);

    /* shutdown order: the transport stops (Bye, closes what it touched), then close_all: nothing stays open */
    h.t.ops->stop(&h.t);
    MP_CHECK(!has(N[0].open, N[0].nopen, IDB) && has(N[0].open, N[0].nopen, IDC));
    mp_steam_flat_close_all(&h.f);
    MP_CHECK(N[0].nopen == 0 && N[0].nasked == 0);
    MP_CHECK(N[0].presence_clears == 1);
    j.t.ops->stop(&j.t);
    mp_steam_flat_close_all(&j.f);
    MP_CHECK(N[1].nopen == 0);
    MP_CHECK(N[0].dropped == 0 && N[1].dropped == 0);
    MP_CHECK(!logged("1001") && !logged("2002") && !logged("3003") && !logged("4004"));   /* names are steam.c's, cleaned; ids never */
    free(h.mem);
    free(j.mem);
}

static void callbacks_reach_the_adapter(void)
{
    reset();
    end j;
    open_end(&j, &N[1]);
    char connect[MP_INVITE_MAX_CHARS + 1];
    uint64_t from = 0;
    MP_CHECK(j.api.join_request(j.api.ctx, &from, connect, sizeof connect) == 0);
    /* 337 from A (the friend's "Join Game"), one too long for an invitation, a 1252 and a 337 too short to hold a SteamID */
    uint8_t d[264] = { 0 };
    uint64_t a = IDA;
    memcpy(d, &a, 8);
    memcpy(d + 8, "momi1 1001", 10);
    post(&N[1], MPNET_CB_JOIN_REQUESTED, d, sizeof d);
    uint8_t long_one[264];
    memcpy(long_one, &a, 8);
    memset(long_one + 8, 'x', 256);
    post(&N[1], MPNET_CB_JOIN_REQUESTED, long_one, sizeof long_one);
    uint8_t failed[312] = { 0 };
    id_put(failed, IDA);
    int32_t reason = 4001;
    memcpy(failed + 180, &reason, 4);
    post(&N[1], MPNET_CB_SESSION_FAILED, failed, sizeof failed);
    reason = 5003;   /* Steam's timeout (AP-43): said in words, not as a failure */
    memcpy(failed + 180, &reason, 4);
    post(&N[1], MPNET_CB_SESSION_FAILED, failed, sizeof failed);
    post(&N[1], MPNET_CB_JOIN_REQUESTED, d, 6);
    frame(&N[1]);
    MP_CHECK(j.api.join_request(j.api.ctx, &from, connect, sizeof connect) == 1);
    MP_CHECK(from == IDA && !strcmp(connect, "momi1 1001"));
    MP_CHECK(j.api.join_request(j.api.ctx, &from, connect, sizeof connect) == 0);   /* the long and the short one are gone */
    MP_CHECK(logged("end reason 4001"));
    MP_CHECK(logged("no answer over Steam in time (Steam's timeout, end reason 5003)") && !logged("failed, end reason 5003"));
    /* the steam.c guest path over the adapter: launch line and join request */
    int seen = 0, has_token = 0;
    uint64_t host = 0;
    char token[MP_INVITE_TOKEN_CHARS + 1];
    post(&N[1], MPNET_CB_JOIN_REQUESTED, d, sizeof d);
    frame(&N[1]);
    MP_CHECK(mp_steam_join_poll(&j.api, &LOG, &seen, &host, token, &has_token) == 1 && host == IDA && !has_token && seen == 1);
    /* Steam's launch line, then the game's own command line: there Steam puts the connect string when it starts the game for an
     * invitation (AP-43, the app has no "launch command line" setting) */
    char line[512];
    size_t ln = j.api.launch_line(j.api.ctx, line, sizeof line);
    MP_CHECK(ln > 17 && ln < sizeof line && line[ln] == 0 && !memcmp(line, "+connect_lobby 1 ", 17) && contains(line, "test_steam_flat"));
    /* a full ring loses callbacks and says so once */
    for (unsigned i = 0; i < MPNET_CB_RING_SLOTS + 3; i++)
        post_request(&N[1], IDS);
    frame(&N[1]);
    MP_CHECK(j.api.join_request(j.api.ctx, &from, connect, sizeof connect) == 0);
    MP_CHECK(logged("3 Steam callback(s) lost"));
    MP_CHECK(N[1].outside == 0 && N[1].nested == 0);
    free(j.mem);
}

static void dead_steam_is_never_called(void)
{
    reset();
    end h;
    open_end(&h, &N[0]);
    mp_tr_target at = { 0 };
    MP_CHECK(h.t.ops->listen(&h.t, &at, KEY, strlen(KEY)) == MP_OK);
    run(&h, &h, 50, 1000);
    post_request(&N[0], IDC);
    frame(&N[0]);
    run(&h, &h, 20, 1000);
    MP_CHECK(has(N[0].open, N[0].nopen, IDC));
    N[0].dead = 1;                                              /* the Shutdown hook set steam_dead */
    unsigned calls = N[0].calls, frees = free_calls;
    mp_steam_friend fr[4];
    uint8_t buf[16];
    uint64_t from;
    char c[8];
    MP_CHECK(h.api.my_id(h.api.ctx) == 0);
    MP_CHECK(h.api.send(h.api.ctx, IDB, buf, 4) == MP_E_IO);
    MP_CHECK(h.api.recv(h.api.ctx, &from, buf, sizeof buf) == MP_E_AGAIN);
    MP_CHECK(h.api.friends(h.api.ctx, fr, 4) == 0 && h.api.is_friend(h.api.ctx, IDB) == 0);
    MP_CHECK(h.api.name_of(h.api.ctx, IDB, buf, sizeof buf) == 0 && h.api.presence(h.api.ctx, NULL, NULL) == 0);
    MP_CHECK(h.api.invite(h.api.ctx, IDB, "momi1 1") == 0 && h.api.launch_line(h.api.ctx, c, sizeof c) == 0);
    MP_CHECK(h.api.join_request(h.api.ctx, &from, c, sizeof c) == 0);
    h.api.close(h.api.ctx, IDC);
    run(&h, &h, 100, 1000);
    h.t.ops->stop(&h.t);
    mp_steam_flat_close_all(&h.f);
    MP_CHECK(N[0].calls == calls && free_calls == frees);
    MP_CHECK(N[0].outside == 0);
    free(h.mem);
}

static void a_library_without_one_function(void)
{
    reset();
    missing = 1;
    missing_name = "SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser";
    mp_steam_flat f;
    mp_steam_api api;
    MP_CHECK(mp_steam_flat_init(&f, &N[0].host, &LOG, &api) == MP_E_IO);
    MP_CHECK(logged("AcceptSessionWithUser"));
    MP_CHECK(api.my_id(api.ctx) == 0 && N[0].calls == 0);
    MP_CHECK(mp_steam_flat_init(NULL, &N[0].host, &LOG, &api) == MP_E_ARG);
}

/* review M1: a request the game's pump put into the ring after the transport's last recv is closed at stop, never accepted;
 * L1: a session Steam ended (1252) frees its slot in the accepted list */
static void requests_left_in_the_ring_are_closed_at_stop(void)
{
    reset();
    mp_steam_flat f;
    mp_steam_api api;
    MP_CHECK(mp_steam_flat_init(&f, &N[0].host, &LOG, &api) == MP_OK);
    uint64_t from;
    uint8_t buf[64], failed[184] = { 0 };
    post_request(&N[0], IDC);
    frame(&N[0]);
    MP_CHECK(api.recv(api.ctx, &from, buf, sizeof buf) == MP_E_AGAIN && f.naccepted == 1);
    id_put(failed, IDC);
    post(&N[0], MPNET_CB_SESSION_FAILED, failed, sizeof failed);
    frame(&N[0]);
    MP_CHECK(api.recv(api.ctx, &from, buf, sizeof buf) == MP_E_AGAIN && f.naccepted == 0);

    unsigned accepts = N[0].accepts;
    post_request(&N[0], IDC);   /* a friend, idle transport: nobody calls recv before the stop */
    post_request(&N[0], IDB);
    frame(&N[0]);
    mp_steam_flat_close_all(&f);
    MP_CHECK(N[0].rn == 0 && N[0].accepts == accepts);
    MP_CHECK(has(N[0].closed, N[0].nclosed, IDC) && has(N[0].closed, N[0].nclosed, IDB) && N[0].nopen == 0);
    MP_CHECK(N[0].outside == 0 && N[0].nested == 0);
}

int main(void)
{
    connects_with_one_frame_a_second_and_closes_everything();
    callbacks_reach_the_adapter();
    dead_steam_is_never_called();
    a_library_without_one_function();
    requests_left_in_the_ring_are_closed_at_stop();
    reset();
    return mp_test_done("test_steam_flat");
}
