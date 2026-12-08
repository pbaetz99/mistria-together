/* Fixed-size buffer pool over memory the owner hands in once at start (plan 1.2 "Feste Speicherbudgets"). After mp_pool_init
 * there is no allocation: get returns NULL when all blocks are out (the caller drops and counts, never waits), put checks that
 * the pointer is one of ours and currently out. Not thread-safe: one owner thread per pool (README.md, thread rules). */
#ifndef MP_POOL_H
#define MP_POOL_H
#include <stddef.h>
#include <stdint.h>

#define MP_POOL_ALIGN 16u

typedef struct mp_pool {
    uint8_t  *blocks;       /* count blocks of block_size bytes, MP_POOL_ALIGN-aligned */
    uint32_t *free_stack;   /* indices of free blocks, free_top of them valid */
    uint8_t  *out;          /* 1 = block handed out */
    uint32_t  block_size, count, free_top;
    uint32_t  exhausted;    /* get calls that found no block */
} mp_pool;

/* Bytes of memory mp_pool_init needs for count blocks of block_size (rounded up to MP_POOL_ALIGN); 0 if that overflows. */
size_t mp_pool_bytes(uint32_t block_size, uint32_t count);

/* mem must be MP_POOL_ALIGN-aligned and at least mp_pool_bytes(block_size, count) long. MP_OK, or MP_E_ARG. */
int mp_pool_init(mp_pool *p, void *mem, size_t mem_size, uint32_t block_size, uint32_t count);

void *mp_pool_get(mp_pool *p);
/* MP_OK, or MP_E_ARG if ptr is not a block of this pool or not handed out (double put); the pool is unchanged then. */
int mp_pool_put(mp_pool *p, void *ptr);
uint32_t mp_pool_free(const mp_pool *p);

#endif
