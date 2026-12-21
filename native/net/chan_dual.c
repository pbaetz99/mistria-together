/* The memory channel with the file channel as fallback, behind chan.h (rules in chan_dual.h). */
#include "chan_dual.h"
#include "mp_err.h"
#include <string.h>

static void dual_tick(mp_ch *c, uint64_t now_ms)
{
    mp_dual_ch *s = c->state;
    if (s->mem)
        s->mem->ops->tick(s->mem, now_ms);   /* with a memory channel the files are not looked at: the mod no longer writes them (1.0.0) */
    else
        s->file->ops->tick(s->file, now_ms);
}

static long dual_recv(mp_ch *c, int kind, const uint8_t **msg)
{
    mp_dual_ch *s = c->state;
    if (s->mem)
        return s->mem->ops->recv(s->mem, kind, msg);   /* never the files: a file left or written meanwhile is not the mod's */
    return s->file->ops->recv(s->file, kind, msg);
}

static int dual_send(mp_ch *c, const uint8_t *json, uint32_t len)
{
    mp_dual_ch *s = c->state;
    return json ? s->act->ops->send(s->act, json, len) : MP_E_ARG;
}

static void dual_clear(mp_ch *c)
{
    mp_dual_ch *s = c->state;
    s->act->ops->clear(s->act);
}

static const mp_ch_ops dual_ops = { dual_tick, dual_recv, dual_send, dual_clear };

int mp_dual_ch_init(mp_dual_ch *s, mp_ch *out, mp_ch *file, mp_ch *mem, mp_files *f, const mp_log *log)
{
    if (!s || !out || !file || !f || !log)
        return MP_E_ARG;
    memset(s, 0, sizeof *s);
    s->file = file;
    s->mem = mem;
    s->act = mem ? mem : file;
    s->f = f;
    s->log = log;
    memcpy(f->chan, s->act->name, strlen(s->act->name) + 1);
    f->mem = mem != NULL;
    out->ops = &dual_ops;
    out->state = s;
    out->name = s->act->name;
    return MP_OK;
}
