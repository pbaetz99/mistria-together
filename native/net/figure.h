/* The joiner's figure on its way to the host (plan S13, docs/PLAN-HOSTSAVE.md sections 3 and 5), like the relay
 * (Figure/FigureParts.cs): what a host takes of packet kind 6 (FigureInbox.Refusal) and the key it files the figure under
 * (FigureKey.Of). The packet itself is mp_codec_enc_figure and mp_codec_decode (codec.h): one section as raw UTF-8 JSON, 1 to
 * MP_MAX_FIGURE_PART_BYTES. The net part checks direction, size, nesting and rate; what a section means is the mod's business.
 *
 * Unlike the relay: broken UTF-8 and lone surrogates are refused (json.h), and the rate counts in whole milliseconds and
 * thousandths of a part where the relay adds doubles (the same verdict unless the bucket stands within a rounding error of one
 * whole part).
 *
 * Not here (S17, S12): handing a taken part to the mod with the key, the MP_MAX_FIGURE_QUEUED parts held for a game that does
 * not take them, the joiner's pause of MP_FIGURE_SEND_MIN_MS between two parts, where the Steam id and the salt come from.
 * Whoever calls mp_figure_key owns both: neither goes to a log, a status or a report, the key at most with its first 4 hex
 * characters (HOSTSAVE section 3, plan I8). No allocation, no recursion, no global state, nothing is logged here. */
#ifndef MP_FIGURE_H
#define MP_FIGURE_H
#include "codec.h"
#include <stdint.h>

#define MP_FIGURE_JSON_DEPTH 16u    /* JsonDocumentOptions.MaxDepth of the relay: the section object counts 1 */
#define MP_FIGURE_SALT_HEX   32u    /* "fh_salt": 16 bytes as hex, either case */
#define MP_FIGURE_ID_HEX     16u    /* the installation id: lower-case hex */
#define MP_FIGURE_KEY_MAX    35u    /* "s:" + 32 hex + NUL */

typedef struct mp_figure_rx {
    uint64_t filled_ms;     /* when the rate was last looked at */
    uint32_t tokens;        /* thousandths of a part that may still come, at most MP_FIGURE_BURST parts */
    uint32_t dropped;       /* parts refused, for whatever reason */
    uint8_t host, filled;
} mp_figure_rx;

/* host: 1 for the host of the session, 0 for a joiner, who takes no figure part at all. Starts with the whole burst: one rx for
 * as long as the host runs, like the relay's FigureInbox, not one a connection (a reconnect must not buy a new burst). */
void mp_figure_rx_init(mp_figure_rx *rx, int host);

/* A decoded packet from the partner. bound: the joiner has a key (mp_figure_key gave one). MP_OK: hand pkt->data to the mod.
 * Else drop it: MP_E_STATE (not the host, or nobody bound), MP_E_FORMAT (not kind 6, empty, not one JSON object), MP_E_LIMIT
 * (over MP_MAX_FIGURE_PART_BYTES or deeper than MP_FIGURE_JSON_DEPTH), MP_E_FULL (more than MP_FIGURE_PARTS_PER_SECOND after
 * the burst), MP_E_ARG. The rate is counted before the JSON is read, so a flood costs no parsing; a packet of the wrong kind,
 * size or direction costs nothing of it. now_ms: a monotonic clock. */
int mp_figure_accept(mp_figure_rx *rx, const mp_packet *pkt, int bound, uint64_t now_ms);

/* The key a joiner's figure is filed under, as text plus NUL in out: its length, 0 for none (out is then empty), MP_E_ARG.
 * steam_id not NULL (she came over Steam): "s:" + the first 32 hex characters of HMAC-SHA256(the 16 salt bytes, "steam:" + the
 * id in decimal); without a salt of MP_FIGURE_SALT_HEX hex characters there is no key, the stated id is never one over Steam.
 * steam_id NULL: "c:" + player_id if that is MP_FIGURE_ID_HEX lower-case hex characters. A pure function; what it put on the
 * stack is wiped. */
int mp_figure_key(char out[MP_FIGURE_KEY_MAX], const uint64_t *steam_id, const char *player_id, const char *salt_hex);

#endif
