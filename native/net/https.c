/* The part of the HTTPS download that is the same on Linux and Windows: the URL rule, the redirect loop and the sink. https.h */
#include "https.h"
#include "mp_err.h"
#include "plat.h"
#include <string.h>

/* GitHubUpdates.Hosts: github.com redirects release files to release-assets.githubusercontent.com (11.12.2026), objects.* is the older target */
static const char *const HOSTS[] = { "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com" };

static int lower(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

int mp_https_url_ok(const char *url)
{
    static const char scheme[] = "https://";
    size_t n = 0, h;
    if (!url)
        return 0;
#ifdef MP_LAB_UPDATE   /* LAB ONLY: the stand-in for GitHub on this PC (MT_LAB_UPDATE_BASE) */
    if (strncmp(url, "http://127.0.0.1:", 17) == 0 && strlen(url) < MP_HTTPS_URL_MAX)
        return 1;
#endif
    while (n <= MP_HTTPS_URL_MAX && url[n])
        n++;
    if (n == 0 || n >= MP_HTTPS_URL_MAX)
        return 0;
    for (size_t i = 0; i < n; i++)
        if ((unsigned char)url[i] <= ' ' || (unsigned char)url[i] >= 0x7f)
            return 0;
    for (h = 0; h < sizeof scheme - 1; h++)
        if (lower((unsigned char)url[h]) != scheme[h])
            return 0;
    size_t end = h;
    while (end < n && url[end] != '/' && url[end] != '?' && url[end] != '#')
        end++;
    if (end >= n || url[end] != '/')   /* a path is needed; a host part with ':' (port) or '@' (user) matches no allowed host below */
        return 0;
    for (size_t k = 0; k < sizeof HOSTS / sizeof *HOSTS; k++) {
        size_t hl = strlen(HOSTS[k]), i;
        if (end - h != hl)
            continue;
        for (i = 0; i < hl && lower((unsigned char)url[h + i]) == HOSTS[k][i]; i++)
            ;
        if (i == hl)
            return 1;
    }
    return 0;
}

/* MP_E_TIMEOUT once the download is past its overall limit or the net part stops (item 5: a stalled hop ends at the stall time) */
static int sink_live(const mp_https_sink *s)
{
    return (s->cancel && __atomic_load_n(s->cancel, __ATOMIC_ACQUIRE)) || plat_mono_ms() >= s->until_ms ? MP_E_TIMEOUT : MP_OK;
}

int mp_https_sink_put(mp_https_sink *s, const void *data, size_t n)
{
    if (sink_live(s) != MP_OK)
        return MP_E_TIMEOUT;
    if (n > s->max - s->done) {
        s->over = 1;
        return MP_E_LIMIT;
    }
    if (n && plat_fs_pwrite(s->f, s->done, data, n) != MP_OK)
        return MP_E_IO;
    s->done += n;
    if (s->progress)
        s->progress(s->pctx, s->done);
    return MP_OK;
}

int mp_https_get(const char *url, const char *path, uint64_t max, int exact, void (*progress)(void *pctx, uint64_t done), void *pctx,
                 const int *cancel)
{
    char cur[MP_HTTPS_URL_MAX], loc[MP_HTTPS_URL_MAX];
    plat_fh f = { -1 };
    mp_https_sink sink = { &f, max, 0, 0, progress, pctx, plat_mono_ms() + MP_HTTPS_TOTAL_S * 1000ull, cancel };
    int r = MP_E_IO, status = 0;
    if (!url || !path || strlen(url) >= sizeof cur)
        return MP_E_ARG;
    memcpy(cur, url, strlen(url) + 1);
    if (plat_file_remove(path) != MP_OK || plat_fs_open(&f, path, PLAT_FS_NEW) != MP_OK)
        return MP_E_IO;
    for (unsigned hop = 0; hop <= MP_HTTPS_HOPS; hop++) {
        if (!mp_https_url_ok(cur)) {
            r = MP_E_IO;   /* a hop to a host that is not GitHub's, or not https */
            break;
        }
        sink.done = 0;
        sink.over = 0;
        if (plat_fs_truncate(&f, 0) != MP_OK) {
            r = MP_E_IO;
            break;
        }
        loc[0] = 0;
        r = mp_https_once(cur, &sink, &status, loc, sizeof loc);
        if (r != MP_OK || (r = sink_live(&sink)) != MP_OK)   /* the limits hold for every hop, not only for bodies */
            break;
        if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
            /* shortcut: only absolute targets are followed (GitHub sends them); a relative one ends the download as an error */
            r = MP_E_IO;
            if (!loc[0])
                break;
            memcpy(cur, loc, strlen(loc) + 1);
            continue;
        }
        r = status == 404 ? MP_E_AGAIN : status != 200 ? MP_E_IO : sink.over ? MP_E_LIMIT : exact && sink.done != max ? MP_E_IO : MP_OK;
        break;
    }
    if (r == MP_OK && plat_fs_sync(&f) != MP_OK)
        r = MP_E_IO;
    plat_fs_close(&f);
    if (r != MP_OK)
        (void)plat_file_remove(path);
    return r;
}
