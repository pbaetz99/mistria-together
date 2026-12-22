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
function mp_scene_clean_up() {
    var _st = global.mp_scene;
    var _sc = self.active_cutscene.id;
    var _c = CUTSCENES.get(_sc), _keep = undefined, _watch = false;
    try {
        _watch = mp_scene_watching(_sc);
        if mp_scene_give_withheld(_c, self.scene_history.contains(_sc), T2R.read("mt_given_" + _sc) == true) {
            _keep = _c.given_items;
            _c.given_items = [];
            if array_length(_keep) > 0 { show_debug_message("[scene] " + _sc + ": items had already, not given again"); }
        } else if _watch && !_c.can_repeat && array_length(_c.given_items) > 0 { T2R.write("mt_given_" + _sc, true); }
    } catch (_e) { mp_prog_err("scene_give", _e); }
    _st.watching = _watch;
    var _err = undefined;
    try { self.__mp_clean_up(); } catch (_e) { _err = _e; }
    _st.watching = false;
    if _keep != undefined { _c.given_items = _keep; }
    if _watch { try { _st.watched = { sc: _sc, d: mp_w_today() }; mp_scene_watch_end(); } catch (_e) { mp_prog_err("scene_watch", _e); } }
    if _err != undefined { throw _err; }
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
