/*
 * libmpshim.so - LD_PRELOAD shim for the in-process channel (docs/PLAN-V6-NETCODE.md sections 3 and 5). Started as the P0 spike.
 *
 * Hooks two Steam flat-API functions, everything else resolves to the real libsteam_api.so untouched:
 * - SteamAPI_ISteamUserStats_SetAchievement: names starting with "mp|" go to ../common/channel.c (protocol in channel.h) and
 *   the hook returns false, so the game sends no StoreStats; other names are forwarded (dlsym RTLD_NEXT).
 * - SteamAPI_InitFlat: forwarded; in the game process the shim then writes momi_mp/shim_state ("loaded|inactive pid=<p> init=<r>",
 *   r = the real result, 0 = Steam up), so the mod can tell "shim missing" (no file) from "Steam not running" (init != 0).
 *
 * Lazy init: the constructor does nothing. LD_PRELOAD reaches the whole Steam launch chain, so the env slot, the crash marker and
 * the log come to life only on the first mp| call, and only if /proc/self/exe ends in /FieldsOfMistria. The slot is put into the
 * environment once (putenv of a static "MOMI_MP_IN=..." buffer) and then only rewritten in place; GML reads it with
 * environment_get_variable. Crash marker: momi_mp/shim.starting is created at lazy init and removed after the first echo; found at
 * start, the shim stays a pure pass-through (reset: make shim-reset). Data dir: $XDG_DATA_HOME or ~/.local/share, then
 * FieldsOfMistria/momi_mp. Nothing here ever aborts or exits.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "flat.h"
#include "../common/channel.h"

#define EXPORT __attribute__((visibility("default")))
#define ENV_IN "MOMI_MP_IN"
#define GAME_EXE "/FieldsOfMistria"

static char env_slot[sizeof ENV_IN + MP_CHAN_SLOT_MAX + 1];   /* "MOMI_MP_IN=" + slot; environ keeps this pointer */
static pthread_once_t once = PTHREAD_ONCE_INIT;
static pthread_mutex_t log_mu = PTHREAD_MUTEX_INITIALIZER;
static int active, marker_pending;
static char dir[512];                                         /* momi_mp, empty if unknown */

#define REAL(fn) ((__typeof__(fn) *)dlsym(RTLD_NEXT, #fn))

static int is_game(void) {
    char p[4096];
    ssize_t n = readlink("/proc/self/exe", p, sizeof p - 1);
    size_t g = sizeof GAME_EXE - 1;
    return n >= (ssize_t)g && memcmp(p + n - g, GAME_EXE, g) == 0;
}

static void find_dir(void) {                  /* creates FieldsOfMistria/momi_mp if needed, like the mod would */
    const char *x = getenv("XDG_DATA_HOME"), *h = getenv("HOME");
    char base[400];
    if (x && *x) snprintf(base, sizeof base, "%s/FieldsOfMistria", x);
    else if (h && *h) snprintf(base, sizeof base, "%s/.local/share/FieldsOfMistria", h);
    else return;
    snprintf(dir, sizeof dir, "%s/momi_mp", base);
    mkdir(base, 0755); mkdir(dir, 0755);
}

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

EXPORT const char *mp_shim_version(void) { return "mp-shim 2"; }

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
    active = 1;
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
    __typeof__(SteamAPI_ISteamUserStats_SetAchievement) *f = REAL(SteamAPI_ISteamUserStats_SetAchievement);
    return f ? f(self, name) : false;
}

EXPORT int SteamAPI_InitFlat(char *err) {
    __typeof__(SteamAPI_InitFlat) *f = REAL(SteamAPI_InitFlat);
    int r = f ? f(err) : 1;
    if (!f && err) snprintf(err, 1024, "mp shim: real SteamAPI_InitFlat missing");
    if (is_game()) {
        char s[96];
        find_dir();
        snprintf(s, sizeof s, "%s pid=%d init=%d\n", file_there("shim.starting") ? "inactive" : "loaded", (int)getpid(), r);
        write_file("shim_state", s);
        logline("SteamAPI_InitFlat -> %d", r);
    }
    return r;
}
