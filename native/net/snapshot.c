/* World snapshot, see snapshot.h. */
#include "snapshot.h"
#include "mp_err.h"
#include <string.h>

static const char *const NAMES[MP_SNAP_FILES] = { MP_SNAP_WORLD_NAME, MP_SNAP_TERRAIN_NAME };   /* for the log; index: file id - 1 */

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
    if ((m->file_id != MP_SNAP_WORLD && m->file_id != MP_SNAP_TERRAIN) || m->chunks < 0 || m->bytes < 0 ||
        (uint32_t)m->bytes > MP_MAX_SNAPSHOT_FILE_BYTES || m->chunks > m->bytes || (m->bytes == 0 && m->chunks != 0) ||
        (m->bytes > 0 && m->chunks == 0)) {
        mp_logf(r->log, MP_LOG_ERROR, "[CLIENT] Invalid snapshot metadata; ignoring.");
        return;
    }
    unsigned i = m->file_id - 1u;
    mp_snap_file *f = &r->f[i];
    close_one(r, i, 0);
    if (!r->in_progress) {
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
    if (m->file_id != MP_SNAP_WORLD && m->file_id != MP_SNAP_TERRAIN)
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
        f->active = 1;
        return;
    }
    f->active = 0;
    f->done = 1;
}

static void on_done(mp_snap_rx *r)
{
    int ok = r->in_progress && r->f[MP_SNAP_WORLD - 1].done;
    for (unsigned i = 0; i < MP_SNAP_FILES; i++)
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
    unsigned i = c.file_id - 1u;   /* mp_codec_snap only passes the two known ids */
    mp_snap_file *f = &r->f[i];
    if (!f->open)
        return;
    if (c.len > MP_MAX_SNAPSHOT_CHUNK_BYTES || c.seq != f->next || c.len > (uint32_t)(f->bytes - f->got) ||
        plat_fs_pwrite(&f->fh, (uint64_t)f->got, c.data, c.len) != MP_OK) {
        close_one(r, i, 1);   /* out of order, too much, or the disk refused: the file is dropped and snap_done will say no */
        return;
    }
    f->next++;
    f->got += (int32_t)c.len;
}

int mp_snap_rx_busy(const mp_snap_rx *r) { return r && r->in_progress; }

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
    t->phase = MP_SNAP_TX_WAIT;
    t->started = now;
    if (mp_snap_ask(t->env.files) != MP_OK) {   /* removes an old mp_snap_ready, writes mp_snap_request */
        mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] Snapshot failed: cannot write mp_snap_request.");
        tx_end(t);
    }
}

static void tx_wait(mp_snap_tx *t, uint64_t now)
{
    /* a ready file older than this request answers an earlier one the game finished late; it is not this world */
    if (!mp_snap_answered(t->env.files)) {
        if (now - t->started > MP_SNAP_TIMEOUT_MS) {
            mp_logf(t->env.log, MP_LOG_ERROR, "[HOST] The game did not write a snapshot within %u s; the partner gets no world this time.",
                    MP_SNAP_TIMEOUT_MS / 1000u);
            mp_snap_give_up(t->env.files);
            tx_end(t);
        }
        return;
    }
    for (unsigned i = 0; i < MP_SNAP_FILES; i++)
        t->have[i] = mp_snap_open(t->env.files, (uint8_t)(i + 1u), &t->fh[i]) == MP_OK && plat_fs_size(&t->fh[i], &t->size[i]) == MP_OK;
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
    t->file = 0;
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
    if (t->file >= MP_SNAP_FILES) {
        int r = tx_send_msg(t, MP_MSG_SNAP_DONE, 0, 0, 0);
        if (r != MP_OK)
            return MP_E_AGAIN;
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
    if (t->phase == MP_SNAP_TX_SEND)
        for (unsigned k = 0; k < MP_SNAP_SEND_BUDGET && t->phase == MP_SNAP_TX_SEND; k++) {
            int r = tx_step(t);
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
    tx_end(t);
}

int mp_snap_tx_busy(const mp_snap_tx *t) { return t && t->phase != MP_SNAP_TX_IDLE; }
