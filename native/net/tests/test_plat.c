/* AP2/AP3: plat_linux.c and plat_win.c, the same test for both (OS calls via t_os.h). Threads, lock and condition with time limits (TSan via make tsan), clocks, random, atomic files with a
 * concurrent reader, UDP on loopback (IPv4, IPv6 when the host has it), log ring and log file roll. */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat.h"
#include "mp_test.h"
#include "t_os.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

static char dir[256];
static void path_of(char *out, size_t cap, const char *name) { snprintf(out, cap, "%s/%s", dir, name); }

/* ---------- threads, lock, condition ---------- */

typedef struct {
    plat_mutex mu;
    plat_cond cv;
    int counter, done, hold_ms;
    atomic_int go;
} shared_t;

static void worker(void *arg)
{
    shared_t *s = arg;
    for (int i = 0; i < 1000; i++) {
        plat_mutex_lock(&s->mu);
        s->counter++;
        plat_mutex_unlock(&s->mu);
    }
    plat_mutex_lock(&s->mu);
    s->done++;
    plat_cond_broadcast(&s->cv);
    plat_mutex_unlock(&s->mu);
}

static int wait_done(shared_t *s, int want, uint32_t limit_ms)
{
    uint64_t end = plat_mono_ms() + limit_ms;
    plat_mutex_lock(&s->mu);
    while (s->done < want && plat_mono_ms() < end)
        plat_cond_wait_timeout(&s->cv, &s->mu, 50);
    int ok = s->done >= want;
    plat_mutex_unlock(&s->mu);
    return ok;
}

static void holder(void *arg)   /* takes the lock, reports, holds it hold_ms (or forever: dies with it held) */
{
    shared_t *s = arg;
    plat_mutex_lock(&s->mu);
    atomic_store(&s->go, 1);
    if (s->hold_ms > 0) {
        t_usleep((unsigned)s->hold_ms * 1000u);
        plat_mutex_unlock(&s->mu);
    }
}

static void test_threads(void)
{
    shared_t s = { 0 };
    MP_CHECK(plat_mutex_init(&s.mu) == MP_OK && plat_cond_init(&s.cv) == MP_OK);
    for (int i = 0; i < 4; i++)
        MP_CHECK(plat_thread_start(worker, &s) == MP_OK);
    MP_CHECK(wait_done(&s, 4, 5000));
    plat_mutex_lock(&s.mu);
    MP_CHECK(s.counter == 4000);
    plat_mutex_unlock(&s.mu);
    MP_CHECK(plat_thread_start(NULL, NULL) == MP_E_ARG);

    /* condition: timeout without a signal */
    plat_mutex_lock(&s.mu);
    uint64_t t0 = plat_mono_ms();
    MP_CHECK(plat_cond_wait_timeout(&s.cv, &s.mu, 30) == MP_E_TIMEOUT);
    uint64_t dt = plat_mono_ms() - t0;
    MP_CHECK(dt >= 29 && dt < 1000);
    plat_mutex_unlock(&s.mu);
    plat_cond_destroy(&s.cv);
    plat_mutex_destroy(&s.mu);
}

static void test_lock_timeout(void)
{
    /* holder releases after 150 ms: a 20 ms try times out, a 2 s try gets it */
    shared_t *s = calloc(1, sizeof *s);
    MP_CHECK(plat_mutex_init(&s->mu) == MP_OK);
    MP_CHECK(plat_mutex_lock_timeout(&s->mu, 0) == MP_OK);   /* free: immediate */
    plat_mutex_unlock(&s->mu);
    s->hold_ms = 150;
    MP_CHECK(plat_thread_start(holder, s) == MP_OK);
    for (int i = 0; i < 5000 && !atomic_load(&s->go); i++)
        t_usleep(100);
    uint64_t t0 = plat_mono_ms();
    MP_CHECK(plat_mutex_lock_timeout(&s->mu, 20) == MP_E_TIMEOUT);
    uint64_t dt = plat_mono_ms() - t0;
    MP_CHECK(dt >= 20 && dt < 1000);
    MP_CHECK(plat_mutex_lock_timeout(&s->mu, 2000) == MP_OK);
    plat_mutex_unlock(&s->mu);
    plat_mutex_destroy(&s->mu);
    free(s);

    /* holder dies with the lock (net thread killed while holding steam_mu, plan 1.3): the timeout still ends the wait */
    static shared_t dead;   /* never destroyed: a mutex held by a dead thread must not be */
    shared_t *d = &dead;
    MP_CHECK(plat_mutex_init(&d->mu) == MP_OK);
    d->hold_ms = 0;
    MP_CHECK(plat_thread_start(holder, d) == MP_OK);
    for (int i = 0; i < 5000 && !atomic_load(&d->go); i++)
        t_usleep(100);
    t_usleep(20000);   /* let the holder thread end */
    t0 = plat_mono_ms();
    MP_CHECK(plat_mutex_lock_timeout(&d->mu, 200) == MP_E_TIMEOUT);
    dt = plat_mono_ms() - t0;
    MP_CHECK(dt >= 200 && dt < 1000);
}

/* ---------- clocks, random ---------- */

static void test_clock_random(void)
{
    uint64_t a = plat_mono_us(), m = plat_mono_ms();
    t_usleep(2000);
    MP_CHECK(plat_mono_us() >= a + 2000 && plat_mono_ms() >= m + 2);
    MP_CHECK(plat_wall_ms() > 1700000000000ull);   /* after 2023 */
    plat_local lt;
    MP_CHECK(plat_local_time(1796587207000ull, &lt) == MP_OK);   /* 2026-12-06 20:00:07 UTC, in any zone */
    MP_CHECK(lt.off_min >= -14 * 60 && lt.off_min <= 14 * 60 && lt.second == 7 && lt.year == 2026 && lt.month == 12 && (lt.day == 6 || lt.day == 7));
    MP_CHECK(((int)lt.hour * 60 + lt.minute - lt.off_min + 2880) % 1440 == 20 * 60);

    unsigned char x[32] = { 0 }, y[32] = { 0 }, zero[32] = { 0 };
    MP_CHECK(plat_random(x, sizeof x) == MP_OK && plat_random(y, sizeof y) == MP_OK);
    MP_CHECK(memcmp(x, y, sizeof x) != 0 && memcmp(x, zero, sizeof x) != 0);
    unsigned char big[PLAT_RANDOM_MAX + 1];
    MP_CHECK(plat_random(big, PLAT_RANDOM_MAX) == MP_OK);
    MP_CHECK(plat_random(big, sizeof big) == MP_E_LIMIT);
    MP_CHECK(plat_random(NULL, 0) == MP_OK && plat_random(NULL, 4) == MP_E_ARG);
}

/* ---------- files ---------- */

#define BIG_A 70000
typedef struct { char path[512]; atomic_int stop, reads, torn, done; } reader_t;

static void reader(void *arg)
{
    reader_t *r = arg;
    static char buf[BIG_A + 16];   /* one reader thread only */
    while (!atomic_load(&r->stop)) {
        long n = plat_file_read(r->path, buf, sizeof buf);
        if (n == MP_E_AGAIN)
            continue;
        atomic_fetch_add(&r->reads, 1);
        /* the writer alternates 'a' * BIG_A and 'b' * 10: anything else is a torn read */
        int ok = (n == BIG_A && buf[0] == 'a' && buf[BIG_A - 1] == 'a') || (n == 10 && memcmp(buf, "bbbbbbbbbb", 10) == 0);
        if (!ok)
            atomic_fetch_add(&r->torn, 1);
    }
    atomic_store(&r->done, 1);
}

static void test_files(void)
{
    char p[512], q[512], buf[64];
    plat_stamp s1, s2;
    path_of(p, sizeof p, "out.json");
    MP_CHECK(plat_file_read(p, buf, sizeof buf) == MP_E_AGAIN);
    MP_CHECK(plat_file_stamp(p, &s1) == MP_E_AGAIN);
    MP_CHECK(plat_file_write_atomic(p, "{\"a\":1}", 7, 0) == MP_OK);
    MP_CHECK(plat_file_read(p, buf, sizeof buf) == 7 && memcmp(buf, "{\"a\":1}", 7) == 0);
    MP_CHECK(plat_file_read(p, buf, 7) == 7);
    MP_CHECK(plat_file_read(p, buf, 6) == MP_E_LIMIT);
    MP_CHECK(plat_file_read(p, NULL, 0) == MP_E_LIMIT);
    MP_CHECK(plat_file_stamp(p, &s1) == MP_OK && s1.size == 7);
    path_of(q, sizeof q, "out.json.tmp");
    MP_CHECK(!t_exists(q));   /* tmp is gone after the rename */
    MP_CHECK(plat_file_write_atomic(p, "{\"a\":2}", 7, 1) == MP_OK);   /* durable path: fsync file and folder */
    MP_CHECK(plat_file_stamp(p, &s2) == MP_OK && s2.size == 7);
    MP_CHECK(s1.id != s2.id || s1.mtime_ns != s2.mtime_ns);   /* rename gives a new inode: same size still differs */
    MP_CHECK(plat_file_write_atomic(p, "", 0, 0) == MP_OK && plat_file_read(p, buf, sizeof buf) == 0);
    MP_CHECK(plat_file_remove(p) == MP_OK && plat_file_remove(p) == MP_OK && plat_file_read(p, buf, 4) == MP_E_AGAIN);
    path_of(q, sizeof q, "no/such/dir/x.json");
    MP_CHECK(plat_file_write_atomic(q, "x", 1, 0) == MP_E_IO);
    MP_CHECK(plat_file_read(dir, buf, sizeof buf) == MP_E_IO);   /* a folder is not a file */
    char longp[PLAT_PATH_MAX + 8];
    memset(longp, 'x', sizeof longp - 1);
    longp[sizeof longp - 1] = 0;
    MP_CHECK(plat_file_write_atomic(longp, "x", 1, 0) == MP_E_LIMIT);
    MP_CHECK(plat_file_write_atomic(NULL, "x", 1, 0) == MP_E_ARG);

    /* leftovers: *.tmp and *.part go, other files and folders stay */
    const char *names[] = { "remote.json", "remote.json.tmp", "snap.part", "a.tmpx" };   /* remote.json first: its write uses .tmp */
    for (int i = 0; i < 4; i++) {
        path_of(q, sizeof q, names[i]);
        MP_CHECK(plat_file_write_atomic(q, "x", 1, 0) == MP_OK);
    }
    path_of(q, sizeof q, "keep.tmp");
    MP_CHECK(t_mkdir(q) == 0);
    MP_CHECK(plat_dir_remove_tmp(dir) == 2);
    path_of(q, sizeof q, "remote.json");
    MP_CHECK(t_exists(q) && plat_file_remove(q) == MP_OK);
    path_of(q, sizeof q, "a.tmpx");
    MP_CHECK(t_exists(q) && plat_file_remove(q) == MP_OK);
    path_of(q, sizeof q, "keep.tmp");
    MP_CHECK(t_rmdir(q) == 0);
    MP_CHECK(plat_dir_remove_tmp("/no/such/dir") == MP_E_IO);
    MP_CHECK(plat_dir_remove_tmp("") == MP_E_IO);   /* never a folder at the root of the drive */

    /* atomic: a reader on another thread never sees a mix of two versions */
    reader_t *r = calloc(1, sizeof *r);
    path_of(r->path, sizeof r->path, "remote.json");
    static char a[BIG_A];
    memset(a, 'a', sizeof a);
    MP_CHECK(plat_thread_start(reader, r) == MP_OK);
    int fails = 0;
    for (int i = 0; i < 400 || atomic_load(&r->reads) < 50; i++)
        fails += (i & 1 ? plat_file_write_atomic(r->path, "bbbbbbbbbb", 10, 0) : plat_file_write_atomic(r->path, a, BIG_A, 0)) != MP_OK;
    atomic_store(&r->stop, 1);
    for (int i = 0; i < 5000 && !atomic_load(&r->done); i++)
        t_usleep(1000);
    MP_CHECK(fails == 0 && atomic_load(&r->done) && atomic_load(&r->torn) == 0 && atomic_load(&r->reads) >= 50);
    plat_file_remove(r->path);
    free(r);
}

/* ---------- UDP ---------- */

static void test_udp_family(const char *ip, int family)
{
    plat_addr any, la, lb, from;
    plat_sock a, b;
    char buf[2048];
    MP_CHECK(plat_addr_parse(ip, 0, &any) == MP_OK && any.family == family);
    if (plat_udp_open(&a, &any) != MP_OK) {
        printf("test_plat: no %s on this host, IPv%d skipped\n", ip, family);
        MP_CHECK(a.h < 0);
        return;
    }
    MP_CHECK(plat_udp_open(&b, &any) == MP_OK);
    MP_CHECK(plat_udp_local(&a, &la) == MP_OK && plat_udp_local(&b, &lb) == MP_OK);
    MP_CHECK(la.family == family && la.port >= 1024 && la.port != lb.port);

    MP_CHECK(plat_udp_recv(&a, &from, buf, sizeof buf) == MP_E_AGAIN);
    plat_sock both[2] = { a, b };
    uint64_t t0 = plat_mono_ms();
    MP_CHECK(plat_udp_wait(both, 2, 20) == 0 && plat_mono_ms() - t0 >= 19);

    MP_CHECK(plat_udp_send(&a, &lb, "hello", 5) == MP_OK);
    MP_CHECK(plat_udp_wait(both, 2, 1000) == 2);   /* bit 1: b */
    MP_CHECK(plat_udp_recv(&b, &from, buf, sizeof buf) == 5 && memcmp(buf, "hello", 5) == 0);
    MP_CHECK(from.family == family && from.port == la.port && memcmp(from.ip, la.ip, family == 4 ? 4 : 16) == 0);
    MP_CHECK(plat_udp_send(&b, &from, "", 0) == MP_OK);   /* empty datagram is a datagram */
    MP_CHECK(plat_udp_wait(&a, 1, 1000) == 1 && plat_udp_recv(&a, &from, buf, sizeof buf) == 0);

    /* too big for the buffer: dropped whole, the next one is intact */
    memset(buf, 'z', 1400);
    MP_CHECK(plat_udp_send(&a, &lb, buf, 1400) == MP_OK && plat_udp_send(&a, &lb, "next", 4) == MP_OK);
    MP_CHECK(plat_udp_wait(&b, 1, 1000) == 1);
    MP_CHECK(plat_udp_recv(&b, &from, buf, 100) == MP_E_LIMIT);
    MP_CHECK(plat_udp_recv(&b, &from, buf, sizeof buf) == 4 && memcmp(buf, "next", 4) == 0);

    /* a send to a closed port: the ICMP error must not surface as an I/O error */
    plat_addr closed = lb;
    plat_udp_close(&b);
    MP_CHECK(b.h == -1);
    MP_CHECK(plat_udp_wait(&both[1], 1, 500) == MP_E_IO);   /* stale copy of a closed socket: an error, not a timeout */
    MP_CHECK(plat_udp_send(&a, &closed, "x", 1) == MP_OK);
    t_usleep(20000);
    MP_CHECK(plat_udp_recv(&a, &from, buf, sizeof buf) == MP_E_AGAIN);
    MP_CHECK(plat_udp_send(&a, &closed, "x", 1) == MP_OK);

    static char huge[PLAT_UDP_MAX + 1];
    MP_CHECK(plat_udp_send(&a, &closed, huge, sizeof huge) == MP_E_LIMIT);
    plat_addr other;
    MP_CHECK(plat_addr_parse(family == 4 ? "::1" : "127.0.0.1", 9, &other) == MP_OK);
    MP_CHECK(plat_udp_send(&a, &other, "x", 1) == MP_E_ARG);
    plat_udp_close(&a);
    plat_udp_close(&a);   /* twice is harmless */
    MP_CHECK(plat_udp_send(&a, &closed, "x", 1) == MP_E_ARG && plat_udp_recv(&a, &from, buf, 4) == MP_E_ARG);
}

static void test_udp(void)
{
    plat_addr x;
    MP_CHECK(plat_net_init() == MP_OK);
    MP_CHECK(plat_addr_parse("10.1.2.3", 7, &x) == MP_OK && x.family == 4 && x.port == 7 && x.ip[3] == 3);
    MP_CHECK(plat_addr_parse("fe80::1", 7, &x) == MP_OK && x.family == 6 && x.ip[15] == 1);
    MP_CHECK(plat_addr_parse("host.example", 7, &x) == MP_E_FORMAT);
    MP_CHECK(plat_addr_parse("1.2.3.4:5", 7, &x) == MP_E_FORMAT);
    MP_CHECK(plat_addr_parse(NULL, 7, &x) == MP_E_ARG);
    plat_sock s;
    x.family = 5;
    MP_CHECK(plat_udp_open(&s, &x) == MP_E_ARG && s.h == -1);
    MP_CHECK(plat_udp_wait(NULL, 0, 5) == 0);   /* plain sleep */
    MP_CHECK(plat_udp_wait(&s, PLAT_WAIT_MAX_SOCKS + 1, 5) == MP_E_ARG);
    test_udp_family("127.0.0.1", 4);
    test_udp_family("::1", 6);
}

/* ---------- log ring ---------- */

typedef struct { plat_logring *r; atomic_int done; } logger_t;
static void log_writer(void *arg)
{
    logger_t *lg = arg;
    mp_log log = { plat_logring_sink, lg->r, MP_LOG_DEBUG };
    for (int i = 0; i < 2000; i++)
        mp_logf(&log, MP_LOG_INFO, "line %d", i);
    atomic_store(&lg->done, 1);
}

static void test_logring(void)
{
    plat_logring *r = malloc(sizeof *r);   /* net-part state lives on the heap, not on the stack */
    char out[PLAT_LOG_TAKE_MAX];
    MP_CHECK(plat_logring_init(r) == MP_OK);
    MP_CHECK(plat_logring_take(r, out, sizeof out) == 0);
    MP_CHECK(plat_logring_take(r, out, sizeof out - 1) == MP_E_ARG);
    mp_log log = { plat_logring_sink, r, MP_LOG_INFO };
    mp_logf(&log, MP_LOG_WARN, "peer %s\nforged [x] line\x7f", "x");
    int n = plat_logring_take(r, out, sizeof out);
    MP_CHECK(n > 0 && out[0] == '[' && out[n - 1] == '\n' && (size_t)n == strlen(out));
    MP_CHECK(t_strstr(out, "] WARN peer x?forged [x] line?\n") != NULL);
    mp_logf(&log, MP_LOG_ERROR, "bad");
    MP_CHECK(plat_logring_take(r, out, sizeof out) > 0 && t_strstr(out, "] ERROR bad\n"));

    /* overflow: the oldest lines go, the next take reports how many */
    for (int i = 0; i < (int)PLAT_LOG_LINES + 5; i++)
        mp_logf(&log, MP_LOG_INFO, "n%d", i);
    n = plat_logring_take(r, out, sizeof out);
    MP_CHECK(n > 0 && t_strstr(out, "(5 log lines lost)\n") && t_strstr(out, "] n5\n"));
    int rest = 0;
    while (plat_logring_take(r, out, sizeof out) > 0)
        rest++;
    MP_CHECK(rest == (int)PLAT_LOG_LINES - 1);

    /* a full-length line keeps its end inside the take buffer */
    char big[MP_LOG_LINE_MAX + 100];
    memset(big, 'q', sizeof big - 1);
    big[sizeof big - 1] = 0;
    mp_logf(&log, MP_LOG_ERROR, "%s", big);
    n = plat_logring_take(r, out, sizeof out);
    MP_CHECK(n > 0 && (size_t)n < sizeof out && t_strstr(out, "...\n"));

    /* flush and roll */
    char p[512], p1[512];
    path_of(p, sizeof p, "relay.log");
    path_of(p1, sizeof p1, "relay.log.1");
    mp_logf(&log, MP_LOG_INFO, "first");
    mp_logf(&log, MP_LOG_INFO, "second");
    MP_CHECK(plat_logring_flush(r, p) == 2 && plat_logring_flush(r, p) == 0);
    static char file[PLAT_LOG_FILE_MAX + 4096];
    long len = plat_file_read(p, file, sizeof file);
    MP_CHECK(len > 0 && t_strstr(file, "] first\n") && t_strstr(file, "] second\n"));
    static char fill[PLAT_LOG_FILE_MAX];
    memset(fill, '.', sizeof fill);
    MP_CHECK(plat_file_write_atomic(p, fill, sizeof fill, 0) == MP_OK);
    mp_logf(&log, MP_LOG_INFO, "after roll");
    MP_CHECK(plat_logring_flush(r, p) == 1);
    MP_CHECK(plat_file_read(p1, file, sizeof file) == PLAT_LOG_FILE_MAX);
    len = plat_file_read(p, file, sizeof file);
    MP_CHECK(len > 0 && len < 100 && t_strstr(file, "] after roll\n"));
    MP_CHECK(plat_logring_flush(r, "/no/such/dir/x.log") == 0);   /* nothing queued: nothing to write */
    mp_logf(&log, MP_LOG_INFO, "kept");
    MP_CHECK(plat_logring_flush(r, "/no/such/dir/x.log") == MP_E_IO);
    plat_file_remove(p);
    plat_file_remove(p1);

    /* sink from two threads while this one takes (TSan) */
    while (plat_logring_take(r, out, sizeof out) > 0) {}
    logger_t lg[2] = { { r, 0 }, { r, 0 } };
    MP_CHECK(plat_thread_start(log_writer, &lg[0]) == MP_OK && plat_thread_start(log_writer, &lg[1]) == MP_OK);
    int taken = 0;
    for (int i = 0; i < 200000 && !(atomic_load(&lg[0].done) && atomic_load(&lg[1].done)); i++)
        taken += plat_logring_take(r, out, sizeof out) > 0;
    while (plat_logring_take(r, out, sizeof out) > 0)
        taken++;
    MP_CHECK(atomic_load(&lg[0].done) && atomic_load(&lg[1].done) && taken > 0 && taken <= 4000);
    plat_mutex_destroy(&r->mu);
    free(r);
}

/* the old relay's instance lock (plan 1.3): Windows sees a mutex another thread holds as taken, Linux has none (always MP_OK) */
typedef struct named_t { atomic_int took, release; } named_t;
static void named_holder(void *arg)
{
    named_t *n = arg;
    plat_named_lock l;
    atomic_store(&n->took, plat_named_lock_take(&l, "Global\\mt-relay-PLATTEST0000001") == MP_OK ? 1 : -1);
    while (!atomic_load(&n->release))
        t_usleep(1000);
    plat_named_lock_give(&l);
    atomic_store(&n->took, 2);
}

static void test_named_lock(void)
{
    static named_t n;
    plat_named_lock l;
    MP_CHECK(plat_named_lock_take(NULL, "x") == MP_E_ARG);
    MP_CHECK(plat_thread_start(named_holder, &n) == MP_OK);
    for (int i = 0; i < 5000 && !atomic_load(&n.took); i++)
        t_usleep(100);
    MP_CHECK(atomic_load(&n.took) == 1);
#ifdef _WIN32
    MP_CHECK(plat_named_lock_take(&l, "Global\\mt-relay-PLATTEST0000001") == MP_E_STATE);
#else
    MP_CHECK(plat_named_lock_take(&l, "Global\\mt-relay-PLATTEST0000001") == MP_OK);
    plat_named_lock_give(&l);
#endif
    atomic_store(&n.release, 1);
    for (int i = 0; i < 5000 && atomic_load(&n.took) != 2; i++)
        t_usleep(100);
    MP_CHECK(plat_named_lock_take(&l, "Global\\mt-relay-PLATTEST0000001") == MP_OK);   /* given back: free again */
    plat_named_lock_give(&l);
    static void *m;   /* never given back: reachable, not a leak */
    m = plat_mem_take(4096);
    MP_CHECK(m && ((uintptr_t)m & 15u) == 0 && ((unsigned char *)m)[4095] == 0);
}

#ifdef _WIN32
#include "../crypto.h"
#include "../mpnet.h"

/* Review S17a M2: the relay names its lock from Path.GetFullPath(dir).ToUpperInvariant() (InstanceLock.cs); a folder with
 * letters outside ASCII (a user named Jörg) must give the same name. Golden value from .NET: SHA-256 of the upper-cased UTF-8. */
static void test_upper_golden(void)
{
    static const char in[] = "C:\\Users\\J\xc3\xb6rg\\AppData\\Local\\FieldsOfMistria\\momi_mp";
    static const uint8_t want[8] = { 0xA4, 0x33, 0xF5, 0x60, 0xA6, 0x16, 0xD7, 0x9F };
    char out[256];
    uint8_t h[MP_SHA256_BYTES];
    MP_CHECK(plat_upper_invariant(in, out, sizeof out) == MP_OK);
    mp_sha256(h, out, strlen(out));
    MP_CHECK(memcmp(h, want, sizeof want) == 0);
    MP_CHECK(plat_upper_invariant("c:\\users\\jos\xc3\xa9", out, sizeof out) == MP_OK && strcmp(out, "C:\\USERS\\JOS\xc3\x89") == 0);
}

typedef struct relay_t { char name[64]; atomic_int took, release; } relay_t;
static void relay_holder(void *arg)
{
    relay_t *n = arg;
    plat_named_lock l;
    atomic_store(&n->took, plat_named_lock_take(&l, n->name) == MP_OK ? 1 : -1);
    while (!atomic_load(&n->release))
        t_usleep(1000);
    plat_named_lock_give(&l);
}

static void *no_sym(void *c, const char *n) { (void)c; (void)n; return NULL; }
static int no_enter(void *c) { (void)c; return 0; }
static void no_leave(void *c) { (void)c; }
static int no_cb(void *c, mpnet_cb *o) { (void)c; (void)o; return 0; }

/* M2 and L3 through mpnet_start: an "old relay" holds the lock of a folder with an ö in its name. The net part must see it (say
 * old_relay_running) and, stopped while it never had the lock, must leave the relay's remote.json alone. */
static void test_old_relay(void)
{
    static relay_t n;
    static mp_host h;
    char d[600], up[600], p[700], buf[512];
    snprintf(d, sizeof d, "%s/j\xc3\xb6rg", dir);
    MP_CHECK(t_mkdir(d) == 0);
    /* the oracle, independent of plat_upper_invariant: ASCII up, ö (C3 B6) to Ö (C3 96), / to \ */
    size_t k = 0;
    for (; d[k]; k++) {
        char c = d[k] == '/' ? '\\' : d[k];
        up[k] = c >= 'a' && c <= 'z' ? (char)(c - 'a' + 'A') : c;
        if (k > 0 && (uint8_t)d[k - 1] == 0xC3 && (uint8_t)d[k] == 0xB6)
            up[k] = (char)0x96;
    }
    uint8_t hash[MP_SHA256_BYTES];
    mp_sha256(hash, up, k);
    int w = snprintf(n.name, sizeof n.name, "Global\\mt-relay-");
    for (unsigned b = 0; b < 8; b++)
        w += snprintf(n.name + w, sizeof n.name - (size_t)w, "%02X", hash[b]);
    MP_CHECK(plat_thread_start(relay_holder, &n) == MP_OK);
    for (int i = 0; i < 5000 && !atomic_load(&n.took); i++)
        t_usleep(100);
    MP_CHECK(atomic_load(&n.took) == 1);
    snprintf(p, sizeof p, "%s/remote.json", d);
    MP_CHECK(plat_file_write_atomic(p, "{\"players\":[]}", 14, 0) == MP_OK);
    h.abi = MPNET_ABI;
    h.steam_init = 1;
    h.steam_sym = no_sym, h.steam_enter = no_enter, h.steam_leave = no_leave, h.cb_take = no_cb;
    h.data_dir = d;
    MP_CHECK(mpnet_start(&h) == MP_OK);
    snprintf(p, sizeof p, "%s/mp_status.json", d);
    int seen = 0;
    for (int t = 0; t < 3000 && !seen; t += 20) {
        long r = plat_file_read(p, buf, sizeof buf - 1);
        buf[r > 0 ? r : 0] = 0;
        for (long i = 0; r > 0 && i + 17 <= r && !seen; i++)   /* no strstr in the freestanding runtime */
            seen = memcmp(buf + i, "old_relay_running", 17) == 0;
        t_usleep(20000);
    }
    MP_CHECK(seen);
    MP_CHECK(mpnet_stop(2000) == MP_OK);
    snprintf(p, sizeof p, "%s/remote.json", d);
    MP_CHECK(t_exists(p));
    atomic_store(&n.release, 1);
}
#endif

/* the process's own command line (AP-43: Steam's invitation on a cold start): this program's name in it, cut to cap, NUL-terminated */
static void test_cmdline(void)
{
    char b[512], small[6];
    size_t n = plat_cmdline(b, sizeof b);
    MP_CHECK(n > 0 && n < sizeof b && b[n] == 0 && t_strstr(b, "test_plat") != NULL);
    for (size_t i = 0; i < n; i++)
        MP_CHECK(b[i] != 0);
    size_t k = plat_cmdline(small, sizeof small);
    MP_CHECK(k > 0 && k <= 5 && small[k] == 0);   /* cut, never past cap */
    MP_CHECK(plat_cmdline(b, 0) == 0 && plat_cmdline(NULL, 8) == 0);
}

int main(void)
{
    if (t_tmpdir(dir, sizeof dir) != 0) {
        fprintf(stderr, "test_plat: no temp folder\n");
        return 1;
    }
    test_threads();
    test_lock_timeout();
    test_clock_random();
    test_files();
    test_udp();
    test_logring();
    test_named_lock();
    test_cmdline();
#ifdef _WIN32
    test_upper_golden();
    test_old_relay();
#endif
    t_rmdir(dir);
    return mp_test_done("test_plat");
}
