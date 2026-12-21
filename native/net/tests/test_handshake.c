/* srp.c and handshake.c: replays the C# vectors (handshake_vectors_cs.h) as host and as joiner, C against C with right and
 * wrong codes and ids, malformed and hostile packets (A or B = 0 or N), state and wiping rules.
 * Peer mode for the live run against the relay's SteamHandshake (tests/interop_handshake.sh):
 *   test_handshake --peer host|joiner <key hex> <joiner id> <host id>
 * host:   reads Hello, writes Challenge, reads Auth, writes Accept or "reject".
 * joiner: writes Hello, reads Challenge, writes Auth or "reject", reads Accept, writes "ok" or "fail". One packet per line, hex. */
#include "mp_test.h"
#include "../handshake.h"
#include "../srp.h"
#include "../mp_err.h"
#include "monocypher.h"
#include "handshake_vectors_cs.h"
#include <stdlib.h>
#include <string.h>

static mp_srp_work work;

static size_t unhex(uint8_t *out, size_t cap, const char *hex)
{
    size_t n = strcspn(hex, "\r\n") / 2;
    if (n > cap)
        return 0;
    for (size_t i = 0; i < n; i++) {
        unsigned v;
        if (sscanf(hex + 2 * i, "%2x", &v) != 1)
            return 0;
        out[i] = (uint8_t)v;
    }
    return n;
}

static void put_hex(const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++)
        printf("%02x", p[i]);
    printf("\n");
    fflush(stdout);
}

static int all_zero(const void *p, size_t n)
{
    const uint8_t *b = p;
    for (size_t i = 0; i < n; i++)
        if (b[i])
            return 0;
    return 1;
}

typedef struct {
    uint8_t key[64], nonce[16], rnd[48], a[32], A[256], B[256], m1[32], m2[32], n[256];
    size_t key_len;
} vec;

static void load(vec *v, const struct cs_hs_vector *c)
{
    v->key_len = unhex(v->key, sizeof v->key, c->key);
    unhex(v->nonce, 16, c->nonce);
    unhex(v->rnd, 16, c->salt);
    unhex(v->rnd + 16, 32, c->b);
    unhex(v->a, 32, c->a);
    unhex(v->A, 256, c->A);
    unhex(v->B, 256, c->B);
    unhex(v->m1, 32, c->m1);
    unhex(v->m2, 32, c->m2);
    unhex(v->n, 256, cs_n);
}

static void replay(const struct cs_hs_vector *c)
{
    vec v;
    load(&v, c);
    uint8_t hello[MP_HS_HELLO_BYTES], ch[MP_HS_CHALLENGE_BYTES], auth[MP_HS_AUTH_BYTES], acc[MP_HS_ACCEPT_BYTES];
    mp_hs_host h;
    mp_hs_joiner j;

    /* C host, C# joiner */
    hello[0] = MP_WIRE_HELLO;
    memcpy(hello + 1, v.nonce, 16);
    MP_CHECK(mp_hs_host_start(&h, &work, v.key, v.key_len, c->joiner_id, c->host_id, hello, sizeof hello, v.rnd, ch) == MP_OK);
    MP_CHECK(ch[0] == MP_WIRE_CHALLENGE && memcmp(ch + 1, v.rnd, 16) == 0 && memcmp(ch + 17, v.B, 256) == 0);
    auth[0] = MP_WIRE_AUTH;
    memcpy(auth + 1, v.A, 256);
    memcpy(auth + 257, v.m1, 32);
    MP_CHECK(mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, NULL) == MP_OK);
    MP_CHECK(acc[0] == MP_WIRE_ACCEPT && memcmp(acc + 1, v.m2, 32) == 0);
    MP_CHECK(all_zero(&h, sizeof h) && all_zero(&work, sizeof work));
    if (c->shifted)
        return;

    /* C joiner, C# host */
    MP_CHECK(mp_hs_joiner_start(&j, v.key, v.key_len, c->joiner_id, c->host_id, v.nonce, hello) == MP_OK);
    MP_CHECK(hello[0] == MP_WIRE_HELLO && memcmp(hello + 1, v.nonce, 16) == 0);
    MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch, v.a, auth, NULL) == MP_OK);
    MP_CHECK(auth[0] == MP_WIRE_AUTH && memcmp(auth + 1, v.A, 256) == 0 && memcmp(auth + 257, v.m1, 32) == 0);
    MP_CHECK(all_zero(j.inner, sizeof j.inner));
    acc[0] = MP_WIRE_ACCEPT;
    memcpy(acc + 1, v.m2, 32);
    MP_CHECK(mp_hs_joiner_proved(&j, acc, sizeof acc) == MP_OK);
    MP_CHECK(all_zero(&j, sizeof j));
}

/* A whole C-to-C handshake; returns what the host's verify said and whether the joiner accepted the host's proof.
 * keys[0] gets the host's session key, keys[1] the joiner's (PF-12); both start zero. */
static uint8_t keys[2][MP_HS_KEY_BYTES];
static int c_to_c(const char *hkey, uint64_t hj, uint64_t hh, const char *jkey, uint64_t jj, uint64_t jh, int seed, int *proved)
{
    memset(keys, 0, sizeof keys);
    uint8_t nonce[16], rnd[48], a[32], hello[MP_HS_HELLO_BYTES], ch[MP_HS_CHALLENGE_BYTES], auth[MP_HS_AUTH_BYTES],
        acc[MP_HS_ACCEPT_BYTES];
    for (int i = 0; i < 48; i++)
        rnd[i] = (uint8_t)(seed * 31 + i * 7);
    for (int i = 0; i < 32; i++)
        a[i] = (uint8_t)(seed * 17 + i * 13);
    for (int i = 0; i < 16; i++)
        nonce[i] = (uint8_t)(seed + i);
    mp_hs_host h;
    mp_hs_joiner j;
    *proved = 0;
    if (mp_hs_joiner_start(&j, jkey, strlen(jkey), jj, jh, nonce, hello) != MP_OK
        || mp_hs_host_start(&h, &work, hkey, strlen(hkey), hj, hh, hello, sizeof hello, rnd, ch) != MP_OK
        || mp_hs_joiner_answer(&j, &work, ch, sizeof ch, a, auth, keys[1]) != MP_OK)
        return MP_E_ARG;
    int rc = mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, keys[0]);
    if (rc == MP_OK)
        *proved = mp_hs_joiner_proved(&j, acc, sizeof acc) == MP_OK;
    return rc;
}

static void hostile(void)
{
    vec v;
    load(&v, &cs_hs_vectors[0]);
    const struct cs_hs_vector *c = &cs_hs_vectors[0];
    uint8_t hello[MP_HS_HELLO_BYTES] = { MP_WIRE_HELLO }, ch[MP_HS_CHALLENGE_BYTES], auth[MP_HS_AUTH_BYTES],
        acc[MP_HS_ACCEPT_BYTES], S[256], A[256], one[32] = { 0x80 };
    mp_hs_host h;
    mp_hs_joiner j;

    /* srp.c: A = 0 and A = N are refused (this also pins N to the C# group), A = N + 1 is a value */
    memset(A, 0, sizeof A);
    MP_CHECK(mp_srp_host_secret(&work, v.B, one, A, v.B, S) == MP_E_AUTH);
    MP_CHECK(mp_srp_host_secret(&work, v.B, one, v.n, v.B, S) == MP_E_AUTH);
    memcpy(A, v.n, 256);
    A[255]++;
    MP_CHECK(mp_srp_host_secret(&work, v.B, one, A, v.B, S) == MP_OK);
    MP_CHECK(mp_srp_joiner(&work, one, one, v.n, A, S) == MP_E_AUTH);

    /* host: wrong kind, length or state */
    MP_CHECK(mp_hs_host_start(&h, &work, "k", 1, 0, 0, hello, sizeof hello - 1, v.rnd, ch) == MP_E_FORMAT);
    hello[0] = MP_WIRE_AUTH;
    MP_CHECK(mp_hs_host_start(&h, &work, "k", 1, 0, 0, hello, sizeof hello, v.rnd, ch) == MP_E_FORMAT);
    hello[0] = MP_WIRE_HELLO;
    memcpy(hello + 1, v.nonce, 16);
    MP_CHECK(mp_hs_host_start(&h, &work, NULL, 1, 0, 0, hello, sizeof hello, v.rnd, ch) == MP_E_ARG);
    MP_CHECK(mp_hs_host_start(&h, &work, v.key, v.key_len, c->joiner_id, c->host_id, hello, sizeof hello, v.rnd, ch) == MP_OK);
    auth[0] = MP_WIRE_HELLO;
    memcpy(auth + 1, v.A, 256);
    memcpy(auth + 257, v.m1, 32);
    MP_CHECK(mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, NULL) == MP_E_FORMAT);   /* ignored, challenge stays open */
    MP_CHECK(mp_hs_host_verify(&h, &work, auth, 100, acc, NULL) == MP_E_FORMAT);
    auth[0] = MP_WIRE_AUTH;
    auth[280] ^= 1;                                                                    /* wrong M1 */
    MP_CHECK(mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, NULL) == MP_E_AUTH);
    MP_CHECK(all_zero(&h, sizeof h));
    auth[280] ^= 1;
    MP_CHECK(mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, NULL) == MP_E_STATE);      /* one try per challenge */

    /* host: A = 0 and A = N with any M1 */
    for (int k = 0; k < 2; k++) {
        MP_CHECK(mp_hs_host_start(&h, &work, v.key, v.key_len, 0, 0, hello, sizeof hello, v.rnd, ch) == MP_OK);
        memset(auth + 1, 0, 256);
        if (k)
            memcpy(auth + 1, v.n, 256);
        MP_CHECK(mp_hs_host_verify(&h, &work, auth, sizeof auth, acc, NULL) == MP_E_AUTH);
    }

    /* joiner: state, B = 0 or N, wrong or short Accept */
    memset(&j, 0, sizeof j);
    MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch, v.a, auth, NULL) == MP_E_STATE);
    MP_CHECK(mp_hs_joiner_proved(&j, acc, sizeof acc) == MP_E_STATE);
    for (int k = 0; k < 2; k++) {
        MP_CHECK(mp_hs_joiner_start(&j, v.key, v.key_len, 0, 0, v.nonce, hello) == MP_OK);
        ch[0] = MP_WIRE_CHALLENGE;
        memset(ch + 17, 0, 256);
        if (k)
            memcpy(ch + 17, v.n, 256);
        MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch, v.a, auth, NULL) == MP_E_AUTH);
        MP_CHECK(all_zero(&j, sizeof j));
    }
    MP_CHECK(mp_hs_joiner_start(&j, v.key, v.key_len, 0, 0, v.nonce, hello) == MP_OK);
    MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch - 1, v.a, auth, NULL) == MP_E_FORMAT && j.stage == 1);
    memcpy(ch + 1, v.rnd, 16);
    memcpy(ch + 17, v.B, 256);
    MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch, v.a, auth, NULL) == MP_OK);
    acc[0] = MP_WIRE_ACCEPT;
    memcpy(acc + 1, v.m2, 32);
    MP_CHECK(mp_hs_joiner_proved(&j, acc, sizeof acc - 1) == MP_E_AUTH && all_zero(&j, sizeof j));
    MP_CHECK(mp_hs_joiner_start(&j, v.key, v.key_len, 0, 0, v.nonce, hello) == MP_OK);
    MP_CHECK(mp_hs_joiner_answer(&j, &work, ch, sizeof ch, v.a, auth, NULL) == MP_OK);
    acc[32] ^= 1;
    MP_CHECK(mp_hs_joiner_proved(&j, acc, sizeof acc) == MP_E_AUTH);
}

/* README rule 6: the code must not survive as BearSSL leftovers (SHA-256 schedule and out buffer) on the net thread's stack.
 * Only meaningful without ASan, whose fake stack hides the leftovers: make tsan and the prod run of make test check it. */
static const char stack_code[] = "abcd-efgh-jkm";

static __attribute__((noinline)) void stack_join_start(void)
{
    mp_hs_joiner j;
    uint8_t key[sizeof stack_code - 1], nonce[16] = {0}, hello[MP_HS_HELLO_BYTES];
    memcpy(key, stack_code, sizeof key);
    MP_CHECK(mp_hs_joiner_start(&j, key, sizeof key, 7, 9, nonce, hello) == MP_OK);
    mp_hs_joiner_wipe(&j);
    crypto_wipe(key, sizeof key);
}

/* Counts the code in the stack region the call above used; unsigned char with its address taken is never a trap value. */
static __attribute__((noinline)) int stack_code_hits(void)
{
    /* uninitialized: the product flags (-ftrivial-auto-var-init=zero) would zero it and blind the probe */
    volatile uint8_t below[8192] __attribute__((uninitialized));
    int hits = 0;
    for (size_t i = 0; i + sizeof stack_code - 1 <= sizeof below; i++) {
        size_t k = 0;
        while (k < sizeof stack_code - 1 && below[i + k] == (uint8_t)stack_code[k])
            k++;
        hits += k == sizeof stack_code - 1;
    }
    return hits;
}

static int urandom(uint8_t *p, size_t n)
{
    FILE *f = fopen("/dev/urandom", "rb");
    int ok = f && fread(p, 1, n, f) == n;
    if (f)
        fclose(f);
    return ok;
}

static int peer(int argc, char **argv)
{
    static char line[4096];
    uint8_t key[512], nonce[16], rnd[48], a[32], buf[MP_HS_AUTH_BYTES], out[MP_HS_AUTH_BYTES];
    if (argc != 6 || !urandom(nonce, 16) || !urandom(rnd, 48) || !urandom(a, 32))
        return 2;
    size_t key_len = unhex(key, sizeof key, argv[3]);
    uint64_t jid = strtoull(argv[4], NULL, 10), hid = strtoull(argv[5], NULL, 10);
    if (strcmp(argv[2], "host") == 0) {
        mp_hs_host h;
        if (!fgets(line, sizeof line, stdin)
            || mp_hs_host_start(&h, &work, key, key_len, jid, hid, buf, unhex(buf, sizeof buf, line), rnd, out) != MP_OK)
            return 3;
        put_hex(out, MP_HS_CHALLENGE_BYTES);
        if (!fgets(line, sizeof line, stdin))
            return 3;
        int rc = mp_hs_host_verify(&h, &work, buf, unhex(buf, sizeof buf, line), out, NULL);
        if (rc == MP_OK)
            put_hex(out, MP_HS_ACCEPT_BYTES);
        else
            printf("reject\n");
        return rc == MP_OK || rc == MP_E_AUTH ? 0 : 3;
    }
    mp_hs_joiner j;
    if (mp_hs_joiner_start(&j, key, key_len, jid, hid, nonce, out) != MP_OK)
        return 3;
    put_hex(out, MP_HS_HELLO_BYTES);
    if (!fgets(line, sizeof line, stdin)
        || mp_hs_joiner_answer(&j, &work, buf, unhex(buf, sizeof buf, line), a, out, NULL) != MP_OK)
        return 3;
    put_hex(out, MP_HS_AUTH_BYTES);
    if (!fgets(line, sizeof line, stdin))
        return 3;
    printf(mp_hs_joiner_proved(&j, buf, unhex(buf, sizeof buf, line)) == MP_OK ? "ok\n" : "fail\n");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && strcmp(argv[1], "--peer") == 0)
        return peer(argc, argv);
    for (size_t i = 0; i < sizeof cs_hs_vectors / sizeof cs_hs_vectors[0]; i++)
        replay(&cs_hs_vectors[i]);
    hostile();
    stack_join_start();
    MP_CHECK(stack_code_hits() == 0);
    int proved;
    for (int seed = 0; seed < 4; seed++) {
        MP_CHECK(c_to_c("momi-mp/abc", 0, 0, "momi-mp/abc", 0, 0, seed, &proved) == MP_OK && proved);
        /* PF-12: both sides hold the same session key, never zero, and it differs with each run's randomness */
        uint8_t honest[MP_HS_KEY_BYTES], zero[MP_HS_KEY_BYTES] = { 0 };
        memcpy(honest, keys[0], sizeof honest);
        MP_CHECK(memcmp(keys[0], keys[1], sizeof honest) == 0 && memcmp(honest, zero, sizeof zero) != 0);
        MP_CHECK(c_to_c("momi-mp/abc", 0, 0, "momi-mp/abc", 0, 0, seed + 100, &proved) == MP_OK && memcmp(keys[0], honest, sizeof honest) != 0);
        MP_CHECK(c_to_c("momi-mp/abc", 0, 0, "momi-mp/abd", 0, 0, seed, &proved) == MP_E_AUTH && !proved);
        /* a wrong code: the host gives no key, and what the joiner derived with the same randomness is not the honest key */
        MP_CHECK(memcmp(keys[0], zero, sizeof zero) == 0 && memcmp(keys[1], honest, sizeof honest) != 0);
        MP_CHECK(c_to_c("momi-mp/abc", 1, 2, "momi-mp/abc", 2, 1, seed, &proved) == MP_E_AUTH && !proved);
        MP_CHECK(c_to_c("", 7, 9, "", 7, 9, seed, &proved) == MP_OK && proved);
    }
    return mp_test_done("test_handshake");
}
