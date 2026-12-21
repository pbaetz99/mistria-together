/* The memory channel, with the files only for a loader that has none (S16b). Since 1.0.0 the mod speaks only memory, so with a memory
 * channel the files (out.json, mp_control.json) are not read at all: a file left from an earlier run or written while the game runs
 * must neither start a session nor pass for the mod's state. mp_status.json "chan" says the channel in use, "mem":true that the
 * memory channel is there (the mod's self-test asks this). This file goes when the files go (the net part then uses
 * the memory channel directly). */
#ifndef MP_CHAN_DUAL_H
#define MP_CHAN_DUAL_H
#include "files.h"
#include "mp_log.h"

typedef struct mp_dual_ch {
    mp_ch *file, *mem;          /* mem NULL: the loader has no memory channel, or it did not start */
    mp_ch *act;                 /* the channel in use: mem if there is one, else file */
    mp_files *f;
    const mp_log *log;
} mp_dual_ch;

/* file is required, mem may be NULL. The channel in use starts as mem if there is one. MP_OK or MP_E_ARG. */
int mp_dual_ch_init(mp_dual_ch *s, mp_ch *out, mp_ch *file, mp_ch *mem, mp_files *f, const mp_log *log);

#endif
