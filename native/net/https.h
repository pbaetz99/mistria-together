/* HTTPS download of the update (plan AP-23, U-3): GET of one GitHub release file into a file, nothing else. Linux uses libcurl,
 * opened with dlopen at the first call (https_linux.c: the net part keeps no link-time dependency and runs solo when there is
 * none); Windows uses WinHTTP (https_win.c). Port of GitHubUpdates.FetchAsync: https only, default port, redirects followed by
 * hand so every hop is checked against the three GitHub hosts, at most MP_HTTPS_HOPS of them, never more than max bytes.
 * Blocking: only the update's own thread calls it (update.c), never the net thread. URLs are not logged (redirect targets
 * carry signed query strings). The bundle is checked against the built-in key afterwards; this layer only bounds the traffic. */
#ifndef MP_HTTPS_H
#define MP_HTTPS_H
#include "plat_fs.h"
#include <stddef.h>
#include <stdint.h>

#define MP_HTTPS_URL_MAX     2048u     /* a GitHub redirect target with its signed query is about 700 bytes */
#define MP_HTTPS_HOPS        5u        /* GitHubUpdates.MaxRedirects */
#define MP_HTTPS_CONNECT_S   20u
#define MP_HTTPS_STALL_S     60u       /* less than 1 byte/s for this long ends the download */
#define MP_HTTPS_TOTAL_S     1800u     /* GitHubUpdates.BundleTimeout */
#define MP_HTTPS_AGENT       "mistria-together"

/* where the body goes: the file f from offset 0, at most max bytes; progress(pctx, bytes so far) after each piece (may be NULL) */
typedef struct mp_https_sink {
    plat_fh *f;
    uint64_t max, done;
    int over;                          /* 1: the body was longer than max */
    void (*progress)(void *pctx, uint64_t done);
    void *pctx;
    uint64_t until_ms;                 /* plat_mono_ms() at which the download ends (MP_HTTPS_TOTAL_S after its start) */
    const int *cancel;                 /* may be NULL; 1 (atomic): the net part stops, the download ends */
} mp_https_sink;

/* One request without following redirects (the backend). status: the HTTP status, 0 when there was no answer; a 200 body goes
 * to mp_https_sink_put; location gets the Location header of a 3xx ("" when none). MP_OK (an answer came), MP_E_IO (no
 * connection, TLS failed, cut off), MP_E_LIMIT (body past max), MP_E_STATE (no HTTPS library on this system). */
int mp_https_once(const char *url, mp_https_sink *sink, int *status, char *location, size_t loc_cap);

/* Appends n bytes of a 200 body: MP_OK, MP_E_LIMIT (past max: nothing written), MP_E_TIMEOUT (past until_ms or cancelled:
 * nothing written, the backend ends the request), MP_E_IO. */
int mp_https_sink_put(mp_https_sink *s, const void *data, size_t n);

/* 1 when url is "https://<host>/<path>" with one of the allowed hosts (any case), no port, no user part, no white space or
 * control character; else 0. */
int mp_https_url_ok(const char *url);

/* GET url into the file at path (created, replaced when there), at most max bytes, exactly max when exact. MP_OK; MP_E_AGAIN:
 * 404, nothing published there; MP_E_LIMIT: longer than max; MP_E_IO: no answer, another status, too many or a bad redirect,
 * shorter than max when exact, disk; MP_E_TIMEOUT: past MP_HTTPS_TOTAL_S or *cancel set; MP_E_STATE: no HTTPS library. A file
 * that is not MP_OK is removed. */
int mp_https_get(const char *url, const char *path, uint64_t max, int exact, void (*progress)(void *pctx, uint64_t done), void *pctx,
                 const int *cancel);

#endif
