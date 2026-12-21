/*
 * libmpnet_fake.so - TEST DOUBLE of the net part (../net/mpnet.h), only for harness.c. Never shipped. The only game-side use is the lab's "empty net part" (libmpnet_empty.so, no FAKENET_* set).
 * It exports mpnet_start / mpnet_stop like the real one and records what the loader did to it:
 *   <data_dir>/fakenet.log      one line per event: "start <file> pid=<p>", "stop <file> enter=<0|1>", "overlap"
 *   fakenet_*()                 accessors for harness.c (the library is opened RTLD_LOCAL by the loader; the harness finds it
 *                               again with dlopen(RTLD_NOLOAD))
 * Behaviour comes from the environment of the process, so one file can play every version:
 *   FAKENET_BAD=<mode>@<substring>   mode abi (mpnet_start answers MP_E_ABI), err (MP_E_FULL), hang (mpnet_stop never ends)
 *                                    for the copy whose file name contains <substring>
 *   FAKENET_LOAD_DELAY_MS            sleep in the constructor (the loader stays in "loading")
 *   FAKENET_START_DELAY_MS           sleep inside mpnet_start (the loader stays in "starting")
 *   FAKENET_HOLD_STEAM=1             the net thread takes steam_enter and never leaves (a thread that died holding steam_mu)
 *   FAKENET_WORK=<bits>              work from the start, without the harness (lab and S12b Abend B: 4 = WORK_CALL, Steam calls
 *                                    from the net thread until the game quits)
 *   (hang: mpnet_stop neither enters Steam nor stops the thread, like a net part stuck elsewhere that still calls Steam)
 * The net thread ("mp-net" stand-in) does nothing until the harness switches it on with fakenet_set_work().
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "../net/mpnet.h"

#define EXPORT __attribute__((visibility("default")))
#define WORK_TAKE  1                 /* loop cb_take */
#define WORK_STEAM 2                 /* loop steam_enter / steam_leave */
#define WORK_CALL  4                 /* loop steam_enter, one Steam call (the stub's GetFriendCount, STUB_CALL_MS long), steam_leave */

static _Atomic(const mp_host *) host_p;                     /* release/acquire: the harness thread reads it while the loader thread sets it */
static char file[256], logpath[1024];
static atomic_int stop_req, thread_done, in_start, work, started;
static atomic_long taken, seq_errors, steam_denied;
static atomic_uint last_dropped;
static pthread_t th;

static long env_ms(const char *n) { const char *v = getenv(n); return v ? atol(v) : 0; }
static void sleep_ms(long ms) { if (ms > 0) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); } }

static void note(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void note(const char *fmt, ...) {
    char line[300];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    if (!logpath[0]) return;
    FILE *f = fopen(logpath, "ae");
    if (f) { fprintf(f, "%s\n", line); fclose(f); }
}

static int is_bad(const char *mode) {                   /* FAKENET_BAD=<mode>@<substring> names this copy */
    const char *v = getenv("FAKENET_BAD"), *at = v ? strchr(v, '@') : NULL;
    return at && (size_t)(at - v) == strlen(mode) && !strncmp(v, mode, at - v) && strstr(file, at + 1);
}

__attribute__((constructor)) static void on_load(void) {
    Dl_info i;
    if (dladdr((void *)on_load, &i) && i.dli_fname) {
        const char *b = strrchr(i.dli_fname, '/');
        snprintf(file, sizeof file, "%s", b ? b + 1 : i.dli_fname);
    }
    sleep_ms(env_ms("FAKENET_LOAD_DELAY_MS"));
}

static void *net_thread(void *arg) {
    (void)arg;
    long last_seq = -1;
    const mp_host *host = atomic_load(&host_p);
    int (*call)(void *, int) = (int (*)(void *, int))host->steam_sym(host->ctx, "SteamAPI_ISteamFriends_GetFriendCount");
    void *(*friends_f)(void) = (void *(*)(void))host->steam_sym(host->ctx, "SteamAPI_SteamFriends_v018");
    void *friends = NULL;                                                 /* real Steam needs the interface, not NULL */
    if (friends_f && host->steam_enter(host->ctx)) { friends = friends_f(); host->steam_leave(host->ctx); }
    if (!friends) call = NULL;
    if (getenv("FAKENET_HOLD_STEAM")) host->steam_enter(host->ctx);           /* and never leave */
    while (!atomic_load(&stop_req)) {
        int w = atomic_load(&work);
        if (w & WORK_STEAM) {
            if (host->steam_enter(host->ctx)) host->steam_leave(host->ctx); else atomic_fetch_add(&steam_denied, 1);
        }
        if ((w & WORK_CALL) && call) {
            if (host->steam_enter(host->ctx)) { call(friends, 4); host->steam_leave(host->ctx); } else atomic_fetch_add(&steam_denied, 1);
        }
        if (w & WORK_TAKE) {
            mpnet_cb cb;
            while (host->cb_take(host->ctx, &cb)) {
                atomic_fetch_add(&taken, 1);
                atomic_store(&last_dropped, cb.dropped);
                if (cb.len >= 4) {                              /* harness stream: first 4 bytes = running number */
                    long s = cb.data[0] | cb.data[1] << 8 | cb.data[2] << 16 | (long)cb.data[3] << 24;
                    if (s <= last_seq) atomic_fetch_add(&seq_errors, 1);
                    last_seq = s;
                }
            }
        }
        usleep(20);
    }
    atomic_store(&thread_done, 1);
    return NULL;
}

EXPORT int mpnet_start(const mp_host *h) {
    if (!h) return MP_E_ARG;
    if (h->abi != MPNET_ABI || is_bad("abi")) return MP_E_ABI;
    if (atomic_exchange(&started, 1)) return MP_E_STATE;
    atomic_store(&in_start, 1);
    snprintf(logpath, sizeof logpath, "%s/fakenet.log", h->data_dir);
    atomic_store(&host_p, h);
    note("start %s pid=%d", file, (int)getpid());
    if (getenv("FAKENET_WORK")) atomic_store(&work, (int)env_ms("FAKENET_WORK"));
    sleep_ms(env_ms("FAKENET_START_DELAY_MS"));
    int r = is_bad("err") ? MP_E_FULL : pthread_create(&th, NULL, net_thread, NULL) ? MP_E_FULL : MP_OK;
    if (r == MP_OK) pthread_detach(th);                     /* like the real one: nobody joins at the end */
    atomic_store(&in_start, 0);
    return r;
}

/* the check of a staged update before the install (update_verify.c): yes, unless FAKENET_VERIFY=bad */
EXPORT int mpnet_verify_staged(const char *upd_dir, long long seq) {
    const char *v = getenv("FAKENET_VERIFY");
    (void)upd_dir; (void)seq;
    return v && !strcmp(v, "bad") ? -8 : 0;
}

EXPORT int mpnet_stop(uint32_t timeout_ms) {
    const mp_host *host = atomic_load(&host_p);
    if (!host) return MP_E_STATE;
    if (atomic_load(&in_start)) note("overlap");
    if (is_bad("hang")) { note("stop %s hang", file); sleep_ms(timeout_ms); return MP_E_TIMEOUT; }
    int e = host->steam_enter(host->ctx);
    if (e) host->steam_leave(host->ctx);
    note("stop %s enter=%d", file, e);
    atomic_store(&stop_req, 1);
    for (uint32_t waited = 0; !atomic_load(&thread_done); waited += 1) {
        if (waited >= timeout_ms) return MP_E_TIMEOUT;
        sleep_ms(1);
    }
    return MP_OK;
}

EXPORT const mp_host *fakenet_host(void) { return atomic_load(&host_p); }
EXPORT void fakenet_set_work(int w) { atomic_store(&work, w); }
EXPORT long fakenet_taken(void) { return atomic_load(&taken); }
EXPORT long fakenet_seq_errors(void) { return atomic_load(&seq_errors); }
EXPORT long fakenet_steam_denied(void) { return atomic_load(&steam_denied); }
EXPORT unsigned fakenet_last_dropped(void) { return atomic_load(&last_dropped); }
