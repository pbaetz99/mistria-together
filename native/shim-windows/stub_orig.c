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
/* Shutdown hook (harness sd-*), as in ../shim-spike/libsteam_api_stub.c: RunFrame/FreeLastCallback/CloseSessionWithUser counts, Steam
 * calls that overlapped the real Shutdown or came after it (stub_overlap), RunFrame after it (stub_late); STUB_CALL_MS: how long the
 * stand-in call GetFriendCount takes at most (it ends early once the real Shutdown began). */
X int stub_runframe, stub_free, stub_closed, stub_overlap, stub_late;
static int in_call, shut_begun;
#define A_ADD(v, n) __atomic_add_fetch(&(v), (n), __ATOMIC_SEQ_CST)
#define A_GET(v) __atomic_load_n(&(v), __ATOMIC_SEQ_CST)
IMP uint64_t WINAPI GetTickCount64(void);
static int env_int(const WCHAR *name)
{
    WCHAR v[12]; int n = 0;
    DWORD k = GetEnvironmentVariableW(name, v, 12);
    for (DWORD i = 0; i < k && i < 11 && v[i] >= '0' && v[i] <= '9'; i++) n = n * 10 + (v[i] - '0');
    return n;
}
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
X void SteamAPI_Shutdown(void)
{
    __atomic_store_n(&shut_begun, 1, __ATOMIC_SEQ_CST);
    if (A_GET(in_call)) A_ADD(stub_overlap, 1);
    stub_shutdown++;
    Sleep((DWORD)env_int(u"STUB_SHUTDOWN_MS"));
}
X int32_t SteamAPI_GetHSteamPipe(void) { return 7; }
X void SteamAPI_ManualDispatch_RunFrame(int32_t p) { (void)p; A_ADD(stub_runframe, 1); if (A_GET(shut_begun)) A_ADD(stub_late, 1); }
X void SteamAPI_ManualDispatch_FreeLastCallback(int32_t p) { (void)p; A_ADD(stub_free, 1); }
X void *SteamAPI_SteamNetworkingMessages_SteamAPI_v002(void) { return &obj; }
X unsigned char SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser(void *self, const void *id) { (void)self; (void)id; A_ADD(stub_closed, 1); return 1; }
X int SteamAPI_ISteamFriends_GetFriendCount(void *self, int flags)   /* a Steam call of the net thread (fakenet WORK_CALL) */
{
    (void)self; (void)flags;
    A_ADD(in_call, 1);
    if (A_GET(shut_begun)) A_ADD(stub_overlap, 1);
    uint64_t end = GetTickCount64() + (uint64_t)env_int(u"STUB_CALL_MS");
    while (GetTickCount64() < end && !A_GET(shut_begun)) Sleep(1);
    if (A_GET(shut_begun)) A_ADD(stub_overlap, 1);                   /* still in here when the real Shutdown began */
    A_ADD(in_call, -1);
    return 3;
}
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
