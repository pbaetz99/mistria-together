/* The seam between a transport (udp_lnl.c: UDP like LiteNetLib; steam.c: Steam messages) and the session above it
 * (session.c, auto.c), plan docs/PLAN-V6-INPROCESS.md 1.2 and 8.1; the C form of IRelayPeer, IPeerListener and IClientLink
 * of the C# relay. Shared by parallel packages: a change is a small merge of its own, announced in ANSAGEN.md, that raises
 * MP_SESSION_REV and tests/test_abi.c with it. Both sides of this seam are built into the same library, so the number is
 * checked at build time only and never touches MPNET_ABI (mpnet.h), which would turn shipped loaders away.
 *
 * A transport carries whole relay packets (first byte RelayPacketKind, codec.h) reliably to one partner. It owns the wire,
 * its peer table and the join-code proof (handshake.c, the guard, which the session owns and hands in so that every door shares it):
 * the session sees a peer only after the proof.
 * Everything runs on the one net thread; nothing here blocks, allocates or calls back. Each transport brings its own
 * header with an init function that fills an mp_transport. Results are mp_err.h codes. */
#ifndef MP_SESSION_H
#define MP_SESSION_H
#include "mp_limits.h"
#include "plat.h"
#include <stddef.h>
#include <stdint.h>

#define MP_SESSION_REV 1u   /* a transport may pin it: _Static_assert(MP_SESSION_REV == 1u, ...) */

enum { MP_TR_UDP = 1, MP_TR_STEAM = 2 };

/* Where to listen or whom to join. Each transport reads only its own field. */
typedef struct mp_tr_target {
    plat_addr addr;       /* UDP: address and port to bind (host; joiners bind port 0 themselves) or to reach (joiner) */
    uint64_t  steam_id;   /* Steam, joiner: the partner; 0 = the transport picks among friends in the game. Host: unused */
} mp_tr_target;

/* Outgoing packets wait per partner in this order of rank; order is kept within one class, not across classes. */
enum { MP_SEND_STATE = 0, MP_SEND_CONTROL = 1, MP_SEND_SNAPSHOT = 2, MP_SEND_UPDATE = 3, MP_SEND_CLASSES = 4 };

/* Why a link ended or what a listener waits for. Each maps to one fixed status key of mp_status.json. */
enum {
    MP_WHY_LOCAL = 0,            /* we ended it (close), or: nothing to report                    no key */
    MP_WHY_REMOTE,               /* the other side ended it                                       no key */
    MP_WHY_UNREACHABLE,          /* no answer or went silent        "unreachable" (UDP), "unreachable_steam" (Steam) */
    MP_WHY_WRONG_CODE,           /* proof failed either way, or a reject without a reason         "wrong_code" */
    MP_WHY_SESSION_FULL,         /*                                                               "session_full" */
    MP_WHY_VERSION_MISMATCH,     /*                                                               "version_mismatch" */
    MP_WHY_STEAM_OFF,            /* Steam is not running or went away                             "steam_off" */
    MP_WHY_NO_PARTNER,           /* no friend is playing the game                                 "steam_no_partner" */
    MP_WHY_INVITE_ONLY,          /* the host lets in invited players only (Steam)                 "invite_needed" */
    MP_WHY_INVITE_WAITS,         /* the host invited us over Steam: accept it there               "invite_waits" */
};

enum {
    MP_EV_CONNECTED = 1,   /* peer proved the code. data/len: label for logs ("ip:port", "steam:<cleaned name>"), not
                              NUL-terminated, at most MP_TR_LABEL_MAX bytes, never a SteamID; peer_id: SteamID on Steam,
                              0 on UDP (never log it) */
    MP_EV_PACKET,          /* data/len: one whole relay packet, already within max_packet; decode with mp_codec_decode */
    MP_EV_CLOSED,          /* why, final. Exactly one per connected peer, also after close(). A joiner's attempt that
                              never connected reports it with peer 0 */
    MP_EV_STATUS,          /* a listener's standing trouble: why = MP_WHY_STEAM_OFF, or MP_WHY_LOCAL once it is over */
};

#define MP_TR_LABEL_MAX (6u + 4u * MP_STEAM_MAX_NAME_CHARS)   /* "steam:" and at most 4 bytes for each char of the name */

typedef struct mp_tr_event {
    uint32_t type;         /* MP_EV_* */
    uint32_t peer;         /* handle of the link: never 0 for a connected peer, never reused by this transport */
    uint64_t peer_id;
    const uint8_t *data;   /* belongs to the transport, valid until the next call of any op on this transport */
    uint32_t len;
    uint8_t  why;          /* MP_WHY_* */
    uint8_t  final;        /* MP_EV_CLOSED for a joiner: 1 = trying again cannot help (every host asked says wrong code) */
    uint8_t  reserved[2];
} mp_tr_event;

typedef struct mp_transport mp_transport;

typedef struct mp_transport_ops {
    /* Host: accept joiners who prove key (the UTF-8 of RelayProtocol.KeyFor(code)); the transport keeps the pointer,
     * so key stays valid and unchanged until stop, then the session wipes it. Starts with no room (set_room).
     * MP_OK, MP_E_IO (port taken), MP_E_STATE (already listening or connecting), MP_E_ARG. */
    int  (*listen)(mp_transport *t, const mp_tr_target *at, const void *key, size_t key_len);
    /* Joiner: one attempt to reach the host and prove key (same lifetime; code or invite token). The outcome arrives
     * as MP_EV_CONNECTED or MP_EV_CLOSED; after a close the session may connect again. Same results as listen. */
    int  (*connect)(mp_transport *t, const mp_tr_target *to, const void *key, size_t key_len);
    /* Ends everything at once (Bye or disconnect to each peer, sockets closed, key forgotten) and reports no further
     * events. The transport is idle afterwards and may listen or connect again. */
    void (*stop)(mp_transport *t);
    /* One round of bounded work: receive, handshake, acks, resends, pings, timeouts. now_ms is plat_mono_ms(). */
    void (*tick)(mp_transport *t, uint64_t now_ms);
    /* Next event since the last tick: 1 = *ev filled, 0 = none left. */
    int  (*next)(mp_transport *t, mp_tr_event *ev);
    /* Queues a copy of one relay packet in class cls (MP_SEND_*). MP_OK; MP_E_FULL (queue full: a state is dropped
     * and counted, anything else is offered again next round, never waited for); MP_E_LIMIT (len > max_packet: never
     * send what the receiver would refuse); MP_E_STATE (no such peer any more); MP_E_ARG. */
    int  (*send)(mp_transport *t, uint32_t peer, int cls, const uint8_t *pkt, uint32_t len);
    /* Ends one link; reject 0 = plain goodbye, else MP_REJECT_* (codec.h) is told to the other side. */
    void (*close)(mp_transport *t, uint32_t peer, int reject);
    /* Host: whether the session can take another player (MP_MAX_REMOTE_PEERS, shared by all transports). Without room
     * a new joiner is turned away with MP_REJECT_SESSION_FULL before any proof work. */
    void (*set_room)(mp_transport *t, int has_room);
    /* Sockets the net thread should wait on (plat_udp_wait) so a datagram ends its sleep: writes up to cap, returns
     * the count; 0 for Steam, which is polled. */
    unsigned (*socks)(mp_transport *t, plat_sock *out, unsigned cap);
} mp_transport_ops;

struct mp_transport {
    const mp_transport_ops *ops;
    void    *state;              /* the transport's own, from the memory mpnet_start took */
    uint32_t max_packet;         /* largest packet either way: MP_MAX_UDP_MESSAGE_BYTES or MP_STEAM_MAX_MESSAGE_BYTES */
    uint8_t  kind;               /* MP_TR_* */
    uint8_t  throttles_states;   /* 1 = states only on change and at most 10 per second (Steam, StateSendGate) */
};

#endif
