/* Update transfer of the net part (plan AP13, S14): fetches a partner's signed bundle in the background, checks it, unpacks it
 * into a staging folder and says so in mp_update.json; offers its own bundle to the partner. Port of UpdateTransfer.cs and
 * UpdateStore.cs with the native bundle format (bundle.h). Installing a staged bundle (MOMI, the mod folder, the loader, the
 * net DLL) is not here: it is the install step (S20, S15, S17), which reads staged.json and the staged-<seq> folder.
 *
 * Rules kept from README.md: no malloc, no recursion, every loop bounded, errors are mp_err.h codes, no global state (all of
 * it lives in mp_update, which is about 270 KB: the owner allocates it once, never on a stack). One thread calls everything
 * (the net thread): tick, on_control and on_chunk never overlap. Nothing a partner sends is trusted: the signature decides,
 * this code only bounds traffic, work per tick and disk. Work per tick is bounded by MP_UPDATE_SCAN_BUDGET bytes of hashing
 * and writing, so state packets never wait behind megabytes of update.
 *
 * Files under env.dir (the "update" folder next to mp_status.json):
 *   offer/bundle.mmpu        the bundle this side hands to its partner (placed by the packer or the install step)
 *   incoming/<id>.part       a download in progress; a whole number of pieces is kept for a resume
 *   staged-<seq>.tmp/        unpacking in progress; removed when anything fails and at init
 *   staged-<seq>/            a verified, unpacked bundle: mod/, net/mpnet.dll, loader/steam_api64.dll as the bundle had them, and
 *                            _bundle.head (signed manifest: the install step checks signature and file hashes again)
 *   staged.json              {id, seq, version, format, abi, dry_run, net, loader, files}: which staged-<seq> is current
 *   installed.json           written by the install step; only "seq" is read here (downgrade protection)
 *   attempts.txt             "<id> <failed tries>" per line, the last 16 ids; only for bundles whose whole file hashed to the id
 * and env.status_path (mp_update.json) for the mod, written atomically and only when its content changes. */
#ifndef MP_UPDATE_H
#define MP_UPDATE_H
#include "bundle.h"
#include "codec.h"
#include "mp_log.h"
#include "plat_fs.h"

#define MP_UPDATE_DIR_MAX          600u              /* longest env.dir; the longest name below it fits PLAT_PATH_MAX */
#define MP_UPDATE_DIR_WIN_MAX      170u              /* Windows: plat_file_* take no "\\?\" prefix, 170 + 79 below it + "\*" stays under 260 */
#define MP_UPDATE_SCAN_BUDGET      (256u * 1024u)    /* bytes hashed and written per tick (check of a download or of the offer) */
#define MP_UPDATE_START_DELAY_MS   15000u            /* UpdateTransfer.StartDelay: after the session started */
#define MP_UPDATE_RETRY_MS         20000u            /* UpdateTransfer.RetryAfter: no answer to a request */
#define MP_UPDATE_OFFER_CHECK_MS   5000u             /* OfferSource.CheckEvery */
#define MP_UPDATE_DISK_MARGIN      (200ull << 20)    /* what a download must leave free on the disk, besides its own needs */
#define MP_UPDATE_ATTEMPT_ROWS     16u               /* ids remembered in attempts.txt */
#define MP_UPDATE_STATUS_MAX       512u
#define MP_UPDATE_HEAD_FILE        "_bundle.head"    /* in staged-<seq>/: magic, manifest and signature of the bundle, as it came */

typedef struct mp_update_env {
    const char *dir;                 /* the update folder; it is created (one level) when missing; at most MP_UPDATE_DIR_MAX chars */
    const char *status_path;         /* mp_update.json */
    int64_t min_seq;                 /* seq of the build that is running: no bundle at or below it is taken, whatever installed.json says
                                      * (a missing or damaged file must not open the door to a downgrade); 0 = none known */
    const uint8_t *pub;              /* the update key (32 bytes), NULL: none built in, nothing is fetched or offered */
    /* sends one relay packet (kind byte included) to the partner: MP_OK sent, anything else not sent (try again later) */
    int (*send)(void *ctx, const uint8_t *pkt, size_t len);
    int (*bound)(void *ctx);         /* 1 when the session has a partner it can send to */
    int (*busy)(void *ctx);          /* 1 while a world snapshot is on its way: no update download meanwhile; may be NULL */
    uint64_t (*mono_ms)(void *ctx);
    int (*free_bytes)(void *ctx, const char *path, uint64_t *out);   /* may be NULL: plat_fs_free */
    void *ctx;
    const mp_log *log;               /* may be NULL */
} mp_update_env;

enum { MP_UPD_IDLE = 0, MP_UPD_DOWNLOAD, MP_UPD_VERIFY };

typedef struct mp_update_get_state {   /* what the receiving side knows about the download */
    int phase;
    char id[MP_UPD_ID_HEX + 1];
    int64_t seq, size;
    char version[65];
    int32_t chunks, next, win_from, win_count;
    int awaiting, header_checked, logged_percent, has_get;
    uint64_t last_get, last_activity;
    plat_fh part;
    char tmp_path[PLAT_PATH_MAX];      /* staged-<seq>.tmp while verifying */
} mp_update_dl;

typedef struct mp_update_sink_state {  /* the unpacking and what follows it */
    plat_fh fh;                        /* the file being written */
    uint64_t off;
    char dir_synced[PLAT_PATH_MAX];    /* the folder synced last: files come in order, so most share it with the one before */
    uint32_t sync_idx;                 /* the durability pass: files made safe so far */
    int scanned;                       /* 1 when the scan is done and the id held */
    int idcheck;                       /* 1: the bundle failed; the whole file is being hashed to see whether it is what its id names */
    const char *fail_why;              /* static text: why it failed */
    uint64_t idpos;
    br_sha256_context idh;
} mp_update_ext;

typedef struct mp_update {
    mp_update_env env;
    char dir[MP_UPDATE_DIR_MAX + 1];
    uint64_t connected_at;
    uint32_t said;                      /* bit per message that was logged once this session */
    uint32_t refusals;                  /* bundles that failed this session; at MP_MAX_UPDATE_ATTEMPTS no more are fetched until the next */
    /* what is staged (staged.json and its folder) */
    char staged_id[MP_UPD_ID_HEX + 1];
    int64_t staged_seq;
    /* the offer of the partner that may be fetched */
    mp_msg offer;
    int have_offer;
    mp_update_dl dl;
    mp_update_ext ext;
    /* what this side offers */
    char src_id[MP_UPD_ID_HEX + 1];     /* the verified bundle in offer/, "" = none */
    int64_t src_seq, src_size;
    char src_version[65];
    char sent_id[MP_UPD_ID_HEX + 1];    /* what the partner was told, "" = nothing */
    plat_fh src_fh;                     /* the offer file while its check runs */
    int scanned_valid, check_active;
    plat_stamp scanned_stamp, check_stamp;
    uint64_t last_refresh, last_served;
    int has_refresh, has_served;
    /* mp_update.json */
    char last_status[MP_UPDATE_STATUS_MAX];
    int last_progress;
    uint64_t last_progress_at;
    int has_progress;
    mp_bundle b;                        /* shared by the check of a download and the check of the offer: never both at once */
    uint8_t head[MP_BUNDLE_HEAD_MAX];
} mp_update;

/* Sets everything up: creates env.dir, removes unfinished unpacking and stray temporary files, reads staged.json (a staged
 * folder without it, or the other way round, is not staged). MP_OK, MP_E_ARG, MP_E_LIMIT (path too long), MP_E_IO. */
int mp_update_init(mp_update *u, const mp_update_env *env);
/* A new session with a partner: nothing of the old one is left (the partial download stays on disk for a resume; the session's refusals are forgotten), the partner
 * is told about the offer again, the start delay counts from now. */
void mp_update_session_start(mp_update *u);
/* The session is over: the download is dropped, the part file stays. Safe to call twice. */
void mp_update_close(mp_update *u);
/* The clock tick of the session loop. */
void mp_update_tick(mp_update *u);
/* UPD_OFFER, UPD_GONE and UPD_GET from the partner; other kinds are ignored. */
void mp_update_on_control(mp_update *u, const mp_msg *m);
/* A MP_PKT_UPDATE packet from the partner. */
void mp_update_on_chunk(mp_update *u, const mp_packet *pkt);
/* 1 while a bundle is being fetched or unpacked. */
int mp_update_downloading(const mp_update *u);
/* Highest seq that is installed, staged or the running build's (env.min_seq): what an offer has to beat. */
int64_t mp_update_have_seq(const mp_update *u);

#endif
