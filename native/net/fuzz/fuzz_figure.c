/* libFuzzer target for packet kind 6 (one section of the joiner's figure, plan S13) and the figure key. Invariants: no crash or
 * sanitizer finding. A kind 6 packet the decoder takes lies inside the input and is rebuilt byte for byte by the encoder. What a
 * host takes is one JSON object within the size bound and at most 16 deep (counted here a second way); a joiner takes nothing,
 * a host without a bound partner takes nothing, and neither moves the rate. Whatever the clock does, the bucket never holds more
 * than the burst and a second look at the same packet says the same or "too many". A key is "c:" plus the 16 lower-case hex
 * characters given, or "s:" plus 32 lower-case hex characters when there is a Steam id and a salt of 32 hex characters; in every
 * other case there is none; a second call gives the same. Input for the key: [flags][salt text] 0 [player id text] 0, the Steam
 * id is the last 8 bytes. */
#include "../codec.h"
#include "../figure.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define FULL (MP_FIGURE_BURST * 1000u)

/* the nesting of JSON that mp_json_check took */
static unsigned depth_of(const uint8_t *p, size_t n)
{
    unsigned depth = 0, max = 0;
    int text = 0;
    for (size_t i = 0; i < n; i++) {
        if (text) {
            if (p[i] == '\\')
                i++;
            else if (p[i] == '"')
                text = 0;
        } else if (p[i] == '"')
            text = 1;
        else if (p[i] == '{' || p[i] == '[')
            max = ++depth > max ? depth : max;
        else if (p[i] == '}' || p[i] == ']')
            depth--;
    }
    return max;
}

static int hex_text(const char *s, size_t n, int lower)
{
    if (strlen(s) != n)
        return 0;
    for (size_t i = 0; i < n; i++)
        if (!strchr(lower ? "0123456789abcdef" : "0123456789abcdefABCDEF", s[i]))
            return 0;
    return 1;
}

static size_t text_at(char *dst, size_t cap, const uint8_t *data, size_t size, size_t at)
{
    size_t n = 0;
    while (at < size && data[at] && n + 1 < cap)
        dst[n++] = (char)data[at++];
    dst[n] = 0;
    return at < size ? at + 1 : at;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static uint8_t enc[1 + MP_MAX_FIGURE_PART_BYTES];
    mp_packet p;
    if (mp_codec_decode(data, size, &p) == MP_OK && p.kind == MP_PKT_FIGURE) {
        if (p.data != data + 1 || p.len + 1 != size || p.len > MP_MAX_FIGURE_PART_BYTES ||
            mp_codec_enc_figure(enc, sizeof enc, p.data, p.len) != (int)size || memcmp(enc, data, size) != 0)
            abort();
        mp_figure_rx host, joiner;
        mp_figure_rx_init(&host, 1);
        mp_figure_rx_init(&joiner, 0);
        int r = mp_figure_accept(&host, &p, 1, 1000);
        if (r == MP_OK ? mp_json_check(p.data, p.len, 0, NULL, 0, NULL) != MP_OK || depth_of(p.data, p.len) > MP_FIGURE_JSON_DEPTH
                       : r != MP_E_FORMAT && r != MP_E_LIMIT)
            abort();
        if (host.tokens != FULL - 1000u || host.dropped != (r != MP_OK))
            abort();
        if (mp_figure_accept(&joiner, &p, 1, 1000) != MP_E_STATE || joiner.tokens != FULL || mp_figure_accept(&host, &p, 0, 1000) != MP_E_STATE ||
            host.tokens != FULL - 1000u)
            abort();
        /* the clock: steps forward and back as the input says (like the relay, a step back is no time, the step after it is) */
        uint64_t now = 1000, gained = 0;
        unsigned took = 1;
        for (size_t i = 1; i < size && i <= 64; i++) {
            if (data[i] & 1)
                now += data[i] * 8u, gained += data[i] * 8u;
            else
                now -= now > data[i] ? data[i] : 0;
            int again = mp_figure_accept(&host, &p, 1, now);
            if ((again != r && again != MP_E_FULL) || host.tokens > FULL)
                abort();
            took += again != MP_E_FULL;
        }
        /* never more than the burst plus the rate over the time the clock gained */
        if (took > MP_FIGURE_BURST + gained * MP_FIGURE_PARTS_PER_SECOND / 1000u)
            abort();
    }

    char salt[48], player[24], a[MP_FIGURE_KEY_MAX], b[MP_FIGURE_KEY_MAX];
    uint64_t id = 0;
    unsigned flags = size ? data[0] : 0;
    size_t at = text_at(salt, sizeof salt, data, size, 1);
    text_at(player, sizeof player, data, size, at);
    if (size >= sizeof id)
        memcpy(&id, data + size - sizeof id, sizeof id);
    const uint64_t *steam = flags & 1 ? &id : NULL;
    const char *pl = flags & 2 ? player : NULL, *sa = flags & 4 ? salt : NULL;
    memset(a, 'x', sizeof a);
    int n = mp_figure_key(a, steam, pl, sa);
    if (mp_figure_key(b, steam, pl, sa) != n || strcmp(a, b) != 0)
        abort();
    if (steam ? (n != 0) != (sa && hex_text(sa, MP_FIGURE_SALT_HEX, 0)) : (n != 0) != (pl && hex_text(pl, MP_FIGURE_ID_HEX, 1)))
        abort();
    if (n == 0 ? a[0] != 0
               : steam ? n != 34 || a[0] != 's' || a[1] != ':' || !hex_text(a + 2, 32, 1)
                       : n != 18 || a[0] != 'c' || a[1] != ':' || strcmp(a + 2, pl) != 0)
        abort();
    return 0;
}
