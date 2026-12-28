#macro MT_MOD            "mistria_together"
#macro MT_CONFIG_VERSION 1
#macro MT_CATEGORY       "multiplayer"
#macro MT_ROW            33
#macro MT_NOTE_ROW       24   // the least, mt_note_row grows it to the text
#macro MT_STATUS_ROW     52   // label line plus up to three lines of status hint
#macro MT_BOND_ROW       34   // label line plus up to two lines of bond text

#macro MT_STATUS_READ_FRAMES 15
#macro MT_STATUS_STALE_MAX   6
#macro MT_UNFOCUS_FRAMES     30

function mt_is_number(_value) {
    var _t = typeof(_value);
    return _t == "number" || _t == "int32" || _t == "int64";
}

function mt_config_ensure_loaded() {
    var _rt = __mt_runtime();
    if (_rt.config_loaded) { return; }

    mt_legacy_adopt_config(); // MpLegacy.gml: before the first read, which writes the defaults
    var _src = mmapi_config_read_valid(MT_MOD, MT_CONFIG_VERSION);

    var _ip = _src[$ "host_ip"];
    if (!is_string(_ip) || _ip == "") { _ip = "127.0.0.1"; }

    var _port = _src[$ "port"];
    if (!mt_is_number(_port)) { _port = 7777; }
    _port = floor(real(_port));
    if (_port < 1 || _port > 65535) { _port = 7777; }

    var _sync_world = _src[$ "sync_world"];
    if (typeof(_sync_world) != "bool") { _sync_world = true; }

    var _sync_interval = _src[$ "sync_interval"];
    if (!mt_is_number(_sync_interval)) { _sync_interval = 3; }
    _sync_interval = floor(real(_sync_interval));
    if (_sync_interval < 1)  { _sync_interval = 1; }
    if (_sync_interval > 30) { _sync_interval = 30; }

    var _code = _src[$ "join_code"];
    if (!is_string(_code)) { _code = ""; }
    _code = string_trim(_code);
    if (_code == "undefined") { _code = ""; } // written by string(undefined) before 1.0 (Lab B 14.12.2026): the row showed it as the code

    // New key steam2: Play over Steam is on by default since 07.12.2026. Older builds wrote steam: false into every config; the old key
    // is no longer read and drops on the next write, so each existing config switches on once and the player's own choice counts after that.
    var _steam = _src[$ "steam2"];
    if (typeof(_steam) != "bool") { _steam = true; }

    var _show_status = _src[$ "show_status"];
    if (typeof(_show_status) != "bool") { _show_status = true; }

    // The host's rules (MpLobby.gml, mt_rules_spec), each under its own config key. Key npc_sync3: the loaders of 5.2-beta4 to 4.7 wrote
    // npc_sync (true) and npc_sync2 (false) into every config without anyone choosing it, so neither is read any more and both drop on the
    // next write. Missing = the default of a new host (villagers on since the stress test of 07.12.2026, scene_solo on, E15); only a saved false switches off.
    var _rules = mt_rules_from_config(_src);

    // Key ext_test: the extension (MpExt.gml) is a proof of work and stays off unless the player turns it on; the host decides.
    var _ext_test = _src[$ "ext_test"];
    if (typeof(_ext_test) != "bool") { _ext_test = false; }

    var _diag = _src[$ "diag_reports"];
    if (typeof(_diag) != "bool") { _diag = true; } // debug reports to the relay (MpDiag.gml); default on, Co-op menu row "Send diagnostic reports"

    var _grid_hooks = _src[$ "grid_hooks"];
    if (typeof(_grid_hooks) != "bool") { _grid_hooks = true; } // grid scan only after a hook, cross-check every 10 s and on leaving a room (S24a, MpMutations.gml); false = the old 30-frame net; config key only, no menu row

    var _crash_save = _src[$ "crash_save"];
    if (typeof(_crash_save) != "bool") { _crash_save = true; } // emergency save on a crash (MpCrashSave.gml); config key only, no menu row


    // Key farmhand2: her figure inside the host's save (MpFarmhand.gml, S49/S50), on by default since 12.12.2026 (AP-07). Older builds wrote
    // farmhand: false into every config without anyone choosing it, so that key is no longer read and drops on the next write.
    var _farmhand = _src[$ "farmhand2"];
    if (typeof(_farmhand) != "bool") { _farmhand = true; } // config key only, no menu row

    // Own title screen (MpTitleArt.gml): on unless switched off. The test lab clicks the title at fixed spots and must not wait for a
    // splash, so there a missing key means off; a lab that tests the title sets it to true.
    var _lab = (mt_lab_build() && mmapi_config_get(mmapi_config_load("mmapi"), "debug_enabled", false) == true);   // a product package has no lab: its stub answers false (tools/lab-off)
    var _title_art = _src[$ "title_art"];
    if (typeof(_title_art) != "bool") { _title_art = !_lab; }

    // "What's new" window on the title (MpTitle.gml): on unless switched off; in the lab a missing key means off (like title_art).
    var _news_popup = _src[$ "news_popup"];
    if (typeof(_news_popup) != "bool") { _news_popup = !_lab; }

    var _sync_fade = _src[$ "sync_fade"];
    if (typeof(_sync_fade) != "bool") { _sync_fade = false; } // a black screen while a world copy goes in during play (AP-51, user 14.12.2026: off by default)

    var _cfg = { host_ip: _ip, port: _port, join_code: _code, sync_world: _sync_world, sync_interval: _sync_interval, steam2: _steam, show_status: _show_status, ext_test: _ext_test, diag_reports: _diag, title_art: _title_art, news_popup: _news_popup, crash_save: _crash_save, farmhand2: _farmhand, grid_hooks: _grid_hooks, sync_fade: _sync_fade };
    mt_config_put_rules(_cfg, _rules); // npc_sync3, chests_anywhere and the other rules under their own keys (MpLobby.gml)
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _cfg);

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
    _rt.rules         = _rules;
    _rt.ext_test      = _ext_test;
    _rt.diag_reports  = _diag;
    _rt.crash_save    = _crash_save;
    _rt.farmhand      = _farmhand;
    _rt.grid_hooks    = _grid_hooks;
    _rt.title_art     = _title_art;
    _rt.news_popup    = _news_popup;
    _rt.sync_fade     = _sync_fade;
    _rt.role          = "off";
    _rt.instance_id   = mt_sanitize_instance(_iid);
    // Same gate as the MMAPI debug agent: only the test lab turns it on (and only a build that has the lab, mt_lab_build).
    _rt.lab           = _lab;
    _rt.config_loaded = true;

    mmapi_log_info(MT_MOD,
        "config loaded; host_ip=" + string(_ip) + " port=" + string(_port));
    mmapi_log_flush(MT_MOD);
}

function mt_role() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    var _r = _rt[$ "role"];
    if (_r == undefined) { return "off"; }
    return _r;
}

function mt_role_label(_role) {
    if (_role == "host") { return mt_str("role_host"); }
    if (_role == "join") { return mt_str("role_join"); }
    return mt_str("role_off");
}

function mt_sync_world_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "sync_world"] != false);
}

function mt_toggle_sync_world() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    _rt.sync_world        = !mt_sync_world_enabled();
    _rt.config.sync_world = _rt.sync_world;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

// Co-op over Steam instead of address and port (the relay finds the partner among your Steam friends).
function mt_steam_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "steam"] == true);
}

function mt_toggle_steam() {
    var _rt = __mt_runtime();
    _rt.steam         = !mt_steam_enabled();
    _rt.config.steam2 = _rt.steam;
    _rt.invite       = undefined; // a Steam invitation is over once she picks a route herself (an expired one kept the relay failing)
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_write_control();
    mt_menu_refresh();
}

// The partner's connection in the HUD (MpPresence.gml), on by default.
function mt_indicator_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "show_status"] != false);
}

function mt_toggle_indicator() {
    var _rt = __mt_runtime();
    _rt.show_status        = !mt_indicator_enabled();
    _rt.config.show_status = _rt.show_status;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

// "Black screen while the farm syncs" (AP-51): her own choice, off = a copy in play goes in in place (MpWorld.gml mp_world_tick).
function mt_sync_fade_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "sync_fade"] == true);
}

function mt_toggle_sync_fade() {
    var _rt = __mt_runtime();
    _rt.sync_fade        = !mt_sync_fade_enabled();
    _rt.config.sync_fade = _rt.sync_fade;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

function mt_sync_interval() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    var _v = _rt[$ "sync_interval"];
    if (!mt_is_number(_v) || _v < 1) { return 3; }
    return _v;
}

// The rules of the host (MpLobby.gml, mt_rules_spec) in the flat config.
function mt_config_put_rules(_cfg, _rules) {
    var _flat = mt_rules_to_config(_rules);
    var _keys = struct_get_names(_flat);
    for (var _i = 0; _i < array_length(_keys); _i++) { _cfg[$ _keys[_i]] = _flat[$ _keys[_i]]; }
}

// The value of a rule that holds for this player: the host's own, or the joiner's copy of the host's (global.mp_rules, MpLobbyRun.gml;
// the defaults without a block, so the behaviour of an older host). Solo: the own config, the rules have no effect there.
function mt_rule(_key) {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    var _set = (_rt.role == "join") ? (global[$ "mp_rules"] ?? mt_rules_clean(undefined)) : _rt.rules;
    if (_set[$ _key] == undefined && global[$ "mp_rule_warned"] != _key) {
        global.mp_rule_warned = _key; // a typo in a later step would read as "off": say so once
        show_debug_message("[MT] mt_rule: no rule called " + string(_key));
    }
    return _set[$ _key];
}

// The joiner has read a rule block of the host (or a world copy with rules); false: an older host, or none read yet.
function mt_rules_known() { return mt_role() != "join" || is_struct(global[$ "mp_rules"]); }

// Host only (the joiner's rows are locked). A rule the table does not know or a value it does not take changes nothing.
// Writes the config and raises the revision, so the joiner has the new value with her next state.
function mt_rule_set(_key, _value) {
    var _rt   = __mt_runtime();
    var _spec = mt_rules_spec()[$ _key];
    if (mt_role() != "host" || !is_struct(_spec) || !mt_rule_valid(_spec, _value)) { return false; }
    if (!instance_exists(obj_ari)) { _rt.rules_title = _rt[$ "rules_title"] ?? {}; _rt.rules_title[$ _key] = true; } // the lobby's choice wins over the farm's (mt_modsave_load)
    if (_rt.rules[$ _key] == _value) { return true; }
    var _n = mt_rules_clean(_rt.rules);
    _n[$ _key] = _value;
    _rt.rules = _n;
    if (is_string(_spec[$ "cfg"])) { _rt.config[$ _spec.cfg] = _value; } // only this key: the config stays the choice for new farms, not a copy of the loaded one
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_lobby_run_rules_changed();
    return true;
}

// Villagers the same on both screens (MpNpc.gml). The host simulates them, so his rule "npc" counts (config key npc_sync3, row in the
// Co-op tab); the joiner follows the host's "nsy" (MpManager.gml) and turns off with it at once: nsy is what the host really sends,
// the rule is what he chose (the sync also switches itself off after errors).
function mt_npc_sync_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    if (_rt.role == "join") { var _p = global[$ "mp_partner"]; return (is_struct(_p) && _p[$ "nsy"] == true); }
    return (_rt.rules.npc == true);
}

// Host only. Off: the next sync tick lets holds go and ends the following (mp_npc_stop), her villagers walk their own plan again.
function mt_toggle_npc_sync() {
    mt_rule_set("npc", !mt_rule("npc"));
}

function mt_rule_scene_solo() { return mt_rule("scene_solo") == true; }
function mt_toggle_scene_solo() { mt_rule_set("scene_solo", !mt_rule("scene_solo")); }
function mt_rule_chat() { return mt_rule("chat") == true; }
function mt_toggle_chat() { mt_rule_set("chat", !mt_rule("chat")); }
// The joiner's villager row shows the host's rule; this is true while it is on but the host's sync has stopped itself.
// Without a block (an older host) the row shows what her sync really does, and there is no Paused note.
function mt_rule_npc() { return mt_rules_known() ? (mt_rule("npc") == true) : mt_npc_sync_enabled(); }
function mt_npc_rule_paused() { return mt_role() == "join" && mt_rules_known() && mt_rule("npc") == true && !mt_npc_sync_enabled(); }

// Recipes and cosmetics for both (MpUnlocks.gml): the host's rule "unlocks" (config key share_unlocks, row in the Co-op tab), the
// joiner follows it through the rule block; a host without the rule counts as on.
function mt_rule_share_unlocks() { return mt_rule("unlocks") != false; }
function mt_toggle_share_unlocks() { mt_rule_set("unlocks", !mt_rule_share_unlocks()); }

// Custom title screen (MpTitleArt.gml), config key title_art. Read when the title opens, so a change counts from the next opening.
function mt_title_art_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "title_art"] != false);
}

function mt_toggle_title_art() {
    var _rt = __mt_runtime();
    _rt.title_art        = !mt_title_art_enabled();
    _rt.config.title_art = _rt.title_art;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

// New chests outside the vanilla rooms (MpChests.gml): the host's rule "chests" (config key chests_anywhere, row in the Co-op tab), the
// joiner follows it through the rule block; a host without the rule counts as on.
function mt_rule_chests_anywhere() { return mt_rule("chests") != false; }
function mt_toggle_chests_anywhere() { mt_rule_set("chests", !mt_rule_chests_anywhere()); }

// AP-19 (MpLobby.gml): the rows of the Co-op tab for the rules that were fixed until 1.0. A host without them counts as today.
function mt_rule_pause_any() { return mt_rule("pause") != "host"; }
function mt_toggle_pause() { mt_rule_set("pause", mt_rule_pause_any() ? "host" : "any"); }
function mt_rule_scene_wait() { return mt_rule("scene_wait") != false; }
function mt_toggle_scene_wait() { mt_rule_set("scene_wait", !mt_rule_scene_wait()); }
function mt_rule_scene_tp() { return mt_rule("scene_tp") != false; }
function mt_toggle_scene_tp() { mt_rule_set("scene_tp", !mt_rule_scene_tp()); }
function mt_rule_bed_rest() { return mt_rule("bed_rest") != false; }
function mt_toggle_bed_rest() { mt_rule_set("bed_rest", !mt_rule_bed_rest()); }
function mt_rule_craft_time() { return mt_rule("craft_time") != false; }
function mt_toggle_craft_time() { mt_rule_set("craft_time", !mt_rule_craft_time()); }
function mt_rule_house2() { return mt_rule("house2") != false; }
function mt_toggle_house2() { mt_rule_set("house2", !mt_rule_house2()); }
function mt_rule_kids_grow() { return mt_rule("kids_grow") != false; }
function mt_toggle_kids_grow() { mt_rule_set("kids_grow", !mt_rule_kids_grow()); }
function mt_rule_mine_down() { return mt_rule("mine_down") != false; }
function mt_toggle_mine_down() { mt_rule_set("mine_down", !mt_rule_mine_down()); }
// Festivals as a team (MpFest.gml reads this, AP-20); default against each other.
function mt_rule_fest_team() { return mt_rule("fest") == "team"; }


// Extension (test) (MpExt.gml): off unless set (config key ext_test). Solo and the host decide; the joiner shows what the host's world says.
function mt_ext_test_enabled() {
    if (!mp_ext_pkg()) { return false; } // the data is the optional package MistriaTogetherExt; without it the switch is dead
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    if (_rt.role == "join") { return mp_ext_on(); }
    return (_rt[$ "ext_test"] == true);
}

// Not for the joiner: the host's switch counts. The world fact follows within half a second (mp_ext_tick).
function mt_toggle_ext_test() {
    if (mt_role() == "join") { return; }
    var _rt = __mt_runtime();
    _rt.ext_test         = !mt_ext_test_enabled();
    _rt.config.ext_test  = _rt.ext_test;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

// Diag reports on (config key diag_reports, default true, and her consent, E25): MpDiag.gml; the relay reads it from the control file.
function mt_diag_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "diag_reports"] != false) && mp_diag_consent() == true; // E25: nothing goes out without her consent (MpDiag.gml)
}

function mt_toggle_diag() {
    var _rt = __mt_runtime();
    var _on = !mt_diag_enabled();
    if (_on) { mp_diag_consent_set(true); } // ticking the row is her consent
    _rt.diag_reports        = _on;
    _rt.config.diag_reports = _rt.diag_reports;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_write_control(); // the net part stops (and drops what it holds) at once, not at the next role change
}

// Update channel (AP-23, U-2): the net part reads momi_mp/channel_want at its next start (net_main.c update_channel) and fetches that
// channel's releases from GitHub; without the file it keeps the channel of the installation (momi_mp/channel, written by the setup scripts).
// A beta installation can move to stable (1.0.0 and later); a stable one never offers the beta, so no tap moves it down by accident.
// "Stable" is the marker "stable <version>" of the 1.0 setup, or an update of the stable channel that went in (update/installed.json).
function mt_install_is_stable() {
    var _m = mp_dir() + "/channel";
    var _mark = file_exists(_m) ? string_lower(string_trim(read_text_file(_m))) : "";
    if (string_pos("stable", _mark) == 1) { return true; }
    var _i = try_read_json_file(mp_dir() + "/update/installed.json", undefined, false);
    return is_struct(_i) && _i[$ "channel"] == "stable";
}
function mt_update_channels() { return mt_install_is_stable() ? ["stable"] : ["beta", "stable"]; }
function mt_update_channel() {
    var _rt = __mt_runtime();
    if (_rt[$ "upd_channel"] == undefined) {
        var _f = mp_dir() + "/channel_want";
        var _w = file_exists(_f) ? string_lower(string_trim(read_text_file(_f))) : "";
        // as net_main.c update_channel: the wish, else the installation's marker (setup scripts: "beta <version>"), else stable
        var _m = mp_dir() + "/channel";
        if (_w != "beta" && _w != "stable") { _w = (file_exists(_m) && string_pos("beta", string_lower(read_text_file(_m))) == 1) ? "beta" : "stable"; }
        // a stable installation does not follow an old wish for the beta (the net part would): the file says stable then
        if (_w == "beta" && mt_install_is_stable()) { _w = "stable"; save_text_file(_f, "stable\n"); }
        _rt.upd_channel = _w;
    }
    return _rt.upd_channel;
}
function mt_toggle_update_channel() {
    var _rt = __mt_runtime();
    var _list = mt_update_channels();
    var _i = array_get_index(_list, mt_update_channel());   // -1 (a channel not offered here) moves to the first
    _rt.upd_channel = _list[(_i + 1) mod array_length(_list)];
    save_text_file(mp_dir() + "/channel_want", _rt.upd_channel + "\n");
}

// Automatic updates: the net part reads momi_mp/updates_want while the game runs (net_main.c, update.c mp_update_off): "off" ends checks
// and downloads and takes back what waits for the next start. No file or a damaged one is on.
function mt_updates_enabled() {
    var _rt = __mt_runtime();
    if (_rt[$ "upd_auto"] == undefined) {
        var _f = mp_dir() + "/updates_want";
        _rt.upd_auto = true;
        if (file_exists(_f)) {
            try { // an empty file may throw; the same rule as mp_update_off_wanted (update.c), its 256 bytes too
                var _t = read_text_file(_f);
                _rt.upd_auto = string_length(_t) > 256 || string_lower(string_trim(_t)) != "off";
            } catch (_e) { _rt.upd_auto = true; }
        }
    }
    return _rt.upd_auto;
}
function mt_toggle_updates() {
    var _rt = __mt_runtime();
    _rt.upd_auto = !mt_updates_enabled();
    save_text_file(mp_dir() + "/updates_want", _rt.upd_auto ? "on\n" : "off\n");
}

// "What's new" window once per version (config key news_popup, MpTitle.gml); the Co-op menu row "What's new" stays either way.
function mt_news_popup_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "news_popup"] != false);
}

function mt_toggle_news_popup() {
    var _rt = __mt_runtime();
    _rt.news_popup        = !mt_news_popup_enabled();
    _rt.config.news_popup = _rt.news_popup;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

function mt_apply_interval(_text) {
    var _rt = __mt_runtime();
    var _n  = mt_parse_port(_text);
    if (_n == undefined || _n < 1 || _n > 30) {
        mmapi_log_warn(MT_MOD, "sync interval must be 1-30; left unchanged");
        mmapi_log_flush(MT_MOD);
        return;
    }
    _rt.sync_interval        = _n;
    _rt.config.sync_interval = _n;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
}

function mt_write_control() {
    var _rt = __mt_runtime();
    // A rewrite of unchanged settings leaves the relay running (it restarts only on real changes), so queued events stay.
    var _key = mt_role() + "|" + string(_rt[$ "join_code"] ?? "");
    if (_key != _rt[$ "control_key"]) { mp_events_reset(); }
    _rt.control_key = _key;
    _rt.control_seq = ((_rt[$ "control_seq"] == undefined) ? 0 : _rt.control_seq) + 1;
    var _ctrl = {
        mode: mt_role(),
        ip:   string(_rt.host_ip),
        port: _rt.port,
        join_code: string(_rt[$ "join_code"] ?? ""),
        steam: mt_steam_enabled(),
        diag: mt_diag_enabled(), // the relay's report sender (DiagReporter) reads this
        join: mt_rule("join"),    // who may join this host; only the net part in the game enforces it (S17b), the relay ignores it
        forget: _rt[$ "lobby_forget"] ?? 0, // Remove in the lobby (AP-12): a new value voids pin and invitations
        seq:  _rt.control_seq,
    };
    // The farm's salt for her Steam key (FigureKey.Of), only from a loaded world: a salt made on the title would not be the farm's.
    if (_ctrl.mode == "host" && mt_fh_enabled() && instance_exists(obj_ari)) { _ctrl.fh_salt = mt_fh_salt(); }
    _rt.ctl_salt = _ctrl[$ "fh_salt"]; // mt_fhn_salt_tick: a salt the control did not carry yet goes again
    // An invitation accepted over Steam: the relay joins with the invitation's key (MpInvite.gml).
    if (_ctrl.mode == "join" && mt_is_number(_rt[$ "invite"])) { _ctrl.invite = _rt.invite; }
    mp_chan_put_control(_ctrl); // memory channel or mp_control.json (MpChannel.gml)
    mmapi_log_info(MT_MOD,
        "control -> " + _ctrl.mode + " " + _ctrl.ip + ":" + string(_ctrl.port)
        + " (seq " + string(_ctrl.seq) + ")");
    mmapi_log_flush(MT_MOD);
}

// _restoring: the role comes back with a loaded save. No backup save then (the save is on disk already,
// and loading must not show a save toast); the first world taken over needs no backup either.
function mt_set_role(_new_role, _restoring = false) {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    var _old_role = mt_role();
    if (_new_role == _old_role) {

        mt_write_control();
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
        if (instance_exists(obj_ari)) { mt_hard_save("activating " + _new_role, _new_role); }
        else { _rt.backup_due = _new_role; } // chosen on the title: the first settled frame in the world saves (mt_backup_due)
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
    // Open again in the running world: his marks of her events and money are gone, so her game is not continued. She takes the figure he holds.
    if (_old_role == "host") { global.mp_fh_ep = undefined; }
    global.mp_ql_seen     = undefined; // quest rewards had in that world (MpProgress.gml mp_ql_key)
    global.mp_grid_loc    = -1;
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
    global.mp_animal_prev = {};
    global.mp_bell_due    = {};
    // Ask again until a world arrives (a lost ask or link; his relay waits while his game is outside its world).
    if (_new_role == "join") { global.mp_resync_wait = MP_RESYNC_RETRY_TICKS; }

    // A host without a code lets anyone with the address in; make one, the row shows it for the partner.
    if (_new_role == "host" && string(_rt[$ "join_code"] ?? "") == "") {
        _rt.join_code        = mt_new_code(); // the same strong code as "New invite code": a 6-hex one draws the weak-code tip
        _rt.config.join_code = _rt.join_code;
        mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    }

    mt_lobby_run_reset(); // the lobby (and a joiner's rules of the old host) belong to the role they were made in
    _rt.role            = _new_role;
    if (_new_role != "join") { _rt.invite = undefined; }
    global.mp_last_weather = undefined;

    mt_write_control();
    mt_modsave_write();
    mt_menu_refresh();
}

// Pick Solo / Open my farm / Join a farm in the game's own options popup (as SettingsMenu.gml:308-318).
function mt_pick_role() {
    create_options_popup(
        ANCHOR.wrap_for_local(mt_str("popup_role")),
        List("off", "host", "join"),
        mt_role_label,
        mt_role_picked,
        __mt_runtime().menu.new_pilot(),
        1);
}

// The Steam invitation answered before stays while it still serves (a token join has no code to fall back on);
// it goes once the role changes or it ran out (invite_expired forever).
function mt_role_picked(_role) {
    var _rt = __mt_runtime();
    if (_role != mt_role() || (_rt[$ "status_data"] ?? {})[$ "detail"] == "invite_expired") { _rt.invite = undefined; }
    mt_set_role(_role);
    mp_diag_ask_on_role(_role); // E25: the first co-op start asks, here as on the title
}

// ---------------------------------------------------------------- per save (mmapi_modsave.gml:24)

// Role, invite code and host address, kept next to each save, plus bonds and the chests of rooms the game does not save.
// _live false (write outside a game save): the chests as of the last save, so the file is never ahead of the game's save.
function mt_modsave_data(_live = true) {
    var _rt = __mt_runtime();
    if (_rt[$ "es_busy"] == true) { _live = false; } // emergency save (MpCrashSave.gml): the chests as of the last real save
    // adopted: this save holds the host's world (MpWorld mp_world_apply), so the join backup must never be refreshed from it.
    var _d = { role: mt_role(), join_code: string(_rt[$ "join_code"] ?? ""), host_ip: string(_rt.host_ip), adopted: global.mp_world_adopted == true };
    var _bonds = mp_bond_save(); // MpMarriage.gml: only once there is a bond
    if _bonds != undefined { _d.bonds = _bonds; }
    var _ich = mp_ich_data(_live); // MpChests.gml
    if _ich != undefined { _d.ichests = _ich; }
    var _lbl = mt_sorter_save(); // MpSorter.gml: the chest names
    if _lbl != undefined { _d.clabels = _lbl; }
    if struct_names_count(global.mt_sortbox) > 0 { _d.csbox = global.mt_sortbox; } // MpSorter.gml: the sort chests
    if struct_names_count(global.mt_icon_map) > 0 { _d.cimap = global.mt_icon_map; } // MpSorter.gml: what the chest icons sort
    var _due = mp_scene_due_save(_live); // MpIntro.gml: scenes that still wait for both players
    if _due != undefined { _d.due = _due; }
    var _es = global[$ "mp_es_extra"]; // the emergency slot's own chests and scenes (MpCrashSave.gml), kept by every later save
    if (is_struct(_es) && _es.ident == mp_ich_save_ident()) { _d.emergency = _es; }
    mt_fht_side(_d); // her temporary save (temp, farm) or the host's figure files (fh), MpFarmhandTitle.gml
    var _pn = is_struct(global[$ "mp_partner"]) ? global.mp_partner[$ "name"] : undefined;
    var _host = (is_string(_pn) && _pn != "") ? _pn : global[$ "mp_guest_host"]; // her guest save names its host for the title's notice (MpTitle.gml)
    if (_d.adopted && is_string(_host)) { _d.host = _host; }
    // her net part may briefly run as host (Steam listen after a drop): then mp_world_id is her own id, never the host farm (real PCs 15.12.2026)
    var _wid = (mt_role() == "join" && !mp_is_host()) ? mp_world_id() : "";
    if (_wid == "") { _wid = global[$ "mp_guest_wid"] ?? ""; }
    if (_d.adopted && _wid != "") { _d.wid = _wid; } // the host's farm this guest save holds: the title starts it only for him (MpSaves)
    _d.hown = global.mp_hearts_migrate != true; // hearts per player: this save has its own (MpProgress.gml mp_prog_snap_hearts)
    mp_rom_save(_d); // the farm's rule hearts and the romance migration marker (MpRomance.gml)
    mt_wf_save(_d, _live); // the lost and found: the host's applied step ids, her unconfirmed steps (MpWorldFacts.gml)
    mt_fest_save(_d, _live); // the festival day's entries and verdict (MpFest.gml)
    if (mt_role() != "join" && !_d.adopted) { _d.rules = mt_rules_farm_save(_rt.rules, global[$ "mp_rules_extra"]); } // the farm's rules (U1); a guest save follows its host
    mt_kids_save(_d); // the farm's children, host; her hand-over list (MpChildren.gml)
    try { mt_looks_save(_d); } catch (_lke) { show_debug_message("[MT] looks save: " + string(_lke)); } // own pictures she wears, and the ones not installed (MpLooks.gml)
    return _d;
}

// One rule for "this save holds the host's world": the join backup (MpMenu mt_hard_save) and the Load Game tag (MpSaves).
function mt_save_adopted(_d) {
    return is_struct(_d) && (_d[$ "adopted"] ?? (_d[$ "role"] == "join")) == true;
}

// The role is only set aside here: mt_restore_role sets it once obj_ari exists.
// A role picked on the title screen before loading wins, with its code and address.
function mt_modsave_load(_data) {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    _rt.pending_role = undefined;
    // No "adopted" (file from 5.2.0-beta3.x or older): those restored a join save as adopted, so must we, or the
    // first join after the update replaces her own-farm backup with the host's world (MpMenu mt_hard_save).
    global.mp_world_adopted = mt_save_adopted(_data);
    global.mp_guest_host = is_struct(_data) && is_string(_data[$ "host"]) ? _data.host : undefined;
    global.mp_guest_wid  = is_struct(_data) && is_string(_data[$ "wid"]) ? _data.wid : undefined;
    global.mp_hearts_migrate = global.mp_world_adopted && _data[$ "hown"] != true; // a co-op save from before 5.5.8: shared hearts once
    mp_bond_load(_data);
    // The sidecar is one file per farm: the emergency slot has its own chests and scenes inside it (MpCrashSave.gml).
    var _es = is_struct(_data) ? _data[$ "emergency"] : undefined;
    global.mp_es_extra = is_struct(_es) ? _es : undefined;
    mp_ich_load(_data); // MpChests.gml
    mt_sorter_load(_data); // MpSorter.gml
    mp_scene_due_load(_data); // MpIntro.gml
    mt_fht_side_load(_data); // MpFarmhandTitle.gml
    mt_wf_load(_data); // MpWorldFacts.gml
    mt_fest_load(_data); // MpFest.gml
    mt_modsave_rules_load(_data);
    mt_looks_load(_data); // MpLooks.gml
    if (is_struct(_es) && mp_is_emergency_path(instance_exists(Game) ? Game.last_serde_path : undefined)) {
        // The slot's own chests and scenes go into the rooms; what the file holds for the last real save stays as it was.
        var _ich = global.mp_ich_saved, _due = global.mp_due_box.saved;
        mp_ich_load(_es);
        mp_scene_due_load(_es);
        global.mp_ich_saved = _ich;
        global.mp_due_box.saved = _due;
    }
    if (!is_struct(_data) || mt_role() != "off") { return; }
    // An empty code in the file (cleared once, or written before the title's code prompt set one) must not undo the
    // code the config holds: a host would get a fresh random code, a joiner "code_needed" after a plain Continue.
    var _code = _data[$ "join_code"];
    if (is_string(_code) && string_trim(_code) != "" && string_trim(_code) != "undefined") { _rt.join_code = string_copy(string_trim(_code), 1, 32); }
    var _ip = _data[$ "host_ip"];
    if (is_string(_ip) && string_trim(_ip) != "") { _rt.host_ip = string_trim(_ip); }
    var _role = _data[$ "role"];
    if (_role == "host" || _role == "join") { _rt.pending_role = _role; }
}

// The farm's own rules (U1) over the config, which stays the choice for new farms; a save without them (5.5) keeps the config's values
// and gets them with its next save. A guest save has none: her rules are the host's (global.mp_rules).
function mt_modsave_rules_load(_data) {
    var _rt = __mt_runtime();
    var _saved = (is_struct(_data) && !mt_save_adopted(_data)) ? _data[$ "rules"] : undefined;
    global.mp_rules_extra = mt_rules_farm_extra(_saved);
    var _n = mt_rules_farm_load(_saved, mt_rules_from_config(_rt.config), undefined); // the farm's, else the config's
    // What he set in the lobby this time stays (its guest saw it). Rules he did not touch there turn to the farm's after the start:
    // the guest sees them with the next block (her ready drops, the note says the rules changed) and in the head of the world copy.
    _n = mt_rules_farm_load(_n, _rt.rules, _rt[$ "rules_title"]);
    _rt.rules_title = {};
    var _same = true;
    var _keys = struct_get_names(_n);
    for (var _i = 0; _i < array_length(_keys); _i++) { if (_rt.rules[$ _keys[_i]] != _n[$ _keys[_i]]) { _same = false; } }
    _rt.rules = _n;
    if (!_same) { mt_lobby_run_rules_changed(); }
}

function mt_restore_role() {
    var _rt = __mt_runtime();
    var _p = _rt[$ "pending_role"];
    if (_p == undefined) { return; }
    _rt.pending_role = undefined;
    mt_set_role(_p, true);
}

// Choosing Solo or a new code is not followed by a game save, so the file is written right away. Only in the
// world: the automatic switch to Solo on the title screen (MpBoot) must not be remembered.
function mt_modsave_write() {
    if (!instance_exists(obj_ari)) { return; }
    try {
        var _dir = mmapi_mod_data_dir(MT_MOD) + "/saves";
        if (!directory_exists(_dir)) { directory_create(_dir); }
        // Same file MMAPI uses for this save (prefix from the save path, mmapi_modsave.gml:30-44).
        var _prefix = mmapi_modsave_prefix(exact_save_path(Game.unique_identifier, false));
        save_json_file(mmapi_modsave_file(MT_MOD, _prefix), mt_modsave_data(false));
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "could not remember the co-op role for this save: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// ---------------------------------------------------------------- window focus (Window.gml:36-66)

// While the partner is connected, a window in the background must not stop the clock. The player's own
// "pause_on_unfocus" stays as it is: the game saves the whole settings file whenever any setting changes, so a value
// switched off for the session would be written to disk for good. Instead the pause the game sets on losing focus is
// lifted again at once (the same two steps as on regaining focus). _check_partner: look at the relay status again.
function mt_unfocus_tick(_check_partner) {
    var _rt = __mt_runtime();
    if (_check_partner) { _rt.partner_up = mp_partner_connected(); }
    if (_rt[$ "partner_up"] != true || !has_flag(PAUSE_STATUS, PauseStatus.WINDOW)) { return; }
    PAUSE_STATUS = remove_flag(PAUSE_STATUS, PauseStatus.WINDOW);
    if (SETTINGS.get("pause_audio_on_unfocus")) { tango_pause_all(false); }
}

function mt_apply_ip(_text) {
    var _rt = __mt_runtime();
    var _s  = string_trim(string(_text));
    if (_s == "") { return; }
    _rt.host_ip        = _s;
    _rt.config.host_ip = _s;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_write_control();
    mt_modsave_write();
}

function mt_apply_join_code(_text) {
    if (!is_string(_text)) { return; } // string(undefined) would become the code "undefined" (Lab B 14.12.2026)
    var _rt = __mt_runtime();
    var _s  = string_trim(_text);
    if (_s == "-" || _s == "none") { // the text popup refuses an empty entry, so these clear the code
        if (mp_is_host()) { return; } // a farm without a code does not open: the host keeps hers, a joiner may clear
        _s = "";
    }
    if (string_length(_s) > 32) { _s = string_copy(_s, 1, 32); }
    _rt.join_code        = _s;
    _rt.config.join_code = _s;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_write_control();
    mt_modsave_write();
    mt_menu_refresh(); // the tip under the code row appears or goes with the new code
}

// Same rule as the relay (RelayProtocol.IsUsableCode): no code, or the bare default key, would let anyone who reaches the host join.
function mt_code_usable(_code) {
    var _c = string_lower(string_trim(string(_code)));
    return (_c != "" && _c != "momi-mp");
}

// Same rule as the relay (RelayProtocol.IsWeakCode): fewer than 10 characters, or fewer than 5 different ones. Only a tip, never a block.
function mt_code_weak(_code) {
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
function mt_new_code() {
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

function mt_apply_port(_text) {
    var _rt = __mt_runtime();
    var _s  = string_trim(string(_text));
    var _n  = mt_parse_port(_s);
    if (_n == undefined) {
        mmapi_log_warn(MT_MOD, "'" + _s + "' is not a valid port; left unchanged");
        mmapi_log_flush(MT_MOD);
        return;
    }
    _rt.port        = _n;
    _rt.config.port = _n;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    mt_write_control();
}

function mt_parse_port(_text) {
    var _len = string_length(_text);
    if (_len == 0) { return undefined; }
    for (var _i = 1; _i <= _len; _i++) {
        if (string_pos(string_char_at(_text, _i), "0123456789") == 0) { return undefined; }
    }
    var _n = floor(real(_text));
    if (_n < 1 || _n > 65535) { return undefined; }
    return _n;
}

function mt_sanitize_instance(_s) {
    var _out = "";
    for (var _i = 1; _i <= string_length(_s); _i++) {
        var _c = string_char_at(_s, _i);
        if (string_pos(_c, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") > 0) {
            _out += _c;
        }
    }
    return _out;
}

function mt_instance_label(_id) {
    if (_id == undefined || _id == "") { return mt_str("instance_main"); }
    return string(_id);
}

function mt_set_instance(_id) {
    var _rt = __mt_runtime();
    _rt.instance_id = mt_sanitize_instance(string(_id));
    mt_write_control();
}

function mt_cycle_instance() {
    var _rt   = __mt_runtime();
    var _cur  = _rt[$ "instance_id"];
    if (_cur == undefined) { _cur = ""; }
    var _slots = ["", "p2", "p3", "p4"];
    var _idx   = 0;
    for (var _i = 0; _i < array_length(_slots); _i++) {
        if (_slots[_i] == _cur) { _idx = _i; break; }
    }
    _idx = (_idx + 1) % array_length(_slots);
    mt_set_instance(_slots[_idx]);
}

// Backup of the player's own farm before the first co-op session. One fixed file per role, written once and never
// overwritten, so role changes no longer add a save to the Load list each time. The ident is digits only: the Load
// list parses the file name and rebuilds the path from the digits (SaveManager.gml:57-69). The marker file in the
// mod data keeps a vanished or unreadable .sav from being replaced by a later state. No "save complete" toast.
#macro MT_BACKUP_IDENT_HOST 1000000001
#macro MT_BACKUP_IDENT_JOIN 1000000002

// The backup owed since the role was chosen on the title (mt_set_role): once the world is there and no load fade
// or scene holds it. Called from the frame (MpBoot) while obj_ari exists.
function mt_backup_due() {
    var _rt   = __mt_runtime();
    var _role = _rt[$ "backup_due"];
    if (_role == undefined || _role != mt_role() || mp_world_fade_blocked()) { return; }
    _rt.backup_due = undefined;
    mt_hard_save("activating " + _role, _role);
}

function mt_hard_save(_reason, _role) {
    if (!instance_exists(obj_ari)) {
        mmapi_log_info(MT_MOD,
            "hard save skipped (" + string(_reason) + "): not in-world");
        mmapi_log_flush(MT_MOD);
        return false;
    }

    var _ok = false;
    try {
        var _ident  = (_role == "host") ? MT_BACKUP_IDENT_HOST : MT_BACKUP_IDENT_JOIN;
        var _path   = exact_save_path(Game.unique_identifier, true, _ident);
        var _dir    = mmapi_mod_data_dir(MT_MOD);
        var _mname  = "backup_" + string(Game.unique_identifier) + "_" + string(_role) + ".json";
        var _marker = _dir + "/" + _mname;
        mt_legacy_adopt_marker(_marker, _mname);
        // A join from her own world refreshes the backup (weeks of solo play since the last join would otherwise be lost
        // on a restore); a join from an adopted world keeps it, or the host's farm would replace her own.
        if ((_role != "join" || global.mp_world_adopted) && (file_exists(_path) || file_exists(_marker))) {
            mmapi_log_info(MT_MOD, "hard save kept (" + string(_reason) + "): backup exists");
            mmapi_log_flush(MT_MOD);
            return true;
        }
        ARI.save_position = mp_save_position(); // never outside the house (MpDay.gml)
        save_game(_path); // does not report a failure (SaveGame.gml:279-291): the game shows its own popup
        _ok = file_exists(_path); // no marker for a save that did not land, or the backup would never be retried
        if (_ok) {
            if (!directory_exists(_dir)) { directory_create(_dir); }
            save_json_file(_marker, { reason: string(_reason) });
            mmapi_log_info(MT_MOD, "hard save written (" + string(_reason) + ")");
        } else {
            mmapi_log_warn(MT_MOD, "hard save missing after save_game (" + string(_reason) + ")");
        }
    } catch (_e) {
        mmapi_log_warn(MT_MOD,
            "hard save failed (" + string(_reason) + "): " + string(_e));
    }
    mmapi_log_flush(MT_MOD);
    return _ok;
}

function mt_status_text() {
    var _rt = __mt_runtime();
    // Solo without the Steam box: nothing to report. With it, the relay's wait mode says whether invitations can arrive.
    if (mt_role() == "off" && !mt_steam_enabled()) { return mt_str("status_solo"); }
    // Without a code the relay does not start at all, so say so here instead of "helper isn't running".
    // An invitation carries its own key, so a joiner coming from one needs no saved code.
    if (mt_role() != "off" && !mt_is_number(_rt[$ "invite"]) && !mt_code_usable(_rt[$ "join_code"] ?? "")) { return mt_str("status_code_needed_" + mt_role()); }

    var _fc = (_rt[$ "status_fc"] == undefined) ? 0 : _rt.status_fc;
    if (_fc <= 0) {
        mt_status_refresh();
        _rt.status_fc = MT_STATUS_READ_FRAMES;
    } else {
        _rt.status_fc = _fc - 1;
    }

    return (_rt[$ "status_text"] == undefined) ? mt_str("status_relay_off") : _rt.status_text;
}

function mt_status_refresh() {
    var _rt   = __mt_runtime();
    var _path = mp_dir() + "/mp_status.json";

    if (!file_exists(_path)) {
        // In the beta the net part in the game writes the status; no file there means it never started.
        _rt.status_text     = mt_str(file_exists(mp_dir() + "/channel") ? "status_net_missing" : "status_relay_off");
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

    if (_rt.status_stale >= MT_STATUS_STALE_MAX) {
        _rt.status_text = mt_str("status_relay_off");
        _rt.status_data = undefined;
        return;
    }

    _rt.status_data = _data; // the title's waiting page reads state / role / peers from it (MpTitle.gml)
    _rt.status_text = mt_status_format(_data);
    // the memory channel broke for good: the net part still shows its last state, but nothing is exchanged any more
    if (mp_chan().falls > 0 && mp_chan_mode(false) == "off") { _rt.status_text = mt_str("status_net_stopped"); }
}

function mt_status_format(_data) {
    var _state = _data[$ "state"];
    if (!is_string(_state)) { _state = "idle"; }

    var _peers = _data[$ "peers"];
    if (!mt_is_number(_peers)) { _peers = 0; }
    _peers = floor(real(_peers));

    var _d = _data[$ "detail"];
    // The net part in the game says why co-op is off as a whole (mp_status.json "reason", S17a).
    var _why = _data[$ "reason"];
    if (_why == "old_relay_running" || _why == "net_stopped") { return mt_str("status_" + _why); }
    if (_state == "idle" && mt_role() == "off") {
        // Waiting for Steam invites (SteamInviteListener): ready, or Steam is not there.
        if (_d == "steam_waiting") { return mt_str("status_steam_waiting"); }
        if (_d == "steam_off") { return mt_str("status_steam_off_solo"); }
        return mt_str("status_solo");
    }
    if (_state == "connected")  { return mt_tr("status_connected_one", [mt_partner_name()]); }
    if (_state == "listening") {
        if (_peers > 0) { return mt_tr("status_hosting", [mt_partner_name()]); }
        // The Steam door reports its own trouble while the farm stays open over the network (PeerEvents.Status).
        if (_data[$ "detail"] == "steam_off") { return mt_str("status_hosting_steam_off"); }
        return mt_str("status_hosting_waiting");
    }
    if (_state == "connecting") { return mt_str("status_connecting"); }
    if (_state == "error") {
        // The relay reports a fixed reason (RelayListener.StatusKeyFor); anything else gets the general text.
        if (_d == "code_needed") { return mt_str("status_code_needed_" + mt_role()); }
        if (_d == "wrong_code" || _d == "unreachable" || _d == "session_full" || _d == "steam_off" || _d == "steam_no_partner" || _d == "port_busy" || _d == "unreachable_steam" || _d == "invite_expired" || _d == "version_mismatch" || _d == "invite_only" || _d == "invite_needed" || _d == "invite_waits") { return mt_str("status_" + _d); }
        return mt_str("status_error");
    }
    return mt_str("status_idle");
}

// The partner's name from the last state the relay passed on (MpManager mp_read_state).
function mt_partner_name() {
    var _p = global[$ "mp_partner"];
    var _n = is_struct(_p) ? _p[$ "name"] : undefined;
    return (is_string(_n) && _n != "") ? _n : mt_str("partner_unknown");
}

// For the start of a sentence: the fallback "your partner" gets a capital letter, a real name stays as it is.
function mt_partner_name_start() {
    var _n = mt_partner_name();
    return (_n == mt_str("partner_unknown")) ? (string_upper(string_char_at(_n, 1)) + string_delete(_n, 1, 1)) : _n;
}

function mt_role_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_role")), MT_ROW, true)
        .set_tap_callback(mt_pick_role, []);
    _element.text_label.set_max_width(50);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(100);
    _value.set_think_callback(function(_value) {
        _value.set_text(mt_role_label(mt_role()));
    }, [_value]);
}

// A value of three or more lines (a long invite code or host address) makes its row taller; MT_ROW holds two. From the value's think callback, once its text is set.
function mt_row_fit(_value, _element, _scroller) {
    var _more = _value.measure().y + 7 - _element.get_height();
    if (_more > 0) { _scroller.add_height_to_element(_element, _more); }
}

function mt_ip_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_host_ip")), MT_ROW, true)
        .set_tap_callback(function() {
            var _rt = __mt_runtime();
            mt_text_popup("popup_host_ip", string(_rt.host_ip), mt_apply_ip);
        }, []);
    _element.text_label.set_max_width(70);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84);
    _value.set_think_callback(function(_value, _element, _scroller) {
        _value.set_text(string(__mt_runtime().host_ip));
        mt_row_fit(_value, _element, _scroller);
    }, [_value, _element, _menu.option_scroller]);
}

// A row the player cannot use right now (the address and port while Play over Steam is on): dimmed, not selectable, no tap.
function mt_locked_row(_menu, _key, _value_key = "value_via_steam") {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str(_key)), MT_ROW, false);
    _element.set_soft_locked(); // the game's own look for a row that is off: its label turns half transparent (Node.gml add_text_label)
    _element.text_label.set_max_width(70);
    ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84)
        .set_text(mt_str(_value_key))
        .set_alpha(0.5);
}

// The update channel row: label left, the channel right; a tap moves to the next channel of mt_update_channels().
function mt_update_channel_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_update_channel")), MT_ROW, true);
    _element.set_tap_callback(mt_toggle_update_channel, []);
    _element.text_label.set_max_width(100);
    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(54);
    _value.set_think_callback(function(_value) { _value.set_text(mt_str("value_channel_" + mt_update_channel())); }, [_value]);
}

function mt_join_code_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_join_code")), MT_ROW, true)
        .set_tap_callback(function() {
            var _rt = __mt_runtime();
            mt_text_popup(mp_is_host() ? "popup_join_code_host" : "popup_join_code", string(_rt[$ "join_code"] ?? ""), mt_apply_join_code);
        }, []);
    _element.text_label.set_max_width(70);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(84);
    _value.set_think_callback(function(_value, _element, _scroller) {
        var _c = string(__mt_runtime()[$ "join_code"] ?? "");
        _value.set_text(_c == "" ? mt_str("join_code_empty") : _c);
        mt_row_fit(_value, _element, _scroller);
    }, [_value, _element, _menu.option_scroller]);
}

// Host only: opens the code popup with a fresh, strong code filled in; confirming the popup is what sets it.
function mt_new_code_row(_menu) {
    _menu.element(ANCHOR.wrap_for_local(mt_str("row_new_code")), MT_ROW, true)
        .set_tap_callback(function() {
            mt_text_popup("popup_join_code_host", mt_new_code(), mt_apply_join_code);
        }, []);
}

// The game's text box applies whatever is left in it on any close and blanks every key but Enter while it is open
// (Anchor.gml:194-201), so a proposed code could not be declined: Esc, read in the frame, empties the box and closes it.
function mt_text_popup(_title_key, _start, _callback, _args = [], _width = 120) {
    var _rt = __mt_runtime();
    _rt.tpopup = text_input_popup(ANCHOR.wrap_for_local(mt_str(_title_key)), _start, _width, _callback, _args); // _width: pixels, the box takes what fits
    _rt.tpopup_start = _start;
    _rt.tpopup_age = 0;
    return _rt.tpopup;
}

function mt_text_popup_tick() {
    var _rt = __mt_runtime();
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

function mt_code_tip_text() {
    return mt_str("hint_code_weak");
}

function mt_port_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_port")), MT_ROW, true)
        .set_tap_callback(function() {
            var _rt = __mt_runtime();
            mt_text_popup("popup_port", string(_rt.port), mt_apply_port);
        }, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(string(__mt_runtime().port));
    }, [_value]);
}

function mt_interval_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_interval")), MT_ROW, true)
        .set_tap_callback(function() {
            mt_text_popup("popup_interval", string(mt_sync_interval()), mt_apply_interval);
        }, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(string(mt_sync_interval()));
    }, [_value]);
}

function mt_instance_row(_menu) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str("row_instance")), MT_ROW, true)
        .set_tap_callback(mt_cycle_instance, []);
    _element.text_label.set_max_width(92);

    var _value = ANCHOR.text(_element)
        .set_align(Align.RightIn, Align.Middle)
        .set_x(-7)
        .set_lut(COMMON_LUT)
        .set_max_width(58);
    _value.set_think_callback(function(_value) {
        _value.set_text(mt_instance_label(__mt_runtime().instance_id));
    }, [_value]);
}

// A checkbox row like the game's own (SettingsMenu.gml:62-71).
// _enabled false: shown greyed out and skipped by the cursor (the game greys with half alpha, MapMenu.gml:52).
function mt_checkbox_row(_menu, _key, _getter, _tap, _enabled = true) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str(_key)), MT_ROW, _enabled);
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
function mt_status_row(_menu, _label_key = "row_status", _text_fn = mt_status_text, _height = MT_STATUS_ROW) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str(_label_key)), _height, false);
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

// A note under a row: at least MT_NOTE_ROW, else as tall as its text with the game's margin (InboxMenu.gml:206-211).
function mt_note_row(_menu, _key) {
    var _element = _menu.element(ANCHOR.wrap_for_local(mt_str(_key)), MT_NOTE_ROW, false);
    var _more = _element.text_label.measure().y + 8 - _element.get_height();
    if (_more > 0) { _menu.option_scroller.add_height_to_element(_element, _more); }
}

function mt_open_category() {
    var _rt   = __mt_runtime();
    var _menu = _rt.menu;
    if (_menu == undefined) { return; }

    mt_config_ensure_loaded();
    var _role = mt_role();

    mt_note_row(_menu, "subtitle");
    if (mt_changelog_text() != undefined) {
        _menu.element(ANCHOR.wrap_for_local(mt_str("news_menu")), MT_ROW, true).set_tap_callback(mt_changelog_open, []);
    }
    mt_status_row(_menu);
    if _role != "off" { mt_status_row(_menu, "row_bond", mp_bond_text, MT_BOND_ROW); }
    if _role != "off" && mp_divorce_kind() != undefined { // the partner or a villager spouse (MpMarriage.gml, asks once more)
        _menu.element(ANCHOR.wrap_for_local(mt_str(mp_divorce_engaged() ? "row_unengage" : "row_divorce")), MT_ROW, true).set_tap_callback(mp_divorce_open, []);
    }
    if _role != "off" { mt_kids_rows(_menu, MT_ROW); } // the wish for a child, married to the partner (MpChildren.gml)
    if _role != "off" { mt_kt_rows(_menu, MT_ROW); } // a task per grown-up child (MpKidsTask.gml)
    mt_role_row(_menu);
    var _steam = mt_steam_enabled();
    if (_role == "join") {
        if (_steam) { mt_locked_row(_menu, "row_host_ip"); } else { mt_ip_row(_menu); }
    }
    if (_role != "off")  { mt_join_code_row(_menu); }
    if (_role == "host") { mt_new_code_row(_menu); }
    if (_role == "host") {
        var _code = string(_rt[$ "join_code"] ?? "");
        if (mt_code_usable(_code) && mt_code_weak(_code)) {
            mt_status_row(_menu, "row_code_tip", mt_code_tip_text, MT_BOND_ROW);
        }
    }
    // Also while playing solo: the box is what lets Steam invitations arrive (MpInvite.gml).
    mt_checkbox_row(_menu, (_role == "off") ? "row_steam_off" : "row_steam", mt_steam_enabled, mt_toggle_steam);
    if (_role == "join" && _steam) { mt_note_row(_menu, "note_steam_locked"); }
    if (_role == "host" && _steam) {
        _menu.element(ANCHOR.wrap_for_local(mt_str("row_invite_friend")), MT_ROW, true).set_tap_callback(mp_invite_open, []);
    }
    if (_role != "off")  { mt_checkbox_row(_menu, "row_show_status", mt_indicator_enabled, mt_toggle_indicator); }
    if (_role != "host") { // only the joiner takes a world copy (AP-51)
        mt_checkbox_row(_menu, "row_sync_fade", mt_sync_fade_enabled, mt_toggle_sync_fade);
        mt_note_row(_menu, "note_sync_fade");
    }
    // Also while playing solo; the joiner sees the host's choice and cannot change it.
    // Greyed out with a hint while the package is not installed (MpExt.gml mp_ext_pkg).
    var _ext_pkg = mp_ext_pkg();
    mt_checkbox_row(_menu, "row_ext_test", mt_ext_test_enabled, mt_toggle_ext_test, _ext_pkg && _role != "join");
    mt_note_row(_menu, !_ext_pkg ? "note_ext_test_missing" : (_role == "join") ? "note_ext_test_join" : "note_ext_test");
    if (_role != "off")  {
        // Farm rules: the host's choice, the joiner sees his value (locked row and a note that says so, not only the faded look).
        mt_checkbox_row(_menu, "row_npc_sync", mt_rule_npc, mt_toggle_npc_sync, _role == "host");
        mt_note_row(_menu, (_role == "host") ? "note_npc_sync" : (mt_npc_rule_paused() ? "note_npc_sync_paused" : "note_npc_sync_join"));
        mt_checkbox_row(_menu, "row_scene_solo", mt_rule_scene_solo, mt_toggle_scene_solo, _role == "host");
        if (_role == "host") { mt_note_row(_menu, "note_scene_solo"); } // the joiner's note follows the block
        mt_checkbox_row(_menu, "row_chat", mt_rule_chat, mt_toggle_chat, _role == "host"); // MpChat.gml
        _menu.element(ANCHOR.wrap_for_local(mt_str("row_chat_send")), MT_ROW, true).set_tap_callback(mt_chat_open, []);
        mt_checkbox_row(_menu, "row_chests_anywhere", mt_rule_chests_anywhere, mt_toggle_chests_anywhere, _role == "host");
        mt_checkbox_row(_menu, "row_share_unlocks", mt_rule_share_unlocks, mt_toggle_share_unlocks, _role == "host");
        mt_checkbox_row(_menu, "row_bed", mt_rule_bed, mt_toggle_bed, _role == "host"); // married players' bed option (MpDay.gml)
        mt_checkbox_row(_menu, "row_pause_any", mt_rule_pause_any, mt_toggle_pause, _role == "host"); // MpPause.gml
        if (_role == "host") { mt_note_row(_menu, "note_pause"); }
        mt_checkbox_row(_menu, "row_scene_wait", mt_rule_scene_wait, mt_toggle_scene_wait, _role == "host"); // MpIntro.gml
        mt_checkbox_row(_menu, "row_scene_tp", mt_rule_scene_tp, mt_toggle_scene_tp, _role == "host"); // MpSceneTp.gml
        mt_checkbox_row(_menu, "row_mine_down", mt_rule_mine_down, mt_toggle_mine_down, _role == "host"); // MpMine.gml
        mt_checkbox_row(_menu, "row_bed_rest", mt_rule_bed_rest, mt_toggle_bed_rest, _role == "host"); // MpDay.gml
        mt_checkbox_row(_menu, "row_craft_time", mt_rule_craft_time, mt_toggle_craft_time, _role == "host"); // MpDay.gml
        mt_checkbox_row(_menu, "row_house2", mt_rule_house2, mt_toggle_house2, _role == "host"); // MpHouse2.gml
        mt_checkbox_row(_menu, "row_kids_grow", mt_rule_kids_grow, mt_toggle_kids_grow, _role == "host"); // MpKidsGrow.gml
        if (_role == "host") { mt_checkbox_row(_menu, "row_hearts_shared", mt_rule_hearts_shared, mt_toggle_hearts_shared); } // for new farms (MpRomance.gml)
        mt_note_row(_menu, mp_rom_shared() ? "note_hearts_shared" : "note_hearts_own");
    }
    // Under every host rule row (the joiner's rows are locked); a later host rule (chests anywhere) goes inside the block above.
    if (_role == "join") { mt_note_row(_menu, "lobby_rules_locked"); }
    if (_role != "host") {
        mt_note_row(_menu, "note_hard_save");
    }

    _rt.advanced_node = undefined; // no "Advanced" toggle any more: port and sync interval are always shown
    if (_role == "join" && _steam) { mt_locked_row(_menu, "row_port"); } else { mt_port_row(_menu); }
    mt_interval_row(_menu);
    mt_checkbox_row(_menu, "row_title_art", mt_title_art_enabled, mt_toggle_title_art);
    mt_note_row(_menu, "note_title_art");
    mt_checkbox_row(_menu, "row_news_popup", mt_news_popup_enabled, mt_toggle_news_popup);
    mt_checkbox_row(_menu, "row_diag", mt_diag_enabled, mt_toggle_diag);
    mt_note_row(_menu, "note_diag");
    mt_checkbox_row(_menu, "row_updates_auto", mt_updates_enabled, mt_toggle_updates);
    mt_note_row(_menu, "note_updates_auto");
    mt_update_channel_row(_menu);
    mt_note_row(_menu, "note_update_channel");
    // Test lab only: a second game on one PC, and joining without taking over the host's world (breaks the day sync).
    if (_rt.lab) {
        mt_instance_row(_menu);
        mt_checkbox_row(_menu, "row_sync_world", mt_sync_world_enabled, mt_toggle_sync_world);
    }
}

function mt_menu_refresh() {
    __mt_runtime().menu_dirty = true;
}

// Rebuild the open Co-op tab the way a tap on the tab does (SettingsMenu.gml:11-21). Called from the frame, and only
// once no popup is open: the role popup is still inside its button callback when the role changes.
function mt_menu_redraw_tick() {
    var _rt = __mt_runtime();
    if (_rt[$ "menu_dirty"] != true) { return; }
    var _m = _rt[$ "menu"];
    if (_m == undefined || _m[$ "active_page"] != MT_CATEGORY) { _rt.menu_dirty = false; return; }
    if (ANCHOR.get_menu(Menu.Popup) != undefined) { return; }
    _rt.menu_dirty = false;
    if (_m.option_scroller != undefined) { _m.option_scroller.free(); }
    _m.option_pilot.reset();
    _m.option_scroller = create_scroller(_m.journal.right_full_body);
    _m.option_scroller.subscribe_to_pilot(_m.option_pilot, 19, 3);
    mt_open_category();
    ANCHOR.set_active_pilot(_m.option_pilot);
    // After ticking Advanced the page would start at the top with the new rows out of sight: keep the selection on the
    // Advanced row and scroll to the end, where the rows appeared (the game's own scroller follows the selection the same way).
    if (_rt[$ "menu_follow_advanced"] == true) {
        _rt.menu_follow_advanced = false;
        if (_rt[$ "advanced_node"] != undefined) { _m.option_pilot.try_force_select(_rt.advanced_node); }
        _m.option_scroller.scroll_by_amount(10000);
    }
}

function mt_on_menu_opened(_ctx) {
    if (!is_struct(_ctx)) { return; }
    // Back on the title screen (Game.gml:58, no restart): the frame does not run there, so the session ends here.
    // The next save loaded must not inherit this session's role and baselines. A role chosen on the title
    // afterwards (Settings, Co-op) still counts.
    if (_ctx[$ "kind"] == Menu.Title) {
        global.mp_last_state = undefined;
        global.mp_world_adopted = false; // every load sets it again from its sidecar; New Game fires no game_loaded
        global.mp_guest_host = undefined;
        global.mp_guest_wid  = undefined;
        mp_bond_load(undefined); // the next save brings its own bond (or none); a running ceremony ends first
        mp_pet_feed_load(undefined); // feed receipts belong to the save; New Game fires no game_loaded
        mp_scene_due_load(undefined); // due scenes belong to the save they were written for; New Game fires no game_loaded
        mt_fh_reset(); // the figure store belongs to the save that was running (MpFarmhand.gml)
        mt_fht_reset(); // her temporary save and the creation fill too (MpFarmhandTitle.gml)
        global.mp_hearts_migrate = false; // a new farmhand starts with her own hearts; a load sets it from its sidecar
        __mt_runtime().rules = mt_rules_from_config(__mt_runtime().config); // the last farm's rules end with it; New Game starts on the config's
        __mt_runtime().rules_title = {};
        global.mp_rules_extra = undefined;
        global.mp_hearts_last = undefined; // another save, maybe another partner (MpProgress.gml mp_hearts_own)
        global.mp_fade = undefined; // the game was torn down, its fader and load sequence are new
        mp_qhold_release(); // the frame does not run on the title: a held quest-area scene would keep its target at -7777 for the next save
        // A fresh start still finds the last run's mode in mp_control.json: without this the relay keeps the farm open (or
        // joined) behind the title, and the title's Co-op page shows "connected" before anyone chose Open my farm.
        if (mt_role() != "off") { mt_set_role("off"); } else { mt_write_control(); }
        mp_bin_hold_end(); // no tick with the role off (MpDay.gml)
        mt_title_attach(_ctx[$ "menu"]); // the Co-op button (MpTitle.gml)
        return;
    }
    if (_ctx[$ "kind"] == Menu.Eod) { mp_bin_leave_to_host(); return; } // before its init(): after a dream or a scene that ends the day the screen is black and it sells at once
    // The name window of a birth: a click beside it closed it and the scene waited for the name for ever (Children.gml sets naming_done on Confirm only).
    if (_ctx[$ "kind"] == Menu.Popup) { if (string_ends_with(mp_scene_id(), "_delivery")) { _ctx.menu.manual_exit_listening = false; } return; }
    if (_ctx[$ "kind"] == Menu.Calendar) { mp_wed_cal_opened(_ctx[$ "menu"]); return; } // villager proposal: one wedding day, MpMarriage.gml
    if (_ctx[$ "kind"] == Menu.Map) { mp_map_on_opened(_ctx[$ "menu"]); return; } // the partner on the map, MpMap.gml
    if (_ctx[$ "kind"] == Menu.Elevator) { mt_mine_elev_opened(_ctx[$ "menu"]); return; } // her elevator takes both, MpMine.gml
    if (_ctx[$ "kind"] == Menu.Load) { mt_saves_attach(_ctx[$ "menu"]); return; } // Co-op tags, MpSaves.gml
    if (_ctx[$ "kind"] == Menu.Customization) { mt_farm_lock_attach(_ctx[$ "menu"]); return; } // the host's farm name, MpSaves.gml
    if (_ctx[$ "kind"] != Menu.Settings) { return; }

    var _menu = _ctx[$ "menu"];
    if (_menu == undefined) { return; }
    if (_menu[$ "categories"] == undefined) { return; }

    var _rt = __mt_runtime();
    _rt.menu = _menu;
    mp_presence_hook_exit(_menu);

    if (_menu.categories[$ MT_CATEGORY] != undefined) { return; }

    try {
        _menu.categories[$ MT_CATEGORY] = _menu.create_category(
            MT_CATEGORY,
            mt_open_category,
            spr_ui_journal_settings_icon_gameplay);
    } catch (_err) {
        mmapi_log_warn(MT_MOD, "could not add the tab: " + string(_err));
        mmapi_log_flush(MT_MOD);
    }
}

function mt_on_menu_closed(_ctx) {
    if (!is_struct(_ctx)) { return; }
    mp_hook_menu_closed(_ctx); // MpHooks.gml: marks what the closed menu may have changed
    if (_ctx[$ "kind"] == Menu.FarmBuildingSelection) { global.mp_es_fade = SCREEN_FADER.active_fade; return; } // MpCrashSave.gml mp_emergency_choice_whole
    if (_ctx[$ "kind"] == Menu.Calendar) { mp_wed_cal_closed(); return; }
    if (_ctx[$ "kind"] != Menu.Settings) { return; }
    var _rt = __mt_runtime();
    _rt.menu = undefined;
}

function mt_local_missing(_value, _ctx) {
    if (!is_struct(_ctx)) { return undefined; }
    var _ext = mp_extd_text(_ctx[$ "key"]); // extension door label (MpExtDoors.gml)
    if (_ext != undefined) { return _ext; }
    var _h2l = mt_h2_label(_ctx[$ "key"]); // her house (MpHouse2.gml)
    if (_h2l != undefined) { return _h2l; }
    if mp_st_is_key(_ctx[$ "key"]) { return mp_st_local(_ctx.key); }
    if mp_wsc_is_key(_ctx[$ "key"]) { return mp_wsc_local(_ctx.key); } // the players' wedding (MpWeddingScene.gml)
    if (_ctx[$ "key"] == "misc_local/mp_bed_wait")        { return mt_str("bed_wait"); }
    if (_ctx[$ "key"] == "misc_local/mp_bed_waiting")     { return mt_tr("bed_waiting", [mt_partner_name()]); }
    if (_ctx[$ "key"] == "misc_local/mp_ask_out")         { return mt_str("ask_out"); }
    if (_ctx[$ "key"] == "misc_local/mt_kid_play")        { return mt_str("kid_play"); } // AP-41 (obj_mt_child.gml)
    if (_ctx[$ "key"] == "misc_local/mt_kid_hug")         { return mt_str("kid_hug"); }
    if (_ctx[$ "key"] == "misc_local/mt_kid_wear")        { return mt_str("kid_wear"); }
    if (_ctx[$ "key"] == "misc_local/mt_kid_come")        { return mt_str("kid_come"); }
    if (_ctx[$ "key"] == "misc_local/mt_kid_stay")        { return mt_str("kid_stay"); }
    if (_ctx[$ "key"] == "misc_local/mp_vow_yes")         { return mt_str("vow_yes"); }
    if (_ctx[$ "key"] == "misc_local/mp_vow_no")          { return mt_str("vow_no"); }
    if (_ctx[$ "key"] == MT_TITLE_COOP_KEY)         { return mt_str("title_coop"); }
    if (_ctx[$ "key"] == "misc_local/" + MT_CATEGORY) { return mt_str("category"); }
    return undefined;
}
