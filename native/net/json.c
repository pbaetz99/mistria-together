/* Flat JSON checker, see json.h. Containers are tracked in a 64-bit mask (bit d set: the container at depth d + 1 is an
 * object), so nesting costs no stack and no recursion. */
#include "json.h"
#include "mp_err.h"
#include "mp_limits.h"
#include <string.h>

_Static_assert(MP_JSON_MAX_DEPTH <= 64u, "the container mask has 64 bits");
_Static_assert(MP_MAX_JSON_BYTES < 0x7fffffffu, "offsets fit uint32_t");

static int is_ws(uint8_t c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }
static int is_digit(uint8_t c) { return c >= '0' && c <= '9'; }

static int hex4(const uint8_t *p)
{
    int v = 0;
    for (int k = 0; k < 4; k++) {
        uint8_t c = p[k];
        int d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (d < 0)
            return -1;
        v = v * 16 + d;
    }
    return v;
}

/* Length of the strict UTF-8 sequence at p[0..avail) (2 to 4 bytes, no overlong forms, no surrogates, at most U+10FFFF), or 0. */
static uint32_t utf8_len(const uint8_t *p, size_t avail)
{
    uint8_t c = p[0];
    uint32_t len;
    uint8_t lo = 0x80, hi = 0xbf;   /* allowed range of the second byte */
    if (c >= 0xc2 && c <= 0xdf)
        len = 2;
    else if (c >= 0xe0 && c <= 0xef) {
        len = 3;
        if (c == 0xe0) lo = 0xa0;
        if (c == 0xed) hi = 0x9f;
    } else if (c >= 0xf0 && c <= 0xf4) {
        len = 4;
        if (c == 0xf0) lo = 0x90;
        if (c == 0xf4) hi = 0x8f;
    } else
        return 0;
    if (avail < len || p[1] < lo || p[1] > hi)
        return 0;
    for (uint32_t k = 2; k < len; k++)
        if ((p[k] & 0xc0) != 0x80)
            return 0;
    return len;
}

/* p[i] is '"'; on success *end is one past the closing quote. */
static int scan_string(const uint8_t *p, size_t n, size_t i, size_t *end)
{
    size_t k = i + 1;
    while (k < n) {
        uint8_t c = p[k];
        if (c == '"') {
            *end = k + 1;
            return MP_OK;
        }
        if (c < 0x20)
            return MP_E_FORMAT;
        if (c == '\\') {
            if (k + 1 >= n)
                return MP_E_FORMAT;
            uint8_t e = p[k + 1];
            if (e != 'u') {
                if (!strchr("\"\\/bfnrt", e) || e == 0)
                    return MP_E_FORMAT;
                k += 2;
                continue;
            }
            int u = k + 6 <= n ? hex4(p + k + 2) : -1;
            if (u < 0 || (u >= 0xdc00 && u <= 0xdfff))
                return MP_E_FORMAT;
            k += 6;
            if (u >= 0xd800 && u <= 0xdbff) {   /* a high surrogate needs its low half right after it */
                int lo = k + 6 <= n && p[k] == '\\' && p[k + 1] == 'u' ? hex4(p + k + 2) : -1;
                if (lo < 0xdc00 || lo > 0xdfff)
                    return MP_E_FORMAT;
                k += 6;
            }
            continue;
        }
        if (c < 0x80) {
            k++;
            continue;
        }
        uint32_t len = utf8_len(p + k, n - k);
        if (!len)
            return MP_E_FORMAT;
        k += len;
    }
    return MP_E_FORMAT;
}

static int scan_number(const uint8_t *p, size_t n, size_t i, size_t *end)
{
    size_t k = i;
    if (p[k] == '-')
        k++;
    if (k >= n || !is_digit(p[k]))
        return MP_E_FORMAT;
    if (p[k] == '0')
        k++;
    else
        while (k < n && is_digit(p[k]))
            k++;
    if (k < n && p[k] == '.') {
        k++;
        if (k >= n || !is_digit(p[k]))
            return MP_E_FORMAT;
        while (k < n && is_digit(p[k]))
            k++;
    }
    if (k < n && (p[k] == 'e' || p[k] == 'E')) {
        k++;
        if (k < n && (p[k] == '+' || p[k] == '-'))
            k++;
        if (k >= n || !is_digit(p[k]))
            return MP_E_FORMAT;
        while (k < n && is_digit(p[k]))
            k++;
    }
    *end = k;
    return MP_OK;
}

/* Next code point of a string the checker accepted; *i walks from after the opening quote, the caller stops at the closing one. */
static uint32_t cp_next(const uint8_t *p, uint32_t *i)
{
    uint8_t c = p[*i];
    if (c == '\\') {
        uint8_t e = p[*i + 1];
        *i += 2;
        switch (e) {
        case 'b': return 8;
        case 'f': return 12;
        case 'n': return 10;
        case 'r': return 13;
        case 't': return 9;
        case 'u': break;
        default: return e;   /* " \ / */
        }
        uint32_t u = (uint32_t)hex4(p + *i);
        *i += 4;
        if (u >= 0xd800 && u <= 0xdbff) {
            uint32_t lo = (uint32_t)hex4(p + *i + 2);
            *i += 6;
            u = 0x10000u + ((u - 0xd800u) << 10) + (lo - 0xdc00u);
        }
        return u;
    }
    if (c < 0x80) {
        *i += 1;
        return c;
    }
    if (c < 0xe0) {
        *i += 2;
        return (uint32_t)(c & 0x1f) << 6 | (p[*i - 1] & 0x3fu);
    }
    if (c < 0xf0) {
        *i += 3;
        return (uint32_t)(c & 0x0f) << 12 | (uint32_t)(p[*i - 2] & 0x3f) << 6 | (p[*i - 1] & 0x3fu);
    }
    *i += 4;
    return (uint32_t)(c & 0x07) << 18 | (uint32_t)(p[*i - 3] & 0x3f) << 12 | (uint32_t)(p[*i - 2] & 0x3f) << 6 | (p[*i - 1] & 0x3fu);
}

static uint32_t utf8_put(uint32_t cp, uint8_t out[4])
{
    if (cp < 0x80) { out[0] = (uint8_t)cp; return 1; }
    if (cp < 0x800) { out[0] = (uint8_t)(0xc0 | cp >> 6); out[1] = (uint8_t)(0x80 | (cp & 0x3f)); return 2; }
    if (cp < 0x10000) {
        out[0] = (uint8_t)(0xe0 | cp >> 12); out[1] = (uint8_t)(0x80 | (cp >> 6 & 0x3f)); out[2] = (uint8_t)(0x80 | (cp & 0x3f));
        return 3;
    }
    out[0] = (uint8_t)(0xf0 | cp >> 18); out[1] = (uint8_t)(0x80 | (cp >> 12 & 0x3f));
    out[2] = (uint8_t)(0x80 | (cp >> 6 & 0x3f)); out[3] = (uint8_t)(0x80 | (cp & 0x3f));
    return 4;
}

/* Decoded equality of two checked string tokens (escaped and raw spellings of the same text are equal). */
static int key_eq(const uint8_t *p, uint32_t a, uint32_t alen, uint32_t b, uint32_t blen)
{
    uint32_t ia = a + 1, ib = b + 1, ea = a + alen - 1, eb = b + blen - 1;
    while (ia < ea && ib < eb)
        if (cp_next(p, &ia) != cp_next(p, &ib))
            return 0;
    return ia == ea && ib == eb;
}

static uint32_t key_hash(const uint8_t *p, uint32_t off, uint32_t len)
{
    uint32_t h = 2166136261u, i = off + 1, e = off + len - 1;
    while (i < e)
        h = (h ^ cp_next(p, &i)) * 16777619u;
    return h;
}

static int lit_eq(const uint8_t *p, uint32_t off, uint32_t len, const char *lit)
{
    uint32_t i = off + 1, e = off + len - 1;
    size_t j = 0;
    while (i < e) {
        uint8_t u[4];
        uint32_t m = utf8_put(cp_next(p, &i), u);
        for (uint32_t k = 0; k < m; k++, j++)
            if (lit[j] == 0 || lit[j] != (char)u[k])   /* lit ended first, also for an escaped \u0000 */
                return 0;
    }
    return lit[j] == 0;
}

enum { ST_VALUE, ST_VALUE_OR_END, ST_KEY, ST_KEY_OR_END, ST_COLON, ST_NEXT };

typedef struct top_key { uint32_t off, len, hash; } top_key;

/* A string, number or literal at p[i]: its MP_JSON_* type and *end, or MP_JSON_NONE. */
static int scan_scalar(const uint8_t *p, size_t n, size_t i, size_t *end)
{
    uint8_t c = p[i];
    if (c == '"')
        return scan_string(p, n, i, end) == MP_OK ? MP_JSON_STRING : MP_JSON_NONE;
    if (c == '-' || is_digit(c))
        return scan_number(p, n, i, end) == MP_OK ? MP_JSON_NUMBER : MP_JSON_NONE;
    static const struct { const char *s; size_t len; int type; } lit[] = {
        { "true", 4, MP_JSON_TRUE }, { "false", 5, MP_JSON_FALSE }, { "null", 4, MP_JSON_NULL },
    };
    for (size_t k = 0; k < sizeof lit / sizeof lit[0]; k++)
        if (n - i >= lit[k].len && !memcmp(p + i, lit[k].s, lit[k].len)) {
            *end = i + lit[k].len;
            return lit[k].type;
        }
    return MP_JSON_NONE;
}

/* A key of the root object at [off, off + len): which wanted name it is (*want, -1 for none), and with MP_JSON_UNIQUE_KEYS
 * whether it came before (MP_E_FORMAT) or is one key too many (MP_E_LIMIT). */
static int note_top_key(const uint8_t *p, uint32_t off, uint32_t len, unsigned flags, const char *const *names, uint32_t count,
                        top_key *keys, uint32_t *nkeys, int *want)
{
    *want = -1;
    for (uint32_t k = 0; k < count; k++)
        if (lit_eq(p, off, len, names[k])) {
            *want = (int)k;
            break;
        }
    if (!(flags & MP_JSON_UNIQUE_KEYS))
        return MP_OK;
    uint32_t h = key_hash(p, off, len);
    for (uint32_t k = 0; k < *nkeys; k++)
        if (keys[k].hash == h && key_eq(p, keys[k].off, keys[k].len, off, len))
            return MP_E_FORMAT;
    if (*nkeys == MP_JSON_MAX_TOP_KEYS)
        return MP_E_LIMIT;
    keys[(*nkeys)++] = (top_key){ off, len, h };
    return MP_OK;
}

int mp_json_check(const uint8_t *p, size_t n, unsigned flags, const char *const *names, uint32_t count, mp_json_val *out)
{
    if (count && (!names || !out))
        return MP_E_ARG;
    for (uint32_t k = 0; k < count; k++)
        out[k] = (mp_json_val){ 0, 0, MP_JSON_NONE };
    if (!p && n)
        return MP_E_ARG;
    if (n > MP_MAX_JSON_BYTES)
        return MP_E_LIMIT;

    top_key keys[MP_JSON_MAX_TOP_KEYS];
    uint32_t nkeys = 0, depth = 0, vstart = 0;
    uint64_t objects = 0;
    int want = -1, st = ST_VALUE, err = MP_OK;
    size_t i = 0;

    while (i < n && is_ws(p[i]))
        i++;
    if (i >= n || p[i] != '{')
        goto fail;
    /* every round consumes at least one byte, so the loop ends after at most n rounds */
    while (i < n) {
        uint8_t c = p[i];
        if (is_ws(c)) {
            i++;
            continue;
        }
        int type = MP_JSON_NONE;
        size_t end = i + 1;
        switch (st) {
        case ST_VALUE:
        case ST_VALUE_OR_END:
            if (st == ST_VALUE_OR_END && c == ']')
                goto close;
            if (depth == 1)
                vstart = (uint32_t)i;
            if (c == '{' || c == '[') {
                if (depth == MP_JSON_MAX_DEPTH) {
                    err = MP_E_LIMIT;
                    goto fail;
                }
                objects = c == '{' ? objects | (1ull << depth) : objects & ~(1ull << depth);
                depth++;
                i++;
                st = c == '{' ? ST_KEY_OR_END : ST_VALUE_OR_END;
                continue;
            }
            if ((type = scan_scalar(p, n, i, &end)) == MP_JSON_NONE)
                goto fail;
            i = end;
            goto value_done;
        case ST_KEY:
        case ST_KEY_OR_END:
            if (st == ST_KEY_OR_END && c == '}')
                goto close;
            if (c != '"' || scan_string(p, n, i, &end) != MP_OK)
                goto fail;
            if (depth == 1 && (flags & MP_JSON_UNIQUE_KEYS) && end - i > MP_JSON_MAX_TOP_KEY_BYTES + 2) {
                err = MP_E_LIMIT;
                goto fail;
            }
            if (depth == 1 &&
                (err = note_top_key(p, (uint32_t)i, (uint32_t)(end - i), flags, names, count, keys, &nkeys, &want)) != MP_OK)
                goto fail;
            i = end;
            st = ST_COLON;
            continue;
        case ST_COLON:
            if (c != ':')
                goto fail;
            i++;
            st = ST_VALUE;
            continue;
        default: /* ST_NEXT */
            if (c == ',') {
                i++;
                st = objects >> (depth - 1) & 1u ? ST_KEY : ST_VALUE;
                continue;
            }
            if (c == (objects >> (depth - 1) & 1u ? '}' : ']'))
                goto close;
            goto fail;
        }
    close:
        type = objects >> (depth - 1) & 1u ? MP_JSON_OBJECT : MP_JSON_ARRAY;
        depth--;
        i++;
    value_done:
        if (depth == 0) {   /* the root object closed: only white space may follow */
            while (i < n && is_ws(p[i]))
                i++;
            if (i != n)
                goto fail;
            return MP_OK;
        }
        if (depth == 1 && want >= 0) {
            out[want] = (mp_json_val){ vstart, (uint32_t)(i - vstart), type };
            want = -1;
        }
        st = ST_NEXT;
    }
fail:
    for (uint32_t k = 0; k < count; k++)
        out[k] = (mp_json_val){ 0, 0, MP_JSON_NONE };
    return err == MP_OK ? MP_E_FORMAT : err;
}

/* Splits a checked number into sign, digit runs and exponent: value = 0.D * 10^point, D = int digits then fraction digits. */
typedef struct num_parts {
    int neg;
    uint32_t ib, ie, fb, fe;   /* [ib, ie) integer digits, [fb, fe) fraction digits */
    int64_t point;             /* digits of D before the decimal point after the exponent; clamped to +-2^40 */
    int has_frac_or_exp;
} num_parts;

static void num_split(const uint8_t *p, const mp_json_val *v, num_parts *s)
{
    uint32_t k = v->off, e = v->off + v->len;
    s->neg = p[k] == '-';
    k += (uint32_t)s->neg;
    s->ib = k;
    while (k < e && is_digit(p[k]))
        k++;
    s->ie = s->fb = s->fe = k;
    s->has_frac_or_exp = k < e;
    if (k < e && p[k] == '.') {
        s->fb = ++k;
        while (k < e && is_digit(p[k]))
            k++;
        s->fe = k;
    }
    int64_t ex = 0;
    if (k < e) {   /* e or E */
        int eneg = p[++k] == '-';
        if (p[k] == '+' || p[k] == '-')
            k++;
        for (; k < e; k++)
            if (ex < (1ll << 40))
                ex = ex * 10 + (p[k] - '0');
        ex = eneg ? -ex : ex;
    }
    s->point = (int64_t)(s->ie - s->ib) + ex;
}

static uint8_t num_digit(const uint8_t *p, const num_parts *s, uint64_t idx)
{
    uint64_t ni = s->ie - s->ib;
    if (idx < ni)
        return (uint8_t)(p[s->ib + idx] - '0');
    idx -= ni;
    return idx < (uint64_t)(s->fe - s->fb) ? (uint8_t)(p[s->fb + idx] - '0') : 0;
}

static int64_t clamp(int neg, uint64_t mag, int sat, int64_t lo, int64_t hi)
{
    if (!neg)
        return sat || mag > (uint64_t)hi ? hi : (int64_t)mag;
    uint64_t lim = lo < 0 ? (uint64_t)(-(lo + 1)) + 1u : 0;
    if (sat || mag > lim)
        return lo;
    return mag == 0 ? 0 : (int64_t)(0 - mag);   /* mag <= 2^63 here */
}

int mp_json_int(const uint8_t *p, const mp_json_val *v, int64_t lo, int64_t hi, int64_t *out)
{
    if (!p || !v || !out || lo > hi)
        return MP_E_ARG;
    if (v->type != MP_JSON_NUMBER)
        return MP_E_FORMAT;
    num_parts s;
    num_split(p, v, &s);
    if (s.has_frac_or_exp)
        return MP_E_FORMAT;
    uint64_t mag = 0;
    for (uint32_t k = s.ib; k < s.ie; k++) {
        uint8_t d = (uint8_t)(p[k] - '0');
        if (mag > (UINT64_MAX - d) / 10u)
            return MP_E_LIMIT;
        mag = mag * 10u + d;
    }
    if (mag > (s.neg ? (uint64_t)INT64_MAX + 1u : (uint64_t)INT64_MAX))
        return MP_E_LIMIT;
    int64_t r = clamp(s.neg, mag, 0, INT64_MIN, INT64_MAX);
    if (r < lo || r > hi)
        return MP_E_LIMIT;
    *out = r;
    return MP_OK;
}

int mp_json_trunc(const uint8_t *p, const mp_json_val *v, int64_t lo, int64_t hi, int64_t *out)
{
    if (!p || !v || !out || lo > hi)
        return MP_E_ARG;
    if (v->type != MP_JSON_NUMBER)
        return MP_E_FORMAT;
    num_parts s;
    num_split(p, v, &s);
    uint64_t ndig = (uint64_t)(s.ie - s.ib) + (s.fe - s.fb), mag = 0;
    int sat = 0;
    /* integer part = the first point digits of D, zeros after its end; stops at 20 digits past a non-zero one (saturated) */
    for (int64_t idx = 0; idx < s.point && !sat; idx++) {
        if ((uint64_t)idx >= ndig && mag == 0)
            break;
        uint8_t d = num_digit(p, &s, (uint64_t)idx);
        if (mag > (UINT64_MAX - d) / 10u)
            sat = 1;
        else
            mag = mag * 10u + d;
    }
    *out = clamp(s.neg, mag, sat, lo, hi);
    return MP_OK;
}

int mp_json_nonzero(const uint8_t *p, const mp_json_val *v)
{
    if (!p || !v || v->type != MP_JSON_NUMBER)
        return 0;
    num_parts s;
    num_split(p, v, &s);
    uint64_t ndig = (uint64_t)(s.ie - s.ib) + (s.fe - s.fb);
    for (uint64_t idx = 0; idx < ndig; idx++)
        if (num_digit(p, &s, idx))   /* leading digit idx: value is about 10^(point - idx - 1) */
            return s.point - (int64_t)idx - 1 >= -324;
    return 0;
}

int mp_json_str(const uint8_t *p, const mp_json_val *v, char *dst, size_t cap)
{
    if (!p || !v || !dst || cap == 0)
        return MP_E_ARG;
    dst[0] = 0;
    if (v->type != MP_JSON_STRING)
        return MP_E_FORMAT;
    uint32_t i = v->off + 1, e = v->off + v->len - 1;
    size_t j = 0;
    while (i < e) {
        uint8_t u[4];
        uint32_t cp = cp_next(p, &i), m = utf8_put(cp, u);
        if (cp == 0) {
            dst[0] = 0;
            return MP_E_FORMAT;
        }
        if (m > cap - 1 - j) {
            dst[0] = 0;
            return MP_E_LIMIT;
        }
        memcpy(dst + j, u, m);
        j += m;
    }
    dst[j] = 0;
    return (int)j;
}

int mp_json_str_eq(const uint8_t *p, const mp_json_val *v, const char *lit)
{
    return p && v && lit && v->type == MP_JSON_STRING && lit_eq(p, v->off, v->len, lit);
}

/* char.IsWhiteSpace; a code point above U+FFFF is never white space */
static int is_space_cp(uint32_t c)
{
    return (c >= 9 && c <= 13) || c == 0x20 || c == 0x85 || c == 0xa0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200a) ||
           c == 0x2028 || c == 0x2029 || c == 0x202f || c == 0x205f || c == 0x3000;
}

int mp_json_str_blank(const uint8_t *p, const mp_json_val *v)
{
    if (!p || !v || v->type != MP_JSON_STRING)
        return 0;
    uint32_t i = v->off + 1, e = v->off + v->len - 1;
    while (i < e)
        if (!is_space_cp(cp_next(p, &i)))
            return 0;
    return 1;
}
