/*
 * labfake_msgs.c - LAB AND TESTS ONLY (plan AP10/S12a, R9: separate from labfake.c). A Steam double for the net part's Steam
 * transport (../net/steam.h, mp_steam_api): Steam messages, invitations and the friends list without a running Steam.
 * Every node binds an AF_UNIX datagram socket <dir>/<id>; the C# test ISteamApi (relay CNetSteamTests.cs, BridgeSteamApi)
 * speaks the same, so C and C# meet here in both roles. Never in a shipped build, never with real SteamIDs.
 *
 * Datagram: 'M' 'S' type u8, sender id u64 LE, then
 *   type 1 (message part): total length u32 LE, offset u32 LE, at most 60000 bytes. A message is its parts in order;
 *          a part with offset 0 starts a new one, a part out of order drops the message being put together.
 *   type 2 (invitation):  the connect string (InviteUserToGame; the friend's Steam reports it as callback 337).
 * Like Steam: reliable and ordered between two nodes; a message from someone who is neither a friend nor written to before is
 * dropped; a full send buffer is "try again" (only the first part is tried without waiting, the rest wait up to 2 s).
 * Friends, their names and their game are this node's configuration, as Steam would report them.
 */
#include "../net/mp_err.h"
#include "../net/steam.h"
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define LF_MAGIC0     'M'
#define LF_MAGIC1     'S'
#define LF_HDR        11u
#define LF_PART_HDR   (LF_HDR + 8u)
#define LF_PART_MAX   60000u
#define LF_FRIENDS    16u
#define LF_JOINS      8u
#define LF_WAIT_MS    2000
#define LF_READS      64u      /* datagrams read per call */

typedef struct mp_labfake_friend { uint64_t id; char name[64]; uint32_t app; } mp_labfake_friend;

typedef struct mp_labfake {
    int fd;
    char dir[90];
    uint64_t id;
    char name[64];
    uint32_t app;
    mp_labfake_friend fr[LF_FRIENDS];
    unsigned nfr;
    uint64_t accepted[LF_FRIENDS];
    unsigned naccepted;
    char presence_connect[80], presence_status[40];
    char launch[256];
    uint64_t join_from[LF_JOINS];
    char join_connect[LF_JOINS][MP_INVITE_MAX_CHARS + 1];
    unsigned njoin, closes;
    /* the message being put together, or ready to be taken (ready = 1) */
    uint64_t m_from;
    uint32_t m_total, m_have;
    int m_open, ready, too_big;
    uint8_t dgram[LF_PART_HDR + LF_PART_MAX];
    uint8_t m[MP_STEAM_MAX_MESSAGE_BYTES];
} mp_labfake;

static void lf_put64(uint8_t *p, uint64_t v) { for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static void lf_put32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static uint64_t lf_get64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = v << 8 | p[i]; return v; }
static uint32_t lf_get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

static int lf_addr(const mp_labfake *lf, uint64_t id, struct sockaddr_un *a)
{
    memset(a, 0, sizeof *a);
    a->sun_family = AF_UNIX;
    int n = snprintf(a->sun_path, sizeof a->sun_path, "%s/%llu", lf->dir, (unsigned long long)id);
    return n > 0 && (size_t)n < sizeof a->sun_path;
}

static const mp_labfake_friend *lf_friend(const mp_labfake *lf, uint64_t id)
{
    for (unsigned i = 0; i < lf->nfr; i++)
        if (lf->fr[i].id == id)
            return &lf->fr[i];
    return NULL;
}

static int lf_known(const mp_labfake *lf, uint64_t id)
{
    if (lf_friend(lf, id))
        return 1;
    for (unsigned i = 0; i < lf->naccepted; i++)
        if (lf->accepted[i] == id)
            return 1;
    return 0;
}

/* one datagram to the node `to`; wait 0 = do not wait for room. MP_OK, MP_E_FULL, MP_E_IO */
static int lf_dgram(mp_labfake *lf, uint64_t to, const uint8_t *d, size_t n, int wait)
{
    struct sockaddr_un a;
    if (!lf_addr(lf, to, &a))
        return MP_E_IO;
    for (int waited = 0;;) {
        if (sendto(lf->fd, d, n, MSG_DONTWAIT | MSG_NOSIGNAL, (struct sockaddr *)&a, sizeof a) == (ssize_t)n)
            return MP_OK;
        if (errno != EAGAIN && errno != EWOULDBLOCK && errno != ENOBUFS)
            return MP_E_IO;
        if (!wait)
            return MP_E_FULL;
        if (waited >= LF_WAIT_MS)
            return MP_E_IO;
        struct pollfd p = { lf->fd, POLLOUT, 0 };
        poll(&p, 1, 10);   /* POLLOUT on an unconnected datagram socket says little: retry every 10 ms */
        waited += 10;
    }
}

static uint64_t lf_my_id(void *c) { return ((mp_labfake *)c)->id; }

static int lf_send(void *c, uint64_t to, const uint8_t *data, uint32_t len)
{
    mp_labfake *lf = c;
    if (len == 0 || len > MP_STEAM_MAX_MESSAGE_BYTES)
        return MP_E_IO;
    if (!lf_known(lf, to) && lf->naccepted < LF_FRIENDS)
        lf->accepted[lf->naccepted++] = to;   /* sending opens the session from our side, as in Steam */
    uint8_t *g = lf->dgram;
    g[0] = LF_MAGIC0; g[1] = LF_MAGIC1; g[2] = 1;
    lf_put64(g + 3, lf->id);
    lf_put32(g + LF_HDR, len);
    for (uint32_t off = 0; off < len;) {
        uint32_t take = len - off < LF_PART_MAX ? len - off : LF_PART_MAX;
        lf_put32(g + LF_HDR + 4, off);
        memcpy(g + LF_PART_HDR, data + off, take);
        int r = lf_dgram(lf, to, g, LF_PART_HDR + take, off != 0);
        if (r != MP_OK)
            return off == 0 ? r : MP_E_IO;   /* a message cut short is dropped by the receiver at the next offset 0 */
        off += take;
    }
    return MP_OK;
}

/* Reads datagrams until a message is ready or none is waiting. */
static void lf_pump(mp_labfake *lf)
{
    for (unsigned k = 0; k < LF_READS && !lf->ready; k++) {
        ssize_t n = recv(lf->fd, lf->dgram, sizeof lf->dgram, MSG_DONTWAIT);
        if (n < 0)
            return;
        const uint8_t *g = lf->dgram;
        if ((size_t)n < LF_HDR || g[0] != LF_MAGIC0 || g[1] != LF_MAGIC1)
            continue;
        uint64_t from = lf_get64(g + 3);
        if (!lf_known(lf, from))
            continue;   /* Steam accepts sessions of friends only */
        if (g[2] == 2) {
            size_t cl = (size_t)n - LF_HDR;
            if (lf->njoin < LF_JOINS && cl <= MP_INVITE_MAX_CHARS) {
                lf->join_from[lf->njoin] = from;
                memcpy(lf->join_connect[lf->njoin], g + LF_HDR, cl);
                lf->join_connect[lf->njoin++][cl] = 0;
            }
            continue;
        }
        if (g[2] != 1 || (size_t)n < LF_PART_HDR)
            continue;
        uint32_t total = lf_get32(g + LF_HDR), off = lf_get32(g + LF_HDR + 4), take = (uint32_t)((size_t)n - LF_PART_HDR);
        if (off == 0) {
            lf->m_open = 1;
            lf->m_from = from;
            lf->m_total = total;
            lf->m_have = 0;
            lf->too_big = total > sizeof lf->m;
        }
        if (!lf->m_open || from != lf->m_from || total != lf->m_total || off != lf->m_have || take > total - off || total == 0) {
            lf->m_open = 0;
            continue;
        }
        if (!lf->too_big)
            memcpy(lf->m + off, g + LF_PART_HDR, take);
        lf->m_have += take;
        if (lf->m_have == lf->m_total) {
            lf->m_open = 0;
            lf->ready = 1;
        }
    }
}

static long lf_recv(void *c, uint64_t *from, uint8_t *buf, uint32_t cap)
{
    mp_labfake *lf = c;
    lf_pump(lf);
    if (!lf->ready)
        return MP_E_AGAIN;
    lf->ready = 0;
    *from = lf->m_from;
    if (lf->too_big || lf->m_total > cap)
        return MP_E_LIMIT;
    memcpy(buf, lf->m, lf->m_total);
    *from = lf->m_from;
    return (long)lf->m_total;
}

static unsigned lf_friends(void *c, mp_steam_friend *out, unsigned cap)
{
    mp_labfake *lf = c;
    unsigned k = 0;
    for (; k < lf->nfr && k < cap; k++) {
        memset(&out[k], 0, sizeof out[k]);
        out[k].id = lf->fr[k].id;
        out[k].app = lf->fr[k].app;
        out[k].online = 1;
    }
    return k;
}

static int lf_is_friend(void *c, uint64_t id) { return lf_friend(c, id) != NULL; }

static size_t lf_name_of(void *c, uint64_t id, uint8_t *out, size_t cap)
{
    mp_labfake *lf = c;
    const mp_labfake_friend *f = lf_friend(lf, id);
    const char *s = id == lf->id ? lf->name : f ? f->name : "";
    size_t n = strlen(s) < cap ? strlen(s) : cap;
    memcpy(out, s, n);
    return n;
}

static int lf_presence(void *c, const char *key, const char *value)
{
    mp_labfake *lf = c;
    if (!key)
        lf->presence_connect[0] = lf->presence_status[0] = 0;
    else if (!strcmp(key, "connect"))
        snprintf(lf->presence_connect, sizeof lf->presence_connect, "%s", value);
    else if (!strcmp(key, "status"))
        snprintf(lf->presence_status, sizeof lf->presence_status, "%s", value);
    return 1;
}

static int lf_invite(void *c, uint64_t friend_id, const char *connect)
{
    mp_labfake *lf = c;
    size_t n = strlen(connect);
    if (!lf_friend(lf, friend_id) || n > MP_INVITE_MAX_CHARS)
        return 0;
    uint8_t g[LF_HDR + MP_INVITE_MAX_CHARS];
    g[0] = LF_MAGIC0; g[1] = LF_MAGIC1; g[2] = 2;
    lf_put64(g + 3, lf->id);
    memcpy(g + LF_HDR, connect, n);
    return lf_dgram(lf, friend_id, g, LF_HDR + n, 1) == MP_OK;
}

static int lf_join(void *c, uint64_t *friend_id, char *connect, size_t cap)
{
    mp_labfake *lf = c;
    lf_pump(lf);
    if (!lf->njoin || cap == 0)
        return 0;
    *friend_id = lf->join_from[0];
    snprintf(connect, cap, "%s", lf->join_connect[0]);
    memmove(lf->join_from, lf->join_from + 1, (lf->njoin - 1) * sizeof *lf->join_from);
    memmove(lf->join_connect, lf->join_connect + 1, (lf->njoin - 1) * sizeof *lf->join_connect);
    lf->njoin--;
    return 1;
}

static size_t lf_launch(void *c, char *out, size_t cap)
{
    mp_labfake *lf = c;
    size_t n = strlen(lf->launch) < cap ? strlen(lf->launch) : cap;
    memcpy(out, lf->launch, n);
    return n;
}

static void lf_close(void *c, uint64_t id)   /* CloseSessionWithUser: a non-friend must open the session again */
{
    mp_labfake *lf = c;
    for (unsigned i = 0; i < lf->naccepted; i++)
        if (lf->accepted[i] == id) {
            lf->accepted[i] = lf->accepted[--lf->naccepted];
            break;
        }
    lf->closes++;
}

/* Opens this node: binds <dir>/<id> (an old socket file of the same node is replaced) and fills *api. MP_OK, MP_E_ARG, MP_E_IO. */
static int mp_labfake_open(mp_labfake *lf, const char *dir, uint64_t id, const char *name, uint32_t app,
                           const mp_labfake_friend *fr, unsigned nfr, mp_steam_api *api)
{
    memset(lf, 0, sizeof *lf);
    lf->fd = -1;
    if (!dir || !name || id == 0 || nfr > LF_FRIENDS || strlen(dir) >= sizeof lf->dir)
        return MP_E_ARG;
    snprintf(lf->dir, sizeof lf->dir, "%s", dir);
    snprintf(lf->name, sizeof lf->name, "%s", name);
    lf->id = id;
    lf->app = app;
    memcpy(lf->fr, fr, nfr * sizeof *fr);
    lf->nfr = nfr;
    struct sockaddr_un a;
    if (!lf_addr(lf, id, &a))
        return MP_E_ARG;
    lf->fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (lf->fd < 0)
        return MP_E_IO;
    int sz = 4 * 1024 * 1024;
    setsockopt(lf->fd, SOL_SOCKET, SO_SNDBUF, &sz, sizeof sz);
    setsockopt(lf->fd, SOL_SOCKET, SO_RCVBUF, &sz, sizeof sz);
    unlink(a.sun_path);
    if (bind(lf->fd, (struct sockaddr *)&a, sizeof a) != 0) {
        close(lf->fd);
        lf->fd = -1;
        return MP_E_IO;
    }
    mp_steam_api x = { lf, lf_my_id, lf_send, lf_recv, lf_friends, lf_is_friend, lf_name_of, lf_presence, lf_invite, lf_join, lf_launch, lf_close };
    *api = x;
    return MP_OK;
}
