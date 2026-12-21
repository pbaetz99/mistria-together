/* The reliable ordered channel of LiteNetLib 2.0.0 (ReliableChannel.cs), see lnl_chan.h. */
/* Follows LiteNetLib 2.0.0, Copyright (c) 2020 Ruslan Pyrch, MIT license; see native/THIRD_PARTY_NOTICES.md. */
#include "lnl_chan.h"
#include <string.h>

#define WIRE_WIN 64          /* the wire window never changes; c->win only limits what this side holds and sends */

static int rel(int a, int b) { return (a - b + (int)LNL_MAX_SEQ + (int)LNL_MAX_SEQ / 2) % (int)LNL_MAX_SEQ - (int)LNL_MAX_SEQ / 2; }

static uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static void wr16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }

void lnl_chan_reset(lnl_chan *c)
{
    for (unsigned i = 0; i < LNL_WINDOW; i++) {
        if (c->tx_blk[i]) mp_pool_put(c->pool, c->tx_blk[i]);
        if (c->rx_blk[i]) mp_pool_put(c->pool, c->rx_blk[i]);
    }
    mp_pool *pool = c->pool;
    uint8_t *bufs[LNL_ASM_SLOTS];
    memcpy(bufs, c->asm_buf, sizeof bufs);
    uint32_t cap = c->asm_cap;
    uint8_t conn = c->conn_num, win = c->win;
    memset(c, 0, sizeof *c);
    c->pool = pool;
    memcpy(c->asm_buf, bufs, sizeof bufs);
    c->asm_cap = cap;
    c->conn_num = conn;
    c->win = win;
}

void lnl_chan_set_window(lnl_chan *c, unsigned win)
{
    c->win = (uint8_t)(win < 1 ? 1 : win > LNL_WINDOW ? LNL_WINDOW : win);
}

void lnl_chan_init(lnl_chan *c, mp_pool *pool, uint8_t conn_num, unsigned win, uint8_t *const asm_buf[LNL_ASM_SLOTS], uint32_t asm_cap)
{
    memset(c, 0, sizeof *c);
    c->pool = pool;
    c->conn_num = (uint8_t)(conn_num & 3u);
    lnl_chan_set_window(c, win);
    if (asm_buf) {
        for (unsigned i = 0; i < LNL_ASM_SLOTS; i++)
            c->asm_buf[i] = asm_buf[i];
        c->asm_cap = asm_cap;
    }
}

/* the slot handed out by the last lnl_chan_next is done with */
static void release_taken(lnl_chan *c)
{
    if (!c->taken)
        return;
    unsigned idx = c->rx_next % WIRE_WIN;
    if (c->rx_blk[idx]) mp_pool_put(c->pool, c->rx_blk[idx]);
    c->rx_blk[idx] = NULL;
    c->rx_next = (uint16_t)((c->rx_next + 1u) % LNL_MAX_SEQ);
    c->taken = 0;
}

void lnl_chan_drop_ahead(lnl_chan *c)
{
    release_taken(c);
    for (uint16_t seq = c->rx_next; rel(seq, c->rx_start) < WIRE_WIN; seq = (uint16_t)((seq + 1u) % LNL_MAX_SEQ)) {
        unsigned idx = seq % WIRE_WIN;
        if (c->rx_blk[idx]) mp_pool_put(c->pool, c->rx_blk[idx]);
        c->rx_blk[idx] = NULL;
        c->acks[idx / 8u] = (uint8_t)(c->acks[idx / 8u] & ~(1u << (idx % 8u)));
    }
}

unsigned lnl_chan_inflight(const lnl_chan *c)
{
    return (unsigned)((c->tx_next + LNL_MAX_SEQ - c->tx_start) % LNL_MAX_SEQ);
}

unsigned lnl_chan_room(const lnl_chan *c)
{
    unsigned used = lnl_chan_inflight(c), free_blocks = mp_pool_free(c->pool);
    unsigned room = used >= c->win ? 0u : c->win - used;
    return room < free_blocks ? room : free_blocks;
}

uint8_t *lnl_chan_reserve(lnl_chan *c, uint32_t payload, const lnl_frag *f)
{
    release_taken(c);
    uint32_t hdr = f ? LNL_HDR + LNL_FRAG_HDR : LNL_HDR;
    if (payload > LNL_MTU - hdr || lnl_chan_room(c) == 0)
        return NULL;
    uint8_t *b = mp_pool_get(c->pool);
    if (!b)
        return NULL;
    unsigned idx = c->tx_next % WIRE_WIN;
    b[0] = (uint8_t)(LNL_P_CHANNELED | (c->conn_num << 5) | (f ? 0x80u : 0u));
    wr16(b + 1, c->tx_next);
    b[3] = LNL_CHANNEL_ID;
    if (f) {
        wr16(b + 4, f->id);
        wr16(b + 6, f->part);
        wr16(b + 8, f->total);
    }
    c->tx_blk[idx] = b;
    c->tx_len[idx] = (uint16_t)(hdr + payload);
    c->tx_sent[idx] = 0;
    c->tx_time[idx] = 0;
    c->tx_next = (uint16_t)((c->tx_next + 1u) % LNL_MAX_SEQ);
    return b + hdr;
}

const uint8_t *lnl_chan_out(lnl_chan *c, uint64_t now, uint32_t resend_ms, size_t *len)
{
    release_taken(c);
    if (c->must_ack) {
        c->must_ack = 0;
        c->ack_pkt[0] = (uint8_t)(LNL_P_ACK | (c->conn_num << 5));
        wr16(c->ack_pkt + 1, c->rx_start);
        c->ack_pkt[3] = LNL_CHANNEL_ID;
        memcpy(c->ack_pkt + LNL_HDR, c->acks, sizeof c->acks);
        *len = LNL_ACK_BYTES;
        return c->ack_pkt;
    }
    unsigned n = lnl_chan_inflight(c);
    for (unsigned k = 0; k < n; k++) {
        unsigned idx = (c->tx_start + k) % LNL_MAX_SEQ % WIRE_WIN;
        if (!c->tx_blk[idx])
            continue;
        if (c->tx_sent[idx] && (now < c->tx_time[idx] || now - c->tx_time[idx] < resend_ms))
            continue;
        c->tx_sent[idx] = 1;
        c->tx_time[idx] = now;
        *len = c->tx_len[idx];
        return c->tx_blk[idx];
    }
    return NULL;
}

static void process_ack(lnl_chan *c, const uint8_t *pkt, size_t len)
{
    if (len != LNL_ACK_BYTES)
        return;
    int start = rd16(pkt + 1);
    int w = rel((int)c->tx_start, start);
    if (start >= (int)LNL_MAX_SEQ || w < 0 || w >= WIRE_WIN)
        return;
    for (uint16_t seq = c->tx_start; seq != c->tx_next; seq = (uint16_t)((seq + 1u) % LNL_MAX_SEQ)) {
        if (rel(seq, start) >= WIRE_WIN)
            break;
        unsigned idx = seq % WIRE_WIN;
        if (!(pkt[LNL_HDR + idx / 8u] & (1u << (idx % 8u))))
            continue;   /* false ack: the partner has not got it */
        if (seq == c->tx_start)
            c->tx_start = (uint16_t)((c->tx_start + 1u) % LNL_MAX_SEQ);
        if (c->tx_blk[idx]) mp_pool_put(c->pool, c->tx_blk[idx]);
        c->tx_blk[idx] = NULL;
    }
}

int lnl_chan_rx(lnl_chan *c, const uint8_t *pkt, size_t len)
{
    release_taken(c);
    if (len < LNL_HDR || len > LNL_MAX_DATAGRAM || pkt[3] != LNL_CHANNEL_ID)
        return 0;
    unsigned prop = pkt[0] & 0x1fu;
    if (prop == LNL_P_ACK) {
        process_ack(c, pkt, len);
        return 0;
    }
    if (prop != LNL_P_CHANNELED)
        return 0;
    if (prop == LNL_P_CHANNELED && (pkt[0] & 0x80u) && len < LNL_HDR + LNL_FRAG_HDR)
        return 0;
    int seq = rd16(pkt + 1);
    if (seq >= (int)LNL_MAX_SEQ)
        return 1;
    int relate = rel(seq, c->rx_start), rel_next = rel(seq, c->rx_next);
    if (rel_next >= (int)c->win)
        return 1;                       /* this side holds win packets at most, the partner resends */
    if (relate < 0)
        return 0;                       /* too old: no ack, like LiteNetLib */
    if (relate >= 2 * WIRE_WIN)
        return 1;
    if (relate >= WIRE_WIN) {           /* very new: move the ack window up to it */
        int new_start = (c->rx_start + relate - WIRE_WIN + 1) % (int)LNL_MAX_SEQ;
        while (c->rx_start != new_start) {
            unsigned i = c->rx_start % WIRE_WIN;
            c->acks[i / 8u] = (uint8_t)(c->acks[i / 8u] & ~(1u << (i % 8u)));
            c->rx_start = (uint16_t)((c->rx_start + 1u) % LNL_MAX_SEQ);
        }
    }
    unsigned idx = (unsigned)seq % WIRE_WIN;
    if (c->acks[idx / 8u] & (1u << (idx % 8u))) {
        c->must_ack = 1;                /* duplicate: say again that it arrived */
        return 0;
    }
    if (rel_next < 0)
        return 0;                       /* behind the delivery point without an ack bit: nothing to keep */
    uint8_t *b = mp_pool_get(c->pool);
    if (!b)
        return 1;                       /* no ack: the partner resends once there is room */
    memcpy(b, pkt, len);
    c->rx_blk[idx] = b;
    c->rx_len[idx] = (uint16_t)len;
    c->acks[idx / 8u] = (uint8_t)(c->acks[idx / 8u] | (1u << (idx % 8u)));
    c->must_ack = 1;
    return 0;
}

/* One fragment of a message: 0 = stored, 1 = message complete in asm slot *done, LNL_BAD = rule broken */
static int take_fragment(lnl_chan *c, const uint8_t *blk, size_t len, int *done)
{
    uint16_t id = rd16(blk + 4), part = rd16(blk + 6), total = rd16(blk + 8);
    size_t plen = len - (LNL_HDR + LNL_FRAG_HDR);
    int s = -1, fresh = -1;
    if (!c->asm_buf[0] || total == 0 || part >= total)
        return LNL_BAD;
    for (int i = 0; i < (int)LNL_ASM_SLOTS; i++) {
        if (c->asm_slot[i].on && c->asm_slot[i].id == id) s = i;
        else if (!c->asm_slot[i].on && fresh < 0) fresh = i;
    }
    if (s >= 0) {
        if (part != c->asm_slot[s].part || total != c->asm_slot[s].total)
            return LNL_BAD;
    } else {
        if (part != 0 || fresh < 0)
            return LNL_BAD;
        s = fresh;
        c->asm_slot[s].on = 1;
        c->asm_slot[s].id = id;
        c->asm_slot[s].total = total;
        c->asm_slot[s].part = 0;
        c->asm_slot[s].len = 0;
    }
    if ((uint64_t)c->asm_slot[s].len + plen > c->asm_cap)
        return LNL_BAD;
    memcpy(c->asm_buf[s] + c->asm_slot[s].len, blk + LNL_HDR + LNL_FRAG_HDR, plen);
    c->asm_slot[s].len += (uint32_t)plen;
    c->asm_slot[s].part++;
    if (c->asm_slot[s].part < total)
        return 0;
    c->asm_slot[s].on = 0;      /* its buffer stays readable until the next call: no other call starts a message before that */
    *done = s;
    return 1;
}

int lnl_chan_next(lnl_chan *c, const uint8_t **msg, uint32_t *len)
{
    release_taken(c);
    for (unsigned guard = 0; guard < 2u * LNL_WINDOW; guard++) {
        unsigned idx = c->rx_next % WIRE_WIN;
        uint8_t *b = c->rx_blk[idx];
        if (!b)
            return 0;
        size_t blen = c->rx_len[idx];
        if (b[0] & 0x80u) {
            int done = -1, r = take_fragment(c, b, blen, &done);
            if (r == LNL_BAD)
                return LNL_BAD;
            if (r == 1) {
                *msg = c->asm_buf[done];
                *len = c->asm_slot[done].len;
                c->taken = 1;
                return 1;
            }
        } else {
            *msg = b + LNL_HDR;
            *len = (uint32_t)(blen - LNL_HDR);
            c->taken = 1;
            return 1;
        }
        c->taken = 1;       /* parts or fragment consumed: step to the next sequence */
        release_taken(c);
    }
    return 0;
}
