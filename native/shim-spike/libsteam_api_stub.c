/* Test double for the real libsteam_api.so ("the original" the shim forwards to). Counts calls so the harness can see what got through. */
#include <string.h>

#include "flat.h"

static char obj;
int stub_set, stub_get, stub_store, stub_init;   /* read by the harness */

int SteamAPI_InitFlat(char *err) { stub_init++; if (err) strcpy(err, "stub: no steam"); return 1; }
Iface SteamAPI_SteamUserStats_v013(void) { return &obj; }
Iface SteamAPI_SteamApps_v009(void) { return &obj; }
Iface SteamAPI_SteamUtils_v010(void) { return &obj; }
const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(Iface self) { (void)self; return "stubland"; }
bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *name) { (void)self; (void)name; stub_set++; return true; }
bool SteamAPI_ISteamUserStats_GetAchievement(Iface self, const char *name, bool *a) { (void)self; stub_get++; *a = strcmp(name, "REAL_ACH") == 0; return true; }
bool SteamAPI_ISteamUserStats_StoreStats(Iface self) { (void)self; stub_store++; return true; }
bool SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(Iface self) { (void)self; return true; }
bool SteamAPI_ManualDispatch_GetNextCallback(int32_t p, void *m) { (void)p; (void)m; return false; }
