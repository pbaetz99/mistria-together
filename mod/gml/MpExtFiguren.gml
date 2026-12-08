// Slice 1 AP2: figure kit. Three villagers from ONE table (mod/fiddle/mt_ext/figuren.toml); every text is a placeholder.
//   look      own sprites + portrait per figure (tools/make_figure_sprites.py, mod/animations/NPCs/<Dir>/); the dialogue.speaker filter swaps name and portrait
//   place     position = pure function of the game clock (daily plan, straight legs, walk_min minutes after each plan hour): a and b agree without messages
//   talk      T2 conversation per figure and heart tier (h0 / h2 / h4 from 0 / 20 / 40 points), 3 answers; the answer is kept as a fact
//   hearts    PER PLAYER: facts mt_s1_<fid>_hp_<h|j> (h = host or solo, j = joiner), 10 points = 1 heart, cap 100; the partner's value is readable too
//   gift      Throw on the figure: loved +30, liked +20, other +10, disliked +0 points; once a day and player; flags hold the DAY NUMBER (total_days()), never a bool
// Limits (kept on purpose): one neutral portrait for every mood, the voice stays the stand-in speaker's, no quests here (AP1/AP5).
#macro MPG_POLL    10
#macro MPG_MAXHP   100
#macro obj_mt_figur object("obj_mt_figur")

global.mp_exfg = global[$ "mp_exfg"] ?? { tab: undefined, pts: {}, sprs: {}, err: [], f: 0, hooked: false, labreg: false, talk: undefined, last: undefined, face: undefined };

function mp_exfg_log(_what, _e = undefined) {
    var _s = "[MT] exfg: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined { array_push(global.mp_exfg.err, _s); }
}

function mp_exfg_tab() {
    var _x = global.mp_exfg;
    if _x.tab == undefined { _x.tab = fiddle_get("mt_ext/figuren"); }
    return _x.tab;
}

function mp_exfg_fig(_fid) { return (_fid == undefined || _fid == "") ? undefined : mp_exfg_tab()[$ _fid]; }

function mp_exfg_fact(_n, _d = 0) { var _v = T2R.read(_n); return (_v == undefined || _v == false) ? _d : _v; }

// ---------------------------------------------------------------- place: a pure function of the clock

// Game position of a point of the test area (cached; only readable while the area is loaded).
function mp_exfg_pt(_n) {
    var _c = global.mp_exfg.pts, _p = _c[$ _n];
    if _p == undefined {
        var _tp = trellis_point_location_position(mp_ext_home() + "/" + _n);
        _p = { x: floor(_tp.pos.x), y: floor(_tp.pos.y) };
        _c[$ _n] = _p;
    }
    return _p;
}

function mp_exfg_now() { return CLOCK.time / 60; } // minutes since 0:00; the day runs 6:00 to 26:00 without a wrap

// {x, y, dir, moving, hidden, at} of a figure at a game minute. Entry = last plan row whose hour has begun; the first walk_min minutes of it are the walk from the row before.
function mp_exfg_state(_f, _min) {
    var _pl = _f.plan, _n = array_length(_pl), _i = -1, _wm = mp_exfg_tab().walk_min;
    for (var _k = 0; _k < _n; _k++) { if _pl[_k].ab * 60 <= _min { _i = _k; } }
    var _cur = _pl[max(_i, 0)], _to = mp_exfg_pt(_cur.punkt);
    var _r = { x: _to.x, y: _to.y, dir: "south", moving: false, hidden: (_cur[$ "innen"] == true), at: _cur.punkt };
    if _i < 0 || _min - _cur.ab * 60 >= _wm { return _r; }
    var _v = [mp_exfg_pt(_pl[(_i + _n - 1) mod _n].punkt)], _wp = _cur[$ "weg"] ?? [], _len = 0;
    for (var _k = 0; _k < array_length(_wp); _k++) { array_push(_v, mp_exfg_pt(_wp[_k])); }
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
        if _s == undefined { _s = string_to_asset("spr_npc_seridia_priestess_idle_south"); } // stand-in while the own sprites are missing
        _c[$ _k] = _s;
    }
    return _s;
}

// dialogue.speaker filter: during our conversations the stand-in speaker shows the figure's name and own portrait.
function mp_exfg_speaker(_sp, _ctx) {
    try {
        var _x = global.mp_exfg;
        if _sp == undefined || _x.talk == undefined || string_pos("mt_s1_", string(_ctx[$ "conversation_name"] ?? "")) == 0 { return undefined; }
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
function mp_exfg_k(_fid, _what, _s = mp_exfg_sfx()) { return "mt_s1_" + _fid + "_" + _what + "_" + _s; }
function mp_exfg_hp(_fid, _s = mp_exfg_sfx()) { return mp_exfg_fact(mp_exfg_k(_fid, "hp", _s)); }
function mp_exfg_tier(_hp) { return (_hp >= 40) ? "h4" : ((_hp >= 20) ? "h2" : "h0"); }

function mp_exfg_hp_add(_fid, _pts) {
    var _h = min(MPG_MAXHP, mp_exfg_hp(_fid) + _pts);
    T2R.write(mp_exfg_k(_fid, "hp"), _h);
    return _h;
}

function mp_exfg_note(_fid, _pts) {
    try { create_notification(ANCHOR.wrap_for_local("Placeholder: " + mp_exfg_fig(_fid).name + " " + string(mp_exfg_hp(_fid)) + "/" + string(MPG_MAXHP) + " (+" + string(_pts) + ")")); }
    catch (_e) { mp_exfg_log("notify", _e); }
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

function mp_exfg_talk(_fid, _inst = undefined) {
    if !ari_can_talk() || global.mp_exfg.talk != undefined { return "cannot"; }
    mp_exfg_face(_inst);
    var _key = mp_exs_talk_key(_fid) ?? ("mt_s1_" + _fid + "_talk_" + mp_exfg_tier(mp_exfg_hp(_fid))); // a story conversation wins (MpExtStory.gml)
    global.mp_exfg.talk = { fid: _fid, key: _key };
    mp_exfg_conv(_key, function(_d) {
        var _fid = global.mp_exfg.talk.fid, _k = global.mp_exfg.talk.key, _pts = 0;
        global.mp_exfg.talk = undefined;
        if _d.conversation_name != undefined && _d.prompt_index_selected != undefined { T2R.write(mp_exfg_k(_fid, "choice"), _d.prompt_index_selected + 1); }
        if mp_exfg_fact(mp_exfg_k(_fid, "td"), -1) != total_days() { // the first talk of a day counts
            T2R.write(mp_exfg_k(_fid, "td"), total_days());
            _pts = 10; mp_exfg_hp_add(_fid, _pts);
        }
        mp_exfg_note(_fid, _pts);
        try { mp_exs_after_talk(_fid, _k); } catch (_e) { mp_exfg_log("story", _e); }
    });
    return _key;
}

// ---------------------------------------------------------------- gifts

// {kind, pts} of an item for a figure: the three lists of the table, everything else is neutral.
function mp_exfg_taste(_f, _item) {
    if array_contains(_f.geliebt, _item) { return { kind: "loved", pts: 30 }; }
    if array_contains(_f.gemocht, _item) { return { kind: "liked", pts: 20 }; }
    if array_contains(_f.ungeliebt, _item) { return { kind: "disliked", pts: 0 }; }
    return { kind: "neutral", pts: 10 };
}

function mp_exfg_can_gift(_fid) {
    if !ari_can_talk() || global.mp_exfg.talk != undefined || mp_exfg_fact(mp_exfg_k(_fid, "gd"), -1) == total_days() { return false; }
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
    mp_exfg_conv("mt_s1_gift_" + _t.kind, function(_d) {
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

// In the test area each figure that is not inside its house has exactly one instance; hidden ones are destroyed (vanilla villagers do the same).
function mp_exfg_spawn_step() {
    if CURRENT_LOCATION_ID != string_to_location_id(mp_ext_home()) { return; }
    var _ids = mp_exfg_tab().ids;
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _fid = _ids[_i], _s = mp_exfg_state(mp_exfg_fig(_fid), mp_exfg_now()), _o = mp_exfg_inst(_fid);
        if _o == undefined && !_s.hidden {
            _o = instance_create_layer(_s.x, _s.y, "Instances", obj_mt_figur);
            _o.fid = _fid;
            mp_exfg_log("placed " + _fid);
        } else if _o != undefined && _s.hidden && global.mp_exfg.talk == undefined { instance_destroy(_o); }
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
    var _x = global.mp_exfg, _r = undefined, _ids = mp_exfg_tab().ids, _o = {};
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
            n: array_length(mp_exfg_fig(_fid).plan), inst: (_i != undefined), ix: (_i != undefined) ? round(_i.x) : -1, iy: (_i != undefined) ? round(_i.y) : -1,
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
