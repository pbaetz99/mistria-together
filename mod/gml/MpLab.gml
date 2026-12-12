// Test-lab helpers, callable only through the MMAPI debug agent. The agent is off unless someone
// switches it on (console "mmapi agent on" or mod_data/mmapi/mmapi.json debug_enabled); players never do.
// Client: tools/mmapi.py. They drive the same game functions a key press reaches.

// Farm actions work on 16 px tiles (2x2 cells, even cell coordinates; Water.gml:36 asserts it).
function mp_lab_cell(_dx, _dy) {
    return Vec2((floor(obj_ari.x / 16) + _dx) * 2, (floor(obj_ari.y / 16) + _dy) * 2);
}

// Use the item in toolbar slot _slot (0-based) on the tile _dx,_dy (16 px tiles) away from the player.
function mp_lab_use(_slot, _dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    ARI.held_item_index = _slot;
    var _item = ARI.held_item();
    if _item == undefined { return "empty slot"; }
    // Same follow-up as the key path (AriFsm.gml:624-629); sowing reads remove_item_at.
    var _r = use_item(_item, mp_lab_cell(_dx, _dy));
    if _r == UseItemSuccess.Remove { ARI.inventory.slot(_slot).pop(); }
    if _r == UseItemSuccess.RemoveLater { obj_ari.fsm.blackboard.set("remove_item_at", _slot); }
    return string(_r);
}

// One tool hit on the tile _dx,_dy away, as the swing does (AriFsm.gml:2805) and the Mist helpers call it (Std.gml:585-595):
// _how "chop" (axe), "pick" (pickaxe) with the tool in toolbar slot _slot, "slash" (sword/grass). Returns the game's result and
// the node's hitpoints.
function mp_lab_hit(_how, _slot, _dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    ARI.held_item_index = _slot;
    var _it = ARI.held_item();
    if _it == undefined { return "empty slot"; }
    var _c = mp_lab_cell(_dx, _dy);
    var _d = new TangoDoppel();
    var _r = false;
    if _how == "chop" { _r = chop_node(GRID, _c.x, _c.y, _it.prototype, 0, _d); }
    if _how == "pick" { _r = pick_node(GRID, _c.x, _c.y, _it.prototype, 0, undefined, _d); }
    if _how == "slash" { _r = slash_node(GRID, _c.x, _c.y, obj_ari); }
    _d.resolve();
    var _ni = GRID.try_node_index_for_cell(_c.x, _c.y);
    var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    return { r: _r, hp: (_n == undefined) ? undefined : _n[$ "hitpoints"], cx: _c.x, cy: _c.y };
}

// Press interact on the object of the tile _dx,_dy away (harvest a crop, open a machine), as the key does (Interact.gml:90).
function mp_lab_interact(_dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    var _c = mp_lab_cell(_dx, _dy);
    var _ni = GRID.try_node_index_for_cell(_c.x, _c.y);
    if _ni == undefined || GRID.node_parent[_ni] == undefined { return "nothing"; }
    return interact(GRID.node_parent[_ni]);
}

// Grow the crop on the tile _dx,_dy away to its last stage (ripe), day count and sprite included; the crop watch sends it on.
function mp_lab_crop_ripe(_dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    var _c = mp_lab_cell(_dx, _dy);
    var _ni = GRID.try_node_index_for_cell(_c.x, _c.y);
    var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    if _n == undefined || object_id_to_object_category(_n.object_id) != ObjectCategory.Crop { return "no crop"; }
    var _last = _n.prototype.day_to_stage.count() - 1;
    _n.day_count = _last;
    _n.stage = _n.prototype.day_to_stage.get(_last);
    if _n[$ "renderer"] != undefined && instance_exists(_n.renderer) { _n.renderer.set_sprite(_n.prototype.sprites[_n.stage]); }
    return { stage: _n.stage, dc: _n.day_count };
}

// Use the first inventory slot holding item _name (e.g. "pick_axe_worn") like mp_lab_use.
function mp_lab_use_item(_name, _dx, _dy) {
    if !instance_exists(obj_ari) { return "no player"; }
    var _id = string_to_item_id(_name);
    for (var _i = 0; _i < ARI.inventory.size(); _i++) {
        var _it = ARI.inventory.slot(_i).item;
        if _it != undefined && _it.item_id == _id { return mp_lab_use(_i, _dx, _dy); }
    }
    return "not carried";
}

// What sits on a cell of a location: object, crop stage, watered.
function mp_lab_info(_loc, _cx, _cy) {
    var _g = GRIDS[_loc];
    if _g == undefined { return "no grid"; }
    var _ni = _g.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined { return "no node"; }
    var _oid = _g.node_object_id[_ni];
    var _node = _g.node_parent[_ni];
    return {
        object: _oid == undefined ? "none" : object_id_to_string(_oid),
        stage: _node == undefined ? undefined : _node[$ "stage"],
        hp: _node == undefined ? undefined : _node[$ "hitpoints"],
        tl: _node == undefined ? undefined : [_node[$ "top_left_x"], _node[$ "top_left_y"]],
        watered: _g.node_terrain_is_watered[_ni],
        ground: _g.node_terrain_ground_kind[_ni],
    };
}

// Berry/forage bushes of location _loc: _what "list" (cell, object id, day count, regrow days, first 12), "info" / "ripe" / "pick" at top-left cell
// _cx,_cy. "ripe" grows it like level_up_bush, "pick" is the interact key (can_interact, then interact) of the room we stand in.
function mp_lab_bush(_loc, _what, _cx, _cy) {
    var _g = GRIDS[_loc];
    if _g == undefined { return "no grid"; }
    if _what == "list" {
        var _out = [], _last = undefined;
        for (var _ni = 0; _ni < array_length(_g.node_parent) && array_length(_out) < 12; _ni++) {
            var _n = _g.node_parent[_ni];
            if _n == undefined || _n == _last || object_id_to_object_category(_n.object_id) != ObjectCategory.Bush { continue; }
            _last = _n;
            array_push(_out, { cx: _n.top_left_x, cy: _n.top_left_y, id: object_id_to_string(_n.object_id), dc: _n.day_count, rd: _n.prototype.regrow_days });
        }
        return _out;
    }
    var _i = _g.try_node_index_for_cell(_cx, _cy);
    var _b = (_i == undefined) ? undefined : _g.node_parent[_i];
    if _b == undefined || object_id_to_object_category(_b.object_id) != ObjectCategory.Bush { return "no bush"; }
    var _r = "";
    if _what == "ripe" { level_up_bush(_b); }
    if _what == "pick" { _r = can_interact(_b) ? string(interact(_b)) : "not ripe"; }
    return { dc: _b.day_count, rd: _b.prototype.regrow_days, r: _r, spr: (_b.renderer != undefined && instance_exists(_b.renderer)) ? string(_b.renderer.sprite_index) : "none" };
}

// Nearest tile within _r tiles the hoe accepts (the game's own can_hoe_node), as offset {dx, dy}.
function mp_lab_find_hoe(_r) {
    var _cx = floor(obj_ari.x / 16), _cy = floor(obj_ari.y / 16);
    for (var _d = 1; _d <= _r; _d++) {
        for (var _dy = -_d; _dy <= _d; _dy++) {
            for (var _dx = -_d; _dx <= _d; _dx++) {
                if abs(_dx) != _d && abs(_dy) != _d { continue; }
                var _ni = GRID.try_node_index_for_cell((_cx + _dx) * 2, (_cy + _dy) * 2);
                if _ni != undefined && can_hoe_node(GRID, _ni) { return { dx: _dx, dy: _dy }; }
            }
        }
    }
    return "none";
}

// Nearest object with an inventory (chest) within _r cells, as its cell.
function mp_lab_find_chest(_r) {
    var _cx = floor(obj_ari.x / 8), _cy = floor(obj_ari.y / 8);
    for (var _dy = -_r; _dy <= _r; _dy++) {
        for (var _dx = -_r; _dx <= _r; _dx++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            if _ni == undefined { continue; }
            var _n = GRID.node_parent[_ni];
            if _n != undefined && _n[$ "inventory"] != undefined { return { cx: _cx + _dx, cy: _cy + _dy }; }
        }
    }
    return "none";
}

// Nearest object whose id contains _sub within _r cells (8 px), as its cell and id.
function mp_lab_find_obj(_sub, _r) {
    var _cx = floor(obj_ari.x / 8), _cy = floor(obj_ari.y / 8), _best = "none", _bd = infinity;
    for (var _dy = -_r; _dy <= _r; _dy++) {
        for (var _dx = -_r; _dx <= _r; _dx++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            if _ni == undefined { continue; }
            var _o = GRID.node_object_id[_ni];
            if _o == undefined { continue; }
            var _nm = object_id_to_string(_o);
            if string_pos(_sub, _nm) == 0 || _dx * _dx + _dy * _dy >= _bd { continue; }
            _bd = _dx * _dx + _dy * _dy;
            _best = { cx: _cx + _dx, cy: _cy + _dy, id: _nm };
        }
    }
    return _best;
}

// Lab: stand just below the name plate of the nearest building (the plate opens the demolish menu), as its position.
function mp_lab_plate() {
    var _best = undefined, _bd = infinity;
    with obj_farm_plate {
        var _d = point_distance(x, y, obj_ari.x, obj_ari.y);
        if _d < _bd { _bd = _d; _best = { x: x, y: y }; }
    }
    if _best == undefined { return "no plate"; }
    obj_ari.x = _best.x;
    obj_ari.y = _best.y + 12;
    return [_best.x, _best.y];
}

// Stand just below cell _cx,_cy (lab shortcut for walking there); face up with a short key press.
function mp_lab_stand(_cx, _cy) {
    obj_ari.x = _cx * 8 + 4;
    obj_ari.y = (_cy + 2) * 8 + 4;
    return [obj_ari.x, obj_ari.y];
}

// Put _count of item _name into chest slot _slot ("" empties it), as a player moving items would.
function mp_lab_chest_set(_cx, _cy, _slot, _name, _count) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _sl = _n.inventory.slot(_slot);
    if _sl.count > 0 { _sl.remove(_sl.count); }
    if _name != "" { _sl.add(string_to_item_id(_name), _count); }
    return mp_lab_chest_get(_cx, _cy);
}

// Chest lock (MpChests.gml): move _n of _name between bag and chest slot _slot as a menu click does (_n > 0 into the chest,
// _n < 0 out of it); returns the chest's and the bag's count of _name.
function mp_lab_chest_move(_cx, _cy, _slot, _name, _n) {
    var _node = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _id = string_to_item_id(_name);
    var _sl = _node.inventory.slot(_slot);
    if _n > 0 { ARI.inventory.remove(_id, _n); _sl.add(_id, _n); }
    else if _n < 0 { var _k = min(-_n, _sl.count); _sl.remove(_k); ARI.give_item(_id, _k, false, false, false); }
    return { chest: _node.inventory.item_id_quantity(_id), bag: ARI.inventory.item_id_quantity(_id) };
}

// Chest lock: open the chest on cell _cx,_cy as the player's interaction does (Interact.gml reads the renderer's object_id, so the
// call runs on the renderer); "refused" when the game's menu did not open.
function mp_lab_chest_open(_cx, _cy) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    if _n == undefined || _n[$ "renderer"] == undefined || !instance_exists(_n.renderer) { return "no chest"; }
    with (_n.renderer) { interact(_n); }
    var _m = ANCHOR.get_menu(Menu.Storage);
    return (_m != undefined && _m[$ "node"] == _n) ? "open" : "refused";
}

// Chest lock state: the chest we claim, the partner's claims, the open Storage menu (closing or not).
function mp_lab_chest_lock() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    var _c = global.mt_claim_mine;
    return { mine: (_c == undefined) ? "" : mt_sorter_node_key(_c.n), claims: global.mt_claims, now: current_time(), partner: global[$ "mp_partner"] != undefined,
        menu: _m != undefined, closing: _m != undefined && _m[$ "close_requested"] == true };
}

function mp_lab_chest_get(_cx, _cy) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _out = [];
    for (var _i = 0; _i < _n.inventory.size(); _i++) {
        var _sl = _n.inventory.slot(_i);
        if _sl.item != undefined { array_push(_out, string(_i) + ":" + item_id_to_string(_sl.item.item_id) + "x" + string(_sl.count)); }
    }
    return _out;
}

// Chests of rooms the game does not save (MpChests.gml): per room the chests standing there now, records waiting for the
// room's grid, records kept after a failed restore, and what the sidecar holds as of the last save.
function mp_lab_ichests() {
    var _out = { rooms: {}, pending: struct_get_names(global.mp_ich_pending), keep: {}, saved: {} };
    for (var _k = 0; _k < array_length(global.mp_ich_locs); _k++) {
        var _name = global.mp_ich_names[_k];
        var _g = GRIDS[global.mp_ich_locs[_k]];
        var _n = (_g == undefined) ? 0 : array_length(mp_ich_chest_cells(_g));
        if _n > 0 { _out.rooms[$ _name] = _n; }
        var _kp = global.mp_ich_keep[$ _name];
        if _kp != undefined && array_length(_kp) > 0 { _out.keep[$ _name] = array_length(_kp); }
    }
    var _sv = global.mp_ich_saved;
    if _sv != undefined {
        var _ns = struct_get_names(_sv.locs);
        for (var _i = 0; _i < array_length(_ns); _i++) { _out.saved[$ _ns[_i]] = array_length(_sv.locs[$ _ns[_i]]); }
    }
    return _out;
}

// Add heart points to NPC _i (0 just reads them).
function mp_lab_hearts(_i, _add) {
    if _add > 0 { NPCS[_i].add_heart_points(_add); }
    return NPCS[_i].heart_points;
}

// How many of item _name the player carries.
function mp_lab_count(_name) {
    return ARI.inventory.item_id_quantity(string_to_item_id(_name));
}

// Items lying on the ground in the current room: "item_id x count" per stack.
function mp_lab_ground_all() {
    var _out = [];
    with obj_item {
        var _n = self.items.count();
        array_push(_out, (_n > 0 ? item_id_to_string(self.items.get(0).item_id) : "?") + "x" + string(_n));
    }
    return _out;
}

// What the take-over of the 4.x data (MpLegacy.gml) produced for the loaded save: role, adopted flag, which files exist, and the settings read.
function mp_lab_legacy() {
    var _rt = __mt_runtime();
    var _prefix = mmapi_modsave_prefix(exact_save_path(Game.unique_identifier, false));
    return "role=" + string(mt_role()) + " adopted=" + string(global.mp_world_adopted == true) + " prefix=" + _prefix
        + " cfg_new=" + string(file_exists(mmapi_mod_data_dir(MT_MOD) + "/" + MT_MOD + ".json"))
        + " side_new=" + string(file_exists(mmapi_modsave_file(MT_MOD, _prefix)))
        + " side_old=" + string(file_exists(mt_legacy_dir() + "/saves/" + _prefix + ".json"))
        + " bonds=" + string(mp_bond_save() != undefined)
        + " ip=" + string(_rt.host_ip) + " code=" + string(_rt[$ "join_code"] ?? "");
}

// Set the multiplayer role like the menu does (off/host/join).
// S17b, lab only: the host invites row _i of steam_friends.json (what a click in the Invite popup does).
function mp_lab_invite(_i) {
    mp_invite_open();
    mp_invite_pick(string(_i));
    return __mt_runtime()[$ "inv_wait"] ?? "no list";
}

// S17b, lab only: the guest says yes to the invitation shown now (what the Join button of the invitation popup does).
function mp_lab_accept() {
    var _f = try_read_json_file(mp_dir() + "/steam_invite.json", undefined, false);
    if (!is_struct(_f)) { return "no invitation"; }
    mp_invite_accept(_f.seq);
    return _f.seq;
}

function mp_lab_role(_r) {
    mt_set_role(_r);
    return mt_role();
}

// Guest save in a join session without the host's world copy (MpTitle.gml mt_guest_off_tick): the state of a copy that never came, so the
// 60 s wait and the popup run as in play. _copy, _seen: whether a world copy is in and the host was seen connected. Returns [role, copy_in, seen].
function mp_lab_guest(_copy, _seen) {
    var _rt = __mt_runtime();
    global.mp_copy_in = bool(_copy);
    _rt.guest_seen = bool(_seen);
    _rt.guest_wait = 0;
    _rt.guest_out = undefined;
    return [mt_role(), global.mp_copy_in, _rt.guest_seen];
}

// Forced load past the Load list (guest-save gate, MpTitle.gml): back to the title, which then loads the _i-th newest save through
// its enter_game (mp_lab_title_load). The MMAPI agent does not run on the title, so the result is in the mod log.
function mp_lab_load_nth(_i) {
    __mt_runtime().lab_load = _i;
    mt_title_exit();
    return "title, then save " + string(_i);
}

function mp_lab_title_load(_menu) {
    var _i = __mt_runtime().lab_load;
    __mt_runtime().lab_load = undefined;
    var _path = Setup.save_manager.get_saves_ordered()[_i];
    _menu.enter_game(LoadState.Load(Setup.save_manager.manifest.get(_path)));
    mmapi_log_info(MT_MOD, "lab: forced load of " + _path + ", load sequence " + (LOAD_SEQUENCE.is_active() ? "started" : "not started")
        + ", Load list " + string(Setup.load_menu_data.count()) + " of " + string(array_length(Setup.save_manager.get_saves_ordered())));
    mmapi_log_flush(MT_MOD);
}

// Player position as location id and cell, for mp_lab_info on the other side.
function mp_lab_where() {
    if !instance_exists(obj_ari) { return "no player"; }
    return { loc: CURRENT_LOCATION_ID, tx: floor(obj_ari.x / 16) * 2, ty: floor(obj_ari.y / 16) * 2, gold: ARI.gold, pause: PAUSE_STATUS, dyn: CURRENT_DYN_INDEX ?? -1, clock: (CALENDAR != undefined) ? clock_time_to_string(CLOCK.time) : "?", ut: (CALENDAR != undefined) ? CALENDAR.unified_time() : -1 };
}

// ---------------------------------------------------------------- story, letters, turn-in boxes

// Story state ("" skips a field): scene in history and as fact, quest stage ("none" or a number), completed,
// on the request board, spell learned, requirement alias passes.
function mp_lab_story(_scene, _quest, _spell, _req) {
    var _out = { gold: ARI.gold, renown: ARI.renown, mana_max: ARI.mana_max };
    if _scene != "" {
        _out.seen = MIST.scene_history.contains(_scene);
        _out.fact = T2R.read("cutscene_seen_" + _scene);
    }
    if _quest != "" {
        var _aq = QUEST_LOG.active.get(_quest);
        _out.stage = (_aq == undefined) ? "none" : _aq.current_stage;
        _out.done = QUEST_LOG.completed.contains(_quest);
        _out.board = REQUEST_BOARD != undefined && REQUEST_BOARD.find_lazy(_quest) != undefined;
    }
    if _spell != "" { _out.spell = ARI.spells_learned[string_to_spell(_spell)]; }
    if _req != "" { _out.req = requirements_pass(string_to_requirement(_req)); }
    return _out;
}

// Read letter _name like a tap in the journal inbox (InboxMenu.gml:153-166; the start happens on close, 69-72).
function mp_lab_read_letter(_name) {
    var _c = ARI.inbox.contents;
    for (var _i = 0; _i < _c.count(); _i++) {
        var _e = _c.get(_i);
        if _e.name != _name { continue; }
        if _e.read { return "already read"; }
        _e.read = true;
        var _l = LETTERS.get(_name);
        if _l.quest_to_progress != undefined {
            var _aq = QUEST_LOG.active.get(_l.quest_to_progress);
            if _aq != undefined { _aq.progress(); }
        }
        if _l.quest_to_start != undefined { QUEST_LOG.start(_l.quest_to_start); }
        return "read";
    }
    return "no such letter";
}

// Put _count of _name into the turn-in box of quest _quest's current stage ("" only reads it).
function mp_lab_box(_quest, _name, _count) {
    var _aq = QUEST_LOG.active.get(_quest);
    if _aq == undefined { return "quest not active"; }
    var _bs = mp_prog_stage_boxes(_aq, _aq.current_stage);
    if array_length(_bs) == 0 { return "no box at this stage"; }
    var _r = mp_prog_box_node(_bs[0]);
    if _r == undefined { return "box missing"; }
    if _name != "" { _r.node.inventory.add(string_to_item_id(_name), _count); }
    return mp_lab_inv(_r.node.inventory);
}

// Move _count of _name from the bag into the stage's turn-in box, or (negative) from the box into the bag, like dragging it in the
// box menu; what does not fit stays where it was. Returns the box, the bag count and what moved.
function mp_lab_box_put(_quest, _name, _count) {
    var _aq = QUEST_LOG.active.get(_quest);
    if _aq == undefined { return "quest not active"; }
    var _bs = mp_prog_stage_boxes(_aq, _aq.current_stage);
    if array_length(_bs) == 0 { return "no box at this stage"; }
    var _r = mp_prog_box_node(_bs[0]);
    if _r == undefined { return "box missing"; }
    var _id = string_to_item_id(_name), _moved = 0;
    if _count > 0 {
        var _n = min(_count, ARI.inventory.item_id_quantity(_id));
        var _rest = _r.node.inventory.add(_id, _n);
        _moved = _n - _rest;
        ARI.inventory.remove(_id, _moved);
    } else if _count < 0 {
        var _m = min(-_count, _r.node.inventory.item_id_quantity(_id));
        _r.node.inventory.remove(_id, _m);
        ARI.give_item(_id, _m);
        _moved = -_m;
    }
    return { moved: _moved, bag: ARI.inventory.item_id_quantity(_id), box: mp_lab_inv(_r.node.inventory) };
}

function mp_lab_inv(_inv) {
    var _out = [];
    for (var _i = 0; _i < _inv.size(); _i++) {
        var _sl = _inv.slot(_i);
        if _sl.item != undefined { array_push(_out, item_id_to_string(_sl.item.item_id) + "x" + string(_sl.count)); }
    }
    return _out;
}

// The player's bag as "slot:itemxcount" (slots the hotbar does not show included), for mp_lab_use on a slot past 9.
function mp_lab_bag() {
    var _out = [];
    for (var _i = 0; _i < ARI.inventory.size(); _i++) {
        var _sl = ARI.inventory.slot(_i);
        if _sl.item != undefined { array_push(_out, string(_i) + ":" + item_id_to_string(_sl.item.item_id) + "x" + string(_sl.count)); }
    }
    return _out;
}

// HU9: pick up the object on a cell as the pickaxe does (TestSuite.gml:553); a table drops what is on it.
function mp_lab_pick(_cx, _cy) {
    return pick_node(GRID, _cx, _cy, ITEM_PROTOTYPES[ItemId.PickAxeMistril], 0, undefined, new TangoDoppel());
}

// P4.3 / CA11: craft _item once as the crafting menu pays (CraftingMenu.gml:979): bag first, then the chests of every room.
// _stale true skips the check, as a menu that checked before the partner emptied the chest (craft-concurrent-chest-pay).
function mp_lab_craft(_item, _stale = false) {
    var _r = ITEM_PROTOTYPES[string_to_item_id(_item)].recipe;
    if _r == undefined { return "no recipe"; }
    if !_stale && !can_fulfill_costs(_r.components, _r.item_id, 1, _r.context()) { return "cannot pay"; }
    pay_component_costs(_r.components, _r.item_id, 1, _r.context());
    ARI.give_item(_r.item_id, 1, false, false, false);
    return "crafted";
}

// The end of a real crafting menu (CraftingMenu.gml:977): pays the recipe, then drains the results into the bag. No check at OK,
// as a menu that checked before the partner took the ingredient (craft-simultaneous-chest-pay-duplicates-items).
function mp_lab_craft_menu(_item) {
    var _id = string_to_item_id(_item);
    var _m = ANCHOR.get_menu(Menu.Crafting) ?? spawn_crafting_menu(COOKING_UI_DATA, undefined, undefined, ObjectId.AdeptKitchen);
    mp_cook_hook_tick(); // a real menu gets the cooking hook one frame after it opens (MpBoot.gml)
    _m.item = new LiveItem(_id);
    _m.item_lists.clear();
    _m.item_lists.push(List(new LiveItem(_id)));
    _m.run_post_sequence();
    _m.close();
    return "menu crafted";
}

// A chest in any saved location (mp_lab_chest_get reads only the room the player is in).
function mp_lab_chest_at(_loc, _cx, _cy) {
    var _g = GRIDS[_loc];
    var _ni = _g.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined || _g.node_parent[_ni] == undefined || _g.node_parent[_ni][$ "inventory"] == undefined { return "no chest"; }
    return mp_lab_inv(_g.node_parent[_ni].inventory);
}

// B15: one more interior in DYNAMIC_GRIDS than the partner holds (the last grid again), so the next bspawn index differs.
function mp_lab_dyn_pad() {
    if DYNAMIC_GRIDS.count() == 0 { return "no interiors"; }
    DYNAMIC_GRIDS.push(DYNAMIC_GRIDS.get(DYNAMIC_GRIDS.count() - 1));
    return DYNAMIC_GRIDS.count();
}

// ---------------------------------------------------------------- museum, seals, scenes

function mp_lab_museum(_name) {
    var _id = string_to_item_id(_name);
    return {
        donated: MUSEUM_PROGRESS[_id] == true,
        carried: ARI.inventory.item_id_quantity(_id),
        renown: ARI.renown,
        pending: ARI.pending_renown_entries.count(),
    };
}

// Open the museum donation menu (or reuse the open one) and move one _name into its basket, like a click.
function mp_lab_museum_basket(_name) {
    var _id = string_to_item_id(_name);
    var _m = ANCHOR.get_menu(Menu.Storage);
    if _m == undefined { _m = spawn_museum_donation_menu(); }
    if _m.left.room_for_item(_id) < 1 { return "basket refuses"; }
    if ARI.inventory.item_id_quantity(_id) < 1 { return "not carried"; }
    ARI.inventory.remove(_id, 1);
    _m.left.add(_id, 1);
    return _m.left.item_id_quantity(_id);
}

// The request board menu without walking to the board: "open", "list" (the board's quests), "pick <quest>" (its details on the right, like a click on its row).
function mp_lab_board(_what, _quest = "") {
    var _m = ANCHOR.get_menu(Menu.QuestLog);
    if _what == "open" { if _m == undefined { spawn_request_board_menu(); } return "open"; }
    if _what == "list" { return REQUEST_BOARD.to_array(); }
    if _m == undefined { return "no menu"; }
    if _what == "pick" { REQUEST_BOARD_READ_ENTRIES.insert(_quest); _m.setup_right_page(_quest); return _m.active_quest; }
    return "unknown";
}

// Press Donate on the open museum menu: the steps of its tap callback (MuseumDonationMenu.gml:32-47).
function mp_lab_museum_donate() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    if _m == undefined { return "no menu"; }
    var _results = _m.left.drain().map(function(_it) { return donate_item_to_museum(_it.item_id); });
    handle_donation_ui_for_results(_results);
    refresh_achievements([Requirement.CompletedMuseum, Requirement.CompletedMuseumSet, Requirement.CompletedMuseumSetWithin]);
    T2R.write("completed_museum", requirements_pass(ACHIEVEMENTS[Achievement.CelebratedCurator]));
    _m.close();
    var _types = [];
    for (var _i = 0; _i < _results.count(); _i++) { array_push(_types, _results.get(_i).type); }
    return _types;
}

// Fish trap (obj_fish_trap.gml): _rarity "common"/"uncommon"/"rare" baits it now, "clear" empties it, "" only reads.
function mp_lab_ftrap(_rarity = "") {
    if _rarity == "clear" { FISH_TRAP_RARITY = undefined; FISH_TRAP_TIMESTAMP = undefined; }
    else if _rarity != "" { FISH_TRAP_RARITY = _rarity; FISH_TRAP_TIMESTAMP = CALENDAR.time; }
    return { r: FISH_TRAP_RARITY, t: FISH_TRAP_TIMESTAMP };
}

// Seal offering storage _seal ("water", "earth", ...): add _count of _name as an offer does (obj_seal_tablet.gml:79); 0 reads.
function mp_lab_seal(_seal, _name, _count) {
    var _inv = SEAL_INVENTORIES[string_to_seal(_seal)];
    if _count > 0 { _inv.add(string_to_item_id(_name), _count); }
    return mp_lab_inv(_inv);
}

// Offer at the seal tablet in this room as the Offer button does (obj_seal_tablet.gml:79): the box is empty, the seal storage
// (mp_lab_seal) already holds what the recipe asks for, so the game requests the seal scene and names its quest.
function mp_lab_seal_offer(_seal) {
    var _sid = string_to_seal(_seal);
    with obj_seal_tablet {
        if self.seal_id == _sid { self.complete_donation({ close: function() {} }); return "offered"; }
    }
    return "no tablet here";
}

// Played-scene record, its fact (Mist.gml:1219-1222) and the post-seal personal rewards.
function mp_lab_scene(_name) {
    return {
        history: MIST.scene_history.contains(_name),
        fact: T2R.read("cutscene_seen_" + _name),
        rain: ARI.spells_learned[string_to_spell("summon_rain")],
        mana_max: ARI.mana_max,
    };
}

// Lab: forget that a scene was played (the lab saves have seen most of them), so it can run again as a first time.
// The fact goes too (Mist.gml:1222): left at 1, the scene's end writes no change and the other player never adopts it.
function mp_lab_unsee(_sc) {
    MIST.scene_history.remove(_sc);
    T2R.write("cutscene_seen_" + _sc, undefined);
    return MIST.scene_history.contains(_sc);
}

// Scenes together (MpIntro.gml): running scene, own line counter and line id, last choice, textbox state,
// held scene, pending remote start, joiner hold, gate installed, quest-area hold (qh: scene held, qloc: the held
// target's location now, -7777 while held).
function mp_lab_intro() {
    var _st = global.mp_scene;
    var _drv = mp_scene_driver();
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    return {
        sc: _st.sc, n: _st.n, line: _st.line,
        p: (_drv != undefined) ? _drv.prompt_index_selected : undefined,
        tb: (_tb != undefined) ? _tb.state : undefined,
        wait: _st.wait, go: (_st.go != undefined) ? _st.go.sc : undefined, hold: mp_scene_holding(),
        gate: MIST != undefined && MIST[$ "__mp_request_scene"] != undefined,
        qh: array_length(global.mp_qhold_box.hs) > 0 ? global.mp_qhold_box.hs[0].sc : undefined,
        qloc: array_length(global.mp_qhold_box.hs) > 0 ? global.mp_qhold_box.hs[0].t.cutscene_location : undefined,
        qn: array_length(global.mp_qhold_box.hs),
        due: mp_scene_due_list(),
        sw: mp_scene_tp_waiting(),
        solo: _st.solo, solo_pop: global.mp_scene_solo.p != undefined, rule: mp_scene_rule(),
    };
}

// The host's rule "scene_solo" (MpSceneTp.gml): "on" or "off" sets it (host only, like the row in the Co-op tab), anything else reads what holds here.
function mp_lab_scene_rule(_v = "") {
    if _v == "on" { mt_rule_set("scene_solo", true); } else if _v == "off" { mt_rule_set("scene_solo", false); }
    return mp_scene_rule();
}

// A value for the answer of a lab call: texts over 40 characters become their length (a hostile block must not fill the answer).
function mp_lab_brief(_v) {
    if is_string(_v) { return (string_length(_v) > 40) ? "<len " + string(string_length(_v)) + ">" : _v; }
    if !is_struct(_v) { return _v; }
    var _k = struct_get_names(_v);
    var _o = {};
    for (var _i = 0; _i < array_length(_k); _i++) { _o[$ _k[_i]] = mp_lab_brief(_v[$ _k[_i]]); }
    return _o;
}

// Lobby block and host rules (S51, MpLobbyRun.gml): the rules that hold here (mt_rule), the host's own (his config), the joiner's copy
// of the host's, the automaton, the block we send and the raw and read block of the partner.
function mp_lab_lobby() {
    var _rt = __mt_runtime();
    var _p  = global[$ "mp_partner"];
    var _lb = is_struct(_p) ? _p[$ "lb"] : undefined;
    return {
        role: mt_role(),
        rule: { npc: mt_rule("npc"), scene_solo: mt_rule("scene_solo"), join: mt_rule("join") },
        own: _rt[$ "rules"], copy: global[$ "mp_rules"],
        run: mt_lobby_run(), block: mp_lab_brief(mt_lobby_run_block()), sig: mt_lobby_run_sig(),
        partner_lb: mp_lab_brief(_lb), partner_read: mp_lab_brief(mt_lobby_read(_lb, mt_role() == "join")),
        npc_enabled: mt_npc_sync_enabled(), scene_rule: mp_scene_rule(),
        noblock: global[$ "mp_lab_noblock"], fake: global[$ "mp_lab_lb_fake"] != undefined,
        title: global[$ "mp_lobby_title"], title_peer: mp_lab_brief(global[$ "mp_title_peer"]), nofilter: global[$ "mp_lab_nofilter"],
        has_partner: _p != undefined, partner_title: mt_lobby_is_title(_p),
        gates: { connected: mp_partner_connected(), day_end: mp_partner_lets_day_end(), bed: mp_partner_lets_bed_go(), ghosts: instance_number(obj_mp_ghost),
                 bed_wait: global[$ "mp_bed_wait"] != undefined, sleep_locked: global[$ "mp_sleep_locked"] },
        errs: mp_progress_state().errs,
    };
}

// S52 chat (MpChat.gml). send <text>: as the text box does (all checks); raw <text>: straight into the event list, no check (a partner
// build that does not check); long <n>: raw, n characters; ctl: raw, with control and bidi characters; flood <n>: n raw at once;
// fill <n>: n lines straight into the host's history (rotation); read <marker>: counts and where the marker is, no text.
function mp_lab_chat(_what, _a = "") {
    var _st = mt_chat_state();
    if (_what == "send")  { mt_chat_send(_a); }
    if (_what == "raw")   { mp_emit_event({ k: "chat", x: _a }); }
    if (_what == "long")  { var _l = ""; repeat (real(_a)) { _l += "x"; } mp_emit_event({ k: "chat", x: _l }); }
    if (_what == "ctl")   { mp_emit_event({ k: "chat", x: json_parse("\"a\\n\\u001b[31mred\\u202eb\"") }); } // newline, ESC, right-to-left override
    if (_what == "flood") { repeat (real(_a)) { mp_emit_event({ k: "chat", x: "flood" }); } }
    if (_what == "probe") { // what the toast's text lookup makes of each character class (local_get, InfoToastsMenu.gml)
        var _pr = ["plain", "a[b]c", "a]b", "a{}b", "a{x}b", "a%sb", "a#b", "a<c=red>b", "a\\b", "a/b", "misc_local/ok", "a@b", "a|b", "a`b", "a~b", "a&b", "a$b", "a^b", "a*b", "a_b", "a=b", "a:b", "a;b", "a'b", "a\"b", "a?b!", "<3", "<b>x", "<c=red>x", "a < b", "x>y"];
        var _po = [];
        for (var _p = 0; _p < array_length(_pr); _p++) { array_push(_po, _pr[_p] + " => " + string(local_get(ANCHOR.wrap_for_local(_pr[_p])))); }
        return _po;
    }
    if (_what == "glyphs") { // allowed characters (mt_chat_char_ok) without a glyph in the toast font, as code points
        draw_set_font(ANCHOR.get_text_font()); var _miss = []; var _ok = 0; var _hx = "0123456789abcdef"; // width 0 = no glyph
        for (var _c = 32; _c <= 8400; _c++) {
            if (!mt_chat_char_ok(_c)) { continue; }
            _ok++;
            var _u = ""; var _v = _c; repeat (4) { _u = string_char_at(_hx, (_v mod 16) + 1) + _u; _v = _v div 16; }
            if (string_width(json_parse("\"\\u" + _u + "\"")) <= 0) { array_push(_miss, _c); }
        }
        return { allowed: _ok, missing: _miss };
    }
    if (_what == "wrap") { // how the toast breaks a test text (InfoToastsMenu.gml: reflow to the text width, box at most 180)
        var _tw = 180 - (9 + sprite_get_width(spr_ui_hud_quest_toast_icon)) - 10;
        var _lines = string_split(ANCHOR.reflow(local_get(ANCHOR.wrap_for_local(_a)), _tw, ANCHOR.get_text_font()), "\n");
        draw_set_font(ANCHOR.get_text_font()); var _mw = 0;
        for (var _q = 0; _q < array_length(_lines); _q++) { _mw = max(_mw, string_width(_lines[_q])); }
        return { text_w: _tw, lines: array_length(_lines), max_line_w: _mw };
    }
    if (_what == "close") { var _pp = ANCHOR.get_menu(Menu.Popup); if (_pp != undefined) { _pp.close(); } } // as the gamepad's back button (MenuBack) closes the box
    if (_what == "fill")  { for (var _i = 0; _i < real(_a); _i++) { mt_chat_hist_append({ t: _i, n: "Lab", x: "fill " + string(_i) }); } }
    // read <marker>: whether the marker is in the session lines or the history files, never the text (the debug agent logs every result)
    var _mk = (_what == "read") ? string(_a) : ""; // other actions pass numbers
    var _hs = 0; var _keys = [];
    for (var _j = 0; _j < array_length(_st.sess); _j++) {
        var _e = _st.sess[_j];
        if (_mk != "" && string_pos(_mk, _e.x) > 0) { _hs++; array_push(_keys, string_copy(_e.k, 1, 6)); } // c: and 4 hex, as a log may hold (PLAN-HOSTSAVE 3)
    }
    var _id = mt_chat_ident(string(mp_ich_save_ident() ?? ""));
    var _f0 = (_id == "") ? undefined : try_read_json_file(mt_chat_file(_id, 0), undefined, false);
    var _f1 = (_id == "") ? undefined : try_read_json_file(mt_chat_file(_id, 1), undefined, false);
    var _hf = 0; var _fk = false;
    if (is_struct(_f0)) { for (var _m = 0; _m < array_length(_f0.lines); _m++) { var _fl = _f0.lines[_m]; if (_mk != "" && string_pos(_mk, _fl.x) > 0) { _hf++; } if (struct_exists(_fl, "k")) { _fk = true; } } }
    return { why_not: mt_chat_why_not(), rule: mt_rule("chat"), hit_sess: _hs, keys: _keys, sess_n: array_length(_st.sess), drop: _st.drop, waiting: array_length(_st.show),
        file: (_id != ""), f0: is_struct(_f0) ? array_length(_f0.lines) : -1, f1: is_struct(_f1) ? array_length(_f1.lines) : -1, hit_file: _hf, file_has_key: _fk,
        f0_last_n: (is_struct(_f0) && array_length(_f0.lines) > 0) ? _f0.lines[array_length(_f0.lines) - 1].n : undefined,
        f0_last_w: (is_struct(_f0) && array_length(_f0.lines) > 0) ? _f0.lines[array_length(_f0.lines) - 1][$ "w"] : undefined };
}

// What the lab does to the lobby block: rule <key> <value> (host: like the row), noblock <true|state|false> (behave like an older build
// that sends no block, true: and no rules in the world copy, state: only the state has none), fake <json> (send this struct as the block, "@big" in a value = 8192 characters; empty text ends it), clear.
function mp_lab_lobby_do(_what, _a = "", _b = "") {
    if _what == "rule" { return mt_rule_set(string(_a), (_b == true || string(_b) == "true") ? true : ((_b == false || string(_b) == "false") ? false : string(_b))); }
    if _what == "noblock" { global.mp_lab_noblock = (string(_a) == "state") ? "state" : (_a == true || string(_a) == "true"); return global.mp_lab_noblock; }
    if _what == "clear" { global.mp_lab_noblock = false; global.mp_lab_lb_fake = undefined; global.mp_lab_nofilter = false; return true; }
    // B2, the channel on the title without a picture: title <host|join|off> opens or closes the lobby of the title (the title tick writes
    // and reads), nofilter <bool> = the reader of the session counts a title state as a partner (a build from before B2).
    if _what == "title" { if string(_a) == "off" { mt_lobby_title_close(); return "closed"; } return mt_lobby_title_open(string(_a)); }
    if _what == "nofilter" { global.mp_lab_nofilter = (_a == true || string(_a) == "true"); return global.mp_lab_nofilter; }
    if _what == "fake" {
        if string(_a) == "" { global.mp_lab_lb_fake = undefined; return "cleared"; }
        var _f = json_parse(string(_a));
        var _k = is_struct(_f) ? struct_get_names(_f) : [];
        var _big = "x";
        repeat (13) { _big += _big; } // 8192 characters, enough to test a long value
        for (var _i = 0; _i < array_length(_k); _i++) { if _f[$ _k[_i]] == "@big" { _f[$ _k[_i]] = _big; } }
        global.mp_lab_lb_fake = _f;
        return "fake set";
    }
    return "unknown";
}

// B2, lab only: MMAPI's debug agent steps inside the game, so on the title there is none. The lab drives the lobby of the title through a file
// in the mod folder, polled once a second by the title tick (mt_lobby_tick): lab_title.json {"op": <what mp_lab_lobby_do takes, or "dump" or "role">,
// "a": .., "b": ..}, answered in lab_title_out.json (result, the title automaton, the other player's title state, the role).
function mp_lab_title_poll() {
    var _rt   = __mt_runtime();
    if (_rt[$ "lab"] != true) { return; } // the same gate as the debug agent (MpMenu.gml): a player's game never reads this file
    var _now  = current_time();
    var _last = _rt[$ "lt_at"] ?? -1000;
    if (_now - _last < 1000 && _now >= _last) { return; }
    _rt.lt_at = _now;
    var _f = mp_dir() + "/lab_title.json";
    if (!file_exists(_f)) { return; }
    var _txt = read_text_file(_f);
    file_delete(_f); // before the parse: a broken file must not throw again every second
    var _c = json_parse(_txt);
    var _op  = string(_c[$ "op"]);
    var _res = (_op == "dump") ? "dump" : ((_op == "role") ? mp_lab_role(string(_c[$ "a"])) : ((_op == "accept") ? mp_lab_accept() : mp_lab_lobby_do(_op, _c[$ "a"] ?? "", _c[$ "b"] ?? "")));
    save_text_file(mp_dir() + "/lab_title_out.json", json_stringify({ op: _op, result: _res, role: mt_role(), title: global[$ "mp_lobby_title"],
        peer: mp_lab_brief(global[$ "mp_title_peer"]), nofilter: global[$ "mp_lab_nofilter"], noblock: global[$ "mp_lab_noblock"] }));
}

// Location the current task of quest _q points its first cutscene target at (-7777 while held, MpIntro.gml).
function mp_lab_qtarget(_q) {
    var _aq = QUEST_LOG.active.get(_q);
    if _aq == undefined || _aq.current_stage >= _aq.quest.tasks.count() { return "none"; }
    var _qt = _aq.quest.tasks.get(_aq.current_stage).query_targets;
    for (var _j = 0; _j < _qt.count(); _j++) {
        if _qt.get(_j).type == QuestQueryType.Cutscene { return { sc: _qt.get(_j).cutscene, loc: _qt.get(_j).cutscene_location }; }
    }
    return "no target";
}

// Partner ghost as drawn here: visible, position, side offset in a shared scene; and the local player.
function mp_lab_ghost() {
    var _out = { cs: mp_scene_id(), ari: instance_exists(obj_ari) ? [obj_ari.x, obj_ari.y] : undefined, ghosts: [] };
    with obj_mp_ghost { array_push(_out.ghosts, { visible: self.visible, x: self.x, y: self.y, pair: self.mp_pair, off: self.mp_pair_off, hit: mp_pair_actor_at(self.x, self.y), solid: mp_pair_solid_at(self.x, self.y),
        def_blocked: (self.mp_pair != undefined && instance_exists(obj_ari)) ? (mp_pair_actor_at(obj_ari.x + self.mp_pair, obj_ari.y) || mp_pair_solid_at(obj_ari.x + self.mp_pair, obj_ari.y)) : undefined }); }  // def_blocked: what the old fixed spot would hit
    return _out;
}

// Presence state: debounced connection, toasts owed, name tag (shown or not, its text), pending leave.
function mp_lab_presence() {
    var _rt = __mt_runtime();
    var _s = _rt[$ "pres"];
    var _t = _rt[$ "tag"];
    return {
        role: mt_role(), cur: _s == undefined ? undefined : _s.cur, lost: _s == undefined ? undefined : _s.lost,
        bye: _s == undefined ? undefined : _s.bye, closed: _s == undefined ? undefined : _s.closed,
        queued: _s == undefined ? 0 : array_length(_s.queue), name: _s == undefined ? undefined : _s.name,
        tp: { shown: global.mp_scene_tp.shown, open: global.mp_scene_tp.p != undefined, quiet_in_s: (get_timer() - global.mp_scene_tp.quiet_until) / -1000000 },
        tag: _t == undefined ? undefined : { on: _t.on, name: _t.name }, quit_at: _rt[$ "quit_at"], fc: _rt.fc,
    };
}

// A trigger for scene _sc on the player's spot, like Mist.spawn_trigger (Mist.gml:307-318): asks for the scene
// through the gate as soon as it overlaps the player.
function mp_lab_trigger(_sc) {
    if !instance_exists(obj_ari) { return "no player"; }
    if CUTSCENES.get(_sc) == undefined { return "no scene"; }
    var _t = instance_create_depth(obj_ari.x - 8, obj_ari.y - 8, 0, obj_cutscene_trigger);
    _t.image_xscale = 16;
    _t.image_yscale = 16;
    _t.cutscene = _sc;
    return "armed";
}

// Names of the scenes that contain _sub (a lab needs the id of a date or festival scene).
function mp_lab_scene_names(_sub) {
    var _out = [];
    var _ks = CUTSCENES.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) { if string_pos(_sub, _ks[_i]) > 0 { array_push(_out, _ks[_i]); } }
    return _out;
}

// What the scene gate says for _sc right now ("" = starts as usual, "go", "wait", "seen"), without asking for it.
function mp_lab_gate(_sc) {
    if CUTSCENES.get(_sc) == undefined { return "no scene"; }
    return { gate: mp_scene_gate(_sc), played: mp_scene_played(_sc), partner: mp_scene_partner() != undefined };
}

// Ask for scene _sc the way a talk or a seal does (request_scene, no trigger, no quest area), or with _direct the
// way a key door does (run_scene). In a session without the partner in the room it becomes a due scene.
function mp_lab_due(_sc, _direct = false) {
    if !instance_exists(obj_ari) || CUTSCENES.get(_sc) == undefined { return "no player or no scene"; }
    if _direct == true || _direct == "direct" { MIST.run_scene(_sc); } else { MIST.request_scene(_sc); }
    return { running: mp_scene_id(), due: mp_scene_due_list() };
}

// Forget all due scenes (between two tests).
function mp_lab_due_clear() {
    global.mp_due_box = { l: [], fresh: undefined, told: "", f: 0, saved: undefined };
    return "cleared";
}

// Counted requirements of quest _q's running stage: key, own counter, needed, left; _add raises the own counter of
// the first monster or sold-item row by that much (a kill or a sale without the fight or the night).
function mp_lab_qc(_q, _add = 0) {
    var _aq = QUEST_LOG.active.get(_q);
    if _aq == undefined { return "not active"; }
    var _rows = mp_prog_qc_rows(_aq);
    var _out = { stage: _aq.current_stage, rows: [] };
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _r = _rows[_i];
        if is_real(_add) && _add > 0 && _r.kind != "tag" {
            if _r.kind == "mon" { ARI.monsters_killed[_r.id] += _add; } else { ARI.items_sold[_r.id] += _add; }
            _r.cur += _add;
            _add = 0;
        }
        var _need = _aq.blackboard.get(_r.key);
        array_push(_out.rows, { key: _r.key, kind: _r.kind, cur: _r.cur, needed: _need, left: (_need == undefined) ? undefined : max(0, _need - _r.cur), n: _r.n });
    }
    return _out;
}

// Lab: feed a p_qc event (a joiner's delta d, or the host's left) straight into the apply path, as if the partner had sent it.
// _st/_d/_left of -999999 are left out of the event; _q "" leaves out the quest key (trust-boundary cases).
function mp_lab_qc_ev(_q, _st, _key, _d, _left) {
    var _ev = { k: "p_qc", key: _key };
    if (_q != "") { _ev.q = _q; }
    if (_st != -999999) { _ev.st = _st; }
    if (_d != -999999) { _ev.d = _d; }
    if (_left != -999999) { _ev.left = _left; }
    return mp_progress_apply_event(_ev);
}

// Turn in the running stage of quest _q like the game does on a talk or a board tap: only when its requirements
// are met, then progress() and its output (rewards, next stage or completion).
function mp_lab_qturnin(_q) {
    var _aq = QUEST_LOG.active.get(_q);
    if _aq == undefined { return "not active"; }
    var _task = _aq.quest.tasks.get(_aq.current_stage);
    if !fulfills_all_requirements(_task.requirements, _aq.blackboard, QUEST_LOG.blackboard) { return "requirements not met"; }
    _aq.handle_progress_output(_aq.progress());
    return { stage: QUEST_LOG.active.contains_key(_q) ? _aq.current_stage : "done", gold: ARI.gold };
}

// S25: the quest popup keeps the quest object it was opened with (QuestLogMenu.gml:679). qopen takes that object, qclick
// presses the turn-in button on it later, after a partner event came in, exactly like the talk-await does (progress, then
// handle_progress_output). qstat: where the quest stands and the purse.
function mp_lab_qstat(_q) {
    var _aq = QUEST_LOG.active.get(_q);
    return { active: _aq != undefined, stage: (_aq == undefined) ? undefined : _aq.current_stage, done: QUEST_LOG.completed.contains(_q), gold: ARI.gold, cc: ARI.crown_cooldown };
}

// S26: accept quest _q like the board's accept button does (QuestLogMenu.gml:384-390): start it, and a crown request sets the
// crown cooldown to 7. The console's "quest start" skips that line. _cc >= 0 first sets the cooldown (-1 leaves it).
function mp_lab_qtake(_q, _cc = -1) {
    if (_cc >= 0) { ARI.crown_cooldown = _cc; }
    QUEST_LOG.start(_q);
    if (QUESTS.get(_q).category == QuestCategory.Crown) { ARI.crown_cooldown = 7; }
    return mp_lab_qstat(_q);
}

// S26: read the crown cooldown; _v >= 0 sets it first (a case starts from a known value).
function mp_lab_cc(_v = -1) {
    if (_v >= 0) { ARI.crown_cooldown = _v; }
    return ARI.crown_cooldown;
}

function mp_lab_qopen(_q) {
    var _aq = QUEST_LOG.active.get(_q);
    if _aq == undefined { return "not active"; }
    global.mp_lab_qheld = _aq;
    return mp_lab_qstat(_q);
}

function mp_lab_qclick() {
    var _aq = global[$ "mp_lab_qheld"];
    if _aq == undefined { return "nothing held"; }
    global.mp_lab_qheld = undefined;
    _aq.handle_progress_output(_aq.progress());
    return mp_lab_qstat(_aq.quest_name);
}

// Lab only: take quest _q out of the book (running and finished) and set its two facts to 0, so a case starts from "never played".
function mp_lab_qreset(_q) {
    if (QUEST_LOG.active.contains_key(_q)) { QUEST_LOG.active.remove(_q); }
    var _ks = QUEST_LOG.completed.keys(), _keep = [];
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_ks[_i] != _q) { array_push(_keep, { q: _ks[_i], ts: QUEST_LOG.completion_timestamps.get(_ks[_i]) }); }
    }
    QUEST_LOG.completed.clear();
    QUEST_LOG.completion_timestamps.clear();
    for (var _j = 0; _j < array_length(_keep); _j++) {
        QUEST_LOG.completed.insert(_keep[_j].q);
        QUEST_LOG.completion_timestamps.insert(_keep[_j].q, _keep[_j].ts);
    }
    t2_write_world_fact("quest_" + _q + "_in_progress", 0);
    t2_write_world_fact("quest_" + _q + "_complete", 0);
    return mp_lab_qstat(_q);
}

// S25: feed a p_qg (partner moved quest _q to stage _st) into the apply path with _st exactly as passed (trust-boundary cases).
function mp_lab_qg_ev(_q, _st) {
    mp_progress_apply_event({ k: "p_qg", q: _q, st: _st });
    return mp_lab_qstat(_q);
}

// ---------------------------------------------------------------- animals

// Interiors still held in DYNAMIC_GRIDS (a removed building's slot is undefined).
function mp_lab_dyn_live() {
    var _n = 0;
    for (var _i = 0; _i < DYNAMIC_GRIDS.count(); _i++) { if DYNAMIC_GRIDS.get(_i) != undefined { _n++; } }
    return _n;
}

// Build a stable (e.g. "small_coop") on the farm at cell _cx,_cy like the debug full start (SetupFullStart.gml:112),
// clearing its footprint first. The host must stand on the farm so the build goes out as a bspawn event.
function mp_lab_stable_build(_name, _cx, _cy) {
    var _g = GRIDS[LocationId.Farm];
    var _oid = string_to_object_id(_name);
    var _sz = NODE_PROTOTYPES[_oid].size;
    for (var _ox = 0; _ox < _sz.x; _ox++) {
        for (var _oy = 0; _oy < _sz.y; _oy++) {
            var _ni = _g.try_node_index_for_cell(_cx + _ox, _cy + _oy);
            if _ni != undefined && _g.node_object_id[_ni] != undefined { erase_object_node(_g, _ni); }
        }
    }
    var _n = _g.write_node(_cx, _cy, _oid, 0);
    return _n == undefined ? "failed" : mp_prog_bkey(_n);
}

// Adopt an adult like the shop (AdoptionMenu.gml:171-189): pay _cost from the purse, register in stable _bk.
function mp_lab_animal_buy(_bk, _kind, _sex, _cost) {
    var _b = mp_prog_find_building(_bk);
    if _b == undefined { return "no stable"; }
    if _b.stable.availability() <= 0 { return "full"; }
    var _k = string_to_animal_kind(_kind);
    var _an = new PlayerAnimal(_k, ANIMAL_PROTOTYPES[_k].variants.keys()[0], string_to_sex(_sex));
    _an.days_old = _an.prototype.breeding.days_until_adult;
    ARI.modify_gold(-_cost);
    initialize_new_animal_for_ari(_an);
    _b.stable.register(_an);
    array_push(GAME_STATS.animals, { source: "adoption", animal_kind: _kind, sex: _sex, variant: _an.variant, day: total_days(), cost: _cost, idx: _an.idx }); // as AdoptionMenu.gml:192
    return _an.idx;
}

// Act on animal _idx: "pet", "feed", "treat" (breeding treat eaten), "daycare" (DaycareMenu.gml:50-56),
// "sell" (SellAnimalsMenu.gml:137-172).
function mp_lab_animal_do(_idx, _what) {
    var _a = find_animal(_idx, true);
    if _a == undefined { return "no animal"; }
    switch _what {
        case "pet":   if _a.can_pet() { _a.pet(); } break;
        case "feed":  _a.feed(_a.prototype.core.size == AnimalSize.Small ? ItemId.GrassSeed : ItemId.Hay); break;
        case "treat": _a.ate_breeding_treat = true; break;
        case "daycare":
            _a.stable.deregister(_a);
            DAYCARE.push(_a);
            if _a.instance != undefined { instance_destroy(_a.instance); }
            break;
        case "sell":
            _a.stable.deregister(_a);
            if _a.instance != undefined { instance_destroy(_a.instance); }
            ARI.modify_gold(_a.sell_value());
            break;
        case "move": // to the next stable of the same size, like the Animal menu's home field (AnimalMenu.gml:405-413)
            var _bs = mp_prog_stalls();
            for (var _i = 0; _i < array_length(_bs); _i++) {
                if _bs[_i] == _a.stable.building || _bs[_i].stable.availability() <= 0 { continue; }
                _a.stable.deregister(_a);
                _bs[_i].stable.register(_a);
                break;
            }
            return mp_prog_bkey(_a.stable.building);
        case "rename": _a.name = "Lab" + string(irandom(999)); return _a.name; // AnimalMenu.gml:274-276
    }
    return { pat: _a.has_been_pat, eat: _a.has_eaten, hp: _a.heart_points, ab: _a.ate_breeding_treat };
}

// A fetus born at the next new_day (Stable.gml:595-600), from the first female and male in stable _bk.
function mp_lab_fetus(_bk) {
    var _b = mp_prog_find_building(_bk);
    if _b == undefined { return "no stable"; }
    var _l = _b.stable.animals();
    var _f = _l.find_value(function(_v) { return _v.sex == Sex.Female; });
    var _m = _l.find_value(function(_v) { return _v.sex == Sex.Male; });
    if _f == undefined || _m == undefined { return "needs a female and a male"; }
    _b.stable.incubating_fetuses.push({
        male_parent: _m.idx, female_parent: _f.idx,
        days: _f.prototype.breeding.incubation_days - 1,
        animal: roll_animal_breeding(_f.kind, _f, _m),
    });
    _f.is_incubating = true;
    _m.is_incubating = true;
    return _b.stable.incubating_fetuses.count();
}

// Stables with animals, manger feed (stable arrays and this room's manger objects), fetuses and uncollected
// products (lost items of the barn grid); plus the daycare.
function mp_lab_animals() {
    var _cnt = function(_arr) {
        var _c = 0;
        for (var _i = 0; _i < array_length(_arr); _i++) { if _arr[_i] != undefined { _c++; } }
        return _c;
    };
    var _room = 0;
    with par_manger { _room += _cnt(self.inventory); }
    var _out = { stables: [], daycare: [], room_manger: _room, rooms_gone: array_length(global.mp_room_gone), dyn_live: mp_lab_dyn_live() };
    var _bs = mp_prog_stalls();
    for (var _i = 0; _i < array_length(_bs); _i++) {
        var _b = _bs[_i];
        var _s = _b.stable;
        var _ans = [];
        var _l = _s.animals();
        for (var _j = 0; _j < _l.count(); _j++) {
            var _a = _l.get(_j);
            array_push(_ans, { idx: _a.idx, kind: animal_kind_to_string(_a.kind), sex: sex_to_string(_a.sex),
                baby: _a.is_baby(), hp: _a.heart_points, pat: _a.has_been_pat, eat: _a.has_eaten,
                home: _a.is_home(), ab: _a.ate_breeding_treat, name: _a.name });
        }
        var _dg = DYNAMIC_GRIDS.try_get(_b.dyn_index);
        array_push(_out.stables, {
            bk: mp_prog_bkey(_b), dyn: _b.dyn_index, animals: _ans,
            fetuses: _s.incubating_fetuses.count(),
            manger: _s.building.prototype.double_manger ? _cnt(_s.left_inventory) + _cnt(_s.right_inventory) : _cnt(_s.inventory),
            lost: (_dg == undefined) ? -1 : _dg.lost_items.count(),
        });
    }
    for (var _d = 0; _d < DAYCARE.count(); _d++) { array_push(_out.daycare, DAYCARE.get(_d).idx); }
    return _out;
}

// Position stream diagnostics for the farm two-player run (host packet, joiner corrections, and local FSM policy).
function mp_lab_animal_pose() {
    var _peer = global.mp_partner;
    var _mine = global[$ "mp_last_state"];
    var _out = {
        role: mt_role(), room: CURRENT_LOCATION_ID, dyn: CURRENT_DYN_INDEX ?? -1,
        adopted: global.mp_world_adopted == true,
        own_pose: is_struct(_mine) ? _mine[$ "anp"] : undefined,
        peer_pose: is_struct(_peer) ? _peer[$ "anp"] : undefined,
        local: [], tracked: [], claim: global.mp_animal_claim, held: struct_get_names(global.mp_animal_held), ari_held: ARI.held_animal_id,
    };
    with obj_player_animal {
        if self[$ "me"] == undefined || self.me.stable == undefined { continue; }
        var _st = self.fsm.current_state();
        var _ag = self.pathfinding_agent;
        var _todo = (_ag.itinerary == undefined) ? undefined : _ag.todo_list();
        array_push(_out.local, {
            idx: self.me.idx, home: self.me.is_home(), x: self.x, y: self.y,
            animation: self.me.animation, cardinal: self.me.cardinality,
            state: self.fsm.current_state_id(), vis: self.visible, alpha: self.image_alpha, dep: self.depth, sx: self.image_xscale,
            host_controlled: self.fsm[$ "__mp_animal_pose_original_step"] != undefined,
            ptodo: (_todo == undefined) ? -1 : _todo.count(), pnext: (_todo == undefined) ? undefined : _todo.last(),
            perr: _ag.err_response, pwait: _st[$ "wait_timer"], ppos: _st[$ "pos"],
        });
    }
    var _keys = struct_get_names(global.mp_animal_pose_recv);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _t = global.mp_animal_pose_recv[$ _keys[_i]];
        if (!is_struct(_t)) { continue; }
        var _n = array_length(_t.samples);
        var _live = instance_exists(_t.inst);
        array_push(_out.tracked, { key: _keys[_i], x: _live ? _t.inst.x : undefined, y: _live ? _t.inst.y : undefined, samples: _n, last: (_n > 0) ? _t.samples[_n - 1] : undefined });
    }
    return _out;
}

// Pet animal _idx through its instance as the interaction does, without the player's animation (par_animal.gml pet_animal_interaction).
function mp_lab_animal_pet(_idx) {
    var _a = find_animal(_idx, true);
    if _a == undefined || _a.instance == undefined || !instance_exists(_a.instance) { return "no instance"; }
    _a.instance.pet_animal_interaction(false);
    return _a.instance.fsm.check_state_inclusive(AnimalState.Animate);
}

// Pick an animal up (1) or put it down at the player's feet (0), as its interactions do (obj_player_animal.gml pick_up, put_down; AriFsm.gml drop_animal).
function mp_lab_animal_hold(_idx, _on) {
    var _a = find_animal(_idx, true);
    if _a == undefined || _a.instance == undefined || !instance_exists(_a.instance) { return "no instance"; }
    if _on == 1 { _a.instance.fsm.change_state(AnimalState.Held); }
    else { _a.instance.x = obj_ari.x; _a.instance.y = obj_ari.y + 8; _a.instance.put_down(); }
    return { held: ARI.held_animal_id, state: _a.instance.fsm.current_state_id(), x: _a.instance.x, y: _a.instance.y };
}

// Ring every stable's bell (1 out, 0 in) as its menu does (obj_farm_bell.gml:56-60); the partner follows through the "bell" event.
function mp_lab_bell(_out) {
    var _n = 0;
    with obj_farm_bell {
        if self[$ "node"] == undefined || self.chain != undefined { continue; }
        if _out == 1 { self.bell_out(); } else { self.bell_in(); }
        _n++;
    }
    return _n;
}

// One feed item into the first free manger of this room, through the room object like the interaction (par_manger.gml:26).
function mp_lab_manger_put() {
    var _done = false;
    with par_manger {
        if _done { continue; }
        var _slot = self.find_free_slot();
        if _slot == undefined { continue; }
        self.inventory[_slot] = new LiveItem(self.animal_feed_size == AnimalSize.Small ? ItemId.GrassSeed : ItemId.Hay);
        _done = true;
    }
    return _done;
}

// The game exists once CALENDAR is set. A room change before that enters the room before Game and CALENDAR exist: a room object that reads
// CALENDAR ends the game (obj_wishing_well.gml:65 on eastern_road; the same mechanism as the Continue crash of hotfix/title-crash, MODLOG 06.12.2026).
function mp_lab_ready() { return CALENDAR != undefined; }

function mp_lab_enter(_bk) {
    if !mp_lab_ready() { return "not ready"; }
    var _b = mp_prog_find_building(_bk);
    if _b == undefined { return "no stable"; }
    goto_dynamic_location(_b.dyn_index, true);
    return _b.dyn_index;
}

function mp_lab_goto(_loc) {
    if !mp_lab_ready() { return "not ready"; }
    goto_location_id(_loc, true);
    return "ok";
}

// Named places for the lab scripts (tests/lab/perf-lagen.sh): the location ids are enum values the debug agent cannot spell.
function mp_lab_place_id(_n) {
    if (_n == "farm") { return LocationId.Farm; }
    if (_n == "town") { return LocationId.Town; }
    if (_n == "beach") { return LocationId.Beach; }
    if (_n == "mines") { return LocationId.MinesEntry; }
    if (_n == "dungeon") { return LocationId.Dungeon; }
    if (_n == "eastern_road") { return LocationId.EasternRoad; }
    if (_n == "home") { return LocationId.PlayerHome; }
    if (_n == "inn") { return LocationId.Inn; }
    return undefined;
}

function mp_lab_goto_name(_n) {
    if !mp_lab_ready() { return "not ready"; }
    var _id = mp_lab_place_id(_n);
    if (_id == undefined) { return "unknown place"; }
    if (_n == "dungeon") { return "use mp_lab_mine_enter"; } // the dungeon is entered through the mines (enter_dungeon); goto_location_id to it fails (lab test 08.12.2026)
    goto_location_id(_id, true);
    return _n;
}

// Are we in the named place now (the room change takes a moment after mp_lab_goto_name)? The script waits on this before it measures.
function mp_lab_at(_n) {
    var _id = mp_lab_place_id(_n);
    return { at: _id != undefined && mp_lab_ready() && CURRENT_LOCATION_ID == _id, loc: mp_lab_ready() ? CURRENT_LOCATION_ID : undefined, want: _id };
}

// Mod version, the error counters of the progress jobs (mp_prog_err) and the villager-sync rule, for the report header and the ERROR search
// of tests/lab/inv.sh and the check that the Lage stadt really runs with the villager sync on.
function mp_lab_ver() {
    return { ver: MT_VERSION, errs: mp_progress_state().errs, npc: mt_rule_npc() };
}

// Stand where the most tiles within _r tiles can be hoed (tests/lab/perf-lagen.sh, Lage werkzeug): the farm is overgrown, a fixed spot is a guess.
// Returns { n: hoeable tiles in the (2r+1) square, tx, ty: where we stand now (cells) }.
function mp_lab_find_field(_r) {
    if !mp_lab_ready() || !instance_exists(obj_ari) { return "not ready"; }
    _r = real(_r);
    var _tw = floor(GRID.dims.x / 2), _th = floor(GRID.dims.y / 2), _best = -1, _bx = 0, _by = 0;
    for (var _cy = _r + 1; _cy < _th - _r - 1; _cy += 2) {
        for (var _cx = _r + 1; _cx < _tw - _r - 1; _cx += 2) {
            var _n = 0;
            for (var _dy = -_r; _dy <= _r; _dy++) {
                for (var _dx = -_r; _dx <= _r; _dx++) {
                    var _ni = GRID.try_node_index_for_cell((_cx + _dx) * 2, (_cy + _dy) * 2);
                    if _ni != undefined && can_hoe_node(GRID, _ni) { _n++; }
                }
            }
            if _n > _best { _best = _n; _bx = _cx; _by = _cy; }
        }
    }
    obj_ari.x = _bx * 16 + 8;
    obj_ari.y = _by * 16 + 8;
    return { n: _best, tx: _bx * 2, ty: _by * 2 };
}

// Crops standing within _r tiles of the player (the sown seeds show a frame after the sowing, and not at all out of season).
function mp_lab_crops_near(_r) {
    if !mp_lab_ready() || !instance_exists(obj_ari) { return "not ready"; }
    _r = real(_r);
    var _n = 0;
    for (var _dy = -_r; _dy <= _r; _dy++) {
        for (var _dx = -_r; _dx <= _r; _dx++) {
            var _c = mp_lab_cell(_dx, _dy);
            var _ni = GRID.try_node_index_for_cell(_c.x, _c.y);
            var _nd = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
            if _nd != undefined && object_id_to_object_category(_nd.object_id) == ObjectCategory.Crop { _n++; }
        }
    }
    return _n;
}

// One tool cycle on the tile _dx,_dy away (tests/lab/perf-lagen.sh, Lage werkzeug). A crop on it: water, grow ripe, harvest and sow again, true when the
// harvest worked (_prep 1: a crop stays untouched, for the set-up pass). Bare soil: hoe it, or sow it once it is hoed (the game tills a frame later, so hoeing and sowing in one call sows nothing although the
// call says "accepted"); false, the next pass harvests. Every step changes the grid like a swing. mp_lab_crops_near shows what grew.
function mp_lab_tool_cycle(_dx, _dy, _prep = 0, _seed = "seed_turnip") { // _seed: a seed of the lab's season (turnips grow only in spring)
    if !mp_lab_ready() || !instance_exists(obj_ari) { return "not ready"; }
    var _c = mp_lab_cell(_dx, _dy);
    var _ni = GRID.try_node_index_for_cell(_c.x, _c.y);
    if _ni == undefined { return false; }
    var _n = GRID.node_parent[_ni];
    if _n != undefined && object_id_to_object_category(_n.object_id) == ObjectCategory.Crop {
        if _prep == 1 { return false; } // set-up pass: leave standing crops alone
        mp_lab_use_item("watering_can_worn", _dx, _dy);
        mp_lab_crop_ripe(_dx, _dy);
        var _done = mp_lab_interact(_dx, _dy) == true;
        mp_lab_use_item(_seed, _dx, _dy);
        return _done;
    }
    if GRID.node_terrain_ground_kind[_ni] == 2 { mp_lab_use_item(_seed, _dx, _dy); } else { mp_lab_use_item("hoe_worn", _dx, _dy); }
    return false;
}

// The console's clock jump, store, mines and monster commands without the console (tests/lab/perf-lagen.sh): typing into the console
// leaves it open when a command opens a menu, and every later key press lands in its input line.
function mp_lab_clock_jump(_h, _m) {
    if !mp_lab_ready() { return "not ready"; }
    var _t = hours(real(_h)) + minutes(real(_m));
    if (CLOCK.time > _t) { return "backwards"; }
    CLOCK.jump(_t);
    return clock_time_to_string(_t);
}

function mp_lab_shop(_store) {
    if !mp_lab_ready() { return "not ready"; }
    ANCHOR.spawn_menu(Menu.Store, string_to_store(_store));
    return "ok";
}

function mp_lab_mine_enter() {
    if !mp_lab_ready() { return "not ready"; }
    enter_dungeon();
    return "ok";
}

function mp_lab_monster(_name) {
    if !instance_exists(obj_ari) { return "no player"; }
    spawn_monster(obj_ari.x, obj_ari.y, string_to_monster_id(_name));
    return "ok";
}

function mp_lab_god(_on) {
    if !instance_exists(obj_ari) { return "no player"; }
    obj_ari.god_mode = bool(_on);
    return obj_ari.god_mode;
}

function mp_lab_farm() {
    if !mp_lab_ready() { return "not ready"; }
    goto_location_id(LocationId.Farm, true);
    return "ok";
}

// Loose items in the room.
function mp_lab_items() {
    var _out = [];
    with obj_item { array_push(_out, item_id_to_string(self.items.get(0).item_id) + "x" + string(self.items.count())); }
    return _out;
}

// Loose stacks here with place, id and count, and the time in ms (for the delay between the two games).
function mp_lab_stacks() {
    var _out = [];
    with obj_item { array_push(_out, { id: item_id_to_string(self.items.get(0).item_id), n: self.items.count(), x: round(self.x), y: round(self.y), g: self[$ "mp_gid"], fly: self.move_x || self.move_y }); }
    return { t: current_time(), s: _out, ask: struct_get_names(global[$ "mp_pick_ask"] ?? {}) };
}

// Throw _n of _name from the hand as the throw key does (AriFsm.gml:640-653), facing _dir (0 east, 90 north, 180 west, 270 south).
function mp_lab_throw(_name, _n, _dir) {
    if !instance_exists(obj_ari) { return "no player"; }
    obj_ari.face_dir(_dir);
    ARI.held_item_index = 0;
    var _slot = ARI.inventory.slot(0);
    if _slot.item == undefined || item_id_to_string(_slot.item.item_id) != _name { _slot.drain(); _slot.add(new LiveItem(string_to_item_id(_name)), _n); }
    obj_ari.fsm.blackboard.set("items_thrown", _slot.drain());
    obj_ari.fsm.change_state(PlayerState.ThrowItem);
    return { t: current_time(), x: round(obj_ari.x), y: round(obj_ari.y) };
}

// Switchable objects in this room (Interact.gml:569): name, top-left cell, is_on. _i >= 0 switches the _i-th as the interact key does.
function mp_lab_lamps(_i) {
    var _out = [], _seen = [];
    for (var _ni = 0; _ni < array_length(GRID.node_parent); _ni++) {
        var _n = GRID.node_parent[_ni];
        if _n == undefined || array_contains(_seen, _n) || _n.prototype[$ "interaction_turn_on"] == undefined { continue; }
        array_push(_seen, _n);
        if array_length(_seen) - 1 == _i { interact(_n); }
        array_push(_out, { o: object_id_to_string(_n.object_id), cx: _n.top_left_x, cy: _n.top_left_y, on: _n[$ "is_on"] == true, light: _n[$ "renderer"] != undefined && instance_exists(_n.renderer) && _n.renderer.light != undefined });
    }
    return { t: current_time(), l: _out };
}

// Shared unlocks (MpUnlocks.gml). _op: "has" (is _key known), "learn" (_key the way the game learns it), "toggle" (host switch),
// "free" (a few recipe and cosmetic keys this player lacks).
function mp_lab_unl(_op, _key = "") {
    if (_op == "toggle") { mt_toggle_share_unlocks(); }
    var _s = mp_unl_split(_key);
    if (_op == "learn" && _s != undefined) {
        if (_s.t == "r") { ARI.unlock_recipe(real(_s.n), false); } else if (_s.t == "c") { ARI.cosmetic_unlocks.insert(_s.n); } else { mp_unl_add(_s); }
    }
    var _free = [];
    if (_op == "free") {
        for (var _i = 0; _i < ItemId.LEN && array_length(_free) < 3; _i++) {
            if (ITEM_PROTOTYPES[_i].recipe != undefined && !ari_has_recipe_anywhere(_i) && _i != ItemId.EngagementRing) { array_push(_free, "r" + string(_i) + "=" + item_id_to_string(_i)); }
        }
        var _ks = PLAYER_ANIMATION_DATABASE.player_assets.keys();
        for (var _j = 0; _j < array_length(_ks) && array_length(_free) < 6; _j++) {
            if (!ARI.cosmetic_unlocks.contains(_ks[_j])) { array_push(_free, "c" + _ks[_j]); }
        }
    }
    var _all = mp_unl_keys();
    return { rule: mt_rule_share_unlocks(), n: array_length(struct_get_names(_all)), has: _all[$ _key] != undefined, free: _free, base: is_struct(mp_progress_state()[$ "unl"]) };
}

// Stand on the first loose item in the room; the game's own pickup takes it.
function mp_lab_take_item() {
    if !instance_exists(obj_item) { return "none"; }
    var _it = instance_find(obj_item, 0);
    obj_ari.x = _it.final_x;
    obj_ari.y = _it.final_y;
    return item_id_to_string(_it.items.get(0).item_id);
}

// ---------------------------------------------------------------- villagers

// Relationship state of NPC _name (lower-case id such as "adeline") as this game sees it.
function mp_lab_npc(_name) {
    var _n = NPCS[string_to_npc_id(_name)];
    return {
        hp: _n.heart_points,
        gift: _n.gift_flag,
        talk: _n.talk_flag,
        spoken: _n.times_spoken_today,
        status: T2R.read(_name + "_status"),
        fiance: ARI.fiance(),
        spouse: ARI.spouse(),
        wedding: ARI.wedding_date,
        cal: CALENDAR.time,
    };
}

// Villagers in this room with their spot on the 1920x1080 screen (for the mouse of lab.sh move) and the name tag state.
function mp_lab_npc_screen() {
    var _k = 1920 / CAMERA.view_width;
    var _out = { mouse: [mouse_x(), mouse_y()], tag: __mt_runtime()[$ "ntag"] != undefined && __mt_runtime().ntag.on, npcs: [] };
    with par_NPC { array_push(_out.npcs, { id: self.npc_id, sx: floor((self.x - CAMERA.cam_pos.x) * _k), sy: floor((self.y - 20 - CAMERA.cam_pos.y) * _k), x: self.x, y: self.y }); }
    return _out;
}

// Put villager _name (body and data at one spot, else "Database mismatch") _dx, _dy px from the player, for the name tag run.
function mp_lab_npc_near(_name, _dx, _dy) {
    var _n = NPCS[string_to_npc_id(_name)];
    var _obj = npc_id_to_gm_obj_id(string_to_npc_id(_name));
    if !instance_exists(_obj) { return "not here"; }
    _n.location_position = new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x + _dx, obj_ari.y + _dy));
    with (_obj) { x = obj_ari.x + _dx; y = obj_ari.y + _dy; }
    _n.brain.ticks_until_run = 1000000; // stays where it stands
    instance_find(_obj, 0).fsm.change_state(NpcState.Default);
    return "put";
}

// Glide check in this room's real grid (5.5.15): with no argument the first pair of free spots 60..200 px apart with a collideable cell
// between them (searched along the rows), else the pair given. Returns the pair, the solid cells on the straight way, and what
// mp_npc_glide_free and mp_npc_glide say about it.
function mp_lab_glide_probe(_x0, _y0, _x1, _y1) {
    var _solid = function(_x, _y) { var _n = GRID.try_node_index_for_room_position(_x, _y); return _n == undefined || GRID.node_collideable[_n]; };
    var _cnt = function(_ax, _ay, _bx, _by) {
        var _k = 0, _n = ceil(point_distance(_ax, _ay, _bx, _by) / 4);
        for (var _i = 1; _i < _n; _i++) { if GRID.node_collideable[GRID.try_node_index_for_room_position(lerp(_ax, _bx, _i / _n), lerp(_ay, _by, _i / _n)) ?? 0] { _k++; } }
        return _k;
    };
    if _x0 == undefined {
        for (var _cy = 4; _cy < GRID.dims.y - 4 && _x0 == undefined; _cy += 2) {
            for (var _cx = 4; _cx < GRID.dims.x - 30 && _x0 == undefined; _cx += 2) {
                if _solid(_cx * 8 + 4, _cy * 8 + 4) { continue; }
                for (var _w = 8; _w <= 24; _w += 2) {
                    var _bx = (_cx + _w) * 8 + 4, _by = _cy * 8 + 4;
                    if !_solid(_bx, _by) && _cnt(_cx * 8 + 4, _cy * 8 + 4, _bx, _by) > 0 { _x0 = _cx * 8 + 4; _y0 = _cy * 8 + 4; _x1 = _bx; _y1 = _by; break; }
                }
            }
        }
        if _x0 == undefined { return "no pair"; }
    }
    var _d = point_distance(_x0, _y0, _x1, _y1);
    return { a: [_x0, _y0], b: [_x1, _y1], d: _d, a_solid: _solid(_x0, _y0), b_solid: _solid(_x1, _y1), solid_on_way: _cnt(_x0, _y0, _x1, _y1), free: mp_npc_glide_free(_x0, _y0, _x1, _y1, _d), step: mp_npc_glide(_x0, _y0, _x1, _y1), room: CURRENT_LOCATION_ID };
}

// Give NPC _name one _item, refused like the give interaction once today's gift is used (par_NPC.gml:1275).
function mp_lab_gift(_name, _item) {
    var _n = NPCS[string_to_npc_id(_name)];
    if !_n.gift_flag { return "no gift today"; }
    _n.give_gift(new LiveItem(string_to_item_id(_item)));
    return _n.heart_points;
}

// Daily talk as a finished conversation records it (T2r.gml:945 SpokeTo).
function mp_lab_talk(_name) {
    var _i = string_to_npc_id(_name);
    process_t2_action(T2Action.SpokeTo(_i), _i);
    return NPCS[_i].heart_points;
}

// Propose to NPC _name as the engagement scene does (Mist.gml:952). Opens the wedding calendar; close it with Escape.
function mp_lab_propose(_name) {
    process_proposal(string_to_npc_id(_name));
    return ARI.wedding_date;
}

function mp_lab_fact(_name) {
    return T2R.read(_name);
}

// Write a world fact the way a lab test needs: "t2r" = T2R.write (the hooked path, console `t2 write`), "native" = t2_write_world_fact
// (what a dialogue's end actions do: no hook sees it), "conv" = native plus the conversation-finished hook. Returns what T2R.read gives.
function mp_lab_fact_write(_name, _value, _how) {
    if (_how == "t2r") { T2R.write(_name, _value); }
    else { t2_write_world_fact(_name, _value); }
    if (_how == "conv") { mp_hook_conversation(undefined); }
    return T2R.read(_name);
}

// ---------------------------------------------------------------- farm, chests, bins

// How much of _name crafting can take from chests (Recipe.gml:240-246), and the registry sizes.
function mp_lab_storage(_name) {
    var _id = string_to_item_id(_name);
    var _q = 0;
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i);
        if _n.use_in_crafting { _q += _n.inventory.item_id_quantity(_id); }
    }
    return { nodes: STORAGE_NODES.count(), factories: FACTORIES.count(), qty: _q };
}

// Joiner: ask the host for its world now, the same request the day roll sends.
function mp_lab_resync() {
    if mp_is_host() { return "host"; }
    mp_request_world_resync();
    return "requested";
}

// Remove the object on a cell the way a pick-up does (Pick.gml:517): a chest drops its contents.
function mp_lab_erase(_cx, _cy) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined { return "no node"; }
    erase_object_node(GRID, _ni);
    return "erased";
}

// Units of _name on the ground here: obj_item stacks plus this location's lost items (GridUtils.gml:313).
function mp_lab_ground(_name) {
    var _id = string_to_item_id(_name);
    var _n = 0;
    with obj_item {
        for (var _i = 0; _i < self.items.count(); _i++) { if self.items.get(_i).item_id == _id { _n += 1; } }
    }
    var _l = GRID.lost_items;
    for (var _j = 0; _j < _l.count(); _j++) {
        var _e = _l.get(_j);
        for (var _k = 0; _k < _e.items.count(); _k++) { if _e.items.get(_k).item_id == _id { _n += 1; } }
    }
    return _n;
}

// Shipping bins (Ari.gml:1156): _name != "" sets slot 0 of the bin in the player's location (else the first) to _count of _name.
// Returns bin count, item units, their sale value (LiveItem.bin_value, EodMenu.gml:992) and the purse.
function mp_lab_bin(_name, _count) {
    var _bins = shipping_bins();
    if _bins.count() == 0 { return "no bin"; }
    if _name != "" {
        var _k = 0; // the bin where the player stands (the bin order differs between the two games)
        for (var _i = 0; _i < _bins.count(); _i++) {
            var _bn = _bins.get(_i);
            var _ni = GRID.try_node_index_for_cell(_bn.top_left_x, _bn.top_left_y);
            if _ni != undefined && GRID.node_parent[_ni] == _bn { _k = _i; break; }
        }
        var _sl = _bins.get(_k).inventory.slot(0);
        if _sl.count > 0 { _sl.remove(_sl.count); }
        _sl.add(string_to_item_id(_name), _count);
    }
    var _p = global[$ "mp_partner"];
    var _out = { bins: _bins.count(), items: 0, value: 0, gold: ARI.gold, locs: [], eod: ANCHOR.get_menu(Menu.Eod) != undefined,
        conn: mp_partner_connected(), bye: mp_presence_state().bye, whost: is_struct(_p) ? _p[$ "whost"] : undefined };
    for (var _i = 0; _i < _bins.count(); _i++) {
        var _bn = _bins.get(_i);
        var _at = -1; // the GRIDS index whose grid still holds this node (-1: a node of a replaced grid)
        for (var _g = 0; _g < array_length(GRIDS) && _at < 0; _g++) {
            if GRIDS[_g] == undefined { continue; }
            var _ni = GRIDS[_g].try_node_index_for_cell(_bn.top_left_x, _bn.top_left_y);
            if _ni != undefined && GRIDS[_g].node_parent[_ni] == _bn { _at = _g; }
        }
        array_push(_out.locs, _at);
        var _inv = _bn.inventory;
        for (var _s = 0; _s < _inv.size(); _s++) {
            var _x = _inv.slot(_s);
            if _x.item != undefined { _out.items += _x.count; _out.value += _x.item.bin_value() * _x.count; }
        }
    }
    return _out;
}

function mp_lab_bin_add(_name, _count) {
    return mp_lab_bin(_name, _count);
}

// Place the small coop blueprint on the nearest free spot within _r tiles, with the call the blueprint item
// uses (use_item.gml:134). Returns its top-left cell and the turn-in box cell (offset 7,8, blueprints.toml).
function mp_lab_blueprint(_r) {
    if !instance_exists(obj_ari) { return "no player"; }
    if CURRENT_LOCATION_ID != LocationId.Farm { return "not on farm"; }
    var _bp = string_to_blueprint("small_coop_in_progress");
    var _cx = floor(obj_ari.x / 16), _cy = floor(obj_ari.y / 16);
    for (var _d = 1; _d <= _r; _d++) {
        for (var _dy = -_d; _dy <= _d; _dy++) {
            for (var _dx = -_d; _dx <= _d; _dx++) {
                if abs(_dx) != _d && abs(_dy) != _d { continue; }
                var _x = (_cx + _dx) * 2, _y = (_cy + _dy) * 2;
                if write_blueprint_to_location(GRID, _x, _y, _bp, "small_coop_red_blueprint") {
                    return { loc: CURRENT_LOCATION_ID, cx: _x, cy: _y, box_cx: _x + 7, box_cy: _y + 8 };
                }
            }
        }
    }
    return "no space";
}

// Load-test farm: up to _chests chests (4x2 cells), _crops hoed and sown turnips (hoe_worn and seed_turnip from the bag) and _items ground
// stacks within _r tiles of the player; blocked tiles are skipped. Returns what was placed.
function mp_lab_fill_farm(_chests, _crops, _items, _r) {
    if !instance_exists(obj_ari) { return "no player"; }
    var _tx = floor(obj_ari.x / 16), _ty = floor(obj_ari.y / 16);
    var _out = { chests: 0, crops: 0, items: 0 };
    var _cid = string_to_object_id("basic_wood_chest_light");
    var _south = string_to_cardinal("south");
    for (var _dy = -_r; _dy <= _r && _out.chests < _chests; _dy += 2) {
        for (var _dx = -_r; _dx <= _r && _out.chests < _chests; _dx += 3) {
            if GRID.write_node((_tx + _dx) * 2, (_ty + _dy) * 2, _cid, _south) != undefined { _out.chests++; }
        }
    }
    for (var _dy = -_r; _dy <= _r && _out.crops < _crops; _dy++) {
        for (var _dx = -_r; _dx <= _r && _out.crops < _crops; _dx++) {
            var _cx = (_tx + _dx) * 2, _cy = (_ty + _dy) * 2;
            var _ni = GRID.try_node_index_for_cell(_cx, _cy);
            if _ni == undefined || !can_hoe_node(GRID, _ni) { continue; }
            mp_lab_use_item("hoe_worn", _dx, _dy);
            if mp_lab_use_item("seed_turnip", _dx, _dy) == string(UseItemSuccess.RemoveLater) { _out.crops++; }
        }
    }
    for (var _i = 0; _i < _items; _i++) {
        drop_item(string_to_item_id("ore_stone"), obj_ari.x + (_i mod 20 - 10) * 12, obj_ari.y + (_i div 20 - 5) * 12);
        _out.items++;
    }
    return _out;
}

// Farm and house state outside the grids (FarmExpansion.gml:1, Decor.gml:47-48), recipes of the two house parts.
function mp_lab_flags() {
    return {
        farm_expanded: FARM_EXPANDED,
        home: DECOR.size_upgrade,
        upper: DECOR.upper_floor,
        variant: DECOR.variant,
        wallpapers: DECOR.serialize_wallpapers(),
        floorings: DECOR.serialize_floorings(),
        recipe_bridge: ari_has_recipe_anywhere(ItemId.FarmBridge) == true,
        recipe_stairs: ari_has_recipe_anywhere(ItemId.Stairs) == true,
        scrolls: mp_lab_count("crafting_scroll"),
    };
}

// ---------------------------------------------------------------- housing (docs/PLAN-HOUSING.md)

// The buyer's side of a house change, with the game's own calls: what = variant (home_variant name), upgrade (0-2),
// upper, expand (obj_ryis_store.gml:110-125, 239, 303), wallpaper / flooring (name, as the item does, AriFsm.gml:2693-2699).
// Pays nothing, so gold stays comparable between the two games.
function mp_lab_house(_what, _val) {
    switch _what {
        case "variant":
            var _hv = string_to_home_variant(_val);
            if _hv == undefined { return "unknown variant"; }
            DECOR.variant = _hv;
            break;
        case "upgrade":   DECOR.apply_house_upgrade(GRIDS[LocationId.PlayerHome], real(_val)); break;
        case "upper":     DECOR.upper_floor = true; break;
        case "expand":    expand_farm(); break;
        case "wallpaper":
            var _wk = location_id_to_string(CURRENT_LOCATION_ID);
            if !is_home_location(CURRENT_LOCATION_ID) { return "not a house room"; }
            return DECOR.apply_wallpaper(_val, DECOR.wallpapers[$ _wk].door_mold_sprite, true, undefined);
        case "flooring":
            if !is_home_location(CURRENT_LOCATION_ID) { return "not a house room"; }
            return DECOR.apply_flooring(_val, true, undefined);
        default: return "unknown: " + string(_what);
    }
    return "ok";
}

// Rugs of this room (own list, one entry each) and the things on the table at _cx,_cy (relative cells kept).
function mp_lab_rugs() {
    var _out = [];
    var _seen = [];
    for (var _ni = 0; _ni < array_length(GRID.node_rug_id); _ni++) {
        if GRID.node_rug_id[_ni] == undefined { continue; }
        var _p = GRID.node_rug_parent[_ni];
        if array_contains(_seen, _p) { continue; }
        array_push(_seen, _p);
        array_push(_out, { cx: _ni mod GRID.dims.x, cy: _ni div GRID.dims.x, object: object_id_to_string(_p.object_id) });
    }
    return _out;
}

function mp_lab_table(_cx, _cy) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined || GRID.node_parent[_ni] == undefined { return "no node"; }
    var _t = GRID.node_parent[_ni];
    if _t[$ "child_grid"] == undefined { return "no table"; }
    var _out = { table: object_id_to_string(_t.object_id), things: [], rendered: 0 };
    var _kids = mp_housing_children(_t.child_grid);
    for (var _i = 0; _i < array_length(_kids); _i++) {
        array_push(_out.things, object_id_to_string(_kids[_i].object_id));
        if _kids[_i][$ "renderer"] != undefined && instance_exists(_kids[_i].renderer) { _out.rendered++; }
    }
    return _out;
}

// Pick up the rug / the first thing on the table the way a pick-up does: no drop here, so count the item by hand.
function mp_lab_rug_erase(_cx, _cy) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined { return "no node"; }
    return erase_rug_node(GRID, _ni) ? "erased" : "no rug";
}

function mp_lab_table_erase(_cx, _cy) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined || GRID.node_parent[_ni] == undefined || GRID.node_parent[_ni][$ "child_grid"] == undefined { return "no table"; }
    var _kids = mp_housing_children(GRID.node_parent[_ni].child_grid);
    if array_length(_kids) == 0 { return "empty"; }
    erase_object_node_by_parent(GRID.node_parent[_ni].child_grid, _kids[0]);
    return "erased";
}

// Essence machine (sprinkler, ocarina statue) within 2 cells of _cx,_cy: _set >= 0 sets its essence, -1 reads.
// "grid write" at cell _cx,_cy of this room instead of under the player (the debug command collides with her, Furniture.gml:2002).
function mp_lab_write(_name, _cx, _cy) {
    var _n = GRID.write_node(_cx, _cy, string_to_object_id(_name), Cardinal.South);
    return _n == undefined ? "failed" : { cx: _n.top_left_x, cy: _n.top_left_y };
}

// Auto feeder on the platform of this room's large barn or coop (the game places it by hand; write_node checks the platform).
function mp_lab_feeder_put() {
    for (var _ni = 0; _ni < array_length(GRID.node_parent); _ni++) {
        var _n = GRID.node_parent[_ni];
        if _n == undefined || _n.object_id != ObjectId.AutoFeederPlatform { continue; }
        var _f = _n.child_grid.write_node(0, 0, ObjectId.AutoFeeder, Cardinal.South);
        return _f == undefined ? "failed" : { cx: _n.top_left_x, cy: _n.top_left_y, inv: _f.inventory.size() };
    }
    return "no platform";
}

// Open the auto feeder of this room's platform through its renderer, like the player (put it first with mp_lab_feeder_put).
function mp_lab_feeder_open() {
    for (var _ni = 0; _ni < array_length(GRID.node_parent); _ni++) {
        var _p = GRID.node_parent[_ni];
        if _p == undefined || _p.object_id != ObjectId.AutoFeederPlatform { continue; }
        var _kids = mp_housing_children(_p.child_grid);
        if array_length(_kids) == 0 || _kids[0][$ "renderer"] == undefined || !instance_exists(_kids[0].renderer) { return "no feeder"; }
        var _n = _kids[0];
        with (_n.renderer) { interact(_n); }
        var _m = ANCHOR.get_menu(Menu.Storage);
        if _m == undefined { return "refused"; }
        return (mp_chest_lock_menu_node(_m) == _n) ? "open" : "other node";
    }
    return "no platform";
}

// A thing on the table at a cell (its child grid): _name at the local cell _sx,_sy (a lamp on a lemon table: 1,0).
function mp_lab_table_put(_cx, _cy, _name, _sx, _sy) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined || GRID.node_parent[_ni] == undefined || GRID.node_parent[_ni][$ "child_grid"] == undefined { return "no table"; }
    var _k = GRID.node_parent[_ni].child_grid.write_node(_sx, _sy, string_to_object_id(_name), Cardinal.South);
    return _k == undefined ? "failed" : "ok";
}

// Switchable things on the table at a cell: is_on and light; _i >= 0 switches the _i-th like the interact key (Interact.gml:569).
function mp_lab_table_lamp(_cx, _cy, _i) {
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    if _ni == undefined || GRID.node_parent[_ni] == undefined || GRID.node_parent[_ni][$ "child_grid"] == undefined { return "no table"; }
    var _kids = mp_housing_children(GRID.node_parent[_ni].child_grid), _out = [];
    for (var _k = 0; _k < array_length(_kids); _k++) {
        var _n = _kids[_k];
        if _n.prototype[$ "interaction_turn_on"] == undefined { continue; }
        if array_length(_out) == _i { interact(_n); }
        array_push(_out, { o: object_id_to_string(_n.object_id), on: _n[$ "is_on"] == true, light: _n[$ "renderer"] != undefined && instance_exists(_n.renderer) && _n.renderer.light != undefined });
    }
    return { t: current_time(), l: _out };
}

// The auto feeder of this room: put _count of _name into slot _slot ("" empties it; _slot < 0 only reads), as a player moving items would.
function mp_lab_feeder_set(_slot, _name, _count) {
    for (var _ni = 0; _ni < array_length(GRID.node_parent); _ni++) {
        var _p = GRID.node_parent[_ni];
        if _p == undefined || _p.object_id != ObjectId.AutoFeederPlatform { continue; }
        var _kids = mp_housing_children(_p.child_grid);
        if array_length(_kids) == 0 { return "no feeder"; }
        var _inv = _kids[0].inventory, _out = [];
        if _slot >= 0 {
            var _sl = _inv.slot(_slot);
            if _sl.count > 0 { _sl.remove(_sl.count); }
            if _name != "" { _sl.add(string_to_item_id(_name), _count); }
        }
        for (var _i = 0; _i < _inv.size(); _i++) {
            var _s = _inv.slot(_i);
            if _s.item != undefined && _s.count > 0 { array_push(_out, string(_i) + ":" + item_id_to_string(_s.item.item_id) + "x" + string(_s.count)); }
        }
        return _out;
    }
    return "no platform";
}

function mp_lab_essence(_cx, _cy, _set) {
    for (var _dy = -2; _dy <= 2; _dy++) {
        for (var _dx = -2; _dx <= 2; _dx++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            if _ni == undefined { continue; }
            var _n = GRID.node_parent[_ni];
            var _m = (_n == undefined) ? undefined : (mp_ess_child(_n) ?? _n); // ocarina statue on its base
            if _m == undefined || _m.prototype[$ "essence_machine"] == undefined { continue; }
            if _set >= 0 { _m.essence_supply = _set; }
            return { cx: _n.top_left_x, cy: _n.top_left_y, es: _m.essence_supply, sub: _m != _n };
        }
    }
    return "none";
}

// ---------------------------------------------------------------- partner (gifts, kisses)

function mp_lab_partner() {
    var _g = undefined;
    with obj_mp_ghost { if self.visible { _g = self; } }
    return _g;
}

// What the interact prompt picks now (Interactable.gml): "ghost" or the villager's object name, with the candidates in the game's
// order and the distance of each from the prompt's reach point (the game drops those beyond interact_max_radius). Own list:
// the game keeps its collision_list.
function mp_lab_pick_target() {
    if global[$ "mp_lab_pick_list"] == undefined { global.mp_lab_pick_list = ds_list_create(); }
    var _l = global.mp_lab_pick_list;
    var _p = find_nearest_interactable(_l, obj_ari);
    var _ax = obj_ari.x;
    var _ay = obj_ari.y;
    switch obj_ari.cardinal {
        case Cardinal.East: _ax += obj_ari.interact_nudge_distance; break;
        case Cardinal.West: _ax -= obj_ari.interact_nudge_distance; break;
        case Cardinal.South: _ay += obj_ari.interact_nudge_distance; break;
        case Cardinal.North: _ay -= obj_ari.interact_nudge_distance; break;
    }
    var _o = [];
    for (var _i = 0; _i < ds_list_size(_l); _i++) {
        var _c = _l[| _i];
        var _d = -1;
        with (_c) { if self.interactable_mode == InteractableMode.Bbox { _d = distance_to_point(_ax, _ay); } }
        array_push(_o, object_get_name(_c.object_index) + " d" + string(_d) + " " + string(_c.has_potential_interactions()));
    }
    return { pick: (_p == undefined) ? "none" : object_get_name(_p.object_index), reach: obj_ari.interact_max_radius, order: _o };
}

// Give the item in toolbar slot _slot to the partner through the prompt's own functions (MpPartner.gml).
function mp_lab_partner_give(_slot) {
    var _g = mp_lab_partner();
    if _g == undefined { return "no partner here"; }
    ARI.held_item_index = _slot;
    var _it = ARI.held_item();
    if _it == undefined { return "empty slot"; }
    if !mp_partner_can_give(_g) { return "cannot give " + item_id_to_string(_it.item_id); }
    return item_id_to_string(mp_partner_give(_g).item_id);
}

// Press Kiss on the partner: "walk" when the player walks over first, "kiss" when already beside her/him.
function mp_lab_partner_kiss() {
    var _g = mp_lab_partner();
    if _g == undefined { return "no partner here"; }
    if obj_ari.fsm.current_state_id() != PlayerState.Default { return "busy"; }
    if !mp_partner_can_kiss(_g) { return "cannot kiss"; }
    return mp_partner_kiss(_g) ? "walk" : "kiss";
}

// ---------------------------------------------------------------- marriage (MpMarriage.gml)

// Bond, open questions, ring/scroll/recipe, and what the partner reports (mb/mwd/mv).
function mp_lab_marriage() {
    var _m = global.mp_mar;
    var _p = global.mp_partner;
    return {
        bond: global.mp_bond, bonds: global.mp_bonds, ready: mp_bond_ready(), world: mp_world_id(),
        day: mp_mar_day_of(CALENDAR.time),
        out: _m.out, inq: _m.inq, cal: _m.cal, wed: _m.wed, cool: _m.cool, retry: _m.retry, fc: mp_mar_fc(),
        show: _m.show, restore: global.mp_mar_restore, sready: _m.sready,
        idle: mp_mar_idle(), near: mp_mar_near(), npc_taken: mp_mar_npc_taken(),
        ring: ARI.inventory.item_id_quantity(ItemId.EngagementRing),
        scroll: ARI.inventory.item_id_quantity(ItemId.EngagementRingRecipeScroll),
        recipe: ARI.recipe_unlocks[ItemId.EngagementRing],
        wedding_date_game: ARI.wedding_date,
        popup: ANCHOR.get_menu(Menu.Popup) != undefined,
        calendar: ANCHOR.get_menu(Menu.Calendar) != undefined,
        partner: (_p == undefined) ? undefined : { mb: _p[$ "mb"], mwd: _p[$ "mwd"], mv: _p[$ "mv"], mpn: _p[$ "mpn"], wid: _p[$ "wid"] },
    };
}

// Set the bond on both sides in one step (test set-up). _days: wedding day = today + _days (engaged/married only).
function mp_lab_bond(_b, _days) {
    var _wd = (_b == "engaged" || _b == "married") ? mp_mar_day_of(CALENDAR.time) + real(_days) : -1;
    var _v = global.mp_bond.v + 1;
    mp_bond_apply(_b, _wd, _v);
    var _pid = mp_mar_pid();
    if _pid != undefined { mp_emit_event({ k: "mpb", to: _pid, b: _b, wd: _wd, v: _v }); }
    return global.mp_bond;
}

// Back to "not together" with a new recipe scroll and a new daily gift allowed. Run it on both sides to reset a lab run
// completely. The only way out of "married" (players have none): the counter jumps far ahead, so the partner's
// still-married state does not come back through reconcile before the partner is reset too.
function mp_lab_bond_reset() {
    mp_mar_show_end(true);
    if !mp_bond_ready() { return "partner not ready"; }
    var _o = global.mp_bond;
    // Above the partner's counter too: a married partner's state must not come back through reconcile before its own reset.
    var _pv = (global.mp_partner != undefined && is_real(global.mp_partner[$ "mv"])) ? global.mp_partner.mv : 0;
    _o.b = "none"; _o.wd = -1; _o.v = max(_o.v, _pv) + 1000000; _o.sc = false; _o.gd = -1; _o.gr = -1;
    if !mp_bond_stored(_o) { array_push(global.mp_bonds, _o); }
    global.mp_mar = mp_mar_new();
    return _o;
}

// Press Throw on the partner: _kind "a" = Ask Out (empty hand), "p" = Discuss (ring in toolbar slot _slot).
function mp_lab_ask(_kind, _slot) {
    var _g = mp_lab_partner();
    if _g == undefined { return "no partner here"; }
    ARI.held_item_index = real(_slot);
    if _kind == "a" {
        if !mp_marriage_can_ask_out(_g) { return "cannot ask out"; }
        mp_marriage_ask_out(_g);
    } else {
        if !mp_marriage_can_propose(_g) { return "cannot propose"; }
        mp_marriage_propose(_g);
    }
    return "asked";
}

// Tap a button of the open popup: "no" = first (Back), "yes" = last (Interact).
function mp_lab_popup(_which) {
    var _menu = ANCHOR.get_menu(Menu.Popup);
    if _menu == undefined { return "no popup"; }
    ANCHOR.tap_node(_which == "no" ? _menu.buttons.first() : _menu.buttons.last());
    return "tapped " + _which;
}

// Pick today + _days in the open calendar as a tap would (then answer the confirmation with mp_lab_popup yes).
function mp_lab_cal_pick(_days) {
    var _ui = ANCHOR.get_menu(Menu.Calendar);
    if _ui == undefined { return "no calendar"; }
    var _t = CALENDAR.time + days(real(_days));
    if !mp_mar_date_ok(_t) { return "filtered out"; }
    _ui.time = _t;
    _ui.select_callback(_ui);
    return "picked";
}

function mp_lab_give(_item, _n) {
    ARI.give_item(string_to_item_id(_item), real(_n));
    return ARI.inventory.item_id_quantity(string_to_item_id(_item));
}

// Turn in quest _name like the NPC popup does (QuestLogMenu.gml:706): progress, then the output (final rewards come in a popup).
function mp_lab_qturn(_name) {
    var _aq = QUEST_LOG.active.get(_name);
    if _aq == undefined { return "quest not active"; }
    var _o = _aq.progress();
    _aq.handle_progress_output(_o);
    return (_o == ProgressOutput.Complete) ? "complete" : "next stage";
}

// Fill every free inventory slot with junk (_item), so the next reward has to drop. Returns free room left.
function mp_lab_fill(_item) {
    var _id = string_to_item_id(_item);
    ARI.inventory.add(_id, ARI.inventory.room_for_item(new LiveItem(_id)));
    return ARI.inventory.room_for_item(new LiveItem(_id));
}

// Take _n of _item out of the bag again (frees room, e.g. for a pick-up test); returns the room for one more.
function mp_lab_unfill(_item, _n) {
    var _id = string_to_item_id(_item);
    ARI.inventory.remove(_id, real(_n));
    return ARI.inventory.room_for_item(new LiveItem(_id));
}

// Mine state: floor (0-based, undefined outside), deepest floor reached, health, stamina, monsters in the room.
function mp_lab_mine() {
    if !instance_exists(obj_ari) { return "no player"; }
    return { loc: CURRENT_LOCATION_ID, floor: (DUNGEON_RUNNER == undefined) ? undefined : DUNGEON_RUNNER.current_floor,
        max: MAXIMUM_REACHED_DUNGEON_LEVEL, hp: ARI.get_health(), st: ARI.get_stamina(), mon: instance_number(par_monster), clk: CLOCK.time };
}

// ---------------------------------------------------------------- session

// Cost profile of every mp_job_done job (MpBoot.gml f_*, t_*; MpManager.gml; MpProgress.gml; MpIntro.gml): "on" starts it, "off" stops it,
// "take" returns { job: [average us, max us, count, total ms] } plus "frames" (frame_dt) and resets. Costs nothing while off.
function mp_lab_prof(_cmd) {
    var _rt = __mt_runtime();
    if _cmd == "on" { _rt.prof = {}; _rt.prof_tk = undefined; return "on"; }
    if _cmd == "off" { _rt.prof = undefined; _rt.prof_tk = undefined; return "off"; }
    var _p = _rt[$ "prof"];
    if _p == undefined { return "off"; }
    var _out = {};
    var _ks = struct_get_names(_p);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _e = _p[$ _ks[_i]];
        _out[$ _ks[_i]] = [round(_e[0] / _e[1]), _e[2], _e[1], round(_e[0] / 1000)];
    }
    _rt.prof = {};
    _out.tick_hist = _rt[$ "prof_tk"] ?? []; // ticks per 100 us of cost (MP_PROF_BUCKETS), for the percentile (tests/lab/perf-lagen.sh)
    _rt.prof_tk = undefined;
    if (GRID != undefined) { _out.grid_dx_dy_n = [GRID.dims.x, GRID.dims.y, array_length(GRID.node_object_id), CURRENT_LOCATION_ID]; } // size of the grid the terrain/object signatures stringify
    return _out;
}

// Clock trace (lab, clock rewind): how CLOCK.time moved from frame to frame. "on" starts, "off" stops, "take" returns and resets:
// frames, steps back (count, sum and largest in game seconds), largest step forward, frames with the clock still, longest frame in us.
function mp_lab_clk(_cmd) {
    var _rt = __mt_runtime();
    if _cmd == "on" { _rt.clkp = { last: CLOCK.time, n: 0, bn: 0, bs: 0, bmax: 0, fmax: 0, still: 0, fr_max: 0, sets: 0 }; return "on"; }
    if _cmd == "off" { _rt.clkp = undefined; return "off"; }
    var _c = _rt[$ "clkp"];
    if _c == undefined { return "off"; }
    var _out = { frames: _c.n, back_n: _c.bn, back_sum: _c.bs, back_max: _c.bmax, fwd_max: _c.fmax, still: _c.still, frame_us_max: _c.fr_max, sets: _c.sets, clk: CLOCK.time };
    _rt.clkp = { last: CLOCK.time, n: 0, bn: 0, bs: 0, bmax: 0, fmax: 0, still: 0, fr_max: 0, sets: 0 };
    return _out;
}

// Called every frame from mt_frame while the trace is on.
function mp_lab_clk_frame(_c, _dt_us) {
    var _d = CLOCK.time - _c.last;
    _c.last = CLOCK.time;
    _c.n++;
    _c.fr_max = max(_c.fr_max, _dt_us);
    if _d < 0 { _c.bn++; _c.bs += _d; _c.bmax = min(_c.bmax, _d); }
    else if _d == 0 { _c.still++; }
    else { _c.fmax = max(_c.fmax, _d); }
}

// W13: the pause state of this player and what the partner says (MpPause.gml).
function mp_lab_pause() {
    var _p = global[$ "mp_partner"];
    return { ps: PAUSE_STATUS, held: global[$ "mp_pz_held"] == true, host_menu: mp_pause_host_menu(), partner_pz: is_struct(_p) ? _p[$ "pz"] : undefined, kind: mp_indicator_kind(), clk: CLOCK.time, stopped: CLOCK[$ "time_stopped"] };
}

// Role, calendars, day and save flags, event stream and registries (safe on the title screen).
// Tick cost (µs): last tick, max and average since the previous call (both reset here), plus job_us:
// max cost of each periodic job (mp_job_done names) since the previous call.
function mp_lab_session() {
    var _in = instance_exists(obj_ari);
    var _rt = __mt_runtime();
    var _n  = _rt[$ "tick_n"] ?? 0;
    var _perf = {
        tick_us:     _rt[$ "tick_us"],
        tick_us_max: _rt[$ "tick_us_max"],
        tick_us_avg: (_n > 0) ? (_rt.tick_us_sum / _n) : undefined,
        ticks:       _n,
        interval:    mt_sync_interval(),
        job_us:      _rt[$ "job_us"] ?? {},
        frame_us_max: _rt[$ "lab_fm"], // longest frame (all the game's work, not only ours) since the previous call
    };
    _rt.lab_fm      = 0;
    _rt.job_us      = {};
    _rt.tick_us_max = 0;
    _rt.tick_us_sum = 0;
    _rt.tick_n      = 0;
    return {
        perf:          _perf,
        role:          mt_role(),
        in_world:      _in,
        loc:           _in ? CURRENT_LOCATION_ID : undefined,
        gold:          _in ? ARI.gold : undefined,
        cal:           (CALENDAR != undefined) ? CALENDAR.time : undefined,
        host_cal:      global.mp_host_cal,
        synced_cal:    global.mp_synced_cal,
        adopted:       global.mp_world_adopted,
        save_pending:  global.mp_day_save_pending,
        resync_wait:   global.mp_resync_wait,
        apply_pending: file_exists(mp_dir() + "/mp_apply_world"),
        busy:          mp_world_is_busy(),
        fade:          (global.mp_fade != undefined) ? global.mp_fade.step : undefined,
        evsess:        global.mp_ev_session,
        evseq:         global.mp_ev_seq,
        evq:           array_length(global.mp_ev_queue),
        evq_bytes:     string_length(json_stringify(global.mp_ev_queue)),
        hwm:           global.mp_evseq_by_pid,
        ea:            mp_ev_ack(), // [session, seq] we report to the partner, undefined while a world copy is on its way
        partner_pf:    (global.mp_partner != undefined) ? global.mp_partner[$ "pf"] : undefined, // the partner's last pf figures (writes/s, bytes, us)
        storage_nodes: STORAGE_NODES.count(),
        factories:     (FACTORIES != undefined) ? FACTORIES.count() : -1,
    };
}

// Instant-sync probe (MpHooks.gml): how often each hook fired, how many events came from a hook-driven poll (ev_hook_*)
// and how many only from the timed net (ev_net_*; for a one-off change in a lab test that should stay 0).
function mp_lab_probe(_reset) {
    var _out = {
        probe:     global[$ "mp_probe"] ?? {},
        npc_hooks: mp_hook_npc_ok(),
        fnames:    global[$ "mp_fnames"] ?? [], // facts the full scans found that no hook had caught, "why:name" (net = the periodic net)
        evseq:     global.mp_ev_seq,
        wrapped:   {
            quest: QUEST_LOG != undefined && QUEST_LOG[$ "__mp_start"] != undefined,
            t2:    T2R != undefined && T2R[$ "__mp_write"] != undefined,
            decor: DECOR != undefined && DECOR[$ "__mp_apply_wallpaper"] != undefined,
        },
    };
    var _sw = 0;
    var _sn = 0;
    try {
        var _bs = mp_prog_stalls();
        _sn = array_length(_bs);
        for (var _i = 0; _i < _sn; _i++) { if (_bs[_i].stable[$ "__mp_register"] != undefined) { _sw += 1; } }
    } catch (_e) { _sn = -1; }
    _out.stables = { wrapped: _sw, total: _sn };
    if (_reset == true) { global.mp_probe = {}; global.mp_fnames = []; }
    return _out;
}

// P4 smoothness test: per-frame record of the partner ghost (a time source, so nothing runs per frame outside a test).
// mp_lab_ghost_rec(true) starts, mp_lab_ghost_rec(false) stops and returns the numbers. Needs time_source_* in the game's runtime
// (unverified: if the call fails, the result says so).
function mp_lab_rec_frame() {
    var _r = global[$ "mp_lab_rec"];
    if (_r == undefined) { return; }
    var _g = undefined;
    with obj_mp_ghost { if self.visible { _g = self.id; } }
    var _t = get_timer();
    if (_g == undefined) { _r.miss += 1; _r.last_t = _t; return; }
    if (_r.n > 0) { array_push(_r.dt, (_t - _r.last_t) / 1000); }
    array_push(_r.xs, _g.x);
    array_push(_r.ys, _g.y);
    _r.n += 1;
    _r.last_t = _t;
}

function mp_lab_ghost_rec(_on) {
    if (_on == true) {  // mp_lab_rec_frame runs from mt_frame (this runtime has no time_source_create)
        global.mp_lab_rec = { n: 0, miss: 0, xs: [], ys: [], dt: [], last_t: get_timer() };
        return { recording: true, interval: mt_sync_interval() };
    }
    var _r = global[$ "mp_lab_rec"];
    if (_r == undefined) { return { recording: false, error: "not recording" }; }
    global.mp_lab_rec = undefined;
    var _chg = 0;       // frames where the ghost moved
    var _hold = 0;      // current run of frames without a move while it moves later
    var _hold_max = 0;
    var _sum = 0;
    var _sq = 0;
    var _step_max = 0;
    for (var _i = 1; _i < _r.n; _i++) {
        var _d = point_distance(_r.xs[_i - 1], _r.ys[_i - 1], _r.xs[_i], _r.ys[_i]);
        if (_d > 0.01) {
            _chg += 1;
            _sum += _d;
            _sq += _d * _d;
            _step_max = max(_step_max, _d);
            if (_chg > 1) { _hold_max = max(_hold_max, _hold); }
            _hold = 0;
        } else { _hold += 1; }
    }
    var _mean = (_chg > 0) ? (_sum / _chg) : 0;
    var _var = (_chg > 0) ? max(0, _sq / _chg - _mean * _mean) : 0;
    var _dts = 0;
    var _dtm = 0;
    for (var _j = 0; _j < array_length(_r.dt); _j++) { _dts += _r.dt[_j]; _dtm = max(_dtm, _r.dt[_j]); }
    return {
        recording: false, interval: mt_sync_interval(), frames: _r.n, no_ghost_frames: _r.miss,
        moved_frames: _chg,                          // frames the ghost moved: less than the walking frames = it stands still between updates
        step_mean: _mean, step_max: _step_max,
        step_cv: (_mean > 0) ? (sqrt(_var) / _mean) : 0, // 0 = even steps; higher = uneven
        hold_max_frames: _hold_max,                  // longest stand-still inside a walk
        frame_ms_mean: (array_length(_r.dt) > 0) ? (_dts / array_length(_r.dt)) : 0,
        frame_ms_max: _dtm,
    };
}

// ---------------------------------------------------------------- npc sync stress test (tests/lab/npc-stress.sh, ROOTCAUSE 5 and 6.3)

// The per-frame checker and counters of MpNpc.gml: "on", "off", "reset" (zero the counters); no argument reads. bad = frames with a crash
// condition (why: the first one seen), guard = writes the sync left out because they would make one, done/refused per write
// (place, follow, setpos, hold, release), shut = writes held back while paused/talking/fading/in a scene, phases = villagers per phase
// (WEG, RAUS, REIN, RAUM, HALT, SPIEL), mpd = real minutes per game day (S8 restores it).
function mp_lab_npc_check(_cmd) {
    var _g = mp_npc_g();
    if _cmd == "on" { _g.chk = true; }
    else if _cmd == "off" { _g.chk = false; }
    else if _cmd == "reset" {
        _g.nchk = 0;  _g.bad = 0;  _g.why = "";  _g.latent = 0;  _g.guard = 0;  _g.gwhy = "";  _g.shut = 0;
        _g.ops = array_create(MP_NPC_OP_LEN, 0);  _g.no = array_create(MP_NPC_OP_LEN, 0);  _g.closed = {};
    }
    var _ph = array_create(MP_NPC_SPIEL + 1, 0);
    if NPCS != undefined { var _st = mp_npc_st(); for (var _i = 0; _i < NpcId.LEN; _i++) { _ph[mp_npc_phase(_st, _i)]++; } }
    return {
        on: _g.chk, frames: _g.fr, checked: _g.nchk, bad: _g.bad, why: _g.why, latent: _g.latent, guard: _g.guard, guard_why: _g.gwhy,
        shut: _g.shut, closed: _g[$ "closed"] ?? {}, done: _g.ops, refused: _g.no, ends_pending: _g.npend, phases: _ph,
        room: CURRENT_LOCATION_ID, clock: CLOCK.time, hour: CLOCK.hour(), mpd: MINUTES_PER_DAY,
    };
}

// Lab: frames the sync's door (mp_npc_open) was shut, by the first reason that shut it.
function mp_lab_npc_shut_count(_g, _st) {
    var _why = game_paused() ? "paused" : (mp_asleep() ? "asleep" : (mp_local_only() ? (global.mp_resync_wait > 0 ? "local resync" : format("local s{} h{} c{}",
        global.mp_synced_cal, global.mp_host_cal, CALENDAR.time)) : (global[$ "mp_fade"] != undefined ? "fade" : (mp_npc_scene() ? "scene" : "talk"))));
    if _g[$ "closed"] == undefined { _g.closed = {}; }
    _g.closed[$ _why] = (_g.closed[$ _why] ?? 0) + 1;
}

// Villager glitch record (lab only, run each frame from MpBoot.gml after mp_npc_frame): per frame [t ms, play ms or -1, room, rows],
// row [i, x, y, animation, cardinal, state, followed 0|1, instances of its object]. "on" starts, "off" stops and writes the frames to
// npc_rec.json in the sync folder (too large for the debug agent's answer), returns their count.
function mp_lab_npc_rec(_cmd) {
    if _cmd == "on" { global.mp_lab_nrec = { fr: [], ev: [] }; return "recording"; }
    var _r = global[$ "mp_lab_nrec"];
    global.mp_lab_nrec = undefined;
    if _r == undefined { return "not recording"; }
    save_text_file(mp_dir() + "/npc_rec.json", json_stringify(_r.fr));
    save_text_file(mp_dir() + "/npc_ev.json", json_stringify(_r.ev)); // writes of the sync: [t, villager, op, phase, data x, data y]
    return array_length(_r.fr);
}

function mp_lab_npc_rec_frame() {
    var _r = global[$ "mp_lab_nrec"];
    if _r == undefined || array_length(_r.fr) >= 3600 { return; }
    var _st = global[$ "mp_npc"];
    var _rows = [];
    with par_NPC {
        array_push(_rows, [npc_id, round(x * 4) / 4, round(y * 4) / 4, me.animation, me.cardinality, fsm.current_state_id(),
            (_st != undefined && _st.fol[npc_id] != undefined) ? 1 : 0, instance_number(object_index)]);
    }
    array_push(_r.fr, [current_time(), (_st != undefined && _st[$ "play"] != undefined) ? round(_st.play) : -1, CURRENT_LOCATION_ID, _rows]);
}

// Room-change loop (lab only, run each frame from MpBoot.gml): every _frames frames to the other of the rooms _a and _b (names or numbers), _n times (S3, S8). With _npc: instead,
// the frame that villager's data enters _a or _b (and it is not here), go there (S4, W4: right behind it). No argument: the loop's state.
function mp_lab_npc_hop(_a, _b, _frames, _n, _npc) {
    var _h = global[$ "mp_lab_hop"];
    if _a == undefined {
        return (_h == undefined) ? { running: false } : { running: _h.left > 0, left: _h.left, done: _h.done, skipped: _h.skip, error: _h.err };
    }
    global.mp_lab_hop = undefined;
    var _la = is_real(_a) ? _a : try_string_to_location_id(string(_a));
    var _lb = is_real(_b) ? _b : try_string_to_location_id(string(_b));
    if _la == undefined || _lb == undefined { return { running: false, error: "unknown room" }; }
    var _ni = (_npc == undefined) ? -1 : (is_real(_npc) ? _npc : string_to_npc_id(string(_npc)));
    // driven by mp_boot's frame (time_source_* does not exist in this game's runtime, lab 06.12.2026)
    global.mp_lab_hop = { a: _la, b: _lb, every: max(1, _frames ?? 180), left: _n ?? 10, done: 0, skip: 0, err: "", t: 0,
        npc: _ni, nloc: (_ni >= 0) ? NPCS[_ni].location_position.location_id : -1 };
    return mp_lab_npc_hop();
}

function mp_lab_npc_hop_frame() {
    var _h = global[$ "mp_lab_hop"];
    if _h == undefined || _h.left <= 0 { return; }
    try {
        var _to = -1;
        if _h.npc >= 0 {
            var _loc = NPCS[_h.npc].location_position.location_id;
            if _loc != _h.nloc && (_loc == _h.a || _loc == _h.b) && _loc != CURRENT_LOCATION_ID { _to = _loc; }
            _h.nloc = _loc;
        } else if ++_h.t >= _h.every {
            _h.t = 0;
            _to = (CURRENT_LOCATION_ID == _h.a) ? _h.b : _h.a;
        }
        if _to < 0 { return; }
        // never during a scene (crashes by itself), nor during the 2:00 pass-out (a console room for her new day, S8 round 3)
        if TAXI.is_traveling() || !instance_exists(obj_ari) || mp_scene_id() != "" || mp_asleep() { _h.skip++; return; }
        goto_location_id(_to, true);
        _h.done++;
        _h.left--;
    } catch (_e) { _h.err = string(_e); _h.left = 0; }
}

// P4 interval test: set the sync interval (frames between ticks) like the Co-op tab does. Writes the config; set 3 again afterwards.
function mp_lab_interval(_n) {
    mt_apply_interval(string(_n));
    return { interval: mt_sync_interval() };
}

// Crash-save lab (CS1-CS5): "dry" runs the emergency save now and returns its log text; "crash" raises an unhandled error from
// a ghost's step event one frame later. Lab only.
function mp_lab_crash(_kind = "dry") {
    if (_kind == "dry") { return mp_emergency_save(); }
    if (_kind == "savefail") { // CS4: one saved room's grid missing, so save_game throws partway; the grid comes back after
        var _i = -1;
        for (var _k = 0; _k < LocationId.LEN; _k++) {
            if (_k != CURRENT_LOCATION_ID && LOCATIONS[_k].serializable != false && GRIDS[_k] != undefined) { _i = _k; break; }
        }
        if (_i < 0) { return "no grid to break"; }
        var _keep = GRIDS[_i];
        GRIDS[_i] = undefined;
        var _msg = mp_emergency_save();
        GRIDS[_i] = _keep;
        return _msg;
    }
    var _g = instance_create_depth(0, 0, 0, obj_mp_ghost); // its next step event throws (no emitter), outside MMAPI's try/catch like a game error
    _g.bark_emitter = undefined;
    return "crash armed";
}

// Regular saves into a scratch slot, one time in ms each (the save acceptance: the emergency code must add under 5 ms). Lab only.
function mp_lab_savetime(_n) {
    var _p = exact_save_path(Game.unique_identifier, true, 1000000009);
    var _ts = [];
    for (var _i = 0; _i < _n; _i++) {
        var _t = get_timer();
        save_game(_p);
        array_push(_ts, (get_timer() - _t) / 1000);
    }
    file_delete(_p);
    return _ts;
}

// Back to the title screen the way the settings menu does it (SettingsMenu.gml:1187).
function mp_lab_to_title() {
    Game.exit_to_menu();
    return "ok";
}

// Host address and invite code as the Co-op tab fields set them.
function mp_lab_conn(_ip, _code) {
    mt_apply_ip(_ip);
    mt_apply_join_code(_code);
    return { ip: __mt_runtime().host_ip, code: __mt_runtime().join_code };
}

// Robustness lab (B1, B2, B21, SD2): drop _n of an item at the player's feet the game's way (isp events on the partner),
// queue _n inert events that apply nowhere (loc -1) to push older ones out of the 320-entry list,
// one event without its damage field, and a ghost whose puppet is gone for one draw.
// A cosmetic or scroll without its data (inner_item) makes obj_item.setup throw (LiveItem.get_ui_icon) after the instance exists: the half-built stack then
// kills the game in its next step (missing field started_in_collision). The helpers below refuse such a bare item.
function mp_lab_bare_item(_id) { return _id == ItemId.Cosmetic || _id == ItemId.AnimalCosmetic || _id == ItemId.PetCosmetic || _id == ItemId.RecipeScroll || _id == ItemId.CraftingScroll; }
function mp_lab_drop(_name, _n, _dx) {
    if mp_lab_bare_item(string_to_item_id(_name)) { return "refused: " + _name + " needs its item data"; }
    repeat (_n) { drop_item(string_to_item_id(_name), obj_ari.x + (_dx ?? 120), obj_ari.y + 24); } // out of pick-up reach
    return mp_lab_ground(_name);
}
// Lab: the ground of location _loc without being there: units of _name in the stored list (plus the live stacks when this
// is the current room), and each stored entry as "entry-id|list-id xcell xN".
function mp_lab_lost(_loc, _name, _dyn = undefined) { // _dyn: a dynamic grid (stable interior) instead of GRIDS[_loc]
    var _id = string_to_item_id(_name);
    var _g = (_dyn == undefined) ? GRIDS[_loc] : DYNAMIC_GRIDS.get(_dyn);
    if _g == undefined { return "no grid"; }
    var _n = 0, _desc = [];
    for (var _j = 0; _j < _g.lost_items.count(); _j++) {
        var _e = _g.lost_items.get(_j);
        var _u = 0;
        for (var _k = 0; _k < _e.items.count(); _k++) { if _e.items.get(_k).item_id == _id { _u += 1; } }
        _n += _u;
        array_push(_desc, string(_e[$ "mp_gid"]) + "|" + string(_e.items[$ "mp_gid"]) + " x" + string(floor(_e.x)) + " n" + string(_u));
    }
    var _live = 0;
    if CURRENT_LOCATION_ID == _loc && (_dyn == undefined || CURRENT_DYN_INDEX == _dyn) { with obj_item { for (var _i = 0; _i < self.items.count(); _i++) { if self.items.get(_i).item_id == _id { _live += 1; } } } }
    return { stored: _n, live: _live, e: _desc };
}
// Lab: throw one _name from the player's feet so that it lands on the absolute spot _fx,_fy (a throw with a known landing cell).
function mp_lab_fly(_name, _fx, _fy) {
    if mp_lab_bare_item(string_to_item_id(_name)) { return "refused: " + _name + " needs its item data"; }
    var _inst = instance_create_layer(obj_ari.x, obj_ari.y, "Instances", obj_item);
    _inst.final_x = _fx;
    _inst.final_y = _fy;
    _inst.wait_time = -300; // the long lerp must not end in the thrower's magnet
    _inst.setup(List(new LiveItem(string_to_item_id(_name))));
    return [obj_ari.x, obj_ari.y, _fx, _fy];
}
// Own pet and partner pet puppets in this room: place, look and the day plan (pets559).
function mp_lab_pets() {
    var _out = { loc: CURRENT_LOCATION_ID, clk: CLOCK.time, own: undefined, plan: undefined, puppets: [] };
    if PET != undefined && PET.unlocked() { _out.plan = [PET.variant, PET.location_id, PET.management, PET.job_active, PET.has_been_pat, PET.has_eaten]; }
    with obj_pet { _out.own = [round(self.x), round(self.y), self.visible]; }
    with obj_mp_pet { array_push(_out.puppets, [round(self.x), round(self.y), self.visible, self.mp_pet.variant, self.mp_peer]); }
    return _out;
}

// Put the own pet on a spot (both games' pets on one native spot: bed, dish, job post, door).
function mp_lab_pet_put(_x, _y) {
    with obj_pet { self.x = _x; self.y = _y; }
    return mp_lab_pets();
}

function mp_lab_clock_stop(_stop, _set = undefined) {
    CLOCK.time_stopped = bool(_stop); // a long test round must not run into the 2 am day end
    if (_set != undefined) { CLOCK.time = int64(_set); }
    return [CLOCK.time_stopped, CLOCK.time];
}
function mp_lab_gids() {
    var _out = [];
    with (obj_item) { array_push(_out, string(self[$ "mp_gid"]) + " id" + string(id) + " " + mp_item_gid(self) + " x" + string(self.x) + " y" + string(self.y) + " fx" + string(self.final_x) + " fy" + string(self.final_y) + " mv" + string(self.move_x || self.move_y) + " ch" + string(self.lerping_to_player) + " w" + string(self.wait_time)); }
    return _out;
}
function mp_lab_ev_spam(_n) {
    repeat (_n) { mp_emit_event({ k: "lab", loc: -1 }); }
    return global.mp_ev_seq;
}
function mp_lab_bad_event() {
    // the nearest node with hitpoints (rock, tree), so the partner's handler reaches the missing dmg field
    var _cx = floor(obj_ari.x / 8), _cy = floor(obj_ari.y / 8);
    for (var _r = 0; _r <= 30; _r++) {
        for (var _dy = -_r; _dy <= _r; _dy++) {
            for (var _dx = -_r; _dx <= _r; _dx++) {
                var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
                if _ni == undefined || GRID.node_object_id[_ni] == undefined { continue; }
                var _n = GRID.node_parent[_ni];
                if _n == undefined || _n[$ "hitpoints"] == undefined { continue; }
                mp_emit_event({ k: "hit", cx: _cx + _dx, cy: _cy + _dy, oid: _n.object_id });
                return { s: global.mp_ev_seq, cx: _cx + _dx, cy: _cy + _dy };
            }
        }
    }
    return "no node with hitpoints";
}
function mp_lab_ghost_par() {
    with (obj_mp_ghost) {
        // A stand-in puppet that passes the step through and fails the next draw once, then puts the real one back.
        self.par = {
            o: self.par, g: id,
            animate:          function(_s) { self.o.animate(_s); },
            set_cardinal:     function(_c) { self.o.set_cardinal(_c); },
            set_animation:    function(_a) { self.o.set_animation(_a); },
            base_animation:   function() { return self.o.base_animation(); },
            render_offscreen: function() { self.o.render_offscreen(); self.g.par = self.o; throw "lab: ghost draw error"; },
            draw:             function(_x, _y, _d) { self.g.par = self.o; throw "lab: ghost draw error"; },
        };
    }
    return instance_number(obj_mp_ghost);
}

// Pretend to run another mod version ("" = the real one), to test the version notice without a second build.
function mp_lab_fake_version(_v) {
    global.mp_lab_mv = (string(_v) == "") ? undefined : string(_v);
    return global.mp_lab_mv;
}

// Behave like a build from before the turn-in box delta (no "tibd" in the state, p_tibd unknown): the older-partner case.
function mp_lab_tibd(_on) {
    global.mp_lab_notibd = !(_on == true || string(_on) == "true" || string(_on) == "1");
    return mp_tibd_mine();
}

// Shim channel (docs/PLAN-V6-NETCODE.md section 3, native/common/channel.h): the slot MOMI_MP_IN holds SEP proto|seq|drop|count, then
// count times SEP message. SEP (0x1e) is the first character, so GML takes it from the slot and needs no literal.
function mp_lab_slot(_s) {
    var _r = { ok: false, proto: -1, seq: -1, drop: -1, count: -1, msgs: [] };
    if (string_length(_s) < 2) { return _r; }
    var _sep = string_char_at(_s, 1);
    var _rest = string_delete(_s, 1, 1);
    var _parts = [];
    var _p = string_pos(_sep, _rest);
    while (_p > 0) {
        array_push(_parts, string_copy(_rest, 1, _p - 1));
        _rest = string_delete(_rest, 1, _p);
        _p = string_pos(_sep, _rest);
    }
    array_push(_parts, _rest);
    var _h = _parts[0];
    var _f = [];
    _p = string_pos("|", _h);
    while (_p > 0) { array_push(_f, real(string_copy(_h, 1, _p - 1))); _h = string_delete(_h, 1, _p); _p = string_pos("|", _h); }
    array_push(_f, real(_h));
    if (array_length(_f) != 4) { return _r; }
    _r.proto = _f[0]; _r.seq = _f[1]; _r.drop = _f[2]; _r.count = _f[3];
    for (var _i = 1; _i < array_length(_parts); _i++) { array_push(_r.msgs, _parts[_i]); }
    _r.ok = (array_length(_r.msgs) == _r.count);
    return _r;
}

// P1 game test of the shim (plan section 8, measurement list in section 9): shim_state, slot before the first call, echo with nonce,
// return value, crash marker gone after the echo, three messages in one slot, message limit _limit (default 65 524 B, Linux; pass
// 32700 for the Windows proxy), then _n echo round trips of _bytes (default 20000) with times in us for send
// (steam_unlock_achievement), read (environment_get_variable) and parse. Without the shim nothing but the one echo reaches Steam.
function mp_lab_shim_io(_n, _bytes, _limit) {
    var _count = max(1, floor(_n));
    var _size = (_bytes == undefined) ? 20000 : max(0, floor(_bytes));
    var _max = clamp((_limit == undefined) ? 65524 : floor(_limit), 6, 65524) - 6;   // "!echo " counts towards the limit
    var _dir = CONFIG_DIRECTORY + "/momi_mp";
    var _r = { state: "", slot_before: "", ret: undefined, echo: false, proto: -1, marker_after_echo: undefined, multi: false,
               limit_ok: false, limit_drop: false, sent: 0, received: 0, mismatched: 0, us_send: 0, us_send_max: 0, us_read: 0,
               us_read_max: 0, us_parse: 0, us_parse_max: 0, ms_total: 0, seq: -1, drop: -1, error: "" };
    try {
        if (file_exists(_dir + "/shim_state")) { _r.state = string_trim(read_text_file(_dir + "/shim_state")); }
        _r.slot_before = string(environment_get_variable("MOMI_MP_IN"));
        var _nonce = "n" + string(get_timer());
        _r.ret = steam_unlock_achievement("mp|io|!echo " + _nonce);
        var _v = mp_lab_slot(environment_get_variable("MOMI_MP_IN"));
        _r.proto = _v.proto;
        _r.echo = _v.ok && _v.count == 1 && _v.msgs[0] == _nonce;
        _r.marker_after_echo = file_exists(_dir + "/shim.starting");
        if (!_r.echo) { _r.error = "no echo: see state (no file = shim not loaded, init != 0 = Steam not running)"; }
        else {
            var _sep = string_char_at(environment_get_variable("MOMI_MP_IN"), 1);
            steam_unlock_achievement("mp|io|!echo a" + _sep + "bb" + _sep + "ccc");
            _v = mp_lab_slot(environment_get_variable("MOMI_MP_IN"));
            _r.multi = _v.ok && _v.count == 3 && _v.msgs[0] == "a" && _v.msgs[1] == "bb" && _v.msgs[2] == "ccc";
            var _big = "k";
            while (string_length(_big) < _max) { _big += _big; }
            _big = string_copy(_big, 1, _max);
            steam_unlock_achievement("mp|io|!echo " + _big);
            _v = mp_lab_slot(environment_get_variable("MOMI_MP_IN"));
            var _d0 = _v.drop;
            _r.limit_ok = _v.ok && _v.count == 1 && string_length(_v.msgs[0]) == _max;
            steam_unlock_achievement("mp|io|!echo " + _big + "k");
            _v = mp_lab_slot(environment_get_variable("MOMI_MP_IN"));
            _r.limit_drop = _v.ok && _v.count == 0 && _v.drop == _d0 + 1;
            var _pay = "x";
            while (string_length(_pay) < _size) { _pay += _pay; }
            _pay = string_copy(_pay, 1, _size);
            var _t0 = current_time();
            for (var _i = 0; _i < _count; _i++) {
                var _msg = string(_i) + ":" + _pay;
                var _t1 = get_timer();
                steam_unlock_achievement("mp|io|!echo " + _msg);
                var _t2 = get_timer();
                var _s = environment_get_variable("MOMI_MP_IN");
                var _t3 = get_timer();
                _v = mp_lab_slot(_s);
                var _t4 = get_timer();
                _r.sent += 1;
                if (_v.ok && _v.count == 1 && _v.msgs[0] == _msg) { _r.received += 1; } else { _r.mismatched += 1; }
                _r.us_send += _t2 - _t1; if (_t2 - _t1 > _r.us_send_max) { _r.us_send_max = _t2 - _t1; }
                _r.us_read += _t3 - _t2; if (_t3 - _t2 > _r.us_read_max) { _r.us_read_max = _t3 - _t2; }
                _r.us_parse += _t4 - _t3; if (_t4 - _t3 > _r.us_parse_max) { _r.us_parse_max = _t4 - _t3; }
            }
            _r.ms_total = current_time() - _t0;
            _r.us_send /= _count; _r.us_read /= _count; _r.us_parse /= _count;
            _r.seq = _v.seq; _r.drop = _v.drop;
        }
    } catch (_e) { _r.error = string(_e); }
    mmapi_log_info(MT_MOD, "shim io " + string(_count) + "x" + string(_size) + " B: " + json_stringify(_r));
    mmapi_log_flush(MT_MOD);
    return _r;
}

// Step 0 of the v6 plan: with mp_lab_shim_mirror(true) every sync tick also runs the shim path on the real payload, next to the file
// channel: mp_out_commit sends "mp|io|!echo <out.json text>", a tick without a write sends an empty "mp|io|", then the slot is read and
// split. Figures per kind as [sum us, count, max us]: sj send with json, se empty send, rd environment_get_variable, sp split (mp_lab_slot),
// ss split with string_split, by bytes.
function mp_lab_mirror_io(_json) {
    var _m = global.mp_lab_mirror;
    if (_json == undefined && _m.wrote) { _m.wrote = false; return; } // this tick already went through mp_out_commit
    var _t0 = get_timer();
    steam_unlock_achievement((_json == undefined) ? "mp|io|" : "mp|io|!echo " + _json);
    var _t1 = get_timer();
    var _s = environment_get_variable("MOMI_MP_IN");
    var _t2 = get_timer();
    var _v = mp_lab_slot(_s);
    var _t3 = get_timer();
    var _a = string_split(_s, string_char_at(_s, 1)); // the cheaper split a product would use: ["", "proto|seq|drop|count", msg...]
    var _sq = real(string_split(_a[1], "|")[1]);
    var _t4 = get_timer();
    var _k = (_json == undefined) ? "se" : "sj";
    var _add = function(_m, _k, _v) { var _e = _m[$ _k] ?? [0, 0, 0]; _e[0] += _v; _e[1]++; _e[2] = max(_e[2], _v); _m[$ _k] = _e; };
    _add(_m, _k, _t1 - _t0);
    _add(_m, "rd", _t2 - _t1);
    _add(_m, "sp", _t3 - _t2);
    _add(_m, "ss", _t4 - _t3);
    if (_sq != _v.seq || array_length(_a) != _v.count + 2) { _m.bad_ss++; }
    if (_json != undefined) {
        _add(_m, "by", string_byte_length(_json));
        _m.wrote = true;
        if (!(_v.ok && _v.count == 1 && _v.msgs[0] == _json)) { _m.bad++; }
    } else if (!_v.ok) { _m.bad++; }
    _m.seq = _v.seq; _m.drop = _v.drop;
}

// Switch the mirror on (true: fresh figures) or off (false); returns the figures gathered so far.
function mp_lab_shim_mirror(_on) {
    var _old = global[$ "mp_lab_mirror"];
    global.mp_lab_mirror = (_on == true) ? { wrote: false, bad: 0, bad_ss: 0, seq: -1, drop: -1, t0: current_time() } : undefined;
    if (_old != undefined) { _old.ms = current_time() - _old.t0; }
    return _old;
}

// S16b: round trip of a ping through both games' channels and net parts. This game puts "lrt" (ping id) into its state, the partner
// with the helper on answers "lre" = that id in its next state, the time from our write to the answer is one sample in ms. Both games
// call mp_lab_chan_rtt (_n = samples to take here, 0 = only answer); every new ping or answer makes the state due at once.
function mp_lab_chan_rtt(_n) {
    global.mp_lab_rtt = { n: max(0, floor(_n ?? 0)), id: 0, t: 0, seen: -1, ms: [] };
    return { chan: mp_chan_mode(false), why: mp_chan().why };
}
function mp_lab_rtt_out(_s) {
    var _r = global.mp_lab_rtt;
    if (_r.n > 0 && _r.t == 0) { _r.id += 1; _r.t = get_timer(); }
    if (_r.t > 0) { _s.lrt = _r.id; }
    if (_r.seen >= 0) { _s.lre = _r.seen; }
}
function mp_lab_rtt_in(_p) {
    var _r = global.mp_lab_rtt;
    var _q = _p[$ "lrt"];
    if (_q != undefined && _q != _r.seen) { _r.seen = _q; __mt_runtime().out_sig = undefined; }
    if (_r.t > 0 && _p[$ "lre"] == _r.id) {
        array_push(_r.ms, (get_timer() - _r.t) / 1000);
        _r.t = 0;
        _r.n -= 1;
        __mt_runtime().out_sig = undefined;
    }
}
// Address and join code like the Co-op tab sets them (a save's sidecar may hold old ones): the lab's in-game net parts meet on them.
function mp_lab_join_at(_ip, _code) { mt_apply_ip(_ip); mt_apply_join_code(_code); var _rt = __mt_runtime(); return string(_rt.host_ip) + " " + string(_rt.join_code); }
// S16b lab case "fallback while running": what mp_chan_fall does when the slot breaks, without breaking it.
function mp_lab_chan_fall() { mp_chan_fall(mp_chan(), "lab: forced"); return mp_chan_mode(false); }
// The samples so far, the channel and why (mp_chan), the channel's bad message count.
function mp_lab_chan_rtt_get() {
    var _r = global[$ "mp_lab_rtt"];
    return { left: (_r == undefined) ? -1 : _r.n, ms: (_r == undefined) ? [] : _r.ms, chan: mp_chan_mode(false), why: mp_chan().why, bad: mp_chan().bad };
}

// Report another extension id to the partner ("" = a build without the extension, "real" = back to the true one).
function mp_lab_ext_fake(_v) { global.mp_lab_ext = (_v == undefined || string(_v) == "real") ? undefined : string(_v); return mp_ext_id(); }

function mp_lab_register() {
    try {
        mmapi_debug_register_fn("mp_lab_fh_on", mp_lab_fh_on, { description: "S49: switch the config key farmhand (true/false)" });
        mmapi_debug_register_fn("mp_lab_fh_dump", mp_lab_fh_dump, { description: "S49: write this player's figure to a path, sizes per section" });
        mmapi_debug_register_fn("mp_lab_fh_same", mp_lab_fh_same, { description: "S49: which sections equal the figure in a file (skip list as 2nd arg)" });
        mmapi_debug_register_fn("mp_lab_fh_check", mp_lab_fh_check, { description: "S49: check a figure file as the host would" });
        mmapi_debug_register_fn("mp_lab_fh_apply", mp_lab_fh_apply, { description: "S49: set the figure in a file on this player" });
        mmapi_debug_register_fn("mp_lab_fh_stage", mp_lab_fh_stage, { description: "S49: stand-in for the transport: store a figure file as hers (path, client id, save true/false)" });
        mmapi_debug_register_fn("mp_lab_fh_state", mp_lab_fh_state, { description: "S49: figure store, state of the loaded save, last write time" });
        mmapi_debug_register_fn("mp_lab_fh_perturb", mp_lab_fh_perturb, { description: "S49: change name, bag, skill, flags (round trip test)" });
        mmapi_debug_register_fn("mp_lab_fh_settle", mp_lab_fh_settle, { description: "S49: pending choice of the figure generation; arg true runs it" });
        mmapi_debug_register_fn("mp_lab_fh_fp", mp_lab_fh_fp, { description: "S49: this world fingerprint {wcal, wclk}" });
        mmapi_debug_register_fn("mp_lab_fh_forge", mp_lab_fh_forge, { description: "S49: check a figure file after a forgery (members, itemkey, bag0, bag11, armor3, mail, slotstr, namebad)" });
        mmapi_debug_register_fn("mp_lab_fh_feed", mp_lab_fh_feed, { description: "S49: hand a farmhand part to the world apply (path, seen, state, ep, forge kind)" });
        mmapi_debug_register_fn("mp_lab_fh_reset", mp_lab_fh_reset_lab, { description: "S49: mt_fh_reset as the title does" });
        mp_lab_fh2_register(); // S49-2a: her figure on its way to the host (MpLabFh2.gml)
        mp_lab_npc2_register(); // S33a: villager sync review helpers (MpLabNpc2.gml)
        mp_lab_grid_register(); // S24a: grid hooks and the cross-check (MpLabGrid.gml)
        mmapi_debug_register_fn("mp_lab_ext_fake", mp_lab_ext_fake, { description: "report another ext to the partner (\"\" = none, \"real\" = back)" });
        mp_xf_lab_register();
        mp_xl_lab_register();
        mmapi_debug_register_fn("mp_lab_clk", mp_lab_clk, { description: "clock trace: arg on / off / take (steps back, largest step, longest frame)" });
        mmapi_debug_register_fn("mp_lab_prof", mp_lab_prof, { description: "per-job cost profile: arg on / off / take (returns [avg us, max us, count, total ms] per job and resets)" });
        mmapi_debug_register_fn("mp_lab_savetime", mp_lab_savetime, { description: "n regular saves into a scratch slot, ms each (lab only)" });
        mmapi_debug_register_fn("mp_lab_crash", mp_lab_crash, { description: "crash-save test: dry (emergency save now), savefail (save_game throws partway) or crash (unhandled error next frame)" });
        mmapi_debug_register_fn("mp_lab_interval", mp_lab_interval, { description: "set the sync interval in frames (lab test, writes the config)" });
        mmapi_debug_register_fn("mp_lab_ghost_rec", mp_lab_ghost_rec, { description: "per-frame partner ghost record (true starts, false stops and returns numbers)" });
        mmapi_debug_register_fn("mp_lab_fact_write", mp_lab_fact_write, { description: "write a world fact: t2r (hooked), native (no hook), conv (native plus conversation-finished hook)" });
        mmapi_debug_register_fn("mp_lab_probe", mp_lab_probe, { description: "instant-sync hook counters (arg true resets)" });
        mmapi_debug_register_fn("mp_lab_legacy", mp_lab_legacy, { description: "take-over of the 4.x data: role, adopted, which files exist" });
        mmapi_debug_register_fn("mp_lab_conn", mp_lab_conn, { description: "set host IP and join code like the Co-op tab" });
        mmapi_debug_register_fn("mp_lab_fake_version", mp_lab_fake_version, { description: "send another mod version to the partner" });
        mmapi_debug_register_fn("mp_lab_use", mp_lab_use, { description: "use toolbar slot on a nearby cell" });
        mmapi_debug_register_fn("mp_lab_bush", mp_lab_bush, { description: "berry bushes: list / info / ripe / pick at a top-left cell of a location" });
        mmapi_debug_register_fn("mp_lab_goto", mp_lab_goto, { description: "go to a location id (lab shortcut)" });
        mmapi_debug_register_fn("mp_lab_clock_jump", mp_lab_clock_jump, { description: "clock jump <hour 0-26> <minute> like the console" });
        mmapi_debug_register_fn("mp_lab_shop", mp_lab_shop, { description: "open a store menu by name (hayden, merri, ...)" });
        mmapi_debug_register_fn("mp_lab_mine_enter", mp_lab_mine_enter, { description: "enter the mines dungeon" });
        mmapi_debug_register_fn("mp_lab_monster", mp_lab_monster, { description: "spawn a monster (bat_blue, ...) at the player" });
        mmapi_debug_register_fn("mp_lab_god", mp_lab_god, { description: "invulnerable on/off" });
        mmapi_debug_register_fn("mp_lab_goto_name", mp_lab_goto_name, { description: "go to a named place: farm, town, beach, mines, eastern_road, home, inn (dungeon: only mp_lab_at; enter it with mp_lab_mine_enter)" });
        mmapi_debug_register_fn("mp_lab_at", mp_lab_at, { description: "are we in the named place (see mp_lab_goto_name)" });
        mmapi_debug_register_fn("mp_lab_map_hubs", mp_lab_map_hubs, { description: "S35: hubs of every map page with names" });
        mmapi_debug_register_fn("mp_lab_map_list", mp_lab_map_list, { description: "S35: place list of the open map: state, rows with centres, highlight, node count" });
        mmapi_debug_register_fn("mp_lab_map_pad", mp_lab_map_pad, { description: "S35: pad path without a pad: toggle, key, focus, unfocus, tap N, page N, down, up, gamepad, kbm" });
        mmapi_debug_register_fn("mp_lab_text_w", mp_lab_text_w, { description: "S35: width of a text in the UI font, tab icon width of a page" });
        mmapi_debug_register_fn("mp_lab_map_pins", mp_lab_map_pins, { description: "S35: pins per hub and tab colours of the open map (S34 regression)" });
        mmapi_debug_register_fn("mp_lab_map_cost", mp_lab_map_cost, { description: "S35: microseconds to read the entries, build the list, run one think" });
        mmapi_debug_register_fn("mp_lab_map_places", mp_lab_map_places, { description: "S35: every named location with its page, hub and list row (from LOCATIONS and MAP_HUBS)" });
        mmapi_debug_register_fn("mp_lab_map_slots", mp_lab_map_slots, { description: "S35: positions of the icons of a hub of the shown page, the list's arrow left out" });
        mmapi_debug_register_fn("mp_lab_nodes", mp_lab_nodes, { description: "S35: node count of the whole UI" });
        mmapi_debug_register_fn("mp_lab_map_switch", mp_lab_map_switch, { description: "S35: set a key of the running mod config (not saved)" });
        mmapi_debug_register_fn("mp_lab_map_geo", mp_lab_map_geo, { description: "S35: GUI rectangles of the map pieces and hubs (map open)" });
        mmapi_debug_register_fn("mp_lab_ver", mp_lab_ver, { description: "mod version and the progress error counters" });
        mmapi_debug_register_fn("mp_lab_find_field", mp_lab_find_field, { description: "stand where most tiles within r can be hoed" });
        mmapi_debug_register_fn("mp_lab_crops_near", mp_lab_crops_near, { description: "crops within r tiles of the player" });
        mmapi_debug_register_fn("mp_lab_tool_cycle", mp_lab_tool_cycle, { description: "water, ripen, harvest, hoe and sow one nearby tile; true if a crop stands there after" });
        mmapi_debug_register_fn("mp_lab_crop_ripe", mp_lab_crop_ripe, { description: "grow the crop on a nearby tile to its last stage" });
        mmapi_debug_register_fn("mp_lab_interact", mp_lab_interact, { description: "interact with the object on a nearby tile" });
        mmapi_debug_register_fn("mp_lab_hit", mp_lab_hit, { description: "one chop/pick/slash hit on a nearby tile" });
        mmapi_debug_register_fn("mp_lab_info", mp_lab_info, { description: "cell contents" });
        mmapi_debug_register_fn("mp_lab_where", mp_lab_where, { description: "player location and cell" });
        mmapi_debug_register_fn("mp_lab_find_hoe", mp_lab_find_hoe, { description: "nearest tillable tile offset" });
        mmapi_debug_register_fn("mp_lab_find_chest", mp_lab_find_chest, { description: "nearest chest cell" });
        mmapi_debug_register_fn("mp_lab_chest_set", mp_lab_chest_set, { description: "set a chest slot" });
        mmapi_debug_register_fn("mp_lab_chest_move", mp_lab_chest_move, { description: "chest lock: move items between bag and a chest slot" });
        mmapi_debug_register_fn("mp_lab_chest_open", mp_lab_chest_open, { description: "chest lock: open a chest as the player does" });
        mmapi_debug_register_fn("mp_lab_chest_lock", mp_lab_chest_lock, { description: "chest lock: our ch, the partner's, the open storage menu" });
        mmapi_debug_register_fn("mp_lab_ichests", mp_lab_ichests, { description: "chests in unsaved rooms: standing, pending, kept, saved" });
        mmapi_debug_register_fn("mp_lab_chest_get", mp_lab_chest_get, { description: "chest contents" });
        mmapi_debug_register_fn("mp_lab_hearts", mp_lab_hearts, { description: "add/read NPC heart points" });
        mmapi_debug_register_fn("mp_lab_count", mp_lab_count, { description: "count of an item in the inventory" });
        mmapi_debug_register_fn("mp_lab_story", mp_lab_story, { description: "scene/quest/spell/requirement state" });
        mmapi_debug_register_fn("mp_lab_read_letter", mp_lab_read_letter, { description: "read an inbox letter like a tap" });
        mmapi_debug_register_fn("mp_lab_qturn", mp_lab_qturn, { description: "turn in a quest like the NPC popup" });
        mmapi_debug_register_fn("mp_lab_fill", mp_lab_fill, { description: "fill the free inventory slots with one item" });
        mmapi_debug_register_fn("mp_lab_unfill", mp_lab_unfill, { description: "remove n of an item from the bag" });
        mmapi_debug_register_fn("mp_lab_box", mp_lab_box, { description: "fill/read a quest turn-in box" });
        mmapi_debug_register_fn("mp_lab_tibd", mp_lab_tibd, { description: "turn-in box delta on/off (off: act like an older build)" });
        mmapi_debug_register_fn("mp_lab_box_put", mp_lab_box_put, { description: "move items between the bag and a quest turn-in box (negative: back to the bag)" });
        mmapi_debug_register_fn("mp_lab_museum", mp_lab_museum, { description: "museum state of an item" });
        mmapi_debug_register_fn("mp_lab_board", mp_lab_board, { description: "request board menu: open / list / pick <quest>" });
        mmapi_debug_register_fn("mp_lab_museum_basket", mp_lab_museum_basket, { description: "put an item into the museum basket" });
        mmapi_debug_register_fn("mp_lab_ftrap", mp_lab_ftrap, { description: "fish trap: rarity baits, clear empties, empty arg reads" });
        mmapi_debug_register_fn("mp_lab_museum_donate", mp_lab_museum_donate, { description: "press Donate in the museum menu" });
        mmapi_debug_register_fn("mp_lab_seal", mp_lab_seal, { description: "add to/read a seal offering" });
        mmapi_debug_register_fn("mp_lab_seal_offer", mp_lab_seal_offer, { description: "offer at the seal tablet here (lab)" });
        mmapi_debug_register_fn("mp_lab_scene", mp_lab_scene, { description: "scene history, fact and seal rewards" });
        mmapi_debug_register_fn("mp_lab_unsee", mp_lab_unsee, { description: "forget a played scene (lab)" });
        mmapi_debug_register_fn("mp_lab_intro", mp_lab_intro, { description: "scene lockstep, gate and hold state" });
        mmapi_debug_register_fn("mp_lab_scene_names", mp_lab_scene_names, { description: "scene ids that contain a text" });
        mmapi_debug_register_fn("mp_lab_scene_rule", mp_lab_scene_rule, { description: "scene_solo rule (host sets it): on, off or read" });
        mmapi_debug_register_fn("mp_lab_lobby", mp_lab_lobby, { description: "S51: rules that hold here, own and copied, automaton, block sent, partner block raw and read" });
        mmapi_debug_register_fn("mp_lab_chat", mp_lab_chat, { description: "S52 chat: send <text> | raw <text> | long <n> | ctl | flood <n> | fill <n> | glyphs | wrap <text> | probe | close | read <marker>" });
        mmapi_debug_register_fn("mp_lab_lobby_do", mp_lab_lobby_do, { description: "S51: rule <key> <value> | noblock <bool> | fake <json> | title <host|join|off> | nofilter <bool> | clear" });
        mmapi_debug_register_fn("mp_lab_qtarget", mp_lab_qtarget, { description: "location a quest cutscene target points at (-7777 held)" });
        mmapi_debug_register_fn("mp_lab_ghost", mp_lab_ghost, { description: "partner ghost position and scene pairing" });
        mmapi_debug_register_fn("mp_lab_presence", mp_lab_presence, { description: "presence state: connection, toasts, name tag, pending leave" });
        mmapi_debug_register_fn("mp_lab_trigger", mp_lab_trigger, { description: "arm a scene trigger on the player" });
        mmapi_debug_register_fn("mp_lab_gate", mp_lab_gate, { description: "what the scene gate says for a scene right now (read only)" });
        mmapi_debug_register_fn("mp_lab_due", mp_lab_due, { description: "ask for a scene like a talk or seal (arg 2 'direct': like a key door); waits as a due scene" });
        mmapi_debug_register_fn("mp_lab_due_clear", mp_lab_due_clear, { description: "forget all due scenes" });
        mmapi_debug_register_fn("mp_lab_qc", mp_lab_qc, { description: "counted quest requirements (own counter, needed, left); arg 2 adds to the own counter" });
        mmapi_debug_register_fn("mp_lab_qc_ev", mp_lab_qc_ev, { description: "feed a p_qc event (q, st, key, d, left; -999999 = leave out) into the apply path" });
        mmapi_debug_register_fn("mp_lab_qturnin", mp_lab_qturnin, { description: "turn in a quest's running stage like the game (requirements must be met)" });
        mmapi_debug_register_fn("mp_lab_qg_ev", mp_lab_qg_ev, { description: "feed a p_qg stage event with the stage as given" });
        mmapi_debug_register_fn("mp_lab_qstat", mp_lab_qstat, { description: "where a quest stands (active, stage, done) and the purse" });
        mmapi_debug_register_fn("mp_lab_qtake", mp_lab_qtake, { description: "accept a quest like the board button does (crown request sets the cooldown to 7); arg 2 >= 0 first sets the cooldown" });
        mmapi_debug_register_fn("mp_lab_cc", mp_lab_cc, { description: "read the crown cooldown; arg >= 0 sets it first" });
        mmapi_debug_register_fn("mp_lab_qreset", mp_lab_qreset, { description: "lab: take a quest out of the book and zero its facts" });
        mmapi_debug_register_fn("mp_lab_qopen", mp_lab_qopen, { description: "hold a quest's running object like an open turn-in popup does" });
        mmapi_debug_register_fn("mp_lab_qclick", mp_lab_qclick, { description: "press the turn-in button on the held quest object (progress, then its output)" });
        mmapi_debug_register_fn("mp_lab_stable_build", mp_lab_stable_build, { description: "build a stable on the farm" });
        mmapi_debug_register_fn("mp_lab_animal_buy", mp_lab_animal_buy, { description: "adopt an adult into a stable" });
        mmapi_debug_register_fn("mp_lab_animal_do", mp_lab_animal_do, { description: "pet/feed/treat/daycare/sell an animal" });
        mmapi_debug_register_fn("mp_lab_fetus", mp_lab_fetus, { description: "fetus due next day" });
        mmapi_debug_register_fn("mp_lab_animals", mp_lab_animals, { description: "stables, animals, mangers, products" });
        mmapi_debug_register_fn("mp_lab_animal_pose", mp_lab_animal_pose, { description: "host livestock pose packet and joiner position correction" });
        mmapi_debug_register_fn("mp_lab_animal_pet", mp_lab_animal_pet, { description: "pet an animal through its instance" });
        mmapi_debug_register_fn("mp_lab_animal_hold", mp_lab_animal_hold, { description: "pick an animal up (1) or put it down at the player (0)" });
        mmapi_debug_register_fn("mp_lab_bell", mp_lab_bell, { description: "ring the stable bells: 1 out, 0 in" });
        mmapi_debug_register_fn("mp_lab_manger_put", mp_lab_manger_put, { description: "feed into the room's manger" });
        mmapi_debug_register_fn("mp_lab_enter", mp_lab_enter, { description: "enter a stable" });
        mmapi_debug_register_fn("mp_lab_farm", mp_lab_farm, { description: "go to the farm" });
        mmapi_debug_register_fn("mp_lab_items", mp_lab_items, { description: "loose items in the room" });
        mmapi_debug_register_fn("mp_lab_take_item", mp_lab_take_item, { description: "step onto the first loose item" });
        mmapi_debug_register_fn("mp_lab_stacks", mp_lab_stacks, { description: "loose stacks with place, id, count and the time" });
        mmapi_debug_register_fn("mp_lab_throw", mp_lab_throw, { description: "throw n of an item from slot 0 facing dir" });
        mmapi_debug_register_fn("mp_lab_unl", mp_lab_unl, { description: "shared unlocks: has/learn/toggle/free a key" });
        mmapi_debug_register_fn("mp_lab_lamps", mp_lab_lamps, { description: "switchable objects here; i >= 0 switches the i-th" });
        mmapi_debug_register_fn("mp_lab_npc", mp_lab_npc, { description: "NPC hearts, flags, status" });
        mmapi_debug_register_fn("mp_lab_npc_screen", mp_lab_npc_screen, { description: "villagers in the room with screen spot, mouse world spot, name tag on" });
        mmapi_debug_register_fn("mp_lab_npc_near", mp_lab_npc_near, { description: "put a villager of this room dx, dy px from the player" });
        mmapi_debug_register_fn("mp_lab_npc_put", mp_lab_npc_put, { description: "put a villager of this room dx, dy px from the player" });
        mmapi_debug_register_fn("mp_lab_glide_probe", mp_lab_glide_probe, { description: "glide check in this room: a pair with a wall between, or the given pair" });
        mmapi_debug_register_fn("mp_lab_npc_all", mp_lab_npc_all, { description: "all villagers: loc, schedule, arrived, x, y, state, flags (npc sync)" });
        mmapi_debug_register_fn("mp_lab_npcs", mp_lab_npcs, { description: "one villager by name or number in full (npc sync)" });
        mmapi_debug_register_fn("mp_lab_npc_off", mp_lab_npc_off, { description: "npc sync: switch it off like after repeated errors, returns nsy" });
        mmapi_debug_register_fn("mp_lab_npc_stats", mp_lab_npc_stats, { description: "npc sync state and counters" });
        mmapi_debug_register_fn("mp_lab_npt", mp_lab_npt, { description: "send the partner a villager talk begin (1) or end (0)" });
        mmapi_debug_register_fn("mp_lab_npc_check", mp_lab_npc_check, { description: "npc sync checker per frame: on/off/reset, counters (stress test)" });
        mmapi_debug_register_fn("mp_lab_npc_rec", mp_lab_npc_rec, { description: "per-frame villager record: on / off (returns the frames)" });
        mmapi_debug_register_fn("mp_lab_npc_hop", mp_lab_npc_hop, { description: "room-change loop between two rooms, or behind a villager (stress test)" });
        mmapi_debug_register_fn("mp_lab_npc_assume", mp_lab_npc_assume, { description: "npc sync Rust assumptions A1, A3, A4 along a walk (stress test)" });
        mmapi_debug_register_fn("mp_lab_npc_reload", mp_lab_npc_reload, { description: "npc sync Rust assumption A2: reload against schedule swap (stress test)" });
        mmapi_debug_register_fn("mp_lab_gift", mp_lab_gift, { description: "gift an item to an NPC" });
        mmapi_debug_register_fn("mp_lab_talk", mp_lab_talk, { description: "record a daily talk" });
        mmapi_debug_register_fn("mp_lab_propose", mp_lab_propose, { description: "propose to an NPC" });
        mmapi_debug_register_fn("mp_lab_fact", mp_lab_fact, { description: "read a world fact" });
        mmapi_debug_register_fn("mp_lab_storage", mp_lab_storage, { description: "chest registry size and craftable qty" });
        mmapi_debug_register_fn("mp_lab_resync", mp_lab_resync, { description: "joiner: request the host world again" });
        mmapi_debug_register_fn("mp_lab_erase", mp_lab_erase, { description: "erase the object on a cell" });
        mmapi_debug_register_fn("mp_lab_ground", mp_lab_ground, { description: "units of an item on the ground here" });
        mmapi_debug_register_fn("mp_lab_chan_rtt", mp_lab_chan_rtt, { description: "S16b: ping round trips through the channel (n samples, 0 = answer only)" });
        mmapi_debug_register_fn("mp_lab_join_at", mp_lab_join_at, { description: "S16b: host address and join code" });
        mmapi_debug_register_fn("mp_lab_chan_fall", mp_lab_chan_fall, { description: "S16b: fall back to the files now" });
        mmapi_debug_register_fn("mp_lab_chan_rtt_get", mp_lab_chan_rtt_get, { description: "S16b: ping samples in ms, channel in use" });
        mmapi_debug_register_fn("mp_lab_bin", mp_lab_bin, { description: "fill/read shipping bin, value, purse" });
        mmapi_debug_register_fn("mp_lab_bin_add", mp_lab_bin_add, { description: "fill the shipping bin" });
        mmapi_debug_register_fn("mp_lab_blueprint", mp_lab_blueprint, { description: "place the small coop blueprint nearby" });
        mmapi_debug_register_fn("mp_lab_flags", mp_lab_flags, { description: "farm expansion and house state" });
        mmapi_debug_register_fn("mp_lab_house", mp_lab_house, { description: "buy/apply a house change (variant, upgrade, upper, expand, wallpaper, flooring)" });
        mmapi_debug_register_fn("mp_lab_rugs", mp_lab_rugs, { description: "rugs of this room" });
        mmapi_debug_register_fn("mp_lab_rug_erase", mp_lab_rug_erase, { description: "erase the rug on a cell" });
        mmapi_debug_register_fn("mp_lab_table", mp_lab_table, { description: "things on the table at a cell" });
        mmapi_debug_register_fn("mp_lab_table_erase", mp_lab_table_erase, { description: "erase the first thing on a table" });
        mmapi_debug_register_fn("mp_lab_essence", mp_lab_essence, { description: "set/read essence of a nearby machine" });
        mmapi_debug_register_fn("mp_lab_write", mp_lab_write, { description: "write furniture at a cell of this room" });
        mmapi_debug_register_fn("mp_lab_feeder_put", mp_lab_feeder_put, { description: "auto feeder on this room's platform" });
        mmapi_debug_register_fn("mp_lab_feeder_open", mp_lab_feeder_open, { description: "open the auto feeder of this room" });
        mmapi_debug_register_fn("mp_lab_table_put", mp_lab_table_put, { description: "put a thing on the table at a cell" });
        mmapi_debug_register_fn("mp_lab_table_lamp", mp_lab_table_lamp, { description: "switchable things on the table at a cell" });
        mmapi_debug_register_fn("mp_lab_feeder_set", mp_lab_feeder_set, { description: "set/read a slot of the auto feeder of this room" });
        mmapi_debug_register_fn("mp_lab_pause", mp_lab_pause, { description: "W13: pause flags, the host's pz and the indicator kind" });
        mmapi_debug_register_fn("mp_lab_session", mp_lab_session, { description: "session, day and event-stream state" });
        mmapi_debug_register_fn("mp_lab_diag_eval", mp_lab_diag_eval, { description: "diag detection on artificial takes (one string fa,ta,fm,n,base)" });
        mmapi_debug_register_fn("mp_lab_diag", mp_lab_diag, { description: "diag report state" });
        mmapi_debug_register_fn("mp_lab_diag_jobs", mp_lab_diag_jobs, { description: "diag ring summed up per job" });
        mmapi_debug_register_fn("mp_lab_diag_log", mp_lab_diag_log, { description: "diag: log a warn or error line, or call mp_prog_err (warn|error|mod, text)" });
        mmapi_debug_register_fn("mp_lab_to_title", mp_lab_to_title, { description: "quit to the title screen" });
        mmapi_debug_register_fn("mp_lab_ground_all", mp_lab_ground_all, { description: "all item stacks on the ground in this room" });
        mmapi_debug_register_fn("mp_lab_fill_farm", mp_lab_fill_farm, { description: "load-test farm: chests, sown crops, ground stacks around the player (chests, crops, items, radius in tiles)" });
        mmapi_debug_register_fn("mp_lab_role", mp_lab_role, { description: "set off/host/join" });
        mmapi_debug_register_fn("mp_lab_guest", mp_lab_guest, { description: "guest save: world copy in / host seen (60 s wait of mt_guest_off_tick)" });
        mmapi_debug_register_fn("mp_lab_invite", mp_lab_invite, { description: "invite row i of the Steam friends list" });
        mmapi_debug_register_fn("mp_lab_accept", mp_lab_accept, { description: "join the invitation shown now" });
        mmapi_debug_register_fn("mp_lab_partner_give", mp_lab_partner_give, { description: "give toolbar slot item to the partner" });
        mmapi_debug_register_fn("mp_lab_partner_kiss", mp_lab_partner_kiss, { description: "kiss the partner" });
        mmapi_debug_register_fn("mp_lab_marriage", mp_lab_marriage, { description: "bond, questions, ring, scroll" });
        mmapi_debug_register_fn("mp_lab_bond", mp_lab_bond, { description: "set the bond on both sides" });
        mmapi_debug_register_fn("mp_lab_bond_reset", mp_lab_bond_reset, { description: "bond back to none (lab only)" });
        mmapi_debug_register_fn("mp_lab_ask", mp_lab_ask, { description: "Ask Out / propose to the partner" });
        mmapi_debug_register_fn("mp_lab_popup", mp_lab_popup, { description: "tap yes/no in the open popup" });
        mmapi_debug_register_fn("mp_lab_cal_pick", mp_lab_cal_pick, { description: "pick a day in the open calendar" });
        mmapi_debug_register_fn("mp_lab_find_obj", mp_lab_find_obj, { description: "nearest object whose id contains a text" });
        mmapi_debug_register_fn("mp_lab_stand", mp_lab_stand, { description: "stand below a cell" });
        mmapi_debug_register_fn("mp_lab_use_item", mp_lab_use_item, { description: "use the slot holding an item on a nearby cell" });
        mmapi_debug_register_fn("mp_lab_mine", mp_lab_mine, { description: "mine floor, deepest floor, health, stamina, monsters" });
        mmapi_debug_register_fn("mp_lab_give", mp_lab_give, { description: "give an item to this player" });
        mmapi_debug_register_fn("mp_lab_ctrl", mp_lab_ctrl, { description: "confirm the Co-op menu address (ip) or invite code (code)" });
        mmapi_debug_register_fn("mp_lab_save_here", mp_lab_save_here, { description: "manual save with the player in the current room" });
        mmapi_debug_register_fn("mp_lab_load_nth", mp_lab_load_nth, { description: "title, then force-load the i-th newest save" });
        mmapi_debug_register_fn("mp_lab_drop", mp_lab_drop, { description: "drop items at the player's feet" });
        mmapi_debug_register_fn("mp_lab_fly", mp_lab_fly, { description: "throw one item to land on an absolute spot" });
        mmapi_debug_register_fn("mp_lab_plate", mp_lab_plate, { description: "stand below the nearest building name plate" });
        mmapi_debug_register_fn("mp_lab_lost", mp_lab_lost, { description: "stored ground of a location: units and entry ids" });
        mmapi_debug_register_fn("mp_lab_pets", mp_lab_pets, { description: "own pet, its day plan and the partner pet puppets here" });
        mmapi_debug_register_fn("mp_lab_pet_put", mp_lab_pet_put, { description: "put the own pet on a spot" });
        mmapi_debug_register_fn("mp_lab_clock_stop", mp_lab_clock_stop, { description: "freeze (1) or run (0) the game clock" });
        mmapi_debug_register_fn("mp_lab_gids", mp_lab_gids, { description: "ground item ids here: sync id, own id, position" });
        mmapi_debug_register_fn("mp_lab_ev_spam", mp_lab_ev_spam, { description: "queue inert events (event gap test)" });
        mmapi_debug_register_fn("mp_lab_evhold", mp_lab_evhold, { description: "hold acked events from trimming (lab)" });
        mmapi_debug_register_fn("mp_lab_evk", mp_lab_evk, { description: "events of kind k in the history as seq:gid" });
        mmapi_debug_register_fn("mp_lab_bad_event", mp_lab_bad_event, { description: "queue a hit event without dmg" });
        mmapi_debug_register_fn("mp_lab_ghost_par", mp_lab_ghost_par, { description: "drop the ghost's puppet (draw error path)" });
        mmapi_debug_register_fn("mp_lab_pick_target", mp_lab_pick_target, { description: "what the interact prompt picks now (ghost or villager) and the candidate order" });

        mmapi_debug_register_fn("mp_lab_pick", mp_lab_pick, { description: "pick up the object on a cell (pickaxe)" });
        mmapi_debug_register_fn("mp_lab_craft", mp_lab_craft, { description: "craft an item, paying from bag and chests" });
        mmapi_debug_register_fn("mp_lab_craft_menu", mp_lab_craft_menu, { description: "pay and drain like the end of a crafting menu" });
        mmapi_debug_register_fn("mp_lab_chest_at", mp_lab_chest_at, { description: "chest contents in any location" });
        mmapi_debug_register_fn("mp_lab_chests", mp_lab_chests, { description: "every chest: key, icon, sort mark, content" });
        mmapi_debug_register_fn("mp_lab_sortbox", mp_lab_sortbox, { description: "sort chest on cell cx cy of this room: on/off" });
        mmapi_debug_register_fn("mp_lab_chest_icon", mp_lab_chest_icon, { description: "icon of chest on cell cx cy (-1 none)" });
        mmapi_debug_register_fn("mp_lab_mappath", mp_lab_mappath, { description: "map path house -> town through the hook: x0 y0 x1 y1" });
        mmapi_debug_register_fn("mp_lab_wayfail", mp_lab_wayfail, { description: "S07: send a villager on a walk without a map path: name loc x y" });
        mmapi_debug_register_fn("mp_lab_npc_misplace", mp_lab_npc_misplace, { description: "S07: move a villager's data to another room, instance stays: name loc brain" });
        mmapi_debug_register_fn("mp_lab_npc_put", mp_lab_npc_put, { description: "put a villager's data at room _loc and spot x y without a walk (her body appears when the player enters that room): name loc x y" });
        mmapi_debug_register_fn("mp_lab_npc_walk", mp_lab_npc_walk, { description: "stand a villager next to the player and send her to a spot in another room: name loc x y (map path hook, wedding-day crash)" });
        mmapi_debug_register_fn("mp_lab_hp", mp_lab_hp, { description: "F1: map path l0 x0 y0 l1 x1 y1" });
        mmapi_debug_register_fn("mp_lab_bag", mp_lab_bag, { description: "bag slots with items" });
        mmapi_debug_register_fn("mp_lab_dyn_pad", mp_lab_dyn_pad, { description: "one more interior than the partner (B15)" });
        mmapi_debug_register_fn("mp_lab_shim_io", mp_lab_shim_io, { description: "P1 shim channel: echo, three messages per slot, size limit, n round trips (optional payload bytes, optional message limit: 32700 for the Windows proxy)" });
        mmapi_debug_register_fn("mp_lab_shim_mirror", mp_lab_shim_mirror, { description: "step 0: mirror every sync tick through the shim (true on, false off), returns the figures" });
    } catch (_e) {
        show_debug_message("[MT] lab helpers not registered: " + string(_e));
    }
}

// Wedding-day crash (instance in the room, no map route): villager _name stands next to the player and her brain is sent to _loc at _x, _y.
function mp_lab_npc_walk(_name, _loc, _x, _y) {
    var _n = NPCS[string_to_npc_id(_name)];
    _n.location_position = new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x + 24, obj_ari.y));
    var _obj = npc_id_to_gm_obj_id(string_to_npc_id(_name));
    if (instance_exists(_obj)) { with (_obj) { x = obj_ari.x + 24; y = obj_ari.y; } } // data and body at one spot, else the game stops with "Database mismatch"
    _n.brain_dead = false;
    _n.brain.ticks_until_run = 0;
    _n.brain.blackboard.set("next_location", new LocationPosition(string_to_location_id(_loc), Vec2(_x, _y)));
    return "sent";
}

// A villager's data at _loc (name or number), _x, _y, no walk and no hook: her body appears when the player enters that room.
function mp_lab_npc_put(_name, _loc, _x, _y) {
    var _lid = is_real(_loc) ? _loc : try_string_to_location_id(string(_loc));
    if _lid == undefined { return "unknown room"; }
    var _n = NPCS[string_to_npc_id(_name)];
    _n.location_position = new LocationPosition(_lid, Vec2(_x, _y));
    _n.brain_dead = true; // else her brain may plan a walk from the new spot the moment her body spawns (lab: "Attempted to path out of bounds", Pathfinding.gml:173)
    return "put";
}

// F1 diagnosis: map path house -> town from the bed and from free spots the game picks for a roommate (player_home_random_position).
function mp_lab_hp(_l0, _x0, _y0, _l1, _x1, _y1) {
    var _res = [];
    var _ls = [location_id_to_string(LocationId.PlayerHome), location_id_to_string(LocationId.Town), location_id_to_string(LocationId.Farm)];
    var _pts = [[_x0, _y0]];
    var _w = spouse_wake_position();
    array_push(_pts, [_w.pos.x, _w.pos.y]);
    for (var _k = 0; _k < 6; _k++) { var _q = player_home_random_position(LocationId.PlayerHome); array_push(_pts, [_q.x, _q.y]); }
    for (var _i = 0; _i < array_length(_pts); _i++) {
        var _o = "ok";
        try {
            var _p = hyperpath_calculate_map_path(_ls[0], _ls[1], _pts[_i][0], _pts[_i][1], _x1, _y1);
            _o = is_array(_p) ? ("len" + string(array_length(_p))) : string(_p);
        } catch (_e) { _o = "ERR " + string(_e); }
        array_push(_res, string(_pts[_i][0]) + "x" + string(_pts[_i][1]) + " " + _o);
    }
    return { names: _ls, wake: [_w.location_id, _w.pos.x, _w.pos.y], bed: player_bed(), res: _res };
}

// Review of the map-path hook: the game's own calculate_map_path (the hook wraps it) from the house to the town. Returns what the
// first itinerary item says (start and target place, distance); with no route the hook starts it at the target.
function mp_lab_mappath(_x0, _y0, _x1, _y1) {
    var _it = PATHFINDING.calculate_map_path(new LocationPosition(LocationId.PlayerHome, Vec2(_x0, _y0)), new LocationPosition(LocationId.Town, Vec2(_x1, _y1)));
    var _i0 = _it.items.get(0);
    return { n: _it.items.count(), start: _i0.start_location.location_id, target: _i0.target_location.location_id, dist: _i0.distance, home: LocationId.PlayerHome, town: LocationId.Town };
}

// S07 G-2.3: villager _name is sent on a walk the map graph cannot make: _loc (name or number), _x, _y the target. In the room the villager
// stands in, a blocked or off-grid cell gives the game's "inaccessible position"; in another room without a map link (the town and the
// player's house) the plain "no route". Returns where the villager was; the hook's probes (mp_lab_probe) and mp_lab_npcs show what came of it.
function mp_lab_wayfail(_name, _loc, _x, _y) {
    var _i  = string_to_npc_id(_name);
    var _n  = NPCS[_i];
    var _lp = _n.location_position;
    var _lid = is_real(_loc) ? _loc : try_string_to_location_id(string(_loc));
    if _lid == undefined { return "unknown room"; }
    var _was = { loc: _lp.location_id, x: round(_lp.pos.x), y: round(_lp.pos.y), inst: instance_exists(npc_id_to_gm_obj_id(_i)) };
    start_schedule_pathfind(_n.brain.blackboard, new LocationPosition(_lid, Vec2(_x, _y)));
    _n.brain_dead = false;
    _n.brain.ticks_until_run = 0;
    return _was;
}

// S07 AP24: villager _name keeps its instance here while its data moves to room _loc (name or number): the state the joiner's invariant
// heals. _brain true: its brain also gets a walk to the same spot there, so it computes a path at once.
function mp_lab_npc_misplace(_name, _loc, _brain) {
    var _i  = string_to_npc_id(_name);
    var _n  = NPCS[_i];
    var _lid = is_real(_loc) ? _loc : try_string_to_location_id(string(_loc));
    if _lid == undefined || !instance_exists(npc_id_to_gm_obj_id(_i)) { return "no instance or unknown room"; }
    var _lp = _n.location_position;
    var _to = new LocationPosition(_lid, Vec2(_lp.pos.x, _lp.pos.y));
    _n.location_position = _to;
    if _brain == true {
        start_schedule_pathfind(_n.brain.blackboard, _to);
        _n.brain_dead = false;
        _n.brain.ticks_until_run = 0;
    }
    return { loc: _lid, state: instance_find(npc_id_to_gm_obj_id(_i), 0).fsm.current_state_id() };
}

// Confirm the address (_what "ip") or the invite code ("code") in the Co-op menu as a typed entry would; returns the control sequence number.
function mp_lab_ctrl(_what, _val) {
    if (_what == "ip") { mt_apply_ip(_val); } else { mt_apply_join_code(_val); }
    return __mt_runtime().control_seq;
}

// Write a manual save with the player standing in the current room (the journal only saves at home), then Continue starts there.
// _auto: into the farm's autosave instead, the file a joiner's guest join picks (MpSaves.gml mt_saves_newest_guest needs its sidecar).
function mp_lab_save_here(_auto = false) {
    ARI.save_position = new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x, obj_ari.y));
    save_game(_auto ? exact_save_path(Game.unique_identifier, false) : exact_save_path(Game.unique_identifier, true, irandom(I32_MAX)));
    return "saved at " + string(CURRENT_LOCATION_ID);
}

// Rust assumptions of MpNpc.gml (MP_NPC_ASSUME, ROOTCAUSE 6.4 and 7), checked one by one before the stress runs. _from, _to: trellis
// point names in two rooms. For every node of the walk from _from to _to: seen as a door/edge point (A4) and where a path from it back
// to _from and on to _to starts (A1; a crash here refutes A1). _n: the villager whose current action time stands next to the clock (A3).
function mp_lab_npc_assume(_from, _to, _n) {
    var _a  = trellis_point_location_position(_from);
    var _b  = trellis_point_location_position(_to);
    var _it = PATHFINDING.calculate_map_path(_a, _b);
    var _out = [];
    for (var _k = 0; _k < _it.items.count(); _k++) {
        var _lp = _it.items.get(_k).start_location;
        array_push(_out, { at: [_lp.location_id, round(_lp.pos.x), round(_lp.pos.y)], edge: mp_npc_on_edge(_lp),
            back: PATHFINDING.calculate_map_path(_lp, _a).items.get(0).start_location.location_id,
            on: PATHFINDING.calculate_map_path(_lp, _b).items.get(0).start_location.location_id,
            jb: mp_npc_jumps(_lp, _a), jo: mp_npc_jumps(_lp, _b) });
    }
    var _i = string_to_npc_id(_n);
    return { items: _out, act: T2R.schedule_current_action(_i).time, clock: CLOCK.time, utime: CALENDAR.unified_time() };
}

// A2: villager _n onto schedule _name twice, as mp_npc_place does (schedule_reload at the clock time, not arrived) and as the game's
// schedule swap does (schedule_start without writes, then arrive and execute up to now); the departure point and action of both, then
// back to its own schedule. Run it on the joiner (the host's rows put it right again).
function mp_lab_npc_reload(_n, _name) {
    var _i   = string_to_npc_id(_n);
    var _old = T2R.schedule_name(_i);
    var _oar = T2R.schedule_current_action_has_arrived(_i);
    var _see = function(_i) { return { prior: T2R.schedule_prior_destination(_i), point: T2R.schedule_current_action(_i).point,
        time: T2R.schedule_current_action(_i).time, arrived: T2R.schedule_current_action_has_arrived(_i) }; };
    var _r1 = T2R.schedule_reload(_i, _name, CLOCK.time, false);
    var _s1 = _see(_i);
    T2R.schedule_start(_i, _name, true);
    var _ut = CALENDAR.unified_time();
    repeat (50) {
        if !T2R.schedule_current_action_has_arrived(_i) { T2R.schedule_arrived_at_destination(_i, _ut); }
        if T2R.schedule_execute(_i, _ut) == undefined { break; }
    }
    var _s2 = _see(_i);
    T2R.schedule_reload(_i, _old, CLOCK.time, _oar);
    return { reload_ok: _r1 != undefined, reload: _s1, swap: _s2, back: _see(_i), clock: CLOCK.time, utime: _ut };
}

// Lab: keep this side's events from the partner's acks on (mp_trim_floor), so mp_lab_evk still sees them after the scene.
function mp_lab_evhold() {
    global.mp_trim_until = current_time() + 3600000;
    global.mp_trim_floor = global.mp_ev_seq;
    return global.mp_ev_seq;
}
// Lab: the events of kind _k still in this side's event history, as "seq:gid" (an isp flood after a scene shows here).
function mp_lab_evk(_k) {
    var _out = [], _q = global.mp_ev_queue;
    for (var _i = 0; _i < array_length(_q); _i++) { if _q[_i].k == _k { array_push(_out, string(_q[_i].s) + ":" + string(_q[_i][$ "g"])); } }
    return _out;
}

// ---------------------------------------------------------------- S49: her figure in the host's save (MpFarmhand.gml)

// Switch the config key farmhand (writes the config, like mp_lab_interval).
function mp_lab_fh_on(_on) {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    _rt.farmhand = (_on == true);
    _rt.config.farmhand = _rt.farmhand;
    mmapi_config_write(MT_MOD, MT_CONFIG_VERSION, _rt.config);
    return _rt.farmhand;
}

// Deep compare of two figure parts (key order does not matter).
function mp_lab_fh_eq(_a, _b) {
    if (is_array(_a)) {
        if (!is_array(_b) || array_length(_a) != array_length(_b)) { return false; }
        // lists of names are sets in the game (order changes with every rebuild): compare sorted
        if (array_length(_a) > 0 && is_string(_a[0])) {
            var _sa = array_create(array_length(_a)), _sb = array_create(array_length(_b));
            array_copy(_sa, 0, _a, 0, array_length(_a)); array_copy(_sb, 0, _b, 0, array_length(_b));
            array_sort(_sa, true); array_sort(_sb, true);
            for (var _k = 0; _k < array_length(_sa); _k++) { if (_sa[_k] != _sb[_k]) { return false; } }
            return true;
        }
        for (var _i = 0; _i < array_length(_a); _i++) { if (!mp_lab_fh_eq(_a[_i], _b[_i])) { return false; } }
        return true;
    }
    if (is_struct(_a)) {
        if (!is_struct(_b)) { return false; }
        var _ka = struct_get_names(_a), _kb = struct_get_names(_b);
        if (array_length(_ka) != array_length(_kb)) { return false; }
        for (var _j = 0; _j < array_length(_ka); _j++) { if (!mp_lab_fh_eq(_a[$ _ka[_j]], _b[$ _ka[_j]])) { return false; } }
        return true;
    }
    if (typeof(_a) == "ptr") { return _b == undefined || typeof(_b) == "ptr"; }
    if (_a == undefined) { return _b == undefined || typeof(_b) == "ptr"; }
    return _a == _b;
}

// Read this figure, write it to _path, return the bytes of each section and the read time in ms.
function mp_lab_fh_dump(_path) {
    var _t = get_timer();
    var _f = mt_fh_read();
    var _ms = (get_timer() - _t) / 1000;
    var _sz = {}, _total = 0, _ks = struct_get_names(_f);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _n = string_length(json_stringify(_f[$ _ks[_i]]));
        _sz[$ _ks[_i]] = _n;
        _total += _n;
    }
    save_text_file(_path, json_stringify(_f));
    return { read_ms: _ms, bytes: _total, sec: _sz };
}

// Which sections of this figure equal the figure in _path (sections listed in _skip are not compared).
function mp_lab_fh_same(_path, _skip) {
    var _f = try_read_json_file(_path, undefined, false);
    if (!is_struct(_f)) { return "no file"; }
    var _now = mt_fh_read(), _out = {}, _ns = mt_fh_section_names();
    for (var _i = 0; _i < array_length(_ns); _i++) {
        if (string_pos("," + _ns[_i] + ",", "," + string(_skip) + ",") > 0) { continue; }
        _out[$ _ns[_i]] = mp_lab_fh_eq(_now[$ _ns[_i]], _f[$ _ns[_i]]);
    }
    return _out;
}

// Check the figure in _path as the host would, without setting anything.
function mp_lab_fh_check(_path) {
    var _f = try_read_json_file(_path, undefined, false);
    var _t = get_timer();
    var _r = mt_fh_check_now(_f);
    return { ok: _r.ok, bad: _r.bad, secs: struct_get_names(_r.sec), warns: array_length(_r.warns), ms: (get_timer() - _t) / 1000 };
}

// Set the figure in _path on this player (check first).
function mp_lab_fh_apply(_path) {
    var _f = try_read_json_file(_path, undefined, false);
    var _t = get_timer();
    var _r = mt_fh_apply(_f);
    return { ok: _r.ok, applied: _r.applied, failed: _r.failed, bad: _r.bad, warns: array_length(_r.warns), ms: (get_timer() - _t) / 1000 };
}

// Stand-in for the transport (part 2): put the figure in _path into this host's store as hers, then write the file of the save.
function mp_lab_fh_stage(_path, _cid, _save) {
    var _f = try_read_json_file(_path, undefined, false);
    var _r = mt_fh_check_now(_f);
    if (!_r.ok) { return { ok: false, bad: _r.bad }; }
    mt_fh_put(_cid, string(_f[$ "id"][$ "name"] ?? ""), _r.sec, int64(CALENDAR.time));
    if (_save == true) { save_game(exact_save_path(Game.unique_identifier, true, 1000000011)); }
    return { ok: true, figs: array_length(mt_fh_store()), secs: struct_get_names(_r.sec) };
}

function mp_lab_fh_state() {
    var _st = global[$ "mp_fh_state"];
    var _figs = [];
    for (var _i = 0; _i < array_length(mt_fh_store()); _i++) {
        var _k = mt_fh_store()[_i];
        array_push(_figs, { key4: string_copy(_k.keys[0], 1, 6), rev: _k.rev, name: _k.name, secs: struct_get_names(_k.sec) });
    }
    return { on: mt_fh_enabled(), state: _st, ep4: string_copy(string(global[$ "mp_fh_ep"] ?? ""), 1, 4), figs: _figs,
             last_write_us: global[$ "mp_fh_last_write_us"], applied_ep: global[$ "mp_fh_ep_applied"], save: Game.last_serde_path,
             retry: global[$ "mp_fh_retry"], leave: global[$ "mp_fh_leave"], ident: global[$ "mp_fh_ident"], pending: global[$ "mp_fh_cands"] != undefined };
}

// Change this player in ways the sections show: name, a bag item, a skill, a perk, a letter read, mount off.
function mp_lab_fh_perturb() {
    ARI.name = "Perturbed";
    ARI.inventory.add(string_to_item_id("axe_worn"), 1);
    ARI.skill_xp[0] = ARI.skill_xp[0] + 7;
    ARI.crown_cooldown = 3;
    ARI.has_gossiped_today = !ARI.has_gossiped_today;
    return "ok";
}

function mp_lab_fh_fp() { return mt_fh_fingerprint(); }

// A figure file with one forgery in it (kind), checked as the host would. clean_* tell what survived the rebuild.
function mp_lab_fh_mutate(_f, _kind) {
    var _g = mt_fh_clone(_f);
    var _inv = _g[$ "inv"], _bag = is_struct(_inv) ? _inv[$ "inventory"] : undefined;
    var _full = -1;
    if (is_array(_bag)) { for (var _i = 0; _i < array_length(_bag); _i++) { if (is_struct(_bag[_i][$ "item"])) { _full = _i; break; } } }
    switch (_kind) {
        case "members":  if (_full >= 0) { _bag[_full][$ "members"] = [ "x", 1, { a: 2 } ]; } break;
        case "itemkey":  if (_full >= 0) { _bag[_full].item[$ "evil"] = "x"; } break;
        case "bag0":     _inv.inventory = []; break;
        case "bag11":    array_push(_bag, { required_tags: [], item: undefined, count: 0 }); break;
        case "armor3":   _inv.armor = array_create(3, { required_tags: [], item: undefined, count: 0 }); break;
        case "mail":     _g[$ "mail"] = { inbox: [ "x" ] }; break;
        case "slotstr":  if (_full >= 0) { _bag[_full] = "x"; } break;
        case "namebad":  { var _nm = ""; repeat (2049) { _nm += "x"; } _g[$ "id"][$ "name"] = _nm; } break;
    }
    return _g;
}

function mp_lab_fh_forge(_path, _kind) {
    var _f = try_read_json_file(_path, undefined, false);
    var _r = mt_fh_check_now(mp_lab_fh_mutate(_f, _kind));
    var _out = { ok: _r.ok, bad: _r.bad, warns: array_length(_r.warns) };
    var _bag = is_struct(_r.sec[$ "inv"]) ? _r.sec.inv[$ "inventory"] : undefined;
    if (is_array(_bag)) {
        _out.clean_members = false; _out.clean_evil = false;
        for (var _i = 0; _i < array_length(_bag); _i++) {
            if (struct_exists(_bag[_i], "members")) { _out.clean_members = true; }
            if (is_struct(_bag[_i].item) && struct_exists(_bag[_i].item, "evil")) { _out.clean_evil = true; }
        }
        _out.bag_slots = array_length(_bag);
    }
    return _out;
}

// Stand-in for the world copy of the host: hand a farmhand part to the joiner's apply and report what it set off.
// S26: _q/_key/_left (all three) put a host quest-counter "left" into the copy too (progress.qleft), as the copy brings it.
function mp_lab_fh_feed(_path, _seen, _state, _ep, _kind, _q = "", _key = "", _left = -1) {
    var _f = try_read_json_file(_path, undefined, false);
    if (_kind != undefined && _kind != "") { _f = mp_lab_fh_mutate(_f, _kind); }
    var _part = { farm: "lab", ep: string(_ep), state: string(_state), stale: false, seen: (_seen == true || _seen == "true") };
    if (_state == "known") { _part.fig = _f; }
    var _snap = { farmhand: _part };
    if (_q != "") { var _o = {}; _o[$ _key] = _left; var _ql = {}; _ql[$ _q] = _o; _snap.progress = { qleft: _ql }; mp_progress_state().qc = {}; } // as the copy's progress apply sets her base afresh
    var _r = mp_world_apply_figure(_snap);
    return { ran: _r != undefined, ok: _r == undefined ? undefined : _r.ok, failed: _r == undefined ? undefined : array_length(_r.failed),
             bad: _r == undefined ? undefined : _r.bad, leave: global[$ "mp_fh_leave"], retry: global[$ "mp_fh_retry"],
             ep_applied: global[$ "mp_fh_ep_applied"], role: mt_role() };
}

function mp_lab_fh_reset_lab() { mt_fh_reset(); return mp_lab_fh_state(); }

// S49: was the choice of the generation made (pending = the figure files are read, the choice has not run yet)? Runs it when asked.
function mp_lab_fh_settle(_run) {
    var _pending = global[$ "mp_fh_cands"] != undefined;
    if (_run == true) { mt_fh_settle(); }
    return { pending: _pending, now: global[$ "mp_fh_state"], cal: int64(CALENDAR.time) };
}

// ---------------------------------------------------------------- map (S35, tests/lab/runs/2026-12-08-s35.md)

// The hubs of one map page (location id) with their place names: type (0 outdoor position, 1 places), position, locations.
// -1: the page ids of the tabs, in tab order.
function mp_lab_map_hubs(_p) {
    if _p < 0 { return string_to_location_ids_lab(); }
    var _hubs = MAP_HUBS[_p];
    if _hubs == undefined { return "none"; }
    var _hs = [];
    for (var _i = 0; _i < array_length(_hubs); _i++) {
        var _h = _hubs[_i];
        var _names = [];
        for (var _k = 0; _k < array_length(_h.locations); _k++) { var _nm = LOCATIONS[_h.locations[_k]].name; array_push(_names, is_string(_nm) ? local_get(_nm) : "?"); }
        array_push(_hs, { t: _h.type, x: _h.x, y: _h.y, ax: _h.asset_x, ay: _h.asset_y, n: _names });
    }
    return { page: _p, name: is_string(LOCATIONS[_p].name) ? local_get(LOCATIONS[_p].name) : "?", hubs: _hs };
}

function string_to_location_ids_lab() {
    return array_map(fiddle_get("ui/menus/sub_menus/map/tab_order"), string_to_location_id);
}

// Where the map's pieces are in GUI pixels (the list must keep clear of the hubs).
function mp_lab_map_geo() {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _out = { screen: [ANCHOR.screen_canvas.get_width(), ANCHOR.screen_canvas.get_height()], page: _m.selected_location_id };
    var _names = ["book", "left_page", "right_page"];
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _n = _m.journal[$ _names[_i]];
        var _sp = ANCHOR.get_screen_position(_n);
        _out[$ _names[_i]] = [_sp.x, _sp.y, _n.get_width(), _n.get_height()];
    }
    var _g = ["grid", "map", "name_backplate", "north_arrow", "south_arrow", "west_arrow", "east_arrow"];
    for (var _i = 0; _i < array_length(_g); _i++) {
        var _n = _m[$ _g[_i]];
        var _sp = ANCHOR.get_screen_position(_n);
        _out[$ _g[_i]] = [_sp.x, _sp.y, _n.get_width(), _n.get_height(), _n.get_alpha()];
    }
    var _hubs = MAP_HUBS[_m.selected_location_id];
    var _h = [];
    for (var _i = 0; _i < array_length(_hubs); _i++) {
        var _sp = ANCHOR.get_screen_position(_hubs[_i].node);
        var _kids = 0; // icons in the hub now, the list's arrow not counted
        for (var _c = 0; _c < array_length(_hubs[_i].node.children); _c++) {
            var _ch = _hubs[_i].node.children[_c];
            if !_ch.marked_for_death && _ch != (global[$ "mp_maplist"] != undefined ? global.mp_maplist.arrow : undefined) { _kids += 1; }
        }
        array_push(_h, [_sp.x, _sp.y, _hubs[_i].type, _kids]);
    }
    _out.hubs = _h;
    return _out;
}

// The place list of the open map (MpMapList.gml): panel state and one string per row "kind page text cx cy enabled" (GUI px,
// centre of the row), the highlight, and the node count (tests/lab/runs/2026-12-08-s35.md). "focus"/"toggle" drive the pad path.
function mp_lab_map_list(_what = "") {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _L = global[$ "mp_maplist"];
    if _L == undefined || _L.menu != _m { return "no list"; }
    var _out = { nodes: ds_list_size(ANCHOR.node_registrar), page: _m.selected_location_id, screen_w: ANCHOR.screen_canvas.get_width(), open: _L.open, failed: _L.failed, side: _L.side, focus: _L.focus, rows: [] };
    var _hp = ANCHOR.get_screen_position(_L.host);
    _out.host = [_hp.x, _hp.y, _L.host.get_width(), _L.host.get_height()];
    var _ap = ANCHOR.get_screen_position(_L.bar);
    _out.bar = [_ap.x, _ap.y, _L.bar.get_width(), _L.bar.get_height()];
    _out.scroll = _L.scroller.get_current_y();
    _out.tabs = _m.tab_nodes.keys();
    _out.deep_locked = !world_mod_enabled(WorldMod.ThornyStairs);
    _out.hl = (_L.arrow == undefined || _L.arrow.marked_for_death) ? "none" : string(_L.hl_page) + ":" + string(_L.hl_hub);
    if _out.hl != "none" {
        var _ar = ANCHOR.get_screen_position(_L.arrow);
        var _hn = ANCHOR.get_screen_position(MAP_HUBS[_L.hl_page][_L.hl_hub].node);
        _out.arrow = [_ar.x, _ar.y, _hn.x, _hn.y, _L.arrow.get_alpha()];
    }
    _out.tab_hl = (_L.tab_hl == undefined) ? -1 : _L.tab_hl;
    _out.pulse = (_L.pulse != undefined);
    for (var _i = 0; _i < array_length(_L.entries); _i++) {
        var _e = _L.entries[_i];
        var _n = _L.rows[_i];
        var _p = ANCHOR.get_screen_position(_n);
        array_push(_out.rows, string(_e.kind) + " " + string(_e.page) + " " + _e.text + " " + string(_p.x + _n.get_width() / 2) + " " + string(_p.y + _n.get_height() / 2) + " " + string(_n.get_enabled()));
    }
    return _out;
}

// Every named location of the game and where the map has it, from LOCATIONS and MAP_HUBS alone (not from the list's own rules):
// "id|name|page|hub|row": hub is the index of the hub of its page that holds it (-1: no hub holds it), row the list row that reaches it.
function mp_lab_map_places() {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _L = global[$ "mp_maplist"];
    var _out = [];
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _loc = LOCATIONS[_i];
        if _loc == undefined || !is_string(_loc.name) { continue; }
        var _pg = _loc.map_location;
        var _hub = -1;
        if _pg != _i && MAP_HUBS[_pg] != undefined {
            for (var _h = 0; _h < array_length(MAP_HUBS[_pg]); _h++) {
                if array_contains(MAP_HUBS[_pg][_h].locations, _i) { _hub = _h; break; }
            }
        }
        var _row = -1;
        if _L != undefined {
            for (var _r = 0; _r < array_length(_L.entries); _r++) {
                var _e = _L.entries[_r];
                if _pg == _i { if _e.kind == "page" && _e.page == _i { _row = _r; break; } }
                else if _e.kind == "place" && _e.page == _pg && _e.hub == _hub && _hub >= 0 { _row = _r; break; }
            }
        }
        array_push(_out, string(_i) + "|" + local_get(_loc.name) + "|" + string(_pg) + "|" + string(_hub) + "|" + string(_row));
    }
    return _out;
}

// The positions of the icons in a hub of the shown page, the list's arrow left out (it takes no slot of the pins).
function mp_lab_map_slots(_hub) {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _L = global[$ "mp_maplist"];
    var _node = MAP_HUBS[_m.selected_location_id][_hub].node;
    var _out = [];
    for (var _c = 0; _c < array_length(_node.children); _c++) {
        var _ch = _node.children[_c];
        if !_ch.marked_for_death && (_L == undefined || _ch != _L.arrow) { array_push(_out, [_ch.get_x(), _ch.get_y()]); }
    }
    return _out;
}

// The pad path without a pad: "toggle" does what the bar does, "key" what the secondary button does, "focus" gives the list the pilot, "tap N" taps row N,
// "down"/"up" move the pilot one row, "gamepad"/"kbm" switch the input type the game believes in.
function mp_lab_map_pad(_what) {
    var _L = global[$ "mp_maplist"];
    if _L == undefined { return "no list"; }
    switch (string_copy(_what, 1, 3)) {
        case "tog": mp_maplist_toggle(_L); break;
        case "key": mp_maplist_key(_L); break;
        case "foc": mp_maplist_focus(_L, true); break;
        case "unf": mp_maplist_focus(_L, false); break;
        case "tap": ANCHOR.tap_node(_L.rows[real(string_delete(_what, 1, 4))]); break;
        case "dow": _L.pilot.position.y += 1; ANCHOR.try_pilot_hover(false); break;
        case "up": _L.pilot.position.y -= 1; ANCHOR.try_pilot_hover(false); break;
        case "pag":
            var _mm = ANCHOR.get_menu(Menu.Map);
            if _mm == undefined { return "map closed"; }
            _mm.select_location(real(string_delete(_what, 1, 5)));
            break;
        case "gam": INPUT.active_input_type = InputType.Gamepad; ANCHOR.switch_control(AnchorControl.Directional); break;
        case "kbm": INPUT.active_input_type = InputType.Kbm; ANCHOR.switch_control(AnchorControl.Point); break;
        default: return "?";
    }
    return "ok";
}

// Node count of the whole UI and a config key set on the running mod (map_list false: tests the switch; the config file stays as it is).
function mp_lab_nodes() { return ds_list_size(ANCHOR.node_registrar); }
function mp_lab_map_switch(_key, _val) { __mt_runtime()[$ _key] = _val; return __mt_runtime()[$ _key]; }

// Width of a text in the UI font, and the width of the tab icon of a page (sizing the place list).
function mp_lab_text_w(_t, _page = -1) {
    draw_set_font(ANCHOR.get_text_font());
    var _o = { w: string_width(_t), h: string_height(_t) };
    if _page >= 0 { _o.icon = sprite_get_width(string_to_asset(fmt("spr_ui_map_tab_icon_{LocationId}", _page))); }
    return _o;
}

// What the map shows beside the list (S34 regression): per hub of the shown page the kinds of pin in it (board "mt_map") and their plate texts,
// per tab "page:colour:alpha" of its icon, and the partner-here green for comparison.
function mp_lab_map_pins() {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _out = { page: _m.selected_location_id, hubs: [], tabs: [] };
    var _hubs = MAP_HUBS[_m.selected_location_id];
    for (var _i = 0; _i < array_length(_hubs); _i++) {
        var _k = "";
        for (var _c = 0; _c < array_length(_hubs[_i].node.children); _c++) {
            var _ch = _hubs[_i].node.children[_c];
            if _ch.marked_for_death { continue; }
            var _kind = _ch.board_get("mt_map");
            if _kind != undefined {
                var _txt = (array_length(_ch.children) > 0 && array_length(_ch.children[0].children) > 0) ? "=" + string(_ch.children[0].children[0].get_text()) : ""; // the plate's text
                _k += ((_k == "") ? "" : ",") + string(_kind) + _txt;
            }
        }
        if _k != "" { array_push(_out.hubs, string(_i) + ":" + _k); }
    }
    var _keys = _m.tab_nodes.keys();
    for (var _t = 0; _t < array_length(_keys); _t++) {
        var _ic = _m.tab_nodes.get(real(_keys[_t])).board_get("icon");
        array_push(_out.tabs, string(_keys[_t]) + ":" + string(_ic.get_color()) + ":" + string(_ic.get_alpha()));
    }
    return _out;
}

// Cost of the list: building it on the open map (and taking it down again), and one frame of its think, in microseconds.
function mp_lab_map_cost(_n = 20) {
    var _m = ANCHOR.get_menu(Menu.Map);
    if _m == undefined { return "map closed"; }
    var _old = global.mp_maplist;
    var _b = 0;
    var _e = 0;
    for (var _i = 0; _i < _n; _i++) {
        var _t0 = get_timer();
        mp_maplist_entries(_m);
        var _t1 = get_timer();
        mp_maplist_attach(_m);
        var _t2 = get_timer();
        _e += _t1 - _t0;
        _b += _t2 - _t1;
        ANCHOR.free_node(global.mp_maplist.host);
        global.mp_maplist = _old;
    }
    var _t = 0;
    for (var _i = 0; _i < 200; _i++) {
        var _t3 = get_timer();
        mp_maplist_think(_m, _old);
        _t += get_timer() - _t3;
    }
    return { entries_us: _e / _n, attach_us: _b / _n, think_us: _t / 200 };
}
// ---------------------------------------------------------------- sort chest (plans/sort-chest-5.5.md)

// Make the chest on cell _cx,_cy of this room a sort chest or not, as the "Chest tools" entry does; returns the marks.
function mp_lab_sortbox(_cx, _cy) {
    mt_sortbox_toggle({ node: GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)] });
    return global.mt_sortbox;
}

// The icon of the chest on cell _cx,_cy of this room (-1: none), as the icon popup sets it; the partner hears it while the menu is open.
function mp_lab_chest_icon(_cx, _cy, _ic) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    _n.chest_icon = (_ic < 0) ? undefined : _ic;
    return _n.chest_icon ?? -1;
}

// Every player chest of the save: room, interior, cell, icon (-1 none), sort mark and content.
function mp_lab_chests() {
    var _out = [];
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i);
        if !mp_chests_is_chest(_n.prototype) { continue; }
        var _h = mp_node_home(_n);
        if _h == undefined { continue; }
        var _k = mt_sorter_key(_h.loc, _h[$ "di"], _n.top_left_x, _n.top_left_y);
        array_push(_out, { k: _k, ic: _n[$ "chest_icon"] ?? -1, sb: global.mt_sortbox[$ _k] == "1", inv: mp_lab_inv(_n.inventory) });
    }
    return _out;
}
