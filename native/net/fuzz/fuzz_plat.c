/* libFuzzer target for the text boundaries of plat_linux.c: log lines (any bytes, any length, from the partner via names and
 * presence) through the log ring, and IP text through plat_addr_parse. Invariants: take output is one NUL-terminated block
 * that fits PLAT_LOG_TAKE_MAX, ends in '\n' and has no control characters besides those newlines; the ring never holds more
 * than PLAT_LOG_LINES; a parsed address has family 4 or 6 and the given port. */
#include "../mp_err.h"
#include "../plat.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static plat_logring r;
    static int ready;
    static char line[MP_LOG_LINE_MAX + 300], out[PLAT_LOG_TAKE_MAX];
    if (!ready) {
        if (plat_logring_init(&r) != MP_OK)
            abort();
        ready = 1;
    }
    size_t i = 0;
    while (i < size) {
        uint8_t op = data[i++];
        size_t len = op >> 2;   /* 0..63, scaled below so lines past MP_LOG_LINE_MAX occur */
        len = len * 9u > sizeof line - 1 ? sizeof line - 1 : len * 9u;
        if (len > size - i)
            len = size - i;
        memcpy(line, data + i, len);
        line[len] = 0;
        i += len;
        if ((op & 3u) == 0 || (op & 3u) == 1) {
            plat_logring_sink(&r, (int)(op & 3u) + 2, line);
            if (r.count > PLAT_LOG_LINES)
                abort();
        } else if ((op & 3u) == 2) {
            int n = plat_logring_take(&r, out, sizeof out);
            if (n < 0 || (size_t)n >= sizeof out || (n && (out[n - 1] != '\n' || strlen(out) != (size_t)n)))
                abort();
            for (int k = 0; k < n; k++)
                if (((unsigned char)out[k] < 0x20 && out[k] != '\n') || out[k] == 0x7f)
                    abort();
        } else {
            plat_addr a;
            int rc = plat_addr_parse(line, (uint16_t)len, &a);
            if (rc == MP_OK && ((a.family != 4 && a.family != 6) || a.port != (uint16_t)len))
                abort();
            if (rc != MP_OK && rc != MP_E_FORMAT)
                abort();
        }
    }
    return 0;
}
