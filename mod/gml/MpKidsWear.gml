// AP-41 change clothes, the pure part (the game side: MpKidsWearUi.gml). Either parent chooses the clothing of a farm child; the host
// checks and keeps it in the child's field cl { v: 1, a: [{ name, lut_index } ..8] }, an overlay on the inherited look "ap" (which is never
// changed, so the clothes can go again and a look made anew loses nothing). No cl: the child wears what it inherited.
// "Clothing" is the wardrobe slots face gear, head gear, top, back, bottom and feet (clothing: array of the game's ParUiSlot values).
// _info(name) -> { slot, locks, colors } of a wardrobe part from the game's database, or undefined (glue: MpKidsWearUi.gml mt_kw_info):
// slot: its wardrobe slot, locks: the slots it takes (get_slot_locks_for_asset), colors: the width of its colour sprite or undefined.

#macro MT_KW_MAX    8                  // parts at most
#macro MT_KW_MODEST "underwear_shorts" // the game puts it on itself when nothing covers the legs (CustomizationMenu.gml ensure_modesty)

// ---------------------------------------------------------------- pure

// The cl of a saved or sent child, or undefined when it is not one (the child stays, only its clothes go).
function mt_kw_clean(_c) {
    if (!is_struct(_c) || _c[$ "v"] != 1 || !is_array(_c[$ "a"]) || array_length(_c.a) > MT_KW_MAX) { return undefined; }
    var _a = [];
    for (var _i = 0; _i < array_length(_c.a); _i++) {
        var _x = _c.a[_i];
        if (!is_struct(_x) || !mt_kids_str(_x[$ "name"], 64) || !mt_kg_int(_x[$ "lut_index"], 0, 1000)) { return undefined; }
        array_push(_a, { name: _x.name, lut_index: _x.lut_index });
    }
    return { v: 1, a: _a };
}

// The look to draw: the inherited look _ap with its clothing parts replaced by the chosen ones (_cl, or undefined: as inherited). A
// non-clothing part of _ap stays, unless a chosen part takes its place (a hat takes the hair's).
function mt_kw_look(_ap, _cl, _info, _clothing) {
    if (!is_struct(_cl)) { return _ap; }
    var _taken = [], _out = [];
    for (var _i = 0; _i < array_length(_cl.a); _i++) {
        var _n = _info(_cl.a[_i].name);
        if (_n == undefined) { continue; }
        array_push(_taken, _n.slot);
        for (var _j = 0; _j < array_length(_n.locks); _j++) { array_push(_taken, _n.locks[_j]); }
    }
    for (var _k = 0; _k < array_length(_ap.assets); _k++) {
        var _x = _ap.assets[_k], _m = _info(_x.name);
        if (_m != undefined && (array_contains(_clothing, _m.slot) || array_contains(_taken, _m.slot))) { continue; }
        array_push(_out, { name: _x.name, lut_index: _x.lut_index });
    }
    for (var _l = 0; _l < array_length(_cl.a); _l++) { array_push(_out, { name: _cl.a[_l].name, lut_index: _cl.a[_l].lut_index }); }
    return { assets: _out, skin_tone: _ap.skin_tone, eyes: _ap.eyes };
}

// The clothing parts of a serialized look _ser (the wardrobe's result) as [{ name, lut_index }].
function mt_kw_pick(_ser, _info, _clothing) {
    var _out = [];
    for (var _i = 0; _i < array_length(_ser.assets); _i++) {
        var _x = _ser.assets[_i], _n = _info(_x.name);
        if (_n != undefined && array_contains(_clothing, _n.slot)) { array_push(_out, { name: _x.name, lut_index: _x.lut_index }); }
    }
    return _out;
}

function mt_kw_has_part(_list, _p) {
    for (var _i = 0; _i < array_length(_list); _i++) { if (_list[_i].name == _p.name && _list[_i].lut_index == _p.lut_index) { return true; } }
    return false;
}

// The same parts, in any order.
function mt_kw_same(_a, _b) {
    if (array_length(_a) != array_length(_b)) { return false; }
    for (var _i = 0; _i < array_length(_a); _i++) { if (!mt_kw_has_part(_b, _a[_i])) { return false; } }
    return true;
}

// Hugged today by either parent (cd, MpKidsGrow.gml): from then on the hug button of the child changes the clothes.
function mt_kw_hugged(_kid, _today) {
    var _cd = _kid[$ "cd"];
    return is_struct(_cd) && _cd[$ "d"] == _today && _cd[$ "hug"] == 1;
}

// The clothing parts the child wears now.
function mt_kw_worn(_k, _info, _clothing) {
    return is_struct(_k[$ "cl"]) ? _k.cl.a : mt_kw_pick(_k.ap, _info, _clothing);
}

// ---------------------------------------------------------------- host

// Host: child _key gets the clothes _list (what a player's wardrobe or an ask "kcq" brought: untrusted). _has(name): the acting player
// has unlocked that part. Each part is checked against the host's own database, a slot never comes from the ask.
// -> "ok", or why not: "off" (rule), "gone" (no such child), "kind" (a baby, no look yet, or a list that is not clothing), "locked" (a part she lacks)
function mt_kw_decide(_key, _list, _has, _info) {
    if (mt_rule("kids_grow") == false) { return "off"; }
    var _k = mt_kc_find(_key);
    if (_k == undefined) { return "gone"; }
    if ((_k[$ "s"] ?? 0) < 1 || !is_struct(_k[$ "ap"])) { return "kind"; }
    var _cl = mt_kw_clean({ v: 1, a: _list });
    if (_cl == undefined) { return "kind"; }
    var _clothing = mt_kw_clothing(), _worn = mt_kw_worn(_k, _info, _clothing), _taken = [], _need = [];
    for (var _i = 0; _i < array_length(_cl.a); _i++) {
        var _p = _cl.a[_i], _n = _info(_p.name);
        if (_n == undefined || !array_contains(_clothing, _n.slot)) { return "kind"; }
        var _wears = mt_kw_has_part(_worn, _p);
        if (!_wears && !((_n.colors == undefined) ? (_p.lut_index == 1) : (_p.lut_index >= 1 && _p.lut_index < _n.colors))) { return "kind"; }
        var _places = [_n.slot];
        for (var _j = 0; _j < array_length(_n.locks); _j++) { array_push(_places, _n.locks[_j]); }
        for (var _m = 0; _m < array_length(_places); _m++) { if (array_contains(_taken, _places[_m])) { return "kind"; } } // one part per place
        for (var _o = 0; _o < array_length(_places); _o++) { array_push(_taken, _places[_o]); }
        if (!_wears && _p.name != MT_KW_MODEST) { array_push(_need, _p.name); }
    }
    for (var _q = 0; _q < array_length(_need); _q++) { if (!_has(_need[_q])) { return "locked"; } }
    if (mt_kw_same(_cl.a, _worn)) { return "ok"; }
    _k.cl = _cl;
    global.mt_kids.v += 1;
    return "ok";
}
