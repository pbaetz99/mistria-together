/* See sess.h. Port of Modes/AutoRelay.cs, Modes/RelayHost.cs, Modes/RelayClient.cs, Networking/ClientSession.cs and
 * Networking/StateSendGate.cs on one thread. Above the 800-line soft ceiling on purpose: host, joiner and the control are one
 * state machine over the same mp_sess fields; what is only Steam (invitations, keys of an invited join) is in sess_steam.c. */
#include "sess.h"
#include "codec.h"
#include "crypto.h"
#include "mp_err.h"
#include "monocypher.h"
#include <string.h>

#define CONNECTION_KEY "momi-mp"
#define HOST_OWNER 0u   /* the host's own player in the bindings: transports never hand out handle 0 */

/* ---------- StateSendGate ---------- */

void mp_state_gate_init(mp_state_gate *g, uint32_t min_gap_ms)
{
    memset(g, 0, sizeof *g);
    g->min_gap = min_gap_ms;
}

/* 1 = send (recorded), 0 = unchanged, -1 = changed but within min_gap of the last one (ask again later) */
int mp_state_gate_pass(mp_state_gate *g, const uint8_t *raw, size_t len, uint64_t now_ms)
{
    uint8_t h[32];
    mp_sha256(h, raw, len);
    if (g->has && g->len == len && memcmp(h, g->sha, sizeof h) == 0)
        return 0;
    if (g->has && now_ms - g->sent_at < g->min_gap)
        return -1;
    memcpy(g->sha, h, sizeof h);
    g->len = (uint32_t)len;
    g->sent_at = now_ms;
    g->has = 1;
    return 1;
}

/* ---------- small helpers ---------- */

static const mp_log *LOG(const mp_sess *s) { return s->cfg.log; }

static const char *why_key(int why, const mp_transport *t)
{
    switch (why) {
    case MP_WHY_UNREACHABLE: return t && t->kind == MP_TR_STEAM ? "unreachable_steam" : "unreachable";
    case MP_WHY_WRONG_CODE: return "wrong_code";
    case MP_WHY_SESSION_FULL: return "session_full";
    case MP_WHY_VERSION_MISMATCH: return "version_mismatch";
    case MP_WHY_STEAM_OFF: return "steam_off";
    case MP_WHY_NO_PARTNER: return "steam_no_partner";
    case MP_WHY_INVITE_ONLY: return "invite_needed";
    case MP_WHY_INVITE_WAITS: return "invite_waits";
    default: return NULL;
    }
}

static uint64_t wall_now(const mp_sess *s)
{
    const mp_report_env *r = s->cfg.rep;
    return r && r->wall_ms ? r->wall_ms(r->ctx) : plat_wall_ms();
}

static int is_space(char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\v' || c == '\f'; }

static int ieq(const char *a, size_t n, const char *lit)
{
    size_t k = strlen(lit);
    if (n != k)
        return 0;
    for (size_t i = 0; i < n; i++) {
        char x = a[i], y = lit[i];
        if (x >= 'A' && x <= 'Z')
            x = (char)(x - 'A' + 'a');
        if (x != y)
            return 0;
    }
    return 1;
}

/* RelayProtocol.IsUsableCode and KeyFor into key (MP_SESS_KEY_MAX + 1) and *len; 0 = not a usable code.
 * shortcut: Trim() of ASCII white space only, upgrade if a code with other space shows up */
int mp_sess_make_key(char *key, size_t *len, const char *code)
{
    size_t a = 0, b = strlen(code);
    while (a < b && is_space(code[a]))
        a++;
    while (b > a && is_space(code[b - 1]))
        b--;
    if (b == a || ieq(code + a, b - a, CONNECTION_KEY))
        return 0;
    memcpy(key, CONNECTION_KEY "/", 8);
    memcpy(key + 8, code + a, b - a);
    *len = 8 + (b - a);
    key[*len] = 0;
    return 1;
}

static void status(mp_sess *s, const char *state, const char *role, uint32_t peers, const char *detail)
{
    (void)mp_status_set(s->cfg.files, state, role, peers, detail);
}

static uint32_t host_peers(const mp_sess *s)
{
    uint32_t n = 0;
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS; i++)
        n += s->peer[i].used;
    return n;
}

static void host_refresh(mp_sess *s) { status(s, "listening", "host", host_peers(s), s->detail); }

/* a line a peer could cause once per packet goes to the log at most once a minute */
static int log_due(mp_sess *s, int kind) { return mp_gate_pass(&s->log_gate[kind], s->now, MP_SESS_LOG_GAP_MS); }

/* hands a text of the partner's side to the mod once; MP_E_AGAIN: offer it again next round */
static int offer_remote(mp_sess *s, const uint8_t *text, uint32_t len)
{
    uint8_t h[32];
    if (s->now < s->offer_retry_at)
        return MP_E_AGAIN;
    mp_sha256(h, text, len);
    if (s->remote_sent && s->remote_sent_len == len && memcmp(h, s->remote_sha, sizeof h) == 0)
        return MP_OK;
    int r = s->cfg.ch->ops->send(s->cfg.ch, text, len);
    if (r == MP_OK) {
        memcpy(s->remote_sha, h, sizeof h);
        s->remote_sent_len = len;
        s->remote_sent = 1;
    } else if (r != MP_E_AGAIN && log_due(s, MP_SESS_LOG_OFFER)) {
        mp_logf(LOG(s), MP_LOG_ERROR, "[RELAY] Could not hand the partner's state to the game (%d).", r);
    }
    /* a file held open (Windows sharing): again in a second, like RelayHost's lastRemote that is set only on success */
    if (r != MP_E_IO)
        return r;
    s->offer_retry_at = s->now + MP_SESS_OFFER_RETRY_MS;
    return MP_E_AGAIN;
}

static void clear_remote(mp_sess *s)
{
    s->cfg.ch->ops->clear(s->cfg.ch);
    s->remote_sent = 0;
    s->remote_due = s->host_remote_due = 0;
    s->offer_retry_at = 0;
}

/* ---------- sending to the partner ---------- */

static int send_to(mp_transport *t, uint32_t h, int cls, const uint8_t *pkt, size_t len)
{
    if (!t || !h)
        return MP_E_AGAIN;
    if (len > t->max_packet)
        return MP_E_LIMIT;
    return t->ops->send(t, h, cls, pkt, (uint32_t)len);
}

/* state[], partner_send and build_players know one remote peer only */
_Static_assert(MP_MAX_REMOTE_PEERS == 1u, "the session holds one remote peer");

/* the partner of this side: the joiner's link, or the host's one peer */
static int partner_send(mp_sess *s, int cls, const uint8_t *pkt, size_t len)
{
    if (s->role == MP_SESS_JOIN)
        return send_to(s->t, s->link, cls, pkt, len);
    if (s->role == MP_SESS_HOST && s->peer[0].used)
        return send_to(s->peer[0].t, s->peer[0].h, cls, pkt, len);
    return MP_E_AGAIN;
}

static int send_json(mp_sess *s, mp_transport *t, uint32_t h, int cls, const uint8_t *json, size_t len)
{
    int n = mp_codec_enc_json(s->pkt, sizeof s->pkt, json, len);
    return n < 0 ? n : send_to(t, h, cls, s->pkt, (size_t)n);
}

static int send_msg(mp_sess *s, mp_transport *t, uint32_t h, int kind)
{
    mp_msg m;
    uint8_t json[64];
    memset(&m, 0, sizeof m);
    m.kind = kind;
    int n = mp_msg_encode(json, sizeof json, &m);
    return n < 0 ? n : send_json(s, t, h, MP_SEND_CONTROL, json, (size_t)n);
}

static int snap_send(void *ctx, const uint8_t *pkt, size_t len) { return partner_send(ctx, MP_SEND_SNAPSHOT, pkt, len); }
static int report_send(void *ctx, const uint8_t *pkt, size_t len) { return partner_send(ctx, MP_SEND_CONTROL, pkt, len); }
static uint64_t sess_now(void *ctx) { return ((mp_sess *)ctx)->now; }

/* ---------- the host's players packet (RelayHost.BuildRemoteJson) ---------- */

/* {"players":[...]} with every state but the one of player exclude (NULL: none) into out; its length or MP_E_LIMIT */
static long build_players(const mp_sess *s, uint8_t *out, size_t cap, const char *exclude, uint32_t exclude_len)
{
    static const char head[] = "{\"players\":[", tail[] = "]}";
    size_t n = sizeof head - 1;
    if (cap < n + sizeof tail)
        return MP_E_LIMIT;
    memcpy(out, head, n);
    int first = 1;
    /* the states dictionary of the relay: one entry per id, the host's own wins over a joiner claiming the same id */
    for (unsigned i = 0; i <= MP_MAX_REMOTE_PEERS; i++) {
        const uint8_t *src;
        size_t len;
        const char *pid;
        uint32_t pid_len;
        if (i == 0) {
            if (!s->host_has)
                continue;
            src = s->own, len = s->own_len, pid = s->host_pid, pid_len = s->host_pid_len;
        } else {
            const mp_sess_peer *p = &s->peer[i - 1];
            if (!p->used || !p->has_pid || !p->state_len ||
                (s->host_has && p->pid_len == s->host_pid_len && memcmp(p->pid, s->host_pid, p->pid_len) == 0))
                continue;
            src = s->state, len = p->state_len, pid = p->pid, pid_len = p->pid_len;
        }
        if (exclude && pid_len == exclude_len && memcmp(pid, exclude, pid_len) == 0)
            continue;
        if (n + !first + len + sizeof tail - 1 > cap)
            return MP_E_LIMIT;
        if (!first)
            out[n++] = ',';
        memcpy(out + n, src, len);
        n += len;
        first = 0;
    }
    memcpy(out + n, tail, sizeof tail - 1);
    return (long)(n + sizeof tail - 1);
}

/* PushToAll: also to a peer that has sent no state yet (MODLOG, PLAN-LOBBY 3.2). throttled_only: only peers whose last
 * state was held back by the 100 ms gap. */
static void push_all(mp_sess *s, int throttled_only)
{
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS; i++) {
        mp_sess_peer *p = &s->peer[i];
        if (!p->used || (throttled_only && !p->push_due))
            continue;
        s->pkt[0] = MP_PKT_JSON;
        long n = build_players(s, s->pkt + 1, MP_MAX_JSON_BYTES, p->has_pid ? p->pid : NULL, p->pid_len);
        if (n < 0) {
            if (log_due(s, MP_SESS_LOG_BIG))
                mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] The players packet is over %u bytes; not sent.", (unsigned)MP_MAX_JSON_BYTES);
            p->push_due = 0;
            continue;
        }
        int g = mp_state_gate_pass(&p->gate, s->pkt + 1, (size_t)n, s->now);
        p->push_due = g < 0;
        int r = g == 1 ? send_to(p->t, p->h, MP_SEND_STATE, s->pkt, (size_t)n + 1) : MP_OK;
        if (r == MP_E_FULL || r == MP_E_AGAIN) {
            p->gate.len = 0;   /* not sent: the gate must not take it for the last one, it goes again next round */
            p->push_due = 1;
        }
        if (r != MP_OK && log_due(s, MP_SESS_LOG_FULL))
            mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] State update not sent (%d); a full outbox is tried again.", r);
    }
}

/* ---------- ending and starting (AutoRelay) ---------- */

static void host_drop_peer(mp_sess *s, mp_sess_peer *p)
{
    char pid[MP_PB_ID_MAX];
    (void)mp_bindings_release(&s->bind, p->h, pid, sizeof pid);
    crypto_wipe(p, sizeof *p);   /* her Steam id and key with it */
    mp_sess_fig_key(s);
    s->host_remote_due = s->host_has;
    mp_snap_tx_close(&s->tx);
}

/* closes the open door or link; the transport reports nothing after stop, so the session drops its peers itself */
static void close_door(mp_sess *s)
{
    if (s->t)
        s->t->ops->stop(s->t);
    if (s->role == MP_SESS_HOST)
        mp_sess_host_invites_stop(s);
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS; i++)
        if (s->peer[i].used)
            host_drop_peer(s, &s->peer[i]);
    if (s->role == MP_SESS_JOIN) {
        mp_snap_rx_close(&s->rx);
    }
    s->t = NULL;
    s->link = 0;
    s->trying = 0;
}

/* AutoRelay.TearDown */
static void end_session(mp_sess *s)
{
    if (s->role == MP_SESS_JOIN)
        mp_sess_fig_join_drain(s);   /* she leaves: her last figure parts go before the link closes (FigureOutbox.Drain) */
    close_door(s);
    mp_sess_fig_reset(s);
    clear_remote(s);
    s->role = MP_SESS_OFF;
    s->alive = 0;
    s->detail = NULL;
    s->host_has = 0;   /* a new host session takes its own state anew from own[] */
    if (s->waits)
        mp_sess_wait_end(s);
    s->waits = 0;
    s->wait_at = 0;   /* the next join drops a leftover invitation file again */
    crypto_wipe(s->key, sizeof s->key);
    crypto_wipe(s->spare, sizeof s->spare);
    s->key_len = s->spare_len = 0;
    s->key_token = 0;
}

static void host_take_own(mp_sess *s, const uint8_t *src, uint32_t len);

/* the host's door: UDP while the Steam box is off, Steam while it is on (plan S17 rule 2) */
static void host_open(mp_sess *s, int32_t port)
{
    s->detail = NULL;
    if (s->steam && !s->cfg.steam) {
        s->detail = "steam_off";
        mp_logf(LOG(s), MP_LOG_INFO, "[HOST] Play over Steam is on, but there is no Steam here; the farm is not open.");
        host_refresh(s);
        s->alive = 1;
        return;
    }
    if (!s->steam && s->join_rule != MP_JOIN_CODE) {
        /* the UDP door knows nobody but by the code: under "invite" or "friends" it stays shut (AP2 point 3) */
        mp_logf(LOG(s), MP_LOG_INFO, "[HOST] Only invited players or friends may join; that needs Play over Steam. The farm is not open on the network.");
        status(s, "error", "host", 0, "invite_only");
        s->alive = 1;   /* a rule change to "code" opens it */
        return;
    }
    mp_transport *t = s->steam ? s->cfg.steam : s->cfg.udp;
    if (s->steam)
        mp_sess_host_invites_stop(s);   /* files a crash left: an old request must not invite a row of the new list */
    mp_tr_target at;
    memset(&at, 0, sizeof at);
    if (!s->steam && plat_addr_parse("0.0.0.0", (uint16_t)port, &at.addr) != MP_OK)
        return;
    int r = t->ops->listen(t, &at, s->key, s->key_len);
    if (r != MP_OK) {
        /* another program (or a relay) holds the port; the game shows this instead of "farm open" */
        mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] Port %d is already in use; the farm is not open.", (int)port);
        status(s, "error", "host", 0, r == MP_E_IO ? "port_busy" : "relay_error");
        s->alive = 0;
        return;
    }
    t->ops->set_room(t, 1);
    if (s->steam)
        (void)mp_steam_host_rule(t, s->join_rule == MP_JOIN_INVITE, s->pin);
    s->t = t;
    s->alive = 1;
    host_refresh(s);
    mp_logf(LOG(s), MP_LOG_INFO, "[HOST] Listening on :%d%s", (int)port, s->steam ? " (Steam)" : "");
}

static void join_attempt(mp_sess *s);

/* the keys of a join: an invitation's token first and the code as spare (SteamSetup.Client with spareKey), never the other way
 * round (M2: only the long token may fail without a strike); else the code. 0 with the status set: no join */

static void start(mp_sess *s, const mp_auto_act *act)
{
    end_session(s);
    status(s, act->state, act->role, 0, NULL);
    s->steam = act->steam;
    if (act->want.mode == MP_AUTO_OFF) {
        s->alive = 1;
        s->waits = act->want.waits;   /* the invitation wait runs in mp_sess_wait_tick */
        return;
    }
    if (act->want.mode == MP_AUTO_HOST) {
        if (!mp_sess_make_key(s->key, &s->key_len, act->want.code)) {
            /* no code means anyone who can reach the port could join: do not listen at all */
            mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] No join code set; set an invite code in the Co-op menu.");
            status(s, "error", "host", 0, "code_needed");
            return;
        }
        s->role = MP_SESS_HOST;
        mp_sess_fig_host_start(s);
        mp_sess_pin_load(s);
        host_open(s, act->want.port);
        host_take_own(s, s->own, s->own_len);
        return;
    }
    memset(&s->target, 0, sizeof s->target);
    if (!mp_sess_join_keys(s, act))
        return;
    s->role = MP_SESS_JOIN;
    s->alive = 1;
    s->retry_ms = MP_SESS_RETRY_MIN_MS;
    s->retry_at = s->now;
    int steam = act->want.invite > 0 || strcmp(act->want.where, MP_AUTO_STEAM_ADDR) == 0;   /* an invitation came over Steam */
    s->t = steam ? s->cfg.steam : s->cfg.udp;
    if (steam)
        mp_sess_pin_load(s);
    if (steam && !s->t) {
        status(s, "error", "join", 0, "steam_off");
        s->alive = 0;
        return;
    }
    if (!steam && plat_addr_parse(act->want.where, (uint16_t)act->want.port, &s->target.addr) != MP_OK)
        s->target.addr.family = 0;   /* not a numeric address: every attempt reports unreachable (UnknownHost) */
    if (s->cfg.diag) {
        char target[300];
        size_t w = strlen(act->want.where);
        if (w > 200)
            w = 200;
        memcpy(target, act->want.where, w);
        int k = 0;
        int32_t port = act->want.port;
        char digits[12];
        do digits[k++] = (char)('0' + port % 10); while ((port /= 10) > 0 && k < 11);
        target[w++] = ':';
        while (k > 0)
            target[w++] = digits[--k];
        target[w] = 0;
        mp_diag_session(s->cfg.diag, target);   /* BeginSession: reports queued for one host never go to another */
    }
    join_attempt(s);
}

/* The join right changed or a peer left: it takes effect at the next join, nobody is put out (AP2 point 1). */
static void host_rule_apply(mp_sess *s)
{
    if (s->role != MP_SESS_HOST || s->steam)
        return;
    if (s->t && s->join_rule != MP_JOIN_CODE) {
        if (host_peers(s))
            s->t->ops->set_room(s->t, 0);   /* the one inside stays; the door shuts when she leaves */
        else
            close_door(s), host_open(s, s->autom.running.port);
    } else if (!s->t && s->alive && s->join_rule == MP_JOIN_CODE) {
        host_open(s, s->autom.running.port);   /* it was shut by the rule */
    }
}

/* ---------- the control (mp_control.json) ---------- */

/* Remove in the lobby (AP-12): whoever is in goes, the pin and every token are void, so only a new invitation (or the
 * code under "code"/"friends") lets her back in */
static void host_forget(mp_sess *s)
{
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS; i++)
        if (s->peer[i].used)
            s->peer[i].t->ops->close(s->peer[i].t, s->peer[i].h, 0);
    mp_sess_pin_forget(s);
    mp_logf(LOG(s), MP_LOG_INFO, "[HOST] Removed the joiner; the partner pin and invitations are void.");
}

static void on_control(mp_sess *s, const uint8_t *raw, size_t n)
{
    mp_control c;
    mp_auto_act act;
    if (s->cfg.diag)
        mp_diag_control(s->cfg.diag, raw, n);
    if (mp_control_parse(raw, n, &c) != MP_OK) {
        mp_logf(LOG(s), MP_LOG_ERROR, "[AUTO] mp_control.json could not be read; keeping what runs.");
        crypto_wipe(&c, sizeof c);
        return;
    }
    int what = mp_auto_step(&s->autom, &c, s->alive, &act);
    int rule_moved = c.join != s->join_rule;
    s->join_rule = c.join;
    int64_t forget = c.forget;
    if (strcmp(s->fig_salt, c.fh_salt) != 0 && s->role == MP_SESS_HOST)
        mp_sess_fig_reset(s);   /* another farm: parts held for the last one must not go into this one's figure */
    memcpy(s->fig_salt, c.fh_salt, sizeof s->fig_salt);
    crypto_wipe(&c, sizeof c);
    if (forget > 0 && forget != s->forget_seen && s->role == MP_SESS_HOST) {   /* used up only once done */
        host_forget(s);
        s->forget_seen = forget;
    } else if (forget <= 0) {
        s->forget_seen = 0;
    }
    if (what == MP_AUTO_START) {
        start(s, &act);
    } else if (what == MP_AUTO_STEAM_DOOR && s->role == MP_SESS_HOST) {
        /* only the Steam box moved: switch doors (rule 2 keeps UDP closed while Steam is on) */
        close_door(s);
        s->steam = act.steam;
        host_open(s, act.want.port);
    } else if (rule_moved && s->role == MP_SESS_HOST) {
        if (s->t && s->t == s->cfg.steam)
            (void)mp_steam_host_rule(s->t, s->join_rule == MP_JOIN_INVITE, s->pin);
        host_rule_apply(s);
    }
    crypto_wipe(&act, sizeof act);
    mp_sess_fig_key(s);   /* the salt may have come or changed */
}

/* ---------- the host ---------- */

static mp_sess_peer *host_peer(mp_sess *s, uint32_t h)
{
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS; i++)
        if (s->peer[i].used && s->peer[i].h == h)
            return &s->peer[i];
    return NULL;
}

/* the host's own state (the newest out.json): into own[] only when it is a state with a usable player_id, else the last good
 * one stays (RelayHost keeps its state when PlayerState.Parse fails). src may be own[] itself. */
static void host_take_own(mp_sess *s, const uint8_t *src, uint32_t len)
{
    mp_msg m;
    char pid[MP_PB_ID_MAX];
    if (s->role != MP_SESS_HOST || !len || mp_msg_parse(src, len, &m) != MP_OK || m.kind != MP_MSG_STATE)
        return;
    int n = mp_json_str(src, &m.player_id, pid, sizeof pid);
    if (n <= 0 || mp_bindings_bind_local(&s->bind, HOST_OWNER, pid, (size_t)n) != MP_BIND_OK)
        return;
    memmove(s->own, src, len);
    s->own_len = len;
    memcpy(s->host_pid, pid, (size_t)n);
    s->host_pid_len = (uint32_t)n;
    s->host_has = 1;
    s->host_remote_due = 1;
    push_all(s, 0);
}

static void host_connected(mp_sess *s, const mp_tr_event *ev)
{
    mp_sess_peer *p = NULL;
    for (unsigned i = 0; i < MP_MAX_REMOTE_PEERS && !p; i++)
        if (!s->peer[i].used)
            p = &s->peer[i];
    if (!p) {
        mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] Rejected a second player: session is full.");
        s->t->ops->close(s->t, ev->peer, MP_REJECT_SESSION_FULL);
        return;
    }
    /* first: the event's data lives only until the next call on the transport (session.h), set_room is one */
    char label[MP_TR_LABEL_MAX + 1];
    uint32_t k = !ev->data ? 0 : ev->len < MP_TR_LABEL_MAX ? ev->len : MP_TR_LABEL_MAX;
    memcpy(label, ev->data ? (const char *)ev->data : "", k);
    label[k] = 0;
    memset(p, 0, sizeof *p);
    p->used = 1;
    p->h = ev->peer;
    p->t = s->t;
    mp_state_gate_init(&p->gate, s->t->throttles_states ? MP_SESS_STEAM_GAP_MS : 0);
    if (host_peers(s) >= MP_MAX_REMOTE_PEERS)
        s->t->ops->set_room(s->t, 0);
    host_refresh(s);
    mp_logf(LOG(s), MP_LOG_INFO, "[HOST] + %s", label);
    if (s->t->kind == MP_TR_STEAM) {
        p->steam_id = ev->peer_id;           /* authenticated by Steam: what her figure is filed under (AP-06) */
        mp_sess_pin_save(s, ev->peer_id);   /* the partner a later "invite" lets in without a token */
    }
    mp_sess_fig_key(s);
}

static void host_state(mp_sess *s, mp_sess_peer *p, const uint8_t *json, uint32_t len, const mp_msg *m)
{
    char pid[MP_PB_ID_MAX];
    int n = mp_json_str(json, &m->player_id, pid, sizeof pid);
    int r = n > 0 ? mp_bindings_bind(&s->bind, p->h, pid, (size_t)n) : MP_BIND_INVALID;
    if (r == MP_BIND_REBOUND) {
        if (log_due(s, MP_SESS_LOG_REBOUND))
            mp_logf(LOG(s), MP_LOG_INFO, "[HOST] The joiner switched player_id.");
    } else if (r == MP_BIND_DUPLICATE) {
        if (log_due(s, MP_SESS_LOG_DUPLICATE))
            mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] Rejected the joiner: player_id is already in use.");
        p->t->ops->close(p->t, p->h, 0);
        return;
    } else if (r != MP_BIND_OK) {
        if (!p->mismatch_logged)
            mp_logf(LOG(s), MP_LOG_ERROR, "[HOST] Dropping packets from the joiner: invalid player_id or one held by another player.");
        p->mismatch_logged = 1;
        return;
    }
    memcpy(p->pid, pid, (size_t)n);
    p->pid_len = (uint32_t)n;
    p->has_pid = 1;
    memcpy(s->state, json, len);
    p->state_len = len;
    s->host_remote_due = s->host_has;
    push_all(s, 0);
}

static void host_packet(mp_sess *s, mp_sess_peer *p, const uint8_t *data, uint32_t len)
{
    mp_packet pkt;
    mp_msg m;
    char name[MP_REPORT_NAME_MAX];
    if (mp_codec_decode(data, len, &pkt) != MP_OK)
        return;
    switch (pkt.kind) {
    case MP_PKT_CRASH:
        if (s->cfg.rep && mp_intake_accept(&s->crash_in, &p->crash_gate, p->has_pid, s->now, LOG(s)))
            (void)mp_crash_save_partner(s->cfg.rep, &pkt, wall_now(s), name);
        return;
    case MP_PKT_DIAG:
        if (s->cfg.rep && s->cfg.diag_work && mp_intake_accept(&s->diag_in, &p->diag_gate, p->has_pid, s->now, LOG(s)))
            (void)mp_diag_save_partner(s->cfg.rep, &pkt, wall_now(s), s->cfg.diag_work, MP_DIAG_PARTNER_WORK, name);
        return;
    case MP_PKT_FIGURE:
        mp_sess_fig_host_packet(s, &pkt);
        return;
    case MP_PKT_JSON:
        break;
    default:
        return;   /* update pieces (kind 4: the partner update is gone, U-3), a snapshot chunk never comes to a host */
    }
    if (mp_msg_parse(pkt.data, pkt.len, &m) != MP_OK)
        return;
    if (m.kind == MP_MSG_SNAP_REQ)
        mp_snap_tx_request(&s->tx);
    else if (m.kind == MP_MSG_STATE)
        host_state(s, p, pkt.data, pkt.len, &m);
    /* snap_begin and the rest never change a host's world (README, S13 role rules) */
}

static void host_event(mp_sess *s, const mp_tr_event *ev)
{
    mp_sess_peer *p = host_peer(s, ev->peer);
    if (ev->type == MP_EV_CONNECTED) {
        host_connected(s, ev);
    } else if (ev->type == MP_EV_PACKET && p) {
        host_packet(s, p, ev->data, ev->len);
    } else if (ev->type == MP_EV_CLOSED && p) {
        host_drop_peer(s, p);
        if (s->t)
            s->t->ops->set_room(s->t, 1);
        host_refresh(s);
        host_rule_apply(s);
        mp_logf(LOG(s), MP_LOG_INFO, "[HOST] The joiner disconnected (%s).", why_key(ev->why, s->t) ? why_key(ev->why, s->t) : "closed");
    } else if (ev->type == MP_EV_STATUS) {
        s->detail = ev->why == MP_WHY_LOCAL ? NULL : why_key(ev->why, s->t);
        host_refresh(s);
    }
}

static void host_tick(mp_sess *s)
{
    mp_sess_host_invites_tick(s);
    s->tx.pace = s->t && s->t->throttles_states ? MP_STEAM_SNAP_BYTES_PER_MS : 0;   /* Steam buffers 512 KiB at 1 MiB/s: unpaced, a state waited up to 0.5 s behind a world */
    mp_snap_tx_tick(&s->tx);
    mp_sess_fig_host_tick(s);
    push_all(s, 1);
    if (s->host_remote_due && s->host_has) {
        long n = build_players(s, s->remote, sizeof s->remote, s->host_pid, s->host_pid_len);
        if (n < 0 || offer_remote(s, s->remote, (uint32_t)n) != MP_E_AGAIN)
            s->host_remote_due = 0;
    }
}

/* ---------- the joiner ---------- */

static void join_attempt(mp_sess *s)
{
    if (s->t->kind == MP_TR_STEAM)   /* the transport forgets them at every stop */
        (void)mp_steam_join_opts(s->t, s->pin, s->spare_len ? s->spare : NULL, s->spare_len, s->key_token);
    int r = s->target.addr.family || s->t->kind == MP_TR_STEAM ? s->t->ops->connect(s->t, &s->target, s->key, s->key_len) : MP_E_FORMAT;
    if (r == MP_OK) {
        s->trying = 1;
        return;
    }
    /* a failure without a fixed key (socket error, no such address) is "unreachable" to the game, not "connecting" */
    mp_logf(LOG(s), MP_LOG_ERROR, "[CLIENT] Could not reach the host (%d); trying again.", r);
    status(s, "error", "join", 0, "unreachable");
    s->retry_at = s->now + s->retry_ms;
    s->retry_ms = s->retry_ms * 2 > MP_SESS_RETRY_MAX_MS ? MP_SESS_RETRY_MAX_MS : s->retry_ms * 2;
}

static void join_connected(mp_sess *s, const mp_tr_event *ev)
{
    s->link = ev->peer;
    s->trying = 0;
    s->retry_ms = MP_SESS_RETRY_MIN_MS;
    status(s, "connected", "join", 1, NULL);
    mp_logf(LOG(s), MP_LOG_INFO, "[CLIENT] Connected!");
    if (s->t->kind == MP_TR_STEAM)
        mp_sess_pin_save(s, ev->peer_id);
    s->state_sent = 0;
    s->own_due = 1;   /* the gate is new: the newest state goes again */
    mp_state_gate_init(&s->own_gate, s->t->throttles_states ? MP_SESS_STEAM_GAP_MS : 0);
    memset(&s->join_crash_gate, 0, sizeof s->join_crash_gate);
    (void)mp_snap_rx_init(&s->rx, s->cfg.files, LOG(s));
    /* every (re)connect needs a fresh world: events sent while we were away are lost */
    (void)send_msg(s, s->t, s->link, MP_MSG_SNAP_REQ);
}

static void join_closed(mp_sess *s, const mp_tr_event *ev)
{
    const char *problem = why_key(ev->why, s->t);
    s->link = 0;
    s->trying = 0;
    mp_snap_rx_close(&s->rx);
    clear_remote(s);
    status(s, problem ? "error" : "connecting", "join", 0, problem);
    if (ev->final) {
        /* every host we may ask has said the code is wrong a few times: asking on would only be guessing */
        mp_logf(LOG(s), MP_LOG_ERROR, "[CLIENT] The join code was refused several times; not trying again. Enter the right code, restart the game, then join again.");
        s->alive = 0;
        return;
    }
    mp_logf(LOG(s), MP_LOG_INFO, "[CLIENT] Reconnecting in %us...", (unsigned)(s->retry_ms / 1000u));
    s->retry_at = s->now + s->retry_ms;
    s->retry_ms = s->retry_ms * 2 > MP_SESS_RETRY_MAX_MS ? MP_SESS_RETRY_MAX_MS : s->retry_ms * 2;
}

static void join_packet(mp_sess *s, const uint8_t *data, uint32_t len)
{
    mp_packet pkt;
    mp_msg m;
    char name[MP_REPORT_NAME_MAX];
    if (mp_codec_decode(data, len, &pkt) != MP_OK)
        return;
    switch (pkt.kind) {
    case MP_PKT_CRASH:
        if (s->cfg.rep && mp_intake_accept(&s->crash_in, &s->join_crash_gate, 1, s->now, LOG(s)))
            (void)mp_crash_save_partner(s->cfg.rep, &pkt, wall_now(s), name);
        return;
    case MP_PKT_SNAPSHOT:
        mp_snap_rx_chunk(&s->rx, &pkt);
        return;
    case MP_PKT_JSON:
        break;
    default:
        return;   /* update pieces (kind 4) among them: the partner update is gone (U-3) */
    }
    if (mp_msg_parse(pkt.data, pkt.len, &m) != MP_OK)
        return;
    if (m.kind == MP_MSG_SNAP_BEGIN || m.kind == MP_MSG_SNAP_END || m.kind == MP_MSG_SNAP_DONE) {
        mp_snap_rx_control(&s->rx, &m);
    } else if (m.kind == MP_MSG_PLAYERS) {
        memcpy(s->remote, pkt.data, pkt.len);   /* the event's bytes live only until the next call on the transport */
        s->remote_len = pkt.len;
        s->remote_due = 1;
    }
}

static void join_event(mp_sess *s, const mp_tr_event *ev)
{
    if (ev->type == MP_EV_CONNECTED && s->trying && !s->link)
        join_connected(s, ev);
    else if (ev->type == MP_EV_PACKET && s->link && ev->peer == s->link)
        join_packet(s, ev->data, ev->len);
    else if (ev->type == MP_EV_CLOSED && ((s->link && ev->peer == s->link) || (!s->link && s->trying)))
        join_closed(s, ev);
}

static void join_tick(mp_sess *s)
{
    if (!s->link) {
        if (s->t == s->cfg.steam)
            mp_sess_join_invites_tick(s);
        if (s->alive && !s->trying && s->now >= s->retry_at)
            join_attempt(s);
        return;
    }
    if (mp_snap_resync_wanted(s->cfg.files) == 1)
        (void)send_msg(s, s->t, s->link, MP_MSG_SNAP_REQ);
    mp_sess_fig_join_tick(s);
    if (s->own_due && s->own_len) {
        /* the gate sees the text first: an unchanged out.json is not parsed again */
        int g = mp_state_gate_pass(&s->own_gate, s->own, s->own_len, s->now);
        mp_msg m;
        s->own_due = g < 0;
        if (g == 1 && mp_msg_parse(s->own, s->own_len, &m) == MP_OK && m.kind == MP_MSG_STATE) {
            int r = send_json(s, s->t, s->link, MP_SEND_STATE, s->own, s->own_len);
            s->state_sent |= r == MP_OK;
            if (r == MP_E_FULL || r == MP_E_AGAIN) {
                s->own_gate.len = 0;   /* not sent: it goes again next round */
                s->own_due = 1;
            }
        }
    }
    if (s->remote_due && offer_remote(s, s->remote, s->remote_len) != MP_E_AGAIN)
        s->remote_due = 0;
    /* the host drops a report from a session that has not sent its player state yet */
    if (s->state_sent) {
        if (s->cfg.crash && s->cfg.diag && s->cfg.diag->on)   /* a crash report is a report too: only with her consent (E25, control "diag") */
            (void)mp_crash_try_send(s->cfg.crash, report_send, s);
        if (s->cfg.diag)
            (void)mp_diag_try_send(s->cfg.diag, report_send, s);
    }
}

/* ---------- the loop ---------- */

int mp_sess_init(mp_sess *s, const mp_sess_cfg *cfg)
{
    if (!s || !cfg || !cfg->files || !cfg->ch || !cfg->udp)
        return MP_E_ARG;
    memset(s, 0, offsetof(mp_sess, own));   /* the big buffers need no zeroing */
    s->cfg = *cfg;
    mp_auto_init(&s->autom, cfg->default_port > 0 ? cfg->default_port : MP_SESS_DEFAULT_PORT);
    mp_bindings_init(&s->bind);
    mp_snap_env env = { cfg->files, snap_send, sess_now, s, cfg->log };
    int r = mp_snap_tx_init(&s->tx, &env);
    if (r != MP_OK)
        return r;
    (void)mp_snap_rx_init(&s->rx, cfg->files, cfg->log);
    s->crash_in.interval_ms = MP_CRASH_RECEIVE_MIN_MS;
    s->crash_in.tag = "[CRASH]";
    s->crash_in.what = "crash report";
    s->diag_in.interval_ms = MP_DIAG_RECEIVE_MIN_MS;
    s->diag_in.tag = "[DIAG]";
    s->diag_in.what = "diag report";
    mp_figure_rx_init(&s->fig_rx, 1);   /* only a host session ever hands it a packet */
    (void)mp_status_set(cfg->files, "idle", "off", 0, NULL);
    return MP_OK;
}

static void drain(mp_sess *s)
{
    mp_tr_event ev;
    for (unsigned i = 0; s->t && i < MP_SESS_EVENTS_PER_TICK && s->t->ops->next(s->t, &ev) == 1; i++) {
        if (s->role == MP_SESS_HOST)
            host_event(s, &ev);
        else if (s->role == MP_SESS_JOIN)
            join_event(s, &ev);
    }
}

void mp_sess_tick(mp_sess *s, uint64_t now_ms)
{
    const uint8_t *m;
    long n;
    mp_ch *ch = s->cfg.ch;
    s->now = now_ms;
    ch->ops->tick(ch, now_ms);
    if ((n = ch->ops->recv(ch, MP_CH_CONTROL, &m)) > 0)
        on_control(s, m, (size_t)n);
    if ((n = ch->ops->recv(ch, MP_CH_STATE, &m)) > 0 && (size_t)n <= sizeof s->own) {
        if (s->role == MP_SESS_HOST) {
            host_take_own(s, m, (uint32_t)n);   /* checked before it goes into own[] */
        } else {
            memcpy(s->own, m, (size_t)n);
            s->own_len = (uint32_t)n;
            s->own_due = 1;
        }
    }
    if (s->t) {
        s->t->ops->tick(s->t, now_ms);
        drain(s);
    }
    if (s->role == MP_SESS_HOST)
        host_tick(s);
    else if (s->role == MP_SESS_JOIN)
        join_tick(s);
    else if (s->waits)
        mp_sess_wait_tick(s);
    if (s->cfg.upd) {
        mp_update_hold(s->cfg.upd, mp_snap_tx_busy(&s->tx) || mp_snap_rx_busy(&s->rx));   /* AP-53: never during a world copy */
        mp_update_tick(s->cfg.upd);
    }
    if (s->cfg.crash)
        mp_crash_tick(s->cfg.crash);
    if (s->cfg.diag)
        mp_diag_tick(s->cfg.diag);
    mp_status_tick(s->cfg.files, now_ms);
}

unsigned mp_sess_socks(mp_sess *s, plat_sock *out, unsigned cap)
{
    return s->t ? s->t->ops->socks(s->t, out, cap) : 0;
}

void mp_sess_stop(mp_sess *s)
{
    end_session(s);
}

void mp_sess_wipe(mp_sess *s)
{
    crypto_wipe(s->key, sizeof s->key);
    crypto_wipe(s->spare, sizeof s->spare);
    crypto_wipe(s->inv, sizeof s->inv);   /* invitation tokens */
    s->spare_len = 0;
    crypto_wipe(&s->autom, sizeof s->autom);
    s->key_len = 0;
    s->key_token = 0;
    mp_sess_fig_wipe(s);
}
