/* LAB BUILD ONLY (-DMP_FAKE_STEAM). Pretends Steam initialised so the game creates its Steam client and the
 * steam_* builtins reach the channel in an environment without Steam (Proton lab). Never ship this DLL and never
 * install it on a PC that has Steam: it also needs MP_LAB_FAKE_STEAM=1 in the process environment, otherwise
 * InitFlat reports failure like a missing Steam. The export list is fake_exports.txt. SteamAPI_Shutdown and
 * SteamAPI_ManualDispatch_GetNextCallback are the proxy's own hooks in every build; here they end in the two mp_fake_* below. */
#include <stddef.h>
typedef unsigned short wchar16;
__declspec(dllimport) unsigned long __stdcall GetEnvironmentVariableW(const wchar16 *, wchar16 *, unsigned long);

static char dummy[256];   /* stands in for every ISteam* interface pointer; the game only passes it back to us */

int mp_fake_init(char *err) {
    wchar16 v[4];
    if (GetEnvironmentVariableW(u"MP_LAB_FAKE_STEAM", v, 4) == 1 && v[0] == '1') return 0;
    const char *m = "fake steam locked: MP_LAB_FAKE_STEAM is not 1";
    for (int i = 0; (err[i] = m[i]); i++) {}
    return 1;
}
void mp_fake_shutdown(void) {}                    /* what the proxy's own Shutdown and GetNextCallback hooks call as "the original" */
int SteamAPI_GetHSteamPipe(void) { return 1; }
void SteamAPI_ManualDispatch_Init(void) {}
void SteamAPI_ManualDispatch_RunFrame(int pipe) { (void)pipe; }
unsigned char mp_fake_next_callback(int pipe, void *msg) { (void)pipe; (void)msg; return 0; }
void SteamAPI_ManualDispatch_FreeLastCallback(int pipe) { (void)pipe; }
unsigned char SteamAPI_ManualDispatch_GetAPICallResult(int pipe, unsigned long long c, void *p, int n, int e, unsigned char *f) {
    (void)pipe; (void)c; (void)p; (void)n; (void)e; (void)f; return 0;
}
void *SteamAPI_SteamApps_v009(void) { return dummy; }
void *SteamAPI_SteamUserStats_v013(void) { return dummy; }
void *SteamAPI_SteamUtils_v010(void) { return dummy; }
void *SteamAPI_SteamScreenshots_v003(void) { return dummy; }
const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(void *self) { (void)self; return "english"; }
unsigned char SteamAPI_ISteamUserStats_GetAchievement(void *self, const char *n, unsigned char *a) { (void)self; (void)n; if (a) *a = 0; return 1; }
unsigned char SteamAPI_ISteamUserStats_ResetAllStats(void *self, unsigned char a) { (void)self; (void)a; return 0; }
unsigned char SteamAPI_ISteamUserStats_StoreStats(void *self) { (void)self; return 1; }
unsigned char SteamAPI_ISteamUtils_IsSteamInBigPictureMode(void *self) { (void)self; return 0; }
unsigned char SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(void *self) { (void)self; return 0; }
unsigned char SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput(void *self) { (void)self; return 0; }
unsigned int SteamAPI_ISteamScreenshots_AddScreenshotToLibrary(void *self) { (void)self; return 0; }
void SteamAPI_ISteamScreenshots_HookScreenshots(void *self, unsigned char h) { (void)self; (void)h; }
unsigned char SteamAPI_ISteamNetworkingSockets_CloseConnection(void *self) { (void)self; return 0; }
unsigned char SteamAPI_ISteamNetworkingSockets_CloseListenSocket(void *self) { (void)self; return 0; }
int SteamGameServer_GetHSteamPipe(void) { return 0; }
void SteamGameServer_Shutdown(void) {}
