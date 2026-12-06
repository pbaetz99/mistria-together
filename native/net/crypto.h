/* Hashing and signatures for the net part (plan AP6, section 4.1): SHA-256 (BearSSL), HMAC-SHA256 (RFC 2104, vectors RFC 4231)
 * and the Ed25519 check of update bundles (Monocypher, standard Ed25519 with SHA-512 like BouncyCastle's Ed25519Signer).
 * Streaming SHA-256 for bundle files: br_sha256_init/update/out from bearssl_hash.h directly. Constant-time compare and
 * wiping: crypto_verify32 and crypto_wipe from monocypher.h. No allocation, no global state, safe on any thread. */
#ifndef MP_CRYPTO_H
#define MP_CRYPTO_H
#include <stddef.h>
#include <stdint.h>
#include "bearssl_hash.h"

#define MP_SHA256_BYTES   32u
#define MP_ED25519_PUB    32u
#define MP_ED25519_SIG    64u

/* One-shot SHA-256; the context on the stack is wiped. BearSSL's round and out still leave the last block on the stack, so
 * a public entry that hashes secrets calls mp_crypto_scrub_stack before it returns. */
void mp_sha256(uint8_t out[MP_SHA256_BYTES], const void *data, size_t len);

typedef struct mp_hmac_sha256 {
    br_sha256_context inner, outer;
} mp_hmac_sha256;

/* Keys longer than the 64-byte block are hashed first (RFC 2104). final writes the MAC and wipes h. */
void mp_hmac_sha256_init(mp_hmac_sha256 *h, const void *key, size_t key_len);
void mp_hmac_sha256_update(mp_hmac_sha256 *h, const void *data, size_t len);
void mp_hmac_sha256_final(mp_hmac_sha256 *h, uint8_t out[MP_SHA256_BYTES]);

/* Wipes the 4 KiB of stack below the caller's frame, where its callees ran (SHA-256 schedule w[64], out buffer, bignum
 * windows). Deep enough for every callee chain of handshake.c and srp.c (about 1.2 KiB at -O2). */
void mp_crypto_scrub_stack(void);

/* MP_OK when sig is a valid Ed25519 signature of msg under pub, else MP_E_AUTH (also for a non-canonical S or a bad key),
 * MP_E_ARG for NULL pointers. */
int mp_ed25519_check(const uint8_t sig[MP_ED25519_SIG], const uint8_t pub[MP_ED25519_PUB], const void *msg, size_t len);

#endif
