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
        watered: _g.node_terrain_is_watered[_ni],
        ground: _g.node_terrain_ground_kind[_ni],
    };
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

// Put _count of item _name into chest slot _slot ("" empties it), as a player moving items would.
function mp_lab_chest_set(_cx, _cy, _slot, _name, _count) {
    var _n = GRID.node_parent[GRID.node_index_for_cell(_cx, _cy)];
    var _sl = _n.inventory.slot(_slot);
    if _sl.count > 0 { _sl.remove(_sl.count); }
    if _name != "" { _sl.add(string_to_item_id(_name), _count); }
    return mp_lab_chest_get(_cx, _cy);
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

// Set the multiplayer role like the menu does (off/host/join).
function mp_lab_role(_r) {
    deulo_mp_set_role(_r);
    return deulo_mp_role();
}

// Player position as location id and cell, for mp_lab_info on the other side.
function mp_lab_where() {
    if !instance_exists(obj_ari) { return "no player"; }
    return { loc: CURRENT_LOCATION_ID, tx: floor(obj_ari.x / 16) * 2, ty: floor(obj_ari.y / 16) * 2, gold: ARI.gold, pause: PAUSE_STATUS };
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

function mp_lab_inv(_inv) {
    var _out = [];
    for (var _i = 0; _i < _inv.size(); _i++) {
        var _sl = _inv.slot(_i);
        if _sl.item != undefined { array_push(_out, item_id_to_string(_sl.item.item_id) + "x" + string(_sl.count)); }
    }
    return _out;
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

// Seal offering storage _seal ("water", "earth", ...): add _count of _name as an offer does (obj_seal_tablet.gml:79); 0 reads.
function mp_lab_seal(_seal, _name, _count) {
    var _inv = SEAL_INVENTORIES[string_to_seal(_seal)];
    if _count > 0 { _inv.add(string_to_item_id(_name), _count); }
    return mp_lab_inv(_inv);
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
        qh: global.mp_qhold_box.h != undefined ? global.mp_qhold_box.h.sc : undefined,
        qloc: global.mp_qhold_box.h != undefined ? global.mp_qhold_box.h.t.cutscene_location : undefined,
    };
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
    with obj_mp_ghost { array_push(_out.ghosts, { visible: self.visible, x: self.x, y: self.y, pair: self.mp_pair }); }
    return _out;
}

// Presence state: debounced connection, toasts owed, name tag (shown or not, its text), pending leave.
function mp_lab_presence() {
    var _rt = __deulo_multiplayer_runtime();
    var _s = _rt[$ "pres"];
    var _t = _rt[$ "tag"];
    return {
        role: deulo_mp_role(), cur: _s == undefined ? undefined : _s.cur, lost: _s == undefined ? undefined : _s.lost,
        bye: _s == undefined ? undefined : _s.bye, closed: _s == undefined ? undefined : _s.closed,
        queued: _s == undefined ? 0 : array_length(_s.queue), name: _s == undefined ? undefined : _s.name,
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

// ---------------------------------------------------------------- animals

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
    var _out = { stables: [], daycare: [], room_manger: _room };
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

function mp_lab_enter(_bk) {
    var _b = mp_prog_find_building(_bk);
    if _b == undefined { return "no stable"; }
    goto_dynamic_location(_b.dyn_index, true);
    return _b.dyn_index;
}

function mp_lab_farm() {
    goto_location_id(LocationId.Farm, true);
    return "ok";
}

// Loose items in the room.
function mp_lab_items() {
    var _out = [];
    with obj_item { array_push(_out, item_id_to_string(self.items.get(0).item_id) + "x" + string(self.items.count())); }
    return _out;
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

// Shipping bins (Ari.gml:1156): _name != "" sets slot 0 of the first bin to _count of _name.
// Returns bin count, item units, their sale value (LiveItem.bin_value, EodMenu.gml:992) and the purse.
function mp_lab_bin(_name, _count) {
    var _bins = shipping_bins();
    if _bins.count() == 0 { return "no bin"; }
    if _name != "" {
        var _sl = _bins.get(0).inventory.slot(0);
        if _sl.count > 0 { _sl.remove(_sl.count); }
        _sl.add(string_to_item_id(_name), _count);
    }
    var _out = { bins: _bins.count(), items: 0, value: 0, gold: ARI.gold };
    for (var _i = 0; _i < _bins.count(); _i++) {
        var _inv = _bins.get(_i).inventory;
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
function mp_lab_essence(_cx, _cy, _set) {
    for (var _dy = -2; _dy <= 2; _dy++) {
        for (var _dx = -2; _dx <= 2; _dx++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            if _ni == undefined { continue; }
            var _n = GRID.node_parent[_ni];
            if _n == undefined || _n.prototype[$ "essence_machine"] == undefined { continue; }
            if _set >= 0 { _n.essence_supply = _set; }
            return { cx: _n.top_left_x, cy: _n.top_left_y, es: _n.essence_supply };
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
    _o.b = "none"; _o.wd = -1; _o.v += 1000000; _o.sc = false; _o.gd = -1;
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

// ---------------------------------------------------------------- session

// Role, calendars, day and save flags, event stream and registries (safe on the title screen).
// Tick cost (µs): last tick, max and average since the previous call (both reset here), plus job_us:
// max cost of each periodic job (mp_job_done names) since the previous call.
function mp_lab_session() {
    var _in = instance_exists(obj_ari);
    var _rt = __deulo_multiplayer_runtime();
    var _n  = _rt[$ "tick_n"] ?? 0;
    var _perf = {
        tick_us:     _rt[$ "tick_us"],
        tick_us_max: _rt[$ "tick_us_max"],
        tick_us_avg: (_n > 0) ? (_rt.tick_us_sum / _n) : undefined,
        ticks:       _n,
        interval:    deulo_mp_sync_interval(),
        job_us:      _rt[$ "job_us"] ?? {},
    };
    _rt.job_us      = {};
    _rt.tick_us_max = 0;
    _rt.tick_us_sum = 0;
    _rt.tick_n      = 0;
    return {
        perf:          _perf,
        role:          deulo_mp_role(),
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
    if (_reset == true) { global.mp_probe = {}; }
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
    if (_on == true) {
        try {
            var _old = global[$ "mp_lab_rec"];
            if (_old != undefined) { time_source_destroy(_old.ts); }
            var _ts = time_source_create(time_source_game, 1, time_source_units_frames, mp_lab_rec_frame, [], -1);
            global.mp_lab_rec = { ts: _ts, n: 0, miss: 0, xs: [], ys: [], dt: [], last_t: get_timer() };
            time_source_start(_ts);
            return { recording: true, interval: deulo_mp_sync_interval() };
        } catch (_e) { global.mp_lab_rec = undefined; return { recording: false, error: string(_e) }; }
    }
    var _r = global[$ "mp_lab_rec"];
    if (_r == undefined) { return { recording: false, error: "not recording" }; }
    try { time_source_destroy(_r.ts); } catch (_e) { }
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
        recording: false, interval: deulo_mp_sync_interval(), frames: _r.n, no_ghost_frames: _r.miss,
        moved_frames: _chg,                          // frames the ghost moved: less than the walking frames = it stands still between updates
        step_mean: _mean, step_max: _step_max,
        step_cv: (_mean > 0) ? (sqrt(_var) / _mean) : 0, // 0 = even steps; higher = uneven
        hold_max_frames: _hold_max,                  // longest stand-still inside a walk
        frame_ms_mean: (array_length(_r.dt) > 0) ? (_dts / array_length(_r.dt)) : 0,
        frame_ms_max: _dtm,
    };
}

// P4 interval test: set the sync interval (frames between ticks) like the Co-op tab does. Writes the config; set 3 again afterwards.
function mp_lab_interval(_n) {
    deulo_mp_apply_interval(string(_n));
    return { interval: deulo_mp_sync_interval() };
}

// Back to the title screen the way the settings menu does it (SettingsMenu.gml:1187).
function mp_lab_to_title() {
    Game.exit_to_menu();
    return "ok";
}

// Host address and invite code as the Co-op tab fields set them.
function mp_lab_conn(_ip, _code) {
    deulo_mp_apply_ip(_ip);
    deulo_mp_apply_join_code(_code);
    return { ip: __deulo_multiplayer_runtime().host_ip, code: __deulo_multiplayer_runtime().join_code };
}

// Pretend to run another mod version ("" = the real one), to test the version notice without a second build.
function mp_lab_fake_version(_v) {
    global.mp_lab_mv = (string(_v) == "") ? undefined : string(_v);
    return global.mp_lab_mv;
}

// P0 spike (docs/PLAN-V6-NETCODE.md sections 3 and 8, native/shim-spike): round trip over the steam_* builtins through the LD_PRELOAD shim.
// steam_unlock_achievement("mp|io|<addr>|<cap>|<data>") sends and makes the shim write the echo into a GML buffer found by
// buffer_get_address, in the same call. A ping goes first: without the shim these names would reach real Steam (unknown achievement: false, no effect).
// Args: _n messages, optional _bytes payload size (default 20000).
// Buffer (fixed, little endian u32 fields): 0 magic | 4 cap | 8 count | 12 used | 16 seq | 20 drop | 24 proto | 28 up | 32.. count NUL-terminated messages.
function mp_lab_rd32(_buf, _off) {
    buffer_seek(_buf, buffer_seek_start, _off);
    var _b0 = buffer_read(_buf, buffer_u8);
    var _b1 = buffer_read(_buf, buffer_u8);
    var _b2 = buffer_read(_buf, buffer_u8);
    var _b3 = buffer_read(_buf, buffer_u8);
    return _b0 + _b1 * 256 + _b2 * 65536 + _b3 * 16777216;
}

function mp_lab_shim_roundtrip(_n, _bytes) {
    var _count = max(1, floor(_n));
    var _size = (_bytes == undefined) ? 20000 : max(0, floor(_bytes));
    var _res = { shim: false, sent: 0, received: 0, mismatched: 0, ms_total: 0, ms_per_msg: 0, us_send_poll_per_msg: 0, us_send_poll_max: 0,
                 answers: false, buffer_address: "", bit_path: false, error: "" };
    var _buf = undefined;
    try {
        _res.shim = steam_achievement_is_unlocked("mp|ping");
        if (!_res.shim) { _res.error = "ping unanswered: no shim loaded"; }
        else {
            steam_unlock_achievement("mp|reset");
            var _cap = _size + 64;
            _buf = buffer_create(_cap, buffer_fixed, 1);
            _res.buffer_address = string(buffer_get_address(_buf));
            var _pay = "x";
            while (string_length(_pay) < _size) { _pay += _pay; }
            _pay = string_copy(_pay, 1, _size);
            var _io = "mp|io|" + _res.buffer_address + "|" + string(_cap) + "|";
            var _us = 0;
            var _t0 = current_time();
            for (var _i = 0; _i < _count; _i++) {
                var _msg = string(_i) + ":" + _pay;
                buffer_seek(_buf, buffer_seek_start, 0);
                buffer_write(_buf, buffer_u32, 826429517);   // magic "MPB1" (0x3142504D)
                buffer_write(_buf, buffer_u32, _cap);
                buffer_write(_buf, buffer_u32, 99999);       // count: stays 99999 if the shim did not write
                var _t1 = get_timer();
                steam_unlock_achievement(_io + _msg);
                var _d = get_timer() - _t1;
                _us += _d;
                if (_d > _res.us_send_poll_max) { _res.us_send_poll_max = _d; }
                _res.sent += 1;
                if (mp_lab_rd32(_buf, 8) == 1) {
                    buffer_seek(_buf, buffer_seek_start, 32);
                    _res.received += 1;
                    if buffer_read(_buf, buffer_string) != _msg { _res.mismatched += 1; }
                }
            }
            _res.ms_total = current_time() - _t0;
            _res.ms_per_msg = _res.ms_total / _count;
            _res.us_send_poll_per_msg = _us / _count;
            _res.answers = (_res.received == _res.sent && _res.mismatched == 0);
            // 1-bit return path (GetAchievement), independent of buffer_get_address: 'a' = 0x61 = bits 1,0,0,0,0,1,1,0
            steam_unlock_achievement("mp|io|0|0|a");
            _res.bit_path = steam_achievement_is_unlocked("mp|ready") && steam_achievement_is_unlocked("mp|bit:0")
                && !steam_achievement_is_unlocked("mp|bit:1") && steam_achievement_is_unlocked("mp|bit:6");
            steam_unlock_achievement("mp|pop");
            steam_unlock_achievement("mp|stats");
        }
    } catch (_e) { _res.error = string(_e); }
    if (_buf != undefined) { buffer_delete(_buf); }
    mmapi_log_info(DEULO_MP_MOD, "shim roundtrip: sent " + string(_res.sent) + ", received " + string(_res.received) + ", mismatched "
        + string(_res.mismatched) + ", " + string(_res.ms_total) + " ms total, " + string(_res.ms_per_msg) + " ms/msg, send+poll "
        + string(_res.us_send_poll_per_msg) + " us/msg (max " + string(_res.us_send_poll_max) + "), answers " + string(_res.answers) + ", addr '" + _res.buffer_address
        + "', bit path " + string(_res.bit_path) + (_res.error == "" ? "" : ", error: " + _res.error));
    mmapi_log_flush(DEULO_MP_MOD);
    return _res;
}

// P0 spike control: steam_unlock_achievement("mp|" + _s), returns what the builtin returns to GML (e.g. "direct|1", "ret|0", "stats");
// "?x" asks steam_achievement_is_unlocked("mp|x") instead (e.g. "?memok": process_vm_readv allowed in this process).
function mp_lab_shim_cmd(_s) {
    var _c = string(_s);
    if (string_copy(_c, 1, 1) == "?") { return steam_achievement_is_unlocked("mp|" + string_delete(_c, 1, 1)); }
    return steam_unlock_achievement("mp|" + _c);
}

// P0 spike (plan section 8 points 2 and 3). One fixed buffer kept for the session (global.mp_lab_chan_buf): address type and text,
// unchanged since the first call; header read via buffer_u32 equals the buffer_u8 path; three queued messages come out of one pull as
// NUL-separated buffer_string reads; 65 524 B passes and 65 525 B is dropped and counted in the header; a buffer without magic is
// refused (sentinel count stays); in a 40-byte buffer a message that does not fit yet waits, one that can never fit is dropped.
function mp_lab_rdu32(_buf, _off) {
    buffer_seek(_buf, buffer_seek_start, _off);
    return buffer_read(_buf, buffer_u32);
}
function mp_lab_hdr(_buf, _cap, _magic) {
    buffer_seek(_buf, buffer_seek_start, 0);
    buffer_write(_buf, buffer_u32, _magic);
    buffer_write(_buf, buffer_u32, _cap);
    buffer_write(_buf, buffer_u32, 99999);   // count sentinel: stays if the shim wrote nothing
}
function mp_lab_shim_probe() {
    var _r = { shim: false, ret_ping: undefined, addr_type: "", addr_str: "", addr_int: false, addr_same_call: false, addr_same_session: false,
               since_first_ms: 0, u32_eq_u8: false, multi_count: -1, multi_used: -1, multi_text: "", max_len: -1, over_count: -1, over_drop: -1,
               nomagic_count: -1, small_count1: -1, small_count2: -1, small_text2: "", small_drop: -1, seq: -1, proto: -1, error: "" };
    var _cap = 65536 + 64;
    try {
        _r.shim = steam_achievement_is_unlocked("mp|ping");
        if (!_r.shim) { _r.error = "ping unanswered: no shim loaded"; }
        else {
            _r.ret_ping = steam_unlock_achievement("mp|ping");
            steam_unlock_achievement("mp|reset");
            if (global[$ "mp_lab_chan_buf"] == undefined) {
                global.mp_lab_chan_buf = buffer_create(_cap, buffer_fixed, 1);
                global.mp_lab_chan_addr = string(buffer_get_address(global.mp_lab_chan_buf));
                global.mp_lab_chan_t0 = current_time();
            }
            var _buf = global.mp_lab_chan_buf;
            var _a = buffer_get_address(_buf);
            _r.addr_type = typeof(_a);
            _r.addr_str = string(_a);
            _r.addr_int = is_real(_a);   // ptr in this VM: string() gives "<user_data 0x...>", floor() throws (06.12.2026)
            _r.addr_same_call = (string(buffer_get_address(_buf)) == _r.addr_str);
            _r.addr_same_session = (_r.addr_str == global.mp_lab_chan_addr);
            _r.since_first_ms = current_time() - global.mp_lab_chan_t0;
            var _io = "mp|io|" + _r.addr_str + "|" + string(_cap) + "|";
            // three queued, one pull
            steam_unlock_achievement("mp|io|0|0|one");
            steam_unlock_achievement("mp|io|0|0|two");
            steam_unlock_achievement("mp|io|0|0|three");
            mp_lab_hdr(_buf, _cap, 826429517);
            steam_unlock_achievement(_io);
            _r.multi_count = mp_lab_rd32(_buf, 8);
            _r.multi_used = mp_lab_rd32(_buf, 12);
            _r.u32_eq_u8 = (mp_lab_rdu32(_buf, 8) == _r.multi_count) && (mp_lab_rdu32(_buf, 12) == _r.multi_used)
                && (mp_lab_rdu32(_buf, 0) == 826429517) && (mp_lab_rdu32(_buf, 4) == _cap);
            buffer_seek(_buf, buffer_seek_start, 32);
            _r.multi_text = buffer_read(_buf, buffer_string) + "," + buffer_read(_buf, buffer_string) + "," + buffer_read(_buf, buffer_string);
            // 65 524 B passes, 65 525 B is dropped
            var _pay = "x";
            while (string_length(_pay) < 65536) { _pay += _pay; }
            mp_lab_hdr(_buf, _cap, 826429517);
            steam_unlock_achievement(_io + string_copy(_pay, 1, 65524));
            if (mp_lab_rd32(_buf, 8) == 1) { buffer_seek(_buf, buffer_seek_start, 32); _r.max_len = string_length(buffer_read(_buf, buffer_string)); }
            mp_lab_hdr(_buf, _cap, 826429517);
            steam_unlock_achievement(_io + string_copy(_pay, 1, 65525));
            _r.over_count = mp_lab_rd32(_buf, 8);
            _r.over_drop = mp_lab_rd32(_buf, 20);
            // no magic: refused, sentinel stays
            mp_lab_hdr(_buf, _cap, 0);
            steam_unlock_achievement(_io + "x");
            _r.nomagic_count = mp_lab_rd32(_buf, 8);
            steam_unlock_achievement("mp|pop");
            // 40-byte buffer: "a" fits, "bbbbbb" waits for the next pull, 20 KB can never fit and is dropped
            var _small = buffer_create(40, buffer_fixed, 1);
            var _ios = "mp|io|" + string(buffer_get_address(_small)) + "|40|";
            steam_unlock_achievement("mp|io|0|0|a");
            steam_unlock_achievement("mp|io|0|0|bbbbbb");
            mp_lab_hdr(_small, 40, 826429517);
            steam_unlock_achievement(_ios);
            _r.small_count1 = mp_lab_rd32(_small, 8);
            mp_lab_hdr(_small, 40, 826429517);
            steam_unlock_achievement(_ios);
            _r.small_count2 = mp_lab_rd32(_small, 8);
            buffer_seek(_small, buffer_seek_start, 32);
            _r.small_text2 = buffer_read(_small, buffer_string);
            steam_unlock_achievement("mp|io|0|0|" + string_copy(_pay, 1, 20000));
            mp_lab_hdr(_small, 40, 826429517);
            steam_unlock_achievement(_ios);
            _r.small_drop = mp_lab_rd32(_small, 20);
            _r.seq = mp_lab_rd32(_small, 16);
            _r.proto = mp_lab_rd32(_small, 24);
            buffer_delete(_small);
            steam_unlock_achievement("mp|stats");
        }
    } catch (_e) { _r.error = string(_e); }
    mmapi_log_info(DEULO_MP_MOD, "shim probe: " + json_stringify(_r));
    mmapi_log_flush(DEULO_MP_MOD);
    return _r;
}

// P0 spike: what GML can make of the ptr that buffer_get_address returns (every conversion on its own, errors kept as text; no
// closures, this VM's methods do not capture locals). buffer_u64: writing the ptr into a buffer and reading the 8 bytes back would give
// the raw address (exact in a double below 2^53).
function mp_lab_shim_addr() {
    var _buf = buffer_create(64, buffer_fixed, 1);
    buffer_seek(_buf, buffer_seek_start, 0);
    buffer_write(_buf, buffer_u32, 826429517);   // magic, so "mp|dump" can tell whether the printed address points at the data
    var _a = buffer_get_address(_buf);
    var _r = {};
    try { _r.s = string(_a); } catch (_e) { _r.s = "ERR " + string(_e); }
    try { _r.int64 = string(int64(_a)); } catch (_e) { _r.int64 = "ERR " + string(_e); }
    try { _r.real = string(real(_a)); } catch (_e) { _r.real = "ERR " + string(_e); }
    try { _r.fmt = string_format(_a, 20, 0); } catch (_e) { _r.fmt = "ERR " + string(_e); }
    try { _r.json = json_stringify({ p: _a }); } catch (_e) { _r.json = "ERR " + string(_e); }
    try { _r.eq_self = string(_a == _a); } catch (_e) { _r.eq_self = "ERR " + string(_e); }
    try { _r.eq_again = string(_a == buffer_get_address(_buf)); } catch (_e) { _r.eq_again = "ERR " + string(_e); }
    try { _r.plus = string(_a + 0); } catch (_e) { _r.plus = "ERR " + string(_e); }
    try {
        buffer_seek(_buf, buffer_seek_start, 0);
        buffer_write(_buf, buffer_u64, _a);
        _r.u64 = string(mp_lab_rd32(_buf, 0)) + "+" + string(mp_lab_rd32(_buf, 4)) + "*2^32";
    } catch (_e) { _r.u64 = "ERR " + string(_e); }
    try { _r.dump = string(steam_unlock_achievement("mp|dump|" + string(_a))); } catch (_e) { _r.dump = "ERR " + string(_e); }
    buffer_delete(_buf);
    mmapi_log_info(DEULO_MP_MOD, "shim addr: " + json_stringify(_r));
    mmapi_log_flush(DEULO_MP_MOD);
    return _r;
}

// P0 spike, reply path without an address: steam_unlock_achievement("mp|env|<msg>") makes the shim setenv(MOMI_MP_IN), GML reads it back
// with environment_get_variable (the game uses that builtin itself, Init.gml:1). Times per call in us (get_timer): send, read, and a
// plain send "mp|io|0|0|<msg>" for comparison; mean and max over _n rounds of _bytes (default 20000).
function mp_lab_shim_env_roundtrip(_n, _bytes) {
    var _count = max(1, floor(_n));
    var _size = (_bytes == undefined) ? 20000 : max(0, floor(_bytes));
    var _r = { shim: false, env_unset: "", sent: 0, received: 0, mismatched: 0, us_send: 0, us_send_max: 0, us_read: 0, us_read_max: 0,
               us_plain_send: 0, us_plain_send_max: 0, ms_total: 0, error: "" };
    try {
        _r.shim = steam_achievement_is_unlocked("mp|ping");
        if (!_r.shim) { _r.error = "ping unanswered: no shim loaded"; }
        else {
            _r.env_unset = string(environment_get_variable("MOMI_MP_NEVER_SET"));
            var _pay = "x";
            while (string_length(_pay) < _size) { _pay += _pay; }
            _pay = string_copy(_pay, 1, _size);
            var _t0 = current_time();
            for (var _i = 0; _i < _count; _i++) {
                var _msg = string(_i) + ":" + _pay;
                var _t1 = get_timer();
                steam_unlock_achievement("mp|env|" + _msg);
                var _t2 = get_timer();
                var _got = environment_get_variable("MOMI_MP_IN");
                var _t3 = get_timer();
                steam_unlock_achievement("mp|io|0|0|" + _msg);
                var _t4 = get_timer();
                _r.sent += 1;
                if (_got == _msg) { _r.received += 1; } else { _r.mismatched += 1; }
                _r.us_send += _t2 - _t1; if (_t2 - _t1 > _r.us_send_max) { _r.us_send_max = _t2 - _t1; }
                _r.us_read += _t3 - _t2; if (_t3 - _t2 > _r.us_read_max) { _r.us_read_max = _t3 - _t2; }
                _r.us_plain_send += _t4 - _t3; if (_t4 - _t3 > _r.us_plain_send_max) { _r.us_plain_send_max = _t4 - _t3; }
                steam_unlock_achievement("mp|pop");
            }
            _r.ms_total = current_time() - _t0;
            _r.us_send /= _count; _r.us_read /= _count; _r.us_plain_send /= _count;
            steam_unlock_achievement("mp|stats");
        }
    } catch (_e) { _r.error = string(_e); }
    mmapi_log_info(DEULO_MP_MOD, "shim env roundtrip " + string(_count) + "x" + string(_size) + " B: " + json_stringify(_r));
    mmapi_log_flush(DEULO_MP_MOD);
    return _r;
}

function mp_lab_register() {
    try {
        mmapi_debug_register_fn("mp_lab_interval", mp_lab_interval, { description: "set the sync interval in frames (lab test, writes the config)" });
        mmapi_debug_register_fn("mp_lab_ghost_rec", mp_lab_ghost_rec, { description: "per-frame partner ghost record (true starts, false stops and returns numbers)" });
        mmapi_debug_register_fn("mp_lab_probe", mp_lab_probe, { description: "instant-sync hook counters (arg true resets)" });
        mmapi_debug_register_fn("mp_lab_conn", mp_lab_conn, { description: "set host IP and join code like the Co-op tab" });
        mmapi_debug_register_fn("mp_lab_fake_version", mp_lab_fake_version, { description: "send another mod version to the partner" });
        mmapi_debug_register_fn("mp_lab_use", mp_lab_use, { description: "use toolbar slot on a nearby cell" });
        mmapi_debug_register_fn("mp_lab_info", mp_lab_info, { description: "cell contents" });
        mmapi_debug_register_fn("mp_lab_where", mp_lab_where, { description: "player location and cell" });
        mmapi_debug_register_fn("mp_lab_find_hoe", mp_lab_find_hoe, { description: "nearest tillable tile offset" });
        mmapi_debug_register_fn("mp_lab_find_chest", mp_lab_find_chest, { description: "nearest chest cell" });
        mmapi_debug_register_fn("mp_lab_chest_set", mp_lab_chest_set, { description: "set a chest slot" });
        mmapi_debug_register_fn("mp_lab_ichests", mp_lab_ichests, { description: "chests in unsaved rooms: standing, pending, kept, saved" });
        mmapi_debug_register_fn("mp_lab_chest_get", mp_lab_chest_get, { description: "chest contents" });
        mmapi_debug_register_fn("mp_lab_hearts", mp_lab_hearts, { description: "add/read NPC heart points" });
        mmapi_debug_register_fn("mp_lab_count", mp_lab_count, { description: "count of an item in the inventory" });
        mmapi_debug_register_fn("mp_lab_story", mp_lab_story, { description: "scene/quest/spell/requirement state" });
        mmapi_debug_register_fn("mp_lab_read_letter", mp_lab_read_letter, { description: "read an inbox letter like a tap" });
        mmapi_debug_register_fn("mp_lab_box", mp_lab_box, { description: "fill/read a quest turn-in box" });
        mmapi_debug_register_fn("mp_lab_museum", mp_lab_museum, { description: "museum state of an item" });
        mmapi_debug_register_fn("mp_lab_museum_basket", mp_lab_museum_basket, { description: "put an item into the museum basket" });
        mmapi_debug_register_fn("mp_lab_museum_donate", mp_lab_museum_donate, { description: "press Donate in the museum menu" });
        mmapi_debug_register_fn("mp_lab_seal", mp_lab_seal, { description: "add to/read a seal offering" });
        mmapi_debug_register_fn("mp_lab_scene", mp_lab_scene, { description: "scene history, fact and seal rewards" });
        mmapi_debug_register_fn("mp_lab_intro", mp_lab_intro, { description: "scene lockstep, gate and hold state" });
        mmapi_debug_register_fn("mp_lab_qtarget", mp_lab_qtarget, { description: "location a quest cutscene target points at (-7777 held)" });
        mmapi_debug_register_fn("mp_lab_ghost", mp_lab_ghost, { description: "partner ghost position and scene pairing" });
        mmapi_debug_register_fn("mp_lab_presence", mp_lab_presence, { description: "presence state: connection, toasts, name tag, pending leave" });
        mmapi_debug_register_fn("mp_lab_trigger", mp_lab_trigger, { description: "arm a scene trigger on the player" });
        mmapi_debug_register_fn("mp_lab_stable_build", mp_lab_stable_build, { description: "build a stable on the farm" });
        mmapi_debug_register_fn("mp_lab_animal_buy", mp_lab_animal_buy, { description: "adopt an adult into a stable" });
        mmapi_debug_register_fn("mp_lab_animal_do", mp_lab_animal_do, { description: "pet/feed/treat/daycare/sell an animal" });
        mmapi_debug_register_fn("mp_lab_fetus", mp_lab_fetus, { description: "fetus due next day" });
        mmapi_debug_register_fn("mp_lab_animals", mp_lab_animals, { description: "stables, animals, mangers, products" });
        mmapi_debug_register_fn("mp_lab_manger_put", mp_lab_manger_put, { description: "feed into the room's manger" });
        mmapi_debug_register_fn("mp_lab_enter", mp_lab_enter, { description: "enter a stable" });
        mmapi_debug_register_fn("mp_lab_farm", mp_lab_farm, { description: "go to the farm" });
        mmapi_debug_register_fn("mp_lab_items", mp_lab_items, { description: "loose items in the room" });
        mmapi_debug_register_fn("mp_lab_take_item", mp_lab_take_item, { description: "step onto the first loose item" });
        mmapi_debug_register_fn("mp_lab_npc", mp_lab_npc, { description: "NPC hearts, flags, status" });
        mmapi_debug_register_fn("mp_lab_gift", mp_lab_gift, { description: "gift an item to an NPC" });
        mmapi_debug_register_fn("mp_lab_talk", mp_lab_talk, { description: "record a daily talk" });
        mmapi_debug_register_fn("mp_lab_propose", mp_lab_propose, { description: "propose to an NPC" });
        mmapi_debug_register_fn("mp_lab_fact", mp_lab_fact, { description: "read a world fact" });
        mmapi_debug_register_fn("mp_lab_storage", mp_lab_storage, { description: "chest registry size and craftable qty" });
        mmapi_debug_register_fn("mp_lab_resync", mp_lab_resync, { description: "joiner: request the host world again" });
        mmapi_debug_register_fn("mp_lab_erase", mp_lab_erase, { description: "erase the object on a cell" });
        mmapi_debug_register_fn("mp_lab_ground", mp_lab_ground, { description: "units of an item on the ground here" });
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
        mmapi_debug_register_fn("mp_lab_session", mp_lab_session, { description: "session, day and event-stream state" });
        mmapi_debug_register_fn("mp_lab_to_title", mp_lab_to_title, { description: "quit to the title screen" });
        mmapi_debug_register_fn("mp_lab_ground_all", mp_lab_ground_all, { description: "all item stacks on the ground in this room" });
        mmapi_debug_register_fn("mp_lab_role", mp_lab_role, { description: "set off/host/join" });
        mmapi_debug_register_fn("mp_lab_partner_give", mp_lab_partner_give, { description: "give toolbar slot item to the partner" });
        mmapi_debug_register_fn("mp_lab_partner_kiss", mp_lab_partner_kiss, { description: "kiss the partner" });
        mmapi_debug_register_fn("mp_lab_marriage", mp_lab_marriage, { description: "bond, questions, ring, scroll" });
        mmapi_debug_register_fn("mp_lab_bond", mp_lab_bond, { description: "set the bond on both sides" });
        mmapi_debug_register_fn("mp_lab_bond_reset", mp_lab_bond_reset, { description: "bond back to none (lab only)" });
        mmapi_debug_register_fn("mp_lab_ask", mp_lab_ask, { description: "Ask Out / propose to the partner" });
        mmapi_debug_register_fn("mp_lab_popup", mp_lab_popup, { description: "tap yes/no in the open popup" });
        mmapi_debug_register_fn("mp_lab_cal_pick", mp_lab_cal_pick, { description: "pick a day in the open calendar" });
        mmapi_debug_register_fn("mp_lab_give", mp_lab_give, { description: "give an item to this player" });
        mmapi_debug_register_fn("mp_lab_shim_roundtrip", mp_lab_shim_roundtrip, { description: "P0 spike: n round trips through the LD_PRELOAD shim (optional payload bytes)" });
        mmapi_debug_register_fn("mp_lab_shim_probe", mp_lab_shim_probe, { description: "P0 spike: address, header, multi-message, size limits, refused buffer" });
        mmapi_debug_register_fn("mp_lab_shim_addr", mp_lab_shim_addr, { description: "P0 spike: conversions of the buffer_get_address ptr" });
        mmapi_debug_register_fn("mp_lab_shim_env_roundtrip", mp_lab_shim_env_roundtrip, { description: "P0 spike: n round trips, reply via environment_get_variable (optional payload bytes)" });
        mmapi_debug_register_fn("mp_lab_shim_cmd", mp_lab_shim_cmd, { description: "P0 spike: steam_unlock_achievement(\"mp|\" + arg), returns the builtin's value" });
    } catch (_e) {
        show_debug_message("[MOMI-MP] lab helpers not registered: " + string(_e));
    }
}
