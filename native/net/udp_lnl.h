/* UDP transport: the subset of LiteNetLib 2.0.0 that the C# relay uses, wire-compatible in both roles (plan AP9, section 3).
 * Version string "momi-mp-udp/3" (PF-12: udp/2 of RelayMessages.cs UdpVersion plus sealed datagrams after the proof, see
 * udp_int.h; a udp/2 peer is refused as a version mismatch). One reliable ordered channel (channel 0, channelId 2) with window 64,
 * acks, resends and fragments up to MP_MAX_UDP_MESSAGE_BYTES, connect request/accept/reject, ping/pong, timeouts, disconnect.
 * Received: every packet kind LiteNetLib sends with the relay's settings (channeled, merged, ack, ping, pong,
 * connect, disconnect, shutdown-ok), nothing else is answered. Sent: only what is needed (no merging, MTU stays 1024).
 * The proof of the join code (handshake.c) and the guards (guard.c) run inside, so the session sees a peer only after the proof.
 *
 * Before the proof (plan section 3 "Pre-Auth", R5): at most MP_PREAUTH_MAX_PEERS peers and MP_PREAUTH_MAX_PER_SENDER per sender,
 * MP_PREAUTH_TIMEOUT_MS to prove, datagrams of at most MP_PREAUTH_MAX_BYTES, no fragments, a reorder window of PREAUTH_WINDOW
 * packets; the 1 MiB buffers belong to the proven peer only. Nothing allocates after mp_udp_init: all memory comes from one block
 * the caller hands in (mp_udp_mem_bytes), packet blocks from an mp_pool. A full queue drops and counts, nothing waits.
 * Everything runs on the one net thread. Not wired into the session before S17: no effect until then. */
#ifndef MP_UDP_LNL_H
#define MP_UDP_LNL_H
#include "guard.h"
#include "mp_log.h"
#include "session.h"

#define MP_UDP_VERSION         "momi-mp-udp/3"
#define MP_UDP_PLAIN_VERSION   "momi-mp-udp/2"   /* the C# relay: only with cfg.plain (tests) */
#define MP_UDP_UPDATE_VERSION  "momi-mp-upd/2"   /* the other kind of link: dropped without a word, like a closed port */

/* Send queue per class holds whole messages not yet cut into packets; a message that cannot fit its empty queue is MP_E_LIMIT. */
#define MP_UDP_RING_DEFAULT    (MP_MAX_UDP_MESSAGE_BYTES + 64u)

/* Test seam: replaces the real sockets (the net thread of the product never sets it). recv like plat_udp_recv, send like plat_udp_send. */
typedef struct mp_udp_io {
    long (*recv)(void *ctx, plat_addr *from, void *buf, size_t cap);
    int  (*send)(void *ctx, const plat_addr *to, const void *buf, size_t len);
    void *ctx;
} mp_udp_io;

typedef struct mp_udp_cfg {
    const mp_log *log;                        /* may be NULL */
    const char *version, *other_version;      /* NULL: MP_UDP_VERSION and MP_UDP_UPDATE_VERSION */
    uint32_t ring_bytes[MP_SEND_CLASSES];     /* 0 = MP_UDP_RING_DEFAULT */
    const mp_udp_io *io;                      /* NULL: plat_udp_* sockets */
    uint64_t seed;                            /* guard hash key of the transport's own guard; 0 = plat_random */
    mp_guard *guard;                          /* the session's guard, set up by it with mp_guard_init and shared by every door (UDP, Steam),
                                               * so that stop + listen keeps the lockouts; NULL: the transport keeps its own, fresh at each listen (tests) */
    int plain;                                /* test seam: 1 = no sealing after the proof (the C# relay as oracle with
                                               * MP_UDP_PLAIN_VERSION, the fuzzer); the product never sets it */
} mp_udp_cfg;

typedef struct mp_udp_stats {
    uint32_t datagrams, bad_datagrams;        /* received; failed Verify or not understood */
    uint32_t guard_drops, preauth_drops;      /* connection requests dropped by the guard / by the pending limits */
    uint32_t window_drops;                    /* data packets dropped because the receive window or the pool was full */
    uint32_t violations;                      /* links closed for breaking the protocol (fragments, order) */
    uint32_t send_full[MP_SEND_CLASSES];      /* send() calls answered MP_E_FULL */
    uint32_t auth_drops;                      /* PF-12: datagrams of a sealed link that are plain, forged, cut, replayed or too old */
    uint32_t peers, pending, blocks_in_use, blocks_peak;
} mp_udp_stats;

/* Fills cfg with the defaults. */
void   mp_udp_cfg_default(mp_udp_cfg *cfg);
/* Bytes of memory mp_udp_init needs for cfg (a multiple of 16), 0 for a bad config. */
size_t mp_udp_mem_bytes(const mp_udp_cfg *cfg);
/* Fills *t. mem must be 16-aligned and mem_size >= mp_udp_mem_bytes(cfg); it belongs to the transport until the process ends.
 * MP_OK, MP_E_ARG, MP_E_FULL (memory too small). */
int    mp_udp_init(mp_transport *t, void *mem, size_t mem_size, const mp_udp_cfg *cfg);
void   mp_udp_stats_get(const mp_transport *t, mp_udp_stats *out);

#endif
