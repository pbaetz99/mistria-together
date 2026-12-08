/* zipcheck.h: the end records, the central directory and the stored entries of a zip archive. Every offset and length comes
 * from the file and is checked against the file before it is used. */
#include "zipcheck.h"
#include "mp_err.h"
#include <string.h>

static const uint32_t CRC[256] = {
    0x00000000, 0x77073096, 0xee0e612c, 0x990951ba, 0x076dc419, 0x706af48f, 0xe963a535, 0x9e6495a3,
    0x0edb8832, 0x79dcb8a4, 0xe0d5e91e, 0x97d2d988, 0x09b64c2b, 0x7eb17cbd, 0xe7b82d07, 0x90bf1d91,
    0x1db71064, 0x6ab020f2, 0xf3b97148, 0x84be41de, 0x1adad47d, 0x6ddde4eb, 0xf4d4b551, 0x83d385c7,
    0x136c9856, 0x646ba8c0, 0xfd62f97a, 0x8a65c9ec, 0x14015c4f, 0x63066cd9, 0xfa0f3d63, 0x8d080df5,
    0x3b6e20c8, 0x4c69105e, 0xd56041e4, 0xa2677172, 0x3c03e4d1, 0x4b04d447, 0xd20d85fd, 0xa50ab56b,
    0x35b5a8fa, 0x42b2986c, 0xdbbbc9d6, 0xacbcf940, 0x32d86ce3, 0x45df5c75, 0xdcd60dcf, 0xabd13d59,
    0x26d930ac, 0x51de003a, 0xc8d75180, 0xbfd06116, 0x21b4f4b5, 0x56b3c423, 0xcfba9599, 0xb8bda50f,
    0x2802b89e, 0x5f058808, 0xc60cd9b2, 0xb10be924, 0x2f6f7c87, 0x58684c11, 0xc1611dab, 0xb6662d3d,
    0x76dc4190, 0x01db7106, 0x98d220bc, 0xefd5102a, 0x71b18589, 0x06b6b51f, 0x9fbfe4a5, 0xe8b8d433,
    0x7807c9a2, 0x0f00f934, 0x9609a88e, 0xe10e9818, 0x7f6a0dbb, 0x086d3d2d, 0x91646c97, 0xe6635c01,
    0x6b6b51f4, 0x1c6c6162, 0x856530d8, 0xf262004e, 0x6c0695ed, 0x1b01a57b, 0x8208f4c1, 0xf50fc457,
    0x65b0d9c6, 0x12b7e950, 0x8bbeb8ea, 0xfcb9887c, 0x62dd1ddf, 0x15da2d49, 0x8cd37cf3, 0xfbd44c65,
    0x4db26158, 0x3ab551ce, 0xa3bc0074, 0xd4bb30e2, 0x4adfa541, 0x3dd895d7, 0xa4d1c46d, 0xd3d6f4fb,
    0x4369e96a, 0x346ed9fc, 0xad678846, 0xda60b8d0, 0x44042d73, 0x33031de5, 0xaa0a4c5f, 0xdd0d7cc9,
    0x5005713c, 0x270241aa, 0xbe0b1010, 0xc90c2086, 0x5768b525, 0x206f85b3, 0xb966d409, 0xce61e49f,
    0x5edef90e, 0x29d9c998, 0xb0d09822, 0xc7d7a8b4, 0x59b33d17, 0x2eb40d81, 0xb7bd5c3b, 0xc0ba6cad,
    0xedb88320, 0x9abfb3b6, 0x03b6e20c, 0x74b1d29a, 0xead54739, 0x9dd277af, 0x04db2615, 0x73dc1683,
    0xe3630b12, 0x94643b84, 0x0d6d6a3e, 0x7a6a5aa8, 0xe40ecf0b, 0x9309ff9d, 0x0a00ae27, 0x7d079eb1,
    0xf00f9344, 0x8708a3d2, 0x1e01f268, 0x6906c2fe, 0xf762575d, 0x806567cb, 0x196c3671, 0x6e6b06e7,
    0xfed41b76, 0x89d32be0, 0x10da7a5a, 0x67dd4acc, 0xf9b9df6f, 0x8ebeeff9, 0x17b7be43, 0x60b08ed5,
    0xd6d6a3e8, 0xa1d1937e, 0x38d8c2c4, 0x4fdff252, 0xd1bb67f1, 0xa6bc5767, 0x3fb506dd, 0x48b2364b,
    0xd80d2bda, 0xaf0a1b4c, 0x36034af6, 0x41047a60, 0xdf60efc3, 0xa867df55, 0x316e8eef, 0x4669be79,
    0xcb61b38c, 0xbc66831a, 0x256fd2a0, 0x5268e236, 0xcc0c7795, 0xbb0b4703, 0x220216b9, 0x5505262f,
    0xc5ba3bbe, 0xb2bd0b28, 0x2bb45a92, 0x5cb36a04, 0xc2d7ffa7, 0xb5d0cf31, 0x2cd99e8b, 0x5bdeae1d,
    0x9b64c2b0, 0xec63f226, 0x756aa39c, 0x026d930a, 0x9c0906a9, 0xeb0e363f, 0x72076785, 0x05005713,
    0x95bf4a82, 0xe2b87a14, 0x7bb12bae, 0x0cb61b38, 0x92d28e9b, 0xe5d5be0d, 0x7cdcefb7, 0x0bdbdf21,
    0x86d3d2d4, 0xf1d4e242, 0x68ddb3f8, 0x1fda836e, 0x81be16cd, 0xf6b9265b, 0x6fb077e1, 0x18b74777,
    0x88085ae6, 0xff0f6a70, 0x66063bca, 0x11010b5c, 0x8f659eff, 0xf862ae69, 0x616bffd3, 0x166ccf45,
    0xa00ae278, 0xd70dd2ee, 0x4e048354, 0x3903b3c2, 0xa7672661, 0xd06016f7, 0x4969474d, 0x3e6e77db,
    0xaed16a4a, 0xd9d65adc, 0x40df0b66, 0x37d83bf0, 0xa9bcae53, 0xdebb9ec5, 0x47b2cf7f, 0x30b5ffe9,
    0xbdbdf21c, 0xcabac28a, 0x53b39330, 0x24b4a3a6, 0xbad03605, 0xcdd70693, 0x54de5729, 0x23d967bf,
    0xb3667a2e, 0xc4614ab8, 0x5d681b02, 0x2a6f2b94, 0xb40bbe37, 0xc30c8ea1, 0x5a05df1b, 0x2d02ef8d,
};

static uint32_t le16(const uint8_t *b) { return (uint32_t)b[0] | ((uint32_t)b[1] << 8); }
static uint32_t le32(const uint8_t *b) { return le16(b) | (le16(b + 2) << 16); }
static uint64_t le64(const uint8_t *b) { return (uint64_t)le32(b) | ((uint64_t)le32(b + 4) << 32); }

static int broken(mp_zipcheck *z, const char *why)
{
    z->why = why;
    return MP_E_FORMAT;
}

void mp_zipcheck_close(mp_zipcheck *z)
{
    if (z)
        plat_fs_close(&z->f);
}

static int open_checked(mp_zipcheck *z, uint8_t *io)
{
    uint64_t size = 0, end;
    uint8_t r[56];
    if (plat_fs_size(&z->f, &size) != MP_OK)
        return MP_E_IO;
    size_t tail = size < MP_ZIPCHECK_IO_MIN ? (size_t)size : MP_ZIPCHECK_IO_MIN, at = tail;
    if (tail < 22 || plat_fs_pread(&z->f, size - tail, io, tail) != MP_OK)
        return tail < 22 ? broken(z, "too short for a zip archive") : MP_E_IO;
    for (size_t i = tail - 22 + 1; i-- > 0;)   /* the last end record whose comment ends exactly where the file ends */
        if (memcmp(io + i, "PK\5\6", 4) == 0 && i + 22 + le16(io + i + 20) == tail) {
            at = i;
            break;
        }
    if (at == tail)
        return broken(z, "no zip end record: the file is cut off or no archive");
    uint64_t cd_size = le32(io + at + 12), cd_off = le32(io + at + 16);
    end = size - tail + at;
    if (cd_size == 0xffffffffu || cd_off == 0xffffffffu || le16(io + at + 10) == 0xffffu) {   /* zip64: the numbers are in the record the locator names */
        if (at < 20 || memcmp(io + at - 20, "PK\6\7", 4) != 0)
            return broken(z, "zip64 locator missing");
        end = le64(io + at - 20 + 8);
        if (end > size || size - end < 56 || plat_fs_pread(&z->f, end, r, sizeof r) != MP_OK || memcmp(r, "PK\6\6", 4) != 0)
            return broken(z, "zip64 end record missing");
        cd_size = le64(r + 40);
        cd_off = le64(r + 48);
    }
    if (cd_off > end || cd_size > end - cd_off)
        return broken(z, "the central directory does not lie inside the file");
    z->cd_pos = z->data_end = cd_off;
    z->cd_end = cd_off + cd_size;
    return MP_OK;
}

int mp_zipcheck_open(mp_zipcheck *z, const char *path, uint8_t *io, size_t cap)
{
    if (!z || !io || cap < MP_ZIPCHECK_IO_MIN)
        return MP_E_ARG;
    memset(z, 0, sizeof *z);
    int rc = plat_fs_open(&z->f, path, PLAT_FS_READ);
    if (rc != MP_OK)
        return rc == MP_E_AGAIN ? rc : MP_E_IO;
    if ((rc = open_checked(z, io)) != MP_OK)
        plat_fs_close(&z->f);
    return rc;
}

/* the next entry of the central directory: 1 = its bytes are to be summed, 0 = nothing to sum, or an error */
static int next_entry(mp_zipcheck *z)
{
    uint8_t h[46], l[30];
    if (z->cd_end - z->cd_pos < sizeof h || plat_fs_pread(&z->f, z->cd_pos, h, sizeof h) != MP_OK || memcmp(h, "PK\1\2", 4) != 0)
        return broken(z, "the central directory is damaged");
    uint64_t len = sizeof h + (uint64_t)le16(h + 28) + le16(h + 30) + le16(h + 32), data;
    uint32_t flags = le16(h + 8), method = le16(h + 10), packed = le32(h + 20), size = le32(h + 24), start = le32(h + 42);
    if (len > z->cd_end - z->cd_pos)
        return broken(z, "the central directory is damaged");
    z->cd_pos += len;
    z->entries++;
    if (start > z->data_end || z->data_end - start < sizeof l || plat_fs_pread(&z->f, start, l, sizeof l) != MP_OK || memcmp(l, "PK\3\4", 4) != 0) {
        if (start != 0xffffffffu)
            return broken(z, "an entry does not start where the directory says");
        z->skipped++;   /* a zip64 offset: not followed */
        return 0;
    }
    data = (uint64_t)start + sizeof l + le16(l + 26) + le16(l + 28);
    if ((flags & 1u) || method != 0 || packed != size || packed == 0xffffffffu) {
        z->skipped++;   /* shortcut: compressed, encrypted or zip64-sized entries are not summed (no inflate here); add one when MOMI's output turns out to hold them */
        return 0;
    }
    if (data > z->data_end || packed > z->data_end - data)
        return broken(z, "an entry reaches past the end of the data");
    z->pos = data;
    z->left = packed;
    z->crc = 0xffffffffu;
    z->want = le32(h + 16);
    return 1;
}

int mp_zipcheck_step(mp_zipcheck *z, uint8_t *io, size_t cap, uint64_t budget)
{
    if (!z || !io || cap == 0 || z->f.h < 0)
        return MP_E_ARG;
    while (budget) {
        if (!z->in_entry) {
            if (z->cd_pos == z->cd_end)
                return MP_OK;
            int rc = next_entry(z);
            if (rc < 0)
                return rc;
            z->in_entry = rc;
            budget -= budget < MP_ZIPCHECK_ENTRY_COST ? budget : MP_ZIPCHECK_ENTRY_COST;
            continue;
        }
        size_t n = z->left < cap ? (size_t)z->left : cap;
        if (n > budget)
            n = (size_t)budget;
        if (n && plat_fs_pread(&z->f, z->pos, io, n) != MP_OK)
            return MP_E_IO;
        uint32_t c = z->crc;
        for (size_t i = 0; i < n; i++)
            c = CRC[(c ^ io[i]) & 0xffu] ^ (c >> 8);
        z->crc = c;
        z->pos += n;
        z->left -= n;
        budget -= n;
        if (z->left == 0) {
            if ((z->crc ^ 0xffffffffu) != z->want)
                return broken(z, "an entry's bytes do not match its checksum");
            z->in_entry = 0;
        }
    }
    return MP_E_AGAIN;
}
