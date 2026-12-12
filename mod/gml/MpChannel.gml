// The channel between the mod and the net part (S16b; format native/net/chan.h, slot native/common/channel.h). The memory channel
// is the default: a "mp|io|<message>" achievement name goes to the loader's channel core, and the environment variable MOMI_MP_IN
// holds what came back (SEP proto|seq|drop|count, then count times SEP message; SEP is its first character). The files (out.json,
// remote.json, mp_control.json) are the fallback of the betas: when the self-test fails at the start (no loader, no net part with
// the memory channel), when the memory channel breaks while the game runs, or when the config key chan_file forces them. The net
// part follows whichever the mod speaks (native/net/chan_dual.h). Every change is logged; mp_status.json "chan" says the one in use.
// The one place that picks: mp_chan_mode. Every write and read of the three files is in the mp_chan_file_* functions below.
// Removal in 1.0.0 (files gone): mp_chan_file_*, mp_chan_fall, the mode "test"/"file" in mp_chan_mode and the config key chan_file.

#macro MP_CHAN_ROOM          32660  // bytes of a piece after its header: Windows' 32 700 per message minus MP_CH_HDR_MAX 40
#macro MP_CHAN_WINDOW        4      // pieces of a long state without an ack (MP_CH_WINDOW)
#macro MP_CHAN_STALL_MS      2000   // a long state whose acks stop this long is given up (MP_CH_STALL_MS)
#macro MP_CHAN_STALLS        2      // given up this often in a row: the memory channel is broken
#macro MP_CHAN_STRIKES       3      // slots in a row that do not read back: the memory channel is broken
#macro MP_CHAN_TEST_MS       10000  // the self-test waits this long for the net part's mp_status.json at most
#macro MP_CHAN_TEST_EVERY_MS 500
#macro MP_CHAN_CTL_EVERY_MS  1000   // the control again (it has no ack and the core may drop it)
#macro MP_CHAN_DRAIN         8      // empty calls per pump at most while slots come back full
#macro MP_CHAN_PIECES_MAX    64     // pieces of one partner side at most (1 MiB in 32 700-byte messages is 33)
#macro MP_CHAN_BRIDGE_MS     2000   // after a fallback the last partner side stands this long while remote.json is not there yet

global.mp_chan = undefined;

function mp_chan_new(_now) {
    return { mode: "test", why: "", t0: _now, echo: "", echo_ok: false, echo_tried: false, test_at: 0,
             hb: -1, bridge_until: 0, seen_seq: -1, drop: -1, strikes: 0, stalls: 0, bad: 0, last_count: 0,
             out_seq: 0, out: undefined, pending: undefined,
             ctl: undefined, ctl_msg: "", ctl_at: 0,
             part: undefined, remote: undefined, acks: [] };
}

function mp_chan() {
    if (global.mp_chan == undefined) { global.mp_chan = mp_chan_new(current_time()); }
    return global.mp_chan;
}

function mp_chan_note(_text, _warn = false) {
    show_debug_message("[MT] " + _text);
    if (_warn) { mmapi_log_warn(MT_MOD, _text); } else { mmapi_log_info(MT_MOD, _text); }
    mmapi_log_flush(MT_MOD); // the switch shows in the log at once, not at the next flush of someone else
}

function mp_chan_forced_file() {
    var _cfg = __mt_runtime()[$ "config"];
    return is_struct(_cfg) && _cfg[$ "chan_file"] == true;
}

// 1: the net part runs in this game and has the memory channel ("mem":true); 0: it runs without; -1: not known yet (no status,
// the old relay's, or one whose heartbeat has not moved since the last look: a file left by an earlier run).
function mp_chan_net_mem(_c) {
    var _st = try_read_json_file(mp_dir() + "/mp_status.json", undefined, false);
    if (!is_struct(_st) || _st[$ "host"] != "inproc" || !mt_is_number(_st[$ "hb"])) { return -1; }
    var _was = _c.hb;
    _c.hb = _st.hb;
    if (_was < 0 || _st.hb == _was) { return -1; }
    return (_st[$ "mem"] == true) ? 1 : 0;
}

// "mem" or "file". While the self-test waits for the net part (up to MP_CHAN_TEST_MS) the answer is "file" without deciding; the net
// part follows either way. _force: look now instead of waiting for the next MP_CHAN_TEST_EVERY_MS.
function mp_chan_mode(_force) {
    var _c = mp_chan();
    if (_c.mode != "test") { return _c.mode; }
    if (mp_chan_forced_file()) { mp_chan_pick(_c, "file", "forced by config chan_file"); return _c.mode; }
    var _now = current_time();
    if (_force || _now >= _c.test_at) {
        _c.test_at = _now + MP_CHAN_TEST_EVERY_MS;
        if (!_c.echo_tried) { // once: the first mp| call starts the loader's channel, an echo comes back in the same call or never
            _c.echo_tried = true;
            _c.echo = "mt" + string(_now);
            mp_chan_io(_c, "!echo " + _c.echo);
        }
        if (!_c.echo_ok) { mp_chan_pick(_c, "file", "no memory channel in this game (no loader)"); return _c.mode; }
        var _net = mp_chan_net_mem(_c);
        if (_net == 1) { mp_chan_pick(_c, "mem", ""); return _c.mode; }
        if (_net == 0) { mp_chan_pick(_c, "file", "the net part has no memory channel"); return _c.mode; }
    }
    if (_now - _c.t0 >= MP_CHAN_TEST_MS) { mp_chan_pick(_c, "file", "no net part in this game answered"); return _c.mode; }
    return "file";
}

function mp_chan_pick(_c, _mode, _why) {
    _c.mode = _mode;
    _c.why = _why;
    if (_mode == "mem") {
        mp_chan_note("channel: memory");
        mp_chan_file_clean(); // what the wait wrote must not lie there (the net part takes a control from either)
        if (_c.ctl != undefined) { mp_chan_ctl_msg(_c); }
        return;
    }
    mp_chan_note("channel: files (" + _why + ")", _why != "forced by config chan_file");
}

// The memory channel broke while the game runs: the files from now on, the game goes on. Our state is due at once, the control
// goes into its file again (same seq: the net part does not act twice), the partner's side comes from remote.json.
function mp_chan_fall(_c, _why) {
    if (_c.mode != "mem") { return; }
    mp_chan_pick(_c, "file", _why);
    _c.out = undefined;
    _c.pending = undefined;
    _c.part = undefined;
    _c.acks = [];
    __mt_runtime().out_sig = undefined;
    mp_chan_file_forget(); // a remote.json of an earlier run is not the partner; the net part writes a fresh one when it follows
    _c.bridge_until = current_time() + MP_CHAN_BRIDGE_MS;
    if (_c.ctl != undefined) { mp_chan_file_put_control(_c.ctl); }
}

function mp_chan_strike(_c, _why) {
    _c.bad += 1;
    if (_c.mode != "mem") { return; }
    _c.strikes += 1;
    if (_c.strikes >= MP_CHAN_STRIKES) { mp_chan_fall(_c, _why); }
}

// One call into the channel core, then the slot it left.
function mp_chan_io(_c, _msg) {
    steam_unlock_achievement("mp|io|" + _msg);
    mp_chan_slot(_c, environment_get_variable("MOMI_MP_IN"), _msg != "");
}

function mp_chan_slot(_c, _s, _sent) {
    _c.last_count = 0;
    if (!is_string(_s) || string_length(_s) < 2) { mp_chan_strike(_c, "the memory channel slot is gone"); return; }
    var _parts = string_split(_s, string_char_at(_s, 1));
    var _h = array_length(_parts) >= 2 ? string_split(_parts[1], "|") : [];
    if (array_length(_h) != 4 || _h[0] != "2" || string_digits(_h[1]) != _h[1] || string_digits(_h[2]) != _h[2]
        || string_digits(_h[3]) != _h[3] || _h[1] == "" || _h[2] == "" || _h[3] == "" || array_length(_parts) != 2 + real(_h[3])) {
        mp_chan_strike(_c, "the memory channel slot does not read");
        return;
    }
    var _seq = real(_h[1]);
    if (_sent && _seq <= _c.seen_seq) { mp_chan_strike(_c, "the memory channel takes nothing"); return; }
    _c.strikes = 0;
    _c.seen_seq = max(_c.seen_seq, _seq);
    var _drop = real(_h[2]);
    if (_c.drop >= 0 && _drop > _c.drop) { _c.ctl_at = 0; } // something was dropped: the control goes again
    _c.drop = _drop;
    _c.last_count = array_length(_parts) - 2;
    for (var _i = 2; _i < array_length(_parts); _i++) { mp_chan_take(_c, _parts[_i]); }
}

// "<digits>" -> number, else -1 (the slot is the loader's, but a broken one must not throw in the frame).
function mp_chan_num(_t) {
    return (_t != "" && string_digits(_t) == _t && string_length(_t) <= 10) ? real(_t) : -1;
}

// One message from the net part: an ack of our long state, a piece of the partner's side, or our self-test echo.
function mp_chan_take(_c, _m) {
    if (_c.echo != "" && _m == _c.echo) { _c.echo_ok = true; return; }
    var _k = string_char_at(_m, 1);
    if (_k == "a") {
        var _d = string_split(string_delete(_m, 1, 1), ".");
        var _o = _c.out;
        if (array_length(_d) != 2 || _o == undefined) { return; }
        var _aseq = mp_chan_num(_d[0]), _ai = mp_chan_num(_d[1]);
        if (_aseq == _o.seq && _ai >= _o.acked && _ai < _o.next) { _o.acked = _ai + 1; _o.at = current_time(); }
        return;
    }
    var _bar = string_pos("|", _m);
    if (_k != "r" || _bar == 0) { _c.bad += 1; return; }
    var _a = string_split(string_copy(_m, 2, _bar - 2), ".");
    var _b = array_length(_a) == 2 ? string_split(_a[1], "/") : [];
    if (array_length(_b) != 2) { _c.bad += 1; return; }
    var _seq = mp_chan_num(_a[0]), _i = mp_chan_num(_b[0]), _n = mp_chan_num(_b[1]);
    if (_seq < 0 || _i < 0 || _n < 1 || _i >= _n || _n > MP_CHAN_PIECES_MAX) { _c.part = undefined; _c.bad += 1; return; }
    var _bytes = string_copy(_m, _bar + 1, string_length(_m) - _bar);
    if (_n == 1) { _c.part = undefined; _c.remote = (_bytes == "") ? undefined : _bytes; return; } // no bytes: no partner any more
    if (_i == 0) { _c.part = { seq: _seq, n: _n, next: 0, text: "" }; }
    var _p = _c.part;
    if (_p == undefined || _p.seq != _seq || _p.n != _n || _p.next != _i) { _c.part = undefined; _c.bad += 1; return; }
    _p.text += _bytes;
    _p.next += 1;
    array_push(_c.acks, "a" + string(_seq) + "." + string(_i)); // every piece of a long message is acked
    if (_p.next == _n) { _c.remote = _p.text; _c.part = undefined; }
}

function mp_chan_ctl_msg(_c) {
    _c.ctl_msg = "c" + string(_c.ctl[$ "seq"] ?? 0) + ".0/1|" + json_stringify(_c.ctl);
    _c.ctl_at = 0;
}

// Every frame (MpBoot.gml, MpTitle.gml) and before each read: empties the slot, sends the control when it is due, acks the
// partner's pieces and feeds our long state. Nothing in the files mode.
function mp_chan_pump() {
    var _c = mp_chan();
    if (mp_chan_mode(false) != "mem") { return; }
    var _now = current_time();
    if (_c.ctl_msg != "" && _now >= _c.ctl_at) { _c.ctl_at = _now + MP_CHAN_CTL_EVERY_MS; mp_chan_io(_c, _c.ctl_msg); }
    else { mp_chan_io(_c, ""); }
    var _k = 0;
    while (_c.mode == "mem" && _c.last_count > 0 && _k < MP_CHAN_DRAIN) { mp_chan_io(_c, ""); _k += 1; }
    while (_c.mode == "mem" && array_length(_c.acks) > 0) {
        var _ack = _c.acks[0];
        array_delete(_c.acks, 0, 1);
        mp_chan_io(_c, _ack);
    }
    if (_c.mode == "mem") { mp_chan_feed(_c, _now); }
}

// Our long state: pieces up to the window, give it up when the acks stop, then the newest one waiting.
function mp_chan_feed(_c, _now) {
    var _o = _c.out;
    if (_o != undefined && _o.acked >= _o.n) { _c.out = undefined; _c.stalls = 0; _o = undefined; }
    if (_o != undefined && _now - _o.at >= MP_CHAN_STALL_MS) {
        _c.out = undefined;
        _c.stalls += 1;
        mp_chan_note("channel: a long state got no answer from the net part (" + string(_c.stalls) + ")");
        if (_c.stalls >= MP_CHAN_STALLS) { mp_chan_fall(_c, "the net part stopped answering long states"); return; }
        _o = undefined;
    }
    if (_o == undefined) {
        if (_c.pending == undefined) { return; }
        var _p = _c.pending;
        _c.pending = undefined;
        mp_chan_start(_c, _p, _now);
        return;
    }
    while (_c.mode == "mem" && _c.out == _o && _o.next < _o.n && _o.next - _o.acked < MP_CHAN_WINDOW) {
        var _piece = _o.parts[_o.next];
        _o.next += 1;
        mp_chan_io(_c, _piece);
    }
}

// Pieces of at most MP_CHAN_ROOM bytes, cut between characters.
function mp_chan_cut(_s) {
    var _out = [];
    var _len = string_length(_s);
    var _p = 1;
    while (_p <= _len) {
        var _k = min(MP_CHAN_ROOM, _len - _p + 1);
        var _piece = string_copy(_s, _p, _k);
        var _bl = string_byte_length(_piece);
        while (_bl > MP_CHAN_ROOM) {
            _k = max(1, floor(_k * MP_CHAN_ROOM / _bl) - 1);
            _piece = string_copy(_s, _p, _k);
            _bl = string_byte_length(_piece);
        }
        array_push(_out, _piece);
        _p += _k;
    }
    return _out;
}

function mp_chan_start(_c, _json, _now) {
    _c.out_seq += 1;
    var _seq = string(_c.out_seq);
    if (string_byte_length(_json) <= MP_CHAN_ROOM) { mp_chan_io(_c, "s" + _seq + ".0/1|" + _json); return; }
    var _parts = mp_chan_cut(_json);
    var _n = array_length(_parts);
    for (var _i = 0; _i < _n; _i++) { _parts[_i] = "s" + _seq + "." + string(_i) + "/" + string(_n) + "|" + _parts[_i]; }
    _c.out = { seq: _c.out_seq, n: _n, parts: _parts, next: 0, acked: 0, at: _now };
    mp_chan_feed(_c, _now);
}

// ---- what the rest of the mod calls ----

// Our state (out.json): the newest wins.
function mp_chan_put_state(_json) {
    var _c = mp_chan();
    if (mp_chan_mode(true) == "mem") {
        if (_c.out != undefined) { _c.pending = _json; mp_chan_pump(); }
        else { mp_chan_start(_c, _json, current_time()); }
        if (_c.mode == "mem") { return; }
    }
    mp_chan_file_put_state(_json); // also the state whose sending found the memory channel broken
}

// No state of ours any more (leaving the title lobby): the file goes; the memory channel has nothing lying around.
function mp_chan_drop_state() {
    var _c = mp_chan();
    _c.pending = undefined;
    if (mp_chan_mode(false) != "mem") { mp_chan_file_drop_state(); }
}

// The control (mp_control.json). In memory it waits for a passed self-test and goes again about once a second (same seq).
function mp_chan_put_control(_ctrl) {
    var _c = mp_chan();
    _c.ctl = _ctrl;
    if (mp_chan_mode(false) != "mem") { mp_chan_file_put_control(_ctrl); return; }
    mp_chan_ctl_msg(_c);
    mp_chan_pump();
}

// The partner's side as text (remote.json), undefined for no partner. A file caught mid-read throws, as read_text_file does.
function mp_chan_remote() {
    var _c = mp_chan();
    if (mp_chan_mode(true) == "mem") {
        mp_chan_pump();
        if (_c.mode == "mem") { return _c.remote; }
    }
    var _t = mp_chan_file_remote();
    if (_t == undefined && current_time() < _c.bridge_until) { return _c.remote; } // just fell back: the net part writes it in a moment
    _c.bridge_until = 0;
    return _t;
}

// The partner's side seen so far does not count (a new lobby): the next one the net part sends does.
function mp_chan_remote_forget() {
    var _c = mp_chan();
    _c.remote = undefined;
    _c.part = undefined;
    if (mp_chan_mode(false) != "mem") { mp_chan_file_forget(); }
}

// ---- the file fallback (betas only; goes in 1.0.0) ----
function mp_chan_file_put_state(_json) { save_text_file(mp_dir() + "/out.json", _json); }
function mp_chan_file_drop_state() { var _f = mp_dir() + "/out.json"; if (file_exists(_f)) { file_delete(_f); } }
function mp_chan_file_put_control(_ctrl) { save_json_file(mp_dir() + "/mp_control.json", _ctrl); }
function mp_chan_file_remote() { var _f = mp_dir() + "/remote.json"; return file_exists(_f) ? read_text_file(_f) : undefined; }
function mp_chan_file_clean() { mp_chan_file_drop_state(); var _f = mp_dir() + "/mp_control.json"; if (file_exists(_f)) { file_delete(_f); } }
function mp_chan_file_forget() { var _f = mp_dir() + "/remote.json"; if (file_exists(_f)) { file_delete(_f); } }
