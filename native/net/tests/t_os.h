/* The few OS calls tests/test_plat.c needs besides plat.h: sleep, folders, file existence, a private temp folder, strstr.
 * Linux uses libc; the Windows build is freestanding (win/winapi.h, test runtime win/test_rt.c). Test code only. */
#ifndef T_OS_H
#define T_OS_H
#include "../plat.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static inline const char *t_strstr(const char *h, const char *n)
{
    size_t k = strlen(n);
    for (; *h; h++)
        if (memcmp(h, n, k) == 0)
            return h;
    return NULL;
}

#ifdef _WIN32
#include "../win/winapi.h"

/* never shorter than asked, measured on the same clock as plat_mono_us (Sleep alone can end a timer tick early) */
static inline void t_usleep(unsigned us)
{
    uint64_t end = plat_mono_us() + us;
    while (plat_mono_us() < end)
        Sleep(1);
}

static inline int t_wide(const char *s, WCHAR *w, int cap) { return MultiByteToWideChar(CP_UTF8, 0, s, -1, w, cap) > 0; }
static inline int t_exists(const char *p)
{
    WCHAR w[260];
    return t_wide(p, w, 260) && GetFileAttributesW(w) != INVALID_FILE_ATTRIBUTES;
}
static inline int t_mkdir(const char *p)   /* 0 = made */
{
    WCHAR w[260];
    return t_wide(p, w, 260) && CreateDirectoryW(w, NULL) ? 0 : -1;
}
static inline int t_rmdir(const char *p)
{
    WCHAR w[260];
    return t_wide(p, w, 260) && RemoveDirectoryW(w) ? 0 : -1;
}

/* A symbolic link at link to target; 0 = made. Windows may refuse it (no privilege and no developer mode): the test then skips. */
static inline int t_symlink(const char *target, const char *link, int is_dir)
{
    WCHAR wt[260], wl[260];
    if (!t_wide(target, wt, 260) || !t_wide(link, wl, 260))
        return -1;
    for (WCHAR *c = wt; *c; c++)
        if (*c == '/')
            *c = '\\';
    for (WCHAR *c = wl; *c; c++)
        if (*c == '/')
            *c = '\\';
    return CreateSymbolicLinkW(wl, wt, (is_dir ? 1u : 0u) | 2u /* ALLOW_UNPRIVILEGED_CREATE */) ? 0 : -1;
}

/* A new empty folder under the temp folder, forward slashes (both kinds work in CreateFileW). 0 = made. */
static inline int t_tmpdir(char *out, size_t cap)
{
    WCHAR w[260];
    DWORD n = GetTempPathW(260, w);
    if (n == 0 || n > 200)
        return -1;
    char base[520];
    int k = WideCharToMultiByte(CP_UTF8, 0, w, (int)n, base, (int)sizeof base - 1, NULL, NULL);
    if (k <= 0)
        return -1;
    base[k] = 0;
    for (int i = 0; i < k; i++)
        if (base[i] == '\\')
            base[i] = '/';
    if (snprintf(out, cap, "%splat-test-%u-%u", base, (unsigned)GetCurrentProcessId(), (unsigned)(plat_mono_us() & 0xffffff)) >= (int)cap)
        return -1;
    return t_mkdir(out);
}

#else
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static inline void t_usleep(unsigned us) { usleep((useconds_t)us); }
static inline int t_exists(const char *p) { return access(p, F_OK) == 0; }
static inline int t_mkdir(const char *p) { return mkdir(p, 0755); }
static inline int t_rmdir(const char *p) { return rmdir(p); }
static inline int t_symlink(const char *target, const char *link, int is_dir) { (void)is_dir; return symlink(target, link); }
static inline int t_tmpdir(char *out, size_t cap)
{
    if (snprintf(out, cap, "%s/plat-test-XXXXXX", getenv("TMPDIR") ? getenv("TMPDIR") : "/tmp") >= (int)cap)
        return -1;
    return mkdtemp(out) ? 0 : -1;
}
#endif
#endif
