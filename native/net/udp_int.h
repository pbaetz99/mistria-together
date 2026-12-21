/* Internal to udp_lnl.c, udp_rx.c and udp_hs.c: the state of the UDP transport and what the three files share. Not part of any API;
 * the symbols are hidden in the product library like everything else. One net thread owns all of it, nothing here allocates. */
#ifndef MP_UDP_INT_H
#define MP_UDP_INT_H
#include "codec.h"
#include "guard.h"
#include "handshake.h"
#include "lnl_chan.h"
#include "lnl_ring.h"
#include "mp_err.h"
#include "mp_limits.h"
#include "mp_pool.h"
#include "udp_lnl.h"
#include <string.h>

#define UDP_PEERS          24u      /* table: 8 unproven, 1 proven, and the ones that are being told goodbye */
#define UDP_EVENTS         64u
#define UDP_LABEL          48u      /* "a.b.c.d:port" or "[8 groups]:port" */
#define UDP_RX_BYTES       1536u    /* a datagram of LiteNetLib is at most 1432 bytes */
#define UDP_RX_BUDGET      512u     /* datagrams per socket and tick */
#define UDP_POOL_BLOCKS    224u     /* proven peer 2 x 64, eight unproven 2 x 4 each, with room to spare */
#define UDP_PROTOCOL_ID    13u      /* NetConstants.ProtocolId */
#define UDP_PREAUTH_WINDOW 4u       /* reorder window before the proof */
#define UDP_TIMEOUT_MS     5000u    /* DisconnectTimeout of the relay */
#define UDP_PING_MS        1000u
#define UDP_REQUEST_MS     500u     /* ReconnectDelay */
#define UDP_REQUEST_SENDS  11u      /* the first request and MaxConnectAttempts (10) resends */
#define UDP_JOIN_MS        10000u   /* the joiner's whole attempt (LiteNetClient.ConnectAsync) */
#define UDP_SHUT_RESEND_MS 300u
#define UDP_SHUT_LINGER_MS 2000u
#define UDP_RESEND_MIN_MS  27u
#define UDP_RESEND_MAX_MS  500u
#define UDP_KEY_MAX        1024u
#define UDP_SEQ_MOD        32768

/* one datagram is "what the C# relay would answer": header sizes by property (NetPacket.cs) */
#define UDP_ACCEPT_BYTES   15u
#define UDP_REQUEST_MIN    18u
#define UDP_DISCONNECT_MIN 9u

/* PF-12: after the proof every datagram of the link is sealed: mark, counter (8 bytes LE), the LiteNetLib datagram under
 * XChaCha20-Poly1305 (Monocypher) with the handshake's session key, tag (16). Nonce = sender (0 host, 1 joiner), counter.
 * The mark is LiteNetLib property 31, which no LiteNetLib build accepts (NetPacket.Verify), so a udp/2 peer drops it. */
#define UDP_SEAL_MARK      0x1Fu
#define UDP_SEAL_HDR       9u
#define UDP_SEAL_BYTES     (UDP_SEAL_HDR + 16u)
#define UDP_SEAL_LIMIT     (1ULL << 60)   /* per direction; never reached, the link would end and the next proof brings new keys */
#define UDP_REPLAY_WINDOW  64u

typedef enum { UDP_ROLE_IDLE = 0, UDP_ROLE_HOST, UDP_ROLE_JOINER } udp_role;
typedef enum { PS_FREE = 0, PS_CONNECTING, PS_PENDING, PS_LIVE, PS_SHUT } udp_pstate;

typedef struct udp_peer {
    uint8_t  state, conn_num, hs_stage, closing, close_why, reused;
    uint8_t  keyed, sealed;              /* PF-12: aead holds the session key; every datagram both ways is sealed (live) */
    uint8_t  rx_any;
    uint8_t  aead[MP_HS_KEY_BYTES];
    uint64_t tx_n, rx_max, rx_win;       /* send counter; newest counter received and the 64 below it */
    uint8_t  attempts;                   /* joiner: connect requests sent */
    uint8_t  shut_len;
    uint8_t  shut_pkt[UDP_DISCONNECT_MIN + 1u];
    uint32_t handle, rtt, resend_ms;
    uint16_t ping_seq, pong_seq, frag_id;
    uint8_t  ping_open;                  /* a ping is waiting for its pong */
    plat_addr addr;
    mp_sender_key skey;
    uint64_t conn_time;
    uint64_t since, last_rx, last_req, next_ping, ping_sent, shut_since, last_shut;
    lnl_chan chan;
    union { mp_hs_host host; mp_hs_joiner join; } hs;
} udp_peer;

typedef struct udp_event {
    uint32_t type, peer;
    uint8_t  why, final, label_len;
    uint8_t  label[UDP_LABEL];
} udp_event;

typedef struct udp_state {
    mp_udp_cfg cfg;
    const char *version, *other_version;
    size_t version_len, other_len;
    uint8_t  role, room, fresh;
    const uint8_t *key;                  /* the caller's, valid until stop */
    size_t   key_len;
    plat_sock sock[2];
    unsigned nsock;
    uint64_t now, last_ct;
    mp_guard *guard;                     /* cfg.guard (the session's) or &own_guard */
    uint32_t next_handle;
    uint32_t ev_head, ev_count;
    uint8_t  label[UDP_LABEL];           /* the label of the CONNECTED event handed out by next() */
    uint8_t *asm_mem[LNL_ASM_SLOTS];
    uint32_t ring_cap[MP_SEND_CLASSES];
    mp_udp_stats stats;
    mp_pool  pool;
    lnl_ring ring[MP_SEND_CLASSES];
    mp_tally tally;
    udp_event ev[UDP_EVENTS];
    udp_peer peer[UDP_PEERS];
    uint8_t  rx[UDP_RX_BYTES];
    uint8_t  tx[UDP_RX_BYTES];           /* a sealed datagram on its way out */
    mp_srp_work srp;
    mp_guard own_guard;                  /* big: last; used only when cfg.guard is NULL */
} udp_state;

static inline uint16_t udp_rd16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static inline uint32_t udp_rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline uint64_t udp_rd64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = v << 8 | p[i]; return v; }
static inline void udp_wr16(uint8_t *p, unsigned v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static inline void udp_wr32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static inline void udp_wr64(uint8_t *p, uint64_t v) { for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i)); }

static inline void udp_nonce(uint8_t n[24], int from_host, uint64_t ctr)
{
    memset(n, 0, 24);
    n[0] = from_host ? 0u : 1u;
    udp_wr64(n + 1, ctr);
}

/* ---- udp_lnl.c: table, events, raw sends */
udp_peer *udp_peer_find(udp_state *st, const plat_addr *a);
udp_peer *udp_peer_alloc(udp_state *st, const plat_addr *a, uint8_t conn_num, uint64_t conn_time);
void udp_peer_free(udp_state *st, udp_peer *p);
/* Starts the goodbye: the channel is emptied, one Disconnect (with code when not 0) goes out now and again every 300 ms until
 * the partner's ShutdownOk or 2 s. The caller reports whatever must be reported. */
void udp_peer_shut(udp_state *st, udp_peer *p, int code);
/* Seals for a peer at that address that is sealed (PF-12); MP_E_LIMIT when the counter is used up. */
int  udp_raw_send(udp_state *st, const plat_addr *to, const void *buf, size_t len);
void udp_raw_disconnect(udp_state *st, const plat_addr *to, unsigned conn_num, uint64_t conn_time, int code);
void udp_event_push(udp_state *st, uint32_t type, uint32_t peer, int why, int final, const plat_addr *label_of);
void udp_closed(udp_state *st, const udp_peer *p, int why);   /* CLOSED of a proven peer */
/* A joiner's attempt that did not connect: peer 0, final = the tally says stop. send_disconnect: tell the host. */
void udp_joiner_fail(udp_state *st, udp_peer *p, int why, int send_disconnect);
unsigned udp_count(const udp_state *st, int state);
unsigned udp_free_events(const udp_state *st);
void udp_reset_rings(udp_state *st);
uint64_t udp_connect_time(udp_state *st);
unsigned udp_resend_ms(const udp_peer *p);
void udp_rtt_sample(udp_peer *p, uint64_t ms);
void udp_set_rtt(udp_peer *p, uint64_t ms);

/* ---- udp_rx.c */
void udp_rx_poll(udp_state *st);
void udp_send_accept(udp_state *st, udp_peer *p);

/* ---- udp_hs.c */
void udp_hs_drain(udp_state *st);
/* Proof done: bigger window, assembly buffers, CONNECTED event. */
void udp_go_live(udp_state *st, udp_peer *p);
/* The joiner got its accept: Hello goes out. */
void udp_hs_joiner_begin(udp_state *st, udp_peer *p);
int  udp_chan_put(udp_peer *p, const uint8_t *data, uint32_t len);

#endif
