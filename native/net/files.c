/* See files.h. */
#include "files.h"
#include "codec.h"
#include "mp_err.h"
#include <stdio.h>
#include <string.h>

/* A fixed key: 1 to MP_STATUS_TEXT_MAX - 1 lower-case letters, digits or '_'. Nothing else gets into mp_status.json, so the
 * text needs no escaping. */
static int key_ok(const char *s)
{
    size_t n = 0;
    if (!s)
        return 0;
    for (; n < MP_STATUS_TEXT_MAX && s[n]; n++)
        if (!((s[n] >= 'a' && s[n] <= 'z') || (s[n] >= '0' && s[n] <= '9') || s[n] == '_'))
            return 0;
    return n > 0 && n < MP_STATUS_TEXT_MAX;
}

static void set_key(char *dst, const char *key) { memcpy(dst, key, strlen(key) + 1); }   /* key_ok said it fits */

int mp_files_path(const mp_files *f, const char *name, const char *suffix, char *out)
{
    if (!f || !name || !suffix || !out)
        return MP_E_ARG;
    size_t d = strlen(f->dir), n = strlen(name), x = strlen(suffix);
    if (d + 1 + n + x + 1 > PLAT_PATH_MAX)
        return MP_E_LIMIT;
    memcpy(out, f->dir, d);
    out[d] = '/';
    memcpy(out + d + 1, name, n);
    memcpy(out + d + 1 + n, suffix, x + 1);
    return MP_OK;
}

static void remove_named(const mp_files *f, const char *name, const char *suffix);

int mp_files_init(mp_files *f, const char *dir, uint64_t start_wall_ms, const char *chan)
{
    if (!f || !dir || !dir[0] || !key_ok(chan))
        return MP_E_ARG;
    size_t n = 0;
    while (n <= MP_FILES_DIR_MAX && dir[n])
        n++;
    if (n > MP_FILES_DIR_MAX)
        return MP_E_LIMIT;
    memset(f, 0, sizeof *f);
    memcpy(f->dir, dir, n);
    f->stale_before_ns = ((int64_t)start_wall_ms - (int64_t)MP_FILES_STALE_MS) * 1000000;
    set_key(f->state, "idle");
    set_key(f->role, "off");
    set_key(f->chan, chan);
    (void)plat_dir_remove_tmp(f->dir);   /* no folder yet is no error: the mod makes it */
    remove_named(f, "mp_snap_request", "");   /* a request or answer of an earlier run: no world for a partner who is not here */
    remove_named(f, "mp_snap_ready", "");
    return MP_OK;
}

/* ---- mp_status.json ---- */

int mp_status_set(mp_files *f, const char *state, const char *role, uint32_t peers, const char *detail)
{
    if (!f || !key_ok(state) || !key_ok(role) || (detail && !key_ok(detail)))
        return MP_E_ARG;
    set_key(f->state, state);
    set_key(f->role, role);
    f->peers = peers;
    f->detail[0] = 0;
    if (detail)
        set_key(f->detail, detail);
    return MP_OK;
}

int mp_status_inproc(mp_files *f, const char *version)
{
    size_t n = 0;
    if (!f || !version)
        return MP_E_ARG;
    for (; n < MP_STATUS_TEXT_MAX && version[n]; n++) {
        char c = version[n];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '+' || c == '-'))
            return MP_E_ARG;
    }
    if (n == 0 || n >= MP_STATUS_TEXT_MAX)
        return MP_E_ARG;
    memcpy(f->version, version, n + 1);
    return MP_OK;
}

int mp_status_reason(mp_files *f, const char *reason)
{
    if (!f || (reason && !key_ok(reason)))
        return MP_E_ARG;
    f->reason[0] = 0;
    if (reason)
        set_key(f->reason, reason);
    return MP_OK;
}

int mp_status_peer_key(mp_files *f, const char *key)
{
    if (!f)
        return MP_E_ARG;
    size_t n = key ? strlen(key) : 0, want = n && key[0] == 'c' ? 2u + MP_FIGURE_ID_HEX : 2u + 32u;
    int bad = n && (n != want || (key[0] != 'c' && key[0] != 's') || key[1] != ':');
    for (size_t i = 2; i < n && !bad; i++)
        bad = !((key[i] >= '0' && key[i] <= '9') || (key[i] >= 'a' && key[i] <= 'f'));
    if (bad) {
        f->peer_key[0] = 0;   /* never keep advertising an earlier partner's key */
        return MP_E_ARG;
    }
    memcpy(f->peer_key, n ? key : "", n + 1);
    return MP_OK;
}

int mp_status_write(mp_files *f)
{
    char path[PLAT_PATH_MAX], text[8 * MP_STATUS_TEXT_MAX + 160 + MP_FIGURE_KEY_MAX + 16], inproc[3 * MP_STATUS_TEXT_MAX + 64];
    if (!f)
        return MP_E_ARG;
    f->hb++;
    inproc[0] = 0;
    if (f->version[0] && snprintf(inproc, sizeof inproc, ",\"host\":\"inproc\",\"version\":\"%s\",\"reason\":%s%s%s", f->version,
                                  f->reason[0] ? "\"" : "", f->reason[0] ? f->reason : "null", f->reason[0] ? "\"" : "") < 0)
        return MP_E_LIMIT;
    int n = snprintf(text, sizeof text, "{\"hb\":%u,\"state\":\"%s\",\"role\":\"%s\",\"peers\":%u,\"detail\":%s%s%s,\"chan\":\"%s\"%s%s%s%s%s}",
                     (unsigned)f->hb, f->state, f->role, (unsigned)f->peers, f->detail[0] ? "\"" : "", f->detail[0] ? f->detail : "null",
                     f->detail[0] ? "\"" : "", f->chan, f->mem ? ",\"mem\":true" : "", inproc,
                     f->peer_key[0] ? ",\"peer_key\":\"" : "", f->peer_key, f->peer_key[0] ? "\"" : "");
    if (n < 0 || (size_t)n >= sizeof text)
        return MP_E_LIMIT;
    int r = mp_files_path(f, "mp_status.json", "", path);
    return r != MP_OK ? r : plat_file_write_atomic(path, text, (size_t)n, 0);
}

void mp_status_tick(mp_files *f, uint64_t now_ms)
{
    if (!f || (f->status_written && now_ms - f->status_at_ms < MP_STATUS_EVERY_MS))
        return;
    f->status_written = 1;
    f->status_at_ms = now_ms;
    (void)mp_status_write(f);   /* like the relay: a write that fails is tried again with the next heartbeat */
}

static void remove_named(const mp_files *f, const char *name, const char *suffix)
{
    char path[PLAT_PATH_MAX];
    if (mp_files_path(f, name, suffix, path) == MP_OK)
        (void)plat_file_remove(path);
}

void mp_status_remove(mp_files *f) { remove_named(f, "mp_status.json", ""); }

/* ---- snapshot files ---- */

static const char *snap_name(uint8_t file_id)
{
    return file_id == MP_SNAP_WORLD ? MP_SNAP_WORLD_NAME : file_id == MP_SNAP_TERRAIN ? MP_SNAP_TERRAIN_NAME
         : file_id == MP_SNAP_ART ? MP_SNAP_ART_NAME : NULL;
}

/* where a received file goes: the pictures set apart from the own pack of the same name (AP-38) */
static const char *rx_name(uint8_t file_id) { return file_id == MP_SNAP_ART ? MP_SNAP_ART_RX_NAME : snap_name(file_id); }

int mp_art_rx_note(mp_files *f, const char *hex)
{
    char path[PLAT_PATH_MAX];
    int r = mp_files_path(f, "art_rx.sha", "", path);
    return r != MP_OK ? r : plat_file_write_atomic(path, hex, strlen(hex), 0);
}

void mp_art_sent(mp_files *f) { remove_named(f, "mp_art_send", ""); }

int mp_art_wanted(const mp_files *f)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    return f && mp_files_path(f, "mp_art_send", "", path) == MP_OK && plat_file_stamp(path, &st) == MP_OK;
}

int mp_snap_ask(mp_files *f)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    int r = mp_files_path(f, "mp_snap_request", "", path);
    if (r != MP_OK)
        return r;
    remove_named(f, "mp_snap_ready", "");
    if ((r = plat_file_write_atomic(path, "{}", 2, 0)) != MP_OK)
        return r;
    if (plat_file_stamp(path, &st) != MP_OK)
        return MP_E_IO;
    f->asked_ns = st.mtime_ns;
    return MP_OK;
}

int mp_snap_answered(mp_files *f)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    /* a ready file older than the request answers an earlier one the game finished late; it is not this world */
    if (mp_files_path(f, "mp_snap_ready", "", path) != MP_OK || plat_file_stamp(path, &st) != MP_OK || st.mtime_ns < f->asked_ns)
        return 0;
    (void)plat_file_remove(path);
    return 1;
}

void mp_snap_give_up(mp_files *f) { remove_named(f, "mp_snap_request", ""); }

int mp_snap_untaken(const mp_files *f)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    return f && mp_files_path(f, "mp_snap_request", "", path) == MP_OK && plat_file_stamp(path, &st) == MP_OK;
}

int mp_snap_resync_wanted(mp_files *f)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    if (mp_files_path(f, "mp_resync", "", path) != MP_OK || plat_file_stamp(path, &st) != MP_OK)
        return 0;
    (void)plat_file_remove(path);
    return 1;
}

int mp_snap_apply(mp_files *f)
{
    char path[PLAT_PATH_MAX];
    int r = mp_files_path(f, "mp_apply_world", "", path);
    return r != MP_OK ? r : plat_file_write_atomic(path, "", 0, 0);
}

/* Path of a snapshot file (suffix "" or ".part"); MP_E_ARG for an id that is not a snapshot file. */
static int snap_path(const mp_files *f, uint8_t file_id, const char *suffix, char *path)
{
    return f && snap_name(file_id) ? mp_files_path(f, snap_name(file_id), suffix, path) : MP_E_ARG;
}
static int rx_path(const mp_files *f, uint8_t file_id, const char *suffix, char *path)
{
    return f && rx_name(file_id) ? mp_files_path(f, rx_name(file_id), suffix, path) : MP_E_ARG;
}

int mp_snap_open(const mp_files *f, uint8_t file_id, plat_fh *fh)
{
    char path[PLAT_PATH_MAX];
    if (!fh)
        return MP_E_ARG;
    fh->h = -1;
    int r = snap_path(f, file_id, "", path);
    return r != MP_OK ? r : plat_fs_open(fh, path, PLAT_FS_READ);
}

int mp_snap_part_open(const mp_files *f, uint8_t file_id, plat_fh *fh)
{
    char path[PLAT_PATH_MAX];
    if (!fh)
        return MP_E_ARG;
    fh->h = -1;
    int r = rx_path(f, file_id, ".part", path);
    if (r != MP_OK)
        return r;
    (void)plat_file_remove(path);   /* a leftover goes (FileMode.Create); PLAT_FS_NEW then follows no link */
    return plat_fs_open(fh, path, PLAT_FS_NEW);
}

int mp_snap_part_commit(const mp_files *f, uint8_t file_id, plat_fh *fh)
{
    char part[PLAT_PATH_MAX], path[PLAT_PATH_MAX];
    if (!fh)
        return MP_E_ARG;
    plat_fs_close(fh);
    int r = rx_path(f, file_id, ".part", part);
    if (r != MP_OK)
        return r;
    if ((r = rx_path(f, file_id, "", path)) == MP_OK)
        r = plat_fs_rename(part, path, 0);
    if (r != MP_OK)
        (void)plat_file_remove(part);   /* counted as complete only once it is in place */
    return r;
}

void mp_snap_part_drop(const mp_files *f, uint8_t file_id, plat_fh *fh)
{
    char part[PLAT_PATH_MAX];
    if (!fh)
        return;
    plat_fs_close(fh);
    if (rx_path(f, file_id, ".part", part) == MP_OK)
        (void)plat_file_remove(part);
}

/* ---- the file channel ---- */

static const char *const in_name[MP_CH_KINDS] = { "out.json", "mp_control.json" };

static void look_at(mp_file_ch *s, int kind)
{
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    if (mp_files_path(s->f, in_name[kind], "", path) != MP_OK || plat_file_stamp(path, &st) != MP_OK)
        return;
    if (s->in[kind].seen && st.mtime_ns == s->in[kind].stamp.mtime_ns && st.size == s->in[kind].stamp.size && st.id == s->in[kind].stamp.id)
        return;
    /* out.json last written before the net part started is a leftover of an earlier session (ReadCurrentTextSharedAsync);
     * the control file is not: quitting to the desktop leaves the role behind on purpose */
    if (kind == MP_CH_STATE && st.mtime_ns < s->f->stale_before_ns)
        return;
    s->in[kind].ready = 0;   /* the buffer is about to change */
    long n = kind == MP_CH_STATE ? plat_file_read(path, s->state, sizeof s->state) : plat_file_read(path, s->ctl, sizeof s->ctl);
    if (n == MP_E_LIMIT)
        s->bad++;
    else if (n < 0)
        return;   /* gone again or busy: the next look tries again */
    s->in[kind].stamp = st;   /* taken before the read: a write during it shows as a new stamp next time */
    s->in[kind].seen = 1;
    if (n > 0) {              /* an empty file is GML between truncating and writing */
        s->in[kind].len = (uint32_t)n;
        s->in[kind].ready = 1;
    }
}

static void file_tick(mp_ch *c, uint64_t now_ms)
{
    mp_file_ch *s = c->state;
    if (s->looked && now_ms - s->looked_ms < MP_FILES_POLL_MS)
        return;
    s->looked = 1;
    s->looked_ms = now_ms;
    look_at(s, MP_CH_STATE);
    look_at(s, MP_CH_CONTROL);
}

static long file_recv(mp_ch *c, int kind, const uint8_t **msg)
{
    mp_file_ch *s = c->state;
    if (!msg || (kind != MP_CH_STATE && kind != MP_CH_CONTROL))
        return MP_E_ARG;
    if (!s->in[kind].ready)
        return 0;
    s->in[kind].ready = 0;
    *msg = kind == MP_CH_STATE ? s->state : s->ctl;
    return (long)s->in[kind].len;
}

static int file_send(mp_ch *c, const uint8_t *json, uint32_t len)
{
    mp_file_ch *s = c->state;
    char path[PLAT_PATH_MAX];
    plat_stamp st;
    if (!json)
        return MP_E_ARG;
    if (len > MP_MAX_JSON_BYTES)
        return MP_E_LIMIT;
    int r = mp_files_path(s->f, "remote.json", "", path);
    if (r != MP_OK)
        return r;
    /* remote.json holds only the partner: while it is there with this text it is not written again (it was rewritten 20
     * times a second); a missing file is written again even though the text is the same */
    if (s->remote_known && len == s->remote_len && memcmp(json, s->remote, len) == 0 && plat_file_stamp(path, &st) == MP_OK)
        return MP_OK;
    s->remote_known = 0;
    if ((r = plat_file_write_atomic(path, json, len, 0)) != MP_OK)
        return r;
    memcpy(s->remote, json, len);
    s->remote_len = len;
    s->remote_known = 1;
    return MP_OK;
}

static void file_clear(mp_ch *c)
{
    mp_file_ch *s = c->state;
    s->remote_known = 0;
    remove_named(s->f, "remote.json", "");
}

static const mp_ch_ops file_ops = { file_tick, file_recv, file_send, file_clear };

int mp_file_ch_init(mp_file_ch *s, mp_ch *out, mp_files *f)
{
    if (!s || !out || !f)
        return MP_E_ARG;
    memset(s, 0, sizeof *s);
    s->f = f;
    out->ops = &file_ops;
    out->state = s;
    out->name = "file";
    return MP_OK;
}
