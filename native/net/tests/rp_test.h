/* Shared by test_snapshot.c, test_crash.c and test_diag.c: a private folder with a momi_mp folder in it, a clock the test moves,
 * file write times the test sets (the C# tests use File.SetLastWriteTimeUtc; here the stamp call of the env is replaced), and a
 * few file helpers on plat.h, so the same tests build for Linux and for the freestanding Windows build. */
#ifndef RP_TEST_H
#define RP_TEST_H
#include "../crash.h"
#include "../mp_err.h"
#include "../plat_fs.h"
#include "mp_test.h"
#include "t_os.h"
#include <stdlib.h>

#define RP_T0 1796587200000ull   /* 2026-12-06 20:00:00 UTC, the start of the C# tests */

static char ROOT[300], MP[340];
static uint64_t NOW = RP_T0;     /* wall clock in ms */
static int OFF_MIN = 60;         /* local time is UTC+1 unless a golden line says otherwise */
static struct { char path[420]; int64_t ns; } FM[16];
static unsigned NFM;
static char LOGS[64][MP_LOG_LINE_MAX];
static unsigned NLOGS;

static uint64_t f_now(void *c) { (void)c; return NOW; }

static int f_local(void *c, uint64_t ms, plat_local *o)   /* civil_from_days, Howard Hinnant */
{
    (void)c;
    int64_t s = (int64_t)(ms / 1000u) + OFF_MIN * 60, z = s / 86400 + 719468, rem = s % 86400;
    int64_t era = z / 146097;
    unsigned doe = (unsigned)(z - era * 146097), yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153, m = mp < 10 ? mp + 3 : mp - 9;
    *o = (plat_local){ (uint16_t)((int64_t)yoe + era * 400 + (m <= 2)), (uint8_t)m, (uint8_t)(doy - (153 * mp + 2) / 5 + 1),
                       (uint8_t)(rem / 3600), (uint8_t)(rem % 3600 / 60), (uint8_t)(rem % 60), (int16_t)OFF_MIN };
    return MP_OK;
}

static int f_stamp(void *c, const char *path, plat_stamp *out)
{
    (void)c;
    int r = plat_file_stamp(path, out);
    for (unsigned i = 0; r == MP_OK && i < NFM; i++)
        if (strcmp(FM[i].path, path) == 0)
            out->mtime_ns = FM[i].ns;
    return r;
}

/* File.SetLastWriteTimeUtc for the code under test */
static inline void set_mtime(const char *path, uint64_t ms)
{
    unsigned i = 0;
    while (i < NFM && strcmp(FM[i].path, path) != 0)
        i++;
    if (i == NFM && NFM < 16)
        NFM++;
    if (i < 16) {
        snprintf(FM[i].path, sizeof FM[i].path, "%s", path);
        FM[i].ns = (int64_t)ms * 1000000;
    }
}

static void log_sink(void *c, int level, const char *line)
{
    (void)c;
    (void)level;
    if (NLOGS < 64)
        snprintf(LOGS[NLOGS++], MP_LOG_LINE_MAX, "%s", line);
}
static const mp_log LOG = { log_sink, NULL, MP_LOG_INFO };

static const char *P(const char *dir, const char *name)   /* dir/name in one of four rotating buffers */
{
    static char buf[4][520];
    static unsigned k;
    char *b = buf[k++ % 4];
    snprintf(b, 520, "%s/%s", dir, name);
    return b;
}

static void put(const char *path, const void *data, size_t n) { MP_CHECK(plat_file_write_atomic(path, n ? data : "", n, 0) == MP_OK); }
static inline void puts_(const char *path, const char *text) { put(path, text, strlen(text)); }
static inline long get(const char *path, void *buf, size_t cap) { return plat_file_read(path, buf, cap); }
static inline int file_is(const char *path, const char *text)
{
    static char b[4096];
    long n = get(path, b, sizeof b);
    return n == (long)strlen(text) && memcmp(b, text, (size_t)n) == 0;
}

static struct { const char *part; unsigned n; char last[PLAT_FS_NAME_MAX]; } CNT;
static void cnt_cb(void *c, const char *name)
{
    (void)c;
    if (!CNT.part || t_strstr(name, CNT.part)) {
        CNT.n++;
        snprintf(CNT.last, sizeof CNT.last, "%s", name);
    }
}
/* how many entries of dir have part in their name (NULL: all); CNT.last is one of them */
static inline unsigned count(const char *dir, const char *part)
{
    CNT.part = part;
    CNT.n = 0;
    CNT.last[0] = 0;
    (void)plat_fs_list(dir, cnt_cb, NULL);
    return CNT.n;
}

/* a fresh ROOT with ROOT/momi_mp; the clock, the write times and the log lines start over */
static void fresh(void)
{
    if (ROOT[0])
        (void)plat_fs_remove_tree(ROOT);
    MP_CHECK(t_tmpdir(ROOT, sizeof ROOT) == 0);
    snprintf(MP, sizeof MP, "%s/momi_mp", ROOT);
    MP_CHECK(t_mkdir(MP) == 0);
    NOW = RP_T0;
    OFF_MIN = 60;
    NFM = 0;
    NLOGS = 0;
}

static inline mp_report_env renv(void) { return (mp_report_env){ MP, ROOT, f_now, f_local, f_stamp, NULL, &LOG }; }

static inline FILE *golden_open(void)
{
    FILE *f = fopen("tests/golden/diag.txt", "r");
    MP_CHECK(f != NULL);
    return f;
}

#endif
