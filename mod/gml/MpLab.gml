// Test-lab helpers, callable only through the MMAPI debug agent. The agent is off unless someone
// switches it on (console "mmapi agent on" or mod_data/mmapi/mmapi.json debug_enabled); players never do.
// Client: tools/mmapi.py. They drive the same game functions a key press reaches.

// Farm actions work on 16 px tiles (2x2 cells, even cell coordinates; Water.gml:36 asserts it).
function mp_lab_cell(_dx, _dy) {
    return Vec2((floor(obj_ari.x / 16) + _dx) * 2, (floor(obj_ari.y / 16) + _dy) * 2);
}

// Use the item in toolbar slot _slot (0-based) on the tile _dx,_dy (16 px tiles) away from the player.
function mp_lab_use(_slot, _dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    ARI.held_item_index = _slot;
    var _item = ARI.held_item();
    if _item == undefined { return "empty slot"; }
    // Same follow-up as the key path (AriFsm.gml:624-629); sowing reads remove_item_at.
    var _r = use_item(_item, mp_lab_cell(_dx, _dy));
    if _r == UseItemSuccess.Remove { ARI.inventory.slot(_slot).pop(); }
    if _r == UseItemSuccess.RemoveLater { obj_ari.fsm.blackboard.set("remove_item_at", _slot); }
    return string(_r);
}

// What sits on a cell of a location: object, crop stage, watered.
function mp_lab_info(_loc, _cx, _cy) {
    var _g = GRIDS[_loc];
    if _g == undefined { return "no grid"; }
    var _ni = _g.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined { return "no node"; }
    var _oid = _g.node_object_id[_ni];
    var _node = _g.node_parent[_ni];
    return {
        object: _oid == undefined ? "none" : object_id_to_string(_oid),
        stage: _node == undefined ? undefined : _node[$ "stage"],
        watered: _g.node_terrain_is_watered[_ni],
        ground: _g.node_terrain_ground_kind[_ni],
    };
}

// Nearest tile within _r tiles the hoe accepts (the game's own can_hoe_node), as offset {dx, dy}.
function mp_lab_find_hoe(_r) {
    var _cx = floor(obj_ari.x / 16), _cy = floor(obj_ari.y / 16);
    for (var _d = 1; _d <= _r; _d++) {
        for (var _dy = -_d; _dy <= _d; _dy++) {
            for (var _dx = -_d; _dx <= _d; _dx++) {
                if abs(_dx) != _d && abs(_dy) != _d { continue; }
                var _ni = GRID.try_node_index_for_cell((_cx + _dx) * 2, (_cy + _dy) * 2);
                if _ni != undefined && can_hoe_node(GRID, _ni) { return { dx: _dx, dy: _dy }; }
            }
        }
    }
    return "none";
}

// Nearest object with an inventory (chest) within _r cells, as its cell.
function mp_lab_find_chest(_r) {
    var _cx = floor(obj_ari.x / 8), _cy = floor(obj_ari.y / 8);
    for (var _dy = -_r; _dy <= _r; _dy++) {
        for (var _dx = -_r; _dx <= _r; _dx++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            if _ni == undefined { continue; }
            var _n = GRID.node_parent[_ni];
            if _n != undefined && _n[$ "inventory"] != undefined { return { cx: _cx + _dx, cy: _cy + _dy }; }
        }
    }
    return "none";
}

// Put _count of item _name into chest slot _slot ("" empties it), as a player moving items would.
function mp_lab_chest_set(_cx, _cy, _slot, _name, _count) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _sl = _n.inventory.slot(_slot);
    if _sl.count > 0 { _sl.remove(_sl.count); }
    if _name != "" { _sl.add(string_to_item_id(_name), _count); }
    return mp_lab_chest_get(_cx, _cy);
}

function mp_lab_chest_get(_cx, _cy) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _out = [];
    for (var _i = 0; _i < _n.inventory.size(); _i++) {
        var _sl = _n.inventory.slot(_i);
        if _sl.item != undefined { array_push(_out, string(_i) + ":" + item_id_to_string(_sl.item.item_id) + "x" + string(_sl.count)); }
    }
    return _out;
}

// Add heart points to NPC _i (0 just reads them).
function mp_lab_hearts(_i, _add) {
    if _add > 0 { NPCS[_i].add_heart_points(_add); }
    return NPCS[_i].heart_points;
}

// How many of item _name the player carries.
function mp_lab_count(_name) {
    return ARI.inventory.item_id_quantity(string_to_item_id(_name));
}

// Items lying on the ground in the current room: "item_id x count" per stack.
function mp_lab_ground() {
    var _out = [];
    with obj_item {
        var _n = self.items.count();
        array_push(_out, (_n > 0 ? item_id_to_string(self.items.get(0).item_id) : "?") + "x" + string(_n));
    }
    return _out;
}

// Set the multiplayer role like the menu does (off/host/join).
function mp_lab_role(_r) {
    deulo_mp_set_role(_r);
    return deulo_mp_role();
}

// Player position as location id and cell, for mp_lab_info on the other side.
function mp_lab_where() {
    if !instance_exists(obj_ari) { return "no player"; }
    return { loc: CURRENT_LOCATION_ID, tx: floor(obj_ari.x / 16) * 2, ty: floor(obj_ari.y / 16) * 2, gold: ARI.gold };
}

function mp_lab_register() {
    try {
        mmapi_debug_register_fn("mp_lab_use", mp_lab_use, { description: "use toolbar slot on a nearby cell" });
        mmapi_debug_register_fn("mp_lab_info", mp_lab_info, { description: "cell contents" });
        mmapi_debug_register_fn("mp_lab_where", mp_lab_where, { description: "player location and cell" });
        mmapi_debug_register_fn("mp_lab_find_hoe", mp_lab_find_hoe, { description: "nearest tillable tile offset" });
        mmapi_debug_register_fn("mp_lab_find_chest", mp_lab_find_chest, { description: "nearest chest cell" });
        mmapi_debug_register_fn("mp_lab_chest_set", mp_lab_chest_set, { description: "set a chest slot" });
        mmapi_debug_register_fn("mp_lab_chest_get", mp_lab_chest_get, { description: "chest contents" });
        mmapi_debug_register_fn("mp_lab_hearts", mp_lab_hearts, { description: "add/read NPC heart points" });
        mmapi_debug_register_fn("mp_lab_count", mp_lab_count, { description: "count of an item in the inventory" });
        mmapi_debug_register_fn("mp_lab_ground", mp_lab_ground, { description: "items on the ground in this room" });
        mmapi_debug_register_fn("mp_lab_role", mp_lab_role, { description: "set off/host/join" });
    } catch (_e) {
        show_debug_message("[MOMI-MP] lab helpers not registered: " + string(_e));
    }
}
