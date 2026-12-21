/* steam.c (plan AP10/S12a): the cases of SteamTransportTests.cs and SteamInviteTests.cs, ported, over an in-memory Steam
 * (fake_* below, the C form of FakeSteam.cs), and on Linux two harness processes of this program over the lab double
 * ../../shim-spike/labfake_msgs.c (AF_UNIX datagrams). Test ids are small numbers, never real SteamIDs (I8).
 *   test_steam                                             unit cases, then (Linux) the two-process runs
 *   test_steam --peer host|join DIR ID NAME KEY [options]  one end over the lab double, for the runs and CNetSteamTests.cs:
 *       --friend ID:NAME:APP (repeat)  --echo  --send FILE  --room 0|1  --seconds N  --close-after N  --attempts N
 *       --invite ID (host: invite this friend once connected to Steam)  --partner ID  --spare KEY
 *       --wait-invite (joiner: wait for a join request, then join that host with its token, KEY as the spare)
 *     prints READY, CONNECTED <label> <peer_id>, PACKET <len> <fnv64>, SENT ..., INVITED <rc>, CLOSED <why> <final>, TIMEOUT
 *   test_steam --clean HEX                                 the cleaned persona name of these UTF-8 bytes, as hex (C# compares) */
#ifndef _WIN32
#define _GNU_SOURCE   /* posix_spawn, mkdtemp, nanosleep for the harness processes */
#endif
#include "../codec.h"
#include "../handshake.h"
#include "../crypto.h"
#include "../mp_err.h"
#include "../plat.h"
#include "../steam.h"
#include "mp_test.h"
#include <stdlib.h>
#include <string.h>

#define GAME MP_STEAM_GAME_APP
#define KEY  "momi-mp/steam-code-1234"
#define WKEY "momi-mp/not-the-code-99"

/* ================================================================ in-memory Steam */
#define FN 6
#define FQ 64
typedef struct fmsg { uint64_t from; uint32_t len; uint8_t *d; } fmsg;
typedef struct fnode {
    uint64_t id;
    int up, used;
    char name[64];
    uint32_t app, cap;   /* cap: bytes the inbox holds (Steam's send buffer towards this node) */
    uint64_t friends[FN];
    unsigned nfriends;
    uint64_t accepted[FN];
    unsigned naccepted;
    fmsg q[FQ];
    unsigned qh, qn;
    uint32_t qbytes, limit_hits;
    char presence_connect[80], presence_status[40];
    int presence_clears, invite_ok;
    uint64_t join_from[8];
    char join_connect[8][300];
    unsigned njoin;
    char launch[300];
    uint64_t closed[8];
    unsigned nclosed;
} fnode;

static fnode net[FN];
static unsigned wire_n;
static uint8_t *wire[4096];
static uint32_t wire_len[4096];

static fnode *node(uint64_t id)
{
    for (unsigned i = 0; i < FN; i++)
        if (net[i].used && net[i].id == id)
            return &net[i];
    return NULL;
}

static void net_reset(void)
{
    for (unsigned i = 0; i < FN; i++)
        for (unsigned k = 0; k < FQ; k++)
            free(net[i].q[k].d);
    memset(net, 0, sizeof net);
    for (unsigned i = 0; i < wire_n; i++)
        free(wire[i]);
    wire_n = 0;
}

static fnode *add(uint64_t id, const char *name, uint32_t app)
{
    for (unsigned i = 0; i < FN; i++)
        if (!net[i].used) {
            fnode *n = &net[i];
            n->used = n->up = 1;
            n->id = id;
            n->app = app;
            n->cap = MP_STEAM_MAX_MESSAGE_BYTES;
            n->invite_ok = 1;
            strcpy(n->name, name);
            return n;
        }
    return NULL;
}

static void befriend(fnode *a, fnode *b)
{
    a->friends[a->nfriends++] = b->id;
    b->friends[b->nfriends++] = a->id;
}

static int has(const uint64_t *l, unsigned n, uint64_t id)
{
    for (unsigned i = 0; i < n; i++)
        if (l[i] == id)
            return 1;
    return 0;
}

static uint64_t f_my_id(void *c) { fnode *n = c; return n->up ? n->id : 0; }

static int f_send(void *c, uint64_t to, const uint8_t *d, uint32_t len)
{
    fnode *n = c, *t = node(to);
    if (!n->up || !t || len > MP_STEAM_MAX_MESSAGE_BYTES)
        return MP_E_IO;
    if (wire_n < 4096) {
        wire[wire_n] = malloc(len);
        memcpy(wire[wire_n], d, len);
        wire_len[wire_n++] = len;
    }
    if (!has(n->accepted, n->naccepted, to) && n->naccepted < FN)
        n->accepted[n->naccepted++] = to;   /* sending opens the session from our side, as in Steam */
    if (t->qbytes + len > t->cap || t->qn == FQ) {
        t->limit_hits++;
        return MP_E_FULL;
    }
    fmsg *m = &t->q[(t->qh + t->qn++) % FQ];
    m->from = n->id;
    m->len = len;
    m->d = malloc(len);
    memcpy(m->d, d, len);
    t->qbytes += len;
    return MP_OK;
}

static long f_recv(void *c, uint64_t *from, uint8_t *buf, uint32_t cap)
{
    fnode *n = c;
    while (n->qn) {
        fmsg m = n->q[n->qh];
        n->q[n->qh].d = NULL;
        n->qh = (n->qh + 1) % FQ;
        n->qn--;
        n->qbytes -= m.len;
        /* like the real API: a session is accepted for friends (or those we wrote to) only; others vanish */
        if (!has(n->friends, n->nfriends, m.from) && !has(n->accepted, n->naccepted, m.from)) {
            free(m.d);
            continue;
        }
        if (m.len > cap) {
            free(m.d);
            *from = m.from;
            return MP_E_LIMIT;
        }
        memcpy(buf, m.d, m.len);
        *from = m.from;
        free(m.d);
        return (long)m.len;
    }
    return MP_E_AGAIN;
}

static unsigned f_friends(void *c, mp_steam_friend *out, unsigned cap)
{
    fnode *n = c;
    unsigned k = 0;
    for (unsigned i = 0; i < n->nfriends && k < cap; i++) {
        fnode *f = node(n->friends[i]);
        out[k].id = n->friends[i];
        out[k].app = f ? f->app : 0;
        out[k].online = 1;
        k++;
    }
    return k;
}

static int f_is_friend(void *c, uint64_t id) { fnode *n = c; return has(n->friends, n->nfriends, id); }

static size_t f_name_of(void *c, uint64_t id, uint8_t *out, size_t cap)
{
    (void)c;
    fnode *f = node(id);
    const char *s = f ? f->name : "?";
    size_t l = strlen(s) < cap ? strlen(s) : cap;
    memcpy(out, s, l);
    return l;
}

static int f_presence(void *c, const char *k, const char *v)
{
    fnode *n = c;
    if (!k) {
        n->presence_clears++;
        n->presence_connect[0] = n->presence_status[0] = 0;
    } else if (!strcmp(k, "connect")) {
        snprintf(n->presence_connect, sizeof n->presence_connect, "%s", v);
    } else if (!strcmp(k, "status")) {
        snprintf(n->presence_status, sizeof n->presence_status, "%s", v);
    }
    return 1;
}

static int f_invite(void *c, uint64_t friend_id, const char *connect)
{
    fnode *n = c, *f = node(friend_id);
    if (!n->invite_ok || !f || !has(n->friends, n->nfriends, friend_id))
        return 0;
    if (f->njoin < 8) {   /* the friend accepts at once: their Steam reports callback 337 */
        f->join_from[f->njoin] = n->id;
        snprintf(f->join_connect[f->njoin++], 300, "%s", connect);
    }
    return 1;
}

static int f_join(void *c, uint64_t *from, char *connect, size_t cap)
{
    fnode *n = c;
    if (!n->njoin)
        return 0;
    *from = n->join_from[0];
    snprintf(connect, cap, "%s", n->join_connect[0]);
    memmove(n->join_from, n->join_from + 1, (n->njoin - 1) * sizeof *n->join_from);
    memmove(n->join_connect, n->join_connect + 1, (n->njoin - 1) * sizeof *n->join_connect);
    n->njoin--;
    return 1;
}

static size_t f_launch(void *c, char *out, size_t cap)
{
    fnode *n = c;
    size_t l = strlen(n->launch) < cap ? strlen(n->launch) : cap;
    memcpy(out, n->launch, l);
    return l;
}

static void f_close(void *c, uint64_t id)
{
    fnode *n = c;
    for (unsigned i = 0; i < n->naccepted; i++)
        if (n->accepted[i] == id) {
            n->accepted[i] = n->accepted[--n->naccepted];
            break;
        }
    if (n->nclosed < 8)
        n->closed[n->nclosed] = id;
    n->nclosed++;
}

static mp_steam_api api_of(fnode *n)
{
    mp_steam_api a = { n, f_my_id, f_send, f_recv, f_friends, f_is_friend, f_name_of, f_presence, f_invite, f_join, f_launch, f_close };
    return a;
}

/* ================================================================ one transport with its event log */
#define LOGN 64
typedef struct end {
    mp_transport t;
    mp_steam_api api;
    void *mem;
    unsigned nconn, nclosed, npkt, nstatus;
    uint32_t peer;
    uint64_t peer_id;
    int why, final, status;
    char label[160];
    uint32_t pkt_len;
    uint64_t pkt_hash;
} end;

static uint64_t fnv64(const uint8_t *d, size_t n)
{
    uint64_t h = 1469598103934665603ull;
    for (size_t i = 0; i < n; i++)
        h = (h ^ d[i]) * 1099511628211ull;
    return h;
}

static uint64_t clock_ms = 1000;

static void open_end(end *e, fnode *n, uint32_t idle_ms)
{
    memset(e, 0, sizeof *e);
    e->api = api_of(n);
    mp_steam_cfg cfg;
    mp_steam_cfg_default(&cfg);
    cfg.api = &e->api;
    cfg.seed = 7;
    cfg.idle_ms = idle_ms;
    size_t need = mp_steam_mem_bytes(&cfg);
    e->mem = aligned_alloc(16, (need + 15) & ~(size_t)15);
    MP_CHECK(mp_steam_init(&e->t, e->mem, need, &cfg) == MP_OK);
}

static void close_end(end *e)
{
    e->t.ops->stop(&e->t);
    free(e->mem);
}

static void drain(end *e)
{
    mp_tr_event ev;
    e->t.ops->tick(&e->t, clock_ms);
    while (e->t.ops->next(&e->t, &ev)) {
        if (ev.type == MP_EV_CONNECTED) {
            e->nconn++;
            e->peer = ev.peer;
            e->peer_id = ev.peer_id;
            memcpy(e->label, ev.data, ev.len);
            e->label[ev.len] = 0;
        } else if (ev.type == MP_EV_CLOSED) {
            e->nclosed++;
            e->why = ev.why;
            e->final = ev.final;
        } else if (ev.type == MP_EV_PACKET) {
            e->npkt++;
            e->pkt_len = ev.len;
            e->pkt_hash = fnv64(ev.data, ev.len);
        } else if (ev.type == MP_EV_STATUS) {
            e->nstatus++;
            e->status = ev.why;
        }
    }
}

/* runs both ends for ms of fake time in 10 ms steps (b may be NULL) */
static void run(end *a, end *b, unsigned ms)
{
    for (unsigned t = 0; t < ms; t += 10) {
        clock_ms += 10;
        if (a)
            drain(a);
        if (b)
            drain(b);
    }
}

static void host_up(end *h, fnode *n, int room)
{
    open_end(h, n, 0);
    mp_tr_target at = { 0 };
    MP_CHECK(h->t.ops->listen(&h->t, &at, KEY, strlen(KEY)) == MP_OK);
    h->t.ops->set_room(&h->t, room);
}

static void join(end *j, uint64_t partner, const char *key)
{
    mp_tr_target to = { 0 };
    to.steam_id = partner;
    MP_CHECK(j->t.ops->connect(&j->t, &to, key, strlen(key)) == MP_OK);
}

static int on_wire(const void *s, size_t n)
{
    for (unsigned i = 0; i < wire_n; i++)
        for (size_t k = 0; k + n <= wire_len[i]; k++)
            if (!memcmp(wire[i] + k, s, n))
                return 1;
    return 0;
}

static uint8_t big[MP_STEAM_MAX_MESSAGE_BYTES + 1];

/* ================================================================ cases */
static void connects_and_packets_flow(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "Joiner\x1b[31m", GAME);
    befriend(H, J);
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 300);
    MP_CHECK(h.nconn == 1 && j.nconn == 1);
    MP_CHECK(!strcmp(h.label, "steam:Joiner[31m") && !strcmp(j.label, "steam:Host"));
    MP_CHECK(h.peer_id == 2 && j.peer_id == 1 && h.peer != 0 && j.peer != 0);
    uint8_t p[5] = { MP_PKT_JSON, '{', '}', ' ', ' ' };
    MP_CHECK(j.t.ops->send(&j.t, j.peer, MP_SEND_STATE, p, sizeof p) == MP_OK);
    run(&h, &j, 30);
    MP_CHECK(h.npkt == 1 && h.pkt_len == 5 && h.pkt_hash == fnv64(p, 5));
    p[1] = '[';
    MP_CHECK(h.t.ops->send(&h.t, h.peer, MP_SEND_CONTROL, p, sizeof p) == MP_OK);
    run(&h, &j, 30);
    MP_CHECK(j.npkt == 1 && j.pkt_hash == fnv64(p, 5));
    /* neither the code nor its hash ever went over the wire */
    uint8_t hk[32];
    mp_sha256(hk, KEY, strlen(KEY));
    MP_CHECK(!on_wire(KEY, strlen(KEY)) && !on_wire(hk, 32));
    MP_CHECK(!strcmp(H->presence_connect, "momi1 1") && !strcmp(H->presence_status, "Hosting a farm"));
    /* pings keep an idle link alive past the 10 s */
    run(&h, &j, 15000);
    MP_CHECK(h.nclosed == 0 && j.nclosed == 0);
    MP_CHECK(j.t.ops->send(&j.t, 999, MP_SEND_STATE, p, 5) == MP_E_STATE);
    MP_CHECK(j.t.ops->send(&j.t, j.peer, MP_SEND_STATE, big, MP_STEAM_MAX_MESSAGE_BYTES + 1) == MP_E_LIMIT);
    /* the joiner leaves: Bye ends it on the host */
    j.t.ops->close(&j.t, j.peer, 0);
    run(&h, &j, 30);
    MP_CHECK(j.nclosed == 1 && j.why == MP_WHY_LOCAL);
    MP_CHECK(h.nclosed == 1 && h.why == MP_WHY_REMOTE);
    close_end(&h);
    MP_CHECK(H->presence_clears == 1 && H->presence_connect[0] == 0);
    close_end(&j);
}

static void wrong_code_and_full(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME);
    befriend(H, J);
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, WKEY);
    run(&h, &j, 1000);
    MP_CHECK(h.nconn == 0 && j.nconn == 0 && j.nclosed == 1 && j.why == MP_WHY_WRONG_CODE && j.final == 0);
    /* three refusals in a row: the joiner stops asking that host (final) */
    join(&j, 0, WKEY);
    run(&h, &j, 1000);
    join(&j, 0, WKEY);
    run(&h, &j, 1000);
    MP_CHECK(j.nclosed == 3 && j.why == MP_WHY_WRONG_CODE && j.final == 1);
    /* the guard has counted three misses of this friend; with the right code they get in after the lockout */
    close_end(&j);
    open_end(&j, J, 0);
    h.t.ops->set_room(&h.t, 0);
    join(&j, 0, KEY);
    run(&h, &j, 1000);
    MP_CHECK(j.nclosed == 1 && j.why == MP_WHY_SESSION_FULL && h.nconn == 0);
    close_end(&h);
    close_end(&j);
}

static void host_with_another_code_is_not_trusted(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME);
    befriend(H, J);
    end h, j;
    open_end(&h, H, 0);
    mp_tr_target at = { 0 };
    h.t.ops->listen(&h.t, &at, WKEY, strlen(WKEY));
    h.t.ops->set_room(&h.t, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 1000);
    MP_CHECK(j.nconn == 0 && j.why == MP_WHY_WRONG_CODE && h.nconn == 0);
    close_end(&h);
    close_end(&j);
}

static void friends_are_tried_in_turn(void)
{
    /* A does not know the code, B stays silent, C is the partner; D does not play the game */
    net_reset();
    fnode *A = add(1, "A", GAME), *J = add(2, "J", GAME), *B = add(3, "B", GAME), *C = add(4, "C", GAME), *D = add(5, "D", 0);
    befriend(A, J);
    befriend(B, J);
    befriend(C, J);
    befriend(D, J);
    end a, c, j;
    open_end(&a, A, 0);
    mp_tr_target at = { 0 };
    a.t.ops->listen(&a.t, &at, WKEY, strlen(WKEY));
    a.t.ops->set_room(&a.t, 1);
    host_up(&c, C, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    for (unsigned t = 0; t < 13000; t += 10) {
        clock_ms += 10;
        drain(&a);
        drain(&c);
        drain(&j);
    }
    MP_CHECK(j.nconn == 1 && j.peer_id == 4 && c.nconn == 1 && a.nconn == 0);
    /* the partner who proved the code is asked first next time */
    j.t.ops->close(&j.t, j.peer, 0);
    run(&c, &j, 30);
    join(&j, 0, KEY);
    run(&c, &j, 300);
    MP_CHECK(j.nconn == 2 && j.peer_id == 4);
    close_end(&a);
    close_end(&c);
    close_end(&j);
    (void)B;
    (void)D;
}

static void no_partner_and_explicit_partner(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME), *X = add(3, "X", 480);
    befriend(X, J);
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 11000);
    MP_CHECK(j.nclosed == 1 && j.why == MP_WHY_NO_PARTNER);
    /* the explicit partner alone, even when not in the game */
    befriend(H, J);
    H->app = 0;
    join(&j, 1, KEY);
    run(&h, &j, 500);
    MP_CHECK(j.nconn == 1 && j.peer_id == 1);
    close_end(&h);
    close_end(&j);
}

static void steam_off(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME);
    befriend(H, J);
    H->up = J->up = 0;
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 11000);
    MP_CHECK(j.nclosed == 1 && j.why == MP_WHY_STEAM_OFF);
    MP_CHECK(h.nstatus == 1 && h.status == MP_WHY_STEAM_OFF && H->presence_connect[0] == 0);
    H->up = J->up = 1;
    run(&h, NULL, 30);
    MP_CHECK(h.nstatus == 2 && h.status == MP_WHY_LOCAL && !strcmp(H->presence_connect, "momi1 1"));
    join(&j, 0, KEY);
    run(&h, &j, 300);
    MP_CHECK(j.nconn == 1 && h.nconn == 1);
    /* Steam goes away under a running link */
    H->up = 0;
    run(&h, &j, 30);
    MP_CHECK(h.nclosed == 1 && h.why == MP_WHY_STEAM_OFF);
    run(&h, &j, 11000);
    MP_CHECK(j.nclosed == 2 && j.why == MP_WHY_UNREACHABLE);
    close_end(&h);
    close_end(&j);
}

/* a hand-driven joiner speaking raw messages to the host */
static long raw_next(fnode *me, uint64_t from, uint8_t *buf, uint32_t cap)
{
    uint64_t f = 0;
    long n;
    while ((n = f_recv(me, &f, buf, cap)) != MP_E_AGAIN)
        if (n > 0 && f == from)
            return n;
    return 0;
}

/* Security M2: a friend who got our Auth (one guess at the code) and then stays silent, says "full" or hangs up
 * is counted like a wrong code; three such attempts and the joiner stops asking them */
static void ends_after_auth_count_as_misses(void)
{
    for (int how = 0; how < 3; how++) {
        net_reset();
        fnode *M = add(1, "M", GAME), *J = add(2, "J", GAME);
        befriend(M, J);
        end j;
        open_end(&j, J, 0);
        for (unsigned k = 1; k <= 3; k++) {
            uint8_t buf[600], ch[MP_HS_CHALLENGE_BYTES], rnd[MP_HS_HOST_RANDOM_BYTES] = { 3 };
            mp_hs_host hs;
            static mp_srp_work w;
            while (raw_next(M, 2, buf, sizeof buf))   /* the joiner's Bye of the last attempt */
                ;
            join(&j, 0, KEY);
            run(&j, NULL, 20);
            MP_CHECK(raw_next(M, 2, buf, sizeof buf) == MP_HS_HELLO_BYTES);
            MP_CHECK(mp_hs_host_start(&hs, &w, KEY, strlen(KEY), 2, 1, buf, MP_HS_HELLO_BYTES, rnd, ch) == MP_OK);
            f_send(M, 2, ch, sizeof ch);
            run(&j, NULL, 20);
            MP_CHECK(raw_next(M, 2, buf, sizeof buf) == MP_HS_AUTH_BYTES);
            uint8_t full[2] = { MP_STEAM_REJECT, MP_REJECT_SESSION_FULL }, bye[1] = { MP_STEAM_BYE };
            if (how == 1)
                f_send(M, 2, full, sizeof full);
            else if (how == 2)
                f_send(M, 2, bye, sizeof bye);
            run(&j, NULL, MP_STEAM_CONNECT_TIMEOUT_MS + 1000);   /* how 0: silence until the timeout */
            MP_CHECK(j.nclosed == k && j.nconn == 0 && j.final == (k == 3));
            MP_CHECK(k < 3 || j.why == MP_WHY_WRONG_CODE);   /* the final stop says "choose your farm again" (C# 5.5.15) */
        }
        close_end(&j);
    }
}

/* a real host whose one place is taken says "full" at Hello, before the Auth, so a friend with the right code is not locked out */
static void full_host_refuses_before_the_auth(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *A = add(2, "A", GAME), *B = add(3, "B", GAME);
    befriend(H, A);
    befriend(H, B);
    end h, a, b;
    host_up(&h, H, 1);   /* the session left room at 1 */
    open_end(&a, A, 0);
    join(&a, 1, KEY);
    run(&h, &a, 300);
    MP_CHECK(h.nconn == 1 && a.nconn == 1);
    open_end(&b, B, 0);
    for (unsigned k = 1; k <= 3; k++) {
        join(&b, 1, KEY);
        for (unsigned t = 0; t < 1000; t += 10) {
            clock_ms += 10;
            drain(&h);
            drain(&a);
            drain(&b);
        }
        MP_CHECK(b.nclosed == k && b.nconn == 0 && b.why == MP_WHY_SESSION_FULL && b.final == 0);
    }
    close_end(&a);
    close_end(&b);
    close_end(&h);
}

static void strangers_replays_and_early_data(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME), *S = add(3, "Stranger", GAME);
    befriend(H, J);
    end h;
    host_up(&h, H, 1);
    run(&h, NULL, 20);
    uint8_t hello[MP_HS_HELLO_BYTES], ch[MP_HS_CHALLENGE_BYTES], auth[MP_HS_AUTH_BYTES], buf[600], nonce[16] = { 1 }, a[32] = { 2 };
    mp_hs_joiner hs;
    static mp_srp_work w;
    /* a stranger's Hello is not answered */
    mp_hs_joiner_start(&hs, KEY, strlen(KEY), 3, 1, nonce, hello);
    f_send(S, 1, hello, sizeof hello);
    run(&h, NULL, 20);
    MP_CHECK(raw_next(S, 1, buf, sizeof buf) == 0);
    /* data before the proof is dropped */
    uint8_t early[3] = { MP_PKT_JSON, '{', '}' };
    f_send(J, 1, early, 3);
    mp_hs_joiner_start(&hs, KEY, strlen(KEY), 2, 1, nonce, hello);
    f_send(J, 1, hello, sizeof hello);
    run(&h, NULL, 20);
    MP_CHECK(h.npkt == 0 && raw_next(J, 1, ch, sizeof ch) == MP_HS_CHALLENGE_BYTES && ch[0] == MP_STEAM_CHALLENGE);
    MP_CHECK(mp_hs_joiner_answer(&hs, &w, ch, sizeof ch, a, auth, NULL) == MP_OK);
    f_send(J, 1, auth, sizeof auth);
    run(&h, NULL, 20);
    MP_CHECK(h.nconn == 1 && raw_next(J, 1, buf, sizeof buf) == MP_HS_ACCEPT_BYTES && mp_hs_joiner_proved(&hs, buf, MP_HS_ACCEPT_BYTES) == MP_OK);
    /* the same Auth again finds no open challenge: no second Accept */
    f_send(J, 1, auth, sizeof auth);
    run(&h, NULL, 20);
    MP_CHECK(h.nconn == 1 && raw_next(J, 1, buf, sizeof buf) == 0);
    /* a Hello again replaces the old session once the code is proven */
    mp_hs_joiner_start(&hs, KEY, strlen(KEY), 2, 1, nonce, hello);
    f_send(J, 1, hello, sizeof hello);
    run(&h, NULL, 20);
    MP_CHECK(raw_next(J, 1, ch, sizeof ch) == MP_HS_CHALLENGE_BYTES && mp_hs_joiner_answer(&hs, &w, ch, sizeof ch, a, auth, NULL) == MP_OK);
    f_send(J, 1, auth, sizeof auth);
    run(&h, NULL, 20);
    MP_CHECK(h.nclosed == 1 && h.why == MP_WHY_REMOTE && h.nconn == 2);
    /* silence: the host lets go after the idle time */
    run(&h, NULL, MP_STEAM_IDLE_TIMEOUT_MS + 100);
    MP_CHECK(h.nclosed == 2 && h.why == MP_WHY_UNREACHABLE);
    /* a Hello flood from a friend is rated by the guard */
    unsigned answered = 0;
    while (raw_next(J, 1, buf, sizeof buf))
        ;
    for (unsigned k = 0; k < 40; k++) {
        f_send(J, 1, hello, sizeof hello);
        run(&h, NULL, 10);
        while (raw_next(J, 1, buf, sizeof buf))
            answered++;
    }
    MP_CHECK(answered > 0 && answered < 40);
    close_end(&h);
}

static void full_buffer_and_stall(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME);
    befriend(H, J);
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 300);
    MP_CHECK(h.nconn == 1);
    J->cap = 400 * 1024;
    big[0] = MP_PKT_SNAPSHOT;
    /* the queue holds one 300 KB message at a time: a full queue is offered again next round, never waited for */
    unsigned full = 0;
    for (int i = 0; i < 3; i++) {
        int r;
        while ((r = h.t.ops->send(&h.t, h.peer, MP_SEND_SNAPSHOT, big, 300 * 1024)) == MP_E_FULL) {
            full++;
            run(&h, &j, 10);
        }
        MP_CHECK(r == MP_OK);
    }
    run(&h, &j, 100);
    MP_CHECK(full > 0);
    MP_CHECK(j.npkt == 3 && h.nclosed == 0);
    /* a joiner that takes nothing for 10 s: the host closes the link instead of waiting */
    MP_CHECK(h.t.ops->send(&h.t, h.peer, MP_SEND_SNAPSHOT, big, 300 * 1024) == MP_OK);
    MP_CHECK(h.t.ops->send(&h.t, h.peer, MP_SEND_STATE, big, 200 * 1024) == MP_OK);
    for (unsigned t = 0; t < 11000; t += 10) {
        clock_ms += 10;
        drain(&h);
        f_send(J, 1, (const uint8_t[]){ MP_STEAM_PING }, 1);   /* alive, but reads nothing */
    }
    MP_CHECK(h.nclosed == 1 && h.why == MP_WHY_UNREACHABLE);
    mp_steam_stats s;
    mp_steam_stats_get(&h.t, &s);
    MP_CHECK(s.steam_full > 0 && s.peers == 0 && J->limit_hits > 0);
    close_end(&h);
    close_end(&j);
}

static void invitation_with_token(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "Guest", GAME), *X = add(3, "X", GAME);
    befriend(H, J);
    befriend(X, J);
    end h, j;
    host_up(&h, H, 1);
    run(&h, NULL, 20);
    MP_CHECK(mp_steam_invite(&h.t, 2) == MP_OK);
    MP_CHECK(J->njoin == 1 && J->join_from[0] == 1 && strlen(J->join_connect[0]) == 6 + 1 + 1 + 32);
    MP_CHECK(!on_wire(J->join_connect[0] + 8, 32));   /* the token goes in the invitation, never over the messages */
    /* the guest: the join request becomes host and token; the token, not the code, is the key */
    mp_steam_api ga = api_of(J);
    int seen = 0, has_tok = 0;
    uint64_t host = 0;
    char tok[33], key[MP_INVITE_KEY_MAX + 1];
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 1 && host == 1 && has_tok);
    mp_invite_key_for(key, tok);
    open_end(&j, J, 0);
    join(&j, host, key);
    run(&h, &j, 300);
    MP_CHECK(j.nconn == 1 && h.nconn == 1);
    /* hours later the same token still opens the door (admitted for the rest of the host run) */
    j.t.ops->close(&j.t, j.peer, 0);
    clock_ms += 3ull * 3600 * 1000;
    run(&h, &j, 30);
    join(&j, host, key);
    run(&h, &j, 300);
    MP_CHECK(j.nconn == 2);
    j.t.ops->close(&j.t, j.peer, 0);
    run(&h, &j, 30);
    /* the host restarts: the token is void; the guest's spare key (the code) gets in, the same host is asked again */
    close_end(&h);
    host_up(&h, H, 1);
    run(&h, NULL, 20);
    close_end(&j);
    open_end(&j, J, 0);
    MP_CHECK(mp_steam_join_opts(&j.t, 0, KEY, strlen(KEY), 0) == MP_OK);
    join(&j, host, key);
    run(&h, &j, 1000);
    MP_CHECK(j.nconn == 1 && j.peer_id == 1);
    j.t.ops->close(&j.t, j.peer, 0);
    run(&h, &j, 30);
    /* a wrong guess at a pending token voids it (one free guess), the code opens the door next */
    MP_CHECK(mp_steam_invite(&h.t, 2) == MP_OK);
    J->njoin = 0;
    close_end(&j);
    open_end(&j, J, 0);
    join(&j, 1, WKEY);
    run(&h, &j, 1000);
    MP_CHECK(j.why == MP_WHY_WRONG_CODE);
    join(&j, 1, KEY);
    run(&h, &j, 1000);
    MP_CHECK(j.nconn == 1);
    /* Steam refuses: the token is void */
    H->invite_ok = 0;
    MP_CHECK(mp_steam_invite(&h.t, 2) == MP_E_IO);
    MP_CHECK(mp_steam_invite(&j.t, 1) == MP_E_STATE);
    close_end(&h);
    close_end(&j);
    (void)X;
}

static void join_requests_are_checked(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "Guest", GAME), *S = add(3, "Stranger", GAME);
    befriend(H, J);
    mp_steam_api ga = api_of(J);
    int seen = 0, has_tok = 0;
    uint64_t host = 0;
    char tok[33];
    const char *bad[] = { "momi2 1", "momi1 3", "momi1 1 xyz", "" };
    uint64_t from[] = { 1, 1, 1, 1 };
    for (unsigned i = 0; i < 4; i++) {
        J->join_from[J->njoin] = from[i];
        strcpy(J->join_connect[J->njoin++], bad[i]);
    }
    J->join_from[J->njoin] = 3;   /* from a stranger, naming themselves */
    strcpy(J->join_connect[J->njoin++], "momi1 3");
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 0 && host == 0 && seen == 1);
    J->join_from[J->njoin] = 1;
    strcpy(J->join_connect[J->njoin++], "momi1 1");
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 1 && host == 1 && !has_tok);
    /* the launch line of a cold start counts once */
    strcpy(J->launch, "game.exe +connect momi1 1 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    seen = 0;
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 1 && host == 1 && has_tok);
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 0);
    J->up = 0;
    seen = 0;
    MP_CHECK(mp_steam_join_poll(&ga, NULL, &seen, &host, tok, &has_tok) == 0 && seen == 0);
    (void)S;
}

/* Steam's networking thread outlives SteamAPI_Shutdown: every session must be closed before (relay SEGV 12.12.2026) */
static unsigned many_next, many_closed[200];
static long many_recv(void *c, uint64_t *from, uint8_t *buf, uint32_t cap)
{
    if (many_next >= 100)
        return f_recv(c, from, buf, cap);
    *from = 100 + many_next++;
    buf[0] = MP_STEAM_PING;
    return 1;
}
static int many_friend(void *c, uint64_t id) { (void)c; (void)id; return 1; }
static void many_close(void *c, uint64_t id)
{
    if (id >= 100 && id < 200)
        many_closed[id - 100]++;
    else
        f_close(c, id);
}

static void stop_closes_every_session(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME), *J = add(2, "J", GAME);
    befriend(H, J);
    end h, j;
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 300);
    MP_CHECK(h.nconn == 1 && j.nconn == 1 && H->nclosed == 0 && J->nclosed == 0);
    close_end(&j);   /* the game closes on the joiner's side: Bye, then the session is closed */
    MP_CHECK(J->nclosed == 1 && J->closed[0] == 1);
    run(&h, NULL, 30);
    MP_CHECK(h.nclosed == 1 && h.why == MP_WHY_REMOTE);
    h.t.ops->stop(&h.t);
    MP_CHECK(H->nclosed == 1 && H->closed[0] == 2);
    close_end(&h);   /* a second stop closes nothing twice */
    MP_CHECK(H->nclosed == 1);

    /* with a partner connected, a hundred more friends write to the host: at most ST_TOUCHED are kept, the rest closed at
     * once, each exactly once in all, and never the live partner */
    net_reset();
    H = add(1, "Host", GAME);
    J = add(2, "J", GAME);
    befriend(H, J);
    host_up(&h, H, 1);
    open_end(&j, J, 0);
    join(&j, 0, KEY);
    run(&h, &j, 300);
    MP_CHECK(h.nconn == 1 && j.nconn == 1);
    h.api.recv = many_recv;
    h.api.is_friend = many_friend;
    h.api.close = many_close;
    many_next = 0;
    memset(many_closed, 0, sizeof many_closed);
    run(&h, &j, 20);
    unsigned during = 0;
    for (unsigned i = 0; i < 100; i++)
        during += many_closed[i];
    MP_CHECK(many_next == 100 && during == 37 && H->nclosed == 0);   /* 64 kept: the partner and 63 of the hundred */
    uint8_t p[3] = { MP_PKT_JSON, '{', '}' };
    MP_CHECK(j.t.ops->send(&j.t, j.peer, MP_SEND_STATE, p, 3) == MP_OK);
    run(&h, &j, 30);
    MP_CHECK(h.npkt == 1 && h.nclosed == 0);
    close_end(&h);
    for (unsigned i = 0; i < 100; i++)
        MP_CHECK(many_closed[i] == 1);
    MP_CHECK(H->nclosed == 1 && H->closed[0] == 2);
    close_end(&j);
}

static void setup_errors(void)
{
    net_reset();
    fnode *H = add(1, "Host", GAME);
    mp_steam_api a = api_of(H);
    mp_steam_cfg cfg;
    mp_steam_cfg_default(&cfg);
    MP_CHECK(mp_steam_mem_bytes(&cfg) == 0);   /* no api */
    cfg.api = &a;
    size_t need = mp_steam_mem_bytes(&cfg);
    void *mem = aligned_alloc(16, need);
    mp_transport t;
    MP_CHECK(mp_steam_init(&t, mem, need - 16, &cfg) == MP_E_FULL);
    MP_CHECK(mp_steam_init(&t, (uint8_t *)mem + 8, need, &cfg) == MP_E_ARG);
    a.invite = NULL;
    MP_CHECK(mp_steam_init(&t, mem, need, &cfg) == MP_E_ARG);
    a = api_of(H);
    a.close = NULL;
    MP_CHECK(mp_steam_init(&t, mem, need, &cfg) == MP_E_ARG);
    a = api_of(H);
    MP_CHECK(mp_steam_init(&t, mem, need, &cfg) == MP_OK && t.kind == MP_TR_STEAM && t.throttles_states == 1 &&
             t.max_packet == MP_STEAM_MAX_MESSAGE_BYTES && t.ops->socks(&t, NULL, 0) == 0);
    mp_tr_target at = { 0 };
    MP_CHECK(t.ops->listen(&t, &at, KEY, 0) == MP_E_ARG);
    MP_CHECK(t.ops->listen(&t, &at, KEY, strlen(KEY)) == MP_OK);
    MP_CHECK(t.ops->listen(&t, &at, KEY, strlen(KEY)) == MP_E_STATE);
    MP_CHECK(t.ops->connect(&t, &at, KEY, strlen(KEY)) == MP_E_STATE);
    MP_CHECK(mp_steam_join_opts(&t, 0, NULL, 0, 0) == MP_E_STATE);
    MP_CHECK(mp_steam_invite(&t, 2) == MP_E_STATE);   /* Steam not seen yet by a tick */
    t.ops->stop(&t);
    free(mem);
}

#ifndef _WIN32
/* ================================================================ over the lab double: harness processes */
#include "../../shim-spike/labfake_msgs.c"
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/stat.h>
#include <signal.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
extern char **environ;

static void msleep(unsigned ms)
{
    struct timespec ts = { ms / 1000u, (long)(ms % 1000u) * 1000000L };
    nanosleep(&ts, NULL);
}

#define SAY(...) do { printf(__VA_ARGS__); fflush(stdout); } while (0)

typedef struct popts {
    int host, echo, room, wait_invite, close_after, attempts;
    unsigned seconds;
    const char *dir, *name, *key, *send_file, *spare;
    uint64_t id, invite, partner;
    mp_labfake_friend fr[8];
    unsigned nfr;
} popts;

static uint8_t *read_file(const char *path, uint32_t *len)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *b = n > 0 && n <= (long)MP_STEAM_MAX_MESSAGE_BYTES ? malloc((size_t)n) : NULL;
    if (!b || fread(b, 1, (size_t)n, f) != (size_t)n) {
        fclose(f);
        free(b);
        return NULL;
    }
    fclose(f);
    *len = (uint32_t)n;
    return b;
}

static int parse_peer(int argc, char **argv, popts *o)
{
    memset(o, 0, sizeof *o);
    o->room = 1;
    o->attempts = 1;
    o->seconds = 60;
    if (argc < 7)
        return 0;
    o->host = !strcmp(argv[2], "host");
    o->dir = argv[3];
    o->id = strtoull(argv[4], NULL, 10);
    o->name = argv[5];
    o->key = argv[6];
    for (int i = 7; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "--echo")) { o->echo = 1; continue; }
        if (!strcmp(a, "--wait-invite")) { o->wait_invite = 1; continue; }
        if (i + 1 >= argc)
            return 0;
        const char *v = argv[++i];
        if (!strcmp(a, "--friend") && o->nfr < 8) {
            mp_labfake_friend *f = &o->fr[o->nfr++];
            char *end;
            f->id = strtoull(v, &end, 10);
            const char *colon = strchr(end + 1, ':');
            if (*end != ':' || !colon)
                return 0;
            snprintf(f->name, sizeof f->name, "%.*s", (int)(colon - end - 1), end + 1);
            f->app = (uint32_t)strtoul(colon + 1, NULL, 10);
        } else if (!strcmp(a, "--send")) o->send_file = v;
        else if (!strcmp(a, "--room")) o->room = atoi(v);
        else if (!strcmp(a, "--seconds")) o->seconds = (unsigned)atoi(v);
        else if (!strcmp(a, "--close-after")) o->close_after = atoi(v);
        else if (!strcmp(a, "--attempts")) o->attempts = atoi(v);
        else if (!strcmp(a, "--invite")) o->invite = strtoull(v, NULL, 10);
        else if (!strcmp(a, "--partner")) o->partner = strtoull(v, NULL, 10);
        else if (!strcmp(a, "--spare")) o->spare = v;
        else return 0;
    }
    return o->id != 0;
}

static int peer_end(mp_transport *t, void *mem, uint8_t *send_buf, mp_labfake *lf, int code)
{
    if (t->ops)
        t->ops->stop(t);
    free(mem);
    free(send_buf);
    if (lf->fd >= 0)
        close(lf->fd);
    return code;
}

static int run_peer(int argc, char **argv)
{
    static popts o;
    if (!parse_peer(argc, argv, &o)) {
        fprintf(stderr, "usage: test_steam --peer host|join DIR ID NAME KEY [--friend ID:NAME:APP]... [options]\n");
        return 2;
    }
    static mp_labfake lf;
    mp_steam_api api;
    if (mp_labfake_open(&lf, o.dir, o.id, o.name, GAME, o.fr, o.nfr, &api) != MP_OK) {
        fprintf(stderr, "cannot open the lab double in %s\n", o.dir);
        return 2;
    }
    uint32_t send_len = 0;
    uint8_t *send_buf = o.send_file ? read_file(o.send_file, &send_len) : NULL;
    if (o.send_file && !send_buf)
        return 2;
    mp_steam_cfg cfg;
    mp_steam_cfg_default(&cfg);
    cfg.api = &api;
    size_t need = mp_steam_mem_bytes(&cfg);
    void *mem = aligned_alloc(16, need);
    mp_transport t = { 0 };
    if (mp_steam_init(&t, mem, need, &cfg) != MP_OK)
        return peer_end(&t, mem, send_buf, &lf, 2);
    mp_tr_target target = { 0 };
    char key[MP_INVITE_KEY_MAX + 1];
    const char *use_key = o.key;
    if (o.wait_invite) {   /* the guest's wait mode: a join request names the host and carries the token */
        int seen = 0, has_tok = 0;
        uint64_t host = 0;
        char tok[33];
        uint64_t until = plat_mono_ms() + 1000ull * o.seconds;
        SAY("READY\n");
        while (!mp_steam_join_poll(&api, NULL, &seen, &host, tok, &has_tok)) {
            if (plat_mono_ms() > until) {
                SAY("TIMEOUT\n");
                return peer_end(&t, mem, send_buf, &lf, 3);
            }
            msleep(5);
        }
        SAY("INVITATION %s\n", has_tok ? "token" : "plain");
        target.steam_id = host;
        if (has_tok) {
            mp_invite_key_for(key, tok);
            use_key = key;
            mp_steam_join_opts(&t, 0, o.key, strlen(o.key), 1);
        }
    } else {
        target.steam_id = o.partner;
        if (o.spare)
            mp_steam_join_opts(&t, 0, o.spare, strlen(o.spare), 0);
    }
    int r = o.host ? t.ops->listen(&t, &target, o.key, strlen(o.key)) : t.ops->connect(&t, &target, use_key, strlen(use_key));
    if (r != MP_OK)
        return peer_end(&t, mem, send_buf, &lf, 2);
    if (o.host)
        t.ops->set_room(&t, o.room);
    if (!o.wait_invite)
        SAY("READY\n");
    uint64_t end_at = plat_mono_ms() + 1000ull * o.seconds;
    int got = 0, left = o.attempts, invited = 0;
    uint64_t next_invite = 0;
    for (;;) {
        t.ops->tick(&t, plat_mono_ms());
        if (o.host && o.invite && !invited && plat_mono_ms() >= next_invite) {
            int ir = mp_steam_invite(&t, o.invite);   /* the guest's double may not be up yet: again in 200 ms */
            next_invite = plat_mono_ms() + 200;
            if (ir == MP_OK) {
                invited = 1;
                SAY("INVITED %d\n", ir);
            }
        }
        mp_tr_event ev;
        while (t.ops->next(&t, &ev)) {
            if (ev.type == MP_EV_CONNECTED) {
                SAY("CONNECTED %.*s %llu\n", (int)ev.len, (const char *)ev.data, (unsigned long long)ev.peer_id);
                if (send_buf && t.ops->send(&t, ev.peer, MP_SEND_STATE, send_buf, send_len) == MP_OK)
                    SAY("SENT %u %016llx\n", send_len, (unsigned long long)fnv64(send_buf, send_len));
            } else if (ev.type == MP_EV_PACKET) {
                got++;
                SAY("PACKET %u %016llx\n", ev.len, (unsigned long long)fnv64(ev.data, ev.len));
                if (o.close_after && got >= o.close_after) {
                    t.ops->close(&t, ev.peer, 0);
                    SAY("CLOSING\n");
                } else if (o.echo) {
                    t.ops->send(&t, ev.peer, MP_SEND_STATE, ev.data, ev.len);
                }
            } else if (ev.type == MP_EV_CLOSED) {
                SAY("CLOSED %d %d\n", ev.why, ev.final);
                if (o.host)
                    continue;
                if (ev.final || --left <= 0)
                    return peer_end(&t, mem, send_buf, &lf, 0);
                t.ops->connect(&t, &target, use_key, strlen(use_key));
            } else if (ev.type == MP_EV_STATUS) {
                SAY("STATUS %d\n", ev.why);
            }
        }
        if (plat_mono_ms() > end_at) {
            SAY("TIMEOUT\n");
            return peer_end(&t, mem, send_buf, &lf, 3);
        }
        msleep(2);
    }
}

static pid_t spawn(char *const *args, const char *out)
{
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_addopen(&fa, 1, out, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    pid_t pid = 0;
    if (posix_spawn(&pid, "/proc/self/exe", &fa, NULL, args, environ) != 0)
        pid = 0;
    posix_spawn_file_actions_destroy(&fa);
    return pid;
}

static int wait_exit(pid_t pid, unsigned seconds)
{
    int st = 0;
    for (unsigned k = 0; k < seconds * 100; k++) {
        if (waitpid(pid, &st, WNOHANG) == pid)
            return WIFEXITED(st) ? WEXITSTATUS(st) : 99;
        msleep(10);
    }
    kill(pid, SIGKILL);
    waitpid(pid, &st, 0);
    return 98;
}

static int file_has(const char *path, const char *needle)
{
    static char buf[16384];
    FILE *f = fopen(path, "r");
    if (!f)
        return 0;
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = 0;
    return strstr(buf, needle) != NULL;
}

/* host 1 and joiner 2 as two processes of this program; returns the joiner's exit code */
static int pair(const char *dir, char *const *host_args, char *const *join_args, const char *ho, const char *jo)
{
    pid_t h = spawn(host_args, ho);
    msleep(200);
    pid_t j = spawn(join_args, jo);
    int jr = j ? wait_exit(j, 30) : 97;
    msleep(300);   /* the host reads the joiner's last Bye before it is stopped */
    if (h) {
        kill(h, SIGTERM);
        wait_exit(h, 5);
    }
    (void)dir;
    return jr;
}

static void two_processes(void)
{
    char dir[] = "/tmp/mpsb-XXXXXX", pkt[600], ho[600], jo[600];
    if (!mkdtemp(dir)) {
        MP_CHECK(!"mkdtemp");
        return;
    }
    snprintf(pkt, sizeof pkt, "%s/pkt", dir);
    snprintf(ho, sizeof ho, "%s/host.out", dir);
    snprintf(jo, sizeof jo, "%s/join.out", dir);
    FILE *f = fopen(pkt, "wb");
    static uint8_t p[200000];
    p[0] = MP_PKT_JSON;
    for (size_t i = 1; i < sizeof p; i++)
        p[i] = (uint8_t)(i * 7);
    fwrite(p, 1, sizeof p, f);
    fclose(f);
    char hash[40];
    snprintf(hash, sizeof hash, "PACKET 200000 %016llx", (unsigned long long)fnv64(p, sizeof p));

    /* 1. connect over the double, a 200 KB packet there and back (fragments of the bridge), then the joiner leaves */
    char *h1[] = { "test_steam", "--peer", "host", dir, "1", "Host", KEY, "--friend", "2:Guest:0", "--echo", "--seconds", "30", NULL };
    char *j1[] = { "test_steam", "--peer", "join", dir, "2", "Guest", KEY, "--friend", "1:Host:2142790", "--friend", "3:Other:480",
                   "--send", pkt, "--close-after", "1", "--seconds", "20", NULL };
    MP_CHECK(pair(dir, h1, j1, ho, jo) == 0);
    MP_CHECK(file_has(jo, "CONNECTED steam:Host 1") && file_has(jo, hash) && file_has(jo, "CLOSED 0 0"));
    MP_CHECK(file_has(ho, "CONNECTED steam:Guest 2") && file_has(ho, hash) && file_has(ho, "CLOSED 1 0"));

    /* 2. a wrong code three times: refused, the third time for good */
    char *h2[] = { "test_steam", "--peer", "host", dir, "1", "Host", KEY, "--friend", "2:Guest:0", "--seconds", "30", NULL };
    char *j2[] = { "test_steam", "--peer", "join", dir, "2", "Guest", WKEY, "--friend", "1:Host:2142790", "--attempts", "5",
                   "--seconds", "20", NULL };
    MP_CHECK(pair(dir, h2, j2, ho, jo) == 0);
    MP_CHECK(file_has(jo, "CLOSED 3 0") && file_has(jo, "CLOSED 3 1") && !file_has(jo, "CONNECTED") && !file_has(ho, "CONNECTED"));

    /* 3. the host invites the guest: the join request carries the token, which opens the door without the code */
    char *h3[] = { "test_steam", "--peer", "host", dir, "1", "Host", KEY, "--friend", "2:Guest:0", "--invite", "2", "--echo",
                   "--seconds", "30", NULL };
    char *j3[] = { "test_steam", "--peer", "join", dir, "2", "Guest", WKEY, "--friend", "1:Host:2142790", "--wait-invite",
                   "--send", pkt, "--close-after", "1", "--seconds", "20", NULL };
    MP_CHECK(pair(dir, h3, j3, ho, jo) == 0);
    MP_CHECK(file_has(ho, "INVITED 0") && file_has(jo, "INVITATION token") && file_has(jo, "CONNECTED steam:Host 1") &&
             file_has(jo, hash));

    /* 4. session full: turned away with its reason */
    char *h4[] = { "test_steam", "--peer", "host", dir, "1", "Host", KEY, "--friend", "2:Guest:0", "--room", "0", "--seconds", "30", NULL };
    char *j4[] = { "test_steam", "--peer", "join", dir, "2", "Guest", KEY, "--friend", "1:Host:2142790", "--seconds", "20", NULL };
    MP_CHECK(pair(dir, h4, j4, ho, jo) == 0);
    MP_CHECK(file_has(jo, "CLOSED 4 0"));

    const char *rm[] = { "pkt", "host.out", "join.out", "1", "2" };
    char path[700];
    for (unsigned i = 0; i < sizeof rm / sizeof *rm; i++) {
        snprintf(path, sizeof path, "%s/%s", dir, rm[i]);
        unlink(path);
    }
    rmdir(dir);
}

static int run_clean(const char *hex)
{
    uint8_t in[MP_INVITE_NAME_IN_MAX];
    size_t n = 0;
    for (; hex[0] && hex[1] && n < sizeof in; hex += 2) {
        unsigned v;
        if (sscanf(hex, "%2x", &v) != 1)
            return 2;
        in[n++] = (uint8_t)v;
    }
    char out[MP_INVITE_NAME_MAX + 1];
    size_t m = mp_invite_clean_name(in, n, out, sizeof out);
    for (size_t i = 0; i < m; i++)
        printf("%02x", (uint8_t)out[i]);
    printf("\n");
    return 0;
}
#endif

int main(int argc, char **argv)
{
#ifndef _WIN32
    if (argc > 1 && !strcmp(argv[1], "--peer"))
        return run_peer(argc, argv);
    if (argc > 2 && !strcmp(argv[1], "--clean"))
        return run_clean(argv[2]);
#endif
    (void)argc;
    (void)argv;
    setup_errors();
    connects_and_packets_flow();
    wrong_code_and_full();
    host_with_another_code_is_not_trusted();
    friends_are_tried_in_turn();
    no_partner_and_explicit_partner();
    steam_off();
    ends_after_auth_count_as_misses();
    full_host_refuses_before_the_auth();
    strangers_replays_and_early_data();
    full_buffer_and_stall();
    invitation_with_token();
    join_requests_are_checked();
    stop_closes_every_session();
    net_reset();
#ifndef _WIN32
    two_processes();
#endif
    return mp_test_done("test_steam");
}
