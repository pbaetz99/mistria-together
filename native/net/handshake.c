#include "handshake.h"
#include "crypto.h"
#include "mp_err.h"
#include "monocypher.h"
#include <string.h>

typedef struct {
    uint64_t joiner_id, host_id;
    const uint8_t *nonce, *salt, *A, *B;
} transcript;

static void put_dec(br_sha256_context *c, uint64_t v)
{
    char d[20];
    size_t i = sizeof d;
    do {
        d[--i] = (char)('0' + v % 10u);
        v /= 10u;
    } while (v);
    br_sha256_update(c, d + i, sizeof d - i);
}

/* H(I ":" P) with I = "momi-mp steam <joiner>><host>" (SteamHandshake.Identity), the inner hash of x */
static void inner_hash(uint8_t out[32], const void *key, size_t key_len, uint64_t joiner_id, uint64_t host_id)
{
    br_sha256_context c;
    br_sha256_init(&c);
    br_sha256_update(&c, "momi-mp steam ", 14);
    put_dec(&c, joiner_id);
    br_sha256_update(&c, ">", 1);
    put_dec(&c, host_id);
    br_sha256_update(&c, ":", 1);
    br_sha256_update(&c, key, key_len);
    br_sha256_out(&c, out);
    crypto_wipe(&c, sizeof c);
}

/* x = H(salt | H(I ":" P)) */
static void x_of(uint8_t x[32], const uint8_t salt[MP_HS_SALT_BYTES], const uint8_t inner[32])
{
    br_sha256_context c;
    br_sha256_init(&c);
    br_sha256_update(&c, salt, MP_HS_SALT_BYTES);
    br_sha256_update(&c, inner, 32);
    br_sha256_out(&c, x);
    crypto_wipe(&c, sizeof c);
}

static void put_transcript(mp_hmac_sha256 *h, const transcript *t)
{
    uint8_t be[16];
    for (int i = 0; i < 8; i++) {
        be[i] = (uint8_t)(t->joiner_id >> (56 - 8 * i));
        be[8 + i] = (uint8_t)(t->host_id >> (56 - 8 * i));
    }
    mp_hmac_sha256_update(h, be, sizeof be);
    mp_hmac_sha256_update(h, t->nonce, MP_HS_NONCE_BYTES);
    mp_hmac_sha256_update(h, t->salt, MP_HS_SALT_BYTES);
    mp_hmac_sha256_update(h, t->A, MP_SRP_BYTES);
    mp_hmac_sha256_update(h, t->B, MP_SRP_BYTES);
}

/* SteamHandshake.Mac: HMAC(HMAC(S, "momi-mp steam key" | T), label | T | extra) */
static void mac(uint8_t out[MP_HS_MAC_BYTES], const uint8_t S[MP_SRP_BYTES], const char *label, size_t label_len,
                const transcript *t, const uint8_t *extra)
{
    mp_hmac_sha256 h;
    uint8_t key[MP_SHA256_BYTES];
    mp_hmac_sha256_init(&h, S, MP_SRP_BYTES);
    mp_hmac_sha256_update(&h, "momi-mp steam key", 17);
    put_transcript(&h, t);
    mp_hmac_sha256_final(&h, key);
    mp_hmac_sha256_init(&h, key, sizeof key);
    mp_hmac_sha256_update(&h, label, label_len);
    put_transcript(&h, t);
    if (extra)
        mp_hmac_sha256_update(&h, extra, MP_HS_MAC_BYTES);
    mp_hmac_sha256_final(&h, out);
    crypto_wipe(key, sizeof key);
}

void mp_hs_host_wipe(mp_hs_host *h)
{
    if (h)
        crypto_wipe(h, sizeof *h);
}

void mp_hs_joiner_wipe(mp_hs_joiner *j)
{
    if (j)
        crypto_wipe(j, sizeof *j);
}

int mp_hs_host_start(mp_hs_host *h, mp_srp_work *w, const void *key, size_t key_len, uint64_t joiner_id, uint64_t host_id,
                     const uint8_t *hello, size_t hello_len, const uint8_t rnd[MP_HS_HOST_RANDOM_BYTES],
                     uint8_t challenge[MP_HS_CHALLENGE_BYTES])
{
    if (!h || !w || (!key && key_len) || (!hello && hello_len) || !rnd || !challenge)
        return MP_E_ARG;
    if (hello_len != MP_HS_HELLO_BYTES || hello[0] != MP_WIRE_HELLO)
        return MP_E_FORMAT;
    mp_hs_host_wipe(h);
    h->joiner_id = joiner_id;
    h->host_id = host_id;
    memcpy(h->nonce, hello + 1, MP_HS_NONCE_BYTES);
    memcpy(h->salt, rnd, MP_HS_SALT_BYTES);
    memcpy(h->b, rnd + MP_HS_SALT_BYTES, MP_SRP_PRIV_BYTES);
    h->b[0] |= 0x80u;
    uint8_t inner[32], x[32];
    inner_hash(inner, key, key_len, joiner_id, host_id);
    x_of(x, h->salt, inner);
    int rc = mp_srp_host_public(w, x, h->b, h->v, h->B);
    crypto_wipe(inner, sizeof inner);
    crypto_wipe(x, sizeof x);
    mp_crypto_scrub_stack();
    if (rc != MP_OK) {
        mp_hs_host_wipe(h);
        return rc;
    }
    challenge[0] = MP_WIRE_CHALLENGE;
    memcpy(challenge + 1, h->salt, MP_HS_SALT_BYTES);
    memcpy(challenge + 1 + MP_HS_SALT_BYTES, h->B, MP_SRP_BYTES);
    h->live = 1;
    return MP_OK;
}

int mp_hs_host_verify(mp_hs_host *h, mp_srp_work *w, const uint8_t *auth, size_t auth_len,
                      uint8_t accept[MP_HS_ACCEPT_BYTES], uint8_t key[MP_HS_KEY_BYTES])
{
    if (!h || !w || (!auth && auth_len) || !accept)
        return MP_E_ARG;
    if (!h->live)
        return MP_E_STATE;
    if (auth_len != MP_HS_AUTH_BYTES || auth[0] != MP_WIRE_AUTH)
        return MP_E_FORMAT;
    const uint8_t *A = auth + 1, *given = auth + 1 + MP_SRP_BYTES;
    uint8_t S[MP_SRP_BYTES], m1[MP_HS_MAC_BYTES];
    int rc = mp_srp_host_secret(w, h->v, h->b, A, h->B, S);
    if (rc == MP_OK) {
        const transcript t = { h->joiner_id, h->host_id, h->nonce, h->salt, A, h->B };
        mac(m1, S, "joiner", 6, &t, NULL);
        if (crypto_verify32(m1, given) == 0) {
            accept[0] = MP_WIRE_ACCEPT;
            mac(accept + 1, S, "host", 4, &t, m1);
            if (key)
                mac(key, S, "session key", 11, &t, NULL);
        } else {
            rc = MP_E_AUTH;
        }
    }
    crypto_wipe(S, sizeof S);
    crypto_wipe(m1, sizeof m1);
    mp_hs_host_wipe(h);
    mp_crypto_scrub_stack();
    return rc;
}

int mp_hs_joiner_start(mp_hs_joiner *j, const void *key, size_t key_len, uint64_t joiner_id, uint64_t host_id,
                       const uint8_t nonce[MP_HS_NONCE_BYTES], uint8_t hello[MP_HS_HELLO_BYTES])
{
    if (!j || (!key && key_len) || !nonce || !hello)
        return MP_E_ARG;
    mp_hs_joiner_wipe(j);
    j->joiner_id = joiner_id;
    j->host_id = host_id;
    memcpy(j->nonce, nonce, MP_HS_NONCE_BYTES);
    inner_hash(j->inner, key, key_len, joiner_id, host_id);
    mp_crypto_scrub_stack();
    hello[0] = MP_WIRE_HELLO;
    memcpy(hello + 1, nonce, MP_HS_NONCE_BYTES);
    j->stage = 1;
    return MP_OK;
}

int mp_hs_joiner_answer(mp_hs_joiner *j, mp_srp_work *w, const uint8_t *challenge, size_t challenge_len,
                        const uint8_t a_rnd[MP_SRP_PRIV_BYTES], uint8_t auth[MP_HS_AUTH_BYTES], uint8_t key[MP_HS_KEY_BYTES])
{
    if (!j || !w || (!challenge && challenge_len) || !a_rnd || !auth)
        return MP_E_ARG;
    if (j->stage != 1)
        return MP_E_STATE;
    if (challenge_len != MP_HS_CHALLENGE_BYTES || challenge[0] != MP_WIRE_CHALLENGE)
        return MP_E_FORMAT;
    const uint8_t *salt = challenge + 1, *B = challenge + 1 + MP_HS_SALT_BYTES;
    uint8_t a[MP_SRP_PRIV_BYTES], x[32], S[MP_SRP_BYTES];
    memcpy(a, a_rnd, sizeof a);
    a[0] |= 0x80u;
    x_of(x, salt, j->inner);
    int rc = mp_srp_joiner(w, x, a, B, auth + 1, S);
    if (rc == MP_OK) {
        const transcript t = { j->joiner_id, j->host_id, j->nonce, salt, auth + 1, B };
        auth[0] = MP_WIRE_AUTH;
        mac(auth + 1 + MP_SRP_BYTES, S, "joiner", 6, &t, NULL);
        mac(j->m2, S, "host", 4, &t, auth + 1 + MP_SRP_BYTES);
        if (key)
            mac(key, S, "session key", 11, &t, NULL);
        crypto_wipe(j->inner, sizeof j->inner);
        j->stage = 2;
    } else {
        mp_hs_joiner_wipe(j);
    }
    crypto_wipe(a, sizeof a);
    crypto_wipe(x, sizeof x);
    crypto_wipe(S, sizeof S);
    mp_crypto_scrub_stack();
    return rc;
}

int mp_hs_joiner_proved(mp_hs_joiner *j, const uint8_t *accept, size_t accept_len)
{
    if (!j || (!accept && accept_len))
        return MP_E_ARG;
    if (j->stage != 2)
        return MP_E_STATE;
    int rc = accept_len == MP_HS_ACCEPT_BYTES && accept[0] == MP_WIRE_ACCEPT && crypto_verify32(j->m2, accept + 1) == 0
        ? MP_OK : MP_E_AUTH;
    mp_hs_joiner_wipe(j);
    return rc;
}
