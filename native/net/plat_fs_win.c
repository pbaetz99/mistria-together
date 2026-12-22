/* plat_fs.h on Windows (S14): the same contract as plat_fs_linux.c, in the freestanding build (win/winapi.h, no CRT, no heap).
 * Paths are UTF-8 and become UTF-16 with backslashes. A link (symbolic link or junction) is never followed at the last path
 * element: files are opened with FILE_FLAG_OPEN_REPARSE_POINT and refused when they turn out to be one, remove_tree deletes
 * a link itself and never walks into it. Errors are mp_err.h codes. See ../README.md "Windows build". */
#include "mp_err.h"
#include "plat_fs.h"
#include "win/winapi.h"
#include <string.h>

#define WP_MAX (PLAT_PATH_MAX + 8)   /* UTF-16 units: the longest path, a "\\?\" prefix and the "\*" a listing appends */
#define PLAIN_MAX 247u               /* longest path that works without the prefix for every call (CreateDirectoryW stops at 247) */
#define REPLACE_BUDGET_US 100000u    /* same budget as plat_win.c: a scanner or a reader holds the file for a moment */
#define REPLACE_RETRY_MS 2u

static int gone(DWORD err) { return err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND || err == ERROR_DIRECTORY; }
/* an entry that the walk just found and that is gone by now; ERROR_PATH_NOT_FOUND is not that, it means the path cannot be used */
static int vanished(DWORD err) { return err == ERROR_FILE_NOT_FOUND; }
static int busy(DWORD err) { return err == ERROR_ACCESS_DENIED || err == ERROR_SHARING_VIOLATION; }

static size_t wlen(const WCHAR *w)
{
    size_t n = 0;
    while (w[n])
        n++;
    return n;
}

/* Path to UTF-16 in w (WP_MAX units); extra = units the caller appends (e.g. "\*"). Up to PLAIN_MAX units the path stays as it is
 * (the system normalises "." and ".."); a longer absolute path with a drive letter gets the "\\?\" prefix. always: the prefix goes
 * on every absolute drive path, for a caller that appends below it (remove_tree walks into names this layer made with the prefix).
 * shortcut: a prefixed path is taken literally ("." and ".." are names there; doubled and trailing separators are dropped) and UNC
 * paths over the limit are MP_E_LIMIT. */
static int wpath(const char *p, WCHAR *w, size_t extra, int always)
{
    if (!p)
        return MP_E_ARG;
    if (!p[0] || strnlen(p, PLAT_PATH_MAX) >= PLAT_PATH_MAX)
        return MP_E_LIMIT;
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, p, -1, w + 4, (int)(WP_MAX - 4 - extra)) <= 0)
        return GetLastError() == ERROR_INSUFFICIENT_BUFFER ? MP_E_LIMIT : MP_E_FORMAT;
    WCHAR *s = w + 4;
    for (size_t i = 0; s[i]; i++)
        if (s[i] == '/')
            s[i] = '\\';
    size_t n = wlen(s);
    int drive = ((s[0] | 0x20) >= 'a' && (s[0] | 0x20) <= 'z') && s[1] == ':' && s[2] == '\\';
    if (n + extra <= PLAIN_MAX && !(always && drive)) {
        memmove(w, s, (n + 1) * sizeof(WCHAR));
        return MP_OK;
    }
    if (!drive)
        return MP_E_LIMIT;
    size_t o = 3;   /* the prefix takes names literally: collapse doubled separators and drop a closing one, as the system does without it */
    for (size_t i = 3; s[i]; i++)
        if (s[i] != '\\' || (s[o - 1] != '\\' && s[i + 1]))
            s[o++] = s[i];
    s[o] = 0;
    memcpy(w, u"\\\\?\\", 4 * sizeof(WCHAR));
    return MP_OK;
}

static int is_dir_w(const WCHAR *w)
{
    DWORD a = GetFileAttributesW(w);
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY) && !(a & FILE_ATTRIBUTE_REPARSE_POINT);
}

int plat_fs_open(plat_fh *f, const char *path, int mode)
{
    WCHAR w[WP_MAX];
    if (!f)
        return MP_E_ARG;
    f->h = -1;
    int rc = wpath(path, w, 0, 0);
    if (rc != MP_OK)
        return rc;
    DWORD access, disp;
    switch (mode) {
    case PLAT_FS_READ: access = GENERIC_READ; disp = OPEN_EXISTING; break;
    case PLAT_FS_RW:   access = GENERIC_READ | GENERIC_WRITE; disp = OPEN_ALWAYS; break;
    case PLAT_FS_NEW:  access = GENERIC_WRITE; disp = CREATE_NEW; break;
    default: return MP_E_ARG;
    }
    uint64_t end = plat_mono_us() + REPLACE_BUDGET_US;
    HANDLE h;
    DWORD err;
    while ((h = CreateFileW(w, access, FILE_SHARE_ALL, NULL, disp, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL)) == INVALID_HANDLE_VALUE
           && busy(err = GetLastError()) && plat_mono_us() < end)   /* a scanner holds a fresh file for a moment (plat_win.c does the same) */
        Sleep(REPLACE_RETRY_MS);
    if (h == INVALID_HANDLE_VALUE) {
        err = GetLastError();
        if (mode == PLAT_FS_READ && gone(err))
            return MP_E_AGAIN;
        return err == ERROR_FILE_EXISTS || err == ERROR_ALREADY_EXISTS ? MP_E_STATE : MP_E_IO;
    }
    BY_HANDLE_FILE_INFORMATION fi;
    if (!GetFileInformationByHandle(h, &fi) || (fi.attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
        CloseHandle(h);   /* a link or a folder is not a bundle */
        return MP_E_STATE;
    }
    f->h = (intptr_t)h;
    return MP_OK;
}

#define IO_CHUNK 0x40000000u

int plat_fs_pread(const plat_fh *f, uint64_t off, void *buf, size_t len)
{
    if (!f || f->h < 0 || (!buf && len))
        return MP_E_ARG;
    uint8_t *p = buf;
    while (len) {
        OVERLAPPED ov;
        DWORD n = 0;
        memset(&ov, 0, sizeof ov);
        ov.offset = (DWORD)off;
        ov.offset_hi = (DWORD)(off >> 32);
        if (!ReadFile((HANDLE)f->h, p, len > IO_CHUNK ? IO_CHUNK : (DWORD)len, &n, &ov))
            return GetLastError() == ERROR_HANDLE_EOF ? MP_E_FORMAT : MP_E_IO;
        if (n == 0)
            return MP_E_FORMAT;
        p += n;
        off += n;
        len -= n;
    }
    return MP_OK;
}

int plat_fs_pwrite(const plat_fh *f, uint64_t off, const void *buf, size_t len)
{
    if (!f || f->h < 0 || (!buf && len))
        return MP_E_ARG;
    const uint8_t *p = buf;
    while (len) {
        OVERLAPPED ov;
        DWORD n = 0;
        memset(&ov, 0, sizeof ov);
        ov.offset = (DWORD)off;
        ov.offset_hi = (DWORD)(off >> 32);
        if (!WriteFile((HANDLE)f->h, p, len > IO_CHUNK ? IO_CHUNK : (DWORD)len, &n, &ov) || n == 0)
            return MP_E_IO;
        p += n;
        off += n;
        len -= n;
    }
    return MP_OK;
}

int plat_fs_truncate(const plat_fh *f, uint64_t len)
{
    int64_t eof = (int64_t)len;
    if (!f || f->h < 0)
        return MP_E_ARG;
    return SetFileInformationByHandle((HANDLE)f->h, FileEndOfFileInfo, &eof, sizeof eof) ? MP_OK : MP_E_IO;
}

int plat_fs_size(const plat_fh *f, uint64_t *out)
{
    BY_HANDLE_FILE_INFORMATION fi;
    if (!f || f->h < 0 || !out)
        return MP_E_ARG;
    if (!GetFileInformationByHandle((HANDLE)f->h, &fi))
        return MP_E_IO;
    *out = ((uint64_t)fi.size_hi << 32) | fi.size_lo;
    return MP_OK;
}

/* shortcut: a PLAT_FS_READ handle cannot be flushed (Windows wants write access); the update code syncs RW handles only. */
int plat_fs_sync(const plat_fh *f)
{
    if (!f || f->h < 0)
        return MP_E_ARG;
    return FlushFileBuffers((HANDLE)f->h) ? MP_OK : MP_E_IO;
}

void plat_fs_close(plat_fh *f)
{
    if (f && f->h >= 0)
        CloseHandle((HANDLE)f->h);
    if (f)
        f->h = -1;
}

int plat_fs_is_dir(const char *path)
{
    WCHAR w[WP_MAX];
    return wpath(path, w, 0, 0) == MP_OK && is_dir_w(w);
}

int plat_fs_mkdir(const char *path)
{
    WCHAR w[WP_MAX];
    int rc = wpath(path, w, 0, 0);
    if (rc != MP_OK)
        return rc;
    if (CreateDirectoryW(w, NULL))
        return MP_OK;
    if (GetLastError() == ERROR_ALREADY_EXISTS)
        return is_dir_w(w) ? MP_OK : MP_E_STATE;
    return MP_E_IO;
}

/* shortcut: Windows cannot flush a folder on its own (README, "Flushing a directory"); durability comes from the file flushes and
 * MOVEFILE_WRITE_THROUGH. This only checks that it is a folder, like the Linux call fails on a missing one or a file. */
int plat_fs_sync_dir(const char *path)
{
    WCHAR w[WP_MAX];
    int rc = wpath(path, w, 0, 0);
    if (rc != MP_OK)
        return rc;
    DWORD a = GetFileAttributesW(w);
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY) ? MP_OK : MP_E_IO;
}

int plat_fs_rename(const char *from, const char *to, int durable)
{
    WCHAR wf[WP_MAX], wt[WP_MAX];
    int rc = wpath(from, wf, 0, 0);
    if (rc == MP_OK)
        rc = wpath(to, wt, 0, 0);
    if (rc != MP_OK)
        return !from || !to ? MP_E_ARG : rc;
    DWORD flags = durable ? MOVEFILE_WRITE_THROUGH : 0;
    if (is_dir_w(wf)) {
        if (GetFileAttributesW(wt) != INVALID_FILE_ATTRIBUTES || !gone(GetLastError()))   /* a folder never replaces anything */
            return MP_E_STATE;
    } else {
        flags |= MOVEFILE_REPLACE_EXISTING;   /* no MOVEFILE_COPY_ALLOWED: across volumes it fails instead of copying */
    }
    uint64_t end = plat_mono_us() + REPLACE_BUDGET_US;
    while (!MoveFileExW(wf, wt, flags)) {
        if (!busy(GetLastError()) || plat_mono_us() >= end)
            return MP_E_IO;
        Sleep(REPLACE_RETRY_MS);
    }
    return MP_OK;
}

/* Removes the entry the find data describes in buf (the entry's full path). A link goes as a link; MP_OK also when it is gone. */
static int remove_entry(const WCHAR *buf, DWORD attrs)
{
    BOOL ok = (attrs & FILE_ATTRIBUTE_DIRECTORY) ? RemoveDirectoryW(buf) : DeleteFileW(buf);
    return ok || vanished(GetLastError()) ? MP_OK : MP_E_IO;
}

typedef struct { HANDLE h; size_t len; int fresh; } level;   /* fresh: the find data already holds this level's first entry */

/* shortcut: a read-only file or a folder that something holds open is MP_E_IO (no SetFileAttributesW); what was removed stays removed.
 * Every absolute drive path goes with the "\\?\" prefix here, so the walk works at any depth the layer can create. */
int plat_fs_remove_tree(const char *path)
{
    WCHAR buf[WP_MAX];
    WIN32_FIND_DATAW fd;
    if (!path || !path[0])
        return MP_E_ARG;
    int rc = wpath(path, buf, 2, 1);
    if (rc != MP_OK)
        return rc == MP_E_FORMAT ? MP_E_IO : rc;
    DWORD a = GetFileAttributesW(buf);
    if (a == INVALID_FILE_ATTRIBUTES)
        return gone(GetLastError()) ? MP_OK : MP_E_IO;
    if (!(a & FILE_ATTRIBUTE_DIRECTORY) || (a & FILE_ATTRIBUTE_REPARSE_POINT))
        return remove_entry(buf, a);
    level stack[PLAT_FS_TREE_DEPTH];
    unsigned sp = 0, entries = 0;
    size_t root = wlen(buf);
    buf[root] = '\\';
    buf[root + 1] = '*';
    buf[root + 2] = 0;
    HANDLE h = FindFirstFileW(buf, &fd);
    buf[root] = 0;
    if (h == INVALID_HANDLE_VALUE)
        return MP_E_IO;
    stack[sp++] = (level){ h, root, 1 };
    rc = MP_OK;
    while (sp > 0) {
        level *top = &stack[sp - 1];
        buf[top->len] = 0;
        BOOL have = top->fresh || FindNextFileW(top->h, &fd);
        top->fresh = 0;
        if (!have) {
            FindClose(top->h);
            sp--;
            if (!RemoveDirectoryW(buf) && !vanished(GetLastError()))
                rc = rc == MP_OK ? MP_E_IO : rc;
            continue;
        }
        size_t nlen = wlen(fd.name);
        if ((fd.name[0] == '.' && (nlen == 1 || (fd.name[1] == '.' && nlen == 2))))
            continue;
        if (++entries > PLAT_FS_TREE_ENTRIES || top->len + 1 + nlen + 2 >= WP_MAX) {
            rc = MP_E_LIMIT;
            break;
        }
        size_t at = top->len;
        buf[at] = '\\';
        memcpy(buf + at + 1, fd.name, (nlen + 1) * sizeof(WCHAR));
        if ((fd.attrs & FILE_ATTRIBUTE_REPARSE_POINT) || !(fd.attrs & FILE_ATTRIBUTE_DIRECTORY)) {
            if (remove_entry(buf, fd.attrs) != MP_OK)
                rc = MP_E_IO;
            continue;
        }
        if (sp == PLAT_FS_TREE_DEPTH) {
            rc = MP_E_LIMIT;
            break;
        }
        size_t sub = at + 1 + nlen;
        buf[sub] = '\\';
        buf[sub + 1] = '*';
        buf[sub + 2] = 0;
        h = FindFirstFileW(buf, &fd);
        buf[sub] = 0;
        if (h == INVALID_HANDLE_VALUE) {
            rc = MP_E_IO;
            continue;
        }
        stack[sp++] = (level){ h, sub, 1 };
    }
    while (sp > 0)
        FindClose(stack[--sp].h);
    return rc;
}

int plat_fs_list(const char *dir, void (*cb)(void *ctx, const char *name), void *ctx)
{
    WCHAR w[WP_MAX];
    WIN32_FIND_DATAW fd;
    char name[PLAT_FS_NAME_MAX];
    if (!dir || !cb)
        return MP_E_ARG;
    if (wpath(dir, w, 2, 0) != MP_OK)
        return MP_E_ARG;
    size_t n = wlen(w);
    w[n] = '\\';
    w[n + 1] = '*';
    w[n + 2] = 0;
    HANDLE h = FindFirstFileW(w, &fd);
    if (h == INVALID_HANDLE_VALUE)
        return gone(GetLastError()) ? MP_E_AGAIN : MP_E_IO;
    int count = 0;
    BOOL more = 1;
    while (more && count < (int)PLAT_FS_LIST_MAX) {
        size_t k = wlen(fd.name);
        int dots = fd.name[0] == '.' && (k == 1 || (fd.name[1] == '.' && k == 2));
        /* a name that does not fit PLAT_FS_NAME_MAX bytes (or is no valid UTF-16) is skipped, like the Linux layer */
        if (!dots && WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, fd.name, -1, name, (int)sizeof name, NULL, NULL) > 0) {
            cb(ctx, name);
            count++;
        }
        more = FindNextFileW(h, &fd);
    }
    FindClose(h);
    return count;
}

int plat_fs_free(const char *path, uint64_t *out)
{
    WCHAR w[WP_MAX];
    uint64_t avail = 0;
    if (!path || !out)
        return MP_E_ARG;
    int rc = wpath(path, w, 0, 0);
    if (rc != MP_OK)
        return rc == MP_E_FORMAT ? MP_E_IO : rc;
    if (!GetDiskFreeSpaceExW(w, &avail, NULL, NULL))
        return MP_E_IO;
    *out = avail;
    return MP_OK;
}
