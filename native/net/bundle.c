/* Update bundle check and unpack, see bundle.h. The container and the rules of relay/MistriaTogether.Relay/Update/UpdateBundle.cs,
 * for the native format only. The order of trust is the C# order: magic and length, then the signature over the raw bytes, and only then
 * is the manifest read. */
#include "bundle.h"
#include "json.h"
#include "mp_err.h"
#include <string.h>

#define SIGN_DOMAIN "MMPU-v1\n"
#define SIGN_DOMAIN_LEN 8u
#define MOD_PREFIX "mod/"
#define MOD_MANIFEST "mod/manifest.json"
#define SCAN_STEP 8192u
#define MOMI_URL_PREFIX "https://github.com/"

/* UpdateBundle.Reserved: device names Windows will not let a file have, with any extension */
static const char *const RESERVED[] = { "CON", "PRN", "AUX", "NUL", "COM0", "LPT0", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7",
    "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9" };

static uint32_t rd_u32le(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static int is_alnum(int c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static int lower(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

static int ieq(const char *a, size_t an, const char *b, size_t bn)   /* ASCII case-insensitive equality, as OrdinalIgnoreCase on this set */
{
    if (an != bn)
        return 0;
    for (size_t i = 0; i < an; i++)
        if (lower((uint8_t)a[i]) != lower((uint8_t)b[i]))
            return 0;
    return 1;
}

static int hexval(int c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }

/* UpdateIds.IsId: 64 lower-case hex characters; decoded into out when given */
static int hex64(const char *s, uint8_t *out)
{
    for (size_t i = 0; i < 32; i++) {
        int hi = hexval((uint8_t)s[2 * i]), lo = hexval((uint8_t)s[2 * i + 1]);
        if (hi < 0 || lo < 0)
            return 0;
        if (out)
            out[i] = (uint8_t)(hi << 4 | lo);
    }
    return s[64] == '\0';
}

/* UpdateIds.IsVersion: 1 to 64 printable ASCII characters */
static int version_ok(const char *s, size_t len)
{
    if (len < 1 || len > 64)
        return 0;
    for (size_t i = 0; i < len; i++)
        if ((uint8_t)s[i] < ' ' || (uint8_t)s[i] > '~')
            return 0;
    return 1;
}

/* ---------------------------------------------------------------- paths */

static int mod_path_ok(const char *path, size_t len)
{
    if (len <= 4 || len > MP_BUNDLE_MAX_PATH || memcmp(path, MOD_PREFIX, 4) != 0)
        return 0;
    for (size_t i = 0; i < len; i++) {
        int c = (uint8_t)path[i];
        if (!is_alnum(c) && c != '.' && c != '_' && c != ' ' && c != '-' && c != '/')
            return 0;
    }
    unsigned parts = 0;
    for (size_t s = 0; s <= len;) {
        size_t e = s;
        while (e < len && path[e] != '/')
            e++;
        if (e == s || path[e - 1] == '.' || path[e - 1] == ' ' || path[s] == ' ')   /* empty part, "..", trailing dot or space */
            return 0;
        size_t stem = s;
        while (stem < e && path[stem] != '.')
            stem++;
        while (stem > s && path[stem - 1] == ' ')
            stem--;
        for (size_t r = 0; r < sizeof RESERVED / sizeof *RESERVED; r++)
            if (ieq(path + s, stem - s, RESERVED[r], strlen(RESERVED[r])))
                return 0;
        if (++parts > MP_BUNDLE_MAX_DEPTH)
            return 0;
        s = e + 1;
    }
    return 1;
}

int mp_bundle_path_kind(const char *path)
{
    if (!path)
        return 0;
    size_t len = 0;
    while (len <= MP_BUNDLE_MAX_PATH && path[len])
        len++;
    if (strcmp(path, MP_BUNDLE_NET_DLL) == 0)
        return MP_BF_NET;
    if (strcmp(path, MP_BUNDLE_LOADER_DLL) == 0)
        return MP_BF_LOADER;
    if (strcmp(path, MP_BUNDLE_NET_SO) == 0)
        return MP_BF_NET_LINUX;
    if (strcmp(path, MP_BUNDLE_LOADER_SO) == 0)
        return MP_BF_LOADER_LINUX;
    return mod_path_ok(path, len) ? MP_BF_MOD : 0;
}

/* ---------------------------------------------------------------- header */

int mp_bundle_head_length(const uint8_t *prefix, size_t n)
{
    if (!prefix)
        return MP_E_ARG;
    if (n < MP_BUNDLE_PREAMBLE)
        return MP_E_AGAIN;
    if (memcmp(prefix, MP_BUNDLE_MAGIC, 8) != 0)
        return MP_E_FORMAT;
    uint32_t len = rd_u32le(prefix + 8);
    if (len < 1 || len > MP_BUNDLE_MAX_MANIFEST)
        return MP_E_FORMAT;
    return (int)(MP_BUNDLE_PREAMBLE + len + MP_ED25519_SIG);
}

static int bad(mp_bundle *b, const char *why) { b->why = why; return MP_E_FORMAT; }

/* the elements of the "files" array: p[*pos, end) lies inside a value mp_json_check accepted; 1 = element at [*s, *e),
 * 0 = end of the array, an error code if the bytes are not what a checked array holds */
static int array_next(const uint8_t *p, size_t end, size_t *pos, size_t *s, size_t *e)
{
    size_t i = *pos;
    while (i < end && (p[i] == ' ' || p[i] == '\t' || p[i] == '\r' || p[i] == '\n'))
        i++;
    if (i >= end)
        return MP_E_FORMAT;
    if (p[i] == ']')
        return 0;
    if (p[i] != '{')
        return MP_E_FORMAT;
    size_t start = i;
    unsigned depth = 0;
    int in_str = 0;
    for (; i < end; i++) {
        uint8_t c = p[i];
        if (in_str) {
            if (c == '\\')
                i++;
            else if (c == '"')
                in_str = 0;
        } else if (c == '"') {
            in_str = 1;
        } else if (c == '{' || c == '[') {
            depth++;
        } else if ((c == '}' || c == ']') && --depth == 0) {
            i++;
            break;
        }
    }
    if (depth != 0 || i > end)
        return MP_E_FORMAT;
    *s = start;
    *e = i;
    while (i < end && (p[i] == ' ' || p[i] == '\t' || p[i] == '\r' || p[i] == '\n'))
        i++;
    if (i < end && p[i] == ',')
        i++;
    *pos = i;
    return 1;
}

static int parse_file(mp_bundle *b, const uint8_t *p, size_t n, mp_bundle_file *f)
{
    static const char *const names[3] = { "path", "size", "sha256" };
    mp_json_val v[3];
    char hash[65];
    int64_t size;
    if (mp_json_check(p, n, MP_JSON_UNIQUE_KEYS, names, 3, v) != MP_OK || v[0].type != MP_JSON_STRING || v[1].type != MP_JSON_NUMBER ||
        v[2].type != MP_JSON_STRING)
        return bad(b, "manifest is malformed");
    if (mp_json_str(p, &v[0], f->path, sizeof f->path) < 0)
        return bad(b, "path not allowed");
    if (mp_json_int(p, &v[1], 0, (int64_t)MP_MAX_UPDATE_BUNDLE_BYTES, &size) != MP_OK)
        return bad(b, "bundle is too big");
    if (mp_json_str(p, &v[2], hash, sizeof hash) != 64 || !hex64(hash, f->sha256))
        return bad(b, "a hash is not 64 lower-case hex characters");
    f->size = (uint64_t)size;
    f->kind = (uint8_t)mp_bundle_path_kind(f->path);
    if (!f->kind)
        return bad(b, "path not allowed");
    return MP_OK;
}

/* UpdateBundle.CheckManifest, the part about the file list */
static int check_files(mp_bundle *b)
{
    uint64_t sum = 0;
    int have_mod_manifest = 0;
    for (uint32_t i = 0; i < b->file_count; i++) {
        const mp_bundle_file *f = &b->files[i];
        size_t fl = strlen(f->path);
        sum += f->size;
        if (sum > MP_MAX_UPDATE_BUNDLE_BYTES)
            return bad(b, "bundle is too big");
        have_mod_manifest |= strcmp(f->path, MOD_MANIFEST) == 0;
        b->has_net |= f->kind == MP_BF_NET;
        b->has_loader |= f->kind == MP_BF_LOADER;
        for (uint32_t j = 0; j < b->file_count; j++) {
            const mp_bundle_file *o = &b->files[j];
            size_t ol = strlen(o->path);
            if (j > i && ieq(f->path, fl, o->path, ol))
                return bad(b, "path twice");
            if (j != i && ol > fl && o->path[fl] == '/' && ieq(f->path, fl, o->path, fl))
                return bad(b, "a path is both a file and a folder");
        }
    }
    if (!have_mod_manifest)
        return bad(b, "mod/manifest.json is missing");
    if (b->data_offset + sum > MP_MAX_UPDATE_BUNDLE_BYTES)   /* the file as a whole, header included: what the receiver is told to expect */
        return bad(b, "bundle is too big");
    b->total_length = b->data_offset + sum;
    return MP_OK;
}

static int momi_ok(mp_bundle *b, const uint8_t *p, const mp_json_val *mv)
{
    static const char *const names[4] = { "version", "file", "url", "sha256" };
    mp_json_val v[4];
    char hash[65];
    if (mv->type != MP_JSON_OBJECT || mp_json_check(p + mv->off, mv->len, MP_JSON_UNIQUE_KEYS, names, 4, v) != MP_OK)
        return bad(b, "manifest is malformed");
    for (int i = 0; i < 4; i++)
        if (v[i].type != MP_JSON_STRING)
            return bad(b, "manifest is malformed");
    const uint8_t *q = p + mv->off;
    int vl = mp_json_str(q, &v[0], b->momi_version, sizeof b->momi_version);
    int fl = mp_json_str(q, &v[1], b->momi_file, sizeof b->momi_file);
    int ul = mp_json_str(q, &v[2], b->momi_url, sizeof b->momi_url);
    int hl = mp_json_str(q, &v[3], hash, sizeof hash);
    if (vl < 0 || fl < 0 || ul < 0 || hl != 64 || !hex64(hash, b->momi_sha256) || !version_ok(b->momi_version, (size_t)vl) ||
        fl < 1 || b->momi_file[0] == '.' || (size_t)ul > 300 || strncmp(b->momi_url, MOMI_URL_PREFIX, strlen(MOMI_URL_PREFIX)) != 0)
        return bad(b, "momi entry is not acceptable");
    for (int i = 0; i < fl; i++) {
        int c = (uint8_t)b->momi_file[i];
        if (!is_alnum(c) && c != '.' && c != '-' && c != '_')
            return bad(b, "momi entry is not acceptable");
    }
    return MP_OK;
}

static int files_ok(mp_bundle *b, const uint8_t *p, const mp_json_val *fv)
{
    size_t pos = (size_t)fv->off + 1, end = (size_t)fv->off + fv->len, s, e;
    if (fv->type != MP_JSON_ARRAY || fv->len < 2)
        return bad(b, "manifest is malformed");
    for (int r; (r = array_next(p, end, &pos, &s, &e)) == 1;) {
        if (b->file_count >= MP_BUNDLE_MAX_FILES) {
            b->why = "a bundle holds 1 to 500 files";
            return MP_E_LIMIT;
        }
        if ((r = parse_file(b, p + s, e - s, &b->files[b->file_count])) != MP_OK)
            return r;
        b->file_count++;
    }
    if (b->file_count < 1)
        return bad(b, "a bundle holds 1 to 500 files");
    return check_files(b);
}

/* the manifest JSON, signature already checked: UpdateBundle.ParseManifest + CheckManifest */
static int manifest_ok(mp_bundle *b, const uint8_t *p, size_t n)
{
    static const char *const names[] = { "format", "seq", "version", "dryRun", "modTree", "abi", "files", "momi", "channel" };
    enum { F_FORMAT, F_SEQ, F_VERSION, F_DRY, F_TREE, F_ABI, F_FILES, F_MOMI, F_CHANNEL, F_COUNT };
    mp_json_val v[F_COUNT];
    char tree[65];
    int64_t x;
    if (mp_json_check(p, n, MP_JSON_UNIQUE_KEYS, names, F_COUNT, v) != MP_OK)
        return bad(b, "manifest is malformed");
    if (mp_json_int(p, &v[F_FORMAT], MP_BUNDLE_FORMAT_NATIVE, MP_BUNDLE_FORMAT_NATIVE, &x) != MP_OK)
        return bad(b, "unsupported manifest format");
    b->format = (int)x;
    if (mp_json_int(p, &v[F_SEQ], 1, MP_BUNDLE_MAX_SEQ, &b->seq) != MP_OK)
        return bad(b, "seq must be 1 or more");
    int vl = mp_json_str(p, &v[F_VERSION], b->version, sizeof b->version);
    if (vl < 0 || !version_ok(b->version, (size_t)vl))
        return bad(b, "version must be 1 to 64 printable ASCII characters");
    b->dry_run = v[F_DRY].type == MP_JSON_TRUE;
    if (v[F_CHANNEL].type == MP_JSON_NONE)
        memcpy(b->channel, "stable", 7);
    else if (mp_json_str(p, &v[F_CHANNEL], b->channel, sizeof b->channel) < 0 || (strcmp(b->channel, "stable") != 0 && strcmp(b->channel, "beta") != 0))
        return bad(b, "unknown channel");
    if (mp_json_str(p, &v[F_TREE], tree, sizeof tree) != 64 || !hex64(tree, b->mod_tree))
        return bad(b, "a hash is not 64 lower-case hex characters");
    if (mp_json_int(p, &v[F_ABI], 1, MP_BUNDLE_MAX_ABI, &x) != MP_OK)
        return bad(b, "abi must be 1 to 65535");
    b->abi = (uint32_t)x;
    int r = files_ok(b, p, &v[F_FILES]);
    return r != MP_OK ? r : momi_ok(b, p, &v[F_MOMI]);
}

static int open_head(mp_bundle *b, const uint8_t *prefix, size_t n, const uint8_t *pub)
{
    if (!b || !prefix)
        return MP_E_ARG;
    memset(b, 0, sizeof *b);
    b->why = "";
    int total = mp_bundle_head_length(prefix, n);
    if (total == MP_E_AGAIN) {
        b->why = "bundle header is incomplete";
        return MP_E_AGAIN;
    }
    if (total < 0) {
        b->why = "not an update bundle";
        return MP_E_FORMAT;
    }
    if ((size_t)total > n) {
        b->why = "bundle header is incomplete";
        return MP_E_AGAIN;
    }
    if (!pub) {
        b->why = "no update key is built into this build";
        return MP_E_AUTH;
    }
    size_t signed_len = (size_t)total - MP_ED25519_SIG;
    memcpy(b->scratch, SIGN_DOMAIN, SIGN_DOMAIN_LEN);
    memcpy(b->scratch + SIGN_DOMAIN_LEN, prefix, signed_len);
    if (mp_ed25519_check(prefix + signed_len, pub, b->scratch, SIGN_DOMAIN_LEN + signed_len) != MP_OK) {
        b->why = "signature does not match";
        return MP_E_AUTH;
    }
    b->data_offset = (uint64_t)total;
    int r = manifest_ok(b, prefix + MP_BUNDLE_PREAMBLE, signed_len - MP_BUNDLE_PREAMBLE);
    if (r != MP_OK)
        return r;
    for (uint32_t i = 0; i < b->file_count; i++)
        if (strcmp(b->files[i].path, MOD_MANIFEST) == 0 && b->files[i].size > MP_BUNDLE_MOD_MANIFEST_MAX)
            return bad(b, "mod/manifest.json is unreadable");
    br_sha256_init(&b->id_hash);
    br_sha256_update(&b->id_hash, prefix, (size_t)total);
    return MP_OK;
}

/* A bundle that was not accepted has no files, so a scan of it stops at once and never reaches a sink. */
int mp_bundle_open(mp_bundle *b, const uint8_t *prefix, size_t n, const uint8_t *pub)
{
    int r = open_head(b, prefix, n, pub);
    if (r != MP_OK && r != MP_E_ARG)
        b->file_count = 0;
    return r;
}

/* ---------------------------------------------------------------- scan */

/* UpdateBundle.CheckModManifest: the mod names itself and the version the bundle is signed for */
static int mod_manifest_ok(mp_bundle *b)
{
    static const char *const names[2] = { "name", "version" };
    mp_json_val v[2];
    char ver[65];
    if (mp_json_check(b->scratch, b->aux_len, 0, names, 2, v) != MP_OK)
        return bad(b, "mod/manifest.json is unreadable");
    if (!mp_json_str_eq(b->scratch, &v[0], "Multiplayer") || mp_json_str(b->scratch, &v[1], ver, sizeof ver) < 0 ||
        strcmp(ver, b->version) != 0)
        return bad(b, "mod/manifest.json does not name the Multiplayer mod in this version");
    return MP_OK;
}

static int stop(mp_bundle *b, const mp_bundle_sink *sink, int r)
{
    if (b->file_open && !b->file_skip && sink)
        (void)sink->close(sink->ctx, 0);
    b->file_open = 0;
    b->scan = -1;
    b->fail_file = b->file;
    return r;
}

/* hash held: the file is complete, tell the sink */
static int file_done(mp_bundle *b, const mp_bundle_sink *sink)
{
    const mp_bundle_file *f = &b->files[b->file];
    uint8_t h[MP_SHA256_BYTES];
    br_sha256_out(&b->file_hash, h);
    if (memcmp(h, f->sha256, sizeof h) != 0)
        return bad(b, "hash of a file does not match");
    if (strcmp(f->path, MOD_MANIFEST) == 0) {
        b->aux_len = (uint32_t)f->size;
        int r = mod_manifest_ok(b);
        if (r != MP_OK)
            return r;
    }
    if (!b->file_skip) {
        int r = sink->close(sink->ctx, 1);
        b->file_open = 0;           /* closed, with whatever result: stop() must not close it again */
        if (r < 0) {
            b->why = "a file cannot be written";
            return r;
        }
    }
    b->file_open = 0;
    return MP_OK;
}

static int file_begin(mp_bundle *b, const mp_bundle_sink *sink)
{
    const mp_bundle_file *f = &b->files[b->file];
    b->file_skip = 1;
    if (sink) {
        int r = sink->open(sink->ctx, f);
        if (r < 0) {
            b->why = "a file cannot be created";
            return r;
        }
        b->file_skip = r > 0;
    }
    br_sha256_init(&b->file_hash);
    b->in_file = 0;
    b->file_open = 1;
    return MP_OK;
}

int mp_bundle_scan(mp_bundle *b, mp_bundle_read_fn rd, void *rd_ctx, const mp_bundle_sink *sink, uint64_t budget)
{
    uint8_t buf[SCAN_STEP];
    if (!b || !rd || (sink && (!sink->open || !sink->write || !sink->close)))
        return MP_E_ARG;
    if (b->scan == 2 || b->scan < 0 || b->file_count == 0)
        return MP_E_STATE;
    if (b->scan == 0) {
        b->scan = 1;
        b->pos = b->data_offset;
    }
    while (b->file < b->file_count) {
        const mp_bundle_file *f = &b->files[b->file];
        int r;
        if (!b->file_open && (r = file_begin(b, sink)) != MP_OK)
            return stop(b, sink, r);
        while (b->in_file < f->size) {
            if (budget == 0)
                return MP_E_AGAIN;
            uint64_t want = f->size - b->in_file;
            want = want > budget ? budget : want;
            want = want > sizeof buf ? sizeof buf : want;
            if ((r = rd(rd_ctx, b->pos, buf, (size_t)want)) != MP_OK) {
                b->why = "the bundle cannot be read";
                return stop(b, sink, r);
            }
            br_sha256_update(&b->file_hash, buf, (size_t)want);
            br_sha256_update(&b->id_hash, buf, (size_t)want);
            if (f->kind == MP_BF_MOD && strcmp(f->path, MOD_MANIFEST) == 0)
                memcpy(b->scratch + b->in_file, buf, (size_t)want);
            if (!b->file_skip && (r = sink->write(sink->ctx, buf, (size_t)want)) != MP_OK) {
                b->why = "a file cannot be written";
                return stop(b, sink, r < 0 ? r : MP_E_IO);
            }
            b->in_file += want;
            b->pos += want;
            budget -= want;
        }
        if ((r = file_done(b, sink)) != MP_OK)
            return stop(b, sink, r);
        b->file++;
    }
    br_sha256_out(&b->id_hash, b->id);
    b->scan = 2;
    return MP_OK;
}

void mp_bundle_id_hex(const mp_bundle *b, char out[65])
{
    static const char HEX[] = "0123456789abcdef";
    for (size_t i = 0; i < MP_SHA256_BYTES; i++) {
        out[2 * i] = HEX[b->id[i] >> 4];
        out[2 * i + 1] = HEX[b->id[i] & 15];
    }
    out[64] = '\0';
}
