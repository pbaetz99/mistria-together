#include "mp_log.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

void mp_logf(const mp_log *log, int level, const char *fmt, ...)
{
    if (!log || !log->sink || !fmt || level < log->min_level)
        return;
    char line[MP_LOG_LINE_MAX];
    va_list ap;
    va_start(ap, fmt);
    /* shortcut: libc vsnprintf (no allocation for the plain %d/%s/%u formats we use); the freestanding Windows build (AP3)
     * maps this to ntdll's _vsnprintf or its own formatter. */
    int n = vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    if (n < 0)
        return;
    if ((unsigned)n >= sizeof line)
        memcpy(line + sizeof line - 4, "...", 4);
    log->sink(log->ctx, level, line);
}
