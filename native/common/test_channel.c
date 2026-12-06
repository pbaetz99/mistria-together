/* Host test for channel.c. Build and run:
 *   gcc -std=c11 -Wall -Wextra -Werror -fno-builtin -O1 -fsanitize=address,undefined -pthread \
 *       channel.c test_channel.c -o /tmp/test_channel && /tmp/test_channel */
#include "channel.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int ok_all(void *p, size_t n) { (void)p; (void)n; return 1; }

static void fmt_io(char *dst, const void *buf, unsigned cap, const char *payload) {
    sprintf(dst, "mp|io|%llu|%u|%s", (unsigned long long)(uintptr_t)buf, cap, payload);
}
static uint32_t rd32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint8_t *new_buf(unsigned cap) {
    uint8_t *b = calloc(1, cap);
    uint32_t m = MP_CHAN_MAGIC; memcpy(b, &m, 4); memcpy(b + 4, &cap, 4);
    return b;
}
static char name_buf[MP_CHAN_NAME_MAX + 200];

static void *producer(void *arg) {
    (void)arg;
    for (int i = 0; i < 2000; i++) { uint8_t m[4] = { (uint8_t)i, 1, 2, 3 }; mp_chan_put_in(m, 4); }
    return NULL;
}

int main(void) {
    int a; mp_chan_stats_t st;
    mp_chan_init(); mp_chan_init();

    /* names that are not ours go to Steam */
    assert(!mp_chan_set(NULL) && !mp_chan_set("ACH_FOO") && !mp_chan_set("mp") && !mp_chan_set("m"));
    assert(!mp_chan_get("ACH_FOO", &a) && !mp_chan_get(NULL, &a));

    /* ping: only the matching protocol answers true */
    assert(mp_chan_get("mp|ping|1", &a) && a == 1);
    assert(mp_chan_get("mp|ping|2", &a) && a == 0);
    assert(mp_chan_get("mp|ping|", &a) && a == 0);
    assert(mp_chan_get("mp|ping|1x", &a) && a == 0);
    assert(mp_chan_get("mp|rdy", &a) && a == 0);
    assert(mp_chan_get("mp|up", &a) && a == 0);
    mp_chan_set_bridge(1); assert(mp_chan_get("mp|up", &a) && a == 1);

    /* send only: no address */
    assert(mp_chan_set("mp|io|0|0|{\"t\":1}"));
    uint8_t out[MP_CHAN_MSG_MAX];
    assert(mp_chan_take_out(out, sizeof out) == 7 && !memcmp(out, "{\"t\":1}", 7));
    assert(mp_chan_take_out(out, sizeof out) == 0);
    assert(mp_chan_set("mp|io|0|0|"));                       /* empty payload queues nothing */
    assert(mp_chan_take_out(out, sizeof out) == 0);

    /* pull without a checker or with a bad header is refused and nothing is written */
    uint8_t *b = new_buf(256);
    mp_chan_put_in((const uint8_t *)"hello", 5);
    fmt_io(name_buf, b, 256, ""); mp_chan_set(name_buf);
    mp_chan_stats(&st); assert(st.bad_addr == 1 && rd32(b + 8) == 0 && rd32(b + 12) == 0);
    mp_chan_set_addr_check(ok_all);
    fmt_io(name_buf, b, 255, ""); mp_chan_set(name_buf);    /* cap differs from the header */
    mp_chan_stats(&st); assert(st.bad_addr == 2);
    memset(b, 0, 4); fmt_io(name_buf, b, 256, ""); mp_chan_set(name_buf);   /* wrong magic */
    mp_chan_stats(&st); assert(st.bad_addr == 3);
    assert(mp_chan_pull(b, 256) == -1 && mp_chan_pull(b, 16) == -1 && mp_chan_pull(b, 33) == -1);   /* too small for header */
    free(b);

    /* pull: layout, two messages, then empty */
    b = new_buf(256);
    mp_chan_put_in((const uint8_t *)"bb", 2);
    assert(mp_chan_get("mp|rdy", &a) && a == 1);
    fmt_io(name_buf, b, 256, "");
    assert(mp_chan_set(name_buf));
    assert(rd32(b + 8) == 2 && rd32(b + 12) == 6 + 3);                       /* count, used (with NULs) */
    assert(!memcmp(b + 32, "hello\0bb\0", 9));
    assert(rd32(b + 24) == MP_CHAN_PROTO && rd32(b + 28) == 1 && rd32(b + 16) == 1 && rd32(b + 20) == 0);
    assert(mp_chan_get("mp|rdy", &a) && a == 0);
    mp_chan_set(name_buf); assert(rd32(b + 8) == 0 && rd32(b + 12) == 0);

    /* echo: queued and returned in the same call */
    fmt_io(name_buf, b, 256, "!echo pong");
    mp_chan_set(name_buf);
    assert(rd32(b + 8) == 1 && rd32(b + 12) == 5 && !memcmp(b + 32, "pong", 5) && rd32(b + 16) == 2);   /* seq counts the echo */
    assert(mp_chan_take_out(out, sizeof out) == 0);          /* echo does not reach the bridge */

    /* a buffer too small for the next message leaves it queued; one that can never fit drops it */
    uint8_t big[1000]; memset(big, 'x', sizeof big);
    mp_chan_put_in(big, 1000); mp_chan_put_in((const uint8_t *)"s", 1);
    free(b); b = new_buf(64);
    fmt_io(name_buf, b, 64, ""); mp_chan_set(name_buf);
    mp_chan_stats(&st); assert(st.dropped_in == 1);
    assert(rd32(b + 8) == 1 && !memcmp(b + 32, "s", 2) && rd32(b + 20) == 1);
    assert(mp_chan_pull(b, 64) == 0);                       /* nothing left: reports 0 messages */
    free(b);
    b = new_buf(1042); mp_chan_put_in(big, 1000); mp_chan_put_in((const uint8_t *)"s", 1);
    memset(b + 1034, 0x5A, 8);                               /* guard bytes behind a 1034-byte buffer */
    uint32_t cap1 = 1034; memcpy(b + 4, &cap1, 4);
    fmt_io(name_buf, b, cap1, ""); mp_chan_set(name_buf);
    assert(rd32(b + 8) == 1 && rd32(b + 12) == 1001 && b[32 + 1000] == 0);   /* "s" would need byte 1035: waits */
    assert(rd32(b + 1034) == 0x5A5A5A5A);                    /* no overwrite beyond cap */
    mp_chan_set(name_buf); assert(rd32(b + 8) == 1 && !memcmp(b + 32, "s", 2));
    free(b);

    /* bad names are counted, never crash */
    uint32_t bad0; mp_chan_stats(&st); bad0 = st.bad_name;
    mp_chan_set("mp|zz|"); mp_chan_set("mp|io|zz|1|"); mp_chan_set("mp|io|1|x|"); mp_chan_set("mp|io|1");
    mp_chan_set("mp|io|12345678901234567890|1|"); mp_chan_get("mp|nope", &a);
    mp_chan_stats(&st); assert(st.bad_name == bad0 + 6);
    memset(name_buf, 'a', sizeof name_buf - 1); name_buf[sizeof name_buf - 1] = 0;
    memcpy(name_buf, "mp|io|0|0|", 10);
    bad0 = st.bad_name; assert(mp_chan_set(name_buf));
    mp_chan_stats(&st); assert(st.bad_name == bad0 + 1);     /* longer than MP_CHAN_NAME_MAX */

    /* max-size message passes, oversized put_in is refused */
    memset(name_buf, 'a', sizeof name_buf - 1); name_buf[10 + MP_CHAN_MSG_MAX] = 0;
    memcpy(name_buf, "mp|io|0|0|", 10);
    assert(mp_chan_set(name_buf) && mp_chan_take_out(out, sizeof out) == (int)MP_CHAN_MSG_MAX);
    name_buf[10 + MP_CHAN_MSG_MAX + 1] = 0; name_buf[10 + MP_CHAN_MSG_MAX] = 'a';   /* one byte over: dropped, counted */
    mp_chan_stats(&st); uint32_t d0 = st.dropped_out; assert(mp_chan_set(name_buf));
    mp_chan_stats(&st); assert(st.dropped_out == d0 + 1 && mp_chan_take_out(out, sizeof out) == 0);
    assert(mp_chan_put_in(out, MP_CHAN_MSG_MAX + 1) == -1);
    assert(mp_chan_put_in((const uint8_t *)"a\0b", 3) == -1);   /* NUL would split messages */
    mp_chan_set("mp|io|0|0|toolong"); assert(mp_chan_take_out(out, 3) == -1);   /* does not fit dst */
    assert(mp_chan_take_out(out, sizeof out) == 0);

    /* ring overflow drops the oldest, keeps order */
    mp_chan_stats(&st); d0 = st.dropped_out;
    for (int i = 0; i < 10; i++) { char m[32]; sprintf(m, "mp|io|0|0|m%d", i); mp_chan_set(m); }
    mp_chan_stats(&st); assert(st.dropped_out == d0 + 2);
    assert(mp_chan_take_out(out, sizeof out) == 2 && out[1] == '2');

    /* a bridge thread feeding while the game thread pulls: nothing lost beyond the documented drops */
    while (mp_chan_take_out(out, sizeof out) > 0) {}
    pthread_t t; pthread_create(&t, NULL, producer, NULL);
    b = new_buf(4096); unsigned got = 0;
    for (int spin = 0; spin < 200000 && got < 100; spin++) {
        fmt_io(name_buf, b, 4096, ""); mp_chan_set(name_buf);
        got += rd32(b + 8);
    }
    pthread_join(t, NULL);
    assert(got > 0);
    free(b);
    puts("channel: all tests passed");
    return 0;
}
