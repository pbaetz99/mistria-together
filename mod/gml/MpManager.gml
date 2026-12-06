global.mp_seq             = 0;
global.mp_samples         = [];
global.mp_last_weather    = undefined;
global.mp_ver_noted       = undefined;  // partner version we already warned about this session

global.mp_out_t           = 0;   // counts our writes of out.json; the partner sees it change while our game lives
global.mp_seen_t          = {};  // player id -> { t, at } last change of that player's counter

#macro MP_PF_LOG_MS 60000        // host logs the partner's perf figures this often
#macro MP_PARTNER_STALE_MS 15000  // the relay resends the last out.json of a game that quit or crashed
#macro MP_HISTORY    60
#macro MP_TARGET_LAG 6
#macro MP_PAIR_DX    16  // px beside the local player while both play the same scene

// Id of the scene running here, "" when none.
function mp_scene_id() {
    return (MIST != undefined && MIST.is_running()) ? MIST.active_cutscene.id : "";
}

function mp_dir() {
    var _rt = __deulo_multiplayer_runtime();
    var _id = _rt[$ "instance_id"];
    if (_id == undefined) { _id = ""; }
    if (_rt[$ "dir_cache"] == undefined || _rt[$ "dir_cache_id"] != _id) {
        var _dir = CONFIG_DIRECTORY + "/momi_mp";
        if (_id != "") { _dir += "_" + _id; }
        directory_create(_dir);
        _rt.dir_cache    = _dir;
        _rt.dir_cache_id = _id;
    }
    return _rt.dir_cache;
}

function mp_random_hex(_n) {
    randomize();
    var _out = "";
    for (var _k = 0; _k < _n; _k++) { _out += string_char_at("0123456789abcdef", irandom(15) + 1); }
    return _out;
}

// Opaque per-install id (16 hex chars), persisted next to the control files.
function mp_client_id() {
    var _rt  = __deulo_multiplayer_runtime();
    var _dir = mp_dir();
    if (_rt[$ "client_id"] != undefined && _rt[$ "client_id_dir"] == _dir) { return _rt.client_id; }

    var _path = _dir + "/client_id.txt";
    var _id   = "";
    if (file_exists(_path)) {
        try { _id = string_trim(read_text_file(_path)); } catch (_e) { _id = ""; }
    }
    var _ok = (string_length(_id) == 16);
    for (var _i = 1; _ok && _i <= 16; _i++) {
        if (string_pos(string_char_at(_id, _i), "0123456789abcdef") == 0) { _ok = false; }
    }
    if (!_ok) {
        _id = mp_random_hex(16);
        try { save_text_file(_path, _id); }
        catch (_e2) { show_debug_message("[MOMI-MP] could not persist client_id: " + string(_e2)); }
    }
    _rt.client_id     = _id;
    _rt.client_id_dir = _dir;
    return _id;
}

function mp_is_host() {
    return deulo_mp_role() == "host";
}

// A period in frames as a number of mp ticks, so timers keep their real time at any "Sync interval"
// (at the default interval 3 the old tick counts come out unchanged).
function mp_ticks(_frames) {
    return max(1, round(_frames / deulo_mp_sync_interval()));
}

// Lab timing: max cost in microseconds per named job since mp_lab_session last read it.
function mp_job_done(_name, _t0) {
    var _rt = __deulo_multiplayer_runtime();
    var _j  = _rt[$ "job_us"];
    if (_j == undefined) { _j = {}; _rt.job_us = _j; }
    _j[$ _name] = max(_j[$ _name] ?? 0, get_timer() - _t0);
}

function mp_timed(_name, _fn) {
    var _t0 = get_timer();
    _fn();
    mp_job_done(_name, _t0);
}

function mp_sample() {
    if !instance_exists(obj_ari) { return; }
    array_push(global.mp_samples, {
        i: global.mp_seq,
        x: obj_ari.x,
        y: obj_ari.y,
        z: obj_ari.z,
        c: obj_ari.cardinal,
        an: obj_ari.par.base_animation(),

    });
    global.mp_seq++;
    if array_length(global.mp_samples) > MP_HISTORY {
        array_delete(global.mp_samples, 0, 1);
    }
}

function mp_current_modifier() {
    var slots_ref = obj_ari.par.slots;
    for (var si = 0; si < array_length(slots_ref); si++) {
        var mn = slots_ref[si].modifier.animation_name;
        if mn != undefined { return mn; }
    }
    return -1;
}

function mp_current_held() {
    var hs = obj_ari.par.held_sprite;
    if hs == undefined { return { on: false }; }
    return {
        on:  true,
        s:   hs.sprite_index,
        idx: hs.image_index,
        xo:  hs.x_offset,
        fxo: hs.flipped_x_offset,
        yo:  hs.y_offset,
        fl:  hs.flips,
    };
}

function mp_tick() {
    if mp_local_only() {
        global.mp_grid_loc  = -1;  // scans start from a fresh baseline afterwards: nothing local is sent
        global.mp_store_ref = [];
    } else {
        if CURRENT_LOCATION_ID != LocationId.Dungeon {  // the mine is per player: nothing there is shared
            mp_timed("scan_grid", mp_scan_grid);
            mp_timed("scan_items", mp_scan_items);
            mp_timed("scan_storage", mp_scan_storage);
        }
        mp_timed("scan_animals", mp_scan_animals);
    }
    mp_timed("write_state", mp_write_state);
    mp_timed("read_state", mp_read_state);
    mp_sleep_gate_tick();
    mp_joiner_day_tick();
}

// Our own cost figures for out.json ("pf"), so the partner's remote.json and log show how this game runs: tick cost in us (ta average,
// tm max), frame time in ms (fa, fm), sync interval in frames (si), all since the last write. Takes the figures and starts over.
function mp_perf_take() {
    var _rt = __deulo_multiplayer_runtime();
    var _tn = _rt[$ "pf_tn"] ?? 0;
    var _fn = _rt[$ "pf_fn"] ?? 0;
    var _pf = {
        ta: (_tn > 0) ? round((_rt[$ "pf_ts"] ?? 0) / _tn) : 0, tm: _rt[$ "pf_tm"] ?? 0,
        fa: (_fn > 0) ? round((_rt[$ "pf_fs"] ?? 0) / _fn / 100) / 10 : 0, fm: round((_rt[$ "pf_fm"] ?? 0) / 100) / 10,
        si: deulo_mp_sync_interval(),
    };
    _rt.pf_ts = 0; _rt.pf_tn = 0; _rt.pf_tm = 0; _rt.pf_fs = 0; _rt.pf_fn = 0; _rt.pf_fm = 0;
    return _pf;
}

// Host: the partner's figures into the mod log, one line a minute.
function mp_perf_log_partner() {
    var _p = global.mp_partner;
    if !mp_is_host() || _p == undefined { return; }
    var _pf = _p[$ "pf"];
    var _now = current_time();
    if !is_struct(_pf) || _now - (global[$ "mp_pf_log_at"] ?? -MP_PF_LOG_MS) < MP_PF_LOG_MS { return; }
    global.mp_pf_log_at = _now;
    mmapi_log_info(DEULO_MP_MOD, "partner perf: tick avg " + string(_pf[$ "ta"]) + " us, max " + string(_pf[$ "tm"]) + " us; frame avg "
        + string(_pf[$ "fa"]) + " ms, max " + string(_pf[$ "fm"]) + " ms; sync interval " + string(_pf[$ "si"]));
    mmapi_log_flush(DEULO_MP_MOD);
}

function mp_write_state() {
    if !instance_exists(obj_ari) { mp_write_sleep_state(); return; }

    var att = -1;
    if obj_ari.par.attachment != undefined {
        att = obj_ari.par.attachment.name;
    }

    var ba = obj_ari.par.base_animation();
    if ba == undefined { ba = -1; }
    var state = {
        player_id:   mp_client_id(),
        mver:        global[$ "mp_lab_mv"] ?? DEULO_MP_VERSION,  // mp_lab_mv: lab test only
        name:        string(ARI.name),
        location_id: CURRENT_LOCATION_ID,
        cs:          mp_scene_id(),
        x:           obj_ari.x,
        y:           obj_ari.y,
        path:        global.mp_samples,
        ba:          ba,
        ma:          mp_current_modifier(),
        att:         att,
        held:        mp_current_held(),
        evs:         global.mp_ev_queue,
        evsess:      global.mp_ev_session,
        t:           ++global.mp_out_t,
        cal:         CALENDAR.time,
        clk:         CLOCK.time,
        whost:       mp_is_host(),
        zz:          mp_asleep(),
        zw:          global.mp_bed_wait != undefined,
        wthr:        (WEATHER != undefined) ? WEATHER.weather   : undefined,
        wfc:         (WEATHER != undefined) ? WEATHER.forecast  : undefined,
        appearance:  ARI.animation_assets().serialize(),
        pf:          mp_perf_take(),
    };
    mp_bond_publish(state); // the bond (mb, mwd, mv, mpn) and the farm (wid), see MpMarriage.gml
    global.mp_last_state = state;
    save_text_file(mp_dir() + "/out.json", json_stringify(state)); // compact: save_json_file pretty-prints
}

// On the end-of-day screen there is no player object; the partner still needs to see that we sleep.
function mp_write_sleep_state() {
    // Keep showing where and how we lay down (in bed: SleepLoop), so the partner sees us sleeping.
    var _s = global[$ "mp_last_state"];
    if _s != undefined {
        _s.path = []; _s.evs = global.mp_ev_queue; _s.evsess = global.mp_ev_session; _s.t = ++global.mp_out_t;
        _s.cal = CALENDAR.time; _s.clk = CLOCK.time; _s.zz = mp_asleep(); _s.zw = false; _s.pf = mp_perf_take();
        mp_bond_publish(_s);
        _s.cs = "";  // no scene runs on the end-of-day screen; a stale id would pair or gate the partner
        save_text_file(mp_dir() + "/out.json", json_stringify(_s));
        return;
    }
    var _min = {
        player_id: mp_client_id(),
        mver:      DEULO_MP_VERSION,
        name:      string(ARI.name),
        location_id: -1,
        x: 0, y: 0, path: [],
        evs:    global.mp_ev_queue,
        evsess: global.mp_ev_session,
        t:      ++global.mp_out_t,
        cal:    CALENDAR.time,
        clk:    CLOCK.time,
        whost:  mp_is_host(),
        zz:     mp_asleep(),
        pf:     mp_perf_take(),
    };
    mp_bond_publish(_min);
    save_text_file(mp_dir() + "/out.json", json_stringify(_min));
}

// True when the partner's counter has not moved for MP_PARTNER_STALE_MS: their game is gone while the relay still sends
// the last state (a partner without counter, an older mod, is never stale). Such a partner counts as not there.
function mp_state_is_stale(_s) {
    var _t = _s[$ "t"];
    if _t == undefined { return false; }
    var _k = string(_s[$ "player_id"]);
    var _e = global.mp_seen_t[$ _k];
    var _now = current_time();
    if _e == undefined || _e.t != _t { global.mp_seen_t[$ _k] = { t: _t, at: _now }; return false; }
    return _now - _e.at > MP_PARTNER_STALE_MS;
}

// A partner on another mod version (a build from before "mver" sends none) gets one toast per partner version and
// session; play is never blocked. Without the toast menu nothing is marked, so the next tick tries again.
function mp_version_check() {
    var _p = global.mp_partner;
    if _p == undefined { return; }
    var _mv = string(_p[$ "mver"] ?? "");
    if _mv == DEULO_MP_VERSION || global.mp_ver_noted == _mv { return; }
    if ANCHOR.get_menu(Menu.InfoToasts) == undefined || !mp_partner_connected() { return; }
    global.mp_ver_noted = _mv;
    show_debug_message("[MOMI-MP] partner runs mod version '" + _mv + "', ours is " + DEULO_MP_VERSION);
    create_notification(ANCHOR.wrap_for_local(deulo_mp_tr("version_mismatch", [deulo_mp_partner_name()])));
}

function mp_read_state() {

    var _remote = mp_dir() + "/remote.json";
    if !file_exists(_remote) { return; }
    var data = try_read_json_file(_remote);
    if data == undefined || data[$ "players"] == undefined {
        return;
    }
    var players = [];
    for (var i = 0; i < array_length(data.players); i++) {
        var _s = data.players[i];
        if string(_s[$ "player_id"]) == mp_client_id() || !mp_state_is_stale(_s) { array_push(players, _s); }
    }
    global.mp_partner = undefined;
    for (var i = 0; i < array_length(players); i++) {
        if string(players[i][$ "player_id"]) != mp_client_id() { global.mp_partner = players[i]; }
        mp_update_ghost(players[i]);
        mp_apply_player_events(players[i]);
    }
    mp_version_check();
    mp_perf_log_partner();

    if !mp_is_host() {
        for (var i = 0; i < array_length(players); i++) {
            var s = players[i];
            if s[$ "whost"] != true { continue; }
            mp_day_remember_host(s);
            // Calendar changes are handled by mp_joiner_day_tick(); between days the clock follows the host.
            // While the host sleeps his clock jumps to 2:00 (EodMenu.gml): her own clock keeps running then.
            if global.mp_host_cal == CALENDAR.time && s[$ "clk"] != undefined && s[$ "zz"] != true
               && CLOCK != undefined && CLOCK[$ "time_stopped"] != true {
                CLOCK.time = s.clk;
            }
            break;
        }
    }

    if !mp_is_host() && WEATHER != undefined {
        for (var i = 0; i < array_length(players); i++) {
            var s = players[i];
            if s[$ "whost"] != true { continue; }
            if s[$ "wfc"] != undefined { WEATHER.forecast = s.wfc; }
            var _want = s[$ "wthr"];
            if _want == undefined && WEATHER[$ "forecast"] != undefined {
                _want = WEATHER.forecast[CALENDAR.day()];
            }
            if _want != undefined && _want != WEATHER.weather {
                WEATHER.set_weather(_want);
                global.mp_last_weather = _want;
            }
            break;
        }
    }
}

function mp_find_ghost(pid) {
    with obj_mp_ghost {
        if self.mp_player_id == pid { return self; }
    }
    return undefined;
}

function mp_update_ghost(state) {
    var pid = string(state.player_id);

    if pid == mp_client_id() { return; }

    // Same scene on both sides: the scene puts both players on one spot, so the ghost stands beside the
    // local player (host left, joiner right). One player alone in a scene still sees the other's real position.
    var _cs = mp_scene_id();
    var paired = _cs != "" && state[$ "cs"] == _cs;
    var same_location = paired || ((state.location_id == CURRENT_LOCATION_ID) && CURRENT_LOCATION_ID != LocationId.Dungeon);
    var ghost = mp_find_ghost(pid);
    if ghost == undefined && same_location && instance_exists(obj_ari) {
        ghost = instance_create_depth(state.x, state.y, 0, obj_mp_ghost);
        ghost.mp_player_id = pid;
        ghost.x = state.x;
        ghost.y = state.y;
    }
    if ghost == undefined { return; }

    ghost.mp_last_update = 0;
    ghost.visible = same_location;
    ghost.mp_pair = paired ? (mp_is_host() ? MP_PAIR_DX : -MP_PAIR_DX) : undefined;

    if !same_location {

        ghost.mp_buf    = [];
        ghost.mp_last_i = -1;
        ghost.mp_play   = -1;
        return;
    }

    if state[$ "ba"] != undefined { ghost.mp_remote_ba = state.ba; }

    if state[$ "ma"] != undefined {
        if state.ma != ghost.mp_last_ma {
            if state.ma == -1 {
                ghost.par.unset_all_modifiers();
            } else {
                ghost.par.set_animation(state.ma);
            }
            ghost.mp_last_ma = state.ma;
        }
    }

    if state[$ "att"] != undefined {
        if state.att != ghost.mp_last_att {
            if state.att == -1 {
                ghost.par.remove_attachment();
            } else {
                ghost.par.set_attachment(state.att);
            }
            ghost.mp_last_att = state.att;
        }
    }

    if state[$ "held"] != undefined {
        var h = state.held;
        var key = h.on ? (string(h.s) + "|" + string(h.idx) + "|" + string(h.fl)) : "";
        if key != ghost.mp_held_key {
            if !h.on {
                ghost.par.remove_held_sprite();
            } else {
                ghost.par.set_held_sprite(h.s, h.idx, h.xo, h.yo, h.fxo, h.fl);
            }
            ghost.mp_held_key = key;
        }
    }

    if state[$ "appearance"] != undefined {
        var app = state.appearance;
        var assets = app.assets;
        var key = string(app.skin_tone) + "|" + string(app.eyes);
        for (var i = 0; i < array_length(assets); i++) {
            key = key + "|" + string(assets[i].name) + ":" + string(assets[i].lut_index);
        }
        if ghost.mp_appearance_key != key {

            var new_names = [];
            for (var i = 0; i < array_length(assets); i++) {
                array_push(new_names, assets[i].name);
            }
            for (var oi = 0; oi < array_length(ghost.mp_applied_assets); oi++) {
                var old_name = ghost.mp_applied_assets[oi];
                var still_present = false;
                for (var ni = 0; ni < array_length(new_names); ni++) {
                    if new_names[ni] == old_name { still_present = true; break; }
                }
                if !still_present {
                    ghost.par.remove_asset(old_name);
                }
            }
            var paa = player_animation_assets_deserialize(app);
            paa.apply_to_par(ghost.par);
            ghost.mp_applied_assets = new_names;
            ghost.mp_appearance_key = key;
        }
    }

    if state[$ "path"] != undefined {
        var path = state.path;
        for (var i = 0; i < array_length(path); i++) {
            var s = path[i];
            if s.i > ghost.mp_last_i {
                var sz = 0;
                if s[$ "z"] != undefined { sz = s.z; }
                array_push(ghost.mp_buf, { i: s.i, x: s.x, y: s.y, z: sz, c: s.c, an: s[$ "an"] });
                ghost.mp_last_i = s.i;
            }
        }

        while (array_length(ghost.mp_buf) > 200) {
            array_delete(ghost.mp_buf, 0, 1);
        }
    }

}
