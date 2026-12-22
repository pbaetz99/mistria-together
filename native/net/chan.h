/* The channel between the mod and the net part (plan docs/PLAN-V6-INPROCESS.md 1.2 and section 2 "File channel", AP15a and AP22):
 * what the relay did with out.json, mp_control.json and remote.json. Two channels behind one interface:
 *   "file"  files.c: the mod's files in its data folder, looked at every MP_FILES_POLL_MS, remote.json written atomically
 *   "mem"   chan.c:  the loader's memory channel (mp_host.chan_take / chan_put, ../common/channel.h), long messages in pieces
 * The session above only sees mp_ch. Net thread only; nothing blocks or allocates after init; results are mp_err.h codes.
 * mp_status.json and the snapshot files stay files with either channel (files.h).
 *
 * Memory channel, the format the mod side (mp_channel_*, S16b) speaks too. One channel message is one piece, text without NUL
 * and 0x1e, at most chan_msg_max bytes:
 *
 *     <kind><seq>.<i>/<n>|<bytes>        a piece        "s7.0/2|{\"player_id\":..."
 *     a<seq>.<i>                         an ack         "a7.0"
 *
 *   kind  's' the mod's state (out.json) and 'c' its control (mp_control.json), mod to net part;
 *         'r' the partner's side (remote.json), net part to mod; no bytes = no partner any more (the file would be gone).
 *   seq   decimal uint32, the sender's number of this message; i piece number from 0, n pieces in all (both decimal).
 *   Pieces of one message come in order with nothing of the same kind in between, and are cut between UTF-8 characters.
 *   A control message is always one piece (at most MP_CH_CONTROL_MAX bytes). It has no ack, and the core drops it without a
 *   word when MP_CHAN_SLOTS newer messages come before the net part looks (a file would lie there, a message does not). So
 *   the mod sends its current control again, same text and same "seq" inside, whenever the drop count in the slot head goes
 *   up, and about once a second anyway; the same "seq" twice changes nothing here (mp_auto_step keeps).
 * The receiver drops the whole message and counts it when a piece comes out of order or twice, belongs to another seq, names
 * another n, or the bytes add up to more than MP_MAX_JSON_BYTES; it then waits for the next piece 0. A piece 0 always starts
 * over, also over a whole state nobody fetched yet (not counted: out.json written again before anyone looked).
 * Flow: the channel core keeps MP_CHAN_SLOTS (8) messages per direction and drops the oldest. A message of one piece is sent at
 * once (the newest wins). Of a longer one at most MP_CH_WINDOW pieces may be without an ack; the receiver acks every piece it
 * took. A sender whose acks stop for MP_CH_STALL_MS gives the message up and goes on with the next one (new seq). */
#ifndef MP_CHAN_H
#define MP_CHAN_H
#include "mp_limits.h"
#include <stddef.h>
#include <stdint.h>

enum { MP_CH_STATE = 0, MP_CH_CONTROL = 1, MP_CH_KINDS = 2 };   /* what the mod sends: out.json, mp_control.json */

#define MP_CH_CONTROL_MAX 16384u   /* bytes of one mp_control.json (mp_control: three texts of at most 255 characters) */
#define MP_CH_WINDOW      4u       /* pieces of a long message without an ack: half the core's ring, the other half is for acks */
#define MP_CH_STALL_MS    2000u
#define MP_CH_HDR_MAX     40u      /* kind, three uint32 in decimal, '.', '/', '|' = 34 at most */
#define MP_CH_MSG_MIN     256u     /* smallest chan_msg_max the memory channel takes */
#define MP_CH_PIECE_BUF   65536u   /* and the largest: the Linux core has 65 524, Windows 32 700 */

typedef struct mp_ch mp_ch;

typedef struct mp_ch_ops {
    /* One round of bounded work: look at the files, or empty the memory channel and feed waiting pieces. now_ms is plat_mono_ms(). */
    void (*tick)(mp_ch *c, uint64_t now_ms);
    /* The mod's newest whole message of kind (MP_CH_*) that was not handed out yet: its length (> 0) and *msg, which stays
     * valid until the next tick; 0 = nothing new. Call it for every kind after every tick: a message left lying is replaced
     * by a newer one, and one handed out does not come again (the relay read out.json anew every round: a session that
     * holds a state back keeps its own copy). The bytes are unchecked (the caller parses: PlayerState, mp_control_parse).
     * The last control stays in the channel's buffer with its join code: the session wipes the channel state when it stops,
     * together with mp_auto. MP_E_ARG. */
    long (*recv)(mp_ch *c, int kind, const uint8_t **msg);
    /* Hands the partner's side (the relay's remote.json text) to the mod. MP_OK; MP_E_LIMIT (longer than MP_MAX_JSON_BYTES);
     * MP_E_AGAIN (memory channel: a long message is still on its way, offer the newest again next round); MP_E_FORMAT (memory
     * channel: NUL or 0x1e in the text); MP_E_IO. The file channel does not write a text again that remote.json already holds;
     * the memory channel sends every call, so the session offers a text only when it changed. len 0 means "no partner" to
     * the memory channel and an empty remote.json to the file channel: use clear for that. */
    int  (*send)(mp_ch *c, const uint8_t *json, uint32_t len);
    /* The session ended: the mod must not see the old partner any more (AutoRelay deletes remote.json). */
    void (*clear)(mp_ch *c);
} mp_ch_ops;

struct mp_ch {
    const mp_ch_ops *ops;
    void *state;           /* mp_file_ch (files.h) or mp_mem_ch */
    const char *name;      /* "file" or "mem": the chan field of mp_status.json */
};

/* ---- the memory channel (chan.c) ---- */
typedef struct mp_mem_ch {
    void *ctx;                                                  /* mp_host.ctx */
    int (*take)(void *ctx, uint8_t *dst, uint32_t cap);         /* mp_host.chan_take */
    int (*put)(void *ctx, const uint8_t *src, uint32_t len);    /* mp_host.chan_put */
    uint32_t msg_max;                                           /* mp_host.chan_msg_max */
    /* in: the state being put together, and the last whole control message */
    uint32_t in_seq, in_n, in_next, in_len, ctl_len;
    uint8_t  in_open, in_ready, ctl_ready;
    /* out: the long message on its way */
    uint8_t  out_flight, out_fresh;
    uint32_t out_seq, out_n, out_i, out_acked, out_off, out_len;
    uint64_t out_progress_ms, now_ms;
    uint32_t bad, stalled;                                      /* messages dropped on the way in, given up on the way out */
    uint8_t  ctl[MP_CH_CONTROL_MAX];
    uint8_t  piece[MP_CH_PIECE_BUF];                            /* one channel message, either way */
    uint8_t  in[MP_MAX_JSON_BYTES];
    uint8_t  out[MP_MAX_JSON_BYTES];
} mp_mem_ch;

/* s is about 2.2 MiB from the memory mpnet_start took. MP_OK; MP_E_ARG (a pointer missing, msg_max below MP_CH_MSG_MIN or
 * above MP_CH_PIECE_BUF). */
int mp_mem_ch_init(mp_mem_ch *s, mp_ch *out, void *ctx, int (*take)(void *, uint8_t *, uint32_t),
                   int (*put)(void *, const uint8_t *, uint32_t), uint32_t msg_max);

#endif
