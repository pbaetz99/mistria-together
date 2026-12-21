/* mp_https_once on Windows: WinHTTP (U-3), synchronous, redirects off (mp_https_get checks every hop). The system's proxy
 * settings apply. Never run on a real Windows yet: Defender and Smart App Control are the open risk (plan, risks). */
#include "https.h"
#include "mp_err.h"
#include "win/winapi.h"
#include <string.h>

#define IO_PIECE 4096u   /* on the stack with the two URL buffers: under the 16 KiB frame limit */

/* ASCII text (mp_https_url_ok allowed only printable ASCII) as UTF-16 */
static int widen(WCHAR *out, size_t cap, const char *s, size_t n)
{
    if (n + 1 > cap)
        return 0;
    for (size_t i = 0; i < n; i++)
        out[i] = (WCHAR)(unsigned char)s[i];
    out[n] = 0;
    return 1;
}

int mp_https_once(const char *url, mp_https_sink *sink, int *status, char *location, size_t loc_cap)
{
    static const WCHAR agent[] = u"" MP_HTTPS_AGENT;
    uint8_t piece[IO_PIECE];
    WCHAR host[256], object[MP_HTTPS_URL_MAX], wloc[MP_HTTPS_URL_MAX];
    const char *h = url + 8, *path = strchr(h, '/');   /* mp_https_get checked "https://<host>/..." */
    HINTERNET ses = 0, con = 0, req = 0;
    DWORD code = 0, len = sizeof code, off = WINHTTP_DISABLE_REDIRECTS;
    int r = MP_E_IO;
    *status = 0;
    if (loc_cap)
        location[0] = 0;
    if (!path || !widen(host, 256, h, (size_t)(path - h)) || !widen(object, MP_HTTPS_URL_MAX, path, strlen(path)))
        return MP_E_ARG;
    ses = WinHttpOpen(agent, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, 0, 0, 0);
    if (!ses)
        ses = WinHttpOpen(agent, WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, 0, 0, 0);
    if (!ses)
        return MP_E_STATE;
    if (!WinHttpSetTimeouts(ses, MP_HTTPS_CONNECT_S * 1000, MP_HTTPS_CONNECT_S * 1000, MP_HTTPS_STALL_S * 1000, MP_HTTPS_STALL_S * 1000)
        || !(con = WinHttpConnect(ses, host, INTERNET_DEFAULT_HTTPS_PORT, 0))
        || !(req = WinHttpOpenRequest(con, u"GET", object, 0, 0, 0, WINHTTP_FLAG_SECURE))
        || !WinHttpSetOption(req, WINHTTP_OPTION_DISABLE_FEATURE, &off, sizeof off)
        || !WinHttpSendRequest(req, 0, 0, 0, 0, 0, 0) || !WinHttpReceiveResponse(req, 0)
        || !WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, 0, &code, &len, 0))
        goto done;
    *status = (int)code;
    if (code >= 300 && code < 400) {
        len = sizeof wloc - sizeof(WCHAR);
        if (WinHttpQueryHeaders(req, WINHTTP_QUERY_LOCATION, 0, wloc, &len, 0)) {
            size_t n = len / sizeof(WCHAR), i;
            for (i = 0; i < n && i + 1 < loc_cap && wloc[i] > ' ' && wloc[i] < 0x7f; i++)
                location[i] = (char)wloc[i];
            location[i < n ? 0 : i] = 0;   /* a header with anything else is no target: "" */
        }
        r = MP_OK;
        goto done;
    }
    if (code != 200) {
        r = MP_OK;   /* an answer; mp_https_get tells 404 from the rest */
        goto done;
    }
    for (;;) {
        DWORD got = 0;
        if (!WinHttpReadData(req, piece, sizeof piece, &got))
            goto done;   /* cut off or stalled past the receive time */
        if (got == 0)
            break;
        int w = mp_https_sink_put(sink, piece, got);
        if (w != MP_OK) {
            r = w;
            goto done;
        }
    }
    r = MP_OK;
done:
    if (req)
        WinHttpCloseHandle(req);
    if (con)
        WinHttpCloseHandle(con);
    WinHttpCloseHandle(ses);
    return r;
}
