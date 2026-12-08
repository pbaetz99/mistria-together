#macro DEULO_MP_MOD            "deulo_multiplayer"
#macro DEULO_MP_CONFIG_VERSION 1
#macro DEULO_MP_CATEGORY       "multiplayer"
#macro DEULO_MP_ROW            33
#macro DEULO_MP_NOTE_ROW       24
#macro DEULO_MP_STATUS_ROW     52   // label line plus up to three lines of status hint
#macro DEULO_MP_BOND_ROW       34   // label line plus up to two lines of bond text

#macro DEULO_MP_STATUS_READ_FRAMES 15
#macro DEULO_MP_STATUS_STALE_MAX   6
#macro DEULO_MP_UNFOCUS_FRAMES     30

function deulo_mp_is_number(_value) {
    var _t = typeof(_value);
    return _t == "number" || _t == "int32" || _t == "int64";
}

function deulo_multiplayer_config_ensure_loaded() {
    var _rt = __deulo_multiplayer_runtime();
    if (_rt.config_loaded) { return; }

    var _src = mmapi_config_read_valid(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION);

    var _ip = _src[$ "host_ip"];
    if (!is_string(_ip) || _ip == "") { _ip = "127.0.0.1"; }

    var _port = _src[$ "port"];
    if (!deulo_mp_is_number(_port)) { _port = 7777; }
    _port = floor(real(_port));
    if (_port < 1 || _port > 65535) { _port = 7777; }

    var _sync_world = _src[$ "sync_world"];
    if (typeof(_sync_world) != "bool") { _sync_world = true; }

    var _sync_interval = _src[$ "sync_interval"];
    if (!deulo_mp_is_number(_sync_interval)) { _sync_interval = 3; }
    _sync_interval = floor(real(_sync_interval));
    if (_sync_interval < 1)  { _sync_interval = 1; }
    if (_sync_interval > 30) { _sync_interval = 30; }

    var _code = _src[$ "join_code"];
    if (!is_string(_code)) { _code = ""; }
    _code = string_trim(_code);

    // New key steam2: Play over Steam is on by default since 07.12.2026. Older builds wrote steam: false into every config; the old key
    // is no longer read and drops on the next write, so each existing config switches on once and the player's own choice counts after that.
    var _steam = _src[$ "steam2"];
    if (typeof(_steam) != "bool") { _steam = true; }

    var _show_status = _src[$ "show_status"];
    if (typeof(_show_status) != "bool") { _show_status = true; }

    // Key npc_sync3: the loaders of 5.2-beta4 to 4.7 wrote npc_sync (true) and npc_sync2 (false) into every config without anyone choosing it,
    // so neither is read any more and both drop on the next write. Missing = on (stress test passed 07.12.2026); only a saved false switches it off.
    var _npc_sync = _src[$ "npc_sync3"];
    if (typeof(_npc_sync) != "bool") { _npc_sync = true; }

    var _diag = _src[$ "diag_reports"];
    if (typeof(_diag) != "bool") { _diag = true; } // debug reports to the relay (MpDiag.gml); config key only, no menu row

    var _cfg = { host_ip: _ip, port: _port, join_code: _code, sync_world: _sync_world, sync_interval: _sync_interval, steam2: _steam, show_status: _show_status, npc_sync3: _npc_sync, diag_reports: _diag };
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _cfg);

    var _iid    = "";
    var _idfile = CONFIG_DIRECTORY + "/momi_mp_id.json";
    if (file_exists(_idfile)) {
        var _idd = try_read_json_file(_idfile, undefined, false);
        if (is_struct(_idd) && _idd[$ "id"] != undefined) { _iid = string(_idd.id); }
    }

    _rt.config        = _cfg;
    _rt.host_ip       = _ip;
    _rt.port          = _port;
    _rt.join_code     = _code;
    _rt.steam         = _steam;
    _rt.show_status   = _show_status;
    _rt.sync_world    = _sync_world;
    _rt.sync_interval = _sync_interval;
    _rt.npc_sync      = _npc_sync;
    _rt.diag_reports  = _diag;
    _rt.role          = "off";
    _rt.instance_id   = deulo_mp_sanitize_instance(_iid);
    // Same gate as the MMAPI debug agent (mmapi_debug.gml:169-170): only the test lab turns it on.
    _rt.lab           = (mmapi_config_get(mmapi_config_load("mmapi"), "debug_enabled", false) == true);
    _rt.config_loaded = true;

    mmapi_log_info(DEULO_MP_MOD,
        "config loaded; host_ip=" + string(_ip) + " port=" + string(_port));
    mmapi_log_flush(DEULO_MP_MOD);
}

function deulo_mp_role() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    var _r = _rt[$ "role"];
    if (_r == undefined) { return "off"; }
    return _r;
}

function deulo_mp_role_label(_role) {
    if (_role == "host") { return deulo_mp_str("role_host"); }
    if (_role == "join") { return deulo_mp_str("role_join"); }
    return deulo_mp_str("role_off");
}

function deulo_mp_sync_world_enabled() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    return (_rt[$ "sync_world"] != false);
}

function deulo_mp_toggle_sync_world() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    _rt.sync_world        = !deulo_mp_sync_world_enabled();
    _rt.config.sync_world = _rt.sync_world;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
}

// Co-op over Steam instead of address and port (the relay finds the partner among your Steam friends).
function deulo_mp_steam_enabled() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    return (_rt[$ "steam"] == true);
}

function deulo_mp_toggle_steam() {
    var _rt = __deulo_multiplayer_runtime();
    _rt.steam         = !deulo_mp_steam_enabled();
    _rt.config.steam2 = _rt.steam;
    _rt.invite       = undefined; // a Steam invitation is over once she picks a route herself (an expired one kept the relay failing)
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
    deulo_mp_write_control();
    deulo_mp_menu_refresh();
}

// The partner's connection in the HUD (MpPresence.gml), on by default.
function deulo_mp_indicator_enabled() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    return (_rt[$ "show_status"] != false);
}

function deulo_mp_toggle_indicator() {
    var _rt = __deulo_multiplayer_runtime();
    _rt.show_status        = !deulo_mp_indicator_enabled();
    _rt.config.show_status = _rt.show_status;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
}

function deulo_mp_sync_interval() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    var _v = _rt[$ "sync_interval"];
    if (!deulo_mp_is_number(_v) || _v < 1) { return 3; }
    return _v;
}

// Villagers the same on both screens (MpNpc.gml). The host simulates them, so its switch counts (config key npc_sync3, on unless
// set to false; row in the Co-op tab); the joiner follows the host's "nsy" (MpManager.gml) and turns off with it at once.
function deulo_mp_npc_sync_enabled() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    if (_rt.role == "join") { var _p = global[$ "mp_partner"]; return (is_struct(_p) && _p[$ "nsy"] == true); }
    return (_rt[$ "npc_sync"] == true);
}

// Host only. Off: the next sync tick lets holds go and ends the following (mp_npc_stop), her villagers walk their own plan again.
function deulo_mp_toggle_npc_sync() {
    if (deulo_mp_role() != "host") { return; }
    var _rt = __deulo_multiplayer_runtime();
    _rt.npc_sync         = !deulo_mp_npc_sync_enabled();
    _rt.config.npc_sync3 = _rt.npc_sync;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
}

// Diag reports on (config key diag_reports, default true): MpDiag.gml. No menu row.
function deulo_mp_diag_enabled() {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    return (_rt[$ "diag_reports"] != false);
}

function deulo_mp_apply_interval(_text) {
    var _rt = __deulo_multiplayer_runtime();
    var _n  = deulo_mp_parse_port(_text);
    if (_n == undefined || _n < 1 || _n > 30) {
        mmapi_log_warn(DEULO_MP_MOD, "sync interval must be 1-30; left unchanged");
        mmapi_log_flush(DEULO_MP_MOD);
        return;
    }
    _rt.sync_interval        = _n;
    _rt.config.sync_interval = _n;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
}

function deulo_mp_write_control() {
    var _rt = __deulo_multiplayer_runtime();
    // A rewrite of unchanged settings leaves the relay running (it restarts only on real changes), so queued events stay.
    var _key = deulo_mp_role() + "|" + string(_rt[$ "join_code"] ?? "");
    if (_key != _rt[$ "control_key"]) { mp_events_reset(); }
    _rt.control_key = _key;
    _rt.control_seq = ((_rt[$ "control_seq"] == undefined) ? 0 : _rt.control_seq) + 1;
    var _ctrl = {
        mode: deulo_mp_role(),
        ip:   string(_rt.host_ip),
        port: _rt.port,
        join_code: string(_rt[$ "join_code"] ?? ""),
        steam: deulo_mp_steam_enabled(),
        diag: deulo_mp_diag_enabled(), // the relay's report sender (DiagReporter) reads this
        seq:  _rt.control_seq,
    };
    // An invitation accepted over Steam: the relay joins with the invitation's key (MpInvite.gml).
    if (_ctrl.mode == "join" && deulo_mp_is_number(_rt[$ "invite"])) { _ctrl.invite = _rt.invite; }
    save_json_file(mp_dir() + "/mp_control.json", _ctrl);
    mmapi_log_info(DEULO_MP_MOD,
        "control -> " + _ctrl.mode + " " + _ctrl.ip + ":" + string(_ctrl.port)
        + " (seq " + string(_ctrl.seq) + ")");
    mmapi_log_flush(DEULO_MP_MOD);
}

// _restoring: the role comes back with a loaded save. No backup save then (the save is on disk already,
// and loading must not show a save toast); the first world taken over needs no backup either.
function deulo_mp_set_role(_new_role, _restoring = false) {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    var _old_role = deulo_mp_role();
    if (_new_role == _old_role) {

        deulo_mp_write_control();
        return;
    }
    // Solo while the partner is here: say goodbye first, so she hears "left" / "closed the farm" and not "Lost connection"
    // (as Back to title does); mp_presence_poll switches once the relay had its turn.
    if (_new_role == "off" && !_restoring && _rt[$ "quit_solo"] != true && instance_exists(obj_ari) && mp_partner_connected()) {
        _rt.quit_solo = true;
        mp_presence_say_bye(_old_role == "host");
        return;
    }

    // The frame no longer runs mp_bed_wait_tick once the role is off, and the Dummy state has no exit of its own (AriFsm.gml:4079-4120).
    if (global.mp_bed_wait != undefined) { mp_bed_wait_end(); }

    _rt.backup_due = undefined;
    if (!_restoring && (_new_role == "host" || _new_role == "join")) {
        if (instance_exists(obj_ari)) { deulo_mp_hard_save("activating " + _new_role, _new_role); }
        else { _rt.backup_due = _new_role; } // chosen on the title: the first settled frame in the world saves (deulo_mp_backup_due)
    }

    // A world copy left by an earlier join session (the relay writes it even while the game sits on the title, and Back only
    // switches the role) must never be applied to this one: gone when a join session starts or ends. _restoring keeps a copy
    // that arrived while this save was loading.
    if (!_restoring && (_old_role == "join" || _new_role == "join")) {
        var _trig = mp_dir() + "/mp_apply_world";
        if (file_exists(_trig)) { file_delete(_trig); }
        var _snap = mp_dir() + MP_WORLD_SNAPSHOT_FILE;
        if (file_exists(_snap)) { file_delete(_snap); }
    }

    mp_day_forget();
    // Sync baselines belong to the save and role they were taken in (same reset as mp_world_apply).
    global.mp_prog        = undefined;
    global.mp_grid_loc    = -1;
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
    global.mp_animal_prev = {};
    global.mp_bldg_out    = {};
    // Ask again until a world arrives: the relay gives up after 20 s if the host is not hosting yet.
    if (_new_role == "join") { global.mp_resync_wait = MP_RESYNC_RETRY_TICKS; }

    // A host without a code lets anyone with the address in; make one, the row shows it for the partner.
    if (_new_role == "host" && string(_rt[$ "join_code"] ?? "") == "") {
        _rt.join_code        = deulo_mp_new_code(); // the same strong code as "New invite code": a 6-hex one draws the weak-code tip
        _rt.config.join_code = _rt.join_code;
        mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
    }

    _rt.role            = _new_role;
    if (_new_role != "join") { _rt.invite = undefined; }
    global.mp_last_weather = undefined;

    deulo_mp_write_control();
    deulo_mp_modsave_write();
    deulo_mp_menu_refresh();
}

// Pick Solo / Open my farm / Join a farm in the game's own options popup (as SettingsMenu.gml:308-318).
function deulo_mp_pick_role() {
    create_options_popup(
        ANCHOR.wrap_for_local(deulo_mp_str("popup_role")),
        List("off", "host", "join"),
        deulo_mp_role_label,
        deulo_mp_role_picked,
        __deulo_multiplayer_runtime().menu.new_pilot(),
        1);
}

// The Steam invitation answered before stays while it still serves (a token join has no code to fall back on);
// it goes once the role changes or it ran out (invite_expired forever).
function deulo_mp_role_picked(_role) {
    var _rt = __deulo_multiplayer_runtime();
    if (_role != deulo_mp_role() || (_rt[$ "status_data"] ?? {})[$ "detail"] == "invite_expired") { _rt.invite = undefined; }
    deulo_mp_set_role(_role);
}

// ---------------------------------------------------------------- per save (mmapi_modsave.gml:24)

// Role, invite code and host address, kept next to each save, plus bonds and the chests of rooms the game does not save.
// _live false (write outside a game save): the chests as of the last save, so the file is never ahead of the game's save.
function deulo_mp_modsave_data(_live = true) {
    var _rt = __deulo_multiplayer_runtime();
    // adopted: this save holds the host's world (MpWorld mp_world_apply), so the join backup must never be refreshed from it.
    var _d = { role: deulo_mp_role(), join_code: string(_rt[$ "join_code"] ?? ""), host_ip: string(_rt.host_ip), adopted: global.mp_world_adopted == true };
    var _bonds = mp_bond_save(); // MpMarriage.gml: only once there is a bond
    if _bonds != undefined { _d.bonds = _bonds; }
    var _ich = mp_ich_data(_live); // MpChests.gml
    if _ich != undefined { _d.ichests = _ich; }
    var _due = mp_scene_due_save(); // MpIntro.gml: scenes that still wait for both players
    if _due != undefined { _d.due = _due; }
    return _d;
}

// One rule for "this save holds the host's world": the join backup (MpMenu deulo_mp_hard_save) and the Load Game tag (MpSaves).
function deulo_mp_save_adopted(_d) {
    return is_struct(_d) && (_d[$ "adopted"] ?? (_d[$ "role"] == "join")) == true;
}

// The role is only set aside here: deulo_mp_restore_role sets it once obj_ari exists.
// A role picked on the title screen before loading wins, with its code and address.
function deulo_mp_modsave_load(_data) {
    var _rt = __deulo_multiplayer_runtime();
    deulo_multiplayer_config_ensure_loaded();
    _rt.pending_role = undefined;
    // No "adopted" (file from 5.2.0-beta3.x or older): those restored a join save as adopted, so must we, or the
    // first join after the update replaces her own-farm backup with the host's world (MpMenu deulo_mp_hard_save).
    global.mp_world_adopted = deulo_mp_save_adopted(_data);
    mp_bond_load(_data);
    mp_ich_load(_data); // MpChests.gml
    mp_scene_due_load(_data); // MpIntro.gml
    if (!is_struct(_data) || deulo_mp_role() != "off") { return; }
    // An empty code in the file (cleared once, or written before the title's code prompt set one) must not undo the
    // code the config holds: a host would get a fresh random code, a joiner "code_needed" after a plain Continue.
    var _code = _data[$ "join_code"];
    if (is_string(_code) && string_trim(_code) != "") { _rt.join_code = string_copy(string_trim(_code), 1, 32); }
    var _ip = _data[$ "host_ip"];
    if (is_string(_ip) && string_trim(_ip) != "") { _rt.host_ip = string_trim(_ip); }
    var _role = _data[$ "role"];
    if (_role == "host" || _role == "join") { _rt.pending_role = _role; }
}

function deulo_mp_restore_role() {
    var _rt = __deulo_multiplayer_runtime();
    var _p = _rt[$ "pending_role"];
    if (_p == undefined) { return; }
    _rt.pending_role = undefined;
    deulo_mp_set_role(_p, true);
}

// Choosing Solo or a new code is not followed by a game save, so the file is written right away. Only in the
// world: the automatic switch to Solo on the title screen (MpBoot) must not be remembered.
function deulo_mp_modsave_write() {
    if (!instance_exists(obj_ari)) { return; }
    try {
        var _dir = mmapi_mod_data_dir(DEULO_MP_MOD) + "/saves";
        if (!directory_exists(_dir)) { directory_create(_dir); }
        // Same file MMAPI uses for this save (prefix from the save path, mmapi_modsave.gml:30-44).
        var _prefix = mmapi_modsave_prefix(exact_save_path(Game.unique_identifier, false));
        save_json_file(mmapi_modsave_file(DEULO_MP_MOD, _prefix), deulo_mp_modsave_data(false));
    } catch (_e) {
        mmapi_log_warn(DEULO_MP_MOD, "could not remember the co-op role for this save: " + string(_e));
        mmapi_log_flush(DEULO_MP_MOD);
    }
}

// ---------------------------------------------------------------- window focus (Window.gml:36-66)

// While the partner is connected, a window in the background must not stop the clock. The player's own
// "pause_on_unfocus" stays as it is: the game saves the whole settings file whenever any setting changes, so a value
// switched off for the session would be written to disk for good. Instead the pause the game sets on losing focus is
// lifted again at once (the same two steps as on regaining focus). _check_partner: look at the relay status again.
function deulo_mp_unfocus_tick(_check_partner) {
    var _rt = __deulo_multiplayer_runtime();
    if (_check_partner) { _rt.partner_up = mp_partner_connected(); }
    if (_rt[$ "partner_up"] != true || !has_flag(PAUSE_STATUS, PauseStatus.WINDOW)) { return; }
    PAUSE_STATUS = remove_flag(PAUSE_STATUS, PauseStatus.WINDOW);
    if (SETTINGS.get("pause_audio_on_unfocus")) { tango_pause_all(false); }
}

function deulo_mp_apply_ip(_text) {
    var _rt = __deulo_multiplayer_runtime();
    var _s  = string_trim(string(_text));
    if (_s == "") { return; }
    _rt.host_ip        = _s;
    _rt.config.host_ip = _s;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
    deulo_mp_write_control();
    deulo_mp_modsave_write();
}

function deulo_mp_apply_join_code(_text) {
    var _rt = __deulo_multiplayer_runtime();
    var _s  = string_trim(string(_text));
    if (_s == "-" || _s == "none") { // the text popup refuses an empty entry, so these clear the code
        if (mp_is_host()) { return; } // a farm without a code does not open: the host keeps hers, a joiner may clear
        _s = "";
    }
    if (string_length(_s) > 32) { _s = string_copy(_s, 1, 32); }
    _rt.join_code        = _s;
    _rt.config.join_code = _s;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
    deulo_mp_write_control();
    deulo_mp_modsave_write();
    deulo_mp_menu_refresh(); // the tip under the code row appears or goes with the new code
}

// Same rule as the relay (RelayProtocol.IsUsableCode): no code, or the bare default key, would let anyone who reaches the host join.
function deulo_mp_code_usable(_code) {
    var _c = string_lower(string_trim(string(_code)));
    return (_c != "" && _c != "momi-mp");
}

// Same rule as the relay (RelayProtocol.IsWeakCode): fewer than 10 characters, or fewer than 5 different ones. Only a tip, never a block.
function deulo_mp_code_weak(_code) {
    var _c = string_trim(string(_code));
    if (string_length(_c) < 10) { return true; }
    var _seen = "";
    for (var _i = 1; _i <= string_length(_c); _i++) {
        var _ch = string_char_at(_c, _i);
        if (string_pos(_ch, _seen) == 0) { _seen += _ch; }
    }
    return string_length(_seen) < 5;
}

// A new code like "k7m2-q9xr-t4vw": 12 of 31 letters and digits (no 0/o, 1/i/l). The alphabet allows 59 bits, but GameMaker's random() is not
// cryptographic and starts from a 32-bit seed, so count on about 32. That is enough: the code is only ever proved over SRP (nothing to
// test offline) and the relay's limits allow a few guesses an hour.
function deulo_mp_new_code() {
    randomize();
    var _alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
    var _n   = string_length(_alphabet);
    var _out = "";
    var _mix = get_timer() + current_time();
    for (var _i = 0; _i < 12; _i++) {
        _mix = (_mix * 31 + irandom(1000000007)) mod 2147483647;
        _out += string_char_at(_alphabet, (abs(_mix) mod _n) + 1);
        if (_i == 3 || _i == 7) { _out += "-"; }
    }
    return _out;
}

function deulo_mp_apply_port(_text) {
    var _rt = __deulo_multiplayer_runtime();
    var _s  = string_trim(string(_text));
    var _n  = deulo_mp_parse_port(_s);
    if (_n == undefined) {
        mmapi_log_warn(DEULO_MP_MOD, "'" + _s + "' is not a valid port; left unchanged");
        mmapi_log_flush(DEULO_MP_MOD);
        return;
    }
    _rt.port        = _n;
    _rt.config.port = _n;
    mmapi_config_write(DEULO_MP_MOD, DEULO_MP_CONFIG_VERSION, _rt.config);
    deulo_mp_write_control();
}

function deulo_mp_parse_port(_text) {
    var _len = string_length(_text);
    if (_len == 0) { return undefined; }
    for (var _i = 1; _i <= _len; _i++) {
        if (string_pos(string_char_at(_text, _i), "0123456789") == 0) { return undefined; }
    }
    var _n = floor(real(_text));
    if (_n < 1 || _n > 65535) { return undefined; }
    return _n;
}

function deulo_mp_sanitize_instance(_s) {
    var _out = "";
    for (var _i = 1; _i <= string_length(_s); _i++) {
        var _c = string_char_at(_s, _i);
        if (string_pos(_c, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") > 0) {
            _out += _c;
        }
    }
    return _out;
}

function deulo_mp_instance_label(_id) {
    if (_id == undefined || _id == "") { return deulo_mp_str("instance_main"); }
    return string(_id);
}

function deulo_mp_set_instance(_id) {
    var _rt = __deulo_multiplayer_runtime();
    _rt.instance_id = deulo_mp_sanitize_instance(string(_id));
    deulo_mp_write_control();
}

function deulo_mp_cycle_instance() {
    var _rt   = __deulo_multiplayer_runtime();
    var _cur  = _rt[$ "instance_id"];
    if (_cur == undefined) { _cur = ""; }
    var _slots = ["", "p2", "p3", "p4"];
    var _idx   = 0;
    for (var _i = 0; _i < array_length(_slots); _i++) {
        if (_slots[_i] == _cur) { _idx = _i; break; }
    }
    _idx = (_idx + 1) % array_length(_slots);
    deulo_mp_set_instance(_slots[_idx]);
}

// Backup of the player's own farm before the first co-op session. One fixed file per role, written once and never
// overwritten, so role changes no longer add a save to the Load list each time. The ident is digits only: the Load
// list parses the file name and rebuilds the path from the digits (SaveManager.gml:57-69). The marker file in the
// mod data keeps a vanished or unreadable .sav from being replaced by a later state. No "save complete" toast.
#macro DEULO_MP_BACKUP_IDENT_HOST 1000000001
#macro DEULO_MP_BACKUP_IDENT_JOIN 1000000002

// The backup owed since the role was chosen on the title (deulo_mp_set_role): once the world is there and no load fade
// or scene holds it. Called from the frame (MpBoot) while obj_ari exists.
function deulo_mp_backup_due() {
    var _rt   = __deulo_multiplayer_runtime();
    var _role = _rt[$ "backup_due"];
    if (_role == undefined || _role != deulo_mp_role() || mp_world_fade_blocked()) { return; }
    _rt.backup_due = undefined;
    deulo_mp_hard_save("activating " + _role, _role);
}

function deulo_mp_hard_save(_reason, _role) {
    if (!instance_exists(obj_ari)) {
        mmapi_log_info(DEULO_MP_MOD,
            "hard save skipped (" + string(_reason) + "): not in-world");
        mmapi_log_flush(DEULO_MP_MOD);
        return false;
    }

    var _ok = false;
    try {
        var _ident  = (_role == "host") ? DEULO_MP_BACKUP_IDENT_HOST : DEULO_MP_BACKUP_IDENT_JOIN;
        var _path   = exact_save_path(Game.unique_identifier, true, _ident);
        var _dir    = mmapi_mod_data_dir(DEULO_MP_MOD);
        var _marker = _dir + "/backup_" + string(Game.unique_identifier) + "_" + string(_role) + ".json";
        // A join from her own world refreshes the backup (weeks of solo play since the last join would otherwise be lost
        // on a restore); a join from an adopted world keeps it, or the host's farm would replace her own.
        if ((_role != "join" || global.mp_world_adopted) && (file_exists(_path) || file_exists(_marker))) {
            mmapi_log_info(DEULO_MP_MOD, "hard save kept (" + string(_reason) + "): backup exists");
            mmapi_log_flush(DEULO_MP_MOD);
            return true;
        }
        ARI.save_position = mp_save_position(); // never outside the house (MpDay.gml)
        save_game(_path); // does not report a failure (SaveGame.gml:279-291): the game shows its own popup
        _ok = file_exists(_path); // no marker for a save that did not land, or the backup would never be retried
        if (_ok) {
            if (!directory_exists(_dir)) { directory_create(_dir); }
            save_json_file(_marker, { reason: string(_reason) });
            mmapi_log_info(DEULO_MP_MOD, "hard save written (" + string(_reason) + ")");
        } else {
            mmapi_log_warn(DEULO_MP_MOD, "hard save missing after save_game (" + string(_reason) + ")");
        }
    } catch (_e) {
        mmapi_log_warn(DEULO_MP_MOD,
            "hard save failed (" + string(_reason) + "): " + string(_e));
    }
    mmapi_log_flush(DEULO_MP_MOD);
    return _ok;
}

function deulo_mp_status_text() {
    var _rt = __deulo_multiplayer_runtime();
    // Solo without the Steam box: nothing to report. With it, the relay's wait mode says whether invitations can arrive.
    if (deulo_mp_role() == "off" && !deulo_mp_steam_enabled()) { return deulo_mp_str("status_solo"); }
    // Without a code the relay does not start at all, so say so here instead of "helper isn't running".
    // An invitation carries its own key, so a joiner coming from one needs no saved code.
    if (deulo_mp_role() != "off" && !deulo_mp_is_number(_rt[$ "invite"]) && !deulo_mp_code_usable(_rt[$ "join_code"] ?? "")) { return deulo_mp_str("status_code_needed_" + deulo_mp_role()); }

    var _fc = (_rt[$ "status_fc"] == undefined) ? 0 : _rt.status_fc;
    if (_fc <= 0) {
        deulo_mp_status_refresh();
        _rt.status_fc = DEULO_MP_STATUS_READ_FRAMES;
    } else {
        _rt.status_fc = _fc - 1;
    }

    return (_rt[$ "status_text"] == undefined) ? deulo_mp_str("status_relay_off") : _rt.status_text;
}

function deulo_mp_status_refresh() {
    var _rt   = __deulo_multiplayer_runtime();
    var _path = mp_dir() + "/mp_status.json";

    if (!file_exists(_path)) {
        _rt.status_text     = deulo_mp_str("status_relay_off");
        _rt.status_data     = undefined;
        _rt.status_prev_hb  = undefined;
        _rt.status_stale    = 0;
        return;
    }

    var _data = try_read_json_file(_path, undefined, false);
    if (!is_struct(_data)) {

        return;
    }

    var _hb = _data[$ "hb"];
    if (_hb != undefined && _hb == _rt[$ "status_prev_hb"]) {
        _rt.status_stale = ((_rt[$ "status_stale"] == undefined) ? 0 : _rt.status_stale) + 1;
    } else {
        _rt.status_stale   = 0;
        _rt.status_prev_hb = _hb;
    }

    if (_rt.status_stale >= DEULO_MP_STATUS_STALE_MAX) {
        _rt.status_text = deulo_mp_str("status_relay_off");
        _rt.status_data = undefined;
        return;
    }

    _rt.status_data = _data; // the title's waiting page reads state / role / peers from it (MpTitle.gml)
    _rt.status_text = deulo_mp_status_format(_data);
}

function deulo_mp_status_format(_data) {
    var _state = _data[$ "state"];
    if (!is_string(_state)) { _state = "idle"; }

    var _peers = _data[$ "peers"];
    if (!deulo_mp_is_number(_peers)) { _peers = 0; }
    _peers = floor(real(_peers));

    var _d = _data[$ "detail"];
    if (_state == "idle" && deulo_mp_role() == "off") {
        // Waiting for Steam invites (SteamInviteListener): ready, or Steam is not there.
        if (_d == "steam_waiting") { return deulo_mp_str("status_steam_waiting"); }
        if (_d == "steam_off") { return deulo_mp_str("status_steam_off_solo"); }
        return deulo_mp_str("status_solo");
    }
    if (_state == "connected")  { return deulo_mp_tr("status_connected_one", [deulo_mp_partner_name()]); }
    if (_state == "listening") {
        if (_peers > 0) { return deulo_mp_tr("status_hosting", [deulo_mp_partner_name()]); }
        // The Steam door reports its own trouble while the farm stays open over the network (PeerEvents.Status).
        if (_data[$ "detail"] == "steam_off") { return deulo_mp_str("status_hosting_steam_off"); }
        return deulo_mp_str("status_hosting_waiting");
    }
    if (_state == "connecting") { return deulo_mp_str("status_connecting"); }
    if (_state == "error") {
        // The relay reports a fixed reason (RelayListener.StatusKeyFor); anything else gets the general text.
        if (_d == "code_needed") { return deulo_mp_str("status_code_needed_" + deulo_mp_role()); }
        if (_d == "wrong_code" || _d == "unreachable" || _d == "session_full" || _d == "steam_off" || _d == "steam_no_partner" || _d == "port_busy" || _d == "unreachable_steam" || _d == "invite_expired" || _d == "version_mismatch") { return deulo_mp_str("status_" + _d); }
        return deulo_mp_str("status_error");
    }
    return deulo_mp_str("status_idle");
}

// The partner's name from the last state the relay passed on (MpManager mp_read_state).
function deulo_mp_partner_name() {
    var _p = global[$ "mp_partner"];
    var _n = is_struct(_p) ? _p[$ "name"] : undefined;
    return (is_string(_n) && _n != "") ? _n : deulo_mp_str("partner_unknown");
}

// For the start of a sentence: the fallback "your partner" gets a capital letter, a real name stays as it is.
function deulo_mp_partner_name_start() {
    var _n = deulo_mp_partner_name();
    return (_n == deulo_mp_str("partner_unknown")) ? (string_upper(string_char_at(_n, 1)) + string_delete(_n, 1, 1)) : _n;
}

function deulo_mp_role_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_role")), DEULO_MP_ROW, true)
        .set_tap_callback(deulo_mp_pick_role, []);
    _element.text_label.set_max_width(50);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(100);
    _value.set_think_callback(function(_value) {
        _value.set_text(deulo_mp_role_label(deulo_mp_role()));
    }, [_value]);
}

function deulo_mp_ip_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_host_ip")), DEULO_MP_ROW, true)
        .set_tap_callback(function() {
            var _rt = __deulo_multiplayer_runtime();
            deulo_mp_text_popup("popup_host_ip", string(_rt.host_ip), deulo_mp_apply_ip);
        }, []);
    _element.text_label.set_max_width(70);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84);
    _value.set_think_callback(function(_value) {
        _value.set_text(string(__deulo_multiplayer_runtime().host_ip));
    }, [_value]);
}

// A row the player cannot use right now (the address and port while Play over Steam is on): dimmed, not selectable, no tap.
function deulo_mp_locked_row(_menu, _key) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str(_key)), DEULO_MP_ROW, false);
    _element.set_soft_locked(); // the game's own look for a row that is off: its label turns half transparent (Node.gml add_text_label)
    _element.text_label.set_max_width(70);
    ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84)
        .set_text(deulo_mp_str("value_via_steam"))
        .set_alpha(0.5);
}

function deulo_mp_join_code_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_join_code")), DEULO_MP_ROW, true)
        .set_tap_callback(function() {
            var _rt = __deulo_multiplayer_runtime();
            deulo_mp_text_popup(mp_is_host() ? "popup_join_code_host" : "popup_join_code", string(_rt[$ "join_code"] ?? ""), deulo_mp_apply_join_code);
        }, []);
    _element.text_label.set_max_width(70);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84);
    _value.set_think_callback(function(_value) {
        var _c = string(__deulo_multiplayer_runtime()[$ "join_code"] ?? "");
        _value.set_text(_c == "" ? deulo_mp_str("join_code_empty") : _c);
    }, [_value]);
}

// Host only: opens the code popup with a fresh, strong code filled in; confirming the popup is what sets it.
function deulo_mp_new_code_row(_menu) {
    _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_new_code")), DEULO_MP_ROW, true)
        .set_tap_callback(function() {
            deulo_mp_text_popup("popup_join_code_host", deulo_mp_new_code(), deulo_mp_apply_join_code);
        }, []);
}

// The game's text box applies whatever is left in it on any close and blanks every key but Enter while it is open
// (Anchor.gml:194-201), so a proposed code could not be declined: Esc, read in the frame, empties the box and closes it.
function deulo_mp_text_popup(_title_key, _start, _callback, _args = []) {
    var _rt = __deulo_multiplayer_runtime();
    _rt.tpopup = text_input_popup(ANCHOR.wrap_for_local(deulo_mp_str(_title_key)), _start, 120, _callback, _args);
    _rt.tpopup_start = _start;
    _rt.tpopup_age = 0;
    return _rt.tpopup;
}

function deulo_mp_text_popup_tick() {
    var _rt = __deulo_multiplayer_runtime();
    var _p  = _rt[$ "tpopup"];
    if (_p == undefined) { return; }
    if (_p.close_requested) { _rt.tpopup = undefined; return; }
    // The E that tapped the button (popup "Join", a Co-op row) is typed into the new box in the same frame (Anchor.gml:472):
    // the first frames keep the start text (lab 06.12.2026: an invite code came out as "e" + code and was refused).
    if (_rt.tpopup_age < 3) {
        _rt.tpopup_age += 1;
        if (_p.name_input.get_text() != _rt.tpopup_start) { _p.name_input.set_text(_rt.tpopup_start); }
    }
    if (keyboard_check_pressed(vk_escape)) { _p.name_input.set_text(""); _p.close(); }
}

function deulo_mp_code_tip_text() {
    return deulo_mp_str("hint_code_weak");
}

function deulo_mp_port_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_port")), DEULO_MP_ROW, true)
        .set_tap_callback(function() {
            var _rt = __deulo_multiplayer_runtime();
            deulo_mp_text_popup("popup_port", string(_rt.port), deulo_mp_apply_port);
        }, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(string(__deulo_multiplayer_runtime().port));
    }, [_value]);
}

function deulo_mp_interval_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_interval")), DEULO_MP_ROW, true)
        .set_tap_callback(function() {
            deulo_mp_text_popup("popup_interval", string(deulo_mp_sync_interval()), deulo_mp_apply_interval);
        }, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(string(deulo_mp_sync_interval()));
    }, [_value]);
}

function deulo_mp_instance_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_instance")), DEULO_MP_ROW, true)
        .set_tap_callback(deulo_mp_cycle_instance, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(deulo_mp_instance_label(__deulo_multiplayer_runtime().instance_id));
    }, [_value]);
}

// A checkbox row like the game's own (SettingsMenu.gml:62-71).
// _enabled false: shown greyed out and skipped by the cursor (the game greys with half alpha, MapMenu.gml:52).
function deulo_mp_checkbox_row(_menu, _key, _getter, _tap, _enabled = true) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str(_key)), DEULO_MP_ROW, _enabled);
    if (_enabled) { _element.set_tap_callback(_tap, []); } // a tap callback also turns on the hover frame (Node.gml:519)
    _element.text_label.set_x(18).set_max_width(141);

    var _box = ANCHOR.sprite(_element)
        .set_x(4)
        .set_align(Align.LeftIn, Align.Middle);
    if (!_enabled) { _element.text_label.set_alpha(0.5); _box.set_alpha(0.5); }
    _box.set_think_callback(function(_box, _getter) {
        _box.set_sprite(_getter() ? spr_ui_generic_checkbox_on : spr_ui_generic_checkbox_off);
    }, [_box, _getter]);
    return _element;
}

// Label on top, the status below across the full width (as the game's button rows, SettingsMenu.gml:168-182):
// the hints for a wrong code or an unreachable farm need more than one line.
function deulo_mp_status_row(_menu, _label_key = "row_status", _text_fn = deulo_mp_status_text, _height = DEULO_MP_STATUS_ROW) {
    var _element = _menu.element(ANCHOR.wrap_for_local(deulo_mp_str(_label_key)), _height, false);
    _element.text_label.set_align(Align.LeftIn, Align.TopIn).set_y(2);

    var _value = ANCHOR.text(_element)
        .set_align(Align.LeftIn, Align.TopIn)
        .set_xy(7, 13)
        .set_lut(COMMON_LUT)
        .set_max_width(_element.get_width() - 14);
    // A hint of four or five lines (wrong code, port busy) needs more than the row's default height: grow the row to the
    // text, the rows below move down (as EodMenu.gml:280-282). Grown only, the page is rebuilt on the next refresh anyway.
    _value.set_think_callback(function(_value, _text_fn, _element, _scroller) {
        _value.set_text(_text_fn());
        var _need = _value.measure().y + 13;
        if (_scroller != undefined && _need > _element.get_height()) { _scroller.add_height_to_element(_element, _need - _element.get_height()); }
    }, [_value, _text_fn, _element, _menu.option_scroller]);
}

function deulo_mp_open_category() {
    var _rt   = __deulo_multiplayer_runtime();
    var _menu = _rt.menu;
    if (_menu == undefined) { return; }

    deulo_multiplayer_config_ensure_loaded();
    var _role = deulo_mp_role();

    _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("subtitle")), DEULO_MP_NOTE_ROW, false);
    deulo_mp_status_row(_menu);
    if _role != "off" { deulo_mp_status_row(_menu, "row_bond", mp_bond_text, DEULO_MP_BOND_ROW); }
    deulo_mp_role_row(_menu);
    var _steam = deulo_mp_steam_enabled();
    if (_role == "join") {
        if (_steam) { deulo_mp_locked_row(_menu, "row_host_ip"); } else { deulo_mp_ip_row(_menu); }
    }
    if (_role != "off")  { deulo_mp_join_code_row(_menu); }
    if (_role == "host") { deulo_mp_new_code_row(_menu); }
    if (_role == "host") {
        var _code = string(_rt[$ "join_code"] ?? "");
        if (deulo_mp_code_usable(_code) && deulo_mp_code_weak(_code)) {
            deulo_mp_status_row(_menu, "row_code_tip", deulo_mp_code_tip_text, DEULO_MP_BOND_ROW);
        }
    }
    // Also while playing solo: the box is what lets Steam invitations arrive (MpInvite.gml).
    deulo_mp_checkbox_row(_menu, (_role == "off") ? "row_steam_off" : "row_steam", deulo_mp_steam_enabled, deulo_mp_toggle_steam);
    if (_role == "join" && _steam) { _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("note_steam_locked")), DEULO_MP_NOTE_ROW, false); }
    if (_role == "host" && _steam) {
        _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("row_invite_friend")), DEULO_MP_ROW, true).set_tap_callback(mp_invite_open, []);
    }
    if (_role != "off")  { deulo_mp_checkbox_row(_menu, "row_show_status", deulo_mp_indicator_enabled, deulo_mp_toggle_indicator); }
    if (_role != "off")  {
        deulo_mp_checkbox_row(_menu, "row_npc_sync", deulo_mp_npc_sync_enabled, deulo_mp_toggle_npc_sync, _role == "host");
        _menu.element(ANCHOR.wrap_for_local(deulo_mp_str((_role == "host") ? "note_npc_sync" : "note_npc_sync_join")), DEULO_MP_NOTE_ROW, false);
    }
    if (_role != "host") {
        _menu.element(ANCHOR.wrap_for_local(deulo_mp_str("note_hard_save")), DEULO_MP_NOTE_ROW, false);
    }

    _rt.advanced_node = undefined; // no "Advanced" toggle any more: port and sync interval are always shown
    if (_role == "join" && _steam) { deulo_mp_locked_row(_menu, "row_port"); } else { deulo_mp_port_row(_menu); }
    deulo_mp_interval_row(_menu);
    // Test lab only: a second game on one PC, and joining without taking over the host's world (breaks the day sync).
    if (_rt.lab) {
        deulo_mp_instance_row(_menu);
        deulo_mp_checkbox_row(_menu, "row_sync_world", deulo_mp_sync_world_enabled, deulo_mp_toggle_sync_world);
    }
}

function deulo_mp_menu_refresh() {
    __deulo_multiplayer_runtime().menu_dirty = true;
}

// Rebuild the open Co-op tab the way a tap on the tab does (SettingsMenu.gml:11-21). Called from the frame, and only
// once no popup is open: the role popup is still inside its button callback when the role changes.
function deulo_mp_menu_redraw_tick() {
    var _rt = __deulo_multiplayer_runtime();
    if (_rt[$ "menu_dirty"] != true) { return; }
    var _m = _rt[$ "menu"];
    if (_m == undefined || _m[$ "active_page"] != DEULO_MP_CATEGORY) { _rt.menu_dirty = false; return; }
    if (ANCHOR.get_menu(Menu.Popup) != undefined) { return; }
    _rt.menu_dirty = false;
    if (_m.option_scroller != undefined) { _m.option_scroller.free(); }
    _m.option_pilot.reset();
    _m.option_scroller = create_scroller(_m.journal.right_full_body);
    _m.option_scroller.subscribe_to_pilot(_m.option_pilot, 19, 3);
    deulo_mp_open_category();
    ANCHOR.set_active_pilot(_m.option_pilot);
    // After ticking Advanced the page would start at the top with the new rows out of sight: keep the selection on the
    // Advanced row and scroll to the end, where the rows appeared (the game's own scroller follows the selection the same way).
    if (_rt[$ "menu_follow_advanced"] == true) {
        _rt.menu_follow_advanced = false;
        if (_rt[$ "advanced_node"] != undefined) { _m.option_pilot.try_force_select(_rt.advanced_node); }
        _m.option_scroller.scroll_by_amount(10000);
    }
}

function deulo_mp_on_menu_opened(_ctx) {
    if (!is_struct(_ctx)) { return; }
    // Back on the title screen (Game.gml:58, no restart): the frame does not run there, so the session ends here.
    // The next save loaded must not inherit this session's role and baselines. A role chosen on the title
    // afterwards (Settings, Co-op) still counts.
    if (_ctx[$ "kind"] == Menu.Title) {
        global.mp_last_state = undefined;
        global.mp_world_adopted = false; // every load sets it again from its sidecar; New Game fires no game_loaded
        mp_bond_load(undefined); // the next save brings its own bond (or none); a running ceremony ends first
        mp_scene_due_load(undefined); // due scenes belong to the save they were written for; New Game fires no game_loaded
        global.mp_fade = undefined; // the game was torn down, its fader and load sequence are new
        mp_qhold_release(); // the frame does not run on the title: a held quest-area scene would keep its target at -7777 for the next save
        // A fresh start still finds the last run's mode in mp_control.json: without this the relay keeps the farm open (or
        // joined) behind the title, and the title's Co-op page shows "connected" before anyone chose Open my farm.
        if (deulo_mp_role() != "off") { deulo_mp_set_role("off"); } else { deulo_mp_write_control(); }
        deulo_mp_title_attach(_ctx[$ "menu"]); // the Co-op button (MpTitle.gml)
        return;
    }
    if (_ctx[$ "kind"] == Menu.Map) { mp_map_on_opened(_ctx[$ "menu"]); return; } // the partner on the map, MpMap.gml
    if (_ctx[$ "kind"] == Menu.Load) { deulo_mp_saves_attach(_ctx[$ "menu"]); return; } // Co-op tags, MpSaves.gml
    if (_ctx[$ "kind"] == Menu.Customization) { deulo_mp_farm_lock_attach(_ctx[$ "menu"]); return; } // the host's farm name, MpSaves.gml
    if (_ctx[$ "kind"] != Menu.Settings) { return; }

    var _menu = _ctx[$ "menu"];
    if (_menu == undefined) { return; }
    if (_menu[$ "categories"] == undefined) { return; }

    var _rt = __deulo_multiplayer_runtime();
    _rt.menu = _menu;
    mp_presence_hook_exit(_menu);

    if (_menu.categories[$ DEULO_MP_CATEGORY] != undefined) { return; }

    try {
        _menu.categories[$ DEULO_MP_CATEGORY] = _menu.create_category(
            DEULO_MP_CATEGORY,
            deulo_mp_open_category,
            spr_ui_journal_settings_icon_gameplay);
    } catch (_err) {
        mmapi_log_warn(DEULO_MP_MOD, "could not add the tab: " + string(_err));
        mmapi_log_flush(DEULO_MP_MOD);
    }
}

function deulo_mp_on_menu_closed(_ctx) {
    if (!is_struct(_ctx)) { return; }
    mp_hook_menu_closed(_ctx); // MpHooks.gml: marks what the closed menu may have changed
    if (_ctx[$ "kind"] != Menu.Settings) { return; }
    var _rt = __deulo_multiplayer_runtime();
    _rt.menu = undefined;
}

function deulo_mp_local_missing(_value, _ctx) {
    if (!is_struct(_ctx)) { return undefined; }
    var _ext = mp_ext_text(_ctx[$ "key"]); // extension PoC placeholders (MpExt.gml)
    if (_ext != undefined) { return _ext; }
    if (_ctx[$ "key"] == "misc_local/mp_bed_wait")        { return deulo_mp_str("bed_wait"); }
    if (_ctx[$ "key"] == "misc_local/mp_bed_waiting")     { return deulo_mp_tr("bed_waiting", [deulo_mp_partner_name()]); }
    if (_ctx[$ "key"] == "misc_local/mp_ask_out")         { return deulo_mp_str("ask_out"); }
    if (_ctx[$ "key"] == "misc_local/mp_vow_yes")         { return deulo_mp_str("vow_yes"); }
    if (_ctx[$ "key"] == "misc_local/mp_vow_no")          { return deulo_mp_str("vow_no"); }
    if (_ctx[$ "key"] == DEULO_MP_TITLE_COOP_KEY)         { return deulo_mp_str("title_coop"); }
    if (_ctx[$ "key"] == "misc_local/" + DEULO_MP_CATEGORY) { return deulo_mp_str("category"); }
    return undefined;
}
