// spike/tiled-wayb: test hooks for the MOMI-installed area mt_testgebiet (tests/lab/tiled-wayb). Debug helpers run only when called; mp_wayb_map_links runs from the map hook (MpMap.gml).
function mp_wayb_id() { return string_to_location_id("mt_testgebiet"); }

// Map menu (key M): the game hard-codes the paging neighbours (MapMenu.gml location_neighbors), so every tab of an added area gets its links here,
// when the menu opens: the area lies north of the town (while the town has no north neighbour), the way back is south. Vanilla tabs already have an entry and are skipped.
function mp_wayb_map_links(_menu) {
    if !is_struct(_menu) || _menu[$ "location_neighbors"] == undefined || _menu[$ "tab_nodes"] == undefined { return; }
    var _nb = _menu.location_neighbors;
    var _ids = _menu.tab_nodes.keys();
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _id = real(_ids[_i]);
        if _nb.contains_key(_id) { continue; } // contains_key: the game's Map has no try_get (crash3)
        _nb.insert(_id, { north: undefined, south: LocationId.Town, west: undefined, east: undefined });
        var _town = _nb.get(LocationId.Town);
        if _town.north == undefined { _town.north = _id; }
    }
}

function mp_wayb_to(_name) { goto_location_id(string_to_location_id(_name), true); return _name; }

function mp_wayb_go() { goto_location_id(mp_wayb_id(), true); return "going to " + string(mp_wayb_id()); }

// An obj_roomtransition into the area, placed next to the player in the current room (walk into it).
function mp_wayb_door() {
    global.mp_wayb_door_pos = [obj_ari.x + 64, obj_ari.y, CURRENT_LOCATION_ID];
    return mp_wayb_door_make();
}

function mp_wayb_door_make() {
    var _x = global.mp_wayb_door_pos[0], _y = global.mp_wayb_door_pos[1];
    var _d = instance_create_depth(_x, _y, 0, object("obj_roomtransition"));
    _d.destination_id = mp_wayb_id();
    _d.image_xscale = 4; _d.image_yscale = 4;
    return [_x, _y];
}

// Re-create the door whenever its room loads (the farm is rebuilt on every entry), before the arrival is placed.
function mp_wayb_on_room(_ctx) {
    var _p = global[$ "mp_wayb_door_pos"];
    if _p != undefined && CURRENT_LOCATION_ID == _p[2] { mp_wayb_door_make(); }
}

function mp_wayb_tp(_x, _y) { obj_ari.x = _x; obj_ari.y = _y; return [obj_ari.x, obj_ari.y]; }

function mp_wayb_status() {
    var _r = { loc: location_id_to_string(CURRENT_LOCATION_ID), id: CURRENT_LOCATION_ID, len: LocationId.LEN, area: mp_wayb_id() };
    if instance_exists(obj_ari) {
        _r.px = obj_ari.x; _r.py = obj_ari.y;
        _r.room = [room_width(), room_height()];
        if obj_ari.x < 0 || obj_ari.y < 0 || obj_ari.x >= room_width() || obj_ari.y >= room_height() { _r.outside = true; return _r; }
        var _ni = GRID.node_index_for_cell(floor(obj_ari.x / 8), floor(obj_ari.y / 8));
        _r.cell_blocked = GRID.node_collideable[_ni];
    }
    return _r;
}

function mp_wayb_register() {
    mmapi_on("game.room_changed", mp_wayb_on_room);
    mmapi_debug_register_fn("mp_wayb_to", mp_wayb_to, { description: "spike wayb: goto a location by name" });
    mmapi_debug_register_fn("mp_wayb_go", mp_wayb_go, { description: "spike wayb: goto mt_testgebiet" });
    mmapi_debug_register_fn("mp_wayb_door", mp_wayb_door, { description: "spike wayb: door to mt_testgebiet next to the player" });
    mmapi_debug_register_fn("mp_wayb_tp", mp_wayb_tp, { description: "spike wayb: put the player at x y" });
    mmapi_debug_register_fn("mp_wayb_status", mp_wayb_status, { description: "spike wayb: location, player cell, room size" });
}
