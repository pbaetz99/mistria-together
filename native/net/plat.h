/* Platform layer of the net part (plan AP2 Linux plat_linux.c, AP3 Windows plat_win.c): threads, lock and condition with a
 * time limit, clocks, OS random, atomic files, a child process (Windows), UDP sockets, a log ring. Only this header and its two .c files touch the OS.
 * Types are opaque storage so the header includes no OS header (same pattern as ../common/channel.h).
 * Errors are mp_err.h codes. Nothing here allocates after start except where noted (plat_dir_remove_tmp, first localtime). */
#ifndef PLAT_H
#define PLAT_H
#include "mp_log.h"
#include <stddef.h>
#include <stdint.h>

#define PLAT_PATH_MAX        1024u            /* bytes including NUL; longer paths are MP_E_LIMIT */
#define PLAT_RANDOM_MAX      256u             /* bytes per plat_random call (one getrandom without a short read) */
#define PLAT_UDP_MAX         65507u           /* largest UDP payload over IPv4 */
#define PLAT_UDP_BUFFER      (1024 * 1024)    /* SO_RCVBUF/SO_SNDBUF like LiteNetLib NetConstants.SocketBufferSize */
#define PLAT_WAIT_MAX_SOCKS  8u
#define PLAT_LOG_LINES       64u              /* log ring: full means the oldest line goes and is counted */
#define PLAT_LOG_TAKE_MAX    (MP_LOG_LINE_MAX + 160u)   /* buffer for plat_logring_take */
#define PLAT_LOG_FILE_MAX    (1024 * 1024)    /* like RelayLogFile.DefaultMaxBytes: past it the file becomes <path>.1 */

typedef union { unsigned char b[64]; uint64_t align; void *p; } plat_mutex;   /* pthread_mutex_t / SRWLOCK or CRITICAL_SECTION */
typedef union { unsigned char b[64]; uint64_t align; void *p; } plat_cond;    /* pthread_cond_t (monotonic) / CONDITION_VARIABLE */

/* --- threads: always detached (no join at exit, README thread rules); the caller signals "done" with a cond. Asynchronous
 * signals are blocked in the new thread so the game's handlers never run on it. Allocates a few bytes (start only).
 * MP_OK or MP_E_FULL (no thread). */
int plat_thread_start(void (*fn)(void *arg), void *arg);

int  plat_mutex_init(plat_mutex *m);            /* MP_OK or MP_E_FULL */
void plat_mutex_destroy(plat_mutex *m);         /* only when no thread holds or waits */
void plat_mutex_lock(plat_mutex *m);
void plat_mutex_unlock(plat_mutex *m);
/* MP_OK (held) or MP_E_TIMEOUT after about timeout_ms. Works when the holder died with the lock held (steam_mu, plan 1.3). */
int  plat_mutex_lock_timeout(plat_mutex *m, uint32_t timeout_ms);

int  plat_cond_init(plat_cond *c);              /* MP_OK or MP_E_FULL; waits on the monotonic clock */
void plat_cond_destroy(plat_cond *c);
void plat_cond_signal(plat_cond *c);
void plat_cond_broadcast(plat_cond *c);
/* m held on entry and on return. MP_OK (woken, maybe spuriously: recheck the predicate) or MP_E_TIMEOUT. */
int  plat_cond_wait_timeout(plat_cond *c, plat_mutex *m, uint32_t timeout_ms);

/* --- clocks */
uint64_t plat_mono_ms(void);                    /* monotonic, for guards and timeouts */
uint64_t plat_mono_us(void);
uint64_t plat_wall_ms(void);                    /* Unix time in ms, same epoch as plat_stamp.mtime_ns */

/* Local calendar time of a wall clock value (report names, their "at" field). off_min: minutes east of UTC. MP_OK or MP_E_IO. */
typedef struct plat_local { uint16_t year; uint8_t month, day, hour, minute, second; int16_t off_min; } plat_local;
int plat_local_time(uint64_t wall_ms, plat_local *out);

/* --- random: the OS generator only. MP_OK, MP_E_LIMIT (len > PLAT_RANDOM_MAX) or MP_E_RANDOM (error or short read: the
 * buffer is wiped and the caller ends the session, there is no fallback, plan 4.1 c). */
int plat_random(void *buf, size_t len);

/* --- this process's own command line in UTF-8, arguments split by spaces (Linux: /proc/self/cmdline), cut to cap - 1 bytes,
 * NUL-terminated. Length, 0 when there is none. Steam puts an invitation's connect string here when it starts the game for it
 * (unless the app has Steam's "launch command line" setting, then GetLaunchCommandLine has it). */
size_t plat_cmdline(char *out, size_t cap);

/* --- files. Missing file is MP_E_AGAIN ("nothing yet"), not an error. */
typedef struct plat_stamp { int64_t mtime_ns; uint64_t size, id; } plat_stamp;   /* changed when any field differs */
int plat_file_stamp(const char *path, plat_stamp *out);
/* Whole file into buf: length >= 0, MP_E_AGAIN (missing), MP_E_LIMIT (longer than cap), MP_E_IO. */
long plat_file_read(const char *path, void *buf, size_t cap);
/* Writes <path>.tmp, then renames it over path (readers see the old or the new file, never a mix). durable = fsync file and
 * folder first (bundles, journals; not for the 10 ms state files). MP_OK, MP_E_LIMIT (path), MP_E_IO (tmp is removed). */
int plat_file_write_atomic(const char *path, const void *data, size_t len, int durable);   /* one writer per path (the net thread) */
int plat_file_remove(const char *path);         /* MP_OK also when it was missing */
/* RelayFileStore.CleanupTemporaryFiles: removes *.tmp and *.part in dir (not below). Count removed, or MP_E_IO.
 * Allocates (opendir): call at start only. */
int plat_dir_remove_tmp(const char *dir);

/* --- child process (S20). Windows only: the install step starts MOMI there; Linux has no self-install and no such function. */
typedef struct plat_proc { intptr_t h; } plat_proc;   /* h == 0: none */
/* Starts exe with the command line "<exe>" plus args (NULL or text that is appended as it is) in the folder cwd, without a
 * window and without waiting for it. The child reads nothing (NUL) and writes what it prints to log_path (replaced). It
 * inherits these two handles and no other one of this process. While it lives, log_path cannot be removed or renamed
 * (opened without delete sharing): that is how a later start of the game sees that a child of the last one is still at work.
 * MP_OK, MP_E_AGAIN (no such exe), MP_E_LIMIT (a path or the command line is too long), MP_E_IO. */
int  plat_process_start(plat_proc *p, const char *exe, const char *args, const char *cwd, const char *log_path);
/* 1: it ended, *code is its exit code and p is closed. 0: still running. MP_E_ARG: no child. */
int  plat_process_poll(plat_proc *p, uint32_t *code);
/* Ends the child at once (it cannot clean up). plat_process_poll says when it is gone. */
void plat_process_kill(plat_proc *p);

/* --- UDP. One socket per family like LiteNetLib (IPv6 socket is v6-only, IPv4 sets don't-fragment for MTU discovery). */
typedef struct plat_sock { intptr_t h; uint16_t family; } plat_sock;   /* h < 0: closed; family 4 or 6 */
typedef struct plat_addr { uint16_t family, port; uint32_t scope; uint8_t ip[16]; } plat_addr;   /* family 4 or 6; v4 in ip[0..3] */

int  plat_net_init(void);                       /* once per process before the first socket (Windows: WSAStartup) */
int  plat_addr_parse(const char *ip, uint16_t port, plat_addr *out);   /* numeric IPv4 or IPv6 text; MP_E_FORMAT */
/* Non-blocking socket bound to bind_addr (port 0 = any free port). MP_OK, MP_E_IO (port taken, no IPv6, ...). */
int  plat_udp_open(plat_sock *s, const plat_addr *bind_addr);
int  plat_udp_local(const plat_sock *s, plat_addr *out);
void plat_udp_close(plat_sock *s);
/* MP_OK, MP_E_AGAIN (send buffer full: next round), MP_E_LIMIT (len > PLAT_UDP_MAX), MP_E_ARG (family mismatch), MP_E_IO. */
int  plat_udp_send(const plat_sock *s, const plat_addr *to, const void *buf, size_t len);
/* One datagram: length >= 0, MP_E_AGAIN (none queued), MP_E_LIMIT (longer than cap: dropped), MP_E_IO.
 * ICMP errors from earlier sends (port unreachable) are skipped, like LiteNetLib's SIO_UDP_CONNRESET off. */
long plat_udp_recv(const plat_sock *s, plat_addr *from, void *buf, size_t cap);
/* Waits until one of n sockets is readable or timeout_ms passed (n = 0: plain sleep). Bit i set = socks[i] readable;
 * 0 = timeout; MP_E_ARG (n > PLAT_WAIT_MAX_SOCKS), MP_E_IO (also: a socket in socks was already closed). */
int  plat_udp_wait(const plat_sock *socks, unsigned n, uint32_t timeout_ms);

/* --- memory: the one block mpnet_start takes (README rule 3), zeroed, 16-aligned, never given back. NULL: none left. */
void *plat_mem_take(size_t bytes);

/* --- a named lock between processes (InstanceLock.cs of the relay, plan 1.3 "Old relay still running"). Windows: the named
 * mutex name (ASCII, e.g. "Global\mt-relay-<sha16>"), taken without waiting; an abandoned one counts as taken by us. Linux: no
 * such lock (the installer stops the relay service), always MP_OK. MP_OK (held, give it back with plat_named_lock_give on the
 * same thread), MP_E_STATE (another process holds it), MP_E_IO, MP_E_ARG. */
typedef struct plat_named_lock { intptr_t h; } plat_named_lock;
/* UTF-8 text upper-cased like .NET's ToUpperInvariant (the relay's lock name); MP_OK, MP_E_LIMIT (out too small or in too long),
 * MP_E_FORMAT (not UTF-8). Linux: ASCII letters only, there is no named lock there to match. */
int  plat_upper_invariant(const char *in, char *out, size_t cap);
int  plat_named_lock_take(plat_named_lock *l, const char *name);
void plat_named_lock_give(plat_named_lock *l);

/* --- log ring: an mp_log sink any thread may call (lock held for one copy); the net thread empties it into a file. */
typedef struct plat_log_line { uint64_t wall_ms; int level; char text[MP_LOG_LINE_MAX]; } plat_log_line;
typedef struct plat_logring {
    plat_mutex mu;
    uint32_t head, count, lost;                 /* lost: lines pushed out by newer ones since the last take */
    plat_log_line line[PLAT_LOG_LINES];
} plat_logring;

int  plat_logring_init(plat_logring *r);
void plat_logring_sink(void *ring, int level, const char *line);   /* mp_log.sink, ctx = the ring */
/* Oldest line as "[yyyy-mm-dd hh:mm:ss] [WARN |ERROR ]text\n" (local time, control characters as '?'), preceded by a
 * "(n log lines lost)" line when lines were dropped. Length > 0, 0 = empty, MP_E_ARG (cap < PLAT_LOG_TAKE_MAX). */
int  plat_logring_take(plat_logring *r, char *out, size_t cap);
/* Appends every queued line to path, rolling to <path>.1 past PLAT_LOG_FILE_MAX. Lines written, or MP_E_IO (the rest
 * stays queued). Net thread only. */
int  plat_logring_flush(plat_logring *r, const char *path);

#endif
