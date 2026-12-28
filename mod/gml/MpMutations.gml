global.mp_grid_base    = undefined;   // mp_grid_snapshot() of the last scan, kept up to date as the baseline
global.mp_grid_loc     = -1;
global.mp_ev_seq       = 0;
global.mp_ev_queue     = [];
global.mp_ev_session   = "";
global.mp_evseq_by_pid = {};
global.mp_evsess_by_pid = {};
global.mp_evpers_by_pid = {}; // per partner: [session, seq] of the newest gift, kiss or marriage event applied (mp_ev_person_once)
global.mp_ev_diverged  = 0;    // her events that could not be applied or were lost in a gap: both sides may differ until a world copy (mp_ev_diverge)
global.mp_ev_dropped   = 0;    // her events for a room we do not have (mp_apply_one_event); a growing count is a finding, not a failure
global.mp_ev_redo      = undefined; // joiner: { pid, upto, locs, any, sect, had, got } after a partial copy (AP-51, MpWorld.gml mp_world_apply_part)
global.mp_ev_div_t     = -999999; // joiner: time of the last copy request made for a divergence (mp_ev_diverge)
global.mp_ev_cut       = false; // host: her list had a gap; goes out as "cut" in our state until a copy is built (mp_ev_hold)
global.mp_ev_cut_asked = false; // joiner: she asked for a copy for the "cut" the host shows now
global.mp_ev_acked     = undefined; // the newest event of ours the partner has applied; undefined: nobody has heard this session of ours yet
global.mt_fspawn_wait   = [];   // { loc, di, ev, t } of the partner's furniture someone stood on here (mt_fspawn_wait_tick)
global.mt_fspawn_try_t  = 0;
global.mp_room_gone    = [];   // { idx, grid } of interiors whose building the partner removed while we stood inside (mp_room_gone_tick)
global.mp_bld_off      = {};   // joiner: "tx:ty" -> number of her event that last took a building of hers away there (mp_bld_back)
global.mp_bld_kept     = {};   // joiner: "tx:ty:interior" -> what lay in that building of hers before the copy (mp_bld_keep)
global.mp_dyn_alias    = {};   // host: interior number in her events -> the number the same building has here (mp_dyn_same)
global.mp_chest_prev   = {};
global.mp_chest_touch  = {};   // "loc.di:tx:ty:slot" (mt_sorter_key + slot) -> time this player last changed that chest slot (mp_chest_slot_race)
global.mp_ev_replay    = false; // mp_world_replay_own runs: her own events go onto the host's copy (mp_chest_slot_race)
global.mp_craft_paid   = {};   // ingredient id -> { t, res, n, pay, es } of the craft that last paid it (mp_hook_craft_guard; mp_chest_slot_give_back gives the results back)
global.mp_animal_prev  = {};
global.mp_animal_pose_recv = {}; // joiner: "bx:by:idx" -> { an, inst, fsm, samples } of the host's animals outside (mp_animal_pose_read)
global.mp_animal_pose_t    = undefined; // host clock of the last list taken in
global.mp_animal_pose_off  = undefined; // joiner: her clock minus the host's (ms), followed like the villagers' poffset (MpNpc.gml)
global.mp_animal_pose_lt   = undefined; // host clock of the last list the offset was taken from, and the time it plays at on her clock
global.mp_animal_pose_st   = undefined;
global.mp_animal_toys      = {}; // joiner: "tx:ty" -> toy node she has set to "in use" because the host's animal plays on it
global.mp_animal_held      = {}; // joiner: "bx:by:idx" -> { bx, by, an } of the animals in her arms; one put down is reported to the host
global.mp_animal_claim     = {}; // host: "bx:by:idx" -> { bx, by, idx, x, y } of his animals she holds in her arms; his copy waits off screen
global.mp_animal_dropped   = {}; // joiner: "bx:by:idx" -> { x, y, until } a put-down animal stays where she set it until the host's list agrees
global.mp_bell_due     = {};   // "bx:by" -> the partner's bell that waits for ours of that stable to end (mp_apply_bell)
global.mp_crop_prev    = {};
global.mp_ess_prev     = {};   // essence machines (sprinkler, ocarina statue): essence_supply by top-left cell
global.mp_lon_prev     = {};   // switchable objects (lamps, fireplaces, windows): is_on by top-left cell (mp_lon_check)
global.mp_store_ref    = [];   // STORAGE_NODES as last scanned, and their slot signatures
global.mp_store_sig    = [];
global.mp_store_cal    = undefined;
global.mp_store_tc     = 0;
global.mp_grid_hot_to  = 0;    // frame until which the grid scan runs every tick (mp_grid_heat)
global.mp_grid_scan_fc = -1;   // frame of the last grid scan (mp_grid_flush)
global.mp_grid_cal     = undefined;
global.mp_grid_hot_n   = 0;       // hot scans so far (every MP_GRID_HOT_SIG_FRAMES one takes the signatures)
global.mp_grid_paused  = false;   // game_paused() at the last grid scan check: the end of a pause heats the scan
global.mp_grid_was_hot = false;   // the last due check was hot: the first cold one takes a closing full scan (mp_grid_scan_due)
global.mp_grid_full    = 0;       // the scan now due is a full one: 1 closing scan after a hot spell, 2 the cross-check
global.mp_grid_chk_fc  = 0;       // frame from which the next cross-check is due (mp_grid_check)
global.mp_grid_wthr    = undefined; // WEATHER.weather at the last look (mp_grid_watch_weather)
global.mp_grid_mute    = false;   // lab only (mp_lab_grid_check): marks do not heat, so RH1 can show red

#macro MP_GRID_HOT_FRAMES   180  // after a use, interaction, placement or a menu: the grid scan runs every tick for this long (tool swings land late)
#macro MP_GRID_HOT_SIG_FRAMES 18 // while hot, the object-id and terrain signatures (3 to 6 ms) are taken once per this many frames (9 cost her 20 ms/s, AP-46)
#macro MP_GRID_NET_FRAMES   30   // otherwise it looks once per this many frames: the net for what no hook marked
#macro MP_GRID_CHECK_FRAMES 600 // cold: a full cross-check once per this many frames (10 s), its finds are what no hook marked (S24a)
#macro MP_STORE_COLD_FRAMES 120  // chests in other rooms: one look at each per this many frames while nothing is marked (30 while hot)

#macro MP_EV_HISTORY 320       // most events in one out.json (mp_ev_out): a state over Steam is at most 512 KiB (MP_STEAM_MAX_MESSAGE_BYTES), a larger one is never sent
#macro MP_EV_KEEP_MAX 4000     // most events kept for a partner who has heard us before: an outage's work goes over in several states
#macro MP_EV_DIVERGE_MS 300000 // least time between two world copy requests made for a divergence (mp_ev_diverge); Beta 2.1: a copy every ~80 s, at most one per 5 min
#macro MP_SNAP_HOLD_MS 60000   // after a world copy was built, acks cut the event list only up to its mark for this long (mp_ev_hold)
#macro MT_FSPAWN_TRY_MS 1000    // the partner's furniture someone of ours stands on: tried again this often (mt_fspawn_wait_tick)
#macro MT_FSPAWN_WAIT_MS 600000 // and for this long while we stay in that room

global.mp_trim_floor   = -1;   // event number of the newest world copy we built, and until when mp_ev_trim stays below it
global.mp_trim_until   = 0;

// Objects of the current grid by top-left cell; those with hit points, an inventory or a crop also in lists.
// Plus copies of the terrain arrays and JSON signatures of the object ids and the terrain (native, cheap).
function mp_grid_snapshot() {
    var snap = { nodes: {}, hps: [], chests: [], crops: [], subs: [], ess: [], lon: [], rugs: {}, rsig: undefined, gk: undefined, w: undefined, osig: undefined, tsig: undefined };
    if !instance_exists(obj_ari) { return snap; }
    if GRID == undefined { return snap; }

    var wcells  = GRID.dims.x;
    var n_len   = wcells * GRID.dims.y;
    var oid_arr = GRID.node_object_id;
    var par_arr = GRID.node_parent;
    var nodes   = snap.nodes;
    var last    = undefined;

    for (var ni = 0; ni < n_len; ni++) {
        if oid_arr[ni] == undefined { continue; }
        var p = par_arr[ni];
        if p == undefined || p == last { continue; } // next cell of the object just seen: its key is done
        last = p;

        // quest boxes sync through MpProgress (p_tib); a building blueprint's box syncs like a chest
        if p.object_id == ObjectId.TurnInBox && p[$ "building_box"] != true { continue; }

        // The object id belongs to the key: a tree's top-left cell can hold a rock with the same top-left (lab 06.12.2026, farm 20,104),
        // and under one key the tree was never watched, so its hits and its fall never reached the partner.
        var key = string(p.top_left_x) + ":" + string(p.top_left_y) + ":" + string(p.object_id);
        if nodes[$ key] == undefined {
            var e = {
                tlx:  p.top_left_x,
                tly:  p.top_left_y,
                cx:   ni mod wcells,
                cy:   ni div wcells,
                oid:  p.object_id,
                hp:   p[$ "hitpoints"],
                node: p,
            };
            nodes[$ key] = e;
            if e.hp != undefined { array_push(snap.hps, e); }
            if p[$ "inventory"] != undefined { array_push(snap.chests, e); }
            if mp_is_crop_like(p.object_id) { array_push(snap.crops, e); }
            if p[$ "child_grid"] != undefined { array_push(snap.subs, e); } // tables and shelves, MpHousing.gml
            if p.prototype[$ "essence_machine"] != undefined { array_push(snap.ess, e); }
            if p.prototype[$ "interaction_turn_on"] != undefined { array_push(snap.lon, e); } // Interact.gml:569, 119 objects
        }
    }

    snap.osig = json_stringify(oid_arr);
    mp_grid_take_terrain(snap, false);
    mp_housing_snapshot(snap);
    return snap;
}

// No object came or went since snapshot _b: the same id in every cell and every watched node still in place.
function mp_grid_nodes_kept(_b) {
    if _b.osig == undefined || json_stringify(GRID.node_object_id) != _b.osig { return false; }
    if !mp_housing_rugs_kept(_b) { return false; }
    var _w   = GRID.dims.x;
    var _par = GRID.node_parent;
    var _ls  = [_b.hps, _b.chests, _b.crops, _b.subs];
    for (var _l = 0; _l < array_length(_ls); _l++) {
        var _a = _ls[_l];
        for (var _i = 0; _i < array_length(_a); _i++) {
            if _par[_a[_i].cy * _w + _a[_i].cx] != _a[_i].node { return false; }
        }
    }
    return true;
}

// Terrain changed since snapshot _b (signature): send the changed cells if _emit, then copy it into _b.
function mp_grid_take_terrain(_b, _emit) {
    var _gk  = GRID.node_terrain_ground_kind;
    var _wt  = GRID.node_terrain_is_watered;
    var _tt  = get_timer();
    var _sig = json_stringify([_gk, _wt]);
    mp_job_done("sg_tsig", _tt);
    if (_sig == _b.tsig) { return; }
    var _n   = array_length(_gk);
    var _cgk = array_create(_n, undefined);
    var _cw  = array_create(_n, undefined);
    array_copy(_cgk, 0, _gk, 0, _n);
    array_copy(_cw, 0, _wt, 0, _n);
    if _emit { mp_terrain_diff(_b.gk, _b.w, _cgk, _cw); }
    _b.gk   = _cgk;
    _b.w    = _cw;
    _b.tsig = _sig;
}

function mp_terrain_diff(prev_gk, prev_w, cur_gk, cur_w) {
    var w_cells = GRID.dims.x;
    var n_len   = array_length(cur_gk);
    // Ground first, water after: write_ground clears the watered flag of the whole 2x2 tile (Terrain.gml:28), so a tile tilled
    // in the rain (Hoe.gml:44) arrived with its top row dry when tgk and tw went out cell by cell.
    for (var ni = 0; ni < n_len; ni++) {
        var new_gk = cur_gk[ni];
        var old_gk = prev_gk[ni];
        if new_gk != old_gk {
            var cy = ni div w_cells;
            var cx = ni - cy * w_cells;
            mp_emit_event({ k: "tgk", cx: cx, cy: cy, gk: new_gk });
        }
    }
    for (var ni = 0; ni < n_len; ni++) {
        var new_w = cur_w[ni];
        var old_w = prev_w[ni];
        if new_w != old_w {
            var cy = ni div w_cells;
            var cx = ni - cy * w_cells;
            mp_emit_event({ k: "tw", cx: cx, cy: cy, w: new_w });
        }
    }
}

// Remote events changed this grid right after our scan (mp_tick scans first): make them the baseline so
// they are not sent back. Same result as a fresh snapshot, without the rebuild when no object came or went.
function mp_grid_rebase() {
    var _b = global.mp_grid_base;
    if !instance_exists(obj_ari) || GRID == undefined || _b == undefined || _b.gk == undefined || !mp_grid_nodes_kept(_b) {
        global.mp_grid_base = mp_grid_snapshot();
        return;
    }
    for (var _i = 0; _i < array_length(_b.hps); _i++) { _b.hps[_i].hp = _b.hps[_i].node[$ "hitpoints"]; }
    mp_grid_take_terrain(_b, false);
}

// Something may be changing here: the scan looks every tick. Called by the hooks that mark an area (MpHooks.gml) and by a day change.
function mp_grid_heat() {
    global.mp_grid_hot_to = __mt_runtime().fc + MP_GRID_HOT_FRAMES;
}

// A pause (menu, scene, loading screen) is not hot by itself: hot scans stringify both terrain layers and the object ids every tick
// (5 ms in the lab, 70 ms live in a scene). What a menu changes is marked by the hooks; the end of the pause heats (mp_grid_scan_due).
function mp_grid_is_hot() {
    return __mt_runtime().fc < global.mp_grid_hot_to;
}

// Grid hooks (S24a, local config key grid_hooks, default on): the scan runs only while a hook heated it (mp_grid_mark), then one closing
// full scan; cold, a full cross-check every MP_GRID_CHECK_FRAMES whose finds are what no hook marked (mp_grid_found), and a full scan
// before leaving a room (MpHooks.gml mp_hook_room_leave). Off: the old cold net every MP_GRID_NET_FRAMES.
function mp_grid_hooks_on() {
    return __mt_runtime()[$ "grid_hooks"] != false;
}

// A weather change waters the grid (Weather.gml set_weather -> water_all): the joiner follows the host's weather in mp_read_state
// (MpManager.gml) without any hook, so the change itself marks (lab RH1 09.12.2026: 8 unmarked tw on the joiner after the host's rain).
function mp_grid_watch_weather() {
    if WEATHER == undefined || WEATHER.weather == global.mp_grid_wthr { return; }
    if global.mp_grid_wthr != undefined { mp_grid_mark("weather"); }
    global.mp_grid_wthr = WEATHER.weather;
}

// Is the grid scan due this tick? Hot: always (as before). Hooks on and not paused: a closing full scan when a hot spell ends, the
// cross-check when due, else nothing (both heavy: mp_scan_grid takes them only with mp_heavy_try, else they stay owed). Hooks off: once per MP_GRID_NET_FRAMES, on a tick the chest scan does not use for its own reference pass (half a period
// apart). A new day (rain, crops, machines) heats it.
function mp_grid_scan_due() {
    mp_grid_watch_weather();
    if global.mp_grid_cal != CALENDAR.time {
        if global.mp_grid_cal != undefined { mp_grid_heat(); }
        global.mp_grid_cal = CALENDAR.time;
    }
    var _pz = game_paused();
    if global.mp_grid_paused && !_pz { mp_grid_heat(); } // a menu closed: what it changed is looked at every tick for a while
    global.mp_grid_paused = _pz;
    if mp_grid_is_hot() { global.mp_grid_was_hot = true; mp_probe("grid_hot_scan"); return true; }
    if mp_grid_hooks_on() {
        if _pz { mp_chest_scan_open(); return false; } // a menu or scene: its end heats, the closing scan follows that
        if global.mp_grid_was_hot { global.mp_grid_full = 1; return true; }
        if __mt_runtime().fc >= global.mp_grid_chk_fc { global.mp_grid_full = 2; return true; }
        return false;
    }
    var _p = mp_ticks(MP_GRID_NET_FRAMES);
    if global.mp_store_tc % _p == _p div 2 { mp_probe("grid_net_scan"); return true; }
    return false;
}

// Scan now if this frame has not: a change of ours that no hook marked sits unscanned until the net tick, and a partner event applied
// to this grid would make it part of the baseline (mp_grid_rebase), so it would never be sent.
// _why names the caller in the finds: flush (a partner event comes), leave (MpHooks.gml mp_hook_room_leave).
function mp_grid_flush(_why = "flush") {
    if global.mp_grid_scan_fc == __mt_runtime().fc { return; }
    mp_probe("grid_" + _why);
    mp_grid_watch_weather();
    var _cold = mp_grid_hooks_on() && !mp_grid_is_hot() && !global.mp_grid_was_hot;
    var _s0 = global.mp_ev_seq;
    mp_scan_grid(true);
    if _cold { mp_grid_found(_why, _s0); } // cold and not closed yet: nothing marked what this scan sends
}

// The cross-check: a forced full scan of a cold grid; what it sends no hook marked. Also the lab's mp_lab_grid_check.
function mp_grid_check() {
    var _tc = get_timer();
    var _s0 = global.mp_ev_seq;
    mp_probe("grid_check");
    global.mp_grid_chk_fc = __mt_runtime().fc + MP_GRID_CHECK_FRAMES;
    mp_scan_grid(true);
    mp_grid_found("check", _s0);
    mp_job_done("sg_check", _tc);
}

// A full scan on a cold grid sent events since mp_ev_seq _s0: those are changes no hook marked (S24a, RH1). Counted in probes
// grid_unmarked and grid_unmarked_<why>, the first 40 kept in mp_grid_unmarked for the lab, and one log line per find. Each is a finding:
// a write path of the game that no hook covers.
function mp_grid_found(_why, _s0) {
    try { // runs in the flush before a partner event: a throw here must not stop that event
    var _d = global.mp_ev_seq - _s0;
    if _d <= 0 { return; }
    mp_probe("grid_unmarked", _d);
    mp_probe("grid_unmarked_" + _why, _d);
    var _q = global.mp_ev_queue;
    var _l = global[$ "mp_grid_unmarked"];
    if _l == undefined { _l = []; global.mp_grid_unmarked = _l; }
    var _log = array_length(_l) < 40; // a lasting source without a hook logs its first finds, then only counts
    var _ks = "";
    for (var _i = max(0, array_length(_q) - _d); _i < array_length(_q); _i++) {
        var _k = _q[_i][$ "k"];
        _ks += " " + string(_k);
        if array_length(_l) < 40 { array_push(_l, _why + ":" + string(_k) + "@" + string(_q[_i][$ "cx"] ?? _q[_i][$ "tx"]) + "," + string(_q[_i][$ "cy"] ?? _q[_i][$ "ty"])); }
    }
    if _log { show_debug_message("[MT] grid " + _why + " found " + string(_d) + " change(s) no hook marked:" + _ks); }
    } catch (_e) { mp_prog_err("grid_found", _e); }
}

// We left the farm: what our animals ate there after the last scan. One that eats or walks to its food finishes the meal at once in the
// game's room_end (Game.gml:948), after the scan of mp_hook_room_leave, so the partner kept that grass or crop until the digest found it.
function mp_grid_grazed() {
    var _b = global.mp_grid_base;
    if global.mp_grid_loc != LocationId.Farm || _b == undefined || global.mp_grid_cal != CALENDAR.time { return; } // a new day grew the farm: his copy brings it
    var _g = GRIDS[LocationId.Farm];
    var _w = _g.dims.x;
    var _ks = struct_get_names(_b.nodes);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _e = _b.nodes[$ _ks[_i]];
        if _g.node_object_id[_e.cy * _w + _e.cx] != undefined { continue; }
        var _cat = object_id_to_object_category(_e.oid);
        if _cat == ObjectCategory.Grass || _cat == ObjectCategory.Crop { mp_emit_event({ k: "gone", cx: _e.cx, cy: _e.cy, oid: _e.oid, loc: LocationId.Farm }); }
    }
    for (var _j = 0; _j < array_length(_b.crops); _j++) { // a crop that grows back stays, only its state fell
        var _c = _b.crops[_j];
        if (_g.node_parent[_c.cy * _w + _c.cx] != _c.node || object_id_to_object_category(_c.oid) != ObjectCategory.Crop
            || global.mp_crop_prev[$ (string(_c.tlx) + ":" + string(_c.tly))] == mp_crop_sig(_c.node)) { continue; }
        var _ev = mp_crop_ev(_c);
        _ev.loc = LocationId.Farm;
        mp_emit_event(_ev);
    }
}

function mp_scan_grid(_force = false) {
    if !instance_exists(obj_ari) { return; }
    if GRID == undefined { return; }
    var _fc = __mt_runtime().fc;

    // two barns of one kind share a location id; the dyn index tells them apart
    var _gl = CURRENT_LOCATION_ID + 1000 * ((CURRENT_DYN_INDEX ?? -1) + 1);
    if global.mp_grid_loc != _gl {
        try { mp_grid_grazed(); } catch (_e) { mp_prog_err("grid_grazed", _e); }
        global.mp_grid_loc = _gl;
        global.mp_grid_base = mp_grid_snapshot();
        mp_node_state_baseline_from(global.mp_grid_base.nodes);
        mp_items_reset_on_location_change();
        global.mp_grid_scan_fc = _fc;
        return;
    }

    var prev = global.mp_grid_base;
    if prev == undefined || prev.gk == undefined {
        global.mp_grid_base = mp_grid_snapshot();
        mp_node_state_baseline_from(global.mp_grid_base.nodes);
        global.mp_grid_scan_fc = _fc;
        return;
    }

    if !_force && !mp_grid_scan_due() { return; }
    mp_job_done("sg_due", get_timer()); // count of scans that ran (the time is 0)
    var _full = global.mp_grid_full; // 1 closing scan, 2 the cross-check (mp_grid_scan_due): all signatures, like _force
    global.mp_grid_full = 0;
    if _full != 0 && !mp_heavy_try() { return; } // another heavy job has this frame: was_hot and chk_fc stay, the next tick takes it
    if _full == 1 { global.mp_grid_was_hot = false; mp_probe("grid_close_scan"); }
    if _full == 2 { mp_grid_check(); return; }

    // Cold net: the terrain signature (both layers as json, 3 to 4 ms in town) and the check below (2 to 3 ms) take turns, so no tick pays both.
    var _hot = _force || _full == 1 || mp_grid_is_hot();
    if !_hot && (global.mp_store_tc div mp_ticks(MP_GRID_NET_FRAMES)) % 2 == 1 { mp_grid_take_terrain(prev, true); return; }

    // Usual tick: nothing came or went, so only hit points, chests, crops and terrain can have changed.
    // Hot: the two big signatures (object ids, terrain) only every MP_GRID_HOT_SIG_FRAMES, hit points, chests and crops every tick.
    var _sig = !_hot || _force || _full == 1 || (global.mp_grid_hot_n++ % mp_ticks(MP_GRID_HOT_SIG_FRAMES)) == 0;
    var _tk = get_timer();
    var _kept = !_sig || mp_grid_nodes_kept(prev);
    if _sig { mp_job_done("sg_kept", _tk); }
    if _kept {
        if _sig { global.mp_grid_scan_fc = _fc; } // a tick without the signatures is no complete scan: a partner event must still flush
        var _tg = get_timer();
        for (var i = 0; i < array_length(prev.hps); i++) {
            var e = prev.hps[i];
            var h = e.node[$ "hitpoints"];
            if h != undefined && e.hp != undefined && e.hp > h {
                mp_emit_event({ k: "hit", cx: e.cx, cy: e.cy, oid: e.oid, dmg: e.hp - h });
            }
            e.hp = h;
        }
        mp_job_done("sg_hps", _tg); _tg = get_timer();
        mp_scan_node_state(prev, _sig);
        mp_job_done("sg_nstate", _tg); _tg = get_timer();
        mp_housing_scan_subs(prev);
        mp_job_done("sg_housing", _tg);
        if _hot && _sig { mp_grid_take_terrain(prev, true); }
        return;
    }

    // A full snapshot is a heavy job: if the world-fact read or the chest pass has this frame, the next tick finds the same change again.
    if !_force && _full == 0 && !mp_heavy_try() { mp_grid_heat(); return; } // hot: the cold net must not wait out its period for it (a closing scan holds the frame already)
    global.mp_grid_scan_fc = _fc;
    var cur = mp_grid_snapshot();
    var prev_nodes = prev.nodes;
    var prev_keys = struct_get_names(prev_nodes);
    for (var i = 0; i < array_length(prev_keys); i++) {
        var k = prev_keys[i];
        if cur.nodes[$ k] == undefined {
            var p = prev_nodes[$ k];
            var _gv = { k: "gone", cx: p.cx, cy: p.cy, oid: p.oid };
            if mp_harvest_hand_take(string(p.tlx) + ":" + string(p.tly)) { _gv.hv = true; } // picked by hand (MpItems.gml mp_harvest_race)
            mp_site_mark(_gv, p); // a building site's box (MpItems.gml mp_site_gone)
            mp_emit_event(_gv);
            mp_bld_note_off(p);
            mp_harvest_note(p, _gv[$ "hv"] == true ? global.mp_ev_seq : undefined);
            mt_sorter_cell_gone(k);
        }
    }

    mp_housing_diff_gone(prev, cur);

    var cur_keys = struct_get_names(cur.nodes);
    for (var i = 0; i < array_length(cur_keys); i++) {
        var k = cur_keys[i];
        var c = cur.nodes[$ k];
        var p = prev_nodes[$ k];
        if p == undefined {
            mp_emit_spawn(c);
        } else if p.oid != c.oid {

            mp_emit_event({ k: "gone",  cx: p.cx, cy: p.cy, oid: p.oid });
            mp_bld_note_off(p);
            mt_sorter_cell_gone(k);
            mp_emit_spawn(c);
        } else if c.hp != undefined && p.hp != undefined && p.hp > c.hp {
            mp_emit_event({ k: "hit", cx: c.cx, cy: c.cy, oid: c.oid, dmg: p.hp - c.hp });
        }
    }

    mp_scan_node_state(cur);
    mp_housing_diff(prev, cur);
    if cur.tsig != prev.tsig { mp_terrain_diff(prev.gk, prev.w, cur.gk, cur.w); }
    global.mp_grid_base = cur;
}

// A stack is on the cursor of the open chest menu: in no bag and no chest, so a crash would lose it once its emptied slot is sent. The chest scan
// waits until it is put down; not once the menu closes, the emptied slot goes out before the chest is released (mt_sorter_claim_tick), and
// not when the partner changed that chest (mp_apply_cslot).
function mp_chest_on_cursor() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    return _m != undefined && !_m.close_requested && _m[$ "left_menu"] != undefined && _m.left_menu.hand.slot(0).count != 0;
}

// The slots of node _np against their last signatures; changed ones go as cslot. _sub: _np is the feeder on the platform at _tlx,_tly.
// _held: also with a stack on the cursor (mp_apply_cslot).
function mp_chest_scan(_tlx, _tly, _oid, _np, _sub, _held = false) {
    if !_held && mp_chest_on_cursor() { return; }
    var ckey = string(_tlx) + ":" + string(_tly);
    var slots = _np.inventory.serialize();
    var sigs  = mp_slot_sigs(slots);
    var prev  = global.mp_chest_prev[$ ckey];
    global.mp_chest_prev[$ ckey] = sigs;
    if prev == undefined || array_length(prev) != array_length(sigs) { return; }
    for (var si = 0; si < array_length(sigs); si++) {
        if prev[si] != sigs[si] {
            global.mp_chest_touch[$ mt_sorter_key(CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _tlx, _tly) + ":" + string(si)] = current_time();
            var ev = { k: "cslot", tx: _tlx, ty: _tly, oid: _oid, si: si, sl: slots[si], fr: prev[si] }; // fr: the slot as this change began, see mp_chest_slot_race
            if _sub { ev.sub = true; }
            mp_emit_event(ev);
        }
    }
}

// The chest whose menu we have open (our claim, MpSorter.gml mt_sorter_claim_tick), every tick of the pause: its edits waited for the menu
// to close, the partner's chest was stale that long and her digest asked for a repair (KERN-19 run 16, 22.12.2026: c:88:34:1624 twice).
// _held: also with a stack on the cursor: the host's copy carries the emptied slot, his put-back must be a change after it (MpWorld.gml, MpWorldPart.gml).
function mp_chest_scan_open(_held = false) {
    var _o = mp_chest_open_cell();
    if _o != undefined { mp_chest_scan(_o.c.tlx, _o.c.tly, _o.c.oid, _o.n, _o.sub, _held); }
}

// { n, c, sub }: the chest whose menu we have open and its entry of the scan (sub: the table or platform it stands on), else undefined.
function mp_chest_open_cell() {
    var _c = global[$ "mt_claim_mine"];
    var _b = global[$ "mp_grid_base"];
    if _c == undefined || _b == undefined || _b[$ "chests"] == undefined { return undefined; }
    for (var i = 0; i < array_length(_b.chests); i++) {
        if _b.chests[i].node == _c.n { return { n: _c.n, c: _b.chests[i], sub: false }; }
    }
    for (var i = 0; i < array_length(_b.subs); i++) { // on a table, or the auto feeder on its platform (mp_scan_node_state)
        if mp_feeder_child(_b.subs[i].node) == _c.n { return { n: _c.n, c: _b.subs[i], sub: true }; }
    }
    return undefined;
}

// The slots of chest _node as the partner knows them while a stack on the cursor holds its changes back (mp_chest_scan), else undefined. The digest
// sums these (MpDigest.gml): the live ones differ from the partner's for as long as the stack is held (KERN-19 run 19, c:24:13:194).
function mp_chest_sent(_node) {
    if !mp_chest_on_cursor() { return undefined; }
    var _o = mp_chest_open_cell();
    var _p = (_o != undefined && _o.n == _node) ? global.mp_chest_prev[$ string(_o.c.tlx) + ":" + string(_o.c.tly)] : undefined;
    if !is_array(_p) { return undefined; }
    var _out = [];
    for (var i = 0; i < array_length(_p); i++) { array_push(_out, json_parse(_p[i])); }
    return _out;
}

// The storage on a base's child grid (the ocarina statue's way, mp_ess_child): the auto feeder on its platform, and (AP-52) a chest on a
// table (every chest may stand on one, furniture.toml can_be_child): its slots had no event at all. Else undefined.
// shortcut: the first one only; a table with two chests syncs the first, the digest names the other ("c:") and a repair carries it.
function mp_feeder_child(_base) {
    var _cg = (_base == undefined) ? undefined : _base[$ "child_grid"];
    if _cg == undefined { return undefined; }
    for (var _i = 0; _i < array_length(_cg.node_parent); _i++) {
        var _c = _cg.node_parent[_i];
        if _c != undefined && _c[$ "inventory"] != undefined { return _c; }
    }
    return undefined;
}

// The "cstate" event of a crop in the snapshot.
function mp_crop_ev(_c) {
    var _n = _c.node;
    return {
        k:  "cstate",
        tx: _c.tlx, ty: _c.tly, oid: _c.oid,
        st: _n.stage,
        dc: _n.day_count,
        rc: _n.regrow_cycle,
        mt: (_n[$ "managed_timer"] == undefined) ? -1 : _n.managed_timer,
        cf: _n.ctx,
    };
}

// Chest slots and crop states of the snapshot's nodes against their last signatures. _bulk false (hot tick without the signatures):
// only the cheap supply checks; chest and crop signatures cost 0.1 ms per chest/crop and run once per MP_GRID_HOT_SIG_FRAMES.
function mp_scan_node_state(snap, _bulk = true) {
    for (var i = 0; _bulk && i < array_length(snap.chests); i++) {
        var cc = snap.chests[i];
        mp_chest_scan(cc.tlx, cc.tly, cc.oid, cc.node, false);
    }
    // the auto feeder sits on its platform's child grid (Furniture.gml:624), a chest may stand on a table: looked up each tick like the
    // statue, their slots go as cslot with sub
    for (var i = 0; _bulk && i < array_length(snap.subs); i++) {
        var fc = snap.subs[i];
        var fd = mp_feeder_child(fc.node);
        if fd != undefined { mp_chest_scan(fc.tlx, fc.tly, fc.oid, fd, true); }
    }

    // Essence put into a sprinkler or statue (Interact.gml:850) changes no object id: compare the supply like a chest slot.
    for (var i = 0; i < array_length(snap.ess); i++) {
        var ec = snap.ess[i];
        mp_ess_check(ec.tlx, ec.tly, ec.node, false);
    }
    // the ocarina statue sits on its base's child grid (Furniture.gml:617), looked up each tick: it can be put on later
    for (var i = 0; i < array_length(snap.subs); i++) {
        var sc = snap.subs[i];
        mp_ess_check(sc.tlx, sc.tly, mp_ess_child(sc.node), true);
    }
    for (var i = 0; i < array_length(snap.lon); i++) { mp_lon_check(snap.lon[i]); }

    for (var i = 0; _bulk && i < array_length(snap.crops); i++) {
        var pc = snap.crops[i];
        var pn = pc.node;
        var pkey = string(pc.tlx) + ":" + string(pc.tly);
        var psig = mp_crop_sig(pn);
        if global.mp_crop_prev[$ pkey] != psig {
            var _hv = mp_harvest_hand_take(pkey);
            mp_harvest_note_regrow(pkey, global.mp_crop_prev[$ pkey], pn, _hv ? global.mp_ev_seq + 1 : undefined); // the number of the "cstate" below
            global.mp_crop_prev[$ pkey] = psig;
            if object_id_to_object_category(pc.oid) == ObjectCategory.Bush { // a berry bush has only the day count (Interact.gml:229 sets 0)
                var _bv = { k: "cstate", tx: pc.tlx, ty: pc.tly, oid: pc.oid, dc: pn.day_count };
                if _hv { _bv.hv = true; }
                mp_emit_event(_bv);
                continue;
            }
            var _cv = mp_crop_ev(pc);
            if _hv { _cv.hv = true; }
            mp_emit_event(_cv);
        }
    }
}

// Grid of a registered chest: { loc } or { loc, di } for a building interior; undefined if in no grid.
function mp_node_home(_n) {
    for (var l = 0; l < LocationId.LEN; l++) {
        var g = GRIDS[l];
        if g == undefined { continue; }
        var ni = g.try_node_index_for_cell(_n.top_left_x, _n.top_left_y);
        if ni != undefined && g.node_parent[ni] == _n { return { loc: l }; }
    }
    for (var d = 0; d < DYNAMIC_GRIDS.count(); d++) {
        var dg = DYNAMIC_GRIDS.get(d);
        if dg == undefined { continue; }
        var dni = dg.try_node_index_for_cell(_n.top_left_x, _n.top_left_y);
        if dni != undefined && dg.node_parent[dni] == _n { return { loc: dg.location_id, di: d }; }
    }
    return undefined;
}

// Crafting pays from chests in every location (Recipe.gml:282-295), mp_scan_grid only diffs GRID:
// send the changed slots of chests elsewhere. A new day changes machines on each side, so it re-baselines.
// Every chest is looked at once per 30 frames while the grid is hot (a use, a menu, a mark), else once per MP_STORE_COLD_FRAMES:
// chests in other rooms only change by crafting (marked "store") or by the partner (events set their signatures). One slice of the
// list per tick (not all of them on one tick). The pass over the whole list (reference check, rebuild, crafting) is the heavy job
// of this scan: it yields to another heavy job of the same frame and keeps its phase.
function mp_scan_storage() {
    if !instance_exists(obj_ari) { return; }
    var _hot = mp_grid_is_hot();
    var _p  = mp_ticks(_hot ? 30 : MP_STORE_COLD_FRAMES);
    var _ph = global.mp_store_tc % _p;
    var _c  = STORAGE_NODES.count();
    // count and day are checked every tick (cheap); the O(n) reference compare once per period while hot, once in four while cold:
    // a chest swapped for another of the same count needs a use or an interaction, and those heat the grid
    var _marked = (mp_progress_state().dirty[$ "store"] ?? 0) > 0; // crafting paid from chests: look at every chest this tick (MpHooks.gml)
    var _full = _marked || _c != array_length(global.mp_store_ref) || global.mp_store_cal != CALENDAR.time
        || (_ph == 0 && (_hot || global.mp_store_tc % (4 * _p) == 0));
    if _full && !mp_heavy_try() { return; }
    global.mp_store_tc++;
    var _all = mp_hook_take("store");
    if _full { // the day change is checked every tick: slices must not diff what the new day did to the machines
        var _re = _c != array_length(global.mp_store_ref) || global.mp_store_cal != CALENDAR.time;
        for (var i = 0; i < _c && !_re; i++) { _re = STORAGE_NODES.get(i) != global.mp_store_ref[i]; }
        if _re {
            global.mp_store_cal = CALENDAR.time;
            global.mp_store_ref = array_create(_c, undefined);
            global.mp_store_sig = array_create(_c, undefined);
            for (var i = 0; i < _c; i++) {
                global.mp_store_ref[i] = STORAGE_NODES.get(i);
                global.mp_store_sig[i] = mp_inventory_sigs(global.mp_store_ref[i].inventory);
            }
            return;
        }
    }
    var _n = array_length(global.mp_store_ref);
    var _lo = _all ? 0  : (_ph * _n) div _p;
    var _hi = _all ? _n : ((_ph + 1) * _n) div _p;
    for (var i = _lo; i < _hi; i++) {
        var n = global.mp_store_ref[i];
        var sigs = mp_inventory_sigs(n.inventory);
        var old = global.mp_store_sig[i];
        global.mp_store_sig[i] = sigs;
        if array_length(old) != array_length(sigs) { continue; }
        var changed = [];
        for (var si = 0; si < array_length(sigs); si++) { if old[si] != sigs[si] { array_push(changed, si); } }
        if array_length(changed) == 0 { continue; }
        var home = mp_node_home(n);
        if home == undefined { continue; }
        if home.loc == CURRENT_LOCATION_ID && home[$ "di"] == CURRENT_DYN_INDEX { continue; } // mp_scan_grid sends these
        var slots = n.inventory.serialize();
        for (var ci = 0; ci < array_length(changed); ci++) {
            var ev = { k: "cslot", tx: n.top_left_x, ty: n.top_left_y, oid: n.object_id, si: changed[ci], sl: slots[changed[ci]], loc: home.loc };
            if home[$ "di"] != undefined { ev.di = home.di; }
            mp_emit_event(ev);
        }
    }
}

// New event stream: counter restarts at 0 under a fresh session token, so peers
// drop their stale high-water mark instead of skipping everything we send next.
function mp_events_reset() {
    global.mp_ev_seq        = 0;
    global.mp_ev_queue      = [];
    global.mp_ev_session    = mp_random_hex(8);
    global.mp_evseq_by_pid  = {};
    global.mp_evsess_by_pid = {};
    global.mp_evpers_by_pid = {};
    global.mp_ev_cut        = false;
    global.mp_ev_acked      = undefined;
    global.mp_harvest_cut   = {}; // its event numbers are the old stream's
    global.mp_site_lost     = {};
    global.mp_site_owed     = {};
    global.mp_bld_off       = {}; // so are these
    global.mp_dyn_alias     = {};
    global.mp_trim_until    = 0;
    mp_npc_reset();
}

// What out.json carries as "evs": the list while the partner is there to read it, else nothing (the list itself stays). At most
// MP_EV_HISTORY: the newest, or from the oldest one the partner has not applied yet when an outage left more; the rest follows its acks.
// A partner of another ext is no partner (mp_read_state leaves global.mp_partner undefined), so she gets no events: they name locations and items by number.
function mp_ev_out() {
    if global.mp_partner == undefined { return []; }
    var _q = global.mp_ev_queue;
    var _i = array_length(_q) - MP_EV_HISTORY;
    if _i <= 0 { return _q; }
    while (_i > 0 && is_real(global.mp_ev_acked) && _q[_i - 1].s > global.mp_ev_acked) { _i--; }
    var _out = array_create(MP_EV_HISTORY, undefined);
    array_copy(_out, 0, _q, _i, MP_EV_HISTORY);
    return _out;
}

// "ea" of out.json: how far we have applied the partner's events, [session, seq, applied]; the partner drops its events up to seq and
// sends on from applied (above seq only for a host who just built a copy).
// Undefined: nothing known yet, or a world copy is on its way: it sets this mark back to the copy's own (mp_world_apply),
// which may lie below what we applied to the old world, so those events must stay in the partner's list until then.
function mp_ev_ack() {
    var _p = global.mp_partner;
    if _p == undefined || mp_world_apply_pending() { return undefined; }
    var _pid = string(_p[$ "player_id"]);
    var _n   = global.mp_evseq_by_pid[$ _pid];
    if _n == undefined { return undefined; }
    // Host, after building a copy: she replays her events above its mark onto it (mp_world_replay_own), so she must still have them.
    var _jk = global[$ "mp_snap_jack"];
    var _keep = (mp_is_host() && is_real(_jk) && current_time() < global.mp_trim_until) ? min(_n, _jk) : _n;
    return [global.mp_evsess_by_pid[$ _pid], _keep, _n];
}

// A world copy was built at event _seq. Its joiner may apply it much later (the relay asks for a copy on every reconnect, the game
// does not know), meanwhile it applies and acks our newer events to its old world, and the copy then takes its mark back to _seq
// (mp_world_apply): those events must still be in our list to be replayed. So for MP_SNAP_HOLD_MS acks cut only up to _seq.
function mp_ev_hold(_seq) {
    global.mp_ev_cut = false; // the copy makes up for what her list lost
    global.mp_trim_floor = _seq;
    global.mp_trim_until = current_time() + MP_SNAP_HOLD_MS;
}

// The partner's "ea" (see mp_ev_ack): drop our events it has applied. Another session or an older (lower) mark cuts nothing.
function mp_ev_trim(_ea) {
    if !is_array(_ea) || array_length(_ea) < 3 || string(_ea[0]) != global.mp_ev_session { return; }
    global.mp_ev_acked = _ea[2];
    if is_real(_ea[2]) { mp_harvest_heard(_ea[2]); } // before her events of the same state are applied
    // A joiner with a copy on its way keeps her list whole: the host acks events its copy was built without, and the copy
    // replays them (mp_world_replay_own) only if they are still here when it is applied.
    if mp_world_apply_pending() { return; }
    var _upto = _ea[1];
    if current_time() < global.mp_trim_until { _upto = min(_upto, global.mp_trim_floor); }
    var _q = global.mp_ev_queue;
    var _n = 0;
    while (_n < array_length(_q) && _q[_n].s <= _upto) { _n++; }
    if _n > 0 { array_delete(_q, 0, _n); }
}

function mp_emit_event(ev) {
    if ev[$ "k"] == "cslot" && mt_role() == "join" { global.mp_chest_save_due = true; } // mp_chest_save_tick (MpDay.gml)
    global.mp_ev_seq++;
    ev.s = global.mp_ev_seq;

    if ev[$ "loc"] == undefined {
        ev.loc = CURRENT_LOCATION_ID;
        if CURRENT_DYN_INDEX != undefined { ev.di = CURRENT_DYN_INDEX; } // building interiors live in DYNAMIC_GRIDS (Game.gml:687)
    }
    mt_mine_tag_ev(ev); // made in the mine: its run and floor (MpMine.gml floor guard)
    array_push(global.mp_ev_queue, ev);
    while (array_length(global.mp_ev_queue) > (is_real(global.mp_ev_acked) ? MP_EV_KEEP_MAX : MP_EV_HISTORY)) {
        array_delete(global.mp_ev_queue, 0, 1);
    }
}

function mp_emit_spawn(c) {
    if c[$ "node"] != undefined {
        var cat = object_id_to_object_category(c.oid);
        if cat == ObjectCategory.Furniture {
            var inv_list = List();
            var fobj = create_grid_object_serialization_data(c.node, inv_list);
            mp_emit_event({ k: "fspawn", obj: fobj, invs: inv_list.to_array() });
            return;
        }
        if cat == ObjectCategory.Building {
            mp_emit_bspawn(c.node);
            return;
        }
    }
    mp_emit_event({ k: "spawn", tx: c.tlx, ty: c.tly, oid: c.oid, hp: c.hp });
}

function mp_emit_bspawn(node) {
    var inv_list = List();
    var bobj = create_grid_object_serialization_data(node, inv_list);

    var dyn_data = undefined;
    if node[$ "dyn_index"] != undefined && DYNAMIC_GRIDS != undefined {
        var dg = DYNAMIC_GRIDS.get(node.dyn_index);
        if dg != undefined {
            var dblob = create_grid_serialization_data(dg);
            if dblob[$ "terrain_buffer"] != undefined {
                buffer_delete(dblob.terrain_buffer);
                dblob.terrain_buffer = undefined;
            }
            dyn_data = {
                object_list: dblob.object_list,
                inventories: dblob.inventories,
                size_x:      dblob.size_x,
                size_y:      dblob.size_y,
                location_id: dblob.location_id,
                dyn_index:   dblob.dyn_index,
            };
        }
    }

    mp_emit_event({ k: "bspawn", obj: bobj, invs: inv_list.to_array(), dyn: dyn_data });
}

// Whole-inventory signature, used by MpProgress for seals and turn-in boxes.
function mp_inventory_sig(inv) {
    return json_stringify(inv.serialize());
}

// One signature per slot so a chest edit travels as the touched slots only
// and two players changing different slots both survive.
function mp_inventory_sigs(inv) {
    return mp_slot_sigs(inv.serialize());
}

function mp_slot_sigs(arr) {
    var out = array_create(array_length(arr), "");
    for (var i = 0; i < array_length(arr); i++) { out[i] = json_stringify(arr[i]); }
    return out;
}

// Watched like a crop: crops and berry/forage bushes (their harvest only sets day_count to 0, nothing else marks it).
function mp_is_crop_like(_oid) {
    var _c = object_id_to_object_category(_oid);
    return _c == ObjectCategory.Crop || _c == ObjectCategory.Bush;
}

function mp_crop_sig(node) {
    return string(node[$ "stage"]) + "|" + string(node[$ "day_count"]) + "|"
         + string(node[$ "regrow_cycle"]) + "|" + string(node[$ "managed_timer"]) + "|"
         + string(node[$ "ctx"]);
}

// The fields of the animal poll under the animal's own names, so mp_animal_sig reads a snapshot like an animal.
function mp_animal_snap(an) {
    return { has_been_pat: an.has_been_pat, has_eaten: an.has_eaten, has_been_outside: an.has_been_outside,
             heart_points: an.heart_points, production_days: an[$ "production_days"], home: an.is_home() };
}

function mp_animal_sig(an) {
    return string(an.has_been_pat) + "|" + string(an.has_eaten)
         + "|" + string(an.has_been_outside) + "|" + string(an.heart_points)
         + "|" + string(an[$ "production_days"]);
}

#macro MP_ANIMAL_PLAYBACK_MS 240 // joiner: play the host's animals this far behind; a list may arrive up to this less the 100 ms spacing late (net jitter) before one stands still
#macro MP_ANIMAL_DROP_MS 3000 // joiner: wait this long for the host to take over a put-down animal's spot
#macro MP_ANIMAL_CLAIM_GRACE_MS 3000 // host: a claim needs her state to show the animal in her arms after this long
#macro MP_ANIMAL_DROP_PX 12 // ... and call it taken over when his list is this close to it

// Livestock outdoors: the host's animals walk on both screens. out.json "anp": { t: host clock of the list, p: [{ idx, bx, by, x, y, a, c }] },
// new only when an animal moved or changed pose (MP_NPC_PROBE_MS apart at most). The joiner stamps each list on arrival and plays it back
// every frame a little late, like the villagers (mp_npc_sample_play, MpNpc.gml); her own animal AI pauses meanwhile.
function mp_animal_pose_valid(_p) {
    return is_struct(_p) && mt_is_number(_p[$ "idx"]) && floor(_p.idx) == _p.idx && _p.idx >= 0 && _p.idx <= 2147483647
        && mt_is_number(_p[$ "bx"]) && floor(_p.bx) == _p.bx && mt_is_number(_p[$ "by"]) && floor(_p.by) == _p.by
        && mt_is_number(_p[$ "x"]) && abs(_p.x) < 1000000 && mt_is_number(_p[$ "y"]) && abs(_p.y) < 1000000
        && is_string(_p[$ "a"]) && string_length(_p.a) <= 32
        && (_p[$ "tx"] == undefined || (mt_is_number(_p[$ "tx"]) && floor(_p.tx) == _p.tx && mt_is_number(_p[$ "ty"]) && floor(_p.ty) == _p.ty
            && mt_is_number(_p[$ "ti"]) && _p.ti >= 0 && _p.ti < 1000))
        && array_contains([Cardinal.North, Cardinal.South, Cardinal.East, Cardinal.West], _p[$ "c"]);
}

// Host, on the farm outdoors with the partner there too: the list of animals outside, the same struct as long as nothing changed.
function mp_animal_pose_out() {
    var _rt = __mt_runtime();
    var _p = global.mp_partner;
    if (!mp_is_host() || mp_local_only() || CURRENT_LOCATION_ID != LocationId.Farm || CURRENT_DYN_INDEX != undefined
        || GRIDS == undefined || GRIDS[LocationId.Farm] == undefined
        || !is_struct(_p) || _p[$ "location_id"] != LocationId.Farm || (_p[$ "di"] ?? -1) != -1) {
        _rt.animal_pose_at = undefined;
        _rt.animal_pose_sig = undefined;
        _rt.animal_pose_out = undefined;
        mp_animal_claim_release();
        return undefined;
    }
    var _now = current_time();
    if (_rt[$ "animal_pose_at"] != undefined && _now >= _rt.animal_pose_at && _now - _rt.animal_pose_at < MP_NPC_PROBE_MS) { return _rt.animal_pose_out; }
    _rt.animal_pose_at = _now;
    var _list = [];
    var _buildings = get_buildings();
    for (var _bi = 0; _bi < _buildings.count(); _bi++) {
        var _b = _buildings.get(_bi);
        if (_b == undefined || _b[$ "stable"] == undefined) { continue; }
        var _stalls = _b.stable.stalls;
        for (var _si = 0; _si < _stalls.count(); _si++) {
            var _an = _stalls.get(_si);
            if (_an == undefined || _an.is_home() || _an.instance == undefined || !instance_exists(_an.instance)
                || global.mp_animal_claim[$ string(_b.top_left_x) + ":" + string(_b.top_left_y) + ":" + string(_an.idx)] != undefined) { continue; }
            var _pose = {
                idx: _an.idx, bx: _b.top_left_x, by: _b.top_left_y,
                x: round(_an.instance.x * 4) / 4, y: round(_an.instance.y * 4) / 4, a: _an.animation, c: _an.cardinality,
            };
            var _toy = (_an.instance.fsm.current_state_id() == AnimalState.UsingToy) ? _an.instance.fsm.current_state()[$ "toy"] : undefined;
            if (_toy != undefined && instance_exists(_toy.renderer)) { // on a toy: which one and its frame, so the joiner's toy swings with it
                _pose.tx = _toy.top_left_x; _pose.ty = _toy.top_left_y; _pose.ti = floor(_toy.renderer.image_index);
            }
            array_push(_list, _pose);
        }
    }
    var _sig = json_stringify(_list);
    if (_sig != _rt[$ "animal_pose_sig"]) {
        _rt.animal_pose_sig = _sig;
        _rt.animal_pose_out = { t: _now, p: _list };
    }
    return _rt.animal_pose_out;
}

// The animal idx of the stable whose top left is (_bx, _by), or undefined.
function mp_animal_find(_bx, _by, _idx) {
    var _buildings = get_buildings();
    for (var _bi = 0; _bi < _buildings.count(); _bi++) {
        var _b = _buildings.get(_bi);
        if (_b == undefined || _b[$ "stable"] == undefined || _b.top_left_x != _bx || _b.top_left_y != _by) { continue; }
        var _stalls = _b.stable.stalls;
        for (var _si = 0; _si < _stalls.count(); _si++) {
            var _c = _stalls.get(_si);
            if (_c != undefined && _c.idx == _idx) { return _c; }
        }
    }
    return undefined;
}

function mp_animal_pose_local_ai(_state) {
    return array_contains([AnimalState.Idle, AnimalState.Wander, AnimalState.Pathfinding, AnimalState.Eat, AnimalState.MoveDirected], _state);
}

function mp_animal_pose_local_action(_state) {
    return array_contains([AnimalState.Animate, AnimalState.Held, AnimalState.UsingToy], _state);
}

// The FSM step while the host leads: her own walking, grazing and idling wait, a local reaction (petting, held, toy) runs.
function mp_animal_pose_remote_step() {
    if (mp_animal_pose_local_ai(self.current_state_id())) { return; }
    method(self, self.__mp_animal_pose_original_step)(); // bound to this machine, not where the static was read from
}

function mp_animal_pose_lock(_fsm) {
    if (!is_struct(_fsm) || _fsm[$ "__mp_animal_pose_original_step"] != undefined) { return; }
    mp_still_fsm_free(_fsm); // the step kept here is the machine's own, not the one of a pause (MpPause.gml)
    _fsm.__mp_animal_pose_original_step = _fsm.step;
    _fsm.step = method(_fsm, mp_animal_pose_remote_step);
}

function mp_animal_pose_unlock(_fsm) {
    if (!is_struct(_fsm) || _fsm[$ "__mp_animal_pose_original_step"] == undefined) { return; }
    struct_remove(_fsm, "step"); // the machine's own static step again (StateMachine.gml), not a copy of it
    struct_remove(_fsm, "__mp_animal_pose_original_step");
}

function mp_animal_pose_drop(_key) {
    var _track = global.mp_animal_pose_recv[$ _key];
    if (is_struct(_track)) {
        mp_animal_pose_unlock(_track[$ "fsm"]);
        if (_track[$ "inst"] != undefined && instance_exists(_track.inst)) { mp_still_sprite(_track.inst, false); } // stood for a pause (mp_still_legs)
    }
    struct_remove(global.mp_animal_pose_recv, _key);
}

// Every animal walks on its own again (partner gone, she or he left the farm).
function mp_animal_pose_release() {
    var _keys = struct_get_names(global.mp_animal_pose_recv);
    for (var _i = 0; _i < array_length(_keys); _i++) { mp_animal_pose_drop(_keys[_i]); }
    global.mp_animal_pose_t = undefined;
    global.mp_animal_pose_off = undefined;
    global.mp_animal_pose_lt = undefined;
    global.mp_animal_held = {};
    global.mp_animal_dropped = {};
    mp_animal_toys_show({});
}

// Joiner, each sync tick: a new list of the host becomes one sample per animal; animals it no longer lists walk on their own.
function mp_animal_pose_read(_s) {
    if (mt_role() != "join" || mp_local_only() || !is_struct(_s) || _s[$ "whost"] != true
        || _s[$ "location_id"] != LocationId.Farm || (_s[$ "di"] ?? -1) != -1
        || CURRENT_LOCATION_ID != LocationId.Farm || CURRENT_DYN_INDEX != undefined || global.mp_world_adopted != true || GRIDS == undefined
        || GRIDS[LocationId.Farm] == undefined || !is_struct(_s[$ "anp"]) || !mt_is_number(_s.anp[$ "t"]) || !is_array(_s.anp[$ "p"])) {
        mp_animal_pose_release();
        return;
    }
    if (_s.anp.t == global.mp_animal_pose_t) { return; }
    global.mp_animal_pose_t = _s.anp.t;
    var _retry = false; // an animal she cannot follow yet (in her arms, instance not there): take the same list again next tick
    var _now = current_time();
    if (_s.anp.t != global.mp_animal_pose_lt) { // the host's own clock places a list on the timeline: net jitter then only moves its arrival, not its time
        var _gap = _now - _s.anp.t;
        global.mp_animal_pose_off = (global.mp_animal_pose_off == undefined) ? _gap : global.mp_animal_pose_off + clamp(_gap - global.mp_animal_pose_off, -8, 2);
        global.mp_animal_pose_lt = _s.anp.t;
        global.mp_animal_pose_st = _s.anp.t + global.mp_animal_pose_off;
    }
    var _seen = {};
    for (var _pi = 0; _pi < array_length(_s.anp.p); _pi++) {
        var _p = _s.anp.p[_pi];
        if (!mp_animal_pose_valid(_p)) { continue; }
        var _key = string(_p.bx) + ":" + string(_p.by) + ":" + string(_p.idx);
        var _an = mp_animal_find(_p.bx, _p.by, _p.idx);
        if (_an == undefined || !_an.prototype.animations.contains_key(_p.a)) { continue; }
        // sent home here, he has not heard it yet: held on his walk it would never reach the door and our bell would never end (obj_farm_bell.gml:256)
        if (_an.is_home()) { _retry = true; continue; }
        if (_an.instance == undefined || !instance_exists(_an.instance)
            || ARI.held_animal_id == _an.idx || _an.instance.fsm.current_state_id() == AnimalState.Held) {
            if (_an.instance != undefined && instance_exists(_an.instance)) { mp_animal_note_held(_key, _p.bx, _p.by, _an); }
            _retry = true;
            continue;
        }
        _seen[$ _key] = true;
        var _drop = global.mp_animal_dropped[$ _key];
        if (is_struct(_drop)) { // put down by her: stay there until his list shows the spot, then follow it again
            if (_now > _drop.until || point_distance(_p.x, _p.y, _drop.x, _drop.y) < MP_ANIMAL_DROP_PX) { struct_remove(global.mp_animal_dropped, _key); }
            else { _p.x = _drop.x; _p.y = _drop.y; }
        }
        var _track = global.mp_animal_pose_recv[$ _key];
        if (!is_struct(_track) || _track.inst != _an.instance) {
            mp_animal_pose_drop(_key);
            // Her own walk stops here: a square it had reserved would block the others' walks once it stands elsewhere (PathfindingMeddler.gml).
            _an.instance.pathfinding_agent.clear_all_reservations();
            // Her own meal too, his animal has one: left in it, hers would eat a second plant when she leaves the farm (Game.gml:948, mp_grid_grazed).
            if (_an.instance[$ "wants_to_eat"] != undefined || _an.instance.fsm.check_state_inclusive(AnimalState.Eat)) {
                _an.eat_data = undefined;
                _an.instance.fsm.change_state(AnimalState.Idle);
            }
            _track = { an: _an, inst: _an.instance, fsm: _an.instance.fsm, samples: [], bx: _p.bx, by: _p.by };
            global.mp_animal_pose_recv[$ _key] = _track;
        }
        mp_npc_sample_add(_track.samples, { t: global.mp_animal_pose_st, x: _p.x, y: _p.y, c: _p.c, an: _p.a, tx: _p[$ "tx"], ty: _p[$ "ty"], ti: _p[$ "ti"] });
    }
    var _keys = struct_get_names(global.mp_animal_pose_recv);
    for (var _ki = 0; _ki < array_length(_keys); _ki++) {
        if (_seen[$ _keys[_ki]] == undefined) { mp_animal_pose_drop(_keys[_ki]); }
    }
    if (_retry) { global.mp_animal_pose_t = undefined; }
}

function mp_animal_note_held(_key, _bx, _by, _an) {
    if (global.mp_animal_held[$ _key] == undefined) { mp_emit_event({ k: "ahold", btlx: _bx, btly: _by, idx: _an.idx, ce: mt_cl_tok() }); } // the host decides who has it
    global.mp_animal_held[$ _key] = { bx: _bx, by: _by, an: _an };
    struct_remove(global.mp_animal_dropped, _key);
}

// Joiner, every frame: an animal that left her arms goes to the host as "adrop" with its spot, and stays there until his list agrees.
function mp_animal_drop_frame() {
    var _keys = struct_get_names(global.mp_animal_held);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _h = global.mp_animal_held[$ _keys[_i]];
        var _inst = _h.an.instance;
        if (_inst == undefined || !instance_exists(_inst)) { struct_remove(global.mp_animal_held, _keys[_i]); continue; }
        if (ARI.held_animal_id == _h.an.idx || _inst.fsm.current_state_id() == AnimalState.Held) { continue; }
        struct_remove(global.mp_animal_held, _keys[_i]);
        global.mp_animal_dropped[$ _keys[_i]] = { x: _inst.x, y: _inst.y, until: current_time() + MP_ANIMAL_DROP_MS };
        mp_emit_event({ k: "adrop", btlx: _h.bx, btly: _h.by, idx: _h.an.idx, x: round(_inst.x * 4) / 4, y: round(_inst.y * 4) / 4, c: _h.an.cardinality });
    }
}

// Host: the partner put an animal down at (x, y); it stands there on his screen too, and walks on from there.
function mp_apply_animal_drop(_ev) {
    if (mp_is_host() && mp_animal_ev_ok(_ev)) {
        mp_animal_claim_drop(string(_ev.btlx) + ":" + string(_ev.btly) + ":" + string(_ev.idx), true); // she put it down: his copy is back (at its old spot if the put-down below is refused)
    }
    if (!mp_is_host() || mp_local_only() || CURRENT_LOCATION_ID != LocationId.Farm || CURRENT_DYN_INDEX != undefined
        || !mp_animal_pose_valid({ idx: _ev[$ "idx"], bx: _ev[$ "btlx"], by: _ev[$ "btly"], x: _ev[$ "x"], y: _ev[$ "y"], a: "x", c: _ev[$ "c"] })) { return; }
    if (_ev[$ "loc"] != LocationId.Farm || _ev[$ "di"] != undefined || !mp_npc_spot_ok(_ev.x, _ev.y)) { return; } // her put-down was on the farm, on a walkable spot
    var _an = mp_animal_find(_ev.btlx, _ev.btly, _ev.idx);
    if (_an == undefined || _an.is_home() || _an.instance == undefined || !instance_exists(_an.instance)) { return; }
    var _inst = _an.instance;
    if (ARI.held_animal_id == _an.idx || _inst.fsm.current_state_id() == AnimalState.Held) { return; } // he picked it up meanwhile: his
    _inst.x = _ev.x;
    _inst.y = _ev.y;
    _inst.move.x = 0;
    _inst.move.y = 0;
    _inst.pathfinding_agent.clear_all_reservations();
    _an.set_cardinality(_ev.c);
    if (mp_animal_pose_local_ai(_inst.fsm.current_state_id()) || _inst.fsm.current_state_id() == AnimalState.UsingToy) { _inst.fsm.change_state(AnimalState.Wander); } // its old walk led away from the old spot
    _inst.update_bark_offset();
}

// An animal event (ahold, ahans, adrop) names its animal by stable corner and idx.
function mp_animal_ev_ok(_ev) {
    return mp_animal_pose_valid({ idx: _ev[$ "idx"], bx: _ev[$ "btlx"], by: _ev[$ "btly"], x: 0, y: 0, a: "x", c: Cardinal.South });
}

// Host: she picked up one of his animals outside (event "ahold"). His if he holds it himself, else hers: his copy waits off screen
// (like the game parks an animal when its holder is gone, obj_player_animal.gml) and leaves his list until her "adrop". An ask again gets the same yes.
function mp_apply_animal_hold(_ev) {
    if (!mp_is_host() || mp_local_only() || CURRENT_LOCATION_ID != LocationId.Farm || CURRENT_DYN_INDEX != undefined
        || !mp_animal_ev_ok(_ev)) { return; }
    var _an = mp_animal_find(_ev.btlx, _ev.btly, _ev.idx);
    if (_an == undefined || _an.is_home() || _an.instance == undefined || !instance_exists(_an.instance)) { return; }
    var _key = string(_ev.btlx) + ":" + string(_ev.btly) + ":" + string(_ev.idx);
    var _ok = global.mp_animal_claim[$ _key] != undefined || !(ARI.held_animal_id == _an.idx || _an.instance.fsm.current_state_id() == AnimalState.Held);
    if (_ok && global.mp_animal_claim[$ _key] == undefined) {
        _an.instance.pathfinding_agent.clear_all_reservations();
        if (_an.instance.fsm.current_state_id() == AnimalState.UsingToy) { _an.instance.fsm.change_state(AnimalState.Wander); } // frees the toy
        global.mp_animal_claim[$ _key] = { bx: _ev.btlx, by: _ev.btly, idx: _ev.idx, x: _an.instance.x, y: _an.instance.y, t: current_time() };
    }
    if (_ok) { global.mp_animal_claim[$ _key].ce = _ev[$ "ce"]; } // her newest ask: a "no" later goes to that one (MpClaims.gml)
    mp_emit_event({ k: "ahans", btlx: _ev.btlx, btly: _ev.btly, idx: _ev.idx, ok: _ok, ce: _ev[$ "ce"] });
}

// Joiner: the host's "no" (he holds it): hers goes back to walking and is not reported as put down. A yes needs nothing. A "no" to an
// ask of an earlier claim epoch is no answer to her (MpClaims.gml): she asked again since.
function mp_apply_animal_hold_answer(_ev) {
    if (mp_is_host() || typeof(_ev[$ "ok"]) != "bool" || _ev.ok || !mp_animal_ev_ok(_ev) || !mt_cl_answer_ok(_ev, mt_cl_tok())) { return; }
    struct_remove(global.mp_animal_held, string(_ev.btlx) + ":" + string(_ev.btly) + ":" + string(_ev.idx));
    var _an = mp_animal_find(_ev.btlx, _ev.btly, _ev.idx);
    if (_an == undefined || _an.instance == undefined || !instance_exists(_an.instance) || ARI.held_animal_id != _an.idx) { return; }
    _an.instance.fsm.change_state(AnimalState.Wander); // what the game's put_down does (obj_player_animal.gml)
    ARI.held_animal_id = undefined;
    if (instance_exists(obj_ari)) { obj_ari.par.held_animal_render_callback = undefined; }
}

// An animal in her arms is about to lose its instance (world copy, new day, sold, to daycare): its draw callback on the player would
// call an expired instance and end the game ("expired instance", lab 12.12.2026). Let go of it first.
function mp_animal_hold_clear() {
    if (ARI.held_animal_id == undefined || ARI.held_animal_id == PET_ID) { return; } // the pet's instance is not destroyed by these
    ARI.held_animal_id = undefined;
    if (instance_exists(obj_ari)) { obj_ari.par.held_animal_render_callback = undefined; }
}

// Host: his copy of an animal she holds comes back (where it stood, unless her put-down places it), his walk runs again.
function mp_animal_claim_drop(_key, _restore) {
    var _c = global.mp_animal_claim[$ _key];
    if (!is_struct(_c)) { return; }
    struct_remove(global.mp_animal_claim, _key);
    var _an = mp_animal_find(_c.bx, _c.by, _c.idx);
    if (_an == undefined || _an.instance == undefined || !instance_exists(_an.instance)) { return; }
    mp_animal_pose_unlock(_an.instance.fsm);
    if (_restore) { _an.instance.x = _c.x; _an.instance.y = _c.y; }
}

function mp_animal_claim_release() {
    var _keys = struct_get_names(global.mp_animal_claim);
    for (var _i = 0; _i < array_length(_keys); _i++) { mp_animal_claim_drop(_keys[_i], true); }
}

// Host, every frame: the claimed animals stand parked and still. If he got one in his arms in the same moment, it is his and she is told no.
function mp_animal_claim_frame() {
    var _keys = struct_get_names(global.mp_animal_claim);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _c = global.mp_animal_claim[$ _keys[_i]];
        var _an = mp_animal_find(_c.bx, _c.by, _c.idx);
        if (_an == undefined || _an.instance == undefined || !instance_exists(_an.instance)) { struct_remove(global.mp_animal_claim, _keys[_i]); continue; }
        if (ARI.held_animal_id == _an.idx || _an.instance.fsm.current_state_id() == AnimalState.Held) {
            mp_animal_claim_drop(_keys[_i], false);
            mp_emit_event({ k: "ahans", btlx: _c.bx, btly: _c.by, idx: _c.idx, ok: false, ce: _c[$ "ce"] });
            continue;
        }
        if (current_time() - _c.t > MP_ANIMAL_CLAIM_GRACE_MS && (!is_struct(global.mp_partner) || global.mp_partner[$ "ah"] != _c.idx)) {
            mp_animal_claim_drop(_keys[_i], true); // it left her arms without a put-down (world copy, sleep, menu): his again
            continue;
        }
        mp_animal_pose_lock(_an.instance.fsm);
        _an.instance.x = -room_width();
        _an.instance.y = -room_height();
        _an.instance.move.x = 0;
        _an.instance.move.y = 0;
    }
}

// Joiner, every frame (MpBoot.gml): each followed animal onto the host's walk, MP_ANIMAL_PLAYBACK_MS behind the host's clock.
function mp_animal_pose_frame() {
    mp_animal_drop_frame();
    mp_animal_claim_frame();
    var _keys = struct_get_names(global.mp_animal_pose_recv);
    if (array_length(_keys) == 0) { mp_animal_toys_show({}); return; }
    if (non_cutscene_pause()) { // a menu of hers: they stand like everything on her screen, and go over the gap after it
        for (var _i = 0; _i < array_length(_keys); _i++) { global.mp_animal_pose_recv[$ _keys[_i]].mt_gl = true; }
        var _tk = struct_get_names(global.mp_animal_toys);
        for (var _i = 0; _i < array_length(_tk); _i++) { var _tn = global.mp_animal_toys[$ _tk[_i]]; if (_tn[$ "renderer"] != undefined && instance_exists(_tn.renderer)) { _tn.renderer.image_speed = 0; } }
        return;
    }
    var _toys = {};
    var _play = current_time() - MP_ANIMAL_PLAYBACK_MS;
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _track = global.mp_animal_pose_recv[$ _keys[_i]];
        var _state = instance_exists(_track.inst) ? _track.inst.fsm.current_state_id() : AnimalState.Held;
        if (_state == AnimalState.Held || ARI.held_animal_id == _track.an.idx) { // gone, or in her arms: hers until the host's list takes it again
            if (instance_exists(_track.inst)) { mp_animal_note_held(_keys[_i], _track.bx, _track.by, _track.an); }
            mp_animal_pose_drop(_keys[_i]);
            global.mp_animal_pose_t = undefined;
            continue;
        }
        // Toys are placed per screen at room start (Game.gml spawn_animal_toys): off hers, the host's walk shows where it plays.
        if (_state == AnimalState.UsingToy) { _track.inst.fsm.change_state(AnimalState.Wander); }
        mp_animal_pose_lock(_track.fsm);
        var _pose = mp_npc_sample_play(_track.samples, _play);
        var _to = mp_still_glide(_track, _track.inst.x, _track.inst.y, _pose.x, _pose.y);
        _track.still = mp_still_legs(_track[$ "still"] == true, _to[0] != _track.inst.x || _to[1] != _track.inst.y, mp_pause_still());
        mp_still_sprite(_track.inst, _track.still);
        _track.inst.x = _to[0];
        _track.inst.y = _to[1];
        _track.inst.move.x = 0;
        _track.inst.move.y = 0;
        if (!mp_animal_pose_local_action(_state)) {
            if (_pose.an != _track.an.animation) { _track.inst.set_sprites(_pose.an); }
            if (_pose.c != _track.an.cardinality) { _track.an.set_cardinality(_pose.c); }
        }
        _track.inst.update_bark_offset();
        if (_pose[$ "tx"] != undefined) { _toys[$ string(_pose.tx) + ":" + string(_pose.ty)] = { tx: _pose.tx, ty: _pose.ty, ti: _pose.ti }; }
    }
    mp_animal_toys_show(_toys);
}

// Joiner: the toys the host's animals play on swing on her screen too, on the host's frame; the ones no animal plays on any more rest again.
// Toys are only set when she is not already playing on one herself (her own animal on it was sent to Wander above).
function mp_animal_toys_show(_now) {
    var _keys = struct_get_names(_now);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _t = _now[$ _keys[_i]];
        var _ni = GRID.try_node_index_for_cell(_t.tx, _t.ty);
        var _node = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
        if (_node == undefined || _node[$ "prototype"] == undefined || _node.prototype[$ "animal_toy"] == undefined || _node[$ "renderer"] == undefined || !instance_exists(_node.renderer)) { continue; }
        global.mp_animal_toys[$ _keys[_i]] = _node;
        // Every frame: a stop of her own animal on it (its UsingToy state ends one tick after the change to Wander) would put it to rest.
        _node.animal_count = max(_node.animal_count, 1);
        // The toy swings on its own clock (obj_pet.gml:803), put right only when it drifted: the list's frame steps 10 times a second (AP-59)
        var _r = _node.renderer;
        var _swap = _r.sprite_index != _node.prototype.animal_toy.active_animation;
        if (_swap) { _r.set_sprite(_node.prototype.animal_toy.active_animation); }
        _r.image_speed = mp_pause_still() ? 0 : 1;
        var _fr = mp_pet_frame(_r.image_index, sprite_get_number(_r.sprite_index), _t.ti, _t.ti, 0);
        if (_swap || _fr.set != undefined) { _r.image_index = _t.ti; }
    }
    var _old = struct_get_names(global.mp_animal_toys);
    for (var _j = 0; _j < array_length(_old); _j++) {
        if (_now[$ _old[_j]] != undefined) { continue; }
        var _n = global.mp_animal_toys[$ _old[_j]];
        struct_remove(global.mp_animal_toys, _old[_j]);
        if (_n[$ "renderer"] == undefined || !instance_exists(_n.renderer)) { continue; }
        _n.animal_count = 0;
        _n.renderer.image_speed = 1;
        _n.renderer.set_sprite(_n.prototype.cardinal_data[_n.cardinal_index].sprite);
    }
}

// The essence machine on a base's child grid (ocarina statue on ocarina_sprite_statue_base, 2x2 cells), else undefined.
function mp_ess_child(_base) {
    var _cg = (_base == undefined) ? undefined : _base[$ "child_grid"];
    if _cg == undefined { return undefined; }
    for (var _i = 0; _i < array_length(_cg.node_parent); _i++) {
        var _c = _cg.node_parent[_i];
        if _c != undefined && _c.prototype[$ "essence_machine"] != undefined { return _c; }
    }
    return undefined;
}

// Supply of the machine at (tx, ty) against the last one seen there; an empty base counts as 0 so a statue put on it later starts known.
function mp_ess_check(_tx, _ty, _node, _sub) {
    var _key = string(_tx) + ":" + string(_ty);
    var _es = (_node == undefined) ? 0 : _node.essence_supply;
    var _prev = global.mp_ess_prev[$ _key];
    global.mp_ess_prev[$ _key] = _es;
    if _node != undefined && _prev != undefined && _prev != _es {
        mp_emit_event({ k: "estate", tx: _tx, ty: _ty, oid: _node.object_id, es: _es, sub: _sub });
    }
}

// A lamp, fireplace, window or anything else the game switches by interaction_turn_on (Interact.gml:569): is_on against the last look.
function mp_lon_check(_e) {
    var _key = string(_e.tlx) + ":" + string(_e.tly);
    var _on = _e.node[$ "is_on"] == true;
    var _prev = global.mp_lon_prev[$ _key];
    global.mp_lon_prev[$ _key] = _on;
    if _prev != undefined && _prev != _on { mp_emit_event({ k: "lon", tx: _e.tlx, ty: _e.tly, oid: _e.oid, on: _on }); }
}

#macro MP_SLOT_COUNT_MAX 9999 // a stack in a chest; the game stacks far lower

// A slot the partner sends: empty, or a known item with a whole count in range. An unknown id would be written into the chest and the save.
function mp_cslot_ok(_sl) {
    if !is_struct(_sl) { return false; }
    var _c = _sl[$ "count"];
    if !is_real(_c) || floor(_c) != _c || _c < 0 || _c > MP_SLOT_COUNT_MAX { return false; }
    var _it = _sl[$ "item"];
    if _it == undefined || typeof(_it) == "ptr" { return true; } // empty slot (undefined or null)
    if !is_struct(_it) { return false; }
    return is_string(_it[$ "item_id"]) && try_string_to_item_id(_it.item_id) != undefined;
}

// The chest of a cslot event in _grid, else undefined.
function mp_cslot_node(_grid, _ev) {
    var _ni = _grid.try_node_index_for_cell(_ev.tx, _ev.ty);
    var _b = (_ni == undefined) ? undefined : _grid.node_parent[_ni];
    if _b == undefined || _b.object_id != _ev[$ "oid"] { return undefined; }
    return (_ev[$ "sub"] == true) ? mp_feeder_child(_b) : _b; // the auto feeder or a chest on a table: tx/ty/oid name its base
}

// The same from the event alone, in whatever place it names.
function mp_cslot_home(_ev) {
    var _l = _ev[$ "loc"], _di = _ev[$ "di"];
    if !is_real(_l) || _l < 0 || _l >= array_length(GRIDS) || !is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) { return undefined; }
    var _g = (_di == undefined) ? GRIDS[_l] : DYNAMIC_GRIDS.try_get(_di);
    return (_g == undefined || _g.location_id != _l) ? undefined : mp_cslot_node(_g, _ev);
}

// A slot of the partner's chest (or auto feeder, sub). Returns false: nothing here needs the room rebuilt.
function mp_apply_cslot(grid, ev, is_current) {
    if ev[$ "sl"] == undefined { return false; }
    if !is_real(ev[$ "si"]) || !is_real(ev[$ "tx"]) || !is_real(ev[$ "ty"]) || !mp_cslot_ok(ev.sl) { mp_probe("cslot_bad"); return false; }
    var node = mp_cslot_node(grid, ev);
    if node == undefined || node[$ "inventory"] == undefined { return false; }
    try {
        // His craft pays from a chest we have open: our emptied slot goes out before his becomes the baseline, else both takes count as one (3 of 10 wood twice).
        // Here, not in mp_grid_flush: that one rests when the scan already ran this frame.
        if is_current && mp_chest_on_cursor() { mp_chest_scan(ev.tx, ev.ty, ev.oid, node, ev[$ "sub"] == true, true); }
        var arr = node.inventory.serialize();
        if ev.si < 0 || ev.si >= array_length(arr) { return false; }
        var _before = json_stringify(arr[ev.si]);
        arr[ev.si] = mp_chest_slot_race(arr[ev.si], ev, global.mp_ev_replay); // any room: her replayed or a racing change counts with ours (MpItems.gml)
        node.inventory.deserialize(arr);
        var sl = node.inventory.slot(ev.si);
        if sl.item == undefined { sl.count = 0; }
        sl.updates += 1; // deserialize leaves it: an open chest menu redraws a slot only when its counter moves (InventorySubscriber)

        // No echo, only for this slot: a local change of another slot not scanned yet must still go out (AP-24 chaos run).
        var _sig = json_stringify(node.inventory.serialize()[ev.si]);
        var _pv = global.mp_chest_prev[$ (string(ev.tx) + ":" + string(ev.ty))];
        if is_current && is_array(_pv) && ev.si < array_length(_pv) {
            // a change of ours not scanned yet stays a change: the baseline takes only the partner's part
            _pv[ev.si] = (_pv[ev.si] == _before || !is_string(ev[$ "fr"])) ? _sig : json_stringify(mp_slot_add_delta(json_parse(_pv[ev.si]), json_parse(ev.fr), ev.sl));
        }
        for (var ri = 0; ri < array_length(global.mp_store_ref); ri++) { // mp_scan_storage
            var _ss = global.mp_store_sig[ri];
            if global.mp_store_ref[ri] == node && is_array(_ss) && ev.si < array_length(_ss) { _ss[ev.si] = _sig; break; }
        }
    } catch (e) {
        show_debug_message("[MT] cslot failed: " + string(e));
    }
    return false;
}

// The partner switched one. The host has the last word: after each switch of the joiner it sends the state it now has, which
// reaches her after anything it sent before, so two switches at once end the same on both screens. is_on is saved with the node, so a world copy and a restart keep it.
function mp_apply_lon(grid, ev, is_current) {
    var _ni = grid.try_node_index_for_cell(ev.tx, ev.ty);
    var _n = (_ni == undefined) ? undefined : grid.node_parent[_ni];
    if _n == undefined || _n.object_id != ev.oid || _n.prototype[$ "interaction_turn_on"] == undefined || typeof(ev[$ "on"]) != "bool" { return false; }
    if is_current { global.mp_lon_prev[$ string(ev.tx) + ":" + string(ev.ty)] = ev.on; }
    if mp_is_host() { mp_emit_event({ k: "lon", tx: ev.tx, ty: ev.ty, oid: ev.oid, on: ev.on, loc: ev.loc, di: ev[$ "di"] }); }
    if (_n[$ "is_on"] == true) == ev.on { return false; }
    _n.is_on = ev.on;
    if !is_current || _n[$ "renderer"] == undefined || !instance_exists(_n.renderer) { return false; }
    var _snd = ev.on ? _n.prototype.interaction_turn_on.turn_on_sound : _n.prototype.interaction_turn_on.turn_off_sound;
    if _snd != undefined { TANGO.play(_snd, _n.renderer.x, _n.renderer.y); }
    instance_destroy(_n.renderer); // the renderer is set up from is_on: sprite, light, fire sound (Furniture.gml:1074); destroy frees the old ones
    grid.initialize_node_renderer(_n);
    return false;
}

function mp_node_state_baseline_from(nodes) {
    global.mp_chest_prev = {};
    global.mp_crop_prev  = {};
    global.mp_ess_prev   = {};
    global.mp_lon_prev   = {};
    var keys = struct_get_names(nodes);
    for (var i = 0; i < array_length(keys); i++) {
        var c = nodes[$ keys[i]];
        var p = c[$ "node"];
        if p == undefined { continue; }
        if p[$ "inventory"] != undefined {
            global.mp_chest_prev[$ (string(c.tlx) + ":" + string(c.tly))] = mp_inventory_sigs(p.inventory);
        }
        if mp_is_crop_like(p.object_id) {
            global.mp_crop_prev[$ (string(c.tlx) + ":" + string(c.tly))] = mp_crop_sig(p);
        }
        if p.prototype[$ "interaction_turn_on"] != undefined { global.mp_lon_prev[$ (string(c.tlx) + ":" + string(c.tly))] = p[$ "is_on"] == true; }
        if p.prototype[$ "essence_machine"] != undefined {
            global.mp_ess_prev[$ (string(c.tlx) + ":" + string(c.tly))] = p.essence_supply;
        } else if p[$ "child_grid"] != undefined {
            var _ec = mp_ess_child(p);
            global.mp_ess_prev[$ (string(c.tlx) + ":" + string(c.tly))] = (_ec == undefined) ? 0 : _ec.essence_supply;
        }
    }
}

function mp_scan_animals() {
    if !instance_exists(obj_ari) { return; }
    if GRIDS == undefined { return; }
    if GRIDS[LocationId.Farm] == undefined { return; }

    var _due = struct_get_names(global.mp_bell_due);
    for (var _d = 0; _d < array_length(_due); _d++) { mp_apply_bell(global.mp_bell_due[$ _due[_d]]); }
    // The ring itself is sent, not the change it made here: with our animals home already it still brings in the ones the partner has outside.
    var _rung = {};
    with obj_farm_bell {
        if (self[$ "node"] == undefined || self.chain == undefined || self[$ "__mt_chain"] == self.chain) { continue; }
        self.__mt_chain = self.chain;
        _rung[$ string(self.node.top_left_x) + ":" + string(self.node.top_left_y)] = true;
    }

    var buildings = get_buildings();
    for (var bi = 0; bi < buildings.count(); bi++) {
        var b = buildings.get(bi);
        if b == undefined { continue; }
        if b[$ "stable"] == undefined { continue; }
        var bkey   = string(b.top_left_x) + ":" + string(b.top_left_y);
        var stalls = b.stable.stalls;
        var b_out  = false;
        var b_n    = 0; // the animals a bell of ours sends: not the one in our arms (obj_farm_bell.gml:148)
        for (var si = 0; si < stalls.count(); si++) {
            var an = stalls.get(si);
            if an == undefined { continue; }
            var _home = an.is_home();
            if ARI.held_animal_id != an.idx { b_n++; if !_home { b_out = true; } }
            var key = bkey + ":" + string(an.idx);
            var prev = global.mp_animal_prev[$ key];
            var _moved = prev != undefined && prev.home != _home;
            if prev == undefined {
                global.mp_animal_prev[$ key] = mp_animal_snap(an);
            } else if mp_animal_sig(prev) != mp_animal_sig(an) {
                // The flags always go out absolute (5.5.2 reads ev.pat, ev.eat, ev.out with a dot and throws on a missing one); "ch" names
                // the ones this side changed, and hearts go with their base: the partner pets while we feed in the same moment, and each
                // side must keep its own change on top of the other's instead of taking an absolute copy.
                var _ev = {
                    k: "astate",
                    btlx: b.top_left_x, btly: b.top_left_y, oid: b.object_id, idx: an.idx,
                    hpts: an.heart_points, bh: prev.heart_points, prod: an[$ "production_days"],
                    pat: an.has_been_pat, eat: an.has_eaten, out: an.has_been_outside, ch: [],
                };
                if prev.has_been_pat != an.has_been_pat { array_push(_ev.ch, "pat"); }
                if prev.has_eaten != an.has_eaten { array_push(_ev.ch, "eat"); }
                if prev.has_been_outside != an.has_been_outside { array_push(_ev.ch, "out"); }
                global.mp_animal_prev[$ key] = mp_animal_snap(an);
                mp_emit_event(_ev);
            }
            if _moved { // no bell: carried through the stable's door
                global.mp_animal_prev[$ key].home = _home;
                if _rung[$ bkey] == undefined { mp_emit_event({ k: "ahome", btlx: b.top_left_x, btly: b.top_left_y, idx: an.idx, out: !_home, loc: LocationId.Farm }); }
            }
        }

        if _rung[$ bkey] != undefined && b_n > 0 { // after the feeding above: the partner's bell must not feed them again
            struct_remove(global.mp_bell_due, bkey); // ours is the newer word
            mp_emit_event({ k: "bell", btlx: b.top_left_x, btly: b.top_left_y, oid: b.object_id, out: b_out, loc: LocationId.Farm });
        }
    }
}

// The building of the stable whose top left is (_bx, _by), or undefined.
function mp_stable_at(_bx, _by) {
    var _buildings = get_buildings();
    for (var _i = 0; _i < _buildings.count(); _i++) {
        var _b = _buildings.get(_i);
        if (_b != undefined && _b[$ "stable"] != undefined && _b.top_left_x == _bx && _b.top_left_y == _by) { return _b; }
    }
    return undefined;
}

// One animal of the stable building _b home or outside in the data, as the bell does at its first step (obj_farm_bell.gml:80, :153): the next
// visit shows it there. Where we stand it comes or goes at once (_spawn: this room runs on the grid of _b).
function mp_animal_put(_b, _an, _out, _bell, _spawn) {
    if (_out) {
        _an.location_position = new LocationPosition(LocationId.Farm, Vec2(building_send_animal_in_x(_b), building_send_animal_in_y(_b)));
        _an.liminal = _bell; // the game finds it grass or a place on the next visit
    } else { _an.send_to_stall_point(); }
    var _there = _an.instance != undefined && instance_exists(_an.instance);
    if (!_an.is_present()) {
        if (_there) {
            _an.instance.can_update_location_position = false; // else its Wander state writes this room back as it goes (AnimalFsm.gml:104)
            instance_destroy(_an.instance);
        }
    }
    else if (!_there && _spawn) { spawn_animal(_an); }
}

// The partner's bell ("bell": all animals of a stable) or one animal carried through its door ("ahome", idx). On the farm our own bell of that stable
// rings, anywhere else only the data moves: a bell stands in the farm's room only, and without this the animals stayed outside for the one who was away.
// What is where it should be stays, so a ring that comes twice does nothing. The host answers with what he did: of two rings at once his order counts.
function mp_apply_bell(ev) {
    var _key = string(ev[$ "btlx"]) + ":" + string(ev[$ "btly"]);
    var _bell = ev.k == "bell";
    if (_bell) { struct_remove(global.mp_bell_due, _key); }
    if (typeof(ev[$ "out"]) != "bool" || GRIDS == undefined || GRIDS[LocationId.Farm] == undefined) { return; }
    var _b = mp_stable_at(ev[$ "btlx"], ev[$ "btly"]);
    if (_b == undefined) { return; }
    var _stalls = _b.stable.stalls, _todo = [], _arms = []; // _arms: stall and animal in a player's arms, it goes where its holder goes
    for (var _i = 0; _i < _stalls.count(); _i++) {
        var _an = _stalls.get(_i);
        if (_an == undefined || (!_bell && _an.idx != ev[$ "idx"])) { continue; }
        if (ARI.held_animal_id == _an.idx || (_bell && is_struct(global.mp_partner) && global.mp_partner[$ "ah"] == _an.idx)) { array_push(_arms, [_i, _an]); }
        else if (_an.is_home() == ev.out) { array_push(_todo, _an); }
    }
    var _here = false, _rang = false;
    with obj_farm_bell {
        if (self[$ "node"] == undefined || self.node[$ "stable"] != _b.stable) { continue; } // also one of the grid a world copy just replaced
        _here = true;
        if (!_bell || array_length(_todo) == 0) { continue; }
        if (self.chain != undefined || non_cutscene_pause()) { global.mp_bell_due[$ _key] = ev; continue; } // mp_scan_animals asks again
        for (var _j = 0; _j < array_length(_arms); _j++) { _stalls.set(_arms[_j][0], undefined); }
        try {
            if ev.out { self.bell_out(); } else { self.bell_in(); } // with the ringing and the bell sound, as for the one who rang it
        } catch (e) {
            show_debug_message("[MT] bell failed: " + string(e));
        }
        for (var _j = 0; _j < array_length(_arms); _j++) { _stalls.set(_arms[_j][0], _arms[_j][1]); }
        self.__mt_chain = self.chain; // hers, not sent back as ours (mp_scan_animals)
        _rang = true;
    }
    if (global.mp_bell_due[$ _key] == ev) { return; }
    for (var _i = 0; _i < array_length(_todo); _i++) {
        if (!_rang) { mp_animal_put(_b, _todo[_i], ev.out, _bell, _here || !ev.out); }
        var _pv = global.mp_animal_prev[$ _key + ":" + string(_todo[_i].idx)];
        if (_pv != undefined) { _pv.home = _todo[_i].is_home(); }
    }
    if (mp_is_host()) { mp_emit_event({ k: ev.k, btlx: ev.btlx, btly: ev.btly, oid: _b.object_id, idx: ev[$ "idx"], out: ev.out, loc: LocationId.Farm }); }
}

function mp_apply_animal_state(ev) {
    if GRIDS == undefined || GRIDS[LocationId.Farm] == undefined { return; }
    var buildings = get_buildings();
    for (var bi = 0; bi < buildings.count(); bi++) {
        var b = buildings.get(bi);
        if b == undefined { continue; }
        if b[$ "stable"] == undefined { continue; }
        if b.top_left_x != ev.btlx || b.top_left_y != ev.btly { continue; }
        if b.object_id != ev.oid { continue; }
        var stalls = b.stable.stalls;
        for (var si = 0; si < stalls.count(); si++) {
            var an = stalls.get(si);
            if an == undefined { continue; }
            if an.idx != ev.idx { continue; }
            // Same action done on both sides at once (both pet, or both feed): its hearts count once, so keep the larger value.
            // "ch" lists what the sender changed; a 5.5.2 sender has none and its flags are all absolute copies.
            var _ch = is_array(ev[$ "ch"]) ? ev.ch : ["pat", "eat", "out"];
            var _pat = ev[$ "pat"] != undefined && array_contains(_ch, "pat");
            var _eat = ev[$ "eat"] != undefined && array_contains(_ch, "eat");
            var _out = ev[$ "out"] != undefined && array_contains(_ch, "out");
            var _dup = (_pat && ev.pat == true && an.has_been_pat) || (_eat && ev.eat == true && an.has_eaten)
                || (_out && ev.out == true && an.has_been_outside); // the bell let it out on both screens (obj_player_animal.gml:380)
            if _pat { an.has_been_pat = ev.pat; }
            if _eat { an.has_eaten = ev.eat; }
            if _out { an.has_been_outside = ev.out; }
            // Hearts: his value when we stand on his base; else we gained meanwhile too (pet and feed at once), so add his gain.
            if is_real(ev[$ "hpts"]) {
                if is_real(ev[$ "bh"]) && an.heart_points != ev.bh {
                    an.heart_points = _dup ? max(an.heart_points, ev.hpts) : clamp(an.heart_points + ev.hpts - ev.bh, 0, animal_heart_level_to_points(10));
                } else {
                    an.heart_points = ev.hpts;
                }
            }
            if ev[$ "prod"] != undefined { an.production_days = ev.prod; }

            global.mp_animal_prev[$ (string(ev.btlx) + ":" + string(ev.btly) + ":" + string(ev.idx))] = mp_animal_snap(an);
            return;
        }
    }
}

function mp_apply_player_events(state) {
    if !is_array(state[$ "evs"]) { return; } // JSON null is not undefined in this engine
    if state[$ "location_id"] == undefined { return; }

    var pid = string(state.player_id);
    if pid == mp_client_id() { return; }

    if GRIDS == undefined { return; }
    var fallback_loc = state.location_id;
    var evs = state.evs;

    var _sess = string(state[$ "evsess"] ?? "");
    if global.mp_evsess_by_pid[$ pid] != _sess {
        global.mp_evsess_by_pid[$ pid] = _sess;
        global.mp_evseq_by_pid[$ pid]  = undefined;
    }

    if global.mp_evseq_by_pid[$ pid] == undefined {
        var maxs = 0;
        for (var i = 0; i < array_length(evs); i++) {
            if is_struct(evs[i]) && is_real(evs[i][$ "s"]) && evs[i].s > maxs { maxs = evs[i].s; }
        }
        maxs = max(maxs, state[$ "evm"] ?? 0); // evm: the sender's newest event; events held back while we were away are in the snapshot too
        global.mp_evseq_by_pid[$ pid] = maxs;
        return;
    }

    if state[$ "cut"] != true { global.mp_ev_cut_asked = false; }
    // The sender's list loses its oldest entries past MP_EV_KEEP_MAX even when we never saw them (a long wait with a world copy
    // pending). A first entry above our mark + 1 is such a gap: the joiner asks the host for a fresh copy, the host sets "cut" (mp_ev_diverge).
    if array_length(evs) > 0 && is_struct(evs[0]) && is_real(evs[0][$ "s"]) && evs[0].s > global.mp_evseq_by_pid[$ pid] + 1 {
        show_debug_message("[MT] event gap from " + pid + ": " + string(global.mp_evseq_by_pid[$ pid]) + " -> " + string(evs[0].s));
        global.mp_evseq_by_pid[$ pid] = evs[0].s - 1;
        mp_ev_diverge(state);
    } else if state[$ "cut"] == true && !global.mp_ev_cut_asked { // the host's list of her events had a gap: only a copy makes both farms equal
        // once: in the day that copy waits for the morning and "cut" stands until then; asking again and again kept the digest's partial repairs out
        var _dt = global.mp_ev_div_t;
        mp_ev_ask_copy(state, "the host's list of her events had a gap");
        global.mp_ev_cut_asked = (global.mp_ev_div_t != _dt);
    }

    var applied_current = false;
    for (var i = 0; i < array_length(evs); i++) {
        var ev = evs[i];
        if !is_struct(ev) || !is_real(ev[$ "s"]) || !is_string(ev[$ "k"]) { continue; } // another mod build or a torn write: never a throw
        if ev.k == "mga" && ev.s <= global.mp_evseq_by_pid[$ pid] { mp_mreq_late(ev); } // a copy built after his yes set the mark past it, unread: her ask ended with that copy
        if ev.s <= global.mp_evseq_by_pid[$ pid] { continue; }
        // A game window of ours holds what it takes away (MpWindows.gml): it and all of hers after it stay unseen, so she keeps them (mp_ev_ack) and
        // the next read finds them again. The window is being closed; a world copy in between carries them like any unseen event.
        // Not asked for one that comes again only to be skipped: it changes nothing, so it closes nothing.
        var _rd = global.mp_ev_redo; // after a partial copy only the events of what it replaced come again (MpWorld.gml mp_world_apply_part)
        var _old = _rd != undefined && _rd.pid == pid && ev.s <= _rd.upto && mp_ev_redo_skip(_rd, ev);
        if !_old && mp_win_hold(ev) { break; }
        global.mp_evseq_by_pid[$ pid] = ev.s;
        if _rd != undefined && _rd.pid == pid && ev.s > _rd.upto { global.mp_ev_redo = undefined; }
        if _old { continue; }
        // One bad event (a field the handler expects is missing) must not take the rest of the packet and the frame with it.
        try {
            if ev.k == "lost" { if mp_ev_person_once(ev, pid) { mp_ev_diverge(state); } } // the partner could not send it (mp_ev_drop_bad)
            else if mp_apply_one_event(ev, pid, fallback_loc) { applied_current = true; }
        } catch (_e) {
            mp_prog_err("ev_" + ev.k, _e);
            mp_ev_diverge(state); // the event stays seen (a broken one must not come every tick), but the farms differ now
        }
    }

    if applied_current { mp_grid_rebase(); }
}

// The partner's list and our world no longer agree (a gap, a handler that threw): count it, tell the player, and bring the farms together.
// Joiner: asks the host for a world copy (not while one is on its way). Host: has no copy to ask for, so "cut" in his state makes her ask.
function mp_ev_diverge(_state) {
    global.mp_ev_diverged++;
    if !mp_is_host() { mp_ev_ask_copy(_state, "event gap or failed event"); return; }
    if !global.mp_ev_cut { mt_sorter_toast(mt_str("ev_diverged")); }
    global.mp_ev_cut = true;
}

// Joiner: ask the host for a world copy, not while one is on its way nor before her world is his (the first copy is coming). A handler that throws on every event would ask for copy after
// copy (1.75 MB each): one request per MP_EV_DIVERGE_MS. _part (AP-51, MpDigest.gml mp_dg_want_new): only the differing entries; it goes out once the
// host echoed it (mp_dg_wire) and holds nothing back meanwhile (no pending copy: her chests stay open). Without it a full copy, which in the day
// waits for the next day change (mp_request_world_resync); _why goes to the log.
function mp_ev_ask_copy(_state, _why = "events", _part = undefined) {
    if mp_is_host() || !global.mp_world_adopted || _state[$ "whost"] != true || mp_world_apply_pending() || global.mp_dg.want != undefined || current_time() - global.mp_ev_div_t < MP_EV_DIVERGE_MS { return; }
    global.mp_ev_div_t = current_time();
    if _part != undefined {
        _part.t = current_time();
        global.mp_dg.want = _part;
        global.mp_dg.parts++;
        show_debug_message("[MT] partial repair " + _part.n + " asked: buckets " + string(_part.b));
        return;
    }
    mt_sorter_toast(mt_str("ev_diverged"));
    if !mp_request_world_resync(false, _why) { return; }
    global.mp_resync_wait = MP_RESYNC_RETRY_TICKS;
    global.mp_resync_live = true; // in the day: she keeps playing and sending (MpDay.gml mp_local_only)
}

// Gifts, quest loot, kisses, marriage questions, scene steps, goodbyes and villager talks go to the player, not to the world. A world copy
// sets the event mark back to replay world changes onto the new grids (mp_world_apply); these must not come twice (a second
// item, a stale "I do" window, a scene queued again, a "host closed the farm" popup while the host is still there).
function mp_ev_person_once(_ev, _pid) {
    if (!array_contains(["mpg", "mpk", "mpkh", "mpq", "mpr", "mpb", "mps", "iadv", "iskip", "sgo", "mpbye", "npt", "p_ql", "p_nc", "p_tibr", "chat", "scene_done", "pet_pat", "ftrq", "ftra", "adrop", "ahold", "ahans", "cjmp", "ipq", "ipa", "mgq", "csortr", "bcq", "bca", "bspq", "fgo", "mdv", "mbq", "mbr", "mkq", "mkr", "kcq", "kcr", "kgv", "kta", "mdq", "mflq", "mfl", "mhit", "mdie", "mchest", "malt", "mtake", "mpjh", "lfq", "lfa", "lfc", "lfo", "lfk", "cgive", "rspl", "fen", "fvd", "h2m", "lost"], _ev.k)
        && (_ev[$ "loc"] != LocationId.Dungeon || string_copy(_ev.k, 1, 2) == "p_")) { return true; } // the mine is no part of the world copy: its grid events come once too, but progress made down there is (a kill quest's count)
    var _sess = global.mp_evsess_by_pid[$ _pid];
    var _m = global.mp_evpers_by_pid[$ _pid];
    if is_array(_m) && _m[0] == _sess && _ev.s <= _m[1] { return false; }
    global.mp_evpers_by_pid[$ _pid] = [_sess, _ev.s];
    return true;
}

// One event of the partner's list. Returns true when it changed the grid the player stands on (rebase afterwards).
function mp_apply_one_event(ev, pid, fallback_loc) {
    var _lab = global[$ "mp_lab_ev"]; // lab only (mp_lab_ev_fault): drop or double the next _lab.n events of kind _lab.k ("*" = any) to prove the digest and the copy heal it
    if (_lab != undefined && _lab.n > 0 && (_lab.k == "*" || _lab.k == ev.k)) {
        _lab.n--;
        if (_lab.mode == "drop") { return false; }
        mp_apply_one_event(ev, pid, fallback_loc);
    }
    var _al = global.mp_dyn_alias[$ string(ev[$ "di"])];
    if _al != undefined { ev.di = _al; } // sent before she took over our number for that building (mp_dyn_same)
    if ev.k == "astate" { mp_apply_animal_state(ev); return false; }
    if !mp_ev_person_once(ev, pid) { return false; }
    // scenes together (MpIntro.gml); no "p_" prefix: mp_progress_apply_event drops those before her first snapshot
    if ev.k == "iadv"   { mp_intro_on_adv(ev); return false; }
    if ev.k == "iskip"  { mp_intro_on_skip(ev); return false; }
    if ev.k == "sgo"    { mp_intro_on_go(ev); return false; }
    if ev.k == "bell" || ev.k == "ahome" { mp_apply_bell(ev); return false; }
    if ev.k == "ahold"  { mp_apply_animal_hold(ev); return false; } // she picked a livestock animal up / the host's answer
    if ev.k == "ahans"  { mp_apply_animal_hold_answer(ev); return false; }
    if ev.k == "adrop"  { mp_apply_animal_drop(ev); return false; } // the partner put a livestock animal down (above)
    if ev.k == "wdd"    { mp_wed_on_date(ev); return false; } // the host's wedding day after a villager's proposal (MpMarriage.gml)
    if ev.k == "mpbye"  { mp_presence_on_bye(ev); return false; } // leaving the farm (MpPresence.gml), no "p_" prefix either
    if ev.k == "npt"    { mp_npc_on_hold(ev, pid); return false; } // a villager is being talked to (MpNpc.gml), no "p_" prefix either
    if ev.k == "chat"   { mt_chat_on_event(ev, pid); return false; } // a message from the partner (MpChat.gml), checked there again
    if ev.k == "cuse"   { try { mt_chest_anim_on_use(ev); } catch (_ae) { mp_prog_err("chest_anim", _ae); } global.mt_claims = mt_sorter_claims_apply(global.mt_claims, ev, current_time()); return false; } // a chest the partner has open (MpSorter.gml)
    if ev.k == "clabel" { mt_sorter_on_label(ev); return false; } // a chest name (MpSorter.gml), checked there again
    if ev.k == "cimap"  { mt_sortbox_on_map(ev); return false; } // what a chest icon sorts (MpSorter.gml), checked there again
    if ev.k == "csbox"  { mt_sortbox_on_mark(ev); return false; } // a chest made sort chest or not (MpSorter.gml)
    if ev.k == "csortr" { mt_sortbox_on_result(ev); return false; } // the host's sort chest result (MpSorter.gml)
    if ev.k == "cgive"  { mp_chest_give_apply(ev); return false; } // the host settled a chest race (MpItems.gml)
    if ev.k == "scene_done" { mp_scene_catchup_note(ev[$ "sc"]); return false; }
    if ev.k == "pet_pat" { mp_pet_on_pat(ev, pid); return false; }
    if ev.k == "ftrq" { mp_prog_ftrap_request(ev, pid); return false; }
    if ev.k == "cjmp" { mp_cook_jump_request(ev); return false; }
    if ev.k == "ftra" { mp_prog_ftrap_answer(ev, pid); return false; }
    if mt_wr_on_event(ev, pid) { return false; } // a story prop the host set or removed (MpWorldRolls.gml)
    if mt_crit_on_event(ev, pid) { return false; } // bugs and fish (MpCritters.gml)
    if mt_pf_on_event(ev) { return false; } // her rain spell (MpPuppet.gml)
    if mt_wf_on_event(ev, pid) { return false; } // the lost and found (MpWorldFacts.gml)
    if mt_fest_on_event(ev, pid) { return false; } // festival entries and the host's verdict (MpFest.gml)
    if mt_h2_on_event(ev, pid) { return false; } // her move out of / back into her house (MpHouse2.gml)
    if mt_mine_on_event(ev, pid) { return false; } // the mine together (MpMine.gml, MpMineMon.gml)
    if mp_partner_on_event(ev, pid) { return false; } // gifts and kisses, MpPartner.gml
    if mp_marriage_on_event(ev, pid) { return false; } // asking, proposing, the wedding, MpMarriage.gml
    if mp_progress_apply_event(ev) { return false; } // MP_PROGRESS_HOOK

    var eloc = (ev[$ "loc"] != undefined) ? ev.loc : fallback_loc;
    if eloc == LocationId.Dungeon { return mt_mine_grid_event(ev); } // only on the same floor of the same run (MpMine.gml)
    if eloc < 0 || eloc >= array_length(GRIDS) { global.mp_ev_dropped++; return false; }
    var edi = ev[$ "di"];
    if is_nullish(edi) { edi = undefined; }
    var egrid = (edi == undefined) ? GRIDS[eloc] : DYNAMIC_GRIDS.try_get(edi);
    if egrid == undefined || egrid.location_id != eloc { global.mp_ev_dropped++; return false; }
    // A grid the room is not built on (the world copy's fresh one until the room restarts) has no tilemaps or renderers.
    var e_is_current = (eloc == CURRENT_LOCATION_ID && edi == CURRENT_DYN_INDEX && egrid == GRID);
    if e_is_current { mp_grid_flush(); } // our unscanned changes first: the rebase after the batch would make them part of the baseline
    return mp_apply_event(egrid, ev, e_is_current) && e_is_current;
}

// The game only erases a node when no menu is on it. A Storage menu keeps its node and on close writes to node.renderer
// (StorageMenu.gml:4-8), which erase_object_renderer destroys without clearing (GridUtils.gml:170-173).
function mp_erase_object_node(_grid, _ni) {
    var _node = _grid.node_parent[_ni];
    var _m = ANCHOR.get_menu(Menu.Storage);
    if _m != undefined && _node != undefined && _m[$ "node"] == _node { _m.close(true); }
    if _node != undefined && is_struct(_node[$ "prototype"]) && _node.prototype[$ "animal_toy"] != undefined { mp_toy_free(_node); }
    var _done = erase_object_node(_grid, _ni);
    if _node != undefined { _node.renderer = undefined; }
    return _done;
}

// Whoever plays on this toy here gets off while its picture still stands, as when a player stops it (Interact.gml:813-836), but at once: the
// state's stop and every step write to that picture. The game never lets a toy in use go; the partner's game does not see who plays on it here.
function mp_toy_free(_node) {
    with obj_player_animal {
        if self.fsm.current_state_id() == AnimalState.UsingToy && self.fsm.current_state().toy == _node {
            self.y = _node.renderer.y;
            self.fsm.change_state_instant(AnimalState.Wander);
        }
    }
    with obj_pet {
        if self.fsm.current_state_id() == PetState.UsingToy && self.fsm.current_state().toy == _node {
            self.y = _node.renderer.y;
            self.fsm.change_state_instant(PetState.Wander);
        }
    }
}

// The partner removed a building (the game only lets a player remove an empty stable, obj_farm_plate.gml:31) while we stand in its
// interior. Leaving a room reads DYNAMIC_GRIDS.get(GRID.dyn_index) (Game.gml:919-921) and erasing the building clears that entry
// (GridUtils.gml:361), so the game stopped at the door with "bad object undefined". The entry stays until we are out.
function mp_room_gone_enter(_node) {
    if object_id_to_object_category(_node.object_id) != ObjectCategory.Building || _node[$ "dyn_index"] == undefined { return undefined; }
    if DYNAMIC_GRIDS == undefined { return undefined; }
    // standing in it, or on the way in (the room swap reads TAXI.itinerary.dyn_index, Game.gml:686)
    if _node.dyn_index != CURRENT_DYN_INDEX && !(TAXI.is_traveling() && TAXI.itinerary.dyn_index == _node.dyn_index) { return undefined; }
    return { idx: _node.dyn_index, grid: DYNAMIC_GRIDS.get(_node.dyn_index) };
}

function mp_room_gone_leave(_room) {
    if _room == undefined { return; }
    DYNAMIC_GRIDS.set(_room.idx, _room.grid);
    array_push(global.mp_room_gone, _room);
}

// _pending: { idx, grid } entries; those whose interior we stand in or travel to (_dest) are kept, the rest can go.
function mp_room_gone_split(_pending, _current, _dest) {
    var _keep = [];
    var _drop = [];
    for (var _i = 0; _i < array_length(_pending); _i++) {
        if _pending[_i].idx == _current || _pending[_i].idx == _dest { array_push(_keep, _pending[_i]); } else { array_push(_drop, _pending[_i]); }
    }
    return { keep: _keep, drop: _drop };
}

// Every tick: while we stand in it (not travelling) we are sent out; once we are out, the interior of the removed building goes like it
// does on the partner's side. Only the grid we kept (a new game may hold another one under the same index).
function mp_room_gone_tick() {
    if array_length(global.mp_room_gone) == 0 { return; }
    var _s = mp_room_gone_split(global.mp_room_gone, CURRENT_DYN_INDEX, TAXI.is_traveling() ? TAXI.itinerary.dyn_index : undefined);
    global.mp_room_gone = _s.keep;
    if array_length(_s.keep) > 0 && !TAXI.is_traveling() && !mp_ari_leaving() { goto_location_id(LocationId.Farm, true); } // out of a room the farm no longer has a door to; not out of her own death or faint (MpDay.gml)
    for (var _i = 0; _i < array_length(_s.drop); _i++) {
        var _e = _s.drop[_i];
        if DYNAMIC_GRIDS != undefined && _e.idx < DYNAMIC_GRIDS.count() && DYNAMIC_GRIDS.get(_e.idx) == _e.grid { DYNAMIC_GRIDS.set(_e.idx, undefined); }
    }
}

// A new building gets the next number in DYNAMIC_GRIDS (RoomServiceUtils.gml reserve_dynamic_room, the only place that gives one). Two put up at the same moment, or
// while the link was down, got the same, each side refused the other's and hers was gone the next day (lab 14, 23.12.2026). So the host's next number is always
// even and hers odd: the skipped one is an empty entry like the one a removed building leaves (GridUtils.gml:361), which the game saves and loads. Every tick.
function mp_dyn_turn() {
    if DYNAMIC_GRIDS == undefined || (!mp_is_host() && global.mp_world_adopted != true) { return; }
    if mp_is_host() == (DYNAMIC_GRIDS.count() % 2 == 1) { DYNAMIC_GRIDS.push(undefined); }
}

#macro MP_DYN_AHEAD_MAX 64 // empty entries one event may add: about 32 buildings put up while the link was down

// Does a building on the farm have interior _idx?
function mp_dyn_taken(_idx) {
    if DYNAMIC_GRIDS.try_get(_idx) == undefined { return false; }
    global.__buildings = undefined;
    var _bs = get_buildings();
    for (var _i = 0; _i < _bs.count(); _i++) { if _bs.get(_i).dyn_index == _idx { return true; } }
    return false;
}

// Can a building be put at interior number _idx here?
function mp_dyn_free(_idx) {
    return is_real(_idx) && _idx >= 0 && floor(_idx) == _idx && _idx <= DYNAMIC_GRIDS.count() + MP_DYN_AHEAD_MAX && !mp_dyn_taken(_idx);
}

// Both confirmed the same site at the same moment, or each while the link was down: one building on both farms (_node here) under two
// numbers (mp_dyn_turn), _idx is the partner's. The host's counts: she moves hers there with all that is in it. The host only notes her
// number: what she sent before she moved still finds the room.
function mp_dyn_same(_node, _idx) {
    if _node.dyn_index == _idx { return; }
    var _from = _node.dyn_index;
    var _room = DYNAMIC_GRIDS.try_get(_from);
    if _room == undefined || !mp_dyn_free(_idx) { mp_bspawn_missed("dyn index " + string(_idx) + " is not free here"); return; }
    if mp_is_host() { global.mp_dyn_alias[$ string(_idx)] = _from; return; }
    mp_chest_scan_open(true); // as mp_world_serialize: the flush leaves out a chest with a stack on the cursor
    mp_grid_flush(); // she may stand in it: the new number starts a new baseline
    while (DYNAMIC_GRIDS.count() <= _idx) { DYNAMIC_GRIDS.push(undefined); }
    _room.dyn_index = _idx;
    DYNAMIC_GRIDS.set(_idx, _room);
    DYNAMIC_GRIDS.set(_from, undefined);
    _node.dyn_index = _idx;
    for (var _i = 0; _i < instance_number(obj_roomtransition); _i++) {
        var _door = instance_find(obj_roomtransition, _i);
        if _door.dyn_index == _from { _door.dyn_index = _idx; }
    }
    var _as = get_all_animals(true);
    for (var _i = 0; _i < _as.count(); _i++) {
        var _lp = _as.get(_i).location_position;
        if _lp != undefined && _lp.dyn_index == _from { _lp.dyn_index = _idx; }
    }
    mp_dyn_follow(_from, _idx);
    show_debug_message("[MT] our building took the host's interior number: " + string(_from) + " -> " + string(_idx));
}

// Joiner: whatever else names the interior _from now names _to: her unapplied events, the room she stands in or is on the way to or from,
// an open building choice, songs, chest names and marks.
function mp_dyn_follow(_from, _to) {
    var _q = global.mp_ev_queue;
    for (var _i = 0; _i < array_length(_q); _i++) {
        if _q[_i][$ "di"] == _from { _q[_i].di = _to; }
        if _q[_i].k == "bspawn" && is_struct(_q[_i][$ "dyn"]) && _q[_i].dyn.dyn_index == _from { _q[_i].dyn.dyn_index = _to; _q[_i].obj.dyn_index = _to; }
    }
    if GRID != undefined && GRID.dyn_index == _from { GRID.dyn_index = _to; }
    if TAXI.index_last == _from { TAXI.index_last = _to; }
    if TAXI.is_traveling() && TAXI.itinerary.dyn_index == _from { TAXI.itinerary.dyn_index = _to; }
    var _m = ANCHOR.get_menu(Menu.FarmBuildingSelection);
    if _m != undefined {
        if _m.output_building_idx == _from { _m.output_building_idx = _to; }
        if _m.player_start_pos != undefined && _m.player_start_pos.dyn_index == _from { _m.player_start_pos.dyn_index = _to; }
    }
    var _open = [global.mt_claim_mine, global.mt_sortbox_open, global.mt_sortbox_wait];
    for (var _i = 0; _i < array_length(_open); _i++) { if _open[_i] != undefined && _open[_i].di == _from { _open[_i].di = _to; } }
    var _song = ARI.dyn_song_overrides[$ string(_from)];
    if _song != undefined { ARI.dyn_song_overrides[$ string(_to)] = _song; struct_remove(ARI.dyn_song_overrides, string(_from)); }
    var _maps = [global.mt_labels, global.mt_sortbox];
    for (var _i = 0; _i < 2; _i++) {
        var _ks = struct_get_names(_maps[_i]);
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _nk = string_replace_all(_ks[_j], "." + string(_from) + ":", "." + string(_to) + ":"); // "loc.di:tx:ty" (mt_sorter_key)
            if _nk != _ks[_j] { _maps[_i][$ _nk] = _maps[_i][$ _ks[_j]]; struct_remove(_maps[_i], _ks[_j]); }
        }
    }
}

// Joiner, a full copy is in place: her building (_was: those of her farm before it) stands in it too, under the host's number (mp_dyn_same).
// The copy carries that room; what she did in hers since comes from her events (mp_world_replay_own).
function mp_dyn_follow_copy(_was) {
    var _farm = GRIDS[LocationId.Farm];
    for (var _i = 0; _i < _was.count(); _i++) {
        var _b = _was.get(_i);
        var _ni = _farm.try_node_index_for_cell(_b.top_left_x, _b.top_left_y);
        var _n = (_ni == undefined) ? undefined : _farm.node_parent[_ni];
        if _n == undefined || _n.object_id != _b.object_id || _n.top_left_x != _b.top_left_x || _n.top_left_y != _b.top_left_y || _n.dyn_index == _b.dyn_index { continue; }
        mp_dyn_follow(_b.dyn_index, _n.dyn_index);
    }
}

// Host: her building _ev cannot stand here, most of all because he built on that ground too while the link was down. His stays, hers goes on her
// farm too, and she gets back what it took: the blueprint and what lay in the site's box (Interact.gml, as obj_farm_plate.gml gives it). Once: her
// event comes here once, "cgive" is settled once, live or from a copy. bd: her number of the building, for what lies in it (mp_bld_empty).
function mp_bld_back(_ev) {
    var _oid = is_string(_ev.obj[$ "object_id"]) ? try_string_to_object_id(_ev.obj.object_id) : undefined;
    if _oid == undefined || object_id_to_object_category(_oid) != ObjectCategory.Building { return; }
    var _bps = NODE_PROTOTYPES[_oid].blueprints, _v = _ev.obj[$ "variant"];
    if !is_real(_v) || floor(_v) != _v || _v < 0 || _v >= array_length(_bps) { return; }
    var _g = [[item_id_to_string(_bps[_v]), 1]];
    var _rec = BLUEPRINT_PROTOTYPES[ITEM_PROTOTYPES[_bps[_v]].blueprint.blueprint].turn_in_box_recipe, _ks = struct_get_names(_rec);
    for (var _i = 0; _i < array_length(_ks); _i++) { array_push(_g, [item_id_to_string(real(_ks[_i])), _rec[$ _ks[_i]]]); } // keys are item ids (Blueprints.gml)
    var _nc = _ev[$ "nc"] == true; // the cost is with the host
    mp_emit_event({ k: "cgive", g: _nc ? [] : _g, bk: string(_ev.obj.top_left_x) + ":" + string(_ev.obj.top_left_y), bs: _ev.s,
        bd: is_struct(_ev[$ "dyn"]) ? _ev.dyn[$ "dyn_index"] : undefined, cid: global.mp_ev_session + "." + string(global.mp_ev_seq + 1) });
    mp_emit_event({ k: "gone", cx: _ev.obj.top_left_x, cy: _ev.obj.top_left_y, oid: _oid, loc: _ev.loc, nb: true, bs: _ev.s });
    var _sz = NODE_PROTOTYPES[_oid].size; // has she taken that building away again, its cost goes back (MpItems.gml mp_site_refused)
    if _nc { mp_site_note_put(GRIDS[LocationId.Farm], "l" + string(_ev.obj.top_left_x) + ":" + string(_ev.obj.top_left_y), { oid: _oid, x: (_ev.obj.top_left_x + _sz.x / 2) * 8, y: (_ev.obj.top_left_y + _sz.y / 2) * 8, g: _g }); }
}

// The room a node stands in: a chest on a table or the feeder on its platform sits in a child grid.
function mp_node_room(_n) {
    var _g = _n.parent_grid;
    while (_g.parent_node != undefined) { _g = _g.parent_node.parent_grid; }
    return _g;
}

// Joiner: her building of _ev ("cgive" with bk, bd) cannot stay. What lies in its chests, on its ground and on the cursor over one of them comes out
// first, as when the game takes a building away (obj_farm_plate.gml). With animals in it the building waits for the copy, but not what lies in it.
function mp_bld_empty(_ev, _left = false) {
    if mp_is_host() || !is_real(_ev[$ "bd"]) { return; }
    mp_bld_lay_all(mp_bld_take(_ev.bk, _ev.bd), _left);
}

// All stacks out of her building at corner _bk ("tx:ty") with interior _bd, one list each. _priv false: her private ones around her stay, the copy
// carries those over itself (mp_world_keep_private).
function mp_bld_take(_bk, _bd, _priv = true) {
    var _room = undefined;
    var _bs = get_buildings();
    for (var _i = 0; _i < _bs.count(); _i++) {
        var _b = _bs.get(_i); // the number too: his own building may stand on that corner by now
        if _b.dyn_index == _bd && string(_b.top_left_x) + ":" + string(_b.top_left_y) == _bk { _room = DYNAMIC_GRIDS.try_get(_bd); }
    }
    var _its = [];
    if _room == undefined { return _its; }
    var _m = ANCHOR.get_menu(Menu.Storage);
    if _m != undefined && _m[$ "node"] != undefined && mp_node_room(_m.node) == _room {
        array_push(_its, _m.left_menu.hand.slot(0).drain());
        array_push(_its, _m.right_menu.hand.slot(0).drain());
        _m.close(true);
    }
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i);
        if mp_node_room(_n) != _room { continue; }
        for (var _j = 0; _j < _n.inventory.size(); _j++) { array_push(_its, _n.inventory.slot(_j).drain()); }
    }
    if _room == GRID { with obj_item { if _priv || !(self.items[$ "mp_private"] ?? false) { array_push(_its, self.items); instance_destroy(); } } }
    for (var _i = 0; _i < _room.lost_items.count(); _i++) { array_push(_its, _room.lost_items.get(_i).items); }
    _room.lost_items.clear();
    return _its;
}

function mp_bld_lay_all(_its, _left) {
    for (var _i = 0; _i < array_length(_its); _i++) {
        if !_its[_i].is_empty() { mp_bld_lay(ListFromArray(_its[_i].to_array()), _left); } // a new list: the old one may name a stack the host never had
    }
}

// Before a copy goes in: it carries the building away, the "cgive" it brings is settled only on the new ground.
function mp_bld_empty_copy(_cgv) {
    if !is_array(_cgv) { return; }
    for (var _i = 0; _i < min(array_length(_cgv), MT_LIST_MAX); _i++) { if is_struct(_cgv[_i]) && is_string(_cgv[_i][$ "bk"]) { mp_bld_empty(_cgv[_i]); } }
}

// Before a full copy: it may have been built before the host heard of her building, and his own may stand there. What lies in each one she still has
// an event of is kept until that event runs again on the copy (mp_world_replay_own): it stands again with her own changes, or it cannot (mp_bspawn_missed).
function mp_bld_keep() {
    var _q = global.mp_ev_queue;
    for (var _i = 0; _i < array_length(_q); _i++) {
        if _q[_i].k != "bspawn" || !is_struct(_q[_i][$ "dyn"]) { continue; }
        var _bk = string(_q[_i].obj.top_left_x) + ":" + string(_q[_i].obj.top_left_y);
        global.mp_bld_kept[$ _bk + ":" + string(_q[_i].dyn.dyn_index)] = mp_bld_take(_bk, _q[_i].dyn.dyn_index, false);
    }
}

// Joiner: _items of a building that cannot stay, hers alone. On the farm at her feet; else on the farm where the game puts her when the door she
// came by is gone (Taxi.gml resolve_player_position), never in the room she stands in: it may be that building.
function mp_bld_lay(_items, _left) {
    if CURRENT_LOCATION_ID != LocationId.Farm {
        var _p = LOCATIONS[LocationId.Farm].safe_position;
        _items.mp_private = true;
        GRIDS[LocationId.Farm].lost_items.push({ x: _p[0], y: _p[1], items: _items });
    } else if _left { mp_copy_lay(_items); }
    else {
        var _s = mp_ql_snap();
        drop_item_stack(obj_ari.x, obj_ari.y, _items);
        mp_ql_mark(_s);
    }
}

// A building was taken away. The game leaves its chests and machines in its lists until the next load (GridUtils.gml:361 only clears the room): what lay in
// them still paid for crafting at the partner's, and hers that could not stand kept the digest apart (lab rest15 bau5x). On both sides, so they stay equal.
function mp_forget_gone_rooms() {
    var _keep = function(_n) {
        var _g = mp_node_room(_n);
        return _g.dyn_index == undefined || DYNAMIC_GRIDS.try_get(_g.dyn_index) == _g;
    };
    STORAGE_NODES.retain(_keep);
    FACTORIES.retain(_keep);
}

// A "gone" of ours just went out for _p. Joiner: a building she took away again gave her its cost back already.
function mp_bld_note_off(_p) {
    if object_id_to_object_category(_p.oid) != ObjectCategory.Building { return; }
    mp_forget_gone_rooms();
    if !mp_is_host() { global.mp_bld_off[$ string(_p.tlx) + ":" + string(_p.tly)] = global.mp_ev_seq; }
}

// A partner's building (_ev) could not be put in place here: only a world copy makes both farms (and interior lists) equal again.
function mp_bspawn_missed(_why, _ev = undefined) {
    if mp_is_host() && _ev != undefined { mp_bld_back(_ev); }
    if _ev != undefined && is_struct(_ev[$ "dyn"]) { // only while her events run again on a copy anything is kept
        var _k = string(_ev.obj.top_left_x) + ":" + string(_ev.obj.top_left_y) + ":" + string(_ev.dyn.dyn_index);
        mp_bld_lay_all(global.mp_bld_kept[$ _k] ?? [], true);
        struct_remove(global.mp_bld_kept, _k);
    }
    show_debug_message("[MT] bspawn: " + _why + ", asking for a world copy");
    if !mp_is_host() && !mp_world_apply_pending() && mp_request_world_resync(false, "bspawn: " + _why) { global.mp_resync_wait = MP_RESYNC_RETRY_TICKS; }
}

// The partner's placed object (fspawn) into _grid; true when it stands now, false when its cells are blocked, undefined on error (_ni: its top-left cell, empty). Its inventories are made
// anew each time, the event stays as it came (mt_fspawn_wait_tick tries it again).
function mt_fspawn_load(_grid, _ev, _ni, _is_current) {
    if !mt_fspawn_fits(_grid, _ev.obj) { return false; } // no failed load_objects: no "failed to make" line, nothing parked by MOMI
    try {
        var _src = _ev[$ "invs"] != undefined ? _ev.invs : [];
        var _invs = [];
        for (var _ii = 0; _ii < array_length(_src); _ii++) {
            var _inv = Inventory(array_length(_src[_ii]));
            _inv.deserialize(_src[_ii]);
            array_push(_invs, _inv);
        }
        global.mp_chests_apply = true; // the partner's chest is not judged by our placement rules (MpChests.gml)
        _grid.load_objects([_ev.obj], _invs);
        global.mp_chests_apply = false;
    } catch (e) {
        global.mp_chests_apply = false;
        show_debug_message("[MT] fspawn failed: " + string(e));
        return undefined; // broken event: dropped once, never waits
    }
    if _grid.node_object_id[_ni] == undefined { return false; } // load_objects logs "failed to make" and goes on (Grid.gml:1150)
    if _is_current { mp_housing_after_fspawn(_grid, _ev); }
    return true;
}

// Would the game's writer put the partner's furniture _obj on _grid now? The test write_furniture_to_location makes (Furniture.gml:634),
// with the rotation load_objects picks (Grid.gml:1095). Lab 21.12.2026: each failed load_objects made MOMI park the piece as an item on
// the grid (save_load_unplaced_object_retention), once per retry. Not furniture, stairs or an error: true, load_objects decides.
function mt_fspawn_fits(_grid, _obj) {
    try {
        var _oid = try_string_to_object_id(_obj.object_id);
        if _oid == undefined || object_id_to_object_category(_oid) != ObjectCategory.Furniture { return true; }
        var _p = NODE_PROTOTYPES[_oid];
        if array_length(_p.cardinals) == 0 || _p.house_stairs != undefined { return true; }
        var _mat = furniture_calc_rot_to_rotation_matrix(array_contains(_p.cardinals, _obj[$ "cardinal_index"]) ? _obj.cardinal_index : _p.cardinals[0], _p);
        return furniture_test_flag_mask(furniture_mask_prep_vecdata(_p.size, _mat), _grid, _obj.top_left_x, _obj.top_left_y, _p, _mat, false, _grid != GRID);
    } catch (e) {
        show_debug_message("[MT] fspawn fit test failed: " + string(e));
        return true;
    }
}

// Lab 20.12.2026 (cradle 18x15, she stood at 18,14): in the room we stand in the game writes no furniture over obj_ari, a pet, an animal
// or a villager (Furniture.gml:1996); the partner placed it on cells free on his side. It waits here, once per cell.
function mt_fspawn_wait_add(_grid, _ev) {
    var _w = global.mt_fspawn_wait;
    for (var _i = 0; _i < array_length(_w); _i++) {
        if _w[_i].loc == _grid.location_id && _w[_i].di == _grid.dyn_index && _w[_i].ev.obj.top_left_x == _ev.obj.top_left_x && _w[_i].ev.obj.top_left_y == _ev.obj.top_left_y { return; }
    }
    show_debug_message("[MT] fspawn " + string(_ev.obj[$ "object_id"]) + " @ " + string(_ev.obj.top_left_x) + "x" + string(_ev.obj.top_left_y) + ": its cells are taken here, it waits");
    array_push(_w, { loc: _grid.location_id, di: _grid.dyn_index, ev: _ev, t: current_time() });
}

// The partner removed an object of kind _oid in _grid: what of that kind still waits there never comes.
function mt_fspawn_wait_drop(_grid, _oid) {
    var _w = global.mt_fspawn_wait;
    for (var _i = array_length(_w) - 1; _i >= 0; _i--) {
        if _w[_i].loc == _grid.location_id && _w[_i].di == _grid.dyn_index && try_string_to_object_id(_w[_i].ev.obj[$ "object_id"]) == _oid { array_delete(_w, _i, 1); }
    }
}

// Every MT_FSPAWN_TRY_MS: the waiting objects once more. Out of that room the game does not look for figures, so one last try there
// is final; in it they wait up to MT_FSPAWN_WAIT_MS (then the digest's repair or the morning copy brings them).
function mt_fspawn_wait_tick() {
    var _w = global.mt_fspawn_wait;
    if array_length(_w) == 0 || current_time() - global.mt_fspawn_try_t < MT_FSPAWN_TRY_MS { return; }
    global.mt_fspawn_try_t = current_time();
    var _keep = [];
    var _any = false;
    for (var _i = 0; _i < array_length(_w); _i++) {
        var _e = _w[_i];
        if current_time() - _e.t > MT_FSPAWN_WAIT_MS { show_debug_message("[MT] fspawn @ " + string(_e.ev.obj.top_left_x) + "x" + string(_e.ev.obj.top_left_y) + ": waited too long, left to the repair"); continue; }
        var _g = (_e.di == undefined) ? GRIDS[_e.loc] : DYNAMIC_GRIDS.try_get(_e.di);
        if _g == undefined || _g.location_id != _e.loc { continue; }
        var _ni = _g.try_node_index_for_cell(_e.ev.obj.top_left_x, _e.ev.obj.top_left_y);
        if _ni == undefined || _g.node_object_id[_ni] != undefined { continue; } // a copy brought it, or something else stands there
        var _cur = (_e.loc == CURRENT_LOCATION_ID && _e.di == CURRENT_DYN_INDEX && _g == GRID);
        if _cur { mp_grid_flush(); } // our unscanned changes first, as mp_apply_one_event does
        var _r = mt_fspawn_load(_g, _e.ev, _ni, _cur);
        if _r == true { _any = _any || _cur; }
        else if _cur && _r == false { array_push(_keep, _e); }
    }
    global.mt_fspawn_wait = _keep;
    if _any { mp_grid_rebase(); } // the scan takes it as the partner's, not as ours
}

// The partner picked a bush (day count 0) or it grew: take her count and redraw the bush like Interact.gml:223 / Bushes.gml:150 do.
// Both picked it before hearing of the other: on the host the harvest race voids her drops (the host wins), as with crops.
function mp_apply_bush_state(grid, node, ev, is_current) {
    if (is_current || ev[$ "hv"] == true) && node.day_count < node.prototype.regrow_days && ev.dc == 0 { mp_harvest_race("r" + string(ev.tx) + ":" + string(ev.ty), ev.oid, ev.tx * 8, ev.ty * 8, ev[$ "hv"] == true, grid); }
    node.day_count = ev.dc;
    if is_current {
        global.mp_crop_prev[$ (string(ev.tx) + ":" + string(ev.ty))] = mp_crop_sig(node);
        var _r = node[$ "renderer"];
        if _r != undefined && instance_exists(_r) {
            try {
                var _spr = node.prototype.sprites[CALENDAR.season()];
                var _st = min(node.day_count >= node.prototype.regrow_days, array_length(_spr) - 1);
                _r.set_sprite(_spr[_st]);
                if node.prototype.target_terrain == TerrainKind.Water { _r.water_base_renderer.sprite_index = node.prototype.water_bases[_st]; }
            } catch (e) {
                show_debug_message("[MT] bush sprite failed: " + string(e));
            }
        }
    }
}

function mp_apply_event(grid, ev, is_current) {
    if grid == undefined { return false; }
    var kind = ev.k;

    if ev[$ "oid"] != undefined && ev.oid == ObjectId.TurnInBox {
        var tni = grid.try_node_index_for_cell(ev[$ "cx"] ?? ev.tx, ev[$ "cy"] ?? ev.ty);
        var _box = (tni == undefined) ? undefined : grid.node_parent[tni];
        if _box != undefined && _box[$ "building_box"] != true { _box = undefined; }
        if kind == "gone" { mp_site_gone(grid, ev, _box); } // MpItems.gml
        if _box == undefined {
            if kind == "cslot" { mp_site_slot_late(grid, ev); } // his Build or Remove took that box first
            return false;
        }
    }

    if kind == "rspawn" || kind == "rgone" || kind == "csub" { return mp_housing_apply(grid, ev, is_current); } // MpHousing.gml
    if kind == "csort" { mt_sortbox_on_request(grid, ev); return false; } // MpSorter.gml, host only
    if kind == "cicon" { mt_sortbox_on_icon(grid, ev); return false; }    // MpSorter.gml

    if kind == "hit" {
        var ni = grid.try_node_index_for_cell(ev.cx, ev.cy);
        if ni == undefined { return false; }
        if grid.node_object_id[ni] == undefined { return false; }
        var node = grid.node_parent[ni];
        if node == undefined { return false; }

        if node.object_id != ev.oid { return false; }
        if node[$ "hitpoints"] == undefined { return false; }
        node.hitpoints -= min(ev.dmg, node.hitpoints);
        if is_current { try { mt_wv_hit_shake(node); } catch (_he) { show_debug_message("[MT] hit shake failed"); } }
        return true;
    }

    if kind == "gone" {
        var ni = grid.try_node_index_for_cell(ev.cx, ev.cy);
        if ni == undefined { return false; }
        if mp_site_refused(grid, ev) { return false; } // her building that never stood here (MpItems.gml)
        if grid.node_object_id[ni] == undefined {
            mt_fspawn_wait_drop(grid, ev[$ "oid"]); // the partner took away what still waits here (mt_fspawn_wait_tick)
            // a building both removed: also when he has left the farm since (MpItems.gml mp_harvest_note)
            var _bld = is_real(ev[$ "oid"]) && object_id_to_object_category(ev.oid) == ObjectCategory.Building;
            if is_current || ev[$ "hv"] == true || _bld { mp_harvest_race(string(ev.cx) + ":" + string(ev.cy), ev[$ "oid"], ev.cx * 8, ev.cy * 8, ev[$ "hv"] == true, grid); }
            return false;
        }
        var node = grid.node_parent[ni];
        if node == undefined { return false; }

        if node.object_id != ev.oid {
            // Her dig of a site we dug ourselves just now: the cell holds the dug site, not nothing (GM-W09). One find stays.
            // Her plant that we picked too and planted another crop since: one yield stays.
            if ev[$ "hv"] == true || (is_current && object_id_to_object_category(ev.oid) == ObjectCategory.DigSite) { mp_harvest_race(string(ev.cx) + ":" + string(ev.cy), ev.oid, ev.cx * 8, ev.cy * 8, ev[$ "hv"] == true, grid); }
            return false;
        }
        // Another building of that kind whose ground covers the corner of the one that went (both built there): it stays.
        if object_id_to_object_category(ev.oid) == ObjectCategory.Building && (node.top_left_x != ev.cx || node.top_left_y != ev.cy) { return false; }
        if ev[$ "nb"] == true && is_real(ev[$ "bs"]) && (global.mp_bld_off[$ string(ev.cx) + ":" + string(ev.cy)] ?? 0) > ev.bs { return false; } // mp_bld_back: she took that one away and built anew since
        if ev[$ "nb"] == true && node[$ "stable"] != undefined && !node.stable.animals().is_empty() { return false; } // mp_bld_back: she has animals in it already, the copy takes both
        // Both picked the same plant: the one that stands here he planted since. Ripe again it is hers, a second yield (as with a regrowing one below). Her own event replayed onto his copy leaves his seedling too.
        if ev[$ "hv"] == true && !can_interact(node) && (global.mp_ev_replay || mp_harvest_race(string(ev.cx) + ":" + string(ev.cy), ev.oid, ev.cx * 8, ev.cy * 8, true, grid)) { return false; }
        // The acting player already dropped the contents (Pick.gml:506, GridUtils.gml:287).
        if node[$ "inventory"] != undefined { node.inventory.drain(); }
        var _room = mp_room_gone_enter(node);
        mp_erase_object_node(grid, ni);
        if object_id_to_object_category(ev.oid) == ObjectCategory.Building { mp_forget_gone_rooms(); } // before the room comes back for who stands in it
        mp_room_gone_leave(_room);
        return true;
    }

    if kind == "spawn" {
        var ni = grid.try_node_index_for_cell(ev.tx, ev.ty);
        if ni == undefined { return false; }

        if grid.node_object_id[ni] != undefined { return false; }
        var new_node = grid.write_node(ev.tx, ev.ty, ev.oid);
        if new_node != undefined && new_node[$ "hitpoints"] != undefined && ev[$ "hp"] != undefined {
            new_node.hitpoints = ev.hp;
        }
        return true;
    }

    if kind == "fspawn" {
        if ev[$ "obj" ] == undefined { return false; }
        var ni = grid.try_node_index_for_cell(ev.obj.top_left_x, ev.obj.top_left_y);
        if ni == undefined { return false; }
        if grid.node_object_id[ni] != undefined { mp_items_double_place(grid, ev.obj, grid.node_object_id[ni]); return false; }
        var _ok = mt_fspawn_load(grid, ev, ni, is_current);
        if _ok == true { return true; }
        if is_current && _ok == false { mt_fspawn_wait_add(grid, ev); } // someone of ours stands on it: it comes once the cells are clear
        return false;
    }

    if kind == "bspawn" {
        if ev[$ "obj"] == undefined { return false; }
        var ni = grid.try_node_index_for_cell(ev.obj.top_left_x, ev.obj.top_left_y);
        if ni == undefined { return false; }
        var boid = is_string(ev.obj[$ "object_id"]) ? try_string_to_object_id(ev.obj.object_id) : ev.obj[$ "object_id"];
        if DYNAMIC_GRIDS == undefined { return false; }
        var _hers = is_struct(ev[$ "dyn"]) ? ev.dyn[$ "dyn_index"] : undefined;
        if _hers != undefined { struct_remove(global.mp_dyn_alias, string(_hers)); } // a new building of hers: the number is its own again
        if mp_site_lost_take(grid, ev.obj) { ev.nc = true; } // built on a site he took first (MpItems.gml)
        if grid.node_object_id[ni] != undefined {
            // Already standing (a replay after a copy, or both built it) is fine; anything else in its place means the farms differ.
            var _st = grid.node_parent[ni];
            if grid.node_object_id[ni] != boid || _st.top_left_x != ev.obj.top_left_x || _st.top_left_y != ev.obj.top_left_y { mp_bspawn_missed("its cell holds something else", ev); }
            else if _hers != undefined && !global.mp_ev_replay { mp_dyn_same(_st, _hers); }
            return false;
        }
        if ev[$ "nc"] == true { mp_bld_back(ev); return false; }
        try {

            var _made = undefined;
            if ev[$ "dyn"] != undefined && ev.dyn != undefined {
                var dloc    = string_to_location_id(ev.dyn.location_id);
                // The interior must get the sender's index: both sides address it by dyn_index in later events and in
                // the save. Each side has its own numbers (mp_dyn_turn); one that another building has here means the lists
                // differ, only a world copy can mend that.
                var new_dyn = ev.dyn[$ "dyn_index"];
                if !is_real(new_dyn) { new_dyn = DYNAMIC_GRIDS.count(); }
                if !mp_dyn_free(new_dyn) {
                    mp_bspawn_missed("dyn index " + string(new_dyn) + " is not free here", ev);
                    return false;
                }
                while (DYNAMIC_GRIDS.count() <= new_dyn) { DYNAMIC_GRIDS.push(undefined); }
                // A partial copy brought the farm without her building, not the insides: hers is still there, newer than the event.
                if !(global.mp_ev_replay && DYNAMIC_GRIDS.get(new_dyn) != undefined) {
                    var dg = mp_initialize_grid(dloc, new_dyn);
                    DYNAMIC_GRIDS.set(new_dyn, dg);
                    _made = new_dyn;
                    dg.load(ev.dyn);
                    dg.is_setup = true;
                }
                ev.obj.dyn_index = new_dyn;
            }

            var binvs = ev[$ "invs"] != undefined ? ev.invs : [];
            for (var bi = 0; bi < array_length(binvs); bi++) {
                var barr = binvs[bi];
                var binv = Inventory(array_length(barr));
                binv.deserialize(barr);
                binvs[bi] = binv;
            }
            grid.load_objects([ev.obj], binvs);
            global.__buildings = undefined;
            // load_objects leaves a building out whose footprint is not free here (the farms differ): the copy brings it.
            if grid.node_object_id[ni] != boid {
                if _made != undefined { DYNAMIC_GRIDS.set(_made, undefined); mp_forget_gone_rooms(); } // its load listed the troughs in it already
                mp_bspawn_missed("it does not fit here", ev);
                return false;
            }
        } catch (e) {
            show_debug_message("[MT] bspawn failed: " + string(e));
            return false;
        }
        return true;
    }

    if kind == "cslot" { return mp_apply_cslot(grid, ev, is_current); }

    if kind == "lon" { return mp_apply_lon(grid, ev, is_current); }
    if kind == "mgq" { return mp_mreq_request(grid, ev); } // MpMachineReq.gml
    if kind == "mga" { return mp_mreq_answer(grid, ev); }
    if kind == "mgd" { return mp_mreq_done(grid, ev); }
    if kind == "ipq" { return mp_items_pick_request(grid, ev, is_current); } // MpItems.gml
    if kind == "ipa" { return mp_items_pick_answer(grid, ev, is_current); }

    if kind == "estate" {
        var ni = grid.try_node_index_for_cell(ev.tx, ev.ty);
        if ni == undefined || !is_real(ev[$ "es"]) { return false; }
        var node = grid.node_parent[ni];
        if ev[$ "sub"] == true { node = mp_ess_child(node); } // ocarina statue: tx/ty name its base
        if node == undefined || node.object_id != ev.oid || node.prototype[$ "essence_machine"] == undefined { return false; }
        node.essence_supply = ev.es;
        if is_current {
            global.mp_ess_prev[$ (string(ev.tx) + ":" + string(ev.ty))] = ev.es;
            if node[$ "renderer"] != undefined && instance_exists(node.renderer) {
                try { // the stone on the machine is drawn from essence_supply when the renderer is set up (Furniture.gml:1315)
                    instance_destroy(node.renderer);
                    grid.initialize_node_renderer(node);
                } catch (e) {
                    show_debug_message("[MT] estate renderer failed: " + string(e));
                }
            }
        }
        return false;
    }

    if kind == "cstate" {
        var ni = grid.try_node_index_for_cell(ev.tx, ev.ty);
        if ni == undefined { return false; }
        var node = grid.node_parent[ni];
        if node == undefined { return false; }
        if node.object_id != ev.oid { return false; }
        if object_id_to_object_category(ev.oid) == ObjectCategory.Bush { mp_apply_bush_state(grid, node, ev, is_current); return false; }
        // Harvested here too and not ripe again since (a managed patch keeps stage and cycle, only its timer tells)?
        if (is_current || ev[$ "hv"] == true) && node[$ "regrow_cycle"] == ev.rc && node[$ "stage"] == ev.st && (ev.mt == -1 || node[$ "managed_timer"] != undefined) {
            mp_harvest_race("r" + string(ev.tx) + ":" + string(ev.ty), ev.oid, ev.tx * 8, ev.ty * 8, ev[$ "hv"] == true, grid);
        }
        node.stage         = ev.st;
        node.day_count     = ev.dc;
        node.regrow_cycle  = ev.rc;
        node.managed_timer = (ev.mt == -1) ? undefined : ev.mt;
        node.ctx           = ev.cf;

        if is_current && node[$ "renderer"] != undefined && instance_exists(node.renderer) {
            try {
                var cspr;
                if has_flag(node.ctx, CropFlag.MANAGED) && node.managed_timer != undefined {
                    cspr = node.prototype.managed_regrow_sprite;
                } else {
                    var cst = clamp(node.stage, 0, array_length(node.prototype.sprites) - 1);
                    cspr = node.prototype.sprites[cst];
                }
                node.renderer.set_sprite(cspr);
            } catch (e) {
                show_debug_message("[MT] cstate sprite failed: " + string(e));
            }
        }

        if is_current {
            global.mp_crop_prev[$ (string(ev.tx) + ":" + string(ev.ty))] = mp_crop_sig(node);
        }
        return false;
    }

    if kind == "tgk" {
        var ni = grid.try_node_index_for_cell(ev.cx, ev.cy);
        if ni == undefined { return false; }
        // write_ground sets the whole 2x2 tile and dries it (Terrain.gml:22-28): the tile's next cell would undo the "tw" just applied
        if grid.node_terrain_kind[ni] == TerrainKind.Ground && grid.node_terrain_ground_kind[ni] == ev.gk { return false; }

        grid.write_ground(ev.cx, ev.cy, ev.gk);
        return true;
    }

    if kind == "tw" {
        var ni = grid.try_node_index_for_cell(ev.cx, ev.cy);
        if ni == undefined { return false; }
        grid.node_terrain_is_watered[ni] = ev.w;

        if is_current {
            grid.update_tilemap_for_node((ev.cx div 2) * 2, (ev.cy div 2) * 2);
        }
        return true;
    }

    if kind == "isp" {
        if is_string(ev[$ "g"]) { mp_items_new_stack(ev.g); } // a new stack where one was taken
        if !is_current {
            // Ids repeat when an item lands on the same spot again: a new spawn ends an old pickup mark.
            if global.mp_picked_up[$ ev.g] != undefined { global.mp_picked_up[$ ev.g] = undefined; }
            var llst = grid.lost_items;
            if mp_items_lost_known(llst, ev) || mp_harvest_note_drop(ev, undefined, grid) { return false; } // MpItems.gml
            var abs_list = List();
            for (var ai = 0; ai < array_length(ev.its); ai++) {
                abs_list.push(deserialize_live_item(ev.its[ai]));
            }
            if abs_list.count() == 0 { return false; }
            abs_list.mp_gid = ev.g; // the stack keeps its id when the room restores it (mp_scan_items)
            llst.push({ x: ev.x, y: ev.y, items: abs_list, mp_gid: ev.g });
            return false;
        }
        var to_find = ev.g;
        var already = false;
        with obj_item {

            var _og = self[$ "mp_gid"] ?? self.items[$ "mp_gid"]; // the scan has not adopted the id of a restored stack yet
            if _og != undefined {
                if _og == to_find { already = true; }
            } else if mp_item_gid(self) == mp_item_gid_base(to_find) {
                already = true;
            }
        }
        if already || mp_items_lost_known(grid.lost_items, ev) { return false; } // put away here in a scene: it comes back with this id

        var live_list = List();
        for (var i = 0; i < array_length(ev.its); i++) {
            live_list.push(deserialize_live_item(ev.its[i]));
        }
        if live_list.count() == 0 { return false; }

        live_list.mp_gid = ev.g; // on the list too, so a stored copy of this stack keeps the id (mp_lost_gid)
        var _st = mt_wv_isp_start(ev); // a flying stack starts where it left her hands and lands at ev (the game's own lerp), else it appears at ev
        var inst = instance_create_layer(_st != undefined ? _st[0] : ev.x, _st != undefined ? _st[1] : ev.y, "Instances", obj_item);
        inst.mp_gid  = ev.g;
        inst.final_x = ev.x;
        inst.final_y = ev.y;
        inst.setup(live_list);
        mp_item_rest_exact(inst, ev.x, ev.y);
        mp_item_gate(inst);
        mp_harvest_note_drop(ev, inst, grid);
        if _st != undefined { try { mt_wv_item_sound("SoundEffects/Inventory/ItemDrop", _st[0], _st[1]); } catch (_se) { show_debug_message("[MT] drop sound failed"); } } // a thrown or dropped stack
        return false;
    }

    if kind == "ipk" {

        if (ev[$ "g"] == undefined || !is_string(ev.g)) {
            return false;
        }
        if !global.mp_ev_replay { // her own pickup, replayed onto a world copy, is no race with the host's (lab 24.12.2026: 6 of 6 clay gone)
            mp_items_double_pickup(ev.g);
            mp_items_moved_ipk(grid, ev.g, is_current); // her stack that bounced carries a new id (MpItems.gml)
        }
        if mp_is_host() { mp_items_award_ack(ev.g); } // her pickup of a stack he gave her (MpItems.gml)

        if is_current {

            var found = undefined;
            with obj_item {
                if (self[$ "mp_gid"] ?? self.items[$ "mp_gid"]) == ev.g {
                    found = self;
                }
            }
            if (found != undefined && instance_exists(found)) {
                global.mp_ipk_hit = mp_serialize_obj_item(found);
                try { mt_wv_ipk_fly(found); } catch (_fe) { show_debug_message("[MT] pickup picture failed"); } // a picture flies to her; the real stack goes now
                instance_destroy(found);
            }

            global.mp_recv_pickup[$ ev.g] = true;
        } else {

            global.mp_picked_up[$ ev.g] = true;
        }
        // Also out of the ground list (of the current room too: a scene may have put the stack away), or it would come back.
        var plst = grid.lost_items;
        for (var pi = plst.count() - 1; pi >= 0; pi--) {
            if mp_lost_gid(plst.get(pi)) == ev.g { global.mp_ipk_hit = mp_serialize_obj_item(plst.get(pi)); plst.remove(pi); }
        }
        return false;
    }

    return false;
}
