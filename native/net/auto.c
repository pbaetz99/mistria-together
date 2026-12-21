/* See auto.h. */
#include "auto.h"
#include "mp_err.h"
#include <string.h>

/* shortcut: ASCII white space and ASCII letters only (C# Trim and OrdinalIgnoreCase also know the Unicode kinds); the address is
 * typed or pasted into the game's own box, upgrade when it can hold anything else */
static int is_ws(char c) { return c == ' ' || (c >= '\t' && c <= '\r'); }

static void trim(char *dst, size_t cap, const char *src)
{
    size_t a = 0, b = strlen(src);
    while (a < b && is_ws(src[a]))
        a++;
    while (b > a && is_ws(src[b - 1]))
        b--;
    if (b - a >= cap)
        b = a + cap - 1;
    memcpy(dst, src + a, b - a);
    dst[b - a] = 0;
}

static int is_steam(const char *s)
{
    static const char lit[] = MP_AUTO_STEAM_ADDR;
    size_t i = 0;
    for (; lit[i]; i++)
        if ((s[i] | 0x20) != lit[i])
            return 0;
    return s[i] == 0;
}

static int same(const mp_auto_want *x, const mp_auto_want *y)
{
    return x->mode == y->mode && x->waits == y->waits && x->port == y->port && x->invite == y->invite &&
           strcmp(x->where, y->where) == 0 && strcmp(x->code, y->code) == 0;
}

void mp_auto_init(mp_auto *a, int32_t default_port)
{
    memset(a, 0, sizeof *a);
    a->last_seq = -1;
    a->default_port = default_port;
}

int mp_auto_step(mp_auto *a, const mp_control *c, int alive, mp_auto_act *act)
{
    if (!a || !c || !act)
        return MP_E_ARG;
    memset(act, 0, sizeof *act);
    if (c->seq == a->last_seq)
        return MP_AUTO_KEEP;
    a->last_seq = c->seq;

    mp_auto_want *w = &act->want;
    w->mode = strcmp(c->mode, "host") == 0 ? MP_AUTO_HOST : strcmp(c->mode, "join") == 0 ? MP_AUTO_JOIN : MP_AUTO_OFF;
    w->port = c->port > 0 && c->port <= 65535 ? c->port : a->default_port;   /* above 65535 a cast would make it 0: any port */
    _Static_assert(sizeof w->code == sizeof c->join_code, "the code is copied whole");
    memcpy(w->code, c->join_code, sizeof w->code);   /* taken as written, spaces and all */
    if (w->mode == MP_AUTO_JOIN) {
        /* a host ignores the address; a joiner's target is the address, or Steam (box ticked, no address, or the word) */
        trim(w->where, sizeof w->where, c->ip);
        if (c->steam || !w->where[0] || is_steam(w->where))
            memcpy(w->where, MP_AUTO_STEAM_ADDR, sizeof MP_AUTO_STEAM_ADDR);
        w->invite = c->invite;
    }
    w->waits = strcmp(c->mode, "off") == 0 && c->steam;
    act->steam = c->steam != 0;

    /* a session that ended by itself (failed, port busy) is started again by the next write */
    if (a->has_running && alive && same(&a->running, w)) {
        /* only the Steam box moved: open or close the Steam door, UDP peers stay */
        if (w->mode == MP_AUTO_HOST && act->steam != a->running_steam) {
            a->running_steam = (uint8_t)act->steam;
            act->what = MP_AUTO_STEAM_DOOR;
        }
        return act->what;
    }
    act->what = MP_AUTO_START;
    act->state = w->mode == MP_AUTO_HOST ? "listening" : w->mode == MP_AUTO_JOIN ? "connecting" : "idle";
    act->role = w->mode == MP_AUTO_HOST ? "host" : w->mode == MP_AUTO_JOIN ? "join" : "off";
    a->has_running = w->mode != MP_AUTO_OFF || w->waits;   /* off without the wait runs nothing */
    a->running = *w;
    a->running_steam = (uint8_t)act->steam;
    return act->what;
}
