/*
 * Test for libmpshim.so without the game. Built twice from this file: as ./FieldsOfMistria (the shim treats it as the game) and as
 * ./harness (a foreign process of the Steam launch chain). Both link libsteam_api_stub.so like the game links libsteam_api.so,
 * so the Steam calls below resolve to the shim first and the stub is "the original". Run by `make test`:
 *   XDG_DATA_HOME=<empty dir> LD_PRELOAD=./libmpshim.so[:./libmpshim_labfake.so] ./FieldsOfMistria real|fake|marker
 *   XDG_DATA_HOME=<empty dir> LD_PRELOAD=./libmpshim.so ./harness foreign
 * real = Steam not running (the stub's InitFlat fails), fake = lab fake preloaded, marker = crash marker present.
 * Exit code = number of failed checks.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "flat.h"
#include "../common/channel.h"

extern int stub_set, stub_get, stub_store, stub_init;
static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static Iface us;
static char dir[1024];

static double now_us(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static bool set(const char *name) { return SteamAPI_ISteamUserStats_SetAchievement(us, name); }
static bool io(const void *data, size_t n) {
    char *name = malloc(n + 8);
    memcpy(name, "mp|io|", 6); memcpy(name + 6, data, n); name[6 + n] = 0;
    bool r = set(name);
    free(name);
    return r;
}
static bool io_s(const char *s) { return io(s, strlen(s)); }
static int there(const char *f) { char p[1100]; snprintf(p, sizeof p, "%s/%s", dir, f); return access(p, F_OK) == 0; }
static char *slurp(const char *f) {
    static char b[4096]; char p[1100]; snprintf(p, sizeof p, "%s/%s", dir, f);
    FILE *fp = fopen(p, "r"); if (!fp) return NULL;
    size_t n = fread(b, 1, sizeof b - 1, fp); b[n] = 0; fclose(fp); return b;
}

/* slot: SEP proto|seq|drop|count (SEP msg)* */
static unsigned seq_, drop_, count_;
static const char *msg_[16]; static size_t len_[16];
static int slot(void) {
    const char *s = getenv("MOMI_MP_IN");
    unsigned proto, n = 0;
    if (!s || s[0] != MP_CHAN_SEP || sscanf(s + 1, "%u|%u|%u|%u", &proto, &seq_, &drop_, &count_) != 4 || proto != MP_CHAN_PROTO) return 0;
    for (const char *p = strchr(s + 1, MP_CHAN_SEP); p && n < 16; n++) {
        const char *e = strchr(p + 1, MP_CHAN_SEP);
        msg_[n] = p + 1; len_[n] = e ? (size_t)(e - p - 1) : strlen(p + 1); p = e;
    }
    return n == count_;
}

static void inactive_checks(const char *state_word) {
    char want[96];
    CHECK(SteamAPI_InitFlat(NULL) == 1);
    snprintf(want, sizeof want, "%s pid=%d init=1\n", state_word, (int)getpid());
    CHECK(state_word[0] ? slurp("shim_state") && strcmp(slurp("shim_state"), want) == 0 : !there("shim_state"));
    us = SteamAPI_SteamUserStats_v013();
    CHECK(io_s("!echo x") && stub_set == 1);            /* forwarded: the stub says true */
    CHECK(getenv("MOMI_MP_IN") == NULL);
}

int main(int argc, char **argv) {
    const char *mode = argc > 1 ? argv[1] : "real";
    int fake = !strcmp(mode, "fake");
    snprintf(dir, sizeof dir, "%s/FieldsOfMistria/momi_mp", getenv("XDG_DATA_HOME"));
    CHECK(dlsym(RTLD_DEFAULT, "mp_shim_version") != NULL);      /* the preload is active */
    CHECK(getenv("MOMI_MP_IN") == NULL);                        /* constructor does nothing */

    if (!strcmp(mode, "foreign")) {                             /* not the game: pure pass-through, no files, no env */
        inactive_checks("");
        struct stat st; CHECK(stat(dir, &st) != 0);
        goto out;
    }
    if (!strcmp(mode, "marker")) {                              /* crash marker from an earlier start: inactive */
        CHECK(there("shim.starting"));
        inactive_checks("inactive");
        CHECK(there("shim.starting"));
        goto out;
    }

    /* InitFlat: real result passes through, shim_state tells the mod whether Steam came up */
    CHECK(!there("shim_state"));
    char err[1024] = "x", want[96];
    CHECK(SteamAPI_InitFlat(err) == (fake ? 0 : 1));
    CHECK(stub_init == !fake);
    snprintf(want, sizeof want, "loaded pid=%d init=%d\n", (int)getpid(), fake ? 0 : 1);
    CHECK(slurp("shim_state") && strcmp(slurp("shim_state"), want) == 0);

    /* forwarding of everything that is not ours */
    us = SteamAPI_SteamUserStats_v013();
    CHECK(us != NULL && SteamAPI_SteamApps_v009() != NULL);
    CHECK(strcmp(SteamAPI_ISteamApps_GetCurrentGameLanguage(SteamAPI_SteamApps_v009()), fake ? "english" : "stubland") == 0);
    CHECK(SteamAPI_ISteamUtils_IsSteamRunningOnSteamDeck(SteamAPI_SteamUtils_v010()) == !fake);
    CHECK(set("REAL_ACH") && SteamAPI_ISteamUserStats_StoreStats(us));
    CHECK(stub_set == !fake && stub_store == !fake);
    bool a = false;
    CHECK(SteamAPI_ISteamUserStats_GetAchievement(us, "mp|ping", &a) && !a && stub_get == !fake);   /* GetAchievement is not hooked */
    CHECK(!set(NULL));
    int set0 = stub_set, store0 = stub_store;

    /* lazy init on the first mp| call: slot appears, crash marker lies until the first echo */
    CHECK(getenv("MOMI_MP_IN") == NULL && !there("shim.starting"));
    CHECK(!io_s("") && slot() && seq_ == 0 && drop_ == 0 && count_ == 0);   /* false: no StoreStats from the game */
    CHECK(there("shim.starting"));
    CHECK(!io_s("!echo hello") && slot() && seq_ == 1 && count_ == 1 && len_[0] == 5 && !memcmp(msg_[0], "hello", 5));
    CHECK(!there("shim.starting"));
    CHECK(strstr(slurp("shim.log"), "active mp-shim 2") && strstr(slurp("shim.log"), "first echo"));

    /* several messages per frame, empty payload, bad command */
    CHECK(!io_s("!echo a\x1e" "bb\x1e" "ccc") && slot() && count_ == 3 && len_[1] == 2 && !memcmp(msg_[2], "ccc", 3) && seq_ == 2);
    CHECK(!io_s("") && slot() && count_ == 0 && seq_ == 2);
    const char *before = strdup(getenv("MOMI_MP_IN"));
    CHECK(!set("mp|zz") && !set("mp|") && strcmp(getenv("MOMI_MP_IN"), before) == 0);

    /* non-UTF-8 bytes come back byte for byte */
    const unsigned char bad[] = { '!', 'e', 'c', 'h', 'o', ' ', 0xFF, 0xFE, 0x80, 0xC0, 0xAF, 'z' };
    CHECK(!io(bad, sizeof bad) && slot() && count_ == 1 && len_[0] == 6 && !memcmp(msg_[0], bad + 6, 6));

    /* size limit: exactly MSG_MAX passes, one byte more is dropped and counted */
    char *big = malloc(MP_CHAN_MSG_MAX + 2);
    memcpy(big, "!echo ", 6); memset(big + 6, 'k', MP_CHAN_MSG_MAX - 5);
    unsigned d0 = (slot(), drop_);
    CHECK(!io(big, MP_CHAN_MSG_MAX) && slot() && count_ == 1 && len_[0] == MP_CHAN_MSG_MAX - 6 && drop_ == d0);
    CHECK(!io(big, MP_CHAN_MSG_MAX + 1) && slot() && count_ == 0 && drop_ == d0 + 1);

    /* game -> bridge without a bridge: ring of 8 keeps the newest, overflow counted in drop */
    unsigned s0 = (slot(), seq_);
    for (int i = 0; i < 10; i++) io_s("{\"t\":1}");
    CHECK(slot() && seq_ == s0 + 10 && drop_ == d0 + 3);
    CHECK(stub_set == set0 && stub_store == store0);            /* none of the mp| calls reached the original */

    /* 1000 round trips, 20 KB payload each, content checked; send = SetAchievement, read = getenv */
    enum { N = 1000, PAY = 20000 };
    char *pay = malloc(PAY + 7);
    double ss = 0, smax = 0, rs = 0, rmax = 0;
    int bad_rt = 0;
    memcpy(pay, "!echo ", 6);
    for (int i = 0; i < N; i++) {
        memset(pay + 6, 'a' + i % 26, PAY);
        double t0 = now_us();
        io(pay, PAY + 6);
        double t1 = now_us();
        int ok = slot();
        double t2 = now_us();
        ss += t1 - t0; if (t1 - t0 > smax) smax = t1 - t0;
        rs += t2 - t1; if (t2 - t1 > rmax) rmax = t2 - t1;
        if (!ok || count_ != 1 || len_[0] != PAY || memcmp(msg_[0], pay + 6, PAY) != 0) bad_rt++;
    }
    CHECK(bad_rt == 0);
    printf("[%s] %d round trips of %d B: send mean %.1f us max %.1f us, read+parse mean %.1f us max %.1f us\n",
           mode, N, PAY, ss / N, smax, rs / N, rmax);
out:
    printf("[%s] %d checks, %d failed\n", mode, checks, fails);
    return fails > 255 ? 255 : fails;
}
