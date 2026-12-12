/* The memory channel with the file channel as its fallback (S16b, betas only). The mod picks the channel (MpChannel.gml): memory
 * by default, the files when its self-test fails, when the memory channel breaks while it runs, or when the player forces them.
 * The net part follows: it looks at both and takes the channel of the mod's last state as the one in use. The partner's side goes
 * only there, and on a change of channel the newest one goes again at once (the session offers a text only when it changed).
 * mp_status.json "chan" says the channel in use, "mem":true that the memory channel is there (the mod's self-test asks this),
 * and a log line says every change. Controls are taken from both channels and do
 * not move it (a mp_control.json left from an earlier run must not pull a memory session onto the files).
 * Removal in 1.0.0 (files gone): this file and chan_dual.c, then net_main.c uses the memory channel directly. */
#ifndef MP_CHAN_DUAL_H
#define MP_CHAN_DUAL_H
#include "files.h"
#include "mp_log.h"

typedef struct mp_dual_ch {
    mp_ch *file, *mem;          /* mem NULL: the loader has no memory channel, or it did not start */
    mp_ch *act;                 /* where the partner's side goes */
    mp_ch *self;                /* its name follows act */
    mp_files *f;
    const mp_log *log;
    uint8_t cleared, has_last;  /* what the session said last: clear, or the text in last */
    uint8_t resend;             /* the switch could not hand last over yet: again at every tick */
    uint32_t last_len;
    uint8_t last[MP_MAX_JSON_BYTES];
} mp_dual_ch;

/* file is required, mem may be NULL. The channel in use starts as mem if there is one. MP_OK or MP_E_ARG. */
int mp_dual_ch_init(mp_dual_ch *s, mp_ch *out, mp_ch *file, mp_ch *mem, mp_files *f, const mp_log *log);

#endif
