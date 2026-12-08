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
    // The joiner's save is temporary (the host's save holds her figure), so nothing durable is written on her side.
    if (mt_role() == "join") { return "joiner (the host's save holds her figure)"; }
    if (!instance_exists(obj_ari)) { return "not in the world"; }
    if (!is_world_room(room())) { return "not in a world room"; }
    if (LOAD_SEQUENCE != undefined && LOAD_SEQUENCE.is_active()) { return "loading"; }
    if (ARI.end_of_day_sequence != false || LEAVING_EOD || ANCHOR.get_menu(Menu.Eod) != undefined) { return "end of day"; }
    if (ANCHOR.get_menu(Menu.Customization) != undefined) { return "character creator"; }
    if (TAXI.is_traveling() || MIST.is_running()) { return "travelling"; }
    if (mp_world_inbound()) { return "world copy being applied"; }
    if (mp_world_fade_blocked()) { return "fade or scene start"; }
    return "";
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
            // save_game returns nothing, so success is "a file is there that was not there before": the previous slot moves
            // aside first (not ending in .sav, so the game's own save list ignores it) and comes back if the save fails.
            var _prev = _path + ".prev";
            var _had = file_exists(_path);
            if (file_exists(_prev)) { file_delete(_prev); }
            if (_had) { file_rename(_path, _prev); }
            if (_had && !file_exists(_prev)) {
                _msg = "emergency save skipped: old slot not movable (save folder not writable?)";
            } else {
                save_game(_path); // synchronous, no network, no relay
                if (file_exists(_path)) {
                    if (_had) { file_delete(_prev); }
                    _msg = "emergency save written: " + _slot + " (" + string(round((get_timer() - _t0) / 1000)) + " ms)";
                } else {
                    if (_had) { file_rename(_prev, _path); }
                    _msg = "emergency save skipped: save_game left no file";
                }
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
    } catch (_e) {
        show_debug_message("[MT] crash handler not registered: " + string(_e));
    }
}
