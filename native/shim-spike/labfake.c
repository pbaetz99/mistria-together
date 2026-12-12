/*
 * libmpshim_labfake.so - LAB ONLY. Stands in for Steam so the game creates its Steam client without a running Steam and the
 * steam_* builtins reach the shim. Preload it AFTER the shim (tools/lab.sh: MISTRIA_LAB_FAKE_STEAM=1):
 *   LD_PRELOAD=libmpshim.so:libmpshim_labfake.so
 * The shim's dlsym(RTLD_NEXT) then finds these definitions instead of the real libsteam_api.so. Never in the Steam start option.
 */
#include "flat.h"
#include <stdlib.h>
#include <time.h>

#define EXPORT __attribute__((visibility("default")))
static char dummy[256];   /* every interface pointer; the game only passes it back */

EXPORT int SteamAPI_InitFlat(char *err) { if (err) err[0] = 0; return 0; }
EXPORT void SteamAPI_Shutdown(void) {}
EXPORT int32_t SteamAPI_GetHSteamPipe(void) { return 1; }
EXPORT void SteamAPI_ManualDispatch_Init(void) {}
EXPORT void SteamAPI_ManualDispatch_RunFrame(int32_t p) { (void)p; }
EXPORT bool SteamAPI_ManualDispatch_GetNextCallback(int32_t p, void *m) { (void)p; (void)m; return false; }
EXPORT void SteamAPI_ManualDispatch_FreeLastCallback(int32_t p) { (void)p; }
EXPORT bool SteamAPI_ManualDispatch_GetAPICallResult(int32_t p, uint64_t c, void *d, int s, int e, bool *f) {
    (void)p; (void)c; (void)d; (void)s; (void)e; (void)f; return false;
}
EXPORT Iface SteamAPI_SteamApps_v009(void) { return dummy; }
EXPORT Iface SteamAPI_SteamFriends_v018(void) { return dummy; }
/* the lab's stand-in for a Steam call of the net thread (libmpnet_fake.so with FAKENET_WORK=4): LABFAKE_CALL_MS long */
EXPORT int SteamAPI_ISteamFriends_GetFriendCount(Iface self, int flags) {
    const char *ms = getenv("LABFAKE_CALL_MS");
    struct timespec t = { 0, (ms ? atol(ms) : 30) % 1000 * 1000000L };
    (void)self; (void)flags;
    nanosleep(&t, NULL);
    return 0;
}
EXPORT Iface SteamAPI_SteamUserStats_v013(void) { return dummy; }
EXPORT Iface SteamAPI_SteamUtils_v010(void) { return dummy; }
EXPORT Iface SteamAPI_SteamScreenshots_v003(void) { return dummy; }
EXPORT const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(Iface self) { (void)self; return "english"; }
EXPORT bool SteamAPI_ISteamUserStats_GetAchievement(Iface self, const char *n, bool *a) { (void)self; (void)n; if (a) *a = false; return true; }
EXPORT bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *n) { (void)self; return n != 0; }
EXPORT bool SteamAPI_ISteamUserStats_ResetAllStats(Iface self, bool a) { (void)self; (void)a; return true; }
EXPORT bool SteamAPI_ISteamUserStats_StoreStats(Iface self) { (void)self; return true; }
EXPORT bool SteamAPI_ISteamUtils_IsSteamInBigPictureMode(Iface self) { (void)self; return false; }
EXPORT bool SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(Iface self) { (void)self; return false; }
EXPORT bool SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput(Iface self, int m, int x, int y, int w, int h) {
    (void)self; (void)m; (void)x; (void)y; (void)w; (void)h; return false;
}
EXPORT uint32_t SteamAPI_ISteamScreenshots_AddScreenshotToLibrary(Iface self, const char *a, const char *b, int w, int h) {
    (void)self; (void)a; (void)b; (void)w; (void)h; return 0;
}
EXPORT void SteamAPI_ISteamScreenshots_HookScreenshots(Iface self, bool hook) { (void)self; (void)hook; }
EXPORT bool SteamAPI_ISteamNetworkingSockets_CloseConnection(Iface self, uint32_t c, int r, const char *d, bool l) {
    (void)self; (void)c; (void)r; (void)d; (void)l; return false;
}
EXPORT bool SteamAPI_ISteamNetworkingSockets_CloseListenSocket(Iface self, uint32_t s) { (void)self; (void)s; return false; }
EXPORT int32_t SteamGameServer_GetHSteamPipe(void) { return 0; }
EXPORT void SteamGameServer_Shutdown(void) {}
