/* AP8: packet codec, relay messages and mp_control.json against the C# relay. The golden files (tests/golden/codec.txt,
 * msg.txt, control.txt) come from the relay itself (tests/golden/gen); the hand cases port RelayPacketCodecTests.cs and
 * RelayMessageTests.cs, plus the size limits the golden files leave out. */
#include "../codec.h"
#include "../mp_err.h"
#include "../mp_limits.h"
#include "golden.h"
#include "mp_test.h"
#include <inttypes.h>
#include <stdlib.h>
#include <string.h>

#define S(lit) (const uint8_t *)(lit), (sizeof(lit) - 1)

static char line[GOLDEN_LINE];
static uint8_t a[GOLDEN_LINE / 2], b[GOLDEN_LINE / 2], c[GOLDEN_LINE / 2], out[GOLDEN_LINE];
static uint8_t big[1 + MP_CRASH_HEADER + 2 * MP_MAX_CRASH_PART_BYTES + 2];

static int mismatch(const char *what, const char *w)
{
    mp_test_failed++;
    fprintf(stderr, "%s: C differs from C# at %.200s\n", what, w);
    return 0;
}

static int hex_eq(const uint8_t *p, size_t n, const char *w)
{
    int m = golden_hex(w, c, sizeof c);
    return m >= 0 && (size_t)m == n && memcmp(p, c, n) == 0;
}

static void const_line(char **w)
{
    long v = strtol(w[2], NULL, 10);
    static const struct { const char *name; long v; } k[] = {
        { "kind_Json", MP_PKT_JSON }, { "kind_SnapshotChunk", MP_PKT_SNAPSHOT }, { "kind_CrashReport", MP_PKT_CRASH },
        { "kind_UpdateChunk", MP_PKT_UPDATE }, { "kind_DiagReport", MP_PKT_DIAG }, { "kind_FigurePart", MP_PKT_FIGURE }, { "file_World", MP_SNAP_WORLD }, { "file_Terrain", MP_SNAP_TERRAIN },
        { "reject_WrongCode", MP_REJECT_WRONG_CODE }, { "reject_SessionFull", MP_REJECT_SESSION_FULL },
        { "reject_VersionMismatch", MP_REJECT_VERSION_MISMATCH }, { "steam_Hello", MP_STEAM_HELLO },
        { "steam_Accept", MP_STEAM_ACCEPT }, { "steam_Reject", MP_STEAM_REJECT }, { "steam_Ping", MP_STEAM_PING },
        { "steam_Bye", MP_STEAM_BYE }, { "steam_Challenge", MP_STEAM_CHALLENGE }, { "steam_Auth", MP_STEAM_AUTH },
    };
    for (size_t i = 0; i < sizeof k / sizeof k[0]; i++)
        if (strcmp(k[i].name, w[1]) == 0) {
            MP_CHECK(k[i].v == v);
            return;
        }
    mismatch("const (C has no such constant)", w[1]);   /* a new enum value in C# must reach codec.h */
}

static void dec_line(char **w, int nw)
{
    int n = golden_hex(w[1], a, sizeof a);
    mp_packet p;
    int ok = mp_codec_decode(a, (size_t)n, &p) == MP_OK;
    mp_test_checks++;
    /* AP-38: file id 3 (the pictures set) is C only; the C# relay refuses it, so no set crosses a relay. The one wanted difference. */
    if (n > (int)MP_SNAP_HEADER && a[0] == MP_PKT_SNAPSHOT && a[1] == MP_SNAP_ART && !atoi(w[2])) {
        a[1] = MP_SNAP_TERRAIN;   /* C takes it exactly when it takes the same packet for file id 2 */
        MP_CHECK(ok == (mp_codec_decode(a, (size_t)n, &p) == MP_OK));
        return;
    }
    if (ok != atoi(w[2]))
        return (void)mismatch("dec", w[1]);
    if (!ok)
        return;
    char got[256] = "";
    mp_snap_chunk s;
    mp_crash cr;
    mp_upd_chunk u;
    /* the call comes first: the order in which the arguments of one snprintf are evaluated is unspecified (clang for Windows goes
     * right to left), so the fields must not be read in the same expression as the call that fills them */
    if (p.kind == MP_PKT_SNAPSHOT) {
        int bad = mp_codec_snap(&p, &s);
        snprintf(got, sizeof got, bad ? "snap_bad" : "snap %u %" PRId32 " %u", s.file_id, s.seq, s.len);
    } else if (p.kind == MP_PKT_CRASH) {
        int bad = mp_codec_crash(&p, &cr);
        snprintf(got, sizeof got, bad ? "crash_bad" : "crash %u %u", cr.error_len, cr.log_len);
    } else if (p.kind == MP_PKT_UPDATE) {
        if (mp_codec_update(&p, &u))
            snprintf(got, sizeof got, "upd_bad");
        else {
            int k = snprintf(got, sizeof got, "upd ");
            for (uint32_t i = 0; i < MP_UPDATE_ID_PREFIX_BYTES; i++)
                k += snprintf(got + k, sizeof got - (size_t)k, "%02x", u.id_prefix[i]);
            snprintf(got + k, sizeof got - (size_t)k, " %" PRId32 " %u", u.index, u.len);
        }
    } else
        snprintf(got, sizeof got, "json %u", p.len);
    char want[256] = "";
    for (int i = 3; i < nw; i++)
        snprintf(want + strlen(want), sizeof want - strlen(want), i > 3 ? " %s" : "%s", w[i]);
    if (strcmp(got, want) != 0)
        mismatch("dec typed", w[1]);
}

static void enc_line(char **w, int nw)
{
    int r = -1;
    mp_test_checks++;
    if (strcmp(w[0], "enc_json") == 0 && nw == 3)
        r = mp_codec_enc_json(out, sizeof out, a, (size_t)golden_hex(w[1], a, sizeof a));
    else if (strcmp(w[0], "enc_diag") == 0 && nw == 3)
        r = mp_codec_enc_diag(out, sizeof out, a, (size_t)golden_hex(w[1], a, sizeof a));
    else if (strcmp(w[0], "enc_snap") == 0 && nw == 5)
        r = mp_codec_enc_snap(out, sizeof out, (uint8_t)atoi(w[1]), (int32_t)atol(w[2]), a, (size_t)golden_hex(w[3], a, sizeof a));
    else if (strcmp(w[0], "enc_crash") == 0 && nw == 4) {
        int e = golden_hex(w[1], a, sizeof a), l = golden_hex(w[2], b, sizeof b);
        r = mp_codec_enc_crash(out, sizeof out, a, (size_t)e, b, (size_t)l);
    } else if (strcmp(w[0], "enc_upd") == 0 && nw == 5)
        r = mp_codec_enc_update(out, sizeof out, w[1], (int32_t)atol(w[2]), a, (size_t)golden_hex(w[3], a, sizeof a));
    if (r < 0 || !hex_eq(out, (size_t)r, w[nw - 1]))
        mismatch(w[0], w[nw - 1]);
}

static void test_codec_golden(void)
{
    FILE *f = fopen("tests/golden/codec.txt", "r");
    MP_CHECK(f != NULL);
    if (!f)
        return;
    int lines = 0;
    while (fgets(line, sizeof line, f)) {
        char *w[8];
        int nw = golden_words(line, w, 8);
        if (nw < 3)
            continue;
        lines++;
        if (strcmp(w[0], "const") == 0)
            const_line(w);
        else if (strcmp(w[0], "dec") == 0)
            dec_line(w, nw);
        else
            enc_line(w, nw);
    }
    fclose(f);
    printf("codec.txt: %d lines checked against C#\n", lines);
    MP_CHECK(lines > 3000);
}

/* the same summary the generator prints for a C# message */
static void describe(const mp_msg *m, const uint8_t *json, char *s, size_t cap)
{
    char tmp[200];
    int k;
    switch (m->kind) {
    case MP_MSG_NONE: snprintf(s, cap, "none"); break;
    case MP_MSG_STATE:
        k = snprintf(s, cap, "state ");
        if (m->player_id.len == 9 && !memcmp(json + m->player_id.off, "\"p\\u0000\"", 9))
            snprintf(s + k, cap - (size_t)k, "7000");   /* "p\u0000": C strings cannot hold the NUL, the parser keeps the span */
        else if (mp_json_str(json, &m->player_id, tmp, sizeof tmp) < 0)
            snprintf(s + k, cap - (size_t)k, "?");
        else if (!tmp[0])
            snprintf(s + k, cap - (size_t)k, "-");
        else
            for (size_t i = 0; tmp[i]; i++)
                k += snprintf(s + k, cap - (size_t)k, "%02x", (uint8_t)tmp[i]);
        break;
    case MP_MSG_PLAYERS: snprintf(s, cap, "players"); break;
    case MP_MSG_SNAP_REQ: snprintf(s, cap, "snap_req"); break;
    case MP_MSG_SNAP_DONE: snprintf(s, cap, "snap_done"); break;
    case MP_MSG_SNAP_BEGIN: snprintf(s, cap, "snap_begin %u %" PRId32 " %" PRId32, m->file_id, m->chunks, m->bytes); break;
    case MP_MSG_SNAP_END: snprintf(s, cap, "snap_end %u", m->file_id); break;
    case MP_MSG_UPD_OFFER:
        k = snprintf(s, cap, "upd_offer %s %" PRId64 " ", m->id, m->seq);
        for (size_t i = 0; m->version[i]; i++)
            k += snprintf(s + k, cap - (size_t)k, "%02x", (uint8_t)m->version[i]);
        snprintf(s + k, cap - (size_t)k, " %" PRId64 " %" PRId32, m->size, m->chunks);
        break;
    case MP_MSG_UPD_GET: snprintf(s, cap, "upd_get %s %" PRId32 " %" PRId32, m->id, m->from, m->count); break;
    case MP_MSG_UPD_GONE: snprintf(s, cap, "upd_gone %s", m->id); break;
    default: snprintf(s, cap, "?"); break;
    }
}

/* "enc <summary> <hexjson>": rebuild the message from the summary words and encode it */
static void msg_enc_line(char **w, int nw)
{
    mp_msg m;
    memset(&m, 0, sizeof m);
    const char *k = w[1];
    mp_test_checks++;
    if (!strcmp(k, "snap_req")) m.kind = MP_MSG_SNAP_REQ;
    else if (!strcmp(k, "snap_done")) m.kind = MP_MSG_SNAP_DONE;
    else if (!strcmp(k, "snap_begin") && nw == 6) {
        m.kind = MP_MSG_SNAP_BEGIN;
        m.file_id = (uint8_t)atoi(w[2]);
        m.chunks = (int32_t)atol(w[3]);
        m.bytes = (int32_t)atol(w[4]);
    } else if (!strcmp(k, "snap_end") && nw == 4) {
        m.kind = MP_MSG_SNAP_END;
        m.file_id = (uint8_t)atoi(w[2]);
    } else if (!strcmp(k, "upd_offer") && nw == 8) {
        m.kind = MP_MSG_UPD_OFFER;
        snprintf(m.id, sizeof m.id, "%s", w[2]);
        m.seq = strtoll(w[3], NULL, 10);
        int n = golden_hex(w[4], (uint8_t *)m.version, sizeof m.version - 1);
        m.version[n < 0 ? 0 : n] = 0;
        m.size = strtoll(w[5], NULL, 10);
        m.chunks = (int32_t)atol(w[6]);
    } else if (!strcmp(k, "upd_get") && nw == 6) {
        m.kind = MP_MSG_UPD_GET;
        snprintf(m.id, sizeof m.id, "%s", w[2]);
        m.from = (int32_t)atol(w[3]);
        m.count = (int32_t)atol(w[4]);
    } else if (!strcmp(k, "upd_gone") && nw == 4) {
        m.kind = MP_MSG_UPD_GONE;
        snprintf(m.id, sizeof m.id, "%s", w[2]);
    }
    int r = mp_msg_encode(out, sizeof out, &m);
    if (r < 0 || !hex_eq(out, (size_t)r, w[nw - 1]))
        mismatch("msg enc", w[nw - 1]);
    else {   /* and what C sends, C reads back the same */
        mp_msg back;
        MP_CHECK(mp_msg_parse(out, (size_t)r, &back) == MP_OK && back.kind == m.kind && back.file_id == m.file_id &&
                 back.chunks == m.chunks && back.seq == m.seq && strcmp(back.version, m.version) == 0);
    }
}

static void test_msg_golden(void)
{
    FILE *f = fopen("tests/golden/msg.txt", "r");
    MP_CHECK(f != NULL);
    if (!f)
        return;
    int lines = 0;
    while (fgets(line, sizeof line, f)) {
        char *w[10];
        int nw = golden_words(line, w, 10);
        if (nw < 3)
            continue;
        lines++;
        if (strcmp(w[0], "enc") == 0) {
            msg_enc_line(w, nw);
            continue;
        }
        int n = golden_hex(w[1], a, sizeof a);
        mp_msg m;
        int r = mp_msg_parse(a, (size_t)n, &m);
        char got[400], want[400] = "";
        if (r != MP_OK)
            m.kind = MP_MSG_NONE;
        describe(&m, a, got, sizeof got);
        for (int i = 2; i < nw; i++)
            snprintf(want + strlen(want), sizeof want - strlen(want), i > 2 ? " %s" : "%s", w[i]);
        mp_test_checks++;
        if (strcmp(got, want) != 0) {
            fprintf(stderr, "msg: C '%s' (r=%d), C# '%s'\n", got, r, want);
            mismatch("msg parse", w[1]);
        }
    }
    fclose(f);
    printf("msg.txt: %d lines checked against C#\n", lines);
    MP_CHECK(lines > 200);
}

static void test_control_golden(void)
{
    FILE *f = fopen("tests/golden/control.txt", "r");
    MP_CHECK(f != NULL);
    if (!f)
        return;
    int lines = 0;
    while (fgets(line, sizeof line, f)) {
        char *w[12];
        int nw = golden_words(line, w, 12);
        if (nw < 3)
            continue;
        lines++;
        int n = golden_hex(w[1], a, sizeof a);
        mp_control ctl;
        int r = mp_control_parse(a, (size_t)n, &ctl);
        mp_test_checks++;
        if (strcmp(w[2], "ex") == 0) {
            if (r == MP_OK)
                mismatch("control (C# throws)", w[1]);
            continue;
        }
        if (r != MP_OK || nw != 10) {
            mismatch("control (C# reads it)", w[1]);
            continue;
        }
        char want[600];
        snprintf(want, sizeof want, "%s %s %s %s %s %s %s", w[3], w[4], w[5], w[6], w[7], w[8], w[9]);
        char got[600], hx[3][520];
        const char *txt[3] = { ctl.mode, ctl.ip, ctl.join_code };
        for (int t = 0; t < 3; t++) {
            hx[t][0] = 0;
            if (!txt[t][0])
                strcpy(hx[t], "-");
            for (size_t i = 0; txt[t][i] && i < 256; i++)
                snprintf(hx[t] + 2 * i, 3, "%02x", (uint8_t)txt[t][i]);
        }
        snprintf(got, sizeof got, "%s %s %s %" PRId32 " %" PRId64 " %d %" PRId64, hx[0], hx[1], hx[2], ctl.port, ctl.seq, ctl.steam,
                 ctl.invite);
        if (strcmp(got, want) != 0) {
            fprintf(stderr, "control: C '%s', C# '%s'\n", got, want);
            mismatch("control", w[1]);
        }
    }
    fclose(f);
    printf("control.txt: %d lines checked against C#\n", lines);
    MP_CHECK(lines > 100);
}

/* RelayPacketCodecTests.cs and CrashReportCodecTests, the cases with sizes the golden files leave out */
static void test_codec_limits(void)
{
    mp_packet p;
    mp_snap_chunk s;
    mp_crash cr;
    mp_upd_chunk u;
    for (uint32_t i = 0; i < MP_MAX_SNAPSHOT_CHUNK_BYTES; i++)
        a[i] = (uint8_t)(i % 251u);
    /* LargeCodecPayloadRoundTripsWithoutJsonEncoding: 1024 bytes fit, 1025 do not */
    int n = mp_codec_enc_snap(out, sizeof out, MP_SNAP_TERRAIN, 3, a, MP_MAX_SNAPSHOT_CHUNK_BYTES);
    MP_CHECK(n == 1 + 5 + 1024 && mp_codec_decode(out, (size_t)n, &p) == MP_OK && mp_codec_snap(&p, &s) == MP_OK);
    MP_CHECK(s.file_id == MP_SNAP_TERRAIN && s.seq == 3 && s.len == 1024 && memcmp(s.data, a, 1024) == 0);
    out[n] = 0;
    MP_CHECK(mp_codec_decode(out, (size_t)n + 1, &p) == MP_E_LIMIT && p.kind == 0);
    MP_CHECK(mp_codec_enc_snap(out, sizeof out, MP_SNAP_TERRAIN, 3, a, 1025) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_snap(out, sizeof out, 9, 3, a, 1) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_snap(out, sizeof out, MP_SNAP_WORLD, -1, a, 1) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_snap(out, 6, MP_SNAP_WORLD, 0, a, 1) == MP_E_FULL);

    /* EmptyLogIsValidAndMaxSizedPartsFit / DecodeRejectsOversizedParts */
    static uint8_t part[MP_MAX_CRASH_PART_BYTES + 1];
    n = mp_codec_enc_crash(big, sizeof big, part, MP_MAX_CRASH_PART_BYTES, part, MP_MAX_CRASH_PART_BYTES);
    MP_CHECK(n == (int)(1 + 4 + 2 * MP_MAX_CRASH_PART_BYTES) && mp_codec_decode(big, (size_t)n, &p) == MP_OK);
    MP_CHECK(mp_codec_crash(&p, &cr) == MP_OK && cr.error_len == MP_MAX_CRASH_PART_BYTES && cr.log_len == MP_MAX_CRASH_PART_BYTES);
    n = mp_codec_enc_crash(big, sizeof big, part, 1, NULL, 0);
    MP_CHECK(n == 6 && mp_codec_decode(big, 6, &p) == MP_OK && mp_codec_crash(&p, &cr) == MP_OK && cr.log_len == 0);
    MP_CHECK(mp_codec_enc_crash(big, sizeof big, part, MP_MAX_CRASH_PART_BYTES + 1, part, 1) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_crash(big, sizeof big, part, 0, part, 1) == MP_E_ARG);
    /* oversized log part built by hand (the C# test encodes it, C refuses to) */
    big[0] = MP_PKT_CRASH;
    big[1] = 1, big[2] = big[3] = big[4] = 0;
    MP_CHECK(mp_codec_decode(big, 1 + 4 + 1 + MP_MAX_CRASH_PART_BYTES + 1, &p) == MP_E_FORMAT);
    MP_CHECK(mp_codec_decode(big, 1 + 4 + 1 + MP_MAX_CRASH_PART_BYTES, &p) == MP_OK);

    /* JSON: 1 MiB is fine, one more byte is MP_E_LIMIT; an empty JSON packet is malformed */
    static uint8_t js[2 + MP_MAX_JSON_BYTES];
    js[0] = MP_PKT_JSON;
    MP_CHECK(mp_codec_decode(js, 1 + MP_MAX_JSON_BYTES, &p) == MP_OK && p.len == MP_MAX_JSON_BYTES);
    MP_CHECK(mp_codec_decode(js, 2 + MP_MAX_JSON_BYTES, &p) == MP_E_LIMIT);
    MP_CHECK(mp_codec_decode(js, 1, &p) == MP_E_FORMAT);
    MP_CHECK(mp_codec_enc_json(out, sizeof out, js, 0) == MP_E_ARG);

    /* update chunk: 1024 data bytes fit, 1025 not; id must be 64 lower-case hex */
    const char *id = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    n = mp_codec_enc_update(out, sizeof out, id, 7, a, MP_MAX_SNAPSHOT_CHUNK_BYTES);
    MP_CHECK(n == 1 + 12 + 1024 && mp_codec_decode(out, (size_t)n, &p) == MP_OK && mp_codec_update(&p, &u) == MP_OK);
    MP_CHECK(u.index == 7 && u.len == 1024 && u.id_prefix[0] == 0x01 && u.id_prefix[7] == 0xef);
    MP_CHECK(mp_codec_decode(out, (size_t)n + 1, &p) == MP_E_FORMAT);
    MP_CHECK(mp_codec_enc_update(out, sizeof out, "0123", 0, a, 1) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_update(out, sizeof out, "0123456789ABCDEF0123456789abcdef0123456789abcdef0123456789abcdef", 0, a, 1) == MP_E_ARG);
    MP_CHECK(mp_codec_enc_update(out, sizeof out, id, -1, a, 1) == MP_E_ARG);

    /* typed decoders refuse the wrong kind and hand-made views */
    mp_packet j = { MP_PKT_JSON, a, 4 };
    MP_CHECK(mp_codec_snap(&j, &s) == MP_E_FORMAT && mp_codec_crash(&j, &cr) == MP_E_FORMAT && mp_codec_update(&j, &u) == MP_E_FORMAT);
    mp_packet shortsnap = { MP_PKT_SNAPSHOT, a, 5 };
    a[0] = MP_SNAP_WORLD;
    MP_CHECK(mp_codec_snap(&shortsnap, &s) == MP_E_FORMAT);
    MP_CHECK(mp_codec_decode(NULL, 3, &p) == MP_E_ARG && mp_codec_snap(NULL, &s) == MP_E_ARG);
}

/* RelayMessageTests.cs ported, plus what the golden matrix cannot show */
static void test_messages(void)
{
    mp_msg m;
    MP_CHECK(mp_msg_parse(S("{\"mp_msg\":\"snap_begin\",\"name\":\"world_snapshot.json\",\"chunks\":4,\"bytes\":3600}"), &m) == MP_OK);
    MP_CHECK(m.kind == MP_MSG_SNAP_BEGIN && m.file_id == MP_SNAP_WORLD && m.chunks == 4 && m.bytes == 3600);
    MP_CHECK(mp_msg_parse(S("{\"mp_msg\":\"unknown\"}"), &m) == MP_OK && m.kind == MP_MSG_NONE);
    MP_CHECK(mp_msg_parse(S("not json"), &m) == MP_E_FORMAT && m.kind == MP_MSG_NONE);
    MP_CHECK(mp_msg_parse(S("{\"players\":[]}"), &m) == MP_OK && m.kind == MP_MSG_PLAYERS);
    const char *st = "{\"player_id\":\"p1\",\"x\":12}";
    MP_CHECK(mp_msg_parse((const uint8_t *)st, strlen(st), &m) == MP_OK && m.kind == MP_MSG_STATE);
    MP_CHECK(m.player_id.off == 13 && m.player_id.len == 4 && mp_json_str_eq((const uint8_t *)st, &m.player_id, "p1"));
    MP_CHECK(mp_msg_parse(S("{\"player_id\":\" \"}"), &m) == MP_OK && m.kind == MP_MSG_NONE);
    MP_CHECK(mp_msg_parse(S("{\"x\":12}"), &m) == MP_OK && m.kind == MP_MSG_NONE);
    MP_CHECK(mp_msg_parse(NULL, 0, NULL) == MP_E_ARG);

    /* the encoder refuses what C# would never send */
    memset(&m, 0, sizeof m);
    m.kind = MP_MSG_SNAP_END;
    MP_CHECK(mp_msg_encode(out, sizeof out, &m) == MP_E_ARG);   /* no name */
    m.kind = MP_MSG_UPD_GONE;
    MP_CHECK(mp_msg_encode(out, sizeof out, &m) == MP_E_ARG);   /* no id */
    m.kind = MP_MSG_NONE;
    MP_CHECK(mp_msg_encode(out, sizeof out, &m) == MP_E_ARG);
    m.kind = MP_MSG_SNAP_REQ;
    MP_CHECK(mp_msg_encode(out, 20, &m) == MP_E_FULL && mp_msg_encode(out, 21, &m) == 21);

    /* mp_control.json: RelayControlReadsFractionalPortFromGameJson, RelayControlUsesDefaultsForMissingFields */
    mp_control ctl;
    MP_CHECK(mp_control_parse(S("{\"ip\":\"127.0.0.1\",\"mode\":\"host\",\"port\":7777.0,\"seq\":2}"), &ctl) == MP_OK);
    MP_CHECK(!strcmp(ctl.ip, "127.0.0.1") && !strcmp(ctl.mode, "host") && ctl.port == 7777 && ctl.seq == 2);
    MP_CHECK(mp_control_parse(S("{}"), &ctl) == MP_OK && !strcmp(ctl.mode, "off") && !strcmp(ctl.ip, "127.0.0.1") && ctl.port == 0);
    /* join right (PLAN-LOBBY F4): absent or null is code, an unknown text fails closed to invite */
    MP_CHECK(ctl.join == MP_JOIN_CODE);
    MP_CHECK(mp_control_parse(S("{\"join\":null}"), &ctl) == MP_OK && ctl.join == MP_JOIN_CODE);
    MP_CHECK(mp_control_parse(S("{\"join\":\"code\"}"), &ctl) == MP_OK && ctl.join == MP_JOIN_CODE);
    MP_CHECK(mp_control_parse(S("{\"join\":\"friends\"}"), &ctl) == MP_OK && ctl.join == MP_JOIN_FRIENDS);
    MP_CHECK(mp_control_parse(S("{\"join\":\"invite\"}"), &ctl) == MP_OK && ctl.join == MP_JOIN_INVITE);
    MP_CHECK(mp_control_parse(S("{\"join\":\"partner\"}"), &ctl) == MP_OK && ctl.join == MP_JOIN_INVITE);
    MP_CHECK(mp_control_parse(S("{\"join\":3}"), &ctl) == MP_OK && ctl.join == MP_JOIN_INVITE);
    MP_CHECK(mp_control_parse(S("{\"forget\":3}"), &ctl) == MP_OK && ctl.forget == 3);   /* Remove in the lobby (AP-12) */
    MP_CHECK(mp_control_parse(S("{\"forget\":-2}"), &ctl) == MP_OK && ctl.forget == 0);
    static char longcode[400];
    int k = snprintf(longcode, sizeof longcode, "{\"join_code\":\"");
    memset(longcode + k, 'x', 300);
    strcpy(longcode + k + 300, "\"}");
    MP_CHECK(mp_control_parse((const uint8_t *)longcode, strlen(longcode), &ctl) == MP_E_LIMIT);
    MP_CHECK(mp_control_parse(S("{\"join_code\":\"a\\u0000b\"}"), &ctl) == MP_E_FORMAT);
    MP_CHECK(mp_control_parse(NULL, 0, NULL) == MP_E_ARG);
}

/* Review S17a, L5: the join code must not stay behind in mp_control_parse's own stack frame (README rule 6; the caller wipes its
 * copy). Like test_handshake.c only meaningful in the prod run of make test, where the stack is real. */
static const char ctl_code[] = "zq-probe-code-41";

static __attribute__((noinline)) void stack_ctl_parse(void)
{
    static const char json[] = "{\"mode\":\"join\",\"ip\":\"192.0.2.1\",\"join_code\":\"zq-probe-code-41\",\"seq\":1}";
    mp_control ctl;
    MP_CHECK(mp_control_parse((const uint8_t *)json, sizeof json - 1, &ctl) == MP_OK && strcmp(ctl.join_code, ctl_code) == 0);
    for (size_t i = 0; i < sizeof ctl; i++)
        ((volatile uint8_t *)&ctl)[i] = 0;
}

static __attribute__((noinline)) int stack_ctl_hits(void)
{
    /* uninitialized: the product flags (-ftrivial-auto-var-init=zero) would zero it and blind the probe */
    volatile uint8_t below[8192] __attribute__((uninitialized));
    int hits = 0;
    for (size_t i = 0; i + sizeof ctl_code - 1 <= sizeof below; i++) {
        size_t k = 0;
        while (k < sizeof ctl_code - 1 && below[i + k] == (uint8_t)ctl_code[k])
            k++;
        hits += k == sizeof ctl_code - 1;
    }
    return hits;
}

int main(void)
{
    test_codec_golden();
    test_msg_golden();
    test_control_golden();
    test_codec_limits();
    test_messages();
    stack_ctl_parse();
    MP_CHECK(stack_ctl_hits() == 0);
    return mp_test_done("test_codec");
}
