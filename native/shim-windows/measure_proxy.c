/* steam_api64.dll, MEASURING variant for the two-PC date S23b (plan step S23b, gates A0.3, A0.4 and A0.7 on Windows). Built like the
 * proxy steam_api64_proxy.c (same flags, same export list, same checks: Makefile), but it only writes a log: no net part, no channel,
 * no file of the loader, nothing the mod could notice. The real DLL lies next to it as steam_api64_orig.dll. Never part of a release.
 *
 * The log is mt_measure.log next to the game's EXE, one line per event, "<ms since this DLL was loaded> <event> key=value ...":
 *   start v=1 utc=HHMMSS                      first SteamAPI_InitFlat of the game process; the only wall clock in the log
 *   initflat r=<result> dur_us= tid=          the real InitFlat (0 = Steam is up)
 *   zip at_ms= took_ms= handles=<n> views=<n> [h=0x..,0x..]
 *                                             A0.7: file handles and mapped views of this process on a file named assets.zip. Asked first
 *                                             one second after the load of this DLL (at_ms counts from there, not from InitFlat), then
 *                                             once a second while something is open (30 times at most), else every 5 s until the process
 *                                             ends. A line is written for the first answer and for every answer that differs from the
 *                                             one before: no later zip line = assets.zip was never seen open again.
 *   hb s=<n> calls= got= gap_max_us= tid=     about once a second: calls of the GetNextCallback hook, how many returned a callback, the
 *                                             largest distance between two calls, the thread of the last call
 *   gap us=<n>                                a distance of at least 100 ms between two hook calls, written by the call that ended it
 *   cb id=<1251|1252|337> size= gap_ms= n=    one of the three callbacks the loader takes; gap_ms = time since the last one of this id
 *                                             (-1: the first), n = its running number. Never a byte of the callback itself.
 *   shutdown enter tid= thread= calls= got= cb1251= cb1252= cb337= scan=    the Shutdown hook, before the real call
 *   shutdown done dur_us= thread=             after it; thread = alive|gone|none, the state of the hb thread
 *   detach exit=<1 process ends|0 unloaded> thread= beat_age_ms= since_shutdown_ms=
 *                                             DllMain(DLL_PROCESS_DETACH). No such line: the process was killed, or it ended while a
 *                                             thread that Windows had already removed held a system lock.
 * Nothing personal can get into the log: it has no path, no name and no byte of a callback (callbacks 1251 and 337 carry SteamIDs),
 * only numbers and the fixed words above (harness_win.c, case measure, checks every character).
 *
 * Only in FieldsOfMistria.exe; any other process gets pure pass-through. All work starts in the InitFlat hook, never in DllMain. */
#include "../net/mpnet.h"
#include "../net/win/winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#define ORIG_NAME u"steam_api64_orig.dll"
#define GAME_EXE u"\\fieldsofmistria.exe"          /* compared case-insensitively */
#define ZIP_TAIL u"\\assets.zip"
#define LOG_NAME u"mt_measure.log"
#define PATH_W 600
#define LOG_LINES_MAX 200000                       /* about two days of hb lines; then the log stops growing */
#define CB_LINES_MAX 5000u                         /* per callback id; the counts in the shutdown line go on */
#define GAP_LINE_US 100000u
#define ZIP_SCANS 30
#define ZIP_IDLE_US 5000000u                       /* shortcut: a sample; an open and close between two questions is not seen, a file hook if that ever matters */
#define SCAN_MAX 0x10000u                          /* handle values are small multiples of 4; 16 384 of them are asked */

IMP void *WINAPI GetProcAddress(HANDLE, const char *);
IMP DWORD WINAPI GetFileType(HANDLE);
IMP DWORD WINAPI GetFinalPathNameByHandleW(HANDLE, WCHAR *, DWORD, DWORD);
IMP DWORD WINAPI WaitForSingleObject(HANDLE, DWORD);
IMP size_t WINAPI VirtualQuery(const void *, void *, size_t);
IMP DWORD WINAPI K32GetMappedFileNameW(HANDLE, void *, WCHAR *, DWORD);
IMP HANDLE WINAPI GetCurrentProcess(void);
void mp_rt_init(void);                             /* rt_win.c: the /GS cookie */
typedef struct { void *base, *alloc_base; DWORD alloc_protect, partition; size_t size; DWORD state, protect, type, pad; } MEMINFO;
_Static_assert(sizeof(MEMINFO) == 48 && offsetof(MEMINFO, size) == 24 && offsetof(MEMINFO, type) == 40, "MEMORY_BASIC_INFORMATION");

/* Setup-Shim.ps1 finds "MPSHIM-PROXY-1" in here too: it never takes this DLL for the original, and its Uninstall puts the original back. */
__declspec(dllexport) const char mp_shim_marker[] = "MPSHIM-PROXY-1 measure";

#define LOAD(v) __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define STORE(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)
#define XCHG(v, x) __atomic_exchange_n(&(v), (x), __ATOMIC_ACQ_REL)
#define ADD(v) __atomic_add_fetch(&(v), 1, __ATOMIC_ACQ_REL)

static HANDLE g_self, g_orig, g_hb;
static void *real_set, *real_next, *real_shut;
static WCHAR g_log[PATH_W];                        /* empty: not the game, nothing is written */
static int64_t qpc0, qpf = 1;
static int g_started, g_on, g_lines;
static uint64_t g_calls, g_got, g_last_call, g_gap_max, g_beat, g_shut, g_cb_last[3];
static unsigned g_cb_n[3], g_scan_at;
static DWORD g_tid;

static void *orig_fn(const char *name) {           /* as in steam_api64_proxy.c: the original from this DLL's own folder */
    if (!g_orig) {
        WCHAR path[520]; DWORD n = GetModuleFileNameW(g_self, path, 500), cut = 0;
        for (DWORD i = 0; i < n; i++) if (path[i] == '\\' || path[i] == '/') cut = i + 1;
        if (!n || n >= 500) return 0;
        unsigned i = 0;
        for (; ORIG_NAME[i]; i++) path[cut + i] = ORIG_NAME[i];
        path[cut + i] = 0;
        g_orig = LoadLibraryW(path);
        if (!g_orig) return 0;
    }
    return GetProcAddress(g_orig, name);
}
static void *real_once(void **slot, const char *name) {
    void *f = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (!f) { f = orig_fn(name); __atomic_store_n(slot, f, __ATOMIC_RELEASE); }
    return f;
}

static uint64_t now_us(void) { int64_t c = 0; QueryPerformanceCounter(&c); return (uint64_t)(c - qpc0) * 1000000u / (uint64_t)qpf; }

static int tail_is(const WCHAR *s, DWORD n, const WCHAR *tail) {   /* case-insensitive, tail in small letters */
    DWORD t = 0;
    while (tail[t]) t++;
    if (n < t) return 0;
    for (DWORD i = 0; i < t; i++) {
        WCHAR c = s[n - t + i];
        if (c >= 'A' && c <= 'Z') c += 32;
        if (c != tail[i]) return 0;
    }
    return 1;
}
static int find_game(void) {                       /* 1 = this process is the game; then g_log is <folder of the EXE>\mt_measure.log */
    WCHAR p[PATH_W]; DWORD n = GetModuleFileNameW(0, p, PATH_W - 20), at = 0;
    if (!n || n >= PATH_W - 20 || !tail_is(p, n, GAME_EXE)) return 0;
    for (DWORD i = 0; i < n; i++) if (p[i] == '\\') at = i + 1;
    for (unsigned i = 0; LOG_NAME[i]; i++) p[at++] = LOG_NAME[i];
    p[at] = 0;
    memcpy(g_log, p, (at + 1) * sizeof *p);
    return 1;
}

/* One line, one WriteFile on a handle opened for appending: lines of several threads never mix, so no lock (the detach line is
 * written when every other thread is already gone, and a lock one of them held would never open again). */
static void logline(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logline(const char *fmt, ...) {
    char line[256]; DWORD w;
    if (!g_log[0] || ADD(g_lines) > LOG_LINES_MAX) return;
    int n = snprintf(line, 24, "%llu ", (unsigned long long)(now_us() / 1000));
    va_list ap;
    va_start(ap, fmt);
    int m = vsnprintf(line + n, sizeof line - 1 - (size_t)n, fmt, ap);
    va_end(ap);
    if (m < 0) return;
    n = m > (int)sizeof line - 2 - n ? (int)sizeof line - 2 : n + m;
    line[n++] = '\n';
    HANDLE h = CreateFileW(g_log, FILE_APPEND_DATA, FILE_SHARE_ALL, 0, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    if (h == INVALID_HANDLE_VALUE) return;
    WriteFile(h, line, (DWORD)n, &w, 0);
    CloseHandle(h);
}

/* ---- A0.7: who in this process still has assets.zip ---- */
/* Handles: every possible handle value is asked for its type, only disk files for their name (a pipe or a device is never asked for
 * one: that can wait for ever). Views: every mapped region for its file. Nothing is opened, so the game never meets a sharing
 * violation of ours. Should a question wait all the same, only this thread stands still and the shutdown line says where (scan=0x..).
 * shortcut: a section handle without a view is not seen (no kernel32 call names it), ntdll's handle list if that ever matters. */
static int scan_zip(char *list, size_t cap, int *views) {
    WCHAR p[PATH_W]; int n = 0; size_t at = 0;
    list[0] = 0;
    for (unsigned h = 4; h <= SCAN_MAX; h += 4) {
        STORE(g_scan_at, h);
        if (GetFileType((HANDLE)(uintptr_t)h) != 1) continue;   /* FILE_TYPE_DISK */
        DWORD len = GetFinalPathNameByHandleW((HANDLE)(uintptr_t)h, p, PATH_W, 0);
        if (!len || len >= PATH_W || !tail_is(p, len, ZIP_TAIL)) continue;
        n++;
        if (at + 16 < cap) at += (size_t)snprintf(list + at, cap - at, "%s0x%x", at ? "," : "", h);
    }
    MEMINFO m; void *last = 0; int v = 0;
    for (uintptr_t a = 0x10000, i = 0; i < 500000 && VirtualQuery((void *)a, &m, sizeof m) == sizeof m && m.size; i++, a = (uintptr_t)m.base + m.size) {
        if (m.type != 0x40000 || m.state != 0x1000 || m.alloc_base == last) continue;   /* MEM_MAPPED, MEM_COMMIT; one question per mapping */
        last = m.alloc_base;
        DWORD len = K32GetMappedFileNameW(GetCurrentProcess(), m.base, p, PATH_W);
        if (len && len < PATH_W && tail_is(p, len, ZIP_TAIL)) v++;
    }
    *views = v;
    STORE(g_scan_at, 0);
    return n;
}
static DWORD WINAPI zip_main(void *arg) {
    char was[240] = "";
    (void)arg;
    for (uint64_t i = 1, next = 1000000;; i++) {
        while (now_us() < next) Sleep(10);
        char list[200], is[240]; int views = 0;
        uint64_t t = now_us();
        int n = scan_zip(list, sizeof list, &views);
        snprintf(is, sizeof is, "handles=%d views=%d%s%s", n, views, n ? " h=" : "", list);
        if (strcmp(is, was)) logline("zip at_ms=%llu took_ms=%llu %s", (unsigned long long)(t / 1000), (unsigned long long)((now_us() - t) / 1000), is);
        memcpy(was, is, sizeof was);
        next = t + ((n || views) && i < ZIP_SCANS ? 1000000u : ZIP_IDLE_US);
    }
}

/* ---- the hb thread: once a second what the hook counted. It also is the thread whose end the shutdown and detach lines report. ---- */
static DWORD WINAPI hb_main(void *arg) {
    uint64_t calls0 = 0, got0 = 0;
    (void)arg;
    for (unsigned s = 1;; s++) {                   /* s counts lines; the time is the number in front (Sleep is coarse on Windows) */
        for (int i = 0; i < 10; i++) { Sleep(100); STORE(g_beat, now_us()); }
        uint64_t c = LOAD(g_calls), g = LOAD(g_got);
        logline("hb s=%u calls=%llu got=%llu gap_max_us=%llu tid=%lu", s, (unsigned long long)(c - calls0), (unsigned long long)(g - got0),
                (unsigned long long)XCHG(g_gap_max, 0), LOAD(g_tid));
        calls0 = c; got0 = g;
    }
}
static const char *hb_state(void) { return !g_hb ? "none" : WaitForSingleObject(g_hb, 0) == 0 ? "gone" : "alive"; }

/* ---- DllMain and the four hooks (the export list is the proxy's: check_exports.sh) ---- */
__attribute__((no_stack_protector)) int WINAPI DllMain(HANDLE h, unsigned long reason, void *reserved) {
    if (reason == DLL_PROCESS_ATTACH) {            /* only plain init: no loader call, no thread, no file under the loader lock */
        mp_rt_init();
        g_self = h;
        if (!QueryPerformanceFrequency(&qpf) || qpf <= 0) qpf = 1;
        QueryPerformanceCounter(&qpc0);
    } else if (reason == 0 && LOAD(g_on)) {        /* DLL_PROCESS_DETACH: the one line this variant exists for besides the hooks */
        uint64_t now = now_us(), b = LOAD(g_beat), s = LOAD(g_shut);
        logline("detach exit=%d thread=%s beat_age_ms=%lld since_shutdown_ms=%lld", reserved != 0, hb_state(),
                b ? (long long)((now - b) / 1000) : -1ll, s ? (long long)((now - s) / 1000) : -1ll);
    }
    return 1;
}

struct cbmsg { int32_t user, id; const void *param; int32_t size; };   /* CallbackMsg_t of ManualDispatch */

unsigned char SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg) {
    typedef unsigned char (*fn)(int32_t, void *);
    fn f = (fn)real_once(&real_next, "SteamAPI_ManualDispatch_GetNextCallback");
    if (!f) return 0;
    int on = LOAD(g_on);
    if (on) {
        uint64_t now = now_us(), prev = XCHG(g_last_call, now), gap = prev ? now - prev : 0;
        ADD(g_calls);
        STORE(g_tid, GetCurrentThreadId());
        if (gap > LOAD(g_gap_max)) STORE(g_gap_max, gap);   /* one thread pumps (A0.2); a lost update between two would only hide a smaller gap */
        if (gap >= GAP_LINE_US) logline("gap us=%llu", (unsigned long long)gap);
    }
    unsigned char r = f(pipe, msg);
    if (on && r && msg) {
        const struct cbmsg *m = msg;
        int k = m->id == MPNET_CB_SESSION_REQUEST ? 0 : m->id == MPNET_CB_SESSION_FAILED ? 1 : m->id == MPNET_CB_JOIN_REQUESTED ? 2 : -1;
        ADD(g_got);
        if (k >= 0) {
            uint64_t now = now_us(), prev = XCHG(g_cb_last[k], now);
            unsigned n = ADD(g_cb_n[k]);
            if (n <= CB_LINES_MAX) logline("cb id=%d size=%d gap_ms=%lld n=%u", m->id, m->size, prev ? (long long)((now - prev) / 1000) : -1ll, n);
        }
    }
    return r;
}

void SteamAPI_Shutdown(void) {
    typedef void (*fn)(void);
    fn f = (fn)real_once(&real_shut, "SteamAPI_Shutdown");
    int on = LOAD(g_on);
    if (on) logline("shutdown enter tid=%lu thread=%s calls=%llu got=%llu cb1251=%u cb1252=%u cb337=%u scan=0x%x", GetCurrentThreadId(), hb_state(),
                    (unsigned long long)LOAD(g_calls), (unsigned long long)LOAD(g_got), LOAD(g_cb_n[0]), LOAD(g_cb_n[1]), LOAD(g_cb_n[2]), LOAD(g_scan_at));
    uint64_t t = now_us();
    if (f) f();
    if (on) { STORE(g_shut, now_us()); logline("shutdown done dur_us=%llu thread=%s", (unsigned long long)(now_us() - t), hb_state()); }
}

int SteamAPI_InitFlat(char *err_msg) {
    typedef int (*fn)(char *);
    fn f = (fn)orig_fn("SteamAPI_InitFlat");
    uint64_t t = now_us();
    int r;
    if (!f) { if (err_msg) { err_msg[0] = 'N'; err_msg[1] = 'o'; err_msg[2] = 0; } r = 1; }   /* as the proxy: the game logs this, runs without Steam */
    else r = f(err_msg);
    if (!XCHG(g_started, 1) && find_game()) {       /* a second InitFlat changes nothing */
        real_once(&real_next, "SteamAPI_ManualDispatch_GetNextCallback"); real_once(&real_shut, "SteamAPI_Shutdown");
        real_once(&real_set, "SteamAPI_ISteamUserStats_SetAchievement");
        FILETIME ft;
        GetSystemTimeAsFileTime(&ft);
        unsigned s = (unsigned)((((uint64_t)ft.hi << 32 | ft.lo) / 10000000u) % 86400u);
        logline("start v=1 utc=%02u%02u%02u", s / 3600, s / 60 % 60, s % 60);
        logline("initflat r=%d dur_us=%llu tid=%lu", r, (unsigned long long)(now_us() - t), GetCurrentThreadId());
        g_hb = CreateThread(0, 0, hb_main, 0, 0, 0);   /* the handle stays open: hb_state asks it whether the thread is gone */
        HANDLE z = CreateThread(0, 0, zip_main, 0, 0, 0);
        if (z) CloseHandle(z);
        STORE(g_on, 1);                             /* last: the hooks read g_hb */
    }
    return r;
}

/* the mod's calls are not ours here: every name goes to the original, also "mp|..." (the export is code only to keep the proxy's export list) */
unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name) {
    typedef unsigned char (*fn)(void *, const char *);
    fn f = (fn)real_once(&real_set, "SteamAPI_ISteamUserStats_SetAchievement");
    return f ? f(self, name) : 0;
}
