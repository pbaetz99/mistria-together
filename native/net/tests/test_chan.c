/* chan.c: the memory channel behind chan.h, over the real channel core (../common/channel.c) with the Windows limit of 32 700
 * bytes per message. The game side here does what the mod will (S16b): one mp|io call sends a piece and reads the slot.
 * Cases: a state of 1 MiB in pieces arrives bit-equal, both ways; a wrong piece order, a piece twice and too many bytes are
 * refused; the echo over the channel with the game on its own thread (make tsan). */
#define _GNU_SOURCE
#define MP_CHAN_MSG_MAX 32700u
#include "../../common/channel.h"
#include "../chan.h"
#include "../files.h"
#include "../mp_err.h"
#include "mp_test.h"
#include "t_os.h"
#include <stdatomic.h>
#ifdef _WIN32
/* the freestanding test build links the product's imports only (no CRITICAL_SECTION): the core takes the net part's lock */
#undef MP_MUTEX_INIT
#undef MP_MUTEX_LOCK
#undef MP_MUTEX_UNLOCK
static plat_mutex core_mu;
#define MP_MUTEX_INIT(m)   ((void)(m), (void)plat_mutex_init(&core_mu))
#define MP_MUTEX_LOCK(m)   ((void)(m), plat_mutex_lock(&core_mu))
#define MP_MUTEX_UNLOCK(m) ((void)(m), plat_mutex_unlock(&core_mu))
#endif
#include "../../common/channel.c"

/* ---------- the game side: mp|io calls and the slot ---------- */
typedef struct { uint32_t proto, seq, drop, count, len[MP_CHAN_SLOTS]; const uint8_t *msg[MP_CHAN_SLOTS]; } view_t;
typedef struct { uint32_t seq, n, next, len, pieces; int open, done, bad, cut_in_char, gone; uint8_t *buf; } join_t;   /* 'r' put together */

static char env_slot[MP_CHAN_SLOT_MAX + 1];
static char io_name[6 + MP_CHAN_MSG_MAX + 2];
static uint32_t acked_seq, acked_i;   /* the last ack the net part sent the game */
static int acks;

static uint32_t num(const uint8_t **p)
{
    uint32_t v = 0;
    while (**p >= '0' && **p <= '9')
        v = v * 10 + (uint32_t)(*(*p)++ - '0');
    return v;
}

static void game_io(const void *payload, uint32_t len, view_t *v)
{
    memcpy(io_name, "mp|io|", 6);
    memcpy(io_name + 6, payload, len);
    io_name[6 + len] = 0;
    mp_chan_set(io_name);
    const uint8_t *p = (const uint8_t *)env_slot + 1;
    memset(v, 0, sizeof *v);
    v->proto = num(&p); p++;
    v->seq = num(&p); p++;
    v->drop = num(&p); p++;
    v->count = num(&p);
    for (uint32_t i = 0; i < v->count && i < MP_CHAN_SLOTS; i++) {
        v->msg[i] = ++p;
        while (*p && *p != MP_CHAN_SEP)
            p++;
        v->len[i] = (uint32_t)(p - v->msg[i]);
    }
}
static void game_say(const char *text, view_t *v) { game_io(text, (uint32_t)strlen(text), v); }

/* What the mod does with one slot it read: notes acks, puts 'r' pieces together and queues the acks for those of a long message. */
enum { ACKQ = 64 };
typedef struct { uint32_t n, seq[ACKQ], i[ACKQ]; } ackq_t;

static void game_take(const view_t *v, join_t *j, ackq_t *q)
{
    for (uint32_t k = 0; k < v->count; k++) {
        const uint8_t *p = v->msg[k] + 1, *end = v->msg[k] + v->len[k];
        uint32_t seq = num(&p); p++;
        uint32_t i = num(&p);
        if (v->msg[k][0] == 'a') {
            acked_seq = seq; acked_i = i; acks++;
            continue;
        }
        p++;
        uint32_t n = num(&p); p++;
        if (v->msg[k][0] != 'r' || !j) { if (j) j->bad++; continue; }
        if (i == 0) { j->open = 1; j->done = 0; j->seq = seq; j->n = n; j->next = 0; j->len = 0; }
        else if (!j->open || seq != j->seq || n != j->n || i != j->next) { j->open = 0; j->bad++; continue; }
        if (p < end && (*p & 0xC0) == 0x80)
            j->cut_in_char++;
        memcpy(j->buf + j->len, p, (size_t)(end - p));
        j->len += (uint32_t)(end - p); j->next = i + 1; j->pieces++;
        if (n > 1 && q->n < ACKQ) { q->seq[q->n] = seq; q->i[q->n++] = i; }
        if (j->next == n) { j->open = 0; j->done = 1; j->gone = j->len == 0; }
    }
}

/* The slot in *v, then one mp|io call per ack; each of those calls fills the slot again, so it is read again. */
static void game_read(view_t *v, join_t *j)
{
    static ackq_t q;   /* game thread only */
    char ack[32];
    q.n = 0;
    game_take(v, j, &q);
    for (uint32_t k = 0; k < q.n; k++) {
        snprintf(ack, sizeof ack, "a%u.%u", (unsigned)q.seq[k], (unsigned)q.i[k]);
        game_say(ack, v);
        game_take(v, j, &q);
    }
}

/* ---------- the net side ---------- */
static int take(void *ctx, uint8_t *dst, uint32_t cap) { (void)ctx; return mp_chan_take_out(dst, cap); }
static int put(void *ctx, const uint8_t *src, uint32_t len) { (void)ctx; return mp_chan_put_in(src, len); }

static mp_mem_ch M;
static mp_ch ch;
static uint64_t now = 1000;
static void tick(void) { ch.ops->tick(&ch, ++now); }

static int recv_is(int kind, const char *want)
{
    const uint8_t *m = NULL;
    long n = ch.ops->recv(&ch, kind, &m);
    return want ? n == (long)strlen(want) && memcmp(m, want, (size_t)n) == 0 : n == 0;
}

/* 1 MiB of text as a state may hold it: no NUL, no 0x1e, with characters of two, three and four bytes so that cuts fall inside them */
static uint8_t big[MP_MAX_JSON_BYTES], back[MP_MAX_JSON_BYTES + 64];
static void fill_big(void)
{
    static const char *const ch_[] = { "a", "\xc3\xa4", "\xe2\x82\xac", "\xf0\x9f\x8c\xbe", "\"", "7" };
    uint32_t n = 0, k = 0;
    while (n < sizeof big) {
        const char *c = ch_[(k * 7 + k / 5) % 6];
        k++;
        size_t l = strlen(c);
        if (n + l > sizeof big)
            c = "z", l = 1;
        memcpy(big + n, c, l);
        n += (uint32_t)l;
    }
}

#define PIECE (MP_CHAN_MSG_MAX - MP_CH_HDR_MAX)   /* bytes of text in one piece */

static void test_small(void)
{
    view_t v;
    MP_CHECK(mp_mem_ch_init(NULL, &ch, NULL, take, put, MP_CHAN_MSG_MAX) == MP_E_ARG);
    MP_CHECK(mp_mem_ch_init(&M, NULL, NULL, take, put, MP_CHAN_MSG_MAX) == MP_E_ARG);
    MP_CHECK(mp_mem_ch_init(&M, &ch, NULL, NULL, put, MP_CHAN_MSG_MAX) == MP_E_ARG);   /* never half a channel */
    MP_CHECK(mp_mem_ch_init(&M, &ch, NULL, take, NULL, MP_CHAN_MSG_MAX) == MP_E_ARG);
    MP_CHECK(mp_mem_ch_init(&M, &ch, NULL, take, put, MP_CH_MSG_MIN - 1) == MP_E_ARG);
    MP_CHECK(mp_mem_ch_init(&M, &ch, NULL, take, put, MP_CH_PIECE_BUF + 1) == MP_E_ARG);
    MP_CHECK(mp_mem_ch_init(&M, &ch, NULL, take, put, MP_CHAN_MSG_MAX) == MP_OK && strcmp(ch.name, "mem") == 0);

    tick();
    MP_CHECK(recv_is(MP_CH_STATE, NULL) && recv_is(MP_CH_CONTROL, NULL));

    /* a state and a control message of one piece each */
    game_say("s1.0/1|{\"player_id\":\"p\",\"t\":1}", &v);
    game_say("c1.0/1|{\"mode\":\"host\",\"seq\":4}", &v);
    MP_CHECK(v.count == 0 && v.drop == 0);
    tick();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"player_id\":\"p\",\"t\":1}") && recv_is(MP_CH_STATE, NULL));
    MP_CHECK(recv_is(MP_CH_CONTROL, "{\"mode\":\"host\",\"seq\":4}") && recv_is(MP_CH_CONTROL, NULL));
    const uint8_t *m;
    MP_CHECK(ch.ops->recv(&ch, 5, &m) == MP_E_ARG && ch.ops->recv(&ch, MP_CH_STATE, NULL) == MP_E_ARG);
    game_say("", &v);
    MP_CHECK(v.count == 0 && acks == 0);   /* one piece needs no ack */

    /* the newest wins when two came before the net part looked */
    game_say("s2.0/1|{\"t\":2}", &v);
    game_say("s3.0/1|{\"t\":3}", &v);
    tick();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":3}") && recv_is(MP_CH_STATE, NULL));

    /* the partner's side goes out as one piece, exactly this text; the end of the session as a piece without bytes */
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)"{\"players\":[]}", 14) == MP_OK);
    game_say("", &v);
    MP_CHECK(v.count == 1 && v.len[0] == 21 && memcmp(v.msg[0], "r1.0/1|{\"players\":[]}", 21) == 0);
    ch.ops->clear(&ch);
    game_say("", &v);
    MP_CHECK(v.count == 1 && v.len[0] == 7 && memcmp(v.msg[0], "r2.0/1|", 7) == 0);
    join_t j = { .buf = back };
    game_read(&v, &j);
    MP_CHECK(j.done && j.gone);

    static uint8_t over[MP_MAX_JSON_BYTES + 1];
    memset(over, 'x', sizeof over);
    MP_CHECK(ch.ops->send(&ch, over, sizeof over) == MP_E_LIMIT && ch.ops->send(&ch, NULL, 3) == MP_E_ARG);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)"a\x1e" "b", 3) == MP_E_FORMAT && ch.ops->send(&ch, (const uint8_t *)"a\0b", 3) == MP_E_FORMAT);
    game_say("", &v);
    MP_CHECK(v.count == 0 && v.drop == 0 && M.bad == 0);
}

/* "Zustand 1 MiB in Stücken über den Speicherkanal kommt bitgleich an": the mod sends, the net part puts it together */
static void test_big_in(void)
{
    view_t v;
    char head[MP_CH_HDR_MAX];
    static uint8_t piece[MP_CHAN_MSG_MAX];
    uint32_t n = (MP_MAX_JSON_BYTES + PIECE - 1) / PIECE, sent_acks = (uint32_t)acks;
    MP_CHECK(n == 33);
    for (uint32_t i = 0; i < n; i++) {
        uint32_t off = i * PIECE, len = i + 1 < n ? PIECE : MP_MAX_JSON_BYTES - off;
        int h = snprintf(head, sizeof head, "s40.%u/%u|", (unsigned)i, (unsigned)n);
        memcpy(piece, head, (size_t)h);
        memcpy(piece + h, big + off, len);
        game_io(piece, (uint32_t)h + len, &v);
        game_read(&v, NULL);
        if (i % MP_CH_WINDOW == MP_CH_WINDOW - 1 || i + 1 == n) {   /* the window: at most that many without an ack */
            MP_CHECK(recv_is(MP_CH_STATE, NULL));   /* nothing is handed out before the last piece */
            tick();
            game_say("", &v);
            game_read(&v, NULL);
            MP_CHECK(acked_seq == 40 && acked_i == i && v.drop == 0);
        }
    }
    MP_CHECK((uint32_t)acks - sent_acks == n);   /* every piece of a long message is acked */
    const uint8_t *m = NULL;
    long got = ch.ops->recv(&ch, MP_CH_STATE, &m);
    MP_CHECK(got == (long)MP_MAX_JSON_BYTES && memcmp(m, big, MP_MAX_JSON_BYTES) == 0);
    MP_CHECK(recv_is(MP_CH_STATE, NULL) && M.bad == 0);
}

/* the other way: the net part cuts the partner's side into pieces, the mod puts them together */
static void test_big_out(void)
{
    view_t v;
    join_t j = { .buf = back };
    MP_CHECK(ch.ops->send(&ch, big, MP_MAX_JSON_BYTES) == MP_OK);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)"{}", 2) == MP_E_AGAIN);   /* one long message at a time */
    uint32_t longest = 0;
    for (int round = 0; round < 200 && !j.done; round++) {
        game_say("", &v);
        MP_CHECK(v.drop == 0 && v.count <= MP_CH_WINDOW);
        for (uint32_t k = 0; k < v.count; k++)
            if (v.len[k] > longest)
                longest = v.len[k];
        game_read(&v, &j);
        tick();
    }
    MP_CHECK(j.done && j.bad == 0 && j.len == MP_MAX_JSON_BYTES && memcmp(back, big, MP_MAX_JSON_BYTES) == 0);
    MP_CHECK(j.pieces == 33 && j.n == 33 && j.cut_in_char == 0 && longest <= MP_CHAN_MSG_MAX && longest > MP_CHAN_MSG_MAX - 64);
    tick();
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)"{}", 2) == MP_OK && M.stalled == 0);   /* all acked: the next one goes */
    game_say("", &v);
    MP_CHECK(v.count == 1 && v.len[0] == 9 && memcmp(v.msg[0] + v.len[0] - 3, "|{}", 3) == 0);
}

static uint32_t bad0;
static int refused(void)   /* since the last call: something was counted and nothing came out */
{
    tick();
    int r = M.bad > bad0 && recv_is(MP_CH_STATE, NULL) && recv_is(MP_CH_CONTROL, NULL);
    bad0 = M.bad;
    return r;
}

static void test_refused(void)
{
    view_t v;
    static uint8_t piece[MP_CHAN_MSG_MAX];
    bad0 = M.bad;
    acks = 0;

    /* wrong piece order: the message is gone, and so is what follows of it */
    game_say("s50.0/3|aa", &v);
    game_say("s50.2/3|cc", &v);
    MP_CHECK(refused());
    game_say("s50.1/3|bb", &v);
    MP_CHECK(refused());

    /* a piece twice */
    game_say("s51.0/3|aa", &v);
    game_say("s51.1/3|bb", &v);
    game_say("s51.1/3|bb", &v);
    MP_CHECK(refused());
    game_say("s51.2/3|cc", &v);
    MP_CHECK(refused());

    /* too long: 33 full pieces are more than MP_MAX_JSON_BYTES; the piece that goes over the limit ends it */
    memset(piece, 'x', sizeof piece);
    for (uint32_t i = 0; i < 33; i++) {
        int h = snprintf((char *)piece, sizeof piece, "s52.%u/33|", (unsigned)i);
        piece[h] = 'x';
        game_io(piece, MP_CHAN_MSG_MAX, &v);
        tick();
        game_say("", &v);
        game_read(&v, NULL);
    }
    MP_CHECK(M.bad == bad0 + 1 && acked_seq == 52 && acked_i == 31 && recv_is(MP_CH_STATE, NULL));   /* piece 32 got no ack */
    bad0 = M.bad;

    /* a piece of another message in between, another count, a piece number past the count, no pieces at all */
    game_say("s53.0/2|aa", &v);
    game_say("s54.1/2|bb", &v);
    MP_CHECK(refused());
    game_say("s55.0/2|aa", &v);
    game_say("s55.1/3|bb", &v);
    MP_CHECK(refused());
    game_say("s56.2/2|aa", &v);
    MP_CHECK(refused());
    game_say("s57.0/0|", &v);
    MP_CHECK(refused());
    /* a message that starts over leaves the unfinished one behind and counts it */
    game_say("s58.0/2|aa", &v);
    game_say("s59.0/1|{\"t\":59}", &v);
    tick();
    MP_CHECK(M.bad == bad0 + 1 && recv_is(MP_CH_STATE, "{\"t\":59}"));
    bad0 = M.bad;

    /* not a piece at all */
    static const char *const junk[] = { "x1.0/1|a", "s", "s1", "s1.", "s1.0", "s1.0/", "s1.0/1", "s.0/1|a", "s1./1|a", "s1.0/|a",
        "s99999999999.0/1|a", "s4294967296.0/1|a", "s1.0/1 a", "s-1.0/1|a", "a1", "a1.", "a1.0x", "{\"t\":1}", "c1.0/2|{}", "c1.1/2|{}" };
    for (unsigned k = 0; k < sizeof junk / sizeof junk[0]; k++) {
        game_say(junk[k], &v);
        tick();
        MP_CHECK(M.bad == bad0 + 1 && recv_is(MP_CH_STATE, NULL) && recv_is(MP_CH_CONTROL, NULL));
        bad0 = M.bad;
    }
    /* a control message over its limit */
    int h = snprintf((char *)piece, sizeof piece, "c60.0/1|");
    piece[h] = 'x';
    game_io(piece, (uint32_t)h + MP_CH_CONTROL_MAX + 1, &v);
    MP_CHECK(refused());
    game_io(piece, (uint32_t)h + MP_CH_CONTROL_MAX, &v);
    tick();
    const uint8_t *m = NULL;
    MP_CHECK(ch.ops->recv(&ch, MP_CH_CONTROL, &m) == (long)MP_CH_CONTROL_MAX && M.bad == bad0);

    /* an ack nobody waits for is not an error; after all of this a whole message still goes through */
    game_say("a7.3", &v);
    game_say("s61.0/2|{\"t\":", &v);
    game_say("s61.1/2|61}", &v);
    tick();
    MP_CHECK(M.bad == bad0 && recv_is(MP_CH_STATE, "{\"t\":61}"));
    game_say("", &v);
    game_read(&v, NULL);
    MP_CHECK(acked_seq == 61 && acked_i == 1 && v.drop == 0);
}

/* acks that stop: the message is given up after MP_CH_STALL_MS and the next one goes out under a new number */
static void test_stall(void)
{
    view_t v;
    join_t j = { .buf = back };
    MP_CHECK(ch.ops->send(&ch, big, 6 * PIECE) == MP_OK);   /* more pieces than the window: it really breaks off */
    tick();
    now += MP_CH_STALL_MS - 2;
    tick();
    MP_CHECK(M.stalled == 0 && ch.ops->send(&ch, (const uint8_t *)"{}", 2) == MP_E_AGAIN);
    tick();
    MP_CHECK(M.stalled == 1);
    uint32_t old = M.out_seq;
    MP_CHECK(ch.ops->send(&ch, big, 2 * PIECE) == MP_OK);
    game_say("", &v);   /* the first pieces of the one given up, then the new one */
    game_read(&v, &j);
    MP_CHECK(j.pieces >= MP_CH_WINDOW + 1);
    for (int round = 0; round < 20 && !(j.done && j.seq != old); round++) {
        tick();
        game_say("", &v);
        game_read(&v, &j);
    }
    /* the mod saw the old one break off (a piece 0 of the new one in its place) and has the new one whole */
    MP_CHECK(j.done && j.seq == old + 1 && j.len == 2 * PIECE && memcmp(back, big, 2 * PIECE) == 0);
    tick();
    MP_CHECK(M.stalled == 1 && ch.ops->send(&ch, (const uint8_t *)"{}", 2) == MP_OK);
    game_say("", &v);

    /* an ack that comes late, for the message given up, does not move the window of a later one */
    char late[32];
    MP_CHECK(ch.ops->send(&ch, big, 6 * PIECE) == MP_OK && M.out_seq != old);
    snprintf(late, sizeof late, "a%u.%u", (unsigned)old, (unsigned)MP_CH_WINDOW - 1);
    game_say(late, &v);
    tick();
    MP_CHECK(M.out_i == MP_CH_WINDOW && M.out_acked == 0 && M.out_flight);
    ch.ops->clear(&ch);
    do
        game_say("", &v);
    while (v.count);
}

/* A control message has no ack: pushed out of the core's ring by MP_CHAN_SLOTS newer messages it is gone and the net part
 * cannot know. The mod sees its drop count go up and sends the control again (rule in chan.h); twice the same is harmless. */
static void test_control_again(void)
{
    static const char ctl[] = "c9.0/1|{\"mode\":\"off\",\"seq\":9}";
    view_t v;
    char s[48];
    tick();   /* the ring empty: the last acks of the echo may still lie in it */
    game_say("", &v);
    uint32_t drop = v.drop, bad = M.bad;
    game_say(ctl, &v);
    for (unsigned k = 0; k < MP_CHAN_SLOTS; k++) {
        snprintf(s, sizeof s, "s%u.0/1|{\"t\":%u}", 300 + k, k);
        game_say(s, &v);
    }
    MP_CHECK(v.drop == drop + 1);
    tick();
    MP_CHECK(recv_is(MP_CH_CONTROL, NULL) && M.bad == bad && recv_is(MP_CH_STATE, "{\"t\":7}"));
    for (int twice = 0; twice < 2; twice++) {
        game_say(ctl, &v);
        tick();
        MP_CHECK(recv_is(MP_CH_CONTROL, ctl + 7) && recv_is(MP_CH_CONTROL, NULL));
    }
}

/* ---------- the echo over the channel, game and net part on their own threads ---------- */
enum { ECHOES = 60, ECHO_BIG = 100 * 1000 };
static atomic_int game_done, game_failed;
static uint8_t echo_back[ECHO_BIG + 64];

static void game_thread(void *arg)
{
    (void)arg;
    view_t v;
    static uint8_t piece[MP_CHAN_MSG_MAX];
    static char text[64];
    for (int k = 0; k < ECHOES && !atomic_load(&game_failed); k++) {
        /* every tenth state is a long one */
        const uint8_t *msg = (const uint8_t *)text;
        uint32_t len = (uint32_t)snprintf(text, sizeof text, "{\"player_id\":\"p\",\"t\":%d}", k);
        if (k % 10 == 9) { msg = big + k; len = ECHO_BIG; }
        uint32_t n = (len + PIECE - 1) / PIECE, seq = 100 + (uint32_t)k;
        join_t j = { .buf = echo_back };
        for (uint32_t i = 0; i < n; i++) {
            uint32_t off = i * PIECE, l = i + 1 < n ? PIECE : len - off;
            int h = snprintf((char *)piece, sizeof piece, "s%u.%u/%u|", (unsigned)seq, (unsigned)i, (unsigned)n);
            memcpy(piece + h, msg + off, l);
            game_io(piece, (uint32_t)h + l, &v);
            game_read(&v, &j);
            for (int w = 0; n > 1 && !(acked_seq == seq && acked_i == i); w++) {   /* one piece at a time: wait for its ack */
                if (w > 20000) { atomic_store(&game_failed, 1); break; }
                t_usleep(100);
                game_say("", &v);
                game_read(&v, &j);
            }
        }
        for (int w = 0; !j.done; w++) {   /* the echo */
            if (w > 20000) { atomic_store(&game_failed, 2); break; }
            t_usleep(100);
            game_say("", &v);
            game_read(&v, &j);
        }
        if (j.bad || j.len != len || memcmp(echo_back, msg, len) != 0 || v.drop != 0)
            atomic_store(&game_failed, 3);
    }
    atomic_store(&game_done, 1);
}

static void test_echo(void)
{
    static uint8_t held[ECHO_BIG];
    int echoed = 0, again = 0;
    long held_len = 0;
    MP_CHECK(plat_thread_start(game_thread, NULL) == MP_OK);
    uint64_t end = plat_mono_ms() + 60000;
    while (!atomic_load(&game_done) && plat_mono_ms() < end) {
        ch.ops->tick(&ch, plat_mono_ms());
        const uint8_t *m = NULL;
        long n = ch.ops->recv(&ch, MP_CH_STATE, &m);
        if (n > 0 && n <= (long)sizeof held) { memcpy(held, m, (size_t)n); held_len = n; }
        if (held_len) {
            int r = ch.ops->send(&ch, held, (uint32_t)held_len);
            if (r == MP_OK) { held_len = 0; echoed++; }
            else if (r == MP_E_AGAIN) again++;   /* the last long echo is still on its way: offered again next round */
            else break;
        }
        t_usleep(100);
    }
    MP_CHECK(atomic_load(&game_done) && atomic_load(&game_failed) == 0 && echoed == ECHOES);
    MP_CHECK(M.stalled == 1);   /* still only the one of test_stall */
    printf("echo over the channel: %d states there and back, %d of them long (%d bytes), %d offers held back\n", echoed, ECHOES / 10, ECHO_BIG, again);
}

/* ---------- one interface: the same lines drive the file channel and the memory channel ---------- */
static int session_round(mp_ch *c, const char *state, const char *remote)
{
    const uint8_t *m = NULL;
    c->ops->tick(c, now += MP_FILES_POLL_MS);
    long n = c->ops->recv(c, MP_CH_STATE, &m);
    return n == (long)strlen(state) && memcmp(m, state, (size_t)n) == 0 && c->ops->recv(c, MP_CH_STATE, &m) == 0 &&
           c->ops->send(c, (const uint8_t *)remote, (uint32_t)strlen(remote)) == MP_OK;
}

static void test_one_interface(void)
{
    static const char state[] = "{\"player_id\":\"p\",\"t\":77}", remote[] = "{\"players\":[{\"player_id\":\"q\"}]}";
    static mp_files F;
    static mp_file_ch FC;
    mp_ch fch;
    view_t v;
    join_t j = { .buf = back };
    char root[256], path[PLAT_PATH_MAX], text[64];

    game_say("s70.0/1|{\"player_id\":\"p\",\"t\":77}", &v);                    /* the mod, memory channel */
    MP_CHECK(session_round(&ch, state, remote));
    game_say("", &v);
    game_read(&v, &j);
    MP_CHECK(j.done && j.len == sizeof remote - 1 && memcmp(back, remote, j.len) == 0);
    ch.ops->clear(&ch);
    game_say("", &v);
    game_read(&v, &j);
    MP_CHECK(j.done && j.gone);

    MP_CHECK(t_tmpdir(root, sizeof root) == 0 && mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&FC, &fch, &F) == MP_OK);
    MP_CHECK(mp_files_path(&F, "out.json", "", path) == MP_OK && plat_file_write_atomic(path, state, sizeof state - 1, 0) == MP_OK);   /* the mod, files */
    MP_CHECK(session_round(&fch, state, remote));
    MP_CHECK(mp_files_path(&F, "remote.json", "", path) == MP_OK);
    MP_CHECK(plat_file_read(path, text, sizeof text) == (long)sizeof remote - 1 && memcmp(text, remote, sizeof remote - 1) == 0);
    fch.ops->clear(&fch);
    MP_CHECK(!t_exists(path) && plat_fs_remove_tree(root) == MP_OK);
}

int main(void)
{
    mp_chan_init(env_slot, NULL);
    fill_big();
    test_small();
    test_big_in();
    test_big_out();
    test_refused();
    test_stall();
    test_one_interface();
    test_echo();
    test_control_again();   /* last: it makes the core drop a message, the others want a drop count of 0 */
    return mp_test_done("test_chan");
}
