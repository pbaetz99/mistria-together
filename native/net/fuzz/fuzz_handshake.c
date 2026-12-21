/* libFuzzer target for the handshake messages (handshake.c, srp.c). The first byte picks the role, the rest is the packet:
 * 0 Hello to a host, 1 Auth to a host with an open challenge, 2 Challenge to a joiner, 3 Accept to a joiner that answered,
 * 4 and 5 like 1 and 2 but forced to the right kind and length, so A and B always reach the bignum code.
 * Invariants: no crash or leak, only the right kind and length is ever taken, no forged Auth or Accept passes, state wiped. */
#include "../handshake.h"
#include "../mp_err.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static const char KEY[] = "momi-mp/fuzz-code";
static const uint8_t RND[MP_HS_HOST_RANDOM_BYTES] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 0x9a, 0x55 };
static const uint8_t NONCE[MP_HS_NONCE_BYTES] = { 7, 7, 7 }, PRIV[MP_SRP_PRIV_BYTES] = { 0x42, 0x17 };

static mp_srp_work work;
static mp_hs_host host0;
static mp_hs_joiner joiner0, answered0;

static int zero(const void *p, size_t n)
{
    const uint8_t *b = p;
    for (size_t i = 0; i < n; i++)
        if (b[i])
            return 0;
    return 1;
}

static void setup(void)
{
    uint8_t hello[MP_HS_HELLO_BYTES], ch[MP_HS_CHALLENGE_BYTES], auth[MP_HS_AUTH_BYTES];
    if (mp_hs_joiner_start(&joiner0, KEY, sizeof KEY - 1, 0, 0, NONCE, hello) != MP_OK
        || mp_hs_host_start(&host0, &work, KEY, sizeof KEY - 1, 0, 0, hello, sizeof hello, RND, ch) != MP_OK)
        abort();
    answered0 = joiner0;
    if (mp_hs_joiner_answer(&answered0, &work, ch, sizeof ch, PRIV, auth, NULL) != MP_OK)
        abort();
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static int ready;
    static uint8_t pkt[MP_HS_AUTH_BYTES];
    if (!ready) {
        setup();
        ready = 1;
    }
    if (size == 0)
        return 0;
    uint8_t op = data[0] % 6u, out[MP_HS_AUTH_BYTES];
    const uint8_t *p = data + 1;
    size_t n = size - 1;
    if (op >= 4) {   /* force kind and length, fill with the input */
        size_t len = op == 4 ? MP_HS_AUTH_BYTES : MP_HS_CHALLENGE_BYTES;
        memset(pkt, 0, sizeof pkt);
        memcpy(pkt + 1, p, n < len - 1 ? n : len - 1);
        pkt[0] = op == 4 ? MP_WIRE_AUTH : MP_WIRE_CHALLENGE;
        p = pkt;
        n = len;
        op -= 3;
    }
    int rc;
    if (op == 0) {
        mp_hs_host h;
        rc = mp_hs_host_start(&h, &work, p, n, 0, 0, p, n, RND, out);
        if ((rc == MP_OK) != (n == MP_HS_HELLO_BYTES && p[0] == MP_WIRE_HELLO))
            abort();
    } else if (op == 1) {
        mp_hs_host h = host0;
        rc = mp_hs_host_verify(&h, &work, p, n, out, NULL);
        if (rc == MP_OK || (rc == MP_E_FORMAT) != (n != MP_HS_AUTH_BYTES || p[0] != MP_WIRE_AUTH)
            || (rc != MP_E_FORMAT && !zero(&h, sizeof h)))
            abort();
    } else if (op == 2) {
        mp_hs_joiner j = joiner0;
        rc = mp_hs_joiner_answer(&j, &work, p, n, PRIV, out, NULL);
        int well_formed = n == MP_HS_CHALLENGE_BYTES && p[0] == MP_WIRE_CHALLENGE;
        if ((rc == MP_E_FORMAT) == well_formed || (rc == MP_OK && (j.stage != 2 || out[0] != MP_WIRE_AUTH))
            || (rc == MP_E_AUTH && !zero(&j, sizeof j)))
            abort();
    } else {
        mp_hs_joiner j = answered0;
        rc = mp_hs_joiner_proved(&j, p, n);
        if (rc != MP_E_AUTH || !zero(&j, sizeof j))
            abort();
    }
    if (!zero(&work, sizeof work))
        abort();
    return 0;
}
