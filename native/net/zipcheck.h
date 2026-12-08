/* Full check of a zip archive before the install step copies it as a backup (gate A0.8, duty 6: a hash is no use, MOMI's output
 * differs from run to run). Every entry's bytes are summed and compared with the CRC-32 its central directory names. The game's
 * own assets.zip holds stored entries only (123 919 of them, zip64 end records); what a MOMI run adds is deflated (45 to 142
 * entries measured, the largest 172 349 bytes) and is inflated here for its sum (RFC 1951, nothing is kept but the 32 KiB window).
 * An entry that is encrypted, has zip64 sizes, another method or is deflated and longer than MP_ZIPCHECK_INFLATE_MAX cannot be
 * summed: it is counted in skipped, and the caller decides (the install step makes no backup of such a file). Bounded work per
 * call, no malloc, no recursion; the file is read, never written. Errors are mp_err.h codes. */
#ifndef MP_ZIPCHECK_H
#define MP_ZIPCHECK_H
#include "plat_fs.h"

#define MP_ZIPCHECK_IO_MIN (65535u + 22u)   /* the caller's buffer: the end record lies in the last 64 KiB + 22 bytes */
#define MP_ZIPCHECK_ENTRY_COST 512u         /* what an entry costs of the budget besides its bytes: 120 000 small ones are not one call */
#define MP_ZIPCHECK_INFLATE_MAX (4u << 20)  /* a deflated entry is inflated in one call: longer ones (packed or unpacked) are skipped */

typedef struct mp_zipcheck {
    plat_fh f;
    uint64_t cd_pos, cd_end, data_end;   /* the central directory still to read; where entry data must end (its start) */
    uint64_t pos, left;                  /* the entry being summed: where its next byte lies, how many are left in the file */
    uint32_t crc, want, entries, skipped;
    uint32_t size;                       /* a deflated entry: how many bytes must come out */
    int in_entry, deflated;
    const char *why;                     /* static text after MP_E_FORMAT */
    uint8_t win[32768];                  /* the last bytes that came out of a deflated entry (a match points back into them) */
} mp_zipcheck;

/* Opens path and reads its end records. MP_OK, MP_E_AGAIN (no such file), MP_E_ARG (cap < MP_ZIPCHECK_IO_MIN), MP_E_FORMAT
 * (no whole zip archive: z->why), MP_E_IO. On anything but MP_OK the file is closed again. */
int mp_zipcheck_open(mp_zipcheck *z, const char *path, uint8_t *io, size_t cap);
/* Sums up to budget bytes. MP_OK: every entry held (z->entries, z->skipped), MP_E_AGAIN: call again, MP_E_FORMAT (z->why), MP_E_IO. */
int mp_zipcheck_step(mp_zipcheck *z, uint8_t *io, size_t cap, uint64_t budget);
void mp_zipcheck_close(mp_zipcheck *z);   /* safe on a closed one */

#endif
