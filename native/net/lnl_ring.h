/* Send queue of one class: whole messages waiting to be cut into LiteNetLib packets (udp_lnl.c). A byte ring of [u32 length][bytes],
 * the head message is cut into one packet (up to LNL_SINGLE_MAX bytes) or into fragments of LNL_FRAG_MAX bytes, one packet per
 * lnl_ring_pump call. No allocation: the owner gives the memory. Not thread-safe. */
#ifndef MP_LNL_RING_H
#define MP_LNL_RING_H
#include "lnl_chan.h"

typedef struct lnl_ring {
    uint8_t *buf;
    uint32_t cap, head, used;      /* bytes; head = offset of the oldest message */
    uint32_t sent;                 /* bytes of the head message already in packets */
    uint16_t part, total, id;      /* fragment state of the head message while open */
    uint8_t  open;                 /* 1 = the head message is partly sent as fragments */
} lnl_ring;

enum { LNL_PUMP_NO_ROOM = -1, LNL_PUMP_NONE = 0, LNL_PUMP_SENT = 1 };

void lnl_ring_init(lnl_ring *r, uint8_t *mem, uint32_t cap);
void lnl_ring_reset(lnl_ring *r);                          /* drops everything */
/* MP_OK, MP_E_FULL (not now), MP_E_LIMIT (4 + len > cap: never), MP_E_ARG (len 0). */
int  lnl_ring_put(lnl_ring *r, const uint8_t *msg, uint32_t len);
static inline int lnl_ring_empty(const lnl_ring *r) { return r->used == 0; }
/* Puts the next packet of the head message into c. LNL_PUMP_SENT; LNL_PUMP_NONE (empty, or the head message is large and
 * may_start is 0); LNL_PUMP_NO_ROOM (window or pool full: stop for now). *frag_id is the per-peer fragment id counter. */
int  lnl_ring_pump(lnl_ring *r, lnl_chan *c, uint16_t *frag_id, int may_start);

#endif
