/*
 * libmpgates.so - LAB ONLY, measurement for gates A0.1/A0.2 (docs/v6-gates-2026-12-06.md). Never in a release or Steam start option.
 * Preload between the shim and the lab fake (tools/lab.sh: MISTRIA_LAB_GATES=1):
 *   LD_PRELOAD=libmpshim.so:libmpgates.so[:libmpshim_labfake.so]
 * Logs with wall-clock ms to $XDG_DATA_HOME/FieldsOfMistria/momi_mp/gates.log, only in the game process:
 * - open/open64/openat64/fopen/fopen64/close of files (not /proc, /sys, /dev), so the order against SteamAPI_InitFlat shows;
 * - SteamAPI_InitFlat, SteamAPI_Shutdown, SteamGameServer_Shutdown, exit, _exit, atexit and destructor, sigaction of the game;
 * - a test thread started in the InitFlat hook that sleeps in 100 ms steps and logs once a second how often (and from which
 *   thread) ManualDispatch_RunFrame and ManualDispatch_GetNextCallback were called. Exit must not hang on it.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "flat.h"

#define EXPORT __attribute__((visibility("default")))
#define REAL(fn) ((__typeof__(fn) *)dlsym(RTLD_NEXT, #fn))
#define MAX_FD 4096
#define MAX_OPEN_LINES 4000

static int logfd = -1;
static int open_lines;
static unsigned char zip_fd[MAX_FD];                 /* fd currently refers to a *.zip we logged */
static unsigned long rf_n, gnc_n, gnc_true;
static int rf_tid, gnc_tid;

static void L(const char *fmt, ...) {
    if (logfd < 0) return;
    char b[1200];
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    int n = snprintf(b, sizeof b, "%lld.%06ld tid=%ld main=%d ", (long long)t.tv_sec, t.tv_nsec / 1000, syscall(SYS_gettid),
                     syscall(SYS_gettid) == getpid());
    va_list ap;
    va_start(ap, fmt);
    n += vsnprintf(b + n, sizeof b - n - 1, fmt, ap);
    va_end(ap);
    if (n > (int)sizeof b - 2) n = sizeof b - 2;
    b[n++] = '\n';
    ssize_t r = write(logfd, b, n);   /* O_APPEND, one write per line */
    (void)r;
}

static int boring(const char *p) {
    return !p || !strncmp(p, "/proc", 5) || !strncmp(p, "/sys", 4) || !strncmp(p, "/dev", 4);
}

static void note_open(const char *how, const char *p, int fd) {
    if (logfd < 0 || boring(p)) return;
    size_t n = strlen(p);
    int zip = n > 4 && !strcmp(p + n - 4, ".zip");
    if (fd >= 0 && fd < MAX_FD) zip_fd[fd] = (unsigned char)zip;
    if (zip || __atomic_fetch_add(&open_lines, 1, __ATOMIC_RELAXED) < MAX_OPEN_LINES) L("%s %s -> %d", how, p, fd);
}

static void atexit_hook(void) { L("atexit handler runs runframe=%lu getnext=%lu", rf_n, gnc_n); }

__attribute__((constructor)) static void ctor(void) {
    char p[4096];
    ssize_t n = readlink("/proc/self/exe", p, sizeof p - 1);
    if (n < 16 || memcmp(p + n - 16, "/FieldsOfMistria", 16)) return;
    const char *x = getenv("XDG_DATA_HOME");
    if (!x || !*x) return;
    snprintf(p, sizeof p, "%s/FieldsOfMistria", x);
    mkdir(p, 0755);
    strncat(p, "/momi_mp", sizeof p - strlen(p) - 1);
    mkdir(p, 0755);
    strncat(p, "/gates.log", sizeof p - strlen(p) - 1);
    logfd = (int)syscall(SYS_openat, AT_FDCWD, p, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    L("ctor pid=%d", getpid());
    atexit(atexit_hook);
}

__attribute__((destructor)) static void dtor(void) { L("destructor runs"); }

/* --- files ------------------------------------------------------------------------------------------------------------- */

static mode_t mode_arg(int flags, va_list ap) { return (flags & (O_CREAT | O_TMPFILE)) ? va_arg(ap, mode_t) : 0; }

EXPORT int open(const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    int fd = REAL(open)(p, flags, m);
    note_open("open", p, fd);
    return fd;
}

EXPORT int open64(const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    int fd = REAL(open64)(p, flags, m);
    note_open("open64", p, fd);
    return fd;
}

EXPORT int openat64(int dfd, const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    int fd = REAL(openat64)(dfd, p, flags, m);
    note_open("openat64", p, fd);
    return fd;
}

EXPORT FILE *fopen(const char *p, const char *mode) {
    FILE *f = REAL(fopen)(p, mode);
    note_open("fopen", p, f ? fileno(f) : -1);
    return f;
}

EXPORT FILE *fopen64(const char *p, const char *mode) {
    FILE *f = REAL(fopen64)(p, mode);
    note_open("fopen64", p, f ? fileno(f) : -1);
    return f;
}

EXPORT int close(int fd) {
    if (fd >= 0 && fd < MAX_FD && zip_fd[fd]) { zip_fd[fd] = 0; L("close zip fd %d", fd); }
    return REAL(close)(fd);
}

/* --- exit and signals -------------------------------------------------------------------------------------------------- */

EXPORT void exit(int s) {
    L("exit(%d) called runframe=%lu getnext=%lu", s, rf_n, gnc_n);
    REAL(exit)(s);
    __builtin_unreachable();
}

EXPORT void _exit(int s) {
    L("_exit(%d) called runframe=%lu getnext=%lu", s, rf_n, gnc_n);
    REAL(_exit)(s);
    __builtin_unreachable();
}

EXPORT int sigaction(int sig, const struct sigaction *a, struct sigaction *old) {
    if (a) L("sigaction(%d) handler=%s", sig, a->sa_handler == SIG_DFL ? "default" : a->sa_handler == SIG_IGN ? "ignore" : "own");
    return REAL(sigaction)(sig, a, old);
}

/* --- Steam ------------------------------------------------------------------------------------------------------------- */

static void *test_thread(void *arg) {
    (void)arg;
    unsigned long last_rf = 0, last_gnc = 0, last_true = 0;
    L("test thread started");
    for (unsigned long i = 1;; i++) {
        struct timespec d = {0, 100 * 1000 * 1000};
        nanosleep(&d, NULL);
        if (i % 10) continue;
        unsigned long rf = __atomic_load_n(&rf_n, __ATOMIC_RELAXED), g = __atomic_load_n(&gnc_n, __ATOMIC_RELAXED);
        unsigned long t = __atomic_load_n(&gnc_true, __ATOMIC_RELAXED);
        L("hb %lu s runframe/s=%lu getnext/s=%lu got/s=%lu runframe_tid=%d getnext_tid=%d", i / 10, rf - last_rf, g - last_gnc,
          t - last_true, rf_tid, gnc_tid);
        last_rf = rf; last_gnc = g; last_true = t;
    }
    return NULL;
}

EXPORT int SteamAPI_InitFlat(char *err) {
    L("SteamAPI_InitFlat enter");
    int r = REAL(SteamAPI_InitFlat)(err);
    L("SteamAPI_InitFlat -> %d", r);
    pthread_t t;
    if (logfd >= 0 && pthread_create(&t, NULL, test_thread, NULL) == 0) pthread_detach(t);
    return r;
}

EXPORT void SteamAPI_Shutdown(void) {
    L("SteamAPI_Shutdown enter runframe=%lu getnext=%lu", rf_n, gnc_n);
    REAL(SteamAPI_Shutdown)();
    L("SteamAPI_Shutdown done");
}

EXPORT void SteamGameServer_Shutdown(void) {
    L("SteamGameServer_Shutdown");
    REAL(SteamGameServer_Shutdown)();
}

EXPORT void SteamAPI_ManualDispatch_RunFrame(int32_t pipe) {
    if (!rf_tid) rf_tid = (int)syscall(SYS_gettid);
    __atomic_fetch_add(&rf_n, 1, __ATOMIC_RELAXED);
    REAL(SteamAPI_ManualDispatch_RunFrame)(pipe);
}

EXPORT bool SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg) {
    if (!gnc_tid) gnc_tid = (int)syscall(SYS_gettid);
    __atomic_fetch_add(&gnc_n, 1, __ATOMIC_RELAXED);
    bool r = REAL(SteamAPI_ManualDispatch_GetNextCallback)(pipe, msg);
    if (r) __atomic_fetch_add(&gnc_true, 1, __ATOMIC_RELAXED);
    return r;
}
