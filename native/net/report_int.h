/* Shared by crash.c and diag.c only: paths, the injectable clock and file times, bounded file reads, report names, pruning. */
#ifndef MP_REPORT_INT_H
#define MP_REPORT_INT_H
#include "crash.h"
#include "mp_err.h"
#include "plat_fs.h"
#include <string.h>

#define MP_TICKS_UNIX_EPOCH 621355968000000000ll   /* .NET ticks (100 ns since 0001-01-01) at 1970-01-01 */
#define MP_RP_PRUNE_ROUNDS  64u                    /* reports removed by one save at most; the rest goes with the next */

/* dir + "/" + name (one trailing separator of dir is dropped): MP_OK or MP_E_LIMIT */
int      mp_rp_path(char *out, size_t cap, const char *dir, const char *name);
uint64_t mp_rp_now(const mp_report_env *e);
int      mp_rp_local(const mp_report_env *e, uint64_t wall_ms, plat_local *out);
int      mp_rp_stamp(const mp_report_env *e, const char *path, plat_stamp *out);
int64_t  mp_rp_ticks_of_ns(int64_t unix_ns);
int64_t  mp_rp_ticks_of_ms(uint64_t unix_ms);
/* CrashReporter.ReadAsync: up to cap bytes from the start, or the last cap bytes with tail. Length, MP_E_AGAIN (missing), MP_E_IO. */
long     mp_rp_read(const char *path, int tail, uint8_t *buf, size_t cap);
/* A tail read that filled its buffer (n == cap) may start inside a key or a salt: the length of the hex run at its start, which
 * the caller leaves out. 0 when the read was not cut. */
size_t   mp_rp_hex_start(const uint8_t *p, size_t n, size_t cap);
int      mp_rp_ends(const char *s, const char *suffix);
const char *mp_rp_find(const char *s, const char *needle);
/* "yyyyMMdd-HHmmss" of the local time (16 bytes with NUL) */
int      mp_rp_time_name(const mp_report_env *e, uint64_t wall_ms, char out[16]);
/* The first free name "<stem>.json", "<stem>-1.json", ... in dir: MP_OK and name without ".json", or MP_E_IO. */
int      mp_rp_free_name(const char *dir, const char *stem, char *name, size_t cap);
/* Keeps the `keep` greatest *.json names of dir that start with head (or NULL) and contain mid (or NULL); the order is by the
 * name without ".json" (stem_order, CrashReportStore) or with it (DiagReportStore). */
void     mp_rp_prune(const char *dir, const char *head, const char *mid, unsigned keep, int stem_order);

#endif
