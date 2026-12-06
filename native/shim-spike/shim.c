/*
 * libmpshim.so - LD_PRELOAD spike for the in-process string channel (docs/PLAN-V6-NETCODE.md section 8).
 *
 * GML -> shim : steam_unlock_achievement("mp|io|<addr decimal>|<cap>|<payload>") = SteamAPI_ISteamUserStats_SetAchievement
 *               queues the payload (spike: echoed back) and, if addr != 0, writes the queued messages NUL-terminated into the
 *               GML buffer (buffer_get_address) in the same call. Buffer layout: channel.h. The address is checked by the magic
 *               header and process_vm_readv/writev on ourselves (EFAULT instead of SIGSEGV on a bad address).
 *               "mp|pop", "mp|reset", "mp|stats", "mp|ping" are spike controls.
 * shim -> GML : steam_achievement_is_unlocked("mp|ready"|"mp|bit:<k>"|"mp|ping"|"mp|memok") = GetAchievement, 1 bit per call.
 * Every other name goes to the real library (dlsym RTLD_NEXT). With MP_LAB_FAKE_STEAM=1 there is no real Steam at all:
 * SteamAPI_InitFlat succeeds and every interface answers from a static dummy object (lab only).
 * Spike behaviour: each non-empty payload is echoed into the reply queue ("!echo " prefix stripped). Nothing here ever aborts or exits.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#include "flat.h"
#include "../common/channel.h"   /* layout constants only; channel.c is not linked into the spike */

#define EXPORT __attribute__((visibility("default")))
#define PREFIX "mp|"
#define PREFIX_LEN 3
#define MSG_MAX MP_CHAN_MSG_MAX
#define QSLOTS 16       /* queued replies; a full queue drops the newest and counts it */
#define LOG_FIRST 32    /* log the first N intercepted calls with timestamps, then only errors */
#define LOG_ERR_MAX 200

static struct { unsigned len; unsigned char data[MSG_MAX + 1]; } q[QSLOTS];   /* reply queue */
static unsigned q_head, q_count;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static char dummy[64];                       /* fake interface object */
static int fake;                             /* MP_LAB_FAKE_STEAM=1 */
static _Thread_local int skip_store;         /* the SetAchievement we swallowed is followed by StoreStats: swallow it too */
static int direct;                           /* mp|direct|1: memcpy instead of process_vm_* (P0 measurement only; a bad address then crashes) */
static int ret_false;                        /* mp|ret|0: SetAchievement answers false for mp| names (plan section 3), default true */
static FILE *logfp;
static unsigned long long t_base_ns;
static unsigned long n_calls, n_err, n_drop, n_trunc, n_poll, n_send, n_store_skip, n_store_pass, n_env;
#define ENV_IN "MOMI_MP_IN"   /* mp|env|<payload>: reply path through the environment, GML reads it with environment_get_variable (P0 06.12.2026) */
static char env_slot[sizeof ENV_IN + MSG_MAX + 1];   /* "MOMI_MP_IN=<value>": put into environ once; later only its bytes change (setenv would leak the old value) */
static unsigned long long sum_ns, max_ns;

static unsigned long long now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (unsigned long long)ts.tv_sec * 1000000000ull + (unsigned long long)ts.tv_nsec;
}

static void logline(const char *fmt, ...) {  /* caller holds mu */
    if (!logfp) {
        char path[512];
        const char *p = getenv("MP_SHIM_LOG"), *x = getenv("XDG_DATA_HOME"), *h = getenv("HOME");
        if (p) snprintf(path, sizeof path, "%s", p);
        else if (x) snprintf(path, sizeof path, "%s/FieldsOfMistria/momi_mp/shim.log", x);
        else if (h) snprintf(path, sizeof path, "%s/.local/share/FieldsOfMistria/momi_mp/shim.log", h);
        else return;
        logfp = fopen(path, "a");              /* the dir may not exist yet: retry on the next line */
        if (!logfp) return;
    }
    va_list ap;
    va_start(ap, fmt);
    fprintf(logfp, "[%llu us] ", (now_ns() - t_base_ns) / 1000);
    vfprintf(logfp, fmt, ap);
    fputc('\n', logfp);
    fflush(logfp);
    va_end(ap);
}

static void fail(const char *what) {          /* caller holds mu */
    if (++n_err <= LOG_ERR_MAX) logline("error: %s", what);
}

static void summary(void) {                   /* caller holds mu */
    logline("stats calls=%lu send=%lu poll=%lu err=%lu drop=%lu trunc=%lu mean_ns=%llu max_ns=%llu store_skip=%lu store_pass=%lu env=%lu direct=%d ret_false=%d",
            n_calls, n_send, n_poll, n_err, n_drop, n_trunc, n_calls ? sum_ns / n_calls : 0, max_ns, n_store_skip, n_store_pass, n_env, direct, ret_false);
}

static void done(const char *what, unsigned long long t0) {  /* per intercepted call: timestamp + duration */
    unsigned long long d = now_ns() - t0;
    n_calls++;
    sum_ns += d;
    if (d > max_ns) max_ns = d;
    if (n_calls <= LOG_FIRST) logline("%s took %llu ns", what, d);
}

EXPORT const char *mp_shim_version(void) { return "mp-shim-spike 1"; }

EXPORT int mp_shim_stats(char *buf, unsigned cap) {
    pthread_mutex_lock(&mu);
    int n = snprintf(buf, cap, "calls=%lu send=%lu poll=%lu err=%lu drop=%lu trunc=%lu mean_ns=%llu max_ns=%llu store_skip=%lu store_pass=%lu",
                     n_calls, n_send, n_poll, n_err, n_drop, n_trunc, n_calls ? sum_ns / n_calls : 0, max_ns, n_store_skip, n_store_pass);
    pthread_mutex_unlock(&mu);
    return n;
}

__attribute__((constructor)) static void shim_init(void) {
    const char *f = getenv("MP_LAB_FAKE_STEAM");
    fake = f && strcmp(f, "1") == 0;
    t_base_ns = now_ns();
    memcpy(env_slot, ENV_IN "=", sizeof ENV_IN);
    putenv(env_slot);        /* environ keeps our pointer; no allocation per message */
    pthread_mutex_lock(&mu);
    logline("loaded %s fake=%d pid=%d", mp_shim_version(), fake, (int)getpid());
    pthread_mutex_unlock(&mu);
}

__attribute__((destructor)) static void shim_exit(void) {
    pthread_mutex_lock(&mu);
    summary();
    pthread_mutex_unlock(&mu);
}

/* ---- queue and GML buffer (all with mu held) ---- */

static int push(const char *data, size_t len) {
    if (q_count == QSLOTS) { n_drop++; return 0; }
    unsigned i = (q_head + q_count++) % QSLOTS;
    q[i].len = (unsigned)len;
    memcpy(q[i].data, data, len);
    q[i].data[len] = 0;
    return 1;
}

static void pop(void) { if (q_count) { q_head = (q_head + 1) % QSLOTS; q_count--; } }

static int mem_rw(int write, unsigned long long addr, void *p, size_t n) {
    if (direct) { void *a = (void *)(uintptr_t)addr; if (write) memcpy(a, p, n); else memcpy(p, a, n); return 1; }
    struct iovec l = { p, n }, r = { (void *)(uintptr_t)addr, n };
    ssize_t k = write ? process_vm_writev(getpid(), &l, 1, &r, 1, 0) : process_vm_readv(getpid(), &l, 1, &r, 1, 0);
    return k == (ssize_t)n;
}

static int parse_u(const char *s, char **end, unsigned long long *out) {  /* strtod: GML may print the address as float */
    double d = strtod(s, end);
    if (*end == s || !(d >= 0) || d >= 9007199254740992.0 || d != (double)(unsigned long long)d) return 0;
    *out = (unsigned long long)d;
    return 1;
}

/* The game's VM prints a buffer_get_address value as "<user_data 0x55d7...>" (P0 measurement 06.12.2026); plain numbers stay accepted. */
static int parse_addr(const char *s, char **end, unsigned long long *out) {
    if (*s != '<') return parse_u(s, end, out);
    const char *h = strstr(s, "0x");
    if (!h) return 0;
    unsigned long long v = 0;                 /* hand-rolled hex: strtoull would pull in GLIBC_2.38 (__isoc23_strtoull) */
    const char *p = h + 2;
    for (; ; p++) {
        int d = (*p >= '0' && *p <= '9') ? *p - '0' : (*p >= 'a' && *p <= 'f') ? *p - 'a' + 10 : (*p >= 'A' && *p <= 'F') ? *p - 'A' + 10 : -1;
        if (d < 0) break;
        if (v >> 60) return 0;
        v = v << 4 | (unsigned)d;
    }
    if (p == h + 2 || *p != '>') return 0;
    *end = (char *)p + 1;
    *out = v;
    return 1;
}

static void put32(unsigned char *p, unsigned v) { for (int i = 0; i < 4; i++) p[i] = (unsigned char)(v >> 8 * i); }
static unsigned get32(const unsigned char *p) { return p[0] | p[1] << 8 | p[2] << 16 | (unsigned)p[3] << 24; }

/* Write queued replies behind the header, never past cap. A reply that cannot fit even an empty buffer is dropped. */
static unsigned char out[MP_CHAN_PULL_MAX];   /* assembled locally (mu held), one process_vm_writev */
static int pull_to(unsigned long long addr, unsigned long long cap) {
    n_poll++;
    if (addr < 4096 || cap < MP_CHAN_HDR + 1 || cap > MP_CHAN_PULL_MAX) { fail("io: bad address/capacity"); return 0; }
    unsigned char hdr[MP_CHAN_HDR];
    if (!mem_rw(0, addr, hdr, MP_CHAN_HDR) || get32(hdr) != MP_CHAN_MAGIC || get32(hdr + 4) != cap) {
        fail("io: buffer not readable, magic or cap wrong"); return 0;
    }
    unsigned used = 0, count = 0;
    while (q_count) {
        unsigned need = q[q_head].len + 1;
        if (MP_CHAN_HDR + (unsigned long long)used + need > cap) {
            if (count || MP_CHAN_HDR + (unsigned long long)need <= cap) break;   /* waits for the next call */
            n_trunc++; pop(); continue;
        }
        memcpy(out + used, q[q_head].data, need);   /* data[len] is the NUL */
        used += need; count++; pop();
    }
    put32(hdr + 8, count); put32(hdr + 12, used); put32(hdr + 16, (unsigned)n_send);
    put32(hdr + 20, (unsigned)(n_drop + n_trunc)); put32(hdr + 24, MP_CHAN_PROTO); put32(hdr + 28, 0);
    int ok = (!used || mem_rw(1, addr + MP_CHAN_HDR, out, used)) && mem_rw(1, addr + 8, hdr + 8, MP_CHAN_HDR - 8);
    if (!ok) fail("io: write failed");
    return ok;
}

static int handle_io(const char *args) {      /* args = "<addr>|<cap>|<payload>" */
    unsigned long long addr, cap;
    char *e;
    if (!parse_addr(args, &e, &addr) || *e != '|' || !parse_u(e + 1, &e, &cap) || *e != '|') { fail("io: bad name"); return 0; }
    const char *pl = e + 1;
    size_t len = strnlen(pl, MSG_MAX + 1);
    if (len > MSG_MAX) { n_drop++; fail("io: payload longer than MSG_MAX"); }
    else if (len) {
        if (strncmp(pl, "!echo ", 6) == 0) { pl += 6; len -= 6; }
        if (push(pl, len)) n_send++; else { fail("io: queue full, dropped"); return 0; }
    }
    return addr ? pull_to(addr, cap) : 1;
}

static int handle_set(const char *cmd) {      /* cmd = text after "mp|" */
    if (strncmp(cmd, "io|", 3) == 0) return handle_io(cmd + 3);
    if (strcmp(cmd, "ping") == 0) return 1;
    if (strcmp(cmd, "pop") == 0) { pop(); return 1; }
    if (strcmp(cmd, "stats") == 0) { summary(); return 1; }
    if (strcmp(cmd, "reset") == 0) { q_count = 0; n_calls = n_send = n_poll = n_err = n_drop = n_trunc = n_store_skip = n_store_pass = n_env = 0; sum_ns = max_ns = 0; return 1; }
    if (strncmp(cmd, "direct|", 7) == 0) { direct = cmd[7] == '1'; logline("direct=%d", direct); return 1; }
    if (strncmp(cmd, "env|", 4) == 0) {    /* reply via environment: no address, no buffer; one value, newest wins */
        size_t n = strnlen(cmd + 4, MSG_MAX + 1);
        if (n > MSG_MAX) { n_drop++; fail("env: payload longer than MSG_MAX"); return 0; }
        n_env++;
        memcpy(env_slot + sizeof ENV_IN, cmd + 4, n + 1);
        return 1;
    }
    if (strncmp(cmd, "dump|", 5) == 0) {   /* P0: log 8 qwords at the address and whether any of them points at the magic */
        unsigned long long a, w[8];
        char *e;
        if (!parse_addr(cmd + 5, &e, &a) || !mem_rw(0, a, w, sizeof w)) { fail("dump: unreadable"); return 0; }
        for (int i = 0; i < 8; i++) {
            unsigned char m[4];
            int hit = w[i] >= 4096 && mem_rw(0, w[i], m, 4) && get32(m) == MP_CHAN_MAGIC;
            logline("dump %llx+%d = %016llx%s", a, i * 8, w[i], hit ? " -> magic" : "");
        }
        return 1;
    }
    if (strncmp(cmd, "ret|", 4) == 0) { ret_false = cmd[4] == '0'; logline("ret_false=%d", ret_false); return 1; }
    fail("unknown command");
    return 0;
}

static int handle_get(const char *cmd) {      /* 1 bit per call */
    if (strcmp(cmd, "ping") == 0) return 1;
    if (strcmp(cmd, "ready") == 0) return q_count > 0;
    if (strcmp(cmd, "memok") == 0) { unsigned char b = 0; return mem_rw(0, (unsigned long long)(uintptr_t)&dummy[0], &b, 1); }
    if (strncmp(cmd, "bit:", 4) == 0) {
        char *e;
        unsigned long long k;
        if (!q_count || !parse_u(cmd + 4, &e, &k) || k >= 8ull * q[q_head].len) return 0;
        return (q[q_head].data[k / 8] >> (k % 8)) & 1;
    }
    fail("unknown get command");
    return 0;
}

static int is_mp(const char *name) { return name && strncmp(name, PREFIX, PREFIX_LEN) == 0; }

/* Forward to the real library; yields NULL (caller returns a safe default) if the symbol is missing. */
#define REAL(fn) ({ static __typeof__(fn) *p_; if (!p_) p_ = (__typeof__(fn) *)dlsym(RTLD_NEXT, #fn); p_; })

/* ---- intercepted functions that carry the channel ---- */

EXPORT bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *name) {
    unsigned long long t0 = now_ns();
    bool r;
    if (is_mp(name)) {
        pthread_mutex_lock(&mu);
        r = handle_set(name + PREFIX_LEN);
        skip_store = 1;
        done("SetAchievement mp", t0);
        pthread_mutex_unlock(&mu);
        return ret_false ? false : r;
    }
    skip_store = 0;
    if (!name) return false;
    if (fake) return true;
    __typeof__(SteamAPI_ISteamUserStats_SetAchievement) *f = REAL(SteamAPI_ISteamUserStats_SetAchievement);
    return f ? f(self, name) : false;
}

EXPORT bool SteamAPI_ISteamUserStats_GetAchievement(Iface self, const char *name, bool *achieved) {
    unsigned long long t0 = now_ns();
    if (is_mp(name)) {
        pthread_mutex_lock(&mu);
        bool r = handle_get(name + PREFIX_LEN);
        done("GetAchievement mp", t0);
        pthread_mutex_unlock(&mu);
        if (achieved) *achieved = r;
        return true;
    }
    if (!name) return false;
    if (fake) { if (achieved) *achieved = false; return true; }
    __typeof__(SteamAPI_ISteamUserStats_GetAchievement) *f = REAL(SteamAPI_ISteamUserStats_GetAchievement);
    return f ? f(self, name, achieved) : false;
}

EXPORT bool SteamAPI_ISteamUserStats_StoreStats(Iface self) {
    pthread_mutex_lock(&mu);
    if (skip_store) n_store_skip++; else n_store_pass++;
    if (n_store_skip + n_store_pass <= LOG_FIRST) logline("StoreStats %s", skip_store ? "after mp (swallowed)" : "passthrough");
    pthread_mutex_unlock(&mu);
    if (skip_store) { skip_store = 0; return true; }
    if (fake) return true;
    __typeof__(SteamAPI_ISteamUserStats_StoreStats) *f = REAL(SteamAPI_ISteamUserStats_StoreStats);
    return f ? f(self) : false;
}

/* ---- pass-through (real) or local answer (fake) for the rest of the 26 imports ---- */

EXPORT int SteamAPI_InitFlat(char *err) {
    int r;
    if (fake) { if (err) err[0] = 0; r = 0; }
    else {
        __typeof__(SteamAPI_InitFlat) *f = REAL(SteamAPI_InitFlat);
        r = f ? f(err) : 1;
        if (!f && err) snprintf(err, 1024, "mp shim: real SteamAPI_InitFlat missing");
    }
    pthread_mutex_lock(&mu);
    logline("SteamAPI_InitFlat -> %d (fake=%d)", r, fake);
    pthread_mutex_unlock(&mu);
    return r;
}

#define PASS_V(ret, name, params, args, fakeval, deflt) \
    EXPORT ret name params { \
        if (fake) return fakeval; \
        __typeof__(name) *f = REAL(name); \
        return f ? f args : (deflt); \
    }
#define PASS_VOID(name, params, args) \
    EXPORT void name params { \
        if (fake) return; \
        __typeof__(name) *f = REAL(name); \
        if (f) f args; \
    }
/* Interface calls: answer locally when self is our dummy (also outside fake mode, should it ever leak). */
#define IFACE(ret, name, params, args, localval, deflt) \
    EXPORT ret name params { \
        if (fake || self == (Iface)dummy) return localval; \
        __typeof__(name) *f = REAL(name); \
        return f ? f args : (deflt); \
    }
#define IFACE_VOID(name, params, args) \
    EXPORT void name params { \
        if (fake || self == (Iface)dummy) return; \
        __typeof__(name) *f = REAL(name); \
        if (f) f args; \
    }

PASS_VOID(SteamAPI_Shutdown, (void), ())
PASS_V(int32_t, SteamAPI_GetHSteamPipe, (void), (), 1, 0)
PASS_VOID(SteamAPI_ManualDispatch_Init, (void), ())
PASS_VOID(SteamAPI_ManualDispatch_RunFrame, (int32_t p), (p))
PASS_V(bool, SteamAPI_ManualDispatch_GetNextCallback, (int32_t p, void *m), (p, m), false, false)
PASS_VOID(SteamAPI_ManualDispatch_FreeLastCallback, (int32_t p), (p))
PASS_V(bool, SteamAPI_ManualDispatch_GetAPICallResult, (int32_t p, uint64_t c, void *d, int s, int e, bool *f_), (p, c, d, s, e, f_), false, false)
PASS_V(Iface, SteamAPI_SteamApps_v009, (void), (), (Iface)dummy, NULL)
PASS_V(Iface, SteamAPI_SteamUserStats_v013, (void), (), (Iface)dummy, NULL)
PASS_V(Iface, SteamAPI_SteamUtils_v010, (void), (), (Iface)dummy, NULL)
PASS_V(Iface, SteamAPI_SteamScreenshots_v003, (void), (), (Iface)dummy, NULL)
PASS_V(int32_t, SteamGameServer_GetHSteamPipe, (void), (), 0, 0)
PASS_VOID(SteamGameServer_Shutdown, (void), ())

IFACE(const char *, SteamAPI_ISteamApps_GetCurrentGameLanguage, (Iface self), (self), "english", "english")
IFACE(bool, SteamAPI_ISteamUserStats_ResetAllStats, (Iface self, bool a), (self, a), true, false)
IFACE(bool, SteamAPI_ISteamUtils_IsSteamInBigPictureMode, (Iface self), (self), false, false)
IFACE(bool, SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck, (Iface self), (self), false, false)
IFACE(bool, SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput, (Iface self, int m, int x, int y, int w, int h), (self, m, x, y, w, h), false, false)
IFACE(uint32_t, SteamAPI_ISteamScreenshots_AddScreenshotToLibrary, (Iface self, const char *a, const char *b, int w, int h), (self, a, b, w, h), 0, 0)
IFACE_VOID(SteamAPI_ISteamScreenshots_HookScreenshots, (Iface self, bool hook), (self, hook))
IFACE(bool, SteamAPI_ISteamNetworkingSockets_CloseConnection, (Iface self, uint32_t c, int r, const char *d, bool l), (self, c, r, d, l), false, false)
IFACE(bool, SteamAPI_ISteamNetworkingSockets_CloseListenSocket, (Iface self, uint32_t s), (self, s), false, false)
