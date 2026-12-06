/* AP8: JSON checker. Hand cases for limits, field spans and readers, then the differential cases against Python's json
 * (tests/golden/json_diff.txt, made by tests/golden/json_diff.py). */
#include "../json.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include "golden.h"
#include "mp_test.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define S(lit) (const uint8_t *)(lit), (sizeof(lit) - 1)

static uint8_t big[MP_MAX_JSON_BYTES + 2];

static int check(const char *s) { return mp_json_check((const uint8_t *)s, strlen(s), 0, NULL, 0, NULL); }

static void test_grammar(void)
{
    MP_CHECK(check("{}") == MP_OK);
    MP_CHECK(check(" \t\r\n{ \"a\" : [ 1 , -0.5e+3 , \"x\" , true , false , null , { } ] } \n") == MP_OK);
    MP_CHECK(check("") == MP_E_FORMAT);
    MP_CHECK(check("[]") == MP_E_FORMAT);        /* root must be an object */
    MP_CHECK(check("{\"a\":1,}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":[1,]}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":01}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":1.}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":NaN}") == MP_E_FORMAT);
    MP_CHECK(check("{}{}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":1}/**/") == MP_E_FORMAT);
    MP_CHECK(check("\xef\xbb\xbf{}") == MP_E_FORMAT);   /* BOM, C# refuses it too */
    MP_CHECK(check("{\"a\":\"\x01\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"\x7f\"}") == MP_OK);
    MP_CHECK(check("{\"a\":\"\\ud83d\\ude00\"}") == MP_OK);
    MP_CHECK(check("{\"a\":\"\\ud800\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"\\udc00\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"\\ud800\\u0041\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"\xed\xa0\x80\"}") == MP_E_FORMAT);   /* surrogate in UTF-8 */
    MP_CHECK(check("{\"a\":\"\xc0\xaf\"}") == MP_E_FORMAT);       /* overlong */
    MP_CHECK(check("{\"a\":\"\xf4\x90\x80\x80\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"\xf0\x9f\x98\x80\"}") == MP_OK);
    MP_CHECK(check("{\"a\":\"\\x\"}") == MP_E_FORMAT);
    MP_CHECK(check("{\"a\":\"unterminated}") == MP_E_FORMAT);
    MP_CHECK(mp_json_check(NULL, 0, 0, NULL, 0, NULL) == MP_E_FORMAT);
    MP_CHECK(mp_json_check(NULL, 1, 0, NULL, 0, NULL) == MP_E_ARG);
    MP_CHECK(mp_json_check(S("{}"), 0, NULL, 1, NULL) == MP_E_ARG);
}

static void test_limits(void)
{
    /* depth: the root counts 1, 64 is fine, 65 is MP_E_LIMIT (JsonReaderOptions.MaxDepth) */
    for (uint32_t d = 63; d <= 66; d++) {
        size_t n = 0;
        n += (size_t)sprintf((char *)big, "{\"a\":");
        memset(big + n, '[', d - 1);
        n += d - 1;
        memset(big + n, ']', d - 1);
        n += d - 1;
        big[n++] = '}';
        int r = mp_json_check(big, n, 0, NULL, 0, NULL);
        MP_CHECK(d <= MP_JSON_MAX_DEPTH ? r == MP_OK : r == MP_E_LIMIT);
    }
    /* size: exactly 1 MiB is fine, one byte more is not */
    memset(big, ' ', sizeof big);
    memcpy(big, "{\"a\":\"", 6);
    memset(big + 6, 'x', MP_MAX_JSON_BYTES - 8);
    memcpy(big + MP_MAX_JSON_BYTES - 2, "\"}", 2);
    MP_CHECK(mp_json_check(big, MP_MAX_JSON_BYTES, 0, NULL, 0, NULL) == MP_OK);
    MP_CHECK(mp_json_check(big, MP_MAX_JSON_BYTES + 1, 0, NULL, 0, NULL) == MP_E_LIMIT);
    /* MP_JSON_MAX_TOP_KEYS distinct keys with MP_JSON_UNIQUE_KEYS, one more is MP_E_LIMIT, without the flag no cap */
    for (uint32_t keys = MP_JSON_MAX_TOP_KEYS; keys <= MP_JSON_MAX_TOP_KEYS + 1; keys++) {
        size_t n = 1;
        big[0] = '{';
        for (uint32_t k = 0; k < keys; k++)
            n += (size_t)sprintf((char *)big + n, "%s\"k%u\":%u", k ? "," : "", k, k);
        big[n++] = '}';
        int r = mp_json_check(big, n, MP_JSON_UNIQUE_KEYS, NULL, 0, NULL);
        MP_CHECK(keys <= MP_JSON_MAX_TOP_KEYS ? r == MP_OK : r == MP_E_LIMIT);
        MP_CHECK(mp_json_check(big, n, 0, NULL, 0, NULL) == MP_OK);
    }
    /* a top-level key of MP_JSON_MAX_TOP_KEY_BYTES raw bytes is fine with MP_JSON_UNIQUE_KEYS, one more is MP_E_LIMIT (bounds
     * the duplicate check against keys with a long shared prefix and colliding hashes); deeper keys and no flag: no cap */
    for (uint32_t len = MP_JSON_MAX_TOP_KEY_BYTES; len <= MP_JSON_MAX_TOP_KEY_BYTES + 1; len++) {
        size_t n = 0;
        big[n++] = '{';
        big[n++] = '"';
        memset(big + n, 'k', len);
        n += len;
        memcpy(big + n, "\":1}", 4);
        n += 4;
        int r = mp_json_check(big, n, MP_JSON_UNIQUE_KEYS, NULL, 0, NULL);
        MP_CHECK(len <= MP_JSON_MAX_TOP_KEY_BYTES ? r == MP_OK : r == MP_E_LIMIT);
        MP_CHECK(mp_json_check(big, n, 0, NULL, 0, NULL) == MP_OK);
        memmove(big + 5, big, n);
        memcpy(big, "{\"o\":", 5);
        big[n + 5] = '}';
        MP_CHECK(mp_json_check(big, n + 6, MP_JSON_UNIQUE_KEYS, NULL, 0, NULL) == MP_OK);
    }
}

static void test_fields(void)
{
    static const char *const names[] = { "a", "b", "c", "d", "e\xc3\xa9" };
    mp_json_val v[5];
    const char *js = "{\"a\" : \"x\\\"y\" ,\"b\":{\"a\":[1,{\"c\":2}]},\"c\":-12,\"x\":[],\"e\\u00e9\":null}";
    const uint8_t *p = (const uint8_t *)js;
    MP_CHECK(mp_json_check(p, strlen(js), MP_JSON_UNIQUE_KEYS, names, 5, v) == MP_OK);
    MP_CHECK(v[0].type == MP_JSON_STRING && v[0].len == 6 && memcmp(js + v[0].off, "\"x\\\"y\"", 6) == 0);
    MP_CHECK(v[1].type == MP_JSON_OBJECT && memcmp(js + v[1].off, "{\"a\":[1,{\"c\":2}]}", v[1].len) == 0);
    MP_CHECK(v[2].type == MP_JSON_NUMBER && v[2].len == 3);
    MP_CHECK(v[3].type == MP_JSON_NONE);                /* absent */
    MP_CHECK(v[4].type == MP_JSON_NULL);                /* escaped key matches its decoded name */
    char buf[8];
    MP_CHECK(mp_json_str(p, &v[0], buf, sizeof buf) == 3 && strcmp(buf, "x\"y") == 0);
    MP_CHECK(mp_json_str(p, &v[0], buf, 3) == MP_E_LIMIT && buf[0] == 0);
    MP_CHECK(mp_json_str(p, &v[2], buf, sizeof buf) == MP_E_FORMAT);
    MP_CHECK(mp_json_str_eq(p, &v[0], "x\"y") && !mp_json_str_eq(p, &v[0], "x\"") && !mp_json_str_eq(p, &v[0], "x\"yz"));

    /* duplicates: last wins without the flag (JsonDocument), MP_E_FORMAT with it (JsonNode), also spelled differently */
    MP_CHECK(mp_json_check(S("{\"a\":1,\"a\":\"z\"}"), 0, names, 1, v) == MP_OK && v[0].type == MP_JSON_STRING && v[0].off == 11);
    MP_CHECK(mp_json_check(S("{\"a\":1,\"a\":2}"), MP_JSON_UNIQUE_KEYS, names, 1, v) == MP_E_FORMAT && v[0].type == MP_JSON_NONE);
    MP_CHECK(mp_json_check(S("{\"a\":1,\"\\u0061\":2}"), MP_JSON_UNIQUE_KEYS, NULL, 0, NULL) == MP_E_FORMAT);
    MP_CHECK(mp_json_check(S("{\"o\":{\"a\":1,\"a\":2}}"), MP_JSON_UNIQUE_KEYS, NULL, 0, NULL) == MP_OK);
    MP_CHECK(mp_json_check(S("{\"\\ud83d\\ude00\":1,\"\xf0\x9f\x98\x80\":2}"), MP_JSON_UNIQUE_KEYS, NULL, 0, NULL) == MP_E_FORMAT);

    /* \u0000 is valid JSON but never reaches a C string */
    MP_CHECK(mp_json_check(S("{\"a\":\"x\\u0000\"}"), 0, names, 1, v) == MP_OK && mp_json_str((const uint8_t *)"{\"a\":\"x\\u0000\"}", &v[0], buf, sizeof buf) == MP_E_FORMAT);

    /* blank like string.IsNullOrWhiteSpace */
    const char *b = "{\"a\":\"\",\"b\":\" \\t\\u00a0\\u3000\xe2\x80\xa8\",\"c\":\"\\u200b\",\"d\":\" x \"}";
    MP_CHECK(mp_json_check((const uint8_t *)b, strlen(b), 0, names, 4, v) == MP_OK);
    MP_CHECK(mp_json_str_blank((const uint8_t *)b, &v[0]) && mp_json_str_blank((const uint8_t *)b, &v[1]));
    MP_CHECK(!mp_json_str_blank((const uint8_t *)b, &v[2]) && !mp_json_str_blank((const uint8_t *)b, &v[3]));
}

static int num(const char *lit, int strict, int64_t lo, int64_t hi, int64_t *out)
{
    static const char *const names[] = { "n" };
    char js[128];
    mp_json_val v;
    snprintf(js, sizeof js, "{\"n\":%s}", lit);
    if (mp_json_check((const uint8_t *)js, strlen(js), 0, names, 1, &v) != MP_OK)
        return -100;
    return strict ? mp_json_int((const uint8_t *)js, &v, lo, hi, out) : mp_json_trunc((const uint8_t *)js, &v, lo, hi, out);
}

static int nz(const char *lit)
{
    static const char *const names[] = { "n" };
    char js[128];
    mp_json_val v;
    snprintf(js, sizeof js, "{\"n\":%s}", lit);
    return mp_json_check((const uint8_t *)js, strlen(js), 0, names, 1, &v) == MP_OK && mp_json_nonzero((const uint8_t *)js, &v);
}

static void test_numbers(void)
{
    int64_t x = 0;
    MP_CHECK(num("4", 1, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 4);
    MP_CHECK(num("-0", 1, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 0);
    MP_CHECK(num("2147483647", 1, INT32_MIN, INT32_MAX, &x) == MP_OK && x == INT32_MAX);
    MP_CHECK(num("2147483648", 1, INT32_MIN, INT32_MAX, &x) == MP_E_LIMIT);
    MP_CHECK(num("-2147483648", 1, INT32_MIN, INT32_MAX, &x) == MP_OK && x == INT32_MIN);
    MP_CHECK(num("-2147483649", 1, INT32_MIN, INT32_MAX, &x) == MP_E_LIMIT);
    MP_CHECK(num("9223372036854775807", 1, INT64_MIN, INT64_MAX, &x) == MP_OK && x == INT64_MAX);
    MP_CHECK(num("-9223372036854775808", 1, INT64_MIN, INT64_MAX, &x) == MP_OK && x == INT64_MIN);
    MP_CHECK(num("9223372036854775808", 1, INT64_MIN, INT64_MAX, &x) == MP_E_LIMIT);
    MP_CHECK(num("99999999999999999999999", 1, INT64_MIN, INT64_MAX, &x) == MP_E_LIMIT);
    MP_CHECK(num("4.0", 1, INT32_MIN, INT32_MAX, &x) == MP_E_FORMAT);   /* no fractions, no exponents, like C# */
    MP_CHECK(num("4e0", 1, INT32_MIN, INT32_MAX, &x) == MP_E_FORMAT);
    MP_CHECK(num("\"4\"", 1, INT32_MIN, INT32_MAX, &x) == MP_E_FORMAT);
    MP_CHECK(num("5", 1, 6, 9, &x) == MP_E_LIMIT);

    MP_CHECK(num("7777.9", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 7777);
    MP_CHECK(num("-7777.9", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == -7777);
    MP_CHECK(num("1e3", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 1000);
    MP_CHECK(num("15e-1", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 1);
    MP_CHECK(num("-0.5", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 0);
    MP_CHECK(num("1e400", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == INT32_MAX);
    MP_CHECK(num("-1e400", 0, INT64_MIN, INT64_MAX, &x) == MP_OK && x == INT64_MIN);
    MP_CHECK(num("1e-400", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 0);
    MP_CHECK(num("0e999999999999", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 0);
    MP_CHECK(num("100000000000000000000e-20", 0, INT32_MIN, INT32_MAX, &x) == MP_OK && x == 1);
    MP_CHECK(num("9223372036854775808", 0, INT64_MIN, INT64_MAX, &x) == MP_OK && x == INT64_MAX);
    MP_CHECK(num("0.00001e99999999999999999999", 0, INT64_MIN, INT64_MAX, &x) == MP_OK && x == INT64_MAX);
    MP_CHECK(num("true", 0, INT32_MIN, INT32_MAX, &x) == MP_E_FORMAT);

    MP_CHECK(nz("1") && nz("-0.5") && nz("1e-300") && nz("1e400") && nz("0.001e-320"));
    MP_CHECK(!nz("0") && !nz("-0") && !nz("0.0e5") && !nz("1e-400") && !nz("true") && !nz("\"1\""));
}

/* tests/golden/json_diff.txt: "<1|0> <hex>", 1 where Python's json accepts it within the checker's promise */
static void test_python_diff(void)
{
    static char line[GOLDEN_LINE];
    static uint8_t buf[GOLDEN_LINE / 2];
    FILE *f = fopen("tests/golden/json_diff.txt", "r");
    MP_CHECK(f != NULL);
    if (!f)
        return;
    int cases = 0, valid = 0;
    while (fgets(line, sizeof line, f)) {
        char *w[2];
        if (golden_words(line, w, 2) != 2)
            continue;
        int n = golden_hex(w[1], buf, sizeof buf), want = atoi(w[0]);
        MP_CHECK(n >= 0);
        int r = mp_json_check(buf, (size_t)n, 0, NULL, 0, NULL);
        if ((r == MP_OK) != want) {
            mp_test_failed++;
            fprintf(stderr, "json_diff: python says %d, C says %d for %s\n", want, r, w[1]);
        }
        mp_test_checks++;
        cases++;
        valid += want;
    }
    fclose(f);
    printf("json_diff: %d cases (%d valid) agree with Python\n", cases, valid);
    MP_CHECK(cases > 1000);
}

int main(void)
{
    test_grammar();
    test_limits();
    test_fields();
    test_numbers();
    test_python_diff();
    return mp_test_done("test_json");
}
