/* mpnet_fake.dll - TEST DOUBLE of the net part (../net/mpnet.h), Windows port of ../shim-spike/fakenet.c, only for harness_win.c.
 * Never shipped. It exports mpnet_start / mpnet_stop like the real one and records what the loader did to it:
 *   <data_dir>\fakenet.log      one line per event: "start <file> pid=<p>", "stop <file> enter=<0|1>", "overlap"
 *   fakenet_*()                 accessors for the harness (GetModuleHandleW on the installed copy, then GetProcAddress)
 * Behaviour comes from the environment of the process, so one file can play every version:
 *   FAKENET_BAD=<mode>@<substring>   mode abi (mpnet_start answers MP_E_ABI), err (MP_E_FULL), hang (mpnet_stop never ends)
 *                                    for the copy whose file name contains <substring>
 *   FAKENET_LOAD_DELAY_MS            sleep in DllMain, under the loader lock (the loader stays in "loading")
 *   FAKENET_START_DELAY_MS           sleep inside mpnet_start (the loader stays in "starting")
 *   FAKENET_HOLD_STEAM=1             the net thread takes steam_enter and never leaves (a thread that died holding steam_mu)
 *   (hang: mpnet_stop neither enters Steam nor stops the thread, like a net part stuck elsewhere that still calls Steam)
 * The net thread ("mp-net" stand-in) does nothing until the harness switches it on with fakenet_set_work(). */
#include "../net/mpnet.h"
#include "../net/win/winapi.h"
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#define X __declspec(dllexport)
#define WORK_TAKE  1                 /* loop cb_take */
#define WORK_STEAM 2                 /* loop steam_enter / steam_leave */
#define WORK_CALL  4                 /* loop steam_enter, one Steam call (the stub's GetFriendCount, STUB_CALL_MS long), steam_leave */
IMP DWORD WINAPI GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
void mp_rt_init(void);

static _Atomic(const mp_host *) host_p;
static char file[128];
static WCHAR logpath[1000];
static atomic_int stop_req, thread_done, in_start, work, started;
static atomic_llong taken, seq_errors, steam_denied;
static atomic_uint last_dropped;

static int env_a(const WCHAR *name, char *out, int cap)          /* ASCII value of a variable, 0 if unset or too long */
{
    WCHAR v[64];
    DWORD n = GetEnvironmentVariableW(name, v, 64);
    if (!n || n >= 64 || (int)n >= cap) return 0;
    for (DWORD i = 0; i <= n; i++) out[i] = (char)v[i];
    return 1;
}
static DWORD env_ms(const WCHAR *name)
{
    char v[64]; DWORD r = 0;
    if (!env_a(name, v, sizeof v)) return 0;
    for (const char *c = v; *c >= '0' && *c <= '9'; c++) r = r * 10 + (DWORD)(*c - '0');
    return r;
}

static void note(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void note(const char *fmt, ...)
{
    char line[300];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(line, sizeof line - 1, fmt, ap);
    va_end(ap);
    if (!logpath[0] || n <= 0) return;
    if (n > (int)sizeof line - 2) n = sizeof line - 2;
    line[n++] = '\n';
    HANDLE h = CreateFileW(logpath, FILE_APPEND_DATA, FILE_SHARE_ALL, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD put;
    if (h == INVALID_HANDLE_VALUE) return;
    WriteFile(h, line, (DWORD)n, &put, NULL);                 /* one append per line: whole lines also from two threads */
    CloseHandle(h);
}

static int is_bad(const char *mode)                             /* FAKENET_BAD=<mode>@<substring> names this copy */
{
    char v[64];
    if (!env_a(u"FAKENET_BAD", v, sizeof v)) return 0;
    const char *at = strchr(v, '@');
    if (!at || (size_t)(at - v) != strlen(mode) || strncmp(v, mode, strlen(mode))) return 0;
    size_t k = strlen(at + 1);
    for (const char *f = file; *f; f++) if (!strncmp(f, at + 1, k)) return 1;
    return 0;
}

__attribute__((no_stack_protector)) BOOL WINAPI DllMain(HANDLE self, DWORD reason, void *reserved)
{
    (void)reserved;
    if (reason != DLL_PROCESS_ATTACH) return 1;
    mp_rt_init();
    WCHAR p[600];
    DWORD n = GetModuleFileNameW(self, p, 600), cut = 0;
    if (n && n < 600) {
        for (DWORD i = 0; i < n; i++) if (p[i] == '\\' || p[i] == '/') cut = i + 1;
        for (DWORD i = cut; i <= n && i - cut < sizeof file - 1; i++) file[i - cut] = (char)p[i];
    }
    Sleep(env_ms(u"FAKENET_LOAD_DELAY_MS"));
    return 1;
}

static DWORD WINAPI net_thread(void *arg)
{
    (void)arg;
    long long last_seq = -1;
    char hold[8];
    const mp_host *host = atomic_load(&host_p);
    int (*call)(void *, int) = (int (*)(void *, int))host->steam_sym(host->ctx, "SteamAPI_ISteamFriends_GetFriendCount");
    if (env_a(u"FAKENET_HOLD_STEAM", hold, sizeof hold)) host->steam_enter(host->ctx);   /* and never leave */
    while (!atomic_load(&stop_req)) {
        int w = atomic_load(&work);
        if (w & WORK_STEAM) {
            if (host->steam_enter(host->ctx)) host->steam_leave(host->ctx); else atomic_fetch_add(&steam_denied, 1);
        }
        if ((w & WORK_CALL) && call) {
            if (host->steam_enter(host->ctx)) { call(NULL, 4); host->steam_leave(host->ctx); } else atomic_fetch_add(&steam_denied, 1);
        }
        if (w & WORK_TAKE) {
            mpnet_cb cb;
            while (host->cb_take(host->ctx, &cb)) {
                atomic_fetch_add(&taken, 1);
                atomic_store(&last_dropped, cb.dropped);
                if (cb.len >= 4) {                              /* harness stream: first 4 bytes = running number */
                    long long s = cb.data[0] | cb.data[1] << 8 | cb.data[2] << 16 | (long long)cb.data[3] << 24;
                    if (s <= last_seq) atomic_fetch_add(&seq_errors, 1);
                    last_seq = s;
                }
            }
        }
        Sleep(w ? 0 : 1);
    }
    atomic_store(&thread_done, 1);
    return 0;
}

X int mpnet_start(const mp_host *h)
{
    if (!h) return MP_E_ARG;
    if (h->abi != MPNET_ABI || is_bad("abi")) return MP_E_ABI;
    if (atomic_exchange(&started, 1)) return MP_E_STATE;
    atomic_store(&in_start, 1);
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, h->data_dir, -1, logpath, 900);   /* data_dir must be usable as it is */
    if (n > 0) { const WCHAR *t = u"\\fakenet.log"; n--; do logpath[n++] = *t; while (*t++); } else logpath[0] = 0;
    atomic_store(&host_p, h);
    note("start %s pid=%u", file, (unsigned)GetCurrentProcessId());
    Sleep(env_ms(u"FAKENET_START_DELAY_MS"));
    HANDLE th = is_bad("err") ? NULL : CreateThread(NULL, 0, net_thread, NULL, 0, NULL);
    if (th) CloseHandle(th);                                    /* like the real one: nobody joins at the end */
    atomic_store(&in_start, 0);
    return th ? MP_OK : MP_E_FULL;
}

X int mpnet_stop(uint32_t timeout_ms)
{
    const mp_host *host = atomic_load(&host_p);
    if (!host) return MP_E_STATE;
    if (atomic_load(&in_start)) note("overlap");
    if (is_bad("hang")) { note("stop %s hang", file); Sleep(timeout_ms); return MP_E_TIMEOUT; }
    int e = host->steam_enter(host->ctx);
    if (e) host->steam_leave(host->ctx);
    note("stop %s enter=%d", file, e);
    atomic_store(&stop_req, 1);
    for (uint32_t waited = 0; !atomic_load(&thread_done); waited++) {
        if (waited >= timeout_ms) return MP_E_TIMEOUT;
        Sleep(1);
    }
    return MP_OK;
}

X const mp_host *fakenet_host(void) { return atomic_load(&host_p); }
X void fakenet_set_work(int w) { atomic_store(&work, w); }
X long long fakenet_taken(void) { return atomic_load(&taken); }
X long long fakenet_seq_errors(void) { return atomic_load(&seq_errors); }
X long long fakenet_steam_denied(void) { return atomic_load(&steam_denied); }
X unsigned fakenet_last_dropped(void) { return atomic_load(&last_dropped); }
