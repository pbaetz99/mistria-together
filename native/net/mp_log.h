/* Log interface. The sink belongs to the caller's state (no global logger): the net part gets it from the loader (mp_host.log,
 * plan 1.1) and passes the mp_log down. mp_logf formats into a fixed stack buffer of MP_LOG_LINE_MAX bytes, cuts longer lines,
 * never allocates, and may be called from any thread as long as the sink is thread-safe. Never log the code, tokens or
 * session keys; foreign text (names, presence) is cleaned before it gets here. */
#ifndef MP_LOG_H
#define MP_LOG_H

#define MP_LOG_LINE_MAX 512u   /* bytes including the NUL; longer lines end in "..." */

enum { MP_LOG_DEBUG = 0, MP_LOG_INFO = 1, MP_LOG_WARN = 2, MP_LOG_ERROR = 3 };

typedef struct mp_log {
    void (*sink)(void *ctx, int level, const char *line);   /* NULL: drop everything */
    void *ctx;
    int min_level;                                           /* lines below this level are not formatted */
} mp_log;

#if defined(__GNUC__) || defined(__clang__)
__attribute__((format(printf, 3, 4)))
#endif
void mp_logf(const mp_log *log, int level, const char *fmt, ...);

#endif
