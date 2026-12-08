/* TEST DOUBLE for the real steam_api64.dll, installed next to the proxy as steam_api64_orig.dll ("the original" every forwarder and
 * hook ends in). Windows port of ../shim-spike/libsteam_api_stub.c, only for harness_win.c, never shipped. Counts calls so the
 * harness can see what got through (it reads the counters with GetProcAddress on this DLL). Callbacks for the GetNextCallback
 * hook: the harness fills stub_script, or sets stub_stream to have that many callbacks of id 337 with a running number in the
 * first 4 bytes. STUB_INIT=0 in the environment lets InitFlat succeed ("Steam is up"). */
#include "../net/win/winapi.h"
#include <string.h>

#define X __declspec(dllexport)
IMP DWORD WINAPI GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
void mp_rt_init(void);
__attribute__((no_stack_protector)) BOOL WINAPI DllMain(HANDLE h, DWORD reason, void *reserved)
{
    (void)h; (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) mp_rt_init();
    return 1;
}

static char obj;
X int stub_set, stub_get, stub_store, stub_init, stub_shutdown;
struct stub_cb { int32_t id; int32_t size; uint8_t byte; int null_param; };
X struct stub_cb stub_script[64];
X int stub_script_n, stub_script_pos;
X int64_t stub_stream, stub_stream_pos;
static uint8_t cb_buf[1024];                                    /* reused by every call, like Steam's own buffer */

X int SteamAPI_InitFlat(char *err)
{
    WCHAR v[4];
    stub_init++;
    if (GetEnvironmentVariableW(u"STUB_INIT", v, 4) == 1 && v[0] == '0') { if (err) err[0] = 0; return 0; }
    if (err) memcpy(err, "stub: no steam", 15);
    return 1;
}
X void SteamAPI_Shutdown(void) { stub_shutdown++; }
X void *SteamAPI_SteamUserStats_v013(void) { return &obj; }
X void *SteamAPI_SteamApps_v009(void) { return &obj; }
X void *SteamAPI_SteamUtils_v010(void) { return &obj; }
X const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(void *self) { (void)self; return "stubland"; }
X unsigned char SteamAPI_ISteamUserStats_SetAchievement(void *self, const char *name) { (void)self; (void)name; stub_set++; return 1; }
X unsigned char SteamAPI_ISteamUserStats_GetAchievement(void *self, const char *name, unsigned char *a)
{
    (void)self; stub_get++; *a = strcmp(name, "REAL_ACH") == 0; return 1;
}
X unsigned char SteamAPI_ISteamUserStats_StoreStats(void *self) { (void)self; stub_store++; return 1; }
X unsigned char SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(void *self) { (void)self; return 1; }

struct msg { int32_t user, id; void *param; int32_t size; };    /* CallbackMsg_t */
X unsigned char SteamAPI_ManualDispatch_GetNextCallback(int32_t pipe, void *m)
{
    struct msg *o = m;
    (void)pipe;
    if (stub_stream_pos < stub_stream) {
        int64_t n = stub_stream_pos++;
        memcpy(cb_buf, &n, 4); memset(cb_buf + 4, 0x55, 260);
        *o = (struct msg){ 1, 337, cb_buf, 264 };
        return 1;
    }
    if (stub_script_pos >= stub_script_n) return 0;
    struct stub_cb c = stub_script[stub_script_pos++];
    for (int i = 0; i < c.size && i < (int)sizeof cb_buf; i++) cb_buf[i] = (uint8_t)(c.byte + i);
    *o = (struct msg){ 1, c.id, c.null_param ? NULL : cb_buf, c.size };
    return 1;
}
