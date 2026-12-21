/* Session core (session.c, net_main.c; plan S17, AP15b). Cases ported from the relay's RelayHostTests.cs, ClientLoopTests.cs,
 * the StateSendGate tests in SteamPartsTests.cs and RelayIntegrationTests.HostSendsItsStateToAJoinerWhoHasSentNone, run
 * against a hand-held transport (fake below) and the real file channel in a temp folder; then a whole session between two
 * processes of this binary (--net DIR: the net part via mpnet_start over real UDP on loopback) with this process playing both
 * games through the files. Linux only (fork, /proc). Modes:
 *   test_session                 every case
 *   test_session --net DIR       the net part on DIR until DIR/stop exists (the C# mixed test, CNetSessionTests, uses it); with
 *                                MT_LAB_STEAM set (../../shim-spike/labsteam.c) its Steam is the lab double */
#define _GNU_SOURCE
#include "../mpnet.h"
#include "../sess.h"
#include "../figure.h"
#include "mp_test.h"
#include "t_os.h"
#include "../../shim-spike/labsteam.c"
#include <dirent.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

/* ---------- small file helpers ---------- */

static char root[512];

static void path_of(char *out, const char *dir, const char *name) { snprintf(out, 1024, "%s/%s", dir, name); }

static void put(const char *dir, const char *name, const char *text)
{
    char p[1024];
    path_of(p, dir, name);
    MP_CHECK(plat_file_write_atomic(p, text, strlen(text), 0) == MP_OK);
}

static long get(const char *dir, const char *name, char *buf, size_t cap)
{
    char p[1024];
    path_of(p, dir, name);
    long n = plat_file_read(p, buf, cap - 1);
    buf[n > 0 ? n : 0] = 0;
    return n;
}

static int has(const char *dir, const char *name)
{
    char p[1024];
    path_of(p, dir, name);
    return t_exists(p);
}

static void newdir(char *out, const char *name)
{
    snprintf(out, 600, "%s/%s", root, name);
    MP_CHECK(t_mkdir(out) == 0);
}

/* ---------- the fake transport ---------- */

#define FQ 4096
typedef struct sent_rec { uint32_t peer; int cls; uint32_t len; uint8_t *d; } sent_rec;
typedef struct fake {
    mp_transport t;
    int listens, connects, stops, room, listen_rc, connect_rc, closes, close_reject, send_rc;
    uint32_t close_peer;
    mp_tr_target at;
    char key[300];
    mp_tr_event q[FQ];
    uint8_t *qd[FQ];
    unsigned qh, qt;
    uint8_t *cur;
    uint32_t cur_len;
    unsigned nsent;
    sent_rec sent[FQ];
} fake;

static int f_listen(mp_transport *t, const mp_tr_target *at, const void *key, size_t n)
{
    fake *f = t->state;
    f->listens++;
    f->at = *at;
    memcpy(f->key, key, n < 299 ? n : 299);
    f->key[n < 299 ? n : 299] = 0;
    return f->listen_rc;
}
static int f_connect(mp_transport *t, const mp_tr_target *to, const void *key, size_t n)
{
    fake *f = t->state;
    f->connects++;
    f->at = *to;
    memcpy(f->key, key, n < 299 ? n : 299);
    f->key[n < 299 ? n : 299] = 0;
    return f->connect_rc;
}
static void f_stop(mp_transport *t) { ((fake *)t->state)->stops++; }
static void f_tick(mp_transport *t, uint64_t now) { (void)t; (void)now; }
static int f_next(mp_transport *t, mp_tr_event *ev)
{
    fake *f = t->state;
    free(f->cur);
    f->cur = NULL;
    if (f->qh == f->qt)
        return 0;
    unsigned i = f->qh++ % FQ;
    *ev = f->q[i];
    f->cur = f->qd[i];
    f->cur_len = ev->len;
    ev->data = f->cur;
    return 1;
}
static int f_send(mp_transport *t, uint32_t peer, int cls, const uint8_t *pkt, uint32_t len)
{
    fake *f = t->state;
    if (f->send_rc != MP_OK)
        return f->send_rc;   /* e.g. MP_E_FULL: an outbox that takes nothing, nothing recorded */
    if (f->nsent < FQ) {
        sent_rec *r = &f->sent[f->nsent++];
        r->peer = peer, r->cls = cls, r->len = len;
        r->d = malloc(len + 1);
        memcpy(r->d, pkt, len);
        r->d[len] = 0;
    }
    return MP_OK;
}
static void f_close(mp_transport *t, uint32_t peer, int reject)
{
    fake *f = t->state;
    f->closes++;
    f->close_peer = peer;
    f->close_reject = reject;
}
/* session.h: an event's data lives only until the next call on the transport; this one makes that visible */
static void f_room(mp_transport *t, int r)
{
    fake *f = t->state;
    f->room = r;
    if (f->cur)
        memset(f->cur, 'X', f->cur_len);
}
static unsigned f_socks(mp_transport *t, plat_sock *o, unsigned c) { (void)t; (void)o; (void)c; return 0; }
static const mp_transport_ops fake_ops = { f_listen, f_connect, f_stop, f_tick, f_next, f_send, f_close, f_room, f_socks };

static void fake_init(fake *f, int kind)
{
    memset(f, 0, sizeof *f);
    f->t.ops = &fake_ops;
    f->t.state = f;
    f->t.kind = (uint8_t)kind;
    f->t.max_packet = kind == MP_TR_STEAM ? MP_STEAM_MAX_MESSAGE_BYTES : MP_MAX_UDP_MESSAGE_BYTES;
    f->t.throttles_states = kind == MP_TR_STEAM;
}

static void fake_free(fake *f)
{
    for (unsigned i = 0; i < f->nsent; i++)
        free(f->sent[i].d);
    while (f->qh != f->qt)
        free(f->qd[f->qh++ % FQ]);
    free(f->cur);
    f->nsent = 0;
}

static void ev(fake *f, uint32_t type, uint32_t peer, const void *data, uint32_t len, uint8_t why, uint8_t final)
{
    unsigned i = f->qt++ % FQ;
    memset(&f->q[i], 0, sizeof f->q[i]);
    f->q[i].type = type, f->q[i].peer = peer, f->q[i].len = len, f->q[i].why = why, f->q[i].final = final;
    f->qd[i] = malloc(len + 1);
    if (len)
        memcpy(f->qd[i], data, len);
}

static void ev_json(fake *f, uint32_t peer, const char *json)
{
    uint8_t pkt[4096];
    int n = mp_codec_enc_json(pkt, sizeof pkt, (const uint8_t *)json, strlen(json));
    ev(f, MP_EV_PACKET, peer, pkt, (uint32_t)n, 0, 0);
}

/* the n-th packet sent whose bytes contain needle (kind byte included in the search), NULL if none */
static const sent_rec *sent_with(const fake *f, const char *needle, int nth)
{
    for (unsigned i = 0; i < f->nsent; i++)
        if (strstr((const char *)f->sent[i].d + 1, needle) && nth-- == 0)
            return &f->sent[i];
    return NULL;
}

static int count_with(const fake *f, const char *needle)
{
    int n = 0;
    while (sent_with(f, needle, n))
        n++;
    return n;
}

/* ---------- one session with the file channel in a folder ---------- */

typedef struct rig {
    char dir[600];
    mp_files files;
    mp_file_ch fch;
    mp_ch ch;
    fake udp, steam;
    mp_sess *s;
    uint64_t now;
    int seq;
    mp_log log;
    size_t loglen;
    char logbuf[1 << 16];
} rig;

/* the session's log lines, one per line in logbuf */
static void rig_sink(void *ctx, int level, const char *line)
{
    rig *r = ctx;
    (void)level;
    size_t k = strlen(line);
    if (r->loglen + k + 2 < sizeof r->logbuf) {
        memcpy(r->logbuf + r->loglen, line, k);
        r->loglen += k;
        r->logbuf[r->loglen++] = '\n';
        r->logbuf[r->loglen] = 0;
    }
}

static int log_count(const rig *r, const char *needle)
{
    int n = 0;
    for (const char *p = r->logbuf; (p = strstr(p, needle)); p++)
        n++;
    return n;
}

static void rig_init(rig *r, const char *name, int with_steam)
{
    memset(r, 0, sizeof *r);
    newdir(r->dir, name);
    MP_CHECK(mp_files_init(&r->files, r->dir, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&r->fch, &r->ch, &r->files) == MP_OK);
    fake_init(&r->udp, MP_TR_UDP);
    fake_init(&r->steam, MP_TR_STEAM);
    r->s = calloc(1, sizeof *r->s);
    mp_sess_cfg c;
    memset(&c, 0, sizeof c);
    c.files = &r->files;
    c.ch = &r->ch;
    c.udp = &r->udp.t;
    c.steam = with_steam ? &r->steam.t : NULL;
    r->log.sink = rig_sink, r->log.ctx = r, r->log.min_level = MP_LOG_DEBUG;
    c.log = &r->log;
    MP_CHECK(mp_sess_init(r->s, &c) == MP_OK);
    r->now = 100000;
}

static void rig_free(rig *r)
{
    fake_free(&r->udp);
    fake_free(&r->steam);
    free(r->s);
}

/* advances the clock past the file channel's 10 ms poll and runs one round */
static void tick(rig *r, uint64_t ms)
{
    r->now += ms;
    mp_sess_tick(r->s, r->now);
}

static void control(rig *r, const char *fmt_fields)
{
    char text[1024];
    snprintf(text, sizeof text, "{%s,\"seq\":%d}", fmt_fields, ++r->seq);
    put(r->dir, "mp_control.json", text);
    tick(r, 20);
}

static void status_of(rig *r, char *buf, size_t cap)
{
    MP_CHECK(mp_status_write(&r->files) == MP_OK);
    get(r->dir, "mp_status.json", buf, cap);
}

/* ---------- StateSendGate (SteamPartsTests.cs) ---------- */

static int gate(mp_state_gate *g, const char *s, uint64_t now) { return mp_state_gate_pass(g, (const uint8_t *)s, strlen(s), now) == 1; }

static __attribute__((noinline)) void test_gate(void)
{
    mp_state_gate g;
    /* StateGatePassesChangesOnlyAndNoFasterThanTenPerSecond */
    mp_state_gate_init(&g, 100);
    MP_CHECK(gate(&g, "a", 1000));
    MP_CHECK(!gate(&g, "a", 1500));   /* unchanged */
    MP_CHECK(!gate(&g, "b", 1050));   /* changed, but too soon */
    MP_CHECK(gate(&g, "b", 1100));
    MP_CHECK(!gate(&g, "b", 5000));
    /* StateGateWithoutGapPassesEveryChangeAndNoRepeat: the UDP joiner */
    mp_state_gate_init(&g, 0);
    MP_CHECK(gate(&g, "a", 1000));
    MP_CHECK(!gate(&g, "a", 1000));
    MP_CHECK(gate(&g, "b", 1000));
    MP_CHECK(!gate(&g, "b", 9000));
    /* the two answers that say no differ: unchanged is 0, too soon is -1 (the session asks again) */
    mp_state_gate_init(&g, 100);
    MP_CHECK(mp_state_gate_pass(&g, (const uint8_t *)"a", 1, 1000) == 1);
    MP_CHECK(mp_state_gate_pass(&g, (const uint8_t *)"a", 1, 1001) == 0);
    MP_CHECK(mp_state_gate_pass(&g, (const uint8_t *)"b", 1, 1001) == -1);
}

/* EverySessionGatesUnchangedStatesAndOnlySteamWaitsBetweenThem, through the session: a UDP and a Steam joiner */
static __attribute__((noinline)) void test_session_gates(void)
{
    static rig r;
    rig_init(&r, "gates", 1);
    r.steam.t.throttles_states = 1;
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":1}");
    control(&r, "\"mode\":\"join\",\"ip\":\"steam\",\"steam\":true,\"join_code\":\"gate-code-123\"");
    MP_CHECK(r.steam.connects == 1 && r.udp.connects == 0);
    ev(&r.steam, MP_EV_CONNECTED, 5, "steam:x", 7, 0, 0);
    tick(&r, 20);
    MP_CHECK(count_with(&r.steam, "\"v\":1") == 1);
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":2}");
    tick(&r, 20);                              /* 40 ms after the first: held back */
    MP_CHECK(count_with(&r.steam, "\"v\":2") == 0);
    tick(&r, 30);
    MP_CHECK(count_with(&r.steam, "\"v\":2") == 0);
    tick(&r, 60);                              /* past 100 ms: it goes, once */
    tick(&r, 20);
    MP_CHECK(count_with(&r.steam, "\"v\":2") == 1);
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":2}");   /* the same text written again */
    tick(&r, 200);
    MP_CHECK(count_with(&r.steam, "\"v\":2") == 1);
    rig_free(&r);

    rig_init(&r, "gates-udp", 0);
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":1}");
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.10\",\"port\":7777,\"join_code\":\"gate-code-123\"");
    MP_CHECK(r.udp.connects == 1 && r.udp.at.addr.family == 4 && r.udp.at.addr.port == 7777);
    MP_CHECK(strcmp(r.udp.key, "momi-mp/gate-code-123") == 0);
    ev(&r.udp, MP_EV_CONNECTED, 9, "192.0.2.10:7777", 15, 0, 0);
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "\"v\":1") == 1);
    MP_CHECK(sent_with(&r.udp, "\"v\":1", 0)->cls == MP_SEND_STATE);
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":2}");
    tick(&r, 11);                              /* UDP: a change goes at once */
    MP_CHECK(count_with(&r.udp, "\"v\":2") == 1);
    rig_free(&r);
}

/* RelayHostTests.BusyPortIsReportedAsAnErrorNotAsListening */
static __attribute__((noinline)) void test_busy_port(void)
{
    static rig r;
    char st[512];
    rig_init(&r, "busy", 0);
    r.udp.listen_rc = MP_E_IO;
    control(&r, "\"mode\":\"host\",\"port\":7777,\"join_code\":\"abc\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"state\":\"error\"") && strstr(st, "\"role\":\"host\"") && strstr(st, "\"detail\":\"port_busy\""));
    /* a session that ended by itself starts again with the next write of the control */
    r.udp.listen_rc = MP_OK;
    control(&r, "\"mode\":\"host\",\"port\":7777,\"join_code\":\"abc\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.listens == 2 && strstr(st, "\"state\":\"listening\"") && strstr(st, "\"detail\":null"));
    MP_CHECK(r.udp.at.addr.port == 7777 && r.udp.room == 1);
    rig_free(&r);
}

/* RelayHost/RelayClient without a usable code: no listen, no connect, code_needed */
static __attribute__((noinline)) void test_code_needed(void)
{
    static rig r;
    char st[512];
    rig_init(&r, "nocode", 0);
    control(&r, "\"mode\":\"host\",\"join_code\":\"  \"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.listens == 0 && strstr(st, "\"detail\":\"code_needed\"") && strstr(st, "\"role\":\"host\""));
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.1\",\"join_code\":\"MOMI-MP\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.connects == 0 && strstr(st, "\"detail\":\"code_needed\"") && strstr(st, "\"role\":\"join\""));
    rig_free(&r);
}

/* ClientLoopTests.AConnectErrorWithoutAKeyIsReportedAsUnreachable, and the reconnect delay of RelayClient (1 s, doubled, 10 s) */
static __attribute__((noinline)) void test_connect_error(void)
{
    static rig r;
    char st[512];
    rig_init(&r, "unreach", 0);
    r.udp.connect_rc = MP_E_IO;
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.2\",\"join_code\":\"abc\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.connects == 1 && strstr(st, "\"state\":\"error\"") && strstr(st, "\"detail\":\"unreachable\""));
    tick(&r, 900);
    MP_CHECK(r.udp.connects == 1);
    tick(&r, 200);
    MP_CHECK(r.udp.connects == 2);
    tick(&r, 1900);
    MP_CHECK(r.udp.connects == 2);
    tick(&r, 200);
    MP_CHECK(r.udp.connects == 3);
    /* a host name is not a numeric address: unreachable, like UnknownHost */
    r.udp.connect_rc = MP_OK;
    control(&r, "\"mode\":\"join\",\"ip\":\"farm.example\",\"join_code\":\"abc\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.connects == 3 && strstr(st, "\"detail\":\"unreachable\""));
    rig_free(&r);
}

/* ClientLoopTests.APacketThatFailsIsLoggedAndTheLinkStaysUp */
static __attribute__((noinline)) void test_failing_packet(void)
{
    static rig r;
    char buf[512], p[1024];
    rig_init(&r, "failpkt", 0);
    path_of(p, r.dir, "world_snapshot.json.part");
    MP_CHECK(t_mkdir(p) == 0);   /* a folder where the part file should go: snap_begin cannot open it */
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.3\",\"join_code\":\"abc\"");
    ev(&r.udp, MP_EV_CONNECTED, 3, "192.0.2.3:7777", 14, 0, 0);
    ev_json(&r.udp, 3, "{\"mp_msg\":\"snap_begin\",\"name\":\"world_snapshot.json\",\"chunks\":1,\"bytes\":3}");
    ev_json(&r.udp, 3, "{\"players\":[{\"player_id\":\"h\"}]}");
    tick(&r, 20);
    tick(&r, 20);
    MP_CHECK(get(r.dir, "remote.json", buf, sizeof buf) > 0 && strstr(buf, "\"h\""));
    MP_CHECK(r.udp.connects == 1 && r.udp.closes == 0);
    /* the first thing a joiner asks for on every link is the world */
    MP_CHECK(sent_with(&r.udp, "snap_req", 0) && sent_with(&r.udp, "snap_req", 0)->cls == MP_SEND_CONTROL);
    rmdir(p);
    rig_free(&r);
}

/* ClientLoopTests.AFullInboxWaitsForTheReaderAndOnlyAStuckOneFails: the world comes as ~2300 pieces in a burst and a full inbox
 * dropped the link. Here there is no inbox: the whole burst is taken in one round and the link stays. */
static __attribute__((noinline)) void test_snapshot_burst(void)
{
    static rig r;
    char p[1024];
    enum { CH = 2300, PIECE = 900 };
    rig_init(&r, "burst", 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.4\",\"join_code\":\"abc\"");
    ev(&r.udp, MP_EV_CONNECTED, 4, "x", 1, 0, 0);
    char begin[200];
    snprintf(begin, sizeof begin, "{\"mp_msg\":\"snap_begin\",\"name\":\"world_snapshot.json\",\"chunks\":%d,\"bytes\":%d}", CH, CH * PIECE);
    ev_json(&r.udp, 4, begin);
    static uint8_t piece[PIECE], pkt[PIECE + 16];
    for (int i = 0; i < CH; i++) {
        memset(piece, 'a' + i % 26, sizeof piece);
        int n = mp_codec_enc_snap(pkt, sizeof pkt, MP_SNAP_WORLD, i, piece, sizeof piece);
        ev(&r.udp, MP_EV_PACKET, 4, pkt, (uint32_t)n, 0, 0);
    }
    ev_json(&r.udp, 4, "{\"mp_msg\":\"snap_end\",\"name\":\"world_snapshot.json\"}");
    ev_json(&r.udp, 4, "{\"mp_msg\":\"snap_done\"}");
    tick(&r, 20);
    struct stat sb;
    path_of(p, r.dir, "world_snapshot.json");
    MP_CHECK(stat(p, &sb) == 0 && sb.st_size == CH * PIECE);
    MP_CHECK(has(r.dir, "mp_apply_world") && r.udp.closes == 0 && r.udp.connects == 1);
    rig_free(&r);
}

/* RelayIntegrationTests.HostSendsItsStateToAJoinerWhoHasSentNone (MODLOG: PushToAll to a session without a player id): a
 * joiner on the title writes nothing before she has read the host's state */
static __attribute__((noinline)) void test_push_to_unbound(void)
{
    static rig r;
    rig_init(&r, "unbound", 0);
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":1}");
    tick(&r, 20);
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    tick(&r, 20);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":2}");
    tick(&r, 20);
    const sent_rec *s = sent_with(&r.udp, "\"players\":[{\"player_id\":\"hostA\",\"t\":2}]", 0);
    MP_CHECK(s && s->peer == 11 && s->cls == MP_SEND_STATE);
    MP_CHECK(r.udp.room == 0);   /* one joiner: no room for another */
    rig_free(&r);
}

/* RelayHost: the joiner's state reaches the host's remote.json, the host's goes to her without her own; a duplicate id is
 * turned away; a second joiner is told the session is full; a close makes room and drops her from remote.json */
static __attribute__((noinline)) void test_host_flow(void)
{
    static rig r;
    char buf[2048], st[512];
    rig_init(&r, "host", 0);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":1}");
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    ev_json(&r.udp, 11, "{\"player_id\":\"joinB\",\"t\":7}");
    tick(&r, 20);
    tick(&r, 20);
    MP_CHECK(get(r.dir, "remote.json", buf, sizeof buf) > 0 && strcmp(buf, "{\"players\":[{\"player_id\":\"joinB\",\"t\":7}]}") == 0);
    const sent_rec *s = sent_with(&r.udp, "\"players\"", 0);
    MP_CHECK(s && !strstr((const char *)s->d + 1, "joinB") && strstr((const char *)s->d + 1, "hostA"));
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"peers\":1") != NULL);
    /* a second proven joiner while the slot is taken */
    ev(&r.udp, MP_EV_CONNECTED, 12, "192.0.2.6:5000", 14, 0, 0);
    tick(&r, 20);
    MP_CHECK(r.udp.closes == 1 && r.udp.close_peer == 12 && r.udp.close_reject == MP_REJECT_SESSION_FULL);
    /* SNAP_REQ from the joiner: the host asks its game for the world */
    ev_json(&r.udp, 11, "{\"mp_msg\":\"snap_req\"}");
    tick(&r, 20);
    MP_CHECK(has(r.dir, "mp_snap_request"));
    /* a snap_begin to a host changes nothing */
    ev_json(&r.udp, 11, "{\"mp_msg\":\"snap_begin\",\"name\":\"world_snapshot.json\",\"chunks\":1,\"bytes\":3}");
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "world_snapshot.json.part"));
    /* she leaves: room again, remote.json without her */
    ev(&r.udp, MP_EV_CLOSED, 11, NULL, 0, MP_WHY_REMOTE, 0);
    tick(&r, 20);
    MP_CHECK(r.udp.room == 1);
    MP_CHECK(get(r.dir, "remote.json", buf, sizeof buf) > 0 && strcmp(buf, "{\"players\":[]}") == 0);
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"peers\":0") && strstr(st, "\"state\":\"listening\""));
    /* a joiner claiming the host's id is turned away */
    ev(&r.udp, MP_EV_CONNECTED, 13, "192.0.2.7:5000", 14, 0, 0);
    ev_json(&r.udp, 13, "{\"player_id\":\"hostA\",\"t\":9}");
    tick(&r, 20);
    MP_CHECK(r.udp.closes == 2 && r.udp.close_peer == 13 && r.udp.close_reject == 0);
    rig_free(&r);
}

/* Plan S17 rule 2: with Play over Steam on, no UDP port is bound; without a Steam transport the host says steam_off. Turning the
 * box off opens the UDP door, turning it on again closes it. */
static __attribute__((noinline)) void test_steam_rule(void)
{
    static rig r;
    char st[512];
    rig_init(&r, "steamrule", 0);
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.listens == 0 && strstr(st, "\"state\":\"listening\"") && strstr(st, "\"detail\":\"steam_off\""));
    control(&r, "\"mode\":\"host\",\"steam\":false,\"join_code\":\"host-code-1\"");
    MP_CHECK(r.udp.listens == 1);
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");
    MP_CHECK(r.udp.stops >= 1 && r.udp.listens == 1);
    rig_free(&r);
    /* with a Steam transport: the Steam door opens, UDP stays shut */
    rig_init(&r, "steamrule2", 1);
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");
    MP_CHECK(r.steam.listens == 1 && r.udp.listens == 0);
    rig_free(&r);
}

/* RelayClient: a closed link clears remote.json, waits 1 s, asks again, and every new link asks for the world again; a final
 * close (wrong code from every host) stops asking */
static __attribute__((noinline)) void test_join_reconnect(void)
{
    static rig r;
    char st[512], buf[256];
    rig_init(&r, "rejoin", 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.8\",\"join_code\":\"abc\"");
    ev(&r.udp, MP_EV_CONNECTED, 21, "x", 1, 0, 0);
    ev_json(&r.udp, 21, "{\"players\":[{\"player_id\":\"h\"}]}");
    tick(&r, 20);
    tick(&r, 20);
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"state\":\"connected\"") && strstr(st, "\"peers\":1") && has(r.dir, "remote.json"));
    ev(&r.udp, MP_EV_CLOSED, 21, NULL, 0, MP_WHY_REMOTE, 0);
    tick(&r, 20);
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"state\":\"connecting\"") && !has(r.dir, "remote.json"));
    tick(&r, 1000);
    MP_CHECK(r.udp.connects == 2);
    ev(&r.udp, MP_EV_CONNECTED, 22, "x", 1, 0, 0);
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "snap_req") == 2);
    /* the same players text as before the break: the file was removed, so it is written again */
    ev_json(&r.udp, 22, "{\"players\":[{\"player_id\":\"h\"}]}");
    tick(&r, 20);
    MP_CHECK(get(r.dir, "remote.json", buf, sizeof buf) > 0);
    /* wrong code, final: no more attempts */
    ev(&r.udp, MP_EV_CLOSED, 22, NULL, 0, MP_WHY_WRONG_CODE, 1);
    tick(&r, 20);
    tick(&r, 30000);
    status_of(&r, st, sizeof st);
    MP_CHECK(r.udp.connects == 2 && strstr(st, "\"detail\":\"wrong_code\""));
    rig_free(&r);
}

/* the control is only read, never echoed; stopping wipes the join code from the session and mp_auto */
static __attribute__((noinline)) void test_wipe(void)
{
    static rig r;
    rig_init(&r, "wipe", 0);
    control(&r, "\"mode\":\"host\",\"join_code\":\"secret-code-77\"");
    MP_CHECK(strcmp(r.udp.key, "momi-mp/secret-code-77") == 0 && strstr(r.s->key, "secret-code-77"));
    mp_sess_stop(r.s);
    mp_sess_wipe(r.s);
    MP_CHECK(r.udp.stops >= 1);
    int clean = 1;
    for (size_t i = 0; i < sizeof r.s->key; i++)
        clean &= r.s->key[i] == 0;
    for (size_t i = 0; i < sizeof r.s->autom.running.code; i++)
        clean &= r.s->autom.running.code[i] == 0;
    MP_CHECK(clean);
    rig_free(&r);
}

/* Review S17a, M1: an out.json that is no state (another message, cut off mid-write) never goes into the players packet; the last
 * good state stays (RelayHost keeps it when PlayerState.Parse fails). A host started again does not carry an old own state. */
static __attribute__((noinline)) void test_host_bad_own(void)
{
    static rig r;
    rig_init(&r, "badown", 0);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":1}");
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    ev_json(&r.udp, 11, "{\"player_id\":\"joinB\",\"t\":7}");
    tick(&r, 20);
    put(r.dir, "out.json", "{\"mp_msg\":\"snap_req\"}");
    tick(&r, 20);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":");
    tick(&r, 20);
    ev_json(&r.udp, 11, "{\"player_id\":\"joinB\",\"t\":8}");
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "snap_req") == 0 && count_with(&r.udp, "\"t\":]") == 0);
    MP_CHECK(count_with(&r.udp, "\"players\":[{\"player_id\":\"hostA\",\"t\":1}]") >= 1);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":3}");
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "\"players\":[{\"player_id\":\"hostA\",\"t\":3}]") == 1);
    /* off, a broken out.json, host again: the new session has no own state to send */
    control(&r, "\"mode\":\"off\"");
    put(r.dir, "out.json", "{\"mp_msg\":\"snap_req\"}");
    tick(&r, 20);
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 12, "192.0.2.5:5001", 14, 0, 0);
    ev_json(&r.udp, 12, "{\"player_id\":\"joinB\",\"t\":9}");
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "snap_req") == 0);
    rig_free(&r);
}

/* Review S17a, M3: a bound peer cannot make the host log once per packet (switching ids, a taken id, a full outbox) */
static __attribute__((noinline)) void test_log_flood(void)
{
    static rig r;
    rig_init(&r, "flood", 0);
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":1}");
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    for (int i = 0; i < 50; i++)
        ev_json(&r.udp, 11, i % 2 ? "{\"player_id\":\"p1\"}" : "{\"player_id\":\"p2\"}");
    tick(&r, 20);
    MP_CHECK(log_count(&r, "switched player_id") == 1);
    r.udp.send_rc = MP_E_FULL;
    for (int i = 0; i < 30; i++) {
        char st[64];
        snprintf(st, sizeof st, "{\"player_id\":\"hostA\",\"t\":%d}", i + 10);
        put(r.dir, "out.json", st);
        tick(&r, 20);
    }
    MP_CHECK(log_count(&r, "State update not sent") == 1);
    r.udp.send_rc = MP_OK;
    for (int k = 0; k < 5; k++) {   /* a peer that comes back with the host's id, again and again */
        ev(&r.udp, MP_EV_CLOSED, 11u + (uint32_t)k, NULL, 0, MP_WHY_REMOTE, 0);
        ev(&r.udp, MP_EV_CONNECTED, 12u + (uint32_t)k, "192.0.2.5:5000", 14, 0, 0);
        for (int i = 0; i < 10; i++)
            ev_json(&r.udp, 12u + (uint32_t)k, "{\"player_id\":\"hostA\"}");
        tick(&r, 20);
    }
    MP_CHECK(log_count(&r, "already in use") == 1);
    /* a minute later the next one is logged again */
    tick(&r, 61000);
    ev_json(&r.udp, 16, "{\"player_id\":\"p1\"}");
    ev_json(&r.udp, 16, "{\"player_id\":\"p2\"}");
    tick(&r, 20);
    MP_CHECK(log_count(&r, "switched player_id") == 2);
    rig_free(&r);
    /* second review: an own state just under 1 MiB makes every players packet too big; each joiner state must not log it */
    rig_init(&r, "flood-big", 0);
    static char big[MP_MAX_JSON_BYTES];
    size_t k = (size_t)snprintf(big, sizeof big, "{\"player_id\":\"hostA\",\"pad\":\"");
    memset(big + k, 'x', MP_MAX_JSON_BYTES - 6 - k);
    memcpy(big + MP_MAX_JSON_BYTES - 6, "\"}", 3);
    put(r.dir, "out.json", big);
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    for (int i = 0; i < 20; i++) {
        char st[64];
        snprintf(st, sizeof st, "{\"player_id\":\"joinB\",\"t\":%d}", i);
        ev_json(&r.udp, 11, st);
    }
    tick(&r, 20);
    MP_CHECK(log_count(&r, "players packet is over") == 1);
    rig_free(&r);
}

/* Review S17a, L1: the connect label is read before any other call on the transport (session.h: the data lives until then) */
static __attribute__((noinline)) void test_label_first(void)
{
    static rig r;
    rig_init(&r, "label", 0);
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    tick(&r, 20);
    MP_CHECK(log_count(&r, "[HOST] + 192.0.2.5:5000") == 1);
    rig_free(&r);
}

/* Review S17a, L2: a port above 65535 is not cut to 16 bits (65536 would be port 0, any port): the default port is used */
static __attribute__((noinline)) void test_port_range(void)
{
    static rig r;
    rig_init(&r, "port", 0);
    control(&r, "\"mode\":\"host\",\"port\":65536,\"join_code\":\"host-code-1\"");
    MP_CHECK(r.udp.listens == 1 && r.udp.at.addr.port == MP_SESS_DEFAULT_PORT);
    MP_CHECK(log_count(&r, ":65536") == 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.9\",\"port\":70000,\"join_code\":\"abc\"");
    MP_CHECK(r.udp.connects == 1 && r.udp.at.addr.port == MP_SESS_DEFAULT_PORT);
    rig_free(&r);
}

/* Review S17a, L4: a write of remote.json that failed (a file held open on Windows) and a state the outbox did not take are
 * tried again, not dropped until the next change */
static __attribute__((noinline)) void test_retry(void)
{
    static rig r;
    char p[1024], buf[512];
    rig_init(&r, "retry", 0);
    path_of(p, r.dir, "remote.json");
    MP_CHECK(t_mkdir(p) == 0);   /* a folder where remote.json goes: every write fails with MP_E_IO */
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":1}");
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    ev_json(&r.udp, 11, "{\"player_id\":\"joinB\",\"t\":7}");
    tick(&r, 20);
    tick(&r, 20);
    MP_CHECK(rmdir(p) == 0);
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "remote.json"));   /* a failed write waits a second, not one try per round */
    tick(&r, 1000);
    MP_CHECK(get(r.dir, "remote.json", buf, sizeof buf) > 0 && strstr(buf, "joinB"));
    /* host: the players packet the outbox refused goes when it has room again */
    r.udp.send_rc = MP_E_FULL;
    put(r.dir, "out.json", "{\"player_id\":\"hostA\",\"t\":2}");
    tick(&r, 20);
    r.udp.send_rc = MP_OK;
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "\"t\":2}") == 1);
    rig_free(&r);
    /* joiner: her state the outbox refused goes on the next round */
    rig_init(&r, "retry-join", 0);
    put(r.dir, "out.json", "{\"player_id\":\"j1\",\"v\":1}");
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.10\",\"join_code\":\"abc\"");
    r.udp.send_rc = MP_E_FULL;
    ev(&r.udp, MP_EV_CONNECTED, 9, "x", 1, 0, 0);
    tick(&r, 20);
    r.udp.send_rc = MP_OK;
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "\"v\":1") == 1);
    rig_free(&r);
}

/* ---------- two processes of this binary: the net part over real UDP ---------- */

static void sink(void *ctx, int level, const char *line)
{
    fprintf(stderr, "[%s] %d %s\n", (const char *)ctx, level, line);
}
static void *no_sym(void *c, const char *n) { (void)c; (void)n; return NULL; }
static int no_enter(void *c) { (void)c; return 0; }
static void no_leave(void *c) { (void)c; }
static int no_cb(void *c, mpnet_cb *o) { (void)c; (void)o; return 0; }

static int run_net(const char *dir)
{
    static mp_host h;
    char stop[1024];
    h.abi = MPNET_ABI;
    h.steam_init = 1;   /* no Steam: UDP alone */
    h.ctx = (void *)dir;
    h.steam_sym = no_sym, h.steam_enter = no_enter, h.steam_leave = no_leave, h.cb_take = no_cb;
    h.log.sink = sink, h.log.ctx = (void *)dir, h.log.min_level = MP_LOG_INFO;
    h.data_dir = dir;
    if (getenv("MT_LAB_STEAM"))
        mp_net_steam_source(mp_lab_steam);
    int r = mpnet_start(&h);
    if (r != MP_OK) {
        fprintf(stderr, "mpnet_start: %d\n", r);
        return 2;
    }
    path_of(stop, dir, "stop");
    while (!t_exists(stop))
        t_usleep(20000);
    r = mpnet_stop(500);
    printf("STOPPED %d\n", r);
    return r == MP_OK ? 0 : 3;
}

static pid_t spawn(const char *self, const char *dir)
{
    pid_t p = fork();
    if (p == 0) {
        execl(self, self, "--net", dir, (char *)NULL);
        _exit(127);
    }
    return p;
}

static __attribute__((noinline)) int wait_for(const char *dir, const char *name, const char *needle, int ms)
{
    char buf[8192];
    for (int t = 0; t < ms; t += 20) {
        if (needle ? get(dir, name, buf, sizeof buf) > 0 && strstr(buf, needle) : has(dir, name))
            return 1;
        t_usleep(20000);
    }
    return 0;
}

static int free_port(void)
{
    plat_sock s;
    plat_addr a, l;
    plat_addr_parse("127.0.0.1", 0, &a);
    if (plat_udp_open(&s, &a) != MP_OK)
        return 0;
    plat_udp_local(&s, &l);
    plat_udp_close(&s);
    return l.port;
}

/* the UDP sockets of a process: its socket inodes that show up in /proc/net/udp or udp6 */
static __attribute__((noinline)) int udp_sockets_of(pid_t pid)
{
    char fdd[64], link[128], tgt[128], line[512];
    unsigned long inode[64];
    int n = 0, found = 0;
    snprintf(fdd, sizeof fdd, "/proc/%d/fd", (int)pid);
    DIR *d = opendir(fdd);
    if (!d)
        return -1;
    for (struct dirent *e; (e = readdir(d)) && n < 64;) {
        snprintf(link, sizeof link, "%s/%s", fdd, e->d_name);
        ssize_t k = readlink(link, tgt, sizeof tgt - 1);
        if (k > 0) {
            tgt[k] = 0;
            if (sscanf(tgt, "socket:[%lu]", &inode[n]) == 1)
                n++;
        }
    }
    closedir(d);
    static const char *const tabs[] = { "/proc/net/udp", "/proc/net/udp6" };
    for (unsigned t = 0; t < 2; t++) {
        FILE *f = fopen(tabs[t], "r");
        if (!f)
            continue;
        while (fgets(line, sizeof line, f)) {
            unsigned long ino = 0;
            if (sscanf(line, "%*s %*s %*s %*s %*s %*s %*s %*s %*s %lu", &ino) == 1)
                for (int i = 0; i < n; i++)
                    found += inode[i] == ino;
        }
        fclose(f);
    }
    return found;
}

static void write_world(const char *dir, size_t bytes, char fill)
{
    char p[1024];
    char *w = malloc(bytes);
    for (size_t i = 0; i < bytes; i++)
        w[i] = (char)(fill + i % 7);
    path_of(p, dir, "world_snapshot.json");
    MP_CHECK(plat_file_write_atomic(p, w, bytes, 0) == MP_OK);
    free(w);
}

static int same_file(const char *a, const char *b, const char *name)
{
    static char x[1 << 20], y[1 << 20];
    char pa[1024], pb[1024];
    path_of(pa, a, name);
    path_of(pb, b, name);
    long n = plat_file_read(pa, x, sizeof x), m = plat_file_read(pb, y, sizeof y);
    return n > 0 && n == m && memcmp(x, y, (size_t)n) == 0;
}

/* the host's game answers the world request */
static int serve_world(const char *host, char fill)
{
    if (!wait_for(host, "mp_snap_request", NULL, 15000))
        return 0;
    write_world(host, 300000, fill);
    put(host, "mp_snap_ready", "");
    return 1;
}

static __attribute__((noinline)) void test_two_processes(const char *self)
{
    char a[600], b[600], c[300], buf[8192];
    newdir(a, "proc-host");
    newdir(b, "proc-join");
    int port = free_port();
    MP_CHECK(port > 0);
    pid_t pa = spawn(self, a), pb = spawn(self, b);
    /* Steam box on: the host binds no UDP port (plan S17 acceptance, socket list of the process) */
    put(a, "mp_control.json", "{\"mode\":\"host\",\"steam\":true,\"join_code\":\"two-proc-code-1\",\"seq\":1}");
    MP_CHECK(wait_for(a, "mp_status.json", "steam_off", 5000));
    MP_CHECK(udp_sockets_of(pa) == 0);
    snprintf(c, sizeof c, "{\"mode\":\"host\",\"port\":%d,\"join_code\":\"two-proc-code-1\",\"seq\":2}", port);
    put(a, "mp_control.json", c);
    MP_CHECK(wait_for(a, "mp_status.json", "\"state\":\"listening\",\"role\":\"host\",\"peers\":0,\"detail\":null", 5000));
    MP_CHECK(udp_sockets_of(pa) >= 1);
    MP_CHECK(wait_for(a, "mp_status.json", "\"host\":\"inproc\"", 2000));
    put(a, "out.json", "{\"player_id\":\"aaaa\",\"n\":1}");
    put(b, "out.json", "{\"player_id\":\"bbbb\",\"n\":1}");
    snprintf(c, sizeof c, "{\"mode\":\"join\",\"ip\":\"127.0.0.1\",\"port\":%d,\"join_code\":\"two-proc-code-1\",\"seq\":1}", port);
    put(b, "mp_control.json", c);
    /* join */
    MP_CHECK(wait_for(b, "mp_status.json", "\"state\":\"connected\"", 10000));
    MP_CHECK(wait_for(a, "mp_status.json", "\"peers\":1", 5000));
    /* world copy */
    MP_CHECK(serve_world(a, 'A'));
    MP_CHECK(wait_for(b, "mp_apply_world", NULL, 15000));
    MP_CHECK(same_file(a, b, "world_snapshot.json"));
    /* state stream both ways */
    MP_CHECK(wait_for(a, "remote.json", "bbbb", 5000));
    for (int i = 2; i <= 20; i++) {
        snprintf(c, sizeof c, "{\"player_id\":\"aaaa\",\"n\":%d}", i);
        put(a, "out.json", c);
        t_usleep(15000);
    }
    MP_CHECK(wait_for(b, "remote.json", "\"n\":20}", 5000));
    get(b, "remote.json", buf, sizeof buf);
    MP_CHECK(!strstr(buf, "bbbb"));
    put(b, "out.json", "{\"player_id\":\"bbbb\",\"n\":2}");
    MP_CHECK(wait_for(a, "remote.json", "\"n\":2}", 5000));
    /* she leaves (role off): the host sees no peer, her remote.json goes */
    put(b, "mp_control.json", "{\"mode\":\"off\",\"seq\":2}");
    MP_CHECK(wait_for(a, "mp_status.json", "\"peers\":0", 5000));
    for (int t = 0; t < 3000 && has(b, "remote.json"); t += 20)
        t_usleep(20000);
    MP_CHECK(!has(b, "remote.json"));
    /* and joins again: a fresh world (served once the 5 s gap has passed) and the states again */
    char p[1024];
    path_of(p, b, "mp_apply_world");
    unlink(p);
    path_of(p, a, "mp_snap_request");
    unlink(p);
    snprintf(c, sizeof c, "{\"mode\":\"join\",\"ip\":\"127.0.0.1\",\"port\":%d,\"join_code\":\"two-proc-code-1\",\"seq\":3}", port);
    put(b, "mp_control.json", c);
    MP_CHECK(wait_for(b, "mp_status.json", "\"state\":\"connected\"", 10000));
    MP_CHECK(serve_world(a, 'K'));
    MP_CHECK(wait_for(b, "mp_apply_world", NULL, 15000));
    MP_CHECK(same_file(a, b, "world_snapshot.json"));
    put(a, "out.json", "{\"player_id\":\"aaaa\",\"n\":30}");
    MP_CHECK(wait_for(b, "remote.json", "\"n\":30}", 5000));
    /* wrong code: refused, the joiner reports it */
    snprintf(c, sizeof c, "{\"mode\":\"join\",\"ip\":\"127.0.0.1\",\"port\":%d,\"join_code\":\"not-the-code-1\",\"seq\":4}", port);
    put(b, "mp_control.json", c);
    MP_CHECK(wait_for(b, "mp_status.json", "wrong_code", 10000));
    /* stop: both say stopped */
    put(a, "stop", "");
    put(b, "stop", "");
    int sa = -1, sb = -1;
    waitpid(pa, &sa, 0);
    waitpid(pb, &sb, 0);
    MP_CHECK(WIFEXITED(sa) && WEXITSTATUS(sa) == 0 && WIFEXITED(sb) && WEXITSTATUS(sb) == 0);
    MP_CHECK(wait_for(a, "mp_status.json", "\"state\":\"stopped\"", 1000) && wait_for(a, "mp_status.json", "\"reason\":\"net_stopped\"", 1000));
}

/* mpnet_start refuses a loader of another abi and a half-filled host before it reads or starts anything */
static __attribute__((noinline)) void test_start_args(void)
{
    mp_host h;
    memset(&h, 0, sizeof h);
    h.abi = MPNET_ABI + 1;
    MP_CHECK(mpnet_start(&h) == MP_E_ABI);
    h.abi = MPNET_ABI;
    MP_CHECK(mpnet_start(&h) == MP_E_ARG);
    MP_CHECK(mpnet_start(NULL) == MP_E_ARG);
    MP_CHECK(mpnet_stop(10) == MP_E_STATE);
}

/* ---------- AP-06: the partner's key and her figure parts ---------- */

static void ev_peer(fake *f, uint32_t peer, uint64_t id, const char *label)
{
    ev(f, MP_EV_CONNECTED, peer, label, (uint32_t)strlen(label), 0, 0);
    f->q[(f->qt - 1) % FQ].peer_id = id;
}

static void ev_fig(fake *f, uint32_t peer, const char *json)
{
    uint8_t pkt[4096];
    int n = mp_codec_enc_figure(pkt, sizeof pkt, (const uint8_t *)json, strlen(json));
    MP_CHECK(n > 0);
    ev(f, MP_EV_PACKET, peer, pkt, (uint32_t)n, 0, 0);
}

static int status_has(rig *r, const char *needle)
{
    char st[1024];
    status_of(r, st, sizeof st);
    return strstr(st, needle) != NULL;
}

/* Steam: her Steam identity as the transport has it with the farm's salt, never the id she states, never the Steam id itself in
 * the status. UDP: no key at all (the handshake proves the code, not her id) */
static __attribute__((noinline)) void test_peer_key(void)
{
    static rig r;
    char want[MP_FIGURE_KEY_MAX], other[MP_FIGURE_KEY_MAX], st[1024];
    rig_init(&r, "pkudp", 0);
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\"");
    ev(&r.udp, MP_EV_CONNECTED, 11, "192.0.2.5:5000", 14, 0, 0);
    ev_json(&r.udp, 11, "{\"player_id\":\"0123456789abcdef\",\"t\":1}");
    tick(&r, 20);
    MP_CHECK(r.s->peer[0].has_pid && !status_has(&r, "peer_key"));   /* UDP proves the code, not her id: a stated id binds nothing */
    control(&r, "\"mode\":\"host\",\"join_code\":\"host-code-1\",\"fh_salt\":\"0123456789abcdef0123456789abcdef\"");
    tick(&r, 20);
    MP_CHECK(!status_has(&r, "peer_key"));                     /* not with the farm's salt either */
    ev_fig(&r.udp, 11, "{\"s\":\"id\",\"rev\":1}");
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "fh_in.json"));                       /* and her parts go nowhere */
    rig_free(&r);

    const uint64_t id = 76561198000000042ull;
    MP_CHECK(mp_figure_key(want, &id, NULL, "0123456789abcdef0123456789abcdef") == 34);
    MP_CHECK(mp_figure_key(other, &id, NULL, "fedcba9876543210fedcba9876543210") == 34);
    rig_init(&r, "pksteam", 1);
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");
    ev_peer(&r.steam, 5, id, "steam:x");
    ev_json(&r.steam, 5, "{\"player_id\":\"0123456789abcdef\",\"t\":1}");
    tick(&r, 20);
    MP_CHECK(!status_has(&r, "peer_key"));                      /* no salt (the host is on the title): no key, never her stated id */
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"0123456789abcdef0123456789abcdef\"");
    MP_CHECK(r.steam.listens == 1);                             /* the salt restarts nothing */
    status_of(&r, st, sizeof st);
    MP_CHECK(strstr(st, "\"peer_key\":\"") && strstr(st, want) && !strstr(st, "76561198000000042") && !strstr(st, "c:"));
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"FEDCBA9876543210fedcba9876543210\"");
    MP_CHECK(status_has(&r, other));                            /* another farm, and either case of hex */
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"zz23456789abcdef0123456789abcdef\"");
    MP_CHECK(!status_has(&r, "peer_key"));
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"0123456789abcdef0123456789abcdef\"");
    MP_CHECK(status_has(&r, want));
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");   /* back on the title */
    MP_CHECK(!status_has(&r, "peer_key"));
    MP_CHECK(log_count(&r, "0123456789abcdef") == 0 && log_count(&r, "76561198000000042") == 0);
    rig_free(&r);
}

/* FigureInbox/FigureOutbox of the relay: she sends the parts of fh_out.json one by one, the host hands what came under her key to
 * the game as fh_in.json, a part from nobody bound is dropped */
static __attribute__((noinline)) void test_figure_parts(void)
{
    static rig r;
    char buf[4096];
    const uint64_t her = 76561198000000042ull;
    char key[MP_FIGURE_KEY_MAX], want[4096];
    MP_CHECK(mp_figure_key(key, &her, NULL, "0123456789abcdef0123456789abcdef") == 34);
    rig_init(&r, "fighost", 1);
    put(r.dir, "fh_in.json", "{\"key\":\"c:aaaaaaaaaaaaaaaa\",\"parts\":[{}]}");   /* left by an earlier session */
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\"");
    MP_CHECK(!has(r.dir, "fh_in.json"));
    ev_peer(&r.steam, 11, her, "steam:x");
    ev_fig(&r.steam, 11, "{\"s\":\"id\",\"rev\":0}");          /* no salt yet: nobody is bound */
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "fh_in.json"));
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"0123456789abcdef0123456789abcdef\"");
    MP_CHECK(get(r.dir, "mp_status.json", buf, sizeof buf) > 0 && strstr(buf, key));   /* on disk at once, not with the beat */
    ev_fig(&r.steam, 11, "{\"s\":\"id\",\"rev\":1}");
    tick(&r, 20);
    snprintf(want, sizeof want, "{\"key\":\"%s\",\"parts\":[{\"s\":\"id\",\"rev\":1}]}", key);
    MP_CHECK(get(r.dir, "fh_in.json", buf, sizeof buf) > 0 && strcmp(buf, want) == 0);
    ev_fig(&r.steam, 11, "{\"s\":\"look\",\"rev\":2}");        /* the game has not taken the file: held */
    ev_fig(&r.steam, 11, "[1]");                               /* not an object: dropped */
    ev_fig(&r.steam, 11, "{\"s\":\"inv\",\"rev\":3}");
    tick(&r, 20);
    MP_CHECK(get(r.dir, "fh_in.json", buf, sizeof buf) > 0 && strstr(buf, "\"rev\":1") && !strstr(buf, "\"rev\":2"));
    path_of(buf, r.dir, "fh_in.json");
    MP_CHECK(plat_file_remove(buf) == MP_OK);
    tick(&r, 20);
    snprintf(want, sizeof want, "{\"key\":\"%s\",\"parts\":[{\"s\":\"look\",\"rev\":2},{\"s\":\"inv\",\"rev\":3}]}", key);
    MP_CHECK(get(r.dir, "fh_in.json", buf, sizeof buf) > 0 && strcmp(buf, want) == 0);
    ev_fig(&r.steam, 11, "{\"s\":\"day\",\"rev\":4}");         /* held while the game has not taken the file ... */
    tick(&r, 20);
    control(&r, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"host-code-1\",\"fh_salt\":\"fedcba9876543210fedcba9876543210\"");
    path_of(buf, r.dir, "fh_in.json");
    MP_CHECK(plat_file_remove(buf) == MP_OK);
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "fh_in.json"));                       /* ... and dropped when another farm was loaded */
    rig_free(&r);

    rig_init(&r, "figjoin", 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.3\",\"join_code\":\"abc\"");
    put(r.dir, "fh_out.json", "[{\"s\":\"id\",\"rev\":1}, 7, {\"s\":\"look\",\"rev\":2},{\"s\":\"inv\",\"rev\":3,\"d\":{\"a\":[1,\"],\"]}}]");
    tick(&r, 20);
    MP_CHECK(has(r.dir, "fh_out.json") && count_with(&r.udp, "\"rev\"") == 0);   /* no link yet: the list waits */
    ev(&r.udp, MP_EV_CONNECTED, 9, "192.0.2.3:7777", 14, 0, 0);
    tick(&r, 20);
    MP_CHECK(has(r.dir, "fh_out.json") && count_with(&r.udp, "\"rev\"") == 0);   /* linked, but no state of hers went yet */
    put(r.dir, "out.json", "{\"player_id\":\"0123456789abcdef\",\"t\":1}");
    tick(&r, 20);
    tick(&r, 20);
    MP_CHECK(!has(r.dir, "fh_out.json") && count_with(&r.udp, "\"rev\"") == 1);
    const sent_rec *f = sent_with(&r.udp, "\"rev\":1", 0);
    MP_CHECK(f && f->d[0] == MP_PKT_FIGURE && strcmp((const char *)f->d + 1, "{\"s\":\"id\",\"rev\":1}") == 0);
    tick(&r, 100);
    MP_CHECK(count_with(&r.udp, "\"rev\"") == 1);              /* one part per 250 ms */
    tick(&r, 200);
    MP_CHECK(count_with(&r.udp, "\"rev\"") == 2 && sent_with(&r.udp, "{\"s\":\"look\",\"rev\":2}", 0));
    put(r.dir, "fh_out.json", "[{\"s\":\"day\",\"rev\":4}]");     /* a new list while one is still going out: it waits */
    tick(&r, 20);
    MP_CHECK(has(r.dir, "fh_out.json"));
    control(&r, "\"mode\":\"off\"");                            /* she leaves: what is held goes at once */
    MP_CHECK(count_with(&r.udp, "\"rev\"") == 4 && sent_with(&r.udp, "\"a\":[1,\"],\"]", 0) && sent_with(&r.udp, "\"rev\":4", 0));
    MP_CHECK(count_with(&r.udp, "\"rev\":1") == 1 && count_with(&r.udp, "\"rev\":3") == 1);
    MP_CHECK(!has(r.dir, "fh_out.json"));
    rig_free(&r);

    /* a list of 33: 32 go, and the next list is taken right after the last part */
    rig_init(&r, "fig33", 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.3\",\"join_code\":\"abc\"");
    put(r.dir, "out.json", "{\"player_id\":\"0123456789abcdef\",\"t\":1}");
    ev(&r.udp, MP_EV_CONNECTED, 9, "192.0.2.3:7777", 14, 0, 0);
    tick(&r, 20);
    char list[2048];
    size_t at = 0;
    list[at++] = '[';
    for (int i = 1; i <= 33; i++)
        at += (size_t)snprintf(list + at, sizeof list - at, "%s{\"q\":%d}", i > 1 ? "," : "", i);
    list[at++] = ']';
    list[at] = 0;
    put(r.dir, "fh_out.json", list);
    for (int i = 0; i < 40; i++)
        tick(&r, 260);
    MP_CHECK(count_with(&r.udp, "\"q\":") == 32 && !sent_with(&r.udp, "\"q\":33}", 0));
    put(r.dir, "fh_out.json", "[{\"z\":1}]");
    tick(&r, 260);
    MP_CHECK(sent_with(&r.udp, "\"z\":1", 0) != NULL);
    rig_free(&r);

    rig_init(&r, "figbad", 0);
    control(&r, "\"mode\":\"join\",\"ip\":\"192.0.2.3\",\"join_code\":\"abc\"");
    put(r.dir, "out.json", "{\"player_id\":\"0123456789abcdef\",\"t\":1}");
    ev(&r.udp, MP_EV_CONNECTED, 9, "192.0.2.3:7777", 14, 0, 0);
    tick(&r, 20);
    put(r.dir, "fh_out.json", "[{\"s\":");                       /* fresh and broken: still being written, left alone */
    tick(&r, 20);
    MP_CHECK(has(r.dir, "fh_out.json") && count_with(&r.udp, "\"s\"") == 0);
    put(r.dir, "fh_out.json", "{\"s\":\"id\"}");                 /* not a list */
    tick(&r, 20);
    MP_CHECK(count_with(&r.udp, "\"s\"") == 0);
    rig_free(&r);
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--net") == 0)
        return run_net(argv[2]);
    signal(SIGPIPE, SIG_IGN);
    MP_CHECK(t_tmpdir(root, sizeof root) == 0);
    test_gate();
    test_session_gates();
    test_busy_port();
    test_code_needed();
    test_connect_error();
    test_failing_packet();
    test_snapshot_burst();
    test_push_to_unbound();
    test_host_flow();
    test_steam_rule();
    test_join_reconnect();
    test_wipe();
    test_host_bad_own();
    test_log_flood();
    test_label_first();
    test_port_range();
    test_retry();
    test_start_args();
    test_peer_key();
    test_figure_parts();
    if (!getenv("MP_SESSION_NO_PROCS"))
        test_two_processes(argv[0]);
    char cmd[700];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", root);
    if (system(cmd) != 0)
        fprintf(stderr, "could not remove %s\n", root);
    return mp_test_done("test_session");
}
