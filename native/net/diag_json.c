/* JSON of the diag reports as System.Text.Json writes it (JsonSerializer on a JsonNode, the default encoder), see diag_int.h:
 * compact, numbers as they came, every string and property name decoded and escaped anew. Walks with counters, no recursion. */
#include "diag_int.h"
#include "mp_err.h"
#include <string.h>

void mp_dg_raw(mp_dg_w *w, const void *s, size_t k)
{
    if (w->n + k <= w->cap)
        memcpy(w->p + w->n, s, k);
    w->n += k;
}

void mp_dg_lit(mp_dg_w *w, const char *s) { mp_dg_raw(w, s, strlen(s)); }

static void w_u(mp_dg_w *w, uint32_t unit)
{
    static const char hex[] = "0123456789ABCDEF";
    char e[6] = { '\\', 'u', hex[unit >> 12 & 15], hex[unit >> 8 & 15], hex[unit >> 4 & 15], hex[unit & 15] };
    mp_dg_raw(w, e, 6);
}

/* JavaScriptEncoder.Default: ASCII without " & ' + < > ` \ and the control characters stays, the rest is \uXXXX */
static void w_cp(mp_dg_w *w, uint32_t cp)
{
    static const char shorts[] = "btn\0fr";   /* \b 8, \t 9, \n 10, 11 has none, \f 12, \r 13 */
    char e[2] = { '\\', '\\' };
    if (cp >= 0x10000) {
        w_u(w, 0xd800 + ((cp - 0x10000) >> 10));
        w_u(w, 0xdc00 + ((cp - 0x10000) & 0x3ff));
    } else if (cp == '\\')
        mp_dg_raw(w, e, 2);
    else if (cp >= 8 && cp <= 13 && shorts[cp - 8]) {
        e[1] = shorts[cp - 8];
        mp_dg_raw(w, e, 2);
    } else if (cp < 0x20 || cp >= 0x7f || cp == '"' || cp == '&' || cp == '\'' || cp == '+' || cp == '<' || cp == '>' || cp == '`')
        w_u(w, cp);
    else {
        e[0] = (char)cp;
        mp_dg_raw(w, e, 1);
    }
}

void mp_dg_str(mp_dg_w *w, const uint8_t *utf8, size_t n)
{
    uint32_t cp;
    mp_dg_raw(w, "\"", 1);
    for (size_t i = 0; i < n;) {
        unsigned k = mp_dg_u8(utf8 + i, n - i, &cp);
        if (k == 0) {   /* not from here: every caller passes valid UTF-8 */
            cp = 0xfffd;
            k = 1;
        }
        w_cp(w, cp);
        i += k;
    }
    mp_dg_raw(w, "\"", 1);
}

void mp_dg_scrubbed(mp_dg_w *w, const uint8_t *utf8, size_t n, const mp_dg_scrub *sc)
{
    int k = mp_diag_scrub(sc->b, sc->c, sc->cap, utf8, n, sc->user, sc->ip, sc->code);
    mp_dg_str(w, sc->b, k < 0 ? 10 : (size_t)k);   /* too long for the scratch: "<scrubbed>" stands there */
}

static int ws(uint8_t c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }

size_t mp_dg_ws(const uint8_t *p, size_t n, size_t i)
{
    while (i < n && ws(p[i]))
        i++;
    return i;
}

/* the end of the string whose opening quote is at i */
static size_t str_end(const uint8_t *p, size_t n, size_t i)
{
    for (i++; i < n && p[i] != '"';)
        i += p[i] == '\\' ? 2 : 1;
    return i < n ? i + 1 : n;
}

size_t mp_dg_skip(const uint8_t *p, size_t n, size_t i)
{
    unsigned depth = 0;
    if (i >= n)
        return n;
    if (p[i] == '"')
        return str_end(p, n, i);
    if (p[i] != '{' && p[i] != '[') {
        while (i < n && !ws(p[i]) && p[i] != ',' && p[i] != '}' && p[i] != ']')
            i++;
        return i;
    }
    while (i < n) {
        uint8_t c = p[i];
        if (c == '"') {
            i = str_end(p, n, i);
            continue;
        }
        if (c == '{' || c == '[')
            depth++;
        else if ((c == '}' || c == ']') && --depth == 0)
            return i + 1;
        i++;
    }
    return n;
}

unsigned mp_dg_depth(const uint8_t *p, size_t n)
{
    unsigned depth = 0, max = 0;
    for (size_t i = 0; i < n;) {
        uint8_t c = p[i];
        if (c == '"') {
            i = str_end(p, n, i);
            continue;
        }
        if (c == '{' || c == '[') {
            if (++depth > max)
                max = depth;
        } else if ((c == '}' || c == ']') && depth)
            depth--;
        i++;
    }
    return max;
}

static int hex4(const uint8_t *p, uint32_t *out)
{
    uint32_t v = 0;
    for (unsigned k = 0; k < 4; k++) {
        uint8_t c = p[k];
        uint32_t d = c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10u : 16u;
        if (d > 15)
            return 0;
        v = v << 4 | d;
    }
    *out = v;
    return 1;
}

/* the next character of a string body p[*i..n); U+FFFD for what mp_json_check would have refused */
static uint32_t js_next(const uint8_t *p, size_t n, size_t *i)
{
    uint32_t cp = 0xfffd, lo;
    if (p[*i] != '\\') {
        unsigned k = mp_dg_u8(p + *i, n - *i, &cp);
        *i += k ? k : 1;
        return k ? cp : 0xfffd;
    }
    if (*i + 1 >= n) {
        *i = n;
        return cp;
    }
    uint8_t c = p[*i + 1];
    *i += 2;
    switch (c) {
    case 'b': return 8;
    case 'f': return 12;
    case 'n': return 10;
    case 'r': return 13;
    case 't': return 9;
    case 'u': break;
    default: return c;   /* " \ / */
    }
    if (*i + 4 > n || !hex4(p + *i, &cp)) {
        *i = n;
        return 0xfffd;
    }
    *i += 4;
    if (cp < 0xd800 || cp > 0xdfff)
        return cp;
    if (cp < 0xdc00 && *i + 6 <= n && p[*i] == '\\' && p[*i + 1] == 'u' && hex4(p + *i + 2, &lo) && lo >= 0xdc00 && lo <= 0xdfff) {
        *i += 6;
        return 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
    }
    return 0xfffd;
}

long mp_dg_unstr(uint8_t *dst, size_t cap, const uint8_t *p, size_t from, size_t to)
{
    size_t o = 0;
    if (to < from + 2)
        return 0;
    for (size_t i = from + 1; i < to - 1;) {
        uint32_t cp = js_next(p, to - 1, &i);
        if (o + 4 > cap)
            return MP_E_FULL;
        if (cp < 0x80)
            dst[o++] = (uint8_t)cp;
        else if (cp < 0x800) {
            dst[o++] = (uint8_t)(0xc0 | cp >> 6);
            dst[o++] = (uint8_t)(0x80 | (cp & 0x3f));
        } else if (cp < 0x10000) {
            dst[o++] = (uint8_t)(0xe0 | cp >> 12);
            dst[o++] = (uint8_t)(0x80 | (cp >> 6 & 0x3f));
            dst[o++] = (uint8_t)(0x80 | (cp & 0x3f));
        } else {
            dst[o++] = (uint8_t)(0xf0 | cp >> 18);
            dst[o++] = (uint8_t)(0x80 | (cp >> 12 & 0x3f));
            dst[o++] = (uint8_t)(0x80 | (cp >> 6 & 0x3f));
            dst[o++] = (uint8_t)(0x80 | (cp & 0x3f));
        }
    }
    return (long)o;
}

void mp_dg_restr(mp_dg_w *w, const uint8_t *p, size_t from, size_t to)
{
    mp_dg_raw(w, "\"", 1);
    for (size_t i = from + 1; to >= from + 2 && i < to - 1;)
        w_cp(w, js_next(p, to - 1, &i));
    mp_dg_raw(w, "\"", 1);
}

void mp_dg_name(mp_dg_w *w, const uint8_t *p, size_t from, size_t to, const mp_dg_scrub *sc)
{
    long k = sc ? mp_dg_unstr(sc->a, sc->cap, p, from, to) : 0;
    size_t m = k > 0 ? mp_dg_secrets(sc->a, (size_t)k) : 0;
    if (k < 0)
        mp_dg_str(w, (const uint8_t *)"<scrubbed>", 10);
    else if (m == (size_t)k)
        mp_dg_restr(w, p, from, to);   /* nothing to remove: the relay's bytes */
    else
        mp_dg_str(w, sc->a, m);
}

int mp_dg_key_is(const uint8_t *p, size_t from, size_t to, const char *name)
{
    size_t i = from + 1;
    if (to < from + 2)
        return 0;
    for (; *name; name++)
        if (i >= to - 1 || js_next(p, to - 1, &i) != (uint8_t)*name)
            return 0;
    return i == to - 1;
}

void mp_dg_value(mp_dg_w *w, const uint8_t *p, size_t from, size_t to, const mp_dg_scrub *sc)
{
    for (size_t i = from; i < to;) {
        uint8_t c = p[i];
        size_t e = i + 1;
        if (ws(c)) {
            i++;
            continue;
        }
        if (c == '"') {
            e = str_end(p, to, i);
            size_t after = mp_dg_ws(p, to, e);
            long k;
            if (!sc || (after < to && p[after] == ':'))   /* a property name */
                mp_dg_name(w, p, i, e, sc);
            else if ((k = mp_dg_unstr(sc->a, sc->cap, p, i, e)) < 0)
                mp_dg_str(w, (const uint8_t *)"<scrubbed>", 10);
            else
                mp_dg_scrubbed(w, sc->a, (size_t)k, sc);
        } else if (c == '{' || c == '}' || c == '[' || c == ']' || c == ',' || c == ':')
            mp_dg_raw(w, &c, 1);
        else {
            e = mp_dg_skip(p, to, i);   /* a number, true, false, null: as it came */
            if (sc && mp_dg_steam_id(p + i, e - i))
                mp_dg_str(w, (const uint8_t *)"<steamid>", 9);
            else
                mp_dg_raw(w, p + i, e - i);
        }
        i = e;
    }
}

void mp_dg_open(mp_dg_it *it, const uint8_t *p, size_t from, size_t to)
{
    it->p = p;
    it->n = to;
    it->obj = from < to && p[from] == '{';
    it->i = from < to ? from + 1 : to;
    it->kf = it->kt = it->vf = it->vt = to;
}

int mp_dg_next(mp_dg_it *it)
{
    const uint8_t *p = it->p;
    size_t n = it->n, i = mp_dg_ws(p, n, it->i);
    if (i < n && p[i] == ',')
        i = mp_dg_ws(p, n, i + 1);
    if (i >= n || p[i] == '}' || p[i] == ']')
        return 0;
    if (it->obj) {
        if (p[i] != '"')
            return 0;
        it->kf = i;
        it->kt = str_end(p, n, i);
        i = mp_dg_ws(p, n, it->kt);
        if (i >= n || p[i] != ':')
            return 0;
        i = mp_dg_ws(p, n, i + 1);
    }
    it->vf = i;
    it->vt = it->i = mp_dg_skip(p, n, i);
    return it->vt > it->vf;
}
