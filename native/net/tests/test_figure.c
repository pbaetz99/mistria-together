/* Packet kind 6 (one section of the joiner's figure) and the figure key against the relay: tests/golden/figure.txt is what
 * RelayPacketCodec, FigureInbox and FigureKey make of the same inputs (gen/FigureGolden.cs). After that what the relay has no
 * verdict for: the wrong direction, the bounds by hand, bad arguments, and where the net part is stricter (broken UTF-8). */
#include "../codec.h"
#include "../crypto.h"
#include "../figure.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include "golden.h"
#include "mp_test.h"
#include <stdlib.h>
#include <string.h>

#define S(lit) (const uint8_t *)(lit), (sizeof(lit) - 1)
#define T0 5000000u   /* the golden rate lines also step back in time */

static char line[GOLDEN_LINE];
static uint8_t big[2 + MP_MAX_FIGURE_PART_BYTES], out[2 + MP_MAX_FIGURE_PART_BYTES], ga[4096], gb[4096];

static int take_as(mp_figure_rx *rx, int kind, const uint8_t *json, size_t n, int bound, uint64_t now)
{
    mp_packet p = { (uint8_t)kind, json, (uint32_t)n };
    return mp_figure_accept(rx, &p, bound, now);
}

/* a fresh host with a bound joiner */
static int take(const uint8_t *json, size_t n)
{
    mp_figure_rx rx;
    mp_figure_rx_init(&rx, 1);
    return take_as(&rx, MP_PKT_FIGURE, json, n, 1, T0);
}

static void differs(const char *what, unsigned n)
{
    mp_test_failed++;
    fprintf(stderr, "figure.txt: %s line %u differs from C#\n", what, n);
}

/* {"d":"xx..x"} of len bytes behind the kind byte in big */
static void fill(size_t len)
{
    big[0] = MP_PKT_FIGURE;
    memcpy(big + 1, "{\"d\":\"", 6);
    memset(big + 7, 'x', len - 8);
    memcpy(big + 1 + len - 2, "\"}", 2);
}

static const char *text(const char *w, uint8_t *buf, size_t cap)
{
    if (strcmp(w, "null") == 0)
        return NULL;
    int n = golden_hex(w, buf, cap - 1);
    buf[n > 0 ? n : 0] = 0;
    return (const char *)buf;
}

static void test_golden(void)
{
    static const struct { const char *name; unsigned long long v; } K[] = {
        { "kind_FigurePart", MP_PKT_FIGURE }, { "MaxFigurePartBytes", MP_MAX_FIGURE_PART_BYTES },
        { "FigurePartsPerSecond", MP_FIGURE_PARTS_PER_SECOND }, { "FigureBurst", MP_FIGURE_BURST },
        { "MaxFigureQueued", MP_MAX_FIGURE_QUEUED }, { "FigureSendMinInterval", MP_FIGURE_SEND_MIN_MS },
    };
    unsigned consts = 0, encs = 0, decs = 0, sizes = 0, accepts = 0, others = 0, rates = 0, keys = 0;
    mp_figure_rx one;
    mp_figure_rx_init(&one, 1);
    FILE *f = fopen("tests/golden/figure.txt", "r");
    MP_CHECK(f != NULL);
    char *w[8];
    while (f && fgets(line, sizeof line, f)) {
        int nw = golden_words(line, w, 8);
        mp_packet p;
        mp_test_checks++;
        if (nw == 3 && strcmp(w[0], "const") == 0) {
            unsigned i = 0;
            while (i < sizeof K / sizeof K[0] && strcmp(K[i].name, w[1]) != 0)
                i++;
            if (i == sizeof K / sizeof K[0] || K[i].v != strtoull(w[2], NULL, 10))
                differs(w[1], consts);
            consts++;
        } else if (nw == 3 && strcmp(w[0], "enc") == 0) {
            int n = golden_hex(w[1], ga, sizeof ga), m = golden_hex(w[2], gb, sizeof gb);
            int k = mp_codec_enc_figure(out, sizeof out, ga, (size_t)n);
            if (k != m || memcmp(out, gb, (size_t)m) != 0 || mp_codec_decode(out, (size_t)k, &p) != MP_OK || p.kind != MP_PKT_FIGURE ||
                p.data != out + 1 || p.len != (uint32_t)n || memcmp(p.data, ga, (size_t)n) != 0)
                differs("enc", encs);
            encs++;
        } else if (nw == 3 && strcmp(w[0], "dec") == 0) {
            int n = golden_hex(w[1], ga, sizeof ga);
            if ((mp_codec_decode(ga, (size_t)n, &p) == MP_OK) != atoi(w[2]))
                differs("dec", decs);
            decs++;
        } else if (nw == 5 && strcmp(w[0], "size") == 0) {
            size_t len = (size_t)atol(w[1]);
            uint8_t hash[MP_SHA256_BYTES];
            int dec = atoi(w[3]);
            fill(len);
            mp_sha256(hash, big, 1 + len);
            int k = mp_codec_enc_figure(out, sizeof out, big + 1, len);
            if (golden_hex(w[2], ga, sizeof ga) != (int)MP_SHA256_BYTES || memcmp(hash, ga, MP_SHA256_BYTES) != 0 ||
                (dec ? k != (int)(1 + len) || memcmp(out, big, 1 + len) != 0 : k != MP_E_ARG) ||
                mp_codec_decode(big, 1 + len, &p) != (dec ? MP_OK : MP_E_LIMIT) || (take(big + 1, len) == MP_OK) != atoi(w[4]))
                differs("size", sizes);
            sizes++;
        } else if (nw == 3 && strcmp(w[0], "accept") == 0) {
            int n = golden_hex(w[1], ga, sizeof ga);
            if ((take(ga, (size_t)n) == MP_OK) != atoi(w[2]))
                differs("accept", accepts);
            accepts++;
        } else if (nw == 3 && (strcmp(w[0], "unbound") == 0 || strcmp(w[0], "otherkind") == 0)) {
            int n = golden_hex(w[1], ga, sizeof ga), unbound = w[0][0] == 'u';
            mp_figure_rx rx;
            mp_figure_rx_init(&rx, 1);
            if ((take_as(&rx, unbound ? MP_PKT_FIGURE : MP_PKT_DIAG, ga, (size_t)n, !unbound, T0) == MP_OK) != atoi(w[2]))
                differs(w[0], others);
            others++;
        } else if (nw == 5 && strcmp(w[0], "rate") == 0) {
            int taken = 0, other = strcmp(w[2], "other") == 0, bad = strcmp(w[2], "bad") == 0;
            for (int i = 0; i < atoi(w[3]); i++)
                taken += take_as(&one, other ? MP_PKT_DIAG : MP_PKT_FIGURE, bad ? (const uint8_t *)"{\"s\":" : (const uint8_t *)"{\"s\":\"inv\"}",
                                 bad ? 5 : 11, strcmp(w[2], "unbound") != 0, T0 + strtoull(w[1], NULL, 10)) == MP_OK;
            if (taken != atoi(w[4]))
                differs("rate", rates);
            rates++;
        } else if (nw == 5 && strcmp(w[0], "key") == 0) {
            static uint8_t pb[256], sb[256];
            uint64_t id = strtoull(w[1], NULL, 10);
            const char *player = text(w[2], pb, sizeof pb), *salt = text(w[3], sb, sizeof sb);
            char key[MP_FIGURE_KEY_MAX];
            memset(key, 'x', sizeof key);
            int k = mp_figure_key(key, strcmp(w[1], "-") ? &id : NULL, player, salt);
            if (strcmp(w[4], "null") == 0 ? k != 0 || key[0] != 0 : k != (int)strlen(w[4]) || strcmp(key, w[4]) != 0)
                differs("key", keys);
            keys++;
        } else
            mp_test_checks--;
    }
    if (f)
        fclose(f);
    MP_CHECK(consts == 6 && encs == 3 && decs == 5 && sizes == 4 && accepts == 31 && others == 2 && rates == 19 && keys == 25);
    printf("figure.txt: %u const, %u enc, %u dec, %u size, %u accept, %u other, %u rate and %u key lines checked against C#\n",
           consts, encs, decs, sizes, accepts, others, rates, keys);
}

/* one section goes out and comes back as the same bytes */
static void test_one_section(void)
{
    static const char sec[] = "{\"v\":1,\"ep\":\"cafe0001\",\"s\":\"inv\",\"rev\":7,\"cal\":0,\"f\":\"eod\",\"d\":{\"slots\":[1,2,3]}}";
    mp_packet p;
    int n = mp_codec_enc_figure(out, sizeof out, S(sec));
    MP_CHECK(n == (int)sizeof sec && out[0] == 6 && memcmp(out + 1, sec, sizeof sec - 1) == 0);
    MP_CHECK(mp_codec_decode(out, (size_t)n, &p) == MP_OK && p.kind == MP_PKT_FIGURE && p.len == sizeof sec - 1 && p.data == out + 1);
    MP_CHECK(take(p.data, p.len) == MP_OK);
    MP_CHECK(mp_codec_enc_figure(out, sizeof sec - 1, S(sec)) == MP_E_FULL);
    MP_CHECK(mp_codec_enc_figure(out, sizeof out, S("")) == MP_E_ARG && mp_codec_enc_figure(NULL, 9, S("{}")) == MP_E_ARG &&
             mp_codec_enc_figure(out, sizeof out, NULL, 2) == MP_E_ARG);
    out[0] = MP_PKT_FIGURE;
    MP_CHECK(mp_codec_decode(out, 1, &p) == MP_E_FORMAT && p.kind == 0);
}

/* 256 KiB is taken, one byte more is not: by the encoder, the decoder and the host */
static void test_size(void)
{
    mp_packet p;
    mp_figure_rx rx;
    fill(MP_MAX_FIGURE_PART_BYTES);
    MP_CHECK(MP_MAX_FIGURE_PART_BYTES == 262144u);
    MP_CHECK(mp_codec_enc_figure(out, sizeof out, big + 1, MP_MAX_FIGURE_PART_BYTES) == (int)(1 + MP_MAX_FIGURE_PART_BYTES));
    MP_CHECK(mp_codec_decode(out, 1 + MP_MAX_FIGURE_PART_BYTES, &p) == MP_OK && p.len == MP_MAX_FIGURE_PART_BYTES);
    MP_CHECK(take(p.data, p.len) == MP_OK);
    fill(MP_MAX_FIGURE_PART_BYTES + 1);
    MP_CHECK(mp_codec_enc_figure(out, sizeof out, big + 1, MP_MAX_FIGURE_PART_BYTES + 1) == MP_E_ARG);
    MP_CHECK(mp_codec_decode(big, 2 + MP_MAX_FIGURE_PART_BYTES, &p) == MP_E_LIMIT && p.kind == 0);
    /* a packet that did not come through the decoder is bounded all the same, and costs nothing of the rate */
    mp_figure_rx_init(&rx, 1);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, big + 1, MP_MAX_FIGURE_PART_BYTES + 1, 1, T0) == MP_E_LIMIT);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, big + 1, 0, 1, T0) == MP_E_FORMAT && rx.dropped == 2);
    for (unsigned i = 0; i < MP_FIGURE_BURST; i++)
        MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, T0) == MP_OK);
}

/* one object, depth levels deep: objects in objects, or lists in lists inside the object */
static size_t nest(uint8_t *dst, unsigned depth, int lists)
{
    size_t n = 0;
    if (lists) {
        memcpy(dst, "{\"d\":", 5);
        memset(dst + 5, '[', depth - 1);
        memset(dst + 4 + depth, ']', depth - 1);
        dst[3 + 2 * depth] = '}';
        return 4 + 2 * (size_t)depth;
    }
    for (unsigned i = 1; i < depth; i++, n += 5)
        memcpy(dst + n, "{\"a\":", 5);
    dst[n++] = '{';
    memset(dst + n, '}', depth);
    return n + depth;
}

/* nesting: 16 levels are taken, 17 are not (JsonDocumentOptions.MaxDepth = 16 in the relay) */
static void test_depth(void)
{
    MP_CHECK(MP_FIGURE_JSON_DEPTH == 16u);
    size_t n = nest(ga, 16, 0);
    MP_CHECK(take(ga, n) == MP_OK);
    n = nest(ga, 17, 0);
    MP_CHECK(take(ga, n) == MP_E_LIMIT);
    n = nest(ga, 16, 1);
    MP_CHECK(take(ga, n) == MP_OK);
    n = nest(ga, 17, 1);
    MP_CHECK(take(ga, n) == MP_E_LIMIT);
    n = nest(ga, 70, 1);
    MP_CHECK(take(ga, n) == MP_E_LIMIT);
    /* brackets inside a text are text */
    MP_CHECK(take(S("{\"d\":\"[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[\",\"e\":\"\\\"{{{{{{{{{{{{{{{{{{{{{{{{{{{\"}")) == MP_OK);
    /* not one JSON object */
    MP_CHECK(take(S("{\"s\":")) == MP_E_FORMAT && take(S("[1,2]")) == MP_E_FORMAT && take(S("{}{}")) == MP_E_FORMAT);
    /* stricter than the relay (json.h): broken UTF-8 and a lone surrogate never reach the mod */
    MP_CHECK(take(S("{\"a\":\"\xff\"}")) == MP_E_FORMAT && take(S("{\"a\":\"\\ud800\"}")) == MP_E_FORMAT);
}

/* the wrong direction: a joiner takes no figure part, whatever the host sends, and a host takes none before a joiner is bound */
static void test_direction(void)
{
    mp_figure_rx rx;
    mp_figure_rx_init(&rx, 0);
    for (unsigned i = 0; i < 40; i++)
        MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{\"s\":\"inv\"}"), 1, T0 + 1000u * i) == MP_E_STATE);
    MP_CHECK(rx.dropped == 40);
    mp_figure_rx_init(&rx, 1);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{\"s\":\"inv\"}"), 0, T0) == MP_E_STATE && rx.dropped == 1);
    MP_CHECK(take_as(&rx, MP_PKT_DIAG, S("{\"s\":\"inv\"}"), 1, T0) == MP_E_FORMAT);
    MP_CHECK(take_as(&rx, MP_PKT_JSON, S("{\"s\":\"inv\"}"), 1, T0) == MP_E_FORMAT);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{\"s\":\"inv\"}"), 1, T0) == MP_OK && rx.dropped == 3);
    MP_CHECK(mp_figure_accept(NULL, NULL, 1, T0) == MP_E_ARG && mp_figure_accept(&rx, NULL, 1, T0) == MP_E_ARG);
    mp_packet p = { MP_PKT_FIGURE, NULL, 4 };
    MP_CHECK(mp_figure_accept(&rx, &p, 1, T0) == MP_E_ARG);
}

/* more than 4 a second is dropped once the burst of one whole figure is used up */
static void test_rate(void)
{
    mp_figure_rx rx;
    mp_figure_rx_init(&rx, 1);
    unsigned taken = 0;
    for (unsigned i = 0; i < 100; i++)
        taken += take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, T0) == MP_OK;
    MP_CHECK(taken == MP_FIGURE_BURST && rx.dropped == 100 - MP_FIGURE_BURST);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, T0 + 249) == MP_E_FULL);
    MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, T0 + 250) == MP_OK);
    /* ten seconds of 100 parts a second: 4 a second get through */
    taken = 0;
    for (unsigned ms = 260; ms <= 10250; ms += 10)
        taken += take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, T0 + ms) == MP_OK;
    MP_CHECK(taken == 10 * MP_FIGURE_PARTS_PER_SECOND);
    /* a flood of broken parts uses the rate up before anything is parsed */
    for (unsigned i = 0; i < 50; i++)
        MP_CHECK(take_as(&rx, MP_PKT_FIGURE, S("{\"s\":"), 1, T0 + 60000) == (i < MP_FIGURE_BURST ? MP_E_FORMAT : MP_E_FULL));
    /* a pause of any length fills the burst and no more; the clock at its end does not wrap the count */
    taken = 0;
    for (unsigned i = 0; i < 100; i++)
        taken += take_as(&rx, MP_PKT_FIGURE, S("{}"), 1, UINT64_MAX) == MP_OK;
    MP_CHECK(taken == MP_FIGURE_BURST);
}

/* the key: never the Steam id, never the stated id over Steam, nothing without a salt */
static void test_key(void)
{
    char key[MP_FIGURE_KEY_MAX], again[MP_FIGURE_KEY_MAX];
    const char *salt = "000102030405060708090a0b0c0d0e0f";
    uint64_t id = 1234567890123ull, other = 1234567890124ull;   /* stand-ins: no account has such a number */
    MP_CHECK(MP_FIGURE_KEY_MAX == 35u);
    MP_CHECK(mp_figure_key(key, &id, "0123456789abcdef", salt) == 34 && strlen(key) == 34 && key[0] == 's' && key[1] == ':');
    for (unsigned i = 2; i < 34; i++)
        MP_CHECK((key[i] >= '0' && key[i] <= '9') || (key[i] >= 'a' && key[i] <= 'f'));
    MP_CHECK(mp_figure_key(again, &id, NULL, salt) == 34 && strcmp(key, again) == 0);
    MP_CHECK(mp_figure_key(again, &other, NULL, salt) == 34 && strcmp(key, again) != 0);
    MP_CHECK(mp_figure_key(again, &id, NULL, "100102030405060708090a0b0c0d0e0f") == 34 && strcmp(key, again) != 0);
    MP_CHECK(mp_figure_key(again, &id, "0123456789abcdef", NULL) == 0 && again[0] == 0);
    MP_CHECK(mp_figure_key(again, NULL, "0123456789abcdef", salt) == 18 && strcmp(again, "c:0123456789abcdef") == 0);
    MP_CHECK(mp_figure_key(again, NULL, NULL, NULL) == 0 && again[0] == 0);
    MP_CHECK(mp_figure_key(NULL, &id, NULL, salt) == MP_E_ARG);
}

/* README rule 6: neither the Steam id nor the salt stays on the net thread's stack once the key is made. Only meaningful
 * without ASan, whose fake stack hides leftovers: the prod run of make test and make tsan check it. */
static const uint8_t stack_id[] = "steam:1234567890123";
static const uint8_t stack_salt[] = { 0xa1, 0xb2, 0xc3, 0xd4, 0xe5, 0xf6, 0x07, 0x18, 0x29, 0x3a, 0x4b, 0x5c, 0x6d, 0x7e, 0x8f, 0x90 };
static const uint8_t stack_digits[] = "3210987654321";   /* the id as the key function builds it, last digit first */

static __attribute__((noinline)) void stack_key(void)
{
    char key[MP_FIGURE_KEY_MAX];
    uint64_t id = 1234567890123ull;
    MP_CHECK(mp_figure_key(key, &id, NULL, "a1b2c3d4e5f60718293a4b5c6d7e8f90") == 34);
}

/* Counts what in the stack region the call above used; unsigned char with its address taken is never a trap value. */
static __attribute__((noinline)) int stack_hits(const uint8_t *what, size_t n)
{
    /* uninitialized: the product flags (-ftrivial-auto-var-init=zero) would zero it and blind the probe */
    volatile uint8_t below[8192] __attribute__((uninitialized));
    int hits = 0;
    for (size_t i = 0; i + n <= sizeof below; i++) {
        size_t k = 0;
        while (k < n && below[i + k] == what[k])
            k++;
        hits += k == n;
    }
    return hits;
}

int main(void)
{
    stack_key();
    MP_CHECK(stack_hits(stack_id, sizeof stack_id - 1) == 0);
    stack_key();
    MP_CHECK(stack_hits(stack_salt, sizeof stack_salt) == 0);
    stack_key();
    MP_CHECK(stack_hits(stack_digits, sizeof stack_digits - 1) == 0);
    test_golden();
    test_one_section();
    test_size();
    test_depth();
    test_direction();
    test_rate();
    test_key();
    return mp_test_done("test_figure");
}
