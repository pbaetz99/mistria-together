#macro MP_WORLD_SNAPSHOT_VER 1
#macro MP_WORLD_SNAPSHOT_FILE "/world_snapshot.json"
#macro MP_WORLD_TERRAIN_FILE  "/world_farm_terrain.bin"

function mp_serialize_world_facts() {
    var _f = T2R.read_world();
    if (mp_is_host()) { mp_prog_fact_base_from(_f); } // she gets exactly these: his baseline from the same moment (KERN-19)
    return {
        facts:     _f,
        expirator: T2R.schedule_serialize_expirator(),
    };
}

global.mp_world_adopted = false;

// Items on the ground of a grid: the stored ones plus, for the current room's grid, the live ones
// (the game stores those only when the room ends, Items.gml:687). A building interior is not its template.
function mp_world_lost_items(_grid) {
    if mp_is_host() { mp_lost_name(_grid); }
    var _shared = List(); // a private stack (quest loot) stays with its owner, also while stored
    var _gids = [];
    for (var _i = 0; _i < _grid.lost_items.count(); _i++) {
        var _e = _grid.lost_items.get(_i);
        if (!(_e.items[$ "mp_private"] ?? false)) { _shared.push(_e); array_push(_gids, mp_lost_gid(_e)); }
    }
    var out = serialize_lost_items(_shared);
    // The id travels with the stack ("g"): the joiner's copy is rebuilt from x/y and a home room moves stacks (Grid.gml:520),
    // so an id she made up again would not match the host's, and her scan would report every stack as new (a twin each time).
    for (var _k = 0; _k < array_length(out); _k++) { if is_string(_gids[_k]) { out[_k].g = _gids[_k]; } }
    if _grid == GRID {
        with obj_item {
            if (!(self[$ "mp_private"] ?? false)) {
                var _fly = self.move_x || self.move_y;
                var _g = self[$ "mp_gid"];
                // A stack still flying without an id stays out of the copy: its landing spot and number are the host's to
                // pick, and its isp after the landing is newer than the copy (ev_seq), so the joiner gets it replayed.
                if (!_fly || is_string(_g)) {
                    var _o = { x: _fly ? self.final_x : self.x, y: _fly ? self.final_y : self.y, items: mp_serialize_obj_item(self) };
                    if is_string(_g) { _o.g = _g; }
                    array_push(out, _o);
                }
            }
        }
    }
    return out;
}

// deserialize_lost_items plus the ids: they ride on the item list, which the game keeps when it stores and restores the stack.
function mp_world_load_lost(_arr) {
    var _l = deserialize_lost_items(_arr);
    for (var _i = 0; _i < array_length(_arr); _i++) {
        if is_string(_arr[_i][$ "g"]) { _l.get(_i).items.mp_gid = _arr[_i].g; }
    }
    return _l;
}

// One place of the copy: { entry: { loc, lost, data }, terrain: the farm's ground went to MP_WORLD_TERRAIN_FILE }.
function mp_world_loc_entry(i) {
    var blob = create_grid_serialization_data(GRIDS[i]);
    var _terrain = false;
    if blob[$ "terrain_buffer"] != undefined {
        buffer_save(blob.terrain_buffer, mp_dir() + MP_WORLD_TERRAIN_FILE);
        buffer_delete(blob.terrain_buffer);
        blob.terrain_buffer = undefined;
        _terrain = true;
    }
    return { terrain: _terrain, entry: {
        loc:  i,
        lost: mp_world_lost_items(GRIDS[i]),
        data: {
            object_list: blob.object_list,
            inventories: blob.inventories,
            size_x:      blob.size_x,
            size_y:      blob.size_y,
            location_id: blob.location_id,
            dyn_index:   blob.dyn_index,
        },
    } };
}

function mp_world_serialize() {
    if GRIDS == undefined { return -1; }
    if !instance_exists(obj_ari) { return -1; }
    mp_chest_scan_open(true); // a stack on his cursor: its emptied slot counts as sent, or putting it back would be no change and she keeps it empty
    var _tb = get_timer(); // the build, the stringify and the write of the copy, each in the diag reports (AP-46: 0.33 s on the host)

    var _fh = mt_fh_snapshot_part();      // her figure from the host's file, only with the config key farmhand (MpFarmhand.gml); first: it may clear a spare seed off the ground

    var locations = [];
    var farm_terrain_saved = false;

    for (var i = 0; i < LocationId.LEN; i++) {
        if i == LocationId.Dungeon { continue; }
        if GRIDS[i] == undefined { continue; }
        if LOCATIONS[i].serializable == false { continue; }

        var _e = mp_world_loc_entry(i);
        if _e.terrain { farm_terrain_saved = true; }
        array_push(locations, _e.entry);
    }

    mp_job_done("wc_locs", _tb); _tb = get_timer(); // the places (create_grid_serialization_data), apart from the rest of the build
    var dyn_grids = [];
    if DYNAMIC_GRIDS != undefined {
        for (var di = 0; di < DYNAMIC_GRIDS.count(); di++) {
            var dg = DYNAMIC_GRIDS.get(di);
            if dg == undefined {
                array_push(dyn_grids, { nil: true });
                continue;
            }
            var dblob = create_grid_serialization_data(dg);
            if dblob[$ "terrain_buffer"] != undefined {
                buffer_delete(dblob.terrain_buffer);
                dblob.terrain_buffer = undefined;
            }
            array_push(dyn_grids, {
                object_list: dblob.object_list,
                inventories: dblob.inventories,
                size_x:      dblob.size_x,
                size_y:      dblob.size_y,
                location_id: dblob.location_id,
                dyn_index:   dblob.dyn_index,
                lost:        mp_world_lost_items(dg), // animal products wait here (Stable.gml:463)
            });
        }
    }

    mp_job_done("wc_dyn", _tb); _tb = get_timer();
    var header = {
        weather:          WEATHER.serialize(),
        cal:              CALENDAR.time,
        clk:              CLOCK.time,
        farm_expanded:    FARM_EXPANDED,
        home_upgrade:     DECOR.size_upgrade,
        upper_floor:      DECOR.upper_floor,
        home_variant:     DECOR.variant,
        floorings:        DECOR.serialize_floorings(),
        wallpapers:       DECOR.serialize_wallpapers(),
        has_farm_terrain: farm_terrain_saved,
        max_dungeon:      MAXIMUM_REACHED_DUNGEON_LEVEL,
        farm_name:        string(ARI.farm_name), // the host decides it (joiner: MpSaves mt_farm_lock)
        ext:              mp_ext_id(),           // the copy names locations by number (MpExt.gml mp_ext_snapshot_ok)
    };
    var _lh = mt_lobby_run_head(); // the host's rules and the id of his lobby: she has them before her first tick in the world
    if (is_struct(_lh)) { header.rules = _lh.rules; header.sid = _lh.sid; }

    var snapshot = {
        ver:       MP_WORLD_SNAPSHOT_VER,
        host_pid:  mp_client_id(),
        ev_seq:    global.mp_ev_seq,     // host events after this are not in the snapshot
        ev_sess:   global.mp_ev_session,
        joiner_ack:  mp_world_joiner_mark(),  // her events up to here are in this copy; she replays the rest herself (mp_world_replay_own)
        joiner_sess: mp_world_joiner_sess(),
        cgv:       mp_cgive_out(),       // chest races he settled she has not acked: she settles each once (mp_cgive_copy)
        iaw:       mp_items_award_out(), // stacks he gave her she has not confirmed: she takes them once (mp_items_award_apply)
        ftd:       global.mp_ftrap_done,  // his answers to her fish trap asks: an answer the copy overtook settles her ask (mp_prog_ftrap_copy)
        header:    header,
        dyn_grids: dyn_grids,
        locations: locations,
        world_facts: mp_serialize_world_facts(),
        scene_history: MIST.scene_history.keys(),
        daycare: DAYCARE != undefined ? serialize_daycare() : undefined,
    };

    mp_ev_hold(snapshot.ev_seq); // events after this one must stay in our list until the joiner has applied the copy
    try { mt_cl_end("copy built"); } catch (_ce) { mp_prog_err("claims", _ce); } // MpClaims.gml; the copy must still go out
    global.mp_snap_jack = snapshot.joiner_ack; // and hers after her mark in her list (mp_ev_ack)
    mp_progress_snapshot_build(snapshot); // MP_PROGRESS_HOOK
    mp_ich_snapshot_build(snapshot);      // chests in rooms the game does not save (MpChests.gml)
    if (_fh != undefined) { snapshot.farmhand = _fh; }
    mt_sorter_snapshot_build(snapshot);   // chest names (MpSorter.gml)
    mt_wr_snapshot_build(snapshot);       // story props (MpWorldRolls.gml)
    mt_wf_snapshot_build(snapshot);       // the lost and found (MpWorldFacts.gml)
    mp_job_done("wc_build", _tb); _tb = get_timer();
    var _text = json_stringify(snapshot); // compact, as out.json: save_json_file pretty-prints 2 MB on the main thread
    mp_job_done("wc_json", _tb); _tb = get_timer();
    save_text_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, _text);
    mp_job_done("wc_save", _tb);
    show_debug_message("[MT] world snapshot written: "
        + string(array_length(locations)) + " locations, "
        + string(array_length(dyn_grids)) + " dyn grids, farm_terrain="
        + string(farm_terrain_saved));
    return array_length(locations);
}

// initialize_grid appends the room's dig-site and forageable cells to lists that live for the whole session (GridInitialize.gml:10-27).
// Every world copy builds the grids anew, so without this reset each cell is listed once more per copy: spawn_dig_sites then
// picks one cell twice and logs "couldn't spawn a dig site" (Archaeology.gml:198), forageables count twice too.
function mp_initialize_grid(_loc, _dyn = undefined) {
    ARCHAEOLOGY.dig_sites_per_room[_loc] = undefined;
    FORAGEABLES.candidate_positions[_loc] = undefined;
    return initialize_grid(_loc, _dyn);
}

// The joiner's private stacks (quest loot overflow) are in no sync list, so the host's world would wipe them. Taken before the
// copy: the ones lying in this room (loc -1) and the stored ones of every room; put back after it by mp_world_restore_private.
// The tag on the item list counts: at wake-up the game has just restored them and no scan has tagged the instance yet.
function mp_world_keep_private() {
    var _out = [];
    with obj_item {
        if (self.items[$ "mp_private"] ?? false) { array_push(_out, { loc: -1, x: self.x, y: self.y, items: self.items, scene: self[$ "mist_id"] != undefined }); }
    }
    if (GRIDS == undefined) { return _out; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if (_g == undefined) { continue; }
        for (var _j = 0; _j < _g.lost_items.count(); _j++) {
            var _e = _g.lost_items.get(_j);
            if (_e.items[$ "mp_private"] ?? false) { array_push(_out, { loc: _i, grid: _g, x: _e.x, y: _e.y, items: _e.items }); }
        }
    }
    return _out;
}

// _room_cleared: the live items of this room were destroyed (the copy brought its own ground list), so they go back as stored
// ones; the stored ones return only to a grid the copy replaced.
function mp_world_restore_private(_kept, _room_cleared) {
    for (var _i = 0; _i < array_length(_kept); _i++) {
        var _k = _kept[_i], _g = undefined;
        if (_k.loc == -1) { if (_room_cleared) { _g = GRID; } }
        else if (GRIDS[_k.loc] != _k.grid) { _g = GRIDS[_k.loc]; }
        if (_g != undefined) { _g.lost_items.push({ x: _k.x, y: _k.y, items: _k.items }); }
    }
}

// Her private stacks as slots of the figure's section "inv": bag and ground are one state, so a load brings both back or neither (lab fixload 23.12.2026:
// a photo picked up after the morning state was gone, 4 of 4). shortcut: at most MT_FH_SLOTS_MAX stacks, and none in a barn or coop (as mp_world_keep_private).
function mt_priv_read() {
    var _out = [], _l = mp_world_keep_private();
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _n = _l[_i].items.count();
        if (_n < 1 || _l[_i][$ "scene"] == true) { continue; } // a running scene's own drop: its end gives it (mp_scene_clean_up), saved here the scene played again would give a second one
        var _it = _l[_i].items.first(), _max = clamp(_it.prototype.max_stack ?? 999, 1, 999);
        while (_n > 0 && array_length(_out) < MT_FH_SLOTS_MAX) {
            array_push(_out, { required_tags: [], item: _it.serialize(), count: min(_n, _max) });
            _n -= _max;
        }
    }
    return _out;
}

// A stack of hers at her feet, stored: the room is entered again right after the copy.
function mt_priv_lay(_items) {
    _items.mp_private = true;
    GRID.lost_items.push({ x: obj_ari.x, y: obj_ari.y, items: _items });
}

// After a world copy, on its ground. _kept: what lay there as hers before. _fig: the applied figure's "priv" (mt_fh_apply), undefined: no figure came,
// or one from before it had them: _kept goes back. Else the figure's stacks replace hers like its bag does. Returns what lies there now.
function mt_priv_after_copy(_kept, _fig, _room_cleared) {
    if (_fig == undefined) { mp_world_restore_private(_kept, _room_cleared); return _kept; }
    with obj_item { if (self.items[$ "mp_private"] ?? false) { instance_destroy(self); } }
    var _out = [];
    for (var _i = 0; _i < array_length(_fig); _i++) {
        if (_fig[_i][$ "item"] == undefined) { continue; }
        var _l = List();
        for (var _n = 0; _n < _fig[_i].count; _n++) { _l.push(deserialize_live_item(_fig[_i].item)); }
        mt_priv_lay(_l);
        array_push(_out, { items: _l });
    }
    return _out;
}

// _locs: only these places (a partial copy, AP-51); undefined: all.
function mp_collect_turn_in_boxes(_locs = undefined) {
    var _out = [];
    if GRIDS == undefined { return _out; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if _g == undefined || (_locs != undefined && !array_contains(_locs, _i)) { continue; }
        var _seen = {};
        var _wn = _g.dims.x * _g.dims.y;
        for (var _ni = 0; _ni < _wn; _ni++) {
            if _g.node_object_id[_ni] != ObjectId.TurnInBox { continue; }
            var _p = _g.node_parent[_ni];
            if _p == undefined { continue; }
            var _key = string(_p.top_left_x) + ":" + string(_p.top_left_y);
            if _seen[$ _key] != undefined { continue; }
            _seen[$ _key] = true;
            try {
                var _invlist = List();
                var _obj = create_grid_object_serialization_data(_p, _invlist);
                array_push(_out, { loc: _i, obj: _obj, invs: _invlist.to_array() });
            } catch (_ce) {
                show_debug_message("[MT] capture turn-in box @ " + string(_i) + " failed: " + string(_ce));
            }
        }
    }
    return _out;
}

function mp_strip_turn_in_boxes(_locs = undefined) {
    if GRIDS == undefined { return; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if _g == undefined || (_locs != undefined && !array_contains(_locs, _i)) { continue; }
        var _wn = _g.dims.x * _g.dims.y;
        for (var _ni = 0; _ni < _wn; _ni++) {
            if _g.node_object_id[_ni] != ObjectId.TurnInBox { continue; }
            // contents live on in the reinserted copy; erasing a full box drops them (GridUtils.gml:287)
            var _p = _g.node_parent[_ni];
            if _p != undefined && _p[$ "inventory"] != undefined { _p.inventory.drain(); }
            try { erase_object_node(_g, _ni); }
            catch (_ee) { show_debug_message("[MT] strip turn-in box @ " + string(_i) + " failed: " + string(_ee)); }
        }
    }
}

function mp_reinsert_turn_in_boxes(_boxes) {
    for (var _b = 0; _b < array_length(_boxes); _b++) {
        var _entry = _boxes[_b];
        if _entry.loc < 0 || _entry.loc >= array_length(GRIDS) { continue; }
        var _g = GRIDS[_entry.loc];
        if _g == undefined { continue; }
        try {
            var _invs = (_entry[$ "invs"] != undefined) ? _entry.invs : [];
            for (var _ii = 0; _ii < array_length(_invs); _ii++) {
                var _arr = _invs[_ii];
                var _inv = Inventory(array_length(_arr));
                _inv.deserialize(_arr);
                _invs[_ii] = _inv;
            }
            _g.load_objects([_entry.obj], _invs);
        } catch (_re) {
            show_debug_message("[MT] reinsert turn-in box @ " + string(_entry.loc) + " failed: " + string(_re));
        }
    }
}

function mp_is_personal_fact(_name) {
    return mp_progress_is_personal_fact(_name); // MP_PROGRESS_HOOK
}

// The engine's expirator text (T2R.schedule_serialize_expirator), as lab 12 showed it (tests/lab/runs/2026-12-16-heard-gates/G1-expirator-units.txt):
// compact JSON [[time,{"WriteBack":{"lhs":"<fact>","rhs":{..},"operator":"Set"}}],..] in no order; entries meet at "}}],[". It also holds
// [time,{"Action":{"type":..,"content":..}}] (lab 11, 20.12.2026: routine, can_talk), the game's T2Action (T2r.gml parse_t2_action), always an
// object, so an entry ends in "}}" too. The fact name of a WriteBack entry, "" for an entry of another kind, undefined if the piece (an entry
// without its brackets) is not [time,{"<kind>":..}].
function mt_exp_lhs(_piece) {
    var _p = string_pos(",{\"", _piece);
    if (_p < 2) { return undefined; }
    for (var _i = 1; _i < _p; _i++) {
        var _c = ord(string_char_at(_piece, _i)); // numbers, not a string ordering: the engine throws on that
        if (_c < 48 || _c > 57) { return undefined; }
    }
    var _m = "{\"WriteBack\":{\"lhs\":\"";
    if (string_copy(_piece, _p + 1, string_length(_m)) != _m) { return ""; } // an Action or another kind: the world's, never a heard line
    var _rest = string_delete(_piece, 1, _p + string_length(_m)), _q = string_pos("\"", _rest);
    return (_q > 0) ? string_copy(_rest, 1, _q - 1) : undefined;
}

// The entries of an expirator text as pieces, or undefined unless the whole text is exactly that shape (nothing is guessed: a text the engine
// cannot read throws "failed to deserialize expirator!").
function mt_exp_pieces(_t) {
    var _sep = "}}],[";
    if (!is_string(_t) || string_length(_t) < 12 || string_copy(_t, 1, 2) != "[[" || string_copy(_t, string_length(_t) - 3, 4) != "}}]]") { return undefined; }
    var _rest = string_copy(_t, 3, string_length(_t) - 6), _out = [], _p = string_pos(_sep, _rest);
    while (_p > 0) {
        array_push(_out, string_copy(_rest, 1, _p - 1));
        _rest = string_delete(_rest, 1, _p + string_length(_sep) - 1);
        _p = string_pos(_sep, _rest);
    }
    array_push(_out, _rest);
    for (var _i = 0; _i < array_length(_out); _i++) { if (mt_exp_lhs(_out[_i]) == undefined) { return undefined; } }
    return _out;
}

// Facts with an expiry that are each player's own: the heard lines and her festival invitation (MpProgress.gml mp_prog_fest_fact).
function mt_exp_hers(_lhs) {
    return string_pos(MT_FH_HEARD_PREFIX, _lhs) == 1 || mp_prog_fest_fact(_lhs);
}

// The expirator a world copy sets: the host's entries of every kind (world WriteBacks, Actions), except those for her personal facts
// (mt_exp_hers), plus hers for them.
// The host's entry would unset her fact at his time, and hers would be lost with the replaced list (the mod's own stamps, MpFarmhand.gml, only
// take a fact back, they never set it). Text that is not the proven shape stays as the host sent it. shortcut: when nothing would be left the host
// text stays whole (the engine's text for an empty list is not proven; his "[]" is taken as one only to keep hers).
function mt_exp_merge(_host, _own) {
    var _sep = "}}],[", _h = (is_string(_host) && _host == "[]") ? [] : mt_exp_pieces(_host); // an empty list of his still keeps hers
    if (_h == undefined) { return _host; }
    var _o = mt_exp_pieces(_own), _keep = [];
    for (var _i = 0; _i < array_length(_h); _i++) { if (!mt_exp_hers(mt_exp_lhs(_h[_i]))) { array_push(_keep, _h[_i]); } }
    if (_o != undefined) {
        for (var _j = 0; _j < array_length(_o); _j++) { if (mt_exp_hers(mt_exp_lhs(_o[_j]))) { array_push(_keep, _o[_j]); } }
    }
    if (array_length(_keep) == 0) { return _host; }
    var _s = _keep[0];
    for (var _k = 1; _k < array_length(_keep); _k++) { _s += _sep + _keep[_k]; }
    return "[[" + _s + "}}]]";
}

function mp_apply_world_facts(snapshot) {
    if snapshot[$ "world_facts"] == undefined { return; }
    var _wf = snapshot.world_facts;
    if _wf[$ "facts"] == undefined { return; }
    try {
        var _keys = struct_get_names(_wf.facts);
        for (var _i = 0; _i < array_length(_keys); _i++) {
            var _name = _keys[_i];
            if matches(_name, "date_time", "day_time", "ari_birthday", "ari_name", "is_ari_birthday") { continue; }
            if mp_is_personal_fact(_name) { continue; }
            T2R.write(_name, _wf.facts[$ _name]);
        }
        if _wf.facts[$ MP_EXT_FACT_ON] == undefined { T2R.write(MP_EXT_FACT_ON, false); } // the host never switched it on: her own old "on" must not stay (MpExt.gml)
        if _wf[$ "expirator"] != undefined {
            var _own = undefined;
            try { _own = T2R.schedule_serialize_expirator(); } catch (_e) { show_debug_message("[MT] expirator of hers not read, the host's list is taken whole: " + string(_e)); }
            T2R.schedule_deserialize_expirator(mt_exp_merge(_wf.expirator, _own));
        }
        T2R.update();
        show_debug_message("[MT] adopted host world facts (areas / milestones)");
    } catch (_e) { show_debug_message("[MT] adopt world facts failed: " + string(_e)); }
}

// The villagers' clothes follow the host's outfit facts "<npc>_outfit" that the copy just brought (a wardrobe's set_outfit writes
// its fact, Npc.gml:824-833): the game only picks the season's clothes at a new day and a load (NpcDatabase.gml:307), so on the
// join day she would wear her save's season (lab 16.12.2026 F1). The host's fact is the host's outfit, scene or special ones too.
function mp_apply_npc_outfits() {
    var _n = 0;
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        try {
            var _w = NPCS[_i].wardrobe;
            var _o = (_w.t2_key == undefined) ? undefined : T2R.read(_w.t2_key);
            if !is_string(_o) || _o == _w.outfit_name || !_w.outfits.contains_key(_o) { continue; }
            _w.set_outfit(_o);
            NPCS[_i].set_animation(_w.outfit_current.cycles.contains_key(NPCS[_i].animation) ? NPCS[_i].animation : "idle"); // as T2r.gml:1049-1054: set_animation swaps the sprite pack of an instance in the room
            _n++;
        } catch (_e) { show_debug_message("[MT] npc outfit " + string(_i) + " not applied: " + string(_e)); }
    }
    show_debug_message("[MT] npc outfits taken from the host's facts: " + string(_n));
}

// Host's played scenes count for her too (e.g. repaired bridge); her own scenes stay.
function mp_apply_scene_history(snapshot) {
    var _sh = snapshot[$ "scene_history"];
    if !is_array(_sh) { return; }
    try {
        for (var _i = 0; _i < array_length(_sh); _i++) {
            mp_adopt_scene(_sh[_i]);
            mp_scene_catchup_note(_sh[_i]);
        }
    } catch (_e) { show_debug_message("[MT] adopt scene history failed: " + string(_e)); }
}

// Played by each player on their own trigger (tutorial, dream, pet choice); adopting would block it (Mist.gml:288).
#macro MP_LOCAL_SCENES ["prologue", "day_zero", "farm_introduction", "the_unusual_tree_pt_2", "pet_dream", "pet_arrival"]

function mp_scene_has_personal_reward(_c) {
    if !is_struct(_c) { return false; }
    var _items = _c[$ "given_items"];
    return _c[$ "spell_to_unlock"] != undefined || _c[$ "mana_to_set"] != undefined
        || (is_array(_items) && array_length(_items) > 0);
}

// A scene with a note mt_given_<scene> in her figure: a reward of hers, or a ground reward (mp_scene_give_drops).
function mp_scene_has_note(_c) {
    return mp_scene_has_personal_reward(_c) || (is_struct(_c) && array_length(_c[$ "drop_items"] ?? []) > 0);
}

function mp_scene_completion_is_personal(_id) {
    if array_contains(MP_LOCAL_SCENES, _id) || mp_scene_solo(_id) || mp_scene_heart_own(_id) || array_contains(MP_OWN_SCENES, _id) { return true; }
    return CUTSCENES != undefined && mp_scene_has_personal_reward(CUTSCENES.get(_id));
}

#macro MP_HEART_FRIEND_WORDS ["two", "four", "six", "eight"]

// A friendship heart scene: <npc>_<two..eight>_hearts without the game's dating choice. On a farm with shared hearts it is staged for two
// (MpSceneTogether.gml mp_st_personal); with own hearts no partner is in it (MpIntro.gml mp_scene_private). The game marks the choice with
// romantic_choice_warning (Mist.gml:557-571, it writes <npc>_status); in build 27421739 every 8-heart scene has it. _c: CUTSCENES.get(_sc).
function mp_heart_friend_scene(_sc, _c) {
    if !is_string(_sc) || !is_struct(_c) || _c[$ "romantic_choice_warning"] != undefined { return false; }
    var _w = MP_HEART_FRIEND_WORDS;
    for (var _i = 0; _i < array_length(_w); _i++) {
        if string_ends_with(_sc, "_" + _w[_i] + "_hearts") { return true; }
    }
    return false;
}

function mp_scene_friend_heart(_sc) {
    return CUTSCENES != undefined && mp_heart_friend_scene(_sc, CUTSCENES.get(_sc)) && !mp_rom_scene(_sc);
}

// give_both (decision 5): a scene's items reach each player once. Withheld when she had them: the scene is in her history (a replay on
// rejoin, the host's fresh start or a catch-up; the game gives again, give_items_once is false, Mist.gml:606) or she got them watching
// the partner's heart scene up to Beta 15 (_had: mt_given_<scene>). A repeating scene (a festival morning) gives each time, as in the game.
function mp_scene_give_withheld(_c, _seen, _had) {
    return is_struct(_c) && !_c.can_repeat && (_seen || _had);
}

// A scene of the game whose "seen" fact is hers: the figure part "scenes" carries exactly these (the same verdict as the fact, so setting
// it never echoes to the host). CUTSCENES first: an id the game does not know never reaches the memo of mp_progress_is_personal_fact.
function mp_scene_mine(_id) {
    return is_string(_id) && CUTSCENES != undefined && CUTSCENES.get(_id) != undefined && mp_progress_is_personal_fact("cutscene_seen_" + _id);
}

// Ordinary world milestones are reflected here. A scene that gives a spell,
// mana or an item stays unwatched until this player's own scene completes. true: adopted now.
// _live: the partner has just watched it; the room she stands in shows at once what it changed (a copy enters the room again anyway).
function mp_adopt_scene(_id, _live = false) {
    if mp_scene_completion_is_personal(_id) { return; }
    if MIST.scene_history.contains(_id) { return; }
    var _c = CUTSCENES.get(_id);
    if _c == undefined { return; }
    if MIST.is_running() && MIST.active_cutscene.id == _id { return; } // playing it right now: vanilla grants
    // what the room shows before and after: an error there (a game update that changes the world mods) must not keep the scene out of the history
    var _mods = undefined;
    if (_live) { try { _mods = mp_room_mods(); } catch (_em) { mp_prog_err("room_mods", _em); } }
    MIST.scene_history.insert(_id);
    show_debug_message("[scene] adopt " + _id + " played by the partner");
    try { trigger_scene_object_removals(_id); } // idempotent, Mist.gml:1302
    catch (_e) { show_debug_message("[MT] scene removals " + string(_id) + " failed: " + string(_e)); }
    if (_mods != undefined) { try { if (mp_room_mods() != _mods) { mp_room_refresh(); } } catch (_em) { mp_prog_err("room_mods", _em); } }
    return true;
}

// What seen scenes have changed for good in this room (the game's world mods: bridge, refinery, shop fronts), as one text.
function mp_room_mods() {
    var _s = "";
    for (var _i = 0; _i < WorldMod.LEN; _i++) {
        if WORLD_MODS[_i].location_id == CURRENT_LOCATION_ID && world_mod_enabled(_i) { _s += string(_i) + ","; }
    }
    return _s;
}

// The room as the game rebuilds it at the end of such a scene (Mist.gml, refreshes_room_layers).
// shortcut: in a scene of her own it stays as it is until she comes in again; the rebuild would undo what that scene shows.
function mp_room_refresh() {
    if MIST.is_running() || TAXI.is_traveling() || !instance_exists(obj_ari) || GRID != GRIDS[CURRENT_LOCATION_ID] { return; }
    try {
        var _free = !mp_room_pos_has_object(obj_ari.x, obj_ari.y);
        setup_room();
        var _p = (_free && mp_room_pos_has_object(obj_ari.x, obj_ari.y)) ? mp_safe_room_position_near(obj_ari.x, obj_ari.y) : undefined; // a new wall where she stands
        if _p != undefined { obj_ari.x = _p.x; obj_ari.y = _p.y; }
    } catch (_e) { mp_prog_err("room_refresh", _e); }
}

// Blocked = outside the grid, an object, or a collision node such as a wall (game check: Combat/Collision.gml:16).
function mp_room_pos_has_object(_gx, _gy) {
    if GRID == undefined { return false; }
    var _ni = GRID.try_node_index_for_room_position(_gx, _gy);
    if _ni == undefined { return true; }
    return GRID.node_object_id[_ni] != undefined || GRID.node_collideable[_ni];
}

// Lying in a bed (own bed after waking) is where the player belongs, not an overlap to fix.
function mp_room_pos_is_bed(_gx, _gy) {
    var _ni = GRID.try_node_index_for_room_position(_gx, _gy);
    if _ni == undefined { return false; }
    var _n = GRID.node_parent[_ni];
    return _n != undefined && _n.prototype[$ "bed_kind"] != undefined;
}

// _clear_of_exits: not on a room exit either (standing on one throws her into the next room, obj_ari.gml:249)
function mp_safe_room_position_near(_gx, _gy, _clear_of_exits = false) {
    if GRID == undefined { return undefined; }
    for (var _r = 8; _r <= 96; _r += 8) {
        for (var _dy = -_r; _dy <= _r; _dy += 8) {
            for (var _dx = -_r; _dx <= _r; _dx += 8) {
                if abs(_dx) != _r && abs(_dy) != _r { continue; }
                var _tx = _gx + _dx;
                var _ty = _gy + _dy;
                var _ni = GRID.try_node_index_for_room_position(_tx, _ty);
                if _ni == undefined { continue; }
                if GRID.node_object_id[_ni] != undefined || GRID.node_collideable[_ni] { continue; }
                if _clear_of_exits {
                    var _exit = false;
                    with obj_ari { _exit = overlap_instance(_tx, _ty, obj_roomtransition) != undefined; }
                    if _exit { continue; }
                }
                return { x: _tx, y: _ty };
            }
        }
    }
    return undefined;
}

// The new grids registered their chests and machines on load; the game only resets these registries
// on load (Game.gml:28/44), so the replaced grids' nodes would stay craftable, sellable and processed.
function mp_forget_old_nodes(_old) {
    var _keep = function(_n, _old) {
        // A chest on a table or the feeder on its platform sits in the child grid at its own cell: judge its outermost holder.
        while (_n.parent_grid.parent_node != undefined) { _n = _n.parent_grid.parent_node; }
        for (var _i = 0; _i < array_length(_old); _i++) {
            var _ni = _old[_i].try_node_index_for_cell(_n.top_left_x, _n.top_left_y);
            if _ni != undefined && _old[_i].node_parent[_ni] == _n { return false; }
        }
        return true;
    };
    STORAGE_NODES.retain(_keep, _old);
    FACTORIES.retain(_keep, _old);
}


// Host: how far we have applied the joiner's events, and in which of her sessions (for the snapshot).
function mp_world_joiner_mark() {
    var _p = global.mp_partner;
    return is_struct(_p) ? global.mp_evseq_by_pid[$ string(_p[$ "player_id"])] : undefined;
}
function mp_world_joiner_sess() {
    var _p = global.mp_partner;
    return is_struct(_p) ? global.mp_evsess_by_pid[$ string(_p[$ "player_id"])] : undefined;
}

// Joiner, right after the copy is in place: her own queued grid events above _ack go onto the new grids (data only, the room
// is rebuilt afterwards). The house and farm changes (p_hm, absolute values) go on too: the copy's header just set the host's
// older ones. Other kinds (gifts, scenes, progress) are not world state and stay with the host.
// _part (AP-51 partial copy): only onto the places it replaced, and her slot edits onto the chests it carried.
function mp_world_replay_own(_ack, _part = undefined) {
    var _q = global.mp_ev_queue;
    var _n = 0;
    for (var _i = 0; _i < array_length(_q); _i++) {
        var ev = _q[_i];
        if ev.s <= _ack { continue; }
        if _part != undefined && mp_ev_redo_skip(_part, ev) { continue; }
        if ev.k == "p_hm" {
            try { mp_prog_on_home(ev, true); _n++; } catch (_he) { show_debug_message("[MT] replay p_hm failed: " + string(_he)); }
            continue;
        }
        if ev.k == "bell" || ev.k == "ahome" {
            try { mp_apply_bell(ev); _n++; } catch (_be) { show_debug_message("[MT] replay " + ev.k + " failed: " + string(_be)); }
            continue;
        }
        if !array_contains(MP_EV_GRID_KINDS, ev.k) { continue; }
        var eloc = ev[$ "loc"];
        if !is_real(eloc) || eloc < 0 || eloc >= array_length(GRIDS) || eloc == LocationId.Dungeon { continue; } // the mine is no part of the copy
        var edi = ev[$ "di"];
        var egrid = (edi == undefined) ? GRIDS[eloc] : DYNAMIC_GRIDS.try_get(edi);
        if egrid == undefined || egrid.location_id != eloc { continue; }
        global.mp_ev_replay = true;
        // a copy: Grid.load puts live inventories into what it is given, and her event must still go out as JSON
        try { if mp_apply_event(egrid, mp_prog_copy(ev), false) { _n++; } } catch (_e) { show_debug_message("[MT] replay " + ev.k + " failed: " + string(_e)); }
        global.mp_ev_replay = false;
    }
    global.mp_bld_kept = {}; // what stands again has it: a later copy's replay must not give it once more (MpMutations.gml mp_bld_keep)
    if _n > 0 { show_debug_message("[MT] replayed " + string(_n) + " own events onto the world copy"); }
}

// Sync baselines belong to the grid they were taken on; the world copy swaps it (apply and again on arrival).
function mp_world_reset_baselines() {
    global.mp_grid_loc    = -1;
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
    global.mp_picked_up   = {};
    global.mp_animal_prev = {};
}

// The host's farm name from his copy (trust boundary: his game's data): a non-empty string without line breaks, 40 characters
// at most (the game's own field is limited by width, 143 px), else undefined.
function mp_world_farm_name(_v) {
    if !is_string(_v) { return undefined; }
    var _s = string_trim(string_replace_all(string_replace_all(_v, "\n", ""), "\r", ""));
    return (_s == "") ? undefined : string_copy(_s, 1, 40);
}

// Her figure carries her kill and sale counters, which the quest counters read (needed = counter + left). The copy set
// "needed" with her old counters, so put what is left for both on the new ones (idempotent). Returns mt_fh_snapshot_apply's result.
function mp_world_apply_figure(snapshot) {
    var _r = mt_fh_snapshot_apply(snapshot);
    var _p = snapshot[$ "progress"];
    if (_r != undefined && is_struct(_p)) { mp_prog_qc_apply_left(_p[$ "qleft"]); }
    // once more behind her figure: its mail section emptied her inbox and loaded the saved one, without his letters for shipped crops
    if (_r != undefined && is_struct(_p)) { try { mp_prog_ship_letters_take(_p[$ "mail"]); } catch (_e) { mp_prog_err("snap_mail", _e); } }
    if (_r != undefined) { mp_world_open_drop(); }
    // a stack in the throw is in the bag of his save, if that one is hers now (a failed figure is taken back)
    if (_r != undefined && _r.ok && array_length(_r.failed) == 0 && array_contains(_r.applied, "inv")) { mp_world_throw_take(); }
    return _r;
}

// Joiner: her bag is the one his save holds now (he started again, or she did). What she did and he never heard is undone in it, so nothing of that may
// still go out or come back: it would be doubled or gone (lab money15: lost and found, fish trap). As the purse does (mp_prog_num_epoch).
function mp_world_open_drop() {
    var _st = mp_progress_state();
    global.mt_lf_ops = [];                // MpWorldFacts.gml: her steps in the lost and found
    global.mp_ftrap_pending = undefined;  // MpProgress.gml: the bait she asked with
    global.mp_pick_got = {};              // MpItems.gml: a stack that lies there again has the id it had
    _st.bought = {};                      // his later purchase of the same is no double one
    var _del = [];
    for (var _i = 0; _st.museum != undefined && _i < array_length(MUSEUM_PROGRESS); _i++) { // the copy just set his list as her base
        if (MUSEUM_PROGRESS[_i] != true || _st.museum[_i]) { continue; }
        MUSEUM_PROGRESS[_i] = false; // the piece is in her bag again
        array_push(_del, "museum_donated_" + item_id_to_string(_i));
    }
    if (array_length(_del) > 0) { mp_prog_on_facts({ f: {}, del: _del }); }
}

// Her clock with a full copy: its build time. A copy that waited (a scene of hers) is older than his time now: on the same day her clock stays between the
// two, a step back would show the old time and send her villagers through a jump again (lab 25.12.2026, 15:06 to 10:56 to 15:07). His time comes from the
// state we have now (none without a link), so an earlier save he loaded takes her back. Never forward past the build time here: that way is mp_clock_to.
function mp_world_clock(_header) {
    var _p = global.mp_partner;
    if !is_struct(_p) || _p[$ "whost"] != true || _p[$ "cal"] != _header[$ "cal"] || !mt_is_number(_p[$ "clk"]) { return _header.clk; }
    return clamp(CLOCK.time, _header.clk, max(_header.clk, _p.clk));
}

function mp_world_apply(snapshot) {
    if snapshot == undefined { return false; }
    if snapshot[$ "locations"] == undefined { return false; }
    if GRIDS == undefined { return false; }
    if !instance_exists(obj_ari) { return false; }

    if !mt_sync_world_enabled() { return false; }
    if snapshot[$ "part"] != undefined { return mp_world_apply_part(snapshot); } // AP-51
    var _ta = get_timer(); // sub-timers wa_*: which step of a copy in play costs (diag reports)

    var _first = !global.mp_world_adopted; // her first copy of the host's world: her solo progress must not leak into it
    if !global.mp_world_adopted {
        mt_hard_save("client joining host — preserving original world", "join");
        global.mp_world_adopted = true;
    }

    var _turn_in_boxes = [];
    try { _turn_in_boxes = mp_collect_turn_in_boxes(); } catch (_tibe) {}
    try { mp_bld_empty_copy(snapshot[$ "cgv"]); mp_bld_keep(); } catch (_bee) { mp_prog_err("bld_empty", _bee); } // before her private stacks are taken up
    var _private_stacks = [];
    try { _private_stacks = mp_world_keep_private(); } catch (_pse) { show_debug_message("[MT] keep private stacks failed: " + string(_pse)); }

    var header = snapshot[$ "header"];
    mt_lobby_run_head_apply(header);

    mp_animal_hold_clear();
    with obj_player_animal { instance_destroy(); }
    global.mp_bell_due = {}; // the copy has it, or it comes again behind it

    var farm_buffer = undefined;
    if header != undefined && header[$ "has_farm_terrain"] == true {
        var tpath = mp_dir() + MP_WORLD_TERRAIN_FILE;
        if file_exists(tpath) { farm_buffer = buffer_load(tpath); }
    }

    // The host's date before any grid: the game's crop writer drops a crop that is out of season for the calendar it finds (Crops.gml:103) and a
    // fresh new-game farm stands in spring (lab 12, 16.12.2026: six summer tomatoes failed in the first copy until a repair brought them).
    if (header != undefined && header[$ "cal"] != undefined) { CALENDAR.time = header.cal; }

    var _was = _first ? undefined : get_buildings(); // her own farm's before the first copy are not the host's
    var _old_grids = [];
    if snapshot[$ "dyn_grids"] != undefined {
        var dgs    = snapshot.dyn_grids;
        var dcount = array_length(dgs);
        for (var oi = 0; oi < DYNAMIC_GRIDS.count(); oi++) {
            if DYNAMIC_GRIDS.get(oi) != undefined { array_push(_old_grids, DYNAMIC_GRIDS.get(oi)); }
        }
        global.__dynamic_grids = ListFromArray(array_create(dcount, undefined));
        for (var i = 0; i < dcount; i++) {
            var dg = dgs[i];
            if dg == undefined { continue; }
            if dg[$ "nil"] == true { continue; }
            try {
                var loc = string_to_location_id(dg.location_id);
                var dyi = (dg.dyn_index == -1) ? undefined : dg.dyn_index;
                var g = mp_initialize_grid(loc, dyi);
                DYNAMIC_GRIDS.set(i, g);
                g.load(dg);
                if dg[$ "lost"] != undefined { g.lost_items = mp_world_load_lost(dg.lost); }
                g.is_setup = true;
            } catch (e) {
                show_debug_message("[MT] apply: dyn grid " + string(i) + " failed: " + string(e));
            }
        }
    }

    var locs = snapshot.locations;
    var applied = 0;
    var _has_lost = false;
    for (var li = 0; li < array_length(locs); li++) {
        if mp_world_load_loc(locs[li], header, farm_buffer, _old_grids) {
            applied++;
            if locs[li][$ "lost"] != undefined { _has_lost = true; }
        }
    }
    mp_job_done("wa_grids", _ta); _ta = get_timer();
    global.mp_dg.due = undefined; // a full copy waiting for the day change came
    global.mp_dg.want = undefined; // and any partial ask is over (its chests no longer count as open, mp_world_part_inbound)
    global.mp_dg.wl = []; // a place a section could not mend came whole: never sent whole again for a later ask

    if farm_buffer != undefined { buffer_delete(farm_buffer); }
    mp_forget_old_nodes(_old_grids);
    global.__buildings = undefined;
    try { mp_prog_animal_apply_daycare(snapshot[$ "daycare"]); } catch (_e) { mp_prog_err("snap_daycare", _e); }

    mp_apply_world_facts(snapshot);
    mp_apply_npc_outfits();
    mp_apply_scene_history(snapshot);

    mp_strip_turn_in_boxes();
    mp_reinsert_turn_in_boxes(_turn_in_boxes);
    mp_ich_snapshot_apply(snapshot);
    mt_sorter_snapshot_apply(snapshot);
    mt_wf_snapshot_apply(snapshot);       // the lost and found (MpWorldFacts.gml)
    mp_progress_snapshot_apply(snapshot); // MP_PROGRESS_HOOK
    var _fig = mp_world_apply_figure(snapshot); // her figure from the host's save, after the shared gold and renown are in (MpFarmhand.gml)

    mp_job_done("wa_state", _ta); _ta = get_timer();
    if header != undefined {
        var _hs = 0;
        try {
            _hs = 1;
            if header[$ "cal"] != undefined { CALENDAR.time = header.cal; }
            _hs = 2;
            if header[$ "clk"] != undefined && !(global.mp_day_save_pending && mp_eod_must_wait(global.mp_partner, CALENDAR.time)) { CLOCK.time = mp_world_clock(header); } // his day is over already: hers goes on by her clock (mp_joiner_day_tick)
            _hs = 3;
            if header[$ "farm_expanded"] != undefined { FARM_EXPANDED = header.farm_expanded; }
            _hs = 4;
            setup_expansion_blockers(GRIDS[LocationId.Farm]); // the rebuilt farm grid lacks them (Game.gml:339)
            _hs = 5;
            if header[$ "upper_floor"] != undefined { DECOR.upper_floor = header.upper_floor; }
            _hs = 6;
            if header[$ "home_variant"] != undefined { DECOR.variant = header.home_variant; }

            _hs = 7;
            if header[$ "max_dungeon"] != undefined {
                MAXIMUM_REACHED_DUNGEON_LEVEL = _first ? header.max_dungeon : max(MAXIMUM_REACHED_DUNGEON_LEVEL, header.max_dungeon);
            }
            _hs = 8;
            if header[$ "floorings"]  != undefined { DECOR.floorings  = deserialize_floorings(header.floorings); }
            _hs = 9;
            if header[$ "wallpapers"] != undefined { DECOR.wallpapers = deserialize_wallpapers(header.wallpapers); }
            _hs = 10;
            var _fn = mp_world_farm_name(header[$ "farm_name"]);
            if _fn != undefined { ARI.farm_name = _fn; }
            _hs = 11;
            if header[$ "weather"] != undefined {
                WEATHER.deserialize(header.weather);
                // Not set_weather: its water_all(GRIDS[Farm]) throws on the rebuilt farm grid (no node renderers yet)
                // and the copied world already holds the host's wet soil.
                var _w = WEATHER.forecast[CALENDAR.day()];
                WEATHER.weather = _w;
                WEATHER.set_atmosphere(weather_to_atmosphere(_w, CALENDAR.time));
            }
            _hs = 12;
            if header[$ "clk"] != undefined { mp_pet_retime(); } // after the weather: rain keeps the pet indoors (Pet.gml deserialize)
        } catch (e) {
            show_debug_message("[MT] apply: header failed at step " + string(_hs) + ": " + string(e));
        }
    }

    mt_wr_snapshot_apply(snapshot); // after his day is in: story props and the inn stock of his roll (MpWorldRolls.gml)

    mp_job_done("wa_header", _ta); _ta = get_timer();
    if _was != undefined { try { mp_dyn_follow_copy(_was); } catch (_dfe) { mp_prog_err("dyn_follow", _dfe); } } // before the room is swapped: she may stand in it
    var _sw = mp_world_grid_swap();
    // The host's list already holds the items lying here; drop the local copies before the room is
    // re-entered, or leaving the room would store them a second time (Game.gml:966).
    if _has_lost { with obj_item { instance_destroy(); } }
    try { _private_stacks = mt_priv_after_copy(_private_stacks, is_struct(_fig) ? _fig[$ "priv"] : undefined, _has_lost); } catch (_pse2) { show_debug_message("[MT] restore private stacks failed: " + string(_pse2)); }
    try { mt_photo_after_copy(_private_stacks); } catch (_pe) { mp_prog_err("photo", _pe); }
    mp_day_on_world_applied();
    if global.mp_day_save_pending {
        global.mp_day_save_pending = false;
        // save_game empties this room's ground list (SaveGame.gml:45); its items come back only on room start.
        var _items = ListFromArray(GRID.lost_items.to_array());
        mp_joiner_autosave();
        GRID.lost_items = _items;
    }

    mp_job_done("wa_day", _ta); _ta = get_timer();
    mp_world_reset_baselines();
    // Her own events the host had not applied when the copy was built are in neither the copy nor (yet) the host's world:
    // onto the new grids with them; the host applies them from her list as before (the list is only cut by acks).
    var _ja = snapshot[$ "joiner_ack"];
    if snapshot[$ "joiner_sess"] != global.mp_ev_session || !is_real(_ja) { _ja = 0; }
    mp_world_replay_own(_ja);
    try { mp_cgive_copy(snapshot[$ "cgv"], true); } catch (_ce) { show_debug_message("[MT] chest settlements failed: " + string(_ce)); }
    try { mp_items_award_apply(snapshot[$ "iaw"], true); } catch (_ae) { show_debug_message("[MT] awarded stacks failed: " + string(_ae)); }
    try { mp_scene_drops_settle(snapshot[$ "scene_history"], snapshot[$ "farmhand"]); } catch (_de) { mp_prog_err("scene_owed", _de); }
    try { mp_owed_copy(snapshot, _fig); } catch (_oe) { mp_prog_err("owed_copy", _oe); } // quest rewards from while she was away (MpOwed.gml)
    try { mp_prog_ftrap_copy(snapshot[$ "ftd"], _ja, snapshot[$ "joiner_sess"], true); } catch (_fe) { show_debug_message("[MT] fish trap ask failed: " + string(_fe)); }
    // Host events applied to the old world after the snapshot was built are replayed from the host's queue.
    var _hp = snapshot[$ "host_pid"];
    if _hp != undefined && snapshot[$ "ev_seq"] != undefined
        && global.mp_evsess_by_pid[$ string(_hp)] == snapshot[$ "ev_sess"] {
        global.mp_evseq_by_pid[$ string(_hp)] = snapshot.ev_seq;
    }

    show_debug_message("[MT] world applied: " + string(applied) + "/"
        + string(array_length(locs)) + " locations");

    mp_job_done("wa_replay", _ta); _ta = get_timer();
    mp_world_retaxi(snapshot, _sw);
    mp_job_done("wa_taxi", _ta);
    return true;
}

// One place of a copy onto a fresh grid (the full copy's loop, also the partial one's): true when it is in GRIDS. _old_grids gets the grid it replaced.
function mp_world_load_loc(entry, header, farm_buffer, _old_grids) {
    var i = entry.loc;
    try {
        var grid = mp_initialize_grid(i);

        if i == LocationId.PlayerHome {
            DECOR.size_upgrade = -1;
            var hu = (header != undefined && header[$ "home_upgrade"] != undefined)
                ? header.home_upgrade : HomeUpgrade.Small;
            DECOR.apply_house_upgrade(grid, hu);
        }

        if i == LocationId.Farm {
            room_data_initialize_post_init_flags(location_id_to_gm_room(grid.location_id), grid.node_flags);
        } else if i == LocationId.PriestessQuarters {
            setup_priestess_quarters(grid);
        }

        var tb = (i == LocationId.Farm) ? farm_buffer : undefined;
        grid.load(entry.data, tb);
        load_npc_farms(grid);
        grid.is_setup = true;
        if GRIDS[i] != undefined { array_push(_old_grids, GRIDS[i]); }
        // A fresh grid has no items on the ground; take the host's (restored on room start, Mist.gml:1180).
        if entry[$ "lost"] != undefined { grid.lost_items = mp_world_load_lost(entry.lost); }
        GRIDS[i] = grid;
        return true;
    } catch (e) {
        show_debug_message("[MT] apply: location " + string(i) + " failed: " + string(e));
    }
    return false;
}

// Until the taxi re-enters the room, objects keep stepping on the grid they stand on: the fresh one has no node renderers
// (obj_ari.gml:417/601, par_NPC.gml:1626 would read undefined). Game.gml:679-687 sets GRID itself. Standing in a building interior
// (DYNAMIC_GRIDS, Game.gml:687) the room restarts on that grid, not on its template. Returns { old, di, gone } for mp_world_retaxi.
function mp_world_grid_swap() {
    var _old_grid = GRID;
    var _di = _old_grid.dyn_index;
    var _here = (_di == undefined) ? undefined : DYNAMIC_GRIDS.try_get(_di);
    if _here != undefined && _here.location_id != _old_grid.location_id { _here = undefined; }
    // The interior is gone from the host's world: its index is not in the new list, so the old grid cannot stay current
    // (Game.gml room_end, barn/coop case, reads DYNAMIC_GRIDS.get(GRID.dyn_index)); the room restarts on the template then.
    var _interior_gone = _old_grid.dyn_index != undefined && _here == undefined;
    if _here == undefined { _di = undefined; }
    GRID = _here ?? GRIDS[CURRENT_LOCATION_ID];
    return { old: _old_grid, di: _di, gone: _interior_gone };
}

// The stack of a throw she has begun: out of her bag, not on the ground yet (AriFsm.gml:640-654, state ThrowItem), else undefined. The throw goes on
// empty. Not a stack a chest took by its own key: that throw only shows it (Furniture.gml, do_not_make_item).
function mp_world_throw_take() {
    var _f = obj_ari.fsm, _l = undefined, _shown = false;
    if _f.current_state_id() == PlayerState.ThrowItem {
        var _s = _f.current_state();
        if _s.has_items && !_s.item_has_been_thrown { _l = _s.items_thrown; _shown = _s.do_not_make_item; }
        _s.has_items = false;
    } else {
        _l = _f.blackboard.try_take("items_thrown");
        _shown = _f.blackboard.try_take("do_not_make_item", false);
        if _l != undefined { _f.next_state = undefined; } // the state's start would miss its stack and end the game
    }
    return _shown ? undefined : _l;
}

// The room is entered again on the new grid, the player where she stood (or next to it when a host object stands there).
function mp_world_retaxi(snapshot, _sw) {
    var keep_x   = obj_ari.x;
    var keep_y   = obj_ari.y;
    var keep_dir = obj_ari.dir;

    var target_x = keep_x;
    var target_y = keep_y;
    // Only a lying player (Dummy) may stay on a bed cell: walking there, the game's collision_check reads the fresh
    // grid's missing node renderers (obj_ari.gml:417, bad object undefined) until the taxi below re-enters the room.
    var _lying = mp_room_pos_is_bed(keep_x, keep_y) && obj_ari.fsm.current_state_id() != PlayerState.Default;
    if mp_room_pos_has_object(keep_x, keep_y) && !_lying {
        var _moved = false;
        if snapshot[$ "host_pid"] != undefined {
            var _hg = mp_find_ghost(string(snapshot.host_pid));
            if (_hg != undefined && instance_exists(_hg) && _hg.visible
                && !mp_room_pos_has_object(_hg.x, _hg.y)) {
                target_x = _hg.x;
                target_y = _hg.y;
                _moved = true;
            }
        }
        if !_moved {
            var _safe = mp_safe_room_position_near(keep_x, keep_y);
            if _safe != undefined { target_x = _safe.x; target_y = _safe.y; _moved = true; }
        }
        obj_ari.x = target_x;
        obj_ari.y = target_y;
        show_debug_message("[MT] player overlapped a host object on apply; teleport "
            + (_moved ? ("-> (" + string(target_x) + "," + string(target_y) + ")")
                      : "FAILED (no clear tile; kept original)"));
    }

    // The ride ends a throw, its stack would stay in the old room (lab w1a, 27.12.2026): back into her bag, the rest at her feet on the new ground.
    var _thrown = mp_world_throw_take();
    if _thrown != undefined {
        var _rest = List();
        for (var i = 0; i < _thrown.count(); i++) { if ARI.inventory.add(_thrown.get(i)) > 0 { _rest.push(_thrown.get(i)); } }
        if _rest.count() > 0 { mp_copy_lay(_rest); }
    }

    if !_sw.gone { GRID = _sw.old; }
    var itin = TaxiItinerary(location_id_to_gm_room(CURRENT_LOCATION_ID), _sw.di);
    itin.set_instant(true);
    itin.set_exact_position(target_x, target_y);
    itin.set_arrival_callback(function(kx, ky, kdir) {
        mp_world_reset_baselines(); // scans in between ran on the old grid; the room now holds the new one
        obj_ari.x = kx;
        obj_ari.y = ky;
        obj_ari.face_dir(kdir);
    }, [target_x, target_y, keep_dir]);
    TAXI.taxi_player(itin);
    // No new throw in the old room until the swap: held as at the game's own doors (the figure is made anew there).
    if matches(obj_ari.fsm.current_state_id(), PlayerState.Default, PlayerState.ThrowItem) { obj_ari.fsm.change_state(PlayerState.Dummy); }
    global.mp_roommate_due = true;
}

// The host's state packets say which day she is on (mp_day_remember_host); a copy from an earlier day is old news.
function mp_world_snapshot_stale(_snap) {
    var _h = _snap[$ "header"];
    return is_struct(_h) && mt_is_number(_h[$ "cal"]) && global.mp_host_cal != undefined && _h.cal < global.mp_host_cal;
}

// Joiner: ask the host for a world copy (the net part sends the request). _part: her digest's partial ask, echoed by the host (AP-51).
// A full copy only at the join and at a day change (user 14.12.2026: "full syncs only after sleep"): asked for in the day, it waits for the next
// morning's copy, which every day change asks for anyway (MpDay.gml); _why goes to the log once. _join: a follow-up of her join (the copy
// lacked her figure or its epoch, MpFarmhand*.gml, bounded by their own counts) goes out at once. Returns true when the request went out.
function mp_request_world_resync(_part = false, _why = "", _join = false) {
    if mp_is_host() { return false; }
    var _d = global.mp_dg;
    if !_part {
        if global.mp_world_adopted && !global.mp_day_save_pending && !_join {
            if _d.due == undefined { show_debug_message("[MT] full world copy waits for the next day change: " + _why); }
            _d.due = _why;
            return false;
        }
        _d.want = undefined; // a partial ask is over: anything that comes for it now is dropped (mp_dg_part_wanted)
        _d.fulls++;
        _d.why = _why;
    }
    save_json_file(mp_dir() + "/mp_resync", { t: CALENDAR.time });
    show_debug_message("[MT] world copy asked for: " + (_part ? "partial" : ("full" + (_why == "" ? "" : ", " + _why))));
    return true;
}

function mp_client_reset_watered() {
    if GRIDS == undefined { return; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if _g == undefined { continue; }
        var _arr = _g[$ "node_terrain_is_watered"];
        if _arr == undefined { continue; }
        for (var _ni = 0; _ni < array_length(_arr); _ni++) { _arr[_ni] = false; }
    }

    try {
        if GRID != undefined && LOCATIONS[GRID.location_id].farm {
            for (var _xx = 0; _xx < GRID.dims.x; _xx += 2) {
                for (var _yy = 0; _yy < GRID.dims.y; _yy += 2) {
                    GRID.auto_tile_tile(_xx, _yy);
                }
            }
        }
        if instance_exists(obj_ari) && GRID != undefined {
            var _post = mp_grid_snapshot();
            global.mp_grid_base = _post;
            // new_day() changed crops/animals/stables locally; re-baseline so no stale absolute events go out
            mp_node_state_baseline_from(_post.nodes);
            global.mp_animal_prev = {};
        }
    } catch (_e) { show_debug_message("[MT] reset watered retile failed: " + string(_e)); }
}

// A world copy is arriving (the net part's .part file, gone when complete or broken and at its start), has arrived (the relay
// writes mp_apply_world when it is complete) and waits to be applied, or is being applied.
function mp_world_inbound() {
    return global.mp_fade != undefined || file_exists(mp_dir() + "/mp_apply_world") || file_exists(mp_dir() + MP_WORLD_SNAPSHOT_FILE + ".part");
}

// The joiner's world copy is on its way: asked for and not applied yet, or the apply trigger is waiting.
function mp_world_apply_pending() {
    return mp_joiner_active() && (global.mp_resync_wait > 0 || global.mp_fade != undefined || file_exists(mp_dir() + "/mp_apply_world")); // mp_fade: the copy is being applied behind the load fade
}

function mp_world_tick() {
    if mp_is_host() {

        var dump_trig = mp_dir() + "/mp_dump_world";
        if file_exists(dump_trig) {
            file_delete(dump_trig);
            mp_world_serialize();
        }

        var req = mp_dir() + "/mp_snap_request";
        // Keep the request while the host is in the end-of-day screen (no player object): answer afterwards.
        if file_exists(req) && instance_exists(obj_ari) {
            // The copy names locations and items by number: only a partner of the same extension gets it (MpExt.gml). Until her state
            // has been judged the request waits; for one with another extension (or none) it is dropped, she keeps her own world.
            // A game without the package sends at once: a partner from 4.x to 5.5.1 writes no state to judge (a title joiner never), and her copy check (mp_ext_snapshot_ok) still guards.
            var _ok = global[$ "mp_ext_partner_ok"] ?? !mp_ext_pkg();
            file_delete(req);
            global.mp_ext_partner_ok = undefined;
            if !_ok { show_debug_message("[MT] world copy not sent: the partner's extension is not ours '" + mp_ext_id() + "'"); return; }
            var _pt = mp_dg_part_take(); // AP-51: her echoed partial ask, else the whole world (her join, her day change)
            if _pt != undefined { mp_world_serialize_part(_pt); } else { mp_world_serialize(); }
            save_json_file(mp_dir() + "/mp_snap_ready", { ok: true });
        }
        return;
    }

    var apply_trig = mp_dir() + "/mp_apply_world";
    if file_exists(apply_trig) {
        if mp_world_is_busy() || mp_world_fade_blocked() { return; }
        // a rejoin behind the host rolls her missed days first (mp_joiner_day_tick), then takes the copy
        if global.mp_synced_cal == undefined && global.mp_world_adopted && global.mp_host_cal != undefined && global.mp_host_cal > CALENDAR.time { return; }
        file_delete(apply_trig);
        // AP-51: her partial copy is small and goes in in place, without a fade (user 14.12.2026); a full one comes only at her join or day change,
        // behind the load fade, read when the screen is black (mp_world_copy_read): in plain view its parse froze her game 0.57 s (AP-46)
        var _w = global.mp_dg.want;
        if _w != undefined && _w.asked {
            var _snap = mp_world_copy_read();
            if _snap == undefined { global.mp_dg.want = undefined; return; } // skipped (stale, other extension): no fade in play
            if _snap[$ "part"] != undefined {
                try { mp_world_apply(_snap); } catch (_e) { show_debug_message("[MT] partial apply failed: " + string(_e)); global.mp_dg.want = undefined; }
                return;
            }
            global.mp_dg.want = undefined; // the host missed her ask and sent the whole farm: it goes in like any copy in play
            if !global.mp_day_save_pending && !mt_sync_fade_enabled() { try { mp_world_apply(_snap); } catch (_e2) { show_debug_message("[MT] apply failed: " + string(_e2)); } }
            else { mp_world_fade_start(_snap); }
            return;
        }
        // AP-51: a full copy in play (her join, a reconnect) goes in in place unless she chose "Black screen while the farm syncs";
        // the morning copy stays behind the night screen (mp_day_save_pending)
        if !global.mp_day_save_pending && !mt_sync_fade_enabled() {
            var _fs = mp_world_copy_read();
            if _fs != undefined { try { mp_world_apply(_fs); } catch (_ae) { show_debug_message("[MT] apply failed: " + string(_ae)); } }
            return;
        }
        mp_world_fade_start(undefined);
    }
}

// The copy the net part left, read and checked; undefined when there is none or it must not be applied.
function mp_world_copy_read() {
    var _t = get_timer();
    var snap = try_read_json_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE);
    mp_job_done("wc_read", _t); // the read and parse of the copy, behind the fade (diag reports)
    if snap == undefined {
        show_debug_message("[MT] apply: no world_snapshot.json in " + mp_dir());
        return undefined;
    }
    if !mp_ext_snapshot_ok(snap) {
        show_debug_message("[MT] apply: copy skipped, the host's extension is not ours '" + mp_ext_id() + "'");
        return undefined;
    }
    if mp_world_snapshot_stale(snap) {
        // A copy from before the host's night (received while she slept) would roll the joiner's morning back;
        // the day tick asks for a fresh one, and MP_RESYNC_RETRY_TICKS is the net when it already has.
        show_debug_message("[MT] apply: copy from day " + string(snap.header.cal) + " skipped, host is on day " + string(global.mp_host_cal));
        return undefined;
    }
    return snap;
}

// ---------------------------------------------------------------- the swap behind a fade
// The joiner takes over the host's world behind the game's own load fade (LoadSequence.gml) instead of in
// plain view: "Joining {}'s farm..." the first time, "Waking up..." on every morning. Both fade back in once
// the instant room swap of mp_world_apply is through. Every path ends in mp_world_fade_end, so the screen never
// stays black; mp_world_fade_tick is the safety net (called every frame from MpBoot).
global.mp_fade = undefined;   // { snap, f, step } step: "out" (fading), "swap" (apply ran, room swap), "in"
#macro MP_FADE_MAX_FRAMES 900 // frames: nothing may hold the fade longer than this
#macro MP_FADE_IN_FRAMES  120 // frames: the load sequence's own fade-in chain takes about 50

// Not while a scene's partner start is pending (MpIntro), the character creator is open (MpDay) or another
// fade is running: the fader would end that one early (ScreenFaderMenu.gml, end_fade runs its callback).
function mp_world_fade_blocked() {
    if global.mp_scene.go != undefined { return true; }
    if SCREEN_FADER != undefined && (SCREEN_FADER.active_fade != undefined || SCREEN_FADER.fade_alpha > 0) { return true; }
    return LOAD_SEQUENCE != undefined && LOAD_SEQUENCE.is_active();
}

function mp_world_fade_start(_snap) {
    // Waking: the day rolled. Already on the host's world: a catch-up copy (gap, resync), not a first join.
    var _key = global.mp_day_save_pending ? "wake_loading" : (global.mp_world_adopted ? "resync_loading" : "join_loading");
    global.mp_fade = { snap: _snap, f: 0, step: "out", black: false };
    try {
        // finish() frees the sequence's text node once (LoadSequence.gml:48); a second start would write to a dead node
        if LOAD_SEQUENCE.text.marked_for_death || LOAD_SEQUENCE.text.freed { LOAD_SEQUENCE = new LoadSequence(); }
        LOAD_SEQUENCE.start(ANCHOR.wrap_for_local(mt_tr(_key, [mt_partner_name()])),
            mp_world_apply_behind_fade, [], FADE_SPEED_TRANSITION);
        GLYPH_GUIDE.canvas.disable(); // the "E Interact" glyph sits on the load text; the game hides it the same way (Interact.gml:646)
    } catch (_e) {
        // the snapshot trigger is already deleted: apply right away, as before the fade existed
        show_debug_message("[MT] fade start failed: " + string(_e));
        global.mp_fade.black = true;
        mp_world_swap_when_clear();
    }
}

// Runs when the screen is black. Returns false: the load sequence must not finish itself, the fade-in waits
// for the room swap (mp_world_fade_tick).
function mp_world_apply_behind_fade() {
    var _st = global.mp_fade;
    if _st == undefined || _st.step != "out" { return false; }
    _st.black = true;
    mp_world_swap_when_clear();
    return false;
}

// The player had about a second to open a menu, talk or walk into a door while the screen faded out: hold the
// black screen until the game is free again (mp_world_fade_tick asks every frame).
function mp_world_swap_when_clear() {
    var _st = global.mp_fade;
    if mp_world_game_is_busy() { return; }
    _st.step = "swap";
    _st.f    = 0;
    var _ok = false;
    try {
        if _st.snap == undefined { _st.snap = mp_world_copy_read(); } // read here, behind the black screen (AP-46)
        _ok = mp_world_apply(_st.snap);
    } catch (_e) { show_debug_message("[MT] apply failed: " + string(_e)); }
    if !_ok { mp_world_fade_end(); }
}

function mp_world_fade_end() {
    var _st = global.mp_fade;
    if _st != undefined { _st.step = "in"; _st.f = 0; _st.snap = undefined; }
    try {
        if LOAD_SEQUENCE.is_active() { LOAD_SEQUENCE.finish(); } else { SCREEN_FADER.fade_in(); }
    } catch (_e) {
        show_debug_message("[MT] fade end failed: " + string(_e));
        try { SCREEN_FADER.snap_in(); } catch (_e2) {}
    }
}

function mp_world_fade_tick() {
    var _st = global.mp_fade;
    if _st == undefined { return; }
    _st.f += 1;
    if _st.step == "in" {
        if _st.f >= MP_FADE_IN_FRAMES || LOAD_SEQUENCE == undefined || !LOAD_SEQUENCE.is_active() {
            global.mp_fade = undefined;
            try { GLYPH_GUIDE.canvas.enable(); } catch (_ge) {} // only now: finish() fades the load text out over 15 frames (LoadSequence.gml:44)
        }
    } else if _st.step == "out" && _st.black && _st.f <= MP_FADE_MAX_FRAMES {
        mp_world_swap_when_clear();
    } else if _st.f > MP_FADE_MAX_FRAMES || (_st.step == "swap" && !TAXI.is_traveling()) {
        // never applied (game stayed busy): ask for the same snapshot again once the screen is back
        if _st.step == "out" { save_json_file(mp_dir() + "/mp_apply_world", {}); }
        mp_world_fade_end();
    }
}
