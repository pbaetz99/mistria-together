/* AP1: error names, log formatting and cutting, buffer pool, limit sanity. */
#include "../mp_err.h"
#include "../mp_limits.h"
#include "../mp_log.h"
#include "../mp_pool.h"
#include "mp_test.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(MP_MAX_UDP_MESSAGE_BYTES == 1048577u, "1 MiB + 1 like the relay");
_Static_assert(MP_PREAUTH_MAX_BYTES < MP_SNAPSHOT_CHUNK_BYTES, "pre-auth packets stay below one chunk");
_Static_assert(MP_UPDATE_CHUNK_BYTES * MP_UPDATE_WINDOW_CHUNKS < 64u * 1024u, "one update window fits a small buffer");

static char last[MP_LOG_LINE_MAX + 8];
static int calls, last_level;
static void sink(void *ctx, int level, const char *line)
{
    (void)ctx;
    calls++;
    last_level = level;
    strncpy(last, line, sizeof last - 1);
}

static void test_err(void)
{
    MP_CHECK(strcmp(mp_err_name(MP_OK), "ok") == 0);
    MP_CHECK(strcmp(mp_err_name(MP_E_LIMIT), "limit") == 0);
    MP_CHECK(strcmp(mp_err_name(MP_E_STOPPED), "stopped") == 0);
    MP_CHECK(strcmp(mp_err_name(-13), "unknown") == 0);
    MP_CHECK(strcmp(mp_err_name(5), "unknown") == 0);
    MP_CHECK(strcmp(mp_err_name(-2147483647 - 1), "unknown") == 0);
}

static void test_log(void)
{
    mp_log lg = { sink, NULL, MP_LOG_INFO };
    mp_logf(&lg, MP_LOG_DEBUG, "hidden %d", 1);
    MP_CHECK(calls == 0);
    mp_logf(&lg, MP_LOG_WARN, "peer %s sent %u bytes", "x", 12u);
    MP_CHECK(calls == 1 && last_level == MP_LOG_WARN && strcmp(last, "peer x sent 12 bytes") == 0);
    char big[2000];
    memset(big, 'a', sizeof big - 1);
    big[sizeof big - 1] = 0;
    mp_logf(&lg, MP_LOG_ERROR, "%s", big);
    MP_CHECK(calls == 2 && strlen(last) == MP_LOG_LINE_MAX - 1 && strcmp(last + MP_LOG_LINE_MAX - 4, "...") == 0);
    mp_log none = { NULL, NULL, 0 };
    mp_logf(&none, MP_LOG_ERROR, "dropped");
    mp_logf(NULL, MP_LOG_ERROR, "dropped");
    MP_CHECK(calls == 2);
}

static void test_pool(void)
{
    MP_CHECK(mp_pool_bytes(0, 4) == 0 && mp_pool_bytes(16, 0) == 0);
    MP_CHECK(mp_pool_bytes(UINT32_MAX, 2) == 0 || mp_pool_bytes(UINT32_MAX, 2) > 0);   /* no overflow trap */
    MP_CHECK(mp_pool_bytes(UINT32_MAX - 2u, 1) == 0);                                  /* rounding would overflow */
    size_t n = mp_pool_bytes(900, 4);
    MP_CHECK(n == 4u * (912u + 5u));
    void *mem = aligned_alloc(MP_POOL_ALIGN, (n + 15u) & ~(size_t)15u);
    mp_pool p;
    MP_CHECK(mp_pool_init(&p, mem, n - 1, 900, 4) == MP_E_ARG);
    MP_CHECK(mp_pool_init(&p, (uint8_t *)mem + 1, n, 900, 4) == MP_E_ARG);
    MP_CHECK(mp_pool_init(&p, mem, n, 900, 4) == MP_OK && mp_pool_free(&p) == 4);
    void *b[5];
    for (int i = 0; i < 4; i++)
        b[i] = mp_pool_get(&p);
    MP_CHECK(b[0] == mem && b[1] == (uint8_t *)mem + 912);
    for (int i = 0; i < 4; i++)
        memset(b[i], 0xab, 900);   /* ASan: every block is writable over its full size */
    b[4] = mp_pool_get(&p);
    MP_CHECK(b[4] == NULL && p.exhausted == 1 && mp_pool_free(&p) == 0);
    MP_CHECK(mp_pool_put(&p, (uint8_t *)b[1] + 1) == MP_E_ARG);
    MP_CHECK(mp_pool_put(&p, (uint8_t *)mem + 4 * 912) == MP_E_ARG);   /* past the last block: free stack */
    MP_CHECK(mp_pool_put(&p, &p) == MP_E_ARG);
    MP_CHECK(mp_pool_put(&p, NULL) == MP_E_ARG);
    MP_CHECK(mp_pool_put(&p, b[2]) == MP_OK && mp_pool_put(&p, b[2]) == MP_E_ARG);   /* double put */
    MP_CHECK(mp_pool_free(&p) == 1 && mp_pool_get(&p) == b[2]);
    for (int i = 0; i < 4; i++)
        MP_CHECK(mp_pool_put(&p, b[i]) == MP_OK);
    MP_CHECK(mp_pool_free(&p) == 4);
    free(mem);
}

int main(void)
{
    test_err();
    test_log();
    test_pool();
    return mp_test_done("test_base");
}
