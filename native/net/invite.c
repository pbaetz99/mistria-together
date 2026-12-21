/* Steam invitations and partner choice, see invite.h. */
#include "invite.h"
#include "monocypher.h"
#include "mp_err.h"
#include <string.h>

static int is_hex(char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'); }
static int is_lower_hex(char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); }

int mp_invite_format(char *out, uint64_t host, const char *token)
{
    if (!out || host == 0)
        return MP_E_ARG;
    if (token) {
        for (unsigned i = 0; i < MP_INVITE_TOKEN_CHARS; i++)
            if (!is_lower_hex(token[i]))
                return MP_E_ARG;
        if (token[MP_INVITE_TOKEN_CHARS])
            return MP_E_ARG;
    }
    char digits[21];
    unsigned nd = 0;
    for (uint64_t v = host; v; v /= 10)
        digits[nd++] = (char)('0' + v % 10);
    size_t n = 0;
    memcpy(out, MP_INVITE_VERSION " ", 6);
    n = 6;
    while (nd)
        out[n++] = digits[--nd];
    if (token) {
        out[n++] = ' ';
        memcpy(out + n, token, MP_INVITE_TOKEN_CHARS);
        n += MP_INVITE_TOKEN_CHARS;
    }
    out[n] = 0;
    return (int)n;
}

int mp_invite_parse(const char *text, size_t len, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token)
{
    *host = 0;
    *has_token = 0;
    memset(token, 0, MP_INVITE_TOKEN_CHARS + 1);
    /* every valid string is ASCII, so the byte length bounds the UTF-16 length of C# here */
    if (!text || len < 7 || len > MP_INVITE_MAX_CHARS || memcmp(text, MP_INVITE_VERSION " ", 6) != 0)
        return MP_E_FORMAT;
    size_t i = 6;
    uint64_t v = 0;
    size_t start = i;
    for (; i < len && text[i] != ' '; i++) {
        if (text[i] < '0' || text[i] > '9')
            return MP_E_FORMAT;
        unsigned d = (unsigned)(text[i] - '0');
        if (v > (UINT64_MAX - d) / 10)
            return MP_E_FORMAT;
        v = v * 10 + d;
    }
    if (i == start || v == 0)
        return MP_E_FORMAT;
    if (i == len) {
        *host = v;
        return MP_OK;
    }
    i++;   /* the space */
    if (len - i != MP_INVITE_TOKEN_CHARS)
        return MP_E_FORMAT;
    for (size_t k = 0; k < MP_INVITE_TOKEN_CHARS; k++)
        if (!is_hex(text[i + k]))
            return MP_E_FORMAT;
    for (size_t k = 0; k < MP_INVITE_TOKEN_CHARS; k++) {
        char c = text[i + k];
        token[k] = (char)(c >= 'A' && c <= 'F' ? c - 'A' + 'a' : c);
    }
    *host = v;
    *has_token = 1;
    return MP_OK;
}

static int is_delim(char c) { return c == ' ' || c == '\t' || c == '"'; }

int mp_invite_parse_launch(const char *line, size_t len, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token)
{
    *host = 0;
    *has_token = 0;
    memset(token, 0, MP_INVITE_TOKEN_CHARS + 1);
    if (!line)
        return MP_E_FORMAT;
    if (len > MP_INVITE_LAUNCH_MAX)
        len = MP_INVITE_LAUNCH_MAX;
    /* the first word "momi1" and up to two words after it */
    size_t ws[3], wl[3];
    unsigned found = 0;
    for (size_t i = 0; i < len && found < 3;) {
        while (i < len && is_delim(line[i]))
            i++;
        size_t s = i;
        while (i < len && !is_delim(line[i]))
            i++;
        if (i == s)
            break;
        if (found == 0 && !(i - s == 5 && memcmp(line + s, MP_INVITE_VERSION, 5) == 0))
            continue;
        ws[found] = s;
        wl[found++] = i - s;
    }
    if (found == 0)
        return MP_E_FORMAT;
    char joined[MP_INVITE_MAX_CHARS + 1];
    for (unsigned take = found < 3 ? found : 3; take >= 2; take--) {
        size_t n = 0;
        int fits = 1;
        for (unsigned w = 0; w < take && fits; w++) {
            if (n + (w ? 1 : 0) + wl[w] > MP_INVITE_MAX_CHARS) {
                fits = 0;
                break;
            }
            if (w)
                joined[n++] = ' ';
            memcpy(joined + n, line + ws[w], wl[w]);
            n += wl[w];
        }
        if (fits && mp_invite_parse(joined, n, host, token, has_token) == MP_OK)
            return MP_OK;
    }
    return MP_E_FORMAT;
}

size_t mp_invite_key_for(char *out, const char token[MP_INVITE_TOKEN_CHARS + 1])
{
    memcpy(out, "momi-mp/", 8);
    memcpy(out + 8, token, MP_INVITE_TOKEN_CHARS);
    out[MP_INVITE_KEY_MAX] = 0;
    return MP_INVITE_KEY_MAX;
}

/* ---------------------------------------------------------------- persona names */

/* Next code point of UTF-8 like .NET's decoder: a maximal invalid subpart is one U+FFFD (Unicode 3.9, table 3-8). */
static uint32_t utf8_next(const uint8_t *s, size_t len, size_t *i)
{
    uint8_t b = s[*i];
    if (b < 0x80) {
        (*i)++;
        return b;
    }
    unsigned need;
    uint32_t cp;
    uint8_t lo = 0x80, hi = 0xBF;
    if (b >= 0xC2 && b <= 0xDF) { need = 1; cp = b & 0x1Fu; }
    else if (b >= 0xE0 && b <= 0xEF) { need = 2; cp = b & 0x0Fu; if (b == 0xE0) lo = 0xA0; if (b == 0xED) hi = 0x9F; }
    else if (b >= 0xF0 && b <= 0xF4) { need = 3; cp = b & 0x07u; if (b == 0xF0) lo = 0x90; if (b == 0xF4) hi = 0x8F; }
    else {
        (*i)++;
        return 0xFFFD;
    }
    (*i)++;
    for (unsigned k = 0; k < need; k++) {
        if (*i >= len || s[*i] < lo || s[*i] > hi)
            return 0xFFFD;   /* the bytes taken so far are the subpart; the offending byte starts the next */
        cp = cp << 6 | (s[*i] & 0x3Fu);
        (*i)++;
        lo = 0x80;
        hi = 0xBF;
    }
    return cp;
}

/* Control, Format, LineSeparator, ParagraphSeparator in the BMP (.NET 10 CharUnicodeInfo; the C# loop sees UTF-16 units, so
 * nothing beyond the BMP is dropped). Checked against C# over every unit by CNetSteamTests. */
static const uint16_t DROP[][2] = {
    { 0x0000, 0x001F }, { 0x007F, 0x009F }, { 0x00AD, 0x00AD }, { 0x0600, 0x0605 }, { 0x061C, 0x061C }, { 0x06DD, 0x06DD },
    { 0x070F, 0x070F }, { 0x0890, 0x0891 }, { 0x08E2, 0x08E2 }, { 0x180E, 0x180E }, { 0x200B, 0x200F }, { 0x2028, 0x202E },
    { 0x2060, 0x2064 }, { 0x2066, 0x206F }, { 0xFEFF, 0xFEFF }, { 0xFFF9, 0xFFFB },
};

static int dropped(uint32_t cp)
{
    for (unsigned k = 0; k < sizeof DROP / sizeof *DROP; k++)
        if (cp >= DROP[k][0] && cp <= DROP[k][1])
            return 1;
    return 0;
}

static unsigned utf8_put(char *o, uint32_t cp)
{
    if (cp < 0x80) { o[0] = (char)cp; return 1; }
    if (cp < 0x800) { o[0] = (char)(0xC0 | cp >> 6); o[1] = (char)(0x80 | (cp & 0x3F)); return 2; }
    if (cp < 0x10000) { o[0] = (char)(0xE0 | cp >> 12); o[1] = (char)(0x80 | (cp >> 6 & 0x3F)); o[2] = (char)(0x80 | (cp & 0x3F)); return 3; }
    o[0] = (char)(0xF0 | cp >> 18); o[1] = (char)(0x80 | (cp >> 12 & 0x3F)); o[2] = (char)(0x80 | (cp >> 6 & 0x3F)); o[3] = (char)(0x80 | (cp & 0x3F));
    return 4;
}

size_t mp_invite_clean_name(const uint8_t *in, size_t len, char *out, size_t cap)
{
    if (!out || cap == 0)
        return 0;
    size_t n = 0, i = 0;
    unsigned units = 0;
    if (!in)
        len = 0;
    if (len > MP_INVITE_NAME_IN_MAX)
        len = MP_INVITE_NAME_IN_MAX;
    while (i < len) {
        uint32_t cp = utf8_next(in, len, &i);
        if (dropped(cp))
            continue;
        unsigned w = cp >= 0x10000 ? 2u : 1u;
        if (units + w > MP_STEAM_MAX_NAME_CHARS)
            break;
        char enc[4];
        unsigned b = utf8_put(enc, cp);
        if (n + b + 1 > cap)
            break;
        memcpy(out + n, enc, b);
        n += b;
        units += w;
    }
    out[n] = 0;
    return n;
}

/* ---------------------------------------------------------------- friend pick */

static int skipped(uint64_t id, const uint64_t *skip, unsigned nskip)
{
    for (unsigned k = 0; k < nskip; k++)
        if (skip[k] == id)
            return 1;
    return 0;
}

int mp_invite_pick(const mp_steam_friend *f, unsigned n, uint32_t app, uint64_t partner, uint64_t preferred,
                   const uint64_t *skip, unsigned nskip)
{
    int first = -1;
    for (unsigned i = 0; i < n; i++) {
        if (!mp_invite_candidate(&f[i], app, partner) || skipped(f[i].id, skip, nskip))
            continue;
        if (preferred && f[i].id == preferred)
            return (int)i;
        if (first < 0)
            first = (int)i;
    }
    return first;
}

/* ---------------------------------------------------------------- tokens */

void mp_tokens_clear(mp_tokens *t) { crypto_wipe(t, sizeof *t); }

static int slot_of(const mp_tokens *t, uint64_t friend_id)
{
    for (unsigned i = 0; i < MP_TOKENS_SLOTS; i++)
        if (t->e[i].friend_id == friend_id)
            return (int)i;
    return -1;
}

int mp_tokens_issue(mp_tokens *t, uint64_t friend_id, const uint8_t rnd[MP_INVITE_TOKEN_RANDOM], uint64_t now,
                    char out[MP_INVITE_TOKEN_CHARS + 1])
{
    static const char HEX[] = "0123456789abcdef";
    if (friend_id == 0)
        return MP_E_ARG;
    int s = slot_of(t, friend_id);
    if (s < 0)
        s = slot_of(t, 0);
    if (s < 0) {
        s = 0;
        for (unsigned i = 1; i < MP_TOKENS_SLOTS; i++)
            if (t->e[i].expires < t->e[s].expires)
                s = (int)i;
    }
    for (unsigned k = 0; k < MP_INVITE_TOKEN_RANDOM; k++) {
        out[2 * k] = HEX[rnd[k] >> 4];
        out[2 * k + 1] = HEX[rnd[k] & 15];
    }
    out[MP_INVITE_TOKEN_CHARS] = 0;
    t->e[s].friend_id = friend_id;
    t->e[s].expires = now + MP_INVITE_TOKEN_LIFE_MS;
    memcpy(t->e[s].tok, out, MP_INVITE_TOKEN_CHARS + 1);
    return MP_OK;
}

static void drop_slot(mp_tokens *t, int s) { crypto_wipe(&t->e[s], sizeof t->e[s]); }

const char *mp_tokens_for(mp_tokens *t, uint64_t friend_id, uint64_t now)
{
    int s = friend_id ? slot_of(t, friend_id) : -1;
    if (s < 0)
        return NULL;
    if (now < t->e[s].expires)
        return t->e[s].tok;
    drop_slot(t, s);
    return NULL;
}

void mp_tokens_admit(mp_tokens *t, uint64_t friend_id, const char *tok)
{
    int s = friend_id && tok ? slot_of(t, friend_id) : -1;
    if (s >= 0 && crypto_verify32((const uint8_t *)t->e[s].tok, (const uint8_t *)tok) == 0)
        t->e[s].expires = UINT64_MAX;
}

void mp_tokens_revoke(mp_tokens *t, uint64_t friend_id)
{
    int s = friend_id ? slot_of(t, friend_id) : -1;
    if (s >= 0)
        drop_slot(t, s);
}
