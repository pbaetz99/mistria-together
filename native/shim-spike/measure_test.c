/* Offline check of libmtmeasure.so (measure.c), built as t/m/FieldsOfMistria against libsteam_api_stub.so (make test-measure).
 * The A0.4 Steam functions the stub lacks are faked here (exported with -rdynamic, found by dlsym(RTLD_DEFAULT)); the friend ids are
 * 17-digit SteamIDs on purpose, so the log check proves none of them reaches the log.
 *   ./FieldsOfMistria normal   A0.4 runs 1 s and ends, then a quit: our rich presence key ends deleted, every message released
 *   ./FieldsOfMistria during   A0.4 still runs when the game shuts Steam down: calls during the real Shutdown are counted
 * Exit code = failures. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "flat.h"

extern long stub_stream;
static char obj;
static int rp_on, rp_set, msgs_out, msgs_rel, recv_calls, shut_calls;
static volatile int shutting;

Iface SteamAPI_SteamFriends_v018(void) { return &obj; }
Iface SteamAPI_SteamNetworkingMessages_SteamAPI_v002(void) { return &obj; }
int SteamAPI_ISteamFriends_GetFriendCount(Iface s, int f) { (void)s; (void)f; return 3; }
uint64_t SteamAPI_ISteamFriends_GetFriendByIndex(Iface s, int i, int f) { (void)s; (void)f; return 76561198000000001ull + (uint64_t)i; }
int SteamAPI_ISteamFriends_GetFriendPersonaState(Iface s, uint64_t id) { (void)s; return (int)(id & 1); }
bool SteamAPI_ISteamFriends_SetRichPresence(Iface s, const char *k, const char *v) {
    (void)s;
    if (strcmp(k, "mt_measure")) return false;
    rp_on = v[0] != 0; rp_set++;
    return true;
}
int SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel(Iface s, int ch, void **out, int max) {
    (void)s;
    if (shutting) shut_calls++;
    if (ch != 7 || max < 1 || ++recv_calls % 3) return 0;
    out[0] = &obj; msgs_out++;
    return 1;
}
void SteamAPI_SteamNetworkingMessage_t_Release(void *m) { if (m == &obj) msgs_rel++; }

static void sleep_ms(long ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); }

int main(int argc, char **argv) {
    int during = argc > 1 && !strcmp(argv[1], "during"), fail = 0;
    unsigned char msg[24];
    stub_stream = 5;                                     /* five callbacks of id 337 */
    if (SteamAPI_InitFlat(NULL) != 0) { puts("FAIL stub InitFlat should be up (STUB_INIT=0)"); return 1; }
    for (int f = 0; f < 150; f++) {                      /* about 2.5 s at 60 Hz, one pause of 150 ms */
        while (SteamAPI_ManualDispatch_GetNextCallback(1, msg)) {}
        sleep_ms(f == 40 ? 150 : 16);
    }
    if (during) {
        shutting = 1;
        SteamAPI_Shutdown();
        shutting = 0;
        if (!shut_calls) { puts("FAIL during: no A0.4 call overlapped the Shutdown"); fail++; }
    } else {
        SteamAPI_Shutdown();
        if (rp_on || rp_set < 2) { printf("FAIL normal: rich presence key left set=%d on=%d\n", rp_set, rp_on); fail++; }
    }
    sleep_ms(200);                                       /* a round that was under way when Shutdown ended releases its message */
    if (msgs_out != msgs_rel || !msgs_out) { printf("FAIL messages out=%d released=%d\n", msgs_out, msgs_rel); fail++; }
    printf("%s %s: rp_set=%d recv_calls=%d msgs=%d shut_calls=%d\n", fail ? "FAIL" : "ok", during ? "during" : "normal", rp_set, recv_calls,
           msgs_out, shut_calls);
    return fail;
}
