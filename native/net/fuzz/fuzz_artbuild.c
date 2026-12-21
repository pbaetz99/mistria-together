/* libFuzzer target for artbuild.c (B7): the inflate, PNG and zip parsers that read what the partner sends (the pictures set), and the
 * whole build from it. Invariants: no crash or sanitizer finding; a PNG the decoder takes and the encoder writes decodes to the same
 * pixels. Input: [mode][a][b][bytes]. Modes: 0 zlib stream, 1 raw deflate, 2 raw PNG, 3 a PNG built from header bytes (so the IDAT is
 * well formed and the decoder gets past its checks), 4 the bytes as the set zip, 5 a valid stored zip of known set names with the
 * bytes as entries ([name][len:2][bytes]...). Modes 4 and 5 build against a game archive of each layout (a: 1.0.8 tables, 1.0.9 tags). */
#define _GNU_SOURCE
#include "../artbuild.h"
#include "../art_katalog.h"
#include "../mp_err.h"
#include "../plat.h"
#include "../plat_fs.h"
#include "../tests/zip_fixture.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PX_N (1u << 17)
static uint8_t ZIP[1u << 20], OUT[1u << 17], PNG[1u << 17], GAME[1u << 20], PNGBUF[1u << 16];
static uint32_t PX[PX_N];
static char DIR[512], SET[600], OUTD[600], GAMED[2][600];

static void sink(void *ctx, int level, const char *line) { (void)ctx; (void)level; (void)line; }
static const mp_log LOG = { sink, NULL, MP_LOG_INFO };

static void p16(uint8_t *p, unsigned v) { zfx_le(p, v, 2); }
static void p32(uint8_t *p, uint32_t v) { zfx_le(p, v, 4); }
static void b32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)(v >> 16); p[2] = (uint8_t)(v >> 8); p[3] = (uint8_t)v; }
static uint32_t adler(const uint8_t *p, size_t n)
{
    uint32_t a = 1, b = 0;
    while (n--) {
        a = (a + *p++) % 65521u;
        b = (b + a) % 65521u;
    }
    return b << 16 | a;
}

/* a stored zip: add() then end() */
typedef struct zb { uint8_t *b; size_t n, cd_n; uint8_t cd[1u << 16]; unsigned count; } zb;
static int zb_add(zb *z, const char *name, const uint8_t *d, size_t len)
{
    size_t nl = strlen(name);
    if (z->n + 30 + nl + len + 22 > sizeof GAME || z->cd_n + 46 + nl > sizeof z->cd)
        return 0;
    uint32_t c = zfx_crc(d, len);
    uint8_t *h = z->b + z->n, *e = z->cd + z->cd_n;
    memset(h, 0, 30);
    p32(h, 0x04034b50);
    p16(h + 4, 20);
    p32(h + 14, c);
    p32(h + 18, (uint32_t)len);
    p32(h + 22, (uint32_t)len);
    p16(h + 26, (unsigned)nl);
    memcpy(h + 30, name, nl);
    memcpy(h + 30 + nl, d, len);
    memset(e, 0, 46);
    p32(e, 0x02014b50);
    p16(e + 4, 20);
    p16(e + 6, 20);
    p32(e + 16, c);
    p32(e + 20, (uint32_t)len);
    p32(e + 24, (uint32_t)len);
    p16(e + 28, (unsigned)nl);
    p32(e + 42, (uint32_t)z->n);
    memcpy(e + 46, name, nl);
    z->n += 30 + nl + len;
    z->cd_n += 46 + nl;
    z->count++;
    return 1;
}
static size_t zb_end(zb *z)
{
    memcpy(z->b + z->n, z->cd, z->cd_n);
    uint8_t *t = z->b + z->n + z->cd_n;
    memset(t, 0, 22);
    p32(t, 0x06054b50);
    p16(t + 8, z->count);
    p16(t + 10, z->count);
    p32(t + 12, (uint32_t)z->cd_n);
    p32(t + 16, (uint32_t)z->n);
    return z->n + z->cd_n + 22;
}
static void write_file(const char *path, const uint8_t *d, size_t n)
{
    FILE *f = fopen(path, "wb");
    if (!f)
        abort();
    if (n && fwrite(d, 1, n, f) != n)
        abort();
    fclose(f);
}

/* the game's archive: the base LUT and bases, an icon for every wardrobe symbol; tables = the 1.0.8 layout (its outfit table is there) */
static void make_game(int tables, const char *dir)
{
    static zb z;
    char n[200];
    memset(&z, 0, sizeof z);
    z.b = GAME;
    if (tables)
        zb_add(&z, "data_files/animation/player_asset_parts.json", (const uint8_t *)"{}", 2);
    for (unsigned i = 0; i < 37u * 256u; i++)
        PX[i] = i < 37u * 12u && i >= 37u * 10u ? 0xff000000u | (200u + i % 37u) : 0xff000000u;
    size_t k = mp_art_png_encode(37, 256, PX, PNGBUF, sizeof PNGBUF);
    snprintf(n, sizeof n, "animations/Player/Base/" ART_BODY_LUT ".png");
    if (k)
        zb_add(&z, n, PNGBUF, k);
    for (size_t b = 0; b < ART_NBODY; b++) {
        for (unsigned i = 0; i < 32; i++)
            PX[i] = 0xff000000u | (10u + i % 3u);
        k = mp_art_png_encode(8, 4, PX, PNGBUF, sizeof PNGBUF);
        snprintf(n, sizeof n, "animations/Player/Base/spr_player_base_%s.png", ART_BODY[b].name);
        if (k)
            zb_add(&z, n, PNGBUF, k);
    }
    for (size_t t = 0; t < ART_NTEILE; t++) {
        static const char *const f4[4] = { "asset", "body", "merged", "merged_outline" };
        const char *sym = ART_TEILE[t].symbol;
        int four = strncmp(sym, "hair", 4) == 0 || strncmp(sym, "eyes", 4) == 0 || strncmp(sym, "face_gear", 9) == 0;
        for (int i = 0; i < (four ? 4 : 2); i++) {
            for (unsigned q = 0; q < 18 * 18; q++)
                PX[q] = 0xff000000u | (unsigned)(9 + t) | (unsigned)(9 + i) << 8;
            k = mp_art_png_encode(18, 18, PX, PNGBUF, sizeof PNGBUF);
            if (four)
                snprintf(n, sizeof n, "animations/Item Icons/Wearable/spr_ui_item_wearable_%s_%s.png", sym, f4[i]);
            else
                snprintf(n, sizeof n, "animations/Item Icons/Wearable/spr_ui_item_wearable_%s%s.png", sym, i ? "_outline" : "");
            if (k)
                zb_add(&z, n, PNGBUF, k);
        }
    }
    snprintf(n, sizeof n, "%s/assets.zip", dir);
    write_file(n, GAME, zb_end(&z));
}

static const char *const NAMES[] = { "teile/schuhe/a/feet.png", "teile/schuhe/a/teil.toml", "teile/augen/b/eyes.png", "teile/augen/b/teil.toml", "koerper/A/base_arm_left.png",
    "koerper/A/base_arm_right.png", "koerper/A/base_chest.png", "koerper/A/base_head.png", "koerper/A/base_legs.png", "kinder/ellie.png", "portraets/A/portraet.png",
    "portraets/A/foto.png", "teile/gesicht/c/face_gear.png", "teile/kopf/d/head_gear.png", "teile/kopf/d/head_gear_back.png", "teile/kopf/d/teil.toml" };

static void cleanup(void) { (void)plat_fs_remove_tree(DIR); }

static void build(const uint8_t *d, size_t n, int game)
{
    mp_art_report rep;
    write_file(SET, d, n);
    (void)mp_art_build_received(SET, GAMED[game], OUTD, &LOG, &rep);
}

/* a PNG whose header comes from the input: colour type, bit depth, interlace, palette and tRNS bytes; the pixel rows are the rest in one stored block */
static size_t mkpng(const uint8_t *d, size_t n, unsigned w, unsigned h)
{
    if (n < 4)
        return 0;
    unsigned ct = d[0] % 8, bd = d[1] & 1 ? 8 : d[1], il = d[2] & 0x80 ? 1 : 0, np = d[2] & 0x7f, nt = d[3];
    uint8_t *p = PNG;
    d += 4;
    n -= 4;
    memcpy(p, "\x89PNG\r\n\x1a\n", 8);
    p += 8;
    b32(p, 13);
    memcpy(p + 4, "IHDR", 4);
    b32(p + 8, w);
    b32(p + 12, h);
    p[16] = (uint8_t)bd;
    p[17] = (uint8_t)ct;
    p[18] = 0;
    p[19] = 0;
    p[20] = (uint8_t)il;
    b32(p + 21, 0);
    p += 25;
    if (np) {
        size_t l = np * 3u < n ? np * 3u : n;
        b32(p, (uint32_t)l);
        memcpy(p + 4, "PLTE", 4);
        memcpy(p + 8, d, l);
        b32(p + 8 + l, 0);
        p += 12 + l;
        d += l;
        n -= l;
    }
    if (nt) {
        size_t l = nt < n ? nt : n;
        b32(p, (uint32_t)l);
        memcpy(p + 4, "tRNS", 4);
        memcpy(p + 8, d, l);
        b32(p + 8 + l, 0);
        p += 12 + l;
        d += l;
        n -= l;
    }
    if (n > 60000)
        n = 60000;
    b32(p, (uint32_t)(n + 11));
    memcpy(p + 4, "IDAT", 4);
    uint8_t *z = p + 8;
    z[0] = 0x78;
    z[1] = 1;
    z[2] = 1;
    p16(z + 3, (unsigned)n);
    p16(z + 5, (unsigned)~n & 0xffffu);
    memcpy(z + 7, d, n);
    b32(z + 7 + n, adler(d, n));
    b32(z + 11 + n, 0);
    p += 12 + n + 11;
    b32(p, 0);
    memcpy(p + 4, "IEND", 4);
    b32(p + 8, 0);
    p += 12;
    return (size_t)(p - PNG);
}

int LLVMFuzzerTestOneInput(const uint8_t *d, size_t n)
{
    if (!DIR[0]) {
        const char *tmp = getenv("TMPDIR");
        snprintf(DIR, sizeof DIR, "%s/fuzz_artbuild-%d", tmp && *tmp ? tmp : "/tmp", (int)getpid());
        if (plat_fs_mkdir(DIR) != MP_OK)
            abort();
        snprintf(SET, sizeof SET, "%s/set.zip", DIR);
        snprintf(OUTD, sizeof OUTD, "%s/mod", DIR);
        for (int g = 0; g < 2; g++) {
            snprintf(GAMED[g], sizeof GAMED[g], "%s/game%d", DIR, g);
            if (plat_fs_mkdir(GAMED[g]) != MP_OK)
                abort();
            make_game(g == 0, GAMED[g]);
        }
        atexit(cleanup);
    }
    if (n < 4)
        return 0;
    unsigned mode = d[0] % 6, a = d[1], b = d[2];
    d += 3;
    n -= 3;
    if (mode == 0) {
        (void)mp_art_zlib_inflate(d, n, OUT, (size_t)(a | b << 8));
    } else if (mode == 1) {
        (void)mp_art_inflate(d, n, OUT, (size_t)(a | b << 8));
    } else if (mode == 2) {
        unsigned w, h;
        (void)mp_art_png_decode(d, n, a & 1 ? 32 : 0, 32, 512, 256, PX, PX_N, &w, &h);
    } else if (mode == 3) {
        unsigned w = 1 + a % 40, h = 1 + b % 40, ow, oh;
        size_t l = mkpng(d, n, w, h);
        if (l && mp_art_png_decode(PNG, l, 0, 0, 64, 64, PX, PX_N, &ow, &oh) == NULL) {
            size_t e = mp_art_png_encode(ow, oh, PX, OUT, sizeof OUT);
            static uint32_t back[PX_N];
            unsigned bw, bh;
            if (!e || mp_art_png_decode(OUT, e, ow, oh, 0, 0, back, PX_N, &bw, &bh) != NULL || bw != ow || bh != oh || memcmp(back, PX, (size_t)ow * oh * sizeof *PX) != 0)
                abort();
        }
    } else if (mode == 4) {
        build(d, n, a & 1);
    } else {
        static zb z;
        memset(&z, 0, sizeof z);
        z.b = ZIP;
        while (n >= 3 && z.count < 24) {
            const char *nm = NAMES[d[0] % (sizeof NAMES / sizeof *NAMES)];
            size_t l = d[1] | (size_t)d[2] << 8;
            d += 3;
            n -= 3;
            if (l > n)
                l = n;
            if (z.n + 30 + strlen(nm) + l + 4096 > sizeof ZIP || !zb_add(&z, nm, d, l))
                break;
            d += l;
            n -= l;
        }
        build(ZIP, zb_end(&z), a & 1);
    }
    return 0;
}
