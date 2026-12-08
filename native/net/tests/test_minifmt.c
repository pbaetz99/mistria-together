/* AP3: win/minifmt.c, the vsnprintf of the freestanding Windows build. Fixed expectations on every OS; on Linux also a sweep of
 * flags x width x precision x conversion against the host libc, so the Windows build prints what the Linux build prints. */
#include "../win/minifmt.c"
#include "mp_test.h"
#include <string.h>

static int fmt(char *buf, size_t cap, const char *f, ...)
{
    va_list ap;
    va_start(ap, f);
    int n = mp_vsnprintf(buf, cap, f, ap);
    va_end(ap);
    return n;
}

#define EQ(expect, ...) do { char b_[128]; int n_ = fmt(b_, sizeof b_, __VA_ARGS__); \
    MP_CHECK(strcmp(b_, expect) == 0 && n_ == (int)strlen(expect)); } while (0)

static void fixed(void)
{
    EQ("a 5 -7 b", "a %d %i b", 5, -7);
    EQ("4294967295 ff FF 0", "%u %x %X %u", 4294967295u, 255u, 255u, 0u);
    EQ("-2147483648", "%d", (int)(-2147483647 - 1));
    EQ("18446744073709551615 -9223372036854775807", "%llu %lld", 18446744073709551615ull, -9223372036854775807ll);
    EQ("123456789012", "%zu", (size_t)123456789012ull);
    EQ("44 -1 255", "%hhd %hd %hhu", (int)300, (int)65535, (unsigned)511);
    EQ("[   42][42   ][00042][+42][ 42]", "[%5d][%-5d][%05d][%+d][% d]", 42, 42, 42, 42, 42);
    EQ("[  0042][0042]", "[%6.4d][%.4u]", 42, 42u);
    EQ("[][]", "[%.0d][%.0x]", 0, 0u);   /* zero with precision 0 prints nothing */
    MP_CHECK(fmt(NULL, 0, "[%*d]", -2147483647 - 1, 7) == 4098);   /* INT_MIN (as a number: no limits.h in the Windows build) as the width: capped at 4096, left-justified, no overflow */
    EQ("[ab][abc    ][   abc]", "[%.2s][%-7s][%*s]", "abcdef", "abc", 6, "abc");
    EQ("[x][  y]", "[%c][%3c]", 'x', 'y');
    EQ("50%", "%d%%", 50);
    EQ("(null)", "%s", (const char *)0);
    EQ("(nil)", "%p", (void *)0);
    EQ("0x1f", "%p", (void *)(uintptr_t)0x1f);
    EQ("%q %", "%q %", 1);               /* unknown conversion and a cut-off one print as written */
    EQ("%5", "%5");

    char b[16];
    MP_CHECK(fmt(b, 6, "%s", "hello world") == 11 && strcmp(b, "hello") == 0);   /* cut at cap - 1, the full length is returned */
    MP_CHECK(fmt(b, 1, "%d", 12345) == 5 && b[0] == 0);
    MP_CHECK(fmt(b, 0, "%d", 12345) == 5);                                       /* cap 0: nothing written */
    MP_CHECK(fmt(NULL, 0, "abc") == 3);
    char big[300];
    memset(big, 'a', sizeof big - 1);
    big[sizeof big - 1] = 0;
    MP_CHECK(fmt(b, sizeof b, "%s", big) == 299 && strlen(b) == 15);
    MP_CHECK(fmt(b, sizeof b, "%99999d", 1) > 0);                                /* absurd width is capped, not looped for ever */
}

#ifndef _WIN32
#include <limits.h>
#include <stdio.h>

static void sweep(void)
{
    static const char *const flags[] = { "", "-", "0", "+", " ", "-+", "0+", "- " };
    static const char *const widths[] = { "", "1", "5", "12" };
    static const char *const precs[] = { "", ".0", ".1", ".3", ".8" };
    static const int ints[] = { 0, 1, -1, 42, -42, 2147483647, INT_MIN };
    static const unsigned uints[] = { 0, 1, 255, 4096, 4294967295u };
    static const char *const strs[] = { "", "a", "abc", "abcdefgh" };
    int mismatches = 0, cases = 0;
    char want[256], got[256], f[32];
    for (size_t a = 0; a < sizeof flags / sizeof *flags; a++)
        for (size_t w = 0; w < sizeof widths / sizeof *widths; w++)
            for (size_t p = 0; p < sizeof precs / sizeof *precs; p++) {
                for (const char *conv = "di"; *conv; conv++)
                    for (size_t v = 0; v < sizeof ints / sizeof *ints; v++) {
                        snprintf(f, sizeof f, "<%%%s%s%s%c>", flags[a], widths[w], precs[p], *conv);
                        snprintf(want, sizeof want, f, ints[v]);
                        fmt(got, sizeof got, f, ints[v]);
                        cases++;
                        if (strcmp(want, got)) {
                            mismatches++;
                            fprintf(stderr, "format %s of %d: libc '%s', minifmt '%s'\n", f, ints[v], want, got);
                        }
                    }
                for (const char *conv = "uxX"; *conv; conv++)
                    for (size_t v = 0; v < sizeof uints / sizeof *uints; v++) {
                        snprintf(f, sizeof f, "<%%%s%s%s%c>", flags[a], widths[w], precs[p], *conv);
                        snprintf(want, sizeof want, f, uints[v]);
                        fmt(got, sizeof got, f, uints[v]);
                        cases++;
                        if (strcmp(want, got)) {
                            mismatches++;
                            fprintf(stderr, "format %s of %u: libc '%s', minifmt '%s'\n", f, uints[v], want, got);
                        }
                    }
                if (strpbrk(flags[a], "0+ "))
                    continue;   /* 0, + and space on %s are undefined in C */
                for (size_t v = 0; v < sizeof strs / sizeof *strs; v++) {
                    snprintf(f, sizeof f, "<%%%s%s%ss>", flags[a], widths[w], precs[p]);
                    snprintf(want, sizeof want, f, strs[v]);
                    fmt(got, sizeof got, f, strs[v]);
                    cases++;
                    if (strcmp(want, got)) {
                        mismatches++;
                        fprintf(stderr, "format %s of '%s': libc '%s', minifmt '%s'\n", f, strs[v], want, got);
                    }
                }
            }
    printf("test_minifmt: %d sweep cases against libc\n", cases);
    MP_CHECK(cases > 1000 && mismatches == 0);
}
#endif

int main(void)
{
    fixed();
#ifndef _WIN32
    sweep();
#endif
    return mp_test_done("test_minifmt");
}
