/* Windows build only (make test-win): the freestanding runtime of win/rt_win.c. The libc subset it supplies (memcpy, memmove,
 * memset, memcmp, str*), __chkstk for frames over one page, and the /GS cookie that mp_rt_init draws. */
#include "../../tests/mp_test.h"
#include <stdint.h>
#include <string.h>

extern uintptr_t __security_cookie;

static unsigned char a[1024], b[1024];

static void fill(unsigned char *p, size_t n, unsigned seed)
{
    for (size_t i = 0; i < n; i++)
        p[i] = (unsigned char)(seed + i * 7u);
}

static void test_mem(void)
{
    int bad = 0;
    /* memcpy and memset: every length 0..300 from every start offset 0..7, the bytes next to the range stay as they were */
    for (size_t off = 0; off < 8; off++)
        for (size_t n = 0; n <= 300; n++) {
            fill(a, sizeof a, 1);
            fill(b, sizeof b, 99);
            memcpy(b + off, a + off, n);
            for (size_t i = 0; i < 330; i++) {
                unsigned char want = i >= off && i < off + n ? (unsigned char)(1 + i * 7u) : (unsigned char)(99 + i * 7u);
                bad += b[i] != want;
            }
            memset(b + off, 0xA5, n);
            for (size_t i = 0; i < 330; i++)
                bad += b[i] != (i >= off && i < off + n ? 0xA5 : (unsigned char)(99 + i * 7u));
        }
    MP_CHECK(bad == 0);

    /* memmove: every overlap (source below, above, equal to the destination) against a copy made without overlap */
    bad = 0;
    for (int shift = -40; shift <= 40; shift++)
        for (size_t n = 0; n <= 100; n += (n < 8 ? 1 : 13)) {
            fill(a, sizeof a, 5);
            unsigned char *src = a + 200, *dst = a + 200 + shift;
            fill(b, sizeof b, 5);
            memmove(dst, src, n);
            for (size_t i = 0; i < n; i++)
                bad += dst[i] != (unsigned char)(5 + (200 + i) * 7u);
            bad += memcmp(a, b, 160) != 0 || memcmp(a + 400, b + 400, 200) != 0;   /* outside the touched span */
        }
    MP_CHECK(bad == 0);
    MP_CHECK(memmove(a, b, 0) == a && memcpy(a, b, 0) == a && memset(a, 0, 0) == a);
    /* the direction flag is back to "up" after a backward move: the next forward copy still works */
    fill(a, 64, 1);
    memmove(a + 8, a, 40);
    memcpy(b, a + 8, 8);
    MP_CHECK(b[0] == 1 && b[7] == (unsigned char)(1 + 7 * 7u));
}

static void test_str(void)
{
    MP_CHECK(memcmp("abc", "abd", 3) < 0 && memcmp("abd", "abc", 3) > 0 && memcmp("abc", "abd", 2) == 0 && memcmp("", "x", 0) == 0);
    MP_CHECK(memcmp("\x80", "\x7f", 1) > 0);   /* bytes compare unsigned */
    MP_CHECK(strlen("") == 0 && strlen("hello") == 5);
    MP_CHECK(strnlen("hello", 3) == 3 && strnlen("hi", 9) == 2 && strnlen("hello", 0) == 0);
    MP_CHECK(strcmp("a", "a") == 0 && strcmp("a", "b") < 0 && strcmp("b", "a") > 0 && strcmp("a", "ab") < 0 && strcmp("\xff", "a") > 0);
    const char *s = "a/b/c";
    MP_CHECK(strchr(s, '/') == s + 1 && strchr(s, 'c') == s + 4 && strchr(s, 'z') == NULL && strchr(s, 0) == s + 5);
    MP_CHECK(strncmp("abc", "abd", 3) < 0 && strncmp("abd", "abc", 3) > 0 && strncmp("abc", "abd", 2) == 0 && strncmp("a", "b", 0) == 0);
    MP_CHECK(strncmp("ab", "abc", 5) < 0 && strncmp("abc", "ab", 5) > 0 && strncmp("ab", "ab", 5) == 0 && strncmp("\xff", "a", 1) > 0);
    MP_CHECK(strncmp("ab\0x", "ab\0y", 4) == 0);   /* stops at the first NUL, like the standard one */
    MP_CHECK(strrchr(s, '/') == s + 3 && strrchr(s, 'a') == s && strrchr(s, 'z') == NULL && strrchr(s, 0) == s + 5 && strrchr("", '/') == NULL);
    char d[8];
    memset(d, 'x', sizeof d);
    MP_CHECK(strncpy(d, "ab", 5) == d && memcmp(d, "ab\0\0\0xxx", 8) == 0);   /* padded with NULs up to n, not beyond */
    memset(d, 'x', sizeof d);
    strncpy(d, "abcdef", 3);
    MP_CHECK(memcmp(d, "abcxxxxx", 8) == 0);   /* no terminator when the source is longer, like the standard one */
}

/* frames over one page go through __chkstk: the pages must be reached in order or the guard page is skipped (crash) */
static __attribute__((noinline)) unsigned big_frame(volatile unsigned *seed, unsigned kilobytes)
{
    volatile unsigned char buf[96 * 1024];
    unsigned n = kilobytes * 1024u;
    if (n > sizeof buf)
        n = sizeof buf;
    for (unsigned i = 0; i < n; i += 1024u)
        buf[i] = (unsigned char)(*seed + i);
    buf[n - 1] = 7;
    unsigned sum = buf[n - 1];
    for (unsigned i = 0; i < n; i += 1024u)
        sum += buf[i];
    return sum;
}

static void test_stack(void)
{
    volatile unsigned seed = 3;
    unsigned want = 7;
    for (unsigned i = 0; i < 90 * 1024u; i += 1024u)
        want += (unsigned char)(3 + i);
    MP_CHECK(big_frame(&seed, 90) == want);   /* touches 90 pages that were never used before */
    MP_CHECK(big_frame(&seed, 1) == big_frame(&seed, 1));
}

static void test_cookie(void)
{
    /* mp_rt_init ran before main: not the compiler's default, not zero, top 16 bits zero (a string overflow cannot copy it) */
    MP_CHECK(__security_cookie != 0 && __security_cookie != 0x00002B992DDFA232ull);
    MP_CHECK((__security_cookie >> 48) == 0);
}

int main(void)
{
    test_mem();
    test_str();
    test_stack();
    test_cookie();
    return mp_test_done("test_rtwin");
}
