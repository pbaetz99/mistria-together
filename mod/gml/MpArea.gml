// SPIKE (tiled-room): build a walkable area at runtime from a Tiled JSON map, inside an existing room used as a shell.
// Lab only, called through the MMAPI debug agent (tools/mmapi.py). Changes no existing behaviour.

function mp_area_probe() {
    var _out = {};
    try {
        var _a = string_to_asset("tile_main_exteriors_spring");
        _out.tileset_type = typeof(_a);
        _out.tileset_val = string(_a);
    } catch (_e) { _out.tileset_err = string(_e); }
    try {
        var _s = animation_compress(spr_star_bkg_small);
        _out.comp_type = typeof(_s);
        _out.comp_len = is_string(_s) ? string_length(_s) : -1;
    } catch (_e2) { _out.comp_err = string(_e2); }
    return _out;
}

// ---------------------------------------------------------------- the area
// Shell room: rm_clinic_b1 (36x36 cells, not serializable, no villager lives there). The map is drawn over it and its
// collision is written into the shell location's grid; both are undone on leave.

global.mp_area = { want: false, active: false, loaded: false, anim: undefined, map: undefined, saved: [], origin: undefined, inst: undefined };

function mp_area_shell() { return LocationId.ClinicB1; }
function mp_area_dir() { return CONFIG_DIRECTORY + "/mod_data/tiled_spike/"; }

function mp_area_load() {
    var _a = global.mp_area;
    var _map = json_parse(read_text_file(mp_area_dir() + "area.json"));
    var _ts = _map.tilesets[0];
    _a.map = _map;
    _a.anim = animation_decompress(read_text_file(mp_area_dir() + "tileset.txt"), _ts.imagewidth, _ts.imageheight);
    _a.loaded = true;
}

function mp_area_layer(_name) {
    var _ls = global.mp_area.map.layers;
    for (var _i = 0; _i < array_length(_ls); _i++) { if _ls[_i].name == _name { return _ls[_i]; } }
    return undefined;
}

function mp_area_build() {
    var _a = global.mp_area;
    if !_a.loaded { mp_area_load(); }
    var _m = _a.map;
    var _col = mp_area_layer("Collision").data;
    // 1. hide what the shell shows
    var _ls = layer_get_all();
    for (var _i = 0; _i < array_length(_ls); _i++) { try { layer_set_visible(_ls[_i], false); } catch (_e) {} }
    var _hid = 0;
    var _kinds = [object("obj_assetobject"), object("obj_shadow_level"), object("obj_light_small"), object("obj_light_tiny"), object("obj_light_med")];
    for (var _k = 0; _k < array_length(_kinds); _k++) {
        with (_kinds[_k]) { self.visible = false; _hid++; }
    }
    // 2. collision from the map's Collision layer: a 16 px tile is 2x2 grid cells; cells outside the map are blocked
    var _g = GRID;
    _a.saved = [];
    _a.grid = _g;
    for (var _y = 0; _y < _g.dims.y; _y++) {
        for (var _x = 0; _x < _g.dims.x; _x++) {
            var _ni = _g.node_index_for_cell(_x, _y);
            array_push(_a.saved, [_ni, _g.node_collideable[_ni], _g.node_can_jump_over[_ni], _g.node_is_room_editor_collision[_ni]]);
            var _tx = _x div 2, _ty = _y div 2;
            var _blocked = _tx >= _m.width || _ty >= _m.height || _col[_ty * _m.width + _tx] != 0;
            _g.node_is_room_editor_collision[_ni] = RoomEditorCollision.None;
            _g.node_collideable[_ni] = _blocked;
            _g.node_can_jump_over[_ni] = _blocked ? false : undefined;
        }
    }
    // 3. the picture and the player
    _a.inst = instance_create_depth(0, 0, 1400, object("obj_mp_area_draw"));
    obj_ari.x = 9 * 16; obj_ari.y = 15 * 16;
    _a.active = true;
    return { hidden: _hid, cells: array_length(_a.saved), dims: [_g.dims.x, _g.dims.y] };
}

function mp_area_restore() {
    var _a = global.mp_area;
    var _g = _a.grid;
    for (var _i = 0; _i < array_length(_a.saved); _i++) {
        var _s = _a.saved[_i];
        _g.node_collideable[_s[0]] = _s[1]; _g.node_can_jump_over[_s[0]] = _s[2]; _g.node_is_room_editor_collision[_s[0]] = _s[3];
    }
    _a.saved = []; _a.active = false; _a.inst = undefined;
}

function mp_area_on_room(_ctx) {
    var _a = global.mp_area;
    if _a.want && CURRENT_LOCATION_ID == mp_area_shell() {
        _a.want = false;
        try { mp_area_build(); } catch (_e) { _a.err = string(_e); mp_prog_err("area_build", _e); }
    } else if _a.active && CURRENT_LOCATION_ID != mp_area_shell() {
        if array_length(_a.saved) > 0 { mp_area_restore(); } // left by another way (a door, a load): undo the shell grid
    }
}

function mp_area_enter() {
    var _a = global.mp_area;
    _a.origin = CURRENT_LOCATION_ID;
    _a.want = true;
    _a.err = undefined;
    goto_location_id(mp_area_shell(), true);
    return "going";
}

function mp_area_leave() {
    var _a = global.mp_area;
    var _o = _a.origin ?? LocationId.Farm;
    if array_length(_a.saved) > 0 { mp_area_restore(); }
    goto_location_id(_o, true);
    return "back to " + string(_o);
}

function mp_area_list() {
    var _all = instance_get_all(), _c = {};
    for (var _i = 0; _i < array_length(_all); _i++) {
        var _n = object_get_name(_all[_i].object_index);
        _c[$ _n] = (_c[$ _n] ?? 0) + 1;
    }
    return _c;
}

function mp_area_status() {
    var _a = global.mp_area;
    var _r = { active: _a.active, want: _a.want, loc: CURRENT_LOCATION_ID, err: _a[$ "err"] };
    if instance_exists(obj_ari) {
        _r.px = obj_ari.x; _r.py = obj_ari.y;
        var _ni = GRID.node_index_for_cell(floor(obj_ari.x / 8), floor(obj_ari.y / 8));
        _r.cell_blocked = GRID.node_collideable[_ni];
        _r.room = [room_width(), room_height()];
    }
    return _r;
}

object_create("obj_mp_area_draw", undefined, {
    sprite_index: undefined,
    create: function() { },
    draw: function() {
        var _a = global.mp_area;
        if !_a.active || _a.anim == undefined { return; }
        var _m = _a.map;
        var _g = mp_area_layer("Ground").data;
        var _cols = _m.tilesets[0].columns;
        for (var _y = 0; _y < _m.height; _y++) {
            for (var _x = 0; _x < _m.width; _x++) {
                var _t = _g[_y * _m.width + _x] - 1;
                if _t < 0 { continue; }
                draw_sprite_part(_a.anim, 0, (_t mod _cols) * 16, (_t div _cols) * 16, 16, 16, _x * 16, _y * 16, c_white, 1);
            }
        }
    },
});

function mp_area_register() {
    try {
        mmapi_debug_register_fn("mp_area_probe", mp_area_probe, { description: "spike: tileset asset type, animation_compress sample" });
        mmapi_debug_register_fn("mp_area_dec", mp_area_dec, { description: "spike: animation_decompress(string, w, h)" });
        mmapi_debug_register_fn("mp_area_enter", mp_area_enter, { description: "spike: enter the Tiled-built area" });
        mmapi_debug_register_fn("mp_area_leave", mp_area_leave, { description: "spike: leave the area" });
        mmapi_debug_register_fn("mp_area_list", mp_area_list, { description: "spike: instance count per object" });
        mmapi_debug_register_fn("mp_area_status", mp_area_status, { description: "spike: area state" });
        mmapi_on("game.room_changed", mp_area_on_room);
    } catch (_e) {}
}

// Decode a string with animation_decompress; the game's own date-photo path (Dates.gml:395) is the only user.
function mp_area_dec(_s, _w, _h) {
    try { var _r = animation_decompress(_s, _w, _h); return { ok: _r, type: typeof(_r) }; }
    catch (_e) { return { err: string(_e) }; }
}
