/* Crash reports of the net part (plan S13, AP12): port of Crash/CrashReporter.cs, CrashReportStore.cs and IntervalGate.cs, same
 * files and same bytes. The game's error_log.json (next to the momi_mp folder) is polled by write time; a new crash is saved as
 * crash_reports/own-<yyyyMMdd-HHmmss>.json plus .log.txt (the last 400 lines of log.txt) and held until a session can send it,
 * at most one per minute, the newest wins. crash_last.txt holds the write time (.NET ticks) of the last crash that was sent,
 * crash_pending.txt an unsent one across restarts.
 *
 * Different from the relay, on purpose (plan I8): an own report is cleaned with mp_diag_scrub before it is saved or sent, so
 * no crash report names the user, a home path, an address, a Steam id, a key or the salt. A report without any of that has
 * the relay's bytes. The partner's host name and the join code are not known here and stay if the game logged them.
 *
 * In the process there is no report at the moment of the crash: the net part dies with the game. The same poll finds
 * error_log.json at the next start and the report goes out in the next session (plan docs/PLAN-V6-INPROCESS.md section 2).
 *
 * README rules: no malloc (mp_crash_rep is about 1.5 MiB, the owner allocates it once, never on a stack), no recursion, bounded
 * loops, mp_err.h codes. One thread calls everything (the net thread). Nothing of a partner's packet is interpreted, names are
 * made here. Logs never name a path above the momi_mp folder. Not wired into the session yet (S17). */
#ifndef MP_CRASH_H
#define MP_CRASH_H
#include "codec.h"
#include "mp_log.h"
#include "plat.h"

#define MP_CRASH_POLL_MS    2000u     /* plan section 2 (the relay looked every 3 s) */
#define MP_CRASH_SETTLE_MS  1000u     /* the game may still be writing: a file touched a moment ago is read on a later poll */
#define MP_CRASH_PKT_MAX    (1u + MP_CRASH_HEADER + 2u * MP_MAX_CRASH_PART_BYTES)
#define MP_REPORT_DIR_MAX   800u      /* longest mp_dir or data_dir; every name below them fits PLAT_PATH_MAX */
#define MP_REPORT_NAME_MAX  64u       /* a report file name with NUL */
#define MP_REPORT_SAVE_TRIES 1000u    /* reports of one second: -1 ... -999, then the save fails */
#define MP_CRASH_DIR        "crash_reports"
#define MP_CRASH_OWN        "own"
#define MP_CRASH_PARTNER    "partner"

/* Where the files are and what time it is; shared with diag.h. The three calls may be NULL (the real clock and file times). */
typedef struct mp_report_env {
    const char *mp_dir;          /* momi_mp: reports, state files, mp_control.json, diag_out.json */
    const char *data_dir;        /* the game's data folder above it: error_log.json, log.txt, mod_data/ */
    uint64_t (*wall_ms)(void *ctx);                                   /* NULL: plat_wall_ms */
    int (*local)(void *ctx, uint64_t wall_ms, plat_local *out);       /* NULL: plat_local_time */
    int (*stamp)(void *ctx, const char *path, plat_stamp *out);       /* NULL: plat_file_stamp */
    void *ctx;
    const mp_log *log;           /* may be NULL */
} mp_report_env;

/* IntervalGate: one call per interval. A clock set back counts as passed, not as a wait until it catches up. */
typedef struct mp_gate { uint64_t last; int has; } mp_gate;
int mp_gate_elapsed(uint64_t last, uint64_t now, uint64_t interval_ms);
int mp_gate_pass(mp_gate *g, uint64_t now, uint64_t interval_ms);

/* CrashIntake: packets only from a session that has bound a player, at most one per interval per session and for the whole
 * host; drops are logged once a minute, without naming the sender. Zero the struct, then set interval_ms, tag and what. */
typedef struct mp_intake {
    mp_gate host, drop_log;
    uint64_t interval_ms;        /* MP_CRASH_RECEIVE_MIN_MS or MP_DIAG_RECEIVE_MIN_MS */
    const char *tag, *what;      /* "[CRASH]", "crash report" */
} mp_intake;
int mp_intake_accept(mp_intake *in, mp_gate *session, int bound, uint64_t now, const mp_log *log);

/* CrashReporter.LastLines: where the last `lines` lines of p[0..n) start (0: all of it). */
size_t mp_last_lines(const uint8_t *p, size_t n, unsigned lines);

/* CrashReportStore.Save: <prefix>-<yyyyMMdd-HHmmss>[-n].json and .log.txt (the log first), then the newest
 * MP_MAX_KEPT_CRASH_REPORTS of that prefix stay and logs without a .json go. name (MP_REPORT_NAME_MAX) gets the .json name.
 * MP_OK, MP_E_ARG, MP_E_LIMIT (path), MP_E_IO. */
int mp_crash_save(const mp_report_env *env, const char *prefix, const uint8_t *error, size_t error_len, const uint8_t *log,
                  size_t log_len, uint64_t wall_ms, char *name);
/* CrashReportStore.SavePartner: a packet of the partner, checked again and saved as partner-*. MP_E_FORMAT: dropped. */
int mp_crash_save_partner(const mp_report_env *env, const mp_packet *pkt, uint64_t wall_ms, char *name);

typedef struct mp_crash_rep {
    mp_report_env env;
    char mp_dir[MP_REPORT_DIR_MAX + 1], data_dir[MP_REPORT_DIR_MAX + 1];
    int started, has_pending, has_sent, has_poll;
    int64_t handled, pending_ticks;          /* .NET ticks of error_log.json's write time */
    uint64_t last_sent, last_poll;
    mp_gate send_err;
    uint32_t pkt_len;
    char user[128];
    uint8_t pkt[MP_CRASH_PKT_MAX];           /* the held report as its packet; also the read buffer of a poll */
    uint8_t sa[2u * MP_MAX_CRASH_PART_BYTES], sb[2u * MP_MAX_CRASH_PART_BYTES];   /* scratch of the cleaning: a part can double */
} mp_crash_rep;

/* user: the OS user name, removed from own reports wherever it shows up; NULL or shorter than 3: none.
 * MP_OK, MP_E_ARG, MP_E_LIMIT (a folder name or the user name too long) */
int  mp_crash_init(mp_crash_rep *c, const mp_report_env *env, const char *user);
/* CrashReporter.PollAsync, one look at error_log.json: 1 when it held a crash not seen before (saved and held), else 0. */
int  mp_crash_poll(mp_crash_rep *c);
void mp_crash_tick(mp_crash_rep *c);                              /* the session loop's tick: a poll every MP_CRASH_POLL_MS */
/* CrashReporter.TrySendPending: hands the held packet to send. send returns MP_OK (sent), MP_E_AGAIN (no partner now, kept,
 * quiet) or another error (kept, logged once a minute). 1 when it went out. */
int  mp_crash_try_send(mp_crash_rep *c, int (*send)(void *ctx, const uint8_t *pkt, size_t len), void *ctx);

#endif
