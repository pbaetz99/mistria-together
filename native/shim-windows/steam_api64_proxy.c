/* steam_api64.dll proxy for Fields of Mistria (Windows). The real DLL is renamed steam_api64_orig.dll.
 *
 * - Every export except the three below is a pure forwarder (steam_api64.def, made by gen_def.py): no code, no
 *   loader-lock risk, survives SDK changes as long as gen_def.py is rerun for the new DLL.
 * - SteamAPI_InitFlat loads the original on first call (never in DllMain: LoadLibrary there is forbidden).
 * - SteamAPI_ISteamUserStats_SetAchievement / GetAchievement hand names starting with "mp|" to ../common/channel.c
 *   and forward everything else, so real achievements keep working.
 * Build: see build.md. Do not include windows.h (channel.h declares what it needs). */
#include "../common/channel.h"

#define WINAPI __stdcall
typedef void *HMODULE;
typedef unsigned short wchar16;   /* UTF-16 code unit; u"" literals need no CRT */
#define DLL_PROCESS_ATTACH 1
#define ORIG_NAME u"steam_api64_orig.dll"

__declspec(dllimport) HMODULE WINAPI LoadLibraryW(const wchar16 *);
__declspec(dllimport) void *WINAPI GetProcAddress(HMODULE, const char *);
__declspec(dllimport) unsigned long WINAPI GetModuleFileNameW(HMODULE, wchar16 *, unsigned long);
__declspec(dllimport) size_t WINAPI VirtualQuery(const void *, void *, size_t);

/* Build marker: Setup-Shim.ps1 looks for this ASCII string to tell the proxy from the original DLL. */
__declspec(dllexport) const char mp_shim_marker[] = "MPSHIM-PROXY-1";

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
#endif

typedef struct { void *base, *alloc_base; unsigned long alloc_prot; unsigned short part, pad; size_t size;
                 unsigned long state, prot, type; } mbi_t;
_Static_assert(sizeof(mbi_t) == 48 && sizeof(mp_mutex_t) == 40, "x64 Windows layouts");

/* Committed, writable, not guarded for the whole range. Called on the game thread, which owns the GML buffer. */
static int addr_ok(void *p, size_t n) {
    char *a = p, *end = a + n;
    while (a < end) {
        mbi_t m;
        if (VirtualQuery(a, &m, sizeof m) != sizeof m) return 0;
        if (m.state != 0x1000 || !(m.prot & 0x4C) || (m.prot & 0x101)) return 0;   /* COMMIT; RW|WC|XRW; no GUARD|NOACCESS */
        a = (char *)m.base + m.size;
    }
    return 1;
}

int WINAPI DllMain(HMODULE h, unsigned long reason, void *reserved) {
    (void)reserved; (void)h;
    if (reason == DLL_PROCESS_ATTACH) {          /* only plain init: no loader calls under the loader lock */
#ifndef MP_FAKE_STEAM
        g_self = h;
#endif
        mp_chan_init();
        mp_chan_set_addr_check(addr_ok);
    }
    return 1;
}

#ifdef MP_FAKE_STEAM
int mp_fake_init(char *err);                      /* fake_steam.c */
#endif

int SteamAPI_InitFlat(char *err_msg) {
#ifdef MP_FAKE_STEAM
    return mp_fake_init(err_msg);
#else
    typedef int (*fn)(char *);
    fn f = (fn)orig_fn("SteamAPI_InitFlat");
    if (!f) { err_msg[0] = 'N'; err_msg[1] = 'o'; err_msg[2] = 0; return 1; }   /* the game logs this and runs without Steam */
    return f(err_msg);
#endif
}

unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name) {
    typedef unsigned char (*fn)(void *, const char *);
    if (mp_chan_set(name)) return 0;              /* false: the game skips StoreStats and its Steam round trip */
    fn f = (fn)orig_fn("SteamAPI_ISteamUserStats_SetAchievement");
    return f ? f(self, name) : 0;
}

unsigned char SteamAPI_ISteamUserStats_GetAchievement(void *self, const char *name, unsigned char *achieved) {
    typedef unsigned char (*fn)(void *, const char *, unsigned char *);
    int bit;
    if (mp_chan_get(name, &bit)) { if (achieved) *achieved = (unsigned char)bit; return 1; }
    fn f = (fn)orig_fn("SteamAPI_ISteamUserStats_GetAchievement");
    return f ? f(self, name, achieved) : 0;
}
