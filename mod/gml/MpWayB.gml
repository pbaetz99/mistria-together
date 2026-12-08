// spike/tiled-wayb: test hooks for the MOMI-installed area zz_mt_area (tests/lab/tiled-wayb). Debug-only, nothing runs unless called.
function mp_wayb_id() { return string_to_location_id("zz_mt_area"); }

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
