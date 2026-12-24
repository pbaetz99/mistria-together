/* The install helper on Windows (AP-23 part 2, items 1 and 3). The install step does not run in the game: the game holds
 * assets.zip, mods\ and steam_api64.dll (README "Blocker for S17"). When the game ends with a staged bundle, or when two starts
 * after an install ended early, the loader starts (../shim-windows/steam_api64_proxy.c, spawn_helper)
 *   rundll32.exe "<net>\mpnet-<version>.dll",mpnet_install <mode>|<momi_mp>|<net dir>|<game dir>
 * rundll32 calls mpnet_installW with the command line as UTF-16. The helper waits until the game has ended (the loader takes
 * MT_GAME_MUTEX in SteamAPI_InitFlat and holds it on that thread for the game's life: abandoned = gone), keeps it while it works
 * (a game started meanwhile waits for it in its InitFlat, up to 200 s; what the game opens before InitFlat is not covered),
 * holds MT_INSTALL_MUTEX against a second helper and runs install_win.c to its end: mode "install" takes the staged bundle, mode
 * "undo" (only while update\installed.pending still counts three)
 * puts the last install back (mp_install_undo), mode "relaunch" (AP-56, "Update now" on the title) installs and then has Steam start
 * the game again, mode "art" (B7) builds the partner's pictures set in (art_run.h). Its log: <momi_mp>\update\install-helper.log, or
 * art-helper.log for "art". */
#include "install.h"
#include "art_run.h"
#include "mpnet.h"
#include "mp_err.h"
#include "steam.h"   /* MP_STEAM_GAME_APP */
#include "update.h"
#include "win/winapi.h"
#include <stdio.h>
#include <string.h>

#define MT_GAME_MUTEX    u"Local\\MistriaTogetherGame"
#define MT_INSTALL_MUTEX u"Local\\MistriaTogetherInstall"
#define GAME_WAIT_MS     (10u * 60u * 1000u)   /* the game ends a few seconds after its Shutdown; longer: something holds it, nothing is done */
#define RUN_LIMIT_MS     (30u * 60u * 1000u)   /* MOMI has its own 180 s; this only ends a helper that would never end */
#define MOMI_REL         "/momi/ModsOfMistriaInstaller-cli.exe"
#define FIELDS           4u
#define RELAUNCH_WAIT_MS 2000u   /* shortcut: a fixed pause for Steam to see the old game gone; measure on real Windows (AP-56) */

const char *mp_net_version(void);   /* net_main.c: the version this file is part of */

typedef struct helper_log { plat_fh f; uint64_t off; } helper_log;

static void log_line(void *ctx, int level, const char *line)
{
    helper_log *l = ctx;
    char t[600];
    (void)level;
    int n = snprintf(t, sizeof t, "%s\r\n", line);
    if (l->f.h >= 0 && n > 0 && (size_t)n < sizeof t && plat_fs_pwrite(&l->f, l->off, t, (size_t)n) == MP_OK)
        l->off += (uint64_t)n;
}

static uint64_t mono(void *ctx) { (void)ctx; return plat_mono_ms(); }

/* "beta" when momi_mp\channel_want or else momi_mp\channel starts with it, as update_channel in net_main.c */
static const char *channel_of(const char *data_dir)
{
    static const char *const names[2] = { "channel_want", "channel" };
    char p[PLAT_PATH_MAX], w[16];
    for (int i = 0; i < 2; i++) {
        long n = snprintf(p, sizeof p, "%s/%s", data_dir, names[i]) < (int)sizeof p ? plat_file_read(p, w, sizeof w - 1) : -1;
        if (n <= 0)
            continue;
        w[n] = 0;
        if (strncmp(w, "beta", 4) == 0 || strncmp(w, "stable", 6) == 0)
            return w[0] == 'b' ? "beta" : "stable";
    }
    return "stable";
}

/* 1 when update\installed.pending still counts LD2_STARTS or more (the loader wrote it in the game this helper waited for) */
static int still_pending(const char *upd)
{
    char p[PLAT_PATH_MAX], t[32];
    if (snprintf(p, sizeof p, "%s/installed.pending", upd) >= (int)sizeof p)
        return 0;
    long n = plat_file_read(p, t, sizeof t - 1);
    if (n <= 0)
        return 0;
    int c = 0;
    for (long i = 0; i < n && t[i] >= '0' && t[i] <= '9' && c < 1000; i++)
        c = c * 10 + (t[i] - '0');
    return c >= 3;   /* LD2_STARTS in steam_api64_proxy.c */
}

/* AP-56: the command that has Steam start the game again: this helper's own rundll32 (self) with url.dll's FileProtocolHandler and
 * steam://rungameid/<app>; kernel32 only (shell32 is no allowed import). self must end in \rundll32.exe and hold no quote. 1 when
 * out (cap code units) holds the command, else 0. */
int mp_relaunch_cmd(WCHAR *out, size_t cap, const WCHAR *self)
{
    static const char want[] = "\\rundll32.exe", tail[] = "\" url.dll,FileProtocolHandler steam://rungameid/";
    const size_t w = sizeof want - 1;
    char app[12];
    size_t len = 0, n = 0;
    int k = snprintf(app, sizeof app, "%u", (unsigned)MP_STEAM_GAME_APP);
    while (self && self[len] && len < cap)
        len++;
    if (!self || len < w || k <= 0 || len + 1 + (sizeof tail - 1) + (size_t)k + 1 > cap)
        return 0;
    for (size_t i = 0; i < len; i++) {
        WCHAR c = self[i];
        if (c == '"')
            return 0;
        if (i >= len - w && (c >= 'A' && c <= 'Z' ? c + 32 : c) != (WCHAR)want[i - (len - w)])
            return 0;
    }
    out[n++] = '"';
    for (size_t i = 0; i < len; i++)
        out[n++] = self[i];
    for (const char *t = tail; *t; t++)
        out[n++] = (WCHAR)*t;
    for (int i = 0; i < k; i++)
        out[n++] = (WCHAR)app[i];
    out[n] = 0;
    return 1;
}

static void relaunch(const mp_log *log)
{
    WCHAR self[PLAT_PATH_MAX], cmd[PLAT_PATH_MAX + 80];
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    DWORD n = GetModuleFileNameW(NULL, self, PLAT_PATH_MAX);
    if (n == 0 || n >= PLAT_PATH_MAX || !mp_relaunch_cmd(cmd, sizeof cmd / sizeof *cmd, self)) {
        mp_logf(log, MP_LOG_WARN, "[INSTALL] cannot have Steam start the game again: start it again to finish");
        return;
    }
    memset(&si, 0, sizeof si);
    memset(&pi, 0, sizeof pi);
    si.cb = sizeof si;
    Sleep(RELAUNCH_WAIT_MS);
    if (!CreateProcessW(NULL, cmd, NULL, NULL, 0, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
        mp_logf(log, MP_LOG_WARN, "[INSTALL] Steam start failed (%u): start the game again to finish", (unsigned)GetLastError());
        return;
    }
    CloseHandle(pi.thread);
    CloseHandle(pi.process);
    mp_logf(log, MP_LOG_INFO, "[INSTALL] Steam starts the game again");
}

/* the install step for one game end; data_dir, net_dir, game_dir in UTF-8 with '/' or '\\' */
int mp_install_helper_run(int undo, int again, const char *data_dir, const char *net_dir, const char *game_dir)
{
    char upd[PLAT_PATH_MAX], status[PLAT_PATH_MAX], momi[PLAT_PATH_MAX], logp[PLAT_PATH_MAX];
    size_t app = strlen(net_dir);
    while (app > 0 && net_dir[app - 1] != '/' && net_dir[app - 1] != '\\')
        app--;
    if (app == 0 || snprintf(upd, sizeof upd, "%s/update", data_dir) >= (int)sizeof upd
        || snprintf(status, sizeof status, "%s/mp_update.json", data_dir) >= (int)sizeof status
        || snprintf(momi, sizeof momi, "%.*s" MOMI_REL, (int)(app - 1), net_dir) >= (int)sizeof momi
        || snprintf(logp, sizeof logp, "%s/install-helper.log", upd) >= (int)sizeof logp)
        return MP_E_LIMIT;
    mp_update *u = plat_mem_take(sizeof *u);
    mp_install *in = plat_mem_take(sizeof *in);
    if (!u || !in)
        return MP_E_FULL;
    helper_log hl = { { -1 }, 0 };
    if (plat_file_remove(logp) != MP_OK || plat_fs_open(&hl.f, logp, PLAT_FS_NEW) != MP_OK)   /* the last game end's log goes */
        hl.f.h = -1;
    mp_log log = { log_line, &hl, MP_LOG_INFO };
    mp_update_env ue = { .dir = upd, .status_path = status, .channel = channel_of(data_dir), .running_version = mp_net_version(),
                         .pub = mp_update_key, .mono_ms = mono, .log = &log };
    mp_install_env ie = { .game_dir = game_dir, .net_dir = net_dir, .momi_exe = momi, .momi_sha256 = mp_install_momi_sha256, .abi = MPNET_ABI };
    int r = mp_update_init(u, &ue);
    if (r == MP_OK) {
        ie.upd = u;
        r = mp_install_init(in, &ie);
        if (mp_update_off_wanted(data_dir)) {   /* after it: an install that was cut off is still finished or put back */
            mp_update_off(u, 1);
            u->staged_seq = 0;   /* also when staged.json does not go (held open, read-only): nothing new starts */
        }
    }
    if (r == MP_OK && undo && !still_pending(upd)) {   /* the game it waited for proved the install (net_proven removed the count) */
        mp_logf(&log, MP_LOG_INFO, "[INSTALL] undo not needed: the install proved itself meanwhile");
        r = MP_E_STATE;
    } else if (r == MP_OK && undo)
        r = mp_install_undo(in);
    if (r == MP_OK) {
        mp_logf(&log, MP_LOG_INFO, "[INSTALL] helper %s (%s) after the game ended", undo ? "undo" : "install", mp_net_version());
        uint64_t end = plat_mono_ms() + RUN_LIMIT_MS;
        mp_install_tick(in);
        while (mp_install_busy(in) && plat_mono_ms() < end) {
            Sleep(5);
            mp_install_tick(in);
        }
        r = mp_install_busy(in) ? MP_E_TIMEOUT : MP_OK;
    }
    mp_logf(&log, MP_LOG_INFO, "[INSTALL] helper ends: %s", mp_err_name(r));
    if (again)   /* "Update now": the game comes back either way, updated or (install failed) with its old version and the notice */
        relaunch(&log);
    plat_fs_close(&hl.f);
    return r;
}

/* B7: the pictures run for one game end; the sprites folder lies next to net\ (%LOCALAPPDATA%\MistriaMultiplayer\sprites) */
int mp_art_helper_run(const char *data_dir, const char *net_dir, const char *game_dir)
{
    char sprites[PLAT_PATH_MAX], momi[PLAT_PATH_MAX], logp[PLAT_PATH_MAX];
    size_t app = strlen(net_dir);
    while (app > 0 && net_dir[app - 1] != '/' && net_dir[app - 1] != '\\')
        app--;
    if (app == 0 || snprintf(sprites, sizeof sprites, "%.*ssprites", (int)app, net_dir) >= (int)sizeof sprites
        || snprintf(momi, sizeof momi, "%.*s" MOMI_REL, (int)(app - 1), net_dir) >= (int)sizeof momi
        || snprintf(logp, sizeof logp, "%s/update/art-helper.log", data_dir) >= (int)sizeof logp)
        return MP_E_LIMIT;
    helper_log hl = { { -1 }, 0 };
    if (plat_file_remove(logp) != MP_OK || plat_fs_open(&hl.f, logp, PLAT_FS_NEW) != MP_OK)
        hl.f.h = -1;
    mp_log log = { log_line, &hl, MP_LOG_INFO };
    mp_art_env e = { .data_dir = data_dir, .game_dir = game_dir, .sprites = sprites, .momi_exe = momi, .momi_sha256 = mp_install_momi_sha256, .log = &log };
    mp_logf(&log, MP_LOG_INFO, "[ART] helper %s after the game ended", mp_net_version());
    int r = mp_art_run(&e);
    mp_logf(&log, MP_LOG_INFO, "[ART] helper ends: %s", mp_err_name(r));
    plat_fs_close(&hl.f);
    return r;
}

/* the FIELDS parts of "<mode>|<momi_mp>|<net dir>|<game dir>" as UTF-8 into out (each NUL-terminated); 1 when all are there */
static int split(const WCHAR *cmd, char out[FIELDS][PLAT_PATH_MAX])
{
    unsigned f = 0;
    size_t start = 0, i = 0;
    for (;; i++) {
        if (i >= 4u * PLAT_PATH_MAX)
            return 0;
        if (cmd[i] != u'|' && cmd[i] != 0)
            continue;
        int n = f < FIELDS && i > start ? WideCharToMultiByte(CP_UTF8, 0, cmd + start, (int)(i - start), out[f], PLAT_PATH_MAX - 1, 0, 0) : 0;
        if (n <= 0)
            return 0;
        out[f++][n] = 0;
        start = i + 1;
        if (cmd[i] == 0)
            return f == FIELDS;
    }
}

/* rundll32's entry (the W form: it is looked for first). Never in the game process: the game's loader starts it. */
MPNET_EXPORT void WINAPI mpnet_installW(HANDLE wnd, HANDLE inst, const WCHAR *cmd, int show)
{
    char part[FIELDS][PLAT_PATH_MAX];
    (void)wnd;
    (void)inst;
    (void)show;
    int again = cmd && split(cmd, part) && strcmp(part[0], "relaunch") == 0;
    int art = !again && cmd && split(cmd, part) && strcmp(part[0], "art") == 0;
    if (!again && !art && (!cmd || !split(cmd, part) || (strcmp(part[0], "install") != 0 && strcmp(part[0], "undo") != 0)))
        return;
    HANDLE game = CreateMutexW(NULL, 0, MT_GAME_MUTEX);
    DWORD w = game ? WaitForSingleObject(game, GAME_WAIT_MS) : 1u;   /* 1: no answer */
    if (w != WAIT_OBJECT_0 && w != WAIT_ABANDONED) {   /* the game still runs, or no way to tell: nothing is touched */
        if (game)
            CloseHandle(game);
        return;
    }
    HANDLE busy = CreateMutexW(NULL, 0, MT_INSTALL_MUTEX);
    w = busy ? WaitForSingleObject(busy, 0) : 1u;
    if (w == WAIT_OBJECT_0 || w == WAIT_ABANDONED) {   /* not taken: another helper works, this one leaves it to that */
        if (art)
            (void)mp_art_helper_run(part[1], part[2], part[3]);
        else
            (void)mp_install_helper_run(strcmp(part[0], "undo") == 0, again, part[1], part[2], part[3]);
        ReleaseMutex(busy);
    }
    if (busy)
        CloseHandle(busy);
    ReleaseMutex(game);   /* held through the work: a game started meanwhile waits for it in its loader before it loads anything */
    CloseHandle(game);
}
