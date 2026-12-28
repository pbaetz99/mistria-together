// The mine together, phase 1 (AP-14, plan mine-kaefer-fische.md section 2; user decisions E1 descend only together, E2 loot per player).
// - The run belongs to the host: his state carries "run" (an id per mine visit), "df" (his floor) and "dlv" (impl, room, biome of it).
//   The joiner follows him: entering the mine she lands on his floor of his run (dungeon.runner_created), and when his floor changes she
//   jumps there (DungeonRunner.jump_to) with his room for it. Her elevator asks him ("mdq"): he goes, she follows.
// - A ladder down takes both down once both used one (host rule mine_down, user decision 27.12.2026; mt_mine_down_tick). Rule off: whoever uses
//   it takes both, hers asks him like her elevator. Every ladder of a floor leads to the same next one (DungeonRunner.proceed), so any confirms.
// - On a standard floor (and ladder choice) the content is his: her build makes no monsters, she asks "mflq", and his node list "mfl"
//   replaces the rocks, ores and the like her build rolled; then grid changes go both ways as on the farm ("hit", "gone" with run and f, mt_mine_tag_ev), only the
//   host rolls the ladder and she gets it from his state ("mlad"). Monsters: MpMineMon.gml.
// - Phase 2 (AP-18): arena, treasure and ritual rooms share their content the same way. The joiner's arena ends after the host's
//   ("aen", mt_mine_arena_next). A chest opens once on each side (mchest), an altar too (malt): each her own roll (E2). Shots and hits on
//   the partner: MpMineShot.gml. The special rooms (seals, chambers) are reached together, their content stays each one's (story rooms).
//   Leaving (ladder up, death, passing out) is each one's; alone down there the floor is hers again.
// Only with "mine1" in both states (caps); else each has her own mine as before.
#macro MT_MINE_CAP "mine1"
#macro MT_MINE_DOWN_CAP "mdown1" // this build knows "ldq"; without it at the partner a ladder down works as with the rule off
#macro MT_MINE_FOLLOW_MS 2000  // joiner: jump to the host's floor again after this long when she did not arrive
#macro MT_MINE_NODES_MAX 4096  // joiner: takes at most this many rows of his node list
#macro MT_MINE_CELL_MAX 4096   // a grid cell index on either axis stays below this
#macro MT_MINE_POS_MAX 32768   // a room position in pixels stays below this
#macro MT_MINE_DOWN_NEAR 64    // px: her wish to go down stands while she is this close to the ladder she used (room for a fight beside it)
#macro MT_MINE_DOWN_AGAIN_MS 10000 // HUD dot switched off: the waiting text comes again as a toast after this long (as MP_SCENE_TOAST_DUCK)

global.mt_mine = undefined; // see mt_mine_st

// Pure (tests/gml/mine.test.js) -----------------------------------------------------------------------------------------------------

function mt_mine_caps_ok(_p) {
    return is_struct(_p) && is_array(_p[$ "caps"]) && array_contains(_p.caps, MT_MINE_CAP);
}

function mt_mine_id_ok(_v) {
    return mt_is_number(_v) && floor(_v) == _v && _v >= 1 && _v <= 2147483647;
}

function mt_mine_floor_ok(_f) {
    return mt_is_number(_f) && floor(_f) == _f && _f >= 0 && _f < 1000;
}

// The partner _p is on floor _f of run _run in room _rm of the mine (location _loc), on the other side (_host: we are the host), and shares
// the mine. The room tells a treasure or ritual room from the main room of the same floor (DungeonRunner.post_proceed keeps the number).
function mt_mine_same_floor(_p, _loc, _run, _f, _rm, _host) {
    return mt_mine_caps_ok(_p) && (_p[$ "whost"] == true) != _host && _p[$ "location_id"] == _loc
        && mt_mine_id_ok(_run) && _p[$ "run"] == _run && mt_mine_floor_ok(_f) && _p[$ "df"] == _f
        && is_array(_p[$ "dlv"]) && array_length(_p.dlv) == 3 && _p.dlv[1] == _rm;
}

// [impl, room name, biome] of the host's floor
function mt_mine_level_ok(_l) {
    return is_array(_l) && array_length(_l) == 3
        && mt_is_number(_l[0]) && floor(_l[0]) == _l[0] && _l[0] >= 0 && _l[0] < DungeonImpl.LEN
        && is_string(_l[1]) && string_length(_l[1]) > 0 && string_length(_l[1]) <= 64
        && mt_is_number(_l[2]) && floor(_l[2]) == _l[2] && _l[2] >= 0 && _l[2] < DungeonBiome.LEN;
}

// Joiner on run _run, floor _f, room _rm (undefined, -1: not in a run of his): the host's run and floor to go to, or undefined (none, or there).
function mt_mine_follow_target(_p, _loc, _run, _f, _rm) {
    if (!mt_mine_caps_ok(_p) || _p[$ "whost"] != true || _p[$ "location_id"] != _loc || !mt_mine_id_ok(_p[$ "run"])
        || !mt_mine_floor_ok(_p[$ "df"]) || !mt_mine_level_ok(_p[$ "dlv"])) { return undefined; }
    if (_p.run == _run && _p.df == _f && _p.dlv[1] == _rm) { return undefined; }
    return { run: _p.run, f: _p.df, impl: _p.dlv[0], rm: _p.dlv[1], biome: _p.dlv[2] };
}

// The mine is not shared now: asleep, or the joiner on another day than the host. Not a world copy that waits: it applies only once she
// is up again (MpDay.gml mp_world_game_is_busy), and the mine is no part of it (mp_local_only would turn the mine off until then).
function mt_mine_off(_asleep, _host, _cal, _host_cal) {
    return _asleep || (!_host && _host_cal != undefined && _cal != _host_cal);
}

function mt_mine_local() {
    return mt_mine_off(mp_asleep(), mp_is_host(), CALENDAR.time, global.mp_host_cal);
}

// Every floor of the run shares what is in it (phase 2 adds arena, treasure and ritual rooms); the special rooms (seals, chambers) do not.
function mt_mine_impl_shared(_impl, _special) {
    return !_special;
}

// Joiner on an arena floor (DungeonRunner.on_room_start sets OnGoing, Game ends it when no monster is left): her end waits for his
// (_his_end, his "aen"), else it would come before his monsters reach her. _held: we set None. _with: together on the floor.
// Returns [her new state, held].
function mt_mine_arena_next(_cur, _held, _his_end, _with) {
    if (_held && (!_with || _his_end) && _cur == EnemyFloorState.None) { return [EnemyFloorState.OnGoing, false]; }
    if (_with && !_his_end && _cur == EnemyFloorState.OnGoing) { return [EnemyFloorState.None, true]; }
    return [_cur, _held && _cur == EnemyFloorState.None];
}

// A chest node of the floor that the partner opened opens here too (her own roll, E2): not when open, opening or locked.
function mt_mine_chest_ok(_n) {
    return is_struct(_n) && is_struct(_n.prototype[$ "chest"]) && _n[$ "is_open"] == false && _n[$ "is_locked"] == false
        && _n.renderer.sprite_index != _n.prototype.chest.opening_sprite;
}

// True the first time for instance or node _o (marks _key).
function mt_mine_once(_o, _key) {
    if (_o == undefined || _o[$ _key] == true) { return false; }
    _o[$ _key] = true;
    return true;
}

// Floor guard: an event of the partner made on mine floor (_ev.run, _ev.mf) counts only on that floor of that run, together (_with).
function mt_mine_ev_here(_ev, _run, _f, _with) {
    return _with && mt_mine_id_ok(_run) && _ev[$ "run"] == _run && _ev[$ "mf"] == _f;
}

// What the mine builder writes on a floor (build_dungeon_room.gml): rocks and ores, breakables and chests, forageables, dig sites.
function mt_mine_cat_ok(_cat) {
    return _cat == ObjectCategory.Rock || _cat == ObjectCategory.Breakable || _cat == ObjectCategory.Crop || _cat == ObjectCategory.DigSite;
}

function mt_mine_cell_ok(_v) {
    return mt_is_number(_v) && floor(_v) == _v && _v >= 0 && _v < MT_MINE_CELL_MAX;
}

// [cx, cy, object id, hit points or -1] of the host's node list
function mt_mine_node_row_ok(_r) {
    return is_array(_r) && array_length(_r) == 4 && mt_mine_cell_ok(_r[0]) && mt_mine_cell_ok(_r[1])
        && mt_is_number(_r[2]) && floor(_r[2]) == _r[2] && _r[2] >= 0 && _r[2] < ObjectId.LEN
        && mt_is_number(_r[3]) && _r[3] >= -1 && _r[3] < 1000000;
}

function mt_mine_xy_ok(_l) {
    return is_array(_l) && array_length(_l) == 2 && mt_is_number(_l[0]) && mt_is_number(_l[1])
        && _l[0] >= 0 && _l[0] < MT_MINE_POS_MAX && _l[1] >= 0 && _l[1] < MT_MINE_POS_MAX;
}

// Game glue --------------------------------------------------------------------------------------------------------------------------

function mt_mine_st() {
    // run: the host's id of this mine visit (joiner: the one of his she follows, undefined in her own); ready: joiner has his node
    // list of this floor; fat: joiner's last jump to his floor; qat: when she last asked (every field is set here: a missing struct field throws)
    // ahold: the joiner holds her arena end (mt_mine_arena_tick); lad_wait: she saw this floor without his ladder, so its reveal is still to come
    // down: the ladder we want to go down ({ x, y }), told as "ldq"; his: the partner wants to; ind: the dot's text for it (mp_indicator_kind); tat: its last toast
    if (global.mt_mine == undefined) { global.mt_mine = { run: undefined, ready: false, fat: undefined, qat: undefined, ahold: false, lad_wait: false, down: undefined, his: false, ind: "", tat: 0 }; }
    return global.mt_mine;
}

function mt_mine_here() {
    return CURRENT_LOCATION_ID == LocationId.Dungeon && DUNGEON_RUNNER != undefined;
}

function mt_mine_room() {
    return asset_to_string(DUNGEON_RUNNER.current_level().gm_room);
}

// Together on our floor of our run, both builds sharing the mine.
function mt_mine_with() {
    return mt_mine_here() && !mt_mine_local()
        && mt_mine_same_floor(global.mp_partner, LocationId.Dungeon, mt_mine_st().run, DUNGEON_RUNNER.current_floor, mt_mine_room(), mp_is_host());
}

// Together on a floor whose content is shared (rocks, ores, monsters, ladder).
function mt_mine_shared_floor() {
    return mt_mine_with() && mt_mine_impl_shared(DUNGEON_RUNNER.current_level().impl, is_special_dungeon_room(room()));
}

// ... and the joiner has the host's node list of it: from here on grid events and monster poses go both ways.
function mt_mine_content() {
    return mt_mine_shared_floor() && (mp_is_host() || mt_mine_st().ready);
}

// Partner figure (MpManager.gml mp_update_ghost): in the mine only on the same floor of the same run.
function mt_mine_ghost_ok(_state) {
    return mt_mine_here() && mt_mine_same_floor(_state, LocationId.Dungeon, mt_mine_st().run, DUNGEON_RUNNER.current_floor, mt_mine_room(), mp_is_host());
}

// Grid scan (MpManager.gml mp_tick): in the mine only where the content is shared; when not, a fresh baseline the next time it is.
function mt_mine_scan_on() {
    var _on = false;
    try { _on = mt_mine_content(); } catch (_e) {}
    if (!_on) { global.mp_grid_loc = -1; }
    return _on;
}

// mp_emit_event: an event made in the mine carries run and floor, for the floor guard on the other side (mt_mine_ev_here).
function mt_mine_tag_ev(_ev) {
    if (_ev.loc != LocationId.Dungeon || _ev[$ "run"] != undefined || DUNGEON_RUNNER == undefined) { return; }
    _ev.run = mt_mine_st().run;
    _ev.mf = DUNGEON_RUNNER.current_floor; // not "f": p_fc carries its facts there
}

// mp_apply_one_event: a grid event of the partner made in the mine, applied to our grid only on the same floor.
function mt_mine_grid_event(_ev) {
    if (!mt_mine_ev_here(_ev, mt_mine_st().run, mt_mine_here() ? DUNGEON_RUNNER.current_floor : undefined, mt_mine_content())) { return false; }
    mp_grid_flush();
    return mp_apply_event(GRID, _ev, true);
}

// Host: an id for a new mine visit, from the clock (no random number: the game's own rolls stay as they are).
function mt_mine_new_run() {
    return (floor(current_time()) mod 2000000000) + 1;
}

// Our part of the state (MpManager.gml mp_write_state): undefined outside the mine.
function mt_mine_out() {
    if (!mt_mine_here() || mt_mine_local()) { return undefined; }
    var _c = mt_mine_st();
    var _host = mp_is_host();
    if (_host && _c.run == undefined) { _c.run = mt_mine_new_run(); } // the session began while he was down there
    var _lv = DUNGEON_RUNNER.current_level();
    var _o = { run: _c.run, df: DUNGEON_RUNNER.current_floor, dlv: [_lv.impl, asset_to_string(_lv.gm_room), _lv.biome], mlad: undefined, mop: mt_mon_out(),
        mpj: mt_shot_out(), aen: _lv.impl == DungeonImpl.Enemy && DUNGEON_RUNNER.finished_enemy_floor == EnemyFloorState.Finished,
        ldq: mp_ari_leaving() ? false : ((_c.down != undefined) ? true : undefined) }; // false: dying or passing out, before "cs" or "zz" say so
    if (_host) {
        if (mt_mine_content() && instance_exists(obj_dungeon_ladder_down)) {
            var _l = instance_find(obj_dungeon_ladder_down, 0);
            _o.mlad = [round(_l.x) - 8, round(_l.y)]; // where spawn_ladder made it: dungeon_init moves it 8 px right (par_ladder.gml)
        }
    }
    return _o;
}

// Sets floor _t.f of runner _r to the host's room (her itinerary rolled other rooms); false when she cannot have it.
function mt_mine_level_set(_r, _t) {
    try {
        var _rm = string_to_asset(_t.rm);
        if (_rm == undefined || !is_dungeon_room(_rm) || _t.f >= _r.itinerary.count()) { return false; }
        _r.itinerary.set(_t.f, { impl: _t.impl, gm_room: _rm, biome: _t.biome });
        _r.side_levels[_t.f] = undefined; // a treasure or ritual room of her perks on that floor is not his
        return true;
    } catch (_e) { mp_prog_err("mine_level", _e); return false; }
}

// Joiner, on each partner state: the host went to another floor (ladder, elevator, a new visit): she goes there too (E1).
function mt_mine_follow(_p) {
    if (!mt_mine_here() || mt_mine_local() || TAXI.is_traveling() || MIST.is_running() || !instance_exists(obj_ari) || mp_ari_leaving()
        || mp_scene_id() != "" || ANCHOR.get_menu(Menu.Textbox) != undefined) { return; } // not out of a talk (floor 10), a scene or her own death (MpDay.gml)
    var _c = mt_mine_st();
    var _t = mt_mine_follow_target(_p, LocationId.Dungeon, _c.run, DUNGEON_RUNNER.current_floor, mt_mine_room());
    if (_t == undefined || (_c.fat != undefined && current_time() - _c.fat < MT_MINE_FOLLOW_MS)) { return; }
    if (!mt_mine_level_set(DUNGEON_RUNNER, _t)) { return; }
    _c.fat = current_time();
    _c.run = _t.run;
    DUNGEON_RUNNER.jump_to(_t.f);
    mt_mine_hold();
}

// A floor change of ours has started: held like on the game's ladder (par_ladder.gml:176), the Dummy state takes no hit (AriFsm.gml:4082).
// A lethal hit during the taxi's fade ended it early, the arrival's fade-in then dropped the start of "dying" and the scene never ran
// (ScreenFaderMenu.gml:13-28). The state alone does not hold: unlike at the ladder she may be in a swing, a throw or a jump attack, whose
// end puts her back into Default before the fade is over (AriFsm.gml:3301, obj_ari.gml:1808), and a menu of hers keeps it from starting.
// god_mode drops every hit in any state, from this frame on (obj_ari.gml:2004). Only with a travel under way: neither ends by itself,
// both go with the figure at the room swap (obj_ari.gml:45, Game.gml:704).
function mt_mine_hold() {
    if (!TAXI.is_traveling()) { return; }
    obj_ari.fsm.change_state(PlayerState.Dummy);
    obj_ari.god_mode = true;
}

// Partner state read (MpManager.gml mp_read_state).
function mt_mine_read(_p) {
    if (!mp_is_host()) {
        if (mt_role() != "join") { mt_mon_release(); return; }
        mt_mine_follow(_p);
    }
    mt_mon_read(_p);
    mt_shot_read(_p);
}

// Hook dungeon.runner_created (enter_dungeon.gml): the host starts a run; the joiner joins his, on his floor, when he is down there.
function mt_mine_on_runner(_ctx) {
    var _c = mt_mine_st();
    _c.ready = false;
    _c.fat = undefined;
    if (mp_is_host()) { _c.run = mt_mine_new_run(); return; }
    _c.run = undefined;
    if (mt_role() != "join" || mt_mine_local()) { return; }
    var _t = mt_mine_follow_target(global.mp_partner, LocationId.Dungeon, undefined, -1, undefined);
    if (_t == undefined || !mt_mine_level_set(_ctx.runner, _t)) { return; }
    _ctx.runner.current_floor = _t.f; // enter_dungeon goes to the runner's current level after this hook
    _c.run = _t.run;
    // The elevator ride became a ride to his floor, and most floors have no elevator: the arrival would read obj_dungeon_elevator.x without
    // one and end the game (Taxi.gml:194-198; real round 26.12.2026). Without the mark she arrives at the ladder, as after a jump of his.
    ARI.used_elevator = false;
}

// The anchor cells of the nodes the mine builder writes on our grid.
function mt_mine_anchors() {
    var _out = [];
    var _n = array_length(GRID.node_object_id);
    for (var _ni = 0; _ni < _n; _ni++) {
        if (GRID.node_object_id[_ni] == undefined) { continue; }
        var _node = GRID.node_parent[_ni];
        if (_node == undefined || !mt_mine_cat_ok(object_id_to_object_category(_node.object_id))) { continue; }
        if (GRID.try_node_index_for_cell(_node.top_left_x, _node.top_left_y) == _ni) { array_push(_out, _ni); }
    }
    return _out;
}

// Host: the node list of this floor as it is now.
function mt_mine_nodes() {
    var _rows = [];
    var _a = mt_mine_anchors();
    for (var _i = 0; _i < array_length(_a); _i++) {
        var _node = GRID.node_parent[_a[_i]];
        array_push(_rows, [_node.top_left_x, _node.top_left_y, _node.object_id, _node[$ "hitpoints"] ?? -1]);
    }
    return _rows;
}

// Joiner: her own rocks, ores and the like go (his list stands for the floor). Her arena chest stays: her ladder and arena scene hold it
// (DungeonRunner.on_room_start linked_chest), his row for that cell finds it taken.
function mt_mine_wipe() {
    var _keep = instance_exists(obj_dungeon_ladder_down) ? instance_find(obj_dungeon_ladder_down, 0)[$ "linked_chest"] : undefined;
    var _a = mt_mine_anchors();
    for (var _i = 0; _i < array_length(_a); _i++) { if (GRID.node_parent[_a[_i]] != _keep) { mp_erase_object_node(GRID, _a[_i]); } }
}

function mt_mine_nodes_apply(_rows) {
    for (var _i = 0; _i < min(array_length(_rows), MT_MINE_NODES_MAX); _i++) {
        var _r = _rows[_i];
        if (!mt_mine_node_row_ok(_r)) { continue; }
        var _cat = object_id_to_object_category(_r[2]);
        var _ni = mt_mine_cat_ok(_cat) ? GRID.try_node_index_for_cell(_r[0], _r[1]) : undefined;
        if (_ni == undefined || GRID.node_object_id[_ni] != undefined) { continue; }
        // forageables are written grown, as the builder does (build_dungeon_room.gml)
        var _node = GRID.write_node(_r[0], _r[1], _r[2], (_cat == ObjectCategory.Crop) ? (CropFlag.FORAGEABLE | CropFlag.SPAWN_GROWN) : undefined);
        if (_node != undefined && _r[3] >= 0 && _node[$ "hitpoints"] != undefined) { _node.hitpoints = _r[3]; }
    }
}

// Hook dungeon.room_build_begin: the joiner's build makes no monsters of its own on a shared floor (mt_mon_spawn_filter).
function mt_mine_on_build_begin(_ctx) {
    global.mt_mon_build = true;
}

// Hook dungeon.floor_built (after build_dungeon_room, before the runner counts the floor's ladder points).
function mt_mine_on_floor_built(_ctx) {
    var _c = mt_mine_st();
    _c.ready = false;
    _c.qat = undefined;
    _c.lad_wait = false;
    global.mt_mon_build = false;
    if (!mp_local_only()) { try { mp_grid_grazed(); } catch (_e) { mp_prog_err("grid_grazed", _e); } } // straight from the farm ("Go there"): the scan that asks is still to come
    global.mp_grid_loc = -1; // a new floor in the same location: the grid scan takes a fresh baseline
    mt_mon_floor();
}

// Joiner, every frame: on a shared floor she asks for his node list until it came (mt_mine_on_event "mfl"); her own nodes stay till
// then (the runner counts the floor's ladder points from them), her grid scan and ladder wait for it.
function mt_mine_ask_tick() {
    var _c = mt_mine_st();
    if (mp_is_host() || _c.ready || mt_role() != "join" || TAXI.is_traveling() || (_c.qat != undefined && current_time() - _c.qat < MT_MINE_FOLLOW_MS)
        || !mt_mine_shared_floor()) { return; }
    _c.qat = current_time();
    mp_emit_event({ k: "mflq" });
}

// Guard dungeon.ladder_spawn: on a shared floor only the host rolls the ladder; hers comes from his state (mt_mine_ladder_tick).
function mt_mine_ladder_spawn_guard(_ctx) {
    if (!mp_is_host() && mt_mine_shared_floor()) { return false; }
    return undefined;
}

// A ladder down needs both now: the host's rule is on, and the partner is on our floor, connected, up (not passed out or dying there) and
// on a build that knows the rule.
function mt_mine_down_both() {
    if (mt_rule("mine_down") == false || !mt_mine_with()) { return false; }
    var _p = mp_scene_partner();
    return _p != undefined && _p[$ "zz"] != true && _p[$ "cs"] != "dying" && _p[$ "ldq"] != false && array_contains(_p.caps, MT_MINE_DOWN_CAP);
}

// Joiner: the host _p went down into the special room (seal, chamber) below our floor. His state has no floor to follow there.
function mt_mine_down_special(_p) {
    if (mp_is_host() || !is_struct(_p) || !mt_mine_here() || mt_mine_local()) { return false; }
    var _l = DUNGEON_RUNNER.itinerary;
    var _n = DUNGEON_RUNNER.current_floor + 1;
    return _p[$ "location_id"] != LocationId.Dungeon && _n < _l.count() && gm_room_to_location_id(_l.get(_n).gm_room) == _p[$ "location_id"];
}

// Every frame, both sides: our wish to go down ends when we walk away, travel, die, a scene starts or the partner is gone; the partner's is
// shown (toast once, then the dot) and opens our trapdoor, on a lever floor each side has her own. Both stand: the host goes, the joiner
// follows his floor (mt_mine_follow), into a special room by her own ladder.
function mt_mine_down_tick() {
    var _c = mt_mine_st();
    var _both = mt_mine_down_both();
    var _busy = !instance_exists(obj_ari) || TAXI.is_traveling() || mp_scene_id() != "" || mp_ari_leaving();
    if (_c.down != undefined && (_busy || point_distance(obj_ari.x, obj_ari.y, _c.down.x, _c.down.y) > MT_MINE_DOWN_NEAR)) { _c.down = undefined; }
    if (_c.down != undefined && !_both) {
        _c.down = undefined;
        if (mt_mine_down_special(mp_scene_partner())) { mt_mine_descend(); }
    }
    var _his = _both && global.mp_partner[$ "ldq"] == true;
    if (_his && !_c.his && _c.down == undefined) { mp_presence_toast("mine_down_ask", true); }
    _c.his = _his;
    if (_his) { with obj_dungeon_ladder_down { self.try_open(); } } // par_ladder.gml: only a shut one does something
    _c.ind = _busy ? "" : ((_c.down != undefined) ? "scene_waiting_ladder" : (_his ? "scene_waiting_ladder_ask" : ""));
    if (_c.ind == "" || mt_indicator_enabled()) { _c.tat = current_time(); }
    else if (current_time() - _c.tat >= MT_MINE_DOWN_AGAIN_MS) {
        _c.tat = current_time();
        mp_presence_toast((_c.down != undefined) ? "mine_down_wait" : "mine_down_ask", _c.down == undefined);
    }
    if (!mp_is_host() || _c.down == undefined || !_his) { return; }
    _c.down = undefined; // on the last floor no travel starts: once per use
    mt_mine_descend();
}

// Host: down as on the game's ladder, she follows. Joiner: only into a special room (mt_mine_down_special).
function mt_mine_descend() {
    TANGO.play("SoundEffects/Entrances/LadderDescend");
    DUNGEON_RUNNER.proceed();
    mt_mine_hold(); // not on the last floor (no travel)
}

// Guard interact.ladder_down_action: both needed, using it is the wish to go down. Else the host's own ladder is the game's, and hers with
// the host on her floor takes him down; she follows (mt_mine_follow).
function mt_mine_ladder_down_guard(_ctx) {
    if (room() == rm_mines_entry || !mt_mine_with()) { return undefined; }
    if (mt_mine_down_both()) {
        var _c = mt_mine_st();
        var _again = _c.down != undefined; // she waits already: said once, then the dot
        _c.down = { x: _ctx.subject.x, y: _ctx.subject.y };
        if (!_again && global.mp_partner[$ "ldq"] != true) { mp_presence_toast("mine_down_wait", false); }
        return false;
    }
    if (mp_is_host()) { return undefined; }
    mp_emit_event({ k: "mdq" });
    return false;
}

// ui.menu_opened, Menu.Elevator (MpMenu.gml mt_on_menu_opened): the game's button starts a run of her own, and that lands on his floor, the one
// she stands on (lab 14, 23.12.2026: the same floor again, no message). With the host on her floor it asks him like her ladder.
function mt_mine_elev_opened(_menu) {
    if (mp_is_host() || !mt_mine_with()) { return; }
    var _l = _menu.backplate.children;
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _cb = _l[_i].event_callbacks.tap;
        if (_cb != undefined) { _l[_i].set_tap_callback(mt_mine_elev_tap, [_menu, _cb.func, _cb.arg_array[0], _cb.arg_array[1]], true); }
    }
}

// _flr, _cur: the button's floor and the current one as the menu counts them (0: the surface, that is each one's own; 5: floor 4 of the run).
function mt_mine_elev_tap(_menu, _func, _flr, _cur) {
    if (_flr == 0 || _flr == _cur || !mt_mine_with()) { _func(_flr, _cur); return; }
    _menu.close();
    mp_emit_event({ k: "mdq", el: _flr - 1 });
}

// Host: a floor the elevator offers him (ElevatorMenu.gml), other than _f, the one he is on.
function mt_mine_elev_ok(_el, _f) {
    return mt_mine_floor_ok(_el) && _el != _f && _el <= MAXIMUM_REACHED_DUNGEON_LEVEL && dungeon_level_contains_elevator(_el);
}

function mt_mine_ladder_open() {
    for (var _i = 0; _i < instance_number(obj_dungeon_ladder_down); _i++) {
        var _l = instance_find(obj_dungeon_ladder_down, _i);
        if (_l.state == LadderState.Spawned || _l.state == LadderState.TrapdoorOpening) { return true; }
    }
    return false;
}

// Joiner: the host's ladder is in his state (_have) or not. True when its reveal happens now (she saw this floor without it), false when
// it was open before she came, undefined while it is not there.
function mt_mine_ladder_fresh(_c, _have) {
    if (!_have) { _c.lad_wait = true; return undefined; }
    var _f = _c.lad_wait;
    _c.lad_wait = false;
    return _f;
}

// Joiner, every frame: the host's ladder of this floor where he has it.
function mt_mine_ladder_tick() {
    if (mp_is_host() || !mt_mine_content() || instance_exists(obj_dungeon_ladder_down)) { return; }
    var _c = mt_mine_st();
    var _l = global.mp_partner[$ "mlad"];
    var _fresh = mt_mine_ladder_fresh(_c, mt_mine_xy_ok(_l));
    if (_fresh == undefined) { return; }
    // As DungeonRunner.spawn_ladder makes it. One that was open before she came just stands there: no reveal sound, no opening, no dirt (AP-59).
    if (_fresh) { TANGO.play("SoundEffects/Entrances/ExitReveal", _l[0], _l[1]); }
    var _o = instance_create_depth(_l[0], _l[1], 0, obj_dungeon_ladder_down);
    _o.state = _fresh ? LadderState.TrapdoorOpening : LadderState.Spawned;
    _o.dungeon_init();
    if (!_fresh) { return; }
    static BUNDLE = new ParticleDustBundle().set_gravity_increase(0);
    repeat BUNDLE.get_instances() {
        var _d = create_debris(_l[0] + BUNDLE.get_x_offset(), _l[1] + BUNDLE.get_y_offset(), _o.depth - 1, spr_part_rundirt, BUNDLE);
        _d.__mt = 2; // ours: never sent back (mt_pf_fx_scan)
    }
}

// Joiner, every frame on an arena floor: her end waits for the host's (mt_mine_arena_next).
function mt_mine_arena_tick() {
    var _c = mt_mine_st();
    if (mp_is_host() || !mt_mine_here() || DUNGEON_RUNNER.current_level().impl != DungeonImpl.Enemy) { _c.ahold = false; return; }
    var _with = false;
    try { _with = mt_mine_shared_floor(); } catch (_e) {}
    var _n = mt_mine_arena_next(DUNGEON_RUNNER.finished_enemy_floor, _c.ahold, _with && global.mp_partner[$ "aen"] == true, _with);
    DUNGEON_RUNNER.finished_enemy_floor = _n[0];
    _c.ahold = _n[1];
}

// Hook dungeon.treasure_chest (Breakables.gml, the chest's opening ended, before its drops): the partner's opens too.
function mt_mine_on_chest(_ctx) {
    var _n = _ctx[$ "node"];
    if (_n == undefined || _n[$ "__mt_rc"] == true || !mt_mine_content()) { return; } // __mt_rc: opened for the partner, not told back
    mp_emit_event({ k: "mchest", cx: _n.top_left_x, cy: _n.top_left_y, oid: _n.object_id });
}

// The open interaction of altar _a (obj_dungeon_ritual_altar.gml: its roll, its opening).
function mt_mine_altar_open(_a) {
    for (var _j = 0; _j < _a.interactions.count(); _j++) {
        var _it = _a.interactions.get(_j);
        if (_it[$ "local_key"] == "misc_local/open") { _it.callback(); return; }
    }
}

// Every frame: an altar opened here goes to the partner once (only together on the floor: opened alone, it is told when she comes).
function mt_mine_altar_tick() {
    if (!mt_mine_content()) { return; }
    for (var _i = 0; _i < instance_number(obj_dungeon_ritual_altar); _i++) {
        var _a = instance_find(obj_dungeon_ritual_altar, _i);
        if (_a.prize != undefined && mt_mine_once(_a, "__mt_done")) { mp_emit_event({ k: "malt", x: round(_a.x), y: round(_a.y) }); }
    }
}

// Every frame (MpBoot.gml).
function mt_mine_frame() {
    global.mt_mon_build = false; // a build that threw ends here too
    mt_mine_down_tick();
    mt_mine_ask_tick();
    mt_mine_ladder_tick();
    mt_mine_arena_tick();
    mt_mine_altar_tick();
    mt_mon_frame();
    mt_shot_frame();
}

// mchest, malt: the partner opened a chest or the altar of this floor; it opens here too, with her own roll (E2), once.
function mt_mine_on_open(_ev) {
    // the altar is a room object, it needs no node list (a malt sent as she arrives comes before her mfl)
    var _on = (_ev.k == "malt") ? mt_mine_shared_floor() : mt_mine_content();
    if (!mt_mine_ev_here(_ev, mt_mine_st().run, mt_mine_here() ? DUNGEON_RUNNER.current_floor : undefined, _on)) { return; }
    if (_ev.k == "malt") {
        if (!mt_is_number(_ev[$ "x"]) || !mt_is_number(_ev[$ "y"])) { return; }
        for (var _i = 0; _i < instance_number(obj_dungeon_ritual_altar); _i++) {
            var _a = instance_find(obj_dungeon_ritual_altar, _i);
            if (point_distance(_a.x, _a.y, _ev.x, _ev.y) <= 8 && _a.prize == undefined && mt_mine_once(_a, "__mt_done")) { mt_mine_altar_open(_a); }
        }
        return;
    }
    if (!mt_mine_cell_ok(_ev[$ "cx"]) || !mt_mine_cell_ok(_ev[$ "cy"])) { return; }
    var _ni = GRID.try_node_index_for_cell(_ev.cx, _ev.cy);
    var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    if (_n == undefined || _n.object_id != _ev[$ "oid"] || _n.top_left_x != _ev.cx || _n.top_left_y != _ev.cy || !mt_mine_chest_ok(_n)) { return; }
    _n.__mt_rc = true;
    breakable_open_chest(_n);
}

// Events mdq, mflq, mfl, mchest, malt (and the monster and shot ones, MpMineMon.gml, MpMineShot.gml). True when the event was one of them.
function mt_mine_on_event(_ev, _pid) {
    var _k = _ev.k;
    if (mt_mon_on_event(_ev, _pid) || mt_shot_on_event(_ev)) { return true; }
    if (_k == "mchest" || _k == "malt") { mt_mine_on_open(_ev); return true; }
    if (_k != "mdq" && _k != "mflq" && _k != "mfl") { return false; }
    var _c = mt_mine_st();
    var _f = mt_mine_here() ? DUNGEON_RUNNER.current_floor : undefined;
    if (_k == "mfl") {
        if (mp_is_host() || _c.ready || !mt_mine_ev_here(_ev, _c.run, _f, mt_mine_shared_floor()) || !is_array(_ev[$ "n"])) { return true; } // ready: a late answer to an earlier ask would undo what changed since
        mt_mine_wipe(); // what came between his list and ours: his list is the floor
        mt_mine_nodes_apply(_ev.n);
        _c.ready = true;
        global.mp_grid_loc = -1; // the scan starts from his list, not from her wipe
        return true;
    }
    if (!mp_is_host() || !mt_mine_ev_here(_ev, _c.run, _f, mt_mine_shared_floor() || (_k == "mdq" && mt_mine_with()))) { return true; }
    if (_k == "mflq") { if (!TAXI.is_traveling()) { mp_emit_event({ k: "mfl", n: mt_mine_nodes() }); } return true; } // she asks again
    // mdq: her ladder (rule mine_down off) takes both down, her elevator (el) takes both to that floor, if he is free to go and his ladder is open or he may go there
    if (TAXI.is_traveling() || MIST.is_running() || !instance_exists(obj_ari) || mp_ari_leaving()) { return true; } // dying: her ladder is hers again once he is gone
    if (_ev[$ "el"] != undefined) {
        if (!mt_mine_elev_ok(_ev.el, _f)) { return true; }
        TANGO.play("SoundEffects/Entrances/ElevatorUse"); // as ElevatorMenu.gml
        ARI.used_elevator = true;
        enter_dungeon(_ev.el);
        mt_mine_hold(); // he may stand among monsters, not at the elevator
        return true;
    }
    if (!mt_mine_ladder_open() || mt_mine_down_both()) { return true; } // both needed: only her "ldq" counts (she had not read the rule yet)
    mt_mine_descend();
    return true;
}
