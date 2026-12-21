/* The partner's pictures set built into the pictures mod without Python (B7, AP-38): the Windows twin of tools/art_build.py --received.
 * art_rx.zip (written by the net part, checked by nothing yet) is the host's pictures in the layout of the sprites folder; this
 * turns it into the mod folder mods\MistriaTogetherBilder that MOMI installs. Everything that reaches the game is made here from
 * decoded pixels (names, metas, tags, tables): nothing of the partner's bytes is copied (a meta of his could carry replace_id or
 * an outfit tag of the base body). Only the game's own wardrobe icons are copied from the game's archive.
 *
 * The limits are the ones of unpack_received in tools/art_build.py: a set larger than MP_ART_MAX_SET bytes, more than
 * MP_ART_MAX_FILES entries, a file larger than ART_MAX_FILE_KB, a name outside the sprites folder's layout, an encrypted, deflated
 * or zip64 entry, a size or CRC the entry does not hold, more than MP_ART_MAX_PLAYERS players under koerper/ and portraets/ (plain
 * ASCII names), more than MP_ART_MAX_PIXELS pixels in all: the whole set is refused (MP_E_FORMAT, nothing is written). A
 * picture or part that cannot be used is left out with a line in the log, the rest is built. Differences from the Python
 * builder (all stricter): entries must be stored (the host writes them so), a part's teil.toml must be the two lines the host
 * writes, a part name may hold ASCII, Latin letters (U+00C0..U+017F) and typographic quotes only.
 *
 * No malloc: one block from plat_mem_take (about 10 MB), no recursion. Files are written to <out>.new and renamed in whole. */
#ifndef MP_ARTBUILD_H
#define MP_ARTBUILD_H
#include <stddef.h>
#include <stdint.h>
#include "mp_log.h"

#define MP_ART_MAX_SET     (32u * 1024u * 1024u)   /* tools/art_build.py MAX_SET_BYTES, mp_limits.h MP_MAX_ART_BYTES */
#define MP_ART_MAX_FILES   2000u                   /* MAX_FILES */
#define MP_ART_MAX_PIXELS  (16u << 20)             /* MAX_RX_PIXELS */
#define MP_ART_MAX_PLAYERS 2u                      /* MAX_RX_PLAYERS */
#define MP_ART_MOD         "MistriaTogetherBilder"

typedef struct art_bild { const char *name; uint16_t w, h, n; } art_bild;   /* one picture strip: n frames of w x h */
typedef struct art_teil {
    const char *art, *slot, *symbol, *cats[8];
    uint8_t ncats;
    art_bild bilder[4];
    uint8_t nb;
} art_teil;

/* Builds <out> (the mod folder) from the set zip_path for the game in game_dir (assets.zip / assets.bak.zip). MP_OK: built, or
 * nothing in the set could be used (then <out> is removed and the game's own pictures stay); the report counts what was built
 * and left out. MP_E_FORMAT: the set is refused whole; MP_E_AGAIN: no such file; MP_E_FULL: no memory; MP_E_IO; MP_E_LIMIT. */
typedef struct mp_art_report { unsigned built, left_out; char rx_sha256[65]; int tags; } mp_art_report;
int mp_art_build_received(const char *zip_path, const char *game_dir, const char *out, const mp_log *log, mp_art_report *rep);

/* The pieces, exported for the tests. inflate: raw deflate, or a zlib stream with its Adler-32 checked, -> out (exactly out_len
 * bytes and no more), MP_OK or MP_E_FORMAT. */
int mp_art_inflate(const uint8_t *in, size_t n, uint8_t *out, size_t out_len);
int mp_art_zlib_inflate(const uint8_t *in, size_t n, uint8_t *out, size_t out_len);
/* PNG -> RGBA pixels (r in the low byte); exact/most as in tools/art_build.py read_png. Returns NULL or a static reason. */
const char *mp_art_png_decode(const uint8_t *png, size_t n, unsigned ew, unsigned eh, unsigned mw, unsigned mh, uint32_t *px, size_t cap_px, unsigned *w, unsigned *h);
/* RGBA pixels -> an 8-bit RGBA PNG (stored deflate blocks); returns the length or 0 when cap is too small. */
size_t mp_art_png_encode(unsigned w, unsigned h, const uint32_t *px, uint8_t *out, size_t cap);

#endif
