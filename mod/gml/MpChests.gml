// Chests anywhere (docs/PLAN-CHESTS-ANYWHERE.md): a storage chest can be put down in every saved location, not only
// on the farm and in the houses. The game decides in three places (Furniture.gml): the preview and write_furniture_to_location
// both need the location in proto.placeable_locations, and the rule grid is only looked at inside that list.
//  - mp_chests_patch (once): marks each storage chest prototype with the vanilla list + rule, adds the new locations to its list
//    and sets the rule grid to None for good (the new places have no "Placeable" tile flag). The rule grid is one per prototype,
//    but the game applies it to the grid that is WRITTEN, not to the room the player is in: loading a save, the world snapshot
//    and the partner's chests all write into other locations, so a rule that follows the room would drop (and on the next save
//    lose) every chest in a new location whenever the player is in the farm or a house.
//  - mp_chests_guard (furniture.place_guard): in a location of the vanilla list it enforces the vanilla rule itself (same call
//    the game makes), in the new locations it vetoes collision (the game never checks it: can_write_object_on_node gets
//    can_overlap_collision = true), a door zone and a dig / NPC farm tile.
//  - Rooms the game does not save (NPC houses, Location.serializable false): their chests live in the mod's per-save sidecar
//    (mp_ich_* below, MpMenu.gml modsave). Without the mod such a save simply has no chests there; the sidecar keeps them.
// Nothing here is multiplayer-only: Solo gets the same chests. A partner's chest arrives through fspawn with
// global.mp_chests_apply set (MpMutations.gml), so it is never judged by the local rules.

#macro MP_CHESTS_NPC_INTERIORS true  // NPC buildings take chests too. The game does not save those rooms: the mod keeps their chests in its sidecar (mp_ich_*)
#macro MP_CHESTS_DOOR_MARGIN 3       // cells kept free around a door, room transition or ladder
#macro MP_CHESTS_TOAST_MS 1500       // at most one "can't put a chest here" toast per this many milliseconds (current_time runs in Solo too)

// Left out: appliances and special chests (they belong to a place or a story), story rooms (a chest there could block a scene).
global.mp_chests_skip_names = ["stable_storage", "dragon_chest", "mimic", "festival", "icebox", "fridge"];
global.mp_chests_skip_locs  = ["water_seal", "earth_seal", "fire_seal", "ruins_seal", "void_seal", "priestess_quarters", "narrows_secret", "beach_secret"];

global.mp_chests_patched = false;
global.mp_chests_apply   = false; // true while a partner's chest is loaded into the grid (MpMutations.gml, fspawn)
global.mp_chests_protos  = [];
global.mp_chests_toast   = -MP_CHESTS_TOAST_MS;

// Chests in rooms the game does not save (see mp_ich_* at the end).
global.mp_ich_locs    = []; // LocationIds of those rooms, set by mp_chests_patch
global.mp_ich_names   = []; // their names, same order
global.mp_ich_saved   = undefined; // {v, locs} as last loaded from / written to the sidecar
global.mp_ich_pending = {}; // name -> records read from the sidecar that are not in the room yet
global.mp_ich_into    = {}; // name -> the grid object they were put into (a rebuilt grid starts empty again)
global.mp_ich_keep    = {}; // name -> records that could not be put back; carried to the next save, never dropped
global.mp_ich_ident   = undefined; // the save (Game.unique_identifier) the state above belongs to

// Locations that take a chest on top of the vanilla ones: saved ones (never the dungeon); NPC buildings with the constant.
function mp_chests_location_ok(_i) {
    var _l = LOCATIONS[_i];
    if _l == undefined || _i == LocationId.Dungeon || array_contains(global.mp_chests_skip_locs, location_id_to_string(_i)) { return false; }
    if _l.serializable { return true; }
    if !MP_CHESTS_NPC_INTERIORS || _l.building == undefined { return false; }
    return _i != string_to_location_id("abandoned_mines") && _i != string_to_location_id("abandoned_pit");
}

// A storage chest of the player (not the shipping bin, not the quest turn-in box, none of the skip list).
function mp_chests_is_chest(_p) {
    var _ic = _p[$ "interaction_chest"];
    if _ic == undefined || !_ic.belongs_to_ari || _ic.shipping_bin { return false; }
    var _n = object_id_to_string(_p.object_id);
    for (var i = 0; i < array_length(global.mp_chests_skip_names); i++) {
        if string_pos(global.mp_chests_skip_names[i], _n) > 0 { return false; }
    }
    return true;
}

function mp_chests_patch() {
    if global.mp_chests_patched || NODE_PROTOTYPES == undefined || LOCATIONS == undefined { return; }
    global.mp_chests_patched = true;
    var _new = [];
    for (var i = 0; i < LocationId.LEN; i++) {
        if mp_chests_location_ok(i) {
            array_push(_new, i);
            if !LOCATIONS[i].serializable {
                array_push(global.mp_ich_locs, i);
                array_push(global.mp_ich_names, location_id_to_string(i));
            }
        }
    }
    for (var i = 0; i < array_length(NODE_PROTOTYPES); i++) {
        var _p = NODE_PROTOTYPES[i];
        if _p == undefined || _p[$ "category_id"] != ObjectCategory.Furniture || !mp_chests_is_chest(_p) { continue; }
        var _vanilla = [];
        array_copy(_vanilla, 0, _p.placeable_locations, 0, array_length(_p.placeable_locations));
        var _rule = ds_grid_create(ds_grid_width(_p.rule_grid), ds_grid_height(_p.rule_grid));
        for (var _x = 0; _x < ds_grid_width(_rule); _x++) { for (var _y = 0; _y < ds_grid_height(_rule); _y++) { _rule[# _x, _y] = _p.rule_grid[# _x, _y]; } } // ds_grid_copy is not used by the game
        _p.mp_chest = { locs: _vanilla, rule: _rule };
        ds_grid_set_region(_p.rule_grid, 0, 0, ds_grid_width(_p.rule_grid) - 1, ds_grid_height(_p.rule_grid) - 1, TileFlag.None);
        for (var j = 0; j < array_length(_new); j++) {
            if !array_contains(_p.placeable_locations, _new[j]) { array_push(_p.placeable_locations, _new[j]); }
        }
        array_push(global.mp_chests_protos, _p);
    }
    show_debug_message("[MT] chests anywhere: " + string(array_length(global.mp_chests_protos)) + " chests, "
        + string(array_length(_new)) + " extra locations");
}

function mp_chests_tick() {
    mp_chests_patch();
    mp_ich_tick();
}

function mp_chests_cell_blocked(_g, _ni) {
    var _f = _g.node_flags[_ni] ?? 0;
    return _g.node_collideable[_ni]
        || has_flag(_f, TileFlag.NpcFarm) || has_flag(_f, TileFlag.DigSite)
        || has_flag(_f, TileFlag.DigSiteSpecial) || has_flag(_f, TileFlag.Unbreakable);
}

function mp_chests_near_door(_x, _y, _w, _h) {
    var _d = MP_CHESTS_DOOR_MARGIN;
    return collision_rectangle((_x - _d) * 8, (_y - _d) * 8, (_x + _w + _d) * 8, (_y + _h + _d) * 8,
        [obj_roomtransition, obj_door, obj_home_door, obj_pq_door, obj_tower_ladder_up, obj_tower_ladder_down]) != undefined;
}

// Footprint check. Vanilla location: the game's own rule (every chest has one rule for all cells). New location: collision, flags, doors.
function mp_chests_blocked(_c, _m) {
    var _g = _c.grid;
    var _p = _c.proto;
    var _old = array_contains(_m.locs, _g.location_id);
    var _flag = _m.rule[# 0, 0];
    var _r = furniture_size(furniture_calc_rot_to_rotation_matrix(furniture_rotation_amount(_c.rotation, _p), _p), _p);
    for (var i = 0; i < _r.x; i++) {
        for (var j = 0; j < _r.y; j++) {
            var _ni = _g.try_node_index_for_cell(_c.x + i, _c.y + j);
            if _ni == undefined { continue; }
            var _bad = _old ? !_g.tile_flag_satisfies_node(_ni, _flag) : mp_chests_cell_blocked(_g, _ni);
            if _bad { return true; }
        }
    }
    return !_old && mp_chests_near_door(_c.x, _c.y, _r.x, _r.y);
}

function mp_chests_refuse() {
    if current_time() - global.mp_chests_toast < MP_CHESTS_TOAST_MS { return; }
    global.mp_chests_toast = current_time();
    if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        create_notification(ANCHOR.wrap_for_local(mt_str("chest_blocked")));
    }
}

// furniture.place_guard: only a real false vetoes (an error or undefined lets the game go on).
// Not judged: other furniture, a chest on a table (stack_count), the partner's chest, a grid that is not the room (loading,
// snapshot) or still loading.
function mp_chests_guard(_c) {
    mp_grid_mark("place"); // a placement is about to happen: the grid scan looks every tick for a while (MpMutations.gml)
    mp_items_note_place(_c);
    var _m = _c.proto[$ "mp_chest"];
    if _m == undefined || global.mp_chests_apply { return true; }
    var _g = _c.grid;
    if _g != GRID || !_g.is_setup { return true; }
    // The prototypes stay patched (loading, the partner's chests); only a placement is judged by the host's current rule.
    if mt_role() != "off" && !mt_rule_chests_anywhere() && !array_contains(_m.locs, _g.location_id) {
        mp_chests_refuse();
        return false;
    }
    if _c.stack_count > 0 { return true; }
    if mp_chests_blocked(_c, _m) {
        mp_chests_refuse();
        return false;
    }
    return true;
}

// ---------------------------------------------------------------- chests in rooms the game does not save
// The grids of these rooms live in memory for the whole session (new_day_grid does not rebuild them) and are rebuilt empty on
// every load. So only a save/load loses their chests. The sidecar holds, per room, what the game itself would serialize for
// each chest: object, cell, rotation, full inventory (create_grid_object_serialization_data, same as the fspawn event).
//  - Saved: with every game save (mp_ich_data, live). The sidecar is never ahead of the game's save (a crash plus an older
//    save would otherwise hold a chest twice), so the role-change write (MpMenu.gml) repeats the last saved state.
//  - Restored: mp_ich_tick, once the room's grid is built, through the game's own load_objects (renderers, storage nodes).
//    A grid object that was already filled is remembered (mp_ich_into), a rebuilt one gets the records again; a cell that
//    already holds the chest is left alone, so nothing is doubled.
//  - Co-op: placing, removing and slot changes in these rooms already travel as fspawn / gone / cslot with the location
//    (MpMutations.gml). The host's records also go into the world snapshot (mp_ich_snapshot_*).

// One entry per chest in the room: the index of one of its cells.
function mp_ich_chest_cells(_g) {
    var _out = [];
    var _seen = {};
    var _wn = _g.dims.x * _g.dims.y;
    for (var _ni = 0; _ni < _wn; _ni++) {
        var _oid = _g.node_object_id[_ni];
        if _oid == undefined { continue; }
        var _p = NODE_PROTOTYPES[_oid];
        var _n = _g.node_parent[_ni];
        if _p == undefined || _p[$ "mp_chest"] == undefined || _n == undefined { continue; }
        var _key = string(_n.top_left_x) + ":" + string(_n.top_left_y);
        if _seen[$ _key] != undefined { continue; }
        _seen[$ _key] = true;
        array_push(_out, _ni);
    }
    return _out;
}

function mp_ich_collect(_g) {
    var _out = [];
    var _cells = mp_ich_chest_cells(_g);
    for (var _k = 0; _k < array_length(_cells); _k++) {
        try {
            var _invs = List();
            var _obj = create_grid_object_serialization_data(_g.node_parent[_cells[_k]], _invs);
            array_push(_out, { obj: _obj, invs: _invs.to_array() });
        } catch (_e) {
            show_debug_message("[MT] interior chest not captured: " + string(_e));
        }
    }
    return _out;
}

// Every room's records now: the room itself, or, while the sidecar's records are not in its grid yet, those records.
function mp_ich_records() {
    var _out = {};
    for (var _k = 0; _k < array_length(global.mp_ich_locs); _k++) {
        var _name = global.mp_ich_names[_k];
        var _g = GRIDS[global.mp_ich_locs[_k]];
        var _recs = global.mp_ich_pending[$ _name];
        if _recs == undefined || (_g != undefined && global.mp_ich_into[$ _name] == _g) {
            _recs = (_g == undefined) ? [] : mp_ich_collect(_g);
            var _keep = global.mp_ich_keep[$ _name] ?? [];
            for (var _j = 0; _j < array_length(_keep); _j++) { array_push(_recs, _keep[_j]); }
        }
        if array_length(_recs) > 0 { _out[$ _name] = _recs; }
    }
    // Rooms this build does not list (not eligible now, or a later build's): their records stay in the sidecar, not dropped.
    var _pn = struct_get_names(global.mp_ich_pending);
    for (var _p = 0; _p < array_length(_pn); _p++) {
        if _out[$ _pn[_p]] == undefined && array_get_index(global.mp_ich_names, _pn[_p]) < 0 { _out[$ _pn[_p]] = global.mp_ich_pending[$ _pn[_p]]; }
    }
    return _out;
}

function mp_ich_save_ident() {
    try { return instance_exists(Game) ? string(Game.unique_identifier) : undefined; } catch (_e) { return undefined; }
}

// A New Game starts without a load (no save.game_loaded): what the save played before left here must not follow into it, neither
// into the new rooms nor into the new save's sidecar. Game.gml:283 sets the identifier before load_game / new_game run.
function mp_ich_check_save() {
    var _id = mp_ich_save_ident();
    if _id == undefined || _id == global.mp_ich_ident { return; }
    if global.mp_ich_ident == undefined { global.mp_ich_ident = _id; return; } // nothing loaded yet: nothing to forget
    mp_ich_load(undefined);
}

// The sidecar's part. Live (a game save): take the rooms as they are. Not live: the state of the last save.
function mp_ich_data(_live) {
    mp_ich_check_save();
    if _live {
        var _locs = mp_ich_records();
        global.mp_ich_saved = (struct_names_count(_locs) > 0) ? { v: 1, locs: _locs } : undefined;
    }
    return global.mp_ich_saved;
}

// A save was loaded (sidecar data or undefined): forget the old state, queue the records for mp_ich_tick.
function mp_ich_load(_data) {
    global.mp_ich_ident   = mp_ich_save_ident();
    global.mp_ich_pending = {};
    global.mp_ich_into    = {};
    global.mp_ich_keep    = {};
    global.mp_ich_saved   = undefined;
    var _d = is_struct(_data) ? _data[$ "ichests"] : undefined;
    if !is_struct(_d) || !is_struct(_d[$ "locs"]) { return; }
    global.mp_ich_saved = _d;
    var _names = struct_get_names(_d.locs);
    for (var _k = 0; _k < array_length(_names); _k++) {
        var _recs = _d.locs[$ _names[_k]];
        if is_array(_recs) && array_length(_recs) > 0 { global.mp_ich_pending[$ _names[_k]] = _recs; }
    }
}

// Put one record into a grid. True when the chest stands there afterwards (also when it already did).
function mp_ich_put(_g, _rec) {
    try {
        var _o = is_struct(_rec) ? _rec[$ "obj"] : undefined;
        if !is_struct(_o) || !is_string(_o[$ "object_id"]) { return true; } // not a chest record; nothing to keep
        var _oid = try_string_to_object_id(_o.object_id);
        var _ni = _g.try_node_index_for_cell(_o.top_left_x, _o.top_left_y);
        if _oid == undefined || _ni == undefined { return false; }
        var _have = _g.node_object_id[_ni];
        if _have != undefined { return _have == _oid; }
        var _src = _rec[$ "invs"] ?? [];
        var _invs = [];
        for (var _i = 0; _i < array_length(_src); _i++) {
            var _inv = Inventory(array_length(_src[_i]));
            _inv.deserialize(_src[_i]);
            array_push(_invs, _inv);
        }
        global.mp_chests_apply = true; // the guard does not judge a chest that comes back
        _g.load_objects([_o], _invs);
        global.mp_chests_apply = false;
        return _g.node_object_id[_ni] == _oid;
    } catch (_e) {
        global.mp_chests_apply = false;
        show_debug_message("[MT] interior chest not restored: " + string(_e));
        return false;
    }
}

// Put a room's records into its grid; the ones that do not fit are kept for the next save.
function mp_ich_fill(_name, _g, _recs) {
    var _fail = [];
    for (var _j = 0; _j < array_length(_recs); _j++) {
        if !mp_ich_put(_g, _recs[_j]) { array_push(_fail, _recs[_j]); }
    }
    global.mp_ich_keep[$ _name] = _fail;
    global.mp_ich_into[$ _name] = _g; // the records stay pending: a grid rebuilt by a later load is a new object
}

// A grid that is not the room can be written at once. The room's own grid only after the room started (node_counter): before
// that Game.room_start builds all renderers, and a node written earlier would get none while the player stands there.
function mp_ich_ready(_g) {
    if _g.location_id != CURRENT_LOCATION_ID { return true; }
    return _g == GRID && _g.node_counter > 0;
}

function mp_ich_tick() {
    if !instance_exists(obj_ari) { return; }
    mp_ich_check_save();
    if struct_names_count(global.mp_ich_pending) == 0 { return; }
    if !global.mp_chests_patched || GRIDS == undefined || GRID == undefined { return; }
    for (var _k = 0; _k < array_length(global.mp_ich_locs); _k++) {
        var _name = global.mp_ich_names[_k];
        var _recs = global.mp_ich_pending[$ _name];
        var _g = GRIDS[global.mp_ich_locs[_k]];
        if _recs == undefined || _g == undefined || global.mp_ich_into[$ _name] == _g || !mp_ich_ready(_g) { continue; }
        try {
            if _g == GRID && mt_role() != "off" { mp_grid_flush(); } // Solo has no partner to diff for
            mp_ich_fill(_name, _g, _recs);
            if _g == GRID { mp_grid_rebase(); } // the partner's scan must not see them as new
        } catch (_e) { // a bad record must not throw every frame and cut the rest of the frame hook off
            global.mp_ich_into[$ _name] = _g;
            show_debug_message("[MT] interior chests of " + string(_name) + " not restored: " + string(_e));
        }
    }
}

// World snapshot (host builds, joiner applies). The joiner's rooms become the host's, like the saved locations do.
function mp_ich_snapshot_build(_snap) {
    try { _snap.ichests = mp_ich_records(); } catch (_e) { show_debug_message("[MT] snapshot ichests failed: " + string(_e)); }
}

function mp_ich_snapshot_apply(_snap) {
    var _locs = _snap[$ "ichests"];
    if !is_struct(_locs) { return; }
    for (var _k = 0; _k < array_length(global.mp_ich_locs); _k++) {
        var _name = global.mp_ich_names[_k];
        var _g = GRIDS[global.mp_ich_locs[_k]];
        if _g == undefined { continue; }
        try {
            var _cells = mp_ich_chest_cells(_g);
            for (var _j = 0; _j < array_length(_cells); _j++) {
                var _n = _g.node_parent[_cells[_j]];
                if _n != undefined && _n[$ "inventory"] != undefined { _n.inventory.drain(); } // erasing a full chest drops its items
                mp_erase_object_node(_g, _cells[_j]);
            }
            var _recs = _locs[$ _name];
            struct_remove(global.mp_ich_pending, _name); // the host's rooms replace what this save held
            mp_ich_fill(_name, _g, is_array(_recs) ? _recs : []);
        } catch (_e) { show_debug_message("[MT] snapshot ichests " + _name + " failed: " + string(_e)); }
    }
}

// Chest lock, like Stardew (user 12.12.2026: items vanished while both had one chest open). Slot edits travel as whole slots (cslot,
// MpMutations.gml), so two players filling one chest overwrote each other's slots. The open chest is already claimed with "cuse"
// (MpSorter.gml mt_sorter_claim_tick, global.mt_claims); the shipping bin is claimed too. A chest the partner claims does not open
// here, a hint comes instead. Both at once: the host keeps it, the joiner's menu closes. The claim ends with her "cuse" off (close,
// another room), and at once when she is gone or stale (mp_read_state leaves mp_partner undefined then).

// A player chest (mp_chests_is_chest), the shipping bin or the auto feeder (a storage node without interaction_chest): what the
// claim and the lock cover.
function mp_chest_lock_kind(_proto) {
    if is_struct(_proto) && _proto[$ "object_id"] == ObjectId.AutoFeeder { return true; }
    var _ic = is_struct(_proto) ? _proto[$ "interaction_chest"] : undefined;
    return _ic != undefined && (_ic[$ "shipping_bin"] == true || mp_chests_is_chest(_proto));
}

// The node behind an open Storage menu. Chests carry it (with_chest_node); the auto feeder's menu does not (Interact.gml spawns it with
// set_inventories only), so that one is found by its inventory, once per menu.
function mp_chest_lock_menu_node(_m) {
    var _n = _m[$ "node"];
    if _n != undefined || _m[$ "mt_feeder_seen"] == true { return _n ?? _m[$ "mt_feeder"]; }
    _m.mt_feeder_seen = true;
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _f = STORAGE_NODES.get(_i);
        if _f.object_id == ObjectId.AutoFeeder && _f.inventory == _m[$ "left"] { _m.mt_feeder = _f; return _f; }
    }
    return undefined;
}

// The partner is here and has _node open.
function mp_chest_lock_busy(_node) {
    return mt_role() != "off" && global.mp_partner != undefined && is_struct(_node) && mp_chest_lock_kind(_node[$ "prototype"]) && mt_sorter_node_busy(_node);
}

// Joiner: her chest edits do not reach the host (no world copy yet: mp_local_only sends nothing and the copy replaces the chests;
// or a sort chest whose answer was lost), so the chest stays shut until the copy is in (mp_day_on_world_applied clears the lost ones).
function mp_chest_lock_frozen(_node) {
    if mt_role() != "join" || !is_struct(_node) || !mp_chest_lock_kind(_node[$ "prototype"]) { return false; }
    return (mp_world_apply_pending() && !mp_world_part_inbound()) || mp_local_only() || !mp_partner_connected() || (mp_joiner_active() && global.mt_sortbox_stale[$ mt_sorter_node_key(_node)] == true);
}

// object.interact (MpDay.gml mp_bed_interact): true when the partner has this chest open (or the joiner's copy is missing); the game's menu then does not open.
function mp_chest_lock_refuse(_node) {
    if mp_chest_lock_busy(_node) { mt_sorter_chest_toast_busy(); return true; } // the sort chest's own hint (MpSorter.gml)
    if mp_chest_lock_frozen(_node) { mt_sorter_toast(mt_str("chest_frozen")); return true; }
    return false;
}

// The chest's own Throw key ("store item", "ship item", Furniture.gml) puts the held stack in without opening it, past object.interact. Behind the
// lock it stays in her hand: before her world copy the next one replaces the chest, and the stack with it. Bound to its interaction (as mp_mreq_callback).
function mp_chest_throw_callback() {
    if mp_chest_lock_refuse(self.__mt_node) { return; }
    var _orig = self.__mt_throw_original;
    _orig();
    if mt_role() != "off" { mp_grid_mark("throw"); } // no menu closes here: unmarked, the partner saw it up to 10 s later (lab 13, 24.12.2026)
}

function mp_chest_throw_install() {
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i), _r = _n[$ "renderer"];
        if _r == undefined || !instance_exists(_r) || _r[$ "interactions"] == undefined { continue; }
        for (var _j = 0; _j < _r.interactions.count(); _j++) {
            var _it = _r.interactions.get(_j);
            if (_it.local_key != "misc_local/store_item" && _it.local_key != "misc_local/ship_item") || _it[$ "__mt_throw_original"] != undefined { continue; }
            _it.__mt_node = _n;
            _it.__mt_throw_original = _it.callback;
            _it.callback = method(_it, mp_chest_throw_callback);
        }
    }
}

// Every frame (MpSorter.gml mt_sorter_tick). A stack she throws from further away falls into a chest it touches (obj_item.gml, five frames of
// kill_timer): behind the lock it comes back to her bag instead. Thrown while her world waits for a copy it is told to nobody: hers, so it
// outlives that copy on the ground (mp_world_keep_private).
function mp_chest_throw_tick() {
    with obj_item {
        if self.thrown_by_ari {
            if mt_role() == "join" && mp_local_only() && self[$ "mp_gid"] == undefined && CURRENT_LOCATION_ID != LocationId.Dungeon { self.items.mp_private = true; }
            if self.kill_timer > 0 && instance_exists(self.kill_target) && self.kill_target.object_index == obj_node_renderer {
                if mp_chest_lock_refuse(self.kill_target.node) {
                    self.thrown_by_ari = false; // no second try at the same chest when the bag is full
                    self.kill_target = obj_ari;
                } else if mt_role() != "off" { mp_grid_mark("throw"); } // it falls in within five frames, the scan stays hot longer
            }
        }
    }
}

// Every frame after the claims (MpSorter.gml mt_sorter_tick): we both opened it at once and we are the joiner, so our menu closes.
function mp_chest_lock_tick() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    // A chest menu that stayed open while the room was rebuilt (a day change, KERN-19 run 5): its close writes to the dead renderer
    // (StorageMenu.gml:4-8, "expired instance") and the game stops. Without one the game's own check skips that.
    var _dead = (_m != undefined) ? _m[$ "node"] : undefined;
    if _dead != undefined && _dead[$ "renderer"] != undefined && !instance_exists(_dead.renderer) { _dead.renderer = undefined; }
    if mt_role() != "join" { return; }
    if _m == undefined || _m[$ "close_requested"] == true { return; } // the close takes a few frames: one close, one hint
    var _n = mp_chest_lock_menu_node(_m);
    var _busy = mp_chest_lock_busy(_n);
    if !_busy && !mp_chest_lock_frozen(_n) { return; }
    _m.close();
    if _busy { mt_sorter_chest_toast_busy(); } else { mt_sorter_toast(mt_str("chest_frozen")); } // the sort chest's own hints (MpSorter.gml)
}

// Her chest lid (AP-44, user 14.12.2026: "the chest open animation does not work for others"). Her "cuse" event (MpSorter.gml) already says
// which chest she opens and closes; here it also plays the game's own lid: Interact.gml sets the opening sprite forwards and the open
// sound, StorageMenu.gml on_close backwards with the close sound. Display only: no claim, no slots. The refresh (on every few seconds)
// finds the lid open and does nothing; a rebuilt renderer (other room, back again) is opened again, without the sound. Her expired
// claim without an "off" (she crashed) leaves the lid open until the room is rebuilt (shortcut: no timer).
function mt_chest_anim_on_use(_ev) {
    if !is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) || !is_real(_ev[$ "loc"]) || (_ev[$ "on"] != true && _ev[$ "on"] != false) { return; }
    if !instance_exists(obj_ari) || GRID == undefined { return; }
    var _key = mt_sorter_key(_ev.loc, _ev[$ "di"], _ev.tx, _ev.ty);
    if _key != mt_sorter_key(CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _ev.tx, _ev.ty) { return; } // another room: nothing of it is drawn here
    var _mine = global.mt_claim_mine;
    if _mine != undefined && mt_sorter_node_key(_mine.n) == _key { return; } // we have it open ourselves (both at once): our lid stays ours
    var _ni = GRID.try_node_index_for_cell(_ev.tx, _ev.ty);
    var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    if !is_struct(_n) || _n.top_left_x != _ev.tx || _n.top_left_y != _ev.ty || !mp_chest_lock_kind(_n[$ "prototype"]) { return; }
    var _ic = _n.prototype[$ "interaction_chest"];
    var _r = _n[$ "renderer"];
    if _ic == undefined || _r == undefined || !instance_exists(_r) { return; }
    var _rt = __mt_runtime();
    var _open = _rt[$ "chest_anim"] ?? {};
    _rt.chest_anim = _open;
    if _ev.on {
        if _open[$ _key] == _r { return; }
        var _was = mt_sorter_busy(global.mt_claims, _key, current_time()); // claims are applied after this: a new claim is the real opening
        _open[$ _key] = _r;
        _r.sprite_index = _ic.opening_sprite;
        _r.image_speed = 1;
        _r.image_index = 0.0;
        if !_was { TANGO.play(_ic.open_sfx, _r.x, _r.y); }
    } else if _open[$ _key] == _r {
        _open[$ _key] = undefined;
        _r.sprite_index = _ic.opening_sprite;
        _r.image_index = sprite_get_number(_r.sprite_index) - 1;
        _r.image_speed = -1;
        TANGO.play(_ic.close_sfx, _r.x, _r.y);
    }
}
