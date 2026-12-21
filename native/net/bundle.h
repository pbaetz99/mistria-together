/* Update bundle (.mmpu) check and unpack for the net part (plan section 5, AP13). Same container, signature and file rules as
 * relay/MistriaTogether.Relay/Update/UpdateBundle.cs, but only the native format (2) is read:
 *
 *   "MMPUPD01", u32 LE manifest length, manifest JSON, 64 byte Ed25519 signature, then the files one after the other.
 *   The signature covers "MMPU-v1\n" + magic + length + manifest (SignDomain); the manifest holds size and SHA-256 of every
 *   file. A plain format on purpose (no zip: no zip-slip, no bombs).
 *
 *   format 2 (native): files mod/<path>, net/mpnet.dll, loader/steam_api64.dll (both optional). The manifest has abi (what
 *                      the net part and the mod in this bundle speak to the loader). A relay of 928f724 refuses it at the
 *                      first check ("unsupported manifest format"), so it can never half-install one.
 *   format 1 (relay, the relay exes) is not read here: the in-process net part has no relay program to update, and its
 *   exe names are the one thing the rename to mt- changes. It is refused as "unsupported manifest format".
 *
 * Trust: nothing in the manifest is parsed before the signature held. Every length is bounded before it is used, every
 * name passes the rules below before it can reach a sink, and the sink only ever sees bytes whose file hash held. No malloc,
 * no recursion, no global state (README.md). mp_bundle is about 200 KB: it lives in the owner's state, never on the stack. */
#ifndef MP_BUNDLE_H
#define MP_BUNDLE_H
#include "crypto.h"
#include "mp_limits.h"
#include <stddef.h>
#include <stdint.h>

#define MP_BUNDLE_MAGIC        "MMPUPD01"
#define MP_BUNDLE_PREAMBLE     12u                       /* magic + manifest length */
#define MP_BUNDLE_MAX_MANIFEST (64u * 1024u)             /* UpdateBundle.MaxManifestBytes */
#define MP_BUNDLE_MAX_FILES    500u                      /* UpdateBundle.MaxFiles */
#define MP_BUNDLE_MAX_PATH     200u                      /* UpdateBundle.MaxPathChars */
#define MP_BUNDLE_MAX_DEPTH    8u                        /* path parts, "mod" counts (new; the mod has 3) */
#define MP_BUNDLE_MAX_ABI      65535u
#define MP_BUNDLE_MAX_SEQ      999999999999999999ll      /* 18 digits: staged-<seq> folder names are parsed with 18 */
#define MP_BUNDLE_MOD_MANIFEST_MAX (64u * 1024u)         /* mod/manifest.json is read into memory to check its name and version */
/* bytes of the header: preamble, manifest, signature. The caller needs this many bytes of the file to call mp_bundle_open */
#define MP_BUNDLE_HEAD_MAX     (MP_BUNDLE_PREAMBLE + MP_BUNDLE_MAX_MANIFEST + MP_ED25519_SIG)
#define MP_BUNDLE_NET_DLL      "net/mpnet.dll"
#define MP_BUNDLE_LOADER_DLL   "loader/steam_api64.dll"
#define MP_BUNDLE_NET_SO       "net/libmpnet.so"        /* the Linux part (item 2): the shim's install takes these two, Windows skips them */
#define MP_BUNDLE_LOADER_SO    "loader/libmpshim.so"

enum { MP_BUNDLE_FORMAT_NATIVE = 2 };
enum { MP_BF_MOD = 1, MP_BF_NET, MP_BF_LOADER, MP_BF_NET_LINUX, MP_BF_LOADER_LINUX };

typedef struct mp_bundle_file {
    char path[MP_BUNDLE_MAX_PATH + 1];
    uint8_t kind;                        /* MP_BF_* */
    uint64_t size;
    uint8_t sha256[MP_SHA256_BYTES];
} mp_bundle_file;

typedef struct mp_bundle {
    /* what mp_bundle_open filled in (all of it from a manifest whose signature held) */
    int format;                          /* MP_BUNDLE_FORMAT_NATIVE */
    int64_t seq;
    uint32_t abi;
    int dry_run, has_net, has_loader;
    char version[65];                    /* 1 to 64 printable ASCII characters */
    char channel[8];                     /* "stable" or "beta" (U-1); a manifest without the field is "stable" */
    uint8_t mod_tree[MP_SHA256_BYTES];   /* hash over the sorted mod file list, as the relay computes it (not checked here) */
    char momi_version[65], momi_file[101], momi_url[301];
    uint8_t momi_sha256[MP_SHA256_BYTES];
    uint32_t file_count;
    uint64_t data_offset;                /* length of the header = where the first file starts */
    uint64_t total_length;               /* header plus all files: what the file must be, byte for byte */
    mp_bundle_file files[MP_BUNDLE_MAX_FILES];
    /* after a finished scan: SHA-256 of the whole file = the bundle id */
    uint8_t id[MP_SHA256_BYTES];
    /* why the last call failed: a static text, never anything from the bundle */
    const char *why;
    uint32_t fail_file;                  /* index of the file a hash or a write failed on */
    /* the scan in progress */
    int scan;                            /* 0 none, 1 running, 2 done, -1 failed */
    uint32_t file;
    uint64_t in_file, pos;
    int file_open, file_skip;
    uint32_t aux_len;
    br_sha256_context file_hash, id_hash;
    /* signed bytes while the header is read; afterwards the scratch for mod/manifest.json */
    uint8_t scratch[8 + MP_BUNDLE_MAX_MANIFEST + MP_BUNDLE_PREAMBLE + MP_ED25519_SIG];
} mp_bundle;

/* UpdateBundle.HeaderLength: bytes needed for the header once the first MP_BUNDLE_PREAMBLE bytes are there. Value >= 0,
 * MP_E_AGAIN (fewer than MP_BUNDLE_PREAMBLE bytes), MP_E_FORMAT (not a bundle: wrong magic or a manifest length outside 1..64 KiB). */
int mp_bundle_head_length(const uint8_t *prefix, size_t n);

/* Checks magic, signature, then the manifest of the first bytes of a bundle (UpdateBundle.TryReadHeader + CheckManifest).
 * MP_OK (b is filled, ready for mp_bundle_scan), MP_E_AGAIN (the header is incomplete), MP_E_FORMAT (not a bundle, manifest
 * broken or against the rules), MP_E_AUTH (signature does not hold, or pub is NULL: no key built in), MP_E_LIMIT (more files or bytes
 * than allowed). b->why says which. The whole of b is rewritten. */
int mp_bundle_open(mp_bundle *b, const uint8_t *prefix, size_t n, const uint8_t *pub);

/* UpdateBundle.IsAllowedPath plus the two native names: the MP_BF_* kind a path has, 0 = not allowed. */
int mp_bundle_path_kind(const char *path);

/* Reads len bytes at off of the bundle file into buf: MP_OK, or an error (a file that ends first is MP_E_FORMAT). */
typedef int (*mp_bundle_read_fn)(void *ctx, uint64_t off, void *buf, size_t len);

/* Where the files go (unpacking). open: MP_OK to write this file, 1 to skip it (it is still hashed), an error stops the scan.
 * write gets the bytes in order. close(ok = 1) comes after the file's hash held, close(ok = 0) when the scan stops inside the
 * file; its return value matters for ok = 1 only (a failed fsync stops the scan). The sink gets a file's bytes while they are
 * hashed, so before it is known that the hash holds: only close(ok = 1) says so, and close(ok = 0) means "remove what you wrote". */
typedef struct mp_bundle_sink {
    int (*open)(void *ctx, const mp_bundle_file *f);
    int (*write)(void *ctx, const void *data, size_t len);
    int (*close)(void *ctx, int ok);
    void *ctx;
} mp_bundle_sink;

/* Reads the files of the bundle in order, hashes each (and the whole file for the id), hands the bytes to sink (may be NULL:
 * check only), and after the last file checks that mod/manifest.json names the Multiplayer mod in the bundle's version. At most
 * budget bytes per call, so the net thread is never held for long; call again on MP_E_AGAIN. The caller made sure that the
 * file is b->total_length long.
 * MP_OK (done: b->id is set), MP_E_AGAIN (budget used up), MP_E_FORMAT (a hash does not match, the file ends early, the mod
 * manifest does not fit), MP_E_STATE (called after done or after a failure), or what the reader or the sink returned. */
int mp_bundle_scan(mp_bundle *b, mp_bundle_read_fn rd, void *rd_ctx, const mp_bundle_sink *sink, uint64_t budget);

/* 64 lower-case hex characters of b->id, plus NUL */
void mp_bundle_id_hex(const mp_bundle *b, char out[65]);

#endif
