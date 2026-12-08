/* crypto.c: SHA-256 (FIPS 180-2 examples), HMAC-SHA256 (RFC 4231 cases 1, 2, 6, 7, also fed in pieces), Ed25519 (RFC 8032
 * tests 1 and 2, and signatures BouncyCastle made through UpdateKeys.Sign, from handshake_vectors_cs.h). */
#include "mp_test.h"
#include "../crypto.h"
#include "../mp_err.h"
#include "handshake_vectors_cs.h"
#include <string.h>

static size_t unhex(uint8_t *out, size_t cap, const char *hex)
{
    size_t n = strlen(hex) / 2;
    for (size_t i = 0; i < n && i < cap; i++) {
        unsigned v;
        sscanf(hex + 2 * i, "%2x", &v);
        out[i] = (uint8_t)v;
    }
    return n <= cap ? n : 0;
}

static int same(const uint8_t *got, const char *hex)
{
    uint8_t want[64];
    size_t n = unhex(want, sizeof want, hex);
    return n && memcmp(got, want, n) == 0;
}

static void hmac_case(const uint8_t *key, size_t key_len, const char *msg, const char *want)
{
    uint8_t out[32];
    mp_hmac_sha256 h;
    mp_hmac_sha256_init(&h, key, key_len);
    mp_hmac_sha256_update(&h, msg, strlen(msg));
    mp_hmac_sha256_final(&h, out);
    MP_CHECK(same(out, want));
    mp_hmac_sha256_init(&h, key, key_len);   /* the same in one-byte pieces */
    for (size_t i = 0; msg[i]; i++)
        mp_hmac_sha256_update(&h, msg + i, 1);
    mp_hmac_sha256_final(&h, out);
    MP_CHECK(same(out, want));
    uint8_t zero[sizeof h] = {0};
    MP_CHECK(memcmp(&h, zero, sizeof h) == 0);   /* final wiped the context */
}

static void ed_case(const char *pub_hex, const char *msg_hex, const char *sig_hex)
{
    static uint8_t msg[4096];
    uint8_t pub[32], sig[64];
    MP_CHECK(unhex(pub, sizeof pub, pub_hex) == 32 && unhex(sig, sizeof sig, sig_hex) == 64);
    size_t len = unhex(msg, sizeof msg, msg_hex);
    MP_CHECK(mp_ed25519_check(sig, pub, msg, len) == MP_OK);
    sig[63] ^= 0x01;                          /* S changed */
    MP_CHECK(mp_ed25519_check(sig, pub, msg, len) == MP_E_AUTH);
    sig[63] ^= 0x01;
    sig[0] ^= 0x80;                           /* R changed */
    MP_CHECK(mp_ed25519_check(sig, pub, msg, len) == MP_E_AUTH);
    sig[0] ^= 0x80;
    pub[5] ^= 0x10;                           /* other key */
    MP_CHECK(mp_ed25519_check(sig, pub, msg, len) == MP_E_AUTH);
    pub[5] ^= 0x10;
    uint8_t longer[4097];
    memcpy(longer, msg, len);
    longer[len] = 0;                          /* message with one more byte */
    MP_CHECK(mp_ed25519_check(sig, pub, longer, len + 1) == MP_E_AUTH);
}

int main(void)
{
    uint8_t out[32];
    mp_sha256(out, "abc", 3);
    MP_CHECK(same(out, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"));
    mp_sha256(out, NULL, 0);
    MP_CHECK(same(out, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));

    uint8_t k20[20], k131[131];
    memset(k20, 0x0b, sizeof k20);
    memset(k131, 0xaa, sizeof k131);
    hmac_case(k20, sizeof k20, "Hi There", "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");
    hmac_case((const uint8_t *)"Jefe", 4, "what do ya want for nothing?",
              "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");
    hmac_case(k131, sizeof k131, "Test Using Larger Than Block-Size Key - Hash Key First",
              "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54");
    hmac_case(k131, sizeof k131, "This is a test using a larger than block-size key and a larger than block-size data. The key "
              "needs to be hashed before being used by the HMAC algorithm.",
              "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2");

    ed_case("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b");
    ed_case("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
            "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00");
    for (size_t i = 0; i < sizeof cs_ed_vectors / sizeof cs_ed_vectors[0]; i++)
        ed_case(cs_ed_vectors[i].pub, cs_ed_vectors[i].msg, cs_ed_vectors[i].sig);

    /* S >= L (S + L of a valid signature) must be refused, as BouncyCastle does */
    uint8_t pub[32], sig[64];
    unhex(pub, 32, "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
    unhex(sig, 64, "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b");
    static const uint8_t L[32] = { 0xed,0xd3,0xf5,0x5c,0x1a,0x63,0x12,0x58,0xd6,0x9c,0xf7,0xa2,0xde,0xf9,0xde,0x14,
                                   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x10 };   /* little-endian */
    unsigned c = 0;
    for (int i = 0; i < 32; i++) {
        c += (unsigned)sig[32 + i] + L[i];
        sig[32 + i] = (uint8_t)c;
        c >>= 8;
    }
    MP_CHECK(c == 0 && mp_ed25519_check(sig, pub, NULL, 0) == MP_E_AUTH);
    MP_CHECK(mp_ed25519_check(NULL, pub, NULL, 0) == MP_E_ARG);
    MP_CHECK(mp_ed25519_check(sig, pub, NULL, 1) == MP_E_ARG);
    (void)cs_hs_vectors;
    (void)cs_n;
    return mp_test_done("test_crypto");
}
