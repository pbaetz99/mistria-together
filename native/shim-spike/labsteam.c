/*
 * labsteam.c - LAB AND TESTS ONLY (plan S17b). The lab double labfake_msgs.c as the net part's Steam API (../net/sess.h,
 * mp_net_steam_source), set up from the environment variable MT_LAB_STEAM:
 *   <dir>|<id>|<name>[|<friend id>:<friend name>:<app>[,<friend id>:<friend name>:<app>...]]
 * <dir> is the folder of the lab nodes' sockets (one per id, shared by every node of the lab); ids are small numbers, never real
 * SteamIDs. Built into libmpnet_lab.so (net_main.c with -DMP_LAB_STEAM, make -C ../net libmpnet_lab.so) for two lab games, and
 * included by ../net/tests/test_session.c for the C# mixed test. Never in a shipped build.
 */
#include "labfake_msgs.c"
#include "../net/mpnet.h"
#include <stdlib.h>

static mp_labfake g_lab_lf;
static mp_steam_api g_lab_api;

/* the next field of s up to sep (or the end) into out; s moves past it. 0 when it does not fit */
static int lab_field(const char **s, char sep, char *out, size_t cap)
{
    const char *e = strchr(*s, sep);
    size_t n = e ? (size_t)(e - *s) : strlen(*s);
    if (n >= cap)
        return 0;
    memcpy(out, *s, n);
    out[n] = 0;
    *s += n + (e ? 1 : 0);
    return 1;
}

const mp_steam_api *mp_lab_steam(const mp_host *host)
{
    const char *cfg = getenv("MT_LAB_STEAM");
    char dir[90], id[24], name[64], fr[64];
    mp_labfake_friend f[LF_FRIENDS];
    unsigned nf = 0;
    if (!cfg || !lab_field(&cfg, '|', dir, sizeof dir) || !lab_field(&cfg, '|', id, sizeof id) || !lab_field(&cfg, '|', name, sizeof name))
        return NULL;
    while (*cfg && nf < LF_FRIENDS && lab_field(&cfg, ',', fr, sizeof fr)) {
        const char *p = fr;
        char fid[24], fname[64], app[16];
        if (!lab_field(&p, ':', fid, sizeof fid) || !lab_field(&p, ':', fname, sizeof fname) || !lab_field(&p, ':', app, sizeof app))
            return NULL;
        f[nf].id = strtoull(fid, NULL, 10);
        snprintf(f[nf].name, sizeof f[nf].name, "%s", fname);
        f[nf].app = (uint32_t)strtoul(app, NULL, 10);
        nf++;
    }
    if (mp_labfake_open(&g_lab_lf, dir, strtoull(id, NULL, 10), name, MP_STEAM_GAME_APP, f, nf, &g_lab_api) != MP_OK) {
        if (host)
            mp_logf(&host->log, MP_LOG_ERROR, "[NET] lab Steam double could not start");
        return NULL;
    }
    if (host)
        mp_logf(&host->log, MP_LOG_INFO, "[NET] lab Steam double up (no real Steam)");
    return &g_lab_api;
}
