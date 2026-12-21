/* The session core of the net part (plan S17, AP15b; docs/PLAN-V6-INPROCESS.md 1.2): what the relay's AutoRelay, RelayHost,
 * RelayClient, ClientSession and StateSendGate did, on one thread over the transports of session.h. It reads the mod's state and
 * control from the channel (chan.h), starts and ends the host or the join (auto.h), binds player ids (guard.h), passes states
 * between the two players, writes mp_status.json (files.h), and hands the data packets to their modules by role: world copy
 * (snapshot.h: rx only as joiner, tx only as host), crash and diag reports (crash.h, diag.h: the joiner sends, the host takes
 * them behind mp_intake_accept), the update check from GitHub (update.h, ticked in every role; nothing of it goes to the partner).
 *
 * Differences from the relay, on purpose:
 * - Rule 2 of plan step S17: the UDP listener is bound only while "Play over Steam" is off. A host whose Steam box changes
 *   switches doors with all its peers (the relay kept its UDP peers when only the Steam box moved).
 * - No hello packet (the relay only logs it), no update door.
 * - Figure parts (kind 6, sess_fig.c, AP-06) like FigureInbox/FigureOutbox; the key her figure is filed under is bound here, only
 *   from what the transport verified: her Steam identity with the farm's salt. Over UDP no key at all (the relay took the id she
 *   states): the handshake proves the code, not an installation id, and a stated id must never open another's figure.
 * - Steam (S17b, sess_steam.c): the invitation wait (SteamInviteListener), the host's friends list and invitations
 *   (SteamInviteHost) and the partner pin (SteamPartnerPin) over cfg.steam_api, with the same files as the relay. New: the join
 *   right "join" of mp_control.json (PLAN-LOBBY F4/B7): invite lets in only invited friends and the pinned partner over Steam,
 *   and keeps the UDP door shut (no identity there but the code); friends and code are what the relay did, UDP only with code.
 * - The host's players packet is the checked state bytes put together, not System.Text.Json output: same content, other bytes
 *   (plan section 2, "Host-Umschlag").
 * - States are compared by length and SHA-256 instead of by text (StateSendGate), so no copy of the last text is kept.
 *
 * README rules: no malloc (mp_sess is about 7 MiB, the owner allocates it once), no recursion, bounded loops, mp_err.h codes,
 * one thread (the net thread). Secrets: the join code lives in mp_auto and in key[]; mp_sess_wipe clears both. */
#ifndef MP_SESS_H
#define MP_SESS_H
#include "auto.h"
#include "chan.h"
#include "crash.h"
#include "diag.h"
#include "figure.h"
#include "files.h"
#include "guard.h"
#include "session.h"
#include "snapshot.h"
#include "steam.h"
#include "update.h"

#define MP_SESS_DEFAULT_PORT   7777        /* Program.DefaultPort of the relay */
#define MP_SESS_STEAM_GAP_MS   100u        /* StateSendGate on the Steam path: at most 10 states a second */
#define MP_SESS_RETRY_MIN_MS   1000u       /* RelayClient: first reconnect delay, doubled up to the max */
#define MP_SESS_RETRY_MAX_MS   10000u
#define MP_SESS_KEY_MAX        (8u + 255u) /* "momi-mp/" + the trimmed code */
#define MP_SESS_EVENTS_PER_TICK 4096u      /* events taken from one transport per tick: a 64 MiB world is ~75 000 pieces */
#define MP_SESS_LOG_GAP_MS     60000u      /* a log line a peer can cause per packet: at most once a minute */
#define MP_SESS_OFFER_RETRY_MS 1000u       /* remote.json could not be written (MP_E_IO): the next try */
#define MP_SESS_INVITES        8u          /* InviteStore.Keep: invitations a guest holds at once */
#define MP_SESS_FRIENDS_LIST   30u         /* SteamInviteHost.MaxFriends: rows of steam_friends.json */
#define MP_SESS_WAIT_POLL_MS   100u        /* SteamInviteListener.PumpMs */
#define MP_SESS_LIST_EVERY_MS  15000u      /* SteamInviteHost.ListEveryMs */
#define MP_SESS_REQ_EVERY_MS   250u        /* SteamInviteHost.RequestEveryMs */
#define MP_SESS_REQ_GRACE_MS   1000u       /* SteamInviteHost.UnreadableGraceMs */
#define MP_SESS_REQ_MAX        512u        /* SteamInviteHost.MaxRequestBytes */

/* StateSendGate: a state goes out only when it changed and min_gap ms passed since the last one that went. */
typedef struct mp_state_gate {
    uint32_t min_gap, len;
    uint8_t  has, sha[32];
    uint64_t sent_at;
} mp_state_gate;
void mp_state_gate_init(mp_state_gate *g, uint32_t min_gap_ms);
int  mp_state_gate_pass(mp_state_gate *g, const uint8_t *raw, size_t len, uint64_t now_ms);   /* 1 = send it */

typedef struct mp_sess_cfg {
    const mp_log *log;           /* may be NULL */
    mp_files *files;             /* mp_status.json and the snapshot files */
    mp_ch *ch;                   /* the mod's channel */
    mp_transport *udp;           /* the UDP transport (udp_lnl.h), its guard is the session's */
    mp_transport *steam;         /* the Steam transport (steam.h) over steam_api; NULL: a Steam host or join reports steam_off */
    const mp_steam_api *steam_api;   /* the same API the Steam transport uses, for the wait and the invitations; NULL with steam */
    mp_update *upd;              /* NULL: no update check; else ticked with the session (the GitHub fetch, update.h) */
    mp_crash_rep *crash;         /* NULL: no own crash reports */
    mp_diag *diag;               /* NULL: no own diag reports */
    const mp_report_env *rep;    /* where a partner's crash and diag reports are saved; NULL: they are dropped */
    uint8_t *diag_work;          /* MP_DIAG_PARTNER_WORK bytes of scratch for a partner's diag report */
    int32_t default_port;        /* 0: MP_SESS_DEFAULT_PORT */
} mp_sess_cfg;

enum { MP_SESS_OFF = 0, MP_SESS_HOST, MP_SESS_JOIN };
enum { MP_SESS_LOG_REBOUND = 0, MP_SESS_LOG_DUPLICATE, MP_SESS_LOG_FULL, MP_SESS_LOG_OFFER, MP_SESS_LOG_BIG, MP_SESS_LOG_FIGURE, MP_SESS_LOG_KINDS };

typedef struct mp_sess_peer {
    uint8_t  used, has_pid, mismatch_logged, push_due;
    uint32_t h;                  /* the transport's handle */
    mp_transport *t;
    char     pid[MP_PB_ID_MAX];
    uint32_t pid_len, state_len; /* the partner's state, in state[] of mp_sess */
    mp_state_gate gate;
    mp_gate  crash_gate, diag_gate;
    uint64_t steam_id;           /* Steam: her identity as the transport authenticated it (never logged, never to GML); 0 on UDP */
} mp_sess_peer;

typedef struct mp_sess {
    mp_sess_cfg cfg;
    mp_auto  autom;
    mp_bindings bind;
    mp_snap_tx tx;
    mp_snap_rx rx;
    mp_intake crash_in, diag_in;
    mp_gate  log_gate[MP_SESS_LOG_KINDS];   /* per session, not per peer: a peer that comes back starts no new minute */
    int      role, alive, steam;           /* steam: the Steam box of the running host or join */
    mp_transport *t;                       /* joiner: the transport of the attempt or link; host: the door that is open */
    uint64_t now;
    /* joiner */
    uint32_t link;                         /* 0: not connected */
    uint8_t  trying, state_sent, own_due, remote_due;
    uint64_t retry_at;
    uint32_t retry_ms;
    mp_tr_target target;
    mp_state_gate own_gate;
    mp_gate  join_crash_gate;
    /* host */
    mp_sess_peer peer[MP_MAX_REMOTE_PEERS];
    uint8_t  host_has, host_remote_due;
    char     host_pid[MP_PB_ID_MAX];
    uint32_t host_pid_len;
    const char *detail;                    /* the host's standing detail (steam_off), NULL for none */
    /* what was last handed to the mod: length and hash of the remote text */
    uint8_t  remote_sent, remote_sha[32];
    uint32_t remote_sent_len;
    uint64_t offer_retry_at;               /* no write of remote.json before this (after MP_E_IO) */
    size_t   key_len, spare_len;
    char     key[MP_SESS_KEY_MAX + 1];     /* the join code proof key, or an invitation's token key: wiped at every start and in mp_sess_wipe */
    uint8_t  key_token;                    /* key is an invitation token: proving it says nothing about the code */
    char     spare[MP_SESS_KEY_MAX + 1];   /* an invited join: the code key, tried after the token key (never the other way round, M2) */
    /* Steam (sess_steam.c) */
    int      join_rule, waits, launch_seen;   /* MP_JOIN_* of the last control; role off waiting for invitations */
    int64_t  forget_seen;                  /* the control's last "forget" (AP-12 Remove) */
    int      pin_void;                     /* Remove voided the pin: the file is not read again, even if it could not be cleared */
    uint64_t pin;                          /* the partner who joined last over Steam (steam_partner.txt); never logged, never to GML */
    const char *wait_detail;               /* steam_waiting or steam_off while waiting */
    uint64_t wait_at;
    int64_t  inv_last, inv_shown;          /* guest: the last invitation number, the one in steam_invite.json (0: none) */
    struct { int64_t seq; uint64_t host, expires; uint8_t has_token; char token[MP_INVITE_TOKEN_CHARS + 1]; } inv[MP_SESS_INVITES];
    int64_t  fr_rev;                       /* host: steam_friends.json */
    uint32_t fr_n;
    uint8_t  fr_has, fr_sha[32];
    uint64_t fr_at, req_at, req_bad_since, fr_ids[MP_SESS_FRIENDS_LIST];
    mp_steam_friend friends[MP_STEAM_FRIENDS_MAX];
    char     fbuf[12288];                  /* steam_friends.json and the other small files */
    uint32_t own_len, remote_len;
    /* figure parts (sess_fig.c): one role at a time uses fig[] */
    mp_figure_rx fig_rx;                   /* host: one for as long as the net part runs (a reconnect buys no new burst) */
    char     fig_salt[MP_FIGURE_SALT_HEX + 1];   /* host: the farm's fh_salt of the last control, "" for none; never logged */
    char     peer_key[MP_FIGURE_KEY_MAX];  /* host: the key bound to the partner now, "" for none (status "peer_key") */
    char     fig_key[MP_FIGURE_KEY_MAX];   /* host: the key the parts held in fig[] came under */
    uint32_t fig_len, fig_n, fig_off;      /* host: bytes and parts held; joiner: bytes of the list, where its next part starts */
    uint64_t fig_sent_at;                  /* joiner: when the last part went (MP_FIGURE_SEND_MIN_MS) */
    uint8_t  fig_has_sent;
    uint8_t  own[MP_MAX_JSON_BYTES];       /* this side's newest state, kept: the channel hands a message out once */
    uint8_t  state[MP_MAX_JSON_BYTES];     /* host: the joiner's state */
    uint8_t  remote[MP_MAX_JSON_BYTES];    /* joiner: the host's players text; host: built players text */
    uint8_t  pkt[MP_MAX_UDP_MESSAGE_BYTES];
    uint8_t  fig[MP_MAX_FIGURE_FILE_BYTES]; /* host: fh_in.json being put together; joiner: the list taken from fh_out.json */
} mp_sess;

/* MP_OK, MP_E_ARG (files, ch or udp missing). cfg is copied. The status starts as idle/off. */
int  mp_sess_init(mp_sess *s, const mp_sess_cfg *cfg);
/* One round of bounded work: channel, transports, modules, status. now_ms: plat_mono_ms(). */
void mp_sess_tick(mp_sess *s, uint64_t now_ms);
/* Sockets the net thread waits on (all open doors). */
unsigned mp_sess_socks(mp_sess *s, plat_sock *out, unsigned cap);
/* Ends what runs (Bye to the peers), clears the mod's remote side and wipes the join code from the session, mp_auto and the
 * channel's control buffer is the caller's (chan.h). The status is left to the caller. */
void mp_sess_stop(mp_sess *s);
/* Secrets out of memory: key, mp_auto, the last control parsed. Call after mp_sess_stop. */
void mp_sess_wipe(mp_sess *s);

/* sess_steam.c, for session.c only */
void mp_sess_pin_load(mp_sess *s);
/* the last Steam partner, both roles (the relay pins on the joiner's side only): a joiner asks her first, a host under
 * "invite" lets her in without a token. One file for both roles: a host who later joins asks her last guest first (one round). */
void mp_sess_pin_save(mp_sess *s, uint64_t id);
/* host, Remove in the lobby (AP-12): no partner pinned any more, in memory, in the file and in the Steam layer */
void mp_sess_pin_forget(mp_sess *s);
void mp_sess_wait_tick(mp_sess *s);        /* role off with the Steam box: invitations from friends */
void mp_sess_wait_end(mp_sess *s);         /* the wait ends: the shown invitation file goes */
void mp_sess_join_invites_tick(mp_sess *s); /* joining over Steam, no link yet: an invitation accepted in Steam meanwhile (AP-43) */
/* the invitation the game answers (mp_control.json "invite") while it has not run out: host and token, else 0 */
/* session.c: RelayProtocol.KeyFor of a usable code into key (MP_SESS_KEY_MAX + 1); 0 = not usable */
int  mp_sess_make_key(char *key, size_t *len, const char *code);
/* sess_steam.c: the join's keys into s->key/s->spare (M2: an invitation's token first, the code only as spare, never the other
 * way round) and s->target.steam_id of an invitation; 0 = no join, status and log already written */
int  mp_sess_join_keys(mp_sess *s, const mp_auto_act *act);
int  mp_sess_invite_take(mp_sess *s, int64_t seq, uint64_t *host, char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token);
void mp_sess_host_invites_tick(mp_sess *s);   /* host with the Steam door open: friends list, invitation requests */
void mp_sess_host_invites_stop(mp_sess *s);   /* door closed: the three files go */

/* sess_fig.c, for session.c only */
void mp_sess_fig_key(mp_sess *s);          /* the key bound to the partner into peer_key and the status; after any change of peer or salt */
void mp_sess_fig_host_packet(mp_sess *s, const mp_packet *pkt);   /* host: a kind 6 packet of the partner */
void mp_sess_fig_host_tick(mp_sess *s);    /* host: held parts to the game once it took fh_in.json */
void mp_sess_fig_join_tick(mp_sess *s);    /* joiner with a link: fh_out.json taken, one part per MP_FIGURE_SEND_MIN_MS */
void mp_sess_fig_join_drain(mp_sess *s);   /* joiner, the link is about to close: everything held goes at once */
void mp_sess_fig_reset(mp_sess *s);        /* a session ends, or the farm changed: what is held goes */
void mp_sess_fig_host_start(mp_sess *s);   /* a host session starts: held parts and a left fh_in.json go */
void mp_sess_fig_wipe(mp_sess *s);         /* mp_sess_wipe: salt, keys and Steam ids out of memory */

/* net_main.c: where the Steam API comes from. S12b sets the one over the game's flat API (mp_host.steam_sym); the tests and the
 * lab build (-DMP_LAB_STEAM, ../shim-spike/labsteam.c) set the lab double. Called by mpnet_start; NULL means no Steam
 * transport (a Steam host or join reports steam_off). Set it before mpnet_start. */
struct mp_host;
typedef const mp_steam_api *(*mp_net_steam_src)(const struct mp_host *host);
void mp_net_steam_source(mp_net_steam_src src);


#endif
