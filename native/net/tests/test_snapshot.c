/* snapshot.c against the relay (plan S13). Ported cases: SnapshotReceiverTests.cs (all seven) and HostSnapshotTests.cs (both,
 * on a stub of the link and the clock instead of a real RelayHost on UDP). Added: 64 MiB is taken and 64 MiB plus one byte is
 * refused on both sides, the packets of the host are those of the relay byte for byte (tests/golden/diag.txt "snapflow") and
 * the receiving side turns them back into the files. */
#define _GNU_SOURCE
#include "rp_test.h"
#include "../snapshot.h"
#include "../crypto.h"
#include "golden.h"

static mp_snap_rx RX;
static mp_files RXF, TXF;   /* the folder of each side (files.h) */
static mp_snap_tx TX, TX2;
static char RXD[340];   /* the receiving side of a link test writes here, as on another PC */
static uint64_t MONO = 1000;
static int LINK_UP = 1, TO_RX;
#define QMAX 64u
static struct { uint8_t d[1 + MP_SNAP_HEADER + MP_MAX_SNAPSHOT_CHUNK_BYTES]; size_t n; } OUT[QMAX];
static unsigned NOUT, NSENT;   /* NSENT: every packet sent, also past QMAX */

static uint64_t f_mono(void *c) { (void)c; return MONO; }

static void rx_feed(const uint8_t *p, size_t n)
{
    mp_packet pkt;
    mp_msg m;
    if (mp_codec_decode(p, n, &pkt) != MP_OK)
        return;
    if (pkt.kind == MP_PKT_SNAPSHOT)
        mp_snap_rx_chunk(&RX, &pkt);
    else if (pkt.kind == MP_PKT_JSON && mp_msg_parse(pkt.data, pkt.len, &m) == MP_OK)
        mp_snap_rx_control(&RX, &m);
}

static int f_send(void *c, const uint8_t *p, size_t n)
{
    (void)c;
    if (!LINK_UP)
        return MP_E_AGAIN;
    if (TO_RX)
        rx_feed(p, n);
    NSENT++;
    if (NOUT < QMAX && n <= sizeof OUT[0].d) {
        memcpy(OUT[NOUT].d, p, n);
        OUT[NOUT++].n = n;
    }
    return MP_OK;
}

static void begin(uint8_t id, int32_t chunks, int32_t bytes)
{
    mp_msg m;
    memset(&m, 0, sizeof m);
    m.kind = MP_MSG_SNAP_BEGIN;
    m.file_id = id;
    m.chunks = chunks;
    m.bytes = bytes;
    mp_snap_rx_control(&RX, &m);
}
static void ctl(int kind, uint8_t id)
{
    mp_msg m;
    memset(&m, 0, sizeof m);
    m.kind = kind;
    m.file_id = id;
    mp_snap_rx_control(&RX, &m);
}
static void chunk(uint8_t id, int32_t seq, const uint8_t *data, size_t n)
{
    uint8_t buf[1 + MP_SNAP_HEADER + MP_MAX_SNAPSHOT_CHUNK_BYTES];
    int k = mp_codec_enc_snap(buf, sizeof buf, id, seq, data, n);
    MP_CHECK(k > 0);
    rx_feed(buf, (size_t)k);
}
static void rx_new(void)
{
    fresh();
    MP_CHECK(mp_files_init(&RXF, MP, plat_wall_ms(), "file") == MP_OK && mp_snap_rx_init(&RX, &RXF, &LOG) == MP_OK);
}
/* the receiving end of a link test, in its own folder */
static void rx_at(const char *dir) { MP_CHECK(mp_files_init(&RXF, dir, plat_wall_ms(), "file") == MP_OK && mp_snap_rx_init(&RX, &RXF, &LOG) == MP_OK); }
#define WORLD   P(MP, MP_SNAP_WORLD_NAME)
#define TERRAIN P(MP, MP_SNAP_TERRAIN_NAME)

/* ---- SnapshotReceiverTests.cs ---- */

static void complete_snapshot_is_moved_into_place(void)
{
    static const uint8_t content[] = { 10, 20, 30 };
    uint8_t got[8];
    rx_new();
    begin(MP_SNAP_TERRAIN, 2, 3);
    MP_CHECK(mp_snap_rx_busy(&RX));
    chunk(MP_SNAP_TERRAIN, 0, content, 2);
    chunk(MP_SNAP_TERRAIN, 1, content + 2, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_TERRAIN);
    MP_CHECK(get(TERRAIN, got, sizeof got) == 3 && memcmp(got, content, 3) == 0);
    MP_CHECK(!t_exists(P(MP, MP_SNAP_TERRAIN_NAME ".part")));
    mp_snap_rx_close(&RX);
}

static void out_of_order_chunk_prevents_snapshot_commit(void)
{
    static const uint8_t two[] = { 2 };
    rx_new();
    begin(MP_SNAP_WORLD, 2, 2);
    chunk(MP_SNAP_WORLD, 1, two, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    MP_CHECK(!t_exists(WORLD));
    MP_CHECK(!t_exists(P(MP, MP_SNAP_WORLD_NAME ".part")));
    mp_snap_rx_close(&RX);
}

/* the file counted as complete before it was moved into place; a failed move then let snap_done apply a stale file */
static void a_file_that_cannot_be_moved_into_place_blocks_the_snapshot(void)
{
    static const uint8_t one[] = { 1 };
    rx_new();
    MP_CHECK(t_mkdir(WORLD) == 0);   /* the move onto a folder fails */
    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, one, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(!t_exists(P(MP, "mp_apply_world")));
    MP_CHECK(!t_exists(P(MP, MP_SNAP_WORLD_NAME ".part")));
    mp_snap_rx_close(&RX);
}

/* a terrain file dropped for a bad chunk left no trace; snap_done then applied the new world with the old terrain */
static void a_dropped_file_still_blocks_snapshot_done(void)
{
    static const uint8_t one[] = { 1 }, two[] = { 2 };
    rx_new();
    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, one, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    begin(MP_SNAP_TERRAIN, 2, 2);
    chunk(MP_SNAP_TERRAIN, 1, two, 1);   /* out of order: dropped */
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(!t_exists(P(MP, "mp_apply_world")));
    MP_CHECK(!mp_snap_rx_busy(&RX));
    mp_snap_rx_close(&RX);
}

static void snapshot_done_waits_for_every_started_file(void)
{
    static const uint8_t world[] = { 1 }, terrain[] = { 2, 3 };
    rx_new();
    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, world, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    begin(MP_SNAP_TERRAIN, 1, 2);
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(!t_exists(P(MP, "mp_apply_world")));

    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, world, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    begin(MP_SNAP_TERRAIN, 1, 2);
    chunk(MP_SNAP_TERRAIN, 0, terrain, 2);
    ctl(MP_MSG_SNAP_END, MP_SNAP_TERRAIN);
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(t_exists(P(MP, "mp_apply_world")));
    MP_CHECK(!mp_snap_rx_busy(&RX));
    mp_snap_rx_close(&RX);
}

/* C#: a cancelled chunk write can be cleaned up. Here: the session ends in the middle of a file. */
static void a_session_that_ends_during_a_file_leaves_no_part_file(void)
{
    static const uint8_t one[] = { 1 };
    rx_new();
    begin(MP_SNAP_WORLD, 2, 2);
    chunk(MP_SNAP_WORLD, 0, one, 1);
    MP_CHECK(t_exists(P(MP, MP_SNAP_WORLD_NAME ".part")));
    mp_snap_rx_close(&RX);
    mp_snap_rx_close(&RX);
    MP_CHECK(!t_exists(P(MP, MP_SNAP_WORLD_NAME ".part")));
    MP_CHECK(!mp_snap_rx_busy(&RX));
}

static void invalid_snapshot_metadata_does_not_create_partial_file(void)
{
    static const uint8_t one[] = { 1 };
    rx_new();
    begin(0, 1, 1);                       /* "unknown.bin": a name off the list reaches the receiver as id 0 */
    begin(9, 1, 1);
    begin(MP_SNAP_WORLD, -1, 1);
    begin(MP_SNAP_WORLD, 1, -1);
    begin(MP_SNAP_WORLD, 2, 1);           /* more pieces than bytes */
    begin(MP_SNAP_WORLD, 1, 0);
    begin(MP_SNAP_WORLD, 0, 1);
    MP_CHECK(count(MP, NULL) == 0);
    MP_CHECK(!mp_snap_rx_busy(&RX));
    /* 64 MiB is the limit: one byte more is refused, the limit itself is taken */
    begin(MP_SNAP_WORLD, 74566, (int32_t)MP_MAX_SNAPSHOT_FILE_BYTES + 1);
    MP_CHECK(count(MP, NULL) == 0 && !mp_snap_rx_busy(&RX));
    begin(MP_SNAP_WORLD, 74566, (int32_t)MP_MAX_SNAPSHOT_FILE_BYTES);
    MP_CHECK(t_exists(P(MP, MP_SNAP_WORLD_NAME ".part")) && mp_snap_rx_busy(&RX));
    /* a piece that would take the file past what was announced drops the file */
    begin(MP_SNAP_TERRAIN, 1, 1);
    chunk(MP_SNAP_TERRAIN, 0, (const uint8_t *)"ab", 2);
    MP_CHECK(!t_exists(P(MP, MP_SNAP_TERRAIN_NAME ".part")));
    chunk(MP_SNAP_TERRAIN, 0, one, 1);    /* nothing open under that name any more */
    ctl(MP_MSG_SNAP_END, MP_SNAP_TERRAIN);
    MP_CHECK(!t_exists(TERRAIN));
    mp_snap_rx_close(&RX);
    MP_CHECK(count(MP, NULL) == 0);
}

/* ---- HostSnapshotTests.cs ---- */

static void tx_new(void)
{
    fresh();
    MONO = 1000;
    NOUT = NSENT = 0;
    LINK_UP = 1;
    TO_RX = 0;
    snprintf(RXD, sizeof RXD, "%s/rx", ROOT);
    MP_CHECK(t_mkdir(RXD) == 0);
    mp_snap_env env = { &TXF, f_send, f_mono, NULL, &LOG };
    MP_CHECK(mp_files_init(&TXF, MP, plat_wall_ms(), "file") == MP_OK && mp_snap_tx_init(&TX, &env) == MP_OK);
    env.files = NULL;
    MP_CHECK(mp_snap_tx_init(&TX2, &env) == MP_E_ARG && mp_snap_rx_init(&RX, NULL, &LOG) == MP_E_ARG);
}
static void ticks(unsigned n, unsigned step_ms)
{
    for (unsigned i = 0; i < n; i++) {
        MONO += step_ms;
        NOW += step_ms;
        mp_snap_tx_tick(&TX);
    }
}
#define REQUEST P(MP, "mp_snap_request")
#define READY   P(MP, "mp_snap_ready")

/* the second request within 5 s was dropped for good; the joiner (one request per connect) then waited for a world that never came */
static void a_request_that_came_too_soon_is_served_once_the_gap_has_passed(void)
{
    tx_new();
    mp_snap_tx_request(&TX);
    MP_CHECK(file_is(REQUEST, "{}") && mp_snap_tx_busy(&TX));
    MP_CHECK(plat_file_remove(REQUEST) == MP_OK);
    put(WORLD, "", 0);
    puts_(READY, "ready");
    ticks(1, 100);
    MP_CHECK(!t_exists(READY));                       /* the first snapshot went out */
    MP_CHECK(NOUT == 3 && !mp_snap_tx_busy(&TX));     /* snap_begin, snap_end, snap_done of an empty world */
    uint64_t served = MONO;

    mp_snap_tx_request(&TX);
    ticks(10, 100);
    MP_CHECK(!t_exists(REQUEST));                     /* too soon: held back */
    mp_snap_tx_request(&TX);                          /* a third one (a reconnect) does not arm a second retry */
    while (!t_exists(REQUEST) && MONO < 20000)
        ticks(1, 100);
    MP_CHECK(t_exists(REQUEST));                      /* and served without another request */
    MP_CHECK(MONO - served >= MP_SNAPSHOT_REQUEST_MIN_MS && MONO - served <= MP_SNAPSHOT_REQUEST_MIN_MS + 200);
    unsigned said = 0;
    for (unsigned i = 0; i < NLOGS; i++)
        said += t_strstr(LOGS[i], "served once the gap has passed") != NULL;
    MP_CHECK(said == 1);
    mp_snap_tx_close(&TX);
    MP_CHECK(!mp_snap_tx_busy(&TX));
}

/* a ready file left over from an earlier request made the host ship whatever world file was lying there */
static void a_ready_file_older_than_the_request_is_not_taken_for_an_answer(void)
{
    tx_new();
    mp_snap_tx_request(&TX);
    MP_CHECK(t_exists(REQUEST));
    put(WORLD, "", 0);
    puts_(READY, "stale");
    int64_t asked = TXF.asked_ns;
    TXF.asked_ns = INT64_MAX;                         /* the request is newer than the ready file (files.h keeps its write time) */
    ticks(10, 100);
    MP_CHECK(t_exists(READY) && NOUT == 0);           /* ignored, still waiting */
    TXF.asked_ns = asked;
    ticks(1, 100);
    MP_CHECK(!t_exists(READY) && NOUT == 3);          /* a fresh answer is taken */
    mp_snap_tx_close(&TX);
}

static void the_game_that_never_answers_ends_the_wait_after_20_s(void)
{
    tx_new();
    mp_snap_tx_request(&TX);
    ticks(5, 100);
    MP_CHECK(plat_file_remove(REQUEST) == MP_OK);     /* the game took it (inside its world) and then wrote nothing */
    ticks(194, 100);
    MP_CHECK(mp_snap_tx_busy(&TX));
    ticks(8, 100);
    MP_CHECK(!mp_snap_tx_busy(&TX) && !t_exists(REQUEST) && NOUT == 0);
    /* a ready file without a world file sends nothing either */
    ticks(60, 100);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(1, 100);
    MP_CHECK(!mp_snap_tx_busy(&TX) && NOUT == 0);
    mp_snap_tx_close(&TX);
}

/* Real PCs 17.12.2026: she joined while his game was still on the title (lobby); the request lay untaken, the host gave up after
 * 20 s and her first join had no world until her next ask. An untaken request now waits for his game, and her asks meanwhile
 * get that one world, not a second copy after it. */
static void a_request_his_game_has_not_taken_waits_for_his_world(void)
{
    tx_new();
    mp_snap_tx_request(&TX);
    ticks(600, 100);                                  /* a minute on the title */
    MP_CHECK(mp_snap_tx_busy(&TX) && t_exists(REQUEST) && NOUT == 0);
    mp_snap_tx_request(&TX);                          /* her asks from the waiting page */
    ticks(300, 100);
    mp_snap_tx_request(&TX);
    unsigned said = 0;
    for (unsigned i = 0; i < NLOGS; i++)
        said += t_strstr(LOGS[i], "still waiting") != NULL;
    MP_CHECK(said == 1);
    MP_CHECK(plat_file_remove(REQUEST) == MP_OK);     /* he is in his world: the game takes it and answers */
    put(WORLD, "", 0);
    puts_(READY, "ready");
    ticks(1, 100);
    MP_CHECK(NOUT == 3 && !mp_snap_tx_busy(&TX));
    ticks(200, 100);
    MP_CHECK(NOUT == 3 && !t_exists(REQUEST));        /* no second copy for the asks that came while he was away */
    /* she leaves while his game has not taken the next one: the request goes, his game writes no world for nobody */
    mp_snap_tx_request(&TX);
    MP_CHECK(t_exists(REQUEST));
    mp_snap_tx_close(&TX);
    MP_CHECK(!t_exists(REQUEST) && !mp_snap_tx_busy(&TX));
}

/* Review 20.12.2026: an ask while her join's world went out was queued and served 5 s later, a second full copy in plain view after
 * her start. It is that world now. In a later round an ask after his game took the request still queues (her day change behind a
 * partial copy is not lost); one before the take is answered by that round's world. */
static void asks_while_her_join_world_goes_out_get_that_world(void)
{
    tx_new();
    put(WORLD, "", 0);
    mp_snap_tx_request(&TX);
    MP_CHECK(TX.join && plat_file_remove(REQUEST) == MP_OK);
    puts_(READY, "ready");
    LINK_UP = 0;
    ticks(1, 100);
    MP_CHECK(mp_snap_tx_busy(&TX) && NOUT == 0);     /* sending, the link takes nothing yet */
    mp_snap_tx_request(&TX);
    MP_CHECK(!TX.pending);
    LINK_UP = 1;
    ticks(1, 100);
    MP_CHECK(NOUT == 3 && !mp_snap_tx_busy(&TX));
    ticks(100, 100);
    MP_CHECK(NOUT == 3 && !t_exists(REQUEST));        /* no second copy */

    mp_snap_tx_request(&TX);                          /* a later round */
    MP_CHECK(!TX.join && t_exists(REQUEST));
    mp_snap_tx_request(&TX);                          /* untaken: that round's world answers it */
    MP_CHECK(!TX.pending);
    MP_CHECK(plat_file_remove(REQUEST) == MP_OK);     /* his game took it */
    mp_snap_tx_request(&TX);
    MP_CHECK(TX.pending);                             /* taken: queued as before */
    puts_(READY, "ready");
    ticks(1, 100);
    MP_CHECK(NOUT == 6);
    while (!t_exists(REQUEST) && MONO < 30000)
        ticks(1, 100);
    MP_CHECK(t_exists(REQUEST));                      /* served once the gap has passed */
    mp_snap_tx_close(&TX);
    mp_snap_tx_request(&TX);
    ticks(60, 100);                                   /* the 5 s gap */
    MP_CHECK(TX.join && t_exists(REQUEST));           /* the next partner's first ask is her join again */
    mp_snap_tx_close(&TX);
}

static void sparse(const char *path, uint64_t size)
{
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, path, PLAT_FS_RW) == MP_OK);
    MP_CHECK(plat_fs_truncate(&f, size) == MP_OK);
    plat_fs_close(&f);
}

static void a_world_of_64_mib_plus_one_byte_is_not_sent(void)
{
    tx_new();
    sparse(WORLD, (uint64_t)MP_MAX_SNAPSHOT_FILE_BYTES + 1u);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(2, 100);
    MP_CHECK(NOUT == 0 && !mp_snap_tx_busy(&TX));
    /* the terrain file has the same limit */
    ticks(60, 100);
    put(WORLD, "w", 1);
    sparse(TERRAIN, (uint64_t)MP_MAX_SNAPSHOT_FILE_BYTES + 1u);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(2, 100);
    MP_CHECK(NOUT == 0 && !mp_snap_tx_busy(&TX));
    /* exactly 64 MiB starts: snap_begin names 74 566 pieces */
    ticks(60, 100);
    sparse(TERRAIN, MP_MAX_SNAPSHOT_FILE_BYTES);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(1, 100);
    mp_packet p;
    mp_msg m;
    MP_CHECK(NOUT > 4 && mp_snap_tx_busy(&TX));
    MP_CHECK(mp_codec_decode(OUT[3].d, OUT[3].n, &p) == MP_OK && mp_msg_parse(p.data, p.len, &m) == MP_OK);
    MP_CHECK(m.kind == MP_MSG_SNAP_BEGIN && m.file_id == MP_SNAP_TERRAIN && m.chunks == 74566 && m.bytes == (int32_t)MP_MAX_SNAPSHOT_FILE_BYTES);
    mp_snap_tx_close(&TX);                            /* the partner left: nothing more goes out */
    unsigned sent = NOUT;
    ticks(3, 100);
    MP_CHECK(NOUT == sent && !mp_snap_tx_busy(&TX));
}

static void a_link_that_takes_nothing_gets_the_same_packet_again(void)
{
    static uint8_t world[2000], back[2100];
    for (unsigned i = 0; i < sizeof world; i++)
        world[i] = (uint8_t)(i * 7u);
    tx_new();
    put(WORLD, world, sizeof world);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    LINK_UP = 0;
    ticks(5, 100);
    MP_CHECK(NOUT == 0 && mp_snap_tx_busy(&TX));
    rx_at(RXD);                                       /* the other end of the link */
    TO_RX = 1;
    LINK_UP = 1;
    ticks(1, 100);
    MP_CHECK(NOUT == 6 && !mp_snap_tx_busy(&TX));     /* begin, 3 pieces, end, done */
    MP_CHECK(t_exists(P(RXD, "mp_apply_world")));
    MP_CHECK(get(P(RXD, MP_SNAP_WORLD_NAME), back, sizeof back) == (long)sizeof world && memcmp(back, world, sizeof world) == 0);
    mp_snap_rx_close(&RX);
    mp_snap_tx_close(&TX);
}

/* ---- the relay's packets ---- */

static char line[GOLDEN_LINE];
static uint8_t gw[4096], gt[4096], gp[2048], back[4096];

static void test_snapflow_golden(void)
{
    FILE *f = golden_open();
    unsigned lines = 0;
    char *w[64];
    while (f && fgets(line, sizeof line, f)) {
        int nw = golden_words(line, w, 64);
        if (nw < 5 || strcmp(w[0], "snapflow") != 0)
            continue;
        lines++;
        int wn = golden_hex(w[1], gw, sizeof gw), has_t = strcmp(w[2], "null") != 0, tn = has_t ? golden_hex(w[2], gt, sizeof gt) : 0;
        int want = atoi(w[3]);
        tx_new();
        put(WORLD, gw, (size_t)wn);
        if (has_t)
            put(TERRAIN, gt, (size_t)tn);
        mp_snap_tx_request(&TX);
        puts_(READY, "ready");
        ticks(2, 100);
        MP_CHECK(wn >= 0 && tn >= 0 && (int)NOUT == want && nw == 4 + want);
        for (int i = 0; i < want && i < (int)NOUT && 4 + i < nw; i++) {
            int n = golden_hex(w[4 + i], gp, sizeof gp);
            mp_test_checks++;
            if (n < 0 || (size_t)n != OUT[i].n || memcmp(gp, OUT[i].d, (size_t)n) != 0) {
                mp_test_failed++;
                fprintf(stderr, "snapflow line %u packet %d: C differs from C#\n", lines, i);
            }
        }
        /* and the receiving side makes the same files of the relay's packets */
        rx_at(RXD);
        for (int i = 0; i < want && 4 + i < nw; i++) {
            int n = golden_hex(w[4 + i], gp, sizeof gp);
            if (n > 0)
                rx_feed(gp, (size_t)n);
        }
        MP_CHECK(t_exists(P(RXD, "mp_apply_world")));
        MP_CHECK(get(P(RXD, MP_SNAP_WORLD_NAME), back, sizeof back) == wn && memcmp(back, gw, (size_t)wn) == 0);
        MP_CHECK(has_t ? get(P(RXD, MP_SNAP_TERRAIN_NAME), back, sizeof back) == tn && memcmp(back, gt, (size_t)tn) == 0
                       : !t_exists(P(RXD, MP_SNAP_TERRAIN_NAME)));
        mp_snap_rx_close(&RX);
        mp_snap_tx_close(&TX);
    }
    if (f)
        fclose(f);
    MP_CHECK(lines == 4);
    printf("diag.txt: %u snapflow lines checked against C#\n", lines);
}

/* S13 finding: a snap_done whose apply marker could not be written left the round open, so a second snap_done applied the
 * same world again without a new copy; now the round ends either way */
static void a_failed_apply_ends_the_round(void)
{
    static const uint8_t one[] = { 1 };
    rx_new();
    MP_CHECK(t_mkdir(P(MP, "mp_apply_world")) == 0);   /* the marker cannot be written over a folder */
    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, one, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(!mp_snap_rx_busy(&RX));
    mp_snap_rx_close(&RX);
}

/* ---- AP-38: the host's pictures set (art_set.zip) travels with the world, only when the host's mod asks (mp_art_send) ---- */

#define ART_TX P(MP, MP_SNAP_ART_NAME)
#define ART_RX_NAME MP_SNAP_ART_RX_NAME

static void the_pictures_set_goes_only_when_asked_and_lands_apart(void)
{
    static uint8_t art[1500], artback[1600];
    for (unsigned i = 0; i < sizeof art; i++)
        art[i] = (uint8_t)(i * 3u);
    tx_new();
    put(WORLD, "w", 1);
    put(ART_TX, art, sizeof art);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(2, 100);
    MP_CHECK(NOUT == 4);                              /* no flag: the world only (begin, piece, end, done) */
    ticks(60, 100);
    puts_(P(MP, "mp_art_send"), "1");
    rx_at(RXD);
    TO_RX = 1;
    NOUT = 4;   /* the first copy stays at 0..3: begin, piece, end, done of the world; this one starts at 4 */
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(2, 100);
    TO_RX = 0;
    MP_CHECK(t_exists(P(RXD, "mp_apply_world")));
    MP_CHECK(get(P(RXD, ART_RX_NAME), artback, sizeof artback) == (long)sizeof art && memcmp(artback, art, sizeof art) == 0);
    MP_CHECK(!t_exists(P(RXD, MP_SNAP_ART_NAME)));     /* never under the name of her own pack */
    /* the world is done before the set starts (a big set never holds the world back), the flag is used up, the hash is noted */
    mp_packet p;
    mp_msg m;
    MP_CHECK(NOUT > 8 && mp_codec_decode(OUT[7].d, OUT[7].n, &p) == MP_OK && mp_msg_parse(p.data, p.len, &m) == MP_OK);
    MP_CHECK(m.kind == MP_MSG_SNAP_DONE);
    MP_CHECK(mp_codec_decode(OUT[8].d, OUT[8].n, &p) == MP_OK && mp_msg_parse(p.data, p.len, &m) == MP_OK && m.kind == MP_MSG_SNAP_BEGIN && m.file_id == MP_SNAP_ART);
    MP_CHECK(!t_exists(P(MP, "mp_art_send")) && !mp_snap_tx_busy(&TX));
    uint8_t h[MP_SHA256_BYTES];
    char hex[2 * MP_SHA256_BYTES + 1];
    mp_sha256(h, art, sizeof art);
    for (unsigned i = 0; i < MP_SHA256_BYTES; i++)
        snprintf(hex + 2 * i, 3, "%02x", h[i]);
    MP_CHECK(file_is(P(RXD, "art_rx.sha"), hex));
    mp_snap_rx_close(&RX);
    mp_snap_tx_close(&TX);
}

/* AP-53: her side counts the pictures set as a transfer too (no update check or unpacking meanwhile), up to its end */
static void the_pictures_set_counts_as_busy(void)
{
    static const uint8_t two[] = { 1, 2 };
    rx_new();
    begin(MP_SNAP_ART, 1, 2);
    MP_CHECK(mp_snap_rx_busy(&RX));
    chunk(MP_SNAP_ART, 0, two, 2);
    ctl(MP_MSG_SNAP_END, MP_SNAP_ART);
    MP_CHECK(!mp_snap_rx_busy(&RX));
    mp_snap_rx_close(&RX);
}

static void a_pictures_set_over_the_limit_is_not_sent_and_not_taken(void)
{
    tx_new();
    put(WORLD, "w", 1);
    puts_(P(MP, "mp_art_send"), "1");
    sparse(ART_TX, (uint64_t)MP_MAX_ART_BYTES + 1u);
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(2, 100);
    MP_CHECK(NOUT == 4);                              /* the world goes, the set does not */
    mp_snap_tx_close(&TX);
    /* the receiving side refuses a begin over the limit, and a broken set never blocks the world */
    static const uint8_t one[] = { 1 };
    rx_new();
    begin(MP_SNAP_ART, 37283, (int32_t)MP_MAX_ART_BYTES + 1);
    begin(MP_SNAP_WORLD, 1, 1);
    chunk(MP_SNAP_WORLD, 0, one, 1);
    ctl(MP_MSG_SNAP_END, MP_SNAP_WORLD);
    begin(MP_SNAP_ART, 2, 2);
    chunk(MP_SNAP_ART, 1, one, 1);                    /* out of order: the set is dropped */
    ctl(MP_MSG_SNAP_END, MP_SNAP_ART);
    ctl(MP_MSG_SNAP_DONE, 0);
    MP_CHECK(t_exists(P(MP, "mp_apply_world")) && !t_exists(P(MP, ART_RX_NAME)) && !t_exists(P(MP, ART_RX_NAME ".part")));
    mp_snap_rx_close(&RX);
}

/* AP-46: over Steam the pieces went out 64 a tick (5.7 MB/s); Steam sends 1 MiB/s and buffers 512 KiB, so every state waited
 * behind up to half a second of world. Paced, the pieces stay under the link's rate and a state finds the buffer nearly empty. */
static void a_paced_world_goes_no_faster_than_its_rate(void)
{
    tx_new();
    static uint8_t big[100u * MP_SNAPSHOT_CHUNK_BYTES];
    memset(big, 'x', sizeof big);
    put(WORLD, big, sizeof big);
    TX.pace = 90u;                                    /* bytes per ms: one piece per 10 ms */
    mp_snap_tx_request(&TX);
    puts_(READY, "ready");
    ticks(1, 10);                                     /* the wait ends: snap_begin and the first burst */
    unsigned first = NSENT;
    MP_CHECK(first >= 2 && first <= 2u + MP_SNAP_PACE_BURST);
    ticks(10, 10);                                    /* 100 ms at 90 bytes/ms: 9000 bytes, ten pieces */
    MP_CHECK(NSENT - first >= 9 && NSENT - first <= 11);
    while (mp_snap_tx_busy(&TX) && MONO < 60000)
        ticks(1, 10);
    MP_CHECK(!mp_snap_tx_busy(&TX) && NSENT == 100u + 3u);   /* all pieces, begin, end, done */
    TX.pace = 0;
    mp_snap_tx_close(&TX);
}

int main(void)
{
    complete_snapshot_is_moved_into_place();
    out_of_order_chunk_prevents_snapshot_commit();
    a_file_that_cannot_be_moved_into_place_blocks_the_snapshot();
    a_dropped_file_still_blocks_snapshot_done();
    snapshot_done_waits_for_every_started_file();
    a_session_that_ends_during_a_file_leaves_no_part_file();
    invalid_snapshot_metadata_does_not_create_partial_file();
    a_request_that_came_too_soon_is_served_once_the_gap_has_passed();
    a_ready_file_older_than_the_request_is_not_taken_for_an_answer();
    the_game_that_never_answers_ends_the_wait_after_20_s();
    a_request_his_game_has_not_taken_waits_for_his_world();
    asks_while_her_join_world_goes_out_get_that_world();
    a_world_of_64_mib_plus_one_byte_is_not_sent();
    a_link_that_takes_nothing_gets_the_same_packet_again();
    test_snapflow_golden();
    a_failed_apply_ends_the_round();
    the_pictures_set_goes_only_when_asked_and_lands_apart();
    a_pictures_set_over_the_limit_is_not_sent_and_not_taken();
    the_pictures_set_counts_as_busy();
    a_paced_world_goes_no_faster_than_its_rate();
    if (ROOT[0])
        (void)plat_fs_remove_tree(ROOT);
    return mp_test_done("test_snapshot");
}
