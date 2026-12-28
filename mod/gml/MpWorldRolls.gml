// AP-15: what the game rolls for the world is the host's roll on both screens.
// - Shops, the inn and Elsie's gossip roll from the save id and the day (Stores.gml:132, NewDay.gml:198, GossipMenu.gml:252; B-07).
//   The joiner's id is not the host's, so the MMAPI filters store.stock and gossip.selections roll the same once more with his id.
// - The story props of the world (PROPS.world, created by T2R, SaveGame.gml:90) are not in the grids: the host's changes go out
//   as event wprop right away, the world copy is the fallback. Only names the game knows as props are taken.
// - Renown is one number for both (MpProgress), so a tier reward exists once per farm: the host's game delivers it (her renown
//   delta reaches him as modify_renown, Ari.gml set_renown), hers does not.
// Already the host's elsewhere: request board (MpProgress board), breeding and incubator, new-day growth (grids of the copy),
// overworld crates (the breaker drops, the partner only erases: MpMutations "gone"), mine loot (MpMine, per player).

global.mt_wr_in = false; // inside our own second roll: the filter lets that one through

// Runs _fn(_arg) with Game.unique_identifier set to the host's save id; undefined when we are not a joiner with his id.
function mt_wr_host_roll(_fn, _arg) {
    if (global.mt_wr_in || mt_role() != "join") { return undefined; }
    var _w = mp_world_id();
    if (_w == "") { return undefined; }
    var _own = Game.unique_identifier, _r = undefined, _err = undefined;
    global.mt_wr_in = true;
    try {
        Game.unique_identifier = real(_w);
        _r = _fn(_arg);
    } catch (_e) {
        _r = undefined;
        _err = _e;
    }
    Game.unique_identifier = _own;
    global.mt_wr_in = false;
    if (_err != undefined) {
        randomize(); // the roll threw before its own randomize(): the RNG must not stay on his id and day
        mp_prog_err("world_roll", _err);
    }
    return _r;
}

// MMAPI filter store.stock (create_store_stock: store menus, the inn's day stock, the blacksmith).
function mt_wr_store_stock(_stock, _ctx) {
    var _s = mt_wr_host_roll(function(_x) { return create_store_stock(_x); }, _ctx.store) ?? _stock;
    return global.mt_wr_in ? _s : mt_h2_store(_s, _ctx.store); // AP-34 blueprint, once: our own second roll passes this filter too
}

// MMAPI filter gossip.selections (obj_elsie).
function mt_wr_gossip(_sel, _ctx) {
    return mt_wr_host_roll(function(_a) { return get_gossip_selections(); }, undefined) ?? _sel;
}

// A prop name the game knows for that location: a prop trellis point of its room whose prop is in the game data (Props.gml:72-78,
// the checks spawn_prop asserts). Anything else would stop the game when she enters the room; it is skipped and logged.
function mt_wr_prop_known(_n, _loc) {
    var _ok = false;
    if (is_string(_n) && mt_is_number(_loc) && _loc >= 0 && _loc < array_length(PROPS.world)) {
        try {
            var _pt = trellis_point_find_by_name(location_id_to_gm_room(_loc), _n, TrellisPointDataRequest.OBJECT_INDEX | TrellisPointDataRequest.PROP_NAME);
            _ok = _pt != undefined && _pt.object_index == obj_trellis_point_prop && PROP_PROTOTYPES.get(_pt.prop_name) != undefined;
        } catch (_e) { _ok = false; }
    }
    if (!_ok) { show_debug_message("[MT] prop skipped, not a known prop: " + string(_n) + " in location " + string(_loc)); }
    return _ok;
}

// Wraps PROPS (prop events) and ARI (renown reward); both are made anew per loaded game, so mp_hook_install calls this every tick.
function mt_wr_install() {
    if (PROPS != undefined && PROPS[$ "__mt_wr_create"] == undefined) {
        PROPS.__mt_wr_create = PROPS.create_prop;
        PROPS.create_prop = method(PROPS, mt_wr_prop_create);
        PROPS.__mt_wr_destroy = PROPS.destroy_prop;
        PROPS.destroy_prop = method(PROPS, mt_wr_prop_destroy);
    }
    if (ARI != undefined && ARI[$ "__mt_wr_set_renown"] == undefined) {
        ARI.__mt_wr_set_renown = ARI.set_renown;
        ARI.set_renown = method(ARI, mt_wr_set_renown);
    }
}

// T2R's Prop action (T2r.gml:1176). A prop already listed is not set again: his event may have come before her own scene set it.
function mt_wr_prop_create(_n, _loc) {
    if (PROPS.world[_loc].has(_n)) { mt_wr_prop_respawn(_n, _loc); return; }
    PROPS.__mt_wr_create(_n, _loc);
    mt_wr_prop_emit(_n, _loc, true);
}

// T2R's DestroyProp action (T2r.gml:1179).
function mt_wr_prop_destroy(_n, _loc) {
    var _r = PROPS.__mt_wr_destroy(_n, _loc);
    mt_wr_prop_emit(_n, _loc, false);
    return _r;
}

function mt_wr_prop_emit(_n, _loc, _on) {
    try {
        if (mt_role() == "host") { mp_emit_event({ k: "wprop", n: _n, pl: _loc, on: _on, loc: _loc }); }
    } catch (_e) { mp_prog_err("world_prop_emit", _e); }
}

// Joiner: the host set or removed a prop. Standing in its room she sees it at once (create_prop spawns it there), elsewhere the
// next room entry spawns it from the list (Game.gml:711). Applying it again changes nothing. true: the event was ours.
function mt_wr_on_event(_ev, _pid) {
    if (_ev[$ "k"] != "wprop") { return false; }
    if (mt_role() != "join" || PROPS == undefined) { return true; }
    var _n = _ev[$ "n"], _loc = _ev[$ "pl"];
    if (!mt_wr_prop_known(_n, _loc)) { return true; }
    var _list = PROPS.world[_loc];
    if (_ev[$ "on"] == true) {
        if (_list.has(_n)) { mt_wr_prop_respawn(_n, _loc); return true; }
        if (PROPS[$ "__mt_wr_create"] != undefined) { PROPS.__mt_wr_create(_n, _loc); } else { PROPS.create_prop(_n, _loc); } // the game's own
        return true;
    }
    var _i = _list.find_lazy(_n);
    if (_i == undefined) { return true; }
    _list.remove(_i);
    if (_loc == CURRENT_LOCATION_ID) { mt_wr_prop_despawn(_n); }
    return true;
}

// Listed but not standing here (a scene start cleared the room's props, Mist.gml:372): spawn it as the skipped create would have.
function mt_wr_prop_respawn(_n, _loc) {
    if (_loc == CURRENT_LOCATION_ID && PROPS.spawned.get(_n) == undefined) { PROPS.spawn_prop(_n); }
}

// PROPS.despawn_prop, but its dig site branch calls erase_object_node with one argument (Props.gml:161) and throws.
function mt_wr_prop_despawn(_n) {
    var _r = PROPS.spawned.remove(_n);
    if (_r == undefined) { return; }
    if (_r.type == PropResidualType.Instance) {
        if (instance_exists(_r.inst)) { instance_destroy(_r.inst); }
    } else if (_r.type == PropResidualType.GridCoordinate) {
        erase_object_node(GRID, GRID.node_index_for_cell(_r.grid_coord.x, _r.grid_coord.y));
    }
}

// ARI.set_renown: on the joiner the tier reward (chest items, the overflow stack in town, Ari.gml:403-411) is taken back; the host's
// game delivers it once for the farm when her delta reaches him. The number, quests and stats of the tier stay as the game set them.
// Host (also in Solo): what is bound to a player goes out to the other one as well (MpProgress.gml mp_ql_renown). A rank pays once per farm: the number
// can fall again (a quest both turned in, hers is taken back, MpProgress.gml mp_prog_qown_back), so the game starts above the ranks it has paid.
function mt_wr_set_renown(_v) {
    var _keep = undefined;
    if (mt_role() == "join") {
        _keep = {};
        try { _keep.inv = RENOWN_REWARD_INVENTORY.serialize(); } catch (_e) { mp_prog_err("world_renown_keep_inv", _e); }
        try { _keep.lost = GRIDS[LocationId.Town].lost_items.count(); } catch (_e) { mp_prog_err("world_renown_keep_town", _e); }
    }
    if (_keep == undefined) {
        try { ARI.renown = max(ARI.renown, min(_v, renown_level_total_cost(mt_wr_paid_level()))); } catch (_e) { mp_prog_err("world_renown_paid", _e); }
    }
    var _was = renown_to_level(ARI.renown);
    var _r = ARI.__mt_wr_set_renown(_v);
    if (_keep == undefined) {
        try {
            for (var _l = _was; _l < min(renown_to_level(ARI.renown), RENOWN.rewards.count()); _l++) {
                var _its = mp_ql_renown_bound(_l);
                if (array_length(_its) > 0) { mp_ql_send(mp_ql_key("renown", _l), _its); }
            }
        } catch (_e) { mp_prog_err("renown_bound", _e); }
    }
    if (_keep != undefined) {
        try { if (_keep[$ "inv"] != undefined) { RENOWN_REWARD_INVENTORY.deserialize(_keep.inv); } } catch (_e) { mp_prog_err("world_renown_undo_inv", _e); }
        try {
            if (_keep[$ "lost"] != undefined) {
                var _l = GRIDS[LocationId.Town].lost_items;
                while (_l.count() > _keep.lost) { _l.remove(_l.count() - 1); }
            }
        } catch (_e) { mp_prog_err("world_renown_undo_town", _e); }
    }
    return _r;
}

// The highest rank the farm was paid for: the game's own list, in the same save as the number and the box (Ari.gml:390).
function mt_wr_paid_level() {
    var _ups = GAME_STATS.renown_level_ups, _top = 0;
    for (var _i = 0; _i < array_length(_ups); _i++) { _top = max(_top, _ups[_i].level); }
    return _top;
}

// Host, world copy: the props of each location as trellis point names.
function mt_wr_snapshot_build(_snap) {
    if (PROPS == undefined) { return; }
    var _out = [];
    for (var _i = 0; _i < array_length(PROPS.world); _i++) { array_push(_out, PROPS.world[_i].to_array()); }
    _snap.props = _out;
}

// Joiner, world copy (after its day is set): the inn's day stock is rolled again, now with his id and day (her load rolled it
// with hers, Game.gml:341; villagers pick their inn meal from it, par_NPC.gml:696). His prop lists replace hers (a second copy
// sets the same); the room re-entry at the end of the apply destroys the props standing here and spawns his (Game.gml:711), as
// any room change does. Not PROPS.clear_all_current_props: its Digsite branch calls erase_object_node with one argument
// (Props.gml:161) and would throw in the middle of the apply. A prop list that does not fit leaves hers alone.
// Names the game does not know as props of that location are skipped (mt_wr_prop_known).
function mt_wr_snapshot_apply(_snap) {
    if (mt_role() != "join") { return; }
    try { INN_STOCK = create_store_stock(Store.Inn); } catch (_e) { mp_prog_err("world_roll_inn", _e); }
    var _p = _snap[$ "props"];
    if (PROPS == undefined || !is_array(_p) || array_length(_p) != array_length(PROPS.world)) { return; }
    for (var _i = 0; _i < array_length(_p); _i++) {
        if (!is_array(_p[_i])) { return; }
        for (var _j = 0; _j < array_length(_p[_i]); _j++) { if (!is_string(_p[_i][_j])) { return; } }
    }
    for (var _i = 0; _i < array_length(_p); _i++) {
        var _keep = [];
        for (var _j = 0; _j < array_length(_p[_i]); _j++) { if (mt_wr_prop_known(_p[_i][_j], _i)) { array_push(_keep, _p[_i][_j]); } }
        PROPS.world[_i] = ListFromArray(_keep);
    }
}
