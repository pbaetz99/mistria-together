/* zipcheck.c: a whole archive of stored entries passes, with and without zip64 end records and in small steps; every kind of
 * damage is found; what cannot be summed is counted; a file changed at any byte is refused or read within its bounds. */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat.h"
#include "../zipcheck.h"
#include "mp_test.h"
#include "t_os.h"
#include "zip_fixture.h"

#define ENTRIES 6u
#define ENTRY 5000u
static uint8_t ZIP[ZFX_LEN(ENTRIES, ENTRY, 1) + 64], IO[MP_ZIPCHECK_IO_MIN];
static char root[256], P[PLAT_PATH_MAX];
static size_t AT[ZFX_MAX_ENTRIES];
static mp_zipcheck Z;

static void put(size_t n) { MP_CHECK(plat_file_write_atomic(P, ZIP, n, 0) == MP_OK); }
static int check(uint64_t budget, unsigned *calls)
{
    int rc = mp_zipcheck_open(&Z, P, IO, sizeof IO);
    unsigned n = 0;
    if (rc == MP_OK)
        do {
            rc = mp_zipcheck_step(&Z, IO, sizeof IO, budget);
            n++;
        } while (rc == MP_E_AGAIN && n < 1000000);
    mp_zipcheck_close(&Z);
    if (calls)
        *calls = n;
    return rc;
}

static void test_whole(void)
{
    unsigned calls = 0;
    for (int zip64 = 0; zip64 < 2; zip64++) {
        size_t n = zfx_build(ZIP, sizeof ZIP, 'a', ENTRIES, ENTRY, zip64, AT);
        MP_CHECK(n == ZFX_LEN(ENTRIES, ENTRY, zip64));
        put(n);
        MP_CHECK(check(1u << 20, &calls) == MP_OK && Z.entries == ENTRIES && Z.skipped == 0 && calls == 1);
        MP_CHECK(check(700, &calls) == MP_OK && Z.entries == ENTRIES && calls > ENTRIES * ENTRY / 700 / 2);   /* in steps, the same answer */
    }
    size_t n = zfx_build(ZIP, sizeof ZIP, 'a', 0, 0, 0, AT);   /* an empty archive is a whole one */
    put(n);
    MP_CHECK(n == 22 && check(1000, NULL) == MP_OK && Z.entries == 0);
    n = zfx_build(ZIP, sizeof ZIP, 'a', ENTRIES, ENTRY, 0, AT);   /* a comment after the end record */
    ZIP[n - 2] = 5;
    memcpy(ZIP + n, "hello", 5);
    put(n + 5);
    MP_CHECK(check(1u << 20, NULL) == MP_OK && Z.entries == ENTRIES);
}

static void test_damage(void)
{
    size_t n = zfx_build(ZIP, sizeof ZIP, 'a', ENTRIES, ENTRY, 1, AT), cd = AT[ENTRIES - 1] + ENTRY;
    ZIP[AT[3] + 77] ^= 1;   /* one bit of one entry */
    put(n);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT && Z.why && t_strstr(Z.why, "checksum"));
    ZIP[AT[3] + 77] ^= 1;
    put(n - 1);             /* cut off */
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    put(n / 2);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT && t_strstr(Z.why, "end record"));
    memset(ZIP + n, 'x', 5);   /* bytes after the end record that it does not name as its comment */
    put(n + 5);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    put(10);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    put(0);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    ZIP[cd + 49 + 42] ^= 8; /* the second entry starts elsewhere */
    put(n);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    ZIP[cd + 49 + 42] ^= 8;
    zfx_le(ZIP + cd + 2 * 49 + 24, 0x7fffffffu, 4);   /* an entry longer than the file */
    zfx_le(ZIP + cd + 2 * 49 + 20, 0x7fffffffu, 4);
    put(n);
    MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
    snprintf(P, sizeof P, "%s/none.zip", root);
    MP_CHECK(mp_zipcheck_open(&Z, P, IO, sizeof IO) == MP_E_AGAIN && Z.f.h < 0);
    MP_CHECK(mp_zipcheck_open(&Z, P, IO, 100) == MP_E_ARG);
    MP_CHECK(mp_zipcheck_step(&Z, IO, sizeof IO, 100) == MP_E_ARG);   /* not open */
    snprintf(P, sizeof P, "%s/a.zip", root);
}

static void test_not_summed(void)
{
    size_t n = zfx_build(ZIP, sizeof ZIP, 'a', ENTRIES, ENTRY, 1, AT), cd = AT[ENTRIES - 1] + ENTRY;
    zfx_le(ZIP + cd + 49 + 10, 8, 2);        /* deflated: its bytes are not looked at */
    ZIP[AT[1] + 9] ^= 1;
    zfx_le(ZIP + cd + 2 * 49 + 8, 1, 2);     /* encrypted */
    put(n);
    MP_CHECK(check(1u << 20, NULL) == MP_OK && Z.entries == ENTRIES && Z.skipped == 2);
}

/* Every offset and length in the file is untrusted: any single changed byte ends in MP_OK or MP_E_FORMAT, never in a read
 * outside the buffers (ASan in make test) or a loop without end. */
static void test_any_byte(void)
{
    size_t n = zfx_build(ZIP, sizeof ZIP, 'a', 4, 16, 1, AT);
    unsigned calls = 0;
    for (size_t i = 0; i < n; i++)
        for (unsigned bit = 0; bit < 8; bit += 3) {
            ZIP[i] ^= (uint8_t)(1u << bit);
            put(n);
            int rc = check(4096, &calls);
            MP_CHECK((rc == MP_OK || rc == MP_E_FORMAT) && calls < 100);
            if (i >= AT[1] && i < AT[1] + 16)
                MP_CHECK(rc == MP_E_FORMAT);   /* inside an entry's bytes: always found */
            ZIP[i] ^= (uint8_t)(1u << bit);
        }
}

int main(void)
{
    if (t_tmpdir(root, sizeof root) != 0) {
        fprintf(stderr, "cannot create a test folder\n");
        return 1;
    }
    snprintf(P, sizeof P, "%s/a.zip", root);
    test_whole();
    test_damage();
    test_not_summed();
    test_any_byte();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK && !t_exists(root));
    return mp_test_done("test_zipcheck");
}
