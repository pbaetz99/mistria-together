/* The real Steam behind mp_steam_api (S12b): the game's own flat API, found through the loader's mp_host.steam_sym, every call
 * between steam_enter and steam_leave (mpnet.h), the C form of the relay's SteamworksApi.cs. Callbacks come from the game's
 * pump through mp_host.cb_take (the loader copies 1251, 1252 and 337 into its ring); the pump may stall for a second and more
 * (a window on no screen draws 1 frame/s, loading screens 7-9 s): nothing here waits for it, a session request is answered
 * whenever its copy is taken. Taken at the start of recv and join_request:
 *   1251 a friend's session request is accepted and remembered, anyone else's closed;
 *   1252 logged with its end reason only;
 *   337  a join request, kept for join_request (at most MP_STEAM_FLAT_JOINS, the oldest first).
 * Shutdown (plan S12b): the net thread stops the transport (it closes every session it touched), then calls
 * mp_steam_flat_close_all for the sessions accepted here whose messages the transport never read; the loader's Shutdown hook
 * then runs Steam's callbacks for about 1 s and only then calls the real SteamAPI_Shutdown. Once steam_enter answers 0 every
 * function here answers "Steam is not up" without calling Steam.
 * One net thread only, nothing allocates, SteamIDs and names never reach a log line. */
#ifndef MP_STEAM_FLAT_H
#define MP_STEAM_FLAT_H
#include "mpnet.h"
#include "steam.h"

#define MP_STEAM_FLAT_ACCEPTED 64u     /* sessions accepted and still open; a full list closes the request instead */
#define MP_STEAM_FLAT_JOINS    4u      /* join requests waiting (SteamworksApi MaxEarlyJoins) */
#define MP_STEAM_FLAT_FNS      25u

typedef struct mp_steam_flat {
    const mp_host *host;
    const mp_log *log;
    void *fn[MP_STEAM_FLAT_FNS];
    void *user, *friends, *apps, *msgs, *utils;   /* Steam's interfaces, fetched under the lock on first use */
    int ifaces;                                    /* 0 not yet, 1 fetched, -1 Steam gave a NULL interface: not up */
    uint64_t accepted[MP_STEAM_FLAT_ACCEPTED];
    unsigned naccepted;
    uint64_t join_from[MP_STEAM_FLAT_JOINS];
    char join_connect[MP_STEAM_FLAT_JOINS][MP_INVITE_MAX_CHARS + 1];
    unsigned njoin;
    uint32_t cb_dropped;                           /* the ring's count of lost callbacks, last seen */
    int closing;                                   /* close_all ran: every session request is closed, none accepted */
} mp_steam_flat;

/* Looks every function up through host->steam_sym and fills *api (ctx = f). MP_OK; MP_E_ARG; MP_E_IO (the game's Steam
 * library lacks one of them: *api is still filled and answers "Steam is not up", one log line names the first missing). */
int  mp_steam_flat_init(mp_steam_flat *f, const mp_host *host, const mp_log *log, mp_steam_api *api);
/* CloseSessionWithUser for every session accepted here and not closed since. Net thread, after the transport stopped. */
void mp_steam_flat_close_all(mp_steam_flat *f);

/* The net part's one adapter (net_main.c; S17b names it the default mp_net_steam_src): the API over host's Steam, NULL when
 * Steam did not come up (host->steam_init != 0) or the library lacks a function (then steam_off). Called once by mpnet_start;
 * the adapter lives in this file's static memory (README rule 4 exception, like g_net). mp_steam_flat_stop closes what it
 * accepted (no-op without an adapter): the net thread calls it after the session's transport stopped. */
const mp_steam_api *mp_steam_flat_source(const mp_host *host);
void mp_steam_flat_stop(void);

#endif
