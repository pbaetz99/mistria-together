// Chests anywhere (docs/PLAN-CHESTS-ANYWHERE.md): a storage chest can be put down in every saved location, not only
// on the farm and in the houses. The game decides in three places (Furniture.gml): the preview and write_furniture_to_location
// both need the location in proto.placeable_locations, and the rule grid is only looked at inside that list.
//  - mp_chests_patch (once): marks each storage chest prototype with the vanilla list + rule, adds the new locations to its list
//    and sets the rule grid to None for good (the new places have no "Placeable" tile flag). The rule grid is one per prototype,
//    but the game applies it to the grid that is WRITTEN, not to the room the player is in: loading a save, the world snapshot
//    and the partner's chests all write into other locations, so a rule that follows the room would drop (and on the next save
//    lose) every chest in a new location whenever the player is in the farm or a house.
//  - mp_chests_guard (furniture.place_guard): in a location of the vanilla list it enforces the vanilla rule itself (same call
//    the game makes), in the new locations it vetoes collision (the game never checks it: can_write_object_on_node gets
//    can_overlap_collision = true), a door zone and a dig / NPC farm tile.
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
        ds_grid_set_region(_p.rule_grid, 0, 0, ds_grid_width(_p.rule_grid) - 1, ds_grid_height(_p.rule_grid) - 1, TileFlag.None);
        for (var j = 0; j < array_length(_new); j++) {
            if !array_contains(_p.placeable_locations, _new[j]) { array_push(_p.placeable_locations, _new[j]); }
        }
        array_push(global.mp_chests_protos, _p);
    }
    show_debug_message("[MOMI-MP] chests anywhere: " + string(array_length(global.mp_chests_protos)) + " chests, "
        + string(array_length(_new)) + " extra locations");
}

function mp_chests_tick() {
    mp_chests_patch();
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

// Footprint check. Vanilla location: the game's own rule (every chest has one rule for all cells). New location: collision, flags, doors.
function mp_chests_blocked(_c, _m) {
    var _g = _c.grid;
    var _p = _c.proto;
    var _old = array_contains(_m.locs, _g.location_id);
    var _flag = _m.rule[# 0, 0];
    var _r = furniture_size(furniture_calc_rot_to_rotation_matrix(furniture_rotation_amount(_c.rotation, _p), _p), _p);
    for (var i = 0; i < _r.x; i++) {
        for (var j = 0; j < _r.y; j++) {
            var _ni = _g.try_node_index_for_cell(_c.x + i, _c.y + j);
            if _ni == undefined { continue; }
            var _bad = _old ? !_g.tile_flag_satisfies_node(_ni, _flag) : mp_chests_cell_blocked(_g, _ni);
            if _bad { return true; }
        }
    }
    return !_old && mp_chests_near_door(_c.x, _c.y, _r.x, _r.y);
}

function mp_chests_refuse() {
    if current_time - global.mp_chests_toast < MP_CHESTS_TOAST_MS { return; }
    global.mp_chests_toast = current_time;
    if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        create_notification(ANCHOR.wrap_for_local(deulo_mp_str("chest_blocked")));
    }
}

// furniture.place_guard: only a real false vetoes (an error or undefined lets the game go on).
// Not judged: other furniture, a chest on a table (stack_count), the partner's chest, a grid that is not the room (loading,
// snapshot) or still loading.
function mp_chests_guard(_c) {
    var _m = _c.proto[$ "mp_chest"];
    if _m == undefined || _c.stack_count > 0 || global.mp_chests_apply { return true; }
    var _g = _c.grid;
    if _g != GRID || !_g.is_setup { return true; }
    if mp_chests_blocked(_c, _m) {
        mp_chests_refuse();
        return false;
    }
    return true;
}
