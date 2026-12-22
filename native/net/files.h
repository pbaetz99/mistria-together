/* The mod's data folder as the relay used it (plan section 2 "File channel", "Presence, status", AP15a): the file channel behind
 * chan.h (out.json, mp_control.json, remote.json; RelayFileStore.cs, OutFileWatcher.cs), mp_status.json (StatusReporter.cs) and
 * the snapshot files and flags (RelayHost.SendSnapshot, RelayClient, SnapshotReceiver.cs). Status and snapshots are files with
 * either channel. Net thread only. Writes go through <name>.tmp and a rename (plat_file_write_atomic), snapshot parts through
 * <name>.part (plat_fs.h); nothing allocates after mp_files_init. Results are mp_err.h codes. */
#ifndef MP_FILES_H
#define MP_FILES_H
#include "chan.h"
#include "figure.h"
#include "plat_fs.h"

#define MP_FILES_DIR_MAX    896u     /* MPNET_DATA_DIR_MAX: leaves 127 bytes of PLAT_PATH_MAX for the names below */
#define MP_FILES_POLL_MS    10u      /* the files are looked at this often at most (the relay used a file watcher) */
#define MP_FILES_STALE_MS   2000u    /* out.json last written longer than this before the start is a leftover: reads as missing */
#define MP_STATUS_EVERY_MS  500u
#define MP_STATUS_TEXT_MAX  48u      /* bytes including NUL of state, role, detail and chan */

typedef struct mp_files {
    char     dir[MP_FILES_DIR_MAX + 1];
    int64_t  stale_before_ns;
    /* mp_status.json */
    uint64_t status_at_ms;
    uint32_t hb, peers;
    uint8_t  status_written;
    char     state[MP_STATUS_TEXT_MAX], role[MP_STATUS_TEXT_MAX], detail[MP_STATUS_TEXT_MAX], chan[MP_STATUS_TEXT_MAX];
    char     version[MP_STATUS_TEXT_MAX], reason[MP_STATUS_TEXT_MAX];   /* the net part's own fields, plan 1.3; "" = not written */
    uint8_t  mem;                                                    /* S16b: "mem":true, the memory channel is there (chan_dual.c) */
    char     peer_key[MP_FIGURE_KEY_MAX];                            /* AP-06: the key bound to the partner, "" = none */
    /* snapshot request */
    int64_t  asked_ns;
} mp_files;

/* dir: the mod's data folder (mp_host.data_dir). start_wall_ms: plat_wall_ms() when the net part started. chan: mp_ch.name of
 * the channel in use. Removes leftover *.tmp and *.part (RelayFileStore.CleanupTemporaryFiles; opendir allocates: start only).
 * The status starts as "idle", "off", 0 peers. MP_OK, MP_E_ARG, MP_E_LIMIT (dir longer than MP_FILES_DIR_MAX). */
int mp_files_init(mp_files *f, const char *dir, uint64_t start_wall_ms, const char *chan);
/* "<dir>/<name><suffix>" into out (PLAT_PATH_MAX bytes). MP_OK or MP_E_LIMIT. */
int mp_files_path(const mp_files *f, const char *name, const char *suffix, char *out);

/* ---- mp_status.json: {"hb":n,"state":"..","role":"..","peers":n,"detail":".."|null,"chan":"mem"|"file"} plus, in the game,
 *      "host":"inproc","version":"..","reason":".."|null ---- */
/* StatusReporter.Set. The texts are fixed keys: lower-case letters, digits and '_' only, shorter than MP_STATUS_TEXT_MAX;
 * detail may be NULL. MP_OK or MP_E_ARG (nothing changes). */
int  mp_status_set(mp_files *f, const char *state, const char *role, uint32_t peers, const char *detail);
/* The net part in the game (plan 2, "Presence, status"): adds "host":"inproc" and "version" (digits, letters, '.', '+', '-').
 * reason: a fixed key (old_relay_running, net_stopped) or NULL for none. MP_OK or MP_E_ARG. */
int  mp_status_inproc(mp_files *f, const char *version);
int  mp_status_reason(mp_files *f, const char *reason);
/* AP-06, the host: "peer_key" (the key her figure is filed under, figure.h), like the relay's StatusReporter. key: "c:" + 16 or
 * "s:" + 32 lower-case hex characters, NULL or "" for none (the field is left out). MP_OK, or MP_E_ARG and no key. */
int  mp_status_peer_key(mp_files *f, const char *key);
int  mp_status_write(mp_files *f);                    /* WriteOnceAsync: hb goes up by one. MP_OK or MP_E_IO */
void mp_status_tick(mp_files *f, uint64_t now_ms);    /* RunAsync: writes at the first call, then every MP_STATUS_EVERY_MS */
void mp_status_remove(mp_files *f);                   /* TryDelete */

/* ---- snapshot files (the protocol is snapshot.c; here only what touches the folder) ---- */
/* Host. ask: removes mp_snap_ready and writes mp_snap_request. answered: 1 once the game left an mp_snap_ready that is not
 * older than the request (it is removed), 0 not yet. give_up: removes the request (the caller's 20 s passed).
 * untaken: 1 while mp_snap_request is still there (the game removes it when it takes it, only inside its world). */
int  mp_snap_ask(mp_files *f);
int  mp_snap_answered(mp_files *f);
void mp_snap_give_up(mp_files *f);
int  mp_snap_untaken(const mp_files *f);
/* Host: world_snapshot.json or world_farm_terrain.bin (MP_SNAP_*, codec.h) for reading. MP_OK, MP_E_AGAIN (missing), MP_E_ARG. */
int  mp_snap_open(const mp_files *f, uint8_t file_id, plat_fh *fh);
/* Joiner: the SHA-256 (hex) of the pictures set now in art_rx.zip, as art_rx.sha (the mod tells the host, AP-38). */
int  mp_art_rx_note(mp_files *f, const char *hex);
/* Host: the set went out once; the mod sets the flag again only while the partner still lacks it. */
void mp_art_sent(mp_files *f);
/* Host: 1 while the mod leaves mp_art_send (the joiner asked for the pictures set, AP-38), else 0. */
int  mp_art_wanted(const mp_files *f);
/* Joiner. resync_wanted: 1 = the mod left mp_resync (it is removed). apply: writes mp_apply_world. */
int  mp_snap_resync_wanted(mp_files *f);
int  mp_snap_apply(mp_files *f);
/* Joiner: <name>.part, fresh and empty; commit closes it and renames it over <name> (on failure the part is removed, like
 * snap_end); drop closes and removes it. */
int  mp_snap_part_open(const mp_files *f, uint8_t file_id, plat_fh *fh);
int  mp_snap_part_commit(const mp_files *f, uint8_t file_id, plat_fh *fh);
void mp_snap_part_drop(const mp_files *f, uint8_t file_id, plat_fh *fh);

/* ---- the file channel ---- */
typedef struct mp_file_ch {
    mp_files  *f;
    uint64_t   looked_ms;
    uint8_t    looked, remote_known;
    uint32_t   remote_len, bad;                            /* bad: files over their limit */
    struct { plat_stamp stamp; uint32_t len; uint8_t seen, ready; } in[MP_CH_KINDS];
    uint8_t    ctl[MP_CH_CONTROL_MAX];
    uint8_t    state[MP_MAX_JSON_BYTES];
    uint8_t    remote[MP_MAX_JSON_BYTES];                  /* what remote.json holds, so an unchanged text is not written again */
} mp_file_ch;

/* s is about 2 MiB from the memory mpnet_start took; f outlives it. MP_OK or MP_E_ARG. */
int mp_file_ch_init(mp_file_ch *s, mp_ch *out, mp_files *f);

#endif
