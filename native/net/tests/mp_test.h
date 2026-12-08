/* Minimal test helper for native/net/tests/test_*.c: each test is its own program with main(); MP_CHECK counts failures and
 * goes on, return mp_test_done("name") from main. make test runs every test with ASan/UBSan, make tsan with TSan. */
#ifndef MP_TEST_H
#define MP_TEST_H
#include <stdio.h>

static int mp_test_checks, mp_test_failed;

#define MP_CHECK(cond) do { mp_test_checks++; if (!(cond)) { mp_test_failed++; \
    fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__, #cond); } } while (0)

static inline int mp_test_done(const char *name)
{
    printf("%s: %d checks, %d failed\n", name, mp_test_checks, mp_test_failed);
    return mp_test_failed ? 1 : 0;
}
#endif
