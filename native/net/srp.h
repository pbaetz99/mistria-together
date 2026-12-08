/* SRP-6a group arithmetic, bit-equal to BouncyCastle 2.6.2 Srp6Server/Srp6Client with Srp6StandardGroups.rfc5054_2048 and
 * SHA-256 as SteamHandshake.cs uses them (plan 4.1): k = H(N | PAD(g)), u = H(PAD(A mod N) | PAD(B mod N)),
 * host B = (k*v mod N + g^b) mod N and S = (A*v^u)^b mod N, joiner A = g^a and S = (B - k*g^x mod N)^(u*x + a) mod N.
 * x = H(salt | H(identity ":" key)) is made by handshake.c. Elements are 256 bytes big-endian (Fixed in SteamHandshake.cs).
 * Constant time in the secret values (BearSSL i31, fixed exponent lengths). Every call wipes the work area and the stack its
 * callees used before it returns. */
#ifndef MP_SRP_H
#define MP_SRP_H
#include <stddef.h>
#include <stdint.h>

#define MP_SRP_BYTES      256u   /* group element */
#define MP_SRP_PRIV_BYTES 32u    /* private a or b; handshake.c sets the top bit, like BouncyCastle's minimum of 2^255 */
#define MP_SRP_WORDS      68u    /* BearSSL i31 integer of 2048 bits: header word + 67 words of 31 bits */

/* Scratch for one call, about 10 KiB: kept in the net state, not on the stack. One per thread. */
typedef struct mp_srp_work {
    uint32_t n[MP_SRP_WORDS], t[4][MP_SRP_WORDS];
    uint32_t tmp[33u * MP_SRP_WORDS];    /* br_i31_modpow_opt: a 5-bit window needs 2^5 + 1 temporaries */
    uint8_t  pad[2][MP_SRP_BYTES], k[32], u[32], e[65];
} mp_srp_work;

/* Host, at the Hello: verifier v = g^x and public B. MP_OK or MP_E_ARG. */
int mp_srp_host_public(mp_srp_work *w, const uint8_t x[32], const uint8_t b[MP_SRP_PRIV_BYTES],
                       uint8_t v[MP_SRP_BYTES], uint8_t B[MP_SRP_BYTES]);

/* Host, at the Auth: the shared secret S. MP_E_AUTH when A mod N == 0. */
int mp_srp_host_secret(mp_srp_work *w, const uint8_t v[MP_SRP_BYTES], const uint8_t b[MP_SRP_PRIV_BYTES],
                       const uint8_t A[MP_SRP_BYTES], const uint8_t B[MP_SRP_BYTES], uint8_t S[MP_SRP_BYTES]);

/* Joiner, at the Challenge: public A and the shared secret S. MP_E_AUTH when B mod N == 0 (A is still written). */
int mp_srp_joiner(mp_srp_work *w, const uint8_t x[32], const uint8_t a[MP_SRP_PRIV_BYTES], const uint8_t B[MP_SRP_BYTES],
                  uint8_t A[MP_SRP_BYTES], uint8_t S[MP_SRP_BYTES]);

#endif
