/* Windows build only (make test-win, under Wine): install_win.c against a game folder made of small files, a staged bundle signed
 * with the test key, fakemomi.exe in place of MOMI and three PE files for the export check (pe_fix.c).
 *
 * "A hard end at every journal step rolls back": for every fault point this program starts itself as a child that runs the
 * install and ends its own process at that point (ExitProcess inside the tick: handles close, a MOMI that is running goes on
 * as an orphan). The parent then starts as the next game start would and looks at the folder: it must be the old state or,
 * after the commit point, the new one, never a mix, and nothing may be left behind. */
#include "../../install.h"
#include "../../update_int.h"
#include "../../mp_err.h"
#include "../../tests/mp_test.h"
#include "../../tests/bundle_fixture.h"
#include "../../tests/t_os.h"
#include "../winapi.h"
#include "inst_fix.h"

enum { ST_MIX = 0, ST_OLD, ST_NEW };
enum { LOADER_NONE = 0, LOADER_GOOD, LOADER_BAD };
#define SEQ 5
#define DIED 77u

static struct { char root[300], game[330], momi_dir[330], momi[360], net[330], upd[330], status[360], staged[360]; } S;
static char BIN[300], SELF[330], TMP[200];
static uint8_t PUB[32], MOMI_SHA[32];
static mp_update U;
static mp_install IN;
static mp_install_env IENV;
static int DIE_AT, LOADER, VERBOSE;
static uint8_t SEED;   /* not 0: the staged bundle is signed with another key than the one built in */
static uint8_t BIG[8u << 20], BUNDLE[2u << 20], GOOD[1u << 20], BAD[1u << 20], ASSETS[FXA_SIZE];
static long GOODN, BADN;
static char PP[4][700];
static unsigned PPI;

static const char *at(const char *dir, const char *rel)
{
    char *p = PP[PPI++ % 4];
    snprintf(p, sizeof PP[0], "%s/%s", dir, rel);
    return p;
}
static void put(const char *path, const void *data, size_t n) { MP_CHECK(plat_file_write_atomic(path, data, n, 0) == MP_OK); }
static void puts_(const char *path, const char *text) { put(path, text, strlen(text)); }
static void cp(const char *from, const char *to)
{
    long n = plat_file_read(from, BIG, sizeof BIG);
    MP_CHECK(n > 0);
    if (n > 0)
        put(to, BIG, (size_t)n);
}
static int is(const char *path, const void *data, size_t n)
{
    static uint8_t got[sizeof ASSETS + 1];
    return plat_file_read(path, got, sizeof got) == (long)n && memcmp(got, data, n) == 0;
}
static int is_text(const char *path, const char *text) { return is(path, text, strlen(text)); }
static void mkdirs(const char *path)   /* every level below S.root */
{
    char p[700];
    snprintf(p, sizeof p, "%s", path);
    for (char *c = p + strlen(S.root) + 1; ; c++)
        if (*c == '/' || !*c) {
            char keep = *c;
            *c = 0;
            MP_CHECK(plat_fs_mkdir(p) == MP_OK);
            if (!keep)
                return;
            *c = keep;
        }
}

static void paths(const char *root)
{
    snprintf(S.root, sizeof S.root, "%s", root);
    snprintf(S.game, sizeof S.game, "%s/game", root);
    snprintf(S.momi_dir, sizeof S.momi_dir, "%s/app/momi", root);
    snprintf(S.momi, sizeof S.momi, "%s/fakemomi.exe", S.momi_dir);
    snprintf(S.net, sizeof S.net, "%s/app/net", root);
    snprintf(S.upd, sizeof S.upd, "%s/data/update", root);
    snprintf(S.status, sizeof S.status, "%s/data/mp_update.json", root);
    snprintf(S.staged, sizeof S.staged, "%s/staged-%d", S.upd, SEQ);
}

static void momi_mode(const char *mode, unsigned pause_ms)
{
    char cfg[500];
    int n = snprintf(cfg, sizeof cfg, "%s\n%s\n%u\n", mode, S.game, pause_ms);
    put(at(S.momi_dir, "fakemomi.cfg"), cfg, (size_t)n);
}

static const char *CHANNEL;   /* the signed channel of the next setup's bundle; NULL: none (stable) */

/* the old state on disk and a staged bundle (seq 5, version 1.0) with a mod, a net part and, when asked, a loader */
static void setup(const char *name, int loader, const char *mode, unsigned pause_ms)
{
    static char root[300], manifest_hex[65];
    static unsigned run;
    snprintf(root, sizeof root, "%s/%s-%u", TMP, name, (unsigned)run++);
    paths(root);
    LOADER = loader;
    MP_CHECK(plat_fs_mkdir(S.root) == MP_OK);
    mkdirs(at(S.game, "mods/Multiplayer/scripts"));
    mkdirs(S.momi_dir);
    mkdirs(S.net);
    mkdirs(at(S.staged, "mod/scripts"));
    mkdirs(at(S.staged, "net"));
    mkdirs(at(S.staged, "loader"));
    cp(at(BIN, "pe/game.exe"), at(S.game, MP_INSTALL_GAME_EXE));
    puts_(at(S.game, MP_INSTALL_LOADER), "OLD-LOADER");
    fxa_fill(ASSETS, FXA_SIZE, 'O', 1);
    put(at(S.game, "assets.zip"), ASSETS, FXA_SIZE);
    puts_(at(S.game, "mods/Multiplayer/manifest.json"), "{\"name\":\"Multiplayer\",\"version\":\"0.9\"}");
    puts_(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script");
    cp(at(BIN, "fakemomi.exe"), S.momi);
    momi_mode(mode, pause_ms);
    puts_(at(S.net, "current"), "0.9\n");
    puts_(at(S.net, "mpnet-0.9.dll"), "OLD-NET");

    fx_file files[6] = {   /* the Linux part rides along (item 2): Windows leaves it where it is staged */
        { "mod/manifest.json", FX_MOD_MANIFEST, strlen(FX_MOD_MANIFEST), 0, NULL },
        { "mod/scripts/a.gml", "new script", 10, 0, NULL },
        { MP_BUNDLE_NET_DLL, "NEW-NET", 7, 0, NULL },
        { MP_BUNDLE_NET_SO, "LINUX-NET", 9, 0, NULL },
        { MP_BUNDLE_LOADER_SO, "LINUX-LOADER", 12, 0, NULL },
        { MP_BUNDLE_LOADER_DLL, loader == LOADER_BAD ? BAD : GOOD, (size_t)(loader == LOADER_BAD ? BADN : GOODN), 0, NULL },
    };
    size_t count = loader ? 6 : 5;
    fx_opts o = { .seq = SEQ, .momi_sha = manifest_hex, .seed_byte = SEED, .channel = CHANNEL };
    fx_hex(manifest_hex, MOMI_SHA, 32);
    size_t n = fx_build(BUNDLE, sizeof BUNDLE, &o, files, count);
    MP_CHECK(n > 0);
    int head = mp_bundle_head_length(BUNDLE, n);
    MP_CHECK(head > 0);
    put(at(S.staged, MP_UPDATE_HEAD_FILE), BUNDLE, (size_t)head);
    for (size_t i = 0; i < count; i++)
        put(at(S.staged, files[i].path), files[i].data, files[i].len);
    char id[65], sj[400];
    uint8_t h[32];
    mp_sha256(h, BUNDLE, n);
    fx_hex(id, h, 32);
    int k = snprintf(sj, sizeof sj, "{\"id\":\"%s\",\"seq\":%d,\"version\":\"1.0\",\"format\":2,\"abi\":1,\"dry_run\":false,\"net\":true,\"loader\":%s,\"files\":%u}",
                     id, SEQ, loader ? "true" : "false", (unsigned)count);
    put(at(S.upd, "staged.json"), sj, (size_t)k);
}

static uint64_t u_mono(void *c) { (void)c; return plat_mono_ms(); }
static void log_sink(void *c, int level, const char *line) { (void)c; if (VERBOSE) printf("    [%d] %s\n", level, line); }
static const mp_log LOG = { log_sink, NULL, MP_LOG_INFO };
static void fault(void *c, int point) { (void)c; if (point == DIE_AT) ExitProcess(DIED); }

/* one game session: both modules start from what is on disk, then tick until the install step is idle again */
static void session(void)
{
    mp_update_env ue = { .dir = S.upd, .status_path = S.status, .channel = "stable", .pub = PUB, .mono_ms = u_mono, .log = &LOG };
    MP_CHECK(mp_update_init(&U, &ue) == MP_OK);
    mp_install_env ie = { .upd = &U, .game_dir = S.game, .net_dir = S.net, .momi_exe = S.momi, .momi_sha256 = MOMI_SHA, .abi = 1, .fault = fault };
    ie.momi_limit_ms = IENV.momi_limit_ms;
    if (IENV.momi_sha256)
        ie.momi_sha256 = IENV.momi_sha256;
    if (IENV.abi)
        ie.abi = IENV.abi;
    MP_CHECK(mp_install_init(&IN, &ie) == MP_OK);
    uint64_t end = plat_mono_ms() + 60000;
    mp_install_tick(&IN);
    while (mp_install_busy(&IN) && plat_mono_ms() < end) {
        Sleep(2);
        mp_install_tick(&IN);
    }
    MP_CHECK(!mp_install_busy(&IN));
    if (VERBOSE)
        printf("  session over in %s\n", S.root + strlen(TMP) + 1);
}

static int state(void)
{
    static const char old_manifest[] = "{\"name\":\"Multiplayer\",\"version\":\"0.9\"}";
    int mod = is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script") && is_text(at(S.game, "mods/Multiplayer/manifest.json"), old_manifest) ? ST_OLD
            : is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "new script") && is_text(at(S.game, "mods/Multiplayer/manifest.json"), FX_MOD_MANIFEST) ? ST_NEW : ST_MIX;
    fxa_fill(ASSETS, FXA_SIZE, 'O', 1);
    int assets = is(at(S.game, "assets.zip"), ASSETS, FXA_SIZE) ? ST_OLD : ST_MIX;
    fxa_fill(ASSETS, FXA_SIZE, 'N', 1);
    if (is(at(S.game, "assets.zip"), ASSETS, FXA_SIZE))
        assets = ST_NEW;
    int net = is_text(at(S.net, "current"), "0.9\n") && is_text(at(S.net, "mpnet-0.9.dll"), "OLD-NET") ? ST_OLD
            : is_text(at(S.net, "current"), "1.0\n") && is_text(at(S.net, "mpnet-1.0.dll"), "NEW-NET") ? ST_NEW : ST_MIX;
    int loader = !LOADER ? mod : is_text(at(S.game, MP_INSTALL_LOADER), "OLD-LOADER") ? ST_OLD
               : is(at(S.game, MP_INSTALL_LOADER), GOOD, (size_t)GOODN) ? ST_NEW : ST_MIX;
    if (VERBOSE)
        printf("    state: mod %d assets %d net %d loader %d\n", mod, assets, net, loader);
    return mod == assets && mod == net && mod == loader ? mod : ST_MIX;
}

/* What the game of the next start has loaded: after a loader swap that is the new loader, a real image here. As on Windows a
 * loaded DLL can be renamed, not replaced and not removed. NULL when the file there is not the new loader. */
static HANDLE load_loader(void)
{
    WCHAR w[700];
    const char *p = at(S.game, MP_INSTALL_LOADER);
    if (!is(p, GOOD, (size_t)GOODN) || MultiByteToWideChar(CP_UTF8, 0, p, -1, w, 700) <= 0)
        return NULL;
    for (WCHAR *c = w; *c; c++)
        if (*c == '/')
            *c = '\\';
    HANDLE m = LoadLibraryW(w);
    MP_CHECK(m != NULL);
    return m;
}

static int attempts(void) { return mp_upd_attempts_get(&U, U.staged_id[0] ? U.staged_id : IN.j.id); }
static int ran(void)
{
    char c[4];
    return plat_file_read(at(S.momi_dir, "ran"), c, sizeof c) > 0 ? c[0] - '0' : 0;
}
static int status_is(const char *state_name)
{
    static char text[1024], want[64];
    long n = plat_file_read(S.status, text, sizeof text - 1);
    snprintf(want, sizeof want, "\"state\":\"%s\"", state_name);
    return n > 0 && (text[n] = 0, t_strstr(text, want) != NULL);
}
static int has(const char *path, const char *needle)
{
    static char text[1024];
    long n = plat_file_read(path, text, sizeof text - 1);
    return n > 0 && (text[n] = 0, t_strstr(text, needle) != NULL);
}
static int journal_is(const char *step)
{
    static char text[1024], want[64];
    long n = plat_file_read(at(S.upd, "install.json"), text, sizeof text - 1);
    snprintf(want, sizeof want, "\"step\":\"%s\"", step);
    return n > 0 && (text[n] = 0, t_strstr(text, want) != NULL);
}
/* what no rolled-back run may leave behind */
static int leftovers(void)
{
    return t_exists(at(S.game, MP_INSTALL_LOADER ".mpold")) + t_exists(at(S.game, MP_INSTALL_LOADER ".mpnew")) + t_exists(at(S.game, "assets.zip.mpbak"))
         + t_exists(at(S.game, "assets.zip.mpbak.new")) + t_exists(at(S.game, MP_INSTALL_BACKUP_DIR "/Multiplayer.new-5"))
         + t_exists(at(S.game, MP_INSTALL_BACKUP_DIR "/Multiplayer.bak-5")) + t_exists(at(S.net, "mpnet-1.0.dll"));
}

static void test_log_text(void)
{
    static const char ok[] = "Guessed Location: C:\\Games\\Fields of Mistria\\\r\nbuilding\r\ncompile gate: OK\r\n1 mod(s) installed\r\n";
    static const char two[] = "compile gate: OK\n12 mod(s) installed, 0 skipped\n";
    static const char skipped[] = "compile gate: OK\n0 mod(s) installed, 1 skipped\n";
    static const char both[] = "compile gate: OK\n1 mod(s) installed, 1 skipped\n";
    static const char none[] = "compile gate: OK\n0 mod(s) installed\n";
    static const char gate[] = "Guessed Location: C:/Games/Fields of Mistria\n1 mod(s) installed\n";
    static const char silent[] = "compile gate: OK\n";
    MP_CHECK(mp_install_momi_log_problem(ok, sizeof ok - 1, "c:/games/Fields of Mistria") == NULL);
    MP_CHECK(mp_install_momi_log_problem(ok, sizeof ok - 1, "C:\\Games\\Fields of Mistria\\") == NULL);
    MP_CHECK(mp_install_momi_log_problem(ok, sizeof ok - 1, "D:/Games/Fields of Mistria") != NULL);
    MP_CHECK(mp_install_momi_log_problem(two, sizeof two - 1, "C:/x") == NULL);
    MP_CHECK(mp_install_momi_log_problem(skipped, sizeof skipped - 1, "C:/x") != NULL);
    MP_CHECK(mp_install_momi_log_problem(both, sizeof both - 1, "C:/x") != NULL);
    MP_CHECK(mp_install_momi_log_problem(none, sizeof none - 1, "C:/x") != NULL);
    MP_CHECK(mp_install_momi_log_problem(gate, sizeof gate - 1, "C:/Games/Fields of Mistria") != NULL);
    MP_CHECK(mp_install_momi_log_problem(silent, sizeof silent - 1, "C:/x") != NULL);
    MP_CHECK(mp_install_momi_log_problem("", 0, "C:/x") != NULL);
}

static void test_exports(void)
{
    char missing[64] = "";
    const char *game = at(BIN, "pe/game.exe");
    MP_CHECK(mp_install_exports_ok(game, GOOD, (size_t)GOODN, missing, sizeof missing) == 1);
    MP_CHECK(mp_install_exports_ok(game, BAD, (size_t)BADN, missing, sizeof missing) == 0);
    MP_CHECK(strcmp(missing, "SteamAPI_RunCallbacks") == 0);
    MP_CHECK(mp_install_exports_ok(game, (const uint8_t *)"OLD-LOADER", 10, missing, sizeof missing) == 0);   /* not a PE file */
    MP_CHECK(mp_install_exports_ok(game, GOOD, (size_t)GOODN / 2, missing, sizeof missing) == 0);            /* cut short */
    MP_CHECK(mp_install_exports_ok(at(BIN, "pe/loader_good.dll"), GOOD, (size_t)GOODN, missing, sizeof missing) == 0);   /* imports nothing from the loader */
    MP_CHECK(mp_install_exports_ok(at(BIN, "pe/none.exe"), GOOD, (size_t)GOODN, missing, sizeof missing) == 0);
    for (long cut = 0; cut < GOODN; cut += 97) {   /* a damaged image is refused or read within its bounds, never past them */
        memcpy(BIG, GOOD, (size_t)GOODN);
        BIG[cut] ^= 0xff;
        (void)mp_install_exports_ok(game, BIG, (size_t)GOODN, missing, sizeof missing);
    }
}

void WINAPI mpnet_installW(HANDLE wnd, HANDLE inst, const WCHAR *cmd, int show);
int mp_install_helper_run(int undo, int again, const char *data_dir, const char *net_dir, const char *game_dir);
int mp_relaunch_cmd(WCHAR *out, size_t cap, const WCHAR *self);
static void test_happy(void)
{
    setup("happy", LOADER_GOOD, "ok", 0);
    MP_CHECK(state() == ST_OLD);
    session();
    MP_CHECK(state() == ST_NEW);
    MP_CHECK(ran() == 1 && journal_is("done") && status_is("installed") && attempts() == 0);
    MP_CHECK(has(at(S.upd, "installed.json"), "\"seq\":5,") && has(at(S.upd, "installed.json"), "\"version\":\"1.0\"")
             && has(at(S.upd, "installed.json"), "\"channel\":\"stable\""));
    MP_CHECK(mp_update_have_seq(&U) == SEQ && U.staged_seq == 0 && !t_exists(at(S.upd, "staged.json")) && !t_exists(S.staged));
    /* the old mod stays as a backup, the old loader under its new name, the assets backup is gone */
    MP_CHECK(is_text(at(S.game, MP_INSTALL_BACKUP_DIR "/Multiplayer.bak-5/scripts/a.gml"), "old script"));
    MP_CHECK(is_text(at(S.game, MP_INSTALL_LOADER ".mpold"), "OLD-LOADER") && t_exists(at(S.game, "assets.zip.mpbak")));
    MP_CHECK(is_text(at(S.upd, "installed.pending"), "1 1.0\n"));   /* LD2: the loader counts the starts until one proves itself */
    MP_CHECK(is_text(at(S.net, "mpnet-0.9.dll"), "OLD-NET"));   /* the loader's way back */
    session();   /* the next start: nothing to do, nothing runs */
    MP_CHECK(state() == ST_NEW && ran() == 1);

    /* an undo helper whose game proved the install meanwhile (the count went, or is below three) leaves it alone (review H2) */
    char data[400];
    snprintf(data, sizeof data, "%s/data", S.root);
    MP_CHECK(mp_install_helper_run(1, 0, data, S.net, S.game) == MP_E_STATE && state() == ST_NEW && journal_is("done"));
    MP_CHECK(has(at(S.upd, "install-helper.log"), "undo not needed"));
    /* LD2 (item 3): two early ends after the install, the helper puts everything back from the journal's backups */
    mp_install_env ie = IN.env;
    MP_CHECK(mp_install_init(&IN, &ie) == MP_OK && mp_install_undo(&IN) == MP_OK);
    for (uint64_t end = plat_mono_ms() + 60000; mp_install_busy(&IN) && plat_mono_ms() < end;)
        mp_install_tick(&IN);
    MP_CHECK(state() == ST_OLD && journal_is("rolled_back") && status_is("rolled_back"));
    MP_CHECK(!t_exists(at(S.upd, "installed.json")) && !t_exists(at(S.upd, "installed.pending")) && attempts() >= (int)MP_MAX_UPDATE_ATTEMPTS);
    MP_CHECK(mp_install_undo(&IN) == MP_E_STATE);   /* nothing installed to undo any more */

    setup("noloader", LOADER_NONE, "ok", 0);
    session();
    MP_CHECK(state() == ST_NEW && is_text(at(S.game, MP_INSTALL_LOADER), "OLD-LOADER") && !t_exists(at(S.game, MP_INSTALL_LOADER ".mpold")));
}

/* a game that installs the scenario's bundle and is ended hard at the fault point: 1 = it ended there */
static int die_at(int point)
{
    char args[400];
    plat_proc child;
    uint32_t code = 0;
    snprintf(args, sizeof args, "child %d %s", point, S.root);
    MP_CHECK(plat_process_start(&child, SELF, args, S.root, at(S.root, "child.log")) == MP_OK);
    uint64_t end = plat_mono_ms() + 60000;
    int over = 0;
    while ((over = plat_process_poll(&child, &code)) == 0 && plat_mono_ms() < end)
        Sleep(5);
    MP_CHECK(over == 1 && code == DIED);
    if (over == 1 && code == DIED)
        return 1;
    printf("  point %d: the child did not end there (ended %d, exit %u)\n", point, over, (unsigned)code);
    plat_process_kill(&child);
    return 0;
}

static void test_hard_end_at_every_step(void)
{
    for (int point = 1; point < MP_AT_COUNT; point++) {
        char name[16];
        snprintf(name, sizeof name, "die%d", point);
        setup(name, LOADER_GOOD, "ok", point == MP_AT_MOMI_STARTED ? 700 : 0);   /* the orphan is still writing when the next start looks */
        if (!die_at(point))
            continue;
        uint64_t t0 = plat_mono_ms();
        HANDLE held = load_loader();
        MP_CHECK((held != NULL) == (point >= MP_AT_LOADER_SWAPPED));
        session();   /* the next game start */
        if (point == MP_AT_MOMI_STARTED) {   /* the rollback waited for the orphan, and nothing writes after it */
            MP_CHECK(plat_mono_ms() - t0 >= 300);
            Sleep(1200);
        }
        int want = point == MP_AT_DONE ? ST_NEW : ST_OLD, got = state();
        MP_CHECK(got == want);
        if (got != want)
            printf("  point %d: state %d, want %d\n", point, got, want);
        if (want == ST_OLD) {
            /* the new loader that this start had loaded stays as .mpnew until the game ends; the run after it removes it */
            MP_CHECK(leftovers() - (held ? t_exists(at(S.game, MP_INSTALL_LOADER ".mpnew")) : 0) == 0);
            MP_CHECK(attempts() == 1 && journal_is("rolled_back") && status_is("failed"));
            MP_CHECK(ran() == (point >= MP_AT_MOMI_STARTED ? 1 : 0));
            MP_CHECK(U.staged_seq == SEQ && t_exists(S.staged));   /* still staged: the start after this one tries again */
            if (held)
                FreeLibrary(held);
            session();
            MP_CHECK(state() == ST_NEW && status_is("installed") && !t_exists(at(S.game, MP_INSTALL_LOADER ".mpnew")));
        } else {
            MP_CHECK(attempts() == 0 && journal_is("done") && status_is("installed") && U.staged_seq == 0 && t_exists(at(S.game, "assets.zip.mpbak")));   /* kept for LD2 */
            if (held)
                FreeLibrary(held);
        }
    }
}

/* The rollback is ended hard as well, after each thing it puts back: the start after that carries on from the journal. The run
 * before came as far as a run can without being committed, so the rollback has everything to undo. */
static void test_hard_end_in_rollback(void)
{
    for (int point = MP_AT_RB_NET; point < MP_AT_RB_END; point++) {
        setup("rb", LOADER_GOOD, "ok", 0);
        if (!die_at(MP_AT_NET_SWITCHED) || !die_at(point))
            continue;
        HANDLE held = load_loader();
        MP_CHECK((held != NULL) == (point < MP_AT_RB_LOADER_HALF));   /* the loader goes back last */
        session();
        int got = state();
        MP_CHECK(got == ST_OLD);
        if (got != ST_OLD)
            printf("  rollback point %d: state %d, want %d\n", point, got, ST_OLD);
        MP_CHECK(leftovers() - (held ? t_exists(at(S.game, MP_INSTALL_LOADER ".mpnew")) : 0) == 0);
        MP_CHECK(attempts() == 1 && journal_is("rolled_back") && status_is("failed") && U.staged_seq == SEQ);
        if (held)
            FreeLibrary(held);
        session();
        MP_CHECK(state() == ST_NEW && status_is("installed"));
    }
}

/* A Steam update replaces FieldsOfMistria.exe and assets.zip between the install and a rollback (an undo after a finished install,
 * or the rollback of a run that was ended hard): assets.zip.mpbak is then the archive of the OLD game build. It must not be put
 * under the new exe (game 1.0.9 changed the archive layout); the rest is still put back and the backup goes. */
static void touch_exe(void)
{
    static const char more[] = "NEW BUILD";
    long n = plat_file_read(at(S.game, MP_INSTALL_GAME_EXE), BIG, sizeof BIG - sizeof more);
    MP_CHECK(n > 0);
    memcpy(BIG + n, more, sizeof more);
    put(at(S.game, MP_INSTALL_GAME_EXE), BIG, (size_t)n + sizeof more);
}
static void touch_assets(void)
{
    fxa_fill(ASSETS, FXA_SIZE, 'S', 1);
    put(at(S.game, "assets.zip"), ASSETS, FXA_SIZE);
}
static void steam_update(void)
{
    touch_exe();
    touch_assets();
}
/* the journal as a loader from before the exe stamp wrote it: no "exe", no "assets" (both are the last fields) */
static void make_journal_legacy(void)
{
    long jn = plat_file_read(at(S.upd, "install.json"), BIG, sizeof BIG - 1);
    MP_CHECK(jn > 0);
    BIG[jn > 0 ? jn : 0] = 0;
    const char *cut = t_strstr((const char *)BIG, ",\"exe\":");
    MP_CHECK(cut != NULL);
    if (cut) {
        size_t keep = (size_t)(cut - (const char *)BIG);
        BIG[keep] = '}';
        put(at(S.upd, "install.json"), BIG, keep + 1);
    }
}
static int steam_assets_kept(void)
{
    fxa_fill(ASSETS, FXA_SIZE, 'S', 1);
    return is(at(S.game, "assets.zip"), ASSETS, FXA_SIZE) && !t_exists(at(S.game, "assets.zip.mpbak"));
}
static void test_game_updated_meanwhile(void)
{
    setup("steamundo", LOADER_NONE, "ok", 0);
    session();
    MP_CHECK(state() == ST_NEW && journal_is("done") && t_exists(at(S.game, "assets.zip.mpbak")));
    steam_update();
    mp_install_env ie = IN.env;
    MP_CHECK(mp_install_init(&IN, &ie) == MP_OK && mp_install_undo(&IN) == MP_OK);
    for (uint64_t end = plat_mono_ms() + 60000; mp_install_busy(&IN) && plat_mono_ms() < end;)
        mp_install_tick(&IN);
    MP_CHECK(steam_assets_kept() && is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script") && journal_is("rolled_back"));

    setup("steamend", LOADER_NONE, "ok", 0);   /* ended hard after MOMI, Steam updates, the next start rolls back */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    steam_update();
    session();
    MP_CHECK(steam_assets_kept() && is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script") && journal_is("rolled_back") && attempts() == 1);

    setup("nosteam", LOADER_NONE, "ok", 0);   /* the same without an update: the backup does go back */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0);

    setup("oldjournal", LOADER_NONE, "ok", 0);   /* a journal of a loader from before the exe stamp: read as before, the backup goes back */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    make_journal_legacy();
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && journal_is("rolled_back"));

    setup("oldjournal2", LOADER_NONE, "ok", 0);   /* the same journal, but Steam updated the game since: the exe is newer than the journal */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    make_journal_legacy();
    Sleep(50);
    steam_update();
    session();
    MP_CHECK(steam_assets_kept() && is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script") && journal_is("rolled_back"));

    setup("exeonly", LOADER_NONE, "ok", 0);   /* a hotfix that replaced the exe but not assets.zip: the backup is of this archive and goes back */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    touch_exe();
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && journal_is("rolled_back"));

    setup("assetsonly", LOADER_NONE, "ok", 0);   /* a new archive under an exe that looks the same: the backup must not go over it */
    if (!die_at(MP_AT_MOMI_DONE))
        return;
    touch_assets();
    session();
    MP_CHECK(steam_assets_kept() && is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script") && journal_is("rolled_back"));

    setup("noexe", LOADER_NONE, "ok", 0);   /* before MOMI is done the exe decides, and with no exe to look at (Steam is replacing it) it is not "updated", the rollback waits and keeps the backup */
    if (!die_at(MP_AT_MOMI_RUNNING))
        return;
    MP_CHECK(plat_file_remove(at(S.game, MP_INSTALL_GAME_EXE)) == MP_OK);
    session();
    MP_CHECK(journal_is("momi_running") && t_exists(at(S.game, "assets.zip.mpbak")));
    cp(at(BIN, "pe/game.exe"), at(S.game, MP_INSTALL_GAME_EXE));
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && journal_is("rolled_back"));
}

static void test_missing_export(void)
{
    setup("badloader", LOADER_BAD, "ok", 0);
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0);
    MP_CHECK(ran() == 0 && attempts() == 1 && status_is("failed"));   /* found before anything was swapped, MOMI never ran */
}

static void test_wrong_momi(void)
{
    setup("wrongmomi", LOADER_GOOD, "ok", 0);
    long n = plat_file_read(S.momi, BIG, sizeof BIG - 1);   /* still a program that would run and count its start */
    MP_CHECK(n > 0);
    BIG[n] = 'x';
    put(S.momi, BIG, (size_t)n + 1);
    session();
    MP_CHECK(ran() == 0 && state() == ST_OLD && leftovers() == 0);
    MP_CHECK(status_is("needs_setup") && !t_exists(at(S.upd, "install.json")));   /* nothing was touched, not even the journal */

    setup("nomomi", LOADER_GOOD, "ok", 0);
    MP_CHECK(plat_file_remove(S.momi) == MP_OK);
    session();
    MP_CHECK(state() == ST_OLD && status_is("needs_setup") && !t_exists(at(S.upd, "install.json")));

    static uint8_t other[32] = { 1 };   /* the bundle was made for another MOMI than the one pinned here */
    setup("othermomi", LOADER_GOOD, "ok", 0);
    IENV.momi_sha256 = other;
    session();
    IENV.momi_sha256 = NULL;
    MP_CHECK(ran() == 0 && state() == ST_OLD && status_is("needs_setup"));
}

/* U-1: a staged bundle signed for the beta channel is never built into a stable installation */
static void test_other_channel(void)
{
    CHANNEL = "beta";
    setup("otherchannel", LOADER_GOOD, "ok", 0);
    CHANNEL = NULL;
    session();
    MP_CHECK(ran() == 0 && state() == ST_OLD && leftovers() == 0 && attempts() == 1 && status_is("failed"));
}

static void test_fourth_try_refused(void)
{
    setup("tries", LOADER_GOOD, "fail", 0);
    for (int i = 1; i <= 3; i++) {
        session();
        MP_CHECK(state() == ST_OLD && leftovers() == 0 && ran() == i && attempts() == i);
        MP_CHECK(status_is(i < 3 ? "failed" : "needs_setup"));
    }
    momi_mode("ok", 0);   /* even a MOMI that would work now is not started for this bundle */
    session();
    MP_CHECK(state() == ST_OLD && ran() == 3 && attempts() == 3 && status_is("needs_setup"));
}

static void test_momi_limit(void)
{
    setup("hang", LOADER_GOOD, "hang", 0);
    IENV.momi_limit_ms = 1500;
    uint64_t t0 = plat_mono_ms();
    session();
    IENV.momi_limit_ms = 0;
    MP_CHECK(plat_mono_ms() - t0 < 30000);
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && ran() == 1 && attempts() == 1 && status_is("failed"));
    MP_CHECK(plat_fs_remove_tree(S.momi_dir) == MP_OK);   /* MOMI is gone: its program file can be removed */
}

/* A MOMI of the last game session that does not end: the rollback does not wait for it without a limit and touches nothing
 * while it runs; the start after it has gone puts everything back. */
static void test_orphan_outlives_limit(void)
{
    setup("orphan", LOADER_NONE, "ok", 3000);
    if (!die_at(MP_AT_MOMI_STARTED))
        return;
    IENV.momi_limit_ms = 800;
    uint64_t t0 = plat_mono_ms();
    session();
    IENV.momi_limit_ms = 0;
    MP_CHECK(plat_mono_ms() - t0 < 2500 && journal_is("momi_running") && status_is("failed") && attempts() == 0);
    MP_CHECK(t_exists(at(S.game, "assets.zip.mpbak")) && t_exists(at(S.game, MP_INSTALL_BACKUP_DIR "/Multiplayer.bak-5")));   /* what the rollback needs is still there */
    Sleep(3500);
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && attempts() == 1 && journal_is("rolled_back"));
}

static void test_momi_says_no(void)
{
    setup("skip", LOADER_NONE, "skip", 0);   /* MOMI wrote the whole file and still left the mod out */
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && attempts() == 1);
}

/* gate A0.8, duty 6: a damaged assets.zip is not taken as the backup; the run stops before anything of the game is touched */
static void test_damaged_assets(void)
{
    static const struct { const char *name; size_t at; } cases[] = {
        { "one byte of an entry", 3 * FXA_ENTRY },
        { "the central directory (the checksum of the last entry)", FXA_SIZE - 22 - 76 - 49 + 16 },
        { "the zip64 end record", FXA_SIZE - 22 - 20 - 56 + 48 },
        { "the end record", FXA_SIZE - 22 },
        { "an entry with a method that cannot be summed (the method of the last entry)", FXA_SIZE - 22 - 76 - 49 + 10 },
    };
    for (size_t i = 0; i < sizeof cases / sizeof cases[0]; i++) {
        setup("badzip", LOADER_GOOD, "ok", 0);
        fxa_fill(ASSETS, FXA_SIZE, 'O', 1);
        ASSETS[cases[i].at] ^= 0x40;
        put(at(S.game, "assets.zip"), ASSETS, FXA_SIZE);
        session();
        if (VERBOSE)
            printf("  damaged: %s\n", cases[i].name);
        MP_CHECK(ran() == 0 && leftovers() == 0 && attempts() == 1 && status_is("failed"));
        MP_CHECK(is(at(S.game, "assets.zip"), ASSETS, FXA_SIZE) && is_text(at(S.game, "mods/Multiplayer/scripts/a.gml"), "old script"));
        MP_CHECK(is_text(at(S.game, MP_INSTALL_LOADER), "OLD-LOADER") && is_text(at(S.net, "current"), "0.9\n"));
    }
    setup("cutzip", LOADER_NONE, "ok", 0);   /* what a stopped MOMI leaves: no archive at all */
    fxa_fill(ASSETS, FXA_HALF, 'H', 0);
    put(at(S.game, "assets.zip"), ASSETS, FXA_HALF);
    session();
    MP_CHECK(ran() == 0 && leftovers() == 0 && attempts() == 1 && is(at(S.game, "assets.zip"), ASSETS, FXA_HALF));
}

static void test_only_verified_is_used(void)
{
    setup("tamper", LOADER_GOOD, "ok", 0);
    puts_(at(S.staged, "mod/scripts/a.gml"), "evil scrpt");   /* same length, changed after it was staged */
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && ran() == 0 && has(at(S.upd, "attempts.txt"), " 1"));

    setup("badhead", LOADER_GOOD, "ok", 0);
    long n = plat_file_read(at(S.staged, MP_UPDATE_HEAD_FILE), BIG, sizeof BIG);
    MP_CHECK(n > 40);
    BIG[30] ^= 1;   /* the manifest no longer fits its signature */
    put(at(S.staged, MP_UPDATE_HEAD_FILE), BIG, (size_t)n);
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && ran() == 0);

    SEED = 7;   /* a whole, well-formed bundle in staged, signed by someone else */
    setup("otherkey", LOADER_GOOD, "ok", 0);
    SEED = 0;
    session();
    MP_CHECK(state() == ST_OLD && leftovers() == 0 && ran() == 0 && !t_exists(at(S.upd, "install.json")));

    setup("abi", LOADER_NONE, "ok", 0);   /* speaks another abi than the loader that runs and brings no loader along */
    IENV.abi = 2;
    session();
    IENV.abi = 0;
    MP_CHECK(state() == ST_OLD && ran() == 0 && status_is("needs_setup"));
}

static int child(const char *cmd)
{
    const char *p = t_strstr(cmd, " child ");
    DIE_AT = 0;
    for (p += 7; *p >= '0' && *p <= '9'; p++)
        DIE_AT = DIE_AT * 10 + (*p - '0');
    paths(p + 1);
    LOADER = LOADER_GOOD;
    (void)load_loader();   /* a game that starts after a loader swap runs with the new loader */
    session();
    return 3;   /* the point was never reached */
}

/* the helper rundll32 starts after the game ended (install_helper_win.c): its command line, the paths it makes of it, the install
 * step with the product key */
static void test_helper(void)   /* the product pin and key: it reaches the check of the staged bundle, not MOMI */
{
    char data[400], line[1400];
    WCHAR w[1400];
    setup("helper", LOADER_GOOD, "ok", 0);
    snprintf(data, sizeof data, "%s/data", S.root);
    MP_CHECK(mp_install_helper_run(1, 0, data, S.net, S.game) == MP_E_STATE);   /* nothing installed to undo */
    snprintf(line, sizeof line, "install|%s|%s|%s", data, S.net, S.game);
    MP_CHECK(MultiByteToWideChar(CP_UTF8, 0, line, -1, w, 1400) > 0);
    mpnet_installW(NULL, NULL, w, 0);
    /* the product key: the test bundle (signed with the test key) is refused there, nothing changes, the try is counted */
    MP_CHECK(state() == ST_OLD && status_is("failed") && t_exists(at(S.upd, "staged.json")) && ran() == 0 && has(at(S.upd, "attempts.txt"), " 1"));
    MP_CHECK(has(at(S.upd, "install-helper.log"), "helper install") && has(at(S.upd, "install-helper.log"), "does not verify"));
    put(at(S.upd, "mp_update.json"), "x", 1);
    mpnet_installW(NULL, NULL, u"install|only two", 0);   /* a cut command line does nothing */
    mpnet_installW(NULL, NULL, u"relaunch|only two", 0);
    MP_CHECK(is_text(at(S.upd, "mp_update.json"), "x"));
    /* AP-56 "Update now": the same install, then Steam is asked to start the game; this test program is no rundll32, so it only
     * says to start the game again (nothing is ever started here) */
    snprintf(line, sizeof line, "relaunch|%s|%s|%s", data, S.net, S.game);
    MP_CHECK(MultiByteToWideChar(CP_UTF8, 0, line, -1, w, 1400) > 0);
    mpnet_installW(NULL, NULL, w, 0);
    MP_CHECK(has(at(S.upd, "install-helper.log"), "helper install") && has(at(S.upd, "install-helper.log"), "start it again to finish"));
}

/* AP-56: the command the helper starts so that Steam starts the game: only its own rundll32, the app id fixed */
static int wsame(const WCHAR *a, const WCHAR *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
static void test_relaunch_cmd(void)
{
    WCHAR out[200];
    MP_CHECK(mp_relaunch_cmd(out, 200, u"C:\\Windows\\System32\\rundll32.exe") == 1);
    MP_CHECK(wsame(out, u"\"C:\\Windows\\System32\\rundll32.exe\" url.dll,FileProtocolHandler steam://rungameid/2142790"));
    MP_CHECK(mp_relaunch_cmd(out, 200, u"D:\\Win\\SYSTEM32\\RunDll32.EXE") == 1);
    MP_CHECK(mp_relaunch_cmd(out, 200, u"C:\\x\\test_install.exe") == 0);
    MP_CHECK(mp_relaunch_cmd(out, 200, u"C:\\x\\notrundll32.exe") == 0);
    MP_CHECK(mp_relaunch_cmd(out, 200, u"C:\\a\" b\\rundll32.exe") == 0);   /* a quote would end the program's name early */
    MP_CHECK(mp_relaunch_cmd(out, 200, u"rundll32.exe") == 0);
    MP_CHECK(mp_relaunch_cmd(out, 200, NULL) == 0);
    MP_CHECK(mp_relaunch_cmd(out, 60, u"C:\\Windows\\System32\\rundll32.exe") == 0);   /* does not fit: nothing half */
}


/* AP-56 live: a copy of this program named rundll32.exe is the helper that starts after the game ended. The staged test bundle does not
 * verify against the product key, and the helper has Steam start the game "either way": the command it builds starts that copy again
 * with url.dll's arguments, which stands in for Steam and only writes them down (nothing of Steam is ever started). */
static const char *STEAM_ARGS = "url.dll,FileProtocolHandler steam://rungameid/2142790";
static void test_relaunch_live(void)
{
    char args[400];
    plat_proc child;
    uint32_t code = 1;
    setup("live", LOADER_GOOD, "ok", 0);
    cp(SELF, at(S.root, "rundll32.exe"));
    snprintf(args, sizeof args, "live %s", S.root);
    MP_CHECK(plat_process_start(&child, at(S.root, "rundll32.exe"), args, S.root, at(S.root, "live.log")) == MP_OK);
    uint64_t end = plat_mono_ms() + 60000;
    int over;
    while ((over = plat_process_poll(&child, &code)) == 0 && plat_mono_ms() < end)
        Sleep(5);
    MP_CHECK(over == 1 && code == 0);
    while (!t_exists(at(S.root, "steam_start.txt")) && plat_mono_ms() < end)   /* the stand-in for Steam starts a little later */
        Sleep(5);
    MP_CHECK(has(at(S.root, "steam_start.txt"), STEAM_ARGS));
    MP_CHECK(has(at(S.upd, "install-helper.log"), "does not verify") && has(at(S.upd, "install-helper.log"), "Steam starts the game again"));
    MP_CHECK(state() == ST_OLD && t_exists(at(S.upd, "staged.json")));   /* the refused bundle changed nothing */
    if (VERBOSE) {   /* the evidence: what the helper wrote and what the stand-in for Steam was asked */
        static char text[2000];
        long n = plat_file_read(at(S.upd, "install-helper.log"), text, sizeof text - 1);
        printf("  [live] install-helper.log:\n%.*s\n", n > 0 ? (int)n : 0, text);
        n = plat_file_read(at(S.root, "steam_start.txt"), text, sizeof text - 1);
        printf("  [live] stand-in for Steam was started as: %.*s\n", n > 0 ? (int)n : 0, text);
    }
}

/* the two uses of the copy: the helper ("live <root>") and the stand-in for Steam (url.dll's arguments) */
static int live_child(const char *cmd)
{
    char line[1000];
    WCHAR w[1000];
    if (t_strstr(cmd, "FileProtocolHandler")) {   /* the stand-in for Steam: write down what it was asked */
        put(at(BIN, "steam_start.txt"), cmd, strlen(cmd));
        return 0;
    }
    paths(t_strstr(cmd, " live ") + 6);
    snprintf(line, sizeof line, "relaunch|%s/data|%s|%s", S.root, S.net, S.game);
    MP_CHECK(MultiByteToWideChar(CP_UTF8, 0, line, -1, w, 1000) > 0);
    mpnet_installW(NULL, NULL, w, 0);
    return 0;
}

int main(void)
{
    static char cmd[1200];
    WCHAR w[400];
    uint8_t secret[64];
    DWORD n = GetModuleFileNameW(NULL, w, 400);
    MP_CHECK(n > 0 && WideCharToMultiByte(CP_UTF8, 0, w, -1, SELF, (int)sizeof SELF, NULL, NULL) > 0);
    for (char *c = SELF; *c; c++)
        if (*c == '\\')
            *c = '/';
    snprintf(BIN, sizeof BIN, "%.*s", (int)(strrchr(SELF, '/') - SELF), SELF);
    if (WideCharToMultiByte(CP_UTF8, 0, GetCommandLineW(), -1, cmd, (int)sizeof cmd, NULL, NULL) > 0 && (t_strstr(cmd, " live ") || t_strstr(cmd, "FileProtocolHandler")))
        return live_child(cmd);
    fx_key(0, secret, PUB);
    GOODN = plat_file_read(at(BIN, "pe/loader_good.dll"), GOOD, sizeof GOOD);
    BADN = plat_file_read(at(BIN, "pe/loader_bad.dll"), BAD, sizeof BAD);
    long m = plat_file_read(at(BIN, "fakemomi.exe"), BIG, sizeof BIG);
    MP_CHECK(GOODN > 0 && BADN > 0 && m > 0);
    mp_sha256(MOMI_SHA, BIG, m > 0 ? (size_t)m : 0);
    if (WideCharToMultiByte(CP_UTF8, 0, GetCommandLineW(), -1, cmd, (int)sizeof cmd, NULL, NULL) > 0 && t_strstr(cmd, " child "))
        return child(cmd);
    VERBOSE = t_strstr(cmd, " -v") != NULL;   /* wine build/win/bin/test_install.exe -v: the log lines and the state after every session */
    MP_CHECK(t_tmpdir(TMP, sizeof TMP) == 0);
    test_log_text();
    test_exports();
    test_happy();
    test_helper();
    test_relaunch_cmd();
    test_relaunch_live();
    test_hard_end_at_every_step();
    test_hard_end_in_rollback();
    test_game_updated_meanwhile();
    test_missing_export();
    test_wrong_momi();
    test_other_channel();
    test_fourth_try_refused();
    test_momi_limit();
    test_orphan_outlives_limit();
    test_momi_says_no();
    test_damaged_assets();
    test_only_verified_is_used();
    MP_CHECK(plat_fs_remove_tree(TMP) == MP_OK);
    return mp_test_done("test_install");
}
