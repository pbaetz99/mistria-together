// Extension doors (kit table fiddle/mt_ext/tueren.toml): a door is a point of a location, a destination location and, optionally, a gate you see and use.
//   A key of the table is one door. Fields (all names are the author's; the mod knows none):
//     ort, punkt     the location and the trellis point (a point of the map: own location or one of the game) the door hangs at
//     dx, dy         px from the point (default 0, 0)                      ziel      the location it leads to (own or the game's)
//     richtung       the way the player faces on arrival: up, down, left, right (default right)
//     breite, hoehe  size of the way through in 16-px steps (default 2 x 2)
//     ankunft        where the player is put when she comes back from the destination: rechts, links, oben, unten of the way through (default unten)
//     sichtbar       condition (MpExt.gml) for the door to exist at all; offen  condition for the way through to be open (both default: always)
//     bild_zu, bild_offen, text_zu, beschriftung   with bild_zu the door has a body: that sprite while shut, bild_offen while open, text_zu is the notice when she uses it
//                    shut, beschriftung its interaction label. Without bild_zu the door is only a way through (a house door whose frame is in the map).
//   A door exists only while the extension is on and, with a partner, both games carry the same extension (mp_extd_compat). The way through exists only while open.
#macro obj_mp_door object("obj_mp_door")
#macro MP_EXTT_LABEL "misc_local/mt_ext_door"

global.mp_extt = global[$ "mp_extt"] ?? { loc: -2, ids: [], tr: {}, pt: {}, arrived: false, err: [], hooked: false, dead: {} };

mmapi_on("game.room_changed", function(_ctx) { mp_extt_on_room(); });

function mp_extt_log(_what, _e = undefined) {
    var _s = "[MT] doors: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_extt.err) < 6 { array_push(global.mp_extt.err, _s); }
}

// The switch is on (MpExt.gml) and both games carry the same extension (solo: yes). A linked partner with another ext is no partner (mp_ext_partner_ok).
function mp_extd_compat() {
    if !mp_ext_on() || mp_ext_id() == "" { return false; }
    if mt_role() == "off" || !mp_partner_connected() { return true; }
    return is_struct(global.mp_partner) && string(global.mp_partner[$ "ext"] ?? "") == mp_ext_id();
}

function mp_extt_tab() { return mp_ext_tab("tueren"); }

function mp_extt_dir(_s) {
    switch (string(_s)) {
        case "up": return DirectionAngle.Up;
        case "left": return DirectionAngle.Left;
        case "down": return DirectionAngle.Down;
    }
    return DirectionAngle.Right;
}

// The doors that hang in the location the player is in (rebuilt when the location changes).
function mp_extt_here() {
    var _x = global.mp_extt;
    if _x.loc != CURRENT_LOCATION_ID {
        _x.loc = CURRENT_LOCATION_ID; _x.ids = []; _x.arrived = true;
        var _t = mp_extt_tab();
        if _t != undefined {
            var _n = struct_get_names(_t);
            for (var _i = 0; _i < array_length(_n); _i++) {
                try { if string_to_location_id(string(_t[$ _n[_i]].ort)) == CURRENT_LOCATION_ID { array_push(_x.ids, _n[_i]); } } catch (_e) { mp_extt_log("door " + _n[_i], _e); }
            }
        }
    }
    return _x.ids;
}

// Where the door is, in px (point plus offset). Only readable while the location is loaded, so cached at the first use there.
function mp_extt_pt(_id) {
    var _x = global.mp_extt, _p = _x.pt[$ _id];
    if _p == undefined {
        var _d = mp_extt_tab()[$ _id], _tp = trellis_point_location_position(string(_d.ort) + "/" + string(_d.punkt));
        _p = { x: _tp.pos.x + (_d[$ "dx"] ?? 0), y: _tp.pos.y + (_d[$ "dy"] ?? 0) };
        _x.pt[$ _id] = _p;
    }
    return _p;
}

function mp_extt_gate(_id) {
    for (var _i = 0; _i < instance_number(obj_mp_door); _i++) { var _o = instance_find(obj_mp_door, _i); if _o.door == _id { return _o; } }
    return undefined;
}

// Coming back from the destination the game found no way through here yet and used the safe position: put the player in front of the door.
function mp_extt_arrive(_d, _tr) {
    var _cx = (_tr.bbox_left + _tr.bbox_right) / 2, _cy = (_tr.bbox_top + _tr.bbox_bottom) / 2;
    switch (string(_d[$ "ankunft"] ?? "unten")) {
        case "rechts": TAXI.place_player_in_room(Vec2(_tr.bbox_right + 12, _cy), DirectionAngle.Right); break;
        case "links": TAXI.place_player_in_room(Vec2(_tr.bbox_left - 12, _cy), DirectionAngle.Left); break;
        case "oben": TAXI.place_player_in_room(Vec2(_cx, _tr.bbox_top - 8), DirectionAngle.Up); break;
        default: TAXI.place_player_in_room(Vec2(_cx, _tr.bbox_bottom + 8), DirectionAngle.Down);
    }
}

// The way through exists only while the door is open; walking into it (or using the gate) leads to the destination.
function mp_extt_tr_make(_id, _d) {
    if string_to_location_id(string(_d[$ "ziel"] ?? "")) == undefined { throw "unknown destination '" + string(_d[$ "ziel"]) + "'"; }
    var _x = global.mp_extt, _p = mp_extt_pt(_id), _w = _d[$ "breite"] ?? 2, _h = _d[$ "hoehe"] ?? 2;
    var _tr = instance_create_layer(_p.x - _w * 8, _p.y - _h * 8, "Instances", object("obj_roomtransition"),
        { destination_id: string(_d.ziel), player_direction: mp_extt_dir(_d[$ "richtung"]), image_xscale: _w, image_yscale: _h });
    _x.tr[$ _id] = _tr;
    if _x.arrived && TAXI.location_last == string_to_location_id(string(_d.ziel)) { mp_extt_arrive(_d, _tr); }
    mp_extt_log("way through " + _id + " made");
}

function mp_extt_door(_id, _d) {
    var _x = global.mp_extt, _vis = mp_extd_compat() && mp_ext_cond(_d[$ "sichtbar"]), _open = _vis && mp_ext_cond(_d[$ "offen"]);
    var _tr = _x.tr[$ _id], _have_tr = _tr != undefined && instance_exists(_tr);
    if _d[$ "bild_zu"] != undefined {
        var _g = mp_extt_gate(_id);
        if _vis && _g == undefined { var _p = mp_extt_pt(_id); _g = instance_create_layer(_p.x, _p.y, "Instances", obj_mp_door); _g.door = _id; mp_extt_log("gate " + _id + " placed " + string(_p.x) + "," + string(_p.y)); }
        if !_vis && _g != undefined { instance_destroy(_g); _g = undefined; }
        if _g == undefined { if _have_tr { instance_destroy(_tr); } return; }
        var _want = mp_exfg_asset(string(_open ? (_d[$ "bild_offen"] ?? _d.bild_zu) : _d.bild_zu));
        if _want != undefined && _g.sprite_index != _want { _g.sprite_index = _want; }
    } else if !_vis { if _have_tr { instance_destroy(_tr); } return; }
    if _open && !_have_tr { mp_extt_tr_make(_id, _d); }
    if !_open && _have_tr { instance_destroy(_tr); mp_extt_log("way through " + _id + " removed"); }
}

// Every frame: a way through must stand before the player is seen at the safe position for long. Cheap: only the doors of this location.
function mp_extt_step() {
    if !instance_exists(obj_ari) || !mp_ext_pkg() { return; }
    var _x = global.mp_extt, _ids = mp_extt_here(), _t = mp_extt_tab();
    for (var _i = 0; _i < array_length(_ids); _i++) {
        if _x.dead[$ _ids[_i]] { continue; }
        try { mp_extt_door(_ids[_i], _t[$ _ids[_i]]); } catch (_e) { _x.dead[$ _ids[_i]] = true; mp_extt_log("door " + _ids[_i] + " switched off", _e); } // a door with an unusable value is left alone, not tried (and logged) every frame
    }
    _x.arrived = false;
}

// game.room_changed comes after the game placed the arrival: look at the doors of the new location at once.
function mp_extt_on_room() {
    try { global.mp_extt.loc = -2; mp_extt_step(); } catch (_e) { mp_extt_log("room", _e); }
}

function mp_extd_use(_id) {
    try {
        var _d = mp_extt_tab()[$ _id];
        if mp_ext_cond(_d[$ "offen"]) { var _tr = global.mp_extt.tr[$ _id]; if _tr != undefined && instance_exists(_tr) { _tr.transition(); } return; }
        create_notification(ANCHOR.wrap_for_local(string(_d[$ "text_zu"] ?? "")));
    } catch (_e) { mp_ext_bad_note("door " + string(_id), _e); }
}

// Label of the gate's interaction (mt_local_missing, MpMenu.gml): the first door with a body in this location.
function mp_extd_text(_key) {
    if _key != MP_EXTT_LABEL || !mp_ext_pkg() { return undefined; }
    var _t = mp_extt_tab(), _ids = mp_extt_here();
    for (var _i = 0; _i < array_length(_ids); _i++) { var _b = _t[$ _ids[_i]][$ "beschriftung"]; if _b != undefined { return string(_b); } }
    return undefined;
}

// Lab: the doors of this location and what stands of them.
function mp_extt_state() {
    var _r = {}, _t = mp_extt_tab(), _ids = mp_extt_here();
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _d = _t[$ _ids[_i]], _g = mp_extt_gate(_ids[_i]), _tr = global.mp_extt.tr[$ _ids[_i]];
        _r[$ _ids[_i]] = { vis: mp_extd_compat() && mp_ext_cond(_d[$ "sichtbar"]), open: mp_ext_cond(_d[$ "offen"]), gate: _g != undefined, at: (_g != undefined) ? [_g.x, _g.y] : [-1, -1], tr: _tr != undefined && instance_exists(_tr) };
    }
    return { here: _r, err: global.mp_extt.err };
}

// Lab: put the player next to a door (dx, dy from the point's offset, default just in front below it).
function mp_extt_to(_id, _dx = 0, _dy = 24) { var _p = mp_extt_pt(_id); obj_ari.x = _p.x + _dx; obj_ari.y = _p.y + _dy; return [obj_ari.x, obj_ari.y]; }
