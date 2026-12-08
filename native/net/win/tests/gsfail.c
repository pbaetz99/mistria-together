/* Windows build only (make test-win): overflows a stack buffer on purpose. With /GS the epilogue sees the cookie changed and the
 * process ends at once (fast fail, exit code 0xC0000409); "survived" on the console means the stack protector does not work. */
#include "../../tests/mp_test.h"
#include <string.h>

static __attribute__((noinline)) void smash(const char *src, size_t n)
{
    char buf[16];
    memcpy(buf, src, n);
    __asm__ volatile("" : : "r"(buf) : "memory");   /* the buffer is used: not optimised away */
}

int main(void)
{
    char big[64];
    memset(big, 'A', sizeof big);
    smash(big, sizeof big);
    printf("survived\n");
    return 0;
}
