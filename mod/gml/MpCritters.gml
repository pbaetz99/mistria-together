// Bugs and fish shared (AP-11, plan mine-kaefer-fische.md section 1, variant A for fish). In the same room the host's animals count:
// - bugs: his list "bgl" { t, p: [[id, item, x, y, z, xscale]] } in his state, new when one moved (MP_NPC_PROBE_MS apart). The joiner swaps her
//   own bugs for copies that only follow his positions. A copy gone without us (caught, fled) asks the host "bcq"; he takes his away
//   once (answer "bca"). A bug she shakes out of grass, a stone or a stump goes to him as "bspq", he makes it and lists it.
// - fish: his list "fsl" { t, f: [[id, fish, x, y]], s: [[id, x, y, [fish...]]], d: [[id, fish, x, y]] } of shadows, schools and dive
//   spots as they were spawned. She makes the same ones. One gone on her side goes to him as "fgo".
// - fish swimming (PF-04): the fish draw their turns from each game's own random numbers (FishFsm.gml) and react to each one's bobber, so
//   a shared seed would drift apart at the first cast. Instead his list "fml" { t, p: [[id, x, y]] } of the swimming fish (FishState.Moving,
//   whole pixels, every 500 ms, new only when one moved); her swimming copies do not move themselves and ease to those places. A copy
//   on her bobber (bite, flee, chase) runs the game's own code (the game never returns such a fish to swimming). Without an "fml" they swim alone.
// A catch stays with the one who caught it; both catching the same one within a sync tick keep theirs (no taking back from the bag).
// Only with "crit1" in both states (caps); else each keeps her own animals as before. Not in the world digest (MpDigest.gml): bugs and
// fish are not saved, they are rolled anew on every room start, so a difference there is no divergence a world copy could heal.
#macro MT_CRIT_CAP "crit1"
#macro MT_CRIT_PLAYBACK_MS 140 // joiner: bug copies play the host's rows this far behind (lists come every 100 ms; AP-59, no 10 Hz pulses)
#macro MT_CRIT_FM_MS 500      // host: positions of the swimming fish go out this often, and only when one moved by a whole pixel (PF-04)
#macro MT_CRIT_FISH_PLAYBACK_MS 600 // joiner: fish copies swim the 500 ms between his rows, played this far behind
#macro MT_CRIT_FISH_MOVE_PX 0.05    // joiner: a fish copy that moved this far in a frame swims that way (its facing and sprite follow the motion)
#macro MT_CRIT_SPAWN_SEARCH 48 // joiner: how far around the host's place her copy may start (see mt_crit_spawn)
#macro MT_CRIT_REACH 128    // host: a bug she shook out appears at most this far from her
#macro MT_CRIT_BUGS_MAX 64  // host: no more bugs than this in a room by her asks
#macro MT_CRIT_ROWS_MAX 256 // joiner: takes at most this many rows of one of his lists

global.mt_crit   = undefined; // see mt_crit_st
global.mt_crit_n = 0;         // host: last id given to a bug or fish
global.mt_crit_hid = [];      // joiner: her own animals hidden until the host's first lists (mt_crit_hide_tick)

#macro obj_mt_crit_mark object("obj_mt_crit_mark")
// obj_mt_crit_mark.gml: one per followed room; gone means the room started again (a world copy restarts it without travel)

// Pure (tests/gml/critters.test.js) -------------------------------------------------------------------------------------------------

function mt_crit_caps_ok(_p) {
    return is_struct(_p) && is_array(_p[$ "caps"]) && array_contains(_p.caps, MT_CRIT_CAP);
}

// The partner _p is in our room (_loc, _di) and on the other side (_host: we are the host), and her build shares bugs and fish.
function mt_crit_shared(_p, _loc, _di, _host) {
    return mt_crit_caps_ok(_p) && (_p[$ "whost"] == true) != _host
        && _p[$ "location_id"] == _loc && (_p[$ "di"] ?? -1) == (_di ?? -1);
}

function mt_crit_num(_v) {
    return mt_is_number(_v) && abs(_v) < 1000000;
}

function mt_crit_id_ok(_v) {
    return mt_is_number(_v) && floor(_v) == _v && _v >= 1 && _v <= 2147483647;
}

function mt_crit_bug_row_ok(_r) {
    return is_array(_r) && array_length(_r) == 6 && mt_crit_id_ok(_r[0])
        && mt_is_number(_r[1]) && floor(_r[1]) == _r[1] && _r[1] >= 0 && _r[1] < 100000
        && mt_crit_num(_r[2]) && mt_crit_num(_r[3]) && mt_crit_num(_r[4]) && (_r[5] == 1 || _r[5] == -1);
}

// Host: one row of "bgl" for bug instance _o (obj_bug.gml turns it with image_xscale).
function mt_crit_bug_row(_id, _o) {
    return [_id, _o.item_id, round(_o.x * 4) / 4, round(_o.y * 4) / 4, round(_o.z * 4) / 4, (_o.image_xscale < 0) ? -1 : 1];
}

// "fml" row: [id, x, y].
function mt_crit_fm_row_ok(_r) {
    return is_array(_r) && array_length(_r) == 3 && mt_crit_id_ok(_r[0]) && mt_crit_num(_r[1]) && mt_crit_num(_r[2]);
}

// A fish that swims freely (not on a line, not fleeing or chasing a bobber).
function mt_crit_fish_swims(_o) {
    return _o[$ "fsm"] != undefined && _o.fsm.current_state_id() == FishState.Moving;
}

// A copy that stands still because the host's place for it is known (before his first "fml" it swims on its own: older host builds send none).
function mt_crit_fish_holds(_o) {
    return _o[$ "__mt_tx"] != undefined && mt_crit_fish_swims(_o);
}

// _kind "f" fish, "d" dive spot: [id, fish, x, y]; "s" school: [id, x, y, [fish, ...]]. Fish ids below _fmax.
function mt_crit_fish_row_ok(_r, _kind, _fmax) {
    if (!is_array(_r) || array_length(_r) != 4 || !mt_crit_id_ok(_r[0])) { return false; }
    if (_kind == "s") {
        if (!mt_crit_num(_r[1]) || !mt_crit_num(_r[2]) || !is_array(_r[3]) || array_length(_r[3]) < 1 || array_length(_r[3]) > 8) { return false; }
        for (var _i = 0; _i < array_length(_r[3]); _i++) {
            var _f = _r[3][_i];
            if (!mt_is_number(_f) || floor(_f) != _f || _f < 0 || _f >= _fmax) { return false; }
        }
        return true;
    }
    return (_kind == "f" || _kind == "d") && mt_is_number(_r[1]) && floor(_r[1]) == _r[1] && _r[1] >= 0 && _r[1] < _fmax
        && mt_crit_num(_r[2]) && mt_crit_num(_r[3]);
}

// The host's rows against the copies she has (_have: id -> anything) and the ones she saw go (_gone): which to make, keep and take
// away, and which "gone" marks his list no longer needs (he heard of it).
function mt_crit_plan(_have, _gone, _rows) {
    var _out = { add: [], keep: [], drop: [], clear: [] };
    var _seen = {};
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _k = string(_rows[_i][0]);
        if (_seen[$ _k] != undefined) { continue; }
        _seen[$ _k] = true;
        if (_have[$ _k] != undefined) { array_push(_out.keep, _rows[_i]); }
        else if (_gone[$ _k] == undefined) { array_push(_out.add, _rows[_i]); }
    }
    var _hk = struct_get_names(_have);
    for (var _i = 0; _i < array_length(_hk); _i++) { if (_seen[$ _hk[_i]] == undefined) { array_push(_out.drop, _hk[_i]); } }
    var _gk = struct_get_names(_gone);
    for (var _i = 0; _i < array_length(_gk); _i++) { if (_seen[$ _gk[_i]] == undefined) { array_push(_out.clear, _gk[_i]); } }
    return _out;
}

// Host: the first time an id is claimed. Ids are never given twice, so a second ask for one is the same catch.
function mt_crit_claim(_set, _id) {
    var _k = string(_id);
    if (_set[$ _k] != undefined) { return false; }
    _set[$ _k] = true;
    return true;
}

// Host: a request of hers (bcq, bspq, fgo) is from the partner, made in the room we both stand in.
function mt_crit_catch_ok(_ev, _pid, _peer, _loc, _di) {
    return is_struct(_ev) && is_struct(_peer) && _peer[$ "player_id"] == _pid
        && _ev[$ "loc"] == _loc && (_ev[$ "di"] ?? -1) == (_di ?? -1) && mt_crit_shared(_peer, _loc, _di, true);
}

// Host: her catch of bug _ev.id counts (he still has it, nobody took it before); else no (both keep their catch).
function mt_crit_catch_decide(_ev, _pid, _peer, _loc, _di, _claimed, _exists) {
    return mt_crit_catch_ok(_ev, _pid, _peer, _loc, _di) && mt_crit_id_ok(_ev[$ "id"]) && _exists && mt_crit_claim(_claimed, _ev.id);
}

// Game glue --------------------------------------------------------------------------------------------------------------------------

function mt_crit_st() {
    if (global.mt_crit == undefined) {
        // key: room of the copies; bugs/fish: id -> instance; bgone/fgone: ids gone here, not yet out of his list; bt/ft: list times
        // seen; bon/fon: her own were swapped; host: bout/fout last lists, at/fat when built, claimed ids
        global.mt_crit = { key: "", bugs: {}, fish: {}, bgone: {}, fgone: {}, bt: undefined, ft: undefined, bon: false, fon: false,
            bout: undefined, fout: undefined, at: undefined, fat: undefined, mout: undefined, mat: undefined, mt: undefined, claimed: {} };
    }
    return global.mt_crit;
}

function mt_crit_key() {
    return string(CURRENT_LOCATION_ID) + ":" + string(CURRENT_DYN_INDEX ?? -1);
}

function mt_crit_still() {} // a copy's own walk: it only follows the host's list

function mt_crit_bug_ok(_item) {
    try { return BUGS.get(_item) != undefined; } catch (_e) { return false; }
}

function mt_crit_find(_obj, _id) {
    for (var _i = 0; _i < instance_number(_obj); _i++) {
        var _o = instance_find(_obj, _i);
        if (_o[$ "__mt_cid"] == _id) { return _o; }
    }
    return undefined;
}

// Her own animals of one kind (not copies) go: the host's list stands for the room now.
function mt_crit_wipe(_obj) {
    var _drop = [];
    for (var _i = 0; _i < instance_number(_obj); _i++) {
        var _o = instance_find(_obj, _i);
        if (_o[$ "__mt_cid"] == undefined) { array_push(_drop, _o); }
    }
    for (var _i = 0; _i < array_length(_drop); _i++) { instance_destroy(_drop[_i]); }
}

function mt_crit_room_on(_host) {
    return !mp_local_only() && CURRENT_LOCATION_ID != LocationId.Dungeon // the mine is its own work package (AP mine)
        && mt_crit_shared(global.mp_partner, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _host);
}

// instance_exists(undefined) throws in the engine, and a state made by mt_crit_st has no mark until the first list has set it up.
function mt_crit_mark_alive(_c) {
    return _c[$ "mark"] != undefined && instance_exists(_c.mark);
}

// Joiner: copies become her own animals again (host left the room, partner gone, old build), bugs walk on their own.
function mt_crit_release() {
    if (global.mt_crit == undefined) { return; }
    var _c = global.mt_crit;
    if (mt_crit_mark_alive(_c)) { instance_destroy(_c.mark); }
    var _ids = struct_get_names(_c.bugs);
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _o = _c.bugs[$ _ids[_i]];
        if (instance_exists(_o)) { _o.move_bug = _o.__mt_mb; _o.__mt_cid = undefined; }
    }
    _ids = struct_get_names(_c.fish);
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _o = _c.fish[$ _ids[_i]];
        if (instance_exists(_o)) {
            if (_o[$ "__mt_tam"] != undefined) { _o.try_apply_movement = _o.__mt_tam; }
            if (_o[$ "__mt_us"] != undefined) { _o.update_sprite = _o.__mt_us; _o.update_facing_dir = _o.__mt_uf; }
            _o.__mt_cid = undefined;
        }
    }
    global.mt_crit = undefined;
}

// Host: the list in his state, the same struct until it changes. Scenes deactivate bugs and fish (obj_bug.gml cutscene_started,
// Fish.gml:375): the last list stays meanwhile.
function mt_crit_bug_out() {
    var _c = mt_crit_st();
    if (!mp_is_host() || !mt_crit_room_on(true)) { _c.bout = undefined; _c.at = undefined; return undefined; }
    var _now = current_time();
    if (MIST.is_running() || (_c.at != undefined && _now >= _c.at && _now - _c.at < MP_NPC_PROBE_MS)) { return _c.bout; }
    _c.at = _now;
    var _rows = [];
    for (var _i = 0; _i < instance_number(obj_bug); _i++) {
        var _o = instance_find(obj_bug, _i);
        if (_o.item_id == undefined) { continue; }
        if (_o[$ "__mt_cid"] == undefined) { _o.__mt_cid = ++global.mt_crit_n; }
        array_push(_rows, mt_crit_bug_row(_o.__mt_cid, _o));
    }
    if (_c.bout == undefined || json_stringify(_rows) != json_stringify(_c.bout.p)) { _c.bout = { t: _now, p: _rows }; }
    return _c.bout;
}

function mt_crit_tag(_o) {
    if (_o[$ "__mt_cid"] == undefined) { _o.__mt_cid = ++global.mt_crit_n; _o.__mt_x = round(_o.x); _o.__mt_y = round(_o.y); }
    return _o.__mt_cid;
}

// Host: fish, schools and dive spots where they were spawned (each side swims its own, variant A).
function mt_crit_fish_out() {
    var _c = mt_crit_st();
    if (!mp_is_host() || !mt_crit_room_on(true)) { _c.fout = undefined; _c.fat = undefined; return undefined; }
    var _now = current_time();
    if (MIST.is_running() || (_c.fat != undefined && _now >= _c.fat && _now - _c.fat < MP_NPC_PROBE_MS)) { return _c.fout; }
    _c.fat = _now;
    var _l = { f: [], s: [], d: [] };
    for (var _i = 0; _i < instance_number(obj_fishy); _i++) {
        var _o = instance_find(obj_fishy, _i);
        if (_o[$ "fish_loot"] == undefined) { continue; }
        array_push(_l.f, [mt_crit_tag(_o), _o.fish_loot.prototype.id, _o.__mt_x, _o.__mt_y]);
    }
    for (var _i = 0; _i < instance_number(obj_fish_school); _i++) {
        var _o = instance_find(obj_fish_school, _i);
        if (_o[$ "fish_in_school"] == undefined) { continue; }
        var _fs = [];
        for (var _k = 0; _k < _o.fish_in_school.count(); _k++) { array_push(_fs, _o.fish_in_school.get(_k).prototype.id); }
        array_push(_l.s, [mt_crit_tag(_o), _o.__mt_x, _o.__mt_y, _fs]);
    }
    for (var _i = 0; _i < instance_number(obj_divespot); _i++) {
        var _o = instance_find(obj_divespot, _i);
        if (_o[$ "dive_loot"] == undefined) { continue; }
        array_push(_l.d, [mt_crit_tag(_o), _o.dive_loot.fish_prototype.id, _o.__mt_x, _o.__mt_y]);
    }
    if (_c.fout == undefined || json_stringify(_l) != json_stringify({ f: _c.fout.f, s: _c.fout.s, d: _c.fout.d })) {
        _c.fout = { t: _now, f: _l.f, s: _l.s, d: _l.d };
    }
    return _c.fout;
}

// Host: the swimming fish of the room, where they are now (PF-04). The same struct until one moved by a whole pixel.
function mt_crit_fish_move_out() {
    var _c = mt_crit_st();
    if (!mp_is_host() || !mt_crit_room_on(true)) { _c.mout = undefined; _c.mat = undefined; return undefined; }
    var _now = current_time();
    if (MIST.is_running() || (_c.mat != undefined && _now >= _c.mat && _now - _c.mat < MT_CRIT_FM_MS)) { return _c.mout; }
    _c.mat = _now;
    var _rows = [];
    for (var _i = 0; _i < instance_number(obj_fishy); _i++) {
        var _o = instance_find(obj_fishy, _i);
        if (_o[$ "__mt_cid"] == undefined || !mt_crit_fish_swims(_o)) { continue; }
        array_push(_rows, [_o.__mt_cid, round(_o.x), round(_o.y)]);
    }
    if (_c.mout == undefined || json_stringify(_rows) != json_stringify(_c.mout.p)) { _c.mout = { t: _now, p: _rows }; }
    return _c.mout;
}

// Joiner: the copies' places from his list.
function mt_crit_fish_targets(_c, _rows) {
    for (var _i = 0; _i < min(array_length(_rows), MT_CRIT_ROWS_MAX); _i++) {
        var _r = _rows[_i];
        if (!mt_crit_fm_row_ok(_r)) { continue; }
        var _o = _c.fish[$ string(_r[0])];
        if (_o != undefined && instance_exists(_o)) { _o.__mt_tx = _r[1]; _o.__mt_ty = _r[2]; mt_crit_note(_o, _r[1], _r[2], undefined, undefined); }
    }
}

// A copy's own swim: it stands where it is; the frame tick eases it to the host's place. On a line it moves like the game says.
function mt_crit_fish_still() {
    if (mt_crit_fish_holds(self)) { return true; }
    return self.__mt_tam();
}

// A copy that holds (fish): its sprite and facing come from where the host's fish really went, not from its own random turns
// (FishFsm.gml Moving step: change_direction, update_sprite and update_facing_dir run on the copy's own counters).
function mt_crit_fish_sprite(_moving, _image_speed = 1) {
    if (!mt_crit_fish_holds(self)) { return self.__mt_us(_moving, _image_speed); }
    self.dir = self.__mt_dir;
    self.facing_dir = self.__mt_dir;
    return self.__mt_us(self.__mt_mv, _image_speed);
}

function mt_crit_fish_face() {
    if (!mt_crit_fish_holds(self)) { return self.__mt_uf(); }
}

// A row's place for copy _o as a sample of its playback line (mp_npc_sample_play), stamped on arrival like the livestock's list.
function mt_crit_note(_o, _x, _y, _z, _c) {
    if (!is_array(_o[$ "__mt_smp"])) { _o.__mt_smp = []; }
    mp_npc_sample_add(_o.__mt_smp, { t: current_time(), x: _x, y: _y, z: _z, c: _c });
}

// Joiner, on each partner state: follow the host's lists while we share a room with him.
function mt_crit_read(_p) {
    if (mp_is_host()) { return; }
    if (mt_role() != "join" || !mt_crit_room_on(false)) { if (global.mt_crit != undefined) { mt_crit_release(); } return; }
    if (MIST.is_running() || TAXI.is_traveling()) { return; }
    var _c = mt_crit_st();
    if (_c.key != mt_crit_key() || !mt_crit_mark_alive(_c)) {
        mt_crit_release();
        _c = mt_crit_st();
        _c.key = mt_crit_key();
        _c.mark = instance_create_depth(0, 0, 0, obj_mt_crit_mark);
    }
    var _b = _p[$ "bgl"];
    if (is_struct(_b) && is_array(_b[$ "p"]) && _b[$ "t"] != _c.bt) { _c.bt = _b[$ "t"]; mt_crit_bugs_apply(_c, _b.p); }
    var _f = _p[$ "fsl"];
    if (is_struct(_f) && _f[$ "t"] != _c.ft) { _c.ft = _f[$ "t"]; mt_crit_fish_apply(_c, _f); }
    var _m = _p[$ "fml"];
    if (is_struct(_m) && is_array(_m[$ "p"]) && _m[$ "t"] != _c.mt) { _c.mt = _m[$ "t"]; mt_crit_fish_targets(_c, _m.p); }
}

// A copy at the host's place. A flier over water or a ledge is fine for his bug (it moves there as a flier) but the game's setup refuses the
// place for a wave flier, so the copy starts at the nearest accepted cell around it and is put on the exact place after.
function mt_crit_spawn(_item, _x, _y) {
    var _o = spawn_bug_object(_x, _y, _item, false);
    for (var _r = 8; _o == undefined && _r <= MT_CRIT_SPAWN_SEARCH; _r += 8) {
        for (var _a = 0; _a < 360 && _o == undefined; _a += 45) { _o = spawn_bug_object(_x + lengthdir_x(_r, _a), _y + lengthdir_y(_r, _a), _item, false); }
    }
    if (_o != undefined && instance_exists(_o)) { _o.x = _x; _o.y = _y; return _o; }
    return undefined;
}

function mt_crit_bugs_apply(_c, _rows) {
    if (!_c.bon) { mt_crit_wipe(obj_bug); _c.bon = true; }
    var _ok = [];
    for (var _i = 0; _i < min(array_length(_rows), MT_CRIT_ROWS_MAX); _i++) { if (mt_crit_bug_row_ok(_rows[_i]) && mt_crit_bug_ok(_rows[_i][1])) { array_push(_ok, _rows[_i]); } }
    var _pl = mt_crit_plan(_c.bugs, _c.bgone, _ok);
    for (var _i = 0; _i < array_length(_pl.drop); _i++) {
        var _o = _c.bugs[$ _pl.drop[_i]];
        struct_remove(_c.bugs, _pl.drop[_i]); // first: its going is ours, not a catch
        if (instance_exists(_o)) { instance_destroy(_o); }
    }
    for (var _i = 0; _i < array_length(_pl.clear); _i++) { struct_remove(_c.bgone, _pl.clear[_i]); }
    for (var _i = 0; _i < array_length(_pl.add); _i++) {
        var _r = _pl.add[_i];
        var _o = mt_crit_spawn(_r[1], _r[2], _r[3]);
        if (_o == undefined || !instance_exists(_o)) { _c.bgone[$ string(_r[0])] = true; continue; } // her ground refused it: not again
        _o.__mt_cid = _r[0];
        _o.__mt_mb = _o.move_bug;
        _o.move_bug = mt_crit_still;
        _o.z = _r[4];
        _o.__mt_tx = _r[2]; _o.__mt_ty = _r[3]; _o.__mt_tz = _r[4]; _o.__mt_xs = _r[5];
        mt_crit_note(_o, _r[2], _r[3], _r[4], _r[5]);
        _c.bugs[$ string(_r[0])] = _o;
    }
    for (var _i = 0; _i < array_length(_pl.keep); _i++) {
        var _r = _pl.keep[_i];
        var _o = _c.bugs[$ string(_r[0])];
        if (instance_exists(_o)) { _o.__mt_tx = _r[2]; _o.__mt_ty = _r[3]; _o.__mt_tz = _r[4]; _o.__mt_xs = _r[5]; mt_crit_note(_o, _r[2], _r[3], _r[4], _r[5]); }
    }
}

function mt_crit_fish_make(_kind, _r) {
    if (_kind == "f") {
        var _o = instance_create_depth(_r[2], _r[3], 0, obj_fishy);
        _o.initialise(new Fish(_r[1]));
        return _o;
    }
    if (_kind == "s") {
        var _list = List();
        for (var _i = 0; _i < array_length(_r[3]); _i++) { _list.push(new Fish(_r[3][_i])); }
        var _o = instance_create_depth(_r[1], _r[2], 0, obj_fish_school);
        _o.initialise(_list);
        return _o;
    }
    var _o = instance_create_depth(_r[2], _r[3], 0, obj_divespot);
    if (instance_exists(_o)) { _o.initialise(new DiveSpot(_r[1])); } // a second dive spot on the same place destroys itself (obj_divespot.gml)
    return _o;
}

// A fish biting on the line or a school at the bobber (FishFsm.gml, FishSchoolFsm.gml): the other side's take waits for the catch.
function mt_crit_on_line(_o) {
    var _f = _o[$ "fsm"];
    if (_f == undefined) { return false; }
    var _st = _f.current_state_id();
    return (_o.object_index == obj_fishy && _st == FishState.Bite) || (_o.object_index == obj_fish_school && _st == FishSchoolState.BobberAttracted);
}

function mt_crit_fish_apply(_c, _l) {
    if (!_c.fon) { mt_crit_wipe(obj_fishy); mt_crit_wipe(obj_fish_school); mt_crit_wipe(obj_divespot); _c.fon = true; }
    var _rows = [];
    var _kind = {};
    var _kinds = ["f", "s", "d"];
    for (var _k = 0; _k < 3; _k++) {
        var _src = _l[$ _kinds[_k]];
        if (!is_array(_src)) { continue; }
        for (var _i = 0; _i < array_length(_src) && array_length(_rows) < MT_CRIT_ROWS_MAX; _i++) {
            if (mt_crit_fish_row_ok(_src[_i], _kinds[_k], FishId.LEN) && _kind[$ string(_src[_i][0])] == undefined) { array_push(_rows, _src[_i]); _kind[$ string(_src[_i][0])] = _kinds[_k]; }
        }
    }
    var _pl = mt_crit_plan(_c.fish, _c.fgone, _rows);
    for (var _i = 0; _i < array_length(_pl.drop); _i++) {
        var _o = _c.fish[$ _pl.drop[_i]];
        if (instance_exists(_o) && mt_crit_on_line(_o)) { continue; } // her catch ends it (caught or fled), not his list
        struct_remove(_c.fish, _pl.drop[_i]);
        if (instance_exists(_o)) { instance_destroy(_o); }
    }
    for (var _i = 0; _i < array_length(_pl.clear); _i++) { struct_remove(_c.fgone, _pl.clear[_i]); }
    for (var _i = 0; _i < array_length(_pl.add); _i++) {
        var _r = _pl.add[_i];
        var _k = string(_r[0]);
        var _at = (_kind[$ _k] == "s") ? 1 : 2;
        var _o = (GRID.try_node_index_for_room_position(_r[_at], _r[_at + 1]) == undefined) ? undefined : mt_crit_fish_make(_kind[$ _k], _r); // in her room

        if (_o == undefined || !instance_exists(_o)) { _c.fgone[$ _k] = true; continue; }
        _o.__mt_cid = _r[0];
        if (_kind[$ _k] == "f") {
            _o.__mt_tam = _o[$ "try_apply_movement"]; _o.try_apply_movement = method(_o, mt_crit_fish_still);
            _o.__mt_us = _o.update_sprite; _o.update_sprite = method(_o, mt_crit_fish_sprite);
            _o.__mt_uf = _o.update_facing_dir; _o.update_facing_dir = method(_o, mt_crit_fish_face);
            _o.__mt_dir = _o[$ "dir"] ?? 0; _o.__mt_mv = false;
        }
        _c.fish[$ _k] = _o;
    }
}

// Joiner, every frame (MpBoot.gml): bug copies onto the host's positions; a copy gone without us is a catch (or it fled) and goes to
// the host; a bug she shook out goes to him to make. On the way to another room the copies go back to her (the room's end destroys them).
function mt_crit_frame() {
    mt_crit_hide_tick();
    if (mp_is_host()) { return; }
    var _c = global.mt_crit;
    if (_c == undefined) { return; }
    if (TAXI.is_traveling() || _c.key != mt_crit_key() || !mt_crit_mark_alive(_c)) { mt_crit_release(); return; }
    if ((!_c.bon && !_c.fon) || MIST.is_running()) { return; }
    var _bl = [];
    var _fl = [];
    var _ids = struct_get_names(_c.bugs);
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _o = _c.bugs[$ _ids[_i]];
        if (!instance_exists(_o)) { array_push(_bl, _ids[_i]); continue; }
        _o.image_xscale = _o.__mt_xs;
        if (non_cutscene_pause()) { _o.mt_gl = true; continue; } // a menu of hers: it stands with its wings, and goes over the gap after it
        if (is_array(_o[$ "__mt_smp"])) { // the host's rows played between, a little late (the rows only set the ends)
            var _pl = mp_npc_sample_play(_o.__mt_smp, current_time() - MT_CRIT_PLAYBACK_MS);
            var _to = mp_still_glide(_o, _o.x, _o.y, _pl.x, _pl.y);
            _o.x = _to[0]; _o.y = _to[1]; _o.z = _pl.z; _o.image_xscale = _pl.c;
        }
    }
    var _fids = struct_get_names(_c.fish);
    for (var _i = 0; _i < array_length(_fids); _i++) {
        var _o = _c.fish[$ _fids[_i]];
        if (!instance_exists(_o)) { array_push(_fl, _fids[_i]); continue; }
        if (non_cutscene_pause()) { _o.mt_gl = true; continue; }
        if (mt_crit_fish_holds(_o) && is_array(_o[$ "__mt_smp"])) {
            var _pl = mp_npc_sample_play(_o.__mt_smp, current_time() - MT_CRIT_FISH_PLAYBACK_MS, MT_CRIT_FM_MS);
            var _to = mp_still_glide(_o, _o.x, _o.y, _pl.x, _pl.y);
            var _dx = _to[0] - _o.x;
            var _dy = _to[1] - _o.y;
            _o.__mt_mv = (_dx * _dx + _dy * _dy) >= MT_CRIT_FISH_MOVE_PX * MT_CRIT_FISH_MOVE_PX;
            if (_o.__mt_mv) { _o.__mt_dir = point_direction(0, 0, _dx, _dy); } // it swims where it goes; standing keeps its facing
            _o.x = _to[0]; _o.y = _to[1];
        }
    }
    for (var _i = 0; _i < array_length(_bl); _i++) {
        struct_remove(_c.bugs, _bl[_i]);
        _c.bgone[$ _bl[_i]] = true;
        mp_emit_event({ k: "bcq", id: real(_bl[_i]) });
    }
    for (var _i = 0; _i < array_length(_fl); _i++) {
        struct_remove(_c.fish, _fl[_i]);
        _c.fgone[$ _fl[_i]] = true;
        mp_emit_event({ k: "fgo", id: real(_fl[_i]) });
    }
    if (!_c.bon) { return; }
    var _new = [];
    for (var _i = 0; _i < instance_number(obj_bug); _i++) {
        var _o = instance_find(obj_bug, _i);
        if (_o[$ "__mt_cid"] == undefined) { array_push(_new, _o); }
    }
    for (var _i = 0; _i < array_length(_new); _i++) {
        var _o = _new[_i];
        if (_o.item_id != undefined) { mp_emit_event({ k: "bspq", item: _o.item_id, x: round(_o.x), y: round(_o.y) }); }
        instance_destroy(_o);
    }
}

// Joiner: in the host's room her own animals stay hidden until his first lists swap them (mt_crit_wipe); they show again if he
// leaves before. Hidden like the game hides bugs in scenes (obj_bug.gml cutscene_started), but with visible: its alpha comes back.
function mt_crit_hide(_obj) {
    for (var _i = 0; _i < instance_number(_obj); _i++) {
        var _o = instance_find(_obj, _i);
        if (_o[$ "__mt_cid"] != undefined) { continue; }
        if (_o[$ "light"] != undefined) { _o.light.show = false; } // a scene's end shows them again (cutscene_ended): every tick
        if (_o[$ "shadow_caster"] != undefined) { _o.shadow_caster.alpha = 0; }
        if (_o.visible) { _o.visible = false; array_push(global.mt_crit_hid, _o); }
    }
}

function mt_crit_show(_o) {
    _o.visible = true;
    if (_o[$ "light"] != undefined) { _o.light.show = true; }
    if (_o[$ "shadow_caster"] != undefined) { _o.shadow_caster.alpha = 1; }
}

function mt_crit_hide_tick() {
    if (mt_role() != "join" || TAXI.is_traveling() || !mt_crit_room_on(false)) {
        for (var _i = 0; _i < array_length(global.mt_crit_hid); _i++) { if (instance_exists(global.mt_crit_hid[_i])) { mt_crit_show(global.mt_crit_hid[_i]); } }
        global.mt_crit_hid = [];
        return;
    }
    if (MIST.is_running()) { return; }
    var _c = global.mt_crit;
    if (_c == undefined || !_c.bon) { mt_crit_hide(obj_bug); }
    if (_c == undefined || !_c.fon) { mt_crit_hide(obj_fishy); mt_crit_hide(obj_fish_school); mt_crit_hide(obj_divespot); }
}

// Events bcq, bca, bspq, fgo (MpMutations.gml mp_apply_one_event). Returns true when the event was one of them.
function mt_crit_on_event(_ev, _pid) {
    var _k = _ev.k;
    if (_k != "bcq" && _k != "bca" && _k != "bspq" && _k != "fgo") { return false; }
    // bca, his answer: a no needs nothing (both keep their catch); her "gone" mark ends when his list leaves the bug out (mt_crit_plan)
    if (_k == "bca" || !mp_is_host()) { return true; }
    var _peer = global.mp_partner;
    if (_k == "bcq") {
        var _o = mt_crit_id_ok(_ev[$ "id"]) ? mt_crit_find(obj_bug, _ev.id) : undefined;
        var _ok = mt_crit_catch_decide(_ev, _pid, _peer, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, mt_crit_st().claimed, _o != undefined);
        if (_ok) { instance_destroy(_o); }
        mp_emit_event({ k: "bca", to: _pid, id: _ev[$ "id"], ok: _ok });
        return true;
    }
    if (!mt_crit_catch_ok(_ev, _pid, _peer, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX)) { return true; }
    if (_k == "fgo") {
        if (!mt_crit_id_ok(_ev[$ "id"])) { return true; }
        var _o = mt_crit_find(obj_fishy, _ev.id) ?? mt_crit_find(obj_fish_school, _ev.id) ?? mt_crit_find(obj_divespot, _ev.id);
        if (_o != undefined && !mt_crit_on_line(_o)) { instance_destroy(_o); } // on his line: his catch ends it
        return true;
    }
    // bspq: a bug she shook out, near her, of a kind the game knows
    if (!mt_crit_bug_row_ok([1, _ev[$ "item"], _ev[$ "x"], _ev[$ "y"], 0, 1]) || !mt_crit_bug_ok(_ev.item)
        || point_distance(_ev.x, _ev.y, _peer.x, _peer.y) > MT_CRIT_REACH || instance_number(obj_bug) >= MT_CRIT_BUGS_MAX) { return true; }
    spawn_bug_object(_ev.x, _ev.y, _ev.item, false);
    return true;
}
