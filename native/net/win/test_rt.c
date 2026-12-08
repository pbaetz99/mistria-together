/* Test runtime of the Windows build: entry point, console output and malloc for tests/test_*.c (the product has none of it). */
#include "winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct mp_file { unsigned id; };
FILE mp_stdout = { (unsigned)-11 }, mp_stderr = { (unsigned)-12 };   /* STD_OUTPUT_HANDLE, STD_ERROR_HANDLE */

static int vfprintf_(FILE *f, const char *fmt, va_list ap)
{
    char line[1024];
    int n = vsnprintf(line, sizeof line, fmt, ap);
    DWORD put = 0;
    if (n > 0)
        WriteFile(GetStdHandle(f->id), line, (DWORD)(n < (int)sizeof line ? n : (int)sizeof line - 1), &put, NULL);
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
int main(void);
__attribute__((no_stack_protector)) void mainCRTStartup(void)
{
    mp_rt_init();
    ExitProcess((unsigned)main());
}
