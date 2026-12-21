/* Diag reports of the net part (plan S13, packet kind 5): port of Diag/DiagReporter.cs and DiagReportStore.cs. Picks up the mod's
 * diag_out.json (written when it saw a slow frame, a slow tick or an error) and new ERROR/WARN lines of the game's log.txt,
 * adds the mod log tail and versions, removes private data, caps the size, saves the report in
 * diag_reports/<yyyyMMdd-HHmmss>-<role>-<kind>.json and (joiner only) queues it for the host. The host stores what the joiner
 * sends. Switched off by "diag": false in the mod's control. Same files, same rates and the same bytes as the relay
 * (tests/golden/diag.txt comes from the relay itself); tools/diag-summary.sh reads the reports unchanged.
 *
 * The control (switch, role, ip, join code) is never read from mp_control.json: with the memory channel that file does not
 * exist, and one left by a relay would be stale. The session hands every control message of the channel to mp_diag_control;
 * until the first one came nothing is polled. For S17: call mp_diag_session at every connect, take a partner's packet only as
 * host and behind mp_intake_accept, and wipe mp_diag when the net part stops (it holds the join code, like mp_auto).
 *
 * What is removed (mp_diag_scrub): a key "s:" or "c:" at a word start plus 16 or more hex characters (the relay since S49:
 * exactly 16 or 32 lower-case ones) and any other run of 32 or more hex characters (the salt, the HMAC the key is cut from;
 * docs/PLAN-HOSTSAVE.md section 3, the relay does not know it); then, as the relay does: the user name, home paths (also
 * with a space in the user name; and, which the relay does not know, the Linux home as Wine and Proton write it,
 * "Z:\home\<name>", where the OS user is not the Linux one), IPv4 addresses, Steam ids (7656119 or 7656120 plus ten digits;
 * the relay only knows 7656119), the ip and the join code of the control. Key and salt go from a log before its
 * lines are cut and from property names; a Steam id that is a JSON number becomes the string "<steamid>". Where the relay's
 * bytes and "nothing private in a report" (plan I8) disagree, I8 wins.
 *
 * Where this is stricter than the relay (the mod's own output never hits these): a report with invalid UTF-8, a lone surrogate,
 * a top-level key twice or more than 256 top-level keys is dropped (the relay turns bad UTF-8 into U+FFFD and throws on the
 * double key); a nested object with a key twice is kept as it is (the relay throws). A string that outgrows MP_DIAG_SCRATCH
 * while it is cleaned becomes "<scrubbed>".
 * shortcut: the word test of the patterns knows ASCII and the letters listed in diag.c (Latin, Greek, Cyrillic, kana, CJK,
 * Hangul), not all of Unicode; anything else counts as "no letter", which removes more, never less. Digits and white space are
 * the ASCII ones, and a user name, host name, code or path prefix in other letter case is only found when its letters are
 * ASCII. Upgrade when a report shows a miss.
 * shortcut: a game log line is looked at up to MP_DIAG_LINE_RAW bytes (ERROR/WARN further right is not seen), the mod log
 * tail is read once per poll, a sum that is an object or a list is empty in the last-resort report (the relay prints it).
 *
 * The kind "env" (the laptop state the joiner's relay reports since S55) is known to the store, so a partner's env report
 * keeps its name; a report of the mod that calls itself "env" becomes "other", as in the relay. Making that report here (the
 * probe for Smart App Control, antivirus and Windows build) is not part of this file yet.
 *
 * README rules: no malloc (mp_diag is about 800 KiB, the owner allocates it once, never on a stack), no recursion (JSON is
 * walked with a depth counter, at most MP_DIAG_JSON_DEPTH), bounded loops, mp_err.h codes. One thread calls everything, the
 * net thread: a poll reads at most MP_DIAG_GAME_READ bytes of log.txt, MP_MAX_CRASH_PART_BYTES of the mod log and
 * MP_MAX_DIAG_MOD_BYTES of diag_out.json, and the owner calls mp_diag_tick at most once per loop round. Logs never hold a
 * path, a name or an address. Not wired into the session yet (S17). */
#ifndef MP_DIAG_H
#define MP_DIAG_H
#include "crash.h"

#define MP_DIAG_DIR         "diag_reports"
#define MP_DIAG_HOST        "host"
#define MP_DIAG_JOINER      "joiner"
#define MP_DIAG_POLL_MS     3000u
#define MP_DIAG_SETTLE_MS   1000u
#define MP_DIAG_STALE_MS    600000u             /* a diag_out.json older than this at the first look is a leftover, not news */
#define MP_DIAG_GAME_READ   (256u * 1024u)      /* DiagReporter.MaxGameLogRead */
#define MP_DIAG_JSON_DEPTH  16u                 /* JsonDocumentOptions.MaxDepth of the relay */
#define MP_DIAG_LINE_RAW    2048u               /* bytes of a log line that are looked at */
#define MP_DIAG_LINE_FIXED  (3u * MP_DIAG_LINE_RAW + 8u)
#define MP_DIAG_LINE_BYTES  (6u * MP_DIAG_LINE_CHARS + 8u)   /* a stored game log line: 400 UTF-16 units are at most 1200 bytes, "<user>" for three doubles them */
#define MP_DIAG_SCRATCH     (48u * 1024u)       /* a string being cleaned; one that outgrows it becomes "<scrubbed>" */
#define MP_DIAG_CONTROL_MAX 4096u               /* the mod's control; a bigger one counts as none (nothing is polled) */
#define MP_DIAG_SEEN_LINES  512u
#define MP_DIAG_TAKEN       256u
#define MP_DIAG_MOD_REPORTS 8u                  /* the last reports of one diag_out.json that are taken */
#define MP_DIAG_KINDS       10u                 /* frame hitch tick mod_error game_error game_warn long_frame relay_state env other */

typedef struct mp_diag_env {
    mp_report_env r;
    const char *version;     /* what the report calls "relay": the version of the net part */
    const char *user;        /* the OS user name, removed wherever it shows up; NULL or shorter than 3: none */
} mp_diag_env;

typedef struct mp_diag_line { uint32_t off, len; } mp_diag_line;

typedef struct mp_diag {
    mp_diag_env env;
    char mp_dir[MP_REPORT_DIR_MAX + 1], data_dir[MP_REPORT_DIR_MAX + 1], version[64], user[128];
    int known, on, joiner, has_sent, has_poll, has_session;   /* known: a control came (mp_diag_control) */
    int64_t handled_out;                         /* ticks of the diag_out.json taken last, -1: not looked yet */
    int64_t log_off;                             /* how far log.txt was read, -1: not looked yet */
    uint64_t last_sent, last_poll;
    mp_gate send_err, kind_gate[MP_DIAG_KINDS];
    struct { uint64_t at; int game; } times[MP_DIAG_MAX_PER_HOUR + MP_DIAG_MAX_GAME_PER_HOUR];
    unsigned ntimes, nseen, ntaken, game_head, game_count, qhead, qcount, nmod, nsynth;
    int mod_read;                                /* the mod log tail of this poll is in tail */
    uint8_t session[32];
    uint64_t seen[MP_DIAG_SEEN_LINES], taken[MP_DIAG_TAKEN + MP_DIAG_MOD_REPORTS];
    mp_diag_line modl[MP_DIAG_MOD_LOG_LINES];    /* the mod log lines of this poll, in tail */
    uint16_t game_len[MP_DIAG_GAME_LOG_LINES];
    uint8_t game[MP_DIAG_GAME_LOG_LINES][MP_DIAG_LINE_BYTES];
    uint32_t qlen[MP_DIAG_MAX_QUEUED];
    uint8_t q[MP_DIAG_MAX_QUEUED][1u + MP_MAX_DIAG_REPORT_BYTES];   /* queued reports as packets */
    uint8_t out[MP_MAX_DIAG_REPORT_BYTES];
    uint8_t mod[MP_MAX_DIAG_MOD_BYTES + 8u];     /* diag_out.json, wrapped for the check */
    uint8_t synth[2][4096];                      /* the reports made of game log lines */
    uint32_t synth_len[2];
    char ip[MP_DIAG_CONTROL_MAX], code[MP_DIAG_CONTROL_MAX];   /* the literals of the last control */
    uint8_t ln[MP_DIAG_LINE_FIXED], sa[MP_DIAG_SCRATCH], sb[MP_DIAG_SCRATCH], sc[MP_DIAG_SCRATCH];
    uint8_t tail[MP_DIAG_GAME_READ];             /* log.txt of this poll, then the mod log tail */
} mp_diag;

int  mp_diag_init(mp_diag *d, const mp_diag_env *env);   /* MP_OK, MP_E_ARG, MP_E_LIMIT */
/* The mod's control as the channel hands it out (chan.h recv, MP_CH_CONTROL; the text of mp_control.json): "diag": false
 * switches off and empties the queue at once, "mode": "join" makes this side the joiner, "ip" and "join_code" are removed from
 * every report. Call it with every control message. NULL, empty or longer than MP_DIAG_CONTROL_MAX: unknown again. */
void mp_diag_control(mp_diag *d, const uint8_t *json, size_t n);
/* DiagReporter.PollAsync, one look at diag_out.json and log.txt: the number of reports saved. */
int  mp_diag_poll(mp_diag *d);
void mp_diag_tick(mp_diag *d);                            /* a poll every MP_DIAG_POLL_MS */
/* BeginSession: reports queued for one host never go to another. target names the host (address or id); only its hash is kept. */
void mp_diag_session(mp_diag *d, const char *target);
/* TrySendPending: hands the oldest queued report to send, at most one per 10 s. send returns MP_OK (sent), MP_E_AGAIN (no
 * partner now, kept, quiet) or another error (kept, logged once a minute). 1 when it went out. */
int  mp_diag_try_send(mp_diag *d, int (*send)(void *ctx, const uint8_t *pkt, size_t len), void *ctx);

/* DiagReportStore.Save: <yyyyMMdd-HHmmss>-<role>-<kind>[-n].json; kind off the list is "other"; the newest
 * MP_MAX_KEPT_DIAG_REPORTS of that role stay. name (MP_REPORT_NAME_MAX) gets the file name. */
int  mp_diag_save(const mp_report_env *env, const char *role, const char *kind, const uint8_t *json, size_t len, uint64_t wall_ms,
                  char *name);
/* DiagReportStore.SavePartner: a packet of kind 5, saved as role "joiner" if it is a JSON object. Nothing in it is interpreted
 * beyond kind and sum. work is scratch of at least MP_DIAG_PARTNER_WORK bytes (the owner's, not a stack): the relay writes every
 * string anew, and one byte "<" becomes six, "\u003C". MP_OK, MP_E_FORMAT (dropped, one log line), MP_E_ARG, MP_E_IO. */
#define MP_DIAG_PARTNER_WORK (6u * MP_MAX_DIAG_REPORT_BYTES + 1024u)
int  mp_diag_save_partner(const mp_report_env *env, const mp_packet *pkt, uint64_t wall_ms, uint8_t *work, size_t work_len, char *name);

/* DiagReporter.Scrub plus the key and salt rules, on valid UTF-8. ip and code: the literals of mp_control.json, both NULL for
 * the pass without literals. tmp is scratch of the same size as dst. Length of the result in dst, or MP_E_FULL when a step did
 * not fit (dst then holds "<scrubbed>"). */
int  mp_diag_scrub(uint8_t *dst, uint8_t *tmp, size_t cap, const uint8_t *src, size_t n, const char *user, const char *ip, const char *code);

#endif
