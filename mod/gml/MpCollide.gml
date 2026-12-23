// Players block each other. The engine moves obj_ari natively and only collides it with the grid, so the
// partner figure cannot simply be made solid: each frame a step that newly overlaps the partner is undone,
// per axis, so the player slides along the partner instead of walking through.
#macro MP_COLLIDE_HALF_W 7   // px left/right of the feet that count as body (about one cell)
#macro MP_COLLIDE_HALF_H 4   // px up/down of the feet
#macro MP_COLLIDE_MAX_STEP 8 // px per frame; more is a placement, not a step (run 2, mount 3.2, misc.toml:613-633)
#macro MP_PAIR_HOLD_MS    1000 // a blocked table spot is kept this long before the fallback (a villager passing through)

global.mp_coll_px = undefined;   // player position at the previous frame
global.mp_coll_py = undefined;

function mp_collide_hits(_x, _y) {
    with obj_mp_ghost {
        if self.visible && abs(self.x - _x) < MP_COLLIDE_HALF_W * 2 && abs(self.y - _y) < MP_COLLIDE_HALF_H * 2 { return true; }
    }
    return false;
}

function mp_collide_tick() {
    if !instance_exists(obj_ari) { global.mp_coll_px = undefined; return; }
    var _nx = obj_ari.x, _ny = obj_ari.y;
    var _px = global.mp_coll_px, _py = global.mp_coll_py;
    global.mp_coll_px = _nx;
    global.mp_coll_py = _ny;
    // Scenes move the player by script and must never get stuck on the partner.
    if _px == undefined || MIST.is_running() || TAXI.is_traveling() { return; }
    // Only normal walking: lying down (bed), kissing, tools and scripted moves place the player on purpose.
    if obj_ari.fsm.current_state_id() != PlayerState.Default { return; }
    // A jump is a placement: the world copy puts the joiner on the host's spot (MpWorld mp_world_apply), the double
    // bed shifts sleepers 10 px apart (MpDay mp_bed_side_tick). Undoing it would put her back into a wall.
    if abs(_nx - _px) > MP_COLLIDE_MAX_STEP || abs(_ny - _py) > MP_COLLIDE_MAX_STEP { return; }
    if (_nx == _px && _ny == _py) || !mp_collide_hits(_nx, _ny) || mp_collide_hits(_px, _py) { return; }
    if !mp_collide_hits(_px, _ny) { obj_ari.x = _px; }        // blocked sideways: keep the vertical step
    else if !mp_collide_hits(_nx, _py) { obj_ari.y = _py; }   // blocked vertically: keep the sideways step
    else { obj_ari.x = _px; obj_ari.y = _py; }
    global.mp_coll_px = obj_ari.x;
    global.mp_coll_py = obj_ari.y;
}

// ---------------------------------------------------------------- partner figure in a shared scene
// The scene puts both players on one spot and the partner figure stands beside the local player (obj_mp_ghost.gml). A scene
// with villagers around could put it inside one of them or inside a wall, so the spot is picked, not fixed.

// Any scene actor (villager, cameo, animal) inside the body box around _x, _y. The local player is never that close
// to a spot (the nearest is MP_PAIR_DX away).
function mp_pair_actor_at(_x, _y) {
    var _kinds = [par_NPC, obj_cameo, par_animal];
    var _hit = false;
    for (var _k = 0; _k < array_length(_kinds); _k++) {
        with (_kinds[_k]) {
            if abs(self.x - _x) < MP_COLLIDE_HALF_W * 2 && abs(self.y - _y) < MP_COLLIDE_HALF_H * 2 { _hit = true; }
        }
        if _hit { return true; }
    }
    return false;
}

function mp_pair_solid_at(_x, _y) {
    if GRID == undefined { return false; }
    var _ni = GRID.try_node_index_for_room_position(_x, _y);
    return _ni == undefined || GRID.node_collideable[_ni]; // as the game's own check_collision (Collision.gml:12-16)
}

// A spot { x, y, seat } from the local player at _ax, _ay is free: a chair only while she sits (it is solid in the grid, the
// seat marker is the place), anything else on free ground unless the table puts her over it (over); no scene actor in either.
function mp_pair_spot_ok(_ax, _ay, _o, _sit) {
    if mp_pair_actor_at(_ax + _o.x, _ay + _o.y) { return false; }
    return (_o[$ "seat"] == true) ? _sit : _o[$ "over"] == true || !mp_pair_solid_at(_ax + _o.x, _ay + _o.y);
}

// Where Ari is going: the end of her scene walk (AriFsm.gml Pathfind, its list of points runs backwards), else where she stands.
function mp_pair_goal() {
    var _st = obj_ari.fsm.current_state();
    if _st.state_id != PlayerState.Pathfind { return obj_ari; }
    var _l = _st.pathfinding_agent.todo_list();
    return _l.is_empty() ? obj_ari : _l.get(0);
}

// Offset { x, y, seat } from the local player for ghost _g. The scene table's spot (mp_pair_pref, MpSceneTogether.gml) first:
// of its stations the one Ari stands at or is about to (by, kept in mp_pair_now); a chair spot is the nearest free chair at Ari's
// table while she sits (found again when she changes chairs; kept while she eats there, a standing animation), else not used; a
// blocked spot is kept MP_PAIR_HOLD_MS, then its fallback; then the kept pick while it is free, then the default side (host sees
// her right, joiner left), the other side, behind, in front, then the same four twice as far. An entirely blocked spot hides the
// ghost until there is room. Checked when the player moved and every 15th frame (a villager walking into it).
function mp_pair_offset(_g) {
    var _ax = obj_ari.x, _ay = obj_ari.y;
    var _o = _g.mp_pair_off;
    _g.mp_pair_n++;
    var _moved = _g.mp_pair_ax != _ax || _g.mp_pair_ay != _ay;
    var _due = _moved || (_g.mp_pair_n % 15) == 0;
    if _g.mp_pair_ax == undefined || abs(_g.mp_pair_ax - _ax) > MP_COLLIDE_MAX_STEP || abs(_g.mp_pair_ay - _ay) > MP_COLLIDE_MAX_STEP { _g.mp_pair_gl = undefined; } // a cut: no walk to the new spot
    _g.mp_pair_ax = _ax;
    _g.mp_pair_ay = _ay;
    if !_due { return _o; }
    var _sit = obj_ari.par.base_animation() == AnimationName.Sit || (!_moved && _o != undefined && _o[$ "seat"] == true);
    var _to = mp_pair_goal();
    var _pf = mp_st_spot_by(_g.mp_pair_pref, _ax, _ay, _to.x, _to.y, _g[$ "mp_pair_now"]);
    _g.mp_pair_now = _pf;
    if _pf != undefined {
        var _p = undefined;
        if _pf.seat { _p = _sit ? mp_st_seat_near(_pf[$ "seats"], _ax, _ay, mp_pair_actor_at) : undefined; }
        else if mp_pair_spot_ok(_ax, _ay, _pf, _sit) { _p = _pf; }
        if _p != undefined {
            _g.mp_pair_blk = undefined;
            _g.mp_pair_off = { x: _p.x, y: _p.y, seat: _p.seat, pref: true };
            if _p.seat && _p[$ "f"] != undefined { _g.mp_pair_off.f = _p.f; }
            return _g.mp_pair_off;
        }
        // blocked, not just unused (a chair spot while Ari stands): keep the table spot a moment before the fallback
        var _blocked = !_pf.seat || _sit;
        if !_blocked { _g.mp_pair_blk = undefined; }
        else if _g.mp_pair_blk == undefined { _g.mp_pair_blk = current_time(); }
        if _blocked && _o != undefined && _o[$ "pref"] == true && current_time() - _g.mp_pair_blk < MP_PAIR_HOLD_MS { return _o; }
        var _a = _pf[$ "alt"];
        if _a != undefined && mp_pair_spot_ok(_ax, _ay, _a, _sit) {
            _g.mp_pair_off = { x: _a.x, y: _a.y, seat: _a.seat };
            return _g.mp_pair_off;
        }
    }
    if _o != undefined && _o[$ "seat"] != true && mp_pair_spot_ok(_ax, _ay, _o, _sit) { return _o; }
    var _d = _g.mp_pair;
    for (var _m = 1; _m <= 2; _m++) {
        var _c = [[_d * _m, 0], [-_d * _m, 0], [0, -abs(_d) * _m], [0, abs(_d) * _m]];
        for (var _i = 0; _i < 4; _i++) {
            if !mp_pair_actor_at(_ax + _c[_i][0], _ay + _c[_i][1]) && !mp_pair_solid_at(_ax + _c[_i][0], _ay + _c[_i][1]) {
                _g.mp_pair_off = { x: _c[_i][0], y: _c[_i][1], seat: false };
                return _g.mp_pair_off;
            }
        }
    }
    _g.mp_pair_off = undefined;
    return undefined;
}
