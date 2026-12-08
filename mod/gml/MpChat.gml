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
#macro MT_CHAT_SHOW_MAX   8       // toasts waiting for a screen that can show them (a scene, a load)
#macro MT_CHAT_BOX_PX     260     // width of the text box in UI pixels (the address box has 120, about 22 characters)
#macro MT_CHAT_IDENT_CHARS "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"

// ---------------------------------------------------------------- pure (tests/gml/chat.test.js)

// A character a toast and a log line can carry as it is: no control characters (C0, DEL, C1), no invisible format characters
// (zero width, bidi overrides and isolates, line and paragraph separators, BOM, soft hyphen), no surrogates, no private use
// (glyphs a font may map to icons) and no tag characters.
function mt_chat_char_ok(_c) {
    if (_c < 32 || (_c >= 127 && _c <= 159) || _c == 173) { return false; }
    if (_c == 1564 || _c == 6158) { return false; }                        // Arabic letter mark, Mongolian vowel separator
    if (_c >= 8203 && _c <= 8207) { return false; }                        // U+200B..U+200F
    if (_c >= 8232 && _c <= 8238) { return false; }                        // U+2028..U+202E
    if (_c >= 8288 && _c <= 8303) { return false; }                        // U+2060..U+206F
    if (_c >= 55296 && _c <= 63743) { return false; }                      // surrogates U+D800.. and private use ..U+F8FF
    if (_c == 65279 || (_c >= 65529 && _c <= 65531)) { return false; }     // BOM, interlinear annotation
    if (_c >= 917504 && _c <= 917631) { return false; }                    // tag characters U+E0000..U+E007F
    if (_c >= 983040) { return false; }                                    // private use planes 15 and 16
    return true;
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

// A display name that passes the same rules, else _fallback.
function mt_chat_name(_n, _fallback) {
    return (mt_chat_bad(_n, MT_CHAT_NAME_MAX) == "") ? _n : _fallback;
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

// The lines of a history file, rebuilt: only { t, n, x } of lines whose time is a number and whose name and text pass; at most _max (the newest).
function mt_chat_hist_clean(_raw, _max) {
    var _out = [];
    if (!is_array(_raw)) { return _out; }
    for (var _i = 0; _i < array_length(_raw); _i++) {
        var _l = _raw[_i];
        if (!is_struct(_l) || !is_real(_l[$ "t"]) || mt_chat_bad(_l[$ "n"], MT_CHAT_NAME_MAX) != "" || mt_chat_bad(_l[$ "x"], MT_CHAT_MAX) != "") { continue; }
        array_push(_out, { t: _l.t, n: _l.n, x: _l.x });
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
    if (global[$ "mp_chat"] == undefined) { global.mp_chat = { tx: [], rx: [], sess: [], show: [], hid: "", hist: [], drop: {} }; }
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
    mt_text_popup("popup_chat", "", mt_chat_send, [], MT_CHAT_BOX_PX).backplate.set_width(MT_CHAT_BOX_PX + 24); // the game's popup is 180 wide (PopupMenu.gml:315)
}

// The box's callback (also on Esc, then with ""). Checks as the receiver will, then sends through the event list.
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
    mt_chat_record("c:" + string(mp_client_id()), mt_chat_name(string(ARI.name), mt_str("partner_unknown_cap")), _s);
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
        if (_c == 1 || _c % 100 == 0) { show_debug_message("[MT] chat: partner message dropped (" + _why + ", " + string(_c) + " so far)"); }
        return;
    }
    _st.rx = _t;
    var _n = mt_chat_name(mt_partner_name_start(), mt_str("partner_unknown_cap"));
    mt_chat_toast(mt_tr("chat_line", [_n, _ev.x]));
    mt_chat_record("c:" + string(_pid), _n, _ev.x);
}

// The session line keeps the sender's key; the host's file only time, name and text.
function mt_chat_record(_key, _name, _text) {
    var _st = mt_chat_state();
    var _t = floor((date_current_datetime() - 25569) * 86400); // seconds since 1970-01-01, local time (GML dates count days from 1899-12-30)
    array_push(_st.sess, { t: _t, k: _key, n: _name, x: _text });
    while (array_length(_st.sess) > MT_CHAT_SESS_MAX) { array_delete(_st.sess, 0, 1); }
    if (mp_is_host()) { mt_chat_hist_append({ t: _t, n: _name, x: _text }); }
}

function mt_chat_file(_id, _gen) {
    return mmapi_mod_data_dir(MT_MOD) + "/saves/" + _id + (_gen == 1 ? ".chat.1.json" : ".chat.json");
}

// shortcut: written in place, not through a tmp file; a crash mid-write loses the current file's lines (the older file stays). Upgrade
// to tmp + rename as in mt_fh_write if it ever matters.
function mt_chat_hist_append(_line) {
    try {
        var _st = mt_chat_state();
        var _id = mt_chat_ident(string(mp_ich_save_ident() ?? ""));
        if (_id == "") { return; }
        if (_st.hid != _id) {
            var _d = try_read_json_file(mt_chat_file(_id, 0), undefined, false);
            _st.hist = mt_chat_hist_clean(is_struct(_d) ? _d[$ "lines"] : undefined, MT_CHAT_HIST_MAX);
            _st.hid = _id;
        }
        var _r = mt_chat_hist_add(_st.hist, _line, MT_CHAT_HIST_MAX);
        var _dir = mmapi_mod_data_dir(MT_MOD) + "/saves";
        if (!directory_exists(_dir)) { directory_create(_dir); }
        if (_r.old != undefined) { save_json_file(mt_chat_file(_id, 1), { ver: 1, lines: _r.old }); }
        save_json_file(mt_chat_file(_id, 0), { ver: 1, lines: _r.cur });
        _st.hist = _r.cur;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "chat history not written"); // no exception text: it could quote the line
    }
}

// Every frame with a role: the key T opens the box while the player walks freely; one waiting toast per frame once toasts can show.
function mt_chat_tick() {
    var _st = mt_chat_state();
    if (array_length(_st.show) > 0 && ANCHOR.get_menu(Menu.InfoToasts) != undefined) {
        create_notification(ANCHOR.wrap_for_local(_st.show[0]));
        array_delete(_st.show, 0, 1);
    }
    if (!keyboard_check_pressed(ord("T")) || !instance_exists(obj_ari)) { return; }
    if (obj_ari.fsm.current_state_id() != PlayerState.Default || ANCHOR.get_menu(Menu.Popup) != undefined) { return; }
    var _bug = global[$ "__bugger"]; // the game's debug console (--debug-tools, the lab): a T typed there is not for the chat (Bugger.gml:122)
    if (_bug != undefined && _bug.cli.canvas.get_enabled()) { return; }
    mt_chat_open();
}
