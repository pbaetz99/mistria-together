// Chat between both players (S52, docs/PLAN-CHAT.md). Transport: the event list (mp_emit_event, event "chat"), no packet of its own.
// Both sides check every message: the sender before it goes out, the receiver again, because a partner's build may not check at all.
// History: only the host keeps one, in its own file next to the save's figure file (MpFarmhand.gml), lines of time, display name, text.
// In the session a line also carries the sender's key (docs/PLAN-HOSTSAVE.md section 3, c: until Steam keys come with S12/S17); the
// file never does. No chat text and no key ever goes into a log line, a diag report or a crash report.
#macro MT_CHAT_MAX        120     // characters of one message (the text box takes 120)
#macro MT_CHAT_NAME_MAX   32      // characters of a display name in a toast or the history
#macro MT_CHAT_BURST      5       // messages a player may send ...
#macro MT_CHAT_WIN_MS     10000   // ... in this window
#macro MT_CHAT_RX_BURST   10      // the receiver takes twice that: events of a stalled link arrive in one batch
#macro MT_CHAT_HIST_MAX   200     // lines in the history file; one more and the full file becomes ".chat.1.json" (the older one goes)
#macro MT_CHAT_SESS_MAX   50      // lines kept in memory for this session
#macro MT_CHAT_SHOW_MAX   3       // chat toasts on screen at once (a toast stays 240 frames, hud_menus.toml) and waiting; more only go to session and history
#macro MT_CHAT_SHOW_MS    4000    // ... the time a toast stays
#macro MT_CHAT_BOX_PX     260     // width of the text box in UI pixels (the address box has 120, about 22 characters)
#macro MT_CHAT_IDENT_CHARS "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"

// ---------------------------------------------------------------- pure (tests/gml/chat.test.js)

// A character a toast and a log line can carry as it is: only what the toast font draws (allow list, lab 08.12.2026: every one
// has a glyph in the game's text font). No control or format characters, no combining marks, no emoji, no other scripts.
function mt_chat_char_ok(_c) {
    if (_c >= 32 && _c <= 126) { return true; }                           // ASCII without controls
    if (_c >= 160 && _c <= 383 && _c != 173) { return true; }             // Latin-1 and Latin Extended-A, no soft hyphen
    if (_c >= 8208 && _c <= 8230) { return true; }                        // U+2010..U+2026 dashes, quotes, bullet, ellipsis
    return (_c == 8364);                                                  // euro sign
}

// Why _s is not a message this build takes, "" when it is: "type", "empty", "long" or "char".
function mt_chat_bad(_s, _max) {
    if (!is_string(_s)) { return "type"; }
    var _n = string_length(_s);
    if (_n > _max) { return "long"; }
    if (string_trim(_s) == "") { return "empty"; }
    if (string_pos("</", _s) > 0) { return "char"; } // the toast's text lookup turns any text with "</" into "MISSING" (lab 08.12.2026)
    for (var _i = 1; _i <= _n; _i++) {
        if (!mt_chat_char_ok(ord(string_char_at(_s, _i)))) { return "char"; }
    }
    return "";
}

// A display name that passes the same rules and is none of _taken (any case: the own name, so the partner cannot pass as this player), else _fallback.
function mt_chat_name(_n, _fallback, _taken = []) {
    if (mt_chat_bad(_n, MT_CHAT_NAME_MAX) != "") { return _fallback; }
    for (var _i = 0; _i < array_length(_taken); _i++) {
        if (string_lower(_n) == string_lower(string(_taken[_i]))) { return _fallback; }
    }
    return _n;
}

// The session key of a partner's line: c: plus the installation id as mp_client_id makes it (16 hex), else c:? (it is the partner's text).
function mt_chat_key(_pid) {
    if (!is_string(_pid) || string_length(_pid) != 16) { return "c:?"; }
    for (var _i = 1; _i <= 16; _i++) {
        if (string_pos(string_char_at(_pid, _i), "0123456789abcdef") == 0) { return "c:?"; }
    }
    return "c:" + _pid;
}

// The send times within the window plus _now, as a new list; undefined when _n of them are already in the window.
function mt_chat_rate(_times, _now, _n, _win) {
    var _out = [];
    if (is_array(_times)) {
        for (var _i = 0; _i < array_length(_times); _i++) {
            if (is_real(_times[_i]) && _times[_i] > _now - _win) { array_push(_out, _times[_i]); }
        }
    }
    if (array_length(_out) >= _n) { return undefined; }
    array_push(_out, _now);
    return _out;
}

// One more history line. { cur, old }: cur the new current list; old the full list that is to become the older file, else undefined.
function mt_chat_hist_add(_cur, _line, _max) {
    if (array_length(_cur) >= _max) { return { cur: [_line], old: _cur }; }
    var _out = [];
    for (var _i = 0; _i < array_length(_cur); _i++) { array_push(_out, _cur[_i]); }
    array_push(_out, _line);
    return { cur: _out, old: undefined };
}

// The lines of a history file, rebuilt: only { t, n, x } of lines whose time is a number and whose name and text pass, plus w (who wrote it:
// 0 host, 1 guest; no key, I8) when it is 0 or 1; at most _max (the newest).
function mt_chat_hist_clean(_raw, _max) {
    var _out = [];
    if (!is_array(_raw)) { return _out; }
    for (var _i = 0; _i < array_length(_raw); _i++) {
        var _l = _raw[_i];
        if (!is_struct(_l) || !is_real(_l[$ "t"]) || mt_chat_bad(_l[$ "n"], MT_CHAT_NAME_MAX) != "" || mt_chat_bad(_l[$ "x"], MT_CHAT_MAX) != "") { continue; }
        var _o = { t: _l.t, n: _l.n, x: _l.x };
        if (_l[$ "w"] == 0 || _l[$ "w"] == 1) { _o.w = _l.w; }
        array_push(_out, _o);
    }
    while (array_length(_out) > _max) { array_delete(_out, 0, 1); }
    return _out;
}

// The save's identifier as a file name part: letters, digits, - and _ only, 1 to 64 of them, else "".
function mt_chat_ident(_raw) {
    if (!is_string(_raw) || string_length(_raw) < 1 || string_length(_raw) > 64) { return ""; }
    for (var _i = 1; _i <= string_length(_raw); _i++) {
        if (string_pos(string_char_at(_raw, _i), MT_CHAT_IDENT_CHARS) == 0) { return ""; }
    }
    return _raw;
}

// ---------------------------------------------------------------- game side

function mt_chat_state() {
    if (global[$ "mp_chat"] == undefined) { global.mp_chat = { tx: [], rx: [], sess: [], show: [], shown: [], hid: "", hist: [], drop: {}, ok: false }; }
    return global.mp_chat;
}

// Chat works with a role, the farm's rule "chat" on (the host's; an older host has none, so it is off) and the partner here.
function mt_chat_why_not() {
    if (mt_role() == "off") { return "solo"; }
    if (mt_rule("chat") != true) { return "off"; }
    if (!mp_partner_connected()) { return "alone"; }
    return "";
}

function mt_chat_toast(_text) {
    var _st = mt_chat_state();
    array_push(_st.show, _text);
    while (array_length(_st.show) > MT_CHAT_SHOW_MAX) { array_delete(_st.show, 0, 1); }
}

// Why the player's own message did not go out, as a toast. Solo play says nothing (T is just a key there).
function mt_chat_refuse(_why) {
    if (_why == "off")   { mt_chat_toast(mt_str("chat_off")); }
    if (_why == "alone") { mt_chat_toast(mt_tr("chat_alone", [mp_presence_name() ?? mt_partner_name_start()])); } // the name is remembered after a drop (MpIntro.gml)
    if (_why == "long")  { mt_chat_toast(mt_tr("chat_long", [MT_CHAT_MAX])); }
    if (_why == "char")  { mt_chat_toast(mt_str("chat_char")); }
    if (_why == "rate")  { mt_chat_toast(mt_str("chat_slow")); }
}

// The text box (as the address box in the Co-op tab): from the key T in the world or the row in the Co-op tab.
function mt_chat_open() {
    var _why = mt_chat_why_not();
    if (_why != "") { mt_chat_refuse(_why); return; }
    if (ANCHOR.get_menu(Menu.Popup) != undefined) { return; }
    var _p = mt_text_popup("popup_chat", "", mt_chat_box_done, [], MT_CHAT_BOX_PX);
    _p.backplate.set_width(MT_CHAT_BOX_PX + 24); // the game's popup is 180 wide (PopupMenu.gml:315)
    // The game runs the callback on every close with text (Esc is cleared in mt_text_popup_tick, the gamepad back button is not):
    // only the confirm button (Enter) sends. Steam Deck / Big Picture have no button, closing the Steam keyboard sends (anchor_utils.gml:800).
    var _st = mt_chat_state();
    _st.ok = (_p.buttons.count() == 0);
    if (!_st.ok) { _p.buttons.get(0).set_tap_callback(function(_m) { mt_chat_state().ok = true; _m.close(); }, [_p]); }
}

function mt_chat_box_done(_text) {
    var _st = mt_chat_state();
    if (!_st.ok) { return; } // closed without confirm (gamepad back): the draft goes nowhere
    _st.ok = false;
    mt_chat_send(_text);
}

// Checks as the receiver will, then sends through the event list.
function mt_chat_send(_text) {
    var _s = string_trim(string(_text));
    if (_s == "") { return; }
    var _why = mt_chat_why_not();
    if (_why == "") { _why = mt_chat_bad(_s, MT_CHAT_MAX); }
    var _st = mt_chat_state();
    var _t = undefined;
    if (_why == "") { _t = mt_chat_rate(_st.tx, current_time(), MT_CHAT_BURST, MT_CHAT_WIN_MS); if (_t == undefined) { _why = "rate"; } }
    if (_why != "") { mt_chat_refuse(_why); return; }
    _st.tx = _t;
    mp_emit_event({ k: "chat", x: _s });
    mt_chat_toast(mt_tr("chat_self", [_s]));
    mt_chat_record("c:" + string(mp_client_id()), mt_chat_name(string(ARI.name), mt_str("partner_unknown_cap")), _s, mp_is_host() ? 0 : 1);
}

// A partner's "chat" event (mp_apply_one_event, MpMutations.gml). Nothing of the text reaches the log, only why it was dropped.
function mt_chat_on_event(_ev, _pid) {
    var _st = mt_chat_state();
    var _why = (mt_role() != "off" && mt_rule("chat") == true) ? mt_chat_bad(_ev[$ "x"], MT_CHAT_MAX) : "off";
    var _t = undefined;
    if (_why == "") { _t = mt_chat_rate(_st.rx, current_time(), MT_CHAT_RX_BURST, MT_CHAT_WIN_MS); if (_t == undefined) { _why = "rate"; } }
    if (_why != "") {
        var _c = (_st.drop[$ _why] ?? 0) + 1;
        _st.drop[$ _why] = _c;
        if (_c == 1 || _c == 10 || _c == 100 || _c == 1000) { show_debug_message("[MT] chat: partner message dropped (" + _why + ", " + string(_c) + " so far)"); }
        return;
    }
    _st.rx = _t;
    var _fb = mt_str("partner_unknown_cap");
    var _n = mt_chat_name(mt_partner_name_start(), _fb, [string(ARI.name)]);
    if (mt_tr("chat_line", [_n, "x"]) == mt_tr("chat_self", ["x"])) { _n = _fb; } // a partner named "You" would look like the own echo
    mt_chat_toast(mt_tr("chat_line", [_n, _ev.x]));
    mt_chat_record(mt_chat_key(_pid), _n, _ev.x, mp_is_host() ? 1 : 0);
}

// The session line keeps the sender's key; the host's file only time, name, text and w (0 host, 1 guest wrote it).
function mt_chat_record(_key, _name, _text, _w) {
    var _st = mt_chat_state();
    var _t = floor((date_current_datetime() - 25569) * 86400); // seconds since 1970-01-01, local time (GML dates count days from 1899-12-30)
    array_push(_st.sess, { t: _t, k: _key, n: _name, x: _text });
    while (array_length(_st.sess) > MT_CHAT_SESS_MAX) { array_delete(_st.sess, 0, 1); }
    if (mp_is_host()) { mt_chat_hist_append({ t: _t, n: _name, x: _text, w: _w }); }
}

function mt_chat_file(_id, _gen) {
    return mmapi_mod_data_dir(MT_MOD) + "/saves/" + _id + (_gen == 1 ? ".chat.1.json" : ".chat.json");
}

// Written through a tmp file as mt_fh_write. A current file that is there but does not read (cut off) becomes the older file instead
// of being overwritten. shortcut: between deleting the current file and renaming the tmp file a crash leaves only the tmp file; read it
// back if that ever happens.
function mt_chat_hist_append(_line) {
    try {
        var _st = mt_chat_state();
        var _id = mt_chat_ident(string(mp_ich_save_ident() ?? ""));
        if (_id == "") { return; }
        var _f0 = mt_chat_file(_id, 0), _f1 = mt_chat_file(_id, 1), _tmp = _f0 + ".tmp";
        var _keep = false;
        if (_st.hid != _id) {
            var _d = try_read_json_file(_f0, undefined, false);
            _keep = file_exists(_f0) && !is_struct(_d);
            _st.hist = mt_chat_hist_clean(is_struct(_d) ? _d[$ "lines"] : undefined, MT_CHAT_HIST_MAX);
            _st.hid = _id;
        }
        var _r = mt_chat_hist_add(_st.hist, _line, MT_CHAT_HIST_MAX);
        var _dir = mmapi_mod_data_dir(MT_MOD) + "/saves";
        if (!directory_exists(_dir)) { directory_create(_dir); }
        save_json_file(_tmp, { ver: 1, lines: _r.cur });
        if (_keep) {
            if (file_exists(_f1)) { file_delete(_f1); }
            file_rename(_f0, _f1);
        } else if (_r.old != undefined) {
            save_json_file(_f1, { ver: 1, lines: _r.old });
        }
        if (file_exists(_f0)) { file_delete(_f0); }
        file_rename(_tmp, _f0);
        _st.hist = _r.cur;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "chat history not written"); // no exception text: it could quote the line
    }
}

// Every frame with a role: the key T opens the box while the player walks freely; a waiting toast shows once toasts can show and fewer
// than MT_CHAT_SHOW_MAX chat toasts are on screen (the game stacks toasts without a limit, InfoToastsMenu.gml).
function mt_chat_tick() {
    var _st = mt_chat_state();
    if (array_length(_st.show) > 0 && ANCHOR.get_menu(Menu.InfoToasts) != undefined) {
        var _t = mt_chat_rate(_st.shown, current_time(), MT_CHAT_SHOW_MAX, MT_CHAT_SHOW_MS);
        if (_t != undefined) {
            _st.shown = _t;
            var _m = _st.show[0];
            array_delete(_st.show, 0, 1); // out first: a toast that throws must not come back every frame
            create_notification(ANCHOR.wrap_for_local(_m));
        }
    }
    if (!keyboard_check_pressed(ord("T")) || !instance_exists(obj_ari)) { return; }
    if (obj_ari.fsm.current_state_id() != PlayerState.Default || ANCHOR.get_menu(Menu.Popup) != undefined) { return; }
    var _bug = global[$ "__bugger"]; // the game's debug console (--debug-tools, the lab): a T typed there is not for the chat (Bugger.gml:122)
    if (_bug != undefined && _bug.cli.canvas.get_enabled()) { return; }
    mt_chat_open();
}
