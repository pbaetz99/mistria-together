/*
 * libmtmeasure.so - MEASUREMENT ONLY for plan step S23a (gates A0.3 and A0.4 on Linux with real Steam, docs/v6-gates-2026-12-06.md).
 * Never in a release, never a Steam start option: tools/s23a-start.sh preloads it into one direct start of the game.
 * The Linux counterpart of native/shim-windows/measure_proxy.c: no net part, no channel, no file of the loader. It hooks
 * InitFlat, ManualDispatch_GetNextCallback and Shutdown; everything else goes to the real libsteam_api.so (RTLD_NEXT).
 *
 * Log: $MT_MEASURE_LOG (absolute path), else $XDG_DATA_HOME|~/.local/share + /FieldsOfMistria/momi_mp/mt_measure.log.
 * One line per event, "<ms since this library was loaded> <event> key=value ...":
 *   start v=1 utc=HHMMSS a04_s= a04_delay_s=    first InitFlat of the game process; the only wall clock in the log
 *   initflat r= dur_us= main=                   the real InitFlat (0 = Steam is up)
 *   hb s= calls= got= gap_max_us= main= a04r= a04max_us=
 *                                               about once a second: GetNextCallback calls, how many returned a callback, the largest
 *                                               distance between two calls, whether the last call was on the main thread, A0.4 rounds
 *                                               and the longest single Steam call of the A0.4 thread in that second
 *   gap us=                                     a distance of at least 100 ms between two hook calls
 *   cb id= size= gap_ms= n=                     callbacks 1251, 1252, 337 (each one), gap_ms since the last of this id (-1: first)
 *   cbnew id= size=                             the first callback of any other id (A0.3: the game meets ids it may not know)
 *   a04 ...                                     the A0.4 thread (MT_MEASURE_A04_S > 0): start, missing=<fn>, friends n=, rp/recv results, end
 *   shutdown enter / shutdown done              the Shutdown hook; with A0.4 running the thread keeps calling during the real
 *                                               Shutdown (during=, after= count those calls): "quit while calls run"
 *   cbids <id>=<count> ...                      all callback ids seen, at shutdown
 *   exit thread= since_shutdown_ms= a04=        the destructor (no such line: the process was killed or crashed)
 * Nothing personal gets into the log: no path, no name, no SteamID, no byte of a callback or message, only numbers and fixed words
 * (make test-measure checks every character and rejects runs of 16 digits).
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "flat.h"

#define EXPORT __attribute__((visibility("default")))
#define LOAD(v) __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define STORE(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)
#define XCHG(v, x) __atomic_exchange_n(&(v), (x), __ATOMIC_ACQ_REL)
#define ADD(v) __atomic_add_fetch(&(v), 1, __ATOMIC_ACQ_REL)

#define LOG_LINES_MAX 200000
#define CB_LINES_MAX 5000u
#define GAP_LINE_US 100000u
#define IDS_MAX 64
#define A04_CHANNEL 7          /* the relay uses channel 0 (SteamworksApi.cs); 7 is free */
#define A04_FRIEND_FLAGS 4     /* k_EFriendFlagImmediate */
#define A04_ROUND_MS 100
#define RP_KEY "mt_measure"    /* our own key only: an empty value deletes it, ClearRichPresence would also drop other keys */

static int logfd = -1, g_on, g_lines, g_main_last, g_a04_state; /* a04: 0 off, 1 waiting, 2 running, 3 done */
static uint64_t t0_ns, g_calls, g_got, g_last_call, g_gap_max, g_shut_at, g_cb_last[3], g_a04_rounds, g_a04_max;
static unsigned g_cb_n[3];
static int g_ids[IDS_MAX];
static unsigned g_ids_n[IDS_MAX];
static long a04_s, a04_delay_s;
static int g_shutting, g_shut_done, g_stop;
static uint64_t g_during, g_after;

static uint64_t mono_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec; }
static uint64_t now_us(void) { return (mono_ns() - t0_ns) / 1000u; }
static int on_main(void) { return syscall(SYS_gettid) == getpid(); }

static void logline(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logline(const char *fmt, ...) {
    char b[1200];
    if (logfd < 0 || ADD(g_lines) > LOG_LINES_MAX) return;
    int n = snprintf(b, 24, "%llu ", (unsigned long long)(now_us() / 1000));
    va_list ap;
    va_start(ap, fmt);
    int m = vsnprintf(b + n, sizeof b - 1 - (size_t)n, fmt, ap);
    va_end(ap);
    if (m < 0) return;
    n = m > (int)sizeof b - 2 - n ? (int)sizeof b - 2 : n + m;
    b[n++] = '\n';
    ssize_t r = write(logfd, b, (size_t)n);   /* O_APPEND, one write per line: lines of several threads never mix */
    (void)r;
}

static long env_num(const char *name, long dflt) {
    const char *s = getenv(name);
    char *end;
    if (!s || !*s) return dflt;
    long v = strtol(s, &end, 10);
    return *end || v < 0 || v > 86400 ? dflt : v;
}

static int is_game(void) {
    char p[4096];
    ssize_t n = readlink("/proc/self/exe", p, sizeof p - 1);
    return n >= 16 && !memcmp(p + n - 16, "/FieldsOfMistria", 16);
}

static void open_log(void) {
    char p[4096];
    const char *e = getenv("MT_MEASURE_LOG");
    if (e && e[0] == '/' && strlen(e) < sizeof p) snprintf(p, sizeof p, "%s", e);
    else {
        const char *x = getenv("XDG_DATA_HOME"), *h = getenv("HOME");
        if (x && x[0] == '/') snprintf(p, sizeof p, "%s/FieldsOfMistria", x);
        else if (h && h[0] == '/') snprintf(p, sizeof p, "%s/.local/share/FieldsOfMistria", h);
        else return;
        strncat(p, "/momi_mp", sizeof p - strlen(p) - 1);
        mkdir(p, 0755);
        strncat(p, "/mt_measure.log", sizeof p - strlen(p) - 1);
    }
    logfd = open(p, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0600);
    struct stat st;
    if (logfd >= 0 && (fstat(logfd, &st) || !S_ISREG(st.st_mode))) { close(logfd); logfd = -1; }   /* never a FIFO or device */
}

__attribute__((constructor)) static void ctor(void) { t0_ns = mono_ns(); }

/* ---- A0.4: harmless Steam calls from a second thread ---- */
typedef Iface (*acc_fn)(void);
typedef int (*count_fn)(Iface, int);
typedef uint64_t (*byidx_fn)(Iface, int, int);
typedef int (*state_fn)(Iface, uint64_t);
typedef bool (*rp_fn)(Iface, const char *, const char *);
typedef int (*recv_fn)(Iface, int, void **, int);
typedef void (*rel_fn)(void *);
static struct { acc_fn friends, msgs; count_fn count; byidx_fn byidx; state_fn state; rp_fn rp; recv_fn recv; rel_fn rel; } S;

static int resolve(void) {
    static const char *names[] = { "SteamAPI_SteamFriends_v018", "SteamAPI_SteamNetworkingMessages_SteamAPI_v002",
        "SteamAPI_ISteamFriends_GetFriendCount", "SteamAPI_ISteamFriends_GetFriendByIndex", "SteamAPI_ISteamFriends_GetFriendPersonaState",
        "SteamAPI_ISteamFriends_SetRichPresence", "SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel",
        "SteamAPI_SteamNetworkingMessage_t_Release" };
    void *f[8];
    for (int i = 0; i < 8; i++)
        if (!(f[i] = dlsym(RTLD_DEFAULT, names[i]))) { logline("a04 off missing=%d", i);   /* index into names[]: the log keeps to small letters */ return 0; }
    S.friends = (acc_fn)f[0]; S.msgs = (acc_fn)f[1]; S.count = (count_fn)f[2]; S.byidx = (byidx_fn)f[3];
    S.state = (state_fn)f[4]; S.rp = (rp_fn)f[5]; S.recv = (recv_fn)f[6]; S.rel = (rel_fn)f[7];
    return 1;
}

/* every Steam call of the thread goes through here: stop check, phase count (during/after the real Shutdown), longest call */
static int go(void) {
    if (LOAD(g_stop)) return 0;
    if (LOAD(g_shut_done)) ADD(g_after); else if (LOAD(g_shutting)) ADD(g_during);
    return 1;
}
static void took(uint64_t t) { uint64_t d = now_us() - t; if (d > LOAD(g_a04_max)) STORE(g_a04_max, d); }

static void a04_round(unsigned long r, int *last_n, unsigned long *rp_set, unsigned long *rp_clr, unsigned long *rp_fail,
                      unsigned long *recv, unsigned long *rel) {
    uint64_t t;
    if (!go()) return;
    t = now_us(); Iface fr = S.friends(); took(t);
    if (fr && go()) {
        t = now_us(); int n = S.count(fr, A04_FRIEND_FLAGS); took(t);
        int online = 0;
        for (int i = 0; i < n && i < 500 && go(); i++) {
            t = now_us(); uint64_t id = S.byidx(fr, i, A04_FRIEND_FLAGS);
            if (go() && S.state(fr, id) > 0) online++;   /* the id never leaves this function */
            took(t);
        }
        if (n != *last_n) { logline("a04 friends n=%d online=%d", n, online); *last_n = n; }
        unsigned long tick = r % 100;                    /* 100 rounds = about 10 s: set at 0, delete at 50 */
        if ((tick == 0 || tick == 50) && !LOAD(g_shutting) && go()) {   /* no writes while Steam shuts down */
            t = now_us(); bool ok = S.rp(fr, RP_KEY, tick ? "" : "1"); took(t);
            if (!ok) (*rp_fail)++; else if (tick) (*rp_clr)++; else (*rp_set)++;
            if (*rp_set + *rp_clr + *rp_fail <= 2) logline("a04 rp %s ok=%d", tick ? "delete" : "set", ok);
        }
    }
    if (!go()) return;
    t = now_us(); Iface ms = S.msgs(); took(t);
    if (ms && go()) {
        void *m[16];
        t = now_us(); int k = S.recv(ms, A04_CHANNEL, m, 16); took(t);
        for (int i = 0; i < k && i < 16; i++) { S.rel(m[i]); (*rel)++; }   /* never read, only released */
        if (k > 0) *recv += (unsigned long)k;
    }
}

static void sleep_ms(long ms) { struct timespec d = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&d, NULL); }

static void *a04_main(void *arg) {
    (void)arg;
    for (long i = 0; i < a04_delay_s * 10 && !LOAD(g_stop) && !LOAD(g_shutting); i++) sleep_ms(100);
    if (LOAD(g_stop) || LOAD(g_shutting)) { STORE(g_a04_state, 3); return NULL; }
    STORE(g_a04_state, 2);
    logline("a04 start s=%ld channel=%d", a04_s, A04_CHANNEL);
    uint64_t end = now_us() + (uint64_t)a04_s * 1000000u;
    unsigned long r = 0, rp_set = 0, rp_clr = 0, rp_fail = 0, recv = 0, rel = 0;
    int last_n = -1;
    while (!LOAD(g_stop) && (LOAD(g_shutting) || now_us() < end)) {
        a04_round(r++, &last_n, &rp_set, &rp_clr, &rp_fail, &recv, &rel);
        ADD(g_a04_rounds);
        if (!LOAD(g_shutting)) sleep_ms(A04_ROUND_MS);   /* while the game shuts Steam down: back to back */
    }
    if (!LOAD(g_shutting) && rp_set > rp_clr && S.rp) {  /* never leave our key behind */
        Iface fr = S.friends();
        if (fr && S.rp(fr, RP_KEY, "")) rp_clr++;
    }
    logline("a04 end rounds=%lu rp_set=%lu rp_delete=%lu rp_fail=%lu recv=%lu released=%lu stopped=%d", r, rp_set, rp_clr, rp_fail, recv,
            rel, LOAD(g_stop));
    STORE(g_a04_state, 3);
    return NULL;
}

/* ---- hb thread ---- */
static void *hb_main(void *arg) {
    (void)arg;
    uint64_t calls0 = 0, got0 = 0, r0 = 0;
    for (unsigned s = 1;; s++) {
        sleep_ms(1000);
        uint64_t c = LOAD(g_calls), g = LOAD(g_got), r = LOAD(g_a04_rounds);
        logline("hb s=%u calls=%llu got=%llu gap_max_us=%llu main=%d a04r=%llu a04max_us=%llu", s, (unsigned long long)(c - calls0),
                (unsigned long long)(g - got0), (unsigned long long)XCHG(g_gap_max, 0), LOAD(g_main_last), (unsigned long long)(r - r0),
                (unsigned long long)XCHG(g_a04_max, 0));
        calls0 = c; got0 = g; r0 = r;
    }
    return NULL;
}

static void spawn(void *(*fn)(void *)) {
    sigset_t all, old;
    pthread_t t;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &old);           /* the threads never take a signal of the game */
    if (pthread_create(&t, NULL, fn, NULL) == 0) pthread_detach(t);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
}

static const char *a04_word(void) { static const char *w[] = { "off", "waiting", "running", "done" }; return w[LOAD(g_a04_state) & 3]; }

/* ---- hooks ---- */
EXPORT int SteamAPI_InitFlat(char *err) {
    static int started;
    uint64_t t = now_us();
    int (*real)(char *) = (int (*)(char *))dlsym(RTLD_NEXT, "SteamAPI_InitFlat");
    int r = real ? real(err) : 1;
    if (XCHG(started, 1) || !is_game()) return r;
    open_log();
    if (logfd < 0) return r;
    a04_s = env_num("MT_MEASURE_A04_S", 0);
    a04_delay_s = env_num("MT_MEASURE_A04_DELAY_S", 10);
    time_t w = time(NULL);
    struct tm u;
    gmtime_r(&w, &u);
    logline("start v=1 utc=%02d%02d%02d a04_s=%ld a04_delay_s=%ld", u.tm_hour, u.tm_min, u.tm_sec, a04_s, a04_delay_s);
    logline("initflat r=%d dur_us=%llu main=%d", r, (unsigned long long)(now_us() - t), on_main());
    spawn(hb_main);
    if (a04_s > 0 && r == 0 && resolve()) { STORE(g_a04_state, 1); spawn(a04_main); }
    else if (a04_s > 0 && r != 0) logline("a04 off steam=down");
    STORE(g_on, 1);
    return r;
}

struct cbmsg { int32_t user, id; const void *param; int32_t size; };   /* CallbackMsg_t of ManualDispatch */

static void note_id(int32_t id, int32_t size) {
    for (int i = 0; i < IDS_MAX; i++) {
        int cur = LOAD(g_ids[i]);
        if (!cur) {
            int zero = 0;
            if (__atomic_compare_exchange_n(&g_ids[i], &zero, id, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
                if (id != 1251 && id != 1252 && id != 337) logline("cbnew id=%d size=%d", id, size);
                ADD(g_ids_n[i]);
                return;
            }
            cur = zero;
        }
        if (cur == id) { ADD(g_ids_n[i]); return; }
    }
}

EXPORT bool SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg) {
    static bool (*real)(int32_t, void *);
    if (!real) real = (bool (*)(int32_t, void *))dlsym(RTLD_NEXT, "SteamAPI_ManualDispatch_GetNextCallback");
    int on = LOAD(g_on);
    if (on) {
        uint64_t now = now_us(), prev = XCHG(g_last_call, now), gap = prev ? now - prev : 0;
        ADD(g_calls);
        STORE(g_main_last, on_main());
        if (gap > LOAD(g_gap_max)) STORE(g_gap_max, gap);
        if (gap >= GAP_LINE_US) logline("gap us=%llu", (unsigned long long)gap);
    }
    bool r = real ? real(pipe, msg) : false;
    if (on && r && msg) {
        const struct cbmsg *m = msg;
        int k = m->id == 1251 ? 0 : m->id == 1252 ? 1 : m->id == 337 ? 2 : -1;
        ADD(g_got);
        note_id(m->id, m->size);
        if (k >= 0) {
            uint64_t now = now_us(), prev = XCHG(g_cb_last[k], now);
            unsigned n = ADD(g_cb_n[k]);
            if (n <= CB_LINES_MAX) logline("cb id=%d size=%d gap_ms=%lld n=%u", m->id, m->size, prev ? (long long)((now - prev) / 1000) : -1ll, n);
        }
    }
    return r;
}

EXPORT void SteamAPI_Shutdown(void) {
    void (*real)(void) = (void (*)(void))dlsym(RTLD_NEXT, "SteamAPI_Shutdown");
    int on = LOAD(g_on);
    if (on) {
        char ids[900] = "";
        size_t at = 0;
        for (int i = 0; i < IDS_MAX && LOAD(g_ids[i]) && at + 24 < sizeof ids; i++)
            at += (size_t)snprintf(ids + at, sizeof ids - at, " %d=%u", LOAD(g_ids[i]), LOAD(g_ids_n[i]));
        logline("cbids%s", ids);
        logline("shutdown enter main=%d calls=%llu got=%llu cb1251=%u cb1252=%u cb337=%u a04=%s", on_main(), (unsigned long long)LOAD(g_calls),
                (unsigned long long)LOAD(g_got), LOAD(g_cb_n[0]), LOAD(g_cb_n[1]), LOAD(g_cb_n[2]), a04_word());
    }
    STORE(g_shutting, 1);                   /* a running A0.4 thread now calls back to back, through the whole real Shutdown */
    uint64_t t = now_us();
    if (real) real();
    STORE(g_shut_done, 1);
    STORE(g_shut_at, now_us());
    STORE(g_stop, 1);
    if (on) logline("shutdown done dur_us=%llu a04=%s during=%llu after=%llu", (unsigned long long)(now_us() - t), a04_word(),
                    (unsigned long long)LOAD(g_during), (unsigned long long)LOAD(g_after));
}

__attribute__((destructor)) static void dtor(void) {
    if (!LOAD(g_on)) return;
    uint64_t s = LOAD(g_shut_at);
    logline("exit since_shutdown_ms=%lld a04=%s during=%llu after=%llu", s ? (long long)((now_us() - s) / 1000) : -1ll, a04_word(),
            (unsigned long long)LOAD(g_during), (unsigned long long)LOAD(g_after));
}
