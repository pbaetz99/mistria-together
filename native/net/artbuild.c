/* The partner's pictures set built into the pictures mod without Python: see artbuild.h. The twin of tools/art_build.py --received
 * (tests/test_artbuild.c compares the two on the same set). Order of the file: bits (inflate, PNG, zip), then the builder. */
#include "artbuild.h"
#include "art_katalog.h"
#include "crypto.h"
#include "mp_err.h"
#include "plat.h"
#include "plat_fs.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#define PX_MAX      (1u << 17)           /* pixels of one picture this builder decodes (the biggest catalog picture has 78 400) */
#define FILE_MAX    (ART_MAX_FILE_KB * 1024u)
#define SKIN_ROWS   256u
#define MAX_COLOURS 256u
#define NAME_MAX_   96u
#define WANT_MAX    64u
#define CD_CHUNK    (128u * 1024u)
#define MAX_PUT     MP_ART_MAX_FILES
/* the most one wardrobe part adds to the three tables (cos, assets, art_own) and writes (4 pictures, 4 metas, lut and its meta, 4 icons and
 * metas = 18) and what bodies, kids and portraits keep free: a part that does not fit is left out (as art_build.py at 2000 files), not the build */
#define PART_COS    2048u
#define PART_ASSETS 1024u
#define PART_OWN    256u
#define PART_PUTS   20u
#define RESERVE_PUTS 64u
#define ICON_MAX    (64u * 1024u)

/* ---------------------------------------------------------------- little-endian and CRC-32 */

static uint32_t le16(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8; }
static uint32_t le32(const uint8_t *p) { return le16(p) | le16(p + 2) << 16; }
static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static void put_be32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16); p[2] = (uint8_t)(v >> 8); p[3] = (uint8_t)v; }

static uint32_t crc_table[256];
static uint32_t crc32_of(uint32_t c, const uint8_t *p, size_t n)
{
    if (!crc_table[255])   /* one writer in practice (the helper); the table is the same whoever fills it */
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t v = i;
            for (int k = 0; k < 8; k++)
                v = (v >> 1) ^ (0xedb88320u & (0u - (v & 1u)));
            crc_table[i] = v;
        }
    c = ~c;
    while (n--)
        c = crc_table[(c ^ *p++) & 255u] ^ (c >> 8);
    return ~c;
}

static uint32_t adler32_of(const uint8_t *p, size_t n)
{
    uint32_t a = 1, b = 0;
    while (n) {
        size_t k = n < 5552 ? n : 5552;
        n -= k;
        while (k--) {
            a += *p++;
            b += a;
        }
        a %= 65521u;
        b %= 65521u;
    }
    return b << 16 | a;
}

/* ---------------------------------------------------------------- inflate (RFC 1951, after zlib's puff.c): one call, output bounded */
/* Adapted from puff.c, Copyright (C) 2002-2013 Mark Adler, zlib license; modified. See native/THIRD_PARTY_NOTICES.md. */

typedef struct { const uint8_t *in; size_t inlen, incnt; uint32_t bitbuf; int bitcnt; uint8_t *out; size_t outlen, outcnt; } inf;
typedef struct { uint16_t count[16], symbol[288]; } huff;

static int bits(inf *s, int need)
{
    uint32_t val = s->bitbuf;
    while (s->bitcnt < need) {
        if (s->incnt == s->inlen)
            return -1;
        val |= (uint32_t)s->in[s->incnt++] << s->bitcnt;
        s->bitcnt += 8;
    }
    s->bitbuf = val >> need;
    s->bitcnt -= need;
    return (int)(val & ((1u << need) - 1));
}

static int decode(inf *s, const huff *h)
{
    int code = 0, first = 0, index = 0;
    for (int len = 1; len <= 15; len++) {
        int b = bits(s, 1);
        if (b < 0)
            return -1;
        code |= b;
        int count = h->count[len];
        if (code - count < first)
            return h->symbol[index + (code - first)];
        index += count;
        first += count;
        first <<= 1;
        code <<= 1;
    }
    return -1;
}

static int construct(huff *h, const uint16_t *length, int n)   /* < 0 over-subscribed, > 0 incomplete, 0 complete */
{
    uint16_t offs[16];
    memset(h->count, 0, sizeof h->count);
    for (int i = 0; i < n; i++)
        h->count[length[i]]++;
    if (h->count[0] == n)
        return 0;
    int left = 1;
    for (int len = 1; len <= 15; len++) {
        left <<= 1;
        left -= h->count[len];
        if (left < 0)
            return left;
    }
    offs[1] = 0;
    for (int len = 1; len < 15; len++)
        offs[len + 1] = (uint16_t)(offs[len] + h->count[len]);
    for (int i = 0; i < n; i++)
        if (length[i])
            h->symbol[offs[length[i]]++] = (uint16_t)i;
    return left;
}

static int codes(inf *s, const huff *lc, const huff *dc)
{
    static const uint16_t lens[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
    static const uint16_t lext[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
    static const uint16_t dists[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
    static const uint16_t dext[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
    for (;;) {
        int sym = decode(s, lc);
        if (sym < 0)
            return -1;
        if (sym < 256) {
            if (s->outcnt == s->outlen)
                return -1;
            s->out[s->outcnt++] = (uint8_t)sym;
        } else if (sym == 256)
            return 0;
        else {
            sym -= 257;
            if (sym >= 29)
                return -1;
            int e = bits(s, lext[sym]);
            if (e < 0)
                return -1;
            size_t len = (size_t)lens[sym] + (size_t)e;
            sym = decode(s, dc);
            if (sym < 0 || sym >= 30)
                return -1;
            e = bits(s, dext[sym]);
            if (e < 0)
                return -1;
            size_t dist = (size_t)dists[sym] + (size_t)e;
            if (dist > s->outcnt || s->outcnt + len > s->outlen)
                return -1;
            while (len--) {
                s->out[s->outcnt] = s->out[s->outcnt - dist];
                s->outcnt++;
            }
        }
    }
}

static int inflate_block_stored(inf *s)
{
    s->bitbuf = 0;
    s->bitcnt = 0;
    if (s->incnt + 4 > s->inlen)
        return -1;
    uint32_t len = le16(s->in + s->incnt), nlen = le16(s->in + s->incnt + 2);
    s->incnt += 4;
    if (len != (~nlen & 0xffffu) || s->incnt + len > s->inlen || s->outcnt + len > s->outlen)
        return -1;
    memcpy(s->out + s->outcnt, s->in + s->incnt, len);
    s->incnt += len;
    s->outcnt += len;
    return 0;
}

static int inflate_block_dynamic(inf *s)
{
    static const uint8_t order[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
    uint16_t lengths[320];
    huff lc, dc;
    int nlen = bits(s, 5), ndist = bits(s, 5), ncode = bits(s, 4);
    if (nlen < 0 || ndist < 0 || ncode < 0)
        return -1;
    nlen += 257;
    ndist += 1;
    ncode += 4;
    if (nlen > 286 || ndist > 30)
        return -1;
    int idx = 0;
    for (; idx < ncode; idx++) {
        int b = bits(s, 3);
        if (b < 0)
            return -1;
        lengths[order[idx]] = (uint16_t)b;
    }
    for (; idx < 19; idx++)
        lengths[order[idx]] = 0;
    if (construct(&lc, lengths, 19) != 0)
        return -1;
    idx = 0;
    while (idx < nlen + ndist) {
        int sym = decode(s, &lc);
        if (sym < 0)
            return -1;
        if (sym < 16)
            lengths[idx++] = (uint16_t)sym;
        else {
            int len = 0, rep;
            if (sym == 16) {
                if (idx == 0)
                    return -1;
                len = lengths[idx - 1];
                rep = bits(s, 2);
                rep = rep < 0 ? rep : rep + 3;
            } else if (sym == 17) {
                rep = bits(s, 3);
                rep = rep < 0 ? rep : rep + 3;
            } else {
                rep = bits(s, 7);
                rep = rep < 0 ? rep : rep + 11;
            }
            if (rep < 0 || idx + rep > nlen + ndist)
                return -1;
            while (rep--)
                lengths[idx++] = (uint16_t)len;
        }
    }
    if (lengths[256] == 0)
        return -1;
    int e = construct(&lc, lengths, nlen);
    if (e < 0 || (e > 0 && nlen - lc.count[0] != 1))
        return -1;
    e = construct(&dc, lengths + nlen, ndist);
    if (e < 0 || (e > 0 && ndist - dc.count[0] != 1))
        return -1;
    return codes(s, &lc, &dc);
}

static int inflate_raw(inf *s)
{
    int last;
    do {
        last = bits(s, 1);
        int type = bits(s, 2), r;
        if (last < 0 || type < 0)
            return -1;
        if (type == 0)
            r = inflate_block_stored(s);
        else if (type == 1) {
            uint16_t lengths[320];
            huff lc, dc;
            int i = 0;
            for (; i < 144; i++) lengths[i] = 8;
            for (; i < 256; i++) lengths[i] = 9;
            for (; i < 280; i++) lengths[i] = 7;
            for (; i < 288; i++) lengths[i] = 8;
            construct(&lc, lengths, 288);
            for (i = 0; i < 30; i++) lengths[i] = 5;
            construct(&dc, lengths, 30);
            r = codes(s, &lc, &dc);
        } else if (type == 2)
            r = inflate_block_dynamic(s);
        else
            r = -1;
        if (r != 0)
            return -1;
    } while (!last);
    return 0;
}

int mp_art_inflate(const uint8_t *in, size_t n, uint8_t *out, size_t out_len)
{
    inf s = { in, n, 0, 0, 0, out, out_len, 0 };
    return inflate_raw(&s) == 0 && s.outcnt == out_len ? MP_OK : MP_E_FORMAT;
}

int mp_art_zlib_inflate(const uint8_t *in, size_t n, uint8_t *out, size_t out_len)
{
    if (n < 6 || (in[0] & 15) != 8 || (in[0] >> 4) > 7 || ((uint32_t)in[0] * 256 + in[1]) % 31 != 0 || (in[1] & 32))
        return MP_E_FORMAT;
    inf s = { in + 2, n - 2 - 4, 0, 0, 0, out, out_len, 0 };
    if (inflate_raw(&s) != 0 || s.outcnt != out_len || be32(in + n - 4) != adler32_of(out, out_len))
        return MP_E_FORMAT;
    return MP_OK;
}

/* ---------------------------------------------------------------- PNG: 8 bit, not interlaced (what painting programs and the game save) */

typedef struct png_work {
    uint8_t idat[FILE_MAX];            /* the IDAT chunks of one picture in a row */
    uint8_t raw[PX_MAX * 5u + 16u];    /* filtered rows, unfiltered in place */
} png_work;

static png_work *g_png;   /* the one work area (about 5 MB), taken on first use and kept: a helper process does one build */

const char *mp_art_png_decode(const uint8_t *d, size_t n, unsigned ew, unsigned eh, unsigned mw, unsigned mh, uint32_t *px, size_t cap_px, unsigned *ow, unsigned *oh)
{
    static const uint8_t sig[8] = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n' };
    static const uint8_t channels[7] = { 1, 0, 3, 1, 2, 0, 4 };
    if (!g_png && !(g_png = plat_mem_take(sizeof *g_png)))
        return "no memory";
    if (n < 8 || memcmp(d, sig, 8) != 0)
        return "this is not a PNG file";
    if (n < 33 || memcmp(d + 8, "\x00\x00\x00\x0d" "IHDR", 8) != 0)
        return "the PNG header is missing";
    size_t i = 8, idat = 0;
    const uint8_t *ihdr = NULL, *plte = NULL, *trns = NULL;
    size_t nplte = 0, ntrns = 0;
    for (;;) {
        if (i + 12 > n)
            return "the PNG file is cut off";
        uint32_t len = be32(d + i);
        if (len > n - i - 12)
            return "the PNG file is cut off";
        const uint8_t *t = d + i + 4, *body = d + i + 8;
        if (memcmp(t, "IHDR", 4) == 0) {
            if (ihdr)
                return "the PNG file has two headers";
            ihdr = body;
            if (len < 13)
                return "the PNG header is missing";
        } else if (memcmp(t, "PLTE", 4) == 0) {
            plte = body;
            nplte = len;
        } else if (memcmp(t, "tRNS", 4) == 0) {
            trns = body;
            ntrns = len;
        } else if (memcmp(t, "IDAT", 4) == 0) {
            if (idat + len > sizeof g_png->idat)
                return "the picture data is too large";
            memcpy(g_png->idat + idat, body, len);
            idat += len;
        } else if (memcmp(t, "IEND", 4) == 0)
            break;
        i += 12 + (size_t)len;
    }
    unsigned w = be32(ihdr), h = be32(ihdr + 4), bd = ihdr[8], ct = ihdr[9], il = ihdr[12];
    if (ew && (w != ew || h != eh))
        return "the picture has the wrong size";
    if (!ew && (w > mw || h > mh || w < 1 || h < 1))
        return "the picture is larger than allowed";
    if (!ew && !mw)
        return "no size given";
    if (w < 1 || h < 1 || (uint64_t)w * h > PX_MAX || (uint64_t)w * h > cap_px)
        return "the picture is larger than this builder reads";
    if (bd != 8 || ct > 6 || !channels[ct])
        return "save it as an 8-bit PNG (RGBA)";
    if (il)
        return "save it without interlacing";
    size_t ch = channels[ct], stride = (size_t)w * ch, want = (stride + 1) * h;
    if (mp_art_zlib_inflate(g_png->idat, idat, g_png->raw, want) != MP_OK)
        return "the picture data is damaged";
    uint8_t *prev = NULL;
    for (unsigned y = 0; y < h; y++) {
        uint8_t *line = g_png->raw + (size_t)y * (stride + 1) + 1, f = line[-1];
        if (f > 4)
            return "the picture data is damaged";
        for (size_t x = 0; x < stride; x++) {
            int a = x >= ch ? line[x - ch] : 0, b = prev ? prev[x] : 0, c = prev && x >= ch ? prev[x - ch] : 0;
            if (f == 1)
                line[x] = (uint8_t)(line[x] + a);
            else if (f == 2)
                line[x] = (uint8_t)(line[x] + b);
            else if (f == 3)
                line[x] = (uint8_t)(line[x] + ((a + b) >> 1));
            else if (f == 4) {
                int p = a + b - c, pa = p > a ? p - a : a - p, pb = p > b ? p - b : b - p, pc = p > c ? p - c : c - p;
                line[x] = (uint8_t)(line[x] + (pa <= pb && pa <= pc ? a : pb <= pc ? b : c));
            }
        }
        prev = line;
        for (unsigned x = 0; x < w; x++) {
            const uint8_t *v = line + (size_t)x * ch;
            unsigned r, g, bl, al = 255;
            if (ct == 6) {
                r = v[0]; g = v[1]; bl = v[2]; al = v[3];
            } else if (ct == 2) {
                r = v[0]; g = v[1]; bl = v[2];
                if (ntrns == 6 && trns[1] == v[0] && trns[3] == v[1] && trns[5] == v[2])
                    al = 0;
            } else if (ct == 0) {
                r = g = bl = v[0];
                if (ntrns == 2 && trns[1] == v[0])
                    al = 0;
            } else if (ct == 4) {
                r = g = bl = v[0]; al = v[1];
            } else {
                unsigned k = v[0];
                if (3 * k + 3 > nplte)
                    return "the picture uses a colour its palette does not have";
                r = plte[3 * k]; g = plte[3 * k + 1]; bl = plte[3 * k + 2];
                al = k < ntrns ? trns[k] : 255;
            }
            px[(size_t)y * w + x] = r | g << 8 | bl << 16 | al << 24;
        }
    }
    *ow = w;
    *oh = h;
    return NULL;
}

size_t mp_art_png_encode(unsigned w, unsigned h, const uint32_t *px, uint8_t *out, size_t cap)
{
    size_t raw = ((size_t)w * 4 + 1) * h, blocks = (raw + 65534) / 65535, z = 2 + raw + blocks * 5 + 4, total = 8 + 25 + 12 + z + 12;
    if (total > cap || !w || !h)
        return 0;
    uint8_t *o = out;
    memcpy(o, "\x89PNG\r\n\x1a\n", 8);
    o += 8;
    put_be32(o, 13);
    memcpy(o + 4, "IHDR", 4);
    put_be32(o + 8, w);
    put_be32(o + 12, h);
    memcpy(o + 16, "\x08\x06\x00\x00\x00", 5);
    put_be32(o + 21, crc32_of(0, o + 4, 17));
    o += 25;
    put_be32(o, (uint32_t)z);
    memcpy(o + 4, "IDAT", 4);
    uint8_t *zp = o + 8;
    *zp++ = 0x78;
    *zp++ = 0x01;
    uint32_t a = 1, b = 0;   /* Adler-32 of the raw rows, made while they are written */
    size_t left = raw, row = 0, rowpos = 0;
    uint8_t cur[4];
    while (left) {
        size_t k = left < 65535 ? left : 65535;
        *zp++ = left == k;
        *zp++ = (uint8_t)k;
        *zp++ = (uint8_t)(k >> 8);
        *zp++ = (uint8_t)~k;
        *zp++ = (uint8_t)(~k >> 8);
        for (size_t i = 0; i < k; i++) {
            uint8_t v;
            if (rowpos == 0)
                v = 0;   /* filter type 0 */
            else {
                size_t col = rowpos - 1, pxi = row * w + col / 4;
                if (col % 4 == 0) {
                    cur[0] = (uint8_t)px[pxi]; cur[1] = (uint8_t)(px[pxi] >> 8); cur[2] = (uint8_t)(px[pxi] >> 16); cur[3] = (uint8_t)(px[pxi] >> 24);
                }
                v = cur[col % 4];
            }
            *zp++ = v;
            a = (a + v) % 65521u;
            b = (b + a) % 65521u;
            if (++rowpos == (size_t)w * 4 + 1) {
                rowpos = 0;
                row++;
            }
        }
        left -= k;
    }
    put_be32(zp, b << 16 | a);
    put_be32(o + 8 + z, crc32_of(0, o + 4, 4 + z));
    o += 12 + z;
    put_be32(o, 0);
    memcpy(o + 4, "IEND", 4);
    put_be32(o + 8, crc32_of(0, o + 4, 4));
    return total;
}

/* ---------------------------------------------------------------- zip: central directory of the received set and of the game's archive */

typedef struct zent {
    char name[NAME_MAX_];
    uint32_t method, flags, csize, usize, crc, lho;
} zent;

typedef int (*cd_fn)(void *ctx, const char *name, size_t nlen, const zent *e);   /* nonzero stops with that error */

static uint64_t le64(const uint8_t *p) { return (uint64_t)le32(p) | (uint64_t)le32(p + 4) << 32; }

/* Walks the central directory of f (size fsz): MP_OK, MP_E_FORMAT (not a whole zip), MP_E_LIMIT, or what cb returned. */
static int cd_walk(const plat_fh *f, uint64_t fsz, uint8_t *buf, cd_fn cb, void *ctx, int allow_zip64_end)
{
    uint8_t tail[22 + 20 + 56];
    uint64_t entries, cdsize, cdoff;
    size_t span = fsz < 65535u + 22u ? (size_t)fsz : 65535u + 22u, k = 0;
    if (fsz < 22 || span > CD_CHUNK || plat_fs_pread(f, fsz - span, buf, span) != MP_OK)
        return MP_E_FORMAT;
    for (k = span - 22 + 1; k-- > 0;)
        if (le32(buf + k) == 0x06054b50u && k + 22 + le16(buf + k + 20) == span)
            break;
    if (k == (size_t)-1 || span < 22)
        return MP_E_FORMAT;
    memcpy(tail, buf + k, 22);
    entries = le16(tail + 10);
    cdsize = le32(tail + 12);
    cdoff = le32(tail + 16);
    if (le16(tail + 4) != 0 || le16(tail + 6) != 0 || le16(tail + 8) != le16(tail + 10))
        return MP_E_FORMAT;   /* one disk only */
    if (entries == 0xffffu || cdsize == 0xffffffffu || cdoff == 0xffffffffu) {   /* zip64 end records (the game's assets.zip) */
        uint64_t eocd = fsz - span + k;
        uint8_t z[56];
        if (!allow_zip64_end || eocd < 20 + 56 || plat_fs_pread(f, eocd - 20, z, 20) != MP_OK || le32(z) != 0x07064b50u)
            return MP_E_FORMAT;
        uint64_t zpos = le64(z + 8);
        if (zpos > eocd - 56 || plat_fs_pread(f, zpos, z, 56) != MP_OK || le32(z) != 0x06064b50u)
            return MP_E_FORMAT;
        entries = le64(z + 32);
        cdsize = le64(z + 40);
        cdoff = le64(z + 48);
    }
    if (cdoff > fsz || cdsize > fsz - cdoff || entries > cdsize / 46u + 1u)
        return MP_E_FORMAT;
    uint64_t pos = cdoff, end = cdoff + cdsize;
    size_t have = 0, at = 0;
    for (uint64_t i = 0; i < entries; i++) {
        zent e;
        if (have - at < 46) {   /* refill from this entry on */
            size_t want = end - pos < CD_CHUNK ? (size_t)(end - pos) : CD_CHUNK;
            if (want < 46 || plat_fs_pread(f, pos, buf, want) != MP_OK)
                return MP_E_FORMAT;
            have = want;
            at = 0;
        }
        const uint8_t *p = buf + at;
        if (le32(p) != 0x02014b50u)
            return MP_E_FORMAT;
        size_t nlen = le16(p + 28), elen = le16(p + 30), clen = le16(p + 32), total = 46 + nlen + elen + clen;
        if (have - at < total) {
            size_t want = end - pos < CD_CHUNK ? (size_t)(end - pos) : CD_CHUNK;
            if (total > want || total > CD_CHUNK || plat_fs_pread(f, pos, buf, want) != MP_OK)
                return MP_E_FORMAT;
            have = want;
            at = 0;
            p = buf;
        }
        e.flags = le16(p + 8);
        e.method = le16(p + 10);
        e.crc = le32(p + 16);
        e.csize = le32(p + 20);
        e.usize = le32(p + 24);
        e.lho = le32(p + 42);
        size_t cp = nlen < NAME_MAX_ - 1 ? nlen : NAME_MAX_ - 1;
        memcpy(e.name, p + 46, cp);
        e.name[cp] = 0;
        int r = cb(ctx, (const char *)p + 46, nlen, &e);
        if (r != MP_OK)
            return r;
        at += total;
        pos += total;
    }
    return MP_OK;
}

/* the bytes of one entry (stored or deflated) into out (at most cap), CRC checked; MP_OK with *n, or MP_E_FORMAT / MP_E_LIMIT / MP_E_IO */
static int zip_read(const plat_fh *f, uint64_t fsz, const zent *e, uint8_t *tmp, size_t tmpcap, uint8_t *out, size_t cap, size_t *n)
{
    uint8_t h[30];
    if (e->flags & 1u || e->csize == 0xffffffffu || e->usize == 0xffffffffu || e->lho == 0xffffffffu || e->usize > cap)
        return MP_E_LIMIT;
    if (e->lho > fsz || fsz - e->lho < 30 || plat_fs_pread(f, e->lho, h, 30) != MP_OK || le32(h) != 0x04034b50u)
        return MP_E_FORMAT;
    uint64_t data = (uint64_t)e->lho + 30 + le16(h + 26) + le16(h + 28);
    if (data > fsz || e->csize > fsz - data)
        return MP_E_FORMAT;
    if (e->method == 0) {
        if (e->csize != e->usize)
            return MP_E_FORMAT;
        if (e->usize && plat_fs_pread(f, data, out, e->usize) != MP_OK)
            return MP_E_FORMAT;
    } else if (e->method == 8) {
        if (e->csize > tmpcap || (e->csize && plat_fs_pread(f, data, tmp, e->csize) != MP_OK))
            return MP_E_FORMAT;
        inf s = { tmp, e->csize, 0, 0, 0, out, e->usize, 0 };
        if (inflate_raw(&s) != 0 || s.outcnt != e->usize)
            return MP_E_FORMAT;
    } else
        return MP_E_FORMAT;
    if (crc32_of(0, out, e->usize) != e->crc)
        return MP_E_FORMAT;
    *n = e->usize;
    return MP_OK;
}

/* ---------------------------------------------------------------- the builder */

typedef struct rxe { zent z; int ok; } rxe;

typedef struct want { char name[NAME_MAX_]; zent e; int found; } want;

typedef struct art {
    const mp_log *log;
    char out[PLAT_PATH_MAX];       /* the stage folder, <out>.new */
    char path[PLAT_PATH_MAX];
    unsigned puts, built, left_out, bodies, ports;
    int tags;                      /* game 1.0.9: raw parts with tags, else MOMI's cosmetics file */
    int modded, has_manifest;
    plat_fh rx, game;
    uint64_t rx_size, game_size;
    uint32_t nrx, order[MP_ART_MAX_FILES];
    rxe rxs[MP_ART_MAX_FILES];
    want wants[WANT_MAX];
    unsigned nwant;
    zent game_manifest;
    uint8_t cd[CD_CHUNK];
    uint8_t file[FILE_MAX], tmp[1u << 20];   /* an entry's bytes (set or game); the deflated bytes of a game entry (stored ones need no room) */
    uint8_t out_png[PX_MAX * 4u + (PX_MAX * 4u / 65535u + 3u) * 5u + 4096u];
    uint32_t px[5][PX_MAX];
    uint32_t kx[PX_MAX];
    uint8_t icon[4][ICON_MAX];
    size_t icon_len[4];
    unsigned nicon;
    const char *icon_key[4];
    char cos[512 * 1024], assets[128 * 1024], art_own[64 * 1024], kids[4 * 1024], ports_t[8 * 1024];   /* a table is written in one file next to head: under tmp */
    size_t ncos, nassets, nown, nkids, nports;
} art;

#define SAY(a, lvl, ...) mp_logf((a)->log, lvl, "[ART] " __VA_ARGS__)
#define LEFT_OUT(a, rel, ...) do { (a)->left_out++; char why_[200]; snprintf(why_, sizeof why_, __VA_ARGS__); SAY(a, MP_LOG_WARN, "LEFT OUT %s: %s", rel, why_); } while (0)

static int app(char *buf, size_t cap, size_t *len, const char *fmt, ...)
#if defined(__GNUC__) || defined(__clang__)
    __attribute__((format(printf, 4, 5)))
#endif
    ;
static int app(char *buf, size_t cap, size_t *len, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf + *len, cap - *len, fmt, ap);
    va_end(ap);
    if (n < 0 || (size_t)n >= cap - *len)
        return MP_E_LIMIT;
    *len += (size_t)n;
    return MP_OK;
}

/* ---- the received set ---- */

static int player_ok(const char *n);

static int rx_name_ok(const char *n)
{
    char t[NAME_MAX_];
    char *p[4];
    unsigned np = 0;
    size_t len = strlen(n);
    if (len == 0 || len >= NAME_MAX_ - 1)
        return 0;
    memcpy(t, n, len + 1);
    p[np++] = t;
    for (char *c = t; *c; c++) {
        if ((unsigned char)*c < 0x20 || (unsigned char)*c > 0x7e || *c == '\\' || *c == ':')
            return 0;
        if (*c == '/') {
            *c = 0;
            if (np == 4)
                return 0;
            p[np++] = c + 1;
        }
    }
    for (unsigned i = 0; i < np; i++)
        if (!*p[i] || strcmp(p[i], ".") == 0 || strcmp(p[i], "..") == 0)
            return 0;
    if (strcmp(p[0], "teile") == 0 && np == 4) {
        const art_teil *t_ = NULL;
        for (size_t i = 0; i < ART_NTEILE; i++)
            if (strcmp(ART_TEILE[i].art, p[1]) == 0)
                t_ = &ART_TEILE[i];
        size_t l2 = strlen(p[2]), l3 = strlen(p[3]);
        if (!t_ || l2 > 20)
            return 0;
        for (size_t i = 0; i < l2; i++)
            if (!((p[2][i] >= 'a' && p[2][i] <= 'z') || (p[2][i] >= '0' && p[2][i] <= '9') || p[2][i] == '_'))
                return 0;
        if (strcmp(p[3], "teil.toml") == 0)
            return 1;
        if (l3 < 5 || strcmp(p[3] + l3 - 4, ".png") != 0)
            return 0;
        for (unsigned i = 0; i < t_->nb; i++)
            if (strlen(t_->bilder[i].name) == l3 - 4 && memcmp(t_->bilder[i].name, p[3], l3 - 4) == 0)
                return 1;
        return 0;
    }
    if (strcmp(p[0], "koerper") == 0 && np == 3) {
        size_t l = strlen(p[2]);
        if (!player_ok(p[1]))
            return 0;
        for (size_t i = 0; i < ART_NBODY; i++)
            if (l == strlen(ART_BODY[i].name) + 4 && memcmp(p[2], ART_BODY[i].name, l - 4) == 0 && strcmp(p[2] + l - 4, ".png") == 0)
                return 1;
        return 0;
    }
    if (strcmp(p[0], "kinder") == 0 && np == 2) {
        size_t l = strlen(p[1]);
        for (size_t i = 0; i < ART_NLOOKS; i++)
            if (l == strlen(ART_LOOKS[i]) + 4 && memcmp(p[1], ART_LOOKS[i], l - 4) == 0 && strcmp(p[1] + l - 4, ".png") == 0)
                return 1;
        return 0;
    }
    if (strcmp(p[0], "portraets") == 0 && np == 3)
        return player_ok(p[1]) && (strcmp(p[2], "portraet.png") == 0 || strcmp(p[2], "foto.png") == 0);
    return 0;
}

static int player_ok(const char *n)   /* tools/art_build.py player_ok, plain ASCII only (the set check demands it) */
{
    size_t l = strlen(n);
    static const char *const dev[] = { "con", "prn", "aux", "nul" };
    if (l < 1 || l > 32 || n[0] == ' ' || n[l - 1] == ' ')
        return 0;
    for (size_t i = 0; i < l; i++) {
        char c = n[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == ' ' || c == '-' || c == '_'))
            return 0;
    }
    char stem[40];   /* the part before the first dot: no dot is allowed, so the whole name, lower case */
    for (size_t i = 0; i <= l; i++)
        stem[i] = n[i] >= 'A' && n[i] <= 'Z' ? (char)(n[i] + 32) : n[i];
    for (unsigned i = 0; i < 4; i++)
        if (strcmp(stem, dev[i]) == 0)
            return 0;
    if ((strncmp(stem, "com", 3) == 0 || strncmp(stem, "lpt", 3) == 0) && l == 4 && stem[3] >= '0' && stem[3] <= '9')
        return 0;
    return 1;
}

typedef struct rx_ctx { art *a; unsigned n; uint64_t total; } rx_ctx;

static int rx_cb(void *ctx, const char *name, size_t nlen, const zent *e)
{
    rx_ctx *c = ctx;
    art *a = c->a;
    if (c->n >= MP_ART_MAX_FILES || nlen >= NAME_MAX_ - 1 || strlen(e->name) != nlen)
        return MP_E_FORMAT;   /* more entries than a set may have, or a name with a NUL in it */
    (void)name;
    if (!rx_name_ok(e->name) || (e->flags & 1u) || e->method != 0 || e->csize != e->usize || e->usize > FILE_MAX)
        return MP_E_FORMAT;
    c->total += e->usize;
    if (c->total > MP_ART_MAX_SET)
        return MP_E_FORMAT;
    for (unsigned i = 0; i < c->n; i++)
        if (strcmp(a->rxs[i].z.name, e->name) == 0)
            return MP_E_FORMAT;   /* one name twice */
    a->rxs[c->n].z = *e;
    a->rxs[c->n].ok = 1;
    c->n++;
    return MP_OK;
}

/* sort order of Python's sorted(Path): component by component, so '/' counts lowest */
static int path_cmp(const char *x, const char *y)
{
    for (;; x++, y++) {
        unsigned char a = (unsigned char)(*x == '/' ? 0 : *x), b = (unsigned char)(*y == '/' ? 0 : *y);
        if (a != b)
            return a < b ? -1 : 1;
        if (!*x)
            return 0;
    }
}

static const char *part_of(const char *n, unsigned k, size_t *len)   /* the k-th component of n */
{
    while (k--) {
        n = strchr(n, '/');
        if (!n)
            return NULL;
        n++;
    }
    const char *e = strchr(n, '/');
    *len = e ? (size_t)(e - n) : strlen(n);
    return n;
}

static int rx_read(art *a, unsigned idx, size_t *n)
{
    return zip_read(&a->rx, a->rx_size, &a->rxs[idx].z, a->tmp, sizeof a->tmp, a->file, sizeof a->file, n);
}

/* the whole set is checked before anything is built (unpack_received): sizes, CRC, names, players, pictures' headers, pixels */
static int rx_check(art *a)
{
    uint64_t pixels = 0;
    char players[2][2][40];
    unsigned np[2] = { 0, 0 };
    for (unsigned i = 0; i < a->nrx; i++) {
        const char *n = a->rxs[i].z.name;
        size_t len, got;
        if (strncmp(n, "koerper/", 8) == 0 || strncmp(n, "portraets/", 10) == 0) {
            unsigned kind = n[0] == 'k' ? 0 : 1;
            const char *pl = part_of(n, 1, &len);
            unsigned j = 0;
            for (; j < np[kind]; j++)
                if (strlen(players[kind][j]) == len && memcmp(players[kind][j], pl, len) == 0)
                    break;
            if (j == np[kind]) {
                if (np[kind] == MP_ART_MAX_PLAYERS || len >= sizeof players[0][0])
                    return MP_E_FORMAT;
                memcpy(players[kind][j], pl, len);
                players[kind][j][len] = 0;
                np[kind]++;
            }
        }
        if (rx_read(a, i, &got) != MP_OK || got != a->rxs[i].z.usize)
            return MP_E_FORMAT;
        len = strlen(n);
        if (len > 4 && strcmp(n + len - 4, ".png") == 0) {
            if (got < 33 || memcmp(a->file, "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR", 16) != 0)
                return MP_E_FORMAT;
            pixels += (uint64_t)be32(a->file + 16) * be32(a->file + 20);
            if (pixels > MP_ART_MAX_PIXELS)
                return MP_E_FORMAT;
        }
    }
    return MP_OK;
}

/* ---- the game's archive ---- */

typedef struct gctx { art *a; } gctx;

static int game_cb(void *ctx, const char *name, size_t nlen, const zent *e)
{
    art *a = ((gctx *)ctx)->a;
    const char *base = name, *end = name + nlen;
    for (const char *c = name; c < end; c++)
        if (*c == '/')
            base = c + 1;
    size_t bl = (size_t)(end - base);
    if (bl == 13 && memcmp(name, "manifest.toml", 13) == 0 && nlen == 13)
        a->has_manifest = 1;
    static const char tables[] = "data_files/animation/player_asset_parts.json";
    if (nlen >= sizeof tables - 1 && memcmp(end - (sizeof tables - 1), tables, sizeof tables - 1) == 0)
        a->tags = -1;   /* the outfit tables are there: game 1.0.8 */
    for (unsigned i = 0; i < a->nwant; i++)
        if (strlen(a->wants[i].name) == bl && memcmp(a->wants[i].name, base, bl) == 0) {
            a->wants[i].e = *e;
            a->wants[i].found = 1;   /* the last of equal names wins, as the dict of art_build.py Game.get */
        }
    return MP_OK;
}

static void add_want(art *a, const char *fmt, const char *s)
{
    if (a->nwant < WANT_MAX)
        snprintf(a->wants[a->nwant++].name, NAME_MAX_, fmt, s);
}

static int game_open(art *a, const char *game_dir)
{
    char p[PLAT_PATH_MAX];
    static const char *const names[2] = { "assets.zip", "assets.bak.zip" };
    int have[2] = { 0, 0 };
    for (int i = 0; i < 2; i++) {
        snprintf(p, sizeof p, "%s/%s", game_dir, names[i]);
        plat_stamp st;
        have[i] = plat_file_stamp(p, &st) == MP_OK;
    }
    for (size_t i = 0; i < ART_NTEILE; i++) {
        add_want(a, "spr_ui_item_wearable_%s.png", ART_TEILE[i].symbol);
        add_want(a, "spr_ui_item_wearable_%s_outline.png", ART_TEILE[i].symbol);
        add_want(a, "spr_ui_item_wearable_%s_asset.png", ART_TEILE[i].symbol);
        add_want(a, "spr_ui_item_wearable_%s_body.png", ART_TEILE[i].symbol);
        add_want(a, "spr_ui_item_wearable_%s_merged.png", ART_TEILE[i].symbol);
        add_want(a, "spr_ui_item_wearable_%s_merged_outline.png", ART_TEILE[i].symbol);
    }
    add_want(a, "%s.png", ART_BODY_LUT);
    for (size_t i = 0; i < ART_NBODY; i++)
        add_want(a, "spr_player_base_%s.png", ART_BODY[i].name);
    /* the vanilla assets.zip has no root manifest.toml; with MOMI's marker it is modded and the original is assets.bak.zip */
    for (int pass = 0; pass < 2; pass++) {
        int which = pass == 0 ? 0 : 1;
        if (!have[which])
            continue;
        snprintf(p, sizeof p, "%s/%s", game_dir, names[which]);
        for (unsigned i = 0; i < a->nwant; i++)
            a->wants[i].found = 0;
        a->has_manifest = 0;
        a->tags = 0;
        plat_fs_close(&a->game);
        gctx g = { a };
        if (plat_fs_open(&a->game, p, PLAT_FS_READ) != MP_OK || plat_fs_size(&a->game, &a->game_size) != MP_OK
            || cd_walk(&a->game, a->game_size, a->cd, game_cb, &g, 1) != MP_OK) {
            plat_fs_close(&a->game);
            continue;
        }
        if (which == 0 && a->has_manifest && have[1])
            continue;   /* modded: its backup is the original */
        a->tags = a->tags == -1 ? 0 : 1;
        return MP_OK;
    }
    return MP_E_FORMAT;
}

static int game_get(art *a, const char *name, uint8_t *out, size_t cap, size_t *n)
{
    for (unsigned i = 0; i < a->nwant; i++)
        if (strcmp(a->wants[i].name, name) == 0)
            return a->wants[i].found ? zip_read(&a->game, a->game_size, &a->wants[i].e, a->tmp, sizeof a->tmp, out, cap, n) : MP_E_AGAIN;
    return MP_E_AGAIN;
}

/* ---- output ---- */

static void hex16(char out[17])
{
    static const char d[] = "0123456789abcdef";
    uint8_t r[8];
    if (plat_random(r, sizeof r) != MP_OK)
        memset(r, 0x5a, sizeof r);
    for (int i = 0; i < 8; i++) {
        out[2 * i] = d[r[i] >> 4];
        out[2 * i + 1] = d[r[i] & 15];
    }
    out[16] = 0;
}

static int put_file(art *a, const char *rel, const void *data, size_t len, int counted)
{
    char p[PLAT_PATH_MAX];
    if (counted && ++a->puts > MAX_PUT)
        return MP_E_LIMIT;
    if (snprintf(p, sizeof p, "%s/%s", a->out, rel) >= (int)sizeof p)
        return MP_E_LIMIT;
    for (char *c = p + strlen(a->out) + 1; *c; c++)
        if (*c == '/') {
            *c = 0;
            if (plat_fs_mkdir(p) != MP_OK)
                return MP_E_IO;
            *c = '/';
        }
    return plat_file_write_atomic(p, data, len, 0) == MP_OK ? MP_OK : MP_E_IO;
}

/* an animation meta as tools/art_build.py meta(): off = NULL or two TOML values */
static int meta_text(char *buf, size_t cap, unsigned w, unsigned h, const char *atlas, unsigned n, const char *oh, const char *ov, const char *tag, const char *id)
{
    char idb[17];
    size_t len = 0;
    if (!id) {
        hex16(idb);
        id = idb;
    }
    int r = app(buf, cap, &len, "[meta_properties]\nid = \"%s\"\nasset_kind = \"Animation\"\n\n[asset_properties]\nframe_size = [%u, %u]\n", id, w, h);
    if (r == MP_OK && n > 1)
        r = app(buf, cap, &len, "frame_len = %u\nduration = 0.025\n", n);
    if (r == MP_OK)
        r = app(buf, cap, &len, "atlas = \"%s\"\n", atlas);
    if (r == MP_OK && tag)
        r = app(buf, cap, &len, "tags = [\"%s\"]\n", tag);
    if (r == MP_OK && oh)
        r = app(buf, cap, &len, "\n[asset_properties.offset]\nhorizontal = %s\nvertical = %s\n", oh, ov);
    return r;
}

static int put_png(art *a, const char *rel, unsigned w, unsigned h, const uint32_t *px)
{
    size_t n = mp_art_png_encode(w, h, px, a->out_png, sizeof a->out_png);
    return n ? put_file(a, rel, a->out_png, n, 1) : MP_E_LIMIT;
}

static int put_meta(art *a, const char *rel, unsigned w, unsigned h, const char *atlas, unsigned n, const char *oh, const char *ov, const char *tag, const char *id)
{
    char t[1024];
    return meta_text(t, sizeof t, w, h, atlas, n, oh, ov, tag, id) == MP_OK ? put_file(a, rel, t, strlen(t), 1) : MP_E_LIMIT;
}

/* ---- a picture of the set (or the game) as RGBA ---- */

static const char *rx_pic(art *a, unsigned idx, unsigned ew, unsigned eh, unsigned mw, unsigned mh, uint32_t *px, unsigned *w, unsigned *h)
{
    size_t n;
    if (rx_read(a, idx, &n) != MP_OK)
        return "the picture cannot be read";
    return mp_art_png_decode(a->file, n, ew, eh, mw, mh, px, PX_MAX, w, h);
}

/* tools/art_build.py solid(): a pixel is there (opaque) or not */
static void solid(uint32_t *px, size_t n)
{
    for (size_t i = 0; i < n; i++)
        px[i] = (px[i] >> 24) == 0 ? 0u : (px[i] & 0x00ffffffu) | 0xff000000u;
}

/* the distinct opaque colours of px (as r<<16|g<<8|b, sorted ascending) added to cols; 0 when more than max */
static int add_colours(uint32_t *cols, unsigned *nc, unsigned max, const uint32_t *px, size_t n, int skip_black)
{
    for (size_t i = 0; i < n; i++) {
        if (px[i] >> 24 == 0)
            continue;
        uint32_t c = (px[i] & 255u) << 16 | ((px[i] >> 8) & 255u) << 8 | ((px[i] >> 16) & 255u);
        if (skip_black && c == 0)
            continue;
        unsigned lo = 0, hi = *nc;
        while (lo < hi) {
            unsigned mid = (lo + hi) / 2;
            if (cols[mid] < c) lo = mid + 1; else hi = mid;
        }
        if (lo < *nc && cols[lo] == c)
            continue;
        if (*nc >= max)
            return 0;
        memmove(cols + lo + 1, cols + lo, (*nc - lo) * sizeof *cols);
        cols[lo] = c;
        (*nc)++;
    }
    return 1;
}

/* ---- the groups of the sorted set ---- */

static int group_end(const art *a, unsigned from, unsigned depth)   /* first entry after the group that shares the first depth components */
{
    unsigned i = from + 1;
    size_t len;
    const char *last = part_of(a->rxs[a->order[from]].z.name, depth - 1, &len);
    size_t prefix = (size_t)(last - a->rxs[a->order[from]].z.name) + len;
    while (i < a->nrx && strncmp(a->rxs[a->order[i]].z.name, a->rxs[a->order[from]].z.name, prefix) == 0 && a->rxs[a->order[i]].z.name[prefix] == '/')
        i++;
    return (int)i;
}

static int find_rx(art *a, unsigned from, unsigned to, const char *file, size_t flen)
{
    for (unsigned i = from; i < to; i++) {
        const char *n = a->rxs[a->order[i]].z.name;
        size_t l = strlen(n), base = l;
        while (base > 0 && n[base - 1] != '/')
            base--;
        if (l - base == flen && memcmp(n + base, file, flen) == 0)
            return (int)a->order[i];
    }
    return -1;
}

/* a text of the host's teil.toml: name = "..." and kategorie = "..." on two lines, nothing else */
static int teil_toml(const uint8_t *t, size_t n, char *name, size_t ncap, char *cat, size_t ccap)
{
    char *dst[2] = { name, cat };
    size_t cap[2] = { ncap, ccap }, i = 0;
    static const char *const key[2] = { "name = \"", "kategorie = \"" };
    for (int k = 0; k < 2; k++) {
        size_t kl = strlen(key[k]), o = 0;
        if (n - i < kl || memcmp(t + i, key[k], kl) != 0)
            return 0;
        i += kl;
        for (;; i++) {
            if (i >= n || t[i] < 0x20 || t[i] == 0x7f)
                return 0;
            if (t[i] == '"')
                break;
            if (t[i] == '\\') {
                if (++i >= n || (t[i] != '"' && t[i] != '\\'))
                    return 0;
            }
            if (o + 1 >= cap[k])
                return 0;
            dst[k][o++] = (char)t[i];
        }
        dst[k][o] = 0;
        i++;
        if (i >= n || t[i] != '\n')
            return 0;
        i++;
    }
    return i == n;
}

/* printable as this builder knows it: ASCII, Latin letters, typographic quotes; at most 40 characters (art_build.py: isprintable) */
static int name_ok(const char *s)
{
    unsigned chars = 0;
    for (const unsigned char *c = (const unsigned char *)s; *c;) {
        uint32_t cp;
        if (*c < 0x80) { cp = *c; c++; }
        else if ((*c & 0xe0) == 0xc0 && (c[1] & 0xc0) == 0x80) { cp = (uint32_t)(*c & 0x1f) << 6 | (c[1] & 0x3f); c += 2; if (cp < 0x80) return 0; }
        else if ((*c & 0xf0) == 0xe0 && (c[1] & 0xc0) == 0x80 && (c[2] & 0xc0) == 0x80) { cp = (uint32_t)(*c & 0x0f) << 12 | (uint32_t)(c[1] & 0x3f) << 6 | (c[2] & 0x3f); c += 3; if (cp < 0x800) return 0; }
        else return 0;
        if (!((cp >= 0x20 && cp <= 0x7e) || (cp >= 0xc0 && cp <= 0x17f && cp != 0xd7 && cp != 0xf7) || cp == 0x2018 || cp == 0x2019 || cp == 0x201c || cp == 0x201d))
            return 0;
        chars++;
    }
    return chars >= 1 && chars <= 40;
}

static void tq(char *dst, size_t cap, const char *s)   /* a TOML basic string of s (printable text, checked) */
{
    size_t o = 0;
    dst[o++] = '"';
    for (; *s && o + 3 < cap; s++) {
        if (*s == '"' || *s == '\\')
            dst[o++] = '\\';
        dst[o++] = *s;
    }
    dst[o++] = '"';
    dst[o] = 0;
}

static int load_icons(art *a, const char *sym)
{
    static const char *const one[2] = { "ui", "outline" }, *const four[4] = { "asset", "body", "merged", "merged_outline" };
    char n[NAME_MAX_ + 40];
    size_t len;
    a->nicon = 0;
    for (int pass = 0; pass < 2; pass++) {
        unsigned want = pass == 0 ? 2 : 4, got = 0;
        for (unsigned k = 0; k < want; k++) {
            if (pass == 0)
                snprintf(n, sizeof n, k == 0 ? "spr_ui_item_wearable_%s.png" : "spr_ui_item_wearable_%s_outline.png", sym);
            else
                snprintf(n, sizeof n, "spr_ui_item_wearable_%s_%s.png", sym, four[k]);
            if (game_get(a, n, a->icon[k], ICON_MAX, &len) != MP_OK)
                break;
            a->icon_len[k] = len;
            a->icon_key[k] = pass == 0 ? one[k] : four[k];
            got++;
        }
        if (got == want) {
            a->nicon = want;
            return MP_OK;
        }
    }
    return MP_E_AGAIN;
}

/* ---- wardrobe parts ---- */

static int do_part(art *a, unsigned from, unsigned to, const art_teil *t, const char *name_dir)
{
    char cid[64], name[128], cat[48], qn[200], qc[96], rel[200];
    uint32_t cols[MAX_COLOURS];
    unsigned nc = 0, w, h, ni = 0, idx[4];
    int toml_idx = find_rx(a, from, to, "teil.toml", 9);
    snprintf(cid, sizeof cid, ART_PREFIX "%s_%s", t->slot, name_dir);
    snprintf(rel, sizeof rel, "teile/%s/%s", t->art, name_dir);
    for (unsigned b = 0; b < t->nb; b++) {
        char f[48];
        snprintf(f, sizeof f, "%s.png", t->bilder[b].name);
        int i = find_rx(a, from, to, f, strlen(f));
        idx[b] = i < 0 ? ~0u : (unsigned)i;
        ni += i >= 0;
    }
    if (!ni) {
        LEFT_OUT(a, rel, "no picture");
        return MP_OK;
    }
    if (a->puts + PART_PUTS > MAX_PUT - RESERVE_PUTS || a->ncos + PART_COS > sizeof a->cos || a->nassets + PART_ASSETS > sizeof a->assets
        || a->nown + PART_OWN > sizeof a->art_own) {
        LEFT_OUT(a, rel, "the build is full: at most %u files in all", MAX_PUT);
        return MP_OK;
    }
    snprintf(name, sizeof name, "%s", name_dir);
    snprintf(cat, sizeof cat, "%s", t->cats[0]);
    if (toml_idx >= 0) {
        size_t n;
        if (a->rxs[toml_idx].z.usize > 4096) {
            LEFT_OUT(a, rel, "teil.toml is larger than 4 KB");
            return MP_OK;
        }
        if (rx_read(a, (unsigned)toml_idx, &n) != MP_OK || !teil_toml(a->file, n, name, sizeof name, cat, sizeof cat) || !name_ok(name)) {
            LEFT_OUT(a, rel, "teil.toml: name must be text, at most 40 characters, in the form the host writes it");
            return MP_OK;
        }
        unsigned k = 0;
        for (; k < t->ncats; k++)
            if (strcmp(cat, t->cats[k]) == 0)
                break;
        if (k == t->ncats) {
            LEFT_OUT(a, rel, "teil.toml: kategorie is not one of this kind's");
            return MP_OK;
        }
    }
    for (unsigned b = 0; b < t->nb; b++) {
        if (idx[b] == ~0u)
            continue;
        const art_bild *bi = &t->bilder[b];
        const char *why = rx_pic(a, idx[b], (unsigned)bi->w * bi->n, bi->h, 0, 0, a->px[b], &w, &h);
        if (why) {
            LEFT_OUT(a, rel, "%s.png: %s", bi->name, why);
            return MP_OK;
        }
        solid(a->px[b], (size_t)w * h);
        if (!add_colours(cols, &nc, ART_MAX_COLOURS, a->px[b], (size_t)w * h, 1)) {
            LEFT_OUT(a, rel, "more than %u colours (black aside)", (unsigned)ART_MAX_COLOURS);
            return MP_OK;
        }
    }
    if (load_icons(a, t->symbol) != MP_OK) {
        LEFT_OUT(a, rel, "the game has no wardrobe icon of %s", t->symbol);
        return MP_OK;
    }
    uint32_t lut[2 * 256];
    for (unsigned i = 0; i < 2 * 256; i++)
        lut[i] = 0xff000000u;
    for (unsigned i = 0; i < nc; i++)   /* the key: the red channel is the palette row (black is row 0), column 1 is hers */
        lut[2 * (i + 1)] = lut[2 * (i + 1) + 1] = 0xff000000u | (cols[i] & 255u) << 16 | ((cols[i] >> 8) & 255u) << 8 | (cols[i] >> 16);
    tq(qn, sizeof qn, name);
    tq(qc, sizeof qc, cat);
    char P[160], U[160], p[300], ids[4][17];
    snprintf(P, sizeof P, "animations/Player/%s", MP_ART_MOD);
    snprintf(U, sizeof U, "animations/UI/%s", MP_ART_MOD);
    for (unsigned k = 0; k < 4; k++)
        hex16(ids[k]);
    int r = MP_OK;
    for (unsigned b = 0; b < t->nb && r == MP_OK; b++) {
        if (idx[b] == ~0u)
            continue;
        const art_bild *bi = &t->bilder[b];
        size_t npx = (size_t)bi->w * bi->n * bi->h;
        for (size_t i = 0; i < npx; i++) {
            uint32_t c = a->px[b][i], rgb = (c & 255u) << 16 | ((c >> 8) & 255u) << 8 | ((c >> 16) & 255u);
            unsigned lo = 0, hi = nc;
            if (c >> 24 == 0) { a->kx[i] = 0; continue; }
            while (lo < hi && rgb) {
                unsigned mid = (lo + hi) / 2;
                if (cols[mid] < rgb) lo = mid + 1; else hi = mid;
            }
            a->kx[i] = 0xff000000u | (rgb ? lo + 1 : 0);   /* the key is the red channel: the palette row of the colour */
        }
        if (a->tags)
            snprintf(p, sizeof p, "%s/spr_%s_%s.png", P, cid, bi->name);
        else
            snprintf(p, sizeof p, "images/%s/%s.png", cid, bi->name);
        r = put_png(a, p, (unsigned)bi->w * bi->n, bi->h, a->kx);
        if (r == MP_OK && a->tags) {
            char tag[160];
            snprintf(p, sizeof p, "%s/spr_%s_%s.meta.toml", P, cid, bi->name);
            snprintf(tag, sizeof tag, "outfit=%s,%s", cid, bi->name);
            r = put_meta(a, p, bi->w, bi->h, "Player", bi->n, "\"Left\"", "\"Top\"", tag, NULL);
        }
    }
    if (r == MP_OK) {
        if (a->tags)
            snprintf(p, sizeof p, "%s/spr_%s_lut.png", P, cid);
        else
            snprintf(p, sizeof p, "images/%s/lut.png", cid);
        r = put_png(a, p, 2, 256, lut);
    }
    if (r == MP_OK && a->tags) {
        snprintf(p, sizeof p, "%s/spr_%s_lut.meta.toml", P, cid);
        r = put_meta(a, p, 2, 256, "Player", 1, "\"Middle\"", "\"Middle\"", NULL, NULL);
    }
    for (unsigned k = 0; k < a->nicon && r == MP_OK; k++) {   /* the icons: the game's own bytes; a tag names its outline picture's meta id (1.0.9) */
        const int one = a->nicon == 2;
        char nm[160];
        if (one)
            snprintf(nm, sizeof nm, k == 0 ? "ui_item_wearable_%s" : "%s_outline", cid);
        else
            snprintf(nm, sizeof nm, "ui_item_wearable_%s_%s", cid, a->icon_key[k]);
        if (!a->tags) {
            snprintf(p, sizeof p, "images/%s/icon_%s.png", cid, a->icon_key[k]);
            r = put_file(a, p, a->icon[k], a->icon_len[k], 1);
            continue;
        }
        snprintf(p, sizeof p, "%s/spr_%s.png", U, nm);
        r = put_file(a, p, a->icon[k], a->icon_len[k], 1);
        if (r == MP_OK) {
            char tag[48], *tp = NULL;
            if (one ? k == 0 : k == 2) {
                snprintf(tag, sizeof tag, "outline=%s", ids[one ? 1 : 3]);
                tp = tag;
            }
            snprintf(p, sizeof p, "%s/spr_%s.meta.toml", U, nm);
            r = put_meta(a, p, 18, 18, "UI", 1, "9.0", "9.0", tp, ids[k]);
        }
    }
    if (r != MP_OK)
        return r;
    if (a->tags)
        r = app(a->assets, sizeof a->assets, &a->nassets, "[%s]\nname = %s\nlut = \"spr_%s_lut\"\nui_slot = \"%s\"\nui_sub_category = %s\ndefault_unlocked = true\n\n", cid, qn, cid, t->slot, qc);
    else {
        char sp[2048], ui[1024];
        size_t ls = 0, lu = 0;
        for (unsigned b = 0; b < t->nb && r == MP_OK; b++)
            if (idx[b] != ~0u)
                r = app(sp, sizeof sp, &ls, "%s%s = \"images/%s/%s.png\"", ls ? ", " : "", t->bilder[b].name, cid, t->bilder[b].name);
        for (unsigned k = 0; k < a->nicon && r == MP_OK; k++)
            r = app(ui, sizeof ui, &lu, "%s%s = \"images/%s/icon_%s.png\"", lu ? ", " : "", a->icon_key[k], cid, a->icon_key[k]);
        if (r == MP_OK)
            r = app(a->cos, sizeof a->cos, &a->ncos, "[%s]\nname = %s\nui_slot = \"%s\"\nui_sub_category = %s\ndefault_unlocked = true\nlut = \"images/%s/lut.png\"\n"
                    "cosmetic_sprites = { %s }\nui_sprites = { %s }\n\n", cid, qn, t->slot, qc, cid, sp, ui);
    }
    if (r == MP_OK)
        r = app(a->art_own, sizeof a->art_own, &a->nown, "[own.%s]\nkind = \"look\"\n\n", cid);
    if (r == MP_OK)
        a->built++;
    return r;
}

/* ---- her body ---- */

static int skin_rows(art *a, uint8_t rows[SKIN_ROWS], unsigned lh)   /* 0: the game's pictures cannot be read */
{
    memset(rows, 0, SKIN_ROWS);
    unsigned any = 0;
    for (size_t b = 0; b < ART_NBODY; b++) {
        char n[NAME_MAX_];
        size_t len;
        unsigned w, h;
        snprintf(n, sizeof n, "spr_player_base_%s.png", ART_BODY[b].name);
        if (game_get(a, n, a->file, sizeof a->file, &len) != MP_OK || mp_art_png_decode(a->file, len, 0, 0, 4096, 4096, a->kx, PX_MAX, &w, &h))
            return 0;
        for (size_t i = 0; i < (size_t)w * h; i++)
            if (a->kx[i] >> 24 && (a->kx[i] & 255u) < lh && (a->kx[i] & 255u) < SKIN_ROWS) {
                rows[a->kx[i] & 255u] = 1;
                any = 1;
            }
    }
    return (int)any;
}

static int do_body(art *a, unsigned from, unsigned to, const char *player)
{
    char rel[100], f[48], pre[32], qp[100], p[300];
    uint32_t cols[MAX_COLOURS];
    uint8_t crow[MAX_COLOURS];
    unsigned nc = 0, w, h, idx[8], lw = 0, lh = 0;
    snprintf(rel, sizeof rel, "koerper/%s", player);
    if (!player_ok(player)) {
        LEFT_OUT(a, rel, "a body is a folder named like the player (letters, digits, space, - and _)");
        return MP_OK;
    }
    for (size_t b = 0; b < ART_NBODY; b++) {
        snprintf(f, sizeof f, "%s.png", ART_BODY[b].name);
        int i = find_rx(a, from, to, f, strlen(f));
        if (i < 0) {
            LEFT_OUT(a, rel, "%s missing: no half body", f);
            return MP_OK;
        }
        idx[b] = (unsigned)i;
    }
    for (size_t b = 0; b < ART_NBODY; b++) {
        const char *why = rx_pic(a, idx[b], (unsigned)ART_BODY[b].w * ART_BODY[b].n, ART_BODY[b].h, 0, 0, a->px[b], &w, &h);
        if (why) {
            LEFT_OUT(a, rel, "%s.png: %s", ART_BODY[b].name, why);
            return MP_OK;
        }
        solid(a->px[b], (size_t)w * h);
    }
    int keyed = 1, toomany = 0;
    for (size_t b = 0; b < ART_NBODY; b++) {
        size_t n = (size_t)ART_BODY[b].w * ART_BODY[b].n * ART_BODY[b].h;
        for (size_t i = 0; i < n; i++)
            if (a->px[b][i] >> 24 && (a->px[b][i] >> 8 & 0xffffu))
                keyed = 0;   /* g or b set: free colours */
        if (!add_colours(cols, &nc, MAX_COLOURS, a->px[b], n, 0))
            toomany = 1;
    }
    unsigned near_ = 0;
    if (keyed)
        for (unsigned i = 0; i < nc; i++)
            crow[i] = (uint8_t)(cols[i] >> 16);   /* drawn in the key format already: the red channel is the row */
    else {
        uint8_t rows[SKIN_ROWS];
        size_t len;
        if (toomany || nc > ART_MAX_COLOURS) {
            LEFT_OUT(a, rel, "more than %u colours", (unsigned)ART_MAX_COLOURS);
            return MP_OK;
        }
        if (game_get(a, ART_BODY_LUT ".png", a->file, sizeof a->file, &len) != MP_OK || mp_art_png_decode(a->file, len, 0, 0, 4096, 4096, a->kx, PX_MAX, &lw, &lh)) {
            LEFT_OUT(a, rel, "the game's picture " ART_BODY_LUT " cannot be read");
            return MP_OK;
        }
        if (lh > SKIN_ROWS || !skin_rows(a, rows, lh)) {   /* uses a->kx: the lut is read again below */
            LEFT_OUT(a, rel, "the game's body uses no skin colour");
            return MP_OK;
        }
        if (game_get(a, ART_BODY_LUT ".png", a->file, sizeof a->file, &len) != MP_OK || mp_art_png_decode(a->file, len, 0, 0, 4096, 4096, a->kx, PX_MAX, &lw, &lh)) {
            LEFT_OUT(a, rel, "the game's picture " ART_BODY_LUT " cannot be read");
            return MP_OK;
        }
        unsigned best = 0, bestn = 0;   /* the lut column whose skin rows hold most of her colours (the first of equals) */
        for (unsigned c = 0; c < lw; c++) {
            unsigned hit = 0;
            for (unsigned i = 0; i < nc; i++)
                for (unsigned r = 0; r < lh; r++) {
                    uint32_t v = a->kx[(size_t)r * lw + c], rgb = (v & 255u) << 16 | ((v >> 8) & 255u) << 8 | ((v >> 16) & 255u);
                    if (rows[r] && rgb == cols[i]) { hit++; break; }
                }
            if (hit > bestn) { bestn = hit; best = c; }
        }
        for (unsigned i = 0; i < nc; i++) {
            long bd = -1;
            for (unsigned r = 0; r < lh; r++) {
                if (!rows[r])
                    continue;
                uint32_t v = a->kx[(size_t)r * lw + best];
                long dr = (long)(v & 255u) - (long)(cols[i] >> 16), dg = (long)((v >> 8) & 255u) - (long)((cols[i] >> 8) & 255u), db = (long)((v >> 16) & 255u) - (long)(cols[i] & 255u);
                long d = dr * dr + dg * dg + db * db;
                if (bd < 0 || d < bd) { bd = d; crow[i] = (uint8_t)r; }
            }
            uint32_t v = a->kx[(size_t)crow[i] * lw + best];
            if (((v & 255u) << 16 | ((v >> 8) & 255u) << 8 | ((v >> 16) & 255u)) != cols[i])
                near_++;
        }
    }
    unsigned i = 1 + a->bodies;
    snprintf(pre, sizeof pre, "spr_mtb_body_%u", i);
    int r = MP_OK;
    for (size_t b = 0; b < ART_NBODY && r == MP_OK; b++) {
        size_t n = (size_t)ART_BODY[b].w * ART_BODY[b].n * ART_BODY[b].h;
        for (size_t k = 0; k < n; k++) {
            uint32_t c = a->px[b][k], rgb = (c & 255u) << 16 | ((c >> 8) & 255u) << 8 | ((c >> 16) & 255u);
            unsigned lo = 0, hi = nc;
            if (c >> 24 == 0) { a->kx[k] = 0; continue; }
            while (lo < hi) {
                unsigned mid = (lo + hi) / 2;
                if (cols[mid] < rgb) lo = mid + 1; else hi = mid;
            }
            a->kx[k] = 0xff000000u | crow[lo];
        }
        snprintf(p, sizeof p, "animations/Player/%s/%s_%s.png", MP_ART_MOD, pre, ART_BODY[b].name);
        r = put_png(a, p, (unsigned)ART_BODY[b].w * ART_BODY[b].n, ART_BODY[b].h, a->kx);
        if (r == MP_OK) {
            snprintf(p, sizeof p, "animations/Player/%s/%s_%s.meta.toml", MP_ART_MOD, pre, ART_BODY[b].name);
            r = put_meta(a, p, ART_BODY[b].w, ART_BODY[b].h, "Player", ART_BODY[b].n, NULL, NULL, NULL, NULL);
        }
    }
    if (r != MP_OK)
        return r;
    tq(qp, sizeof qp, player);
    r = app(a->art_own, sizeof a->art_own, &a->nown, "[own.body_%u]\nkind = \"body\"\nplayer = %s\nprefix = \"%s\"\nrx = true\n\n", i, qp, pre);
    a->bodies++;
    a->built++;
    if (near_)
        SAY(a, MP_LOG_INFO, "ok %s: %u of %u colours matched to the nearest skin colour", rel, near_, nc);
    return r;
}

/* ---- children and portraits ---- */

static int do_kid(art *a, unsigned idx, const char *look)
{
    char rel[100], nm[64], p[300];
    unsigned w, h;
    snprintf(rel, sizeof rel, "kinder/%s.png", look);
    const char *why = rx_pic(a, idx, ART_KID_W, ART_KID_H, 0, 0, a->px[0], &w, &h);
    if (why) {
        LEFT_OUT(a, rel, "%s", why);
        return MP_OK;
    }
    snprintf(nm, sizeof nm, "spr_mtb_kid_%s", look);
    snprintf(p, sizeof p, "animations/UI/%s/%s.png", MP_ART_MOD, nm);
    int r = put_png(a, p, w, h, a->px[0]);
    if (r == MP_OK) {
        snprintf(p, sizeof p, "animations/UI/%s/%s.meta.toml", MP_ART_MOD, nm);
        r = put_meta(a, p, w, h, "UI", 1, "\"Middle\"", "54.0", NULL, NULL);
    }
    if (r == MP_OK)
        r = app(a->kids, sizeof a->kids, &a->nkids, "[own.%s]\nsprite = \"%s\"\n\n", look, nm);
    a->built++;
    return r;
}

static int do_portrait(art *a, unsigned from, unsigned to, const char *player)
{
    char rel[100], qp[100], p[300], nm[2][40];
    unsigned w[2], h[2];
    int pic[2] = { find_rx(a, from, to, "portraet.png", 12), find_rx(a, from, to, "foto.png", 8) };
    snprintf(rel, sizeof rel, "portraets/%s", player);
    if (!player_ok(player)) {
        LEFT_OUT(a, rel, "a portrait is a folder named like the player (letters, digits, space, - and _)");
        return MP_OK;
    }
    if (pic[0] < 0) {
        LEFT_OUT(a, rel, "portraet.png missing");
        return MP_OK;
    }
    for (int k = 0; k < 2; k++) {   /* decoded into px[0], px[1]: nothing is written before both are fine */
        if (pic[k] < 0)
            continue;
        const char *why = rx_pic(a, (unsigned)pic[k], 0, 0, k ? ART_PHOTO_W : ART_PORTRAIT_W, k ? ART_PHOTO_H : ART_PORTRAIT_H, a->px[k], &w[k], &h[k]);
        if (why) {
            LEFT_OUT(a, rel, "%s.png: %s", k ? "foto" : "portraet", why);
            return MP_OK;
        }
    }
    unsigned i = 1 + a->ports;
    tq(qp, sizeof qp, player);
    char row[400];
    size_t lr = 0;
    int r = app(row, sizeof row, &lr, "[own.%s]\nrx = true\n", qp);
    for (int k = 0; k < 2 && r == MP_OK; k++) {
        if (pic[k] < 0)
            continue;
        snprintf(nm[k], sizeof nm[k], k ? "spr_mtb_photo_%u" : "spr_mtb_portrait_%u", i);
        snprintf(p, sizeof p, "animations/UI/%s/%s.png", MP_ART_MOD, nm[k]);
        r = put_png(a, p, w[k], h[k], a->px[k]);
        if (r == MP_OK) {
            snprintf(p, sizeof p, "animations/UI/%s/%s.meta.toml", MP_ART_MOD, nm[k]);
            r = put_meta(a, p, w[k], h[k], "UI", 1, "0.0", "0.0", NULL, NULL);
        }
        if (r == MP_OK)
            r = app(row, sizeof row, &lr, "%s = \"%s\"\n", k ? "photo" : "portrait", nm[k]);
    }
    if (r == MP_OK)
        r = app(a->ports_t, sizeof a->ports_t, &a->nports, "%s\n", row);
    a->ports++;
    a->built++;
    return r;
}

/* ---- the whole build ---- */

static int sha256_file(const plat_fh *f, uint64_t size, uint8_t *buf, size_t cap, char hex[65])
{
    br_sha256_context c;
    uint8_t d[MP_SHA256_BYTES];
    static const char h16[] = "0123456789abcdef";
    br_sha256_init(&c);
    for (uint64_t off = 0; off < size;) {
        size_t n = size - off < cap ? (size_t)(size - off) : cap;
        if (plat_fs_pread(f, off, buf, n) != MP_OK)
            return MP_E_IO;
        br_sha256_update(&c, buf, n);
        off += n;
    }
    br_sha256_out(&c, d);
    for (int i = 0; i < 32; i++) {
        hex[2 * i] = h16[d[i] >> 4];
        hex[2 * i + 1] = h16[d[i] & 15];
    }
    hex[64] = 0;
    return MP_OK;
}

static int run(art *a, const char *out, mp_art_report *rep)
{
    static const char head[] = "# Built by native/net/artbuild.c from the partner's set (B7, AP-38). Built again by every setup run; do not edit.\n";
    char old[PLAT_PATH_MAX];
    int r = MP_OK;
    /* kinds in the order of tools/art_build.py KINDS: teile, koerper, kinder, portraets */
    for (int kind = 0; kind < 4 && r == MP_OK; kind++) {
        static const char *const pre[4] = { "teile/", "koerper/", "kinder/", "portraets/" };
        for (unsigned i = 0; i < a->nrx && r == MP_OK;) {
            const char *n = a->rxs[a->order[i]].z.name;
            if (strncmp(n, pre[kind], strlen(pre[kind])) != 0) {
                i++;
                continue;
            }
            size_t len;
            if (kind == 2) {
                const char *l = part_of(n, 1, &len);
                char look[24];
                snprintf(look, sizeof look, "%.*s", (int)(len - 4), l);
                r = do_kid(a, a->order[i], look);
                i++;
                continue;
            }
            unsigned depth = kind == 0 ? 3 : 2, end = (unsigned)group_end(a, i, depth);
            if (kind == 0) {
                char art_[40], nm[40];
                const char *x = part_of(n, 1, &len);
                snprintf(art_, sizeof art_, "%.*s", (int)len, x);
                x = part_of(n, 2, &len);
                snprintf(nm, sizeof nm, "%.*s", (int)len, x);
                for (size_t k = 0; k < ART_NTEILE; k++)
                    if (strcmp(ART_TEILE[k].art, art_) == 0)
                        r = do_part(a, i, end, &ART_TEILE[k], nm);
            } else {
                char pl[40];
                const char *x = part_of(n, 1, &len);
                snprintf(pl, sizeof pl, "%.*s", (int)len, x);
                r = kind == 1 ? do_body(a, i, end, pl) : do_portrait(a, i, end, pl);
            }
            i = end;
        }
    }
    if (r != MP_OK)
        return r;
    rep->built = a->built;
    rep->left_out = a->left_out;
    rep->tags = a->tags;
    if (!a->nown && !a->nkids && !a->nports) {
        (void)plat_fs_remove_tree(a->out);
        (void)plat_fs_remove_tree(out);
        SAY(a, MP_LOG_INFO, "No picture to build: the game's own pictures stay.");
        return MP_OK;
    }
    static const char manifest[] = "{\n    \"name\": \"" MP_ART_MOD "\",\n    \"author\": \"Mistria Together\",\n    \"version\": \"1.0.0\",\n"
                                   "    \"minInstallerVersion\": \"0.18.0\",\n    \"manifestVersion\": 1\n}\n";
    char *all = (char *)a->tmp;   /* head + a table in one file (tmp is free again here) */
    size_t la;
    r = put_file(a, "manifest.json", manifest, sizeof manifest - 1, 0);
    if (r == MP_OK && a->ncos) {
        la = 0;
        r = app(all, sizeof a->tmp, &la, "%s%s", head, a->cos);
        if (r == MP_OK)
            r = put_file(a, "momi/cosmetics/mt_bilder.toml", all, la, 0);
    }
    if (r == MP_OK && a->nassets) {
        la = 0;
        r = app(all, sizeof a->tmp, &la, "%s%s", head, a->assets);
        if (r == MP_OK)
            r = put_file(a, "fiddle/player_assets.toml", all, la, 0);
    }
    if (r == MP_OK) {
        la = 0;
        r = app(all, sizeof a->tmp, &la, "%s[set]\nhash = \"\"\nrx = \"%s\"\n\n%s", head, rep->rx_sha256, a->art_own);
        if (r == MP_OK)
            r = put_file(a, "fiddle/mt_art.toml", all, la, 0);
    }
    if (r == MP_OK && a->nkids) {
        la = 0;
        r = app(all, sizeof a->tmp, &la, "%s%s", head, a->kids);
        if (r == MP_OK)
            r = put_file(a, "fiddle/mt_kids.toml", all, la, 0);
    }
    if (r == MP_OK && a->nports) {
        la = 0;
        r = app(all, sizeof a->tmp, &la, "%s%s", head, a->ports_t);
        if (r == MP_OK)
            r = put_file(a, "fiddle/mt_portraits.toml", all, la, 0);
    }
    if (r != MP_OK)
        return r;
    if (snprintf(old, sizeof old, "%s.old", out) >= (int)sizeof old)
        return MP_E_LIMIT;
    (void)plat_fs_remove_tree(old);
    if (plat_fs_is_dir(out) && plat_fs_rename(out, old, 0) != MP_OK)
        return MP_E_IO;
    if (plat_fs_rename(a->out, out, 1) != MP_OK) {
        if (plat_fs_is_dir(old))
            (void)plat_fs_rename(old, out, 0);
        return MP_E_IO;
    }
    (void)plat_fs_remove_tree(old);
    return MP_OK;
}

int mp_art_build_received(const char *zip_path, const char *game_dir, const char *out, const mp_log *log, mp_art_report *rep)
{
    mp_art_report none;
    if (!zip_path || !game_dir || !out)
        return MP_E_ARG;
    if (!rep)
        rep = &none;
    memset(rep, 0, sizeof *rep);
    static art *g_art;   /* taken once (about 15 MB), cleared for every build */
    if (!g_art && !(g_art = plat_mem_take(sizeof *g_art)))
        return MP_E_FULL;
    art *a = g_art;
    memset(a, 0, sizeof *a);
    a->log = log;
    a->rx.h = a->game.h = -1;
    if (snprintf(a->out, sizeof a->out, "%s.new", out) >= (int)sizeof a->out)
        return MP_E_LIMIT;
    int r = plat_fs_open(&a->rx, zip_path, PLAT_FS_READ);
    if (r != MP_OK)
        return r == MP_E_AGAIN ? r : MP_E_IO;
    rx_ctx c = { a, 0, 0 };
    if (plat_fs_size(&a->rx, &a->rx_size) != MP_OK) {
        r = MP_E_IO;
    } else if (a->rx_size > MP_ART_MAX_SET) {
        SAY(a, MP_LOG_WARN, "LEFT OUT received set refused: larger than the set may be");
        r = MP_E_FORMAT;
    } else if ((r = cd_walk(&a->rx, a->rx_size, a->cd, rx_cb, &c, 0)) == MP_OK) {
        a->nrx = c.n;
        r = rx_check(a);
        if (r == MP_OK)
            r = sha256_file(&a->rx, a->rx_size, a->cd, sizeof a->cd, rep->rx_sha256);
    }
    if (r == MP_E_FORMAT || r == MP_E_LIMIT) {
        SAY(a, MP_LOG_WARN, "LEFT OUT received set refused: not a pictures set this builder takes");
        r = MP_E_FORMAT;
    }
    if (r == MP_OK) {
        for (unsigned i = 0; i < a->nrx; i++) {   /* insertion sort by path: at most 2000 entries */
            unsigned v = i, j = i;
            while (j > 0 && path_cmp(a->rxs[a->order[j - 1]].z.name, a->rxs[v].z.name) > 0) {
                a->order[j] = a->order[j - 1];
                j--;
            }
            a->order[j] = v;
        }
        if (game_open(a, game_dir) != MP_OK)
            SAY(a, MP_LOG_WARN, "the game's archive cannot be read: parts and bodies are left out");
        (void)plat_fs_remove_tree(a->out);
        if (plat_fs_mkdir(a->out) != MP_OK)
            r = MP_E_IO;
        else {
            r = run(a, out, rep);
            if (r != MP_OK || !rep->built)
                (void)plat_fs_remove_tree(a->out);
        }
    }
    plat_fs_close(&a->rx);
    plat_fs_close(&a->game);
    return r;
}
