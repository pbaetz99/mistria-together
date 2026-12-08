/* libFuzzer target for the update bundle header. Invariants: no crash or sanitizer finding; whatever mp_bundle_open accepts
 * obeys the limits the unpacking relies on (file count, path rules, sizes adding up to the length it reports).
 * First input byte: 0 = the rest is the file's first bytes as they come, 1 = the rest is manifest text that gets signed with the
 * test key (so the manifest parser, not the signature check, sees the bytes), 2 = the rest is a path for the path rules. */
#include "../bundle.h"
#include "../mp_err.h"
#include "../tests/bundle_fixture.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static mp_bundle B;

static int zero_reader(void *ctx, uint64_t off, void *buf, size_t len)
{
    (void)ctx;
    (void)off;
    memset(buf, 0, len);
    return MP_OK;
}

/* what an accepted header promises must hold together, or the scan could walk out of its arrays or the file */
static void check_accepted(const mp_bundle *b)
{
    uint64_t sum = 0;
    if (b->file_count < 1 || b->file_count > MP_BUNDLE_MAX_FILES || (b->format != MP_BUNDLE_FORMAT_RELAY && b->format != MP_BUNDLE_FORMAT_NATIVE))
        abort();
    for (uint32_t i = 0; i < b->file_count; i++) {
        size_t n = strlen(b->files[i].path);
        if (n == 0 || n > MP_BUNDLE_MAX_PATH || b->files[i].kind != mp_bundle_path_kind(b->format, b->files[i].path))
            abort();
        sum += b->files[i].size;
    }
    if (b->data_offset + sum != b->total_length || b->total_length > MP_MAX_UPDATE_BUNDLE_BYTES)
        abort();
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static uint8_t pub[32], secret[64], bundle[16 + 70000 + 64], text[70000];
    static int ready;
    if (!ready) {
        fx_key(0, secret, pub);
        ready = 1;
    }
    if (size == 0)
        return 0;
    const uint8_t *rest = data + 1;
    size_t n = size - 1;
    switch (data[0] % 3) {
    case 0: {
        int total = mp_bundle_head_length(rest, n);
        int r = mp_bundle_open(&B, rest, n, pub);
        if (r == MP_OK) {
            if (total < 0 || (size_t)total > n)
                abort();
            check_accepted(&B);
        }
        break;
    }
    case 1: {
        if (n > 65536)
            n = 65536;
        memcpy(text, rest, n);
        text[n] = 0;
        size_t len = fx_sign(bundle, sizeof bundle, 0, (const char *)text, NULL, 0);
        if (len == 0)
            break;
        if (mp_bundle_open(&B, bundle, len, pub) == MP_OK) {
            check_accepted(&B);
            (void)mp_bundle_scan(&B, zero_reader, NULL, NULL, 1u << 20);   /* against zeros: the first hash fails */
        }
        break;
    }
    default: {
        char path[260];
        if (n >= sizeof path)
            n = sizeof path - 1;
        memcpy(path, rest, n);
        path[n] = 0;
        (void)mp_bundle_path_kind(MP_BUNDLE_FORMAT_RELAY, path);
        (void)mp_bundle_path_kind(MP_BUNDLE_FORMAT_NATIVE, path);
        break;
    }
    }
    return 0;
}
