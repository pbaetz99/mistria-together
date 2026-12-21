/* diag.c against the relay (plan S13). Ported cases: DiagReportTests.cs (DiagCodecTests and DiagReportTests). Not ported, with
 * the reason: the log of an old mod in the old folder (the net part only ships with the new mod), the join code of the command
 * line (the net part has none), "kind 6 is unknown" (in v6 kind 6 is the figure packet, S13-figur). Added: the key and the salt
 * of docs/PLAN-HOSTSAVE.md section 3 are removed, the leftover of an earlier run, the tick, and the relay's own bytes for the same
 * inputs (tests/golden/diag.txt: limit, scrub, partner, report, reportbig), which is also the differential test of the scrubbing
 * C against C#. Every report written here is searched for a home path, a Steam id, a key and a salt. After the review: the
 * control comes from the session (mp_diag_control), never from a file; key and salt go before any cut, in any hex run of 32 or
 * more and in property names; a Steam id that is a JSON number or starts with 7656120 goes too.
 * Strings that would look like private data to the repo check (plan I8) are put together from pieces. */
#define _GNU_SOURCE
#include "rp_test.h"
#include "golden.h"
#include "../crypto.h"
#include "../diag.h"
#include "../diag_int.h"
#include "../json.h"

#define USER    "Zed Qux"   /* the OS user of these tests: a name with a space */
#define OUTP    P(MP, "diag_out.json")
#define CTLP    P(MP, "mp_control.json")   /* the net part never reads it: the control comes over the channel */
#define REPORTS P(MP, MP_DIAG_DIR)
#define GAMELOG P(ROOT, "log.txt")
#define HOME    "/ho" "me/"
#define WHOME   "\\ho" "me\\"
#define NET192  "192.1" "68"
#define NET10   "1" "0."
#define STEAM   "76561" "19"
#define STEAM2  "76561" "20"   /* account numbers from about 2.04 thousand million on */
#define HEX32   "0123456789abcdef0123456789ABCDEF"

static mp_diag D, D2;
static char CTL[20000];   /* the control the session handed over last */
static size_t CTLN;
static mp_diag_env DENV;
static mp_report_env ENV;
static uint8_t WORK[MP_DIAG_PARTNER_WORK];
static uint8_t RB[MP_DIAG_PARTNER_WORK + 64];
static long RBN;
static char FILES[200][MP_REPORT_NAME_MAX];
static unsigned NFILES;
static char BIG[900000], OUTJ[70000], PAD[40000];
static char *BP;
static size_t BN;
static uint8_t SENT[8][1 + MP_MAX_DIAG_REPORT_BYTES];
static size_t SENTN[8];
static unsigned NSENT;
static unsigned REPORTS_SEARCHED;

static void b_to(char *buf) { BP = buf; BN = 0; }
static void bs(const char *s) { size_t k = strlen(s); memcpy(BP + BN, s, k); BN += k; }
static void br(const char *s, unsigned n) { while (n--) bs(s); }
static void bi(int v) { char t[16]; snprintf(t, sizeof t, "%d", v); bs(t); }

static int in(const uint8_t *p, size_t n, const char *s)
{
    size_t k = strlen(s);
    for (size_t i = 0; i + k <= n; i++)
        if (memcmp(p + i, s, k) == 0)
            return 1;
    return 0;
}
static int has(const char *s) { return in(RB, (size_t)RBN, s); }
static int hexd(uint8_t c) { return (c >= '0' && c <= '9') || ((c | 32) >= 'a' && (c | 32) <= 'f'); }
static int dig(uint8_t c) { return c >= '0' && c <= '9'; }

/* acceptance: no home path, no Steam id, no key, no salt in p[0..n) (a report as it is on disk) */
static int clean(const uint8_t *p, size_t n)
{
    static const char *const names[] = { "Someone", "someone", "Doe", "muster", USER };
    for (unsigned i = 0; i < 5; i++)
        if (in(p, n, names[i]))
            return 0;
    for (size_t i = 0; i < n; i++) {
        size_t k = 0;
        if (i + 6 < n && memcmp(p + i, HOME, 6) == 0 && p[i + 6] != '/' && p[i + 6] != '"' && memcmp(p + i + 6, "\\u0022", n - i - 6 < 6 ? n - i - 6 : 6) != 0)
            return 0;
        if (hexd(p[i]) && (i == 0 || !hexd(p[i - 1]))) {
            while (i + k < n && hexd(p[i + k]))
                k++;
            if (k >= 32)
                return 0;
        }
        if ((memcmp(p + i, STEAM, n - i < 7 ? n - i : 7) == 0 || memcmp(p + i, STEAM2, n - i < 7 ? n - i : 7) == 0) && n - i >= 17 &&
            (i == 0 || !dig(p[i - 1]))) {
            for (k = 7; i + k < n && dig(p[i + k]);)
                k++;
            if (k == 17)
                return 0;
        }
    }
    return 1;
}

static void files_cb(void *c, const char *name)
{
    (void)c;
    if (NFILES >= 200 || strlen(name) >= MP_REPORT_NAME_MAX)
        return;
    unsigned i = NFILES++;
    for (; i > 0 && strcmp(FILES[i - 1], name) > 0; i--)
        memcpy(FILES[i], FILES[i - 1], MP_REPORT_NAME_MAX);
    snprintf(FILES[i], MP_REPORT_NAME_MAX, "%s", name);
}
/* the names in diag_reports, sorted */
static unsigned files(void)
{
    NFILES = 0;
    (void)plat_fs_list(REPORTS, files_cb, NULL);
    return NFILES;
}
/* a report into RB; every report read is searched for private data and must be one JSON object of at most 64 KiB if it is an own one */
static long rd(const char *name)
{
    RBN = get(P(REPORTS, name), RB, sizeof RB);
    if (RBN < 0)
        RBN = 0;
#ifdef _WIN32
    for (long i = 0; i + 14 <= RBN; i++)   /* the goldens come from a Linux relay */
        if (memcmp(RB + i, "\"os\":\"Windows\"", 14) == 0) {
            memcpy(RB + i, "\"os\":\"Linux\"", 12);
            memmove(RB + i + 12, RB + i + 14, (size_t)(RBN - i - 14));
            RBN -= 2;
        }
#endif
    REPORTS_SEARCHED++;
    MP_CHECK(clean(RB, (size_t)RBN));
    MP_CHECK(mp_json_check(RB, (size_t)RBN, 0, NULL, 0, NULL) == MP_OK);
    return RBN;
}
static int ends(const char *s, const char *tail) { size_t n = strlen(s), k = strlen(tail); return n >= k && strcmp(s + n - k, tail) == 0; }
static int any_file_ends(const char *tail)
{
    for (unsigned i = 0; i < NFILES; i++)
        if (ends(FILES[i], tail))
            return 1;
    return 0;
}

static void modlog(const void *data, size_t n)
{
    (void)t_mkdir(P(ROOT, "mod_data"));
    (void)t_mkdir(P(ROOT, "mod_data/mistria_together"));
    (void)t_mkdir(P(ROOT, "mod_data/mistria_together/logs"));
    put(P(ROOT, "mod_data/mistria_together/logs/mistria_together.log"), data, n);
}
static void append_game(const char *text, size_t n)
{
    static uint8_t t[400000];
    long have = get(GAMELOG, t, sizeof t - n);
    if (have < 0)
        have = 0;
    memcpy(t + have, text, n);
    put(GAMELOG, t, (size_t)have + n);
}
/* what the session does with every control message of the channel (chan.h recv, MP_CH_CONTROL) */
static void control_n(const char *json, size_t n)
{
    MP_CHECK(n < sizeof CTL);
    memcpy(CTL, json, n);
    CTLN = n;
    mp_diag_control(&D, (const uint8_t *)CTL, CTLN);
    mp_diag_control(&D2, (const uint8_t *)CTL, CTLN);
}
static void control(const char *json) { control_n(json, strlen(json)); }
/* a fresh folder, and the mod's control says nothing of diag, mode or names (the relay's "no control file") */
static void fresh_d(void)
{
    fresh();
    memcpy(CTL, "{}", 2);
    CTLN = 2;
}
static mp_diag *bare_diag(mp_diag *d, const char *version)   /* no control came yet */
{
    DENV.r = renv();
    DENV.version = version;
    DENV.user = USER;
    MP_CHECK(mp_diag_init(d, &DENV) == MP_OK);
    return d;
}
static mp_diag *new_diag(mp_diag *d, const char *version)
{
    bare_diag(d, version);
    mp_diag_control(d, (const uint8_t *)CTL, CTLN);
    return d;
}
static void out_file(const char *json, uint64_t age_ms)
{
    puts_(OUTP, json);
    set_mtime(OUTP, NOW - age_ms);
}
/* ModReport of the C# tests: each write is a new write time */
static void mod_report(int seq, const char *kind, const char *sum, const char *extra)
{
    b_to(BIG);
    bs("{\"v\":1,\"seq\":");
    bi(seq);
    bs(",\"kind\":\"");
    bs(kind);
    bs("\",\"sum\":\"");
    bs(sum);
    bs("\",\"mod\":\"5.2.0\"");
    bs(extra);
    bs("}");
    put(OUTP, BIG, BN);
    set_mtime(OUTP, NOW - 5000 + (uint64_t)seq);
}
#define FRAME(seq) mod_report(seq, "frame", "frame avg 24 ms", "")

static int s_ok(void *c, const uint8_t *p, size_t n)
{
    (void)c;
    if (NSENT < 8 && n <= sizeof SENT[0]) {
        memcpy(SENT[NSENT], p, n);
        SENTN[NSENT++] = n;
    }
    return MP_OK;
}
static int s_no(void *c, const uint8_t *p, size_t n) { (void)c; (void)p; (void)n; return MP_E_AGAIN; }
static int s_boom(void *c, const uint8_t *p, size_t n) { (void)c; (void)p; (void)n; return MP_E_IO; }
static unsigned log_lines_with(const char *part)
{
    unsigned n = 0;
    for (unsigned i = 0; i < NLOGS; i++)
        n += t_strstr(LOGS[i], part) != NULL;
    return n;
}

/* ---- DiagCodecTests ---- */

static void round_trip_keeps_the_json_and_empty_and_oversized_are_refused(void)
{
    static uint8_t pkt[2 + MP_MAX_DIAG_REPORT_BYTES], body[1 + MP_MAX_DIAG_REPORT_BYTES];
    mp_packet p;
    int n = mp_codec_enc_diag(pkt, sizeof pkt, (const uint8_t *)"{\"a\":1}", 7);
    MP_CHECK(n == 8 && mp_codec_decode(pkt, (size_t)n, &p) == MP_OK && p.kind == MP_PKT_DIAG && p.len == 7 && memcmp(p.data, "{\"a\":1}", 7) == 0);
    pkt[0] = MP_PKT_DIAG;
    MP_CHECK(mp_codec_decode(pkt, 1, &p) != MP_OK);
    MP_CHECK(mp_codec_decode(pkt, 1 + MP_MAX_DIAG_REPORT_BYTES, &p) == MP_OK);
    MP_CHECK(mp_codec_decode(pkt, 2 + MP_MAX_DIAG_REPORT_BYTES, &p) == MP_E_LIMIT);
    MP_CHECK(mp_codec_enc_diag(pkt, sizeof pkt, body, sizeof body) < 0 && mp_codec_enc_diag(pkt, sizeof pkt, body, 0) < 0);
}

static void crash_defaults_of_the_intake_stay_and_diag_options_apply(void)
{
    mp_intake in_ = { .interval_ms = MP_DIAG_RECEIVE_MIN_MS, .tag = "[DIAG]", .what = "diag report" };
    mp_gate a = { 0, 0 }, b = { 0, 0 };
    NLOGS = 0;
    MP_CHECK(!mp_intake_accept(&in_, &a, 0, NOW, &LOG));
    MP_CHECK(NLOGS == 1 && t_strstr(LOGS[0], "[DIAG] Dropped a diag report from the partner: no player bound yet"));
    MP_CHECK(mp_intake_accept(&in_, &a, 1, NOW, &LOG));
    MP_CHECK(!mp_intake_accept(&in_, &a, 1, NOW + 1000, &LOG));
    MP_CHECK(mp_intake_accept(&in_, &b, 1, NOW + 6000, &LOG));
}

/* ---- DiagReportTests: store ---- */

static void store_names_come_from_time_role_and_allowed_kind_only(void)
{
    char name[MP_REPORT_NAME_MAX];
    fresh_d();
    ENV = renv();
    OFF_MIN = 0;
    uint64_t t = RP_T0 + 3907000;   /* 21:05:07 */
    MP_CHECK(mp_diag_save(&ENV, "joiner", "../../x", (const uint8_t *)"{}", 2, t, name) == MP_OK && strcmp(name, "20261206-210507-joiner-other.json") == 0);
    MP_CHECK(mp_diag_save(&ENV, "joiner", "hitch", (const uint8_t *)"{}", 2, t, name) == MP_OK && strcmp(name, "20261206-210507-joiner-hitch.json") == 0);
    MP_CHECK(mp_diag_save(&ENV, "joiner", "hitch", (const uint8_t *)"{}", 2, t, name) == MP_OK && strcmp(name, "20261206-210507-joiner-hitch-1.json") == 0);
    MP_CHECK(mp_diag_save(&ENV, "joiner", NULL, (const uint8_t *)"{}", 2, t, name) == MP_OK && strcmp(name, "20261206-210507-joiner-other-1.json") == 0);
    MP_CHECK(mp_diag_save(&ENV, "joiner", "long_frame", (const uint8_t *)"{}", 2, t, name) == MP_OK && strcmp(name, "20261206-210507-joiner-long_frame.json") == 0);
    MP_CHECK(files() == 5 && count(MP, NULL) == 1);
}

static int save_partner(const char *json, size_t n, char *name)
{
    static uint8_t pkt[1 + MP_MAX_DIAG_REPORT_BYTES];
    mp_packet p;
    int k = mp_codec_enc_diag(pkt, sizeof pkt, (const uint8_t *)json, n);
    MP_CHECK(k > 0 && mp_codec_decode(pkt, (size_t)k, &p) == MP_OK);
    return mp_diag_save_partner(&ENV, &p, NOW, WORK, sizeof WORK, name);
}

static void partner_report_is_saved_as_joiner_and_logged_once_without_control_chars(void)
{
    char name[MP_REPORT_NAME_MAX];
    fresh_d();
    ENV = renv();
    b_to(BIG);
    bs("{\"kind\":\"frame\",\"role\":\"host\",\"sum\":\"a\\nb\\u0007");
    br("x", 400);
    bs("\"}");
    MP_CHECK(save_partner(BIG, BN, name) == MP_OK);
    MP_CHECK(ends(name, "-joiner-frame.json") && rd(name) > 0 && has("\"role\":\"joiner\"") && !has("\"host\""));
    MP_CHECK(NLOGS == 1 && strncmp(LOGS[0], "[DIAG] partner report frame: a?b?", 33) == 0 && strlen(LOGS[0]) <= 200);
    for (const char *c = LOGS[0]; *c; c++)
        MP_CHECK((uint8_t)*c >= 32 && *c != 127);
}

static void partner_report_that_is_not_a_json_object_is_dropped(void)
{
    static const char *const bad[] = { "not json", "[1,2]", "\"str\"" };
    char name[MP_REPORT_NAME_MAX];
    for (unsigned i = 0; i < 3; i++) {
        fresh_d();
        ENV = renv();
        MP_CHECK(save_partner(bad[i], strlen(bad[i]), name) == MP_E_FORMAT);
        MP_CHECK(files() == 0 && NLOGS == 1);
    }
    mp_packet j = { MP_PKT_JSON, (const uint8_t *)"{}", 2 };
    MP_CHECK(mp_diag_save_partner(&ENV, &j, NOW, WORK, sizeof WORK, name) == MP_E_FORMAT);
    mp_packet d = { MP_PKT_DIAG, (const uint8_t *)"{}", 2 };
    MP_CHECK(mp_diag_save_partner(&ENV, &d, NOW, WORK, sizeof WORK - 1, name) == MP_E_ARG && files() == 0);
}

static void partner_reports_never_push_out_own_ones(void)
{
    char name[MP_REPORT_NAME_MAX];
    fresh_d();
    ENV = renv();
    MP_CHECK(mp_diag_save(&ENV, MP_DIAG_HOST, "tick", (const uint8_t *)"{}", 2, NOW - 9 * 86400000ull, name) == MP_OK);
    for (unsigned i = 0; i < MP_MAX_KEPT_DIAG_REPORTS + 10; i++)
        MP_CHECK(mp_diag_save(&ENV, MP_DIAG_JOINER, "frame", (const uint8_t *)"{}", 2, NOW + i * 1000ull, name) == MP_OK);
    MP_CHECK(count(REPORTS, "-host-") == 1 && count(REPORTS, "-joiner-") == MP_MAX_KEPT_DIAG_REPORTS);
    MP_CHECK(!t_exists(P(REPORTS, "20261206-210000-joiner-frame.json")) && t_exists(P(REPORTS, "20261206-210059-joiner-frame.json")));
}

/* ---- DiagReportTests: reporter ---- */

static void a_mod_report_is_taken_once_per_seq_and_saved_locally(void)
{
    fresh_d();
    control("{\"mode\":\"host\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    mod_report(1, "hitch", "one frame 400 ms", "");
    MP_CHECK(mp_diag_poll(r) == 1);
    MP_CHECK(mp_diag_poll(r) == 0);
    MP_CHECK(files() == 1 && ends(FILES[0], "-host-hitch.json"));
    rd(FILES[0]);
    MP_CHECK(has("\"role\":\"host\"") && has("\"relay\":\"5.2.0.0\"") && has("\"at\":\"2026-12-06T21:00:00"));
    MP_CHECK(log_lines_with("[DIAG] own report hitch: one frame 400 ms") == 1);
}

static void a_file_touched_a_second_ago_waits_and_one_over_32_kb_or_not_an_object_is_ignored(void)
{
    fresh_d();
    mp_diag *r = new_diag(&D, "5.2.0.0");
    FRAME(1);
    set_mtime(OUTP, NOW);
    MP_CHECK(mp_diag_poll(r) == 0);
    NOW += 2000;
    MP_CHECK(mp_diag_poll(r) == 1);

    NOW += 180000;
    memset(PAD, 'x', MP_MAX_DIAG_MOD_BYTES);
    memcpy(PAD, ",\"pad\":\"", 8);
    strcpy(PAD + MP_MAX_DIAG_MOD_BYTES, "\"");
    mod_report(2, "frame", "frame avg 24 ms", PAD);
    MP_CHECK(mp_diag_poll(r) == 0 && log_lines_with("[DIAG] Mod report dropped: ") == 1);
    out_file("[1]", 5000);
    MP_CHECK(mp_diag_poll(r) == 0);
    NOW += 1000;
    out_file("[1]", 2000);   /* a newer write time: read, but it holds no object */
    MP_CHECK(mp_diag_poll(r) == 0 && files() == 1);
}

static void report_carries_the_last_50_mod_log_lines(void)
{
    fresh_d();
    b_to(BIG);
    for (int i = 1; i <= 120; i++) {
        bs("line ");
        bi(i);
        bs("\n");
    }
    modlog(BIG, BN);
    FRAME(1);
    MP_CHECK(mp_diag_poll(new_diag(&D, "5.2.0.0")) == 1 && files() == 1);
    rd(FILES[0]);
    unsigned lines = 0;
    for (long i = 0; i + 6 <= RBN; i++)
        lines += memcmp(RB + i, "\"line ", 6) == 0;
    MP_CHECK(lines == MP_DIAG_MOD_LOG_LINES);
    MP_CHECK(has("\"mod_log\":[\"line 71\",\"line 72\",") && has(",\"line 120\"],\"game_log\":[]"));
}

static void scrub_removes_home_paths_ips_code_steam_ids_but_keeps_the_version(void)
{
    static const char *const bad[] = { NET192 ".1.20", "sesam-7", "my-host.example", STEAM "8012345678", NET10 "0.0.5", "AppData\\\\x and C" };
    fresh_d();
    control("{\"mode\":\"join\",\"ip\":\"my-host.example\",\"join_code\":\"sesam-7\"}");
    b_to(BIG);
    bs("control -> join " NET192 ".1.20:7777 (seq 1)\n");
    bs("load C:\\Users\\Someone\\AppData\\x and C:\\Users\\Jane Doe\\y and " HOME "someone/y and /Users/someone/z and " HOME "max muster/q\n");
    bs("code sesam-7 host my-host.example id " STEAM "8012345678\n");
    modlog(BIG, BN);
    mod_report(1, "frame", "in C:\\\\Users\\\\Someone\\\\x " NET10 "0.0.5", "");
    MP_CHECK(mp_diag_poll(new_diag(&D, "5.2.0.1")) == 1 && files() == 1);
    rd(FILES[0]);
    for (unsigned i = 0; i < 6; i++)
        MP_CHECK(!has(bad[i]));
    MP_CHECK(has("x.x.x.x") && has("\"relay\":\"5.2.0.1\"") && has("load ~\\\\AppData\\\\x and ~\\\\y and ~/y and ~/z and ~/q"));
}

static void a_steam_id_in_a_game_log_line_or_glued_to_a_word_is_scrubbed(void)
{
    static const char *const ids[] = { STEAM "8012345678", STEAM "8087654321", STEAM "8011112222" };
    fresh_d();
    puts_(GAMELOG, "[00] start\n");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    mp_diag_poll(r);
    b_to(BIG);
    bs("[22 | 6:00am] ERROR user " STEAM "8012345678 left\n[22 | 6:01am] WARN id_" STEAM "8087654321x and steam=" STEAM "8011112222\n");
    append_game(BIG, BN);
    NOW += 10000;
    MP_CHECK(mp_diag_poll(r) == 2 && files() == 2);
    for (unsigned f = 0; f < NFILES; f++) {
        rd(FILES[f]);
        for (unsigned i = 0; i < 3; i++)
            MP_CHECK(!has(ids[i]));
        MP_CHECK(has("steamid"));
    }
}

static void two_mod_reports_in_one_file_are_both_saved_and_an_old_single_object_still_works(void)
{
    fresh_d();
    control("{\"mode\":\"host\"}");
    out_file("[{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"one frame 400 ms\"},{\"v\":1,\"seq\":2,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"mod error in lab: boom\"}]", 5000);
    mp_diag *r = new_diag(&D, "5.2.0.0");
    MP_CHECK(mp_diag_poll(r) == 2 && files() == 2);
    MP_CHECK(any_file_ends("-host-hitch.json") && any_file_ends("-host-mod_error.json"));
    MP_CHECK(!t_exists(OUTP));   /* taken: a restart does not report them again */
    mod_report(3, "frame", "frame avg 24 ms", "");
    MP_CHECK(mp_diag_poll(r) == 1);
}

static void a_list_that_was_not_deleted_in_time_is_not_reported_twice(void)
{
    fresh_d();
    control("{\"mode\":\"host\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    out_file("[{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"a\"}]", 5000);
    MP_CHECK(mp_diag_poll(r) == 1);
    /* the mod rewrote the file with the old report and a new one between the read and the delete */
    out_file("[{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"a\"},{\"v\":1,\"seq\":2,\"up_s\":9,\"kind\":\"frame\",\"sum\":\"b\"}]", 4000);
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 2);
}

static void a_same_seq_after_a_game_restart_is_a_new_report(void)
{
    fresh_d();
    control("{\"mode\":\"host\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    out_file("{\"v\":1,\"run\":100,\"seq\":1,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"a\"}", 5000);
    MP_CHECK(mp_diag_poll(r) == 1);
    NOW += 300000;   /* clears the per-kind rate gate */
    out_file("{\"v\":1,\"run\":200,\"seq\":1,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"a\"}", 5000);
    MP_CHECK(mp_diag_poll(r) == 1);
}

static void game_log_error_and_warn_lines_trigger_once_and_startup_lines_never(void)
{
    static const char more[] = "[00] ERROR startup again\n[22 | 6:00am] INFO fine\n[EC | 6:01am] WARN odd thing\n";
    static const char again[] = "[22 | 6:05am] WARN odd thing\n", boom[] = "[22 | 6:06am] ERROR boom\n";
    fresh_d();
    puts_(GAMELOG, "[00] ERROR early startup\n");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    MP_CHECK(mp_diag_poll(r) == 0);   /* the first look starts at the end */
    append_game(more, sizeof more - 1);
    NOW += 10000;
    MP_CHECK(mp_diag_poll(r) == 1);
    MP_CHECK(files() == 1 && ends(FILES[0], "-host-game_warn.json"));
    append_game(again, sizeof again - 1);   /* same text: once */
    NOW += 180000;
    MP_CHECK(mp_diag_poll(r) == 0);
    append_game(boom, sizeof boom - 1);
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 2 && any_file_ends("-host-game_error.json"));
}

static void a_restarted_game_log_is_read_from_the_start_without_startup_triggers(void)
{
    fresh_d();
    b_to(BIG);
    br("[22 | 6:00am] INFO padding padding\n", 50);
    put(GAMELOG, BIG, BN);
    mp_diag *r = new_diag(&D, "5.2.0.0");
    mp_diag_poll(r);
    puts_(GAMELOG, "[00] ERROR start\n[01 | 6:00am] WARN new run\n");
    NOW += 10000;
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 1 && ends(FILES[0], "-host-game_warn.json"));
}

static void one_per_kind_per_two_minutes_and_ten_per_hour(void)
{
    static const char *const kinds[] = { "frame", "tick", "hitch", "mod_error" };
    fresh_d();
    mp_diag *r = new_diag(&D, "5.2.0.0");
    FRAME(1);
    MP_CHECK(mp_diag_poll(r) == 1);
    NOW += 30000;
    FRAME(2);
    MP_CHECK(mp_diag_poll(r) == 0);
    mod_report(3, "tick", "frame avg 24 ms", "");
    MP_CHECK(mp_diag_poll(r) == 1);
    int saved = 2;
    for (int i = 0; i < 12; i++) {
        NOW += 126000;
        mod_report(10 + i, kinds[i % 4], "frame avg 24 ms", "");
        saved += mp_diag_poll(r);
        if (NOW - RP_T0 < 59 * 60000ull)
            MP_CHECK(saved <= (int)MP_DIAG_MAX_PER_HOUR);
    }
    MP_CHECK(saved == (int)MP_DIAG_MAX_PER_HOUR && saved < 14);   /* 12 more fit two minutes apart, the hour allows ten */
}

static void switch_off_saves_nothing_and_a_missing_key_counts_as_on(void)
{
    fresh_d();
    control("{\"mode\":\"host\",\"diag\":false}");
    FRAME(1);
    MP_CHECK(mp_diag_poll(new_diag(&D, "5.2.0.0")) == 0 && files() == 0);
    control("{\"mode\":\"host\"}");
    FRAME(2);
    MP_CHECK(mp_diag_poll(new_diag(&D, "5.2.0.0")) == 1);
}

static void switching_reports_off_drops_what_is_queued_and_sends_nothing_more(void)
{
    fresh_d();
    control("{\"mode\":\"join\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    FRAME(1);
    MP_CHECK(mp_diag_poll(r) == 1);
    control("{\"mode\":\"join\",\"diag\":false}");
    mp_diag_poll(r);
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
    control("{\"mode\":\"join\"}");
    mp_diag_poll(r);
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));   /* the dropped report does not come back */
}

static void reports_queued_for_one_host_never_go_to_another(void)
{
    fresh_d();
    control("{\"mode\":\"join\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    mp_diag_session(r, "host-a");
    FRAME(1);
    mp_diag_poll(r);
    mp_diag_session(r, "host-a");   /* a reconnect to the same host keeps them */
    mp_diag_session(r, "host-b");
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
    NOW += 300000;
    FRAME(2);
    MP_CHECK(mp_diag_poll(r) == 1);
    mp_diag_session(r, "host-b");
    MP_CHECK(mp_diag_try_send(r, s_ok, NULL));
}

static void only_the_joiner_queues_and_sends_at_most_four_with_ten_seconds_between(void)
{
    static const char *const kinds[] = { "frame", "tick", "hitch", "mod_error", "game_error" };
    fresh_d();
    control("{\"mode\":\"host\"}");
    mp_diag *host = new_diag(&D2, "5.2.0.0");
    FRAME(1);
    MP_CHECK(mp_diag_poll(host) == 1);
    MP_CHECK(!mp_diag_try_send(host, s_ok, NULL));

    control("{\"mode\":\"join\"}");
    mp_diag *r = new_diag(&D, "5.2.0.0");
    for (int i = 0; i < 5; i++) {
        mod_report(10 + i, kinds[i], "frame avg 24 ms", "");
        MP_CHECK(mp_diag_poll(r) == 1);
    }
    NSENT = 0;
    MP_CHECK(mp_diag_try_send(r, s_ok, NULL));
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
    for (int i = 0; i < 3; i++) {
        NOW += 11000;
        MP_CHECK(mp_diag_try_send(r, s_ok, NULL));
    }
    NOW += 11000;
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));   /* 5 queued, the oldest dropped, 4 sent */
    MP_CHECK(NSENT == 4);
    mp_packet p;
    MP_CHECK(mp_codec_decode(SENT[0], SENTN[0], &p) == MP_OK && p.kind == MP_PKT_DIAG);
    MP_CHECK(in(p.data, p.len, "\"role\":\"joiner\"") && in(p.data, p.len, "\"kind\":\"tick\""));
    MP_CHECK(mp_codec_decode(SENT[3], SENTN[3], &p) == MP_OK && in(p.data, p.len, "\"kind\":\"game_error\""));
}

static void a_failing_send_keeps_the_report_and_is_logged_once_per_minute(void)
{
    fresh_d();
    control("{\"mode\":\"join\"}");
    mp_diag *r = new_diag(&D, "");
    FRAME(1);
    mp_diag_poll(r);
    MP_CHECK(!mp_diag_try_send(r, s_boom, NULL));
    NOW += 20000;
    MP_CHECK(!mp_diag_try_send(r, s_boom, NULL));
    MP_CHECK(log_lines_with("[DIAG] Sending a diag report failed") == 1);
    MP_CHECK(!mp_diag_try_send(r, s_no, NULL));
    MP_CHECK(mp_diag_try_send(r, s_ok, NULL));
}

/* ---- added ---- */

static uint8_t SA[MP_DIAG_SCRATCH], SB[MP_DIAG_SCRATCH];

static int scrub_is(const char *text, const char *want, const char *ip, const char *code)
{
    int n = mp_diag_scrub(SA, SB, sizeof SA, (const uint8_t *)text, strlen(text), USER, ip, code);
    return n == (int)strlen(want) && memcmp(SA, want, (size_t)n) == 0;
}

static void the_key_and_the_salt_of_the_host_save_are_removed(void)
{
    MP_CHECK(scrub_is("key s:" HEX32 " salt " HEX32 ".", "key <key> salt <salt>.", NULL, NULL));
    MP_CHECK(scrub_is("s:" HEX32 "ab,[\"s:" HEX32 "\"]", "<key>,[\"<key>\"]", NULL, NULL));           /* a longer run goes whole */
    /* the install key "c:" plus 16 hex characters goes like the relay's (S49); a run of 16 or more after "s:" or "c:" goes whole */
    MP_CHECK(scrub_is("x" HEX32 "x " HEX32 "0 c:0123456789abcdef s:0123", "x<salt>x <salt> <key> s:0123", NULL, NULL));
    MP_CHECK(scrub_is("figure c:0123456789ABCDEF12, s:0123456789abcdef. c:0123456789abcde", "figure <key>, <key>. c:0123456789abcde", NULL, NULL));
    MP_CHECK(scrub_is("ticks:639000000000000000 npc:0123456789abcdef", "ticks:639000000000000000 npc:0123456789abcdef", NULL, NULL));   /* a word start, as in the relay */
    /* a key that only stands at a word start once the name or the code before it is gone */
    MP_CHECK(scrub_is(USER "s:0123456789abcdef sesam-7c:0123456789abcdef", "<user><key> <code><key>", NULL, "sesam-7"));
    MP_CHECK(scrub_is("s:" HEX32 "/" HOME "a b/c", "<key>/~/c", NULL, NULL));
    /* SEC-18 (fuzz_diag): keys glued to each other; each one stands at a word start once the one before is gone */
    MP_CHECK(scrub_is("c:0123456789abcdef012s:0123456789abcdef012345s:0123456789abcdef0123456789\"]}", "<key><key><key>\"]}", NULL, NULL));
    {   /* the same before a cut (mp_dg_secrets): a key left standing could be cut below 16 hex and then pass the scrub */
        uint8_t g[] = "c:0123456789abcdef012s:0123456789abcdef012345s:0123456789abcdef0123456789\"]}";
        size_t m = mp_dg_secrets(g, sizeof g - 1);
        MP_CHECK(m == 18 && memcmp(g, "<key><key><key>\"]}", m) == 0);
    }
    /* nothing of it survives a report, in the sum, deeper down or in a log line */
    fresh_d();
    control("{\"mode\":\"join\"}");
    static const char ml[] = "figure s:" HEX32 " loaded, salt " HEX32 "\n", gl[] = "[22 | 6:00am] ERROR key s:" HEX32 "\n";
    modlog(ml, sizeof ml - 1);
    puts_(GAMELOG, "[00] start\n");
    mp_diag *r = new_diag(&D, "1.0.0");
    mp_diag_poll(r);
    append_game(gl, sizeof gl - 1);
    mod_report(1, "mod_error", "peer s:" HEX32, ",\"deep\":[{\"salt\":\"" HEX32 "\"}]");
    MP_CHECK(mp_diag_poll(r) == 2 && files() == 2);
    for (unsigned f = 0; f < NFILES; f++) {
        rd(FILES[f]);
        MP_CHECK(!has("0123456789abcdef") && has("\\u003Ckey\\u003E"));
    }
    NSENT = 0;
    MP_CHECK(mp_diag_try_send(r, s_ok, NULL) && !in(SENT[0], SENTN[0], "0123456789abcdef"));
}

/* under Wine and Proton the game names the Linux home with a drive and backslashes, and the user there is not the Linux one */
static void a_home_path_with_backslashes_is_removed(void)
{
    MP_CHECK(scrub_is("open Z:" WHOME "max\\.local\\share\\x failed", "open Z:~\\.local\\share\\x failed", NULL, NULL));
    MP_CHECK(scrub_is("Z:\\" WHOME "\\max mu\\\\x \"z:" WHOME "max\"", "Z:\\~\\\\x \"z:~\"", NULL, NULL));   /* doubled, a space in the name */
    MP_CHECK(scrub_is("/ho" "me\\max/x \\HOME/max/x " WHOME "\" a\\homework\\x", "~/x ~/x " WHOME "\" a\\homework\\x", NULL, NULL));
}

static void a_string_that_outgrows_the_scratch_is_replaced_whole(void)
{
    b_to(BIG);
    br("zed qux", 6000);   /* 42000 bytes, "<user>" for each would still fit; with the name in upper case too */
    BIG[BN] = 0;
    MP_CHECK(mp_diag_scrub(SA, SB, sizeof SA, (const uint8_t *)BIG, BN, USER, NULL, NULL) == 36000 && memcmp(SA, "<user><user>", 12) == 0);
    b_to(BIG);
    br("xyz", 16000);      /* 48000 bytes would become 96000 */
    MP_CHECK(mp_diag_scrub(SA, SB, sizeof SA, (const uint8_t *)BIG, BN, "xyz", NULL, NULL) == MP_E_FULL && memcmp(SA, "<scrubbed>", 10) == 0);
}

static void a_leftover_of_an_earlier_run_is_not_news_and_the_tick_looks_every_three_seconds(void)
{
    fresh_d();
    out_file("{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"old\"}", 11 * 60000);
    mp_diag *r = new_diag(&D, "1.0.0");
    MP_CHECK(mp_diag_poll(r) == 0 && files() == 0 && t_exists(OUTP));
    FRAME(2);
    mp_diag_tick(r);
    MP_CHECK(files() == 1);
    NOW += 2000;
    FRAME(3);
    mp_diag_tick(r);   /* 2 s after the last look: no look */
    MP_CHECK(files() == 1 && t_exists(OUTP));
    NOW += 1000;
    mp_diag_tick(r);
    MP_CHECK(files() == 1 && !t_exists(OUTP));   /* looked and taken, but frame had its report a moment ago */
}

static void the_kind_env_is_kept_for_a_partner_and_refused_from_the_mod(void)
{
    static const char env[] = "{\"v\":1,\"kind\":\"env\",\"sum\":\"sac=0 av=defender build=26100\",\"sac\":\"0\",\"av\":\"defender\",\"build\":\"26100\"}";
    char name[MP_REPORT_NAME_MAX];
    fresh_d();
    ENV = renv();
    MP_CHECK(save_partner(env, sizeof env - 1, name) == MP_OK && ends(name, "-joiner-env.json"));
    MP_CHECK(log_lines_with("[DIAG] partner report env: sac=0 av=defender build=26100") == 1);
    mod_report(1, "env", "made up", "");
    MP_CHECK(mp_diag_poll(new_diag(&D, "1.0.0")) == 1 && files() == 2 && ends(FILES[0], "-host-other.json"));
    rd(FILES[0]);
    MP_CHECK(has("\"kind\":\"other\"") && !has("\"env\""));
}

static void a_control_that_is_no_json_counts_as_host_and_on_and_logs_name_no_folder(void)
{
    fresh_d();
    control("not json");
    FRAME(1);
    mp_diag *r = new_diag(&D, "1.0.0");
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 1 && ends(FILES[0], "-host-frame.json"));
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
    MP_CHECK(NLOGS >= 1);
    for (unsigned i = 0; i < NLOGS; i++)
        MP_CHECK(!t_strstr(LOGS[i], ROOT) && !t_strstr(LOGS[i], "/"));
    MP_CHECK(mp_diag_init(r, NULL) == MP_E_ARG && mp_diag_poll(NULL) == 0);
}

/* ---- review: the control comes from the session, not from a file (with the memory channel there is no mp_control.json) ---- */

static void nothing_is_reported_before_the_first_control_and_a_control_file_counts_for_nothing(void)
{
    fresh_d();
    puts_(CTLP, "{\"mode\":\"join\",\"diag\":true}");   /* left behind by a relay of an earlier version */
    mp_diag *r = bare_diag(&D, "1.0.0");
    FRAME(1);
    MP_CHECK(mp_diag_poll(r) == 0 && files() == 0 && t_exists(OUTP));   /* not even taken: the switch is not known yet */
    control("{\"mode\":\"host\",\"diag\":false}");
    MP_CHECK(mp_diag_poll(r) == 0 && files() == 0);                     /* off, although the file says on */
    control("{\"mode\":\"host\"}");
    FRAME(2);
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 1 && ends(FILES[0], "-host-frame.json"));   /* host, although the file says join */
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
    /* a control too long to hold its names counts as none: nothing is reported with names nobody can remove */
    b_to(BIG);
    bs("{\"mode\":\"host\",\"ip\":\"");
    br("h", MP_DIAG_CONTROL_MAX);
    bs("\"}");
    control_n(BIG, BN);
    NOW += 300000;
    FRAME(3);
    MP_CHECK(mp_diag_poll(r) == 0 && files() == 1 && t_exists(OUTP));
    mp_diag_control(NULL, (const uint8_t *)"{}", 2);
    mp_diag_control(r, NULL, 0);
    MP_CHECK(mp_diag_poll(r) == 0);
}

static void switching_off_over_the_channel_drops_the_queue_at_once(void)
{
    fresh_d();
    control("{\"mode\":\"join\"}");
    mp_diag *r = new_diag(&D, "1.0.0");
    FRAME(1);
    MP_CHECK(mp_diag_poll(r) == 1);
    control("{\"mode\":\"join\",\"diag\":false}");
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));   /* no poll in between */
    control("{\"mode\":\"join\"}");
    MP_CHECK(!mp_diag_try_send(r, s_ok, NULL));
}

/* ---- review: gaps of the key and salt rule ---- */

static void a_key_or_salt_on_the_cut_of_a_log_line_leaves_no_part_behind(void)
{
    fresh_d();
    control("{\"mode\":\"join\"}");
    b_to(BIG);
    br("m", 380);
    bs(" s:" HEX32 " tail\n");            /* the cut at 400 characters falls into the key */
    br("n", 390);
    bs(" " HEX32 " tail\n");              /* and into the salt */
    modlog(BIG, BN);
    puts_(GAMELOG, "[00] start\n");
    mp_diag *r = new_diag(&D, "1.0.0");
    mp_diag_poll(r);
    b_to(BIG);
    bs("[22 | 6:00am] ERROR ");
    br("g", 365);
    bs(" s:" HEX32 " tail\n");
    append_game(BIG, BN);
    MP_CHECK(mp_diag_poll(r) == 1 && files() == 1);
    rd(FILES[0]);
    MP_CHECK(!has("0123456") && !has("s:0") && has("mmmm \\u003Ckey\\u003E tail\"") && has("nnnn \\u003Csalt\\u003E") && has("gggg \\u003Ckey\\u003E tail\""));
    NSENT = 0;
    MP_CHECK(mp_diag_try_send(r, s_ok, NULL) && !in(SENT[0], SENTN[0], "0123456"));
}

static void a_secret_in_a_longer_hex_run_or_a_property_name_and_a_steam_id_as_a_number_are_removed(void)
{
    /* the salt glued to a word that ends in hex letters, one character more, and the whole HMAC */
    MP_CHECK(scrub_is("seed" HEX32 " v2" HEX32 " " HEX32 "a " HEX32 HEX32 ".", "s<salt> v<salt> <salt> <salt>.", NULL, NULL));
    MP_CHECK(scrub_is("id " STEAM2 "0123456789 and " STEAM2 "01234567890", "id <steamid> and " STEAM2 "01234567890", NULL, NULL));
    fresh_d();
    mod_report(1, "mod_error", "seed" HEX32 " id " STEAM2 "0123456789",
               ",\"players\":{\"s:" HEX32 "\":{\"" HEX32 "\":1}},\"id\":" STEAM "8012345678,\"ids\":[" STEAM2 "0123456789,7]");
    MP_CHECK(mp_diag_poll(new_diag(&D, "1.0.0")) == 1 && files() == 1);
    rd(FILES[0]);
    MP_CHECK(!has("0123456789abcdef") && !has(STEAM "8012345678") && !has(STEAM2 "0123456789"));
    MP_CHECK(has("\"players\":{\"\\u003Ckey\\u003E\":{\"\\u003Csalt\\u003E\":1}},\"id\":\"\\u003Csteamid\\u003E\",\"ids\":[\"\\u003Csteamid\\u003E\",7]"));
}

/* ---- the relay's bytes ---- */

static char line[GOLDEN_LINE];
static uint8_t ga[70000], gb[70000];

static const struct { const char *name; uint64_t v; } LIMITS[] = {
    { "SnapshotRequestMinInterval", MP_SNAPSHOT_REQUEST_MIN_MS }, { "CrashSendMinInterval", MP_CRASH_SEND_MIN_MS },
    { "CrashReceiveMinInterval", MP_CRASH_RECEIVE_MIN_MS }, { "DiagKindMinInterval", MP_DIAG_KIND_MIN_MS },
    { "DiagSendMinInterval", MP_DIAG_SEND_MIN_MS }, { "DiagReceiveMinInterval", MP_DIAG_RECEIVE_MIN_MS },
    { "SnapshotChunkBytes", MP_SNAPSHOT_CHUNK_BYTES }, { "MaxSnapshotChunkBytes", MP_MAX_SNAPSHOT_CHUNK_BYTES },
    { "MaxSnapshotFileBytes", MP_MAX_SNAPSHOT_FILE_BYTES }, { "MaxCrashPartBytes", MP_MAX_CRASH_PART_BYTES },
    { "CrashLogTailLines", MP_CRASH_LOG_TAIL_LINES }, { "MaxKeptCrashReports", MP_MAX_KEPT_CRASH_REPORTS },
    { "MaxDiagReportBytes", MP_MAX_DIAG_REPORT_BYTES }, { "MaxDiagModBytes", MP_MAX_DIAG_MOD_BYTES },
    { "DiagModLogLines", MP_DIAG_MOD_LOG_LINES }, { "DiagGameLogLines", MP_DIAG_GAME_LOG_LINES }, { "DiagLineChars", MP_DIAG_LINE_CHARS },
    { "MaxKeptDiagReports", MP_MAX_KEPT_DIAG_REPORTS }, { "DiagMaxPerHour", MP_DIAG_MAX_PER_HOUR },
    { "DiagMaxGamePerHour", MP_DIAG_MAX_GAME_PER_HOUR }, { "DiagMaxQueued", MP_DIAG_MAX_QUEUED },
};

/* @USER@ and @USERUP@ of a scrub template become the user of these tests */
static size_t put_user(uint8_t *p, size_t n)
{
    static const struct { const char *token, *name; } t[] = { { "@USERUP@", "ZED QUX" }, { "@USER@", USER } };
    for (unsigned k = 0; k < 2; k++) {
        size_t tl = strlen(t[k].token), nl = strlen(t[k].name);
        for (size_t i = 0; i + tl <= n; i++)
            if (memcmp(p + i, t[k].token, tl) == 0) {
                memmove(p + i + nl, p + i + tl, n - i - tl);
                memcpy(p + i, t[k].name, nl);
                n = n - tl + nl;
            }
    }
    return n;
}

/* the steps of DiagGolden.Report; the number of reports saved */
static int run_report(const char *ctl, size_t ctln, const char *out, size_t outn, const void *mlog, size_t mlogn, int has_mlog,
                      const char *game0, size_t game0n, const char *game1, size_t game1n)
{
    if (ctl)
        control_n(ctl, ctln);
    if (has_mlog)
        modlog(mlog, mlogn);
    mp_diag *r = new_diag(&D, "1.0.0");
    if (game0) {
        put(GAMELOG, game0, game0n);
        MP_CHECK(mp_diag_poll(r) == 0);
    }
    if (game1)
        append_game(game1, game1n);
    if (out) {
        put(OUTP, out, outn);
        set_mtime(OUTP, NOW - 5000);
    }
    return mp_diag_poll(r);
}

static void golden_begin(char **w)
{
    fresh_d();
    NOW = strtoull(w[2], NULL, 10);
    OFF_MIN = atoi(w[3]);
}

static void golden_report(char **w, int nw)
{
    static uint8_t part[5][40000];
    int len[5];
    golden_begin(w);
    for (int i = 0; i < 5; i++)
        len[i] = strcmp(w[4 + i], "null") == 0 ? -1 : golden_hex(w[4 + i], part[i], sizeof part[i]);
#define PART(i) (len[i] < 0 ? NULL : (const char *)part[i]), (size_t)(len[i] < 0 ? 0 : len[i])
    int saved = run_report(PART(0), PART(1), part[2], (size_t)(len[2] < 0 ? 0 : len[2]), len[2] >= 0, PART(3), PART(4));
#undef PART
    files();
    if (strcmp(w[9], "throws") == 0) {
        /* the relay throws on a key twice. Here: the top-level one drops the report, the nested one is kept as it is. */
        int deep = strcmp(w[1], "dupdeep") == 0;
        MP_CHECK(saved == deep && NFILES == (unsigned)deep);
        if (deep && NFILES == 1)
            MP_CHECK(rd(FILES[0]) > 0 && has("{\"kind\":\"frame\",\"a\":{\"x\":1,\"x\":2},\"mod_log\":[]"));
        return;
    }
    mp_test_checks++;
    if (saved != atoi(w[9]) || NFILES != (unsigned)atoi(w[10]) || nw != 11 + 2 * (int)NFILES) {
        mp_test_failed++;
        fprintf(stderr, "report %s: saved %d, %u files, C# has %s and %s\n", w[1], saved, NFILES, w[9], w[10]);
        return;
    }
    for (unsigned f = 0; f < NFILES; f++) {
        int n = golden_hex(w[11 + 2 * f], ga, sizeof ga - 1);
        ga[n > 0 ? n : 0] = 0;
        int m = golden_hex(w[12 + 2 * f], gb, sizeof gb);
        rd(FILES[f]);
        mp_test_checks++;
        if (strcmp((const char *)ga, FILES[f]) != 0 || m != (int)RBN || memcmp(gb, RB, (size_t)RBN) != 0) {
            mp_test_failed++;
            fprintf(stderr, "report %s: %s differs from C# (%ld bytes, C# %d)\n%.*s\n", w[1], FILES[f], RBN, m, (int)(RBN > 1500 ? 1500 : RBN), (const char *)RB);
        }
    }
}

/* the inputs of the big cases are built here by the recipe of DiagGolden.cs; C# gives length and SHA-256 of the report */
static void golden_reportbig(char **w)
{
    int has_mlog = 0;
    const char *game0 = NULL;
    golden_begin(w);
    b_to(OUTJ);
    if (strcmp(w[1], "huge") == 0) {
        bs("{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"frame avg 24 ms\",\"mod\":\"5.2.0\",\"pf\":[");
        for (int i = 0; i < 12; i++) {
            bs(i ? ",{\"ms\":1,\"x\":{\"a\":[1,2,3],\"pad\":\"" : "{\"ms\":1,\"x\":{\"a\":[1,2,3],\"pad\":\"");
            br("p", 2000);
            bs("\"}}");
        }
        bs("]}");
        size_t outn = BN;
        b_to(BIG);
        for (int i = 0; i < 200; i++) {
            br("\xc3\xbc", 2000);
            bs("\n");
        }
        has_mlog = 1;
        game0 = "[00] start\n";
        size_t mn = BN;
        BN = outn;
        MP_CHECK(run_report(NULL, 0, OUTJ, outn, BIG, mn, 1, game0, strlen(game0), NULL, 0) == atoi(w[4]));
    } else {
        if (strcmp(w[1], "hugepf") == 0 || strcmp(w[1], "pfhalf") == 0) {
            int half = w[1][0] == 'p';
            bs(half ? "{\"v\":1,\"seq\":1,\"kind\":\"tick\",\"sum\":\"s\",\"pf\":[" : "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"frame avg 24 ms\",\"mod\":\"5.2.0\",\"pf\":[");
            for (int i = 0; i < (half ? 12 : 15); i++) {
                bs(i ? ",{\"i\":" : "{\"i\":");
                bi(i);
                bs(",\"pad\":\"");
                br(half ? "\xc3\xbc" : "p", half ? 1200 : 2000);
                bs("\"}");
            }
            bs("]}");
        } else if (strcmp(w[1], "hugesum") == 0 || strcmp(w[1], "lastresort") == 0) {
            int last = w[1][0] == 'l';
            bs(last ? "{\"v\":1,\"seq\":1,\"kind\":\"hitch\",\"sum\":\"" : "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"");
            br(last ? "<" : "\xc3\xa9", 199);
            bs("\xf0\x9f\x98\x80");
            br(last ? "<" : "z", last ? 30000 : 31000);
            bs("\",\"mod\":\"5.2.0\"}");
        } else if (strcmp(w[1], "lastnum") == 0) {
            bs("{\"kind\":\"tick\",\"sum\":12.50,\"pad\":\"");
            br("<", 30000);
            bs("\"}");
        } else {
            MP_CHECK(!"a reportbig case this test has no recipe for");
            return;
        }
        MP_CHECK(run_report(NULL, 0, OUTJ, BN, NULL, 0, 0, NULL, 0, NULL, 0) == atoi(w[4]));
    }
    (void)has_mlog;
    MP_CHECK(files() == (unsigned)atoi(w[5]) && NFILES == 1);
    if (NFILES != 1)
        return;
    uint8_t sum[MP_SHA256_BYTES];
    int n = golden_hex(w[6], ga, sizeof ga - 1);
    ga[n > 0 ? n : 0] = 0;
    rd(FILES[0]);
    mp_sha256(sum, RB, (size_t)RBN);
    mp_test_checks++;
    if (strcmp((const char *)ga, FILES[0]) != 0 || RBN != atoi(w[7]) || RBN > (long)MP_MAX_DIAG_REPORT_BYTES || golden_hex(w[8], gb, sizeof gb) != MP_SHA256_BYTES ||
        memcmp(gb, sum, sizeof sum) != 0) {
        mp_test_failed++;
        fprintf(stderr, "reportbig %s: %s has %ld bytes, C# %s with %s; start and end:\n%.300s\n...%s\n", w[1], FILES[0], RBN, (const char *)ga, w[7], (const char *)RB,
                RBN > 300 ? (const char *)RB + RBN - 300 : "");
    }
}

static void golden_partner(char **w, int nw)
{
    char name[MP_REPORT_NAME_MAX];
    fresh_d();
    ENV = renv();
    OFF_MIN = 0;
    NOW = RP_T0 + 3907000;   /* 21:05:07, the local time DiagGolden.cs passes */
    int n = golden_hex(w[1], ga, sizeof ga);
    int r = save_partner((const char *)ga, (size_t)n, name);
    if (nw == 4 && strcmp(w[3], "null") == 0) {   /* dropped with one log line */
        n = golden_hex(w[2], ga, sizeof ga - 1);
        ga[n > 0 ? n : 0] = 0;
        MP_CHECK(r == MP_E_FORMAT && files() == 0 && NLOGS == 1 && strcmp(LOGS[0], (const char *)ga) == 0);
        return;
    }
    if (nw == 4) {   /* the relay throws on a top-level key twice; here the report is dropped */
        MP_CHECK(strcmp(w[3], "throws") == 0 && r == MP_E_FORMAT && files() == 0);
        return;
    }
    n = golden_hex(w[2], ga, sizeof ga - 1);
    ga[n > 0 ? n : 0] = 0;
    MP_CHECK(r == MP_OK && files() == 1 && NLOGS == 1 && strcmp(LOGS[0], (const char *)ga) == 0);
    n = golden_hex(w[3], ga, sizeof ga - 1);
    ga[n > 0 ? n : 0] = 0;
    int m = golden_hex(w[4], gb, sizeof gb);
    RBN = get(P(REPORTS, name), RB, sizeof RB);
    mp_test_checks++;
    if (strcmp(name, (const char *)ga) != 0 || m != (int)RBN || memcmp(gb, RB, (size_t)(RBN > 0 ? RBN : 0)) != 0) {
        mp_test_failed++;
        fprintf(stderr, "partner: %s differs from C# (%ld bytes, C# %d)\n%.*s\n", name, RBN, m, (int)(RBN > 1500 ? 1500 : RBN > 0 ? RBN : 0), (const char *)RB);
    }
}

static void test_diag_golden(void)
{
    FILE *f = golden_open();
    unsigned limits = 0, scrubs = 0, partners = 0, reports = 0, bigs = 0;
    char *w[24];
    while (f && fgets(line, sizeof line, f)) {
        int nw = golden_words(line, w, 24);
        if (nw == 3 && strcmp(w[0], "limit") == 0) {
            unsigned i = 0;
            while (i < sizeof LIMITS / sizeof LIMITS[0] && strcmp(LIMITS[i].name, w[1]) != 0)
                i++;
            mp_test_checks++;
            if (i == sizeof LIMITS / sizeof LIMITS[0] || LIMITS[i].v != strtoull(w[2], NULL, 10)) {
                mp_test_failed++;
                fprintf(stderr, "limit %s: mp_limits.h does not have the relay's %s\n", w[1], w[2]);
            }
            limits++;
        } else if (nw == 4 && strcmp(w[0], "scrub") == 0) {
            int lits = atoi(w[1]), n = golden_hex(w[2], ga, 30000), m = golden_hex(w[3], gb, sizeof gb);
            n = (int)put_user(ga, (size_t)(n > 0 ? n : 0));
            int k = mp_diag_scrub(SA, SB, sizeof SA, ga, (size_t)n, USER, lits ? "my-host.example" : NULL, lits ? "sesam-7" : NULL);
            mp_test_checks++;
            if (k != m || memcmp(SA, gb, (size_t)(m > 0 ? m : 0)) != 0) {
                mp_test_failed++;
                fprintf(stderr, "scrub line %u differs from C#:\n in  %.*s\n C   %.*s\n C#  %.*s\n", scrubs, n, (const char *)ga, k > 0 ? k : 0, (const char *)SA, m, (const char *)gb);
            }
            scrubs++;
        } else if (nw >= 3 && strcmp(w[0], "partner") == 0) {
            golden_partner(w, nw);
            partners++;
        } else if (nw >= 10 && strcmp(w[0], "report") == 0) {
            golden_report(w, nw);
            reports++;
        } else if (nw == 9 && strcmp(w[0], "reportbig") == 0) {
            golden_reportbig(w);
            bigs++;
        }
    }
    if (f)
        fclose(f);
    MP_CHECK(limits == sizeof LIMITS / sizeof LIMITS[0] && scrubs == 56 && partners == 22 && reports == 18 && bigs == 6);
    printf("diag.txt: %u limit, %u scrub, %u partner, %u report and %u reportbig lines checked against C#\n", limits, scrubs, partners, reports, bigs);
}

int main(void)
{
    round_trip_keeps_the_json_and_empty_and_oversized_are_refused();
    crash_defaults_of_the_intake_stay_and_diag_options_apply();
    store_names_come_from_time_role_and_allowed_kind_only();
    partner_report_is_saved_as_joiner_and_logged_once_without_control_chars();
    partner_report_that_is_not_a_json_object_is_dropped();
    partner_reports_never_push_out_own_ones();
    a_mod_report_is_taken_once_per_seq_and_saved_locally();
    a_file_touched_a_second_ago_waits_and_one_over_32_kb_or_not_an_object_is_ignored();
    report_carries_the_last_50_mod_log_lines();
    scrub_removes_home_paths_ips_code_steam_ids_but_keeps_the_version();
    a_steam_id_in_a_game_log_line_or_glued_to_a_word_is_scrubbed();
    two_mod_reports_in_one_file_are_both_saved_and_an_old_single_object_still_works();
    a_list_that_was_not_deleted_in_time_is_not_reported_twice();
    a_same_seq_after_a_game_restart_is_a_new_report();
    game_log_error_and_warn_lines_trigger_once_and_startup_lines_never();
    a_restarted_game_log_is_read_from_the_start_without_startup_triggers();
    one_per_kind_per_two_minutes_and_ten_per_hour();
    switch_off_saves_nothing_and_a_missing_key_counts_as_on();
    switching_reports_off_drops_what_is_queued_and_sends_nothing_more();
    reports_queued_for_one_host_never_go_to_another();
    only_the_joiner_queues_and_sends_at_most_four_with_ten_seconds_between();
    a_failing_send_keeps_the_report_and_is_logged_once_per_minute();
    the_key_and_the_salt_of_the_host_save_are_removed();
    a_home_path_with_backslashes_is_removed();
    a_string_that_outgrows_the_scratch_is_replaced_whole();
    a_leftover_of_an_earlier_run_is_not_news_and_the_tick_looks_every_three_seconds();
    the_kind_env_is_kept_for_a_partner_and_refused_from_the_mod();
    a_control_that_is_no_json_counts_as_host_and_on_and_logs_name_no_folder();
    nothing_is_reported_before_the_first_control_and_a_control_file_counts_for_nothing();
    switching_off_over_the_channel_drops_the_queue_at_once();
    a_key_or_salt_on_the_cut_of_a_log_line_leaves_no_part_behind();
    a_secret_in_a_longer_hex_run_or_a_property_name_and_a_steam_id_as_a_number_are_removed();
    test_diag_golden();
    printf("%u reports searched for a home path, a Steam id, a key and a salt\n", REPORTS_SEARCHED);
    if (ROOT[0])
        (void)plat_fs_remove_tree(ROOT);
    return mp_test_done("test_diag");
}
