// AP-41 live children (plans/ap41-kinder-wachsen.md sections 3 and 7): from toddler on a child is drawn as a small player body in a mix
// of both parents' wardrobes (ap in the farm list), walks with the game's path finding and can come along with a parent ("follow") or
// be set down to play ("wander"). Its place pl { l room, x, y, m mode, f the parent it follows, ax ay where it was set down } is in
// the farm list. Only the host moves children, and only in the room he stands in (path finding and his grid exist there, E1); he
// publishes their poses as "kl" (out.json, every MT_KL_MS while children are in his room). The joiner draws what he sends; where
// he is not, she sees them standing at their place. Every new day they are back home at the cradle.

#macro MT_KL_MS      250   // the host's poses this often
#macro MT_KL_NEAR    28    // px: a follower stops this close to its parent
#macro MT_KL_ROAM    48    // px around the spot it was set down on
#macro MT_KL_REPATH  30    // frames between new paths to a moving parent
#macro MT_KL_MAX_XY  100000

global.mt_kl = { at: undefined, out: undefined, in: {}, int: undefined };

// ---------------------------------------------------------------- pure

function mt_kl_scale(_s) { var _a = [1, 0.55, 0.7, 0.85, 1]; return _a[clamp(_s, 0, 4)]; }
function mt_kl_speed(_s) { var _a = [0, 0.6, 0.8, 1, 1.2]; return _a[clamp(_s, 0, 4)]; }

// The animations a child plays (the joiner takes no other from the host's list).
function mt_kl_anims() { return [AnimationName.Idle, AnimationName.Walk, AnimationName.Water, AnimationName.Axe, AnimationName.Pickup, AnimationName.Action, AnimationName.Celebrate]; }

function mt_kl_num(_v) { return is_real(_v) && _v == _v && abs(_v) < MT_KL_MAX_XY; }

// A child's place from the list (untrusted: out.json, a save), or undefined.
function mt_kl_pl_clean(_p) {
    if (!is_struct(_p) || !mt_kg_int(_p[$ "l"], 0, 100000) || !mt_kl_num(_p[$ "x"]) || !mt_kl_num(_p[$ "y"])) { return undefined; }
    var _m = _p[$ "m"];
    if (!array_contains(["home", "wander", "follow", "work"], _m)) { return undefined; }
    var _o = { l: _p.l, x: _p.x, y: _p.y, m: _m };
    if (_m == "follow") {
        if (!mt_kids_str(_p[$ "f"], 40)) { return undefined; }
        _o.f = _p.f;
    }
    _o.ax = mt_kl_num(_p[$ "ax"]) ? _p.ax : _p.x;
    _o.ay = mt_kl_num(_p[$ "ay"]) ? _p.ay : _p.y;
    return _o;
}

// A wardrobe as the game serializes it (PlayerAnimationAssets.gml serialize), or undefined.
function mt_kl_ap_clean(_a) {
    if (!is_struct(_a) || !is_array(_a[$ "assets"]) || array_length(_a.assets) > 32 || !mt_kg_int(_a[$ "skin_tone"], 0, 255) || !mt_kg_int(_a[$ "eyes"], 0, 255)) { return undefined; }
    var _l = [];
    for (var _i = 0; _i < array_length(_a.assets); _i++) {
        var _x = _a.assets[_i];
        if (!is_struct(_x) || !mt_kids_str(_x[$ "name"], 64) || !mt_kg_int(_x[$ "lut_index"], 0, 1000)) { return undefined; }
        array_push(_l, { name: _x.name, lut_index: _x.lut_index });
    }
    return { assets: _l, skin_tone: _a.skin_tone, eyes: _a.eyes };
}

// A text's number, the same on both PCs: the seed of a child's look.
function mt_kl_seed(_s) {
    var _n = 0;
    for (var _i = 1; _i <= string_length(_s); _i++) { _n = (_n * 31 + ord(string_char_at(_s, _i))) mod 65536; }
    return _n;
}

// The child's wardrobe: per slot the part of parent _a or _b (by the seed), skin from one, eyes from the other. _slot_of(name) -> slot.
function mt_kl_mix(_a, _b, _slot_of, _seed) {
    var _slots = {}, _names = [];
    var _src = [_a, _b];
    for (var _p = 0; _p < 2; _p++) {
        for (var _i = 0; _i < array_length(_src[_p].assets); _i++) {
            var _x = _src[_p].assets[_i], _s = _slot_of(_x.name) ?? ("?" + _x.name);
            if (_slots[$ _s] == undefined) { _slots[$ _s] = [undefined, undefined]; array_push(_names, _s); }
            if (_slots[$ _s][_p] == undefined) { _slots[$ _s][_p] = _x; }
        }
    }
    array_sort(_names, true);
    var _out = [];
    for (var _j = 0; _j < array_length(_names); _j++) {
        var _pair = _slots[$ _names[_j]], _pick = (_seed + _j) mod 2;
        var _x2 = _pair[_pick] ?? _pair[1 - _pick];
        array_push(_out, { name: _x2.name, lut_index: _x2.lut_index });
    }
    var _sk = _seed mod 2;
    return { assets: _out, skin_tone: _src[_sk].skin_tone, eyes: _src[1 - _sk].eyes };
}

// Host: "come" (follow _who, a parent's name, from room _l at _x, _y) or "stay" (play where it stands). -> "ok" or why not
function mt_kl_order(_k, _a, _who, _l, _x, _y) {
    if ((_k[$ "s"] ?? 0) < 1) { return "baby"; }
    if (_a == "come") {
        _k.pl = { l: _l, x: _x, y: _y, m: "follow", f: _who, ax: _x, ay: _y };
        return "ok";
    }
    var _p = _k[$ "pl"];
    if (_a != "stay" || !is_struct(_p) || _p.m != "follow" || _p.f != _who) { return "kind"; }
    _k.pl = { l: _p.l, x: _p.x, y: _p.y, m: "wander", ax: _p.x, ay: _p.y };
    return "ok";
}

// The spot of a child in room _loc (static rooms only), or undefined. _cradle: the cradle spot of this room for it, or undefined.
// A baby, a child at home, the rule off: at the cradle. Else at its place, if that is here.
function mt_kl_spot(_k, _loc, _on, _cradle) {
    var _p = _k[$ "pl"];
    if (!_on || (_k[$ "s"] ?? 0) < 1 || !is_struct(_p) || _p.m == "home") { return _cradle; }
    return (_p.l == _loc) ? { x: _p.x, y: _p.y } : undefined;
}

// The joiner's copy of the host's poses, or undefined when they are not for her room. -> { key: [x, y, card, an, carried item id] }
function mt_kl_read(_kl, _loc, _di) {
    if (!is_struct(_kl) || _kl[$ "l"] != _loc || _kl[$ "d"] != _di || !is_array(_kl[$ "c"]) || array_length(_kl.c) > MT_KIDS_LIST_MAX) { return undefined; }
    var _o = {};
    for (var _i = 0; _i < array_length(_kl.c); _i++) {
        var _r = _kl.c[_i];
        if (!is_array(_r) || array_length(_r) < 5 || !mt_kids_str(_r[0], 64) || !mt_kl_num(_r[1]) || !mt_kl_num(_r[2])
            || !mt_kg_int(_r[3], 0, 3) || !array_contains(mt_kl_anims(), _r[4])) { continue; }
        var _it = (array_length(_r) > 5 && is_string(_r[5]) && string_length(_r[5]) <= 64) ? _r[5] : ""; // what it carries (MpKidsFind.gml)
        _o[$ _r[0]] = [_r[1], _r[2], _r[3], _r[4], _it];
    }
    return _o;
}

// ---------------------------------------------------------------- host: places and looks

function mt_kl_on() { return mt_rule("kids_grow") != false; }

// Where a parent is: { l, d, x, y } (d: dyn index, -1 static), or undefined (not here, no partner, not a parent).
function mt_kl_parent_at(_who) {
    if (_who == string(ARI.name)) { return instance_exists(obj_ari) ? { l: CURRENT_LOCATION_ID, d: CURRENT_DYN_INDEX ?? -1, x: obj_ari.x, y: obj_ari.y } : undefined; }
    var _p = global.mp_partner;
    if (_who != mt_partner_name() || !is_struct(_p) || !mp_partner_connected() || !is_array(_p[$ "path"]) || array_length(_p.path) == 0) { return undefined; }
    var _s = _p.path[array_length(_p.path) - 1];
    if (!is_array(_s) && !is_struct(_s)) { return undefined; }
    var _x = is_array(_s) ? _s[1] : _s[$ "x"], _y = is_array(_s) ? _s[2] : _s[$ "y"];
    if (!mt_kl_num(_x) || !mt_kl_num(_y) || !is_real(_p[$ "location_id"])) { return undefined; }
    return { l: _p.location_id, d: _p[$ "di"] ?? -1, x: _x, y: _y };
}

// Host, each kids poll: a new day sends everyone home; a child from toddler on gets its look; a follower whose parent went to another
// static room goes there (its instance here ends, the spawn step makes it there when the host is there).
function mt_kl_host_poll() {
    var _l = global.mt_kids.l, _today = mt_kg_today();
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _k = _l[_i];
        if (is_struct(_k[$ "pl"]) && _k[$ "pd"] != _today) { _k.pl = undefined; }
        _k.pd = _today;
        if ((_k[$ "s"] ?? 0) >= 1 && _k[$ "ap"] == undefined) { _k.ap = mt_kl_look_of(_k); }
        var _p = _k[$ "pl"];
        if (!is_struct(_p) || _p.m != "follow") { continue; }
        var _at = mt_kl_parent_at(_p.f);
        if (_at != undefined && _at.d == -1 && _at.l != _p.l) { _k.pl = { l: _at.l, x: _at.x, y: _at.y, m: "follow", f: _p.f, ax: _at.x, ay: _at.y }; }
    }
}

// The look of a child from its parents' wardrobes (both, or the one that is here); undefined when none is known.
function mt_kl_look_of(_k) {
    var _mine = ARI.animation_assets().serialize(), _a = undefined, _b = undefined;
    if (array_contains(_k.pa, string(ARI.name))) { _a = _mine; }
    var _p = global.mp_partner;
    if (array_contains(_k.pa, mt_partner_name()) && is_struct(_p)) { _b = mt_kl_ap_clean(_p[$ "appearance"]); }
    if (array_length(_k.pa) == 2 && (_a == undefined || _b == undefined)) { return undefined; } // both parents' look or none yet (asked again next poll)
    if (_a == undefined) { _a = _b ?? _mine; } // a villager's child: one parent's look, mixed with itself
    if (_b == undefined) { _b = _a; }
    return mt_kl_mix(_a, _b, mt_looks_slot_any, mt_kl_seed(_k.k));
}

// ---------------------------------------------------------------- the figure (obj_mt_child)

// Her own parts not installed here become the game's (MpLooks.gml, E5); the body and size of its stage. From the spawn step (each
// kids poll), so a new look or stage is built once.
function mt_kl_par_sync(_o) {
    var _ap = _o.kid[$ "ap"], _cl = _o.kid[$ "cl"], _on = mt_kl_on(), _key = mp_sig_of([_ap, _cl, _o.kid[$ "s"], _on]);
    if (_o.kl_key == _key) { return; }
    _o.kl_key = _key;
    if (!_on || !is_struct(_ap) || (_o.kid[$ "s"] ?? 0) < 1) { _o.par = undefined; return; } // rule off: the picture at the cradle (AP-17)
    var _par = new PlayerAnimationRuntime();
    _par.cardinal = Cardinal.South;
    _par.set_animation(AnimationName.Idle);
    player_animation_assets_deserialize(mt_looks_partner_app(mt_kw_look(_ap, _cl, mt_kw_info_look, mt_kw_clothing()))).apply_to_par(_par); // its chosen clothes over the inherited look
    _par.scale = mt_kl_scale(_o.kid.s);
    _o.par = _par;
    _o.kl_an = AnimationName.Idle;
}

// Pose onto the figure: facing (0 east, 1 north, 2 west, 3 south as the path's "c") and animation.
function mt_kl_pose(_o, _c, _an) {
    _o.kl_c = _c;
    if (_o.par == undefined) { return; }
    var _cards = [Cardinal.East, Cardinal.North, Cardinal.West, Cardinal.South], _card = _cards[clamp(_c, 0, 3)];
    if (_o.par.cardinal != _card) { _o.par.set_cardinal(_card); }
    if (_o.kl_an != _an) { _o.par.set_animation(_an); _o.kl_an = _an; }
    _o.par.animate(instance_exists(obj_ari) ? obj_ari.par_anim_spd : 1);
}

// Facing of a step _dx, _dy (the path's "c").
function mt_kl_card(_dx, _dy, _c) {
    if (abs(_dx) < 0.01 && abs(_dy) < 0.01) { return _c; }
    if (abs(_dx) >= abs(_dy)) { return (_dx > 0) ? 0 : 2; }
    return (_dy > 0) ? 3 : 1;
}

// A path of the game from the child to _tx, _ty as points [x, y], start first; [] when there is none.
// An object's own cells are taken and may give no way in: then the path goes to a free spot _gap px beside it, the next try on each side.
function mt_kl_path(_x, _y, _tx, _ty, _gap = 8) {
    var _r = PATHFINDING.calculate_local_path(_x, _y, _tx, _ty, true), _side = [[_gap, 0], [-_gap, 0], [0, _gap], [0, -_gap]];
    for (var _s = 0; _r == undefined && _s < 4; _s++) { _r = PATHFINDING.calculate_local_path(_x, _y, _tx + _side[_s][0], _ty + _side[_s][1], true); }
    if (_r == undefined) { return []; }
    var _pts = [], _a = _r.output_list.to_array();
    for (var _i = array_length(_a) - 1; _i >= 0; _i--) { array_push(_pts, [_a[_i].x, _a[_i].y]); } // the game keeps [dest .. start] (PathfindingAgent.gml:49 reads last() as the start)
    return _pts;
}

// One frame along the path at speed _v. -> moved
function mt_kl_walk(_o, _v) {
    if (array_length(_o.kl_path) == 0) { return false; }
    var _t = _o.kl_path[0], _dx = _t[0] - _o.x, _dy = _t[1] - _o.y, _d = point_distance(0, 0, _dx, _dy);
    if (_d <= _v) { _o.x = _t[0]; _o.y = _t[1]; array_delete(_o.kl_path, 0, 1); }
    else { _o.x += _dx / _d * _v; _o.y += _dy / _d * _v; }
    _o.kl_c = mt_kl_card(_dx, _dy, _o.kl_c);
    return true;
}

// Hold animation _an for _n frames (picking up, handing over, a task's tool).
function mt_kl_busy(_o, _an, _n) { _o.kl_busy = _n; _o.kl_busy_an = _an; }

// Host, every frame: a held animation, a toddler's find (MpKidsFind.gml), follow the parent or roam around where it was set down;
// its place in the list follows the figure.
function mt_kl_brain(_o) {
    var _k = mt_kc_find(_o.kid.k);
    var _p = (_k == undefined) ? undefined : _k[$ "pl"];
    if (!is_struct(_p) || _p.m == "home" || !mt_kl_on()) { mt_kl_pose(_o, _o.kl_c, AnimationName.Idle); return; }
    if (_o.kl_busy > 0) { _o.kl_busy -= 1; mt_kl_pose(_o, _o.kl_c, _o.kl_busy_an); return; }
    _o.kl_t -= 1;
    var _x0 = _o.x, _y0 = _o.y;
    if ((_p.m == "work" && mt_kt_brain(_o, _k)) || (_p.m == "wander" && _k.s == 1 && mt_kf_brain(_o, _k))) {
        mt_kl_pose(_o, _o.kl_c, (_o.x != _x0 || _o.y != _y0) ? AnimationName.Walk : AnimationName.Idle);
        _p.x = _o.x;
        _p.y = _o.y;
        return;
    }
    if (_p.m == "work") { // between targets (MpKidsTask.gml)
        mt_kl_pose(_o, _o.kl_c, AnimationName.Idle);
        if (is_struct(_k[$ "pl"])) { _p.x = _o.x; _p.y = _o.y; }
        return;
    }
    if (_p.m == "follow") {
        var _at = mt_kl_parent_at(_p.f);
        var _far = _at != undefined && _at.l == CURRENT_LOCATION_ID && point_distance(_o.x, _o.y, _at.x, _at.y) > MT_KL_NEAR;
        if (!_far) { _o.kl_path = []; } else if (_o.kl_t <= 0) { _o.kl_path = mt_kl_path(_o.x, _o.y, _at.x, _at.y); _o.kl_t = MT_KL_REPATH; }
    } else if (array_length(_o.kl_path) == 0 && _o.kl_t <= 0) {
        _o.kl_path = mt_kl_path(_o.x, _o.y, _p.ax + irandom_range(-MT_KL_ROAM, MT_KL_ROAM), _p.ay + irandom_range(-MT_KL_ROAM, MT_KL_ROAM));
        _o.kl_t = irandom_range(120, 300);
    }
    var _moved = mt_kl_walk(_o, mt_kl_speed(_k.s));
    mt_kl_pose(_o, _o.kl_c, _moved ? AnimationName.Walk : AnimationName.Idle);
    _p.x = _o.x;
    _p.y = _o.y;
}

// Joiner, every frame: to the host's pose of it, or stand.
function mt_kl_chase(_o) {
    var _r = global.mt_kl.in[$ _o.kid.k];
    if (_r == undefined) { mt_kl_pose(_o, _o.kl_c, AnimationName.Idle); return; }
    var _dx = _r[0] - _o.x, _dy = _r[1] - _o.y, _d = point_distance(0, 0, _dx, _dy), _v = max(1.5, _d / 8);
    if (_d > 160) { _o.x = _r[0]; _o.y = _r[1]; } // far off (a new room, a lost write): there at once
    else if (_d > _v) { _o.x += _dx / _d * _v; _o.y += _dy / _d * _v; }
    else { _o.x = _r[0]; _o.y = _r[1]; }
    mt_kl_pose(_o, _r[2], _r[3]);
}

function mt_kl_step(_o) {
    if (mp_is_host()) { mt_kl_brain(_o); } else { mt_kl_chase(_o); }
    _o.depth = get_instance_depth(_o.y);
}

// ---------------------------------------------------------------- out.json "kl"

// Host: the poses of the children in his room, fresh every MT_KL_MS; undefined when none.
function mt_kl_out() {
    var _k = global.mt_kl, _now = current_time();
    if (!mp_is_host() || instance_number(obj_mt_child) == 0) { _k.out = undefined; return undefined; }
    if (_k.at != undefined && _now >= _k.at && _now - _k.at < MT_KL_MS) { return _k.out; }
    _k.at = _now;
    var _c = [];
    for (var _i = 0; _i < instance_number(obj_mt_child); _i++) {
        var _o = instance_find(obj_mt_child, _i);
        array_push(_c, [_o.kid.k, round(_o.x * 4) / 4, round(_o.y * 4) / 4, _o.kl_c, _o.kl_an, mt_kf_shown(_o.kid)]);
    }
    _k.out = { t: _now, l: CURRENT_LOCATION_ID, d: CURRENT_DYN_INDEX ?? -1, c: _c };
    return _k.out;
}

// For the write's sig (MpManager.gml mp_write_state): with children in the host's room a write every MT_KL_MS (mt_kl_out runs in
// that write, so its own time would come one write late).
function mt_kl_sig() { var _t = current_time(), _ms = MT_KL_MS; return (mp_is_host() && instance_number(obj_mt_child) > 0) ? _t div _ms : 0; }

// Joiner, every kids tick: the host's poses for her room.
function mt_kl_take() {
    var _p = global.mp_partner;
    var _kl = is_struct(_p) ? _p[$ "kl"] : undefined;
    var _t = is_struct(_kl) ? _kl[$ "t"] : undefined;
    if (_t == global.mt_kl.int) { return; }
    global.mt_kl.int = _t;
    global.mt_kl.in = mt_kl_read(_kl, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX ?? -1) ?? {};
}

// ---------------------------------------------------------------- come along, play here

// Throw with an empty hand at a child from toddler on: "come" when it does not follow us, else "stay".
function mt_kl_order_kind(_kid) {
    var _p = _kid[$ "pl"];
    return (is_struct(_p) && _p.m == "follow" && _p.f == string(ARI.name)) ? "stay" : "come";
}

function mt_kl_can_order(_kid) {
    return mt_kl_on() && (_kid[$ "s"] ?? 0) >= 1 && ARI.held_item() == undefined && (CURRENT_DYN_INDEX == undefined);
}
