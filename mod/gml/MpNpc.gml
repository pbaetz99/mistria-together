// Villagers the same on both screens (plan: docs/PLAN-NPCSYNC.md). The host simulates; the joiner takes over what the host knows.
//   H  hold: whoever talks to or gifts a villager stops it on the other screen, facing the speaker, until the talk ends ("npt" event, both ways)
//   S  schedule state of all villagers, host to joiner, only on change ("ns" rows, acknowledged with "nk")        -- below
//   P  exact positions in the room both stand in, host to joiner, about 10 times a second ("np")                   -- below
// Everything is off with the config switch npc_sync2 (MpMenu.gml) and switches itself off after MP_NPC_FAIL_MAX errors.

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
#macro MP_NPC_GRACE_TRAVEL_MS 15000 // ... both still on the same way: the two walks run a few seconds apart, setting it would jump it back
#macro MP_NPC_SMOOTH_MS 100     // joiner: a followed villager closes in on the host's position with this time constant
#macro MP_NPC_SNAP_PX 40        // joiner: further than this from the host's position, set it at once

function mp_npc_new() {
    var _st = { live: false, off: false, fails: 0, holds: [], talk: -1, n_hold: 0, n_adopt: 0, n_reset: 0, n_door: 0, nb_n: 0 };
    mp_npc_clear(_st);
    return _st;
}

// Everything that belongs to one pairing with the partner (not the failure count and the totals): a new host session, a scene, a lost partner.
function mp_npc_clear(_st) {
    _st.tok = "";  _st.q = 0;  _st.out = [];  _st.cur = 0;  _st.ok = false;  _st.full_at = -MP_NPC_FULL_GAP_MS;  _st.sv = 0; // host: S
    _st.cache = array_create(NpcId.LEN, undefined);
    _st.np = [];  _st.npat = [];  _st.pc = 0;  _st.probe_at = 0;  _st.pfull_at = 0;  _st.proom = -1; // host: P
    _st.plast = array_create(NpcId.LEN, undefined);
    _st.ktok = "";  _st.kq = 0;  _st.vcur = 0;  _st.want = array_create(NpcId.LEN, undefined); // joiner: S
    _st.kpc = -1;  _st.ploc = -1;  _st.pat = 0;  _st.fat = 0;  _st.nfol = 0; // joiner: P
    _st.fol = array_create(NpcId.LEN, undefined);
}

function mp_npc_st() {
    var _st = global[$ "mp_npc"];
    if _st == undefined { _st = mp_npc_new(); global.mp_npc = _st; }
    return _st;
}

function mp_npc_valid(_n) {
    return is_real(_n) && _n >= 0 && _n < NpcId.LEN;
}

// The data of villager _i is in another room: its instance here is on its way out. The game keeps such an instance in Dummy until it
// goes (par_NPC.gml:916-922); in Default or Pathfinding it would start a path from the wrong room and stop the game
// (PathfindingUtils.gml:20 asserts the room, seen in the lab 06.12.2026 after the host left the room).
function mp_npc_gone_here(_i) {
    var _lp = NPCS[_i].location_position;
    return _lp != undefined && _lp.location_id != CURRENT_LOCATION_ID; // undefined: not placed yet (Npc.gml), nothing to take away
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

// A scene (cutscene lockstep, MpIntro.gml) on either side owns the villagers in it: the npc sync stays out of it.
function mp_npc_scene() {
    var _p = global.mp_partner;
    return mp_scene_id() != "" || (_p != undefined && string(_p[$ "cs"] ?? "") != "");
}

// Same build on the other side: only then a "npt" event is meant for it (an older mod would pass it on to the world events).
function mp_npc_partner_ok() {
    var _p = global.mp_partner;
    return _p != undefined && string(_p[$ "mver"] ?? "") == DEULO_MP_VERSION;
}

function mp_npc_fail(_st, _e) {
    _st.fails++;
    show_debug_message("[MOMI-MP] npc sync failed: " + string(_e));
    if _st.fails < MP_NPC_FAIL_MAX { return; }
    _st.off = true;
    mp_npc_stop(_st);
    mmapi_log_info(DEULO_MP_MOD, "npc sync switched off after repeated errors: " + string(_e));
    mmapi_log_flush(DEULO_MP_MOD);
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
    if mp_npc_partner_ok() {
        if _st.talk >= 0 { mp_emit_event({ k: "npt", n: _st.talk, on: 0 }); }
        if _n >= 0 { mp_emit_event({ k: "npt", n: _n, on: 1, x: round(obj_ari.x), y: round(obj_ari.y) }); }
    }
    _st.talk = _n;
}

// "npt" from the partner (MpMutations.gml, mp_apply_player_events).
function mp_npc_on_hold(_ev, _pid) {
    var _st = mp_npc_st();
    var _n = _ev[$ "n"];
    if !deulo_mp_npc_sync_enabled() || _st.off || NPCS == undefined || !mp_npc_valid(_n) { return; }
    try {
        var _i = mp_npc_hold_index(_st, _n);
        if _ev[$ "on"] != 1 {
            if _i >= 0 { _st.holds[_i].over = true; mp_npc_holds_tick(_st); }
        } else if mp_npc_scene() || _st.talk == _n {
            return; // a scene owns it, or we talk to it ourselves
        } else if _i >= 0 {
            _st.holds[_i].ends = current_time() + MP_NPC_HOLD_MS;
        } else {
            array_push(_st.holds, { n: _n, ends: current_time() + MP_NPC_HOLD_MS, sx: _ev[$ "x"] ?? 0, sy: _ev[$ "y"] ?? 0, dummy: false, over: false });
            _st.n_hold++;
            mp_npc_holds_tick(_st);
        }
    } catch (_e) { mp_npc_fail(_st, _e); }
}

// A held villager with an instance here stands (Dummy state: it cannot be talked to a second time) and faces the speaker;
// one that is only data (another room) gets no brain tick, so it stays where the talk found it.
function mp_npc_hold_apply(_h) {
    var _npc = NPCS[_h.n];
    _npc.brain.ticks_until_run = max(_npc.brain.ticks_until_run, 30);
    var _obj = npc_id_to_gm_obj_id(_h.n);
    if !instance_exists(_obj) { return; }
    var _in = instance_find(_obj, 0);
    if _in.fsm.current_state_id() == NpcState.Dummy { return; }
    _h.anim = _npc.animation;  _h.card = _npc.cardinality; // Dummy.start sets idle or sit; the release puts these back
    _in.fsm.blackboard.set("dummy_exit_condition", DummyExitCondition.Never);
    _in.fsm.change_state_instant(NpcState.Dummy);
    _in.move_spd.set_zero();
    _h.dummy = true;
    _npc.set_cardinality(angle_to_cardinal(point_direction(_in.x, _in.y, _h.sx, _h.sy)));
}

// Let go of a villager we held: back to walking where it was going.
function mp_npc_release(_h) {
    var _npc = NPCS[_h.n];
    _npc.brain.ticks_until_run = 0;
    var _obj = npc_id_to_gm_obj_id(_h.n);
    if !_h.dummy || !instance_exists(_obj) { return; }
    if mp_npc_gone_here(_h.n) { mp_npc_drop(_obj); return; }
    var _in = instance_find(_obj, 0);
    if _in.fsm.current_state_id() == NpcState.Dummy {
        if _h[$ "anim"] != undefined { _npc.set_animation(_h.anim); _npc.set_cardinality(_h.card); }
        _in.fsm.change_state(_npc.itinerary != undefined ? NpcState.Pathfinding : NpcState.Default);
    }
}

function mp_npc_holds_tick(_st) {
    var _now = current_time();
    for (var _i = array_length(_st.holds) - 1; _i >= 0; _i--) {
        var _h = _st.holds[_i];
        if _h.over || _now > _h.ends || _st.talk == _h.n {
            mp_npc_release(_h);
            array_delete(_st.holds, _i, 1);
        } else {
            mp_npc_hold_apply(_h);
        }
    }
}

// ---- tick, stop, reset -----------------------------------------------------------------------------------------------

// Every sync tick, before the state is written (mp_tick).
function mp_npc_tick() {
    var _st = mp_npc_st();
    var _p  = global.mp_partner;
    if !deulo_mp_npc_sync_enabled() || _st.off || _p == undefined || NPCS == undefined || !instance_exists(obj_ari) || mp_npc_scene() {
        if _st.live { mp_npc_stop(_st); }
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

// Partner gone, a scene on, the switch off: let go of everything. The next pairing starts from nothing (new token, full list).
function mp_npc_stop(_st) {
    try {
        if NPCS != undefined {
            for (var _i = 0; _i < array_length(_st.holds); _i++) { mp_npc_release(_st.holds[_i]); }
            mp_npc_follow_end(_st);
        }
    } catch (_e) { show_debug_message("[MOMI-MP] npc stop failed: " + string(_e)); }
    _st.holds = [];
    _st.talk  = -1;
    _st.live  = false;
    mp_npc_clear(_st);
}

// Role off (MpBoot.gml): once, when something was running.
function mp_npc_off() {
    var _st = global[$ "mp_npc"];
    if _st != undefined && _st.live { mp_npc_stop(_st); }
}

// New event stream (mp_events_reset): a new pairing starts from nothing.
function mp_npc_reset() {
    var _st = global[$ "mp_npc"];
    if _st != undefined { mp_npc_stop(_st); }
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
    if _st.tok == "" { _st.tok = mp_random_hex(6); }
    var _nk = _p[$ "nk"];
    if !is_array(_nk) || array_length(_nk) < 2 { _st.ok = false; return; } // a partner that does not know this: nothing to send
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

// Joiner: take the rows over (fresh remote.json only, mp_read_state). Nothing is decided here; mp_npc_verify sets what differs.
function mp_npc_ingest(_st, _tok, _rows) {
    if _tok != _st.ktok { // another host session: forget what we had from the old one
        mp_npc_follow_end(_st);
        _st.ktok = _tok;  _st.kq = 0;  _st.kpc = -1;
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

function mp_npc_join_tick(_st, _p) {
    if mp_local_only() || game_paused() || global[$ "mp_fade"] != undefined { return; }
    var _now    = current_time();
    var _shared = (_p[$ "location_id"] == CURRENT_LOCATION_ID);
    for (var _k = 0; _k < MP_NPC_SCAN; _k++) {
        var _i = _st.vcur;
        _st.vcur = (_i + 1) % NpcId.LEN;
        var _w = _st.want[_i];
        if _w == undefined { continue; }
        var _lp   = NPCS[_i].location_position;
        if _lp == undefined { continue; }
        var _dloc = _lp.location_id != _w.loc || (is_real(_lp.dyn_index) ? _lp.dyn_index : -1) != (is_real(_w.di) ? _w.di : -1);
        var _ar   = T2R.schedule_current_action_has_arrived(_i) ? 1 : 0;
        // Arrived here, not yet there: the host's villager is still walking and catches up, nothing to set (plan: never jump back).
        var _dsch = (_w.nm != 0 && T2R.schedule_name(_i) != _w.nm) || (_ar != _w.ar && (_ar == 0 || _dloc));
        if !_dloc && !_dsch { _w.since = -1; continue; }
        if _w.since < 0 { _w.since = _now; continue; }
        var _seen  = _w.loc == CURRENT_LOCATION_ID || instance_exists(npc_id_to_gm_obj_id(_i));
        var _grace = _shared ? MP_NPC_GRACE_SHARED_MS : (_seen ? MP_NPC_GRACE_SEEN_MS : MP_NPC_GRACE_HIDDEN_MS);
        // lab NS14: our villager ahead of the host's popped back a room. Not for one we follow: the host's left this room, ours must go too.
        if !_dsch && _ar == 0 && _w.ar == 0 && _st.fol[_i] == undefined { _grace = MP_NPC_GRACE_TRAVEL_MS; }
        if _now - _w.since < _grace { continue; }
        mp_npc_adopt(_st, _i, _w, _dloc, _dsch);
        _w.since = -1;
    }
}

// Take the host's state for villager _i, the way a saved game is loaded (Npc.deserialize) and the brain starts over (time jump).
function mp_npc_adopt(_st, _i, _w, _dloc, _dsch) {
    var _npc = NPCS[_i];
    var _obj = npc_id_to_gm_obj_id(_i);
    if !_dloc && _st.fol[_i] != undefined { // followed in the shared room: only the schedule, the instance stays and the position leads (no flash, no new path)
        if _dsch && T2R.schedule_reload(_i, (_w.nm != 0) ? _w.nm : T2R.schedule_name(_i), CLOCK.time, _w.ar == 1) == undefined { _w.nm = 0; }
        interrupt_npc(_npc);
        return;
    }
    // Still walking through another room: the host's row holds where she came in (a map edge, not followed while she walks). A path
    // planned from there starts next door, the brain "jumps" back (PathfindingSubTree.gml:36) and, with an instance here that never had
    // a path, crashes in move_along_path (PathfindingAgent.gml:60). Her own brain walks the same schedule; the row with "arrived" places her.
    if _dloc && _w.ar == 0 {
        if !_dsch { return; }
        if instance_exists(_obj) { // as npcs_time_jump: interrupting a walking instance leaves its state without a path (PathfindingAgent.gml:72)
            var _iw = instance_find(_obj, 0);
            _npc.location_position.pos = Vec2(_iw.x, _iw.y);
            with (_obj) { instance_destroy(); }
        }
        mp_npc_unfollow(_st, _i);
        if T2R.schedule_reload(_i, (_w.nm != 0) ? _w.nm : T2R.schedule_name(_i), CLOCK.time, false) == undefined { _w.nm = 0; }
        interrupt_npc(_npc);
        _npc.brain_dead = false;
        _npc.brain.ticks_until_run = 0;
        _npc.simulated_distance_traveled = 0;
        return;
    }
    if instance_exists(_obj) { // like npcs_time_jump: the instance goes, npcs_on_step makes a new one where the data says
        var _in = instance_find(_obj, 0);
        if !_dloc { _npc.location_position.pos = Vec2(_in.x, _in.y); }
        mp_npc_drop(_obj);
    }
    mp_npc_unfollow(_st, _i);
    if !_dloc && _w.ar == 1 { _npc.location_position.pos = Vec2(_w.x, _w.y); } // arrived there means standing on the target, not where our walk was
    if _dloc { _npc.location_position = new LocationPosition(_w.loc, Vec2(_w.x, _w.y), _w.di); }
    if _dsch {
        var _name = (_w.nm != 0) ? _w.nm : T2R.schedule_name(_i);
        if T2R.schedule_reload(_i, _name, CLOCK.time, _w.ar == 1) == undefined { _w.nm = 0; } // a name this game does not know: keep ours
    }
    interrupt_npc(_npc);
    _npc.brain_dead = false;
    _npc.brain.ticks_until_run = 0;
    _npc.simulated_distance_traveled = 0;
    _st.n_adopt++;
    mp_pf_add("nd", 1);
}

// ---- P: positions in the shared room, host to joiner ------------------------------------------------------------------
// out.json "np": [token, host's room, probes]; probe [counter, full 0|1, rows]; row [i, x, y, cardinal] and the animation name when it changed.
// Probes come every MP_NPC_PROBE_MS, only with villagers that moved or changed; the last two ride along for MP_NPC_PROBE_KEEP_MS.

function mp_npc_probe_one(_st, _rows, _full, _i, _x, _y, _me) {
    var _rx = round(_x);
    var _ry = round(_y);
    var _c  = _me.cardinality;
    var _an = _me.animation;
    var _l  = _st.plast[_i];
    if !_full && _l != undefined && _l.x == _rx && _l.y == _ry && _l.c == _c && _l.an == _an { return; }
    var _row = [_i, _rx, _ry, _c];
    if _full || _l == undefined || _l.an != _an { array_push(_row, _an); }
    _st.plast[_i] = { x: _rx, y: _ry, c: _c, an: _an };
    array_push(_rows, _row);
}

function mp_npc_probe_tick(_st, _p, _now) {
    while array_length(_st.np) > 0 && _now - _st.npat[0] > MP_NPC_PROBE_KEEP_MS { array_delete(_st.np, 0, 1); array_delete(_st.npat, 0, 1); }
    var _room = CURRENT_LOCATION_ID;
    if !_st.ok || _p[$ "location_id"] != _room { _st.proom = -1; return; } // nobody to show them to: the next shared moment starts with a full probe
    var _full = (_st.proom != _room) || (_now - _st.pfull_at >= MP_NPC_PROBE_FULL_MS);
    if !_full && _now - _st.probe_at < MP_NPC_PROBE_MS { return; }
    _st.probe_at = _now;
    if _full { _st.pfull_at = _now; _st.proom = _room; _st.plast = array_create(NpcId.LEN, undefined); }
    var _rows = [];
    with (par_NPC) { mp_npc_probe_one(_st, _rows, _full, npc_id, x, y, me); }
    if array_length(_rows) == 0 && !_full { return; }
    array_push(_st.np, [++_st.pc, _full ? 1 : 0, _rows]);
    array_push(_st.npat, _now);
    if array_length(_st.np) > 2 { array_delete(_st.np, 0, 1); array_delete(_st.npat, 0, 1); }
    _st.sv++;
}

// Joiner: the probes of a fresh remote.json. Only for the session whose list we hold (the host's token), and only in the host's room.
function mp_npc_ingest_p(_st, _np) {
    if _np[0] != _st.ktok { return; }
    _st.ploc = _np[1];
    if _st.ploc != CURRENT_LOCATION_ID { mp_npc_follow_end(_st); return; }
    var _now = current_time();
    var _probes = _np[2];
    for (var _k = 0; _k < array_length(_probes); _k++) {
        var _pr = _probes[_k];
        if !is_array(_pr) || array_length(_pr) < 3 || _pr[0] <= _st.kpc { continue; }
        _st.kpc = _pr[0];
        _st.pat = _now;
        var _seen = (_pr[1] == 1) ? array_create(NpcId.LEN, false) : undefined;
        for (var _j = 0; _j < array_length(_pr[2]); _j++) {
            var _r = _pr[2][_j];
            if !is_array(_r) || array_length(_r) < 4 || !mp_npc_valid(_r[0]) { continue; }
            var _f = _st.fol[_r[0]];
            if _f == undefined {
                _f = { ax: _r[1], ay: _r[2], bx: _r[1], by: _r[2], c: _r[3], an: undefined, iid: -1 };
                _st.fol[_r[0]] = _f;
                _st.nfol++;
            }
            _f.bx = _r[1];  _f.by = _r[2];  _f.c = _r[3];
            if array_length(_r) > 4 { _f.an = _r[4]; }
            if _seen != undefined { _seen[_r[0]] = true; }
        }
        if _seen != undefined { // a full probe: whoever it does not list is not in the room any more
            for (var _i = 0; _i < NpcId.LEN; _i++) { if _st.fol[_i] != undefined && !_seen[_i] { mp_npc_unfollow(_st, _i); } }
        }
    }
}

// Joiner, from mp_read_state: what the host's fresh state brings.
function mp_npc_apply(_fresh) {
    var _st = global[$ "mp_npc"];
    var _p  = global.mp_partner;
    if !_fresh || _st == undefined || !_st.live || mp_is_host() || _p == undefined || _p[$ "whost"] != true || mp_npc_scene() { return; }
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

function mp_npc_unfollow(_st, _i) {
    var _f = _st.fol[_i];
    if _f == undefined { return; }
    _st.fol[_i] = undefined;
    _st.nfol--;
    var _npc = NPCS[_i];
    _npc.brain.ticks_until_run = 0;
    var _obj = npc_id_to_gm_obj_id(_i);
    if _npc.location_position.location_id != CURRENT_LOCATION_ID {
        if instance_exists(_obj) { mp_npc_drop(_obj); } // it left the room
        interrupt_npc(_npc); // following dropped its itinerary: a resumed walk out of the room has none (PathfindingSubTree.gml:93 "we lost our path")
    } else if _st.want[_i] != undefined && _st.want[_i].loc != CURRENT_LOCATION_ID {
        mp_npc_adopt(_st, _i, _st.want[_i], true, false); // the host's went through a door: its last sample is the door tile, no path starts there
    } else {
        _npc.location_position.pos.x = _f.bx;  _npc.location_position.pos.y = _f.by; // the brain starts from the host's last sample
        if instance_exists(_obj) { // and the instance with it: a smoothed position a pixel off logs "Database mismatch" (PathfindingUtils.gml:7)
            var _in = instance_find(_obj, 0);
            _in.x = _f.bx;  _in.y = _f.by;  _in.position.x = _f.bx;  _in.position.y = _f.by;
            _in.pathfinding_agent.clear_all_reservations();
        }
    }
}

function mp_npc_follow_end(_st) {
    if _st.nfol <= 0 { return; }
    for (var _i = 0; _i < NpcId.LEN; _i++) { mp_npc_unfollow(_st, _i); }
    _st.nfol = 0;
}

// The host's villager _i: our instance stands where the host's does (smoothed), looks where it looks and shows its animation. Our own
// walking is stopped before it starts: a villager that begins to path-find, or is about to (the state changes at the next tick, the
// itinerary must not be gone by then), is put back to Default, its itinerary dropped. Facing and animation are compared with what the
// villager has now, not with what we set last: its own activity handler and the Default state change them behind our back.
function mp_npc_follow_one(_st, _f, _in, _npc, _k) {
    // Walking out through a door (par_NPC.gml:226-236): its data is in the next room already and the Dummy walk ends in its destroy.
    // Taken back to Default here it would path from that other room while it stands in this one (PathfindingUtils.gml:20 assert, a crash).
    if _npc.location_position.location_id != CURRENT_LOCATION_ID { _st.n_door++; return; }
    if _f.iid != _in.id {
        _f.iid = _in.id;  _f.ax = _f.bx;  _f.ay = _f.by;
        _in.pathfinding_agent.clear_all_reservations();
    }
    _npc.itinerary = undefined;
    _npc.brain.ticks_until_run = max(_npc.brain.ticks_until_run, 30);
    if _in.fsm.check_state_inclusive(NpcState.Pathfinding) {
        _in.fsm.change_state_instant(NpcState.Default);
        _in.anim_speed = 1; // a block that was waiting left it at 0
        _st.n_reset++;
        mp_pf_add("nr", 1);
    } else if _in.fsm.current_state_id() == NpcState.Dummy { // entered at a door: its walk to the door point never ends while we set x/y; the hold is excluded in mp_npc_frame
        _in.fsm.blackboard.try_take("start_dummy_walk");
        _in.move_spd.set_zero();
        _in.fsm.change_state_instant(NpcState.Default);
        _st.n_reset++;
        mp_pf_add("nr", 1);
    }
    if point_distance(_f.ax, _f.ay, _f.bx, _f.by) > MP_NPC_SNAP_PX { _f.ax = _f.bx; _f.ay = _f.by; }
    else { _f.ax += (_f.bx - _f.ax) * _k; _f.ay += (_f.by - _f.ay) * _k; }
    _in.x = _f.ax;  _in.y = _f.ay;
    _in.position.x = _f.ax;  _in.position.y = _f.ay;
    _npc.location_position.pos.x = _f.bx;  _npc.location_position.pos.y = _f.by; // only host samples: a path from here must be one the host's villager could take
    if _f.c != _npc.cardinality { _npc.set_cardinality(_f.c); }
    if _f.an != undefined && _f.an != _npc.animation { _npc.animation = _f.an; _in.update_animation(); }
}

// Every frame (MpBoot.gml).
function mp_npc_frame() {
    var _st = global[$ "mp_npc"];
    if _st == undefined || !_st.live || _st.nfol <= 0 || mp_is_host() { return; }
    var _now = current_time();
    var _dt  = _now - _st.fat;
    _st.fat  = _now;
    if game_paused() { return; } // menus and talks stand still like solo; the next frame after them catches up (smoothing, or the snap)
    var _p = global.mp_partner; // the host left this room: nobody drives the villagers any more, they must not stand still for the 8 s of "no probe"
    if _p == undefined || _p[$ "location_id"] != CURRENT_LOCATION_ID || _st.ploc != CURRENT_LOCATION_ID || _now - _st.pat > MP_NPC_PROBE_LOST_MS {
        try { mp_npc_follow_end(_st); } catch (_e) { mp_npc_fail(_st, _e); } // unfollow can adopt (destroy, new data): never uncaught in the frame hook
        return;
    }
    if mp_npc_scene() || mp_local_only() || global[$ "mp_fade"] != undefined { return; }
    var _t0 = get_timer();
    var _k  = clamp(_dt / MP_NPC_SMOOTH_MS, 0.1, 1);
    try {
        for (var _i = 0; _i < NpcId.LEN; _i++) {
            var _f = _st.fol[_i];
            if _f == undefined || mp_npc_held(_st, _i) { continue; }
            if mp_npc_gone_here(_i) { mp_npc_unfollow(_st, _i); continue; } // walking out here: no Default for it (mp_npc_gone_here)
            var _obj = npc_id_to_gm_obj_id(_i);
            if instance_exists(_obj) { mp_npc_follow_one(_st, _f, instance_find(_obj, 0), NPCS[_i], _k); }
        }
    } catch (_e) { mp_npc_fail(_st, _e); }
    mp_pf_add("nw", get_timer() - _t0);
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

// All villagers as [i, loc, di, schedule name, arrived, x, y, state, flags]; x, y of the instance when there is one, else the data.
// state: NpcState of the instance or -1; flags: 1 followed, 2 held, 4 instance here. Run on both sides and compare (tests/lab/TESTS.md NS1).
function mp_lab_npc_all() {
    var _st  = mp_npc_st();
    var _out = [];
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _lp  = NPCS[_i].location_position;
        var _obj = npc_id_to_gm_obj_id(_i);
        var _in  = instance_exists(_obj) ? instance_find(_obj, 0) : undefined;
        array_push(_out, [_i, _lp.location_id, is_real(_lp.dyn_index) ? _lp.dyn_index : -1, T2R.schedule_name(_i),
            T2R.schedule_current_action_has_arrived(_i) ? 1 : 0,
            round((_in != undefined) ? _in.x : _lp.pos.x), round((_in != undefined) ? _in.y : _lp.pos.y),
            (_in != undefined) ? _in.fsm.current_state_id() : -1,
            (_st.fol[_i] != undefined ? 1 : 0) + (mp_npc_held(_st, _i) ? 2 : 0) + (_in != undefined ? 4 : 0)]);
    }
    return _out;
}

// One villager by name or number, in full: the data, the instance, what the sync holds for it.
function mp_lab_npcs(_which) {
    var _st = mp_npc_st();
    var _act = undefined;
    try { _act = T2R.schedule_current_action(is_real(_which) ? _which : string_to_npc_id(string(_which))); } catch (_e) { _act = "ERR " + string(_e); }
    var _i  = is_real(_which) ? _which : string_to_npc_id(string(_which));
    var _n  = NPCS[_i];
    var _obj = npc_id_to_gm_obj_id(_i);
    var _in  = instance_exists(_obj) ? instance_find(_obj, 0) : undefined;
    return {
        i: _i, loc: _n.location_position.location_id, pos: [round(_n.location_position.pos.x), round(_n.location_position.pos.y)],
        schedule: T2R.schedule_name(_i), arrived: T2R.schedule_current_action_has_arrived(_i), itinerary: _n.itinerary != undefined,
        brain_dead: _n.brain_dead, brain_in: _n.brain.ticks_until_run, anim: _n.animation, card: _n.cardinality,
        inst: (_in == undefined) ? undefined : { x: round(_in.x), y: round(_in.y), state: _in.fsm.current_state_id() },
        act: _act, spouse: _n.is_spouse(), roommate: _n.is_roommate(),
        hold: mp_npc_held(_st, _i), follow: _st.fol[_i], want: _st.want[_i], cache: _st.cache[_i],
        roommate: _n.is_roommate(), nsched: _n[$ "schedule_name"], ah: _n.activity_handler.state,
        fsched: T2R.read(format("{NpcId}_schedule", _i)), fstat: T2R.read(format("{NpcId}_status", _i)),
    };
}

// Lab: send the partner a talk begin (_on 1) or end (_on 0) for villager _n, as mp_npc_talk_poll does.
function mp_lab_npt(_n, _on) {
    mp_emit_event({ k: "npt", n: _n, on: _on, x: round(obj_ari.x), y: round(obj_ari.y) });
    return global.mp_ev_seq;
}

// The sync's own state and counters (since the game began; pf has the per-second figures).
function mp_lab_npc_stats() {
    var _st = mp_npc_st();
    return {
        role: deulo_mp_role(), enabled: deulo_mp_npc_sync_enabled(), live: _st.live, off: _st.off, fails: _st.fails,
        tok: _st.tok, ok: _st.ok, q: _st.q, rows_pending: array_length(_st.out), probes: array_length(_st.np), probe_n: _st.pc, proom: _st.proom,
        ktok: _st.ktok, kq: _st.kq, kpc: _st.kpc, ploc: _st.ploc, following: _st.nfol, holds: array_length(_st.holds), talk: _st.talk,
        adoptions: _st.n_adopt, resets: _st.n_reset, door_exits: _st.n_door, hold_events: _st.n_hold,
        nh: mp_pf_avg_max("nh"), na: mp_pf_avg_max("na"), nw: mp_pf_avg_max("nw"), nb: mp_pf_avg_max("nb"),
    };
}
