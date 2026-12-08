// Ext-full spike (spike/ext-full-b): items + world mechanics for the extension PoC. Placeholder data only
// (fiddle/items/mt_xf, fiddle overlays for rock/crop/fish/stores/forageables/lights/monsters). Lab helpers answer with plain structs.
#macro obj_mp_xf_stand object("obj_mp_xf_stand")
global.mp_xf = global[$ "mp_xf"] ?? { err: [], hook: false, music: "Music/Location Tracks/Bathhouse", shop: 0 };

function mp_xf_log(_what, _e = undefined) {
    var _s = "[MOMI-MP] xf: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined { array_push(global.mp_xf.err, _s); }
}

function mp_xf_try(_f) { try { return _f(); } catch (_e) { return "ERR " + string(_e); } }

// What the installed fiddle overlay gave the game (each field: id or error text).
function mp_xf_probe() {
    var _o = {};
    _o.item = mp_xf_try(function() { return string_to_item_id("mt_xf_crystal"); });
    _o.stew = mp_xf_try(function() { return string_to_item_id("mt_xf_stew"); });
    _o.store = mp_xf_try(function() { return string_to_store("mt_xf_stand"); });
    _o.rock = mp_xf_try(function() { return string_to_object_id("mt_xf_ore_node"); });
    _o.herb = mp_xf_try(function() { return string_to_object_id("mt_xf_herb"); });
    _o.fish = mp_xf_try(function() { return string_to_fish_id("mt_xf_fish"); });
    _o.monster = mp_xf_try(function() { return string_to_monster_id("mt_xf_sapling"); });
    _o.light = mp_xf_try(function() { return string_to_light("mt_xf_glow"); });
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
            var _n = GRID.write_node(_c.x, _c.y, string_to_object_id(_kind == "ore" ? "mt_xf_ore_node" : "mt_xf_herb"), Cardinal.South);
            return _n == undefined ? "failed" : { cx: _n.top_left_x, cy: _n.top_left_y };
        case "stand":
            var _i = instance_create_layer(obj_ari.x + _dx * 16, obj_ari.y + _dy * 16, "Instances", obj_mp_xf_stand);
            return { inst: instance_number(obj_mp_xf_stand), x: _i.x, y: _i.y };
        case "monster":
            var _m = spawn_monster(obj_ari.x + _dx * 16, obj_ari.y + _dy * 16, string_to_monster_id("mt_xf_sapling"));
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
        crystal: mp_lab_count("mt_xf_crystal"), herb: mp_lab_count("mt_xf_herb"), stew: mp_lab_count("mt_xf_stew"), fish: mp_lab_count("mt_xf_fish"),
        mood: T2R.read("mt_xf_mood") == true, shop: ANCHOR.get_menu(Menu.Store) != undefined };
}

// ---- shop
function mp_xf_shop_open() { ANCHOR.spawn_menu(Menu.Store, string_to_store("mt_xf_stand")); }

function mp_xf_shop(_op = "open") {
    if _op == "open" { mp_xf_shop_open(); }
    var _m = ANCHOR.get_menu(Menu.Store);
    if _m == undefined { return { open: false }; }
    if _op == "close" { _m.close(); return { open: false }; }
    return { open: true, cats: array_length(_m.categories ?? []) };
}

// ---- fish: does the new fish take part in the vote for a spot here?
function mp_xf_fish(_dx = 0, _dy = 0) {
    var _v = populate_fish(FishSpawn.Fish, FishSize.Small, WaterType.River, obj_ari.x + _dx, obj_ari.y + _dy);
    var _id = string_to_fish_id("mt_xf_fish"), _hit = false, _n = -1;
    if is_array(_v) { _n = array_length(_v); for (var _i = 0; _i < _n; _i++) { if string(_v[_i]) == string(_id) || (is_struct(_v[_i]) && string(_v[_i][$ "id"] ?? _v[_i][$ "candidate"] ?? "") == string(_id)) { _hit = true; } } }
    return { type: typeof(_v), n: _n, hit: _hit, sample: is_array(_v) && _n > 0 ? string(_v[0]) : string(_v) };
}

// ---- mood: world fact mt_xf_mood (synced like any fact) switches the town music
function mp_xf_music(_value, _ctx) {
    if T2R.read("mt_xf_mood") == true { return global.mp_xf.music; }
    return _value;
}

// Roll the fish vote _n times at the player's spot; count wins of the new fish, and give one catch.
function mp_xf_roll(_n = 300, _give = false) {
    var _id = string_to_fish_id("mt_xf_fish"), _w = 0, _none = 0;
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
    var _id = string_to_object_id("mt_xf_herb"), _cand = FORAGEABLES.candidate_positions[GRID.location_id];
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

function mp_xf_mood(_on) { T2R.write("mt_xf_mood", _on == true || _on == 1); return mp_xf_state().mood; }

function mp_xf_lab_register() {
    global.mp_xf = global[$ "mp_xf"] ?? { err: [], hook: false, music: "Music/Location Tracks/Bathhouse", shop: 0 }; // top-level init may not have run yet
    if !global.mp_xf.hook { global.mp_xf.hook = true; try { mmapi_filter("audio.music_selector", mp_xf_music); } catch (_e) { mp_xf_log("music hook", _e); } }
    mmapi_debug_register_fn("mp_xf_probe", mp_xf_probe, { description: "ext-full: which overlay data the game knows" });
    mmapi_debug_register_fn("mp_xf_spawn", mp_xf_spawn, { description: "ext-full: spawn ore|herb|stand|monster near the player (kind, dx, dy)" });
    mmapi_debug_register_fn("mp_xf_free", mp_xf_free, { description: "ext-full: empty bag slots a..b" });
    mmapi_debug_register_fn("mp_xf_roll", mp_xf_roll, { description: "ext-full: roll the fish vote n times, optionally give one catch" });
    mmapi_debug_register_fn("mp_xf_forage", mp_xf_forage, { description: "ext-full: count herb among forage spots (arg true re-rolls the daily spawn)" });
    mmapi_debug_register_fn("mp_xf_kill", mp_xf_kill, { description: "ext-full: kill all monsters" });
    mmapi_debug_register_fn("mp_xf_state", mp_xf_state, { description: "ext-full: counts of items, monsters, stands, mood" });
    mmapi_debug_register_fn("mp_xf_shop", mp_xf_shop, { description: "ext-full: open|close|status the placeholder store" });
    mmapi_debug_register_fn("mp_xf_fish", mp_xf_fish, { description: "ext-full: is the new fish in the vote at this spot" });
    mmapi_debug_register_fn("mp_xf_mood", mp_xf_mood, { description: "ext-full: world fact mt_xf_mood on/off (town music)" });
}
