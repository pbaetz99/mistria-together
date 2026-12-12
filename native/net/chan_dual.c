/* The memory channel with the file channel as fallback, behind chan.h (rules in chan_dual.h). */
#include "chan_dual.h"
#include "mp_err.h"
#include <string.h>

static void use(mp_dual_ch *s, mp_ch *to)
{
    if (s->act == to)
        return;
    s->act = to;
    s->self->name = to->name;
    memcpy(s->f->chan, to->name, strlen(to->name) + 1);   /* "mem" or "file": fits MP_STATUS_TEXT_MAX */
    mp_logf(s->log, MP_LOG_WARN, "[NET] The mod now speaks over the %s channel.", to->name);
    s->resend = 0;
    if (s->cleared)
        to->ops->clear(to);
    else if (s->has_last)
        s->resend = to->ops->send(to, s->last, s->last_len) != MP_OK;   /* AGAIN or an error: again at the next tick */
}

static void dual_tick(mp_ch *c, uint64_t now_ms)
{
    mp_dual_ch *s = c->state;
    s->file->ops->tick(s->file, now_ms);
    if (s->mem)
        s->mem->ops->tick(s->mem, now_ms);
    if (s->resend && s->has_last)
        s->resend = s->act->ops->send(s->act, s->last, s->last_len) != MP_OK;
}

static long dual_recv(mp_ch *c, int kind, const uint8_t **msg)
{
    mp_dual_ch *s = c->state;
    long n = s->mem ? s->mem->ops->recv(s->mem, kind, msg) : 0;
    if (n > 0) {
        if (kind == MP_CH_STATE)
            use(s, s->mem);
        return n;
    }
    n = s->file->ops->recv(s->file, kind, msg);   /* a file left lying here comes at the next call */
    if (n > 0 && kind == MP_CH_STATE)
        use(s, s->file);
    return n;
}

static int dual_send(mp_ch *c, const uint8_t *json, uint32_t len)
{
    mp_dual_ch *s = c->state;
    if (!json)
        return MP_E_ARG;
    if (len <= MP_MAX_JSON_BYTES) {
        memcpy(s->last, json, len);
        s->last_len = len;
        s->has_last = 1;
        s->cleared = 0;
    } else {
        s->has_last = 0;   /* an older text must not come back on a switch */
    }
    s->resend = 0;
    return s->act->ops->send(s->act, json, len);
}

static void dual_clear(mp_ch *c)
{
    mp_dual_ch *s = c->state;
    s->cleared = 1;
    s->has_last = 0;
    s->resend = 0;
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
    s->self = out;
    out->name = s->act->name;
    return MP_OK;
}
