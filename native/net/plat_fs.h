/* File and folder operations for the update code (plan AP13), next to plat.h and with the same rules: only this header and
 * its OS file (plat_fs_linux.c, the Windows one comes with AP3) touch the OS, errors are mp_err.h codes, nothing allocates.
 * plat.h has whole-file reads and atomic whole-file writes; a 200 MiB bundle needs reads and writes at an offset, folders
 * and an atomic folder rename. Paths longer than PLAT_PATH_MAX - 1 are MP_E_LIMIT. */
#ifndef PLAT_FS_H
#define PLAT_FS_H
#include "plat.h"

#define PLAT_FS_TREE_DEPTH   12u      /* plat_fs_remove_tree stops (MP_E_LIMIT) below this depth: no recursion, a fixed stack */
#define PLAT_FS_TREE_ENTRIES 100000u  /* and after this many entries */
#define PLAT_FS_LIST_MAX     4096u    /* plat_fs_list reports at most this many names */
#define PLAT_FS_NAME_MAX     256u     /* bytes including NUL; a longer name is skipped */

typedef struct plat_fh { intptr_t h; } plat_fh;   /* h < 0: closed */

enum {
    PLAT_FS_READ = 1,       /* existing file, read only; a missing file is MP_E_AGAIN */
    PLAT_FS_RW = 2,         /* read and write, created when missing, never truncated */
    PLAT_FS_NEW = 3,        /* write only, must not exist (also not as a link) and is not followed through a link: MP_E_STATE if it does */
};

int  plat_fs_open(plat_fh *f, const char *path, int mode);
/* Exactly len bytes at off: MP_OK, MP_E_FORMAT when the file ends first, MP_E_IO. */
int  plat_fs_pread(const plat_fh *f, uint64_t off, void *buf, size_t len);
/* Exactly len bytes at off: MP_OK or MP_E_IO (disk full, ...). */
int  plat_fs_pwrite(const plat_fh *f, uint64_t off, const void *buf, size_t len);
int  plat_fs_truncate(const plat_fh *f, uint64_t len);
int  plat_fs_size(const plat_fh *f, uint64_t *out);
int  plat_fs_sync(const plat_fh *f);
void plat_fs_close(plat_fh *f);    /* safe on a closed handle */

/* One folder level; MP_OK also when it is already a folder (not a link to one); MP_E_STATE when something else is there. */
int  plat_fs_mkdir(const char *path);
/* 1 = a folder (not a link), 0 = anything else or missing. */
int  plat_fs_is_dir(const char *path);
/* Atomic rename. A file replaces a file. A folder needs a target that does not exist (MP_E_STATE otherwise). durable: the
 * parent folder is synced afterwards. */
int  plat_fs_rename(const char *from, const char *to, int durable);
/* Syncs a folder itself (new entries in it survive a power cut). MP_OK or MP_E_IO. */
int  plat_fs_sync_dir(const char *path);
/* A file, a link (not followed) or a folder with everything in it; MP_OK also when it is missing. MP_E_LIMIT when the tree is
 * deeper or bigger than the limits above (what was removed stays removed), MP_E_IO otherwise. */
int  plat_fs_remove_tree(const char *path);
/* Calls cb(ctx, name) for every entry of dir (not "." and ".."), at most PLAT_FS_LIST_MAX. cb may remove the entry it got.
 * Count, or MP_E_AGAIN (no such folder), MP_E_IO. */
/* Linux: opendir allocates its stream inside libc (the one allowed exception to "no malloc", README rule 3: rare, bounded, freed at once). */
int  plat_fs_list(const char *dir, void (*cb)(void *ctx, const char *name), void *ctx);
/* Free bytes for an unprivileged writer on the volume of path. */
int  plat_fs_free(const char *path, uint64_t *out);

#endif
