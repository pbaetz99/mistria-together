/* Send queue of one class, see lnl_ring.h. */
#include "lnl_ring.h"
#include "mp_err.h"
#include <string.h>

void lnl_ring_init(lnl_ring *r, uint8_t *mem, uint32_t cap)
{
    memset(r, 0, sizeof *r);
    r->buf = mem;
    r->cap = cap;
}

void lnl_ring_reset(lnl_ring *r)
{
    r->head = r->used = r->sent = 0;
    r->part = r->total = r->id = 0;
    r->open = 0;
}

static void copy_in(lnl_ring *r, uint32_t off, const uint8_t *src, uint32_t n)
{
    off %= r->cap;
    uint32_t first = r->cap - off < n ? r->cap - off : n;
    memcpy(r->buf + off, src, first);
    memcpy(r->buf, src + first, n - first);
}

static void copy_out(const lnl_ring *r, uint32_t off, uint8_t *dst, uint32_t n)
{
    off %= r->cap;
    uint32_t first = r->cap - off < n ? r->cap - off : n;
    memcpy(dst, r->buf + off, first);
    memcpy(dst + first, r->buf, n - first);
}

int lnl_ring_put(lnl_ring *r, const uint8_t *msg, uint32_t len)
{
    if (len == 0 || !msg)
        return MP_E_ARG;
    uint64_t need = 4ull + len;
    if (need > r->cap)
        return MP_E_LIMIT;
    if (need > r->cap - r->used)
        return MP_E_FULL;
    uint8_t hdr[4] = { (uint8_t)len, (uint8_t)(len >> 8), (uint8_t)(len >> 16), (uint8_t)(len >> 24) };
    uint32_t tail = (r->head + r->used) % r->cap;
    copy_in(r, tail, hdr, 4);
    copy_in(r, tail + 4, msg, len);
    r->used += (uint32_t)need;
    return MP_OK;
}

int lnl_ring_pump(lnl_ring *r, lnl_chan *c, uint16_t *frag_id, int may_start)
{
    if (r->used == 0)
        return LNL_PUMP_NONE;
    uint8_t hdr[4];
    copy_out(r, r->head, hdr, 4);
    uint32_t len = (uint32_t)hdr[0] | (uint32_t)hdr[1] << 8 | (uint32_t)hdr[2] << 16 | (uint32_t)hdr[3] << 24;
    uint32_t take;
    uint8_t *dst;
    if (!r->open && len <= LNL_SINGLE_MAX) {
        take = len;
        if (!(dst = lnl_chan_reserve(c, take, NULL)))
            return LNL_PUMP_NO_ROOM;
    } else {
        if (!r->open) {
            if (!may_start)
                return LNL_PUMP_NONE;
            r->total = (uint16_t)((len + LNL_FRAG_MAX - 1u) / LNL_FRAG_MAX);   /* len <= 1 MiB + 1: at most about 1035 */
            r->id = (*frag_id)++;
            r->part = 0;
            r->sent = 0;
        }
        take = len - r->sent < LNL_FRAG_MAX ? len - r->sent : LNL_FRAG_MAX;
        lnl_frag f = { r->id, r->part, r->total };
        if (!(dst = lnl_chan_reserve(c, take, &f)))
            return LNL_PUMP_NO_ROOM;
        r->open = 1;
    }
    copy_out(r, r->head + 4u + r->sent, dst, take);
    r->sent += take;
    r->part++;
    if (r->sent == len) {
        r->head = (r->head + 4u + len) % r->cap;
        r->used -= 4u + len;
        r->sent = 0;
        r->open = 0;
    }
    return LNL_PUMP_SENT;
}
