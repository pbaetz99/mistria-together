/* Binary interface between the loader (shim-spike/shim.c, shim-windows/steam_api64_proxy.c) and the net part
 * (libmpnet.so / mpnet-<version>.dll), plan docs/PLAN-V6-INPROCESS.md 1.1 to 1.4. The two are separate libraries: updates swap
 * the net part without touching the loader, so this file is frozen per MPNET_ABI. Any change here is a small merge of its
 * own that raises MPNET_ABI and tests/test_abi.c with it. MPNET_ABI covers this file only: session.h never crosses the
 * library boundary and has its own build-time MP_SESSION_REV, so a change there turns no shipped loader away.
 * x64 only. Fixed-width fields, no OS header, usable from the freestanding Windows build. The loader looks the two exports
 * up by name (dlsym / GetProcAddress); the net part exports nothing else. */
#ifndef MPNET_H
#define MPNET_H
#include "mp_err.h"
#include "mp_log.h"
#include <stdint.h>

#define MPNET_ABI 1u

/* Steam callbacks the loader's GetNextCallback hook copies for the net part (SteamFlat.cs): the real call first, then the
 * first MPNET_CB_DATA_MAX bytes at most into a ring of MPNET_CB_RING_SLOTS; a full ring drops the callback and counts, never
 * waits. data is raw Steam bytes, cut at MPNET_CB_DATA_MAX, no NUL promised: every read stays within len. */
#define MPNET_CB_SESSION_REQUEST  1251     /* SteamNetworkingMessagesSessionRequest_t: the identity, 136 bytes */
#define MPNET_CB_SESSION_FAILED   1252     /* SteamNetworkingMessagesSessionFailed_t: longer than the buffer, kept up to
                                              the end of its end text (FailedEndText 184 + 128 chars) */
#define MPNET_CB_JOIN_REQUESTED   337      /* GameRichPresenceJoinRequested_t, 264 bytes */
#define MPNET_CB_DATA_MAX         312u
#define MPNET_CB_RING_SLOTS       16u

typedef struct mpnet_cb {
    int32_t  id;                           /* MPNET_CB_* */
    uint32_t len;                          /* bytes used in data, at most MPNET_CB_DATA_MAX */
    uint32_t dropped;                      /* callbacks lost to a full ring since the process started */
    uint8_t  data[MPNET_CB_DATA_MAX];
} mpnet_cb;

/* What the loader hands to mpnet_start. The loader owns it and keeps it, and everything it points to, alive and unchanged
 * until the process ends. Every function may be called from mpnet_start or the net thread at any time, takes ctx as its
 * first argument, never blocks longer than noted and never calls back into the net part. */
typedef struct mp_host {
    uint32_t abi;                          /* the loader's MPNET_ABI; first field, checked before any other is read */
    int32_t  steam_init;                   /* what the real SteamAPI_InitFlat returned; 0 = Steam is up, else the Steam
                                              path reports steam_off and UDP runs alone (plan 1.3) */
    void    *ctx;                          /* the loader's own state */

    /* Address of a flat-API function in the real Steam library, NULL when it has none of that name (Linux: RTLD_NEXT
     * as seen from the loader, Windows: GetProcAddress on steam_api64_orig.dll). Call the result only between
     * steam_enter and steam_leave. Never ask for InitFlat, Shutdown, ManualDispatch_* or anything that returns a
     * SteamAPICall_t: those belong to the game (plan 1.2). */
    void  *(*steam_sym)(void *ctx, const char *name);
    /* The Steam lock steam_mu. 1 = held, Steam may be called, steam_leave must follow soon (the Shutdown hook waits for
     * it at most 200 ms). 0 = Steam is dead or was never up: not held, do not call Steam, do not call steam_leave.
     * Once 0, always 0. May wait while the Shutdown hook holds the lock, and answers 0 then. Never nested: the lock is
     * not recursive, steam_leave comes before the next steam_enter. */
    int    (*steam_enter)(void *ctx);
    void   (*steam_leave)(void *ctx);
    /* Oldest callback of the ring into *out: 1 = copied, 0 = ring empty. Holds the ring lock for one copy. */
    int    (*cb_take)(void *ctx, mpnet_cb *out);

    /* Memory channel to the mod, the bridge side of ../common/channel.h (mp_chan_take_out / mp_chan_put_in, same
     * results). Both NULL and chan_msg_max 0 where the mod talks through files (Linux, until gate E6 says otherwise);
     * else both set and chan_msg_max > 0, never half of it. */
    int    (*chan_take)(void *ctx, uint8_t *dst, uint32_t cap);
    int    (*chan_put)(void *ctx, const uint8_t *src, uint32_t len);
    uint32_t chan_msg_max;                 /* MP_CHAN_MSG_MAX of the loader: longest message either way */
    uint32_t reserved;                     /* 0 */

    mp_log   log;                          /* the sink must be thread-safe */
    const char *data_dir;                  /* the mod's data folder, where the loader writes shim_state: absolute, UTF-8,
                                              NUL-terminated, no trailing separator, at most MPNET_DATA_DIR_MAX bytes */
} mp_host;

#define MPNET_DATA_DIR_MAX 896u            /* without the NUL; leaves the net part 127 bytes of PLAT_PATH_MAX for its files */

#if defined(_WIN32)
#define MPNET_EXPORT __declspec(dllexport)
#else
#define MPNET_EXPORT __attribute__((visibility("default")))
#endif

/* Called once by the loader's load thread after SteamAPI_InitFlat returned, never from a constructor or DllMain. Checks
 * the abi, takes all memory the net part will ever use, starts the one net thread "mp-net" and returns; it does not
 * wait for a connection. MP_OK; MP_E_ABI (host->abi is not this net part's MPNET_ABI: nothing was read past abi, nothing
 * runs, the loader reports abi_mismatch); MP_E_ARG (NULL or a required pointer missing: steam_sym, steam_enter,
 * steam_leave, cb_take and data_dir are required, the channel pair is not; or the channel is half filled);
 * MP_E_LIMIT (data_dir longer than MPNET_DATA_DIR_MAX); MP_E_FULL (no memory or no thread); MP_E_STATE (already started
 * in this process). On any error nothing keeps running. */
MPNET_EXPORT int mpnet_start(const mp_host *host);

/* Called by the loader's SteamAPI_Shutdown hook on the game thread, at most once, before it takes steam_mu itself. Tells
 * the net thread to stop (it sends Bye, clears the rich presence, writes the stopped status) and waits at most timeout_ms
 * for it (plan 1.3: 500). MP_OK (the net thread is done and will touch nothing again), MP_E_TIMEOUT (still running: the
 * loader goes on, steam_enter answers 0 from then on), MP_E_STATE (never started, or mpnet_start failed). No join, no
 * free, no unload: the library and its memory stay until the process ends.
 * The two calls never overlap, and that is the loader's job: its state loading -> up -> stopping (plan 1.2) keeps
 * mpnet_stop away while mpnet_start runs, and keeps mpnet_start from being called once a Shutdown was seen. */
MPNET_EXPORT int mpnet_stop(uint32_t timeout_ms);

/* What the loader casts the result of dlsym / GetProcAddress to. */
#define MPNET_START_NAME "mpnet_start"
#define MPNET_STOP_NAME  "mpnet_stop"
typedef int (*mpnet_start_fn)(const mp_host *host);
typedef int (*mpnet_stop_fn)(uint32_t timeout_ms);

#endif
