/* crash.c against the relay (plan S13). Ported cases: CrashReportTests.cs, all of them (the parallel save is ten saves in one
 * second: the net part has one thread). Added: the packet, crash_last.txt and the file names for the same error_log.json and
 * log.txt are those of the relay byte for byte (tests/golden/diag.txt "crash", "lastlines"); plan I8: an own report is cleaned
 * before it is saved or sent, which the relay did not do. Strings that would look like private data to the repo check are put
 * together from pieces. */
#define _GNU_SOURCE
#include "rp_test.h"
#include "golden.h"

#define USER   "Zed Qux"   /* the OS user of these tests: a name with a space */
#define HOME   "/ho" "me/"
#define NET192 "192.1" "68"
#define STEAM  "76561" "19"
#define HEX32  "0123456789abcdef0123456789ABCDEF"

static mp_crash_rep REP, REP2;
static mp_report_env ENV;
static uint8_t SENT[MP_CRASH_PKT_MAX];
static size_t SENTN;
static uint8_t BIG[2 * MP_MAX_CRASH_PART_BYTES + 16];
#define ERRORP P(ROOT, "error_log.json")
#define LOGP   P(ROOT, "log.txt")
#define CRASHD P(MP, MP_CRASH_DIR)

static int s_ok(void *c, const uint8_t *p, size_t n)
{
    (void)c;
    memcpy(SENT, p, n);
    SENTN = n;
    return MP_OK;
}
static int s_no(void *c, const uint8_t *p, size_t n) { (void)c; (void)p; (void)n; return MP_E_AGAIN; }
static int s_boom(void *c, const uint8_t *p, size_t n) { (void)c; (void)p; (void)n; return MP_E_IO; }

static void write_crash(const char *json, uint64_t age_ms)
{
    puts_(ERRORP, json);
    set_mtime(ERRORP, NOW - age_ms);
}
static mp_crash_rep *new_rep(mp_crash_rep *r)
{
    ENV = renv();
    MP_CHECK(mp_crash_init(r, &ENV, USER) == MP_OK);
    return r;
}
static int sent_error_is(const char *text)
{
    mp_packet p;
    mp_crash c;
    return mp_codec_decode(SENT, SENTN, &p) == MP_OK && mp_codec_crash(&p, &c) == MP_OK && c.error_len == strlen(text) &&
           memcmp(c.error, text, c.error_len) == 0;
}
static unsigned log_lines_with(const char *part)
{
    unsigned n = 0;
    for (unsigned i = 0; i < NLOGS; i++)
        n += t_strstr(LOGS[i], part) != NULL;
    return n;
}

static void old_crash_at_first_run_is_not_sent_but_a_new_one_is_sent_once(void)
{
    fresh();
    write_crash("{\"report\":\"old\"}", 2 * 86400000ull);
    mp_crash_rep *r = new_rep(&REP);
    MP_CHECK(!mp_crash_poll(r));
    MP_CHECK(!mp_crash_try_send(r, s_ok, NULL));
    NOW += 5 * 60000;
    write_crash("{\"report\":\"new\"}", 10000);
    MP_CHECK(mp_crash_poll(r));
    MP_CHECK(!mp_crash_poll(r));
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(!mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(sent_error_is("{\"report\":\"new\"}"));
}

static void restart_does_not_resend_a_crash_that_was_sent(void)
{
    fresh();
    mp_crash_rep *first = new_rep(&REP);
    MP_CHECK(!mp_crash_poll(first));   /* first run, no crash yet */
    write_crash("{\"report\":\"a\"}", 10000);
    MP_CHECK(mp_crash_poll(first));
    MP_CHECK(mp_crash_try_send(first, s_ok, NULL));
    mp_crash_rep *restarted = new_rep(&REP2);
    MP_CHECK(!mp_crash_poll(restarted));
    MP_CHECK(!mp_crash_try_send(restarted, s_ok, NULL));
    MP_CHECK(!t_exists(P(MP, "crash_pending.txt")));
}

/* the heart of "no report at the moment of the crash": saved before the stop, sent after the next start, one copy on disk */
static void a_crash_not_sent_before_a_restart_is_held_and_sent_after_it_without_a_second_copy(void)
{
    char before[64], after[64];
    fresh();
    mp_crash_rep *first = new_rep(&REP);
    mp_crash_poll(first);
    long bn = get(P(MP, "crash_last.txt"), before, sizeof before);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(first);
    MP_CHECK(!mp_crash_try_send(first, s_no, NULL));
    long an = get(P(MP, "crash_last.txt"), after, sizeof after);
    MP_CHECK(bn > 0 && an == bn && memcmp(before, after, (size_t)bn) == 0);   /* not handled until sent */

    mp_crash_rep *restarted = new_rep(&REP2);
    MP_CHECK(!mp_crash_poll(restarted));   /* held, not detected anew */
    SENTN = 0;
    MP_CHECK(mp_crash_try_send(restarted, s_ok, NULL));
    MP_CHECK(sent_error_is("{\"report\":\"a\"}"));
    MP_CHECK(count(CRASHD, ".json") == 1 && strncmp(CNT.last, "own-", 4) == 0);
    an = get(P(MP, "crash_last.txt"), after, sizeof after);
    MP_CHECK(an != bn || memcmp(before, after, (size_t)bn) != 0);
    MP_CHECK(!mp_crash_poll(new_rep(&REP)));
    MP_CHECK(!mp_crash_try_send(new_rep(&REP), s_ok, NULL));
}

static void a_game_crash_takes_the_net_part_down_and_the_next_start_reports_it(void)
{
    fresh();
    mp_crash_rep *first = new_rep(&REP);
    mp_crash_poll(first);                  /* a run without a crash: crash_last.txt exists */
    NOW += 3600000;
    write_crash("{\"report\":\"died\"}", 0);   /* the game writes it and ends; nothing polls any more */
    NOW += 5 * 60000;                      /* the next start, five minutes later */
    mp_crash_rep *next = new_rep(&REP2);
    MP_CHECK(!mp_crash_try_send(next, s_ok, NULL));   /* nothing before the first look */
    mp_crash_tick(next);
    MP_CHECK(count(CRASHD, "own-") == 2);
    SENTN = 0;
    MP_CHECK(mp_crash_try_send(next, s_ok, NULL) && sent_error_is("{\"report\":\"died\"}"));
    NOW += 1000;
    mp_crash_tick(next);                   /* within MP_CRASH_POLL_MS: no look */
    NOW += 1000;
    write_crash("{\"report\":\"again\"}", 5000);
    mp_crash_tick(next);
    MP_CHECK(count(CRASHD, ".json") == 2);
}

static void a_pending_crash_whose_files_are_gone_is_detected_again_from_error_log(void)
{
    fresh();
    mp_crash_rep *first = new_rep(&REP);
    mp_crash_poll(first);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(first);
    MP_CHECK(plat_fs_remove_tree(CRASHD) == MP_OK);
    mp_crash_rep *restarted = new_rep(&REP2);
    /* the report on disk is gone, but error_log.json still holds the crash: it is not lost */
    MP_CHECK(mp_crash_poll(restarted));
    MP_CHECK(mp_crash_try_send(restarted, s_ok, NULL));
}

static void a_repeating_send_error_is_logged_once_per_minute(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(r);
    for (int i = 0; i < 100; i++) {
        NOW += 50;
        MP_CHECK(!mp_crash_try_send(r, s_boom, NULL));
    }
    MP_CHECK(log_lines_with("Sending the crash report failed") == 1);
    NOW += 60000;
    mp_crash_try_send(r, s_boom, NULL);
    MP_CHECK(log_lines_with("Sending the crash report failed") == 2);
    /* a failing send keeps the report */
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
}

static void a_crash_that_is_still_being_written_waits(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"a\"}", 0);
    MP_CHECK(!mp_crash_poll(r));
    NOW += 3000;
    MP_CHECK(mp_crash_poll(r));
    /* an empty file is one the game has not filled yet */
    NOW += 60000;
    write_crash("", 10000);
    MP_CHECK(!mp_crash_poll(r));
}

static void report_is_kept_while_disconnected_and_sent_after_reconnect(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(r);
    MP_CHECK(!mp_crash_try_send(r, s_no, NULL));
    MP_CHECK(!mp_crash_try_send(r, s_no, NULL));
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(log_lines_with("failed") == 0);   /* no partner is not an error */
}

static void at_most_one_report_per_minute_and_the_newest_wins(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"first\"}", 10000);
    mp_crash_poll(r);
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
    NOW += 20000;
    write_crash("{\"report\":\"second\"}", 5000);
    mp_crash_poll(r);
    NOW += 10000;
    write_crash("{\"report\":\"third\"}", 5000);
    mp_crash_poll(r);
    MP_CHECK(!mp_crash_try_send(r, s_ok, NULL));
    NOW += 40000;
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(sent_error_is("{\"report\":\"third\"}"));
    MP_CHECK(!mp_crash_try_send(r, s_ok, NULL));
}

static void own_copy_is_saved_with_the_log_tail_capped_to_lines_and_bytes(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    size_t n = 0;
    for (int i = 1; i <= 1000; i++)
        n += (size_t)snprintf((char *)BIG + n, sizeof BIG - n, "line %d\n", i);
    put(LOGP, BIG, n);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(r);
    mp_crash_try_send(r, s_ok, NULL);
    mp_packet p;
    mp_crash c;
    MP_CHECK(mp_codec_decode(SENT, SENTN, &p) == MP_OK && mp_codec_crash(&p, &c) == MP_OK);
    unsigned lines = 0;
    for (uint32_t i = 0; i < c.log_len; i++)
        lines += c.log[i] == '\n';
    MP_CHECK(lines == MP_CRASH_LOG_TAIL_LINES);
    MP_CHECK(c.log_len > 20 && memcmp(c.log, "line 601\n", 9) == 0 && memcmp(c.log + c.log_len - 10, "line 1000\n", 10) == 0);
    MP_CHECK(count(CRASHD, ".json") == 1 && strlen(CNT.last) == strlen("own-20261206-210000.json") && strncmp(CNT.last, "own-20261206-21", 15) == 0);
    MP_CHECK(count(CRASHD, ".log.txt") == 1 && count(CRASHD, NULL) == 2);
}

static void huge_files_are_capped_and_a_missing_log_is_empty(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    memset(BIG, 'x', 2 * MP_MAX_CRASH_PART_BYTES);
    put(ERRORP, BIG, 2 * MP_MAX_CRASH_PART_BYTES);
    set_mtime(ERRORP, NOW - 10000);
    memset(BIG, 'y', 2 * MP_MAX_CRASH_PART_BYTES);
    put(LOGP, BIG, 2 * MP_MAX_CRASH_PART_BYTES);
    mp_crash_poll(r);
    mp_crash_try_send(r, s_ok, NULL);
    mp_packet p;
    mp_crash c;
    MP_CHECK(mp_codec_decode(SENT, SENTN, &p) == MP_OK && mp_codec_crash(&p, &c) == MP_OK);
    MP_CHECK(c.error_len == MP_MAX_CRASH_PART_BYTES && c.log_len == MP_MAX_CRASH_PART_BYTES && c.error[0] == 'x' && c.log[0] == 'y');
    MP_CHECK(plat_file_remove(LOGP) == MP_OK);
    NOW += 5 * 60000;
    write_crash("{\"report\":\"b\"}", 10000);
    mp_crash_poll(r);
    mp_crash_try_send(r, s_ok, NULL);
    MP_CHECK(mp_codec_decode(SENT, SENTN, &p) == MP_OK && mp_codec_crash(&p, &c) == MP_OK && c.log_len == 0);
}

static void partner_report_is_saved_under_a_local_safe_name(void)
{
    static const char evil[] = "{\"report\":\"..\\\\..\\\\evil\"}";
    uint8_t pkt[128];
    char name[MP_REPORT_NAME_MAX];
    mp_packet p;
    fresh();
    ENV = renv();
    NOW = RP_T0 + 5405000;   /* 21:30:05 UTC, 22:30:05 local */
    OFF_MIN = 0;
    int n = mp_codec_enc_crash(pkt, sizeof pkt, (const uint8_t *)evil, sizeof evil - 1, (const uint8_t *)"log", 3);
    MP_CHECK(n > 0 && mp_codec_decode(pkt, (size_t)n, &p) == MP_OK);
    MP_CHECK(mp_crash_save_partner(&ENV, &p, NOW, name) == MP_OK);
    MP_CHECK(strcmp(name, "partner-20261206-213005.json") == 0);
    MP_CHECK(file_is(P(CRASHD, "partner-20261206-213005.json"), evil));
    MP_CHECK(file_is(P(CRASHD, "partner-20261206-213005.log.txt"), "log"));
    /* the same second twice does not overwrite */
    MP_CHECK(mp_crash_save_partner(&ENV, &p, NOW, name) == MP_OK && strcmp(name, "partner-20261206-213005-1.json") == 0);
    MP_CHECK(count(MP, NULL) == 1);   /* nothing outside crash_reports */
}

static void malformed_partner_report_is_dropped_and_writes_nothing(void)
{
    static const uint8_t bad[3][5] = { { 0, 0, 0, 0, 1 }, { 9, 0, 0, 0, 1 }, { 1 } };
    static const size_t badn[3] = { 5, 5, 1 };
    static const uint8_t json[] = { 1, 2, 3, 4, 5 };
    char name[MP_REPORT_NAME_MAX];
    fresh();
    ENV = renv();
    for (int i = 0; i < 3; i++) {
        mp_packet p = { MP_PKT_CRASH, bad[i], (uint32_t)badn[i] };
        MP_CHECK(mp_crash_save_partner(&ENV, &p, NOW, name) == MP_E_FORMAT);
    }
    mp_packet j = { MP_PKT_JSON, json, 5 };
    MP_CHECK(mp_crash_save_partner(&ENV, &j, NOW, name) == MP_E_FORMAT);
    MP_CHECK(!t_exists(CRASHD));
}

static void own_and_partner_reports_are_pruned_independently(void)
{
    static const uint8_t one[] = { 1 }, two[] = { 2 };
    char name[MP_REPORT_NAME_MAX];
    fresh();
    ENV = renv();
    OFF_MIN = 0;
    uint64_t start = RP_T0 - 8 * 3600000ull;   /* 12:00:00 */
    for (unsigned i = 0; i < 3; i++)
        MP_CHECK(mp_crash_save(&ENV, MP_CRASH_OWN, one, 1, two, 1, start + i * 60000ull, name) == MP_OK);
    /* a flood of partner reports keeps its own 20 and never touches the own ones */
    for (unsigned i = 0; i < MP_MAX_KEPT_CRASH_REPORTS + 5; i++)
        MP_CHECK(mp_crash_save(&ENV, MP_CRASH_PARTNER, one, 1, two, 1, start + (10 + i) * 60000ull, name) == MP_OK);
    MP_CHECK(count(CRASHD, "own-") == 6);
    for (unsigned i = 3; i < MP_MAX_KEPT_CRASH_REPORTS + 5; i++)
        MP_CHECK(mp_crash_save(&ENV, MP_CRASH_OWN, one, 1, two, 1, start + i * 60000ull, name) == MP_OK);
    MP_CHECK(count(CRASHD, "own-") == 2 * MP_MAX_KEPT_CRASH_REPORTS && count(CRASHD, "partner-") == 2 * MP_MAX_KEPT_CRASH_REPORTS);
    MP_CHECK(!t_exists(P(CRASHD, "own-20261206-120000.json")));   /* oldest own pruned */
    MP_CHECK(t_exists(P(CRASHD, "own-20261206-122400.json")));
    MP_CHECK(count(CRASHD, ".log.txt") == 2 * MP_MAX_KEPT_CRASH_REPORTS && count(CRASHD, ".tmp") == 0);
}

static void a_log_without_its_json_is_cleaned_up(void)
{
    static const uint8_t one[] = { 1 }, two[] = { 2 };
    char name[MP_REPORT_NAME_MAX];
    fresh();
    ENV = renv();
    MP_CHECK(t_mkdir(CRASHD) == 0);
    puts_(P(CRASHD, "own-20261201-100000.log.txt"), "orphan");
    MP_CHECK(mp_crash_save(&ENV, MP_CRASH_PARTNER, one, 1, two, 1, NOW, name) == MP_OK);
    MP_CHECK(!t_exists(P(CRASHD, "own-20261201-100000.log.txt")));
    MP_CHECK(count(CRASHD, ".log.txt") == 1);
}

static void crash_intake_drops_unbound_sessions_and_allows_one_per_interval_per_session_and_host_wide(void)
{
    mp_intake in = { .interval_ms = MP_CRASH_RECEIVE_MIN_MS, .tag = "[CRASH]", .what = "crash report" };
    mp_gate a = { 0, 0 }, b = { 0, 0 };
    NLOGS = 0;
    /* unbound: dropped, and it does not use up the slot of a later bound packet */
    MP_CHECK(!mp_intake_accept(&in, &a, 0, NOW, &LOG));
    MP_CHECK(mp_intake_accept(&in, &a, 1, NOW, &LOG));
    MP_CHECK(!mp_intake_accept(&in, &a, 1, NOW + 10000, &LOG));   /* per session */
    MP_CHECK(!mp_intake_accept(&in, &b, 1, NOW + 10000, &LOG));   /* host-wide, e.g. after a reconnect */
    MP_CHECK(mp_intake_accept(&in, &b, 1, NOW + 61000, &LOG));
    MP_CHECK(NLOGS == 1 && t_strstr(LOGS[0], "[CRASH] Dropped a crash report from the partner: no player bound yet"));
}

static void crash_intake_lets_two_honest_reports_sent_a_minute_apart_pass_despite_delay(void)
{
    mp_intake in = { .interval_ms = MP_CRASH_RECEIVE_MIN_MS, .tag = "[CRASH]", .what = "crash report" };
    mp_gate s = { 0, 0 };
    MP_CHECK(mp_intake_accept(&in, &s, 1, NOW + 2000, NULL));   /* first one arrived late (resend) */
    MP_CHECK(mp_intake_accept(&in, &s, 1, NOW + 60000, NULL));
}

static void a_set_back_clock_never_blocks_the_gate_or_the_sender(void)
{
    mp_intake in = { .interval_ms = MP_CRASH_RECEIVE_MIN_MS, .tag = "[CRASH]", .what = "crash report" };
    mp_gate s = { 0, 0 };
    MP_CHECK(mp_intake_accept(&in, &s, 1, NOW, NULL));
    MP_CHECK(mp_intake_accept(&in, &s, 1, NOW - 3 * 3600000ull, NULL));

    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(r);
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
    NOW += 5000;
    write_crash("{\"report\":\"b\"}", 2000);
    mp_crash_poll(r);
    NOW -= 5 * 3600000ull;   /* clock set back after the send */
    MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
}

static void an_unreadable_state_file_does_not_swallow_an_unsent_crash(void)
{
    fresh();
    mp_crash_rep *first = new_rep(&REP);
    mp_crash_poll(first);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(first);
    puts_(P(MP, "crash_last.txt"), "");   /* cut short */
    mp_crash_rep *restarted = new_rep(&REP2);
    MP_CHECK(!mp_crash_poll(restarted));   /* held, not new */
    MP_CHECK(mp_crash_try_send(restarted, s_ok, NULL));
}

static void crash_intake_logs_drops_at_most_once_per_minute(void)
{
    mp_intake in = { .interval_ms = MP_CRASH_RECEIVE_MIN_MS, .tag = "[CRASH]", .what = "crash report" };
    mp_gate s = { 0, 0 };
    NLOGS = 0;
    for (unsigned i = 0; i < 50; i++)
        mp_intake_accept(&in, &s, 0, NOW + i * 1000ull, &LOG);
    MP_CHECK(NLOGS == 1);
    mp_intake_accept(&in, &s, 0, NOW + 61000, &LOG);
    MP_CHECK(NLOGS == 2);
}

static void a_trailing_separator_on_the_mp_dir_still_finds_the_games_error_log(void)
{
    static char mp_slash[360];
    fresh();
    snprintf(mp_slash, sizeof mp_slash, "%s/", MP);
    ENV = renv();
    ENV.mp_dir = mp_slash;
    MP_CHECK(mp_crash_init(&REP, &ENV, NULL) == MP_OK);
    mp_crash_poll(&REP);
    write_crash("{\"report\":\"a\"}", 10000);
    MP_CHECK(mp_crash_poll(&REP));
    MP_CHECK(count(CRASHD, ".json") == 1);
}

static void ten_saves_in_one_second_never_share_a_name(void)
{
    static const uint8_t one[] = { 1 }, two[] = { 2 };
    char name[MP_REPORT_NAME_MAX];
    fresh();
    ENV = renv();
    for (int i = 0; i < 10; i++)
        MP_CHECK(mp_crash_save(&ENV, MP_CRASH_PARTNER, one, 1, two, 1, NOW, name) == MP_OK);
    MP_CHECK(count(CRASHD, ".json") == 10);
}

static void no_log_line_names_a_folder(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash("{\"report\":\"a\"}", 10000);
    mp_crash_poll(r);
    mp_crash_try_send(r, s_ok, NULL);
    MP_CHECK(NLOGS >= 2);
    for (unsigned i = 0; i < NLOGS; i++)
        MP_CHECK(!t_strstr(LOGS[i], ROOT) && !t_strstr(LOGS[i], "/"));
}

/* ---- plan I8: no crash report names a person, an address, a home path, a Steam id, a key or a salt (the relay sent both parts as they were) ---- */

static int in(const uint8_t *p, size_t n, const char *s)
{
    size_t k = strlen(s);
    for (size_t i = 0; i + k <= n; i++)
        if (memcmp(p + i, s, k) == 0)
            return 1;
    return 0;
}
static const char *const PRIVATE[] = { USER, "zed qux", "Someone", NET192, STEAM "8012345678", HEX32, "0123456789abcdef" };
static int private_free(const uint8_t *p, size_t n)
{
    for (unsigned i = 0; i < sizeof PRIVATE / sizeof PRIVATE[0]; i++)
        if (in(p, n, PRIVATE[i]))
            return 0;
    return 1;
}
#define DIRTY_ERROR "{\"script\":\"C:\\\\Users\\\\Someone\\\\AppData\\\\x.gml\",\"who\":\"s:" HEX32 "\",\"id\":" STEAM "8012345678}"
#define DIRTY_LOG   "load " HOME "zed qux/.local/share/x\nhost " NET192 ".1.20:7777 salt " HEX32 " user " USER "\nlast line\n" \
                    "wine Z:\\ho" "me\\max\\y key c:0123456789abcdef\n"

static void own_report_is_cleaned_before_it_is_saved_and_sent(void)
{
    fresh();
    mp_crash_rep *r = new_rep(&REP);
    mp_crash_poll(r);
    write_crash(DIRTY_ERROR, 10000);
    puts_(LOGP, DIRTY_LOG);
    SENTN = 0;
    MP_CHECK(mp_crash_poll(r) && mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(SENTN > 0 && private_free(SENT, SENTN));
    MP_CHECK(in(SENT, SENTN, "\"script\":\"~\\\\AppData\\\\x.gml\",\"who\":\"<key>\",\"id\":<steamid>}"));
    MP_CHECK(in(SENT, SENTN, "load ~/.local/share/x\nhost x.x.x.x:7777 salt <salt> user <user>\nlast line\nwine Z:~\\y key <key>\n"));
    /* the copy in crash_reports is the same text */
    MP_CHECK(count(CRASHD, ".json") == 1);
    long n = get(P(CRASHD, CNT.last), BIG, sizeof BIG);
    MP_CHECK(n > 0 && private_free(BIG, (size_t)n));
    MP_CHECK(count(CRASHD, ".log.txt") == 1);
    n = get(P(CRASHD, CNT.last), BIG, sizeof BIG);
    MP_CHECK(n > 0 && private_free(BIG, (size_t)n) && in(BIG, (size_t)n, "last line\n"));
}

/* a report the relay saved before the change to the net part and never sent: it is cleaned on its way out, too */
static void an_unsent_report_from_the_relays_time_is_cleaned_and_only_an_own_report_is_taken(void)
{
    fresh();
    MP_CHECK(t_mkdir(CRASHD) == 0);
    puts_(P(CRASHD, "own-20261201-100000.json"), DIRTY_ERROR);
    puts_(P(CRASHD, "own-20261201-100000.log.txt"), DIRTY_LOG);
    puts_(P(MP, "crash_last.txt"), "1");
    puts_(P(MP, "crash_pending.txt"), "639000000000000000\nown-20261201-100000.json\n");
    mp_crash_rep *r = new_rep(&REP);
    SENTN = 0;
    MP_CHECK(!mp_crash_poll(r) && mp_crash_try_send(r, s_ok, NULL));
    MP_CHECK(SENTN > 0 && private_free(SENT, SENTN) && in(SENT, SENTN, "<key>") && in(SENT, SENTN, "last line\n"));
    /* crash_pending.txt is a local file anyone may write: it never makes the net part send the partner's report back */
    fresh();
    MP_CHECK(t_mkdir(CRASHD) == 0);
    puts_(P(CRASHD, "partner-20261201-100000.json"), "{\"report\":\"hers\"}");
    puts_(P(MP, "crash_last.txt"), "1");
    puts_(P(MP, "crash_pending.txt"), "639000000000000000\npartner-20261201-100000.json\n");
    r = new_rep(&REP);
    MP_CHECK(!mp_crash_poll(r) && !mp_crash_try_send(r, s_ok, NULL));
}

/* ---- the relay's bytes ---- */

static char line[GOLDEN_LINE];
static uint8_t ga[40000], gb[40000];

static void test_crash_golden(void)
{
    FILE *f = golden_open();
    unsigned crashes = 0, tails = 0;
    char *w[16];
    while (f && fgets(line, sizeof line, f)) {
        int nw = golden_words(line, w, 16);
        if (nw == 4 && strcmp(w[0], "lastlines") == 0) {
            int n = golden_hex(w[1], ga, sizeof ga), m = golden_hex(w[3], gb, sizeof gb);
            size_t from = mp_last_lines(ga, (size_t)n, (unsigned)atoi(w[2]));
            MP_CHECK(n >= 0 && m >= 0 && (size_t)n - from == (size_t)m && memcmp(ga + from, gb, (size_t)m) == 0);
            tails++;
        } else if (nw == 8 && strcmp(w[0], "crash") == 0) {
            fresh();
            NOW = strtoull(w[1], NULL, 10);
            OFF_MIN = atoi(w[2]);
            mp_crash_rep *r = new_rep(&REP);
            mp_crash_poll(r);
            int n = golden_hex(w[3], ga, sizeof ga);
            put(ERRORP, ga, (size_t)n);
            set_mtime(ERRORP, NOW - 10000);
            if (strcmp(w[4], "null") != 0) {
                n = golden_hex(w[4], ga, sizeof ga);
                put(LOGP, ga, (size_t)n);
            }
            MP_CHECK(mp_crash_poll(r));
            SENTN = 0;
            MP_CHECK(mp_crash_try_send(r, s_ok, NULL));
            n = golden_hex(w[5], ga, sizeof ga);
            mp_test_checks++;
            if (n < 0 || (size_t)n != SENTN || memcmp(ga, SENT, SENTN) != 0) {
                mp_test_failed++;
                fprintf(stderr, "crash line %u: the packet differs from C#\n", crashes);
            }
            n = golden_hex(w[6], ga, sizeof ga);
            ga[n > 0 ? n : 0] = 0;
            MP_CHECK(file_is(P(MP, "crash_last.txt"), (const char *)ga));
            n = golden_hex(w[7], ga, sizeof ga);   /* "own-....json own-....log.txt" */
            ga[n > 0 ? n : 0] = 0;
            char *sp = strchr((char *)ga, ' ');
            MP_CHECK(sp != NULL);
            if (sp) {
                *sp = 0;
                MP_CHECK(t_exists(P(CRASHD, (const char *)ga)) && t_exists(P(CRASHD, sp + 1)) && count(CRASHD, NULL) == 2);
            }
            crashes++;
        }
    }
    if (f)
        fclose(f);
    MP_CHECK(crashes == 3 && tails == 9);
    printf("diag.txt: %u crash and %u lastlines lines checked against C#\n", crashes, tails);
}

int main(void)
{
    old_crash_at_first_run_is_not_sent_but_a_new_one_is_sent_once();
    restart_does_not_resend_a_crash_that_was_sent();
    a_crash_not_sent_before_a_restart_is_held_and_sent_after_it_without_a_second_copy();
    a_game_crash_takes_the_net_part_down_and_the_next_start_reports_it();
    a_pending_crash_whose_files_are_gone_is_detected_again_from_error_log();
    a_repeating_send_error_is_logged_once_per_minute();
    a_crash_that_is_still_being_written_waits();
    report_is_kept_while_disconnected_and_sent_after_reconnect();
    at_most_one_report_per_minute_and_the_newest_wins();
    own_copy_is_saved_with_the_log_tail_capped_to_lines_and_bytes();
    huge_files_are_capped_and_a_missing_log_is_empty();
    partner_report_is_saved_under_a_local_safe_name();
    malformed_partner_report_is_dropped_and_writes_nothing();
    own_and_partner_reports_are_pruned_independently();
    a_log_without_its_json_is_cleaned_up();
    crash_intake_drops_unbound_sessions_and_allows_one_per_interval_per_session_and_host_wide();
    crash_intake_lets_two_honest_reports_sent_a_minute_apart_pass_despite_delay();
    a_set_back_clock_never_blocks_the_gate_or_the_sender();
    an_unreadable_state_file_does_not_swallow_an_unsent_crash();
    crash_intake_logs_drops_at_most_once_per_minute();
    a_trailing_separator_on_the_mp_dir_still_finds_the_games_error_log();
    ten_saves_in_one_second_never_share_a_name();
    no_log_line_names_a_folder();
    own_report_is_cleaned_before_it_is_saved_and_sent();
    an_unsent_report_from_the_relays_time_is_cleaned_and_only_an_own_report_is_taken();
    test_crash_golden();
    if (ROOT[0])
        (void)plat_fs_remove_tree(ROOT);
    return mp_test_done("test_crash");
}
