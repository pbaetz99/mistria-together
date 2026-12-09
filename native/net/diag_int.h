/* Shared by diag.c, diag_text.c and diag_json.c only (figure.c takes mp_dg_depth): text as C# sees it (UTF-16 units, U+FFFD for
 * bad UTF-8, the word test of its patterns) and JSON as System.Text.Json writes it. No function here allocates or recurses. */
#ifndef MP_DIAG_INT_H
#define MP_DIAG_INT_H
#include "diag.h"
#include "json.h"

/* ---- diag_text.c ---- */
/* Length (1..4) of the valid UTF-8 sequence at p and its code point, or 0 when p does not start one. */
unsigned mp_dg_u8(const uint8_t *p, size_t n, uint32_t *cp);
/* Encoding.UTF8.GetString: any bytes become valid UTF-8, U+FFFD for every maximal bad part. dst holds 3 * n bytes. Length. */
size_t   mp_dg_fix(uint8_t *dst, const uint8_t *src, size_t n);
/* C#'s s[..units] on valid UTF-8, in place: the new length. A pair cut in the middle leaves U+FFFD, as the relay's JSON shows it. */
size_t   mp_dg_cut(uint8_t *p, size_t n, unsigned units);
int      mp_dg_word(uint32_t cp);                              /* \w of the patterns, see the shortcut in diag.h */
int      mp_dg_word_before(const uint8_t *s, size_t i);        /* the character that ends at i is a word character */
int      mp_dg_word_at(const uint8_t *s, size_t n, size_t i);
/* The key and the salt of mp_diag_scrub alone, in place, before a text is cut: a cut through one of them would leave a part
 * of it behind. The text only gets shorter; the new length. */
size_t   mp_dg_secrets(uint8_t *p, size_t n);
int      mp_dg_steam_id(const uint8_t *s, size_t n);           /* s[0..n) is exactly one Steam id */

/* ---- diag_json.c ---- */
typedef struct mp_dg_w { uint8_t *p; size_t cap, n; } mp_dg_w;   /* n counts on past cap, nothing is written there */
void   mp_dg_raw(mp_dg_w *w, const void *s, size_t k);
void   mp_dg_lit(mp_dg_w *w, const char *s);
void   mp_dg_str(mp_dg_w *w, const uint8_t *utf8, size_t n);   /* a JSON string with the escapes of System.Text.Json */

/* What cleans a string value: three buffers of cap bytes and the literals. NULL: strings are only written anew. */
typedef struct mp_dg_scrub { uint8_t *a, *b, *c; size_t cap; const char *user, *ip, *code; } mp_dg_scrub;
void   mp_dg_scrubbed(mp_dg_w *w, const uint8_t *utf8, size_t n, const mp_dg_scrub *sc);

/* The functions below read JSON that mp_json_check accepted; on anything else they stay inside p[0..n) and stop. */
size_t   mp_dg_ws(const uint8_t *p, size_t n, size_t i);       /* the first byte at or after i that is not white space */
size_t   mp_dg_skip(const uint8_t *p, size_t n, size_t i);     /* the end of the value that starts at i */
unsigned mp_dg_depth(const uint8_t *p, size_t n);              /* how deep objects and lists are nested */
/* The decoded text of a string value p[from..to) (quotes included) as UTF-8 into dst: length, or MP_E_FULL. */
long     mp_dg_unstr(uint8_t *dst, size_t cap, const uint8_t *p, size_t from, size_t to);
void     mp_dg_restr(mp_dg_w *w, const uint8_t *p, size_t from, size_t to);   /* a string written anew, nothing removed */
/* A property name written anew. With sc the key and the salt go from it (a figure key is the name of an entry in the mod's
 * tables); nothing else does, as in the relay. */
void     mp_dg_name(mp_dg_w *w, const uint8_t *p, size_t from, size_t to, const mp_dg_scrub *sc);
int      mp_dg_key_is(const uint8_t *p, size_t from, size_t to, const char *name);
/* The value p[from..to) in the compact form the relay writes: white space gone, numbers as they are, strings anew. With sc
 * strings are cleaned, property names lose key and salt (mp_dg_name), and a number that is a Steam id becomes the string
 * "<steamid>" (the relay writes that number as it came). */
void     mp_dg_value(mp_dg_w *w, const uint8_t *p, size_t from, size_t to, const mp_dg_scrub *sc);

/* The members of an object or the elements of a list, one after the other. */
typedef struct mp_dg_it { const uint8_t *p; size_t n, i; int obj; size_t kf, kt, vf, vt; } mp_dg_it;
void mp_dg_open(mp_dg_it *it, const uint8_t *p, size_t from, size_t to);   /* p[from] is '{' or '[' */
int  mp_dg_next(mp_dg_it *it);   /* 1: the value is p[vf..vt), in an object its name p[kf..kt) with the quotes */

/* ---- diag.c ---- */
/* The partner's report with "role":"joiner", written anew as the relay does (DiagReportStore.SavePartner without the file):
 * length in work, or MP_E_FORMAT. v[0] and v[1] get where kind and sum sit in p. */
long mp_dg_partner(const uint8_t *p, size_t n, uint8_t *work, size_t cap, mp_json_val *v);

#endif
