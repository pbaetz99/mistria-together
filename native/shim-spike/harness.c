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

static bool send_msg(const void *data, size_t n) {
    char *name = malloc(n + 7);
    memcpy(name, "MP1:s:", 6);
    memcpy(name + 6, data, n);
    name[n + 6] = 0;
    bool r = SteamAPI_ISteamUserStats_SetAchievement(us, name);
    free(name);
    return r;
}

static bool poll_msg(unsigned long long addr, unsigned long long cap) {
    char name[64];
    snprintf(name, sizeof name, "MP1:poll:%llu:%llu", addr, cap);
    return SteamAPI_ISteamUserStats_SetAchievement(us, name);
}

static bool get1(const char *name) { bool a = false; SteamAPI_ISteamUserStats_GetAchievement(us, name, &a); return a; }
static unsigned meta(int i) { unsigned m[2]; memcpy(m, buf + 8, 8); return m[i]; }
static void arm(void) { memcpy(buf, "MP1BUF01", 8); memset(buf + 8, 0xAB, 8); }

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
    CHECK(get1("MP1:ping") && get1("MP1:memok") && !get1("MP1:ready"));
    memset(buf, 0, 16);
    CHECK(!poll_msg(addr, CAP) && meta(1) == 0);                  /* no magic: refused, untouched */
    arm();
    CHECK(poll_msg(addr, CAP) && meta(1) == 0 && meta(0) == 0);   /* empty queue: status 0 */
    CHECK(!poll_msg(0x10, CAP) && !poll_msg(0, 0) && !poll_msg(addr, 8));
    CHECK(!poll_msg(0x7fffffff0000ull, CAP));                     /* unmapped address: EFAULT, no SIGSEGV */
    CHECK(!SteamAPI_ISteamUserStats_SetAchievement(us, "MP1:nonsense"));
    CHECK(SteamAPI_ISteamUserStats_StoreStats(us));               /* swallowed after an MP1 call */
    CHECK(stub_store == store0);

    /* edge cases: empty, non-UTF-8, exactly MSG_MAX, too long, small buffer */
    arm();
    CHECK(send_msg("", 0) && poll_msg(addr, CAP) && meta(1) == 1 && meta(0) == 0 && buf[16] == 0);
    const unsigned char bad[] = { 0xFF, 0xFE, 0x80, 0xC0, 0xAF, 'z' };
    arm();
    CHECK(send_msg(bad, sizeof bad) && poll_msg(addr, CAP) && meta(1) == 1 && meta(0) == sizeof bad && memcmp(buf + 16, bad, sizeof bad) == 0);
    unsigned char *big = malloc(65537);
    memset(big, 'k', 65537);
    arm();
    CHECK(send_msg(big, 65536) && poll_msg(addr, CAP) && meta(1) == 1 && meta(0) == 65536 && memcmp(buf + 16, big, 65536) == 0);
    CHECK(!send_msg(big, 65537));
    CHECK(send_msg("hello", 5) && poll_msg(addr, 16 + 5) && meta(1) == 2 && meta(0) == 5);   /* no room for the NUL: dropped */
    CHECK(!get1("MP1:ready"));                                    /* not stuck in the queue */
    /* 1-bit return path: 'a' = 0x61 = 01100001, LSB first */
    CHECK(send_msg("a", 1) && get1("MP1:ready"));
    CHECK(get1("MP1:bit:0") && !get1("MP1:bit:1") && get1("MP1:bit:5") && get1("MP1:bit:6") && !get1("MP1:bit:7") && !get1("MP1:bit:8"));
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "MP1:pop") && !get1("MP1:ready"));
    /* a full queue drops the newest */
    int ok = 0;
    for (int i = 0; i < 20; i++) ok += send_msg("q", 1);
    CHECK(ok == 16);
    CHECK(SteamAPI_ISteamUserStats_SetAchievement(us, "MP1:reset") && !get1("MP1:ready"));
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
        bool a = send_msg(pay, PAY), b = poll_msg(addr, CAP);
        double d = now_us() - t0;
        sum += d;
        if (d > max) max = d;
        if (!a || !b || meta(1) != 1 || meta(0) != PAY || memcmp(buf + 16, pay, PAY) != 0) bad_rt++;
        memset(buf + 8, 0xAB, 8);
    }
    CHECK(bad_rt == 0);
    char st[256];
    int (*stats)(char *, unsigned) = (int (*)(char *, unsigned))dlsym(RTLD_DEFAULT, "mp_shim_stats");
    stats(st, sizeof st);
    printf("[%s] %d checks, %d failed | %d round trips of %d B: mean %.1f us, max %.1f us | shim: %s\n",
           fake ? "fake" : "real", checks, fails, N, PAY, sum / N, max, st);
    return fails > 255 ? 255 : fails;
}
