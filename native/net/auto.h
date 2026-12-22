/* The rule of the relay's auto mode (Modes/AutoRelay.cs, plan section 2 "modes"): what a new mp_control.json means for the
 * running session. The mod rewrites the file (new seq) on every tick of a box and when it restores its role on load; unless
 * mode, target, port, code, invitation or the wait changed, the partner must not be dropped for that. Pure: no files, no clock.
 * Not ported: the "game away" probe and the update door (in the game's own process the game is never away).
 * mp_auto keeps the join code of the running session for the comparison: never log it, wipe the struct when the net part stops. */
#ifndef MP_AUTO_H
#define MP_AUTO_H
#include "codec.h"

#define MP_AUTO_STEAM_ADDR "steam"   /* RelayControl.SteamAddress: a joiner's target over Steam */

enum { MP_AUTO_OFF = 0, MP_AUTO_HOST = 1, MP_AUTO_JOIN = 2 };

/* What a session is started with; two of these are equal when every field is (the tuple "wanted" of AutoRelay). */
typedef struct mp_auto_want {
    uint8_t mode;          /* MP_AUTO_* */
    uint8_t waits;         /* off with the Steam box ticked: listen for Steam invitations */
    int32_t port;          /* the control file's, or the default when that is not in 1..65535 */
    int64_t invite;        /* join: the invitation this join answers, 0 for none */
    char    where[256];    /* join: the address without white space around it, or MP_AUTO_STEAM_ADDR; else "" */
    char    code[256];
} mp_auto_want;

enum {
    MP_AUTO_KEEP = 0,      /* nothing to do: same seq, or the same session is still running */
    MP_AUTO_STEAM_DOOR,    /* the host keeps running, only its Steam door opens or closes (act.steam); UDP peers stay */
    MP_AUTO_START,         /* end what runs (then clear the channel's remote side, AutoRelay.TearDown), set the status to
                              act.state / act.role with 0 peers and start act.want: a host (with act.steam), a join, or
                              off (waits = the invitation wait) */
};

typedef struct mp_auto_act {
    int what;              /* MP_AUTO_KEEP, _STEAM_DOOR, _START */
    int steam;             /* the Steam box */
    mp_auto_want want;
    const char *state, *role;   /* "listening"/"host", "connecting"/"join", "idle"/"off" */
} mp_auto_act;

typedef struct mp_auto {
    int64_t last_seq;
    int32_t default_port;
    uint8_t has_running, running_steam;
    mp_auto_want running;
} mp_auto;

void mp_auto_init(mp_auto *a, int32_t default_port);
/* c: the control file as read (mp_control_parse). alive: the session the last MP_AUTO_START began is still running (one
 * that ended by itself, e.g. port busy, is started again by the next write). Fills *act and returns act->what; MP_E_ARG. */
int  mp_auto_step(mp_auto *a, const mp_control *c, int alive, mp_auto_act *act);

#endif
