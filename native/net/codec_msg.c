/* Relay messages and mp_control.json, see codec.h. Field rules follow System.Text.Json as the relay uses it (pinned by
 * tests/golden/msg.txt and control.txt): typed control messages through JsonSerializer (int/long exact, string or null, a wrong
 * type drops the message), mp_control.json through RelayControlJsonConverter (lenient numbers, defaults). */
#include "codec.h"
#include "mp_err.h"
#include "mp_limits.h"
#include "monocypher.h"
#include <string.h>

enum { F_MP_MSG, F_PLAYER_ID, F_PLAYERS, F_NAME, F_CHUNKS, F_BYTES, F_ID, F_SEQ, F_VERSION, F_SIZE, F_FROM, F_COUNT, F_N };
static const char *const msg_fields[F_N] = {
    "mp_msg", "player_id", "players", "name", "chunks", "bytes", "id", "seq", "version", "size", "from", "count",
};
static const char *const msg_names[] = {   /* index + MP_MSG_SNAP_REQ = kind */
    "snap_req", "snap_done", "snap_begin", "snap_end", "upd_offer", "upd_get", "upd_gone",
};
#define MSG_NAMES (sizeof msg_names / sizeof msg_names[0])

/* int/long property: absent is 0, anything but an exact integer in range drops the message */
static int rd_int(const uint8_t *p, const mp_json_val *v, int64_t lo, int64_t hi, int64_t *out)
{
    *out = 0;
    return v->type == MP_JSON_NONE ? MP_OK : mp_json_int(p, v, lo, hi, out);
}

/* snapshot name: string or null; only the two names of the list get a file id */
static int rd_name(const uint8_t *p, const mp_json_val *v, uint8_t *file_id)
{
    *file_id = 0;
    if (v->type == MP_JSON_NONE || v->type == MP_JSON_NULL)
        return MP_OK;
    if (v->type != MP_JSON_STRING)
        return MP_E_FORMAT;
    *file_id = mp_json_str_eq(p, v, MP_SNAP_WORLD_NAME) ? MP_SNAP_WORLD : mp_json_str_eq(p, v, MP_SNAP_TERRAIN_NAME) ? MP_SNAP_TERRAIN
             : mp_json_str_eq(p, v, MP_SNAP_ART_NAME) ? MP_SNAP_ART : 0;
    return MP_OK;
}

static int is_id(const char *s)
{
    for (uint32_t k = 0; k < MP_UPD_ID_HEX; k++)
        if (!((s[k] >= '0' && s[k] <= '9') || (s[k] >= 'a' && s[k] <= 'f')))
            return 0;
    return s[MP_UPD_ID_HEX] == 0;
}

static int is_version(const char *s)
{
    size_t n = 0;
    for (; n <= 64 && s[n]; n++)
        if (s[n] < ' ' || s[n] > '~')
            return 0;
    return n >= 1 && n <= 64;
}

/* UpdateIds.IsId: a string of 64 lower-case hex characters */
static int rd_id(const uint8_t *p, const mp_json_val *v, char id[MP_UPD_ID_HEX + 1])
{
    id[0] = 0;
    if (mp_json_str(p, v, id, MP_UPD_ID_HEX + 1) != (int)MP_UPD_ID_HEX || !is_id(id))
        return MP_E_FORMAT;
    return MP_OK;
}

static int parse_control(const uint8_t *p, const mp_json_val *f, int kind, mp_msg *m)
{
    int64_t a = 0, b = 0, c = 0;
    switch (kind) {
    case MP_MSG_SNAP_BEGIN:
        if (rd_name(p, &f[F_NAME], &m->file_id) || rd_int(p, &f[F_CHUNKS], INT32_MIN, INT32_MAX, &a) ||
            rd_int(p, &f[F_BYTES], INT32_MIN, INT32_MAX, &b))
            return MP_E_FORMAT;
        m->chunks = (int32_t)a;
        m->bytes = (int32_t)b;
        return MP_OK;
    case MP_MSG_SNAP_END:
        return rd_name(p, &f[F_NAME], &m->file_id);
    case MP_MSG_UPD_OFFER:
        if (rd_id(p, &f[F_ID], m->id) || rd_int(p, &f[F_SEQ], INT64_MIN, INT64_MAX, &m->seq) ||
            mp_json_str(p, &f[F_VERSION], m->version, sizeof m->version) < 0 || !is_version(m->version) ||
            rd_int(p, &f[F_SIZE], INT64_MIN, INT64_MAX, &m->size) || rd_int(p, &f[F_CHUNKS], INT32_MIN, INT32_MAX, &c))
            return MP_E_FORMAT;
        m->chunks = (int32_t)c;
        /* UpdateOffer.IsValid; size is at most 200 MiB here, so the piece count cannot overflow */
        if (m->seq < 1 || m->size < 1 || (uint64_t)m->size > MP_MAX_UPDATE_BUNDLE_BYTES ||
            m->chunks != (int32_t)((m->size + MP_UPDATE_CHUNK_BYTES - 1) / MP_UPDATE_CHUNK_BYTES))
            return MP_E_FORMAT;
        return MP_OK;
    case MP_MSG_UPD_GET:
        if (rd_id(p, &f[F_ID], m->id) || rd_int(p, &f[F_FROM], INT32_MIN, INT32_MAX, &a) ||
            rd_int(p, &f[F_COUNT], INT32_MIN, INT32_MAX, &b))
            return MP_E_FORMAT;
        m->from = (int32_t)a;
        m->count = (int32_t)b;
        return m->from >= 0 && m->count >= 1 && (uint32_t)m->count <= MP_UPDATE_WINDOW_CHUNKS ? MP_OK : MP_E_FORMAT;
    case MP_MSG_UPD_GONE:
        return rd_id(p, &f[F_ID], m->id);
    default:   /* snap_req, snap_done carry nothing */
        return MP_OK;
    }
}

int mp_msg_parse(const uint8_t *json, size_t n, mp_msg *out)
{
    if (!out)
        return MP_E_ARG;
    memset(out, 0, sizeof *out);
    mp_json_val f[F_N];
    int r = mp_json_check(json, n, MP_JSON_UNIQUE_KEYS, msg_fields, F_N, f);
    if (r != MP_OK)
        return r;
    /* RelayMessageParser: mp_msg first, then player_id, then players; a JSON null counts as absent */
    if (f[F_MP_MSG].type != MP_JSON_NONE && f[F_MP_MSG].type != MP_JSON_NULL) {
        if (f[F_MP_MSG].type != MP_JSON_STRING)
            return MP_E_FORMAT;
        for (uint32_t k = 0; k < MSG_NAMES; k++)
            if (mp_json_str_eq(json, &f[F_MP_MSG], msg_names[k])) {
                mp_msg m;
                memset(&m, 0, sizeof m);
                m.kind = MP_MSG_SNAP_REQ + (int)k;
                if ((r = parse_control(json, f, m.kind, &m)) != MP_OK)
                    return r;
                *out = m;
                return MP_OK;
            }
        return MP_OK;
    }
    if (f[F_PLAYER_ID].type != MP_JSON_NONE && f[F_PLAYER_ID].type != MP_JSON_NULL) {
        if (f[F_PLAYER_ID].type != MP_JSON_STRING)
            return MP_E_FORMAT;
        if (!mp_json_str_blank(json, &f[F_PLAYER_ID])) {
            out->kind = MP_MSG_STATE;
            out->player_id = f[F_PLAYER_ID];
        }
        return MP_OK;
    }
    if (f[F_PLAYERS].type != MP_JSON_NONE && f[F_PLAYERS].type != MP_JSON_NULL)
        out->kind = MP_MSG_PLAYERS;
    return MP_OK;
}

/* ---- encoding ---- */

typedef struct out_buf { uint8_t *d; size_t cap, n; int full; } out_buf;

static void put(out_buf *o, const char *s, size_t len)
{
    if (o->full || len > o->cap - o->n) {
        o->full = 1;
        return;
    }
    memcpy(o->d + o->n, s, len);
    o->n += len;
}

static void puts_(out_buf *o, const char *s) { put(o, s, strlen(s)); }

static void put_int(out_buf *o, int64_t v)
{
    char t[24];
    size_t k = sizeof t;
    uint64_t u = v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
    do {
        t[--k] = (char)('0' + u % 10u);
        u /= 10u;
    } while (u);
    if (v < 0)
        t[--k] = '-';
    put(o, t + k, sizeof t - k);
}

/* JavaScriptEncoder.Default on printable ASCII: these seven as \u00XX, the backslash doubled, the rest as is */
static void put_str(out_buf *o, const char *s)
{
    put(o, "\"", 1);
    for (; *s; s++) {
        const char *esc = *s == '"' ? "\\u0022" : *s == '&' ? "\\u0026" : *s == '\'' ? "\\u0027" : *s == '+' ? "\\u002B" :
                          *s == '<' ? "\\u003C" : *s == '>' ? "\\u003E" : *s == '`' ? "\\u0060" : *s == '\\' ? "\\\\" : NULL;
        if (esc)
            puts_(o, esc);
        else
            put(o, s, 1);
    }
    put(o, "\"", 1);
}

int mp_msg_encode(uint8_t *dst, size_t cap, const mp_msg *m)
{
    if (!dst || !m || m->kind < MP_MSG_SNAP_REQ || m->kind > MP_MSG_UPD_GONE)
        return MP_E_ARG;
    const char *name = m->file_id == MP_SNAP_WORLD ? MP_SNAP_WORLD_NAME : m->file_id == MP_SNAP_TERRAIN ? MP_SNAP_TERRAIN_NAME
                     : m->file_id == MP_SNAP_ART ? MP_SNAP_ART_NAME : NULL;
    int snap = m->kind == MP_MSG_SNAP_BEGIN || m->kind == MP_MSG_SNAP_END, upd = m->kind >= MP_MSG_UPD_OFFER;
    if ((snap && !name) || (upd && !is_id(m->id)) || (m->kind == MP_MSG_UPD_OFFER && !is_version(m->version)))
        return MP_E_ARG;
    out_buf o = { dst, cap, 0, 0 };
    /* the record's own properties first, mp_msg (from the base record) last, like JsonSerializer writes them */
    puts_(&o, "{");
    if (snap) {
        puts_(&o, "\"name\":");
        put_str(&o, name);
        if (m->kind == MP_MSG_SNAP_BEGIN) {
            puts_(&o, ",\"chunks\":");
            put_int(&o, m->chunks);
            puts_(&o, ",\"bytes\":");
            put_int(&o, m->bytes);
        }
        puts_(&o, ",");
    } else if (upd) {
        puts_(&o, "\"id\":");
        put_str(&o, m->id);
        if (m->kind == MP_MSG_UPD_OFFER) {
            puts_(&o, ",\"seq\":");
            put_int(&o, m->seq);
            puts_(&o, ",\"version\":");
            put_str(&o, m->version);
            puts_(&o, ",\"size\":");
            put_int(&o, m->size);
            puts_(&o, ",\"chunks\":");
            put_int(&o, m->chunks);
        } else if (m->kind == MP_MSG_UPD_GET) {
            puts_(&o, ",\"from\":");
            put_int(&o, m->from);
            puts_(&o, ",\"count\":");
            put_int(&o, m->count);
        }
        puts_(&o, ",");
    }
    puts_(&o, "\"mp_msg\":");
    put_str(&o, msg_names[m->kind - MP_MSG_SNAP_REQ]);
    puts_(&o, "}");
    return o.full ? MP_E_FULL : (int)o.n;
}

/* ---- mp_control.json ---- */

enum { C_MODE, C_IP, C_JOIN_CODE, C_PORT, C_SEQ, C_STEAM, C_INVITE, C_JOIN, C_FORGET, C_SALT, C_N };
static const char *const ctl_fields[C_N] = { "mode", "ip", "join_code", "port", "seq", "steam", "invite", "join", "forget", "fh_salt" };

/* mode and ip: a string, or the default for absent or null; any other type makes C# throw */
static int rd_text(const uint8_t *p, const mp_json_val *v, char *dst, size_t cap, const char *def)
{
    if (v->type == MP_JSON_NONE || v->type == MP_JSON_NULL) {
        strncpy(dst, def, cap - 1);
        dst[cap - 1] = 0;
        return MP_OK;
    }
    int r = mp_json_str(p, v, dst, cap);
    return r < 0 ? r : MP_OK;
}

int mp_control_parse(const uint8_t *json, size_t n, mp_control *out)
{
    if (!out)
        return MP_E_ARG;
    memset(out, 0, sizeof *out);
    mp_json_val f[C_N];
    int r = mp_json_check(json, n, 0, ctl_fields, C_N, f);
    if (r != MP_OK)
        return r;
    /* straight into *out, no copy on this stack: the join code is the caller's to wipe (README rule 6) */
    mp_control *c = out;
    if ((r = rd_text(json, &f[C_MODE], c->mode, sizeof c->mode, "off")) != MP_OK ||
        (r = rd_text(json, &f[C_IP], c->ip, sizeof c->ip, "127.0.0.1")) != MP_OK ||
        (f[C_JOIN_CODE].type == MP_JSON_STRING && (r = mp_json_str(json, &f[C_JOIN_CODE], c->join_code, sizeof c->join_code)) < 0)) {
        crypto_wipe(out, sizeof *out);   /* as before: a failed parse leaves *out empty */
        return r;
    }
    int64_t v = 0;
    /* a number in any spelling counts, cut toward zero; every other type is 0 (ReadInt/ReadLong) */
    if (mp_json_trunc(json, &f[C_PORT], INT32_MIN, INT32_MAX, &v) == MP_OK)
        c->port = (int32_t)v;
    if (mp_json_trunc(json, &f[C_SEQ], INT64_MIN, INT64_MAX, &v) == MP_OK)
        c->seq = v;
    if (mp_json_trunc(json, &f[C_INVITE], INT64_MIN, INT64_MAX, &v) == MP_OK && v > 0)
        c->invite = v;
    if (mp_json_trunc(json, &f[C_FORGET], INT64_MIN, INT64_MAX, &v) == MP_OK && v > 0)
        c->forget = v;
    c->steam = f[C_STEAM].type == MP_JSON_TRUE || mp_json_nonzero(json, &f[C_STEAM]);
    if (f[C_JOIN].type != MP_JSON_NONE && f[C_JOIN].type != MP_JSON_NULL)
        c->join = mp_json_str_eq(json, &f[C_JOIN], "code") ? MP_JOIN_CODE
                : mp_json_str_eq(json, &f[C_JOIN], "friends") ? MP_JOIN_FRIENDS : MP_JOIN_INVITE;
    /* anything but 32 hex characters is no salt: a Steam partner then has no key (figure.h), never a stated one */
    if (f[C_SALT].type == MP_JSON_STRING && mp_json_str(json, &f[C_SALT], c->fh_salt, sizeof c->fh_salt) == 32) {
        for (int i = 0; i < 32; i++) {
            char h = c->fh_salt[i];
            if (!((h >= '0' && h <= '9') || (h >= 'a' && h <= 'f') || (h >= 'A' && h <= 'F')))
                c->fh_salt[0] = 0;
        }
    } else {
        c->fh_salt[0] = 0;
    }
    return MP_OK;
}
