/* bundle.c: the checks of UpdateBundleTests.cs (signature, every changed byte, length, path and manifest rules, mod manifest)
 * on bundles built by tests/bundle_fixture.h, the native format on top, the budgeted scan and its sink, and what a sink never
 * sees. Bundles made by the C# packer are checked in test_bundle_golden.c. */
#include "mp_test.h"
#include "bundle_fixture.h"
#include "../mp_err.h"
#include <stdlib.h>
#ifdef _WIN32
#include "t_os.h"
#define strstr t_strstr   /* the freestanding libc has no strstr */
#endif

static mp_bundle B;
static uint8_t PUB[32], OTHER_PUB[32], SECRET[64];
static uint8_t BUF[1 << 20];

static const fx_file BASE[] = {
    { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
    { "mod/gml/a.gml", "show_debug_message(1);", 22, 0, NULL },
    { "net/mpnet.dll", "MZ-net-part-bytes", 17, 0, NULL },
};
static const fx_file RELAYF[] = {
    { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
    { "relay/Momi" "MpRelay.exe", "MZ-relay", 8, 0, NULL },
    { "relay/Momi" "MpRelay-mit-Fenster.exe", "MZ-relay-window", 15, 0, NULL },
};

typedef struct { uint8_t data[1 << 20]; size_t len; } mem;
static int rd_mem(void *ctx, uint64_t off, void *buf, size_t len)
{
    const mem *m = ctx;
    if (off + len > m->len)
        return MP_E_FORMAT;
    memcpy(buf, m->data + off, len);
    return MP_OK;
}

/* a sink that records what it was given */
typedef struct {
    int opens, writes, closes_ok, closes_bad, skip_all, fail_write_at, fail_close;
    char names[16][201];
    size_t bytes;
    int open_now;
    char err[80];
} rec;
static int s_open(void *c, const mp_bundle_file *f)
{
    rec *r = c;
    if (r->open_now)
        strcpy(r->err, "open inside open");
    r->open_now = 1;
    if (r->opens < 16)
        strcpy(r->names[r->opens], f->path);
    r->opens++;
    return r->skip_all ? 1 : MP_OK;
}
static int s_write(void *c, const void *d, size_t n)
{
    rec *r = c;
    (void)d;
    if (!r->open_now)
        strcpy(r->err, "write outside a file");
    r->writes++;
    if (r->fail_write_at && r->writes == r->fail_write_at)
        return MP_E_IO;
    r->bytes += n;
    return MP_OK;
}
static int s_close(void *c, int ok)
{
    rec *r = c;
    r->open_now = 0;
    if (ok)
        r->closes_ok++;
    else
        r->closes_bad++;
    return ok && r->fail_close ? MP_E_IO : MP_OK;
}

static size_t build(const fx_opts *o, const fx_file *f, size_t n)
{
    return fx_build(BUF, sizeof BUF, o, f, n);
}

static int scan_all(const uint8_t *data, size_t len, const mp_bundle_sink *sink, uint64_t budget)
{
    static mem m;
    memcpy(m.data, data, len);
    m.len = len;
    int r;
    unsigned guard = 0;
    while ((r = mp_bundle_scan(&B, rd_mem, &m, sink, budget)) == MP_E_AGAIN && ++guard < 1000000)
        ;
    return r;
}

static int open_then_scan(const uint8_t *data, size_t len)
{
    int r = mp_bundle_open(&B, data, len, PUB);
    return r != MP_OK ? r : scan_all(data, len, NULL, 1u << 20);
}

static void test_valid(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    MP_CHECK(n > 0);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(B.format == MP_BUNDLE_FORMAT_NATIVE && B.seq == 1 && B.abi == 1 && strcmp(B.version, "1.0") == 0);
    MP_CHECK(B.file_count == 3 && B.has_net && !B.has_loader && !B.dry_run);
    MP_CHECK(B.total_length == n);
    MP_CHECK(strcmp(B.momi_version, "v0.18.0-mt.1") == 0 && strcmp(B.momi_file, "MOMI.exe") == 0);
    rec r = { 0 };
    mp_bundle_sink sink = { s_open, s_write, s_close, &r };
    MP_CHECK(scan_all(BUF, n, &sink, 1u << 20) == MP_OK);
    MP_CHECK(r.opens == 3 && r.closes_ok == 3 && r.closes_bad == 0 && r.err[0] == 0);
    MP_CHECK(strcmp(r.names[0], "mod/manifest.json") == 0 && strcmp(r.names[2], "net/mpnet.dll") == 0);
    MP_CHECK(r.bytes == B.total_length - B.data_offset);
    uint8_t want[32];
    char hex[65], got[65];
    mp_sha256(want, BUF, n);
    fx_hex(hex, want, 32);
    mp_bundle_id_hex(&B, got);
    MP_CHECK(strcmp(hex, got) == 0);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, NULL, NULL, 10) == MP_E_STATE);   /* done: nothing more to do */
}

/* format 1 (the relay exes) is not read: refused as an unsupported format, however well it is built and signed */
static void test_relay_format_refused(void)
{
    fx_opts o = { .format = FX_FORMAT_RELAY, .seq = 7, .version = "1.0" };
    size_t n = build(&o, RELAYF, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_FORMAT && strstr(B.why, "unsupported manifest format") != NULL);
    MP_CHECK(B.file_count == 0);
    n = build(&o, BASE, 3);   /* native names under the old format number: the same refusal */
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_FORMAT && strstr(B.why, "unsupported manifest format") != NULL);
    fx_opts p = { 0 };
    n = build(&p, RELAYF, 3);   /* relay exes in a native bundle: not an allowed path */
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_FORMAT && strstr(B.why, "path") != NULL);
    o.format = 3;
    n = build(&o, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_FORMAT);
}

static void test_keys(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, OTHER_PUB) == MP_E_AUTH);
    MP_CHECK(mp_bundle_open(&B, BUF, n, NULL) == MP_E_AUTH);
    fx_opts other = { .seed_byte = 7 };
    n = build(&other, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_AUTH);
    MP_CHECK(strstr(B.why, "signature") != NULL);
}

/* AnyChangedByteIsRefused: every byte of the whole file, one at a time */
static void test_every_byte(void)
{
    fx_opts o = { 0 };
    static uint8_t orig[8192];
    size_t n = build(&o, BASE, 3);
    MP_CHECK(n > 0 && n < sizeof orig);
    memcpy(orig, BUF, n);
    int accepted = 0;
    for (size_t i = 0; i < n; i++) {
        memcpy(BUF, orig, n);
        BUF[i] ^= 0x01;
        if (open_then_scan(BUF, n) == MP_OK)
            accepted++;
    }
    MP_CHECK(accepted == 0);
    memcpy(BUF, orig, n);
}

static void test_lengths(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    /* a file that ends inside the data is refused by the reader */
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(scan_all(BUF, n - 1, NULL, 1u << 20) == MP_E_FORMAT);
    /* a header that is cut */
    MP_CHECK(mp_bundle_open(&B, BUF, 5, PUB) == MP_E_AGAIN);
    MP_CHECK(mp_bundle_open(&B, BUF, 12, PUB) == MP_E_AGAIN);
    MP_CHECK(mp_bundle_open(&B, BUF, (size_t)mp_bundle_head_length(BUF, n) - 1, PUB) == MP_E_AGAIN);
    MP_CHECK(mp_bundle_open(&B, BUF, (size_t)mp_bundle_head_length(BUF, n), PUB) == MP_OK);   /* the header alone is enough */
    MP_CHECK(B.data_offset == (uint64_t)mp_bundle_head_length(BUF, n));
}

static void test_not_a_bundle(void)
{
    uint8_t junk[200];
    memset(junk, 'x', sizeof junk);
    MP_CHECK(mp_bundle_open(&B, junk, sizeof junk, PUB) == MP_E_FORMAT);
    MP_CHECK(mp_bundle_head_length(junk, sizeof junk) == MP_E_FORMAT);
    MP_CHECK(mp_bundle_head_length(junk, 11) == MP_E_AGAIN);
    memcpy(junk, "MMPUPD01", 8);
    memset(junk + 8, 0, 4);   /* manifest length 0 */
    MP_CHECK(mp_bundle_head_length(junk, sizeof junk) == MP_E_FORMAT);
    junk[8] = 0x01; junk[9] = 0x00; junk[10] = 0x01; junk[11] = 0x00;   /* 65537: one over */
    MP_CHECK(mp_bundle_head_length(junk, sizeof junk) == MP_E_FORMAT);
    junk[9] = 0; junk[10] = 0; junk[8] = 1;
    MP_CHECK(mp_bundle_head_length(junk, sizeof junk) == 12 + 1 + 64);
    junk[8] = 0; junk[9] = 0; junk[10] = 1;   /* exactly 64 KiB */
    MP_CHECK(mp_bundle_head_length(junk, sizeof junk) == 12 + 65536 + 64);
    MP_CHECK(mp_bundle_head_length(NULL, 0) == MP_E_ARG);
    MP_CHECK(mp_bundle_open(NULL, junk, 10, PUB) == MP_E_ARG);
}

static const struct { const char *path; int ok; } PATHS[] = {
    { "mod/gml/a.gml", 1 }, { "mod/a b/c-d_e.toml", 1 }, { "mod/.hidden", 1 }, { "mod/a/b/c/d/e/f/g", 1 },
    { "mod/../evil.dll", 0 }, { "mod/a/../b", 0 }, { "/mod/a", 0 }, { "mod//a", 0 }, { "mod/C:/a", 0 }, { "mod\\a", 0 },
    { "mod/a:b", 0 }, { "mod/NUL", 0 }, { "mod/nul.txt", 0 }, { "mod/com1.gml", 0 }, { "mod/a/LPT9", 0 }, { "mod/a.", 0 },
    { "mod/a /b", 0 }, { "mod/ a", 0 }, { "mod/\xc3\xa4.gml", 0 }, { "mod/", 0 }, { "mod", 0 }, { "mod/a/", 0 }, { "mod/.", 0 },
    { "mod/..", 0 }, { "relay/Other.exe", 0 }, { "other/a", 0 }, { "mods/a", 0 }, { "Mod/a", 0 }, { "mod/a/b/c/d/e/f/g/h", 0 },
    { "mod/a\nb", 0 }, { "mod/a~1", 0 }, { "mod/con.x/y", 0 }, { "mod/console", 1 }, { "", 0 },
};

static void test_paths(void)
{
    for (size_t i = 0; i < sizeof PATHS / sizeof *PATHS; i++) {
        int k = mp_bundle_path_kind(PATHS[i].path);
        if ((k != 0) != PATHS[i].ok)
            fprintf(stderr, "path %zu: %s\n", i, PATHS[i].path);
        MP_CHECK((k != 0) == PATHS[i].ok);
    }
    MP_CHECK(mp_bundle_path_kind("relay/Momi" "MpRelay.exe") == 0);   /* the relay exes are not part of the native format */
    MP_CHECK(mp_bundle_path_kind("relay/Momi" "MpRelay-mit-Fenster.exe") == 0);
    MP_CHECK(mp_bundle_path_kind("net/mpnet.dll") == MP_BF_NET);
    MP_CHECK(mp_bundle_path_kind("loader/steam_api64.dll") == MP_BF_LOADER);
    MP_CHECK(mp_bundle_path_kind("net/libmpnet.so") == MP_BF_NET_LINUX);       /* item 2: the Linux part in the same signed bundle */
    MP_CHECK(mp_bundle_path_kind("loader/libmpshim.so") == MP_BF_LOADER_LINUX);
    MP_CHECK(mp_bundle_path_kind("net/libmpnet.so.x") == 0 && mp_bundle_path_kind("loader/other.so") == 0);
    MP_CHECK(mp_bundle_path_kind("net/MPNET.DLL") == 0);
    MP_CHECK(mp_bundle_path_kind("net/other.dll") == 0);
    MP_CHECK(mp_bundle_path_kind(NULL) == 0);
    MP_CHECK(mp_bundle_path_kind("mod/com0") == 0 && mp_bundle_path_kind("mod/LPT0.txt") == 0);   /* UpdateBundle.Reserved, as C# has them */
    char longp[300] = "mod/";
    memset(longp + 4, 'a', 200);
    longp[204] = 0;
    MP_CHECK(mp_bundle_path_kind(longp) == 0);   /* 204 characters: over the limit of 200 */
    longp[200] = 0;
    MP_CHECK(mp_bundle_path_kind(longp) == MP_BF_MOD);   /* exactly 200 */
}

static int open_with(const fx_opts *o, const fx_file *f, size_t n)
{
    size_t len = build(o, f, n);
    return len ? mp_bundle_open(&B, BUF, len, PUB) : -99;
}

static void test_manifest_rules(void)
{
    fx_opts o = { 0 };
    MP_CHECK(open_with(&o, BASE, 3) == MP_OK);
    fx_opts seq0 = { .seq = -5 };
    MP_CHECK(open_with(&seq0, BASE, 3) == MP_E_FORMAT);
    fx_opts bad_ver = { .version = "" };
    MP_CHECK(open_with(&bad_ver, BASE, 3) == MP_E_FORMAT);
    fx_opts long_ver = { .version = "11111111112222222222333333333344444444445555555555666666666677777" };   /* 65 */
    MP_CHECK(open_with(&long_ver, BASE, 3) == MP_E_FORMAT);
    fx_opts ver64 = { .version = "1111111111222222222233333333334444444444555555555566666666667777" };
    MP_CHECK(open_with(&ver64, BASE, 3) == MP_OK);
    fx_opts abi0 = { .abi = -1 };
    MP_CHECK(open_with(&abi0, BASE, 3) == MP_E_FORMAT);   /* native format needs abi */
    fx_opts abi_big = { .abi = 65536 };
    MP_CHECK(open_with(&abi_big, BASE, 3) == MP_E_FORMAT);
    fx_opts abi_max = { .abi = 65535 };
    MP_CHECK(open_with(&abi_max, BASE, 3) == MP_OK && B.abi == 65535);
    fx_opts tree_bad = { .tree = "ABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCD" };
    MP_CHECK(open_with(&tree_bad, BASE, 3) == MP_E_FORMAT);
    fx_opts dry = { .dry_run = 1 };
    MP_CHECK(open_with(&dry, BASE, 3) == MP_OK && B.dry_run);

    const fx_file no_mm[] = { BASE[1], BASE[2] };
    MP_CHECK(open_with(&o, no_mm, 2) == MP_E_FORMAT);                 /* mod/manifest.json missing */
    const fx_file trav[] = { BASE[0], { "mod/../x", "x", 1, 0, NULL } };
    MP_CHECK(open_with(&o, trav, 2) == MP_E_FORMAT);
    const fx_file twice[] = { BASE[0], { "mod/A", "x", 1, 0, NULL }, { "mod/a", "y", 1, 0, NULL } };
    MP_CHECK(open_with(&o, twice, 3) == MP_E_FORMAT);                 /* twice, ignoring case */
    const fx_file clash[] = { BASE[0], { "mod/a", "x", 1, 0, NULL }, { "mod/A/b", "y", 1, 0, NULL } };
    MP_CHECK(open_with(&o, clash, 3) == MP_E_FORMAT);                 /* file and folder, ignoring case */
    const fx_file twice_exact[] = { BASE[0], BASE[0] };
    MP_CHECK(open_with(&o, twice_exact, 2) == MP_E_FORMAT);
    const fx_file badhash[] = { BASE[0], { "mod/x", "x", 1, 0, "ABC" } };
    MP_CHECK(open_with(&o, badhash, 2) == MP_E_FORMAT);
    const fx_file upper[] = { BASE[0], { "mod/x", "x", 1, 0, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" } };
    MP_CHECK(open_with(&o, upper, 2) == MP_E_FORMAT);
    const fx_file neg[] = { BASE[0], { "mod/x", "x", 1, -1, NULL } };
    MP_CHECK(open_with(&o, neg, 2) == MP_E_FORMAT);
    const fx_file huge[] = { BASE[0], { "mod/x", "x", 1, (long)MP_MAX_UPDATE_BUNDLE_BYTES + 1, NULL } };
    MP_CHECK(open_with(&o, huge, 2) == MP_E_FORMAT);
    const fx_file big_mm[] = { { "mod/manifest.json", "x", 1, 70000, NULL } };
    MP_CHECK(open_with(&o, big_mm, 1) == MP_E_FORMAT);                /* the mod manifest is read into memory: 64 KiB at most */
    /* the sum of the sizes is limited too, not only each file */
    const fx_file sum[] = { BASE[0], { "mod/x", "x", 1, 150000000, NULL }, { "mod/y", "y", 1, 150000000, NULL } };
    MP_CHECK(open_with(&o, sum, 3) == MP_E_FORMAT);
    MP_CHECK(open_with(&o, NULL, 0) == MP_E_FORMAT);                  /* no files */
}

static void test_file_count(void)
{
    static fx_file many[501];
    static char names[501][24];
    fx_opts o = { 0 };
    many[0] = BASE[0];
    for (int i = 1; i < 501; i++) {
        sprintf(names[i], "mod/f%d", i);
        many[i] = (fx_file){ names[i], "x", 1, 0, NULL };
    }
    MP_CHECK(open_with(&o, many, 500) == MP_OK && B.file_count == 500);
    MP_CHECK(open_with(&o, many, 501) == MP_E_LIMIT);
}

static void test_momi(void)
{
    static const struct { const char *url, *file; int ok; } C[] = {
        { "https://github.com/x/MOMI.exe", "MOMI.exe", 1 },
        { "http://github.com/x/MOMI.exe", "MOMI.exe", 0 },
        { "https://evil.example/MOMI.exe", "MOMI.exe", 0 },
        { "https://github.com.evil.example/MOMI.exe", "MOMI.exe", 0 },
        { "https://github.com/x/MOMI.exe", "..\\\\MOMI.exe", 0 },   /* JSON text ..\\MOMI.exe: one backslash */
        { "https://github.com/x/MOMI.exe", ".hidden", 0 },
        { "https://github.com/x/MOMI.exe", "a/b.exe", 0 },
        { "https://github.com/x/MOMI.exe", "", 0 },
    };
    for (size_t i = 0; i < sizeof C / sizeof *C; i++) {
        fx_opts o = { .momi_url = C[i].url, .momi_file = C[i].file };
        size_t n = build(&o, BASE, 3);
        MP_CHECK(n > 0);
        MP_CHECK((mp_bundle_open(&B, BUF, n, PUB) == MP_OK) == (C[i].ok != 0));
    }
    char url[400] = "https://github.com/";
    memset(url + 19, 'a', 281);
    url[300] = 0;
    fx_opts o300 = { .momi_url = url };
    MP_CHECK(open_with(&o300, BASE, 3) == MP_OK);
    url[300] = 'a';
    url[301] = 0;
    fx_opts o301 = { .momi_url = url };
    MP_CHECK(open_with(&o301, BASE, 3) == MP_E_FORMAT);
}

static void test_mod_manifest(void)
{
    fx_opts o = { 0 };
#define LIT(s) s, sizeof(s) - 1
    const fx_file wrong_name[] = { { "mod/manifest.json", LIT("{\"name\":\"Other\",\"version\":\"1.0\"}"), 0, NULL } };
    MP_CHECK(open_then_scan(BUF, build(&o, wrong_name, 1)) == MP_E_FORMAT && strstr(B.why, "Multiplayer") != NULL);
    fx_opts v2 = { .version = "2.0" };
    MP_CHECK(open_then_scan(BUF, build(&v2, BASE, 3)) == MP_E_FORMAT && strstr(B.why, "Multiplayer") != NULL);
    const fx_file junk[] = { { "mod/manifest.json", "not json", 8, 0, NULL } };
    MP_CHECK(open_then_scan(BUF, build(&o, junk, 1)) == MP_E_FORMAT && strstr(B.why, "unreadable") != NULL);
    const fx_file notobj[] = { { "mod/manifest.json", "[1]", 3, 0, NULL } };
    MP_CHECK(open_then_scan(BUF, build(&o, notobj, 1)) == MP_E_FORMAT);
    const fx_file esc[] = { { "mod/manifest.json", LIT("{\"name\":\"Multi\\u0070layer\",\"version\":\"1.0\"}"), 0, NULL } };
    MP_CHECK(open_then_scan(BUF, build(&o, esc, 1)) == MP_OK);   /* an escape is what it stands for */
}

/* the budget bounds the work of one call; the result is the same however it is cut */
static void test_budget(void)
{
    fx_opts o = { 0 };
    static uint8_t big[100000];
    for (size_t i = 0; i < sizeof big; i++)
        big[i] = (uint8_t)(i * 31 + 7);
    const fx_file f[] = { BASE[0], { "mod/big.bin", big, sizeof big, 0, NULL }, BASE[2] };
    size_t n = build(&o, f, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    static mem m;
    memcpy(m.data, BUF, n);
    m.len = n;
    unsigned calls = 0;
    int r;
    while ((r = mp_bundle_scan(&B, rd_mem, &m, NULL, 4096)) == MP_E_AGAIN)
        calls++;
    MP_CHECK(r == MP_OK && calls >= 100000 / 4096 && calls < 40);
    char a[65], b2[65];
    mp_bundle_id_hex(&B, a);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(scan_all(BUF, n, NULL, 1) == MP_OK);   /* one byte per call, a bundle of 100 KB: slow but the same */
    mp_bundle_id_hex(&B, b2);
    MP_CHECK(strcmp(a, b2) == 0);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, NULL, 0) == MP_E_AGAIN);   /* no budget: no progress, no harm */
}

/* a changed byte in the data: refused when its file ends, the sink is told and keeps nothing as complete */
static void test_sink(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    BUF[B.data_offset + sizeof FX_MOD_MANIFEST - 1 + 3] ^= 0x20;   /* inside mod/gml/a.gml */
    rec r = { 0 };
    mp_bundle_sink sink = { s_open, s_write, s_close, &r };
    MP_CHECK(scan_all(BUF, n, &sink, 1u << 20) == MP_E_FORMAT);
    MP_CHECK(r.opens == 2 && r.closes_ok == 1 && r.closes_bad == 1 && r.err[0] == 0);   /* the bad file never closed as good */
    MP_CHECK(strstr(B.why, "hash") != NULL && B.fail_file == 1);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, NULL, &sink, 10) == MP_E_STATE);                   /* a failed scan stays failed */

    /* a write error stops the scan, inside the file, close(0) once, nothing after */
    n = build(&o, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    rec w = { .fail_write_at = 2 };
    mp_bundle_sink ws = { s_open, s_write, s_close, &w };
    MP_CHECK(scan_all(BUF, n, &ws, 8) == MP_E_IO);
    MP_CHECK(w.closes_bad == 1 && w.closes_ok == 0 && w.opens == 1 && strstr(B.why, "written") != NULL);

    /* fsync of a finished file failing: the file counts as failed, no second close */
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    rec c = { .fail_close = 1 };
    mp_bundle_sink cs = { s_open, s_write, s_close, &c };
    MP_CHECK(scan_all(BUF, n, &cs, 1u << 20) == MP_E_IO);
    MP_CHECK(c.closes_ok == 1 && c.closes_bad == 0 && c.opens == 1);

    /* a sink that skips a file: still hashed and still refused when it is wrong, never written */
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    rec s = { .skip_all = 1 };
    mp_bundle_sink ss = { s_open, s_write, s_close, &s };
    MP_CHECK(scan_all(BUF, n, &ss, 1u << 20) == MP_OK);
    MP_CHECK(s.opens == 3 && s.writes == 0 && s.closes_ok == 0 && s.closes_bad == 0);
    BUF[n - 1] ^= 1;
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(scan_all(BUF, n, &ss, 1u << 20) == MP_E_FORMAT);

    mp_bundle_sink broken = { s_open, NULL, s_close, &s };
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, NULL, &broken, 10) == MP_E_ARG);
}

/* the reader failing mid-file: the sink is told */
static int rd_fail_after;
static int rd_flaky(void *ctx, uint64_t off, void *buf, size_t len)
{
    if (rd_fail_after-- <= 0)
        return MP_E_IO;
    return rd_mem(ctx, off, buf, len);
}

static void test_reader_error(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    static mem m;
    memcpy(m.data, BUF, n);
    m.len = n;
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    rec r = { 0 };
    mp_bundle_sink sink = { s_open, s_write, s_close, &r };
    rd_fail_after = 1;
    MP_CHECK(mp_bundle_scan(&B, rd_flaky, &m, &sink, 1u << 20) == MP_E_IO);
    MP_CHECK(r.closes_bad == 1 && r.closes_ok == 1);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, &sink, 1u << 20) == MP_E_STATE);
}

/* zero-length files and a bundle of nothing but the mod manifest */
static void test_zero_length(void)
{
    fx_opts o = { 0 };
    const fx_file f[] = { BASE[0], { "mod/empty.txt", "", 0, 0, NULL }, { "mod/gml/also-empty", "", 0, 0, NULL } };
    size_t n = build(&o, f, 3);
    rec r = { 0 };
    mp_bundle_sink sink = { s_open, s_write, s_close, &r };
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_OK);
    MP_CHECK(scan_all(BUF, n, &sink, 1u << 20) == MP_OK);
    MP_CHECK(r.opens == 3 && r.closes_ok == 3);
}

/* L1: a bundle that was not accepted has no files: a scan of it ends in a state error and never reaches a sink */
static void test_scan_after_failed_open(void)
{
    fx_opts o = { 0 };
    size_t n = build(&o, BASE, 3);
    static mem m;
    memcpy(m.data, BUF, n);
    m.len = n;
    rec r = { 0 };
    mp_bundle_sink sink = { s_open, s_write, s_close, &r };
    MP_CHECK(mp_bundle_open(&B, BUF, n, OTHER_PUB) == MP_E_AUTH);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, &sink, 1u << 20) == MP_E_STATE);
    fx_opts v = { .version = "" };
    n = build(&v, BASE, 3);
    MP_CHECK(mp_bundle_open(&B, BUF, n, PUB) == MP_E_FORMAT);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, &sink, 1u << 20) == MP_E_STATE);
    MP_CHECK(r.opens == 0 && r.writes == 0 && r.closes_ok == 0 && r.closes_bad == 0);
}

/* the length limit is on the whole file, header included: it is what the receiver is told to expect and to stop at */
static void test_total_length(void)
{
    fx_opts o = { 0 };
    long mm = (long)sizeof FX_MOD_MANIFEST - 1, first_ok = -1;
    long limit = (long)MP_MAX_UPDATE_BUNDLE_BYTES;
    for (long claim = limit - mm - 1; claim > limit - mm - 5000; claim--) {
        fx_file f[] = { BASE[0], { "mod/x", NULL, 0, claim, NULL } };
        size_t n = build(&o, f, 2);
        MP_CHECK(n > 0);
        if (mp_bundle_open(&B, BUF, n, PUB) == MP_OK) {
            first_ok = claim;
            break;
        }
    }
    MP_CHECK(first_ok > 0);
    MP_CHECK(B.total_length == MP_MAX_UPDATE_BUNDLE_BYTES);   /* the biggest one that fits is exactly the limit */
    fx_file f[] = { BASE[0], { "mod/x", NULL, 0, first_ok + 1, NULL } };
    MP_CHECK(open_with(&o, f, 2) == MP_E_FORMAT && strstr(B.why, "too big") != NULL);
    fx_file g[] = { BASE[0], { "mod/x", NULL, 0, limit - mm - 1, NULL } };   /* the files alone fit; with the header it is over */
    MP_CHECK(open_with(&o, g, 2) == MP_E_FORMAT && strstr(B.why, "too big") != NULL);
}

/* staged-<seq> folders are parsed with 18 digits: a seq of 19 digits is refused at the door */
static void test_seq_limit(void)
{
    fx_opts a = { .seq = 999999999999999999ll };
    MP_CHECK(open_with(&a, BASE, 3) == MP_OK && B.seq == 999999999999999999ll);
    fx_opts b = { .seq = 1000000000000000000ll };
    MP_CHECK(open_with(&b, BASE, 3) == MP_E_FORMAT && strstr(B.why, "seq") != NULL);
    fx_opts c = { .seq = 9223372036854775807ll };
    MP_CHECK(open_with(&c, BASE, 3) == MP_E_FORMAT);
}

/* the channel is signed in the manifest (U-1): stable or beta; a bundle without the field is a stable one */
static void test_channel(void)
{
    fx_opts none = { 0 };
    MP_CHECK(open_with(&none, BASE, 3) == MP_OK && strcmp(B.channel, "stable") == 0);
    fx_opts beta = { .channel = "beta" };
    MP_CHECK(open_with(&beta, BASE, 3) == MP_OK && strcmp(B.channel, "beta") == 0);
    fx_opts stable = { .channel = "stable" };
    MP_CHECK(open_with(&stable, BASE, 3) == MP_OK && strcmp(B.channel, "stable") == 0);
    fx_opts other[] = { { .channel = "Beta" }, { .channel = "" }, { .channel = "nightly" }, { .channel = "betabetabeta" } };
    for (size_t i = 0; i < sizeof other / sizeof *other; i++)
        MP_CHECK(open_with(&other[i], BASE, 3) == MP_E_FORMAT && strstr(B.why, "channel") != NULL);
}

int main(void)
{
    uint8_t seed[32];
    memset(seed, 0x42, 32);
    crypto_ed25519_key_pair(SECRET, PUB, seed);
    fx_key(9, SECRET, OTHER_PUB);
    test_valid();
    test_relay_format_refused();
    test_keys();
    test_every_byte();
    test_lengths();
    test_not_a_bundle();
    test_paths();
    test_manifest_rules();
    test_file_count();
    test_momi();
    test_mod_manifest();
    test_budget();
    test_sink();
    test_reader_error();
    test_zero_length();
    test_scan_after_failed_open();
    test_total_length();
    test_seq_limit();
    test_channel();
    return mp_test_done("test_bundle");
}
