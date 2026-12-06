/* steam_api64.dll proxy for Fields of Mistria (Windows). The real DLL is renamed steam_api64_orig.dll.
 * Same channel as the Linux shim (../common/channel.h, docs/PLAN-V6-NETCODE.md sections 3 to 5):
 * - Every export except the two below is a pure forwarder (steam_api64.def, made by gen_def.py): no code, no loader-lock risk.
 * - SteamAPI_InitFlat loads the original on first call (never in DllMain: LoadLibrary there is forbidden) and, in the game
 *   process, writes %LOCALAPPDATA%\FieldsOfMistria\momi_mp\shim_state ("loaded|inactive pid=<p> init=<r>").
 * - SteamAPI_ISteamUserStats_SetAchievement hands names starting with "mp|" to channel.c and returns false; others are forwarded.
 *   The slot goes to the process environment with SetEnvironmentVariableW (UTF-8 -> UTF-16); the game's GML is expected to read it
 *   with GetEnvironmentVariableW (a CRT getenv would not see it: the CRT keeps its own copy). Lazy init on the first mp| call, only
 *   in FieldsOfMistria.exe, with crash marker momi_mp\shim.starting and a slot self-test, like the Linux shim.
 * Build: see build.md. Do not include windows.h (channel.h declares what it needs). */
#include "../common/channel.h"

#define WINAPI __stdcall
typedef void *HMODULE, *HANDLE;
typedef unsigned short wchar16;   /* UTF-16 code unit; u"" literals need no CRT */
#define DLL_PROCESS_ATTACH 1
#define ORIG_NAME u"steam_api64_orig.dll"
#define ENV_IN u"MOMI_MP_IN"
#define GAME_EXE u"\\fieldsofmistria.exe"         /* compared case-insensitively */
#define CP_UTF8 65001u
#define INVALID_HANDLE ((HANDLE)(long long)-1)
#define PATH_MAX_W 600

__declspec(dllimport) HMODULE WINAPI LoadLibraryW(const wchar16 *);
__declspec(dllimport) void *WINAPI GetProcAddress(HMODULE, const char *);
__declspec(dllimport) unsigned long WINAPI GetModuleFileNameW(HMODULE, wchar16 *, unsigned long);
__declspec(dllimport) unsigned long WINAPI GetEnvironmentVariableW(const wchar16 *, wchar16 *, unsigned long);
__declspec(dllimport) int WINAPI SetEnvironmentVariableW(const wchar16 *, const wchar16 *);
__declspec(dllimport) int WINAPI MultiByteToWideChar(unsigned, unsigned long, const char *, int, wchar16 *, int);
__declspec(dllimport) HANDLE WINAPI CreateFileW(const wchar16 *, unsigned long, unsigned long, void *, unsigned long, unsigned long, HANDLE);
__declspec(dllimport) int WINAPI WriteFile(HANDLE, const void *, unsigned long, unsigned long *, void *);
__declspec(dllimport) int WINAPI CloseHandle(HANDLE);
__declspec(dllimport) int WINAPI DeleteFileW(const wchar16 *);
__declspec(dllimport) unsigned long WINAPI GetFileAttributesW(const wchar16 *);
__declspec(dllimport) int WINAPI CreateDirectoryW(const wchar16 *, void *);
__declspec(dllimport) unsigned long WINAPI GetCurrentProcessId(void);

/* Build marker: Setup-Shim.ps1 looks for this ASCII string to tell the proxy from the original DLL. */
__declspec(dllexport) const char mp_shim_marker[] = "MPSHIM-PROXY-1";

static mp_mutex_t g_init_mu;
static int g_init_done, g_active, g_marker_pending;
static char g_slot[MP_CHAN_SLOT_MAX + 1];
static wchar16 g_wslot[MP_CHAN_SLOT_MAX + 1];
static wchar16 g_dir[PATH_MAX_W];                 /* ...\FieldsOfMistria\momi_mp, empty if unknown */

#ifndef MP_FAKE_STEAM
static HMODULE g_self, g_orig;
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
static void *orig_fn(const char *name) { (void)name; return 0; }   /* lab build: never touches Steam */
int mp_fake_init(char *err);                      /* fake_steam.c */
#endif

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
static void find_dir(void) {                      /* creates FieldsOfMistria\momi_mp if needed, like the mod would */
    unsigned long n = GetEnvironmentVariableW(u"LOCALAPPDATA", g_dir, 400);
    if (!n || n >= 400) { g_dir[0] = 0; return; }
    unsigned at = wcat(g_dir, (unsigned)n, u"\\FieldsOfMistria");
    CreateDirectoryW(g_dir, 0);
    wcat(g_dir, at, u"\\momi_mp");
    CreateDirectoryW(g_dir, 0);
}
static void path_of(wchar16 *out, const wchar16 *name) { wcat(out, wcat(out, wcat(out, 0, g_dir), u"\\"), name); }
static int file_there(const wchar16 *name) {
    wchar16 p[PATH_MAX_W];
    if (!g_dir[0]) return 0;
    path_of(p, name);
    return GetFileAttributesW(p) != 0xFFFFFFFFu;
}
static void write_file(const wchar16 *name, const char *text, unsigned long len) {
    wchar16 p[PATH_MAX_W]; unsigned long w;
    if (!g_dir[0]) return;
    path_of(p, name);
    HANDLE h = CreateFileW(p, 0x40000000u /* GENERIC_WRITE */, 1 /* FILE_SHARE_READ */, 0, 2 /* CREATE_ALWAYS */, 0x80 /* NORMAL */, 0);
    if (h == INVALID_HANDLE) return;
    WriteFile(h, text, len, &w, 0);
    CloseHandle(h);
}
static void delete_file(const wchar16 *name) { wchar16 p[PATH_MAX_W]; if (g_dir[0]) { path_of(p, name); DeleteFileW(p); } }
static unsigned put_dec(char *p, long long v) {   /* decimal, returns length */
    char t[24]; unsigned n = 0, i = 0;
    if (v < 0) { p[i++] = '-'; v = -v; }
    do { t[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) p[i++] = t[--n];
    return i;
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
    if (file_there(u"shim.starting")) return;    /* crash marker: pure pass-through until Setup-Shim-Pruefen lifts it */
    write_file(u"shim.starting", "", 0);
    wchar16 t[4];
    if (!SetEnvironmentVariableW(ENV_IN, u"\x1e") || GetEnvironmentVariableW(ENV_IN, t, 4) != 1 || t[0] != 0x1e) {   /* self-test */
        delete_file(u"shim.starting");
        return;
    }
    mp_chan_init(g_slot, publish);
    g_marker_pending = 1;
    g_active = 1;
}

int WINAPI DllMain(HMODULE h, unsigned long reason, void *reserved) {
    (void)reserved; (void)h;
    if (reason == DLL_PROCESS_ATTACH) {          /* only plain init: no loader calls under the loader lock */
#ifndef MP_FAKE_STEAM
        g_self = h;
#endif
        MP_MUTEX_INIT(&g_init_mu);
    }
    return 1;
}

int SteamAPI_InitFlat(char *err_msg) {
    int r;
#ifdef MP_FAKE_STEAM
    r = mp_fake_init(err_msg);
#else
    typedef int (*fn)(char *);
    fn f = (fn)orig_fn("SteamAPI_InitFlat");
    if (!f) { if (err_msg) { err_msg[0] = 'N'; err_msg[1] = 'o'; err_msg[2] = 0; } r = 1; }   /* the game logs this, runs without Steam */
    else r = f(err_msg);
#endif
    if (is_game()) {
        char s[96]; unsigned n = 0;
        const char *w = 0;
        MP_MUTEX_LOCK(&g_init_mu);
        find_dir();
        w = file_there(u"shim.starting") ? "inactive pid=" : "loaded pid=";
        while (*w) s[n++] = *w++;
        n += put_dec(s + n, GetCurrentProcessId());
        for (w = " init="; *w; ) s[n++] = *w++;
        n += put_dec(s + n, r);
        s[n++] = '\n';
        write_file(u"shim_state", s, n);
        MP_MUTEX_UNLOCK(&g_init_mu);
    }
    return r;
}

unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name) {
    typedef unsigned char (*fn)(void *, const char *);
    if (name && name[0] == 'm' && name[1] == 'p' && name[2] == '|') {
        MP_MUTEX_LOCK(&g_init_mu);
        if (!g_init_done) { g_init_done = 1; lazy_init(); }
        int echo = 0;
        if (g_active && g_marker_pending) {
            const char *e = "mp|io|!echo ";
            echo = 1;
            for (int i = 0; e[i]; i++) if (name[i] != e[i]) { echo = 0; break; }
        }
        MP_MUTEX_UNLOCK(&g_init_mu);
        if (g_active) {
            mp_chan_set(name);
            if (echo) { MP_MUTEX_LOCK(&g_init_mu); if (g_marker_pending) { g_marker_pending = 0; delete_file(u"shim.starting"); } MP_MUTEX_UNLOCK(&g_init_mu); }
            return 0;                             /* false: the game skips StoreStats and its Steam round trip */
        }
    }
    fn f = name ? (fn)orig_fn("SteamAPI_ISteamUserStats_SetAchievement") : 0;
    return f ? f(self, name) : 0;
}
