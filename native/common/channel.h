/* Shim channel core: platform-neutral C11, no libc, no allocation. Layout: docs/PLAN-V6-NETCODE.md section 3.
 *
 * The game calls steam_unlock_achievement(str) / steam_achievement_is_unlocked(str); the shim hooks
 * SteamAPI_ISteamUserStats_SetAchievement / GetAchievement and hands every name that starts with "mp|" to this file
 * instead of Steam. Names never contain NUL; the payload is text, e.g. JSON.
 *
 *   Set  "mp|io|<addr decimal>|<cap decimal>|<payload>"
 *        payload (may be empty) is queued for the bridge; if addr != 0, queued bridge->game messages are written
 *        into the GML buffer at addr (buffer_get_address) before the call returns. "!echo <x>" as payload queues
 *        "<x>" back to the game (end-to-end selftest of the buffer path).
 *   Get  "mp|ping|<proto>"  achieved = shim alive and proto == MP_CHAN_PROTO
 *        "mp|rdy"           achieved = a bridge->game message is waiting
 *        "mp|up"            achieved = the bridge (transport thread) is connected
 *
 * GML buffer (fixed size, created once). Header = 8 little-endian u32 (GML assembles them from buffer_u8 reads):
 *   0 magic MP_CHAN_MAGIC | 4 cap (whole buffer; GML writes both once) | 8 count | 12 used | 16 seq | 20 drop
 *   | 24 proto | 28 up    (count..up are written by the shim)
 *   32..32+used: count messages, each followed by one NUL (GML: buffer_read(buffer_string) until NUL).
 *   seq = accepted sends (mp|io calls with a payload), drop = messages dropped so far. A message that does not fit
 *   behind the ones already written stays queued; nothing is ever written past cap.
 *
 * The bridge thread (UDP loopback to the relay, platform code) uses mp_chan_take_out / mp_chan_put_in.
 * All functions are thread safe; the game thread never blocks beyond a short mutex hold and never allocates. */
#ifndef MP_CHANNEL_H
#define MP_CHANNEL_H
#include <stddef.h>
#include <stdint.h>

#define MP_CHAN_PROTO     1u
#define MP_CHAN_MAGIC     0x3142504Du            /* "MPB1" */
#define MP_CHAN_HDR       32u                    /* GML buffer header bytes, see above */
#define MP_CHAN_MSG_MAX   65524u                 /* one message; longer ones are dropped and counted */
#define MP_CHAN_NAME_MAX  (MP_CHAN_MSG_MAX + 64u)
#define MP_CHAN_SLOTS     8u                     /* per direction; when full the oldest message is dropped */
#define MP_CHAN_PULL_MAX  (1u << 20)             /* largest GML buffer the shim will write into */

/* mutex: pthread on POSIX, CRITICAL_SECTION on Windows (declared here, so do not include windows.h) */
#if defined(_WIN32)
typedef struct { void *opaque[5]; } mp_mutex_t;  /* sizeof(CRITICAL_SECTION) on x64 */
__declspec(dllimport) void __stdcall InitializeCriticalSection(void *);
__declspec(dllimport) void __stdcall EnterCriticalSection(void *);
__declspec(dllimport) void __stdcall LeaveCriticalSection(void *);
#define MP_MUTEX_INIT(m)   InitializeCriticalSection(m)
#define MP_MUTEX_LOCK(m)   EnterCriticalSection(m)
#define MP_MUTEX_UNLOCK(m) LeaveCriticalSection(m)
#else
#include <pthread.h>
typedef pthread_mutex_t mp_mutex_t;
#define MP_MUTEX_INIT(m)   pthread_mutex_init((m), NULL)
#define MP_MUTEX_LOCK(m)   pthread_mutex_lock(m)
#define MP_MUTEX_UNLOCK(m) pthread_mutex_unlock(m)
#endif

typedef struct { uint32_t calls, bad_name, bad_addr, dropped_out, dropped_in; } mp_chan_stats_t;

/* Returns 1 if [p, p+n) is committed, writable memory of this process. NULL (default) rejects every buffer write. */
typedef int (*mp_addr_ok_fn)(void *p, size_t n);

void mp_chan_init(void);                          /* idempotent; call once before the first hook call */
void mp_chan_set_addr_check(mp_addr_ok_fn fn);
void mp_chan_set_bridge(int up);                  /* transport thread: connected or not */
void mp_chan_stats(mp_chan_stats_t *out);

/* Hook side. Return 1 = name was ours, do NOT forward to Steam; 0 = not ours, forward. */
int mp_chan_set(const char *name);                /* then the hook must return false, so the game skips StoreStats */
int mp_chan_get(const char *name, int *achieved);

/* Write queued bridge->game messages into the GML buffer at buf (what mp|io does after queuing). Validates magic and
 * cap before touching memory. Returns the number of messages written, -1 buffer refused (nothing written), -2 a message
 * can never fit the buffer and was dropped (the others were still written). Messages that merely do not fit now stay queued. */
int mp_chan_pull(uint8_t *buf, uint32_t cap);

/* Bridge side. take_out: >0 message length copied to dst, 0 nothing pending, -1 message did not fit (dropped). */
int mp_chan_take_out(uint8_t *dst, uint32_t cap);
int mp_chan_put_in(const uint8_t *src, uint32_t len);   /* 0 ok, -1 too long or contains NUL */
#endif
