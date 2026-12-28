global.mp_seq             = 0;
global.mp_samples         = [];
global.mp_last_weather    = undefined;
global.mp_ver_noted       = undefined;  // partner version we already warned about this session
global.mp_gver_noted      = undefined;  // partner game version we already warned about this session
global.mp_gver_toasts     = 0;          // game-version toasts shown this session (at most 3)

global.mp_out_t           = 0;   // counts our writes of out.json; the partner sees it change while our game lives
global.mp_seen_t          = {};  // player id -> { t, at, moved } last change of that player's counter (moved: it changed in this session)

global.mp_remote_raw      = "";         // text of remote.json at the last parse, and what it parsed to (mp_read_state)
global.mp_remote_data     = undefined;

#macro MP_PF_LOG_MS 60000        // host logs the partner's perf figures this often
#macro MP_BEAT_MS 500            // out.json is written at least this often, and only on a change in between (mp_write_state)
#macro MP_PROF_BUCKETS 250      // mp_lab_prof counts tick costs in buckets of 100 us (the last one is "25 ms and more") for the 99th percentile (tests/lab/perf-lagen.sh)
#macro MP_OUT_MIN_MS 90          // at most about 10 writes a second (90, not 100: every second 50 ms tick, not every third by jitter): the Steam path sends no more (MP_SESS_STEAM_GAP_MS), 20 cost her stringify and channel time for nothing (AP-46)
#macro MP_PATH_TICKS 6           // sync ticks of path history a write carries: it covers five ticks the partner's game missed
#macro MP_PARTNER_STALE_MS 15000  // the relay resends the last out.json of a game that quit or crashed
#macro MP_CLOCK_JUMP minutes(30) // the host's clock this far ahead of hers is a jump (both clocks run; at 3 min a day a beat is 4 min)
#macro MP_CLOCK_BACK minutes(5)  // the host's clock text going back this far (and her clock this far ahead of it) is a load of an earlier save by him
#macro MP_HISTORY    60
#macro MP_TARGET_LAG 6
#macro MP_PAIR_DX    16  // px beside the local player while both play the same scene

// Id of the scene running here, "" when none.
function mp_scene_id() {
    return (MIST != undefined && MIST.is_running()) ? MIST.active_cutscene.id : "";
}

function mp_dir() {
    var _rt = __mt_runtime();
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
    var _rt  = __mt_runtime();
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
        catch (_e2) { show_debug_message("[MT] could not persist client_id: " + string(_e2)); }
    }
    _rt.client_id     = _id;
    _rt.client_id_dir = _dir;
    return _id;
}

function mp_is_host() {
    return mt_role() == "host";
}

// A period in frames as a number of mp ticks, so timers keep their real time at any "Sync interval"
// (at the default interval 3 the old tick counts come out unchanged).
function mp_ticks(_frames) {
    return max(1, round(_frames / mt_sync_interval()));
}

// Lab timing: max cost in microseconds per named job since mp_lab_session last read it.
function mp_job_done(_name, _t0) {
    var _rt = __mt_runtime();
    var _j  = _rt[$ "job_us"];
    if (_j == undefined) { _j = {}; _rt.job_us = _j; }
    var _us = get_timer() - _t0;
    _j[$ _name] = max(_j[$ _name] ?? 0, _us);
    if (_rt[$ "prof"] != undefined) { mp_prof_add(_name, _us); }
    mp_pf_add(_name, _us); // every timed job lands in the diag reports (MpDiag.gml)
}

// Lab profile (mp_lab_prof): sum, count and max in us per job name since the lab turned it on or last took it.
function mp_prof_add(_name, _us) {
    var _p = __mt_runtime().prof;
    var _e = _p[$ _name];
    if (_e == undefined) { _e = [0, 0, 0]; _p[$ _name] = _e; }
    _e[0] += _us; _e[1]++; _e[2] = max(_e[2], _us);
}

// Lab profile: how many ticks cost [i*100, i*100+100) us, the last bucket everything above; taken and cleared by mp_lab_prof. A list of every
// tick is too big for the debug agent's answer after about a minute, the counts stay small.
function mp_prof_tick(_us) {
    var _rt = __mt_runtime();
    var _h  = _rt[$ "prof_tk"];
    if (_h == undefined) { _h = array_create(MP_PROF_BUCKETS, 0); _rt.prof_tk = _h; }
    var _i = min(floor(_us / 100), MP_PROF_BUCKETS - 1);
    _h[_i] += 1;
}

function mp_timed(_name, _fn) {
    var _t0 = get_timer();
    _fn();
    mp_job_done(_name, _t0);
}

// One heavy job per frame: the first caller of a frame gets true, a second one false and tries again next tick (its work stays
// owed: its marks and baselines are untouched). Heavy: the world-fact read (about 12 ms), a full grid snapshot, the chest reference pass.
function mp_heavy_try() {
    var _rt = __mt_runtime();
    if ((_rt[$ "heavy_fc"] ?? -1) == _rt.fc) { mp_probe("heavy_deferred"); return false; }
    _rt.heavy_fc = _rt.fc;
    return true;
}

function mp_sample() {
    if !instance_exists(obj_ari) { return; }
    var _smp = {
        i: global.mp_seq,
        x: obj_ari.x,
        y: obj_ari.y,
        z: obj_ari.z,
        c: obj_ari.cardinal,
        an: obj_ari.par.base_animation(),
    };
    try { var _ex = mt_pf_ex_now(); if _ex != undefined { _smp.ex = _ex; } } catch (_e) { mp_prog_err("pf_ex", _e); } // frozen/held animation, bobber (MpPuppet.gml)
    try { var _mt = mt_pf_mt_now(); if _mt != undefined { _smp.mt = _mt; } } catch (_e) { mp_prog_err("pf_mt", _e); } // her mount's frame and seat offset while she rides
    array_push(global.mp_samples, _smp);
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

// A second modifier at the same time (carrying an item over the head and a blink, other slots), -1 when there is none: _first is the first one.
function mp_current_modifier_b(_first) {
    var slots_ref = obj_ari.par.slots;
    for (var si = 0; si < array_length(slots_ref); si++) {
        var mn = slots_ref[si].modifier.animation_name;
        if mn != undefined && mn != _first { return mn; }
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

// Our fishing bobber as [x, y, sprite] while it is out, so the partner sees where we fish (the game draws no line).
function mp_current_bobber() {
    if !instance_exists(obj_bobber) { return undefined; }
    return [round(obj_bobber.x), round(obj_bobber.y), obj_bobber.sprite_index];
}

function mp_tick() {
    if mp_local_only() {
        // the shared mine is no part of a world copy waiting for her way up (MpMine.gml mt_mine_off): its rocks still go both ways
        if CURRENT_LOCATION_ID == LocationId.Dungeon && mt_mine_scan_on() { mp_timed("scan_grid", mp_scan_grid); }
        else { global.mp_grid_loc = -1; }  // scans start from a fresh baseline afterwards: nothing local is sent
        global.mp_store_ref = [];
        // no scan here: the stacks of her room wait like the shared ones (mp_item_chase); loot in the mine is each one's, as below
        if mt_role() == "join" && CURRENT_LOCATION_ID != LocationId.Dungeon {
            mt_give_flush(); // what her full bag just dropped is hers: only so it outlives his copy (mp_world_keep_private)
            with obj_item { mp_item_gate(self); }
        }
        global.mp_items_prev = undefined; // her day roll sweeps her room's stacks into her lost and found (NewDay.gml:96): no pickups
    } else {
        if CURRENT_LOCATION_ID != LocationId.Dungeon || mt_mine_scan_on() { mp_timed("scan_grid", mp_scan_grid); } // the mine: a floor we share (MpMine.gml)
        if CURRENT_LOCATION_ID != LocationId.Dungeon {  // loot in the mine is each one's (E2): no items there
            mp_timed("scan_items", mp_scan_items);
        }
        mp_timed("scan_storage", mp_scan_storage); // also in the mine: chests elsewhere change there (crafting, her sort chest)
        if !mp_world_apply_pending() { mp_timed("scan_animals", mp_scan_animals); } // a copy asked for in the day: her animal events are not replayed onto it (mp_world_replay_own)
    }
    mp_timed("npc", mp_npc_tick);
    mp_timed("write_state", mp_write_state);
    mp_timed("read_state", mp_read_state);
    mp_timed("digest", mp_dg_tick);
    if global[$ "mp_lab_mirror"] != undefined { mp_lab_mirror_io(undefined); }
    try { mp_eod_read(); } catch (_e) { mp_prog_err("eod_read", _e); }
    mp_timed("sleep_gate", mp_sleep_gate_tick);
    mp_timed("joiner_day", mp_joiner_day_tick);
    mp_timed("worldfacts", mt_wf_tick); // the lost and found (MpWorldFacts.gml)
    mp_timed("fest", mt_fest_tick); // festival contests (MpFest.gml)
    mp_room_gone_tick();
    mp_dyn_turn(); // after read_state: the partner's new building counts too (MpMutations.gml)
    mt_fspawn_wait_tick(); // the partner's furniture that waits for its cells (MpMutations.gml)
}

// Running figures for "pf": sum, count and max of a measured cost (us, bytes) under a short key.
function mp_pf_add(_k, _v) {
    var _rt = __mt_runtime();
    var _a  = _rt[$ "pf_x"];
    if (_a == undefined) { _a = {}; _rt.pf_x = _a; }
    var _e = _a[$ _k];
    if (_e == undefined) { _e = [0, 0, 0]; _a[$ _k] = _e; }
    _e[0] += _v; _e[1]++; _e[2] = max(_e[2], _v);
}

// [average, max] of a running figure, rounded; [0, 0] when nothing was measured.
function mp_pf_avg_max(_k) {
    var _e = (__mt_runtime()[$ "pf_x"] ?? {})[$ _k];
    return (_e == undefined || _e[1] == 0) ? [0, 0] : [round(_e[0] / _e[1]), _e[2]];
}

// Our own cost figures for out.json ("pf"), so the partner's remote.json and log show how this game runs, since the last time
// they were taken (about MP_BEAT_MS): tick cost in us (ta average, tm max), frame time in ms (fa, fm), sync interval in frames
// (si), out.json writes per second (wr) with bytes per write (by), json_stringify (js) and save_text_file (fw) in us, remote.json
// parses per second (pr) with read_text_file (rd) and json_parse (jp) in us; by/js/fw/rd/jp are [average, max]; nf the fact net's
// finds and scans (a net that finds nothing means the hooks catch every fact).
// Takes the figures and starts over; undefined while less than MP_BEAT_MS has passed (a figure over one tick says little).
function mp_perf_due() {
    var _rt  = __mt_runtime();
    var _now = current_time();
    var _dt  = _now - (_rt[$ "pf_at"] ?? _now);
    if (_dt < MP_BEAT_MS) {
        if (_rt[$ "pf_at"] == undefined) { _rt.pf_at = _now; }
        return undefined;
    }
    var _tn = _rt[$ "pf_tn"] ?? 0;
    var _fn = _rt[$ "pf_fn"] ?? 0;
    var _x  = _rt[$ "pf_x"] ?? {};
    var _nf = _x[$ "nf"] ?? [0, 0, 0]; // the fact net: [facts it found that no hook had caught, net scans] (MpHooks.gml mp_prog_fact_done)
    var _pf = {
        ta: (_tn > 0) ? round((_rt[$ "pf_ts"] ?? 0) / _tn) : 0, tm: _rt[$ "pf_tm"] ?? 0,
        fa: (_fn > 0) ? round((_rt[$ "pf_fs"] ?? 0) / _fn / 100) / 10 : 0, fm: round((_rt[$ "pf_fm"] ?? 0) / 100) / 10,
        si: mt_sync_interval(),
        wr: round(10000 * (_x[$ "by"] ?? [0, 0])[1] / _dt) / 10, pr: round(10000 * (_x[$ "jp"] ?? [0, 0])[1] / _dt) / 10,
        by: mp_pf_avg_max("by"), js: mp_pf_avg_max("js"), fw: mp_pf_avg_max("fw"), rd: mp_pf_avg_max("rd"), jp: mp_pf_avg_max("jp"),
        nf: [_nf[0], _nf[1]],
    };
    // Villagers (MpNpc.gml), only when there was something: nh host scan and probe us per tick, na apply us per fresh text, nw follow us per frame
    // (all [average, max]), nb bytes of the npc fields per write, nr resets of a villager that began to walk, nd adoptions (counts since the last figures).
    var _nk = ["nh", "na", "nw", "nb"];
    for (var _i = 0; _i < array_length(_nk); _i++) { if (_x[$ _nk[_i]] != undefined) { _pf[$ _nk[_i]] = mp_pf_avg_max(_nk[_i]); } }
    if (_x[$ "nr"] != undefined) { _pf.nr = _x.nr[0]; }
    if (_x[$ "nd"] != undefined) { _pf.nd = _x.nd[0]; }
    if (_x[$ "nx"] != undefined) { _pf.nx = _x.nx[0]; } // errors of the villager sync since the last figures (MpNpc.gml mp_npc_fail)
    var _td = get_timer();
    mp_diag_feed(_pf, _x); // before the figures start over (MpDiag.gml)
    _rt.pf_ts = 0; _rt.pf_tn = 0; _rt.pf_tm = 0; _rt.pf_fs = 0; _rt.pf_fn = 0; _rt.pf_fm = 0;
    _rt.pf_x = {};
    mp_job_done("diag_feed", _td); // after the reset, so it lands in the next take: the reports and mp_lab_prof show what the diag costs
    _rt.pf_at = _now;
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
    mmapi_log_info(MT_MOD, "partner perf: tick avg " + string(_pf[$ "ta"]) + " us, max " + string(_pf[$ "tm"]) + " us; frame avg "
        + string(_pf[$ "fa"]) + " ms, max " + string(_pf[$ "fm"]) + " ms; sync interval " + string(_pf[$ "si"])
        + "; out.json " + string(_pf[$ "wr"]) + "/s, bytes avg/max " + string(_pf[$ "by"]) + ", stringify us " + string(_pf[$ "js"])
        + ", save us " + string(_pf[$ "fw"]) + "; remote.json parse " + string(_pf[$ "pr"]) + "/s, read us " + string(_pf[$ "rd"])
        + ", parse us " + string(_pf[$ "jp"]) + "; fact net finds/scans " + string(_pf[$ "nf"])
        + "; npc scan us " + string(_pf[$ "nh"] ?? "-") + ", apply us " + string(_pf[$ "na"] ?? "-") + ", follow us " + string(_pf[$ "nw"] ?? "-")
        + ", bytes " + string(_pf[$ "nb"] ?? "-") + ", resets " + string(_pf[$ "nr"] ?? 0) + ", adoptions " + string(_pf[$ "nd"] ?? 0) + ", npc errors " + string(_pf[$ "nx"] ?? 0));
    mmapi_log_flush(MT_MOD);
}

// One text from the parts that must reach the partner at once when they change.
function mp_sig_of(_parts) {
    var _s = "";
    for (var _i = 0; _i < array_length(_parts); _i++) { _s += string(_parts[_i]) + "|"; }
    return _s;
}

// The last MP_PATH_TICKS ticks of our path, or only its newest frame (_beat: we stood still, nothing else changed).
// _list: as [i, x, y, z, c, an] (+ "ex" while she holds or fishes, + "mt" while she rides, MpPuppet.gml), half the bytes of the struct form (the partner reads both, mp_update_ghost).
function mp_out_path(_beat, _list) {
    var _smp  = global.mp_samples;
    var _n    = array_length(_smp);
    var _from = max(0, _beat ? _n - 1 : _n - MP_PATH_TICKS * mt_sync_interval());
    var _out  = [];
    for (var _i = _from; _i < _n; _i++) {
        var _m = _smp[_i];
        var _ex = _m[$ "ex"];
        var _mt = _m[$ "mt"];
        if _list && _mt != undefined { array_push(_out, [_m.i, _m.x, _m.y, _m.z, _m.c, _m.an, _ex, _mt]); } // _ex undefined: null, nothing held
        else { array_push(_out, _list ? ((_ex == undefined) ? [_m.i, _m.x, _m.y, _m.z, _m.c, _m.an] : [_m.i, _m.x, _m.y, _m.z, _m.c, _m.an, _ex]) : _m); }
    }
    return _out;
}

// Fields every out.json carries, set last (the sig check in the callers has to stay cheap): the events and their acknowledgement,
// the counter, calendar and clock, our perf figures (about twice a second) and the bond.
function mp_out_fill(_s) {
    _s.evs    = mp_ev_out();
    _s.evsess = global.mp_ev_session;
    _s.evm    = global.mp_ev_seq; // newest event: a partner that starts reading now skips up to it, also what was held back
    struct_remove(_s, "ea");
    var _ea = mp_ev_ack();
    if _ea != undefined { _s.ea = _ea; }
    _s.t   = ++global.mp_out_t;
    _s.cal = CALENDAR.time;
    _s.clk = CLOCK.time;
    _s.ew = mp_eod_reached() ? true : undefined; // we reached the last step of the night: the partner may wake with us (MpDay.gml)
    _s.wr = mp_wake_ready() ? CALENDAR.time : undefined; // our morning of this day is ready: the partner's black wait may end (MpDay.gml)
    struct_remove(_s, "pf");
    var _pf = mp_perf_due();
    if _pf != undefined { _s.pf = _pf; }
    try { mp_eod_publish(_s); } catch (_e) { mp_prog_err("eod_publish", _e); }
    mp_npc_fill(_s); // villagers: the host's rows and probes, the joiner's acknowledgement (MpNpc.gml)
    mp_bond_publish(_s); // the bond (mb, mwd, mv, mpn) and the farm (wid), see MpMarriage.gml
    mt_fhn_fill(_s); // how far her figure went out (fhr, fhe, fha), the host's request for it (fhq), see MpFarmhandNet.gml
    mp_pet_feed_publish(_s);
}

// Is a write due? Only when the sig changed or MP_BEAT_MS passed since the last write (the heartbeat: "t" moves, the partner's
// stale check and ghost timeout see us alive). _beat is true for a pure heartbeat.
function mp_out_due(_sig) {
    var _rt = __mt_runtime();
    var _beat = (_sig == _rt[$ "out_sig"]);
    var _ago  = current_time() - (_rt[$ "out_at"] ?? 0);
    if _beat && _ago < MP_BEAT_MS { return -1; }
    if !_beat && _ago >= 0 && _ago < MP_OUT_MIN_MS { return -1; } // a change waits for the next tick that is due; the path carries the frames in between
    return _beat ? 1 : 0;
}

// An event of ours that is no JSON (a live inventory or function got into it) stopped every state, hers and ours, until the game was restarted
// (labs 11 and 13, 23.12.2026). Just that one goes: a "lost" with its number stays in its place and has the partner ask for the repair.
// Only looked at once a state failed. true: something was dropped.
function mp_ev_drop_bad() {
    var _q = global.mp_ev_queue, _hit = false;
    for (var _i = 0; _i < array_length(_q); _i++) {
        try { json_stringify(_q[_i]); } catch (_e) {
            _hit = true;
            show_debug_message("[MT] event " + string(_q[_i].s) + " (" + string(_q[_i].k) + ") is no JSON, dropped: " + string(_e));
            mp_prog_err("ev_no_json", _e);
            _q[_i] = { s: _q[_i].s, k: "lost", loc: _q[_i][$ "loc"] };
        }
    }
    return _hit;
}

// Stringify and write out.json, and remember what was written (sig, time) for mp_out_due.
function mp_out_commit(_s, _sig) {
    if global[$ "mp_lab_rtt"] != undefined { mp_lab_rtt_out(_s); } // lab only (MpLab.gml, S16b): ping fields
    var _t0   = get_timer();
    var _json; // compact: save_json_file pretty-prints
    try { _json = json_stringify(_s); } catch (_e) {
        if !mp_ev_drop_bad() { throw _e; }
        _s.evs = mp_ev_out();
        _json = json_stringify(_s);
    }
    var _t1   = get_timer();
    mp_chan_put_state(_json); // memory channel or out.json (MpChannel.gml)
    var _t2   = get_timer();
    mp_job_done("ws_json", _t0); // the lab's job_us shows which part of write_state is the big one: stringify (here), file write, or the rest
    mp_job_done("ws_file", _t1);
    mp_pf_add("by", string_byte_length(_json));
    mp_pf_add("js", _t1 - _t0);
    mp_pf_add("fw", _t2 - _t1);
    if global[$ "mp_lab_mirror"] != undefined { mp_lab_mirror_io(_json); } // lab step 0 only (MpLab.gml), off unless switched on
    var _rt = __mt_runtime();
    _rt.out_sig = _sig;
    _rt.out_at  = current_time();
}

// The partner reads the list form of the path from a build that says so ("sv" 2 and up); everything else gets the struct form.
function mp_partner_reads_lists() {
    var _p = global.mp_partner;
    return _p != undefined && (_p[$ "sv"] ?? 0) >= 2;
}

// Our look changes in the wardrobe, not while walking: serialized once per MP_BEAT_MS (it rides along with a write at the latest
// with the heartbeat anyway, see the sig note in mp_write_state), not on every one of the 20 writes a second.
function mp_appearance_cached() {
    var _rt  = __mt_runtime();
    var _now = current_time();
    if (_rt[$ "app_at"] == undefined || _now - _rt.app_at >= MP_BEAT_MS || _now < _rt.app_at) {
        _rt.app     = ARI.animation_assets().serialize();
        _rt.app_at  = _now;
    }
    return _rt.app;
}

// par.attachment: the item-name string in 1.0.9, a struct { name, sprites } in 1.0.8 (PlayerAnimationRuntime.gml set_attachment);
// on the wire it is always the name (ghost.par.set_attachment takes it), -1 for none.
function mp_attachment_name(_a) {
    if is_struct(_a) { return _a[$ "name"] ?? -1; }
    return is_string(_a) ? _a : -1;
}

function mp_write_state() {
    if !instance_exists(obj_ari) { mp_write_sleep_state(); return; }

    var att = mp_attachment_name(obj_ari.par.attachment);

    var ba = obj_ari.par.base_animation();
    if ba == undefined { ba = -1; }
    var _ma   = mp_current_modifier();
    var _mb   = (_ma == -1) ? -1 : mp_current_modifier_b(_ma);
    var _fb   = (ARI.fire_breath_time > 0) ? 1 : undefined; // her dragon's breath runs: her partner draws the flames (MpPuppet.gml mt_pf_fire_step)
    var _held = mp_current_held();
    var _bob  = mp_current_bobber();
    var _snd  = mp_tool_sound_batch();
    var _pet  = mp_pet_packet();
    var _pl   = mt_pf_look(); // her look beyond the animation (MpPuppet.gml)
    var _cs   = mp_scene_catchup_active() ? "" : mp_scene_id();
    var _sw   = mp_scene_tp_waiting(); // MpSceneTp.gml: the scene we are held at for the partner, or ""
    var _zz   = mp_asleep();
    var _zw   = global.mp_bed_wait != undefined;
    var _pz   = mp_pause_menu_open(); // our Esc menu is open: time stops for both (MpPause.gml)
    var _ps   = mp_pause_menu_any();  // any menu pauses our game: what it runs stands on the other screen too (MpPause.gml)
    var _pw   = mp_scene_catchup_active() || mp_scene_blocked(); // a window or a personal replay blocks a partnered start
    var _wthr = (WEATHER != undefined) ? mt_wv_wthr_out(WEATHER.weather, WEATHER[$ "under_spell"], WEATHER[$ "forecast"], CALENDAR.day()) : undefined; // not the spell's storm: that is "rspl" in its room (MpWorldVis.gml)
    var _anp  = mp_animal_pose_out();
    var _bgl  = undefined; // bugs and fish of the shared room (MpCritters.gml)
    var _fsl  = undefined;
    var _fml  = undefined;
    try { _bgl = mt_crit_bug_out(); _fsl = mt_crit_fish_out(); _fml = mt_crit_fish_move_out(); } catch (_e) { mp_prog_err("critters_out", _e); }
    var _mine = undefined; // run, floor, ladder and monsters of the mine together (MpMine.gml)
    try { _mine = mt_mine_out(); } catch (_e) { mp_prog_err("mine_out", _e); }
    var _bond = global.mp_bond;
    var _n    = array_length(global.mp_samples);
    var _m    = (_n > 0) ? global.mp_samples[_n - 1] : { i: 0, x: 0, y: 0, z: 0, c: 0, an: 0 };
    // Not in the sig: t, clk, cal, pf, the path before its newest frame, appearance, wfc, the events' acknowledgement. They ride along
    // with the next write, at the latest with the heartbeat.
    var _sig = mp_sig_of([CURRENT_LOCATION_ID, _cs, _sw, ba, _ma, _mb, _fb, att, mt_pf_sig(_pl), _zz, _zw, _pw, _pz, _ps, _wthr, mp_is_host(), _bond.b, _bond.wd, _bond.v, _bond.pn,
        _m[$ "ex"], _held.on, _held[$ "s"], _held[$ "idx"], _held[$ "fl"], _bob, _pet, (_anp == undefined) ? 0 : _anp.t, (_bgl == undefined) ? 0 : _bgl.t, (_fsl == undefined) ? 0 : _fsl.t, (_fml == undefined) ? 0 : _fml.t,
        (_mine == undefined) ? 0 : _mine.run, (_mine == undefined) ? -1 : _mine.df, (_mine == undefined || _mine.mop == undefined) ? 0 : _mine.mop.t, (_mine == undefined) ? 0 : _mine.mlad, (_mine == undefined) ? 0 : _mine.ldq, (_mine == undefined || _mine.mpj == undefined) ? 0 : _mine.mpj.t, _mine != undefined && _mine.aen, __mt_runtime()[$ "tool_sound_seq"], _m.x, _m.y, _m.z, _m.c, _m.an,
        global.mp_ev_seq, global.mp_ev_session, global.mp_partner != undefined, mt_kids_back_mine(), global[$ "mp_lab_mv"] ?? MT_VERSION, mp_ext_id(), mp_npc_sig(), mp_npc_host_sends(), mp_pet_feed_wire(), mp_wake_ready(), mt_lobby_run_sig(), mt_kl_sig()]);
    var _due = mp_out_due(_sig);
    // Her mount's frame is in the path (mt_pf_mt_now), not in the sig: a standing rider whose mount only changes its frame writes at most every
    // MP_OUT_MIN_MS and then only the newest sample (the beat form), so the idle breathing shows at about the rate it runs, not at the heartbeat.
    var _mk = (_m[$ "mt"] == undefined) ? "" : string(_m.mt[0]);
    if _due < 0 && _mk != (__mt_runtime()[$ "out_mk"] ?? "") && current_time() - (__mt_runtime()[$ "out_at"] ?? 0) >= MP_OUT_MIN_MS { _due = 1; }
    if _due < 0 { return; }
    __mt_runtime().out_mk = _mk;

    var state = {
        player_id:   mp_client_id(),
        mver:        global[$ "mp_lab_mv"] ?? MT_VERSION,  // mp_lab_mv: lab test only
        gver:        version_to_string(GAME_VERSION),      // the game version next to mver (mp_version_check)
        ext:         mp_ext_id(),  // extension capability next to mver (MpExt.gml)
        sv:          2,  // out.json format: 2 reads the path as lists and sends "ea", "evm" (see mp_out_path, mp_ev_ack)
        tibd:        mp_tibd_mine() ? 1 : 0,  // knows the turn-in box delta p_tibd (MpProgress.gml)
        name:        string(ARI.name),
        location_id: CURRENT_LOCATION_ID,
        di:          CURRENT_DYN_INDEX ?? -1,
        cs:          _cs,
        sw:          _sw,
        swd:         CURRENT_DYN_INDEX != undefined,
        x:           obj_ari.x,
        y:           obj_ari.y,
        path:        mp_out_path(_due == 1, mp_partner_reads_lists()),
        ba:          ba,
        ma:          _ma,
        mb:          (_mb == -1) ? undefined : _mb, // her second modifier (a blink under a carried item)
        fb:          _fb,
        att:         att,
        held:        _held,
        pl:          _pl,
        bob:         _bob,
        snd:         _snd,
        pet:         _pet,
        whost:       mp_is_host(),
        dg:          global.mp_dg.pub, // host: checksum of the shared world, 256 buckets (MpDigest.gml); the joiner compares hers
        dgw:         mp_is_host() ? undefined : mp_dg_want_out(), // joiner: her partial repair ask (AP-51, MpDigest.gml mp_dg_wire)
        dgr:         mp_is_host() ? global.mp_dg.wseen : undefined, // host: the ask he has seen; she asks for its copy then
        cut:         global.mp_ev_cut ? true : undefined, // her event list had a gap: she asks for a world copy (mp_ev_diverge)
        pr:          ARI.pronouns[$ "eng"], // her English pronoun choice: the gendered lines of the players' wedding (MpWeddingScene.gml)
        hpp:         true, // hearts per player: this build keeps its own villager hearts (MpProgress.gml mp_hearts_own)
        fhf:         true, // this build files the figure sections "facts" and "scenes" (MpFarmhandNet.gml mt_fhn_host_files)
        fhh:         array_length(mt_fh_heard_names()) > 0, // this build files the figure section "heard" (MpFarmhandNet.gml mt_fhn_host_heard)
        fht:         mt_fh_timed_tbl().n > 0, // ... and "timed" (MpFarmhandNet.gml mt_fhn_host_timed)
        nsy:         mp_npc_host_sends(), // the host's villager switch, the joiner follows it (MpMenu.gml)
        zz:          _zz,
        zw:          _zw,
        pz:          _pz,
        ps:          _ps,
        csk:         (_cs == "crafting" && MIST != undefined) ? MIST.get_from_runtime_blackboard("skill") : undefined, // what she crafts (MpPresence.gml)
        pw:          _pw,
        wthr:        _wthr,
        wfc:         (WEATHER != undefined) ? WEATHER.forecast  : undefined,
        anp:         _anp, // host outdoor livestock pose snapshots (MpMutations.gml)
        bgl:         _bgl, // host: bugs of the room we share (MpCritters.gml)
        fsl:         _fsl, // host: fish, schools and dive spots of the room we share (MpCritters.gml)
        fml:         _fml, // host: where the swimming fish are now (PF-04)
        caps:        (global[$ "mp_lab_nocaps"] == true) ? [] : [MT_CRIT_CAP, MT_MINE_CAP, MT_MINE_DOWN_CAP], // parts this build shares only when both have them (bugs and fish: MpCritters.gml; mine: MpMine.gml)
        run:         (_mine == undefined) ? undefined : _mine.run,  // the mine: the host's visit she follows, our floor, his room of it,
        df:          (_mine == undefined) ? undefined : _mine.df,   // his ladder there and the monsters we run (MpMine.gml, MpMineMon.gml)
        dlv:         (_mine == undefined) ? undefined : _mine.dlv,
        mlad:        (_mine == undefined) ? undefined : _mine.mlad,
        ldq:         (_mine == undefined) ? undefined : _mine.ldq,  // she used a ladder down and waits for the partner to; false: dying (MpMine.gml mt_mine_out)
        mop:         (_mine == undefined) ? undefined : _mine.mop,
        mpj:         (_mine == undefined) ? undefined : _mine.mpj,  // shots on our side, our arena done (MpMineShot.gml, MpMine.gml)
        aen:         (_mine == undefined) ? undefined : _mine.aen,
        kb:          mt_kids_back_mine(), // the child on her back (MpChildren.gml)
        ah:          (ARI.held_animal_id == PET_ID) ? undefined : ARI.held_animal_id, // the livestock animal in her arms: the host's claim ends when it is not hers any more
        // deepest mine floor: the elevator is shared, like the farm; her solo depth before adopting the host's world stays hers
        mdl:         (mp_is_host() || global.mp_world_adopted) ? MAXIMUM_REACHED_DUNGEON_LEVEL : undefined,
        appearance:  mp_appearance_cached(),
        arh:         mt_art_set().hash, // the pictures set we can send, the one we built in (MpLooks.gml mt_art_xfer, AP-38)
        arx:         mt_art_set().rx,
        arq:         mt_art_got(), // the set that arrived here, built or not: the host sends it once
        lb:          mt_lobby_run_block(), // the host's rules and the lobby (MpLobbyRun.gml)
    };
    mp_out_fill(state);
    global.mp_last_state = state;
    mp_out_commit(state, _sig);
}

// On the end-of-day screen there is no player object; the partner still needs to see that we sleep.
function mp_write_sleep_state() {
    var _bond = global.mp_bond;
    var _sig = mp_sig_of(["sleep", mp_asleep(), mp_eod_reached(), mp_scene_id(), _bond.b, _bond.wd, _bond.v, _bond.pn, global.mp_ev_seq, global.mp_ev_session, global.mp_partner != undefined, mt_lobby_run_sig()]);
    if mp_out_due(_sig) < 0 { return; }
    // Keep showing where and how we lay down (in bed: SleepLoop), so the partner sees us sleeping.
    var _s = global[$ "mp_last_state"];
    if _s != undefined {
        _s.path = []; _s.zz = mp_asleep(); _s.zw = false; _s.pw = false; _s.ps = false; _s.snd = undefined; _s.anp = undefined;
        mp_out_fill(_s);
        // No scene on the end-of-day screen (a stale id would pair or gate the partner); a scene that changes room keeps its id: for a moment
        // there is no player object (lab fixrep eiland_eight_hearts: cs "" let the host start his copy of her private scene)
        _s.cs = (mp_asleep() || mp_scene_catchup_active()) ? "" : mp_scene_id();
        _s.lb = mt_lobby_run_block();
        _s.pet = undefined;
        mp_out_commit(_s, _sig);
        return;
    }
    var _min = {
        player_id: mp_client_id(),
        mver:      MT_VERSION,
        gver:      version_to_string(GAME_VERSION),
        ext:       mp_ext_id(),
        sv:        2,
        tibd:      mp_tibd_mine() ? 1 : 0,
        name:      string(ARI.name),
        location_id: -1,
        x: 0, y: 0, path: [],
        whost:  mp_is_host(),
        zz:     mp_asleep(),
        lb:     mt_lobby_run_block(),
    };
    mp_out_fill(_min);
    mp_out_commit(_min, _sig);
}

// True when the partner's counter has not moved for MP_PARTNER_STALE_MS: their game is gone while the relay still sends
// the last state (a partner without counter, an older mod, is never stale). Such a partner counts as not there.
function mp_state_is_stale(_s) {
    var _t = _s[$ "t"];
    if _t == undefined { return false; }
    var _k = string(_s[$ "player_id"]);
    var _e = global.mp_seen_t[$ _k];
    var _now = current_time();
    if _e == undefined || _e.t != _t { global.mp_seen_t[$ _k] = { t: _t, at: _now, moved: _e != undefined }; return false; }
    return _now - _e.at > MP_PARTNER_STALE_MS;
}

// A partner on another mod version (a build from before "mver" sends none) or on another game version (a mod from before "gver" sends
// none: unknown, no toast) gets one toast per partner version and session; play is never blocked. Without the toast menu nothing is
// marked, so the next tick tries again.
function mp_version_check() {
    var _p = global.mp_partner;
    if _p == undefined { return; }
    var _mv = string(_p[$ "mver"] ?? "");
    var _gv = is_string(_p[$ "gver"]) ? string_copy(_p.gver, 1, 24) : ""; // partner text goes into the toast: keep it short, and only version characters
    for (var _ci = 1; _ci <= string_length(_gv); _ci++) {
        if (string_pos(string_char_at(_gv, _ci), "0123456789.-abcdefghijklmnopqrstuvwxyz") == 0) { _gv = ""; break; }
    }
    var _ours = version_to_string(GAME_VERSION);
    var _mod = _mv != MT_VERSION && global.mp_ver_noted != _mv;
    var _game = _gv != "" && _gv != _ours && global.mp_gver_noted != _gv && global.mp_gver_toasts < 3;
    if !_mod && !_game { return; }
    // A relay that starts before the game's first write sends the file of the last session (an older version after an update).
    var _e = global.mp_seen_t[$ string(_p[$ "player_id"])];
    if _p[$ "t"] != undefined && (_e == undefined || !_e.moved) { return; }
    if ANCHOR.get_menu(Menu.InfoToasts) == undefined || !mp_partner_connected() { return; }
    if _mod {
        global.mp_ver_noted = _mv;
        show_debug_message("[MT] partner runs mod version '" + _mv + "', ours is " + MT_VERSION);
        create_notification(ANCHOR.wrap_for_local(mt_tr("version_mismatch", [mt_partner_name()])));
    }
    if _game {
        global.mp_gver_noted = _gv;
        global.mp_gver_toasts += 1;
        show_debug_message("[MT] partner runs game version '" + _gv + "', ours is " + _ours);
        create_notification(ANCHOR.wrap_for_local(mt_tr("game_version_mismatch", [string_copy(mt_partner_name(), 1, 24), _gv, _ours])));
    }
}

// Her clock waits for the host's: the game's own time stop (CLOCK.time_stopped), ours only while global.mp_clk_held stands. Never
// released into the end-of-day menu, which stops and starts the clock itself (EodMenu.gml).
function mp_clk_hold(_on) {
    if CLOCK == undefined { return; }
    if _on {
        if CLOCK[$ "time_stopped"] != true { CLOCK.time_stopped = true; global.mp_clk_held = true; }
        return;
    }
    if !global.mp_clk_held { return; }
    global.mp_clk_held = false;
    if !mp_asleep() { CLOCK.time_stopped = false; }
}

// Host: his clock stands while her Esc menu is open (MpPause.gml) and behind the morning screen, or her open photo window costs him the morning
// (lab fixload: 10:58 after 190 s).
function mp_clk_host_held() {
    return !mp_asleep() && (global.mp_wake != undefined || mp_pause_partner_says(global.mp_partner));
}

function mp_read_state() {
    global.mp_ext_partner_ok = undefined; // every reading judges the partner again (MpExt.gml mp_ext_partner_ok); a verdict from an earlier partner must not stand

    var _t0  = get_timer();
    var _raw = undefined;
    try { _raw = mp_chan_remote(); } catch (_e0) { return; } // memory channel or remote.json (MpChannel.gml)
    // The joining relay deletes remote.json when the link drops: no partner then, not the last one seen (her bin sale, B13).
    if _raw == undefined { global.mp_partner = undefined; global.mp_title_peer = undefined; mp_pet_clear(); mp_animal_pose_read(undefined); mt_crit_read(undefined); mt_mon_release(); mp_tool_sound_read(undefined); mp_clk_hold(false); mt_lobby_run_peer(); return; }
    mp_pf_add("rd", get_timer() - _t0);
    // The same text as at the last tick means the same data: parse only when it changed. A text that does not parse (the relay or
    // the game caught mid-write) leaves the last good data in place and is tried again next tick.
    var _fresh = (_raw != global.mp_remote_raw);
    if _fresh {
        _t0 = get_timer();
        var _d = undefined;
        try { _d = json_parse(_raw); } catch (_e1) { _d = undefined; }
        mp_pf_add("jp", get_timer() - _t0);
        if !is_struct(_d) || _d[$ "players"] == undefined { return; }
        global.mp_remote_raw  = _raw;
        global.mp_remote_data = _d;
    }
    var data = global.mp_remote_data;
    if data == undefined { return; }
    var players = [];
    for (var i = 0; i < array_length(data.players); i++) {
        var _s = data.players[i];
        if string(_s[$ "player_id"]) == mp_client_id() || (!mp_state_is_stale(_s) && mp_ext_partner_ok(_s)) { array_push(players, _s); } // another extension: not played with (MpExt.gml)
    }
    // A joiner who waits in the lobby on the title writes a state with the marker ti: it has no place, clock or calendar, so it is no partner
    // (not for the day end, the bed, a scene, the ghost). Lab: mp_lab_nofilter = a build from before.
    global.mp_title_peer = undefined;
    if global[$ "mp_lab_nofilter"] != true {
        var _sp = mt_lobby_split(players, mp_client_id());
        players = _sp.game;
        global.mp_title_peer = _sp.title;
    }
    global.mp_partner = undefined;
    for (var i = 0; i < array_length(players); i++) {
        if string(players[i][$ "player_id"]) != mp_client_id() {
            global.mp_partner = players[i];
            if global[$ "mp_lab_rtt"] != undefined { mp_lab_rtt_in(players[i]); } // lab only (MpLab.gml, S16b)
            mp_ev_trim(players[i][$ "ea"]);
            mp_mine_depth_adopt(players[i][$ "mdl"]);
        }
        // One bad state (a mod cosmetic we lack, an odd field) must not stop the partner's events or the next player.
        var _tg = get_timer();
        try { mp_update_ghost(players[i]); } catch (_e) { mp_prog_err("ghost", _e); }
        mp_job_done("rs_ghost", _tg); _tg = get_timer();
        try { mp_apply_player_events(players[i]); } catch (_e) { mp_prog_err("events", _e); }
        mp_job_done("rs_events", _tg);
    }
    mt_lobby_run_peer(); // the host's rules (MpLobbyRun.gml)
    try { mp_pet_remote(global.mp_partner); } catch (_e) { mp_pet_clear(); mp_prog_err("pet", _e); }
    try { mp_pet_feed_read(global.mp_partner); } catch (_e) { mp_prog_err("pet_feed", _e); }
    try { mp_animal_pose_read(global.mp_partner); } catch (_e) { mp_animal_pose_release(); mp_prog_err("animal_pose", _e); }
    try { mt_crit_read(global.mp_partner); } catch (_e) { mt_crit_release(); mp_prog_err("critters", _e); }
    try { mt_mine_read(global.mp_partner); } catch (_e) { mt_mon_release(); mt_shot_clear(); mp_prog_err("mine", _e); }
    if (_fresh || global.mp_partner == undefined) {
        try { mp_tool_sound_read(global.mp_partner); } catch (_e) { mp_prog_err("tool_sfx_recv", _e); }
    }
    var _tn = get_timer();
    mp_version_check();
    mp_perf_log_partner();
    mp_job_done("rs_misc", _tn); _tn = get_timer();
    mp_npc_apply(_fresh); // villagers of the host (MpNpc.gml)
    mp_job_done("rs_npc", _tn);

    if !mp_is_host() {
        var _follow = false;
        for (var i = 0; i < array_length(players); i++) {
            var s = players[i];
            if s[$ "whost"] != true { continue; }
            mp_day_remember_host(s);
            // His clock text going back by itself is a load of an earlier save by him; her own jump (recipe, oversleeping, the end of a scene
            // she played alone) only puts HER clock ahead of his text, and then her hold waits for him.
            var _hostback = is_numeric(s[$ "clk"]) && global[$ "mp_host_clk_seen"] != undefined && s.clk < global.mp_host_clk_seen - MP_CLOCK_BACK;
            if is_numeric(s[$ "clk"]) { global.mp_host_clk_seen = s.clk; }
            if _hostback && CLOCK != undefined { CLOCK.mp_due = undefined; } // owed from the world he left
            // Calendar changes are handled by mp_joiner_day_tick(); between days the clock follows the host.
            // While the host sleeps his clock jumps to 2:00 (EodMenu.gml): her own clock keeps running then.
            // Her clock goes back only with the host's load of an earlier save (_hostback), else never (the game refuses that itself,
            // Clock.set_time; the villagers' schedule follows it): a text ahead
            // of her clock is taken, one level with it or behind it (her clock runs on between his writes, and while a menu stops his
            // clock) stops her clock with the game's own time stop until his time passes hers (lab 07.12.2026: 20 steps back per second).
            _follow = global.mp_host_cal == CALENDAR.time && is_numeric(s[$ "clk"]) && s.clk >= hours(6) && s.clk <= hours(26) && s[$ "zz"] != true && CLOCK != undefined
                && !mp_asleep() && (CLOCK[$ "time_stopped"] != true || global.mp_clk_held);
            if _follow {
                if _hostback && s.clk < CLOCK.time - MP_CLOCK_BACK {
                    // The host loaded an earlier save of this day: his world is the truth, so her clock goes back with it (set directly: the
                    // game refuses Clock.set_time backwards; same as mp_joiner_day_tick). Without this the hold below lasts until he catches up.
                    CLOCK.time = s.clk;
                    mp_clk_hold(false);
                    if global.mp_bed_wait != undefined && global.mp_bed_wait.seen { mp_bed_wait_end(); } // her wait was for the night of the world he left: she gets up
                } else if s.clk > CLOCK.time {
                    mp_clock_to(s.clk); // a jump as the game does it, never into a scene or conversation of hers (MpDay.gml)
                    mp_clk_hold(false);
                    if (__mt_runtime()[$ "clkp"] != undefined) { __mt_runtime().clkp.sets++; }
                } else { mp_clk_hold(true); }
            }
            break;
        }
        if !_follow { mp_clk_hold(false); }
    } else { mp_clk_hold(mp_clk_host_held()); }

    if !mp_is_host() && WEATHER != undefined {
        for (var i = 0; i < array_length(players); i++) {
            var s = players[i];
            if s[$ "whost"] != true { continue; }
            if s[$ "wfc"] != undefined { WEATHER.forecast = s.wfc; }
            var _want = s[$ "wthr"];
            if _want == undefined && WEATHER[$ "forecast"] != undefined {
                _want = WEATHER.forecast[CALENDAR.day()];
            }
            // Her own rain spell (Spells.gml sets under_spell) lasts until she leaves the room, as in solo: the host's calm weather must not wipe it
            // at once (lab 08.12.2026: rain never showed). on_room_start ends the spell, then she follows the host again.
            if _want != undefined && _want != WEATHER.weather && WEATHER[$ "under_spell"] != true {
                WEATHER.set_weather(_want);
                global.mp_last_weather = _want;
            }
            break;
        }
    }
}

// The partner went deeper in the mine: the elevator and "reached mines level" requirements take her floor too.
function mp_mine_depth_adopt(_md) {
    if !is_real(_md) || _md <= MAXIMUM_REACHED_DUNGEON_LEVEL { return; }
    MAXIMUM_REACHED_DUNGEON_LEVEL = min(floor(_md), MAX_DUNGEON_FLOOR);
}

function mp_find_ghost(pid) {
    with obj_mp_ghost {
        if self.mp_player_id == pid { return self; }
    }
    return undefined;
}

// The partner's attachment: -1 (none) or a name; anything else (a number, struct, array, null, a long text) is ignored.
function mp_attachment_ok(_a) {
    return is_string(_a) ? string_length(_a) <= 64 : (is_real(_a) && _a == -1);
}

// Her spot in a shared scene changed: picked again next frame (mp_pair_offset).
function mp_ghost_pref(_g, _pref) {
    if !mp_st_same_spot(_pref, _g.mp_pair_pref) { _g.mp_pair_pref = _pref; _g.mp_pair_off = undefined; _g.mp_pair_gl = undefined; _g.mp_pair_n = -1; _g.mp_pair_blk = undefined; } // -1: due next frame
}

function mp_update_ghost(state) {
    var pid = string(state.player_id);

    if pid == mp_client_id() { return; }

    // Same scene on both sides: the scene puts both players on one spot, so the ghost stands beside the
    // local player (host left, joiner right). One player alone in a scene still sees the other's real position.
    var _cs = mp_scene_id();
    var paired = !mp_scene_catchup_active() && mt_fest_pair(_cs, state[$ "cs"]); // or both in a placement of today's festival (MpFest.gml)
    var same_location = paired || ((state.location_id == CURRENT_LOCATION_ID) && (CURRENT_LOCATION_ID != LocationId.Dungeon || mt_mine_ghost_ok(state))); // the mine: same floor (MpMine.gml)
    var ghost = mp_find_ghost(pid);
    if ghost == undefined && same_location && instance_exists(obj_ari) {
        ghost = instance_create_depth(state.x, state.y, 0, obj_mp_ghost);
        ghost.mp_player_id = pid;
        ghost.x = state.x;
        ghost.y = state.y;
    }
    if ghost == undefined { return; }

    ghost.mp_last_update = 0;
    ghost.visible = same_location && !mp_scene_private(_cs) && (!paired || ghost.mp_pair_off != undefined || mp_wsc_follow(mp_wsc_on(), global.mp_wsc.si) != undefined); // the spouse's spot in the players' wedding; none in a private heart scene
    ghost.mp_pair = paired ? (mp_is_host() ? MP_PAIR_DX : -MP_PAIR_DX) : undefined;
    mp_ghost_pref(ghost, paired ? (mp_st_cue_spot_now() ?? mp_st_spot_here(_cs, mp_is_host())) : undefined); // a cue's spot, else the table's (MpSceneTogether.gml)

    if !same_location {
        mt_pf_held_set(ghost, undefined); // an animal she carried out stands where she was last seen here (MpPuppet.gml)
        ghost.mp_buf    = [];
        ghost.mp_last_i = -1;
        ghost.mp_play   = -1;
        ghost.mt_sbuf   = [];
        ghost.mt_sk     = "";
        return;
    }

    if state[$ "ba"] != undefined { ghost.mp_remote_ba = state.ba; }

    // Her modifiers, attachment, held item, look and breath are applied by her figure when its clock reaches this packet (below, after the path).

    mt_pf_held_set(ghost, state[$ "ah"]); // a livestock animal in her arms

    var _bob = state[$ "bob"];
    ghost.mp_bob = (is_array(_bob) && array_length(_bob) == 3 && is_real(_bob[0]) && is_real(_bob[1]) && is_real(_bob[2])) ? _bob : undefined;

    if is_struct(state[$ "appearance"]) && is_array(state.appearance[$ "assets"]) {
        var app = mt_looks_partner_app(state.appearance); // her own parts not installed here: the game's part of the slot (MpLooks.gml, E5)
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
            if ghost.mt_kb != "" { ghost.par.remove_asset(ghost.mt_kb); ghost.mt_kb = ""; } // put on again below if she still carries it
            paa.apply_to_par(ghost.par);
            ghost.mp_applied_assets = new_names;
            ghost.mp_appearance_key = key;
        }
    }
    mt_kids_back_set(ghost, state[$ "kb"]); // the child on her back

    if is_array(state[$ "path"]) {
        var path = state.path;
        for (var i = 0; i < array_length(path); i++) {
            var s = path[i];
            if is_array(s) { // list form [i, x, y, z, c, an(, ex)] (mp_out_path); null for "an" when there is none
                s = { i: s[0], x: s[1], y: s[2], z: s[3], c: s[4], an: is_nullish(s[5]) ? undefined : s[5], ex: (array_length(s) > 6) ? s[6] : undefined, mt: (array_length(s) > 7) ? s[7] : undefined };
            }
            if s.i > ghost.mp_last_i {
                var sz = 0;
                if s[$ "z"] != undefined { sz = s.z; }
                // The sender writes nothing while it stands still, its frame count runs on: after such a gap on the spot we left, start
                // over from here instead of gliding along the missed frames (lag above the target is only caught up slowly).
                var _bn = array_length(ghost.mp_buf);
                if _bn > 0 && s.i > ghost.mp_last_i + 1 {
                    var _bl = ghost.mp_buf[_bn - 1];
                    if _bl.x == s.x && _bl.y == s.y && _bl.z == sz { ghost.mp_buf = []; ghost.mp_play = -1; }
                }
                array_push(ghost.mp_buf, { i: s.i, x: s.x, y: s.y, z: sz, c: s.c, an: s[$ "an"], ex: mt_pf_ex_read(s[$ "ex"]), mt: mt_pf_mt_read(s[$ "mt"]) });
                ghost.mp_last_i = s.i;
            }
        }

        while (array_length(ghost.mp_buf) > 200) {
            array_delete(ghost.mp_buf, 0, 1);
        }
    }
    mt_pf_snap_push(ghost, state); // her state shows when the figure's clock reaches this packet's newest path sample (MpPuppet.gml)

}
