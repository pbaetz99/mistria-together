/* plat_fs_linux.c: the file and folder layer under the update code (offset reads and writes, no-clobber create, no links
 * followed, folder rename that never replaces, tree removal with limits, listing, free space). */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat_fs.h"
#include "mp_test.h"
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static char root[256];
static char P[PLAT_PATH_MAX];
static const char *path(const char *rel) { snprintf(P, sizeof P, "%s/%s", root, rel); return P; }

static int write_file(const char *rel, const char *data)
{
    plat_fh f;
    if (plat_fs_open(&f, path(rel), PLAT_FS_RW) != MP_OK)
        return -1;
    int r = plat_fs_pwrite(&f, 0, data, strlen(data));
    plat_fs_close(&f);
    return r;
}

static void test_files(void)
{
    plat_fh f;
    char buf[16];
    MP_CHECK(plat_fs_open(&f, path("missing"), PLAT_FS_READ) == MP_E_AGAIN && f.h < 0);
    MP_CHECK(plat_fs_open(&f, path("a.bin"), PLAT_FS_NEW) == MP_OK);
    MP_CHECK(plat_fs_pwrite(&f, 0, "hello", 5) == MP_OK);
    MP_CHECK(plat_fs_pwrite(&f, 10, "end", 3) == MP_OK);   /* a hole in between */
    uint64_t sz = 0;
    MP_CHECK(plat_fs_size(&f, &sz) == MP_OK && sz == 13);
    MP_CHECK(plat_fs_sync(&f) == MP_OK);
    plat_fs_close(&f);
    plat_fs_close(&f);   /* twice is fine */
    MP_CHECK(plat_fs_open(&f, path("a.bin"), PLAT_FS_NEW) == MP_E_STATE);   /* never clobbers */
    MP_CHECK(plat_fs_open(&f, path("a.bin"), PLAT_FS_READ) == MP_OK);
    MP_CHECK(plat_fs_pread(&f, 0, buf, 5) == MP_OK && memcmp(buf, "hello", 5) == 0);
    MP_CHECK(plat_fs_pread(&f, 10, buf, 3) == MP_OK && memcmp(buf, "end", 3) == 0);
    MP_CHECK(plat_fs_pread(&f, 11, buf, 3) == MP_E_FORMAT);   /* the file ends first */
    MP_CHECK(plat_fs_pread(&f, 20, buf, 1) == MP_E_FORMAT);
    MP_CHECK(plat_fs_pread(&f, 0, buf, 0) == MP_OK);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_pread(&f, 0, buf, 1) == MP_E_ARG);   /* closed handle */
    MP_CHECK(plat_fs_open(&f, path("a.bin"), PLAT_FS_RW) == MP_OK);
    MP_CHECK(plat_fs_pwrite(&f, 0, "J", 1) == MP_OK);   /* RW does not truncate */
    MP_CHECK(plat_fs_size(&f, &sz) == MP_OK && sz == 13);
    MP_CHECK(plat_fs_truncate(&f, 4) == MP_OK && plat_fs_size(&f, &sz) == MP_OK && sz == 4);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_open(NULL, path("a.bin"), PLAT_FS_READ) == MP_E_ARG);
    MP_CHECK(plat_fs_open(&f, NULL, PLAT_FS_READ) == MP_E_ARG);
    MP_CHECK(plat_fs_open(&f, path("a.bin"), 77) == MP_E_ARG);
    static char longp[PLAT_PATH_MAX + 10];
    memset(longp, 'a', sizeof longp);
    longp[sizeof longp - 1] = 0;
    MP_CHECK(plat_fs_open(&f, longp, PLAT_FS_RW) == MP_E_LIMIT);
    MP_CHECK(plat_fs_mkdir(longp) == MP_E_LIMIT);
    /* a folder is not a file */
    MP_CHECK(plat_fs_mkdir(path("d")) == MP_OK);
    MP_CHECK(plat_fs_open(&f, path("d"), PLAT_FS_READ) != MP_OK);
    MP_CHECK(plat_fs_open(&f, path("d"), PLAT_FS_RW) != MP_OK);
}

static void test_links(void)
{
    char target[PLAT_PATH_MAX], lnk[PLAT_PATH_MAX], dl[PLAT_PATH_MAX];
    snprintf(target, sizeof target, "%s/target.txt", root);
    snprintf(lnk, sizeof lnk, "%s/link", root);
    snprintf(dl, sizeof dl, "%s/dlink", root);
    MP_CHECK(write_file("target.txt", "secret") == MP_OK);
    MP_CHECK(symlink(target, lnk) == 0);
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_NEW) == MP_E_STATE);   /* a link counts as "exists" and is not followed */
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_RW) != MP_OK);          /* nor written through */
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_READ) != MP_OK);
    MP_CHECK(symlink(root, dl) == 0);
    MP_CHECK(plat_fs_is_dir(dl) == 0);        /* a link to a folder is no folder */
    MP_CHECK(plat_fs_mkdir(dl) == MP_E_STATE);
    /* removing a link removes the link, never what it points to */
    MP_CHECK(plat_fs_remove_tree(dl) == MP_OK);
    MP_CHECK(access(root, F_OK) == 0 && access(dl, F_OK) != 0);
    MP_CHECK(plat_fs_remove_tree(lnk) == MP_OK && access(target, F_OK) == 0);
}

static void test_dirs_rename(void)
{
    char a[PLAT_PATH_MAX], b[PLAT_PATH_MAX], c[PLAT_PATH_MAX], tfile[PLAT_PATH_MAX];
    MP_CHECK(plat_fs_mkdir(path("x")) == MP_OK && plat_fs_mkdir(path("x")) == MP_OK);   /* twice: fine */
    MP_CHECK(plat_fs_mkdir(path("x/y")) == MP_OK && plat_fs_is_dir(path("x/y")) == 1);
    MP_CHECK(plat_fs_mkdir(path("none/y")) == MP_E_IO);
    MP_CHECK(plat_fs_mkdir(path("target.txt")) == MP_E_STATE);   /* a file is there */
    MP_CHECK(plat_fs_is_dir(path("target.txt")) == 0 && plat_fs_is_dir(path("nothing")) == 0);
    MP_CHECK(plat_fs_sync_dir(path("x")) == MP_OK);
    MP_CHECK(plat_fs_sync_dir(path("nothing")) == MP_E_IO);
    MP_CHECK(plat_fs_sync_dir(NULL) == MP_E_ARG);

    /* a file replaces a file; a folder never replaces anything */
    MP_CHECK(write_file("r1", "one") == MP_OK && write_file("r2", "two") == MP_OK);
    snprintf(a, sizeof a, "%s/r1", root);
    snprintf(b, sizeof b, "%s/r2", root);
    MP_CHECK(plat_fs_rename(a, b, 1) == MP_OK && access(a, F_OK) != 0);
    plat_fh f;
    char buf[4];
    MP_CHECK(plat_fs_open(&f, b, PLAT_FS_READ) == MP_OK && plat_fs_pread(&f, 0, buf, 3) == MP_OK && memcmp(buf, "one", 3) == 0);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_mkdir(path("d1")) == MP_OK && plat_fs_mkdir(path("d2")) == MP_OK);
    snprintf(a, sizeof a, "%s/d1", root);
    snprintf(b, sizeof b, "%s/d2", root);
    MP_CHECK(plat_fs_rename(a, b, 0) == MP_E_STATE && plat_fs_is_dir(a) == 1);
    MP_CHECK(write_file("d1/f", "x") == MP_OK);
    snprintf(c, sizeof c, "%s/d3", root);
    MP_CHECK(plat_fs_rename(a, c, 1) == MP_OK && plat_fs_is_dir(a) == 0 && plat_fs_is_dir(c) == 1);
    MP_CHECK(plat_fs_rename(a, c, 1) == MP_E_IO);   /* from is gone */
    snprintf(tfile, sizeof tfile, "%s/target.txt", root);
    MP_CHECK(plat_fs_rename(c, tfile, 0) == MP_E_STATE);   /* a folder onto a file */
    MP_CHECK(plat_fs_rename(NULL, c, 0) == MP_E_ARG);
}

typedef struct { int n; char names[64][64]; } names;
static void collect(void *ctx, const char *name)
{
    names *s = ctx;
    if (s->n < 64)
        snprintf(s->names[s->n], 64, "%s", name);
    s->n++;
}
static int has(const names *s, const char *n)
{
    for (int i = 0; i < s->n && i < 64; i++)
        if (strcmp(s->names[i], n) == 0)
            return 1;
    return 0;
}
static void remove_cb(void *ctx, const char *name)
{
    char p[PLAT_PATH_MAX];
    snprintf(p, sizeof p, "%s/%s", (const char *)ctx, name);
    (void)plat_fs_remove_tree(p);
}

static void test_list_remove(void)
{
    MP_CHECK(plat_fs_mkdir(path("L")) == MP_OK && write_file("L/a", "1") == MP_OK && write_file("L/b", "2") == MP_OK);
    MP_CHECK(plat_fs_mkdir(path("L/sub")) == MP_OK);
    names s = { 0 };
    MP_CHECK(plat_fs_list(path("L"), collect, &s) == 3 && s.n == 3 && has(&s, "a") && has(&s, "b") && has(&s, "sub"));
    MP_CHECK(plat_fs_list(path("L/none"), collect, &s) == MP_E_AGAIN);
    MP_CHECK(plat_fs_list(path("L/a"), collect, &s) == MP_E_AGAIN);   /* not a folder */
    MP_CHECK(plat_fs_list(path("L"), NULL, &s) == MP_E_ARG);
    char l[PLAT_PATH_MAX];
    snprintf(l, sizeof l, "%s/L", root);
    MP_CHECK(plat_fs_list(l, remove_cb, l) == 3);   /* the callback may remove what it got */
    s.n = 0;
    MP_CHECK(plat_fs_list(l, collect, &s) == 0);

    /* a tree: nested, a file at each level */
    char deep[PLAT_PATH_MAX], fp[PLAT_PATH_MAX + 8];
    snprintf(deep, sizeof deep, "%s/T", root);
    MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
    for (int i = 0; i < 6; i++) {
        size_t n = strlen(deep);
        snprintf(deep + n, sizeof deep - n, "/n%d", i);
        MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
        plat_fh f;
        snprintf(fp, sizeof fp, "%s/f", deep);
        MP_CHECK(plat_fs_open(&f, fp, PLAT_FS_NEW) == MP_OK);
        plat_fs_close(&f);
    }
    MP_CHECK(plat_fs_remove_tree(path("T")) == MP_OK && plat_fs_is_dir(path("T")) == 0);
    MP_CHECK(plat_fs_remove_tree(path("T")) == MP_OK);   /* missing is fine */
    MP_CHECK(plat_fs_remove_tree(path("T/x/y")) == MP_OK);
    MP_CHECK(plat_fs_remove_tree(path("target.txt/x")) == MP_OK);   /* below a file */
    MP_CHECK(plat_fs_remove_tree("") == MP_E_ARG && plat_fs_remove_tree(NULL) == MP_E_ARG);

    /* deeper than the limit: refused with MP_E_LIMIT */
    snprintf(deep, sizeof deep, "%s/D", root);
    MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
    for (unsigned i = 0; i < PLAT_FS_TREE_DEPTH + 2; i++) {
        size_t n = strlen(deep);
        snprintf(deep + n, sizeof deep - n, "/d");
        MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
    }
    MP_CHECK(plat_fs_remove_tree(path("D")) == MP_E_LIMIT);
    MP_CHECK(plat_fs_is_dir(path("D")) == 1);   /* what is too deep stays */
    /* take the deepest levels away from the inside, then the rest goes */
    for (unsigned i = 0; i < 3; i++) {
        (void)plat_fs_remove_tree(deep);
        deep[strlen(deep) - 2] = 0;
    }
    MP_CHECK(plat_fs_remove_tree(path("D")) == MP_OK && plat_fs_is_dir(path("D")) == 0);
}

static void test_free(void)
{
    uint64_t n = 0;
    MP_CHECK(plat_fs_free(path("."), &n) == MP_OK && n > 0);
    MP_CHECK(plat_fs_free(path("nothing"), &n) == MP_E_IO);
    MP_CHECK(plat_fs_free(path("."), NULL) == MP_E_ARG);
}

int main(void)
{
    snprintf(root, sizeof root, "/tmp/mp_plat_fs_%d", (int)getpid());
    if (mkdir(root, 0700) != 0) {
        fprintf(stderr, "cannot create %s\n", root);
        return 1;
    }
    test_files();
    test_links();
    test_dirs_rename();
    test_list_remove();
    test_free();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK && access(root, F_OK) != 0);
    return mp_test_done("test_plat_fs");
}
