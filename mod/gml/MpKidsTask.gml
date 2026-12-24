// AP-41 tasks of the grown-up children (plans/ap41-kinder-wachsen.md section 6). Chosen in the Co-op tab, one row per adult child:
// tap shows the next task (mt_kg_tasks). The joiner asks the host ("kta"), the host sets it in the farm list (tk), both see it from kd.
// Only the host runs them, only on the farm while he is there (E1: his grid scan carries the effect to the joiner), from 7:00, while
// the child is not sulking. The child comes out next to him, walks to each target, plays the task's animation and does it once;
// tk { a, n, d } counts today's work in the saved list, so a restart does nothing twice. What is left at the end of the day lapses.

#macro MT_KT_HOUR     7     // work starts at this hour
#macro MT_KT_END      20    // and stops at this one
#macro MT_KT_REACH    14    // px: close enough to work on a target
#macro MT_KT_LOOK     30    // frames between looks for the next target
#macro MT_KT_BACKOFF  20    // after a look that found nothing the wait grows by one look each time, up to this many (10 s)
#macro MT_KT_WAKE     32    // px around a target: its picture is woken from the camera's cull before the game's calls (mt_kt_wake)
#macro MT_KT_SKIPS    12    // unreachable targets before it gives up for the day
#macro MT_KT_WANT_MS  5000  // joiner: her tap shows at once, until the host's list says otherwise or this passes

global.mt_kt = { want: {} };

// ---------------------------------------------------------------- pure

// The task after _a in the row's cycle.
function mt_kt_next(_a) {
    var _l = mt_kg_tasks(), _n = array_length(_l), _i = 0;
    for (var _j = 0; _j < _n; _j++) { if (_l[_j] == _a) { _i = _j; } }
    return _l[(_i + 1) mod _n];
}

// Targets one task does a day: the work is small, wood and stone give real goods.
function mt_kt_limit(_a) { return (_a == "wood" || _a == "stone") ? 10 : 20; }

// The animation of a task (plan section 4).
function mt_kt_anim(_a) {
    if (_a == "water") { return AnimationName.Water; }
    if (_a == "wood" || _a == "stone") { return AnimationName.Axe; }
    if (_a == "harvest" || _a == "forage") { return AnimationName.Pickup; }
    return AnimationName.Action;
}

// Work left today: an adult with a task that is not done.
function mt_kt_left(_k, _today) {
    var _t = _k[$ "tk"];
    return (_k[$ "s"] ?? 0) == MT_KG_ADULT && is_struct(_t) && _t.a != "none" && (_t.d != _today || _t.n < mt_kt_limit(_t.a));
}

// Set task _a: "ok", "same" (already set) or "kind" (unknown task, not grown up). Today's count stays (one day's work, also across
// switching back and forth).
function mt_kt_set(_k, _a, _today) {
    if (!array_contains(mt_kg_tasks(), _a) || (_k[$ "s"] ?? 0) != MT_KG_ADULT) { return "kind"; }
    var _t = _k[$ "tk"];
    if (is_struct(_t) && _t.a == _a) { return "same"; }
    _k.tk = { a: _a, n: (is_struct(_t) && _t.d == _today) ? _t.n : 0, d: _today };
    return "ok";
}

// One target done today.
function mt_kt_count(_k, _today) {
    var _t = _k.tk;
    _k.tk = { a: _t.a, n: ((_t.d == _today) ? _t.n : 0) + 1, d: _today };
}

// Nothing more to do today (no target left, or none it can reach).
function mt_kt_done(_k, _today) { _k.tk = { a: _k.tk.a, n: mt_kt_limit(_k.tk.a), d: _today }; }

// ---------------------------------------------------------------- the row and "kta"

// Co-op tab (MpMenu.gml): one row per grown-up child, "Ellie's chore   Watering"; tap: the next task.
function mt_kt_rows(_menu, _row) {
    if (!mt_kl_on()) { return; }
    var _l = global.mt_kids.l;
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _k = _l[_i];
        if ((_k[$ "s"] ?? 0) != MT_KG_ADULT) { continue; }
        var _el = _menu.element(ANCHOR.wrap_for_local(mt_tr("row_kid_task", [_k.n])), _row, true).set_tap_callback(mt_kt_tap, [_k.k]);
        _el.text_label.set_max_width(92);
        var _v = ANCHOR.text(_el).set_align(Align.RightIn, Align.Middle).set_x(-7).set_lut(COMMON_LUT).set_max_width(58);
        _v.set_think_callback(function(_v, _key) { _v.set_text(mt_str("kid_task_" + mt_kt_shown(_key))); }, [_v, _k.k]);
    }
}

// The task the row shows: the joiner's own tap for a moment, else the list's.
function mt_kt_shown(_key) {
    var _k = mt_kc_find(_key);
    var _a = (_k == undefined || !is_struct(_k[$ "tk"])) ? "none" : _k.tk.a;
    var _w = global.mt_kt.want[$ _key];
    if (_w == undefined) { return _a; }
    if (_w.a == _a || current_time() - _w.t > MT_KT_WANT_MS) { struct_remove(global.mt_kt.want, _key); return _a; }
    return _w.a;
}

function mt_kt_tap(_key) {
    var _k = mt_kc_find(_key);
    if (_k == undefined) { return; }
    var _a = mt_kt_next(mt_kt_shown(_key));
    if (!mp_is_host()) {
        if (!mp_partner_connected()) { mp_mar_toast("kid_no_host", [_k.n]); return; }
        global.mt_kt.want[$ _key] = { a: _a, t: current_time() };
        mp_emit_event({ k: "kta", to: mp_mar_pid(), kid: _key, a: _a });
    } else if (mt_kt_set(_k, _a, mt_kg_today()) == "ok") {
        global.mt_kids.v += 1;
    }
    if (_a != "none" && !mt_kg_willing(_k)) { mp_mar_toast("kid_no_mood", [_k.n]); } // set, but it works only once looked after
}

// Host: the joiner chose a task. true when _ev was one.
function mt_kt_on_event(_ev) {
    if (_ev.k != "kta") { return false; }
    if (!mp_is_host() || !mt_kl_on() || !mt_kids_str(_ev[$ "kid"], 64) || !is_string(_ev[$ "a"])) { return true; }
    var _k = mt_kc_find(_ev.kid);
    if (_k != undefined && mt_kt_set(_k, _ev.a, mt_kg_today()) == "ok") { global.mt_kids.v += 1; }
    return true;
}

// ---------------------------------------------------------------- host: out to work

// Host, each kids poll: a grown-up child with work left comes out next to him when he is on the farm in working hours.
// shortcut: it appears where he stands (no walk out of the house door), upgrade with a door spot of the farmhouse.
function mt_kt_host_poll() {
    if (!mt_kl_on() || CURRENT_LOCATION_ID != LocationId.Farm || (CURRENT_DYN_INDEX ?? -1) != -1 || !instance_exists(obj_ari)) { return; }
    var _h = CLOCK.hour();
    if (_h < MT_KT_HOUR || _h >= MT_KT_END) { return; }
    var _l = global.mt_kids.l, _today = mt_kg_today();
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _k = _l[_i];
        if (is_struct(_k[$ "pl"]) || !mt_kt_left(_k, _today) || !mt_kg_willing(_k)) { continue; }
        _k.pl = { l: LocationId.Farm, x: obj_ari.x, y: obj_ari.y, m: "work", ax: obj_ari.x, ay: obj_ari.y };
        global.mt_kids.v += 1;
    }
}

// Host, each frame of a child at work (MpKidsLive.gml mt_kl_brain): to the next target, do it, count it; home when done.
function mt_kt_brain(_o, _k) {
    var _today = mt_kg_today(), _h = CLOCK.hour();
    if (!mt_kt_left(_k, _today) || !mt_kg_willing(_k) || _h < MT_KT_HOUR || _h >= MT_KT_END || CURRENT_LOCATION_ID != _k.pl.l) {
        _k.pl = undefined; // home (the spawn step ends it)
        global.mt_kids.v += 1;
        return false;
    }
    var _a = _k.tk.a;
    if (_o.kt != undefined && _o.kt_a != _a) { _o.kt = undefined; _o.kl_path = []; } // the row was tapped on the way: that target is of the old chore
    if (_o.kt == undefined) {
        _o.kt_t -= 1;
        if (_o.kt_t > 0) { return false; }
        _o.kt_t = MT_KT_LOOK;
        _o.kt = mt_kt_target(_a, _o.x, _o.y, _o.kt_skip, _k);
        if (_o.kt == undefined) {
            if (mt_kt_needs_store(_a) && mt_kt_store_pick(_a == "harvest", _o.x, _o.y, true) == undefined) { // nowhere to put it (said once): the day is over for this chore
                mt_kt_done(_k, _today);
                global.mt_kids.v += 1;
            } else { // nothing right now is not "done today": it stays out and looks again, a little later each time
                _o.kt_miss += 1;
                _o.kt_t = MT_KT_LOOK * min(_o.kt_miss, MT_KT_BACKOFF);
            }
            return false;
        }
        _o.kt_miss = 0;
        _o.kt_a = _a;
        _o.kl_path = mt_kl_path(_o.x, _o.y, _o.kt.x, _o.kt.y, _o.kt.reach - 2);
    }
    if (point_distance(_o.x, _o.y, _o.kt.x, _o.kt.y) <= _o.kt.reach) {
        _o.kl_c = mt_kl_card(_o.kt.x - _o.x, _o.kt.y - _o.y, _o.kl_c);
        if (mt_kt_apply(_a, _o.kt, _o)) {
            mt_kt_count(_k, _today);
            mp_grid_mark("kids"); // the grid or a chest changed: his scan sends it now, not at the next cross-check
            global.mt_kids.v += 1;
            mt_kl_busy(_o, mt_kt_anim(_a), 40);
        } else {
            _o.kt_skip[$ _o.kt.id] = true; // gone or changed meanwhile: not again today
        }
        _o.kt = undefined;
        _o.kl_path = [];
        return true;
    }
    if (array_length(_o.kl_path) == 0) { // no way there: leave it for today
        _o.kt_skip[$ _o.kt.id] = true;
        _o.kt = undefined;
        if (struct_names_count(_o.kt_skip) >= MT_KT_SKIPS) { mt_kt_done(_k, _today); global.mt_kids.v += 1; }
        return false;
    }
    return mt_kl_walk(_o, mt_kl_speed(_k.s));
}

// The nearest target of task _a in the host's room, not in _skip: { id, x, y, reach, ... }, or undefined. _k: the child (for the note).
function mt_kt_target(_a, _x, _y, _skip, _k) {
    if (mt_kt_needs_store(_a) && mt_kt_store_pick(_a == "harvest", _x, _y, true) == undefined) { // nowhere to put what it gets: say so once
        mp_mar_toast("kid_no_store", [_k.n]);
        return undefined;
    }
    if (_a == "water") { return mt_kt_water_target(_x, _y, _skip); }
    if (_a == "animals") { return mt_kt_animal_target(_x, _y, _skip); }
    return mt_kt_scan(_x, _y, _skip, _a);
}

// The game deactivates the pictures (obj_node_renderer) outside the camera (Camera.gml process_culls) and itself guards its calls on a
// node with instance_exists(node.renderer) (new day, level_up_crop). A chore far from the host must work through the game's own calls,
// which want the picture (sprite change, sway, destroy), so the picture of the target is woken for this frame; the next cull takes it back.
function mt_kt_wake(_t) {
    var _n = _t[$ "node"];
    if (_n != undefined && _n[$ "renderer"] != undefined && !mt_kt_drawn(_n)) { instance_activate_region(_t.x - MT_KT_WAKE, _t.y - MT_KT_WAKE, MT_KT_WAKE * 2, MT_KT_WAKE * 2); }
}

// Node _n has a live picture. The partner's change clears the field (mp_erase_object_node), and instance_exists(undefined) throws
// (lab 24.12.2026: the joiner took the plant the child walked to, the child stood still until the host left the room).
function mt_kt_drawn(_n) { return _n[$ "renderer"] != undefined && instance_exists(_n.renderer); }

// Do it on target _t if it is still to do. true: done (counts).
function mt_kt_apply(_a, _t, _o) {
    mt_kt_wake(_t);
    if (_a == "water") { return mt_kt_water(_t); }
    if (_a == "animals") { return mt_kt_animals(_t); }
    if (_a == "harvest" || _a == "forage") { return mt_kt_pick(_t, _a == "forage"); }
    if (_a == "wood" || _a == "stone") { return mt_kt_break(_t, _a); }
    return false;
}

// ---------------------------------------------------------------- watering (Water.gml water_node, without the player's rumble)

// The nearest dry soil tile under a crop (not a forage plant). Tiles are 2x2 cells, watered as one (water_chunk).
function mt_kt_water_target(_x, _y, _skip) {
    var _best = undefined, _bd = infinity;
    for (var _i = 0; _i < GRID.dims.x; _i += 2) {
        for (var _j = 0; _j < GRID.dims.y; _j += 2) {
            var _ni = GRID.node_index_for_cell(_i, _j), _oid = GRID.node_object_id[_ni];
            if (_oid == undefined || object_id_to_object_category(_oid) != ObjectCategory.Crop || !can_water_node(GRID, _ni)
                || GRID.node_terrain_kind[_ni] != TerrainKind.Ground) { continue; }
            var _n = GRID.node_parent[_ni];
            if (_n == undefined || has_flag(_n.ctx, CropFlag.FORAGEABLE)) { continue; }
            var _id = string(_i) + "," + string(_j);
            if (_skip[$ _id] != undefined) { continue; }
            var _tx = _i * 8 + 8, _ty = _j * 8 + 8, _d = point_distance(_x, _y, _tx, _ty);
            if (_d < _bd) { _bd = _d; _best = { id: _id, cx: _i, cy: _j, x: _tx, y: _ty, reach: MT_KT_REACH }; }
        }
    }
    return _best;
}

function mt_kt_water(_t) {
    var _ni = GRID.node_index_for_cell(_t.cx, _t.cy);
    if (!can_water_node(GRID, _ni) || GRID.node_terrain_kind[_ni] != TerrainKind.Ground) { return false; }
    water_chunk(GRID, _t.cx, _t.cy); // his grid scan sends it (MpMutations.gml)
    GRID.update_tilemap_for_node(_t.cx, _t.cy);
    TANGO.play(fiddle_get("tool_fx/water").main_sfx, _t.x, _t.y);
    return true;
}

// ---------------------------------------------------------------- the other chores (S6): what it works on, what it gets
// Only the host's room and his grid: every change goes to the joiner with his scans (crops, objects, chests, animals, the manger), as
// for his own hand. No skill points, no perks, no counters of the player: a child's work is the farm's, not hers or his.

// A chore that brings goods: harvest into a shipping bin, the others into the nearest chest.
function mt_kt_needs_store(_a) { return _a == "harvest" || _a == "forage" || _a == "wood" || _a == "stone"; }

// The storage nodes of this room a chore may put things in: the shipping bins (_bin) or the player's chests.
function mt_kt_stores(_bin) {
    var _out = [], _all = _bin ? shipping_bins() : STORAGE_NODES;
    for (var _i = 0; _i < _all.count(); _i++) {
        var _n = _all.get(_i);
        if (!_bin && !mp_chests_is_chest(_n.prototype)) { continue; }
        var _ni = GRID.try_node_index_for_cell(_n.top_left_x, _n.top_left_y);
        if (_ni != undefined && GRID.node_parent[_ni] == _n) { array_push(_out, _n); }
    }
    return _out;
}

// The one nearest to _x, _y, or undefined. Not one somebody has open (the partner's claim, the host's own menu) unless _any.
function mt_kt_store_pick(_bin, _x, _y, _any = false) {
    var _l = mt_kt_stores(_bin), _best = undefined, _bd = infinity, _m = ANCHOR.get_menu(Menu.Storage);
    var _open = (_m == undefined) ? undefined : mp_chest_lock_menu_node(_m);
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _n = _l[_i];
        if (!_any && (mt_sorter_node_busy(_n) || _n == _open)) { continue; }
        var _p = position_for_furniture_renderer(_n), _d = point_distance(_x, _y, _p.x, _p.y); // from the cells: a culled chest has a place too
        if (_d < _bd) { _bd = _d; _best = _n; }
    }
    return _best;
}

// Put _items (item ids or items) into _store; what does not fit lies on the ground at _x, _y (nothing is lost).
function mt_kt_put(_store, _items, _x, _y) {
    var _rest = [];
    for (var _i = 0; _i < array_length(_items); _i++) {
        if (_store.inventory.add(_items[_i], 1) > 0) { array_push(_rest, _items[_i]); }
    }
    if (array_length(_rest) > 0) { drop_item(_rest, _x, _y); }
}

// Targets of a chore on a grid object: the nearest not skipped one that mt_kt_fits likes. Objects are found by their top-left cell, their
// place is where the game puts the picture (Crops, Stumps, Rocks, Bushes: cell * 8 + the prototype's offset), so it does not depend on
// whether the picture is alive: farm-wide like the watering, wherever the host stands.
function mt_kt_scan(_x, _y, _skip, _a) {
    var _best = undefined, _bd = infinity, _w = GRID.dims.x, _len = array_length(GRID.node_object_id); // flat arrays: no call per empty cell (MpMine.gml)
    for (var _ni = 0; _ni < _len; _ni++) {
        if (GRID.node_object_id[_ni] == undefined) { continue; }
        var _n = GRID.node_parent[_ni], _i = _ni mod _w, _j = _ni div _w;
        if (_n == undefined || _n.top_left_x != _i || _n.top_left_y != _j || !mt_kt_fits(_a, _n)) { continue; }
        var _id = string(_i) + "," + string(_j);
        if (_skip[$ _id] != undefined) { continue; }
        var _off = _n.prototype[$ "offset"], _tx = _i * 8 + ((_off == undefined) ? 0 : _off.x), _ty = _j * 8 + ((_off == undefined) ? 0 : _off.y);
        var _d = point_distance(_x, _y, _tx, _ty);
        if (_d < _bd) { _bd = _d; _best = { id: _id, ni: _ni, node: _n, x: _tx, y: _ty, reach: mt_kt_reach(_n) }; }
    }
    return _best;
}

// Close enough: a big stump or rock is reached at its edge, not its middle.
function mt_kt_reach(_n) {
    var _s = _n.prototype[$ "size"];
    return MT_KT_REACH + (is_struct(_s) ? max(_s.x, _s.y) * 4 : 0);
}

// Is _n a thing chore _a works on, as it is now? Harvest: a ripe crop or berry bush; forage: a ripe wild plant; wood: a stump or branch
// the lowest axe breaks; stone: a rock the lowest pickaxe breaks. (Not a standing tree: it takes the player's many blows and falls.)
function mt_kt_fits(_a, _n) {
    var _cat = object_id_to_object_category(_n.object_id);
    if (_a == "wood") { return _cat == ObjectCategory.Stump && _n.prototype.minimum_quality == QualityId.Tier1 && _n.prototype.drop_bundle != undefined; }
    if (_a == "stone") { return _cat == ObjectCategory.Rock && _n.prototype.minimum_quality == QualityId.Tier1 && _n.prototype.drop_bundle != undefined; }
    if (_a != "harvest" && _a != "forage") { return false; }
    if (_cat == ObjectCategory.Bush) { return _a == "harvest" && can_interact(_n) && _n.prototype.harvest != undefined; }
    if (_cat != ObjectCategory.Crop || _n.prototype.harvest == undefined || _n.object_id == ObjectId.MysteryBag || _n.object_id == ObjectId.MagicKey) { return false; }
    return has_flag(_n.ctx, CropFlag.FORAGEABLE) == (_a == "forage") && can_interact(_n);
}

// Harvest or forage on target _t: the crop goes through the game's own harvest (a regrowing one stays), the yield into the store.
function mt_kt_pick(_t, _forage) {
    var _n = _t.node;
    if (GRID.node_parent[_t.ni] != _n || !mt_kt_drawn(_n) || !mt_kt_fits(_forage ? "forage" : "harvest", _n)) { return false; }
    var _store = mt_kt_store_pick(!_forage, _t.x, _t.y);
    if (_store == undefined) { return false; }
    mp_harvest_by_hand(_n); // MpItems.gml: with the joiner's pick of the same plant one yield
    if (object_id_to_object_category(_n.object_id) == ObjectCategory.Bush) { // Interact.gml:223-232 without the player's parts
        _n.day_count = 0;
        _n.renderer.set_sprite(_n.prototype.sprites[CALENDAR.season()][0]);
        if (_n.prototype.target_terrain == TerrainKind.Water) { _n.renderer.water_base_renderer.sprite_index = _n.prototype.water_bases[0]; }
    } else {
        process_crop_harvest(_n, Cardinal.South);
    }
    mt_kt_put(_store, array_create(max(1, _n.prototype.count), _n.prototype.harvest), _t.x, _t.y);
    return true;
}

// Wood and stone on target _t: the node goes with the game's drop table, the goods into the nearest chest.
function mt_kt_break(_t, _a) {
    var _n = _t.node;
    if (GRID.node_parent[_t.ni] != _n || !mt_kt_drawn(_n) || !mt_kt_fits(_a, _n)) { return false; }
    var _store = mt_kt_store_pick(false, _t.x, _t.y);
    if (_store == undefined) { return false; }
    var _items = _n.prototype.drop_bundle.choose_drop().to_array();
    if (_a == "stone") {
        create_rock_debris(_n.renderer);
        TANGO.play(fiddle_get("tool_fx/pick").destroyed.sfx, _t.x, _t.y);
    } else {
        TANGO.play(fiddle_get("tool_fx/chop").destroyed.stump_sfx, _t.x, _t.y);
    }
    erase_object_node(GRID, _t.ni); // his grid scan sends it
    mt_kt_put(_store, _items, _t.x, _t.y);
    return true;
}

// ---------------------------------------------------------------- animals: pet, and feed from the manger

// Is there food in the manger (Stable.gml: the arrays hold items or undefined; stable_food_from_inventory takes the first)?
function mt_kt_manger_has(_s) {
    var _l = _s.building.prototype.double_manger ? array_concat(_s.left_inventory, _s.right_inventory) : _s.inventory;
    for (var _i = 0; _i < array_length(_l); _i++) { if (_l[_i] != undefined) { return true; } }
    return false;
}

// Something to do for animal _a today: pet it, or feed it when there is food in its manger.
function mt_kt_animal_needs(_a) {
    return _a.stable != undefined && (_a.can_pet() || (!_a.has_eaten && mt_kt_manger_has(_a.stable)));
}

// The nearest animal outside that wants care, or a barn's door when animals inside do: { id, x, y, reach, an | stable }.
function mt_kt_animal_target(_x, _y, _skip) {
    var _best = undefined, _bd = infinity, _bl = get_buildings();
    for (var _i = 0; _i < _bl.count(); _i++) {
        var _b = _bl.get(_i);
        if (_b[$ "stable"] == undefined) { continue; }
        var _an = _b.stable.animals(), _door = false;
        for (var _j = 0; _j < _an.count(); _j++) {
            var _a = _an.get(_j);
            if (!mt_kt_animal_needs(_a)) { continue; }
            var _in = _a.instance;
            if (_in != undefined && instance_exists(_in)) {
                var _id = "a" + string(_a.idx), _d = point_distance(_x, _y, _in.x, _in.y);
                if (_skip[$ _id] == undefined && _d < _bd) { _bd = _d; _best = { id: _id, x: _in.x, y: _in.y, reach: MT_KT_REACH, an: _a }; }
            } else if (_a.is_home()) {
                _door = true;
            }
        }
        var _did = "b" + string(_b.top_left_x) + "," + string(_b.top_left_y);
        if (_door && _skip[$ _did] == undefined) {
            var _dx = building_send_animal_out_x(_b), _dy = building_send_animal_out_y(_b), _dd = point_distance(_x, _y, _dx, _dy);
            if (_dd < _bd) { _bd = _dd; _best = { id: _did, x: _dx, y: _dy, reach: MT_KT_REACH, stable: _b.stable }; }
        }
    }
    return _best;
}

// Pet and feed one animal with the game's own calls (they give the hearts and the host the ranching points). true: it did something.
function mt_kt_care_animal(_a) {
    var _did = false;
    if (_a.can_pet()) { _a.pet(); _did = true; }
    if (!_a.has_eaten && mt_kt_manger_has(_a.stable) && animal_try_to_eat_from_stable(_a, _a.stable) == true) { _did = true; }
    var _in = _a.instance;
    if (_did && _in != undefined && instance_exists(_in)) {
        _in.bark_emitter.emit(BarkId.Heart, BarkType.Thought);
        if (SETTINGS.get("sound_animals")) { TANGO.play(_a.sounds().positive_react, _in.x, _in.y); }
    }
    return _did;
}

// The animals chore on target _t: that animal, or every animal inside the barn behind that door.
function mt_kt_animals(_t) {
    var _did = false;
    if (_t[$ "an"] != undefined) { return (_t.an.stable != undefined) && mt_kt_animal_needs(_t.an) && mt_kt_care_animal(_t.an); }
    var _an = _t.stable.animals();
    for (var _i = 0; _i < _an.count(); _i++) {
        var _a = _an.get(_i);
        if (_a.is_home() && mt_kt_animal_needs(_a) && mt_kt_care_animal(_a)) { _did = true; }
    }
    return _did;
}
