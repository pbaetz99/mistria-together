/* Windows build only (make test-win, under Wine): art_run_win.c, the helper's pictures run (B7), against a game folder, fakemomi.exe in
 * place of MOMI and the smallest set that needs nothing of the game's archive (a child picture). What it must do: build the partner's
 * set in and run MOMI once; refuse a bad set without touching anything or running MOMI; run MOMI again without the mod when it fails
 * with it; repair a cut run; leave her own pictures to the setup; wait for an update; not start a MOMI that is not the pinned file. */
#include "../../art_run.h"
#include "../../crypto.h"
#include "../../mp_err.h"
#include "../../tests/mp_test.h"
#include "../../tests/t_os.h"
#include "../../tests/zip_fixture.h"
#include "../winapi.h"
#include "inst_fix.h"

static char BIN[300], SELF[330], TMP[200], ROOT[330], GAME[360], DATA[360], MOMI_DIR[360], MOMI[400], SPRITES[360];
static uint8_t MOMI_SHA[32], BUF[8u << 20], PNG[1u << 20];
static uint32_t PX[80 * 80];
static char LOGS[8192];
static size_t LOGN;
static char PP[6][800];
static unsigned PPI;

static void sink(void *ctx, int level, const char *line)
{
    (void)ctx;
    (void)level;
    if (LOGN + strlen(line) + 2 < sizeof LOGS) {
        memcpy(LOGS + LOGN, line, strlen(line));
        LOGN += strlen(line);
        LOGS[LOGN++] = '\n';
        LOGS[LOGN] = 0;
    }
}
static const mp_log LOG = { sink, NULL, MP_LOG_INFO };
static const char *at(const char *dir, const char *rel)
{
    char *p = PP[PPI++ % 6];
    snprintf(p, sizeof PP[0], "%s/%s", dir, rel);
    return p;
}
static void put(const char *path, const void *data, size_t n) { MP_CHECK(plat_file_write_atomic(path, data, n, 0) == MP_OK); }
static void puts_(const char *path, const char *t) { put(path, t, strlen(t)); }
static int there(const char *p) { return t_exists(p); }
static int is_dir(const char *p) { return plat_fs_is_dir(p); }
static int has(const char *text, const char *needle) { return t_strstr(text, needle) != NULL; }
static char *slurp(const char *path)
{
    static char b[1u << 16];
    long n = plat_file_read(path, b, sizeof b - 1);
    b[n > 0 ? n : 0] = 0;
    return b;
}
static unsigned momi_runs(void)
{
    char r[8];
    long n = plat_file_read(at(MOMI_DIR, "ran"), r, sizeof r - 1);
    return n > 0 ? (unsigned)(r[0] - '0') : 0;
}
static void momi_mode_ms(const char *mode, unsigned ms)
{
    char cfg[500];
    int n = snprintf(cfg, sizeof cfg, "%s\n%s\n%u\n", mode, GAME, ms);
    put(at(MOMI_DIR, "fakemomi.cfg"), cfg, (size_t)n);
    (void)plat_file_remove(at(MOMI_DIR, "ran"));
}
static void momi_mode(const char *mode) { momi_mode_ms(mode, 0u); }

/* assets.zip is what the fixture wrote: O whole (the game as it was), H half (a MOMI that was cut), N whole (what the fake MOMI builds) */
static int assets_is(char tag, int whole)
{
    static uint8_t want[FXA_SIZE], got[FXA_SIZE];
    size_t n = whole ? FXA_SIZE : FXA_HALF;
    fxa_fill(want, n, tag, whole);
    long k = plat_file_read(at(GAME, "assets.zip"), got, sizeof got);
    return k == (long)n && memcmp(want, got, n) == 0;
}
static int backup_there(void) { return there(at(GAME, "assets.zip.artbak")) || there(at(GAME, "assets.zip.artbak.new")); }

/* a stored zip with the given entries: names[i] with the picture of w x h (80 x 80 is a child), or raw text when w is 0 */
static size_t zip_of(uint8_t *out, size_t cap, const char *const *names, const unsigned *w, unsigned n)
{
    size_t k = 0, cd[8], lho[8];
    uint32_t crc[8];
    size_t len[8];
    for (unsigned i = 0; i < n; i++) {
        size_t nl = strlen(names[i]);
        const uint8_t *data = (const uint8_t *)"x";
        len[i] = 1;
        if (w[i]) {
            for (size_t q = 0; q < (size_t)w[i] * w[i]; q++)
                PX[q] = 0xff0000ffu;
            len[i] = mp_art_png_encode(w[i], w[i], PX, PNG, sizeof PNG);
            data = PNG;
        }
        lho[i] = k;
        if (k + 30 + nl + len[i] > cap)
            return 0;
        memcpy(out + k, "PK\3\4\24\0\0\0\0\0\0\0\0\0", 14);
        crc[i] = zfx_crc(data, len[i]);
        zfx_le(out + k + 14, crc[i], 4);
        zfx_le(out + k + 18, len[i], 4);
        zfx_le(out + k + 22, len[i], 4);
        zfx_le(out + k + 26, nl, 2);
        zfx_le(out + k + 28, 0, 2);
        memcpy(out + k + 30, names[i], nl);
        memcpy(out + k + 30 + nl, data, len[i]);
        k += 30 + nl + len[i];
    }
    size_t start = k;
    for (unsigned i = 0; i < n; i++) {
        size_t nl = strlen(names[i]);
        memset(out + k, 0, 46);
        memcpy(out + k, "PK\1\2\24\0\24\0", 8);
        zfx_le(out + k + 16, crc[i], 4);
        zfx_le(out + k + 20, len[i], 4);
        zfx_le(out + k + 24, len[i], 4);
        zfx_le(out + k + 28, nl, 2);
        zfx_le(out + k + 42, lho[i], 4);
        memcpy(out + k + 46, names[i], nl);
        k += 46 + nl;
        (void)cd;
    }
    memset(out + k, 0, 22);
    memcpy(out + k, "PK\5\6", 4);
    zfx_le(out + k + 8, n, 2);
    zfx_le(out + k + 10, n, 2);
    zfx_le(out + k + 12, k - start, 4);
    zfx_le(out + k + 16, start, 4);
    return k + 22;
}

/* the folders of one case: a game with the mod and a MOMI, data with a set (a child) and its sha */
static unsigned CASE;
static void setup(const char *momi_mode_name, int good_set)
{
    snprintf(ROOT, sizeof ROOT, "%s/c%u", TMP, CASE++);
    snprintf(GAME, sizeof GAME, "%s/game", ROOT);
    snprintf(DATA, sizeof DATA, "%s/data", ROOT);
    snprintf(MOMI_DIR, sizeof MOMI_DIR, "%s/app/momi", ROOT);
    snprintf(MOMI, sizeof MOMI, "%s/fakemomi.exe", MOMI_DIR);
    snprintf(SPRITES, sizeof SPRITES, "%s/app/sprites", ROOT);
    const char *dirs[] = { ROOT, GAME, at(GAME, "mods"), at(GAME, "mods/Multiplayer"), at(GAME, "mods/Multiplayer/gml"), DATA, at(DATA, "update"),
                           at(ROOT, "app"), MOMI_DIR };
    for (unsigned i = 0; i < sizeof dirs / sizeof *dirs; i++)
        MP_CHECK(plat_fs_mkdir(dirs[i]) == MP_OK);
    puts_(at(GAME, "mods/Multiplayer/gml/MpLooks.gml"), "// the mod");
    fxa_fill(BUF, FXA_SIZE, 'O', 1);
    put(at(GAME, "assets.zip"), BUF, FXA_SIZE);
    long n = plat_file_read(at(BIN, "fakemomi.exe"), BUF, sizeof BUF);
    MP_CHECK(n > 0);
    put(MOMI, BUF, (size_t)n);
    momi_mode(momi_mode_name);
    const char *names[2] = { "kinder/ellie.png", good_set ? "kinder/rowan.png" : "teile/../x.png" };
    const unsigned w[2] = { 80, good_set ? 80 : 0 };
    size_t zn = zip_of(BUF, sizeof BUF, names, w, 2);
    MP_CHECK(zn > 0);
    put(at(DATA, "art_rx.zip"), BUF, zn);
    puts_(at(DATA, "art_rx.sha"), "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\n");
    LOGN = 0;
    LOGS[0] = 0;
}
static int run(void)
{
    mp_art_env e = { .data_dir = DATA, .game_dir = GAME, .sprites = SPRITES, .momi_exe = MOMI, .momi_sha256 = MOMI_SHA, .momi_limit_ms = 8000, .log = &LOG };
    return mp_art_run(&e);
}
static const char *SHA = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\n";

static void test_built_in(void)
{
    setup("ok", 1);
    MP_CHECK(run() == MP_OK);
    MP_CHECK(momi_runs() == 1);
    MP_CHECK(is_dir(at(GAME, "mods/MistriaTogetherBilder")) && there(at(GAME, "mods/MistriaTogetherBilder/manifest.json")));
    MP_CHECK(has(slurp(at(GAME, "mods/MistriaTogetherBilder/fiddle/mt_kids.toml")), "[own.ellie]") && has(slurp(at(GAME, "mods/MistriaTogetherBilder/fiddle/mt_kids.toml")), "[own.rowan]"));
    MP_CHECK(strcmp(slurp(at(DATA, "art_rx.built")), SHA) == 0);
    MP_CHECK(!there(at(DATA, "art_rx.running")) && has(LOGS, "the game is built again"));
    MP_CHECK(!is_dir(at(GAME, "mods/MistriaTogetherBilder.new")));
    MP_CHECK(run() == MP_OK && momi_runs() == 1);   /* the same set again (a second helper): nothing is done twice */
    MP_CHECK(assets_is('N', 1) && !backup_there());   /* MOMI's build stays, the backup of assets.zip is gone with the run */
}

static void test_refused_set(void)
{
    setup("ok", 0);
    MP_CHECK(plat_fs_mkdir(at(GAME, "mods/MistriaTogetherBilder")) == MP_OK);
    puts_(at(GAME, "mods/MistriaTogetherBilder/old.txt"), "the last set");
    MP_CHECK(run() == MP_OK);
    MP_CHECK(momi_runs() == 0 && there(at(GAME, "mods/MistriaTogetherBilder/old.txt")));   /* MOMI not run, the mod folder as it was */
    MP_CHECK(has(slurp(at(DATA, "art_rx.built")), "0123456789abcdef") && !there(at(DATA, "art_rx.running")));
    MP_CHECK(has(LOGS, "refused"));
}

static void test_momi_fails_with_the_mod(void)
{
    setup("failart", 1);
    MP_CHECK(run() == MP_OK);
    MP_CHECK(momi_runs() == 2 && !is_dir(at(GAME, "mods/MistriaTogetherBilder")) && has(LOGS, "once more without them"));
    setup("fail", 1);
    MP_CHECK(run() == MP_E_FORMAT);   /* even without the mod: the setup must run */
    MP_CHECK(momi_runs() == 2 && has(LOGS, "run the setup") && !there(at(DATA, "art_rx.running")));
    MP_CHECK(assets_is('O', 1) && !backup_there());   /* the half file MOMI left is replaced by the game as it was */
    setup("skip", 1);   /* MOMI leaves the mod out: also a failure */
    MP_CHECK(run() == MP_E_FORMAT && momi_runs() == 2);
    MP_CHECK(assets_is('O', 1) && !backup_there());
}

static void test_cut_run_is_repaired(void)
{
    setup("ok", 1);
    MP_CHECK(plat_fs_mkdir(at(GAME, "mods/MistriaTogetherBilder")) == MP_OK);
    puts_(at(DATA, "art_rx.running"), "1");
    (void)plat_file_remove(at(DATA, "art_rx.sha"));   /* the set is gone, only the marker is left */
    MP_CHECK(run() == MP_OK);
    MP_CHECK(momi_runs() == 1 && !is_dir(at(GAME, "mods/MistriaTogetherBilder")) && !there(at(DATA, "art_rx.running")));
}

static void test_not_ours_to_do(void)
{
    setup("ok", 1);   /* her own pictures: the setup builds both */
    MP_CHECK(plat_fs_mkdir(SPRITES) == MP_OK);
    MP_CHECK(run() == MP_OK && momi_runs() == 0 && !is_dir(at(GAME, "mods/MistriaTogetherBilder")) && has(LOGS, "your own pictures"));
    MP_CHECK(has(slurp(at(DATA, "art_rx.built")), "0123456789abcdef"));
    setup("ok", 1);   /* an update has the floor: nothing changes at all */
    MP_CHECK(plat_fs_mkdir(at(DATA, "update")) == MP_OK || 1);
    puts_(at(DATA, "update/staged.json"), "{}");
    MP_CHECK(run() == MP_E_STATE && momi_runs() == 0 && !there(at(DATA, "art_rx.built")) && !is_dir(at(GAME, "mods/MistriaTogetherBilder")));
    setup("ok", 1);   /* the mod is older than AP-38 */
    MP_CHECK(plat_file_remove(at(GAME, "mods/Multiplayer/gml/MpLooks.gml")) == MP_OK);
    MP_CHECK(run() == MP_OK && momi_runs() == 0 && there(at(DATA, "art_rx.setup")));
    setup("ok", 1);   /* no set at all */
    (void)plat_file_remove(at(DATA, "art_rx.zip"));
    MP_CHECK(run() == MP_OK && momi_runs() == 0 && !there(at(DATA, "art_rx.built")));
}

static void test_unpinned_momi(void)
{
    setup("ok", 1);
    uint8_t other[32];
    memcpy(other, MOMI_SHA, sizeof other);
    other[0] ^= 1;
    mp_art_env e = { .data_dir = DATA, .game_dir = GAME, .sprites = SPRITES, .momi_exe = MOMI, .momi_sha256 = other, .momi_limit_ms = 8000, .log = &LOG };
    MP_CHECK(mp_art_run(&e) == MP_E_STATE && momi_runs() == 0 && has(LOGS, "not the pinned file") && !there(at(DATA, "art_rx.running")));
}

static void test_momi_hangs(void)
{
    setup("hang", 1);
    mp_art_env e = { .data_dir = DATA, .game_dir = GAME, .sprites = SPRITES, .momi_exe = MOMI, .momi_sha256 = MOMI_SHA, .momi_limit_ms = 700, .log = &LOG };
    MP_CHECK(mp_art_run(&e) == MP_E_TIMEOUT && has(LOGS, "time limit"));
    MP_CHECK(momi_runs() == 1);   /* a MOMI that was ended by the limit is not followed by a second one */
    MP_CHECK(there(at(DATA, "art_rx.running")) && there(at(GAME, "assets.zip.artbak")));   /* the repair (loader at the next start, helper at its end) has what it needs */
    MP_CHECK(assets_is('H', 0));
    MP_CHECK(plat_fs_rename(at(GAME, "assets.zip.artbak"), at(GAME, "assets.zip"), 0) == MP_OK && assets_is('O', 1));   /* the backup is the game as it was */
}

/* both MOMI runs (with the mod, then without it) share one limit: the game that is started meanwhile waits for the helper no longer than that */
static void test_runs_share_the_limit(void)
{
    setup("failart", 1);
    momi_mode_ms("failart", 1000);
    mp_art_env e = { .data_dir = DATA, .game_dir = GAME, .sprites = SPRITES, .momi_exe = MOMI, .momi_sha256 = MOMI_SHA, .momi_limit_ms = 1500, .log = &LOG };
    MP_CHECK(mp_art_run(&e) == MP_E_TIMEOUT);   /* each run alone fits the limit, the two together do not */
    MP_CHECK(momi_runs() >= 1 && momi_runs() <= 2);
    MP_CHECK(there(at(DATA, "art_rx.running")) && there(at(GAME, "assets.zip.artbak")));
}

/* the limit starts before the set is built, so a build that uses up its time leaves MOMI unstarted (the game that waits for the helper,
 * the loader's 200 s, never finds it still writing assets.zip). A 4 ms limit is gone after the build and the copy of assets.zip;
 * shortcut: the build alone is not timed apart from the copy (a set that takes longer to build than the copy needs a fake clock) */
static void test_limit_covers_the_build(void)
{
    setup("ok", 1);
    mp_art_env e = { .data_dir = DATA, .game_dir = GAME, .sprites = SPRITES, .momi_exe = MOMI, .momi_sha256 = MOMI_SHA, .momi_limit_ms = 4, .log = &LOG };
    MP_CHECK(mp_art_run(&e) == MP_E_TIMEOUT && momi_runs() == 0);
}

/* a cut run with its backup still there (the loader did not put it back): the helper puts it back first, then builds again from it */
static void test_cut_run_with_backup(void)
{
    setup("fail", 1);
    puts_(at(DATA, "art_rx.running"), "1");
    (void)plat_file_remove(at(DATA, "art_rx.sha"));
    fxa_fill(BUF, FXA_HALF, 'H', 0);
    put(at(GAME, "assets.zip"), BUF, FXA_HALF);
    fxa_fill(BUF, FXA_SIZE, 'O', 1);
    put(at(GAME, "assets.zip.artbak"), BUF, FXA_SIZE);
    MP_CHECK(run() == MP_E_FORMAT && momi_runs() == 1);
    MP_CHECK(assets_is('O', 1) && !backup_there() && !there(at(DATA, "art_rx.running")));   /* without the first step the new backup would be of the half file */
}

/* the helper's entry (rundll32): mode "art" runs this, with the product's pinned MOMI (not this test's), and writes its own log */
void WINAPI mpnet_installW(HANDLE wnd, HANDLE inst, const WCHAR *cmd, int show);
static void test_entry(void)
{
    static char line[1400];
    static WCHAR w[1400];
    setup("ok", 1);
    snprintf(line, sizeof line, "art|%s|%s/app/net|%s", DATA, ROOT, GAME);
    MP_CHECK(MultiByteToWideChar(CP_UTF8, 0, line, -1, w, 1400) > 0);
    mpnet_installW(NULL, NULL, w, 0);
    MP_CHECK(has(slurp(at(DATA, "update/art-helper.log")), "[ART] helper") && has(slurp(at(DATA, "update/art-helper.log")), "not the pinned file"));
    MP_CHECK(momi_runs() == 0 && is_dir(at(GAME, "mods/MistriaTogetherBilder")));   /* the set was built, the product's MOMI is not this one */
}

int main(void)
{
    WCHAR w[400];
    DWORD n = GetModuleFileNameW(NULL, w, 400);
    MP_CHECK(n > 0 && WideCharToMultiByte(CP_UTF8, 0, w, -1, SELF, (int)sizeof SELF, NULL, NULL) > 0);
    for (char *c = SELF; *c; c++)
        if (*c == '\\')
            *c = '/';
    snprintf(BIN, sizeof BIN, "%.*s", (int)(strrchr(SELF, '/') - SELF), SELF);
    long m = plat_file_read(at(BIN, "fakemomi.exe"), BUF, sizeof BUF);
    MP_CHECK(m > 0);
    mp_sha256(MOMI_SHA, BUF, m > 0 ? (size_t)m : 0);
    MP_CHECK(t_tmpdir(TMP, sizeof TMP) == 0);
    test_built_in();
    test_refused_set();
    test_momi_fails_with_the_mod();
    test_cut_run_is_repaired();
    test_not_ours_to_do();
    test_unpinned_momi();
    test_momi_hangs();
    test_runs_share_the_limit();
    test_limit_covers_the_build();
    test_cut_run_with_backup();
    test_entry();
    MP_CHECK(plat_fs_remove_tree(TMP) == MP_OK);
    return mp_test_done("test_artrun");
}
