/* AP2: plat_random when the OS generator fails (plan 4.1 c): error and short read give MP_E_RANDOM with the buffer wiped,
 * EINTR is retried. getrandom is replaced for this program only (the test binary's definition wins over libc's). */
#define _GNU_SOURCE
#include "../mp_err.h"
#include "../plat.h"
#include "mp_test.h"
#include <errno.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static int mode, calls;   /* 0 real, 1 EIO, 2 short read, 3 one EINTR then real */

ssize_t getrandom(void *buf, size_t len, unsigned flags)
{
    calls++;
    if (mode == 1) {
        errno = EIO;
        return -1;
    }
    if (mode == 2) {
        memset(buf, 0x77, len / 2);
        return (ssize_t)(len / 2);
    }
    if (mode == 3 && calls == 1) {
        errno = EINTR;
        return -1;
    }
    return syscall(SYS_getrandom, buf, len, flags);
}

int main(void)
{
    unsigned char b[32], zero[32] = { 0 };
    memset(b, 0x55, sizeof b);
    mode = 1;
    MP_CHECK(plat_random(b, sizeof b) == MP_E_RANDOM && memcmp(b, zero, sizeof b) == 0);
    memset(b, 0x55, sizeof b);
    mode = 2;
    MP_CHECK(plat_random(b, sizeof b) == MP_E_RANDOM && memcmp(b, zero, sizeof b) == 0);
    mode = 3;
    calls = 0;
    MP_CHECK(plat_random(b, sizeof b) == MP_OK && calls == 2 && memcmp(b, zero, sizeof b) != 0);
    mode = 0;
    calls = 0;
    MP_CHECK(plat_random(b, sizeof b) == MP_OK && calls == 1);
    return mp_test_done("test_plat_random");
}
