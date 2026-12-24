// Story scenes whose entrances or original quest actions can already have
// changed in the host's world. Use their authored rooms, never the room where
// the partner happened to send the completion packet.
function mp_scene_catchup_room(_sc) {
    switch (_sc) {
        case "post_water_seal":
        case "post_earth_seal":
        case "delivering_the_sealing_scroll": return LocationId.Farm;
        case "break_fire_seal": return try_string_to_location_id("fire_seal");
        case "priestess_quarters_pt_2": return LocationId.PriestessQuarters;
    }
    return undefined;
}

function mp_scene_catchup_note(_sc) {
    if !is_string(_sc) { return; }
    var _loc = mp_scene_catchup_room(_sc);
    if _loc == undefined || CUTSCENES.get(_sc) == undefined || mp_scene_played(_sc) || mp_scene_id() == _sc { return; }
    var _d = mp_scene_due_find(_sc);
    if _d != undefined {
        _d.loc = _loc;
        _d.replay = true;
        _d.q = undefined;
    } else if array_length(global.mp_due_box.l) < MP_DUE_LOAD_MAX {
        array_push(global.mp_due_box.l, { sc: _sc, loc: _loc, q: undefined, replay: true }); // q: the normal request path reads it (MpIntro.gml)
    }
}

function mp_scene_mark_played(_sc) {
    if global.mp_scene[$ "watching"] == true { show_debug_message("[scene] watched " + string(_sc) + ": stays the partner's, not marked here"); return undefined; }
    var _r = self.__mp_mark_played(_sc);
    try {
        if mt_role() != "off" && global.mp_scene[$ "replay"] != _sc && mp_scene_catchup_room(_sc) != undefined {
            mp_emit_event({ k: "scene_done", sc: _sc });
        }
    } catch (_e) { mp_prog_err("scene_done", _e); }
    return _r;
}

// The partner's friendship heart scene we watch (own hearts, she started it): her hearts and her history, items for both (MpWorld.gml).
function mp_scene_watching(_sc) {
    var _st = global.mp_scene;
    return _st.both && _st.own == false && mp_hearts_own() && mp_scene_friend_heart(_sc);
}

function mp_scene_hearts_now() {
    var _hp = array_create(NpcId.LEN, 0);
    for (var _i = 0; _i < NpcId.LEN; _i++) { _hp[_i] = NPCS[_i].heart_points; }
    return _hp;
}

// The game's clean_up_scene (Mist.gml:603) with give_both: it reads given_items from CUTSCENES itself (Mist.gml:710), not from the
// running copy, so an item list she had already is emptied for this one call and put back. A watched scene is not marked played here
// (mp_scene_mark_played), its items are noted as hers (mt_given_<scene>) and our hearts go back to their value at its start.
// Its ground rewards (drop_items, the heart crystals) go into her bag: each game's copy laid one on the shared ground and one player took
// both (lab scenes18 22.12.2026). What the script dropped already (Std.gml drop_item, it sets mist_id) goes with them.
function mp_scene_clean_up() {
    var _st = global.mp_scene;
    var _sc = self.active_cutscene.id;
    var _c = CUTSCENES.get(_sc), _keep = undefined, _watch = false, _drops = undefined, _had = false;
    try {
        _watch = mp_scene_watching(_sc);
        _had = mp_scene_give_withheld(_c, self.scene_history.contains(_sc), T2R.read("mt_given_" + _sc) == true);
        if mt_role() != "off" && array_length(_c[$ "drop_items"] ?? []) > 0 {
            _drops = _c.drop_items;
            _c.drop_items = [];
            with obj_item { if self.mist_id != undefined { instance_destroy(self); } }
        }
        if _had {
            _keep = _c.given_items;
            _c.given_items = [];
            if array_length(_keep) > 0 { show_debug_message("[scene] " + _sc + ": items had already, not given again"); }
        } else if mt_role() == "join" && (_c[$ "when_sleeping"] == true || _c[$ "ends_day"] == true) && array_length(_c.given_items) > 0 {
            _keep = _c.given_items;
            _c.given_items = mp_scene_gift_bed(_keep);
        } else if _watch && !_c.can_repeat && array_length(_c.given_items) > 0 { T2R.write("mt_given_" + _sc, true); }
    } catch (_e) { mp_prog_err("scene_give", _e); }
    _st.watching = _watch;
    var _err = undefined;
    try { self.__mp_clean_up(); } catch (_e) { _err = _e; }
    _st.watching = false;
    if _keep != undefined { _c.given_items = _keep; }
    if _drops != undefined {
        _c.drop_items = _drops;
        try { if !_had { mp_scene_give_drops(_sc); } } catch (_e) { mp_prog_err("scene_drops", _e); }
    }
    if _watch { try { _st.watched = { sc: _sc, d: mp_w_today() }; mp_scene_watch_end(); } catch (_e) { mp_prog_err("scene_watch", _e); } }
    var _j = (array_length(_c.given_items) > 0 || _drops != undefined) ? mt_fhn_join() : undefined;
    if _j != undefined { _j.all = true; } // gift and "seen" are two sections of her figure: they go to the host together (MpFarmhandNet.gml)
    if _err != undefined { throw _err; }
}

// The ground rewards of a scene (drop_items), noted as had (mt_given_<scene>, it travels in her figure with the bag: both or neither
// reach the host's save). What a full bag drops stays hers (MpItems.gml mt_give_filter). _copy: inside a world copy give_item's drop would lie
// in the room that is left now (as mt_photo_after_copy), so it is laid on the new ground.
function mp_scene_give_drops(_sc, _copy = false) {
    var _drops = CUTSCENES.get(_sc).drop_items;
    if array_length(_drops) == 0 { return; }
    // No figure and no copy keeps her stacks on the ground of a barn, a coop (mt_priv_read) or the mine: with a full bag there it waits, without a note, for
    // the next copy (mp_scene_drops_settle; it settles nothing while the host keeps no figure of hers). Lab pickup13 24.12.2026: gone after the night.
    if mt_role() == "join" && (GRID.dyn_index != undefined || GRID.location_id == LocationId.Dungeon) && !ARI.inventory.can_add(_drops[0].item_id) && (mt_fhn_join() != undefined || !mt_fh_enabled()) { return; }
    T2R.write("mt_given_" + _sc, true);
    for (var _i = 0; _i < array_length(_drops); _i++) {
        var _id = _drops[_i].item_id;
        if !_copy || ARI.inventory.can_add(_id) { ARI.give_item(_id, 1, true, false); continue; }
        var _l = List();
        _l.push(new LiveItem(_id));
        mt_priv_lay(_l);
    }
    var _j = mt_fhn_join();
    if _j != undefined { _j.all = true; }
}

// Joiner, after a full copy and her figure: a scene in the host's history (_sh) whose ground reward she has no note of. Her game was gone or
// without a link when he played it to its end (lab 11, 23.12.2026: her heart crystal was lost for good), so she gets it now.
// mt_given_drops: her notes are complete for this farm. Without it (a figure from before the notes, or a player new to this farm,
// mt_fh_snapshot_apply) what is in his history counts as had. _p: the copy's part "farmhand".
function mp_scene_drops_settle(_sh, _p) {
    if mt_role() != "join" || !is_array(_sh) { return; }
    var _j = mt_fhn_join();
    if mt_fh_enabled() && (_j == undefined || !is_struct(_p) || _j.ep != _p.ep) { return; } // the host still chooses her figure (the next copy tells) or keeps none
    var _new = T2R.read("mt_given_drops") != true;
    for (var _i = 0; _i < array_length(_sh); _i++) {
        var _sc = _sh[_i], _c = CUTSCENES.get(_sc);
        // not in her history: hers to play (the fire seal) or running right now, its own end gives
        if _c == undefined || _c.can_repeat || array_length(_c[$ "drop_items"] ?? []) == 0 || !MIST.scene_history.contains(_sc) || T2R.read("mt_given_" + _sc) == true { continue; }
        if _new { T2R.write("mt_given_" + _sc, true); continue; }
        mp_scene_give_drops(_sc, true);
        if T2R.read("mt_given_" + _sc) == true { show_debug_message("[scene] " + _sc + ": played to its end by the host, its ground reward is given now"); }
    }
    if _new { T2R.write("mt_given_drops", true); }
}

// Joiner, a scene in the night: what does not fit her bag goes to the bed as the game puts it (Mist.gml mist_give_items_after_scene, past
// give_item), but tagged hers: she stands in her own night's copy of the room, which his morning copy replaces. Returns what is left to the game.
function mp_scene_gift_bed(_its) {
    var _left = [], _at = player_wake_position();
    for (var _i = 0; _i < array_length(_its); _i++) {
        var _it = _its[_i];
        if !requirements_pass(_it.requirements) || ARI.inventory.can_add(_it.item_id, _it.quantity) { array_push(_left, _it); continue; }
        var _l = List();
        for (var _n = 0; _n < _it.quantity; _n++) {
            var _li = new LiveItem(_it.item_id);
            if _it.infusion != undefined { _li.infusion = _it.infusion; }
            _l.push(_li);
        }
        _l.mp_private = true;
        GRIDS[_at.location_id].lost_items.push({ x: _at.pos.x, y: _at.pos.y, items: _l });
    }
    return _left;
}

// Our hearts back to their value at the start of her scene (T2 heart points ran in both games, T2r.gml:1034-1039): hers alone.
function mp_scene_watch_end() {
    var _hp = global.mp_scene.watch;
    global.mp_scene.watch = undefined;
    if !is_array(_hp) { return; }
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        if NPCS[_i].heart_points != _hp[_i] { NPCS[_i].heart_points = _hp[_i]; NPCS[_i].report_hearts(); }
    }
}

function mp_scene_catchup_active() {
    return global.mp_scene[$ "replay"] != undefined;
}

function mp_scene_catchup_start(_sc) {
    mp_scene_install();
    global.mp_scene.replay = _sc;
    var _started = false;
    try {
        _started = mp_scene_start_raw(_sc);
        if _started {
            // The partner has already done the quest and made its world
            // drops. Spells, mana and inventory gifts are still vanilla.
            var _c = MIST.active_cutscene;
            var _copy = {};
            var _keys = struct_get_names(_c);
            for (var _i = 0; _i < array_length(_keys); _i++) { _copy[$ _keys[_i]] = _c[$ _keys[_i]]; }
            _copy.quest_to_start = undefined;
            _copy.quest_to_progress = undefined;
            _copy.drop_items = [];
            _copy.heart_level_changes = [];
            MIST.active_cutscene = _copy;
            MIST.arbitrary_quest_to_progress = undefined;
            return true;
        }
    } catch (_e) {
        // Avoid an automatic retry every poll on a world that cannot play it.
        // Retrying on a fresh visit or via the game's original trigger is fine.
        mp_scene_start_abort();
        mp_prog_err("scene_catchup", _e);
    }
    global.mp_scene.replay = undefined;
    return false;
}

// Heart scenes per player, one shared quest book: the first player's heart scene completes its quest for both, and that quest was
// the second player's only trigger (labs 22.12.2026: quest done, scene not seen). Her own copy is owed: due in its room (MpIntro.gml) once
// her own hearts reach it, from the day after the quest was completed (its time is in the save), the lower scenes of that villager first.
// Read from the book and her history, so it also mends older saves. The quest is over: no second reward, and items had while watching
// are not given again (mp_scene_give_withheld). The private 8-heart
// scenes too (mp_scene_owed_free). Not in it, having no quest: march_eight_hearts (its own trigger on the farm), 10 hearts (the ring).
global.mp_scene_owed = undefined; // the table { sc, npc, h, q, loc }, read once from the quests

function mp_scene_owed_rows() {
    if global.mp_scene_owed != undefined { return global.mp_scene_owed; }
    if array_length(global.mp_qhold_box.hs) > 0 { return []; } // a held target names no room (mp_qhold_begin)
    // started by the talk that turns the quest in, not by a room: the room each script opens in
    var _found = [{ sc: "balor_two_hearts", q: "tall_dark_and_mysterious", loc: try_string_to_location_id("town") },
        { sc: "ryis_two_hearts", q: "bird_song", loc: try_string_to_location_id("landens_house_f1") },
        { sc: "valen_four_hearts", q: "batch_312", loc: try_string_to_location_id("clinic_f1") },
        { sc: "juniper_eight_hearts", q: "potions_and_errands", loc: try_string_to_location_id("bathhouse") }];
    var _qs = QUESTS.keys();
    for (var _i = 0; _i < array_length(_qs); _i++) {
        var _tasks = QUESTS.get(_qs[_i]).tasks;
        for (var _j = 0; _j < _tasks.count(); _j++) {
            var _ts = _tasks.get(_j).query_targets;
            for (var _k = 0; _k < _ts.count(); _k++) {
                var _t = _ts.get(_k);
                if _t.type == QuestQueryType.Cutscene { array_push(_found, { sc: _t.cutscene, q: _qs[_i], loc: _t.cutscene_location }); }
            }
        }
    }
    var _rows = [];
    var _words = MP_HEART_FRIEND_WORDS; // a macro of an array literal: MACRO[_i] does not parse
    for (var _w = 0; _w < array_length(_words); _w++) { // by hearts: the order they are owed in
        for (var _f = 0; _f < array_length(_found); _f++) {
            var _r = _found[_f];
            if _r.loc == undefined || !string_ends_with(_r.sc, "_" + _words[_w] + "_hearts") { continue; }
            array_push(_rows, { sc: _r.sc, npc: string_split(_r.sc, "_")[0], h: 2 * (_w + 1), q: _r.q, loc: _r.loc });
        }
    }
    global.mp_scene_owed = _rows;
    return _rows;
}

// A scene with the romantic choice: not while the villager is with the partner, nor once she has given her own answer (the game's letters
// for it ask for <npc>_status "undefined" too; a second choice could turn her spouse into a best friend). Others are always free.
function mp_scene_owed_free(_r) {
    if CUTSCENES.get(_r.sc)[$ "romantic_choice_warning"] == undefined { return true; }
    var _s = T2R.read(_r.npc + "_status");
    return !(is_string(_s) && _s != "undefined") && !mp_rom_taken(_r.npc, mp_rom_other());
}

// From mp_romance_tick (a role is on, own hearts, the world not busy), once a second.
function mp_scene_owed_poll() {
    if !mp_hearts_own() { return; }
    var _rows = mp_scene_owed_rows(), _open = {};
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _r = _rows[_i];
        if _open[$ _r.npc] == true || mp_scene_played(_r.sc) { continue; }
        _open[$ _r.npc] = true; // the later ones of this villager wait for it
        var _due = mp_scene_due_find(_r.sc);
        if !mp_scene_owed_free(_r) { // taken back quietly; the scene stays unseen and is owed again when that ends
            if _due != undefined && _due[$ "owed"] == true { mp_scene_due_drop(_r.sc); }
            continue;
        }
        var _done = QUEST_LOG.completion_timestamps.get_or(_r.q, 0);
        if (!QUEST_LOG.completed.contains(_r.q) || _done >= mp_w_today() * days(1)
            || NPCS[string_to_npc_id(_r.npc)].heart_level() < _r.h || _due != undefined) { continue; }
        array_push(global.mp_due_box.l, { sc: _r.sc, loc: _r.loc, mt: "", q: undefined, owed: true });
        show_debug_message("[MT] scene " + _r.sc + " is owed here: the partner finished its quest");
    }
}
