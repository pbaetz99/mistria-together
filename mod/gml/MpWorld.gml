#macro MP_WORLD_SNAPSHOT_VER 1
#macro MP_WORLD_SNAPSHOT_FILE "/world_snapshot.json"
#macro MP_WORLD_TERRAIN_FILE  "/world_farm_terrain.bin"

function mp_serialize_world_facts() {
    return {
        facts:     T2R.read_world(),
        expirator: T2R.schedule_serialize_expirator(),
    };
}

global.mp_world_adopted = false;

// Items on the ground of a grid: the stored ones plus, for the current room's grid, the live ones
// (the game stores those only when the room ends, Items.gml:687). A building interior is not its template.
function mp_world_lost_items(_grid) {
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

function mp_world_serialize() {
    if GRIDS == undefined { return -1; }
    if !instance_exists(obj_ari) { return -1; }

    var locations = [];
    var farm_terrain_saved = false;

    for (var i = 0; i < LocationId.LEN; i++) {
        if i == LocationId.Dungeon { continue; }
        if GRIDS[i] == undefined { continue; }
        if LOCATIONS[i].serializable == false { continue; }

        var blob = create_grid_serialization_data(GRIDS[i]);

        if blob[$ "terrain_buffer"] != undefined {
            buffer_save(blob.terrain_buffer, mp_dir() + MP_WORLD_TERRAIN_FILE);
            buffer_delete(blob.terrain_buffer);
            blob.terrain_buffer = undefined;
            farm_terrain_saved = true;
        }

        array_push(locations, {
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
        });
    }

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
        header:    header,
        dyn_grids: dyn_grids,
        locations: locations,
        world_facts: mp_serialize_world_facts(),
        scene_history: MIST.scene_history.keys(),
        daycare: DAYCARE != undefined ? serialize_daycare() : undefined,
    };

    mp_ev_hold(snapshot.ev_seq); // events after this one must stay in our list until the joiner has applied the copy
    global.mp_snap_jack = snapshot.joiner_ack; // and hers after her mark in her list (mp_ev_ack)
    mp_progress_snapshot_build(snapshot); // MP_PROGRESS_HOOK
    mp_ich_snapshot_build(snapshot);      // chests in rooms the game does not save (MpChests.gml)
    var _fh = mt_fh_snapshot_part();      // her figure from the host's file, only with the config key farmhand (MpFarmhand.gml)
    if (_fh != undefined) { snapshot.farmhand = _fh; }
    mt_sorter_snapshot_build(snapshot);   // chest names (MpSorter.gml)
    save_text_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, json_stringify(snapshot)); // compact, as out.json: save_json_file pretty-prints 2 MB on the main thread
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
function mp_world_keep_private() {
    var _out = [];
    with obj_item {
        if (self[$ "mp_private"] ?? false) { array_push(_out, { loc: -1, x: self.x, y: self.y, items: self.items }); }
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

function mp_collect_turn_in_boxes() {
    var _out = [];
    if GRIDS == undefined { return _out; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if _g == undefined { continue; }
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

function mp_strip_turn_in_boxes() {
    if GRIDS == undefined { return; }
    for (var _i = 0; _i < LocationId.LEN; _i++) {
        var _g = GRIDS[_i];
        if _g == undefined { continue; }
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
        if _wf[$ "expirator"] != undefined { T2R.schedule_deserialize_expirator(_wf.expirator); }
        T2R.update();
        show_debug_message("[MT] adopted host world facts (areas / milestones)");
    } catch (_e) { show_debug_message("[MT] adopt world facts failed: " + string(_e)); }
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

function mp_scene_completion_is_personal(_id) {
    if array_contains(MP_LOCAL_SCENES, _id) || mp_scene_solo(_id) || array_contains(MP_OWN_SCENES, _id) { return true; }
    return CUTSCENES != undefined && mp_scene_has_personal_reward(CUTSCENES.get(_id));
}

// Ordinary world milestones are reflected here. A scene that gives a spell,
// mana or an item stays unwatched until this player's own scene completes.
function mp_adopt_scene(_id) {
    if mp_scene_completion_is_personal(_id) { return; }
    if MIST.scene_history.contains(_id) { return; }
    var _c = CUTSCENES.get(_id);
    if _c == undefined { return; }
    if MIST.is_running() && MIST.active_cutscene.id == _id { return; } // playing it right now: vanilla grants
    MIST.scene_history.insert(_id);
    show_debug_message("[scene] adopt " + _id + " played by the partner");
    try { trigger_scene_object_removals(_id); } // idempotent, Mist.gml:1302
    catch (_e) { show_debug_message("[MT] scene removals " + string(_id) + " failed: " + string(_e)); }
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
function mp_world_replay_own(_ack) {
    var _grid_kinds = ["rspawn", "rgone", "csub", "hit", "gone", "spawn", "fspawn", "bspawn", "cslot", "cstate", "estate", "lon", "tgk", "tw", "isp", "ipk", "cicon"];
    var _q = global.mp_ev_queue;
    var _n = 0;
    for (var _i = 0; _i < array_length(_q); _i++) {
        var ev = _q[_i];
        if ev.s <= _ack { continue; }
        if ev.k == "p_hm" {
            try { mp_prog_on_home(ev, true); _n++; } catch (_he) { show_debug_message("[MT] replay p_hm failed: " + string(_he)); }
            continue;
        }
        if !array_contains(_grid_kinds, ev.k) { continue; }
        var eloc = ev[$ "loc"];
        if !is_real(eloc) || eloc < 0 || eloc >= array_length(GRIDS) { continue; }
        var edi = ev[$ "di"];
        var egrid = (edi == undefined) ? GRIDS[eloc] : DYNAMIC_GRIDS.try_get(edi);
        if egrid == undefined || egrid.location_id != eloc { continue; }
        try { if mp_apply_event(egrid, ev, false) { _n++; } } catch (_e) { show_debug_message("[MT] replay " + ev.k + " failed: " + string(_e)); }
    }
    if _n > 0 { show_debug_message("[MT] replayed " + string(_n) + " own events onto the world copy"); }
}

// Sync baselines belong to the grid they were taken on; the world copy swaps it (apply and again on arrival).
function mp_world_reset_baselines() {
    global.mp_grid_loc    = -1;
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
    global.mp_picked_up   = {};
    global.mp_animal_prev = {};
    global.mp_bldg_out    = {};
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
    return _r;
}

function mp_world_apply(snapshot) {
    if snapshot == undefined { return false; }
    if snapshot[$ "locations"] == undefined { return false; }
    if GRIDS == undefined { return false; }
    if !instance_exists(obj_ari) { return false; }

    if !mt_sync_world_enabled() { return false; }

    var _first = !global.mp_world_adopted; // her first copy of the host's world: her solo progress must not leak into it
    if !global.mp_world_adopted {
        mt_hard_save("client joining host — preserving original world", "join");
        global.mp_world_adopted = true;
    }

    var _turn_in_boxes = [];
    try { _turn_in_boxes = mp_collect_turn_in_boxes(); } catch (_tibe) {}
    var _private_stacks = [];
    try { _private_stacks = mp_world_keep_private(); } catch (_pse) { show_debug_message("[MT] keep private stacks failed: " + string(_pse)); }

    var header = snapshot[$ "header"];
    mt_lobby_run_head_apply(header);

    mp_animal_hold_clear();
    with obj_player_animal { instance_destroy(); }

    var farm_buffer = undefined;
    if header != undefined && header[$ "has_farm_terrain"] == true {
        var tpath = mp_dir() + MP_WORLD_TERRAIN_FILE;
        if file_exists(tpath) { farm_buffer = buffer_load(tpath); }
    }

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
        var entry = locs[li];
        var i     = entry.loc;
        var data  = entry.data;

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
            grid.load(data, tb);
            load_npc_farms(grid);
            grid.is_setup = true;
            if GRIDS[i] != undefined { array_push(_old_grids, GRIDS[i]); }
            // A fresh grid has no items on the ground; take the host's (restored on room start, Mist.gml:1180).
            if entry[$ "lost"] != undefined { grid.lost_items = mp_world_load_lost(entry.lost); _has_lost = true; }
            GRIDS[i] = grid;
            applied++;
        } catch (e) {
            show_debug_message("[MT] apply: location " + string(i) + " failed: " + string(e));
        }
    }

    if farm_buffer != undefined { buffer_delete(farm_buffer); }
    mp_forget_old_nodes(_old_grids);
    global.__buildings = undefined;
    try { mp_prog_animal_apply_daycare(snapshot[$ "daycare"]); } catch (_e) { mp_prog_err("snap_daycare", _e); }

    mp_apply_world_facts(snapshot);
    mp_apply_scene_history(snapshot);

    mp_strip_turn_in_boxes();
    mp_reinsert_turn_in_boxes(_turn_in_boxes);
    mp_ich_snapshot_apply(snapshot);
    mt_sorter_snapshot_apply(snapshot);
    mp_progress_snapshot_apply(snapshot); // MP_PROGRESS_HOOK
    mp_world_apply_figure(snapshot);      // her figure from the host's save, after the shared gold and renown are in (MpFarmhand.gml)

    if header != undefined {
        var _hs = 0;
        try {
            _hs = 1;
            if header[$ "cal"] != undefined { CALENDAR.time = header.cal; }
            _hs = 2;
            if header[$ "clk"] != undefined { CLOCK.time = header.clk; }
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

    // Until the taxi below re-enters the room, objects keep stepping on the grid they stand on: the fresh one has no
    // node renderers (obj_ari.gml:417/601, par_NPC.gml:1626 would read undefined). Game.gml:679-687 sets GRID itself.
    // Standing in a building interior (DYNAMIC_GRIDS, Game.gml:687) the room restarts on that grid, not on its template.
    var _old_grid = GRID;
    var _di = _old_grid.dyn_index;
    var _here = (_di == undefined) ? undefined : DYNAMIC_GRIDS.try_get(_di);
    if _here != undefined && _here.location_id != _old_grid.location_id { _here = undefined; }
    // The interior is gone from the host's world: its index is not in the new list, so the old grid cannot stay current
    // (Game.gml room_end, barn/coop case, reads DYNAMIC_GRIDS.get(GRID.dyn_index)); the room restarts on the template then.
    var _interior_gone = _old_grid.dyn_index != undefined && _here == undefined;
    if _here == undefined { _di = undefined; }
    GRID = _here ?? GRIDS[CURRENT_LOCATION_ID];
    // The host's list already holds the items lying here; drop the local copies before the room is
    // re-entered, or leaving the room would store them a second time (Game.gml:966).
    if _has_lost { with obj_item { instance_destroy(); } }
    try { mp_world_restore_private(_private_stacks, _has_lost); } catch (_pse2) { show_debug_message("[MT] restore private stacks failed: " + string(_pse2)); }
    mp_day_on_world_applied();
    if global.mp_day_save_pending {
        global.mp_day_save_pending = false;
        // save_game empties this room's ground list (SaveGame.gml:45); its items come back only on room start.
        var _items = ListFromArray(GRID.lost_items.to_array());
        mp_joiner_autosave();
        GRID.lost_items = _items;
    }

    mp_world_reset_baselines();
    // Her own events the host had not applied when the copy was built are in neither the copy nor (yet) the host's world:
    // onto the new grids with them; the host applies them from her list as before (the list is only cut by acks).
    var _ja = snapshot[$ "joiner_ack"];
    if snapshot[$ "joiner_sess"] != global.mp_ev_session || !is_real(_ja) { _ja = 0; }
    mp_world_replay_own(_ja);
    // Host events applied to the old world after the snapshot was built are replayed from the host's queue.
    var _hp = snapshot[$ "host_pid"];
    if _hp != undefined && snapshot[$ "ev_seq"] != undefined
        && global.mp_evsess_by_pid[$ string(_hp)] == snapshot[$ "ev_sess"] {
        global.mp_evseq_by_pid[$ string(_hp)] = snapshot.ev_seq;
    }

    show_debug_message("[MT] world applied: " + string(applied) + "/"
        + string(array_length(locs)) + " locations");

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
            if _hg != undefined && instance_exists(_hg) && _hg.visible
                && !mp_room_pos_has_object(_hg.x, _hg.y) {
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

    if !_interior_gone { GRID = _old_grid; }
    var itin = TaxiItinerary(location_id_to_gm_room(CURRENT_LOCATION_ID), _di);
    itin.set_instant(true);
    itin.set_exact_position(target_x, target_y);
    itin.set_arrival_callback(function(kx, ky, kdir) {
        mp_world_reset_baselines(); // scans in between ran on the old grid; the room now holds the new one
        obj_ari.x = kx;
        obj_ari.y = ky;
        obj_ari.face_dir(kdir);
    }, [target_x, target_y, keep_dir]);
    TAXI.taxi_player(itin);
    global.mp_roommate_due = true;
    return true;
}

// The host's state packets say which day she is on (mp_day_remember_host); a copy from an earlier day is old news.
function mp_world_snapshot_stale(_snap) {
    var _h = _snap[$ "header"];
    return is_struct(_h) && mt_is_number(_h[$ "cal"]) && global.mp_host_cal != undefined && _h.cal < global.mp_host_cal;
}

function mp_request_world_resync() {
    if mp_is_host() { return; }
    save_json_file(mp_dir() + "/mp_resync", { t: CALENDAR.time });
    show_debug_message("[MT] new day — requesting world re-sync from host");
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
            global.mp_bldg_out    = {};
        }
    } catch (_e) { show_debug_message("[MT] reset watered retile failed: " + string(_e)); }
}

// A world copy has arrived (the relay writes mp_apply_world when it is complete) and waits to be applied, or is being applied.
function mp_world_inbound() {
    return global.mp_fade != undefined || file_exists(mp_dir() + "/mp_apply_world");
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
            mp_world_serialize();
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
        var snap = try_read_json_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE);
        if snap == undefined {
            show_debug_message("[MT] apply: no world_snapshot.json in " + mp_dir());
        } else if !mp_ext_snapshot_ok(snap) {
            show_debug_message("[MT] apply: copy skipped, the host's extension is not ours '" + mp_ext_id() + "'");
        } else if mp_world_snapshot_stale(snap) {
            // A copy from before the host's night (received while she slept) would roll the joiner's morning back
            // for one fade; the day tick asks for a fresh one, and MP_RESYNC_RETRY_TICKS is the net when it already has.
            show_debug_message("[MT] apply: copy from day " + string(snap.header.cal) + " skipped, host is on day " + string(global.mp_host_cal));
        } else {
            mp_world_fade_start(snap);
        }
    }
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
    try { _ok = mp_world_apply(_st.snap); } catch (_e) { show_debug_message("[MT] apply failed: " + string(_e)); }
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

// Guest: a shop rolls its goods from the save id and the day (Stores.gml:132). Hers is not the host's, so the inn and every shop with
// random goods showed other wares than on the host's screen. A shop just opened gets its goods again with the host's id.
function mp_store_reroll() {
    if mp_is_host() { return; }
    var _m = ANCHOR.get_menu(Menu.Store);
    if _m == undefined || _m[$ "mp_rolled"] == true || _m[$ "categories"] == undefined { return; }
    _m.mp_rolled = true;
    var _w = mp_world_id();
    if _w == "" { return; }
    var _own = Game.unique_identifier;
    try {
        Game.unique_identifier = real(_w);
        _m.categories = create_store_stock(_m.store.id);
        Game.unique_identifier = _own;
        _m.select_category(0);
        if _m.stock.first() != undefined { _m.spawn_tooltip(_m.stock.first()); }
    } catch (_e) {
        Game.unique_identifier = _own;
        show_debug_message("[MT] shop goods from the host's id failed: " + string(_e));
    }
}
