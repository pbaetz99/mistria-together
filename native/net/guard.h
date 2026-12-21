/* The guards of the C# relay as fixed-size C (plan AP9/AP7, S11): HandshakeGuard, WrongCodeTally, PlayerBindings and
 * SnapshotRequestGate, bit-equal in their decisions to relay/MistriaTogether.Relay/Networking/HandshakeGuard.cs, WrongCodeTally.cs
 * and PeerGuards.cs (the tests in tests/test_guard.c are the C# tests, ported). Integer arithmetic only: a bucket counts
 * milli-tokens (sender 1 per ms, host 5 per ms), so the double arithmetic of the C# class gives the same decisions.
 * Nothing allocates; every table is a fixed array in the owner's state; every loop is bounded by its table size. Not thread-safe:
 * the net thread owns all of it. Times are plat_mono_ms() milliseconds. No address and no code ever reaches a log line. */
#ifndef MP_GUARD_H
#define MP_GUARD_H
#include "mp_log.h"
#include "plat.h"
#include <stddef.h>
#include <stdint.h>

/* --- who is asking: IPv4 address, an IPv4-mapped IPv6 address as plain IPv4, else the /64 network (RelayListener.SenderOf) */
typedef struct mp_sender_key { uint8_t b[9]; } mp_sender_key;   /* [0] = 4 or 6, then 8 bytes (IPv4: 4 used, rest 0) */
void mp_sender_key_of(mp_sender_key *k, const plat_addr *a);

/* --- HandshakeGuard */
#define MP_GUARD_MAX_SENDERS   4096u
enum { MP_GUARD_ALLOW = 0, MP_GUARD_DROP = 1, MP_GUARD_REFUSE = 2 };   /* Drop: no answer at all; Refuse: locked out sender */

typedef struct mp_guard_sender {
    mp_sender_key key;
    uint8_t  misses, rounds;                 /* rounds saturates at 255, only 0 and the lock table index matter */
    uint32_t tokens;                         /* milli-tokens, at most 2000 */
    uint64_t refilled, last_seen, last_miss, locked_until;
} mp_guard_sender;

typedef struct mp_guard {
    const mp_log *log;                       /* may be NULL */
    uint64_t seed;                           /* hash key: chosen at start, so forged addresses cannot be made to collide */
    uint32_t cap, used;                      /* senders allowed (<= MP_GUARD_MAX_SENDERS) and held */
    uint32_t host_tokens;                    /* milli-tokens, at most 10000 */
    uint64_t next_sweep, host_refilled, host_locked_until, host_window_start, host_slow_start;
    uint32_t host_misses, host_slow_misses;
    uint8_t  host_rounds, started;
    uint16_t free_top;
    uint16_t free_slot[MP_GUARD_MAX_SENDERS];
    uint16_t index[2u * MP_GUARD_MAX_SENDERS];   /* open addressing, slot + 1, 0 = empty; backward-shift deletion */
    mp_guard_sender slot[MP_GUARD_MAX_SENDERS];
} mp_guard;

/* max_senders 0 = MP_GUARD_MAX_SENDERS. seed from plat_random (any value works for tests). */
void mp_guard_init(mp_guard *g, const mp_log *log, uint64_t seed, uint32_t max_senders);
/* Once per connection request (UDP) or Hello (Steam); spends a token of the sender and of the host. */
int  mp_guard_begin(mp_guard *g, const mp_sender_key *who, uint64_t now);
void mp_guard_failed(mp_guard *g, const mp_sender_key *who, uint64_t now);      /* the sender did not prove the code */
void mp_guard_succeeded(mp_guard *g, const mp_sender_key *who);                 /* it did: its lockouts and the host's end */
uint32_t mp_guard_senders(const mp_guard *g);

/* --- WrongCodeTally: refusals per host (SteamID, 0 for the one UDP host); a blocked host is asked no more */
#define MP_TALLY_SLOTS 32u
#define MP_TALLY_MAX   3u
typedef struct mp_tally { uint64_t host[MP_TALLY_SLOTS]; uint8_t count[MP_TALLY_SLOTS]; } mp_tally;   /* count 0 = free */
void mp_tally_init(mp_tally *t);
int  mp_tally_record(mp_tally *t, uint64_t host);     /* counts one more refusal (Steam: any end after our Auth); 1 once the host reached MP_TALLY_MAX */
int  mp_tally_blocked(const mp_tally *t, uint64_t host);
void mp_tally_clear(mp_tally *t, uint64_t host);

/* --- PlayerBindings: which connection owns which player id (UTF-8, at most 64 UTF-16 units, so at most 192 bytes) */
#define MP_PB_SLOTS   8u
#define MP_PB_ID_MAX  192u
enum { MP_BIND_OK = 0, MP_BIND_REBOUND, MP_BIND_INVALID, MP_BIND_MISMATCH, MP_BIND_DUPLICATE, MP_BIND_FULL };
typedef struct mp_pb_entry { uint8_t used; uint8_t len; uint32_t owner; char id[MP_PB_ID_MAX]; } mp_pb_entry;
typedef struct mp_bindings {
    mp_pb_entry by_id[MP_PB_SLOTS];      /* id -> owner */
    mp_pb_entry by_owner[MP_PB_SLOTS];   /* owner -> id (a loser of BindLocal keeps its entry, like the C# dictionaries) */
} mp_bindings;
void mp_bindings_init(mp_bindings *b);
int  mp_bindings_bind(mp_bindings *b, uint32_t owner, const char *id, size_t len);
int  mp_bindings_bind_local(mp_bindings *b, uint32_t owner, const char *id, size_t len);   /* MP_BIND_OK, _INVALID or _FULL */
/* Length of the id released into out (cap MP_PB_ID_MAX), or -1 when the owner held none or lost it to the local player. */
int  mp_bindings_release(mp_bindings *b, uint32_t owner, char *out, size_t cap);

/* --- SnapshotRequestGate: one snapshot at a time, a minimum gap between them (measured from the end) */
typedef struct mp_snap_gate { uint64_t last; uint32_t min_ms; uint8_t busy, has_last; } mp_snap_gate;
void mp_snap_gate_init(mp_snap_gate *g, uint32_t min_ms);
int  mp_snap_gate_begin(mp_snap_gate *g, uint64_t now);
void mp_snap_gate_end(mp_snap_gate *g, uint64_t now);

#endif
