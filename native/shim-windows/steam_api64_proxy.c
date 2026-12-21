/* steam_api64.dll proxy for Fields of Mistria (Windows): the loader of the in-process net part, the Windows twin of
 * ../shim-spike/shim.c (docs/PLAN-V6-NETCODE.md sections 3 to 5, docs/PLAN-V6-INPROCESS.md 1.1 to 1.4). The real DLL is renamed
 * steam_api64_orig.dll. Every export except the four below is a pure forwarder (steam_api64.def, made by gen_def.py): no code.
 * - SteamAPI_InitFlat loads the original on first call (never in DllMain: LoadLibrary there is forbidden), calls it and, in the game
 *   process, writes %LOCALAPPDATA%\FieldsOfMistria\momi_mp\shim_state ("loaded|inactive pid=<p> init=<r> net=<n> [netv=<version>]",
 *   r = the real result, 0 = Steam up, n = loading while the load thread works, then none, up, rollback, inactive, abi_mismatch or
 *   load_failed) and starts the load thread (net_main). That thread reads net\current and loads net\mpnet-<version>.dll from
 *   %LOCALAPPDATA%\MistriaMultiplayer (plan 1.1: outside the game's data tree, where the game's own file calls and the net part's
 *   downloads write) by its full path (LoadLibraryExW, search only that folder and System32) and calls mpnet_start (mpnet.h). DllMain itself only
 *   sets up the stack cookie and the locks and counts an installed update (LD2, file calls only): no thread, no loader call.
 * - SteamAPI_ManualDispatch_GetNextCallback: the real call first, then callbacks 1251, 1252 and 337 are copied (at most
 *   MPNET_CB_DATA_MAX bytes) into a ring of 16 slots under its own lock, held for one memcpy. Full: dropped and counted, never waited for.
 * - SteamAPI_Shutdown: state loading -> starting -> up -> stopping (atomic) keeps mpnet_start from running after a Shutdown and
 *   mpnet_stop from overlapping it; waits at most 500 ms for the net thread (it stops its transport and closes every Steam session),
 *   sets steam_dead (no new Steam call of another thread starts), takes steam_mu for at most 200 ms (a call in flight ends), runs
 *   Steam's callbacks for about 1 s if the net part ran (a partner's new session request is closed) and only then calls the real
 *   Shutdown. No lock within 200 ms: a call may still be in flight, so the real Shutdown is left out (S23a A0.4). All waits run against GetTickCount64, not a count of
 *   Sleep(1): a Sleep(1) lasts up to 15.6 ms on Windows.
 * - SteamAPI_ISteamUserStats_SetAchievement hands names starting with "mp|" to ../common/channel.c and returns false; others are
 *   forwarded. The slot goes to the process environment with SetEnvironmentVariableW (UTF-8 -> UTF-16); GML reads it with
 *   environment_get_variable. Lazy init on the first mp| call, only in FieldsOfMistria.exe, with crash marker momi_mp\shim.starting
 *   and a slot self-test. The net part reaches the same channel through mp_host.chan_take / chan_put.
 * AP-23 update: InitFlat (game) first waits up to 200 s for Local\MistriaTogetherGame and holds it for the game's life (an install
 * helper at work holds it too); DllMain already counts update\installed.pending (only file calls); a clean Shutdown with update\staged.json starts the install
 * helper (rundll32 ...,mpnet_install, ../net/install_helper_win.c), the third start without a proven one starts it with "undo".
 * No detach code, no FreeLibrary, no wait for a thread at the end: the process may end with any thread alive.
 *
 * Crash marker net\running ("<version> <strikes>", next to net\current: a file in the game's data tree must never decide which
 * version runs): written before the library is loaded, removed after a clean mpnet_stop or after MP_NET_STABLE_S seconds up.
 * One found at start is an unclean end: the first one of a version that is not net\last_good (the version that once ran
 * cleanly) puts net\current back to last_good (net=rollback); the second in a row leaves the net part off
 * (net=inactive, the game runs solo) until the marker is deleted. The same switch back happens when a new version cannot be loaded,
 * is refused by mpnet_start with MP_E_ABI or fails to start. There is no going back without net\last_good: an update that must
 * not be undone (a security fix) removes that file and the old library (the updater's duty, S17).
 *
 * The hooks never call GetProcAddress once InitFlat ran: it waits for the loader lock that LoadLibraryExW of the net part holds.
 * InitFlat resolves the three real functions before the load thread exists.
 * Build: Makefile, build.md. Freestanding: no CRT (../net/win/rt_win.c brings the few libc functions), no windows.h. */
#include "../common/channel.h"
#include "../net/mpnet.h"
#include "../net/win/winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

typedef WCHAR wchar16;                             /* UTF-16 code unit; u"" literals need no CRT */
#define ORIG_NAME u"steam_api64_orig.dll"
#define ENV_IN u"MOMI_MP_IN"
#define GAME_EXE u"\\fieldsofmistria.exe"         /* compared case-insensitively */
#define PATH_MAX_W 600
#ifndef MP_NET_STABLE_S
#define MP_NET_STABLE_S 120                        /* seconds up after which a start counts as clean (plan 1.4) */
#endif
#define MP_NET_STRIKES  2                          /* early unclean ends in a row that switch the net part off */
#define STOP_MS         500                        /* Shutdown hook: longest wait for the net thread (plan 1.3) */
#define STEAM_LOCK_MS   200                        /* longest wait for steam_mu, hook and steam_enter alike */
#define DRAIN_MS        1000                       /* Shutdown hook: Steam callbacks after the sessions were closed */
#define DRAIN_STEP_MS   20
#define VER_MAX         64
#define RING_SLOTS      MPNET_CB_RING_SLOTS
#define GAME_MUTEX      u"Local\\MistriaTogetherGame"   /* held for the game's life; the install helper holds it while it works */
#define GAME_WAIT_MS    200000                     /* longest wait for an install helper at start; then the game starts anyway */
#define LD2_STARTS      3                          /* update\installed.pending: the third start without a proven one undoes the install */
#define NET_LOAD_FLAGS  0x900ul                    /* LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32 (plan 1.3) */

IMP HANDLE WINAPI LoadLibraryExW(const WCHAR *, HANDLE, DWORD);
IMP void *WINAPI GetProcAddress(HANDLE, const char *);
IMP DWORD WINAPI GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
IMP BOOL WINAPI SetEnvironmentVariableW(const WCHAR *, const WCHAR *);
IMP BOOL WINAPI TryEnterCriticalSection(void *);
IMP uint64_t WINAPI GetTickCount64(void);
void mp_rt_init(void);                             /* rt_win.c: the /GS cookie */

/* Build marker: Setup-Shim.ps1 looks for this ASCII string to tell the proxy from the original DLL. */
__declspec(dllexport) const char mp_shim_marker[] = "MPSHIM-PROXY-1";

static mp_mutex_t g_init_mu, g_log_mu, g_ring_mu, g_steam_mu;
static int g_init_done, g_active, g_marker_pending, g_dir_done, g_debug_started;
static char g_slot[MP_CHAN_SLOT_MAX + 1];
static wchar16 g_wslot[MP_CHAN_SLOT_MAX + 1];
static wchar16 g_dir[PATH_MAX_W];                 /* ...\FieldsOfMistria\momi_mp, empty if unknown */
static wchar16 g_app[PATH_MAX_W];                 /* ...\MistriaMultiplayer: net\ lies here, not in the game's data tree */
static char g_dir8[MPNET_DATA_DIR_MAX + 1];       /* the same in UTF-8 for the net part (host.data_dir), empty if it does not fit */

#define LOAD(v) __atomic_load_n(&(v), __ATOMIC_ACQUIRE)
#define STORE(v, x) __atomic_store_n(&(v), (x), __ATOMIC_RELEASE)
static int cas(int *v, int from, int to) { return __atomic_compare_exchange_n(v, &from, to, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE); }

#ifndef MP_FAKE_STEAM
static HANDLE g_self, g_orig;
static void *orig_fn(const char *name) {
    if (!g_orig) {
        wchar16 path[520]; unsigned long n = GetModuleFileNameW(g_self, path, 500), cut = 0;
        for (unsigned long i = 0; i < n; i++) if (path[i] == '\\' || path[i] == '/') cut = i + 1;
        if (!n || n >= 500) return 0;
        unsigned i = 0;
        for (; ORIG_NAME[i]; i++) path[cut + i] = ORIG_NAME[i];
        path[cut + i] = 0;
        g_orig = LoadLibraryW(path);
        if (!g_orig) return 0;
    }
    return GetProcAddress(g_orig, name);
}
#else
int mp_fake_init(char *err);                      /* fake_steam.c */
void mp_fake_shutdown(void);
unsigned char mp_fake_next_callback(int32_t pipe, void *msg);
static void *orig_fn(const char *name) {          /* lab build: never touches Steam, the two hooked calls end in the fakes */
    if (!strcmp(name, "SteamAPI_Shutdown")) return (void *)mp_fake_shutdown;
    if (!strcmp(name, "SteamAPI_ManualDispatch_GetNextCallback")) return (void *)mp_fake_next_callback;
    return 0;
}
#endif
static void *real_set, *real_next, *real_shut;
static void *real_pipe, *real_run, *real_free, *real_msgs, *real_close;   /* the Shutdown hook's drain, resolved by InitFlat too */
static void *real_once(void **slot, const char *name) {
    void *f = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (!f) { f = orig_fn(name); __atomic_store_n(slot, f, __ATOMIC_RELEASE); }
    return f;
}

static unsigned wlen(const wchar16 *s) { unsigned n = 0; while (s[n]) n++; return n; }
static unsigned wcat(wchar16 *d, unsigned at, const wchar16 *s) {   /* bounded by PATH_MAX_W */
    while (*s && at < PATH_MAX_W - 1) d[at++] = *s++;
    d[at] = 0;
    return at;
}
static int is_game(void) {
    wchar16 p[PATH_MAX_W]; unsigned long n = GetModuleFileNameW(0, p, PATH_MAX_W), g = wlen(GAME_EXE);
    if (!n || n >= PATH_MAX_W || n < g) return 0;
    for (unsigned long i = 0; i < g; i++) {
        wchar16 c = p[n - g + i];
        if (c >= 'A' && c <= 'Z') c += 32;
        if (c != GAME_EXE[i]) return 0;
    }
    return 1;
}
/* g_init_mu held. Creates FieldsOfMistria\momi_mp if needed, like the mod would. g_dir8 is host.data_dir and read by the load and
 * net threads: both are written exactly once, before any of those threads exists (mpnet.h: unchanged). */
static void find_dir_as(int make) {
    if (g_dir_done) return;
    g_dir_done = 1;
    unsigned long n = GetEnvironmentVariableW(u"LOCALAPPDATA", g_dir, 400);
    if (!n || n >= 400) { g_dir[0] = 0; return; }
    wcat(g_app, wcat(g_app, 0, g_dir), u"\\MistriaMultiplayer");   /* never created here: the setup makes it */
    unsigned at = wcat(g_dir, (unsigned)n, u"\\FieldsOfMistria");
    if (make) CreateDirectoryW(g_dir, 0);
    wcat(g_dir, at, u"\\momi_mp");
    if (make) CreateDirectoryW(g_dir, 0);
    if (WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, g_dir, -1, g_dir8, sizeof g_dir8, 0, 0) <= 0) g_dir8[0] = 0;
}
static void find_dir(void) { find_dir_as(1); }
static void path_of(wchar16 *out, const char *name) {        /* g_dir\name, net\... below g_app; name is ASCII (a fixed name or a checked version) */
    unsigned at = wcat(out, wcat(out, 0, strncmp(name, "net\\", 4) ? g_dir : g_app), u"\\");
    while (*name && at < PATH_MAX_W - 1) out[at++] = (wchar16)(unsigned char)*name++;
    out[at] = 0;
}
static int file_there(const char *name) {
    wchar16 p[PATH_MAX_W];
    if (!g_dir[0]) return 0;
    path_of(p, name);
    return GetFileAttributesW(p) != INVALID_FILE_ATTRIBUTES;
}
static int write_path(const wchar16 *p, DWORD access, DWORD disp, const char *text, DWORD len) {
    DWORD w = 0;
    HANDLE h = CreateFileW(p, access, FILE_SHARE_ALL, 0, disp, FILE_ATTRIBUTE_NORMAL, 0);
    if (h == INVALID_HANDLE_VALUE) return 0;
    int ok = WriteFile(h, text, len, &w, 0) && w == len;
    CloseHandle(h);
    return ok;
}
static int delete_file(const char *name) { wchar16 p[PATH_MAX_W]; if (!g_dir[0]) return 0; path_of(p, name); return DeleteFileW(p) != 0; }

static void logline(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logline(const char *fmt, ...) {                  /* one line into momi_mp\shim.log */
    char line[MP_LOG_LINE_MAX + 40]; wchar16 p[PATH_MAX_W];
    if (!g_dir[0]) return;
    int n = snprintf(line, 32, "[pid %u] ", (unsigned)GetCurrentProcessId());
    va_list ap;
    va_start(ap, fmt);
    int m = vsnprintf(line + n, sizeof line - 1 - (size_t)n, fmt, ap);
    va_end(ap);
    if (m < 0) return;
    n = m > (int)sizeof line - 2 - n ? (int)sizeof line - 2 : n + m;
    line[n++] = '\n';
    path_of(p, "shim.log");
    MP_MUTEX_LOCK(&g_log_mu);
    write_path(p, FILE_APPEND_DATA, OPEN_ALWAYS, line, (DWORD)n);
    MP_MUTEX_UNLOCK(&g_log_mu);
}

static void debug_log_terminal(void) {
    if (__atomic_exchange_n(&g_debug_started, 1, __ATOMIC_ACQ_REL) || !file_there("debug_console")) return;
    STARTUPINFOW si; PROCESS_INFORMATION pi;
    WCHAR cmd[] = u"powershell.exe -NoProfile -NoExit -Command \"$ErrorActionPreference='Continue'; $Host.UI.RawUI.WindowTitle='Mistria Together beta logs'; $a=Join-Path $env:LOCALAPPDATA 'FieldsOfMistria\\momi_mp\\shim.log'; $b=Join-Path $env:LOCALAPPDATA 'FieldsOfMistria\\mod_data\\mistria_together\\logs\\mistria_together.log'; Write-Host 'Live loader, network and mod logs'; while (!(Test-Path -LiteralPath $a) -or !(Test-Path -LiteralPath $b)) { Start-Sleep -Milliseconds 500 }; Get-Content -LiteralPath $a,$b -Tail 40 -Wait\"";
    memset(&si, 0, sizeof si); memset(&pi, 0, sizeof pi); si.cb = sizeof si;
    if (CreateProcessW(0, cmd, 0, 0, 0, 0x00000010ul, 0, 0, &si, &pi)) {
        CloseHandle(pi.thread); CloseHandle(pi.process);
        logline("debug log terminal opened");
    } else {
        logline("debug log terminal failed: CreateProcessW error %u", (unsigned)GetLastError());
    }
}

/* Called by channel.c under its mutex after each slot write. */
static void publish(const char *slot, uint32_t len) {
    int n = MultiByteToWideChar(CP_UTF8, 0, slot, (int)len, g_wslot, MP_CHAN_SLOT_MAX);   /* invalid UTF-8 becomes U+FFFD */
    g_wslot[n > 0 ? n : 0] = 0;
    SetEnvironmentVariableW(ENV_IN, g_wslot);
}

static void lazy_init(void) {                     /* g_init_mu held */
    if (!is_game()) return;
    find_dir();
    if (file_there("shim.starting")) { logline("inactive: crash marker shim.starting found"); return; }   /* pure pass-through until the setup's repair lifts it */
    wchar16 p[PATH_MAX_W], t[4];
    if (g_dir[0]) { path_of(p, "shim.starting"); write_path(p, GENERIC_WRITE, CREATE_ALWAYS, "", 0); }
    if (!SetEnvironmentVariableW(ENV_IN, u"\x1e") || GetEnvironmentVariableW(ENV_IN, t, 4) != 1 || t[0] != 0x1e) {   /* self-test */
        logline("inactive: env slot self-test failed");
        delete_file("shim.starting");
        return;
    }
    mp_chan_init(g_slot, publish);
    g_marker_pending = 1;
    STORE(g_active, 1);
    logline("active %s", mp_shim_marker);
}

/* ---- net part: shared state ---- */
enum { N_OFF, N_LOADING, N_STARTING, N_UP, N_STOPPING };     /* net_state; only ever moves forward, except STARTING -> LOADING between two tries */
enum { S_NONE, S_RUNNING, S_OK, S_FAILED };                  /* result of mpnet_start */
static int net_state, start_res, ring_on, steam_dead, net_spawned, proven, net_rolled;
static mpnet_stop_fn net_stop;
static const char *state_word = "loaded";
static int init_result = 1;
static char netv[VER_MAX];                                   /* version in use, set before start_res becomes S_OK */
static mp_host host;
static mpnet_cb ring[RING_SLOTS];
static uint32_t ring_head, ring_n, ring_dropped;

static void write_atomic(const char *name, const char *text) {   /* readers see the old or the new file, never half of one */
    wchar16 to[PATH_MAX_W], tmp[PATH_MAX_W];
    if (!g_dir[0]) return;
    path_of(to, name);
    wcat(tmp, wcat(tmp, 0, to), u".tmp");
    if (!write_path(tmp, GENERIC_WRITE, CREATE_ALWAYS, text, (DWORD)strlen(text))) { DeleteFileW(tmp); return; }
    /* a reader without FILE_SHARE_DELETE (the game's own file calls) blocks the swap while it has the file open: try for about 100 ms */
    for (int i = 0; i < 50; i++) { if (MoveFileExW(tmp, to, MOVEFILE_REPLACE_EXISTING)) return; Sleep(2); }
    DeleteFileW(tmp);
}

static int read_line(const char *name, char *out, size_t cap) {   /* first line without its newline, -1 if the file is not there */
    wchar16 p[PATH_MAX_W]; char b[160]; DWORD n = 0;
    if (!g_dir[0]) return -1;
    path_of(p, name);
    HANDLE h = CreateFileW(p, GENERIC_READ, FILE_SHARE_ALL, 0, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    if (h == INVALID_HANDLE_VALUE) return -1;
    int ok = ReadFile(h, b, sizeof b - 1, &n, 0);
    CloseHandle(h);
    if (!ok) return -1;
    b[n] = 0;
    for (DWORD i = 0; i < n; i++) if (b[i] == '\r' || b[i] == '\n') { b[i] = 0; break; }
    if (strlen(b) >= cap) return -1;
    memcpy(out, b, strlen(b) + 1);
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
    snprintf(s, sizeof s, "%s pid=%u init=%d net=%s%s%s\n", state_word, (unsigned)GetCurrentProcessId(), init_result, net, *netv ? " netv=" : "", netv);
    write_atomic("shim_state", s);
}

/* AP-23: the install helper, rundll32 with mpnet_install of net\mpnet-<ver>.dll. It waits until this game has ended (GAME_MUTEX)
 * and installs the staged update ("install"; "relaunch" then has Steam start the game again, AP-56) or puts the backup of the last
 * install back ("undo"). Detached, without a window, out
 * of Steam's job if the job allows it. */
static unsigned wput(wchar16 *d, unsigned at, unsigned cap, const wchar16 *s) { while (*s && at < cap - 1) d[at++] = *s++; d[at] = 0; return at; }
static unsigned aput(wchar16 *d, unsigned at, unsigned cap, const char *s) { while (*s && at < cap - 1) d[at++] = (wchar16)(unsigned char)*s++; d[at] = 0; return at; }
static int g_game_held;                           /* this game owns GAME_MUTEX: a helper started now waits for its end */
static void spawn_helper(const char *mode, const char *ver) {
    enum { CAP = 4 * PATH_MAX_W };
    if (!LOAD(g_game_held)) { logline("install helper: not started, this game does not hold the game lock"); return; }
    wchar16 cmd[CAP], game[PATH_MAX_W];
    unsigned long gn = GetModuleFileNameW(0, game, PATH_MAX_W), cut = 0, rn;
    if (!g_dir[0] || !g_app[0] || !valid_ver(ver) || !gn || gn >= PATH_MAX_W) return;
    for (unsigned long i = 0; i < gn; i++) if (game[i] == '\\') cut = i;
    game[cut] = 0;
    unsigned at = wput(cmd, 0, CAP, u"\"");
    rn = GetEnvironmentVariableW(u"SystemRoot", cmd + at, 300);
    if (!rn || rn >= 300) { logline("install helper: no SystemRoot"); return; }
    at += (unsigned)rn;
    at = wput(cmd, at, CAP, u"\\System32\\rundll32.exe\" \""); at = wput(cmd, at, CAP, g_app);
    at = aput(cmd, at, CAP, "\\net\\mpnet-"); at = aput(cmd, at, CAP, ver); at = aput(cmd, at, CAP, ".dll\",mpnet_install ");
    at = aput(cmd, at, CAP, mode); at = wput(cmd, at, CAP, u"|"); at = wput(cmd, at, CAP, g_dir); at = wput(cmd, at, CAP, u"|");
    at = wput(cmd, at, CAP, g_app); at = wput(cmd, at, CAP, u"\\net|"); at = wput(cmd, at, CAP, game);
    if (at >= CAP - 2) { logline("install helper: command too long"); return; }
    logline("install helper: %s mpnet-%s.dll", mode, ver);
    STARTUPINFOW si; PROCESS_INFORMATION pi;
    memset(&si, 0, sizeof si); memset(&pi, 0, sizeof pi); si.cb = sizeof si;
    if (!CreateProcessW(0, cmd, 0, 0, 0, CREATE_NO_WINDOW | 0x01000000ul, 0, 0, &si, &pi)      /* CREATE_BREAKAWAY_FROM_JOB */
        && !CreateProcessW(0, cmd, 0, 0, 0, CREATE_NO_WINDOW, 0, 0, &si, &pi)) {
        logline("install helper: CreateProcessW error %u", (unsigned)GetLastError());
        return;
    }
    CloseHandle(pi.thread); CloseHandle(pi.process);
}

/* B7: the partner's pictures set (art_rx.zip, art_rx.sha its SHA-256 from the net part) came after the last build (art_rx.built holds
 * the sha it tried), or a build was cut off (art_rx.running): the helper builds it in once the game has ended. */
static int art_pending(void) {
    char sha[100], built[100];
    if (file_there("art_rx.running")) return 1;
    if (read_line("art_rx.sha", sha, sizeof sha) <= 0 || !file_there("art_rx.zip")) return 0;
    return read_line("art_rx.built", built, sizeof built) < 0 || strcmp(sha, built) != 0;
}

/* B7: the art run copies assets.zip to assets.zip.artbak before MOMI rewrites it in place. A run that was cut (art_rx.running still
 * there; the helper that held the game lock is done) leaves a half assets.zip: the copy goes back over it with one rename, before the
 * game opens the archive. art_rx.running stays: the helper at this game's end builds the game again without the mod. */
static void art_repair(void) {
    wchar16 game[PATH_MAX_W], live[PATH_MAX_W], bak[PATH_MAX_W];
    unsigned long gn = GetModuleFileNameW(0, game, PATH_MAX_W), cut = 0;
    if (!LOAD(g_game_held) || !g_dir[0] || !file_there("art_rx.running") || !gn || gn >= PATH_MAX_W) return;
    for (unsigned long i = 0; i < gn; i++) if (game[i] == '\\') cut = i + 1;
    game[cut] = 0;
    wcat(live, wcat(live, 0, game), u"assets.zip");
    wcat(bak, wcat(bak, 0, live), u".artbak");
    if (GetFileAttributesW(bak) == INVALID_FILE_ATTRIBUTES) return;
    if (MoveFileExW(bak, live, MOVEFILE_REPLACE_EXISTING)) logline("art: assets.zip put back from its copy (the last art run was cut off)");
    else logline("art: assets.zip could not be put back (error %u)", (unsigned)GetLastError());
}

static char g_undo[VER_MAX];                       /* the version whose install the third start hands to the undo helper */
static int g_counted;                              /* the start was counted in DllMain already */
/* LD2 at start: update\installed.pending "<n> <version>" counts the starts since the install; at the third the helper undoes it. */
static void count_install_start(void) {
    char line[VER_MAX + 16], out[VER_MAX + 16];
    if (read_line("update\\installed.pending", line, sizeof line) < 0) return;
    int n = 0;
    char *c = line;
    for (; *c >= '0' && *c <= '9' && n < 100; c++) n = n * 10 + (*c - '0');
    const char *ver = *c == ' ' ? c + 1 : "";
    n++;
    snprintf(out, sizeof out, "%d %s\n", n, ver);
    write_atomic("update\\installed.pending", out);
    if (n >= LD2_STARTS && valid_ver(ver)) snprintf(g_undo, sizeof g_undo, "%s", ver);   /* started from InitFlat, with the game lock */
}

/* A start that ended cleanly or stayed up long enough: no marker, and this version is the one to go back to. Once. */
static void net_proven(void) {
    if (__atomic_exchange_n(&proven, 1, __ATOMIC_ACQ_REL)) return;
    delete_file("net\\running");
    if (!LOAD(net_rolled)) delete_file("update\\installed.pending");   /* LD2: the install proved itself; a start on the old net part proves nothing */
    char line[VER_MAX + 2];
    snprintf(line, sizeof line, "%s\n", netv);
    write_atomic("net\\last_good", line);
}

/* ---- net part: what mpnet_start gets ---- */
static void *h_steam_sym(void *ctx, const char *name) {
    (void)ctx;
    if (!name || strnlen(name, 128) >= 128 || strncmp(name, "SteamAPI_", 9) != 0 || !name[9]) return 0;
    if (!strcmp(name, "SteamAPI_InitFlat") || !strcmp(name, "SteamAPI_Shutdown") || !strncmp(name, "SteamAPI_ManualDispatch_", 24))
        return 0;                                            /* the game's own (plan 1.2) */
#ifndef MP_FAKE_STEAM
    return g_orig ? GetProcAddress(g_orig, name) : 0;        /* the real library, never this proxy */
#else
    return 0;
#endif
}

static int steam_lock(unsigned ms) {                         /* 1 = steam_mu taken within ms; the holder may be dead (plan 1.3) */
    for (uint64_t end = GetTickCount64() + ms;;) {
        if (TryEnterCriticalSection(&g_steam_mu)) return 1;
        if (GetTickCount64() >= end) return 0;
        Sleep(1);
    }
}
static int h_steam_enter(void *ctx) {
    (void)ctx;
    if (LOAD(steam_dead)) return 0;
    if (!steam_lock(STEAM_LOCK_MS)) { STORE(steam_dead, 1); return 0; }   /* holder dead or stuck: Steam is gone */
    if (!LOAD(steam_dead)) return 1;
    MP_MUTEX_UNLOCK(&g_steam_mu);
    return 0;
}
static void h_steam_leave(void *ctx) { (void)ctx; MP_MUTEX_UNLOCK(&g_steam_mu); }

static int h_cb_take(void *ctx, mpnet_cb *out) {
    (void)ctx;
    if (!out) return 0;
    MP_MUTEX_LOCK(&g_ring_mu);
    if (!ring_n) { MP_MUTEX_UNLOCK(&g_ring_mu); return 0; }
    *out = ring[ring_head];
    out->dropped = ring_dropped;
    memset(&ring[ring_head], 0, sizeof ring[ring_head]);   /* a join text carries the host's token */
    ring_head = (ring_head + 1) % RING_SLOTS;
    ring_n--;
    MP_MUTEX_UNLOCK(&g_ring_mu);
    return 1;
}

/* the memory channel to the mod; it exists from the mod's first mp| call on (lazy_init), before that nothing comes and nothing is taken */
static int h_chan_take(void *ctx, uint8_t *dst, uint32_t cap) { (void)ctx; return LOAD(g_active) ? mp_chan_take_out(dst, cap) : 0; }
static int h_chan_put(void *ctx, const uint8_t *src, uint32_t len) { (void)ctx; return LOAD(g_active) ? mp_chan_put_in(src, len) : -1; }

static void h_log(void *ctx, int level, const char *line) { (void)ctx; logline("net[%d] %s", level, line); }

/* CallbackMsg_t of ManualDispatch (SteamFlat.cs): the user, the callback id, the bytes and their number */
struct cbmsg { int32_t user, id; const void *param; int32_t size; };

static void ring_push(const struct cbmsg *m) {
    uint32_t n = m->param && m->size > 0 ? ((uint32_t)m->size > MPNET_CB_DATA_MAX ? MPNET_CB_DATA_MAX : (uint32_t)m->size) : 0;
    MP_MUTEX_LOCK(&g_ring_mu);
    if (ring_n == RING_SLOTS) { ring_dropped++; MP_MUTEX_UNLOCK(&g_ring_mu); return; }
    mpnet_cb *c = &ring[(ring_head + ring_n++) % RING_SLOTS];
    c->id = m->id;
    c->len = n;
    if (n) memcpy(c->data, m->param, n);
    MP_MUTEX_UNLOCK(&g_ring_mu);
}

/* ---- net part: the load thread ---- */
#define TRY_ABORT 1                                          /* a Shutdown came first: nothing was started */

/* One try with one version. 0 = the net part is up, TRY_ABORT, or a negative mp_err.h code (nothing runs, no marker). */
static int try_version(const char *ver, int strikes) {
    wchar16 p[PATH_MAX_W]; char rel[VER_MAX + 16], mk[VER_MAX + 16];
    if (!valid_ver(ver)) { logline("net: refused version name"); return MP_E_ARG; }
    snprintf(rel, sizeof rel, "net\\mpnet-%s.dll", ver);
    path_of(p, rel);
    /* shortcut: no owner or ACL check like the Linux loader's (it needs advapi32, a second DLL); the folder is the setup's own
     * below %LOCALAPPDATA%, outside the game's data tree. Upgrade if the net part ever lies where others may write. */
    DWORD a = GetFileAttributesW(p);
    if (a == INVALID_FILE_ATTRIBUTES || (a & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) { logline("net: no regular file for version %s", ver); return MP_E_IO; }
    snprintf(mk, sizeof mk, "%s %d\n", ver, strikes);
    write_atomic("net\\running", mk);                         /* before the library is loaded: its DllMain may kill the game */
    HANDLE lib = LoadLibraryExW(p, 0, NET_LOAD_FLAGS);       /* full path: only that folder and System32 are searched for what it imports */
    mpnet_start_fn start = lib ? (mpnet_start_fn)GetProcAddress(lib, MPNET_START_NAME) : 0;
    mpnet_stop_fn stop = lib ? (mpnet_stop_fn)GetProcAddress(lib, MPNET_STOP_NAME) : 0;
    if (!start || !stop) {
        if (lib) logline("net: version %s has no mpnet_start or mpnet_stop", ver); else logline("net: cannot load version %s (error %lu)", ver, GetLastError());
        delete_file("net\\running");
        return MP_E_IO;
    }
    net_stop = stop;                                         /* before STARTING: a Shutdown that sees STARTING waits on S_RUNNING and stops */
    STORE(start_res, S_RUNNING);
    if (!cas(&net_state, N_LOADING, N_STARTING)) { STORE(start_res, S_NONE); delete_file("net\\running"); return TRY_ABORT; }
    int rc = start(&host);
    if (rc != MP_OK) {
        logline("net: mpnet_start of %s: %s", ver, mp_err_name(rc));
        STORE(start_res, S_FAILED);
        delete_file("net\\running");
        return cas(&net_state, N_STARTING, N_LOADING) ? rc : TRY_ABORT;
    }
    snprintf(netv, sizeof netv, "%s", ver);
    STORE(start_res, S_OK);                                  /* a Shutdown waiting for this stops the net part now */
    return cas(&net_state, N_STARTING, N_UP) ? MP_OK : TRY_ABORT;
}

static void switch_to(const char *ver, char *cur) {          /* net\current := ver, atomically */
    char line[VER_MAX + 2];
    snprintf(line, sizeof line, "%s\n", ver);
    write_atomic("net\\current", line);
    logline("net: back to version %s", ver);
    snprintf(cur, VER_MAX, "%s", ver);
}

static DWORD WINAPI net_main(void *arg) {
    char cur[VER_MAX], good[VER_MAX] = "", prev[VER_MAX] = "", mk[VER_MAX + 16];
    int strikes = 0, rolled = 0;
    const char *status = "load_failed";
    (void)arg;
    if (!g_dir8[0] || (g_dir[1] != ':' && (g_dir[0] != '\\' || g_dir[1] != '\\'))) goto done;   /* data_dir must be absolute and fit (mpnet.h) */
    if (read_line("net\\current", cur, sizeof cur) < 0) { status = "none"; goto done; }   /* nothing installed */
    if (read_line("net\\last_good", good, sizeof good) < 0 || !valid_ver(good)) good[0] = 0;
    if (read_line("net\\running", mk, sizeof mk) >= 0) {      /* the last start did not end cleanly */
        char *sp = strchr(mk, ' ');
        int n = 0;
        for (const char *c = sp ? sp + 1 : ""; *c >= '0' && *c <= '9' && n < 1000; c++) n = n * 10 + (*c - '0');
        if (sp) *sp = 0;
        if (strlen(mk) < sizeof prev) memcpy(prev, mk, strlen(mk) + 1);   /* longer: no valid version, prev stays empty */
        strikes = n + 1;
        if (good[0] && !strcmp(prev, cur) && strcmp(cur, good)) { switch_to(good, cur); rolled = 1; strikes = 0; STORE(net_rolled, 1); }
        if (strikes >= MP_NET_STRIKES) { logline("net: inactive after %d early ends in a row", strikes); status = "inactive"; goto done; }   /* the marker stays until the setup's repair deletes it */
    }
    for (int attempt = 0; attempt < 2; attempt++) {
        int r = try_version(cur, strikes);
        if (r == TRY_ABORT) return 0;                        /* the game is shutting down */
        if (r == MP_OK) { status = rolled ? "rollback" : "up"; break; }
        status = r == MP_E_ABI ? "abi_mismatch" : "load_failed";
        if (rolled || !good[0] || !strcmp(cur, good)) break;
        switch_to(good, cur); rolled = 1; strikes = 0; STORE(net_rolled, 1);       /* a new version that does not load: back to the one that did */
    }
done:
    if (strcmp(status, "up") && strcmp(status, "rollback")) { cas(&net_state, N_LOADING, N_OFF); STORE(ring_on, 0); write_state(status); return 0; }
    write_state(status);
    for (uint64_t end = GetTickCount64() + MP_NET_STABLE_S * 1000ull; GetTickCount64() < end && LOAD(net_state) == N_UP;) Sleep(100);
    if (LOAD(net_state) == N_UP) net_proven();
    return 0;
}

static void net_spawn(void) {                                /* InitFlat hook, game process only */
    if (__atomic_exchange_n(&net_spawned, 1, __ATOMIC_ACQ_REL)) return;
    memset(&host, 0, sizeof host);
    host.abi = MPNET_ABI; host.ctx = &host; host.steam_init = init_result; host.steam_sym = h_steam_sym;
    host.steam_enter = h_steam_enter; host.steam_leave = h_steam_leave; host.cb_take = h_cb_take;
    host.chan_take = h_chan_take; host.chan_put = h_chan_put; host.chan_msg_max = MP_CHAN_MSG_MAX;
    host.log = (mp_log){ h_log, 0, MP_LOG_INFO }; host.data_dir = g_dir8;
    STORE(steam_dead, init_result != 0);
    STORE(net_state, N_LOADING);
    STORE(ring_on, 1);
    HANDLE th = CreateThread(0, 0, net_main, 0, 0, 0);
    if (!th) { STORE(net_state, N_OFF); write_state("load_failed"); return; }
    CloseHandle(th);                                         /* detached: nobody waits for it */
}

/* ---- DllMain and the four hooks ---- */
__attribute__((no_stack_protector)) int WINAPI DllMain(HANDLE h, unsigned long reason, void *reserved) {
    (void)reserved; (void)h;
    if (reason == DLL_PROCESS_ATTACH) {          /* no loader calls, no thread, no process under the loader lock */
        mp_rt_init();
#ifndef MP_FAKE_STEAM
        g_self = h;
#endif
        MP_MUTEX_INIT(&g_init_mu); MP_MUTEX_INIT(&g_log_mu); MP_MUTEX_INIT(&g_ring_mu); MP_MUTEX_INIT(&g_steam_mu);
        /* LD2: the start counts here already (a crash while the game loads, before InitFlat, counts too). Only file calls, which are
         * allowed under the loader lock; no folder is made, and the paths are found again later (the environment may still change). */
        if (is_game()) {
            find_dir_as(0);
            count_install_start();
            g_counted = 1;
            g_dir_done = 0; g_dir[0] = 0; g_app[0] = 0; g_dir8[0] = 0;
        }
    }
    return 1;
}

unsigned char SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg) {
    typedef unsigned char (*fn)(int32_t, void *);
    fn f = (fn)real_once(&real_next, "SteamAPI_ManualDispatch_GetNextCallback");
    if (!f) return 0;
    unsigned char r = f(pipe, msg);
    if (r && msg && LOAD(ring_on)) {
        const struct cbmsg *m = msg;
        if (m->id == MPNET_CB_SESSION_REQUEST || m->id == MPNET_CB_SESSION_FAILED || m->id == MPNET_CB_JOIN_REQUESTED) ring_push(m);
    }
    return r;
}

/* The game thread in the Shutdown hook, holding steam_mu: about 1 s of Steam's callbacks (SteamworksApi.CloseSessions of the relay).
 * A session request in that time is closed: a pending request is a session too when Steam is let go of. */
static void drain_steam(void) {
    int32_t (*pipe_f)(void) = (int32_t (*)(void))__atomic_load_n(&real_pipe, __ATOMIC_ACQUIRE);
    void (*run)(int32_t) = (void (*)(int32_t))__atomic_load_n(&real_run, __ATOMIC_ACQUIRE);
    void (*free_f)(int32_t) = (void (*)(int32_t))__atomic_load_n(&real_free, __ATOMIC_ACQUIRE);
    unsigned char (*next)(int32_t, void *) = (unsigned char (*)(int32_t, void *))__atomic_load_n(&real_next, __ATOMIC_ACQUIRE);
    void *(*msgs_f)(void) = (void *(*)(void))__atomic_load_n(&real_msgs, __ATOMIC_ACQUIRE);
    unsigned char (*close_f)(void *, const void *) = (unsigned char (*)(void *, const void *))__atomic_load_n(&real_close, __ATOMIC_ACQUIRE);
    if (!pipe_f || !run || !free_f || !next) { logline("net: Steam lacks a dispatch function, no callbacks before Shutdown"); return; }
    int32_t pipe = pipe_f();
    void *msgs = 0;                                          /* asked for only when a request comes */
    for (uint64_t t0 = GetTickCount64();;) {
        run(pipe);
        struct cbmsg m;
        for (int k = 0; k < 256 && next(pipe, &m); k++) {
            if (m.id == MPNET_CB_SESSION_REQUEST && m.param && m.size >= 136 && msgs_f && close_f && (msgs || (msgs = msgs_f())))
                close_f(msgs, m.param);
            free_f(pipe);
        }
        if (GetTickCount64() - t0 >= DRAIN_MS) return;
        Sleep(DRAIN_STEP_MS);
    }
}

void SteamAPI_Shutdown(void) {
    typedef void (*fn)(void);
    int prev = __atomic_exchange_n(&net_state, N_STOPPING, __ATOMIC_ACQ_REL);   /* from now on no mpnet_start begins */
    fn f = (fn)real_once(&real_shut, "SteamAPI_Shutdown");
    if (prev != N_OFF && prev != N_STOPPING) {
        uint64_t t0 = GetTickCount64();
        while (prev == N_STARTING && LOAD(start_res) == S_RUNNING && GetTickCount64() - t0 < STOP_MS) Sleep(1);   /* never overlap start */
        int ran = LOAD(start_res) == S_OK;
        if (ran) {
            uint64_t used = GetTickCount64() - t0;
            if (net_stop(used < STOP_MS ? (uint32_t)(STOP_MS - used) : 0) == MP_OK) net_proven();   /* TIMEOUT: the marker stays, nothing more to wait for */
            else {                                           /* its sessions may still be open: never shut Steam down under them */
                STORE(steam_dead, 1);
                logline("net: mpnet_stop did not finish in time, real Shutdown skipped");
                return;
            }
        }
        STORE(steam_dead, 1);                                /* first: no Steam call of another thread begins from now on */
        if (!steam_lock(STEAM_LOCK_MS)) { logline("net: steam_mu not free after %d ms, real Shutdown skipped", STEAM_LOCK_MS); return; }
        if (ran && init_result == 0) drain_steam();
        if (f) f();
        MP_MUTEX_UNLOCK(&g_steam_mu);
        int now = delete_file("update_now");                 /* AP-56: "Update now" on the title: install, then Steam starts the game again */
        if (ran && LOAD(proven) && file_there("update\\staged.json")) spawn_helper(now ? "relaunch" : "install", netv);   /* AP-23: installs after the game ended */
        else if (ran && LOAD(proven) && !now && art_pending()) spawn_helper("art", netv);   /* B7: build the partner's pictures in after the game ended */
        else if (now) logline("update now: no install helper in this game, start the game again");
        return;
    }
    if (prev != N_STOPPING && f) f();   /* a second Shutdown never reaches Steam: the first may still drain, or skipped it on purpose */
}

static void take_game_mutex(void) {             /* waits for an install helper at work, then holds the mutex until the game ends */
    HANDLE m = CreateMutexW(0, 0, GAME_MUTEX);
    DWORD w = m ? WaitForSingleObject(m, GAME_WAIT_MS) : 0xFFFFFFFFul;
    if (w == 0 || w == 0x80ul) STORE(g_game_held, 1);                /* WAIT_OBJECT_0, WAIT_ABANDONED */
    else logline("game lock not taken (%u), starting anyway; no install helper in this game", (unsigned)w);
}

int SteamAPI_InitFlat(char *err_msg) {
    int r;
    static int mutex_taken;
    if (is_game() && !__atomic_exchange_n(&mutex_taken, 1, __ATOMIC_ACQ_REL)) {
        MP_MUTEX_LOCK(&g_init_mu); find_dir(); MP_MUTEX_UNLOCK(&g_init_mu);
        take_game_mutex();
        art_repair();
    }
#ifdef MP_FAKE_STEAM
    r = mp_fake_init(err_msg);
#else
    typedef int (*fn)(char *);
    fn f = (fn)orig_fn("SteamAPI_InitFlat");
    if (!f) { if (err_msg) { err_msg[0] = 'N'; err_msg[1] = 'o'; err_msg[2] = 0; } r = 1; }   /* the game logs this, runs without Steam */
    else r = f(err_msg);
#endif
    if (is_game() && !LOAD(net_spawned)) {                   /* a second InitFlat changes nothing */
        real_once(&real_next, "SteamAPI_ManualDispatch_GetNextCallback"); real_once(&real_shut, "SteamAPI_Shutdown");
        real_once(&real_set, "SteamAPI_ISteamUserStats_SetAchievement");
        real_once(&real_pipe, "SteamAPI_GetHSteamPipe"); real_once(&real_run, "SteamAPI_ManualDispatch_RunFrame");
        real_once(&real_free, "SteamAPI_ManualDispatch_FreeLastCallback");
        real_once(&real_msgs, "SteamAPI_SteamNetworkingMessages_SteamAPI_v002");
        real_once(&real_close, "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser");
        MP_MUTEX_LOCK(&g_init_mu);
        find_dir();
        state_word = file_there("shim.starting") ? "inactive" : "loaded";
        delete_file("update_now");                           /* AP-56: one of a game that never reached its Shutdown */
        MP_MUTEX_UNLOCK(&g_init_mu);
        init_result = r;
        write_state("loading");
        write_atomic("art_helper", "1\n");                   /* B7: this loader builds a received pictures set in at the game's end (the mod says "next start") */
        logline("SteamAPI_InitFlat -> %d", r);
        if (!g_counted) count_install_start();
        if (g_undo[0] && LOAD(g_game_held)) spawn_helper("undo", g_undo);
        debug_log_terminal();
        net_spawn();
    }
    return r;
}

unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name) {
    typedef unsigned char (*fn)(void *, const char *);
    if (name && name[0] == 'm' && name[1] == 'p' && name[2] == '|') {
        MP_MUTEX_LOCK(&g_init_mu);
        if (!g_init_done) { g_init_done = 1; lazy_init(); }
        int echo = g_active && g_marker_pending && !strncmp(name, "mp|io|!echo ", 12);
        MP_MUTEX_UNLOCK(&g_init_mu);
        if (g_active) {
            mp_chan_set(name);
            if (echo) {
                MP_MUTEX_LOCK(&g_init_mu);
                if (g_marker_pending) { g_marker_pending = 0; delete_file("shim.starting"); logline("first echo, crash marker removed"); }
                MP_MUTEX_UNLOCK(&g_init_mu);
            }
            return 0;                             /* false: the game skips StoreStats and its Steam round trip */
        }
    }
    fn f = name ? (fn)real_once(&real_set, "SteamAPI_ISteamUserStats_SetAchievement") : 0;
    return f ? f(self, name) : 0;
}
