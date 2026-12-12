// Housing for two (docs/PLAN-HOUSING.md): what the other player did to the house shows up for you as well.
//  - p_hm follow-ups (MpProgress.gml): one toast per change, the new look in the room you stand in, the recipe scroll.
//  - rugs (node_rug_id, not in node_object_id) and the things on tables (child_grid): rspawn / rgone / csub.
// Counted once: the acting player pays, drops and gets the item back. Everything applied here only changes data
// (erase_* without a drop, apply_* with return=false, load without paying), so nothing falls or is charged twice.

global.mp_sub_tc    = 0;
global.mp_rsig_empty = { n: -1, s: "" };

#macro MP_SUB_SCAN_FRAMES 15 // tables and shelves are looked at this often (frames), like the storage scan

// ---------------------------------------------------------------- toasts, recipe, new look (p_hm)

// The partner's name for the start of a sentence: the lower-case fallback gets a capital.
function mp_housing_name() {
    var _n = mt_partner_name();
    if _n == mt_str("partner_unknown") { _n = string_upper(string_char_at(_n, 1)) + string_delete(_n, 1, 1); }
    return _n;
}

function mp_housing_toast(_key) {
    if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        create_notification(ANCHOR.wrap_for_local(mt_tr(_key, [mp_housing_name()])));
    }
}

// obj_ryis_store.gml:332-339 hands the scroll to the buyer only, and only while he has not got the recipe yet.
// Giving it sets recipes_created at once (Ari.gml:469-471), so a second p_hm cannot give a second scroll.
function mp_housing_give_recipe(_recipe) {
    if ari_has_recipe_anywhere(_recipe) { return false; }
    ARI.give_item(new LiveItem(ItemId.CraftingScroll, _recipe), 1, false, false);
    mp_housing_toast("recipe_gift");
    return true;
}

// The room you stand in gets its new wallpaper / flooring now instead of at the next entry. apply_* work on
// CURRENT_LOCATION_ID (Decor.gml:212-214, 270-272); return=false keeps the old wallpaper from falling as an item.
function mp_housing_show_look(_was, _ev) {
    if !instance_exists(obj_ari) || !is_home_location(CURRENT_LOCATION_ID) || _ev[$ "wp"] == undefined { return; }
    var _k = location_id_to_string(CURRENT_LOCATION_ID);
    var _w = DECOR.wallpapers[$ _k];
    if _w != undefined && _ev.wp[$ _k] != undefined && json_stringify(_was.wp[$ _k]) != json_stringify(_ev.wp[$ _k]) {
        DECOR.apply_wallpaper(_w.wallpaper, _w.door_mold_sprite, false, _w.infusion);
    }
    var _f = DECOR.floorings[$ _k];
    if _f != undefined && _ev.fl[$ _k] != undefined && json_stringify(_was.fl[$ _k]) != json_stringify(_ev.fl[$ _k]) {
        DECOR.apply_flooring(_f.flooring, false, _f.infusion);
    }
}

// _was: mp_prog_home_state() before the event was applied, _ev: the p_hm event. One toast per event.
function mp_housing_on_home(_was, _ev) {
    try {
        var _fx = _ev.fx && !_was.fx;
        var _uf = _ev.uf && !_was.uf;
        if _fx { mp_housing_toast("farm_expanded"); }
        else if _uf { mp_housing_toast("house_upper"); }
        else if _ev.hu > _was.hu { mp_housing_toast("house_upgraded"); }
        else if _ev[$ "vr"] != undefined && _ev.vr != _was.vr { mp_housing_toast("house_look"); }
        if _fx { mp_housing_give_recipe(ItemId.FarmBridge); }
        if _uf { mp_housing_give_recipe(ItemId.Stairs); }
        mp_housing_show_look(_was, _ev);
    } catch (_e) {
        show_debug_message("[MT] housing on_home failed: " + string(_e));
    }
}

// ---------------------------------------------------------------- scan: rugs and things on tables

// Added to every mp_grid_snapshot: the rugs by top-left cell (none: just the signature), and each table's
// signature. The table entries are the snapshot's own node entries (mp_grid_snapshot collects them in snap.subs).
function mp_housing_snapshot(_snap) {
    _snap.rugs = {};
    _snap.rsig = undefined;
    if GRID == undefined { return; }
    var _ids = GRID.node_rug_id;
    var _n   = array_length(_ids);
    var _em  = global.mp_rsig_empty;
    if _em.n != _n { _em.n = _n; _em.s = json_stringify(array_create(_n, undefined)); }
    _snap.rsig = json_stringify(_ids);
    if _snap.rsig != _em.s { // no rug in the room: nothing to list
        var _w = GRID.dims.x;
        var _par = GRID.node_rug_parent;
        for (var _ni = 0; _ni < _n; _ni++) {
            if _ids[_ni] == undefined { continue; }
            var _p = _par[_ni];
            var _key = string(_p.top_left_x) + ":" + string(_p.top_left_y);
            if _snap.rugs[$ _key] == undefined {
                _snap.rugs[$ _key] = { cx: _ni mod _w, cy: _ni div _w, oid: _p.object_id };
            }
        }
    }
    for (var _i = 0; _i < array_length(_snap.subs); _i++) { _snap.subs[_i].ssig = mp_housing_sub_sig(_snap.subs[_i].node); }
}

// Same rugs as snapshot _b (cheap, native). Part of mp_grid_nodes_kept.
function mp_housing_rugs_kept(_b) {
    return _b[$ "rsig"] == undefined || json_stringify(GRID.node_rug_id) == _b.rsig;
}

// Which cells of the table hold something (the ids per cell). Changes when a thing is put on or taken off, or a lamp on it is
// switched (is_on, mp_lon_check): the csub then carries it, the game saves is_on with the node.
function mp_housing_sub_sig(_node) {
    var _cg = _node[$ "child_grid"];
    if _cg == undefined { return ""; }
    var _s = json_stringify(_cg.node_object_id);
    var _kids = mp_housing_children(_cg);
    for (var _i = 0; _i < array_length(_kids); _i++) { if _kids[_i].prototype[$ "interaction_turn_on"] != undefined { _s += (_kids[_i][$ "is_on"] == true) ? "1" : "0"; } }
    return _s;
}

function mp_housing_emit_csub(_e) {
    var _cg = _e.node[$ "child_grid"];
    if _cg == undefined { return; }
    mp_emit_event({ k: "csub", cx: _e.cx, cy: _e.cy, oid: _e.oid, sub: create_grid_serialization_data(_cg) });
}

// Rugs that left (mp_scan_grid, before the objects that came): a building replaces its blueprint's filler rugs, and the
// building only fits on the partner's grid once those are gone there too (can_write_object_on_node, GridUtils.gml:80-82).
function mp_housing_diff_gone(_prev, _cur) {
    if _prev[$ "rsig"] == _cur.rsig { return; }
    var _pk = struct_get_names(_prev.rugs);
    for (var _i = 0; _i < array_length(_pk); _i++) {
        var _p = _prev.rugs[$ _pk[_i]];
        var _c = _cur.rugs[$ _pk[_i]];
        if _c == undefined || _c.oid != _p.oid { mp_emit_event({ k: "rgone", cx: _p.cx, cy: _p.cy, oid: _p.oid }); }
    }
}

// Objects of the full scan (mp_scan_grid, something came or went): rugs that came and tables against the last snapshot.
function mp_housing_diff(_prev, _cur) {
    if _prev[$ "rsig"] != _cur.rsig {
        var _ck = struct_get_names(_cur.rugs);
        for (var _j = 0; _j < array_length(_ck); _j++) {
            var _q = _prev.rugs[$ _ck[_j]];
            var _n = _cur.rugs[$ _ck[_j]];
            if _q == undefined || _q.oid != _n.oid { mp_housing_emit_rspawn(_n); }
        }
    }
    // a table that is new travels whole in its fspawn; a known one whose content changed sends it
    var _by = {};
    for (var _a = 0; _a < array_length(_prev.subs); _a++) { _by[$ string(_prev.subs[_a].tlx) + ":" + string(_prev.subs[_a].tly)] = _prev.subs[_a]; }
    for (var _b = 0; _b < array_length(_cur.subs); _b++) {
        var _s = _cur.subs[_b];
        var _o = _by[$ string(_s.tlx) + ":" + string(_s.tly)];
        if _o != undefined && _o.node == _s.node && _o.ssig != _s.ssig { mp_housing_emit_csub(_s); }
    }
}

// Fast tick (nothing came or went): only the content of tables and shelves can have changed. Every 15 frames.
function mp_housing_scan_subs(_snap) {
    var _now = mp_hook_take("subs"); // a use or an interaction just happened: look now, the 15-frame look stays as the net
    if array_length(_snap.subs) == 0 { return; }
    global.mp_sub_tc++;
    if !_now && global.mp_sub_tc % mp_ticks(MP_SUB_SCAN_FRAMES) != 0 { return; }
    for (var _i = 0; _i < array_length(_snap.subs); _i++) {
        var _e = _snap.subs[_i];
        var _sig = mp_housing_sub_sig(_e.node);
        if _sig != _e.ssig {
            _e.ssig = _sig;
            mp_housing_emit_csub(_e);
        }
    }
}

// A rug travels like furniture, with everything the game saves of it (Grid.gml:1298-1300).
function mp_housing_emit_rspawn(_r) {
    var _ni = GRID.try_node_index_for_cell(_r.cx, _r.cy);
    if _ni == undefined || GRID.node_rug_parent[_ni] == undefined { return; }
    mp_emit_event({ k: "rspawn", cx: _r.cx, cy: _r.cy, oid: _r.oid, obj: create_grid_object_serialization_data(GRID.node_rug_parent[_ni], List()) });
}

// ---------------------------------------------------------------- apply (called from mp_apply_event)

// The things lying on a table: each node once (a thing covers several cells), also those on a thing.
function mp_housing_children(_cg) {
    var _out = [];
    for (var _x = 0; _x < _cg.dims.x; _x++) {
        for (var _y = 0; _y < _cg.dims.y; _y++) {
            var _ci = _cg.node_index_for_cell(_x, _y);
            if _cg.node_object_id[_ci] == undefined { continue; }
            var _p = _cg.node_parent[_ci];
            if !array_contains(_out, _p) { array_push(_out, _p); }
        }
    }
    return _out;
}

// Things loaded into a table that already has its renderer get none themselves (the child grid is never is_setup,
// Grid.gml:210): create theirs, as the game does for a thing the player puts down (use_item.gml:101 returns the child).
function mp_housing_show_children(_grid, _table) {
    if _table == undefined || _table[$ "child_grid"] == undefined { return; }
    if _table[$ "renderer"] == undefined || !instance_exists(_table.renderer) { return; }
    var _kids = mp_housing_children(_table.child_grid);
    for (var _i = 0; _i < array_length(_kids); _i++) { _grid.initialize_node_renderer(_kids[_i]); }
}

// A table that arrives with things on it (fspawn): they are loaded after its renderer was made.
function mp_housing_after_fspawn(_grid, _ev) {
    try {
        var _ni = _grid.try_node_index_for_cell(_ev.obj.top_left_x, _ev.obj.top_left_y);
        if _ni != undefined { mp_housing_show_children(_grid, _grid.node_parent[_ni]); }
    } catch (_e) {
        show_debug_message("[MT] housing after_fspawn failed: " + string(_e));
    }
}

// true when the room of the player changed and mp_apply_player_events must rebase the scan.
function mp_housing_apply(_grid, _ev, _is_current) {
    try {
        if _ev.k == "rspawn" { return mp_housing_apply_rspawn(_grid, _ev); }
        if _ev.k == "rgone"  { return mp_housing_apply_rgone(_grid, _ev); }
        if _ev.k == "csub"   { return mp_housing_apply_csub(_grid, _ev, _is_current); }
    } catch (_e) {
        show_debug_message("[MT] housing " + string(_ev.k) + " failed: " + string(_e));
    }
    return false;
}

function mp_housing_apply_rspawn(_grid, _ev) {
    if _ev[$ "obj"] == undefined { return false; }
    var _ni = _grid.try_node_index_for_cell(_ev.cx, _ev.cy);
    if _ni == undefined || _grid.node_rug_id[_ni] != undefined { return false; } // a rug lies there already
    _grid.load_objects([_ev.obj], []); // the game's own writer: validity, renderer in the current room
    return true;
}

// No drop: the one who picked it up got the item (Pick.gml:381 ff.).
function mp_housing_apply_rgone(_grid, _ev) {
    var _ni = _grid.try_node_index_for_cell(_ev.cx, _ev.cy);
    if _ni == undefined || _grid.node_rug_id[_ni] != _ev.oid { return false; }
    return erase_rug_node(_grid, _ni);
}

// The table's content is replaced by the sender's. Erasing a thing drops nothing (the sender holds what he took);
// things loaded into a child grid get no renderer by themselves (Grid.gml:210, is_setup is false there).
function mp_housing_apply_csub(_grid, _ev, _is_current) {
    if _ev[$ "sub"] == undefined { return false; }
    var _ni = _grid.try_node_index_for_cell(_ev.cx, _ev.cy);
    if _ni == undefined { return false; }
    var _node = _grid.node_parent[_ni];
    if _node == undefined || _node.object_id != _ev.oid || _node[$ "child_grid"] == undefined { return false; }
    var _cg = _node.child_grid;
    var _old = mp_housing_children(_cg);
    for (var _i = 0; _i < array_length(_old); _i++) {
        if _old[_i][$ "inventory"] != undefined { _old[_i].inventory.drain(); }
        erase_object_node_by_parent(_cg, _old[_i]);
    }
    _cg.load(_ev.sub);
    if _is_current { mp_housing_show_children(_grid, _node); }
    var _b = global.mp_grid_base; // no echo: the next scan finds this content as already sent
    if _is_current && _b != undefined {
        for (var _k = 0; _k < array_length(_b.subs); _k++) {
            if _b.subs[_k].node == _node { _b.subs[_k].ssig = mp_housing_sub_sig(_node); }
        }
    }
    return false;
}
