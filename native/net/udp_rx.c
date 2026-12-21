/* UDP transport, part 2: what arrives. One datagram at a time through the rules of LiteNetLib 2.0.0 (NetManager.HandleMessageReceived,
 * NetPeer.ProcessPacket) as far as the relay uses them; anything else is dropped and counted. */
#include "udp_int.h"
#include "monocypher.h"
#include "plat.h"

#define DOTNET_EPOCH_MS 62135596800000ULL
#define MERGED_GUARD    (LNL_MAX_DATAGRAM / 3u + 1u)

static size_t header_size(unsigned prop)
{
    switch (prop) {
    case LNL_P_CHANNELED: case LNL_P_ACK: return 4;
    case LNL_P_PING: return 3;
    case LNL_P_PONG: return 11;
    case LNL_P_DISCONNECT: return 9;
    case LNL_P_CONNECT_REQUEST: return 18;
    case LNL_P_CONNECT_ACCEPT: return 15;
    default: return 1;
    }
}

/* NetPacket.Verify */
static int verify(const uint8_t *d, size_t len)
{
    unsigned prop = d[0] & 31u;
    if (len < 1 || prop >= LNL_P_TOTAL)
        return 0;
    size_t h = header_size(prop);
    return len >= h && (!(d[0] & 0x80u) || len >= h + LNL_FRAG_HDR);
}

static int seq_rel(unsigned n, unsigned e)   /* NetUtils.RelativeSequenceNumber */
{
    return (int)((n + UDP_SEQ_MOD - e + UDP_SEQ_MOD / 2) % UDP_SEQ_MOD) - UDP_SEQ_MOD / 2;
}

static void send_shutdown_ok(udp_state *st, const plat_addr *to)
{
    uint8_t d = LNL_P_SHUTDOWN_OK;
    udp_raw_send(st, to, &d, 1);
}

void udp_send_accept(udp_state *st, udp_peer *p)
{
    uint8_t a[UDP_ACCEPT_BYTES];
    a[0] = LNL_P_CONNECT_ACCEPT;
    udp_wr64(a + 1, p->conn_time);
    a[9] = p->conn_num;
    a[10] = p->reused;
    udp_wr32(a + 11, (uint32_t)(p - st->peer));
    udp_raw_send(st, &p->addr, a, sizeof a);
}

static void send_pong(udp_state *st, udp_peer *p, unsigned seq)
{
    uint8_t d[11];
    d[0] = (uint8_t)(LNL_P_PONG | (p->conn_num & 3u) << 5);
    udp_wr16(d + 1, seq);
    udp_wr64(d + 3, (plat_wall_ms() + DOTNET_EPOCH_MS) * 10000ULL);
    udp_raw_send(st, &p->addr, d, sizeof d);
}

/* ---------------------------------------------------------------- connect request (host) */
static int parse_version(const uint8_t *d, size_t n, const uint8_t **s, size_t *sl)
{
    if (n < 2)
        return 0;
    size_t sz = udp_rd16(d);
    if (sz > 0 && sz - 1 > n - 2)
        return 0;
    *s = d + 2;
    *sl = sz ? sz - 1 : 0;
    return 1;
}

static int is_version(const uint8_t *s, size_t sl, const char *v, size_t vl) { return sl == vl && memcmp(s, v, vl) == 0; }

static unsigned live_count(const udp_state *st)
{
    unsigned n = 0;
    for (unsigned i = 0; i < UDP_PEERS; i++)
        n += st->peer[i].state == PS_LIVE;
    return n;
}

static int pending_full(const udp_state *st, const mp_sender_key *k)
{
    unsigned all = 0, same = 0;
    for (unsigned i = 0; i < UDP_PEERS; i++) {
        const udp_peer *p = &st->peer[i];
        if (p->state != PS_PENDING)
            continue;
        all++;
        same += memcmp(p->skey.b, k->b, sizeof k->b) == 0;
    }
    return all >= MP_PREAUTH_MAX_PEERS || same >= MP_PREAUTH_MAX_PER_SENDER;
}

/* A peer that already exists at this address. 1: the request is handled or ignored; 0: go on as a new connection.
 * *conn gets the connection number of the new peer. */
static int request_for_known(udp_state *st, udp_peer *p, uint64_t ctime, uint8_t *conn, uint8_t *reused)
{
    if (p->state == PS_SHUT) {
        if (ctime < p->conn_time)
            return 1;
    } else {
        if (ctime == p->conn_time) {
            udp_send_accept(st, p);
            return 1;
        }
        if (ctime < p->conn_time)
            return 1;
        if (p->state == PS_LIVE)
            udp_closed(st, p, p->closing ? p->close_why : MP_WHY_REMOTE);
    }
    *conn = (uint8_t)((p->conn_num + 1u) & 3u);
    *reused = 1;
    udp_peer_free(st, p);
    return 0;
}

static void on_request(udp_state *st, const plat_addr *from, const uint8_t *d, size_t len)
{
    unsigned asz = d[17];
    if (udp_rd32(d + 1) != UDP_PROTOCOL_ID || (asz != 16 && asz != 28)) {
        st->stats.bad_datagrams++;
        return;
    }
    uint64_t ctime = udp_rd64(d + 5);
    uint8_t conn = (uint8_t)((d[0] >> 5) & 3u), reused = 0;
    udp_peer *known = udp_peer_find(st, from);
    if (known && request_for_known(st, known, ctime, &conn, &reused))
        return;
    mp_sender_key key;
    mp_sender_key_of(&key, from);
    if (mp_guard_begin(st->guard, &key, st->now) != MP_GUARD_ALLOW) {
        st->stats.guard_drops++;
        return;
    }
    const uint8_t *ver = NULL;
    size_t vl = 0, off = UDP_REQUEST_MIN + asz;
    if (!(len >= off && parse_version(d + off, len - off, &ver, &vl)) ||
        !is_version(ver, vl, st->version, st->version_len)) {
        if (ver && is_version(ver, vl, st->other_version, st->other_len))
            return;   /* the other kind of link: silence, like a closed port */
        udp_raw_disconnect(st, from, (d[0] >> 5) & 3u, ctime, MP_REJECT_VERSION_MISMATCH);
        return;
    }
    if (!st->room || live_count(st) >= MP_MAX_REMOTE_PEERS) {
        udp_raw_disconnect(st, from, (d[0] >> 5) & 3u, ctime, MP_REJECT_SESSION_FULL);
        return;
    }
    if (pending_full(st, &key)) {
        st->stats.preauth_drops++;
        return;
    }
    udp_peer *p = udp_peer_alloc(st, from, conn, ctime);
    if (!p) {
        st->stats.preauth_drops++;
        return;
    }
    p->reused = reused;
    p->since = p->last_rx = p->last_req = st->now;
    p->next_ping = st->now + UDP_PING_MS;
    udp_send_accept(st, p);
}

/* ---------------------------------------------------------------- accept and disconnect */
static void on_accept(udp_state *st, udp_peer *p, const uint8_t *d)
{
    if (st->role != UDP_ROLE_JOINER || p->state != PS_CONNECTING || udp_rd64(d + 1) != p->conn_time || d[9] >= 4 ||
        d[10] > 1 || (udp_rd32(d + 11) & 0x80000000u)) {
        st->stats.bad_datagrams++;
        return;
    }
    p->conn_num = d[9];
    p->chan.conn_num = d[9];
    if (p->attempts == 1)
        udp_rtt_sample(p, st->now - p->last_req);
    p->state = PS_PENDING;
    p->last_rx = st->now;
    p->next_ping = st->now + UDP_PING_MS;
    udp_hs_joiner_begin(st, p);
}

static int reason_of(const uint8_t *d, size_t len, int none)
{
    if (len > UDP_DISCONNECT_MIN) {
        if (d[UDP_DISCONNECT_MIN] == MP_REJECT_WRONG_CODE) return MP_WHY_WRONG_CODE;
        if (d[UDP_DISCONNECT_MIN] == MP_REJECT_SESSION_FULL) return MP_WHY_SESSION_FULL;
        if (d[UDP_DISCONNECT_MIN] == MP_REJECT_VERSION_MISMATCH) return MP_WHY_VERSION_MISMATCH;
    }
    return none;
}

static void on_disconnect(udp_state *st, udp_peer *p, const plat_addr *from, const uint8_t *d, size_t len)
{
    if (!p) {
        send_shutdown_ok(st, from);
        return;
    }
    if (udp_rd64(d + 1) != p->conn_time || ((d[0] >> 5) & 3u) != p->conn_num)
        return;
    switch (p->state) {
    case PS_SHUT:
        send_shutdown_ok(st, from);   /* first: sealed while the peer still holds the key */
        udp_peer_free(st, p);
        break;
    case PS_CONNECTING:   /* a refusal, in the host's words */
        udp_joiner_fail(st, p, reason_of(d, len, MP_WHY_WRONG_CODE), 0);
        break;
    case PS_PENDING:
        send_shutdown_ok(st, from);
        if (st->role == UDP_ROLE_HOST)
            udp_peer_free(st, p);
        else
            udp_joiner_fail(st, p, reason_of(d, len, MP_WHY_REMOTE), 0);
        break;
    case PS_LIVE:
        if (!p->closing) {   /* what it sent before is still delivered; the CLOSED event follows the last message */
            p->closing = 1;
            p->close_why = (uint8_t)reason_of(d, len, MP_WHY_REMOTE);
        }
        send_shutdown_ok(st, from);
        break;
    default:
        break;
    }
}

/* ---------------------------------------------------------------- packets of a known peer */
static void process(udp_state *st, udp_peer *p, const uint8_t *d, size_t len, int merged)
{
    unsigned prop = d[0] & 31u;
    switch (prop) {
    case LNL_P_PING:
        if (seq_rel(udp_rd16(d + 1), p->pong_seq) > 0) {
            p->pong_seq = udp_rd16(d + 1);
            send_pong(st, p, p->pong_seq);
        }
        break;
    case LNL_P_PONG:
        if (p->ping_open && udp_rd16(d + 1) == p->ping_seq) {
            p->ping_open = 0;
            udp_rtt_sample(p, st->now - p->ping_sent);
        }
        break;
    case LNL_P_CHANNELED: case LNL_P_ACK:
        if (lnl_chan_rx(&p->chan, d, len) == 1)
            st->stats.window_drops++;
        break;
    case LNL_P_MERGED:
        if (merged)
            break;   /* nested: skipped */
        for (size_t off = 1, n = 0; off + 2 <= len && n < MERGED_GUARD; n++) {
            size_t sz = udp_rd16(d + off);
            off += 2;
            if (sz == 0 || sz > len - off || !verify(d + off, sz))
                break;
            const uint8_t *in = d + off;
            off += sz;
            if (((in[0] >> 5) & 3u) == p->conn_num && (in[0] & 31u) != LNL_P_MERGED)
                process(st, p, in, sz, 1);
        }
        break;
    default:   /* MtuCheck, MtuOk, Empty, Unreliable: only the timer */
        break;
    }
}

static void on_peer_packet(udp_state *st, udp_peer *p, const uint8_t *d, size_t len, int authed)
{
    unsigned prop = d[0] & 31u;
    if (p->state == PS_CONNECTING)
        return;
    if (p->state == PS_SHUT) {
        if (prop == LNL_P_SHUTDOWN_OK)
            udp_peer_free(st, p);
        return;
    }
    if (((d[0] >> 5) & 3u) != p->conn_num || p->closing)
        return;
    if (!authed && p->state == PS_PENDING && len > MP_PREAUTH_MAX_BYTES) {   /* plan 3, Pre-Auth: nothing plain over the limit is read before the proof */
        if (st->role == UDP_ROLE_HOST)
            udp_peer_shut(st, p, 0);
        else
            udp_joiner_fail(st, p, MP_WHY_UNREACHABLE, 1);
        return;
    }
    p->last_rx = st->now;
    process(st, p, d, len, 0);
}

/* ---------------------------------------------------------------- PF-12: sealed datagrams */
static int replay_fresh(const udp_peer *p, uint64_t n)
{
    if (!p->rx_any || n > p->rx_max)
        return 1;
    uint64_t back = p->rx_max - n;
    return back < UDP_REPLAY_WINDOW && !(p->rx_win >> back & 1u);
}

static void replay_mark(udp_peer *p, uint64_t n)
{
    if (!p->rx_any || n > p->rx_max) {
        uint64_t shift = p->rx_any ? n - p->rx_max : UDP_REPLAY_WINDOW;
        p->rx_win = shift >= UDP_REPLAY_WINDOW ? 1u : p->rx_win << shift | 1u;
        p->rx_max = n;
        p->rx_any = 1;
    } else {
        p->rx_win |= 1ULL << (p->rx_max - n);
    }
}

static void on_datagram(udp_state *st, const plat_addr *from, uint8_t *d, size_t len, int authed);

/* Opens in place; only a datagram that passes the tag and the replay window goes on, as the LiteNetLib datagram inside. */
static void on_sealed(udp_state *st, const plat_addr *from, uint8_t *d, size_t len)
{
    udp_peer *p = udp_peer_find(st, from);
    if (!p || !p->keyed || len <= UDP_SEAL_BYTES || len > LNL_MAX_DATAGRAM) {
        st->stats.auth_drops++;
        return;
    }
    uint64_t n = udp_rd64(d + 1);
    size_t plen = len - UDP_SEAL_BYTES;
    uint8_t nonce[24];
    udp_nonce(nonce, st->role != UDP_ROLE_HOST, n);
    if (n >= UDP_SEAL_LIMIT || !replay_fresh(p, n) ||
        crypto_aead_unlock(d + UDP_SEAL_HDR, d + UDP_SEAL_HDR + plen, p->aead, nonce, d, UDP_SEAL_HDR, d + UDP_SEAL_HDR, plen)) {
        st->stats.auth_drops++;
        return;
    }
    replay_mark(p, n);
    on_datagram(st, from, d + UDP_SEAL_HDR, plen, 1);
}

static void on_datagram(udp_state *st, const plat_addr *from, uint8_t *d, size_t len, int authed)
{
    unsigned prop;
    if (!authed && len >= 1 && d[0] == UDP_SEAL_MARK) {
        on_sealed(st, from, d, len);
        return;
    }
    if (len > LNL_MAX_DATAGRAM || !verify(d, len)) {
        st->stats.bad_datagrams++;
        return;
    }
    if (!authed) {   /* a sealed link takes nothing plain, not even a connect request or a goodbye */
        const udp_peer *k = udp_peer_find(st, from);
        if (k && k->sealed) {
            st->stats.auth_drops++;
            return;
        }
    }
    prop = d[0] & 31u;
    if (prop == LNL_P_BROADCAST || prop == LNL_P_UNCONNECTED || prop == LNL_P_NAT) {
        st->stats.bad_datagrams++;
        return;
    }
    if (prop == LNL_P_CONNECT_REQUEST) {
        if (st->role == UDP_ROLE_HOST)
            on_request(st, from, d, len);
        else
            st->stats.bad_datagrams++;
        return;
    }
    udp_peer *p = udp_peer_find(st, from);
    if (prop == LNL_P_DISCONNECT) {
        on_disconnect(st, p, from, d, len);
    } else if (!p || prop == LNL_P_PEER_NOT_FOUND || prop == LNL_P_INVALID_PROTOCOL) {
        st->stats.bad_datagrams++;   /* the reference answers an unknown peer with PeerNotFound; we stay silent */
    } else if (prop == LNL_P_CONNECT_ACCEPT) {
        on_accept(st, p, d);
    } else {
        on_peer_packet(st, p, d, len, authed);
    }
}

void udp_rx_poll(udp_state *st)
{
    unsigned socks = st->cfg.io ? 1u : st->nsock;
    for (unsigned s = 0; s < socks; s++) {
        for (unsigned n = 0; n < UDP_RX_BUDGET && udp_free_events(st) >= 8; n++) {
            plat_addr from;
            long r = st->cfg.io ? st->cfg.io->recv(st->cfg.io->ctx, &from, st->rx, UDP_RX_BYTES)
                                : plat_udp_recv(&st->sock[s], &from, st->rx, UDP_RX_BYTES);
            if (r == MP_E_AGAIN)
                break;
            st->stats.datagrams++;
            if (r == MP_E_LIMIT || r == 0) {
                st->stats.bad_datagrams++;
                continue;
            }
            if (r < 0)
                break;
            on_datagram(st, &from, st->rx, (size_t)r, 0);
        }
    }
}
