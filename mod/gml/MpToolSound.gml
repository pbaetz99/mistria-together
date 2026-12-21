// Tool sounds are transient. A short list in player state tolerates a dropped
// write without filling the reliable queue used for inventory and farm changes.
// AP-21: her own sounds (swim, damage, spells), her animation effects ("f") and falling trees ("t", MpPuppet.gml) ride it too.
#macro MP_TOOL_SOUND_AGE 650
#macro MP_TOOL_SOUND_MAX 24
#macro MT_PF_FX_LIFE_MAX 600 // frames: longest life an effect copy of hers may be given (the bobber's bite mark lives 72)

function mp_tool_sound_name(_name) {
    if !is_string(_name) || string_length(_name) > 96 { return false; }
    return string_pos("SoundEffects/Tools/", _name) == 1
        || string_pos("SoundEffects/Objects/TreeDestroyed", _name) == 1
        || string_pos("SoundEffects/Objects/WoodDestroyed", _name) == 1
        || string_pos("SoundEffects/Objects/TreeLeafRustle", _name) == 1 // a shaken tree (AP-59)
        || string_pos("SoundEffects/Entrances/Whirlpool", _name) == 1
        || (string_pos("SoundEffects/Ari/", _name) == 1 && string_pos("SoundEffects/Ari/Footsteps", _name) != 1
            && string_pos("SoundEffects/Ari/LowHealthWarning", _name) != 1); // her steps and her warning stay hers
}

// In the mine only on a floor we share with her (MpMine.gml mt_mine_ghost_ok: same run, floor and room, the partner's own packet): her
// sounds, effects and chips played there silently before (AP-59). The entry's room check cannot tell floors apart, this one does.
function mp_tool_sound_room() {
    if !instance_exists(obj_ari) || mp_local_only() || mp_scene_id() != "" { return false; }
    if CURRENT_LOCATION_ID != LocationId.Dungeon { return true; }
    try { return global.mp_partner != undefined && mt_mine_ghost_ok(global.mp_partner); } catch (_e) { return false; }
}

// A spot FMOD takes: a finite number, or none (TangoDoppel passes none). NaN or infinity (a monster knocked from the very spot of its source)
// made Set3DAttributes fail and the game stop (lab 13, 16.12.2026); such a sound plays at her own place instead.
function mp_tool_sound_spot_ok(_v) {
    return _v == undefined || (is_real(_v) && abs(_v) < 1000000);
}

function mp_tool_sound_hook(_name, _x, _y, _pitch = 1.0) {
    if !mp_tool_sound_spot_ok(_x) || !mp_tool_sound_spot_ok(_y) {
        mp_prog_err("snd_spot", "bad spot for " + string(_name) + ": " + string(_x) + "," + string(_y)); // cause unproven: leave a trace
        _x = instance_exists(obj_ari) ? obj_ari.x : 0;
        _y = instance_exists(obj_ari) ? obj_ari.y : 0;
    }
    var _result = self.__mt_tool_play(_name, _x, _y, _pitch);
    try {
        if mt_role() == "off" || global.mp_partner == undefined || !mp_tool_sound_name(_name) || !mp_tool_sound_room() { return _result; }
        var _queue = __mt_runtime()[$ "tool_sounds"] ?? [];
        var _last = array_length(_queue) > 0 ? _queue[array_length(_queue) - 1] : undefined;
        if _last != undefined && current_time() - _last.at < 33 && _last[$ "n"] == _name && _last.loc == CURRENT_LOCATION_ID && _last.di == (CURRENT_DYN_INDEX ?? -1) { return _result; }
        // No spot, or the map corner: TangoDoppel (hoe, shovel) gives play_good no spot and Vec2 makes it 0,0, which the partner would drop as too far away.
        var _spot = (is_real(_x) && is_real(_y) && (_x != 0 || _y != 0));
        mp_tool_sound_push({ n: _name, x: _spot ? _x : obj_ari.x, y: _spot ? _y : obj_ari.y });
    } catch (_e) { mp_prog_err("tool_sfx_send", _e); }
    return _result;
}

// One entry onto the transient list: its number, time and room.
function mp_tool_sound_push(_e) {
    var _rt = __mt_runtime();
    var _queue = _rt[$ "tool_sounds"] ?? [];
    _rt.tool_sound_seq = (_rt[$ "tool_sound_seq"] ?? 0) + 1;
    _e.s = _rt.tool_sound_seq;
    _e.q = max(0, global.mp_seq - 1); // her path index now (4-5 bytes, while an entry lives): the partner plays it when her figure gets there (mp_tool_sound_release)
    _e.at = current_time();
    _e.loc = CURRENT_LOCATION_ID;
    _e.di = CURRENT_DYN_INDEX ?? -1;
    array_push(_queue, _e);
    if array_length(_queue) > MP_TOOL_SOUND_MAX { array_delete(_queue, 0, 1); }
    _rt.tool_sounds = _queue;
}

// Her animation effect: a sprite id, a spot, depth and scale in range (another build's id fails in the try of the caller).
function mt_pf_fx_ok(_e) {
    return is_real(_e[$ "f"]) && is_real(_e[$ "x"]) && is_real(_e[$ "y"]) && is_real(_e[$ "d"]) && is_real(_e[$ "ay"])
        && is_real(_e[$ "xs"]) && is_real(_e[$ "ys"]) && is_real(_e[$ "an"]) && abs(_e.xs) <= 4 && abs(_e.ys) <= 4
        && (_e[$ "lf"] == undefined || is_real(_e.lf));
}

// The effect's own timer (lifetime_frames: the bobber's bite mark ends by it, not with its animation): a copy has no owner to end it, so it carries the timer.
function mt_pf_fx_life(_e) {
    var _lf = _e[$ "lf"];
    return (_lf == undefined || _lf <= 0) ? undefined : clamp(_lf, 1, MT_PF_FX_LIFE_MAX);
}

// Her falling tree: [sprite, node object id, variant, stage 2-4, direction -1/1] (obj_falling_tree.gml).
function mt_pf_tree_ok(_e) {
    var _t = _e[$ "t"];
    if !is_array(_t) || array_length(_t) != 5 || !is_real(_e[$ "x"]) || !is_real(_e[$ "y"]) || !is_real(_e[$ "d"]) { return false; }
    for (var _i = 0; _i < 5; _i++) { if !is_real(_t[_i]) { return false; } }
    if _t[3] < 2 || _t[3] > 4 || abs(_t[4]) != 1 || _t[2] < 0 || _t[2] > 1 || floor(_t[1]) != _t[1] || _t[1] < 0 || _t[1] >= array_length(NODE_PROTOTYPES) { return false; }
    return is_struct(NODE_PROTOTYPES[_t[1]]) && NODE_PROTOTYPES[_t[1]][$ "destruct_sprites"] != undefined; // a tree: create_tree_debris_raw reads it
}

// Her axe's wood chips (GM-W04): how many (1-8) of one sprite fly from one spot; a copy is drawn, drops nothing.
function mt_pf_deb_ok(_e) {
    return is_real(_e[$ "db"]) && is_real(_e[$ "n"]) && floor(_e.n) == _e.n && _e.n >= 1 && _e.n <= 8
        && is_real(_e[$ "x"]) && is_real(_e[$ "y"]) && is_real(_e[$ "d"]);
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
    while (_expired < array_length(_queue) && _now - _queue[_expired].at > MP_TOOL_SOUND_AGE) { _expired++; }
    if _expired > 0 { array_delete(_queue, 0, _expired); _rt.tool_sounds = _queue; }
    return array_length(_queue) > 0 ? _queue : undefined;
}

// Held entries wait for her figure: it plays her path MP_TARGET_LAG samples late (obj_mp_ghost.gml), so a sound, effect, chip or tree that
// arrives with the packet would come before her swing. An entry plays when the figure's playback index reaches its "q"; with no ghost,
// no path yet or no "q" (an older partner) at once, and after MT_PF_HOLD_MS whatever happens (she stopped, the packets stopped).
#macro MT_PF_HOLD_MAX 48
#macro MT_PF_HOLD_MS 1500
#macro MT_PF_HOLD_STALE_MS 4000 // an entry this old (no figure stepped for a while: it was gone) is dropped, not played late

function mt_pf_hold_wanted(_q, _play) {
    return is_real(_q) && is_real(_play) && _play >= 0 && _q > _play;
}

// The held list { due, keep } at playback index _play and time _now (arrival time "rt" of each entry), order kept.
function mt_pf_hold_split(_h, _play, _now) {
    var _due = [], _keep = [];
    for (var _i = 0; _i < array_length(_h); _i++) {
        var _e = _h[_i];
        if _now - _e.rt >= MT_PF_HOLD_STALE_MS { continue; }
        if (_now - _e.rt >= MT_PF_HOLD_MS || !mt_pf_hold_wanted(_e.q, _play)) { array_push(_due, _e); } else { array_push(_keep, _e); }
    }
    return { due: _due, keep: _keep };
}

// One entry now, or held for her figure when it is ahead of it (_g: her figure, undefined: none).
function mp_tool_sound_defer(_e, _g) {
    if _g != undefined && mt_pf_hold_wanted(_e[$ "q"], _g.mp_play) {
        var _rt = __mt_runtime();
        var _h = _rt[$ "tool_hold"] ?? [];
        _e.rt = current_time();
        array_push(_h, _e);
        if array_length(_h) > MT_PF_HOLD_MAX { array_delete(_h, 0, 1); }
        _rt.tool_hold = _h;
        return;
    }
    mp_tool_sound_play_one(_e);
}

// Her figure's step (obj_mp_ghost.gml): the held entries it has reached.
function mp_tool_sound_release(_g) {
    var _rt = __mt_runtime();
    var _h = _rt[$ "tool_hold"];
    if _h == undefined || array_length(_h) == 0 { return; }
    var _sp = mt_pf_hold_split(_h, _g.mp_play, current_time());
    if array_length(_sp.due) == 0 && array_length(_sp.keep) == array_length(_h) { return; }
    _rt.tool_hold = _sp.keep;
    for (var _i = 0; _i < array_length(_sp.due); _i++) { mp_tool_sound_play_one(_sp.due[_i]); }
}

// One entry of hers: her rain ("rn", from the event core), an effect, chips, a tree or a sound. Room and floor are checked here, at the
// moment it plays (a held one may have outlived her room).
function mp_tool_sound_play_one(_e) {
    if !mp_tool_sound_room() || _e[$ "loc"] != CURRENT_LOCATION_ID || _e[$ "di"] != (CURRENT_DYN_INDEX ?? -1) { return; }
    if (_e[$ "rn"] != undefined) { if (CURRENT_LOCATION_ID != LocationId.Dungeon) { mt_pf_rain_here(); } return; } // no storm in the mine (AP-18)
    if (_e[$ "f"] != undefined) { if (mt_pf_fx_ok(_e)) { try { mt_pf_fx_make(_e); } catch (_x) { mp_prog_err("pf_fx", _x); } } return; }
    if (_e[$ "db"] != undefined) { if (mt_pf_deb_ok(_e)) { try { mt_pf_deb_make(_e); } catch (_x) { mp_prog_err("pf_deb", _x); } } return; }
    if (_e[$ "t"] != undefined) { if (mt_pf_tree_ok(_e)) { try { mt_pf_tree_make(_e); } catch (_x) { mp_prog_err("pf_tree", _x); } } return; }
    if (TANGO == undefined || !is_real(_e[$ "x"]) || !is_real(_e[$ "y"]) || !(point_distance(_e.x, _e.y, obj_ari.x, obj_ari.y) <= 384)
        || !mp_tool_sound_name(_e[$ "n"]) || !TANGO.name_exists(_e.n)) { return; }
    var _idx = tango_play(_e.n, _e.x, _e.y, 1.0);
    if (global[$ "mp_lab_snd_log"] != undefined) { mp_lab_snd_replayed(_e.n, _idx); } // lab spy only: its play guard sits in TANGO.play, above tango_play
    if (string_pos("SoundEffects/Objects/TreeLeafRustle", _e.n) == 1) { try { mt_wv_rustle(_e.x, _e.y); } catch (_x) { mp_prog_err("wv_rustle", _x); } }
}

function mp_tool_sound_read(_peer) {
    var _rt = __mt_runtime();
    if !is_struct(_peer) { _rt.tool_sound_peer = undefined; _rt.tool_hold = []; return; }
    var _key = string(_peer[$ "player_id"]) + "|" + string(_peer[$ "evsess"]);
    var _first = _rt[$ "tool_sound_peer"] != _key;
    if _first { _rt.tool_sound_peer = _key; _rt.tool_sound_seen = 0; _rt.tool_hold = []; }
    var _queue = _peer[$ "snd"];
    if !is_array(_queue) || array_length(_queue) > MP_TOOL_SOUND_MAX { return; }
    var _hear = !_first && mp_tool_sound_room() && TANGO != undefined;
    var _g = _hear ? mp_find_ghost(string(_peer[$ "player_id"])) : undefined;
    for (var _i = 0; _i < array_length(_queue); _i++) {
        var _e = _queue[_i];
        if !is_struct(_e) || !is_real(_e[$ "s"]) || _e.s <= _rt.tool_sound_seen { continue; }
        _rt.tool_sound_seen = _e.s;
        if (!_hear || _e[$ "loc"] != CURRENT_LOCATION_ID || _e[$ "di"] != (CURRENT_DYN_INDEX ?? -1)) { continue; }
        mp_tool_sound_defer(_e, _g);
    }
}
