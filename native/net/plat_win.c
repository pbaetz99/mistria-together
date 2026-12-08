/* plat.h on Windows (AP3, S10a). Freestanding like ../shim-windows (no CRT, no windows.h): win/winapi.h declares what is
 * called, imports come from KERNEL32, WS2_32 and bcrypt only (win/allowed-imports.txt). Same behaviour as plat_linux.c; the
 * differences are marked "Windows:". Never run on a real Windows yet: see README.md "Windows-Bau". Paths are UTF-8 on the
 * plat.h side and UTF-16 for Win32; '/' works as separator. */
#include "plat.h"
#include "mp_err.h"
#include "win/winapi.h"
#include <string.h>

_Static_assert(sizeof(SRWLOCK) <= sizeof(plat_mutex) && sizeof(CONDITION_VARIABLE) <= sizeof(plat_cond), "plat types too small");

#define SRW(m) ((SRWLOCK *)(void *)(m)->b)
#define CV(c) ((CONDITION_VARIABLE *)(void *)(c)->b)
#define IO_RETRIES 64                  /* loops have a bound too (README rule 1) */
#define REPLACE_BUDGET_US 100000u      /* rename over, or open, a file that a reader or a scanner holds for a moment: retried this long */
#define REPLACE_RETRY_MS 2u            /* Sleep(2) lasts up to one timer tick (about 16 ms), so the budget is in time, not in tries */
#define UNIX_EPOCH_100NS 116444736000000000ull   /* 1601-01-01 to 1970-01-01 in 100 ns steps */

static int busy(DWORD err) { return err == ERROR_ACCESS_DENIED || err == ERROR_SHARING_VIOLATION; }

/* ---------- threads ---------- */

typedef struct { void (*fn)(void *); void *arg; } start_t;

static DWORD WINAPI trampoline(void *p)
{
    start_t st = *(start_t *)p;
    HeapFree(GetProcessHeap(), 0, p);
    st.fn(st.arg);
    return 0;
}

int plat_thread_start(void (*fn)(void *arg), void *arg)
{
    if (!fn)
        return MP_E_ARG;
    start_t *st = HeapAlloc(GetProcessHeap(), 0, sizeof *st);   /* once per thread, at start only */
    if (!st)
        return MP_E_FULL;
    *st = (start_t){ fn, arg };
    HANDLE h = CreateThread(NULL, 0, trampoline, st, 0, NULL);
    if (!h) {
        HeapFree(GetProcessHeap(), 0, st);
        return MP_E_FULL;
    }
    CloseHandle(h);   /* detached: nobody joins */
    return MP_OK;
}

/* Windows: SRWLOCK and CONDITION_VARIABLE are one pointer each, need no destroy, and a lock stays locked when its holder died. */
int plat_mutex_init(plat_mutex *m)
{
    if (!m)
        return MP_E_FULL;
    InitializeSRWLock(SRW(m));
    return MP_OK;
}
void plat_mutex_destroy(plat_mutex *m) { (void)m; }
void plat_mutex_lock(plat_mutex *m) { AcquireSRWLockExclusive(SRW(m)); }
void plat_mutex_unlock(plat_mutex *m) { ReleaseSRWLockExclusive(SRW(m)); }

int plat_mutex_lock_timeout(plat_mutex *m, uint32_t timeout_ms)
{
    /* try plus 1 ms sleeps on the monotonic clock, like plat_linux.c; Sleep(1) may take a whole timer tick (about 15 ms) */
    uint64_t end = plat_mono_ms() + timeout_ms;
    for (;;) {
        if (TryAcquireSRWLockExclusive(SRW(m)))
            return MP_OK;
        if (plat_mono_ms() >= end)
            return MP_E_TIMEOUT;
        Sleep(1);
    }
}

int plat_cond_init(plat_cond *c)
{
    if (!c)
        return MP_E_FULL;
    InitializeConditionVariable(CV(c));
    return MP_OK;
}
void plat_cond_destroy(plat_cond *c) { (void)c; }
void plat_cond_signal(plat_cond *c) { WakeConditionVariable(CV(c)); }
void plat_cond_broadcast(plat_cond *c) { WakeAllConditionVariable(CV(c)); }

/* Windows timed waits count from the last timer tick and can end up to one tick (about 15 ms) before the time is up, measured
 * on the monotonic clock. The contract says "after about timeout_ms": a wait is only called a timeout once the clock agrees. */
static uint32_t left_ms(uint64_t end_us)
{
    uint64_t now = plat_mono_us();
    return now >= end_us ? 0 : (uint32_t)((end_us - now + 999u) / 1000u);   /* rounded up: never a 0 ms busy loop */
}

int plat_cond_wait_timeout(plat_cond *c, plat_mutex *m, uint32_t timeout_ms)
{
    if (timeout_ms == INFINITE)
        timeout_ms = INFINITE - 1;   /* INFINITE is a wait without end; here every wait ends, as on Linux */
    uint64_t end = plat_mono_us() + (uint64_t)timeout_ms * 1000u;
    uint32_t t = timeout_ms;
    for (;;) {
        if (SleepConditionVariableSRW(CV(c), SRW(m), t, 0))
            return MP_OK;
        if (GetLastError() != ERROR_TIMEOUT)
            return MP_OK;   /* any other failure: treated as a spurious wake, the caller rechecks */
        t = left_ms(end);
        if (t == 0)
            return MP_E_TIMEOUT;
    }
}

/* ---------- clocks ---------- */

uint64_t plat_mono_us(void)
{
    int64_t t = 0, f = 1;
    QueryPerformanceCounter(&t);
    QueryPerformanceFrequency(&f);
    if (f <= 0)
        return 0;
    uint64_t sec = (uint64_t)t / (uint64_t)f, rem = (uint64_t)t % (uint64_t)f;   /* split: t * 1e6 would overflow after months */
    return sec * 1000000u + rem * 1000000u / (uint64_t)f;
}
uint64_t plat_mono_ms(void) { return plat_mono_us() / 1000u; }

static uint64_t unix_100ns(void)
{
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    uint64_t t = ((uint64_t)ft.hi << 32) | ft.lo;
    return t > UNIX_EPOCH_100NS ? t - UNIX_EPOCH_100NS : 0;
}
uint64_t plat_wall_ms(void) { return unix_100ns() / 10000u; }

/* ---------- random ---------- */

int plat_random(void *buf, size_t len)
{
    if (!buf && len)
        return MP_E_ARG;
    if (len > PLAT_RANDOM_MAX)
        return MP_E_LIMIT;
    if (len == 0)
        return MP_OK;
    if (BCryptGenRandom(NULL, buf, (DWORD)len, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {   /* never short: all or an error */
        volatile unsigned char *p = buf;   /* wipe the way explicit_bzero does: the compiler may not drop it */
        for (size_t i = 0; i < len; i++)
            p[i] = 0;
        return MP_E_RANDOM;
    }
    return MP_OK;
}

/* ---------- files ---------- */

/* UTF-8 to UTF-16 into a MAX_PATH-sized buffer. MP_E_LIMIT: too long, MP_E_FORMAT: not UTF-8.
 * shortcut: paths of 260 or more units fail (no \\?\ prefix); the data folder is far below, widen it with the prefix if that changes. */
#define WPATH_MAX 260
static int to_wide(const char *s, WCHAR *w, size_t extra)
{
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, (int)(WPATH_MAX - extra));
    if (n > 0)
        return MP_OK;
    return GetLastError() == ERROR_INSUFFICIENT_BUFFER ? MP_E_LIMIT : MP_E_FORMAT;
}

static int not_there(DWORD err) { return err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND; }

static int64_t ft_unix_ns(const FILETIME *f)
{
    uint64_t t = ((uint64_t)f->hi << 32) | f->lo;
    return (int64_t)((t - UNIX_EPOCH_100NS) * 100u);   /* before 1970 wraps negative, like st_mtim */
}

int plat_file_stamp(const char *path, plat_stamp *out)
{
    WCHAR w[WPATH_MAX];
    BY_HANDLE_FILE_INFORMATION fi;
    if (!path || !out)
        return MP_E_ARG;
    if (to_wide(path, w, 0) != MP_OK)
        return MP_E_IO;
    HANDLE h = CreateFileW(w, FILE_READ_ATTRIBUTES, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE)
        return not_there(GetLastError()) ? MP_E_AGAIN : MP_E_IO;
    BOOL ok = GetFileInformationByHandle(h, &fi);
    CloseHandle(h);
    if (!ok)
        return MP_E_IO;
    out->mtime_ns = ft_unix_ns(&fi.written);
    out->size = ((uint64_t)fi.size_hi << 32) | fi.size_lo;
    out->id = ((uint64_t)fi.index_hi << 32) | fi.index_lo;   /* Windows: the NTFS file index, new after a rename over the file like an inode */
    return MP_OK;
}

long plat_file_read(const char *path, void *buf, size_t cap)
{
    WCHAR w[WPATH_MAX];
    if (!path || (!buf && cap) || cap > (size_t)0x7fffffff)
        return MP_E_ARG;
    if (to_wide(path, w, 0) != MP_OK)
        return MP_E_IO;
    /* share all, also DELETE: a writer's rename over this file must not fail because a reader is open */
    HANDLE h = CreateFileW(w, GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    uint64_t end = plat_mono_us() + REPLACE_BUDGET_US;
    while (h == INVALID_HANDLE_VALUE && plat_mono_us() < end) {   /* the instant of a rename over the file: denied, then fine */
        if (!busy(GetLastError()))
            break;   /* (a folder is denied for good: costs the whole bounded wait, never happens in the product) */
        Sleep(REPLACE_RETRY_MS);
        h = CreateFileW(w, GENERIC_READ, FILE_SHARE_ALL, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    }
    if (h == INVALID_HANDLE_VALUE)
        return not_there(GetLastError()) ? MP_E_AGAIN : MP_E_IO;
    size_t got = 0;
    long rc = MP_E_IO;
    for (int i = 0; i < IO_RETRIES * 1024; i++) {
        char probe;
        DWORD n = 0;
        BOOL ok = got < cap ? ReadFile(h, (char *)buf + got, (DWORD)(cap - got), &n, NULL) : ReadFile(h, &probe, 1, &n, NULL);
        if (!ok)
            break;
        if (n == 0) {
            rc = (long)got;
            break;
        }
        if (got == cap) {   /* a byte past cap: the file is too long (or grew while we read) */
            rc = MP_E_LIMIT;
            break;
        }
        got += n;
    }
    CloseHandle(h);
    return rc;
}

static int write_all(HANDLE h, const void *data, size_t len)
{
    const char *p = data;
    for (int i = 0; len && i < IO_RETRIES * 1024; i++) {
        DWORD n = 0, chunk = len > 0x10000000u ? 0x10000000u : (DWORD)len;
        if (!WriteFile(h, p, chunk, &n, NULL) || n == 0)
            return MP_E_IO;
        p += n;
        len -= n;
    }
    return len ? MP_E_IO : MP_OK;
}

/* Rename of the open temp file over the target with POSIX semantics (Windows 10 1709 or later): replaces a target that a reader
 * has open with FILE_SHARE_DELETE, which plain MoveFileEx does not on NTFS. */
static BOOL rename_posix(HANDLE h, const WCHAR *to)
{
    union { FILE_RENAME_INFO i; char raw[sizeof(FILE_RENAME_INFO) + WPATH_MAX * sizeof(WCHAR)]; } u;
    size_t n = 0;
    while (to[n])
        n++;
    memset(&u, 0, sizeof u);
    u.i.flags = FILE_RENAME_FLAG_REPLACE_IF_EXISTS | FILE_RENAME_FLAG_POSIX_SEMANTICS;
    u.i.name_len = (DWORD)(n * sizeof(WCHAR));
    memcpy(u.raw + offsetof(FILE_RENAME_INFO, name), to, n * sizeof(WCHAR));
    return SetFileInformationByHandle(h, FileRenameInfoEx, &u, (DWORD)(sizeof(FILE_RENAME_INFO) + n * sizeof(WCHAR)));
}

/* Moves the written temp file wt over wp. First by handle with POSIX semantics; if Windows does not know that (old build, other
 * file system) the handle is closed and MoveFileEx does it. A reader without FILE_SHARE_DELETE or a scanner makes either one fail
 * with ACCESS_DENIED or SHARING_VIOLATION for a moment: retried for REPLACE_BUDGET_US, the net thread is held that long at most. */
static int replace_over(HANDLE *h, const WCHAR *wt, const WCHAR *wp, int durable)
{
    uint64_t end = plat_mono_us() + REPLACE_BUDGET_US;
    int posix = 1;
    for (;;) {
        BOOL ok = posix ? rename_posix(*h, wp)
                        : MoveFileExW(wt, wp, MOVEFILE_REPLACE_EXISTING | (durable ? MOVEFILE_WRITE_THROUGH : 0));
        if (ok)   /* Windows: a folder cannot be flushed on its own; durable asks the flush of the renamed file (POSIX) or write-through (MoveFileEx) */
            return posix && durable && !FlushFileBuffers(*h) ? MP_E_IO : MP_OK;
        DWORD err = GetLastError();
        if (posix && !busy(err)) {
            CloseHandle(*h);   /* MoveFileEx needs the temp file closed */
            *h = INVALID_HANDLE_VALUE;
            posix = 0;
            continue;
        }
        if (!busy(err) || plat_mono_us() >= end)
            return MP_E_IO;
        Sleep(REPLACE_RETRY_MS);
    }
}

int plat_file_write_atomic(const char *path, const void *data, size_t len, int durable)
{
    WCHAR wt[WPATH_MAX], wp[WPATH_MAX];
    if (!path || (!data && len))
        return MP_E_ARG;
    size_t pl = strlen(path);
    if (pl == 0 || pl + sizeof ".tmp" > PLAT_PATH_MAX)
        return MP_E_LIMIT;
    if (to_wide(path, wp, 0) != MP_OK)
        return MP_E_IO;   /* Windows: a path over 259 units is an I/O error here, plat.h only limits it to PLAT_PATH_MAX */
    size_t wl = 0;
    while (wp[wl])
        wl++;
    if (wl + 5 > WPATH_MAX)
        return MP_E_IO;
    memcpy(wt, wp, wl * sizeof(WCHAR));
    memcpy(wt + wl, u".tmp", 5 * sizeof(WCHAR));   /* same name as RelayFileStore, so the start-up cleanup finds leftovers */
    /* DELETE access: the rename below is done on this handle */
    HANDLE h = CreateFileW(wt, GENERIC_WRITE | DELETE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE)
        return MP_E_IO;
    int rc = write_all(h, data, len);
    if (rc == MP_OK && durable && !FlushFileBuffers(h))
        rc = MP_E_IO;
    if (rc == MP_OK)
        rc = replace_over(&h, wt, wp, durable);
    if (h != INVALID_HANDLE_VALUE && !CloseHandle(h) && rc == MP_OK)
        rc = MP_E_IO;
    if (rc != MP_OK)
        DeleteFileW(wt);
    return rc;
}

int plat_file_remove(const char *path)
{
    WCHAR w[WPATH_MAX];
    if (!path)
        return MP_E_ARG;
    if (to_wide(path, w, 0) != MP_OK)
        return MP_E_IO;
    return DeleteFileW(w) || not_there(GetLastError()) ? MP_OK : MP_E_IO;
}

static int wends_ci(const WCHAR *s, size_t n, const WCHAR *suffix, size_t k)
{
    if (n <= k)
        return 0;
    for (size_t i = 0; i < k; i++) {
        WCHAR a = s[n - k + i];
        if (a >= 'A' && a <= 'Z')
            a = (WCHAR)(a + 32);   /* Windows file names ignore case: ".TMP" is a leftover too */
        if (a != suffix[i])
            return 0;
    }
    return 1;
}

int plat_dir_remove_tmp(const char *dir)
{
    WCHAR pat[WPATH_MAX], full[WPATH_MAX];
    WIN32_FIND_DATAW fd;   /* 592 bytes: below the frame limit */
    if (!dir)
        return MP_E_ARG;
    if (!*dir)
        return MP_E_IO;   /* "" would become the pattern "\\*": the root of the current drive */
    if (to_wide(dir, pat, 2) != MP_OK)
        return MP_E_IO;
    size_t dl = 0;
    while (pat[dl])
        dl++;
    if (dl > 0 && (pat[dl - 1] == '/' || pat[dl - 1] == '\\'))
        dl--;
    pat[dl] = '\\';
    pat[dl + 1] = '*';
    pat[dl + 2] = 0;
    HANDLE h = FindFirstFileW(pat, &fd);
    if (h == INVALID_HANDLE_VALUE)
        return MP_E_IO;
    memcpy(full, pat, (dl + 1) * sizeof(WCHAR));   /* folder plus backslash; the name is appended per entry */
    int removed = 0;
    BOOL more = 1;
    for (int i = 0; more && i < 100000; i++) {   /* shortcut: stops after 100 000 entries; the mp folder holds dozens */
        size_t n = 0;
        while (fd.name[n])
            n++;
        if (!(fd.attrs & FILE_ATTRIBUTE_DIRECTORY) && (wends_ci(fd.name, n, u".tmp", 4) || wends_ci(fd.name, n, u".part", 5))
            && dl + 1 + n < WPATH_MAX) {
            memcpy(full + dl + 1, fd.name, (n + 1) * sizeof(WCHAR));
            if (DeleteFileW(full))
                removed++;
        }
        more = FindNextFileW(h, &fd);
    }
    FindClose(h);
    return removed;
}

/* ---------- child process (S20: the install step starts MOMI) ---------- */

#define CMD_MAX 1024   /* UTF-16 units of the command line: the quoted exe path and the arguments */

static HANDLE open_inheritable(const WCHAR *path, DWORD access, DWORD share, DWORD disp)
{
    SECURITY_ATTRIBUTES sa = { sizeof sa, NULL, 1 };
    return CreateFileW(path, access, share, &sa, disp, FILE_ATTRIBUTE_NORMAL, NULL);
}

int plat_process_start(plat_proc *p, const char *exe, const char *args, const char *cwd, const char *log_path)
{
    WCHAR wexe[WPATH_MAX], wcwd[WPATH_MAX], wlog[WPATH_MAX], cmd[CMD_MAX];
    union { void *align; unsigned char b[128]; } list;   /* one attribute needs 48 bytes; more than 128 fails below, nothing is cut */
    if (!p)
        return MP_E_ARG;
    p->h = 0;
    if (!exe || !cwd || !log_path)
        return MP_E_ARG;
    if (to_wide(exe, wexe, 0) != MP_OK || to_wide(cwd, wcwd, 0) != MP_OK || to_wide(log_path, wlog, 0) != MP_OK)
        return MP_E_LIMIT;
    size_t n = 0;
    cmd[n++] = '"';   /* quoted: a path with blanks is one argument, and no other program can be meant */
    for (size_t i = 0; wexe[i]; i++) {
        if (wexe[i] == '/')
            wexe[i] = '\\';
        cmd[n++] = wexe[i];
    }
    cmd[n++] = '"';
    cmd[n] = 0;
    if (args && *args) {
        cmd[n++] = ' ';
        if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, args, -1, cmd + n, (int)(CMD_MAX - n)) <= 0)
            return MP_E_LIMIT;
    }
    for (WCHAR *c = wcwd; *c; c++)
        if (*c == '/')
            *c = '\\';
    DWORD a = GetFileAttributesW(wexe);
    if (a == INVALID_FILE_ATTRIBUTES || (a & FILE_ATTRIBUTE_DIRECTORY))
        return MP_E_AGAIN;
    HANDLE in = open_inheritable(u"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, OPEN_EXISTING);
    /* no delete sharing: as long as the child (or this process) holds the log, nobody can remove or rename it (plat.h) */
    HANDLE out = open_inheritable(wlog, GENERIC_WRITE, FILE_SHARE_READ, CREATE_ALWAYS);
    int rc = MP_E_IO;
    if (in != INVALID_HANDLE_VALUE && out != INVALID_HANDLE_VALUE) {
        HANDLE both[2] = { in, out };
        size_t size = sizeof list;
        STARTUPINFOEXW six;
        PROCESS_INFORMATION pi;
        memset(&six, 0, sizeof six);
        six.si.cb = sizeof six;
        six.si.flags = STARTF_USESTDHANDLES;
        six.si.std_in = in;
        six.si.std_out = six.si.std_err = out;
        six.attrs = &list;
        /* the handle list: without it the child would get every inheritable handle of the game, not only these two */
        if (InitializeProcThreadAttributeList(&list, 1, 0, &size)) {
            if (UpdateProcThreadAttribute(&list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, both, sizeof both, NULL, NULL)
                && CreateProcessW(wexe, cmd, NULL, NULL, 1, CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT, NULL, wcwd, &six.si, &pi)) {
                CloseHandle(pi.thread);
                p->h = (intptr_t)pi.process;
                rc = MP_OK;
            }
            DeleteProcThreadAttributeList(&list);
        }
    }
    if (in != INVALID_HANDLE_VALUE)
        CloseHandle(in);
    if (out != INVALID_HANDLE_VALUE)
        CloseHandle(out);
    return rc;
}

int plat_process_poll(plat_proc *p, uint32_t *code)
{
    DWORD c = 0;
    if (!p || !p->h)
        return MP_E_ARG;
    if (!GetExitCodeProcess((HANDLE)p->h, &c))
        return MP_E_IO;
    if (c == STILL_ACTIVE)   /* shortcut: a child that ends with exit code 259 looks alive until the caller's time limit; upgrade to a wait on the handle if one does */
        return 0;
    CloseHandle((HANDLE)p->h);
    p->h = 0;
    if (code)
        *code = c;
    return 1;
}

void plat_process_kill(plat_proc *p)
{
    if (p && p->h)
        TerminateProcess((HANDLE)p->h, 1);
}

/* ---------- UDP ---------- */

int plat_net_init(void)
{
    WSADATA_W d;
    return WSAStartup(0x0202, &d) == 0 ? MP_OK : MP_E_IO;   /* counted by Windows; no WSACleanup, nothing is torn down (README) */
}

/* Windows: own parser instead of InetPtonA, so both platforms accept the same text: dotted decimal without leading zeros,
 * IPv6 with one "::", up to eight groups of at most four hex digits, optional dotted IPv4 tail; no scope, no port. */
static int parse_v4(const char *s, size_t n, uint8_t out[4])
{
    size_t i = 0;
    for (int part = 0; part < 4; part++) {
        unsigned v = 0, digits = 0;
        while (i < n && s[i] >= '0' && s[i] <= '9') {
            v = v * 10u + (unsigned)(s[i++] - '0');
            if (++digits > 3 || v > 255u)
                return 0;
        }
        if (digits == 0 || (digits > 1 && s[i - digits] == '0'))
            return 0;
        out[part] = (uint8_t)v;
        if (part < 3 && (i >= n || s[i++] != '.'))
            return 0;
    }
    return i == n;
}

static int hexval(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; }

static int parse_v6(const char *s, uint8_t out[16])
{
    uint16_t head[8], tail[8];
    unsigned nh = 0, nt = 0;
    int gap = 0;
    size_t i = 0, n = strlen(s);
    if (n == 0 || n > 45)
        return 0;
    if (s[0] == ':') {
        if (s[1] != ':')
            return 0;
        gap = 1;
        i = 2;
    }
    while (i < n) {
        uint16_t *dst = gap ? tail : head;
        unsigned *cnt = gap ? &nt : &nh;
        size_t j = i;
        unsigned v = 0, digits = 0;
        while (j < n && hexval(s[j]) >= 0 && digits < 5) {
            v = v * 16u + (unsigned)hexval(s[j++]);
            digits++;
        }
        if (j < n && s[j] == '.') {   /* dotted IPv4 tail takes two groups and must be last */
            uint8_t b[4];
            if (!parse_v4(s + i, n - i, b) || nh + nt > 6)
                return 0;
            dst[(*cnt)++] = (uint16_t)(b[0] << 8 | b[1]);
            dst[(*cnt)++] = (uint16_t)(b[2] << 8 | b[3]);
            i = n;
            break;
        }
        if (digits == 0 || digits > 4 || nh + nt >= 8)
            return 0;
        dst[(*cnt)++] = (uint16_t)v;
        i = j;
        if (i == n)
            break;
        if (s[i] != ':')
            return 0;
        i++;
        if (i < n && s[i] == ':') {   /* "::" */
            if (gap)
                return 0;
            gap = 1;
            i++;
        } else if (i == n)
            return 0;   /* trailing single ':' */
    }
    if (gap ? nh + nt > 7 : nh != 8)
        return 0;
    memset(out, 0, 16);
    for (unsigned k = 0; k < nh; k++) {
        out[2 * k] = (uint8_t)(head[k] >> 8);
        out[2 * k + 1] = (uint8_t)head[k];
    }
    for (unsigned k = 0; k < nt; k++) {
        unsigned pos = 8 - nt + k;
        out[2 * pos] = (uint8_t)(tail[k] >> 8);
        out[2 * pos + 1] = (uint8_t)tail[k];
    }
    return 1;
}

int plat_addr_parse(const char *ip, uint16_t port, plat_addr *out)
{
    if (!ip || !out)
        return MP_E_ARG;
    memset(out, 0, sizeof *out);
    out->port = port;
    if (parse_v4(ip, strlen(ip), out->ip))
        out->family = 4;
    else if (parse_v6(ip, out->ip))
        out->family = 6;
    else
        return MP_E_FORMAT;
    return MP_OK;
}

static uint16_t swap16(uint16_t v) { return (uint16_t)(v << 8 | v >> 8); }   /* host is little endian, the wire is big endian */

static int to_sa(const plat_addr *a, sockaddr_storage_w *ss)
{
    memset(ss, 0, sizeof *ss);
    if (a->family == 4) {
        sockaddr_in_w *s4 = (sockaddr_in_w *)ss;
        s4->family = AF_INET;
        s4->port = swap16(a->port);
        memcpy(s4->addr, a->ip, 4);
        return (int)sizeof *s4;
    }
    if (a->family == 6) {
        sockaddr_in6_w *s6 = (sockaddr_in6_w *)ss;
        s6->family = AF_INET6;
        s6->port = swap16(a->port);
        s6->scope = a->scope;
        memcpy(s6->addr, a->ip, 16);
        return (int)sizeof *s6;
    }
    return 0;
}

static int from_sa(const sockaddr_storage_w *ss, plat_addr *a)
{
    memset(a, 0, sizeof *a);
    if (ss->family == AF_INET) {
        const sockaddr_in_w *s4 = (const sockaddr_in_w *)ss;
        a->family = 4;
        a->port = swap16(s4->port);
        memcpy(a->ip, s4->addr, 4);
        return MP_OK;
    }
    if (ss->family == AF_INET6) {
        const sockaddr_in6_w *s6 = (const sockaddr_in6_w *)ss;
        a->family = 6;
        a->port = swap16(s6->port);
        a->scope = s6->scope;
        memcpy(a->ip, s6->addr, 16);
        return MP_OK;
    }
    return MP_E_FORMAT;
}

static void opt_int(SOCKET s, int level, int name, int val) { setsockopt(s, level, name, (const char *)&val, (int)sizeof val); }

int plat_udp_open(plat_sock *s, const plat_addr *bind_addr)
{
    sockaddr_storage_w ss;
    int sl;
    if (!s)
        return MP_E_ARG;
    s->h = -1;
    if (!bind_addr || !(sl = to_sa(bind_addr, &ss)))
        return MP_E_ARG;
    SOCKET fd = socket(ss.family, SOCK_DGRAM, IPPROTO_UDP);
    if (fd == INVALID_SOCKET)
        return MP_E_IO;
    unsigned long nonblock = 1;
    DWORD ret = 0;
    int connreset = 0;   /* BOOL FALSE */
    /* best effort like LiteNetLib BindSocket */
    opt_int(fd, SOL_SOCKET, SO_RCVBUF, PLAT_UDP_BUFFER);
    opt_int(fd, SOL_SOCKET, SO_SNDBUF, PLAT_UDP_BUFFER);
    if (bind_addr->family == 6)
        opt_int(fd, IPPROTO_IPV6, IPV6_V6ONLY, 1);
    else {
        opt_int(fd, IPPROTO_IP, IP_TTL, 255);           /* NetConstants.SocketTTL */
        opt_int(fd, IPPROTO_IP, IP_DONTFRAGMENT, 1);    /* MTU discovery stays honest */
    }
    /* an ICMP "port unreachable" from an earlier send must not turn into WSAECONNRESET on the next receive (LiteNetLib does the same) */
    WSAIoctl(fd, SIO_UDP_CONNRESET, &connreset, sizeof connreset, NULL, 0, &ret, NULL, NULL);
    if (ioctlsocket(fd, FIONBIO, &nonblock) != 0 || bind(fd, &ss, sl) != 0) {
        closesocket(fd);
        return MP_E_IO;
    }
    s->h = (intptr_t)fd;
    s->family = bind_addr->family;
    return MP_OK;
}

int plat_udp_local(const plat_sock *s, plat_addr *out)
{
    sockaddr_storage_w ss;
    int sl = (int)sizeof ss;
    if (!s || s->h < 0 || !out)
        return MP_E_ARG;
    if (getsockname((SOCKET)s->h, &ss, &sl) != 0)
        return MP_E_IO;
    return from_sa(&ss, out);
}

void plat_udp_close(plat_sock *s)
{
    if (s && s->h >= 0) {
        closesocket((SOCKET)s->h);
        s->h = -1;
    }
}

int plat_udp_send(const plat_sock *s, const plat_addr *to, const void *buf, size_t len)
{
    sockaddr_storage_w ss;
    int sl;
    if (!s || s->h < 0 || !to || to->family != s->family || (!buf && len) || !(sl = to_sa(to, &ss)))
        return MP_E_ARG;
    if (len > PLAT_UDP_MAX)
        return MP_E_LIMIT;
    for (int i = 0; i < IO_RETRIES; i++) {
        if (sendto((SOCKET)s->h, buf, (int)len, 0, &ss, sl) == (int)len)
            return MP_OK;
        int err = WSAGetLastError();
        if (err == WSAEINTR || err == WSAECONNRESET || err == WSAECONNREFUSED)   /* a stale ICMP error from an earlier send */
            continue;
        if (err == WSAEWOULDBLOCK || err == WSAENOBUFS)
            return MP_E_AGAIN;
        if (err == WSAEMSGSIZE)   /* above the path MTU with don't-fragment set */
            return MP_E_LIMIT;
        return MP_E_IO;
    }
    return MP_E_AGAIN;
}

long plat_udp_recv(const plat_sock *s, plat_addr *from, void *buf, size_t cap)
{
    if (!s || s->h < 0 || !from || (!buf && cap) || cap > 0x7fffffffu)
        return MP_E_ARG;
    for (int i = 0; i < IO_RETRIES; i++) {
        sockaddr_storage_w ss;
        int sl = (int)sizeof ss;
        int n = recvfrom((SOCKET)s->h, buf, (int)cap, 0, &ss, &sl);
        if (n >= 0) {
            if (from_sa(&ss, from) != MP_OK)
                continue;
            return n;
        }
        int err = WSAGetLastError();
        if (err == WSAEMSGSIZE)   /* Windows hands over the first cap bytes and drops the rest: longer than cap, dropped whole */
            return MP_E_LIMIT;
        if (err == WSAEINTR || err == WSAECONNRESET || err == WSAECONNREFUSED)
            continue;
        return err == WSAEWOULDBLOCK ? MP_E_AGAIN : MP_E_IO;
    }
    return MP_E_AGAIN;
}

int plat_udp_wait(const plat_sock *socks, unsigned n, uint32_t timeout_ms)
{
    WSAPOLLFD p[PLAT_WAIT_MAX_SOCKS];
    unsigned idx[PLAT_WAIT_MAX_SOCKS], m = 0;
    if (n > PLAT_WAIT_MAX_SOCKS || (n && !socks) || timeout_ms > 0x7fffffffu)
        return MP_E_ARG;
    for (unsigned i = 0; i < n; i++) {
        if (socks[i].h < 0)
            continue;   /* closed here: ignored, like poll() ignores a negative fd */
        p[m] = (WSAPOLLFD){ .fd = (SOCKET)socks[i].h, .events = POLLRDNORM };
        idx[m++] = i;
    }
    if (m == 0) {   /* nothing to watch (also n == 0): a plain sleep, like plat_linux.c */
        Sleep(timeout_ms);
        return 0;
    }
    uint64_t end = plat_mono_us() + (uint64_t)timeout_ms * 1000u;
    uint32_t t = timeout_ms;
    int got;
    while ((got = WSAPoll(p, m, (int)t)) == 0 && (t = left_ms(end)) != 0) {}   /* a tick-early timeout waits for the rest */
    if (got < 0)
        return MP_E_IO;
    int mask = 0;
    for (unsigned k = 0; k < m; k++) {
        if (p[k].revents & POLLNVAL)   /* a stale copy of a closed socket: report it, or the caller would spin on a 0 ms "timeout" */
            return MP_E_IO;
        if (p[k].revents & (POLLRDNORM | POLLERR | POLLHUP))
            mask |= 1 << idx[k];
    }
    return mask;
}

/* ---------- log ring (same as plat_linux.c except the clock text and the file append) ---------- */

int plat_logring_init(plat_logring *r)
{
    if (!r)
        return MP_E_ARG;
    memset(r, 0, sizeof *r);
    return plat_mutex_init(&r->mu);
}

void plat_logring_sink(void *ring, int level, const char *line)
{
    plat_logring *r = ring;
    if (!r || !line)
        return;
    uint64_t now = plat_wall_ms();
    plat_mutex_lock(&r->mu);
    uint32_t slot = (r->head + r->count) % PLAT_LOG_LINES;
    if (r->count == PLAT_LOG_LINES) {   /* full: the oldest line goes, never wait */
        r->head = (r->head + 1u) % PLAT_LOG_LINES;
        r->lost++;
    } else
        r->count++;
    plat_log_line *l = &r->line[slot];
    l->wall_ms = now;
    l->level = level;
    size_t n = 0;
    while (n < MP_LOG_LINE_MAX - 1u && line[n])
        n++;
    memcpy(l->text, line, n);
    l->text[n] = 0;
    plat_mutex_unlock(&r->mu);
}

static size_t put2(char *out, unsigned v, char after)
{
    out[0] = (char)('0' + v / 10 % 10);
    out[1] = (char)('0' + v % 10);
    out[2] = after;
    return 3;
}

/* days since 1970-01-01 of a civil date (Howard Hinnant's days_from_civil) */
static int64_t civil_days(int64_t y, unsigned m, unsigned d)
{
    y -= m <= 2;
    int64_t era = (y >= 0 ? y : y - 399) / 400;
    unsigned yoe = (unsigned)(y - era * 400), doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1;
    return era * 146097 + (int64_t)(yoe * 365 + yoe / 4 - yoe / 100 + doy) - 719468;
}

int plat_local_time(uint64_t wall_ms, plat_local *out)
{
    if (!out)
        return MP_E_ARG;
    uint64_t t = (wall_ms / 1000u * 10000000u) + UNIX_EPOCH_100NS;
    FILETIME ft = { (DWORD)(t & 0xffffffffu), (DWORD)(t >> 32) };
    SYSTEMTIME utc, loc;
    if (!FileTimeToSystemTime(&ft, &utc) || !SystemTimeToTzSpecificLocalTime(NULL, &utc, &loc))
        return MP_E_IO;
    int64_t ls = civil_days(loc.year, loc.month, loc.day) * 86400 + loc.hour * 3600 + loc.minute * 60 + loc.second;
    *out = (plat_local){ loc.year, (uint8_t)loc.month, (uint8_t)loc.day, (uint8_t)loc.hour, (uint8_t)loc.minute, (uint8_t)loc.second,
                         (int16_t)((ls - (int64_t)(wall_ms / 1000u)) / 60) };
    return MP_OK;
}

/* "[yyyy-mm-dd hh:mm:ss] " in local time (Windows: SystemTimeToTzSpecificLocalTime), "[?] " when the conversion fails */
static size_t stamp(char *out, size_t cap, uint64_t wall_ms)
{
    uint64_t t = (wall_ms / 1000u * 10000000u) + UNIX_EPOCH_100NS;
    FILETIME ft = { (DWORD)(t & 0xffffffffu), (DWORD)(t >> 32) };
    SYSTEMTIME utc, loc;
    if (cap < 24 || !FileTimeToSystemTime(&ft, &utc) || !SystemTimeToTzSpecificLocalTime(NULL, &utc, &loc)) {
        memcpy(out, "[?] ", 5);
        return 4;
    }
    size_t n = 0;
    out[n++] = '[';
    out[n++] = (char)('0' + loc.year / 1000 % 10);
    out[n++] = (char)('0' + loc.year / 100 % 10);
    n += put2(out + n, loc.year % 100u, '-');
    n += put2(out + n, loc.month, '-');
    n += put2(out + n, loc.day, ' ');
    n += put2(out + n, loc.hour, ':');
    n += put2(out + n, loc.minute, ':');
    n += put2(out + n, loc.second, ']');
    out[n++] = ' ';
    out[n] = 0;
    return n;
}

static size_t put_uint(char *out, uint32_t v)
{
    char tmp[10];
    size_t k = 0, n = 0;
    do {
        tmp[k++] = (char)('0' + v % 10);
        v /= 10;
    } while (v);
    while (k)
        out[n++] = tmp[--k];
    return n;
}

int plat_logring_take(plat_logring *r, char *out, size_t cap)
{
    if (!r || !out || cap < PLAT_LOG_TAKE_MAX)
        return MP_E_ARG;
    plat_log_line l;
    uint32_t lost;
    plat_mutex_lock(&r->mu);
    if (r->count == 0) {
        plat_mutex_unlock(&r->mu);
        return 0;
    }
    l = r->line[r->head];   /* only one copy under the lock */
    r->head = (r->head + 1u) % PLAT_LOG_LINES;
    r->count--;
    lost = r->lost;
    r->lost = 0;
    plat_mutex_unlock(&r->mu);

    size_t n = 0;
    if (lost) {
        n += stamp(out, cap, l.wall_ms);
        out[n++] = '(';
        n += put_uint(out + n, lost);
        memcpy(out + n, " log lines lost)\n", 17);
        n += 17;
    }
    n += stamp(out + n, cap - n, l.wall_ms);
    const char *tag = l.level >= MP_LOG_ERROR ? "ERROR " : l.level == MP_LOG_WARN ? "WARN " : "";
    size_t tl = strlen(tag);
    memcpy(out + n, tag, tl);
    n += tl;
    for (size_t i = 0; i < MP_LOG_LINE_MAX && l.text[i]; i++)   /* no forged lines: control characters become '?' */
        out[n++] = (unsigned char)l.text[i] < 0x20 || l.text[i] == 0x7f ? '?' : l.text[i];
    out[n++] = '\n';
    out[n] = 0;
    return (int)n;
}

/* Windows: open for append only (FILE_APPEND_DATA), shared with everybody, so a reader or another tool never blocks the log */
static HANDLE open_log(const WCHAR *w) { return CreateFileW(w, FILE_APPEND_DATA, FILE_SHARE_ALL, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL); }

static int append_line(const char *path, const char *line, size_t len)
{
    WCHAR w[WPATH_MAX], old[WPATH_MAX];
    BY_HANDLE_FILE_INFORMATION fi;
    if (to_wide(path, w, 2) != MP_OK)
        return MP_E_IO;
    HANDLE h = open_log(w);
    if (h == INVALID_HANDLE_VALUE)
        return MP_E_IO;
    uint64_t size = GetFileInformationByHandle(h, &fi) ? ((uint64_t)fi.size_hi << 32) | fi.size_lo : 0;
    if (size >= PLAT_LOG_FILE_MAX) {
        CloseHandle(h);
        size_t wl = 0;
        while (w[wl])
            wl++;
        memcpy(old, w, wl * sizeof(WCHAR));
        memcpy(old + wl, u".1", 3 * sizeof(WCHAR));
        if (!MoveFileExW(w, old, MOVEFILE_REPLACE_EXISTING) && size >= 2 * (uint64_t)PLAT_LOG_FILE_MAX)
            return MP_OK;   /* like RelayLogFile.Roll: cannot roll and twice too big, drop the line */
        h = open_log(w);
        if (h == INVALID_HANDLE_VALUE)
            return MP_E_IO;
    }
    int rc = write_all(h, line, len);
    CloseHandle(h);
    return rc;
}

int plat_logring_flush(plat_logring *r, const char *path)
{
    char line[PLAT_LOG_TAKE_MAX];
    if (!r || !path || strlen(path) >= PLAT_PATH_MAX)
        return MP_E_ARG;
    int written = 0;
    for (unsigned i = 0; i < PLAT_LOG_LINES + 1u; i++) {   /* lines pushed meanwhile wait for the next flush */
        int n = plat_logring_take(r, line, sizeof line);
        if (n <= 0)
            break;
        if (append_line(path, line, (size_t)n) != MP_OK)
            return MP_E_IO;   /* shortcut: this one line is lost, the rest stays queued */
        written++;
    }
    return written;
}
