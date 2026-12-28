// Steam invites: the host picks a Steam friend from a list, the guest gets a "Join {name}'s farm?" window.
// The relay does the Steam work (relay/MistriaTogether.Relay/Steam/SteamInvite*.cs); this file only reads and writes small files in mp_dir():
//   steam_friends.json     relay -> game   {rev, friends: [{name, online, playing}]}
//   steam_invite_req.json  game -> relay   {rev, index, seq}   a row of that list; no SteamID ever passes through GML
//   steam_invite_ack.json  relay -> game   {seq, ok, name, why}
//   steam_invite.json      relay -> game   {seq, from, token, click}  an invitation (click: her own Join in Steam, not a launch link) for this player (the token itself stays in the relay)
//   mp_alive               game -> relay   only its file time counts: role off with the Steam box ticked, so the relay may wait for invites
#macro MP_INVITE_MAX_LIST   10     // rows in the list (the file holds up to 30; two columns of five fit the popup)
#macro MP_INVITE_NAME_CHARS 16
#macro MP_INVITE_ACK_MS     5000   // how long the host waits for the relay's answer
#macro MP_INVITE_POLL_MS    1000   // role off: how often steam_invite.json is looked at
#macro MP_INVITE_ALIVE_MS   10000  // role off: how often mp_alive is written (the relay counts a file younger than 30 s)
#macro MP_INVITE_ARM_MS     1000   // "Join" stays locked until the game window had focus this long
#macro MP_INVITE_GAP_MS     250    // a longer gap between two frames counts as lost focus

function mp_invite_name(_name) {
    return string_copy(string(_name), 1, MP_INVITE_NAME_CHARS);
}

// ---------------------------------------------------------------- host: "Invite a Steam friend"

// A toast in the world; on the title (no toast menu there, Game.gml spawns it) a line on the host's waiting page (MpTitle.gml mt_title_wait_tick).
function mp_invite_note(_key, _args) {
    if (ANCHOR.get_menu(Menu.InfoToasts) != undefined) { mp_mar_toast(_key, _args); return; }
    __mt_runtime().inv_note = mt_tr(_key, _args);
}

// The row's label of the list's value: the popup passes the row number (as text) back to us.
function mp_invite_label(_v) {
    var _e = __mt_runtime()[$ "inv_rows"][$ _v];
    return is_struct(_e) ? _e.label : "";
}

function mp_invite_open() {
    var _rt = __mt_runtime();
    var _f    = try_read_json_file(mp_dir() + "/steam_friends.json", undefined, false);
    var _list = is_struct(_f) ? _f[$ "friends"] : undefined;
    var _rows = {};
    var _ids  = [];
    if (is_array(_list) && mt_is_number(_f[$ "rev"])) {
        for (var _i = 0; _i < array_length(_list) && array_length(_ids) < MP_INVITE_MAX_LIST; _i++) {
            var _e = _list[_i];
            if (!is_struct(_e) || !is_string(_e[$ "name"])) { continue; }
            var _name = mp_invite_name(_e.name);
            _rows[$ string(_i)] = { name: _name, label: (_e[$ "playing"] == true) ? mt_tr("invite_in_game", [_name]) : _name };
            array_push(_ids, string(_i));
        }
    }
    // No file: the relay has not reached Steam (it writes the list, even an empty one, as soon as Steam is up).
    if (!is_struct(_f)) { mp_invite_note("invite_no_steam", []); return; }
    if (array_length(_ids) == 0) { mp_invite_note("invite_none", []); return; }
    _rt.inv_rows = _rows;
    _rt.inv_rev  = _f.rev;
    create_options_popup(
        ANCHOR.wrap_for_local(mt_str("popup_invite")),
        ListFromArray(_ids),
        mp_invite_label,
        mp_invite_pick,
        (_rt[$ "menu"] == undefined) ? undefined : _rt.menu.new_pilot(), // title: no Settings menu, the popup makes its own
        2);
}

function mp_invite_pick(_v) {
    var _rt = __mt_runtime();
    var _e  = _rt[$ "inv_rows"][$ _v];
    if (!is_struct(_e)) { return; }
    var _seq = max(floor(current_time()), (_rt[$ "inv_seq"] ?? 0) + 1); // never repeats, also after a restart of the game
    _rt.inv_seq  = _seq;
    _rt.inv_note = undefined;
    _rt.inv_wait = { seq: _seq, until: current_time() + MP_INVITE_ACK_MS, name: _e.name };
    save_json_file(mp_dir() + "/steam_invite_req.json", { rev: _rt.inv_rev, index: real(_v), seq: _seq });
}

// Every 30 frames while a role is on (mp_presence_poll), and on the host's waiting page of the title (mt_title_wait_tick): the relay's answer to the last invitation, or silence after five seconds.
function mp_invite_ack_tick() {
    var _rt = __mt_runtime();
    var _w  = _rt[$ "inv_wait"];
    if (_w == undefined) { return; }
    var _a = try_read_json_file(mp_dir() + "/steam_invite_ack.json", undefined, false);
    if (is_struct(_a) && _a[$ "seq"] == _w.seq) {
        _rt.inv_wait = undefined;
        mp_invite_note((_a[$ "ok"] == true) ? "invite_sent" : ((_a[$ "why"] == "stale") ? "invite_stale" : "invite_failed"), [_w.name]);
    } else if (current_time() >= _w.until) {
        _rt.inv_wait = undefined;
        mp_invite_note("invite_failed", [_w.name]);
    }
}

// Every MP_INVITE_ALIVE_MS: the relay keeps Steam only while this file (or out.json) is fresh. Role off: only with the Steam box
// ticked. Role host or client: every frame (MpBoot.gml), so Steam stays up on the title screen too, where out.json is not written.
function mp_alive_tick() {
    var _rt = __mt_runtime();
    var _now = current_time();
    if (_now < (_rt[$ "inv_alive_at"] ?? 0)) { return; }
    _rt.inv_alive_at = _now + MP_INVITE_ALIVE_MS;
    save_json_file(mp_dir() + "/mp_alive", { t: _now });
}

// ---------------------------------------------------------------- guest: waiting for an invitation (role off)

// Every frame while the role is off: in the world (mp_presence_off) and on the title outside the Co-op flow (MpTitle.gml mt_title_tick, _title).
// Nothing happens unless the Steam box is ticked. Lab 12.12.2026 (beta 1): the window came only on her own farm, never on the title.
function mp_invite_off_tick(_title = false) {
    var _rt = __mt_runtime();
    _rt.inv_wait = undefined;
    mp_invite_arm_tick(_rt);
    if (!mt_steam_enabled()) { return; }
    mp_alive_tick();
    var _now = current_time();
    if (_now < (_rt[$ "inv_poll_at"] ?? 0)) { return; }
    _rt.inv_poll_at = _now + MP_INVITE_POLL_MS;
    if (_title ? ANCHOR.popup_is_open() : (!instance_exists(obj_ari) || mp_presence_blocked())) { return; }
    var _f = try_read_json_file(mp_dir() + "/steam_invite.json", undefined, false);
    if (!is_struct(_f) || !mt_is_number(_f[$ "seq"]) || !is_string(_f[$ "from"]) || _f.seq == (_rt[$ "inv_seen"] ?? -1)) { return; }
    _rt.inv_seen = _f.seq; // once per invitation, whatever she answers
    var _from = mp_invite_name(_f.from);
    // Without a token in the invitation (a click on "Join Game") the invite code is still needed.
    var _need_code = (_f[$ "token"] != true && string(_rt[$ "join_code"] ?? "") == "");
    var _p = mp_presence_popup(
        mt_tr("join_invite_title", [_from]),
        _need_code ? mt_tr("join_invite_code", [_from]) : mt_tr("join_invite_body", [_from]),
        mt_str("join_invite_no"), mp_invite_decline, [_f.seq],
        mt_str("join_invite_yes"), _need_code ? mp_invite_ask_code : mp_invite_accept, [_f.seq]);
    // The game taps the right button on Interact (E / A) and on a click under the mouse (PopupMenu.gml create_button, Anchor.gml
    // take_tap): the popup pops up mid-play, so a press meant for the world, or the click that brings the window back from Steam,
    // would join. Join takes no key (the gamepad cursor starts on "Not now") and waits until she had a moment to read it;
    // "Not now", Esc and a click outside work at once.
    var _yes = _p.buttons.last();
    _yes.remove_glyph();
    _yes.lock();
    mp_popup_arm(_p, true);
    var _now = current_time();
    _rt.inv_arm = { p: _p, btn: _yes, at: _now + MP_INVITE_ARM_MS, seen: _now };
}

// Her title waiting page while she joins (role join): an invitation she accepted in Steam meanwhile ("Join" in the chat, overlay or
// friends list) is the farm she joins, no second question: she chose Join a farm and then Join in Steam (AP-43: it lay unread until
// she went back). Each one once; the net part shows it while she has no link yet (sess_steam.c mp_sess_join_invites_tick).
function mp_invite_join_tick() {
    var _rt = __mt_runtime();
    if (mt_role() != "join" || !mt_steam_enabled()) { return; }
    var _f = try_read_json_file(mp_dir() + "/steam_invite.json", undefined, false);
    if (!is_struct(_f) || !mt_is_number(_f[$ "seq"]) || !is_string(_f[$ "from"]) || _f.seq == (_rt[$ "inv_seen"] ?? -1) || _f.seq == _rt[$ "invite"]) { return; }
    // Only her own Join in Steam: a launch link from someone else must not swap the farm she chose (and skip her code).
    if (_f[$ "click"] != true) { return; }
    _rt.inv_seen = _f.seq;
    _rt.invite   = _f.seq;
    mt_write_control(); // the net part starts the join again with the invitation's key
}

// When Join may open: MP_INVITE_ARM_MS of window focus without a break (a frame without focus starts the count again).
function mp_invite_arm_at(_at, _now, _focused) {
    return _focused ? _at : max(_at, _now + MP_INVITE_ARM_MS);
}

// Every frame while the role is off: unlocks Join once it is due; a popup that closed is let go.
function mp_invite_arm_tick(_rt) {
    var _a = _rt[$ "inv_arm"];
    if (_a == undefined) { return; }
    var _now = current_time();
    // A long gap between frames (window minimised, engine stalled) counts as time without focus.
    _a.at = mp_invite_arm_at(_a.at, _now, window_has_focus() && _now - _a.seen < MP_INVITE_GAP_MS);
    _a.seen = _now;
    if (_a.btn.marked_for_death) { _rt.inv_arm = undefined; return; }
    // Closing, or a game popup on top: unlock() would make Join tappable underneath, so wait.
    if (_now < _a.at || !_a.p.canvas.is_unlocked()) { return; }
    _rt.inv_arm = undefined;
    _a.btn.unlock();
}

// "Join" without a code: the same code box as the Co-op menu, then the join (nothing happens when she cancels).
function mp_invite_ask_code(_seq) {
    mt_text_popup("popup_join_code", "", mp_invite_code_entered, [_seq]);
}

function mp_invite_code_entered(_text, _seq) {
    mt_apply_join_code(_text);
    if (string(__mt_runtime()[$ "join_code"] ?? "") == "") { return; }
    mp_invite_accept(_seq);
}

// Drops only the invitation she was asked about: a newer one may have replaced the file while the popup was open.
function mp_invite_decline(_seq) {
    var _f = try_read_json_file(mp_dir() + "/steam_invite.json", undefined, false);
    if (is_struct(_f) && _f[$ "seq"] == _seq) { file_delete(mp_dir() + "/steam_invite.json"); }
}

// Joins the way the Co-op menu does; the relay finds the invitation again by its number.
function mp_invite_accept(_seq) {
    // The relay drops the file when the invitation runs out (ten minutes): then there is nothing to join.
    var _f = try_read_json_file(mp_dir() + "/steam_invite.json", undefined, false);
    if (!is_struct(_f) || _f[$ "seq"] != _seq) { mp_invite_note("status_invite_expired", []); return; }
    var _rt = __mt_runtime();
    if (!instance_exists(obj_ari)) { // the title: her lobby page, the role comes with its route
        if (mt_title_join_invited()) { _rt.invite = _seq; } // no flow started: no key left behind to skip a later code box
        return;
    }
    _rt.invite = _seq;
    mt_set_role("join");
}
