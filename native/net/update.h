/* Update of the net part from GitHub (plan AP-23, U-1 to U-3): at the start and every 15 minutes while the game runs (AP-53),
 * in the background, the signed head of the channel's bundle (offer.mmph) is fetched; when it is a newer bundle of the same
 * channel, the bundle (bundle.mmpu) follows, is checked, unpacked into a staging folder and said in mp_update.json. Port of
 * GitHubUpdates.cs with the native bundle format (bundle.h). The update from partner to partner is gone (U-3): nothing here
 * talks to the session. Installing a staged bundle (MOMI, the mod folder, the loader, the net DLL) is not here: it is the
 * install step, which reads staged.json and staged-<seq>.
 *
 * Channels (U-1): "stable" fetches releases/latest/download/, "beta" the fixed pre-release releases/download/beta-channel/. A
 * bundle is taken only when its signed channel is the one asked for, its seq beats what is installed in that channel, and its
 * version is newer than the build that runs (the first install by script writes no installed.json). One key for both channels.
 *
 * Threads: the downloads run on a thread of their own (blocking HTTPS, https.h), one per check, never two at once. While it
 * runs it owns everything in mp_update but env, fx_done and hold; the net thread only looks at fx_done (atomic) in mp_update_tick.
 * Afterwards the net thread checks and unpacks the file at MP_UPDATE_SCAN_BUDGET bytes per tick, as before. mp_update is about
 * 270 KB: the owner allocates it once (plat_mem_take, one start per process), never on a stack. No malloc, no recursion.
 *
 * Files under env.dir (the "update" folder next to mp_status.json):
 *   incoming/offer.part      the head while it is fetched and looked at
 *   incoming/<id>.part       the bundle while it is fetched and unpacked (id: SHA-256 of the signed head)
 *   staged-<seq>.tmp/        unpacking in progress; removed when anything fails and at init
 *   staged-<seq>/            a verified, unpacked bundle: mod/, net/mpnet.dll, loader/steam_api64.dll as the bundle had them, and
 *                            _bundle.head (signed manifest: the install step checks signature and file hashes again)
 *   staged.json              {id, seq, version, channel, format, abi, dry_run, net, loader, files}: which staged-<seq> is current
 *   installed.json           written by the install step; "seq" and "channel" are read here (downgrade protection per channel)
 *   attempts.txt             "<id> <failed tries>" per line, the last 16 ids
 * and env.status_path (mp_update.json) for the mod, written atomically and only when its content changes. */
#ifndef MP_UPDATE_H
#define MP_UPDATE_H
#include "bundle.h"
#include "codec.h"   /* MP_UPD_ID_HEX */
#include "mp_log.h"
#include "plat_fs.h"

#define MP_UPDATE_DIR_MAX          600u              /* longest env.dir; the longest name below it fits PLAT_PATH_MAX */
#define MP_UPDATE_DIR_WIN_MAX      170u              /* Windows: plat_file_* take no "\\?\" prefix, 170 + 79 below it + "\*" stays under 260 */
#define MP_UPDATE_SCAN_BUDGET      (256u * 1024u)    /* bytes hashed and written per tick */
#define MP_UPDATE_START_DELAY_MS   20000u            /* after the net part started: the game's own start comes first */
#define MP_UPDATE_RECHECK_MS       (15u * 60u * 1000u) /* AP-53: the next check while the game runs (4 small requests an hour) */
#define MP_UPDATE_BACKOFF_MAX_MS   (4u * MP_UPDATE_RECHECK_MS) /* GitHub not reached: 2x, 4x the interval, never longer */
#define MP_UPDATE_DISK_MARGIN      (200ull << 20)    /* what a download must leave free on the disk, besides its own needs */
#define MP_UPDATE_ATTEMPT_ROWS     16u               /* ids remembered in attempts.txt */
#define MP_UPDATE_STATUS_MAX       512u
#define MP_UPDATE_URL_MAX          200u              /* env.base_url */
#define MP_UPDATE_HEAD_FILE        "_bundle.head"    /* in staged-<seq>/: magic, manifest and signature of the bundle, as it came */
#define MP_UPDATE_OFFER_ASSET      "offer.mmph"      /* GitHubUpdates.OfferAsset: the signed head of the bundle */
#define MP_UPDATE_BUNDLE_ASSET     "bundle.mmpu"
#define MP_UPDATE_BASE_STABLE      "https://github.com/pbaetz99/mistria-together/releases/latest/download/"
#define MP_UPDATE_BASE_BETA        "https://github.com/pbaetz99/mistria-together/releases/download/beta-channel/"

/* GET url into the file at path, at most max bytes (exactly max when exact): mp_https_get's contract (https.h). Called on the
 * update thread only; it ends early once *cancel is 1 (mp_update_cancel). */
typedef int (*mp_update_fetch_fn)(void *ctx, const char *url, const char *path, uint64_t max, int exact,
                                  void (*progress)(void *pctx, uint64_t done), void *pctx, const int *cancel);

typedef struct mp_update_env {
    const char *dir;                 /* the update folder; it is created (one level) when missing; at most MP_UPDATE_DIR_MAX chars */
    const char *status_path;         /* mp_update.json */
    const char *channel;             /* "stable" or "beta": the only channel whose bundles are taken (anything else: MP_E_ARG) */
    const char *base_url;            /* the channel's release download folder, ending in '/'; NULL: MP_UPDATE_BASE_<channel> */
    const char *running_version;     /* version of the build that runs: a bundle must be newer (mp_update_ver_newer); NULL: no check */
    int64_t min_seq;                 /* seq of the build that is running in this channel, 0 = none known; no bundle at or below it */
    const uint8_t *pub;              /* the update key (32 bytes), NULL: none built in, nothing is fetched */
    mp_update_fetch_fn fetch;        /* NULL: nothing is fetched */
    uint64_t (*mono_ms)(void *ctx);
    int (*free_bytes)(void *ctx, const char *path, uint64_t *out);   /* may be NULL: plat_fs_free */
    void *ctx;                       /* for fetch, mono_ms and free_bytes */
    const mp_log *log;               /* may be NULL */
} mp_update_env;

enum { MP_UPD_IDLE = 0, MP_UPD_FETCH, MP_UPD_VERIFY, MP_UPD_DONE };

typedef struct mp_update_dl {          /* the bundle being fetched and unpacked */
    char id[MP_UPD_ID_HEX + 1];        /* SHA-256 of the signed head: the same head is the same bundle (the manifest names every file's hash) */
    int64_t seq, size;
    char version[65];
    plat_fh part;
    char tmp_path[PLAT_PATH_MAX];      /* staged-<seq>.tmp while unpacking */
} mp_update_dl;

typedef struct mp_update_ext {         /* the unpacking and what follows it */
    plat_fh fh;                        /* the file being written */
    uint64_t off;
    char dir_synced[PLAT_PATH_MAX];    /* the folder synced last: files come in order, so most share it with the one before */
    uint32_t sync_idx;                 /* the durability pass: files made safe so far */
    int scanned;                       /* 1 when the scan is done */
} mp_update_ext;

typedef struct mp_update {
    mp_update_env env;
    char dir[MP_UPDATE_DIR_MAX + 1];
    char channel[8];
    char base[MP_UPDATE_URL_MAX + 1];
    uint64_t started_at;
    int phase;                          /* MP_UPD_*: one fetch per mp_update_init, then DONE */
    int fx_done;                        /* set by the update thread when it is finished (atomic); read by mp_update_tick */
    int fx_result;                      /* MP_OK: a bundle lies in dl.part and goes to unpacking; anything else: nothing to do */
    int cancel;                         /* 1 (atomic): the net part stops, the update thread ends its download */
    uint64_t next_at;                   /* AP-53: when the next check starts (UINT64_MAX: never, updates are off) */
    int errors;                         /* checks in a row that did not reach GitHub: the backoff */
    int hold;                           /* 1 while a world copy is in transfer: no check starts, no unpacking (mp_update_hold) */
    int stop;                           /* (atomic) the fetch's cancel flag: bit 1 a world copy (hold), bit 2 cancel, bit 4 updates off */
    int off;                            /* "Automatic updates" (mp_update_off): 0 on, 1 off and still clearing up, 2 off */
    int held;                           /* the running fetch was cut by a world copy: it comes again without backoff */
    int cuts;                           /* such cuts in this run: only the first one tries again at once */
    char fail_id[MP_UPD_ID_HEX + 1];    /* the head of a bundle that failed after its whole download: not again in this run */
    /* what is staged (staged.json and its folder) */
    char staged_id[MP_UPD_ID_HEX + 1];
    int64_t staged_seq;
    int staged_rest;                    /* 1: this version already runs, only the end of its install is missing (staged_load) */
    char staged_version[65];            /* for mp_update.json: "staged" is said again after a failed later download */
    mp_update_dl dl;
    mp_update_ext ext;
    /* mp_update.json */
    char last_status[MP_UPDATE_STATUS_MAX];
    int last_progress;
    uint64_t last_progress_at;
    int has_progress;
    mp_bundle b;                        /* the update thread's while it runs, then the unpacking's */
    uint8_t head[MP_BUNDLE_HEAD_MAX];
} mp_update;

/* The public half of the one signing key of both channels: relay/MistriaTogether.Relay/Update/update-public.key, decoded
 * (make check-update-key compares the two). */
extern const uint8_t mp_update_key[32];

/* Sets everything up: creates env.dir, removes unfinished unpacking and stray temporary files, reads staged.json (a staged
 * folder without it, or of another channel, is not staged). MP_OK, MP_E_ARG, MP_E_LIMIT (path too long), MP_E_IO. */
int mp_update_init(mp_update *u, const mp_update_env *env);
/* The clock tick of the net thread: starts a check MP_UPDATE_START_DELAY_MS after the start and then every
 * MP_UPDATE_RECHECK_MS (longer after failures, up to MP_UPDATE_BACKOFF_MAX_MS), then unpacks what it fetched. */
void mp_update_tick(mp_update *u);
/* AP-53: 1 while a world copy is in transfer (the session, every tick): no check starts and no unpacking runs meanwhile; a
 * download under way is cut and starts again after the copy. Net thread. */
void mp_update_hold(mp_update *u, int hold);
/* The menu's switch "Automatic updates", said again every second. off: no check starts, a download is cut, and what is staged is
 * withdrawn, so that the next start installs nothing (staged.json goes first: it is what the loaders look at). Off to on: the next
 * check comes at once. Net thread. */
void mp_update_off(mp_update *u, int off);
/* 1 when <mp_dir>/updates_want (written by the mod's menu) says "off" (blanks around it do not matter); no such file, an
 * empty or a damaged one: 0, updates are on. mt_updates_enabled in MpMenu.gml has the same rule. */
int mp_update_off_wanted(const char *mp_dir);
/* 1 while a bundle is being fetched or unpacked. */
int mp_update_downloading(const mp_update *u);
/* The net part stops: the update thread ends its download (at the next piece, or the stall time at most). Any thread. */
void mp_update_cancel(mp_update *u);
/* 1 while the update thread runs (mpnet_stop waits for it a while). Any thread. */
int mp_update_fetching(const mp_update *u);
/* Highest seq of this channel that is installed, staged or the running build's (env.min_seq): what a bundle has to beat. */
int64_t mp_update_have_seq(const mp_update *u);
/* 1 when version a is newer than b, as the mod's mt_ver_newer compares them (the digits of each dot part; a leading 1 is the
 * 1.0 line, after 5.5); else 0. */
int mp_update_ver_newer(const char *a, const char *b);

#endif
