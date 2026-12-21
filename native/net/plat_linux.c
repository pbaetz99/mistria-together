/* plat.h on Linux (AP2). glibc symbols up to 2.34 only (make test checks libmpnet.so). */
#define _GNU_SOURCE
#include "plat.h"
#include "mp_err.h"
#include <arpa/inet.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

_Static_assert(sizeof(pthread_mutex_t) <= sizeof(plat_mutex), "plat_mutex too small");
_Static_assert(sizeof(pthread_cond_t) <= sizeof(plat_cond), "plat_cond too small");

#define PM(m) ((pthread_mutex_t *)(void *)(m)->b)
#define PC(c) ((pthread_cond_t *)(void *)(c)->b)
#define IO_RETRIES 64   /* EINTR loops have a bound too (README rule 1) */

/* ---------- threads ---------- */

typedef struct { void (*fn)(void *); void *arg; } start_t;

static void *trampoline(void *p)
{
    start_t st = *(start_t *)p;
    free(p);
    st.fn(st.arg);
    return NULL;
}

int plat_thread_start(void (*fn)(void *arg), void *arg)
{
    if (!fn)
        return MP_E_ARG;
    start_t *st = malloc(sizeof *st);   /* once per thread, at start only */
    pthread_attr_t at;
    if (!st || pthread_attr_init(&at)) {
        free(st);
        return MP_E_FULL;
    }
    *st = (start_t){ fn, arg };
    sigset_t all, old;
    sigfillset(&all);
    static const int sync_sigs[] = { SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP, SIGABRT };   /* stay deliverable */
    for (size_t i = 0; i < sizeof sync_sigs / sizeof sync_sigs[0]; i++)
        sigdelset(&all, sync_sigs[i]);
    pthread_t t;
    pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);
    pthread_sigmask(SIG_SETMASK, &all, &old);   /* the new thread inherits the mask */
    int rc = pthread_create(&t, &at, trampoline, st);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    pthread_attr_destroy(&at);
    if (rc)
        free(st);
    return rc ? MP_E_FULL : MP_OK;
}

int plat_mutex_init(plat_mutex *m) { return m && !pthread_mutex_init(PM(m), NULL) ? MP_OK : MP_E_FULL; }
void plat_mutex_destroy(plat_mutex *m) { pthread_mutex_destroy(PM(m)); }
void plat_mutex_lock(plat_mutex *m) { pthread_mutex_lock(PM(m)); }
void plat_mutex_unlock(plat_mutex *m) { pthread_mutex_unlock(PM(m)); }

static void sleep_us(uint64_t us)
{
    struct timespec ts = { (time_t)(us / 1000000u), (long)(us % 1000000u) * 1000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

int plat_mutex_lock_timeout(plat_mutex *m, uint32_t timeout_ms)
{
    /* trylock plus 1 ms sleeps on the monotonic clock, like TryEnterCriticalSection on Windows: immune to wall-clock jumps
     * and to a holder that died with the lock (a non-robust mutex then stays busy, we time out). */
    uint64_t end = plat_mono_ms() + timeout_ms;
    for (;;) {
        if (pthread_mutex_trylock(PM(m)) == 0)
            return MP_OK;
        if (plat_mono_ms() >= end)
            return MP_E_TIMEOUT;
        sleep_us(1000);
    }
}

int plat_cond_init(plat_cond *c)
{
    pthread_condattr_t at;
    if (!c || pthread_condattr_init(&at))
        return MP_E_FULL;
    int rc = pthread_condattr_setclock(&at, CLOCK_MONOTONIC) || pthread_cond_init(PC(c), &at);
    pthread_condattr_destroy(&at);
    return rc ? MP_E_FULL : MP_OK;
}
void plat_cond_destroy(plat_cond *c) { pthread_cond_destroy(PC(c)); }
void plat_cond_signal(plat_cond *c) { pthread_cond_signal(PC(c)); }
void plat_cond_broadcast(plat_cond *c) { pthread_cond_broadcast(PC(c)); }

int plat_cond_wait_timeout(plat_cond *c, plat_mutex *m, uint32_t timeout_ms)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    ts.tv_sec += (time_t)(timeout_ms / 1000u);
    ts.tv_nsec += (long)(timeout_ms % 1000u) * 1000000L;
    if (ts.tv_nsec >= 1000000000L) {
        ts.tv_sec++;
        ts.tv_nsec -= 1000000000L;
    }
    return pthread_cond_timedwait(PC(c), PM(m), &ts) == ETIMEDOUT ? MP_E_TIMEOUT : MP_OK;
}

/* ---------- clocks ---------- */

static uint64_t clock_us(clockid_t id)
{
    struct timespec ts;
    clock_gettime(id, &ts);
    return (uint64_t)ts.tv_sec * 1000000u + (uint64_t)ts.tv_nsec / 1000u;
}
uint64_t plat_mono_us(void) { return clock_us(CLOCK_MONOTONIC); }
uint64_t plat_mono_ms(void) { return clock_us(CLOCK_MONOTONIC) / 1000u; }
uint64_t plat_wall_ms(void) { return clock_us(CLOCK_REALTIME) / 1000u; }

/* ---------- command line ---------- */

size_t plat_cmdline(char *out, size_t cap)
{
    if (!out || cap == 0)
        return 0;
    long n = plat_file_read("/proc/self/cmdline", out, cap - 1);
    if (n == MP_E_LIMIT)
        n = (long)cap - 1;   /* longer: the start is enough (the launch parser looks at MP_INVITE_LAUNCH_MAX bytes) */
    if (n < 0)
        n = 0;
    for (long i = 0; i < n; i++)
        if (out[i] == 0)
            out[i] = ' ';
    out[n] = 0;
    return (size_t)n;
}

/* ---------- random ---------- */

int plat_random(void *buf, size_t len)
{
    if (!buf && len)
        return MP_E_ARG;
    if (len > PLAT_RANDOM_MAX)
        return MP_E_LIMIT;
    ssize_t n = -1;
    for (int i = 0; i < IO_RETRIES; i++) {
        n = getrandom(buf, len, 0);   /* blocks only until the pool is seeded at boot; <= 256 bytes is never short */
        if (n >= 0 || errno != EINTR)
            break;
    }
    if (n != (ssize_t)len) {
        if (len)
            explicit_bzero(buf, len);   /* 2.25 */
        return MP_E_RANDOM;
    }
    return MP_OK;
}

/* ---------- files ---------- */

int plat_file_stamp(const char *path, plat_stamp *out)
{
    struct stat st;
    if (!path || !out)
        return MP_E_ARG;
    if (stat(path, &st) != 0)
        return errno == ENOENT || errno == ENOTDIR ? MP_E_AGAIN : MP_E_IO;
    out->mtime_ns = (int64_t)st.st_mtim.tv_sec * 1000000000 + st.st_mtim.tv_nsec;
    out->size = (uint64_t)st.st_size;
    out->id = (uint64_t)st.st_ino;
    return MP_OK;
}

long plat_file_read(const char *path, void *buf, size_t cap)
{
    if (!path || (!buf && cap) || cap > (size_t)0x7fffffff)
        return MP_E_ARG;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return errno == ENOENT || errno == ENOTDIR ? MP_E_AGAIN : MP_E_IO;
    size_t got = 0;
    long rc = MP_E_IO;
    for (int i = 0; i < IO_RETRIES * 1024; i++) {   /* bound: far above cap / pipe-sized reads */
        char probe;
        ssize_t n = got < cap ? read(fd, (char *)buf + got, cap - got) : read(fd, &probe, 1);
        if (n < 0 && errno == EINTR)
            continue;
        if (n < 0)
            break;
        if (n == 0) {
            rc = (long)got;
            break;
        }
        if (got == cap) {   /* a byte past cap: the file is too long (or grew while we read) */
            rc = MP_E_LIMIT;
            break;
        }
        got += (size_t)n;
    }
    close(fd);
    return rc;
}

static int write_all(int fd, const void *data, size_t len)
{
    const char *p = data;
    for (int i = 0; len && i < IO_RETRIES * 1024; i++) {
        ssize_t n = write(fd, p, len);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            return MP_E_IO;
        p += n;
        len -= (size_t)n;
    }
    return len ? MP_E_IO : MP_OK;
}

static int fsync_parent(const char *path)
{
    char dir[PLAT_PATH_MAX];
    const char *slash = strrchr(path, '/');
    size_t n = slash ? (size_t)(slash - path) : 0;
    if (n == 0)
        memcpy(dir, slash ? "/" : ".", 2);
    else {
        memcpy(dir, path, n);
        dir[n] = 0;
    }
    int fd = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0)
        return MP_E_IO;
    int rc = fsync(fd) == 0 ? MP_OK : MP_E_IO;
    close(fd);
    return rc;
}

int plat_file_write_atomic(const char *path, const void *data, size_t len, int durable)
{
    if (!path || (!data && len))
        return MP_E_ARG;
    char tmp[PLAT_PATH_MAX];
    size_t pl = strlen(path);
    if (pl == 0 || pl + sizeof ".tmp" > sizeof tmp)
        return MP_E_LIMIT;
    memcpy(tmp, path, pl);
    memcpy(tmp + pl, ".tmp", sizeof ".tmp");   /* same name as RelayFileStore, so the start-up cleanup finds leftovers */
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0)
        return MP_E_IO;
    int rc = write_all(fd, data, len);
    if (rc == MP_OK && durable && fsync(fd) != 0)
        rc = MP_E_IO;
    if (close(fd) != 0)
        rc = MP_E_IO;
    if (rc == MP_OK && rename(tmp, path) != 0)
        rc = MP_E_IO;
    if (rc != MP_OK) {
        unlink(tmp);
        return rc;
    }
    return durable ? fsync_parent(path) : MP_OK;
}

int plat_file_remove(const char *path)
{
    if (!path)
        return MP_E_ARG;
    return unlink(path) == 0 || errno == ENOENT ? MP_OK : MP_E_IO;
}

static int ends_with(const char *s, size_t n, const char *suffix)
{
    size_t k = strlen(suffix);
    return n > k && memcmp(s + n - k, suffix, k) == 0;
}

int plat_dir_remove_tmp(const char *dir)
{
    if (!dir)
        return MP_E_ARG;
    int dfd = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (dfd < 0)
        return MP_E_IO;
    DIR *d = fdopendir(dfd);
    if (!d) {
        close(dfd);
        return MP_E_IO;
    }
    int removed = 0;
    struct dirent *e;
    for (int i = 0; i < 100000 && (e = readdir(d)) != NULL; i++) {   /* shortcut: stops after 100 000 entries; the mp folder holds dozens */
        size_t n = strlen(e->d_name);
        if ((ends_with(e->d_name, n, ".tmp") || ends_with(e->d_name, n, ".part")) && unlinkat(dfd, e->d_name, 0) == 0)
            removed++;   /* a folder named *.tmp fails with EISDIR and stays, like File.Delete */
    }
    closedir(d);
    return removed;
}

/* ---------- UDP ---------- */

int plat_net_init(void) { return MP_OK; }

int plat_addr_parse(const char *ip, uint16_t port, plat_addr *out)
{
    if (!ip || !out)
        return MP_E_ARG;
    memset(out, 0, sizeof *out);
    out->port = port;
    if (inet_pton(AF_INET, ip, out->ip) == 1)
        out->family = 4;
    else if (inet_pton(AF_INET6, ip, out->ip) == 1)
        out->family = 6;
    else
        return MP_E_FORMAT;
    return MP_OK;
}

static socklen_t to_sa(const plat_addr *a, struct sockaddr_storage *ss)
{
    memset(ss, 0, sizeof *ss);
    if (a->family == 4) {
        struct sockaddr_in *s4 = (struct sockaddr_in *)ss;
        s4->sin_family = AF_INET;
        s4->sin_port = htons(a->port);
        memcpy(&s4->sin_addr, a->ip, 4);
        return sizeof *s4;
    }
    if (a->family == 6) {
        struct sockaddr_in6 *s6 = (struct sockaddr_in6 *)ss;
        s6->sin6_family = AF_INET6;
        s6->sin6_port = htons(a->port);
        s6->sin6_scope_id = a->scope;
        memcpy(&s6->sin6_addr, a->ip, 16);
        return sizeof *s6;
    }
    return 0;
}

static int from_sa(const struct sockaddr_storage *ss, plat_addr *a)
{
    memset(a, 0, sizeof *a);
    if (ss->ss_family == AF_INET) {
        const struct sockaddr_in *s4 = (const struct sockaddr_in *)ss;
        a->family = 4;
        a->port = ntohs(s4->sin_port);
        memcpy(a->ip, &s4->sin_addr, 4);
        return MP_OK;
    }
    if (ss->ss_family == AF_INET6) {
        const struct sockaddr_in6 *s6 = (const struct sockaddr_in6 *)ss;
        a->family = 6;
        a->port = ntohs(s6->sin6_port);
        a->scope = s6->sin6_scope_id;
        memcpy(a->ip, &s6->sin6_addr, 16);
        return MP_OK;
    }
    return MP_E_FORMAT;
}

int plat_udp_open(plat_sock *s, const plat_addr *bind_addr)
{
    struct sockaddr_storage ss;
    socklen_t sl;
    if (!s)
        return MP_E_ARG;
    s->h = -1;
    if (!bind_addr || !(sl = to_sa(bind_addr, &ss)))
        return MP_E_ARG;
    int fd = socket(ss.ss_family, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, IPPROTO_UDP);
    if (fd < 0)
        return MP_E_IO;
    int buf = PLAT_UDP_BUFFER, one = 1, ttl = 255, df = IP_PMTUDISC_DO;
    /* best effort like LiteNetLib BindSocket: the kernel caps the buffers at net.core.[rw]mem_max */
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &buf, sizeof buf);
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &buf, sizeof buf);
    if (bind_addr->family == 6)
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof one);
    else {
        setsockopt(fd, IPPROTO_IP, IP_TTL, &ttl, sizeof ttl);           /* NetConstants.SocketTTL */
        setsockopt(fd, IPPROTO_IP, IP_MTU_DISCOVER, &df, sizeof df);    /* DontFragment: MTU discovery stays honest */
    }
    if (bind(fd, (struct sockaddr *)&ss, sl) != 0) {
        close(fd);
        return MP_E_IO;
    }
    s->h = fd;
    s->family = bind_addr->family;
    return MP_OK;
}

int plat_udp_local(const plat_sock *s, plat_addr *out)
{
    struct sockaddr_storage ss;
    socklen_t sl = sizeof ss;
    if (!s || s->h < 0 || !out)
        return MP_E_ARG;
    if (getsockname((int)s->h, (struct sockaddr *)&ss, &sl) != 0)
        return MP_E_IO;
    return from_sa(&ss, out);
}

void plat_udp_close(plat_sock *s)
{
    if (s && s->h >= 0) {
        close((int)s->h);
        s->h = -1;
    }
}

int plat_udp_send(const plat_sock *s, const plat_addr *to, const void *buf, size_t len)
{
    struct sockaddr_storage ss;
    socklen_t sl;
    if (!s || s->h < 0 || !to || to->family != s->family || (!buf && len) || !(sl = to_sa(to, &ss)))
        return MP_E_ARG;
    if (len > PLAT_UDP_MAX)
        return MP_E_LIMIT;
    for (int i = 0; i < IO_RETRIES; i++) {
        if (sendto((int)s->h, buf, len, MSG_NOSIGNAL, (struct sockaddr *)&ss, sl) == (ssize_t)len)
            return MP_OK;
        if (errno == EINTR || errno == ECONNREFUSED)   /* ECONNREFUSED: a stale ICMP error from an earlier send */
            continue;
        if (errno == EAGAIN || errno == EWOULDBLOCK || errno == ENOBUFS)
            return MP_E_AGAIN;
        if (errno == EMSGSIZE)   /* above the path MTU with don't-fragment set */
            return MP_E_LIMIT;
        return MP_E_IO;
    }
    return MP_E_AGAIN;
}

long plat_udp_recv(const plat_sock *s, plat_addr *from, void *buf, size_t cap)
{
    if (!s || s->h < 0 || !from || (!buf && cap))
        return MP_E_ARG;
    for (int i = 0; i < IO_RETRIES; i++) {
        struct sockaddr_storage ss;
        socklen_t sl = sizeof ss;
        /* MSG_TRUNC: the return value is the real datagram length, so a cut datagram is seen and dropped */
        ssize_t n = recvfrom((int)s->h, buf, cap, MSG_TRUNC, (struct sockaddr *)&ss, &sl);
        if (n >= 0) {
            if ((size_t)n > cap)
                return MP_E_LIMIT;
            if (from_sa(&ss, from) != MP_OK)
                continue;
            return (long)n;
        }
        if (errno == EINTR || errno == ECONNREFUSED)
            continue;
        return errno == EAGAIN || errno == EWOULDBLOCK ? MP_E_AGAIN : MP_E_IO;
    }
    return MP_E_AGAIN;
}

int plat_udp_wait(const plat_sock *socks, unsigned n, uint32_t timeout_ms)
{
    struct pollfd p[PLAT_WAIT_MAX_SOCKS];
    if (n > PLAT_WAIT_MAX_SOCKS || (n && !socks) || timeout_ms > 0x7fffffffu)
        return MP_E_ARG;
    for (unsigned i = 0; i < n; i++)
        p[i] = (struct pollfd){ .fd = (int)socks[i].h, .events = POLLIN };   /* h < 0 is ignored by poll */
    int rc;
    for (int i = 0;; i++) {
        rc = poll(p, n, (int)timeout_ms);   /* shortcut: an EINTR restarts the full timeout; we block signals on our thread */
        if (rc >= 0 || errno != EINTR || i >= IO_RETRIES)
            break;
    }
    if (rc < 0)
        return MP_E_IO;
    int mask = 0;
    for (unsigned i = 0; i < n; i++) {
        if (p[i].revents & POLLNVAL)   /* closed fd: report it, or the caller would spin on a 0 ms "timeout" */
            return MP_E_IO;
        if (p[i].revents & (POLLIN | POLLERR))   /* POLLERR: a queued ICMP error, recv skips it */
            mask |= 1 << i;
    }
    return mask;
}

/* ---------- log ring ---------- */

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
    size_t n = strnlen(line, MP_LOG_LINE_MAX - 1u);
    memcpy(l->text, line, n);
    l->text[n] = 0;
    plat_mutex_unlock(&r->mu);
}

int plat_local_time(uint64_t wall_ms, plat_local *out)
{
    time_t t = (time_t)(wall_ms / 1000u);
    struct tm tm;
    if (!out || !localtime_r(&t, &tm))
        return out ? MP_E_IO : MP_E_ARG;
    *out = (plat_local){ (uint16_t)(tm.tm_year + 1900), (uint8_t)(tm.tm_mon + 1), (uint8_t)tm.tm_mday, (uint8_t)tm.tm_hour,
                         (uint8_t)tm.tm_min, (uint8_t)tm.tm_sec, (int16_t)(tm.tm_gmtoff / 60) };
    return MP_OK;
}

static size_t stamp(char *out, size_t cap, uint64_t wall_ms)
{
    time_t t = (time_t)(wall_ms / 1000u);
    struct tm tm;
    if (!localtime_r(&t, &tm))
        return (size_t)snprintf(out, cap, "[?] ");
    return strftime(out, cap, "[%Y-%m-%d %H:%M:%S] ", &tm);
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

    char lostline[96];
    size_t n = 0;
    if (lost) {
        size_t s = stamp(lostline, sizeof lostline, l.wall_ms);
        snprintf(lostline + s, sizeof lostline - s, "(%u log lines lost)\n", lost);
        n = strlen(lostline);
        memcpy(out, lostline, n);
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

static int append_line(const char *path, const char *line, size_t len)
{
    struct stat st;
    if (stat(path, &st) == 0 && st.st_size >= PLAT_LOG_FILE_MAX) {
        char old[PLAT_PATH_MAX];
        size_t pl = strlen(path);
        if (pl + 3u > sizeof old)
            return MP_E_LIMIT;
        memcpy(old, path, pl);
        memcpy(old + pl, ".1", 3);
        if (rename(path, old) != 0 && st.st_size >= 2 * PLAT_LOG_FILE_MAX)
            return MP_OK;   /* like RelayLogFile.Roll: cannot roll and twice too big, drop the line */
    }
    int fd = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0644);
    if (fd < 0)
        return MP_E_IO;
    int rc = write_all(fd, line, len);
    close(fd);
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

void *plat_mem_take(size_t bytes) { return bytes ? calloc(1, bytes) : NULL; }   /* glibc: 16-aligned on x86-64 */

/* the relay on Linux runs as a user service the installer stops; .NET's named mutexes are not reachable from here */
int plat_named_lock_take(plat_named_lock *l, const char *name)
{
    if (!l || !name)
        return MP_E_ARG;
    l->h = 0;
    return MP_OK;
}
void plat_named_lock_give(plat_named_lock *l) { (void)l; }

int plat_upper_invariant(const char *in, char *out, size_t cap)
{
    size_t k = 0;
    if (!in || !out || cap == 0)
        return MP_E_ARG;
    for (; in[k]; k++) {
        if (k + 1 >= cap)
            return MP_E_LIMIT;
        out[k] = in[k] >= 'a' && in[k] <= 'z' ? (char)(in[k] - 'a' + 'A') : in[k];
    }
    out[k] = 0;
    return MP_OK;
}
