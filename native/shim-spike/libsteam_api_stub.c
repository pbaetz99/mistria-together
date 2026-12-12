/* Test double for the real libsteam_api.so ("the original" the shim forwards to). Counts calls so the harness can see what got through.
 * Callbacks for the GetNextCallback hook: the harness fills stub_script, or sets stub_stream to have that many callbacks of id 337
 * with a running number in the first 4 bytes. STUB_INIT=0 in the environment lets InitFlat succeed ("Steam is up"). */
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "flat.h"

static char obj;
int stub_set, stub_get, stub_store, stub_init, stub_shutdown;   /* read by the harness */
/* Shutdown hook (harness sd-*): RunFrame/FreeLastCallback/CloseSessionWithUser counts, Steam calls that overlapped the real Shutdown
 * or came after it (stub_overlap), RunFrame after it (stub_late). STUB_CALL_MS: how long the stand-in call GetFriendCount takes. */
int stub_runframe, stub_free, stub_closed, stub_overlap, stub_late;
static int in_call, shut_begun;
#define A_ADD(v, n) __atomic_add_fetch(&(v), (n), __ATOMIC_SEQ_CST)
#define A_GET(v) __atomic_load_n(&(v), __ATOMIC_SEQ_CST)
struct stub_cb { int32_t id; int32_t size; uint8_t byte; int null_param; };
struct stub_cb stub_script[64];
int stub_script_n, stub_script_pos;
long stub_stream, stub_stream_pos;
static uint8_t cb_buf[1024];                                    /* reused by every call, like Steam's own buffer */

int SteamAPI_InitFlat(char *err) {
    const char *up = getenv("STUB_INIT");
    stub_init++;
    if (up && atoi(up) == 0) { if (err) err[0] = 0; return 0; }
    if (err) strcpy(err, "stub: no steam");
    return 1;
}
void SteamAPI_Shutdown(void) {                                 /* STUB_SHUTDOWN_MS: a slow Shutdown (measure_test.c, case during) */
    const char *ms = getenv("STUB_SHUTDOWN_MS");
    __atomic_store_n(&shut_begun, 1, __ATOMIC_SEQ_CST);
    if (A_GET(in_call)) A_ADD(stub_overlap, 1);
    stub_shutdown++;
    if (ms) { struct timespec t = { 0, atol(ms) % 1000 * 1000000L }; nanosleep(&t, NULL); }
}
Iface SteamAPI_SteamUserStats_v013(void) { return &obj; }
Iface SteamAPI_SteamApps_v009(void) { return &obj; }
Iface SteamAPI_SteamUtils_v010(void) { return &obj; }
const char *SteamAPI_ISteamApps_GetCurrentGameLanguage(Iface self) { (void)self; return "stubland"; }
bool SteamAPI_ISteamUserStats_SetAchievement(Iface self, const char *name) { (void)self; (void)name; stub_set++; return true; }
bool SteamAPI_ISteamUserStats_GetAchievement(Iface self, const char *name, bool *a) { (void)self; stub_get++; *a = strcmp(name, "REAL_ACH") == 0; return true; }
bool SteamAPI_ISteamUserStats_StoreStats(Iface self) { (void)self; stub_store++; return true; }
bool SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(Iface self) { (void)self; return true; }

struct msg { int32_t user, id; void *param; int32_t size; };    /* CallbackMsg_t */
bool SteamAPI_ManualDispatch_GetNextCallback(int32_t p, void *m) {
    struct msg *o = m;
    (void)p;
    if (stub_stream_pos < stub_stream) {
        long n = stub_stream_pos++;
        memcpy(cb_buf, &n, 4); memset(cb_buf + 4, 0x55, 260);
        *o = (struct msg){ 1, 337, cb_buf, 264 };
        return true;
    }
    if (stub_script_pos >= stub_script_n) return false;
    struct stub_cb c = stub_script[stub_script_pos++];
    for (int i = 0; i < c.size && i < (int)sizeof cb_buf; i++) cb_buf[i] = (uint8_t)(c.byte + i);
    *o = (struct msg){ 1, c.id, c.null_param ? NULL : cb_buf, c.size };
    return true;
}

int32_t SteamAPI_GetHSteamPipe(void) { return 7; }
void SteamAPI_ManualDispatch_RunFrame(int32_t p) { (void)p; A_ADD(stub_runframe, 1); if (A_GET(shut_begun)) A_ADD(stub_late, 1); }
void SteamAPI_ManualDispatch_FreeLastCallback(int32_t p) { (void)p; A_ADD(stub_free, 1); }
Iface SteamAPI_SteamNetworkingMessages_SteamAPI_v002(void) { return &obj; }
Iface SteamAPI_SteamFriends_v018(void) { return &obj; }
bool SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser(Iface self, const void *identity) { (void)self; (void)identity; A_ADD(stub_closed, 1); return true; }
int SteamAPI_ISteamFriends_GetFriendCount(Iface self, int flags) {   /* a Steam call of the net thread (fakenet WORK_CALL) */
    const char *ms = getenv("STUB_CALL_MS");
    (void)self; (void)flags;
    A_ADD(in_call, 1);
    if (A_GET(shut_begun)) A_ADD(stub_overlap, 1);
    for (long i = ms ? atol(ms) : 0; i > 0 && !A_GET(shut_begun); i--) { struct timespec t = { 0, 1000000L }; nanosleep(&t, NULL); }
    if (A_GET(shut_begun)) A_ADD(stub_overlap, 1);                   /* still in here when the real Shutdown began */
    A_ADD(in_call, -1);
    return 3;
}
