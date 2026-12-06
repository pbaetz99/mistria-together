/*
 * Test for libmpshim.so. Run as:  LD_PRELOAD=./libmpshim.so ./harness real|fake
 * The harness is linked against libsteam_api_stub.so like the game is linked against libsteam_api.so, so the Steam calls
 * below resolve to the shim first and the stub is "the original". Exit code = number of failed checks.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "flat.h"

extern int stub_set, stub_get, stub_store, stub_init;
static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

#define CAP 70000
static unsigned char *buf;
static Iface us;

static double now_us(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }

static bool io(unsigned long long addr, unsigned long long cap, const void *data, size_t n) {
    char *name = malloc(n + 64);
    int h = snprintf(name, 64, "mp|io|%llu|%llu|", addr, cap);
    memcpy(name + h, data, n);
    name[h + n] = 0;
    bool r = SteamAPI_ISteamUserStats_SetAchievement(us, name);
    free(name);
    return r;
}
/* send only (no buffer), or drain only (no payload) */
static bool send_msg(const void *data, size_t n) { return io(0, 0, data, n); }
static bool poll_msg(unsigned long long addr, unsigned long long cap) { return io(addr, cap, "", 0); }

static bool get1(const char *name) { bool a = false; SteamAPI_ISteamUserStats_GetAchievement(us, name, &a); return a; }
static unsigned rd32(int off) { unsigned v; memcpy(&v, buf + off, 4); return v; }   /* little endian host */
static unsigned cnt(void) { return rd32(8); }       /* messages written */
static unsigned used(void) { return rd32(12); }     /* bytes behind the header, NULs included */
static void arm(void) {
    unsigned m[2] = { 0x3142504Du, CAP };
    memcpy(buf, m, 8); memset(buf + 8, 0xAB, 24);
}

int main(int argc, char **argv) {
    int fake = argc > 1 && strcmp(argv[1], "fake") == 0;
    CHECK(dlsym(RTLD_DEFAULT, "mp_shim_version") != NULL);       /* the preload is active */
    buf = malloc(CAP);
    unsigned long long addr = (unsigned long long)(uintptr_t)buf;

    /* init, accessors, forwarding */
    char err[1024] = "x";
    CHECK(SteamAPI_InitFlat(err) == (fake ? 0 : 1));
    CHECK(stub_init == (fake ? 0 : 1));
    us = SteamAPI_SteamUserStats_v013();
    CHECK(us != NULL && SteamAPI_SteamApps_v009() != NULL);
    CHECK(strcmp(SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamApps_v009()), fake ? "english" : "stubland") == 0);
    CHECK(SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(SteamAPI_SteamUtils_v010()) == !fake);
    CHECK(!SteamAPI_ManualDispatch_GetNextCallback(1, NULL));
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "REAL_ACH") && SteamAPI_ISteamUserStats_StoreStats(us));
    CHECK(stub_set == !fake && stub_store == !fake);
    CHECK(get1("REAL_ACH") == !fake && stub_get == !fake);
    CHECK(!SteamAPI_ISteamUserStats_SetAchievement(us, NULL));    /* never crash on NULL */

    /* channel: ping, unarmed buffer, bad input */
    int set0 = stub_set, store0 = stub_store, get0 = stub_get;
    CHECK(get1("mp|ping") && get1("mp|memok") && !get1("mp|ready"));
    memset(buf, 0, 32);
    CHECK(!poll_msg(addr, CAP) && rd32(8) == 0);                  /* no magic: refused, untouched */
    arm();
    CHECK(poll_msg(addr, CAP) && cnt() == 0 && used() == 0 && rd32(24) == 1 && rd32(28) == 0);   /* empty queue, proto 1 */
    arm();
    CHECK(!poll_msg(addr, CAP - 1));                              /* cap differs from the header */
    CHECK(!poll_msg(0x10, CAP) && poll_msg(0, 0) && !poll_msg(addr, 8));   /* addr 0 = send only */
    CHECK(!poll_msg(0x7fffffff0000ull, CAP));                     /* unmapped address: EFAULT, no SIGSEGV */
    {   /* env reply path: mp|env|<x> lands in getenv(MOMI_MP_IN) */
        CHECK(getenv("MOMI_MP_IN") != NULL && getenv("MOMI_MP_IN")[0] == 0);
        CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "mp|env|hello env") && strcmp(getenv("MOMI_MP_IN"), "hello env") == 0);
    }
    {   /* the game's VM prints the address as "<user_data 0x...>" (string(ptr)); both forms must land in the same buffer */
        char name[96];
        snprintf(name, sizeof name, "mp|io|<user_data 0x%llx>|%u|", addr, CAP);
        arm();
        CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, name) && cnt() == 0 && rd32(24) == 1);
        snprintf(name, sizeof name, "mp|io|<user_data %llx>|%u|", addr, CAP);
        CHECK(!SteamAPI_ISteamUserStats_SetAchievement(us, name));   /* no 0x: refused */
    }
    CHECK(!SteamAPI_ISteamUserStats_SetAchievement(us, "mp|nonsense"));
    CHECK(SteamAPI_ISteamUserStats_StoreStats(us));               /* swallowed after an mp call */
    CHECK(stub_store == store0);

    /* edge cases: empty payload, non-UTF-8, exactly MSG_MAX, too long, small buffer, several messages */
    arm();
    CHECK(send_msg("", 0) && poll_msg(addr, CAP) && cnt() == 0);   /* empty payload queues nothing */
    const unsigned char bad[] = { 0xFF, 0xFE, 0x80, 0xC0, 0xAF, 'z' };
    arm();
    CHECK(send_msg(bad, sizeof bad) && poll_msg(addr, CAP) && cnt() == 1 && used() == sizeof bad + 1 && memcmp(buf + 32, bad, sizeof bad) == 0 && buf[32 + sizeof bad] == 0);
    unsigned char *big = malloc(65537);
    memset(big, 'k', 65537);
    arm();
    CHECK(send_msg(big, 65524) && poll_msg(addr, CAP) && cnt() == 1 && used() == 65525 && memcmp(buf + 32, big, 65524) == 0 && buf[32 + 65524] == 0);
    CHECK(send_msg(big, 65525) && poll_msg(addr, CAP) && cnt() == 0);   /* over MSG_MAX: dropped, counted */
    arm();
    CHECK(send_msg("hello", 5) && poll_msg(addr, 32 + 5) == 0 && cnt() == 0xABABABABu);   /* cap field mismatch: refused */
    arm(); { unsigned c = 32 + 5; memcpy(buf + 4, &c, 4); }
    CHECK(send_msg("hello", 5) && poll_msg(addr, 32 + 5) && cnt() == 0 && buf[32] != 'h');   /* no room for the NUL: dropped, nothing written */
    CHECK(!get1("mp|ready"));                                     /* not stuck in the queue */
    arm();
    CHECK(send_msg("ab", 2) && send_msg("!echo cd", 8) && poll_msg(addr, CAP) && cnt() == 2 && used() == 6 && !memcmp(buf + 32, "ab\0cd\0", 6));
    CHECK(rd32(16) >= 2);                                         /* seq counts accepted sends */
    /* a second message that does not fit behind the first stays queued, nothing is written past cap */
    arm(); { unsigned c = 32 + 8; memcpy(buf + 4, &c, 4); }
    CHECK(send_msg("aaaa", 4) && send_msg("bbbb", 4) && poll_msg(addr, 32 + 8) && cnt() == 1 && !memcmp(buf + 32, "aaaa", 5) && get1("mp|ready"));
    arm(); { unsigned c = 32 + 8; memcpy(buf + 4, &c, 4); }
    CHECK(poll_msg(addr, 32 + 8) && cnt() == 1 && !memcmp(buf + 32, "bbbb", 5) && !get1("mp|ready"));
    /* 1-bit return path: 'a' = 0x61 = 01100001, LSB first */
    CHECK(send_msg("a", 1) && get1("mp|ready"));
    CHECK(get1("mp|bit:0") && !get1("mp|bit:1") && get1("mp|bit:5") && get1("mp|bit:6") && !get1("mp|bit:7") && !get1("mp|bit:8"));
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "mp|pop") && !get1("mp|ready"));
    /* a full queue drops the newest */
    int ok = 0;
    for (int i = 0; i < 20; i++) ok += send_msg("q", 1);
    CHECK(ok == 16);
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "mp|reset") && !get1("mp|ready"));
    CHECK(stub_set == set0 && stub_get == get0);                  /* none of the above reached the original */

    /* 1000 round trips, 20 KB payload each, content checked */
    enum { N = 1000, PAY = 20000 };
    char *pay = malloc(PAY);
    double sum = 0, max = 0;
    int bad_rt = 0;
    arm();
    for (int i = 0; i < N; i++) {
        memset(pay, 'a' + i % 26, PAY);
        double t0 = now_us();
        bool a = io(addr, CAP, pay, PAY), b = true;   /* one call sends and fetches the echo */
        double d = now_us() - t0;
        sum += d;
        if (d > max) max = d;
        if (!a || !b || cnt() != 1 || used() != PAY + 1 || memcmp(buf + 32, pay, PAY) != 0 || buf[32 + PAY] != 0) bad_rt++;
        memset(buf + 8, 0xAB, 24);
    }
    CHECK(bad_rt == 0);
    char st[256];
    int (*stats)(char *, unsigned) = (int (*)(char *, unsigned))dlsym(RTLD_DEFAULT, "mp_shim_stats");
    stats(st, sizeof st);
    printf("[%s] %d checks, %d failed | %d round trips of %d B: mean %.1f us, max %.1f us | shim: %s\n",
           fake ? "fake" : "real", checks, fails, N, PAY, sum / N, max, st);
    return fails > 255 ? 255 : fails;
}
