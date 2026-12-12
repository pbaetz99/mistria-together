// LAB TOOLS for the example package (slice 1) of the kit: they know its ids (zz_mt_*), because a test needs something to look at. The runtime code of the extension
// (MpExt*.gml, not this file) knows no id of any package. Lab helpers answer with plain structs.
global.mp_xf = global[$ "mp_xf"] ?? { err: [] };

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
    global.mp_xf = global[$ "mp_xf"] ?? { err: [] }; // top-level init may not have run yet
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

// Lab: what stands at the points, what lives in the room.
function mp_w_state() {
    var _g = GRIDS[string_to_location_id(mp_ext_home())], _r = { loc: CURRENT_LOCATION_ID, day: global.mp_w.day, placed: global.mp_w.placed, err: global.mp_w.err, grid: _g != undefined };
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

// ---------------------------------------------------------------- lab ops for the story of the example package (they know its names; the runtime does not)

function mp_exs_lab_register() {
    mmapi_debug_register_fn("mp_lab_exs", mp_lab_exs, { description: "example story: status / switch <0|1> / music / go <location> / start / done / reset / road / bridge / mail / pushmail / scene / fact / tp / xy / npc / plate / add / dep / board / fallback / sprite" });
}

// Resets everything the example's quests and goals wrote.
function mp_lab_exs_reset() {
    var _x = global.mp_exs, _q = _x.quests;
    for (var _i = 0; _i < array_length(_q); _i++) {
        if QUEST_LOG.active.contains_key(_q[_i]) { QUEST_LOG.active.remove(_q[_i]); }
        if QUEST_LOG.completed.contains(_q[_i]) { QUEST_LOG.completed.remove(_q[_i]); }
    }
    var _bx = mp_exs_box(mp_exs_sub("kisten").strasse);
    if _bx != undefined { erase_object_node(_bx.grid, _bx.ni); }
    var _sc = mp_exs_keys(mp_exs_sub("szenen"));
    for (var _i = 0; _i < array_length(_sc); _i++) { if MIST.scene_history.contains(_sc[_i]) { MIST.scene_history.remove(_sc[_i]); } }
    var _f = ["mt_s1_hello_bau", "mt_s1_hello_kraemer", "mt_s1_hello_aelteste", "mt_s1_hello_done", "mt_s1_done", "mt_s1_herz_done", "mt_s1_road_fixed", "mt_s1_gate_open"];
    for (var _i = 0; _i < array_length(_f); _i++) { T2R.write(_f[_i], false); }
}

function mp_lab_exs(_op = "status", _a = "", _b = 0) {
    var _x = global.mp_exs, _r = undefined, _ql = _x.quests, _home = mp_ext_home();
    try {
        if _op == "switch" { if mt_ext_test_enabled() != (_a == "1" || _a == 1) { mt_toggle_ext_test(); } _r = [mt_ext_test_enabled(), mp_ext_on()]; } // the menu's own switch (host or solo)
        if _op == "go" { goto_location_id(string_to_location_id(_a), true); _r = "ok"; } // _a = location name, like "town"
        if _op == "music" { _r = mp_ext_music("game", {}); } // what the music rule table answers now (the game applies the filter in the dungeon branch only)
        if _op == "start" { QUEST_LOG.start(_a); create_quest_popup(_a); }
        if _op == "fallback" { _x.fallback = (_a == "1" || _a == 1); }
        if _op == "done" { if QUEST_LOG.active.contains_key(_a) { QUEST_LOG.active.remove(_a); } if !QUEST_LOG.completed.contains(_a) { QUEST_LOG.completed.insert(_a); } }
        if _op == "plate" { var _p = mp_exs_pt(_home, "platte_" + string(_a)); obj_ari.x = _p.x; obj_ari.y = _p.y; }
        if _op == "tp" { var _t = mp_exs_pt(_home, _a); obj_ari.x = _t.x; obj_ari.y = _t.y; }
        if _op == "xy" { var _c = string_split(_a, ","); obj_ari.x = real(_c[0]); obj_ari.y = real(_c[1]); }
        if _op == "mail" { ARI.inbox.on_new_day(); }
        if _op == "pushmail" { if !ARI.inbox.contains(_a) { ARI.inbox.push_mail(_a); } }
        if _op == "scene" {                                     // same guards as mp_exs_step: a scene forced into an open conversation crashes the driver
            if ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined || obj_ari.fsm.current_state_id() != PlayerState.Default { _r = "scene refused: conversation or menu open"; }
            else { MIST.request_scene(_a); }
        }
        if _op == "fact" { T2R.write(_a, _b == 1); }
        if _op == "add" { ARI.inventory.add(string_to_item_id(_a), _b); }
        if _op == "bridge" { // the game's "Repair the Bridge" done 4 days ago (the first letter needs 3)
            if !QUEST_LOG.completed.contains("repair_the_bridge") { QUEST_LOG.completed.insert("repair_the_bridge"); }
            QUEST_LOG.completion_timestamps.insert("repair_the_bridge", CALENDAR.time - 4 * 86400);
        }
        if _op == "road" { // road quest done _a days ago, fixed fact set (no scene)
            if !QUEST_LOG.completed.contains("mt_s1_road") { QUEST_LOG.completed.insert("mt_s1_road"); }
            QUEST_LOG.completion_timestamps.insert("mt_s1_road", CALENDAR.time - real(_a == "" ? 0 : _a) * 86400);
            T2R.write("mt_s1_road_fixed", true);
        }
        if _op == "dep" { // deposit like the donation menu: bag to box
            var _bx = mp_exs_box(mp_exs_sub("kisten").strasse);
            if _bx == undefined { _r = "no box"; } else {
                var _id = string_to_item_id(_a), _k = min(ARI.inventory.item_id_quantity(_id), _b);
                ARI.inventory.remove(_id, _k); _bx.node.inventory.add(_id, _k); _r = _k;
            }
        }
        if _op == "npc" { var _n = NPCS[string_to_npc_id(_a)]; _r = [_n.location_position.location_id, _n.location_position.pos.x, _n.location_position.pos.y]; }
        if _op == "sprite" { var _s = mp_exfg_asset(_a); _r = (_s == undefined) ? "none" : [sprite_get_width(_s), sprite_get_height(_s), sprite_get_xoffset(_s), sprite_get_yoffset(_s)]; }
        if _op == "board" { mp_exs_board_topup(); }
        if _op == "reset" { mp_lab_exs_reset(); }
    } catch (_e) { _r = string(_e); }
    var _qs = {}, _bd = [];
    for (var _i = 0; _i < array_length(_ql); _i++) {
        var _n = _ql[_i], _q = QUESTS.contains_key(_n) ? QUESTS.get(_n) : undefined;
        _qs[$ _n] = { reg: _q != undefined, tasks: (_q != undefined) ? _q.tasks.count() : -1, rw: (_q != undefined) ? _q.reward_list.count() : -1, act: mp_exs_active(_n), st: mp_exs_stage(_n), done: mp_exs_done(_n) };
    }
    if REQUEST_BOARD != undefined { for (var _i = 0; _i < REQUEST_BOARD.count(); _i++) { array_push(_bd, string(REQUEST_BOARD.get(_i))); } }
    var _pp = global[$ "mp_partner"], _bc = undefined, _sc = mp_exs_keys(mp_exs_sub("szenen")), _sn = {}, _gz = mp_exs_sub("ziele");
    try { _bc = mp_exs_box_counts(mp_exs_sub("kisten").strasse); } catch (_e2) { _bc = undefined; }
    for (var _i = 0; _i < array_length(_sc); _i++) { _sn[$ _sc[_i]] = [CUTSCENES.contains_key(_sc[_i]), MIST.scene_history.contains(_sc[_i])]; }
    return {
        r: _r, dbl: mp_ext_dbl(), id: mp_ext_id(), err: _x.err, reg: _x.reg, board_reg: _x.board_reg, board_ok: _x.board_ok, fallback: _x.fallback, q: _qs, board: _bd, topped: _x.topped,
        letters: [LETTERS.contains_key("mt_s1_letter"), ARI.inbox.contains("mt_s1_letter"), LETTERS.contains_key("mt_s1_letter2"), ARI.inbox.contains("mt_s1_letter2")], mails: ARI.inbox.contents.count(),
        hello: (_gz[$ "hello"] != undefined) ? mp_exs_hello_count(_gz.hello) : -1, facts: { done: mp_exs_fact("mt_s1_done"), hello: mp_exs_fact("mt_s1_hello_done"), herz: mp_exs_fact("mt_s1_herz_done"), fixed: mp_exs_fact("mt_s1_road_fixed"), gate: mp_exs_fact("mt_s1_gate_open") },
        scenes: _sn, plates: instance_number(obj_mp_platte), goals: _x.gs, duo: mp_exs_duo(), decider: mp_exs_decider(), doors: mp_extt_state(), box: _bc,
        px: (is_struct(_pp) ? _pp[$ "x"] : -1), py: (is_struct(_pp) ? _pp[$ "y"] : -1), ploc: (is_struct(_pp) ? _pp[$ "location_id"] : -1),
        hp_k: [mp_exfg_hp("kraemer", "h"), mp_exfg_hp("kraemer", "j")], hour: CLOCK.hour(), loc: CURRENT_LOCATION_ID, day: total_days(), gold: ARI.get_gold(), renown: ARI.renown,
        ax: round(obj_ari.x), ay: round(obj_ari.y), role: mt_role(),
        bag: { kraut: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_kraut")), brot: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_brot")), kristall: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_kristall")), stone: ARI.inventory.item_id_quantity(ItemId.OreStone), wood: ARI.inventory.item_id_quantity(ItemId.BasicWood) },
    };
}
