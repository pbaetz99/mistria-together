/* Steam transport (plan AP10/S12, docs/PLAN-V6-INPROCESS.md 1.2 and 2): the C form of SteamHostListener, SteamClientTransport,
 * SteamPeer and the token half of SteamInviteHost, wire-compatible with the C# relay in both roles. Steam messages are
 * connectionless, so the link is made here: Hello / Challenge / Auth / Accept / Reject (handshake.c, the join code or an
 * invitation token is never sent), Ping every 2 s, silence for 10 s ends it, Bye. Bytes below 0x10 are relay packets.
 * The joiner asks the friends who play the game one after another (invite.h, SteamFriendFinder) until one proves the code.
 *
 * Steam itself sits behind mp_steam_api, the C form of ISteamApi. S12a has one implementation, the lab double
 * ../shim-spike/labfake_msgs.c (messages as AF_UNIX datagrams, the C# test ISteamApi in CNetSteamTests.cs speaks the same);
 * the one over the game's real flat API (steam_sym, under steam_enter/steam_leave, callbacks from cb_take) is steam_flat.c (S12b).
 * Nothing waits on Steam: a full Steam send buffer means "next round", a link whose buffer stays full for 10 s is closed.
 * Nothing allocates after mp_steam_init; everything runs on the one net thread. SteamIDs and tokens never reach a log line.
 * net_main.c hands it to the session as mp_sess_cfg.steam when Steam came up (S12b); the session's Steam door is S17b. */
#ifndef MP_STEAM_H
#define MP_STEAM_H
#include "guard.h"
#include "invite.h"
#include "mp_log.h"
#include "session.h"

#define MP_STEAM_GAME_APP       2142790u      /* SteamWire.GameAppId */
#define MP_STEAM_FRIENDS_MAX    1024u         /* friends looked at per pick; a longer list is cut */
#define MP_STEAM_RING_DEFAULT   (MP_STEAM_MAX_MESSAGE_BYTES + 64u)
#define MP_STEAM_SEND_STALL_MS  10000u        /* SteamWire.SendStall */

/* What the transport needs from Steam. Every function is called on the net thread only and returns at once. */
typedef struct mp_steam_api {
    void *ctx;
    uint64_t (*my_id)(void *ctx);                                           /* 0 = Steam is not up */
    /* Reliable, channel 0, the session restarts by itself. MP_OK; MP_E_FULL (Steam's send buffer is full: LimitExceeded,
     * try again next round); MP_E_IO (failed: the message is gone). */
    int  (*send)(void *ctx, uint64_t to, const uint8_t *data, uint32_t len);
    /* One message that arrived from a friend (Steam accepts sessions of friends only): its length >= 1 and the sender;
     * MP_E_AGAIN when there is none; MP_E_LIMIT when it was longer than cap (it is dropped, *from still says who sent it). */
    long (*recv)(void *ctx, uint64_t *from, uint8_t *buf, uint32_t cap);
    unsigned (*friends)(void *ctx, mp_steam_friend *out, unsigned cap);    /* how many were written */
    int  (*is_friend)(void *ctx, uint64_t id);
    size_t (*name_of)(void *ctx, uint64_t id, uint8_t *out, size_t cap);   /* raw persona name bytes, not cleaned, no NUL */
    int  (*presence)(void *ctx, const char *key, const char *value);       /* key NULL: clear all keys. 1 = done */
    int  (*invite)(void *ctx, uint64_t friend_id, const char *connect);    /* InviteUserToGame: 1 = Steam sent it */
    /* Callback 337 (a friend's "Join Game" or our accepted invitation): 1 and the friend and the connect string (NUL-terminated,
     * cut at cap), 0 when none is waiting. */
    int  (*join_request)(void *ctx, uint64_t *friend_id, char *connect, size_t cap);
    size_t (*launch_line)(void *ctx, char *out, size_t cap);               /* the command line Steam started the game with */
    /* CloseSessionWithUser. Steam's networking thread outlives SteamAPI_Shutdown and crashes on a session still open then
     * (relay SEGV, 12.12.2026): the transport closes every session it had on stop, and whoever shuts Steam down (S12b) stops the
     * transport first, closes every session it accepted itself (the transport never sees one whose messages it did not read),
     * and runs Steam's callbacks for about 1 s before SteamAPI_Shutdown. */
    void (*close)(void *ctx, uint64_t id);
} mp_steam_api;

typedef struct mp_steam_cfg {
    const mp_log *log;                        /* may be NULL */
    const mp_steam_api *api;                  /* required; kept, must outlive the transport */
    uint32_t app;                             /* the game's app id; 0 = MP_STEAM_GAME_APP */
    uint32_t ring_bytes[MP_SEND_CLASSES];     /* 0 = MP_STEAM_RING_DEFAULT */
    uint32_t connect_ms, idle_ms;             /* 0 = MP_STEAM_CONNECT_TIMEOUT_MS, MP_STEAM_IDLE_TIMEOUT_MS (tests shorten them) */
    uint64_t seed;                            /* hash key of the transport's own guard; 0 = plat_random */
    mp_guard *guard;                          /* the session's guard, shared by every door (udp_lnl.h); NULL: own guard (tests) */
} mp_steam_cfg;

typedef struct mp_steam_stats {
    uint32_t received, strangers;             /* messages taken; from someone who is not a friend (dropped) */
    uint32_t too_big, ignored;                /* longer than the transport takes; not understood or out of turn */
    uint32_t guard_drops, pending_full;       /* Hellos not answered: the guard said no / every pending slot is taken */
    uint32_t uninvited;                       /* Hellos not answered: invited players only, and this friend is not one */
    uint32_t send_full[MP_SEND_CLASSES];      /* send() calls answered MP_E_FULL */
    uint32_t steam_full, steam_failed;        /* Steam answered LimitExceeded / failed (message dropped) */
    uint32_t peers, pending;
} mp_steam_stats;

void   mp_steam_cfg_default(mp_steam_cfg *cfg);
/* Bytes of memory mp_steam_init needs for cfg (a multiple of 16), 0 for a bad config. */
size_t mp_steam_mem_bytes(const mp_steam_cfg *cfg);
/* Fills *t like mp_udp_init: mem 16-aligned, at least mp_steam_mem_bytes(cfg), owned by the transport for good.
 * MP_OK, MP_E_ARG, MP_E_FULL (memory too small). */
int    mp_steam_init(mp_transport *t, void *mem, size_t mem_size, const mp_steam_cfg *cfg);
void   mp_steam_stats_get(const mp_transport *t, mp_steam_stats *out);

/* Host, after listen and whenever the rule changes (join right, PLAN-LOBBY F4/B7): with invite_only a Hello is answered only for
 * a friend with a valid invitation token or for partner (the one who joined last; 0 = none); anyone else gets no answer, like a
 * locked-out sender. Takes effect at the next Hello, nobody connected is dropped. MP_OK, MP_E_ARG. */
int    mp_steam_host_rule(mp_transport *t, int invite_only, uint64_t partner);
/* host, Remove in the lobby (AP-12): no pinned partner, every invitation token void */
int    mp_steam_host_forget(mp_transport *t);

/* Joiner, before connect: the partner who proved the code last time (asked first, 0 = none) and a second key for the same
 * host (an invited guest's join code: tried once when the host refuses the token key). spare stays the caller's until stop,
 * like the key of connect. key_token: the connect key is an invitation token (its proof keeps the host's strikes). MP_OK, MP_E_STATE (busy), MP_E_ARG. */
int    mp_steam_join_opts(mp_transport *t, uint64_t preferred, const void *spare, size_t spare_len, int key_token);

/* Host, while listening with Steam up: invites a friend with a fresh token bound to them (their key instead of the code for
 * ten minutes, from their first join on for the rest of this host run). MP_OK; MP_E_STATE (not listening or Steam is not up);
 * MP_E_IO (Steam would not send it: the token is void); MP_E_RANDOM; MP_E_ARG. */
int    mp_steam_invite(mp_transport *t, uint64_t friend_id);

/* Guest, waiting with no session (SteamInviteListener): the launch line once (*launch_seen 0 -> 1), then the join requests
 * Steam reported. A request counts only when it parses, names its sender as the host and the sender is a friend.
 * 1 = *host and the token (if any) filled; 0 = nothing valid is waiting. */
int    mp_steam_join_poll(const mp_steam_api *api, const mp_log *log, int *launch_seen, uint64_t *host,
                          char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token);

#endif
