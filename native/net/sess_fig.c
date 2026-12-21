/* The joiner's figure on its way to the host in the net part (AP-06, docs/PLAN-HOSTSAVE.md sections 3 and 5): the key bound to
 * the partner, and the files fh_out.json and fh_in.json as the relay's FigureOutbox and FigureInbox handle them (FigureParts.cs).
 * Both files follow one rule: the writer writes only while the file is absent, the reader takes it and deletes it. The key and
 * the salt never go to a log. Net thread only, no allocation, bounded loops. */
#include "sess.h"
#include "crypto.h"
#include "monocypher.h"
#include "json.h"
#include "mp_err.h"
#include <string.h>

#define FIG_IN  "fh_in.json"
#define FIG_OUT "fh_out.json"
#define FIG_GARBAGE_MS 2000u   /* FigureOutbox.Garbage: a list that still does not parse after this is not one of the game's */

static const mp_log *flog(const mp_sess *s) { return s->cfg.log; }

void mp_sess_fig_key(mp_sess *s)
{
    char k[MP_FIGURE_KEY_MAX] = "";
    const mp_sess_peer *p = &s->peer[0];
    /* only Steam proves who she is; the id she states never counts (no salt, or UDP: no key, her figure is not kept).
     * shortcut: no figure over UDP until the handshake proves an installation id (e.g. a secret per installation). */
    if (s->role == MP_SESS_HOST && p->used && p->t && p->t->kind == MP_TR_STEAM && p->steam_id)
        (void)mp_figure_key(k, &p->steam_id, NULL, s->fig_salt);
    int moved = strcmp(s->peer_key, k) != 0;
    memcpy(s->peer_key, k, sizeof k);
    (void)mp_status_peer_key(s->cfg.files, k[0] ? k : NULL);
    crypto_wipe(k, sizeof k);
    /* at once, not with the next heartbeat: a world copy asked for meanwhile must not carry the previous partner's figure */
    if (moved)
        (void)mp_status_write(s->cfg.files);
}

void mp_sess_fig_host_start(mp_sess *s)
{
    char path[PLAT_PATH_MAX];
    mp_sess_fig_reset(s);
    if (mp_files_path(s->cfg.files, FIG_IN, "", path) == MP_OK)
        (void)plat_file_remove(path);   /* FigureInbox.Clear: what an earlier session left is not this partner's */
}

void mp_sess_fig_wipe(mp_sess *s)
{
    crypto_wipe(s->fig_salt, sizeof s->fig_salt);
    crypto_wipe(s->peer_key, sizeof s->peer_key);
    crypto_wipe(s->fig_key, sizeof s->fig_key);
    crypto_wipe(s->peer, sizeof s->peer);
    (void)mp_status_peer_key(s->cfg.files, NULL);
    mp_sess_fig_reset(s);
}

void mp_sess_fig_reset(mp_sess *s)
{
    s->fig_len = s->fig_n = s->fig_off = 0;
    s->fig_key[0] = 0;
}

/* ---------- host: FigureInbox ---------- */

void mp_sess_fig_host_packet(mp_sess *s, const mp_packet *pkt)
{
    int r = mp_figure_accept(&s->fig_rx, pkt, s->peer_key[0] != 0, s->now);
    if (r == MP_OK) {
        size_t klen = strlen(s->peer_key);
        size_t head = s->fig_n ? 1u : sizeof "{\"key\":\"\",\"parts\":[" - 1u + klen;
        /* a part of another key while the earlier ones still wait for the game is dropped (her mod sends again, mt_fhn_lost) */
        if ((s->fig_n && strcmp(s->fig_key, s->peer_key) != 0) || s->fig_n >= MP_MAX_FIGURE_QUEUED ||
            (size_t)s->fig_len + head + pkt->len + 2u > sizeof s->fig) {
            r = MP_E_FULL;
        } else {
            uint8_t *o = s->fig + s->fig_len;
            if (!s->fig_n) {
                memcpy(s->fig_key, s->peer_key, sizeof s->fig_key);
                memcpy(o, "{\"key\":\"", 8);
                memcpy(o + 8, s->peer_key, klen);
                memcpy(o + 8 + klen, "\",\"parts\":[", 11);
            } else {
                o[0] = ',';
            }
            memcpy(o + head, pkt->data, pkt->len);
            s->fig_len += (uint32_t)(head + pkt->len);
            s->fig_n++;
        }
    }
    if (r != MP_OK && mp_gate_pass(&s->log_gate[MP_SESS_LOG_FIGURE], s->now, MP_SESS_LOG_GAP_MS))
        mp_logf(flog(s), MP_LOG_INFO, "[FIGURE] Dropped a figure part (%d). Further drops are not logged for a minute.", r);
}

void mp_sess_fig_host_tick(mp_sess *s)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    /* only while the file is surely gone: an error looking at it may hide one the game has not read */
    if (!s->fig_n || mp_files_path(s->cfg.files, FIG_IN, "", path) != MP_OK || plat_file_stamp(path, &st) != MP_E_AGAIN)
        return;
    memcpy(s->fig + s->fig_len, "]}", 2);   /* room for it was kept when the parts came */
    if (plat_file_write_atomic(path, s->fig, (size_t)s->fig_len + 2u, 0) == MP_OK)
        mp_sess_fig_reset(s);   /* else again next round, like FigureInbox.Flush */
}

/* ---------- joiner: FigureOutbox ---------- */

static int ws(uint8_t c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

/* The next element of the JSON array in b[0..n) from *off (just behind '[' or a ','): its bytes [*a, *e) and *off moved behind
 * it. 1 found, 0 the list ended, -1 broken (cut off). Strings are skipped whole, so brackets and commas inside them do not count;
 * whether the element is valid JSON is mp_json_check's business. */
static int next_elem(const uint8_t *b, uint32_t n, uint32_t *off, uint32_t *a, uint32_t *e)
{
    uint32_t i = *off;
    int depth = 0, str = 0, esc = 0;
    while (i < n && ws(b[i]))
        i++;
    if (i >= n)
        return -1;
    if (b[i] == ']')
        return 0;
    *a = i;
    for (; i < n; i++) {
        uint8_t c = b[i];
        if (str) {
            if (esc)
                esc = 0;
            else if (c == '\\')
                esc = 1;
            else if (c == '"')
                str = 0;
        } else if (c == '"') {
            str = 1;
        } else if (c == '{' || c == '[') {
            depth++;
        } else if ((c == '}' || c == ']') && depth > 0) {
            depth--;
        } else if ((c == ',' || c == ']') && depth == 0) {
            break;
        }
    }
    if (i >= n)
        return -1;
    *e = i;
    while (*e > *a && ws(b[*e - 1]))
        (*e)--;
    *off = b[i] == ',' ? i + 1u : i;
    return 1;
}

/* fh_out.json into fig[] once the list before it went out. A file that is no list is dropped; one cut off is left for
 * FIG_GARBAGE_MS (the game may still be moving it into place), then dropped. */
static void take(mp_sess *s)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    if (s->fig_len || mp_files_path(s->cfg.files, FIG_OUT, "", path) != MP_OK || plat_file_stamp(path, &st) != MP_OK)
        return;
    long n = plat_file_read(path, s->fig, sizeof s->fig);
    if (n == MP_E_AGAIN || n == MP_E_IO)
        return;
    uint32_t i = 0, a, e, off;
    while (n > 0 && i < (uint32_t)n && ws(s->fig[i]))
        i++;
    int list = n > 0 && i < (uint32_t)n && s->fig[i] == '[', r = 1;
    off = i + 1u;
    for (unsigned k = 0; list && r == 1 && k < MP_MAX_FIGURE_FILE_BYTES; k++)   /* is it whole? */
        r = next_elem(s->fig, (uint32_t)n, &off, &a, &e);
    uint64_t now = plat_wall_ms(), at = st.mtime_ns > 0 ? (uint64_t)(st.mtime_ns / 1000000) : 0;
    if (list && r < 0 && (at > now || now - at < FIG_GARBAGE_MS))   /* a time ahead counts as fresh, like the relay */
        return;
    (void)plat_file_remove(path);
    if (!list || r < 0) {
        mp_logf(flog(s), MP_LOG_INFO, "[FIGURE] fh_out.json was not a list of parts; dropped.");
        return;
    }
    s->fig_len = (uint32_t)n;
    s->fig_off = i + 1u;
    s->fig_n = 0;
}

/* the next object of the list into one packet, sent; MP_E_AGAIN: nothing went (kept for the next round), MP_E_STATE: the list is
 * done. Elements that are not objects, and objects over MP_MAX_FIGURE_PART_BYTES, are skipped like FigureOutbox.Take. */
static int send_next(mp_sess *s)
{
    uint32_t a, e;
    for (unsigned k = 0; k < MP_MAX_FIGURE_FILE_BYTES; k++) {
        uint32_t off = s->fig_off;
        if (s->fig_n >= MP_MAX_FIGURE_QUEUED || next_elem(s->fig, s->fig_len, &off, &a, &e) != 1) {
            mp_sess_fig_reset(s);
            return MP_E_STATE;
        }
        uint32_t len = e - a;
        if (len > MP_MAX_FIGURE_PART_BYTES) {
            mp_logf(flog(s), MP_LOG_INFO, "[FIGURE] A figure part of %u bytes is over the %u byte limit; not sent.", (unsigned)len,
                    (unsigned)MP_MAX_FIGURE_PART_BYTES);
        } else if (len && s->fig[a] == '{' && mp_json_check(s->fig + a, len, 0, NULL, 0, NULL) == MP_OK) {
            int n = mp_codec_enc_figure(s->pkt, sizeof s->pkt, s->fig + a, len);
            if (n < 0 || s->t->ops->send(s->t, s->link, MP_SEND_CONTROL, s->pkt, (uint32_t)n) != MP_OK)
                return MP_E_AGAIN;
            s->fig_off = off;
            s->fig_n++;
            if (s->fig_n >= MP_MAX_FIGURE_QUEUED || next_elem(s->fig, s->fig_len, &off, &a, &e) != 1)
                s->fig_len = 0;   /* the list is out: the next one can be taken at once */
            return MP_OK;
        }
        s->fig_off = off;
    }
    mp_sess_fig_reset(s);
    return MP_E_STATE;
}

void mp_sess_fig_join_tick(mp_sess *s)
{
    if (!s->link || !s->state_sent)   /* the host takes parts only from a bound partner: wait for her first state */
        return;
    take(s);
    if (s->fig_has_sent && s->now - s->fig_sent_at < MP_FIGURE_SEND_MIN_MS)
        return;
    if (s->fig_len && send_next(s) == MP_OK) {
        s->fig_sent_at = s->now;
        s->fig_has_sent = 1;
    }
}

void mp_sess_fig_join_drain(mp_sess *s)
{
    if (!s->link)
        return;
    for (int round = 0; round < 2; round++) {   /* what is held, then a list the game wrote on leaving (mt_fhn_bye) */
        take(s);
        int r = MP_OK;
        for (unsigned k = 0; s->fig_len && r == MP_OK && k <= MP_MAX_FIGURE_QUEUED; k++)
            r = send_next(s);
        if (r == MP_E_AGAIN)
            return;
    }
}
