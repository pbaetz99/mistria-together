/* Fixed limits at the trust boundary, bit-equal to the C# relay (relay/MistriaTogether.Relay/Models/RelayLimits.cs unless noted).
 * Change a value only together with the relay, the wire format stays frozen until 6.0.0. Times are milliseconds. */
#ifndef MP_LIMITS_H
#define MP_LIMITS_H

/* RelayLimits.cs */
#define MP_MAX_PLAYERS                  2u          /* host plus one joiner */
#define MP_MAX_REMOTE_PEERS             (MP_MAX_PLAYERS - 1u)
#define MP_MAX_PLAYER_ID_CHARS          64u
#define MP_MAX_JSON_BYTES               (1024u * 1024u)
#define MP_SNAPSHOT_CHUNK_BYTES         900u        /* what the host sends */
#define MP_STEAM_SNAP_BYTES_PER_MS      768u        /* a world over Steam: 3/4 of the 1 MiB/s steam_flat.c sets (SEND_RATE), the rest for states (AP-46) */
#define MP_MAX_SNAPSHOT_CHUNK_BYTES     1024u       /* largest chunk a receiver accepts */
#define MP_MAX_SNAPSHOT_FILE_BYTES      (64u * 1024u * 1024u)
#define MP_MAX_ART_BYTES                (32u * 1024u * 1024u)   /* AP-38: the host's pictures set (tools/art_build.py MAX_SET_BYTES) */
#define MP_SNAPSHOT_REQUEST_MIN_MS      5000u
#define MP_MAX_CRASH_PART_BYTES         (256u * 1024u)
#define MP_CRASH_LOG_TAIL_LINES         400u
#define MP_MAX_KEPT_CRASH_REPORTS       20u
#define MP_CRASH_SEND_MIN_MS            60000u
#define MP_CRASH_RECEIVE_MIN_MS         30000u
/* diag reports (kind 5): whole report, the mod's diag_out.json, log lines taken along, reports kept per role, rates */
#define MP_MAX_DIAG_REPORT_BYTES        (64u * 1024u)
#define MP_MAX_DIAG_MOD_BYTES           (32u * 1024u)
#define MP_DIAG_MOD_LOG_LINES           50u
#define MP_DIAG_GAME_LOG_LINES          30u
#define MP_DIAG_LINE_CHARS              400u        /* UTF-16 units, as C# counts them */
#define MP_MAX_KEPT_DIAG_REPORTS        50u
#define MP_DIAG_MAX_PER_HOUR            10u
#define MP_DIAG_MAX_GAME_PER_HOUR       4u          /* game_warn / game_error, separate from the mod's kinds */
#define MP_DIAG_MAX_QUEUED              4u
#define MP_DIAG_KIND_MIN_MS             120000u
#define MP_DIAG_SEND_MIN_MS             10000u
#define MP_DIAG_RECEIVE_MIN_MS          5000u
/* figure parts (kind 6, docs/PLAN-HOSTSAVE.md section 5): one section, parts a second the host takes after a burst of one whole
 * figure, parts held for a game that does not take them, pause between two parts the joiner sends */
#define MP_MAX_FIGURE_PART_BYTES        (256u * 1024u)
#define MP_FIGURE_PARTS_PER_SECOND      4u
#define MP_FIGURE_BURST                 16u
#define MP_MAX_FIGURE_QUEUED            32u
#define MP_FIGURE_SEND_MIN_MS           250u
#define MP_MAX_FIGURE_FILE_BYTES        (4u * 1024u * 1024u)   /* the joiner's fh_out.json, RelayLimits.MaxFigureFileBytes */
#define MP_MAX_UPDATE_BUNDLE_BYTES      (200ull * 1024u * 1024u)
#define MP_UPDATE_CHUNK_BYTES           MP_SNAPSHOT_CHUNK_BYTES
#define MP_UPDATE_WINDOW_CHUNKS         32u
#define MP_UPDATE_ID_PREFIX_BYTES       8u
#define MP_MAX_UPDATE_ATTEMPTS          3u
#define MP_UPDATE_REQUEST_MIN_MS        100u

/* UDP: one reliable message, fragments included (RelayListener.cs:113: 1 kind byte + JSON) */
#define MP_MAX_UDP_MESSAGE_BYTES        (1u + MP_MAX_JSON_BYTES)

/* Before the code proof (RelayListener.cs:27-28, plan section 3 "Pre-Auth"): fixed peer table, no fragments, small packets only */
#define MP_PREAUTH_MAX_PEERS            8u
#define MP_PREAUTH_MAX_PER_SENDER       2u
#define MP_PREAUTH_MAX_BYTES            512u
#define MP_PREAUTH_TIMEOUT_MS           10000u

/* Steam path (Steam/SteamWire.cs:16-24) */
#define MP_STEAM_MAX_MESSAGE_BYTES      (512u * 1024u)
#define MP_STEAM_MAX_NAME_CHARS         32u
#define MP_STEAM_PING_MS                2000u
#define MP_STEAM_IDLE_TIMEOUT_MS        10000u
#define MP_STEAM_CONNECT_TIMEOUT_MS     10000u

#endif
