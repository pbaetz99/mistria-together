/* Full check of a zip archive before the install step copies it as a backup (gate A0.8, duty 6: a hash is no use, MOMI's output
 * differs from run to run). Every stored entry's bytes are summed and compared with the CRC-32 its central directory names; the
 * game's assets.zip holds stored entries only (123 919 of them, zip64 end records). An entry that is compressed, encrypted or has
 * zip64 sizes cannot be summed here (no inflate in this code base): it is counted in skipped, its place in the file is still
 * checked. Bounded work per call, no malloc, no recursion; the file is read, never written. Errors are mp_err.h codes. */
#ifndef MP_ZIPCHECK_H
#define MP_ZIPCHECK_H
#include "plat_fs.h"

#define MP_ZIPCHECK_IO_MIN (65535u + 22u)   /* the caller's buffer: the end record lies in the last 64 KiB + 22 bytes */
#define MP_ZIPCHECK_ENTRY_COST 512u         /* what an entry costs of the budget besides its bytes: 120 000 small ones are not one call */

typedef struct mp_zipcheck {
    plat_fh f;
    uint64_t cd_pos, cd_end, data_end;   /* the central directory still to read; where entry data must end (its start) */
    uint64_t pos, left;                  /* the entry being summed */
    uint32_t crc, want, entries, skipped;
    int in_entry;
    const char *why;                     /* static text after MP_E_FORMAT */
} mp_zipcheck;

/* Opens path and reads its end records. MP_OK, MP_E_AGAIN (no such file), MP_E_ARG (cap < MP_ZIPCHECK_IO_MIN), MP_E_FORMAT
 * (no whole zip archive: z->why), MP_E_IO. On anything but MP_OK the file is closed again. */
int mp_zipcheck_open(mp_zipcheck *z, const char *path, uint8_t *io, size_t cap);
/* Sums up to budget bytes. MP_OK: every entry held (z->entries, z->skipped), MP_E_AGAIN: call again, MP_E_FORMAT (z->why), MP_E_IO. */
int mp_zipcheck_step(mp_zipcheck *z, uint8_t *io, size_t cap, uint64_t budget);
void mp_zipcheck_close(mp_zipcheck *z);   /* safe on a closed one */

#endif
