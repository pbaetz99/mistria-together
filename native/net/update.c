/* Update from GitHub: see update.h. Port of GitHubUpdates.cs and UpdateStore.cs; the bundle is checked and unpacked in one pass
 * (bundle.h), so a staged update is a folder, not a file. */
#include "update_int.h"
#include "json.h"
#include "mp_err.h"
#include "plat.h"
#include <string.h>

#ifndef MP_LAB_UPDATE
const uint8_t mp_update_key[32] = {
    0x22,0xc0,0xe2,0x21,0x98,0xaa,0x5c,0xb3,0x96,0x97,0x2d,0xb1,0xa1,0xa2,0x02,0x50,
    0x78,0x33,0xb7,0x69,0x16,0x64,0x0f,0x2c,0x17,0x9e,0x13,0xb9,0x39,0x71,0x7b,0x25,
};
#else   /* LAB ONLY (libmpnet_labupd.so, never shipped): the test key of tests/bundle_fixture.h (seed 0x42 x 32) */
const uint8_t mp_update_key[32] = {
    0x21,0x52,0xf8,0xd1,0x9b,0x79,0x1d,0x24,0x45,0x32,0x42,0xe1,0x5f,0x2e,0xab,0x6c,
    0xb7,0xcf,0xfa,0x7b,0x6a,0x5e,0xd3,0x00,0x97,0x96,0x0e,0x06,0x98,0x81,0xdb,0x12,
};
#endif

#define SYNC_TICK_MS 4u   /* durability work per tick: at least one file, then until this much time has passed */

static size_t bounded_len(const char *s, size_t max)
{
    size_t n = 0;
    while (n < max && s[n])
        n++;
    return n;
}

/* ---- versions: the rule of the mod's mt_ver_newer (MpTitle.gml) and the kit's version_tuple, so all agree on what is newer:
 * the dot parts before the first "-", then a version without "-" above its pre-releases, then the pre-release's dot parts ---- */

/* the number formed by the digits of one dot part, at most 18 of them */
static int64_t part_value(const char *s, size_t n)
{
    int64_t v = 0;
    unsigned digits = 0;
    for (size_t i = 0; i < n; i++)
        if (s[i] >= '0' && s[i] <= '9' && digits++ < 18)
            v = v * 10 + (s[i] - '0');
    return v;
}

/* -1, 0 or 1 over the dot parts of a[0..la) and b[0..lb); core: a first part 1 counts as 1000 */
static int ver_cmp(const char *a, size_t la, const char *b, size_t lb, int core)
{
    size_t i = 0, j = 0;
    for (int k = 0; i < la || j < lb; k++) {
        size_t ei = i, ej = j;
        while (ei < la && a[ei] != '.')
            ei++;
        while (ej < lb && b[ej] != '.')
            ej++;
        int64_t p = i < la ? part_value(a + i, ei - i) : 0, q = j < lb ? part_value(b + j, ej - j) : 0;
        /* shortcut: the 1.0 line follows the 5.5 line, so a leading 1 counts as 1000 (as in the mod); revisit at 2.0 */
        if (core && k == 0) {
            p = p == 1 ? 1000 : p;
            q = q == 1 ? 1000 : q;
        }
        if (p != q)
            return p > q ? 1 : -1;
        i = ei < la ? ei + 1 : la;
        j = ej < lb ? ej + 1 : lb;
    }
    return 0;
}

int mp_update_ver_newer(const char *a, const char *b)
{
    size_t la = bounded_len(a, 64), lb = bounded_len(b, 64), da = 0, db = 0;
    while (da < la && a[da] != '-')
        da++;
    while (db < lb && b[db] != '-')
        db++;
    int c = ver_cmp(a, da, b, db, 1);
    if (c != 0)
        return c > 0;
    if (da == la || db == lb)   /* a release is above its pre-releases */
        return da == la && db < lb;
    return ver_cmp(a + da + 1, la - da - 1, b + db + 1, lb - db - 1, 0) > 0;
}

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
static int part_path(char *out, const mp_update *u, const char *name)
{
    int n = snprintf(out, PLAT_PATH_MAX, "%s/incoming/%s.part", u->dir, name);
    return n < 0 || (size_t)n >= PLAT_PATH_MAX ? MP_E_LIMIT : MP_OK;
}

/* ---- the JSON files of the store ---- */

/* the channel field of a store file: absent is "stable" (files of the time before channels); 1 when it is u's channel */
static int same_channel(const mp_update *u, const uint8_t *buf, const mp_json_val *v)
{
    return v->type == MP_JSON_NONE ? strcmp(u->channel, "stable") == 0 : mp_json_str_eq(buf, v, u->channel);
}

/* seq of installed.json when it is of this channel: the other channel counts its own (U-1) */
static int64_t installed_seq(const mp_update *u)
{
    char p[PLAT_PATH_MAX];
    uint8_t buf[512];
    static const char *const names[] = { "seq", "channel" };
    mp_json_val v[2];
    int64_t seq = 0;
    long n;
    if (mp_upd_path_of(p, u, "installed.json") != MP_OK || (n = plat_file_read(p, buf, sizeof buf)) <= 0)
        return 0;
    if (mp_json_check(buf, (size_t)n, 0, names, 2, v) != MP_OK || mp_json_int(buf, &v[0], 0, INT64_MAX, &seq) != MP_OK || !same_channel(u, buf, &v[1]))
        return 0;
    return seq;
}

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

static int install_cut(const mp_update *u);

static void staged_load(mp_update *u)
{
    char p[PLAT_PATH_MAX], id[MP_UPD_ID_HEX + 2], folder[PLAT_PATH_MAX], version[66];
    uint8_t buf[1024];
    static const char *const names[] = { "id", "seq", "channel", "version" };
    mp_json_val v[4];
    int64_t seq;
    long n;
    if (mp_upd_path_of(p, u, "staged.json") != MP_OK || (n = plat_file_read(p, buf, sizeof buf)) <= 0)
        return;
    if (mp_json_check(buf, (size_t)n, MP_JSON_UNIQUE_KEYS, names, 4, v) != MP_OK || mp_json_str(buf, &v[0], id, sizeof id) != (int)MP_UPD_ID_HEX ||
        !mp_upd_is_id(id) || mp_json_int(buf, &v[1], 1, MP_BUNDLE_MAX_SEQ, &seq) != MP_OK)
        return;
    /* another channel's bundle (the switch in the menu) is not staged for this one; one this version already runs was installed
     * by the beta package: either way staged.json goes (its folder goes in the sweep) and so does the "staged" the mod shows.
     * Windows: not when the helper died before the end of its install. This version then runs from net\current already, and
     * without staged.json the helper never came back to write installed.json and installed.pending (or to roll back). */
    int other = !same_channel(u, buf, &v[2]);
    int has_ver = mp_json_str(buf, &v[3], version, sizeof version) > 0 && strlen(version) < sizeof u->staged_version;
    int done = !other && u->env.running_version && has_ver && !mp_update_ver_newer(version, u->env.running_version);
    u->staged_seq = seq;   /* install_cut compares it */
    u->staged_rest = done && install_cut(u);
    if (done)
        mp_upd_status_write(u, "idle", 0, "", 0, 0);
    if (other || (done && !u->staged_rest)) {
        u->staged_seq = 0;
        (void)plat_file_remove(p);
        return;
    }
    if (staged_path(folder, u, seq, "") != MP_OK || !plat_fs_is_dir(folder)) {
        if (!u->staged_rest)
            u->staged_seq = 0;
        return;
    }
    memcpy(u->staged_id, id, sizeof u->staged_id);
    if (has_ver)
        memcpy(u->staged_version, version, strlen(version) + 1);
}

/* mp_update.json after a check that staged nothing new: what is staged stays said (AP-53: the popup reads it), else idle */
static void status_rest(mp_update *u)
{
    if (u->staged_seq != 0 && !u->staged_rest)
        mp_upd_status_write(u, "staged", u->staged_seq, u->staged_version, 0, 0);
    else
        mp_upd_status_write(u, "idle", 0, "", 0, 0);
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

/* ---- init ---- */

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

/* unfinished unpacking, and folders no staged.json of this channel points at */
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

/* the parts of an earlier start: a bundle is fetched whole again (no resume: GitHub sends it in seconds) */
static void incoming_cb(void *ctx, const char *name)
{
    char p[PLAT_PATH_MAX];
    if (snprintf(p, sizeof p, "%s/incoming/%s", ((mp_update *)ctx)->dir, name) < (int)sizeof p)
        (void)plat_fs_remove_tree(p);
}

int mp_update_init(mp_update *u, const mp_update_env *env)
{
    char inc[PLAT_PATH_MAX];
    if (!u || !env || !env->dir || !env->status_path || !env->mono_ms || !env->channel)
        return MP_E_ARG;
    if (strcmp(env->channel, "stable") != 0 && strcmp(env->channel, "beta") != 0)
        return MP_E_ARG;
    const char *base = env->base_url ? env->base_url : strcmp(env->channel, "beta") == 0 ? MP_UPDATE_BASE_BETA : MP_UPDATE_BASE_STABLE;
    size_t dl = bounded_len(env->dir, MP_UPDATE_DIR_MAX + 1), bl = bounded_len(base, MP_UPDATE_URL_MAX + 1);
    if (dl == 0 || bl == 0 || base[bl - 1] != '/')
        return MP_E_ARG;
    if (dl > MP_UPDATE_DIR_MAX || bl > MP_UPDATE_URL_MAX)
        return MP_E_LIMIT;
#ifdef _WIN32
    if (dl > MP_UPDATE_DIR_WIN_MAX)   /* plat_win.c reaches no path over 259 units; the longest below dir is incoming/<64 hex>.part */
        return MP_E_LIMIT;
#endif
    memset(u, 0, sizeof *u);
    u->env = *env;
    memcpy(u->dir, env->dir, dl);
    memcpy(u->base, base, bl);
    memcpy(u->channel, env->channel, strlen(env->channel) + 1);
    u->dl.part.h = -1;
    u->ext.fh.h = -1;
    if (plat_fs_mkdir(u->dir) != MP_OK)
        return MP_E_IO;
    staged_load(u);
    (void)plat_fs_list(u->dir, sweep_cb, u);
    (void)plat_dir_remove_tmp(u->dir);
    if (mp_upd_path_of(inc, u, "incoming") == MP_OK)
        (void)plat_fs_list(inc, incoming_cb, u);
    u->started_at = mp_upd_now(u);
    u->next_at = u->started_at + MP_UPDATE_START_DELAY_MS;
    return MP_OK;
}

void mp_update_cancel(mp_update *u)
{
    if (u) {
        __atomic_store_n(&u->cancel, 1, __ATOMIC_RELEASE);
        __atomic_fetch_or(&u->stop, 2, __ATOMIC_ACQ_REL);   /* bit 2: never undone by mp_update_hold */
    }
}
int mp_update_fetching(const mp_update *u)
{
    return u && __atomic_load_n(&u->phase, __ATOMIC_ACQUIRE) == MP_UPD_FETCH && !__atomic_load_n(&u->fx_done, __ATOMIC_ACQUIRE);
}

int mp_update_downloading(const mp_update *u) { return u && (u->phase == MP_UPD_FETCH || u->phase == MP_UPD_VERIFY); }

/* ---- the update thread: port of GitHubUpdates.CheckAsync ---- */

static void fetch_progress(void *ctx, uint64_t done)
{
    mp_update *u = ctx;
    int percent = (int)(done * 100 / (uint64_t)u->dl.size);
    if (progress_due(u, percent, mp_upd_now(u)))
        mp_upd_status_write(u, "downloading", u->dl.seq, u->dl.version, 0, percent);
}

static void hex_of(char out[MP_UPD_ID_HEX + 1], const uint8_t h[MP_SHA256_BYTES])
{
    for (unsigned i = 0; i < MP_SHA256_BYTES; i++) {
        out[2 * i] = "0123456789abcdef"[h[i] >> 4];
        out[2 * i + 1] = "0123456789abcdef"[h[i] & 15];
    }
    out[MP_UPD_ID_HEX] = 0;
}

/* the offer: the signed head of the channel's bundle. MP_OK and u->b, u->head, u->dl filled when it is a bundle to fetch */
static int look_at_offer(mp_update *u, const char *inc)
{
    char url[MP_UPDATE_URL_MAX + 32], path[PLAT_PATH_MAX];
    uint64_t free_b, need;
    long n;
    snprintf(url, sizeof url, "%s%s", u->base, MP_UPDATE_OFFER_ASSET);
    if (snprintf(path, sizeof path, "%s/offer.part", inc) >= (int)sizeof path)
        return MP_E_LIMIT;
    int r = u->env.fetch(u->env.ctx, url, path, MP_BUNDLE_HEAD_MAX, 0, NULL, NULL, &u->stop);
    if (r != MP_OK) {
        if (r == MP_E_AGAIN)
            SAY(u, "nothing published in the %s channel", u->channel);
        else if (r == MP_E_STATE)
            SAY(u, "no HTTPS library on this system; updates are not fetched");
        else   /* offline, proxy, timeout: no error, the next start looks again */
            SAY(u, "GitHub not reached; the next start looks again");
        return r;
    }
    n = plat_file_read(path, u->head, sizeof u->head);
    (void)plat_file_remove(path);
    if (n <= 0)
        return MP_E_IO;
    if (mp_bundle_open(&u->b, u->head, (size_t)n, u->env.pub) != MP_OK) {
        SAY(u, "GitHub offer refused: %s", u->b.why ? u->b.why : "not a bundle head");
        return MP_E_FORMAT;
    }
    if ((uint64_t)n != u->b.data_offset) {
        SAY(u, "GitHub offer refused: not exactly a bundle header");
        return MP_E_FORMAT;
    }
    if (strcmp(u->b.channel, u->channel) != 0) {   /* U-1: never a bundle of the other channel */
        SAY(u, "GitHub offer refused: it is for the %s channel, this is %s", u->b.channel, u->channel);
        return MP_E_FORMAT;
    }
    int64_t have = mp_update_have_seq(u);
    if (u->b.seq <= have || (u->env.running_version && !mp_update_ver_newer(u->b.version, u->env.running_version))) {
        SAY(u, "up to date (%s seq %lld)", u->channel, (long long)have);
        return MP_E_AGAIN;
    }
    uint8_t h[MP_SHA256_BYTES];
    mp_sha256(h, u->head, (size_t)n);
    hex_of(u->dl.id, h);
    if (strcmp(u->dl.id, u->fail_id) == 0) {
        SAY(u, "%s seq %lld failed in this run; the next start tries again", u->channel, (long long)u->b.seq);
        return MP_E_AGAIN;
    }
    if (mp_upd_attempts_get(u, u->dl.id) >= (int)MP_MAX_UPDATE_ATTEMPTS) {
        SAY(u, "%s seq %lld failed %u times before; ignored", u->channel, (long long)u->b.seq, MP_MAX_UPDATE_ATTEMPTS);
        return MP_E_AGAIN;
    }
    need = u->b.total_length * 2 + MP_UPDATE_DISK_MARGIN;   /* the download, then its unpacked copy, and what the disk must keep free */
    if ((u->env.free_bytes ? u->env.free_bytes(u->env.ctx, inc, &free_b) : plat_fs_free(inc, &free_b)) != MP_OK || free_b < need) {
        SAY(u, "not enough free disk space for %s seq %lld", u->channel, (long long)u->b.seq);
        return MP_E_AGAIN;
    }
    u->dl.seq = u->b.seq;
    u->dl.size = (int64_t)u->b.total_length;
    memcpy(u->dl.version, u->b.version, sizeof u->dl.version);
    return MP_OK;
}

/* the whole job of the update thread; MP_OK when dl.part holds a bundle whose first bytes are the offered head */
static int fetch_job(mp_update *u)
{
    char inc[PLAT_PATH_MAX], url[MP_UPDATE_URL_MAX + 32], part[PLAT_PATH_MAX];
    uint8_t first[512];
    if (mp_upd_path_of(inc, u, "incoming") != MP_OK || plat_fs_mkdir(inc) != MP_OK)
        return MP_E_IO;
    int r = look_at_offer(u, inc);
    if (r != MP_OK)
        return r;
    SAY(u, "GitHub offers %s seq %lld (%s), %lld bytes: downloading", u->channel, (long long)u->dl.seq, u->dl.version, (long long)u->dl.size);
    snprintf(url, sizeof url, "%s%s", u->base, MP_UPDATE_BUNDLE_ASSET);
    if (part_path(part, u, u->dl.id) != MP_OK)
        return MP_E_LIMIT;
    r = u->env.fetch(u->env.ctx, url, part, (uint64_t)u->dl.size, 1, fetch_progress, u, &u->stop);
    if (r != MP_OK) {
        if (u->has_progress)   /* the mod shows "downloading" until told otherwise */
            status_rest(u);
        if (r == MP_E_LIMIT)   /* longer than its signed head says: not again in this run */
            memcpy(u->fail_id, u->dl.id, sizeof u->fail_id);
        if (r == MP_E_AGAIN)
            SAY(u, "GitHub has the offer for seq %lld but no bundle", (long long)u->dl.seq);
        else
            SAY(u, "download of seq %lld did not finish; the next start tries again", (long long)u->dl.seq);
        return r;   /* a cut connection is not a bad bundle: not counted */
    }
    if (plat_fs_open(&u->dl.part, part, PLAT_FS_READ) != MP_OK)
        return MP_E_IO;
    /* the bundle the offer named: the same signed head (the unpacking checks the rest against it) */
    for (uint64_t off = 0; off < u->b.data_offset; off += sizeof first) {
        size_t want = u->b.data_offset - off < sizeof first ? (size_t)(u->b.data_offset - off) : sizeof first;
        if (plat_fs_pread(&u->dl.part, off, first, want) != MP_OK || memcmp(first, u->head + off, want) != 0) {
            SAY(u, "the bundle of seq %lld is not the one the offer named", (long long)u->dl.seq);
            plat_fs_close(&u->dl.part);
            (void)plat_file_remove(part);
            memcpy(u->fail_id, u->dl.id, sizeof u->fail_id);   /* AP-53: not every 15 minutes, the next start looks again */
            return MP_E_FORMAT;   /* not counted: a half-done upload or a stale copy on GitHub's side, the next start looks again */
        }
    }
    return MP_OK;
}

static void fetch_main(void *arg)
{
    mp_update *u = arg;
    u->fx_result = fetch_job(u);
    __atomic_store_n(&u->fx_done, 1, __ATOMIC_RELEASE);
}

/* ---- unpacking (net thread) ---- */

static void close_work(mp_update *u)
{
    plat_fs_close(&u->ext.fh);
    plat_fs_close(&u->dl.part);
}

/* Ends the unpacking: the part and the unfinished folder go. count: the bundle failed its checks (attempts.txt, by its head). */
static void dl_abort(mp_update *u, const char *why, int count)
{
    char path[PLAT_PATH_MAX];
    close_work(u);
    if (u->dl.tmp_path[0])
        (void)plat_fs_remove_tree(u->dl.tmp_path);
    if (part_path(path, u, u->dl.id) == MP_OK)
        (void)plat_file_remove(path);
    if (count)
        mp_upd_attempts_bump(u, u->dl.id);
    memcpy(u->fail_id, u->dl.id, sizeof u->fail_id);   /* AP-53: a full download each 15 minutes would follow */
    if (u->has_progress)
        status_rest(u);
    SAY(u, "seq %lld not staged: %s", (long long)u->dl.seq, why);
    u->phase = MP_UPD_DONE;
}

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

/* The downloaded file: the head again (it is the offer's, byte for byte, so this cannot fail unless the disk lies), then the
 * staging folder with the signed head in it, for the install step. */
static void begin_verify(mp_update *u)
{
    mp_update_dl *d = &u->dl;
    char head_path[PLAT_PATH_MAX];
    uint64_t size;
    if (plat_fs_size(&d->part, &size) != MP_OK || size != (uint64_t)d->size) {
        dl_abort(u, "the file has the wrong length", 0);
        return;
    }
    if (mp_bundle_open(&u->b, u->head, (size_t)u->b.data_offset, u->env.pub) != MP_OK || u->b.seq != d->seq || strcmp(u->b.channel, u->channel) != 0) {
        dl_abort(u, "the bundle head does not verify", 1);
        return;
    }
    if (staged_path(d->tmp_path, u, u->b.seq, ".tmp") != MP_OK || plat_fs_remove_tree(d->tmp_path) != MP_OK || plat_fs_mkdir(d->tmp_path) != MP_OK) {
        dl_abort(u, "cannot create the staging folder", 0);
        return;
    }
    if (snprintf(head_path, sizeof head_path, "%s/%s", d->tmp_path, MP_UPDATE_HEAD_FILE) >= (int)sizeof head_path ||
        plat_file_write_atomic(head_path, u->head, u->b.data_offset, 1) != MP_OK) {
        dl_abort(u, "cannot write the bundle head", 0);
        return;
    }
    u->phase = MP_UPD_VERIFY;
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
        dl_abort(u, "the bundle is not newer than what is installed", 1);
        return;
    }
    memcpy(tmp, u->dl.tmp_path, sizeof tmp);
    memcpy(version, u->b.version, sizeof version);
    if (staged_path(fin, u, seq, "") != MP_OK || mp_upd_path_of(sj, u, "staged.json") != MP_OK) {
        dl_abort(u, "path too long", 0);
        return;
    }
    (void)plat_fs_remove_tree(fin);   /* a folder of this seq that staged.json does not know is not trusted */
    if (plat_fs_rename(tmp, fin, 1) != MP_OK) {
        dl_abort(u, "cannot move the staging folder into place", 0);
        return;
    }
    mp_upd_json_escape(ver, sizeof ver, version);   /* a version may hold a quote or a backslash */
    int n = snprintf(text, sizeof text, "{\"id\":\"%s\",\"seq\":%lld,\"version\":\"%s\",\"channel\":\"%s\",\"format\":%d,\"abi\":%u,\"dry_run\":%s,\"net\":%s,"
                     "\"loader\":%s,\"files\":%u}", u->dl.id, (long long)seq, ver, u->channel, u->b.format, (unsigned)u->b.abi,
                     u->b.dry_run ? "true" : "false", u->b.has_net ? "true" : "false", u->b.has_loader ? "true" : "false", (unsigned)u->b.file_count);
    if (n < 0 || (size_t)n >= sizeof text || plat_file_write_atomic(sj, text, (size_t)n, 1) != MP_OK) {
        (void)plat_fs_remove_tree(fin);
        dl_abort(u, "cannot write staged.json", 0);
        return;
    }
    memcpy(u->staged_id, u->dl.id, sizeof u->staged_id);
    u->staged_seq = seq;
    u->staged_rest = 0;
    memcpy(u->staged_version, version, sizeof u->staged_version);
    if (older != 0 && older != seq && staged_path(old, u, older, "") == MP_OK)
        (void)plat_fs_remove_tree(old);
    close_work(u);
    if (part_path(part, u, u->dl.id) == MP_OK)
        (void)plat_file_remove(part);
    mp_upd_status_write(u, "staged", seq, version, 0, 0);
    SAY(u, "staged %s seq %lld (%s)", u->channel, (long long)seq, version);
    u->phase = MP_UPD_DONE;
}

/* the durability pass: one file at least per tick, then as long as SYNC_TICK_MS has not passed (a fsync takes milliseconds
 * and the net thread has state packets to send). */
static void sync_step(mp_update *u)
{
    mp_update_ext *e = &u->ext;
    uint64_t t0 = mp_upd_now(u);
    do {
        if (sync_file(u, &u->b.files[e->sync_idx]) != MP_OK) {
            dl_abort(u, "disk problem", 0);
            return;
        }
        e->sync_idx++;
    } while (e->sync_idx < u->b.file_count && mp_upd_now(u) - t0 < SYNC_TICK_MS);
}

static void verify_step(mp_update *u)
{
    mp_update_ext *e = &u->ext;
    if (!e->scanned) {
        mp_bundle_sink sink = { ext_open, ext_write, ext_close, u };
        int r = mp_bundle_scan(&u->b, mp_upd_rd_fh, &u->dl.part, &sink, MP_UPDATE_SCAN_BUDGET);
        if (r == MP_E_AGAIN)
            return;
        if (r == MP_E_IO)   /* the disk or the part file: nothing to hold against the bundle */
            dl_abort(u, u->b.why ? u->b.why : "disk problem", 0);
        else if (r != MP_OK)   /* the file came whole over TLS under a signed head: a bad bundle, counted by its head */
            dl_abort(u, u->b.why ? u->b.why : "the bundle is not valid", 1);
        else
            e->scanned = 1;
        return;
    }
    if (e->sync_idx < u->b.file_count) {
        sync_step(u);   /* the folder sync and the commit are the next tick's work */
        return;
    }
    if (plat_fs_sync_dir(u->dl.tmp_path) != MP_OK) {
        dl_abort(u, "disk problem", 0);
        return;
    }
    finish(u);
}

void mp_update_hold(mp_update *u, int hold)
{
    if (!u)
        return;
    u->hold = hold != 0;
    if (u->hold && mp_update_fetching(u))
        u->held = 1;
    if (u->hold)   /* bit 1: a world copy; bit 2 belongs to mp_update_cancel */
        __atomic_fetch_or(&u->stop, 1, __ATOMIC_ACQ_REL);
    else
        __atomic_fetch_and(&u->stop, ~1, __ATOMIC_ACQ_REL);
}

static int is_blank(char c) { return c == ' ' || (c >= '\t' && c <= '\r'); }

/* the same rule as mt_updates_enabled in MpMenu.gml: "off", blanks around it, 256 bytes at most */
int mp_update_off_wanted(const char *mp_dir)
{
    char p[PLAT_PATH_MAX], t[256];
    long i = 0, n = snprintf(p, sizeof p, "%s/updates_want", mp_dir) < (int)sizeof p ? plat_file_read(p, t, sizeof t) : -1;
    while (i < n && is_blank(t[i]))
        i++;
    while (n > i && is_blank(t[n - 1]))
        n--;
    return n - i == 3 && (t[i] | 32) == 'o' && (t[i + 1] | 32) == 'f' && (t[i + 2] | 32) == 'f';
}

/* Windows: an install that ended between its backup and its end (journal of install_win.c), or was done but for its last steps
 * (staged.json still names it). Only the helper puts the backup back or finishes, and the loader starts it only for staged.json. */
static int install_cut(const mp_update *u)
{
    char p[PLAT_PATH_MAX];
    uint8_t buf[1024];
    static const char *const names[] = { "step", "seq" };
    mp_json_val v[2];
    int64_t seq;
    long n;
    if (mp_upd_path_of(p, u, "install.json") != MP_OK || (n = plat_file_read(p, buf, sizeof buf)) <= 0 || mp_json_check(buf, (size_t)n, 0, names, 2, v) != MP_OK)
        return 0;
    if (mp_json_str_eq(buf, &v[0], "done"))
        return mp_json_int(buf, &v[1], 1, MP_BUNDLE_MAX_SEQ, &seq) == MP_OK && seq == u->staged_seq;
    return !mp_json_str_eq(buf, &v[0], "rolled_back");
}

/* 1 when nothing of an update is left; 0: again at the next look (the update thread still ends, or a file is held) */
static int withdraw(mp_update *u)
{
    char p[PLAT_PATH_MAX];
    const int cut = install_cut(u);
    if (!cut && (mp_upd_path_of(p, u, "staged.json") != MP_OK || plat_file_remove(p) != MP_OK))
        return 0;
    if (u->phase == MP_UPD_FETCH && !__atomic_load_n(&u->fx_done, __ATOMIC_ACQUIRE))
        return 0;
    const int said = u->staged_seq != 0 || u->has_progress;   /* here: until fx_done has_progress is the update thread's */
    if (!cut) {   /* else it stays staged, and off once more has to see that again */
        u->staged_seq = 0;
        u->staged_id[0] = 0;
    }
    if (u->phase == MP_UPD_VERIFY || (u->phase == MP_UPD_FETCH && u->fx_result == MP_OK)) {
        dl_abort(u, "updates are switched off", 0);
        u->fail_id[0] = 0;   /* nothing wrong with it: on again fetches it again */
    }
    if (u->phase == MP_UPD_FETCH)
        u->phase = MP_UPD_DONE;
    if (!cut)
        (void)plat_fs_list(u->dir, sweep_cb, u);
    if (said)
        mp_upd_status_write(u, "idle", 0, "", 0, 0);
    return 1;
}

void mp_update_off(mp_update *u, int off)
{
    if (!u || (!off && !u->off))
        return;
    if (!u->off) {
        SAY(u, "switched off: no checks, nothing waits for the next start");
        u->off = 1;
        __atomic_fetch_or(&u->stop, 4, __ATOMIC_ACQ_REL);
    }
    if (u->off == 1 && withdraw(u))
        u->off = 2;
    if (off || u->off == 1)
        return;
    SAY(u, "switched on");
    __atomic_fetch_and(&u->stop, ~4, __ATOMIC_ACQ_REL);
    uint64_t now = mp_upd_now(u), first = u->started_at + MP_UPDATE_START_DELAY_MS;
    u->off = u->held = u->errors = 0;
    u->next_at = now > first ? now : first;
}

/* a fresh check: what the last one left behind is cleared, then its thread starts */
static void check_start(mp_update *u)
{
    memset(&u->dl, 0, sizeof u->dl);
    memset(&u->ext, 0, sizeof u->ext);
    u->dl.part.h = -1;
    u->ext.fh.h = -1;
    u->has_progress = 0;
    u->fx_result = MP_OK;
    __atomic_store_n(&u->fx_done, 0, __ATOMIC_RELEASE);
    __atomic_store_n(&u->phase, MP_UPD_FETCH, __ATOMIC_RELEASE);
    if (plat_thread_start(fetch_main, u) != MP_OK) {
        SAY(u, "no thread for the update check");
        u->phase = MP_UPD_DONE;
        u->next_at = mp_upd_now(u) + MP_UPDATE_RECHECK_MS;
    }
}

/* when the next check starts: the interval, doubled per check in a row that did not reach GitHub, up to the cap */
static void plan_next(mp_update *u, int r)
{
    if (r == MP_E_STATE) {   /* no HTTPS library on this system: it does not come while the game runs */
        u->next_at = UINT64_MAX;
        return;
    }
    if (u->held && (r == MP_E_TIMEOUT || r == MP_E_IO)) {   /* cut by a world copy: again right after it, once per run */
        u->held = 0;
        u->next_at = mp_upd_now(u) + (u->cuts++ ? MP_UPDATE_RECHECK_MS : 0);
        return;
    }
    u->held = 0;
    u->errors = r == MP_E_IO || r == MP_E_TIMEOUT ? (u->errors < 2 ? u->errors + 1 : 2) : 0;
    uint64_t wait = (uint64_t)MP_UPDATE_RECHECK_MS << u->errors;
    u->next_at = mp_upd_now(u) + (wait < MP_UPDATE_BACKOFF_MAX_MS ? wait : MP_UPDATE_BACKOFF_MAX_MS);
}

void mp_update_tick(mp_update *u)
{
    if (!u || u->off)
        return;
    switch (u->phase) {
    case MP_UPD_IDLE:
    case MP_UPD_DONE:
        if (!u->env.pub || !u->env.fetch) {
            u->phase = MP_UPD_DONE;   /* no key or no way to fetch: off (README "Off/on") */
            return;
        }
        if (u->hold || __atomic_load_n(&u->cancel, __ATOMIC_ACQUIRE) || mp_upd_now(u) < u->next_at)
            return;
        check_start(u);
        return;
    case MP_UPD_FETCH:
        if (!__atomic_load_n(&u->fx_done, __ATOMIC_ACQUIRE) || u->hold)
            return;
        plan_next(u, u->fx_result);
        if (u->fx_result == MP_OK)
            begin_verify(u);
        else
            u->phase = MP_UPD_DONE;
        return;
    case MP_UPD_VERIFY:
        if (!u->hold)
            verify_step(u);
        return;
    default:
        return;
    }
}
