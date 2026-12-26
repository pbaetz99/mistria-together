/* Crash reports, see crash.h. Each step mirrors CrashReporter.cs / CrashReportStore.cs; where the C# code catches an exception
 * and goes on, this code takes the error return and goes on the same way. */
#include "diag.h"
#include "report_int.h"
#include <stddef.h>
#include <stdio.h>

/* ---------- shared helpers (report_int.h) ---------- */

int mp_rp_path(char *out, size_t cap, const char *dir, const char *name)
{
    size_t d = strlen(dir), n = strlen(name);
    if (d && (dir[d - 1] == '/' || dir[d - 1] == '\\'))
        d--;
    if (d + 1 + n + 1 > cap)
        return MP_E_LIMIT;
    memcpy(out, dir, d);
    out[d] = '/';
    memcpy(out + d + 1, name, n + 1);
    return MP_OK;
}

uint64_t mp_rp_now(const mp_report_env *e) { return e->wall_ms ? e->wall_ms(e->ctx) : plat_wall_ms(); }
int mp_rp_local(const mp_report_env *e, uint64_t wall_ms, plat_local *out)
{
    return e->local ? e->local(e->ctx, wall_ms, out) : plat_local_time(wall_ms, out);
}
int mp_rp_stamp(const mp_report_env *e, const char *path, plat_stamp *out)
{
    return e->stamp ? e->stamp(e->ctx, path, out) : plat_file_stamp(path, out);
}
int64_t mp_rp_ticks_of_ns(int64_t unix_ns) { return unix_ns / 100 + MP_TICKS_UNIX_EPOCH; }
int64_t mp_rp_ticks_of_ms(uint64_t unix_ms) { return (int64_t)unix_ms * 10000 + MP_TICKS_UNIX_EPOCH; }

long mp_rp_read(const char *path, int tail, uint8_t *buf, size_t cap)
{
    plat_fh f;
    int r = plat_fs_open(&f, path, PLAT_FS_READ);
    if (r != MP_OK)
        return r == MP_E_AGAIN ? MP_E_AGAIN : MP_E_IO;
    uint64_t size = 0;
    long got = MP_E_IO;
    if (plat_fs_size(&f, &size) == MP_OK) {
        size_t count = size < cap ? (size_t)size : cap;
        if (count == 0 || plat_fs_pread(&f, tail ? size - count : 0, buf, count) == MP_OK)
            got = (long)count;
    }
    plat_fs_close(&f);
    return got;
}

size_t mp_rp_hex_start(const uint8_t *p, size_t n, size_t cap)
{
    size_t i = 0;
    while (n == cap && i < n && ((p[i] >= '0' && p[i] <= '9') || ((p[i] | 32) >= 'a' && (p[i] | 32) <= 'f')))
        i++;
    return i;
}

int mp_rp_ends(const char *s, const char *suffix)
{
    size_t n = strlen(s), k = strlen(suffix);
    return n >= k && memcmp(s + n - k, suffix, k) == 0;
}

const char *mp_rp_find(const char *s, const char *needle)
{
    size_t k = strlen(needle);
    for (; *s; s++)
        if (strncmp(s, needle, k) == 0)
            return s;
    return NULL;
}

int mp_rp_time_name(const mp_report_env *e, uint64_t wall_ms, char out[16])
{
    plat_local t;
    if (mp_rp_local(e, wall_ms, &t) != MP_OK)
        return MP_E_IO;
    snprintf(out, 16, "%04u%02u%02u-%02u%02u%02u", t.year % 10000u, t.month % 100u, t.day % 100u, t.hour % 100u, t.minute % 100u,
             t.second % 100u);
    return MP_OK;
}

int mp_rp_free_name(const char *dir, const char *stem, char *name, size_t cap)
{
    char path[PLAT_PATH_MAX], file[MP_REPORT_NAME_MAX + 8];
    plat_stamp st;
    for (unsigned n = 0; n < MP_REPORT_SAVE_TRIES; n++) {
        int k = n ? snprintf(name, cap, "%s-%u", stem, n) : snprintf(name, cap, "%s", stem);
        if (k < 0 || (size_t)k + sizeof ".json" > MP_REPORT_NAME_MAX || (size_t)k >= cap)
            return MP_E_LIMIT;
        snprintf(file, sizeof file, "%s.json", name);
        if (mp_rp_path(path, sizeof path, dir, file) != MP_OK)
            return MP_E_LIMIT;
        if (plat_file_stamp(path, &st) == MP_E_AGAIN)
            return MP_OK;
    }
    return MP_E_IO;
}

typedef struct prune_ctx {
    const char *dir, *head, *mid;
    int stem_order;
    unsigned count;
    char least[PLAT_FS_NAME_MAX];
} prune_ctx;

/* strcmp of two *.json names, by the name without the extension when stem_order */
static int name_cmp(const char *a, const char *b, int stem_order)
{
    size_t na = strlen(a), nb = strlen(b);
    if (stem_order) {
        na -= 5;
        nb -= 5;
    }
    int c = memcmp(a, b, na < nb ? na : nb);
    return c ? c : (na > nb) - (na < nb);
}

static void prune_cb(void *ctx, const char *name)
{
    prune_ctx *p = ctx;
    if (!mp_rp_ends(name, ".json") || (p->head && strncmp(name, p->head, strlen(p->head)) != 0) || (p->mid && !mp_rp_find(name, p->mid)))
        return;
    if (p->count++ == 0 || name_cmp(name, p->least, p->stem_order) < 0)
        snprintf(p->least, sizeof p->least, "%s", name);
}

void mp_rp_prune(const char *dir, const char *head, const char *mid, unsigned keep, int stem_order)
{
    char path[PLAT_PATH_MAX];
    for (unsigned round = 0; round < MP_RP_PRUNE_ROUNDS; round++) {
        prune_ctx p = { dir, head, mid, stem_order, 0, "" };
        if (plat_fs_list(dir, prune_cb, &p) < 0 || p.count <= keep)
            return;
        if (mp_rp_path(path, sizeof path, dir, p.least) != MP_OK || plat_file_remove(path) != MP_OK)
            return;
    }
}

/* ---------- IntervalGate, CrashIntake ---------- */

int mp_gate_elapsed(uint64_t last, uint64_t now, uint64_t interval_ms) { return now < last || now - last >= interval_ms; }

int mp_gate_pass(mp_gate *g, uint64_t now, uint64_t interval_ms)
{
    if (g->has && !mp_gate_elapsed(g->last, now, interval_ms))
        return 0;
    g->last = now;
    g->has = 1;
    return 1;
}

int mp_intake_accept(mp_intake *in, mp_gate *session, int bound, uint64_t now, const mp_log *log)
{
    /* short-circuit: an unbound session uses up neither slot */
    if (bound && mp_gate_pass(session, now, in->interval_ms) && mp_gate_pass(&in->host, now, in->interval_ms))
        return 1;
    if (mp_gate_pass(&in->drop_log, now, MP_CRASH_SEND_MIN_MS))
        mp_logf(log, MP_LOG_INFO, "%s Dropped a %s from the partner: %s. Further drops are not logged for a minute.", in->tag, in->what,
                bound ? "too many in a row" : "no player bound yet");
    return 0;
}

/* ---------- CrashReportStore ---------- */

size_t mp_last_lines(const uint8_t *p, size_t n, unsigned lines)
{
    size_t end = n > 0 && p[n - 1] == '\n' ? n - 1 : n;
    unsigned seen = 0;
    for (size_t i = end; i-- > 0;)
        if (p[i] == '\n' && ++seen == lines)
            return i + 1;
    return 0;
}

static void orphan_cb(void *ctx, const char *name)
{
    const char *dir = ctx;
    char file[PLAT_FS_NAME_MAX + 8], path[PLAT_PATH_MAX];
    plat_stamp st;
    size_t n = strlen(name);
    if (!mp_rp_ends(name, ".log.txt") || n >= PLAT_FS_NAME_MAX)
        return;
    snprintf(file, sizeof file, "%.*s.json", (int)(n - 8), name);
    if (mp_rp_path(path, sizeof path, dir, file) != MP_OK || plat_file_stamp(path, &st) != MP_E_AGAIN)
        return;
    if (mp_rp_path(path, sizeof path, dir, name) == MP_OK)
        (void)plat_file_remove(path);
}

int mp_crash_save(const mp_report_env *env, const char *prefix, const uint8_t *error, size_t error_len, const uint8_t *log,
                  size_t log_len, uint64_t wall_ms, char *name)
{
    if (!env || !env->mp_dir || !prefix || !name || (!error && error_len) || (!log && log_len))
        return MP_E_ARG;
    char dir[PLAT_PATH_MAX], path[PLAT_PATH_MAX], stem[MP_REPORT_NAME_MAX], base[MP_REPORT_NAME_MAX], file[MP_REPORT_NAME_MAX + 16], at[16];
    name[0] = 0;
    if (mp_rp_path(dir, sizeof dir, env->mp_dir, MP_CRASH_DIR) != MP_OK)
        return MP_E_LIMIT;
    /* MP_E_STATE: it is there but no plain folder. A player's own link to a folder (a momi_mp in /dev/shm keeps its reports on disk that
     * way) is fine, the partner's report was lost there (26.12.2026); anything else fails at the write below. */
    int made = plat_fs_mkdir(dir);
    if ((made != MP_OK && made != MP_E_STATE) || mp_rp_time_name(env, wall_ms, at) != MP_OK)
        return MP_E_IO;
    if (snprintf(stem, sizeof stem, "%s-%s", prefix, at) >= (int)sizeof stem)
        return MP_E_ARG;
    int r = mp_rp_free_name(dir, stem, base, sizeof base);
    if (r != MP_OK)
        return r;
    /* the log first: a .json without its log is never visible */
    snprintf(file, sizeof file, "%s.log.txt", base);
    if (mp_rp_path(path, sizeof path, dir, file) != MP_OK)
        return MP_E_LIMIT;
    if (plat_file_write_atomic(path, log_len ? (const void *)log : "", log_len, 0) != MP_OK)
        return MP_E_IO;
    snprintf(file, sizeof file, "%s.json", base);
    if (mp_rp_path(path, sizeof path, dir, file) != MP_OK)
        return MP_E_LIMIT;
    if (plat_file_write_atomic(path, error_len ? (const void *)error : "", error_len, 0) != MP_OK)
        return MP_E_IO;
    snprintf(name, MP_REPORT_NAME_MAX, "%s", file);
    char head[MP_REPORT_NAME_MAX];
    snprintf(head, sizeof head, "%s-", prefix);
    mp_rp_prune(dir, head, NULL, MP_MAX_KEPT_CRASH_REPORTS, 1);   /* same prefix: partner reports never push out own ones */
    (void)plat_fs_list(dir, orphan_cb, dir);                       /* also the logs of the reports just removed */
    return MP_OK;
}

int mp_crash_save_partner(const mp_report_env *env, const mp_packet *pkt, uint64_t wall_ms, char *name)
{
    mp_crash c;
    if (!env || !pkt || !name)
        return MP_E_ARG;
    if (mp_codec_crash(pkt, &c) != MP_OK) {
        mp_logf(env->log, MP_LOG_ERROR, "[CRASH] Malformed or oversized crash report from the partner; dropped.");
        return MP_E_FORMAT;
    }
    int r = mp_crash_save(env, MP_CRASH_PARTNER, c.error, c.error_len, c.log, c.log_len, wall_ms, name);
    if (r == MP_OK)
        mp_logf(env->log, MP_LOG_INFO, "[CRASH] partner crash report saved: %s", name);
    else
        mp_logf(env->log, MP_LOG_ERROR, "[CRASH] Could not save crash report: %s", mp_err_name(r));
    return r;
}

/* ---------- CrashReporter ---------- */

#define ERROR_FILE   "error_log.json"
#define LOG_FILE     "log.txt"
#define STATE_FILE   "crash_last.txt"
#define PENDING_FILE "crash_pending.txt"

static int in_mp(const mp_crash_rep *c, char *out, const char *name) { return mp_rp_path(out, PLAT_PATH_MAX, c->mp_dir, name); }
static int in_data(const mp_crash_rep *c, char *out, const char *name) { return mp_rp_path(out, PLAT_PATH_MAX, c->data_dir, name); }

/* Plan I8: no crash report names a user, a home path, an address, a Steam id, a key or the salt, neither in crash_reports nor
 * on its way to the partner (the relay kept and sent both parts as they were). p[0..n) is cleaned in place with mp_diag_scrub.
 * The text can grow ("<user>" for a name of three letters, at most twofold); a part past the limit keeps its start, or its end
 * with tail. Text without anything private keeps its bytes.
 * shortcut: error_log.json is cleaned as text, not as JSON: a Steam id that is a JSON number becomes the bare word <steamid>.
 * Nothing parses a crash report; upgrade (mp_dg_value) when something does. */
static size_t clean(mp_crash_rep *c, uint8_t *p, size_t n, int tail)
{
    int k = mp_diag_scrub(c->sa, c->sb, sizeof c->sa, p, n, c->user, NULL, NULL);
    size_t have = k < 0 ? 10 : (size_t)k, m = have > MP_MAX_CRASH_PART_BYTES ? MP_MAX_CRASH_PART_BYTES : have;
    memcpy(p, c->sa + (tail ? have - m : 0), m);
    return m;
}

/* long.TryParse of a trimmed text: digits with an optional sign, nothing else */
static int parse_ticks(const char *s, size_t n, int64_t *out)
{
    while (n && (s[n - 1] == ' ' || s[n - 1] == '\r' || s[n - 1] == '\n' || s[n - 1] == '\t'))
        n--;
    while (n && (*s == ' ' || *s == '\t' || *s == '\r' || *s == '\n')) {
        s++;
        n--;
    }
    int neg = n && *s == '-';
    if (neg || (n && *s == '+')) {
        s++;
        n--;
    }
    if (n == 0 || n > 18)
        return 0;
    int64_t v = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] < '0' || s[i] > '9')
            return 0;
        v = v * 10 + (s[i] - '0');
    }
    *out = neg ? -v : v;
    return 1;
}

static void write_state(mp_crash_rep *c, int64_t ticks)
{
    char path[PLAT_PATH_MAX], text[24];
    int n = snprintf(text, sizeof text, "%lld", (long long)ticks);
    if (in_mp(c, path, STATE_FILE) != MP_OK || plat_file_write_atomic(path, text, (size_t)n, 0) != MP_OK)
        mp_logf(c->env.log, MP_LOG_ERROR, "[CRASH] Could not remember the last crash.");
}

static int read_state(mp_crash_rep *c, int64_t *out)
{
    char path[PLAT_PATH_MAX], text[64];
    long n = in_mp(c, path, STATE_FILE) == MP_OK ? plat_file_read(path, text, sizeof text) : -1;
    return n >= 0 && parse_ticks(text, (size_t)n, out);
}

/* error_log.json's write time in ticks, or 0 when there is none */
static int64_t error_ticks(mp_crash_rep *c, char *path)
{
    plat_stamp st;
    if (in_data(c, path, ERROR_FILE) != MP_OK || mp_rp_stamp(&c->env, path, &st) != MP_OK)
        return 0;
    return mp_rp_ticks_of_ns(st.mtime_ns);
}

/* ReadPending: crash_pending.txt is the error_log.json time and the saved own report; 0 when absent, stale or its files are gone.
 * On success the packet is in c->pkt. */
static int read_pending(mp_crash_rep *c, int64_t handled)
{
    char path[PLAT_PATH_MAX], dir[PLAT_PATH_MAX], text[160], file[MP_REPORT_NAME_MAX + 16];
    long n = in_mp(c, path, PENDING_FILE) == MP_OK ? plat_file_read(path, text, sizeof text - 1) : -1;
    if (n <= 0)
        return 0;
    text[n] = 0;
    char *name = strchr(text, '\n');
    int64_t ticks;
    if (!name || !parse_ticks(text, (size_t)(name - text), &ticks) || ticks <= handled)
        return 0;
    name++;
    size_t len = 0;
    while (name[len] && name[len] != '\r' && name[len] != '\n')
        len++;
    name[len] = 0;
    /* only the file name counts, whatever the file holds */
    for (char *q = name; *q; q++)
        if (*q == '/' || *q == '\\')
            name = q + 1;
    len = strlen(name);
    /* an own report only: the file is local and anyone may write it, it must not send the partner's report back */
    if (len <= 5 || len >= MP_REPORT_NAME_MAX || !mp_rp_ends(name, ".json") || strncmp(name, MP_CRASH_OWN "-", sizeof MP_CRASH_OWN) != 0)
        return 0;
    uint8_t *error = c->pkt + 1 + MP_CRASH_HEADER;
    if (in_mp(c, dir, MP_CRASH_DIR) != MP_OK || mp_rp_path(path, sizeof path, dir, name) != MP_OK)
        return 0;
    long el = plat_file_read(path, error, MP_MAX_CRASH_PART_BYTES);
    if (el <= 0)
        return 0;
    el = (long)clean(c, error, (size_t)el, 0);   /* a report the relay saved before the net part took over is as it was read */
    snprintf(file, sizeof file, "%.*s.log.txt", (int)(len - 5), name);
    if (mp_rp_path(path, sizeof path, dir, file) != MP_OK)
        return 0;
    long ll = plat_file_read(path, error + el, MP_MAX_CRASH_PART_BYTES);
    if (ll == MP_E_AGAIN)
        ll = 0;
    if (ll < 0)
        return 0;
    ll = (long)clean(c, error + el, (size_t)ll, 1);
    int k = mp_codec_enc_crash(c->pkt, sizeof c->pkt, error, (size_t)el, error + el, (size_t)ll);   /* in place: only the header is written */
    if (k < 0)
        return 0;
    c->pkt_len = (uint32_t)k;
    c->pending_ticks = ticks;
    c->has_pending = 1;
    return 1;
}

/* Startup: the remembered state, plus a crash saved but not yet sent before the last stop (held again, not detected anew) */
static void startup(mp_crash_rep *c)
{
    char path[PLAT_PATH_MAX];
    int64_t state = 0;
    /* an unreadable crash_last.txt (cut short by a power loss) must not make the first-run rule swallow an unsent crash */
    int has_state = read_state(c, &state);
    c->started = 1;
    if (read_pending(c, has_state ? state : 0)) {
        mp_logf(c->env.log, MP_LOG_INFO, "[CRASH] An own crash report from before the restart is still unsent; holding it.");
        c->handled = c->pending_ticks;
        return;
    }
    if (!has_state) {   /* the first run counts an existing error_log.json as already handled */
        state = error_ticks(c, path);
        write_state(c, state);
    }
    c->handled = state;
}

int mp_crash_init(mp_crash_rep *c, const mp_report_env *env, const char *user)
{
    if (!c || !env || !env->mp_dir || !env->data_dir)
        return MP_E_ARG;
    if (!user)
        user = "";
    if (strlen(env->mp_dir) > MP_REPORT_DIR_MAX || strlen(env->data_dir) > MP_REPORT_DIR_MAX || strlen(user) >= sizeof c->user)
        return MP_E_LIMIT;
    memset(c, 0, offsetof(mp_crash_rep, pkt));
    memcpy(c->user, user, strlen(user) + 1);
    c->env = *env;
    memcpy(c->mp_dir, env->mp_dir, strlen(env->mp_dir) + 1);
    memcpy(c->data_dir, env->data_dir, strlen(env->data_dir) + 1);
    c->env.mp_dir = c->mp_dir;
    c->env.data_dir = c->data_dir;
    return MP_OK;
}

int mp_crash_poll(mp_crash_rep *c)
{
    if (!c)
        return 0;
    char path[PLAT_PATH_MAX], logp[PLAT_PATH_MAX], name[MP_REPORT_NAME_MAX], text[96];
    if (!c->started)
        startup(c);
    uint64_t now = mp_rp_now(&c->env);
    int64_t written = error_ticks(c, path);
    if (written == 0 || written <= c->handled || mp_rp_ticks_of_ms(now) - written < (int64_t)MP_CRASH_SETTLE_MS * 10000)
        return 0;
    /* one buffer: a held report (on disk as own-*, named in crash_pending.txt) gives way to the newer crash, the newest wins */
    uint8_t *error = c->pkt + 1 + MP_CRASH_HEADER;
    c->has_pending = 0;
    c->pkt_len = 0;
    long el = mp_rp_read(path, 0, error, MP_MAX_CRASH_PART_BYTES);
    if (el <= 0)
        return 0;   /* still being written, or locked: next poll */
    /* a file cut at the limit may end inside a key or the salt: what is left of that hex run goes (one byte always stays) */
    for (int cut = el == MP_MAX_CRASH_PART_BYTES; cut && el > 1 && mp_rp_hex_start(error + el - 1, 1, 1);)
        el--;
    el = (long)clean(c, error, (size_t)el, 0);
    uint8_t *log = error + el;
    long ll = in_data(c, logp, LOG_FILE) == MP_OK ? mp_rp_read(logp, 1, log, MP_MAX_CRASH_PART_BYTES) : 0;
    if (ll < 0)
        ll = 0;
    size_t from = mp_last_lines(log, (size_t)ll, MP_CRASH_LOG_TAIL_LINES);
    if (from == 0)
        from = mp_rp_hex_start(log, (size_t)ll, MP_MAX_CRASH_PART_BYTES);
    memmove(log, log + from, (size_t)ll - from);
    ll = (long)clean(c, log, (size_t)ll - from, 1);
    c->handled = written;
    int saved = mp_crash_save(&c->env, MP_CRASH_OWN, error, (size_t)el, log, (size_t)ll, now, name);
    if (saved == MP_OK)
        mp_logf(c->env.log, MP_LOG_INFO, "[CRASH] own crash report saved: %s", name);
    else
        mp_logf(c->env.log, MP_LOG_ERROR, "[CRASH] Could not save crash report: %s", mp_err_name(saved));
    int k = mp_codec_enc_crash(c->pkt, sizeof c->pkt, error, (size_t)el, log, (size_t)ll);
    if (k < 0)
        return 0;
    c->pkt_len = (uint32_t)k;
    c->pending_ticks = written;
    c->has_pending = 1;
    /* not handled until sent: a restart before that picks it up again */
    if (saved == MP_OK) {
        int n = snprintf(text, sizeof text, "%lld\n%s\n", (long long)written, name);
        if (in_mp(c, path, PENDING_FILE) != MP_OK || plat_file_write_atomic(path, text, (size_t)n, 0) != MP_OK)
            mp_logf(c->env.log, MP_LOG_ERROR, "[CRASH] Could not remember the unsent crash report.");
    }
    return 1;
}

void mp_crash_tick(mp_crash_rep *c)
{
    if (!c)
        return;
    uint64_t now = mp_rp_now(&c->env);
    if (c->has_poll && !mp_gate_elapsed(c->last_poll, now, MP_CRASH_POLL_MS))
        return;
    c->has_poll = 1;
    c->last_poll = now;
    (void)mp_crash_poll(c);
}

int mp_crash_try_send(mp_crash_rep *c, int (*send)(void *ctx, const uint8_t *pkt, size_t len), void *ctx)
{
    if (!c || !send)
        return 0;
    char path[PLAT_PATH_MAX];
    uint64_t now = mp_rp_now(&c->env);
    if (!c->has_pending || (c->has_sent && !mp_gate_elapsed(c->last_sent, now, MP_CRASH_SEND_MIN_MS)))
        return 0;
    int r = send(ctx, c->pkt, c->pkt_len);
    if (r != MP_OK) {
        if (r != MP_E_AGAIN && mp_gate_pass(&c->send_err, now, 60000u))
            mp_logf(c->env.log, MP_LOG_ERROR, "[CRASH] Sending the crash report failed, will retry (further errors are not logged for a minute): %s",
                    mp_err_name(r));
        return 0;
    }
    c->has_pending = 0;
    c->has_sent = 1;
    c->last_sent = now;
    write_state(c, c->pending_ticks);
    if (in_mp(c, path, PENDING_FILE) == MP_OK)
        (void)plat_file_remove(path);
    mp_logf(c->env.log, MP_LOG_INFO, "[CRASH] own crash report sent to the partner.");
    return 1;
}
