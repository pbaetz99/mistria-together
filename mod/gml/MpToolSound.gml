// Tool sounds are transient. A short list in player state tolerates a dropped
// write without filling the reliable queue used for inventory and farm changes.
#macro MP_TOOL_SOUND_AGE 650
#macro MP_TOOL_SOUND_MAX 12

function mp_tool_sound_name(_name) {
    if !is_string(_name) || string_length(_name) > 96 { return false; }
    return string_pos("SoundEffects/Tools/", _name) == 1
        || string_pos("SoundEffects/Objects/TreeDestroyed", _name) == 1
        || string_pos("SoundEffects/Objects/WoodDestroyed", _name) == 1;
}

function mp_tool_sound_room() {
    return instance_exists(obj_ari) && CURRENT_LOCATION_ID != LocationId.Dungeon
        && !mp_local_only() && mp_scene_id() == "";
}

function mp_tool_sound_hook(_name, _x, _y, _pitch = 1.0) {
    var _result = self.__mt_tool_play(_name, _x, _y, _pitch);
    try {
        if mt_role() == "off" || global.mp_partner == undefined || !mp_tool_sound_name(_name) || !mp_tool_sound_room() { return _result; }
        var _rt = __mt_runtime();
        var _di = CURRENT_DYN_INDEX ?? -1;
        var _queue = _rt[$ "tool_sounds"] ?? [];
        var _now = current_time();
        var _last = array_length(_queue) > 0 ? _queue[array_length(_queue) - 1] : undefined;
        if _last != undefined && _now - _last.at < 33 && _last.n == _name && _last.loc == CURRENT_LOCATION_ID && _last.di == _di { return _result; }
        _rt.tool_sound_seq = (_rt[$ "tool_sound_seq"] ?? 0) + 1;
        array_push(_queue, { s: _rt.tool_sound_seq, n: _name, at: _now, loc: CURRENT_LOCATION_ID,
            di: _di, x: is_real(_x) ? _x : obj_ari.x, y: is_real(_y) ? _y : obj_ari.y });
        if array_length(_queue) > MP_TOOL_SOUND_MAX { array_delete(_queue, 0, 1); }
        _rt.tool_sounds = _queue;
    } catch (_e) { mp_prog_err("tool_sfx_send", _e); }
    return _result;
}

function mp_tool_sound_install() {
    if TANGO == undefined || TANGO[$ "__mt_tool_play"] != undefined { return; }
    TANGO.__mt_tool_play = TANGO.play;
    TANGO.play = method(TANGO, mp_tool_sound_hook);
}

function mp_tool_sound_batch() {
    var _rt = __mt_runtime();
    var _queue = _rt[$ "tool_sounds"] ?? [];
    var _now = current_time(), _expired = 0;
    while _expired < array_length(_queue) && _now - _queue[_expired].at > MP_TOOL_SOUND_AGE { _expired++; }
    if _expired > 0 { array_delete(_queue, 0, _expired); _rt.tool_sounds = _queue; }
    return array_length(_queue) > 0 ? _queue : undefined;
}

function mp_tool_sound_read(_peer) {
    var _rt = __mt_runtime();
    if !is_struct(_peer) { _rt.tool_sound_peer = undefined; return; }
    var _key = string(_peer[$ "player_id"]) + "|" + string(_peer[$ "evsess"]);
    var _first = _rt[$ "tool_sound_peer"] != _key;
    if _first { _rt.tool_sound_peer = _key; _rt.tool_sound_seen = 0; }
    var _queue = _peer[$ "snd"];
    if !is_array(_queue) || array_length(_queue) > MP_TOOL_SOUND_MAX { return; }
    var _hear = !_first && mp_tool_sound_room() && TANGO != undefined;
    for (var _i = 0; _i < array_length(_queue); _i++) {
        var _e = _queue[_i];
        if !is_struct(_e) || !is_real(_e[$ "s"]) || _e.s <= _rt.tool_sound_seen { continue; }
        _rt.tool_sound_seen = _e.s;
        if (!_hear || _e[$ "loc"] != CURRENT_LOCATION_ID || _e[$ "di"] != (CURRENT_DYN_INDEX ?? -1)
            || !is_real(_e[$ "x"]) || !is_real(_e[$ "y"]) || point_distance(_e.x, _e.y, obj_ari.x, obj_ari.y) > 384
            || !mp_tool_sound_name(_e[$ "n"]) || !TANGO.name_exists(_e.n)) { continue; }
        tango_play(_e.n, _e.x, _e.y, 1.0);
    }
}
