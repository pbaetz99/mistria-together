/* The join-code proof of SteamHandshake.cs, bit-equal (plan AP6, 4.1), on UDP (ids 0, 0) and on Steam (SteamIDs):
 * joiner Hello(nonce) -> host Challenge(salt, B) -> joiner Auth(A, M1) -> host Accept(M2). key is the UTF-8 of
 * RelayProtocol.KeyFor(code or token), never sent. MACs: K = HMAC(S, "momi-mp steam key" | T), M1 = HMAC(K, "joiner" | T),
 * M2 = HMAC(K, "host" | T | M1), T = joinerId, hostId (u64 big-endian), nonce, salt, A, B as sent. MACs are compared in
 * constant time. Random bytes come from the caller (plat), so a failed OS random source ends the session there (rule 4.1 c).
 * One try per challenge like the relay: verify, answer and proved wipe their state whatever the outcome, except that a packet
 * of the wrong kind or length (MP_E_FORMAT) leaves it untouched. Not thread-safe: the net thread owns all of it.
 * PF-12: verify and answer can also hand out the session key HMAC(K, "session key" | T) for the UDP AEAD (udp_rx.c); it needs S,
 * so nobody without the code (or v) can make it. The relay knows no such key: the C# handshake is unchanged. */
#ifndef MP_HANDSHAKE_H
#define MP_HANDSHAKE_H
#include <stddef.h>
#include <stdint.h>
#include "srp.h"

/* First byte of each packet (SteamWire.cs) */
#define MP_WIRE_HELLO      0x10u
#define MP_WIRE_ACCEPT     0x11u
#define MP_WIRE_CHALLENGE  0x15u
#define MP_WIRE_AUTH       0x16u

#define MP_HS_NONCE_BYTES  16u
#define MP_HS_SALT_BYTES   16u
#define MP_HS_MAC_BYTES    32u
#define MP_HS_HELLO_BYTES      (1u + MP_HS_NONCE_BYTES)
#define MP_HS_CHALLENGE_BYTES  (1u + MP_HS_SALT_BYTES + MP_SRP_BYTES)
#define MP_HS_AUTH_BYTES       (1u + MP_SRP_BYTES + MP_HS_MAC_BYTES)
#define MP_HS_ACCEPT_BYTES     (1u + MP_HS_MAC_BYTES)
#define MP_HS_HOST_RANDOM_BYTES (MP_HS_SALT_BYTES + MP_SRP_PRIV_BYTES)   /* salt, then b */
#define MP_HS_KEY_BYTES        32u

typedef struct mp_hs_host {
    uint64_t joiner_id, host_id;
    uint8_t  nonce[MP_HS_NONCE_BYTES], salt[MP_HS_SALT_BYTES], b[MP_SRP_PRIV_BYTES];
    uint8_t  v[MP_SRP_BYTES], B[MP_SRP_BYTES];   /* v is secret: it allows an offline guess of the code */
    int      live;                               /* challenge sent, Auth not yet checked */
} mp_hs_host;

typedef struct mp_hs_joiner {
    uint64_t joiner_id, host_id;
    uint8_t  nonce[MP_HS_NONCE_BYTES];
    uint8_t  inner[32];                          /* H(identity ":" key), until the challenge */
    uint8_t  m2[MP_HS_MAC_BYTES];                /* the host's expected proof, after the answer */
    int      stage;                              /* 0 idle, 1 Hello sent, 2 Auth sent */
} mp_hs_joiner;

/* Host, on a Hello: fills challenge. MP_OK, MP_E_FORMAT (not a Hello), MP_E_ARG. */
int mp_hs_host_start(mp_hs_host *h, mp_srp_work *w, const void *key, size_t key_len, uint64_t joiner_id, uint64_t host_id,
                     const uint8_t *hello, size_t hello_len, const uint8_t rnd[MP_HS_HOST_RANDOM_BYTES],
                     uint8_t challenge[MP_HS_CHALLENGE_BYTES]);
/* Host, on the Auth: MP_OK and accept (and key, when not NULL) filled when M1 proves the code; key is written only then.
 * MP_E_AUTH for a wrong code or A mod N == 0; MP_E_FORMAT (not an Auth), MP_E_STATE (no challenge open), MP_E_ARG. */
int mp_hs_host_verify(mp_hs_host *h, mp_srp_work *w, const uint8_t *auth, size_t auth_len,
                      uint8_t accept[MP_HS_ACCEPT_BYTES], uint8_t key[MP_HS_KEY_BYTES]);
void mp_hs_host_wipe(mp_hs_host *h);

/* Joiner: nonce from the caller's random source; fills hello. MP_OK or MP_E_ARG. */
int mp_hs_joiner_start(mp_hs_joiner *j, const void *key, size_t key_len, uint64_t joiner_id, uint64_t host_id,
                       const uint8_t nonce[MP_HS_NONCE_BYTES], uint8_t hello[MP_HS_HELLO_BYTES]);
/* Joiner, on the Challenge: a_rnd is fresh random. MP_OK and auth (and key, when not NULL) filled; the key is good only once
 * mp_hs_joiner_proved says MP_OK. MP_E_AUTH when B mod N == 0 (the relay's "sent nonsense instead of a challenge", wrong_code);
 * MP_E_FORMAT, MP_E_STATE, MP_E_ARG. */
int mp_hs_joiner_answer(mp_hs_joiner *j, mp_srp_work *w, const uint8_t *challenge, size_t challenge_len,
                        const uint8_t a_rnd[MP_SRP_PRIV_BYTES], uint8_t auth[MP_HS_AUTH_BYTES], uint8_t key[MP_HS_KEY_BYTES]);
/* Joiner, on the Accept: MP_OK when the host proved the code, else MP_E_AUTH (any length or kind, like HostProved);
 * MP_E_STATE, MP_E_ARG. */
int mp_hs_joiner_proved(mp_hs_joiner *j, const uint8_t *accept, size_t accept_len);
void mp_hs_joiner_wipe(mp_hs_joiner *j);

#endif
