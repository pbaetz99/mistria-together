/* Internals shared by update.c, update_store.c and the install step (install_win.c): not an API. */
#ifndef MP_UPDATE_INT_H
#define MP_UPDATE_INT_H
#include "update.h"
#include <stdio.h>

#define SAY(u, ...) mp_logf((u)->env.log, MP_LOG_INFO, "[UPDATE] " __VA_ARGS__)
#define WARN(u, ...) mp_logf((u)->env.log, MP_LOG_WARN, "[UPDATE] " __VA_ARGS__)

static inline uint64_t mp_upd_now(const mp_update *u) { return u->env.mono_ms(u->env.ctx); }
static inline int mp_upd_rd_fh(void *ctx, uint64_t off, void *buf, size_t len) { return plat_fs_pread((const plat_fh *)ctx, off, buf, len); }

/* update_store.c: attempts.txt and mp_update.json */
int mp_upd_is_id(const char *s);                                       /* 64 lower-case hex characters */
int mp_upd_attempts_get(const mp_update *u, const char *id);
void mp_upd_attempts_bump(mp_update *u, const char *id);
void mp_upd_json_escape(char *dst, size_t cap, const char *s);
/* mod_changed: the mod folder was replaced (the mod then says "updated" once it runs in that version) */
void mp_upd_status_write(mp_update *u, const char *state, int64_t seq, const char *version, int mod_changed, int progress);

int64_t mp_upd_floor_seq(const mp_update *u);                         /* what a bundle has to beat: installed.json of this channel or env.min_seq */
int mp_upd_path_of(char *out, const mp_update *u, const char *rel);   /* u->dir/rel; MP_E_LIMIT when too long */

#endif
