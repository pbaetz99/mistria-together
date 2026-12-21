/* Binary relay packets, see codec.h. Each check mirrors one line of RelayPacketCodec.cs; the order of the checks does not matter
 * for the result, only that every length is checked before a read. */
#include "codec.h"
#include "mp_err.h"
#include "mp_limits.h"
#include <string.h>

static int32_t rd32(const uint8_t *p)
{
    return (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24);
}

static void wr32(uint8_t *p, int32_t v)
{
    uint32_t u = (uint32_t)v;
    p[0] = (uint8_t)u; p[1] = (uint8_t)(u >> 8); p[2] = (uint8_t)(u >> 16); p[3] = (uint8_t)(u >> 24);
}

static int known_file(uint8_t id) { return id == MP_SNAP_WORLD || id == MP_SNAP_TERRAIN || id == MP_SNAP_ART; }

/* IsUpdateChunk on the bytes after the kind byte */
static int is_update(const uint8_t *d, uint32_t n)
{
    return n > MP_UPD_HEADER && n - MP_UPD_HEADER <= MP_MAX_SNAPSHOT_CHUNK_BYTES && rd32(d + MP_UPDATE_ID_PREFIX_BYTES) >= 0;
}

/* IsCrashReport: non-empty error part, both parts within the cap, lengths consistent */
static int is_crash(const uint8_t *d, uint32_t n)
{
    if (n <= MP_CRASH_HEADER)
        return 0;
    int32_t el = rd32(d);
    if (el <= 0 || (uint32_t)el > MP_MAX_CRASH_PART_BYTES || (uint32_t)el > n - MP_CRASH_HEADER)
        return 0;
    return n - MP_CRASH_HEADER - (uint32_t)el <= MP_MAX_CRASH_PART_BYTES;
}

static int is_snap(const uint8_t *d, uint32_t n)
{
    return n > MP_SNAP_HEADER && known_file(d[0]) && rd32(d + 1) >= 0;
}

int mp_codec_decode(const uint8_t *pkt, size_t n, mp_packet *out)
{
    if (!out || (!pkt && n))
        return MP_E_ARG;
    *out = (mp_packet){ 0, NULL, 0 };
    if (n == 0)
        return MP_E_FORMAT;
    if (n - 1 > MP_MAX_JSON_BYTES)   /* the largest packet of any kind; keeps len in uint32_t */
        return MP_E_LIMIT;
    const uint8_t *d = pkt + 1;
    uint32_t len = (uint32_t)(n - 1);
    switch (pkt[0]) {
    case MP_PKT_JSON:
        if (len == 0)
            return MP_E_FORMAT;
        break;
    case MP_PKT_SNAPSHOT:
        if (!is_snap(d, len))
            return MP_E_FORMAT;
        if (len - MP_SNAP_HEADER > MP_MAX_SNAPSHOT_CHUNK_BYTES)
            return MP_E_LIMIT;
        break;
    case MP_PKT_CRASH:
        if (!is_crash(d, len))
            return MP_E_FORMAT;
        break;
    case MP_PKT_UPDATE:
        if (!is_update(d, len))
            return MP_E_FORMAT;
        break;
    case MP_PKT_DIAG:
        if (len == 0)
            return MP_E_FORMAT;
        if (len > MP_MAX_DIAG_REPORT_BYTES)
            return MP_E_LIMIT;
        break;
    case MP_PKT_FIGURE:
        if (len == 0)
            return MP_E_FORMAT;
        if (len > MP_MAX_FIGURE_PART_BYTES)
            return MP_E_LIMIT;
        break;
    default:
        return MP_E_FORMAT;
    }
    *out = (mp_packet){ pkt[0], d, len };
    return MP_OK;
}

int mp_codec_snap(const mp_packet *pkt, mp_snap_chunk *out)
{
    if (!pkt || !out || (!pkt->data && pkt->len))
        return MP_E_ARG;
    *out = (mp_snap_chunk){ 0, 0, NULL, 0 };
    if (pkt->kind != MP_PKT_SNAPSHOT || !is_snap(pkt->data, pkt->len))
        return MP_E_FORMAT;
    *out = (mp_snap_chunk){ pkt->data[0], rd32(pkt->data + 1), pkt->data + MP_SNAP_HEADER, pkt->len - MP_SNAP_HEADER };
    return MP_OK;
}

int mp_codec_crash(const mp_packet *pkt, mp_crash *out)
{
    if (!pkt || !out || (!pkt->data && pkt->len))
        return MP_E_ARG;
    *out = (mp_crash){ NULL, 0, NULL, 0 };
    if (pkt->kind != MP_PKT_CRASH || !is_crash(pkt->data, pkt->len))
        return MP_E_FORMAT;
    uint32_t el = (uint32_t)rd32(pkt->data);
    *out = (mp_crash){ pkt->data + MP_CRASH_HEADER, el, pkt->data + MP_CRASH_HEADER + el, pkt->len - MP_CRASH_HEADER - el };
    return MP_OK;
}

int mp_codec_update(const mp_packet *pkt, mp_upd_chunk *out)
{
    if (!pkt || !out || (!pkt->data && pkt->len))
        return MP_E_ARG;
    *out = (mp_upd_chunk){ NULL, 0, NULL, 0 };
    if (pkt->kind != MP_PKT_UPDATE || !is_update(pkt->data, pkt->len))
        return MP_E_FORMAT;
    *out = (mp_upd_chunk){ pkt->data, rd32(pkt->data + MP_UPDATE_ID_PREFIX_BYTES), pkt->data + MP_UPD_HEADER,
                           pkt->len - MP_UPD_HEADER };
    return MP_OK;
}

int mp_codec_enc_json(uint8_t *dst, size_t cap, const uint8_t *json, size_t len)
{
    if (!dst || !json || len == 0 || len > MP_MAX_JSON_BYTES)
        return MP_E_ARG;
    if (cap < 1 + len)
        return MP_E_FULL;
    dst[0] = MP_PKT_JSON;
    memcpy(dst + 1, json, len);
    return (int)(1 + len);
}

int mp_codec_enc_diag(uint8_t *dst, size_t cap, const uint8_t *json, size_t len)
{
    if (!dst || !json || len == 0 || len > MP_MAX_DIAG_REPORT_BYTES)
        return MP_E_ARG;
    if (cap < 1 + len)
        return MP_E_FULL;
    dst[0] = MP_PKT_DIAG;
    memcpy(dst + 1, json, len);
    return (int)(1 + len);
}

int mp_codec_enc_figure(uint8_t *dst, size_t cap, const uint8_t *json, size_t len)
{
    if (!dst || !json || len == 0 || len > MP_MAX_FIGURE_PART_BYTES)
        return MP_E_ARG;
    if (cap < 1 + len)
        return MP_E_FULL;
    dst[0] = MP_PKT_FIGURE;
    memcpy(dst + 1, json, len);
    return (int)(1 + len);
}

int mp_codec_enc_snap(uint8_t *dst, size_t cap, uint8_t file_id, int32_t seq, const uint8_t *data, size_t len)
{
    if (!dst || !data || !known_file(file_id) || seq < 0 || len == 0 || len > MP_MAX_SNAPSHOT_CHUNK_BYTES)
        return MP_E_ARG;
    if (cap < 1 + MP_SNAP_HEADER + len)
        return MP_E_FULL;
    dst[0] = MP_PKT_SNAPSHOT;
    dst[1] = file_id;
    wr32(dst + 2, seq);
    memcpy(dst + 1 + MP_SNAP_HEADER, data, len);
    return (int)(1 + MP_SNAP_HEADER + len);
}

int mp_codec_enc_crash(uint8_t *dst, size_t cap, const uint8_t *error, size_t error_len, const uint8_t *log, size_t log_len)
{
    if (!dst || !error || error_len == 0 || error_len > MP_MAX_CRASH_PART_BYTES || (!log && log_len) ||
        log_len > MP_MAX_CRASH_PART_BYTES)
        return MP_E_ARG;
    if (cap < 1 + MP_CRASH_HEADER + error_len + log_len)
        return MP_E_FULL;
    dst[0] = MP_PKT_CRASH;
    wr32(dst + 1, (int32_t)error_len);
    /* memmove: crash.c builds the packet in place, both parts already stand where they go */
    memmove(dst + 1 + MP_CRASH_HEADER, error, error_len);
    if (log_len)
        memmove(dst + 1 + MP_CRASH_HEADER + error_len, log, log_len);
    return (int)(1 + MP_CRASH_HEADER + error_len + log_len);
}

static int hexval(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

int mp_codec_enc_update(uint8_t *dst, size_t cap, const char *id_hex, int32_t index, const uint8_t *data, size_t len)
{
    if (!dst || !id_hex || !data || index < 0 || len == 0 || len > MP_MAX_SNAPSHOT_CHUNK_BYTES)
        return MP_E_ARG;
    for (uint32_t k = 0; k < MP_UPD_ID_HEX; k++)
        if (hexval(id_hex[k]) < 0)   /* also stops at a NUL before 64 characters */
            return MP_E_ARG;
    if (id_hex[MP_UPD_ID_HEX] != 0)
        return MP_E_ARG;
    if (cap < 1 + MP_UPD_HEADER + len)
        return MP_E_FULL;
    dst[0] = MP_PKT_UPDATE;
    for (uint32_t k = 0; k < MP_UPDATE_ID_PREFIX_BYTES; k++)
        dst[1 + k] = (uint8_t)(hexval(id_hex[2 * k]) << 4 | hexval(id_hex[2 * k + 1]));
    wr32(dst + 1 + MP_UPDATE_ID_PREFIX_BYTES, index);
    memcpy(dst + 1 + MP_UPD_HEADER, data, len);
    return (int)(1 + MP_UPD_HEADER + len);
}
