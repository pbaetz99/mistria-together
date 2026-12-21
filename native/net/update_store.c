/* The small files of the update store: attempts.txt (failed tries per bundle id), mp_update.json (the status the mod reads) and
 * the id check they share. Split from update.c, see update.h. */
#include "update_int.h"
#include "mp_err.h"
#include <string.h>

#define ATT MP_UPDATE_ATTEMPT_ROWS

int mp_upd_is_id(const char *s)
{
    size_t i;
    for (i = 0; i < MP_UPD_ID_HEX; i++)
        if (!((s[i] >= '0' && s[i] <= '9') || (s[i] >= 'a' && s[i] <= 'f')))
            return 0;
    return s[i] == 0;
}

/* attempts.txt: "<id> <tries>" per line, oldest first, at most ATT lines */
typedef struct att_row { char id[MP_UPD_ID_HEX + 1]; int n; } att_row;

static int attempts_load(const mp_update *u, att_row *rows)
{
    char p[PLAT_PATH_MAX], buf[2048];   /* a longer file than 16 rows is read in part */
    long len;
    int count = 0;
    if (mp_upd_path_of(p, u, "attempts.txt") != MP_OK || (len = plat_file_read(p, buf, sizeof buf - 1)) <= 0)
        return 0;
    buf[len] = 0;
    for (const char *s = buf; *s && count < (int)ATT;) {
        const char *eol = strchr(s, '\n');
        size_t l = eol ? (size_t)(eol - s) : strlen(s);
        if (l >= MP_UPD_ID_HEX + 2 && l <= MP_UPD_ID_HEX + 5 && s[MP_UPD_ID_HEX] == ' ') {
            int n = 0;
            size_t i;
            for (i = MP_UPD_ID_HEX + 1; i < l && s[i] >= '0' && s[i] <= '9'; i++)
                n = n * 10 + (s[i] - '0');
            memcpy(rows[count].id, s, MP_UPD_ID_HEX);
            rows[count].id[MP_UPD_ID_HEX] = 0;
            if (i == l && mp_upd_is_id(rows[count].id)) {
                rows[count].n = n;
                count++;
            }
        }
        s += l + (eol ? 1 : 0);
        if (!eol)
            break;
    }
    return count;
}

int mp_upd_attempts_get(const mp_update *u, const char *id)
{
    att_row rows[ATT];
    int n = attempts_load(u, rows);
    for (int i = 0; i < n; i++)
        if (strcmp(rows[i].id, id) == 0)
            return rows[i].n;
    return 0;
}

void mp_upd_attempts_bump(mp_update *u, const char *id)
{
    att_row rows[ATT + 1];
    char p[PLAT_PATH_MAX], text[(ATT + 1) * 80];
    int n = attempts_load(u, rows), at = -1, k = 0;
    for (int i = 0; i < n; i++)
        if (strcmp(rows[i].id, id) == 0)
            at = i;
    if (at < 0) {
        memcpy(rows[n].id, id, MP_UPD_ID_HEX + 1);
        rows[n].n = 0;
        at = n++;
    }
    rows[at].n++;
    for (int i = n > (int)ATT ? n - (int)ATT : 0; i < n; i++)
        k += snprintf(text + k, sizeof text - (size_t)k, "%s %d\n", rows[i].id, rows[i].n);
    if (mp_upd_path_of(p, u, "attempts.txt") == MP_OK && plat_file_write_atomic(p, text, (size_t)k, 0) != MP_OK)
        WARN(u, "could not write attempts.txt");
}

/* ---- mp_update.json for the mod ---- */

static void utc_text(uint64_t wall_ms, char out[24])
{
    int64_t secs = (int64_t)(wall_ms / 1000), days = secs / 86400, rem = secs % 86400;
    int64_t z = days + 719468, era = (z >= 0 ? z : z - 146096) / 146097;
    int64_t doe = z - era * 146097, yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int64_t y = yoe + era * 400, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153;
    int64_t d = doy - (153 * mp + 2) / 5 + 1, m = mp < 10 ? mp + 3 : mp - 9;
    snprintf(out, 24, "%04d-%02d-%02dT%02d:%02d:%02dZ", (int)(y + (m <= 2)), (int)m, (int)d, (int)(rem / 3600), (int)(rem % 3600 / 60), (int)(rem % 60));
}

void mp_upd_json_escape(char *dst, size_t cap, const char *s)
{
    size_t k = 0;
    for (; *s && k + 3 < cap; s++) {
        if (*s == '"' || *s == '\\')
            dst[k++] = '\\';
        dst[k++] = *s;
    }
    dst[k] = 0;
}

/* The same text is not written again ("at" is left out of the comparison: a write is only news when something else changed). */
void mp_upd_status_write(mp_update *u, const char *state, int64_t seq, const char *version, int mod_changed, int progress)
{
    char ver[140], text[MP_UPDATE_STATUS_MAX], full[MP_UPDATE_STATUS_MAX + 40], at[24];
    mp_upd_json_escape(ver, sizeof ver, version);
    int n = snprintf(text, sizeof text, "{\"state\":\"%s\",\"seq\":%lld,\"version\":\"%s\",\"mod_changed\":%s,\"progress\":%d,\"why\":\"\","
                     "\"game_started_during\":false}", state, (long long)seq, ver, mod_changed ? "true" : "false", progress);
    if (n < 0 || (size_t)n >= sizeof text || strcmp(text, u->last_status) == 0)
        return;
    utc_text(plat_wall_ms(), at);
    int k = snprintf(full, sizeof full, "%.*s,\"at\":\"%s\"}", n - 1, text, at);
    if (k > 0 && (size_t)k < sizeof full && plat_file_write_atomic(u->env.status_path, full, (size_t)k, 0) == MP_OK)
        memcpy(u->last_status, text, (size_t)n + 1);
}
