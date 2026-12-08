/* zipcheck.c: a whole archive of stored entries passes, with and without zip64 end records and in small steps; deflated entries
 * are inflated and summed; every kind of damage is found; what cannot be summed is counted; a file changed at any byte is refused
 * or read within its bounds. */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat.h"
#include "../zipcheck.h"
#include "mp_test.h"
#include "t_os.h"
#include "zip_fixture.h"
#include "deflate_fixture.h"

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
    zfx_le(ZIP + cd + 49 + 10, 99, 2);       /* a method that is neither stored nor deflated: its bytes are not looked at */
    ZIP[AT[1] + 9] ^= 1;
    zfx_le(ZIP + cd + 2 * 49 + 8, 1, 2);     /* encrypted */
    put(n);
    MP_CHECK(check(1u << 20, NULL) == MP_OK && Z.entries == ENTRIES && Z.skipped == 2);
}

/* Entry 2 becomes a deflated one, as the entries MOMI adds to assets.zip are: the stream lies where the entry's bytes were, the
 * directory names method 8, the packed length, and the length and CRC-32 of what comes out. */
static void deflated(const dfx_vec *v, uint32_t packed, uint32_t size)
{
    size_t d = AT[ENTRIES - 1] + ENTRY + 2 * 49;
    memcpy(ZIP + AT[2], v->z, v->zn);
    zfx_le(ZIP + d + 10, 8, 2);
    zfx_le(ZIP + d + 16, v->crc, 4);
    zfx_le(ZIP + d + 20, packed, 4);
    zfx_le(ZIP + d + 24, size, 4);
}

static void test_deflated(void)
{
    for (unsigned k = 0; k < DFX_COUNT; k++) {
        const dfx_vec *v = &DFX[k];
        size_t n = zfx_build(ZIP, sizeof ZIP, 'a', ENTRIES, ENTRY, 1, AT);
        unsigned calls = 0;
        MP_CHECK(v->zn + 1 < ENTRY);
        deflated(v, (uint32_t)v->zn, v->n);
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_OK && Z.entries == ENTRIES && Z.skipped == 0);
        MP_CHECK(check(700, &calls) == MP_OK && Z.skipped == 0 && calls > 10);   /* in steps, the same answer */
        if (Z.skipped || check(1u << 20, NULL) != MP_OK)
            printf("  %s: not inflated\n", v->name);
        ZIP[AT[ENTRIES - 1] + ENTRY + 2 * 49 + 16] ^= 1;   /* the checksum the directory names */
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT && t_strstr(Z.why, "checksum"));
        deflated(v, (uint32_t)v->zn, v->n - 1);   /* more comes out than the directory says, or less */
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
        deflated(v, (uint32_t)v->zn, v->n + 1);
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
        deflated(v, (uint32_t)v->zn - 1, v->n);   /* the stream is cut off, or a byte follows its end */
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
        deflated(v, (uint32_t)v->zn + 1, v->n);
        put(n);
        MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
        deflated(v, (uint32_t)v->zn, v->n);
        for (size_t i = 0; i < v->zn; i++) {
            ZIP[AT[2] + i] ^= 0xff;   /* a damaged byte of the stream is always found */
            put(n);
            MP_CHECK(check(1u << 20, NULL) == MP_E_FORMAT);
            ZIP[AT[2] + i] ^= (uint8_t)(0xff ^ (1u << (i % 8)));   /* one bit: found, or a bit that means nothing; never a read past a buffer (ASan) */
            put(n);
            int rc = check(1u << 20, &calls);
            MP_CHECK((rc == MP_OK || rc == MP_E_FORMAT) && calls < 100);
            ZIP[AT[2] + i] ^= (uint8_t)(1u << (i % 8));
        }
    }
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
    test_deflated();
    test_any_byte();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK && !t_exists(root));
    return mp_test_done("test_zipcheck");
}
