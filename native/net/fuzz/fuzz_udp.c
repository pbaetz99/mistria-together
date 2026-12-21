/* libFuzzer target for the UDP transport (udp_lnl.c, udp_rx.c, udp_hs.c, lnl_chan.c) over the mp_udp_io seam, no sockets.
 * One host and one joiner talk through a lossless queue; the input is a list of operations that inject raw datagrams (from
 * strangers, from the joiner's own address, to either side), mutate or drop or double the next datagram in flight, advance time,
 * send messages (up to the ring size, so fragments happen), close, flip the room flag, or restart a side with a wrong code.
 * Invariants: no crash, no leak, no overrun (ASan/UBSan); events are well formed (CONNECTED handle non-zero and new, PACKET
 * within max_packet, CLOSED once per connected handle, why in range); no more than MP_PREAUTH_MAX_PEERS pending at the host;
 * after stop no blocks are held and no peer or pending entry is left. Nothing here is a protocol claim beyond that.
 * PF-12: bit 4 of the first byte picks the sealed pair (the product: what reaches the link after the proof is opened first, so
 * mutations and injections hit the sealed-datagram decoder) or the plain pair (cfg.plain: the LiteNetLib decoder behind it). */
#include "../mp_err.h"
#include "../udp_lnl.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define Q_MAX    48
#define SEEN_MAX 16
#define RING     (64u * 1024u)
#define MSG_MAX  (60u * 1024u)

typedef struct dgram { uint8_t d[1500]; uint16_t len; plat_addr from; } dgram;
typedef struct side {
    mp_transport t;
    mp_udp_cfg cfg;
    mp_udp_io io;
    void *mem;
    size_t mem_bytes;
    dgram q[Q_MAX];
    unsigned qn;
    uint32_t open[4], seen[SEEN_MAX];
    unsigned nopen, nseen;
    uint32_t last;   /* the newest connected handle, 0 = none */
    int is_host;
} side;

static side H, J;
static plat_addr HADDR, JADDR, STRANGER[3];
static uint8_t mut_on, mut_flags, mut_mask;
static uint16_t mut_pos;

static void die(const char *why) { fprintf(stderr, "fuzz_udp invariant: %s\n", why); abort(); }

static plat_addr mk(unsigned d, unsigned port)
{
    plat_addr a;
    memset(&a, 0, sizeof a);
    a.family = 4; a.port = (uint16_t)port;
    a.ip[0] = 10; a.ip[3] = (uint8_t)d;
    return a;
}

static int same(const plat_addr *a, const plat_addr *b) { return a->port == b->port && memcmp(a->ip, b->ip, 16) == 0; }

static void put(side *to, const plat_addr *from, const uint8_t *d, size_t len)
{
    if (to->qn >= Q_MAX || len > sizeof to->q[0].d)
        return;
    dgram *g = &to->q[to->qn++];
    memcpy(g->d, d, len);
    g->len = (uint16_t)len;
    g->from = *from;
}

static int io_send(void *ctx, const plat_addr *dest, const void *buf, size_t len)
{
    side *me = ctx;
    side *to = same(dest, &HADDR) ? &H : same(dest, &JADDR) ? &J : NULL;
    if (!to || len > 1500)
        return MP_OK;                              /* a stranger's address: gone */
    uint8_t tmp[1500];
    memcpy(tmp, buf, len);
    const plat_addr *from = me->is_host ? &HADDR : &JADDR;
    if (mut_on) {
        mut_on = 0;
        if (mut_flags & 1)
            return MP_OK;                          /* drop */
        if (len && !(mut_flags & 4))
            tmp[mut_pos % len] ^= mut_mask;
        if (mut_flags & 4)
            len = mut_pos % (len + 1u);             /* cut short */
        if (mut_flags & 2)
            put(to, from, tmp, len);               /* and a copy */
    }
    put(to, from, tmp, len);
    return MP_OK;
}

static long io_recv(void *ctx, plat_addr *from, void *buf, size_t cap)
{
    side *me = ctx;
    if (me->qn == 0)
        return MP_E_AGAIN;
    dgram g = me->q[0];
    memmove(&me->q[0], &me->q[1], (me->qn - 1u) * sizeof me->q[0]);
    me->qn--;
    if (g.len > cap)
        return MP_E_LIMIT;
    *from = g.from;
    memcpy(buf, g.d, g.len);
    return g.len;
}

static void init_side(side *s, int host, int plain)
{
    s->is_host = host;
    mp_udp_cfg_default(&s->cfg);
    s->cfg.plain = plain;
    for (unsigned i = 0; i < MP_SEND_CLASSES; i++)
        s->cfg.ring_bytes[i] = RING;
    s->io.recv = io_recv; s->io.send = io_send; s->io.ctx = s;
    s->cfg.io = &s->io;
    s->cfg.seed = host ? 0x1234u : 0x5678u;
    size_t need = mp_udp_mem_bytes(&s->cfg);
    if (!s->mem)
        s->mem = aligned_alloc(16, (need + 15u) & ~(size_t)15u);
    s->mem_bytes = need;
    if (!s->mem || mp_udp_init(&s->t, s->mem, need, &s->cfg) != MP_OK)
        die("init");
}

static void drain(side *s, uint64_t now_unused)
{
    (void)now_unused;
    mp_tr_event ev;
    unsigned guard = 0;
    while (s->t.ops->next(&s->t, &ev)) {
        if (++guard > 100000u)
            die("events never end");
        if (ev.why > MP_WHY_NO_PARTNER)
            die("why out of range");
        if (ev.type == MP_EV_CONNECTED) {
            if (ev.peer == 0 || ev.len > MP_TR_LABEL_MAX || s->nopen >= 4)
                die("bad CONNECTED");
            for (unsigned i = 0; i < s->nseen; i++)
                if (s->seen[i] == ev.peer)
                    die("handle reused");
            if (s->nseen < SEEN_MAX)
                s->seen[s->nseen++] = ev.peer;
            s->open[s->nopen++] = ev.peer;
            s->last = ev.peer;
        } else if (ev.type == MP_EV_PACKET) {
            if (ev.len == 0 || ev.len > s->t.max_packet || !ev.data)
                die("bad PACKET");
            volatile uint8_t sink = ev.data[0] ^ ev.data[ev.len - 1u];   /* the whole span must be readable */
            (void)sink;
        } else if (ev.type == MP_EV_CLOSED) {
            if (ev.peer != 0) {
                unsigned k = 0;
                while (k < s->nopen && s->open[k] != ev.peer)
                    k++;
                if (k == s->nopen)
                    die("CLOSED for a handle not open");
                s->open[k] = s->open[--s->nopen];
                if (s->last == ev.peer)
                    s->last = 0;
            }
        } else if (ev.type != MP_EV_STATUS) {
            die("unknown event");
        }
        mp_udp_stats st;
        mp_udp_stats_get(&s->t, &st);
        if (st.pending > MP_PREAUTH_MAX_PEERS)
            die("too many pending");
    }
}

static void tick_both(uint64_t now)
{
    H.t.ops->tick(&H.t, now);
    drain(&H, now);
    J.t.ops->tick(&J.t, now);
    drain(&J, now);
}

static void setup(const char *jkey)
{
    static const char HK[] = "momi-mp/fuzz-A";
    mp_tr_target at;
    memset(&at, 0, sizeof at);
    at.addr = HADDR;
    if (H.t.ops->listen(&H.t, &at, HK, sizeof HK - 1u) != MP_OK)
        die("listen");
    H.t.ops->set_room(&H.t, 1);
    if (J.t.ops->connect(&J.t, &at, jkey, strlen(jkey)) != MP_OK)
        die("connect");
}

static void finish(void)
{
    side *both[2] = { &H, &J };
    for (int i = 0; i < 2; i++) {
        side *s = both[i];
        s->t.ops->stop(&s->t);
        mp_udp_stats st;
        mp_udp_stats_get(&s->t, &st);
        if (st.blocks_in_use != 0 || st.peers != 0 || st.pending != 0)
            die("state left after stop");
        s->qn = s->nopen = s->nseen = 0;
        s->last = 0;
    }
}

/* One handshake costs about 100 ms (bignum, ASan), so the interesting states are restored from a copy of the transports' memory:
 * the idle one for inputs that start with a fresh connect (the first byte is 0 mod 16) and the connected one for all others.
 * Everything a transport owns lives in its one block, so a byte copy back to the same address is a full reset. */
typedef struct snap { uint8_t *mem; uint32_t open[4], seen[SEEN_MAX]; unsigned nopen, nseen; uint32_t last; } snap;
static snap IDLE[2][2], LIVE[2][2];   /* [plain][side] */
static uint64_t LIVE_NOW[2];

static void snap_take(const side *s, snap *k)
{
    if (!k->mem && !(k->mem = malloc(s->mem_bytes)))
        die("snapshot memory");
    memcpy(k->mem, s->mem, s->mem_bytes);
    memcpy(k->open, s->open, sizeof k->open);
    memcpy(k->seen, s->seen, sizeof k->seen);
    k->nopen = s->nopen; k->nseen = s->nseen; k->last = s->last;
}

static void snap_put(side *s, const snap *k)
{
    memcpy(s->mem, k->mem, s->mem_bytes);
    memcpy(s->open, k->open, sizeof s->open);
    memcpy(s->seen, k->seen, sizeof s->seen);
    s->nopen = k->nopen; s->nseen = k->nseen; s->last = k->last;
    s->qn = 0;
}

static void build_snapshots(int plain)
{
    uint64_t now = 100000;
    init_side(&H, 1, plain);
    init_side(&J, 0, plain);
    snap_take(&H, &IDLE[plain][0]);
    snap_take(&J, &IDLE[plain][1]);
    setup("momi-mp/fuzz-A");
    for (unsigned i = 0; i < 400u && !(H.nopen && J.nopen); i++) {
        now += 10u;
        tick_both(now);
    }
    if (!H.nopen || !J.nopen)
        die("the honest pair does not connect");
    snap_take(&H, &LIVE[plain][0]);
    snap_take(&J, &LIVE[plain][1]);
    LIVE_NOW[plain] = now;
    finish();
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static int ready;
    static const char KEY_OK[] = "momi-mp/fuzz-A", KEY_BAD[] = "momi-mp/fuzz-B";
    if (!ready) {
        HADDR = mk(1, 7777); JADDR = mk(2, 40000);
        STRANGER[0] = mk(3, 1111); STRANGER[1] = mk(4, 2222); STRANGER[2] = mk(5, 3333);
        build_snapshots(0);
        build_snapshots(1);
        ready = 1;
    }
    int fresh = size == 0 || data[0] % 16u == 0, plain = size && (data[0] & 16u);
    uint64_t now = fresh ? 100000 : LIVE_NOW[plain];
    mut_on = 0;
    snap_put(&H, fresh ? &IDLE[plain][0] : &LIVE[plain][0]);
    snap_put(&J, fresh ? &IDLE[plain][1] : &LIVE[plain][1]);
    if (fresh)
        setup(KEY_OK);
    size_t i = 0;
    unsigned ops = 0;
    uint8_t buf[1500], msg[MSG_MAX];
    while (i + 2 <= size && ops++ < 400u) {
        uint8_t op = data[i++] % 8u, a = data[i++];
        uint8_t b = i < size ? data[i++] : 0, c = i < size ? data[i++] : 0;
        switch (op) {
        case 0: case 1: {   /* a raw datagram, length in b (up to 255, c adds 256 steps, up to a full datagram of 1500), bytes from the input */
            size_t len = (size_t)b + (c & 7u) * 256u, take;
            if (len > sizeof buf)
                len = sizeof buf;
            take = size - i < len ? size - i : len;
            if (take == 0 && len)
                break;
            memcpy(buf, data + i, take);
            i += take;
            if (op == 0)
                put(&H, a & 4u ? &JADDR : &STRANGER[a % 3u], buf, take);
            else
                put(&J, a & 4u ? &STRANGER[a % 3u] : &HADDR, buf, take);
            break;
        }
        case 2: {   /* advance time, with ticks of at most 50 ms */
            uint64_t span = ((uint64_t)a + 1u) * 40u + (b & 1u ? (uint64_t)c * 100u : 0u);
            unsigned steps = 0;
            for (uint64_t t = 0; t < span && steps < 400u; t += 50u, steps++) {
                now += 50u;
                tick_both(now);
            }
            break;
        }
        case 3:
            mut_on = 1; mut_pos = (uint16_t)(a | (b & 3u) << 8); mut_mask = c ? c : 0xFF; mut_flags = (uint8_t)(b >> 2);
            break;
        case 4: {   /* a message from one side to the newest peer */
            side *s = a & 1u ? &H : &J;
            size_t len = b & 1u ? (size_t)c * 230u : 1u + (size_t)c * 5u;
            if (len > MSG_MAX)
                len = MSG_MAX;
            for (size_t k = 0; k < len; k++)
                msg[k] = (uint8_t)(k * 7u + a);
            if (len)
                msg[0] = (uint8_t)(a >> 1);   /* the first byte is the packet kind: let the session pick any */
            int r = s->t.ops->send(&s->t, s->last, (a >> 1) % MP_SEND_CLASSES, msg, (uint32_t)len);
            if (r != MP_OK && r != MP_E_FULL && r != MP_E_STATE && r != MP_E_LIMIT && r != MP_E_ARG)
                die("send result");
            break;
        }
        case 5: {   /* close one link */
            side *s = a & 1u ? &H : &J;
            s->t.ops->close(&s->t, b & 1u ? s->last : (uint32_t)c, (a >> 1) % 4);
            drain(s, now);
            break;
        }
        case 6:
            H.t.ops->set_room(&H.t, a & 1);
            break;
        default: {   /* restart the joiner, with a wrong code if a is odd (rare: each one costs a proof) */
            if (b & 7u)
                break;
            mp_tr_target at;
            memset(&at, 0, sizeof at);
            at.addr = HADDR;
            J.t.ops->stop(&J.t);
            J.qn = J.nopen = 0; J.last = 0;
            const char *k = a & 1u ? KEY_BAD : KEY_OK;
            if (J.t.ops->connect(&J.t, &at, k, strlen(k)) != MP_OK)
                die("reconnect");
            break;
        }
        }
        drain(&H, now);
        drain(&J, now);
        /* let what is in flight be taken on both sides, bounded */
        for (unsigned r = 0; r < 4u && (H.qn || J.qn); r++)
            tick_both(now);
    }
    finish();
    return 0;
}
