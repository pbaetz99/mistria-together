/* lnl_chan.c: the reliable channel of LiteNetLib 2.0.0 (ReliableChannel.cs) between two C channels and against hand-made
 * datagrams in the exact LiteNetLib layout: order, duplicates, the ack packet, window rules, reliable-merged parts, fragments
 * (also two open at once and every broken rule), pool exhaustion, sequence wrap, 30 % loss both ways. */
#include "mp_test.h"
#include "../lnl_chan.h"
#include <stdlib.h>
#include <string.h>

#define POOL_BLOCKS 400u
#define ASM_CAP     (4u * 1024u * 1024u)

static mp_pool pool;
static uint8_t *pool_mem;
static uint8_t *asm_mem[2][LNL_ASM_SLOTS];
static uint32_t rng_state = 12345;

static uint32_t rnd(void) { rng_state = rng_state * 1664525u + 1013904223u; return rng_state >> 8; }

static void setup(void)
{
    size_t need = mp_pool_bytes(LNL_BLOCK, POOL_BLOCKS);
    free(pool_mem);
    pool_mem = aligned_alloc(MP_POOL_ALIGN, need);
    MP_CHECK(pool_mem && mp_pool_init(&pool, pool_mem, need, LNL_BLOCK, POOL_BLOCKS) == 0);
}

static void ch_init(lnl_chan *c, int who, unsigned win, int with_asm)
{
    if (!asm_mem[who][0])
        for (unsigned i = 0; i < LNL_ASM_SLOTS; i++)
            asm_mem[who][i] = malloc(ASM_CAP);
    lnl_chan_init(c, &pool, 1, win, with_asm ? asm_mem[who] : NULL, with_asm ? ASM_CAP : 0);
}

/* queue one message: single packet, or fragments when longer than LNL_SINGLE_MAX; false when the window is full */
static int send_msg(lnl_chan *c, const uint8_t *d, uint32_t n, uint16_t frag_id)
{
    if (n <= LNL_SINGLE_MAX) {
        uint8_t *p = lnl_chan_reserve(c, n, NULL);
        if (!p) return 0;
        memcpy(p, d, n);
        return 1;
    }
    uint32_t total = (n + LNL_FRAG_MAX - 1) / LNL_FRAG_MAX;
    for (uint32_t i = 0; i < total; i++) {
        uint32_t k = n - i * LNL_FRAG_MAX < LNL_FRAG_MAX ? n - i * LNL_FRAG_MAX : LNL_FRAG_MAX;
        lnl_frag f = { frag_id, (uint16_t)i, (uint16_t)total };
        uint8_t *p = lnl_chan_reserve(c, k, &f);
        if (!p) return 0;   /* the test sizes its messages so this does not happen after the first fragment */
        memcpy(p, d + i * LNL_FRAG_MAX, k);
    }
    return 1;
}

/* moves every datagram a wants to send to b; loss in percent */
static unsigned flow(lnl_chan *from, lnl_chan *to, uint64_t now, unsigned loss)
{
    unsigned n = 0;
    size_t len;
    const uint8_t *p;
    while ((p = lnl_chan_out(from, now, 25, &len)) != NULL) {
        n++;
        if (rnd() % 100 < loss)
            continue;
        MP_CHECK(len <= LNL_MAX_DATAGRAM);
        uint8_t prop = p[0] & 0x1f;
        MP_CHECK(prop == LNL_P_CHANNELED || prop == LNL_P_ACK || prop == LNL_P_RELIABLE_MERGED);
        lnl_chan_rx(to, p, len);
    }
    return n;
}

static void fill(uint8_t *p, uint32_t n, uint32_t seed)
{
    for (uint32_t i = 0; i < n; i++)
        p[i] = (uint8_t)((seed * 131u + i * 7u + (i >> 8)) & 255u);
}

static int drain(lnl_chan *c, uint32_t *count, uint32_t expect_first, uint32_t (*size_of)(uint32_t))
{
    const uint8_t *m;
    uint32_t n, got = 0;
    int r;
    static uint8_t want[1 << 17];
    while ((r = lnl_chan_next(c, &m, &n)) == 1) {
        uint32_t idx = expect_first + got++;
        uint32_t sz = size_of(idx);
        MP_CHECK(n == sz);
        if (n == sz && sz <= sizeof want) {
            fill(want, sz, idx);
            MP_CHECK(memcmp(m, want, sz) == 0);
        }
    }
    MP_CHECK(r == 0);
    *count += got;
    return (int)got;
}

static uint32_t size_mix(uint32_t i) { return 1u + (i * 37u) % LNL_SINGLE_MAX; }
static uint32_t size_big(uint32_t i) { return (i % 3u == 0) ? 3000u + i : 5u + i; }

/* --- raw packets in LiteNetLib layout */
static size_t raw_chan(uint8_t *b, uint8_t prop, unsigned conn, uint16_t seq, const uint8_t *pay, size_t n)
{
    b[0] = (uint8_t)(prop | (conn << 5));
    b[1] = (uint8_t)seq; b[2] = (uint8_t)(seq >> 8); b[3] = LNL_CHANNEL_ID;
    if (n) memcpy(b + 4, pay, n);
    return 4 + n;
}

static size_t raw_frag(uint8_t *b, uint16_t seq, uint16_t id, uint16_t part, uint16_t total, const uint8_t *pay, size_t n)
{
    b[0] = (uint8_t)(LNL_P_CHANNELED | (1u << 5) | 0x80u);
    b[1] = (uint8_t)seq; b[2] = (uint8_t)(seq >> 8); b[3] = LNL_CHANNEL_ID;
    b[4] = (uint8_t)id; b[5] = (uint8_t)(id >> 8); b[6] = (uint8_t)part; b[7] = (uint8_t)(part >> 8);
    b[8] = (uint8_t)total; b[9] = (uint8_t)(total >> 8);
    memcpy(b + 10, pay, n);
    return 10 + n;
}

static int take_one(lnl_chan *c, uint8_t *out, uint32_t *n)
{
    const uint8_t *m;
    int r = lnl_chan_next(c, &m, n);
    if (r == 1)
        memcpy(out, m, *n);
    return r;
}

static void test_basic_and_order(void)
{
    setup();
    lnl_chan a, b;
    ch_init(&a, 0, 64, 1); ch_init(&b, 1, 64, 1);
    uint8_t m[LNL_SINGLE_MAX];
    uint32_t got = 0, sent = 0;
    for (uint64_t now = 0; sent < 500 || got < 500; now += 20) {
        while (sent < 500) {
            uint32_t n = size_mix(sent);
            fill(m, n, sent);
            if (!send_msg(&a, m, n, 0)) break;
            sent++;
        }
        flow(&a, &b, now, 0);
        drain(&b, &got, got, size_mix);
        flow(&b, &a, now, 0);
        if (now > 100000) break;
    }
    MP_CHECK(got == 500 && sent == 500);
    MP_CHECK(lnl_chan_inflight(&a) == 0);       /* all acked */
    MP_CHECK(mp_pool_free(&pool) == POOL_BLOCKS - 0 || mp_pool_free(&pool) >= POOL_BLOCKS - 2);
    lnl_chan_reset(&a); lnl_chan_reset(&b);
    MP_CHECK(mp_pool_free(&pool) == POOL_BLOCKS);
}

static void test_order_dup_ack_format(void)
{
    setup();
    lnl_chan b;
    ch_init(&b, 1, 64, 1);
    uint8_t pk[5][64], out[64];
    size_t pl[5];
    for (unsigned i = 0; i < 5; i++) {
        uint8_t body[3] = { (uint8_t)('a' + i), (uint8_t)i, 9 };
        pl[i] = raw_chan(pk[i], LNL_P_CHANNELED, 1, (uint16_t)i, body, 3);
    }
    uint32_t n;
    static const unsigned order[5] = { 2, 0, 4, 1, 3 };
    MP_CHECK(lnl_chan_rx(&b, pk[2], pl[2]) == 0);
    MP_CHECK(take_one(&b, out, &n) == 0);                 /* seq 0 missing: nothing yet */
    for (unsigned k = 1; k < 5; k++)
        MP_CHECK(lnl_chan_rx(&b, pk[order[k]], pl[order[k]]) == 0);
    MP_CHECK(lnl_chan_rx(&b, pk[1], pl[1]) == 0);          /* duplicate of a held packet */
    for (unsigned i = 0; i < 5; i++) {
        MP_CHECK(take_one(&b, out, &n) == 1 && n == 3 && out[0] == 'a' + i && out[1] == i);
    }
    MP_CHECK(take_one(&b, out, &n) == 0);
    MP_CHECK(lnl_chan_rx(&b, pk[3], pl[3]) == 0);          /* duplicate of a delivered one: acked, not delivered again */
    MP_CHECK(take_one(&b, out, &n) == 0);
    size_t len;
    const uint8_t *ack = lnl_chan_out(&b, 0, 25, &len);
    MP_CHECK(ack && len == LNL_ACK_BYTES && (ack[0] & 0x1f) == LNL_P_ACK && (ack[0] >> 5) == 1);
    if (ack && len == LNL_ACK_BYTES) {
        MP_CHECK(ack[1] == 0 && ack[2] == 0 && ack[3] == LNL_CHANNEL_ID);   /* window start 0, channel id */
        MP_CHECK(ack[4] == 0x1f);                                           /* bits 0..4 */
        for (unsigned i = 5; i < 13; i++)
            MP_CHECK(ack[i] == 0);
    }
    MP_CHECK(lnl_chan_out(&b, 0, 25, &len) == NULL);       /* one ack, then quiet */
    lnl_chan_reset(&b);
}

static void test_window_rules(void)
{
    setup();
    lnl_chan b;
    ch_init(&b, 1, 64, 1);
    uint8_t pk[64], out[64], body[2] = { 1, 2 };
    size_t n;
    uint32_t len;
    /* 100 in-order packets move the window; a very old one is dropped without an ack */
    for (uint16_t s = 0; s < 100; s++) {
        n = raw_chan(pk, LNL_P_CHANNELED, 1, s, body, 2);
        MP_CHECK(lnl_chan_rx(&b, pk, n) == 0);
        MP_CHECK(take_one(&b, out, &len) == 1);
    }
    size_t alen;
    while (lnl_chan_out(&b, 0, 25, &alen)) {}
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 3, body, 2);
    lnl_chan_rx(&b, pk, n);
    MP_CHECK(take_one(&b, out, &len) == 0);
    MP_CHECK(lnl_chan_out(&b, 0, 25, &alen) == NULL);      /* "too old packet doesn't ack" */
    /* too new: 128 or more ahead of the window start, and 64 or more ahead of the next to deliver */
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 100 + 70, body, 2);
    MP_CHECK(lnl_chan_rx(&b, pk, n) == 1);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 100 + 500, body, 2);
    lnl_chan_rx(&b, pk, n);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 32768 - 1, body, 2);   /* far behind, wraps */
    lnl_chan_rx(&b, pk, n);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 40000, body, 2);        /* sequence >= MaxSequence */
    lnl_chan_rx(&b, pk, n);
    MP_CHECK(take_one(&b, out, &len) == 0);
    MP_CHECK(lnl_chan_out(&b, 0, 25, &alen) == NULL);
    /* within 64: held until the gap closes */
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 101, body, 2);
    MP_CHECK(lnl_chan_rx(&b, pk, n) == 0);
    MP_CHECK(take_one(&b, out, &len) == 0);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 100, body, 2);
    MP_CHECK(lnl_chan_rx(&b, pk, n) == 0);
    MP_CHECK(take_one(&b, out, &len) == 1 && take_one(&b, out, &len) == 1 && take_one(&b, out, &len) == 0);
    lnl_chan_reset(&b);

    /* before the proof: window 4 */
    lnl_chan p;
    ch_init(&p, 1, 4, 0);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 4, body, 2);
    MP_CHECK(lnl_chan_rx(&p, pk, n) == 1);
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 3, body, 2);
    MP_CHECK(lnl_chan_rx(&p, pk, n) == 0);
    MP_CHECK(take_one(&p, out, &len) == 0);
    for (uint16_t s = 0; s < 3; s++) {
        n = raw_chan(pk, LNL_P_CHANNELED, 1, s, body, 2);
        lnl_chan_rx(&p, pk, n);
    }
    unsigned got = 0;
    while (take_one(&p, out, &len) == 1) got++;
    MP_CHECK(got == 4);
    lnl_chan_reset(&p);
}

static void test_merged(void)
{
    setup();
    lnl_chan b;
    ch_init(&b, 1, 64, 1);
    uint8_t body[200], pk[300], out[300];
    uint32_t len;
    /* [u16 size][data] x3: each part is a message of its own */
    size_t o = 0;
    static const uint8_t sizes[3] = { 5, 1, 40 };
    for (unsigned i = 0; i < 3; i++) {
        body[o++] = sizes[i]; body[o++] = 0;
        memset(body + o, 'x' + i, sizes[i]);
        o += sizes[i];
    }
    size_t n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 0, body, o);
    MP_CHECK(lnl_chan_rx(&b, pk, n) == 0);
    for (unsigned i = 0; i < 3; i++) {
        MP_CHECK(take_one(&b, out, &len) == 1 && len == sizes[i] && out[0] == 'x' + i && out[len - 1] == 'x' + i);
    }
    MP_CHECK(take_one(&b, out, &len) == 0);
    /* a part with size 0 ends the packet, the next packet still comes */
    lnl_chan_reset(&b);
    o = 0;
    body[o++] = 2; body[o++] = 0; body[o++] = 'p'; body[o++] = 'q';
    body[o++] = 0; body[o++] = 0; body[o++] = 3; body[o++] = 0; body[o++] = 1; body[o++] = 2; body[o++] = 3;
    n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 0, body, o);
    lnl_chan_rx(&b, pk, n);
    body[0] = 1; body[1] = 0; body[2] = 'z';
    n = raw_chan(pk, LNL_P_CHANNELED, 1, 1, body, 3);
    lnl_chan_rx(&b, pk, n);
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 2 && out[0] == 'p');
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 3 && out[0] == 1 && out[1] == 0 && out[2] == 'z');   /* channeled body is not parsed as merged */
    MP_CHECK(take_one(&b, out, &len) == 0);
    lnl_chan_reset(&b);
    ch_init(&b, 1, 64, 1);
    /* a part that overruns the packet ends it; a lone size byte too; an empty merged packet delivers nothing but still takes a sequence */
    o = 0;
    body[o++] = 1; body[o++] = 0; body[o++] = 'a';
    body[o++] = 50; body[o++] = 0; body[o++] = 'b';      /* overrun */
    n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 0, body, o);
    lnl_chan_rx(&b, pk, n);
    n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 1, body, 1);   /* one stray byte */
    lnl_chan_rx(&b, pk, n);
    n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 2, body, 0);
    lnl_chan_rx(&b, pk, n);
    body[0] = 1; body[1] = 0; body[2] = 'k';
    n = raw_chan(pk, LNL_P_RELIABLE_MERGED, 1, 3, body, 3);
    lnl_chan_rx(&b, pk, n);
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 1 && out[0] == 'a');
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 1 && out[0] == 'k');
    MP_CHECK(take_one(&b, out, &len) == 0);
    lnl_chan_reset(&b);
}

static void test_fragments(void)
{
    setup();
    lnl_chan a, b;
    ch_init(&a, 0, 64, 1); ch_init(&b, 1, 64, 1);
    static uint8_t big[(1u << 20) + 8], got[(1u << 20) + 8];
    /* a 1 MiB + 1 message through the whole path, window 64: the sender is refilled as acks free the window */
    uint32_t n = (1u << 20) + 1;
    fill(big, n, 3);
    uint32_t total = (n + LNL_FRAG_MAX - 1) / LNL_FRAG_MAX, next = 0, have = 0;
    MP_CHECK(total == 1035);
    uint64_t now = 0;
    int done = 0;
    while (!done && now < 2000000) {
        while (next < total && lnl_chan_room(&a) > 0) {
            uint32_t off = next * LNL_FRAG_MAX, k = n - off < LNL_FRAG_MAX ? n - off : LNL_FRAG_MAX;
            lnl_frag f = { 9, (uint16_t)next, (uint16_t)total };
            uint8_t *p = lnl_chan_reserve(&a, k, &f);
            MP_CHECK(p != NULL);
            memcpy(p, big + off, k);
            next++;
        }
        flow(&a, &b, now, 0);
        const uint8_t *m; uint32_t l;
        int r;
        while ((r = lnl_chan_next(&b, &m, &l)) == 1) {
            MP_CHECK(l == n);
            if (l == n) memcpy(got, m, l);
            have++;
        }
        MP_CHECK(r == 0);
        flow(&b, &a, now, 0);
        done = have == 1;
        now += 20;
    }
    MP_CHECK(have == 1 && memcmp(got, big, n) == 0);

    /* two messages open at once, interleaved with a single one: all three arrive, the single one first */
    lnl_chan_reset(&b);
    uint8_t pk[LNL_MAX_DATAGRAM], x[20], out[3000];
    memset(x, 'x', sizeof x);
    uint8_t y[20];
    memset(y, 'y', sizeof y);
    size_t l;
    uint16_t s = 0;
    l = raw_frag(pk, s++, 7, 0, 2, x, 20); MP_CHECK(lnl_chan_rx(&b, pk, l) == 0);
    l = raw_frag(pk, s++, 8, 0, 2, y, 20); MP_CHECK(lnl_chan_rx(&b, pk, l) == 0);
    l = raw_chan(pk, LNL_P_CHANNELED, 1, s++, (const uint8_t *)"single", 6); MP_CHECK(lnl_chan_rx(&b, pk, l) == 0);
    l = raw_frag(pk, s++, 8, 1, 2, y, 10); MP_CHECK(lnl_chan_rx(&b, pk, l) == 0);
    l = raw_frag(pk, s++, 7, 1, 2, x, 5); MP_CHECK(lnl_chan_rx(&b, pk, l) == 0);
    uint32_t len;
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 6 && memcmp(out, "single", 6) == 0);
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 30 && out[0] == 'y' && out[29] == 'y');   /* id 8 finished first */
    MP_CHECK(take_one(&b, out, &len) == 1 && len == 25 && out[0] == 'x');
    MP_CHECK(take_one(&b, out, &len) == 0);

    /* every broken rule ends the link */
    struct { const char *what; uint16_t id, part, total; } bad[] = {
        { "part 1 first", 1, 1, 2 }, { "total 0", 1, 0, 0 }, { "part >= total", 1, 3, 3 },
    };
    for (unsigned i = 0; i < 3; i++) {
        lnl_chan_reset(&b);
        l = raw_frag(pk, 0, bad[i].id, bad[i].part, bad[i].total, x, 20);
        lnl_chan_rx(&b, pk, l);
        MP_CHECK(lnl_chan_next(&b, (const uint8_t **)&(const uint8_t *){0}, &len) == LNL_BAD);
    }
    lnl_chan_reset(&b);       /* part repeated, part skipped, total changed */
    l = raw_frag(pk, 0, 5, 0, 3, x, 20); lnl_chan_rx(&b, pk, l);
    l = raw_frag(pk, 1, 5, 0, 3, x, 20); lnl_chan_rx(&b, pk, l);
    MP_CHECK(take_one(&b, out, &len) == LNL_BAD);
    lnl_chan_reset(&b);
    l = raw_frag(pk, 0, 5, 0, 3, x, 20); lnl_chan_rx(&b, pk, l);
    l = raw_frag(pk, 1, 5, 2, 3, x, 20); lnl_chan_rx(&b, pk, l);
    MP_CHECK(take_one(&b, out, &len) == LNL_BAD);
    lnl_chan_reset(&b);
    l = raw_frag(pk, 0, 5, 0, 3, x, 20); lnl_chan_rx(&b, pk, l);
    l = raw_frag(pk, 1, 5, 1, 4, x, 20); lnl_chan_rx(&b, pk, l);
    MP_CHECK(take_one(&b, out, &len) == LNL_BAD);
    lnl_chan_reset(&b);       /* three open at once */
    for (uint16_t i = 0; i < 3; i++) { l = raw_frag(pk, i, (uint16_t)(20 + i), 0, 2, x, 20); lnl_chan_rx(&b, pk, l); }
    MP_CHECK(take_one(&b, out, &len) == LNL_BAD);
    lnl_chan_reset(&b);       /* too long: asm_cap + 1 bytes */
    {
        static uint8_t chunk[LNL_FRAG_MAX];
        memset(chunk, 1, sizeof chunk);
        uint32_t parts = ASM_CAP / LNL_FRAG_MAX + 2, bad_seen = 0;
        for (uint32_t i = 0; i < parts && !bad_seen; i++) {
            l = raw_frag(pk, (uint16_t)(i % 32768), 77, (uint16_t)i, (uint16_t)parts, chunk, sizeof chunk);
            lnl_chan_rx(&b, pk, l);
            int r = lnl_chan_next(&b, (const uint8_t **)&(const uint8_t *){0}, &len);
            if (r == LNL_BAD) bad_seen = 1;
            MP_CHECK(r != 1);
        }
        MP_CHECK(bad_seen);
    }
    lnl_chan_reset(&b);
    /* before the proof there is no assembler: any fragment is a violation */
    lnl_chan p;
    ch_init(&p, 1, 4, 0);
    l = raw_frag(pk, 0, 1, 0, 2, x, 20); lnl_chan_rx(&p, pk, l);
    MP_CHECK(take_one(&p, out, &len) == LNL_BAD);
    lnl_chan_reset(&p); lnl_chan_reset(&a); lnl_chan_reset(&b);
    MP_CHECK(mp_pool_free(&pool) == POOL_BLOCKS);
}

static void test_acks_and_pool(void)
{
    setup();
    lnl_chan a;
    ch_init(&a, 0, 64, 1);
    uint8_t *p;
    unsigned made = 0;
    while ((p = lnl_chan_reserve(&a, 10, NULL)) != NULL) { memset(p, 1, 10); made++; }
    MP_CHECK(made == 64 && lnl_chan_room(&a) == 0 && lnl_chan_inflight(&a) == 64);
    size_t len;
    unsigned sent = 0;
    while (lnl_chan_out(&a, 0, 25, &len)) sent++;
    MP_CHECK(sent == 64);
    MP_CHECK(lnl_chan_out(&a, 10, 25, &len) == NULL);           /* not due yet */
    unsigned again = 0;
    while (lnl_chan_out(&a, 26, 25, &len)) again++;
    MP_CHECK(again == 64);                                       /* resend after the delay */
    /* acks: wrong size, bad window start and a window start in the future are ignored */
    uint8_t ack[LNL_ACK_BYTES] = { LNL_P_ACK | (1 << 5), 0, 0, LNL_CHANNEL_ID };
    memset(ack + 4, 0xff, 9);
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES - 1);
    MP_CHECK(lnl_chan_inflight(&a) == 64);
    ack[1] = 64; ack[2] = 0;                                     /* window start 64 ahead of ours: relative -64, bad */
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES);
    MP_CHECK(lnl_chan_inflight(&a) == 64);
    ack[1] = 5; ack[2] = 0;                                      /* window start 5 > local 0: relative -5, bad */
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES);
    MP_CHECK(lnl_chan_inflight(&a) == 64);
    ack[1] = 0; ack[2] = 0x80;                                   /* >= 32768 */
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES);
    MP_CHECK(lnl_chan_inflight(&a) == 64);
    /* a "false ack" (bit clear) does not free; bits 2 and 0 do, and the window start moves over the contiguous front */
    ack[1] = 0; ack[2] = 0;
    memset(ack + 4, 0, 9);
    ack[4] = 0x05;
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES);
    MP_CHECK(lnl_chan_inflight(&a) == 63 && lnl_chan_room(&a) == 1);   /* start 0 -> 1; 2 acked but 1 not yet */
    ack[4] = 0x0f;
    lnl_chan_rx(&a, ack, LNL_ACK_BYTES);
    MP_CHECK(lnl_chan_inflight(&a) == 60);                       /* 1 and 3 freed, start moves 1 -> 4 */
    lnl_chan_reset(&a);
    MP_CHECK(mp_pool_free(&pool) == POOL_BLOCKS);

    /* pool exhaustion: reserve says no instead of failing later, and a held datagram is dropped with 1 */
    lnl_chan hog;
    ch_init(&hog, 1, 64, 0);
    void *held[POOL_BLOCKS + 1];
    unsigned n = 0;
    while ((held[n] = mp_pool_get(&pool)) != NULL) n++;
    MP_CHECK(n == POOL_BLOCKS);
    MP_CHECK(lnl_chan_reserve(&hog, 5, NULL) == NULL);
    uint8_t pk[16], body[2] = { 1, 2 };
    size_t pn = raw_chan(pk, LNL_P_CHANNELED, 1, 0, body, 2);
    MP_CHECK(lnl_chan_rx(&hog, pk, pn) == 1);
    for (unsigned i = 0; i < n; i++) mp_pool_put(&pool, held[i]);
    MP_CHECK(lnl_chan_rx(&hog, pk, pn) == 0);                    /* the partner's resend is taken once there is room */
    lnl_chan_reset(&hog);
}

/* sequence numbers wrap at 32768, 30 % loss both ways, mixed sizes with fragments: everything arrives once, in order */
static void test_wrap_and_loss(void)
{
    setup();
    lnl_chan a, b;
    ch_init(&a, 0, 64, 1); ch_init(&b, 1, 64, 1);
    static uint8_t m[8000];
    uint32_t sent = 0, got = 0, count = 3000;
    uint16_t frag_id = 0;
    uint64_t now = 0;
    while (got < count && now < 3000000) {
        while (sent < count && lnl_chan_room(&a) >= 6) {
            uint32_t n = size_big(sent);
            fill(m, n, sent);
            MP_CHECK(send_msg(&a, m, n, ++frag_id));
            sent++;
        }
        flow(&a, &b, now, 30);
        drain(&b, &got, got, size_big);
        flow(&b, &a, now, 30);
        now += 25;
    }
    MP_CHECK(got == count);
    lnl_chan_reset(&a); lnl_chan_reset(&b);
    MP_CHECK(mp_pool_free(&pool) == POOL_BLOCKS);
}

static void test_wrap_sequence(void)
{
    setup();
    lnl_chan a, b;
    ch_init(&a, 0, 64, 1); ch_init(&b, 1, 64, 1);
    static uint8_t m[100];
    uint32_t sent = 0, got = 0, count = 70000;
    uint64_t now = 0;
    while (got < count && now < 100000000) {
        while (sent < count && lnl_chan_room(&a) > 0) {
            fill(m, 100, sent);
            MP_CHECK(send_msg(&a, m, 100, 0));
            sent++;
        }
        flow(&a, &b, now, 0);
        const uint8_t *r; uint32_t l;
        while (lnl_chan_next(&b, &r, &l) == 1) {
            if (l != 100 || r[0] != (uint8_t)((got * 131u) & 255u)) MP_CHECK(0);
            got++;
        }
        flow(&b, &a, now, 0);
        now += 25;
    }
    MP_CHECK(got == count);
    lnl_chan_reset(&a); lnl_chan_reset(&b);
}

int main(void)
{
    test_basic_and_order();
    test_order_dup_ack_format();
    test_window_rules();
    test_merged();
    test_fragments();
    test_acks_and_pool();
    test_wrap_and_loss();
    test_wrap_sequence();
    return mp_test_done("test_lnl_chan");
}
