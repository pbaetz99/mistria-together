// Villagers the same on both screens (plan: docs/PLAN-NPCSYNC.md, why it is built this way: docs/PLAN-NPCSYNC2-ROOTCAUSE.md).
// The host simulates; the joiner takes over what the host knows.
//   H  hold: whoever talks to or gifts a villager stops it on the other screen, facing the speaker, until the talk ends ("npt" event, both ways)
//   S  schedule state of all villagers, host to joiner, only on change ("ns" rows, acknowledged with "nk")        -- below
//   P  exact positions in the room both stand in, host to joiner, about 10 times a second ("np")                   -- below
// Everything is off with the host's switch npc_sync3 (MpMenu.gml, on unless set to false) and switches itself off after MP_NPC_FAIL_MAX errors.
//
// The rules (ROOTCAUSE 4.2 with 6.2). A native assert in the game's path finding ends the whole game, past every try/catch here, so
// the sync only ever leaves a villager in a state the game itself makes:
//   - every write into the game goes through mp_npc_do: shut while paused, talking, fading, in a scene or local-only (R6), and only
//     in a phase of the villager that allows it (mp_npc_phase: WEG, RAUS, REIN, RAUM, HALT, SPIEL);
//   - schedule and place are set only without an instance (WEG), like the game's time jump: drop first, then place, same frame (R1, W7);
//   - a place comes from the game's own sources (trellis points, the time based walk), never copied x/y (R2), and never a door or
//     edge point whose path would start next door (R2a);
//   - the host sends only villagers whose data is in its room and that do not stand in a Dummy (door wait, walk in/out) (R4, W1);
//     probes carry their room, a room change of the joiner forgets all following without writing (W4);
//   - holds are let go at once when the sync stops (W5); rows count only on the host's calendar day (R9, W6);
//   - following starts with the brain taken out of its walk (interrupt_npc, R10), so no end of following leaves a walk without a path.
// MP_NPC_ASSUME marks what the Rust side must do for this to hold; the lab stress test (tests/lab/npc-stress.sh) checks it first.

#macro MP_NPC_HOLD_MS 120000    // a hold ends by itself after this long when the "talk over" event never comes
#macro MP_NPC_FAIL_MAX 5        // errors until the npc sync switches itself off for the session
#macro MP_NPC_SCAN 6            // villagers looked at per sync tick (all 34 in about six ticks): the host for changes, the joiner for drift
#macro MP_NPC_FULL_GAP_MS 5000  // least time between two full lists (all villagers, with names) to one partner
#macro MP_NPC_PROBE_MS 100      // host: positions of the villagers in the shared room, this often (time based, not per sync tick)
#macro MP_NPC_PROBE_FULL_MS 4000 // host: a probe with every villager in the room (new partner, lost rows), this often
#macro MP_NPC_PROBE_KEEP_MS 1000 // a probe rides along in out.json this long, the last two at most
#macro MP_NPC_PROBE_LOST_MS 8000 // joiner: no probe for this long ends the following, her own villagers walk again
#macro MP_NPC_GRACE_SHARED_MS 300 // joiner: a villager that differs from the host's this long is set (host in the same room)
#macro MP_NPC_GRACE_SEEN_MS 3000  // ... in a room she can see, host elsewhere
#macro MP_NPC_GRACE_HIDDEN_MS 6000 // ... out of sight
#macro MP_NPC_GRACE_WALK_MS 45000 // ... in sight and still on its way to the host's goal: it arrives by itself, setting it is a jump or a vanishing in her view
#macro MP_NPC_PLAYBACK_MS 160   // joiner: play between timestamped probes with time for the next one to arrive
#macro MP_NPC_PLAYBACK_ROWS 8   // points retained per villager
#macro MP_NPC_PLAY_FRAME_MS 16.7 // ... its first frame time (60 fps), so it does not start slow after a room change
#macro MP_NPC_PLAY_EASE 0.1     // joiner: weight of one frame's time in the smoothed frame time of the playback clock
#macro MP_NPC_PLAY_PULL_MS 2    // ... the clock is pulled towards the wall clock by at most this much a frame
#macro MP_NPC_PLAY_SNAP_MS 120  // ... and set at once when it is further off (a hitch, a new room)
#macro MP_NPC_GLIDE_PX 4        // joiner: a villager that starts being followed away from the host's spot crosses the gap this far a frame ...
#macro MP_NPC_GLIDE_MAX_PX 240  // ... up to this gap (a longer one is a relocation, set at once)
#macro MP_NPC_FAIL_RESET_MS 600000 // the error count starts again after this long without an error
#macro MP_NPC_PATH_TTL_MS 2000 // joiner: a way check of a villager's cell is asked again after this long
#macro MP_NPC_SNAP_PX 40        // joiner: further than this from the host's position, set it at once
#macro MP_NPC_WHO_FRAMES 600   // the invariant calls a villager's fault ours when we wrote it within this many frames
#macro MP_NPC_TRAP_FRAMES 61   // lab checker: the game's trap teleport fades an instance for 59 frames before it destroys it
#macro MP_NPC_WAIT_FRAMES 150  // a villager walking in or out (game's Dummy, 60 frames plus the door's wait) is dropped after this many open frames

// Phases of a villager on this screen, read from the game every time (ROOTCAUSE 4.1, W3).
#macro MP_NPC_WEG 0     // no instance in this room: only data, the sync may set it
#macro MP_NPC_RAUS 1    // instance here, data in another room: walking out (or the game's trap teleport); the game leads
#macro MP_NPC_REIN 2    // instance in the game's Dummy towards a point (walk in) or on a timer: the game leads
#macro MP_NPC_RAUM 3    // instance in Default or Pathfinding, data here: the game or the following leads
#macro MP_NPC_HALT 4    // held by us (Dummy, Never)
#macro MP_NPC_SPIEL 5   // the game's own Dummy with Never (talk action Cutscene, a date): nobody touches it

// Writes into the game, all through mp_npc_do.
#macro MP_NPC_OP_PLACE 0    // schedule and place like the game (R1, R2)
#macro MP_NPC_OP_FOLLOW 1   // instance and data onto the host's sample (one frame of following)
#macro MP_NPC_OP_SETPOS 2   // end of following: instance and data onto the last sample (R5)
#macro MP_NPC_OP_HOLD 3     // stop it for a talk on the other screen
#macro MP_NPC_OP_RELEASE 4  // let it go again (also while paused or switched off: W5)
#macro MP_NPC_OP_LEN 5

function mp_npc_new() {
    var _st = { live: false, off: false, fails: 0, holds: [], talk: -1, n_hold: 0, n_adopt: 0, n_reset: 0, n_out: 0, nb_n: 0 };
    mp_npc_clear(_st);
    return _st;
}

// Everything that belongs to one pairing with the partner (not the failure count and the totals): a new host session, a scene, a lost partner.
function mp_npc_clear(_st) {
    _st.tok = "";  _st.tcal = -1;  _st.q = 0;  _st.out = [];  _st.cur = 0;  _st.ok = false;  _st.full_at = -MP_NPC_FULL_GAP_MS;  _st.sv = 0; // host: S
    _st.cache = array_create(NpcId.LEN, undefined);
    _st.np = [];  _st.npat = [];  _st.pc = 0;  _st.probe_at = 0;  _st.pfull_at = 0;  _st.proom = -1; _st.proom_di = -1; // host: P
    _st.plast = array_create(NpcId.LEN, undefined);
    _st.ktok = "";  _st.kq = 0;  _st.vcur = 0;  _st.kcal = -1;  _st.want = array_create(NpcId.LEN, undefined); // joiner: S
    _st.kpc = -1;  _st.ploc = -1;  _st.pat = 0;  _st.nfol = 0;  _st.room = -1; _st.room_di = -1; // joiner: P
    _st.poffset = undefined; _st.play = undefined; _st.pnow = undefined; _st.pdt = undefined;
    _st.fol = array_create(NpcId.LEN, undefined);
    _st.pk = array_create(NpcId.LEN, undefined); // joiner: the cell of a villager's last way check and its result (mp_npc_sample_path_ok)
}

function mp_npc_st() {
    var _st = global[$ "mp_npc"];
    if _st == undefined { _st = mp_npc_new(); global.mp_npc = _st; }
    return _st;
}

// What outlives a pairing and a reset: the ends of following still to be written (W5), the frame count, the lab counters.
function mp_npc_g() {
    var _g = global[$ "mp_npc_g"];
    if _g == undefined {
        _g = { fr: 0, wait: array_create(NpcId.LEN, -1), pend: array_create(NpcId.LEN, undefined), npend: 0,
            ops: array_create(MP_NPC_OP_LEN, 0), no: array_create(MP_NPC_OP_LEN, 0), shut: 0, guard: 0, gwhy: "", gn: {},
            chk: false, nchk: 0, bad: 0, why: "", latent: 0, trap: array_create(NpcId.LEN, -1),
            inv: array_create(NpcId.LEN, -1), inv_n: 0, inv_def: 0, inv_pf: 0, inv_op: 0, inv_game: 0, inv_last: "",
            lw: array_create(NpcId.LEN, -1), lwf: array_create(NpcId.LEN, -1000000) };
        global.mp_npc_g = _g;
    }
    return _g;
}

function mp_npc_valid(_n) {
    return is_real(_n) && _n >= 0 && _n < NpcId.LEN;
}

// A scene (cutscene lockstep, MpIntro.gml) on either side owns the villagers in it: the npc sync stays out of it.
function mp_npc_scene() {
    var _p = global.mp_partner;
    return mp_scene_id() != "" || (_p != undefined && string(_p[$ "cs"] ?? "") != "");
}

// Same build on the other side: only then a "npt" event is meant for it (an older mod would pass it on to the world events).
function mp_npc_partner_ok() {
    var _p = global.mp_partner;
    return _p != undefined && string(_p[$ "mver"] ?? "") == MT_VERSION;
}

// What the host's "nsy" says: the sync is on and has not switched itself off (rows and probes stop then; her stale rows must not pull her villagers back).
function mp_npc_host_sends() {
    var _st = global[$ "mp_npc"];
    return mp_is_host() && mt_npc_sync_enabled() && !(_st != undefined && _st.off);
}

function mp_npc_fail(_st, _e) {
    var _now = current_time();
    if _now - (_st[$ "fail_at"] ?? _now) > MP_NPC_FAIL_RESET_MS { _st.fails = 0; } // rare errors over hours do not add up to a switch-off
    _st.fail_at = _now;
    _st.fails++;
    mp_pf_add("nx", 1); // every error is in the diagnosis figures (MpManager.gml "nx")
    show_debug_message("[MT] npc sync failed: " + string(_e));
    if _st.fails < MP_NPC_FAIL_MAX { return; }
    _st.off = true;
    mp_npc_stop(_st, true);
    try { mt_sorter_toast(mt_tr("npc_sync_off")); } catch (_t) { show_debug_message("[MT] npc sync off note failed: " + string(_t)); } // it is no silent stop (B-18)
    mmapi_log_info(MT_MOD, "npc sync switched off after repeated errors: " + string(_e));
    mmapi_log_flush(MT_MOD);
}

// ---- phases and the one door into the game -------------------------------------------------------------------------------

// Data first: an instance whose data is elsewhere is on its way out, whatever its state (G1; also the trap teleport, __use_door).
function mp_npc_phase(_st, _i) {
    var _obj = npc_id_to_gm_obj_id(_i);
    if !instance_exists(_obj) { return MP_NPC_WEG; }
    var _lp = NPCS[_i].location_position;
    if _lp == undefined || _lp.location_id != CURRENT_LOCATION_ID { return MP_NPC_RAUS; }
    var _in = instance_find(_obj, 0);
    if _in.fsm.current_state_id() != NpcState.Dummy { return MP_NPC_RAUM; }
    var _h = mp_npc_hold_index(_st, _i);
    if _h >= 0 && _st.holds[_h].dummy { return MP_NPC_HALT; }
    var _ex = _in.fsm.current_state()[$ "exit_condition"];
    if _ex != undefined && _ex.type == DummyExitConditionId.Never { return MP_NPC_SPIEL; }
    return MP_NPC_REIN;
}

// The game may be written to now (R6): not while paused (menus, talks), not while the joiner is held local (her day, a re-sync), not in
// a fade or a scene, not while we talk ourselves.
function mp_npc_open(_st) {
    return !game_paused() && !mp_local_only() && global[$ "mp_fade"] == undefined && !mp_npc_scene() && (_st == undefined || _st.talk < 0);
}

// A spot a villager may stand on and path from: in this room's grid and not a door or edge point (where a walk between rooms starts).
// MP_NPC_ASSUME A4: trellis_point_find_by_position finds the point a villager stands on (exact or within its radius).
function mp_npc_on_edge(_lp) {
    var _tp = trellis_point_by_location_position(_lp);
    return _tp != undefined && (_tp.object_index == obj_trellis_point_door || _tp.object_index == obj_trellis_point_transition);
}

function mp_npc_spot_ok(_x, _y) {
    return GRID.try_node_index_for_room_position(_x, _y) != undefined
        && !mp_npc_on_edge(new LocationPosition(CURRENT_LOCATION_ID, Vec2(_x, _y), CURRENT_DYN_INDEX));
}

// R2a: a path from _lp to _to would start in another room (the brain "jumps", PathfindingSubTree.gml:36; with an instance that never
// had a path, PathfindingAgent.gml:60 stops the game). Only door and edge points can do that.
// MP_NPC_ASSUME A1: hyperpath_calculate_map_path from an entry node returns (no Rust panic); its first part may lie next door.
function mp_npc_jumps(_lp, _to) {
    if _lp == undefined || _to == undefined || !mp_npc_on_edge(_lp) { return false; }
    var _it = PATHFINDING.calculate_map_path(_lp, _to);
    return _it.items.get(0).start_location.location_id != _lp.location_id;
}

// Where the end of following puts a villager, its next walk starts: not on a cell the game's local path finding counts as taken there
// (a start inside a blocked area fails, par_NPC.gml:174 "cannot get to their destination", lab S33a). Off grid and door/edge as above.
// shortcut: any taken cell, also a seat's edge cell a walk can leave; such an end is placed like the game instead (a small jump).
function mp_npc_start_ok(_i, _x, _y) {
    return mp_npc_spot_ok(_x, _y) && !PATHFINDING.get_local_position_is_taken(_x div 8, _y div 8) && mp_npc_path_ok(_i, _x, _y);
}

// A walk from (_x, _y) needs a way to where the game sends the villager: without one the game ends (par_NPC.gml:480-503, the repeat of
// calculate_local_path "failed to build fallback path", lab 5.5.15). That is the goal of its schedule in this room, or for a goal in another
// room the door/exit of this room that the map path leads to first (item 0 of calculate_map_path, as mp_npc_jumps asks it); a walk that
// starts next door has nothing to ask here. A lookup error is no refusal: the game's own check decides, it must not count against the sync.
function mp_npc_path_ok(_i, _x, _y) {
    try {
        var _item = T2R.schedule_current_action(_i);
        if _item == undefined { return true; }
        var _goal = trellis_point_location_position(_item.point);
        if _goal == undefined { return true; }
        if _goal.location_id != CURRENT_LOCATION_ID || _goal.dyn_index != CURRENT_DYN_INDEX {
            // from the villager's own position (the map path hook names it by that object, MpHooks.gml mp_hook_map_path); where the door lies does not depend on the start
            var _from = NPCS[_i].location_position;
            if _from.location_id != CURRENT_LOCATION_ID { return true; }
            _goal = PATHFINDING.calculate_map_path(_from, _goal).items.get(0).target_location;
            // "no route": the hook answers with an item that stays where it is; no walk, nothing to ask
            if _goal.location_id != CURRENT_LOCATION_ID || _goal.dyn_index != CURRENT_DYN_INDEX || (_goal.pos.x == _x && _goal.pos.y == _y) { return true; }
        }
        return mp_npc_way_ok(_x, _y, _goal.pos.x, _goal.pos.y);
    } catch (_e) { return true; }
}

// A way from (_x, _y) to (_gx, _gy), quiet. A goal that is a seat (its own cell is taken) is reached over a neighbouring cell.
function mp_npc_way_ok(_x, _y, _gx, _gy) {
    if PATHFINDING.calculate_local_path(_x, _y, _gx, _gy, true) != undefined { return true; }
    return PATHFINDING.calculate_local_path(_x, _y, _gx - 8, _gy, true) != undefined || PATHFINDING.calculate_local_path(_x, _y, _gx + 8, _gy, true) != undefined
        || PATHFINDING.calculate_local_path(_x, _y, _gx, _gy - 8, true) != undefined || PATHFINDING.calculate_local_path(_x, _y, _gx, _gy + 8, true) != undefined;
}

// The same for a host sample, once per cell (and again after MP_NPC_PATH_TTL_MS): a standing villager sends its spot with every probe.
function mp_npc_sample_path_ok(_st, _i, _x, _y) {
    var _cx = floor(_x / 8), _cy = floor(_y / 8);
    var _k = _st.pk[_i];
    var _now = current_time();
    if _k == undefined || _k[0] != _cx || _k[1] != _cy || _now - _k[3] > MP_NPC_PATH_TTL_MS { // its goal moves on while it stands
        _k = [_cx, _cy, mp_npc_path_ok(_i, _x, _y), _now];
        _st.pk[_i] = _k;
    }
    return _k[2];
}

// The values of a write that come from the partner are ones the game can take: a host row a known room, arrived 0/1 and a schedule name.
// A probe sample is checked where it comes in (mp_npc_probe_ok: once per sample, not in every frame of following); a hold's spot is made
// a number in mp_npc_on_hold.
function mp_npc_arg_ok(_op, _a) {
    if _a == undefined || _op != MP_NPC_OP_PLACE { return true; }
    return is_real(_a.loc) && _a.loc >= 0 && _a.loc < LocationId.LEN && (_a.ar == 0 || _a.ar == 1) && (is_string(_a.nm) || _a.nm == 0);
}

// A probe row [i, x, y, cardinal, (animation)]: a villager, numbers for the spot, a cardinal 0-3 (any other stops the game,
// NpcAnimationHandler.gml:100), an animation name.
function mp_npc_probe_ok(_r) {
    if !is_array(_r) || array_length(_r) < 4 || !mp_npc_valid(_r[0]) || !is_real(_r[1]) || !is_real(_r[2]) { return false; }
    var _c = _r[3];
    return is_real(_c) && _c == floor(_c) && _c >= 0 && _c < Cardinal.LEN && (array_length(_r) < 5 || is_string(_r[4]));
}

// Counted by reason (lab: mp_lab_npc_guards); a note is only counted, a guard is a write or sample left out.
function mp_npc_note(_g, _why) {
    _g.gn[$ _why] = (_g.gn[$ _why] ?? 0) + 1;
}

function mp_npc_guard(_g, _i, _why) {
    _g.guard++;
    _g.gwhy = string(_i) + " " + _why;
    mp_npc_note(_g, _why);
    show_debug_message("[MT] npc guard: " + _g.gwhy);
}

// Take the instance of _obj away the way the game's walk-out ends: in Dummy first, so nothing in this frame starts a path from it.
function mp_npc_drop(_obj) {
    with (_obj) {
        fsm.blackboard.set("dummy_exit_condition", DummyExitCondition.Never);
        fsm.change_state_instant(NpcState.Dummy);
        move_spd.set_zero();
        instance_destroy();
    }
}

// The only place that writes villagers into the game. _a: the host's row (PLACE), the follow record (FOLLOW, SETPOS), the hold (HOLD,
// RELEASE). Returns true when it was done; a refusal is counted (lab: mp_lab_npc_check) and the caller tries again later.
function mp_npc_do(_st, _i, _op, _a) {
    var _g = mp_npc_g();
    if _op != MP_NPC_OP_RELEASE && !mp_npc_open(_st) { _g.shut++; return false; }
    if !mp_npc_arg_ok(_op, _a) { // not written and not tried again: the host's next row of this villager brings new values
        mp_npc_guard(_g, _i, "partner value the game cannot take");
        if _st.want[_i] == _a { _st.want[_i] = undefined; }
        _g.no[_op]++;
        return false;
    }
    var _ph = mp_npc_phase(_st, _i);
    if _ph != MP_NPC_RAUS && _ph != MP_NPC_REIN { _g.wait[_i] = -1; }
    var _ok = false;
    if _op == MP_NPC_OP_PLACE { _ok = mp_npc_do_place(_st, _g, _i, _ph, _a); }
    else if _op == MP_NPC_OP_FOLLOW {
        if _ph == MP_NPC_RAUM && _a.loc == CURRENT_LOCATION_ID && _a.di == (CURRENT_DYN_INDEX ?? -1) {
            mp_npc_follow_one(_st, _a, instance_find(npc_id_to_gm_obj_id(_i), 0), NPCS[_i]);
            _ok = true;
        }
    } else if _op == MP_NPC_OP_SETPOS {
        if _ph == MP_NPC_RAUM && _a.loc == CURRENT_LOCATION_ID && _a.di == (CURRENT_DYN_INDEX ?? -1) {
            if mp_npc_start_ok(_i, _a.bx, _a.by) { mp_npc_setpos(_i, _a); _ok = true; }
            else { mp_npc_guard(_g, _i, "end of following on a door/edge/off-grid/taken spot"); }
        }
    } else if _op == MP_NPC_OP_HOLD { _ok = mp_npc_hold_apply(_a, _ph); }
    else if _op == MP_NPC_OP_RELEASE { mp_npc_release(_a, _ph); _ok = true; }
    if _ok { _g.ops[_op]++; _g.lw[_i] = _op; _g.lwf[_i] = _g.fr; } else { _g.no[_op]++; }
    if _ok && _op != MP_NPC_OP_FOLLOW && global[$ "mp_lab_nrec"] != undefined { // lab record (MpLab.gml): the writes beside the frames
        var _rp = NPCS[_i].location_position.pos;
        array_push(global.mp_lab_nrec.ev, [current_time(), _i, _op, _ph, round(_rp.x), round(_rp.y)]);
    }
    if _ok && _g.chk && _op != MP_NPC_OP_FOLLOW { // lab trace (checker on): which write, in which phase, where the data is now
        var _lt = NPCS[_i].location_position;
        show_debug_message(format("[MT] npc do {} op {} phase {} -> {} {} {} inst {}", _i, _op, _ph, _lt.location_id, round(_lt.pos.x), round(_lt.pos.y),
            instance_exists(npc_id_to_gm_obj_id(_i))));
    }
    return _ok;
}

// PLACE in each phase: WEG at once; RAUM after a drop, unless held (R7) or followed (schedule as state only, R7a); RAUS/REIN after MP_NPC_WAIT_FRAMES (R1, W3);
// HALT and SPIEL never.
function mp_npc_do_place(_st, _g, _i, _ph, _w) {
    if _ph == MP_NPC_HALT || _ph == MP_NPC_SPIEL { return false; }
    if _ph == MP_NPC_RAUM && _st.fol[_i] != undefined && !mp_npc_held(_st, _i) && _w != undefined && _w.loc == CURRENT_LOCATION_ID {
        // R7a: where ours is followed (its brain is locked, it neither walks nor arrives itself) the host's schedule and arrival are taken
        // as state only, like loading a save (Npc.gml:776), no place, no action; the position is the host's sample anyway and stays the
        // data when the following ends, from where the brain walks on. Also while the host's villager walks: refused, the row waited and
        // was placed the moment the following ended, a jump across the room (lab 10, 12.12.2026).
        if T2R.schedule_reload(_i, (_w.nm != 0) ? _w.nm : T2R.schedule_name(_i), CLOCK.time, _w.ar == 1) == undefined {
            _w.nm = 0;
            T2R.schedule_reload(_i, T2R.schedule_name(_i), CLOCK.time, _w.ar == 1);
        }
        return true;
    }
    if _ph == MP_NPC_RAUM && (_st.fol[_i] != undefined || mp_npc_held(_st, _i)) { return false; }
    if _ph == MP_NPC_RAUS || _ph == MP_NPC_REIN {
        if _g.wait[_i] < 0 { _g.wait[_i] = _g.fr; }
        if _g.fr - _g.wait[_i] < MP_NPC_WAIT_FRAMES { return false; }
        _g.wait[_i] = -1;
    }
    if _ph != MP_NPC_WEG { mp_npc_drop(npc_id_to_gm_obj_id(_i)); }
    mp_npc_forget(_st, _i);
    mp_npc_place(_g, _i, _w);
    return true;
}

// R2: where the game itself puts a villager after a schedule swap (perform_schedule_swap, T2r.gml:1309-1384, and npcs_time_jump):
// arrived = on the target point; on the way = from the departure point, walked forward by time. Never an x/y from elsewhere.
// _w: the host's row, or undefined = our own schedule as it stands. Only without an instance (mp_npc_do_place).
// MP_NPC_ASSUME A2: t2_schedule_reload only sets the state (no actions run), had_arrived decides "arrived"; schedule_prior_destination
// after a reload is what it is after schedule_start. A3: schedule times are clock times (as in npcs_time_jump).
function mp_npc_place(_g, _i, _w) {
    var _npc = NPCS[_i];
    if _w != undefined && T2R.schedule_reload(_i, (_w.nm != 0) ? _w.nm : T2R.schedule_name(_i), CLOCK.time, _w.ar == 1) == undefined {
        _w.nm = 0; // a name this game does not know: keep ours
    }
    _npc.set_animation("idle");
    _npc.activity_handler.reset(); // G8
    _npc.simulated_distance_traveled = 0;
    interrupt_npc(_npc);
    var _item   = T2R.schedule_current_action(_i);
    var _target = trellis_point_location_position(_item.point);
    var _dep    = T2R.schedule_prior_destination(_i);
    var _from   = (_dep != undefined) ? trellis_point_location_position(_dep) : _target;
    var _arr    = T2R.schedule_current_action_has_arrived(_i);
    _npc.location_position = _arr ? _target : _from;
    var _ald = _npc.location_position.location_id == LocationId.Aldaria;
    if _ald && _npc.is_roommate() { // as the game (T2r.gml:1355-1372, a swap is only ever a roommate's): its home and routine (shortcut: no children; L-N15)
        _npc.location_position = roommate_home_position(_npc);
        _npc.activity_handler.set_routine(string_to_routine(format("{NpcId}_roommate", _i)));
        _npc.talk_flag = true;
    } else if !_arr && !_ald { // Aldaria without a roommate: a villager not moved in yet (basement schedule) waits there, no walk
        start_schedule_pathfind(_npc.brain.blackboard, _target);
        if CLOCK.time > _item.time { // W2: execute_t2 false, an arrival here must not run the schedule's actions a second time
            simulate_pathfind(_i, _item.time, CLOCK.time, PATHFINDING.calculate_map_path(_from, _target), false);
        }
        if mp_npc_jumps(_npc.location_position, _target) { // R2a: the walk stopped on an entry node whose path starts next door
            mp_npc_guard(_g, _i, "place on an entry node would jump, departure point instead");
            _npc.location_position = mp_npc_jumps(_from, _target) ? _target : _from;
            start_schedule_pathfind(_npc.brain.blackboard, _target);
        }
    }
    _npc.brain_dead = false;
    _npc.brain.ticks_until_run = 0;
}

// ---- H: hold --------------------------------------------------------------------------------------------------------

function mp_npc_hold_index(_st, _n) {
    for (var _i = 0; _i < array_length(_st.holds); _i++) { if _st.holds[_i].n == _n { return _i; } }
    return -1;
}

function mp_npc_held(_st, _n) {
    return mp_npc_hold_index(_st, _n) >= 0;
}

// Our own conversation: tell the partner who we talk to (begin) and when it is over (end). Gifts run into a conversation too.
function mp_npc_talk_poll(_st) {
    var _n = -1;
    var _m = ANCHOR.get_menu(Menu.Textbox);
    if _m != undefined && _m.driver != undefined && _m.driver.state != ConversationDriverState.Finished && mp_npc_valid(_m.driver.npc_owner) {
        _n = _m.driver.npc_owner;
    }
    if _n >= 0 && !instance_exists(npc_id_to_gm_obj_id(_n)) { _n = -1; } // game messages spoken "by" a villager who is not here (planting, factory check)
    if _n == _st.talk { return; }
    if _n >= 0 && mp_npc_held(_st, _n) { mt_sorter_toast(mt_tr("npc_busy", [mt_partner_name()])); } // SYN-16: the partner talks to it already
    if mp_npc_partner_ok() {
        if _st.talk >= 0 { mp_emit_event({ k: "npt", n: _st.talk, on: 0 }); }
        if _n >= 0 { mp_emit_event({ k: "npt", n: _n, on: 1, x: round(obj_ari.x), y: round(obj_ari.y) }); }
    }
    _st.talk = _n;
}

// "npt" from the partner (MpMutations.gml, mp_apply_player_events). Only bookkeeping here; mp_npc_holds_tick writes through mp_npc_do.
function mp_npc_on_hold(_ev, _pid) {
    var _st = mp_npc_st();
    var _n = _ev[$ "n"];
    if !mt_npc_sync_enabled() || _st.off || NPCS == undefined || !mp_npc_valid(_n) { return; }
    try {
        var _i = mp_npc_hold_index(_st, _n);
        if _ev[$ "on"] != 1 {
            if _i >= 0 { _st.holds[_i].over = true; mp_npc_holds_tick(_st); }
        } else if mp_npc_scene() || _st.talk == _n {
            return; // a scene owns it, or we talk to it ourselves
        } else if _i >= 0 {
            _st.holds[_i].ends = current_time() + MP_NPC_HOLD_MS;
        } else {
            var _sx = _ev[$ "x"], _sy = _ev[$ "y"]; // the speaker's spot only turns the villager: anything but numbers faces it the default way
            array_push(_st.holds, { n: _n, ends: current_time() + MP_NPC_HOLD_MS, sx: is_real(_sx) ? _sx : 0, sy: is_real(_sy) ? _sy : 0, dummy: false, over: false });
            _st.n_hold++;
            mp_npc_holds_tick(_st);
        }
    } catch (_e) { mp_npc_fail(_st, _e); }
}

// A held villager with an instance here stands (Dummy state: it cannot be talked to a second time) and faces the speaker;
// one that is only data (another room) gets no brain tick, so it stays where the talk found it. RAUS, REIN, SPIEL: not now.
function mp_npc_hold_apply(_h, _ph) {
    if _ph != MP_NPC_WEG && _ph != MP_NPC_RAUM && _ph != MP_NPC_HALT { return false; }
    var _npc = NPCS[_h.n];
    _npc.brain.ticks_until_run = max(_npc.brain.ticks_until_run, 30);
    if _ph != MP_NPC_RAUM { return true; }
    var _in = instance_find(npc_id_to_gm_obj_id(_h.n), 0);
    _h.anim = _npc.animation;  _h.card = _npc.cardinality; // Dummy.start sets idle or sit; the release puts these back
    _in.fsm.blackboard.set("dummy_exit_condition", DummyExitCondition.Never);
    _in.fsm.change_state_instant(NpcState.Dummy);
    _in.move_spd.set_zero();
    _h.dummy = true;
    _npc.set_cardinality(angle_to_cardinal(point_direction(_in.x, _in.y, _h.sx, _h.sy)));
    return true;
}

// Let go of a villager we held: back to walking where it was going. Its data left the room meanwhile: it goes, like the game's walk-out.
function mp_npc_release(_h, _ph) {
    var _npc = NPCS[_h.n];
    _npc.brain.ticks_until_run = 0;
    if !_h.dummy { return; }
    var _obj = npc_id_to_gm_obj_id(_h.n);
    if _ph == MP_NPC_RAUS { mp_npc_drop(_obj); return; }
    if _ph != MP_NPC_HALT { return; }
    if _h[$ "anim"] != undefined { _npc.set_animation(_h.anim); _npc.set_cardinality(_h.card); }
    instance_find(_obj, 0).fsm.change_state(_npc.itinerary != undefined ? NpcState.Pathfinding : NpcState.Default);
}

function mp_npc_holds_tick(_st) {
    var _now = current_time();
    for (var _i = array_length(_st.holds) - 1; _i >= 0; _i--) {
        var _h = _st.holds[_i];
        if _h.over || _now > _h.ends || _st.talk == _h.n {
            mp_npc_do(_st, _h.n, MP_NPC_OP_RELEASE, _h);
            array_delete(_st.holds, _i, 1);
        } else {
            mp_npc_do(_st, _h.n, MP_NPC_OP_HOLD, _h);
        }
    }
}

// ---- tick, stop, reset -----------------------------------------------------------------------------------------------

// Every sync tick, before the state is written (mp_tick).
function mp_npc_tick() {
    var _st = mp_npc_st();
    var _p  = global.mp_partner;
    if !mt_npc_sync_enabled() || _st.off || _p == undefined || NPCS == undefined || !instance_exists(obj_ari) || mp_npc_scene() {
        if _st.live { mp_npc_stop(_st, !mp_npc_scene()); }
        return;
    }
    _st.live = true;
    try {
        mp_npc_talk_poll(_st);
        mp_npc_holds_tick(_st);
        if mp_is_host() { mp_npc_host_tick(_st, _p); }
        else if _p[$ "whost"] == true { mp_npc_join_tick(_st, _p); }
    } catch (_e) { mp_npc_fail(_st, _e); }
}

// Partner gone, a scene on, the switch off: holds are let go now (W5: a held villager would stand mute in Dummy otherwise). Following ends
// with the last sample written at the next open frame (mp_npc_pend_tick), except in a scene: MIST places them itself (_write false).
// The next pairing starts from nothing (new token, full list).
function mp_npc_stop(_st, _write) {
    try {
        if NPCS != undefined {
            for (var _i = 0; _i < array_length(_st.holds); _i++) { mp_npc_do(_st, _st.holds[_i].n, MP_NPC_OP_RELEASE, _st.holds[_i]); }
            mp_npc_follow_end(_st, _write);
        }
    } catch (_e) { show_debug_message("[MT] npc stop failed: " + string(_e)); }
    if !_write { var _g = mp_npc_g(); _g.pend = array_create(NpcId.LEN, undefined); _g.npend = 0; } // W5: ends queued before the scene must not write after it
    _st.holds = [];
    _st.talk  = -1;
    _st.live  = false;
    mp_npc_clear(_st);
}

// Role off (MpBoot.gml), every frame: stop once when something was running, then the ends of following still to be written.
function mp_npc_off() {
    var _st = global[$ "mp_npc"];
    if _st != undefined && _st.live { mp_npc_stop(_st, true); }
    mp_npc_pend_tick();
}

// New event stream (mp_events_reset): a new pairing starts from nothing.
function mp_npc_reset() {
    var _st = global[$ "mp_npc"];
    if _st != undefined { mp_npc_stop(_st, true); }
    global.mp_npc = undefined;
}

// Part of the signature of out.json (mp_write_state): a write is due when the host has new rows or probes, or the joiner acknowledged rows.
function mp_npc_sig() {
    var _st = global[$ "mp_npc"];
    return (_st == undefined || !_st.live) ? 0 : _st.sv;
}

// ---- S: schedule state, host to joiner ------------------------------------------------------------------------------
// out.json "ns": [token, rows]; row [q, i, loc, x, y, arrived 0|1, schedule name or 0 (= as before), dyn_index (only when there is one)].
// Rows stay in the list until the joiner acknowledges them with "nk": [token, highest q applied]. A newer row of the same villager
// replaces the older one, so the list never holds more than one row per villager (34 at most). Without "nk" nothing is sent at all.
// A token belongs to one host day (R9): a new day is a new session with a full list.

function mp_npc_row(_st, _i, _all) {
    var _lp = NPCS[_i].location_position;
    if _lp == undefined { return; } // not placed yet (Npc.gml starts with undefined)
    var _di = is_real(_lp.dyn_index) ? _lp.dyn_index : -1;
    var _ar = T2R.schedule_current_action_has_arrived(_i) ? 1 : 0;
    var _nm = T2R.schedule_name(_i);
    var _c  = _st.cache[_i];
    if !_all && _c != undefined && _c.loc == _lp.location_id && _c.di == _di && _c.ar == _ar && _c.nm == _nm { return; }
    var _row = [++_st.q, _i, _lp.location_id, round(_lp.pos.x), round(_lp.pos.y), _ar, (_all || _c == undefined || _c.nm != _nm) ? _nm : 0];
    if _di >= 0 { array_push(_row, _di); }
    _st.cache[_i] = { loc: _lp.location_id, di: _di, ar: _ar, nm: _nm };
    for (var _k = 0; _k < array_length(_st.out); _k++) { // the older, unacknowledged row of this villager goes; its name must not get lost
        if _st.out[_k][1] != _i { continue; }
        if _row[6] == 0 { _row[6] = _st.out[_k][6]; }
        array_delete(_st.out, _k, 1);
        break;
    }
    array_push(_st.out, _row);
    _st.sv++;
}

function mp_npc_host_tick(_st, _p) {
    var _t0 = get_timer();
    if _st.tok == "" || _st.tcal != CALENDAR.time { // R9: one token per day, rows of the old day go
        _st.tok = mp_random_hex(6);  _st.tcal = CALENDAR.time;
        _st.out = [];  _st.cache = array_create(NpcId.LEN, undefined);  _st.full_at = -MP_NPC_FULL_GAP_MS;
    }
    var _nk = _p[$ "nk"];
    // a partner that does not know this, or on another build (an older one may run the old sync on these rows): nothing to send
    if !is_array(_nk) || array_length(_nk) < 2 || !mp_npc_partner_ok() { _st.ok = false; return; }
    var _now = current_time();
    if _nk[0] != _st.tok { // she has not taken over this session's list yet: all villagers, with names
        _st.ok = false;
        if _now - _st.full_at >= MP_NPC_FULL_GAP_MS {
            _st.full_at = _now;
            for (var _i = 0; _i < NpcId.LEN; _i++) { mp_npc_row(_st, _i, true); }
        }
    } else {
        _st.ok = true;
        var _n = 0;
        while _n < array_length(_st.out) && _st.out[_n][0] <= _nk[1] { _n++; }
        if _n > 0 { array_delete(_st.out, 0, _n); }
        for (var _k = 0; _k < MP_NPC_SCAN; _k++) {
            mp_npc_row(_st, _st.cur, false);
            _st.cur = (_st.cur + 1) % NpcId.LEN;
        }
    }
    mp_npc_probe_tick(_st, _p, _now);
    mp_pf_add("nh", get_timer() - _t0);
}

// Joiner: take the rows over (fresh remote.json only, mp_read_state). Only bookkeeping; mp_npc_join_tick sets what differs.
function mp_npc_ingest(_st, _tok, _rows) {
    if _tok != _st.ktok { // another host session: forget what we had from the old one
        mp_npc_follow_end(_st, true);
        _st.ktok = _tok;  _st.kq = 0;  _st.kpc = -1;
        _st.poffset = undefined; _st.play = undefined; _st.pnow = undefined; _st.pdt = undefined;
        _st.want = array_create(NpcId.LEN, undefined);
    }
    var _top = _st.kq;
    for (var _k = 0; _k < array_length(_rows); _k++) {
        var _r = _rows[_k];
        if !is_array(_r) || array_length(_r) < 7 || _r[0] <= _st.kq || !mp_npc_valid(_r[1]) { continue; }
        var _w = _st.want[_r[1]];
        _st.want[_r[1]] = { q: _r[0], loc: _r[2], x: _r[3], y: _r[4], ar: _r[5], nm: (_r[6] != 0) ? _r[6] : ((_w != undefined) ? _w.nm : 0),
            di: (array_length(_r) > 7) ? _r[7] : undefined, since: -1 };
        _top = max(_top, _r[0]);
    }
    if _top != _st.kq { _st.kq = _top; _st.sv++; } // the acknowledgement goes out with the next write, not at the heartbeat
}

// Ours still walks to the host's goal: not followed, not arrived, same schedule, an instance in the room. It arrives by itself.
function mp_npc_walks(_followed, _arrived, _other_schedule, _inst) {
    return !_followed && _arrived == 0 && !_other_schedule && _inst;
}

// How long a villager of hers that differs from the host's keeps its own way before the sync sets it.
function mp_npc_grace(_shared, _seen, _walks) {
    if _walks { return MP_NPC_GRACE_WALK_MS; } // also with the host in the room: its villager is not here, ours walks out
    if _shared { return MP_NPC_GRACE_SHARED_MS; }
    return _seen ? MP_NPC_GRACE_SEEN_MS : MP_NPC_GRACE_HIDDEN_MS;
}

// How villager _i of hers differs from the host's row _w: dl (another place, not a roommate: a roommate's room comes from its routine, not the
// schedule, each side walks it alone), ar (her arrived flag), dsch (another schedule, or arrived there and not yet here: the host's villager
// is still walking and catches up, nothing to set, never jump back).
function mp_npc_diff(_i, _w) {
    var _lp = NPCS[_i].location_position;
    var _dloc = _lp.location_id != _w.loc || (is_real(_lp.dyn_index) ? _lp.dyn_index : -1) != (is_real(_w.di) ? _w.di : -1);
    var _dl   = _dloc && !NPCS[_i].is_roommate();
    var _ar   = T2R.schedule_current_action_has_arrived(_i) ? 1 : 0;
    return { dl: _dl, ar: _ar, dsch: (_w.nm != 0 && T2R.schedule_name(_i) != _w.nm) || (_ar != _w.ar && (_ar == 0 || _dl)) };
}

// Her villager _i as the game holds it (place, arrival, schedule): the state a place leaves behind, kept in the host's row (_w.sig).
function mp_npc_state_sig(_i) {
    var _lp = NPCS[_i].location_position;
    return string(_lp.location_id) + "|" + string(_lp.dyn_index) + "|" + string(T2R.schedule_current_action_has_arrived(_i)) + "|" + string(T2R.schedule_name(_i));
}

// A place for this host row that left her villager in this very state does not come out better the second time (a villager the game does not
// keep where the host's data has it, e.g. arrived at a point of another room: lab 10, 12.12.2026, 17 sets a second). Set again only when it moves
// on by itself or a new row comes.
function mp_npc_placed_same(_w, _sig) {
    return _w[$ "sig"] != undefined && _w.sig == _sig;
}

function mp_npc_join_tick(_st, _p) {
    if _st.kcal != CALENDAR.time { // her own new day (W6): rows of the old one go, the empty token makes the host send a full list
        if _st.kcal >= 0 {
            mp_npc_follow_end(_st, false);
            var _g0 = mp_npc_g(); _g0.pend = array_create(NpcId.LEN, undefined); _g0.npend = 0; // ends queued last evening must not set this morning
            _st.ktok = "";  _st.kq = 0;  _st.kpc = -1;  _st.sv++;
            _st.want = array_create(NpcId.LEN, undefined);
        }
        _st.kcal = CALENDAR.time;
    }
    if !mp_npc_open(_st) { return; }
    var _g      = mp_npc_g();
    var _now    = current_time();
    var _shared = (_p[$ "location_id"] == CURRENT_LOCATION_ID);
    for (var _k = 0; _k < MP_NPC_SCAN; _k++) {
        var _i = _st.vcur;
        _st.vcur = (_i + 1) % NpcId.LEN;
        var _w = _st.want[_i];
        if _w == undefined || _g.pend[_i] != undefined { continue; }
        if mp_pause_still() { _w.since = -1; continue; } // hers stand still too (MpPause.gml): the time to get there by itself starts after it
        if NPCS[_i].location_position == undefined { continue; }
        var _d = mp_npc_diff(_i, _w);
        var _dl = _d.dl, _ar = _d.ar, _dsch = _d.dsch;
        // R3: a place alone counts only when the host's villager stands (arrived); on the way both walk by time.
        if !_dsch && !(_dl && _w.ar == 1) { _w.since = -1; _g.wait[_i] = -1; continue; }
        if mp_npc_placed_same(_w, mp_npc_state_sig(_i)) { continue; }
        if _w.since < 0 { _w.since = _now; continue; }
        var _seen  = _w.loc == CURRENT_LOCATION_ID || instance_exists(npc_id_to_gm_obj_id(_i));
        // same schedule, ours has not arrived and walks here: the host's data simulation was just faster (lab 10, 12.12.2026: dropped after 18 s)
        var _walks = mp_npc_walks(_st.fol[_i] != undefined, _ar, _w.nm != 0 && T2R.schedule_name(_i) != _w.nm, instance_exists(npc_id_to_gm_obj_id(_i)));
        var _grace = mp_npc_grace(_shared, _seen, _walks);
        if _now - _w.since < _grace { continue; }
        if mp_npc_do(_st, _i, MP_NPC_OP_PLACE, _w) { // held: refused, applied once that ends (R7); followed: schedule as state (R7a)
            _w.since = -1;
            if _st.fol[_i] == undefined { _w.sig = mp_npc_state_sig(_i); } // not R7a: that one only takes the state, the place itself comes when the following ends
            _st.n_adopt++;
            mp_pf_add("nd", 1);
        }
    }
}

// ---- P: positions in the shared room, host to joiner ------------------------------------------------------------------
// out.json "np": [token, host's room, probes]; probe [counter, full 0|1, rows, room, clock, interior]; row [i, x, y, cardinal] and the animation name
// when it changed. Probes come every MP_NPC_PROBE_MS, only with villagers that moved or changed; the last two ride along for
// MP_NPC_PROBE_KEEP_MS. Only villagers whose data is in the room and that walk or stand (no Dummy but our own hold): a door wait or a
// walk in or out stands on a door or outside the room, nowhere a path may start (R4, W1).

function mp_npc_probe_one(_st, _rows, _full, _i, _x, _y, _me) {
    var _rx = round(_x * 4) / 4;
    var _ry = round(_y * 4) / 4;
    var _c  = _me.cardinality;
    var _an = _me.animation;
    var _l  = _st.plast[_i];
    if !_full && _l != undefined && _l.x == _rx && _l.y == _ry && _l.c == _c && _l.an == _an { return; }
    var _row = [_i, _rx, _ry, _c];
    if _full || _l == undefined || _l.an != _an { array_push(_row, _an); }
    _st.plast[_i] = { x: _rx, y: _ry, c: _c, an: _an };
    array_push(_rows, _row);
}

// A villager sent before (in plast) that is not among _ids (npc ids that may be sent now): it went into a door's walk or out of the room.
function mp_npc_probe_gone(_plast, _ids) {
    var _in = array_create(NpcId.LEN, false);
    for (var _k = 0; _k < array_length(_ids); _k++) { _in[_ids[_k]] = true; }
    for (var _i = 0; _i < NpcId.LEN; _i++) { if _plast[_i] != undefined && !_in[_i] { return true; } }
    return false;
}

function mp_npc_probe_tick(_st, _p, _now) {
    while array_length(_st.np) > 0 && _now - _st.npat[0] > MP_NPC_PROBE_KEEP_MS { array_delete(_st.np, 0, 1); array_delete(_st.npat, 0, 1); }
    var _room = CURRENT_LOCATION_ID;
    var _di = CURRENT_DYN_INDEX ?? -1;
    if !_st.ok || _p[$ "location_id"] != _room || (_p[$ "di"] ?? -1) != _di { _st.proom = -1; return; }
    var _full = (_st.proom != _room) || (_st.proom_di != _di) || (_now - _st.pfull_at >= MP_NPC_PROBE_FULL_MS);
    if !_full && _now - _st.probe_at < MP_NPC_PROBE_MS { return; }
    _st.probe_at = _now;
    var _ins = [];
    var _ids = [];
    with (par_NPC) {
        if me.location_position.location_id == _room && (me.location_position.dyn_index ?? -1) == _di
            && (fsm.current_state_id() != NpcState.Dummy || mp_npc_held(_st, npc_id)) {
            array_push(_ins, id);
            array_push(_ids, npc_id);
        }
    }
    // one that went (a door, the walk out) ends her following now, not at the next full probe: up to 4 s at the door before (lab 10, 12.12.2026)
    if !_full && mp_npc_probe_gone(_st.plast, _ids) { _full = true; }
    if _full { _st.pfull_at = _now; _st.proom = _room; _st.proom_di = _di; _st.plast = array_create(NpcId.LEN, undefined); }
    var _rows = [];
    for (var _k = 0; _k < array_length(_ins); _k++) {
        with (_ins[_k]) { mp_npc_probe_one(_st, _rows, _full, npc_id, x, y, me); }
    }
    if array_length(_rows) == 0 && !_full { return; }
    array_push(_st.np, [++_st.pc, _full ? 1 : 0, _rows, _room, _now, _di]);
    array_push(_st.npat, _now);
    if array_length(_st.np) > 2 { array_delete(_st.np, 0, 1); array_delete(_st.npat, 0, 1); }
    _st.sv++;
}

// Joiner: the probes of a fresh remote.json. Only for the session whose list we hold (the host's token), only probes of her room.
// Only bookkeeping: following and its end are written in mp_npc_frame and mp_npc_pend_tick.
function mp_npc_ingest_p(_st, _np) {
    if _np[0] != _st.ktok { return; }
    _st.ploc = _np[1];
    if _st.ploc != CURRENT_LOCATION_ID { mp_npc_follow_end(_st, true); return; }
    var _now = current_time();
    var _probes = _np[2];
    if array_length(_probes) == 0 { return; }
    var _latest = _probes[array_length(_probes) - 1];
    if is_array(_latest) && array_length(_latest) >= 5 && _latest[0] > _st.kpc && mt_is_number(_latest[4]) {
        var _offset = _now - _latest[4];
        if _st.poffset == undefined {
            _st.poffset = _offset;
        } else {
            _st.poffset += clamp(_offset - _st.poffset, -8, 2);
        }
    }
    for (var _k = 0; _k < array_length(_probes); _k++) {
        var _pr = _probes[_k];
        if !is_array(_pr) || array_length(_pr) < 3 || _pr[0] <= _st.kpc { continue; }
        _st.kpc = _pr[0];
        var _room = (array_length(_pr) > 3) ? _pr[3] : _np[1];
        var _di = array_length(_pr) > 5 ? _pr[5] : -1;
        if _room != CURRENT_LOCATION_ID || _di != (CURRENT_DYN_INDEX ?? -1) { continue; } // W4: a probe from the room before
        var _at = array_length(_pr) > 4 && mt_is_number(_pr[4]) ? _pr[4] : _now - (array_length(_probes) - 1 - _k) * MP_NPC_PROBE_MS;
        _st.pat = _now;
        var _seen = (_pr[1] == 1) ? array_create(NpcId.LEN, false) : undefined;
        for (var _j = 0; _j < array_length(_pr[2]); _j++) {
            var _r = _pr[2][_j];
            if !mp_npc_probe_ok(_r) {
                if is_array(_r) && array_length(_r) > 0 && mp_npc_valid(_r[0]) { mp_npc_guard(mp_npc_g(), _r[0], "partner value the game cannot take"); }
                continue;
            }
            if _seen != undefined { _seen[_r[0]] = true; }
            if !mp_npc_spot_ok(_r[1], _r[2]) { mp_npc_guard(mp_npc_g(), _r[0], "sample on a door/edge/off-grid spot ignored"); continue; }
            // Not onto a cell the game counts as taken (the host's villager walking into a door niche): ours waits on its last free sample.
            // An end without a write would leave the data there, and a walk from it ends the game (par_NPC.gml:503, lab S33a S8).
            // Only counted: a villager standing on such a cell sends it with every probe.
            if PATHFINDING.get_local_position_is_taken(_r[1] div 8, _r[2] div 8) { mp_npc_note(mp_npc_g(), "sample on a taken cell ignored"); continue; }
            // Nor onto a cell with no way to its goal: the write would leave the data on a spot the walk cannot start from (B-10, SYN-15).
            if !mp_npc_sample_path_ok(_st, _r[0], _r[1], _r[2]) { mp_npc_guard(mp_npc_g(), _r[0], "sample without a way to the goal ignored"); continue; }
            var _f = _st.fol[_r[0]];
            if _f == undefined {
                _f = { ax: _r[1], ay: _r[2], bx: _r[1], by: _r[2], gl: false, an: undefined, iid: -1, loc: _room, di: _di, samples: [] };
                _st.fol[_r[0]] = _f;
                _st.nfol++;
            }
            var _an = array_length(_r) > 4 ? _r[4] : _f.an;
            if mp_npc_sample_add(_f.samples, { t: _at, x: _r[1], y: _r[2], c: _r[3], an: _an }) {
                _f.bx = _r[1]; _f.by = _r[2]; _f.an = _an;
            }
        }
        if _seen != undefined { // a full probe: whoever it does not list is not in the room any more
            for (var _i = 0; _i < NpcId.LEN; _i++) { if _st.fol[_i] != undefined && !_seen[_i] { mp_npc_unfollow(_st, _i, true); } }
        }
    }
}

function mp_npc_sample_add(_samples, _sample) {
    var _n = array_length(_samples);
    if _n > 0 && _sample.t <= _samples[_n - 1].t { return false; }
    if _n >= MP_NPC_PLAYBACK_ROWS { array_delete(_samples, 0, 1); }
    array_push(_samples, _sample);
    return true;
}

// _win: how far before sample b the walk from a starts (default two probes); slower rows (fish, 500 ms) pass theirs.
// Animation and facing come from b while the way to it is walked (a walk start is one row with the new pose, AP-59), z is lerped when both carry it.
function mp_npc_sample_play(_samples, _now, _win = undefined) {
    while (array_length(_samples) > 1 && _samples[1].t <= _now) { array_delete(_samples, 0, 1); }
    var _a = _samples[0];
    if array_length(_samples) == 1 || _a.t >= _now { return _a; }
    var _b = _samples[1];
    var _gap = point_distance(_a.x, _a.y, _b.x, _b.y);
    if _gap > MP_NPC_SNAP_PX { return _a; } // a real relocation: hold until its frame
    // The host sends changes only. A long pause before the next change must
    // not make a villager walk gradually throughout that whole pause.
    var _start = max(_a.t, _b.t - (_win ?? 2 * MP_NPC_PROBE_MS));
    if _now <= _start { return _a; }
    var _t = (_now - _start) / (_b.t - _start);
    var _mv = _gap >= 0.5; // moving: the new pose shows from the first step, not after the last
    var _z = (_a[$ "z"] == undefined || _b[$ "z"] == undefined) ? _a[$ "z"] : lerp(_a.z, _b.z, _t);
    return { x: lerp(_a.x, _b.x, _t), y: lerp(_a.y, _b.y, _t), z: _z, c: _mv ? _b.c : _a.c, an: _mv ? _b[$ "an"] : _a[$ "an"], tx: _a[$ "tx"], ty: _a[$ "ty"], ti: _a[$ "ti"] }; // tx, ty, ti: the livestock's toy (MpMutations.gml), the partner pet's frame (MpPet.gml)
}

// Joiner, from mp_read_state: what the host's fresh state brings. Only on the host's calendar day (W6, like the clock in MpManager.gml).
function mp_npc_apply(_fresh) {
    var _st = global[$ "mp_npc"];
    var _p  = global.mp_partner;
    if !_fresh || _st == undefined || !_st.live || mp_is_host() || _p == undefined || _p[$ "whost"] != true || mp_npc_scene() { return; }
    if _p[$ "cal"] != CALENDAR.time { return; }
    var _t0 = get_timer();
    try {
        var _ns = _p[$ "ns"];
        if is_array(_ns) && array_length(_ns) == 2 && is_array(_ns[1]) { mp_npc_ingest(_st, _ns[0], _ns[1]); }
        var _np = _p[$ "np"];
        if is_array(_np) && array_length(_np) == 3 && is_array(_np[2]) { mp_npc_ingest_p(_st, _np); }
    } catch (_e) { mp_npc_fail(_st, _e); }
    mp_pf_add("na", get_timer() - _t0);
}

// ---- following, every frame (joiner) ----------------------------------------------------------------------------------

// Following of _i is over, nothing written.
function mp_npc_forget(_st, _i) {
    _st.pk[_i] = undefined;
    var _f = _st.fol[_i];
    if _f == undefined { return; }
    if _f[$ "still"] == true && instance_exists(npc_id_to_gm_obj_id(_i)) { instance_find(npc_id_to_gm_obj_id(_i), 0).anim_speed = 1; } // stood for a pause (mp_npc_legs)
    _st.fol[_i] = undefined;
    _st.nfol--;
}

// Following of _i is over. _write: its end is written at the next open frame (mp_npc_pend_tick: last sample, or placed like the game);
// otherwise only forgotten (her room change W4, a scene W5, her new day).
function mp_npc_unfollow(_st, _i, _write) {
    var _f = _st.fol[_i];
    if _f == undefined { return; }
    mp_npc_forget(_st, _i);
    if !_write { return; }
    var _g = mp_npc_g();
    if _g.pend[_i] == undefined { _g.npend++; }
    _g.pend[_i] = _f;
}

function mp_npc_follow_end(_st, _write) {
    if _st.nfol <= 0 { return; }
    for (var _i = 0; _i < NpcId.LEN; _i++) { mp_npc_unfollow(_st, _i, _write); }
    _st.nfol = 0;
}

// R5: the end of following of _i, written at an open frame. Standing here: on the host's last sample (instance and data, so no "Database
// mismatch"); gone with its own walk: nothing; gone without a path (we took it): placed like the game; walking in or out: placed after
// MP_NPC_WAIT_FRAMES.
// Runs also after the sync stopped (W5).
function mp_npc_pend_tick() {
    var _g = mp_npc_g();
    if _g.npend <= 0 || NPCS == undefined || mp_pause_still() { return; } // held: a write would start the brain (mp_npc_setpos)
    var _st = mp_npc_st();
    if !mp_npc_open(_st) { return; }
    try {
        for (var _i = 0; _i < NpcId.LEN; _i++) {
            var _f = _g.pend[_i];
            if _f == undefined { continue; }
            var _ph   = mp_npc_phase(_st, _i);
            var _done = (_ph == MP_NPC_HALT || _ph == MP_NPC_SPIEL);
            if _ph == MP_NPC_RAUM { _done = mp_npc_do(_st, _i, MP_NPC_OP_SETPOS, _f); }
            if _ph == MP_NPC_WEG && NPCS[_i].itinerary != undefined { _done = true; }
            if !_done { // the sample is no good or the walk was ours: placed like the game, with the host's row if any (RAUS/REIN: after the wait)
                _done = mp_npc_do(_st, _i, MP_NPC_OP_PLACE, _st.live ? _st.want[_i] : undefined);
            }
            if _done { _g.pend[_i] = undefined; _g.npend--; }
        }
    } catch (_e) { _g.pend = array_create(NpcId.LEN, undefined); _g.npend = 0; mp_npc_fail(_st, _e); }
}

function mp_npc_setpos(_i, _f) {
    var _npc = NPCS[_i];
    var _in  = instance_find(npc_id_to_gm_obj_id(_i), 0);
    _npc.location_position.pos.x = _f.bx;  _npc.location_position.pos.y = _f.by; // the brain starts from the host's last sample
    _in.x = _f.bx;  _in.y = _f.by;  _in.position.x = _f.bx;  _in.position.y = _f.by; // and the instance with it (PathfindingUtils.gml:7)
    _in.pathfinding_agent.clear_all_reservations();
    // The brain's next walk starts at this spot: the distance our own walk had covered before the following must not carry over, or the
    // new path snaps the instance that far along (PathfindingUtils.gml:52, lab 10: 189 and 482 px 40 ms after the end, 12.12.2026).
    _npc.simulated_distance_traveled = 0;
    _npc.brain.ticks_until_run = 0;
}

// The straight way from (_ax, _ay) to (_x, _y), _d long, runs over free cells only: on the room's grid and not collideable (no wall, no
// furniture, as the game's check_collision, Collision.gml:12-16), else it is no way to slide along. Its own cell and the target's are
// no wall (a villager that sits on a chair).
function mp_npc_glide_free(_ax, _ay, _x, _y, _d) {
    var _n = ceil(_d / MP_NPC_GLIDE_PX);
    var _from = GRID.try_node_index_for_room_position(_ax, _ay);
    var _to = GRID.try_node_index_for_room_position(_x, _y);
    for (var _k = 1; _k < _n; _k++) {
        var _ni = GRID.try_node_index_for_room_position(lerp(_ax, _x, _k / _n), lerp(_ay, _y, _k / _n));
        if _ni == undefined || (_ni != _from && _ni != _to && GRID.node_collideable[_ni]) { return false; }
    }
    return true;
}

// One frame towards (_x, _y) from where the villager was written last: exact when the gap is a frame's walk, in steps of
// MP_NPC_GLIDE_PX up to MP_NPC_GLIDE_MAX_PX, past that, or when the way is not free, at once. Her villager and the host's stand apart when the host comes into the room
// (the host's room had been data only), and a jump of that gap was the glitch. _free true: the way was free at the start, the host's spot
// has moved on since (a corner turned): it is not asked again, or the glide would end in a jump of what is left.
function mp_npc_glide(_ax, _ay, _x, _y, _free = false) {
    var _d = point_distance(_ax, _ay, _x, _y);
    if _d <= MP_NPC_GLIDE_PX || _d > MP_NPC_GLIDE_MAX_PX || (!_free && !mp_npc_glide_free(_ax, _ay, _x, _y, _d)) { return [_x, _y]; }
    return [_ax + (_x - _ax) * MP_NPC_GLIDE_PX / _d, _ay + (_y - _ay) * MP_NPC_GLIDE_PX / _d];
}

// One frame of the glide of followed villager _f towards the host's spot _pose: where it is written next. The way is asked at the first
// frame only (_f.glf set once a step was taken), a step off the grid arrives instead, and arriving ends the glide.
function mp_npc_glide_step(_f, _pose) {
    var _gl = mp_npc_glide(_f.ax, _f.ay, _pose.x, _pose.y, _f.glf);
    if GRID.try_node_index_for_room_position(_gl[0], _gl[1]) == undefined { _gl = [_pose.x, _pose.y]; }
    if _gl[0] == _pose.x && _gl[1] == _pose.y { _f.gl = false; } else { _f.glf = true; }
    return _gl;
}

// The legs of followed villager _f: they stand with it while the shared clock is held (MpPause.gml mp_still_legs). A kiss sets its own speed.
function mp_npc_legs(_f, _in, _moved) {
    if _in[$ "kissing"] == true { _f.still = false; return; }
    var _was = _f[$ "still"] == true;
    _f.still = mp_still_legs(_was, _moved, mp_pause_still());
    if _f.still { _in.anim_speed = 0; } else if _was { _in.anim_speed = 1; }
}

// The host's villager _i: our instance stands where the host's does (smoothed), looks where it looks and shows its animation. Our own
// walking is stopped before it starts: a villager that begins to path-find, or is about to (the state changes at the next tick, the
// itinerary must not be gone by then), is put back to Default, its itinerary dropped. The brain lock is not a guard (G10); the data
// position is: only host samples in this room, never a door or edge (R8). Only in RAUM (mp_npc_do): a walk in finishes by itself.
function mp_npc_follow_one(_st, _f, _in, _npc) {
    if _f.iid != _in.id {
        _f.iid = _in.id;  _f.ax = _in.x;  _f.ay = _in.y;  _f.gl = true;  _f.glf = false; // from where hers stands, towards the host's (mp_npc_glide)
        _npc.simulated_distance_traveled = 0; // the brain's next path starts from the data: no walked distance of ours from before (see mp_npc_setpos)
        // R10: out of its walk the way the game takes a villager out (npcs_time_jump, schedule swap), not only the path dropped: a brain
        // left inside its walk without a path logs "lost our path" once its instance is gone (her room change, lab 06.12.2026 S3) or
        // waits for an arrival that never comes; locked below, it starts over from the data when the following ends.
        interrupt_npc(_npc);
        _npc.brain.blackboard.set("instance", _in.id); // interrupt clears the blackboard; without its instance the brain walks the data out of the room (lab W4 crash, josephine)
        _in.pathfinding_agent.clear_all_reservations();
        if !_npc.is_roommate() { _npc.activity_handler.reset(); } // R8, G8: no activity of ours pulls the brain while we follow; a roommate keeps its routine (only the game sets it)
    }
    if _npc.itinerary != undefined {
        // The brain planned a walk while the villager's own step was held (mp_still_fsm, the frame a talk of the host ends): the state is not
        // Pathfinding, so the check below does not see it, and the brain would wait for an arrival for good (KERN-19 run 25, "lost our path").
        interrupt_npc(_npc);
        _npc.brain.blackboard.set("instance", _in.id);
    }
    _npc.brain.ticks_until_run = max(_npc.brain.ticks_until_run, 30);
    if _in.fsm.check_state_inclusive(NpcState.Pathfinding) {
        // R10 also here: the brain started a walk past the lock (G10, L-N5). Out of it again, or the itinerary dropped below leaves
        // it inside a walk without a path: "lost our path" once her room change forgets the following (lab 5 S8, 8:02pm).
        interrupt_npc(_npc);
        _npc.brain.blackboard.set("instance", _in.id);
        _in.fsm.change_state_instant(NpcState.Default);
        _in.anim_speed = 1; // a block that was waiting left it at 0
        _st.n_reset++;
        mp_pf_add("nr", 1);
    }
    var _pose = mp_npc_sample_play(_f.samples, _st.play);
    // The segment can cut a corner between two valid probes. Hold the last written position until the host's path comes back onto the grid
    // and off cells the game counts as taken: an end without a write leaves the data there, and a walk from a taken cell ends the game
    // (par_NPC.gml:503 "failed to build fallback path", lab S33a S8).
    if GRID.try_node_index_for_room_position(_pose.x, _pose.y) == undefined || PATHFINDING.get_local_position_is_taken(_pose.x div 8, _pose.y div 8) {
        mp_npc_note(mp_npc_g(), "glide off the grid or on a taken cell: held");
        mp_npc_legs(_f, _in, false);
        return;
    }
    // only the first frames glide: later gaps between host samples are the host's own relocations (MP_NPC_SNAP_PX), taken at once
    var _gl = _f.gl ? mp_npc_glide_step(_f, _pose) : [_pose.x, _pose.y];
    // a step onto a taken cell (another villager on the way) ends the glide like a blocked way: set at once onto the checked spot
    if _f.gl && PATHFINDING.get_local_position_is_taken(_gl[0] div 8, _gl[1] div 8) { _f.gl = false; _gl = [_pose.x, _pose.y]; }
    mp_npc_legs(_f, _in, _gl[0] != _f.ax || _gl[1] != _f.ay);
    _f.ax = _gl[0]; _f.ay = _gl[1];
    // R11 (G2): data and instance on the same spot in every frame, so an end of following that writes nothing (scene, her room or day)
    // leaves no "Database mismatch" (PathfindingUtils.gml:8, more than 1.4 px apart) for the brain's next path (lab S11 josephine).
    // The spot lies between two host samples less than MP_NPC_SNAP_PX apart, on the host villager's walk; in the first frames (gl) on the way there.
    _in.x = _f.ax;  _in.y = _f.ay;
    _in.position.x = _f.ax;  _in.position.y = _f.ay;
    _npc.location_position.pos.x = _f.ax;  _npc.location_position.pos.y = _f.ay;
    if _pose.c != _npc.cardinality { _npc.set_cardinality(_pose.c); }
    if _pose.an != undefined && _pose.an != _npc.animation { _npc.animation = _pose.an; _in.update_animation(); }
}

// The playback clock, once a frame: on by the smoothed frame time, not the raw one. The game's step clock comes unevenly (33 ms, then
// 3 ms) while the host's villagers move the same each frame; the raw clock made ours stand one frame and step double the next, about
// four times a second (lab 10, 12.12.2026). Pulled towards the wall clock by MP_NPC_PLAY_PULL_MS a frame, set at once past
// MP_NPC_PLAY_SNAP_MS, never back.
function mp_npc_play_tick(_st, _now) {
    var _at = _now - (_st.poffset ?? 0) - MP_NPC_PLAYBACK_MS;
    var _dt = (_st.pnow == undefined) ? MP_NPC_PLAY_FRAME_MS : clamp(_now - _st.pnow, 0, MP_NPC_PLAY_SNAP_MS);
    _st.pnow = _now;
    _st.pdt = (_st.pdt == undefined) ? _dt : lerp(_st.pdt, _dt, MP_NPC_PLAY_EASE);
    if _st.play == undefined || abs(_at - _st.play) > MP_NPC_PLAY_SNAP_MS { _st.play = max(_st.play ?? _at, _at); return; }
    var _next = _st.play + _st.pdt;
    _st.play = max(_st.play, _next + clamp(_at - _next, -MP_NPC_PLAY_PULL_MS, MP_NPC_PLAY_PULL_MS));
}

// Every frame (MpBoot.gml).
// The joiner's invariant (S07 AP24, spike K3), every frame before the game's step: an instance in this room whose villager data is in
// another room is never a state the game itself makes in Default (its brain would build a path from the wrong room: "Location database
// mismatch") nor in Pathfinding for longer than the trap teleport's fade (59 frames; PathfindingSubTree.gml:35-57). Dummy (the walk
// out), a fading instance (image_alpha < 1), other states (a talk) and scenes are left alone. Healed as K3 says: state Default,
// itinerary undefined, instance destroyed; the sync places the villager again from the host's row. Counted by state and by who wrote
// last (mp_npc_do, op number, or the game itself when no write of ours lies within MP_NPC_WHO_FRAMES).
function mp_npc_inv(_g) {
    if NPCS == undefined || mp_npc_scene() || game_paused() || mp_pause_still() { return; } // paused or held: the game's trap does not count either, so neither do we
    var _t0 = get_timer();
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _obj = npc_id_to_gm_obj_id(_i);
        var _lp = NPCS[_i].location_position;
        if !instance_exists(_obj) || _lp == undefined || _lp.location_id == CURRENT_LOCATION_ID { _g.inv[_i] = -1; continue; }
        var _in = instance_find(_obj, 0);
        var _sid = _in.fsm.current_state_id();
        if _in.image_alpha < 1 || (_sid != NpcState.Default && _sid != NpcState.Pathfinding) { _g.inv[_i] = -1; continue; }
        if _sid == NpcState.Pathfinding {
            _g.inv[_i] = max(_g.inv[_i], 0) + 1;
            if _g.inv[_i] <= MP_NPC_TRAP_FRAMES { continue; }
        }
        var _mine = _g.fr - _g.lwf[_i] <= MP_NPC_WHO_FRAMES;
        _g.inv_n++;
        if _sid == NpcState.Default { _g.inv_def++; } else { _g.inv_pf++; }
        if _mine { _g.inv_op++; } else { _g.inv_game++; }
        _g.inv_last = format("{NpcId} {} data {} here {} writer {}", _i, _sid == NpcState.Default ? "default" : "path-finding", _lp.location_id, CURRENT_LOCATION_ID,
            _mine ? "op " + string(_g.lw[_i]) : "game");
        show_debug_message("[MT] npc inv: " + _g.inv_last);
        with (_in) { fsm.change_state_instant(NpcState.Default); }
        // Out of its walk as in mp_npc_follow_one, not only the path dropped, or the brain logs "we lost our path" (PathfindingSubTree.gml). No "instance"
        // put back: this one goes in the next line, and its clean-up (par_NPC.gml) sets the key to undefined.
        interrupt_npc(NPCS[_i]);
        instance_destroy(_in);
        _g.inv[_i] = -1;
    }
    mp_job_done("f_npcinv", _t0);
}

function mp_npc_frame() {
    var _g  = mp_npc_g();
    var _st = global[$ "mp_npc"];
    if mp_npc_open(_st) { if !mp_pause_still() { _g.fr++; } } else if _g.chk { mp_lab_npc_shut_count(_g, _st); }
    // a room change (the 2:00 pass-out) ends a talk between two sync ticks: let the partner go now, not a tick later (S8/S9 round 3)
    if _st != undefined && _st.live && _st.talk >= 0 && !instance_exists(npc_id_to_gm_obj_id(_st.talk)) {
        try { mp_npc_talk_poll(_st); } catch (_e) { mp_npc_fail(_st, _e); }
    }
    mp_npc_pend_tick();
    if mt_role() != "off" && !mp_is_host() {
        try { mp_npc_inv(_g); } catch (_e) { show_debug_message("[MT] npc inv failed: " + string(_e)); if _st != undefined { mp_npc_fail(_st, _e); } }
    }
    if _st == undefined || !_st.live || mp_is_host() { if _g.chk { mp_npc_check(_st, _g); } return; }
    var _now = current_time();
    var _di = CURRENT_DYN_INDEX ?? -1;
    if _st.room != CURRENT_LOCATION_ID || _st.room_di != _di {
        mp_npc_follow_end(_st, false);
        _st.room = CURRENT_LOCATION_ID;
        _st.room_di = _di;
        _st.play = undefined; _st.pnow = undefined; _st.pdt = undefined;
    }
    if _st.nfol > 0 && !mp_npc_scene() { // W5: in a scene only forgetting (mp_npc_stop), no ends queued
        var _p = global.mp_partner; // the host left this room: nobody drives the villagers any more, they must not stand still for the 8 s of "no probe"
        if _p == undefined || _p[$ "location_id"] != CURRENT_LOCATION_ID || (_p[$ "di"] ?? -1) != _di || _st.ploc != CURRENT_LOCATION_ID || _now - _st.pat > MP_NPC_PROBE_LOST_MS {
            mp_npc_follow_end(_st, true);
        }
    }
    if game_paused() { _st.shut = true; } // the host's villagers may go on behind a menu of hers
    if _st.nfol > 0 && mp_npc_open(_st) {
        var _t0 = get_timer();
        var _back = _st[$ "shut"] == true;
        _st.shut = false;
        mp_npc_play_tick(_st, _now);
        try {
            for (var _i = 0; _i < NpcId.LEN; _i++) {
                var _f = _st.fol[_i];
                if _f == undefined { continue; }
                if _back { _f.gl = true; _f.glf = false; } // her menu closed: over the gap like at the start of following, no jump
                var _ph = mp_npc_phase(_st, _i);
                if _ph == MP_NPC_RAUS { mp_npc_forget(_st, _i); _st.n_out++; continue; } // walking out on its own: the game leads, its path stays
                if _ph == MP_NPC_RAUM { mp_npc_do(_st, _i, MP_NPC_OP_FOLLOW, _f); } // REIN finishes by itself (no E22), HALT/SPIEL are not ours
            }
        } catch (_e) { mp_npc_fail(_st, _e); }
        mp_pf_add("nw", get_timer() - _t0);
    }
    if _g.chk { mp_npc_check(_st, _g); }
}

// ---- out.json ---------------------------------------------------------------------------------------------------------

// Into every state we write (mp_out_fill): the host's rows and probes, the joiner's acknowledgement. Nothing while the sync is not live.
function mp_npc_fill(_s) {
    struct_remove(_s, "ns");
    struct_remove(_s, "np");
    struct_remove(_s, "nk");
    var _st = global[$ "mp_npc"];
    if _st == undefined || !_st.live { return; }
    if !mp_is_host() { _s.nk = [_st.ktok, _st.kq]; return; }
    if array_length(_st.out) > 0 { _s.ns = [_st.tok, _st.out]; }
    if array_length(_st.np) > 0 { _s.np = [_st.tok, _st.proom, _st.np]; }
    if (_s[$ "ns"] != undefined || _s[$ "np"] != undefined) && ++_st.nb_n % 10 == 0 { // one write in ten: what these fields cost in bytes
        mp_pf_add("nb", string_byte_length(json_stringify([_s[$ "ns"], _s[$ "np"]])));
    }
}

// ---- lab ---------------------------------------------------------------------------------------------------------------

// Lab checker (on with mp_lab_npc_check, MpLab.gml), at the end of every frame, so it sees what the game's step will see: counts each
// frame with a state the game itself never makes. "bad" are the crash conditions of ROOTCAUSE 6.3; "latent" are door/edge data without
// a path out of sight (the game's own time jump can make those too, so they do not fail a run).
function mp_npc_check(_st, _g) {
    if NPCS == undefined || mp_npc_scene() { return; } // a scene places its actors itself (instance in the scene room, data elsewhere)
    _g.nchk++;
    var _why = "";
    var _fol = (_st != undefined) ? _st.fol : array_create(NpcId.LEN, undefined);
    var _open = mp_npc_open(_st);
    for (var _i = 0; _i < NpcId.LEN && _why == ""; _i++) {
        var _npc = NPCS[_i];
        var _lp  = _npc.location_position;
        if _lp == undefined { continue; }
        var _obj = npc_id_to_gm_obj_id(_i);
        var _here = _lp.location_id == CURRENT_LOCATION_ID;
        if !instance_exists(_obj) {
            _g.trap[_i] = -1;
            if _npc.itinerary == undefined && mp_npc_on_edge(_lp) { _g.latent++; }
            continue;
        }
        var _sid = instance_find(_obj, 0).fsm.current_state_id();
        // The game's own trap teleport (PathfindingSubTree.gml:46-57) leaves the instance walking here for 59 frames with the data next door,
        // then destroys it; also with the sync off (lab 5, 07.12.2026). Counted only when the state outlasts that.
        var _out = !_here && _sid != NpcState.Dummy;
        if !_out { _g.trap[_i] = -1; } else if _g.trap[_i] < 0 { _g.trap[_i] = _g.nchk; }
        if _out && _g.nchk - _g.trap[_i] > MP_NPC_TRAP_FRAMES { _why = "instance walks, data in another room"; }
        else if _here && _sid != NpcState.Dummy && _npc.itinerary == undefined && mp_npc_on_edge(_lp) { _why = "door/edge data without a path"; }
        else if _here && _sid != NpcState.Dummy && GRID.try_node_index_for_room_position(_lp.pos.x, _lp.pos.y) == undefined { _why = "data off the grid"; }
        // taken, not only listed; and only while we may write: with the door shut (her day, a re-sync, asleep) the game leads, and
        // follow_one takes the walk out again when it opens (R10; S7/S8 lab 5, 07.12.2026)
        else if _open && _fol[_i] != undefined && _fol[_i].iid == instance_find(_obj, 0).id && _sid == NpcState.Pathfinding { _why = "followed and path-finding"; }
        else if _npc.brain.blackboard.get("instance") != instance_find(_obj, 0).id { _why = "brain does not know its instance"; }
        if _why != "" { _why = string(_i) + " " + _why; }
    }
    if _why == "" && _st != undefined && _st.talk >= 0 && !instance_exists(npc_id_to_gm_obj_id(_st.talk)) { _why = string(_st.talk) + " talk partner gone"; }
    if _why == "" { return; }
    _g.bad++;
    if _why != _g.why { show_debug_message("[MT] npc check: " + _why); }
    _g.why = _why;
}
