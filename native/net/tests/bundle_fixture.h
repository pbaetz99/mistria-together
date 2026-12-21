/* Builds signed .mmpu bundles in memory for the tests (the same layout as UpdateBundle.Pack in C#, written independently so a
 * mistake in one reader or writer cannot hide in the other). Test key only: the seed below signs nothing outside the tests. */
#ifndef MP_BUNDLE_FIXTURE_H
#define MP_BUNDLE_FIXTURE_H
#include "../bundle.h"
#include "../crypto.h"
#include "monocypher-ed25519.h"
#include <stdio.h>
#include <string.h>

#define FX_FORMAT_RELAY 1   /* the relay format: only built to see it refused */

typedef struct fx_file {
    const char *path;
    const void *data;
    size_t len;
    long claim_len;            /* 0: len; else the size the manifest claims */
    const char *claim_hash;    /* NULL: the real SHA-256; else this text */
} fx_file;

typedef struct fx_opts {
    int format;                /* 0: native (2); else as given */
    long long seq;             /* 0: 1 */
    const char *version;       /* NULL: "1.0" */
    long abi;                  /* 0: 1; -1: field left out */
    const char *tree;          /* NULL: 64 x 'b' */
    const char *momi_url, *momi_file, *momi_sha;
    uint8_t seed_byte;         /* 0: the test key; else another key */
    int dry_run;
    const char *channel;       /* NULL: field left out (= stable); else this text */
} fx_opts;

static inline void fx_key(uint8_t seed_byte, uint8_t secret[64], uint8_t pub[32])
{
    uint8_t seed[32];
    memset(seed, seed_byte ? seed_byte : 0x42, sizeof seed);
    crypto_ed25519_key_pair(secret, pub, seed);
}

static inline void fx_hex(char *out, const uint8_t *in, size_t n)
{
    for (size_t i = 0; i < n; i++)
        sprintf(out + 2 * i, "%02x", in[i]);
}

/* the manifest text of files[0..n) */
static inline int fx_manifest(char *out, size_t cap, const fx_opts *o, const fx_file *f, size_t n)
{
    int format = o->format ? o->format : MP_BUNDLE_FORMAT_NATIVE;
    size_t k = 0;
    int w = snprintf(out, cap, "{\"format\":%d,\"seq\":%lld,\"version\":\"%s\",\"created\":\"2026-12-08T10:00:00Z\",\"commit\":\"abc\","
                     "\"dryRun\":%s,\"modTree\":\"%s\",", format, o->seq ? o->seq : 1, o->version ? o->version : "1.0",
                     o->dry_run ? "true" : "false", o->tree ? o->tree : "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    k = (size_t)w;
    if (o->channel)
        k += (size_t)snprintf(out + k, cap - k, "\"channel\":\"%s\",", o->channel);
    if (format == FX_FORMAT_RELAY)
        k += (size_t)snprintf(out + k, cap - k, "\"deriveWindowed\":true,");
    else if (o->abi >= 0)
        k += (size_t)snprintf(out + k, cap - k, "\"abi\":%ld,", o->abi ? o->abi : 1);
    k += (size_t)snprintf(out + k, cap - k, "\"files\":[");
    for (size_t i = 0; i < n; i++) {
        char hex[65];
        uint8_t h[32];
        mp_sha256(h, f[i].data ? f[i].data : "", f[i].len);
        fx_hex(hex, h, 32);
        k += (size_t)snprintf(out + k, cap - k, "%s{\"path\":\"%s\",\"size\":%ld,\"sha256\":\"%s\"}", i ? "," : "", f[i].path,
                              f[i].claim_len ? f[i].claim_len : (long)f[i].len, f[i].claim_hash ? f[i].claim_hash : hex);
    }
    k += (size_t)snprintf(out + k, cap - k, "],\"momi\":{\"version\":\"v0.18.0-mt.1\",\"file\":\"%s\",\"url\":\"%s\",\"sha256\":\"%s\"}}",
                          o->momi_file ? o->momi_file : "MOMI.exe", o->momi_url ? o->momi_url : "https://github.com/x/y/MOMI.exe",
                          o->momi_sha ? o->momi_sha : "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    return k < cap ? (int)k : -1;
}

/* signs manifest text as it is and appends the file data; returns the length of the bundle, 0 if cap is too small */
static inline size_t fx_sign(uint8_t *out, size_t cap, uint8_t seed_byte, const char *manifest, const fx_file *f, size_t n)
{
    uint8_t secret[64], pub[32];
    static uint8_t signed_[8 + 12 + 70000];
    size_t ml = strlen(manifest), k = 0;
    fx_key(seed_byte, secret, pub);
    if (12 + ml + 64 > cap || ml > 70000)
        return 0;
    memcpy(out, "MMPUPD01", 8);
    out[8] = (uint8_t)ml; out[9] = (uint8_t)(ml >> 8); out[10] = (uint8_t)(ml >> 16); out[11] = (uint8_t)(ml >> 24);
    memcpy(out + 12, manifest, ml);
    memcpy(signed_, "MMPU-v1\n", 8);
    memcpy(signed_ + 8, out, 12 + ml);
    crypto_ed25519_sign(out + 12 + ml, secret, signed_, 8 + 12 + ml);
    k = 12 + ml + 64;
    for (size_t i = 0; i < n; i++) {
        if (k + f[i].len > cap)
            return 0;
        if (f[i].len)
            memcpy(out + k, f[i].data, f[i].len);
        k += f[i].len;
    }
    return k;
}

static inline size_t fx_build(uint8_t *out, size_t cap, const fx_opts *o, const fx_file *f, size_t n)
{
    static char manifest[70000];
    if (fx_manifest(manifest, sizeof manifest, o, f, n) < 0)
        return 0;
    return fx_sign(out, cap, o->seed_byte, manifest, f, n);
}

static const char FX_MOD_MANIFEST[] = "{\"name\":\"Multiplayer\",\"version\":\"1.0\"}";

#endif
