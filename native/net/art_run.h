/* B7: the helper's pictures run on Windows (the twin of the AP-38 block in ../shim-spike/install.sh): the partner's set art_rx.zip,
 * written by the net part, is built into mods\MistriaTogetherBilder (artbuild.h, no Python), then MOMI builds it into the game. The
 * helper (install_helper_win.c, mode "art") calls this after the game has ended; the loader starts it when art_rx.sha differs from
 * art_rx.built. Her own sprites folder is not handled here: the setup (Python) builds hers and the partner's together.
 *
 * Files in data_dir (momi_mp): art_rx.built holds the sha of the set tried, written first: a set that breaks the build is never tried
 * again. art_rx.running exists from before MOMI starts until it has ended. MOMI writes assets.zip in place, so before it the run copies
 * assets.zip to assets.zip.artbak (whole or not there). A cut run (power off, helper killed) leaves art_rx.running and the copy: the
 * loader (SteamAPI_InitFlat) renames the copy back over assets.zip at the next game start, and the helper at that game's end builds
 * the game again without the mod. One time limit covers the copy and both MOMI runs (the game that starts meanwhile waits 200 s).
 * art_rx.setup: the mod is too old to say so. */
#ifndef MP_ART_RUN_H
#define MP_ART_RUN_H
#include "artbuild.h"
#include "install.h"

typedef struct mp_art_env {
    const char *data_dir;          /* %LOCALAPPDATA%\FieldsOfMistria\momi_mp */
    const char *game_dir;
    const char *sprites;           /* her own sprites folder: when it exists, nothing is done here */
    const char *momi_exe;
    const uint8_t *momi_sha256;    /* what MOMI must hash to: mp_install_momi_sha256 in the product */
    uint32_t momi_limit_ms;        /* 0: MP_INSTALL_MOMI_LIMIT_MS */
    const mp_log *log;
} mp_art_env;

/* MP_OK: done or nothing to do (a set that was refused or left out counts as done: the log says so); MP_E_STATE: an update has the
 * floor or MOMI is not the pinned file, nothing was changed or run; MP_E_FORMAT: MOMI did not build the game even without the
 * mod (assets.zip is put back as it was; the setup must run); MP_E_TIMEOUT: MOMI ran out of time, assets.zip may be half, the repair
 * above has what it needs; MP_E_FULL, MP_E_IO: no backup, MOMI was not started; MP_E_LIMIT. Blocking: up to the MOMI limit. */
int mp_art_run(const mp_art_env *e);

#endif
