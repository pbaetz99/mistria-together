/* steam_flat.c (S12b): what Steam puts into the loader's ring (1251, 1252, 337 and anything else, any length up to
 * MPNET_CB_DATA_MAX, the dropped count) and what ReceiveMessagesOnChannel hands back, from fuzz bytes, through recv and
 * join_request. Every Steam function is a stand-in that only checks its arguments. Input: records of
 * [kind u8][len u16 LE][bytes]; kind & 3: 0 a callback (id from kind >> 2), 1 a message, 2 recv, 3 join_request. */
#include "../steam_flat.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static size_t in_n;
static mpnet_cb ring[MPNET_CB_RING_SLOTS];
static unsigned rn;
static uint8_t msg_buf[MP_STEAM_MAX_MESSAGE_BYTES];
static uint32_t msg_len;
static int has_msg, entered;
static uint8_t obj;
typedef struct fmsg { void *data; int32_t size; uint32_t conn; uint8_t ident[136]; } fmsg;
static fmsg the_msg;

static void *iface(void) { return &obj; }
static uint64_t get_id(void *s) { (void)s; return 77; }
static uint8_t has_friend(void *s, uint64_t id, int f) { (void)s; (void)f; return (uint8_t)(id & 1); }
static uint8_t session(void *s, const void *ident) { (void)s; volatile uint8_t x = ((const uint8_t *)ident)[135]; (void)x; return 1; }
static int recv_msgs(void *s, int ch, void **out, int max)
{
    (void)s; (void)ch;
    if (!has_msg || max < 1)
        return 0;
    has_msg = 0;
    the_msg.data = msg_len ? msg_buf : NULL;
    the_msg.size = msg_len ? (int32_t)msg_len : (int32_t)(in_n & 1 ? -1 : 0);
    out[0] = &the_msg;
    return 1;
}
static void release(void *m) { (void)m; }
static void id_set(void *ident, uint64_t id) { memset(ident, 0, 136); memcpy((uint8_t *)ident + 8, &id, 8); }
static uint64_t id_get(const void *ident) { uint64_t v; memcpy(&v, (const uint8_t *)ident + 8, 8); return v; }
static void relay(void *s) { (void)s; }
static uint8_t config(void *s, int a, int b, intptr_t o, int t, const void *v) { (void)s; (void)a; (void)b; (void)o; (void)t; (void)v; return 1; }
static void unreached(void) { abort(); }

static void *sym(void *ctx, const char *name)
{
    (void)ctx;
    if (strstr(name, "_v0"))
        return (void *)iface;
    if (strstr(name, "GetSteamID64")) return (void *)id_get;
    if (strstr(name, "SetSteamID64")) return (void *)id_set;
    if (strstr(name, "GetSteamID")) return (void *)get_id;
    if (strstr(name, "HasFriend")) return (void *)has_friend;
    if (strstr(name, "SessionWithUser")) return (void *)session;
    if (strstr(name, "ReceiveMessagesOnChannel")) return (void *)recv_msgs;
    if (strstr(name, "Message_t_Release")) return (void *)release;
    if (strstr(name, "InitRelayNetworkAccess")) return (void *)relay;
    if (strstr(name, "SetConfigValue")) return (void *)config;
    return (void *)unreached;   /* nothing else is reached from recv, join_request and close_all */
}
static int enter(void *c) { (void)c; if (entered) abort(); entered = 1; return 1; }
static void leave(void *c) { (void)c; if (!entered) abort(); entered = 0; }
static int take(void *c, mpnet_cb *out) { (void)c; if (!rn) return 0; *out = ring[0]; memmove(ring, ring + 1, --rn * sizeof *ring); return 1; }

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    static const mp_log quiet = { NULL, NULL, MP_LOG_ERROR };
    mp_host h = { .abi = MPNET_ABI, .steam_sym = sym, .steam_enter = enter, .steam_leave = leave, .cb_take = take };
    mp_steam_flat f;
    mp_steam_api api;
    in_n = size;
    rn = 0;
    has_msg = entered = 0;
    if (mp_steam_flat_init(&f, &h, &quiet, &api) != 0)
        abort();
    uint8_t out[512];
    char connect[300];
    uint64_t from;
    for (size_t at = 0; at + 3 <= size;) {
        uint8_t kind = data[at];
        size_t len = (size_t)data[at + 1] | (size_t)data[at + 2] << 8;
        at += 3;
        if (len > size - at)
            len = size - at;
        const uint8_t *b = data + at;
        at += len;
        switch (kind & 3) {
        case 0:
            if (rn < MPNET_CB_RING_SLOTS) {
                mpnet_cb *c = &ring[rn++];
                memset(c, 0, sizeof *c);
                c->id = (kind >> 2) % 3 == 0 ? MPNET_CB_SESSION_REQUEST : (kind >> 2) % 3 == 1 ? MPNET_CB_JOIN_REQUESTED : MPNET_CB_SESSION_FAILED;
                c->len = len > MPNET_CB_DATA_MAX ? MPNET_CB_DATA_MAX : (uint32_t)len;
                c->dropped = kind >> 5;
                memcpy(c->data, b, c->len);
            }
            break;
        case 1:
            msg_len = (uint32_t)len;
            memcpy(msg_buf, b, len);
            has_msg = 1;
            break;
        case 2: {
            long r = api.recv(api.ctx, &from, out, (uint32_t)(len % sizeof out));
            if (r > (long)sizeof out)
                abort();
            break;
        }
        default: {
            size_t cap = len % sizeof connect;
            if (api.join_request(api.ctx, &from, connect, cap) == 1 && (cap == 0 || strlen(connect) >= cap || strlen(connect) > MP_INVITE_MAX_CHARS))
                abort();
            break;
        }
        }
    }
    mp_steam_flat_close_all(&f);
    if (entered || f.naccepted)
        abort();
    return 0;
}
