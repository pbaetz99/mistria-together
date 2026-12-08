/* Diag reports, see diag.h. Not built yet: the tests in tests/test_diag.c come first. */
#include "diag.h"
#include "mp_err.h"

int mp_diag_init(mp_diag *d, const mp_diag_env *env) { (void)d; (void)env; return MP_E_STATE; }
int mp_diag_poll(mp_diag *d) { (void)d; return 0; }
void mp_diag_tick(mp_diag *d) { (void)d; }
void mp_diag_session(mp_diag *d, const char *target) { (void)d; (void)target; }
int mp_diag_try_send(mp_diag *d, int (*send)(void *ctx, const uint8_t *pkt, size_t len), void *ctx) { (void)d; (void)send; (void)ctx; return 0; }
int mp_diag_save(const mp_report_env *env, const char *role, const char *kind, const uint8_t *json, size_t len, uint64_t wall_ms, char *name)
{
    (void)env; (void)role; (void)kind; (void)json; (void)len; (void)wall_ms; (void)name;
    return MP_E_STATE;
}
int mp_diag_save_partner(const mp_report_env *env, const mp_packet *pkt, uint64_t wall_ms, uint8_t *work, size_t work_len, char *name)
{
    (void)env; (void)pkt; (void)wall_ms; (void)work; (void)work_len; (void)name;
    return MP_E_STATE;
}
int mp_diag_scrub(uint8_t *dst, uint8_t *tmp, size_t cap, const uint8_t *src, size_t n, const char *user, const char *ip, const char *code)
{
    (void)dst; (void)tmp; (void)cap; (void)src; (void)n; (void)user; (void)ip; (void)code;
    return MP_E_STATE;
}
