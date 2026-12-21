/* chan_dual.c: the net part follows the channel the mod speaks (S16b). The memory channel is the default; a mod that falls back
 * to the files (at its start or while it runs) is followed there, the partner's newest side goes after it, and mp_status.json
 * says which channel is in use. A loader without the memory channel leaves only the files. Fake loader core: a queue. */
#define _GNU_SOURCE
#include "../chan_dual.h"
#include "../mp_err.h"
#include "mp_test.h"
#include "t_os.h"

static char root[256];
static char P[PLAT_PATH_MAX];
static const char *path(const char *rel) { snprintf(P, sizeof P, "%s/%s", root, rel); return P; }
static int put_file(const char *rel, const char *text) { return plat_file_write_atomic(path(rel), text, strlen(text), 0); }
static char got[4096];
static const char *slurp(const char *rel)
{
    long n = plat_file_read(path(rel), got, sizeof got - 1);
    got[n > 0 ? n : 0] = 0;
    return n < 0 ? NULL : got;
}

/* the loader's channel core: game -> net messages queued, net -> game the last one kept */
static char game_q[8][256];
static int q_head, q_n, puts_n;
static char last_put[512];
static int f_take(void *ctx, uint8_t *dst, uint32_t cap)
{
    (void)ctx;
    if (!q_n)
        return 0;
    int n = (int)strlen(game_q[q_head]);
    if ((uint32_t)n > cap)
        return -1;
    memcpy(dst, game_q[q_head], (size_t)n);
    q_head = (q_head + 1) % 8;
    q_n--;
    return n;
}
static int f_put(void *ctx, const uint8_t *src, uint32_t len)
{
    (void)ctx;
    if (len >= sizeof last_put)   /* a piece of a long one: only its start is kept */
        len = sizeof last_put - 1;
    memcpy(last_put, src, len);
    last_put[len] = 0;
    puts_n++;
    return 0;
}
static void game_says(const char *m) { snprintf(game_q[(q_head + q_n++) % 8], 256, "%s", m); }

static char logged[512];
static void sink(void *ctx, int level, const char *line) { (void)ctx; (void)level; snprintf(logged, sizeof logged, "%s", line); }
static const mp_log LOG = { sink, NULL, MP_LOG_DEBUG };

static mp_files F;
static mp_file_ch FS;
static mp_mem_ch MS;
static mp_dual_ch DS;
static mp_ch chf, chm, ch;
static uint64_t now = 1000;

static void tick(void) { now += MP_FILES_POLL_MS; ch.ops->tick(&ch, now); }
static int recv_is(int kind, const char *want)
{
    const uint8_t *m = NULL;
    long n = ch.ops->recv(&ch, kind, &m);
    return want ? n == (long)strlen(want) && memcmp(m, want, (size_t)n) == 0 : n == 0;
}
static int status_chan_is(const char *want)
{
    char key[64];
    snprintf(key, sizeof key, "\"chan\":\"%s\"", want);
    return mp_status_write(&F) == MP_OK && slurp("mp_status.json") && t_strstr(got, key) != NULL;
}
static int send_text(const char *t) { return ch.ops->send(&ch, (const uint8_t *)t, (uint32_t)strlen(t)); }

static void setup(int with_mem)
{
    q_head = q_n = puts_n = 0;
    last_put[0] = logged[0] = 0;
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), with_mem ? "mem" : "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&FS, &chf, &F) == MP_OK);
    if (with_mem)
        MP_CHECK(mp_mem_ch_init(&MS, &chm, NULL, f_take, f_put, 32700u) == MP_OK);
    MP_CHECK(mp_dual_ch_init(&DS, &ch, &chf, with_mem ? &chm : NULL, &F, &LOG) == MP_OK);
}

/* the default: the memory channel; the partner's side goes there, not into remote.json */
static void test_mem_default(void)
{
    setup(1);
    MP_CHECK(strcmp(ch.name, "mem") == 0 && status_chan_is("mem") && t_strstr(got, "\"mem\":true"));
    game_says("s1.0/1|{\"t\":1}");
    game_says("c1.0/1|{\"mode\":\"host\",\"seq\":1}");
    tick();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":1}") && recv_is(MP_CH_CONTROL, "{\"mode\":\"host\",\"seq\":1}"));
    MP_CHECK(send_text("{\"players\":[]}") == MP_OK && strcmp(last_put, "r1.0/1|{\"players\":[]}") == 0);
    MP_CHECK(!t_exists(path("remote.json")));
    /* files left from a run before, or written while the game runs, are not read while the memory channel is there */
    MP_CHECK(put_file("mp_control.json", "{\"mode\":\"off\",\"seq\":9}") == MP_OK && put_file("out.json", "{\"t\":9}") == MP_OK);
    tick();
    MP_CHECK(recv_is(MP_CH_CONTROL, NULL) && recv_is(MP_CH_STATE, NULL) && strcmp(ch.name, "mem") == 0 && status_chan_is("mem"));
    MP_CHECK(send_text("{\"players\":[1]}") == MP_OK && strcmp(last_put, "r2.0/1|{\"players\":[1]}") == 0);
    MP_CHECK(plat_file_remove(path("mp_control.json")) == MP_OK && plat_file_remove(path("out.json")) == MP_OK);
}

/* a loader without the memory channel (or one that did not start): only the files, as before */
static void test_no_mem(void)
{
    setup(0);
    MP_CHECK(strcmp(ch.name, "file") == 0 && status_chan_is("file") && t_strstr(got, "\"mem\"") == NULL);
    MP_CHECK(send_text("{\"players\":[]}") == MP_OK && slurp("remote.json") && strcmp(got, "{\"players\":[]}") == 0);
    MP_CHECK(mp_dual_ch_init(&DS, &ch, NULL, NULL, &F, &LOG) == MP_E_ARG);
    ch.ops->clear(&ch);
}

int main(void)
{
    MP_CHECK(t_tmpdir(root, sizeof root) == 0);
    test_mem_default();
    test_no_mem();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK);
    return mp_test_done("test_chan_dual");
}
