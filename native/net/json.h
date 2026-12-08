/* Flat JSON checker (plan section 3, AP8). One pass over the bytes, no recursion, no allocation, no token list: it checks that
 * the input is one JSON object (RFC 8259, strict UTF-8, no lone surrogates, depth <= MP_JSON_MAX_DEPTH, at most
 * MP_MAX_JSON_BYTES) and reports where chosen top-level fields sit. States are never built, only checked and passed on as
 * bytes. The readers below work on a field the checker reported for the same buffer and never read outside it.
 *
 * Differences to the C# relay (System.Text.Json), all stricter and never hit by the mod's own output: invalid UTF-8 is refused
 * (C# turns it into U+FFFD), lone surrogates are refused everywhere (C# only in states and control messages), the root must be
 * an object, MP_JSON_UNIQUE_KEYS allows at most MP_JSON_MAX_TOP_KEYS top-level keys of at most MP_JSON_MAX_TOP_KEY_BYTES. */
#ifndef MP_JSON_H
#define MP_JSON_H
#include <stddef.h>
#include <stdint.h>

#define MP_JSON_MAX_DEPTH    64u    /* like JsonReaderOptions.MaxDepth: the root object counts 1, depth 65 is refused */
#define MP_JSON_MAX_TOP_KEYS 256u   /* only with MP_JSON_UNIQUE_KEYS; a state of the mod has about 30 */
/* only with MP_JSON_UNIQUE_KEYS: raw bytes between the quotes of a top-level key; bounds the duplicate check, whose hash a
 * sender can make collide on purpose, to MP_JSON_MAX_TOP_KEYS^2/2 compares of this length. The mod's keys are short names. */
#define MP_JSON_MAX_TOP_KEY_BYTES 256u

enum { MP_JSON_NONE = 0, MP_JSON_OBJECT, MP_JSON_ARRAY, MP_JSON_STRING, MP_JSON_NUMBER, MP_JSON_TRUE, MP_JSON_FALSE, MP_JSON_NULL };

/* MP_JSON_UNIQUE_KEYS: a top-level key twice is MP_E_FORMAT (JsonNode, i.e. relay messages and states). Without it the last
 * one wins (JsonDocument.TryGetProperty, i.e. mp_control.json). Duplicates deeper down are allowed either way, like C#. */
enum { MP_JSON_UNIQUE_KEYS = 1u };

/* Where a top-level value sits: bytes [off, off + len) of the input, quotes included for a string. type MP_JSON_NONE: absent. */
typedef struct mp_json_val {
    uint32_t off, len;
    int type;
} mp_json_val;

/* MP_OK if p[0..n) is one valid JSON object; out[i] then holds the top-level value named names[i] (count may be 0).
 * MP_E_LIMIT: longer than MP_MAX_JSON_BYTES, deeper than MP_JSON_MAX_DEPTH or too many keys. MP_E_FORMAT: anything else wrong.
 * MP_E_ARG: bad pointers. out is filled with MP_JSON_NONE on any error. */
int mp_json_check(const uint8_t *p, size_t n, unsigned flags, const char *const *names, uint32_t count, mp_json_val *out);

/* Integer as System.Text.Json reads int/long fields: digits only (no fraction, no exponent, "-0" is 0). MP_E_FORMAT if v is not
 * such a number, MP_E_LIMIT if outside [lo, hi]. */
int mp_json_int(const uint8_t *p, const mp_json_val *v, int64_t lo, int64_t hi, int64_t *out);

/* Any number cut toward zero and clamped to [lo, hi], like (int)/(long)JsonElement.GetDouble() in .NET 10 (saturating).
 * shortcut: exact decimal arithmetic, so a fraction with more than ~15 significant digits can differ from the double by one
 * where the double rounds up to the next integer; mp_control.json comes from GML, which writes far fewer digits. */
int mp_json_trunc(const uint8_t *p, const mp_json_val *v, int64_t lo, int64_t hi, int64_t *out);

/* 1 if v is a number that is not zero as a double (GML writes booleans as 1/0), else 0.
 * shortcut: a value between 1e-324 and 2.5e-324 counts as non-zero, the double rounds it to 0. */
int mp_json_nonzero(const uint8_t *p, const mp_json_val *v);

/* Copies the decoded string v as UTF-8 plus NUL into dst. Returns its length in bytes, MP_E_FORMAT if v is not a string or
 * holds U+0000, MP_E_LIMIT if it needs more than cap - 1 bytes (dst then holds an empty string). */
int mp_json_str(const uint8_t *p, const mp_json_val *v, char *dst, size_t cap);

/* 1 if v is a string whose decoded text equals the NUL-terminated UTF-8 lit (escapes count as what they stand for), else 0. */
int mp_json_str_eq(const uint8_t *p, const mp_json_val *v, const char *lit);

/* 1 if v is a string that is empty or only white space as C# string.IsNullOrWhiteSpace sees it, else 0. */
int mp_json_str_blank(const uint8_t *p, const mp_json_val *v);

#endif
