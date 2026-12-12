/* The session over Steam (plan S17b): the real Steam transport (steam.c) over the lab double (../../shim-spike/labfake_msgs.c)
 * under real sessions (session.c, sess_steam.c) with the file channel in temp folders, all in this one process. Cases: the
 * invitation wait and an invitation from the host's friends list (SteamInviteListener, SteamInviteHost), the invited join with
 * the token as first key and the code as spare (never the other way round, M2), the join right (PLAN-LOBBY F4/B7, case LB12: a
 * third friend with the right code stays out under "invite", the pinned partner gets in), the UDP door under the join right,
 * an invitation that ran out, the wait without Steam. Test ids are small numbers, never real SteamIDs. Linux only. */
#define _GNU_SOURCE
#include "../sess.h"
#include "../udp_lnl.h"
#include "mp_test.h"
#include "t_os.h"
#include "../../shim-spike/labfake_msgs.c"
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

#define GAME MP_STEAM_GAME_APP
enum { H = 1, G = 2, T = 3 };   /* host, guest, a third friend of the host */

static char root[256];

typedef struct node {
    char dir[512];
    mp_files files;
    mp_file_ch fch;
    mp_ch ch;
    mp_guard guard;
    mp_transport udp, steam;
    void *umem, *smem;
    mp_labfake lf;
    mp_steam_api api;
    mp_sess *s;
    int seq;
    mp_log log;
    size_t loglen;
    char logbuf[1 << 15];
} node;

static node nodes[3];

static void sink(void *ctx, int level, const char *line)
{
    node *n = ctx;
    (void)level;
    size_t k = strlen(line);
    if (n->loglen + k + 2 < sizeof n->logbuf) {
        memcpy(n->logbuf + n->loglen, line, k);
        n->loglen += k;
        n->logbuf[n->loglen++] = '\n';
        n->logbuf[n->loglen] = 0;
    }
}

static void put(const node *n, const char *name, const char *text)
{
    char p[700];
    snprintf(p, sizeof p, "%s/%s", n->dir, name);
    MP_CHECK(plat_file_write_atomic(p, text, strlen(text), 0) == MP_OK);
}

static long get(const node *n, const char *name, char *buf, size_t cap)
{
    char p[700];
    snprintf(p, sizeof p, "%s/%s", n->dir, name);
    long k = plat_file_read(p, buf, cap - 1);
    buf[k > 0 ? k : 0] = 0;
    return k;
}

static int has(const node *n, const char *name)
{
    char p[700];
    snprintf(p, sizeof p, "%s/%s", n->dir, name);
    return t_exists(p);
}

/* with_steam 0: no Steam at all (no transport, no API) */
static void node_open(node *n, uint64_t id, const char *name, const mp_labfake_friend *fr, unsigned nfr, int with_steam)
{
    memset(n, 0, sizeof *n);
    snprintf(n->dir, sizeof n->dir, "%s/%llu", root, (unsigned long long)id);
    MP_CHECK(t_mkdir(n->dir) == 0);
    n->log.sink = sink, n->log.ctx = n, n->log.min_level = MP_LOG_DEBUG;
    MP_CHECK(mp_files_init(&n->files, n->dir, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&n->fch, &n->ch, &n->files) == MP_OK);
    mp_guard_init(&n->guard, &n->log, 1234 + id, 0);
    mp_udp_cfg uc;
    mp_udp_cfg_default(&uc);
    uc.log = &n->log;
    uc.guard = &n->guard;
    size_t um = mp_udp_mem_bytes(&uc);
    MP_CHECK(posix_memalign(&n->umem, 16, um) == 0 && mp_udp_init(&n->udp, n->umem, um, &uc) == MP_OK);
    mp_sess_cfg c;
    memset(&c, 0, sizeof c);
    c.log = &n->log;
    c.files = &n->files;
    c.ch = &n->ch;
    c.udp = &n->udp;
    if (with_steam) {
        char sd[300];
        snprintf(sd, sizeof sd, "%s/steam", root);
        MP_CHECK(mp_labfake_open(&n->lf, sd, id, name, GAME, fr, nfr, &n->api) == MP_OK);
        mp_steam_cfg sc;
        mp_steam_cfg_default(&sc);
        sc.log = &n->log;
        sc.api = &n->api;
        sc.guard = &n->guard;
        sc.connect_ms = 1500;
        sc.idle_ms = 3000;
        size_t sm = mp_steam_mem_bytes(&sc);
        MP_CHECK(posix_memalign(&n->smem, 16, sm) == 0 && mp_steam_init(&n->steam, n->smem, sm, &sc) == MP_OK);
        c.steam = &n->steam;
        c.steam_api = &n->api;
    }
    n->s = calloc(1, sizeof *n->s);
    MP_CHECK(n->s && mp_sess_init(n->s, &c) == MP_OK);
}

static void node_close(node *n)
{
    mp_sess_stop(n->s);
    mp_sess_wipe(n->s);
    free(n->s);
    free(n->umem);
    free(n->smem);
    if (n->lf.fd >= 0)
        close(n->lf.fd);
    n->lf.fd = -1;
}

static void control(node *n, const char *fields)
{
    char text[600];
    snprintf(text, sizeof text, "{%s,\"seq\":%d}", fields, ++n->seq);
    put(n, "mp_control.json", text);
}

static void tick_all(void)
{
    for (unsigned i = 0; i < 3; i++)
        if (nodes[i].s)
            mp_sess_tick(nodes[i].s, plat_mono_ms());
    struct timespec ts = { 0, 2 * 1000 * 1000 };
    nanosleep(&ts, NULL);
}

/* ticks every node until cond holds or ms passed; the result of cond */
#define UNTIL(cond, ms) ({ uint64_t _end = plat_mono_ms() + (ms); while (!(cond) && plat_mono_ms() < _end) tick_all(); (cond); })
#define RUN(ms) do { uint64_t _end = plat_mono_ms() + (ms); while (plat_mono_ms() < _end) tick_all(); } while (0)

static int status_is(const node *n, const char *state, const char *detail)
{
    return strcmp(n->files.state, state) == 0 && strcmp(n->files.detail, detail ? detail : "") == 0;
}

static int file_has(const node *n, const char *name, const char *needle)
{
    static char buf[16384];
    return get(n, name, buf, sizeof buf) > 0 && strstr(buf, needle) != NULL;
}

static int log_count(const node *n, const char *needle)
{
    int k = 0;
    for (const char *p = n->logbuf; (p = strstr(p, needle)); p++)
        k++;
    return k;
}

static long long json_num(const node *n, const char *name, const char *key)
{
    static char buf[4096];
    char pat[64];
    if (get(n, name, buf, sizeof buf) <= 0)
        return -1;
    snprintf(pat, sizeof pat, "\"%s\":", key);
    const char *p = strstr(buf, pat);
    return p ? atoll(p + strlen(pat)) : -1;
}

/* ---------- the cases ---------- */

static node *h = &nodes[0], *g = &nodes[1], *t = &nodes[2];

/* Steam wait, the host's list and invitation, the invited join with a wrong code: the token is the first key */
static void test_invite_flow(void)
{
    control(g, "\"mode\":\"off\",\"steam\":true");
    MP_CHECK(UNTIL(status_is(g, "idle", "steam_waiting"), 2000));
    MP_CHECK(!has(g, "steam_invite.json"));

    put(h, "out.json", "{\"player_id\":\"host-1\",\"n\":1}");
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"invite\"");
    MP_CHECK(UNTIL(status_is(h, "listening", NULL) && has(h, "steam_friends.json"), 2000));
    MP_CHECK(mp_sess_socks(h->s, NULL, 0) == 0);                      /* rule 2: no UDP port with Steam on */
    MP_CHECK(file_has(h, "steam_friends.json", "{\"name\":\"Guest\",\"online\":true,\"playing\":true}"));
    long long rev = json_num(h, "steam_friends.json", "rev");
    MP_CHECK(rev > 0);
    /* the rows: Guest and Other, both in the game, by name */
    char req[128];
    snprintf(req, sizeof req, "{\"rev\":%lld,\"index\":0,\"seq\":4711}", rev);
    put(h, "steam_invite_req.json", req);
    MP_CHECK(UNTIL(file_has(h, "steam_invite_ack.json", "\"seq\":4711"), 2000));
    MP_CHECK(file_has(h, "steam_invite_ack.json", "\"ok\":true") && file_has(h, "steam_invite_ack.json", "\"name\":\"Guest\""));
    MP_CHECK(!has(h, "steam_invite_req.json"));
    /* a stale row number gets "stale", nobody is invited */
    snprintf(req, sizeof req, "{\"rev\":%lld,\"index\":0,\"seq\":4712}", rev + 5);
    put(h, "steam_invite_req.json", req);
    MP_CHECK(UNTIL(file_has(h, "steam_invite_ack.json", "\"seq\":4712"), 2000));
    MP_CHECK(file_has(h, "steam_invite_ack.json", "\"ok\":false") && file_has(h, "steam_invite_ack.json", "\"why\":\"stale\""));

    MP_CHECK(UNTIL(has(g, "steam_invite.json"), 2000));
    MP_CHECK(file_has(g, "steam_invite.json", "\"from\":\"Host\"") && file_has(g, "steam_invite.json", "\"token\":true"));
    long long inv = json_num(g, "steam_invite.json", "seq");
    MP_CHECK(inv > 0);

    /* she says yes; her saved code is wrong, the invitation's token is the key that counts */
    put(g, "out.json", "{\"player_id\":\"guest-1\",\"n\":1}");
    char c[200];
    snprintf(c, sizeof c, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"wrong-code-1\",\"invite\":%lld", inv);
    control(g, c);
    MP_CHECK(UNTIL(status_is(g, "connected", NULL) && h->files.peers == 1, 5000));
    MP_CHECK(!has(g, "steam_invite.json"));                          /* the wait ended with the join */
    MP_CHECK(log_count(h, "wrong join code") == 0);                  /* the token went first: no guess at the code */
    MP_CHECK(UNTIL(file_has(h, "remote.json", "guest-1") && file_has(g, "remote.json", "host-1"), 3000));
    /* both remember the other one, outside GML's files the game reads */
    MP_CHECK(UNTIL(file_has(g, "steam_partner.txt", "1") && file_has(h, "steam_partner.txt", "2"), 1000));
    control(g, "\"mode\":\"off\",\"steam\":true");
    MP_CHECK(UNTIL(h->files.peers == 0, 3000));
}

/* files a crash left behind: an old invitation is not shown, an old request invites nobody of the new list */
static void test_stale_files(void)
{
    put(g, "steam_invite.json", "{\"seq\":7,\"from\":\"Host\",\"token\":true}");
    control(g, "\"mode\":\"off\",\"steam\":true");
    MP_CHECK(UNTIL(status_is(g, "idle", "steam_waiting") && !has(g, "steam_invite.json"), 2000));
    put(h, "steam_invite_req.json", "{\"rev\":1,\"index\":0,\"seq\":9}");
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"invite\"");
    MP_CHECK(UNTIL(status_is(h, "listening", NULL) && has(h, "steam_friends.json"), 2000));
    RUN(600);
    MP_CHECK(!has(h, "steam_invite_ack.json") && !has(g, "steam_invite.json"));
    control(h, "\"mode\":\"off\"");
    control(g, "\"mode\":\"off\"");
    RUN(100);
}

/* LB12: under "invite" a third friend with the right code gets no answer; the pinned partner gets in with the code alone */
static void test_invite_only(void)
{
    control(t, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\"");
    RUN(2500);
    MP_CHECK(h->files.peers == 0 && !status_is(t, "connected", NULL));
    mp_steam_stats st;
    mp_steam_stats_get(&h->steam, &st);
    MP_CHECK(st.uninvited > 0);
    control(t, "\"mode\":\"off\"");
    /* the partner, without an invitation: the pin lets her in */
    control(g, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\"");
    MP_CHECK(UNTIL(status_is(g, "connected", NULL) && h->files.peers == 1, 5000));
    control(g, "\"mode\":\"off\"");
    MP_CHECK(UNTIL(h->files.peers == 0, 3000));
    /* the pin comes from the file when the host starts: Other written there, Other gets in with the code alone */
    control(h, "\"mode\":\"off\"");
    RUN(100);
    put(h, "steam_partner.txt", "3\n");
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"invite\"");
    MP_CHECK(UNTIL(status_is(h, "listening", NULL), 2000));
    control(t, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\"");
    MP_CHECK(UNTIL(status_is(t, "connected", NULL) && h->files.peers == 1, 5000));
    control(t, "\"mode\":\"off\"");
    MP_CHECK(UNTIL(h->files.peers == 0, 3000));
    /* "friends": the third one gets in with the code; the change took effect without a restart of the host */
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"friends\"");
    control(t, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\"");
    MP_CHECK(UNTIL(status_is(t, "connected", NULL) && h->files.peers == 1, 5000));
    MP_CHECK(UNTIL(file_has(h, "steam_partner.txt", "3"), 1000));
    /* a stricter rule while she is in: it applies at the next join, she stays */
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"invite\"");
    RUN(1500);
    MP_CHECK(status_is(t, "connected", NULL) && h->files.peers == 1);
    control(t, "\"mode\":\"off\"");
    MP_CHECK(UNTIL(h->files.peers == 0, 3000));
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"friends\"");
}

/* the host started again (tokens void): the invitation's token fails, the code is the spare key and gets her in; the pin
 * follows whoever joined last */
static void test_spare_code(void)
{
    control(h, "\"mode\":\"off\"");
    RUN(100);
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"invite\"");
    MP_CHECK(UNTIL(status_is(h, "listening", NULL) && has(h, "steam_friends.json"), 2000));
    control(g, "\"mode\":\"off\",\"steam\":true");
    MP_CHECK(UNTIL(status_is(g, "idle", "steam_waiting"), 2000));
    long long rev = json_num(h, "steam_friends.json", "rev");
    char req[128];
    snprintf(req, sizeof req, "{\"rev\":%lld,\"index\":0,\"seq\":4713}", rev);
    put(h, "steam_invite_req.json", req);
    MP_CHECK(UNTIL(has(g, "steam_invite.json"), 2000));
    long long inv = json_num(g, "steam_invite.json", "seq");
    control(h, "\"mode\":\"off\"");
    RUN(100);
    /* "friends": the pin is Other now (she joined last), under "invite" Guest would get no answer at all */
    control(h, "\"mode\":\"host\",\"steam\":true,\"join_code\":\"farm-code-77\",\"join\":\"friends\"");
    MP_CHECK(UNTIL(status_is(h, "listening", NULL), 2000));
    char c[200];
    int wrong = log_count(h, "wrong join code");
    snprintf(c, sizeof c, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\",\"invite\":%lld", inv);
    control(g, c);
    MP_CHECK(UNTIL(status_is(g, "connected", NULL) && h->files.peers == 1, 6000));
    MP_CHECK(log_count(h, "wrong join code") == wrong + 1);                  /* the token key once, then the code */
    control(g, "\"mode\":\"off\"");
    MP_CHECK(UNTIL(h->files.peers == 0, 3000));
}

/* an invitation number the session does not hold (ran out, or the game was restarted) */
static void test_invite_expired(void)
{
    control(g, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"farm-code-77\",\"invite\":12345");
    MP_CHECK(UNTIL(status_is(g, "error", "invite_expired"), 1000));
    control(g, "\"mode\":\"off\"");
    RUN(50);
}

/* the UDP door opens only under "code" (AP2 point 3); a rule change while open with nobody in closes it */
static void test_udp_rule(void)
{
    char c[200];
    int port = 20000 + (int)(getpid() % 20000);   /* never 7777, the real relay's port */
#define UDP_HOST(rule) (snprintf(c, sizeof c, "\"mode\":\"host\",\"steam\":false,\"port\":%d,\"join_code\":\"farm-code-77\",\"join\":\"%s\"", port, rule), c)
    control(h, UDP_HOST("invite"));
    MP_CHECK(UNTIL(status_is(h, "error", "invite_only"), 1000));
    MP_CHECK(mp_sess_socks(h->s, (plat_sock[4]){ 0 }, 4) == 0);
    control(h, UDP_HOST("code"));
    MP_CHECK(UNTIL(status_is(h, "listening", NULL), 1000));
    MP_CHECK(mp_sess_socks(h->s, (plat_sock[4]){ 0 }, 4) > 0);
    control(h, UDP_HOST("friends"));
    MP_CHECK(UNTIL(status_is(h, "error", "invite_only"), 1000));
    MP_CHECK(mp_sess_socks(h->s, (plat_sock[4]){ 0 }, 4) == 0);
    /* with someone inside a rule change puts nobody out; the door shuts once she leaves */
    control(h, UDP_HOST("code"));
    MP_CHECK(UNTIL(status_is(h, "listening", NULL), 1000));
    char j[200];
    snprintf(j, sizeof j, "\"mode\":\"join\",\"steam\":false,\"ip\":\"127.0.0.1\",\"port\":%d,\"join_code\":\"farm-code-77\"", port);
    control(g, j);
    MP_CHECK(UNTIL(status_is(g, "connected", NULL) && h->files.peers == 1, 5000));
    control(h, UDP_HOST("invite"));
    RUN(1500);
    MP_CHECK(status_is(g, "connected", NULL) && h->files.peers == 1 && status_is(h, "listening", NULL));
    control(g, "\"mode\":\"off\"");
    MP_CHECK(UNTIL(status_is(h, "error", "invite_only"), 3000));
    MP_CHECK(mp_sess_socks(h->s, (plat_sock[4]){ 0 }, 4) == 0);
    control(h, "\"mode\":\"off\"");
    RUN(50);
}

/* the wait without Steam: the game's row says invitations cannot arrive */
static void test_wait_without_steam(void)
{
    static node n;
    node_open(&n, 9, "Solo", NULL, 0, 0);
    control(&n, "\"mode\":\"off\",\"steam\":true");
    for (int i = 0; i < 5; i++)
        mp_sess_tick(n.s, plat_mono_ms() + 20u * (unsigned)i);
    MP_CHECK(status_is(&n, "idle", "steam_off"));
    control(&n, "\"mode\":\"join\",\"steam\":true,\"join_code\":\"x-code-1\",\"invite\":99");
    for (int i = 0; i < 5; i++)
        mp_sess_tick(n.s, plat_mono_ms() + 200u + 20u * (unsigned)i);
    MP_CHECK(status_is(&n, "error", "steam_off"));   /* not "ran out": no invitation could have come */
    node_close(&n);
}

int main(void)
{
    snprintf(root, sizeof root, "/tmp/mt-sess-steam-%d", (int)getpid());
    MP_CHECK(t_mkdir(root) == 0);
    char sd[300];
    snprintf(sd, sizeof sd, "%s/steam", root);
    MP_CHECK(t_mkdir(sd) == 0);
    mp_labfake_friend hf[] = { { G, "Guest", GAME }, { T, "Other", GAME } };
    mp_labfake_friend gf[] = { { H, "Host", GAME } };
    node_open(h, H, "Host", hf, 2, 1);
    node_open(g, G, "Guest", gf, 1, 1);
    node_open(t, T, "Other", gf, 1, 1);
    test_stale_files();
    test_invite_flow();
    test_invite_only();
    test_spare_code();
    test_invite_expired();
    test_udp_rule();
    test_wait_without_steam();
    for (unsigned i = 0; i < 3; i++)
        node_close(&nodes[i]);
    char cmd[400];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", root);
    if (system(cmd) != 0)
        fprintf(stderr, "could not remove %s\n", root);
    return mp_test_done("test_sess_steam");
}
