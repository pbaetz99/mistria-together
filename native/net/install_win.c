/* install.h: the install step for Windows (plan 5.4, AP17, S20). Only plat.h, plat_fs.h and the update store are used, no
 * Win32 call of its own; it is a Windows file because only Windows installs from inside the game (plat_process_start).
 * Never run on a real Windows yet (tests: win/tests/test_install.c under Wine). See README.md "Install on Windows". */
#include "install.h"
#include "json.h"
#include "mp_err.h"
#include "update_int.h"
#include <stdarg.h>
#include <string.h>

/* $MomiSha256 of tools/windows/Common.ps1 (our modified MOMI 0.18.0-mt.1); make check-momi-pin compares the two */
const uint8_t mp_install_momi_sha256[MP_SHA256_BYTES] = {
    0x85,0x6a,0x66,0xb7,0xe8,0xf4,0xd0,0x44,0xfa,0xa4,0xfb,0xb1,0x0d,0xd1,0xaa,0xbf,
    0xe3,0x23,0xa6,0x37,0xa4,0xdd,0xb4,0x83,0xef,0x6e,0x3a,0x07,0x61,0x23,0x9b,0x3f,
};

enum { PH_IDLE = 0, PH_MOMI_HASH, PH_EXTRACT, PH_ZIPCHECK, PH_BACKUP, PH_MOMI, PH_ROLLBACK };
/* journal steps in the order they happen: a rollback undoes every step up to the one the journal names */
enum { ST_NONE = 0, ST_EXTRACTING, ST_MOD_SWAPPING, ST_MOMI_RUNNING, ST_MOMI_DONE, ST_LOADER_SWAPPING, ST_NET_SWITCHING, ST_DONE, ST_ROLLED_BACK, ST_COUNT };
static const char *const STEP[ST_COUNT] = { "", "extracting", "mod_swapping", "momi_running", "momi_done", "loader_swapping", "net_switching", "done", "rolled_back" };

#define VER_MAX 64u               /* as the loader reads net\current (../shim-windows/steam_api64_proxy.c, valid_ver) */
#define ORPHAN_PROBE_MS 250u
#define MOMI_LOG "momi-log.txt"

#define ISAY(in, ...) mp_logf((in)->env.upd->env.log, MP_LOG_INFO, "[INSTALL] " __VA_ARGS__)
#define IWARN(in, ...) mp_logf((in)->env.upd->env.log, MP_LOG_WARN, "[INSTALL] " __VA_ARGS__)
#define FAULT(in, point) do { if ((in)->env.fault) (in)->env.fault((in)->env.ctx, (point)); } while (0)

static void rollback(mp_install *in);

/* ---------- small helpers ---------- */

#if defined(__GNUC__) || defined(__clang__)
__attribute__((format(printf, 2, 3)))
#endif
static int pathf(char out[PLAT_PATH_MAX], const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(out, PLAT_PATH_MAX, fmt, ap);
    va_end(ap);
    return n > 0 && n < (int)PLAT_PATH_MAX ? MP_OK : MP_E_LIMIT;
}
static int in_game(const mp_install *in, char out[PLAT_PATH_MAX], const char *rel) { return pathf(out, "%s/%s", in->env.game_dir, rel); }
static int new_mod(const mp_install *in, char out[PLAT_PATH_MAX]) { return pathf(out, "%s/" MP_INSTALL_BACKUP_DIR "/Multiplayer.new-%lld", in->env.game_dir, (long long)in->j.seq); }
static int old_mod(const mp_install *in, char out[PLAT_PATH_MAX]) { return pathf(out, "%s/" MP_INSTALL_BACKUP_DIR "/Multiplayer.bak-%lld", in->env.game_dir, (long long)in->j.seq); }
static int net_file(const mp_install *in, char out[PLAT_PATH_MAX]) { return pathf(out, "%s/mpnet-%s.dll", in->env.net_dir, in->j.version); }
/* 1: there, 0: not there, MP_E_IO: cannot look. A rollback must not take "cannot look" for "gone": it would drop the backup. */
static int exists(const char *path)
{
    plat_stamp st;
    int rc = plat_file_stamp(path, &st);
    return rc == MP_OK ? 1 : rc == MP_E_AGAIN ? 0 : MP_E_IO;
}

/* A file as a short text (size.mtime.id). The journal keeps two: FieldsOfMistria.exe from the day assets.zip was backed up, and assets.zip
 * as MOMI left it. A Steam update replaces the archive with the exe; the backup is then of the old build and must not go back under it. */
static int stamp_text(const char *path, char out[MP_INSTALL_EXE_STAMP])
{
    plat_stamp st;
    int rc = plat_file_stamp(path, &st);
    if (rc == MP_OK)
        snprintf(out, MP_INSTALL_EXE_STAMP, "%llx.%llx.%llx", (unsigned long long)st.size, (unsigned long long)st.mtime_ns, (unsigned long long)st.id);
    return rc == MP_E_AGAIN ? MP_E_IO : rc;   /* missing is "cannot look" too: Steam may be replacing it right now */
}
static int exe_stamp(const mp_install *in, char out[MP_INSTALL_EXE_STAMP])
{
    char p[PLAT_PATH_MAX];
    return in_game(in, p, MP_INSTALL_GAME_EXE) == MP_OK ? stamp_text(p, out) : MP_E_LIMIT;
}
/* 1: the game was updated since (no backup of assets.zip may go back), 0: not, MP_E_IO: cannot look (a rollback must not take that
 * for "updated": it would drop the backup). The stamp of assets.zip decides once MOMI is done: the backup belongs to that file, and
 * a hotfix that only replaced the exe leaves it alone. Before that, the exe stands in for it (a proxy that can be wrong both ways).
 * A journal of a loader from before the stamps has neither: the exe is newer than the journal's last write, or not. */
static int game_updated(const mp_install *in, int step)
{
    char now[MP_INSTALL_EXE_STAMP], p[PLAT_PATH_MAX];
    int rc;
    if (step >= ST_MOMI_DONE && in->j.assets[0]) {
        rc = in_game(in, p, "assets.zip") == MP_OK ? stamp_text(p, now) : MP_E_LIMIT;
        return rc != MP_OK ? MP_E_IO : strcmp(now, in->j.assets) != 0;
    }
    if (in->j.exe[0]) {
        rc = exe_stamp(in, now);
        return rc != MP_OK ? MP_E_IO : strcmp(now, in->j.exe) != 0;
    }
    plat_stamp exe, jr;
    if (in_game(in, p, MP_INSTALL_GAME_EXE) != MP_OK || plat_file_stamp(p, &exe) != MP_OK || mp_upd_path_of(p, in->env.upd, "install.json") != MP_OK
        || plat_file_stamp(p, &jr) != MP_OK)
        return MP_E_IO;
    return exe.mtime_ns > jr.mtime_ns;
}

/* a version that may be a file name part: [A-Za-z0-9][A-Za-z0-9._-]*, as the loader accepts it in net\current */
static int ver_ok(const char *v)
{
    size_t n = strlen(v);
    if (n == 0 || n >= VER_MAX || v[0] == '.' || v[0] == '_' || v[0] == '-')
        return 0;
    for (size_t i = 0; i < n; i++)
        if (!((v[i] >= '0' && v[i] <= '9') || (v[i] >= 'A' && v[i] <= 'Z') || (v[i] >= 'a' && v[i] <= 'z') || v[i] == '.' || v[i] == '_' || v[i] == '-'))
            return 0;
    return 1;
}

static void status(mp_install *in, const char *state, int mod_changed) { mp_upd_status_write(in->env.upd, state, in->j.seq, in->j.version, mod_changed, 0); }

/* ---------- journal (update/install.json) ---------- */

static int journal(mp_install *in, int step)
{
    char p[PLAT_PATH_MAX], ver[140], text[800];
    mp_upd_json_escape(ver, sizeof ver, in->j.version);
    int n = snprintf(text, sizeof text, "{\"id\":\"%s\",\"seq\":%lld,\"version\":\"%s\",\"step\":\"%s\",\"old_net\":\"%s\",\"net\":%s,\"loader\":%s,\"exe\":\"%s\",\"assets\":\"%s\"}",
                     in->j.id, (long long)in->j.seq, ver, STEP[step], in->j.old_net, in->j.has_net ? "true" : "false", in->j.has_loader ? "true" : "false", in->j.exe, in->j.assets);
    if (n < 0 || (size_t)n >= sizeof text || mp_upd_path_of(p, in->env.upd, "install.json") != MP_OK)
        return MP_E_LIMIT;
    if (plat_file_write_atomic(p, text, (size_t)n, 1) != MP_OK)
        return MP_E_IO;
    in->j.step = step;
    return MP_OK;
}

/* 1: in->j holds the journal, 0: there is none, MP_E_FORMAT: there is one and it cannot be read */
static int journal_load(mp_install *in)
{
    static const char *const names[9] = { "id", "seq", "version", "step", "old_net", "net", "loader", "exe", "assets" };
    char p[PLAT_PATH_MAX], step[24];
    uint8_t buf[1024];
    mp_json_val v[9];
    mp_install_journal *j = &in->j;
    long n;
    if (mp_upd_path_of(p, in->env.upd, "install.json") != MP_OK)
        return MP_E_FORMAT;
    if ((n = plat_file_read(p, buf, sizeof buf)) == MP_E_AGAIN)
        return 0;
    memset(j, 0, sizeof *j);
    if (n <= 0 || mp_json_check(buf, (size_t)n, MP_JSON_UNIQUE_KEYS, names, 9, v) != MP_OK
        || mp_json_str(buf, &v[0], j->id, sizeof j->id) != (int)MP_UPD_ID_HEX || !mp_upd_is_id(j->id)
        || mp_json_int(buf, &v[1], 1, MP_BUNDLE_MAX_SEQ, &j->seq) != MP_OK || mp_json_str(buf, &v[2], j->version, sizeof j->version) < 0
        || mp_json_str(buf, &v[3], step, sizeof step) < 0 || mp_json_str(buf, &v[4], j->old_net, sizeof j->old_net) < 0
        || (j->old_net[0] && !ver_ok(j->old_net)) || (v[5].type != MP_JSON_TRUE && v[5].type != MP_JSON_FALSE)
        || (v[6].type != MP_JSON_TRUE && v[6].type != MP_JSON_FALSE) || (v[5].type == MP_JSON_TRUE && !ver_ok(j->version))
        || (v[7].type != MP_JSON_NONE && mp_json_str(buf, &v[7], j->exe, sizeof j->exe) < 0)   /* "exe" is missing in a journal of an older loader */
        || (v[8].type != MP_JSON_NONE && mp_json_str(buf, &v[8], j->assets, sizeof j->assets) < 0))   /* "assets": written with ST_MOMI_DONE */
        return MP_E_FORMAT;
    j->has_net = v[5].type == MP_JSON_TRUE;
    j->has_loader = v[6].type == MP_JSON_TRUE;
    for (int s = ST_EXTRACTING; s < ST_COUNT; s++)
        if (strcmp(step, STEP[s]) == 0)
            j->step = s;
    return j->step ? 1 : MP_E_FORMAT;
}

/* ---------- how a run ends ---------- */

static void idle(mp_install *in)
{
    plat_fs_close(&in->src);
    plat_fs_close(&in->dst);
    mp_zipcheck_close(&in->zip);
    in->phase = PH_IDLE;
    in->tried = 1;
}

/* The hand way (plan 5.5): nothing more is tried for this bundle by itself; the mod points at a manual update script (not built). */
static void manual(mp_install *in, const char *why)
{
    IWARN(in, "seq %lld is not installed here: %s", (long long)in->j.seq, why);
    status(in, "needs_setup", 0);
    idle(in);
}

/* Not now, and not the bundle's fault: it stays staged and costs no try. */
static void defer(mp_install *in, const char *why)
{
    ISAY(in, "seq %lld waits for the next start: %s", (long long)in->j.seq, why);
    idle(in);
}

/* A failed try, after everything is as it was before. */
static void count_failure(mp_install *in)
{
    if (in->undo) {   /* LD2: an install that ran and then ended early twice; never this bundle again */
        char p[PLAT_PATH_MAX];
        for (int k = mp_upd_attempts_get(in->env.upd, in->j.id); k < (int)MP_MAX_UPDATE_ATTEMPTS; k++)
            mp_upd_attempts_bump(in->env.upd, in->j.id);
        if (mp_upd_path_of(p, in->env.upd, "installed.json") == MP_OK)
            (void)plat_file_remove(p);
        if (mp_upd_path_of(p, in->env.upd, "installed.pending") == MP_OK)
            (void)plat_file_remove(p);
        IWARN(in, "seq %lld undone: %s", (long long)in->j.seq, in->why);
        mp_upd_status_write(in->env.upd, "rolled_back", in->j.seq, in->j.version, 1, 0);
        in->undo = 0;
        idle(in);
        return;
    }
    mp_upd_attempts_bump(in->env.upd, in->j.id);
    int n = mp_upd_attempts_get(in->env.upd, in->j.id);
    IWARN(in, "seq %lld failed (try %d of %u): %s", (long long)in->j.seq, n, MP_MAX_UPDATE_ATTEMPTS, in->why ? in->why : "unknown");
    status(in, n >= (int)MP_MAX_UPDATE_ATTEMPTS ? "needs_setup" : "failed", 0);
    idle(in);
}

static void fail(mp_install *in, const char *why)
{
    in->why = why;
    in->phase = PH_ROLLBACK;
    rollback(in);
}

static void staged_clear(mp_install *in)
{
    mp_update *u = in->env.upd;
    char p[PLAT_PATH_MAX];
    if (mp_upd_path_of(p, u, "staged.json") == MP_OK)
        (void)plat_file_remove(p);   /* first: a staged folder without it is not staged (update.c removes it at init) */
    if (pathf(p, "%s/staged-%lld", u->dir, (long long)in->j.seq) == MP_OK)
        (void)plat_fs_remove_tree(p);
    if (u->staged_seq == in->j.seq) {
        u->staged_seq = 0;
        u->staged_id[0] = 0;
    }
}

/* what a run puts next to its targets before it swaps anything; all == 0 keeps what a finished install has moved into place */
static void remove_new(mp_install *in, int all)
{
    char p[PLAT_PATH_MAX];
    if (new_mod(in, p) == MP_OK && plat_fs_remove_tree(p) != MP_OK)
        IWARN(in, "could not remove %s", "Multiplayer.new");
    if (in_game(in, p, MP_INSTALL_LOADER ".mpnew") == MP_OK)
        (void)plat_file_remove(p);
    if (in_game(in, p, "assets.zip.mpbak.new") == MP_OK)
        (void)plat_file_remove(p);
    if (all && in_game(in, p, "assets.zip.mpbak") == MP_OK)   /* a finished install keeps it until the next one: LD2 puts it back */
        (void)plat_file_remove(p);
    if (all && in->j.has_net && strcmp(in->j.version, in->j.old_net) != 0 && net_file(in, p) == MP_OK)
        (void)plat_file_remove(p);
}

/* ---------- after the commit point: repeated at the next start until the staged bundle is gone ---------- */

typedef struct sweep { mp_install *in; char keep[40]; } sweep;
static void sweep_cb(void *ctx, const char *name)   /* older mod backups go once a newer one exists (the fix from the VM: not before) */
{
    sweep *s = ctx;
    char p[PLAT_PATH_MAX];
    if (strncmp(name, "Multiplayer.bak-", 16) == 0 && strcmp(name, s->keep) != 0 && pathf(p, "%s/" MP_INSTALL_BACKUP_DIR "/%s", s->in->env.game_dir, name) == MP_OK)
        (void)plat_fs_remove_tree(p);
}

static void finish(mp_install *in)
{
    char p[PLAT_PATH_MAX], ver[140], text[400];
    sweep s = { in, "" };
    mp_upd_json_escape(ver, sizeof ver, in->j.version);
    int n = snprintf(text, sizeof text, "{\"seq\":%lld,\"version\":\"%s\",\"id\":\"%s\",\"channel\":\"%s\"}", (long long)in->j.seq, ver, in->j.id,
                     in->env.upd->channel);
    if (n < 0 || (size_t)n >= sizeof text || mp_upd_path_of(p, in->env.upd, "installed.json") != MP_OK || plat_file_write_atomic(p, text, (size_t)n, 1) != MP_OK) {
        IWARN(in, "could not write installed.json; the next start tries again");
        idle(in);
        return;
    }
    remove_new(in, 0);
    n = snprintf(text, sizeof text, "1 %s\n", in->j.version);   /* the loader counts the starts up to the first that proves itself (LD2) */
    if (mp_upd_path_of(p, in->env.upd, "installed.pending") != MP_OK || plat_file_write_atomic(p, text, (size_t)n, 1) != MP_OK)
        IWARN(in, "could not write installed.pending; no way back after early ends");
    snprintf(s.keep, sizeof s.keep, "Multiplayer.bak-%lld", (long long)in->j.seq);
    if (in_game(in, p, MP_INSTALL_BACKUP_DIR) == MP_OK)
        (void)plat_fs_list(p, sweep_cb, &s);
    staged_clear(in);
    status(in, "installed", 1);
    ISAY(in, "installed seq %lld (%s), in effect at the next start", (long long)in->j.seq, in->j.version);
    idle(in);
}

/* ---------- rollback: the journal says how far the run came ---------- */

static void stuck(mp_install *in, const char *what)
{
    IWARN(in, "rollback of seq %lld is not complete (%s); the next start tries again", (long long)in->j.seq, what);
    status(in, "failed", 0);
    idle(in);   /* the journal stays as it is: no new run before this one is undone */
}

static void rollback(mp_install *in)
{
    const int s = in->j.step;
    char a[PLAT_PATH_MAX], b[PLAT_PATH_MAX], c[PLAT_PATH_MAX];
    int there;
    plat_fs_close(&in->src);
    plat_fs_close(&in->dst);
    mp_zipcheck_close(&in->zip);
    /* MOMI must be gone before assets.zip is put back: it would write into the file that was just restored */
    if (in->momi.h) {
        uint32_t code;
        plat_process_kill(&in->momi);
        if (plat_process_poll(&in->momi, &code) == 0)
            return;   /* the next tick looks again */
        in->momi.h = 0;
    }
    if (in->orphan) {   /* a MOMI of the last game session: no handle, but it holds its log as long as it lives (plat_process_start) */
        uint64_t now = plat_mono_ms();
        if (now - in->momi_since < ORPHAN_PROBE_MS)
            return;
        in->momi_since = now;
        if (mp_upd_path_of(a, in->env.upd, MOMI_LOG) != MP_OK || plat_file_remove(a) != MP_OK) {
            /* there is no handle to end it with; a MOMI gets no more time here than one that was started in this session */
            if (now - in->orphan_since > (in->env.momi_limit_ms ? in->env.momi_limit_ms : MP_INSTALL_MOMI_LIMIT_MS))
                stuck(in, "a MOMI of the last session still runs");
            return;
        }
        in->orphan = 0;
    }
    if (s >= ST_NET_SWITCHING && pathf(a, "%s/current", in->env.net_dir) == MP_OK) {
        int n = snprintf(b, sizeof b, "%s\n", in->j.old_net);
        if ((in->j.old_net[0] ? plat_file_write_atomic(a, b, (size_t)n, 1) : plat_file_remove(a)) != MP_OK) {
            stuck(in, "net\\current");
            return;
        }
    }
    FAULT(in, MP_AT_RB_NET);
    if (s >= ST_MOMI_RUNNING && in_game(in, a, "assets.zip.mpbak") == MP_OK && in_game(in, b, "assets.zip") == MP_OK) {
        int updated = game_updated(in, s);
        if (updated < 0) {
            stuck(in, MP_INSTALL_GAME_EXE);
            return;
        }
        if (updated)   /* Steam brought a whole new assets.zip with the new exe: it stays, and remove_new below drops the old backup */
            IWARN(in, "the game was updated since the backup of assets.zip was made; assets.zip is left as it is");
        else if ((there = exists(a)) < 0 || (there && plat_fs_rename(a, b, 1) != MP_OK)) {   /* one rename: assets.zip is the old file or what MOMI left, never a part of the backup */
            stuck(in, "assets.zip");
            return;
        } else if (!there)
            IWARN(in, "no backup of assets.zip (put back before, or removed by someone)");
    }
    FAULT(in, MP_AT_RB_ASSETS);
    if (s >= ST_MOD_SWAPPING && old_mod(in, a) == MP_OK && in_game(in, b, "mods/Multiplayer") == MP_OK && plat_fs_is_dir(a)
        && (plat_fs_remove_tree(b) != MP_OK || plat_fs_rename(a, b, 1) != MP_OK)) {
        stuck(in, "mods\\Multiplayer");
        return;
    }
    FAULT(in, MP_AT_RB_MOD);
    /* The loader goes back last: one that will not move leaves the rest as it was. The old one lies as .mpold only while this
     * run's swap is under way (a leftover of an earlier install went before the step). The file under the loader's name is then
     * the new one, and at a start after the swap it is the DLL this game has loaded: that can be renamed, not replaced. So it
     * steps aside to where it came from (.mpnew), and remove_new below, or the next run when it is still loaded now, removes it.
     * Between the two renames there is no steam_api64.dll, as in the swap itself: see README, open points. */
    if (s >= ST_LOADER_SWAPPING && in_game(in, a, MP_INSTALL_LOADER ".mpold") == MP_OK && in_game(in, b, MP_INSTALL_LOADER) == MP_OK
        && in_game(in, c, MP_INSTALL_LOADER ".mpnew") == MP_OK && (there = exists(a)) != 0) {
        int cur = there < 0 ? there : exists(b);
        if (cur < 0 || (cur && plat_fs_rename(b, c, 1) != MP_OK)) {
            stuck(in, MP_INSTALL_LOADER);
            return;
        }
        FAULT(in, MP_AT_RB_LOADER_HALF);
        if (plat_fs_rename(a, b, 1) != MP_OK) {
            stuck(in, MP_INSTALL_LOADER);
            return;
        }
    }
    FAULT(in, MP_AT_RB_LOADER);
    remove_new(in, 1);
    FAULT(in, MP_AT_RB_CLEANED);
    if (journal(in, ST_ROLLED_BACK) != MP_OK) {
        stuck(in, "install.json");
        return;
    }
    count_failure(in);
}

/* ---------- the run ---------- */

/* copies up to MP_INSTALL_BUDGET bytes from src to dst (when open) at in->off, hashing them; 1 when in->size is reached, 0 not yet */
static int copy_some(mp_install *in, int *rc)
{
    uint64_t budget = MP_INSTALL_BUDGET;
    *rc = MP_OK;
    while (in->off < in->size && budget) {
        uint64_t left = in->size - in->off;
        size_t n = left < sizeof in->io ? (size_t)left : sizeof in->io;
        if ((*rc = plat_fs_pread(&in->src, in->off, in->io, n)) != MP_OK || (in->dst.h >= 0 && (*rc = plat_fs_pwrite(&in->dst, in->off, in->io, n)) != MP_OK))
            return 0;
        br_sha256_update(&in->sha, in->io, n);
        in->off += n;
        budget -= n < budget ? n : budget;
    }
    return in->off == in->size;
}

static void copy_begin(mp_install *in, uint64_t size)
{
    in->off = 0;
    in->size = size;
    br_sha256_init(&in->sha);
}

static void begin(mp_install *in)
{
    mp_update *u = in->env.upd;
    char p[PLAT_PATH_MAX], line[VER_MAX + 8];
    uint64_t need = MP_UPDATE_DISK_MARGIN, free_bytes = 0, size = 0;
    long n;
    in->tried = 1;
    in->why = NULL;
    memset(&in->j, 0, sizeof in->j);
    memcpy(in->j.id, u->staged_id, sizeof in->j.id);
    in->j.seq = u->staged_seq;
    if (mp_upd_attempts_get(u, in->j.id) >= (int)MP_MAX_UPDATE_ATTEMPTS) {
        manual(in, "it failed three times");
        return;
    }
    /* the signed head decides what this bundle is; staged.json only said that there is one */
    if (pathf(p, "%s/staged-%lld/" MP_UPDATE_HEAD_FILE, u->dir, (long long)in->j.seq) != MP_OK || (n = plat_file_read(p, in->scratch, MP_BUNDLE_HEAD_MAX)) <= 0
        || mp_bundle_open(&in->b, in->scratch, (size_t)n, u->env.pub) != MP_OK || in->b.seq != in->j.seq || (uint64_t)n != in->b.data_offset
        || strcmp(in->b.channel, u->channel) != 0   /* U-1: never a bundle of the other channel */
        || (u->env.running_version && !mp_update_ver_newer(in->b.version, u->env.running_version))) {   /* nor an older version */
        in->why = "the staged bundle does not verify";
        count_failure(in);
        return;
    }
    snprintf(in->j.version, sizeof in->j.version, "%s", in->b.version);
    in->j.has_net = in->b.has_net;
    in->j.has_loader = in->b.has_loader;
    if (in->b.seq <= mp_upd_floor_seq(u)) {
        ISAY(in, "seq %lld is not newer than what is installed; dropped", (long long)in->j.seq);
        staged_clear(in);
        idle(in);
        return;
    }
    if (in->b.abi != in->env.abi && !in->b.has_loader) {
        manual(in, "it speaks another abi than the loader that runs and brings no loader");
        return;
    }
    if (memcmp(in->b.momi_sha256, in->env.momi_sha256, MP_SHA256_BYTES) != 0) {
        manual(in, "it was made for another MOMI than the one pinned here");
        return;
    }
    if (pathf(p, "%s/current", in->env.net_dir) == MP_OK && (n = plat_file_read(p, line, sizeof line - 1)) > 0) {
        line[n] = 0;
        for (char *c = line; *c; c++)
            if ((unsigned char)*c <= ' ') {   /* one line, as the setup and the loader write it */
                *c = 0;
                break;
            }
        if (ver_ok(line))
            memcpy(in->j.old_net, line, strlen(line) + 1);
    }
    if (in->b.has_net && (!ver_ok(in->j.version) || strcmp(in->j.version, in->j.old_net) == 0)) {
        in->why = "its net part needs a version that is a file name and not the one that runs";
        count_failure(in);
        return;
    }
    if (in->b.has_loader && (in_game(in, p, MP_INSTALL_LOADER ".mpold") != MP_OK || plat_file_remove(p) != MP_OK)) {
        defer(in, "the loader of the last update is still in use");
        return;
    }
    if (in_game(in, p, "mods/Multiplayer") != MP_OK || !plat_fs_is_dir(p)) {
        manual(in, "mods\\Multiplayer is missing");
        return;
    }
    if (in_game(in, p, "assets.zip") != MP_OK || plat_file_stamp(p, &in->assets) != MP_OK) {
        manual(in, "assets.zip is missing");
        return;
    }
    if (exe_stamp(in, in->j.exe) != MP_OK) {
        manual(in, "FieldsOfMistria.exe cannot be read");
        return;
    }
    need += in->assets.size;
    for (uint32_t i = 0; i < in->b.file_count; i++)
        need += in->b.files[i].size;
    if (plat_fs_free(in->env.game_dir, &free_bytes) != MP_OK || free_bytes < need) {
        defer(in, "not enough free disk space");
        return;
    }
    /* MOMI is never fetched here (a program that downloads and starts another one is what malware does): it is there, or setup runs once.
     * shortcut: the file is hashed now and started by its path later; who can write to that folder can also replace the net part
     * itself, so the pin guards against a wrong or damaged MOMI, not against that user. */
    if (plat_fs_open(&in->src, in->env.momi_exe, PLAT_FS_READ) != MP_OK || plat_fs_size(&in->src, &size) != MP_OK) {
        manual(in, "MOMI is not installed");
        return;
    }
    copy_begin(in, size);
    in->phase = PH_MOMI_HASH;
}

static void extract_begin(mp_install *in)
{
    char p[PLAT_PATH_MAX];
    if (journal(in, ST_EXTRACTING) != MP_OK) {
        defer(in, "cannot write the journal");
        return;
    }
    status(in, "installing", 0);
    ISAY(in, "installing seq %lld (%s)", (long long)in->j.seq, in->j.version);
    FAULT(in, MP_AT_EXTRACTING);
    remove_new(in, 1);
    if (in_game(in, p, MP_INSTALL_BACKUP_DIR) != MP_OK || plat_fs_mkdir(p) != MP_OK || new_mod(in, p) != MP_OK || plat_fs_is_dir(p) || plat_fs_mkdir(p) != MP_OK) {
        fail(in, "cannot make the folder for the new mod");
        return;
    }
    in->file = 0;
    in->phase = PH_EXTRACT;
}

static void momi_hash_step(mp_install *in)
{
    uint8_t h[MP_SHA256_BYTES];
    uint64_t size = 0;
    int rc;
    if (!copy_some(in, &rc)) {
        if (rc != MP_OK)
            manual(in, "MOMI cannot be read");
        return;
    }
    br_sha256_out(&in->sha, h);
    rc = plat_fs_size(&in->src, &size);
    plat_fs_close(&in->src);
    if (rc != MP_OK || size != in->size || memcmp(h, in->env.momi_sha256, sizeof h) != 0) {
        manual(in, "MOMI is not the pinned file (its SHA-256 differs); it is not started");
        return;
    }
    extract_begin(in);
}

/* where a staged file goes: next to its target, on the target's drive (a rename later, never a copy across drives) */
static int target_of(const mp_install *in, const mp_bundle_file *f, char out[PLAT_PATH_MAX])
{
    if (f->kind == MP_BF_NET)
        return net_file(in, out);
    if (f->kind == MP_BF_LOADER)
        return in_game(in, out, MP_INSTALL_LOADER ".mpnew");
    if (f->kind != MP_BF_MOD || new_mod(in, out) != MP_OK)
        return MP_E_ARG;
    size_t root = strlen(out);
    if (root + strlen(f->path) >= PLAT_PATH_MAX)
        return MP_E_LIMIT;
    out[root++] = '/';
    for (const char *c = f->path + 4; *c; c++) {   /* past "mod/": every folder above the file */
        if (*c == '/') {
            out[root] = 0;
            if (plat_fs_mkdir(out) != MP_OK)
                return MP_E_IO;
        }
        out[root++] = *c;
    }
    out[root] = 0;
    return MP_OK;
}

static void backup_begin(mp_install *in);

static void extract_step(mp_install *in)
{
    mp_update *u = in->env.upd;
    char from[PLAT_PATH_MAX], to[PLAT_PATH_MAX];
    while (in->file < in->b.file_count) {
        const mp_bundle_file *f = &in->b.files[in->file];
        uint8_t h[MP_SHA256_BYTES];
        uint64_t size = 0;
        int rc;
        if (f->kind == MP_BF_NET_LINUX || f->kind == MP_BF_LOADER_LINUX) {   /* the Linux part: the shim installs it there */
            in->file++;
            continue;
        }
        if (in->src.h < 0) {
            if (pathf(from, "%s/staged-%lld/%s", u->dir, (long long)in->j.seq, f->path) != MP_OK || target_of(in, f, to) != MP_OK
                || plat_fs_open(&in->src, from, PLAT_FS_READ) != MP_OK || plat_fs_open(&in->dst, to, PLAT_FS_NEW) != MP_OK) {
                fail(in, "a staged file cannot be copied to its place");
                return;
            }
            copy_begin(in, f->size);
        }
        if (!copy_some(in, &rc)) {
            if (rc != MP_OK)
                fail(in, rc == MP_E_FORMAT ? "a staged file is shorter than the signed manifest says" : "a staged file cannot be copied to its place");
            return;
        }
        br_sha256_out(&in->sha, h);
        /* only now is the copy known to be what was signed; a run that ends before this point removes it (rollback) */
        rc = plat_fs_size(&in->src, &size) == MP_OK && size == f->size && memcmp(h, f->sha256, sizeof h) == 0 && plat_fs_sync(&in->dst) == MP_OK;
        plat_fs_close(&in->src);
        plat_fs_close(&in->dst);
        if (!rc) {
            fail(in, "a staged file is not what the signed manifest names");
            return;
        }
        in->file++;
    }
    if (in->b.dry_run) {   /* a test bundle: everything was checked, nothing is replaced, and it is not fetched again */
        remove_new(in, 1);
        (void)journal(in, ST_ROLLED_BACK);
        for (unsigned i = 0; i < MP_MAX_UPDATE_ATTEMPTS; i++)
            mp_upd_attempts_bump(u, in->j.id);
        staged_clear(in);
        status(in, "dryrun_ok", 0);
        idle(in);
        return;
    }
    if (in->b.has_loader) {
        char missing[MP_INSTALL_NAME_MAX] = "";
        long n;
        if (in_game(in, from, MP_INSTALL_LOADER ".mpnew") != MP_OK || in_game(in, to, MP_INSTALL_GAME_EXE) != MP_OK
            || (n = plat_file_read(from, in->scratch, sizeof in->scratch)) <= 0 || !mp_install_exports_ok(to, in->scratch, (size_t)n, missing, sizeof missing)) {
            IWARN(in, "the new loader does not fit the game (first function missing: %s)", missing[0] ? missing : "none read");
            fail(in, "the new loader lacks a function the game imports, or cannot be checked");
            return;
        }
    }
    FAULT(in, MP_AT_EXTRACTED);
    backup_begin(in);
}

/* MOMI writes assets.zip in place (gate A0.8): a copy first, so a MOMI that is ended half way can be undone. The copy is only
 * worth something if the file is whole: before it, every entry is summed against its CRC-32 (zipcheck.h; duty 6), the stored
 * ones of the game and the deflated ones an earlier MOMI run added. A file with an entry that cannot be summed is not copied. */
static void backup_begin(mp_install *in)
{
    char p[PLAT_PATH_MAX];
    int rc = in_game(in, p, "assets.zip");
    if (rc != MP_OK || plat_file_stamp(p, &in->assets) != MP_OK || (rc = mp_zipcheck_open(&in->zip, p, in->io, sizeof in->io)) != MP_OK) {
        if (rc == MP_E_FORMAT)
            IWARN(in, "assets.zip: %s", in->zip.why);
        fail(in, rc == MP_E_FORMAT ? "assets.zip is not a whole archive; no backup is made of it" : "assets.zip cannot be read");
        return;
    }
    in->phase = PH_ZIPCHECK;
}

static void zipcheck_step(mp_install *in)
{
    char p[PLAT_PATH_MAX];
    uint64_t size = 0;
    int rc = mp_zipcheck_step(&in->zip, in->io, sizeof in->io, MP_INSTALL_BUDGET);
    if (rc == MP_E_AGAIN)
        return;
    mp_zipcheck_close(&in->zip);
    if (rc != MP_OK) {
        if (rc == MP_E_FORMAT)
            IWARN(in, "assets.zip: %s (entry %u)", in->zip.why, in->zip.entries);
        fail(in, rc == MP_E_FORMAT ? "assets.zip is damaged; no backup is made of it" : "assets.zip cannot be read");
        return;
    }
    if (in->zip.skipped) {   /* not a full check then: no backup that only looks whole */
        IWARN(in, "assets.zip: %u of %u entries cannot be summed (encrypted, zip64 sizes, an unknown method or too long)", in->zip.skipped, in->zip.entries);
        fail(in, "assets.zip holds entries that cannot be checked; no backup is made of it");
        return;
    }
    ISAY(in, "assets.zip is whole: %u entries", in->zip.entries);
    if (in_game(in, p, "assets.zip") != MP_OK || plat_fs_open(&in->src, p, PLAT_FS_READ) != MP_OK || plat_fs_size(&in->src, &size) != MP_OK) {
        fail(in, "assets.zip cannot be read");
        return;
    }
    if (in_game(in, p, "assets.zip.mpbak.new") != MP_OK || plat_file_remove(p) != MP_OK || plat_fs_open(&in->dst, p, PLAT_FS_NEW) != MP_OK) {
        fail(in, "the backup of assets.zip cannot be written");
        return;
    }
    copy_begin(in, size);
    in->phase = PH_BACKUP;   /* backup_step compares the stamp taken before the check: file checked = file copied */
}

static void momi_begin(mp_install *in)
{
    char mod[PLAT_PATH_MAX], bak[PLAT_PATH_MAX], neu[PLAT_PATH_MAX];
    if (in_game(in, mod, "mods/Multiplayer") != MP_OK || old_mod(in, bak) != MP_OK || new_mod(in, neu) != MP_OK) {
        fail(in, "path too long");
        return;
    }
    /* a leftover that will not go must stop the run before the journal names it as THE backup (UpdateInstaller.cs) */
    if (plat_fs_remove_tree(bak) != MP_OK || exists(bak) || journal(in, ST_MOD_SWAPPING) != MP_OK) {
        fail(in, "an old mod backup could not be removed");
        return;
    }
    FAULT(in, MP_AT_MOD_SWAPPING);
    if (plat_fs_rename(mod, bak, 1) != MP_OK) {
        fail(in, "the mod folder could not be moved away");
        return;
    }
    FAULT(in, MP_AT_MOD_HALF);
    if (plat_fs_rename(neu, mod, 1) != MP_OK) {
        fail(in, "the new mod folder could not be moved in");
        return;
    }
    FAULT(in, MP_AT_MOD_SWAPPED);
    if (journal(in, ST_MOMI_RUNNING) != MP_OK) {
        fail(in, "cannot write the journal");
        return;
    }
    FAULT(in, MP_AT_MOMI_RUNNING);
    /* MOMI runs in its own folder, as Invoke-Momi starts it; mod and neu are free again */
    const char *slash = strrchr(in->env.momi_exe, '/'), *back = strrchr(in->env.momi_exe, '\\');
    if (!slash || (back && back > slash))
        slash = back;
    if (!slash || pathf(neu, "%.*s", (int)(slash - in->env.momi_exe), in->env.momi_exe) != MP_OK || mp_upd_path_of(mod, in->env.upd, MOMI_LOG) != MP_OK
        || plat_process_start(&in->momi, in->env.momi_exe, NULL, neu, mod) != MP_OK) {
        fail(in, "MOMI could not be started");
        return;
    }
    in->momi_since = plat_mono_ms();
    in->phase = PH_MOMI;
    FAULT(in, MP_AT_MOMI_STARTED);
}

static void backup_step(mp_install *in)
{
    char from[PLAT_PATH_MAX], to[PLAT_PATH_MAX];
    plat_stamp now;
    int rc;
    if (!copy_some(in, &rc)) {
        if (rc != MP_OK)
            fail(in, "the backup of assets.zip cannot be written");
        return;
    }
    /* flushed before the journal can say momi_running (A0.8, duty 5); the copy is of one state of the file, not of two */
    rc = plat_fs_sync(&in->dst);
    plat_fs_close(&in->src);
    plat_fs_close(&in->dst);
    if (rc != MP_OK || in_game(in, from, "assets.zip") != MP_OK || plat_file_stamp(from, &now) != MP_OK || now.size != in->assets.size
        || now.mtime_ns != in->assets.mtime_ns || now.id != in->assets.id) {
        fail(in, "assets.zip changed while it was copied");
        return;
    }
    FAULT(in, MP_AT_BACKUP_COPIED);
    if (in_game(in, from, "assets.zip.mpbak.new") != MP_OK || in_game(in, to, "assets.zip.mpbak") != MP_OK || plat_fs_rename(from, to, 1) != MP_OK) {
        fail(in, "the backup of assets.zip cannot be put in place");
        return;
    }
    FAULT(in, MP_AT_BACKUP);
    momi_begin(in);
}

static void momi_step(mp_install *in)
{
    char a[PLAT_PATH_MAX], b[PLAT_PATH_MAX];
    uint32_t code = 0, limit = in->env.momi_limit_ms ? in->env.momi_limit_ms : MP_INSTALL_MOMI_LIMIT_MS;
    long n;
    int r = plat_process_poll(&in->momi, &code);
    if (r == 0) {
        if (plat_mono_ms() - in->momi_since > limit)
            fail(in, "MOMI ran longer than its time limit");
        return;
    }
    /* the exit code says nothing: MOMI waits for a key at the end and stops with an error when there is no keyboard */
    const char *problem = r != 1 || mp_upd_path_of(a, in->env.upd, MOMI_LOG) != MP_OK || (n = plat_file_read(a, in->scratch, sizeof in->scratch)) < 0
                              ? "MOMI's output cannot be read" : mp_install_momi_log_problem((const char *)in->scratch, (size_t)n, in->env.game_dir);
    if (!problem && (in_game(in, b, "assets.zip") != MP_OK || stamp_text(b, in->j.assets) != MP_OK))
        problem = "assets.zip cannot be read";
    if (problem || journal(in, ST_MOMI_DONE) != MP_OK) {
        fail(in, problem ? problem : "cannot write the journal");
        return;
    }
    FAULT(in, MP_AT_MOMI_DONE);
    if (in->j.has_loader) {
        /* the loaded DLL can be renamed, not replaced: it stays loaded under its new name until the game ends ("Dynamic-Link
         * Library Updates", learn.microsoft.com). Between the two renames there is no steam_api64.dll: see README, open points. */
        if (in_game(in, a, MP_INSTALL_LOADER) != MP_OK || in_game(in, b, MP_INSTALL_LOADER ".mpold") != MP_OK || plat_file_remove(b) != MP_OK
            || journal(in, ST_LOADER_SWAPPING) != MP_OK) {
            fail(in, "the old loader of an earlier update is in the way");
            return;
        }
        FAULT(in, MP_AT_LOADER_SWAPPING);
        if (plat_fs_rename(a, b, 1) != MP_OK) {
            fail(in, "the loader could not be renamed");
            return;
        }
        FAULT(in, MP_AT_LOADER_HALF);
        if (in_game(in, b, MP_INSTALL_LOADER ".mpnew") != MP_OK || plat_fs_rename(b, a, 1) != MP_OK) {
            fail(in, "the new loader could not be moved in");
            return;
        }
        FAULT(in, MP_AT_LOADER_SWAPPED);
    }
    if (in->j.has_net) {   /* the file lies there since "extracting"; the loader loads only what net\current names */
        n = snprintf(b, sizeof b, "%s\n", in->j.version);
        if (journal(in, ST_NET_SWITCHING) != MP_OK) {
            fail(in, "cannot write the journal");
            return;
        }
        FAULT(in, MP_AT_NET_SWITCHING);
        if (pathf(a, "%s/current", in->env.net_dir) != MP_OK || plat_file_write_atomic(a, b, (size_t)n, 1) != MP_OK) {
            fail(in, "net\\current could not be written");
            return;
        }
        FAULT(in, MP_AT_NET_SWITCHED);
    }
    if (journal(in, ST_DONE) != MP_OK) {
        fail(in, "cannot write the journal");
        return;
    }
    FAULT(in, MP_AT_DONE);
    finish(in);
}

/* ---------- interface ---------- */

int mp_install_init(mp_install *in, const mp_install_env *env)
{
    if (!in || !env || !env->upd || !env->game_dir || !env->net_dir || !env->momi_exe || !env->momi_sha256)
        return MP_E_ARG;
    if (strlen(env->game_dir) > MP_UPDATE_DIR_MAX || strlen(env->net_dir) > MP_UPDATE_DIR_MAX || strlen(env->momi_exe) >= PLAT_PATH_MAX)
        return MP_E_LIMIT;
    memset(in, 0, sizeof *in);
    in->env = *env;
    in->src.h = in->dst.h = in->zip.f.h = -1;
    int have = journal_load(in);
    if (have < 0) {   /* no rollback is possible without it and no new run is safe over an unknown state */
        memset(&in->j, 0, sizeof in->j);
        in->tried = 1;
        IWARN(in, "install.json cannot be read: nothing is installed until setup has run");
    } else if (have && in->j.step == ST_DONE) {
        if (env->upd->staged_seq == in->j.seq)   /* committed, but the game ended before the rest was done */
            finish(in);
    } else if (have && in->j.step != ST_ROLLED_BACK) {
        in->why = "the game ended during the install";
        in->orphan = in->j.step >= ST_MOMI_RUNNING;
        in->orphan_since = plat_mono_ms();
        in->phase = PH_ROLLBACK;
    }
    return MP_OK;
}

void mp_install_tick(mp_install *in)
{
    switch (in->phase) {
    case PH_IDLE:
        if (!in->tried && in->env.upd->staged_seq != 0 && !mp_update_downloading(in->env.upd))
            begin(in);
        break;
    case PH_MOMI_HASH: momi_hash_step(in); break;
    case PH_EXTRACT: extract_step(in); break;
    case PH_ZIPCHECK: zipcheck_step(in); break;
    case PH_BACKUP: backup_step(in); break;
    case PH_MOMI: momi_step(in); break;
    case PH_ROLLBACK: rollback(in); break;
    default: break;
    }
}

int mp_install_busy(const mp_install *in) { return in->phase != PH_IDLE; }

int mp_install_undo(mp_install *in)
{
    if (!in || in->phase != PH_IDLE || in->j.step != ST_DONE)
        return MP_E_STATE;
    in->undo = 1;
    in->why = "two starts after the install ended early";
    in->orphan = 0;
    in->phase = PH_ROLLBACK;
    return MP_OK;
}
