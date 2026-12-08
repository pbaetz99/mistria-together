/* vsnprintf for the freestanding Windows build (no CRT, so no libc and no ntdll import): d i u x X c s p %, flags - 0 + space,
 * width, precision (also *), length hh h l ll z j t. No floats, no %n, no allocation, no recursion, one pass; the output is
 * cut at cap - 1 and NUL-terminated like C99, the return value is the length the full text would have. Anything else
 * prints as written. Tested against the host libc by tests/test_minifmt.c. */
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>

#ifndef MP_VSNPRINTF
#define MP_VSNPRINTF mp_vsnprintf
#endif

typedef struct { char *buf; size_t cap, n; } fmt_out;

static void put(fmt_out *o, char c)
{
    if (o->n + 1 < o->cap)
        o->buf[o->n] = c;
    o->n++;
}

static void pad(fmt_out *o, char c, long count)
{
    for (long i = 0; i < count && i < 4096; i++)
        put(o, c);
}

int MP_VSNPRINTF(char *buf, size_t cap, const char *fmt, va_list ap)
{
    fmt_out o = { buf, cap, 0 };
    for (const char *f = fmt; *f; f++) {
        if (*f != '%') {
            put(&o, *f);
            continue;
        }
        const char *start = f++;
        int left = 0, zero = 0, plus = 0, space = 0;
        for (;; f++) {
            if (*f == '-') left = 1;
            else if (*f == '0') zero = 1;
            else if (*f == '+') plus = 1;
            else if (*f == ' ') space = 1;
            else break;
        }
        long width = 0, prec = -1;
        if (*f == '*') {
            int w = va_arg(ap, int);
            left |= w < 0;
            width = w < 0 ? (w < -4096 ? 4096 : -w) : w > 4096 ? 4096 : w;   /* INT_MIN must not overflow */
            f++;
        } else
            for (; *f >= '0' && *f <= '9'; f++)
                width = width * 10 + (*f - '0') > 4096 ? 4096 : width * 10 + (*f - '0');
        if (*f == '.') {
            f++;
            prec = 0;
            if (*f == '*') {
                int p = va_arg(ap, int);
                prec = p < 0 ? -1 : p;
                f++;
            } else
                for (; *f >= '0' && *f <= '9'; f++)
                    prec = prec * 10 + (*f - '0') > 4096 ? 4096 : prec * 10 + (*f - '0');
        }
        int len = 0;   /* -2 hh, -1 h, 0 int, 1 long, 2 long long or size_t or intmax_t or ptrdiff_t (all 64 bit here) */
        if (*f == 'h') { len = -1; f++; if (*f == 'h') { len = -2; f++; } }
        else if (*f == 'l') { len = 1; f++; if (*f == 'l') { len = 2; f++; } }
        else if (*f == 'z' || *f == 'j' || *f == 't') { len = 2; f++; }
        char conv = *f;
        char tmp[24];
        const char *body = tmp;
        size_t bl = 0;
        const char *sign = "";
        int numeric = 0;
        if (conv == 'd' || conv == 'i') {
            long long v = len == 2 || len == 1 ? (len == 2 ? va_arg(ap, long long) : (long long)va_arg(ap, long))
                          : len == -1 ? (short)va_arg(ap, int) : len == -2 ? (signed char)va_arg(ap, int) : va_arg(ap, int);
            unsigned long long u = v < 0 ? 0ull - (unsigned long long)v : (unsigned long long)v;
            sign = v < 0 ? "-" : plus ? "+" : space ? " " : "";
            char r[24];
            size_t k = 0;
            do { r[k++] = (char)('0' + u % 10); u /= 10; } while (u);
            while (k) tmp[bl++] = r[--k];
            numeric = 1;
            if (prec == 0 && v == 0) bl = 0;
        } else if (conv == 'u' || conv == 'x' || conv == 'X') {
            unsigned long long u = len == 2 ? va_arg(ap, unsigned long long) : len == 1 ? (unsigned long long)va_arg(ap, unsigned long)
                                   : len == -1 ? (unsigned short)va_arg(ap, unsigned) : len == -2 ? (unsigned char)va_arg(ap, unsigned)
                                   : va_arg(ap, unsigned);
            unsigned base = conv == 'u' ? 10 : 16;
            const char *digits = conv == 'X' ? "0123456789ABCDEF" : "0123456789abcdef";
            char r[24];
            size_t k = 0;
            do { r[k++] = digits[u % base]; u /= base; } while (u);
            while (k) tmp[bl++] = r[--k];
            numeric = 1;
            if (prec == 0 && bl == 1 && tmp[0] == '0') bl = 0;   /* "%.0u" of 0 prints nothing */
        } else if (conv == 'p') {
            uintptr_t u = (uintptr_t)va_arg(ap, void *);
            if (!u) {
                body = "(nil)";
                bl = 5;
            } else {
                char r[24];
                size_t k = 0;
                while (u) { r[k++] = "0123456789abcdef"[u & 15]; u >>= 4; }
                sign = "0x";
                while (k) tmp[bl++] = r[--k];
            }
        } else if (conv == 'c') {
            tmp[0] = (char)va_arg(ap, int);
            bl = 1;
        } else if (conv == 's') {
            body = va_arg(ap, const char *);
            if (!body) body = "(null)";
            while (body[bl] && (prec < 0 || (long)bl < prec)) bl++;
        } else if (conv == '%') {
            put(&o, '%');
            continue;
        } else {   /* unknown or cut off: print what was written */
            for (const char *q = start; q <= f && *q; q++) put(&o, *q);
            if (!*f) break;
            continue;
        }
        size_t sl = 0;
        while (sign[sl]) sl++;
        long zeros = numeric && prec > (long)bl ? prec - (long)bl : 0;
        long total = (long)sl + zeros + (long)bl;
        long fill = width > total ? width - total : 0;
        if (numeric && prec >= 0) zero = 0;   /* C: the 0 flag is ignored when a precision is given */
        if (!left && !zero) pad(&o, ' ', fill);
        for (size_t i = 0; i < sl; i++) put(&o, sign[i]);
        if (!left && zero && conv != 's' && conv != 'c') pad(&o, '0', fill);
        else if (!left && zero) pad(&o, ' ', fill);
        pad(&o, '0', zeros);
        for (size_t i = 0; i < bl; i++) put(&o, body[i]);
        if (left) pad(&o, ' ', fill);
    }
    if (cap) o.buf[o.n < cap - 1 ? o.n : cap - 1] = 0;
    return (int)o.n;
}
