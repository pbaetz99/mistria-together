/* S09a: the two shared headers. mpnet.h is the binary interface loader <-> net part (two libraries, built apart, swapped by
 * updates), so its layout is pinned here for both targets; session.h is the seam transport <-> session inside the net part.
 * A change to either header is its own small merge with MPNET_ABI raised, and this file changes with it.
 * The Windows build has no libc here (freestanding, like ../shim-windows): there only the layout is compiled. */
#include "../mpnet.h"
#include "../session.h"
#include <stddef.h>

_Static_assert(MPNET_ABI == 1u, "raise together with every change to mpnet.h or session.h, in a merge of its own");
_Static_assert(sizeof(void *) == 8 && sizeof(int) == 4, "x64 only, like the game");

/* loader -> net part */
_Static_assert(MPNET_CB_DATA_MAX == 264u && MPNET_CB_RING_SLOTS == 16u, "plan 1.2: at most 264 bytes, ring of 16");
_Static_assert(sizeof(mpnet_cb) == 276 && offsetof(mpnet_cb, data) == 12, "mpnet_cb layout");
_Static_assert(sizeof(mp_log) == 24, "mp_log is part of mp_host");
_Static_assert(offsetof(mp_host, abi) == 0, "abi is read before anything else");
_Static_assert(offsetof(mp_host, steam_init) == 4 && offsetof(mp_host, ctx) == 8 && offsetof(mp_host, steam_sym) == 16
               && offsetof(mp_host, steam_enter) == 24 && offsetof(mp_host, steam_leave) == 32
               && offsetof(mp_host, cb_take) == 40 && offsetof(mp_host, chan_take) == 48 && offsetof(mp_host, chan_put) == 56
               && offsetof(mp_host, chan_msg_max) == 64 && offsetof(mp_host, log) == 72 && offsetof(mp_host, data_dir) == 96,
               "mp_host layout");
_Static_assert(sizeof(mp_host) == 104, "mp_host size");
_Static_assert(_Generic(&mpnet_start, int (*)(const mp_host *): 1, default: 0), "mpnet_start signature");
_Static_assert(_Generic(&mpnet_stop, int (*)(uint32_t): 1, default: 0), "mpnet_stop signature");
_Static_assert(MP_E_ABI == -12, "what mpnet_start answers to a loader of another abi");

/* transport <-> session */
_Static_assert(sizeof(mp_tr_target) == 32 && offsetof(mp_tr_target, steam_id) == 24, "mp_tr_target layout");
_Static_assert(sizeof(mp_tr_event) == 32 && offsetof(mp_tr_event, data) == 16, "mp_tr_event layout");
_Static_assert(sizeof(mp_transport_ops) == 9 * sizeof(void *), "nine transport calls");
_Static_assert(MP_SEND_STATE < MP_SEND_CONTROL && MP_SEND_CONTROL < MP_SEND_SNAPSHOT && MP_SEND_SNAPSHOT < MP_SEND_UPDATE
               && MP_SEND_CLASSES == 4, "send order: state > control > snapshot > update");
_Static_assert(MP_WHY_LOCAL == 0, "a zeroed event carries no reason");

#ifndef _WIN32
#include "../mp_err.h"
#include "mp_test.h"
#include <string.h>

/* a loader as the net part sees it: one callback waiting, Steam alive until steam_dead */
typedef struct fake_loader { int callbacks, held, dead; } fake_loader;

static void *f_sym(void *ctx, const char *name) { (void)ctx; return strcmp(name, "SteamAPI_SteamUser_v023") == 0 ? ctx : NULL; }
static int f_enter(void *ctx) { fake_loader *l = ctx; if (l->dead) return 0; l->held++; return 1; }
static void f_leave(void *ctx) { ((fake_loader *)ctx)->held--; }
static int f_take(void *ctx, mpnet_cb *out)
{
    fake_loader *l = ctx;
    if (!l->callbacks) return 0;
    l->callbacks--;
    out->id = MPNET_CB_JOIN_REQUESTED;
    out->len = MPNET_CB_DATA_MAX;
    out->dropped = 0;
    memset(out->data, 7, sizeof out->data);
    return 1;
}

static void test_host(void)
{
    fake_loader l = { 1, 0, 0 };
    const mp_host h = { .abi = MPNET_ABI, .steam_init = 0, .ctx = &l, .steam_sym = f_sym, .steam_enter = f_enter,
                        .steam_leave = f_leave, .cb_take = f_take, .log = { NULL, NULL, MP_LOG_INFO }, .data_dir = "/nowhere" };
    mpnet_cb cb;
    MP_CHECK(h.chan_take == NULL && h.chan_put == NULL && h.chan_msg_max == 0);   /* file channel: no memory channel */
    MP_CHECK(h.steam_sym(h.ctx, "SteamAPI_SteamUser_v023") != NULL && h.steam_sym(h.ctx, "missing") == NULL);
    MP_CHECK(h.steam_enter(h.ctx) == 1 && l.held == 1);
    h.steam_leave(h.ctx);
    l.dead = 1;
    MP_CHECK(h.steam_enter(h.ctx) == 0 && l.held == 0);
    MP_CHECK(h.cb_take(h.ctx, &cb) == 1 && cb.id == 337 && cb.len == 264u && cb.data[263] == 7);
    MP_CHECK(h.cb_take(h.ctx, &cb) == 0);
    MP_CHECK(strcmp(mp_err_name(MP_E_ABI), "abi") == 0);
}

/* a transport as the session sees it: echoes what is sent to the one peer it "connected" */
typedef struct fake_tr { uint32_t peer, len; int room; uint8_t buf[8]; } fake_tr;

static int t_listen(mp_transport *t, const mp_tr_target *at, const void *key, size_t n) { (void)at; (void)key; (void)n; ((fake_tr *)t->state)->peer = 1; return MP_OK; }
static int t_connect(mp_transport *t, const mp_tr_target *to, const void *key, size_t n) { (void)t; (void)to; (void)key; (void)n; return MP_E_STATE; }
static void t_stop(mp_transport *t) { ((fake_tr *)t->state)->peer = 0; }
static void t_tick(mp_transport *t, uint64_t now_ms) { (void)t; (void)now_ms; }
static int t_next(mp_transport *t, mp_tr_event *ev)
{
    fake_tr *f = t->state;
    if (!f->len) return 0;
    *ev = (mp_tr_event){ .type = MP_EV_PACKET, .peer = f->peer, .data = f->buf, .len = f->len };
    f->len = 0;
    return 1;
}
static int t_send(mp_transport *t, uint32_t peer, int cls, const uint8_t *pkt, uint32_t len)
{
    fake_tr *f = t->state;
    if (peer != f->peer || cls < 0 || cls >= MP_SEND_CLASSES) return MP_E_STATE;
    if (len > t->max_packet) return MP_E_LIMIT;
    memcpy(f->buf, pkt, len);
    f->len = len;
    return MP_OK;
}
static void t_close(mp_transport *t, uint32_t peer, int reject) { (void)peer; (void)reject; ((fake_tr *)t->state)->peer = 0; }
static void t_set_room(mp_transport *t, int has_room) { ((fake_tr *)t->state)->room = has_room; }
static unsigned t_socks(mp_transport *t, plat_sock *out, unsigned cap) { (void)t; (void)out; (void)cap; return 0; }

static void test_transport(void)
{
    static const mp_transport_ops ops = { t_listen, t_connect, t_stop, t_tick, t_next, t_send, t_close, t_set_room, t_socks };
    fake_tr f = { 0 };
    mp_transport t = { &ops, &f, sizeof f.buf, MP_TR_UDP, 0 };
    mp_tr_target at = { 0 };
    mp_tr_event ev;
    MP_CHECK(t.ops->listen(&t, &at, "k", 1) == MP_OK);
    t.ops->set_room(&t, 1);
    t.ops->tick(&t, 0);
    MP_CHECK(f.room == 1 && t.ops->next(&t, &ev) == 0 && t.ops->socks(&t, NULL, 0) == 0);
    MP_CHECK(t.ops->send(&t, 1, MP_SEND_STATE, (const uint8_t *)"\1{}", 3) == MP_OK);
    MP_CHECK(t.ops->send(&t, 1, MP_SEND_UPDATE, (const uint8_t *)"123456789", 9) == MP_E_LIMIT);
    MP_CHECK(t.ops->next(&t, &ev) == 1 && ev.type == MP_EV_PACKET && ev.peer == 1 && ev.len == 3 && ev.data[0] == 1
             && ev.why == MP_WHY_LOCAL && ev.final == 0 && ev.peer_id == 0);
    t.ops->close(&t, 1, 0);
    MP_CHECK(t.ops->send(&t, 1, MP_SEND_CONTROL, (const uint8_t *)"x", 1) == MP_E_STATE);
    MP_CHECK(t.ops->connect(&t, &at, "k", 1) == MP_E_STATE);
    t.ops->stop(&t);
}

int main(void)
{
    test_host();
    test_transport();
    return mp_test_done("test_abi");
}
#endif
