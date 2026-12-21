/* udp_lnl.c: the LiteNetLib subset in C. Part 1 runs two or more transports over a simulated network (virtual clock, loss, duplicates,
 * reordering, partitions) through the mp_udp_io seam: connect, wrong version, session full, wrong codes and the lock, 1 MiB messages
 * under 10 % loss, classes, disconnect, timeouts, the pre-proof limits, malformed input, protocol violations. Part 2 is one round over
 * real loopback sockets. With arguments the same binary is a helper for tests/interop_udp.sh and CNetUdpTests.cs:
 *   test_udp --peer host PORT KEY [--send FILE] [--room 0|1]    echo host (prints CONNECTED / PACKET len hash / CLOSED why final)
 *   test_udp --peer join IP PORT KEY [--send FILE] [--version V]
 *   test_udp --proxy LISTEN_PORT TARGET_PORT LOSS_PERCENT [SEED]  UDP forwarder on loopback with loss, duplicates and reordering.
 * The helper peer speaks the relay's plain udp/2 (cfg.plain, PF-12): the C# relay is the oracle of the LiteNetLib layer only. */
#define _GNU_SOURCE
#include "../codec.h"
#include "../handshake.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include "../udp_lnl.h"
#include "mp_test.h"
#include "../lnl_chan.h"
#ifndef _WIN32
#include <malloc.h>
#endif
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <unistd.h>
#endif

/* ---------------------------------------------------------------- simulated network */
#define STEP_MS 5u
#define MAX_NODES 24
#define MAX_PK 4096
#define MAX_EV 128
#define MAX_MSG 64

typedef struct sim_pkt { uint64_t at, order; int to; plat_addr from; uint16_t len; uint8_t d[1500]; uint8_t used; } sim_pkt;
typedef struct ev_rec { uint32_t type, peer; uint8_t why, final; char label[96]; } ev_rec;
typedef struct msg_rec { uint32_t peer, len; uint8_t *d; uint64_t at; } msg_rec;
struct sim;
typedef struct node {
    struct sim *s;
    int idx, live;
    plat_addr addr;
    mp_transport t;
    mp_udp_cfg cfg;
    mp_udp_io io;
    void *mem;
    char key[64];
    ev_rec ev[MAX_EV];
    int nev;
    msg_rec msg[MAX_MSG];
    int nmsg;
    int discard;        /* raw node that drops what it is sent */
} node;
typedef struct sim {
    uint64_t now, rng, order, sent, lost;
    sim_pkt *pk;
    node *nodes[MAX_NODES];
    int nn, loss_pct, dup_pct, cut;
    unsigned latency, jitter;
} sim;

static uint64_t rnd(sim *s)
{
    s->rng ^= s->rng << 13; s->rng ^= s->rng >> 7; s->rng ^= s->rng << 17;
    return s->rng;
}

static plat_addr mkaddr(unsigned a, unsigned b, unsigned c, unsigned d, unsigned port)
{
    plat_addr x;
    memset(&x, 0, sizeof x);
    x.family = 4; x.port = (uint16_t)port;
    x.ip[0] = (uint8_t)a; x.ip[1] = (uint8_t)b; x.ip[2] = (uint8_t)c; x.ip[3] = (uint8_t)d;
    return x;
}

static int same_addr(const plat_addr *a, const plat_addr *b)
{
    return a->family == b->family && a->port == b->port && memcmp(a->ip, b->ip, 16) == 0;
}

static int sim_send(void *ctx, const plat_addr *to, const void *buf, size_t len)
{
    node *n = ctx;
    sim *s = n->s;
    s->sent++;
    if (len > 1500)
        return MP_E_LIMIT;
    int dest = -1;
    for (int i = 0; i < s->nn; i++)
        if (same_addr(&s->nodes[i]->addr, to)) { dest = i; break; }
    if (dest >= 0 && s->nodes[dest]->discard) { s->lost++; return MP_OK; }
    if (dest < 0 || s->cut || (int)(rnd(s) % 100) < s->loss_pct) { s->lost++; return MP_OK; }
    for (int copy = 0; copy < 2; copy++) {
        if (copy == 1 && (int)(rnd(s) % 100) >= s->dup_pct)
            break;
        for (int k = 0; k < MAX_PK; k++) {
            sim_pkt *p = &s->pk[k];
            if (p->used)
                continue;
            p->used = 1; p->to = dest; p->from = n->addr; p->len = (uint16_t)len;
            memcpy(p->d, buf, len);
            p->at = s->now + s->latency + (s->jitter ? rnd(s) % (s->jitter + 1u) : 0u) + (copy ? 7u : 0u);
            p->order = s->order++;
            break;
        }
    }
    return MP_OK;
}

static long sim_recv(void *ctx, plat_addr *from, void *buf, size_t cap)
{
    node *n = ctx;
    sim *s = n->s;
    sim_pkt *best = NULL;
    for (int k = 0; k < MAX_PK; k++) {
        sim_pkt *p = &s->pk[k];
        if (p->used && p->to == n->idx && p->at <= s->now && (!best || p->at < best->at || (p->at == best->at && p->order < best->order)))
            best = p;
    }
    if (!best)
        return MP_E_AGAIN;
    best->used = 0;
    if (best->len > cap)
        return MP_E_LIMIT;
    *from = best->from;
    memcpy(buf, best->d, best->len);
    return best->len;
}

static void sim_init(sim *s, unsigned latency)
{
    memset(s, 0, sizeof *s);
    s->pk = calloc(MAX_PK, sizeof *s->pk);
    s->rng = 0x9E3779B97F4A7C15ULL;
    s->latency = latency;
    s->now = 100000;
}

static void sim_free(sim *s)
{
    for (int i = 0; i < s->nn; i++) {
        node *n = s->nodes[i];
        for (int k = 0; k < n->nmsg; k++)
            free(n->msg[k].d);
        free(n->mem);
        free(n);
    }
    free(s->pk);
}

static node *add_node(sim *s, plat_addr addr, const char *key, const mp_udp_cfg *cfg)
{
    node *n = calloc(1, sizeof *n);
    n->s = s; n->idx = s->nn; n->addr = addr;
    strncpy(n->key, key, sizeof n->key - 1);
    s->nodes[s->nn++] = n;
    if (cfg)
        n->cfg = *cfg;
    else
        mp_udp_cfg_default(&n->cfg);
    n->io.recv = sim_recv; n->io.send = sim_send; n->io.ctx = n;
    n->cfg.io = &n->io;
    n->cfg.seed = 0x5eed0000u + (uint64_t)n->idx;
    for (int i = 0; i < MP_SEND_CLASSES; i++)
        if (n->cfg.ring_bytes[i] == 0 && !cfg)
            n->cfg.ring_bytes[i] = MP_UDP_RING_DEFAULT;
    size_t need = mp_udp_mem_bytes(&n->cfg);
    n->mem = aligned_alloc(16, need);
    memset(n->mem, 0xA5, need);   /* uninitialised use would show */
    MP_CHECK(mp_udp_init(&n->t, n->mem, need, &n->cfg) == MP_OK);
    n->live = 1;
    return n;
}

static node *add_raw(sim *s, plat_addr addr)
{
    node *n = calloc(1, sizeof *n);
    n->s = s; n->idx = s->nn; n->addr = addr;
    s->nodes[s->nn++] = n;
    return n;
}

static int raw_take(node *n, uint8_t *out, size_t cap, plat_addr *from)   /* a raw node reads like a transport */
{
    long r = sim_recv(n, from, out, cap);
    return r >= 0 ? (int)r : -1;
}

static void poll_node(node *n)
{
    mp_tr_event ev;
    while (n->t.ops->next(&n->t, &ev)) {
        if (ev.type == MP_EV_PACKET) {
            if (n->nmsg < MAX_MSG) {
                msg_rec *m = &n->msg[n->nmsg++];
                m->peer = ev.peer; m->len = ev.len; m->at = n->s->now;
                m->d = malloc(ev.len);
                memcpy(m->d, ev.data, ev.len);
            }
        } else if (n->nev < MAX_EV) {
            ev_rec *e = &n->ev[n->nev++];
            e->type = ev.type; e->peer = ev.peer; e->why = ev.why; e->final = ev.final;
            e->label[0] = 0;
            if (ev.type == MP_EV_CONNECTED && ev.len < sizeof e->label) {
                memcpy(e->label, ev.data, ev.len);
                e->label[ev.len] = 0;
            }
        }
    }
}

static void advance(sim *s, unsigned ms)
{
    for (unsigned i = 0; i < ms; i += STEP_MS) {
        s->now += STEP_MS;
        for (int k = 0; k < s->nn; k++) {
            node *n = s->nodes[k];
            if (n->live && n->t.ops) {
                n->t.ops->tick(&n->t, s->now);
                poll_node(n);
            }
        }
    }
}

static int count_ev(const node *n, uint32_t type)
{
    int c = 0;
    for (int i = 0; i < n->nev; i++)
        c += n->ev[i].type == type;
    return c;
}

static const ev_rec *nth_ev(const node *n, uint32_t type, int nth)
{
    for (int i = 0; i < n->nev; i++)
        if (n->ev[i].type == type && nth-- == 0)
            return &n->ev[i];
    return NULL;
}

/* run until n has at least want events of type, or max_ms passed; returns elapsed ms or -1 */
static int wait_ev(sim *s, node *n, uint32_t type, int want, unsigned max_ms)
{
    for (unsigned t = 0; t <= max_ms; t += STEP_MS) {
        if (count_ev(n, type) >= want)
            return (int)t;
        advance(s, STEP_MS);
    }
    return count_ev(n, type) >= want ? (int)max_ms : -1;
}

static int wait_msgs(sim *s, node *n, int want, unsigned max_ms)
{
    for (unsigned t = 0; t <= max_ms; t += STEP_MS) {
        if (n->nmsg >= want)
            return (int)t;
        advance(s, STEP_MS);
    }
    return n->nmsg >= want ? (int)max_ms : -1;
}

static void fill(uint8_t *b, uint32_t len, uint32_t seed)
{
    for (uint32_t i = 0; i < len; i++)
        b[i] = (uint8_t)(i * 131u + seed + (i >> 8) * 7u);
    if (len)
        b[0] = (uint8_t)seed;
}

static int same_pattern(const uint8_t *b, uint32_t len, uint32_t seed)
{
    uint8_t *e = malloc(len);
    fill(e, len, seed);
    int ok = memcmp(e, b, len) == 0;
    free(e);
    return ok;
}

static mp_tr_target target_of(plat_addr a)
{
    mp_tr_target t;
    memset(&t, 0, sizeof t);
    t.addr = a;
    return t;
}

static int do_listen(node *h, int room)
{
    mp_tr_target at = target_of(h->addr);
    int r = h->t.ops->listen(&h->t, &at, h->key, strlen(h->key));
    if (r == MP_OK)
        h->t.ops->set_room(&h->t, room);
    return r;
}

static int do_connect(node *j, plat_addr host)
{
    mp_tr_target to = target_of(host);
    return j->t.ops->connect(&j->t, &to, j->key, strlen(j->key));
}

static void node_stop(node *n)
{
    n->t.ops->stop(&n->t);
    mp_udp_stats st;
    mp_udp_stats_get(&n->t, &st);
    MP_CHECK(st.blocks_in_use == 0);
    MP_CHECK(st.peers == 0 && st.pending == 0);
}

static void clear_node(node *n)
{
    n->nev = 0;
    for (int k = 0; k < n->nmsg; k++)
        free(n->msg[k].d);
    n->nmsg = 0;
}

/* a connected pair: host listens at 10.0.0.1:7777, joiner comes from 10.0.0.2:40000 */
static const plat_addr HOST_ADDR = { 4, 7777, 0, { 10, 0, 0, 1 } };
static const plat_addr JOIN_ADDR = { 4, 40000, 0, { 10, 0, 0, 2 } };

static int connect_pair(sim *s, node *h, node *j)
{
    if (do_listen(h, 1) != MP_OK || do_connect(j, h->addr) != MP_OK)
        return 0;
    return wait_ev(s, h, MP_EV_CONNECTED, 1, 3000) >= 0 && wait_ev(s, j, MP_EV_CONNECTED, 1, 3000) >= 0;
}

/* ---------------------------------------------------------------- wire helpers written from the LiteNetLib reference, not from udp_lnl.c */
static void le16(uint8_t *p, unsigned v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static void le32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static void le64(uint8_t *p, uint64_t v) { for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static uint64_t rd64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = v << 8 | p[i]; return v; }

static size_t raw_request(uint8_t *o, const char *ver, uint64_t time, unsigned conn_num)
{
    size_t vl = ver ? strlen(ver) : 0;
    memset(o, 0, 18 + 16 + 2 + vl);
    o[0] = (uint8_t)(LNL_P_CONNECT_REQUEST | conn_num << 5);
    le32(o + 1, 13);
    le64(o + 5, time);
    le32(o + 13, 7);
    o[17] = 16;
    le16(o + 18, 2);   /* socket address: family, port (big endian), address */
    size_t n = 18 + 16;
    if (ver) {
        le16(o + n, (unsigned)vl + 1u);
        memcpy(o + n + 2, ver, vl);
        n += 2 + vl;
    }
    return n;
}

static void inject(sim *s, node *from, node *to, const void *d, size_t len)
{
    sim_send(from, &to->addr, d, len);
    (void)s;
}

/* returns the first datagram the raw node got whose property is prop, or 0 */
static int raw_find(node *r, int prop, uint8_t *out, size_t cap)
{
    uint8_t buf[1500];
    plat_addr from;
    int n, found = 0;
    while ((n = raw_take(r, buf, sizeof buf, &from)) >= 0)
        if (!found && n >= 1 && (buf[0] & 0x1f) == prop) {
            memcpy(out, buf, (size_t)n < cap ? (size_t)n : cap);
            found = n;
        }
    return found;
}

/* ---------------------------------------------------------------- tests */
static void test_connect_and_talk(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "code-A", NULL), *j = add_node(&s, JOIN_ADDR, "code-A", NULL);
    MP_CHECK(h->t.kind == MP_TR_UDP && h->t.max_packet == MP_MAX_UDP_MESSAGE_BYTES && !h->t.throttles_states);
    MP_CHECK(h->t.ops->socks(&h->t, NULL, 0) == 0);
    MP_CHECK(connect_pair(&s, h, j));
    const ev_rec *eh = nth_ev(h, MP_EV_CONNECTED, 0), *ej = nth_ev(j, MP_EV_CONNECTED, 0);
    MP_CHECK(eh && ej && eh->peer != 0 && ej->peer != 0);
    MP_CHECK(eh && strcmp(eh->label, "10.0.0.2:40000") == 0);
    MP_CHECK(ej && strcmp(ej->label, "10.0.0.1:7777") == 0);
    uint32_t hp = eh->peer, jp = ej->peer;
    uint8_t buf[4000];
    for (uint32_t len = 1; len <= 3000; len += 997) {
        fill(buf, len, 3);
        MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, buf, len) == MP_OK);
        MP_CHECK(j->t.ops->send(&j->t, jp, MP_SEND_CONTROL, buf, len) == MP_OK);
    }
    MP_CHECK(wait_msgs(&s, h, 4, 2000) >= 0 && wait_msgs(&s, j, 4, 2000) >= 0);
    uint32_t want[4] = { 1, 998, 1995, 2992 };
    for (int i = 0; i < 4 && i < h->nmsg && i < j->nmsg; i++) {
        MP_CHECK(h->msg[i].len == want[i] && same_pattern(h->msg[i].d, want[i], 3) && h->msg[i].peer == hp);
        MP_CHECK(j->msg[i].len == want[i] && same_pattern(j->msg[i].d, want[i], 3) && j->msg[i].peer == jp);
    }
    /* argument and state errors */
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, buf, 0) == MP_E_ARG);
    MP_CHECK(h->t.ops->send(&h->t, hp, 9, buf, 5) == MP_E_ARG);
    MP_CHECK(h->t.ops->send(&h->t, hp + 77, MP_SEND_STATE, buf, 5) == MP_E_STATE);
    MP_CHECK(h->t.ops->send(&h->t, 0, MP_SEND_STATE, buf, 5) == MP_E_STATE);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, buf, MP_MAX_UDP_MESSAGE_BYTES + 1u) == MP_E_LIMIT);
    mp_tr_target at = target_of(h->addr);
    MP_CHECK(h->t.ops->listen(&h->t, &at, "x", 1) == MP_E_STATE);
    MP_CHECK(h->t.ops->connect(&h->t, &at, "x", 1) == MP_E_STATE);
    MP_CHECK(j->t.ops->connect(&j->t, &at, "x", 1) == MP_E_STATE);
    MP_CHECK(j->t.ops->listen(&j->t, &at, "x", 1) == MP_E_STATE);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.peers == 1 && st.pending == 0 && st.violations == 0);
    node_stop(h); node_stop(j);
    MP_CHECK(h->t.ops->listen(&h->t, &at, "y", 1) == MP_OK);   /* idle again after stop */
    node_stop(h);
    sim_free(&s);
}

static void test_wrong_version(void)
{
    sim s; sim_init(&s, 5);
    mp_udp_cfg old; mp_udp_cfg_default(&old);
    old.version = "momi-mp-udp/1";
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", &old);
    do_listen(h, 1); do_connect(j, h->addr);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 3000) >= 0);
    const ev_rec *c = nth_ev(j, MP_EV_CLOSED, 0);
    MP_CHECK(c && c->peer == 0 && c->why == MP_WHY_VERSION_MISMATCH && c->final == 0);
    advance(&s, 500);
    MP_CHECK(h->nev == 0 && j->nev == 1);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.peers == 0 && st.pending == 0);
    /* a joiner that speaks an empty or damaged version string is a mismatch too */
    mp_udp_cfg none; mp_udp_cfg_default(&none);
    none.version = "";
    node *j2 = add_node(&s, mkaddr(10, 0, 0, 3, 40001), "k", &none);
    do_connect(j2, h->addr);
    MP_CHECK(wait_ev(&s, j2, MP_EV_CLOSED, 1, 3000) >= 0);
    MP_CHECK(nth_ev(j2, MP_EV_CLOSED, 0)->why == MP_WHY_VERSION_MISMATCH);
    /* PF-12: a build or relay that speaks plain udp/2 is refused cleanly, never linked unsealed */
    mp_udp_cfg two; mp_udp_cfg_default(&two);
    two.version = MP_UDP_PLAIN_VERSION;
    two.plain = 1;
    node *j3 = add_node(&s, mkaddr(10, 0, 0, 4, 40002), "k", &two);
    do_connect(j3, h->addr);
    MP_CHECK(wait_ev(&s, j3, MP_EV_CLOSED, 1, 3000) >= 0);
    MP_CHECK(nth_ev(j3, MP_EV_CLOSED, 0)->why == MP_WHY_VERSION_MISMATCH && count_ev(h, MP_EV_CONNECTED) == 0);
    node_stop(h); node_stop(j); node_stop(j2); node_stop(j3);
    sim_free(&s);
}

static void test_update_door_is_silent(void)
{
    sim s; sim_init(&s, 5);
    mp_udp_cfg upd; mp_udp_cfg_default(&upd);
    upd.version = MP_UDP_UPDATE_VERSION;
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", &upd);
    do_listen(h, 1); do_connect(j, h->addr);
    int at = wait_ev(&s, j, MP_EV_CLOSED, 1, 12000);
    MP_CHECK(at >= 5000 && at <= 7000);   /* ten resends, 500 ms apart, then "unreachable" */
    const ev_rec *c = nth_ev(j, MP_EV_CLOSED, 0);
    MP_CHECK(c && c->peer == 0 && c->why == MP_WHY_UNREACHABLE);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(h->nev == 0 && st.peers == 0 && st.pending == 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_session_full(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    do_listen(h, 0);   /* no room: turned away before any proof work */
    do_connect(j, h->addr);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 3000) >= 0);
    MP_CHECK(nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_SESSION_FULL && nth_ev(j, MP_EV_CLOSED, 0)->peer == 0);
    MP_CHECK(h->nev == 0);
    /* room taken between the request and the proof: rejected after the proof */
    clear_node(j);
    h->t.ops->set_room(&h->t, 1);
    do_connect(j, h->addr);
    advance(&s, 12);
    h->t.ops->set_room(&h->t, 0);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 3000) >= 0);
    MP_CHECK(nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_SESSION_FULL);
    MP_CHECK(h->nev == 0 && count_ev(j, MP_EV_CONNECTED) == 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_wrong_code_lock_and_tally(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "right", NULL), *j = add_node(&s, JOIN_ADDR, "wrong", NULL);
    do_listen(h, 1);
    for (int i = 0; i < 5; i++) {
        clear_node(j);
        MP_CHECK(do_connect(j, h->addr) == MP_OK);
        MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 3000) >= 0);
        const ev_rec *c = nth_ev(j, MP_EV_CLOSED, 0);
        MP_CHECK(c && c->why == MP_WHY_WRONG_CODE && c->peer == 0);
        MP_CHECK(c && c->final == (i >= 2));   /* the third refusal blocks the host for this joiner */
        advance(&s, 1500);                     /* the sender token refills one per second */
    }
    MP_CHECK(h->nev == 0);
    /* five misses: the sender is locked out for 30 s, requests are dropped without a word */
    clear_node(j);
    strcpy(j->key, "right");
    MP_CHECK(do_connect(j, h->addr) == MP_OK);
    int at = wait_ev(&s, j, MP_EV_CLOSED, 1, 12000);
    MP_CHECK(at >= 5000 && nth_ev(j, MP_EV_CLOSED, 0) && nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_UNREACHABLE);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.guard_drops >= 1 && st.peers == 0);
    advance(&s, 30000);
    clear_node(j);
    MP_CHECK(do_connect(j, h->addr) == MP_OK);
    MP_CHECK(wait_ev(&s, j, MP_EV_CONNECTED, 1, 3000) >= 0 && wait_ev(&s, h, MP_EV_CONNECTED, 1, 3000) >= 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

/* 1 MiB messages in both directions at the same time */
static void big_exchange(unsigned loss, unsigned dup, unsigned jitter, unsigned max_ms)
{
    sim s; sim_init(&s, 5);
    s.loss_pct = (int)loss; s.dup_pct = (int)dup; s.jitter = jitter;
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer, jp = nth_ev(j, MP_EV_CONNECTED, 0)->peer;
    uint32_t len = MP_MAX_UDP_MESSAGE_BYTES;
    uint8_t *b = malloc(len);
    fill(b, len, 11);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_SNAPSHOT, b, len) == MP_OK);
    fill(b, len, 12);
    MP_CHECK(j->t.ops->send(&j->t, jp, MP_SEND_UPDATE, b, len) == MP_OK);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_SNAPSHOT, b, len) == MP_E_FULL);   /* one message fills the ring */
    int a = wait_msgs(&s, j, 1, max_ms), c = wait_msgs(&s, h, 1, max_ms);
    MP_CHECK(a >= 0 && c >= 0);
    if (j->nmsg) MP_CHECK(j->msg[0].len == len && same_pattern(j->msg[0].d, len, 11));
    if (h->nmsg) MP_CHECK(h->msg[0].len == len && same_pattern(h->msg[0].d, len, 12));
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.violations == 0);
    if (loss == 0) {
        MP_CHECK(a < 3000 && c < 3000);   /* 1 MiB at 5 ms one way: about 1000 fragments, 64 in flight */
        MP_CHECK(st.window_drops == 0);
    }
    free(b);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_big_messages(void)
{
    big_exchange(0, 0, 0, 20000);
    big_exchange(10, 3, 20, 240000);   /* 10 % loss, 3 % duplicates, reordering through jitter */
}

static void test_loss_many_messages(void)
{
    sim s; sim_init(&s, 8);
    s.loss_pct = 10; s.dup_pct = 2; s.jitter = 15;
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer;
    uint8_t buf[5000];
    int sent = 0;
    uint32_t lens[MAX_MSG];
    for (int i = 0; sent < 60; i++) {
        uint32_t len = 1 + (uint32_t)(rnd(&s) % 4500);
        fill(buf, len, (uint32_t)sent);
        int r = h->t.ops->send(&h->t, hp, MP_SEND_CONTROL, buf, len);
        if (r == MP_OK)
            lens[sent++] = len;
        advance(&s, 15);
        MP_CHECK(i < 5000);
    }
    MP_CHECK(wait_msgs(&s, j, 60, 120000) >= 0);
    for (int i = 0; i < 60 && i < j->nmsg; i++)   /* one class: order kept */
        MP_CHECK(j->msg[i].len == lens[i] && same_pattern(j->msg[i].d, lens[i], (uint32_t)i));
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_classes(void)
{
    sim s; sim_init(&s, 20);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer;
    uint32_t big = MP_MAX_UDP_MESSAGE_BYTES;
    uint8_t *b = malloc(big);
    fill(b, big, 5);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_SNAPSHOT, b, big) == MP_OK);
    advance(&s, 100);
    uint8_t small[300];
    for (int i = 0; i < 3; i++) {
        fill(small, 100u + (uint32_t)i, 40u + (uint32_t)i);
        MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, small, 100u + (uint32_t)i) == MP_OK);
    }
    fill(small, 150, 77);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_UPDATE, small, 150) == MP_OK);
    MP_CHECK(wait_msgs(&s, j, 5, 20000) >= 0);
    /* the small ones overtake the snapshot, order within the class kept; the snapshot is the 4th or 5th (update ranks below it) */
    MP_CHECK(j->nmsg == 5);
    for (int i = 0; i < 3 && i < j->nmsg; i++)
        MP_CHECK(j->msg[i].len == 100u + (uint32_t)i && same_pattern(j->msg[i].d, j->msg[i].len, 40u + (uint32_t)i));
    if (j->nmsg == 5) {
        MP_CHECK(j->msg[3].len == big && same_pattern(j->msg[3].d, big, 5));
        MP_CHECK(j->msg[4].len == 150);
    }
    free(b);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_ring_limits(void)
{
    sim s; sim_init(&s, 5);
    mp_udp_cfg small; mp_udp_cfg_default(&small);
    for (int i = 0; i < MP_SEND_CLASSES; i++)
        small.ring_bytes[i] = 4096;
    node *h = add_node(&s, HOST_ADDR, "k", &small), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer;
    uint8_t buf[6000];
    fill(buf, sizeof buf, 1);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_UPDATE, buf, 5000) == MP_E_LIMIT);   /* can never fit its ring */
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_UPDATE, buf, 3000) == MP_OK);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_UPDATE, buf, 3000) == MP_E_FULL);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.send_full[MP_SEND_UPDATE] == 1 && st.send_full[MP_SEND_STATE] == 0);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, buf, 3000) == MP_OK);   /* other classes have their own ring */
    advance(&s, 200);
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_UPDATE, buf, 3000) == MP_OK);   /* freed once it went onto the wire */
    MP_CHECK(wait_msgs(&s, j, 3, 3000) >= 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_disconnect(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp1 = nth_ev(h, MP_EV_CONNECTED, 0)->peer, jp1 = nth_ev(j, MP_EV_CONNECTED, 0)->peer;
    h->t.ops->close(&h->t, hp1, 0);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 2000) >= 0);
    const ev_rec *cj = nth_ev(j, MP_EV_CLOSED, 0), *ch = nth_ev(h, MP_EV_CLOSED, 0);
    MP_CHECK(cj && cj->peer == jp1 && cj->why == MP_WHY_REMOTE && cj->final == 0);
    MP_CHECK(ch && ch->peer == hp1 && ch->why == MP_WHY_LOCAL);
    MP_CHECK(h->t.ops->send(&h->t, hp1, MP_SEND_STATE, (const uint8_t *)"x", 1) == MP_E_STATE);
    MP_CHECK(j->t.ops->send(&j->t, jp1, MP_SEND_STATE, (const uint8_t *)"x", 1) == MP_E_STATE);
    advance(&s, 3000);
    MP_CHECK(count_ev(h, MP_EV_CLOSED) == 1 && count_ev(j, MP_EV_CLOSED) == 1);   /* exactly one each */
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.peers == 0);   /* ShutdownOk or the 2 s limit freed the slot */
    /* again: a new handle, never the old one; this time the joiner leaves, and the host closes with a reject */
    clear_node(j);
    MP_CHECK(do_connect(j, h->addr) == MP_OK);
    MP_CHECK(wait_ev(&s, j, MP_EV_CONNECTED, 1, 3000) >= 0 && wait_ev(&s, h, MP_EV_CONNECTED, 2, 3000) >= 0);
    uint32_t hp2 = nth_ev(h, MP_EV_CONNECTED, 1)->peer, jp2 = nth_ev(j, MP_EV_CONNECTED, 0)->peer;
    MP_CHECK(hp2 != 0 && hp2 != hp1 && jp2 != 0);
    j->t.ops->close(&j->t, jp2, 0);
    MP_CHECK(wait_ev(&s, h, MP_EV_CLOSED, 2, 2000) >= 0);
    MP_CHECK(nth_ev(h, MP_EV_CLOSED, 1)->peer == hp2 && nth_ev(h, MP_EV_CLOSED, 1)->why == MP_WHY_REMOTE);
    advance(&s, 3000);
    MP_CHECK(do_connect(j, h->addr) == MP_OK);   /* after a close the joiner may connect again */
    MP_CHECK(wait_ev(&s, h, MP_EV_CONNECTED, 3, 3000) >= 0);
    uint32_t hp3 = nth_ev(h, MP_EV_CONNECTED, 2)->peer;
    MP_CHECK(hp3 > hp2);
    h->t.ops->close(&h->t, hp3, MP_REJECT_VERSION_MISMATCH);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 2, 2000) >= 0);   /* j was cleared once: its own close was the first */
    MP_CHECK(nth_ev(j, MP_EV_CLOSED, 1)->why == MP_WHY_VERSION_MISMATCH);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_stop_tells_the_partner(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    h->t.ops->stop(&h->t);
    int before = h->nev;
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 2000) >= 0);
    MP_CHECK(nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_REMOTE);
    MP_CHECK(h->nev == before);   /* a stopped transport reports nothing more */
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_timeouts(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    advance(&s, 3000);                       /* pings keep it alive while silent */
    MP_CHECK(h->nev == 1 && j->nev == 1);
    s.cut = 1;
    int a = wait_ev(&s, h, MP_EV_CLOSED, 1, 8000), b = wait_ev(&s, j, MP_EV_CLOSED, 1, 8000);
    MP_CHECK(a >= 0 && b >= 0);
    MP_CHECK(nth_ev(h, MP_EV_CLOSED, 0)->why == MP_WHY_UNREACHABLE && nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_UNREACHABLE);
    s.cut = 0;
    advance(&s, 8000);
    MP_CHECK(count_ev(h, MP_EV_CLOSED) == 1 && count_ev(j, MP_EV_CLOSED) == 1);
    clear_node(h); clear_node(j);
    MP_CHECK(do_connect(j, h->addr) == MP_OK);   /* and it works again */
    MP_CHECK(wait_ev(&s, h, MP_EV_CONNECTED, 1, 3000) >= 0 && wait_ev(&s, j, MP_EV_CONNECTED, 1, 3000) >= 0);
    node_stop(h); node_stop(j);
    /* a host that never answers: the joiner gives up with "unreachable" */
    sim s2; sim_init(&s2, 5);
    node *j2 = add_node(&s2, JOIN_ADDR, "k", NULL);
    MP_CHECK(do_connect(j2, mkaddr(10, 9, 9, 9, 7777)) == MP_OK);
    MP_CHECK(wait_ev(&s2, j2, MP_EV_CLOSED, 1, 12000) >= 0);
    MP_CHECK(nth_ev(j2, MP_EV_CLOSED, 0)->why == MP_WHY_UNREACHABLE && nth_ev(j2, MP_EV_CLOSED, 0)->peer == 0);
    node_stop(j2);
    sim_free(&s); sim_free(&s2);
}

/* a host that accepts the connection and then does nothing: the joiner's attempt ends after 10 s in all */
static void test_silent_host_after_accept(void)
{
    sim s; sim_init(&s, 5);
    node *r = add_raw(&s, HOST_ADDR);
    node *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(do_connect(j, r->addr) == MP_OK);
    advance(&s, 30);
    uint8_t buf[1500];
    plat_addr from;
    int n = raw_take(r, buf, sizeof buf, &from);
    MP_CHECK(n > 18 && (buf[0] & 31) == LNL_P_CONNECT_REQUEST && buf[17] == 16 && memcmp(buf + 1, "\x0d\0\0\0", 4) == 0);
    MP_CHECK(n >= 18 + 16 + 2 + 13 && memcmp(buf + n - 13, "momi-mp-udp/3", 13) == 0 && buf[n - 15] == 14 && buf[n - 14] == 0);
    uint8_t acc[15] = { LNL_P_CONNECT_ACCEPT };
    memcpy(acc + 1, buf + 5, 8);
    acc[9] = 0; acc[10] = 0; le32(acc + 11, 3);
    inject(&s, r, j, acc, sizeof acc);
    int ping_seen = 0;
    for (int i = 0; i < 2000; i++) {
        advance(&s, 5);
        while ((n = raw_take(r, buf, sizeof buf, &from)) >= 0)
            ping_seen += (buf[0] & 31) == LNL_P_PING;
    }
    MP_CHECK(ping_seen >= 1);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 4000) >= 0);
    MP_CHECK(nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_UNREACHABLE && nth_ev(j, MP_EV_CLOSED, 0)->peer == 0);
    MP_CHECK(count_ev(j, MP_EV_CONNECTED) == 0);
    node_stop(j);
    sim_free(&s);
}

static void test_pending_limits(void)
{
    sim s; sim_init(&s, 1);
    node *h = add_node(&s, HOST_ADDR, "k", NULL);
    do_listen(h, 1);
    node *src[12];
    uint8_t req[128], buf[1500];
    plat_addr from;
    /* one sender, three ports: two slots */
    int accepted = 0;
    for (int i = 0; i < 3; i++) {
        src[i] = add_raw(&s, mkaddr(10, 1, 0, 1, 5000u + (unsigned)i));
        size_t n = raw_request(req, MP_UDP_VERSION, 1000000u + (uint64_t)i, 0);
        inject(&s, src[i], h, req, n);
        advance(&s, 10);
        int got = 0, m;
        while ((m = raw_take(src[i], buf, sizeof buf, &from)) >= 0)
            got += (buf[0] & 31) == LNL_P_CONNECT_ACCEPT && m == 15;
        accepted += got;
    }
    MP_CHECK(accepted == 2);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == 2 && st.guard_drops + st.preauth_drops >= 1);
    /* eight different senders fill the table, the ninth finds it full */
    advance(&s, 1200);
    for (int i = 3; i < 11; i++) {
        src[i] = add_raw(&s, mkaddr(10, 1, 1, (unsigned)i, 6000));
        size_t n = raw_request(req, MP_UDP_VERSION, 2000000u + (uint64_t)i, 0);
        inject(&s, src[i], h, req, n);
        uint8_t keep[3] = { LNL_P_PING, (uint8_t)i, 0 };   /* src[0] stays alive */
        inject(&s, src[0], h, keep, sizeof keep);
        advance(&s, 400);   /* stay below the host-wide rate */
    }
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == (uint32_t)MP_PREAUTH_MAX_PEERS);
    MP_CHECK(st.preauth_drops >= 1);
    /* nobody proves anything. The silent ones time out after 5 s without a word; the one that keeps pinging is told to go at 10 s. */
    unsigned seq = 100;
    for (int i = 0; i < 14; i++) {
        uint8_t ping[3] = { LNL_P_PING, 0, 0 };
        le16(ping + 1, ++seq);
        inject(&s, src[0], h, ping, sizeof ping);
        advance(&s, 1000);
        if (i == 4) {
            mp_udp_stats_get(&h->t, &st);
            MP_CHECK(st.pending == 1);   /* the other seven are gone, src[0] is still there */
        }
    }
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == 0 && h->nev == 0);
    int disconnects = 0, m;
    while ((m = raw_take(src[0], buf, sizeof buf, &from)) >= 0)
        disconnects += (buf[0] & 31) == LNL_P_DISCONNECT && m == 9 && rd64(buf + 1) == 1000000u;
    MP_CHECK(disconnects >= 1 && disconnects <= 8);   /* resent every 300 ms until the 2 s limit: the raw node never answers */
    node_stop(h);
    sim_free(&s);
}

static void test_preproof_rules(void)
{
    sim s; sim_init(&s, 1);
    node *h = add_node(&s, HOST_ADDR, "k", NULL);
    do_listen(h, 1);
    node *r = add_raw(&s, mkaddr(10, 2, 0, 1, 5000));
    uint8_t req[128], buf[1500], acc[64];
    size_t n = raw_request(req, MP_UDP_VERSION, 123456789ULL, 2);
    inject(&s, r, h, req, n);
    advance(&s, 10);
    MP_CHECK(raw_find(r, LNL_P_CONNECT_ACCEPT, acc, sizeof acc) == 15);
    MP_CHECK(rd64(acc + 1) == 123456789ULL && acc[9] == 2 && acc[10] == 0 && (int32_t)(acc[11] | acc[12] << 8 | acc[13] << 16 | (uint32_t)acc[14] << 24) >= 0);
    /* the same request again: the accept is repeated, no second slot */
    inject(&s, r, h, req, n);
    advance(&s, 10);
    MP_CHECK(raw_find(r, LNL_P_CONNECT_ACCEPT, acc, sizeof acc) == 15);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == 1);
    /* ping: answered with the same sequence once, never for an old one */
    uint8_t ping[3] = { (uint8_t)(LNL_P_PING | 2u << 5), 0, 0 };
    unsigned seqs[5] = { 5, 5, 4, 6, 16390 };
    int pongs = 0;
    for (int i = 0; i < 5; i++) {
        le16(ping + 1, seqs[i]);
        inject(&s, r, h, ping, sizeof ping);
        advance(&s, 10);
        uint8_t pong[64];
        int m = raw_find(r, LNL_P_PONG, pong, sizeof pong);
        if (m) {
            pongs++;
            MP_CHECK(m == 11 && (pong[0] >> 5) == 2 && pong[1] + (pong[2] << 8) == (int)seqs[i]);
        }
    }
    MP_CHECK(pongs == 2);   /* 5 and 6; half the sequence space ahead counts as behind */
    /* wrong connection number: ignored */
    uint8_t ping2[3] = { (uint8_t)(LNL_P_PING | 1u << 5), 9, 0 };
    inject(&s, r, h, ping2, sizeof ping2);
    advance(&s, 10);
    uint8_t pong[64];
    MP_CHECK(raw_find(r, LNL_P_PONG, pong, sizeof pong) == 0);
    /* a first message that is not a Hello (here: over the pre-proof size): the link is ended, nobody is told, no guard miss */
    uint8_t junk[4 + 600];
    memset(junk, 0x42, sizeof junk);
    junk[0] = (uint8_t)(1u | 2u << 5); le16(junk + 1, 0); junk[3] = 2;
    inject(&s, r, h, junk, sizeof junk);
    advance(&s, 10);
    uint8_t dis[64];
    int dn = raw_find(r, LNL_P_DISCONNECT, dis, sizeof dis);
    MP_CHECK(dn == 9 && (dis[0] >> 5) == 2 && rd64(dis + 1) == 123456789ULL);
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == 0 && h->nev == 0 && st.violations == 0);
    /* a fragment before the proof is a violation */
    node *r2 = add_raw(&s, mkaddr(10, 2, 0, 2, 5000));
    n = raw_request(req, MP_UDP_VERSION, 55ULL, 0);
    inject(&s, r2, h, req, n);
    advance(&s, 10);
    MP_CHECK(raw_find(r2, LNL_P_CONNECT_ACCEPT, acc, sizeof acc) == 15);
    uint8_t frag[4 + 6 + 10] = { 1u | 0x80u, 0, 0, 2, 9, 0, 0, 0, 3, 0 };
    inject(&s, r2, h, frag, sizeof frag);
    advance(&s, 10);
    MP_CHECK(raw_find(r2, LNL_P_DISCONNECT, dis, sizeof dis) == 9);
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.pending == 0 && st.violations == 1 && h->nev == 0);
    (void)buf;
    node_stop(h);
    sim_free(&s);
}

/* after the proof: a fragment that continues nothing ends the link, with a close event and no session reason */
static void test_violation_after_proof(void)
{
    sim s; sim_init(&s, 5);
    mp_udp_cfg plain; mp_udp_cfg_default(&plain);
    plain.plain = 1;   /* the LiteNetLib layer behind the seal; test_sealed_link shows that a stranger cannot get there */
    node *h = add_node(&s, HOST_ADDR, "k", &plain), *j = add_node(&s, JOIN_ADDR, "k", &plain);
    MP_CHECK(connect_pair(&s, h, j));
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer;
    advance(&s, 50);
    uint8_t frag[4 + 6 + 20] = { 1u | 0x80u, 2, 0, 2, 9, 0, 1, 0, 3, 0 };   /* sequence 2 is next after Hello and Auth, part 1 of 3 of nothing */
    inject(&s, j, h, frag, sizeof frag);
    MP_CHECK(wait_ev(&s, h, MP_EV_CLOSED, 1, 2000) >= 0);
    const ev_rec *c = nth_ev(h, MP_EV_CLOSED, 0);
    MP_CHECK(c && c->peer == hp && c->why == MP_WHY_LOCAL);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.violations == 1);
    MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 2000) >= 0 && nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_REMOTE);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

/* PF-12: after the proof every datagram is sealed. A listener on the path sees no payload; tampered, cut, replayed, forged and
 * plain datagrams from the partner's address are dropped and counted, and the link goes on. */
static int contains(const uint8_t *h, size_t n, const char *x, size_t k)   /* memmem is not in the Windows test build */
{
    for (size_t i = 0; i + k <= n; i++)
        if (memcmp(h + i, x, k) == 0)
            return 1;
    return 0;
}

static int pending_to(sim *s, int to, uint8_t *out, size_t *len)   /* a copy of the first sealed datagram in flight to node to */
{
    for (int k = 0; k < MAX_PK; k++)
        if (s->pk[k].used && s->pk[k].to == to && s->pk[k].d[0] == 0x1F && s->pk[k].len > 25) {
            memcpy(out, s->pk[k].d, s->pk[k].len);
            *len = s->pk[k].len;
            return 1;
        }
    return 0;
}

static void test_sealed_link(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    advance(&s, 100);
    uint32_t hp = nth_ev(h, MP_EV_CONNECTED, 0)->peer, jp = nth_ev(j, MP_EV_CONNECTED, 0)->peer;
    static const char SECRET[] = "PF12-SECRET-PAYLOAD";
    uint8_t msg[3000], cap[1500], bad[1500];
    for (size_t i = 0; i < sizeof msg; i++)
        msg[i] = (uint8_t)SECRET[i % (sizeof SECRET - 1u)];
    MP_CHECK(j->t.ops->send(&j->t, jp, MP_SEND_STATE, msg, sizeof msg) == MP_OK);
    advance(&s, STEP_MS);
    /* on the wire: only sealed datagrams, no plain text */
    int seen = 0;
    for (int k = 0; k < MAX_PK; k++) {
        const sim_pkt *p = &s.pk[k];
        if (!p->used)
            continue;
        seen++;
        MP_CHECK(p->d[0] == 0x1F);
        MP_CHECK(!contains(p->d, p->len, "PF12-SECRET", 11));
    }
    MP_CHECK(seen >= 3);   /* the 3000 bytes go as three fragments */
    size_t n = 0;
    MP_CHECK(pending_to(&s, h->idx, cap, &n) && n > 30);   /* a fragment, so that every tampered spot lies inside */
    if (n <= 30) {
        sim_free(&s);
        return;
    }
    mp_udp_stats st0, st;
    mp_udp_stats_get(&h->t, &st0);
    /* tampered: one bit in the body, in the counter, in the tag */
    size_t spots[3] = { 30, 3, n - 1u };
    for (int i = 0; i < 3; i++) {
        memcpy(bad, cap, n);
        bad[spots[i]] ^= 0x01;
        inject(&s, j, h, bad, n);
    }
    inject(&s, j, h, cap, n - 1u);                 /* cut */
    inject(&s, j, h, cap, 25);                     /* no body at all */
    memset(bad, 0x5A, sizeof bad); bad[0] = 0x1F;  /* forged by someone without the key */
    inject(&s, j, h, bad, 200);
    uint8_t ping[3] = { LNL_P_PING, 9, 0 };        /* plain from the partner's address */
    inject(&s, j, h, ping, sizeof ping);
    uint8_t req[64];
    inject(&s, j, h, req, raw_request(req, MP_UDP_VERSION, 999999999999ULL, 1));   /* a plain "new connection" would end the link */
    MP_CHECK(wait_msgs(&s, h, 1, 2000) >= 0 && h->msg[0].len == sizeof msg && memcmp(h->msg[0].d, msg, sizeof msg) == 0);
    inject(&s, j, h, cap, n);                      /* replayed after it was taken */
    advance(&s, 50);
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.auth_drops - st0.auth_drops == 9);
    MP_CHECK(count_ev(h, MP_EV_CLOSED) == 0 && count_ev(j, MP_EV_CLOSED) == 0 && h->nmsg == 1);
    /* still a link both ways, and the joiner's side counts the same way */
    MP_CHECK(h->t.ops->send(&h->t, hp, MP_SEND_STATE, msg, 100) == MP_OK);
    MP_CHECK(wait_msgs(&s, j, 1, 2000) >= 0 && j->msg[0].len == 100);
    mp_udp_stats_get(&j->t, &st0);
    inject(&s, h, j, ping, sizeof ping);
    advance(&s, 20);
    mp_udp_stats_get(&j->t, &st);
    MP_CHECK(st.auth_drops - st0.auth_drops == 1);
    /* a datagram of an earlier session does not open in the next one: new keys each proof */
    node_stop(h); node_stop(j);
    clear_node(h); clear_node(j);
    for (int k = 0; k < MAX_PK; k++)
        s.pk[k].used = 0;
    MP_CHECK(connect_pair(&s, h, j));
    advance(&s, 100);
    mp_udp_stats_get(&h->t, &st0);
    inject(&s, j, h, cap, n);
    advance(&s, 20);
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.auth_drops - st0.auth_drops == 1 && count_ev(h, MP_EV_CLOSED) == 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

/* PF-12: plain packets a stranger slips in from the partner's address before the proof wait in the reorder window; going live
 * must forget them, else they come out as the partner's first messages. Both directions, at every moment of the handshake. */
static void forged_before_proof(int to_host, unsigned at)
{
    static const char FORGED[] = "FORGED-BY-ATTACKER";
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(do_listen(h, 1) == MP_OK && do_connect(j, h->addr) == MP_OK);
    advance(&s, at);
    uint8_t b[64];
    for (unsigned c = 0; c < 4; c++) {   /* every connection number, sequence 2: the first one after the proof */
        b[0] = (uint8_t)(LNL_P_CHANNELED | c << 5);
        le16(b + 1, 2);
        b[3] = LNL_CHANNEL_ID;
        memcpy(b + 4, FORGED, sizeof FORGED - 1u);
        inject(&s, to_host ? j : h, to_host ? h : j, b, 4 + sizeof FORGED - 1u);
    }
    MP_CHECK(wait_ev(&s, h, MP_EV_CONNECTED, 1, 3000) >= 0 && wait_ev(&s, j, MP_EV_CONNECTED, 1, 3000) >= 0);
    uint8_t m[40];
    fill(m, sizeof m, 5);
    node *v = to_host ? h : j, *o = to_host ? j : h;
    MP_CHECK(o->t.ops->send(&o->t, nth_ev(o, MP_EV_CONNECTED, 0)->peer, MP_SEND_STATE, m, sizeof m) == MP_OK);
    MP_CHECK(wait_msgs(&s, v, 1, 3000) >= 0);
    advance(&s, 200);
    MP_CHECK(v->nmsg == 1 && v->msg[0].len == sizeof m && same_pattern(v->msg[0].d, sizeof m, 5));
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_forged_before_proof(void)
{
    for (int to_host = 0; to_host < 2; to_host++)
        for (unsigned at = 1; at <= 40; at += 3)
            forged_before_proof(to_host, at);
}

/* a lost Accept, then big sealed host data at once: the joiner's pre-proof size limit is for plain packets only, so she still
 * gets in, and the 3000 bytes come whole (sent again after her proof) */
static void test_lost_accept_then_big_data(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(do_listen(h, 1) == MP_OK && do_connect(j, h->addr) == MP_OK);
    MP_CHECK(wait_ev(&s, h, MP_EV_CONNECTED, 1, 3000) >= 0);
    for (int k = 0; k < MAX_PK; k++)
        if (s.pk[k].used && s.pk[k].to == j->idx)
            s.pk[k].used = 0;
    static uint8_t big[3000];
    fill(big, sizeof big, 9);
    MP_CHECK(h->t.ops->send(&h->t, nth_ev(h, MP_EV_CONNECTED, 0)->peer, MP_SEND_STATE, big, sizeof big) == MP_OK);
    MP_CHECK(wait_msgs(&s, j, 1, 3000) >= 0 && j->msg[0].len == sizeof big && same_pattern(j->msg[0].d, sizeof big, 9));
    MP_CHECK(count_ev(j, MP_EV_CONNECTED) == 1 && count_ev(j, MP_EV_CLOSED) == 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

static void test_malformed_flood(void)
{
    sim s; sim_init(&s, 1);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j = add_node(&s, JOIN_ADDR, "k", NULL);
    MP_CHECK(connect_pair(&s, h, j));
    node *evil[16];
    for (int i = 0; i < 16; i++) {
        evil[i] = add_raw(&s, mkaddr(10, 3, 0, (unsigned)i + 1u, 4000u + (unsigned)i));
        evil[i]->discard = 1;
    }
    clear_node(h); clear_node(j);
#ifndef _WIN32   /* the freestanding Windows runtime has no mallinfo2: there the flood only has to survive */
    struct mallinfo2 before = mallinfo2();
#endif
    uint8_t d[1500];
    uint64_t seed = 99;
    for (int round = 0; round < 100000; round++) {
        seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
        size_t len = (size_t)((seed >> 33) % 1501u);
        for (size_t i = 0; i < len; i++) {
            seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
            d[i] = (uint8_t)(seed >> 40);
        }
        if (len > 0 && (round & 3) == 0)
            d[0] = (uint8_t)((d[0] & 0xe0u) | (unsigned)(round % 21));   /* every property, valid or not */
        if (len > 3 && (round & 7) == 1)
            d[3] = 2;   /* channel id of the reliable channel */
        if (len > 17 && (round % 5) == 2) {
            d[0] = (uint8_t)(LNL_P_CONNECT_REQUEST | (d[0] & 0xe0u));   /* connect request shaped */
            d[17] = (round & 1) ? 16 : 28;
            le32(d + 1, 13);
        }
        node *from = (round % 11 == 0) ? j : evil[round % 16];
        inject(&s, from, h, d, len);
        if (round % 50 == 0)
            advance(&s, STEP_MS);
    }
    advance(&s, 2000);
    clear_node(h); clear_node(j);
#ifndef _WIN32
    struct mallinfo2 after = mallinfo2();
    MP_CHECK(after.uordblks == before.uordblks);   /* nothing allocated by the flood */
#endif
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.bad_datagrams > 1000 && st.datagrams >= 90000);
    node_stop(h); node_stop(j);
    /* the flood left no state behind: a fresh pair connects (what became of the first link does not matter) */
    node *h2 = add_node(&s, mkaddr(10, 0, 0, 9, 7777), "k", NULL), *j2 = add_node(&s, mkaddr(10, 0, 0, 8, 40002), "k", NULL);
    MP_CHECK(connect_pair(&s, h2, j2));
    node_stop(h2); node_stop(j2);
    sim_free(&s);
}

/* a datagram of merged packets (NetPacket Merged): [hello as a channeled packet, seq 0] and/or [an unreliable packet of pad bytes] */
static size_t raw_merged(uint8_t *o, unsigned conn, int hello, size_t pad)
{
    size_t n = 1;
    o[0] = (uint8_t)(LNL_P_MERGED | conn << 5);
    if (hello) {
        le16(o + n, 21); n += 2;
        o[n] = (uint8_t)(LNL_P_CHANNELED | conn << 5); le16(o + n + 1, 0); o[n + 3] = 2;
        o[n + 4] = 0x10; memset(o + n + 5, 0x33, 16);   /* MP_WIRE_HELLO and a nonce */
        n += 21;
    }
    if (pad) {
        le16(o + n, (unsigned)pad); n += 2;
        memset(o + n, 0, pad);
        o[n] = (uint8_t)(LNL_P_UNRELIABLE | conn << 5);
        n += pad;
    }
    return n;
}

/* one unproven peer sends the merged datagram; returns what the host answered (challenge = a channeled packet, or a disconnect) */
static void merged_probe(unsigned id, int hello, size_t pad, int *challenge, int *disconnect, size_t *total)
{
    sim s; sim_init(&s, 1);
    node *h = add_node(&s, HOST_ADDR, "k", NULL);
    do_listen(h, 1);
    node *r = add_raw(&s, mkaddr(10, 4, 0, id, 5000));
    uint8_t req[128], acc[64], d[1500], out[1500];
    inject(&s, r, h, req, raw_request(req, MP_UDP_VERSION, 777ULL, 0));
    advance(&s, 10);
    MP_CHECK(raw_find(r, LNL_P_CONNECT_ACCEPT, acc, sizeof acc) == 15);
    *total = raw_merged(d, 0, hello, pad);
    inject(&s, r, h, d, *total);
    advance(&s, 10);
    int c = 0, x = 0, m;
    plat_addr from;
    while ((m = raw_take(r, out, sizeof out, &from)) >= 0) {
        c += (out[0] & 31) == LNL_P_CHANNELED && m > 100;
        x += (out[0] & 31) == LNL_P_DISCONNECT && m == 9;
    }
    *challenge = c; *disconnect = x;
    node_stop(h);
    sim_free(&s);
}

/* plan section 3, Pre-Auth: no merged datagram over MP_PREAUTH_MAX_BYTES is looked at before the proof; after the proof there is no such limit */
static void test_preproof_merged_limit(void)
{
    int c, x;
    size_t n;
    merged_probe(1, 1, 0, &c, &x, &n);
    MP_CHECK(c == 1 && x == 0);                       /* a small merged Hello is answered */
    merged_probe(2, 1, MP_PREAUTH_MAX_BYTES - 24u - 2u, &c, &x, &n);
    MP_CHECK(n == MP_PREAUTH_MAX_BYTES && c == 1 && x == 0);   /* exactly the limit */
    merged_probe(3, 1, MP_PREAUTH_MAX_BYTES - 24u - 1u, &c, &x, &n);
    MP_CHECK(n == MP_PREAUTH_MAX_BYTES + 1u && c == 0 && x == 1);   /* one byte more: ended, the Hello inside never read */
    merged_probe(4, 1, 600, &c, &x, &n);
    MP_CHECK(c == 0 && x == 1);

    sim s; sim_init(&s, 5);
    mp_udp_cfg plain; mp_udp_cfg_default(&plain);
    plain.plain = 1;
    node *h = add_node(&s, HOST_ADDR, "k", &plain), *j = add_node(&s, JOIN_ADDR, "k", &plain);
    MP_CHECK(connect_pair(&s, h, j));
    advance(&s, 50);
    clear_node(h);
    uint8_t d[1500], body[4 + 20] = { LNL_P_CHANNELED, 2, 0, 2 };   /* sequence 2 is next after Hello and Auth */
    memset(body + 4, 0x77, 20);
    size_t k = raw_merged(d, 0, 0, 600);
    le16(d + k, 24); memcpy(d + k + 2, body, 24); k += 26;
    inject(&s, j, h, d, k);
    advance(&s, 50);
    MP_CHECK(h->nmsg == 1 && h->msg[0].len == 20 && k > MP_PREAUTH_MAX_BYTES);   /* after the proof a big merged datagram is delivered */
    MP_CHECK(count_ev(h, MP_EV_CLOSED) == 0);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

/* the guard belongs to the session: stop + listen keeps the lockouts and the host counters (the relay has one guard per session) */
static void test_guard_survives_relisten(void)
{
    static mp_guard g;
    sim s; sim_init(&s, 5);
    mp_guard_init(&g, NULL, 7, 0);
    mp_udp_cfg c;
    mp_udp_cfg_default(&c);
    for (int i = 0; i < MP_SEND_CLASSES; i++)
        c.ring_bytes[i] = MP_UDP_RING_DEFAULT;
    c.guard = &g;
    node *h = add_node(&s, HOST_ADDR, "right", &c), *j = add_node(&s, JOIN_ADDR, "wrong", NULL);
    do_listen(h, 1);
    for (int i = 0; i < 5; i++) {   /* five misses lock the sender for 30 s */
        clear_node(j);
        MP_CHECK(do_connect(j, h->addr) == MP_OK);
        MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 3000) >= 0);
        advance(&s, 1500);
    }
    h->t.ops->stop(&h->t);
    MP_CHECK(do_listen(h, 1) == MP_OK);   /* a new listen of the same session */
    strcpy(j->key, "right");
    clear_node(j);
    MP_CHECK(do_connect(j, h->addr) == MP_OK);
    MP_CHECK(wait_ev(&s, j, MP_EV_CONNECTED, 1, 3000) < 0);   /* still locked out */
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.guard_drops >= 1);
    node_stop(h); node_stop(j);
    sim_free(&s);
}

/* a partner that said goodbye still holds the seat until what it sent is delivered: nobody else gets in meanwhile */
static void test_closing_peer_holds_the_seat(void)
{
    sim s; sim_init(&s, 5);
    node *h = add_node(&s, HOST_ADDR, "k", NULL), *j1 = add_node(&s, JOIN_ADDR, "k", NULL);
    node *j2 = add_node(&s, mkaddr(10, 0, 0, 3, 40001), "k", NULL);
    MP_CHECK(connect_pair(&s, h, j1));
    uint8_t msg[40];
    fill(msg, sizeof msg, 3);
    MP_CHECK(j1->t.ops->send(&j1->t, nth_ev(j1, MP_EV_CONNECTED, 0)->peer, MP_SEND_STATE, msg, sizeof msg) == MP_OK);
    for (int i = 0; i < 4; i++) {   /* the host's application does not read: tick only */
        s.now += STEP_MS;
        h->t.ops->tick(&h->t, s.now); j1->t.ops->tick(&j1->t, s.now); poll_node(j1);
    }
    j1->t.ops->stop(&j1->t);
    j1->live = 0;
    MP_CHECK(do_connect(j2, h->addr) == MP_OK);
    for (int i = 0; i < 400; i++) {
        s.now += STEP_MS;
        h->t.ops->tick(&h->t, s.now); j2->t.ops->tick(&j2->t, s.now); poll_node(j2);
    }
    MP_CHECK(count_ev(j2, MP_EV_CONNECTED) == 0);
    MP_CHECK(count_ev(j2, MP_EV_CLOSED) == 1 && nth_ev(j2, MP_EV_CLOSED, 0)->why == MP_WHY_SESSION_FULL);
    mp_udp_stats st;
    mp_udp_stats_get(&h->t, &st);
    MP_CHECK(st.peers == 1);
    node_stop(h);
    j2->t.ops->stop(&j2->t);
    sim_free(&s);
}

/* the joiner checks the host as well (mutual proof): a raw node plays a host that never knew the code. variant 0: a public value of
 * zero; 1: a well-formed challenge and then an Accept that does not carry the host's proof; 2: an Accept before any Auth */
static void false_host(int variant)
{
    sim s; sim_init(&s, 1);
    node *j = add_node(&s, JOIN_ADDR, "k", NULL);
    node *fh = add_raw(&s, HOST_ADDR);
    uint8_t d[1500], out[600];
    MP_CHECK(do_connect(j, HOST_ADDR) == MP_OK);
    advance(&s, 10);
    int n = raw_find(fh, LNL_P_CONNECT_REQUEST, d, sizeof d);
    MP_CHECK(n >= 18);
    uint64_t ctime = rd64(d + 5);
    unsigned conn = (d[0] >> 5) & 3u;
    uint8_t acc[15] = { LNL_P_CONNECT_ACCEPT };
    le64(acc + 1, ctime); acc[9] = (uint8_t)conn;
    inject(&s, fh, j, acc, sizeof acc);
    advance(&s, 20);
    MP_CHECK(raw_find(fh, LNL_P_CHANNELED, d, sizeof d) == 4 + (int)MP_HS_HELLO_BYTES);   /* the Hello */
    size_t k = 0;
    out[k++] = (uint8_t)(LNL_P_CHANNELED | conn << 5); le16(out + k, 0); k += 2; out[k++] = 2;
    if (variant == 2) {
        out[k++] = MP_WIRE_ACCEPT; memset(out + k, 7, 32); k += 32;
    } else {
        out[k++] = MP_WIRE_CHALLENGE; memset(out + k, 5, 16); k += 16;
        memset(out + k, variant == 0 ? 0 : 9, MP_SRP_BYTES); k += MP_SRP_BYTES;
        if (variant == 1) out[k - MP_SRP_BYTES] = 0x42;
    }
    inject(&s, fh, j, out, k);
    advance(&s, 20);
    if (variant == 1) {   /* the joiner answered with its Auth; the false host sends a proof it cannot compute */
        MP_CHECK(raw_find(fh, LNL_P_CHANNELED, d, sizeof d) == 4 + (int)MP_HS_AUTH_BYTES);
        k = 0;
        out[k++] = (uint8_t)(LNL_P_CHANNELED | conn << 5); le16(out + k, 1); k += 2; out[k++] = 2;
        out[k++] = MP_WIRE_ACCEPT; memset(out + k, 7, 32); k += 32;
        inject(&s, fh, j, out, k);
    }
    if (variant == 2) {   /* nothing is concluded from an Accept the joiner did not ask for: it keeps waiting and gives up on the clock */
        advance(&s, 500);
        MP_CHECK(count_ev(j, MP_EV_CLOSED) == 0 && count_ev(j, MP_EV_CONNECTED) == 0);
    } else {
        MP_CHECK(wait_ev(&s, j, MP_EV_CLOSED, 1, 2000) >= 0);
        MP_CHECK(nth_ev(j, MP_EV_CLOSED, 0)->why == MP_WHY_WRONG_CODE && nth_ev(j, MP_EV_CONNECTED, 0) == NULL);
    }
    node_stop(j);
    sim_free(&s);
}

static void test_joiner_rejects_a_host_without_the_code(void)
{
    for (int v = 0; v < 3; v++)
        false_host(v);
}

#ifdef _WIN32
#define TEST_PID() plat_mono_ms()
#else
#define TEST_PID() getpid()
#endif

/* ---------------------------------------------------------------- real loopback sockets, one process */
typedef struct real { mp_transport t; mp_udp_cfg cfg; void *mem; } real;
typedef struct rrec { int connected, closed, why, final, pkts; uint32_t peer, len; uint8_t *msg; } rrec;


static int real_open(real *r, const char *version, int plain)
{
    mp_udp_cfg_default(&r->cfg);
    if (version)
        r->cfg.version = version;
    r->cfg.plain = plain;
    size_t need = mp_udp_mem_bytes(&r->cfg);
    r->mem = aligned_alloc(16, need);
    return r->mem && mp_udp_init(&r->t, r->mem, need, &r->cfg) == MP_OK;
}

static void real_free(real *r)
{
    free(r->mem);
    free(r);
}

static void real_step(real *r, unsigned wait_ms)
{
    plat_sock s[2];
    unsigned n = r->t.ops->socks(&r->t, s, 2);
    plat_udp_wait(s, n, wait_ms);
    r->t.ops->tick(&r->t, plat_mono_ms());
}

static void real_poll(real *r, rrec *o)
{
    mp_tr_event ev;
    while (r->t.ops->next(&r->t, &ev)) {
        if (ev.type == MP_EV_CONNECTED) {
            o->connected++;
            o->peer = ev.peer;
        } else if (ev.type == MP_EV_CLOSED) {
            o->closed++;
            o->why = ev.why;
            o->final = ev.final;
        } else if (ev.type == MP_EV_PACKET) {
            o->pkts++;
            free(o->msg);
            o->msg = malloc(ev.len);
            memcpy(o->msg, ev.data, ev.len);
            o->len = ev.len;
        }
    }
}

/* both transports in turns until done() or ms passed */
static int real_run(real *a, rrec *ar, real *b, rrec *br, int (*done)(const rrec *, const rrec *), unsigned ms)
{
    uint64_t end = plat_mono_ms() + ms;
    for (;;) {
        real_step(a, 2);
        real_step(b, 2);
        real_poll(a, ar);
        real_poll(b, br);
        if (done(ar, br))
            return 1;
        if (plat_mono_ms() > end)
            return 0;
    }
}

static int both_up(const rrec *a, const rrec *b) { return a->connected && b->connected; }
static int b_got(const rrec *a, const rrec *b) { (void)a; return b->pkts >= 1; }
static int a_got(const rrec *a, const rrec *b) { (void)b; return a->pkts >= 1; }
static int a_closed(const rrec *a, const rrec *b) { (void)b; return a->closed >= 1; }

static void test_real_sockets(void)
{
    static const char key[] = "real-socket-key";
    MP_CHECK(plat_net_init() == MP_OK);
    real *h = calloc(1, sizeof *h), *j = calloc(1, sizeof *j), *x = calloc(1, sizeof *x);
    MP_CHECK(real_open(h, NULL, 0) && real_open(j, NULL, 0) && real_open(x, NULL, 0));
    rrec hr, jr;
    memset(&hr, 0, sizeof hr);
    memset(&jr, 0, sizeof jr);
    plat_addr lo;
    unsigned port = 20000u + (unsigned)TEST_PID() % 20000u, tries = 0;
    int r;
    do {   /* the port may be taken by someone else */
        MP_CHECK(plat_addr_parse("127.0.0.1", (uint16_t)port, &lo) == MP_OK);
        mp_tr_target at = target_of(lo);
        r = h->t.ops->listen(&h->t, &at, key, sizeof key - 1);
        if (r != MP_OK)
            port++;
    } while (r != MP_OK && ++tries < 20);
    MP_CHECK(r == MP_OK);
    h->t.ops->set_room(&h->t, 1);
    {
        mp_tr_target at = target_of(lo);
        MP_CHECK(x->t.ops->listen(&x->t, &at, key, sizeof key - 1) == MP_E_IO);   /* the port is taken */
        MP_CHECK(h->t.ops->listen(&h->t, &at, key, sizeof key - 1) == MP_E_STATE);
        mp_tr_target to = target_of(lo);
        MP_CHECK(j->t.ops->connect(&j->t, &to, key, sizeof key - 1) == MP_OK);
    }
    MP_CHECK(real_run(h, &hr, j, &jr, both_up, 5000));
    uint32_t big = 200u * 1024u;
    uint8_t *m = malloc(big);
    fill(m, big, 0x31);
    MP_CHECK(h->t.ops->send(&h->t, hr.peer, MP_SEND_STATE, m, big) == MP_OK);
    MP_CHECK(real_run(h, &hr, j, &jr, b_got, 5000));
    MP_CHECK(jr.len == big && same_pattern(jr.msg, big, 0x31));
    fill(m, big / 2, 0x77);
    MP_CHECK(j->t.ops->send(&j->t, jr.peer, MP_SEND_CONTROL, m, big / 2) == MP_OK);
    MP_CHECK(real_run(h, &hr, j, &jr, a_got, 5000));
    MP_CHECK(hr.len == big / 2 && same_pattern(hr.msg, big / 2, 0x77));
    j->t.ops->stop(&j->t);
    MP_CHECK(real_run(h, &hr, j, &jr, a_closed, 3000));
    MP_CHECK(hr.closed == 1 && hr.why == MP_WHY_REMOTE);
    h->t.ops->stop(&h->t);
    free(m);
    free(hr.msg);
    free(jr.msg);
    real_free(h);
    real_free(j);
    real_free(x);
}

#ifndef _WIN32   /* the helper modes need files, fseek and a POSIX proxy loop: Linux only */
static uint64_t fnv64(const uint8_t *d, size_t n)
{
    uint64_t h = 1469598103934665603ULL;
    for (size_t i = 0; i < n; i++)
        h = (h ^ d[i]) * 1099511628211ULL;
    return h;
}

/* ---------------------------------------------------------------- helper modes for tests/interop_udp.sh and CNetUdpTests.cs */
#define SAY(...) do { printf(__VA_ARGS__); fflush(stdout); } while (0)

typedef struct peer_opts {
    int host, room, attempts, close_after, echo;
    unsigned port, seconds;
    const char *ip, *key, *send_file, *version;
} peer_opts;

static uint8_t *read_file(const char *path, uint32_t *len)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *b = malloc(n > 0 ? (size_t)n : 1u);
    if (!b || (n > 0 && fread(b, 1, (size_t)n, f) != (size_t)n)) {
        fclose(f);
        free(b);
        return NULL;
    }
    fclose(f);
    *len = (uint32_t)n;
    return b;
}

static int parse_peer(int argc, char **argv, peer_opts *o)
{
    int i = 2;
    memset(o, 0, sizeof *o);
    o->room = 1; o->attempts = 1; o->seconds = 60; o->ip = "127.0.0.1";
    if (argc < 5)
        return 0;
    o->host = strcmp(argv[i++], "host") == 0;
    if (!o->host)
        o->ip = argv[i++];
    o->port = (unsigned)atoi(argv[i++]);
    o->key = argv[i++];
    for (; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "--echo"))
            o->echo = 1;
        else if (i + 1 >= argc)
            return 0;
        else if (!strcmp(a, "--send")) o->send_file = argv[++i];
        else if (!strcmp(a, "--room")) o->room = atoi(argv[++i]);
        else if (!strcmp(a, "--version")) o->version = argv[++i];
        else if (!strcmp(a, "--attempts")) o->attempts = atoi(argv[++i]);
        else if (!strcmp(a, "--close-after")) o->close_after = atoi(argv[++i]);
        else if (!strcmp(a, "--seconds")) o->seconds = (unsigned)atoi(argv[++i]);
        else return 0;
    }
    return o->port > 0 && o->port < 65536;
}

static int peer_start(real *r, const peer_opts *o, const void *key, size_t key_len)
{
    plat_addr a;
    if (plat_net_init() != MP_OK || plat_addr_parse(o->ip, (uint16_t)o->port, &a) != MP_OK)
        return 0;
    mp_tr_target t = target_of(a);
    if (o->host) {
        if (r->t.ops->listen(&r->t, &t, key, key_len) != MP_OK)
            return 0;
        r->t.ops->set_room(&r->t, o->room);
        return 1;
    }
    return r->t.ops->connect(&r->t, &t, key, key_len) == MP_OK;
}

static int peer_done(real *r, uint8_t *send_buf, int code)
{
    r->t.ops->stop(&r->t);
    free(send_buf);
    real_free(r);
    return code;
}

static int run_peer(int argc, char **argv)
{
    peer_opts o;
    uint32_t send_len = 0;
    uint8_t *send_buf = NULL;
    real *r = calloc(1, sizeof *r);
    if (!parse_peer(argc, argv, &o) || !real_open(r, o.version ? o.version : MP_UDP_PLAIN_VERSION, 1) || !peer_start(r, &o, o.key, strlen(o.key))) {
        fprintf(stderr, "usage: test_udp --peer host PORT KEY | join IP PORT KEY [--send FILE] [--room 0|1] [--version V] [--attempts N] "
                        "[--close-after N] [--echo] [--seconds N]\n");
        return 2;
    }
    if (o.send_file && !(send_buf = read_file(o.send_file, &send_len))) {
        fprintf(stderr, "cannot read %s\n", o.send_file);
        return 2;
    }
    SAY("READY\n");
    uint64_t end = plat_mono_ms() + 1000ull * o.seconds;
    int got = 0, left = o.attempts;
    for (;;) {
        real_step(r, 10);
        mp_tr_event ev;
        while (r->t.ops->next(&r->t, &ev)) {
            if (ev.type == MP_EV_CONNECTED) {
                SAY("CONNECTED\n");
                if (send_buf && r->t.ops->send(&r->t, ev.peer, MP_SEND_STATE, send_buf, send_len) == MP_OK)
                    SAY("SENT %u %016llx\n", send_len, (unsigned long long)fnv64(send_buf, send_len));
            } else if (ev.type == MP_EV_PACKET) {
                got++;
                SAY("PACKET %u %016llx\n", ev.len, (unsigned long long)fnv64(ev.data, ev.len));
                if (o.close_after && got >= o.close_after) {
                    r->t.ops->close(&r->t, ev.peer, 0);
                    SAY("CLOSING\n");
                } else if (o.echo) {
                    r->t.ops->send(&r->t, ev.peer, MP_SEND_STATE, ev.data, ev.len);
                }
            } else if (ev.type == MP_EV_CLOSED) {
                SAY("CLOSED %d %d\n", ev.why, ev.final);
                if (o.host)
                    continue;
                if (ev.final || --left <= 0) {
                    real_step(r, 50);   /* lets a goodbye of our own go out */
                    return peer_done(r, send_buf, 0);
                }
                peer_start(r, &o, o.key, strlen(o.key));
            }
        }
        if (plat_mono_ms() > end) {
            SAY("TIMEOUT\n");
            return peer_done(r, send_buf, 3);
        }
    }
}

/* a UDP forwarder on loopback: LISTEN_PORT <-> TARGET_PORT, loss and duplicates both ways, packets delayed 0..40 ms (so reordered) */
typedef struct dpkt { uint64_t due; uint16_t len; uint8_t dir, used; uint8_t d[1500]; } dpkt;
#define DQ 8192

typedef struct proxy {
    plat_sock listen_sock, up_sock;
    plat_addr client, target;
    int have_client, loss;
    uint64_t rng;
    dpkt *q;
} proxy;

static uint64_t proxy_rnd(proxy *p)
{
    p->rng ^= p->rng << 13; p->rng ^= p->rng >> 7; p->rng ^= p->rng << 17;
    return p->rng;
}

static void proxy_queue(proxy *p, int dir, const uint8_t *d, size_t len, uint64_t now)
{
    if ((int)(proxy_rnd(p) % 100) < p->loss)
        return;
    int copies = 1 + ((int)(proxy_rnd(p) % 100) < 2);
    for (int c = 0; c < copies; c++)
        for (int k = 0; k < DQ; k++) {
            dpkt *q = &p->q[k];
            if (q->used)
                continue;
            q->used = 1; q->dir = (uint8_t)dir; q->len = (uint16_t)len;
            q->due = now + proxy_rnd(p) % 41u;
            memcpy(q->d, d, len);
            break;
        }
}

static void proxy_read(proxy *p, const plat_sock *s, int dir, uint64_t now)
{
    uint8_t buf[1500];
    for (int n = 0; n < 256; n++) {
        plat_addr from;
        long r = plat_udp_recv(s, &from, buf, sizeof buf);
        if (r == MP_E_AGAIN)
            return;
        if (r <= 0)
            continue;
        if (dir == 0) {
            p->client = from;
            p->have_client = 1;
        } else if (!p->have_client) {
            continue;
        }
        proxy_queue(p, dir, buf, (size_t)r, now);
    }
}

static int run_proxy(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "usage: test_udp --proxy LISTEN_PORT TARGET_PORT LOSS_PERCENT [SEED]\n");
        return 2;
    }
    proxy *p = calloc(1, sizeof *p);
    p->q = calloc(DQ, sizeof *p->q);
    p->loss = atoi(argv[4]);
    p->rng = (argc > 5 ? strtoull(argv[5], NULL, 10) : 1ull) * 0x9E3779B97F4A7C15ULL | 1ull;
    plat_addr la, any;
    if (plat_net_init() != MP_OK || plat_addr_parse("127.0.0.1", (uint16_t)atoi(argv[2]), &la) != MP_OK ||
        plat_addr_parse("127.0.0.1", (uint16_t)atoi(argv[3]), &p->target) != MP_OK || plat_addr_parse("127.0.0.1", 0, &any) != MP_OK ||
        plat_udp_open(&p->listen_sock, &la) != MP_OK || plat_udp_open(&p->up_sock, &any) != MP_OK) {
        fprintf(stderr, "proxy: cannot open the sockets\n");
        return 2;
    }
    SAY("READY\n");
    uint64_t end = plat_mono_ms() + 300000u;
    while (plat_mono_ms() < end) {
        plat_sock w[2] = { p->listen_sock, p->up_sock };
        plat_udp_wait(w, 2, 2);
        uint64_t now = plat_mono_ms();
        proxy_read(p, &p->listen_sock, 0, now);
        proxy_read(p, &p->up_sock, 1, now);
        for (int k = 0; k < DQ; k++) {
            dpkt *q = &p->q[k];
            if (!q->used || q->due > now)
                continue;
            q->used = 0;
            if (q->dir == 0)
                plat_udp_send(&p->up_sock, &p->target, q->d, q->len);
            else
                plat_udp_send(&p->listen_sock, &p->client, q->d, q->len);
        }
    }
    return 0;
}

#endif

int main(int argc, char **argv)
{
#ifndef _WIN32
    if (argc > 1 && !strcmp(argv[1], "--peer"))
        return run_peer(argc, argv);
    if (argc > 1 && !strcmp(argv[1], "--proxy"))
        return run_proxy(argc, argv);
#else
    (void)argc; (void)argv;
#endif
    test_connect_and_talk();
    test_wrong_version();
    test_update_door_is_silent();
    test_session_full();
    test_wrong_code_lock_and_tally();
    test_big_messages();
    test_loss_many_messages();
    test_classes();
    test_ring_limits();
    test_disconnect();
    test_stop_tells_the_partner();
    test_timeouts();
    test_silent_host_after_accept();
    test_pending_limits();
    test_preproof_rules();
    test_violation_after_proof();
    test_sealed_link();
    test_forged_before_proof();
    test_lost_accept_then_big_data();
    test_malformed_flood();
    test_preproof_merged_limit();
    test_guard_survives_relisten();
    test_closing_peer_holds_the_seat();
    test_joiner_rejects_a_host_without_the_code();
    test_real_sockets();
    return mp_test_done("test_udp");
}
