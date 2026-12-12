/*
 * libmpshim.so - LD_PRELOAD loader of the in-process net part (docs/PLAN-V6-NETCODE.md sections 3 and 5, docs/PLAN-V6-INPROCESS.md
 * 1.1 to 1.4). Started as the P0 spike. Everything the game imports from Steam resolves to the real libsteam_api.so untouched, except
 * four functions:
 * - SteamAPI_ISteamUserStats_SetAchievement: names starting with "mp|" go to ../common/channel.c (protocol in channel.h) and
 *   the hook returns false, so the game sends no StoreStats; other names are forwarded (dlsym RTLD_NEXT).
 * - SteamAPI_InitFlat: forwarded; in the game process the shim then writes momi_mp/shim_state ("loaded|inactive pid=<p> init=<r>
 *   net=<n> [netv=<version>]", r = the real result, 0 = Steam up, n = loading while the load thread works, then none, up, rollback,
 *   inactive, abi_mismatch or load_failed), so the mod can tell "shim missing" (no file) from "Steam not running" (init != 0), and
 *   starts the load thread (net_main). The load thread reads momi_mp/net/current, loads momi_mp/net/mpnet-<version>.so and calls
 *   mpnet_start (mpnet.h); never in a constructor, never outside the game, never when too many early starts ended unclean.
 * - SteamAPI_ManualDispatch_GetNextCallback: the real call first, then callbacks 1251, 1252 and 337 are copied (at most
 *   MPNET_CB_DATA_MAX bytes) into a ring of 16 slots under its own mutex, held for one memcpy. Full: dropped and counted, never waited for.
 * - SteamAPI_Shutdown: state loading -> starting -> up -> stopping (atomic) keeps mpnet_start from running after a Shutdown and
 *   mpnet_stop from overlapping it; waits at most 500 ms for the net thread (it stops its transport and closes every Steam session),
 *   sets steam_dead (no new Steam call of another thread starts), takes steam_mu for at most 200 ms (a call in flight ends), runs
 *   Steam's callbacks for about 1 s if the net part ran (Steam's networking thread finishes the closes; a partner's new session
 *   request is closed) and only then calls the real Shutdown. No lock within 200 ms: a call may still be in flight, so the real
 *   Shutdown is left out (S23a A0.4: an overlapping call crashes in steamclient.so); the process ends anyway.
 * No destructor, no atexit, no dlclose, no join: the process may end with any thread alive.
 *
 * Crash marker net.running ("<version> <strikes>"): written before the library is opened, removed after a clean mpnet_stop or after
 * MP_NET_STABLE_S seconds up. One found at start is an unclean end: the first one of a version that is not net/last_good (the
 * version that once ran cleanly) puts net/current back to last_good (net=rollback); the second in a row leaves the net part off
 * (net=inactive, the game runs solo) until `make shim-reset`. The same switch back happens when a new version cannot be loaded,
 * is refused by mpnet_start with MP_E_ABI or fails to start.
 *
 * The mp| channel: lazy init, the constructor does nothing. LD_PRELOAD reaches the whole Steam launch chain, so the env slot, the crash
 * marker and the log come to life only on the first mp| call, and only if /proc/self/exe ends in /FieldsOfMistria. The slot is put into the
 * environment once (putenv of a static "MOMI_MP_IN=..." buffer) and then only rewritten in place; GML reads it with
 * environment_get_variable. Crash marker: momi_mp/shim.starting is created at lazy init and removed after the first echo; found at
 * start, the channel stays a pure pass-through (reset: make shim-reset). Data dir: $XDG_DATA_HOME or ~/.local/share, then
 * FieldsOfMistria/momi_mp. Nothing here ever aborts or exits.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <spawn.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "flat.h"
#include "../common/channel.h"
#include "../net/mpnet.h"

extern char **environ;

#ifndef MP_NET_STABLE_S
#define MP_NET_STABLE_S 120                                   /* seconds up after which a start counts as clean (plan 1.4) */
#endif
#define MP_NET_STRIKES  2                                     /* early unclean ends in a row that switch the net part off */
#define STOP_MS         500                                   /* Shutdown hook: longest wait for the net thread (plan 1.3) */
#define STEAM_LOCK_MS   200                                   /* longest wait for steam_mu, hook and steam_enter alike */
#define DRAIN_MS        1000                                  /* Shutdown hook: Steam callbacks after the sessions were closed */
#define DRAIN_STEP_MS   20
#define VER_MAX         64
#define RING_SLOTS      MPNET_CB_RING_SLOTS

#define EXPORT __attribute__((visibility("default")))
#define ENV_IN "MOMI_MP_IN"
#define GAME_EXE "/FieldsOfMistria"

static char env_slot[sizeof ENV_IN + MP_CHAN_SLOT_MAX + 1];   /* "MOMI_MP_IN=" + slot; environ keeps this pointer */
static pthread_once_t once = PTHREAD_ONCE_INIT;
static pthread_mutex_t log_mu = PTHREAD_MUTEX_INITIALIZER;
static int active, marker_pending;
static char dir[512];                                         /* momi_mp, empty if unknown */

#define REAL(fn) ((__typeof__(fn) *)dlsym(RTLD_NEXT, #fn))
/* dlsym waits for the loader lock that dlopen of the net part holds: the hooks must not call it while that thread loads. InitFlat
 * resolves all three before the thread exists; the hooks only fall back to dlsym if they run before InitFlat. */
static void *real_set, *real_next, *real_shut;
static void *real_pipe, *real_run, *real_free, *real_msgs, *real_close;   /* the Shutdown hook's drain, resolved by InitFlat too */
#define REAL_ONCE(fn, slot) ({ void *f_ = __atomic_load_n(&slot, __ATOMIC_ACQUIRE); \
    if (!f_) { f_ = (void *)REAL(fn); __atomic_store_n(&slot, f_, __ATOMIC_RELEASE); } (__typeof__(fn) *)f_; })

static int is_game(void) {
    char p[4096];
    ssize_t n = readlink("/proc/self/exe", p, sizeof p - 1);
    size_t g = sizeof GAME_EXE - 1;
    return n >= (ssize_t)g && memcmp(p + n - g, GAME_EXE, g) == 0;
}

static pthread_once_t dir_once = PTHREAD_ONCE_INIT;
static void find_dir_once(void) {             /* creates FieldsOfMistria/momi_mp if needed, like the mod would */
    const char *x = getenv("XDG_DATA_HOME"), *h = getenv("HOME");
    char base[400];
    if (x && *x) snprintf(base, sizeof base, "%s/FieldsOfMistria", x);
    else if (h && *h) snprintf(base, sizeof base, "%s/.local/share/FieldsOfMistria", h);
    else return;
    snprintf(dir, sizeof dir, "%s/momi_mp", base);
    mkdir(base, 0755); mkdir(dir, 0755);
}
/* dir is host.data_dir and read by the load and net threads: written exactly once, before any of them exists (mpnet.h: unchanged) */
static void find_dir(void) { pthread_once(&dir_once, find_dir_once); }

static void path_of(char *out, size_t cap, const char *name) { snprintf(out, cap, "%s/%s", dir, name); }

static void write_file(const char *name, const char *text) {
    char p[600];
    if (!*dir) return;
    path_of(p, sizeof p, name);
    int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return;
    ssize_t r = write(fd, text, strlen(text));
    (void)r;
    close(fd);
}

static int file_there(const char *name) {
    char p[600];
    if (!*dir) return 0;
    path_of(p, sizeof p, name);
    return access(p, F_OK) == 0;
}

static void logline(const char *fmt, ...) {
    char p[600], line[512];
    if (!*dir) return;
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    path_of(p, sizeof p, "shim.log");
    pthread_mutex_lock(&log_mu);
    FILE *f = fopen(p, "ae");
    if (f) { fprintf(f, "[pid %d] %s\n", (int)getpid(), line); fclose(f); }
    pthread_mutex_unlock(&log_mu);
}

static int debug_terminal_started;
static int start_log_terminal(const char *term, char *const argv[]) {
    pid_t pid;
    return posix_spawnp(&pid, term, NULL, NULL, argv, environ) == 0;
}
static void debug_log_terminal(void) {
    if (__atomic_exchange_n(&debug_terminal_started, 1, __ATOMIC_ACQ_REL) || !file_there("debug_console") || !*dir) return;
    char game[512], shim[600], mod[700];
    size_t n = strlen(dir);
    if (n < 8 || strcmp(dir + n - 8, "/momi_mp") != 0) return;
    memcpy(game, dir, n - 8); game[n - 8] = 0;
    path_of(shim, sizeof shim, "shim.log");
    snprintf(mod, sizeof mod, "%s/mod_data/mistria_together/logs/mistria_together.log", game);
    char *ptyxis[] = { "ptyxis", "--", "tail", "-n", "40", "-F", "--", shim, mod, NULL };
    char *gnome[] = { "gnome-terminal", "--wait", "--", "tail", "-n", "40", "-F", "--", shim, mod, NULL };
    char *konsole[] = { "konsole", "--title", "Mistria Together beta logs", "-e", "tail", "-n", "40", "-F", "--", shim, mod, NULL };
    char *xterm[] = { "xterm", "-T", "Mistria Together beta logs", "-e", "tail", "-n", "40", "-F", "--", shim, mod, NULL };
    if (start_log_terminal("ptyxis", ptyxis) || start_log_terminal("gnome-terminal", gnome) ||
        start_log_terminal("konsole", konsole) || start_log_terminal("xterm", xterm)) {
        logline("debug log terminal opened");
    } else {
        logline("debug log terminal unavailable; see shim.log and mod_data/mistria_together/logs/mistria_together.log");
    }
}

EXPORT const char *mp_shim_version(void) { return "mp-shim 3"; }

/* First mp| call in this process. Stays inactive (pure pass-through) outside the game, with a crash marker, or if the slot
 * self-test fails. */
static void lazy_init(void) {
    if (!is_game()) return;
    find_dir();
    if (file_there("shim.starting")) { logline("inactive: crash marker shim.starting found (make shim-reset)"); return; }
    write_file("shim.starting", "");
    memcpy(env_slot, ENV_IN "=", sizeof ENV_IN);
    mp_chan_init(env_slot + sizeof ENV_IN, NULL);
    if (putenv(env_slot) != 0 || getenv(ENV_IN) != env_slot + sizeof ENV_IN) {   /* self-test: our buffer is the live value */
        logline("inactive: env slot self-test failed");
        char p[600]; path_of(p, sizeof p, "shim.starting"); unlink(p);
        return;
    }
    marker_pending = 1;
    __atomic_store_n(&active, 1, __ATOMIC_RELEASE);   /* read by the net thread (h_chan_take) */
    logline("active %s", mp_shim_version());
}

EXPORT bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *name) {
    if (!name) return false;
    if (name[0] == 'm' && name[1] == 'p' && name[2] == '|') {
        pthread_once(&once, lazy_init);
        if (active) {
            mp_chan_set(name);
            if (strncmp(name, "mp|io|!echo ", 12) == 0 && __atomic_exchange_n(&marker_pending, 0, __ATOMIC_ACQ_REL)) {
                char p[600]; path_of(p, sizeof p, "shim.starting"); unlink(p);
                logline("first echo, crash marker removed");
            }
            return false;
        }
    }
    __typeof__(SteamAPI_ISteamUserStats_SetAchievement) *f = REAL_ONCE(SteamAPI_ISteamUserStats_SetAchievement, real_set);
    return f ? f(self, name) : false;
}

/* ---- net part: shared state ---- */
enum { N_OFF, N_LOADING, N_STARTING, N_UP, N_STOPPING };     /* net_state; only ever moves forward, except STARTING -> LOADING between two tries */
enum { S_NONE, S_RUNNING, S_OK, S_FAILED };                  /* result of mpnet_start */
static int net_state, start_res, ring_on, steam_dead, net_spawned, proven;
static mpnet_stop_fn net_stop;
static const char *state_word = "loaded";
static int init_result = 1;
static char netv[VER_MAX];                                   /* version in use, set before start_res becomes S_OK */
static mp_host host;

static pthread_mutex_t ring_mu = PTHREAD_MUTEX_INITIALIZER;
static mpnet_cb ring[RING_SLOTS];
static uint32_t ring_head, ring_n, ring_dropped;
static pthread_mutex_t steam_mu = PTHREAD_ERRORCHECK_MUTEX_INITIALIZER_NP;   /* a nested enter or a stray leave fails instead of hanging */

#define LOAD(v) __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define STORE(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)
static int cas(int *v, int from, int to) { return __atomic_compare_exchange_n(v, &from, to, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE); }
static void sleep_ms(long ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); }

static void write_atomic(const char *name, const char *text) {   /* readers see the old or the new file, never half of one */
    char tmp[620], to[600];
    if (!*dir) return;
    path_of(to, sizeof to, name);
    snprintf(tmp, sizeof tmp, "%s.tmp", to);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return;
    ssize_t r = write(fd, text, strlen(text));
    close(fd);
    if (r < 0 || rename(tmp, to) != 0) unlink(tmp);
}

static int read_line(const char *name, char *out, size_t cap) {   /* first line without its newline, -1 if the file is not there */
    char p[600], b[160];
    if (!*dir) return -1;
    path_of(p, sizeof p, name);
    int fd = open(p, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return -1;
    ssize_t n = read(fd, b, sizeof b - 1);
    close(fd);
    if (n < 0) return -1;
    b[n] = 0;
    b[strcspn(b, "\r\n")] = 0;
    if (strlen(b) >= cap) return -1;
    strcpy(out, b);
    return (int)strlen(out);
}

static int valid_ver(const char *v) {                        /* a file name part, never a path: [A-Za-z0-9][A-Za-z0-9._-]* */
    size_t n = strlen(v);
    if (n == 0 || n >= VER_MAX || !strchr("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz", v[0])) return 0;
    for (size_t i = 1; i < n; i++)
        if (!strchr("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz._-", v[i])) return 0;
    return 1;
}

static void write_state(const char *net) {
    char s[192];
    snprintf(s, sizeof s, "%s pid=%d init=%d net=%s%s%s\n", state_word, (int)getpid(), init_result, net, *netv ? " netv=" : "", netv);
    write_atomic("shim_state", s);
}

static void marker_clear(void) { char p[600]; path_of(p, sizeof p, "net.running"); unlink(p); }

/* A start that ended cleanly or stayed up long enough: no marker, and this version is the one to go back to. Once. */
static void net_proven(void) {
    if (__atomic_exchange_n(&proven, 1, __ATOMIC_ACQ_REL)) return;
    marker_clear();
    char line[VER_MAX + 2];
    snprintf(line, sizeof line, "%s\n", netv);
    write_atomic("net/last_good", line);
}

/* ---- net part: what mpnet_start gets ---- */
static void *h_steam_sym(void *ctx, const char *name) {
    (void)ctx;
    if (!name || strnlen(name, 128) >= 128 || strncmp(name, "SteamAPI_", 9) != 0 || !name[9]) return NULL;
    if (!strcmp(name, "SteamAPI_InitFlat") || !strcmp(name, "SteamAPI_Shutdown") || !strncmp(name, "SteamAPI_ManualDispatch_", 24))
        return NULL;                                         /* the game's own (plan 1.2) */
    void *sym = dlsym(RTLD_NEXT, name);                      /* RTLD_NEXT is judged by the caller's address: no tail call here, or it is the net part's */
    __asm__ volatile("" : "+r"(sym));
    return sym;
}

static int h_steam_enter(void *ctx) {
    (void)ctx;
    for (int waited = 0; !LOAD(steam_dead); waited += 50) {
        struct timespec t;
        clock_gettime(CLOCK_MONOTONIC, &t);
        t.tv_nsec += 50 * 1000000L;
        if (t.tv_nsec >= 1000000000L) { t.tv_sec++; t.tv_nsec -= 1000000000L; }
        int r = pthread_mutex_clocklock(&steam_mu, CLOCK_MONOTONIC, &t);
        if (r == 0) {
            if (!LOAD(steam_dead)) return 1;
            pthread_mutex_unlock(&steam_mu);
            break;
        }
        if (r != ETIMEDOUT || waited + 50 >= STEAM_LOCK_MS) { STORE(steam_dead, 1); break; }   /* holder dead or stuck: Steam is gone */
    }
    return 0;
}
static void h_steam_leave(void *ctx) { (void)ctx; pthread_mutex_unlock(&steam_mu); }

static int h_cb_take(void *ctx, mpnet_cb *out) {
    (void)ctx;
    if (!out) return 0;
    pthread_mutex_lock(&ring_mu);
    if (!ring_n) { pthread_mutex_unlock(&ring_mu); return 0; }
    *out = ring[ring_head];
    out->dropped = ring_dropped;
    memset(&ring[ring_head], 0, sizeof ring[ring_head]);   /* a join text carries the host's token */
    ring_head = (ring_head + 1) % RING_SLOTS;
    ring_n--;
    pthread_mutex_unlock(&ring_mu);
    return 1;
}

static void h_log(void *ctx, int level, const char *line) { (void)ctx; logline("net[%d] %s", level, line); }

/* the memory channel to the mod, as in ../shim-windows: it exists from the mod's first mp| call on (lazy_init); before that nothing
 * comes and nothing is taken. The net part also looks at the files and follows the mod there (S16b, net/chan_dual.h). */
static int h_chan_take(void *ctx, uint8_t *dst, uint32_t cap) { (void)ctx; return LOAD(active) ? mp_chan_take_out(dst, cap) : 0; }
static int h_chan_put(void *ctx, const uint8_t *src, uint32_t len) { (void)ctx; return LOAD(active) ? mp_chan_put_in(src, len) : -1; }

/* CallbackMsg_t of ManualDispatch (SteamFlat.cs): the user, the callback id, the bytes and their number */
struct cbmsg { int32_t user, id; const void *param; int32_t size; };

static void ring_push(const struct cbmsg *m) {
    uint32_t n = m->param && m->size > 0 ? ((uint32_t)m->size > MPNET_CB_DATA_MAX ? MPNET_CB_DATA_MAX : (uint32_t)m->size) : 0;
    pthread_mutex_lock(&ring_mu);
    if (ring_n == RING_SLOTS) { ring_dropped++; pthread_mutex_unlock(&ring_mu); return; }
    mpnet_cb *c = &ring[(ring_head + ring_n++) % RING_SLOTS];
    c->id = m->id;
    c->len = n;
    if (n) memcpy(c->data, m->param, n);
    pthread_mutex_unlock(&ring_mu);
}

/* ---- net part: the load thread ---- */
#define TRY_ABORT 1                                          /* a Shutdown came first: nothing was started */

/* One try with one version. 0 = the net part is up, TRY_ABORT, or a negative mp_err.h code (nothing runs, no marker). */
static int try_version(const char *ver, int strikes) {
    char p[620], mk[VER_MAX + 16];
    struct stat st;
    if (!valid_ver(ver)) { logline("net: refused version name"); return MP_E_ARG; }
    snprintf(p, sizeof p, "%s/net/mpnet-%s.so", dir, ver);
    if (lstat(p, &st) != 0 || !S_ISREG(st.st_mode)) { logline("net: no regular file for version %s", ver); return MP_E_IO; }
    if (st.st_uid != geteuid() || (st.st_mode & (S_IWGRP | S_IWOTH))) { logline("net: %s is not ours or writable by others", ver); return MP_E_AUTH; }
    snprintf(mk, sizeof mk, "%s %d\n", ver, strikes);
    write_atomic("net.running", mk);                         /* before the library is opened: its constructor may kill the game */
    void *lib = dlopen(p, RTLD_NOW | RTLD_LOCAL);
    mpnet_start_fn start = lib ? (mpnet_start_fn)dlsym(lib, MPNET_START_NAME) : NULL;
    mpnet_stop_fn stop = lib ? (mpnet_stop_fn)dlsym(lib, MPNET_STOP_NAME) : NULL;
    if (!start || !stop) { logline("net: cannot use version %s: %s", ver, dlerror()); marker_clear(); return MP_E_IO; }
    net_stop = stop;                                         /* before STARTING: a Shutdown that sees STARTING waits on S_RUNNING and stops */
    STORE(start_res, S_RUNNING);
    if (!cas(&net_state, N_LOADING, N_STARTING)) { STORE(start_res, S_NONE); marker_clear(); return TRY_ABORT; }
    int rc = start(&host);
    if (rc != MP_OK) {
        logline("net: mpnet_start of %s: %s", ver, mp_err_name(rc));
        STORE(start_res, S_FAILED);
        marker_clear();
        return cas(&net_state, N_STARTING, N_LOADING) ? rc : TRY_ABORT;
    }
    snprintf(netv, sizeof netv, "%s", ver);
    STORE(start_res, S_OK);                                  /* a Shutdown waiting for this stops the net part now */
    return cas(&net_state, N_STARTING, N_UP) ? MP_OK : TRY_ABORT;
}

static int switch_to(const char *ver, char *cur) {           /* net/current := ver, atomically */
    char line[VER_MAX + 2];
    snprintf(line, sizeof line, "%s\n", ver);
    write_atomic("net/current", line);
    logline("net: back to version %s", ver);
    snprintf(cur, VER_MAX, "%s", ver);
    return 1;
}

static void *net_main(void *arg) {
    char cur[VER_MAX], good[VER_MAX] = "", prev[VER_MAX] = "";
    int strikes = 0, rolled = 0, have_prev;
    const char *status = "load_failed";
    (void)arg;
    if (dir[0] != '/' || strlen(dir) > MPNET_DATA_DIR_MAX) goto done;
    if (read_line("net/current", cur, sizeof cur) < 0) { status = "none"; goto done; }   /* nothing installed: the Relay path */
    if (read_line("net/last_good", good, sizeof good) < 0 || !valid_ver(good)) good[0] = 0;
    char mk[VER_MAX + 16];
    if ((have_prev = read_line("net.running", mk, sizeof mk) >= 0)) {   /* the last start did not end cleanly */
        char *sp = strchr(mk, ' ');                          /* no sscanf: with _GNU_SOURCE it links __isoc23_sscanf, glibc 2.38 */
        int n = 0;
        for (const char *c = sp ? sp + 1 : ""; *c >= '0' && *c <= '9' && n < 1000; c++) n = n * 10 + (*c - '0');   /* no atoi: it links __isoc23_strtol */
        if (sp) *sp = 0;
        if (strlen(mk) < sizeof prev) strcpy(prev, mk);   /* longer: no valid version, prev stays empty */
        strikes = (n > 0 ? n : 0) + 1;
        if (good[0] && !strcmp(prev, cur) && strcmp(cur, good)) { switch_to(good, cur); rolled = 1; strikes = 0; }
        if (strikes >= MP_NET_STRIKES) { logline("net: inactive after %d early ends in a row (make shim-reset)", strikes); status = "inactive"; goto done; }   /* the marker stays until make shim-reset */
    }
    for (int attempt = 0; attempt < 2; attempt++) {
        int r = try_version(cur, strikes);
        if (r == TRY_ABORT) return NULL;                     /* the game is shutting down */
        if (r == MP_OK) { status = rolled ? "rollback" : "up"; break; }
        status = r == MP_E_ABI ? "abi_mismatch" : "load_failed";
        if (rolled || !good[0] || !strcmp(cur, good)) break;
        switch_to(good, cur); rolled = 1; strikes = 0;       /* a new version that does not load: back to the one that did */
    }
done:
    if (strcmp(status, "up") && strcmp(status, "rollback")) { cas(&net_state, N_LOADING, N_OFF); STORE(ring_on, 0); write_state(status); return NULL; }
    write_state(status);
    for (int i = 0; i < MP_NET_STABLE_S * 10 && LOAD(net_state) == N_UP; i++) sleep_ms(100);
    if (LOAD(net_state) == N_UP) net_proven();
    return NULL;
}

static void net_spawn(void) {                                /* InitFlat hook, game process only */
    pthread_t th;
    sigset_t all, old;
    if (__atomic_exchange_n(&net_spawned, 1, __ATOMIC_ACQ_REL)) return;
    memset(&host, 0, sizeof host);
    host.abi = MPNET_ABI; host.ctx = &host; host.steam_init = init_result; host.steam_sym = h_steam_sym;
    host.steam_enter = h_steam_enter; host.steam_leave = h_steam_leave; host.cb_take = h_cb_take;
    host.log = (mp_log){ h_log, NULL, MP_LOG_INFO }; host.data_dir = dir;
    host.chan_take = h_chan_take; host.chan_put = h_chan_put; host.chan_msg_max = MP_CHAN_MSG_MAX;
    STORE(steam_dead, init_result != 0);
    STORE(net_state, N_LOADING);
    STORE(ring_on, 1);
    sigfillset(&all);
    pthread_sigmask(SIG_BLOCK, &all, &old);                  /* the game's signal handlers never run on our thread */
    int r = pthread_create(&th, NULL, net_main, NULL);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    if (r != 0) { STORE(net_state, N_OFF); write_state("load_failed"); return; }
    pthread_detach(th);
}

/* ---- hooks ---- */
EXPORT bool SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg) {
    bool (*f)(int32_t, void *) = REAL_ONCE(SteamAPI_ManualDispatch_GetNextCallback, real_next);
    if (!f) return false;
    bool r = f(pipe, msg);
    if (r && msg && LOAD(ring_on)) {
        const struct cbmsg *m = msg;
        if (m->id == MPNET_CB_SESSION_REQUEST || m->id == MPNET_CB_SESSION_FAILED || m->id == MPNET_CB_JOIN_REQUESTED) ring_push(m);
    }
    return r;
}

/* The game thread in the Shutdown hook, holding steam_mu: about 1 s of Steam's callbacks (SteamworksApi.CloseSessions of the relay).
 * A session request in that time is closed: a pending request is a session too when Steam is let go of. */
static void drain_steam(void) {
    int32_t (*pipe_f)(void) = real_pipe;
    void (*run)(int32_t) = real_run, (*free_f)(int32_t) = real_free;
    bool (*next)(int32_t, void *) = real_next;
    Iface (*msgs_f)(void) = real_msgs;
    bool (*close_f)(Iface, const void *) = real_close;
    if (!pipe_f || !run || !free_f || !next) { logline("net: Steam lacks a dispatch function, no callbacks before Shutdown"); return; }
    int32_t pipe = pipe_f();
    Iface msgs = NULL;                                       /* asked for only when a request comes (lab: no Steam behind it) */
    struct timespec t0, t;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (;;) {
        run(pipe);
        struct cbmsg m;
        for (int k = 0; k < 256 && next(pipe, &m); k++) {
            if (m.id == MPNET_CB_SESSION_REQUEST && m.param && m.size >= 136 && msgs_f && close_f && (msgs || (msgs = msgs_f())))
                close_f(msgs, m.param);
            free_f(pipe);
        }
        clock_gettime(CLOCK_MONOTONIC, &t);
        if ((t.tv_sec - t0.tv_sec) * 1000 + (t.tv_nsec - t0.tv_nsec) / 1000000 >= DRAIN_MS) return;
        sleep_ms(DRAIN_STEP_MS);
    }
}

EXPORT void SteamAPI_Shutdown(void) {
    int prev = __atomic_exchange_n(&net_state, N_STOPPING, __ATOMIC_ACQ_REL);   /* from now on no mpnet_start begins */
    __typeof__(SteamAPI_Shutdown) *f = REAL_ONCE(SteamAPI_Shutdown, real_shut);
    if (prev != N_OFF && prev != N_STOPPING) {
        long waited = 0;
        while (prev == N_STARTING && LOAD(start_res) == S_RUNNING && waited < STOP_MS) { sleep_ms(1); waited++; }   /* never overlap start */
        int ran = LOAD(start_res) == S_OK;
        if (ran) {
            if (net_stop((uint32_t)(STOP_MS - waited)) == MP_OK) net_proven();   /* TIMEOUT: the marker stays, nothing more to wait for */
            else {                                           /* its sessions may still be open: never shut Steam down under them */
                STORE(steam_dead, 1);
                logline("net: mpnet_stop did not finish in time, real Shutdown skipped");
                return;
            }
        }
        STORE(steam_dead, 1);                                /* first: no Steam call of another thread begins from now on */
        int got = 0;
        for (int t = 0; t < STEAM_LOCK_MS && !got; t += 10) {   /* then the one in flight ends; its holder may be dead (plan 1.3) */
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            ts.tv_nsec += 10 * 1000000L;
            if (ts.tv_nsec >= 1000000000L) { ts.tv_sec++; ts.tv_nsec -= 1000000000L; }
            got = pthread_mutex_clocklock(&steam_mu, CLOCK_MONOTONIC, &ts) == 0;
        }
        if (!got) { logline("net: steam_mu not free after %d ms, real Shutdown skipped", STEAM_LOCK_MS); return; }
        if (ran && init_result == 0) drain_steam();
        if (f) f();
        pthread_mutex_unlock(&steam_mu);
        return;
    }
    if (prev != N_STOPPING && f) f();   /* a second Shutdown never reaches Steam: the first may still drain, or skipped it on purpose */
}

EXPORT int SteamAPI_InitFlat(char *err) {
    __typeof__(SteamAPI_InitFlat) *f = REAL(SteamAPI_InitFlat);
    int r = f ? f(err) : 1;
    if (!f && err) snprintf(err, 1024, "mp shim: real SteamAPI_InitFlat missing");
    if (is_game() && !LOAD(net_spawned)) {                   /* a second InitFlat changes nothing */
        REAL_ONCE(SteamAPI_ManualDispatch_GetNextCallback, real_next); REAL_ONCE(SteamAPI_Shutdown, real_shut);
        REAL_ONCE(SteamAPI_ISteamUserStats_SetAchievement, real_set);
        REAL_ONCE(SteamAPI_GetHSteamPipe, real_pipe); REAL_ONCE(SteamAPI_ManualDispatch_RunFrame, real_run);
        REAL_ONCE(SteamAPI_ManualDispatch_FreeLastCallback, real_free);
        real_msgs = dlsym(RTLD_NEXT, "SteamAPI_SteamNetworkingMessages_SteamAPI_v002");
        real_close = dlsym(RTLD_NEXT, "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser");
        find_dir();
        state_word = file_there("shim.starting") ? "inactive" : "loaded";
        init_result = r;
        write_state("loading");
        logline("SteamAPI_InitFlat -> %d", r);
        debug_log_terminal();
        net_spawn();
    }
    return r;
}
