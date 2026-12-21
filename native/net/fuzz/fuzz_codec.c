/* libFuzzer target for the binary relay packets. Invariants: no crash or sanitizer finding, a decoded view lies inside the
 * input, and every packet the decoder accepts is rebuilt byte for byte by the matching encoder. */
#include "../codec.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static int inside(const uint8_t *p, size_t len, const uint8_t *data, size_t size)
{
    return len == 0 || (p >= data && p + len <= data + size);
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static uint8_t enc[1 + MP_CRASH_HEADER + 2 * MP_MAX_CRASH_PART_BYTES];
    mp_packet p;
    if (mp_codec_decode(data, size, &p) != MP_OK)
        return 0;
    if (!inside(p.data, p.len, data, size) || p.len + 1 != size)
        abort();
    int n = -1;
    mp_snap_chunk s;
    mp_crash c;
    mp_upd_chunk u;
    switch (p.kind) {
    case MP_PKT_JSON:
        n = mp_codec_enc_json(enc, sizeof enc, p.data, p.len);
        break;
    case MP_PKT_DIAG:
        n = mp_codec_enc_diag(enc, sizeof enc, p.data, p.len);
        break;
    case MP_PKT_FIGURE:
        n = mp_codec_enc_figure(enc, sizeof enc, p.data, p.len);
        break;
    case MP_PKT_SNAPSHOT:
        if (mp_codec_snap(&p, &s) != MP_OK || !inside(s.data, s.len, data, size))
            abort();
        n = mp_codec_enc_snap(enc, sizeof enc, s.file_id, s.seq, s.data, s.len);
        break;
    case MP_PKT_CRASH:
        if (mp_codec_crash(&p, &c) != MP_OK || !inside(c.error, c.error_len, data, size) || !inside(c.log, c.log_len, data, size))
            abort();
        n = mp_codec_enc_crash(enc, sizeof enc, c.error, c.error_len, c.log, c.log_len);
        break;
    case MP_PKT_UPDATE: {
        if (mp_codec_update(&p, &u) != MP_OK || !inside(u.data, u.len, data, size))
            abort();
        char id[MP_UPD_ID_HEX + 1];
        memset(id, '0', MP_UPD_ID_HEX);
        id[MP_UPD_ID_HEX] = 0;
        for (unsigned k = 0; k < MP_UPDATE_ID_PREFIX_BYTES; k++) {
            id[2 * k] = "0123456789abcdef"[u.id_prefix[k] >> 4];
            id[2 * k + 1] = "0123456789abcdef"[u.id_prefix[k] & 15];
        }
        n = mp_codec_enc_update(enc, sizeof enc, id, u.index, u.data, u.len);
        break;
    }
    default:
        abort();
    }
    if (n < 0 || (size_t)n != size || memcmp(enc, data, size) != 0)
        abort();
    return 0;
}
