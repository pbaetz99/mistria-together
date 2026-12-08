/* Offering this side's bundle to the partner (port of OfferSource.cs and the serving half of UpdateTransfer.cs): checks
 * offer/bundle.mmpu in the background, says what is there, and answers the partner's requests for pieces of it. */
#include "update_int.h"
#include "mp_err.h"
#include <string.h>

#define CHUNK MP_UPDATE_CHUNK_BYTES

/* ---- offering this side's bundle ---- */

static plat_stamp missing_stamp(void)
{
    plat_stamp s = { 0, UINT64_MAX, 0 };
    return s;
}
static int same_stamp(const plat_stamp *a, const plat_stamp *b) { return a->mtime_ns == b->mtime_ns && a->size == b->size && a->id == b->id; }

/* MP_OK and the stamp of offer/bundle.mmpu (missing_stamp when there is none), or MP_E_IO */
static int stat_offer(const mp_update *u, plat_stamp *st)
{
    char p[PLAT_PATH_MAX];
    if (mp_upd_path_of(p, u, "offer/bundle.mmpu") != MP_OK)
        return MP_E_LIMIT;
    int r = plat_file_stamp(p, st);
    if (r == MP_E_AGAIN) {
        *st = missing_stamp();
        return MP_OK;
    }
    return r;
}

static void check_reject(mp_update *u, const plat_stamp *st, const char *why)
{
    plat_fs_close(&u->src_fh);
    u->check_active = 0;
    u->src_id[0] = 0;
    u->scanned_stamp = *st;
    u->scanned_valid = 1;
    WARN(u, "the bundle in the offer folder is not offered: %s", why);
}

static void check_begin(mp_update *u, const plat_stamp *st)
{
    char p[PLAT_PATH_MAX];
    uint64_t size;
    u->scanned_valid = 0;
    if (mp_upd_path_of(p, u, "offer/bundle.mmpu") != MP_OK || plat_fs_open(&u->src_fh, p, PLAT_FS_READ) != MP_OK) {
        if (mp_upd_once(u, SAY_NO_OPEN))   /* usually a copy still going on: looked at again on the next round, said once */
            WARN(u, "the bundle in the offer folder cannot be opened right now");
        return;
    }
    if (plat_fs_size(&u->src_fh, &size) != MP_OK || size != st->size) {
        plat_fs_close(&u->src_fh);
        return;
    }
    size_t n = size < MP_BUNDLE_HEAD_MAX ? (size_t)size : MP_BUNDLE_HEAD_MAX;
    if (plat_fs_pread(&u->src_fh, 0, u->head, n) != MP_OK) {
        plat_fs_close(&u->src_fh);
        return;
    }
    int total = mp_bundle_head_length(u->head, n);
    if (total < 0 || (size_t)total > n) {
        check_reject(u, st, "not an update bundle");
        return;
    }
    if (mp_bundle_open(&u->b, u->head, n, u->env.pub) != MP_OK) {
        check_reject(u, st, u->b.why ? u->b.why : "refused");
        return;
    }
    if (u->b.total_length != size) {
        check_reject(u, st, "the file has the wrong length");
        return;
    }
    u->check_stamp = *st;
    u->check_active = 1;
}

static void check_step(mp_update *u)
{
    plat_stamp st;
    int r = mp_bundle_scan(&u->b, mp_upd_rd_fh, &u->src_fh, NULL, MP_UPDATE_SCAN_BUDGET);
    if (r == MP_E_AGAIN)
        return;
    plat_fs_close(&u->src_fh);
    u->check_active = 0;
    if (r == MP_E_IO || stat_offer(u, &st) != MP_OK || !same_stamp(&st, &u->check_stamp))
        return;   /* unreadable or changed meanwhile: look again on the next round */
    if (r != MP_OK) {
        check_reject(u, &u->check_stamp, u->b.why ? u->b.why : "refused");
        return;
    }
    mp_bundle_id_hex(&u->b, u->src_id);
    u->src_seq = u->b.seq;
    u->src_size = (int64_t)u->b.total_length;
    memcpy(u->src_version, u->b.version, sizeof u->src_version);
    u->scanned_stamp = u->check_stamp;
    u->scanned_valid = 1;
    SAY(u, "offer seq %lld (%s), %lld bytes", (long long)u->src_seq, u->src_version, (long long)u->src_size);
}

/* Looks at the offer file when due: only when its size, time or identity changed, at most every 5 seconds. */
static void source_tick(mp_update *u, uint64_t now)
{
    plat_stamp st;
    if (u->check_active) {
        check_step(u);
        return;
    }
    if (u->has_refresh && now - u->last_refresh < MP_UPDATE_OFFER_CHECK_MS)
        return;
    u->has_refresh = 1;
    u->last_refresh = now;
    if (stat_offer(u, &st) != MP_OK || (u->scanned_valid && same_stamp(&st, &u->scanned_stamp)))
        return;
    if (st.size == UINT64_MAX) {
        u->src_id[0] = 0;
        u->scanned_stamp = st;
        u->scanned_valid = 1;
        return;
    }
    check_begin(u, &st);
}

/* tells the partner what changed: a GONE for what it was told, an OFFER for what is there now; the same change is tried
 * again next tick when a packet was not sent */
static void announce(mp_update *u)
{
    if (strcmp(u->src_id, u->sent_id) == 0)
        return;
    if (u->sent_id[0]) {
        if (mp_upd_send_gone(u, u->sent_id) != MP_OK)
            return;
        u->sent_id[0] = 0;
    }
    if (u->src_id[0]) {
        mp_msg m;
        memset(&m, 0, sizeof m);
        m.kind = MP_MSG_UPD_OFFER;
        memcpy(m.id, u->src_id, sizeof m.id);
        m.seq = u->src_seq;
        memcpy(m.version, u->src_version, sizeof m.version);
        m.size = u->src_size;
        m.chunks = (int32_t)((u->src_size + (int64_t)CHUNK - 1) / (int64_t)CHUNK);
        if (mp_upd_send_msg(u, &m) != MP_OK)
            return;
        memcpy(u->sent_id, u->src_id, sizeof u->sent_id);
    }
}

/* the partner asks for pieces of the offered bundle */
void mp_upd_serve(mp_update *u, const mp_msg *m)
{
    uint8_t buf[CHUNK], pkt[CHUNK + 32];
    char p[PLAT_PATH_MAX];
    plat_stamp st;
    plat_fh fh;
    uint64_t now = mp_upd_now(u);
    int64_t chunks = (u->src_size + (int64_t)CHUNK - 1) / (int64_t)CHUNK;
    if (!u->src_id[0] || strcmp(u->src_id, m->id) != 0 || !mp_upd_bound(u))
        return;
    if (m->from < 0 || m->count < 1 || m->count > (int32_t)MP_UPDATE_WINDOW_CHUNKS || (int64_t)m->from + m->count > chunks || (u->has_served && now - u->last_served < MP_UPDATE_REQUEST_MIN_MS))
        return;
    u->has_served = 1;
    u->last_served = now;
    if (stat_offer(u, &st) != MP_OK || !same_stamp(&st, &u->scanned_stamp)) {   /* the file changed since the check: no piece of it is sent */
        (void)mp_upd_send_gone(u, u->src_id);
        u->src_id[0] = 0;   /* nothing is offered until the new file is checked; the same content is then offered again, as new */
        u->sent_id[0] = 0;
        u->scanned_valid = 0;
        u->has_refresh = 0;
        return;
    }
    if (mp_upd_path_of(p, u, "offer/bundle.mmpu") != MP_OK || plat_fs_open(&fh, p, PLAT_FS_READ) != MP_OK) {
        if (mp_upd_once(u, SAY_NO_READ))
            SAY(u, "cannot read the offered bundle");
        return;
    }
    for (int32_t i = m->from; i < m->from + m->count; i++) {
        int64_t left = u->src_size - (int64_t)i * (int64_t)CHUNK;
        size_t want = left < (int64_t)CHUNK ? (size_t)left : CHUNK;
        int w;
        if (plat_fs_pread(&fh, (uint64_t)i * CHUNK, buf, want) != MP_OK ||
            (w = mp_codec_enc_update(pkt, sizeof pkt, u->src_id, i, buf, want)) <= 0 || u->env.send(u->env.ctx, pkt, (size_t)w) != MP_OK)
            break;   /* the partner asks again after its retry time */
    }
    plat_fs_close(&fh);
}


void mp_upd_offer_tick(mp_update *u, uint64_t now)
{
    if (u->dl.phase == MP_UPD_IDLE)   /* the shared bundle slot belongs to a download while one runs */
        source_tick(u, now);
    announce(u);
}
