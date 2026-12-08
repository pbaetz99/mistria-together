/* guard.c: the C# tests of HandshakeGuard, WrongCodeTally, PlayerBindings, SnapshotRequestGate and UdpSenderKey (relay tests
 * SecurityHardeningTests.cs, HardeningTests.cs), ported case by case. The guard is big (tables for 4096 senders): heap, not stack. */
#include "../guard.h"
#include "../mp_limits.h"
#include "mp_test.h"
#include <stdlib.h>
#include <string.h>

static uint64_t now_ms;
static char logbuf[4096];
static int loglines;

static void sink(void *ctx, int level, const char *line)
{
    (void)ctx; (void)level;
    loglines++;
    size_t n = strlen(logbuf), l = strlen(line);
    if (n + l + 2 < sizeof logbuf) {   /* memcpy and strlen only: the freestanding Windows runtime has no strcat or strstr */
        memcpy(logbuf + n, line, l);
        logbuf[n + l] = '\n';
        logbuf[n + l + 1] = 0;
    }
}

static const char *find(const char *hay, const char *needle)
{
    size_t nl = strlen(needle);
    for (; *hay; hay++)
        if (memcmp(hay, needle, nl) == 0)
            return hay;
    return NULL;
}

static mp_guard *new_guard(uint32_t cap)
{
    static const mp_log lg = { sink, NULL, MP_LOG_DEBUG };
    mp_guard *g = malloc(sizeof *g);
    mp_guard_init(g, &lg, 0x1234abcdULL, cap);
    now_ms = 1000000;   /* the C# tests start at 0; any start must do */
    logbuf[0] = 0;
    loglines = 0;
    return g;
}

static mp_sender_key key(unsigned n)
{
    mp_sender_key k;
    memset(&k, 0, sizeof k);
    k.b[0] = 4;
    k.b[1] = (uint8_t)(n >> 24); k.b[2] = (uint8_t)(n >> 16); k.b[3] = (uint8_t)(n >> 8); k.b[4] = (uint8_t)n;
    return k;
}

#define WHO key(1)
#define OTHER key(2)

static void miss(mp_guard *g, mp_sender_key k, int times)
{
    for (int i = 0; i < times; i++) {
        now_ms += 1001;
        MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
        mp_guard_failed(g, &k, now_ms);
    }
}

static void guard_cases(void)
{
    mp_sender_key who = WHO, other = OTHER;
    mp_guard *g = new_guard(0);

    /* BurstIsTwoThenOneMorePerSecond */
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_DROP);
    now_ms += 999;
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_DROP);
    now_ms += 2;
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    free(g);

    /* AMissGivesNothingBackToTheRate */
    g = new_guard(0);
    mp_guard_begin(g, &who, now_ms);
    mp_guard_begin(g, &who, now_ms);
    mp_guard_failed(g, &who, now_ms);
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_DROP);
    free(g);

    /* AllSendersTogetherShareTheHostWideCap */
    g = new_guard(0);
    int allowed = 0;
    for (unsigned i = 0; i < 100; i++) {
        mp_sender_key k = key(100 + i);
        allowed += mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW;
    }
    MP_CHECK(allowed == 10);
    now_ms += 200;
    mp_sender_key f1 = key(9001), f2 = key(9002);
    MP_CHECK(mp_guard_begin(g, &f1, now_ms) == MP_GUARD_ALLOW);
    MP_CHECK(mp_guard_begin(g, &f2, now_ms) == MP_GUARD_DROP);
    free(g);

    /* FiveMissesLockASenderAndTheLockoutsGrowToAnHourAndStay */
    g = new_guard(0);
    static const uint64_t locks[] = { 30000, 120000, 600000, 3600000, 3600000 };
    for (size_t r = 0; r < 5; r++) {
        miss(g, who, 5);
        now_ms += 1001;
        MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_REFUSE);
        now_ms += locks[r] - 2000;
        MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_REFUSE);
        now_ms += 1500;
        MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    }
    free(g);

    /* ALockoutIsLoggedOnceWithoutTheAttempts: once, with the length, never an address */
    g = new_guard(0);
    miss(g, who, 4);
    MP_CHECK(find(logbuf, "locked out") == NULL);
    miss(g, who, 1);
    MP_CHECK(loglines == 1 && find(logbuf, "locked out for 30 s") != NULL);
    MP_CHECK(find(logbuf, "0.0.0.1") == NULL && find(logbuf, "udp:") == NULL);
    free(g);

    /* ALockoutIsPerSenderAndSurvivesTheSenderComingBack */
    g = new_guard(0);
    miss(g, who, 5);
    now_ms += 1001;
    MP_CHECK(mp_guard_begin(g, &other, now_ms) == MP_GUARD_ALLOW);
    for (int i = 0; i < 5; i++) {
        now_ms += 1001;
        MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_REFUSE);
    }
    free(g);

    /* AProvenCodeEndsTheSendersRoundsAndTheHostLock */
    g = new_guard(0);
    miss(g, who, 5);
    now_ms += 31000;
    mp_guard_succeeded(g, &who);
    miss(g, who, 5);
    now_ms += 1001;
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_REFUSE);
    now_ms += 31000;   /* the first, 30 s round again (2 min without the reset) */
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    free(g);

    /* MissesExpireAfterTheWindow */
    g = new_guard(0);
    miss(g, who, 4);
    now_ms += 600000 + 1;
    miss(g, who, 1);
    now_ms += 1001;
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_ALLOW);
    free(g);
}

static void host_lock_cases(void)
{
    mp_guard *g = new_guard(0);
    mp_sender_key fresh = key(7000), another = key(7001), friend_ = key(7002);
    for (int round = 0; round < 3; round++) {
        unsigned from = 100u * (unsigned)round;
        for (unsigned i = 0; i < 20; i++) {
            now_ms += 201;
            mp_sender_key k = key(from + i % 5);
            MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
            mp_guard_failed(g, &k, now_ms);
        }
        if (round == 0) {
            MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_DROP);   /* silent for everyone */
            now_ms += 31000;
            MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_ALLOW);
        } else if (round == 1) {   /* the second time the lock is 2 min */
            now_ms += 31000;
            MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_DROP);
            now_ms += 100000;
            MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_ALLOW);
        } else {
            mp_guard_succeeded(g, &friend_);   /* a proven code ends the host lock at once */
            MP_CHECK(mp_guard_begin(g, &another, now_ms) == MP_GUARD_ALLOW);
        }
    }
    free(g);

    /* ASlowSpreadGuesserStayingUnderTheFastLimitStillLocksTheHost */
    g = new_guard(0);
    for (unsigned i = 0; i < 60; i++) {
        now_ms += 6000;
        mp_sender_key k = key(20000 + i);
        MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
        mp_guard_failed(g, &k, now_ms);
    }
    now_ms += 1001;
    MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_DROP);
    now_ms += 31000;
    MP_CHECK(mp_guard_begin(g, &fresh, now_ms) == MP_GUARD_ALLOW);
    free(g);
}

static void table_cases(void)
{
    mp_sender_key one_too_many = key(8000), fr = key(8001), nw = key(8002);
    /* TheSenderTableIsBoundedAndKeepsSendersWithMissesForAnHour */
    mp_guard *g = new_guard(8);
    for (unsigned i = 0; i < 8; i++) {
        now_ms += 6000;
        mp_sender_key k = key(i);
        MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
        mp_guard_failed(g, &k, now_ms);
    }
    now_ms += 6000;
    MP_CHECK(mp_guard_begin(g, &one_too_many, now_ms) == MP_GUARD_DROP);
    MP_CHECK(mp_guard_senders(g) == 8);
    now_ms += 3600000 + 1;
    MP_CHECK(mp_guard_begin(g, &one_too_many, now_ms) == MP_GUARD_ALLOW);
    free(g);

    /* AFloodOfForgedAddressesCannotFillTheTableForAnHour */
    g = new_guard(8);
    for (unsigned i = 0; i < 8; i++) {
        now_ms += 200;
        mp_sender_key k = key(100 + i);
        MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
    }
    now_ms += 200;
    MP_CHECK(mp_guard_begin(g, &fr, now_ms) == MP_GUARD_DROP);
    now_ms += 5000 + 1;
    MP_CHECK(mp_guard_begin(g, &fr, now_ms) == MP_GUARD_ALLOW);
    free(g);

    /* ALockedSenderIsNotForgottenToMakeRoom */
    g = new_guard(8);
    mp_sender_key who = WHO;
    miss(g, who, 5);
    for (unsigned i = 1; i < 8; i++) {
        now_ms += 200;
        mp_sender_key k = key(200 + i);
        mp_guard_begin(g, &k, now_ms);
    }
    now_ms += 5000;
    MP_CHECK(mp_guard_begin(g, &nw, now_ms) == MP_GUARD_ALLOW);
    MP_CHECK(mp_guard_begin(g, &who, now_ms) == MP_GUARD_REFUSE);
    free(g);

    /* the full table at its real size, with hash collisions tried on purpose: the loop ends, nothing is lost */
    g = new_guard(0);
    for (unsigned i = 0; i < 6000; i++) {
        now_ms += 6;
        mp_sender_key k = key(100000 + i);
        int v = mp_guard_begin(g, &k, now_ms);
        MP_CHECK(v == MP_GUARD_ALLOW || v == MP_GUARD_DROP);
        MP_CHECK(mp_guard_senders(g) <= MP_GUARD_MAX_SENDERS);
    }
    free(g);
}

/* churn: insert, forget half through Succeeded (backward-shift deletion), then every kept sender is still found and no removed one is */
static void churn_case(void)
{
    mp_guard *g = new_guard(0);
    for (unsigned i = 0; i < 3000; i++) {
        now_ms += 200;
        mp_sender_key k = key(500000 + i);
        MP_CHECK(mp_guard_begin(g, &k, now_ms) == MP_GUARD_ALLOW);
    }
    MP_CHECK(mp_guard_senders(g) == 3000);
    for (unsigned i = 0; i < 3000; i += 2) {
        mp_sender_key k = key(500000 + i);
        mp_guard_succeeded(g, &k);
    }
    MP_CHECK(mp_guard_senders(g) == 1500);
    unsigned wrong = 0;
    for (unsigned i = 0; i < 3000; i++) {
        now_ms += 200;
        mp_sender_key k = key(500000 + i);
        uint32_t before = mp_guard_senders(g);
        mp_guard_begin(g, &k, now_ms);
        uint32_t grew = mp_guard_senders(g) - before;
        wrong += (i % 2 == 0) ? grew != 1 : grew != 0;
    }
    MP_CHECK(wrong == 0);
    free(g);
}

static void key_case(const char *ip, uint16_t fam, uint8_t kind, const uint8_t *want8)
{
    plat_addr a;
    mp_sender_key k;
    MP_CHECK(plat_addr_parse(ip, 1234, &a) == 0 && a.family == fam);
    mp_sender_key_of(&k, &a);
    MP_CHECK(k.b[0] == kind && memcmp(k.b + 1, want8, 8) == 0);
}

static void sender_key_cases(void)
{
    /* UdpSenderKeyTests: an IPv4 address, or the IPv6 /64 (the IPv4-mapped form is the IPv4 address) */
    static const uint8_t v4[8] = { 203, 0, 113, 7, 0, 0, 0, 0 };
    static const uint8_t v6[8] = { 0x20, 0x01, 0x0d, 0xb8, 0, 1, 0, 2 };
    key_case("203.0.113.7", 4, 4, v4);
    key_case("::ffff:203.0.113.7", 6, 4, v4);
    key_case("2001:db8:1:2:aaaa:bbbb:cccc:dddd", 6, 6, v6);
    key_case("2001:db8:1:2:1:2:3:4", 6, 6, v6);
    plat_addr a, b;
    mp_sender_key ka, kb;
    plat_addr_parse("2001:db8:1:2::1", 1, &a);
    plat_addr_parse("2001:db8:1:3::1", 1, &b);
    mp_sender_key_of(&ka, &a);
    mp_sender_key_of(&kb, &b);
    MP_CHECK(memcmp(&ka, &kb, sizeof ka) != 0);
    plat_addr_parse("203.0.113.7", 1, &a);
    plat_addr_parse("203.0.113.7", 9999, &b);
    mp_sender_key_of(&ka, &a);
    mp_sender_key_of(&kb, &b);
    MP_CHECK(memcmp(&ka, &kb, sizeof ka) == 0);   /* the port is not part of who asks */
}

static void tally_case(void)
{
    mp_tally t;
    mp_tally_init(&t);
    MP_CHECK(!mp_tally_record(&t, 7));
    MP_CHECK(!mp_tally_record(&t, 7));
    MP_CHECK(!mp_tally_blocked(&t, 7));
    MP_CHECK(mp_tally_record(&t, 7));
    MP_CHECK(mp_tally_blocked(&t, 7));
    MP_CHECK(!mp_tally_blocked(&t, 8));
    mp_tally_clear(&t, 7);
    MP_CHECK(!mp_tally_blocked(&t, 7));
    for (uint64_t h = 1; h <= 100; h++)   /* more hosts than slots: bounded, newest kept */
        mp_tally_record(&t, h);
    MP_CHECK(!mp_tally_blocked(&t, 100) && !mp_tally_record(&t, 100));
}

#define BIND(b, o, s) mp_bindings_bind(b, o, s, strlen(s))

static void bindings_cases(void)
{
    mp_bindings b;
    char out[MP_PB_ID_MAX];
    const uint32_t host = 1, other = 2, peer = 3, first = 4, second = 5;

    /* FirstStateBindsPlayerIdAndLaterIdHeldByAnotherOwnerIsRejected */
    mp_bindings_init(&b);
    mp_bindings_bind_local(&b, host, "host-id", 7);
    BIND(&b, other, "other-id");
    MP_CHECK(BIND(&b, peer, "a1b2c3d4e5f60718") == MP_BIND_OK);
    MP_CHECK(BIND(&b, peer, "a1b2c3d4e5f60718") == MP_BIND_OK);
    MP_CHECK(BIND(&b, peer, "host-id") == MP_BIND_MISMATCH);
    MP_CHECK(BIND(&b, peer, "other-id") == MP_BIND_MISMATCH);
    MP_CHECK(BIND(&b, peer, "a1b2c3d4e5f60718") == MP_BIND_OK);

    /* LaterFreePlayerIdRebindsTheConnectionAndFreesTheOldId */
    mp_bindings_init(&b);
    BIND(&b, peer, "stale-id");
    MP_CHECK(BIND(&b, peer, "real-id") == MP_BIND_REBOUND);
    MP_CHECK(BIND(&b, peer, "real-id") == MP_BIND_OK);
    MP_CHECK(BIND(&b, 99, "stale-id") == MP_BIND_OK);
    MP_CHECK(mp_bindings_release(&b, peer, out, sizeof out) == 7 && memcmp(out, "real-id", 7) == 0);

    /* RebindAfterLosingIdToLocalPlayerIsAPlainBind */
    mp_bindings_init(&b);
    BIND(&b, peer, "shared-id");
    mp_bindings_bind_local(&b, host, "shared-id", 9);
    MP_CHECK(BIND(&b, peer, "own-id") == MP_BIND_OK);
    MP_CHECK(BIND(&b, 98, "shared-id") == MP_BIND_DUPLICATE);

    /* SecondPeerWithBoundPlayerIdIsRejectedUntilFirstReleases */
    mp_bindings_init(&b);
    BIND(&b, first, "same-id");
    MP_CHECK(BIND(&b, second, "same-id") == MP_BIND_DUPLICATE);
    MP_CHECK(mp_bindings_release(&b, first, out, sizeof out) == 7);
    MP_CHECK(BIND(&b, second, "same-id") == MP_BIND_OK);

    /* EmptyPlayerIdIsInvalid */
    mp_bindings_init(&b);
    MP_CHECK(BIND(&b, 1, "") == MP_BIND_INVALID);
    MP_CHECK(BIND(&b, 1, " ") == MP_BIND_INVALID);
    MP_CHECK(mp_bindings_bind(&b, 1, NULL, 0) == MP_BIND_INVALID);

    /* PlayerIdIsOpaqueUpToSixtyFourChars (UTF-16 units: a 4-byte sequence is two) */
    char x[300];
    memset(x, 'x', sizeof x);
    mp_bindings_init(&b);
    MP_CHECK(BIND(&b, 1, "Name|Farm") == MP_BIND_OK);
    MP_CHECK(mp_bindings_bind(&b, 2, x, 64) == MP_BIND_OK);
    MP_CHECK(mp_bindings_bind(&b, 3, x, 65) == MP_BIND_INVALID);
    MP_CHECK(mp_bindings_bind(&b, 3, x, 250) == MP_BIND_INVALID);
    char emoji[200];
    for (int i = 0; i < 32; i++)
        memcpy(emoji + 4 * i, "\xf0\x9f\x98\x80", 4);
    MP_CHECK(mp_bindings_bind(&b, 4, emoji, 128) == MP_BIND_OK);      /* 32 x 2 = 64 units */
    MP_CHECK(mp_bindings_bind(&b, 5, emoji, 132) == MP_BIND_INVALID); /* 66 units */

    /* LocalPlayerIdWinsOverRemoteClaim */
    mp_bindings_init(&b);
    BIND(&b, peer, "host-id");
    mp_bindings_bind_local(&b, host, "host-id", 7);
    MP_CHECK(BIND(&b, peer, "host-id") == MP_BIND_DUPLICATE);
    MP_CHECK(mp_bindings_release(&b, peer, out, sizeof out) == -1);
    MP_CHECK(BIND(&b, 97, "host-id") == MP_BIND_DUPLICATE);

    /* bounded: a full table says so instead of growing */
    mp_bindings_init(&b);
    char id[8];
    int full = 0;
    for (uint32_t i = 0; i < 20; i++) {
        id[0] = 'a'; id[1] = (char)('a' + i);
        full += mp_bindings_bind(&b, 100 + i, id, 2) == MP_BIND_FULL;
    }
    MP_CHECK(full == 12);
}

static void gate_cases(void)
{
    mp_snap_gate g;
    /* SnapshotGateAllowsOneRequestPerIntervalAndNeverTwoAtOnce */
    mp_snap_gate_init(&g, MP_SNAPSHOT_REQUEST_MIN_MS);
    MP_CHECK(mp_snap_gate_begin(&g, 0));
    MP_CHECK(!mp_snap_gate_begin(&g, 60000));
    mp_snap_gate_end(&g, 60000);
    MP_CHECK(!mp_snap_gate_begin(&g, 64000));
    MP_CHECK(mp_snap_gate_begin(&g, 65000));
    /* RejectedSnapshotRequestDoesNotPoisonLaterOnes */
    mp_snap_gate_init(&g, MP_SNAPSHOT_REQUEST_MIN_MS);
    MP_CHECK(mp_snap_gate_begin(&g, 0));
    mp_snap_gate_end(&g, 0);
    MP_CHECK(!mp_snap_gate_begin(&g, 1000));
    MP_CHECK(!mp_snap_gate_begin(&g, 4900));
    MP_CHECK(mp_snap_gate_begin(&g, 5000));
}

int main(void)
{
    guard_cases();
    host_lock_cases();
    table_cases();
    churn_case();
    sender_key_cases();
    tally_case();
    bindings_cases();
    gate_cases();
    return mp_test_done("test_guard");
}
