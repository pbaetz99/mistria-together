// Per-slot data for state that must follow that exact vanilla save. The game
// records the generation in a private fact after we write its companion file.
function mp_slot_path(_save, _kind) {
    var _id = is_string(_save) ? mmapi_modsave_prefix(_save) : "";
    return !is_string(_id) || _id == "" ? "" : mmapi_mod_data_dir(MT_MOD) + "/saves/" + _id + "." + _kind;
}

function mp_slot_generations(_save, _kind) {
    var _base = mp_slot_path(_save, _kind);
    var _rows = [];
    if (_base == "") { return _rows; }
    var _paths = [_base + ".json", _base + ".1.json", _base + ".2.json"];
    for (var _i = 0; _i < array_length(_paths); _i++) {
        if (!file_exists(_paths[_i])) { continue; }
        var _d = try_read_json_file(_paths[_i], undefined, false);
        if (is_struct(_d) && _d[$ "v"] == 1 && is_string(_d[$ "id"])) { array_push(_rows, _d); }
    }
    return _rows;
}

function mp_slot_pick(_rows, _id) {
    if (!is_string(_id)) { return undefined; }
    for (var _i = 0; _i < array_length(_rows); _i++) {
        if (_rows[_i].id == _id) { return _rows[_i][$ "data"]; }
    }
    return undefined;
}

function mp_slot_write(_save, _kind, _fact, _data) {
    var _base = mp_slot_path(_save, _kind);
    if (_base == "") { return false; }
    var _main = _base + ".json", _old = _base + ".1.json", _older = _base + ".2.json", _tmp = _base + ".tmp";
    if (_data == undefined && !file_exists(_main) && !file_exists(_old)) { return true; }
    var _dir = mmapi_mod_data_dir(MT_MOD) + "/saves";
    if (!directory_exists(_dir)) { directory_create(_dir); }
    var _id = mp_random_hex(12);
    save_json_file(_tmp, { v: 1, id: _id, data: _data });
    var _w = try_read_json_file(_tmp, undefined, false);
    if (!is_struct(_w) || _w[$ "id"] != _id) { return false; }
    if (file_exists(_main)) {
        if (file_exists(_old)) {
            if (file_exists(_older)) { file_delete(_older); }
            file_rename(_old, _older);
        }
        file_rename(_main, _old);
    }
    file_rename(_tmp, _main);
    _w = try_read_json_file(_main, undefined, false);
    if (!is_struct(_w) || _w[$ "id"] != _id) { return false; }
    T2R.write(_fact, _id);
    return true;
}
