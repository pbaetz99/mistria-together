/* Freestanding runtime of the Windows build (no CRT): the libc functions the net part and the compiler call, the stack
 * protector cookie (/GS), __chkstk, and the Control Flow Guard hooks with the load configuration lld needs for /guard:cf.
 * Everything here is OS-independent code except mp_rt_init and DllMain. See ../README.md "Windows build". */
#include "winapi.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

/* ---------- libc subset ---------- */
/* rep movsb / stosb: a plain loop could be turned into a call to the function it implements. */

void *memcpy(void *d, const void *s, size_t n)
{
    void *r = d;
    __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) : : "memory");
    return r;
}

void *memmove(void *d, const void *s, size_t n)
{
    unsigned char *dp = d;
    const unsigned char *sp = s;
    if (n == 0 || dp <= sp || dp >= sp + n)
        return memcpy(d, s, n);
    dp += n - 1;   /* overlap with the destination above the source: copy backwards */
    sp += n - 1;
    __asm__ volatile("std\n\trep movsb\n\tcld" : "+D"(dp), "+S"(sp), "+c"(n) : : "memory", "cc");
    return d;
}

void *memset(void *d, int c, size_t n)
{
    void *r = d;
    __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"((unsigned char)c) : "memory");
    return r;
}

int memcmp(const void *a, const void *b, size_t n)
{
    const unsigned char *x = a, *y = b;
    for (size_t i = 0; i < n; i++)
        if (x[i] != y[i])
            return x[i] < y[i] ? -1 : 1;
    return 0;
}

size_t strnlen(const char *s, size_t cap)
{
    size_t n = 0;
    while (n < cap && s[n])
        n++;
    return n;
}
size_t strlen(const char *s)
{
    size_t n = 0;
    while (s[n])
        n++;
    return n;
}
int strcmp(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return (unsigned char)*a - (unsigned char)*b;
}
int strncmp(const char *a, const char *b, size_t n)
{
    for (; n; n--, a++, b++) {
        if (*a != *b || !*a)
            return (unsigned char)*a - (unsigned char)*b;
    }
    return 0;
}
char *strrchr(const char *s, int c)
{
    const char *last = NULL;
    for (;; s++) {
        if (*s == (char)c)
            last = s;
        if (*s == 0)
            return (char *)last;
    }
}
char *strchr(const char *s, int c)
{
    for (;; s++) {
        if (*s == (char)c)
            return (char *)s;
        if (*s == 0)
            return NULL;
    }
}
char *strncpy(char *d, const char *s, size_t n)   /* pads with NUL like the standard one */
{
    size_t i = 0;
    for (; i < n && s[i]; i++)
        d[i] = s[i];
    for (; i < n; i++)
        d[i] = 0;
    return d;
}

#define MP_VSNPRINTF vsnprintf
#include "minifmt.c"

int snprintf(char *buf, size_t cap, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, cap, fmt, ap);
    va_end(ap);
    return n;
}

/* ---------- /GS: stack cookie ---------- */

static __attribute__((noreturn)) void fast_fail(unsigned code)
{
    __asm__ volatile("int $0x29" : : "c"(code) : "memory");   /* __fastfail: ends the process at once, no handler runs */
    __builtin_unreachable();
}

uintptr_t __security_cookie = 0x00002B992DDFA232ull;   /* the compiler's default; mp_rt_init replaces it before any code runs */

__attribute__((noinline)) void __security_check_cookie(uintptr_t c)
{
    if (c != __security_cookie)
        fast_fail(2);   /* FAST_FAIL_STACK_COOKIE_CHECK_FAILURE */
}

/* Same sources as the CRT's __security_init_cookie: time, counter, process, thread, a stack address. Plain kernel32 calls,
 * safe in DllMain. The top 16 bits stay zero like the CRT's x64 cookie, so a string overflow cannot copy it. */
__attribute__((no_stack_protector)) void mp_rt_init(void)
{
    FILETIME ft;
    int64_t qpc = 0;
    GetSystemTimeAsFileTime(&ft);
    QueryPerformanceCounter(&qpc);
    uintptr_t c = ((uintptr_t)ft.hi << 32) ^ ft.lo ^ (uintptr_t)qpc ^ ((uintptr_t)GetCurrentProcessId() << 32)
                  ^ GetCurrentThreadId() ^ (uintptr_t)&ft;
    c &= 0x0000FFFFFFFFFFFFull;
    if (c == 0 || c == 0x00002B992DDFA232ull)
        c = 0x00002B992DDFA233ull;
    __security_cookie = c;
}

/* The DLL entry point. Nothing but the cookie happens here: no loader-lock work (README). */
__attribute__((no_stack_protector)) BOOL WINAPI DllMain(HANDLE self, DWORD reason, void *reserved)
{
    (void)self;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH)
        mp_rt_init();
    return 1;
}

/* ---------- __chkstk: probe each page of a big frame in order, so the guard page grows the stack; clobbers nothing but flags ---------- */
__asm__(".text\n"
        ".globl __chkstk\n"
        "__chkstk:\n"
        "  push %rcx\n"
        "  push %rax\n"
        "  cmp $0x1000, %rax\n"
        "  lea 24(%rsp), %rcx\n"
        "  jb 1f\n"
        "2:\n"
        "  sub $0x1000, %rcx\n"
        "  test %rcx, (%rcx)\n"
        "  sub $0x1000, %rax\n"
        "  cmp $0x1000, %rax\n"
        "  ja 2b\n"
        "1:\n"
        "  sub %rax, %rcx\n"
        "  test %rcx, (%rcx)\n"
        "  pop %rax\n"
        "  pop %rcx\n"
        "  ret\n");

/* ---------- /guard:cf ----------
 * Without a CRT nobody defines what the compiler's checks call and the loader fills in. On a process or Windows without
 * Control Flow Guard these defaults stay: no check, a plain jump. With CFG, ntdll writes the real functions into the two
 * pointers through the load configuration below. lld fills the __guard_* tables and flags (symbols it defines). */
extern char __guard_fids_table, __guard_fids_count, __guard_flags, __guard_iat_table, __guard_iat_count,
    __guard_longjmp_table, __guard_longjmp_count;
/* The two pointers live in ".00cfg", read-only like MSVC's: ntdll unprotects the page to write them. In writable .data a single
 * stray store would switch CFG off for the whole DLL (check_hardening.sh checks the section). Written in assembler because C
 * cannot name the section of a variable that the compiler itself references by a fixed symbol. */
__asm__(".text\n"
        "mp_guard_check_nop:\n  ret\n"                       /* rcx = target: no check */
        "mp_guard_dispatch_nop:\n  jmp *%rax\n"              /* rax = target: a plain jump */
        ".section .00cfg,\"dr\"\n.p2align 3\n"
        ".globl __guard_check_icall_fptr\n__guard_check_icall_fptr:\n  .quad mp_guard_check_nop\n"
        ".globl __guard_dispatch_icall_fptr\n__guard_dispatch_icall_fptr:\n  .quad mp_guard_dispatch_nop\n"
        ".text\n");

/* IMAGE_LOAD_CONFIG_DIRECTORY64 up to GuardLongJumpTargetCount (offset 192); the size field says so. The field values are
 * symbol addresses and counts the linker supplies, which C cannot write as constants, hence assembler. */
__asm__(".section .rdata,\"dr\"\n"
        ".globl _load_config_used\n"
        ".p2align 3\n"
        "_load_config_used:\n"
        "  .long 192\n"                          /* 0   Size */
        "  .fill 84, 1, 0\n"                     /* 4   up to SecurityCookie */
        "  .quad __security_cookie\n"            /* 88  SecurityCookie */
        "  .quad 0\n  .quad 0\n"                 /* 96  SEHandlerTable, count: none on x64 */
        "  .quad __guard_check_icall_fptr\n"     /* 112 GuardCFCheckFunctionPointer */
        "  .quad __guard_dispatch_icall_fptr\n"  /* 120 GuardCFDispatchFunctionPointer */
        "  .quad __guard_fids_table\n"           /* 128 GuardCFFunctionTable */
        "  .quad __guard_fids_count\n"           /* 136 GuardCFFunctionCount */
        "  .long __guard_flags\n"                /* 144 GuardFlags */
        "  .fill 12, 1, 0\n"                     /* 148 CodeIntegrity */
        "  .quad __guard_iat_table\n"            /* 160 GuardAddressTakenIatEntryTable */
        "  .quad __guard_iat_count\n"
        "  .quad __guard_longjmp_table\n"        /* 176 GuardLongJumpTargetTable */
        "  .quad __guard_longjmp_count\n");
