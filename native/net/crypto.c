#include "crypto.h"
#include "mp_err.h"
#include "monocypher.h"
#include "monocypher-ed25519.h"
#include <string.h>

#define BLOCK 64u

void mp_sha256(uint8_t out[MP_SHA256_BYTES], const void *data, size_t len)
{
    br_sha256_context c;
    br_sha256_init(&c);
    br_sha256_update(&c, data, len);
    br_sha256_out(&c, out);
    crypto_wipe(&c, sizeof c);
}

void mp_hmac_sha256_init(mp_hmac_sha256 *h, const void *key, size_t key_len)
{
    uint8_t k[BLOCK] = {0}, pad[BLOCK];
    if (key_len > BLOCK)
        mp_sha256(k, key, key_len);
    else if (key_len)
        memcpy(k, key, key_len);
    for (size_t i = 0; i < BLOCK; i++)
        pad[i] = (uint8_t)(k[i] ^ 0x36u);
    br_sha256_init(&h->inner);
    br_sha256_update(&h->inner, pad, BLOCK);
    for (size_t i = 0; i < BLOCK; i++)
        pad[i] = (uint8_t)(k[i] ^ 0x5cu);
    br_sha256_init(&h->outer);
    br_sha256_update(&h->outer, pad, BLOCK);
    crypto_wipe(k, sizeof k);
    crypto_wipe(pad, sizeof pad);
}

void mp_hmac_sha256_update(mp_hmac_sha256 *h, const void *data, size_t len)
{
    br_sha256_update(&h->inner, data, len);
}

void mp_hmac_sha256_final(mp_hmac_sha256 *h, uint8_t out[MP_SHA256_BYTES])
{
    uint8_t d[MP_SHA256_BYTES];
    br_sha256_out(&h->inner, d);
    br_sha256_update(&h->outer, d, sizeof d);
    br_sha256_out(&h->outer, out);
    crypto_wipe(d, sizeof d);
    crypto_wipe(h, sizeof *h);
}

#define SCRUB_BYTES 4096u

/* noinline and in its own unit, so its frame lies where the caller's callees ran */
__attribute__((noinline)) void mp_crypto_scrub_stack(void)
{
    uint8_t z[SCRUB_BYTES];
    crypto_wipe(z, sizeof z);
}

int mp_ed25519_check(const uint8_t sig[MP_ED25519_SIG], const uint8_t pub[MP_ED25519_PUB], const void *msg, size_t len)
{
    if (!sig || !pub || (!msg && len))
        return MP_E_ARG;
    return crypto_ed25519_check(sig, pub, msg, len) == 0 ? MP_OK : MP_E_AUTH;
}
