/* Figure parts and the figure key, see figure.h. Each check of mp_figure_accept is one line of FigureInbox.Refusal, in its order. */
#include "figure.h"
#include "crypto.h"
#include "diag_int.h"   /* mp_dg_depth */
#include "mp_err.h"
#include "mp_limits.h"
#include "monocypher.h"
#include <string.h>

#define TOKEN     1000u                                 /* one part; a millisecond adds MP_FIGURE_PARTS_PER_SECOND of these */
#define TOKEN_MAX (MP_FIGURE_BURST * TOKEN)

void mp_figure_rx_init(mp_figure_rx *rx, int host)
{
    if (!rx)
        return;
    *rx = (mp_figure_rx){ 0 };
    rx->tokens = TOKEN_MAX;
    rx->host = host != 0;
}

static int refusal(mp_figure_rx *rx, const mp_packet *pkt, int bound, uint64_t now_ms)
{
    if (!rx->host)
        return MP_E_STATE;
    if (pkt->kind != MP_PKT_FIGURE || pkt->len == 0)
        return MP_E_FORMAT;
    if (pkt->len > MP_MAX_FIGURE_PART_BYTES)
        return MP_E_LIMIT;
    if (!pkt->data)
        return MP_E_ARG;
    if (!bound)
        return MP_E_STATE;
    if (rx->filled && now_ms > rx->filled_ms) {
        uint64_t ms = now_ms - rx->filled_ms;
        rx->tokens = ms >= TOKEN_MAX / MP_FIGURE_PARTS_PER_SECOND ? TOKEN_MAX : rx->tokens + (uint32_t)ms * MP_FIGURE_PARTS_PER_SECOND;
        if (rx->tokens > TOKEN_MAX)
            rx->tokens = TOKEN_MAX;
    }
    rx->filled = 1;
    rx->filled_ms = now_ms;
    if (rx->tokens < TOKEN)
        return MP_E_FULL;
    rx->tokens -= TOKEN;
    int r = mp_json_check(pkt->data, pkt->len, 0, NULL, 0, NULL);
    if (r != MP_OK)
        return r == MP_E_LIMIT ? MP_E_LIMIT : MP_E_FORMAT;
    return mp_dg_depth(pkt->data, pkt->len) > MP_FIGURE_JSON_DEPTH ? MP_E_LIMIT : MP_OK;
}

int mp_figure_accept(mp_figure_rx *rx, const mp_packet *pkt, int bound, uint64_t now_ms)
{
    if (!rx || !pkt)
        return MP_E_ARG;
    int r = refusal(rx, pkt, bound, now_ms);
    if (r != MP_OK)
        rx->dropped++;
    return r;
}

/* n characters of s are hex digits (lower: 0-9a-f only) and s ends there */
static int is_hex(const char *s, size_t n, int lower)
{
    for (size_t i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (!lower && c >= 'A' && c <= 'F')))
            return 0;   /* also a NUL before n characters */
    }
    return s[n] == 0;
}

static uint8_t nibble(char c)
{
    return (uint8_t)(c <= '9' ? c - '0' : (c | 32) - 'a' + 10);
}

int mp_figure_key(char out[MP_FIGURE_KEY_MAX], const uint64_t *steam_id, const char *player_id, const char *salt_hex)
{
    static const char hex[] = "0123456789abcdef";
    if (!out)
        return MP_E_ARG;
    out[0] = 0;
    if (!steam_id) {
        if (!player_id || !is_hex(player_id, MP_FIGURE_ID_HEX, 1))
            return 0;
        out[0] = 'c';
        out[1] = ':';
        memcpy(out + 2, player_id, MP_FIGURE_ID_HEX + 1);
        return (int)(2 + MP_FIGURE_ID_HEX);
    }
    if (!salt_hex || !is_hex(salt_hex, MP_FIGURE_SALT_HEX, 0))
        return 0;
    uint8_t salt[MP_FIGURE_SALT_HEX / 2], mac[MP_SHA256_BYTES];
    char msg[6 + 20] = "steam:", digits[20];   /* 2^64 - 1 has 20 digits */
    size_t n = 0, len = 6;
    for (size_t i = 0; i < sizeof salt; i++)
        salt[i] = (uint8_t)(nibble(salt_hex[2 * i]) << 4 | nibble(salt_hex[2 * i + 1]));
    uint64_t v = *steam_id;
    do
        digits[n++] = (char)('0' + v % 10);
    while ((v /= 10) != 0);
    while (n)
        msg[len++] = digits[--n];
    mp_hmac_sha256 h;
    mp_hmac_sha256_init(&h, salt, sizeof salt);
    mp_hmac_sha256_update(&h, msg, len);
    mp_hmac_sha256_final(&h, mac);
    out[0] = 's';
    out[1] = ':';
    for (size_t i = 0; i < 16; i++) {
        out[2 + 2 * i] = hex[mac[i] >> 4];
        out[3 + 2 * i] = hex[mac[i] & 15];
    }
    out[34] = 0;
    crypto_wipe(salt, sizeof salt);
    crypto_wipe(mac, sizeof mac);
    crypto_wipe(msg, sizeof msg);
    crypto_wipe(digits, sizeof digits);
    mp_crypto_scrub_stack();
    return 34;
}
