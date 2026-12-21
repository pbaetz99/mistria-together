/* The one reliable channel of LiteNetLib 2.0.0 that the relay uses (ReliableOrdered, channel 0 = channelId 2; ReliableChannel.cs),
 * wire-equal in both directions: window 64, sequence numbers modulo 32768, ack packets of 13 bytes with a bit per window slot,
 * resend after a delay, fragments (id, part, total) of up to 1014 bytes. Internal to udp_lnl.c;
 * a separate file so tests and the fuzzer can drive it without sockets. No allocation: packet blocks come from an mp_pool the owner
 * shares among its channels, a message of many fragments is assembled in the one buffer the owner gives (none before the proof).
 * Not thread-safe: one owner thread.
 *
 * Receive is pull-based: lnl_chan_rx files a datagram into its window slot (and sets its ack bit), lnl_chan_next hands out the next
 * message in order as a view into the held block. The view stays valid until the next call of any lnl_chan_ function on this channel.
 * A slot is not freed before its messages were taken, so a reader that does not read stalls the sender through the window (no ack
 * for what does not fit) instead of losing data. */
#ifndef MP_LNL_CHAN_H
#define MP_LNL_CHAN_H
#include "mp_pool.h"
#include <stddef.h>
#include <stdint.h>

#define LNL_WINDOW        64u
#define LNL_MAX_SEQ       32768u
#define LNL_BLOCK         1440u                  /* pool block: one datagram of at most LNL_MAX_DATAGRAM bytes */
#define LNL_MAX_DATAGRAM  1432u                  /* PossibleMtu max: 1500 - 68 */
#define LNL_CHANNEL_ID    2u                     /* channel 0 * 4 + ReliableOrdered */
#define LNL_HDR           4u                     /* property + sequence + channel id */
#define LNL_FRAG_HDR      6u                     /* fragment id, part, total */
#define LNL_MTU           1024u                  /* MTU discovery is off: every LiteNetLib peer of the relay stays at its first MTU */
#define LNL_SINGLE_MAX    (LNL_MTU - LNL_HDR)                      /* 1020: larger messages are fragmented */
#define LNL_FRAG_MAX      (LNL_MTU - LNL_HDR - LNL_FRAG_HDR)       /* 1014 */
#define LNL_ACK_BYTES     (LNL_HDR + (LNL_WINDOW - 1u) / 8u + 2u)  /* 13 */
#define LNL_MAX_FRAGMENTS 65535u                 /* NetManager.MaxFragmentsCount */
#define LNL_ASM_SLOTS     2u                     /* messages assembled at once: another thread of the relay may send between fragments */

/* LiteNetLib packet properties as the shipped LiteNetLib.dll 2.0.0 numbers them (no ReliableMerged; the source checkout has one
 * and numbers everything after Channeled one higher). Low 5 bits of byte 0; bits 5-6 connection number, bit 7 fragmented) */
enum {
    LNL_P_UNRELIABLE, LNL_P_CHANNELED, LNL_P_ACK, LNL_P_PING, LNL_P_PONG, LNL_P_CONNECT_REQUEST,
    LNL_P_CONNECT_ACCEPT, LNL_P_DISCONNECT, LNL_P_UNCONNECTED, LNL_P_MTU_CHECK, LNL_P_MTU_OK, LNL_P_BROADCAST, LNL_P_MERGED,
    LNL_P_SHUTDOWN_OK, LNL_P_PEER_NOT_FOUND, LNL_P_INVALID_PROTOCOL, LNL_P_NAT, LNL_P_EMPTY, LNL_P_TOTAL
};

enum { LNL_BAD = -1 };                           /* the partner broke the protocol: end the link */

typedef struct lnl_frag { uint16_t id, part, total; } lnl_frag;

typedef struct lnl_chan {
    mp_pool *pool;
    uint8_t *asm_buf[LNL_ASM_SLOTS];             /* NULL: fragments are a violation (before the proof) */
    uint32_t asm_cap;
    uint8_t  conn_num, win;                      /* connection number of the header; usable window (4 before the proof, 64 after) */
    /* send */
    uint16_t tx_next, tx_start;
    uint8_t *tx_blk[LNL_WINDOW];
    uint16_t tx_len[LNL_WINDOW];
    uint64_t tx_time[LNL_WINDOW];
    uint8_t  tx_sent[LNL_WINDOW];
    /* receive */
    uint16_t rx_next, rx_start;                  /* next sequence to deliver, ack window start */
    uint8_t  must_ack, taken;
    struct { uint32_t len; uint16_t id, part, total; uint8_t on; } asm_slot[LNL_ASM_SLOTS];
    uint8_t  acks[(LNL_WINDOW - 1u) / 8u + 2u];  /* bit per slot, 9 bytes */
    uint8_t  ack_pkt[LNL_ACK_BYTES];
    uint8_t *rx_blk[LNL_WINDOW];
    uint16_t rx_len[LNL_WINDOW];
} lnl_chan;

/* win: 1..LNL_WINDOW. asm_buf: LNL_ASM_SLOTS buffers of asm_cap bytes, or NULL (asm_cap 0). The channel starts empty at sequence 0. */
void lnl_chan_init(lnl_chan *c, mp_pool *pool, uint8_t conn_num, unsigned win, uint8_t *const asm_buf[LNL_ASM_SLOTS], uint32_t asm_cap);
/* Gives every block back and starts over at sequence 0 (win and buffers stay). */
void lnl_chan_reset(lnl_chan *c);
void lnl_chan_set_window(lnl_chan *c, unsigned win);
/* Forgets every received packet past the message in hand (blocks and ack bits); the partner resends what was real (PF-12). */
void lnl_chan_drop_ahead(lnl_chan *c);

/* A Channeled or Ack datagram of this connection, length checked by the caller (property, size >= header, fragment
 * header present, len <= LNL_MAX_DATAGRAM). 0: handled or harmlessly ignored; 1: a data packet was dropped because the window or
 * the pool had no room (counted by the caller, the partner will resend). */
int lnl_chan_rx(lnl_chan *c, const uint8_t *pkt, size_t len);

/* The next message in order: 1 (*msg, *len filled), 0 none yet, LNL_BAD (fragment rules broken or more than LNL_ASM_SLOTS messages open: end the link). */
int lnl_chan_next(lnl_chan *c, const uint8_t **msg, uint32_t *len);

/* Free window slots now (0 when the window or the pool is full). */
unsigned lnl_chan_room(const lnl_chan *c);
unsigned lnl_chan_inflight(const lnl_chan *c);
/* Creates the next outgoing packet and returns the room for payload bytes (payload at most LNL_SINGLE_MAX, or LNL_FRAG_MAX with f);
 * NULL when there is no room. The packet is sent by the next lnl_chan_out. */
uint8_t *lnl_chan_reserve(lnl_chan *c, uint32_t payload, const lnl_frag *f);

/* What to put on the wire now: first an ack packet when one is due, then each packet never sent or last sent resend_ms ago.
 * Call until NULL; *len is the datagram length. The pointer is valid until the next lnl_chan_ call. */
const uint8_t *lnl_chan_out(lnl_chan *c, uint64_t now, uint32_t resend_ms, size_t *len);

#endif
