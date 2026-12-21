/* Bundles packed by the C# packer (UpdateBundle.Pack and PackNative, tests/golden/bundle.txt, made by tests/golden/gen) are
 * opened, scanned and identified by bundle.c: the two sides of the format cannot drift apart without one of them failing. */
#include "mp_test.h"
#include "golden.h"
#include "../bundle.h"
#include "../mp_err.h"
#include <stdlib.h>
#ifdef _WIN32
#include "t_os.h"
#define strstr t_strstr   /* the freestanding libc has no strstr and no atoll */
#define atoll(s) strtoll((s), NULL, 10)
#endif

static mp_bundle B;
static uint8_t PUB[32], DATA[64 * 1024];
static char LINE[GOLDEN_LINE];

typedef struct { const uint8_t *d; size_t n; } mem;
static int rd_mem(void *ctx, uint64_t off, void *buf, size_t len)
{
    const mem *m = ctx;
    if (off + len > m->n)
        return MP_E_FORMAT;
    memcpy(buf, m->d + off, len);
    return MP_OK;
}

static void one(char **w)
{
    const char *name = w[1];
    int format = atoi(w[2]), abi = atoi(w[4]), dry = atoi(w[5]);
    long long seq = atoll(w[3]);
    int n = golden_hex(w[7], DATA, sizeof DATA);
    char id[65];
    MP_CHECK(n > 0);
    if (n <= 0)
        return;
    if (format != MP_BUNDLE_FORMAT_NATIVE) {   /* what the live relays write (928f724): signed and well formed, and refused here */
        MP_CHECK(mp_bundle_open(&B, DATA, (size_t)n, PUB) == MP_E_FORMAT && strstr(B.why, "unsupported manifest format") != NULL);
        return;
    }
    mem m = { DATA, (size_t)n };
    MP_CHECK(mp_bundle_open(&B, DATA, (size_t)n, PUB) == MP_OK);
    MP_CHECK(B.format == format && B.seq == seq && B.abi == (uint32_t)abi && B.dry_run == dry && strcmp(B.version, "1.2.3") == 0);
    MP_CHECK(B.total_length == (uint64_t)n);
    MP_CHECK(B.has_net == (strcmp(name, "native_mod_only") != 0));
    MP_CHECK(B.has_loader == (strcmp(name, "native_both") == 0 || strcmp(name, "native_beta") == 0));
    MP_CHECK(strcmp(B.channel, strcmp(name, "native_beta") == 0 ? "beta" : "stable") == 0);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, NULL, 1u << 30) == MP_OK);
    mp_bundle_id_hex(&B, id);
    MP_CHECK(strcmp(id, w[6]) == 0);
    /* the same bundle with one byte of the last file changed: the hash does not hold */
    DATA[n - 1] ^= 1;
    MP_CHECK(mp_bundle_open(&B, DATA, (size_t)n, PUB) == MP_OK);
    MP_CHECK(mp_bundle_scan(&B, rd_mem, &m, NULL, 1u << 30) == MP_E_FORMAT);
    DATA[n - 1] ^= 1;
    /* another key: refused at the signature */
    uint8_t other[32];
    memcpy(other, PUB, 32);
    other[0] ^= 1;
    MP_CHECK(mp_bundle_open(&B, DATA, (size_t)n, other) == MP_E_AUTH);
}

int main(void)
{
    FILE *f = fopen("tests/golden/bundle.txt", "r");
    int bundles = 0, have_pub = 0;
    if (!f) {
        fprintf(stderr, "tests/golden/bundle.txt missing\n");
        return 1;
    }
    while (fgets(LINE, sizeof LINE, f)) {
        char *w[10];
        int n = golden_words(LINE, w, 10);
        if (n == 2 && strcmp(w[0], "pub") == 0)
            have_pub = golden_hex(w[1], PUB, sizeof PUB) == 32;
        else if (n == 8 && strcmp(w[0], "bundle") == 0 && have_pub) {
            one(w);
            bundles++;
        }
    }
    fclose(f);
    MP_CHECK(have_pub && bundles == 6);
    printf("bundle.txt: %d bundles from the C# packer (the relay format ones refused)\n", bundles);
    return mp_test_done("test_bundle_golden");
}
