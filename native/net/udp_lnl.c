/* UDP transport, part 1: public ops, peer table, events, raw sends, maintenance (pings, timeouts, goodbyes) and the send flush.
 * Receive is udp_rx.c, the join-code proof is udp_hs.c, the wire is documented in udp_lnl.h and lnl_chan.h. */
#include "udp_int.h"
#include "crypto.h"
#include "monocypher.h"
#include "plat.h"

#define DOTNET_EPOCH_MS   62135596800000ULL   /* 0001-01-01 to 1970-01-01, DateTime.Ticks of the Unix epoch / 10000 */
#define RING_MIN_BYTES    64u
#define RING_MAX_BYTES    (64u * 1024u * 1024u)
#define VERSION_MAX_BYTES 64u
#define NEXT_GUARD        4096u
#define PUMP_GUARD        256u

#define ALIGN16(x) (((x) + (size_t)15) & ~(size_t)15)

typedef struct udp_layout { size_t pool, ring[MP_SEND_CLASSES], asm_[LNL_ASM_SLOTS], total; } udp_layout;

static uint64_t elapsed(uint64_t now, uint64_t since) { return now > since ? now - since : 0; }

static uint32_t ring_size(const mp_udp_cfg *cfg, unsigned i)
{
    return cfg->ring_bytes[i] ? cfg->ring_bytes[i] : MP_UDP_RING_DEFAULT;
}

/* 0 for a bad config */
static int make_layout(const mp_udp_cfg *cfg, udp_layout *l)
{
    if (!cfg || (cfg->version && strlen(cfg->version) > VERSION_MAX_BYTES) ||
        (cfg->other_version && strlen(cfg->other_version) > VERSION_MAX_BYTES))
        return 0;
    size_t off = ALIGN16(sizeof(udp_state));
    size_t pool = mp_pool_bytes(LNL_BLOCK, UDP_POOL_BLOCKS);
    if (pool == 0)
        return 0;
    l->pool = off;
    off += ALIGN16(pool);
    for (unsigned i = 0; i < MP_SEND_CLASSES; i++) {
        uint32_t rb = ring_size(cfg, i);
        if (rb < RING_MIN_BYTES || rb > RING_MAX_BYTES)
            return 0;
        l->ring[i] = off;
        off += ALIGN16(rb);
    }
    for (unsigned i = 0; i < LNL_ASM_SLOTS; i++) {
        l->asm_[i] = off;
        off += ALIGN16(MP_MAX_UDP_MESSAGE_BYTES);
    }
    l->total = off;
    return 1;
}

void mp_udp_cfg_default(mp_udp_cfg *cfg)
{
    memset(cfg, 0, sizeof *cfg);
    cfg->version = MP_UDP_VERSION;
    cfg->other_version = MP_UDP_UPDATE_VERSION;
    for (unsigned i = 0; i < MP_SEND_CLASSES; i++)
        cfg->ring_bytes[i] = MP_UDP_RING_DEFAULT;
}

size_t mp_udp_mem_bytes(const mp_udp_cfg *cfg)
{
    udp_layout l;
    return make_layout(cfg, &l) ? l.total : 0;
}

/* ---------------------------------------------------------------- events */
unsigned udp_free_events(const udp_state *st) { return UDP_EVENTS - st->ev_count; }

static unsigned put_dec(uint8_t *o, unsigned v)
{
    uint8_t tmp[5];
    unsigned n = 0, k = 0;
    do { tmp[n++] = (uint8_t)('0' + v % 10u); v /= 10u; } while (v);
    while (n)
        o[k++] = tmp[--n];
    return k;
}

static unsigned put_hex(uint8_t *o, unsigned v)
{
    static const char H[] = "0123456789abcdef";
    uint8_t tmp[4];
    unsigned n = 0, k = 0;
    do { tmp[n++] = (uint8_t)H[v & 15u]; v >>= 4; } while (v);
    while (n)
        o[k++] = tmp[--n];
    return k;
}

/* "a.b.c.d:port" or "[g:g:g:g:g:g:g:g]:port", at most 47 bytes */
static unsigned fmt_label(uint8_t out[UDP_LABEL], const plat_addr *a)
{
    unsigned n = 0;
    if (a->family == 4) {
        for (unsigned i = 0; i < 4; i++) {
            n += put_dec(out + n, a->ip[i]);
            out[n++] = i < 3 ? '.' : ':';
        }
    } else {
        out[n++] = '[';
        for (unsigned i = 0; i < 8; i++) {
            n += put_hex(out + n, (unsigned)(a->ip[2 * i] << 8 | a->ip[2 * i + 1]));
            out[n++] = i < 7 ? ':' : ']';
        }
        out[n++] = ':';
    }
    return n + put_dec(out + n, a->port);
}

void udp_event_push(udp_state *st, uint32_t type, uint32_t peer, int why, int final, const plat_addr *label_of)
{
    if (st->ev_count >= UDP_EVENTS)
        return;   /* unreachable: the receive loop stops while fewer than 8 slots are free, and only a link ends one event */
    udp_event *e = &st->ev[(st->ev_head + st->ev_count) % UDP_EVENTS];
    e->type = type;
    e->peer = peer;
    e->why = (uint8_t)why;
    e->final = (uint8_t)final;
    e->label_len = label_of ? (uint8_t)fmt_label(e->label, label_of) : 0;
    st->ev_count++;
}

/* A proven link ended. A joiner counts a refusal of the code and tells the session whether to stop asking. */
void udp_closed(udp_state *st, const udp_peer *p, int why)
{
    int final = 0;
    if (st->role == UDP_ROLE_JOINER) {
        if (why == MP_WHY_WRONG_CODE)
            mp_tally_record(&st->tally, 0);
        final = mp_tally_blocked(&st->tally, 0);
    }
    udp_event_push(st, MP_EV_CLOSED, p->handle, why, final, NULL);
}

void udp_joiner_fail(udp_state *st, udp_peer *p, int why, int send_disconnect)
{
    if (send_disconnect)
        udp_peer_shut(st, p, 0);
    else
        udp_peer_free(st, p);
    if (why == MP_WHY_WRONG_CODE)
        mp_tally_record(&st->tally, 0);
    udp_event_push(st, MP_EV_CLOSED, 0, why, mp_tally_blocked(&st->tally, 0), NULL);
}

/* ---------------------------------------------------------------- table */
static int same_addr(const plat_addr *a, const plat_addr *b)
{
    return a->family == b->family && a->port == b->port && a->scope == b->scope && memcmp(a->ip, b->ip, 16) == 0;
}

udp_peer *udp_peer_find(udp_state *st, const plat_addr *a)
{
    for (unsigned i = 0; i < UDP_PEERS; i++)
        if (st->peer[i].state != PS_FREE && same_addr(&st->peer[i].addr, a))
            return &st->peer[i];
    return NULL;
}

unsigned udp_count(const udp_state *st, int state)
{
    unsigned n = 0;
    for (unsigned i = 0; i < UDP_PEERS; i++)
        n += st->peer[i].state == state;
    return n;
}

void udp_reset_rings(udp_state *st)
{
    for (unsigned i = 0; i < MP_SEND_CLASSES; i++)
        lnl_ring_reset(&st->ring[i]);
}

udp_peer *udp_peer_alloc(udp_state *st, const plat_addr *a, uint8_t conn_num, uint64_t conn_time)
{
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        if (p->state != PS_FREE)
            continue;
        memset(p, 0, sizeof *p);
        p->state = PS_PENDING;
        p->conn_num = conn_num & 3u;
        p->addr = *a;
        p->conn_time = conn_time;
        p->resend_ms = 100;
        p->handle = st->next_handle++;
        if (st->next_handle == 0)
            st->next_handle = 1;
        mp_sender_key_of(&p->skey, a);
        lnl_chan_init(&p->chan, &st->pool, p->conn_num, UDP_PREAUTH_WINDOW, NULL, 0);
        return p;
    }
    return NULL;
}

void udp_peer_free(udp_state *st, udp_peer *p)
{
    if (p->state == PS_LIVE)
        udp_reset_rings(st);
    lnl_chan_reset(&p->chan);
    crypto_wipe(&p->hs, sizeof p->hs);
    crypto_wipe(p->aead, sizeof p->aead);
    memset(p, 0, sizeof *p);
}

/* ---------------------------------------------------------------- raw sends */
int udp_raw_send(udp_state *st, const plat_addr *to, const void *buf, size_t len)
{
    udp_peer *p = udp_peer_find(st, to);
    if (p && p->sealed) {
        if (len + UDP_SEAL_BYTES > LNL_MAX_DATAGRAM || p->tx_n >= UDP_SEAL_LIMIT)   /* the receiver reads no more */
            return MP_E_LIMIT;
        uint8_t n[24], *o = st->tx;
        o[0] = UDP_SEAL_MARK;
        udp_wr64(o + 1, p->tx_n);
        udp_nonce(n, st->role == UDP_ROLE_HOST, p->tx_n++);
        crypto_aead_lock(o + UDP_SEAL_HDR, o + UDP_SEAL_HDR + len, p->aead, n, o, UDP_SEAL_HDR, buf, len);
        buf = o;
        len += UDP_SEAL_BYTES;
    }
    if (st->cfg.io)
        return st->cfg.io->send(st->cfg.io->ctx, to, buf, len);
    for (unsigned i = 0; i < st->nsock; i++)
        if (st->sock[i].family == to->family)
            return plat_udp_send(&st->sock[i], to, buf, len);
    return MP_E_ARG;
}

static size_t build_disconnect(uint8_t d[UDP_DISCONNECT_MIN + 1u], unsigned conn_num, uint64_t conn_time, int code)
{
    d[0] = (uint8_t)(LNL_P_DISCONNECT | (conn_num & 3u) << 5);
    udp_wr64(d + 1, conn_time);
    if (code)
        d[UDP_DISCONNECT_MIN] = (uint8_t)code;
    return code ? UDP_DISCONNECT_MIN + 1u : UDP_DISCONNECT_MIN;
}

void udp_raw_disconnect(udp_state *st, const plat_addr *to, unsigned conn_num, uint64_t conn_time, int code)
{
    uint8_t d[UDP_DISCONNECT_MIN + 1u];
    size_t n = build_disconnect(d, conn_num, conn_time, code);
    udp_raw_send(st, to, d, n);
}

/* The channel is emptied, one Disconnect goes out now and again every UDP_SHUT_RESEND_MS until ShutdownOk or UDP_SHUT_LINGER_MS. */
void udp_peer_shut(udp_state *st, udp_peer *p, int code)
{
    if (p->state == PS_LIVE)
        udp_reset_rings(st);
    lnl_chan_reset(&p->chan);
    crypto_wipe(&p->hs, sizeof p->hs);
    p->shut_len = (uint8_t)build_disconnect(p->shut_pkt, p->conn_num, p->conn_time, code);
    udp_raw_send(st, &p->addr, p->shut_pkt, p->shut_len);
    p->state = PS_SHUT;
    p->closing = 0;
    p->shut_since = p->last_shut = st->now;
}

/* ---------------------------------------------------------------- time and round trip */
uint64_t udp_connect_time(udp_state *st)
{
    uint64_t t = (plat_wall_ms() + DOTNET_EPOCH_MS) * 10000ULL;
    if (t <= st->last_ct)
        t = st->last_ct + 1;
    st->last_ct = t;
    return t;
}

unsigned udp_resend_ms(const udp_peer *p)
{
    unsigned d = 25u + (unsigned)(21u * p->rtt / 10u);
    return d < UDP_RESEND_MIN_MS ? UDP_RESEND_MIN_MS : d > UDP_RESEND_MAX_MS ? UDP_RESEND_MAX_MS : d;
}

void udp_set_rtt(udp_peer *p, uint64_t ms)
{
    p->rtt = (uint32_t)(ms < 1 ? 1 : ms > 5000 ? 5000 : ms);
    p->resend_ms = udp_resend_ms(p);
}

void udp_rtt_sample(udp_peer *p, uint64_t ms)
{
    if (p->rtt == 0) {
        udp_set_rtt(p, ms);
        return;
    }
    udp_set_rtt(p, ((uint64_t)p->rtt * 3u + (ms < 5000 ? ms : 5000)) / 4u);
}

/* ---------------------------------------------------------------- maintenance */
static void send_request(udp_state *st, udp_peer *p)
{
    uint8_t d[UDP_REQUEST_MIN + 28u + 2u + VERSION_MAX_BYTES];
    size_t asz = p->addr.family == 4 ? 16u : 28u, n = UDP_REQUEST_MIN + asz;
    memset(d, 0, n);
    d[0] = (uint8_t)(LNL_P_CONNECT_REQUEST | (p->conn_num & 3u) << 5);
    udp_wr32(d + 1, UDP_PROTOCOL_ID);
    udp_wr64(d + 5, p->conn_time);
    udp_wr32(d + 13, 0);
    d[17] = (uint8_t)asz;
    uint8_t *sa = d + UDP_REQUEST_MIN;   /* the target as a .NET SocketAddress: family, port (big endian), address */
    sa[0] = p->addr.family == 4 ? 2 : 10;
    sa[2] = (uint8_t)(p->addr.port >> 8);
    sa[3] = (uint8_t)p->addr.port;
    if (p->addr.family == 4) {
        memcpy(sa + 4, p->addr.ip, 4);
    } else {
        memcpy(sa + 8, p->addr.ip, 16);
        udp_wr32(sa + 24, p->addr.scope);
    }
    udp_wr16(d + n, (unsigned)st->version_len + 1u);
    memcpy(d + n + 2, st->version, st->version_len);
    n += 2 + st->version_len;
    udp_raw_send(st, &p->addr, d, n);
}

static void send_ping(udp_state *st, udp_peer *p)
{
    uint8_t d[3];
    p->ping_seq = (uint16_t)((p->ping_seq + 1u) % UDP_SEQ_MOD);
    d[0] = (uint8_t)(LNL_P_PING | (p->conn_num & 3u) << 5);
    udp_wr16(d + 1, p->ping_seq);
    udp_raw_send(st, &p->addr, d, sizeof d);
    p->ping_open = 1;
    p->ping_sent = st->now;
    p->next_ping = st->now + UDP_PING_MS;
}

static void maintain_connecting(udp_state *st, udp_peer *p)
{
    uint64_t now = st->now;
    if (elapsed(now, p->since) >= UDP_JOIN_MS) {
        udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 0);
        return;
    }
    if (p->attempts != 0 && elapsed(now, p->last_req) < UDP_REQUEST_MS)
        return;
    if (p->attempts >= UDP_REQUEST_SENDS) {
        udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 0);
        return;
    }
    send_request(st, p);
    p->attempts++;
    p->last_req = now;
}

static void maintain_linked(udp_state *st, udp_peer *p)
{
    uint64_t now = st->now;
    int host = st->role == UDP_ROLE_HOST;
    if (elapsed(now, p->last_rx) >= UDP_TIMEOUT_MS) {   /* a silent partner gets no packet, like LiteNetLib */
        if (p->state == PS_LIVE) {
            udp_closed(st, p, p->closing ? p->close_why : MP_WHY_UNREACHABLE);
            udp_peer_free(st, p);
        } else if (host) {
            udp_peer_free(st, p);
        } else {
            udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 0);
        }
        return;
    }
    if (p->state == PS_PENDING && elapsed(now, p->since) >= (host ? MP_PREAUTH_TIMEOUT_MS : UDP_JOIN_MS)) {
        if (host)
            udp_peer_shut(st, p, 0);
        else
            udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 1);
        return;
    }
    if (!p->closing && now >= p->next_ping)
        send_ping(st, p);
}

static void service_shut(udp_state *st, udp_peer *p)
{
    if (elapsed(st->now, p->shut_since) >= UDP_SHUT_LINGER_MS) {
        udp_peer_free(st, p);
        return;
    }
    if (elapsed(st->now, p->last_shut) >= UDP_SHUT_RESEND_MS) {
        udp_raw_send(st, &p->addr, p->shut_pkt, p->shut_len);
        p->last_shut = st->now;
    }
}

static void maintain(udp_state *st)
{
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        switch (p->state) {
        case PS_CONNECTING: maintain_connecting(st, p); break;
        case PS_PENDING:
        case PS_LIVE:       maintain_linked(st, p); break;
        case PS_SHUT:       service_shut(st, p); break;
        default: break;
        }
    }
}

/* ---------------------------------------------------------------- flush */
/* Cuts queued messages into packets, best class first, one packet at a time; two messages may be open (fragmented) at once. */
static void pump_rings(udp_state *st, udp_peer *p)
{
    for (unsigned n = 0; n < PUMP_GUARD; n++) {
        unsigned open = 0;
        for (unsigned c = 0; c < MP_SEND_CLASSES; c++)
            open += st->ring[c].open;
        int sent = 0;
        for (unsigned c = 0; c < MP_SEND_CLASSES && !sent; c++) {
            lnl_ring *r = &st->ring[c];
            int res = lnl_ring_pump(r, &p->chan, &p->frag_id, open < LNL_ASM_SLOTS || r->open);
            if (res == LNL_PUMP_NO_ROOM)
                return;
            sent = res == LNL_PUMP_SENT;
        }
        if (!sent)
            return;
    }
}

static void send_chan(udp_state *st, udp_peer *p)
{
    for (unsigned n = 0; n < 2u * LNL_WINDOW + 2u; n++) {
        size_t len;
        const uint8_t *d = lnl_chan_out(&p->chan, st->now, p->resend_ms, &len);
        if (!d || udp_raw_send(st, &p->addr, d, len) == MP_E_AGAIN)
            return;
    }
}

static void flush(udp_state *st)
{
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        if (p->state == PS_LIVE && !p->closing) {
            pump_rings(st, p);
            send_chan(st, p);
        } else if (p->state == PS_PENDING) {
            send_chan(st, p);
        }
    }
}

/* ---------------------------------------------------------------- ops */
static int open_sock(udp_state *st, const plat_addr *bind)
{
    if (st->nsock >= 2)
        return MP_E_FULL;
    int r = plat_udp_open(&st->sock[st->nsock], bind);
    if (r == MP_OK)
        st->nsock++;
    return r;
}

static void close_socks(udp_state *st)
{
    for (unsigned i = 0; i < st->nsock; i++)
        plat_udp_close(&st->sock[i]);
    st->nsock = 0;
}

static int is_any(const plat_addr *a)
{
    for (unsigned i = 0; i < 16; i++)
        if (a->ip[i])
            return 0;
    return 1;
}

static int op_listen(mp_transport *t, const mp_tr_target *at, const void *key, size_t key_len)
{
    udp_state *st = t->state;
    if (st->role != UDP_ROLE_IDLE)
        return MP_E_STATE;
    if (!at || !key || key_len == 0 || key_len > UDP_KEY_MAX || (at->addr.family != 4 && at->addr.family != 6))
        return MP_E_ARG;
    uint64_t seed = st->cfg.seed;
    if (!st->cfg.io) {
        if (plat_net_init() != MP_OK || open_sock(st, &at->addr) != MP_OK)
            return MP_E_IO;
        if (is_any(&at->addr)) {   /* one socket per family like LiteNetLib; the second is best effort */
            plat_addr other = at->addr;
            other.family = at->addr.family == 4 ? 6 : 4;
            other.scope = 0;
            open_sock(st, &other);
        }
    }
    if (!st->cfg.guard && seed == 0 && plat_random(&seed, sizeof seed) != MP_OK) {
        close_socks(st);
        return MP_E_IO;
    }
    if (!st->cfg.guard)   /* the session's guard is not reset by stop + listen */
        mp_guard_init(st->guard, st->cfg.log, seed, 0);
    mp_tally_init(&st->tally);
    st->key = key;
    st->key_len = key_len;
    st->room = 0;
    st->role = UDP_ROLE_HOST;
    return MP_OK;
}

static int op_connect(mp_transport *t, const mp_tr_target *to, const void *key, size_t key_len)
{
    udp_state *st = t->state;
    if (st->role == UDP_ROLE_HOST)
        return MP_E_STATE;
    if (!to || !key || key_len == 0 || key_len > UDP_KEY_MAX || to->addr.port == 0 ||
        (to->addr.family != 4 && to->addr.family != 6))
        return MP_E_ARG;
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        int s = st->peer[i].state;
        if (s == PS_CONNECTING || s == PS_PENDING || s == PS_LIVE)
            return MP_E_STATE;
    }
    for (unsigned i = 0; i < UDP_PEERS; i++)
        if (st->peer[i].state == PS_SHUT)
            udp_peer_free(st, &st->peer[i]);
    if (!st->cfg.io) {
        plat_addr any;
        memset(&any, 0, sizeof any);
        any.family = to->addr.family;
        close_socks(st);
        if (plat_net_init() != MP_OK || open_sock(st, &any) != MP_OK)
            return MP_E_IO;
    }
    udp_peer *p = udp_peer_alloc(st, &to->addr, 0, udp_connect_time(st));
    if (!p) {
        close_socks(st);
        return MP_E_FULL;
    }
    p->state = PS_CONNECTING;
    if (st->role == UDP_ROLE_IDLE)
        mp_tally_init(&st->tally);
    st->key = key;
    st->key_len = key_len;
    st->role = UDP_ROLE_JOINER;
    st->fresh = 1;   /* the clock of the peer starts at the next tick */
    return MP_OK;
}

static void op_stop(mp_transport *t)
{
    udp_state *st = t->state;
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        if ((p->state == PS_PENDING || p->state == PS_LIVE) && !p->closing)
            udp_raw_disconnect(st, &p->addr, p->conn_num, p->conn_time, 0);
        if (p->state != PS_FREE)
            udp_peer_free(st, p);
    }
    udp_reset_rings(st);
    st->ev_head = st->ev_count = 0;
    close_socks(st);
    crypto_wipe(&st->srp, sizeof st->srp);
    mp_tally_init(&st->tally);
    st->key = NULL;
    st->key_len = 0;
    st->role = UDP_ROLE_IDLE;
    st->room = 0;
    st->fresh = 0;
}

static void op_tick(mp_transport *t, uint64_t now)
{
    udp_state *st = t->state;
    st->now = now;
    if (st->role == UDP_ROLE_IDLE)
        return;
    if (st->fresh) {
        for (unsigned i = 0; i < UDP_PEERS; i++) {
            udp_peer *p = &st->peer[i];
            if (p->state == PS_CONNECTING)
                p->since = p->last_rx = p->last_req = now;
        }
        st->fresh = 0;
    }
    udp_rx_poll(st);
    udp_hs_drain(st);
    maintain(st);
    flush(st);
    uint32_t in_use = st->pool.count - mp_pool_free(&st->pool);
    if (in_use > st->stats.blocks_peak)
        st->stats.blocks_peak = in_use;
}

static udp_peer *live_peer(udp_state *st, uint32_t handle)
{
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        if (p->state == PS_LIVE && (handle == 0 || p->handle == handle))
            return p;
    }
    return NULL;
}

static int op_next(mp_transport *t, mp_tr_event *ev)
{
    udp_state *st = t->state;
    for (unsigned n = 0; n < NEXT_GUARD; n++) {
        if (st->ev_count) {
            const udp_event *e = &st->ev[st->ev_head];
            memset(ev, 0, sizeof *ev);
            ev->type = e->type;
            ev->peer = e->peer;
            ev->why = e->why;
            ev->final = e->final;
            if (e->label_len) {
                memcpy(st->label, e->label, e->label_len);
                ev->data = st->label;
                ev->len = e->label_len;
            }
            st->ev_head = (st->ev_head + 1u) % UDP_EVENTS;
            st->ev_count--;
            return 1;
        }
        udp_peer *p = live_peer(st, 0);
        if (!p)
            return 0;
        const uint8_t *msg;
        uint32_t len;
        int r = lnl_chan_next(&p->chan, &msg, &len);
        if (r == 1 && len > 0) {
            memset(ev, 0, sizeof *ev);
            ev->type = MP_EV_PACKET;
            ev->peer = p->handle;
            ev->data = msg;
            ev->len = len;
            return 1;
        }
        if (r == 1)
            continue;
        if (r == LNL_BAD) {   /* fragments out of order or too many: end the link */
            st->stats.violations++;
            mp_logf(st->cfg.log, MP_LOG_WARN, "udp: protocol violation after the proof, link closed");
            udp_peer_shut(st, p, 0);
            udp_closed(st, p, MP_WHY_LOCAL);
            continue;
        }
        if (!p->closing)
            return 0;
        udp_closed(st, p, p->close_why);   /* the partner said goodbye and everything it sent before is delivered */
        udp_peer_free(st, p);
    }
    return 0;
}

static int op_send(mp_transport *t, uint32_t peer, int cls, const uint8_t *pkt, uint32_t len)
{
    udp_state *st = t->state;
    if (cls < 0 || cls >= (int)MP_SEND_CLASSES || !pkt || len == 0)
        return MP_E_ARG;
    udp_peer *p = peer ? live_peer(st, peer) : NULL;
    if (!p || p->closing)
        return MP_E_STATE;
    if (len > t->max_packet)
        return MP_E_LIMIT;
    int r = lnl_ring_put(&st->ring[cls], pkt, len);
    if (r == MP_E_FULL)
        st->stats.send_full[cls]++;
    return r;
}

static void op_close(mp_transport *t, uint32_t peer, int reject)
{
    udp_state *st = t->state;
    udp_peer *p = peer ? live_peer(st, peer) : NULL;
    if (!p || p->closing)
        return;
    udp_peer_shut(st, p, reject >= MP_REJECT_WRONG_CODE && reject <= MP_REJECT_VERSION_MISMATCH ? reject : 0);
    udp_closed(st, p, MP_WHY_LOCAL);
}

static void op_set_room(mp_transport *t, int has_room)
{
    ((udp_state *)t->state)->room = has_room != 0;
}

static unsigned op_socks(mp_transport *t, plat_sock *out, unsigned cap)
{
    udp_state *st = t->state;
    unsigned n = st->nsock < cap ? st->nsock : cap;
    if (st->cfg.io || !out)
        return 0;
    for (unsigned i = 0; i < n; i++)
        out[i] = st->sock[i];
    return n;
}

static const mp_transport_ops UDP_OPS = {
    op_listen, op_connect, op_stop, op_tick, op_next, op_send, op_close, op_set_room, op_socks,
};

int mp_udp_init(mp_transport *t, void *mem, size_t mem_size, const mp_udp_cfg *cfg)
{
    udp_layout l;
    if (!t || !mem || !make_layout(cfg, &l) || ((uintptr_t)mem & 15u))
        return MP_E_ARG;
    if (mem_size < l.total)
        return MP_E_FULL;
    uint8_t *base = mem;
    udp_state *st = (udp_state *)(void *)base;
    memset(st, 0, sizeof *st);
    st->cfg = *cfg;
    st->version = cfg->version ? cfg->version : MP_UDP_VERSION;
    st->other_version = cfg->other_version ? cfg->other_version : MP_UDP_UPDATE_VERSION;
    st->version_len = strlen(st->version);
    st->other_len = strlen(st->other_version);
    st->next_handle = 1;
    st->guard = cfg->guard ? cfg->guard : &st->own_guard;
    if (mp_pool_init(&st->pool, base + l.pool, mp_pool_bytes(LNL_BLOCK, UDP_POOL_BLOCKS), LNL_BLOCK, UDP_POOL_BLOCKS) != MP_OK)
        return MP_E_ARG;
    for (unsigned i = 0; i < MP_SEND_CLASSES; i++)
        lnl_ring_init(&st->ring[i], base + l.ring[i], ring_size(cfg, i));
    for (unsigned i = 0; i < LNL_ASM_SLOTS; i++)
        st->asm_mem[i] = base + l.asm_[i];
    mp_tally_init(&st->tally);
    t->ops = &UDP_OPS;
    t->state = st;
    t->max_packet = MP_MAX_UDP_MESSAGE_BYTES;
    t->kind = MP_TR_UDP;
    t->throttles_states = 0;
    return MP_OK;
}

void mp_udp_stats_get(const mp_transport *t, mp_udp_stats *out)
{
    const udp_state *st = t->state;
    *out = st->stats;
    out->peers = udp_count(st, PS_LIVE);
    out->pending = udp_count(st, PS_PENDING);
    out->blocks_in_use = st->pool.count - mp_pool_free(&st->pool);
    if (out->blocks_in_use > out->blocks_peak)
        out->blocks_peak = out->blocks_in_use;
}
