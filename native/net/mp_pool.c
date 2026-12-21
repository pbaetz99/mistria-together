#include "mp_pool.h"
#include "mp_err.h"
#include <string.h>

static uint32_t round_block(uint32_t block_size)
{
    return block_size > UINT32_MAX - (MP_POOL_ALIGN - 1u) ? 0u : (block_size + MP_POOL_ALIGN - 1u) & ~(MP_POOL_ALIGN - 1u);
}

size_t mp_pool_bytes(uint32_t block_size, uint32_t count)
{
    uint32_t bs = round_block(block_size);
    size_t per = (size_t)bs + sizeof(uint32_t) + 1u;   /* block, free stack entry, out flag */
    if (bs == 0 || count == 0 || per < bs || count > SIZE_MAX / per)
        return 0;
    return per * count;
}

int mp_pool_init(mp_pool *p, void *mem, size_t mem_size, uint32_t block_size, uint32_t count)
{
    size_t need = mp_pool_bytes(block_size, count);
    if (!p || !mem || need == 0 || mem_size < need || ((uintptr_t)mem & (MP_POOL_ALIGN - 1u)))
        return MP_E_ARG;
    p->block_size = round_block(block_size);
    p->count = count;
    p->blocks = mem;
    p->free_stack = (uint32_t *)(p->blocks + (size_t)p->block_size * count);
    p->out = (uint8_t *)(p->free_stack + count);
    for (uint32_t i = 0; i < count; i++)
        p->free_stack[i] = count - 1u - i;   /* block 0 comes out first */
    memset(p->out, 0, count);
    p->free_top = count;
    p->exhausted = 0;
    return MP_OK;
}

void *mp_pool_get(mp_pool *p)
{
    if (!p || p->free_top == 0) {
        if (p)
            p->exhausted++;
        return NULL;
    }
    uint32_t i = p->free_stack[--p->free_top];
    p->out[i] = 1;
    return p->blocks + (size_t)i * p->block_size;
}

int mp_pool_put(mp_pool *p, void *ptr)
{
    if (!p || !ptr || (uintptr_t)ptr < (uintptr_t)p->blocks)
        return MP_E_ARG;
    uintptr_t off = (uintptr_t)ptr - (uintptr_t)p->blocks;   /* integer compare: ptr may be any pointer */
    if (off % p->block_size || off / p->block_size >= p->count || !p->out[off / p->block_size])
        return MP_E_ARG;
    uint32_t i = (uint32_t)(off / p->block_size);
    p->out[i] = 0;
    p->free_stack[p->free_top++] = i;
    return MP_OK;
}

uint32_t mp_pool_free(const mp_pool *p)
{
    return p ? p->free_top : 0;
}
