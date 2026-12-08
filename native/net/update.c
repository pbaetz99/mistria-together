/* Update transfer of the net part: see update.h. Port of UpdateTransfer.cs, UpdateStore.cs and OfferSource.cs; the bundle is
 * checked and unpacked in one pass (bundle.h), so a staged update is a folder, not a file. */
#include "update_int.h"
#include "json.h"
#include "mp_err.h"
#include <string.h>

#define CHUNK MP_UPDATE_CHUNK_BYTES

/* What a failed bundle costs. The id in an offer is the partner's word until the whole file hashes to it, so only a failure of
 * a file that does hash to its id is written to attempts.txt (COUNT_BOUND); any other refusal only counts for this session. */
enum { COUNT_NONE, COUNT_SESSION, COUNT_BOUND };
#define SYNC_TICK_MS 4u   /* durability work per tick: at least one file, then until this much time has passed */

static size_t bounded_len(const char *s, size_t max)
{
    size_t n = 0;
    while (n < max && s[n])
        n++;
    return n;
}

static int hexv(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }

/* ---- paths: everything lives under u->dir ---- */

int mp_upd_path_of(char *out, const mp_update *u, const char *rel)
{
    int n = snprintf(out, PLAT_PATH_MAX, "%s/%s", u->dir, rel);
    return n < 0 || (size_t)n >= PLAT_PATH_MAX ? MP_E_LIMIT : MP_OK;
}
static int staged_path(char *out, const mp_update *u, int64_t seq, const char *suffix)
{
    int n = snprintf(out, PLAT_PATH_MAX, "%s/staged-%lld%s", u->dir, (long long)seq, suffix);
    return n < 0 || (size_t)n >= PLAT_PATH_MAX ? MP_E_LIMIT : MP_OK;
}
static int part_path(char *out, const mp_update *u, const char *id)
{
    int n = snprintf(out, PLAT_PATH_MAX, "%s/incoming/%s.part", u->dir, id);
    return n < 0 || (size_t)n >= PLAT_PATH_MAX ? MP_E_LIMIT : MP_OK;
}

/* ---- the JSON files of the store ---- */

static int64_t installed_seq(const mp_update *u)
{
    char p[PLAT_PATH_MAX];
    uint8_t buf[512];
    static const char *const names[] = { "seq" };
    mp_json_val v[1];
    int64_t seq = 0;
    long n;
    if (mp_upd_path_of(p, u, "installed.json") != MP_OK || (n = plat_file_read(p, buf, sizeof buf)) <= 0)
        return 0;
    if (mp_json_check(buf, (size_t)n, 0, names, 1, v) != MP_OK || mp_json_int(buf, &v[0], 0, INT64_MAX, &seq) != MP_OK)
        return 0;
    return seq;
}

/* what a bundle has to beat to count as an update: installed, or the running build's own seq when installed.json is missing */
int64_t mp_upd_floor_seq(const mp_update *u)
{
    int64_t i = installed_seq(u);
    return i > u->env.min_seq ? i : u->env.min_seq;
}

int64_t mp_update_have_seq(const mp_update *u)
{
    int64_t f = mp_upd_floor_seq(u);
    return f > u->staged_seq ? f : u->staged_seq;
}

static void staged_load(mp_update *u)
{
    char p[PLAT_PATH_MAX], id[MP_UPD_ID_HEX + 2], folder[PLAT_PATH_MAX];
    uint8_t buf[1024];
    static const char *const names[] = { "id", "seq" };
    mp_json_val v[2];
    int64_t seq;
    long n;
    if (mp_upd_path_of(p, u, "staged.json") != MP_OK || (n = plat_file_read(p, buf, sizeof buf)) <= 0)
        return;
    if (mp_json_check(buf, (size_t)n, MP_JSON_UNIQUE_KEYS, names, 2, v) != MP_OK || mp_json_str(buf, &v[0], id, sizeof id) != (int)MP_UPD_ID_HEX ||
        !mp_upd_is_id(id) || mp_json_int(buf, &v[1], 1, MP_BUNDLE_MAX_SEQ, &seq) != MP_OK)
        return;
    if (staged_path(folder, u, seq, "") != MP_OK || !plat_fs_is_dir(folder))
        return;
    memcpy(u->staged_id, id, sizeof u->staged_id);
    u->staged_seq = seq;
}

/* a download figure is worth writing: every 5 points and 5 s, and 100 % */
static int progress_due(mp_update *u, int percent, uint64_t now)
{
    if (u->has_progress && (percent < u->last_progress + 5 || now - u->last_progress_at < 5000) && percent != 100)
        return 0;
    u->has_progress = 1;
    u->last_progress = percent;
    u->last_progress_at = now;
    return 1;
}

/* ---- messages out ---- */

int mp_upd_send_msg(mp_update *u, const mp_msg *m)
{
    uint8_t json[640], pkt[700];
    int n = mp_msg_encode(json, sizeof json, m);
    if (n <= 0)
        return MP_E_ARG;
    int w = mp_codec_enc_json(pkt, sizeof pkt, json, (size_t)n);
    return w > 0 ? u->env.send(u->env.ctx, pkt, (size_t)w) : w;
}

int mp_upd_send_gone(mp_update *u, const char *id)
{
    mp_msg m;
    memset(&m, 0, sizeof m);
    m.kind = MP_MSG_UPD_GONE;
    memcpy(m.id, id, MP_UPD_ID_HEX + 1);
    return mp_upd_send_msg(u, &m);
}

/* ---- state helpers ---- */

static void dl_clear(mp_update *u)
{
    memset(&u->dl, 0, sizeof u->dl);
    memset(&u->ext, 0, sizeof u->ext);
    u->dl.part.h = -1;
    u->ext.fh.h = -1;
}

static void close_work(mp_update *u)
{
    plat_fs_close(&u->ext.fh);
    plat_fs_close(&u->dl.part);
}

static void check_cancel(mp_update *u)
{
    if (u->check_active) {
        plat_fs_close(&u->src_fh);
        u->check_active = 0;
        u->scanned_valid = 0;
    }
}

/* Ends the download or the unpacking: the part and the unfinished folder go and the offer is dropped. A bundle that failed
 * counts for the session (COUNT_SESSION), and in attempts.txt too when it is tied to its id (COUNT_BOUND). A disk error counts
 * for nothing: it says nothing about the bundle. */
static void dl_abort(mp_update *u, const char *why, int count)
{
    char path[PLAT_PATH_MAX], id[MP_UPD_ID_HEX + 1];
    long long seq = (long long)u->dl.seq;
    memcpy(id, u->dl.id, sizeof id);
    close_work(u);
    if (u->dl.tmp_path[0])
        (void)plat_fs_remove_tree(u->dl.tmp_path);
    if (part_path(path, u, id) == MP_OK)
        (void)plat_file_remove(path);
    if (count != COUNT_NONE)
        u->refusals++;
    if (count == COUNT_BOUND)
        mp_upd_attempts_bump(u, id);
    dl_clear(u);
    u->have_offer = 0;
    SAY(u, "download of seq %lld stopped: %s", seq, why);
}


/* ---- init and session ---- */

static int parse_staged_name(const char *name, int64_t *seq, int *tmp)
{
    size_t i = 0, digits = 0;
    int64_t v = 0;
    if (strncmp(name, "staged-", 7) != 0)
        return 0;
    for (i = 7; name[i] >= '0' && name[i] <= '9'; i++, digits++)
        v = digits < 18 ? v * 10 + (name[i] - '0') : v;
    if (digits == 0 || digits > 18 || (name[i] && strcmp(name + i, ".tmp") != 0))
        return 0;
    *seq = v;
    *tmp = name[i] != 0;
    return 1;
}

/* unfinished unpacking, and folders no staged.json points at */
static void sweep_cb(void *ctx, const char *name)
{
    mp_update *u = ctx;
    char p[PLAT_PATH_MAX];
    int64_t seq;
    int tmp;
    if (!parse_staged_name(name, &seq, &tmp) || (!tmp && u->staged_seq != 0 && seq == u->staged_seq))
        return;
    if (mp_upd_path_of(p, u, name) == MP_OK)
        (void)plat_fs_remove_tree(p);
}

int mp_update_init(mp_update *u, const mp_update_env *env)
{
    if (!u || !env || !env->dir || !env->status_path || !env->send || !env->bound || !env->mono_ms)
        return MP_E_ARG;
    size_t dl = bounded_len(env->dir, MP_UPDATE_DIR_MAX + 1);
    if (dl == 0)
        return MP_E_ARG;
    if (dl > MP_UPDATE_DIR_MAX)
        return MP_E_LIMIT;
#ifdef _WIN32
    if (dl > MP_UPDATE_DIR_WIN_MAX)   /* plat_win.c reaches no path over 259 units; the longest below dir is incoming/<64 hex>.part */
        return MP_E_LIMIT;
#endif
    memset(u, 0, sizeof *u);
    u->env = *env;
    memcpy(u->dir, env->dir, dl);
    dl_clear(u);
    u->src_fh.h = -1;
    if (plat_fs_mkdir(u->dir) != MP_OK)
        return MP_E_IO;
    staged_load(u);
    (void)plat_fs_list(u->dir, sweep_cb, u);
    (void)plat_dir_remove_tmp(u->dir);
    u->connected_at = mp_upd_now(u);
    return MP_OK;
}

void mp_update_close(mp_update *u)
{
    if (!u)
        return;
    if (u->dl.phase != MP_UPD_IDLE) {
        close_work(u);
        if (u->dl.tmp_path[0])
            (void)plat_fs_remove_tree(u->dl.tmp_path);   /* the part stays: the next offer of this bundle resumes it */
        dl_clear(u);
    }
    check_cancel(u);
    u->have_offer = 0;
}

void mp_update_session_start(mp_update *u)
{
    if (!u)
        return;
    mp_update_close(u);
    u->sent_id[0] = 0;
    u->said = 0;
    u->refusals = 0;
    u->has_served = 0;
    u->connected_at = mp_upd_now(u);
}

int mp_update_downloading(const mp_update *u) { return u && u->dl.phase != MP_UPD_IDLE; }

/* ---- the partner's offer ---- */

static int offer_ok(const mp_msg *m)
{
    return m->kind == MP_MSG_UPD_OFFER && mp_upd_is_id(m->id) && m->seq >= 1 && m->seq <= MP_BUNDLE_MAX_SEQ && m->size >= 1 && m->size <= (int64_t)MP_MAX_UPDATE_BUNDLE_BYTES &&
           m->chunks == (int32_t)((m->size + (int64_t)CHUNK - 1) / (int64_t)CHUNK);
}

static void on_offer(mp_update *u, const mp_msg *m)
{
    if (!u->env.pub) {
        if (mp_upd_once(u, SAY_NO_KEY))
            SAY(u, "a partner offers an update, but no update key is built in; ignored");
        return;
    }
    if (!offer_ok(m))
        return;
    if (u->refusals >= MP_MAX_UPDATE_ATTEMPTS) {
        if (mp_upd_once(u, SAY_REFUSED))
            SAY(u, "%u bundles of the partner failed their checks this session; no more are fetched until the next session", u->refusals);
        return;
    }
    int64_t have = mp_update_have_seq(u);
    if (m->seq <= have) {
        if (mp_upd_once(u, SAY_OLD))
            SAY(u, "offer seq %lld is not newer than seq %lld; ignored", (long long)m->seq, (long long)have);
        return;
    }
    if (mp_upd_attempts_get(u, m->id) >= (int)MP_MAX_UPDATE_ATTEMPTS) {
        if (mp_upd_once(u, SAY_FAILED_BEFORE))
            SAY(u, "offer seq %lld failed %u times before; ignored", (long long)m->seq, MP_MAX_UPDATE_ATTEMPTS);
        return;
    }
    if (u->dl.phase != MP_UPD_IDLE && strcmp(u->dl.id, m->id) != 0) {
        if (m->seq <= u->dl.seq)
            return;
        dl_abort(u, "a newer offer came", u->ext.idcheck ? COUNT_SESSION : COUNT_NONE);   /* a failure being id-checked stays counted */
    }
    if (u->dl.phase != MP_UPD_IDLE)
        return;   /* the same bundle again */
    u->offer = *m;
    u->have_offer = 1;
    SAY(u, "offer seq %lld (%s) from the partner, %lld bytes: accepted", (long long)m->seq, m->version, (long long)m->size);
}

static void on_gone(mp_update *u, const mp_msg *m)
{
    if (u->dl.phase != MP_UPD_IDLE && strcmp(u->dl.id, m->id) == 0)
        dl_abort(u, "the partner no longer has this bundle", u->ext.idcheck ? COUNT_SESSION : COUNT_NONE);
    if (u->have_offer && strcmp(u->offer.id, m->id) == 0)
        u->have_offer = 0;
}

/* ---- fetching ---- */

static void request(mp_update *u, uint64_t now)
{
    mp_update_dl *d = &u->dl;
    if ((d->has_get && now - d->last_get < MP_UPDATE_REQUEST_MIN_MS) || !mp_upd_bound(u))
        return;
    int32_t count = d->chunks - d->next;
    mp_msg m;
    memset(&m, 0, sizeof m);
    m.kind = MP_MSG_UPD_GET;
    memcpy(m.id, d->id, MP_UPD_ID_HEX + 1);
    m.from = d->next;
    m.count = count < (int32_t)MP_UPDATE_WINDOW_CHUNKS ? count : (int32_t)MP_UPDATE_WINDOW_CHUNKS;
    if (mp_upd_send_msg(u, &m) != MP_OK)
        return;
    d->win_from = d->next;
    d->win_count = m.count;
    d->awaiting = 1;
    d->has_get = 1;
    d->last_get = d->last_activity = now;
}

typedef struct clear_ctx { const mp_update *u; char keep[MP_UPD_ID_HEX + 8]; } clear_ctx;

static void clear_cb(void *ctx, const char *name)
{
    const clear_ctx *c = ctx;
    char p[PLAT_PATH_MAX];
    if (strcmp(name, c->keep) != 0 && snprintf(p, sizeof p, "%s/incoming/%s", c->u->dir, name) < (int)sizeof p)
        (void)plat_fs_remove_tree(p);
}

static void begin_verify(mp_update *u);

static void start(mp_update *u, uint64_t now)
{
    char inc[PLAT_PATH_MAX], part[PLAT_PATH_MAX];
    clear_ctx cc;
    plat_stamp st;
    uint64_t already = 0, size, free_b, need, keep;
    const mp_msg *o = &u->offer;
    if (mp_upd_path_of(inc, u, "incoming") != MP_OK || plat_fs_mkdir(inc) != MP_OK || part_path(part, u, o->id) != MP_OK) {
        SAY(u, "cannot open the download folder");
        u->have_offer = 0;
        return;
    }
    cc.u = u;
    snprintf(cc.keep, sizeof cc.keep, "%s.part", o->id);
    (void)plat_fs_list(inc, clear_cb, &cc);
    if (plat_file_stamp(part, &st) == MP_OK)
        already = st.size;
    /* the download, then its unpacked copy (the C# side keeps the file itself), and what the disk must keep free */
    need = ((uint64_t)o->size > already ? (uint64_t)o->size - already : 0) + (uint64_t)o->size + MP_UPDATE_DISK_MARGIN;
    if ((u->env.free_bytes ? u->env.free_bytes(u->env.ctx, inc, &free_b) : plat_fs_free(inc, &free_b)) != MP_OK) {
        SAY(u, "cannot read the free disk space; offer seq %lld not downloaded", (long long)o->seq);
        u->have_offer = 0;
        return;
    }
    if (free_b < need) {
        if (mp_upd_once(u, SAY_DISK))
            SAY(u, "not enough free disk space for offer seq %lld; not downloaded", (long long)o->seq);
        u->have_offer = 0;
        return;
    }
    check_cancel(u);   /* the shared bundle slot is needed */
    dl_clear(u);
    u->dl.phase = MP_UPD_DOWNLOAD;
    memcpy(u->dl.id, o->id, sizeof u->dl.id);
    memcpy(u->dl.version, o->version, sizeof u->dl.version);
    u->dl.seq = o->seq;
    u->dl.size = o->size;
    u->dl.chunks = o->chunks;
    u->dl.last_activity = now;
    u->has_progress = 0;
    if (plat_fs_open(&u->dl.part, part, PLAT_FS_RW) != MP_OK || plat_fs_size(&u->dl.part, &size) != MP_OK) {
        dl_abort(u, "cannot open the download file", COUNT_NONE);
        return;
    }
    /* resume: whole pieces only; a file of exactly the offered size is complete, a longer one is not ours to trust */
    keep = size == (uint64_t)o->size ? size : size > (uint64_t)o->size ? 0 : size / CHUNK * CHUNK;
    if (keep != size && plat_fs_truncate(&u->dl.part, keep) != MP_OK) {
        dl_abort(u, "cannot cut the download file", COUNT_NONE);
        return;
    }
    u->dl.next = (int32_t)((keep + CHUNK - 1) / CHUNK);
    if (u->dl.next > 0)
        SAY(u, "resuming at piece %d of %d", (int)u->dl.next, (int)o->chunks);
    if (u->dl.next >= u->dl.chunks)
        begin_verify(u);
    else
        request(u, now);
}

static void progress(mp_update *u, uint64_t now)
{
    mp_update_dl *d = &u->dl;
    int percent = (int)((int64_t)d->next * 100 / d->chunks);
    if (percent / 10 > d->logged_percent / 10) {
        d->logged_percent = percent;
        SAY(u, "downloading %d %%", percent / 10 * 10);
    }
    if (progress_due(u, percent, now))
        mp_upd_status_write(u, "downloading", d->seq, d->version, 0, percent);
}

/* The unpacking of a complete file failed. The id came from the partner and is nothing but its word until the whole file hashes
 * to it, so the failure is only held against the id after that (idcheck_step). The staging folder goes at once. Header failures
 * (header_check) never come here: seq, version and size are the offer's word too, and a true file with a lying offer must not
 * burn its id. */
static void fail_bundle(mp_update *u, const char *why)
{
    mp_update_ext *e = &u->ext;
    if (u->dl.tmp_path[0])
        (void)plat_fs_remove_tree(u->dl.tmp_path);
    u->dl.tmp_path[0] = 0;
    plat_fs_close(&e->fh);
    e->idcheck = 1;
    e->fail_why = why;
    e->idpos = 0;
    br_sha256_init(&e->idh);
    u->dl.awaiting = 0;
    u->dl.phase = MP_UPD_VERIFY;
}

/* The header of the part: signature, rules, and the offer's promises. 1 = fine, or not complete yet (when !complete);
 * 0 = the download was given up. Fills u->b, which the unpacking then goes on with. */
static int header_check(mp_update *u, int complete)
{
    mp_update_dl *d = &u->dl;
    uint64_t size;
    const char *why = "not an update bundle";
    if (plat_fs_size(&d->part, &size) != MP_OK) {
        dl_abort(u, "disk problem", COUNT_NONE);
        return 0;
    }
    size_t n = size < MP_BUNDLE_HEAD_MAX ? (size_t)size : MP_BUNDLE_HEAD_MAX;
    if (plat_fs_pread(&d->part, 0, u->head, n) != MP_OK) {
        dl_abort(u, "disk problem", COUNT_NONE);
        return 0;
    }
    int total = mp_bundle_head_length(u->head, n);
    if (total >= 0 && (size_t)total > n)
        total = MP_E_AGAIN;
    if (total == MP_E_AGAIN && !complete)
        return 1;   /* header not complete yet: look again after the next window */
    if (total >= 0) {
        int r = mp_bundle_open(&u->b, u->head, n, u->env.pub);
        if (r == MP_OK && (u->b.seq != d->seq || strcmp(u->b.version, d->version) != 0 || u->b.total_length != (uint64_t)d->size))
            why = "the bundle does not hold what the offer promised";
        else if (r == MP_OK) {
            d->header_checked = 1;
            return 1;
        } else if (r == MP_E_AGAIN && !complete)
            return 1;
        else if (r != MP_E_AGAIN && u->b.why)
            why = u->b.why;
    }
    dl_abort(u, why, COUNT_SESSION);   /* the header is the partner's word (seq, version, size): never tied to the id */
    return 0;
}

void mp_update_on_chunk(mp_update *u, const mp_packet *pkt)
{
    mp_upd_chunk c;
    mp_update_dl *d;
    uint8_t want[MP_UPDATE_ID_PREFIX_BYTES];
    if (!u || !pkt || mp_codec_update(pkt, &c) != MP_OK)
        return;
    d = &u->dl;
    for (unsigned i = 0; i < sizeof want; i++)
        want[i] = (uint8_t)(hexv(d->id[2 * i]) * 16 + hexv(d->id[2 * i + 1]));
    if (d->phase != MP_UPD_DOWNLOAD || !d->awaiting || memcmp(c.id_prefix, want, sizeof want) != 0) {
        if (mp_upd_once(u, SAY_STRAY))
            SAY(u, "a piece nobody asked for arrived; dropped");
        return;
    }
    int32_t last = d->chunks - 1;
    int64_t expected = c.index == last ? d->size - (int64_t)last * (int64_t)CHUNK : (int64_t)CHUNK;
    if (c.index != d->next || c.index >= d->win_from + d->win_count || (int64_t)c.len != expected) {
        if (mp_upd_once(u, SAY_BAD_PIECE))
            SAY(u, "piece %d is out of order or the wrong size; dropped", (int)c.index);
        return;
    }
    uint64_t now = mp_upd_now(u);
    if (plat_fs_pwrite(&d->part, (uint64_t)d->next * CHUNK, c.data, c.len) != MP_OK) {
        dl_abort(u, "disk problem", COUNT_NONE);   /* the session and the game's traffic on it go on */
        return;
    }
    d->next++;
    d->last_activity = now;
    progress(u, now);
    if (d->next == d->chunks) {
        begin_verify(u);
        return;
    }
    if (d->next < d->win_from + d->win_count)
        return;
    d->awaiting = 0;
    if (!d->header_checked && !header_check(u, 0))
        return;
    request(u, mp_upd_now(u));   /* refused until 100 ms have passed; the next tick asks then */
}

/* ---- checking and unpacking ---- */

static int ext_open(void *ctx, const mp_bundle_file *f)
{
    mp_update *u = ctx;
    char path[PLAT_PATH_MAX];
    size_t base = strlen(u->dl.tmp_path);
    int n = snprintf(path, sizeof path, "%s/%s", u->dl.tmp_path, f->path);
    if (n < 0 || (size_t)n >= sizeof path)
        return MP_E_LIMIT;
    for (char *p = path + base + 1; *p; p++)
        if (*p == '/') {
            int r;
            *p = 0;
            r = plat_fs_mkdir(path);
            *p = '/';
            if (r != MP_OK)
                return MP_E_IO;
        }
    if (plat_fs_open(&u->ext.fh, path, PLAT_FS_NEW) != MP_OK)
        return MP_E_IO;
    u->ext.off = 0;
    return MP_OK;
}

static int ext_write(void *ctx, const void *data, size_t len)
{
    mp_update *u = ctx;
    if (plat_fs_pwrite(&u->ext.fh, u->ext.off, data, len) != MP_OK)
        return MP_E_IO;
    u->ext.off += len;
    return MP_OK;
}

static int ext_close(void *ctx, int ok)
{
    (void)ok;   /* durability is one pass at the end (sync_pass); a failed file is thrown away with its folder */
    plat_fs_close(&((mp_update *)ctx)->ext.fh);
    return MP_OK;
}

static void begin_verify(mp_update *u)
{
    mp_update_dl *d = &u->dl;
    char head_path[PLAT_PATH_MAX];
    uint64_t size;
    if (plat_fs_size(&d->part, &size) != MP_OK) {
        dl_abort(u, "disk problem", COUNT_NONE);
        return;
    }
    if (size != (uint64_t)d->size) {
        dl_abort(u, "the file has the wrong length", COUNT_SESSION);   /* a file of another length cannot be what the id names */
        return;
    }
    if (!header_check(u, 1))
        return;
    if (staged_path(d->tmp_path, u, u->b.seq, ".tmp") != MP_OK || plat_fs_remove_tree(d->tmp_path) != MP_OK || plat_fs_mkdir(d->tmp_path) != MP_OK) {
        dl_abort(u, "cannot create the staging folder", COUNT_NONE);
        return;
    }
    /* the signed head stays with the files, so the install step can check them against the manifest again (the id alone cannot) */
    if (snprintf(head_path, sizeof head_path, "%s/%s", d->tmp_path, MP_UPDATE_HEAD_FILE) >= (int)sizeof head_path ||
        plat_file_write_atomic(head_path, u->head, u->b.data_offset, 1) != MP_OK) {
        dl_abort(u, "cannot write the bundle head", COUNT_NONE);
        return;
    }
    d->awaiting = 0;
    d->phase = MP_UPD_VERIFY;
}

/* makes one unpacked file and the folders above it durable */
static int sync_file(mp_update *u, const mp_bundle_file *f)
{
    char path[PLAT_PATH_MAX];
    plat_fh fh;
    int n = snprintf(path, sizeof path, "%s/%s", u->dl.tmp_path, f->path);
    const char *slash = strrchr(f->path, '/');
    size_t len = slash ? (size_t)(slash - f->path) : 0;
    if (n < 0 || (size_t)n >= sizeof path || plat_fs_open(&fh, path, PLAT_FS_RW) != MP_OK)
        return MP_E_IO;
    n = plat_fs_sync(&fh);
    plat_fs_close(&fh);
    if (n != MP_OK)
        return MP_E_IO;
    if (len == 0 || (strlen(u->ext.dir_synced) == len && strncmp(u->ext.dir_synced, f->path, len) == 0))
        return MP_OK;
    while (len > 0) {   /* the folder and every folder above it below the staging root */
        if (snprintf(path, sizeof path, "%s/%.*s", u->dl.tmp_path, (int)len, f->path) >= (int)sizeof path || plat_fs_sync_dir(path) != MP_OK)
            return MP_E_IO;
        while (len > 0 && f->path[len - 1] != '/')
            len--;
        if (len > 0)
            len--;
    }
    n = snprintf(u->ext.dir_synced, sizeof u->ext.dir_synced, "%.*s", (int)(slash - f->path), f->path);
    return n < 0 ? MP_E_IO : MP_OK;
}

static void finish(mp_update *u)
{
    char tmp[PLAT_PATH_MAX], fin[PLAT_PATH_MAX], old[PLAT_PATH_MAX], sj[PLAT_PATH_MAX], part[PLAT_PATH_MAX], text[512], version[65], ver[140];
    const int64_t seq = u->b.seq, older = u->staged_seq;
    if (seq <= mp_upd_floor_seq(u)) {
        dl_abort(u, "the bundle is not newer than what is installed", COUNT_BOUND);   /* it hashed to its id: tied */
        return;
    }
    memcpy(tmp, u->dl.tmp_path, sizeof tmp);
    memcpy(version, u->b.version, sizeof version);
    if (staged_path(fin, u, seq, "") != MP_OK || mp_upd_path_of(sj, u, "staged.json") != MP_OK) {
        dl_abort(u, "path too long", COUNT_NONE);
        return;
    }
    (void)plat_fs_remove_tree(fin);   /* a folder of this seq that staged.json does not know is not trusted */
    if (plat_fs_rename(tmp, fin, 1) != MP_OK) {
        dl_abort(u, "cannot move the staging folder into place", COUNT_NONE);
        return;
    }
    mp_upd_json_escape(ver, sizeof ver, version);   /* a version may hold a quote or a backslash */
    int n = snprintf(text, sizeof text, "{\"id\":\"%s\",\"seq\":%lld,\"version\":\"%s\",\"format\":%d,\"abi\":%u,\"dry_run\":%s,\"net\":%s,\"loader\":%s,\"files\":%u}",
                     u->dl.id, (long long)seq, ver, u->b.format, (unsigned)u->b.abi, u->b.dry_run ? "true" : "false", u->b.has_net ? "true" : "false",
                     u->b.has_loader ? "true" : "false", (unsigned)u->b.file_count);
    if (n < 0 || (size_t)n >= sizeof text || plat_file_write_atomic(sj, text, (size_t)n, 1) != MP_OK) {
        (void)plat_fs_remove_tree(fin);
        dl_abort(u, "cannot write staged.json", COUNT_NONE);
        return;
    }
    memcpy(u->staged_id, u->dl.id, sizeof u->staged_id);
    u->staged_seq = seq;
    if (older != 0 && older != seq && staged_path(old, u, older, "") == MP_OK)
        (void)plat_fs_remove_tree(old);
    close_work(u);
    if (part_path(part, u, u->dl.id) == MP_OK)
        (void)plat_file_remove(part);
    mp_upd_status_write(u, "staged", seq, version, 0, 0);
    SAY(u, "staged seq %lld (%s)", (long long)seq, version);
    dl_clear(u);
    u->have_offer = 0;
}

/* After a failure: hashes the whole part file, a slice per tick. The failure is held against the id (attempts.txt) only when
 * the file is what the id names; otherwise it is the partner's wrong word and counts for this session only. */
static void idcheck_step(mp_update *u)
{
    mp_update_ext *e = &u->ext;
    uint8_t buf[4096];
    uint64_t budget = MP_UPDATE_SCAN_BUDGET, size = (uint64_t)u->dl.size;
    while (e->idpos < size && budget > 0) {
        size_t want = size - e->idpos < sizeof buf ? (size_t)(size - e->idpos) : sizeof buf;
        if (plat_fs_pread(&u->dl.part, e->idpos, buf, want) != MP_OK) {
            dl_abort(u, "disk problem", COUNT_NONE);
            return;
        }
        br_sha256_update(&e->idh, buf, want);
        e->idpos += want;
        budget -= want;
    }
    if (e->idpos < size)
        return;
    uint8_t h[MP_SHA256_BYTES];
    char hex[MP_UPD_ID_HEX + 1];
    br_sha256_out(&e->idh, h);
    for (unsigned i = 0; i < sizeof h; i++) {
        hex[2 * i] = "0123456789abcdef"[h[i] >> 4];
        hex[2 * i + 1] = "0123456789abcdef"[h[i] & 15];
    }
    hex[MP_UPD_ID_HEX] = 0;
    dl_abort(u, e->fail_why, strcmp(hex, u->dl.id) == 0 ? COUNT_BOUND : COUNT_SESSION);
}

/* the durability pass: one file at least per tick, then as long as SYNC_TICK_MS has not passed (a fsync takes milliseconds
 * and the net thread has state packets to send). */
static void sync_step(mp_update *u)
{
    mp_update_ext *e = &u->ext;
    uint64_t t0 = mp_upd_now(u);
    do {
        if (sync_file(u, &u->b.files[e->sync_idx]) != MP_OK) {
            dl_abort(u, "disk problem", COUNT_NONE);
            return;
        }
        e->sync_idx++;
    } while (e->sync_idx < u->b.file_count && mp_upd_now(u) - t0 < SYNC_TICK_MS);
}

static void verify_step(mp_update *u)
{
    mp_update_ext *e = &u->ext;
    if (e->idcheck) {
        idcheck_step(u);
        return;
    }
    if (!e->scanned) {
        mp_bundle_sink sink = { ext_open, ext_write, ext_close, u };
        char hex[MP_UPD_ID_HEX + 1];
        int r = mp_bundle_scan(&u->b, mp_upd_rd_fh, &u->dl.part, &sink, MP_UPDATE_SCAN_BUDGET);
        if (r == MP_E_AGAIN)
            return;
        if (r == MP_E_IO)   /* the disk or the part file: nothing to hold against the bundle */
            dl_abort(u, u->b.why ? u->b.why : "disk problem", COUNT_NONE);
        else if (r != MP_OK)
            fail_bundle(u, u->b.why ? u->b.why : "the bundle is not valid");
        else if (mp_bundle_id_hex(&u->b, hex), strcmp(hex, u->dl.id) != 0)
            dl_abort(u, "the bundle does not match its id", COUNT_SESSION);   /* it is a bundle, but not the one that was offered */
        else
            e->scanned = 1;
        return;
    }
    if (e->sync_idx < u->b.file_count) {
        sync_step(u);   /* the folder sync and the commit are the next tick's work */
        return;
    }
    if (plat_fs_sync_dir(u->dl.tmp_path) != MP_OK) {
        dl_abort(u, "disk problem", COUNT_NONE);
        return;
    }
    finish(u);
}

void mp_update_on_control(mp_update *u, const mp_msg *m)
{
    if (!u || !m)
        return;
    switch (m->kind) {
    case MP_MSG_UPD_OFFER: on_offer(u, m); break;
    case MP_MSG_UPD_GONE: on_gone(u, m); break;
    case MP_MSG_UPD_GET: mp_upd_serve(u, m); break;
    default: break;
    }
}

void mp_update_tick(mp_update *u)
{
    uint64_t now;
    if (!u)
        return;
    now = mp_upd_now(u);
    if (mp_upd_bound(u))
        mp_upd_offer_tick(u, now);
    switch (u->dl.phase) {
    case MP_UPD_DOWNLOAD:
        if (u->dl.awaiting && now - u->dl.last_activity >= MP_UPDATE_RETRY_MS) {
            SAY(u, "no answer for %u s, asking again for piece %d", MP_UPDATE_RETRY_MS / 1000, (int)u->dl.next);
            u->dl.awaiting = 0;
        }
        if (!u->dl.awaiting)
            request(u, now);
        break;
    case MP_UPD_VERIFY:
        verify_step(u);
        break;
    default:
        if (u->have_offer && now - u->connected_at >= MP_UPDATE_START_DELAY_MS && mp_upd_bound(u) && !(u->env.busy && u->env.busy(u->env.ctx)))
            start(u, now);
        break;
    }
}
