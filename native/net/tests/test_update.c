/* update.c: the two sides of the update exchange on a stub of the session (clock, link, free space, busy and bound flags).
 * A host node offers a bundle from its offer/ folder, a guest node fetches it; a scripted partner replaces the host where a
 * test needs a bundle or a message no honest host would send. The ported cases are those of UpdateTransferTests.cs; the
 * rest cover what the native side adds (single-pass check and unpacking, durable staging, bounded work per tick).
 * Invariant checked in every failure case: nothing is staged and nothing is visible outside staged-<seq>.tmp from a bundle
 * that was not verified whole. */
#define _GNU_SOURCE
#include "mp_test.h"
#include "bundle_fixture.h"
#include "../update.h"
#include "../update_int.h"
#include "../mp_err.h"
#include <stdlib.h>
#ifdef _WIN32
#include "t_os.h"   /* private folder; folder permissions are not tried on Windows (chmod cases skip) */
#define geteuid() 0
#define strstr(h, n) ((char *)t_strstr((h), (n)))   /* the freestanding libc has no strstr */
#define chmod(path, mode) 0
#else
#include <sys/stat.h>
#include <unistd.h>
#endif

#define QMAX 400u
typedef struct pkt { uint8_t d[1200]; size_t n; } pkt;

typedef struct node {
    mp_update *u;
    char dir[300], status[300];
    int bound, busy, fail_send, no_free;
    uint64_t free_bytes;
    pkt out[QMAX];
    unsigned nout;
    struct node *peer;
    int gets, offers, gones, chunks_sent, chunks_dropped_full;
    mp_msg last_get, last_offer;
    uint64_t first_get_at;
} node;

static uint64_t NOW, MONO_STEP;   /* MONO_STEP: every read of the clock by the code under test moves it on (a slow disk) */
static char ROOT[200];
static uint8_t PUB[32];
static node H, G;
static mp_update HU, GU;
static uint8_t SMALLB[8000];
static size_t SMALLN;
static uint8_t OKB[400000], OKB2[400000], BADSIG[400000], TAMPER[400000], RELAYB[400000], SCRATCH[400000];
static size_t OKN, OKN2, BADSIGN, TAMPERN, RELAYN;
static char OKID[65], OKID2[65];
static uint8_t BIGDATA[60000];

static int n_send(void *c, const uint8_t *p, size_t len)
{
    node *n = c;
    if (n->fail_send || n->nout >= QMAX || len > sizeof n->out[0].d)
        return MP_E_IO;
    memcpy(n->out[n->nout].d, p, len);
    n->out[n->nout++].n = len;
    if (p[0] == MP_PKT_JSON) {
        mp_msg m;
        if (mp_msg_parse(p + 1, len - 1, &m) == MP_OK) {
            if (m.kind == MP_MSG_UPD_GET) {
                n->gets++;
                n->last_get = m;
                if (!n->first_get_at)
                    n->first_get_at = NOW;
            } else if (m.kind == MP_MSG_UPD_OFFER) {
                n->offers++;
                n->last_offer = m;
            } else if (m.kind == MP_MSG_UPD_GONE)
                n->gones++;
        }
    } else if (p[0] == MP_PKT_UPDATE)
        n->chunks_sent++;
    return MP_OK;
}
static int n_bound(void *c) { return ((node *)c)->bound; }
static int n_busy(void *c) { return ((node *)c)->busy; }
static uint64_t n_mono(void *c) { (void)c; NOW += MONO_STEP; return NOW; }
static int n_free(void *c, const char *path, uint64_t *out)
{
    (void)path;
    *out = ((node *)c)->free_bytes;
    return MP_OK;
}

static void idhex(const uint8_t *b, size_t n, char out[65])
{
    uint8_t h[32];
    mp_sha256(h, b, n);
    fx_hex(out, h, 32);
}

#ifdef _WIN32
static int exists(const char *p) { return t_exists(p); }
#else
static int exists(const char *p) { return access(p, F_OK) == 0; }
#endif
static char PP[PLAT_PATH_MAX + 64];
static const char *under(const node *n, const char *rel) { snprintf(PP, sizeof PP, "%s/%s", n->dir, rel); return PP; }
static long read_all(const char *p, char *buf, size_t cap)
{
    long r = plat_file_read(p, buf, cap - 1);
    if (r >= 0)
        buf[r] = 0;
    return r;
}
static void count_cb(void *c, const char *name)
{
    const char *pre = ((const char *const *)c)[0];
    int *n = (int *)((void *const *)c)[1];
    if (strncmp(name, pre, strlen(pre)) == 0)
        (*n)++;
}
static int count_prefix(const char *dir, const char *prefix)
{
    int n = 0;
    void *ctx[2] = { (void *)prefix, &n };
    (void)plat_fs_list(dir, count_cb, ctx);
    return n;
}
static void make_env(node *n, mp_update *u, mp_update_env *e)
{
    *e = (mp_update_env){ .dir = n->dir, .status_path = n->status, .pub = PUB, .send = n_send, .bound = n_bound, .busy = n_busy,
                          .mono_ms = n_mono, .free_bytes = n_free, .ctx = n, .log = NULL };
    n->u = u;
}

static int fresh(node *n, mp_update *u, const char *name, const char *side)
{
    n->nout = 0;
    n->bound = 1;
    n->busy = n->fail_send = 0;
    n->free_bytes = 1ull << 40;
    n->gets = n->offers = n->gones = n->chunks_sent = 0;
    n->first_get_at = 0;
    n->peer = NULL;
    if (u->dir[0])
        mp_update_close(u);   /* the last test's session may hold a file open; Windows does not delete such a folder */
    snprintf(n->dir, sizeof n->dir, "%s/%s_%s", ROOT, name, side);
    snprintf(n->status, sizeof n->status, "%s/%s_%s.status.json", ROOT, name, side);
    (void)plat_fs_remove_tree(n->dir);
    (void)plat_file_remove(n->status);
    mp_update_env e;
    make_env(n, u, &e);
    return mp_update_init(u, &e);
}

static void put_str(const char *path, const char *text);
static void put_file(const char *path, const void *d, size_t n) { MP_CHECK(plat_file_write_atomic(path, d, n, 0) == MP_OK); }
static void put_str(const char *path, const char *text) { put_file(path, text, strlen(text)); }
static void set_attempts(const node *n, const char *id, int count)
{
    char t[100];
    snprintf(t, sizeof t, "%s %d\n", id, count);
    put_str(under(n, "attempts.txt"), t);
}
static void place_offer(node *n, const uint8_t *b, size_t len)
{
    MP_CHECK(plat_fs_mkdir(under(n, "offer")) == MP_OK);
    put_file(under(n, "offer/bundle.mmpu"), b, len);
}

static void dispatch(node *to, const pkt *p)
{
    mp_packet k;
    if (mp_codec_decode(p->d, p->n, &k) != MP_OK)
        return;
    if (k.kind == MP_PKT_JSON) {
        mp_msg m;
        if (mp_msg_parse(k.data, k.len, &m) == MP_OK)
            mp_update_on_control(to->u, &m);
    } else if (k.kind == MP_PKT_UPDATE)
        mp_update_on_chunk(to->u, &k);
}

/* moves what a node sent to its peer; returns how many packets moved */
static unsigned pump(node *from)
{
    unsigned n = from->nout, i;
    pkt *copy = malloc(n * sizeof *copy + 1);
    memcpy(copy, from->out, n * sizeof *copy);
    from->nout = 0;
    for (i = 0; i < n && from->peer; i++)
        dispatch(from->peer, &copy[i]);
    free(copy);
    return n;
}

static void step(uint64_t ms)
{
    NOW += ms;
    mp_update_tick(H.u);
    mp_update_tick(G.u);
    for (int i = 0; i < 200 && (pump(&H) | pump(&G)); i++)
        ;
}

static void link_nodes(void) { H.peer = &G; G.peer = &H; }

static void session(node *n)
{
    mp_update_session_start(n->u);
}

/* an honest host's answer, from memory: serve a GET of the guest from a bundle (corrupt: flip this piece's first byte) */
static int served_pieces, corrupt_piece = -1;
static void scripted_serve(node *g, const uint8_t *bundle, size_t n, const char *id)
{
    unsigned count = g->nout;
    pkt *copy = malloc(count * sizeof *copy + 1);
    memcpy(copy, g->out, count * sizeof *copy);
    g->nout = 0;
    for (unsigned i = 0; i < count; i++) {
        mp_packet k;
        mp_msg m;
        if (mp_codec_decode(copy[i].d, copy[i].n, &k) != MP_OK || k.kind != MP_PKT_JSON || mp_msg_parse(k.data, k.len, &m) != MP_OK ||
            m.kind != MP_MSG_UPD_GET)
            continue;
        for (int32_t p = m.from; p < m.from + m.count; p++) {
            size_t off = (size_t)p * 900, len;
            uint8_t data[900], out[1000];
            if (off >= n)
                break;   /* the offer promised more than the bundle has */
            len = n - off < 900 ? n - off : 900;
            memcpy(data, bundle + off, len);
            if (p == corrupt_piece)
                data[0] ^= 0x55;
            int w = mp_codec_enc_update(out, sizeof out, id, p, data, len);
            MP_CHECK(w > 0);
            mp_packet pk;
            MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
            mp_update_on_chunk(g->u, &pk);
            served_pieces++;
        }
    }
    free(copy);
}

static void mk_offer(mp_msg *m, const char *id, int64_t seq, const char *ver, int64_t size)
{
    memset(m, 0, sizeof *m);
    m->kind = MP_MSG_UPD_OFFER;
    snprintf(m->id, sizeof m->id, "%s", id);
    m->seq = seq;
    snprintf(m->version, sizeof m->version, "%s", ver);
    m->size = size;
    m->chunks = (int32_t)((size + 899) / 900);
}
static void feed_offer(node *g, const char *id, int64_t seq, const char *ver, int64_t size)
{
    mp_msg m;
    mk_offer(&m, id, seq, ver, size);
    mp_update_on_control(g->u, &m);
}
static void feed_gone(node *g, const char *id)
{
    mp_msg m = { .kind = MP_MSG_UPD_GONE };
    snprintf(m.id, sizeof m.id, "%s", id);
    mp_update_on_control(g->u, &m);
}
static void feed_get(node *h, const char *id, int32_t from, int32_t count)
{
    mp_msg m = { .kind = MP_MSG_UPD_GET, .from = from, .count = count };
    snprintf(m.id, sizeof m.id, "%s", id);
    mp_update_on_control(h->u, &m);
}

/* guest runs alone against a scripted host until the download is over or the time is up */
static void run_scripted(const uint8_t *bundle, size_t n, const char *id, uint64_t limit_ms)
{
    uint64_t end = NOW + limit_ms;
    do {
        NOW += 100;
        mp_update_tick(G.u);
        scripted_serve(&G, bundle, n, id);
    } while (NOW < end && (mp_update_downloading(G.u) || G.nout));
}

static int status_state(const node *n, const char *want)
{
    char buf[400];
    char key[80];
    snprintf(key, sizeof key, "\"state\":\"%s\"", want);
    return read_all(n->status, buf, sizeof buf) > 0 && strstr(buf, key) != NULL;
}

static int attempts_of(const node *n, const char *id)
{
    char buf[4096], key[80];
    snprintf(key, sizeof key, "%s ", id);
    if (read_all(under(n, "attempts.txt"), buf, sizeof buf) < 0)
        return 0;
    char *p = strstr(buf, key);
    return p ? atoi(p + strlen(key)) : 0;
}

static void only_clean_leftovers(const node *n)
{
    MP_CHECK(count_prefix(n->dir, "staged-") == 0);
    MP_CHECK(!exists(under(n, "staged.json")));
}

/* ------------------------------------------------------------------------------------------------------------------ */

static void build_bundles(void)
{
    for (size_t i = 0; i < sizeof BIGDATA; i++)
        BIGDATA[i] = (uint8_t)(i * 131 + (i >> 8));
    const fx_file f[] = {
        { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
        { "mod/gml/a.gml", BIGDATA, sizeof BIGDATA, 0, NULL },
        { "mod/data/b.txt", "bee", 3, 0, NULL },
        { "net/mpnet.dll", "MZ-net", 6, 0, NULL },
    };
    fx_opts o = { .seq = 5 };
    OKN = fx_build(OKB, sizeof OKB, &o, f, 4);
    idhex(OKB, OKN, OKID);
    fx_opts o2 = { .seq = 6 };
    OKN2 = fx_build(OKB2, sizeof OKB2, &o2, f, 4);
    idhex(OKB2, OKN2, OKID2);
    fx_opts bad = { .seq = 5, .seed_byte = 9 };
    BADSIGN = fx_build(BADSIG, sizeof BADSIG, &bad, f, 4);
    MP_CHECK(OKN > 60000 && OKN2 > 60000 && BADSIGN > 60000);
    memcpy(TAMPER, OKB, OKN);
    TAMPERN = OKN;
    TAMPER[OKN - 100] ^= 0xFF;   /* inside mod/gml/a.gml: the signature holds, the file hash does not */
    const fx_file sm[] = {
        { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
        { "mod/data/b.txt", "bee", 3, 0, NULL },
    };
    SMALLN = fx_build(SMALLB, sizeof SMALLB, &o, sm, 2);   /* a good signed bundle that is complete by the first window */
    MP_CHECK(SMALLN > 0 && SMALLN < 28000);
    const fx_file r[] = {
        { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
        { "relay/Momi" "MpRelay.exe", "MZ-relay", 8, 0, NULL },
    };
    fx_opts ro = { .format = FX_FORMAT_RELAY, .seq = 5 };
    RELAYN = fx_build(RELAYB, sizeof RELAYB, &ro, r, 2);
    MP_CHECK(RELAYN > 0);
}

static void test_init(void)
{
    MP_CHECK(fresh(&G, &GU, "init", "g") == MP_OK && plat_fs_is_dir(G.dir));
    MP_CHECK(mp_update_have_seq(G.u) == 0);
    /* leftovers: unfinished unpacking, a folder nobody refers to, a stray temporary file */
    MP_CHECK(plat_fs_mkdir(under(&G, "staged-9.tmp")) == MP_OK);
    put_file(under(&G, "staged-9.tmp/x"), "x", 1);
    MP_CHECK(plat_fs_mkdir(under(&G, "staged-3")) == MP_OK);
    put_file(under(&G, "staged.json.tmp"), "{", 1);
    put_file(under(&G, "keep.me"), "k", 1);
    mp_update_env e;
    make_env(&G, &GU, &e);
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    MP_CHECK(!exists(under(&G, "staged-9.tmp")) && !exists(under(&G, "staged-3")) && !exists(under(&G, "staged.json.tmp")));
    MP_CHECK(exists(under(&G, "keep.me")) && mp_update_have_seq(G.u) == 0);
    /* a staged bundle with its folder is kept; its folder alone, or the file alone, is not staged */
    MP_CHECK(plat_fs_mkdir(under(&G, "staged-7")) == MP_OK && plat_fs_mkdir(under(&G, "staged-8")) == MP_OK);
    char sj[200];
    snprintf(sj, sizeof sj, "{\"id\":\"%s\",\"seq\":7,\"version\":\"1.0\"}", OKID);
    put_file(under(&G, "staged.json"), sj, strlen(sj));
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    MP_CHECK(mp_update_have_seq(G.u) == 7 && exists(under(&G, "staged-7")) && !exists(under(&G, "staged-8")));
    MP_CHECK(plat_fs_remove_tree(under(&G, "staged-7")) == MP_OK);
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK && mp_update_have_seq(G.u) == 0);   /* file without its folder */
    put_file(under(&G, "staged.json"), "not json", 8);
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK && mp_update_have_seq(G.u) == 0);
    /* installed.json counts for the seq to beat */
    put_str(under(&G, "installed.json"), "{\"seq\":12,\"version\":\"x\"}");
    MP_CHECK(mp_update_have_seq(G.u) == 12);
    /* arguments */
    mp_update_env bad = e;
    bad.dir = NULL;
    MP_CHECK(mp_update_init(&GU, &bad) == MP_E_ARG);
    char longdir[700];
    memset(longdir, 'a', sizeof longdir);
    longdir[sizeof longdir - 1] = 0;
    bad = e;
    bad.dir = longdir;
    MP_CHECK(mp_update_init(&GU, &bad) == MP_E_LIMIT);
#ifdef _WIN32
    longdir[MP_UPDATE_DIR_WIN_MAX + 1] = 0;   /* the Windows file calls of plat_win.c take no "\\?\" prefix: a folder this long is refused up front */
    MP_CHECK(mp_update_init(&GU, &bad) == MP_E_LIMIT);
#endif
    bad = e;
    bad.send = NULL;
    MP_CHECK(mp_update_init(&GU, &bad) == MP_E_ARG);
}

static void check_staged_ok(const node *g, const uint8_t *bundle, size_t n, int64_t seq)
{
    char name[40], buf[2000];
    snprintf(name, sizeof name, "staged-%lld", (long long)seq);
    MP_CHECK(plat_fs_is_dir(under(g, name)));
    snprintf(name, sizeof name, "staged-%lld/mod/gml/a.gml", (long long)seq);
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, under(g, name), PLAT_FS_READ) == MP_OK);
    uint64_t sz = 0;
    MP_CHECK(plat_fs_size(&f, &sz) == MP_OK && sz == sizeof BIGDATA);
    static uint8_t got[sizeof BIGDATA];
    MP_CHECK(plat_fs_pread(&f, 0, got, sizeof got) == MP_OK && memcmp(got, BIGDATA, sizeof got) == 0);
    plat_fs_close(&f);
    snprintf(name, sizeof name, "staged-%lld/mod/data/b.txt", (long long)seq);
    MP_CHECK(read_all(under(g, name), buf, sizeof buf) == 3 && strcmp(buf, "bee") == 0);
    snprintf(name, sizeof name, "staged-%lld/net/mpnet.dll", (long long)seq);
    MP_CHECK(read_all(under(g, name), buf, sizeof buf) == 6 && strcmp(buf, "MZ-net") == 0);
    snprintf(name, sizeof name, "staged-%lld/mod/manifest.json", (long long)seq);
    MP_CHECK(read_all(under(g, name), buf, sizeof buf) == (long)sizeof FX_MOD_MANIFEST - 1);
    /* the signed head is kept for the install step */
    snprintf(name, sizeof name, "staged-%lld/" MP_UPDATE_HEAD_FILE, (long long)seq);
    static uint8_t head[MP_BUNDLE_HEAD_MAX];
    long hl = (long)mp_bundle_head_length(bundle, n);
    long got_head = read_all(under(g, name), (char *)head, sizeof head);
    MP_CHECK(hl > 0 && got_head == hl && memcmp(head, bundle, (size_t)hl) == 0);
    static mp_bundle hb;
    MP_CHECK(mp_bundle_open(&hb, head, (size_t)got_head, PUB) == MP_OK && hb.seq == seq);
    MP_CHECK(read_all(under(g, "staged.json"), buf, sizeof buf) > 0);
    char idh[65];
    idhex(bundle, n, idh);
    MP_CHECK(strstr(buf, idh) != NULL);
    snprintf(name, sizeof name, "\"seq\":%lld", (long long)seq);
    MP_CHECK(strstr(buf, name) != NULL && strstr(buf, "\"format\":2") != NULL && strstr(buf, "\"abi\":1") != NULL);
    MP_CHECK(strstr(buf, "\"net\":true") != NULL && strstr(buf, "\"loader\":false") != NULL && strstr(buf, "\"files\":4") != NULL);
    MP_CHECK(strstr(buf, "\"dry_run\":false") != NULL);
    MP_CHECK(count_prefix(g->dir, "staged-") == 1 && count_prefix(under(g, "incoming"), "") == 0);
    MP_CHECK(status_state(g, "staged"));
}

/* host to guest, both real: the happy path with its timing */
static void test_end_to_end(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "e2e", "h") == MP_OK && fresh(&G, &GU, "e2e", "g") == MP_OK);
    link_nodes();
    place_offer(&H, OKB, OKN);
    uint64_t t0 = NOW;
    session(&H);
    session(&G);
    int ticks_to_offer = 0;
    while (G.u->have_offer == 0 && ticks_to_offer < 100) {
        step(100);
        ticks_to_offer++;
    }
    MP_CHECK(H.offers == 1 && G.u->have_offer && G.u->offer.seq == 5 && strcmp(G.u->offer.id, OKID) == 0);
    MP_CHECK(H.last_offer.size == (int64_t)OKN && H.last_offer.chunks == (int32_t)((OKN + 899) / 900));
    while (NOW - t0 < 14900)
        step(100);
    MP_CHECK(G.gets == 0 && !mp_update_downloading(G.u));              /* the start delay */
    while (NOW - t0 < 60000 && !status_state(&G, "staged"))
        step(100);
    MP_CHECK(G.first_get_at - t0 >= 15000 && G.first_get_at - t0 < 15300);
    MP_CHECK(status_state(&G, "staged") && !mp_update_downloading(G.u) && !G.u->have_offer);
    check_staged_ok(&G, OKB, OKN, 5);
    MP_CHECK(H.chunks_sent == (int)((OKN + 899) / 900) && G.last_get.count >= 1);
    MP_CHECK(mp_update_have_seq(G.u) == 5);
    /* nothing more happens, and mp_update.json is not written again */
    plat_stamp a, b;
    MP_CHECK(plat_file_stamp(G.status, &a) == MP_OK);
    int gets = G.gets;
    for (int i = 0; i < 300; i++)
        step(100);
    MP_CHECK(plat_file_stamp(G.status, &b) == MP_OK && a.mtime_ns == b.mtime_ns && a.id == b.id);
    MP_CHECK(G.gets == gets && H.offers == 1 && H.gones == 0);
    /* the host offers it again when asked to (a new session), the guest ignores it: not newer than staged */
    session(&H);
    session(&G);
    for (int i = 0; i < 400; i++)
        step(100);
    MP_CHECK(H.offers == 2 && G.gets == gets && !mp_update_downloading(G.u));
    /* a newer bundle replaces the staged one */
    place_offer(&H, OKB2, OKN2);
    for (int i = 0; i < 1200 && !(H.u->sent_id[0] && strcmp(H.u->sent_id, OKID2) == 0); i++)
        step(100);
    MP_CHECK(H.gones == 1 && H.offers == 3);
    for (int i = 0; i < 1200 && G.u->staged_seq != 6; i++)
        step(100);
    MP_CHECK(G.u->staged_seq == 6 && plat_fs_is_dir(under(&G, "staged-6")) && !exists(under(&G, "staged-5")));
    MP_CHECK(count_prefix(G.dir, "staged-") == 1);
}

static void test_offer_rules(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "rules", "g") == MP_OK);
    session(&G);
    /* no key: ignored */
    mp_update_env e;
    make_env(&G, &GU, &e);
    e.pub = NULL;
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    make_env(&G, &GU, &e);
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    session(&G);
    /* not newer than what is installed */
    put_str(under(&G, "installed.json"), "{\"seq\":5}");
    feed_offer(&G, OKID, 5, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    feed_offer(&G, OKID, 4, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    feed_offer(&G, OKID, 6, "1.0", 70000);
    MP_CHECK(G.u->have_offer && G.u->offer.seq == 6);
    /* the same bundle again changes nothing; a newer one replaces it */
    feed_offer(&G, OKID, 6, "1.0", 70000);
    MP_CHECK(G.u->have_offer && G.u->offer.seq == 6);
    /* attempts */
    set_attempts(&G, OKID2, 3);
    session(&G);
    feed_offer(&G, OKID2, 7, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    set_attempts(&G, OKID2, 2);
    feed_offer(&G, OKID2, 7, "1.0", 70000);
    MP_CHECK(G.u->have_offer);
    /* gone: the offer is dropped */
    feed_gone(&G, OKID2);
    MP_CHECK(!G.u->have_offer);
    feed_gone(&G, OKID);   /* another id: nothing */
    /* other kinds are not for this code */
    mp_msg m = { .kind = MP_MSG_SNAP_REQ };
    mp_update_on_control(G.u, &m);
    m.kind = MP_MSG_NONE;
    mp_update_on_control(G.u, &m);
}

static void test_downgrade_vs_staged(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "stagedrule", "g") == MP_OK);
    MP_CHECK(plat_fs_mkdir(under(&G, "staged-7")) == MP_OK);
    char sj[200];
    snprintf(sj, sizeof sj, "{\"id\":\"%s\",\"seq\":7,\"version\":\"1.0\"}", OKID);
    put_file(under(&G, "staged.json"), sj, strlen(sj));
    mp_update_env e;
    make_env(&G, &GU, &e);
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    session(&G);
    feed_offer(&G, OKID2, 7, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    feed_offer(&G, OKID2, 6, "1.0", 70000);
    MP_CHECK(!G.u->have_offer);
    feed_offer(&G, OKID2, 8, "1.0", 70000);
    MP_CHECK(G.u->have_offer);
}

/* the bundles a bad host could send: each one ends with nothing staged and the right number of tries used */
static void bad_case(const char *name, const uint8_t *bundle, size_t n, const char *claim_id, int64_t claim_seq, int64_t claim_size,
                     const char *claim_ver, int want_attempts, int max_pieces)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, name, "g") == MP_OK);
    session(&G);
    char id[65];
    if (claim_id)
        snprintf(id, sizeof id, "%s", claim_id);
    else
        idhex(bundle, n, id);
    served_pieces = 0;
    feed_offer(&G, id, claim_seq, claim_ver, claim_size ? claim_size : (int64_t)n);
    NOW += 16000;
    run_scripted(bundle, n, id, 120000);
    if (!(want_attempts >= 0)) {
        MP_CHECK(0);
        return;
    }
    MP_CHECK(!mp_update_downloading(G.u));
    only_clean_leftovers(&G);
    if (attempts_of(&G, id) != want_attempts)
        fprintf(stderr, "bad_case %s: %d tries, wanted %d\n", name, attempts_of(&G, id), want_attempts);
    MP_CHECK(attempts_of(&G, id) == want_attempts);
    MP_CHECK(count_prefix(under(&G, "incoming"), "") == 0);
    if (max_pieces)
        MP_CHECK(served_pieces <= max_pieces);
    MP_CHECK(!status_state(&G, "staged"));
}

static void test_bad_bundles(void)
{
    /* Only a failure of a file that hashes to the id it was offered under is written to attempts.txt (the id is the
     * partner's word until then): a tampered file with its own id is one, everything else is not. */
    bad_case("tamper", TAMPER, TAMPERN, NULL, 5, 0, "1.0", 1, 0);                    /* a file whose hash does not hold */
    bad_case("wrongid", OKB, OKN, OKID2, 5, 0, "1.0", 0, 0);                         /* a good bundle under another id */
    bad_case("badsig", BADSIG, BADSIGN, NULL, 5, 0, "1.0", 0, 32);                   /* refused after the first window */
    bad_case("seqlie", OKB, OKN, NULL, 9, 0, "1.0", 0, 32);                          /* the offer promised another seq */
    bad_case("verlie", OKB, OKN, NULL, 5, 0, "2.0", 0, 32);                          /* ... another version */
    bad_case("sizelie", OKB, OKN, NULL, 5, (int64_t)OKN + 900, "1.0", 0, 0);         /* ... another size */
    bad_case("relayfmt", RELAYB, RELAYN, NULL, 5, 0, "1.0", 0, 32);                  /* the relay format is refused: the header is the offer's word too, the session counts it */
    /* a piece corrupted in transit: the whole-file hash and the file hashes catch it; the file is not the bundle its id names */
    corrupt_piece = 20;
    bad_case("flip", OKB, OKN, OKID, 5, 0, "1.0", 0, 0);
    corrupt_piece = -1;
    /* three failures of a bundle tied to its id: the fourth offer is not taken */
    char tid[65];
    idhex(TAMPER, TAMPERN, tid);
    bad_case("tamper3", TAMPER, TAMPERN, NULL, 5, 0, "1.0", 1, 0);
    set_attempts(&G, tid, 2);
    session(&G);
    feed_offer(&G, tid, 5, "1.0", (int64_t)TAMPERN);
    NOW += 16000;
    run_scripted(TAMPER, TAMPERN, tid, 120000);
    MP_CHECK(attempts_of(&G, tid) == 3);
    session(&G);
    feed_offer(&G, tid, 5, "1.0", (int64_t)TAMPERN);
    MP_CHECK(!G.u->have_offer);
}

/* A true file under its true id with a lying offer (seq, version, size) must not burn the id, whether the file is complete at the
 * first look (a small bundle, or a part left by a dropped link) or not. */
static void test_header_lie_not_bound(void)
{
    char sid[65];
    idhex(SMALLB, SMALLN, sid);
    bad_case("smallseq", SMALLB, SMALLN, NULL, 9, 0, "1.0", 0, 0);
    bad_case("smallver", SMALLB, SMALLN, NULL, 5, 0, "2.0", 0, 0);
    MP_CHECK(G.u->refusals == 1);
    /* three lies in one session, then the honest offer in the next session is still taken */
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "smalllies", "g") == MP_OK);
    session(&G);
    for (int i = 0; i < (int)MP_MAX_UPDATE_ATTEMPTS; i++) {
        feed_offer(&G, sid, 9, "1.0", (int64_t)SMALLN);
        NOW += 16000;
        run_scripted(SMALLB, SMALLN, sid, 120000);
    }
    MP_CHECK(attempts_of(&G, sid) == 0 && !exists(under(&G, "attempts.txt")));
    session(&G);
    feed_offer(&G, sid, 5, "1.0", (int64_t)SMALLN);
    MP_CHECK(G.u->have_offer);
    /* a whole part file kept from before (resume) with a lying offer: the same */
    for (int round = 0; round < (int)MP_MAX_UPDATE_ATTEMPTS; round++) {
        NOW = 100000;
        MP_CHECK(fresh(&G, &GU, "partlie", "g") == MP_OK);
        char part[PLAT_PATH_MAX];
        (void)plat_fs_mkdir(under(&G, "incoming"));   // may exist already
        snprintf(part, sizeof part, "%s/%s.part", under(&G, "incoming"), OKID);
        put_file(part, OKB, OKN);
        session(&G);
        feed_offer(&G, OKID, 9, "1.0", (int64_t)OKN);
        NOW += 16000;
        run_scripted(OKB, OKN, OKID, 120000);
        MP_CHECK(!mp_update_downloading(G.u) && attempts_of(&G, OKID) == 0 && G.u->refusals == 1);
    }
}

/* A failure that is being checked against its id keeps counting for the session when the partner cuts it short (gone, or a
 * newer offer): otherwise a manipulated bundle could be fed again and again without ever reaching the limit. */
static void test_idcheck_interrupted(void)
{
    for (int by_gone = 0; by_gone < 2; by_gone++) {
        NOW = 100000;
        MP_CHECK(fresh(&G, &GU, by_gone ? "idgone" : "idnewer", "g") == MP_OK);
        session(&G);
        feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
        NOW += 16000;
        for (int i = 0; i < 4000 && !G.u->ext.idcheck; i++) {
            NOW += 100;
            mp_update_tick(G.u);
            scripted_serve(&G, TAMPER, TAMPERN, OKID);
        }
        MP_CHECK(G.u->ext.idcheck);
        if (by_gone)
            feed_gone(&G, OKID);
        else
            feed_offer(&G, OKID2, 6, "1.0", (int64_t)OKN2);
        MP_CHECK(G.u->refusals == 1 && attempts_of(&G, OKID) == 0);
    }
}

/* A partner cannot use a real bundle's id to lock that bundle out: it offers the id and sends something else. */
static void test_counter_poison(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "poison", "g") == MP_OK);
    session(&G);
    NOW += 16000;
    for (int round = 0; round < (int)MP_MAX_UPDATE_ATTEMPTS; round++) {
        feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
        MP_CHECK(G.u->have_offer);
        run_scripted(TAMPER, TAMPERN, OKID, 120000);   /* the right id, a tampered file */
        MP_CHECK(!mp_update_downloading(G.u) && G.u->staged_seq == 0);
    }
    MP_CHECK(attempts_of(&G, OKID) == 0 && !exists(under(&G, "attempts.txt")));
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);      /* the session has had enough of this partner */
    MP_CHECK(!G.u->have_offer);
    /* the real bundle comes in the next session and is taken */
    session(&G);
    NOW += 16000;
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    MP_CHECK(G.u->have_offer);
    run_scripted(OKB, OKN, OKID, 120000);
    MP_CHECK(G.u->staged_seq == 5 && status_state(&G, "staged"));
    /* the same with a wrong signature and with a wrong promise: no count either */
    MP_CHECK(fresh(&G, &GU, "poison2", "g") == MP_OK);
    session(&G);
    NOW += 16000;
    feed_offer(&G, OKID, 5, "1.0", (int64_t)BADSIGN);
    run_scripted(BADSIG, BADSIGN, OKID, 120000);
    feed_offer(&G, OKID, 9, "1.0", (int64_t)OKN);
    run_scripted(OKB, OKN, OKID, 120000);
    MP_CHECK(attempts_of(&G, OKID) == 0 && G.u->staged_seq == 0);
}

static void test_mod_manifest_mismatch(void)
{
    static const char OTHER_MANIFEST[] = "{\"name\":\"Other\",\"version\":\"1.0\"}";
    /* a signed bundle whose mod/manifest.json names another mod: everything is unpacked in .tmp, then thrown away */
    static uint8_t b[100000];
    const fx_file f[] = {
        { "mod/manifest.json", OTHER_MANIFEST, sizeof OTHER_MANIFEST - 1, 0, NULL },
        { "mod/a", "a", 1, 0, NULL },
    };
    fx_opts o = { .seq = 5 };
    size_t n = fx_build(b, sizeof b, &o, f, 2);
    bad_case("modmf", b, n, NULL, 5, 0, "1.0", 1, 0);
}

static void test_pieces(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "pieces", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    mp_packet pk;
    uint8_t out[1000];
    int w = mp_codec_enc_update(out, sizeof out, OKID, 0, OKB, 900);
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);                  /* nobody asked: dropped */
    MP_CHECK(!mp_update_downloading(G.u));
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u) && G.gets == 1 && G.last_get.from == 0 && G.last_get.count == 32);
    char part[300];
    snprintf(part, sizeof part, "%s/incoming/%s.part", G.dir, OKID);
    plat_stamp st;
    /* wrong index, wrong size, wrong id: dropped, nothing written */
    w = mp_codec_enc_update(out, sizeof out, OKID, 1, OKB + 900, 900);
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);
    w = mp_codec_enc_update(out, sizeof out, OKID, 0, OKB, 899);
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);
    w = mp_codec_enc_update(out, sizeof out, OKID2, 0, OKB, 900);
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);
    w = mp_codec_enc_update(out, sizeof out, OKID, 40, OKB, 900);   /* beyond the window */
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);
    MP_CHECK(plat_file_stamp(part, &st) == MP_OK && st.size == 0);
    w = mp_codec_enc_update(out, sizeof out, OKID, 0, OKB, 900);
    MP_CHECK(mp_codec_decode(out, (size_t)w, &pk) == MP_OK);
    mp_update_on_chunk(G.u, &pk);
    MP_CHECK(plat_file_stamp(part, &st) == MP_OK && st.size == 900);
    /* the same piece twice: the second one is not next any more */
    mp_update_on_chunk(G.u, &pk);
    MP_CHECK(plat_file_stamp(part, &st) == MP_OK && st.size == 900);
    /* no answer: asks again after 20 s, for the piece it needs */
    int gets = G.gets;
    NOW += 19900;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == gets);
    NOW += 200;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == gets + 1 && G.last_get.from == 1);
    /* the last piece has the rest of the file only: a full one at the end is the wrong size */
    mp_update_close(G.u);
    MP_CHECK(!mp_update_downloading(G.u) && exists(part));
}

static void test_resume(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "resume", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == 1);
    scripted_serve(&G, OKB, OKN, OKID);   /* the first window */
    MP_CHECK(served_pieces >= 32);
    plat_stamp st;
    char part[300];
    snprintf(part, sizeof part, "%s/incoming/%s.part", G.dir, OKID);
    MP_CHECK(plat_file_stamp(part, &st) == MP_OK && st.size == 32 * 900);
    mp_update_close(G.u);
    /* a torn piece at the end of the file is cut off */
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, part, PLAT_FS_RW) == MP_OK && plat_fs_pwrite(&f, 32 * 900, "xxxxx", 5) == MP_OK);
    plat_fs_close(&f);
    /* a stranger in incoming/ goes, the part stays */
    put_file(under(&G, "incoming/other.part"), "zz", 2);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    G.nout = 0;
    G.gets = 0;
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == 1 && G.last_get.from == 32 && !exists(under(&G, "incoming/other.part")));
    MP_CHECK(plat_file_stamp(part, &st) == MP_OK && st.size == 32 * 900);
    run_scripted(OKB, OKN, OKID, 60000);
    check_staged_ok(&G, OKB, OKN, 5);

    /* a part of exactly the offered size is complete: no request, straight to the check */
    MP_CHECK(fresh(&G, &GU, "resume2", "g") == MP_OK);
    MP_CHECK(plat_fs_mkdir(under(&G, "incoming")) == MP_OK);
    snprintf(part, sizeof part, "%s/incoming/%s.part", G.dir, OKID);
    put_file(part, OKB, OKN);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    for (int i = 0; i < 40 && !status_state(&G, "staged"); i++) {
        mp_update_tick(G.u);
        NOW += 100;
    }
    MP_CHECK(G.gets == 0);
    check_staged_ok(&G, OKB, OKN, 5);

    /* a longer part is not ours to trust: starts over */
    MP_CHECK(fresh(&G, &GU, "resume3", "g") == MP_OK);
    MP_CHECK(plat_fs_mkdir(under(&G, "incoming")) == MP_OK);
    snprintf(part, sizeof part, "%s/incoming/%s.part", G.dir, OKID);
    memcpy(SCRATCH, OKB, OKN);
    memset(SCRATCH + OKN, 7, 50);
    put_file(part, SCRATCH, OKN + 50);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == 1 && G.last_get.from == 0);
}

static void test_newer_offer_and_gone(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "newer", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    mp_update_tick(G.u);
    scripted_serve(&G, OKB, OKN, OKID);
    MP_CHECK(mp_update_downloading(G.u));
    /* an older or equal offer does not disturb it */
    feed_offer(&G, OKID2, 5, "1.0", (int64_t)OKN2);
    MP_CHECK(mp_update_downloading(G.u) && strcmp(G.u->dl.id, OKID) == 0);
    /* a newer one replaces it; the old part goes, no try is counted */
    feed_offer(&G, OKID2, 6, "1.0", (int64_t)OKN2);
    MP_CHECK(!mp_update_downloading(G.u) && G.u->have_offer && G.u->offer.seq == 6);
    MP_CHECK(attempts_of(&G, OKID) == 0 && count_prefix(under(&G, "incoming"), "") == 0);
    /* gone: ends the download of that id, not counted */
    NOW += 100;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u));
    feed_gone(&G, OKID);   /* another id */
    MP_CHECK(mp_update_downloading(G.u));
    feed_gone(&G, OKID2);
    MP_CHECK(!mp_update_downloading(G.u) && !G.u->have_offer && attempts_of(&G, OKID2) == 0);
}

static void test_gates(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "gates", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    G.busy = 1;
    mp_update_tick(G.u);
    MP_CHECK(!mp_update_downloading(G.u));              /* a snapshot is on its way */
    G.busy = 0;
    G.bound = 0;
    mp_update_tick(G.u);
    MP_CHECK(!mp_update_downloading(G.u));
    G.bound = 1;
    G.fail_send = 1;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u) && G.gets == 0 && !G.u->dl.awaiting);   /* not sent: not waiting for an answer */
    G.fail_send = 0;
    NOW += 100;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == 1 && G.u->dl.awaiting);
    /* a window is asked for at most every 100 ms */
    scripted_serve(&G, OKB, OKN, OKID);
    int gets = G.gets;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == gets);
    NOW += 100;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == gets + 1);
    /* unbound: no request (the partner is gone) */
    scripted_serve(&G, OKB, OKN, OKID);
    G.bound = 0;
    NOW += 500;
    mp_update_tick(G.u);
    MP_CHECK(G.gets == gets + 1);
    G.bound = 1;
}

static void test_disk(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "disk", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    /* the download, then its unpacked copy, and the margin: one byte less is refused */
    G.free_bytes = 2 * (uint64_t)OKN + MP_UPDATE_DISK_MARGIN - 1;
    mp_update_tick(G.u);
    MP_CHECK(!mp_update_downloading(G.u) && !G.u->have_offer && G.gets == 0);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    G.free_bytes = 2 * (uint64_t)OKN + MP_UPDATE_DISK_MARGIN;
    NOW += 100;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u) && G.gets == 1);
    /* with a part already there only the rest has to fit */
    scripted_serve(&G, OKB, OKN, OKID);
    mp_update_close(G.u);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    G.free_bytes = (uint64_t)OKN + (uint64_t)(OKN - 32 * 900) + MP_UPDATE_DISK_MARGIN - 1;
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(!mp_update_downloading(G.u));
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    G.free_bytes += 1;
    NOW += 100;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u));
}

/* a failing disk ends the download without costing a try: the same bundle may be fetched again */
static void test_disk_failure_not_counted(void)
{
    if (geteuid() == 0)
        return;   /* root ignores folder permissions */
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "diskfail", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    mp_update_tick(G.u);
    MP_CHECK(mp_update_downloading(G.u));
    MP_CHECK(plat_fs_mkdir(under(&G, "incoming")) == MP_OK);
    MP_CHECK(chmod(G.dir, 0500) == 0);   /* staged-<seq>.tmp cannot be created */
    run_scripted(OKB, OKN, OKID, 60000);
    MP_CHECK(chmod(G.dir, 0700) == 0);
    MP_CHECK(!mp_update_downloading(G.u));
    only_clean_leftovers(&G);
    MP_CHECK(attempts_of(&G, OKID) == 0);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    MP_CHECK(G.u->have_offer);
    NOW += 16000;
    run_scripted(OKB, OKN, OKID, 60000);
    check_staged_ok(&G, OKB, OKN, 5);
}

static void test_attempt_rows(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "rows", "g") == MP_OK);
    char text[2000] = "";
    for (int i = 0; i < 20; i++) {
        char row[100];
        snprintf(row, sizeof row, "%064d 1\n", i);
        memcpy(text + strlen(text), row, strlen(row) + 1);
    }
    put_file(under(&G, "attempts.txt"), text, strlen(text));
    session(&G);
    char tid[65];
    idhex(TAMPER, TAMPERN, tid);
    feed_offer(&G, tid, 5, "1.0", (int64_t)TAMPERN);
    NOW += 16000;
    run_scripted(TAMPER, TAMPERN, tid, 60000);
    char buf[3000];
    MP_CHECK(read_all(under(&G, "attempts.txt"), buf, sizeof buf) > 0);
    int lines = 0;
    for (char *p = buf; *p; p++)
        lines += *p == '\n';
    MP_CHECK(lines == (int)MP_UPDATE_ATTEMPT_ROWS && attempts_of(&G, tid) == 1);
    MP_CHECK(strstr(buf, "0000000000000000000000000000000000000000000000000000000000000000 1") == NULL);   /* the oldest went */
}

static void test_serving(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "serve", "h") == MP_OK);
    session(&H);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0);                              /* no file, nothing offered */
    place_offer(&H, BADSIG, BADSIGN);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0);                              /* a bundle with a wrong signature is never offered */
    place_offer(&H, TAMPER, TAMPERN);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0);                              /* nor one whose file does not hold its hash */
    static uint8_t cut[60000];
    memcpy(cut, OKB, sizeof cut);
    place_offer(&H, cut, sizeof cut);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0);                              /* nor a cut one */
    /* unbound: nothing is sent, nothing is checked; send fails: tried again */
    place_offer(&H, OKB, OKN);
    H.bound = 0;
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0);
    H.bound = 1;
    H.fail_send = 1;
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 0 && H.u->src_id[0] && H.u->sent_id[0] == 0);
    H.fail_send = 0;
    NOW += 100;
    mp_update_tick(H.u);
    MP_CHECK(H.offers == 1 && strcmp(H.last_offer.id, OKID) == 0 && H.last_offer.seq == 5 && strcmp(H.last_offer.version, "1.0") == 0);
    H.nout = 0;
    /* GET: right id, range, pace */
    int c0 = H.chunks_sent;
    feed_get(&H, OKID2, 0, 4);
    MP_CHECK(H.chunks_sent == c0);                        /* another id */
    int total = (int)((OKN + 899) / 900);
    feed_get(&H, OKID, total - 1, 2);
    MP_CHECK(H.chunks_sent == c0);                        /* beyond the end */
    feed_get(&H, OKID, 0, 4);
    MP_CHECK(H.chunks_sent == c0 + 4);
    feed_get(&H, OKID, 4, 4);
    MP_CHECK(H.chunks_sent == c0 + 4);                    /* faster than every 100 ms */
    NOW += 100;
    feed_get(&H, OKID, total - 2, 2);
    MP_CHECK(H.chunks_sent == c0 + 6);
    {   /* the last piece is the short one */
        pkt *p = &H.out[H.nout - 1];
        mp_packet k;
        mp_upd_chunk uc;
        MP_CHECK(mp_codec_decode(p->d, p->n, &k) == MP_OK && mp_codec_update(&k, &uc) == MP_OK);
        MP_CHECK(uc.index == total - 1 && uc.len == OKN - (size_t)(total - 1) * 900 && memcmp(uc.data, OKB + (total - 1) * 900, uc.len) == 0);
    }
    NOW += 100;
    feed_get(&H, OKID, 0, (int32_t)MP_UPDATE_WINDOW_CHUNKS + 1);
    MP_CHECK(H.chunks_sent == c0 + 6);                    /* a window of more pieces than the receiver ever asks for */
    H.bound = 0;
    NOW += 100;
    feed_get(&H, OKID, 0, 1);
    MP_CHECK(H.chunks_sent == c0 + 6);
    H.bound = 1;
    /* the file changed after the check: no piece of it is sent, the partner is told it is gone */
    NOW += 100;
    place_offer(&H, OKB2, OKN2);
    int gones = H.gones;
    feed_get(&H, OKID, 0, 1);
    MP_CHECK(H.chunks_sent == c0 + 6 && H.gones == gones + 1);
    for (int i = 0; i < 200 && !(H.u->sent_id[0] && strcmp(H.u->sent_id, OKID2) == 0); i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(strcmp(H.u->sent_id, OKID2) == 0 && H.last_offer.seq == 6);
    /* the file is removed: the offer is withdrawn */
    gones = H.gones;
    MP_CHECK(plat_file_remove(under(&H, "offer/bundle.mmpu")) == MP_OK);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.gones == gones + 1 && H.u->sent_id[0] == 0 && H.u->src_id[0] == 0);
    /* a bundle of the relay format is not offered: this side reads and writes the native format only */
    int offers = H.offers;
    place_offer(&H, RELAYB, RELAYN);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.u->src_id[0] == 0 && H.offers == offers);
}

/* the check of a big offer is spread over ticks: no tick hashes more than its budget */
static void test_serving_budget(void)
{
    static uint8_t big[3 * 1024 * 1024 + 200];
    static uint8_t bb[3 * 1024 * 1024 + 4000];
    for (size_t i = 0; i < sizeof big; i++)
        big[i] = (uint8_t)(i * 7 + (i >> 9));
    const fx_file f[] = {
        { "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL },
        { "mod/big.bin", big, sizeof big, 0, NULL },
    };
    fx_opts o = { .seq = 5 };
    size_t n = fx_build(bb, sizeof bb, &o, f, 2);
    MP_CHECK(n > 0);
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "budget", "h") == MP_OK);
    session(&H);
    place_offer(&H, bb, n);
    int ticks = 0;
    while (H.offers == 0 && ticks < 400) {
        NOW += 100;
        mp_update_tick(H.u);
        ticks++;
    }
    MP_CHECK(H.offers == 1);
    MP_CHECK(ticks >= (int)(n / MP_UPDATE_SCAN_BUDGET));   /* at least one tick per budget of bytes */
    char want[65];
    idhex(bb, n, want);
    MP_CHECK(strcmp(H.last_offer.id, want) == 0);
}

static void test_session_reset(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "sess", "h") == MP_OK);
    place_offer(&H, OKB, OKN);
    session(&H);
    for (int i = 0; i < 20; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 1);
    session(&H);
    MP_CHECK(H.u->sent_id[0] == 0);
    for (int i = 0; i < 5; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 2);   /* the new partner is told */
    mp_update_close(H.u);
    mp_update_close(H.u);
}

static void test_status_file(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "status", "h") == MP_OK && fresh(&G, &GU, "status", "g") == MP_OK);
    link_nodes();
    place_offer(&H, OKB, OKN);
    session(&H);
    session(&G);
    int saw_download = 0;
    char buf[400];
    for (int i = 0; i < 1000 && !status_state(&G, "staged"); i++) {
        step(100);
        if (read_all(G.status, buf, sizeof buf) > 0 && strstr(buf, "\"state\":\"downloading\"") && strstr(buf, "\"progress\":"))
            saw_download = 1;
    }
    MP_CHECK(saw_download && status_state(&G, "staged"));
    MP_CHECK(read_all(G.status, buf, sizeof buf) > 0);
    MP_CHECK(strstr(buf, "\"seq\":5") && strstr(buf, "\"version\":\"1.0\"") && strstr(buf, "\"mod_changed\":false") &&
             strstr(buf, "\"why\":\"\"") && strstr(buf, "\"game_started_during\":false") && strstr(buf, "\"at\":\"20"));
    MP_CHECK(strstr(buf, "\"progress\":0") != NULL || strstr(buf, "\"progress\":100") != NULL);
}

/* the session ends while the bundle is being unpacked; an install that landed meanwhile outranks the bundle */
static void test_verify_interrupt(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "vint", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    for (int i = 0; i < 4000 && G.u->dl.phase != MP_UPD_VERIFY; i++) {
        NOW += 100;
        mp_update_tick(G.u);
        scripted_serve(&G, OKB, OKN, OKID);
    }
    MP_CHECK(G.u->dl.phase == MP_UPD_VERIFY);
    mp_update_tick(G.u);
    MP_CHECK(count_prefix(G.dir, "staged-") == 1);   /* the unfinished folder */
    mp_update_close(G.u);
    MP_CHECK(!mp_update_downloading(G.u) && count_prefix(G.dir, "staged-") == 0);

    MP_CHECK(fresh(&G, &GU, "vinst", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    for (int i = 0; i < 4000 && G.u->dl.phase != MP_UPD_VERIFY; i++) {
        NOW += 100;
        mp_update_tick(G.u);
        scripted_serve(&G, OKB, OKN, OKID);
    }
    MP_CHECK(G.u->dl.phase == MP_UPD_VERIFY);
    put_file(under(&G, "installed.json"), "{\"seq\":5}", 9);
    for (int i = 0; i < 100 && mp_update_downloading(G.u); i++) {
        NOW += 100;
        mp_update_tick(G.u);
    }
    MP_CHECK(!mp_update_downloading(G.u) && G.u->staged_seq == 0 && attempts_of(&G, OKID) == 1);
    only_clean_leftovers(&G);
}

/* the bundle in the offer folder is rewritten with the same content after the partner was told it is there: the partner is
 * told it is gone when it asks, and is told again afterwards (the same id again must not be taken for "already told") */
static void test_serving_same_content_rewritten(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "rewrite", "h") == MP_OK);
    session(&H);
    place_offer(&H, OKB, OKN);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 1 && strcmp(H.u->sent_id, OKID) == 0);
    NOW += 1000;
    place_offer(&H, OKB, OKN);   /* a new file with the same bytes: another stamp */
    int gones = H.gones, c0 = H.chunks_sent;
    feed_get(&H, OKID, 0, 1);
    MP_CHECK(H.gones == gones + 1 && H.chunks_sent == c0 && H.u->sent_id[0] == 0 && H.u->src_id[0] == 0);
    for (int i = 0; i < 200 && H.offers < 2; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 2 && strcmp(H.last_offer.id, OKID) == 0 && strcmp(H.u->sent_id, OKID) == 0);
    NOW += 200;
    feed_get(&H, OKID, 0, 1);
    MP_CHECK(H.chunks_sent == c0 + 1);
}

/* a bundle in the offer folder that cannot be opened: said once per session, tried again later */
static void test_offer_unreadable(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&H, &HU, "noopen", "h") == MP_OK);
    session(&H);
    place_offer(&H, OKB, OKN);
    MP_CHECK(chmod(under(&H, "offer/bundle.mmpu"), 0) == 0);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    int said = (H.u->said >> SAY_NO_OPEN) & 1;
    MP_CHECK(chmod(under(&H, "offer/bundle.mmpu"), 0600) == 0);
    if (geteuid() != 0)   /* root opens anything */
        MP_CHECK(said == 1 && H.offers == 0);
    for (int i = 0; i < 100; i++) {
        NOW += 100;
        mp_update_tick(H.u);
    }
    MP_CHECK(H.offers == 1);
    session(&H);
    MP_CHECK(((H.u->said >> SAY_NO_OPEN) & 1) == 0);
}

/* the running build's seq is a floor even when installed.json is missing or does not say */
static void test_min_seq(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "minseq", "g") == MP_OK);
    mp_update_env e;
    make_env(&G, &GU, &e);
    e.min_seq = 5;
    MP_CHECK(mp_update_init(&GU, &e) == MP_OK);
    session(&G);
    MP_CHECK(mp_update_have_seq(G.u) == 5);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    MP_CHECK(!G.u->have_offer);
    put_str(under(&G, "installed.json"), "garbage");    /* damaged: the floor still holds */
    feed_offer(&G, OKID, 4, "1.0", (int64_t)OKN);
    MP_CHECK(!G.u->have_offer && mp_update_have_seq(G.u) == 5);
    put_str(under(&G, "installed.json"), "{\"seq\":9}");   /* installed is higher: that one counts */
    MP_CHECK(mp_update_have_seq(G.u) == 9);
    feed_offer(&G, OKID2, 6, "1.0", (int64_t)OKN2);
    MP_CHECK(!G.u->have_offer);
    (void)plat_file_remove(under(&G, "installed.json"));
    feed_offer(&G, OKID2, 6, "1.0", (int64_t)OKN2);
    MP_CHECK(G.u->have_offer);
    /* the floor also holds at the end of the unpacking (the file said 6, the build moved on meanwhile) */
    session(&G);
    NOW += 16000;
    feed_offer(&G, OKID2, 6, "1.0", (int64_t)OKN2);
    for (int i = 0; i < 4000 && G.u->dl.phase != MP_UPD_VERIFY; i++) {
        NOW += 100;
        mp_update_tick(G.u);
        scripted_serve(&G, OKB2, OKN2, OKID2);
    }
    MP_CHECK(G.u->dl.phase == MP_UPD_VERIFY);
    G.u->env.min_seq = 6;
    for (int i = 0; i < 100 && mp_update_downloading(G.u); i++) {
        NOW += 100;
        mp_update_tick(G.u);
    }
    MP_CHECK(G.u->staged_seq == 0 && attempts_of(&G, OKID2) == 1);   /* tied to its id by then: counted */
    only_clean_leftovers(&G);
}

/* a file of the staging folder that is already there is never written into (PLAT_FS_NEW): the unpacking stops, and a disk
 * problem is nothing to hold against the bundle */
static void test_staging_plant(void)
{
    NOW = 100000;
    MP_CHECK(fresh(&G, &GU, "plant", "g") == MP_OK);
    session(&G);
    feed_offer(&G, OKID, 5, "1.0", (int64_t)OKN);
    NOW += 16000;
    for (int i = 0; i < 4000 && G.u->dl.phase != MP_UPD_VERIFY; i++) {
        NOW += 100;
        mp_update_tick(G.u);
        scripted_serve(&G, OKB, OKN, OKID);
    }
    MP_CHECK(G.u->dl.phase == MP_UPD_VERIFY && G.u->dl.tmp_path[0]);
    char p[PLAT_PATH_MAX + 64];
    snprintf(p, sizeof p, "%s/mod", G.u->dl.tmp_path);
    MP_CHECK(plat_fs_mkdir(p) == MP_OK);
    snprintf(p, sizeof p, "%s/mod/gml", G.u->dl.tmp_path);
    MP_CHECK(plat_fs_mkdir(p) == MP_OK);
    snprintf(p, sizeof p, "%s/mod/gml/a.gml", G.u->dl.tmp_path);
    put_str(p, "planted");
    for (int i = 0; i < 100 && mp_update_downloading(G.u); i++) {
        NOW += 100;
        mp_update_tick(G.u);
    }
    MP_CHECK(!mp_update_downloading(G.u) && G.u->staged_seq == 0 && attempts_of(&G, OKID) == 0 && G.u->refusals == 0);
    only_clean_leftovers(&G);
}

/* the durability pass takes at least one file per tick and then stops when the tick has used its time */
static void test_sync_time_budget(void)
{
    static uint8_t many[100000];
    static fx_file f[41];
    static char names[41][24];
    f[0] = (fx_file){ "mod/manifest.json", FX_MOD_MANIFEST, sizeof FX_MOD_MANIFEST - 1, 0, NULL };
    for (int i = 1; i <= 40; i++) {
        snprintf(names[i], sizeof names[i], "mod/f%d", i);
        f[i] = (fx_file){ names[i], "x", 1, 0, NULL };
    }
    fx_opts o = { .seq = 5 };
    size_t n = fx_build(many, sizeof many, &o, f, 41);
    char id[65];
    MP_CHECK(n > 0);
    idhex(many, n, id);
    for (int slow = 0; slow < 2; slow++) {
        NOW = 100000;
        MONO_STEP = 0;
        MP_CHECK(fresh(&G, &GU, slow ? "syncslow" : "syncfast", "g") == MP_OK);
        session(&G);
        feed_offer(&G, id, 5, "1.0", (int64_t)n);
        NOW += 16000;
        for (int i = 0; i < 4000 && G.u->dl.phase != MP_UPD_VERIFY; i++) {
            NOW += 100;
            mp_update_tick(G.u);
            scripted_serve(&G, many, n, id);
        }
        MP_CHECK(G.u->dl.phase == MP_UPD_VERIFY);
        MONO_STEP = slow ? 10 : 0;
        uint32_t most = 0;
        for (int i = 0; i < 400 && mp_update_downloading(G.u); i++) {
            uint32_t before = G.u->ext.sync_idx;
            mp_update_tick(G.u);
            if (G.u->ext.sync_idx > before && G.u->ext.sync_idx - before > most)
                most = G.u->ext.sync_idx - before;
        }
        MONO_STEP = 0;
        MP_CHECK(G.u->staged_seq == 5);
        MP_CHECK(slow ? most == 1 : most == 41);
    }
}

int main(void)
{
    uint8_t secret[64];
    fx_key(0, secret, PUB);
#ifdef _WIN32
    if (t_tmpdir(ROOT, sizeof ROOT) != 0)
        return 1;
#else
    snprintf(ROOT, sizeof ROOT, "/tmp/mp_update_%d", (int)getpid());
    if (mkdir(ROOT, 0700) != 0)
        return 1;
#endif
    build_bundles();
    test_init();
    test_end_to_end();
    test_offer_rules();
    test_downgrade_vs_staged();
    test_bad_bundles();
    test_counter_poison();
    test_header_lie_not_bound();
    test_idcheck_interrupted();
    test_mod_manifest_mismatch();
    test_pieces();
    test_resume();
    test_newer_offer_and_gone();
    test_gates();
    test_disk();
    test_disk_failure_not_counted();
    test_attempt_rows();
    test_serving();
    test_serving_budget();
    test_serving_same_content_rewritten();
    test_offer_unreadable();
    test_min_seq();
    test_staging_plant();
    test_sync_time_budget();
    test_session_reset();
    test_status_file();
    test_verify_interrupt();
    MP_CHECK(plat_fs_remove_tree(ROOT) == MP_OK);
    return mp_test_done("test_update");
}
