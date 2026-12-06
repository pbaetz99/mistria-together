// Villagers the same on both screens (plan: docs/PLAN-NPCSYNC.md). The host simulates; the joiner takes over what the host knows.
//   H  hold: whoever talks to or gifts a villager stops it on the other screen, facing the speaker, until the talk ends ("npt" event, both ways)
//   S  schedule state of all villagers, host to joiner, only on change ("ns" rows, acknowledged with "nk")        -- below
//   P  exact positions in the room both stand in, host to joiner, about 10 times a second ("np")                   -- below
// Everything is off with the config switch npc_sync (MpMenu.gml) and switches itself off after MP_NPC_FAIL_MAX errors.

#macro MP_NPC_HOLD_MS 120000    // a hold ends by itself after this long when the "talk over" event never comes
#macro MP_NPC_FAIL_MAX 5        // errors until the npc sync switches itself off for the session

function mp_npc_new() {
    return {
        live: false, off: false, fails: 0,
        holds: [], talk: -1,
        n_hold: 0,
    };
}

function mp_npc_st() {
    var _st = global[$ "mp_npc"];
    if _st == undefined { _st = mp_npc_new(); global.mp_npc = _st; }
    return _st;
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
    var _in = instance_find(_obj, 0);
    if _in.fsm.current_state_id() == NpcState.Dummy {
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
    } catch (_e) { mp_npc_fail(_st, _e); }
}

// Partner gone, a scene on, the switch off: let go of everything.
function mp_npc_stop(_st) {
    try {
        if NPCS != undefined {
            for (var _i = 0; _i < array_length(_st.holds); _i++) { mp_npc_release(_st.holds[_i]); }
        }
    } catch (_e) { show_debug_message("[MOMI-MP] npc stop failed: " + string(_e)); }
    _st.holds = [];
    _st.talk  = -1;
    _st.live  = false;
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

// ---- frame ------------------------------------------------------------------------------------------------------------

// Every frame (MpBoot.gml). Nothing yet: following the host's positions lives here (stage P).
function mp_npc_frame() {
}
