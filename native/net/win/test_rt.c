/* Test runtime of the Windows build: entry point, console output and malloc for tests/test_*.c (the product has none of it). */
#include "winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* A stream: a console handle (std != 0, STD_OUTPUT_HANDLE and friends), a file read through a small buffer (h), or the OS random
 * source that the tests open as "/dev/urandom" (rnd: BCryptGenRandom, the same call the product uses). */
struct mp_file { unsigned std; void *h; int rnd; unsigned pos, len; char buf[1024]; };
FILE mp_stdout = { .std = (unsigned)-11 }, mp_stderr = { .std = (unsigned)-12 }, mp_stdin = { .std = (unsigned)-10 };

static int vfprintf_(FILE *f, const char *fmt, va_list ap)
{
    char line[1024];
    int n = vsnprintf(line, sizeof line, fmt, ap);
    DWORD put = 0;
    if (n > 0)
        WriteFile(GetStdHandle(f->std), line, (DWORD)(n < (int)sizeof line ? n : (int)sizeof line - 1), &put, NULL);
    return n;
}

int fprintf(FILE *f, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vfprintf_(f, fmt, ap);
    va_end(ap);
    return n;
}
int printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vfprintf_(stdout, fmt, ap);
    va_end(ap);
    return n;
}

int fflush(FILE *f) { (void)f; return 0; }   /* every write above goes straight to the handle */
int sprintf(char *dst, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(dst, (size_t)1 << 30, fmt, ap);
    va_end(ap);
    return n;
}

#define STREAMS 4
static FILE streams[STREAMS];
static int stream_used[STREAMS];
FILE *fopen(const char *path, const char *mode)
{
    if (mode[0] != 'r')
        return NULL;   /* the tests only read */
    int k = 0;
    while (k < STREAMS && stream_used[k])
        k++;
    if (k == STREAMS)
        return NULL;
    FILE *f = &streams[k];
    memset(f, 0, sizeof *f);
    if (strcmp(path, "/dev/urandom") == 0) {
        f->rnd = 1;
    } else {
        WCHAR w[260];
        size_t i = 0;
        for (; path[i] && i < 259; i++)
            w[i] = (WCHAR)(unsigned char)path[i];   /* ASCII paths only, "/" works as "\\" */
        if (path[i])
            return NULL;
        w[i] = 0;
        f->h = CreateFileW(w, 0x80000000u /* GENERIC_READ */, 7u /* share all */, NULL, 3u /* OPEN_EXISTING */, 0x80u, NULL);
        if (f->h == INVALID_HANDLE_VALUE)
            return NULL;
    }
    stream_used[k] = 1;
    return f;
}
int fclose(FILE *f)
{
    if (f->h && f->h != INVALID_HANDLE_VALUE)
        CloseHandle(f->h);
    stream_used[f - streams] = 0;
    return 0;
}
static int fgetc_(FILE *f)
{
    if (f->pos == f->len) {
        DWORD got = 0;
        HANDLE h = f->h ? f->h : GetStdHandle(f->std);
        if (!ReadFile(h, f->buf, sizeof f->buf, &got, NULL) || got == 0)
            return -1;
        f->pos = 0;
        f->len = got;
    }
    return (unsigned char)f->buf[f->pos++];
}
char *fgets(char *s, int n, FILE *f)
{
    int i = 0;
    while (i < n - 1) {
        int c = fgetc_(f);
        if (c < 0)
            break;
        s[i++] = (char)c;
        if (c == '\n')
            break;
    }
    s[i] = 0;
    return i ? s : NULL;
}
size_t fread(void *p, size_t size, size_t count, FILE *f)
{
    size_t want = size * count;
    if (f->rnd) {
        size_t done = 0;
        for (; done < want; done += 256) {   /* the same limit the product has per call */
            size_t k = want - done < 256 ? want - done : 256;
            if (BCryptGenRandom(NULL, (unsigned char *)p + done, (unsigned long)k, 2u /* USE_SYSTEM_PREFERRED_RNG */) != 0)
                return 0;
        }
        return count;
    }
    size_t got = 0;
    for (; got < want; got++) {
        int c = fgetc_(f);
        if (c < 0)
            break;
        ((unsigned char *)p)[got] = (unsigned char)c;
    }
    return size ? got / size : 0;
}

/* sscanf: exactly "%<width>x" (the hex readers of the tests); anything else returns 0 matches */
int sscanf(const char *s, const char *fmt, ...)
{
    if (fmt[0] != '%' || fmt[1] < '1' || fmt[1] > '8' || fmt[2] != 'x' || fmt[3])
        return 0;
    unsigned v = 0, digits = 0;
    for (; digits < (unsigned)(fmt[1] - '0'); digits++) {
        char c = s[digits];
        unsigned d = c >= '0' && c <= '9' ? (unsigned)(c - '0') : c >= 'a' && c <= 'f' ? (unsigned)(c - 'a' + 10)
                   : c >= 'A' && c <= 'F' ? (unsigned)(c - 'A' + 10) : 16u;
        if (d == 16u)
            break;
        v = v * 16u + d;
    }
    if (!digits)
        return 0;
    va_list ap;
    va_start(ap, fmt);
    *va_arg(ap, unsigned *) = v;
    va_end(ap);
    return 1;
}

size_t strcspn(const char *s, const char *reject)
{
    size_t n = 0;
    for (; s[n]; n++)
        for (const char *r = reject; *r; r++)
            if (s[n] == *r)
                return n;
    return n;
}
char *strtok(char *s, const char *delim)
{
    static char *rest;
    if (s)
        rest = s;
    if (!rest)
        return NULL;
    while (*rest && strchr(delim, *rest))
        rest++;
    if (!*rest)
        return rest = NULL;
    char *tok = rest;
    rest += strcspn(rest, delim);
    if (*rest)
        *rest++ = 0;
    else
        rest = NULL;
    return tok;
}
unsigned long long strtoull(const char *s, char **end, int base)
{
    unsigned long long v = 0;
    for (; *s >= '0' && *s < '0' + base && *s <= '9'; s++)
        v = v * (unsigned)base + (unsigned)(*s - '0');
    if (end)
        *end = (char *)s;
    return v;   /* decimal only, no sign, no overflow check: the tests pass short numbers */
}
long long strtoll(const char *s, char **end, int base)
{
    int neg = *s == '-';
    s += neg || *s == '+';
    long long v = (long long)strtoull(s, end, base);
    return neg ? -v : v;
}
long strtol(const char *s, char **end, int base) { return (long)strtoll(s, end, base); }
long atol(const char *s) { return strtol(s, NULL, 10); }
int atoi(const char *s) { return (int)atol(s); }
char *strcpy(char *d, const char *s)
{
    char *r = d;
    while ((*d++ = *s++))
        ;
    return r;
}
void *aligned_alloc(size_t align, size_t n) { return align <= 16 ? HeapAlloc(GetProcessHeap(), 0, n) : NULL; }   /* HeapAlloc gives 16 */

void *malloc(size_t n) { return HeapAlloc(GetProcessHeap(), 0, n); }
void *calloc(size_t a, size_t b)
{
    if (b && a > (size_t)-1 / b)
        return NULL;
    return HeapAlloc(GetProcessHeap(), 8 /* HEAP_ZERO_MEMORY */, a * b);
}
void free(void *p)
{
    if (p)
        HeapFree(GetProcessHeap(), 0, p);
}

void mp_rt_init(void);
int main(int, char **);
__attribute__((no_stack_protector)) void mainCRTStartup(void)
{
    static char *argv[] = { "test", NULL };   /* no command line parsing: test_handshake's --peer mode is a Linux interop tool */
    mp_rt_init();
    ExitProcess((unsigned)main(1, argv));
}
