// Shots and hits on the partner in the shared mine (AP-18, phase 2; MpMine.gml for the floor, MpMineMon.gml for the monsters).
// - Shots: what flies or lies on this side (monster projectiles and bombs, sonic waves, the mimic's bite, hot and sticky patches, the
//   player's bombs and reflected rocks) goes as "mpj" in the state { t, p: [[sid, kind, sprite, x, y, dy, frame, xscale, angle, vx, vy]] }
//   (MP_NPC_PROBE_MS apart, new when one moved). The other side shows a copy (obj_mt_shot) that only follows the rows and plays the end
//   (hit puff, explosion) when its row is gone. A copy hurts nothing and breaks nothing: the owner's shot did that on the owner's side,
//   and what it broke comes as grid events, what it hit as mhit (MpMineMon.gml).
// - Hits on the partner: the owner's game decides them. On a shared floor the partner figure carries a stand-in damage receiver (target
//   Player, the player's hurtbox and iframes): every tarball aimed at players hits it the engine's way (a projectile breaks on it, a
//   swing hits it once), and each hit goes as "mpjh" to her, who takes it through mmapi_deal_damage_player (her defence, her iframes).
// - Knockback of a hit from the other side: an anchor (obj_mt_shot without a sprite, a few frames) stands where the hit came from as the
//   tarball's source, so the game pushes away from it (Tarball.gml calculate_knockback).
#macro MT_SHOT_ROWS_MAX 48       // rows taken from one list
#macro MT_SHOT_SPR_MAX 96        // a sprite name is not longer
#macro MT_SHOT_FOLLOW 0.5        // share of the way to the owner's newest position each frame
#macro MT_SHOT_V_MAX 64          // px per frame: no shot is faster
#macro MT_SHOT_EXTRA_FRAMES 12    // frames a copy goes on by its speed after its last row
#macro MT_SHOT_FADE 0.3          // share of the way to the owner's alpha each frame (the patches fade by 0.05 a frame, rows come every 6)
#macro MT_SHOT_END_FADE_FRAMES 10 // frames a patch copy fades out after its row is gone
#macro MT_SHOT_ANCHOR_FRAMES 30  // an anchor outlives the hit it stands for (it resolves in the next drain)
#macro obj_mt_shot object("obj_mt_shot")

global.mt_shot = undefined; // see mt_shot_st

// Pure (tests/gml/mine2.test.js) ----------------------------------------------------------------------------------------------------

// 11 fields from an older partner, 13 with the sprite's alpha and speed (AP-59, about 8 bytes a row while a shot exists).
function mt_shot_row_ok(_r, _kinds) {
    return is_array(_r) && (array_length(_r) == 11 || (array_length(_r) == 13 && mt_is_number(_r[11]) && _r[11] >= 0 && _r[11] <= 1
        && mt_is_number(_r[12]) && _r[12] >= 0 && _r[12] <= 16)) && mt_is_number(_r[0]) && floor(_r[0]) == _r[0] && _r[0] >= 1 && _r[0] <= 2147483647
        && mt_is_number(_r[1]) && floor(_r[1]) == _r[1] && _r[1] >= 0 && _r[1] < _kinds
        && is_string(_r[2]) && string_length(_r[2]) > 0 && string_length(_r[2]) <= MT_SHOT_SPR_MAX
        && mt_mon_num(_r[3]) && mt_mon_num(_r[4]) && mt_mon_num(_r[5]) && mt_mon_num(_r[6]) && mt_mon_num(_r[7]) && mt_mon_num(_r[8])
        && mt_is_number(_r[9]) && abs(_r[9]) <= MT_SHOT_V_MAX && mt_is_number(_r[10]) && abs(_r[10]) <= MT_SHOT_V_MAX;
}

// What the rows _rows (undefined: none, the link is down) do to the copies _have (sid -> anything): { make, move: rows, gone: sids }.
function mt_shot_plan(_have, _rows, _max) {
    var _out = { make: [], move: [], gone: [] };
    var _seen = {};
    if (is_array(_rows)) {
        for (var _i = 0; _i < min(array_length(_rows), _max); _i++) {
            var _r = _rows[_i];
            if (!mt_shot_row_ok(_r, 11)) { continue; }
            var _k = string(_r[0]);
            if (_seen[$ _k] != undefined) { continue; }
            _seen[$ _k] = true;
            if (_have[$ _k] == undefined) { array_push(_out.make, _r); } else { array_push(_out.move, _r); }
        }
    }
    var _ks = struct_get_names(_have);
    for (var _i = 0; _i < array_length(_ks); _i++) { if (_seen[$ _ks[_i]] == undefined) { array_push(_out.gone, _ks[_i]); } }
    return _out;
}

function mt_shot_hit_ok(_ev) {
    return mt_is_number(_ev[$ "dmg"]) && _ev.dmg > 0 && _ev.dmg <= MT_MON_DMG_MAX
        && mt_is_number(_ev[$ "fl"]) && floor(_ev.fl) == _ev.fl && _ev.fl >= 0 && _ev.fl <= 2147483647
        && (_ev[$ "kb"] == undefined || mt_mon_kb_ok(_ev.kb))
        && (_ev[$ "ek"] == undefined || _ev.ek == ElectrocuteKind.Yellow || _ev.ek == ElectrocuteKind.Blue);
}

// Game glue --------------------------------------------------------------------------------------------------------------------------

// The objects that travel as shots; the index is the row's kind (both builds the same, the version gate keeps them so).
function mt_shot_kinds() {
    static _k = [obj_monster_clod_projectile, obj_monster_clod_bomb, obj_monster_spirit_projectile, obj_monster_enchantern_projectile,
        obj_monster_bat_sonic_attack, obj_monster_bat_sonic_boom, obj_mimic_attack, obj_hot_patch, obj_sticky_patch, obj_player_bomb];
    return _k;
}

function mt_shot_st() {
    // n: last sid; cp: sid -> copy; out/at: our last list; pt: partner list seen; rcv: the stand-in receiver on the partner figure
    if (global.mt_shot == undefined) { global.mt_shot = { n: 0, cp: {}, out: undefined, at: undefined, pt: undefined, rcv: undefined }; }
    return global.mt_shot;
}

// Copies and the stand-in go (partner gone, floor left, role off).
function mt_shot_clear() {
    var _c = global.mt_shot;
    if (_c == undefined) { return; }
    var _ks = struct_get_names(_c.cp);
    for (var _i = 0; _i < array_length(_ks); _i++) { if (instance_exists(_c.cp[$ _ks[_i]])) { instance_destroy(_c.cp[$ _ks[_i]]); } }
    _c.cp = {};
    _c.pt = undefined;
    _c.out = undefined;
    if (_c.rcv != undefined && instance_exists(_c.rcv)) { instance_destroy(_c.rcv); }
    _c.rcv = undefined;
}

// Our list for the state (MpMine.gml mt_mine_out).
function mt_shot_out() {
    if (!mt_mine_content()) { return undefined; }
    var _c = mt_shot_st();
    var _now = current_time();
    if (_c.at != undefined && _now >= _c.at && _now - _c.at < MP_NPC_PROBE_MS) { return _c.out; }
    _c.at = _now;
    var _rows = [];
    var _kinds = mt_shot_kinds();
    for (var _k = 0; _k < array_length(_kinds); _k++) {
        for (var _i = 0; _i < instance_number(_kinds[_k]) && array_length(_rows) < MT_SHOT_ROWS_MAX; _i++) {
            var _s = instance_find(_kinds[_k], _i);
            if (_s.sprite_index == undefined) { continue; }
            if (_s[$ "__mt_sid"] == undefined) { _s.__mt_sid = ++_c.n; _s.__mt_px = _s.x; _s.__mt_py = _s.y; }
            // speed per frame since our last list (this engine has no xprevious)
            var _fr = max(1, (_now - (_s[$ "__mt_pt"] ?? _now)) / (1000 / 60));
            var _vx = clamp(round((_s.x - _s.__mt_px) / _fr * 4) / 4, -MT_SHOT_V_MAX, MT_SHOT_V_MAX);
            var _vy = clamp(round((_s.y - _s.__mt_py) / _fr * 4) / 4, -MT_SHOT_V_MAX, MT_SHOT_V_MAX);
            _s.__mt_px = _s.x; _s.__mt_py = _s.y; _s.__mt_pt = _now;
            var _row = [_s.__mt_sid, _k, asset_to_string(_s.sprite_index), round(_s.x * 4) / 4, round(_s.y * 4) / 4, round(_s[$ "draw_y_offset"] ?? 0),
                floor(_s.image_index), _s.image_xscale, round(_s.image_angle), _vx, _vy,
                clamp(round(_s.image_alpha * 100) / 100, 0, 1), clamp(round(_s.image_speed * 100) / 100, 0, 16)];
            if (mt_shot_row_ok(_row, array_length(_kinds))) { array_push(_rows, _row); } // as mt_mon_row_add: a value that is no number costs only this row
        }
    }
    if (_c.out == undefined || json_stringify(_rows) != json_stringify(_c.out.p)) { _c.out = { t: _now, p: _rows }; }
    return _c.out;
}

// The owner's row on copy _o.
function mt_shot_target(_o, _r) {
    var _spr = try_string_to_asset(_r[2]); // a name this build lacks: the copy keeps its sprite (or none)
    var _was = _o.sprite_index;
    if (_spr != undefined) { _o.sprite_index = _spr; }
    _o.mt_kind = _r[1];
    _o.mt_tx = _r[3]; _o.mt_ty = _r[4];
    _o.mt_vx = _r[9]; _o.mt_vy = _r[10];
    _o.mt_n = 0;
    _o.draw_y_offset = _r[5];
    // Its sprite runs on its own clock at the owner's speed and is put right only when it drifted: a frame per row would step 10 times a second.
    if (array_length(_r) == 13) {
        if (_o.mt_ta == undefined) { _o.image_alpha = _r[11]; } // a spirit shot comes in as it is, not at full
        _o.mt_ta = _r[11];
        _o.image_speed = _r[12];
        var _fr = mp_pet_frame(_o.image_index, (_o.sprite_index == undefined) ? 0 : sprite_get_number(_o.sprite_index), _r[6], _r[6], 0);
        if (_r[12] == 0 || _fr.set != undefined || _spr != undefined && _spr != _was) { _o.image_index = _r[6]; }
    } else {
        _o.image_index = _r[6];
    }
    _o.image_xscale = _r[7];
    _o.image_angle = _r[8];
}

// Partner state read (MpMine.gml mt_mine_read): copies of her shots.
function mt_shot_read(_p) {
    if (!mt_mine_content()) { mt_shot_clear(); return; }
    var _c = mt_shot_st();
    var _l = _p[$ "mpj"];
    if (is_struct(_l) && _l[$ "t"] == _c.pt) { return; }
    _c.pt = is_struct(_l) ? _l[$ "t"] : undefined;
    var _plan = mt_shot_plan(_c.cp, is_struct(_l) ? _l[$ "p"] : undefined, MT_SHOT_ROWS_MAX);
    for (var _i = 0; _i < array_length(_plan.gone); _i++) {
        var _o = _c.cp[$ _plan.gone[_i]];
        struct_remove(_c.cp, _plan.gone[_i]);
        if (instance_exists(_o)) { mt_shot_end(_o); }
    }
    for (var _i = 0; _i < array_length(_plan.make); _i++) {
        var _r = _plan.make[_i];
        var _o = instance_create_depth(_r[3], _r[4], 0, obj_mt_shot);
        _c.cp[$ string(_r[0])] = _o;
        mt_shot_target(_o, _r);
    }
    for (var _i = 0; _i < array_length(_plan.move); _i++) {
        var _o = _c.cp[$ string(_plan.move[_i][0])];
        if (instance_exists(_o)) { mt_shot_target(_o, _plan.move[_i]); }
    }
}

// Copy _o's shot is gone on the owner's side: its end as the game shows it (obj_player_bomb.gml, obj_monster_clod_projectile.gml destroy).
function mt_shot_end(_o) {
    var _k = _o[$ "mt_kind"];
    if (_k == 1 || _k == 9) { // a bomb
        CAMERA.add_trauma(0.2, 0.3);
        var _e = create_animation_effect(_o.x, _o.y, _o.depth - 15, spr_fx_monster_rockclod_bomb_explosion);
        _e.__mt = 2; // ours: never sent back (mt_pf_fx_scan)
        TANGO.play("SoundEffects/Objects/Explosion", _o.x, _o.y);
    } else if (_k == 0 || _k == 2 || _k == 3) { // a projectile
        var _e = create_animation_effect(_o.x, _o.y, _o.depth - 15, spr_fx_monster_projectile_hit);
        _e.__mt = 2; // ours: never sent back (mt_pf_fx_scan)
    } else if (_k == 7 || _k == 8) { // a patch fades out (obj_hot_patch.gml), it does not vanish
        _o.mt_ta = 0;
        _o.mt_life = MT_SHOT_END_FADE_FRAMES;
        return;
    }
    instance_destroy(_o);
}

// An anchor at (_x, _y) for a hit's knockback (mmapi_deal_damage source): obj_mt_shot without a sprite that goes by itself.
function mt_shot_anchor(_x, _y) {
    var _a = instance_create_depth(_x, _y, 0, obj_mt_shot);
    _a.visible = false;
    _a.mt_life = MT_SHOT_ANCHOR_FRAMES;
    _a.mt_tx = _x; _a.mt_ty = _y;
    return _a;
}

// The visible partner figure on this floor, or undefined.
function mt_shot_ghost() {
    with obj_mp_ghost { if (self.visible) { return self; } }
    return undefined;
}

// Every frame: the stand-in receiver on the partner figure (shared floor only) and the hits it took go to her (mpjh).
function mt_shot_stand_tick() {
    var _c = mt_shot_st();
    var _g = (mt_mine_content() && instance_exists(obj_ari)) ? mt_shot_ghost() : undefined;
    if (_g == undefined || (_c.rcv != undefined && (!instance_exists(_c.rcv) || _c.rcv.parent_id != _g))) {
        if (_c.rcv != undefined && instance_exists(_c.rcv)) { instance_destroy(_c.rcv); }
        _c.rcv = undefined;
    }
    if (_g == undefined) { return; }
    if (_c.rcv == undefined) {
        _c.rcv = create_receiver(_g.x, _g.y, spr_mask_ari_hurtbox, _g, { iframes: obj_ari.receiver.iframes, target: CombatTarget.Player });
    }
    while (true) {
        var _d = _c.rcv.try_take_damage();
        if (_d == undefined) { break; }
        if (_d.status != ReceiverStatus.Normal) { continue; }
        var _tb = _d.tarball;
        var _src = (_tb[$ "parent_id"] != undefined && instance_exists(_tb.parent_id)) ? _tb.parent_id : _tb;
        mp_emit_event({ k: "mpjh", dmg: _tb.damage, fl: _tb.flags, cr: _tb[$ "critical"] == true, hv: _tb[$ "heavy"] == true,
            kb: mt_mon_kb(_tb, round(_src.x), round(_src.y)), ek: _tb[$ "electrocute_kind"] });
    }
}

// Every frame (MpMine.gml mt_mine_frame): copies onto the owner's positions, the stand-in.
function mt_shot_frame() {
    if (!mt_mine_content()) { mt_shot_clear(); return; }
    var _c = mt_shot_st();
    var _ks = struct_get_names(_c.cp);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _o = _c.cp[$ _ks[_i]];
        if (!instance_exists(_o)) { struct_remove(_c.cp, _ks[_i]); continue; }
        if (_o.mt_n < MT_SHOT_EXTRA_FRAMES) { _o.mt_tx += _o.mt_vx; _o.mt_ty += _o.mt_vy; _o.mt_n++; } // on along its way between rows, not far past a stalled link
        _o.x = lerp(_o.x, _o.mt_tx, MT_SHOT_FOLLOW);
        _o.y = lerp(_o.y, _o.mt_ty, MT_SHOT_FOLLOW);
        _o.depth = get_instance_depth(_o.y);
    }
    mt_shot_stand_tick();
}

// Event mpjh: a hit the owner's game gave our figure there; we take it here the game's way. True when the event was one of ours.
function mt_shot_on_event(_ev) {
    if (_ev.k != "mpjh") { return false; }
    if (!mt_mine_ev_here(_ev, mt_mine_st().run, mt_mine_here() ? DUNGEON_RUNNER.current_floor : undefined, mt_mine_content())
        || !mt_shot_hit_ok(_ev) || !instance_exists(obj_ari)) { return true; }
    var _opt = { critical: _ev[$ "cr"] == true, heavy: _ev[$ "hv"] == true, flags: _ev.fl, electrocute_kind: _ev[$ "ek"] };
    if (_ev[$ "kb"] != undefined) { _opt.knockback = { force_min: _ev.kb[0], force_max: _ev.kb[1], radius: _ev.kb[2] }; _opt.source = mt_shot_anchor(_ev.kb[3], _ev.kb[4]); }
    mmapi_deal_damage_player(_ev.dmg, _opt);
    return true;
}
