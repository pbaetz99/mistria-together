/* Install step for Windows (plan 5.4, AP17, S20): builds a staged bundle (update.h) in while the game runs, effective at the
 * next start. Port of the journal idea of UpdateInstaller.cs without the relay exe. One thread calls everything (the net
 * thread); a tick does at most MP_INSTALL_BUDGET bytes of copying or hashing and never waits for MOMI.
 *
 * What a run does; the steps that change the game (from mod_swapping on) are written to the journal (update/install.json)
 * before they do, what comes before leaves only files of its own that the rollback removes:
 *   checks        signature of staged-<seq>/_bundle.head, seq, abi, the MOMI exe against its pinned SHA-256, free disk, failed
 *                 tries (MP_MAX_UPDATE_ATTEMPTS per bundle id, then never again: the hand way). Nothing is touched before they pass.
 *   extracting    every staged file is copied next to its target and hashed while it is copied; a file that does not match the
 *                 signed manifest ends the run (invariant: nothing from staged is used that was not verified). A new loader's
 *                 exports are checked against what FieldsOfMistria.exe imports from steam_api64.dll before anything is swapped.
 *   backup        (under the journal step extracting) assets.zip is checked as a whole archive, every entry against its
 *                 CRC-32 (zipcheck.h), then copied to assets.zip.mpbak (MOMI writes assets.zip in place, gate A0.8), flushed
 *                 before the journal says momi_running; never over a backup that an unfinished run still needs.
 *   mod_swapping  mods\Multiplayer goes to momi-mp-backup\Multiplayer.bak-<seq> (kept), the new folder takes its place.
 *   momi_running  MOMI runs as a child; the tick polls it, MP_INSTALL_MOMI_LIMIT_MS at most; success as Test-MomiLog
 *                 (tools/windows/Common.ps1) sees it. MOMI is never downloaded here.
 *   loader_swapping  steam_api64.dll (loaded) is renamed to steam_api64.dll.mpold, the new one takes its name.
 *   net_switching the new net part lies as net\mpnet-<version>.dll, net\current names it.
 *   done          the commit point. installed.json, staged.json and the leftovers follow and are repeated at the next start.
 * Anything that fails, and a journal found unfinished at init (the game ended during the run), is rolled back from the journal
 * (net\current, assets.zip, the mod folder, the loader last): after the rollback the state is the old one or the new one, never
 * a mix, except that assets.zip stays as it is when a Steam update replaced it since the backup was made (the backup is of the old
 * build): judged by assets.zip itself once MOMI is done, by FieldsOfMistria.exe before that; a journal of an older loader by the exe
 * being newer than the journal. A file that cannot be looked at (the exe missing) is no answer: the rollback waits for the next start. Between a hard end and that rollback the folder is mixed and the game starts with it: README, "Blocker for S17".
 * A rollback costs the bundle one try.
 *
 * mp_install is about 1.3 MB: the owner allocates it once, never on a stack. No malloc, no recursion, no global state.
 * Not part of mpnet.dll until S17 hooks it in (Makefile WINSTALL): only the test programs link it. */
#ifndef MP_INSTALL_H
#define MP_INSTALL_H
#include "update.h"
#include "zipcheck.h"

#define MP_INSTALL_MOMI_LIMIT_MS 180000u            /* plan 5.4 (an estimate): a MOMI that runs longer is ended and rolled back */
#define MP_INSTALL_BUDGET        (4u << 20)         /* bytes copied or hashed per tick */
#define MP_INSTALL_IO            (128u * 1024u)
#define MP_INSTALL_SCRATCH       (1u << 20)         /* the bundle head, the MOMI log, the new loader for the export check */
#define MP_INSTALL_GAME_EXE      "FieldsOfMistria.exe"
#define MP_INSTALL_EXE_STAMP     64u                /* text of the exe's size.mtime.id in the journal */
#define MP_INSTALL_LOADER        "steam_api64.dll"
#define MP_INSTALL_NAME_MAX      256u               /* an import or export name with its end; longer ones are refused */
#define MP_INSTALL_BACKUP_DIR    "momi-mp-backup"   /* as UpdateInstaller.BackupDir: not in mods\, MOMI reads every folder there */

/* SHA-256 of ModsOfMistriaInstaller-cli.exe, our modified build 0.18.0-mt.1 (not the official v0.18.0), the same value as $MomiSha256 in tools/windows/Common.ps1 (make check-momi-pin) */
extern const uint8_t mp_install_momi_sha256[MP_SHA256_BYTES];

/* where env.fault is called (tests end the process there): after the journal write of a step, or between the two halves of one */
enum {
    MP_AT_EXTRACTING = 1, MP_AT_EXTRACTED, MP_AT_BACKUP_COPIED, MP_AT_BACKUP, MP_AT_MOD_SWAPPING, MP_AT_MOD_HALF, MP_AT_MOD_SWAPPED,
    MP_AT_MOMI_RUNNING, MP_AT_MOMI_STARTED, MP_AT_MOMI_DONE, MP_AT_LOADER_SWAPPING, MP_AT_LOADER_HALF, MP_AT_LOADER_SWAPPED,
    MP_AT_NET_SWITCHING, MP_AT_NET_SWITCHED, MP_AT_DONE, MP_AT_COUNT
};
/* the same inside a rollback, after each thing it puts back (LOADER_HALF: between the two renames of the loader) */
enum { MP_AT_RB_NET = 32, MP_AT_RB_ASSETS, MP_AT_RB_MOD, MP_AT_RB_LOADER_HALF, MP_AT_RB_LOADER, MP_AT_RB_CLEANED, MP_AT_RB_END };

typedef struct mp_install_env {
    mp_update *upd;               /* the update store: its folder, staged bundle, key (env.pub), attempts.txt, mp_update.json, log */
    const char *game_dir;         /* folder of FieldsOfMistria.exe, assets.zip, steam_api64.dll and mods\ */
    const char *net_dir;          /* %LOCALAPPDATA%\MistriaMultiplayer\net: current, mpnet-<version>.dll */
    const char *momi_exe;         /* full path of ModsOfMistriaInstaller-cli.exe, as the setup left it */
    const uint8_t *momi_sha256;   /* what that file must hash to: mp_install_momi_sha256 in the product */
    uint32_t abi;                 /* MPNET_ABI of the loader that is running */
    uint32_t momi_limit_ms;       /* 0: MP_INSTALL_MOMI_LIMIT_MS */
    void (*fault)(void *ctx, int point);   /* tests only; NULL in the product */
    void *ctx;
} mp_install_env;

typedef struct mp_install_journal {
    char id[MP_UPD_ID_HEX + 1], version[65], old_net[65];   /* old_net: what net\current said before, "" = nothing */
    char exe[MP_INSTALL_EXE_STAMP];                          /* FieldsOfMistria.exe when the run began; "" = journal of an older loader */
    char assets[MP_INSTALL_EXE_STAMP];                       /* assets.zip as MOMI left it (from ST_MOMI_DONE on); "" = not yet, or an older loader */
    int64_t seq;
    int step, has_net, has_loader;
} mp_install_journal;

typedef struct mp_install {
    mp_install_env env;
    mp_install_journal j;
    int phase;
    int tried;                    /* one run per game session: a failed one is tried again after the next start */
    uint32_t file;                /* extracting: index into b.files */
    plat_fh src, dst;
    uint64_t off, size;
    br_sha256_context sha;
    plat_stamp assets;            /* assets.zip as it was when its check began; the copy must be of the same file */
    mp_zipcheck zip;
    plat_proc momi;
    uint64_t momi_since;          /* when MOMI was started; in a rollback: when its log was last tried */
    int orphan;                   /* the run of the last game session may have left a MOMI that still runs */
    int undo;                     /* 1: the rollback undoes a finished install (mp_install_undo), not a failed run */
    uint64_t orphan_since;        /* when this session began to wait for it */
    const char *why;              /* static text: why the run failed */
    mp_bundle b;
    uint8_t io[MP_INSTALL_IO];
    uint8_t scratch[MP_INSTALL_SCRATCH];
} mp_install;

/* Reads the journal: an unfinished run is rolled back by the ticks that follow, a committed one is finished. MP_OK, MP_E_ARG,
 * MP_E_LIMIT (a path is too long). */
int mp_install_init(mp_install *in, const mp_install_env *env);
/* One round of bounded work: starts a run when a bundle is staged and nothing is being fetched, or carries one on. */
void mp_install_tick(mp_install *in);
/* 1 while MOMI runs or a run is under way (the Shutdown hook may wait a short moment for it), 0 when idle. */
int mp_install_busy(const mp_install *in);
/* LD2 (AP-23 item 3): after mp_install_init, undoes the last finished install from what it kept (Multiplayer.bak-<seq>,
 * assets.zip.mpbak, steam_api64.dll.mpold, the old net\current): the loader saw two starts after it end early. The bundle
 * is not tried again; installed.json and installed.pending go. Tick until mp_install_busy is 0. MP_OK; MP_E_STATE: the journal
 * names no finished install. Only after the game ended (the helper, install_helper_win.c). */
int mp_install_undo(mp_install *in);
/* 1 when every function that exe_path imports by name from steam_api64.dll is exported by the DLL image dll[0..n), else 0
 * (also: not a PE32+ file, an import by ordinal, no such import at all). missing gets the first name that is not there. */
int mp_install_exports_ok(const char *exe_path, const uint8_t *dll, size_t n, char *missing, size_t cap);
/* NULL when MOMI's output says the mod was built in (Test-MomiLog), else a static text saying why not. */
const char *mp_install_momi_log_problem(const char *text, size_t n, const char *game_dir);

#endif
