/* The two exports of the net part (mpnet.h) and its one net thread (plan docs/PLAN-V6-INPROCESS.md 1.2 and 1.3, S17).
 * mpnet_start checks the loader's mp_host, takes all memory once (plat_mem_take: the session, both channels' state, the UDP
 * transport, the reports, the update store), sets the modules up and starts the thread "mp-net". The thread runs mp_sess_tick
 * and sleeps on the open sockets for at most NET_TICK_MS. mpnet_stop asks it to end (Bye, status "stopped", secrets wiped) and
 * waits for it at most timeout_ms.
 *
 * Old relay (plan 1.3, step S17 rule 1): on Windows the net part takes the relay's two named mutexes (InstanceLock.cs, 4.x name
 * first). While a relay holds them the net part stays off the network and says old_relay_running; it asks again every
 * LOCK_RETRY_MS, so a relay in its guard state (S44: it read shim_state and let go) does not hold it up.
 *
 * The update module looks at GitHub at the start and every 15 minutes in its own thread (update.h, AP-23) in the channel of this installation or
 * the one the menu asks for; the install step runs after the game ended in a helper the loader starts (install_helper_win.c, README "Install on Windows"). The Steam transport (steam.c)
 * runs over the API mp_net_steam_source names (S12b: the game's flat API; tests and lab: the lab double); without one a Steam
 * host or join reports steam_off.
 *
 * README rule 4 has one exception here: g_net, the pointer mpnet_stop needs (the export has no context argument). */
#include "mpnet.h"
#include "crypto.h"
#include "mp_err.h"
#include "monocypher.h"
#include "chan_dual.h"
#include "https.h"
#include "sess.h"
#include "steam_flat.h"
#include "udp_lnl.h"
#include <string.h>
#ifdef MP_LAB_UPDATE
#include <stdlib.h>
#endif

#ifndef MP_NET_VERSION
#define MP_NET_VERSION "1.0.0-beta15.1"
#endif
#define NET_TICK_MS    10u     /* MP_FILES_POLL_MS: the file channel is looked at this often */
#define LOCK_RETRY_MS  2000u
#define OFF_LOOK_MS    1000u   /* the menu's switch "Automatic updates" (updates_want) is looked at this often */
#define USER_MAX       128u

typedef struct mp_net {
    const mp_host *host;
    plat_mutex mu;
    plat_cond cv;
    int stop, done;                        /* under mu */
    plat_named_lock lock[2];
    int locked, lock_told;
    uint64_t lock_at, off_at;
    mp_files files;
    mp_ch ch, ch_file, ch_mem;
    struct { mp_file_ch f; mp_mem_ch m; mp_dual_ch d; } chs;   /* S16b: memory by default, the files as fallback (chan_dual.h) */
    mp_guard guard;
    mp_transport udp, steam;
    mp_report_env rep;
    mp_diag_env denv;
    mp_update upd;
    mp_crash_rep crash;
    mp_diag diag;
    int has_upd, has_crash, has_diag;
    char game_dir[PLAT_PATH_MAX];          /* the folder above momi_mp: error_log.json, log.txt */
    char user[USER_MAX];
    char upd_dir[PLAT_PATH_MAX], upd_status[PLAT_PATH_MAX];
    char lock_name[2][64];
    uint8_t diag_work[MP_DIAG_PARTNER_WORK];
    mp_sess sess;
} mp_net;

static mp_net *g_net;

#ifdef MP_LAB_STEAM
const mp_steam_api *mp_lab_steam(const mp_host *host);   /* ../shim-spike/labsteam.c, lab build only */
static mp_net_steam_src g_steam_src = mp_lab_steam;
#else
static mp_net_steam_src g_steam_src = mp_steam_flat_source;   /* second exception to README rule 4: tests may replace it before mpnet_start */
#endif

void mp_net_steam_source(mp_net_steam_src src) { g_steam_src = src; }

/* the OS user name as the home path shows it ("/home/<u>/", "\Users\<u>\"): what crash and diag reports remove (I8);
 * shortcut: taken from the data folder, not asked of the OS; a folder outside the home leaves it empty (home rules still apply) */
static void user_from_dir(const char *dir, char *out)
{
    static const char *const marks[] = { "/home/", "\\home\\", "\\Users\\", "/Users/" };
    out[0] = 0;
    for (unsigned m = 0; m < sizeof marks / sizeof marks[0]; m++) {
        size_t ml = strlen(marks[m]);
        const char *p = dir;
        while (*p && strncmp(p, marks[m], ml) != 0)   /* no strstr in the freestanding Windows build */
            p++;
        if (!*p)
            continue;
        p += ml;
        size_t n = 0;
        while (p[n] && p[n] != '/' && p[n] != '\\' && n < USER_MAX - 1)
            n++;
        if (p[n] == '/' || p[n] == '\\') {
            memcpy(out, p, n);
            out[n] = 0;
            return;
        }
    }
}

/* InstanceLock: "Global\<prefix>-" + the first 16 upper-case hex characters of SHA-256 of the full folder path, upper-cased on
 * Windows (ToUpperInvariant: plat_upper_invariant). shortcut: the path is not made full (no "..", 8.3 names): the loader hands an
 * absolute data_dir, upgrade if a relative one shows up. */
static void lock_names(mp_net *n, const char *dir)
{
    static const char *const prefix[2] = { "Global\\MomiMpRelay-", "Global\\mt-relay-" };
    static const char hex[] = "0123456789ABCDEF";
    char raw[MPNET_DATA_DIR_MAX + 1], path[3 * MPNET_DATA_DIR_MAX + 1];   /* upper case may take more UTF-8 bytes */
    uint8_t h[MP_SHA256_BYTES];
    size_t k = 0;
    for (; dir[k] && k < MPNET_DATA_DIR_MAX; k++)
        raw[k] = dir[k] == '/' ? '\\' : dir[k];
    while (k > 0 && raw[k - 1] == '\\')
        k--;
    raw[k] = 0;
    if (plat_upper_invariant(raw, path, sizeof path) != MP_OK)
        for (size_t i = 0; i <= k; i++)   /* too long or not UTF-8: ASCII letters only, as before */
            path[i] = raw[i] >= 'a' && raw[i] <= 'z' ? (char)(raw[i] - 'a' + 'A') : raw[i];
    mp_sha256(h, path, strlen(path));
    for (unsigned i = 0; i < 2; i++) {
        size_t p = strlen(prefix[i]);
        memcpy(n->lock_name[i], prefix[i], p);
        for (unsigned b = 0; b < 8; b++) {
            n->lock_name[i][p + 2 * b] = hex[h[b] >> 4];
            n->lock_name[i][p + 2 * b + 1] = hex[h[b] & 15];
        }
        n->lock_name[i][p + 16] = 0;
    }
}

static int take_locks(mp_net *n)
{
    for (unsigned i = 0; i < 2; i++)
        if (plat_named_lock_take(&n->lock[i], n->lock_name[i]) != MP_OK) {
            while (i-- > 0)
                plat_named_lock_give(&n->lock[i]);
            return 0;
        }
    return 1;
}

static int stopping(mp_net *n)
{
    plat_mutex_lock(&n->mu);
    int s = n->stop;
    plat_mutex_unlock(&n->mu);
    return s;
}

static void net_thread(void *arg)
{
    mp_net *n = arg;
    plat_sock socks[PLAT_WAIT_MAX_SOCKS];
    while (!stopping(n)) {
        uint64_t now = plat_mono_ms();
        unsigned k = 0;
        if (!n->locked && now >= n->lock_at) {
            n->locked = take_locks(n);
            n->lock_at = now + LOCK_RETRY_MS;
            (void)mp_status_reason(&n->files, n->locked ? NULL : "old_relay_running");
            if (!n->locked && !n->lock_told)   /* once, not every LOCK_RETRY_MS */
                mp_logf(&n->host->log, MP_LOG_INFO, "[NET] An old relay is running for this folder; co-op stays off until it ends.");
            n->lock_told = !n->locked;
        }
        if (n->locked) {
            if (n->has_upd && now >= n->off_at) {
                mp_update_off(&n->upd, mp_update_off_wanted(n->host->data_dir));
                n->off_at = now + OFF_LOOK_MS;
            }
            mp_sess_tick(&n->sess, now);
            k = mp_sess_socks(&n->sess, socks, PLAT_WAIT_MAX_SOCKS);
        } else {
            mp_status_tick(&n->files, now);
        }
        (void)plat_udp_wait(socks, k, NET_TICK_MS);
    }
    if (n->locked && n->has_upd)   /* switched off right before the game ended: the loader looks at staged.json next */
        mp_update_off(&n->upd, mp_update_off_wanted(n->host->data_dir));
    if (n->locked)   /* never ran: remote.json is the old relay's */
        mp_sess_stop(&n->sess);
    mp_steam_flat_stop();   /* S12b, after the transport: a session it never read is open too (steam_flat.h) */
    (void)mp_status_set(&n->files, "stopped", "off", 0, NULL);
    (void)mp_status_reason(&n->files, "net_stopped");
    (void)mp_status_write(&n->files);
    /* the join code lives in the session, mp_auto, the channel's last control and the diag state */
    mp_sess_wipe(&n->sess);
    crypto_wipe(&n->chs, sizeof n->chs);
    if (n->has_diag)
        crypto_wipe(&n->diag, sizeof n->diag);
    for (unsigned i = 2; i-- > 0;)
        plat_named_lock_give(&n->lock[i]);
    plat_mutex_lock(&n->mu);
    n->done = 1;
    plat_cond_broadcast(&n->cv);
    plat_mutex_unlock(&n->mu);
}

static int host_ok(const mp_host *h)
{
    if (!h->steam_sym || !h->steam_enter || !h->steam_leave || !h->cb_take || !h->data_dir)
        return MP_E_ARG;
    if ((h->chan_take == NULL) != (h->chan_put == NULL) || (h->chan_take == NULL) != (h->chan_msg_max == 0))
        return MP_E_ARG;
    size_t k = 0;
    while (k <= MPNET_DATA_DIR_MAX && h->data_dir[k])
        k++;
    return k == 0 ? MP_E_ARG : k > MPNET_DATA_DIR_MAX ? MP_E_LIMIT : MP_OK;
}

static uint64_t upd_mono(void *ctx) { (void)ctx; return plat_mono_ms(); }
static int upd_fetch(void *ctx, const char *url, const char *path, uint64_t max, int exact, void (*progress)(void *, uint64_t), void *pctx,
                     const int *cancel)
{
    (void)ctx;
    return mp_https_get(url, path, max, exact, progress, pctx, cancel);
}

/* first word of momi_mp/<name>, lower case ASCII; "" when there is none */
static void first_word(const mp_net *n, const char *name, char *out, size_t cap)
{
    char p[PLAT_PATH_MAX], t[80];
    long k;
    size_t i = 0;
    out[0] = 0;
    if (mp_files_path(&n->files, name, "", p) != MP_OK || (k = plat_file_read(p, t, sizeof t - 1)) <= 0)
        return;
    t[k] = 0;
    while (t[i] > ' ' && i + 1 < cap) {
        out[i] = t[i] >= 'A' && t[i] <= 'Z' ? (char)(t[i] + 32) : t[i];
        i++;
    }
    out[i] = 0;
}

/* U-2: the channel the menu asks for (channel_want, written by the mod) when it names one (not on a stable installation), else the installation's (the marker
 * channel that beta.sh and Beta.ps1 write: "beta <version>"; no marker is stable) */
static const char *update_channel(const mp_net *n)
{
    char w[16], m[16];
    first_word(n, "channel", m, sizeof m);
    if (strcmp(m, "stable") == 0)
        return "stable";   /* a stable installation never follows a wish for the beta (a leftover or hand-made channel_want) */
    first_word(n, "channel_want", w, sizeof w);
    if (strcmp(w, "beta") == 0 || strcmp(w, "stable") == 0)
        return strcmp(w, "beta") == 0 ? "beta" : "stable";
    return strcmp(m, "beta") == 0 ? "beta" : "stable";
}

const char *mp_net_version(void) { return MP_NET_VERSION; }   /* for the install helper (install_helper_win.c) */

/* the optional modules: one that cannot start leaves the session without it, never without co-op */
static void start_modules(mp_net *n, const mp_host *h)
{
    const char *dir = h->data_dir;
    size_t k = strlen(dir);
    while (k > 0 && dir[k - 1] != '/' && dir[k - 1] != '\\')
        k--;
    memcpy(n->game_dir, dir, k > 0 ? k - 1 : 0);
    n->game_dir[k > 0 ? k - 1 : 0] = 0;
    user_from_dir(dir, n->user);
    n->rep.mp_dir = dir;
    n->rep.data_dir = n->game_dir[0] ? n->game_dir : dir;
    n->rep.log = &h->log;
    n->has_crash = mp_crash_init(&n->crash, &n->rep, n->user) == MP_OK;
    n->denv.r = n->rep;
    n->denv.version = MP_NET_VERSION;
    n->denv.user = n->user;
    n->has_diag = mp_diag_init(&n->diag, &n->denv) == MP_OK;
    mp_update_env ue;
    memset(&ue, 0, sizeof ue);
    if (mp_files_path(&n->files, "update", "", n->upd_dir) == MP_OK && mp_files_path(&n->files, "mp_update.json", "", n->upd_status) == MP_OK) {
        ue.dir = n->upd_dir;
        ue.status_path = n->upd_status;
        ue.channel = update_channel(n);
        ue.running_version = MP_NET_VERSION;
        ue.pub = mp_update_key;
#ifdef MP_LAB_UPDATE
        ue.base_url = getenv("MT_LAB_UPDATE_BASE");   /* LAB ONLY: the GitHub stand-in */
#endif
        ue.fetch = upd_fetch;
        ue.mono_ms = upd_mono;
        ue.log = &h->log;
        n->has_upd = mp_update_init(&n->upd, &ue) == MP_OK;
    }
    if (!n->has_crash || !n->has_diag || !n->has_upd)
        mp_logf(&h->log, MP_LOG_WARN, "[NET] Running without%s%s%s.", n->has_crash ? "" : " crash reports", n->has_diag ? "" : " diag reports",
                n->has_upd ? "" : " updates");
}

MPNET_EXPORT int mpnet_start(const mp_host *host)
{
    if (!host)
        return MP_E_ARG;
    if (host->abi != MPNET_ABI)
        return MP_E_ABI;
    int r = host_ok(host);
    if (r != MP_OK)
        return r;
    if (g_net)
        return MP_E_STATE;
    if (plat_net_init() != MP_OK)
        return MP_E_FULL;
    mp_net *n = plat_mem_take(sizeof *n);
    if (!n)
        return MP_E_FULL;
    n->host = host;
    const char *chan = host->chan_take ? "mem" : "file";
    if (mp_files_init(&n->files, host->data_dir, plat_wall_ms(), chan) != MP_OK || mp_status_inproc(&n->files, MP_NET_VERSION) != MP_OK)
        return MP_E_ARG;
    if ((r = mp_file_ch_init(&n->chs.f, &n->ch_file, &n->files)) != MP_OK)
        return r;
    int has_mem = host->chan_take &&
              mp_mem_ch_init(&n->chs.m, &n->ch_mem, host->ctx, host->chan_take, host->chan_put, host->chan_msg_max) == MP_OK;
    if (host->chan_take && !has_mem)
        mp_logf(&host->log, MP_LOG_WARN, "[NET] The memory channel did not start: files only.");
    if ((r = mp_dual_ch_init(&n->chs.d, &n->ch, &n->ch_file, has_mem ? &n->ch_mem : NULL, &n->files, &host->log)) != MP_OK)
        return r;
    chan = n->ch.name;
    uint64_t seed;
    if (plat_random(&seed, sizeof seed) != MP_OK)
        return MP_E_RANDOM;
    mp_guard_init(&n->guard, &host->log, seed, 0);
    mp_udp_cfg uc;
    mp_udp_cfg_default(&uc);
    uc.log = &host->log;
    uc.guard = &n->guard;
    size_t um = mp_udp_mem_bytes(&uc);
    void *mem = um ? plat_mem_take(um) : NULL;
    if (!mem || mp_udp_init(&n->udp, mem, um, &uc) != MP_OK)
        return MP_E_FULL;
    const mp_steam_api *api = g_steam_src ? g_steam_src(host) : NULL;
    if (api) {
        mp_steam_cfg stc;
        mp_steam_cfg_default(&stc);
        stc.log = &host->log;
        stc.api = api;
        stc.guard = &n->guard;
        size_t sm = mp_steam_mem_bytes(&stc);
        void *smem = sm ? plat_mem_take(sm) : NULL;
        if (!smem || mp_steam_init(&n->steam, smem, sm, &stc) != MP_OK)
            api = NULL;   /* co-op over the network still works; Steam reports steam_off */
    }
    start_modules(n, host);
    mp_sess_cfg sc;
    memset(&sc, 0, sizeof sc);
    sc.log = &host->log;
    sc.files = &n->files;
    sc.ch = &n->ch;
    sc.udp = &n->udp;
    sc.steam = api ? &n->steam : NULL;
    sc.steam_api = api;
    sc.upd = n->has_upd ? &n->upd : NULL;
    sc.crash = n->has_crash ? &n->crash : NULL;
    sc.diag = n->has_diag ? &n->diag : NULL;
    sc.rep = &n->rep;
    sc.diag_work = n->diag_work;
    if ((r = mp_sess_init(&n->sess, &sc)) != MP_OK)
        return r;
    lock_names(n, host->data_dir);
    if (plat_mutex_init(&n->mu) != MP_OK || plat_cond_init(&n->cv) != MP_OK)
        return MP_E_FULL;
    g_net = n;
    if (plat_thread_start(net_thread, n) != MP_OK) {
        g_net = NULL;
        return MP_E_FULL;
    }
    mp_logf(&host->log, MP_LOG_INFO, "[NET] Net part %s started (%s channel).", MP_NET_VERSION, chan);
    return MP_OK;
}

MPNET_EXPORT int mpnet_stop(uint32_t timeout_ms)
{
    mp_net *n = g_net;
    if (!n)
        return MP_E_STATE;
    uint64_t until = plat_mono_ms() + timeout_ms;
    if (n->has_upd)
        mp_update_cancel(&n->upd);   /* item 5: the download thread ends too, and is waited for below with what is left of the time */
    plat_mutex_lock(&n->mu);
    n->stop = 1;
    while (!n->done || (n->has_upd && mp_update_fetching(&n->upd))) {
        uint64_t now = plat_mono_ms();
        if (now >= until)
            break;
        (void)plat_cond_wait_timeout(&n->cv, &n->mu, n->done ? 10u : (uint32_t)(until - now));   /* the update thread signals nothing */
    }
    int done = n->done;
    plat_mutex_unlock(&n->mu);
    return done ? MP_OK : MP_E_TIMEOUT;
}
