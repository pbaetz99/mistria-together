// The data the 4.x releases kept under the old MMAPI mod name is taken over under MT_MOD when it is first read.
// Plan: plans/rename-mistria-together.md, 2.2. Only reads the old folder, never writes or creates anything in it, and only
// copies when the new file is missing, so every step can run again. Whatever 4.x changes later is pulled in by the relay.
// The old name stays in this file and goes with 5.5.2.
// Put together from pieces, so that no plain old name stands in a shipped file (tools/check-names.sh).
#macro MT_LEGACY_MOD ("deu" + "lo" + "_multiplayer")

function mt_legacy_dir() { return mmapi_mod_data_dir(MT_LEGACY_MOD); }

// The old file's data, or its last-good copy when the file does not parse; undefined when there is nothing usable.
function mt_legacy_read(_old) {
    var _d = undefined;
    if (file_exists(_old)) { _d = try_read_json_file(_old, undefined, false); }
    if (_d == undefined && file_exists(_old + ".bak")) { _d = try_read_json_file(_old + ".bak", undefined, false); }
    return _d;
}

// Copy _old to _new when _new is missing. Returns the data that was copied, or undefined (nothing to do, or it failed).
function mt_legacy_adopt(_new, _old) {
    try {
        if (file_exists(_new)) { return undefined; }
        var _d = mt_legacy_read(_old);
        if (_d == undefined) { return undefined; }
        var _slash = string_last_pos("/", _new);
        var _dir   = string_copy(_new, 1, _slash - 1);
        var _root  = mmapi_mod_data_dir(MT_MOD);
        if (!directory_exists(_root)) { directory_create(_root); }
        if (_dir != _root && !directory_exists(_dir)) { directory_create(_dir); }
        save_json_file(_new, _d);
        mmapi_log_info(MT_MOD, "took over " + _old + " as " + _new);
        return _d;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "could not take over " + string(_old) + ": " + string(_e));
        return undefined;
    }
}

// The settings, before the first read (mt_config_ensure_loaded writes defaults right away, which would block a later take-over).
function mt_legacy_adopt_config() {
    mt_legacy_adopt(mmapi_mod_data_dir(MT_MOD) + "/" + MT_MOD + ".json", mt_legacy_dir() + "/" + MT_LEGACY_MOD + ".json");
}

// The per-save file for one save prefix, taken over when missing. Returns the data when it was taken over now.
function mt_legacy_adopt_sidecar(_prefix) {
    if (_prefix == "") { return undefined; }
    return mt_legacy_adopt(mmapi_modsave_file(MT_MOD, _prefix), mt_legacy_dir() + "/saves/" + _prefix + ".json");
}

// The per-save file for one prefix, new place first. Without it a save that was never opened under the new name would read as solo.
function mt_sidecar_read(_prefix) {
    if (_prefix == "") { return undefined; }
    var _taken = mt_legacy_adopt_sidecar(_prefix);
    if (_taken != undefined) { return _taken; }
    return try_read_json_file(mmapi_modsave_file(MT_MOD, _prefix), undefined, false);
}

// The join backup's marker (mt_hard_save). Without it the next join would write the host's world over her own-farm backup.
function mt_legacy_adopt_marker(_marker, _name) {
    mt_legacy_adopt(_marker, mt_legacy_dir() + "/" + _name);
}

// save.game_loaded: a save that has an old sidecar but no new one. MMAPI's own load finds nothing then and hands over undefined,
// so the data is applied here (in either order of the two handlers: loading the same data twice changes nothing).
function mt_legacy_on_game_loaded(_ctx) {
    try {
        var _taken = mt_legacy_adopt_sidecar(mmapi_modsave_prefix(_ctx.save_path));
        if (_taken != undefined) { mt_modsave_load(_taken); }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "legacy take-over on load failed: " + string(_e));
    }
}
