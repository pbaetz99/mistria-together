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
