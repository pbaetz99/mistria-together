/* libFuzzer target for the buffer pool: each input byte is one operation (get, put of a held block, put of a foreign or
 * shifted pointer). Invariant: free + held == count, and no block is handed out twice. */
#include "../mp_err.h"
#include "../mp_pool.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define BLOCKS 8u
#define SIZE   100u

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static _Alignas(MP_POOL_ALIGN) uint8_t mem[BLOCKS * (112u + 5u)], other[64];
    mp_pool p;
    if (mp_pool_init(&p, mem, sizeof mem, SIZE, BLOCKS) != MP_OK)
        abort();
    uint8_t *held[BLOCKS];
    uint32_t n = 0;
    for (size_t i = 0; i < size; i++) {
        uint8_t op = data[i] & 3u, arg = data[i] >> 2;
        if (op == 0) {
            uint8_t *b = mp_pool_get(&p);
            if (b) {
                for (uint32_t k = 0; k < n; k++)
                    if (held[k] == b)
                        abort();
                memset(b, 0x5a, SIZE);
                held[n++] = b;
            } else if (n != BLOCKS) {
                abort();
            }
        } else if (op == 1 && n) {
            uint32_t k = arg % n;
            if (mp_pool_put(&p, held[k]) != MP_OK)
                abort();
            held[k] = held[--n];
        } else if (op == 2) {
            uint8_t *q = mem + arg * 8u;   /* hits the block starts 0, 112, 224, 336, 448 and misaligned ones */
            if (mp_pool_put(&p, q) == MP_OK) {   /* only block starts that are out may succeed */
                uint32_t k = 0;
                while (k < n && held[k] != q)
                    k++;
                if (k == n)
                    abort();
                held[k] = held[--n];
            }
        } else if (op == 3) {
            if (mp_pool_put(&p, other + arg) != MP_E_ARG)
                abort();
        }
        if (mp_pool_free(&p) + n != BLOCKS)
            abort();
    }
    return 0;
}
