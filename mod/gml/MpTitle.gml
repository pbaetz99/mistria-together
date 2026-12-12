// Co-op in the title menu (docs/PLAN-TITLE-COOP.md): Co-op -> Open my farm / Join a farm -> waiting page -> Continue / New Game /
// Load Game -> in the game. The multiplayer frame hangs on Game begin_step and does not run on the title, so everything here
// is driven by one think callback on a node under the title canvas (mt_title_attach).

#macro MT_TITLE_COOP_KEY    "misc_local/mp_title_coop"
#macro MT_TITLE_POLL_FRAMES 15   // status file read on the waiting page
#macro MT_TITLE_NO_RELAY    180  // frames without a matching relay status before the page says the helper is off
#macro MT_TITLE_GO_FRAMES   30   // quiet frames after Continue / New Game before the choice comes back (the save did not load)
#macro MT_TITLE_ASK_FRAMES 1620 // joiner: frames between asks for the host's world; above 25 s (his relay waits 20 s per ask, then 5 s gap), else an ask queues there and he answers it too: a second copy after she has started
#macro MT_CLOG_DELAY        60   // "What's new": frames after the title is ready before the window opens (the clicks that skip the splash must be over)
#macro MT_TITLE_GRACE       10   // text input: frames the popup's own callback gets after it closed
#macro MT_GUEST_COPY_FRAMES 3600 // joiner in a guest save: frames (60 s) the connected host's world copy may take before she goes back to the title

// Called when the title opens (mt_on_menu_opened). A fresh title is a fresh flow.
function mt_title_attach(_menu) {
    var _rt = __mt_runtime();
    _rt.tflow = undefined;
    _rt.guest_out = undefined;
    _rt.guest_wait = 0;
    _rt.guest_seen = false;
    _rt.load_backup = false;
    global.mp_copy_in = false; // set by the first world copy applied (MpDay.gml mp_day_on_world_applied)
    _rt.saves_all = undefined; // a new title has a new Setup with the full list
    mt_saves_filter_off(); // outside Join a farm the list holds no Co-op guest saves (MpSaves.gml)
    if (_menu == undefined || _menu[$ "canvas"] == undefined) {
        mmapi_log_warn(MT_MOD, "title: no menu or canvas in the hook; no Co-op button");
        mmapi_log_flush(MT_MOD);
        return;
    }
    if (_menu[$ "mt_art"] == undefined) { mt_titleart_attach(_menu); } // own splash, background and logo (MpTitleArt.gml)
    if (_menu[$ "mp_enter"] == undefined) { // Continue, Load Game and the auto start all go through it (TitleMenu.gml:510)
        _menu.mp_enter = _menu.enter_game;
        _menu.enter_game = method(_menu, mt_title_enter_game);
    }
    if (_menu[$ "mp_watch"] != undefined) { return; }
    _menu.mp_watch = ANCHOR.positional(_menu.canvas).set_think_callback(mt_title_tick, [_menu]);
    mmapi_log_info(MT_MOD, "title: watching for the main menu");
    mmapi_log_flush(MT_MOD);
}

// The title menu's enter_game (self). A save written by the mod outside the house (backup or joiner autosave up to
// 5.2.0-beta4.1) would enter that room before the game exists and crash (mp_save_position): it starts in the house instead.
function mt_title_enter_game(_ls) {
    if (_ls.type == LoadStateId.Load && !mt_title_guest_gate(_ls)) { return; }
    try {
        if (_ls.type == LoadStateId.Load) { mt_title_home_start(_ls.loader); }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title: save position check failed: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
    self.mp_enter(_ls);
}

// The loader parses each file anew (Loader.gml:10-18) for Setup.enter_game and load_game alike, so its "player" file is
// patched on every read. The spot is player_home_safe_position (AriUtils.gml:328-336); DECOR does not exist yet.
function mt_title_home_start(_loader) {
    var _p  = _loader.load_file("player");
    var _sp = is_struct(_p) ? _p[$ "save_position"] : undefined;
    // An old save with "position" starts at its home_location (Setup.gml:352-357, Patches.gml:366).
    if (!is_struct(_sp) || _p[$ "position"] != undefined || is_home_location(string_to_location_id(_sp.location_id))) { return; }
    var _y = (string_to_home_upgrade(_p.size_upgrade) == HomeUpgrade.Small) ? 244 : 308;
    _loader.load_file = method({ orig: _loader.load_file, py: _y }, function(_name) {
        var _d = self.orig(_name);
        if (_name == "player" && is_struct(_d)) {
            _d.save_position = { location_id: "player_home", pos: { x: 184, y: self.py }, dyn_index: undefined };
        }
        return _d;
    });
    mmapi_log_warn(MT_MOD, "title: save starts at " + string(_sp.location_id) + ", moved into the house");
    mmapi_log_flush(MT_MOD);
}

// A vanilla title button by its text key: { node, row } (row = its line in the pilot), or undefined.
function mt_title_find(_menu, _key) {
    var _map = _menu.pilot.map;
    for (var _i = 0; _i < array_length(_map); _i++) {
        var _row = _map[_i];
        for (var _j = 0; _j < array_length(_row); _j++) {
            var _n = _row[_j];
            if (_n != undefined && _n[$ "text_label"] != undefined && _n.text_label.get_local_key() == _key) { return { node: _n, row: _i }; }
        }
    }
    return undefined;
}

// The Co-op button takes the place of Settings; Settings, Credits and Exit move down one button. The same recipe as the game's
// own buttons (TitleMenu.gml:298-345), put in by hand into the pilot (every button has its own line there).
function mt_title_insert(_menu) {
    _menu.mp_coop = false; // one try only
    try {
        var _at = mt_title_find(_menu, "misc_local/settings");
        if (_at == undefined || _at.node[$ "update_width"] == undefined) {
            mmapi_log_warn(MT_MOD, "title: Settings button not found; no Co-op button");
            mmapi_log_flush(MT_MOD);
            return;
        }
        var _ref   = _at.node;
        var _pilot = _menu.pilot;
        var _step  = _ref.get_height() + 6; // spacing as in TitleMenu.gml:341
        var _b = ANCHOR.nine_slice(_menu.button_root)
            .set_size(90, 24)
            .set_align(Align.Center, Align.TopIn)
            .set_y(_ref.get_y())
            .set_sprites_from_key("spr_ui_main_menu_button")
            .set_locked_sprite(spr_ui_main_menu_button_main)
            .set_tap_callback(mt_title_coop_tap, [_menu])
            .add_text_label(MT_TITLE_COOP_KEY, COMMON_LUT, CommonLutIndex.BlackOnBeige)
            .add_hover_outline(spr_ui_main_menu_button_hover_outline);
        _b.text_label.add_y(-1);
        _b.update_width = _ref.update_width; // same width rule as the other buttons
        _b.set_think_callback(_b.update_width, [_b]);

        for (var _i = _at.row; _i < array_length(_pilot.map); _i++) {
            var _row = _pilot.map[_i];
            for (var _j = 0; _j < array_length(_row); _j++) {
                if (_row[_j] != undefined) { _row[_j].add_y(_step); }
            }
        }
        _b.pilot = _pilot;
        array_insert(_pilot.map, _at.row, [_b]);
        if (_pilot.position.y >= _at.row) { _pilot.position.y += 1; } // the selection stays on the same button
        _pilot.placement_cursor.y += 1;
        _menu.button_root.set_height(_menu.button_root.get_height() + _step);
        _menu.total_height += _step;
        mt_title_fit(_menu, _pilot);
        _menu.mp_coop = _b;
        mmapi_log_info(MT_MOD, "title: Co-op button inserted at line " + string(_at.row));
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title: could not add the Co-op button: " + string(_e));
    }
    mmapi_log_flush(MT_MOD);
}

// "Mistria Together v<version>" in the lower left corner, above the game's rows and, when MOMI's patch is in, above MOMI's line.
// The corner's rows are 12 high: the game's version on row 0, "tools" and "asserts" above it when the runner has them on, then
// MOMI's line (its patch in TitleMenu.gml). The row formula is the one of MOMI 0.18.0; a MOMI that picks its row differently needs it here too.
function mt_title_version(_menu) {
    _menu.mt_ver = false; // one try only
    try {
        var _row = 1;
        try { _row = DEBUG_ASSERTIONS ? 3 : (DEBUG_TOOLS ? 2 : 1); } catch (_e) {} // runner constants, the row MOMI's patch takes
        if (global[$ "__mmapi_installer_version"] != undefined) { _row += 1; }
        _menu.mt_ver_row = _row;
        _menu.mt_ver = ANCHOR.text(_menu.canvas)
            .set_text("Mistria Together v" + MT_VERSION)
            .set_align(Align.LeftIn, Align.BottomIn)
            .set_xy(2, -12 * _row)
            .set_lut(COMMON_LUT, CommonLutIndex.WhiteOnGreen)
            .force_font(fnt_mistria_birdseed);
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title: version line not shown: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// Seven buttons overflow the game's canvas (270 rows at 1080p, 240 at 720p and 1440p; Exit's lower edge left the screen). The
// column hangs off the logo (TitleMenu.gml:350): lift the logo as far as its top margin allows, then close the gaps between
// the buttons for the rest. Nothing moves when the column fits (no saves: five buttons).
function mt_title_fit(_menu, _pilot) {
    var _margin   = 4;
    var _canvas_h = _menu.canvas.get_height();
    var _logo_h   = _menu.logo.get_height();
    var _logo_top = (_canvas_h div 2) + _menu.logo.get_y() - (_logo_h div 2); // Align.Middle, set_y(-90) in TitleMenu.gml:235
    var _bottom   = _logo_top + _logo_h + _menu.button_root.get_y() + _menu.total_height;
    var _over     = _bottom + _margin - _canvas_h;
    if (_over <= 0) { return; }
    var _lift = min(_over, max(_logo_top - _margin, 0));
    _menu.logo.add_y(-_lift);
    var _rest = _over - _lift;
    var _rows = array_length(_pilot.map);
    var _d    = (_rest <= 0 || _rows < 2) ? 0 : ceil(_rest / (_rows - 1));
    mmapi_log_info(MT_MOD, "title: column over by " + string(_over) + " rows (canvas " + string(_canvas_h) + "); logo up "
        + string(_lift) + ", gaps closed by " + string(_d));
    if (_d <= 0) { return; }
    for (var _i = 1; _i < _rows; _i++) {
        var _row = _pilot.map[_i];
        for (var _j = 0; _j < array_length(_row); _j++) {
            if (_row[_j] != undefined) { _row[_j].add_y(-_i * _d); }
        }
    }
    _menu.button_root.set_height(_menu.button_root.get_height() - (_rows - 1) * _d);
    _menu.total_height -= (_rows - 1) * _d;
}

// A world copy left by an aborted join session must not reach a later solo load (lab 12.12.2026: her solo Continue loaded her
// backup as a joiner and applied a copy from 08.12., then went back to the title).
function mt_title_drop_stale_copy() {
    var _p = mp_dir() + "/mp_apply_world";
    if (!file_exists(_p)) { return; }
    file_delete(_p);
    show_debug_message("[MT] title: stale world copy dropped");
}

function mt_title_tick(_menu) {
    mt_lobby_tick(); // the lobby channel (MpLobbyUi.gml): does nothing unless the lobby of the title is open
    if (_menu[$ "mt_ver"] == undefined && _menu[$ "sha_text"] != undefined) { mt_title_version(_menu); } // sha_text: the main screen is built
    if (_menu[$ "mt_cont"] == undefined && _menu[$ "sha_text"] != undefined) { mt_title_continue_hook(_menu); }
    if (_menu[$ "mp_coop"] == undefined) {
        // Not before the intro is done: its eases bake in each button's position. allow_skipping is cleared by the last link
        // of the title's own chain (TitleMenu.gml:419), also after a skipped intro.
        if (_menu[$ "button_root"] != undefined && _menu.allow_skipping == false) { mt_title_insert(_menu); }
        return;
    }
    var _rt = __mt_runtime();
    if (_menu[$ "mt_stale"] == undefined) { _menu.mt_stale = true; if (_rt[$ "tflow"] == undefined) { mt_title_drop_stale_copy(); } } // once per title, not inside a join
    try { mp_chan_pump(); } catch (_ce0) { show_debug_message("[MT] channel pump failed: " + string(_ce0)); } // the memory channel (MpChannel.gml): mt_frame does not run on the title
    if (mt_role() != "off" || mt_steam_enabled()) { mp_alive_tick(); } // the relay keeps Steam up while she waits on the title (it let go after 90 s: mt_frame does not run here)
    mt_title_update_tick(_menu); // before the changelog: a waiting update is the more urgent window
    mt_changelog_tick(_menu);
    if (_rt[$ "lab_load"] != undefined && !ANCHOR.popup_is_open()) { mp_lab_title_load(_menu); } // lab only (MpLab.gml mp_lab_load_nth)
    var _f  = _rt[$ "tflow"];
    if (_f == undefined) { return; }
    _f.fc += 1;
    switch (_f.stage) {
        case "pick": // closed without a choice (Esc, B, click outside): nothing has changed yet
            if (_f.popup == undefined || _f.popup.close_requested) { _rt.tflow = undefined; }
            break;
        case "route":
            if (!ANCHOR.popup_is_open()) { mt_title_route(_f); }
            break;
        case "ask":
            if (_f.answered) { _f.stage = "route"; break; }
            // While a text box is open the game blanks every key but Enter (Anchor.gml:194-201), so Esc never reaches the popup's
            // own exit listening; read the key here. Emptied first: the popup's Await link applies any text left in the box.
            if (!_f.popup.close_requested && keyboard_check_pressed(vk_escape)) {
                _f.popup.name_input.set_text("");
                _f.popup.close();
            }
            if (_f.popup.close_requested) {
                _f.closed += 1;
                if (_f.closed > MT_TITLE_GRACE) { mt_title_cancel(); } // closed empty (Esc, B, click outside, Steam keyboard)
            }
            break;
        case "wait":
            mt_title_wait_tick(_f);
            break;
        case "choose":
            if (!ANCHOR.popup_is_open()) { mt_title_choose(_f); }
            break;
        case "fh": // joiner: the host looks up her figure (MpFarmhandTitle.gml)
            mt_fht_tick(_f);
            break;
        case "choosing": // Esc, B or a click outside the choice
            if (_f.popup.close_requested && !_f.picked) { mt_title_cancel(); }
            break;
        case "go": // Continue / New Game: the load sequence takes over. If it never starts (bad save), ask again.
            if (LOAD_SEQUENCE.is_active() || ANCHOR.popup_is_open()) { _f.fc = 0; }
            else if (_f.fc > MT_TITLE_GO_FRAMES) { _f.stage = "choose"; }
            break;
        case "load": // back from the Load Game list
            if (_f.fc > 20 && _menu.menu_target == Menu.Title && _menu.top_menu == undefined && !LOAD_SEQUENCE.is_active() && !ANCHOR.popup_is_open()) {
                _f.stage = "choose";
            }
            break;
    }
}

// ---------------------------------------------------------------- "What's new" window

#macro MT_CLOG_MAX 5 // at most this many windows after a long break (the newest)

// Text of the window (eng.toml: news_for, news_title, news_text); undefined while a key is missing or empty (no window, no menu row).
function mt_changelog_text() {
    var _ver  = mt_str("news_for");
    var _body = mt_str("news_text");
    if (_ver == "news_for" || _body == "news_text" || string_trim(_ver) == "" || string_trim(_body) == "") { return undefined; }
    return { ver: _ver, title: mt_tr("news_title", [_ver]), body: _body };
}

// The version whose window was shown last on this PC (changelog_seen.json, only the mod writes it); undefined = none or unreadable.
function mt_changelog_seen() {
    var _d = try_read_json_file(mp_dir() + "/changelog_seen.json", undefined, false);
    return (is_struct(_d) && is_string(_d[$ "version"])) ? _d.version : undefined;
}

// The game's own popup with one OK button (as "Update installed"); also behind the Co-op menu row "What's new".
function mt_changelog_open() {
    var _n = mt_changelog_text();
    if (_n == undefined) { return; }
    var _p = popup_creator(ANCHOR.wrap_for_local(_n.title), ANCHOR.wrap_for_local(_n.body));
    _p.create_button("misc_local/ok");
    _p.spawn();
}

// Once per version and PC, on the title once the splash is over, nothing is held down and no popup or Co-op flow is up.
// The marker is written at OK (user 12.12.2026: news must be confirmed); a window closed otherwise comes back next start.
function mt_changelog_tick(_menu) {
    var _rt = __mt_runtime();
    if (_rt[$ "clog_done"] == true) { mt_changelog_next(_rt, _menu); return; }
    if (_menu[$ "allow_skipping"] != false) { return; }
    if (_rt[$ "clog_fresh"] == undefined) { // before the gates: a new player who clicks through the title at once must not count as an old one next start
        _rt.clog_fresh = true;
        try { mt_changelog_mark_fresh(_rt); }
        catch (_e) { mmapi_log_warn(MT_MOD, "[mt] changelog: " + string(_e)); mmapi_log_flush(MT_MOD); }
        if (_rt[$ "clog_done"] == true) { return; }
    }
    _menu.mt_clog_t = (_menu[$ "mt_clog_t"] ?? 0) + 1;
    if (_menu.mt_clog_t < MT_CLOG_DELAY) { return; }
    if (keyboard_check(vk_anykey) || mouse_check_button(mb_any) || gamepad_check_any()) { return; }
    if (_menu.menu_target != Menu.Title || _menu.top_menu != undefined || _rt[$ "tflow"] != undefined
        || ANCHOR.popup_is_open() || LOAD_SEQUENCE.is_active()) { return; }
    _rt.clog_done = true; // one decision per session, whatever follows
    try { mt_changelog_check(_rt); }
    catch (_e) { mmapi_log_warn(MT_MOD, "[mt] changelog: " + string(_e)); }
    mmapi_log_flush(MT_MOD);
}

// New install (neither marker nor client_id.txt, which the Co-op flow creates first): nothing is new to them, set the marker silently.
function mt_changelog_mark_fresh(_rt) {
    mt_config_ensure_loaded();
    var _n = mt_changelog_text();
    var _file = mp_dir() + "/changelog_seen.json";
    if (_rt[$ "news_popup"] == false || _n == undefined || file_exists(_file) || file_exists(mp_dir() + "/client_id.txt")) { return; }
    save_text_file(_file, json_stringify({ version: _n.ver }));
    _rt.clog_done = true;
}

function mt_changelog_check(_rt) {
    mt_config_ensure_loaded();
    if (_rt[$ "news_popup"] == false) { return; }
    var _n = mt_changelog_text();
    if (_n == undefined) { mmapi_log_warn(MT_MOD, "[mt] changelog: news_for or news_text missing"); return; }
    var _seen = mt_changelog_seen();
    if (_seen == _n.ver) { return; }
    // Every version she skipped gets its own window, oldest first (user 12.12.2026); without a marker only the current one.
    var _vers = mt_changelog_missed(_seen, string_split(mt_str("news_past"), ",", true), _n.ver, MT_CLOG_MAX);
    _rt.clog_q = [];
    for (var _i = 0; _i < array_length(_vers); _i++) {
        var _v = _vers[_i];
        var _body = (_v == _n.ver) ? _n.body : mt_str("news_" + string_replace_all(_v, ".", "_"));
        if (string_pos("news_", _body) == 1 || string_trim(_body) == "") { continue; } // no text kept for that version
        array_push(_rt.clog_q, { ver: _v, title: mt_tr("news_title", [_v]), body: _body });
    }
    _rt.clog_wait = false;
}

// Opens the next queued window once nothing else is up; its OK saves that version as seen and lets the next one come.
function mt_changelog_next(_rt, _menu) {
    var _q = _rt[$ "clog_q"];
    if (!is_array(_q) || array_length(_q) == 0 || _rt[$ "clog_wait"] == true) { return; }
    if (_menu.menu_target != Menu.Title || _menu.top_menu != undefined || _rt[$ "tflow"] != undefined
        || ANCHOR.popup_is_open() || LOAD_SEQUENCE.is_active()) { return; }
    var _n = _q[0];
    _rt.clog_wait = true;
    var _p = popup_creator(ANCHOR.wrap_for_local(_n.title), ANCHOR.wrap_for_local(_n.body));
    _p.create_button("misc_local/ok", mt_changelog_ok, [_n.ver]);
    _p.spawn();
}

function mt_changelog_ok(_ver) {
    var _rt = __mt_runtime();
    try { save_text_file(mp_dir() + "/changelog_seen.json", json_stringify({ version: _ver })); }
    catch (_e) { mmapi_log_warn(MT_MOD, "[mt] changelog: marker not saved: " + string(_e)); }
    if (is_array(_rt[$ "clog_q"]) && array_length(_rt.clog_q) > 0) { array_delete(_rt.clog_q, 0, 1); }
    _rt.clog_wait = false;
}

// Versions newer than _seen, oldest first: the kept list (news_past) plus the current one, at most _max (the newest). Pure.
function mt_changelog_missed(_seen, _past, _cur, _max) {
    if (_seen == undefined) { return [_cur]; }
    var _out = [];
    for (var _i = 0; _i < array_length(_past); _i++) {
        var _v = string_trim(_past[_i]);
        if (_v != "" && _v != _cur && mt_ver_newer(_v, _seen)) { array_push(_out, _v); }
    }
    array_push(_out, _cur);
    while (array_length(_out) > _max) { array_delete(_out, 0, 1); }
    return _out;
}

// "5.5.10" newer than "5.5.9": compared number by number; a missing part counts as 0. Pure.
function mt_ver_newer(_a, _b) {
    var _x = string_split(_a, "."), _y = string_split(_b, ".");
    var _n = max(array_length(_x), array_length(_y));
    for (var _i = 0; _i < _n; _i++) {
        var _p = (_i < array_length(_x)) ? real(string_digits(_x[_i]) == "" ? "0" : string_digits(_x[_i])) : 0;
        var _q = (_i < array_length(_y)) ? real(string_digits(_y[_i]) == "" ? "0" : string_digits(_y[_i])) : 0;
        // shortcut: the 1.0 line (1.0.0-dev, 1.0.0) follows the 5.5 line, so a leading 1 counts as 1000; 2 to 4 never existed, revisit at 2.0.
        if (_i == 0) { if (_p == 1) { _p = 1000; } if (_q == 1) { _q = 1000; } }
        if (_p != _q) { return _p > _q; }
    }
    return false;
}

// The relay's update state on the title (mp_update.json, read every MP_UPDATE_POLL_US): progress and "ready" in the row above the version line,
// and once per start a window that the update must be installed (game closed) before playing. In the world MpPresence.gml shows it.
function mt_title_update_tick(_menu) {
    var _rt  = __mt_runtime();
    var _now = get_timer();
    if (_now - (_rt[$ "tupd_t"] ?? -MP_UPDATE_POLL_US) < MP_UPDATE_POLL_US) { return; }
    _rt.tupd_t = _now;
    var _u = try_read_json_file(mp_dir() + "/mp_update.json", undefined, false);
    var _state = is_struct(_u) ? _u[$ "state"] : undefined;
    var _line = "";
    if (_state == "downloading") { _line = mt_tr("title_update_progress", [string(clamp(floor(real(_u[$ "progress"] ?? 0)), 0, 100))]); }
    else if (_state == "staged" || _state == "installing") { _line = mt_str("title_update_ready"); }
    // Own row above the version line: appended to it, the text ran under the button column at 16:9 (about 36 characters fit).
    if (_line != "" && is_struct(_menu[$ "mt_ver"]) && _menu[$ "mt_upd"] == undefined) {
        try {
            _menu.mt_upd = ANCHOR.text(_menu.canvas)
                .set_align(Align.LeftIn, Align.BottomIn)
                .set_xy(2, -12 * (_menu.mt_ver_row + 1))
                .set_lut(COMMON_LUT, CommonLutIndex.WhiteOnGreen)
                .force_font(fnt_mistria_birdseed);
        } catch (_e) { _menu.mt_upd = false; }
    }
    if (is_struct(_menu[$ "mt_upd"])) { try { _menu.mt_upd.set_text(_line); } catch (_e) {} }
    if (_state != "staged" || _rt[$ "tupd_popup"] == true) { return; }
    if (_menu.menu_target != Menu.Title || _menu.top_menu != undefined || _rt[$ "tflow"] != undefined
        || ANCHOR.popup_is_open() || LOAD_SEQUENCE.is_active()) { return; }
    _rt.tupd_popup = true;
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("update_first_title")), ANCHOR.wrap_for_local(mt_str("update_first_body")));
    _p.create_button("misc_local/ok");
    _p.spawn();
}

// ---------------------------------------------------------------- the flow

function mt_title_pick_label(_item) {
    if (_item == "host") { return mt_str("role_host"); }
    if (_item == "join") { return mt_str("role_join"); }
    return mt_str("title_back");
}

function mt_title_coop_tap(_menu) {
    var _rt = __mt_runtime();
    if (_rt[$ "tflow"] != undefined) { return; }
    var _f = { stage: "pick", menu: _menu, role: "", fc: 0, popup: undefined, answered: false, closed: 0, asked_ip: false, asked_code: false,
               poll: 0, shown: "", body_h: 0, picked: false, hb0: undefined, ask: MT_TITLE_ASK_FRAMES, started: false };
    _rt.tflow = _f;
    _f.popup = create_options_popup(
        ANCHOR.wrap_for_local(mt_str("title_coop")),
        List("host", "join", "off"),
        mt_title_pick_label,
        mt_title_picked,
        undefined,
        1);
}

function mt_title_picked(_role) {
    var _rt = __mt_runtime();
    var _f  = _rt[$ "tflow"];
    if (_f == undefined) { return; }
    if (_role == "off") { _rt.tflow = undefined; return; } // Back: no side effects
    _f.role  = _role;
    _f.stage = "route";
}

// No address or invite code saved: ask in the game's own text popup. Both sides need a code: the relay keys the connection
// on it (RelayProtocol.KeyFor), so a host without one and a joiner with one never match.
function mt_title_route(_f) {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    if (_f.role == "join") {
        var _ip = string(_rt.host_ip);
        if (!_f.asked_ip && !mt_steam_enabled() && (_ip == "" || _ip == "127.0.0.1")) { // 127.0.0.1 is the untouched default
            _f.asked_ip = true;
            mt_title_ask(_f, "popup_host_ip", (_ip == "127.0.0.1") ? "" : _ip, mt_apply_ip);
            return;
        }
    }
    if (!_f.asked_code && string(_rt[$ "join_code"] ?? "") == "") {
        _f.asked_code = true;
        mt_title_ask(_f, (_f.role == "host") ? "popup_join_code_host" : "popup_join_code", "", mt_apply_join_code);
        return;
    }
    mt_set_role(_f.role);
    _rt.status_prev_hb = undefined;
    _rt.status_stale = 0;
    mt_status_refresh();
    _f.hb0 = is_struct(_rt.status_data) ? _rt.status_data[$ "hb"] : undefined; // a status file that never beats again is old, not live
    _f.fc = 0;
    _f.poll = MT_TITLE_POLL_FRAMES;
    var _text = mt_title_wait_state(_f).text;
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("title_coop")), ANCHOR.wrap_for_local(_text));
    var _back = _p.create_button(ANCHOR.wrap_for_local(mt_str("title_back")));
    _rt.inv_note = undefined; // an answer from an earlier page
    _rt.inv_wait = undefined; // and one still due for it (Back within the five seconds)
    if (_f.role == "host" && mt_steam_enabled()) { mt_title_invite_button(_p, _back); }
    _p.spawn();
    _f.popup  = _p;
    _f.shown  = _text;
    _f.body_h = _p.body.get_height();
    _f.stage  = "wait";
}

// Host with Play over Steam: "Invite a Steam friend" right of Back, the same list as in Settings > Co-op (MpInvite.gml). Back stays first
// (Esc / B, left); the page stays open under the list. Placed by hand: the game's +-40 px overlaps a label this long.
function mt_title_invite_button(_p, _back) {
    var _inv = _p.create_button(ANCHOR.wrap_for_local(mt_str("row_invite_friend")), mp_invite_open, [], undefined, undefined, false, false);
    var _gap = 8;
    var _wb  = _back.get_width();
    var _wi  = _inv.get_width();
    _back.set_x(-(_wi + _gap) div 2);
    _inv.set_x((_wb + _gap) div 2);
    _p.backplate.set_width(max(_p.backplate.get_width(), _wb + _gap + _wi + 24));
}

function mt_title_ask(_f, _title_key, _start, _apply) {
    _f.stage    = "ask";
    _f.answered = false;
    _f.closed   = 0;
    _f.popup = text_input_popup(ANCHOR.wrap_for_local(mt_str(_title_key)), _start, 120, mt_title_answer, [_apply]);
    // B on the pad or a click outside close it (the name box forbids that; here one wrong click must have a way out); Esc is
    // read in the ask stage. The popup's own Await link skips the callback only for an empty box: a box closed with text
    // in it (click outside, B) counts as confirmed.
    _f.popup.manual_exit_listening = true;
}

// The text popup passes the text first, then our argument.
function mt_title_answer(_text, _apply) {
    var _f = __mt_runtime()[$ "tflow"];
    if (_f == undefined) { return; }
    _apply(_text);
    _f.answered = true;
}

// What the waiting page says, from the relay's last status: { text, ready }. Ready: the partner is there. The relay status
// counts only once it reports our role (until then it may still show the last session).
function mt_title_wait_state(_f) {
    var _d     = __mt_runtime()[$ "status_data"];
    var _host  = (_f.role == "host");
    var _text  = mt_str(_host ? "title_wait_host" : "title_wait_join");
    var _ready = false;
    if (is_struct(_d) && _d[$ "role"] == _f.role && _d[$ "hb"] != _f[$ "hb0"]) {
        var _st    = _d[$ "state"];
        var _peers = _d[$ "peers"];
        if (!mt_is_number(_peers)) { _peers = 0; }
        if (_st == "connected" || (_st == "listening" && _peers > 0)) {
            // The joiner starts only once the host's world copy is here: the host's game answers a world request only inside
            // his world, so the copy arriving is the signal that he has started.
            if (_host || file_exists(mp_dir() + "/mp_apply_world")) {
                _ready = true;
                _text  = mt_str(_host ? "title_joined" : "title_connected");
            } else {
                _text = mt_str("title_wait_start");
            }
        } else if (_st == "error" && !_host && (_d[$ "detail"] == "unreachable" || _d[$ "detail"] == "unreachable_steam")) {
            // The normal case on the title: the host's game is open, they just have not chosen Open my farm yet. Still waiting, not failed.
            _text = mt_str(_d[$ "detail"] == "unreachable" ? "title_wait_open" : "title_wait_open_steam");
        } else if (_st == "error") {
            _text = mt_status_format(_d);
        }
    } else if (_f.fc > MT_TITLE_NO_RELAY) {
        _text = mt_str("status_relay_off");
    }
    return { text: _text, ready: _ready };
}

function mt_title_wait_tick(_f) {
    if (_f.popup.close_requested) { mt_title_cancel(); return; } // Back, Esc, B or a click outside
    // The friend list is open on top: only the top popup may be closed (PopupMenu on_close), and two popups draw interleaved
    // (lab 12.12.2026: this page's text ran through the list), so the page steps aside until the list is gone.
    if (!_f.popup.canvas.is_unlocked()) { _f.popup.canvas.set_alpha(0); _f.hid = true; return; }
    if (_f[$ "hid"] == true) { _f.hid = false; _f.popup.canvas.set_alpha(1); }
    _f.poll -= 1;
    if (_f.poll > 0) { return; }
    _f.poll = MT_TITLE_POLL_FRAMES;
    mt_status_refresh();
    if (_f.role == "host") { mp_invite_ack_tick(); } // MpInvite.gml; mt_frame does not run on the title
    var _s = mt_title_wait_state(_f);
    if (_f.role == "join") {
        mt_title_world_tick(_f);
        // She starts only on a host she has judged to run the same extension (a copy that is already here may be from another one);
        // after a mismatch the page keeps its text until she goes Back.
        if (_f[$ "bad"] != undefined) { _s = { text: _f.bad, ready: false }; }
        else if (_s.ready && _f[$ "host_ok"] != true) { _s = { text: mt_str("title_wait_start"), ready: false }; }
    }
    if (_s.ready) {
        _f.popup.close();
        _f.stage = "choose";
        return;
    }
    var _note = __mt_runtime()[$ "inv_note"];
    var _text = (_note == undefined) ? _s.text : _s.text + "\n\n" + _note;
    if (_text != _f.shown) {
        _f.shown = _text;
        _f.popup.body_text.set_text(_text);
        _f.popup.body.set_height(max(_f.body_h, _f.popup.body_text.measure().y + 12));
        _f.popup.refresh_backplate_height();
    }
}

// Joiner on the waiting page: the smallest state the host can judge (player_id, mver, ext, t; no ARI, the game is not in a world). His game
// answers a world request only after it has judged her ext (mp_world_tick); without a state from her both would wait for each other.
// "t" moves with every write, or the host does not trust the state (mp_state_is_stale).
function mt_title_write_state() {
    var _s = { player_id: mp_client_id(), mver: global[$ "mp_lab_mv"] ?? MT_VERSION, ext: mp_ext_id(), sv: 2, name: "", location_id: -1, x: 0, y: 0, path: [], whost: false, zz: true, t: ++global.mp_out_t }; // zz: true, the host must not wait for her at "Next Day" (mp_partner_lets_day_end)
    try { mp_chan_put_state(json_stringify(_s)); } catch (_e) { show_debug_message("[MT] title state not written: " + string(_e)); }
}

// Joiner on the waiting page: the verdict on the host's state in remote.json, as the world reads it (mp_read_state): true same ext, false another
// ext (a 4.x or 5.5.0 host sends none), undefined nothing to judge yet. A state whose counter has not moved is the file of the last session.
function mt_title_host_verdict(_f) {
    var _d = undefined, _raw = undefined;
    try { _raw = mp_chan_remote(); } catch (_e) { return undefined; }
    if (_raw == undefined) { return undefined; }
    try { _d = json_parse(_raw); } catch (_e) { return undefined; }
    var _all = is_struct(_d) ? _d[$ "players"] : undefined;
    if (!is_array(_all)) { return undefined; }
    for (var _i = 0; _i < array_length(_all); _i++) {
        var _s = _all[_i];
        if (!is_struct(_s) || string(_s[$ "player_id"]) == mp_client_id()) { continue; }
        if (mp_state_is_stale(_s)) { return undefined; }
        var _e = global.mp_seen_t[$ string(_s[$ "player_id"])];
        if (_s[$ "t"] != undefined && (_e == undefined || !_e.moved)) { return undefined; }
        _f.host_name = string(_s[$ "name"] ?? "");
        _f.host_wid  = string(_s[$ "wid"] ?? ""); // his farm (save id, MpMarriage.gml mp_world_id): only her guest save of it starts
        return mp_partner_same(_s);
    }
    return undefined;
}

// Joiner on the waiting page: ask the host's relay for the world again every few seconds (the file mp_resync, as in the world;
// mp_request_world_resync reads CALENDAR, which the title has not). Copies from before a lost link are dropped.
function mt_title_world_tick(_f) {
    var _d = __mt_runtime()[$ "status_data"];
    var _st = is_struct(_d) ? _d[$ "state"] : undefined;
    var _peers = is_struct(_d) ? _d[$ "peers"] : 0;
    if (!(_st == "connected" || (_st == "listening" && mt_is_number(_peers) && _peers > 0))) {
        var _old = mp_dir() + "/mp_apply_world";
        if (file_exists(_old)) { file_delete(_old); }
        _f.ask = MT_TITLE_ASK_FRAMES; // the relay's own request on connecting is the first ask
        return;
    }
    var _v = mt_title_host_verdict(_f);
    if (_v == false) { // another extension or mod version: no copy is taken (a late one too), the helper is let go once (as in the world, MpExt.gml)
        var _cp = mp_dir() + "/mp_apply_world";
        if (file_exists(_cp)) { file_delete(_cp); }
        if (_f[$ "bad"] == undefined) {
            var _n = _f[$ "host_name"] ?? "";
            _f.bad = mt_tr("ext_mismatch", [_n == "" ? mt_str("partner_unknown") : _n]);
            show_debug_message("[MT] title: host ext or version differs, ours is '" + mp_ext_id() + "|" + MT_VERSION + "'");
            mt_set_role("off");
        }
        return;
    }
    if (_v == true) { _f.host_ok = true; }
    mt_title_write_state();
    _f.ask -= MT_TITLE_POLL_FRAMES;
    if (_f.ask > 0) { return; }
    _f.ask = MT_TITLE_ASK_FRAMES;
    save_json_file(mp_dir() + "/mp_resync", {});
}

// Host: Continue (his Co-op host saves only: one loads at once, several are picked from the Load menu with only those), New Game,
// Load Game (every save; it is how a solo farm becomes a co-op farm), Back: the game's own labels, in the order of the title.
// Joiner: no choice, she starts by herself, with her newest Co-op guest save or a new game. If that start fails the stage comes back here
// with started set, and she gets the choice.
function mt_title_choose(_f) {
    mt_saves_filter_off(); // back from the host-only list (or a load that did not start); the joiner gets her guest saves back
    if (_f.role == "join" && !_f.started) {
        if (mt_fht_hold(_f)) { return; } // S49: her figure on the host decides her start (MpFarmhandTitle.gml, stage "fh")
        _f.started = true;
        // Her temporary save of this farm (S49), else her newest save that holds this host's farm (Co-op guest, same farm id); never her
        // newest solo farm, which the copy would replace, nor a guest save of another farm (12.12.2026: an old farm's save was played alone
        // when the host's copy never came). None: New Game (character creation, farm name locked to his), not Continue.
        var _snap = try_read_json_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, undefined, false); // his copy is here (wait page), its header names his farm
        var _h    = is_struct(_snap) ? _snap[$ "header"] : undefined;
        var _path = is_struct(_f[$ "fht"]) ? _f.fht.path : mt_saves_newest_guest(_f[$ "host_wid"] ?? "", (is_struct(_h) ? mp_world_farm_name(_h[$ "farm_name"]) : undefined) ?? "",
            _f[$ "host_name"] ?? "");
        if (_path != undefined) {
            _f.picked = true;
            _f.stage  = "go";
            _f.fc     = 0;
            _f.menu.enter_game(LoadState.Load(Setup.save_manager.manifest.get(_path)));
        } else {
            mt_title_go("misc_local/new_game");
        }
        return;
    }
    _f.stage  = "choosing";
    _f.picked = false;
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str(_f.role == "host" ? "title_joined" : "title_connected")), undefined);
    var _keys  = ["misc_local/continue", "misc_local/new_game", "misc_local/load_game"];
    var _saves = Setup.load_menu_data.count();
    var _hosts = (_f.role == "host") ? array_length(mt_saves_tagged("save_tag_host")) : 0;
    for (var _i = 0; _i < array_length(_keys); _i++) {
        if (_f.role == "host" && _keys[_i] == "misc_local/continue") { // the game's Continue is the newest save of any kind; here it is the newest Co-op host save
            if (_hosts > 0) { _mc.option(_keys[_i], mt_title_continue, []); }
            continue;
        }
        // Load Game is redundant only when Continue already loads the one save there is (host), or when there is just one (joiner).
        if (_keys[_i] == "misc_local/load_game" && _saves <= ((_f.role == "host" && _hosts == 0) ? 0 : 1)) { continue; }
        var _at = mt_title_find(_f.menu, _keys[_i]);
        if (_at != undefined && _at.node.unlocked) { _mc.option(_keys[_i], mt_title_go, [_keys[_i]]); }
    }
    _mc.option(ANCHOR.wrap_for_local(mt_str("title_back")), mt_title_cancel, []);
    _f.popup = _mc.popup;
}

// Host's Continue: his only Co-op host save loads at once; with several, the game's Load menu opens with just those.
function mt_title_continue() {
    var _f = __mt_runtime()[$ "tflow"];
    if (_f == undefined) { return; }
    _f.picked = true;
    var _hosts = mt_saves_tagged("save_tag_host");
    var _one = (array_length(_hosts) == 1) ? Setup.save_manager.manifest.get(_hosts[0].path) : undefined;
    if (_one != undefined) {
        _f.stage = "go";
        _f.fc    = 0;
        _f.menu.enter_game(LoadState.Load(_one));
    } else if (array_length(_hosts) == 1) {
        // the save is no longer in the manifest: drop its stale row, so the choice does not offer Continue again
        var _at = Setup.load_menu_data.find_lazy(_hosts[0]);
        if (_at != undefined) { Setup.load_menu_data.remove(_at); }
        _f.stage = "choose";
    } else if (array_length(_hosts) > 1) {
        mt_saves_filter_on(_hosts);
        mt_title_go("misc_local/load_game"); // no button: the choice comes back, which puts the full list back
    } else {
        _f.stage = "choose";
    }
}

// The same as a tap on the game's own button, so its checks and its load sequence run unchanged. The role stays as chosen.
function mt_title_go(_key) {
    var _f = __mt_runtime()[$ "tflow"];
    if (_f == undefined) { return; }
    _f.picked = true;
    var _at = mt_title_find(_f.menu, _key);
    // tap_node ignores the lock state; the game's own button would be locked (personal flag, not the canvas lock of our popups).
    if (_at == undefined || !_at.node.unlocked) { _f.stage = "choose"; return; }
    _f.stage = (_key == "misc_local/load_game") ? "load" : "go";
    _f.fc = 0;
    ANCHOR.tap_node(_at.node);
}

// Back from anywhere: Solo again, the relay goes idle (set_role writes the control file).
function mt_title_cancel() {
    var _rt = __mt_runtime();
    var _f  = _rt[$ "tflow"];
    _rt.tflow = undefined;
    mt_saves_filter_off();
    if (_f != undefined && _f.popup != undefined && !_f.popup.close_requested) { _f.popup.close(); }
    if (mt_role() != "off") { mt_set_role("off"); }
}

// ---------------------------------------------------------------- Co-op guest saves (user 12.12.2026)
// Her copy of the host's farm is played only while she joins him: hidden from Load Game and Continue outside Join a farm,
// refused when loaded anyway, and left for the title when the session ends in the world. Her own solo farms are untouched.

// Rows whose tag (same index in _tags) is not a Co-op guest save; _joining: every row. Order kept (newest first).
function mt_saves_visible(_rows, _tags, _joining) {
    var _out = [];
    for (var _i = 0; _i < array_length(_rows); _i++) {
        if (_joining || _tags[_i] != "save_tag_guest") { array_push(_out, _rows[_i]); }
    }
    return _out;
}

// A save with this tag may load now: a guest save only from the joiner's Co-op flow (_flow: the title flow or undefined).
function mt_guest_load_ok(_tag, _flow) {
    return _tag != "save_tag_guest" || (is_struct(_flow) && _flow[$ "role"] == "join");
}

// In the world: a guest save stays only in a join session, and only once the host's world copy is in and he was seen connected,
// or while both may still come (_wait: frames since loading ended without them). Later drops are the presence's (MpPresence.gml).
function mt_guest_stays(_adopted, _role, _ok, _wait) {
    if (_adopted != true) { return true; }
    return _role == "join" && (_ok == true || _wait <= MT_GUEST_COPY_FRAMES);
}

// The guest save to start for the host's farm (rows newest first; tags, farm ids and farm names at the same index): the newest
// with his farm id _wid, else the newest without a farm id (saved before 5.5.9) whose farm name is exactly his _name and whose stored
// host name (_hosts, "" = none stored) is not another player's than _host ("Mistgrove Farm" is the game's default); undefined if none.
function mt_guest_pick(_rows, _tags, _wids, _names, _hosts, _wid, _name, _host) {
    if (_wid != "") {
        for (var _i = 0; _i < array_length(_rows); _i++) {
            if (_tags[_i] == "save_tag_guest" && _wids[_i] == _wid) { return _rows[_i]; }
        }
    }
    if (_name == "") { return undefined; }
    for (var _j = 0; _j < array_length(_rows); _j++) {
        if (_tags[_j] != "save_tag_guest" || _wids[_j] != "" || _names[_j] != _name) { continue; }
        if (_hosts[_j] != "" && _host != "" && _hosts[_j] != _host) { continue; }
        return _rows[_j];
    }
    return undefined;
}

// The game's Continue loads the newest save of any kind (TitleMenu.gml:361); ours takes the newest of the list the title shows,
// so a guest save is never continued and only guest saves leave Continue locked (its own lock reads that list, TitleMenu.gml:369).
function mt_title_continue_hook(_menu) {
    _menu.mt_cont = false; // one try only
    var _at = mt_title_find(_menu, "misc_local/continue");
    if (_at == undefined) { return; }
    _at.node.set_tap_callback(function(_menu) {
        if (LOAD_SEQUENCE.is_active() || Setup.load_menu_data.is_empty()) { return; }
        var _b = Setup.save_manager.manifest.get(Setup.load_menu_data.get(0).path);
        if (_b != undefined) { _menu.enter_game(LoadState.Load(_b)); }
    }, [_menu], true);
    _menu.mt_cont = true;
}

// Title: false when the save is a guest save outside the joiner flow; then the notice comes and nothing is loaded or written.
function mt_title_guest_gate(_ls) {
    var _m = Setup.save_manager.manifest;
    var _keys = _m.keys();
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _b = _m.get(_keys[_i]);
        if (_b.loader != _ls.loader) { continue; }
        var _cache = {};
        var _tag = mt_save_tag({ path: _keys[_i], load_bundle: _b }, _cache);
        // Her own-farm backup shares the guest save's sidecar (adopted, role join): in the world it is not a guest save (mt_guest_off_tick).
        __mt_runtime().load_backup = (_tag == "save_tag_backup");
        if (mt_guest_load_ok(_tag, __mt_runtime()[$ "tflow"])) { return true; }
        var _d = _cache[$ mmapi_modsave_prefix(_keys[_i])];
        mmapi_log_info(MT_MOD, "title: guest save not loaded without Join a farm");
        mmapi_log_flush(MT_MOD);
        mt_guest_popup(is_struct(_d) ? _d[$ "host"] : undefined, "misc_local/ok", undefined);
        return false;
    }
    return true;
}

// "This is <host>'s co-op farm. Join <host> to play it." with one button (_button: a text key or wrapped text); _cb runs on every close (button, Esc, click outside).
function mt_guest_popup(_host, _button, _cb, _body = "guest_farm_body") {
    var _n = (is_string(_host) && _host != "") ? _host : mt_str("partner_unknown");
    var _n0 = (_body == "guest_nocopy_body" && _n == mt_str("partner_unknown")) ? mt_str("partner_unknown_cap") : _n; // starts the sentence
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("guest_farm_title")), ANCHOR.wrap_for_local(mt_tr(_body, [_n0, _n])));
    _p.create_button(_button);
    _p.close_callback = _cb;
    _p.spawn();
    return _p;
}

// Every frame (MpBoot): a guest save outside a join session (Solo, Host, version lock) or without the host's world copy shows the
// notice, then the title.
function mt_guest_off_tick() {
    var _rt = __mt_runtime();
    if (!instance_exists(obj_ari)) { return; }
    var _copy = global[$ "mp_copy_in"] == true;
    var _join = mt_role() == "join";
    if (_join && mp_partner_connected()) { _rt.guest_seen = true; } // a host who dropped while she loaded is never seen
    var _ok = _copy && _rt[$ "guest_seen"] == true;
    _rt.guest_wait = (_ok || !_join) ? 0 : (_rt[$ "guest_wait"] ?? 0) + 1; // counts from the first frame in the world
    var _adopted = global.mp_world_adopted == true && (_copy || _rt[$ "load_backup"] != true);
    if (_ok && _adopted) { mt_guest_keep_wid(); }
    if (mt_guest_stays(_adopted, mt_role(), _ok, _rt.guest_wait) || _rt[$ "guest_out"] == true) { return; }
    if (mp_presence_blocked()) { return; }
    _rt.guest_out = true; // once; the title starts over (mt_title_attach)
    var _pn = is_struct(global[$ "mp_partner"]) ? global.mp_partner[$ "name"] : undefined;
    mt_guest_popup((is_string(_pn) && _pn != "") ? _pn : global[$ "mp_guest_host"], ANCHOR.wrap_for_local(mt_str("closed_back")), mt_guest_leave,
        _join ? "guest_nocopy_body" : "guest_farm_body"); // joined, but his world copy (or he) never came
}

// A guest save picked by its farm name (before 5.5.9 none had an id) gets the host's farm id in its sidecar at once, so the id
// rule holds from now on (MpMenu mt_modsave_write, the file next to the save). It also takes this session's flags (hown) a little ahead
// of her next save; a quit before that keeps her old shared hearts as her own, which is what the migration gives her anyway.
function mt_guest_keep_wid() {
    var _w = mp_world_id();
    if (_w == "" || _w == (global[$ "mp_guest_wid"] ?? "")) { return; }
    global.mp_guest_wid = _w;
    mt_modsave_write();
    mmapi_log_info(MT_MOD, "guest save: host farm id kept in its sidecar");
    mmapi_log_flush(MT_MOD);
}

// Back to the title, her own progress saved first like the day-start save (MpDay.gml). A host who came back after all keeps her
// in (the "can't reach" popup is closed then, which also runs this); a goodbye still counts as gone.
// No save before this host's world copy is in and he was seen connected (a New Game would become a solo farm, another farm's save would be written), nor while a chest slot change waits for his ack
// (her bag and his chest would both hold the items, as in mp_chest_save_tick): then she keeps her last save, as on any quit.
function mt_guest_leave() {
    var _rt = __mt_runtime();
    if (mt_role() == "join" && mp_partner_connected() && !mp_presence_state().bye && global[$ "mp_copy_in"] == true && _rt[$ "guest_seen"] == true) { return; }
    var _q = global.mp_ev_queue, _due = instance_exists(obj_ari) && global.mp_world_adopted == true && global[$ "mp_copy_in"] == true
        && _rt[$ "guest_seen"] == true;
    for (var _i = 0; _due && _i < array_length(_q); _i++) { if (_q[_i][$ "k"] == "cslot") { _due = false; } }
    if (_due) { mp_joiner_autosave(); }
    mt_title_exit();
}
