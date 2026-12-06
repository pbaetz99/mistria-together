/* Prototypes of the 26 Steam flat-API functions that Fields of Mistria imports (nm -D, build 25915137). */
#ifndef FLAT_H
#define FLAT_H
#include <stdbool.h>
#include <stdint.h>

typedef void *Iface; /* ISteamApps*, ISteamUserStats*, ... */

int SteamAPI_InitFlat(char *out_err_msg /* char[1024] or NULL */);
void SteamAPI_Shutdown(void);
int32_t SteamAPI_GetHSteamPipe(void);
void SteamAPI_ManualDispatch_Init(void);
void SteamAPI_ManualDispatch_RunFrame(int32_t pipe);
bool SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *msg);
void SteamAPI_ManualDispatch_FreeLastCallback(int32_t pipe);
bool SteamAPI_ManualDispatch_GetAPICallResult(int32_t pipe, uint64_t call, void *dst, int size, int expected, bool *failed);
Iface SteamAPI_SteamApps_v009(void);
Iface SteamAPI_SteamUserStats_v013(void);
Iface SteamAPI_SteamUtils_v010(void);
Iface SteamAPI_SteamScreenshots_v003(void);
const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(Iface self);
bool SteamAPI_ISteamUserStats_GetAchievement(Iface self, const char *name, bool *achieved);
bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *name);
bool SteamAPI_ISteamUserStats_ResetAllStats(Iface self, bool achievements_too);
bool SteamAPI_ISteamUserStats_StoreStats(Iface self);
bool SteamAPI_ISteamUtils_IsSteamInBigPictureMode(Iface self);
bool SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(Iface self);
bool SteamAPI_ISteamUtils_ShowFloatingGamepadTextInput(Iface self, int mode, int x, int y, int w, int h);
uint32_t SteamAPI_ISteamScreenshots_AddScreenshotToLibrary(Iface self, const char *file, const char *thumb, int w, int h);
void SteamAPI_ISteamScreenshots_HookScreenshots(Iface self, bool hook);
bool SteamAPI_ISteamNetworkingSockets_CloseConnection(Iface self, uint32_t conn, int reason, const char *dbg, bool linger);
bool SteamAPI_ISteamNetworkingSockets_CloseListenSocket(Iface self, uint32_t sock);
int32_t SteamGameServer_GetHSteamPipe(void);
void SteamGameServer_Shutdown(void);

/* Shim's own exports (harness only). */
const char *mp_shim_version(void);
int mp_shim_stats(char *buf, unsigned cap);
#endif
