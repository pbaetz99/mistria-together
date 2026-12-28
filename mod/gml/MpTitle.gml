// Co-op in the title menu (docs/PLAN-TITLE-COOP.md): Co-op -> Open my farm / Join a farm -> waiting page -> Continue / New Game /
// Load Game -> in the game. The multiplayer frame hangs on Game begin_step and does not run on the title, so everything here
// is driven by one think callback on a node under the title canvas (mt_title_attach).

#macro MT_TITLE_COOP_KEY    "misc_local/mp_title_coop"
#macro MT_TITLE_POLL_FRAMES 15   // status file read on the waiting page
#macro MT_TITLE_NO_RELAY    180  // frames without a matching relay status before the page says the helper is off
#macro MT_TITLE_GO_FRAMES   30   // quiet frames after Continue / New Game before the choice comes back (the save did not load)
#macro MT_TITLE_ASK_FRAMES 1620 // joiner: frames between asks for the host's world (a lost ask; his relay keeps one his game has not taken and answers later asks with that world)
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
    // mt_frame does not run here: without this its first world frame counts the title and the load as one frame (host 15.12.2026: 30 s, 19 min)
    _rt.pf_last = undefined; _rt.pf_at = undefined; // pf_at: the first perf take after it would spread its rates over the title too
    mp_diag_state().start = undefined; // and the diag's quiet time after the role came on starts again (MpDiag.gml mp_diag_feed)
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
    mt_text_popup_tick(); // code boxes of the lobby's Options and of an invitation (MpMenu.gml): mt_frame does not run on the title
    var _f  = _rt[$ "tflow"];
    // A Steam invitation reaches her on the title too (MpInvite.gml), on the bare main screen only: not over Settings, Load Game or a loading save.
    if (_f == undefined && mt_role() == "off" && _menu.menu_target == Menu.Title && _menu.top_menu == undefined && !LOAD_SEQUENCE.is_active()) {
        _rt.tmenu = _menu;
        mp_invite_off_tick(true);
    }
    mp_diag_arm_tick(); // the consent question's yes opens after a moment (MpDiag.gml)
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
        case "choosing": // Esc, B or a click outside the choice: the host goes back into his lobby (LB9)
            if (_f.popup.close_requested && !_f.picked) { mt_title_lobby_back(); }
            break;
        case "go": // Continue / New Game: the load sequence takes over. If it never starts (bad save), ask again.
            if (LOAD_SEQUENCE.is_active() || ANCHOR.popup_is_open()) { _f.fc = 0; }
            else if (_f.fc > MT_TITLE_GO_FRAMES) { _f.stage = "choose"; }
            break;
        case "full": // mt_title_full: Back, Esc, B or a click outside
            if (_f.popup.close_requested) { mt_title_cancel(); }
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
// Version order (same rule in native/net/update.c mp_update_ver_newer and ext-kit version_tuple): the numbers of each dot part
// before the first "-", then a version without "-" above its pre-releases, then the pre-release numbers ("beta2" > "beta1.1").
function mt_ver_newer(_a, _b) {
    var _pa = string_pos("-", _a), _pb = string_pos("-", _b);
    var _c = mt_ver_cmp(_pa > 0 ? string_copy(_a, 1, _pa - 1) : _a, _pb > 0 ? string_copy(_b, 1, _pb - 1) : _b, true);
    if (_c != 0) { return _c > 0; }
    if (_pa == 0 || _pb == 0) { return _pa == 0 && _pb > 0; }
    return mt_ver_cmp(string_delete(_a, 1, _pa), string_delete(_b, 1, _pb), false) > 0;
}

// -1, 0 or 1 over the digits of each dot part; _core: the first part 1 counts as 1000
function mt_ver_cmp(_a, _b, _core) {
    var _x = string_split(_a, "."), _y = string_split(_b, ".");
    var _n = max(array_length(_x), array_length(_y));
    for (var _i = 0; _i < _n; _i++) {
        var _p = (_i < array_length(_x)) ? real(string_digits(_x[_i]) == "" ? "0" : string_digits(_x[_i])) : 0;
        var _q = (_i < array_length(_y)) ? real(string_digits(_y[_i]) == "" ? "0" : string_digits(_y[_i])) : 0;
        // shortcut: the 1.0 line (1.0.0-dev, 1.0.0) follows the 5.5 line, so a leading 1 counts as 1000; 2 to 4 never existed, revisit at 2.0.
        if (_core && _i == 0) { if (_p == 1) { _p = 1000; } if (_q == 1) { _q = 1000; } }
        if (_p != _q) { return _p > _q ? 1 : -1; }
    }
    return 0;
}

// The download's progress in the row above the version line (AP-56: a ready update only in its window). Pure but for mt_tr.
function mt_title_update_line(_u) {
    if (!is_struct(_u) || _u[$ "state"] != "downloading") { return ""; }
    return mt_tr("title_update_progress", [string(clamp(floor(real(_u[$ "progress"] ?? 0)), 0, 100))]);
}

// The relay's update state on the title (mp_update.json, read every MP_UPDATE_POLL_US): the download in the corner (mt_title_update_line),
// and the "Update ready" window at each visit and every 30 minutes (AP-53, mp_update_ready_popup). In the world MpPresence.gml shows it.
function mt_title_update_tick(_menu) {
    var _rt  = __mt_runtime();
    var _now = get_timer();
    if (_now - (_rt[$ "tupd_t"] ?? -MP_UPDATE_POLL_US) < MP_UPDATE_POLL_US) { return; }
    _rt.tupd_t = _now;
    var _u = mt_updates_enabled() ? try_read_json_file(mp_dir() + "/mp_update.json", undefined, false) : undefined; // off: no line, no window
    var _state = is_struct(_u) ? _u[$ "state"] : undefined;
    var _line = mt_title_update_line(_u);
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
    if (_state != "staged" || !is_real(_u[$ "seq"]) || _u[$ "version"] == MT_VERSION) { return; } // this version already runs: a stale "staged" (Windows 2.1 helper) asks for nothing
    if (_menu.menu_target != Menu.Title || _menu.top_menu != undefined || _rt[$ "tflow"] != undefined
        || ANCHOR.popup_is_open() || LOAD_SEQUENCE.is_active()) { return; }
    // AP-53: at each visit of the title (this menu is new after every return to it), else every 30 minutes (MpPresence.gml)
    if (!mp_update_remind_due(_u.seq, mp_update_seen(_rt)[$ "staged"], _rt[$ "upd_pop_at"], _now, _menu[$ "mt_upd_pop"] != _u.seq)) { return; }
    _menu.mt_upd_pop = _u.seq;
    mp_update_ready_popup(_u, _u.seq, true);
}

// ---------------------------------------------------------------- the flow

function mt_title_pick_label(_item) {
    if (_item == "host") { return mt_str("role_host"); }
    if (_item == "join") { return mt_str("role_join"); }
    return mt_str("title_back");
}

function mt_title_flow(_menu) {
    return { stage: "pick", menu: _menu, role: "", fc: 0, popup: undefined, answered: false, closed: 0, asked_ip: false, asked_code: false,
             poll: 0, shown: "", body_h: 0, picked: false, hb0: undefined, ask: MT_TITLE_ASK_FRAMES, started: false, asked_diag: false };
}

function mt_title_coop_tap(_menu) {
    var _rt = __mt_runtime();
    if (_rt[$ "tflow"] != undefined) { return; }
    var _f = mt_title_flow(_menu);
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

// "Join" in a Steam invitation on the title (MpInvite.gml mp_invite_accept): the join flow from the route, so her lobby page opens; the role
// is set there, after the accept. One click: the invitation's key stands in for the invite code.
function mt_title_join_invited() {
    var _rt = __mt_runtime();
    var _m  = _rt[$ "tmenu"];
    if (_m == undefined || _rt[$ "tflow"] != undefined) { return false; }
    var _f = mt_title_flow(_m);
    _f.role  = "join";
    _f.stage = "route";
    _rt.tflow = _f;
    return true;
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
    var _code = string(_rt[$ "join_code"] ?? "");
    if (!_f.asked_code && mt_title_wants_code(_f.role, _code, _rt[$ "invite"], (_rt[$ "code_refused"] == true) ? "wrong_code" : "")) {
        _f.asked_code = true;
        _rt.code_refused = false;
        mt_title_ask(_f, (_f.role == "host") ? "popup_join_code_host" : "popup_join_code", (_code == "") ? "" : _code, mt_apply_join_code);
        return;
    }
    if (!_f.asked_diag && mp_diag_consent() == undefined) { _f.asked_diag = true; mp_diag_ask(); return; } // E25: asked once, at the first co-op start (MpDiag.gml)
    mt_set_role(_f.role);
    var _lt = global[$ "mp_lobby_title"];
    if (!is_struct(_lt) || _lt.role != _f.role) { mt_lobby_title_open(_f.role); } // back from the choice (LB9) it is the same lobby
    _rt.status_prev_hb = undefined;
    _rt.status_stale = 0;
    mt_status_refresh();
    _f.hb0 = is_struct(_rt.status_data) ? _rt.status_data[$ "hb"] : undefined; // a status file that never beats again is old, not live
    _f.fc = 0;
    _f.poll = MT_TITLE_POLL_FRAMES;
    var _text = mt_title_wait_state(_f).text;
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("title_coop")), ANCHOR.wrap_for_local(_text));
    mt_lobby_widen(_p); // the game's 180 px popup wraps the relay's status lines and is too narrow for four buttons
    var _back = _p.create_button(ANCHOR.wrap_for_local(mt_str("title_back")));
    _rt.inv_note = undefined; // an answer from an earlier page
    _rt.inv_wait = undefined; // and one still due for it (Back within the five seconds)
    mt_lobby_buttons(_f, _p, _back); // Start game and Options, or I'm ready (MpLobbyUi.gml)
    _p.spawn();
    _f.popup  = _p;
    _f.shown  = _text;
    _f.body_h = _p.body.get_height();
    _f.stage  = "wait";
}

// The code box on the way in: no code yet, or (joiner) the host refused hers last time, which the title had no other place to fix
// (AP-43). An accepted invitation carries its own key.
function mt_title_wants_code(_role, _code, _invite, _detail) {
    if (_role == "join" && mt_is_number(_invite)) { return false; }
    return _code == "" || (_role == "join" && _detail == "wrong_code");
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
        if (_st == "connected") { __mt_runtime().code_refused = false; } // in: the next Join a farm need not ask for the code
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
            if (!_host && _d[$ "detail"] == "wrong_code") { __mt_runtime().code_refused = true; } // Back and Join a farm ask for the code again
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
    // The joiner's Rules list is only to read: the join goes on under it (lab 25.12.2026: with the list open she asked for no farm and stayed out).
    var _under = !_f.popup.canvas.is_unlocked();
    if (_under) {
        _f.popup.canvas.set_alpha(0);
        _f.hid = true;
        if (_f[$ "rules"] == undefined || _f.rules.close_requested) { return; }
    } else if (_f[$ "hid"] == true) { _f.hid = false; _f.popup.canvas.set_alpha(1); }
    _f.poll -= 1;
    if (_f.poll > 0) { return; }
    _f.poll = MT_TITLE_POLL_FRAMES;
    mt_status_refresh();
    if (_f.role == "host") { mp_invite_ack_tick(); } // MpInvite.gml; mt_frame does not run on the title
    var _s = mt_title_wait_state(_f);
    var _l = global[$ "mp_lobby_title"];
    var _lobby = is_struct(_l) && (_f.role == "host" || (_l.st != "seek" && _l.st != "legacy")); // her lobby shows once she read his block
    if (is_struct(_l) && _l.st == "removed") {
        if (_under) { _f.rules.close(); } else { mt_lobby_removed(); }
        return;
    }
    if (_f.role == "join") {
        mp_invite_join_tick(); // MpInvite.gml: an invitation accepted in Steam while she waits here
        mt_title_world_tick(_f);
        // She starts only on a host she has judged to run the same extension (a copy that is already here may be from another one), and
        // only on a copy of this lobby once he started (LB13); after a mismatch the page keeps its text until she goes Back.
        if (_f[$ "bad"] != undefined) { _s = { text: _f.bad, ready: false }; _lobby = false; }
        else if (_s.ready && (_f[$ "host_ok"] != true || !mt_lobby_copy_ok(_l))) { _s = { text: mt_str("title_wait_start"), ready: false }; }
    }
    if (_under) {
        if (_s.ready) { _f.rules.close(); } // then the page itself, with its next poll
        return;
    }
    // The host goes on only with Start game (mt_lobby_start_tap); without a lobby (lab) as before.
    if (_s.ready && (_f.role == "join" || !is_struct(_l))) {
        _f.popup.close();
        _f.stage = "choose";
        return;
    }
    var _text = _s.text;
    var _ps = is_struct(_l) ? mt_lobby_page_state(_l) : undefined;
    if (_ps != undefined) { mt_lobby_buttons_tick(_f, _l, _ps); } // also before her lobby shows: Ready stays locked until his block is here
    if (_lobby) {
        // The relay's own trouble (no code, port busy, Steam off, invite only) stays visible under the host's lobby.
        _text = _ps.text + ((_f.role == "host" && !_s.ready && _s.text != mt_str("title_wait_host")) ? "\n\n" + _s.text : "");
        var _bad = __mt_runtime()[$ "tl_bad"]; // host: her mod or extension differs (mt_lobby_tick)
        if (_f.role == "host" && _bad != undefined) { _text += "\n\n" + _bad; }
    } else if (_f.role == "join" && __mt_runtime()[$ "tl_note"] == "closed") {
        _text = mt_str("lobby_closed") + "\n\n" + _text;
    }
    if (_f.role == "join" && _f[$ "eod"] == true && _f[$ "bad"] == undefined) { _text = mt_title_eod_text(_f); }
    var _note = __mt_runtime()[$ "inv_note"];
    _text = (_note == undefined) ? _text : _text + "\n" + _note; // one line, no blank: the page must fit the screen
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
    // ti 1: a title state (MpLobby.gml mt_lobby_is_title). A new host never counts it as a partner and, in his title lobby, never takes it for an
    // older build (mt_lobby_peer_is_old would keep him quiet, and she would wait in seek for his block for ever); an older host ignores the field.
    var _s = { player_id: mp_client_id(), mver: global[$ "mp_lab_mv"] ?? MT_VERSION, ext: mp_ext_id(), sv: 2, name: "", location_id: -1, x: 0, y: 0, path: [], whost: false, zz: true, ti: 1, t: ++global.mp_out_t }; // zz: true, the host must not wait for her at "Next Day" (mp_partner_lets_day_end)
    try { mp_chan_put_state(json_stringify(_s)); } catch (_e) { show_debug_message("[MT] title state not written: " + string(_e)); }
}

// Joiner on the waiting page: the verdict on the host's state in remote.json, as the world reads it (mp_read_state): true same ext, false another
// ext (a 4.x or 5.5.0 host sends none), undefined nothing to judge yet. A state whose counter has not moved is the file of the last session.
function mt_title_host_verdict(_f) {
    _f.host_state = undefined; // a stale state or one that has not moved must not keep his zz (end of day) alive for ever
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
        _f.host_state = _s; // what differs, for the page (mp_mismatch_text)
        return mp_partner_same(_s);
    }
    return undefined;
}

// The host's state says he is on the end-of-day screen (zz): his game has no player there and writes no world copy (lab 16.12.2026).
function mt_host_at_eod(_s) {
    return is_struct(_s) && _s[$ "zz"] == true;
}

// Joiner, title: hold (host at his end of day: no ask, no try counted), now (he just left it: ask at once), go (as before).
function mt_title_eod_gate(_was, _zz) {
    if (_zz) { return "hold"; }
    return (_was == true) ? "now" : "go";
}

// World, joiner: frames since loading ended without the host's copy. His end of day restarts the count (he cannot answer; the window
// "farm didn't arrive" would freeze her day change, lab 16.12.2026). _busy: a window or scene of hers holds the copy up (mp_world_tick), the
// count stands still (lab wedday12: the wedding photo open for over a minute ended in the title).
function mt_guest_wait_next(_wait, _ok, _join, _host_eod, _busy = false) {
    if (_ok || !_join || _host_eod) { return 0; }
    return _busy ? _wait : _wait + 1;
}

function mt_title_eod_text(_f) {
    var _n = string(_f[$ "host_name"] ?? "");
    return mt_tr("title_host_eod", [_n != "" ? _n : mt_str("partner_unknown_cap")]);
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
        _f.eod = false; _f.zz_was = false; _f.host_state = undefined; // no end-of-day text over the link's own texts
        return;
    }
    var _v = mt_title_host_verdict(_f);
    if (_v == false) { // another extension or mod version: no copy is taken (a late one too), the helper is let go once (as in the world, MpExt.gml)
        var _cp = mp_dir() + "/mp_apply_world";
        if (file_exists(_cp)) { file_delete(_cp); }
        if (_f[$ "bad"] == undefined) {
            _f.bad = mp_mismatch_text(_f.host_state, _f[$ "host_name"] ?? "");
            mp_mismatch_log(_f.host_state, "title");
            mt_set_role("off");
        }
        return;
    }
    if (_v == true) { _f.host_ok = true; }
    // Her lobby state (MpLobbyUi.gml) says all this once she has a block or a hello to send; two writers would take turns in out.json.
    var _l = global[$ "mp_lobby_title"];
    if (!is_struct(_l) || ((_l.st == "seek" || _l.st == "legacy") && mt_lobby_copy_sid() < 1)) { mt_title_write_state(); }
    var _zz = mt_host_at_eod(_f[$ "host_state"]);
    var _g = mt_title_eod_gate(_f[$ "zz_was"], _zz);
    _f.zz_was = _zz;
    _f.eod = _zz; // the page says so (mt_title_wait_tick)
    if (_g == "hold") { return; }
    if (_g == "now") { _f.ask = 0; }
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
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str(_f.role != "host" ? "title_connected" : (mt_fht_linked(__mt_runtime()[$ "status_data"]) ? "title_joined" : "lobby_hint_alone"))), undefined);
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
    _mc.option(ANCHOR.wrap_for_local(mt_str("title_back")), mt_title_lobby_back, []);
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

// Game 1.0.9 has a save limit its New Game button enforces (TitleMenu.gml:374, native vault_can_start_new_game; the PC build did not refuse with
// 45 farms in lab 12, the wording is a console's). The lab switch global.mp_lab_vault_full forces the answer. 1.0.8 has neither function nor text.
function mt_vault_full() {
    if (typeof(global[$ "mp_lab_vault_full"]) == "bool") { return global.mp_lab_vault_full; }
    if (!local_has_translation(local_language(), "misc_local/save_data_full")) { return false; }
    return vault_can_start_new_game() == false;
}

// A joiner whose start is New Game with a full list: the game's popup would show and the choice come back with the host still waiting.
// Say it here, let go of the host (role off) and wait for Back; loading a guest save is not New Game and is not stopped.
function mt_title_full(_f) {
    _f.popup = popup_creator(ANCHOR.wrap_for_local(mt_str("title_coop")), ANCHOR.wrap_for_local(mt_str("title_save_full")));
    _f.popup.create_button(ANCHOR.wrap_for_local(mt_str("title_back")));
    _f.popup.spawn();
    _f.stage = "full";
    if (mt_role() != "off") { mt_set_role("off"); }
    mmapi_log_info(MT_MOD, "title: the save list is full, New Game would be refused by the game, no start");
    mmapi_log_flush(MT_MOD);
}

// The same as a tap on the game's own button, so its checks and its load sequence run unchanged. The role stays as chosen.
function mt_title_go(_key) {
    var _f = __mt_runtime()[$ "tflow"];
    if (_f == undefined) { return; }
    if (_key == "misc_local/new_game" && mt_vault_full()) { mt_title_full(_f); return; }
    _f.picked = true;
    var _at = mt_title_find(_f.menu, _key);
    // tap_node ignores the lock state; the game's own button would be locked (personal flag, not the canvas lock of our popups).
    if (_at == undefined || !_at.node.unlocked) { _f.stage = "choose"; return; }
    _f.stage = (_key == "misc_local/load_game") ? "load" : "go";
    _f.fc = 0;
    ANCHOR.tap_node(_at.node);
}

// Host: Back (Esc, B) in the choice of save goes back into his lobby, same lobby, same role (LB9); everyone else: mt_title_cancel.
function mt_title_lobby_back() {
    var _rt = __mt_runtime();
    var _f  = _rt[$ "tflow"];
    var _l  = global[$ "mp_lobby_title"];
    if (_f == undefined || _f.role != "host" || !is_struct(_l)) { mt_title_cancel(); return; }
    mt_saves_filter_off();
    global.mp_lobby_title = mt_lobby_step(_l, { t: "back" });
    if (_f.popup != undefined && !_f.popup.close_requested) { _f.popup.close(); }
    _f.stage = "route";
}

// Back from anywhere: Solo again, the relay goes idle (set_role writes the control file).
function mt_title_cancel() {
    var _rt = __mt_runtime();
    var _f  = _rt[$ "tflow"];
    _rt.tflow = undefined;
    mt_lobby_title_close(); // no title state stays out for the other side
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
    var _ps = global[$ "mp_partner"];
    _rt.guest_wait = mt_guest_wait_next(_rt[$ "guest_wait"] ?? 0, _ok, _join, mt_host_at_eod(_ps), mp_world_game_is_busy()); // counts from the first frame in the world
    var _adopted = global.mp_world_adopted == true && (_copy || _rt[$ "load_backup"] != true);
    if (_ok && _adopted) { mt_guest_keep_wid(); }
    if (mt_guest_stays(_adopted, mt_role(), _ok, _rt.guest_wait) || _rt[$ "guest_out"] == true) { return; }
    if (mp_presence_blocked()) { return; }
    _rt.guest_out = true; // once; the title starts over (mt_title_attach)
    mmapi_log_info(MT_MOD, "guest save: back to the title (role " + mt_role() + ", copy " + string(_copy) + ", host seen " + string(_rt[$ "guest_seen"] == true) + ", adopted " + string(_adopted) + ", wait " + string(_rt.guest_wait) + ")");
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
