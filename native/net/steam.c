/* Steam transport, see steam.h. Host: SteamHostListener.Loop/Handle/Housekeeping. Joiner: SteamClientLink.Run/Handle/GiveUp.
 * Messages are taken from Steam only in next(), one at a time, so a packet can point into the receive buffer until the next call. */
#include "steam.h"
#include "codec.h"
#include "handshake.h"
#include "monocypher.h"
#include "mp_err.h"
#include "plat.h"
#include <string.h>

#define ST_PEERS     MP_MAX_REMOTE_PEERS
#define ST_PENDING   8u
#define ST_EVENTS    32u
#define ST_TRIED     64u
#define ST_RX_BUDGET 256u      /* messages taken per round */
#define ST_FIND_MS   500u      /* FindEveryMs */
#define ST_KEY_MAX   (MP_INVITE_KEY_MAX + 1u)
#define ST_AWAIT     4u
#define ST_TOUCHED   64u       /* Steam sessions we may have open: closed on stop (steam.h, close) */
_Static_assert(ST_TOUCHED > ST_PEERS + ST_PENDING + 1u, "a full touched list always has one not in use");

enum { ROLE_IDLE = 0, ROLE_HOST, ROLE_JOINER };
enum { J_NONE = 0, J_HELLO, J_AUTH, J_ACCEPTED };

typedef struct st_ring { uint8_t *buf; uint32_t cap, head, used; } st_ring;

typedef struct st_link {      /* a proven partner (host: a joiner; joiner: its host) */
    uint64_t id, last_rx, last_tx;
    uint32_t handle;
    uint8_t  live;
} st_link;

typedef struct st_pending {   /* the host's open challenge to one friend */
    uint64_t id, since;
    uint8_t  used, with_token;
    char     tok[MP_INVITE_TOKEN_CHARS + 1];
    mp_hs_host hs;
} st_pending;

typedef struct st_event {
    uint32_t type, peer;
    uint64_t peer_id;
    uint8_t  why, final;
    uint16_t label_len;
    uint8_t  label[MP_TR_LABEL_MAX];
} st_event;

typedef struct st_state {
    mp_steam_cfg cfg;
    const mp_steam_api *api;
    uint8_t  role, room, off_shown, announced, fresh, invite_only;
    const uint8_t *key, *spare;
    size_t   key_len, spare_len;
    uint8_t  key_token;   /* joiner: key is an invitation token (mp_steam_join_opts) */
    uint64_t now, me, stall_since, preferred;   /* preferred: the partner who proved the code last (SteamPartnerPin) */
    uint64_t partner;                           /* host, invite_only: the partner who joined last, let in without a token */
    uint32_t next_handle, rx_budget, ev_head, ev_count;
    mp_guard *guard;
    unsigned ntouched;
    uint64_t touched[ST_TOUCHED];
    st_link  link[ST_PEERS];
    st_pending pend[ST_PENDING];
    struct {                  /* the joiner's current attempt (SteamClientLink) */
        uint64_t id, partner, deadline, next_find;
        uint8_t  stage, best, had_steam, on_spare;   /* on_spare: this attempt switched to the spare key */
        uint8_t  asked_again;                         /* this attempt sent its Hello again after a TOKEN_VOID (once) */
        unsigned ntried;
        uint64_t tried[ST_TRIED];
        mp_hs_joiner hs;
    } j;
    mp_tally tally;
    struct { uint64_t id, until; } await[ST_AWAIT];   /* joiner: this host holds an invitation for us (INVITE_WAITS): no code Hello to it until then */
    mp_tokens tokens;
    mp_steam_stats stats;
    st_event ev[ST_EVENTS];
    uint8_t  label[MP_TR_LABEL_MAX];
    st_ring  ring[MP_SEND_CLASSES];
    mp_steam_friend friends[MP_STEAM_FRIENDS_MAX];
    mp_srp_work srp;
    uint8_t  rx[MP_STEAM_MAX_MESSAGE_BYTES];
    uint8_t  tx[MP_STEAM_MAX_MESSAGE_BYTES];
    mp_guard own_guard;
} st_state;

static st_state *S(mp_transport *t) { return (st_state *)t->state; }

/* ---------------------------------------------------------------- send rings: whole messages [u32 len][bytes] */
static void ring_copy(const st_ring *r, uint32_t off, uint8_t *dst, uint32_t n)
{
    off %= r->cap;
    uint32_t first = r->cap - off < n ? r->cap - off : n;
    memcpy(dst, r->buf + off, first);
    memcpy(dst + first, r->buf, n - first);
}

static int ring_put(st_ring *r, const uint8_t *msg, uint32_t len)
{
    uint64_t need = 4ull + len;
    if (need > r->cap)
        return MP_E_LIMIT;
    if (need > r->cap - r->used)
        return MP_E_FULL;
    uint8_t hdr[4] = { (uint8_t)len, (uint8_t)(len >> 8), (uint8_t)(len >> 16), (uint8_t)(len >> 24) };
    uint32_t tail = (r->head + r->used) % r->cap;
    for (uint32_t k = 0; k < 4; k++)
        r->buf[(tail + k) % r->cap] = hdr[k];
    tail = (tail + 4) % r->cap;
    uint32_t first = r->cap - tail < len ? r->cap - tail : len;
    memcpy(r->buf + tail, msg, first);
    memcpy(r->buf, msg + first, len - first);
    r->used += (uint32_t)need;
    return MP_OK;
}

static uint32_t ring_peek(const st_ring *r, uint8_t *dst)   /* length of the head message copied to dst, 0 = empty */
{
    if (r->used == 0)
        return 0;
    uint8_t hdr[4];
    ring_copy(r, r->head, hdr, 4);
    uint32_t len = (uint32_t)hdr[0] | (uint32_t)hdr[1] << 8 | (uint32_t)hdr[2] << 16 | (uint32_t)hdr[3] << 24;
    ring_copy(r, r->head + 4, dst, len);
    return len;
}

static void ring_pop(st_ring *r, uint32_t len)
{
    r->head = (r->head + 4 + len) % r->cap;
    r->used -= 4 + len;
}

static void rings_reset(st_state *st)
{
    for (unsigned c = 0; c < MP_SEND_CLASSES; c++)
        st->ring[c].head = st->ring[c].used = 0;
    st->stall_since = 0;
}

/* ---------------------------------------------------------------- small helpers */
static st_link *link_by_id(st_state *st, uint64_t id);
static st_pending *pend_find(st_state *st, uint64_t id);

/* Remembers a Steam session (we sent to them or they to us). A full list closes one that is no longer in use. */
static void touch(st_state *st, uint64_t id)
{
    if (!id)
        return;
    for (unsigned i = 0; i < st->ntouched; i++)
        if (st->touched[i] == id)
            return;
    if (st->ntouched < ST_TOUCHED) {
        st->touched[st->ntouched++] = id;
        return;
    }
    for (unsigned i = 0; i < ST_TOUCHED; i++) {
        uint64_t old = st->touched[i];
        if (!link_by_id(st, old) && !pend_find(st, old) && old != st->j.id) {
            st->api->close(st->api->ctx, old);
            st->touched[i] = id;
            return;
        }
    }
}

static void close_sessions(st_state *st)
{
    for (unsigned i = 0; i < st->ntouched; i++)
        st->api->close(st->api->ctx, st->touched[i]);
    st->ntouched = 0;
}

static int raw(st_state *st, uint64_t to, const uint8_t *d, uint32_t n)
{
    touch(st, to);
    return st->api->send(st->api->ctx, to, d, n);
}

static void control(st_state *st, uint64_t to, uint8_t kind)
{
    raw(st, to, &kind, 1);
}

static void reject(st_state *st, uint64_t to, uint8_t why)
{
    uint8_t p[2] = { MP_STEAM_REJECT, why };
    raw(st, to, p, 2);
}

static void sender_key(mp_sender_key *k, uint64_t id)   /* "steam:<id>" of the C# guard, as its own key family */
{
    k->b[0] = 'S';
    for (int i = 0; i < 8; i++)
        k->b[1 + i] = (uint8_t)(id >> (8 * i));
}

static size_t clean_name(st_state *st, uint64_t id, char *out, size_t cap)
{
    uint8_t rawname[MP_INVITE_NAME_IN_MAX];
    size_t n = st->api->name_of(st->api->ctx, id, rawname, sizeof rawname);
    return mp_invite_clean_name(rawname, n > sizeof rawname ? sizeof rawname : n, out, cap);
}

static void push(st_state *st, uint32_t type, uint32_t peer, uint64_t peer_id, int why, int final)
{
    if (st->ev_count == ST_EVENTS) {   /* cannot happen with one peer and the round budget; keep the newest close */
        st->ev_head = (st->ev_head + 1) % ST_EVENTS;
        st->ev_count--;
    }
    st_event *e = &st->ev[(st->ev_head + st->ev_count++) % ST_EVENTS];
    memset(e, 0, sizeof *e);
    e->type = type;
    e->peer = peer;
    e->peer_id = peer_id;
    e->why = (uint8_t)why;
    e->final = (uint8_t)final;
    if (type == MP_EV_CONNECTED) {
        memcpy(e->label, "steam:", 6);
        e->label_len = (uint16_t)(6 + clean_name(st, peer_id, (char *)e->label + 6, MP_TR_LABEL_MAX - 6));
    }
}

static st_link *link_by_id(st_state *st, uint64_t id)
{
    for (unsigned i = 0; i < ST_PEERS; i++)
        if (st->link[i].live && st->link[i].id == id)
            return &st->link[i];
    return NULL;
}

static st_link *link_by_handle(st_state *st, uint32_t h)
{
    for (unsigned i = 0; i < ST_PEERS; i++)
        if (h && st->link[i].live && st->link[i].handle == h)
            return &st->link[i];
    return NULL;
}

static unsigned live_count(const st_state *st)
{
    unsigned n = 0;
    for (unsigned i = 0; i < ST_PEERS; i++)
        n += st->link[i].live;
    return n;
}

/* A link ends: one CLOSED, nothing sent here (the caller sends Bye or Reject where C# does). */
static void link_gone(st_state *st, st_link *l, int why)
{
    push(st, MP_EV_CLOSED, l->handle, l->id, why, 0);
    memset(l, 0, sizeof *l);
    rings_reset(st);
}

static void pend_free(st_pending *p) { crypto_wipe(p, sizeof *p); }

static st_pending *pend_find(st_state *st, uint64_t id)
{
    for (unsigned i = 0; i < ST_PENDING; i++)
        if (st->pend[i].used && st->pend[i].id == id)
            return &st->pend[i];
    return NULL;
}

/* ---------------------------------------------------------------- host */
static void host_hello(st_state *st, uint64_t from, const st_link *l, const uint8_t *msg)
{
    mp_sender_key sk;
    sender_key(&sk, from);
    /* an invited friend's token, not the join code, is their key while it is valid */
    const char *tok = mp_tokens_for(&st->tokens, from, st->now);
    if (st->invite_only && !tok && (!st->partner || from != st->partner)) {   /* the code alone is not enough: told so before */
        st->stats.uninvited++;                                                /* any proof (no strike for her), no guard budget */
        reject(st, from, MP_REJECT_INVITE_ONLY);
        return;
    }
    /* rated per friend and for the whole host; a locked-out friend gets no answer (a reply would count as wrong_code) */
    if (mp_guard_begin(st->guard, &sk, st->now) != MP_GUARD_ALLOW) {
        st->stats.guard_drops++;
        return;
    }
    if (!l && (!st->room || live_count(st) >= MP_MAX_REMOTE_PEERS)) {   /* before the Auth: "full" after it is a strike (M2) */
        reject(st, from, MP_REJECT_SESSION_FULL);
        return;
    }
    st_pending *p = pend_find(st, from);
    for (unsigned i = 0; !p && i < ST_PENDING; i++)
        if (!st->pend[i].used)
            p = &st->pend[i];
    if (!p) {
        st->stats.pending_full++;
        return;
    }
    pend_free(p);
    char tkey[ST_KEY_MAX];
    const void *key = st->key;
    size_t key_len = st->key_len;
    if (tok) {
        memcpy(p->tok, tok, sizeof p->tok);
        p->with_token = 1;
        key_len = mp_invite_key_for(tkey, p->tok);
        key = tkey;
    }
    uint8_t rnd[MP_HS_HOST_RANDOM_BYTES], ch[MP_HS_CHALLENGE_BYTES];
    int r = plat_random(rnd, sizeof rnd);
    if (r == MP_OK)
        r = mp_hs_host_start(&p->hs, &st->srp, key, key_len, from, st->me, msg, MP_HS_HELLO_BYTES, rnd, ch);
    crypto_wipe(rnd, sizeof rnd);
    crypto_wipe(tkey, sizeof tkey);
    if (r != MP_OK) {
        mp_logf(st->cfg.log, MP_LOG_ERROR, "steam: could not answer a Hello (%s)", mp_err_name(r));
        pend_free(p);
        return;
    }
    p->used = 1;
    p->id = from;
    p->since = st->now;
    raw(st, from, ch, sizeof ch);
}

static void host_auth(st_state *st, uint64_t from, st_link *l, const uint8_t *msg)
{
    st_pending *p = pend_find(st, from);   /* one try per challenge: a replayed Auth finds nothing */
    if (!p) {
        st->stats.ignored++;
        return;
    }
    uint8_t accept[MP_HS_ACCEPT_BYTES];
    char tok[MP_INVITE_TOKEN_CHARS + 1];
    int with_token = p->with_token;
    memcpy(tok, p->tok, sizeof tok);
    int r = mp_hs_host_verify(&p->hs, &st->srp, msg, MP_HS_AUTH_BYTES, accept, NULL);
    pend_free(p);
    char name[MP_INVITE_NAME_MAX + 1];
    mp_sender_key sk;
    sender_key(&sk, from);
    if (r != MP_OK) {
        /* only the invited friend can fail their own token: it is void, their next Hello meets the join code (no miss). The usual
         * cause: she joined with the code while the invitation was on its way (AP-43), so she is asked again, not turned away */
        clean_name(st, from, name, sizeof name);
        if (with_token && st->invite_only && from != st->partner) {   /* the code would not let her in: the invitation stays hers */
            mp_logf(st->cfg.log, MP_LOG_INFO, "steam: %s came with the join code, not the invitation; it waits for them in Steam", name);
            reject(st, from, MP_REJECT_INVITE_WAITS);
        } else if (with_token) {
            mp_tokens_revoke(&st->tokens, from);
            mp_logf(st->cfg.log, MP_LOG_INFO, "steam: %s came with the join code, not the invitation; asking again with the code", name);
            reject(st, from, MP_REJECT_TOKEN_VOID);
        } else {
            mp_guard_failed(st->guard, &sk, st->now);
            mp_logf(st->cfg.log, MP_LOG_WARN, "steam: turned away %s: wrong join code", name);
            reject(st, from, MP_REJECT_WRONG_CODE);
        }
        crypto_wipe(tok, sizeof tok);
        return;
    }
    mp_guard_succeeded(st->guard, &sk);
    if (with_token)
        mp_tokens_admit(&st->tokens, from, tok);
    crypto_wipe(tok, sizeof tok);
    int replaced = 0;
    if (l) {   /* a known partner started over: the old link ends only now that they proved the code */
        link_gone(st, l, MP_WHY_REMOTE);
        replaced = 1;
    }
    if ((!st->room && !replaced) || live_count(st) >= MP_MAX_REMOTE_PEERS) {
        clean_name(st, from, name, sizeof name);
        mp_logf(st->cfg.log, MP_LOG_WARN, "steam: turned away %s: session is full", name);
        reject(st, from, MP_REJECT_SESSION_FULL);
        return;
    }
    st_link *n = NULL;
    for (unsigned i = 0; !n && i < ST_PEERS; i++)
        if (!st->link[i].live)
            n = &st->link[i];
    n->live = 1;
    n->id = from;
    n->handle = st->next_handle++;
    n->last_rx = n->last_tx = st->now;
    rings_reset(st);
    raw(st, from, accept, sizeof accept);
    crypto_wipe(accept, sizeof accept);
    push(st, MP_EV_CONNECTED, n->handle, from, 0, 0);
}

/* 1 = a packet for the session in st->rx[0..len) */
static int host_msg(st_state *st, uint64_t from, uint32_t len)
{
    const uint8_t *d = st->rx;
    if (!st->api->is_friend(st->api->ctx, from)) {   /* strangers never reach the relay */
        st->stats.strangers++;
        return 0;
    }
    st_link *l = link_by_id(st, from);
    if (d[0] == MP_STEAM_HELLO && len == MP_HS_HELLO_BYTES) {
        host_hello(st, from, l, d);
    } else if (d[0] == MP_STEAM_AUTH && len == MP_HS_AUTH_BYTES) {
        host_auth(st, from, l, d);
    } else if (d[0] == MP_STEAM_PING) {
        if (l)
            l->last_rx = st->now;
    } else if (d[0] == MP_STEAM_BYE) {
        st_pending *p = pend_find(st, from);
        if (p)
            pend_free(p);
        if (l)
            link_gone(st, l, MP_WHY_REMOTE);
    } else if (d[0] < MP_STEAM_FIRST_CONTROL && l) {
        l->last_rx = st->now;
        return 1;
    } else {
        st->stats.ignored++;
    }
    return 0;
}

static void host_steam_lost(st_state *st)
{
    for (unsigned i = 0; i < ST_PENDING; i++)
        pend_free(&st->pend[i]);
    for (unsigned i = 0; i < ST_PEERS; i++)
        if (st->link[i].live)
            link_gone(st, &st->link[i], MP_WHY_STEAM_OFF);
    mp_tokens_clear(&st->tokens);
    st->announced = 0;
}

static void host_tick(st_state *st)
{
    uint64_t id = st->api->my_id(st->api->ctx);
    if (!id) {
        if (st->me)
            host_steam_lost(st);
        st->me = 0;
        if (!st->off_shown) {   /* the host's menu says so; UDP stays open meanwhile */
            st->off_shown = 1;
            mp_logf(st->cfg.log, MP_LOG_WARN, "steam: not connected to Steam, waiting for it");
            push(st, MP_EV_STATUS, 0, 0, MP_WHY_STEAM_OFF, 0);
        }
        return;
    }
    st->me = id;
    if (st->off_shown) {
        st->off_shown = 0;
        push(st, MP_EV_STATUS, 0, 0, MP_WHY_LOCAL, 0);
    }
    if (!st->announced) {   /* "Join Game" in the friends list; no secret in it */
        char c[MP_INVITE_CONNECT_MAX];
        mp_invite_format(c, id, NULL);
        st->api->presence(st->api->ctx, "connect", c);
        st->api->presence(st->api->ctx, "status", "Hosting a farm");
        st->announced = 1;
        mp_logf(st->cfg.log, MP_LOG_INFO, "steam: waiting for friends over Steam");
    }
    for (unsigned i = 0; i < ST_PENDING; i++)
        if (st->pend[i].used && st->now - st->pend[i].since > st->cfg.connect_ms)
            pend_free(&st->pend[i]);
    for (unsigned i = 0; i < ST_PEERS; i++) {
        st_link *l = &st->link[i];
        if (!l->live)
            continue;
        if (st->now - l->last_rx > st->cfg.idle_ms)
            link_gone(st, l, MP_WHY_UNREACHABLE);
        else if (st->now - l->last_tx > MP_STEAM_PING_MS) {
            control(st, l->id, MP_STEAM_PING);
            l->last_tx = st->now;
        }
    }
}

/* ---------------------------------------------------------------- joiner */
static int rank(int why)
{
    return why == MP_WHY_INVITE_WAITS ? 5 : why == MP_WHY_WRONG_CODE ? 4 : why == MP_WHY_INVITE_ONLY ? 3 : why == MP_WHY_SESSION_FULL ? 2
         : why ? 1 : 0;
}

static void joiner_end(st_state *st, int why, int final, int bye)
{
    if (st->j.id && bye)
        control(st, st->j.id, MP_STEAM_BYE);
    st_link *l = &st->link[0];
    push(st, MP_EV_CLOSED, l->live ? l->handle : 0, st->j.id, why, final);
    memset(l, 0, sizeof *l);
    crypto_wipe(&st->j, sizeof st->j);
    rings_reset(st);
    st->role = ROLE_IDLE;
    st->key = NULL;
    st->key_len = 0;
}

static void joiner_hello(st_state *st, uint64_t to);

/* This friend is not our partner (or is gone): remember why, let go, the next round asks the next one. again: the host voided an
 * invitation it held for us (TOKEN_VOID); once per attempt the same host is asked again at once with the same key. */
static void joiner_give_up(st_state *st, int why, int again)
{
    uint64_t id = st->j.id;
    if (!again)
        control(st, id, MP_STEAM_BYE);
    /* same host, the other key; not marked as tried. Free only while the first key is the long invite token, never the code (M2) */
    if (why == MP_WHY_WRONG_CODE && st->spare && !st->j.on_spare) {
        st->j.on_spare = 1;
        again = 0;
    } else {
        int blocked = 0;
        if (why == MP_WHY_WRONG_CODE || st->j.stage == J_AUTH)   /* our Auth was one guess at the code: any end now counts (M2), */
            blocked = mp_tally_record(&st->tally, id);              /* also before asking again; the accept clears it */
        again = again && !blocked && !st->j.asked_again;
        if (!again && rank(why) > rank(st->j.best))   /* asked again: its own end says why */
            st->j.best = (uint8_t)why;
        if (!again && st->j.ntried < ST_TRIED)
            st->j.tried[st->j.ntried++] = id;
        if (why == MP_WHY_INVITE_WAITS && st->j.stage == J_AUTH) {   /* it cost that host a strike: no host takes another's place for free */
            unsigned w = 0;
            for (unsigned i = 0; i < ST_AWAIT; i++) {
                if (st->await[i].id == id) { w = i; break; }
                if (st->await[i].until < st->await[w].until) w = i;
            }
            st->await[w].id = id;
            st->await[w].until = st->now + MP_INVITE_TOKEN_LIFE_MS;
        }
    }
    mp_hs_joiner_wipe(&st->j.hs);
    st->j.id = 0;
    st->j.stage = J_NONE;
    st->j.next_find = 0;
    if (again) {
        st->j.asked_again = 1;
        joiner_hello(st, id);
    }
}

static unsigned joiner_skip(const st_state *st, uint64_t *skip)
{
    unsigned n = st->j.ntried;
    memcpy(skip, st->j.tried, n * sizeof *skip);
    for (unsigned i = 0; i < MP_TALLY_SLOTS; i++)
        if (st->tally.count[i] >= MP_TALLY_MAX)
            skip[n++] = st->tally.host[i];
    for (unsigned i = 0; i < ST_AWAIT; i++)
        if (st->await[i].id && st->now < st->await[i].until && st->j.partner != st->await[i].id)
            skip[n++] = st->await[i].id;
    return n;
}

static int all_blocked(const st_state *st, unsigned nf)
{
    unsigned cand = 0;
    for (unsigned i = 0; i < nf; i++) {
        if (!mp_invite_candidate(&st->friends[i], st->cfg.app, st->j.partner))
            continue;
        if (!mp_tally_blocked(&st->tally, st->friends[i].id))
            return 0;
        cand++;
    }
    return cand > 0;
}

static void joiner_hello(st_state *st, uint64_t to)
{
    uint8_t nonce[MP_HS_NONCE_BYTES], hello[MP_HS_HELLO_BYTES];
    char name[MP_INVITE_NAME_MAX + 1];
    int r = plat_random(nonce, sizeof nonce);
    if (r == MP_OK)
        r = mp_hs_joiner_start(&st->j.hs, st->j.on_spare ? st->spare : st->key, st->j.on_spare ? st->spare_len : st->key_len,
                               st->me, to, nonce, hello);
    crypto_wipe(nonce, sizeof nonce);
    if (r != MP_OK) {
        mp_logf(st->cfg.log, MP_LOG_ERROR, "steam: could not start the proof (%s)", mp_err_name(r));
        joiner_end(st, MP_WHY_LOCAL, 1, 0);
        return;
    }
    clean_name(st, to, name, sizeof name);
    mp_logf(st->cfg.log, MP_LOG_INFO, "steam: connecting to %s", name);
    st->j.id = to;
    st->j.stage = J_HELLO;
    st->j.deadline = st->now + st->cfg.connect_ms;
    st->link[0].last_rx = st->link[0].last_tx = st->now;
    raw(st, to, hello, sizeof hello);
}

static void joiner_tick(st_state *st)
{
    if (st->fresh) {
        st->fresh = 0;
        st->j.deadline = st->now + st->cfg.connect_ms;
    }
    uint64_t id = st->api->my_id(st->api->ctx);
    if (!id) {
        if (st->j.had_steam)
            joiner_end(st, MP_WHY_UNREACHABLE, 0, 0);   /* Steam went away */
        else if (st->now > st->j.deadline)
            joiner_end(st, MP_WHY_STEAM_OFF, 0, 0);
        return;
    }
    st->me = id;
    st->j.had_steam = 1;
    if (st->j.stage == J_NONE) {
        if (st->now < st->j.next_find)
            return;
        st->j.next_find = st->now + ST_FIND_MS;
        unsigned nf = st->api->friends(st->api->ctx, st->friends, MP_STEAM_FRIENDS_MAX);
        if (nf > MP_STEAM_FRIENDS_MAX)
            nf = MP_STEAM_FRIENDS_MAX;
        uint64_t skip[ST_TRIED + MP_TALLY_SLOTS + ST_AWAIT];
        unsigned ns = joiner_skip(st, skip);
        int k = mp_invite_pick(st->friends, nf, st->cfg.app, st->j.partner, st->preferred, skip, ns);
        if (k < 0 && !st->j.best && ns > st->j.ntried && !all_blocked(st, nf))
            st->j.best = MP_WHY_INVITE_WAITS;   /* the one left out waits for us in Steam: say that, not "nobody plays" */
        if (k >= 0) {
            joiner_hello(st, st->friends[k].id);
        } else if (st->j.best || all_blocked(st, nf)) {
            int final = all_blocked(st, nf);
            mp_logf(st->cfg.log, MP_LOG_WARN, "%s", final || st->j.best == MP_WHY_WRONG_CODE ? "steam: no Steam friend who plays the game knows our join code"
                    : st->j.best == MP_WHY_INVITE_WAITS ? "steam: the host invited us over Steam; accept the invitation there"
                    : st->j.best == MP_WHY_INVITE_ONLY ? "steam: the farm lets in invited players only; ask the host for a Steam invitation"
                    : "steam: no Steam friend who plays the game answered");   /* silence is not a wrong code (AP-43) */
            joiner_end(st, final || !st->j.best ? MP_WHY_WRONG_CODE : st->j.best, final, 0);   /* final: "choose your farm again" (C# GiveUp) */
        } else if (st->now > st->j.deadline) {
            mp_logf(st->cfg.log, MP_LOG_WARN, "steam: no Steam friend is playing the game");
            joiner_end(st, MP_WHY_NO_PARTNER, 0, 0);
        }
        return;
    }
    if (st->j.stage != J_ACCEPTED) {
        if (st->now > st->j.deadline)
            joiner_give_up(st, MP_WHY_UNREACHABLE, 0);
        return;
    }
    st_link *l = &st->link[0];
    if (st->now - l->last_rx > st->cfg.idle_ms) {
        mp_logf(st->cfg.log, MP_LOG_WARN, "steam: the host went silent");
        joiner_end(st, MP_WHY_UNREACHABLE, 0, 1);
    } else if (st->now - l->last_tx > MP_STEAM_PING_MS) {
        control(st, l->id, MP_STEAM_PING);
        l->last_tx = st->now;
    }
}

static int reject_why(const uint8_t *d, uint32_t len)
{
    if (len > 1 && d[1] == MP_REJECT_SESSION_FULL)
        return MP_WHY_SESSION_FULL;
    if (len > 1 && d[1] == MP_REJECT_VERSION_MISMATCH)
        return MP_WHY_VERSION_MISMATCH;
    if (len > 1 && d[1] == MP_REJECT_INVITE_ONLY)
        return MP_WHY_INVITE_ONLY;
    if (len > 1 && d[1] == MP_REJECT_INVITE_WAITS)
        return MP_WHY_INVITE_WAITS;
    return MP_WHY_WRONG_CODE;   /* a rejection without a reason comes from a wrong code */
}

static int joiner_msg(st_state *st, uint64_t from, uint32_t len)
{
    const uint8_t *d = st->rx;
    if (!st->j.id || from != st->j.id) {
        st->stats.ignored++;
        return 0;
    }
    st->link[0].last_rx = st->now;
    if (d[0] == MP_STEAM_CHALLENGE && st->j.stage == J_HELLO && len == MP_HS_CHALLENGE_BYTES) {
        uint8_t rnd[MP_SRP_PRIV_BYTES], auth[MP_HS_AUTH_BYTES];
        int r = plat_random(rnd, sizeof rnd);
        if (r == MP_OK)
            r = mp_hs_joiner_answer(&st->j.hs, &st->srp, d, len, rnd, auth, NULL);
        crypto_wipe(rnd, sizeof rnd);
        if (r == MP_OK) {
            st->j.stage = J_AUTH;
            raw(st, from, auth, sizeof auth);
        } else if (r == MP_E_RANDOM) {
            joiner_end(st, MP_WHY_LOCAL, 1, 1);
        } else {
            mp_logf(st->cfg.log, MP_LOG_WARN, "steam: a friend sent nonsense instead of a challenge; not trusting it");
            joiner_give_up(st, MP_WHY_WRONG_CODE, 0);
        }
    } else if (d[0] == MP_STEAM_ACCEPT && st->j.stage == J_AUTH) {
        if (mp_hs_joiner_proved(&st->j.hs, d, len) != MP_OK) {   /* only someone who used the code can make it */
            mp_logf(st->cfg.log, MP_LOG_WARN, "steam: a friend does not know our join code; not trusting it");
            joiner_give_up(st, MP_WHY_WRONG_CODE, 0);
            return 0;
        }
        st->j.stage = J_ACCEPTED;
        if (st->j.on_spare || !st->key_token)   /* a token is the host's own: proving it says nothing about the code */
            mp_tally_clear(&st->tally, from);
        for (unsigned i = 0; i < ST_AWAIT; i++)
            if (st->await[i].id == from)
                st->await[i].id = 0;
        st->preferred = from;
        st_link *l = &st->link[0];
        l->live = 1;
        l->id = from;
        l->handle = st->next_handle++;
        l->last_tx = st->now;
        rings_reset(st);
        push(st, MP_EV_CONNECTED, l->handle, from, 0, 0);
    } else if (d[0] == MP_STEAM_REJECT) {
        if (st->j.stage != J_ACCEPTED)
            joiner_give_up(st, reject_why(d, len), st->j.stage == J_AUTH && len > 1 && d[1] == MP_REJECT_TOKEN_VOID);
        else
            joiner_end(st, reject_why(d, len), 0, 0);
    } else if (d[0] == MP_STEAM_BYE) {
        if (st->j.stage != J_ACCEPTED)
            joiner_give_up(st, MP_WHY_UNREACHABLE, 0);
        else
            joiner_end(st, MP_WHY_REMOTE, 0, 0);
    } else if (d[0] < MP_STEAM_FIRST_CONTROL && st->j.stage == J_ACCEPTED) {
        return 1;
    } else {
        st->stats.ignored++;
    }
    return 0;
}

/* ---------------------------------------------------------------- outgoing queue */
static st_link *sending_link(st_state *st)
{
    for (unsigned i = 0; i < ST_PEERS; i++)
        if (st->link[i].live)
            return &st->link[i];
    return NULL;
}

/* State > control > snapshot > update; LimitExceeded means next round, never a wait; full for 10 s closes the link. */
static void pump(st_state *st)
{
    st_link *l = sending_link(st);
    if (!l)
        return;
    for (unsigned c = 0; c < MP_SEND_CLASSES; c++) {
        st_ring *r = &st->ring[c];
        uint32_t len;
        while ((len = ring_peek(r, st->tx)) > 0) {
            int s = raw(st, l->id, st->tx, len);
            if (s == MP_E_FULL) {
                st->stats.steam_full++;
                if (!st->stall_since)
                    st->stall_since = st->now ? st->now : 1;
                else if (st->now - st->stall_since > MP_STEAM_SEND_STALL_MS) {
                    mp_logf(st->cfg.log, MP_LOG_ERROR, "steam: Steam's send buffer stayed full for 10 s; closing the link");
                    if (st->role == ROLE_JOINER)
                        joiner_end(st, MP_WHY_UNREACHABLE, 0, 1);
                    else {
                        control(st, l->id, MP_STEAM_BYE);
                        link_gone(st, l, MP_WHY_UNREACHABLE);
                    }
                }
                return;
            }
            if (s != MP_OK)
                st->stats.steam_failed++;
            else
                l->last_tx = st->now;
            st->stall_since = 0;
            ring_pop(r, len);
        }
    }
}

/* ---------------------------------------------------------------- ops */
static int op_listen(mp_transport *t, const mp_tr_target *at, const void *key, size_t key_len)
{
    st_state *st = S(t);
    (void)at;
    if (!key || key_len == 0)
        return MP_E_ARG;
    if (st->role != ROLE_IDLE)
        return MP_E_STATE;
    if (!st->cfg.guard)
        mp_guard_init(&st->own_guard, st->cfg.log, st->cfg.seed, 0);
    st->role = ROLE_HOST;
    st->room = 0;
    st->key = key;
    st->key_len = key_len;
    st->off_shown = st->announced = 0;
    mp_tokens_clear(&st->tokens);   /* tokens of an earlier run are void */
    return MP_OK;
}

static int op_connect(mp_transport *t, const mp_tr_target *to, const void *key, size_t key_len)
{
    st_state *st = S(t);
    if (!to || !key || key_len == 0)
        return MP_E_ARG;
    if (st->role != ROLE_IDLE)
        return MP_E_STATE;
    crypto_wipe(&st->j, sizeof st->j);
    st->j.partner = to->steam_id;
    st->role = ROLE_JOINER;
    st->key = key;
    st->key_len = key_len;
    st->fresh = 1;
    return MP_OK;
}

int mp_steam_host_rule(mp_transport *t, int invite_only, uint64_t partner)
{
    if (!t || !t->state)
        return MP_E_ARG;
    st_state *st = S(t);
    st->invite_only = invite_only ? 1 : 0;
    st->partner = partner;
    return MP_OK;
}

int mp_steam_host_forget(mp_transport *t)
{
    if (!t || !t->state)
        return MP_E_ARG;
    st_state *st = S(t);
    st->partner = 0;
    mp_tokens_clear(&st->tokens);
    for (unsigned i = 0; i < ST_PENDING; i++)   /* a handshake under way would end in a link and a new pin */
        pend_free(&st->pend[i]);
    return MP_OK;
}

int mp_steam_join_opts(mp_transport *t, uint64_t preferred, const void *spare, size_t spare_len, int key_token)
{
    if (!t || !t->state || (spare && spare_len == 0) || (!spare && spare_len))
        return MP_E_ARG;
    st_state *st = S(t);
    if (st->role != ROLE_IDLE)
        return MP_E_STATE;
    st->preferred = preferred;
    st->spare = spare;
    st->spare_len = spare_len;
    st->key_token = key_token ? 1 : 0;
    return MP_OK;
}

static void op_stop(mp_transport *t)
{
    st_state *st = S(t);
    if (st->role == ROLE_HOST) {
        for (unsigned i = 0; i < ST_PEERS; i++)
            if (st->link[i].live)
                control(st, st->link[i].id, MP_STEAM_BYE);
        if (st->announced && st->api->my_id(st->api->ctx))
            st->api->presence(st->api->ctx, NULL, NULL);   /* the farm is no longer joinable */
    } else if (st->role == ROLE_JOINER && st->j.id) {
        control(st, st->j.id, MP_STEAM_BYE);
    }
    close_sessions(st);   /* after the Byes went to Steam */
    for (unsigned i = 0; i < ST_PENDING; i++)
        pend_free(&st->pend[i]);
    memset(st->link, 0, sizeof st->link);
    crypto_wipe(&st->j, sizeof st->j);
    mp_tokens_clear(&st->tokens);
    rings_reset(st);
    st->ev_head = st->ev_count = 0;
    st->role = ROLE_IDLE;
    st->announced = st->off_shown = 0;
    st->key = st->spare = NULL;
    st->key_len = st->spare_len = 0;
    st->key_token = 0;
    st->preferred = 0;
}

static void op_tick(mp_transport *t, uint64_t now_ms)
{
    st_state *st = S(t);
    st->now = now_ms;
    st->rx_budget = ST_RX_BUDGET;
    if (st->role == ROLE_HOST)
        host_tick(st);
    else if (st->role == ROLE_JOINER)
        joiner_tick(st);
    if (st->role != ROLE_IDLE)
        pump(st);
}

static int pop_event(st_state *st, mp_tr_event *ev)
{
    if (!st->ev_count)
        return 0;
    st_event *e = &st->ev[st->ev_head];
    st->ev_head = (st->ev_head + 1) % ST_EVENTS;
    st->ev_count--;
    memset(ev, 0, sizeof *ev);
    ev->type = e->type;
    ev->peer = e->peer;
    ev->peer_id = e->type == MP_EV_CONNECTED ? e->peer_id : 0;
    ev->why = e->why;
    ev->final = e->final;
    if (e->type == MP_EV_CONNECTED) {
        memcpy(st->label, e->label, e->label_len);
        ev->data = st->label;
        ev->len = e->label_len;
    }
    return 1;
}

static int op_next(mp_transport *t, mp_tr_event *ev)
{
    st_state *st = S(t);
    if (pop_event(st, ev))
        return 1;
    if (st->role == ROLE_IDLE || !st->me || !st->api->my_id(st->api->ctx))
        return 0;
    while (st->role != ROLE_IDLE && st->rx_budget > 0) {
        st->rx_budget--;
        uint64_t from = 0;
        long n = st->api->recv(st->api->ctx, &from, st->rx, sizeof st->rx);
        if (n == MP_E_AGAIN)
            break;
        if (n == MP_E_LIMIT) {   /* the C# side never sends more than 512 KiB in one message */
            touch(st, from);
            st->stats.too_big++;
            continue;
        }
        if (n <= 0 || (size_t)n > sizeof st->rx)
            continue;
        touch(st, from);
        st->stats.received++;
        int pkt = st->role == ROLE_HOST ? host_msg(st, from, (uint32_t)n) : joiner_msg(st, from, (uint32_t)n);
        if (pkt) {
            st_link *l = link_by_id(st, from);
            memset(ev, 0, sizeof *ev);
            ev->type = MP_EV_PACKET;
            ev->peer = l ? l->handle : 0;
            ev->data = st->rx;
            ev->len = (uint32_t)n;
            return 1;
        }
        if (pop_event(st, ev))
            return 1;
    }
    return 0;
}

static int op_send(mp_transport *t, uint32_t peer, int cls, const uint8_t *pkt, uint32_t len)
{
    st_state *st = S(t);
    if (!pkt || len == 0 || cls < 0 || cls >= MP_SEND_CLASSES)
        return MP_E_ARG;
    if (len > MP_STEAM_MAX_MESSAGE_BYTES)
        return MP_E_LIMIT;
    if (!link_by_handle(st, peer))
        return MP_E_STATE;
    int r = ring_put(&st->ring[cls], pkt, len);
    if (r == MP_E_FULL)
        st->stats.send_full[cls]++;
    return r;
}

static void op_close(mp_transport *t, uint32_t peer, int rej)
{
    st_state *st = S(t);
    st_link *l = link_by_handle(st, peer);
    if (!l)
        return;
    if (rej)
        reject(st, l->id, (uint8_t)rej);
    else
        control(st, l->id, MP_STEAM_BYE);
    if (st->role == ROLE_JOINER)
        joiner_end(st, MP_WHY_LOCAL, 0, 0);
    else
        link_gone(st, l, MP_WHY_LOCAL);
}

static void op_set_room(mp_transport *t, int has_room) { S(t)->room = has_room ? 1 : 0; }

static unsigned op_socks(mp_transport *t, plat_sock *out, unsigned cap)
{
    (void)t; (void)out; (void)cap;
    return 0;
}

static const mp_transport_ops OPS = { op_listen, op_connect, op_stop, op_tick, op_next, op_send, op_close, op_set_room, op_socks };

/* ---------------------------------------------------------------- setup */
void mp_steam_cfg_default(mp_steam_cfg *cfg)
{
    memset(cfg, 0, sizeof *cfg);
    cfg->app = MP_STEAM_GAME_APP;
    cfg->connect_ms = MP_STEAM_CONNECT_TIMEOUT_MS;
    cfg->idle_ms = MP_STEAM_IDLE_TIMEOUT_MS;
}

static uint32_t ring_bytes(const mp_steam_cfg *cfg, unsigned c)
{
    return cfg->ring_bytes[c] ? cfg->ring_bytes[c] : MP_STEAM_RING_DEFAULT;
}

size_t mp_steam_mem_bytes(const mp_steam_cfg *cfg)
{
    if (!cfg || !cfg->api)
        return 0;
    size_t n = (sizeof(st_state) + 15u) & ~(size_t)15u;
    for (unsigned c = 0; c < MP_SEND_CLASSES; c++) {
        uint32_t b = ring_bytes(cfg, c);
        if (b < 64u || b > 64u * 1024u * 1024u)
            return 0;
        n += ((size_t)b + 15u) & ~(size_t)15u;
    }
    return n;
}

int mp_steam_init(mp_transport *t, void *mem, size_t mem_size, const mp_steam_cfg *cfg)
{
    size_t need = mp_steam_mem_bytes(cfg);
    if (!t || !mem || need == 0 || ((uintptr_t)mem & 15u))
        return MP_E_ARG;
    const mp_steam_api *a = cfg->api;
    if (!a->my_id || !a->send || !a->recv || !a->friends || !a->is_friend || !a->name_of || !a->presence || !a->invite ||
        !a->join_request || !a->launch_line || !a->close)
        return MP_E_ARG;
    if (mem_size < need)
        return MP_E_FULL;
    memset(mem, 0, sizeof(st_state));
    st_state *st = mem;
    st->cfg = *cfg;
    if (!st->cfg.app)
        st->cfg.app = MP_STEAM_GAME_APP;
    if (!st->cfg.connect_ms)
        st->cfg.connect_ms = MP_STEAM_CONNECT_TIMEOUT_MS;
    if (!st->cfg.idle_ms)
        st->cfg.idle_ms = MP_STEAM_IDLE_TIMEOUT_MS;
    if (!st->cfg.seed && plat_random(&st->cfg.seed, sizeof st->cfg.seed) != MP_OK)
        return MP_E_RANDOM;
    st->api = a;
    st->guard = cfg->guard ? cfg->guard : &st->own_guard;
    if (!cfg->guard)
        mp_guard_init(&st->own_guard, cfg->log, st->cfg.seed, 0);
    st->next_handle = 1;
    mp_tally_init(&st->tally);
    uint8_t *p = (uint8_t *)mem + ((sizeof(st_state) + 15u) & ~(size_t)15u);
    for (unsigned c = 0; c < MP_SEND_CLASSES; c++) {
        uint32_t b = ring_bytes(cfg, c);
        st->ring[c].buf = p;
        st->ring[c].cap = b;
        p += ((size_t)b + 15u) & ~(size_t)15u;
    }
    memset(t, 0, sizeof *t);
    t->ops = &OPS;
    t->state = st;
    t->max_packet = MP_STEAM_MAX_MESSAGE_BYTES;
    t->kind = MP_TR_STEAM;
    t->throttles_states = 1;
    return MP_OK;
}

void mp_steam_stats_get(const mp_transport *t, mp_steam_stats *out)
{
    const st_state *st = t->state;
    *out = st->stats;
    out->peers = live_count(st);
    out->pending = 0;
    for (unsigned i = 0; i < ST_PENDING; i++)
        out->pending += st->pend[i].used;
}

int mp_steam_invite(mp_transport *t, uint64_t friend_id)
{
    if (!t || !t->state || friend_id == 0)
        return MP_E_ARG;
    st_state *st = S(t);
    if (st->role != ROLE_HOST || !st->me || !st->api->my_id(st->api->ctx))
        return MP_E_STATE;
    uint8_t rnd[MP_INVITE_TOKEN_RANDOM];
    char tok[MP_INVITE_TOKEN_CHARS + 1], c[MP_INVITE_CONNECT_MAX], name[MP_INVITE_NAME_MAX + 1];
    if (plat_random(rnd, sizeof rnd) != MP_OK)
        return MP_E_RANDOM;
    mp_tokens_issue(&st->tokens, friend_id, rnd, st->now, tok);
    mp_invite_format(c, st->me, tok);
    int sent = st->api->invite(st->api->ctx, friend_id, c);
    crypto_wipe(rnd, sizeof rnd);
    crypto_wipe(tok, sizeof tok);
    crypto_wipe(c, sizeof c);
    clean_name(st, friend_id, name, sizeof name);
    if (sent == 1) {
        mp_logf(st->cfg.log, MP_LOG_INFO, "steam: invited %s to the farm", name);
        return MP_OK;
    }
    mp_tokens_revoke(&st->tokens, friend_id);
    mp_logf(st->cfg.log, MP_LOG_ERROR, "steam: Steam would not send the invitation to %s", name);
    return MP_E_IO;
}

#define JOIN_POLL_MAX 16u   /* requests looked at per call */

static int join_none(uint64_t *host, char *token, int *has_token)
{
    *host = 0;
    *has_token = 0;
    crypto_wipe(token, MP_INVITE_TOKEN_CHARS + 1);
    return 0;
}

int mp_steam_join_poll(const mp_steam_api *api, const mp_log *log, int *launch_seen, uint64_t *host,
                       char token[MP_INVITE_TOKEN_CHARS + 1], int *has_token)
{
    if (!api || !launch_seen || !host || !token || !has_token)
        return 0;
    if (!api->my_id(api->ctx))
        return join_none(host, token, has_token);
    if (!*launch_seen) {   /* Steam started the game for this very click: once per run */
        char line[MP_INVITE_LAUNCH_MAX];
        *launch_seen = 1;
        size_t n = api->launch_line(api->ctx, line, sizeof line);
        int ok = mp_invite_parse_launch(line, n < sizeof line ? n : sizeof line, host, token, has_token) == MP_OK &&
                 api->is_friend(api->ctx, *host);
        crypto_wipe(line, sizeof line);
        if (ok)
            return 1;
    }
    for (unsigned k = 0; k < JOIN_POLL_MAX; k++) {
        uint64_t from = 0;
        char c[MP_INVITE_MAX_CHARS + 2];
        if (api->join_request(api->ctx, &from, c, sizeof c) != 1)
            break;
        c[sizeof c - 1] = 0;
        int r = mp_invite_parse(c, strlen(c), host, token, has_token);
        crypto_wipe(c, sizeof c);
        if (r != MP_OK)
            mp_logf(log, MP_LOG_WARN, "steam: ignored a join request that is not ours");
        else if (*host != from)
            mp_logf(log, MP_LOG_WARN, "steam: ignored a join request whose host is not its sender");
        else if (!api->is_friend(api->ctx, from))
            mp_logf(log, MP_LOG_WARN, "steam: ignored a join request from someone who is not a friend");
        else
            return 1;
    }
    return join_none(host, token, has_token);
}
