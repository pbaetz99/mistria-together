/* Text of the diag reports as the C# relay treats it, and the cleaning (DiagReporter.Scrub plus key and salt), see diag.h.
 * Each pattern of the relay is matched by hand; the comment above a matcher says why that is the same match. */
#include "diag_int.h"
#include "mp_err.h"
#include <string.h>

/* ---------- UTF-8 as C# reads it ---------- */

/* The sequence that starts at p: its length when it is valid, else minus the length of the maximal bad part (WHATWG, .NET). */
static int u8_seq(const uint8_t *p, size_t n, uint32_t *cp)
{
    uint8_t b = p[0], lo = 0x80, hi = 0xbf;
    unsigned need;
    uint32_t c;
    if (b < 0x80) {
        *cp = b;
        return 1;
    }
    if (b >= 0xc2 && b <= 0xdf) {
        need = 1;
        c = b & 0x1fu;
    } else if (b >= 0xe0 && b <= 0xef) {
        need = 2;
        c = b & 0x0fu;
        if (b == 0xe0)
            lo = 0xa0;
        if (b == 0xed)
            hi = 0x9f;
    } else if (b >= 0xf0 && b <= 0xf4) {
        need = 3;
        c = b & 0x07u;
        if (b == 0xf0)
            lo = 0x90;
        if (b == 0xf4)
            hi = 0x8f;
    } else
        return -1;
    for (unsigned k = 1; k <= need; k++) {
        if (k >= n || p[k] < lo || p[k] > hi)
            return -(int)k;
        c = (c << 6) | (p[k] & 0x3fu);
        lo = 0x80;
        hi = 0xbf;
    }
    *cp = c;
    return (int)need + 1;
}

unsigned mp_dg_u8(const uint8_t *p, size_t n, uint32_t *cp)
{
    int k = n ? u8_seq(p, n, cp) : 0;
    return k > 0 ? (unsigned)k : 0;
}

size_t mp_dg_fix(uint8_t *dst, const uint8_t *src, size_t n)
{
    size_t o = 0;
    uint32_t cp;
    for (size_t i = 0; i < n;) {
        int k = u8_seq(src + i, n - i, &cp);
        if (k > 0) {
            memcpy(dst + o, src + i, (size_t)k);
            o += (size_t)k;
            i += (size_t)k;
        } else {
            memcpy(dst + o, "\xef\xbf\xbd", 3);
            o += 3;
            i += (size_t)-k;
        }
    }
    return o;
}

size_t mp_dg_cut(uint8_t *p, size_t n, unsigned units)
{
    uint32_t cp;
    for (size_t i = 0; i < n;) {
        unsigned k = mp_dg_u8(p + i, n - i, &cp), u = k == 4 ? 2 : 1;
        if (k == 0)
            k = 1;
        if (u > units) {
            if (units == 0)
                return i;
            memcpy(p + i, "\xef\xbf\xbd", 3);   /* the first half of a pair stays behind: 3 bytes in place of 4 */
            return i + 3;
        }
        units -= u;
        i += k;
    }
    return n;
}

/* Text.Length of C# */
static unsigned units_of(const char *s)
{
    size_t n = strlen(s);
    unsigned u = 0;
    uint32_t cp;
    for (size_t i = 0; i < n;) {
        unsigned k = mp_dg_u8((const uint8_t *)s + i, n - i, &cp);
        u += k == 4 ? 2 : 1;
        i += k ? k : 1;
    }
    return u;
}

static int dig(uint8_t c) { return c >= '0' && c <= '9'; }
static int hexd(uint8_t c) { return dig(c) || ((c | 32) >= 'a' && (c | 32) <= 'f'); }
static int alpha(uint8_t c) { return (c | 32) >= 'a' && (c | 32) <= 'z'; }

int mp_dg_word(uint32_t c)
{
    if (c < 0x80)
        return dig((uint8_t)c) || alpha((uint8_t)c) || c == '_';
    return (c >= 0xc0 && c <= 0x24f && c != 0xd7 && c != 0xf7) || (c >= 0x300 && c <= 0x36f) || (c >= 0x391 && c <= 0x3c9 && c != 0x3a2) ||
           (c >= 0x400 && c <= 0x481) || (c >= 0x48a && c <= 0x52f) || (c >= 0x3041 && c <= 0x3096) || (c >= 0x30a1 && c <= 0x30fa) ||
           (c >= 0x4e00 && c <= 0x9fff) || (c >= 0xac00 && c <= 0xd7a3);
}

int mp_dg_word_before(const uint8_t *s, size_t i)
{
    size_t j = i;
    uint32_t cp;
    if (i == 0)
        return 0;
    do
        j--;
    while (j > 0 && i - j < 4 && (s[j] & 0xc0) == 0x80);
    return mp_dg_u8(s + j, i - j, &cp) == i - j && mp_dg_word(cp);
}

int mp_dg_word_at(const uint8_t *s, size_t n, size_t i)
{
    uint32_t cp;
    return i < n && mp_dg_u8(s + i, n - i, &cp) && mp_dg_word(cp);
}

/* ---------- the patterns: the length of the match that starts at i, 0 for none ---------- */

typedef size_t (*match_fn)(const uint8_t *s, size_t n, size_t i, const char *arg);

/* a figure key of the host save (docs/PLAN-HOSTSAVE.md section 3): "s:" or "c:" at a word start and 16 or more hex characters.
 * The relay takes exactly 16 or 32 lower-case ones (\b[sc]:(?:[0-9a-f]{32}|[0-9a-f]{16})\b); here the whole run goes. */
static size_t m_key(const uint8_t *s, size_t n, size_t i, const char *arg)
{
    (void)arg;
    size_t j = i + 2;
    if (i + 18 > n || (s[i] != 's' && s[i] != 'c') || s[i + 1] != ':' || (i > 0 && (dig(s[i - 1]) || alpha(s[i - 1]) || s[i - 1] == '_')))
        return 0;
    while (j < n && hexd(s[j]))
        j++;
    return j - i >= 18 ? j - i : 0;
}

/* the salt of the host save: 32 hex characters. Any run of 32 or more goes whole: the salt glued to a word that ends in hex
 * letters ("seed" + salt) and the full HMAC the key is cut from are such runs. A SHA-256 in a log line goes with them. */
static size_t m_salt(const uint8_t *s, size_t n, size_t i, const char *arg)
{
    (void)arg;
    size_t j = i;
    if (!hexd(s[i]) || (i > 0 && hexd(s[i - 1])))
        return 0;
    while (j < n && hexd(s[j]))
        j++;
    return j - i >= 32 ? j - i : 0;
}

/* string.Replace(old, new, OrdinalIgnoreCase); shortcut: only ASCII letters match in the other case, see diag.h */
static size_t m_lit(const uint8_t *s, size_t n, size_t i, const char *lit)
{
    size_t k = 0;
    for (; lit[k]; k++) {
        uint8_t a = (uint8_t)lit[k];
        if (i + k >= n || (s[i + k] != a && !(alpha(a) && (s[i + k] | 32) == (a | 32) && alpha(s[i + k]))))
            return 0;
    }
    return k;
}

static int slash(uint8_t c) { return c == '/' || c == '\\'; }

/* Not in the relay: the Linux home as Wine and Proton write it, "Z:\home\<name>", also with doubled backslashes. There the OS
 * user is not the Linux one, so the name step does not catch it. "/home/<name>" with forward slashes only stays the relay's rule. */
static size_t m_whome(const uint8_t *s, size_t n, size_t i)
{
    size_t j = i + 5, start;
    if (!slash(s[i]) || !m_lit(s, n, i + 1, "home") || j >= n || !slash(s[j]) || (s[i] != '\\' && s[j] != '\\'))
        return 0;
    while (j < n && slash(s[j]))
        j++;
    for (start = j; j < n && !slash(s[j]) && s[j] != '"' && s[j] != '\r' && s[j] != '\n';)
        j++;
    return j > start ? j - i : 0;
}

/* (?i)(?:[A-Z]:[\\/]{1,2}Users[\\/]{1,2}[^\\/"\r\n]+|/home/[^/"\r\n]+|/Users/[^/"\r\n]+)
 * A run of three slashes never matches: the pattern takes two, and the next character is neither "Users" nor a name. */
static size_t m_home(const uint8_t *s, size_t n, size_t i, const char *arg)
{
    (void)arg;
    size_t j, r, start;
    if ((j = m_whome(s, n, i)) != 0)
        return j;
    if (s[i] == '/') {
        if ((j = m_lit(s, n, i, "/home/")) == 0 && (j = m_lit(s, n, i, "/users/")) == 0)
            return 0;
        for (start = j += i; j < n && s[j] != '/' && s[j] != '"' && s[j] != '\r' && s[j] != '\n';)
            j++;
        return j > start ? j - i : 0;
    }
    if (!alpha(s[i]) || i + 1 >= n || s[i + 1] != ':')
        return 0;
    for (j = i + 2, r = 0; j < n && slash(s[j]) && r < 3; r++)
        j++;
    if (r < 1 || r > 2 || !m_lit(s, n, j, "users"))
        return 0;
    for (j += 5, r = 0; j < n && slash(s[j]) && r < 3; r++)
        j++;
    if (r < 1 || r > 2)
        return 0;
    for (start = j; j < n && !slash(s[j]) && s[j] != '"' && s[j] != '\r' && s[j] != '\n';)
        j++;
    return j > start ? j - i : 0;
}

/* \b(?:\d{1,3}\.){3}\d{1,3}\b: the first group starts at a word boundary and each later one after a dot, so every group is a
 * whole run of one to three digits; after the last one a word boundary. */
static size_t m_ipv4(const uint8_t *s, size_t n, size_t i, const char *arg)
{
    (void)arg;
    size_t j = i;
    if (!dig(s[i]) || mp_dg_word_before(s, i))
        return 0;
    for (unsigned g = 0; g < 4; g++) {
        unsigned d = 0;
        for (; j < n && dig(s[j]) && d < 4; d++)
            j++;
        if (d < 1 || d > 3)
            return 0;
        if (g < 3 && (j >= n || s[j++] != '.'))
            return 0;
    }
    return mp_dg_word_at(s, n, j) ? 0 : j - i;
}

/* (?<!\d)7656119\d{10}(?!\d), and the same with 7656120: a SteamID64 is a fixed base plus the account number, and the sum
 * leaves the first prefix at about 2.04 thousand million accounts (the relay only knows the first prefix) */
static size_t m_steam(const uint8_t *s, size_t n, size_t i, const char *arg)
{
    (void)arg;
    if (i + 17 > n || (memcmp(s + i, "7656119", 7) != 0 && memcmp(s + i, "7656120", 7) != 0) || (i > 0 && dig(s[i - 1])) ||
        (i + 17 < n && dig(s[i + 17])))
        return 0;
    for (unsigned k = 7; k < 17; k++)
        if (!dig(s[i + k]))
            return 0;
    return 17;
}

/* Regex.Replace: left to right, the text after a match is looked at next. Length, or -1 when cap is too small. */
static long pass(uint8_t *o, size_t cap, const uint8_t *s, size_t n, match_fn m, const char *arg, const char *rep)
{
    size_t k = 0, rl = strlen(rep);
    for (size_t i = 0; i < n;) {
        size_t l = m(s, n, i, arg);
        if (k + (l ? rl : 1) > cap)
            return -1;
        if (l) {
            memcpy(o + k, rep, rl);
            k += rl;
            i += l;
        } else
            o[k++] = s[i++];
    }
    return (long)k;
}

int mp_dg_steam_id(const uint8_t *s, size_t n) { return n == 17 && m_steam(s, n, 0, NULL) == 17; }

/* In place: both replacements are shorter than what they replace, so the write never passes the read, and a matcher only looks
 * at the byte before its start, which is still the original one. */
size_t mp_dg_secrets(uint8_t *p, size_t n)
{
    long k = (long)n, was;
    do {   /* again while it finds one: a key glued to the one before stands at a word start once that is gone (SEC-18) */
        was = k;
        k = pass(p, (size_t)k, p, (size_t)k, m_key, NULL, "<key>");
    } while (k >= 0 && k < was);
    return k < 0 ? 0 : (size_t)pass(p, (size_t)k, p, (size_t)k, m_salt, NULL, "<salt>");
}

int mp_diag_scrub(uint8_t *dst, uint8_t *tmp, size_t cap, const uint8_t *src, size_t n, const char *user, const char *ip, const char *code)
{
    const struct { match_fn m; const char *arg, *rep; int lit; } step[] = {
        { m_key, NULL, "<key>", 0 },    { m_salt, NULL, "<salt>", 0 },      { m_lit, user, "<user>", 1 }, { m_home, NULL, "~", 0 },
        { m_ipv4, NULL, "x.x.x.x", 0 }, { m_steam, NULL, "<steamid>", 0 }, { m_lit, ip, "<ip>", 1 },     { m_lit, code, "<code>", 1 },
        { m_key, NULL, "<key>", 0 },    /* again: a key stands at a word start once the name or the code before it is gone */
    };
    if (!dst || !tmp || (!src && n) || cap < 10 || cap > 0x7fffffffu)
        return MP_E_ARG;
    const uint8_t *in = src;
    uint8_t *a = dst, *b = tmp;
    long k = (long)n;
    for (unsigned i = 0; i < sizeof step / sizeof step[0] && k >= 0; i++) {
        if (step[i].lit && (!step[i].arg || units_of(step[i].arg) < 3))   /* a name of one or two characters would eat the text */
            continue;
        long was;
        do {   /* the last pass again while it still finds one: a key glued to the one before stands at a word start once that is gone (SEC-18) */
            was = k;
            k = (size_t)k > cap ? -1 : pass(a, cap, in, (size_t)k, step[i].m, step[i].arg, step[i].rep);
            in = a;
            a = b;
            b = (uint8_t *)in;
        } while (i + 1 == sizeof step / sizeof step[0] && k >= 0 && k < was);
    }
    if (k < 0) {
        memcpy(dst, "<scrubbed>", 10);
        return MP_E_FULL;
    }
    if (in != dst)
        memcpy(dst, in, (size_t)k);
    return (int)k;
}
