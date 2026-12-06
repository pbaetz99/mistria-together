/* Host test for channel.c (run by native/shim-spike `make test`, with ASan/UBSan, TSan and the Windows size limit). By hand:
 *   gcc -std=c11 -Wall -Wextra -Werror -fno-builtin -O1 -fsanitize=address,undefined -pthread \
 *       channel.c test_channel.c -o /tmp/test_channel && /tmp/test_channel */
#include "channel.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char slot[MP_CHAN_SLOT_MAX + 1];
static unsigned published, published_len;
static void publish(const char *s, uint32_t n) { assert(s == slot && strlen(s) == n); published++; published_len = n; }

/* Parse the slot into header fields and messages (what GML does with string_char_at/string_pos). */
typedef struct { unsigned proto, seq, drop, count, n; const char *msg[64]; unsigned len[64]; } view_t;
static view_t parse(void) {
    view_t v = {0};
    assert(slot[0] == MP_CHAN_SEP);
    assert(sscanf(slot + 1, "%u|%u|%u|%u", &v.proto, &v.seq, &v.drop, &v.count) == 4);
    const char *p = strchr(slot + 1, MP_CHAN_SEP);
    while (p && v.n < 64) {
        const char *e = strchr(p + 1, MP_CHAN_SEP);
        v.msg[v.n] = p + 1; v.len[v.n] = (unsigned)(e ? (size_t)(e - p - 1) : strlen(p + 1)); v.n++;
        p = e;
    }
    assert(v.n == v.count && v.proto == MP_CHAN_PROTO);
    return v;
}
static int io(const char *payload) {
    static char name[MP_CHAN_NAME_MAX + 64];
    snprintf(name, sizeof name, "mp|io|%s", payload);
    return mp_chan_set(name);
}
static char *rep(char c, size_t n) { char *s = malloc(n + 1); memset(s, c, n); s[n] = 0; return s; }

enum { N_THREAD = 20000 };
static void *producer(void *arg) {
    (void)arg;
    char m[16];
    for (int i = 0; i < N_THREAD; i++) {
        int n = snprintf(m, sizeof m, "%d", i);
        while (mp_chan_put_in((const uint8_t *)m, (uint32_t)n) != 0) {}
    }
    return NULL;
}

int main(void) {
    mp_chan_stats_t st; view_t v;
    uint8_t *out = malloc(MP_CHAN_MSG_MAX + 1);

    assert(mp_chan_set("mp|io|x") == 1 && mp_chan_put_in((const uint8_t *)"a", 1) == -1);   /* before init: ours, inert */
    mp_chan_init(slot, publish); mp_chan_init(slot, publish);
    assert(slot[0] == 0);

    /* names that are not ours go to Steam, bad ones are counted and leave the slot alone */
    assert(!mp_chan_set(NULL) && !mp_chan_set("ACH_FOO") && !mp_chan_set("mp") && !mp_chan_set("m"));
    assert(mp_chan_set("mp|zz") && mp_chan_set("mp|") && mp_chan_set("mp|io"));
    mp_chan_stats(&st); assert(st.bad_name == 3 && slot[0] == 0 && published == 0);

    /* empty payload: only the header */
    assert(io("")); v = parse();
    assert(v.seq == 0 && v.drop == 0 && v.count == 0 && published == 1 && !strcmp(slot, "\x1e" "2|0|0|0"));

    /* echo comes back in the same call and never reaches the bridge */
    assert(io("!echo pong")); v = parse();
    assert(v.seq == 1 && v.count == 1 && v.len[0] == 4 && !memcmp(v.msg[0], "pong", 4));
    assert(mp_chan_take_out(out, 100) == 0);

    /* several messages per frame: echo split at SEP, and bridge messages queued between two calls */
    assert(io("!echo a\x1e" "bb\x1e" "ccc")); v = parse();
    assert(v.seq == 2 && v.count == 3 && v.len[0] == 1 && v.len[1] == 2 && !memcmp(v.msg[2], "ccc", 3));
    assert(mp_chan_put_in((const uint8_t *)"{\"x\":1}", 7) == 0 && mp_chan_put_in((const uint8_t *)"{}", 2) == 0);
    assert(io("")); v = parse();
    assert(v.count == 2 && v.len[0] == 7 && !memcmp(v.msg[1], "{}", 2) && v.seq == 2);
    assert(io("")); v = parse(); assert(v.count == 0);                    /* drained */

    /* game -> bridge */
    assert(io("{\"t\":1}")); v = parse(); assert(v.seq == 3 && v.count == 0);
    assert(mp_chan_take_out(out, 100) == 7 && !memcmp(out, "{\"t\":1}", 7) && mp_chan_take_out(out, 100) == 0);
    assert(io("toolong") && mp_chan_take_out(out, 3) == -1 && mp_chan_take_out(out, 100) == 0);   /* does not fit dst */

    /* bridge input with NUL or SEP is refused and counted */
    mp_chan_stats(&st); uint32_t d0 = st.dropped_in;
    assert(mp_chan_put_in((const uint8_t *)"a\0b", 3) == -1 && mp_chan_put_in((const uint8_t *)"a\x1e" "b", 3) == -1);
    mp_chan_stats(&st); assert(st.dropped_in == d0 + 2);
    assert(io("")); v = parse(); assert(v.drop == 2 && v.count == 0);

    /* size limit, both directions: exactly MSG_MAX passes, one byte more is dropped whole and counted */
    char *big = rep('k', MP_CHAN_MSG_MAX + 1), *pay = malloc(MP_CHAN_MSG_MAX + 16);
    memcpy(pay, "!echo ", 6); memset(pay + 6, 'e', MP_CHAN_MSG_MAX - 6); pay[MP_CHAN_MSG_MAX] = 0;
    assert(io(pay)); v = parse(); assert(v.count == 1 && v.len[0] == MP_CHAN_MSG_MAX - 6);
    big[MP_CHAN_MSG_MAX] = 0;
    assert(io(big) && mp_chan_take_out(out, MP_CHAN_MSG_MAX) == (int)MP_CHAN_MSG_MAX);
    big[MP_CHAN_MSG_MAX] = 'k';
    assert(io(big)); v = parse(); assert(v.drop == 3 && mp_chan_take_out(out, MP_CHAN_MSG_MAX) == 0);
    assert(mp_chan_put_in((const uint8_t *)big, MP_CHAN_MSG_MAX + 1) == -1);
    assert(mp_chan_put_in((const uint8_t *)big, MP_CHAN_MSG_MAX) == 0);
    assert(io("")); v = parse(); assert(v.drop == 4 && v.count == 1 && v.len[0] == MP_CHAN_MSG_MAX);
    assert(published_len <= MP_CHAN_SLOT_MAX);

    /* two big bridge messages: the second waits for the next call, the slot never exceeds SLOT_MAX */
    assert(mp_chan_put_in((const uint8_t *)big, MP_CHAN_MSG_MAX) == 0 && mp_chan_put_in((const uint8_t *)big, MP_CHAN_MSG_MAX) == 0);
    assert(io("")); v = parse(); assert(v.count == 1 && published_len <= MP_CHAN_SLOT_MAX);
    assert(io("")); v = parse(); assert(v.count == 1);
    assert(io("")); v = parse(); assert(v.count == 0);

    /* name longer than NAME_MAX: dropped, counted, never crashes */
    char *huge = rep('a', MP_CHAN_NAME_MAX + 10); memcpy(huge, "mp|io|", 6);
    mp_chan_stats(&st); d0 = st.dropped_out;
    assert(mp_chan_set(huge)); mp_chan_stats(&st); assert(st.dropped_out == d0 + 1);

    /* ring overflow drops the oldest, keeps order */
    mp_chan_stats(&st); d0 = st.dropped_out;
    for (int i = 0; i < 10; i++) { char m[16]; snprintf(m, sizeof m, "m%d", i); io(m); }
    mp_chan_stats(&st); assert(st.dropped_out == d0 + 2);
    assert(mp_chan_take_out(out, 100) == 2 && out[1] == '2');
    while (mp_chan_take_out(out, 100) > 0) {}

    /* bridge thread writes while the game thread drains and reads: every message arrives once and in order, or is
     * counted as dropped (ring of MP_CHAN_SLOTS); the producer retries only refusals, so drops come from overflow */
    mp_chan_stats(&st); d0 = st.dropped_in;
    pthread_t t; pthread_create(&t, NULL, producer, NULL);
    int last = -1, got = 0, order_ok = 1, done = 0;
    while (!done) {
        mp_chan_stats(&st);
        int finished = got + (int)(st.dropped_in - d0) >= N_THREAD;
        io(""); v = parse();
        for (unsigned i = 0; i < v.count; i++) {
            int k = atoi(v.msg[i]);
            order_ok &= k > last; last = k; got++;
        }
        done = finished && v.count == 0;
    }
    pthread_join(t, NULL);
    mp_chan_stats(&st);
    assert(order_ok && got > 0 && got + (int)(st.dropped_in - d0) == N_THREAD);
    printf("channel (MSG_MAX %u): all tests passed, thread: %d of %d received, %u dropped by ring overflow\n",
           MP_CHAN_MSG_MAX, got, N_THREAD, st.dropped_in - d0);
    free(big); free(pay); free(huge); free(out);
    return 0;
}
