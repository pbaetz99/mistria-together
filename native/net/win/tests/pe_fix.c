/* Windows build only (make test-win): the three PE files test_install checks exports with. PE_GAME: a program that imports
 * three functions from steam_api64.dll. Otherwise a DLL that exports them, or with PE_MISSING only two of them. Never run. */
#ifdef PE_GAME
__declspec(dllimport) int SteamAPI_InitFlat(void);
__declspec(dllimport) int SteamAPI_Shutdown(void);
__declspec(dllimport) int SteamAPI_RunCallbacks(void);
int start(void) { return SteamAPI_InitFlat() + SteamAPI_Shutdown() + SteamAPI_RunCallbacks(); }
#else
__declspec(dllexport) int SteamAPI_InitFlat(void) { return 1; }
__declspec(dllexport) int SteamAPI_Shutdown(void) { return 2; }
#ifndef PE_MISSING
__declspec(dllexport) int SteamAPI_RunCallbacks(void) { return 3; }
#endif
#endif
