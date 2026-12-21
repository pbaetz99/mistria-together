// AP-59 world: what the partner's actions look like on this screen, drawn here from data already sent (no new rate, no new kind).
// Picture only: nothing in this file changes the world, an inventory, the digest or who has the last word.
#macro obj_mt_item_fly object("obj_mt_item_fly")
#macro MT_WV_FLY_FRAMES 14      // a picked-up stack's flight to her hands
#macro MT_WV_PICK_RANGE 48      // px: it flies only when she stands this close to where it lay
#macro MT_WV_THROW_RANGE 240    // px: an "isp" start point farther from the landing is not believed
#macro MT_WV_DOOR_PAD 12        // px around a door's cells in which her figure holds it open
#macro MT_WV_BIRD_RANGE 48      // obj_bird.gml check_for_spook
#macro MT_WV_SND_GAP 100       // ms: the same item sound again sooner belongs to the same drop

global.mt_wv_last = undefined;  // her position at the last frame: [x, y]

// Host, every tick: the weather the joiner follows. During a rain spell the host's weather is the spell's storm, which belongs to
// that room (event "rspl"); she must not follow it everywhere, or the game waters her whole farm (Weather.gml set_weather).
function mt_wv_wthr_out(_weather, _spell, _forecast, _day) {
    if (_spell == true && is_array(_forecast)) { return _forecast[_day] ?? _weather; }
    return _weather;
}

// Receiver of "isp": where the stack started its flight, from the event's "sx"/"sy" (a few bytes, only on a flying stack), or undefined.
// A partner without the fields, or a nonsense value, gives the old behaviour: the stack appears where it lands.
function mt_wv_isp_start(_ev) {
    var _sx = _ev[$ "sx"], _sy = _ev[$ "sy"];
    if (!is_real(_sx) || !is_real(_sy) || !is_real(_ev[$ "x"]) || !is_real(_ev[$ "y"])) { return undefined; }
    if (point_distance(_sx, _sy, _ev.x, _ev.y) > MT_WV_THROW_RANGE) { return undefined; }
    return [_sx, _sy];
}

// Her visible figure on this screen, or undefined.
function mt_wv_ghost() {
    var _r = undefined;
    with (obj_mp_ghost) { if (self.visible) { _r = self; } }
    return _r;
}

// Her drop and pickup sounds are played here when "isp"/"ipk" arrive (tango_play: TANGO.play would be hooked and sent back).
// They are not on the transient list: a burst of drops or magnet pickups would fill it (MpToolSound.gml).
// The game's drop_item plays one sound for the whole call, we get one event per stack: the same sound again within MT_WV_SND_GAP ms stays silent.
function mt_wv_item_sound(_name, _x, _y) {
    var _l = __mt_runtime()[$ "wv_snd"] ?? {};
    if (current_time() - (_l[$ _name] ?? -MT_WV_SND_GAP) < MT_WV_SND_GAP) { return; }
    _l[$ _name] = current_time();
    __mt_runtime().wv_snd = _l;
    if (TANGO != undefined && TANGO.name_exists(_name)) { tango_play(_name, _x, _y, 1.0); }
}

// Receiver of "ipk" in this room: the stack is gone (the caller destroys the real one), a picture of it flies to her hands.
// A copy still in the air was thrown and bounced off something (MpItems.gml sends "ipk", then a new "isp"): no pickup, no picture, no sound.
function mt_wv_ipk_fly(_i) {
    if (!instance_exists(_i) || _i.move_x || _i.move_y) { return; }
    mt_wv_item_sound("SoundEffects/Inventory/ItemPickup", _i.x, _i.y);
    var _g = mt_wv_ghost();
    if (_g == undefined) { return; }
    if (point_distance(_i.x, _i.y, _g.x, _g.y) > MT_WV_PICK_RANGE) { return; }
    var _f = instance_create_depth(_i.x, _i.y + (_i[$ "draw_y_offset"] ?? 0), _i.depth - 1, obj_mt_item_fly);
    _f.sprite_index = _i.sprite_index;
}

// Is her figure at the door's cells (tile_collision_box, in cells)?
function mt_wv_in_box(_b, _gx, _gy) {
    return _gx >= _b.x1 * 8 - MT_WV_DOOR_PAD && _gx <= (_b.x2 + 1) * 8 + MT_WV_DOOR_PAD
        && _gy >= _b.y1 * 8 - MT_WV_DOOR_PAD && _gy <= (_b.y2 + 1) * 8 + MT_WV_DOOR_PAD;
}

// Every frame: doors open for her figure and close behind it. The game's own request_open plays swing and sound; one extra request
// is held while she stands in the doorway (the game only looks for obj_ari) and given back when she leaves or is gone.
function mt_wv_door_frame(_g) {
    with (obj_door) {
        var _held = self[$ "mt_gh"] ?? false;
        if (_g != undefined && mt_wv_in_box(self.tile_collision_box, _g.x, _g.y)) {
            if (!_held) {
                if (self.state == OpenStateId.Closed || self.state == OpenStateId.Closing) { self.request_open(2); }
                self.mt_gh = true;
                self.requests += 1;
            }
        } else if (_held) {
            self.mt_gh = false;
            self.requests = max(self.requests - 1, 0);
        }
    }
}

// Every frame: grass, crops and bushes under her feet sway as under a villager (par_NPC.gml:1626); the game guards sound and sway itself.
function mt_wv_walk_frame(_g) {
    var _moved = global.mt_wv_last == undefined || global.mt_wv_last[0] != _g.x || global.mt_wv_last[1] != _g.y;
    global.mt_wv_last = [_g.x, _g.y];
    var _ni = GRID.try_node_index_for_room_position(_g.x, _g.y);
    if (_ni == undefined || GRID.node_object_id[_ni] == undefined) { return; }
    var _n = GRID.node_parent[_ni];
    var _r = (_n == undefined) ? undefined : _n[$ "renderer"];
    if (_r != undefined && instance_exists(_r)) { _r.collide(_moved, _g.cardinal); }
}

// Every frame: a perched bird near her figure flies up, as for obj_ari (the flag check_for_spook reads). Birds stay per player.
function mt_wv_bird_frame(_g) {
    with (obj_bird) {
        if (self.shadow_offset >= 32 || self.target == undefined || !instance_exists(self.target)) { continue; }
        var _s = self.fsm.current_state_id();
        if (_s != BirdState.Idle && _s != BirdState.Animate) { continue; }
        if (point_distance(self.x, self.y, _g.x, _g.y) < MT_WV_BIRD_RANGE) { self.target.spook_bird = true; }
    }
}

// Receiver of "hit" in this room: the tree or rock shakes as for the one who hit it (Chop.gml:134, Pick.gml:148).
// Her hand-shake of a tree changes no hit points, so no "hit" event comes: its rustle sound moves the tree here (Interact.gml plays it at the node).
function mt_wv_rustle(_x, _y) {
    var _ni = GRID.try_node_index_for_cell(floor(_x / 8), floor(_y / 8));
    var _node = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    if (_node != undefined && object_id_to_object_category(_node.object_id) == ObjectCategory.Tree) { mt_wv_hit_shake(_node); }
}

function mt_wv_hit_shake(_node) {
    var _r = _node[$ "renderer"];
    if (_r == undefined || !instance_exists(_r)) { return; }
    if (object_id_to_object_category(_node.object_id) == ObjectCategory.Tree) { rot_traumatize(_r, 0.6); } else { traumatize(_r, 0.4); }
}

// Once per frame (MpBoot.gml). Cheap when she is not on this screen: the door loop only gives back a held request.
function mt_wv_frame() {
    var _g = mt_wv_ghost();
    mt_wv_door_frame(_g);
    if (_g == undefined) { global.mt_wv_last = undefined; return; }
    mt_wv_walk_frame(_g);
    mt_wv_bird_frame(_g);
}
