/*
 * Test for libmpshim.so without the game. Built twice from this file: as ./FieldsOfMistria (the shim treats it as the game) and as
 * ./harness (a foreign process of the Steam launch chain). Both link libsteam_api_stub.so like the game links libsteam_api.so,
 * so the Steam calls below resolve to the shim first and the stub is "the original". Run by `make test`:
 *   XDG_DATA_HOME=<empty dir> LD_PRELOAD=./libmpshim.so[:./libmpshim_labfake.so] ./FieldsOfMistria real|fake|marker
 *   XDG_DATA_HOME=<empty dir> LD_PRELOAD=./libmpshim.so ./harness foreign
 * real = Steam not running (the stub's InitFlat fails), fake = lab fake preloaded, marker = crash marker present.
 * Net-part cases (plan 1.2 to 1.4), the loader against libmpnet_fake.so (fakenet.c, path in FAKENET_SO) and the stub's scripted
 * callbacks; the cases that need a fresh process or a process that dies start themselves again (run_child):
 *   callbacks = the ring behind GetNextCallback, mp_host, steam_sym, a concurrent net thread (the TSan case)
 *   shutdown  = the Shutdown hook: clean, net part hangs, steam_mu held, Shutdown while loading and while starting, and ten quits
 *               while a thread keeps calling Steam (sd-calls) plus one whose call outlasts the lock limit (sd-slowcall)
 *   rollback  = net.running marker, threshold two, net/current rollback to net/last_good, 120 s rule (STABLE_SHIM = 1 s build)
 *   load      = the other net= values: none, load_failed, abi_mismatch, refused files
 * Exit code = number of failed checks.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "flat.h"
#include "../common/channel.h"
#include "../net/mpnet.h"

extern int stub_set, stub_get, stub_store, stub_init, stub_shutdown, stub_script_n, stub_script_pos;
extern int stub_runframe, stub_free, stub_closed, stub_overlap, stub_late;
extern long stub_stream, stub_stream_pos;
extern struct stub_cb { int32_t id; int32_t size; uint8_t byte; int null_param; } stub_script[64];
static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static Iface us;
static char dir[1024];

static double now_us(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static bool set(const char *name) { return SteamAPI_ISteamUserStats_SetAchievement(us, name); }
static bool io(const void *data, size_t n) {
    char *name = malloc(n + 8);
    memcpy(name, "mp|io|", 6); memcpy(name + 6, data, n); name[6 + n] = 0;
    bool r = set(name);
    free(name);
    return r;
}
static bool io_s(const char *s) { return io(s, strlen(s)); }
static int there(const char *f) { char p[1100]; snprintf(p, sizeof p, "%s/%s", dir, f); return access(p, F_OK) == 0; }
static char *slurp(const char *f) {
    static char b[4096]; char p[1100]; snprintf(p, sizeof p, "%s/%s", dir, f);
    FILE *fp = fopen(p, "r"); if (!fp) return NULL;
    size_t n = fread(b, 1, sizeof b - 1, fp); b[n] = 0; fclose(fp); return b;
}

/* slot: SEP proto|seq|drop|count (SEP msg)* */
static unsigned seq_, drop_, count_;
static const char *msg_[16]; static size_t len_[16];
static int slot(void) {
    const char *s = getenv("MOMI_MP_IN");
    unsigned proto, n = 0;
    if (!s || s[0] != MP_CHAN_SEP || sscanf(s + 1, "%u|%u|%u|%u", &proto, &seq_, &drop_, &count_) != 4 || proto != MP_CHAN_PROTO) return 0;
    for (const char *p = strchr(s + 1, MP_CHAN_SEP); p && n < 16; n++) {
        const char *e = strchr(p + 1, MP_CHAN_SEP);
        msg_[n] = p + 1; len_[n] = e ? (size_t)(e - p - 1) : strlen(p + 1); p = e;
    }
    return n == count_;
}

/* ---- net part: helpers ---- */
static const char *fake_so(void) { const char *p = getenv("FAKENET_SO"); return p ? p : "./libmpnet_fake.so"; }
static void sleep_ms(long ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); }
static void sh(const char *fmt, const char *a) { char c[2400]; snprintf(c, sizeof c, fmt, a); if (system(c) != 0) printf("note: %s failed\n", c); }
static void fresh(void) {                                                    /* shim_state, net/, markers, logs: all gone */
    char c[2400]; snprintf(c, sizeof c, "rm -rf '%s' && mkdir -p '%s'", dir, dir);
    if (system(c) != 0) printf("note: fresh failed\n");
}
static void put(const char *rel, const char *text, int mode) {
    char p[1200]; snprintf(p, sizeof p, "%s/%s", dir, rel);
    FILE *f = fopen(p, "w"); if (f) { fputs(text, f); fclose(f); chmod(p, mode); }
}
static void install(const char *ver, int make_current) {            /* net/mpnet-<ver>.so is a copy of the fake net part */
    char rel[200], p[1200], c[2600];
    snprintf(p, sizeof p, "%s/net", dir); mkdir(p, 0755);
    snprintf(rel, sizeof rel, "net/mpnet-%s.so", ver);
    snprintf(c, sizeof c, "cp '%s' '%s/%s' && chmod 755 '%s/%s'", fake_so(), dir, rel, dir, rel);
    if (system(c) != 0) printf("note: copy of the fake net part failed\n");
    if (make_current) { char line[100]; snprintf(line, sizeof line, "%s\n", ver); put("net/current", line, 0644); }
}
static char *get(const char *rel) {                                 /* whole file in a static buffer, NULL if missing */
    static char b[2][4096]; static int k;
    char p[1200]; snprintf(p, sizeof p, "%s/%s", dir, rel);
    FILE *f = fopen(p, "r"); if (!f) return NULL;
    char *o = b[k ^= 1]; size_t n = fread(o, 1, sizeof b[0] - 1, f); o[n] = 0; fclose(f); return o;
}
static int is(const char *rel, const char *want) { const char *g = get(rel); return g && !strcmp(g, want); }
static int count_of(const char *rel, const char *needle) {
    const char *t = get(rel); int n = 0;
    for (; t && (t = strstr(t, needle)); t += strlen(needle)) n++;
    return n;
}
static char *wait_state(void) {                                     /* shim_state once the loader thread is through with it */
    for (int i = 0; i < 500; i++) {
        char *s = slurp("shim_state");
        if (s && strstr(s, " net=") && !strstr(s, " net=loading")) return s;
        sleep_ms(10);
    }
    return slurp("shim_state");
}
static const char *tok(const char *st, const char *key) {           /* value of " key=" in a shim_state line */
    static char v[2][64]; static int k;
    char pat[40]; snprintf(pat, sizeof pat, " %s=", key);
    const char *p = st ? strstr(st, pat) : NULL;
    char *o = v[k ^= 1]; o[0] = 0;
    if (!p) return o;
    p += strlen(pat);
    size_t n = strcspn(p, " \n"); if (n > 63) n = 63;
    memcpy(o, p, n); o[n] = 0; return o;
}
static int state_is(const char *net, const char *ver) {
    const char *st = wait_state();
    return st && !strcmp(tok(st, "net"), net) && (!ver || !strcmp(tok(st, "netv"), ver));
}
static void *fake_sym(const char *ver, const char *sym) {          /* the loader opened the library RTLD_LOCAL: find it again */
    char p[1200]; snprintf(p, sizeof p, "%s/net/mpnet-%s.so", dir, ver);
    void *h = dlopen(p, RTLD_NOW | RTLD_NOLOAD);
    return h ? dlsym(h, sym) : NULL;
}
static const mp_host *fake_host(const char *ver) {
    const mp_host *(*f)(void) = (const mp_host *(*)(void))fake_sym(ver, "fakenet_host");
    return f ? f() : NULL;
}
/* Start this binary again with `mode end [ms]`; exit status or 128 + signal. preload: LD_PRELOAD for the child, NULL = ours. */
static int run_child(const char *end, long linger_ms, const char *preload) {
    char ms[24]; snprintf(ms, sizeof ms, "%ld", linger_ms);
    fflush(stdout);
    pid_t pid = fork();
    if (pid == 0) {
        if (preload) setenv("LD_PRELOAD", preload, 1);
        execl("/proc/self/exe", "FieldsOfMistria", "run", end, ms, (char *)NULL);
        _exit(127);
    }
    int st = 0;
    if (pid < 0 || waitpid(pid, &st, 0) < 0) return -1;
    return WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
}
static int run_sub(const char *name) {                              /* a case that must own its process: its exit code = failures */
    fflush(stdout);
    pid_t pid = fork();
    if (pid == 0) { execl("/proc/self/exe", "FieldsOfMistria", name, (char *)NULL); _exit(127); }
    int st = 0;
    if (pid < 0 || waitpid(pid, &st, 0) < 0) return 1;
    return WIFEXITED(st) ? WEXITSTATUS(st) : 100;
}

/* ---- net part: child that plays one game start ---- */
static int mode_run(const char *end, long linger_ms) {
    setenv("STUB_INIT", "0", 1);
    SteamAPI_InitFlat(NULL);
    wait_state();
    sleep_ms(linger_ms);
    if (!strcmp(end, "clean")) SteamAPI_Shutdown();
    fflush(stdout);
    syscall(SYS_exit_group, 0);                                     /* "crash": no Shutdown, no destructor, like a dead game; raw, TSan's _exit lingers ~1 s */
    _exit(0);
}

/* ---- case callbacks ---- */
static int cb_is(const mpnet_cb *c, int32_t id, uint32_t len, uint8_t byte) {
    if (c->id != id || c->len != len) return 0;
    for (uint32_t i = 0; i < len; i++) if (c->data[i] != (uint8_t)(byte + i)) return 0;
    return 1;
}
static int pump(void) { int n = 0; unsigned char msg[24]; while (SteamAPI_ManualDispatch_GetNextCallback(1, msg)) n++; return n; }
static int case_callbacks(void) {
    setenv("STUB_INIT", "0", 1);
    fresh(); install("1.0", 1);
    CHECK(SteamAPI_InitFlat(NULL) == 0 && state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    CHECK(h != NULL);
    if (!h) return fails;
    CHECK(h->abi == MPNET_ABI && h->steam_init == 0 && h->ctx && h->steam_sym && h->steam_enter && h->steam_leave && h->cb_take);
    /* S16b: the memory channel on Linux too (the net part follows the mod onto the files, net/chan_dual.h) */
    CHECK(h->chan_take && h->chan_put && h->chan_msg_max == MP_CHAN_MSG_MAX && h->reserved == 0);
    { uint8_t b[16]; CHECK(h->chan_take(h->ctx, b, sizeof b) >= 0); }
    CHECK(h->data_dir && !strcmp(h->data_dir, dir) && h->log.sink && h->log.min_level == MP_LOG_INFO);

    /* steam_sym: the real library, never the shim, never what belongs to the game */
    void *deck = h->steam_sym(h->ctx, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck");
    CHECK(deck != NULL && deck == dlsym(RTLD_DEFAULT, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck"));
    void *hooked = dlsym(RTLD_DEFAULT, "SteamAPI_ISteamUserStats_SetAchievement");   /* what the game gets: the shim's hook */
    void *real = h->steam_sym(h->ctx, "SteamAPI_ISteamUserStats_SetAchievement");
    CHECK(real != NULL && hooked != NULL && real != hooked);
    const char *denied[] = { "SteamAPI_InitFlat", "SteamAPI_Shutdown", "SteamAPI_ManualDispatch_Init", "SteamAPI_ManualDispatch_RunFrame",
        "SteamAPI_ManualDispatch_GetNextCallback", "SteamAPI_ManualDispatch_FreeLastCallback", "SteamAPI_ManualDispatch_GetAPICallResult",
        "no_such_symbol_at_all", "", NULL };
    for (int i = 0; denied[i]; i++) CHECK(h->steam_sym(h->ctx, denied[i]) == NULL);
    CHECK(h->steam_sym(h->ctx, NULL) == NULL);
    char longname[400]; memset(longname, 'S', sizeof longname - 1); longname[sizeof longname - 1] = 0;
    CHECK(h->steam_sym(h->ctx, longname) == NULL);

    /* ring: the three ids are copied (cut at 312 bytes), everything else only passes through */
    mpnet_cb cb;
    CHECK(!h->cb_take(h->ctx, &cb));
    stub_script_n = 0; stub_script_pos = 0;
    stub_script[stub_script_n++] = (struct stub_cb){ 1251, 136, 1, 0 };
    stub_script[stub_script_n++] = (struct stub_cb){ 1252, 600, 2, 0 };
    stub_script[stub_script_n++] = (struct stub_cb){ 337, 264, 3, 0 };
    stub_script[stub_script_n++] = (struct stub_cb){ 4711, 50, 4, 0 };       /* not ours */
    stub_script[stub_script_n++] = (struct stub_cb){ 1251, 0, 5, 0 };
    stub_script[stub_script_n++] = (struct stub_cb){ 337, -5, 6, 0 };        /* nonsense size: no bytes, no crash */
    stub_script[stub_script_n++] = (struct stub_cb){ 337, 24, 7, 1 };        /* NULL param */
    CHECK(pump() == 7);                                                       /* the hook returns what Steam returned */
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1251, 136, 1) && cb.dropped == 0);
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1252, 312, 2));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 264, 3));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1251, 0, 0));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 0, 0));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 0, 0));
    CHECK(!h->cb_take(h->ctx, &cb));

    /* full ring: 16 slots, the newest are lost and counted, never waited for */
    stub_stream = 20; stub_stream_pos = 0;
    CHECK(pump() == 20);
    for (int i = 0; i < 16; i++) {
        int ok = h->cb_take(h->ctx, &cb);
        CHECK(ok && cb.id == 337 && cb.len == 264 && cb.dropped == 4 && cb.data[0] == i);
    }
    CHECK(!h->cb_take(h->ctx, &cb));
    stub_stream = 23; CHECK(pump() == 3);                                    /* free again; the count only ever grows */
    CHECK(h->cb_take(h->ctx, &cb) && cb.data[0] == 20 && cb.dropped == 4);
    CHECK(h->cb_take(h->ctx, &cb) && h->cb_take(h->ctx, &cb) && !h->cb_take(h->ctx, &cb));

    /* the net thread takes while the game thread pumps (TSan): nothing lost without being counted, order kept */
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    long (*taken)(void) = (long (*)(void))fake_sym("1.0", "fakenet_taken");
    long (*seqerr)(void) = (long (*)(void))fake_sym("1.0", "fakenet_seq_errors");
    unsigned (*lastdrop)(void) = (unsigned (*)(void))fake_sym("1.0", "fakenet_last_dropped");
    CHECK(set_work && taken && seqerr && lastdrop);
    if (set_work && taken && seqerr && lastdrop) {
        long t0 = taken(), pushed = 30000;
        set_work(3);                                                          /* cb_take loop and steam_enter/leave loop */
        stub_stream = stub_stream_pos + pushed; CHECK(pump() == pushed);
        long last = -1;
        for (int i = 0; i < 400 && taken() != last; i++) { last = taken(); sleep_ms(5); }   /* until the ring is drained */
        stub_stream = stub_stream_pos + 1; CHECK(pump() == 1);                /* one more into an empty ring carries the final count */
        for (int i = 0; i < 400 && taken() == last; i++) sleep_ms(5);
        long t1 = taken() - t0;
        CHECK(t1 > 0 && t1 + (long)lastdrop() - 4 == pushed + 1);
        CHECK(seqerr() == 0);
        printf("[callbacks] %ld pushed, %ld taken, %ld lost and counted, order errors %ld\n", pushed + 1, t1, (long)lastdrop() - 4, seqerr());
        set_work(0);
    }
    SteamAPI_Shutdown();
    CHECK(stub_shutdown == 1);
    return fails;
}

/* ---- case shutdown (one sub-process per situation) ---- */
static double elapsed_shutdown(void) { double t0 = now_us(); SteamAPI_Shutdown(); return (now_us() - t0) / 1000; }
static int dead_for_good(const mp_host *h) { return !h->steam_enter(h->ctx) && !h->steam_enter(h->ctx) && !h->steam_enter(h->ctx); }

static int sd_clean(void) {
    setenv("STUB_INIT", "0", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    long (*denied)(void) = (long (*)(void))fake_sym("1.0", "fakenet_steam_denied");
    CHECK(h && set_work && denied);
    if (!h || !set_work || !denied) return fails;
    set_work(2);                                                              /* the net thread keeps taking steam_mu */
    sleep_ms(50);
    stub_script[0] = (struct stub_cb){ MPNET_CB_SESSION_REQUEST, 136, 1, 0 };  /* the partner asks again while we let go */
    stub_script_n = 1; stub_script_pos = 0;
    double ms = elapsed_shutdown();
    CHECK(ms >= 950 && ms < 1600);                                            /* about 1 s of Steam callbacks before the real Shutdown */
    CHECK(stub_shutdown == 1);
    CHECK(stub_runframe >= 20 && stub_late == 0 && stub_free >= 1);
    CHECK(stub_closed == 1);                                                  /* that request was closed, not left open */
    CHECK(count_of("fakenet.log", "start mpnet-1.0.so") == 1 && count_of("fakenet.log", "stop mpnet-1.0.so enter=1") == 1);   /* stop came before steam_dead */
    CHECK(count_of("fakenet.log", "overlap") == 0);
    CHECK(h && dead_for_good(h));
    CHECK(!there("net.running"));                                             /* clean stop: marker gone ... */
    CHECK(is("net/last_good", "1.0\n"));   /* ... and this version is the one to roll back to */
    printf("[shutdown] clean: hook took %.1f ms\n", ms);
    return fails;
}
static int sd_hang(void) {
    setenv("STUB_INIT", "0", 1); setenv("FAKENET_BAD", "hang@1.0", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    double ms = elapsed_shutdown();
    CHECK(ms >= 450 && ms < 900);                                             /* waits its 500 ms, no callbacks after that */
    CHECK(stub_shutdown == 0);                                                /* a net part still running keeps its sessions: Steam is left to the process end */
    CHECK(h && dead_for_good(h));
    CHECK(there("net.running") && !there("net/last_good"));                   /* not a clean stop */
    printf("[shutdown] hang: hook took %.1f ms\n", ms);
    return fails;
}
static int sd_held(void) {
    setenv("STUB_INIT", "0", 1); setenv("FAKENET_HOLD_STEAM", "1", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    sleep_ms(50);                                                             /* the net thread now holds steam_mu for good */
    const mp_host *h = fake_host("1.0");
    double ms = elapsed_shutdown();
    CHECK(ms < 1000);                                                         /* neither the stop nor the hook wait for a dead holder */
    CHECK(stub_shutdown == 0 && stub_runframe == 0);                          /* the holder may sit in a Steam call: no real Shutdown */
    CHECK(count_of("shim.log", "real Shutdown skipped") == 1);
    CHECK(h && dead_for_good(h));
    printf("[shutdown] held lock: hook took %.1f ms\n", ms);
    return fails;
}
static int sd_loading(void) {
    setenv("STUB_INIT", "0", 1); setenv("FAKENET_LOAD_DELAY_MS", "2000", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    sleep_ms(60);                                                             /* the loader thread sits in dlopen */
    double ms = elapsed_shutdown();
    CHECK(ms < 300 && stub_shutdown == 1);
    sleep_ms(2300);
    CHECK(count_of("fakenet.log", "start") == 0);                             /* mpnet_start never ran after Shutdown */
    CHECK(!there("net.running"));
    return fails;
}
static int sd_starting(void) {
    setenv("STUB_INIT", "0", 1); setenv("FAKENET_START_DELAY_MS", "300", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    for (int i = 0; i < 300 && count_of("fakenet.log", "start") == 0; i++) sleep_ms(5);
    CHECK(count_of("fakenet.log", "start") == 1);                             /* mpnet_start is running now */
    double ms = elapsed_shutdown();
    CHECK(ms > 1100 && ms < 1900 && stub_shutdown == 1);
    CHECK(count_of("fakenet.log", "stop mpnet-1.0.so") == 1 && count_of("fakenet.log", "overlap") == 0);   /* stop only after start returned */
    CHECK(!there("net.running"));
    printf("[shutdown] while starting: hook took %.1f ms\n", ms);
    return fails;
}
/* A net part that does not stop (hang) while its thread keeps calling Steam: no call may overlap the real Shutdown (S23a A0.4, red
 * without the lock). Since the net part did not stop, the real Shutdown stays out either way (its sessions may still be open);
 * steam_dead still denies the thread every later call. */
static int sd_calls_with(const char *call_ms, int want_shutdown) {
    setenv("STUB_INIT", "0", 1); setenv("FAKENET_BAD", "hang@1.0", 1); setenv("STUB_CALL_MS", call_ms, 1); setenv("STUB_SHUTDOWN_MS", "100", 1);
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    long (*denied)(void) = (long (*)(void))fake_sym("1.0", "fakenet_steam_denied");
    CHECK(set_work && denied);
    if (!set_work || !denied) return fails;
    set_work(4);
    sleep_ms(80);
    double ms = elapsed_shutdown();
    sleep_ms(atol(call_ms) + 300);                                            /* the thread keeps trying after the hook */
    CHECK(stub_overlap == 0);
    CHECK(stub_shutdown == want_shutdown);
    CHECK(denied() > 0);
    printf("[shutdown] calls of %s ms: hook took %.1f ms, real Shutdown %d, overlaps %d\n", call_ms, ms, stub_shutdown, stub_overlap);
    return fails;
}
static int sd_calls(void) { return sd_calls_with("30", 0); }
static int sd_slowcall(void) { return sd_calls_with("1500", 0); }
static int case_shutdown(void) {
    const char *subs[] = { "sd-clean", "sd-hang", "sd-held", "sd-loading", "sd-starting", "sd-slowcall",
                           "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls" };
    for (unsigned i = 0; i < sizeof subs / sizeof *subs; i++) {
        int f = run_sub(subs[i]);
        if (f) printf("FAIL %s: %d checks\n", subs[i], f);
        fails += f; checks++;
    }
    return fails;
}

/* ---- case rollback ---- */
static int case_rollback(void) {
    const char *stable = getenv("STABLE_SHIM");
    CHECK(stable != NULL);
    /* a version that proved itself becomes net/last_good; a new one that dies early is replaced by it at once */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("up", "1.0") && !there("net.running") && is("net/last_good", "1.0\n"));
    install("2.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0);
    CHECK(state_is("up", "2.0") && is("net.running", "2.0 0\n"));
    CHECK(is("net/last_good", "1.0\n"));
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("rollback", "1.0"));
    CHECK(is("net/current", "1.0\n"));
    CHECK(count_of("fakenet.log", "start mpnet-2.0.so") == 1 && count_of("fakenet.log", "start mpnet-1.0.so") == 2);
    CHECK(!there("net.running"));
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "1.0"));        /* and it stays on 1.0 */

    /* no good version to fall back to: two early unclean ends in a row switch the net part off, the game runs solo */
    fresh(); install("3.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0 && state_is("up", "3.0"));
    CHECK(run_child("crash", 0, NULL) == 0 && state_is("up", "3.0"));         /* one strike is not enough */
    CHECK(is("net.running", "3.0 1\n"));
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("inactive", NULL) && count_of("fakenet.log", "start mpnet-3.0.so") == 2);   /* not loaded the third time */
    CHECK(is("net.running", "3.0 1\n"));                      /* stays until the owner resets it */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("inactive", NULL));
    sh("rm -f '%s/net.running'", dir);                                        /* make shim-reset */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "3.0") && !there("net.running"));

    /* a run that lasts long enough clears the marker and the count, even when the game dies later */
    fresh(); install("4.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0 && is("net.running", "4.0 0\n"));
    CHECK(run_child("crash", 2400, stable) == 0 && state_is("up", "4.0"));    /* MP_NET_STABLE_S is 1 in this build */
    CHECK(!there("net.running") && is("net/last_good", "4.0\n"));
    CHECK(run_child("crash", 0, NULL) == 0 && is("net.running", "4.0 0\n"));   /* count started again */
    return fails;
}

/* ---- case load: the other net= values ---- */
static int case_load(void) {
    fresh();                                                                  /* nothing installed (Relay path is still the standard) */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("none", NULL) && !there("net.running"));
    fresh(); install("1.0", 0); put("net/current", "../evil\n", 0644);        /* a name that is not a version */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && count_of("fakenet.log", "start") == 0);
    fresh(); install("1.0", 0); put("net/current", "9.9\n", 0644);            /* file missing */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net.running"));
    fresh(); install("1.0", 0); put("net/mpnet-5.0.so", "this is not a library", 0755); put("net/current", "5.0\n", 0644);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net.running"));
    fresh(); install("6.0", 1);                                               /* writable by others: not loaded */
    { char p[1200]; snprintf(p, sizeof p, "%s/net/mpnet-6.0.so", dir); chmod(p, 0666); }
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && count_of("fakenet.log", "start") == 0);

    setenv("FAKENET_BAD", "abi@7.0", 1);                                      /* net part built for another loader */
    fresh(); install("7.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("abi_mismatch", NULL) && !there("net.running") && !there("net/last_good"));
    setenv("FAKENET_BAD", "err@8.0", 1);                                      /* mpnet_start fails otherwise */
    fresh(); install("8.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net.running"));
    setenv("FAKENET_BAD", "abi@9.0", 1);                                      /* with a good version behind it: back to that one */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "1.0"));
    install("9.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("rollback", "1.0") && is("net/current", "1.0\n"));
    unsetenv("FAKENET_BAD");
    return fails;
}

static void inactive_checks(const char *state_word) {
    char want[96];
    CHECK(SteamAPI_InitFlat(NULL) == 1);
    snprintf(want, sizeof want, "%s pid=%d init=1 net=none\n", state_word, (int)getpid());
    CHECK(state_word[0] ? wait_state() && strcmp(wait_state(), want) == 0 : !there("shim_state"));
    us = SteamAPI_SteamUserStats_v013();
    CHECK(io_s("!echo x") && stub_set == 1);            /* forwarded: the stub says true */
    CHECK(getenv("MOMI_MP_IN") == NULL);
}

int main(int argc, char **argv) {
    const char *mode = argc > 1 ? argv[1] : "real";
    int fake = !strcmp(mode, "fake");
    snprintf(dir, sizeof dir, "%s/FieldsOfMistria/momi_mp", getenv("XDG_DATA_HOME"));
    CHECK(dlsym(RTLD_DEFAULT, "mp_shim_version") != NULL);      /* the preload is active */
    CHECK(getenv("MOMI_MP_IN") == NULL);                        /* constructor does nothing */

    static const struct { const char *name; int (*fn)(void); } cases[] = {
        { "callbacks", case_callbacks }, { "shutdown", case_shutdown }, { "rollback", case_rollback }, { "load", case_load },
        { "sd-clean", sd_clean }, { "sd-hang", sd_hang }, { "sd-held", sd_held }, { "sd-loading", sd_loading }, { "sd-starting", sd_starting },
        { "sd-calls", sd_calls }, { "sd-slowcall", sd_slowcall },
    };
    if (!strcmp(mode, "run")) return mode_run(argc > 2 ? argv[2] : "clean", argc > 3 ? atol(argv[3]) : 0);
    for (unsigned i = 0; i < sizeof cases / sizeof *cases; i++)
        if (!strcmp(mode, cases[i].name)) { cases[i].fn(); goto out; }

    if (!strcmp(mode, "foreign")) {                             /* not the game: pure pass-through, no files, no env */
        inactive_checks("");
        struct stat st; CHECK(stat(dir, &st) != 0);
        goto out;
    }
    if (!strcmp(mode, "marker")) {                              /* crash marker from an earlier start: inactive */
        CHECK(there("shim.starting"));
        inactive_checks("inactive");
        CHECK(there("shim.starting"));
        goto out;
    }

    /* InitFlat: real result passes through, shim_state tells the mod whether Steam came up */
    CHECK(!there("shim_state"));
    char err[1024] = "x", want[96];
    CHECK(SteamAPI_InitFlat(err) == (fake ? 0 : 1));
    CHECK(stub_init == !fake);
    snprintf(want, sizeof want, "loaded pid=%d init=%d net=none\n", (int)getpid(), fake ? 0 : 1);
    CHECK(wait_state() && strcmp(wait_state(), want) == 0);

    /* forwarding of everything that is not ours */
    us = SteamAPI_SteamUserStats_v013();
    CHECK(us != NULL && SteamAPI_SteamApps_v009() != NULL);
    CHECK(strcmp(SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamApps_v009()), fake ? "english" : "stubland") == 0);
    CHECK(SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(SteamAPI_SteamUtils_v010()) == !fake);
    CHECK(set("REAL_ACH") && SteamAPI_ISteamUserStats_StoreStats(us));
    CHECK(stub_set == !fake && stub_store == !fake);
    bool a = false;
    CHECK(SteamAPI_ISteamUserStats_GetAchievement(us, "mp|ping", &a) && !a && stub_get == !fake);   /* GetAchievement is not hooked */
    CHECK(!set(NULL));
    int set0 = stub_set, store0 = stub_store;

    /* lazy init on the first mp| call: slot appears, crash marker lies until the first echo */
    CHECK(getenv("MOMI_MP_IN") == NULL && !there("shim.starting"));
    CHECK(!io_s("") && slot() && seq_ == 0 && drop_ == 0 && count_ == 0);   /* false: no StoreStats from the game */
    CHECK(there("shim.starting"));
    CHECK(!io_s("!echo hello") && slot() && seq_ == 1 && count_ == 1 && len_[0] == 5 && !memcmp(msg_[0], "hello", 5));
    CHECK(!there("shim.starting"));
    CHECK(strstr(slurp("shim.log"), "active mp-shim 3") && strstr(slurp("shim.log"), "first echo"));

    /* several messages per frame, empty payload, bad command */
    CHECK(!io_s("!echo a\x1e" "bb\x1e" "ccc") && slot() && count_ == 3 && len_[1] == 2 && !memcmp(msg_[2], "ccc", 3) && seq_ == 2);
    CHECK(!io_s("") && slot() && count_ == 0 && seq_ == 2);
    const char *before = strdup(getenv("MOMI_MP_IN"));
    CHECK(!set("mp|zz") && !set("mp|") && strcmp(getenv("MOMI_MP_IN"), before) == 0);

    /* non-UTF-8 bytes come back byte for byte */
    const unsigned char bad[] = { '!', 'e', 'c', 'h', 'o', ' ', 0xFF, 0xFE, 0x80, 0xC0, 0xAF, 'z' };
    CHECK(!io(bad, sizeof bad) && slot() && count_ == 1 && len_[0] == 6 && !memcmp(msg_[0], bad + 6, 6));

    /* size limit: exactly MSG_MAX passes, one byte more is dropped and counted */
    char *big = malloc(MP_CHAN_MSG_MAX + 2);
    memcpy(big, "!echo ", 6); memset(big + 6, 'k', MP_CHAN_MSG_MAX - 5);
    unsigned d0 = (slot(), drop_);
    CHECK(!io(big, MP_CHAN_MSG_MAX) && slot() && count_ == 1 && len_[0] == MP_CHAN_MSG_MAX - 6 && drop_ == d0);
    CHECK(!io(big, MP_CHAN_MSG_MAX + 1) && slot() && count_ == 0 && drop_ == d0 + 1);

    /* game -> bridge without a bridge: ring of 8 keeps the newest, overflow counted in drop */
    unsigned s0 = (slot(), seq_);
    for (int i = 0; i < 10; i++) io_s("{\"t\":1}");
    CHECK(slot() && seq_ == s0 + 10 && drop_ == d0 + 3);
    CHECK(stub_set == set0 && stub_store == store0);            /* none of the mp| calls reached the original */

    /* 1000 round trips, 20 KB payload each, content checked; send = SetAchievement, read = getenv */
    enum { N = 1000, PAY = 20000 };
    char *pay = malloc(PAY + 7);
    double ss = 0, smax = 0, rs = 0, rmax = 0;
    int bad_rt = 0;
    memcpy(pay, "!echo ", 6);
    for (int i = 0; i < N; i++) {
        memset(pay + 6, 'a' + i % 26, PAY);
        double t0 = now_us();
        io(pay, PAY + 6);
        double t1 = now_us();
        int ok = slot();
        double t2 = now_us();
        ss += t1 - t0; if (t1 - t0 > smax) smax = t1 - t0;
        rs += t2 - t1; if (t2 - t1 > rmax) rmax = t2 - t1;
        if (!ok || count_ != 1 || len_[0] != PAY || memcmp(msg_[0], pay + 6, PAY) != 0) bad_rt++;
    }
    CHECK(bad_rt == 0);
    printf("[%s] %d round trips of %d B: send mean %.1f us max %.1f us, read+parse mean %.1f us max %.1f us\n",
           mode, N, PAY, ss / N, smax, rs / N, rmax);
out:
    printf("[%s] %d checks, %d failed\n", mode, checks, fails);
    return fails > 255 ? 255 : fails;
}
