/* libFuzzer target for packet kind 5 (diag report, plan S13): what the host does with a report of the partner, and the
 * cleaning the sender runs on the same bytes. Invariants: no crash or sanitizer finding; a report the host takes is written
 * anew as one JSON object with "role":"joiner", at most six times as long, and writing that anew changes nothing; cleaned text
 * is valid UTF-8, fits the scratch and holds no Steam id (either prefix), no figure key ("s:" or "c:" at a word start plus 16
 * or more hex) and no hex run of 32 or more (the salt); a cleaned JSON tree is still JSON and holds no figure key, in a
 * property name either. No file is written. */
#include "../codec.h"
#include "../diag_int.h"
#include "../mp_err.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define FUZZ_TEXT 8192u

static int dig(uint8_t c) { return c >= '0' && c <= '9'; }
static int hexd(uint8_t c) { return dig(c) || ((c | 32) >= 'a' && (c | 32) <= 'f'); }

static void no_id_no_key(const uint8_t *s, size_t n, int text)
{
    for (size_t i = 0; i < n; i++) {
        size_t k = 0;
        while (text && i + k < n && hexd(s[i + k]))
            k++;
        if (k >= 32)
            abort();
        k = 7;
        if (text && i + 17 <= n && (memcmp(s + i, "7656119", 7) == 0 || memcmp(s + i, "7656120", 7) == 0) && (i == 0 || !dig(s[i - 1]))) {
            while (i + k < n && dig(s[i + k]))
                k++;
            if (k == 17)
                abort();
        }
        if (i + 18 <= n && (s[i] == 's' || s[i] == 'c') && s[i + 1] == ':' &&
            (i == 0 || !(hexd(s[i - 1]) || ((s[i - 1] | 32) >= 'g' && (s[i - 1] | 32) <= 'z') || s[i - 1] == '_'))) {
            for (k = 2; i + k < n && hexd(s[i + k]);)
                k++;
            if (k >= 18)
                abort();
        }
    }
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static uint8_t work[MP_DIAG_PARTNER_WORK], again[MP_DIAG_PARTNER_WORK];
    static uint8_t a[MP_DIAG_SCRATCH], b[MP_DIAG_SCRATCH], c[MP_DIAG_SCRATCH], text[3 * FUZZ_TEXT];
    static const char *const role[] = { "role" };
    mp_packet p;
    mp_json_val v[2], r;
    if (mp_codec_decode(data, size, &p) != MP_OK || p.kind != MP_PKT_DIAG)
        return 0;

    /* the host: DiagReportStore.SavePartner without the file */
    long n = mp_dg_partner(p.data, p.len, work, sizeof work, v);
    if (n >= 0) {
        if ((size_t)n > 6u * p.len + 16u || mp_json_check(work, (size_t)n, 0, role, 1, &r) != MP_OK || !mp_json_str_eq(work, &r, MP_DIAG_JOINER))
            abort();
        /* a second pass may only refuse what grew past a bound of the checker (a key of more than 256 bytes once it is escaped) */
        long m = (size_t)n <= MP_MAX_DIAG_REPORT_BYTES ? mp_dg_partner(work, (size_t)n, again, sizeof again, v) : n;
        if (m < 0 ? mp_json_check(work, (size_t)n, MP_JSON_UNIQUE_KEYS, NULL, 0, NULL) != MP_E_LIMIT : m != n || ((size_t)n <= MP_MAX_DIAG_REPORT_BYTES && memcmp(work, again, (size_t)n) != 0))
            abort();
    } else if (n != MP_E_FORMAT)
        abort();

    /* the sender: Scrub on the bytes as a log line */
    size_t tn = mp_dg_fix(text, p.data, p.len > FUZZ_TEXT ? FUZZ_TEXT : p.len);
    int k = mp_diag_scrub(a, b, sizeof a, text, tn, "Zed Qux", "my-host.example", "sesam-7");
    if (k >= 0) {
        if ((size_t)k > sizeof a || (size_t)k > 2 * tn || mp_dg_fix(text, a, (size_t)k) != (size_t)k || memcmp(text, a, (size_t)k) != 0)
            abort();
        no_id_no_key(a, (size_t)k, 1);
    } else if (k != MP_E_FULL || memcmp(a, "<scrubbed>", 10) != 0)
        abort();

    /* the sender: ScrubTree on the bytes as a report of the mod */
    if (p.len <= MP_MAX_DIAG_MOD_BYTES && mp_json_check(p.data, p.len, 0, NULL, 0, NULL) == MP_OK) {
        mp_dg_scrub sc = { a, b, c, sizeof a, "Zed Qux", "my-host.example", "sesam-7" };
        mp_dg_w w = { work, sizeof work, 0 };
        mp_dg_value(&w, p.data, 0, p.len, &sc);
        if (w.n > w.cap || mp_json_check(work, w.n, 0, NULL, 0, NULL) != MP_OK)
            abort();
        no_id_no_key(work, w.n, 0);
    }
    return 0;
}
