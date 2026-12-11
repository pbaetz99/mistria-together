// Players block each other. The engine moves obj_ari natively and only collides it with the grid, so the
// partner figure cannot simply be made solid: each frame a step that newly overlaps the partner is undone,
// per axis, so the player slides along the partner instead of walking through.
#macro MP_COLLIDE_HALF_W 7   // px left/right of the feet that count as body (about one cell)
#macro MP_COLLIDE_HALF_H 4   // px up/down of the feet
#macro MP_COLLIDE_MAX_STEP 8 // px per frame; more is a placement, not a step (run 2, mount 3.2, misc.toml:613-633)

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

// Offset { x, y } from the local player for ghost _g. The default side (host sees her right, joiner left) first, then the other
// side, behind, in front, then the same four twice as far. An entirely blocked spot hides the ghost until there is room.
// The pick stays while it is free; it is checked when the player moved and every 15th frame (a villager walking into it).
function mp_pair_offset(_g) {
    var _ax = obj_ari.x, _ay = obj_ari.y;
    var _o = _g.mp_pair_off;
    _g.mp_pair_n++;
    var _due = _g.mp_pair_ax != _ax || _g.mp_pair_ay != _ay || (_g.mp_pair_n % 15) == 0;
    _g.mp_pair_ax = _ax;
    _g.mp_pair_ay = _ay;
    if !_due { return _o; }
    if _o != undefined && !(mp_pair_actor_at(_ax + _o.x, _ay + _o.y) || mp_pair_solid_at(_ax + _o.x, _ay + _o.y)) { return _o; }
    var _d = _g.mp_pair;
    for (var _m = 1; _m <= 2; _m++) {
        var _c = [[_d * _m, 0], [-_d * _m, 0], [0, -abs(_d) * _m], [0, abs(_d) * _m]];
        for (var _i = 0; _i < 4; _i++) {
            if !mp_pair_actor_at(_ax + _c[_i][0], _ay + _c[_i][1]) && !mp_pair_solid_at(_ax + _c[_i][0], _ay + _c[_i][1]) {
                _g.mp_pair_off = { x: _c[_i][0], y: _c[_i][1] };
                return _g.mp_pair_off;
            }
        }
    }
    _g.mp_pair_off = undefined;
    return undefined;
}
