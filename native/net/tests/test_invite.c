/* invite.c: the cases of SteamInviteTests.cs (connect string, launch line, tokens), SteamPartsTests/SteamTransportTests
 * (friend pick, persona names), ported. Test ids are small numbers, never real SteamIDs (I8). */
#include "../invite.h"
#include "../mp_err.h"
#include "mp_test.h"
#include <string.h>

#define HOST 4242424242ull
#define GUEST 77ull

static int parse(const char *s, uint64_t *host, char *tok, int *has)
{
    return mp_invite_parse(s, strlen(s), host, tok, has);
}

static int refused(const char *s)
{
    uint64_t h = 1;
    char tok[33];
    int has = 1;
    return parse(s, &h, tok, &has) == MP_E_FORMAT && h == 0 && has == 0;
}

static void connect_string(void)
{
    char c[MP_INVITE_CONNECT_MAX], tok[33];
    uint64_t h;
    int has;
    MP_CHECK(mp_invite_format(c, HOST, NULL) == (int)strlen("momi1 4242424242") && !strcmp(c, "momi1 4242424242"));
    MP_CHECK(parse(c, &h, tok, &has) == MP_OK && h == HOST && has == 0);
    const char *t = "0123456789abcdef0123456789abcdef";
    MP_CHECK(mp_invite_format(c, HOST, t) > 0 && !strcmp(c, "momi1 4242424242 0123456789abcdef0123456789abcdef"));
    MP_CHECK(parse(c, &h, tok, &has) == MP_OK && h == HOST && has == 1 && !strcmp(tok, t));
    MP_CHECK(parse("momi1 4242424242 AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA", &h, tok, &has) == MP_OK && has &&
             !strcmp(tok, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    MP_CHECK(parse("momi1 18446744073709551615", &h, tok, &has) == MP_OK && h == 18446744073709551615ull);
    MP_CHECK(parse("momi1 0007", &h, tok, &has) == MP_OK && h == 7);   /* NumberStyles.None takes leading zeros */
    MP_CHECK(mp_invite_format(c, 0, NULL) == MP_E_ARG);
    MP_CHECK(mp_invite_format(c, HOST, "short") == MP_E_ARG);
    MP_CHECK(mp_invite_format(c, HOST, "0123456789ABCDEF0123456789abcdef") == MP_E_ARG);
    char key[MP_INVITE_KEY_MAX + 1];
    MP_CHECK(mp_invite_key_for(key, t) == 40 && !strcmp(key, "momi-mp/0123456789abcdef0123456789abcdef"));
}

static void garbage(void)
{
    static const char *bad[] = {
        "", "momi1", "momi2 4242424242", "MOMI1 4242424242", "momi1 abc", "momi1 0", "momi1 -5", "momi1 +5",
        "momi1 99999999999999999999999", "momi1 18446744073709551616", "momi1 4242424242 short",
        "momi1 4242424242 zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz", "momi1 4242424242 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa extra",
        "momi1  4242424242", "momi1 4242424242\n", "momi1 4242424242 ", " momi1 4242424242", "momi1\t4242424242",
        "momi1 \xd9\xa1", "momi1 4242424242 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\xc3\xa4",
    };
    for (unsigned i = 0; i < sizeof bad / sizeof *bad; i++)
        MP_CHECK(refused(bad[i]));
    uint64_t h;
    char tok[33];
    int has;
    MP_CHECK(mp_invite_parse("momi1 7\0", 8, &h, tok, &has) == MP_E_FORMAT);
    MP_CHECK(mp_invite_parse(NULL, 0, &h, tok, &has) == MP_E_FORMAT);
    char longer[400];
    strcpy(longer, "momi1 4242424242 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    memset(longer + strlen(longer), ' ', 250);
    longer[49 + 250] = 0;
    MP_CHECK(refused(longer));
}

static int launch(const char *line, uint64_t *h, char *tok, int *has)
{
    return mp_invite_parse_launch(line, strlen(line), h, tok, has);
}

static void launch_line(void)
{
    uint64_t h;
    char tok[33];
    int has;
    MP_CHECK(launch("game.exe +connect momi1 4242424242", &h, tok, &has) == MP_OK && h == HOST && !has);
    MP_CHECK(launch("\"C:\\a\\game.exe\" \"momi1 4242424242 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"", &h, tok, &has) == MP_OK &&
             h == HOST && has && !strcmp(tok, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    MP_CHECK(launch("momi1 4242424242 not-a-token", &h, tok, &has) == MP_OK && h == HOST && !has);
    MP_CHECK(launch("a\tmomi1\t\t4242424242", &h, tok, &has) == MP_OK && h == HOST && !has);
    static const char *bad[] = { "", "game.exe -windowed", "game.exe momi1", "game.exe momi1 xyz",
                                 "x momi1 abc momi1 4242424242" /* only the first "momi1" counts, like Array.IndexOf */ };
    for (unsigned i = 0; i < sizeof bad / sizeof *bad; i++)
        MP_CHECK(launch(bad[i], &h, tok, &has) == MP_E_FORMAT);
    MP_CHECK(mp_invite_parse_launch(NULL, 0, &h, tok, &has) == MP_E_FORMAT);
}

static void tokens(void)
{
    static mp_tokens t;
    uint8_t r1[16] = { 1 }, r2[16] = { 2 }, r3[16] = { 3 };
    char a[33], b[33], c[33];
    uint64_t now = 1000;
    mp_tokens_clear(&t);
    MP_CHECK(mp_tokens_issue(&t, GUEST, r1, now, a) == MP_OK && strlen(a) == 32);
    MP_CHECK(!strcmp(a, "01000000000000000000000000000000"));
    MP_CHECK(mp_tokens_for(&t, GUEST, now) && !strcmp(mp_tokens_for(&t, GUEST, now), a));
    MP_CHECK(mp_tokens_for(&t, HOST, now) == NULL);                      /* bound to the invited friend */
    MP_CHECK(mp_tokens_issue(&t, GUEST, r2, now, b) == MP_OK && strcmp(a, b));
    MP_CHECK(!strcmp(mp_tokens_for(&t, GUEST, now), b));                 /* a new one voids the old one */
    mp_tokens_admit(&t, GUEST, a);
    now += MP_INVITE_TOKEN_LIFE_MS + 1000;
    MP_CHECK(mp_tokens_for(&t, GUEST, now) == NULL);                     /* a stale token admits nothing; the unused one expired */
    MP_CHECK(mp_tokens_issue(&t, GUEST, r3, now, c) == MP_OK);
    mp_tokens_admit(&t, GUEST, c);
    now += 3ull * 3600 * 1000;
    MP_CHECK(mp_tokens_for(&t, GUEST, now) && !strcmp(mp_tokens_for(&t, GUEST, now), c));   /* admitted: for the rest of the run */
    mp_tokens_clear(&t);
    MP_CHECK(mp_tokens_for(&t, GUEST, now) == NULL);
    MP_CHECK(mp_tokens_issue(&t, GUEST, r1, now, a) == MP_OK);
    mp_tokens_revoke(&t, GUEST);
    MP_CHECK(mp_tokens_for(&t, GUEST, now) == NULL);
    MP_CHECK(mp_tokens_issue(&t, 0, r1, now, a) == MP_E_ARG);
    /* full table: the slot that expires first goes, the admitted one stays */
    MP_CHECK(mp_tokens_issue(&t, 1, r1, now, a) == MP_OK);
    mp_tokens_admit(&t, 1, a);
    for (uint64_t f = 2; f <= MP_TOKENS_SLOTS + 1; f++)
        MP_CHECK(mp_tokens_issue(&t, f, r2, now + f, b) == MP_OK);
    MP_CHECK(mp_tokens_for(&t, 1, now + 100) != NULL);
    MP_CHECK(mp_tokens_for(&t, 2, now + 100) == NULL);
    MP_CHECK(mp_tokens_for(&t, MP_TOKENS_SLOTS + 1, now + 100) != NULL);
}

static void pick(void)
{
    const uint32_t G = 2142790u;
    mp_steam_friend f1[3] = { { 1, 0, 1, { 0 } }, { 2, 480, 1, { 0 } }, { 3, G, 1, { 0 } } };
    MP_CHECK(mp_invite_pick(f1, 3, G, 0, 0, NULL, 0) == 2);
    MP_CHECK(mp_invite_pick(f1, 3, G, 1, 0, NULL, 0) == 0);
    MP_CHECK(mp_invite_pick(f1, 3, G, 9, 0, NULL, 0) == -1);
    MP_CHECK(mp_invite_pick(f1, 3, 480, 0, 0, NULL, 0) == 1);
    MP_CHECK(mp_invite_pick(f1, 2, G, 0, 0, NULL, 0) == -1);
    mp_steam_friend f2[3] = { { 1, G, 1, { 0 } }, { 2, G, 1, { 0 } }, { 3, 0, 1, { 0 } } };
    uint64_t t1[] = { 1 }, t3[] = { 3 }, t12[] = { 1, 2 };
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 0, NULL, 0) == 0);
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 2, NULL, 0) == 1);
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 3, NULL, 0) == 0);              /* not playing: no preference */
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 0, t1, 1) == 1);
    MP_CHECK(mp_invite_pick(f2, 3, G, 3, 2, NULL, 0) == 2);
    MP_CHECK(mp_invite_pick(f2, 3, G, 3, 0, t3, 1) == -1);
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 0, t12, 2) == -1);
    MP_CHECK(mp_invite_pick(f2, 3, G, 0, 1, t1, 1) == 1);                /* a tried preferred one is skipped too */
}

static int clean_is(const char *in, size_t len, const char *want)
{
    char out[MP_INVITE_NAME_MAX + 1];
    size_t n = mp_invite_clean_name((const uint8_t *)in, len, out, sizeof out);
    return n == strlen(want) && !memcmp(out, want, n + 1);
}

static void names(void)
{
    const char *s = "Bob\x1b[31m\r\n fake\xe2\x80\xae log";
    MP_CHECK(clean_is(s, strlen(s), "Bob[31m fake log"));
    char many[200];
    memset(many, 'x', sizeof many);
    MP_CHECK(clean_is(many, sizeof many, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"));
    MP_CHECK(clean_is(NULL, 0, ""));
    MP_CHECK(clean_is("\xc2\xad\xef\xbb\xbf\xe2\x80\xa8\xe2\x80\xa9\xc2\x85", 13, ""));     /* soft hyphen, BOM, U+2028/9, NEL */
    MP_CHECK(clean_is("\xf3\xa0\x80\x81", 4, "\xf3\xa0\x80\x81"));       /* U+E0001 is two surrogates in C#: kept */
    MP_CHECK(clean_is("\xff" "a\xc3" "b\xed\xa0\x80" "c\xe2\x82", 10,
                      "\xef\xbf\xbd" "a\xef\xbf\xbd" "b\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd" "c\xef\xbf\xbd"));
    MP_CHECK(clean_is("\xf0\x9f\x98\x80", 4, "\xf0\x9f\x98\x80"));       /* emoji kept */
    /* 31 units, then an emoji (2 units) does not fit: C# cuts before the high surrogate */
    char cut[40];
    memset(cut, 'y', 31);
    memcpy(cut + 31, "\xf0\x9f\x98\x80", 4);
    MP_CHECK(clean_is(cut, 35, "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy"));
    memcpy(cut + 30, "\xf0\x9f\x98\x80", 4);
    MP_CHECK(clean_is(cut, 34, "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyy\xf0\x9f\x98\x80"));
    char tiny[4];
    MP_CHECK(mp_invite_clean_name((const uint8_t *)"abcdef", 6, tiny, sizeof tiny) == 3 && !strcmp(tiny, "abc"));
}

int main(void)
{
    connect_string();
    garbage();
    launch_line();
    tokens();
    pick();
    names();
    return mp_test_done("test_invite");
}
