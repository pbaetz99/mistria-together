// spike/tiled-wayb: test hooks for the MOMI-installed area zz_mt_area (tests/lab/tiled-wayb). Debug helpers run only when called; mp_wayb_map_links runs from the map hook (MpMap.gml).
function mp_wayb_id() { return string_to_location_id("zz_mt_area"); }

// Map menu (key M): the game hard-codes the paging neighbours (MapMenu.gml location_neighbors), so every tab of an added area gets its links here,
// when the menu opens: the area lies north of the town (while the town has no north neighbour), the way back is south. Vanilla tabs already have an entry and are skipped.
function mp_wayb_map_links(_menu) {
    if !is_struct(_menu) || _menu[$ "location_neighbors"] == undefined || _menu[$ "tab_nodes"] == undefined { return; }
    var _nb = _menu.location_neighbors;
    var _ids = _menu.tab_nodes.keys(), _new = [];
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _id = real(_ids[_i]);
        if _nb.contains_key(_id) { continue; } // contains_key: the game's Map has no try_get (crash3)
        _nb.insert(_id, { north: undefined, south: LocationId.Town, west: undefined, east: undefined });
        if _id == string_to_location_id(MP_EXT_HOME) { array_insert(_new, 0, _id); } else { array_push(_new, _id); }
    }
    // The village is north of the town (slice 1 AP6: with two added tabs the first by number took the arrow and the village was out of reach);
    // any other added tab hangs east of the one before it.
    var _town = _nb.get(LocationId.Town);
    if array_length(_new) > 0 && _town.north == undefined { _town.north = _new[0]; }
    for (var _k = 1; _k < array_length(_new); _k++) { _nb.get(_new[_k - 1]).east = _new[_k]; _nb.get(_new[_k]).west = _new[_k - 1]; }
}

function mp_wayb_to(_name) { goto_location_id(string_to_location_id(_name), true); return _name; }

function mp_wayb_go() { goto_location_id(mp_wayb_id(), true); return "going to " + string(mp_wayb_id()); }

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
    mmapi_debug_register_fn("mp_wayb_to", mp_wayb_to, { description: "spike wayb: goto a location by name" });
    mmapi_debug_register_fn("mp_wayb_go", mp_wayb_go, { description: "spike wayb: goto zz_mt_area" });
    mmapi_debug_register_fn("mp_wayb_tp", mp_wayb_tp, { description: "spike wayb: put the player at x y" });
    mmapi_debug_register_fn("mp_wayb_status", mp_wayb_status, { description: "spike wayb: location, player cell, room size" });
}
