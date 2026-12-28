// Emergency save on an unhandled GML error (game or mod code). The game hands a callback to the runner with
// exception_state (Setup.gml:57); the runner calls it while the VM is still alive, before error_log.json is written and
// before the crash dialog. We replace it with a wrapper that builds the game's own context first (chained, so the crash
// report is unchanged), then writes one save into a fixed slot of its own and adds one field to the context.
// Limits: a hang or freeze never reaches a handler, nor does a native crash of the runner; there is no periodic autosave.
#macro MT_EMERGENCY_IDENT 1000000003 // next to the backup idents (MpMenu.gml); one slot per game ident, newest wins

// Why a save is not safe right now, or "" when it is. Like mp_world_game_is_busy (MpDay.gml) but without the pause and
// menu checks: a crash in a menu is exactly the case to keep.
function mp_emergency_blocker() {
    var _rt = __mt_runtime();
    if (_rt[$ "crash_save"] == false) { return "switched off (config crash_save)"; }
    // The joiner's own save is not the world (the host's is), so no emergency copy is written on her side.
    if (mt_role() == "join") { return "joiner"; }
    if (!instance_exists(obj_ari)) { return "not in the world"; }
    if (!is_world_room(room())) { return "not in a world room"; }
    if (LOAD_SEQUENCE != undefined && LOAD_SEQUENCE.is_active()) { return "loading"; }
    if (ARI.end_of_day_sequence != false || LEAVING_EOD || ANCHOR.get_menu(Menu.Eod) != undefined) { return "end of day"; }
    if (ANCHOR.get_menu(Menu.Customization) != undefined) { return "character creator"; }
    if (TAXI.is_traveling() || MIST.is_running()) { return "scene or script running"; }
    if (mp_world_inbound()) { return "world copy being applied"; }
    if (mp_world_fade_blocked() && !mp_emergency_choice_whole()) { return "fade or scene start"; }
    return "";
}

// The stable choice fades back into the room it came from (FarmBuildingSelectionMenu.gml:99) and runs what it ends with while the screen is still
// dark. A crash there wrote no save and the host's day was gone (lab gaps16, 25.12.2026, three of eight). That fade is no scene and no load, the
// room stands (travel, a scene, a load and a world copy are asked before this). true while nothing is half done: no adoption with a stable chosen
// (it pays before it places the animal, AdoptionMenu.gml:175-189) and the animal of the journal or the daycare stands in as many places as it
// should. A move takes it out of its stable before it places it (AnimalMenu.gml:411), a return from daycare places it before it takes it off the
// daycare list (DaycareMenu.gml:134), and what the partner did to it while we chose comes on top: fetched by her into one stable and placed by us
// in another it stands in two stalls with one stable in its own field (review 25.12.2026: saved twice, Stable.gml:647 writes every stall).
// Closed, the choice is over: the game closes it right after what it ends with has run through (FarmBuildingSelectionMenu.gml:149-156; had that
// thrown, the game had ended there), an adoption is paid and placed. The menu goes a frame later, the fade it left behind (mp_es_fade, mt_on_menu_closed)
// still runs for half a second; any other fade is a new one and blocks (lab b16-heart 27.12.2026, no-1 to no-5: the day was gone).
function mp_emergency_choice_whole() {
    var _sel = ANCHOR.get_menu(Menu.FarmBuildingSelection);
    if (global.mp_scene.go != undefined) { return false; }
    if (_sel == undefined) { return SCREEN_FADER.active_fade != undefined && SCREEN_FADER.active_fade == global[$ "mp_es_fade"]; }
    if (_sel.close_requested) { return true; }
    if (_sel.output_building_idx == undefined) { return true; } // Back: nobody acts on it
    if (ANCHOR.get_menu(Menu.Adoption) != undefined) { return false; }
    var _am = ANCHOR.get_menu(Menu.Animal);
    var _an = (_am != undefined) ? _am[$ "selected_animal"] : ((ANCHOR.get_menu(Menu.Daycare) != undefined) ? _sel.end_callback_args[0] : undefined);
    if (_an == undefined) { return true; }
    // Ours as of the last look at the stables; her sale takes it off that list (mp_prog_on_animal_gone). One she sold has no place and the move
    // threw at its first line (AnimalMenu.gml:405): whole. Before the first look and without a session (no look runs) it counts as ours.
    var _seen = mp_progress_state().animals;
    var _ours = !mp_is_host() || _seen == undefined || _seen[$ string(_an.idx)] != undefined;
    return mp_emergency_homes(_an) == (_ours ? 1 : 0);
}

// In how many places the animal stands: every stall of every stable, and the daycare.
function mp_emergency_homes(_an) {
    var _n = _an.in_daycare() ? 1 : 0, _bs = mp_prog_stalls();
    for (var _i = 0; _i < array_length(_bs); _i++) {
        var _stalls = _bs[_i].stable.stalls;
        for (var _j = 0; _j < _stalls.count(); _j++) { if (_stalls.get(_j) == _an) { _n++; } }
    }
    return _n;
}

// Returns the log text "emergency save written: <slot>" or "emergency save skipped: <why>". Never throws.
function mp_emergency_save() {
    var _rt = __mt_runtime();
    var _slot = string(MT_EMERGENCY_IDENT);
    var _msg = "";
    if (_rt[$ "es_busy"] == true) { return "emergency save skipped: already running (error inside the save)"; } // kept set on purpose: no second try
    _rt.es_busy = true; // also makes the sidecar write the chests as of the last save (mt_modsave_data): never ahead of the game's save
    try {
        var _t0 = get_timer();
        var _why = mp_emergency_blocker();
        if (_why != "") {
            _msg = "emergency save skipped: " + _why;
        } else {
            var _path = exact_save_path(Game.unique_identifier, true, MT_EMERGENCY_IDENT);
            ARI.save_position = mp_save_position(); // never outside the house (MpDay.gml)
            var _x_old = global[$ "mp_es_extra"];
            mp_emergency_extra(); // the live chests and due scenes for this slot (the sidecar's own keys stay as of the last save)
            var _fail = mp_emergency_write(_path);
            if (_fail == "") {
                _msg = "emergency save written: " + _slot + " (" + string(round((get_timer() - _t0) / 1000)) + " ms)";
            } else {
                _msg = "emergency save skipped: " + _fail;
                global.mp_es_extra = _x_old; // the old slot is back, so is its sidecar part
                mt_modsave_write();
            }
        }
    } catch (_e) {
        _msg = "emergency save skipped: failed (" + string(_e) + ")";
    }
    _rt.es_busy = undefined;
    show_debug_message("[MT] " + _msg); // log.txt, which the crash report tails
    try { mmapi_log_info(MT_MOD, _msg); mmapi_log_flush(MT_MOD); } catch (_e2) {}
    return _msg;
}

// Writes the slot; "" on success, else why not. save_game returns nothing, so success is "a file is there that was not there before":
// the old slot moves aside first (not ending in .sav, so the game's save list ignores it) and comes back on any failure,
// also when save_game throws partway. A .prev left by an interrupted run with no slot beside it is that run's old slot.
function mp_emergency_write(_path) {
    var _prev = _path + ".prev";
    if (!file_exists(_path) && file_exists(_prev)) { file_rename(_prev, _path); }
    var _had = file_exists(_path);
    if (_had) {
        if (file_exists(_prev)) { file_delete(_prev); }
        file_rename(_path, _prev);
        if (file_exists(_path)) { return "old slot not movable (save folder not writable?)"; }
    }
    var _err = "";
    try { save_game(_path); } catch (_e) { _err = "failed (" + string(_e) + ")"; }
    if (_err == "" && file_exists(_path)) {
        if (_had) { file_delete(_prev); }
        return "";
    }
    if (file_exists(_path)) { file_delete(_path); } // a partial file is no save
    if (_had) { file_rename(_prev, _path); }
    return (_err != "") ? _err : "save_game left no file";
}

// The callback the runner calls on an unhandled error: the game's context plus "emergency_save". Returns a struct always.
function mp_crash_context() {
    var _ctx = undefined;
    try { _ctx = create_world_error_context(); } catch (_e) { _ctx = undefined; }
    if (!is_struct(_ctx)) { _ctx = {}; }
    _ctx.emergency_save = mp_emergency_save();
    return _ctx;
}

// Once, from mt_install (after Setup ran). Only where the game itself reports crashes (RUN_TATTLETALE),
// so the mod never switches the crash reporter on.
function mp_crash_register() {
    try {
        if (RUN_TATTLETALE) { exception_state(mp_crash_context); }
        else { show_debug_message("[MT] emergency save not registered: the game's crash reporter is off"); }
    } catch (_e) {
        show_debug_message("[MT] crash handler not registered: " + string(_e));
    }
}

// The sidecar is one file per farm, but the chests it holds (rooms the game does not save) must match the slot that is loaded.
// The regular keys stay as of the last real save (mt_modsave_data, es_busy); the live values go under "emergency" for this slot only
// (mt_modsave_load takes them when the emergency slot is loaded; every later save keeps the key). Failing here costs only the match.
function mp_emergency_extra() {
    global.mp_es_extra = undefined;
    try {
        var _locs = mp_ich_records(); // reads only, nothing of the last save's state changes
        var _x = { ident: mp_ich_save_ident(), due: mp_scene_due_list() };
        if (struct_names_count(_locs) > 0) { _x.ichests = { v: 1, locs: _locs }; }
        global.mp_es_extra = _x;
    } catch (_e) {
        show_debug_message("[MT] emergency save: live chests not captured: " + string(_e));
    }
}

// True for the path of the emergency slot (Game.last_serde_path while a load runs, set before save.game_loaded).
function mp_is_emergency_path(_path) {
    return is_string(_path) && string_pos("-" + string(MT_EMERGENCY_IDENT) + ".sav", _path) > 0;
}
