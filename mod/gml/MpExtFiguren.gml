// Figure kit: the villagers of the package from ONE table (fiddle/mt_ext/figuren.toml); the mod knows no figure, point or conversation name.
//   table     ids (order), walk_min, then one key per figure: name, sprite, ort, plan, geliebt / gemocht / ungeliebt, herzen (false = no hearts, no gifts), standard (talk when no tier fits).
//             Optional top-level numbers: stufe2 (20), stufe4 (40), max_punkte (100), punkte_gespraech (10), punkte_geliebt (30), punkte_gemocht (20), punkte_neutral (10),
//             punkte_ungeliebt (0), text_herzen ("{name} {hp}/{max} (+{pts})"), ersatz (the game sprite shown while a figure has no sprites of its own).
//   look      own sprites + portrait per figure (mod/animations/NPCs/<Dir>/spr_npc_<sprite>_*), or the sprite set of a game villager; the dialogue.speaker filter swaps name and portrait
//   place     position = pure function of the game clock (daily plan, straight legs, walk_min minutes after each plan hour): a and b agree without messages.
//             A plan row may name another ort: the figure is in the location of its current row, and while it walks from one location to another it is not seen at all.
//   talk      T2 conversation <praefix><fid>_talk_<tier> per figure and heart tier (h0 / h2 / h4), 3 answers; the answer is kept as a fact
//   hearts    PER PLAYER: facts <praefix><fid>_hp_<h|j> (h = host or solo, j = joiner), 10 points = 1 heart, cap max_punkte; the partner's value is readable too
//   gift      Throw on the figure: points by liking; once a day and player; flags hold the DAY NUMBER (total_days()), never a bool; conversation <praefix>gift_<kind>
// Limits (kept on purpose): one neutral portrait for every mood, the voice stays the stand-in speaker's.
#macro MPG_POLL    10
#macro obj_mt_figur object("obj_mt_figur")

global.mp_exfg = global[$ "mp_exfg"] ?? { tab: undefined, pts: {}, sprs: {}, err: [], bad: {}, f: 0, hooked: false, labreg: false, talk: undefined, last: undefined, face: undefined };

function mp_exfg_log(_what, _e = undefined) {
    var _s = "[MT] exfg: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_exfg.err) < 8 { array_push(global.mp_exfg.err, _s); }
}

function mp_exfg_tab() {
    var _x = global.mp_exfg;
    if _x.tab == undefined { _x.tab = mp_ext_tab("figuren"); }
    return _x.tab ?? { ids: [], walk_min: 30 };
}

function mp_exfg_ids() { return mp_ext_arr(mp_exfg_tab()[$ "ids"]); }
function mp_exfg_num(_k, _d) { return mp_exfg_tab()[$ _k] ?? _d; }
function mp_exfg_fig(_fid) { return (_fid == undefined || _fid == "") ? undefined : mp_exfg_tab()[$ _fid]; }
function mp_exfg_home(_f) { return string(_f[$ "ort"] ?? mp_ext_home()); }
function mp_exfg_plan(_f) { return mp_ext_arr(_f.plan); }
function mp_exfg_row_home(_f, _row) { return string(_row[$ "ort"] ?? mp_exfg_home(_f)); }

function mp_exfg_fact(_n, _d = 0) { var _v = T2R.read(_n); return (_v == undefined || _v == false) ? _d : _v; }

// ---------------------------------------------------------------- place: a pure function of the clock

// Game position of a point of a location of the package (cached; only readable while that location is loaded).
function mp_exfg_pt(_n, _ort = mp_ext_home()) {
    var _c = global.mp_exfg.pts, _k = _ort + "/" + _n, _p = _c[$ _k];
    if _p == undefined {
        var _tp = trellis_point_location_position(_k);
        _p = { x: floor(_tp.pos.x), y: floor(_tp.pos.y) };
        _c[$ _k] = _p;
    }
    return _p;
}

function mp_exfg_now() { return CLOCK.time / 60; } // minutes since 0:00; the day runs 6:00 to 26:00 without a wrap

// {x, y, dir, moving, hidden, at, ort} of a figure at a game minute. Entry = last plan row whose hour has begun; the first walk_min minutes of it are the walk from the row before.
// Points are only readable while their location is loaded, so a figure whose row lies elsewhere is only told apart by ort (hidden, no position): nobody asks where it stands.
function mp_exfg_state(_f, _min) {
    var _pl = mp_exfg_plan(_f), _n = array_length(_pl), _i = -1, _wm = mp_exfg_tab().walk_min;
    for (var _k = 0; _k < _n; _k++) { if _pl[_k].ab * 60 <= _min { _i = _k; } }
    var _cur = _pl[max(_i, 0)], _o = mp_exfg_row_home(_f, _cur);
    var _r = { x: 0, y: 0, dir: "south", moving: false, hidden: (_cur[$ "innen"] == true), at: _cur.punkt, ort: _o };
    var _here = string_to_location_id(_o) == CURRENT_LOCATION_ID;
    var _walk = _i >= 0 && _min - _cur.ab * 60 < _wm, _prev = _pl[(max(_i, 0) + _n - 1) mod _n];
    if _walk && mp_exfg_row_home(_f, _prev) != _o { _r.hidden = true; return _r; }   // from one location to the other: gone at the door, there at the end
    if !_here { _r.hidden = true; return _r; }
    var _to = mp_exfg_pt(_cur.punkt, _o);
    _r.x = _to.x; _r.y = _to.y;
    if !_walk { return _r; }
    var _v = [mp_exfg_pt(_prev.punkt, _o)], _wp = mp_ext_list(_cur[$ "weg"]), _len = 0;
    for (var _k = 0; _k < array_length(_wp); _k++) { array_push(_v, mp_exfg_pt(_wp[_k], _o)); }
    array_push(_v, _to);
    for (var _k = 1; _k < array_length(_v); _k++) { _len += point_distance(_v[_k - 1].x, _v[_k - 1].y, _v[_k].x, _v[_k].y); }
    if _len < 1 { return _r; }
    var _d = _len * (_min - _cur.ab * 60) / _wm;
    for (var _k = 1; _k < array_length(_v); _k++) {
        var _a = _v[_k - 1], _b = _v[_k], _l = point_distance(_a.x, _a.y, _b.x, _b.y);
        if _d > _l && _k < array_length(_v) - 1 { _d -= _l; continue; }
        var _t = (_l > 0) ? clamp(_d / _l, 0, 1) : 1;
        _r.x = floor(lerp(_a.x, _b.x, _t)); _r.y = floor(lerp(_a.y, _b.y, _t));
        _r.dir = (abs(_b.x - _a.x) >= abs(_b.y - _a.y)) ? ((_b.x >= _a.x) ? "east" : "west") : ((_b.y >= _a.y) ? "south" : "north");
        break;
    }
    _r.moving = true; _r.hidden = false; _r.at = "weg";
    return _r;
}

// ---------------------------------------------------------------- looks

function mp_exfg_asset(_name) {
    var _s = undefined;
    try { _s = string_to_asset(_name); } catch (_e) { _s = undefined; }
    return (_s == -1) ? undefined : _s;
}

function mp_exfg_sprite(_f, _kind, _dir) {
    var _c = global.mp_exfg.sprs, _k = _f.sprite + "_" + _kind + "_" + _dir, _s = _c[$ _k];
    if _s == undefined {
        _s = mp_exfg_asset("spr_npc_" + _k);
        if _s == undefined { _s = mp_exfg_asset(string(mp_exfg_num("ersatz", "spr_npc_seridia_priestess_idle_south"))) ?? spr_npc_mask; } // stand-in while the own sprites are missing
        _c[$ _k] = _s;
    }
    return _s;
}

// dialogue.speaker filter: during our conversations the stand-in speaker shows the figure's name and own portrait.
function mp_exfg_speaker(_sp, _ctx) {
    try {
        var _x = global.mp_exfg;
        if _sp == undefined || _x.talk == undefined || string_pos(mp_ext_prefix(), string(_ctx[$ "conversation_name"] ?? "")) == 0 { return undefined; }
        _x.last = _x.talk.fid;
        _sp.name_key = function() { return local_wrap(mp_exfg_fig(global.mp_exfg.last).name); };
        if mp_exfg_asset("spr_portrait_" + mp_exfg_fig(_x.last).sprite + "_neutral") != undefined {
            _sp.portrait_assets = function() { return { sprite: mp_exfg_asset("spr_portrait_" + mp_exfg_fig(global.mp_exfg.last).sprite + "_neutral"), override_sound: undefined, baby: undefined, effect: undefined }; };
        }
        return _sp;
    } catch (_e) { mp_exfg_log("speaker", _e); return undefined; }
}

// ---------------------------------------------------------------- hearts (per player) and talk

function mp_exfg_sfx() { return (mt_role() == "join") ? "j" : "h"; }
function mp_exfg_k(_fid, _what, _s = mp_exfg_sfx()) { return mp_ext_prefix() + _fid + "_" + _what + "_" + _s; }
function mp_exfg_hp(_fid, _s = mp_exfg_sfx()) { return mp_exfg_fact(mp_exfg_k(_fid, "hp", _s)); }
function mp_exfg_tier(_hp) { return (_hp >= mp_exfg_num("stufe4", 40)) ? "h4" : ((_hp >= mp_exfg_num("stufe2", 20)) ? "h2" : "h0"); }
function mp_exfg_hearts(_fid) { return mp_exfg_fig(_fid)[$ "herzen"] != false; }

function mp_exfg_hp_add(_fid, _pts) {
    var _h = min(mp_exfg_num("max_punkte", 100), mp_exfg_hp(_fid) + _pts);
    T2R.write(mp_exfg_k(_fid, "hp"), _h);
    return _h;
}

function mp_exfg_note(_fid, _pts) {
    try {
        var _t = string(mp_exfg_num("text_herzen", "{name} {hp}/{max} (+{pts})"));
        _t = string_replace_all(_t, "{name}", string(mp_exfg_fig(_fid).name)); _t = string_replace_all(_t, "{hp}", string(mp_exfg_hp(_fid)));
        _t = string_replace_all(_t, "{max}", string(mp_exfg_num("max_punkte", 100))); _t = string_replace_all(_t, "{pts}", string(_pts));
        create_notification(ANCHOR.wrap_for_local(_t));
    } catch (_e) { mp_exfg_log("notify", _e); }
}

function mp_exfg_conv(_key, _cb) {
    var _path = T2R.exact_gameplay_conversation(_key);
    if _path == undefined { mp_exfg_log("no conversation " + _key); global.mp_exfg.talk = undefined; return undefined; }
    return play_conversation(NpcId.Adeline, _path, _cb);
}

function mp_exfg_face(_inst) {
    if _inst != undefined && instance_exists(_inst) { obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, _inst.x, _inst.y)); }
    obj_ari.set_idle_simple();
}

// The first talk rule (figuren.toml, regeln) whose condition holds, or undefined.
function mp_exfg_rule(_fid) {
    var _r = mp_ext_arr(mp_exfg_fig(_fid)[$ "regeln"]);
    for (var _i = 0; _i < array_length(_r); _i++) { if mp_ext_cond(_r[_i][$ "wenn"]) { return _r[_i]; } }
    return undefined;
}

function mp_exfg_talk(_fid, _inst = undefined) {
    try { return mp_exfg_talk1(_fid, _inst); } catch (_e) { global.mp_exfg.talk = undefined; mp_ext_bad_note("talk " + string(_fid), _e); return "bad table"; }
}

function mp_exfg_talk1(_fid, _inst = undefined) {
    if !ari_can_talk() || global.mp_exfg.talk != undefined { return "cannot"; }
    mp_exfg_face(_inst);
    var _f = mp_exfg_fig(_fid), _rule = mp_exfg_rule(_fid), _pre = mp_exs_talk_pre(_fid);
    var _fall = mp_exfg_hearts(_fid) ? (mp_ext_prefix() + _fid + "_talk_" + mp_exfg_tier(mp_exfg_hp(_fid))) : string(_f[$ "standard"] ?? "");
    var _key = (_rule != undefined && _rule[$ "gespraech"] != undefined) ? string(_rule.gespraech) : _fall; // a story rule wins over the heart-tier talk
    global.mp_exfg.talk = { fid: _fid, key: _key, rule: _rule, pre: _pre };
    mp_exfg_conv(_key, function(_d) {
        var _t = global.mp_exfg.talk, _fid = _t.fid, _pts = 0;
        global.mp_exfg.talk = undefined;
        try { mp_exfg_after_talk(_d, _t, _fid); } catch (_e) { mp_ext_bad_note("after talk " + string(_fid), _e); }
    });
    return _key;
}

function mp_exfg_after_talk(_d, _t, _fid) {
    var _pts = 0;
    {
        if _d.conversation_name != undefined && _d.prompt_index_selected != undefined { T2R.write(mp_exfg_k(_fid, "choice"), _d.prompt_index_selected + 1); }
        if mp_exfg_hearts(_fid) {
            if mp_exfg_fact(mp_exfg_k(_fid, "td"), -1) != total_days() { // the first talk of a day counts
                T2R.write(mp_exfg_k(_fid, "td"), total_days());
                _pts = mp_exfg_num("punkte_gespraech", 10); mp_exfg_hp_add(_fid, _pts);
            }
            mp_exfg_note(_fid, _pts);
        }
        try { mp_exs_after_talk(_fid, _t.rule, _t.pre); } catch (_e) { mp_exfg_log("story", _e); }
    }
}

// ---------------------------------------------------------------- gifts

// {kind, pts} of an item for a figure: the three lists of the table, everything else is neutral.
function mp_exfg_taste(_f, _item) {
    if array_contains(_f[$ "geliebt"] ?? [], _item) { return { kind: "loved", pts: mp_exfg_num("punkte_geliebt", 30) }; }
    if array_contains(_f[$ "gemocht"] ?? [], _item) { return { kind: "liked", pts: mp_exfg_num("punkte_gemocht", 20) }; }
    if array_contains(_f[$ "ungeliebt"] ?? [], _item) { return { kind: "disliked", pts: mp_exfg_num("punkte_ungeliebt", 0) }; }
    return { kind: "neutral", pts: mp_exfg_num("punkte_neutral", 10) };
}

function mp_exfg_can_gift(_fid) {
    if !mp_exfg_hearts(_fid) || !ari_can_talk() || global.mp_exfg.talk != undefined || mp_exfg_fact(mp_exfg_k(_fid, "gd"), -1) == total_days() { return false; }
    var _h = ARI.held_item();
    return _h != undefined && _h.prototype.giftable;
}

function mp_exfg_gift(_fid, _inst = undefined) {
    if !mp_exfg_can_gift(_fid) { return "no"; }
    var _it = ARI.inventory.slot(ARI.held_item_index).pop();
    var _nm = item_id_to_string(_it.prototype.item_id), _t = mp_exfg_taste(mp_exfg_fig(_fid), _nm);
    T2R.write(mp_exfg_k(_fid, "gd"), total_days());
    mp_exfg_hp_add(_fid, _t.pts);
    mp_exfg_log("gift " + _fid + " " + _nm + " " + _t.kind + " +" + string(_t.pts));
    mp_exfg_face(_inst);
    global.mp_exfg.talk = { fid: _fid, pts: _t.pts };
    mp_exfg_conv(mp_ext_prefix() + "gift_" + _t.kind, function(_d) {
        var _p = global.mp_exfg.talk.pts, _fid = global.mp_exfg.talk.fid;
        global.mp_exfg.talk = undefined;
        mp_exfg_note(_fid, _p);
    });
    return { item: _nm, kind: _t.kind, pts: _t.pts };
}

// ---------------------------------------------------------------- spawn / despawn (polled)

function mp_exfg_inst(_fid) {
    for (var _i = 0; _i < instance_number(obj_mt_figur); _i++) { var _o = instance_find(obj_mt_figur, _i); if _o.fid == _fid { return _o; } }
    return undefined;
}

// A figure whose table row cannot be used (no plan, a row without "ab" or "punkt", a point the location lacks) is switched off: its instance goes, the others carry on, nothing is logged every frame.
function mp_exfg_off(_fid, _e) {
    global.mp_exfg.bad[$ _fid] = true;
    var _o = mp_exfg_inst(_fid);
    if _o != undefined { instance_destroy(_o); }
    mp_exfg_log("figure " + string(_fid) + " switched off", _e);
}

// In the location of its current plan row each figure that is not inside its house has exactly one instance; hidden ones are destroyed (vanilla villagers do the same).
function mp_exfg_spawn_step() {
    var _ids = mp_exfg_ids();
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _fid = _ids[_i];
        if global.mp_exfg.bad[$ _fid] { continue; }
        try {
            var _s = mp_exfg_state(mp_exfg_fig(_fid), mp_exfg_now()), _o = mp_exfg_inst(_fid);
            if _o == undefined && !_s.hidden {
                _o = instance_create_layer(_s.x, _s.y, "Instances", obj_mt_figur);
                _o.fid = _fid;
                mp_exfg_log("placed " + _fid);
            } else if _o != undefined && _s.hidden && global.mp_exfg.talk == undefined { instance_destroy(_o); }
        } catch (_e) { mp_exfg_off(_fid, _e); }
    }
}

function mp_exfg_tick() {
    var _x = global.mp_exfg;
    if MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mp_exfg_lab_register(); }
    if !_x.hooked { _x.hooked = true; try { mmapi_filter("dialogue.speaker", mp_exfg_speaker); } catch (_e) { mp_exfg_log("hook", _e); } }
    if ++_x.f % MPG_POLL != 0 { return; }
    try { mp_exfg_spawn_step(); } catch (_e) { mp_exfg_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

// ops: status | pos <hour, e.g. 10.5> | day <step_min> | tp <fid> [dx, default -20] | talk <fid> | gift <fid> | hp <fid> <points> | hold <item> | near <fid> | reset
function mp_lab_exfg(_op = "status", _a = undefined, _b = undefined) {
    var _x = global.mp_exfg, _r = undefined, _ids = mp_exfg_ids(), _o = {};
    try {
        if _op == "talk" { _r = mp_exfg_talk(_a, mp_exfg_inst(_a)); }
        if _op == "gift" { _r = mp_exfg_gift(_a, mp_exfg_inst(_a)); }
        if _op == "hp" { T2R.write(mp_exfg_k(_a, "hp"), _b); }
        if _op == "tp" {
            var _ti = mp_exfg_inst(_a), _ts = mp_exfg_state(mp_exfg_fig(_a), mp_exfg_now());
            var _dx = _b ?? -20;
            obj_ari.x = ((_ti != undefined) ? _ti.x : _ts.x) + _dx; obj_ari.y = ((_ti != undefined) ? _ti.y : _ts.y) + 2;
            obj_ari.face_dir((_dx < 0) ? 0 : 180);
        }
        if _op == "hold" {   // swap the first stack of item _a into hotbar slot 10 (key 0); the lab presses the key
            _r = "none";
            for (var _k = 10; _k < 30; _k++) {
                var _sl = ARI.inventory.slot(_k);
                if _sl.item != undefined && item_id_to_string(_sl.item.prototype.item_id) == _a { _sl.swap(ARI.inventory.slot(9)); _r = "slot " + string(_k); break; }
            }
        }
        if _op == "near" {
            var _sel = find_nearest_interactable(obj_ari.collision_list, obj_ari), _bi = mp_exfg_inst(_a);
            _r = { sel: (_sel == undefined) ? "none" : object_get_name(_sel.object_index), n: INTERACTABLES.count(), mr: obj_ari.interact_max_radius, rad: obj_ari.interact_detection_radius, nud: obj_ari.interact_nudge_distance, card: obj_ari.cardinal };
            if _bi != undefined { _r.bb = [_bi.bbox_left, _bi.bbox_top, _bi.bbox_right, _bi.bbox_bottom, _bi.x, _bi.y, _bi.mask_index, obj_ari.x, obj_ari.y, _bi.has_potential_interactions()]; }
        }
        if _op == "pos" {
            _r = {};
            for (var _k = 0; _k < array_length(_ids); _k++) { var _t = mp_exfg_state(mp_exfg_fig(_ids[_k]), _a * 60); _r[$ _ids[_k]] = string(_t.x) + "," + string(_t.y) + (_t.hidden ? " H" : "") + " " + _t.dir; }
        }
        if _op == "day" {
            _r = [];
            for (var _m = 360; _m <= 1560; _m += max(1, _a ?? 60)) {
                var _line = string(_m);
                for (var _k = 0; _k < array_length(_ids); _k++) { var _t = mp_exfg_state(mp_exfg_fig(_ids[_k]), _m); _line += " " + _ids[_k] + "=" + string(_t.x) + "," + string(_t.y) + (_t.hidden ? "H" : ""); }
                array_push(_r, _line);
            }
        }
        if _op == "reset" {
            var _wh = ["hp", "td", "gd", "choice"], _su = ["h", "j"];
            for (var _k = 0; _k < array_length(_ids); _k++) { for (var _w = 0; _w < 4; _w++) { for (var _u = 0; _u < 2; _u++) { T2R.write(mp_exfg_k(_ids[_k], _wh[_w], _su[_u]), false); } } }
        }
    } catch (_e) { _r = string(_e); }
    for (var _k = 0; _k < array_length(_ids); _k++) {
        var _fid = _ids[_k], _i = mp_exfg_inst(_fid), _s2 = undefined;
        try { _s2 = mp_exfg_state(mp_exfg_fig(_fid), mp_exfg_now()); } catch (_e) { _s2 = undefined; }
        _o[$ _fid] = {
            n: array_length(mp_exfg_plan(mp_exfg_fig(_fid))), inst: (_i != undefined), ix: (_i != undefined) ? round(_i.x) : -1, iy: (_i != undefined) ? round(_i.y) : -1,
            sx: (_s2 != undefined) ? _s2.x : -1, sy: (_s2 != undefined) ? _s2.y : -1, hidden: (_s2 != undefined) ? _s2.hidden : "?", dir: (_s2 != undefined) ? _s2.dir : "?",
            spr: (_i != undefined) ? string(_i.sprite_index) : "", own: (mp_exfg_asset("spr_npc_" + mp_exfg_fig(_fid).sprite + "_idle_south") != undefined) && (mp_exfg_asset("spr_portrait_" + mp_exfg_fig(_fid).sprite + "_neutral") != undefined),
            hp_h: mp_exfg_hp(_fid, "h"), hp_j: mp_exfg_hp(_fid, "j"), td_h: mp_exfg_fact(mp_exfg_k(_fid, "td", "h"), -1), td_j: mp_exfg_fact(mp_exfg_k(_fid, "td", "j"), -1),
            gd_h: mp_exfg_fact(mp_exfg_k(_fid, "gd", "h"), -1), gd_j: mp_exfg_fact(mp_exfg_k(_fid, "gd", "j"), -1),
            ch_h: mp_exfg_fact(mp_exfg_k(_fid, "choice", "h")), ch_j: mp_exfg_fact(mp_exfg_k(_fid, "choice", "j")),
        };
    }
    return { r: _r, err: _x.err, role: mt_role(), sfx: mp_exfg_sfx(), day: total_days(), clock: CLOCK.time, min: mp_exfg_now(), figs: instance_number(obj_mt_figur), ids: array_length(_ids), talk: _x.talk, at_area: (CURRENT_LOCATION_ID == string_to_location_id(mp_ext_home())), f: _o,
             ax: round(obj_ari.x), ay: round(obj_ari.y) };
}

function mp_exfg_lab_register() {
    mmapi_debug_register_fn("mp_lab_exfg", mp_lab_exfg, { description: "figure kit: status / pos <hour> / day <step_min> / tp / talk / gift <fid> / hp <fid> <n> / reset" });
}
