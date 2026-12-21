/* World snapshot of the net part (plan S13, AP11): the receiving side is a port of Snapshots/SnapshotReceiver.cs, the sending
 * side of the host's part of Modes/RelayHost.cs (RequestSnapshot, SendSnapshot, SendFile, SnapshotRequestGate). Same files
 * (world_snapshot.json, world_farm_terrain.bin, mp_snap_request, mp_snap_ready, mp_apply_world), same snap_* messages, same
 * packets byte for byte (tests/golden/diag.txt "snapflow"). Limits: 64 MiB per file (MP_MAX_SNAPSHOT_FILE_BYTES; one byte
 * more is refused on both sides), pieces of 900 bytes, at most one snapshot per 5 s and never two at once.
 *
 * Different from the relay, on purpose: the host reads each file piece by piece from an open handle instead of holding up to
 * 128 MiB in memory, and a tick hands at most MP_SNAP_SEND_BUDGET pieces to the link so state packets never wait behind a world.
 *
 * README rules: no malloc, no recursion, bounded loops, mp_err.h codes, one thread (the net thread). File names come from the
 * fixed list in codec.h, never from the partner. Everything that touches the folder (the request and its answer, the part
 * files, mp_apply_world) goes through the mp_snap_* helpers of files.h, so there is one place that opens, replaces and removes
 * these files. Not wired into the session yet (S17). */
#ifndef MP_SNAPSHOT_H
#define MP_SNAPSHOT_H
#include "codec.h"
#include "crypto.h"
#include "files.h"
#include "mp_log.h"

#define MP_SNAP_TIMEOUT_MS   20000u    /* RelayHost.SnapshotTimeoutMs: how long the game has to write the snapshot once it took the request */
#define MP_SNAP_SEND_BUDGET  64u       /* pieces per tick (57.6 KiB) */
#define MP_SNAP_PACE_BURST   16u       /* paced: pieces a tick may save up (14.4 KiB), so a late tick does not dump a burst on the link */
#define MP_SNAP_FILES        3u    /* world, terrain, the pictures set (AP-38) */

/* ---- receiving side (the joiner) ---- */
typedef struct mp_snap_file {
    plat_fh fh;                          /* <name>.part while open */
    int32_t next, chunks, bytes, got;
    uint8_t open, active, done, begun;   /* begun: announced in this snapshot; done: complete and moved into place */
} mp_snap_file;

typedef struct mp_snap_rx {
    mp_files *files;                     /* momi_mp (files.h); outlives this */
    const mp_log *log;
    mp_snap_file f[MP_SNAP_FILES];       /* index: file id - 1 */
    int in_progress;                     /* a world round (world, terrain, snap_done); the pictures set comes after it, alone */
    br_sha256_context art_hash;          /* of the pictures set on its way: art_rx.sha once it is in place (AP-38) */
} mp_snap_rx;

int  mp_snap_rx_init(mp_snap_rx *r, mp_files *files, const mp_log *log);     /* MP_OK, MP_E_ARG */
/* SNAP_BEGIN, SNAP_END and SNAP_DONE from the host; other kinds are ignored. */
void mp_snap_rx_control(mp_snap_rx *r, const mp_msg *m);
/* A MP_PKT_SNAPSHOT packet from the host. */
void mp_snap_rx_chunk(mp_snap_rx *r, const mp_packet *pkt);
/* 1 while a snapshot is being received (an update download waits for it). */
int  mp_snap_rx_busy(const mp_snap_rx *r);
/* The session is over: open files are closed and their .part files removed. Safe to call twice. */
void mp_snap_rx_close(mp_snap_rx *r);

/* ---- sending side (the host) ---- */
typedef struct mp_snap_env {
    mp_files *files;                 /* momi_mp (files.h); outlives the sender */
    /* sends one relay packet (kind byte included) to the partner: MP_OK sent, anything else not sent (the same packet comes again) */
    int (*send)(void *ctx, const uint8_t *pkt, size_t len);
    uint64_t (*mono_ms)(void *ctx);
    void *ctx;
    const mp_log *log;               /* may be NULL */
} mp_snap_env;

enum { MP_SNAP_TX_IDLE = 0, MP_SNAP_TX_WAIT, MP_SNAP_TX_SEND };

typedef struct mp_snap_tx {
    mp_snap_env env;
    int phase;
    int pending, drop_logged;        /* a request that came too soon waits for retry_at */
    int wait_logged;                 /* the game kept the request untaken past MP_SNAP_TIMEOUT_MS (said once per request) */
    int served, join;                /* served: a world was asked for since the partner came; join: this round is her first */
    int has_last;
    uint64_t last_end, retry_at, started, untaken_at;   /* untaken_at: the request was last seen untaken (the 20 s count from it) */
    plat_fh fh[MP_SNAP_FILES];
    uint64_t size[MP_SNAP_FILES];
    int have[MP_SNAP_FILES];
    unsigned file;                   /* which file is on its way: world, terrain, snap_done, then the pictures set (AP-38) */
    int done_sent;                   /* snap_done went out: the world is complete before a big pictures set starts */
    int step;                        /* 0 snap_begin, 1 pieces, 2 snap_end */
    int32_t seq;
    uint32_t pace;                   /* bytes per ms the pieces may take, 0 = the budget only; set by the session per transport (AP-46) */
    uint64_t pace_at, credit;        /* paced: when the credit was last topped up, bytes the next pieces may still take */
    uint8_t pkt[1u + MP_SNAP_HEADER + MP_SNAPSHOT_CHUNK_BYTES];
} mp_snap_tx;

int  mp_snap_tx_init(mp_snap_tx *t, const mp_snap_env *env);     /* MP_OK, MP_E_ARG */
/* SNAP_REQ from the partner. One that comes while the game has not taken the request, or while her join's world is on its way,
 * is answered by that world; one that comes while a later snapshot is written or sent, or within 5 s of the last, is served once
 * the gap has passed. */
void mp_snap_tx_request(mp_snap_tx *t);
void mp_snap_tx_tick(mp_snap_tx *t);
/* The partner is gone: the snapshot on its way and a waiting request are dropped. Safe to call twice. */
void mp_snap_tx_close(mp_snap_tx *t);
int  mp_snap_tx_busy(const mp_snap_tx *t);

#endif
