/* libFuzzer target for invite.c: Steam text from outside (connect string, launch line, persona name) and the friend pick.
 * The first byte picks the parser, the rest is the input. Invariants: no crash or leak; a connect string that parses formats
 * back to itself (hex in lower case); a launch line that parses names a host; a cleaned name is valid UTF-8 of at most
 * MP_STEAM_MAX_NAME_CHARS UTF-16 units without C0/C1 controls, bidi or line separators; a pick is a candidate and not skipped. */
#include "../invite.h"
#include "../mp_err.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static void connect_string(const uint8_t *d, size_t n)
{
    uint64_t host;
    char tok[MP_INVITE_TOKEN_CHARS + 1], out[MP_INVITE_CONNECT_MAX];
    int has;
    if (mp_invite_parse((const char *)d, n, &host, tok, &has) != MP_OK) {
        if (host != 0 || has != 0)
            abort();
        return;
    }
    int len = mp_invite_format(out, host, has ? tok : NULL);
    if (len <= 0)
        abort();
    if (d[6] == '0')   /* leading zeros of the id do not come back */
        return;
    if ((size_t)len != n)
        abort();
    for (size_t i = 0; i < n; i++) {
        char c = (char)d[i];
        if (c >= 'A' && c <= 'F')
            c = (char)(c - 'A' + 'a');
        if (out[i] != c)
            abort();
    }
}

static void launch(const uint8_t *d, size_t n)
{
    uint64_t host;
    char tok[MP_INVITE_TOKEN_CHARS + 1];
    int has;
    if (mp_invite_parse_launch((const char *)d, n, &host, tok, &has) == MP_OK && (host == 0 || (has && strlen(tok) != 32)))
        abort();
}

static void name(const uint8_t *d, size_t n)
{
    char out[MP_INVITE_NAME_MAX + 1];
    size_t m = mp_invite_clean_name(d, n, out, sizeof out);
    if (m > MP_INVITE_NAME_MAX || out[m] != 0)
        abort();
    unsigned units = 0;
    for (size_t i = 0; i < m;) {   /* valid UTF-8, nothing that should have been dropped */
        uint8_t b = (uint8_t)out[i];
        uint32_t cp;
        unsigned k = b < 0x80 ? 1 : b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC2 ? 2 : 0;
        if (!k || i + k > m)
            abort();
        cp = k == 1 ? b : b & (0x7Fu >> k);
        for (unsigned j = 1; j < k; j++) {
            if (((uint8_t)out[i + j] & 0xC0) != 0x80)
                abort();
            cp = cp << 6 | ((uint8_t)out[i + j] & 0x3F);
        }
        if (cp < 0x20 || (cp >= 0x7F && cp <= 0x9F) || (cp >= 0x200B && cp <= 0x200F) || (cp >= 0x2028 && cp <= 0x202E) ||
            (cp >= 0xD800 && cp <= 0xDFFF) || cp > 0x10FFFF)
            abort();
        units += cp >= 0x10000 ? 2 : 1;
        i += k;
    }
    if (units > MP_STEAM_MAX_NAME_CHARS)
        abort();
}

static void pick(const uint8_t *d, size_t n)
{
    mp_steam_friend f[16];
    uint64_t skip[4];
    unsigned nf = 0, ns = 0;
    for (size_t i = 0; i + 2 <= n && nf < 16; i += 2) {
        f[nf].id = d[i] & 15;
        f[nf].app = d[i + 1] & 1 ? 2142790u : d[i + 1];
        f[nf++].online = 1;
    }
    for (size_t i = 0; i < n && ns < 4; i += 5)
        skip[ns++] = d[i] & 7;
    uint64_t partner = n ? d[n - 1] & 3 : 0, preferred = n > 1 ? d[n - 2] & 15 : 0;
    int k = mp_invite_pick(f, nf, 2142790u, partner, preferred, skip, ns);
    if (k >= 0) {
        if ((unsigned)k >= nf || !mp_invite_candidate(&f[k], 2142790u, partner))
            abort();
        for (unsigned s = 0; s < ns; s++)
            if (skip[s] == f[k].id)
                abort();
    }
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    if (size == 0)
        return 0;
    const uint8_t *d = data + 1;
    size_t n = size - 1;
    switch (data[0] & 3) {
    case 0: connect_string(d, n); break;
    case 1: launch(d, n); break;
    case 2: name(d, n); break;
    default: pick(d, n); break;
    }
    return 0;
}
