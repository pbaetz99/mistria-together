/* plat_fs_linux.c and plat_fs_win.c: the file and folder layer under the update code (offset reads and writes, no-clobber create, no links
 * followed, folder rename that never replaces, tree removal with limits, listing, free space). */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat_fs.h"
#include "mp_test.h"
#include "t_os.h"   /* the few OS calls besides plat_fs.h: exists, link, private folder; Linux and the freestanding Windows build */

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
    if (t_symlink(target, lnk, 0) != 0) {   /* Windows without the privilege */
        printf("test_plat_fs: no symbolic links here, link checks skipped\n");
        return;
    }
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_NEW) == MP_E_STATE);   /* a link counts as "exists" and is not followed */
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_RW) != MP_OK);          /* nor written through */
    MP_CHECK(plat_fs_open(&f, lnk, PLAT_FS_READ) != MP_OK);
    MP_CHECK(t_symlink(root, dl, 1) == 0);
    MP_CHECK(plat_fs_is_dir(dl) == 0);        /* a link to a folder is no folder */
    MP_CHECK(plat_fs_mkdir(dl) == MP_E_STATE);
    /* removing a link removes the link, never what it points to */
    MP_CHECK(plat_fs_remove_tree(dl) == MP_OK);
    MP_CHECK(t_exists(root) && !t_exists(dl));
    MP_CHECK(plat_fs_remove_tree(lnk) == MP_OK && t_exists(target));
    /* a link inside a tree: the link goes, the folder it points to stays with its content (no escape out of the tree) */
    MP_CHECK(plat_fs_mkdir(path("out")) == MP_OK && write_file("out/keep", "k") == MP_OK && plat_fs_mkdir(path("tree")) == MP_OK);
    char out[PLAT_PATH_MAX], tl[PLAT_PATH_MAX];
    snprintf(out, sizeof out, "%s/out", root);
    snprintf(tl, sizeof tl, "%s/tree/lk", root);
    MP_CHECK(t_symlink(out, tl, 1) == 0 && write_file("tree/own", "o") == MP_OK);
    MP_CHECK(plat_fs_remove_tree(path("tree")) == MP_OK && plat_fs_is_dir(path("tree")) == 0);
    MP_CHECK(plat_fs_is_dir(path("out")) == 1 && t_exists(path("out/keep")));
    /* a link to a file in the way of a rename is replaced as a link, not written through */
    MP_CHECK(write_file("src", "s") == MP_OK);
    char src[PLAT_PATH_MAX];
    snprintf(src, sizeof src, "%s/src", root);
    MP_CHECK(t_symlink(target, lnk, 0) == 0 && plat_fs_rename(src, lnk, 0) == MP_OK);
    char buf[8] = { 0 };
    plat_fh g;
    MP_CHECK(plat_fs_open(&g, target, PLAT_FS_READ) == MP_OK && plat_fs_pread(&g, 0, buf, 6) == MP_OK && memcmp(buf, "secret", 6) == 0);
    plat_fs_close(&g);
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
    MP_CHECK(plat_fs_rename(a, b, 1) == MP_OK && !t_exists(a));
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

/* offsets above 32 bit, a name that is not ASCII, a path over the 259 units of the plain Windows API */
static void test_wide(void)
{
    plat_fh f;
    char b[4] = { 0 };
    uint64_t sz = 0;
    MP_CHECK(plat_fs_open(&f, path("big"), PLAT_FS_NEW) == MP_OK);
    MP_CHECK(plat_fs_pwrite(&f, (1ull << 32) + 5, "hi", 2) == MP_OK && plat_fs_size(&f, &sz) == MP_OK && sz == (1ull << 32) + 7);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_open(&f, path("big"), PLAT_FS_READ) == MP_OK && plat_fs_pread(&f, (1ull << 32) + 5, b, 2) == MP_OK && memcmp(b, "hi", 2) == 0);
    MP_CHECK(plat_fs_pread(&f, 3, b, 2) == MP_OK && b[0] == 0 && b[1] == 0);   /* the gap reads as zeros */
    MP_CHECK(plat_fs_pread(&f, (1ull << 32) + 6, b, 2) == MP_E_FORMAT);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_remove_tree(path("big")) == MP_OK && !t_exists(path("big")));

    const char *u8 = "\xc3\xa4\xe2\x82\xac.txt";   /* a-umlaut, euro sign */
    MP_CHECK(plat_fs_mkdir(path("U")) == MP_OK && write_file("U/\xc3\xa4\xe2\x82\xac.txt", "u") == MP_OK);
    names s = { 0 };
    MP_CHECK(plat_fs_list(path("U"), collect, &s) == 1 && has(&s, u8));

    /* a path of about 450 bytes: 8 levels of 55 characters */
    char deep[PLAT_PATH_MAX];
    snprintf(deep, sizeof deep, "%s/W", root);
    MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
    for (int i = 0; i < 8; i++) {
        size_t n = strlen(deep);
        snprintf(deep + n, sizeof deep - n, "/level%d-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", i);
        MP_CHECK(plat_fs_mkdir(deep) == MP_OK);
    }
    char file[PLAT_PATH_MAX], file2[PLAT_PATH_MAX];
    snprintf(file, sizeof file, "%s/f.part", deep);
    snprintf(file2, sizeof file2, "%s/f", deep);
    MP_CHECK(strlen(file) > 400 && plat_fs_open(&f, file, PLAT_FS_NEW) == MP_OK && plat_fs_pwrite(&f, 0, "deep", 4) == MP_OK);
    plat_fs_close(&f);
    MP_CHECK(plat_fs_rename(file, file2, 1) == MP_OK && plat_fs_is_dir(deep) == 1 && plat_fs_sync_dir(deep) == MP_OK);
    MP_CHECK(plat_fs_open(&f, file2, PLAT_FS_READ) == MP_OK && plat_fs_pread(&f, 0, b, 4) == MP_OK && memcmp(b, "deep", 4) == 0);
    plat_fs_close(&f);
    s.n = 0;
    MP_CHECK(plat_fs_list(deep, collect, &s) == 1 && has(&s, "f"));
    uint64_t fr = 0;
    MP_CHECK(plat_fs_free(deep, &fr) == MP_OK && fr > 0);
    MP_CHECK(plat_fs_remove_tree(path("W")) == MP_OK && plat_fs_is_dir(path("W")) == 0);
}

/* review H1/M3/L3 of the Windows layer: sync_dir wants a folder, doubled and closing separators, the prefix on remove_tree, a busy file */
static void test_review(void)
{
    MP_CHECK(plat_fs_mkdir(path("R")) == MP_OK && plat_fs_mkdir(path("R/q")) == MP_OK && write_file("R/q/f", "x") == MP_OK);
    MP_CHECK(plat_fs_sync_dir(path("R/q/f")) != MP_OK && plat_fs_sync_dir(path("R/q")) == MP_OK);   /* a file is no folder */
    char odd[PLAT_PATH_MAX];
    snprintf(odd, sizeof odd, "%s//R/", root);
    MP_CHECK(plat_fs_remove_tree(odd) == MP_OK && !t_exists(path("R")));
#ifdef _WIN32
    /* remove_tree puts "\\?\\" on every absolute drive path, so the subtree is walked at any depth. Wine does not enforce MAX_PATH, so the one
     * visible trace of the prefix on a short root is that "." is a name there: "R/./q" finds nothing (or is no name) and leaves q alone. */
    MP_CHECK(plat_fs_mkdir(path("R")) == MP_OK && plat_fs_mkdir(path("R/q")) == MP_OK);
    snprintf(odd, sizeof odd, "%s/R/./q", root);
    (void)plat_fs_remove_tree(odd);
    MP_CHECK(plat_fs_is_dir(path("R/q")) == 1);
    MP_CHECK(plat_fs_remove_tree(path("R")) == MP_OK && !t_exists(path("R")));

    /* a file that something holds without sharing: the open waits about 100 ms for it, then gives up with MP_E_IO; free again, it opens */
    MP_CHECK(write_file("busy", "x") == MP_OK);
    WCHAR wb[260];
    MP_CHECK(t_wide(path("busy"), wb, 260));
    HANDLE hold = CreateFileW(wb, GENERIC_READ, 0, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    MP_CHECK(hold != INVALID_HANDLE_VALUE);
    plat_fh f;
    uint64_t t0 = plat_mono_us();
    MP_CHECK(plat_fs_open(&f, path("busy"), PLAT_FS_READ) == MP_E_IO && plat_mono_us() - t0 >= 80000u);
    CloseHandle(hold);
    MP_CHECK(plat_fs_open(&f, path("busy"), PLAT_FS_READ) == MP_OK);
    plat_fs_close(&f);
#endif
}

int main(void)
{
    if (t_tmpdir(root, sizeof root) != 0) {
        fprintf(stderr, "cannot create a test folder\n");
        return 1;
    }
    test_files();
    test_links();
    test_dirs_rename();
    test_list_remove();
    test_free();
    test_wide();
    test_review();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK && !t_exists(root));
    return mp_test_done("test_plat_fs");
}
