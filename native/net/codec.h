/* Relay packet codec, bit-equal to the C# relay (plan section 3, AP8): packet kinds and pieces (RelayPacketCodec.cs,
 * RelayMessages.cs RelayPacketKind), Steam control bytes (SteamWire.cs), relay messages (RelayMessageParser) and mp_control.json
 * (RelayControl). Decoders never copy: the views point into the caller's input and live as long as it does. Encoders write into
 * the caller's buffer and return the length, MP_E_FULL if it is too small. The golden files in tests/golden/ come from the C#
 * code (tests/golden/gen) and pin every format. */
#ifndef MP_CODEC_H
#define MP_CODEC_H
#include "json.h"
#include "mp_limits.h"
#include <stddef.h>
#include <stdint.h>

/* RelayPacketKind: first byte of every relay packet on UDP and Steam */
enum { MP_PKT_JSON = 1, MP_PKT_SNAPSHOT = 2, MP_PKT_CRASH = 3, MP_PKT_UPDATE = 4,
       MP_PKT_DIAG = 5, /* the joiner's diag report for the host: raw UTF-8 JSON, 1 to MP_MAX_DIAG_REPORT_BYTES; an older relay drops the kind */
       MP_PKT_FIGURE = 6 /* one section of the joiner's figure for the host (figure.h): raw UTF-8 JSON, 1 to MP_MAX_FIGURE_PART_BYTES; an older relay drops the kind */ };
/* SnapshotFileId, and the only names a snapshot may have (SnapshotReceiver.TryGetFileId) */
enum { MP_SNAP_WORLD = 1, MP_SNAP_TERRAIN = 2, MP_SNAP_ART = 3 };
#define MP_SNAP_WORLD_NAME   "world_snapshot.json"
#define MP_SNAP_TERRAIN_NAME "world_farm_terrain.bin"
/* AP-38: the host's pictures set, sent with a world only while the host's mod leaves mp_art_send. The C# relay does not know the
 * name (it drops it: no set over a relay). The joiner writes it as MP_SNAP_ART_RX_NAME, apart from her own pack, and the set is
 * only used at her next start, after tools/art_build.py checked every entry. */
#define MP_SNAP_ART_NAME     "art_set.zip"
#define MP_SNAP_ART_RX_NAME  "art_rx.zip"
/* SteamWire: a Steam message starting with a byte below MP_STEAM_FIRST_CONTROL is a relay packet, the rest are these */
enum {
    MP_STEAM_HELLO = 0x10, MP_STEAM_ACCEPT = 0x11, MP_STEAM_REJECT = 0x12, MP_STEAM_PING = 0x13, MP_STEAM_BYE = 0x14,
    MP_STEAM_CHALLENGE = 0x15, MP_STEAM_AUTH = 0x16,
    MP_STEAM_FIRST_CONTROL = 0x10,
};
/* RejectReason: the byte after MP_STEAM_REJECT, and the reject data on UDP. TOKEN_VOID (Steam only, AP-43): the host held an
 * invitation for this friend and its token was not their key; it is void now, the same Hello again meets the join code. An older
 * joiner reads it as WRONG_CODE (any unknown reason), as before. Steam only, AP-43 invite fix: INVITE_ONLY answers a Hello the
 * rule "invite" lets not in (was silence, which read as "farm not open"); INVITE_WAITS: as TOKEN_VOID, but under "invite" the
 * token stays, the joiner waits for the invitation in Steam instead of guessing with the code again. */
enum { MP_REJECT_WRONG_CODE = 1, MP_REJECT_SESSION_FULL = 2, MP_REJECT_VERSION_MISMATCH = 3, MP_REJECT_TOKEN_VOID = 4,
       MP_REJECT_INVITE_ONLY = 5, MP_REJECT_INVITE_WAITS = 6 };

#define MP_SNAP_HEADER   5u    /* file id, int32 LE sequence */
#define MP_CRASH_HEADER  4u    /* int32 LE length of the error part */
#define MP_UPD_HEADER    (MP_UPDATE_ID_PREFIX_BYTES + 4u)   /* bundle id prefix, int32 LE piece number */
#define MP_UPD_ID_HEX    64u   /* bundle id: 64 lower-case hex characters (SHA-256 of the bundle) */

typedef struct mp_packet {
    uint8_t kind;              /* MP_PKT_* */
    const uint8_t *data;       /* the bytes after the kind byte */
    uint32_t len;
} mp_packet;

typedef struct mp_snap_chunk { uint8_t file_id; int32_t seq; const uint8_t *data; uint32_t len; } mp_snap_chunk;
typedef struct mp_crash { const uint8_t *error; uint32_t error_len; const uint8_t *log; uint32_t log_len; } mp_crash;
typedef struct mp_upd_chunk { const uint8_t *id_prefix; int32_t index; const uint8_t *data; uint32_t len; } mp_upd_chunk;

/* RelayPacketCodec.TryDecode: MP_OK and a view, or MP_E_FORMAT (unknown kind, malformed piece) / MP_E_LIMIT (too large).
 * The caller checks the transport limit first (UDP 1 + MP_MAX_JSON_BYTES, Steam MP_STEAM_MAX_MESSAGE_BYTES). */
int mp_codec_decode(const uint8_t *pkt, size_t n, mp_packet *out);
/* TryDecodeSnapshotChunk / TryDecodeCrashReport / TryDecodeUpdateChunk on a decoded packet: MP_OK or MP_E_FORMAT. */
int mp_codec_snap(const mp_packet *pkt, mp_snap_chunk *out);
int mp_codec_crash(const mp_packet *pkt, mp_crash *out);
int mp_codec_update(const mp_packet *pkt, mp_upd_chunk *out);

/* Encoders (EncodeJson, EncodeSnapshotChunk, EncodeCrashReport, EncodeDiagReport, EncodeFigurePart, EncodeUpdateChunk). They refuse with MP_E_ARG what the decoder
 * would drop (empty or oversized parts, unknown file id, negative number, id not 64 hex), so a bug never reaches the partner. */
int mp_codec_enc_json(uint8_t *dst, size_t cap, const uint8_t *json, size_t len);
int mp_codec_enc_snap(uint8_t *dst, size_t cap, uint8_t file_id, int32_t seq, const uint8_t *data, size_t len);
int mp_codec_enc_crash(uint8_t *dst, size_t cap, const uint8_t *error, size_t error_len, const uint8_t *log, size_t log_len);
int mp_codec_enc_diag(uint8_t *dst, size_t cap, const uint8_t *json, size_t len);
int mp_codec_enc_figure(uint8_t *dst, size_t cap, const uint8_t *json, size_t len);
int mp_codec_enc_update(uint8_t *dst, size_t cap, const char *id_hex, int32_t index, const uint8_t *data, size_t len);

/* ---- relay messages (the JSON inside an MP_PKT_JSON packet) ---- */
enum {
    MP_MSG_NONE = 0,   /* valid JSON the relay ignores (no known field, unknown mp_msg) */
    MP_MSG_STATE,      /* a player's state: player_id is a non-blank string */
    MP_MSG_PLAYERS,    /* the host's merged "players" packet, passed on as its bytes */
    MP_MSG_SNAP_REQ, MP_MSG_SNAP_DONE, MP_MSG_SNAP_BEGIN, MP_MSG_SNAP_END,
    MP_MSG_UPD_OFFER, MP_MSG_UPD_GET, MP_MSG_UPD_GONE,
};

typedef struct mp_msg {
    int kind;                                /* MP_MSG_* */
    mp_json_val player_id;                   /* STATE: the id string in the input */
    uint8_t file_id;                         /* SNAP_BEGIN/END: MP_SNAP_*, 0 for a null name or one off the list */
    int32_t chunks, bytes;                   /* SNAP_BEGIN (unchecked, the receiver checks); UPD_OFFER chunks */
    int32_t from, count;                     /* UPD_GET */
    int64_t seq, size;                       /* UPD_OFFER */
    char id[MP_UPD_ID_HEX + 1];              /* UPD_*: 64 lower-case hex */
    char version[65];                        /* UPD_OFFER: 1 to 64 printable ASCII characters */
} mp_msg;

/* RelayMessageParser.Parse plus the IsValid checks of the update messages. MP_OK with kind MP_MSG_NONE where C# returns null
 * for valid JSON; MP_E_FORMAT/MP_E_LIMIT where it returns null for broken JSON or a field of the wrong type or range. */
int mp_msg_parse(const uint8_t *json, size_t n, mp_msg *out);
/* The JSON the relay sends for a control message (SNAP_* and UPD_*), byte for byte like MpControlMessage.ToJson. */
int mp_msg_encode(uint8_t *dst, size_t cap, const mp_msg *m);

/* ---- mp_control.json (RelayControl), written by the mod ---- */
typedef struct mp_control {
    char mode[64];          /* "off" if absent or null */
    char ip[256];           /* "127.0.0.1" if absent or null */
    char join_code[256];    /* "" unless a string */
    int32_t port;           /* any number cut toward zero (GML writes 7777.0), else 0 */
    int64_t seq;
    int steam;              /* true or a non-zero number */
    int64_t invite;         /* > 0, or 0 for none */
    int join;               /* MP_JOIN_*: who may join this host (PLAN-LOBBY F4); the relay never read it */
    int64_t forget;         /* > 0: the lobby's Remove counter (AP-12); a new value sends the joiner away, voids pin and tokens */
    char fh_salt[33];       /* the farm's salt for her Steam key (figure.h): 32 hex characters of either case, else "" */
} mp_control;

/* "join": absent or null is code (a mod from before the rule); "code", "friends"; any other text is invite (fail closed) */
enum { MP_JOIN_CODE = 0, MP_JOIN_FRIENDS, MP_JOIN_INVITE };

/* MP_OK, or MP_E_FORMAT where C# throws (not an object, mode or ip neither string nor null), MP_E_LIMIT for a text longer than
 * its field above and MP_E_FORMAT for one holding U+0000 (C# would take both; the mod never writes them). Duplicate keys: the
 * last one wins, like C#. */
int mp_control_parse(const uint8_t *json, size_t n, mp_control *out);

#endif
