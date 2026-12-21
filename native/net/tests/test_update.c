/* update.c: the update from GitHub (AP-23) on a fake fetch that serves the channel's offer and bundle from memory, with a
 * clock of the test's own. The update thread is real. Ported cases are those of GitHubUpdatesTests.cs where they apply; the
 * rest cover the channel rules (U-1), seq per channel and the native unpacking. Invariant checked in every refusal: nothing is
 * staged, staged.json is not written and the bundle itself is not fetched when the offer already says no. */
#define _GNU_SOURCE
#include "mp_test.h"
#include "bundle_fixture.h"
#include "t_os.h"
#include "../https.h"
#include "../update.h"
#include "../update_int.h"
#include "../mp_err.h"
#ifdef _WIN32
#define strstr(h, n) ((char *)t_strstr((h), (n)))   /* the freestanding libc has no strstr */
#endif

typedef struct fake {
    const uint8_t *offer, *bundle;    /* NULL: 404 */
    size_t offer_n, bundle_n;
    int net_down;                     /* every request fails as no connection would */
    int offers, bundles;              /* requests seen */
    char last_url[300];
    const int *cancel;                /* what the update handed over to end the download */
    int block;                        /* the bundle download runs until *cancel is set (AP-53: a world copy cuts it) */
    int blocking;                     /* set (atomic) while such a download runs */
} fake;

static uint64_t NOW;
static char ROOT[200], DIR_[300], STATUS[300];
static uint8_t PUB[32];
static mp_update U;
static fake F;
static uint8_t B1[200000], B2[200000];
static size_t N1, N2;
static char LOGTEXT[4096];

static uint64_t clk(void *c) { (void)c; return NOW; }
static int free_ok(void *c, const char *p, uint64_t *out) { (void)c; (void)p; *out = 1ull << 40; return MP_OK; }

static int fake_fetch(void *ctx, const char *url, const char *path, uint64_t max, int exact, void (*progress)(void *, uint64_t), void *pctx,
                      const int *cancel)
{
    fake *f = ctx;
    f->cancel = cancel;
    int is_offer = strstr(url, MP_UPDATE_OFFER_ASSET) != NULL;
    const uint8_t *d = is_offer ? f->offer : f->bundle;
    size_t n = is_offer ? f->offer_n : f->bundle_n;
    snprintf(f->last_url, sizeof f->last_url, "%s", url);
    if (is_offer)
        f->offers++;
    else
        f->bundles++;
    if (f->net_down)
        return MP_E_IO;
    if (!d)
        return MP_E_AGAIN;
    if (n > max)
        return MP_E_LIMIT;
    if (!is_offer && f->block) {
        __atomic_store_n(&f->blocking, 1, __ATOMIC_RELEASE);
        for (int i = 0; i < 5000 && !__atomic_load_n(cancel, __ATOMIC_ACQUIRE); i++)
            t_usleep(1000);
        return MP_E_TIMEOUT;
    }
    if (exact && n != max) {   /* a cut connection: some bytes came, the end did not */
        if (progress)
            progress(pctx, n / 2);
        return MP_E_IO;
    }
    if (plat_file_write_atomic(path, d, n, 0) != MP_OK)
        return MP_E_IO;
    if (progress)
        progress(pctx, n);
    return MP_OK;
}

static void log_sink(void *c, int level, const char *line)
{
    (void)c;
    (void)level;
    size_t k = strlen(LOGTEXT);
    snprintf(LOGTEXT + k, sizeof LOGTEXT - k, "%s\n", line);
}
static const mp_log LOG = { log_sink, NULL, MP_LOG_INFO };

/* a bundle of version 1.0 (what the fixture's mod manifest says) in channel ch (NULL: no field) */
static size_t make(uint8_t *out, long long seq, const char *ch, const char *net_data)
{
    const fx_file files[] = {
        { "mod/manifest.json", FX_MOD_MANIFEST, strlen(FX_MOD_MANIFEST), 0, NULL },
        { "mod/scripts/a.gml", "new script", 10, 0, NULL },
        { MP_BUNDLE_NET_DLL, net_data, strlen(net_data), 0, NULL },
    };
    fx_opts o = { .seq = seq, .channel = ch };
    return fx_build(out, sizeof B1, &o, files, 3);
}

static size_t head_of(const uint8_t *b) { return (size_t)mp_bundle_head_length(b, 12); }

/* serve bundle b (its head as the offer) */
static void serve(const uint8_t *b, size_t n)
{
    memset(&F, 0, sizeof F);
    F.offer = b;
    F.offer_n = head_of(b);
    F.bundle = b;
    F.bundle_n = n;
}

static int fresh_dir(const char *name)
{
    static unsigned run;
    snprintf(DIR_, sizeof DIR_, "%s/%s-%u", ROOT, name, run);
    snprintf(STATUS, sizeof STATUS, "%s/%s-%u.status.json", ROOT, name, run++);
    return plat_fs_mkdir(DIR_) == MP_OK;
}

static char *at(const char *rel)
{
    static char p[4][PLAT_PATH_MAX];
    static unsigned k;
    char *o = p[k++ % 4];
    snprintf(o, PLAT_PATH_MAX, "%s/%s", DIR_, rel);
    return o;
}

static void put(const char *rel, const char *text) { MP_CHECK(plat_file_write_atomic(at(rel), text, strlen(text), 0) == MP_OK); }

static int has(const char *path, const char *needle)
{
    static char text[2048];
    long n = plat_file_read(path, text, sizeof text - 1);
    return n > 0 && (text[n] = 0, strstr(text, needle) != NULL);
}

/* a game start: init, the start delay, then ticks until the one check of this start is over */
static int start(const char *channel, const char *running, int64_t min_seq)
{
    mp_update_env e = { .dir = DIR_, .status_path = STATUS, .channel = channel, .running_version = running, .min_seq = min_seq, .pub = PUB,
                        .fetch = fake_fetch, .mono_ms = clk, .free_bytes = free_ok, .ctx = &F, .log = &LOG };
    LOGTEXT[0] = 0;
    int r = mp_update_init(&U, &e);
    if (r != MP_OK)
        return r;
    int before = F.offers;
    mp_update_tick(&U);
    MP_CHECK(F.offers == before);   /* nothing before the start delay */
    NOW += MP_UPDATE_START_DELAY_MS;
    for (int i = 0; i < 20000 && U.phase != MP_UPD_DONE; i++) {
        mp_update_tick(&U);
        if (U.phase == MP_UPD_FETCH)
            t_usleep(200);
    }
    MP_CHECK(U.phase == MP_UPD_DONE);
    return MP_OK;
}

static int staged_seq_on_disk(void) { return has(at("staged.json"), "\"seq\":") ? 1 : 0; }

static void test_beta_staged(void)
{
    MP_CHECK(fresh_dir("beta"));
    serve(B1, N1);   /* beta, seq 3 */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 1 && F.bundles == 1 && strstr(F.last_url, "/releases/download/beta-channel/" MP_UPDATE_BUNDLE_ASSET) != NULL);
    MP_CHECK(U.staged_seq == 3 && has(at("staged.json"), "\"channel\":\"beta\"") && has(at("staged.json"), "\"seq\":3,"));
    MP_CHECK(has(STATUS, "\"state\":\"staged\"") && has(STATUS, "\"seq\":3,"));
    MP_CHECK(has(at("staged-3/mod/scripts/a.gml"), "new script") && has(at("staged-3/net/mpnet.dll"), "NET-3"));
    MP_CHECK(t_exists(at("staged-3/" MP_UPDATE_HEAD_FILE)) && !t_exists(at("incoming/offer.part")));
    /* the next start: already staged, the offer is looked at, the bundle is not fetched again */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 2 && F.bundles == 1 && U.staged_seq == 3);
    MP_CHECK(mp_update_have_seq(&U) == 3);
}

typedef struct mp_verify_work mp_verify_work;   /* update_verify.c */
size_t mp_update_verify_work_size(void);
int mp_update_verify_staged(const char *upd_dir, int64_t seq, const uint8_t *pub, mp_verify_work *work);
#define VERIFY(seq) mp_update_verify_staged(DIR_, (seq), PUB, VW)
static mp_verify_work *VW;

/* AP-23: the staged folder checked again before the Linux install: as unpacked yes; a changed, missing or extra file no */
static void test_verify_staged(void)
{
    static uint64_t mem[400000 / 8];   /* larger than the work struct, checked below */
    MP_CHECK(mp_update_verify_work_size() <= sizeof mem);
    VW = (mp_verify_work *)mem;
    MP_CHECK(fresh_dir("verify"));
    serve(B1, N1);   /* beta, seq 3 */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 3);
    MP_CHECK(VERIFY(3) == MP_OK);
    MP_CHECK(VERIFY(4) != MP_OK);   /* no such folder */
    put("staged-3/extra.txt", "x");
    MP_CHECK(VERIFY(3) == MP_E_AUTH);
    MP_CHECK(plat_file_remove(at("staged-3/extra.txt")) == MP_OK && VERIFY(3) == MP_OK);
    put("staged-3/net/mpnet.dll", "NET-X");   /* same length, other bytes */
    MP_CHECK(VERIFY(3) == MP_E_AUTH);
    MP_CHECK(plat_file_remove(at("staged-3/net/mpnet.dll")) == MP_OK && VERIFY(3) == MP_E_AUTH);

    /* staged.json is what install.sh reads: it must say what the signed head says, once per key; and never older than installed */
    MP_CHECK(fresh_dir("verify_json"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 3 && VERIFY(3) == MP_OK);
    char good[1024];
    long gn = plat_file_read(at("staged.json"), (uint8_t *)good, sizeof good - 1);
    MP_CHECK(gn > 0);
    good[gn > 0 ? gn : 0] = 0;
    char bad[1100];
    snprintf(bad, sizeof bad, "%.*s,\"seq\":4}", (int)strlen(good) - 1, good);   /* a second seq: sh and C would read different ones */
    put("staged.json", bad);
    MP_CHECK(VERIFY(3) == MP_E_AUTH);
    char *v = strstr(good, "\"version\":\"");
    MP_CHECK(v != NULL);
    if (v) {
        snprintf(bad, sizeof bad, "%.*s\"version\":\"9.9\",%s", (int)(v - good), good, strchr(v + 11, '"') + 2);
        put("staged.json", bad);
        MP_CHECK(VERIFY(3) == MP_E_AUTH);
    }
    char *a = strstr(good, "\"abi\":");   /* install.sh skips a read-only loader only when abi fits it (AP-57): abi is signed too */
    MP_CHECK(a != NULL);
    if (a) {
        const char *e = a + 6;
        while (*e >= '0' && *e <= '9') e++;
        snprintf(bad, sizeof bad, "%.*s\"abi\":2%s", (int)(a - good), good, e);
        put("staged.json", bad);
        MP_CHECK(VERIFY(3) == MP_E_AUTH);
    }
    put("staged.json", good);
    MP_CHECK(VERIFY(3) == MP_OK);
    put("installed.json", "{\"seq\":3,\"version\":\"0.9\",\"id\":\"x\",\"channel\":\"beta\"}");   /* a replay of what is installed */
    MP_CHECK(VERIFY(3) == MP_E_AUTH);
    put("installed.json", "{\"seq\":9,\"version\":\"0.9\",\"id\":\"x\"}");   /* the other channel's seq says nothing */
    MP_CHECK(VERIFY(3) == MP_OK);
#ifndef _WIN32
    /* a folder that is a link: the files behind it could change after the check */
    MP_CHECK(rename(at("staged-3/net"), at("outside")) == 0 && symlink(at("outside"), at("staged-3/net")) == 0);
    MP_CHECK(VERIFY(3) == MP_E_AUTH);
#endif
}

/* U-1, both directions: the stable side never takes a beta bundle, the beta side never a stable one */
static void test_channels_never_cross(void)
{
    MP_CHECK(fresh_dir("stable_refuses_beta"));
    serve(B1, N1);   /* beta */
    MP_CHECK(start("stable", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 1 && F.bundles == 0 && U.staged_seq == 0 && !staged_seq_on_disk() && !t_exists(STATUS));
    MP_CHECK(strstr(F.last_url, "/releases/latest/download/" MP_UPDATE_OFFER_ASSET) != NULL && strstr(LOGTEXT, "beta channel") != NULL);

    MP_CHECK(fresh_dir("beta_refuses_stable"));
    serve(B2, N2);   /* no channel field: stable */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 1 && F.bundles == 0 && U.staged_seq == 0 && !staged_seq_on_disk() && !t_exists(STATUS));

    /* an offer whose bundle asset is another bundle of the same length: not the one the offer named */
    static uint8_t other[200000];
    size_t on = make(other, 3, "beta", "NET-X");
    MP_CHECK(on == N1);
    MP_CHECK(fresh_dir("swapped"));
    serve(B1, N1);
    F.bundle = other;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == 1 && U.staged_seq == 0 && !staged_seq_on_disk() && strstr(LOGTEXT, "not the one the offer named") != NULL);
}

/* seq per channel: installed.json of the other channel says nothing about this one; of this channel it is the floor */
static void test_seq_per_channel(void)
{
    MP_CHECK(fresh_dir("seq_other_channel"));
    put("installed.json", "{\"seq\":50,\"version\":\"5.5.15\",\"id\":\"x\"}");   /* no channel: stable (the 5.5 line) */
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(U.staged_seq == 3);

    MP_CHECK(fresh_dir("seq_same_channel"));
    put("installed.json", "{\"seq\":3,\"version\":\"1.0\",\"id\":\"x\",\"channel\":\"beta\"}");
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == 0 && U.staged_seq == 0 && strstr(LOGTEXT, "up to date") != NULL);

    MP_CHECK(fresh_dir("min_seq"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 3) == MP_OK);
    MP_CHECK(F.bundles == 0 && U.staged_seq == 0);
}

/* the first install by script writes no installed.json: the version that runs is the floor then */
static void test_running_version(void)
{
    MP_CHECK(fresh_dir("same_version"));
    serve(B1, N1);
    MP_CHECK(start("beta", "1.0", 0) == MP_OK);
    MP_CHECK(F.bundles == 0 && U.staged_seq == 0);
    MP_CHECK(fresh_dir("newer_running"));
    serve(B1, N1);
    MP_CHECK(start("beta", "1.0.1", 0) == MP_OK);
    MP_CHECK(F.bundles == 0 && U.staged_seq == 0);
}

static void test_nothing_there(void)
{
    MP_CHECK(fresh_dir("not_published"));
    memset(&F, 0, sizeof F);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 1 && F.bundles == 0 && !t_exists(STATUS) && strstr(LOGTEXT, "nothing published") != NULL);

    MP_CHECK(fresh_dir("offline"));   /* no network: no error, only a hint, and no popup for the mod */
    serve(B1, N1);
    F.net_down = 1;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.offers == 1 && F.bundles == 0 && !t_exists(STATUS) && strstr(LOGTEXT, "not reached") != NULL);

    MP_CHECK(fresh_dir("offer_no_bundle"));
    serve(B1, N1);
    F.bundle = NULL;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == 1 && U.staged_seq == 0 && mp_upd_attempts_get(&U, U.dl.id) == 0);

    MP_CHECK(fresh_dir("cut_off"));   /* shorter than the head promised: a cut connection, not counted */
    serve(B1, N1 - 5);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == 1 && U.staged_seq == 0 && mp_upd_attempts_get(&U, U.dl.id) == 0);
}

/* a bundle whose files do not hash to the signed manifest: counted by its head, three times, then not fetched any more */
static void test_bad_bundle_counted(void)
{
    static uint8_t bad[200000];
    MP_CHECK(fresh_dir("bad"));
    memcpy(bad, B1, N1);
    bad[N1 - 1] ^= 1;   /* the last byte of the net DLL */
    serve(bad, N1);
    for (int i = 1; i <= (int)MP_MAX_UPDATE_ATTEMPTS; i++) {
        MP_CHECK(start("beta", "0.9", 0) == MP_OK);
        MP_CHECK(F.bundles == i && U.staged_seq == 0 && !staged_seq_on_disk() && !t_exists(at("staged-3.tmp")) && !t_exists(at("staged-3")));
        MP_CHECK(mp_upd_attempts_get(&U, U.dl.id) == i);
    }
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == (int)MP_MAX_UPDATE_ATTEMPTS && strstr(LOGTEXT, "failed 3 times") != NULL);

    MP_CHECK(fresh_dir("other_key"));   /* signed with another key: the offer is refused, nothing fetched */
    static uint8_t other[200000];
    const fx_file files[] = { { "mod/manifest.json", FX_MOD_MANIFEST, strlen(FX_MOD_MANIFEST), 0, NULL } };
    fx_opts o = { .seq = 9, .channel = "beta", .seed_byte = 7 };
    size_t n = fx_build(other, sizeof other, &o, files, 1);
    serve(other, n);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.bundles == 0 && U.staged_seq == 0 && strstr(LOGTEXT, "signature") != NULL);
}

/* off: no key or no way to fetch means no request at all; one check per start */
static void test_off_and_once(void)
{
    MP_CHECK(fresh_dir("off"));
    serve(B1, N1);
    mp_update_env e = { .dir = DIR_, .status_path = STATUS, .channel = "beta", .fetch = fake_fetch, .mono_ms = clk, .ctx = &F };
    MP_CHECK(mp_update_init(&U, &e) == MP_OK);
    NOW += MP_UPDATE_START_DELAY_MS;
    for (int i = 0; i < 10; i++)
        mp_update_tick(&U);
    MP_CHECK(F.offers == 0 && U.phase == MP_UPD_DONE);
    e.channel = "nightly";
    MP_CHECK(mp_update_init(&U, &e) == MP_E_ARG);
    e.channel = NULL;
    MP_CHECK(mp_update_init(&U, &e) == MP_E_ARG);

    MP_CHECK(fresh_dir("once"));   /* one check per MP_UPDATE_RECHECK_MS, not one per tick */
    memset(&F, 0, sizeof F);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    NOW += MP_UPDATE_RECHECK_MS - 1;
    for (int i = 0; i < 10; i++)
        mp_update_tick(&U);
    MP_CHECK(F.offers == 1);
}

/* ticks until the check that is due now is over (as start() after the start delay) */
static void run_check(void)
{
    mp_update_tick(&U);
    for (int i = 0; i < 20000 && (U.phase == MP_UPD_FETCH || U.phase == MP_UPD_VERIFY); i++) {
        mp_update_tick(&U);
        if (U.phase == MP_UPD_FETCH)
            t_usleep(200);
    }
    MP_CHECK(U.phase == MP_UPD_DONE);
}

/* AP-53: the game runs for hours; a bundle published meanwhile is found by the check every MP_UPDATE_RECHECK_MS */
static void test_periodic(void)
{
    MP_CHECK(fresh_dir("periodic"));
    memset(&F, 0, sizeof F);   /* nothing published at the start */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && F.offers == 1);
    serve(B1, N1);             /* beta seq 3 published while the game runs */
    NOW += MP_UPDATE_RECHECK_MS / 2;
    run_check();
    MP_CHECK(F.offers == 0 && U.staged_seq == 0);
    NOW += MP_UPDATE_RECHECK_MS / 2;
    run_check();
    MP_CHECK(F.offers == 1 && F.bundles == 1 && U.staged_seq == 3 && has(STATUS, "\"state\":\"staged\""));
    /* staged: the next checks look at the offer only, the same bundle is not fetched again */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 2 && F.bundles == 1 && U.staged_seq == 3);
    /* a newer one (stable seq 4 here, so the beta side refuses: still staged 3, status untouched) */
    serve(B2, N2);
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 1 && F.bundles == 0 && U.staged_seq == 3 && has(STATUS, "\"seq\":3,"));
}

/* AP-53: never during a world copy (mp_update_hold): a due check waits for the end of the transfer */
static void test_hold(void)
{
    MP_CHECK(fresh_dir("hold"));
    serve(B1, N1);
    mp_update_env e = { .dir = DIR_, .status_path = STATUS, .channel = "beta", .running_version = "0.9", .pub = PUB,
                        .fetch = fake_fetch, .mono_ms = clk, .free_bytes = free_ok, .ctx = &F, .log = &LOG };
    MP_CHECK(mp_update_init(&U, &e) == MP_OK);
    mp_update_hold(&U, 1);
    NOW += MP_UPDATE_START_DELAY_MS + MP_UPDATE_RECHECK_MS;
    for (int i = 0; i < 10; i++)
        mp_update_tick(&U);
    MP_CHECK(F.offers == 0 && U.phase != MP_UPD_FETCH);
    mp_update_hold(&U, 0);
    run_check();
    MP_CHECK(F.offers == 1 && U.staged_seq == 3);
}

/* AP-53: a world copy that starts during a download cuts it; nothing runs until the copy is over, then the check comes
 * again at once (no backoff: GitHub was reached) */
static void test_hold_cuts_download(void)
{
    MP_CHECK(fresh_dir("hold_cut"));
    serve(B1, N1);
    F.block = 1;
    mp_update_env e = { .dir = DIR_, .status_path = STATUS, .channel = "beta", .running_version = "0.9", .pub = PUB,
                        .fetch = fake_fetch, .mono_ms = clk, .free_bytes = free_ok, .ctx = &F, .log = &LOG };
    MP_CHECK(mp_update_init(&U, &e) == MP_OK);
    NOW += MP_UPDATE_START_DELAY_MS;
    mp_update_tick(&U);
    for (int i = 0; i < 5000 && !__atomic_load_n(&F.blocking, __ATOMIC_ACQUIRE); i++)
        t_usleep(1000);
    MP_CHECK(__atomic_load_n(&F.blocking, __ATOMIC_ACQUIRE));
    mp_update_hold(&U, 1);
    for (int i = 0; i < 5000 && !__atomic_load_n(&U.fx_done, __ATOMIC_ACQUIRE); i++)
        t_usleep(1000);
    for (int i = 0; i < 10; i++)
        mp_update_tick(&U);
    MP_CHECK(U.phase == MP_UPD_FETCH && U.staged_seq == 0);   /* the copy runs: nothing on the net thread */
    mp_update_hold(&U, 0);
    mp_update_tick(&U);
    MP_CHECK(U.phase == MP_UPD_DONE && U.next_at == NOW && U.errors == 0);   /* the first cut: again at once */
    /* a second cut in this run (a partner who sends copy after copy): the normal interval, not a download loop */
    __atomic_store_n(&F.blocking, 0, __ATOMIC_RELEASE);
    mp_update_tick(&U);
    for (int i = 0; i < 5000 && !__atomic_load_n(&F.blocking, __ATOMIC_ACQUIRE); i++)
        t_usleep(1000);
    mp_update_hold(&U, 1);
    for (int i = 0; i < 5000 && !__atomic_load_n(&U.fx_done, __ATOMIC_ACQUIRE); i++)
        t_usleep(1000);
    mp_update_hold(&U, 0);
    mp_update_tick(&U);
    MP_CHECK(F.bundles == 2 && U.next_at == NOW + MP_UPDATE_RECHECK_MS);
    F.block = 0;
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.bundles == 3 && U.staged_seq == 3 && U.errors == 0);
    mp_update_cancel(&U);   /* bit 2 stays when the copy flag goes */
    mp_update_hold(&U, 1);
    mp_update_hold(&U, 0);
    MP_CHECK(__atomic_load_n(&U.stop, __ATOMIC_ACQUIRE) == 2);
}

/* AP-53: a bundle that failed after its whole download is not fetched again in this run (every 15 minutes would be up to
 * 800 MiB an hour); the next start tries it again */
static void test_failed_once_per_run(void)
{
    static uint8_t wrong[200000];
    MP_CHECK(fresh_dir("fail_once"));
    memcpy(wrong, B1, N1);
    wrong[10] ^= 1;   /* the bundle's head is not the offered one */
    serve(B1, N1);
    F.bundle = wrong;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && F.bundles == 1 && U.staged_seq == 0);
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 2 && F.bundles == 1 && strstr(LOGTEXT, "this run") != NULL);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && F.bundles == 2);
}

/* AP-53: GitHub not reached: the next try waits longer each time (2x, 4x the interval), back to normal after an answer */
static void test_backoff(void)
{
    MP_CHECK(fresh_dir("backoff"));
    serve(B1, N1);
    F.net_down = 1;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && F.offers == 1);
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 1);                  /* 2x after the first failure */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 2);
    NOW += 3 * MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 2);                  /* 4x after the second */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.offers == 3);
    NOW += MP_UPDATE_BACKOFF_MAX_MS;          /* never longer than the cap */
    run_check();
    MP_CHECK(F.offers == 4);
    F.net_down = 0;
    NOW += MP_UPDATE_BACKOFF_MAX_MS;
    run_check();
    MP_CHECK(F.offers == 5 && U.staged_seq == 3);
    NOW += MP_UPDATE_RECHECK_MS;              /* an answer came: the normal interval again */
    run_check();
    MP_CHECK(F.offers == 6);
}

/* AP-53: a failed download of a newer bundle does not hide the one that is staged (the mod's popup reads mp_update.json) */
static void test_staged_survives_failed_download(void)
{
    static uint8_t b5[200000];
    size_t n5 = make(b5, 5, "beta", "NET-5");
    MP_CHECK(fresh_dir("staged_survives"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 3);
    serve(b5, n5);
    F.bundle_n = n5 - 1;   /* progress is written, then the connection is cut */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(F.bundles == 1 && U.staged_seq == 3 && has(STATUS, "\"state\":\"staged\"") && has(STATUS, "\"seq\":3,"));
    /* the same after a new start of the game (staged.json read back): the version stays known */
    serve(b5, n5);
    F.bundle_n = n5 - 1;
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 3);
    MP_CHECK(has(STATUS, "\"state\":\"staged\"") && has(STATUS, "\"seq\":3,") && has(STATUS, "\"version\":\"1.0\""));
}

/* AP-56 (real PCs: two restarts to reach the newest): a newer bundle while an older one is staged replaces it, during the game
 * and at the next start alike, so one restart installs the newest; the older folder goes */
static void test_newest_replaces_staged(void)
{
    static uint8_t b5[200000], b7[200000];
    size_t n5 = make(b5, 5, "beta", "NET-5"), n7 = make(b7, 7, "beta", "NET-7");
    MP_CHECK(fresh_dir("newest"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 3 && plat_fs_is_dir(at("staged-3")));
    serve(b5, n5);                       /* published while the game runs: the next check */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(U.staged_seq == 5 && has(at("staged.json"), "\"seq\":5,") && plat_fs_is_dir(at("staged-5")) && !plat_fs_is_dir(at("staged-3")));
    MP_CHECK(has(STATUS, "\"state\":\"staged\"") && has(STATUS, "\"seq\":5,"));
    serve(b7, n7);                       /* published while the game was closed: the next start */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK && U.staged_seq == 7 && has(at("staged.json"), "\"seq\":7,") && !plat_fs_is_dir(at("staged-5")));
    serve(b5, n5);                       /* an older one offered again (a stale mirror) never replaces the newer */
    NOW += MP_UPDATE_RECHECK_MS;
    run_check();
    MP_CHECK(U.staged_seq == 7 && F.bundles == 0 && plat_fs_is_dir(at("staged-7")));
}

/* the menu switch (U-2): a bundle staged for the other channel is not this channel's and its folder goes at the next start */
static void test_switch_drops_other_staged(void)
{
    MP_CHECK(fresh_dir("switch"));
    serve(B2, N2);   /* stable seq 4 */
    MP_CHECK(start("stable", "0.9", 0) == MP_OK);
    MP_CHECK(U.staged_seq == 4 && t_exists(at("staged-4")));
    memset(&F, 0, sizeof F);   /* nothing in the beta channel yet */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(U.staged_seq == 0 && !t_exists(at("staged-4")) && !t_exists(at("staged.json")));
}

/* installed by the beta package (no installed.json there): the next start runs that version, the "staged" goes */
static void test_installed_by_package(void)
{
    MP_CHECK(fresh_dir("by_package"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(U.staged_seq == 3 && has(STATUS, "\"state\":\"staged\""));
    MP_CHECK(start("beta", "1.0", 0) == MP_OK);   /* the bundle's version runs now */
    MP_CHECK(U.staged_seq == 0 && !t_exists(at("staged.json")) && !t_exists(at("staged-3")) && has(STATUS, "\"state\":\"idle\""));
    MP_CHECK(F.bundles == 1);
}

/* a cut connection after progress was written: the mod is not left with "downloading" */
static void test_cut_clears_progress(void)
{
    MP_CHECK(fresh_dir("cut_progress"));
    serve(B1, N1);
    F.bundle_n = N1 - 1;   /* fake_fetch writes progress, then the length is wrong */
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(U.staged_seq == 0 && has(STATUS, "\"state\":\"idle\""));
}

/* item 5: the download ends at its overall time limit and when the net part stops, on both systems (the sink sees every piece) */
static void test_download_ends(void)
{
    char p[PLAT_PATH_MAX];
    plat_fh f = { -1 };
    int cancel = 0;
    snprintf(p, sizeof p, "%s/sink.part", ROOT);
    MP_CHECK(plat_fs_open(&f, p, PLAT_FS_NEW) == MP_OK);
    mp_https_sink s = { &f, 100, 0, 0, NULL, NULL, plat_mono_ms() + 60000, &cancel };
    MP_CHECK(mp_https_sink_put(&s, "ab", 2) == MP_OK);
    cancel = 1;
    MP_CHECK(mp_https_sink_put(&s, "cd", 2) == MP_E_TIMEOUT && s.done == 2);
    cancel = 0;
    s.until_ms = plat_mono_ms() - 1;
    MP_CHECK(mp_https_sink_put(&s, "cd", 2) == MP_E_TIMEOUT && s.done == 2);
    plat_fs_close(&f);
    (void)plat_file_remove(p);
    /* the update hands its stop flag to the fetch, and mp_update_cancel sets it */
    MP_CHECK(fresh_dir("cancel"));
    serve(B1, N1);
    MP_CHECK(start("beta", "0.9", 0) == MP_OK);
    MP_CHECK(F.cancel != NULL && *F.cancel == 0 && !mp_update_fetching(&U));
    mp_update_cancel(&U);
    MP_CHECK(*F.cancel != 0);
}

static void test_versions(void)
{
    static const struct { const char *a, *b; int newer; } V[] = {
        { "1.0.0-beta2", "1.0.0-beta1.1", 1 }, { "1.0.0-beta1.1", "1.0.0-beta1", 1 }, { "1.0.0-beta1", "1.0.0-beta1", 0 },
        { "1.0.0-beta1", "5.5.15", 1 },   /* the 1.0 line follows 5.5 (mt_ver_newer) */
        { "5.5.15", "1.0.0", 0 }, { "1.0.0-beta10", "1.0.0-beta9", 1 },
        { "1.0.1", "1.0.0-beta9", 1 }, { "1.0.0", "1.0.0-beta9", 1 }, { "1.0.0-beta9", "1.0.0", 0 },
        { "1.0.0-beta1.1", "1.0.0-beta2", 0 }, { "1.0.0-beta1.1", "5.5.15", 1 }, { "1.0.0-dev", "1.0.0-beta1", 0 }, { "1.0", "1.0.0", 0 }, { "", "1.0", 0 }, { "1.0", "", 1 },
        /* the rows of tests/ver-order.txt (the table every comparator is held to: stable 1.0.0 above its betas, never a step back) */
        { "1.0.0", "1.0.0-beta5", 1 }, { "1.0.0-beta5", "1.0.0", 0 }, { "1.0.0-beta6", "1.0.0-beta5", 1 }, { "1.0.0-beta5", "1.0.0-beta6", 0 },
        { "1.0.0", "1.0.0", 0 }, { "1.0.1", "1.0.0", 1 }, { "1.0.1-beta1", "1.0.0", 1 }, { "1.0.1", "1.0.1-beta1", 1 }, { "1.0.0", "1.0.1-beta1", 0 },
        { "1.0.0-beta5", "5.5.15", 1 }, { "1.0.0", "5.5.15", 1 }, { "5.5.15", "1.0.0-beta5", 0 }, { "5.5.10", "5.5.9", 1 }, { "5.5.9", "5.5.10", 0 },
    };
    for (size_t i = 0; i < sizeof V / sizeof *V; i++)
        MP_CHECK(mp_update_ver_newer(V[i].a, V[i].b) == V[i].newer);
}

static void test_urls(void)
{
    static const struct { const char *url; int ok; } T[] = {
        { MP_UPDATE_BASE_BETA MP_UPDATE_OFFER_ASSET, 1 }, { MP_UPDATE_BASE_STABLE MP_UPDATE_BUNDLE_ASSET, 1 },
        { "https://release-assets.githubusercontent.com/github-production-release-asset/1/2?sp=r&sig=abc", 1 },
        { "https://objects.githubusercontent.com/x", 1 }, { "HTTPS://GitHub.com/x", 1 },
        { "http://github.com/x", 0 }, { "https://github.com:8443/x", 0 }, { "https://user@github.com/x", 0 },
        { "https://github.com.evil.example/x", 0 }, { "https://evil.example/github.com/x", 0 }, { "https://github.com", 0 },
        { "https://github.com/a b", 0 }, { "https://github.com/\x7f", 0 }, { "ftp://github.com/x", 0 }, { "", 0 },
    };
    for (size_t i = 0; i < sizeof T / sizeof *T; i++)
        MP_CHECK(mp_https_url_ok(T[i].url) == T[i].ok);
    MP_CHECK(!mp_https_url_ok(NULL));
}

int main(void)
{
    uint8_t secret[64];
    fx_key(0, secret, PUB);
    if (t_tmpdir(ROOT, sizeof ROOT) != 0)
        return 1;
    N1 = make(B1, 3, "beta", "NET-3");
    N2 = make(B2, 4, NULL, "NET-4");
    MP_CHECK(N1 > 0 && N2 > 0);
    test_versions();
    test_urls();
    test_beta_staged();
    test_verify_staged();
    test_channels_never_cross();
    test_seq_per_channel();
    test_running_version();
    test_nothing_there();
    test_bad_bundle_counted();
    test_off_and_once();
    test_switch_drops_other_staged();
    test_installed_by_package();
    test_cut_clears_progress();
    test_periodic();
    test_hold();
    test_backoff();
    test_hold_cuts_download();
    test_failed_once_per_run();
    test_staged_survives_failed_download();
    test_newest_replaces_staged();
    test_download_ends();
    MP_CHECK(plat_fs_remove_tree(ROOT) == MP_OK);
    return mp_test_done("test_update");
}
