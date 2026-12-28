// Monsters of the shared mine floor (AP-14, plan mine-kaefer-fische.md section 2 "Monster"; MpMine.gml for the floor itself).
// Monsters aim at obj_ari, the local figure, so a host-only simulation would never attack the joiner: each monster has an owner who runs
// it. The host numbers them per floor and owns them first; one standing clearly closer to her (MT_MON_HYST_PX, at most every
// MT_MON_HYST_MS) goes to her and back the same way, each hand-over with a new epoch.
// - "mop" in the state: { t, p: [[mid, monster, x, y, z, state, dir, hp, alpha, ep, flash]], o: [[mid, ep]] } with the rows of the monsters
//   this side owns; the host's "o" lists the ones he gave her, hers says that list back (the hand-overs she knows
//   of). The other side keeps a copy that only follows the rows (its state machine stopped, its damage receiver invulnerable).
// - A hit on a copy goes to the owner as "mhit" (once per swing) with where it came from; the owner deals it through the game
//   (mmapi_deal_damage, knockback away from that spot, MpMineShot.gml mt_shot_anchor). The copy flashes at once, and with the owner's row.
// - The owner's monster dies the game's way and says "mdie"; the other side lets its copy die the game's way too (her own loot, essence
//   and XP, E2) but with skip_destroy_logic, so the kill (quests) and the ladder points count once; the host counts hers.
// - The joiner's build of a shared floor makes no monsters (monster.spawn cancelled): his list makes her copies. Ones made later on her
//   side (the saplings of a sap she owns) stay hers alone, unlisted.
// - Mimics (AP-18) do not change hands by distance: the one who wakes or feeds a copy takes it ("mtake", the host answers with his "o"),
//   so the roll and the item she fed stay on her side. Shots and hits on the partner: MpMineShot.gml.
#macro MT_MON_HYST_PX 32     // she is this much closer than the owner before a monster changes hands
#macro MT_MON_HYST_MS 3000   // and not sooner than this after its last change
#macro MT_MON_ROWS_MAX 64    // rows taken from one list
#macro MT_MON_GONE_MS 1000   // a copy missing from the owner's rows this long goes (no death of it came)
#macro MT_MON_DMG_MAX 100000
#macro MT_MON_PLAYBACK_MS 140 // a copy plays the owner's rows this far behind (rows come every 100 ms; AP-59). Hits stay fair: see mt_mon_frame

global.mt_mon = undefined;      // see mt_mon_st
global.mt_mon_build = false;    // true while the game builds a mine floor (MpMine.gml mt_mine_on_build_begin)

// Pure (tests/gml/minemon.test.js) --------------------------------------------------------------------------------------------------

function mt_mon_num(_v) {
    return mt_is_number(_v) && abs(_v) < 1000000;
}

function mt_mon_id_ok(_v) {
    return mt_is_number(_v) && floor(_v) == _v && _v >= 1 && _v <= 2147483647;
}

function mt_mon_row_ok(_r, _mon_len) {
    return is_array(_r) && array_length(_r) == 11 && mt_mon_id_ok(_r[0])
        && mt_is_number(_r[1]) && floor(_r[1]) == _r[1] && _r[1] >= 0 && _r[1] < _mon_len
        && mt_mon_num(_r[2]) && mt_mon_num(_r[3]) && mt_mon_num(_r[4])
        && mt_is_number(_r[5]) && floor(_r[5]) == _r[5] && _r[5] >= 0 && _r[5] < 1000
        && mt_mon_num(_r[6]) && mt_is_number(_r[7]) && _r[7] >= 0 && _r[7] < 1000000
        && mt_is_number(_r[8]) && _r[8] >= 0 && _r[8] <= 1
        && mt_is_number(_r[9]) && floor(_r[9]) == _r[9] && _r[9] >= 0 && _r[9] <= 2147483647
        && (_r[10] == 0 || _r[10] == 1);
}

// Host: owner "h" or "j" of a monster _dh from him and _dj from her, _since ms after its last change.
function mt_mon_owner_next(_cur, _dh, _dj, _since) {
    if (!mt_is_number(_dj) || _dj != _dj) { return "h"; } // no position of hers: his
    if (_since < MT_MON_HYST_MS) { return _cur; }
    if (_cur == "h" && _dj + MT_MON_HYST_PX <= _dh) { return "j"; }
    if (_cur == "j" && _dh + MT_MON_HYST_PX <= _dj) { return "h"; }
    return _cur;
}

// Host: the next owner of a monster (mt_mon_owner_next); a mimic stays with the one who touched it (mt_mon_take), all are his while
// her state has no list (_mop false: she left the floor or has no list yet).
function mt_mon_next(_cur, _mimic, _mop, _dh, _dj, _since) {
    if (!_mop) { return "h"; }
    return _mimic ? _cur : mt_mon_owner_next(_cur, _dh, _dj, _since);
}

// Host: her take of a mimic (mtake) is given while it is his and asleep (_idle); woken by him the same moment, it stays his.
function mt_mon_take_ok(_w, _idle) {
    return is_struct(_w) && _w.o == "h" && _idle;
}

// Joiner: her take at _t waits this long for the host's "o" before his rows count again.
function mt_mon_take_wait(_t, _now) {
    return _t != undefined && _now - _t <= 2 * MT_MON_GONE_MS;
}

// Host: every monster she had comes back to him with a new epoch (her late rows of the old one move nothing). Returns how many.
function mt_mon_release_own(_own, _now) {
    var _n = 0;
    var _ks = struct_get_names(_own);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _w = _own[$ _ks[_i]];
        if (_w.o == "j") { _w.o = "h"; _w.ep++; _w.t = _now; _n++; }
    }
    return _n;
}

// Knockback of tarball _tb (Tarball.gml set_knockback) from (_ax, _ay): [force min, force max, radius, x, y], or undefined.
function mt_mon_kb(_tb, _ax, _ay) {
    if (_tb[$ "knockback"] != true) { return undefined; }
    return [_tb.knockback_force.x, _tb.knockback_force.y, _tb.knockback_radius, _ax, _ay];
}

function mt_mon_kb_ok(_kb) {
    return is_array(_kb) && array_length(_kb) == 5 && mt_mon_num(_kb[0]) && mt_mon_num(_kb[1]) && mt_mon_num(_kb[2]) && _kb[2] > 0
        && mt_mon_num(_kb[3]) && mt_mon_num(_kb[4]);
}

// The host's "o": mid -> epoch of the monsters he gave her.
function mt_mon_owned_map(_o) {
    var _out = {};
    if (!is_array(_o)) { return _out; }
    for (var _i = 0; _i < min(array_length(_o), MT_MON_ROWS_MAX); _i++) {
        var _e = _o[_i];
        if (is_array(_e) && array_length(_e) == 2 && mt_mon_id_ok(_e[0]) && mt_is_number(_e[1]) && floor(_e[1]) == _e[1] && _e[1] >= 0) {
            _out[$ string(_e[0])] = _e[1];
        }
    }
    return _out;
}

// Host: her row moves his copy only while the monster is hers by his last hand-over (_w: his record of it).
function mt_mon_row_accept(_w, _r) {
    return is_struct(_w) && _w.o == "j" && _r[9] == _w.ep;
}

function mt_mon_hit_ok(_ev) {
    return mt_mon_id_ok(_ev[$ "mid"]) && mt_is_number(_ev[$ "dmg"]) && _ev.dmg > 0 && _ev.dmg <= MT_MON_DMG_MAX;
}

// A swing (tarball _tb) that overlaps a copy again next frame is sent once per monster.
function mt_mon_hit_once(_tb, _mid) {
    if (!is_array(_tb[$ "__mt_hm"])) { _tb.__mt_hm = []; }
    if (array_contains(_tb.__mt_hm, _mid)) { return false; }
    array_push(_tb.__mt_hm, _mid);
    return true;
}

// The other side's monster died: its copy here dies the game's way (monster_death_poof: her loot, essence, XP), counted at the owner
// only (skip_destroy_logic); the host counts the ladder points of hers (DungeonRunner.on_monster_destroy). Once per copy.
function mt_mon_die(_o) {
    if (_o == undefined || _o[$ "__mt_pup"] != true || _o[$ "__mt_dying"] == true) { return false; }
    _o.__mt_dying = true;
    _o.skip_destroy_logic = true;
    if (mp_is_host()) { DUNGEON_RUNNER.on_monster_destroy(_o.x div 8, _o.y div 8); }
    monster_death_poof(_o);
    return true;
}

// Game glue --------------------------------------------------------------------------------------------------------------------------

function mt_mon_st() {
    // own: host, mid -> { o: "h"/"j", ep, t }; n: last mid; dead: mids gone on this floor; out/at: our last list; pt: partner list seen;
    // got: joiner, the "o" of the host's list she read last
    if (global.mt_mon == undefined) { global.mt_mon = { n: 0, own: {}, dead: {}, out: undefined, at: undefined, pt: undefined, got: undefined, live: false }; }
    return global.mt_mon;
}

// A new floor (MpMine.gml mt_mine_on_floor_built): new numbers.
function mt_mon_floor() {
    global.mt_mon = undefined;
}

// mid -> instance of the tagged monsters here
function mt_mon_index() {
    var _out = {};
    for (var _i = 0; _i < instance_number(par_monster); _i++) {
        var _m = instance_find(par_monster, _i);
        if (_m[$ "__mt_mid"] != undefined) { _out[$ string(_m.__mt_mid)] = _m; }
    }
    return _out;
}

function mt_mon_still() {} // a copy's state machine: it only follows the owner's rows

// The state a copy shows and the way it faces, from the played sample (c: dir, an: state id): the owner re-picks its sprite every frame
// (set_state_sprite(false)), so a turn from facing down to facing up changes it, a state change starts its animation.
function mt_mon_look(_o, _pl) {
    var _st = _pl.an;
    var _new = _o[$ "__mt_ss"] != _st;
    if (!_new && _o[$ "__mt_sd"] == _pl.c) { return; }
    _o.__mt_ss = _st;
    _o.__mt_sd = _pl.c;
    _o.dir = _pl.c;
    try { _o.set_state_sprite(_new, _st); } catch (_e) {} // species without a sprite for that state keep theirs
}

function mt_mon_freeze(_o) {
    if (_o[$ "__mt_pup"] == true) { return; }
    _o.__mt_pup = true;
    var _f = _o[$ "fsm"];
    // a pending change would run on its own later; its animation end would run the machine's own Idle code (a random turn, a sound)
    if (is_struct(_f)) { _f.step = mt_mon_still; _f.new_tick = mt_mon_still; _f.anim_end = mt_mon_still; _f.next_state = undefined; }
    if (instance_exists(_o[$ "receiver"])) { _o.__mt_rs = _o.receiver.status; _o.receiver.status = ReceiverStatus.UntimedInvulnerable; }
    _o.__mt_smp = [];
    try { _o.__mt_ss = _o.fsm.current_state_id(); _o.__mt_sd = _o.dir; } catch (_e) {} // what it shows now: no restart of its sprite for nothing
}

// A state whose start takes a key its machine's previous state leaves on the blackboard (Map.take crashes on a missing key and the machine
// stays entered half-started: its next step crashes, lab 13 21.12.2026: sap Attack "no such field try_inhibit_free_fly", rockclod Attack
// "did not exist in map: is_bomb"). A copy forced into such a state gets what the game's own previous state leaves there.
function mt_mon_hand_over(_o, _st) {
    var _b = _o.fsm.blackboard;
    var _k = _o.object_index;
    if (_k == obj_monster_sap && _st == SaplingState.Attack) { _b.set("target_x", obj_ari.x); _b.set("target_y", obj_ari.y); } // Windup stop
    else if (_k == obj_monster_clod && _st == RockclodState.Attack) { _b.set("is_bomb", false); } // Windup start rolls it, a plain attack here
    else if (_k == obj_monster_rock_stack && _st == RockStackState.Hopping) { // Walk step
        var _h = _o[$ "homie"];
        _b.set("homie_location", (_h != undefined && instance_exists(_h)) ? Vec2(_h.x, _h.y) : Vec2(_o.x, _o.y));
    }
    else if (_k == obj_monster_tome && _st == TomeState.Flying) { _b.set("attack", true); } // Windup anim_end
    else if (_k == obj_monster_mimic && _st == MimicState.Gobble) { _b.set("return_items", List()); } // her feeding: nothing of hers to give back here
}

// The state every species spawns in (.spawn(<Species>State.Idle)): 0 but for the tome and the statue.
function mt_mon_idle(_o) {
    if (_o.object_index == obj_monster_tome) { return TomeState.Idle; }
    return _o.object_index == obj_monster_statue ? StatueState.Idle : 0;
}

function mt_mon_unfreeze(_o) {
    if (_o[$ "__mt_pup"] != true) { _o.__mt_pup = false; return; }
    _o.__mt_pup = false;
    _o.__mt_gone = undefined;
    mp_still_sprite(_o, false); // its owner was in a menu: ours runs
    if (_o[$ "mt_gl"] == true && is_array(_o[$ "__mt_smp"]) && array_length(_o.__mt_smp) > 0) { // it stood behind a menu of ours: ours starts where its owner had it
        var _last = _o.__mt_smp[array_length(_o.__mt_smp) - 1];
        _o.x = _last.x; _o.y = _last.y; _o.z = _last.z;
    }
    _o.mt_gl = false;
    var _f = _o[$ "fsm"];
    if (is_struct(_f)) { struct_remove(_f, "step"); struct_remove(_f, "new_tick"); struct_remove(_f, "anim_end"); } // the machine's own static ones again (StateMachine.gml)
    _o.__mt_smp = [];
    // it goes on in the state its copy showed, not in whatever the machine stood in when it was stopped (a swing in progress stays one)
    var _st = _o[$ "__mt_st"];
    if (_st != undefined && is_struct(_f) && _f[$ "next_state"] == undefined && is_struct(_f[$ "states"]) && _st < _f.states.count() && _f.states.get(_st) != undefined
        && _f.current_state_id() != _st) {
        try { mt_mon_hand_over(_o, _st); _f.change_state_instant(_st); }
        catch (_e) {
            mp_prog_err("mine_hand", _e);
            // a start that still throws leaves it half entered (its next step crashes): its Idle instead, without the stop of the half-started
            // state (that stop may read what its start never set, the tome's tarball)
            try { _f.begin_new_state(_f.states.get(mt_mon_idle(_o))); } catch (_e2) { mp_prog_err("mine_hand", _e2); }
        }
    }
    if (instance_exists(_o[$ "receiver"]) && _o[$ "__mt_rs"] != undefined) { _o.receiver.status = _o.__mt_rs; }
}

// Every copy runs on its own again (partner gone or left the floor, role off). The host takes hers back with a new epoch.
function mt_mon_release() {
    var _c = global.mt_mon;
    if (_c == undefined || !_c.live) { return; }
    _c.live = false;
    _c.pt = undefined;
    mt_mon_release_own(_c.own, current_time());
    for (var _i = 0; _i < instance_number(par_monster); _i++) {
        var _m = instance_find(par_monster, _i);
        if (_m[$ "__mt_pup"] == true && _m[$ "__mt_dying"] != true) { mt_mon_unfreeze(_m); }
    }
}

function mt_mon_row(_m, _ep) {
    var _st = 0;
    try { _st = _m.fsm.current_state_id(); } catch (_e) {}
    return [_m.__mt_mid, _m.monster_id, round(_m.x * 4) / 4, round(_m.y * 4) / 4, round(_m.z * 4) / 4, _st, round(_m.dir), max(0, _m.hit_points),
        clamp(round(_m.image_alpha * 100) / 100, 0, 1), _ep, ((_m[$ "show_damage"] ?? 0) > 0) ? 1 : 0];
}

// Into our list only as the reader takes it (mt_mon_row_ok). The game's knockback divides by zero for a monster hit while it stands exactly on the
// figure (obj_monster_clod.gml:727, Vec2.gml:256); its values are no numbers from then on, and one such row cost the list and the whole mine part of
// our state with every build (errs.mine_out). Left out, her copy of it goes after MT_MON_GONE_MS.
function mt_mon_row_add(_rows, _m, _ep) {
    var _r = mt_mon_row(_m, _ep);
    if (mt_mon_row_ok(_r, MonsterId.LEN)) { array_push(_rows, _r); }
}

// Our list for the state (MpMine.gml mt_mine_out); the host also decides who owns what.
function mt_mon_out() {
    var _c = mt_mon_st();
    if (!mt_mine_content()) { mt_mon_release(); _c.out = undefined; return undefined; }
    _c.live = true;
    var _now = current_time();
    if (_c.at != undefined && _now >= _c.at && _now - _c.at < MP_NPC_PROBE_MS) { return _c.out; }
    _c.at = _now;
    var _host = mp_is_host();
    var _p = global.mp_partner;
    var _rows = [];
    var _give = [];
    for (var _i = 0; _i < instance_number(par_monster); _i++) {
        var _m = instance_find(par_monster, _i);
        if (_m[$ "__mt_dying"] == true) { continue; }
        if (!_host) {
            if (_m[$ "__mt_pup"] == false && _m[$ "__mt_mid"] != undefined) { mt_mon_row_add(_rows, _m, _m[$ "__mt_ep"] ?? 0); }
            continue;
        }
        if (_m[$ "__mt_mid"] == undefined) { _m.__mt_mid = ++_c.n; }
        var _k = string(_m.__mt_mid);
        var _w = _c.own[$ _k];
        if (_w == undefined) { _w = { o: "h", ep: 0, t: _now }; _c.own[$ _k] = _w; }
        var _dj = (mt_is_number(_p[$ "x"]) && mt_is_number(_p[$ "y"])) ? point_distance(_m.x, _m.y, _p.x, _p.y) : undefined;
        // his until her list shows she has his floor (her "mop"); a mimic stays with the one who touched it
        var _next = mt_mon_next(_w.o, _m.object_index == obj_monster_mimic, is_struct(_p[$ "mop"]),
            point_distance(_m.x, _m.y, obj_ari.x, obj_ari.y), _dj, _now - _w.t);
        if (_next != _w.o) {
            _w.o = _next; _w.ep++; _w.t = _now;
            if (_next == "j") { mt_mon_freeze(_m); } else { mt_mon_unfreeze(_m); }
        }
        if (_w.o == "j") { array_push(_give, [_m.__mt_mid, _w.ep]); } else { mt_mon_row_add(_rows, _m, _w.ep); }
    }
    var _l = { p: _rows, o: _host ? _give : _c.got };
    if (_c.out == undefined || json_stringify(_l) != json_stringify({ p: _c.out.p, o: _c.out.o })) { _c.out = { t: _now, p: _rows, o: _l.o }; }
    return _c.out;
}

// The owner's row moves our copy.
function mt_mon_target(_o, _r) {
    if (_o[$ "__mt_dying"] == true) { return; }
    _o.__mt_gone = undefined;
    if (!is_array(_o[$ "__mt_smp"])) { _o.__mt_smp = []; }
    mp_npc_sample_add(_o.__mt_smp, { t: current_time(), x: _r[2], y: _r[3], z: _r[4], c: _r[6], an: _r[5] }); // played back by mt_mon_frame
    _o.__mt_st = _r[5]; // the newest state, for the mimic's wake and a hand-over
    _o.hit_points = _r[7];
    _o.image_alpha = _r[8];
    if (_r[10] == 1 && (_o[$ "show_damage"] ?? 0) <= 0) { _o.show_damage = 30; } // the owner's one flashes from a hit (MonsterUtils.gml process_white_vfx)
}

// A copy of a monster the other side has and we do not (joiner: the host's floor list; a sapling of his sap).
function mt_mon_make(_r) {
    var _o = undefined;
    if (_r[1] == MonsterId.RockStack) {
        // The game keeps one stack per floor (obj_monster_rock_stack.gml create: a third instance goes at once). His top is the top our
        // copy of his bottom built (its palette, it rides on it). A spawn beside a lone stack would build a top that goes at once and
        // leave the copy without its fsm (:91, fatal, lab 21.12.2026), so none then.
        for (var _i = 0; _i < instance_number(obj_monster_rock_stack); _i++) {
            var _t = instance_find(obj_monster_rock_stack, _i);
            if (_t[$ "__mt_mid"] == undefined) { _o = _t; break; }
        }
        if (_o == undefined && instance_number(obj_monster_rock_stack) > 0) { return undefined; }
    }
    if (_o == undefined) { try { _o = spawn_monster(_r[2], _r[3], _r[1]); } catch (_e) { mp_prog_err("mine_make", _e); } }
    if (_o == undefined || !instance_exists(_o)) { return undefined; }
    _o.__mt_mid = _r[0];
    mt_mon_freeze(_o);
    return _o;
}

// A rock stack copy whose top the owner did not list (gone on his side): that top, with no mine id, would be hers alone and hold her
// arena end. It goes the way the game drops a surplus stack (no kill, no ladder points).
function mt_mon_spare_top(_o) {
    var _h = _o[$ "homie"];
    if (_h == undefined || !instance_exists(_h) || _h[$ "__mt_mid"] != undefined) { return; }
    _h.fsm = undefined; _h.skip_destroy_logic = true; instance_destroy(_h); _o.homie = undefined;
}

// A copy the owner no longer lists (it went without a death we heard of) goes quietly; the host still counts her monster's points, but
// none for a mimic: the game gives none (obj_monster_mimic.gml destroy).
function mt_mon_drop(_o) {
    if (_o[$ "__mt_pup"] != true || _o[$ "__mt_dying"] == true) { return; }
    _o.skip_destroy_logic = true;
    mt_mon_st().dead[$ string(_o.__mt_mid)] = true;
    if (mp_is_host() && _o.object_index != obj_monster_mimic) { DUNGEON_RUNNER.on_monster_destroy(_o.x div 8, _o.y div 8); }
    instance_destroy(_o);
}

// A new list of the owner's: copies of the other side's monsters (_theirs: mid -> true) not in its rows (_seen) are missing from _now on.
function mt_mon_gone_mark(_idx, _seen, _theirs, _now) {
    var _ks = struct_get_names(_idx);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _o = _idx[$ _ks[_i]];
        if (_o[$ "__mt_pup"] == true && _seen[$ _ks[_i]] == undefined && _theirs[$ _ks[_i]] != undefined && _o[$ "__mt_gone"] == undefined) { _o.__mt_gone = _now; }
    }
}

// Every read, also of the same list again (an owner whose last monster went sends no other one): copies missing for MT_MON_GONE_MS go.
// What the last list has is never marked, so a stalled link alone takes no monster away.
function mt_mon_gone_tick(_now) {
    var _idx = mt_mon_index();
    var _ks = struct_get_names(_idx);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _o = _idx[$ _ks[_i]];
        if (_o[$ "__mt_gone"] != undefined && _now - _o.__mt_gone > MT_MON_GONE_MS) { mt_mon_drop(_o); }
    }
}

// Partner state read (MpMine.gml mt_mine_read).
function mt_mon_read(_p) {
    if (!mt_mine_content()) { mt_mon_release(); return; }
    var _c = mt_mon_st();
    _c.live = true;
    var _l = _p[$ "mop"];
    if (!is_struct(_l) || !is_array(_l[$ "p"])) { return; }
    var _now = current_time();
    if (_l[$ "t"] == _c.pt) { mt_mon_gone_tick(_now); return; }
    _c.pt = _l.t;
    var _idx = mt_mon_index();
    var _rows = [];
    for (var _i = 0; _i < min(array_length(_l.p), MT_MON_ROWS_MAX); _i++) { if (mt_mon_row_ok(_l.p[_i], MonsterId.LEN)) { array_push(_rows, _l.p[_i]); } }
    var _seen = {};
    if (mp_is_host()) {
        for (var _i = 0; _i < array_length(_rows); _i++) {
            var _k = string(_rows[_i][0]);
            if (!mt_mon_row_accept(_c.own[$ _k], _rows[_i]) || _idx[$ _k] == undefined) { continue; }
            _seen[$ _k] = true;
            mt_mon_target(_idx[$ _k], _rows[_i]);
        }
        var _got = mt_mon_owned_map(_l[$ "o"]);
        var _hers = {}; // hers by a hand-over she knew of when she made this list: before that its rows cannot have the monster
        var _ok = struct_get_names(_c.own);
        for (var _i = 0; _i < array_length(_ok); _i++) { var _w = _c.own[$ _ok[_i]]; if (_w.o == "j" && _got[$ _ok[_i]] == _w.ep) { _hers[$ _ok[_i]] = true; } }
        mt_mon_gone_mark(_idx, _seen, _hers, _now);
        mt_mon_gone_tick(_now);
        return;
    }
    var _mine = mt_mon_owned_map(_l[$ "o"]);
    _c.got = _l[$ "o"];
    var _ks = struct_get_names(_idx);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _o = _idx[$ _ks[_i]];
        if (_o[$ "__mt_dying"] == true) { continue; }
        if (_mine[$ _ks[_i]] != undefined) { mt_mon_unfreeze(_o); _o.__mt_ep = _mine[$ _ks[_i]]; _o.__mt_take = undefined; }
        else if (!mt_mon_take_wait(_o[$ "__mt_take"], _now)) { mt_mon_freeze(_o); } // her take waits for his answer a short while
    }
    var _made = [];
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _k = string(_rows[_i][0]);
        _seen[$ _k] = true;
        if (_mine[$ _k] != undefined || (_idx[$ _k] != undefined && mt_mon_take_wait(_idx[$ _k][$ "__mt_take"], _now))) { continue; }
        var _o = _idx[$ _k];
        if (_o == undefined) {
            if (_c.dead[$ _k] != undefined) { continue; }
            _o = mt_mon_make(_rows[_i]);
            if (_o == undefined) { _c.dead[$ _k] = true; continue; } // her ground refused it: not again
            _o.x = _rows[_i][2]; _o.y = _rows[_i][3];
            array_push(_made, _o);
        }
        mt_mon_target(_o, _rows[_i]);
    }
    for (var _i = 0; _i < array_length(_made); _i++) { mt_mon_spare_top(_made[_i]); } // after the whole list: his top may come after his bottom
    var _his = {};
    for (var _i = 0; _i < array_length(_ks); _i++) { if (_mine[$ _ks[_i]] == undefined) { _his[$ _ks[_i]] = true; } }
    mt_mon_gone_mark(_idx, _seen, _his, _now);
    mt_mon_gone_tick(_now);
}

// A copy of a mimic was woken or fed here (its stopped machine has a state to go to): it is ours now, the host gives it (mtake) or, as the
// host, takes it back at once.
function mt_mon_take(_o) {
    if (mp_is_host()) {
        var _w = mt_mon_st().own[$ string(_o.__mt_mid)];
        if (_w != undefined) { _w.o = "h"; _w.ep++; _w.t = current_time(); }
    } else {
        _o.__mt_take = current_time();
        mp_emit_event({ k: "mtake", mid: _o.__mt_mid });
    }
    mt_mon_unfreeze(_o);
}

// Every frame (MpMine.gml mt_mine_frame): copies onto the owner's positions; their own walk and knockback stay still.
function mt_mon_frame() {
    var _c = global.mt_mon;
    if (_c == undefined || !_c.live) { return; }
    var _now = current_time();
    var _own = non_cutscene_pause(); // a menu of ours: the copies stand like our own ones, and go over the gap after it
    var _theirs = mp_pause_partner_menu(global.mp_partner); // a menu of the owner's: its monsters stand, no walk or swing over and over on the spot
    for (var _i = 0; _i < instance_number(par_monster); _i++) {
        var _o = instance_find(par_monster, _i);
        if (_o[$ "__mt_pup"] != true || _o[$ "__mt_dying"] == true) { continue; }
        if (_own) { _o.mt_gl = true; continue; }
        if (_o.object_index == obj_monster_mimic && is_struct(_o[$ "fsm"]) && _o.fsm[$ "next_state"] != undefined) {
            // the copy's own machine stays Idle (rows only set its sprite): a wake while the owner's is up already is dropped; a feed
            // never (obj_item.gml gobble took her item already, her machine gives it back or rolls her treasure)
            if (_o.fsm.next_state.state_id == MimicState.Gobble || (_o[$ "__mt_st"] ?? MimicState.Idle) == MimicState.Idle) { mt_mon_take(_o); continue; }
            _o.fsm.next_state = undefined;
        }
        // The owner's rows played between, MT_MON_PLAYBACK_MS late. Fair: a hit on a copy is claimed by what its player sees and the owner
        // takes the claim (mhit), a monster that hits her is always one she owns (the copy runs no attack), so the delay costs nobody a hit.
        if (is_array(_o[$ "__mt_smp"]) && array_length(_o.__mt_smp) > 0) {
            var _pl = mp_npc_sample_play(_o.__mt_smp, _now - MT_MON_PLAYBACK_MS);
            var _to = mp_still_glide(_o, _o.x, _o.y, _pl.x, _pl.y);
            _o.__mt_ls = mp_still_legs(_o[$ "__mt_ls"] == true, _to[0] != _o.x || _to[1] != _o.y || _pl.z != _o.z, _theirs);
            mp_still_sprite(_o, _o.__mt_ls);
            _o.x = _to[0]; _o.y = _to[1]; _o.z = _pl.z;
            mt_mon_look(_o, _pl);
        }
        if (_o[$ "move"] != undefined) { _o.move.set_zero(); }
        if (_o[$ "knockback_speed"] != undefined) { _o.knockback_speed.set_zero(); }
    }
}

// Filter monster.spawn (Monsters.gml spawn_monster): the joiner's build of a shared floor makes no monsters, the host's list makes her
// copies. Only in the build: a sap's saplings must come (obj_monster_sap.gml uses the result without a check).
function mt_mon_spawn_filter(_ctx) {
    if (!global.mt_mon_build || mp_is_host() || mt_role() != "join" || !mt_mine_shared_floor()) { return undefined; }
    _ctx.cancel = true;
    return _ctx;
}

// Filter combat.damage (obj_damage_receiver.gml try_take_damage): a hit on a copy goes to its owner (the copy's receiver is invulnerable).
function mt_mon_damage_filter(_tb, _rcv) {
    var _m = _rcv[$ "parent_id"];
    if (_m == undefined || !instance_exists(_m) || _m[$ "__mt_pup"] != true || _m[$ "__mt_dying"] == true || !mt_mine_content()) { return undefined; }
    if (!mt_mon_hit_once(_tb, _m.__mt_mid)) { return undefined; }
    var _src = (_tb[$ "parent_id"] != undefined && instance_exists(_tb.parent_id)) ? _tb.parent_id : _tb; // the swing's player, else the blast
    mp_emit_event({ k: "mhit", mid: _m.__mt_mid, dmg: _tb.damage, cr: _tb[$ "critical"] == true, hv: _tb[$ "heavy"] == true,
        vn: _tb[$ "venomous"] == true, fz: _tb[$ "frozen"] == true, fo: _tb[$ "fire_oil"] == true, ik: _tb[$ "instant_kill"] == true,
        kb: mt_mon_kb(_tb, round(_src.x), round(_src.y)) });
    _m.show_damage = 30; // the hit shows here at once (the owner's flash comes with his row)
    return undefined;
}

// Hook monster.death (MonsterUtils.gml monster_death_poof): the owner tells the other side.
function mt_mon_on_death(_ctx) {
    var _m = _ctx[$ "monster"];
    if (_m == undefined || _m[$ "__mt_mid"] == undefined || _m[$ "__mt_pup"] == true || !mt_mine_content()) { return; }
    mt_mon_st().dead[$ string(_m.__mt_mid)] = true;
    mp_emit_event({ k: "mdie", mid: _m.__mt_mid });
}

// Events mhit, mdie (MpMine.gml mt_mine_on_event). Returns true when the event was one of them.
function mt_mon_on_event(_ev, _pid) {
    var _k = _ev.k;
    if (_k != "mhit" && _k != "mdie" && _k != "mtake") { return false; }
    if (!mt_mine_ev_here(_ev, mt_mine_st().run, mt_mine_here() ? DUNGEON_RUNNER.current_floor : undefined, mt_mine_content())
        || !mt_mon_id_ok(_ev[$ "mid"])) { return true; }
    var _o = mt_mon_index()[$ string(_ev.mid)];
    if (_k == "mtake") {
        var _w = mt_mon_st().own[$ string(_ev.mid)];
        if (!mp_is_host() || _o == undefined || _o.object_index != obj_monster_mimic
            || !mt_mon_take_ok(_w, _o.fsm.current_state_id() == MimicState.Idle && _o.fsm[$ "next_state"] == undefined)) { return true; }
        _w.o = "j"; _w.ep++; _w.t = current_time();
        mt_mon_freeze(_o);
        mt_mon_st().at = undefined; // the new "o" goes with the next state
        return true;
    }
    if (_k == "mdie") {
        mt_mon_st().dead[$ string(_ev.mid)] = true;
        mt_mon_die(_o);
        return true;
    }
    if (!mt_mon_hit_ok(_ev) || _o == undefined || _o[$ "__mt_pup"] == true || _o[$ "__mt_dying"] == true) { return true; } // not ours (any more)
    var _opt = { critical: _ev[$ "cr"] == true, heavy: _ev[$ "hv"] == true, venomous: _ev[$ "vn"] == true,
        frozen: _ev[$ "fz"] == true, fire_oil: _ev[$ "fo"] == true, instant_kill: _ev[$ "ik"] == true };
    if (mt_mon_kb_ok(_ev[$ "kb"])) { _opt.knockback = { force_min: _ev.kb[0], force_max: _ev.kb[1], radius: _ev.kb[2] }; _opt.source = mt_shot_anchor(_ev.kb[3], _ev.kb[4]); }
    mmapi_deal_damage(_o, _ev.dmg, _opt);
    return true;
}
