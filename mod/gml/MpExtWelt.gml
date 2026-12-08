// Ext-full spike (spike/ext-full-b): items + world mechanics for the extension PoC. Placeholder data only
// (fiddle/items/zz_mt, fiddle overlays for rock/crop/fish/lights/monsters; the shops are in MpExtLaden.gml). Lab helpers answer with plain structs.
global.mp_xf = global[$ "mp_xf"] ?? { err: [], hook: false, music: "Music/Location Tracks/Bathhouse" };

function mp_xf_log(_what, _e = undefined) {
    var _s = "[MT] xf: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined { array_push(global.mp_xf.err, _s); }
}

function mp_xf_try(_f) { try { return _f(); } catch (_e) { return "ERR " + string(_e); } }

// What the installed fiddle overlay gave the game (each field: id or error text).
function mp_xf_probe() {
    var _o = {};
    _o.item = mp_xf_try(function() { return string_to_item_id("zz_mt_kristall"); });
    _o.stew = mp_xf_try(function() { return string_to_item_id("zz_mt_eintopf"); });
    _o.store = mp_xf_try(function() { return string_to_store("zz_mt_kraemer"); });
    _o.store2 = mp_xf_try(function() { return string_to_store("zz_mt_schmied"); });
    _o.bread = mp_xf_try(function() { return string_to_item_id("zz_mt_brot"); });
    _o.ingot = mp_xf_try(function() { return string_to_item_id("zz_mt_barren"); });
    _o.rock = mp_xf_try(function() { return string_to_object_id("zz_mt_erz"); });
    _o.herb = mp_xf_try(function() { return string_to_object_id("zz_mt_kraut"); });
    _o.fish = mp_xf_try(function() { return string_to_fish_id("zz_mt_fisch"); });
    _o.monster = mp_xf_try(function() { return string_to_monster_id("zz_mt_sapling"); });
    _o.light = mp_xf_try(function() { return string_to_light("zz_mt_laterne"); });
    _o.lens = [ItemId.LEN, ObjectId.LEN, FishId.LEN, Store.LEN, MonsterId.LEN];
    _o.err = global.mp_xf.err;
    return _o;
}

// ---- items / world
function mp_xf_cell(_dx, _dy) { return Vec2((floor(obj_ari.x / 16) + _dx) * 2, (floor(obj_ari.y / 16) + _dy) * 2); }

// Spawn a placeholder thing near the player: ore | herb | stand | monster.
function mp_xf_spawn(_kind, _dx = 3, _dy = 0) {
    if !instance_exists(obj_ari) { return "no player"; }
    var _c = mp_xf_cell(_dx, _dy);
    switch _kind {
        case "ore": case "herb":
            var _n = GRID.write_node(_c.x, _c.y, string_to_object_id(_kind == "ore" ? "zz_mt_erz" : "zz_mt_kraut"), Cardinal.South);
            return _n == undefined ? "failed" : { cx: _n.top_left_x, cy: _n.top_left_y };
        case "stand":
            var _i = instance_create_layer(obj_ari.x + _dx * 16, obj_ari.y + _dy * 16, "Instances", obj_mp_xf_stand);
            return { inst: instance_number(obj_mp_xf_stand), x: _i.x, y: _i.y };
        case "monster":
            var _m = spawn_monster(obj_ari.x + _dx * 16, obj_ari.y + _dy * 16, string_to_monster_id("zz_mt_sapling"));
            return { n: instance_number(par_monster), hp: _m.hit_points };
    }
    return "kind?";
}

// Empty bag slots _a.._b (lab saves only), so test items fit.
function mp_xf_free(_a, _b) {
    for (var _i = _a; _i <= _b; _i++) { var _sl = ARI.inventory.slot(_i); if _sl.count > 0 { _sl.remove(_sl.count); } }
    return mp_lab_bag();
}

function mp_xf_kill() {
    var _n = 0;
    with par_monster { mmapi_deal_damage(self.id, 999, { instant_kill: true }); _n++; }
    return _n;
}

function mp_xf_state() {
    var _n = 0, _hp = [];
    with par_monster { _n++; array_push(_hp, hit_points); }
    return { loc: CURRENT_LOCATION_ID, monsters: _n, hp: _hp, stands: instance_number(obj_mp_xf_stand), gold: ARI.gold,
        crystal: mp_lab_count("zz_mt_kristall"), herb: mp_lab_count("zz_mt_kraut"), stew: mp_lab_count("zz_mt_eintopf"), fish: mp_lab_count("zz_mt_fisch"),
        mood: T2R.read("mt_s1_mood") == true, shop: ANCHOR.get_menu(Menu.Store) != undefined };
}

// ---- fish: does the new fish take part in the vote for a spot here?
function mp_xf_fish(_dx = 0, _dy = 0) {
    var _v = populate_fish(FishSpawn.Fish, FishSize.Small, WaterType.River, obj_ari.x + _dx, obj_ari.y + _dy);
    var _id = string_to_fish_id("zz_mt_fisch"), _hit = false, _n = -1;
    if is_array(_v) { _n = array_length(_v); for (var _i = 0; _i < _n; _i++) { if string(_v[_i]) == string(_id) || (is_struct(_v[_i]) && string(_v[_i][$ "id"] ?? _v[_i][$ "candidate"] ?? "") == string(_id)) { _hit = true; } } }
    return { type: typeof(_v), n: _n, hit: _hit, sample: is_array(_v) && _n > 0 ? string(_v[0]) : string(_v) };
}

// ---- mood: world fact mt_s1_mood (synced like any fact) switches the town music
function mp_xf_music(_value, _ctx) {
    if mp_ext_on() && T2R.read("mt_s1_mood") == true { return global.mp_xf.music; }
    return _value;
}

// Roll the fish vote _n times at the player's spot; count wins of the new fish, and give one catch.
function mp_xf_roll(_n = 300, _give = false) {
    var _id = string_to_fish_id("zz_mt_fisch"), _w = 0, _none = 0;
    repeat (_n) {
        var _c = populate_fish(FishSpawn.Fish, FishSize.Small, WaterType.River, obj_ari.x, obj_ari.y).get_candidate();
        if _c == undefined { _none++; } else if _c == _id { _w++; }
    }
    var _got = undefined;
    if _give { var _f = new Fish(_id); ARI.give_item(_f.prototype.item, 1); _got = item_id_to_string(_f.prototype.item); }
    return { rolls: _n, wins: _w, none: _none, got: _got };
}

// Forageables on this farm: count the herb among the daily spawn spots; _redo clears them and rolls the daily spawn again.
function mp_xf_forage(_redo = false) {
    var _id = string_to_object_id("zz_mt_kraut"), _cand = FORAGEABLES.candidate_positions[GRID.location_id];
    if _cand == undefined { return "no candidates here"; }
    var _tot = 0, _herb = 0;
    for (var _pass = 0; _pass < (_redo ? 2 : 1); _pass++) {
        _tot = 0; _herb = 0;
        for (var _i = 0; _i < _cand.count(); _i++) {
            var _c = _cand.get(_i), _ni = GRID.node_index_for_cell(_c.x, _c.y);
            if GRID.node_object_id[_ni] == undefined { continue; }
            if _pass == 0 && _redo { var _p = GRID.node_parent[_ni]; if object_id_to_object_category(GRID.node_object_id[_ni]) == ObjectCategory.Crop && has_flag(_p.ctx, CropFlag.FORAGEABLE) { erase_object_node_by_parent(GRID, _p); } continue; }
            _tot++; if GRID.node_object_id[_ni] == _id { _herb++; }
        }
        if _pass == 0 && _redo { FORAGEABLES.spawn_forageables(GRID); }
    }
    return { spots: _cand.count(), nodes: _tot, herb: _herb };
}

function mp_xf_mood(_on) { T2R.write("mt_s1_mood", _on == true || _on == 1); return mp_xf_state().mood; }

function mp_xf_lab_register() {
    global.mp_xf = global[$ "mp_xf"] ?? { err: [], hook: false, music: "Music/Location Tracks/Bathhouse" }; // top-level init may not have run yet
    if !global.mp_xf.hook { global.mp_xf.hook = true; try { mmapi_filter("audio.music_selector", mp_xf_music); } catch (_e) { mp_xf_log("music hook", _e); } }
    mmapi_debug_register_fn("mp_xf_probe", mp_xf_probe, { description: "ext-full: which overlay data the game knows" });
    mmapi_debug_register_fn("mp_xf_spawn", mp_xf_spawn, { description: "ext-full: spawn ore|herb|stand|monster near the player (kind, dx, dy)" });
    mmapi_debug_register_fn("mp_xf_free", mp_xf_free, { description: "ext-full: empty bag slots a..b" });
    mmapi_debug_register_fn("mp_xf_roll", mp_xf_roll, { description: "ext-full: roll the fish vote n times, optionally give one catch" });
    mmapi_debug_register_fn("mp_xf_forage", mp_xf_forage, { description: "ext-full: count herb among forage spots (arg true re-rolls the daily spawn)" });
    mmapi_debug_register_fn("mp_xf_kill", mp_xf_kill, { description: "ext-full: kill all monsters" });
    mmapi_debug_register_fn("mp_xf_state", mp_xf_state, { description: "ext-full: counts of items, monsters, stands, mood" });
    mmapi_debug_register_fn("mp_xf_fish", mp_xf_fish, { description: "ext-full: is the new fish in the vote at this spot" });
    mp_w_lab_register();
    mmapi_debug_register_fn("mp_xf_mood", mp_xf_mood, { description: "ext-full: world fact mt_s1_mood on/off (town music)" });
}

// ---------------------------------------------------------------- slice 1, AP4: the world of the area
// Trellis points of the village map (tiled/rooms/MtArea, mp_ext_home()): kraut_1..6 (herb), erz_1..2 (ore), monster_1..2 (monster spot), vogel_1..2 (bird perch).
//   herb, ore   the host (or a solo player) writes them into the area's grid at the day change, where the cell is empty; the joiner gets them with the
//               host's world copy. The converter writes no forageable fields yet (forageables = 0 in the location), so the daily spawn would stay empty.
//   monster     every player spawns her own at room entry (monsters are not synced), once per day and spot: a kill today keeps the spot empty till tomorrow.
//   birds       the game lets birds land only on obj_bird_landing_position instances (trees make them); the village has no trees, so the points make them.
global.mp_w = global[$ "mp_w"] ?? { day: undefined, hook: false, here: false, err: [], mon: {}, placed: [-1, -1], perch: 0 };

function mp_w_log(_what, _e = undefined) {
    var _s = "[MT] welt: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_w.err) < 4 { array_push(global.mp_w.err, _s); }
}

function mp_w_area() { return string_to_location_id(mp_ext_home()); }

// Game pixels of a point of the area map.
function mp_w_point(_name) { return trellis_point_location_position(mp_ext_home() + "/" + _name).pos; }

// _count points _prefix1.._prefixN: write the object where the (top left) cell is free. Returns how many were written, -1 without a grid.
function mp_w_place(_prefix, _count, _object, _ctx) {
    var _g = GRIDS[mp_w_area()];
    if _g == undefined { return -1; }
    var _n = 0;
    for (var _i = 1; _i <= _count; _i++) {
        var _p = mp_w_point(_prefix + string(_i)), _cx = floor(_p.x / 16) * 2, _cy = floor(_p.y / 16) * 2;
        if _g.node_object_id[_g.node_index_for_cell(_cx, _cy)] != undefined { continue; }
        if _g.write_node(_cx, _cy, _object, _ctx) != undefined { _n++; }
    }
    return _n;
}

function mp_w_today() { return CALENDAR.time div days(1); }

function mp_w_day_step() {
    var _w = global.mp_w, _d = mp_w_today();
    // Only the host or solo play writes: not the joiner, nor a joiner whose role is not "join" yet while her copy of the host's world is on its way.
    if _w.day == _d || mt_role() == "join" || mp_world_apply_pending() { return; }
    var _h = mp_w_place("kraut_", 6, string_to_object_id("zz_mt_kraut"), CropFlag.FORAGEABLE | CropFlag.SPAWN_GROWN);
    var _o = mp_w_place("erz_", 2, string_to_object_id("zz_mt_erz"), Cardinal.South);
    if _h < 0 { return; } // no grid yet: try again at the next poll
    _w.day = _d; _w.placed = [_h, _o];
    mp_w_log("day " + string(_d) + ": herb " + string(_h) + ", ore " + string(_o) + " written");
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
        if CURRENT_LOCATION_ID != mp_w_area() || !instance_exists(obj_ari) || !mp_ext_on() { return; }
        _w.here = true;
        var _id = string_to_monster_id("zz_mt_sapling");
        for (var _i = 1; _i <= 2; _i++) {
            var _name = "monster_" + string(_i), _m = _w.mon[$ _name] ?? { inst: undefined, killed: -1 };
            _w.mon[$ _name] = _m;
            if _m.killed == mp_w_today() { continue; }
            var _p = mp_w_point(_name);
            _m.inst = spawn_monster(_p.x, _p.y, _id);
        }
        for (var _i = 1; _i <= 2; _i++) { // the perches stay with the room, so they are made again at every entry
            var _q = mp_w_point("vogel_" + string(_i));
            instance_create_depth(_q.x, _q.y, 0, obj_bird_landing_position);
        }
    } catch (_e) { mp_w_log("room", _e); }
}

// Called from the extension's poll (MpExt.gml).
function mp_w_tick() {
    var _w = global.mp_w;
    if !_w.hook { _w.hook = true; mmapi_on("game.room_changed", mp_w_on_room); }
    try { mp_w_day_step(); mp_w_kill_step(); } catch (_e) { mp_w_log("tick", _e); }
}

// Lab: what stands at the points, what lives in the room.
function mp_w_state() {
    var _g = GRIDS[mp_w_area()], _r = { loc: CURRENT_LOCATION_ID, day: global.mp_w.day, placed: global.mp_w.placed, err: global.mp_w.err, grid: _g != undefined };
    if _g != undefined {
        var _names = ["kraut_1", "kraut_2", "kraut_3", "kraut_4", "kraut_5", "kraut_6", "erz_1", "erz_2"], _at = {};
        for (var _i = 0; _i < array_length(_names); _i++) {
            var _p = mp_w_point(_names[_i]), _o = _g.node_object_id[_g.node_index_for_cell(floor(_p.x / 16) * 2, floor(_p.y / 16) * 2)];
            _at[$ _names[_i]] = (_o == undefined) ? "-" : object_id_to_string(_o);
        }
        _r.at = _at;
    }
    _r.monsters = instance_number(par_monster); _r.bugs = instance_number(obj_bug); _r.birds = instance_number(obj_bird); _r.perches = instance_number(obj_bird_landing_position);
    _r.herb = mp_lab_count("zz_mt_kraut"); _r.crystal = mp_lab_count("zz_mt_kristall");
    _r.pts = {};
    var _pn = ["kraut_1", "erz_1", "monster_1", "vogel_1"];
    for (var _i = 0; _i < array_length(_pn); _i++) { var _q = mp_w_point(_pn[_i]); _r.pts[$ _pn[_i]] = [_q.x, _q.y]; }
    if instance_exists(obj_ari) { _r.ari = [obj_ari.x, obj_ari.y]; }
    _r.clock = CLOCK.time;
    return _r;
}

// Lab: write today's herb and ore again, as after a day change.
function mp_w_again() { global.mp_w.day = undefined; mp_w_day_step(); return global.mp_w.placed; }

// Lab: put the player next to a point.
function mp_w_to(_name, _dx = 0, _dy = 24) { var _p = mp_w_point(_name); obj_ari.x = _p.x + _dx; obj_ari.y = _p.y + _dy; return [obj_ari.x, obj_ari.y]; }

// Lab: where is water in a location (fishing needs TerrainKind.Water): count, bounding cells and a dry cell west of a water run.
function mp_w_water(_loc) {
    var _g = GRIDS[_loc], _n = 0, _x0 = 9999, _x1 = -1, _y0 = 9999, _y1 = -1, _dry = [];
    for (var _y = 0; _y < _g.dims.y; _y += 2) {
        for (var _x = 0; _x < _g.dims.x; _x += 2) {
            if _g.node_terrain_kind[_g.node_index_for_cell(_x, _y)] != TerrainKind.Water { continue; }
            _n++; _x0 = min(_x0, _x); _x1 = max(_x1, _x); _y0 = min(_y0, _y); _y1 = max(_y1, _y);
            if _x >= 2 && array_length(_dry) < 3 && _g.node_terrain_kind[_g.node_index_for_cell(_x - 2, _y)] == TerrainKind.Ground { array_push(_dry, [_x - 2, _y]); }
        }
    }
    return { n: _n, x0: _x0, x1: _x1, y0: _y0, y1: _y1, dry: _dry };
}

// Lab: the fish that is about to bite (bite_timer > 0 means a click now lands it).
function mp_w_fish() {
    var _f = FISHING.interested_fish;
    return { bite: FISHING.bite_timer, fish: (_f == undefined) ? "" : item_id_to_string(_f.item.item_id) };
}

// Lab: how often the fish pool at the player's spot (small fish, _water 1 pond/2 river) names each fish, over _n draws.
function mp_w_pool(_water, _n) {
    var _cv = populate_fish(FishSpawn.Fish, FishSize.Small, _water, obj_ari.x, obj_ari.y), _out = {};
    for (var _i = 0; _i < _n; _i++) {
        var _f = _cv.get_candidate();
        if _f == undefined { continue; }
        var _k = fish_id_to_string(_f);
        _out[$ _k] = (_out[$ _k] ?? 0) + 1;
    }
    return _out;
}

// Lab: put the fish _name next to the bobber, so the real bite and catch run (needs a cast bobber in the water).
function mp_w_force(_name) {
    if !instance_exists(obj_bobber) { return "no bobber"; }
    var _fi = instance_create_depth(obj_bobber.x, obj_bobber.y, 0, obj_fishy);
    _fi.initialise(new Fish(string_to_fish_id(_name)));
    return "ok";
}

function mp_w_lab_register() {
    mmapi_debug_register_fn("mp_w_pool", mp_w_pool, { description: "AP4: fish pool draw counts at the player's spot" });
    mmapi_debug_register_fn("mp_w_force", mp_w_force, { description: "AP4: put a fish next to the bobber" });
    mmapi_debug_register_fn("mp_w_fish", mp_w_fish, { description: "AP4: bite timer and the fish that is interested" });
    mmapi_debug_register_fn("mp_w_water", mp_w_water, { description: "AP4: water cells of a location (loc id)" });
    mmapi_debug_register_fn("mp_w_state", mp_w_state, { description: "AP4: nodes at the herb/ore points, monsters, bugs, birds" });
    mmapi_debug_register_fn("mp_w_again", mp_w_again, { description: "AP4: write today's herb and ore again (host/solo)" });
    mmapi_debug_register_fn("mp_w_to", mp_w_to, { description: "AP4: put the player next to a point (name, dx, dy)" });
}
