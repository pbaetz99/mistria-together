// The world of the package: where things grow, spawn and live, and what the music is. Two kit tables:
//   fiddle/mt_ext/welt.toml   one key per group. art: "sammeln" (a forageable crop), "objekt" (any object, e.g. ore), "monster", "vogel" (a perch for birds).
//       punkte  prefix of the trellis points (<punkte>1 .. <punkte>N)       anzahl  N        ort  location (default: home of paket.toml)
//       objekt  object id (sammeln, objekt)       monster  monster id (monster)
//     sammeln, objekt  the host (or a solo player) writes them into the location's grid at the day change, where the cell is empty; the joiner gets them with the host's world copy.
//                      (The converter writes no forageable fields yet (forageables = 0 in the location), so the game's daily spawn would stay empty.)
//     monster          every player spawns her own at room entry (monsters are not synced), once per day and spot: a kill today keeps the spot empty till tomorrow.
//     vogel            the game lets birds land only on obj_bird_landing_position instances (trees make them); a location without trees has the points make them.
//   fiddle/mt_ext/musik.toml  one key per rule: wenn (condition, MpExt.gml), spur (the music track), ort (optional location); the first rule (by key name) that holds wins.
global.mp_w = global[$ "mp_w"] ?? { day: {}, hook: false, here: false, err: [], mon: {}, placed: {} };

function mp_w_log(_what, _e = undefined) {
    var _s = "[MT] welt: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_w.err) < 4 { array_push(global.mp_w.err, _s); }
}

// The groups of one kind, as [{key, d}] in key order.
function mp_w_groups(_art) {
    var _t = mp_ext_tab("welt"), _out = [];
    if _t == undefined { return _out; }
    var _n = struct_get_names(_t);
    array_sort(_n, true);
    for (var _i = 0; _i < array_length(_n); _i++) { var _d = _t[$ _n[_i]]; if is_struct(_d) && _d[$ "art"] == _art { array_push(_out, { key: _n[_i], d: _d }); } }
    return _out;
}

function mp_w_ort(_d) { return string(_d[$ "ort"] ?? mp_ext_home()); }

// Game pixels of a point of a location of the package.
function mp_w_point(_name, _ort = mp_ext_home()) { return trellis_point_location_position(_ort + "/" + _name).pos; }

// _count points _prefix1.._prefixN: write the object where the (top left) cell is free. Returns how many were written, -1 without a grid.
function mp_w_place(_ort, _prefix, _count, _object, _ctx) {
    var _lid = string_to_location_id(_ort);
    if _lid == undefined { mp_w_log("unknown location '" + _ort + "', group skipped"); return 0; } // a typo in "ort" is said once, not thrown
    var _g = GRIDS[_lid];
    if _g == undefined { return -1; }
    var _n = 0;
    for (var _i = 1; _i <= _count; _i++) {
        var _p = mp_w_point(_prefix + string(_i), _ort), _cx = floor(_p.x / 16) * 2, _cy = floor(_p.y / 16) * 2;
        if _g.node_object_id[_g.node_index_for_cell(_cx, _cy)] != undefined { continue; }
        if _g.write_node(_cx, _cy, _object, _ctx) != undefined { _n++; }
    }
    return _n;
}

function mp_w_today() { return CALENDAR.time div days(1); }

function mp_w_day_step() {
    var _w = global.mp_w, _d = mp_w_today();
    // Only the host or solo play writes: not the joiner, nor a joiner whose role is not "join" yet while her copy of the host's world is on its way.
    if mt_role() == "join" || mp_world_apply_pending() { return; }
    var _g = array_concat(mp_w_groups("sammeln"), mp_w_groups("objekt"));
    for (var _i = 0; _i < array_length(_g); _i++) {
        var _k = _g[_i].key, _e = _g[_i].d;
        if _w.day[$ _k] == _d { continue; }
        try {
            var _ctx = (_e.art == "sammeln") ? (CropFlag.FORAGEABLE | CropFlag.SPAWN_GROWN) : Cardinal.South;
            var _oid = string_to_object_id(string(_e[$ "objekt"] ?? ""));
            var _n = 0;
            if _oid == undefined { mp_w_log("group " + _k + ": unknown object '" + string(_e[$ "objekt"]) + "', skipped"); } else { _n = mp_w_place(mp_w_ort(_e), string(_e.punkte), real(_e.anzahl), _oid, _ctx); }
            if _n < 0 { continue; } // no grid yet: try again at the next poll
            _w.day[$ _k] = _d; _w.placed[$ _k] = _n;
            mp_w_log("day " + string(_d) + ": " + _k + " " + string(_n) + " written");
        } catch (_x) { _w.day[$ _k] = _d; mp_w_log("group " + _k, _x); } // said once for today, the other groups go on
    }
}

// A monster of the spot is gone while the player stayed in the room: it was killed (leaving the room clears the flag first).
function mp_w_kill_step() {
    var _w = global.mp_w;
    if !_w.here { return; }
    var _k = struct_get_names(_w.mon);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _m = _w.mon[$ _k[_i]];
        if _m.inst != undefined && !instance_exists(_m.inst) { _m.inst = undefined; _m.killed = mp_w_today(); mp_w_log(_k[_i] + " killed on day " + string(_m.killed)); }
    }
}

function mp_w_on_room(_ctx) {
    var _w = global.mp_w;
    _w.here = false;
    var _k = struct_get_names(_w.mon);
    for (var _i = 0; _i < array_length(_k); _i++) { _w.mon[$ _k[_i]].inst = undefined; }
    try {
        if !instance_exists(obj_ari) || !mp_ext_on() { return; }
        var _mg = mp_w_groups("monster"), _bg = mp_w_groups("vogel");
        for (var _g = 0; _g < array_length(_mg); _g++) {
            var _e = _mg[_g].d, _ort = mp_w_ort(_e);
            if string_to_location_id(_ort) != CURRENT_LOCATION_ID { continue; }
            _w.here = true;
            try { // one bad group (unknown monster, text for a number) must not stop the others
                var _id = string_to_monster_id(string(_e[$ "monster"] ?? ""));
                if _id == undefined { mp_w_log("group " + _mg[_g].key + ": unknown monster '" + string(_e[$ "monster"]) + "', skipped"); continue; }
                for (var _i = 1; _i <= real(_e.anzahl); _i++) {
                    var _name = _ort + "/" + string(_e.punkte) + string(_i), _m = _w.mon[$ _name] ?? { inst: undefined, killed: -1 };
                    _w.mon[$ _name] = _m;
                    if _m.killed == mp_w_today() { continue; }
                    var _p = mp_w_point(string(_e.punkte) + string(_i), _ort);
                    _m.inst = spawn_monster(_p.x, _p.y, _id);
                }
            } catch (_x) { mp_w_log("group " + _mg[_g].key, _x); }
        }
        for (var _g = 0; _g < array_length(_bg); _g++) { // the perches stay with the room, so they are made again at every entry
            var _e = _bg[_g].d, _ort = mp_w_ort(_e);
            if string_to_location_id(_ort) != CURRENT_LOCATION_ID { continue; }
            try {
                for (var _i = 1; _i <= real(_e.anzahl); _i++) {
                    var _q = mp_w_point(string(_e.punkte) + string(_i), _ort);
                    instance_create_depth(_q.x, _q.y, 0, obj_bird_landing_position);
                }
            } catch (_x) { mp_w_log("group " + _bg[_g].key, _x); }
        }
    } catch (_e) { mp_w_log("room", _e); }
}

// Called from the extension's poll (MpExt.gml).
function mp_w_tick() {
    var _w = global.mp_w;
    if !_w.hook { _w.hook = true; mmapi_on("game.room_changed", mp_w_on_room); }
    try { mp_w_day_step(); mp_w_kill_step(); } catch (_e) { mp_w_log("tick", _e); }
}

// ---------------------------------------------------------------- music

// audio.music_selector filter: the first rule of musik.toml that holds gives the track.
function mp_ext_music(_value, _ctx) {
    try { return mp_ext_music1(_value); } catch (_e) { mp_w_log("music", _e); return _value; }
}

function mp_ext_music1(_value) {
    if !mp_ext_on() { return _value; }
    var _t = mp_ext_tab("musik");
    if _t == undefined { return _value; }
    var _n = struct_get_names(_t);
    array_sort(_n, true);
    for (var _i = 0; _i < array_length(_n); _i++) {
        var _d = _t[$ _n[_i]];
        if !is_struct(_d) || !mp_ext_cond(_d[$ "wenn"]) { continue; }
        if _d[$ "ort"] != undefined && string_to_location_id(string(_d.ort)) != CURRENT_LOCATION_ID { continue; }
        if !is_string(_d[$ "spur"]) { continue; }
        return _d.spur;
    }
    return _value;
}
