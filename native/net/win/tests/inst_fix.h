/* Shared by test_install.c and fakemomi.c (make test-win): what "old", "half" and "new" assets look like. */
#ifndef INST_FIX_H
#define INST_FIX_H
#include "../../tests/zip_fixture.h"

#define FXA_ENTRIES 5u
#define FXA_ENTRY ((size_t)1 << 20 | 1024)                /* four of them: over MP_INSTALL_BUDGET, check and copy take more than one tick */
#define FXA_SIZE ZFX_LEN(FXA_ENTRIES, FXA_ENTRY, 1)
#define FXA_HALF 1000u

/* whole: a complete archive of stored entries with zip64 end records, as the game's assets.zip is, every entry filled from tag on;
 * not whole: n bytes of tag, what a MOMI that was stopped leaves */
static inline void fxa_fill(uint8_t *buf, size_t n, char tag, int whole)
{
    if (!whole || zfx_build(buf, n, tag, FXA_ENTRIES, FXA_ENTRY, 1, NULL) != n)
        memset(buf, tag, n);
}
#endif
