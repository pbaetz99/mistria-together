/* Internals shared by update.c, update_offer.c and the install step (install_win.c): not an API. */
#ifndef MP_UPDATE_INT_H
#define MP_UPDATE_INT_H
#include "update.h"
#include <stdio.h>

enum { SAY_NO_KEY, SAY_OLD, SAY_FAILED_BEFORE, SAY_DISK, SAY_STRAY, SAY_BAD_PIECE, SAY_NO_READ, SAY_NO_OPEN, SAY_REFUSED };

#define SAY(u, ...) mp_logf((u)->env.log, MP_LOG_INFO, "[UPDATE] " __VA_ARGS__)
#define WARN(u, ...) mp_logf((u)->env.log, MP_LOG_WARN, "[UPDATE] " __VA_ARGS__)

static inline uint64_t mp_upd_now(const mp_update *u) { return u->env.mono_ms(u->env.ctx); }
static inline int mp_upd_bound(const mp_update *u) { return u->env.bound(u->env.ctx); }
/* 1 the first time per session for this bit: a message that is logged once, not on every offer or piece */
static inline int mp_upd_once(mp_update *u, unsigned bit)
{
    if (u->said & (1u << bit))
        return 0;
    u->said |= 1u << bit;
    return 1;
}
static inline int mp_upd_rd_fh(void *ctx, uint64_t off, void *buf, size_t len) { return plat_fs_pread((const plat_fh *)ctx, off, buf, len); }

/* update_store.c: attempts.txt and mp_update.json */
int mp_upd_is_id(const char *s);                                       /* 64 lower-case hex characters */
int mp_upd_attempts_get(const mp_update *u, const char *id);
void mp_upd_attempts_bump(mp_update *u, const char *id);
void mp_upd_json_escape(char *dst, size_t cap, const char *s);
/* mod_changed: the mod folder was replaced (the mod then says "updated" once it runs in that version) */
void mp_upd_status_write(mp_update *u, const char *state, int64_t seq, const char *version, int mod_changed, int progress);

int64_t mp_upd_floor_seq(const mp_update *u);                         /* what a bundle has to beat: installed.json or env.min_seq */
int mp_upd_path_of(char *out, const mp_update *u, const char *rel);   /* u->dir/rel; MP_E_LIMIT when too long */
int mp_upd_send_msg(mp_update *u, const mp_msg *m);
int mp_upd_send_gone(mp_update *u, const char *id);

/* update_offer.c: this side's own bundle */
void mp_upd_offer_tick(mp_update *u, uint64_t now);   /* looks at offer/bundle.mmpu when due and tells the partner what changed; bound only */
void mp_upd_serve(mp_update *u, const mp_msg *m);     /* the partner's GET */

#endif
