/* UDP transport, part 3: the join-code proof over the reliable channel, as the C# relay does it (RelayListener pending judge,
 * LiteNetClient). Before the proof a peer may send only Hello (17 bytes) and Auth (289 bytes) once each; anything else ends it
 * with a plain Disconnect and no event. */
#include "udp_int.h"
#include "monocypher.h"
#include "plat.h"

int udp_chan_put(udp_peer *p, const uint8_t *data, uint32_t len)
{
    uint8_t *b = lnl_chan_reserve(&p->chan, len, NULL);
    if (!b)
        return MP_E_FULL;
    memcpy(b, data, len);
    return MP_OK;
}

void udp_go_live(udp_state *st, udp_peer *p)
{
    p->sealed = p->keyed && !st->cfg.plain;
    if (p->sealed)   /* what waits behind the proof came in plain: anyone could have sent it */
        lnl_chan_drop_ahead(&p->chan);
    lnl_chan_set_window(&p->chan, LNL_WINDOW);
    for (unsigned i = 0; i < LNL_ASM_SLOTS; i++)
        p->chan.asm_buf[i] = st->asm_mem[i];
    p->chan.asm_cap = MP_MAX_UDP_MESSAGE_BYTES;
    udp_reset_rings(st);
    p->frag_id = 0;
    crypto_wipe(&p->hs, sizeof p->hs);
    p->state = PS_LIVE;
    udp_event_push(st, MP_EV_CONNECTED, p->handle, 0, 0, &p->addr);
}

/* ---------------------------------------------------------------- host */
static void host_other(udp_state *st, udp_peer *p) { udp_peer_shut(st, p, 0); }

static void host_hello(udp_state *st, udp_peer *p, const uint8_t *hello)
{
    uint8_t rnd[MP_HS_HOST_RANDOM_BYTES], challenge[MP_HS_CHALLENGE_BYTES];
    if (plat_random(rnd, sizeof rnd) != MP_OK) {
        mp_logf(st->cfg.log, MP_LOG_ERROR, "udp: no random bytes, link closed");
        host_other(st, p);
        return;
    }
    int r = mp_hs_host_start(&p->hs.host, &st->srp, st->key, st->key_len, 0, 0, hello, MP_HS_HELLO_BYTES, rnd, challenge);
    crypto_wipe(rnd, sizeof rnd);
    if (r != MP_OK || udp_chan_put(p, challenge, sizeof challenge) != MP_OK) {
        host_other(st, p);
        return;
    }
    p->hs_stage = 1;
    udp_rtt_sample(p, st->now - p->last_req);
}

static void host_auth(udp_state *st, udp_peer *p, const uint8_t *auth)
{
    uint8_t accept[MP_HS_ACCEPT_BYTES];
    int r = mp_hs_host_verify(&p->hs.host, &st->srp, auth, MP_HS_AUTH_BYTES, accept, p->aead);
    if (r == MP_E_AUTH) {
        mp_guard_failed(st->guard, &p->skey, st->now);
        udp_peer_shut(st, p, MP_REJECT_WRONG_CODE);
        return;
    }
    if (r != MP_OK) {
        host_other(st, p);
        return;
    }
    mp_guard_succeeded(st->guard, &p->skey);
    p->keyed = 1;
    unsigned live = 0;
    for (unsigned i = 0; i < UDP_PEERS; i++)
        live += st->peer[i].state == PS_LIVE;
    if (!st->room || live >= MP_MAX_REMOTE_PEERS) {
        udp_peer_shut(st, p, MP_REJECT_SESSION_FULL);
        return;
    }
    if (udp_chan_put(p, accept, sizeof accept) != MP_OK) {
        host_other(st, p);
        return;
    }
    udp_go_live(st, p);
}

static void host_judge(udp_state *st, udp_peer *p, const uint8_t *msg, uint32_t len)
{
    if (len == MP_HS_HELLO_BYTES && p->hs_stage == 0 && msg[0] == MP_WIRE_HELLO)
        host_hello(st, p, msg);
    else if (len == MP_HS_AUTH_BYTES && p->hs_stage == 1 && msg[0] == MP_WIRE_AUTH)
        host_auth(st, p, msg);
    else
        host_other(st, p);
}

/* ---------------------------------------------------------------- joiner */
void udp_hs_joiner_begin(udp_state *st, udp_peer *p)
{
    uint8_t nonce[MP_HS_NONCE_BYTES], hello[MP_HS_HELLO_BYTES];
    if (plat_random(nonce, sizeof nonce) != MP_OK) {
        mp_logf(st->cfg.log, MP_LOG_ERROR, "udp: no random bytes, attempt ended");
        udp_joiner_fail(st, p, MP_WHY_LOCAL, 1);
        return;
    }
    int r = mp_hs_joiner_start(&p->hs.join, st->key, st->key_len, 0, 0, nonce, hello);
    crypto_wipe(nonce, sizeof nonce);
    if (r != MP_OK || udp_chan_put(p, hello, sizeof hello) != MP_OK) {
        udp_joiner_fail(st, p, MP_WHY_LOCAL, 1);
        return;
    }
    p->hs_stage = 1;
}

static void joiner_challenge(udp_state *st, udp_peer *p, const uint8_t *msg, uint32_t len)
{
    uint8_t rnd[MP_SRP_PRIV_BYTES], auth[MP_HS_AUTH_BYTES];
    if (plat_random(rnd, sizeof rnd) != MP_OK) {
        mp_logf(st->cfg.log, MP_LOG_ERROR, "udp: no random bytes, attempt ended");
        udp_joiner_fail(st, p, MP_WHY_LOCAL, 1);
        return;
    }
    int r = mp_hs_joiner_answer(&p->hs.join, &st->srp, msg, len, rnd, auth, p->aead);
    crypto_wipe(rnd, sizeof rnd);
    if (r == MP_E_AUTH) {
        udp_joiner_fail(st, p, MP_WHY_WRONG_CODE, 1);
    } else if (r == MP_OK) {
        if (udp_chan_put(p, auth, sizeof auth) != MP_OK) {
            udp_joiner_fail(st, p, MP_WHY_LOCAL, 1);
        } else {
            p->hs_stage = 2;
            p->keyed = 1;   /* the host seals from its Accept on */
        }
    }
}

static void joiner_judge(udp_state *st, udp_peer *p, const uint8_t *msg, uint32_t len)
{
    if (len == MP_HS_CHALLENGE_BYTES && p->hs_stage == 1 && msg[0] == MP_WIRE_CHALLENGE) {
        joiner_challenge(st, p, msg, len);
    } else if (p->hs_stage == 2 && len > 0 && msg[0] == MP_WIRE_ACCEPT) {
        if (mp_hs_joiner_proved(&p->hs.join, msg, len) == MP_OK) {
            mp_tally_clear(&st->tally, 0);
            udp_go_live(st, p);
        } else {
            udp_joiner_fail(st, p, MP_WHY_WRONG_CODE, 1);
        }
    }
}

/* ---------------------------------------------------------------- both */
#define DRAIN_GUARD 16u

void udp_hs_drain(udp_state *st)
{
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        udp_peer *p = &st->peer[i];
        for (unsigned n = 0; n < DRAIN_GUARD && p->state == PS_PENDING; n++) {
            const uint8_t *msg;
            uint32_t len;
            int r = lnl_chan_next(&p->chan, &msg, &len);
            if (r == 0)
                break;
            if (r == LNL_BAD) {   /* a fragment before the proof */
                st->stats.violations++;
                if (st->role == UDP_ROLE_HOST)
                    udp_peer_shut(st, p, 0);
                else
                    udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 1);
            } else if (st->role == UDP_ROLE_HOST) {
                host_judge(st, p, msg, len);
            } else {
                joiner_judge(st, p, msg, len);
            }
        }
    }
}
