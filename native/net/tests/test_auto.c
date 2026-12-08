/* auto.c: the AutoRelay rule. The cases are the relay's (SteamPartsTests.cs AutoRelay*, SteamInviteTests.cs AutoRelay*,
 * HardeningTests.cs AutoRelayPassesJoinCodeFromControlFile); a "session" here is only the flag alive. */
#include "../auto.h"
#include "../mp_err.h"
#include "mp_test.h"
#include <string.h>

static mp_auto A;
static mp_auto_act act;

static int step(const char *json, int alive)
{
    mp_control c;
    MP_CHECK(mp_control_parse((const uint8_t *)json, strlen(json), &c) == MP_OK);
    return mp_auto_step(&A, &c, alive, &act);
}

static int started(int mode, const char *where, int32_t port, const char *code)
{
    return act.what == MP_AUTO_START && act.want.mode == mode && strcmp(act.want.where, where) == 0 && act.want.port == port &&
           strcmp(act.want.code, code) == 0;
}

int main(void)
{
    /* AutoRelayKeepsTheHostWhenOnlyTheSeqChanges: role restore on load, same mode, port and code, an unrelated address */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":1,\"join_code\":\"c\"}", 0) == MP_AUTO_START && started(MP_AUTO_HOST, "", 7777, "c"));
    MP_CHECK(strcmp(act.state, "listening") == 0 && strcmp(act.role, "host") == 0 && act.steam == 0);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":2,\"join_code\":\"c\",\"ip\":\"192.0.2.9\"}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":2,\"join_code\":\"x\"}", 1) == MP_AUTO_KEEP);   /* the same seq is not looked at again */

    /* AutoRelayOnlyMovesTheSteamDoorWhenTheSteamBoxChanges */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":1}", 0) == MP_AUTO_START);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":2,\"steam\":true}", 1) == MP_AUTO_STEAM_DOOR && act.steam == 1);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":3,\"steam\":true}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":4,\"steam\":false}", 1) == MP_AUTO_STEAM_DOOR && act.steam == 0);

    /* AutoRelayStartsTheHostWithSteamWhenTheBoxIsTicked */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":1,\"steam\":1}", 0) == MP_AUTO_START && act.steam == 1 && act.want.mode == MP_AUTO_HOST);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":2,\"steam\":1}", 1) == MP_AUTO_KEEP);   /* the door is already open */

    /* AutoRelayRestartsWhenModePortOrCodeChanges */
    static const struct { const char *a, *b; int mode2; } restart[] = {
        { "{\"mode\":\"host\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":1}",
          "{\"mode\":\"host\",\"port\":7778,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":2}", MP_AUTO_HOST },
        { "{\"mode\":\"host\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":1}",
          "{\"mode\":\"host\",\"port\":7777,\"join_code\":\"b\",\"ip\":\"192.0.2.2\",\"seq\":2}", MP_AUTO_HOST },
        { "{\"mode\":\"host\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":1}",
          "{\"mode\":\"join\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":2}", MP_AUTO_JOIN },
        { "{\"mode\":\"join\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":1}",
          "{\"mode\":\"off\",\"port\":7777,\"join_code\":\"a\",\"ip\":\"192.0.2.2\",\"seq\":2}", MP_AUTO_OFF },
    };
    for (unsigned i = 0; i < sizeof restart / sizeof restart[0]; i++) {
        mp_auto_init(&A, 7777);
        MP_CHECK(step(restart[i].a, 0) == MP_AUTO_START);
        MP_CHECK(step(restart[i].b, 1) == MP_AUTO_START && act.want.mode == restart[i].mode2);
    }
    MP_CHECK(strcmp(act.state, "idle") == 0 && strcmp(act.role, "off") == 0 && act.want.waits == 0);   /* the last one went off */

    /* AutoRelayRestartsAJoinerWhenTheAddressChangesButNotTheHost */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"join\",\"ip\":\"192.0.2.2\",\"seq\":1}", 0) == MP_AUTO_START && started(MP_AUTO_JOIN, "192.0.2.2", 7777, ""));
    MP_CHECK(strcmp(act.state, "connecting") == 0 && strcmp(act.role, "join") == 0);
    MP_CHECK(step("{\"mode\":\"join\",\"ip\":\"192.0.2.3\",\"seq\":2}", 1) == MP_AUTO_START && started(MP_AUTO_JOIN, "192.0.2.3", 7777, ""));

    /* AutoRelayStartsASessionThatEndedByItselfAgain: e.g. the port was busy */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":1}", 0) == MP_AUTO_START);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":2}", 0) == MP_AUTO_START && act.want.mode == MP_AUTO_HOST);

    /* AutoRelayPassesJoinCodeFromControlFile: a pasted address with stray spaces, the default port */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"join\",\"ip\":\" 192.0.2.2 \",\"seq\":1,\"join_code\":\"s3cret\"}", 0) == MP_AUTO_START);
    MP_CHECK(started(MP_AUTO_JOIN, "192.0.2.2", 7777, "s3cret") && act.want.invite == 0);
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"join\",\"ip\":\"192.0.2.2\",\"port\":7790.0,\"seq\":0}", 0) == MP_AUTO_START && act.want.port == 7790);

    /* AutoRelayWaitsForInvitationsOnlyWithRoleOffAndTheSteamBoxAndKeepsWaitingOnAReWrite */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"off\",\"seq\":1}", 0) == MP_AUTO_START && act.want.mode == MP_AUTO_OFF && act.want.waits == 0);
    MP_CHECK(step("{\"mode\":\"off\",\"seq\":2,\"steam\":true}", 0) == MP_AUTO_START && act.want.waits == 1);
    MP_CHECK(step("{\"mode\":\"off\",\"seq\":3,\"steam\":true}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"off\",\"seq\":4,\"steam\":false}", 1) == MP_AUTO_START && act.want.waits == 0);   /* the box off: Steam is let go of */

    /* AutoRelayEndsTheWaitBeforeAnInvitedJoinStartsAndPassesTheInvitationNumber */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"off\",\"seq\":1,\"steam\":true}", 0) == MP_AUTO_START && act.want.waits == 1);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":2,\"steam\":true,\"invite\":4242}", 1) == MP_AUTO_START);
    MP_CHECK(started(MP_AUTO_JOIN, MP_AUTO_STEAM_ADDR, 7777, "") && act.want.invite == 4242 && act.want.waits == 0);

    /* AutoRelayJoinsTheOldWayWithoutAnInvitationNumber: over Steam by the box, by an empty address or by the word */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":1,\"steam\":true}", 0) == MP_AUTO_START && started(MP_AUTO_JOIN, MP_AUTO_STEAM_ADDR, 7777, ""));
    MP_CHECK(act.want.invite == 0);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":2,\"steam\":true}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":3,\"ip\":\"  \"}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":4,\"ip\":\" Steam \"}", 1) == MP_AUTO_KEEP);
    MP_CHECK(step("{\"mode\":\"join\",\"seq\":5,\"ip\":\"192.0.2.2\"}", 1) == MP_AUTO_START && started(MP_AUTO_JOIN, "192.0.2.2", 7777, ""));

    /* a host ignores the invitation number and the address; an unknown mode is off without the wait */
    mp_auto_init(&A, 7777);
    MP_CHECK(step("{\"mode\":\"host\",\"seq\":1,\"invite\":9,\"ip\":\"192.0.2.2\"}", 0) == MP_AUTO_START && act.want.invite == 0 && act.want.where[0] == 0);
    MP_CHECK(step("{\"mode\":\"lurk\",\"seq\":2,\"steam\":true}", 1) == MP_AUTO_START && act.want.mode == MP_AUTO_OFF && act.want.waits == 0);

    MP_CHECK(mp_auto_step(NULL, NULL, 0, &act) == MP_E_ARG && mp_auto_step(&A, NULL, 0, &act) == MP_E_ARG);
    return mp_test_done("test_auto");
}
