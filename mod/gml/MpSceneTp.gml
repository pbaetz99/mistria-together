// Scene wait offer: while one player is held at a shared scene until the other arrives (MpIntro), the other one,
// when free, is offered a trip to the waiting player. The warp is the game's own taxi; once she stands in the
// room the existing wait logic (mp_scene_partner_here) lets the scene start on both, nothing else to do.

#macro MP_SCENETP_DEBOUNCE_US 5000000    // free this long before the offer shows
#macro MP_SCENETP_REMIND_US   120000000  // "Later" (or a text-only hint) is repeated after this long while the wait lasts
#macro MP_SCENETP_COORD_MAX   16384      // sanity bound for the partner's position (room pixels)
#macro MP_SCENETP_SPOT_OFFSET 16         // land this far beside the waiting player

global.mp_scene_tp = global[$ "mp_scene_tp"] ?? { p: undefined, since: undefined, quiet_until: 0, shown: false };

// The scene this player is held at for the partner ("" = not waiting). Sent as "sw" in the state (MpManager).
function mp_scene_tp_waiting() {
    if (!instance_exists(obj_ari) || mp_scene_id() != "") { return ""; }
    var _st = global.mp_scene;
    if (_st.wait != "" && _st.wait_loc == CURRENT_LOCATION_ID && (_st[$ "wait_mt"] ?? "") == mp_scene_mine_tag()) { return _st.wait; }
    var _hs = global.mp_qhold_box.hs;
    for (var _i = 0; _i < array_length(_hs); _i++) { if (!_hs[_i].seen) { return _hs[_i].sc; } }
    // A due scene counts only once the due step saw her in the room, free, and the gate said "wait" (or it was just refused):
    // standing in a room with a due scene alone is not waiting.
    var _d = mp_scene_due_here();
    return (_d != undefined && global.mp_due_box.told == _d.sc) ? _d.sc : "";
}

// The mine floor (as the elevator counts) of a seal room, the priestess' quarters or Seridia's chamber (enter_dungeon.gml,
// create_dungeon_itinerary); undefined for every other place. The void behind the ruins seal is no floor: its portal leads there.
function mp_scene_tp_floor(_loc) {
    switch (_loc) {
        case LocationId.WaterSeal: return 20;
        case LocationId.EarthSeal: return 40;
        case LocationId.FireSeal: return 60;
        case LocationId.RuinsSeal: return 80;
        case LocationId.PriestessQuarters: return 90;
        case LocationId.SeridiasChamber: return 100;
    }
    return undefined;
}

// Place the button may lead to: a known, ordinary overworld or indoor location (no dynamic interior, no locked area), or a special mine
// room under the elevator's own rules: a floor she may ride to (ElevatorMenu.gml), no animal in her arms (obj_dungeon_elevator.gml).
// The partner's numbers are checked here, before they reach the taxi.
function mp_scene_tp_can_go(_p) {
    var _loc = _p[$ "location_id"];
    if (!mt_is_number(_loc) || frac(_loc) != 0 || _loc < 0 || _loc >= LocationId.LEN || LOCATIONS[_loc] == undefined) { return false; }
    if (!mt_is_number(_p[$ "x"]) || !mt_is_number(_p[$ "y"])
        || _p.x < 0 || _p.y < 0 || _p.x > MP_SCENETP_COORD_MAX || _p.y > MP_SCENETP_COORD_MAX) { return false; }
    if (_p[$ "swd"] == true) { return false; }
    var _f = mp_scene_tp_floor(_loc);
    if (_f != undefined) { return MAXIMUM_REACHED_DUNGEON_LEVEL + 1 >= _f && ARI.held_animal_id == undefined; }
    if (_loc == LocationId.Dungeon || is_dungeon_room(LOCATIONS[_loc].gm_room)) { return false; }
    return !(_loc == LocationId.DeepWoods && !world_mod_enabled(WorldMod.ThornyStairs));
}

function mp_scene_tp_place(_loc) {
    // the partner's number, unchecked on the text-only path
    if (!mt_is_number(_loc) || frac(_loc) != 0 || _loc < 0 || _loc >= LocationId.LEN || LOCATIONS[_loc] == undefined) { return mt_str("scene_tp_place_unknown"); }
    var _l = LOCATIONS[_loc];
    if (_loc == LocationId.Farm || _l.map_location == LocationId.Farm) { return string(ARI.farm_name); }
    var _n = (_l.name != undefined) ? local_get(_l.name) : undefined;
    if (_n == undefined || _n == "MISSING NAME") {
        var _h = LOCATIONS[_l.map_location];
        _n = (_h != undefined && _h.name != undefined) ? local_get(_h.name) : undefined;
    }
    return (_n == undefined || _n == "MISSING NAME") ? mt_str("scene_tp_place_unknown") : string(_n);
}

// Every 30 frames (mp_presence_poll).
function mp_scene_tp_tick() {
    var _t = global.mp_scene_tp;
    var _p = global[$ "mp_partner"];
    var _on = mt_role() != "off" && is_struct(_p) && is_string(_p[$ "sw"]) && _p.sw != "" && !mp_scene_private(_p.sw) && _p[$ "zz"] != true // her own heart scene waits for its villager, not for us
        && mt_is_number(_p[$ "location_id"]) && !mp_scene_partner_in_room(_p);
    if (!_on) {
        if (_t.p != undefined) { _t.p.close(); _t.p = undefined; } // her wait ended, or she left
        _t.since = undefined;
        _t.quiet_until = 0;
        _t.shown = false;
        return;
    }
    if (_t.p != undefined) { return; }
    // On a mine floor too (lab 13, 27.12.2026: it never came there). Monsters keep hitting her: a hit or a swing does not start the five seconds
    // again there, the window only waits until she stands free (never over a throw, whose stack would stay behind on the floor).
    var _idle = mp_mar_idle(true);
    if (mp_presence_blocked(true) || mp_asleep() || mp_ari_leaving() || (!_idle && !mt_mine_here())) { _t.since = undefined; return; }
    var _now = get_timer();
    if (_t.since == undefined) { _t.since = _now; }
    if (!_idle || _now - _t.since < MP_SCENETP_DEBOUNCE_US || _now < _t.quiet_until) { return; }
    _t.quiet_until = _now + MP_SCENETP_REMIND_US;
    // A popup pauses the game (and so her clock, MpManager), so it opens once per wait; the reminders are toasts.
    if (_t.shown || mt_rule("scene_tp") == false || !mp_scene_tp_can_go(_p)) { // the host's rule scene_tp off: the hint only
        mp_presence_toast_text(mt_tr("scene_tp_body", [mt_partner_name(), mp_scene_tp_place(_p.location_id)]));
        return;
    }
    _t.shown = true;
    // Left (Esc) = later, right (E) = go: a stray Esc never moves her.
    _t.p = mp_presence_popup(
        mt_str("scene_tp_title"), mt_tr("scene_tp_body", [mt_partner_name(), mp_scene_tp_place(_p.location_id)]),
        mt_str("scene_tp_later"), mp_scene_tp_later, undefined,
        mt_str("scene_tp_go"), mp_scene_tp_go, undefined);
    // Esc closes the popup without calling a button (AnchorMenu.gml:178): the close hook frees the slot, as for the solo popup below.
    _t.p.close_callback = function() { global.mp_scene_tp.p = undefined; };
    mp_popup_arm(_t.p);
}

// Every 30 frames (mp_presence_poll): what the waiting player reads while her scene waits: the HUD dot says "Waiting for {} to arrive..."
// (mp_indicator_kind) for as long as the wait lasts. Dot switched off in the settings: the same text as a toast, repeated (10 s duck).
function mp_scene_wait_ind_tick() {
    var _sc = (mt_role() != "off") ? mp_scene_tp_waiting() : "";
    var _p = mp_scene_partner();
    var _k = "";
    if (_sc != "" && !mp_scene_private(_sc) && !mp_scene_solo_is(_sc)) {
        if (_p == undefined) { _k = "wait"; } // short text for the dot (ind_wait); the toast keeps the long one
        else if (!mp_scene_partner_here(_p, _sc)) { _k = mp_scene_partner_window_here(_p) ? "scene_waiting_window" : "scene_waiting"; }
    }
    global.mp_scene_tp.ind = _k;
    if (_k != "" && !mt_indicator_enabled()) { mp_scene_wait_toast(); }
}

function mp_scene_tp_later() {
    global.mp_scene_tp.p = undefined;
}

// Check the partner's state again (it may have changed while the popup was open), then take the game's own taxi.
function mp_scene_tp_go() {
    global.mp_scene_tp.p = undefined;
    var _p = global[$ "mp_partner"];
    if (!is_struct(_p) || !is_string(_p[$ "sw"]) || _p.sw == "" || !mp_scene_tp_can_go(_p) || mp_scene_partner_in_room(_p)
        || TAXI.is_traveling() || MIST.is_running() || mp_ari_leaving()) { return; } // MpDay.gml: the game is taking her away
    var _f = mp_scene_tp_floor(_p.location_id);
    var _trip = undefined;
    if (_f == undefined) {
        _trip = goto_location_id(_p.location_id, false);
    } else {
        enter_dungeon(_f - 1); // a mine room needs a run on its floor; the host is not in LocationId.Dungeon, so mt_mine_on_runner keeps it
        _trip = TAXI.itinerary;
    }
    global.mp_scene_tp.trip = _trip
        .set_exact_position(_p.x, _p.y)
        .set_arrival_callback(mp_scene_tp_arrive, [_p.x, _p.y]);
    if (mt_mine_here()) { mt_mine_hold(); } // she may stand among monsters
}

// Her "Go there" taxi is still on its way (arrive() clears TAXI.itinerary). A scene started meanwhile fires the taxi's fade at once and
// asks for its own taxi inside the arrival, which arrive() drops: Taxi.gml:322 (lab scenes2e). The gate refuses scenes until then.
function mp_scene_tp_underway() {
    var _trip = global.mp_scene_tp[$ "trip"];
    return _trip != undefined && TAXI.itinerary == _trip;
}

// The room is built and the new grid is in place: stand beside her on a free tile. Her spot outside this room's grid
// (stale or wrong numbers) means the game's own arrival spot.
function mp_scene_tp_arrive(_x, _y) {
    if (!instance_exists(obj_ari) || GRID == undefined) { return; }
    var _spot = undefined;
    if (GRID.try_node_index_for_room_position(_x, _y) != undefined) {
        _spot = mp_safe_room_position_near(_x + MP_SCENETP_SPOT_OFFSET, _y, true) ?? { x: _x, y: _y };
    } else {
        var _d = TAXI.resolve_player_position();
        _spot = { x: _d.position.x, y: _d.position.y };
    }
    obj_ari.x = _spot.x;
    obj_ari.y = _spot.y;
    CAMERA.follow_instance_instant(obj_ari);
}

// ---------------------------------------------------------------- way out of the wait: "Play alone"
// The player who waits (and only she, never a timer) may choose to play the scene without the partner. The gate then
// lets it start for her alone (mp_scene_solo_is, MpIntro.gml) through the same three wait forms. Nothing else is sent:
// the history reaches the partner as the usual "cutscene_seen_" fact, so she never plays it again, and a scene she
// played alone has no hold on the partner's side (her changes count once, through the normal sync). Leaving the room
// stays a way out too.

#macro MP_SCENESOLO_DEBOUNCE_US 15000000   // waiting this long (free, standing in the room) before the button shows

global.mp_scene_solo = global[$ "mp_scene_solo"] ?? { sc: "", since: undefined, shown: false, p: undefined };
// The host's rule "scene_solo" (docs/PLAN-LOBBY.md, default on for a new host, E15). Off for a joiner whose host sends no lobby block.
function mp_scene_rule() {
    return mt_rule("scene_solo") == true;
}

// Every 30 frames (mp_presence_poll).
function mp_scene_solo_tick() {
    var _t = global.mp_scene_solo;
    var _st = global.mp_scene;
    // her choice ends with its scene: played, or she left the room (or the session is over)
    if _st.solo != "" && (mt_role() == "off" || !instance_exists(obj_ari) || CURRENT_LOCATION_ID != _st.solo_loc || mp_scene_played(_st.solo)) {
        _st.solo = "";
        _st.solo_loc = -1;
    }
    var _sc = (mt_role() != "off" && _st.solo == "" && mp_scene_rule()) ? mp_scene_tp_waiting() : "";
    var _pp = mp_scene_partner();
    // she is here, or in the room behind a window of hers: the scene starts on both, nothing to ask (leaving the room stays the way out)
    if _sc != "" && _pp != undefined && (mp_scene_partner_here(_pp, _sc) || mp_scene_partner_window_here(_pp)) { _sc = ""; }
    if mp_scene_private(_sc) { _sc = ""; } // a private heart scene waits for its villager, not for her: nothing to choose (lab fixrep)
    if _sc != _t.sc {
        if _t.p != undefined { _t.p.close(); _t.p = undefined; } // the wait ended or moved on
        _t.sc = _sc;
        _t.since = undefined;
        _t.shown = false;
    }
    // A popup pauses the game for both (MpManager), so it opens once per wait, like the teleport one; leaving or a new wait asks again.
    if _sc == "" || _t.p != undefined || _t[$ "shown"] == true { return; }
    if !mp_mar_idle() || mp_presence_blocked() || mp_asleep() { _t.since = undefined; return; }
    var _now = get_timer();
    if _t.since == undefined { _t.since = _now; }
    if _now - _t.since < MP_SCENESOLO_DEBOUNCE_US { return; }
    _t.shown = true;
    var _name = (_pp != undefined) ? mt_partner_name_start() : (mp_presence_name() ?? mt_partner_name_start());
    // Left (Esc) = keep waiting, right (E) = play alone: a stray Esc or tap never starts a scene without the partner.
    _t.p = mp_presence_popup(
        mt_str("scene_solo_title"), mt_tr((_pp != undefined) ? "scene_solo_body" : "scene_solo_body_off", [_name]),
        mt_str("scene_solo_keep"), mp_scene_solo_keep, undefined,
        mt_str("scene_solo_go"), mp_scene_solo_go, undefined);
    // Esc can close the popup without its button callback (seen in the lab, mouse-pointer mode): the close hook frees the slot.
    _t.p.close_callback = function() { global.mp_scene_solo.p = undefined; };
    mp_popup_arm(_t.p);
}

function mp_scene_solo_keep() {
    global.mp_scene_solo.p = undefined;
}

// Checked again: she may have left, the rule may have gone off or the partner may have come while the popup was open.
function mp_scene_solo_go() {
    var _t = global.mp_scene_solo;
    _t.p = undefined;
    var _st = global.mp_scene;
    // _t.sc is "" when the partner is in the room (mp_scene_solo_tick)
    if mt_role() == "off" || !mp_scene_rule() || _t.sc == "" || mp_scene_tp_waiting() != _t.sc { return; }
    _st.solo = _t.sc;
    _st.solo_loc = CURRENT_LOCATION_ID;
    show_debug_message("[MT] scene " + _t.sc + " plays alone (her choice)");
}
