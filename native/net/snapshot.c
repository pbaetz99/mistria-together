/* World snapshot, see snapshot.h. */
#include "snapshot.h"
#include "mp_err.h"
#include <string.h>

static const char *const NAMES[MP_SNAP_FILES] = { MP_SNAP_WORLD_NAME, MP_SNAP_TERRAIN_NAME, MP_SNAP_ART_NAME };

static uint32_t cap_of(uint8_t id) { return id == MP_SNAP_ART ? MP_MAX_ART_BYTES : MP_MAX_SNAPSHOT_FILE_BYTES; }   /* for the log; index: file id - 1 */

/* ---------- receiving side ---------- */

int mp_snap_rx_init(mp_snap_rx *r, mp_files *files, const mp_log *log)
{
    if (!r || !files)
        return MP_E_ARG;
    memset(r, 0, sizeof *r);
    r->files = files;
    r->log = log;
    for (unsigned i = 0; i < MP_SNAP_FILES; i++)
        r->f[i].fh.h = -1;
    return MP_OK;
}

/* CloseOne */
static void close_one(mp_snap_rx *r, unsigned i, int delete_part)
{
    mp_snap_file *f = &r->f[i];
    if (!f->open)
        return;
    if (delete_part)
        mp_snap_part_drop(r->files, (uint8_t)(i + 1u), &f->fh);
    else
        plat_fs_close(&f->fh);
    f->open = f->active = 0;
    f->next = f->chunks = f->bytes = f->got = 0;
}

/* CleanupSnapshot */
static void cleanup(mp_snap_rx *r, int delete_parts)
{
    for (unsigned i = 0; i < MP_SNAP_FILES; i++) {
        close_one(r, i, delete_parts);
        r->f[i].active = r->f[i].done = r->f[i].begun = 0;
    }
    r->in_progress = 0;
}

static void on_begin(mp_snap_rx *r, const mp_msg *m)
{
    if (m->file_id < MP_SNAP_WORLD || m->file_id > MP_SNAP_ART || m->chunks < 0 || m->bytes < 0 ||
        (uint32_t)m->bytes > cap_of(m->file_id) || m->chunks > m->bytes || (m->bytes == 0 && m->chunks != 0) ||
        (m->bytes > 0 && m->chunks == 0)) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] Invalid snapshot metadata; ignoring.");
        return;
    }
    unsigned i = m->file_id - 1u;
    mp_snap_file *f = &r->f[i];
    close_one(r, i, 0);
    if (m->file_id == MP_SNAP_ART)
        br_sha256_init(&r->art_hash);
    else if (!r->in_progress) {
        for (unsigned k = 0; k < MP_SNAP_FILES; k++)
            r->f[k].done = r->f[k].begun = 0;
        r->in_progress = 1;
    }
    f->begun = 1;
    /* FileMode.Create: a fresh file; an old .part (or a link someone put there) goes first, the open follows no link */
    if (mp_snap_part_open(r->files, m->file_id, &f->fh) != MP_OK) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] snap_begin %s: cannot write the part file.", NAMES[i]);
        return;   /* begun but never complete: snap_done rejects the snapshot */
    }
    f->open = f->active = 1;
    f->next = f->got = 0;
    f->chunks = m->chunks;
    f->bytes = m->bytes;
    mp_logf(r->log, MP_LOG_INFO, "[CLIENT] Receiving %s (%d bytes)...", NAMES[i], (int)m->bytes);
}

static void on_end(mp_snap_rx *r, const mp_msg *m)
{
    if (m->file_id < MP_SNAP_WORLD || m->file_id > MP_SNAP_ART)
        return;   /* a null name, or one off the list: nothing of ours is open under it */
    unsigned i = m->file_id - 1u;
    mp_snap_file *f = &r->f[i];
    if (!f->open || f->next != f->chunks || f->got != f->bytes) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] Incomplete snapshot %s; ignoring.", NAMES[i]);
        close_one(r, i, 1);
        return;
    }
    close_one(r, i, 0);
    if (mp_snap_part_commit(r->files, m->file_id, &f->fh) != MP_OK) {   /* removes the part itself */
        /* counted as complete only once it is in place; it stays active so snap_done rejects the snapshot */
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] snap_end %s: cannot move the file into place.", NAMES[i]);
        f->active = m->file_id != MP_SNAP_ART;   /* the pictures set is in no world round: inactive, or it holds updates (AP-53) */
        return;
    }
    f->active = 0;
    f->done = 1;
    if (m->file_id == MP_SNAP_ART) {
        uint8_t h[MP_SHA256_BYTES];
        char hex[2u * MP_SHA256_BYTES + 1u];
        static const char X[] = "0123456789abcdef";
        br_sha256_out(&r->art_hash, h);
        for (unsigned k = 0; k < MP_SHA256_BYTES; k++) {
            hex[2u * k] = X[h[k] >> 4];
            hex[2u * k + 1u] = X[h[k] & 15u];
        }
        hex[2u * MP_SHA256_BYTES] = 0;
        if (mp_art_rx_note(r->files, hex) != MP_OK)
            mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] art_rx.sha could not be written.");
        else
            mp_logf(r->log, MP_LOG_INFO, "[CLIENT] The partner's pictures set arrived (%d bytes); it is built in at the next start.", (int)f->bytes);
        f->done = 0;   /* not part of any world round */
    }
}

static void on_done(mp_snap_rx *r)
{
    int ok = r->in_progress && r->f[MP_SNAP_WORLD - 1].done;
    for (unsigned i = 0; i < MP_SNAP_ART - 1u; i++)   /* the pictures set stands alone: a broken one never blocks the world */
        if (r->f[i].active || r->f[i].begun != r->f[i].done)   /* every file the host announced is complete, a dropped one included */
            ok = 0;
    if (!ok) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] Snapshot completion rejected; files are incomplete.");
        cleanup(r, 1);
        return;
    }
    if (mp_snap_apply(r->files) != MP_OK) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] snap_done: cannot write mp_apply_world.");
        cleanup(r, 0);   /* the round ends here too: a repeated snap_done must not apply this world without a new copy */
        return;
    }
    mp_logf(r->log, MP_LOG_INFO, "[CLIENT] World snapshot complete -> apply requested.");
    cleanup(r, 0);
}

void mp_snap_rx_control(mp_snap_rx *r, const mp_msg *m)
{
    if (!r || !m)
        return;
    if (m->kind == MP_MSG_SNAP_BEGIN)
        on_begin(r, m);
    else if (m->kind == MP_MSG_SNAP_END)
        on_end(r, m);
    else if (m->kind == MP_MSG_SNAP_DONE)
        on_done(r);
}

void mp_snap_rx_chunk(mp_snap_rx *r, const mp_packet *pkt)
{
    mp_snap_chunk c;
    if (!r || !pkt || mp_codec_snap(pkt, &c) != MP_OK)
        return;
    unsigned i = c.file_id - 1u;   /* mp_codec_snap only passes the three known ids */
    mp_snap_file *f = &r->f[i];
    if (!f->open)
        return;
    if (c.len > MP_MAX_SNAPSHOT_CHUNK_BYTES || c.seq != f->next || c.len > (uint32_t)(f->bytes - f->got) ||
        plat_fs_pwrite(&f->fh, (uint64_t)f->got, c.data, c.len) != MP_OK) {
        close_one(r, i, 1);   /* out of order, too much, or the disk refused: the file is dropped and snap_done will say no */
        return;
    }
    if (c.file_id == MP_SNAP_ART)
        br_sha256_update(&r->art_hash, c.data, c.len);
    f->next++;
    f->got += (int32_t)c.len;
}

int mp_snap_rx_busy(const mp_snap_rx *r) { return r && (r->in_progress || r->f[MP_SNAP_ART - 1].active); }   /* AP-53: the pictures set too */

void mp_snap_rx_close(mp_snap_rx *r)
{
    if (r)
        cleanup(r, 1);
}

/* ---------- sending side ---------- */

int mp_snap_tx_init(mp_snap_tx *t, const mp_snap_env *env)
{
    if (!t || !env || !env->files || !env->send || !env->mono_ms)
        return MP_E_ARG;
    memset(t, 0, sizeof *t);
    t->env = *env;
    for (unsigned i = 0; i < MP_SNAP_FILES; i++)
        t->fh[i].h = -1;
    return MP_OK;
}

/* SnapshotRequestGate.End */
static void tx_end(mp_snap_tx *t)
{
    for (unsigned i = 0; i < MP_SNAP_FILES; i++) {
        plat_fs_close(&t->fh[i]);
        t->have[i] = 0;
    }
    if (t->phase != MP_SNAP_TX_IDLE) {
        t->has_last = 1;
        t->last_end = t->env.mono_ms(t->env.ctx);
    }
    t->phase = MP_SNAP_TX_IDLE;
}

void mp_snap_tx_request(mp_snap_tx *t)
{
    if (!t)
        return;
    uint64_t now = t->env.mono_ms(t->env.ctx);
    /* The world the game has yet to take is newer than this ask; a join's world on its way is the one she asks for again: a queued
     * second copy would land after her start, in plain view (17.12.2026). A taken request of a later round queues it as before. */
    if ((t->phase == MP_SNAP_TX_WAIT && mp_snap_untaken(t->env.files)) || (t->phase != MP_SNAP_TX_IDLE && t->join))
        return;
    if (t->phase != MP_SNAP_TX_IDLE || (t->has_last && now - t->last_end < MP_SNAPSHOT_REQUEST_MIN_MS)) {
        if (!t->drop_logged)
            mp_logf(t->env.log, MP_LOG_INFO, "[HOST] Snapshot request came within %u s of the last one; dropped for now, served once the gap has passed.",
                    MP_SNAPSHOT_REQUEST_MIN_MS / 1000u);
        t->drop_logged = 1;
        if (!t->pending) {   /* the first waiter arms the retry */
            t->pending = 1;
            t->retry_at = now + MP_SNAPSHOT_REQUEST_MIN_MS;
        }
        return;
    }
    t->drop_logged = 0;
    t->wait_logged = 0;
    t->join = !t->served;   /* the first world since she came */
    t->served = 1;
    t->phase = MP_SNAP_TX_WAIT;
    t->started = t->untaken_at = now;
    if (mp_snap_ask(t->env.files) != MP_OK) {   /* removes an old mp_snap_ready, writes mp_snap_request */
        mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] Snapshot failed: cannot write mp_snap_request.");
        tx_end(t);
    }
}

static void tx_wait(mp_snap_tx *t, uint64_t now)
{
    /* a ready file older than this request answers an earlier one the game finished late; it is not this world */
    if (!mp_snap_answered(t->env.files)) {
        /* Not taken yet: his game is outside its world (title lobby, loading, night screen) and answers once it is in (MpWorld.gml
         * mp_world_tick). Giving up here left her without a world on real PCs (17.12.2026); the 20 s count from the take (last seen untaken). */
        if (mp_snap_untaken(t->env.files)) {
            if (now - t->started > MP_SNAP_TIMEOUT_MS && !t->wait_logged) {
                mp_logf(t->env.log, MP_LOG_INFO, "[HOST] The game has not taken the snapshot request for %u s (not in the world yet); still waiting.",
                        MP_SNAP_TIMEOUT_MS / 1000u);
                t->wait_logged = 1;
            }
            t->untaken_at = now;
            return;
        }
        if (now - t->untaken_at > MP_SNAP_TIMEOUT_MS) {
            mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] The game did not write a snapshot within %u s; the partner gets no world this time.",
                    MP_SNAP_TIMEOUT_MS / 1000u);
            mp_snap_give_up(t->env.files);
            tx_end(t);
        }
        return;
    }
    for (unsigned i = 0; i < MP_SNAP_FILES; i++)
        t->have[i] = (i + 1u != MP_SNAP_ART || mp_art_wanted(t->env.files)) &&
                     mp_snap_open(t->env.files, (uint8_t)(i + 1u), &t->fh[i]) == MP_OK && plat_fs_size(&t->fh[i], &t->size[i]) == MP_OK;
    if (t->have[MP_SNAP_ART - 1u] && t->size[MP_SNAP_ART - 1u] > MP_MAX_ART_BYTES) {
        mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] The pictures set exceeds %u bytes; not sent.", MP_MAX_ART_BYTES);
        plat_fs_close(&t->fh[MP_SNAP_ART - 1u]);
        t->have[MP_SNAP_ART - 1u] = 0;
    }
    if (!t->have[0]) {   /* no world file: nothing to send */
        tx_end(t);
        return;
    }
    if (t->size[0] > MP_MAX_SNAPSHOT_FILE_BYTES || (t->have[1] && t->size[1] > MP_MAX_SNAPSHOT_FILE_BYTES)) {
        mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] Snapshot exceeds %u bytes per file; not sent.", MP_MAX_SNAPSHOT_FILE_BYTES);
        tx_end(t);
        return;
    }
    t->phase = MP_SNAP_TX_SEND;
    t->pace_at = now;
    t->credit = (uint64_t)MP_SNAP_PACE_BURST * MP_SNAPSHOT_CHUNK_BYTES;
    t->file = 0;
    t->done_sent = 0;
    t->step = 0;
    t->seq = 0;
}

static int tx_send_msg(mp_snap_tx *t, int kind, unsigned file, int32_t chunks, int32_t bytes)
{
    uint8_t json[160];
    mp_msg m;
    memset(&m, 0, sizeof m);
    m.kind = kind;
    m.file_id = (uint8_t)(file + 1u);
    m.chunks = chunks;
    m.bytes = bytes;
    int n = mp_msg_encode(json, sizeof json, &m);
    if (n < 0)
        return n;
    n = mp_codec_enc_json(t->pkt, sizeof t->pkt, json, (size_t)n);
    return n < 0 ? n : t->env.send(t->env.ctx, t->pkt, (size_t)n);
}

/* SendSnapshot / SendFile, one packet per call: MP_OK went out, MP_E_AGAIN the link took nothing, another error ends the snapshot */
static int tx_step(mp_snap_tx *t)
{
    if (t->file == MP_SNAP_ART - 1u && !t->done_sent) {
        if (tx_send_msg(t, MP_MSG_SNAP_DONE, 0, 0, 0) != MP_OK)
            return MP_E_AGAIN;
        t->done_sent = 1;
        return MP_OK;
    }
    if (t->file >= MP_SNAP_FILES) {
        tx_end(t);
        return MP_OK;
    }
    if (!t->have[t->file]) {
        t->file++;
        return MP_OK;
    }
    uint64_t size = t->size[t->file];
    int32_t total = (int32_t)((size + MP_SNAPSHOT_CHUNK_BYTES - 1u) / MP_SNAPSHOT_CHUNK_BYTES);
    if (t->step == 0) {
        if (tx_send_msg(t, MP_MSG_SNAP_BEGIN, t->file, total, (int32_t)size) != MP_OK)
            return MP_E_AGAIN;
        t->step = 1;
        t->seq = 0;
    } else if (t->step == 1 && t->seq < total) {
        uint8_t data[MP_SNAPSHOT_CHUNK_BYTES];
        uint64_t off = (uint64_t)t->seq * MP_SNAPSHOT_CHUNK_BYTES;
        size_t len = size - off < MP_SNAPSHOT_CHUNK_BYTES ? (size_t)(size - off) : MP_SNAPSHOT_CHUNK_BYTES;
        if (plat_fs_pread(&t->fh[t->file], off, data, len) != MP_OK) {
            mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] Snapshot failed: %s changed while it was sent.", NAMES[t->file]);
            return MP_E_IO;
        }
        int n = mp_codec_enc_snap(t->pkt, sizeof t->pkt, (uint8_t)(t->file + 1u), t->seq, data, len);
        if (n < 0)
            return MP_E_IO;
        if (t->env.send(t->env.ctx, t->pkt, (size_t)n) != MP_OK)
            return MP_E_AGAIN;
        t->seq++;
    } else {
        if (tx_send_msg(t, MP_MSG_SNAP_END, t->file, 0, 0) != MP_OK)
            return MP_E_AGAIN;
        if (t->file == MP_SNAP_ART - 1u)
            mp_art_sent(t->env.files);   /* once per flag: the mod sets it again only while the partner still lacks the set */
        t->file++;
        t->step = 0;
    }
    return MP_OK;
}

void mp_snap_tx_tick(mp_snap_tx *t)
{
    if (!t)
        return;
    uint64_t now = t->env.mono_ms(t->env.ctx);
    if (t->phase == MP_SNAP_TX_WAIT)
        tx_wait(t, now);
    if (t->phase == MP_SNAP_TX_SEND && t->pace) {
        uint64_t cap = (uint64_t)MP_SNAP_PACE_BURST * MP_SNAPSHOT_CHUNK_BYTES;
        uint64_t add = now > t->pace_at ? (now - t->pace_at) * t->pace : 0;
        t->credit = t->credit + add > cap ? cap : t->credit + add;
        t->pace_at = now;
    }
    if (t->phase == MP_SNAP_TX_SEND)
        for (unsigned k = 0; k < MP_SNAP_SEND_BUDGET && t->phase == MP_SNAP_TX_SEND; k++) {
            if (t->pace && t->credit < MP_SNAPSHOT_CHUNK_BYTES)
                break;   /* the rest waits for the link's rate: a state must not queue behind a world in Steam's buffer */
            int r = tx_step(t);
            if (r == MP_OK && t->pace)
                t->credit -= MP_SNAPSHOT_CHUNK_BYTES;   /* every packet counts as a piece: begin/end/done are rare */
            if (r == MP_E_AGAIN)
                break;
            if (r != MP_OK)
                tx_end(t);
        }
    if (t->pending && now >= t->retry_at) {
        t->pending = 0;
        mp_snap_tx_request(t);
    }
}

void mp_snap_tx_close(mp_snap_tx *t)
{
    if (!t)
        return;
    t->pending = 0;
    t->served = 0;   /* the next partner's first ask is her join */
    if (t->phase == MP_SNAP_TX_WAIT)
        mp_snap_give_up(t->env.files);   /* no game should write a world for a partner who is gone */
    tx_end(t);
}

int mp_snap_tx_busy(const mp_snap_tx *t) { return t && t->phase != MP_SNAP_TX_IDLE; }
