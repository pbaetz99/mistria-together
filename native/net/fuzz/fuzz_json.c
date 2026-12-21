/* libFuzzer target for the JSON checker and the two JSON readers built on it (relay messages, mp_control.json). Invariants:
 * no crash or sanitizer finding, every reported field lies inside the input, a copied string reads back equal, and a control
 * message the parser accepts encodes and parses back to the same message. */
#include "../codec.h"
#include "../json.h"
#include "../mp_err.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static const char *const names[] = { "mp_msg", "player_id", "players", "name", "chunks", "port", "steam", "a", "" };
#define NAMES (sizeof names / sizeof names[0])

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static char str[300];
    static uint8_t enc[4096];
    mp_json_val v[NAMES];
    for (unsigned flags = 0; flags <= MP_JSON_UNIQUE_KEYS; flags++) {
        int r = mp_json_check(data, size, flags, names, NAMES, v);
        for (size_t k = 0; k < NAMES; k++) {
            if (r != MP_OK && v[k].type != MP_JSON_NONE)
                abort();
            if (v[k].type == MP_JSON_NONE)
                continue;
            if ((size_t)v[k].off + v[k].len > size || v[k].len == 0)
                abort();
            int64_t x;
            (void)mp_json_int(data, &v[k], INT32_MIN, INT32_MAX, &x);
            (void)mp_json_trunc(data, &v[k], INT64_MIN, INT64_MAX, &x);
            (void)mp_json_nonzero(data, &v[k]);
            (void)mp_json_str_blank(data, &v[k]);
            int n = mp_json_str(data, &v[k], str, sizeof str);
            if (n >= (int)sizeof str || (n >= 0 && (strlen(str) != (size_t)n || !mp_json_str_eq(data, &v[k], str))))
                abort();
        }
    }
    mp_control ctl;
    (void)mp_control_parse(data, size, &ctl);
    mp_msg m, back;
    if (mp_msg_parse(data, size, &m) == MP_OK && m.kind >= MP_MSG_SNAP_REQ) {
        int n = mp_msg_encode(enc, sizeof enc, &m);
        if (n >= 0) {   /* a snapshot name off the list does not encode; everything else must come back the same */
            if (mp_msg_parse(enc, (size_t)n, &back) != MP_OK || back.kind != m.kind || back.file_id != m.file_id ||
                back.chunks != m.chunks || back.bytes != m.bytes || back.from != m.from || back.count != m.count ||
                back.seq != m.seq || back.size != m.size || strcmp(back.id, m.id) || strcmp(back.version, m.version))
                abort();
        } else if (n != MP_E_ARG || (m.kind != MP_MSG_SNAP_BEGIN && m.kind != MP_MSG_SNAP_END) || m.file_id != 0)
            abort();
    }
    return 0;
}
