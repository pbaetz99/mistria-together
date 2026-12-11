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
    var _r = self.__mp_mark_played(_sc);
    try {
        if mt_role() != "off" && global.mp_scene[$ "replay"] != _sc && mp_scene_catchup_room(_sc) != undefined {
            mp_emit_event({ k: "scene_done", sc: _sc });
        }
    } catch (_e) { mp_prog_err("scene_done", _e); }
    return _r;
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
