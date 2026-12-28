/* Diag reports, see diag.h. Each step mirrors DiagReporter.cs / DiagReportStore.cs; where the C# code catches an exception and
 * goes on, this code takes the error return and goes on the same way. Text and JSON helpers: diag_text.c, diag_json.c. */
#include "crypto.h"
#include "diag_int.h"
#include "json.h"
#include "report_int.h"
#include <stddef.h>
#include <stdio.h>

_Static_assert(MP_DIAG_GAME_READ >= MP_MAX_CRASH_PART_BYTES, "the tail buffer also takes the mod log");
_Static_assert(MP_DIAG_SCRATCH >= MP_MAX_DIAG_MOD_BYTES + 8u, "a decoded string of diag_out.json fits the scratch");
_Static_assert(MP_DIAG_LINE_BYTES <= 0xffffu && MP_DIAG_LINE_BYTES <= MP_DIAG_SCRATCH, "a stored game log line");

#define OUT_FILE     "diag_out.json"
#define LOG_FILE     "log.txt"
#define MOD_LOG_FILE "mod_data/mistria_together/logs/mistria_together.log"
#define MOD_LINE_RAW (3u * MP_DIAG_LINE_CHARS + 8u)   /* 400 UTF-16 units never need more bytes of a line */
#define KIND_OTHER   (MP_DIAG_KINDS - 1u)
#define HOUR_MS      3600000u

#define KIND_ENV     (MP_DIAG_KINDS - 2u)
static const char *const KINDS[MP_DIAG_KINDS] = { "frame", "hitch", "tick", "mod_error", "game_error", "game_warn", "long_frame", "relay_state", "env", "other" };

/* ---------- DiagReportStore ---------- */

/* KindOf: a name of the list, else "other" */
static unsigned kind_of(const char *kind)
{
    for (unsigned i = 0; kind && i < KIND_OTHER; i++)
        if (strcmp(kind, KINDS[i]) == 0)
            return i;
    return KIND_OTHER;
}

static unsigned kind_of_val(const uint8_t *p, const mp_json_val *v)
{
    for (unsigned i = 0; i < KIND_OTHER; i++)
        if (mp_json_str_eq(p, v, KINDS[i]))
            return i;
    return KIND_OTHER;
}

static int save(const mp_report_env *env, const char *role, unsigned kind, const uint8_t *json, size_t len, uint64_t wall_ms, char *name)
{
    char dir[PLAT_PATH_MAX], path[PLAT_PATH_MAX], stem[MP_REPORT_NAME_MAX], base[MP_REPORT_NAME_MAX], file[MP_REPORT_NAME_MAX + 8], at[16], mid[16];
    name[0] = 0;
    if (mp_rp_path(dir, sizeof dir, env->mp_dir, MP_DIAG_DIR) != MP_OK)
        return MP_E_LIMIT;
    int made = plat_fs_mkdir(dir);   /* MP_E_STATE: a player's own link to a folder is fine, see mp_crash_save; a file fails at the write below */
    if ((made != MP_OK && made != MP_E_STATE) || mp_rp_time_name(env, wall_ms, at) != MP_OK)
        return MP_E_IO;
    snprintf(stem, sizeof stem, "%s-%s-%s", at, role, KINDS[kind]);
    int r = mp_rp_free_name(dir, stem, base, sizeof base);
    if (r != MP_OK)
        return r;
    snprintf(file, sizeof file, "%s.json", base);
    if (mp_rp_path(path, sizeof path, dir, file) != MP_OK)
        return MP_E_LIMIT;
    if (plat_file_write_atomic(path, len ? (const void *)json : "", len, 0) != MP_OK)
        return MP_E_IO;
    snprintf(name, MP_REPORT_NAME_MAX, "%s", file);
    snprintf(mid, sizeof mid, "-%s-", role);
    mp_rp_prune(dir, NULL, mid, MP_MAX_KEPT_DIAG_REPORTS, 0);   /* per role: partner reports never push out own ones */
    return MP_OK;
}

static int save_logged(const mp_report_env *env, const char *role, unsigned kind, const uint8_t *json, size_t len, uint64_t wall_ms, char *name)
{
    int r = save(env, role, kind, json, len, wall_ms, name);
    if (r != MP_OK)
        mp_logf(env->log, MP_LOG_ERROR, "[DIAG] Could not save diag report: %s", mp_err_name(r));
    return r;
}

int mp_diag_save(const mp_report_env *env, const char *role, const char *kind, const uint8_t *json, size_t len, uint64_t wall_ms, char *name)
{
    if (!env || !env->mp_dir || !name || (!json && len) || !role || (strcmp(role, MP_DIAG_HOST) != 0 && strcmp(role, MP_DIAG_JOINER) != 0))
        return MP_E_ARG;
    return save_logged(env, role, kind_of(kind), json, len, wall_ms, name);
}

/* DiagReportStore.Line: "[DIAG] <what> <kind>: <sum>", the sum cut to 160 characters, control characters as '?'. sum is changed. */
static void report_line(const mp_log *log, const char *what, unsigned kind, uint8_t *sum, size_t n)
{
    char text[3u * 160u + 8u];
    size_t k = 0;
    uint32_t cp;
    n = mp_dg_cut(sum, n, 160);
    for (size_t i = 0; i < n;) {
        unsigned l = mp_dg_u8(sum + i, n - i, &cp);
        if (l == 0 || cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)) {
            text[k++] = '?';
            i += l ? l : 1;
            continue;
        }
        memcpy(text + k, sum + i, l);
        k += l;
        i += l;
    }
    text[k] = 0;
    mp_logf(log, MP_LOG_INFO, "[DIAG] %s %s: %s", what, KINDS[kind], text);
}

/* The partner's report with obj["role"] = "joiner", written anew as the relay does; nothing else in it is touched. v gets
 * where kind and sum are. Length in work, or MP_E_FORMAT when p[0..n) is not one JSON object the relay would take. */
long mp_dg_partner(const uint8_t *p, size_t n, uint8_t *work, size_t cap, mp_json_val *v)
{
    static const char *const names[] = { "kind", "sum" };
    if (!p || n == 0 || n > MP_MAX_DIAG_REPORT_BYTES || mp_json_check(p, n, MP_JSON_UNIQUE_KEYS, names, 2, v) != MP_OK ||
        mp_dg_depth(p, n) > MP_DIAG_JSON_DEPTH)
        return MP_E_FORMAT;
    mp_dg_w w = { work, cap, 0 };
    mp_dg_it it;
    int first = 1, role = 0;
    mp_dg_open(&it, p, mp_dg_ws(p, n, 0), n);
    mp_dg_raw(&w, "{", 1);
    while (mp_dg_next(&it)) {
        if (!first)
            mp_dg_raw(&w, ",", 1);
        first = 0;
        mp_dg_restr(&w, p, it.kf, it.kt);
        mp_dg_raw(&w, ":", 1);
        if (mp_dg_key_is(p, it.kf, it.kt, "role")) {
            mp_dg_lit(&w, "\"" MP_DIAG_JOINER "\"");
            role = 1;
        } else
            mp_dg_value(&w, p, it.vf, it.vt, NULL);
    }
    if (!role)
        mp_dg_lit(&w, first ? "\"role\":\"" MP_DIAG_JOINER "\"" : ",\"role\":\"" MP_DIAG_JOINER "\"");
    mp_dg_raw(&w, "}", 1);
    return w.n > w.cap ? MP_E_FORMAT : (long)w.n;   /* cannot be too long: a string grows at most sixfold */
}

int mp_diag_save_partner(const mp_report_env *env, const mp_packet *pkt, uint64_t wall_ms, uint8_t *work, size_t work_len, char *name)
{
    mp_json_val v[2];
    if (!env || !env->mp_dir || !pkt || !work || !name || work_len < MP_DIAG_PARTNER_WORK)
        return MP_E_ARG;
    name[0] = 0;
    long n = pkt->kind == MP_PKT_DIAG ? mp_dg_partner(pkt->data, pkt->len, work, work_len, v) : MP_E_FORMAT;
    if (n < 0) {
        mp_logf(env->log, MP_LOG_INFO, "[DIAG] Malformed diag report from the partner; dropped.");
        return MP_E_FORMAT;
    }
    unsigned kind = kind_of_val(pkt->data, &v[0]);
    int r = save_logged(env, MP_DIAG_JOINER, kind, work, (size_t)n, wall_ms, name);
    if (r == MP_OK) {
        long k = v[1].type == MP_JSON_STRING ? mp_dg_unstr(work, work_len, pkt->data, v[1].off, v[1].off + v[1].len) : 0;
        report_line(env->log, "partner report", kind, work, k > 0 ? (size_t)k : 0);
    }
    return r;
}

/* ---------- DiagReporter: what the poll picks up ---------- */

static int in_mp(const mp_diag *d, char *out, const char *name) { return mp_rp_path(out, PLAT_PATH_MAX, d->mp_dir, name); }
static int in_data(const mp_diag *d, char *out, const char *name) { return mp_rp_path(out, PLAT_PATH_MAX, d->data_dir, name); }

static uint64_t fnv(uint64_t h, const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++)
        h = (h ^ p[i]) * 0x100000001b3ull;
    return h;
}
#define FNV_START 0xcbf29ce484222325ull

/* ReadControl, fed by the session instead of read from mp_control.json: the switch, the role and the literals to remove. A
 * text that is no JSON object counts as on and host, as the relay took a broken file. One longer than MP_DIAG_CONTROL_MAX (its
 * names could not be removed) and none at all leave the control unknown: nothing is polled. A key twice: the last one counts
 * (the relay throws and reports nothing). */
void mp_diag_control(mp_diag *d, const uint8_t *json, size_t n)
{
    static const char *const names[] = { "diag", "mode", "ip", "join_code" };
    mp_json_val v[4];
    if (!d)
        return;
    d->known = json && n > 0 && n <= MP_DIAG_CONTROL_MAX;
    d->on = d->known;
    d->joiner = 0;
    d->ip[0] = d->code[0] = 0;
    if (d->known && mp_json_check(json, n, 0, names, 4, v) == MP_OK) {
        d->on = v[0].type != MP_JSON_FALSE;   /* a missing key counts as on */
        d->joiner = mp_json_str_eq(json, &v[1], "join");
        if (mp_json_str(json, &v[2], d->ip, sizeof d->ip) < 0)
            d->ip[0] = 0;
        if (mp_json_str(json, &v[3], d->code, sizeof d->code) < 0)
            d->code[0] = 0;
    }
    if (!d->on)
        d->qcount = 0;   /* switched off: nothing made before is sent later either */
}

/* TakeModReports: the mod's reports if its file is new (by write time), settled and within the size cap: a JSON list of
 * objects, or one object (older mods). Each (run, seq, up_s) is taken once. The spans point into d->mod. */
static unsigned take_mod_reports(mp_diag *d, mp_diag_line *reps)
{
    static const char *const names[] = { "run", "seq", "up_s" };
    char path[PLAT_PATH_MAX];
    plat_stamp st, again;
    mp_diag_line all[MP_DIAG_MOD_REPORTS];
    unsigned count = 0, out = 0;
    if (in_mp(d, path, OUT_FILE) != MP_OK || mp_rp_stamp(&d->env.r, path, &st) != MP_OK)
        return 0;
    int64_t written = mp_rp_ticks_of_ns(st.mtime_ns), now = mp_rp_ticks_of_ms(mp_rp_now(&d->env.r));
    if (d->handled_out < 0)
        d->handled_out = now - written > (int64_t)MP_DIAG_STALE_MS * 10000 ? written : 0;   /* a leftover of an earlier run is not news */
    if (written <= d->handled_out || now - written < (int64_t)MP_DIAG_SETTLE_MS * 10000)
        return 0;
    d->handled_out = written;
    if (st.size > MP_MAX_DIAG_MOD_BYTES)
        mp_logf(d->env.r.log, MP_LOG_INFO, "[DIAG] Mod report dropped: %lld bytes is over the %u byte limit", (long long)st.size, MP_MAX_DIAG_MOD_BYTES);
    if (st.size == 0 || st.size > MP_MAX_DIAG_MOD_BYTES)
        return 0;
    uint8_t *raw = d->mod + 5;
    long n = plat_file_read(path, raw, MP_MAX_DIAG_MOD_BYTES);
    if (n <= 0)
        return 0;
    /* taken: a restart must not report the same file again with a new time */
    if (mp_rp_stamp(&d->env.r, path, &again) == MP_OK && again.mtime_ns == st.mtime_ns)
        (void)plat_file_remove(path);
    /* one JSON value of any kind: checked as the value of a wrapping object, then nothing but white space may follow it */
    memcpy(d->mod, "{\"a\":", 5);
    raw[n] = '}';
    size_t len = (size_t)n, from = mp_dg_ws(raw, len, 0), end = mp_dg_skip(raw, len, from);
    if (mp_json_check(d->mod, len + 6, 0, NULL, 0, NULL) != MP_OK || mp_dg_ws(raw, len, end) != len || mp_dg_depth(raw, len) > MP_DIAG_JSON_DEPTH)
        return 0;
    if (raw[from] == '{')
        all[count++] = (mp_diag_line){ (uint32_t)from, (uint32_t)(end - from) };
    else if (raw[from] == '[') {
        mp_dg_it it;
        mp_dg_open(&it, raw, from, end);
        while (mp_dg_next(&it)) {
            if (raw[it.vf] != '{')
                continue;
            if (count == MP_DIAG_MOD_REPORTS)   /* the last eight */
                memmove(all, all + 1, (--count) * sizeof all[0]);
            all[count++] = (mp_diag_line){ (uint32_t)it.vf, (uint32_t)(it.vt - it.vf) };
        }
    }
    /* the mod may have rewritten the list (old reports plus a new one) between the read and the delete above */
    if (d->ntaken > MP_DIAG_TAKEN)
        d->ntaken = 0;
    for (unsigned i = 0; i < count; i++) {
        mp_json_val v[3];
        uint64_t h = FNV_START;
        unsigned k = 0;
        /* a top-level key twice: the relay throws here and nothing of this file is reported */
        if (mp_json_check(raw + all[i].off, all[i].len, MP_JSON_UNIQUE_KEYS, names, 3, v) != MP_OK)
            return 0;
        for (unsigned f = 0; f < 3; f++) {
            int quoted = v[f].type == MP_JSON_STRING;
            if (v[f].type != MP_JSON_NONE && v[f].type != MP_JSON_NULL)
                h = fnv(h, raw + all[i].off + v[f].off + (quoted ? 1u : 0u), v[f].len - (quoted ? 2u : 0u));
            h = fnv(h, (const uint8_t *)"/", 1);
        }
        while (k < d->ntaken && d->taken[k] != h)
            k++;
        if (k < d->ntaken)
            continue;
        d->taken[d->ntaken++] = h;
        reps[out++] = (mp_diag_line){ all[i].off + 5u, all[i].len };
    }
    return out;
}

/* ^\[(?:(?<day>[0-9A-Fa-f]+) \| [^\]]*|[0-9A-Fa-f]+)\].*?\b(?<lvl>ERROR|WARN)\b\s*(?<text>.*)$ on s[0..n), which holds no
 * '\n'. 0: no match. Else 1 (ERROR) or 2 (WARN), *day says whether the day part is there, *text where the text starts. */
static int game_match(const uint8_t *s, size_t n, int *day, size_t *text)
{
    static const struct { const char *w; size_t len; } lvl[2] = { { "ERROR", 5 }, { "WARN", 4 } };
    size_t i = 1;
    if (n == 0 || s[0] != '[')
        return 0;
    while (i < n && ((s[i] >= '0' && s[i] <= '9') || ((s[i] | 32) >= 'a' && (s[i] | 32) <= 'f')))
        i++;
    if (i == 1)
        return 0;
    *day = i + 3 <= n && memcmp(s + i, " | ", 3) == 0;
    if (*day)
        for (i += 3; i < n && s[i] != ']';)
            i++;
    if (i >= n || s[i] != ']')
        return 0;
    /* the first whole word ERROR or WARN after the bracket */
    for (size_t j = i + 1; j < n; j++)
        for (int k = 0; k < 2; k++)
            if (j + lvl[k].len <= n && memcmp(s + j, lvl[k].w, lvl[k].len) == 0 && !mp_dg_word_before(s, j) && !mp_dg_word_at(s, n, j + lvl[k].len)) {
                size_t t = j + lvl[k].len;
                while (t < n && (s[t] == ' ' || (s[t] >= 9 && s[t] <= 13)))
                    t++;
                *text = t;
                return k + 1;
            }
    return 0;
}

/* One line of log.txt: kept as context when it is an ERROR or WARN line; one with a day whose text is new triggers a report,
 * once per level and poll. */
static void game_line(mp_diag *d, const uint8_t *raw, size_t len, int *seen_level)
{
    int day = 0;
    size_t text = 0, n = mp_dg_fix(d->ln, raw, len > MP_DIAG_LINE_RAW ? MP_DIAG_LINE_RAW : len);
    int level = game_match(d->ln, n, &day, &text);
    if (!level)
        return;
    uint64_t h = fnv(FNV_START, d->ln + text, n - text);
    /* Scrub(Cut(line.TrimEnd('\r'), 400), null) */
    while (len <= MP_DIAG_LINE_RAW && n > 0 && d->ln[n - 1] == '\r')
        n--;
    n = mp_dg_cut(d->ln, n, MP_DIAG_LINE_CHARS);
    int k = mp_diag_scrub(d->sb, d->sc, MP_DIAG_LINE_BYTES, d->ln, n, d->user, NULL, NULL);
    if (k < 0)
        k = 10;   /* "<scrubbed>" */
    unsigned slot = (d->game_head + d->game_count) % MP_DIAG_GAME_LOG_LINES;
    if (d->game_count == MP_DIAG_GAME_LOG_LINES)
        d->game_head = (d->game_head + 1) % MP_DIAG_GAME_LOG_LINES;   /* the oldest goes */
    else
        d->game_count++;
    memcpy(d->game[slot], d->sb, (size_t)k);
    d->game_len[slot] = (uint16_t)k;
    if (!day)
        return;   /* "[00]" lines come from the start-up, before a day exists: context only */
    for (unsigned i = 0; i < d->nseen; i++)
        if (d->seen[i] == h)
            return;
    if (d->nseen == MP_DIAG_SEEN_LINES)
        d->nseen = 0;   /* the relay forgets its texts past 512 as well */
    d->seen[d->nseen++] = h;
    if (seen_level[level - 1])
        return;
    seen_level[level - 1] = 1;
    /* new JsonObject { ["v"] = 1, ["kind"] = kind, ["sum"] = Cut(line, 200) } */
    mp_dg_w w = { d->synth[d->nsynth], sizeof d->synth[0], 0 };
    mp_dg_lit(&w, level == 1 ? "{\"v\":1,\"kind\":\"game_error\",\"sum\":" : "{\"v\":1,\"kind\":\"game_warn\",\"sum\":");
    mp_dg_str(&w, d->sb, mp_dg_cut(d->sb, (size_t)k, 200));
    mp_dg_raw(&w, "}", 1);
    d->synth_len[d->nsynth++] = (uint32_t)w.n;
}

/* TakeGameLines: what log.txt got since the last look, at most the last MP_DIAG_GAME_READ bytes of it */
static void take_game_lines(mp_diag *d)
{
    char path[PLAT_PATH_MAX];
    plat_fh f;
    uint64_t size = 0;
    int seen_level[2] = { 0, 0 };
    d->nsynth = 0;
    if (in_data(d, path, LOG_FILE) != MP_OK || plat_fs_open(&f, path, PLAT_FS_READ) != MP_OK)
        return;
    int sized = plat_fs_size(&f, &size) == MP_OK;
    if (!sized || d->log_off < 0 || size == (uint64_t)d->log_off) {
        if (sized && d->log_off < 0)
            d->log_off = (int64_t)size;   /* the first look: only what comes later */
        plat_fs_close(&f);
        return;
    }
    if (size < (uint64_t)d->log_off)
        d->log_off = 0;                   /* the game started anew */
    size_t count = size - (uint64_t)d->log_off < MP_DIAG_GAME_READ ? (size_t)(size - (uint64_t)d->log_off) : MP_DIAG_GAME_READ;
    int r = plat_fs_pread(&f, size - count, d->tail, count);
    plat_fs_close(&f);
    d->log_off = (int64_t)size;
    if (r != MP_OK)
        return;
    count = mp_dg_secrets(d->tail, count);   /* before a line is cut: a cut through a key or the salt would leave a part of it */
    for (size_t a = 0;;) {                /* Split('\n'): the piece after the last '\n' counts too */
        size_t b = a;
        while (b < count && d->tail[b] != '\n')
            b++;
        game_line(d, d->tail + a, b - a, seen_level);
        if (b >= count)
            break;
        a = b + 1;
    }
}

/* ModLogTail: the last lines of the mod's log, as spans of d->tail */
static void read_mod_log(mp_diag *d)
{
    char path[PLAT_PATH_MAX];
    d->mod_read = 1;
    d->nmod = 0;
    long n = in_data(d, path, MOD_LOG_FILE) == MP_OK ? mp_rp_read(path, 1, d->tail, MP_MAX_CRASH_PART_BYTES) : 0;
    if (n <= 0)
        return;
    size_t a = mp_rp_hex_start(d->tail, (size_t)n, MP_MAX_CRASH_PART_BYTES);
    size_t end = a + mp_dg_secrets(d->tail + a, (size_t)n - a);   /* before a line is cut, as in take_game_lines */
    a += mp_last_lines(d->tail + a, end - a, MP_DIAG_MOD_LOG_LINES);
    while (end > a && d->tail[end - 1] == '\n')   /* TrimEnd('\n') */
        end--;
    for (; d->nmod < MP_DIAG_MOD_LOG_LINES;) {
        size_t b = a;
        while (b < end && d->tail[b] != '\n')
            b++;
        d->modl[d->nmod++] = (mp_diag_line){ (uint32_t)a, (uint32_t)(b - a) };
        if (b >= end)
            break;
        a = b + 1;
    }
}

/* ---------- DiagReporter: the report ---------- */

enum { SET_KIND, SET_MOD_LOG, SET_GAME_LOG, SET_RELAY, SET_OS, SET_ROLE, SET_AT, SET_COUNT };
static const char *const SETS[SET_COUNT] = { "kind", "mod_log", "game_log", "relay", "os", "role", "at" };

typedef struct build {
    mp_diag *d;
    mp_dg_w w;
    mp_dg_scrub sc;
    const uint8_t *rep;
    size_t len;
    unsigned kind, skip[3];   /* how many of the first mod log lines, game log lines and pf entries are left out */
    uint64_t now;
} build;

static void at_text(const mp_diag *d, uint64_t now, char out[32])   /* yyyy-MM-ddTHH:mm:sszzz */
{
    plat_local t = { 1970, 1, 1, 0, 0, 0, 0 };
    (void)mp_rp_local(&d->env.r, now, &t);
    unsigned off = (unsigned)(t.off_min < 0 ? -t.off_min : t.off_min);
    snprintf(out, 32, "%04u-%02u-%02uT%02u:%02u:%02u%s%02u:%02u", t.year % 10000u, t.month % 100u, t.day % 100u, t.hour % 100u, t.minute % 100u,
             t.second % 100u, t.off_min < 0 ? "-" : "+", off / 60u % 100u, off % 60u);
}

/* the value the relay sets for one of its own keys */
static void set_value(build *b, int which)
{
    mp_diag *d = b->d;
    mp_dg_w *w = &b->w;
    char at[32];
    switch (which) {
    case SET_KIND:   /* set before the cleaning, so it goes through it like every string */
        mp_dg_scrubbed(w, (const uint8_t *)KINDS[b->kind], strlen(KINDS[b->kind]), &b->sc);
        break;
    case SET_MOD_LOG:
        mp_dg_raw(w, "[", 1);
        for (unsigned i = b->skip[0]; i < d->nmod; i++) {
            const uint8_t *raw = d->tail + d->modl[i].off;
            size_t n = d->modl[i].len;
            while (n > 0 && raw[n - 1] == '\r')   /* Cut(l.TrimEnd('\r'), 400) */
                n--;
            n = mp_dg_fix(d->ln, raw, n > MOD_LINE_RAW ? MOD_LINE_RAW : n);
            if (i > b->skip[0])
                mp_dg_raw(w, ",", 1);
            mp_dg_scrubbed(w, d->ln, mp_dg_cut(d->ln, n, MP_DIAG_LINE_CHARS), &b->sc);
        }
        mp_dg_raw(w, "]", 1);
        break;
    case SET_GAME_LOG:
        mp_dg_raw(w, "[", 1);
        for (unsigned i = b->skip[1]; i < d->game_count; i++) {
            unsigned slot = (d->game_head + i) % MP_DIAG_GAME_LOG_LINES;
            if (i > b->skip[1])
                mp_dg_raw(w, ",", 1);
            mp_dg_scrubbed(w, d->game[slot], d->game_len[slot], &b->sc);
        }
        mp_dg_raw(w, "]", 1);
        break;
    case SET_RELAY:  /* after the cleaning, so the dotted version is not taken for an address */
        mp_dg_str(w, (const uint8_t *)d->version, strlen(d->version));
        break;
    case SET_OS:
#ifdef _WIN32
        mp_dg_lit(w, "\"Windows\"");
#else
        mp_dg_lit(w, "\"Linux\"");
#endif
        break;
    case SET_ROLE:
        mp_dg_lit(w, d->joiner ? "\"" MP_DIAG_JOINER "\"" : "\"" MP_DIAG_HOST "\"");
        break;
    default:
        at_text(d, b->now, at);
        mp_dg_str(w, (const uint8_t *)at, strlen(at));
        break;
    }
}

/* The report as the relay serializes it after Emit set its keys: a key that is there keeps its place, the others follow in
 * the relay's order. Returns the number of entries of a top-level list "pf". */
static unsigned build_report(build *b)
{
    const uint8_t *p = b->rep;
    mp_dg_w *w = &b->w;
    mp_dg_it it, pf;
    unsigned done = 0, npf = 0;
    int first = 1;
    w->n = 0;
    mp_dg_open(&it, p, mp_dg_ws(p, b->len, 0), b->len);
    mp_dg_raw(w, "{", 1);
    while (mp_dg_next(&it)) {
        int which = 0;
        if (!first)
            mp_dg_raw(w, ",", 1);
        first = 0;
        mp_dg_name(w, p, it.kf, it.kt, &b->sc);
        mp_dg_raw(w, ":", 1);
        while (which < SET_COUNT && !mp_dg_key_is(p, it.kf, it.kt, SETS[which]))
            which++;
        if (which < SET_COUNT) {
            set_value(b, which);
            done |= 1u << which;
        } else if (p[it.vf] == '[' && mp_dg_key_is(p, it.kf, it.kt, "pf")) {
            mp_dg_open(&pf, p, it.vf, it.vt);
            mp_dg_raw(w, "[", 1);
            for (npf = 0; mp_dg_next(&pf); npf++) {
                if (npf < b->skip[2])
                    continue;
                if (npf > b->skip[2])
                    mp_dg_raw(w, ",", 1);
                mp_dg_value(w, p, pf.vf, pf.vt, &b->sc);
            }
            mp_dg_raw(w, "]", 1);
        } else
            mp_dg_value(w, p, it.vf, it.vt, &b->sc);
    }
    for (int which = 0; which < SET_COUNT; which++) {
        if (done & 1u << which)
            continue;
        mp_dg_lit(w, first ? "\"" : ",\"");
        first = 0;
        mp_dg_lit(w, SETS[which]);
        mp_dg_lit(w, "\":");
        set_value(b, which);
    }
    mp_dg_raw(w, "}", 1);
    return npf;
}

/* The cleaned sum of the report in d->sb: its length; 0 when it is no string. */
static size_t clean_sum(build *b, const mp_json_val *sum)
{
    if (sum->type != MP_JSON_STRING)
        return 0;
    long k = mp_dg_unstr(b->sc.a, b->sc.cap, b->rep, sum->off, sum->off + sum->len);
    int m = k < 0 ? MP_E_FULL : mp_diag_scrub(b->sc.b, b->sc.c, b->sc.cap, b->sc.a, (size_t)k, b->sc.user, b->sc.ip, b->sc.code);
    if (m < 0)
        memcpy(b->sc.b, "<scrubbed>", (size_t)(m = 10));
    return (size_t)m;
}

/* Capped: while the report is over 64 KiB, half of the oldest mod log lines go, then game log lines, then pf entries; the last
 * resort is kind and sum only. The report is in d->out, its length is returned. */
static size_t build_capped(build *b, const mp_json_val *sum)
{
    mp_diag *d = b->d;
    unsigned count[3] = { d->nmod, d->game_count, 0 };
    char at[32];
    count[2] = build_report(b);
    for (int k = 0; k < 3; k++)
        while (b->w.n > MP_MAX_DIAG_REPORT_BYTES && count[k] > b->skip[k]) {
            unsigned left = count[k] - b->skip[k];
            b->skip[k] += left / 2 > 1 ? left / 2 : 1;
            (void)build_report(b);
        }
    if (b->w.n <= MP_MAX_DIAG_REPORT_BYTES)
        return b->w.n;
    mp_dg_w *w = &b->w;
    w->n = 0;
    mp_dg_lit(w, "{\"v\":1,\"kind\":");
    set_value(b, SET_KIND);
    mp_dg_lit(w, ",\"sum\":");
    if (sum->type == MP_JSON_NUMBER && mp_dg_steam_id(b->rep + sum->off, sum->len))
        mp_dg_str(w, (const uint8_t *)"<steamid>", 9);
    else if (sum->type == MP_JSON_NUMBER || sum->type == MP_JSON_TRUE || sum->type == MP_JSON_FALSE)   /* ToString(): the text as it came */
        mp_dg_str(w, b->rep + sum->off, sum->len > 200 ? 200 : sum->len);
    else {
        size_t n = clean_sum(b, sum);
        mp_dg_str(w, b->sc.b, mp_dg_cut(b->sc.b, n, 200));
    }
    mp_dg_lit(w, ",\"role\":");
    set_value(b, SET_ROLE);
    at_text(d, b->now, at);
    mp_dg_lit(w, ",\"at\":");
    mp_dg_str(w, (const uint8_t *)at, strlen(at));
    mp_dg_lit(w, ",\"trimmed\":true}");
    return w->n;
}

/* Emit: one report, if the rates allow it: saved, logged and (joiner) queued. 1 when it was saved. */
static int emit(mp_diag *d, const uint8_t *rep, size_t len)
{
    static const char *const names[] = { "kind", "sum" };
    mp_json_val v[2];
    char name[MP_REPORT_NAME_MAX];
    if (mp_json_check(rep, len, 0, names, 2, v) != MP_OK)
        return 0;
    uint64_t now = mp_rp_now(&d->env.r);
    unsigned kind = kind_of_val(rep, &v[0]), kept = 0, same = 0;
    if (kind == KIND_ENV)
        kind = KIND_OTHER;   /* only the relay's own probe may make this kind */
    /* the game's own WARN/ERROR lines have their own, smaller budget: changing texts must not starve the mod's reports */
    int game = kind == 4 || kind == 5;
    for (unsigned i = 0; i < d->ntimes; i++)
        if (d->times[i].at <= now && now - d->times[i].at <= HOUR_MS)
            d->times[kept++] = d->times[i];
    d->ntimes = kept;
    for (unsigned i = 0; i < kept; i++)
        same += d->times[i].game == game;
    if (same >= (game ? MP_DIAG_MAX_GAME_PER_HOUR : MP_DIAG_MAX_PER_HOUR) || !mp_gate_pass(&d->kind_gate[kind], now, MP_DIAG_KIND_MIN_MS))
        return 0;
    d->times[d->ntimes].at = now;
    d->times[d->ntimes++].game = game;
    if (!d->mod_read)
        read_mod_log(d);
    build b = { d, { d->out, sizeof d->out, 0 }, { d->sa, d->sb, d->sc, MP_DIAG_SCRATCH, d->user, d->ip, d->code }, rep, len, kind, { 0, 0, 0 }, now };
    size_t n = build_capped(&b, &v[1]);
    const char *role = d->joiner ? MP_DIAG_JOINER : MP_DIAG_HOST;
    if (save_logged(&d->env.r, role, kind, d->out, n, now, name) != MP_OK)
        return 0;
    report_line(d->env.r.log, "own report", kind, d->sb, clean_sum(&b, &v[1]));
    if (d->joiner) {
        unsigned slot = (d->qhead + d->qcount) % MP_DIAG_MAX_QUEUED;
        if (d->qcount == MP_DIAG_MAX_QUEUED)
            d->qhead = (d->qhead + 1) % MP_DIAG_MAX_QUEUED;   /* the oldest goes */
        else
            d->qcount++;
        int k = mp_codec_enc_diag(d->q[slot], sizeof d->q[slot], d->out, n);
        d->qlen[slot] = k > 0 ? (uint32_t)k : 0;
    }
    return 1;
}

int mp_diag_init(mp_diag *d, const mp_diag_env *env)
{
    if (!d || !env || !env->r.mp_dir || !env->r.data_dir)
        return MP_E_ARG;
    const char *version = env->version ? env->version : "", *user = env->user ? env->user : "";
    if (strlen(env->r.mp_dir) > MP_REPORT_DIR_MAX || strlen(env->r.data_dir) > MP_REPORT_DIR_MAX || strlen(version) >= sizeof d->version ||
        strlen(user) >= sizeof d->user)
        return MP_E_LIMIT;
    memset(d, 0, offsetof(mp_diag, seen));
    d->env = *env;
    memcpy(d->mp_dir, env->r.mp_dir, strlen(env->r.mp_dir) + 1);
    memcpy(d->data_dir, env->r.data_dir, strlen(env->r.data_dir) + 1);
    memcpy(d->version, version, strlen(version) + 1);
    memcpy(d->user, user, strlen(user) + 1);
    d->env.r.mp_dir = d->mp_dir;
    d->env.r.data_dir = d->data_dir;
    d->env.version = d->version;
    d->env.user = d->user;
    d->ip[0] = d->code[0] = 0;
    d->handled_out = d->log_off = -1;
    return MP_OK;
}

int mp_diag_poll(mp_diag *d)
{
    mp_diag_line reps[MP_DIAG_MOD_REPORTS];
    int saved = 0;
    if (!d || !d->known)
        return 0;
    unsigned nreps = take_mod_reports(d, reps);
    take_game_lines(d);
    if (!d->on)
        return 0;
    d->mod_read = 0;
    for (unsigned i = 0; i < nreps; i++)
        saved += emit(d, d->mod + reps[i].off, reps[i].len);
    for (unsigned i = 0; i < d->nsynth; i++)
        saved += emit(d, d->synth[i], d->synth_len[i]);
    return saved;
}

void mp_diag_tick(mp_diag *d)
{
    if (!d)
        return;
    uint64_t now = mp_rp_now(&d->env.r);
    if (d->has_poll && !mp_gate_elapsed(d->last_poll, now, MP_DIAG_POLL_MS))
        return;
    d->has_poll = 1;
    d->last_poll = now;
    (void)mp_diag_poll(d);
}

void mp_diag_session(mp_diag *d, const char *target)
{
    uint8_t h[MP_SHA256_BYTES];
    if (!d || !target)
        return;
    mp_sha256(h, target, strlen(target));
    if (d->has_session && memcmp(h, d->session, sizeof h) != 0)
        d->qcount = 0;
    memcpy(d->session, h, sizeof h);
    d->has_session = 1;
}

int mp_diag_try_send(mp_diag *d, int (*send)(void *ctx, const uint8_t *pkt, size_t len), void *ctx)
{
    if (!d || !send)
        return 0;
    uint64_t now = mp_rp_now(&d->env.r);
    if (!d->on || d->qcount == 0 || (d->has_sent && !mp_gate_elapsed(d->last_sent, now, MP_DIAG_SEND_MIN_MS)))
        return 0;
    int r = d->qlen[d->qhead] ? send(ctx, d->q[d->qhead], d->qlen[d->qhead]) : MP_OK;
    if (r != MP_OK) {
        if (r != MP_E_AGAIN && mp_gate_pass(&d->send_err, now, 60000u))
            mp_logf(d->env.r.log, MP_LOG_ERROR, "[DIAG] Sending a diag report failed, will retry (further errors are not logged for a minute): %s",
                    mp_err_name(r));
        return 0;
    }
    d->qhead = (d->qhead + 1) % MP_DIAG_MAX_QUEUED;
    d->qcount--;
    d->has_sent = 1;
    d->last_sent = now;
    return 1;
}
