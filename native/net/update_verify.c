/* The staged bundle checked again right before the Linux install (AP-23): the signed head in staged-<seq>/ and every file the
 * manifest names against its size and SHA-256, and nothing else in the folder. The Linux loader calls mpnet_verify_staged of the
 * net part that is installed (dlopen, before the game's main); install.sh installs nothing when it does not say yes. Windows
 * checks the same while it unpacks (install_win.c). */
#include "bundle.h"
#include "crypto.h"
#include "json.h"
#include "mp_err.h"
#include "mpnet.h"
#include "plat.h"
#include "plat_fs.h"
#include "update.h"
#include <stdio.h>
#include <string.h>

typedef struct walk { char dir[PLAT_PATH_MAX]; uint32_t files; int bad; unsigned depth; } walk;
typedef struct mp_verify_work { mp_bundle b; uint8_t buf[MP_BUNDLE_HEAD_MAX]; walk w; } mp_verify_work;
int mp_update_verify_staged(const char *upd_dir, int64_t seq, const uint8_t *pub, mp_verify_work *work);
size_t mp_update_verify_work_size(void) { return sizeof(mp_verify_work); }

/* counts the files below w->dir (the head not counted); bad when a folder is too deep or the path too long */
static void walk_cb(void *ctx, const char *name)
{
    walk *w = ctx;
    size_t n = strlen(w->dir);
    if (w->bad || n + 1 + strlen(name) >= sizeof w->dir) {
        w->bad = 1;
        return;
    }
    snprintf(w->dir + n, sizeof w->dir - n, "/%s", name);
    if (plat_fs_is_dir(w->dir)) {
        if (++w->depth > PLAT_FS_TREE_DEPTH || plat_fs_list(w->dir, walk_cb, w) < 0)
            w->bad = 1;
        w->depth--;
    } else if (!(w->depth == 0 && strcmp(name, MP_UPDATE_HEAD_FILE) == 0)) {
        plat_fh fh;   /* only plain files: a link (also to a folder, which lstat does not call one) could change after the check */
        if (plat_fs_open(&fh, w->dir, PLAT_FS_READ) != MP_OK)
            w->bad = 1;
        else
            plat_fs_close(&fh), w->files++;
    }
    w->dir[n] = 0;
}

static int file_matches(const char *path, const mp_bundle_file *f, uint8_t *buf, size_t cap)
{
    plat_fh fh;
    uint64_t size = 0;
    uint8_t got[MP_SHA256_BYTES];
    br_sha256_context h;
    if (plat_fs_open(&fh, path, PLAT_FS_READ) != MP_OK)
        return 0;
    int ok = plat_fs_size(&fh, &size) == MP_OK && size == f->size;
    br_sha256_init(&h);
    for (uint64_t off = 0; ok && off < size;) {
        size_t k = size - off < cap ? (size_t)(size - off) : cap;
        ok = plat_fs_pread(&fh, off, buf, k) == MP_OK;
        br_sha256_update(&h, buf, k);
        off += k;
    }
    plat_fs_close(&fh);
    br_sha256_out(&h, got);
    return ok && memcmp(got, f->sha256, MP_SHA256_BYTES) == 0;   /* public hashes: no constant time needed */
}

/* staged.json (what install.sh reads with sed) says what the signed head says, each key once, and the bundle is newer than
 * installed.json of its channel (no replay of an older genuine bundle; Windows checks the same in install_win.c) */
static int json_agrees(const char *upd_dir, const mp_bundle *b, uint8_t *buf, size_t cap)
{
    char p[PLAT_PATH_MAX];
    static const char *const sn[] = { "seq", "version", "channel", "dry_run", "abi" }, *const in[] = { "seq", "channel" };
    mp_json_val v[5];
    int64_t seq = 0, abi = 0;
    long n;
    if (snprintf(p, sizeof p, "%s/staged.json", upd_dir) >= (int)sizeof p || (n = plat_file_read(p, buf, cap)) <= 0
        || mp_json_check(buf, (size_t)n, MP_JSON_UNIQUE_KEYS, sn, 5, v) != MP_OK || mp_json_int(buf, &v[0], 1, INT64_MAX, &seq) != MP_OK
        || seq != b->seq || !mp_json_str_eq(buf, &v[1], b->version) || !mp_json_str_eq(buf, &v[2], b->channel)
        || v[3].type != (b->dry_run ? MP_JSON_TRUE : MP_JSON_FALSE)
        || mp_json_int(buf, &v[4], 1, 65535, &abi) != MP_OK || abi != (int64_t)b->abi)   /* install.sh: loader skip only on this abi */
        return 0;
    if (snprintf(p, sizeof p, "%s/installed.json", upd_dir) >= (int)sizeof p || (n = plat_file_read(p, buf, cap)) <= 0)
        return 1;   /* the first install by script writes none */
    if (mp_json_check(buf, (size_t)n, 0, in, 2, v) != MP_OK)
        return 0;
    int same = v[1].type == MP_JSON_NONE ? strcmp(b->channel, "stable") == 0 : mp_json_str_eq(buf, &v[1], b->channel);
    return !same || (mp_json_int(buf, &v[0], 0, INT64_MAX, &seq) == MP_OK && b->seq > seq);
}

/* work: the caller's memory (no allocation here), b the bundle the head opens into */
int mp_update_verify_staged(const char *upd_dir, int64_t seq, const uint8_t *pub, mp_verify_work *work)
{
    char dir[PLAT_PATH_MAX], p[PLAT_PATH_MAX];
    mp_bundle *b = &work->b;
    uint8_t *buf = work->buf;
    walk *w = &work->w;
    if (snprintf(dir, sizeof dir, "%s/staged-%lld", upd_dir, (long long)seq) >= (int)sizeof dir
        || snprintf(p, sizeof p, "%s/" MP_UPDATE_HEAD_FILE, dir) >= (int)sizeof p)
        return MP_E_LIMIT;
    long n = plat_file_read(p, buf, MP_BUNDLE_HEAD_MAX);
    if (n <= 0 || mp_bundle_open(b, buf, (size_t)n, pub) != MP_OK || b->seq != seq || (uint64_t)n != b->data_offset)
        return MP_E_AUTH;
    if (!json_agrees(upd_dir, b, buf, MP_BUNDLE_HEAD_MAX))
        return MP_E_AUTH;
    for (uint32_t i = 0; i < b->file_count; i++)
        if (snprintf(p, sizeof p, "%s/%s", dir, b->files[i].path) >= (int)sizeof p || !file_matches(p, &b->files[i], buf, MP_BUNDLE_HEAD_MAX))
            return MP_E_AUTH;
    memset(w, 0, sizeof *w);
    snprintf(w->dir, sizeof w->dir, "%s", dir);
    if (plat_fs_list(dir, walk_cb, w) < 0 || w->bad || w->files != b->file_count)   /* a file the manifest does not name */
        return MP_E_AUTH;
    return MP_OK;
}

#ifndef _WIN32
/* for the Linux loader: momi_mp/update/staged-<seq> against the product key. MP_OK or a negative mp_err.h code.
 * Updates are switched off, but no game saw it (killed, or updates_want written by hand): staged.json goes here, so install.sh finds
 * nothing to install and counts no try. A staged.json that does not go is refused all the same. */
MPNET_EXPORT int mpnet_verify_staged(const char *upd_dir, long long seq)
{
    static mp_verify_work *w;   /* once per game start, in the loader's constructor: never given back */
    char p[PLAT_PATH_MAX];
    if (!upd_dir)
        return MP_E_ARG;
    if (snprintf(p, sizeof p, "%s/..", upd_dir) < (int)sizeof p && mp_update_off_wanted(p)) {
        if (snprintf(p, sizeof p, "%s/staged.json", upd_dir) < (int)sizeof p && plat_file_remove(p) == MP_OK
            && snprintf(p, sizeof p, "%s/../mp_update.json", upd_dir) < (int)sizeof p)
            (void)plat_file_remove(p);   /* it said "staged": no "Update ready" when updates are switched on again */
        return MP_E_STATE;
    }
    if (!w)
        w = plat_mem_take(sizeof *w);
    return !w ? MP_E_FULL : mp_update_verify_staged(upd_dir, seq, mp_update_key, w);
}
#endif
