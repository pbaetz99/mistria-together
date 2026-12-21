/*
 * Test for the Windows loader (the proxy steam_api64.dll) without the game: Windows port of ../shim-spike/harness.c, run under Wine
 * by `make test` (on Windows: start the same files by hand). The program is built once and copied: as FieldsOfMistria.exe the proxy
 * treats it as the game, as harness.exe it is a foreign process. It imports steam_api64.dll like the game does; next to it lie the
 * proxy under that name, stub_orig.c as steam_api64_orig.dll ("the original") and mpnet_fake.dll (fakenet_win.c, the net part's
 * stand-in). Every case gets its own %LOCALAPPDATA% under <program folder>\d\<case>, set in this process before the first Steam call.
 *   FieldsOfMistria.exe real|fake|marker    real = Steam not running (the stub's InitFlat fails), fake = lab variant of the proxy
 *                                           (folder lab\, MP_LAB_FAKE_STEAM=1), marker = crash marker shim.starting present
 *   harness.exe foreign                     not the game: pure pass-through, no files, no slot
 *   harness.exe forwarders                  folder depot\ with the game's real DLL as the original: every export of the proxy resolves
 *   FieldsOfMistria.exe measure             folder measure\ with the measuring variant (measure_proxy.c, two-PC date S23b): the log
 *                                           mt_measure.log next to the program, nothing else
 *   FieldsOfMistria.exe callbacks|shutdown|rollback|load      the net-part cases of plan 1.2 to 1.4, same checks as on Linux; cases
 *                                           that need a fresh process or one that dies start this program again (run_child, run_sub)
 * Exit code = number of failed checks.
 */
#include "../common/channel.h"
#include "../net/mpnet.h"
#include "../net/win/winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

/* test-only kernel32 calls (Makefile: TEST_K32); CreateProcessW and its structs come from winapi.h (S20) */
IMP DWORD WINAPI WaitForSingleObject(HANDLE, DWORD);
IMP BOOL WINAPI GetExitCodeProcess(HANDLE, DWORD *);
IMP BOOL WINAPI TerminateProcess(HANDLE, unsigned);
IMP HANDLE WINAPI GetCurrentProcess(void);
IMP WCHAR *WINAPI GetCommandLineW(void);
IMP HANDLE WINAPI GetModuleHandleW(const WCHAR *);
IMP void *WINAPI GetProcAddress(HANDLE, const char *);
IMP BOOL WINAPI SetEnvironmentVariableW(const WCHAR *, const WCHAR *);
IMP DWORD WINAPI GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
IMP BOOL WINAPI CopyFileW(const WCHAR *, const WCHAR *, BOOL fail_if_exists);
IMP uint64_t WINAPI GetTickCount64(void);
IMP HANDLE WINAPI CreateFileMappingW(HANDLE file, void *sec, DWORD protect, DWORD size_hi, DWORD size_lo, const WCHAR *name);
IMP void *WINAPI MapViewOfFile(HANDLE map, DWORD access, DWORD off_hi, DWORD off_lo, size_t bytes);
IMP BOOL WINAPI UnmapViewOfFile(const void *);
void mp_rt_init(void);

/* what the game imports from steam_api64.dll, as far as this test calls it */
#define STEAM __declspec(dllimport)
STEAM int SteamAPI_InitFlat(char *err);
STEAM void SteamAPI_Shutdown(void);
STEAM unsigned char SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg);
STEAM unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name);
STEAM unsigned char SteamAPI_ISteamUserStats_GetAchievement(void *self, const char *name, unsigned char *achieved);
STEAM unsigned char SteamAPI_ISteamUserStats_StoreStats(void *self);
STEAM void *SteamAPI_SteamUserStats_v013(void);
STEAM void *SteamAPI_SteamApps_v009(void);
STEAM void *SteamAPI_SteamUtils_v010(void);
STEAM const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(void *self);
STEAM unsigned char SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(void *self);

struct stub_cb { int32_t id; int32_t size; uint8_t byte; int null_param; };
static int *stub_set, *stub_get, *stub_store, *stub_init, *stub_shutdown, *stub_script_n, *stub_script_pos;
static int *stub_runframe, *stub_free, *stub_closed, *stub_overlap, *stub_late;
static int64_t *stub_stream, *stub_stream_pos;
static struct stub_cb *stub_script;
static HANDLE orig, proxy;

static int fails, checks;
static void say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char *fmt, ...)
{
    char line[700]; DWORD put;
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    if (n > 0) WriteFile(GetStdHandle((DWORD)-11), line, (DWORD)(n < (int)sizeof line ? n : (int)sizeof line - 1), &put, NULL);
}
#define CHECK(c) do { checks++; if (!(c)) { fails++; say("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static WCHAR exedir[500];                                       /* folder of this program, no trailing backslash */
static WCHAR dirw[700];                                         /* <LOCALAPPDATA>\FieldsOfMistria\momi_mp */
static WCHAR appw[700];                                         /* <LOCALAPPDATA>\MistriaMultiplayer: the net part's home, outside the game's data tree */
static char dir8[700];                                          /* the same as the loader must hand it to the net part (ASCII here) */
static void *us;

static unsigned wlen(const WCHAR *s) { unsigned n = 0; while (s[n]) n++; return n; }
static void wcat(WCHAR *d, const WCHAR *s) { d += wlen(d); while ((*d++ = *s++)) {} }
static void wcat_a(WCHAR *d, const char *s) { d += wlen(d); while ((*d++ = (WCHAR)(unsigned char)*s++)) {} }
static WCHAR *wp(const char *rel)                               /* dirw\rel, net\... below appw; two buffers, so a copy has source and target */
{
    static WCHAR b[2][900]; static int k;
    WCHAR *o = b[k ^= 1];
    o[0] = 0; wcat(o, strncmp(rel, "net\\", 4) && strcmp(rel, "net") ? dirw : appw); wcat(o, u"\\"); wcat_a(o, rel);
    return o;
}
static uint64_t now_ms(void) { return GetTickCount64(); }
static int there(const char *rel) { return GetFileAttributesW(wp(rel)) != INVALID_FILE_ATTRIBUTES; }
static char *get(const char *rel)                               /* whole file in a static buffer, NULL if missing */
{
    static char b[2][8192]; static int k;
    HANDLE h = CreateFileW(wp(rel), GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    char *o = b[k ^= 1]; DWORD n = 0;
    if (!ReadFile(h, o, sizeof b[0] - 1, &n, NULL)) n = 0;
    CloseHandle(h);
    o[n] = 0;
    return o;
}
static void put(const char *rel, const char *text)
{
    DWORD w;
    HANDLE h = CreateFileW(wp(rel), GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) { say("note: cannot write %s\n", rel); return; }
    WriteFile(h, text, (DWORD)strlen(text), &w, NULL);
    CloseHandle(h);
}
static void rm_tree(const WCHAR *path)                          /* files and folders below path, then path */
{
    WCHAR pat[900]; WIN32_FIND_DATAW fd;
    pat[0] = 0; wcat(pat, path); wcat(pat, u"\\*");
    HANDLE f = FindFirstFileW(pat, &fd);
    if (f != INVALID_HANDLE_VALUE) {
        do {
            if (fd.name[0] == '.' && (!fd.name[1] || (fd.name[1] == '.' && !fd.name[2]))) continue;
            WCHAR p[900];
            p[0] = 0; wcat(p, path); wcat(p, u"\\"); wcat(p, fd.name);
            if (fd.attrs & FILE_ATTRIBUTE_DIRECTORY) rm_tree(p); else DeleteFileW(p);
        } while (FindNextFileW(f, &fd));
        FindClose(f);
    }
    RemoveDirectoryW(path);
}
static void fresh(void) { rm_tree(dirw); CreateDirectoryW(dirw, NULL); rm_tree(wp("net")); }   /* shim_state, net\, markers, logs: all gone */
static void install_from(const WCHAR *src, const char *ver, int make_current)
{
    char rel[100];
    CreateDirectoryW(wp("net"), NULL);
    snprintf(rel, sizeof rel, "net\\mpnet-%s.dll", ver);
    if (!CopyFileW(src, wp(rel), 0)) say("note: copy of the net part to %s failed\n", rel);
    if (make_current) { char line[80]; snprintf(line, sizeof line, "%s\n", ver); put("net\\current", line); }
}
static void install(const char *ver, int make_current)          /* net\mpnet-<ver>.dll is a copy of the fake net part */
{
    WCHAR src[600];
    src[0] = 0; wcat(src, exedir); wcat(src, u"\\mpnet_fake.dll");
    install_from(src, ver, make_current);
}
static int is(const char *rel, const char *want) { const char *g = get(rel); return g && !strcmp(g, want); }
static const char *find(const char *t, const char *needle)
{
    size_t k = strlen(needle);
    for (; t && *t; t++) if (!strncmp(t, needle, k)) return t;
    return NULL;
}
static int count_of(const char *rel, const char *needle)
{
    const char *t = get(rel); int n = 0;
    for (; (t = find(t, needle)); t += strlen(needle)) n++;
    return n;
}
static char *wait_state(void)                                   /* shim_state once the load thread is through with it */
{
    for (int i = 0; i < 500; i++) {
        char *s = get("shim_state");
        if (s && find(s, " net=") && !find(s, " net=loading")) return s;
        Sleep(10);
    }
    return get("shim_state");
}
static const char *tok(const char *st, const char *key)         /* value of " key=" in a shim_state line */
{
    static char v[2][64]; static int k;
    char pat[40]; snprintf(pat, sizeof pat, " %s=", key);
    const char *p = st ? find(st, pat) : NULL;
    char *o = v[k ^= 1]; o[0] = 0;
    if (!p) return o;
    p += strlen(pat);
    size_t n = 0;
    while (p[n] && p[n] != ' ' && p[n] != '\n' && n < 63) n++;
    memcpy(o, p, n); o[n] = 0;
    return o;
}
static int state_is(const char *net, const char *ver)
{
    const char *st = wait_state();
    return st && !strcmp(tok(st, "net"), net) && (!ver || !strcmp(tok(st, "netv"), ver));
}
static void *fake_sym(const char *ver, const char *sym)         /* the loader loaded it: find the module again, never load it here */
{
    char rel[100]; snprintf(rel, sizeof rel, "net\\mpnet-%s.dll", ver);
    HANDLE h = GetModuleHandleW(wp(rel));
    return h ? GetProcAddress(h, sym) : NULL;
}
static const mp_host *fake_host(const char *ver)
{
    const mp_host *(*f)(void) = (const mp_host *(*)(void))fake_sym(ver, "fakenet_host");
    return f ? f() : NULL;
}
static int spawn(const WCHAR *exe, const char *args)            /* exit code of the child, -1 if it did not start */
{
    static WCHAR cmd[1200];
    STARTUPINFOW si; PROCESS_INFORMATION pi; DWORD code = (DWORD)-1;
    WCHAR self[600];
    if (!exe) { GetModuleFileNameW(NULL, self, 600); exe = self; }
    memset(&si, 0, sizeof si); si.cb = sizeof si;
    cmd[0] = 0; wcat(cmd, u"\""); wcat(cmd, exe); wcat(cmd, u"\" "); wcat_a(cmd, args);
    SetEnvironmentVariableW(u"MPT_CHILD", u"1");                /* the child keeps this process's data folder */
    if (!CreateProcessW(exe, cmd, NULL, NULL, 1, 0, NULL, NULL, &si, &pi)) return -1;
    WaitForSingleObject(pi.process, INFINITE);
    GetExitCodeProcess(pi.process, &code);
    CloseHandle(pi.process); CloseHandle(pi.thread);
    return (int)code;
}
/* Start the game stand-in again as `run <end> <ms>`. exe: NULL = this program, else the copy with the 1 s proxy build. */
static int run_child(const char *end, long linger_ms, const WCHAR *exe)
{
    char a[60]; snprintf(a, sizeof a, "run %s %ld", end, linger_ms);
    return spawn(exe, a);
}
static int run_sub(const char *name) { int r = spawn(NULL, name); return r < 0 ? 100 : r; }   /* a case that must own its process */

/* ---- child that plays one game start ---- */
static int mode_run(const char *end, long linger_ms)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    if (!strcmp(end, "early")) TerminateProcess(GetCurrentProcess(), 0);   /* dies before InitFlat, like a crash while the game loads */
    SteamAPI_InitFlat(NULL);
    wait_state();
    Sleep((DWORD)linger_ms);
    if (!strcmp(end, "clean")) { SteamAPI_Shutdown(); ExitProcess(0); }   /* a normal end: detach routines run, threads may be alive */
    TerminateProcess(GetCurrentProcess(), 0);                   /* "crash": no Shutdown, nothing runs, like a dead game */
    return 0;
}

/* ---- case callbacks ---- */
static int cb_is(const mpnet_cb *c, int32_t id, uint32_t len, uint8_t byte)
{
    if (c->id != id || c->len != len) return 0;
    for (uint32_t i = 0; i < len; i++) if (c->data[i] != (uint8_t)(byte + i)) return 0;
    return 1;
}
static int pump(void) { int n = 0; unsigned char msg[24]; while (SteamAPI_ManualDispatch_GetNextCallback(1, msg)) n++; return n; }
static int case_callbacks(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    fresh(); install("1.0", 1);
    CHECK(SteamAPI_InitFlat(NULL) == 0 && state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    CHECK(h != NULL);
    if (!h) return fails;
    CHECK(h->abi == MPNET_ABI && h->steam_init == 0 && h->ctx && h->steam_sym && h->steam_enter && h->steam_leave && h->cb_take);
    CHECK(h->chan_take && h->chan_put && h->chan_msg_max == MP_CHAN_MSG_MAX && h->reserved == 0);   /* memory channel on Windows */
    CHECK(h->data_dir && !strcmp(h->data_dir, dir8) && h->log.sink && h->log.min_level == MP_LOG_INFO);

    /* the channel pair before the mod's first mp| call: nothing to take, nothing accepted, no crash; afterwards both directions */
    uint8_t m[64];
    CHECK(h->chan_take(h->ctx, m, sizeof m) == 0 && h->chan_put(h->ctx, (const uint8_t *)"early", 5) == -1);
    us = SteamAPI_SteamUserStats_v013();
    CHECK(!SteamAPI_ISteamUserStats_SetAchievement(us, "mp|io|{\"t\":1}"));
    CHECK(h->chan_take(h->ctx, m, sizeof m) == 7 && !memcmp(m, "{\"t\":1}", 7) && h->chan_take(h->ctx, m, sizeof m) == 0);
    CHECK(h->chan_put(h->ctx, (const uint8_t *)"pong", 4) == 0 && !SteamAPI_ISteamUserStats_SetAchievement(us, "mp|io|"));
    WCHAR slot[64];
    DWORD sn = GetEnvironmentVariableW(u"MOMI_MP_IN", slot, 64);
    CHECK(sn > 5 && sn < 64 && slot[0] == MP_CHAN_SEP && slot[sn - 5] == MP_CHAN_SEP && slot[sn - 4] == 'p' && slot[sn - 1] == 'g');

    /* steam_sym: the real library, never the proxy, never what belongs to the game */
    void *deck = h->steam_sym(h->ctx, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck");
    CHECK(deck != NULL && deck == GetProcAddress(orig, "SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck"));
    void *hooked = GetProcAddress(proxy, "SteamAPI_ISteamUserStats_SetAchievement");   /* what the game gets: the proxy's hook */
    void *real = h->steam_sym(h->ctx, "SteamAPI_ISteamUserStats_SetAchievement");
    CHECK(real != NULL && hooked != NULL && real != hooked && real == GetProcAddress(orig, "SteamAPI_ISteamUserStats_SetAchievement"));
    const char *denied[] = { "SteamAPI_InitFlat", "SteamAPI_Shutdown", "SteamAPI_ManualDispatch_Init", "SteamAPI_ManualDispatch_RunFrame",
        "SteamAPI_ManualDispatch_GetNextCallback", "SteamAPI_ManualDispatch_FreeLastCallback", "SteamAPI_ManualDispatch_GetAPICallResult",
        "no_such_symbol_at_all", "stub_set", "", NULL };
    for (int i = 0; denied[i]; i++) CHECK(h->steam_sym(h->ctx, denied[i]) == NULL);
    CHECK(h->steam_sym(h->ctx, NULL) == NULL);
    char longname[400]; memset(longname, 'S', sizeof longname - 1); longname[sizeof longname - 1] = 0;
    CHECK(h->steam_sym(h->ctx, longname) == NULL);

    /* ring: the three ids are copied (cut at 312 bytes), everything else only passes through */
    mpnet_cb cb;
    CHECK(!h->cb_take(h->ctx, &cb));
    *stub_script_n = 0; *stub_script_pos = 0;
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1251, 136, 1, 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1252, 600, 2, 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 337, 264, 3, 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 4711, 50, 4, 0 };     /* not ours */
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1251, 0, 5, 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 337, -5, 6, 0 };      /* nonsense size: no bytes, no crash */
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 337, 24, 7, 1 };      /* NULL param */
    CHECK(pump() == 7);                                                        /* the hook returns what Steam returned */
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1251, 136, 1) && cb.dropped == 0);
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1252, 312, 2));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 264, 3));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 1251, 0, 0));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 0, 0));
    CHECK(h->cb_take(h->ctx, &cb) && cb_is(&cb, 337, 0, 0));
    CHECK(!h->cb_take(h->ctx, &cb));

    /* full ring: 16 slots, the newest are lost and counted, never waited for */
    *stub_stream = 20; *stub_stream_pos = 0;
    CHECK(pump() == 20);
    for (int i = 0; i < 16; i++) {
        int ok = h->cb_take(h->ctx, &cb);
        CHECK(ok && cb.id == 337 && cb.len == 264 && cb.dropped == 4 && cb.data[0] == i);
    }
    CHECK(!h->cb_take(h->ctx, &cb));
    *stub_stream = 23; CHECK(pump() == 3);                                    /* free again; the count only ever grows */
    CHECK(h->cb_take(h->ctx, &cb) && cb.data[0] == 20 && cb.dropped == 4);
    CHECK(h->cb_take(h->ctx, &cb) && h->cb_take(h->ctx, &cb) && !h->cb_take(h->ctx, &cb));

    /* the net thread takes while the game thread pumps: nothing lost without being counted, order kept */
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    long long (*taken)(void) = (long long (*)(void))fake_sym("1.0", "fakenet_taken");
    long long (*seqerr)(void) = (long long (*)(void))fake_sym("1.0", "fakenet_seq_errors");
    unsigned (*lastdrop)(void) = (unsigned (*)(void))fake_sym("1.0", "fakenet_last_dropped");
    CHECK(set_work && taken && seqerr && lastdrop);
    if (set_work && taken && seqerr && lastdrop) {
        long long t0 = taken(), pushed = 30000;
        set_work(3);                                                           /* cb_take loop and steam_enter/leave loop */
        *stub_stream = *stub_stream_pos + pushed; CHECK(pump() == pushed);
        long long last = -1;
        for (int i = 0; i < 400 && taken() != last; i++) { last = taken(); Sleep(5); }   /* until the ring is drained */
        *stub_stream = *stub_stream_pos + 1; CHECK(pump() == 1);              /* one more into an empty ring carries the final count */
        for (int i = 0; i < 400 && taken() == last; i++) Sleep(5);
        long long t1 = taken() - t0;
        CHECK(t1 > 0 && t1 + (long long)lastdrop() - 4 == pushed + 1);
        CHECK(seqerr() == 0);
        say("[callbacks] %d pushed, %d taken, %d lost and counted, order errors %d\n", (int)pushed + 1, (int)t1, (int)lastdrop() - 4, (int)seqerr());
        set_work(0);
    }
    SteamAPI_Shutdown();
    CHECK(*stub_shutdown == 1);
    return fails;
}

/* ---- case shutdown (one sub-process per situation) ---- */
static int elapsed_shutdown(void) { uint64_t t0 = now_ms(); SteamAPI_Shutdown(); return (int)(now_ms() - t0); }
static int dead_for_good(const mp_host *h) { return !h->steam_enter(h->ctx) && !h->steam_enter(h->ctx) && !h->steam_enter(h->ctx); }

static int sd_clean(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    CHECK(h && set_work);
    if (!h || !set_work) return fails;
    set_work(2);                                                               /* the net thread keeps taking steam_mu */
    Sleep(50);
    *stub_script_n = 0; *stub_script_pos = 0;
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1251, 136, 1, 0 };     /* the partner asks again while we let go */
    int ms = elapsed_shutdown();
    CHECK(ms >= 950 && ms < 1700);                                             /* about 1 s of Steam callbacks before the real Shutdown */
    CHECK(*stub_shutdown == 1);
    CHECK(*stub_runframe >= 20 && *stub_late == 0 && *stub_free >= 1);
    CHECK(*stub_closed == 1);                                                  /* that request was closed, not left open */
    CHECK(count_of("fakenet.log", "start mpnet-1.0.dll") == 1 && count_of("fakenet.log", "stop mpnet-1.0.dll enter=1") == 1);   /* stop came before steam_dead */
    CHECK(count_of("fakenet.log", "overlap") == 0);
    CHECK(dead_for_good(h));
    CHECK(!there("net\\running"));                                              /* clean stop: marker gone ... */
    CHECK(is("net\\last_good", "1.0\n"));                                      /* ... and this version is the one to roll back to */
    say("[shutdown] clean: hook took %d ms\n", ms);
    return fails;
}
static int sd_hang(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"FAKENET_BAD", u"hang@1.0");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    const mp_host *h = fake_host("1.0");
    int ms = elapsed_shutdown();
    CHECK(ms >= 450 && ms < 1000);                                             /* waits its 500 ms, no callbacks after that */
    CHECK(*stub_shutdown == 0);                                                /* a net part still running keeps its sessions: Steam is left to the process end */
    CHECK(h && dead_for_good(h));
    CHECK(there("net\\running") && !there("net\\last_good"));                   /* not a clean stop */
    say("[shutdown] hang: hook took %d ms\n", ms);
    return fails;
}
static int sd_held(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"FAKENET_HOLD_STEAM", u"1");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    Sleep(50);                                                                 /* the net thread now holds steam_mu for good */
    const mp_host *h = fake_host("1.0");
    int ms = elapsed_shutdown();
    CHECK(ms < 1000);                                                          /* neither the stop nor the hook wait for a dead holder */
    CHECK(*stub_shutdown == 0 && *stub_runframe == 0);                         /* the holder may sit in a Steam call: no real Shutdown */
    CHECK(count_of("shim.log", "real Shutdown skipped") == 1);
    CHECK(h && dead_for_good(h));
    say("[shutdown] held lock: hook took %d ms\n", ms);
    return fails;
}
static int sd_loading(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"FAKENET_LOAD_DELAY_MS", u"2000");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    Sleep(200);                                                 /* the load thread sits in LoadLibraryExW and holds the loader lock */
    int ms = elapsed_shutdown();                                /* the hook must not need that lock (no GetProcAddress in it) */
    CHECK(ms < 300 && *stub_shutdown == 1);
    uint64_t t0 = now_ms();
    GetModuleHandleW(u"kernel32.dll");                          /* under Wine this waits for the loader lock: how long the load thread still held it */
    int held = (int)(now_ms() - t0);
    Sleep(2300);
    CHECK(count_of("fakenet.log", "start") == 0);                              /* mpnet_start never ran after Shutdown */
    CHECK(!there("net\\running"));
    say("[shutdown] while loading: hook took %d ms, the loader lock stayed busy for another %d ms\n", ms, held);
    return fails;
}
static int sd_starting(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"FAKENET_START_DELAY_MS", u"300");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    for (int i = 0; i < 300 && count_of("fakenet.log", "start") == 0; i++) Sleep(5);
    CHECK(count_of("fakenet.log", "start") == 1);                              /* mpnet_start is running now */
    int ms = elapsed_shutdown();
    CHECK(ms > 1100 && ms < 1900 && *stub_shutdown == 1);
    CHECK(count_of("fakenet.log", "stop mpnet-1.0.dll") == 1 && count_of("fakenet.log", "overlap") == 0);   /* stop only after start returned */
    CHECK(!there("net\\running"));
    say("[shutdown] while starting: hook took %d ms\n", ms);
    return fails;
}
/* A net part that does not stop (hang) while its thread keeps calling Steam: no call may overlap the real Shutdown (S23a A0.4, red
 * without the lock). Since the net part did not stop, the real Shutdown stays out either way (its sessions may still be open);
 * steam_dead still denies the thread every later call. */
static int sd_calls_with(const WCHAR *call_ms, int call_n, int want_shutdown)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"FAKENET_BAD", u"hang@1.0");
    SetEnvironmentVariableW(u"STUB_CALL_MS", call_ms); SetEnvironmentVariableW(u"STUB_SHUTDOWN_MS", u"100");
    fresh(); install("1.0", 1);
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    void (*set_work)(int) = (void (*)(int))fake_sym("1.0", "fakenet_set_work");
    long long (*denied)(void) = (long long (*)(void))fake_sym("1.0", "fakenet_steam_denied");
    CHECK(set_work && denied);
    if (!set_work || !denied) return fails;
    set_work(4);
    Sleep(80);
    int ms = elapsed_shutdown();
    Sleep((DWORD)call_n + 300);                                                /* the thread keeps trying after the hook */
    CHECK(*stub_overlap == 0);
    CHECK(*stub_shutdown == want_shutdown);
    CHECK(denied() > 0);
    say("[shutdown] calls of %d ms: hook took %d ms, real Shutdown %d, overlaps %d\n", call_n, ms, *stub_shutdown, *stub_overlap);
    return fails;
}
/* AP-23: a staged update at a clean Shutdown starts the install helper (rundll32 with the net part, after the game ended).
 * SystemRoot points nowhere here: the start is logged and fails, nothing runs. */
static int sd_update(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"SystemRoot", u"C:\\nowhere");
    fresh(); install("1.0", 1);
    CreateDirectoryW(wp("update"), NULL); put("update\\staged.json", "{}");
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    elapsed_shutdown();
    CHECK(count_of("shim.log", "install helper: install mpnet-1.0.dll") == 1);
    return fails;
}
/* AP-56: "Update now" (the mod wrote update_now in the game): the helper is asked to start the game again after the install; a
 * stale update_now from a game that never reached its Shutdown goes at InitFlat */
static int sd_update_now(void)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"SystemRoot", u"C:\\nowhere");
    fresh(); install("1.0", 1);
    CreateDirectoryW(wp("update"), NULL); put("update\\staged.json", "{}"); put("update_now", "1");
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0") && !there("update_now"));
    put("update_now", "1");
    elapsed_shutdown();
    CHECK(count_of("shim.log", "install helper: relaunch mpnet-1.0.dll") == 1 && !there("update_now"));
    return fails;
}
/* B7: a partner's pictures set that was not built yet starts the helper in art mode; a built one (art_rx.built = art_rx.sha) does not, a
 * build that was cut off (art_rx.running) does, and a staged update is installed first */
static int sd_art_case(int built, int running, int staged, const char *want, int times)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0"); SetEnvironmentVariableW(u"SystemRoot", u"C:\\nowhere");
    fresh(); install("1.0", 1);
    put("art_rx.zip", "x"); put("art_rx.sha", "abc\n");
    if (built) put("art_rx.built", "abc\n");
    if (running) put("art_rx.running", "1");
    if (staged) { CreateDirectoryW(wp("update"), NULL); put("update\\staged.json", "{}"); }
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0") && there("art_helper"));
    elapsed_shutdown();
    CHECK(count_of("shim.log", want) == times);
    if (staged) CHECK(count_of("shim.log", "install helper: art") == 0);   /* an update goes first */
    return fails;
}
/* B7: MOMI rewrites assets.zip in place. A cut art run leaves art_rx.running and assets.zip.artbak: this game's start puts the copy back
 * (the helper that held the game lock is done by then); without art_rx.running a copy is left alone */
static WCHAR *exe_file(const char *name)
{
    static WCHAR b[900];
    b[0] = 0; wcat(b, exedir); wcat(b, u"\\"); wcat_a(b, name);
    return b;
}
static void put_exe(const char *name, const char *text)
{
    DWORD w;
    HANDLE h = CreateFileW(exe_file(name), GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) { say("note: cannot write %s\n", name); return; }
    WriteFile(h, text, (DWORD)strlen(text), &w, NULL);
    CloseHandle(h);
}
static int exe_text_is(const char *name, const char *text)
{
    char b[64]; DWORD n = 0;
    HANDLE h = CreateFileW(exe_file(name), GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    if (!ReadFile(h, b, sizeof b - 1, &n, NULL)) n = 0;
    CloseHandle(h);
    b[n] = 0;
    return strcmp(b, text) == 0;
}
static int sd_art_repair_case(int running)
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    fresh(); install("1.0", 1);
    put_exe("assets.zip", "half"); put_exe("assets.zip.artbak", "whole");
    if (running) put("art_rx.running", "1");
    SteamAPI_InitFlat(NULL);
    CHECK(state_is("up", "1.0"));
    if (running) {
        CHECK(exe_text_is("assets.zip", "whole") && GetFileAttributesW(exe_file("assets.zip.artbak")) == INVALID_FILE_ATTRIBUTES);
        CHECK(there("art_rx.running") && count_of("shim.log", "assets.zip put back") == 1);   /* the helper at this game's end finishes the repair */
    } else
        CHECK(exe_text_is("assets.zip", "half") && exe_text_is("assets.zip.artbak", "whole"));
    elapsed_shutdown();
    DeleteFileW(exe_file("assets.zip")); DeleteFileW(exe_file("assets.zip.artbak"));
    return fails;
}
static int sd_art_repair(void) { return sd_art_repair_case(1); }
static int sd_art_repair_not(void) { return sd_art_repair_case(0); }
static int sd_art(void) { return sd_art_case(0, 0, 0, "install helper: art mpnet-1.0.dll", 1); }
static int sd_art_built(void) { return sd_art_case(1, 0, 0, "install helper: art", 0); }
static int sd_art_cut(void) { return sd_art_case(1, 1, 0, "install helper: art mpnet-1.0.dll", 1); }
static int sd_art_staged(void) { return sd_art_case(0, 0, 1, "install helper: install mpnet-1.0.dll", 1); }
static int sd_calls(void) { return sd_calls_with(u"30", 30, 0); }
static int sd_slowcall(void) { return sd_calls_with(u"1500", 1500, 0); }
static int case_shutdown(void)
{
    const char *subs[] = { "sd-update", "sd-update-now", "sd-art", "sd-art-built", "sd-art-cut", "sd-art-staged", "sd-art-repair", "sd-art-repair-not", "sd-clean", "sd-hang", "sd-held", "sd-loading", "sd-starting", "sd-slowcall",
                           "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls", "sd-calls" };
    for (unsigned i = 0; i < sizeof subs / sizeof *subs; i++) {
        int f = run_sub(subs[i]);
        if (f) say("FAIL %s: %d checks\n", subs[i], f);
        fails += f; checks++;
    }
    return fails;
}

/* ---- case rollback ---- */
static int case_rollback(void)
{
    WCHAR stable[600];                                          /* the same program next to a proxy built with MP_NET_STABLE_S=1 */
    stable[0] = 0; wcat(stable, exedir); wcat(stable, u"\\stable\\FieldsOfMistria.exe");
    CHECK(GetFileAttributesW(stable) != INVALID_FILE_ATTRIBUTES);
    /* a version that proved itself becomes net\last_good; a new one that dies early is replaced by it at once */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("up", "1.0") && !there("net\\running") && is("net\\last_good", "1.0\n"));
    install("2.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0);
    CHECK(state_is("up", "2.0") && is("net\\running", "2.0 0\n"));
    CHECK(is("net\\last_good", "1.0\n"));
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("rollback", "1.0"));
    CHECK(is("net\\current", "1.0\n"));
    CHECK(count_of("fakenet.log", "start mpnet-2.0.dll") == 1 && count_of("fakenet.log", "start mpnet-1.0.dll") == 2);
    CHECK(!there("net\\running"));
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "1.0"));         /* and it stays on 1.0 */

    /* no good version to fall back to: two early unclean ends in a row switch the net part off, the game runs solo */
    fresh(); install("3.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0 && state_is("up", "3.0"));
    CHECK(run_child("crash", 0, NULL) == 0 && state_is("up", "3.0"));          /* one strike is not enough */
    CHECK(is("net\\running", "3.0 1\n"));
    CHECK(run_child("clean", 0, NULL) == 0);
    CHECK(state_is("inactive", NULL) && count_of("fakenet.log", "start mpnet-3.0.dll") == 2);   /* not loaded the third time */
    CHECK(is("net\\running", "3.0 1\n"));                                       /* stays until the owner resets it */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("inactive", NULL));
    DeleteFileW(wp("net\\running"));                                            /* what the repair step of the setup will do */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "3.0") && !there("net\\running"));

    /* a run that lasts long enough clears the marker and the count, even when the game dies later */
    fresh(); install("4.0", 1);
    CHECK(run_child("crash", 0, NULL) == 0 && is("net\\running", "4.0 0\n"));
    CHECK(run_child("crash", 2400, stable) == 0 && state_is("up", "4.0"));     /* MP_NET_STABLE_S is 1 in that build */
    CHECK(!there("net\\running") && is("net\\last_good", "4.0\n"));
    CHECK(run_child("crash", 0, NULL) == 0 && is("net\\running", "4.0 0\n"));   /* count started again */

    /* a file net.running in the game's data tree (where the game's own file calls may write; ".\\" is dirw) is not the marker:
     * it neither rolls an update back nor switches the net part off */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && is("net\\last_good", "1.0\n"));
    install("2.0", 1); put(".\\net.running", "2.0 0\n");
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "2.0") && is("net\\current", "2.0\n"));
    put(".\\net.running", "x 1\n");
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "2.0") && is(".\\net.running", "x 1\n"));

    /* an update that must not be undone (a security fix) takes net\last_good and the old file away: an early unclean end then
     * stays on the new version, the old one never runs again */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && is("net\\last_good", "1.0\n"));
    install("2.0", 1); DeleteFileW(wp("net\\last_good")); DeleteFileW(wp("net\\mpnet-1.0.dll"));
    CHECK(run_child("crash", 0, NULL) == 0 && is("net\\running", "2.0 0\n"));
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "2.0") && is("net\\current", "2.0\n"));
    CHECK(count_of("fakenet.log", "start mpnet-1.0.dll") == 1 && is("net\\last_good", "2.0\n"));
    /* AP-23 LD2: update\installed.pending ("<n> <version>", written by the install) counts the starts after an install; a start that
     * proves itself removes it, the third start without that hands the install to the helper's undo (after this game ended) */
    WCHAR sysroot[300];
    DWORD sr = GetEnvironmentVariableW(u"SystemRoot", sysroot, 300);
    SetEnvironmentVariableW(u"SystemRoot", u"C:\\nowhere");
    fresh(); install("1.0", 1);
    CreateDirectoryW(wp("update"), NULL); put("update\\installed.pending", "1 1.0\n");
    CHECK(run_child("early", 0, NULL) == 0 && is("update\\installed.pending", "2 1.0\n"));   /* counted before InitFlat */
    CHECK(count_of("shim.log", "install helper: undo") == 0);
    CHECK(run_child("crash", 0, NULL) == 0 && is("update\\installed.pending", "3 1.0\n"));   /* counted once, not again at InitFlat */
    CHECK(count_of("shim.log", "install helper: undo mpnet-1.0.dll") == 1);
    fresh(); install("1.0", 1);                                 /* two early ends left the net part off: a fresh start */
    CreateDirectoryW(wp("update"), NULL); put("update\\installed.pending", "1 1.0\n");
    CHECK(run_child("clean", 0, NULL) == 0 && !there("update\\installed.pending"));
    /* the loader's own rollback to net\last_good after an early end proves nothing about the install (review H1): the count stays */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && is("net\\last_good", "1.0\n"));
    install("2.0", 1);
    CreateDirectoryW(wp("update"), NULL); put("update\\installed.pending", "1 2.0\n");
    CHECK(run_child("crash", 0, NULL) == 0 && is("update\\installed.pending", "2 2.0\n"));
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("rollback", "1.0") && is("update\\installed.pending", "3 2.0\n"));
    put("update\\installed.pending", "2 ..\\evil\n");                  /* a version that is no file name part: counted, never loaded */
    CHECK(run_child("crash", 0, NULL) == 0 && count_of("shim.log", "evil") == 0);
    SetEnvironmentVariableW(u"SystemRoot", sr && sr < 300 ? sysroot : NULL);
    return fails;
}

/* ---- case load: the other net= values ---- */
static int case_load(void)
{
    fresh();                                                                   /* nothing installed */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("none", NULL) && !there("net\\running"));
    fresh(); install("1.0", 0); put("net\\current", "..\\evil\n");             /* a name that is not a version */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && count_of("fakenet.log", "start") == 0);
    fresh(); install("1.0", 0); put("net\\current", "9.9\n");                  /* file missing */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net\\running"));
    fresh(); install("1.0", 0); put("net\\mpnet-5.0.dll", "this is not a library"); put("net\\current", "5.0\n");
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net\\running"));
    fresh(); install("1.0", 0); CreateDirectoryW(wp("net\\mpnet-6.0.dll"), NULL); put("net\\current", "6.0\n");   /* a folder of that name */
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net\\running"));

    /* a net part inside the game's data tree (where the game's own file calls may write) is never loaded; ".\\net" is dirw\net */
    WCHAR fake[600];
    fake[0] = 0; wcat(fake, exedir); wcat(fake, u"\\mpnet_fake.dll");
    fresh(); CreateDirectoryW(wp(".\\net"), NULL); CopyFileW(fake, wp(".\\net\\mpnet-1.0.dll"), 0); put(".\\net\\current", "1.0\n");
    CHECK(there(".\\net\\mpnet-1.0.dll") && run_child("clean", 0, NULL) == 0 && state_is("none", NULL) && count_of("fakenet.log", "start") == 0);

    SetEnvironmentVariableW(u"FAKENET_BAD", u"abi@7.0");                       /* net part built for another loader */
    fresh(); install("7.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("abi_mismatch", NULL) && !there("net\\running") && !there("net\\last_good"));
    SetEnvironmentVariableW(u"FAKENET_BAD", u"err@8.0");                       /* mpnet_start fails otherwise */
    fresh(); install("8.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("load_failed", NULL) && !there("net\\running"));
    SetEnvironmentVariableW(u"FAKENET_BAD", u"abi@9.0");                       /* with a good version behind it: back to that one */
    fresh(); install("1.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "1.0"));
    install("9.0", 1);
    CHECK(run_child("clean", 0, NULL) == 0 && state_is("rollback", "1.0") && is("net\\current", "1.0\n"));
    SetEnvironmentVariableW(u"FAKENET_BAD", NULL);

    /* the real net part of today (../net, make win): Windows loads it with the loader's search flags and it starts */
    WCHAR realnet[600];
    realnet[0] = 0; wcat(realnet, exedir); wcat(realnet, u"\\mpnet_real.dll");
    if (GetFileAttributesW(realnet) == INVALID_FILE_ATTRIBUTES) say("[load] real net part not built (make -C ../net win): not checked\n");
    else {
        fresh(); install_from(realnet, "0.9", 1);
        CHECK(run_child("clean", 0, NULL) == 0 && state_is("up", "0.9"));
        CHECK(count_of("shim.log", "cannot load") == 0);
    }
    return fails;
}

/* ---- the channel and the pass-through (real, fake, marker, foreign) ---- */
static unsigned seq_, drop_, count_, msglen_;                   /* slot: SEP proto|seq|drop|count (SEP msg)*; msglen_ = length of the first message */
static WCHAR wslot[MP_CHAN_SLOT_MAX + 8];
static int slot_set(void) { WCHAR t[4]; return GetEnvironmentVariableW(u"MOMI_MP_IN", t, 4) != 0; }
static int slot(void)
{
    DWORD n = GetEnvironmentVariableW(u"MOMI_MP_IN", wslot, MP_CHAN_SLOT_MAX + 8), i = 1;
    unsigned v[4] = { 0, 0, 0, 0 };
    if (!n || n >= MP_CHAN_SLOT_MAX + 8 || wslot[0] != MP_CHAN_SEP) return 0;
    for (int k = 0; k < 4; k++, i++) {
        if (wslot[i] < '0' || wslot[i] > '9') return 0;
        for (; wslot[i] >= '0' && wslot[i] <= '9'; i++) v[k] = v[k] * 10 + (unsigned)(wslot[i] - '0');
        if (k < 3 && wslot[i] != '|') return 0;
    }
    i--;
    seq_ = v[1]; drop_ = v[2]; count_ = v[3]; msglen_ = 0;
    unsigned seps = 0;
    for (DWORD j = i; j < n; j++) if (wslot[j] == MP_CHAN_SEP) { seps++; if (seps == 2) msglen_ = j - i - 1; }
    if (seps == 1) msglen_ = n - i - 1;
    return v[0] == MP_CHAN_PROTO && seps == count_;
}
static const WCHAR *msg0(void) { DWORD i = 1; while (wslot[i] != MP_CHAN_SEP) i++; return wslot + i + 1; }   /* after a slot() with count_ > 0 */
static unsigned char set(const char *name) { return SteamAPI_ISteamUserStats_SetAchievement(us, name); }
static char big[MP_CHAN_MSG_MAX + 16];
static unsigned char io_n(char fill, unsigned n)                /* "mp|io|!echo " + fill bytes, n = payload length with "!echo " */
{
    memcpy(big, "mp|io|!echo ", 12); memset(big + 12, fill, n - 6); big[6 + n] = 0;
    return set(big);
}

static void inactive_checks(const char *state_word)
{
    char want[96];
    CHECK(SteamAPI_InitFlat(NULL) == 1);
    snprintf(want, sizeof want, "%s pid=%u init=1 net=none\n", state_word, (unsigned)GetCurrentProcessId());
    CHECK(state_word[0] ? wait_state() && strcmp(wait_state(), want) == 0 : !there("shim_state"));
    us = SteamAPI_SteamUserStats_v013();
    CHECK(set("mp|io|!echo x") && *stub_set == 1);              /* forwarded: the stub says true */
    CHECK(!slot_set());
}

static WCHAR *xp(const WCHAR *name);
static int case_plain(const char *mode)
{
    int fake = !strcmp(mode, "fake");
    if (!strcmp(mode, "foreign")) {                             /* not the game: pure pass-through, no files, no slot */
        inactive_checks("");
        CHECK(GetFileAttributesW(dirw) == INVALID_FILE_ATTRIBUTES);
        /* also run in folder measure\: the relay of the live version loads the game's steam_api64.dll and pumps through it */
        CHECK(pump() == 0 && GetFileAttributesW(xp(u"mt_measure.log")) == INVALID_FILE_ATTRIBUTES);
        return fails;
    }
    if (!strcmp(mode, "marker")) {                              /* crash marker from an earlier start: inactive */
        put("shim.starting", "");
        inactive_checks("inactive");
        CHECK(there("shim.starting"));
        return fails;
    }
    /* InitFlat: the real result passes through, shim_state tells the mod whether Steam came up */
    CHECK(!there("shim_state"));
    char err[1024] = "x", want[96];
    if (fake) SetEnvironmentVariableW(u"MP_LAB_FAKE_STEAM", u"1");
    CHECK(SteamAPI_InitFlat(err) == (fake ? 0 : 1));
    CHECK(*stub_init == !fake);
    snprintf(want, sizeof want, "loaded pid=%u init=%d net=none\n", (unsigned)GetCurrentProcessId(), fake ? 0 : 1);
    CHECK(wait_state() && strcmp(wait_state(), want) == 0);

    /* forwarding of everything that is not ours (lab variant: its own fakes answer, the original is never asked) */
    us = SteamAPI_SteamUserStats_v013();
    CHECK(us != NULL && SteamAPI_SteamApps_v009() != NULL);
    CHECK(strcmp(SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamApps_v009()), fake ? "english" : "stubland") == 0);
    CHECK(SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(SteamAPI_SteamUtils_v010()) == !fake);
    CHECK(set("REAL_ACH") == !fake && SteamAPI_ISteamUserStats_StoreStats(us));
    CHECK(*stub_set == !fake && *stub_store == !fake);
    unsigned char a = 1;
    CHECK(SteamAPI_ISteamUserStats_GetAchievement(us, "mp|ping", &a) && !a && *stub_get == !fake);   /* GetAchievement is not hooked */
    CHECK(!set(NULL));
    unsigned char msg[24];
    CHECK(!SteamAPI_ManualDispatch_GetNextCallback(1, msg));    /* no callback waiting: the hook says what the original says */
    int set0 = *stub_set, store0 = *stub_store;

    /* lazy init on the first mp| call: slot appears, crash marker lies until the first echo */
    CHECK(!slot_set() && !there("shim.starting"));
    CHECK(!set("mp|io|") && slot() && seq_ == 0 && drop_ == 0 && count_ == 0);   /* false: no StoreStats from the game */
    CHECK(there("shim.starting"));
    CHECK(!set("mp|io|!echo hello") && slot() && seq_ == 1 && count_ == 1 && msglen_ == 5 && msg0()[0] == 'h' && msg0()[4] == 'o');
    CHECK(!there("shim.starting"));

    /* several messages per call, empty payload, bad command */
    CHECK(!set("mp|io|!echo a\x1e" "bb\x1e" "ccc") && slot() && count_ == 3 && seq_ == 2);
    CHECK(!set("mp|io|") && slot() && count_ == 0 && seq_ == 2);
    CHECK(!set("mp|zz") && !set("mp|") && slot() && count_ == 0 && seq_ == 2);

    /* size limit of the Windows slot: exactly MSG_MAX passes, one byte more is dropped and counted */
    unsigned d0 = drop_;
    CHECK(!io_n('k', MP_CHAN_MSG_MAX) && slot() && count_ == 1 && msglen_ == MP_CHAN_MSG_MAX - 6 && drop_ == d0
          && msg0()[0] == 'k' && msg0()[msglen_ - 1] == 'k');
    CHECK(!io_n('k', MP_CHAN_MSG_MAX + 1) && slot() && count_ == 0 && drop_ == d0 + 1);
    CHECK(*stub_set == set0 && *stub_store == store0);          /* none of the mp| calls reached the original */

    SteamAPI_Shutdown();                                        /* without a net part: straight to the original, once */
    CHECK(*stub_shutdown == !fake);
    return fails;
}

/* ---- case measure: the measuring variant for the two-PC date S23b (measure_proxy.c in folder measure\). It writes mt_measure.log
 * next to the program and does nothing else: no net part, no channel, the mod's calls pass through. ---- */
static WCHAR *xp(const WCHAR *name)                             /* <program folder>\name */
{
    static WCHAR b[2][700]; static int k;
    WCHAR *o = b[k ^= 1];
    o[0] = 0; wcat(o, exedir); wcat(o, u"\\"); wcat(o, name);
    return o;
}
static const char *mlog(void)                                   /* the whole log, "" if there is none */
{
    static char b[65536]; DWORD n = 0;
    HANDLE h = CreateFileW(xp(u"mt_measure.log"), GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) { if (!ReadFile(h, b, sizeof b - 1, &n, NULL)) n = 0; CloseHandle(h); }
    b[n] = 0;
    return b;
}
static long long val(const char *line, const char *key)         /* the number behind key in this line, -2 if the line has no such key */
{
    size_t k = strlen(key);
    for (; line && *line && *line != '\n'; line++) {
        if (strncmp(line, key, k)) continue;
        const char *d = line + k; long long v = 0; int neg = *d == '-';
        for (d += neg; *d >= '0' && *d <= '9'; d++) v = v * 10 + (*d - '0');
        return neg ? -v : v;
    }
    return -2;
}
static const char *wait_mlog(const char *needle)                /* pumps like the game until the log has needle, at most 12 s */
{
    for (uint64_t t0 = now_ms(); now_ms() - t0 < 12000;) {
        const char *hit = find(mlog(), needle);
        if (hit) return hit;
        pump(); Sleep(10);
    }
    return NULL;
}
static int ms_exit(void)                                        /* sub-process: one short game run that ends the way the game does */
{
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    SteamAPI_InitFlat(NULL);
    for (int i = 0; i < 20; i++) { pump(); Sleep(10); }
    SteamAPI_Shutdown();
    return fails;                                               /* entry() calls ExitProcess: the threads are torn down, then the DLLs detach */
}
static int case_measure(void)
{
    char page[4096]; DWORD w = 0;
    DeleteFileW(xp(u"mt_measure.log"));
    /* "the game" holds assets.zip open and mapped: the list one second after the start must name exactly this handle and this view */
    HANDLE z = CreateFileW(xp(u"assets.zip"), GENERIC_READ | GENERIC_WRITE, FILE_SHARE_ALL, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    memset(page, 'z', sizeof page);
    CHECK(z != INVALID_HANDLE_VALUE && WriteFile(z, page, sizeof page, &w, NULL) && w == sizeof page);
    HANDLE map = CreateFileMappingW(z, NULL, 2 /* PAGE_READONLY */, 0, 0, NULL);
    void *view = map ? MapViewOfFile(map, 4 /* FILE_MAP_READ */, 0, 0, 0) : NULL;
    CHECK(view != NULL);
    install("1.0", 1);                                          /* a net part lies ready: the measuring variant must not touch it */
    SetEnvironmentVariableW(u"STUB_INIT", u"0");
    CHECK(SteamAPI_InitFlat(NULL) == 0);

    /* nothing for the mod: an mp| call reaches the original like any other name, no slot appears */
    us = SteamAPI_SteamUserStats_v013();
    int set0 = *stub_set;
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "mp|io|!echo x") == 1 && *stub_set == set0 + 1 && !slot_set());

    /* callbacks whose bytes are "ABCDEFGH...": two at once, 300 ms of pumping, a pause of 400 ms, two more */
    *stub_script_n = 0; *stub_script_pos = 0;
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1251, 136, 'A', 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 4711, 50, 'A', 0 };   /* not ours: counted, never a line */
    CHECK(pump() == 2);
    for (int i = 0; i < 30; i++) { pump(); Sleep(10); }
    Sleep(400);
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 337, 264, 'A', 0 };
    stub_script[(*stub_script_n)++] = (struct stub_cb){ 1251, 136, 'A', 0 };
    CHECK(pump() == 2);

    /* A0.7: the handles and views on assets.zip one second after the start, and again a second later once they are closed */
    const char *zl = wait_mlog(" zip at_ms=");
    char want[40]; snprintf(want, sizeof want, " h=0x%x\n", (unsigned)(uintptr_t)z);
    CHECK(zl && val(zl, " at_ms=") >= 1000 && val(zl, " at_ms=") < 3000 && val(zl, " handles=") == 1 && val(zl, " views=") == 1);
    CHECK(zl && find(zl, want) && find(zl, want) < find(zl, "\n") + 1);
    UnmapViewOfFile(view); CloseHandle(map); CloseHandle(z);
    CHECK(wait_mlog(" handles=0 views=0") != NULL);
    /* the question goes on after "nothing open": a later open is a new line (within 5 s), the same answer again is none */
    z = CreateFileW(xp(u"assets.zip"), GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    CHECK(z != INVALID_HANDLE_VALUE && wait_mlog(" handles=1 views=0") != NULL);
    for (int i = 0; i < 250; i++) { pump(); Sleep(10); }        /* two more questions while it stays open */
    int zips = 0;
    for (const char *q = find(mlog(), " zip at_ms="); q; q = find(q + 1, " zip at_ms=")) zips++;
    CHECK(zips == 3);
    CloseHandle(z);

    SteamAPI_Shutdown();
    const char *l = mlog();
    CHECK(find(l, " start v=1 utc=") && val(find(l, " initflat "), " r=") == 0);
    /* callbacks 1251 and 337 with their distances: the first of an id has none (-1), the second 1251 came 700 ms after the first */
    const char *c1 = find(l, " cb id=1251 size=136 gap_ms=-1 "), *c2 = c1 ? find(c1 + 1, " cb id=1251 size=136 gap_ms=") : NULL;
    CHECK(c1 && c2 && val(c2, " gap_ms=") >= 650 && val(c2, " gap_ms=") < 3000);
    CHECK(find(l, " cb id=337 size=264 gap_ms=-1 ") && !find(l, "id=4711"));
    /* distances of the hook calls: the pause is a line of its own and the largest distance of some second */
    const char *g = find(l, " gap us="), *hb = find(l, " hb s=");
    long long worst = 0, calls = 0;
    for (const char *h = hb; h; h = find(h + 1, " hb s=")) { if (val(h, " gap_max_us=") > worst) worst = val(h, " gap_max_us="); calls += val(h, " calls="); }
    CHECK(g && val(g, " us=") >= 380000 && val(g, " us=") < 3000000);
    CHECK(hb && worst >= 380000 && worst < 3000000 && calls >= 30 && val(hb, " tid=") > 0);
    const char *se = find(l, " shutdown enter ");
    CHECK(se && val(se, " got=") == 4 && val(se, " cb1251=") == 2 && val(se, " cb1252=") == 0 && val(se, " cb337=") == 1 && val(se, " calls=") > 30);
    CHECK(*stub_shutdown == 1 && find(se, " shutdown done "));

    /* no net part, no file of the loader: the installed version was never read or loaded */
    char rel[] = "net\\mpnet-1.0.dll";
    CHECK(!there("shim_state") && !there("net\\running") && !there("shim.log") && !there("shim.starting") && GetModuleHandleW(wp(rel)) == NULL);

    /* the end of a game run: Shutdown hook first, with the measuring thread alive; at the detach the thread is gone */
    CHECK(run_sub("ms-exit") == 0);
    l = mlog();
    const char *st = NULL;
    for (const char *s2 = find(l, " start v=1"); s2; s2 = find(s2 + 1, " start v=1")) st = s2;   /* the sub-process's part of the log */
    const char *e = st ? find(st, " shutdown enter ") : NULL, *d = e ? find(e, " shutdown done ") : NULL, *x = d ? find(d, " detach ") : NULL;
    CHECK(st && st != find(l, " start v=1") && e && d && x);
    CHECK(e && find(e, " thread=alive") && find(e, " thread=alive") < find(e, "\n"));
    CHECK(x && val(x, " exit=") == 1 && find(x, " thread=gone") && val(x, " since_shutdown_ms=") >= 0);

    /* nothing personal: only small letters, digits and = _ . , - (so no path, no drive, no quoted text), none of the callback
     * bytes in any form, no part of the folder this runs in */
    int badchar = 0;
    for (const char *c = l; *c; c++) if (!((*c >= 'a' && *c <= 'z') || (*c >= '0' && *c <= '9') || strchr(" =_.,-\n", *c))) badchar++;
    CHECK(badchar == 0 && strlen(l) > 200);
    CHECK(!find(l, "abcdefgh") && !find(l, "4142434445464748") && !find(l, "4847464544434241") && !find(l, "5208208757389214273")
          && !find(l, "4702394921427289928"));
    int run = 0, longrun = 0;                                   /* a SteamID64 has 17 digits in decimal; no value of the log comes near */
    for (const char *c = l; *c; c++) { run = *c >= '0' && *c <= '9' ? run + 1 : 0; if (run >= 16) longrun = 1; }
    CHECK(!longrun);
    char part[80]; unsigned pn = 0;
    for (unsigned i = 0;; i++) {
        WCHAR c = exedir[i];
        if (c && c != '\\' && c != '/') { if (pn < sizeof part - 1) part[pn++] = (char)(c >= 'A' && c <= 'Z' ? c + 32 : c); continue; }
        part[pn] = 0;
        if (pn >= 3 && find(l, part)) { fails++; say("FAIL: the log carries the folder name %s\n", part); }
        pn = 0;
        if (!c) break;
    }
    checks++;
    return fails;
}

/* ---- case forwarders: here steam_api64_orig.dll is the game's real DLL (folder depot\). Nothing of Steam is called. ---- */
static int case_forwarders(void)
{
    const uint8_t *b = (const uint8_t *)proxy;                  /* the export directory of the loaded proxy: every name it exports */
    const uint32_t *e = (const uint32_t *)(b + *(const uint32_t *)(b + *(const uint32_t *)(b + 0x3c) + 24 + 112));
    uint32_t n = e[6], fw = 0, code = 0, bad = 0;               /* NumberOfNames; AddressOfNames is e[8] */
    for (uint32_t i = 0; i < n; i++) {
        const char *name = (const char *)(b + ((const uint32_t *)(b + e[8]))[i]);
        void *p = GetProcAddress(proxy, name), *o = GetProcAddress(orig, name);
        if (p && p == o) fw++;                                  /* the loader followed the forwarder into the original */
        else if (p && (o || !strcmp(name, "mp_shim_marker"))) code++;   /* a hook: the proxy's own code in front of the original's */
        else { bad++; say("FAIL export %s: proxy %p, original %p\n", name, p, o); }
    }
    CHECK(bad == 0 && code == 5 && fw == n - 5);
    say("[forwarders] %u names: %u resolve to the same address as in the original, %u are the proxy's own (4 hooks, the marker), %u wrong\n", n, fw, code, bad);
    return fails;
}

static int run(void)
{
    /* command line: "<program>" mode [end] [ms] */
    static char arg[3][40];
    const WCHAR *c = GetCommandLineW();
    if (*c == '"') { for (c++; *c && *c != '"'; c++) {} if (*c) c++; } else while (*c && *c != ' ') c++;
    for (int k = 0; k < 3; k++) {
        while (*c == ' ') c++;
        for (int i = 0; *c && *c != ' ' && i < 39; i++) arg[k][i] = (char)*c++;
    }
    const char *mode = arg[0][0] ? arg[0] : "real";

    DWORD n = GetModuleFileNameW(NULL, exedir, 400);
    while (n && exedir[n - 1] != '\\' && exedir[n - 1] != '/') n--;
    if (!n) { say("cannot find my own folder\n"); return 99; }
    exedir[n - 1] = 0;
    WCHAR t[4], lad[600];
    if (!GetEnvironmentVariableW(u"MPT_CHILD", t, 4)) {         /* a top-level case: its own, empty %LOCALAPPDATA% */
        lad[0] = 0; wcat(lad, exedir); wcat(lad, u"\\d");
        CreateDirectoryW(lad, NULL);
        wcat(lad, u"\\"); wcat_a(lad, mode);
        rm_tree(lad);
        CreateDirectoryW(lad, NULL);
        SetEnvironmentVariableW(u"LOCALAPPDATA", lad);
    } else if (!GetEnvironmentVariableW(u"LOCALAPPDATA", lad, 600)) return 98;
    dirw[0] = 0; wcat(dirw, lad); wcat(dirw, u"\\FieldsOfMistria\\momi_mp");
    appw[0] = 0; wcat(appw, lad); wcat(appw, u"\\MistriaMultiplayer");
    for (unsigned i = 0; i <= wlen(dirw); i++) dir8[i] = (char)dirw[i];
    if (strcmp(mode, "foreign") && strcmp(mode, "run")) {       /* the folder a mod would have made; the foreign case proves the proxy makes none */
        WCHAR g[700];
        g[0] = 0; wcat(g, lad); wcat(g, u"\\FieldsOfMistria");
        CreateDirectoryW(g, NULL); CreateDirectoryW(dirw, NULL); CreateDirectoryW(appw, NULL);   /* appw: the setup's folder */
    }

    proxy = GetModuleHandleW(u"steam_api64.dll");
    orig = GetModuleHandleW(u"steam_api64_orig.dll");
    if (!orig) orig = LoadLibraryW(u"steam_api64_orig.dll");    /* lab variant: nothing forwards, so nothing loaded it yet */
    CHECK(proxy != NULL && orig != NULL);
    CHECK(proxy && GetProcAddress(proxy, "mp_shim_marker") != NULL);   /* it is our proxy that the program got */
    CHECK(!slot_set());                                         /* loading the proxy does nothing */
    if (!proxy || !orig) return fails;
    if (!strcmp(mode, "forwarders")) { case_forwarders(); say("[%s] %d checks, %d failed\n", mode, checks, fails); return fails; }
    stub_set = GetProcAddress(orig, "stub_set"); stub_get = GetProcAddress(orig, "stub_get"); stub_store = GetProcAddress(orig, "stub_store");
    stub_init = GetProcAddress(orig, "stub_init"); stub_shutdown = GetProcAddress(orig, "stub_shutdown");
    stub_script_n = GetProcAddress(orig, "stub_script_n"); stub_script_pos = GetProcAddress(orig, "stub_script_pos");
    stub_stream = GetProcAddress(orig, "stub_stream"); stub_stream_pos = GetProcAddress(orig, "stub_stream_pos");
    stub_script = GetProcAddress(orig, "stub_script");
    stub_runframe = GetProcAddress(orig, "stub_runframe"); stub_free = GetProcAddress(orig, "stub_free");
    stub_closed = GetProcAddress(orig, "stub_closed"); stub_overlap = GetProcAddress(orig, "stub_overlap"); stub_late = GetProcAddress(orig, "stub_late");
    if (!stub_set || !stub_get || !stub_store || !stub_init || !stub_shutdown || !stub_script_n || !stub_script_pos || !stub_stream
        || !stub_stream_pos || !stub_script) { say("steam_api64_orig.dll is not the test stub\n"); return 97; }

    static const struct { const char *name; int (*fn)(void); } cases[] = {
        { "callbacks", case_callbacks }, { "shutdown", case_shutdown }, { "rollback", case_rollback }, { "load", case_load },
        { "sd-update", sd_update }, { "sd-update-now", sd_update_now }, { "sd-art", sd_art }, { "sd-art-built", sd_art_built }, { "sd-art-cut", sd_art_cut }, { "sd-art-staged", sd_art_staged }, { "sd-art-repair", sd_art_repair }, { "sd-art-repair-not", sd_art_repair_not }, { "sd-clean", sd_clean }, { "sd-hang", sd_hang }, { "sd-held", sd_held }, { "sd-loading", sd_loading }, { "sd-starting", sd_starting },
        { "sd-calls", sd_calls }, { "sd-slowcall", sd_slowcall },
        { "measure", case_measure }, { "ms-exit", ms_exit },
    };
    if (!strcmp(mode, "run")) {
        long ms = 0;
        for (const char *d = arg[2]; *d >= '0' && *d <= '9'; d++) ms = ms * 10 + (*d - '0');
        return mode_run(arg[1][0] ? arg[1] : "clean", ms);
    }
    unsigned i = 0;
    for (; i < sizeof cases / sizeof *cases; i++)
        if (!strcmp(mode, cases[i].name)) { cases[i].fn(); break; }
    if (i == sizeof cases / sizeof *cases) case_plain(mode);
    say("[%s] %d checks, %d failed\n", mode, checks, fails);
    return fails > 255 ? 255 : fails;
}

__attribute__((no_stack_protector)) void entry(void)
{
    mp_rt_init();
    ExitProcess((unsigned)run());
}
