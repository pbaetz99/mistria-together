/* mp_https_once on Linux: libcurl, opened with dlopen (U-3). No link-time dependency: without libcurl the update stays off and
 * the game runs as before (MP_E_STATE, said once by update.c). The handle is never closed (one or two opens per game start,
 * dlopen counts them; libcurl may keep threads of its own). Only curl.h's numbers and types are used, never its functions. */
#define _GNU_SOURCE
#include "https.h"
#include "mp_err.h"
/* CURLOPT_PROTOCOLS is deprecated since 7.85 but works in every version; its successor is unknown to the older ones in Steam runtimes */
#define CURL_DISABLE_DEPRECATION 1
#include <curl/curl.h>
#include <dlfcn.h>
#include <string.h>

typedef CURL *(*easy_init_fn)(void);
typedef CURLcode (*easy_setopt_fn)(CURL *, CURLoption, ...);
typedef CURLcode (*easy_perform_fn)(CURL *);
typedef CURLcode (*easy_getinfo_fn)(CURL *, CURLINFO, ...);
typedef void (*easy_cleanup_fn)(CURL *);

typedef struct req {
    mp_https_sink *sink;
    CURL *c;
    easy_getinfo_fn getinfo;
    int failed;              /* the sink refused: the transfer was stopped by us */
} req;

/* the body of every answer comes here; only a 200's goes to the file */
static size_t on_body(char *data, size_t size, size_t count, void *ctx)
{
    req *q = ctx;
    long code = 0;
    size_t n = size * count;
    if (q->getinfo(q->c, CURLINFO_RESPONSE_CODE, &code) != CURLE_OK || code != 200)
        return n;
    if (mp_https_sink_put(q->sink, data, n) != MP_OK) {
        q->failed = 1;
        return 0;   /* curl stops with CURLE_WRITE_ERROR */
    }
    return n;
}

int mp_https_once(const char *url, mp_https_sink *sink, int *status, char *location, size_t loc_cap)
{
    void *lib = dlopen("libcurl.so.4", RTLD_NOW | RTLD_LOCAL);
    if (!lib)
        lib = dlopen("libcurl-gnutls.so.4", RTLD_NOW | RTLD_LOCAL);   /* the Steam runtime and Debian ship this name too */
    *status = 0;
    if (loc_cap)
        location[0] = 0;
    if (!lib)
        return MP_E_STATE;
    easy_init_fn init = (easy_init_fn)dlsym(lib, "curl_easy_init");
    easy_setopt_fn setopt = (easy_setopt_fn)dlsym(lib, "curl_easy_setopt");
    easy_perform_fn perform = (easy_perform_fn)dlsym(lib, "curl_easy_perform");
    easy_getinfo_fn getinfo = (easy_getinfo_fn)dlsym(lib, "curl_easy_getinfo");
    easy_cleanup_fn cleanup = (easy_cleanup_fn)dlsym(lib, "curl_easy_cleanup");
    if (!init || !setopt || !perform || !getinfo || !cleanup)
        return MP_E_STATE;
    CURL *c = init();
    if (!c)
        return MP_E_STATE;
    req q = { sink, c, getinfo, 0 };
    int ok = setopt(c, CURLOPT_URL, url) == CURLE_OK
          && setopt(c, CURLOPT_PROTOCOLS, (long)CURLPROTO_HTTPS
#ifdef MP_LAB_UPDATE
                                                    | CURLPROTO_HTTP
#endif
                                                    ) == CURLE_OK
          && setopt(c, CURLOPT_FOLLOWLOCATION, 0L) == CURLE_OK           /* every hop is checked by mp_https_get */
          && setopt(c, CURLOPT_NOSIGNAL, 1L) == CURLE_OK                 /* not the main thread: no SIGALRM for timeouts */
          && setopt(c, CURLOPT_CONNECTTIMEOUT, (long)MP_HTTPS_CONNECT_S) == CURLE_OK
          && setopt(c, CURLOPT_LOW_SPEED_LIMIT, 1L) == CURLE_OK
          && setopt(c, CURLOPT_LOW_SPEED_TIME, (long)MP_HTTPS_STALL_S) == CURLE_OK
          && setopt(c, CURLOPT_TIMEOUT, (long)MP_HTTPS_TOTAL_S) == CURLE_OK
          && setopt(c, CURLOPT_USERAGENT, MP_HTTPS_AGENT) == CURLE_OK
          && setopt(c, CURLOPT_SSL_VERIFYPEER, 1L) == CURLE_OK
          && setopt(c, CURLOPT_SSL_VERIFYHOST, 2L) == CURLE_OK
          && setopt(c, CURLOPT_WRITEFUNCTION, on_body) == CURLE_OK
          && setopt(c, CURLOPT_WRITEDATA, &q) == CURLE_OK;
    int r = MP_E_IO;
    if (ok) {
        CURLcode rc = perform(c);
        long code = 0;
        char *next = NULL;
        if (rc == CURLE_OK && getinfo(c, CURLINFO_RESPONSE_CODE, &code) == CURLE_OK) {
            *status = (int)code;
            /* curl makes a relative Location absolute; mp_https_get checks it like the first URL */
            if (code >= 300 && code < 400 && getinfo(c, CURLINFO_REDIRECT_URL, &next) == CURLE_OK && next && strlen(next) < loc_cap)
                memcpy(location, next, strlen(next) + 1);
            r = MP_OK;
        } else if (q.failed) {
            r = sink->over ? MP_E_LIMIT : MP_E_IO;
        }
    }
    cleanup(c);
    return r;
}
