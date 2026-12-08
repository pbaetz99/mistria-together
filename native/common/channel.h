/* Shim channel core: platform-neutral C11, no libc, no allocation. Protocol: docs/PLAN-V6-NETCODE.md section 3.
 *
 * The game calls steam_unlock_achievement(name); the shim hooks SteamAPI_ISteamUserStats_SetAchievement and hands every
 * name that starts with "mp|" to mp_chan_set instead of Steam (the hook then returns false, so the game sends no
 * StoreStats). Names never contain NUL; payloads are text, normally JSON.
 *
 *   "mp|io|<payload>"   payload empty = only drain; "!echo <x>" = queue <x> back to the game (self-test; <x> is split at
 *                       MP_CHAN_SEP into several messages); anything else = one message for the bridge (game -> relay).
 *                       Payloads longer than MP_CHAN_MSG_MAX are dropped whole and counted (a cut JSON is useless).
 *
 * After every mp|io call the slot (the value of the environment variable MOMI_MP_IN, read by GML with
 * environment_get_variable right after the call) holds
 *
 *   SEP <proto> | <seq> | <drop> | <count>   then count times   SEP <message>
 *
 * SEP = 0x1e (record separator: not NUL, never raw in JSON). The first character is the separator itself, so GML takes it
 * with string_char_at(slot, 1) and needs no literal. seq = accepted sends, drop = messages dropped so far (both
 * directions, too long or ring full), count = messages in this slot. Bridge->game messages that do not fit stay queued
 * for the next call; nothing is ever written past MP_CHAN_SLOT_MAX. One writer (the mp|io call, under the mutex) and
 * one reader (GML, directly after it); a second reader or writer of MOMI_MP_IN is not supported.
 *
 * The bridge (UDP loopback to the relay, platform code, may run on another thread) uses mp_chan_take_out / mp_chan_put_in. */
#ifndef MP_CHANNEL_H
#define MP_CHANNEL_H
#include <stddef.h>
#include <stdint.h>

#define MP_CHAN_PROTO     2u                     /* 1 was the GML-buffer layout of the P0 spike */
#define MP_CHAN_SEP       0x1e
#define MP_CHAN_HDR_MAX   48u                    /* SEP + four u32 in decimal + three '|' = at most 44 */
#ifndef MP_CHAN_MSG_MAX
#if defined(_WIN32)
/* Windows: a user-defined environment variable holds at most 32 767 characters (SetEnvironmentVariableW docs). Header,
 * one SEP, "MOMI_MP_IN=" and NUL fit beside 32 700; UTF-16 units never outnumber UTF-8 bytes, so a byte limit is safe. */
#define MP_CHAN_MSG_MAX   32700u
#else
#define MP_CHAN_MSG_MAX   65524u                 /* measured in the game (P0.3) */
#endif
#endif
#define MP_CHAN_SLOT_MAX  (MP_CHAN_HDR_MAX + 1u + MP_CHAN_MSG_MAX)   /* slot text without NUL */
#define MP_CHAN_NAME_MAX  (MP_CHAN_MSG_MAX + 64u)
#define MP_CHAN_SLOTS     8u                     /* per direction; when full the oldest message is dropped */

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

typedef struct { uint32_t calls, bad_name, dropped_out, dropped_in; } mp_chan_stats_t;

/* slot: MP_CHAN_SLOT_MAX + 1 bytes the shim owns (Linux: the value part of the putenv string). publish (may be NULL) is
 * called under the mutex after each slot write (Windows: SetEnvironmentVariableW). Call once, before the first mp_chan_set. */
void mp_chan_init(char *slot, void (*publish)(const char *slot, uint32_t len));
void mp_chan_stats(mp_chan_stats_t *out);

/* Hook side. 1 = name was ours, do NOT forward to Steam (return false); 0 = not ours, forward. */
int mp_chan_set(const char *name);

/* Bridge side. take_out: >0 message length copied to dst, 0 nothing pending, -1 message did not fit dst (dropped).
 * put_in: 0 ok, -1 too long or contains NUL or MP_CHAN_SEP (dropped and counted). */
int mp_chan_take_out(uint8_t *dst, uint32_t cap);
int mp_chan_put_in(const uint8_t *src, uint32_t len);
#endif
