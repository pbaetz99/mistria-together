/*
 * libmomitrace.so - LAB ONLY, measurement for gate A0.8 (docs/v6-gates-2026-12-06.md). Never in a release.
 * gates.c only logs inside the game process, MOMI is another process (and strace is not installed), so this is a second, small
 * LD_PRELOAD library for the MOMI CLI: LD_PRELOAD=libmomitrace.so MOMI_TRACE_LOG=<file> <MOMI CLI>.
 * Active only in a process whose /proc/self/exe contains "ModsOfMistriaInstaller". One line per call with wall-clock us:
 * open/open64/openat/openat64/creat/fopen/fopen64 (path, flags, fd), rename/renameat/renameat2, unlink/unlinkat, truncate,
 * ftruncate, copy_file_range, sendfile, ioctl, mmap, fallocate on a traced fd, close (with the bytes written through write/pwrite/pwritev/writev on that fd).
 * Paths under /proc, /sys, /dev are skipped. Shortcut: fd table without a lock (the path of an fd may be wrong in a race; the byte count is atomic), paths
 * cut at 255 bytes; upgrade only if a later gate needs exact counts.
 * Gaps: link/linkat are not hooked (a link+unlink swap would show only as unlink), raw syscalls (renameat2 via syscall()) and files opened
 * through fopen without a close line are partly invisible; the A0.8 verdict therefore also rests on the inode and the inotify watcher.
 * The log path comes from the environment and is opened without O_NOFOLLOW and holds full home paths: lab use only, never together with --prod.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/sendfile.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))
#define REAL(fn) ((__typeof__(fn) *)dlsym(RTLD_NEXT, #fn))
#define MAX_FD 4096

static int logfd = -1;
static char fdpath[MAX_FD][256];
static unsigned long long fdbytes[MAX_FD];

static void L(const char *fmt, ...) {
    if (logfd < 0) return;
    char b[1200];
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    int n = snprintf(b, sizeof b, "%lld.%06ld tid=%ld ", (long long)t.tv_sec, t.tv_nsec / 1000, syscall(SYS_gettid));
    va_list ap;
    va_start(ap, fmt);
    n += vsnprintf(b + n, sizeof b - n - 1, fmt, ap);
    va_end(ap);
    if (n > (int)sizeof b - 2) n = sizeof b - 2;
    b[n++] = '\n';
    ssize_t r = write(logfd, b, n);   /* O_APPEND, one write per line */
    (void)r;
}

/* kernel's own count of bytes written by this process (write, pwrite, writev, sendfile, copy_file_range; not mmap): a check on our hooks */
static unsigned long long wchar(void) {
    char b[512];
    int f = (int)syscall(SYS_openat, AT_FDCWD, "/proc/self/io", O_RDONLY | O_CLOEXEC);
    ssize_t n = f < 0 ? -1 : syscall(SYS_read, f, b, sizeof b - 1);
    if (f >= 0) syscall(SYS_close, f);
    if (n < 0) return 0;
    b[n] = 0;
    const char *w = strstr(b, "wchar: ");
    return w ? strtoull(w + 7, NULL, 10) : 0;
}

static int boring(const char *p) { return !p || !strncmp(p, "/proc", 5) || !strncmp(p, "/sys", 4) || !strncmp(p, "/dev", 4); }
static const char *fp(int fd) { return fd >= 0 && fd < MAX_FD && fdpath[fd][0] ? fdpath[fd] : "?"; }

__attribute__((constructor)) static void ctor(void) {
    char p[4096];
    ssize_t n = readlink("/proc/self/exe", p, sizeof p - 1);
    if (n < 1) return;
    p[n] = 0;
    const char *x = getenv("MOMI_TRACE_LOG");
    if (!strstr(p, "ModsOfMistriaInstaller") || !x || !*x) return;
    logfd = (int)syscall(SYS_openat, AT_FDCWD, x, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    L("ctor pid=%d", getpid());
}

static int note(const char *how, int dfd, const char *p, int flags, int fd) {
    if (logfd < 0 || boring(p)) return fd;
    if (fd >= 0 && fd < MAX_FD) { snprintf(fdpath[fd], sizeof fdpath[fd], "%s", p); fdbytes[fd] = 0; }
    L("%s dfd=%d %s flags=0x%x%s%s%s%s -> %d wchar=%llu", how, dfd, p, flags, (flags & O_TRUNC) ? " O_TRUNC" : "", (flags & O_CREAT) ? " O_CREAT" : "",
      (flags & O_EXCL) ? " O_EXCL" : "", (flags & 3) == O_RDONLY ? " RDONLY" : (flags & 3) == O_WRONLY ? " WRONLY" : " RDWR", fd, wchar());
    return fd;
}

static mode_t mode_arg(int flags, va_list ap) { return (flags & O_CREAT) || (flags & O_TMPFILE) == O_TMPFILE ? va_arg(ap, mode_t) : 0; }

EXPORT int open(const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    return note("open", AT_FDCWD, p, flags, REAL(open)(p, flags, m));
}
EXPORT int open64(const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    return note("open64", AT_FDCWD, p, flags, REAL(open64)(p, flags, m));
}
EXPORT int openat(int d, const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    return note("openat", d, p, flags, REAL(openat)(d, p, flags, m));
}
EXPORT int openat64(int d, const char *p, int flags, ...) {
    va_list ap; va_start(ap, flags); mode_t m = mode_arg(flags, ap); va_end(ap);
    return note("openat64", d, p, flags, REAL(openat64)(d, p, flags, m));
}
EXPORT int creat(const char *p, mode_t m) { return note("creat", AT_FDCWD, p, O_CREAT | O_WRONLY | O_TRUNC, REAL(creat)(p, m)); }
EXPORT int creat64(const char *p, mode_t m) { return note("creat64", AT_FDCWD, p, O_CREAT | O_WRONLY | O_TRUNC, REAL(creat64)(p, m)); }

static FILE *fnote(const char *how, const char *p, const char *mode, FILE *f) {
    if (logfd >= 0 && !boring(p)) {
        if (f && fileno(f) >= 0 && fileno(f) < MAX_FD) { snprintf(fdpath[fileno(f)], sizeof fdpath[0], "%s", p); fdbytes[fileno(f)] = 0; }
        L("%s %s mode=%s -> %d", how, p, mode, f ? fileno(f) : -1);
    }
    return f;
}
EXPORT FILE *fopen(const char *p, const char *m) { return fnote("fopen", p, m, REAL(fopen)(p, m)); }
EXPORT FILE *fopen64(const char *p, const char *m) { return fnote("fopen64", p, m, REAL(fopen64)(p, m)); }

EXPORT int rename(const char *a, const char *b) {
    int r = REAL(rename)(a, b);
    if (!boring(a)) L("rename %s -> %s = %d", a, b, r);
    return r;
}
EXPORT int renameat(int da, const char *a, int db, const char *b) {
    int r = REAL(renameat)(da, a, db, b);
    if (!boring(a)) L("renameat %d:%s -> %d:%s = %d", da, a, db, b, r);
    return r;
}
EXPORT int renameat2(int da, const char *a, int db, const char *b, unsigned f) {
    int r = REAL(renameat2)(da, a, db, b, f);
    if (!boring(a)) L("renameat2 %d:%s -> %d:%s flags=%u = %d", da, a, db, b, f, r);
    return r;
}
EXPORT int unlink(const char *p) {
    int r = REAL(unlink)(p);
    if (!boring(p)) L("unlink %s = %d", p, r);
    return r;
}
EXPORT int unlinkat(int d, const char *p, int f) {
    int r = REAL(unlinkat)(d, p, f);
    if (!boring(p)) L("unlinkat %d:%s flags=%d = %d", d, p, f, r);
    return r;
}
EXPORT int truncate(const char *p, off_t n) {
    int r = REAL(truncate)(p, n);
    if (!boring(p)) L("truncate %s %lld = %d", p, (long long)n, r);
    return r;
}
EXPORT int truncate64(const char *p, off_t n) {
    int r = REAL(truncate64)(p, n);
    if (!boring(p)) L("truncate64 %s %lld = %d", p, (long long)n, r);
    return r;
}
EXPORT int ftruncate(int fd, off_t n) {
    int r = REAL(ftruncate)(fd, n);
    if (logfd >= 0) L("ftruncate fd=%d %s %lld = %d", fd, fp(fd), (long long)n, r);
    return r;
}
EXPORT int ftruncate64(int fd, off_t n) {
    int r = REAL(ftruncate64)(fd, n);
    if (logfd >= 0) L("ftruncate64 fd=%d %s %lld = %d", fd, fp(fd), (long long)n, r);
    return r;
}

static void count(int fd, ssize_t n) { if (n > 0 && fd >= 0 && fd < MAX_FD && fdpath[fd][0]) __atomic_fetch_add(&fdbytes[fd], (unsigned long long)n, __ATOMIC_RELAXED); }
EXPORT ssize_t write(int fd, const void *b, size_t n) { ssize_t r = REAL(write)(fd, b, n); count(fd, r); return r; }
EXPORT ssize_t pwrite(int fd, const void *b, size_t n, off_t o) { ssize_t r = REAL(pwrite)(fd, b, n, o); count(fd, r); return r; }
EXPORT ssize_t pwrite64(int fd, const void *b, size_t n, off_t o) { ssize_t r = REAL(pwrite64)(fd, b, n, o); count(fd, r); return r; }
EXPORT ssize_t writev(int fd, const struct iovec *v, int c) { ssize_t r = REAL(writev)(fd, v, c); count(fd, r); return r; }
EXPORT ssize_t pwritev(int fd, const struct iovec *v, int c, off_t o) { ssize_t r = REAL(pwritev)(fd, v, c, o); count(fd, r); return r; }
EXPORT ssize_t pwritev64(int fd, const struct iovec *v, int c, off_t o) { ssize_t r = REAL(pwritev64)(fd, v, c, o); count(fd, r); return r; }
EXPORT ssize_t copy_file_range(int in, off_t *oi, int out, off_t *oo, size_t n, unsigned f) {
    ssize_t r = REAL(copy_file_range)(in, oi, out, oo, n, f);
    count(out, r);
    if (logfd >= 0 && strcmp(fp(out), "?")) L("copy_file_range %s -> %s len=%zu = %zd", fp(in), fp(out), n, r);
    return r;
}
EXPORT ssize_t sendfile(int out, int in, off_t *o, size_t n) {
    ssize_t r = REAL(sendfile)(out, in, o, n);
    count(out, r);
    return r;
}
EXPORT ssize_t sendfile64(int out, int in, off_t *o, size_t n) {
    ssize_t r = REAL(sendfile64)(out, in, o, n);
    count(out, r);
    return r;
}

/* what the kernel counts differently from write: a clone (FICLONE), a mapping, a preallocation */
EXPORT int ioctl(int fd, unsigned long req, ...) {
    va_list ap; va_start(ap, req); void *a = va_arg(ap, void *); va_end(ap);
    int r = REAL(ioctl)(fd, req, a);
    if (logfd >= 0 && strcmp(fp(fd), "?")) L("ioctl fd=%d %s req=0x%lx = %d", fd, fp(fd), req, r);
    return r;
}
EXPORT void *mmap(void *a, size_t n, int prot, int flags, int fd, off_t o) {
    void *r = REAL(mmap)(a, n, prot, flags, fd, o);
    if (logfd >= 0 && fd >= 0 && strcmp(fp(fd), "?")) L("mmap fd=%d %s len=%zu prot=%d flags=0x%x off=%lld", fd, fp(fd), n, prot, flags, (long long)o);
    return r;
}
EXPORT void *mmap64(void *a, size_t n, int prot, int flags, int fd, off_t o) {
    void *r = REAL(mmap64)(a, n, prot, flags, fd, o);
    if (logfd >= 0 && fd >= 0 && strcmp(fp(fd), "?")) L("mmap64 fd=%d %s len=%zu prot=%d flags=0x%x off=%lld", fd, fp(fd), n, prot, flags, (long long)o);
    return r;
}
EXPORT int fallocate(int fd, int mode, off_t o, off_t n) {
    int r = REAL(fallocate)(fd, mode, o, n);
    if (logfd >= 0 && strcmp(fp(fd), "?")) L("fallocate fd=%d %s mode=%d off=%lld len=%lld = %d", fd, fp(fd), mode, (long long)o, (long long)n, r);
    return r;
}
EXPORT int posix_fallocate(int fd, off_t o, off_t n) {
    int r = REAL(posix_fallocate)(fd, o, n);
    if (logfd >= 0 && strcmp(fp(fd), "?")) L("posix_fallocate fd=%d %s off=%lld len=%lld = %d", fd, fp(fd), (long long)o, (long long)n, r);
    return r;
}

EXPORT int close(int fd) {
    if (logfd >= 0 && fd >= 0 && fd < MAX_FD && fdpath[fd][0]) {
        L("close fd=%d %s written=%llu wchar=%llu", fd, fdpath[fd], fdbytes[fd], wchar());
        fdpath[fd][0] = 0;
    }
    return REAL(close)(fd);
}
