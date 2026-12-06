// Chests anywhere (docs/PLAN-CHESTS-ANYWHERE.md): a storage chest can be put down in every saved location, not only
// on the farm and in the houses. The game decides in three places (Furniture.gml): the preview and write_furniture_to_location
// both need the location in proto.placeable_locations, and the rule grid is only looked at inside that list.
//  - mp_chests_patch (once): marks each storage chest prototype with the vanilla list + rule, then adds the new locations to its list.
//  - mp_chests_rule_tick: in a location that was NOT in the vanilla list the rule grid is None (the new places have no
//    "Placeable" tile flag); in every other location it is the vanilla rule again, so farm and houses behave as before.
//  - mp_chests_guard (furniture.place_guard): collision is never checked by the game (can_write_object_on_node gets
//    can_overlap_collision = true), so in the new locations a footprint over collision, a door zone or a dig / NPC farm tile is vetoed.
// Nothing here is multiplayer-only: Solo gets the same chests. A partner's chest arrives through fspawn with
// global.mp_chests_apply set (MpMutations.gml), so it is never judged by the local rules.

#macro MP_CHESTS_NPC_INTERIORS false // true: NPC buildings take chests too. They are not saved by the game (Location.serializable), so this also makes them saved; contents of such a room were never persisted before
#macro MP_CHESTS_DOOR_MARGIN 3       // cells kept free around a door, room transition or ladder
#macro MP_CHESTS_TOAST_MS 1500       // at most one "can't put a chest here" toast per this many milliseconds (current_time runs in Solo too)

// Left out: appliances and special chests (they belong to a place or a story), story rooms (a chest there could block a scene).
global.mp_chests_skip_names = ["stable_storage", "dragon_chest", "mimic", "festival", "icebox", "fridge"];
global.mp_chests_skip_locs  = ["water_seal", "earth_seal", "fire_seal", "ruins_seal", "void_seal", "priestess_quarters", "narrows_secret", "beach_secret"];

global.mp_chests_patched = false;
global.mp_chests_apply   = false; // true while a partner's chest is loaded into the grid (MpMutations.gml, fspawn)
global.mp_chests_protos  = [];
global.mp_chests_loc     = undefined; // location the rule grids were last set for
global.mp_chests_toast   = -MP_CHESTS_TOAST_MS;

// Locations that take a chest on top of the vanilla ones: saved ones (never the dungeon); NPC buildings with the constant.
function mp_chests_location_ok(_i) {
    var _l = LOCATIONS[_i];
    if _l == undefined || _i == LocationId.Dungeon || array_contains(global.mp_chests_skip_locs, location_id_to_string(_i)) { return false; }
    if _l.serializable { return true; }
    if !MP_CHESTS_NPC_INTERIORS || _l.building == undefined { return false; }
    return _i != string_to_location_id("abandoned_mines") && _i != string_to_location_id("abandoned_pit");
}

// A storage chest of the player (not the shipping bin, not the quest turn-in box, none of the skip list).
function mp_chests_is_chest(_p) {
    var _ic = _p[$ "interaction_chest"];
    if _ic == undefined || !_ic.belongs_to_ari || _ic.shipping_bin { return false; }
    var _n = object_id_to_string(_p.object_id);
    for (var i = 0; i < array_length(global.mp_chests_skip_names); i++) {
        if string_pos(global.mp_chests_skip_names[i], _n) > 0 { return false; }
    }
    return true;
}

function mp_chests_patch() {
    if global.mp_chests_patched || NODE_PROTOTYPES == undefined || LOCATIONS == undefined { return; }
    global.mp_chests_patched = true;
    var _new = [];
    for (var i = 0; i < LocationId.LEN; i++) {
        if mp_chests_location_ok(i) {
            if MP_CHESTS_NPC_INTERIORS { LOCATIONS[i].serializable = true; }
            array_push(_new, i);
        }
    }
    for (var i = 0; i < array_length(NODE_PROTOTYPES); i++) {
        var _p = NODE_PROTOTYPES[i];
        if _p == undefined || _p[$ "category_id"] != ObjectCategory.Furniture || !mp_chests_is_chest(_p) { continue; }
        var _vanilla = [];
        array_copy(_vanilla, 0, _p.placeable_locations, 0, array_length(_p.placeable_locations));
        var _rule = ds_grid_create(ds_grid_width(_p.rule_grid), ds_grid_height(_p.rule_grid));
        ds_grid_copy(_rule, _p.rule_grid);
        _p.mp_chest = { locs: _vanilla, rule: _rule };
        for (var j = 0; j < array_length(_new); j++) {
            if !array_contains(_p.placeable_locations, _new[j]) { array_push(_p.placeable_locations, _new[j]); }
        }
        array_push(global.mp_chests_protos, _p);
    }
    show_debug_message("[MOMI-MP] chests anywhere: " + string(array_length(global.mp_chests_protos)) + " chests, "
        + string(array_length(_new)) + " extra locations");
}

// The rule grid follows the room: None where the vanilla list does not reach, the game's own rule everywhere else.
function mp_chests_rule_tick() {
    var _loc = CURRENT_LOCATION_ID;
    if _loc == global.mp_chests_loc { return; }
    global.mp_chests_loc = _loc;
    for (var i = 0; i < array_length(global.mp_chests_protos); i++) {
        var _p = global.mp_chests_protos[i];
        var _m = _p.mp_chest;
        if array_contains(_m.locs, _loc) {
            ds_grid_copy(_p.rule_grid, _m.rule);
        } else {
            ds_grid_set_region(_p.rule_grid, 0, 0, ds_grid_width(_p.rule_grid) - 1, ds_grid_height(_p.rule_grid) - 1, TileFlag.None);
        }
    }
}

function mp_chests_tick() {
    mp_chests_patch();
    if global.mp_chests_patched && instance_exists(obj_ari) { mp_chests_rule_tick(); }
}

function mp_chests_cell_blocked(_g, _ni) {
    var _f = _g.node_flags[_ni] ?? 0;
    return _g.node_collideable[_ni]
        || has_flag(_f, TileFlag.NpcFarm) || has_flag(_f, TileFlag.DigSite)
        || has_flag(_f, TileFlag.DigSiteSpecial) || has_flag(_f, TileFlag.Unbreakable);
}

function mp_chests_near_door(_x, _y, _w, _h) {
    var _d = MP_CHESTS_DOOR_MARGIN;
    return collision_rectangle((_x - _d) * 8, (_y - _d) * 8, (_x + _w + _d) * 8, (_y + _h + _d) * 8,
        [obj_roomtransition, obj_door, obj_home_door, obj_pq_door, obj_tower_ladder_up, obj_tower_ladder_down]) != undefined;
}

function mp_chests_blocked(_c) {
    var _g = _c.grid;
    var _p = _c.proto;
    var _r = furniture_size(furniture_calc_rot_to_rotation_matrix(furniture_rotation_amount(_c.rotation, _p), _p), _p);
    for (var i = 0; i < _r.x; i++) {
        for (var j = 0; j < _r.y; j++) {
            var _ni = _g.try_node_index_for_cell(_c.x + i, _c.y + j);
            if _ni != undefined && mp_chests_cell_blocked(_g, _ni) { return true; }
        }
    }
    return mp_chests_near_door(_c.x, _c.y, _r.x, _r.y);
}

function mp_chests_refuse() {
    if current_time - global.mp_chests_toast < MP_CHESTS_TOAST_MS { return; }
    global.mp_chests_toast = current_time;
    if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        create_notification(ANCHOR.wrap_for_local(deulo_mp_str("chest_blocked")));
    }
}

// furniture.place_guard: only a real false vetoes (an error or undefined lets the game go on).
// Not judged: other furniture, a chest on a table (stack_count), the partner's chest, a room that is still loading,
// and every location the vanilla list already covered (the game's own rule decides there).
function mp_chests_guard(_c) {
    var _m = _c.proto[$ "mp_chest"];
    if _m == undefined || _c.stack_count > 0 || global.mp_chests_apply { return true; }
    var _g = _c.grid;
    if _g != GRID || !_g.is_setup || array_contains(_m.locs, _g.location_id) { return true; }
    if mp_chests_blocked(_c) {
        mp_chests_refuse();
        return false;
    }
    return true;
}
