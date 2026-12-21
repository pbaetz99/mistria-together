/* files.c: the file channel behind chan.h, mp_status.json and the snapshot files. The cases are the relay's:
 * OutFileWatcherTests.cs, RemoteWriteTests.cs, StatusReporterTests.cs and the file cases of RelayFileStoreTests.cs. Where the
 * relay waited on a file watcher the channel is looked at with tick(now): a case about the wait becomes one about the tick. */
#define _GNU_SOURCE
#include "../codec.h"
#include "../files.h"
#include "../mp_err.h"
#include "mp_test.h"
#include "t_os.h"

static char root[256];
static char P[PLAT_PATH_MAX];
static const char *path(const char *rel) { snprintf(P, sizeof P, "%s/%s", root, rel); return P; }

static int put(const char *rel, const char *text) { return plat_file_write_atomic(path(rel), text, strlen(text), 0); }
static char got[4096];
static const char *slurp(const char *rel)
{
    long n = plat_file_read(path(rel), got, sizeof got - 1);
    got[n > 0 ? n : 0] = 0;
    return n < 0 ? NULL : got;
}
static int same_stamp(const plat_stamp *a, const plat_stamp *b) { return a->mtime_ns == b->mtime_ns && a->size == b->size && a->id == b->id; }

static mp_files F, F2;
static mp_file_ch S;
static mp_ch ch;
static uint64_t now = 1000;   /* the net thread's clock, moved by hand */

static int recv_is(int kind, const char *want)
{
    const uint8_t *m = NULL;
    long n = ch.ops->recv(&ch, kind, &m);
    return want ? n == (long)strlen(want) && memcmp(m, want, (size_t)n) == 0 : n == 0;
}
static void look(void) { now += MP_FILES_POLL_MS; ch.ops->tick(&ch, now); }

/* ---------- OutFileWatcherTests ---------- */
static void test_out_file(void)
{
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&S, &ch, &F) == MP_OK && strcmp(ch.name, "file") == 0);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL) && recv_is(MP_CH_CONTROL, NULL));   /* no files yet */

    /* WriteWakesTheWaitBeforeTheTimeLimit: a write is there at the next look */
    MP_CHECK(put("out.json", "{\"player_id\":\"p\",\"t\":1}") == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"player_id\":\"p\",\"t\":1}"));

    /* WaitReturnsFalseAfterTheNetWhenNothingChanged */
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL));

    /* ThrottledPeersKeepTheShortStep: the files are looked at every MP_FILES_POLL_MS, not on every round of the net thread */
    MP_CHECK(put("out.json", "{\"player_id\":\"p\",\"t\":2}") == MP_OK);
    ch.ops->tick(&ch, now + MP_FILES_POLL_MS - 1);
    MP_CHECK(recv_is(MP_CH_STATE, NULL));
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"player_id\":\"p\",\"t\":2}"));

    /* ManySignalsAreOneWakeUp: three writes between two looks are one message, the newest */
    MP_CHECK(put("out.json", "{\"t\":3}") == MP_OK && put("out.json", "{\"t\":4}") == MP_OK && put("out.json", "{\"t\":55}") == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":55}") && recv_is(MP_CH_STATE, NULL));

    /* GML truncates, then writes: the empty file in between is nothing, the text after it is read */
    plat_fh f;
    MP_CHECK(plat_fs_open(&f, path("out.json"), PLAT_FS_RW) == MP_OK && plat_fs_truncate(&f, 0) == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL));
    MP_CHECK(plat_fs_pwrite(&f, 0, "{\"t\":6}", 7) == MP_OK);
    plat_fs_close(&f);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":6}"));

    /* a message left lying is replaced by the newer one */
    MP_CHECK(put("out.json", "{\"t\":7}") == MP_OK);
    look();
    MP_CHECK(put("out.json", "{\"t\":8}") == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":8}"));

    /* mp_control.json comes the same way and parses */
    MP_CHECK(put("mp_control.json", "{\"mode\":\"host\",\"port\":7777.0,\"seq\":3}") == MP_OK);
    look();
    const uint8_t *m = NULL;
    long n = ch.ops->recv(&ch, MP_CH_CONTROL, &m);
    mp_control c;
    MP_CHECK(n > 0 && mp_control_parse(m, (size_t)n, &c) == MP_OK && strcmp(c.mode, "host") == 0 && c.port == 7777 && c.seq == 3);
    MP_CHECK(recv_is(MP_CH_CONTROL, NULL) && recv_is(MP_CH_STATE, NULL));
    MP_CHECK(ch.ops->recv(&ch, 7, &m) == MP_E_ARG && ch.ops->recv(&ch, MP_CH_STATE, NULL) == MP_E_ARG);

    /* limits: 1 MiB is a state, one byte more is dropped and counted; a control file over its limit too */
    static char big[MP_MAX_JSON_BYTES + 2];
    for (size_t i = 0; i < sizeof big - 1; i++)
        big[i] = (char)('a' + i % 23);
    MP_CHECK(plat_file_write_atomic(path("out.json"), big, MP_MAX_JSON_BYTES, 0) == MP_OK);
    look();
    n = ch.ops->recv(&ch, MP_CH_STATE, &m);
    MP_CHECK(n == (long)MP_MAX_JSON_BYTES && memcmp(m, big, MP_MAX_JSON_BYTES) == 0);
    MP_CHECK(S.bad == 0);
    MP_CHECK(plat_file_write_atomic(path("out.json"), big, MP_MAX_JSON_BYTES + 1, 0) == MP_OK);
    look();
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL) && S.bad == 1);   /* counted once, not at every look */
    MP_CHECK(plat_file_write_atomic(path("mp_control.json"), big, MP_CH_CONTROL_MAX + 1, 0) == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_CONTROL, NULL) && S.bad == 2);

    /* MissingFolderFallsBackToPolling: no folder is no error, and the file is read once both are there */
    char sub[PLAT_PATH_MAX];
    snprintf(sub, sizeof sub, "%s/nope", root);
    /* a snapshot request or answer of an earlier run goes at the start: his game would write a world for nobody */
    MP_CHECK(put("mp_snap_request", "{}") == MP_OK && put("mp_snap_ready", "{}") == MP_OK);
    MP_CHECK(mp_files_init(&F2, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(!t_exists(path("mp_snap_request")) && !t_exists(path("mp_snap_ready")));
    MP_CHECK(mp_files_init(&F2, sub, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(mp_file_ch_init(&S, &ch, &F2) == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL));
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)"data", 4) == MP_E_IO);   /* WriteRemoteReportsFailureWhenDirectoryDoesNotExist */
    MP_CHECK(t_mkdir(sub) == 0 && put("nope/out.json", "{\"t\":9}") == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"t\":9}"));

    /* FileWrittenBeforeThisProcessStartedReadsAsMissing: out.json from an earlier session is a leftover, the control file is not */
    MP_CHECK(put("out.json", "{\"player_id\":\"old\"}") == MP_OK && put("mp_control.json", "{\"mode\":\"join\",\"seq\":9}") == MP_OK);
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms() + 3600 * 1000, "file") == MP_OK && mp_file_ch_init(&S, &ch, &F) == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, NULL) && recv_is(MP_CH_CONTROL, "{\"mode\":\"join\",\"seq\":9}"));
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK && mp_file_ch_init(&S, &ch, &F) == MP_OK);
    MP_CHECK(put("out.json", "{\"player_id\":\"new\"}") == MP_OK);
    look();
    MP_CHECK(recv_is(MP_CH_STATE, "{\"player_id\":\"new\"}"));
}

/* ---------- RemoteWriteTests, RelayFileStoreTests ---------- */
static void test_remote(void)
{
    static const char a[] = "{\"players\":[{\"player_id\":\"joiner\",\"t\":1}]}", b[] = "{\"players\":[]}";
    plat_stamp s0, s1;
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK && mp_file_ch_init(&S, &ch, &F) == MP_OK);
    plat_file_remove(path("remote.json"));

    /* WriteRemoteReplacesExistingFile */
    MP_CHECK(put("remote.json", "old") == MP_OK);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)a, sizeof a - 1) == MP_OK);
    MP_CHECK(slurp("remote.json") && strcmp(got, a) == 0 && !t_exists(path("remote.json.tmp")));

    /* HostLeavesRemoteJsonAloneWhenOnlyItsOwnStateChanged: the same text is not written again ... */
    MP_CHECK(plat_file_stamp(path("remote.json"), &s0) == MP_OK);
    t_usleep(20000);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)a, sizeof a - 1) == MP_OK);
    MP_CHECK(plat_file_stamp(path("remote.json"), &s1) == MP_OK && same_stamp(&s0, &s1));
    /* ... but a missing file is, even though the text is the same */
    MP_CHECK(plat_file_remove(path("remote.json")) == MP_OK);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)a, sizeof a - 1) == MP_OK && slurp("remote.json") && strcmp(got, a) == 0);
    /* and another text replaces it */
    MP_CHECK(plat_file_stamp(path("remote.json"), &s0) == MP_OK);
    t_usleep(20000);
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)b, sizeof b - 1) == MP_OK && slurp("remote.json") && strcmp(got, b) == 0);
    MP_CHECK(plat_file_stamp(path("remote.json"), &s1) == MP_OK && !same_stamp(&s0, &s1));

    /* the session ended: remote.json goes, and the next partner's text is written even if it is the old one */
    ch.ops->clear(&ch);
    MP_CHECK(!t_exists(path("remote.json")));
    ch.ops->clear(&ch);   /* twice is fine */
    MP_CHECK(ch.ops->send(&ch, (const uint8_t *)b, sizeof b - 1) == MP_OK && slurp("remote.json") && strcmp(got, b) == 0);

    static uint8_t big[MP_MAX_JSON_BYTES + 1];
    memset(big, 'x', sizeof big);
    MP_CHECK(ch.ops->send(&ch, big, MP_MAX_JSON_BYTES + 1) == MP_E_LIMIT && slurp("remote.json") && strcmp(got, b) == 0);
    MP_CHECK(ch.ops->send(&ch, NULL, 1) == MP_E_ARG);

    /* CleanupTemporaryFilesRemovesStaleArtifacts */
    MP_CHECK(plat_file_write_atomic(path("status.tmp"), "temporary", 9, 0) == MP_OK &&
             plat_file_write_atomic(path("snapshot.part"), "partial", 7, 0) == MP_OK);
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(!t_exists(path("status.tmp")) && !t_exists(path("snapshot.part")) && t_exists(path("remote.json")));

    /* arguments */
    static char longdir[MP_FILES_DIR_MAX + 2];
    memset(longdir, 'd', sizeof longdir - 1);
    MP_CHECK(mp_files_init(&F2, longdir, 0, "file") == MP_E_LIMIT);
    MP_CHECK(mp_files_init(NULL, root, 0, "file") == MP_E_ARG && mp_files_init(&F2, NULL, 0, "file") == MP_E_ARG);
    MP_CHECK(mp_files_init(&F2, root, 0, "Mem!") == MP_E_ARG && mp_files_init(&F2, root, 0, NULL) == MP_E_ARG);
    MP_CHECK(mp_file_ch_init(NULL, &ch, &F) == MP_E_ARG && mp_file_ch_init(&S, NULL, &F) == MP_E_ARG && mp_file_ch_init(&S, &ch, NULL) == MP_E_ARG);
}

/* ---------- StatusReporterTests ---------- */
static void test_status(void)
{
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK);
    MP_CHECK(!t_exists(path("mp_status.json")));   /* RunStopsWhenCancelled: nothing ran, nothing is written */

    /* WriteOncePublishesCurrentStatus */
    MP_CHECK(mp_status_set(&F, "connected", "join", 2, "ready") == MP_OK);
    MP_CHECK(mp_status_write(&F) == MP_OK);
    MP_CHECK(slurp("mp_status.json") &&
             strcmp(got, "{\"hb\":1,\"state\":\"connected\",\"role\":\"join\",\"peers\":2,\"detail\":\"ready\",\"chan\":\"file\"}") == 0);
    static const char *const names[] = { "hb", "state", "role", "peers", "detail", "chan" };
    mp_json_val v[6];
    int64_t hb = 0, peers = 0;
    MP_CHECK(mp_json_check((const uint8_t *)got, strlen(got), MP_JSON_UNIQUE_KEYS, names, 6, v) == MP_OK);
    MP_CHECK(mp_json_int((const uint8_t *)got, &v[0], 0, 100, &hb) == MP_OK && hb == 1);
    MP_CHECK(mp_json_str_eq((const uint8_t *)got, &v[1], "connected") && mp_json_str_eq((const uint8_t *)got, &v[2], "join"));
    MP_CHECK(mp_json_int((const uint8_t *)got, &v[3], 0, 100, &peers) == MP_OK && peers == 2);
    MP_CHECK(mp_json_str_eq((const uint8_t *)got, &v[4], "ready") && mp_json_str_eq((const uint8_t *)got, &v[5], "file"));
    MP_CHECK(!t_exists(path("mp_status.json.tmp")));

    /* AP-06: peer_key, only a well formed key; anything else changes nothing */
    MP_CHECK(mp_status_peer_key(&F, "c:0123456789abcdef") == MP_OK && mp_status_write(&F) == MP_OK && slurp("mp_status.json") &&
             t_strstr(got, ",\"peer_key\":\"c:0123456789abcdef\"}"));
    MP_CHECK(mp_status_peer_key(&F, "c:0123456789ABCDEF") == MP_E_ARG && mp_status_peer_key(&F, "s:0123") == MP_E_ARG &&
             mp_status_peer_key(&F, "x:0123456789abcdef") == MP_E_ARG && mp_status_peer_key(&F, "c:0123456789abcde\"") == MP_E_ARG);
    MP_CHECK(mp_status_peer_key(&F, "s:0123456789abcdef0123456789abcdef") == MP_OK && mp_status_write(&F) == MP_OK &&
             slurp("mp_status.json") && t_strstr(got, "\"peer_key\":\"s:0123456789abcdef0123456789abcdef\""));
    MP_CHECK(mp_status_peer_key(&F, NULL) == MP_OK && mp_status_write(&F) == MP_OK && slurp("mp_status.json") && !t_strstr(got, "peer_key"));

    /* TryDeleteRemovesStatusFile */
    mp_status_remove(&F);
    MP_CHECK(!t_exists(path("mp_status.json")));
    mp_status_remove(&F);

    /* RunAsync: at once, then every 500 ms; the heartbeat counts up; no detail is null; the channel in use is named */
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "mem") == MP_OK);
    mp_status_tick(&F, 5000);
    MP_CHECK(slurp("mp_status.json") && strcmp(got, "{\"hb\":1,\"state\":\"idle\",\"role\":\"off\",\"peers\":0,\"detail\":null,\"chan\":\"mem\"}") == 0);
    MP_CHECK(mp_status_set(&F, "listening", "host", 0, NULL) == MP_OK);
    mp_status_tick(&F, 5000 + MP_STATUS_EVERY_MS - 1);
    MP_CHECK(slurp("mp_status.json") && t_strstr(got, "\"hb\":1,") && t_strstr(got, "idle"));
    mp_status_tick(&F, 5000 + MP_STATUS_EVERY_MS);
    MP_CHECK(slurp("mp_status.json") && strcmp(got, "{\"hb\":2,\"state\":\"listening\",\"role\":\"host\",\"peers\":0,\"detail\":null,\"chan\":\"mem\"}") == 0);

    /* only fixed keys get into the file */
    MP_CHECK(mp_status_set(&F, "a\"b", "host", 0, NULL) == MP_E_ARG && mp_status_set(&F, "Listening", "host", 0, NULL) == MP_E_ARG);
    MP_CHECK(mp_status_set(&F, "", "host", 0, NULL) == MP_E_ARG && mp_status_set(&F, NULL, "host", 0, NULL) == MP_E_ARG);
    MP_CHECK(mp_status_set(&F, "error", "host", 0, "0123456789012345678901234567890123456789012345678") == MP_E_ARG);
    MP_CHECK(mp_status_write(&F) == MP_OK && slurp("mp_status.json") && t_strstr(got, "\"hb\":3,\"state\":\"listening\""));
    MP_CHECK(mp_status_set(&F, "error", "host", 1, "relay_error") == MP_OK && mp_status_write(&F) == MP_OK);
    MP_CHECK(slurp("mp_status.json") && t_strstr(got, "\"peers\":1,\"detail\":\"relay_error\""));
    mp_status_remove(&F);
}

/* ---------- snapshot files ---------- */
static void test_snapshot(void)
{
    plat_fh fh;
    char buf[8];
    MP_CHECK(mp_files_init(&F, root, plat_wall_ms(), "file") == MP_OK);

    /* host: the request, and a ready file that answers it */
    MP_CHECK(put("mp_snap_ready", "") == MP_OK);   /* left by an earlier request */
    MP_CHECK(mp_snap_ask(&F) == MP_OK && !t_exists(path("mp_snap_ready")) && slurp("mp_snap_request") && strcmp(got, "{}") == 0);
    MP_CHECK(mp_snap_answered(&F) == 0);
    MP_CHECK(put("mp_snap_ready", "") == MP_OK);
    int64_t asked = F.asked_ns;
    F.asked_ns = INT64_MAX;   /* a ready file older than the request answers an earlier one: it is not this world */
    MP_CHECK(mp_snap_answered(&F) == 0 && t_exists(path("mp_snap_ready")));
    F.asked_ns = asked;
    MP_CHECK(mp_snap_answered(&F) == 1 && !t_exists(path("mp_snap_ready")));
    MP_CHECK(mp_snap_answered(&F) == 0);
    mp_snap_give_up(&F);
    MP_CHECK(!t_exists(path("mp_snap_request")));

    MP_CHECK(mp_snap_open(&F, MP_SNAP_WORLD, &fh) == MP_E_AGAIN && mp_snap_open(&F, 9, &fh) == MP_E_ARG);
    MP_CHECK(put(MP_SNAP_WORLD_NAME, "world") == MP_OK && mp_snap_open(&F, MP_SNAP_WORLD, &fh) == MP_OK);
    MP_CHECK(plat_fs_pread(&fh, 1, buf, 4) == MP_OK && memcmp(buf, "orld", 4) == 0);
    plat_fs_close(&fh);

    /* joiner: resync flag, parts, apply */
    MP_CHECK(mp_snap_resync_wanted(&F) == 0);
    MP_CHECK(put("mp_resync", "") == MP_OK && mp_snap_resync_wanted(&F) == 1 && !t_exists(path("mp_resync")) && mp_snap_resync_wanted(&F) == 0);

    MP_CHECK(put(MP_SNAP_TERRAIN_NAME ".part", "stale leftover") == MP_OK);
    MP_CHECK(mp_snap_part_open(&F, MP_SNAP_TERRAIN, &fh) == MP_OK);   /* fresh and empty, like FileMode.Create */
    uint64_t sz = 99;
    MP_CHECK(plat_fs_size(&fh, &sz) == MP_OK && sz == 0);
    MP_CHECK(plat_fs_pwrite(&fh, 0, "abc", 3) == MP_OK);
    MP_CHECK(!t_exists(path(MP_SNAP_TERRAIN_NAME)));   /* nothing in place before the commit */
    MP_CHECK(mp_snap_part_commit(&F, MP_SNAP_TERRAIN, &fh) == MP_OK && fh.h < 0);
    MP_CHECK(slurp(MP_SNAP_TERRAIN_NAME) && strcmp(got, "abc") == 0 && !t_exists(path(MP_SNAP_TERRAIN_NAME ".part")));

    MP_CHECK(mp_snap_part_open(&F, MP_SNAP_WORLD, &fh) == MP_OK && plat_fs_pwrite(&fh, 0, "new", 3) == MP_OK);
    MP_CHECK(mp_snap_part_commit(&F, MP_SNAP_WORLD, &fh) == MP_OK && slurp(MP_SNAP_WORLD_NAME) && strcmp(got, "new") == 0);   /* replaces */

    MP_CHECK(mp_snap_part_open(&F, MP_SNAP_WORLD, &fh) == MP_OK && plat_fs_pwrite(&fh, 0, "half", 4) == MP_OK);
    mp_snap_part_drop(&F, MP_SNAP_WORLD, &fh);
    MP_CHECK(fh.h < 0 && !t_exists(path(MP_SNAP_WORLD_NAME ".part")) && slurp(MP_SNAP_WORLD_NAME) && strcmp(got, "new") == 0);
    MP_CHECK(mp_snap_part_open(&F, 0, &fh) == MP_E_ARG && mp_snap_part_commit(&F, 9, &fh) == MP_E_ARG);

    MP_CHECK(mp_snap_apply(&F) == MP_OK && slurp("mp_apply_world") && got[0] == 0);

    char p[PLAT_PATH_MAX];
    MP_CHECK(mp_files_path(&F, "out.json", ".tmp", p) == MP_OK && t_strstr(p, "/out.json.tmp"));
    static char longname[PLAT_PATH_MAX];
    memset(longname, 'n', sizeof longname - 1);
    MP_CHECK(mp_files_path(&F, longname, "", p) == MP_E_LIMIT);
}

int main(void)
{
    MP_CHECK(t_tmpdir(root, sizeof root) == 0);
    test_out_file();
    test_remote();
    test_status();
    test_snapshot();
    MP_CHECK(plat_fs_remove_tree(root) == MP_OK);
    return mp_test_done("test_files");
}
