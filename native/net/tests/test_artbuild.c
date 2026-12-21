/* artbuild.c (B7): zlib inflate against zlib's own streams, PNG decode for every colour type and filter, the encoder round trip, and
 * the whole build from a received set: both game layouts (outfit tables = 1.0.8, tags = 1.0.9), the keyed and the free body, kids,
 * portraits, and every way a partner's set can be wrong (path tricks, deflated or encrypted entries, bad CRC, too big, too many
 * players or files, a picture of the wrong size) which must leave nothing behind. With three arguments (set.zip game_dir out_dir)
 * it only builds and prints the report: tests/tools/test_artbuild_golden.py compares that with tools/art_build.py. */
#define _GNU_SOURCE
#include "../artbuild.h"
#include "../art_katalog.h"
#include "../mp_err.h"
#include "../plat.h"
#include "../plat_fs.h"
#include "mp_test.h"
#include "t_os.h"
#include "zip_fixture.h"
#include "deflate_fixture.h"
#include "png_fixture.h"

#define BUF_MAX (6u << 20)
static uint8_t SET[BUF_MAX], GAME[BUF_MAX], FILEBUF[1u << 20];
static uint32_t PX[1u << 17];
static char root[256], P[PLAT_PATH_MAX], LOGS[8192];
static size_t LOGN;

static void sink(void *ctx, int level, const char *line)
{
    (void)ctx;
    if (level >= MP_LOG_WARN && LOGN + strlen(line) + 2 < sizeof LOGS) {
        memcpy(LOGS + LOGN, line, strlen(line));
        LOGN += strlen(line);
        LOGS[LOGN++] = '\n';
        LOGS[LOGN] = 0;
    }
}
static const mp_log LOG = { sink, NULL, MP_LOG_INFO };
static const char *path(const char *rel) { snprintf(P, sizeof P, "%s/%s", root, rel); return P; }

/* ---------------------------------------------------------------- a stored zip, written here and read by artbuild.c */

typedef struct zw { uint8_t *b; size_t n; unsigned count; size_t cd_at[2100], lho[2100]; char name[2100][160]; uint32_t crc[2100], size[2100], flags[2100], method[2100]; } zw;
static zw ZS, ZG;   /* the set, the game archive */

static void zw_reset(zw *z, uint8_t *b) { memset(z, 0, sizeof *z); z->b = b; }
/* flags/method/crc_bad let a test write what a partner could send */
static void zw_add_x(zw *z, const char *name, const void *data, size_t len, unsigned method, unsigned flags, int crc_bad)
{
    uint8_t *h = z->b + z->n;
    size_t nl = strlen(name);
    z->lho[z->count] = z->n;
    memcpy(h, "PK\3\4\24\0", 6);
    zfx_le(h + 6, flags, 2);
    zfx_le(h + 8, method, 2);
    zfx_le(h + 10, 0, 4);
    z->crc[z->count] = zfx_crc(data, len) ^ (crc_bad ? 1u : 0u);
    zfx_le(h + 14, z->crc[z->count], 4);
    zfx_le(h + 18, len, 4);
    zfx_le(h + 22, len, 4);
    zfx_le(h + 26, nl, 2);
    zfx_le(h + 28, 0, 2);
    memcpy(h + 30, name, nl);
    memcpy(h + 30 + nl, data, len);
    z->n += 30 + nl + len;
    snprintf(z->name[z->count], sizeof z->name[0], "%s", name);
    z->size[z->count] = (uint32_t)len;
    z->flags[z->count] = flags;
    z->method[z->count] = method;
    z->count++;
}
static void zw_add(zw *z, const char *name, const void *data, size_t len) { zw_add_x(z, name, data, len, 0, 0, 0); }
static size_t zw_end(zw *z)
{
    size_t cd = z->n;
    for (unsigned i = 0; i < z->count; i++) {
        uint8_t *c = z->b + z->n;
        size_t nl = strlen(z->name[i]);
        memset(c, 0, 46);
        memcpy(c, "PK\1\2\24\0\24\0", 8);
        zfx_le(c + 8, z->flags[i], 2);
        zfx_le(c + 10, z->method[i], 2);
        zfx_le(c + 16, z->crc[i], 4);
        zfx_le(c + 20, z->size[i], 4);
        zfx_le(c + 24, z->size[i], 4);
        zfx_le(c + 28, nl, 2);
        zfx_le(c + 42, z->lho[i], 4);
        memcpy(c + 46, z->name[i], nl);
        z->n += 46 + nl;
    }
    uint8_t *e = z->b + z->n;
    memset(e, 0, 22);
    memcpy(e, "PK\5\6", 4);
    zfx_le(e + 8, z->count, 2);
    zfx_le(e + 10, z->count, 2);
    zfx_le(e + 12, z->n - cd, 4);
    zfx_le(e + 16, cd, 4);
    z->n += 22;
    return z->n;
}
static void write_zip(zw *z, const char *rel) { MP_CHECK(plat_file_write_atomic(path(rel), z->b, zw_end(z), 0) == MP_OK); }

/* ---------------------------------------------------------------- pictures */

static size_t png_of(unsigned w, unsigned h, const uint32_t *px, uint8_t *out, size_t cap) { return mp_art_png_encode(w, h, px, out, cap); }
#define RGBA(r, g, b, a) ((uint32_t)(r) | (uint32_t)(g) << 8 | (uint32_t)(b) << 16 | (uint32_t)(a) << 24)

/* a strip of n frames (w x h) with the colours as dots on the middle row of every frame */
static size_t strip(unsigned w, unsigned h, unsigned n, const uint32_t *cols, unsigned nc, uint8_t *out, size_t cap)
{
    memset(PX, 0, (size_t)w * n * h * sizeof *PX);
    for (unsigned f = 0; f < n; f++)
        for (unsigned i = 0; i < nc; i++)
            PX[(size_t)(h / 2) * w * n + f * w + i] = cols[i] | 0xff000000u;
    return png_of(w * n, h, PX, out, cap);
}
static void add_strip(zw *z, const char *name, unsigned w, unsigned h, unsigned n, const uint32_t *cols, unsigned nc)
{
    size_t k = strip(w, h, n, cols, nc, FILEBUF, sizeof FILEBUF);
    MP_CHECK(k > 0);
    zw_add(z, name, FILEBUF, k);
}
static void add_plain(zw *z, const char *name, unsigned w, unsigned h, uint32_t colour)
{
    for (size_t i = 0; i < (size_t)w * h; i++)
        PX[i] = colour;
    size_t k = png_of(w, h, PX, FILEBUF, sizeof FILEBUF);
    MP_CHECK(k > 0);
    zw_add(z, name, FILEBUF, k);
}

#define SKIN0 RGBA(250, 200, 170, 255)
#define SKIN1 RGBA(220, 160, 130, 255)
#define SKIN2 RGBA(120, 70, 50, 255)

/* the game's archive: wardrobe icons for every catalog symbol, the skin palette (rows 10..12 are skin) and five base sprites that use them */
static void make_game(int tables, int prefix, int manifest)
{
    char n[200];
    const char *pre = prefix ? "assets/" : "";
    zw_reset(&ZG, GAME);
    if (manifest)
        zw_add(&ZG, "manifest.toml", "x", 1);
    if (tables) {
        snprintf(n, sizeof n, "%sdata_files/animation/player_asset_parts.json", pre);
        zw_add(&ZG, n, "{}", 2);
    }
    for (unsigned r = 0; r < 256; r++)
        for (unsigned c = 0; c < 37; c++)
            PX[r * 37 + c] = RGBA(0, 0, 0, 255);
    const uint32_t sk[3] = { SKIN0, SKIN1, SKIN2 };
    for (unsigned i = 0; i < 3; i++)
        for (unsigned c = 0; c < 37; c++) {
            uint32_t v = sk[i];
            PX[(10 + i) * 37 + c] = RGBA(((v & 255u) > 3u * (c > 2 ? c - 2 : 2 - c)) ? (v & 255u) - 3u * (c > 2 ? c - 2 : 2 - c) : 0, ((v >> 8) & 255u) - 0, (v >> 16) & 255u, 255);
        }
    size_t k = png_of(37, 256, PX, FILEBUF, sizeof FILEBUF);
    snprintf(n, sizeof n, "%sanimations/Player/Base/" ART_BODY_LUT ".png", pre);
    zw_add(&ZG, n, FILEBUF, k);
    for (size_t b = 0; b < ART_NBODY; b++) {
        const uint32_t rows[3] = { RGBA(10, 0, 0, 255), RGBA(11, 0, 0, 255), RGBA(12, 0, 0, 255) };
        k = strip(8, 4, 1, rows, 3, FILEBUF, sizeof FILEBUF);
        snprintf(n, sizeof n, "%sanimations/Player/Base/spr_player_base_%s.png", pre, ART_BODY[b].name);
        zw_add(&ZG, n, FILEBUF, k);
    }
    for (size_t t = 0; t < ART_NTEILE; t++) {
        const char *sym = ART_TEILE[t].symbol;
        int four = strncmp(sym, "hair", 4) == 0 || strncmp(sym, "eyes", 4) == 0 || strncmp(sym, "face_gear", 9) == 0;
        for (int i = 0; i < (four ? 4 : 2); i++) {
            static const char *const f4[4] = { "asset", "body", "merged", "merged_outline" };
            for (size_t q = 0; q < 18 * 18; q++)
                PX[q] = RGBA(9 + t, 9 + i, 9, 255);
            k = png_of(18, 18, PX, FILEBUF, sizeof FILEBUF);
            if (four)
                snprintf(n, sizeof n, "%sanimations/Item Icons/Wearable/spr_ui_item_wearable_%s_%s.png", pre, sym, f4[i]);
            else
                snprintf(n, sizeof n, "%sanimations/Item Icons/Wearable/spr_ui_item_wearable_%s%s.png", pre, sym, i ? "_outline" : "");
            zw_add(&ZG, n, FILEBUF, k);
        }
    }
}

static const art_teil *teil(const char *art)
{
    for (size_t i = 0; i < ART_NTEILE; i++)
        if (strcmp(ART_TEILE[i].art, art) == 0)
            return &ART_TEILE[i];
    return NULL;
}
static void add_part(zw *z, const char *art, const char *name, const uint32_t *cols, unsigned nc, int toml_name)
{
    const art_teil *t = teil(art);
    char n[160];
    for (unsigned b = 0; b < t->nb; b++) {
        snprintf(n, sizeof n, "teile/%s/%s/%s.png", art, name, t->bilder[b].name);
        add_strip(z, n, t->bilder[b].w, t->bilder[b].h, t->bilder[b].n, cols, nc);
    }
    if (toml_name) {
        snprintf(n, sizeof n, "teile/%s/%s/teil.toml", art, name);
        const char *txt = toml_name == 1 ? "name = \"Laborlocken\"\nkategorie = \"long_hair\"\n" : "name = \"R\\\"u\\\\e \xc3\xa9\"\nkategorie = \"short_hair\"\n";
        zw_add(z, n, txt, strlen(txt));
    }
}
static void add_body(zw *z, const char *player, const uint32_t *cols, unsigned nc)
{
    char n[160];
    for (size_t b = 0; b < ART_NBODY; b++) {
        snprintf(n, sizeof n, "koerper/%s/%s.png", player, ART_BODY[b].name);
        add_strip(z, n, ART_BODY[b].w, ART_BODY[b].h, ART_BODY[b].n, cols, nc);
    }
}

/* a good set: one hair part, a keyed body (Mia), a free-coloured body (Ari), a child, a portrait with photo */
static void make_set(void)
{
    const uint32_t hair[3] = { RGBA(200, 30, 30, 255), RGBA(0, 0, 0, 255), RGBA(30, 200, 30, 255) };
    const uint32_t keyed[2] = { RGBA(10, 0, 0, 255), RGBA(11, 0, 0, 255) };
    const uint32_t freec[3] = { SKIN0, SKIN1, RGBA(121, 71, 50, 255) };
    zw_reset(&ZS, SET);
    add_part(&ZS, "haare", "lockig", hair, 3, 1);
    add_body(&ZS, "Mia", keyed, 2);
    add_body(&ZS, "Ari", freec, 3);
    add_strip(&ZS, "kinder/ellie.png", 80, 80, 1, hair, 1);
    add_strip(&ZS, "portraets/Mia/portraet.png", 128, 160, 1, hair, 2);
    add_strip(&ZS, "portraets/Mia/foto.png", 100, 100, 1, hair, 2);
}

static long slurp(const char *rel, char *buf, size_t cap)
{
    long n = plat_file_read(path(rel), buf, cap - 1);
    if (n >= 0)
        buf[n] = 0;
    return n;
}
static int has(const char *text, const char *needle) { return t_strstr(text, needle) != NULL; }
static char TXT[1u << 16], TXT2[1u << 16];

static int build(const mp_log *log, mp_art_report *rep)
{
    char zip[PLAT_PATH_MAX], game[PLAT_PATH_MAX], out[PLAT_PATH_MAX];
    snprintf(zip, sizeof zip, "%s/rx.zip", root);
    snprintf(game, sizeof game, "%s/game", root);
    snprintf(out, sizeof out, "%s/out", root);
    LOGN = 0;
    LOGS[0] = 0;
    return mp_art_build_received(zip, game, out, log, rep);
}
static void put_game(void) { MP_CHECK(plat_fs_mkdir(path("game")) == MP_OK); write_zip(&ZG, "game/assets.zip"); }
static void clean(void)
{
    (void)plat_fs_remove_tree(path("out"));
    (void)plat_fs_remove_tree(path("out.new"));
    (void)plat_fs_remove_tree(path("out.old"));
}
static void nothing_left_behind(void)
{
    MP_CHECK(!plat_fs_is_dir(path("out")));
    MP_CHECK(!plat_fs_is_dir(path("out.new")));
    MP_CHECK(!plat_fs_is_dir(path("out.old")));
}

/* ---------------------------------------------------------------- tests */

static void test_inflate(void)
{
    static uint8_t out[65100];
    for (unsigned k = 0; k < DFX_COUNT; k++) {
        MP_CHECK(mp_art_inflate(DFX[k].z, DFX[k].zn, out, DFX[k].n) == MP_OK);
        MP_CHECK(zfx_crc(out, DFX[k].n) == DFX[k].crc);
        MP_CHECK(mp_art_inflate(DFX[k].z, DFX[k].zn, out, DFX[k].n - 1) == MP_E_FORMAT);   /* more output than the caller has room for */
        MP_CHECK(mp_art_inflate(DFX[k].z, DFX[k].zn, out, DFX[k].n + 1) == MP_E_FORMAT);   /* fewer bytes than promised */
        MP_CHECK(mp_art_inflate(DFX[k].z, DFX[k].zn / 2, out, DFX[k].n) == MP_E_FORMAT);   /* cut off */
        for (size_t at = 0; at < DFX[k].zn && at < 400; at += 7) {   /* a damaged stream gives an error or other bytes, never a crash */
            uint8_t bad[1700];
            memcpy(bad, DFX[k].z, DFX[k].zn);
            bad[at] ^= 0x55;
            (void)mp_art_inflate(bad, DFX[k].zn, out, DFX[k].n);
        }
    }
    static const uint8_t zl[] = { 0x78, 0x01, 0x01, 0x03, 0x00, 0xfc, 0xff, 'a', 'b', 'c', 0x02, 0x4d, 0x01, 0x27 };   /* zlib, stored "abc", Adler 024d0127 */
    uint8_t three[3];
    MP_CHECK(mp_art_zlib_inflate(zl, sizeof zl, three, 3) == MP_OK && memcmp(three, "abc", 3) == 0);
    uint8_t bad[sizeof zl];
    memcpy(bad, zl, sizeof zl);
    bad[sizeof zl - 1] ^= 1;
    MP_CHECK(mp_art_zlib_inflate(bad, sizeof bad, three, 3) == MP_E_FORMAT);   /* Adler wrong */
    memcpy(bad, zl, sizeof zl);
    bad[1] = 0x00;
    MP_CHECK(mp_art_zlib_inflate(bad, sizeof bad, three, 3) == MP_E_FORMAT);   /* header check bits wrong */
}

static uint32_t fnv(const uint32_t *px, size_t n)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < n; i++)
        for (int k = 0; k < 4; k++)
            h = (h ^ ((px[i] >> (8 * k)) & 255u)) * 16777619u;
    return h;
}

static void test_png(void)
{
    unsigned w, h;
    for (size_t i = 0; i < sizeof PNG_CASES / sizeof *PNG_CASES; i++) {
        const png_case *c = &PNG_CASES[i];
        w = h = 0;
        const char *why = mp_art_png_decode(c->data, c->len, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h);
        MP_CHECK(why == NULL);
        if (why)
            fprintf(stderr, "%s: %s\n", c->name, why);
        MP_CHECK(w == c->w && h == c->h);
        MP_CHECK(!why && fnv(PX, (size_t)w * h) == c->fnv);
        MP_CHECK(mp_art_png_decode(c->data, c->len, c->w, c->h, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL);   /* exact size */
        MP_CHECK(mp_art_png_decode(c->data, c->len, c->w + 1, c->h, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);
        MP_CHECK(mp_art_png_decode(c->data, c->len, 0, 0, c->w - 1, c->h, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);   /* larger than allowed */
        MP_CHECK(mp_art_png_decode(c->data, c->len - 1, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);   /* cut off */
        MP_CHECK(mp_art_png_decode(c->data, c->len, 0, 0, 4096, 4096, PX, 3, &w, &h) != NULL);   /* more pixels than the caller has room for */
        static uint8_t bad[2600];
        for (size_t at = 8; at < c->len && at < sizeof bad; at += 5) {   /* damaged at any byte: an error or other pixels, no crash */
            memcpy(bad, c->data, c->len);
            bad[at] ^= 0xa5;
            (void)mp_art_png_decode(bad, c->len, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h);
        }
    }
    /* the encoder: a picture comes back unchanged, also over a block border (65 535 bytes) */
    for (unsigned k = 0; k < 2; k++) {
        unsigned ew = k ? 301 : 5, eh = k ? 70 : 3;
        for (size_t i = 0; i < (size_t)ew * eh; i++)
            PX[i] = RGBA(i * 7, i * 13, i * 29, (i % 5) ? 255 : 0);
        uint32_t want = fnv(PX, (size_t)ew * eh);
        size_t n = mp_art_png_encode(ew, eh, PX, FILEBUF, sizeof FILEBUF);
        MP_CHECK(n > 0 && mp_art_png_encode(ew, eh, PX, FILEBUF, n - 1) == 0);
        MP_CHECK(mp_art_png_decode(FILEBUF, n, ew, eh, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL && fnv(PX, (size_t)w * h) == want);
    }
    /* what the build must not take: interlaced, 16 bit, a header that is not first, no IHDR */
    uint8_t one[256];
    size_t n = png_of(2, 2, PX, one, sizeof one);
    MP_CHECK(n > 0);
    uint8_t t[256];
    memcpy(t, one, n);
    t[8 + 8 + 8] = 16;   /* IHDR bit depth */
    MP_CHECK(mp_art_png_decode(t, n, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);
    memcpy(t, one, n);
    t[8 + 8 + 12] = 1;   /* interlace */
    MP_CHECK(mp_art_png_decode(t, n, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);
    MP_CHECK(mp_art_png_decode(one + 8, n - 8, 0, 0, 4096, 4096, PX, sizeof PX / sizeof *PX, &w, &h) != NULL);
}

static void test_build_tags_or_tables(int tables)
{
    mp_art_report rep;
    clean();
    make_set();
    write_zip(&ZS, "rx.zip");
    make_game(tables, tables, 0);
    put_game();
    int rc0 = build(&LOG, &rep);
    MP_CHECK(rc0 == MP_OK);
    if (rep.built != 5 || rep.left_out)
        fprintf(stderr, "rc=%d built=%u left_out=%u\n%s", rc0, rep.built, rep.left_out, LOGS);
    MP_CHECK(rep.built == 5 && rep.left_out == 0);   /* part, two bodies, kid, portrait */
    MP_CHECK(rep.tags == !tables);
    MP_CHECK(strlen(rep.rx_sha256) == 64);
    MP_CHECK(!plat_fs_is_dir(path("out.new")) && !plat_fs_is_dir(path("out.old")));
    MP_CHECK(slurp("out/manifest.json", TXT, sizeof TXT) > 0 && has(TXT, "\"name\": \"MistriaTogetherBilder\""));
    MP_CHECK(slurp("out/fiddle/mt_art.toml", TXT, sizeof TXT) > 0);
    MP_CHECK(has(TXT, "rx = \"") && has(TXT, rep.rx_sha256) && has(TXT, "hash = \"\""));
    MP_CHECK(has(TXT, "[own.mtb_hair_lockig]") && has(TXT, "[own.body_1]") && has(TXT, "[own.body_2]"));
    MP_CHECK(has(TXT, "player = \"Ari\"") && has(TXT, "player = \"Mia\"") && has(TXT, "prefix = \"spr_mtb_body_1\""));
    MP_CHECK(slurp("out/fiddle/mt_kids.toml", TXT, sizeof TXT) > 0 && has(TXT, "[own.ellie]") && has(TXT, "spr_mtb_kid_ellie"));
    MP_CHECK(slurp("out/fiddle/mt_portraits.toml", TXT, sizeof TXT) > 0 && has(TXT, "[own.\"Mia\"]") && has(TXT, "spr_mtb_portrait_1") && has(TXT, "spr_mtb_photo_1"));
    MP_CHECK(has(TXT, "rx = true"));
    /* the keyed body (Mia is body_2: sorted, Ari comes first) and the free one matched to the game's skin rows */
    unsigned w, h;
    MP_CHECK(slurp("out/animations/Player/MistriaTogetherBilder/spr_mtb_body_1_base_head.meta.toml", TXT, sizeof TXT) > 0);
    MP_CHECK(has(TXT, "frame_size = [16, 16]") && has(TXT, "frame_len = 14") && has(TXT, "asset_kind = \"Animation\"") && !has(TXT, "tags"));
    long n = plat_file_read(path("out/animations/Player/MistriaTogetherBilder/spr_mtb_body_1_base_head.png"), FILEBUF, sizeof FILEBUF);
    MP_CHECK(n > 0 && mp_art_png_decode(FILEBUF, (size_t)n, 16 * 14, 16, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL);
    MP_CHECK(PX[(size_t)8 * 16 * 14 + 0] == RGBA(10, 0, 0, 255) && PX[(size_t)8 * 16 * 14 + 1] == RGBA(11, 0, 0, 255) && PX[(size_t)8 * 16 * 14 + 2] == RGBA(12, 0, 0, 255));   /* 121,71,50 -> nearest row 12 */
    n = plat_file_read(path("out/animations/Player/MistriaTogetherBilder/spr_mtb_body_2_base_head.png"), FILEBUF, sizeof FILEBUF);
    MP_CHECK(n > 0 && mp_art_png_decode(FILEBUF, (size_t)n, 16 * 14, 16, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL);
    MP_CHECK(PX[(size_t)8 * 16 * 14 + 0] == RGBA(10, 0, 0, 255) && PX[(size_t)8 * 16 * 14 + 1] == RGBA(11, 0, 0, 255) && PX[(size_t)8 * 16 * 14 + 2] == 0);
    /* the part: the key is the palette row, black is row 0, the lut gives her colours back in column 1 */
    const char *pp = tables ? "out/images/mtb_hair_lockig" : "out/animations/Player/MistriaTogetherBilder";
    char f[200];
    snprintf(f, sizeof f, tables ? "%s/hair_mid.png" : "%s/spr_mtb_hair_lockig_hair_mid.png", pp);
    n = plat_file_read(path(f), FILEBUF, sizeof FILEBUF);
    MP_CHECK(n > 0 && mp_art_png_decode(FILEBUF, (size_t)n, 40 * 49, 40, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL);
    uint32_t k0 = PX[(size_t)20 * 40 * 49], k1 = PX[(size_t)20 * 40 * 49 + 1], k2 = PX[(size_t)20 * 40 * 49 + 2];
    MP_CHECK((k0 >> 24) == 255 && ((k0 >> 8) & 0xffffu) == 0 && (k1 & 255u) == 0 && (k2 & 255u) == 1 && (k0 & 255u) == 2);   /* black is row 0, the others by colour: green 1, red 2 */
    snprintf(f, sizeof f, tables ? "%s/lut.png" : "%s/spr_mtb_hair_lockig_lut.png", pp);
    n = plat_file_read(path(f), FILEBUF, sizeof FILEBUF);
    MP_CHECK(n > 0 && mp_art_png_decode(FILEBUF, (size_t)n, 2, 256, 0, 0, PX, sizeof PX / sizeof *PX, &w, &h) == NULL);
    MP_CHECK(PX[2 * 1 + 1] == RGBA(30, 200, 30, 255) && PX[2 * 2 + 1] == RGBA(200, 30, 30, 255) && PX[0] == RGBA(0, 0, 0, 255));
    if (tables) {
        MP_CHECK(slurp("out/momi/cosmetics/mt_bilder.toml", TXT, sizeof TXT) > 0);
        MP_CHECK(has(TXT, "[mtb_hair_lockig]") && has(TXT, "name = \"Laborlocken\"") && has(TXT, "ui_sub_category = \"long_hair\"") && has(TXT, "default_unlocked = true"));
        MP_CHECK(has(TXT, "hair_mid = \"images/mtb_hair_lockig/hair_mid.png\"") && has(TXT, "merged_outline = \"images/mtb_hair_lockig/icon_merged_outline.png\""));
        MP_CHECK(!t_exists(path("out/fiddle/player_assets.toml")));
        MP_CHECK(t_exists(path("out/images/mtb_hair_lockig/icon_asset.png")));
    } else {
        MP_CHECK(!t_exists(path("out/momi")));
        MP_CHECK(slurp("out/fiddle/player_assets.toml", TXT, sizeof TXT) > 0);
        MP_CHECK(has(TXT, "[mtb_hair_lockig]") && has(TXT, "name = \"Laborlocken\"") && has(TXT, "lut = \"spr_mtb_hair_lockig_lut\"") && has(TXT, "ui_slot = \"hair\""));
        MP_CHECK(slurp("out/animations/Player/MistriaTogetherBilder/spr_mtb_hair_lockig_hair_mid.meta.toml", TXT, sizeof TXT) > 0);
        MP_CHECK(has(TXT, "tags = [\"outfit=mtb_hair_lockig,hair_mid\"]") && has(TXT, "frame_len = 49") && has(TXT, "horizontal = \"Left\""));
        MP_CHECK(slurp("out/animations/UI/MistriaTogetherBilder/spr_ui_item_wearable_mtb_hair_lockig_merged.meta.toml", TXT, sizeof TXT) > 0);
        const char *o = t_strstr(TXT, "outline=");
        MP_CHECK(o != NULL && has(TXT, "frame_size = [18, 18]") && has(TXT, "atlas = \"UI\""));
        char id[17] = { 0 };
        if (o)
            memcpy(id, o + 8, 16);
        MP_CHECK(slurp("out/animations/UI/MistriaTogetherBilder/spr_ui_item_wearable_mtb_hair_lockig_merged_outline.meta.toml", TXT2, sizeof TXT2) > 0 && has(TXT2, id));   /* the tag names the outline picture's id */
        MP_CHECK(slurp("out/animations/Player/MistriaTogetherBilder/spr_mtb_hair_lockig_lut.meta.toml", TXT, sizeof TXT) > 0 && !has(TXT, "tags"));
    }
    /* only ours leaves: no file of the set is copied as it came, no stray names */
    MP_CHECK(LOGN == 0);
}

static void test_refused(void)
{
    mp_art_report rep;
    static const char *const bad_names[] = {
        "teile/../x.png", "../teile/haare/a/hair_mid.png", "/etc/x", "teile\\haare\\a\\hair_mid.png", "teile/haare/a/hair_mid.png/", "teile/haare/a/evil.exe",
        "teile/haare/A/hair_mid.png", "other/x.png", "teile/haare/a/hair_mid.meta.toml", "koerper/Mia/base_head.png.png", "kinder/nobody.png", "koerper/CON/base_head.png",
        "teile/haare//hair_mid.png", "teile/nope/a/hair_mid.png", "teile/haare/a/hair_mid.png\1", ("koerper/M\xc3\xaf" "a/base_head.png"),
    };
    for (size_t i = 0; i < sizeof bad_names / sizeof *bad_names; i++) {
        clean();
        make_set();
        zw_add(&ZS, bad_names[i], "x", 1);
        write_zip(&ZS, "rx.zip");
        make_game(0, 0, 0);
        put_game();
        int rc = build(&LOG, &rep);
        MP_CHECK(rc == MP_E_FORMAT);
        if (rc != MP_E_FORMAT)
            fprintf(stderr, "name %s: rc %d\n", bad_names[i], rc);
        MP_CHECK(has(LOGS, "received set refused"));
        nothing_left_behind();
    }
    struct { const char *what; unsigned method, flags; int crc_bad; } odd[] = { { "deflated", 8, 0, 0 }, { "encrypted", 0, 1, 0 }, { "bad crc", 0, 0, 1 }, { "other method", 12, 0, 0 } };
    for (unsigned i = 0; i < sizeof odd / sizeof *odd; i++) {
        clean();
        make_set();
        zw_add_x(&ZS, "kinder/rowan.png", FILEBUF, 20, odd[i].method, odd[i].flags, odd[i].crc_bad);
        write_zip(&ZS, "rx.zip");
        MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
        nothing_left_behind();
    }
    clean();   /* one name twice */
    make_set();
    add_plain(&ZS, "kinder/ellie.png", 80, 80, RGBA(1, 2, 3, 255));
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    nothing_left_behind();
    clean();   /* a third player */
    make_set();
    add_body(&ZS, "Eve", (const uint32_t[]){ RGBA(10, 0, 0, 255) }, 1);
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    nothing_left_behind();
    clean();   /* a player with a name that is not plain ASCII */
    make_set();
    zw_add(&ZS, "portraets/Ren\xc3\xa9/portraet.png", "x", 1);
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    nothing_left_behind();
    clean();   /* more entries than a set may have */
    zw_reset(&ZS, SET);
    for (unsigned i = 0; i < MP_ART_MAX_FILES + 1; i++) {
        char n[40];
        snprintf(n, sizeof n, "kinder/%u.png", i);
        zw_add(&ZS, n, "", 0);
    }
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    nothing_left_behind();
    clean();   /* a file larger than the limit */
    zw_reset(&ZS, SET);
    zw_add(&ZS, "kinder/ellie.png", GAME, ART_MAX_FILE_KB * 1024u + 1u);
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    nothing_left_behind();
    clean();   /* not a zip at all, and no file */
    MP_CHECK(plat_file_write_atomic(path("rx.zip"), "not a zip, not a zip, not a zip", 31, 0) == MP_OK && build(&LOG, &rep) == MP_E_FORMAT);
    (void)plat_file_remove(path("rx.zip"));
    MP_CHECK(build(&LOG, &rep) == MP_E_AGAIN);
    nothing_left_behind();
    clean();   /* a set cut at any byte: no crash, nothing left behind */
    make_set();
    size_t full = zw_end(&ZS);
    for (size_t cut = 1; cut < full; cut += full / 97 + 1) {
        MP_CHECK(plat_file_write_atomic(path("rx.zip"), SET, cut, 0) == MP_OK);
        MP_CHECK(build(&LOG, &rep) == MP_E_FORMAT);
    }
    nothing_left_behind();
}

static void test_left_out(void)
{
    mp_art_report rep;
    const uint32_t hair[2] = { RGBA(200, 30, 30, 255), RGBA(30, 200, 30, 255) };
    clean();
    make_game(0, 1, 0);
    put_game();
    zw_reset(&ZS, SET);   /* one good kid, one kid of the wrong size, a part with a picture that is not a PNG, a part with 300 colours, a body missing a picture */
    add_plain(&ZS, "kinder/ellie.png", 80, 80, RGBA(1, 2, 3, 255));
    add_plain(&ZS, "kinder/rowan.png", 79, 80, RGBA(1, 2, 3, 255));
    zw_add(&ZS, "teile/haare/kaputt/hair_mid.png", "\x89PNG\r\n\x1a\n\0\0\0\x0d" "IHDR\0\0\0\x28\0\0\0\x28\x08\x06\0\0\0abcd", 33);
    add_plain(&ZS, "koerper/Mia/base_head.png", 16 * 14, 16, RGBA(10, 0, 0, 255));
    const art_teil *t = teil("schuhe");
    for (unsigned i = 0; i < 300; i++)
        PX[i] = RGBA(i & 255, i >> 8, 7, 255);
    memset(PX + 300, 0, (size_t)(t->bilder[0].w * t->bilder[0].n * t->bilder[0].h - 300) * sizeof *PX);
    size_t k = png_of(t->bilder[0].w * t->bilder[0].n, t->bilder[0].h, PX, FILEBUF, sizeof FILEBUF);
    zw_add(&ZS, "teile/schuhe/viele/feet.png", FILEBUF, k);
    add_part(&ZS, "unterteil", "bad_toml", hair, 2, 0);
    zw_add(&ZS, "teile/unterteil/bad_toml/teil.toml", "name = \"x\"\nkategorie = \"nope\"\n", 30);
    add_part(&ZS, "augen", "nachtaugen", hair, 2, 0);
    write_zip(&ZS, "rx.zip");
    int rc1 = build(&LOG, &rep);
    MP_CHECK(rc1 == MP_OK);
    if (rc1 != MP_OK)
        fprintf(stderr, "rc=%d\n%s", rc1, LOGS);
    MP_CHECK(rep.built == 2 && rep.left_out == 5);   /* ellie, nachtaugen */
    MP_CHECK(has(LOGS, "kinder/rowan.png") && has(LOGS, "teile/haare/kaputt") && has(LOGS, "koerper/Mia") && has(LOGS, "teile/schuhe/viele") && has(LOGS, "teile/unterteil/bad_toml"));
    MP_CHECK(slurp("out/fiddle/mt_art.toml", TXT, sizeof TXT) > 0 && has(TXT, "[own.mtb_eyes_nachtaugen]") && !has(TXT, "kaputt"));
    MP_CHECK(slurp("out/fiddle/mt_kids.toml", TXT, sizeof TXT) > 0 && has(TXT, "ellie") && !has(TXT, "rowan"));
    MP_CHECK(plat_fs_is_dir(path("out")) && !plat_fs_is_dir(path("out.new")) && !plat_fs_is_dir(path("out.old")));
    /* the same set again: replaced whole, no .new / .old left, a new random id every time */
    MP_CHECK(slurp("out/animations/Player/MistriaTogetherBilder/spr_mtb_eyes_nachtaugen_eyes.meta.toml", TXT, sizeof TXT) > 0);
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 2);
    MP_CHECK(slurp("out/animations/Player/MistriaTogetherBilder/spr_mtb_eyes_nachtaugen_eyes.meta.toml", TXT2, sizeof TXT2) > 0 && strcmp(TXT, TXT2) != 0);
    MP_CHECK(!plat_fs_is_dir(path("out.new")) && !plat_fs_is_dir(path("out.old")));
    /* nothing usable: the old mod is removed, the game's own pictures stay */
    zw_reset(&ZS, SET);
    add_plain(&ZS, "kinder/rowan.png", 79, 80, RGBA(1, 2, 3, 255));
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 0 && rep.left_out == 1);
    nothing_left_behind();
    /* no game archive: the part and the free-coloured body are left out, the rest still builds */
    (void)plat_fs_remove_tree(path("game"));
    MP_CHECK(plat_fs_mkdir(path("game")) == MP_OK);
    make_set();
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 3 && rep.left_out == 2);   /* the keyed body needs nothing of the game: kid, portrait, Mia; the part and Ari are left out */
    MP_CHECK(plat_fs_is_dir(path("out")) && !plat_fs_is_dir(path("out.new")));
}

/* a part name must be text in its shortest UTF-8 form (an overlong two or three byte form reaches the TOML table raw) and may be 40
 * two-byte characters, as in tools/art_build.py */
static __attribute__((noinline)) void test_names(void)
{
    mp_art_report rep;
    static const char *const bad[] = { "x\xc0\xa2", "\xc1\x9c", "\xe0\x80\xa2", "\xe0\x83\x80" };
    const uint32_t hair[2] = { RGBA(200, 30, 30, 255), RGBA(30, 200, 30, 255) };
    static char long_name[128];
    char dir[16], toml[128];
    snprintf(long_name, sizeof long_name, "name = \"");
    clean();
    make_game(0, 1, 0);
    put_game();
    zw_reset(&ZS, SET);
    for (unsigned i = 0; i < 4; i++) {
        snprintf(dir, sizeof dir, "ovl%u", i);
        add_part(&ZS, "haare", dir, hair, 2, 0);
        snprintf(toml, sizeof toml, "teile/haare/%s/teil.toml", dir);
        char txt[64];
        snprintf(txt, sizeof txt, "name = \"%s\"\nkategorie = \"short_hair\"\n", bad[i]);
        zw_add(&ZS, toml, txt, strlen(txt));
    }
    add_part(&ZS, "haare", "accent", hair, 2, 2);   /* name with an e acute: accepted */
    size_t ln = strlen(long_name);
    for (unsigned i = 0; i < 40; i++, ln += 2)
        memcpy(long_name + ln, "\xc3\xa4", 2);
    snprintf(long_name + ln, sizeof long_name - ln, "\"\nkategorie = \"short_hair\"\n");
    add_part(&ZS, "haare", "wide", hair, 2, 0);
    zw_add(&ZS, "teile/haare/wide/teil.toml", long_name, strlen(long_name));
    write_zip(&ZS, "rx.zip");
    MP_CHECK(build(&LOG, &rep) == MP_OK);
    MP_CHECK(rep.built == 2 && rep.left_out == 4 && has(LOGS, "name must be text"));
    static const char *const tables[] = { "out/momi/cosmetics/mt_bilder.toml", "out/fiddle/player_assets.toml", "out/fiddle/mt_art.toml" };
    for (unsigned k = 0; k < 3; k++) {
        long n = slurp(tables[k], TXT, sizeof TXT);
        for (long i = 0; i < n; i++) {
            unsigned char c = (unsigned char)TXT[i], d = (unsigned char)TXT[i + 1];
            MP_CHECK(c != 0xc0 && c != 0xc1 && !(c == 0xe0 && d >= 0x80 && d <= 0x9f));
        }
    }
    clean();
}

/* a big set of small parts: the tables and the file count are sized for it (tools/art_build.py has no part limit but 2000 files); what does
 * not fit is left out part by part, never the whole build */
static void test_many_parts(int tables)
{
    mp_art_report rep;
    char n[160];
    clean();
    make_game(tables, tables, 0);
    put_game();
    zw_reset(&ZS, SET);
    for (unsigned i = 0; i < 200; i++) {
        snprintf(n, sizeof n, "teile/augen/p%03u/eyes.png", i);
        add_plain(&ZS, n, 16 * 13, 16, RGBA(1 + i % 200, 2, 3, 255));
    }
    write_zip(&ZS, "rx.zip");
    int rc = build(&LOG, &rep);
    MP_CHECK(rc == MP_OK);
    MP_CHECK(rep.built + rep.left_out == 200);
    if (tables)
        MP_CHECK(rep.built == 200 && rep.left_out == 0);   /* six files each: 1200 */
    else
        MP_CHECK(rep.built >= 100 && rep.left_out > 0 && has(LOGS, "LEFT OUT teile/augen/p199") && has(LOGS, "files"));   /* twelve files each: the 2000 are used up */
    MP_CHECK(plat_fs_is_dir(path("out")) && !plat_fs_is_dir(path("out.new")));
    MP_CHECK(slurp("out/fiddle/mt_art.toml", TXT, sizeof TXT) > 0 && has(TXT, "[own.mtb_eyes_p000]") && has(TXT, tables ? "[own.mtb_eyes_p199]" : "[own.mtb_eyes_p100]"));
}

static void test_game_archives(void)
{
    mp_art_report rep;
    clean();
    make_set();
    write_zip(&ZS, "rx.zip");
    /* a modded assets.zip (MOMI's manifest) means the original is assets.bak.zip; without a backup the modded one is all there is */
    make_game(1, 1, 0);
    (void)plat_fs_remove_tree(path("game"));
    MP_CHECK(plat_fs_mkdir(path("game")) == MP_OK);
    write_zip(&ZG, "game/assets.bak.zip");
    make_game(0, 0, 1);
    write_zip(&ZG, "game/assets.zip");
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 5 && rep.tags == 0);   /* the backup has the tables: 1.0.8 */
    (void)plat_file_remove(path("game/assets.bak.zip"));
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 5 && rep.tags == 1);
    /* the game's archive with zip64 end records and a deflated entry the builder never needs */
    make_game(0, 0, 0);
    static const uint8_t zl[] = { 0x01, 0x03, 0x00, 0xfc, 0xff, 'a', 'b', 'c' };
    zw_add_x(&ZG, "x/deflated.bin", zl, sizeof zl, 8, 0, 0);
    ZG.crc[ZG.count - 1] = zfx_crc((const uint8_t *)"abc", 3);
    write_zip(&ZG, "game/assets.zip");
    (void)plat_file_remove(path("game/assets.bak.zip"));
    MP_CHECK(build(&LOG, &rep) == MP_OK && rep.built == 5);
    clean();
}

int main(int argc, char **argv)
{
    if (argc == 4) {   /* the golden driver */
        mp_art_report rep;
        static const mp_log log = { sink, NULL, MP_LOG_INFO };
        int rc = mp_art_build_received(argv[1], argv[2], argv[3], &log, &rep);
        printf("rc=%d built=%u left_out=%u tags=%d sha=%s\n%s", rc, rep.built, rep.left_out, rep.tags, rep.rx_sha256, LOGS);
        return rc == MP_OK ? 0 : 1;
    }
    MP_CHECK(t_tmpdir(root, sizeof root) == 0);
    test_inflate();
    test_png();
    test_build_tags_or_tables(1);
    test_build_tags_or_tables(0);
    test_refused();
    test_left_out();
    test_names();
    test_many_parts(1);
    test_many_parts(0);
    test_game_archives();
    (void)plat_fs_remove_tree(root);
    return mp_test_done("test_artbuild");
}
