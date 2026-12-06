#include "srp.h"
#include "crypto.h"
#include "mp_err.h"
#include "inner.h"
#include "monocypher.h"
#include <string.h>

/* RFC 5054 appendix A, 2048-bit group, g = 2 (BouncyCastle Srp6StandardGroups.rfc5054_2048); test_handshake checks it
 * against the N the C# side prints. */
static const uint8_t N_BYTES[MP_SRP_BYTES] = {
    0xAC,0x6B,0xDB,0x41, 0x32,0x4A,0x9A,0x9B, 0xF1,0x66,0xDE,0x5E, 0x13,0x89,0x58,0x2F, 0xAF,0x72,0xB6,0x65, 0x19,0x87,0xEE,0x07, 0xFC,0x31,0x92,0x94,
    0x3D,0xB5,0x60,0x50, 0xA3,0x73,0x29,0xCB, 0xB4,0xA0,0x99,0xED, 0x81,0x93,0xE0,0x75, 0x77,0x67,0xA1,0x3D, 0xD5,0x23,0x12,0xAB, 0x4B,0x03,0x31,0x0D,
    0xCD,0x7F,0x48,0xA9, 0xDA,0x04,0xFD,0x50, 0xE8,0x08,0x39,0x69, 0xED,0xB7,0x67,0xB0, 0xCF,0x60,0x95,0x17, 0x9A,0x16,0x3A,0xB3, 0x66,0x1A,0x05,0xFB,
    0xD5,0xFA,0xAA,0xE8, 0x29,0x18,0xA9,0x96, 0x2F,0x0B,0x93,0xB8, 0x55,0xF9,0x79,0x93, 0xEC,0x97,0x5E,0xEA, 0xA8,0x0D,0x74,0x0A, 0xDB,0xF4,0xFF,0x74,
    0x73,0x59,0xD0,0x41, 0xD5,0xC3,0x3E,0xA7, 0x1D,0x28,0x1E,0x44, 0x6B,0x14,0x77,0x3B, 0xCA,0x97,0xB4,0x3A, 0x23,0xFB,0x80,0x16, 0x76,0xBD,0x20,0x7A,
    0x43,0x6C,0x64,0x81, 0xF1,0xD2,0xB9,0x07, 0x87,0x17,0x46,0x1A, 0x5B,0x9D,0x32,0xE6, 0x88,0xF8,0x77,0x48, 0x54,0x45,0x23,0xB5, 0x24,0xB0,0xD5,0x7D,
    0x5E,0xA7,0x7A,0x27, 0x75,0xD2,0xEC,0xFA, 0x03,0x2C,0xFB,0xDB, 0xF5,0x2F,0xB3,0x78, 0x61,0x60,0x27,0x90, 0x04,0xE5,0x7A,0xE6, 0xAF,0x87,0x4E,0x73,
    0x03,0xCE,0x53,0x29, 0x9C,0xCC,0x04,0x1C, 0x7B,0xC3,0x08,0xD8, 0x2A,0x56,0x98,0xF3, 0xA8,0xD0,0xC3,0x82, 0x71,0xAE,0x35,0xF8, 0xE9,0xDB,0xFB,0xB6,
    0x94,0xB5,0xC8,0x03, 0xD8,0x9F,0x7A,0xE4, 0x35,0xDE,0x23,0x6D, 0x52,0x5F,0x54,0x75, 0x9B,0x65,0xE3,0x72, 0xFC,0xD6,0x8E,0xF2, 0x0F,0xA7,0x11,0x1F,
    0x9E,0x4A,0xFF,0x73,
};
static const uint8_t G = 2;

#define TMP_WORDS (sizeof ((mp_srp_work *)0)->tmp / sizeof (uint32_t))

/* Decodes N and k; returns -1/N0 mod 2^31 for the Montgomery steps. */
static uint32_t setup(mp_srp_work *w)
{
    br_sha256_context c;
    br_i31_decode(w->n, N_BYTES, sizeof N_BYTES);
    memset(w->pad[0], 0, MP_SRP_BYTES);
    w->pad[0][MP_SRP_BYTES - 1] = G;
    br_sha256_init(&c);
    br_sha256_update(&c, N_BYTES, sizeof N_BYTES);
    br_sha256_update(&c, w->pad[0], MP_SRP_BYTES);
    br_sha256_out(&c, w->k);
    return br_i31_ninv31(w->n[1]);
}

/* r = base^e mod N; r holds the base (< N) on entry. Fails only if tmp were too small, which the struct rules out. */
static int powmod(mp_srp_work *w, uint32_t *r, const uint8_t *e, size_t elen, uint32_t m0i)
{
    return br_i31_modpow_opt(r, e, elen, w->n, m0i, w->tmp, TMP_WORDS) ? MP_OK : MP_E_ARG;
}

static int gpow(mp_srp_work *w, uint32_t *r, const uint8_t *e, size_t elen, uint32_t m0i)
{
    br_i31_decode_reduce(r, &G, 1, w->n);
    return powmod(w, r, e, elen, m0i);
}

/* d = x*y mod N; x is left in Montgomery form. */
static void mulmod(mp_srp_work *w, uint32_t *d, uint32_t *x, const uint32_t *y, uint32_t m0i)
{
    br_i31_to_monty(x, w->n);
    br_i31_montymul(d, x, y, w->n, m0i);
}

/* u = H(PAD(a) | PAD(b)) for a, b < N in i31 form. */
static void hash_u(mp_srp_work *w, const uint32_t *a, const uint32_t *b)
{
    br_sha256_context c;
    br_i31_encode(w->pad[0], MP_SRP_BYTES, a);
    br_i31_encode(w->pad[1], MP_SRP_BYTES, b);
    br_sha256_init(&c);
    br_sha256_update(&c, w->pad, sizeof w->pad);
    br_sha256_out(&c, w->u);
}

/* e = u*x + a as 65 bytes big-endian (u*x + a < 2^513), schoolbook on 32-bit limbs with fixed loops. */
static void exponent(uint8_t e[65], const uint8_t u[32], const uint8_t x[32], const uint8_t a[32])
{
    uint32_t U[8], X[8], A[8], R[17] = {0};
    for (int i = 0; i < 8; i++) {
        U[i] = br_dec32be(u + 28 - 4 * i);
        X[i] = br_dec32be(x + 28 - 4 * i);
        A[i] = br_dec32be(a + 28 - 4 * i);
    }
    for (int i = 0; i < 8; i++) {
        uint64_t c = 0;
        for (int j = 0; j < 8; j++) {
            c += (uint64_t)U[i] * X[j] + R[i + j];   /* at most (2^32-1)^2 + 2*(2^32-1) = 2^64 - 1 */
            R[i + j] = (uint32_t)c;
            c >>= 32;
        }
        R[i + 8] = (uint32_t)c;
    }
    uint64_t c = 0;
    for (int i = 0; i < 17; i++) {
        c += (uint64_t)R[i] + (i < 8 ? A[i] : 0u);
        R[i] = (uint32_t)c;
        c >>= 32;
    }
    e[0] = (uint8_t)R[16];
    for (int i = 0; i < 16; i++)
        br_enc32be(e + 1 + 4 * (15 - i), R[i]);
    crypto_wipe(X, sizeof X);
    crypto_wipe(A, sizeof A);
    crypto_wipe(R, sizeof R);
}

int mp_srp_host_public(mp_srp_work *w, const uint8_t x[32], const uint8_t b[MP_SRP_PRIV_BYTES],
                       uint8_t v[MP_SRP_BYTES], uint8_t B[MP_SRP_BYTES])
{
    if (!w || !x || !b || !v || !B)
        return MP_E_ARG;
    uint32_t m0i = setup(w);
    int rc = gpow(w, w->t[0], x, 32, m0i);                      /* t0 = v */
    if (rc == MP_OK) {
        br_i31_encode(v, MP_SRP_BYTES, w->t[0]);
        br_i31_decode_reduce(w->t[1], w->k, sizeof w->k, w->n);
        mulmod(w, w->t[2], w->t[1], w->t[0], m0i);              /* t2 = k*v */
        rc = gpow(w, w->t[1], b, MP_SRP_PRIV_BYTES, m0i);       /* t1 = g^b */
    }
    if (rc == MP_OK) {
        uint32_t carry = br_i31_add(w->t[2], w->t[1], 1);
        carry |= NOT(br_i31_sub(w->t[2], w->n, 0));
        br_i31_sub(w->t[2], w->n, carry);
        br_i31_encode(B, MP_SRP_BYTES, w->t[2]);
    }
    crypto_wipe(w, sizeof *w);
    mp_crypto_scrub_stack();
    return rc;
}

int mp_srp_host_secret(mp_srp_work *w, const uint8_t v[MP_SRP_BYTES], const uint8_t b[MP_SRP_PRIV_BYTES],
                       const uint8_t A[MP_SRP_BYTES], const uint8_t B[MP_SRP_BYTES], uint8_t S[MP_SRP_BYTES])
{
    if (!w || !v || !b || !A || !B || !S)
        return MP_E_ARG;
    uint32_t m0i = setup(w);
    int rc = MP_E_AUTH;
    br_i31_decode_reduce(w->t[0], A, MP_SRP_BYTES, w->n);       /* t0 = A mod N */
    if (!br_i31_iszero(w->t[0])) {
        br_i31_decode_reduce(w->t[1], B, MP_SRP_BYTES, w->n);
        hash_u(w, w->t[0], w->t[1]);
        br_i31_decode_reduce(w->t[1], v, MP_SRP_BYTES, w->n);
        rc = powmod(w, w->t[1], w->u, sizeof w->u, m0i);         /* t1 = v^u */
    }
    if (rc == MP_OK) {
        mulmod(w, w->t[2], w->t[0], w->t[1], m0i);              /* t2 = A*v^u */
        rc = powmod(w, w->t[2], b, MP_SRP_PRIV_BYTES, m0i);
    }
    if (rc == MP_OK)
        br_i31_encode(S, MP_SRP_BYTES, w->t[2]);
    crypto_wipe(w, sizeof *w);
    mp_crypto_scrub_stack();
    return rc;
}

int mp_srp_joiner(mp_srp_work *w, const uint8_t x[32], const uint8_t a[MP_SRP_PRIV_BYTES], const uint8_t B[MP_SRP_BYTES],
                  uint8_t A[MP_SRP_BYTES], uint8_t S[MP_SRP_BYTES])
{
    if (!w || !x || !a || !B || !A || !S)
        return MP_E_ARG;
    uint32_t m0i = setup(w);
    int rc = gpow(w, w->t[1], a, MP_SRP_PRIV_BYTES, m0i);       /* t1 = A */
    if (rc == MP_OK) {
        br_i31_encode(A, MP_SRP_BYTES, w->t[1]);
        br_i31_decode_reduce(w->t[0], B, MP_SRP_BYTES, w->n);   /* t0 = B mod N */
        if (br_i31_iszero(w->t[0]))
            rc = MP_E_AUTH;
    }
    if (rc == MP_OK) {
        hash_u(w, w->t[1], w->t[0]);
        rc = gpow(w, w->t[1], x, 32, m0i);                      /* t1 = g^x */
    }
    if (rc == MP_OK) {
        br_i31_decode_reduce(w->t[2], w->k, sizeof w->k, w->n);
        mulmod(w, w->t[3], w->t[2], w->t[1], m0i);              /* t3 = k*g^x */
        br_i31_add(w->t[0], w->n, br_i31_sub(w->t[0], w->t[3], 1));   /* t0 = B - k*g^x mod N */
        exponent(w->e, w->u, x, a);
        rc = powmod(w, w->t[0], w->e, sizeof w->e, m0i);
    }
    if (rc == MP_OK)
        br_i31_encode(S, MP_SRP_BYTES, w->t[0]);
    crypto_wipe(w, sizeof *w);
    mp_crypto_scrub_stack();
    return rc;
}
