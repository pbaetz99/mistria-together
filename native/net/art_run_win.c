/* The pictures run of the Windows helper: see art_run.h. */
#include "art_run.h"
#include "crypto.h"
#include "mp_err.h"
#include "plat.h"
#include "plat_fs.h"
#include "win/winapi.h"
#include <stdio.h>
#include <string.h>

#define LOG_NAME "art-momi-log.txt"
#define ART_MOD_DIR "mods/" MP_ART_MOD

static int path_in(char *out, const char *dir, const char *rel)
{
    return snprintf(out, PLAT_PATH_MAX, "%s/%s", dir, rel) < (int)PLAT_PATH_MAX;
}
static int exists(const char *p) { plat_stamp s; return plat_file_stamp(p, &s) == MP_OK; }

static void remove_mod(const char *game_dir)
{
    char d[PLAT_PATH_MAX], t[PLAT_PATH_MAX + 8];
    if (!path_in(d, game_dir, ART_MOD_DIR))
        return;
    (void)plat_fs_remove_tree(d);
    snprintf(t, sizeof t, "%s.new", d);
    (void)plat_fs_remove_tree(t);
    snprintf(t, sizeof t, "%s.old", d);
    (void)plat_fs_remove_tree(t);
}

/* 1 when the file at path hashes to want */
static int pinned(const char *path, const uint8_t *want, uint8_t *io, size_t cap)
{
    plat_fh f;
    uint64_t size, off = 0;
    br_sha256_context c;
    uint8_t h[MP_SHA256_BYTES];
    if (plat_fs_open(&f, path, PLAT_FS_READ) != MP_OK)
        return 0;
    int ok = plat_fs_size(&f, &size) == MP_OK;
    br_sha256_init(&c);
    while (ok && off < size) {
        size_t n = size - off < cap ? (size_t)(size - off) : cap;
        ok = plat_fs_pread(&f, off, io, n) == MP_OK;
        br_sha256_update(&c, io, n);
        off += n;
    }
    plat_fs_close(&f);
    br_sha256_out(&c, h);
    return ok && memcmp(h, want, sizeof h) == 0;
}

#define BAK_NAME "assets.zip.artbak"

/* MOMI rewrites assets.zip in place, so a run that is cut leaves half a file. Before it the helper keeps a copy next to it; the copy
 * counts only when whole (written as .new, renamed): the loader puts it back at the next game start while art_rx.running is there. */
static int backup_assets(const mp_art_env *e, uint64_t end, uint8_t *io, size_t cap)
{
    char live[PLAT_PATH_MAX], tmp[PLAT_PATH_MAX], bak[PLAT_PATH_MAX];
    plat_fh s, d;
    uint64_t size, room, off = 0;
    if (!path_in(live, e->game_dir, "assets.zip") || !path_in(bak, e->game_dir, BAK_NAME) || !path_in(tmp, e->game_dir, BAK_NAME ".new"))
        return MP_E_LIMIT;
    if (!exists(live))
        return MP_OK;   /* nothing for MOMI to cut */
    if (plat_file_remove(tmp) != MP_OK || plat_fs_open(&s, live, PLAT_FS_READ) != MP_OK)
        return MP_E_IO;
    int r = plat_fs_size(&s, &size) == MP_OK ? MP_OK : MP_E_IO;
    if (r == MP_OK && (plat_fs_free(e->game_dir, &room) != MP_OK || room < size + (16u << 20)))
        r = MP_E_FULL;
    if (r == MP_OK && plat_fs_open(&d, tmp, PLAT_FS_NEW) != MP_OK)
        r = MP_E_IO;
    else if (r == MP_OK) {
        while (r == MP_OK && off < size) {
            size_t n = size - off < cap ? (size_t)(size - off) : cap;
            r = plat_mono_ms() >= end ? MP_E_TIMEOUT : plat_fs_pread(&s, off, io, n) == MP_OK && plat_fs_pwrite(&d, off, io, n) == MP_OK ? MP_OK : MP_E_IO;
            off += n;
        }
        if (r == MP_OK && plat_fs_sync(&d) != MP_OK)
            r = MP_E_IO;
        plat_fs_close(&d);
    }
    plat_fs_close(&s);
    if (r == MP_OK && plat_fs_rename(tmp, bak, 1) != MP_OK)
        r = MP_E_IO;
    if (r != MP_OK)
        (void)plat_file_remove(tmp);
    return r;
}

/* the backup over assets.zip (one rename: the file is the old one or what MOMI left, never a mix); MP_OK also when there is none */
static int restore_assets(const mp_art_env *e)
{
    char live[PLAT_PATH_MAX], bak[PLAT_PATH_MAX];
    if (!path_in(live, e->game_dir, "assets.zip") || !path_in(bak, e->game_dir, BAK_NAME))
        return MP_E_LIMIT;
    if (!exists(bak))
        return MP_OK;
    return plat_fs_rename(bak, live, 1) == MP_OK ? MP_OK : MP_E_IO;
}

static const char MOMI_LATE[] = "MOMI ran longer than its time limit", MOMI_NO_TIME[] = "no time is left for MOMI";

/* MOMI once, as install_win.c starts it (its own folder, output to a log, never waited for beyond end): NULL when its output says
 * the mod was built in, else why not (MOMI_LATE or MOMI_NO_TIME: the time of both runs together is used up) */
static const char *momi_once(const mp_art_env *e, uint64_t end, uint8_t *scratch, size_t cap)
{
    char log[PLAT_PATH_MAX], cwd[PLAT_PATH_MAX], upd[PLAT_PATH_MAX];
    plat_proc p = { 0 };
    uint32_t code = 0;
    const char *slash = strrchr(e->momi_exe, '/'), *back = strrchr(e->momi_exe, '\\');
    if (back > slash)
        slash = back;
    if (!slash || (size_t)(slash - e->momi_exe) >= sizeof cwd || !path_in(upd, e->data_dir, "update") || !path_in(log, upd, LOG_NAME))
        return "no place for MOMI's output";
    snprintf(cwd, sizeof cwd, "%.*s", (int)(slash - e->momi_exe), e->momi_exe);
    if (plat_mono_ms() + (e->momi_limit_ms ? e->momi_limit_ms : MP_INSTALL_MOMI_LIMIT_MS) / 4 > end)   /* a run that would be ended almost at once only cuts assets.zip */
        return MOMI_NO_TIME;
    if (plat_process_start(&p, e->momi_exe, NULL, cwd, log) != MP_OK)
        return "MOMI could not be started";
    int r;
    while ((r = plat_process_poll(&p, &code)) == 0 && plat_mono_ms() < end)
        Sleep(20);
    if (r != 1) {
        plat_process_kill(&p);
        for (int i = 0; i < 100 && plat_process_poll(&p, &code) == 0; i++)
            Sleep(20);
        return MOMI_LATE;
    }
    long n = plat_file_read(log, scratch, cap - 1);   /* the exit code says nothing: MOMI ends with an error when it has no keyboard */
    if (n < 0)
        return "MOMI's output cannot be read";
    scratch[n] = 0;
    return mp_install_momi_log_problem((const char *)scratch, (size_t)n, e->game_dir);
}

int mp_art_run(const mp_art_env *e)
{
    char zip[PLAT_PATH_MAX], shaf[PLAT_PATH_MAX], built[PLAT_PATH_MAX], running[PLAT_PATH_MAX], setup[PLAT_PATH_MAX], upd[PLAT_PATH_MAX];
    char staged[PLAT_PATH_MAX], cut_up[PLAT_PATH_MAX], looks[PLAT_PATH_MAX], dest[PLAT_PATH_MAX], sha[80];
    if (!e || !e->data_dir || !e->game_dir || !e->sprites || !e->momi_exe || !e->momi_sha256)
        return MP_E_ARG;
    if (!path_in(zip, e->data_dir, "art_rx.zip") || !path_in(shaf, e->data_dir, "art_rx.sha") || !path_in(built, e->data_dir, "art_rx.built")
        || !path_in(running, e->data_dir, "art_rx.running") || !path_in(setup, e->data_dir, "art_rx.setup") || !path_in(upd, e->data_dir, "update")
        || !path_in(staged, upd, "staged.json") || !path_in(cut_up, upd, "installing") || !path_in(looks, e->game_dir, "mods/Multiplayer/gml/MpLooks.gml")
        || !path_in(dest, e->game_dir, ART_MOD_DIR))
        return MP_E_LIMIT;
    if (exists(staged) || exists(cut_up)) {   /* an update's own MOMI runs follow: the set waits for the next game end */
        mp_logf(e->log, MP_LOG_INFO, "[ART] an update has the floor: the partner's set waits");
        return MP_E_STATE;
    }
    int cut = exists(running);
    long n = plat_file_read(shaf, sha, sizeof sha - 1);
    int have = exists(zip) && n > 0 && n < 70;
    if (!cut && !have)
        return MP_OK;
    sha[have ? n : 0] = 0;
    if (have && !cut) {   /* the set this run tried last time (the loader starts the helper only for another one; a second helper does not repeat it) */
        char old[80], first[80];
        long k = plat_file_read(built, old, sizeof old - 1);
        for (long i = 0; i < k; i++)
            if (old[i] == '\n' || old[i] == '\r') { k = i; break; }
        snprintf(first, sizeof first, "%s", sha);
        for (char *c = first; *c; c++)
            if (*c == '\n' || *c == '\r') { *c = 0; break; }
        if (k > 0 && (size_t)k == strlen(first) && memcmp(old, first, (size_t)k) == 0)
            return MP_OK;
    }
    if (have && plat_file_write_atomic(built, sha, (size_t)n, 0) != MP_OK)   /* first: a set that breaks the build is tried once */
        return MP_E_IO;
    if (!exists(looks)) {   /* the mod is older than AP-38: it says so itself (MpLooks.gml), the setup builds the set in */
        (void)plat_file_write_atomic(setup, "1", 1, 0);
        (void)plat_file_remove(running);
        mp_logf(e->log, MP_LOG_INFO, "[ART] the mod is too old for the partner's pictures: run the setup once more");
        return MP_OK;
    }
    if (exists(e->sprites)) {   /* hers and the partner's are built together by the setup (art_build.py) */
        (void)plat_file_remove(running);
        mp_logf(e->log, MP_LOG_INFO, "[ART] you have your own pictures: the setup builds them together with the partner's");
        return MP_OK;
    }
    /* one limit for the build of the set, the copy and both MOMI runs: a game started meanwhile waits for this helper no longer than the loader's wait */
    uint64_t end = plat_mono_ms() + (e->momi_limit_ms ? e->momi_limit_ms : MP_INSTALL_MOMI_LIMIT_MS);
    uint8_t *scratch = plat_mem_take(MP_INSTALL_SCRATCH);
    if (!scratch)
        return MP_E_FULL;
    if (plat_file_write_atomic(running, "1", 1, 0) != MP_OK)
        return MP_E_IO;
    if (cut && restore_assets(e) != MP_OK) {   /* the loader does this at a game start; a helper that finds the backup still there does it first */
        mp_logf(e->log, MP_LOG_WARN, "[ART] the backup of assets.zip cannot be put back: not started; run the setup");
        return MP_E_IO;
    }
    int need_momi = 1;
    if (cut || !have) {   /* a cut run: MOMI writes the game again, without the mod, from its backup */
        remove_mod(e->game_dir);
    } else {
        mp_art_report rep;
        int rc = mp_art_build_received(zip, e->game_dir, dest, e->log, &rep);
        if (rc == MP_E_FORMAT)
            need_momi = 0;   /* refused whole: nothing was written, the game keeps what it has */
        else if (rc != MP_OK)
            remove_mod(e->game_dir);
        mp_logf(e->log, MP_LOG_INFO, "[ART] the partner's set: %s, %u built, %u left out", mp_err_name(rc), rep.built, rep.left_out);
    }
    int r = MP_OK;
    if (need_momi) {
        if (!pinned(e->momi_exe, e->momi_sha256, scratch, MP_INSTALL_SCRATCH)) {
            mp_logf(e->log, MP_LOG_WARN, "[ART] MOMI is not the pinned file: not started; the pictures come with the next setup");
            (void)plat_file_remove(running);
            return MP_E_STATE;
        }
        int b = backup_assets(e, end, scratch, MP_INSTALL_SCRATCH);
        if (b != MP_OK) {   /* no backup, no MOMI: a cut run could not be put right */
            mp_logf(e->log, MP_LOG_WARN, "[ART] no backup of assets.zip (%s): MOMI not started; the pictures come with the next setup", mp_err_name(b));
            (void)plat_file_remove(running);
            return b;
        }
        const char *why = momi_once(e, end, scratch, MP_INSTALL_SCRATCH);
        if (why && why != MOMI_LATE && why != MOMI_NO_TIME && exists(dest)) {   /* MOMI fails a whole install on one broken mod: once more without ours */
            mp_logf(e->log, MP_LOG_WARN, "[ART] MOMI failed with the pictures (%s); once more without them", why);
            remove_mod(e->game_dir);
            why = momi_once(e, end, scratch, MP_INSTALL_SCRATCH);
        }
        if (why == MOMI_LATE || why == MOMI_NO_TIME) {   /* assets.zip may be half: art_rx.running and the backup stay for the repair */
            mp_logf(e->log, MP_LOG_WARN, "[ART] MOMI: %s: assets.zip is put back at the next game start", why);
            return MP_E_TIMEOUT;
        }
        if (why) {
            mp_logf(e->log, MP_LOG_WARN, "[ART] MOMI: %s: run the setup", why);
            r = restore_assets(e) == MP_OK ? MP_E_FORMAT : MP_E_IO;   /* MOMI has ended: the game as it was, not what it left */
        } else {
            char bak[PLAT_PATH_MAX];
            if (path_in(bak, e->game_dir, BAK_NAME))
                (void)plat_file_remove(bak);
            mp_logf(e->log, MP_LOG_INFO, "[ART] the game is built again");
        }
    }
    (void)plat_file_remove(running);
    return r;
}
