/* Builds small zip archives of stored entries for the tests, laid out like the game's assets.zip (zip64 end records when asked).
 * Written independently of zipcheck.c (its own bitwise CRC-32), so a mistake in one cannot hide in the other. */
#ifndef ZIP_FIXTURE_H
#define ZIP_FIXTURE_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>

static inline uint32_t zfx_crc(const uint8_t *p, size_t n)
{
    uint32_t c = 0xffffffffu;
    for (size_t i = 0; i < n; i++) {
        c ^= p[i];
        for (int k = 0; k < 8; k++)
            c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u)));
    }
    return ~c;
}
static inline size_t zfx_le(uint8_t *b, uint64_t v, unsigned bytes)
{
    for (unsigned i = 0; i < bytes; i++)
        b[i] = (uint8_t)(v >> (8 * i));
    return bytes;
}

#define ZFX_MAX_ENTRIES 64u
/* the length zfx_build gives (the first entry is empty) */
#define ZFX_LEN(entries, entry_size, zip64) (((size_t)(entries) - ((entries) ? 1u : 0u)) * (size_t)(entry_size) + (size_t)(entries) * (33u + 49u) + ((zip64) ? 76u : 0u) + 22u)
/* entries files "e00".."eNN" of entry_size bytes each (the first one empty, like a folder entry), every byte tag + its index.
 * Returns the length, 0 when cap is too small. data_at[i] gets the offset of entry i's bytes. */
static inline size_t zfx_build(uint8_t *buf, size_t cap, char tag, unsigned entries, size_t entry_size, int zip64, size_t *data_at)
{
    size_t k = 0, start[ZFX_MAX_ENTRIES], len[ZFX_MAX_ENTRIES];
    uint32_t crc[ZFX_MAX_ENTRIES];
    if (entries > ZFX_MAX_ENTRIES || cap < ZFX_LEN(entries, entry_size, 1))
        return 0;
    for (unsigned i = 0; i < entries; i++) {
        start[i] = k;
        len[i] = i ? entry_size : 0;
        memcpy(buf + k, "PK\3\4\24\0\0\0\0\0\0\0\0\0", 14);
        memset(buf + k + 30 + 3, (uint8_t)(tag + i), len[i]);
        crc[i] = zfx_crc(buf + k + 30 + 3, len[i]);
        zfx_le(buf + k + 14, crc[i], 4);
        zfx_le(buf + k + 18, len[i], 4);
        zfx_le(buf + k + 22, len[i], 4);
        zfx_le(buf + k + 26, 3, 2);
        zfx_le(buf + k + 28, 0, 2);
        buf[k + 30] = 'e'; buf[k + 31] = (uint8_t)('0' + i / 10); buf[k + 32] = (uint8_t)('0' + i % 10);
        if (data_at)
            data_at[i] = k + 33;
        k += 33 + len[i];
    }
    size_t cd = k;
    for (unsigned i = 0; i < entries; i++) {
        memset(buf + k, 0, 46);
        memcpy(buf + k, "PK\1\2\24\0\24\0", 8);
        zfx_le(buf + k + 16, crc[i], 4);
        zfx_le(buf + k + 20, len[i], 4);
        zfx_le(buf + k + 24, len[i], 4);
        zfx_le(buf + k + 28, 3, 2);
        zfx_le(buf + k + 42, start[i], 4);
        buf[k + 46] = 'e'; buf[k + 47] = (uint8_t)('0' + i / 10); buf[k + 48] = (uint8_t)('0' + i % 10);
        k += 49;
    }
    size_t cd_size = k - cd;
    if (zip64) {   /* as the game's file: the real numbers in the zip64 record, 0xffff and 0xffffffff in the old one */
        size_t z = k;
        memset(buf + k, 0, 56 + 20);
        memcpy(buf + k, "PK\6\6", 4);
        zfx_le(buf + k + 4, 44, 8);
        zfx_le(buf + k + 24, entries, 8);
        zfx_le(buf + k + 32, entries, 8);
        zfx_le(buf + k + 40, cd_size, 8);
        zfx_le(buf + k + 48, cd, 8);
        k += 56;
        memcpy(buf + k, "PK\6\7", 4);
        zfx_le(buf + k + 8, z, 8);
        zfx_le(buf + k + 16, 1, 4);
        k += 20;
    }
    memset(buf + k, 0, 22);
    memcpy(buf + k, "PK\5\6", 4);
    zfx_le(buf + k + 8, zip64 ? 0xffff : entries, 2);
    zfx_le(buf + k + 10, zip64 ? 0xffff : entries, 2);
    zfx_le(buf + k + 12, zip64 ? 0xffffffffu : cd_size, 4);
    zfx_le(buf + k + 16, cd, 4);
    return k + 22;
}
#endif
