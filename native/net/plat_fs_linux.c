/* plat_fs.h on Linux (AP13). glibc symbols up to 2.34 only (make test checks libmpnet.so). */
#define _GNU_SOURCE
#include "plat_fs.h"
#include "mp_err.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

#define IO_RETRIES 64   /* EINTR loops have a bound too (README rule 1) */

static int path_ok(const char *p)
{
    return p && p[0] && strnlen(p, PLAT_PATH_MAX) < PLAT_PATH_MAX;
}

int plat_fs_open(plat_fh *f, const char *path, int mode)
{
    if (!f)
        return MP_E_ARG;
    f->h = -1;
    if (!path || !path[0] || strnlen(path, PLAT_PATH_MAX) >= PLAT_PATH_MAX)
        return path ? MP_E_LIMIT : MP_E_ARG;
    int flags = O_CLOEXEC | O_NOFOLLOW;
    switch (mode) {
    case PLAT_FS_READ: flags |= O_RDONLY; break;
    case PLAT_FS_RW:   flags |= O_RDWR | O_CREAT; break;
    case PLAT_FS_NEW:  flags |= O_WRONLY | O_CREAT | O_EXCL; break;
    default: return MP_E_ARG;
    }
    int fd = open(path, flags, 0644);
    if (fd < 0) {
        if (mode == PLAT_FS_READ && (errno == ENOENT || errno == ENOTDIR))
            return MP_E_AGAIN;
        return errno == EEXIST || errno == ELOOP ? MP_E_STATE : MP_E_IO;
    }
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) {   /* a folder or a device is not a bundle */
        close(fd);
        return MP_E_STATE;
    }
    f->h = fd;
    return MP_OK;
}

int plat_fs_pread(const plat_fh *f, uint64_t off, void *buf, size_t len)
{
    if (!f || f->h < 0 || (!buf && len))
        return MP_E_ARG;
    uint8_t *p = buf;
    for (int tries = 0; len;) {
        ssize_t n = pread((int)f->h, p, len > 0x40000000u ? 0x40000000u : len, (off_t)off);
        if (n < 0) {
            if (errno == EINTR && ++tries < IO_RETRIES)
                continue;
            return MP_E_IO;
        }
        if (n == 0)
            return MP_E_FORMAT;
        p += n;
        off += (uint64_t)n;
        len -= (size_t)n;
    }
    return MP_OK;
}

int plat_fs_pwrite(const plat_fh *f, uint64_t off, const void *buf, size_t len)
{
    if (!f || f->h < 0 || (!buf && len))
        return MP_E_ARG;
    const uint8_t *p = buf;
    for (int tries = 0; len;) {
        ssize_t n = pwrite((int)f->h, p, len > 0x40000000u ? 0x40000000u : len, (off_t)off);
        if (n <= 0) {
            if (n < 0 && errno == EINTR && ++tries < IO_RETRIES)
                continue;
            return MP_E_IO;
        }
        p += n;
        off += (uint64_t)n;
        len -= (size_t)n;
    }
    return MP_OK;
}

int plat_fs_truncate(const plat_fh *f, uint64_t len)
{
    if (!f || f->h < 0)
        return MP_E_ARG;
    return ftruncate((int)f->h, (off_t)len) == 0 ? MP_OK : MP_E_IO;
}

int plat_fs_size(const plat_fh *f, uint64_t *out)
{
    struct stat st;
    if (!f || f->h < 0 || !out)
        return MP_E_ARG;
    if (fstat((int)f->h, &st) != 0)
        return MP_E_IO;
    *out = (uint64_t)st.st_size;
    return MP_OK;
}

int plat_fs_sync(const plat_fh *f)
{
    if (!f || f->h < 0)
        return MP_E_ARG;
    return fsync((int)f->h) == 0 ? MP_OK : MP_E_IO;
}

void plat_fs_close(plat_fh *f)
{
    if (f && f->h >= 0)
        close((int)f->h);
    if (f)
        f->h = -1;
}

int plat_fs_mkdir(const char *path)
{
    if (!path_ok(path))
        return path ? MP_E_LIMIT : MP_E_ARG;
    if (mkdir(path, 0755) == 0)
        return MP_OK;
    if (errno == EEXIST)
        return plat_fs_is_dir(path) ? MP_OK : MP_E_STATE;
    return MP_E_IO;
}

int plat_fs_is_dir(const char *path)
{
    struct stat st;
    return path_ok(path) && lstat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

static void sync_parent(const char *path)
{
    char dir[PLAT_PATH_MAX];
    size_t n = strnlen(path, PLAT_PATH_MAX);
    if (n >= sizeof dir)
        return;
    memcpy(dir, path, n + 1);
    char *slash = strrchr(dir, '/');
    if (!slash)
        return;
    if (slash == dir)
        slash[1] = 0;
    else
        *slash = 0;
    int fd = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd >= 0) {
        (void)fsync(fd);
        close(fd);
    }
}

int plat_fs_sync_dir(const char *path)
{
    if (!path_ok(path))
        return path ? MP_E_LIMIT : MP_E_ARG;
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0)
        return MP_E_IO;
    int r = fsync(fd) == 0 ? MP_OK : MP_E_IO;
    close(fd);
    return r;
}

int plat_fs_rename(const char *from, const char *to, int durable)
{
    if (!path_ok(from) || !path_ok(to))
        return from && to ? MP_E_LIMIT : MP_E_ARG;
    if (plat_fs_is_dir(from)) {
        struct stat st;
        if (lstat(to, &st) == 0 || errno != ENOENT)   /* renameat2(RENAME_NOREPLACE) is glibc 2.28; a plain check is enough, one writer */
            return MP_E_STATE;
    }
    if (rename(from, to) != 0)
        return MP_E_IO;
    if (durable)
        sync_parent(to);
    return MP_OK;
}

typedef struct { DIR *d; size_t len; } level;

int plat_fs_remove_tree(const char *path)
{
    if (!path || !path[0])
        return MP_E_ARG;
    char buf[PLAT_PATH_MAX];
    size_t root = strnlen(path, PLAT_PATH_MAX);
    if (root >= sizeof buf)
        return MP_E_LIMIT;
    memcpy(buf, path, root + 1);
    struct stat st;
    if (lstat(buf, &st) != 0)
        return errno == ENOENT || errno == ENOTDIR ? MP_OK : MP_E_IO;
    if (!S_ISDIR(st.st_mode))
        return unlink(buf) == 0 || errno == ENOENT ? MP_OK : MP_E_IO;
    level stack[PLAT_FS_TREE_DEPTH];
    unsigned sp = 0;
    unsigned entries = 0;
    int rc = MP_OK;
    DIR *d = opendir(buf);
    if (!d)
        return MP_E_IO;
    stack[sp++] = (level){ d, root };
    while (sp > 0) {
        level *top = &stack[sp - 1];
        buf[top->len] = 0;
        struct dirent *e = readdir(top->d);
        if (!e) {
            closedir(top->d);
            sp--;
            if (rmdir(buf) != 0 && errno != ENOENT)
                rc = rc == MP_OK ? MP_E_IO : rc;
            continue;
        }
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, ".."))
            continue;
        size_t nlen = strlen(e->d_name);
        if (++entries > PLAT_FS_TREE_ENTRIES || top->len + 1 + nlen >= sizeof buf) {
            rc = MP_E_LIMIT;
            break;
        }
        buf[top->len] = '/';
        memcpy(buf + top->len + 1, e->d_name, nlen + 1);
        if (lstat(buf, &st) != 0)
            continue;
        if (!S_ISDIR(st.st_mode)) {
            if (unlink(buf) != 0 && errno != ENOENT)
                rc = MP_E_IO;
            continue;
        }
        if (sp == PLAT_FS_TREE_DEPTH) {
            rc = MP_E_LIMIT;
            break;
        }
        DIR *sub = opendir(buf);
        if (!sub) {
            rc = MP_E_IO;
            continue;
        }
        stack[sp++] = (level){ sub, top->len + 1 + nlen };
    }
    while (sp > 0)
        closedir(stack[--sp].d);
    return rc;
}

int plat_fs_list(const char *dir, void (*cb)(void *ctx, const char *name), void *ctx)
{
    if (!path_ok(dir) || !cb)
        return MP_E_ARG;
    DIR *d = opendir(dir);
    if (!d)
        return errno == ENOENT || errno == ENOTDIR ? MP_E_AGAIN : MP_E_IO;
    int n = 0;
    struct dirent *e;
    while (n < (int)PLAT_FS_LIST_MAX && (e = readdir(d)) != NULL) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..") || strlen(e->d_name) >= PLAT_FS_NAME_MAX)
            continue;
        cb(ctx, e->d_name);
        n++;
    }
    closedir(d);
    return n;
}

int plat_fs_free(const char *path, uint64_t *out)
{
    struct statvfs sv;
    if (!path || !out)
        return MP_E_ARG;
    if (!path_ok(path))
        return MP_E_LIMIT;
    if (statvfs(path, &sv) != 0)
        return MP_E_IO;
    *out = (uint64_t)sv.f_bavail * (uint64_t)sv.f_frsize;
    return MP_OK;
}
