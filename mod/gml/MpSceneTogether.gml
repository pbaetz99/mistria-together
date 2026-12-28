// Scenes for two (plans/prod1-sortierer-feste-szenen.md, P3). Data in fiddle/mt_scenes.toml, texts in mt_locale/eng.toml.
// Z1 partner figure: where she stands, which way she looks and whether she sits, per scene and location, from the game's rooms
//    (fiddle/mt_scene_spots.toml, written by tools/scene_spots.py); scenes without an entry keep the old place beside Ari and
//    her copied facing and pose (obj_mp_ghost.gml, MpCollide.gml).
// Z3 staging (plans/coop-szenen-texte-1.0.md B): in every shared scene she faces the speaker while Ari stands or sits, shows
//    only the reactions a bystander shares with Ari, a beat later, and lifts only what the scene gives to both (generic layer, off per scene in mt_scenes.toml generic_off); cues
//    at a line (mt_scenes.toml): her spot (at, walk), a villager turning to her, her bark, a gesture, a speech bubble of hers.
//    Never in heart, date or proposal scenes (one player's own), never in a catch-up replay.
// Z2 texts: a line can name both players when the scene runs on both, a talk line also in our own talk with the partner in the
//    room (plans/coop-szenen-texte-1.0.md A). Keyed by the line's text key: the hand table (mt_scenes.toml say) wins over the
//    generated one (mt_say_auto.toml, tools/say_auto.py). The filter "dialogue.line" swaps the text key, the swapped key is
//    answered by mt_local_missing (MpMenu.gml).
// Z4 choice: in a scene the partner started, the answer is hers; ours shows it (MpIntro.gml mp_scene_drain_adv).
// Everything that reads the table is a pure function of it (tests/gml/scenestogether.test.js).

#macro MP_ST_SPOT_MAX      48   // px from Ari, at most
#macro MP_ST_OWN_CHAIR     4    // px: a chair this close to Ari is her own
#macro MP_ST_BY_NEAR       12   // px: Ari this close to a station of the table (by) is there
#macro MP_ST_GESTURE_MIN   30
#macro MP_ST_GESTURE_MAX   300
#macro MP_ST_GESTURE_DEF   90   // frames a gesture holds
#macro MP_ST_ANIMS         ["cheer", "jump", "tired", "sweat"]
#macro MP_ST_REACT_MIN     8    // frames her bark trails Ari's or the line's effect, at least
#macro MP_ST_REACT_MAX     30
// Ari's barks in the game's scenes (mist_scripts, 21.12.2026): a bystander shares surprise, a smile or laugh, music, cheering and a
// speechless moment; blushing, hearts, sweat when questioned, puzzling over an answer, annoyance and Ari's own needs are hers alone.
// Every other bark (topic, weather, number, villager icons: Ari's answer) is neutral. Only shared ones are mirrored.
#macro MP_ST_BARK_SHARED   ["exclamation_mark", "cute_face", "music", "celebration", "ellipses"]
#macro MP_ST_BARK_PERSONAL ["blush", "heart", "empty_heart", "sweat_drop", "question_mark", "annoyed", "angry", "hungry", "sleepy", "yum"]
#macro MP_ST_WALK_SPD      1.5  // px a frame on a walk cue
#macro MP_ST_SAY_FRAMES    180  // her speech bubble, about 3 s
#macro MP_ST_SAY_MAX_CHARS 48
#macro MP_ST_SAY_EDGE_X    64   // px her bubble's centre keeps from the view's side
#macro MP_ST_SAY_EDGE_Y    12   // px from the view's top
#macro MP_ST_SAY_LOW       56   // px below the view's centre at most: above the game's text box
#macro MP_ST_HINT_FRAMES   300  // the choice hint is on screen this long (hud_menus.toml info_toasts: 240 and 30 in, 30 out)
#macro MP_ST_KEY_PREFIX    "misc_local/mp_st/"
#macro MP_ST_PAIR_KEY      "pair_both"   // "{} and {}": [Ari] and the partner
#macro MP_ST_WEDDING       "Cutscenes/Heart Events/Wedding/"   // the players' wedding has texts of its own (MpWeddingScene.gml)
#macro MP_ST_SCENE_KEYS    "Cutscenes/"  // a scene's lines; every other line is a talk line

function mp_st_scene(_tbl, _sc) {
    var _all = is_struct(_tbl) ? _tbl[$ "scene"] : undefined;
    var _s = is_struct(_all) ? _all[$ _sc] : undefined;
    return is_struct(_s) ? _s : {};
}

// One spot of a table entry: { x, y, seat } from Ari as the host sees it; the joiner sees x mirrored, except on a chair or a
// spot that is free on one side only (fixed). undefined: missing, broken or farther than MP_ST_SPOT_MAX.
function mp_st_xy(_e, _k, _seat, _fixed, _host) {
    var _at = _e[$ _k];
    if !is_array(_at) || array_length(_at) != 2 || !mt_is_number(_at[0]) || !mt_is_number(_at[1]) { return undefined; }
    if abs(_at[0]) > MP_ST_SPOT_MAX || abs(_at[1]) > MP_ST_SPOT_MAX { return undefined; }
    var _st = _e[$ _seat] == true;
    return { x: (_host || _st || _e[$ _fixed] == true) ? _at[0] : -_at[0], y: _at[1], seat: _st };
}

// The table's spot for scene _sc in location _loc (location_id_to_string): { x, y, seat, f (cardinal or undefined), alt (the
// fallback spot or undefined), seats (the location's chairs [[x, y, facing, table], ...] in room px, or undefined), by (her spots
// while Ari stands at a station of the room, mp_st_by, or undefined) }, or undefined = the default side. On the mirrored spot
// (the joiner) she looks the way the tool worked out from there (face_mirror), if any.
function mp_st_spot(_tbl, _sc, _loc, _host) {
    var _s = is_struct(_tbl) ? _tbl[$ _sc] : undefined;
    var _e = is_struct(_s) ? _s[$ _loc] : undefined;
    if !is_struct(_e) { return undefined; }
    var _p = mp_st_xy(_e, "at", "seat", "fixed", _host);
    if _p == undefined { return undefined; }
    _p.f = mp_st_cardinal((_p.x != _e.at[0] && is_string(_e[$ "face_mirror"])) ? _e.face_mirror : _e[$ "face"]);
    _p.alt = mp_st_xy(_e, "alt", "alt_seat", "alt_fixed", _host);
    var _ch = is_struct(_tbl[$ "_seats"]) ? _tbl._seats[$ _loc] : undefined;
    _p.seats = is_array(_ch) ? _ch : undefined;
    _p.by = mp_st_by(_e[$ "by"], _p.alt, _host);
    return _p;
}

// The table's stations _by ([{ ari = [x, y] in room px, at, fixed, over, face }]) as [{ ax, ay, spot }], each with the entry's fallback
// _alt; broken ones are left out, undefined = none.
function mp_st_by(_by, _alt, _host) {
    var _out = [];
    for (var _i = 0; is_array(_by) && _i < array_length(_by); _i++) {
        var _b = _by[_i];
        var _a = is_struct(_b) ? _b[$ "ari"] : undefined;
        if !is_array(_a) || array_length(_a) != 2 || !mt_is_number(_a[0]) || !mt_is_number(_a[1]) { continue; }
        var _s = mp_st_xy(_b, "at", "seat", "fixed", _host);
        if _s == undefined { continue; }
        _s.f = mp_st_cardinal(_b[$ "face"]);
        _s.alt = _alt;
        _s.over = _b[$ "over"] == true;
        array_push(_out, { ax: _a[0], ay: _a[1], spot: _s });
    }
    return (array_length(_out) == 0) ? undefined : _out;
}

// The spot of _pref that counts with Ari at _ax, _ay on her way to _gx, _gy (standing: the same place): her nearest station's
// within MP_ST_BY_NEAR, else _pref itself. A station she only walks past does not count: her way ends there too, or its spot
// is the one that counted last (_now: she is just leaving it).
function mp_st_spot_by(_pref, _ax, _ay, _gx, _gy, _now) {
    var _by = (_pref == undefined) ? undefined : _pref[$ "by"];
    if _by == undefined { return _pref; }
    var _best = _pref, _bd = MP_ST_BY_NEAR;
    for (var _i = 0; _i < array_length(_by); _i++) {
        var _b = _by[_i];
        var _d = point_distance(_ax, _ay, _b.ax, _b.ay);
        if _d <= _bd && (_b.spot == _now || point_distance(_gx, _gy, _b.ax, _b.ay) <= MP_ST_BY_NEAR) { _best = _b.spot; _bd = _d; }
    }
    return _best;
}

// Her offset [x, y] from Ari this frame: spot _po, but with stations in the table she walks over from the last one (_g.mp_pair_gl)
// instead of jumping (shortcut: a straight line, also past Ari; no path around her).
function mp_st_glide(_g, _po) {
    var _pf = _g[$ "mp_pair_pref"];
    var _gl = (_pf == undefined || _pf[$ "by"] == undefined || _po[$ "seat"] == true) ? undefined : _g[$ "mp_pair_gl"];
    _g.mp_pair_gl = (_gl == undefined) ? [_po.x, _po.y] : mp_st_walk_step(_gl[0], _gl[1], _po.x, _po.y, MP_ST_WALK_SPD);
    return _g.mp_pair_gl;
}

// Her depth in a shared scene: her own _own, but before the black of a vision (_black, FIRE_SEAL_BLACK_OVERLAY_DEPTH) as soon as the
// scene draws Ari (_ari, undefined = not paired) there; _front: she stands before Ari.
function mp_st_ghost_depth(_own, _ari, _front, _black) {
    if _ari == undefined || _ari > _black { return _own; }
    return min(_ari + (_front ? -1 : 1), _black - 1);
}

// The table of Ari's own chair among _seats, or undefined: she sits on none of them.
function mp_st_own_table(_seats, _ax, _ay) {
    for (var _i = 0; _i < array_length(_seats); _i++) {
        var _c = _seats[_i];
        if is_array(_c) && array_length(_c) > 3 && abs(_c[0] - _ax) <= MP_ST_OWN_CHAIR && abs(_c[1] - _ay) <= MP_ST_OWN_CHAIR { return _c[3]; }
    }
    return undefined;
}

// The nearest chair of _seats (Manhattan, as tools/scene_spots.py) beside Ari at _ax, _ay: at her own table if she sits at one, not
// her own, at most MP_ST_SPOT_MAX away, nobody on it (_busy(x, y)). { x, y, seat: true, f (its facing) } from Ari, or undefined.
function mp_st_seat_near(_seats, _ax, _ay, _busy) {
    if !is_array(_seats) { return undefined; }
    var _best = undefined, _bd = 0;
    var _own = mp_st_own_table(_seats, _ax, _ay);
    for (var _i = 0; _i < array_length(_seats); _i++) {
        var _c = _seats[_i];
        if !is_array(_c) || array_length(_c) < 2 || !mt_is_number(_c[0]) || !mt_is_number(_c[1]) { continue; }
        if _own != undefined && (array_length(_c) < 4 || _c[3] != _own) { continue; }
        var _dx = _c[0] - _ax, _dy = _c[1] - _ay;
        if (abs(_dx) <= MP_ST_OWN_CHAIR && abs(_dy) <= MP_ST_OWN_CHAIR) || abs(_dx) > MP_ST_SPOT_MAX || abs(_dy) > MP_ST_SPOT_MAX { continue; }
        var _d = abs(_dx) + abs(_dy);
        if (_best == undefined || _d < _bd) && !_busy(_c[0], _c[1]) {
            _best = { x: _dx, y: _dy, seat: true };
            if array_length(_c) > 2 { _best.f = _c[2]; }
            _bd = _d;
        }
    }
    return _best;
}

// The table's facing while Ari stands or sits (walking she looks where she goes, as Ari), else undefined.
function mp_st_face_now(_spot, _anim) {
    if _spot == undefined || (_anim != AnimationName.Idle && _anim != AnimationName.Sit) { return undefined; }
    return _spot[$ "f"];
}

// Her pose for Ari's _anim at offset _off: on a chair she sits, elsewhere she stands while Ari sits; else Ari's.
function mp_st_pose(_off, _anim) {
    if _off != undefined && _off[$ "seat"] == true { return AnimationName.Sit; }
    return (_anim == AnimationName.Sit) ? AnimationName.Idle : _anim;
}

// The ghost's cardinal (0 east, 1 north, 2 west, 3 south) for a facing name, or undefined.
function mp_st_cardinal(_f) {
    if _f == "east"  { return 0; }
    if _f == "north" { return 1; }
    if _f == "west"  { return 2; }
    if _f == "south" { return 3; }
    return undefined;
}

// The cue of line _line in scene _sc (the first one), or undefined.
function mp_st_cue(_tbl, _sc, _line) {
    var _cs = mp_st_scene(_tbl, _sc)[$ "cues"];
    if !is_array(_cs) { return undefined; }
    for (var _i = 0; _i < array_length(_cs); _i++) {
        if is_struct(_cs[_i]) && _cs[_i][$ "line"] == string(_line) { return _cs[_i]; }
    }
    return undefined;
}

// { anim, frames } she shows while the cue's line is on screen, or undefined.
function mp_st_cue_anim(_c) {
    if !is_struct(_c) || !array_contains(MP_ST_ANIMS, _c[$ "anim"]) { return undefined; }
    var _n = mt_is_number(_c[$ "frames"]) ? _c.frames : MP_ST_GESTURE_DEF;
    return { anim: _c.anim, frames: clamp(_n, MP_ST_GESTURE_MIN, MP_ST_GESTURE_MAX) };
}

// The cue's spot from Ari (walk = she walks there, at = she is there), mirrored for the joiner as mp_st_xy, or undefined.
function mp_st_cue_spot(_c, _host) {
    if !is_struct(_c) { return undefined; }
    var _walk = is_array(_c[$ "walk"]);
    var _p = mp_st_xy(_c, _walk ? "walk" : "at", "seat", "fixed", _host);
    if _p == undefined { return undefined; }
    _p.walk = _walk;
    return _p;
}

// The ghost's cardinal (0 east, 1 north, 2 west, 3 south) toward something _dx, _dy away; undefined when on top of it.
function mp_st_face_to(_dx, _dy) {
    if _dx == 0 && _dy == 0 { return undefined; }
    if abs(_dx) >= abs(_dy) { return (_dx > 0) ? 0 : 2; }
    return (_dy < 0) ? 1 : 3;
}

// One frame of a walk from _ox, _oy toward _tx, _ty: [x, y].
function mp_st_walk_step(_ox, _oy, _tx, _ty, _spd) {
    var _d = point_distance(_ox, _oy, _tx, _ty);
    if _d <= _spd { return [_tx, _ty]; }
    return [_ox + (_tx - _ox) / _d * _spd, _oy + (_ty - _oy) / _d * _spd];
}

// The generic layer runs in scene _sc unless the table's generic_off lists it.
function mp_st_generic_on(_tbl, _sc) {
    var _off = is_struct(_tbl) ? _tbl[$ "generic_off"] : undefined;
    return !is_array(_off) || !array_contains(_off, _sc);
}

// The cue lines of scene _sc that never came up (_seen: line id -> true): the game does not know them (any more).
function mp_st_cue_missing(_tbl, _sc, _seen) {
    var _out = [];
    var _cs = mp_st_scene(_tbl, _sc)[$ "cues"];
    if !is_array(_cs) { return _out; }
    for (var _i = 0; _i < array_length(_cs); _i++) {
        var _l = is_struct(_cs[_i]) ? _cs[_i][$ "line"] : undefined;
        if is_string(_l) && _seen[$ _l] != true { array_push(_out, _l); }
    }
    return _out;
}
// The hand table mt_scenes.toml say = [{ key, mode }] as { text key: mode }; broken entries left out.
function mp_st_say_map(_tbl) {
    var _out = {};
    var _say = is_struct(_tbl) ? _tbl[$ "say"] : undefined;
    for (var _i = 0; is_array(_say) && _i < array_length(_say); _i++) {
        var _e = _say[_i];
        if is_struct(_e) && is_string(_e[$ "key"]) && is_string(_e[$ "mode"]) { _out[$ _e.key] = _e.mode; }
    }
    return _out;
}

// mt_say_auto.toml (tools/say_auto.py: langs, keys, mask; bit i of a mask = langs[i]) as { m: { text key: mask }, langs }.
function mp_st_auto_map(_auto) {
    var _out = { m: {}, langs: [] };
    var _ok = is_struct(_auto) && is_array(_auto[$ "langs"]) && is_array(_auto[$ "keys"]) && is_array(_auto[$ "mask"]);
    if !_ok || array_length(_auto.keys) != array_length(_auto.mask) { return _out; }
    _out.langs = _auto.langs;
    for (var _i = 0; _i < array_length(_auto.keys); _i++) {
        if is_string(_auto.keys[_i]) && mt_is_number(_auto.mask[_i]) { _out.m[$ _auto.keys[_i]] = _auto.mask[_i]; }
    }
    return _out;
}

// "pair" (the line's own text with [Ari] widened to both names), a key of mt_locale (a text of its own), or undefined (the game's
// line). The hand entry wins ("keep": the game's line); else the generated table, only in a language whose bit is set.
function mp_st_mode(_say, _auto, _key, _lang) {
    if !is_string(_key) || string_pos(MP_ST_WEDDING, _key) == 1 { return undefined; }
    var _h = _say[$ _key];
    if is_string(_h) { return (_h == "keep") ? undefined : _h; }
    var _m = _auto.m[$ _key];
    if !mt_is_number(_m) { return undefined; }
    for (var _i = 0; _i < array_length(_auto.langs); _i++) {
        if _auto.langs[_i] == _lang { return (((_m >> _i) & 1) == 1) ? "pair" : undefined; }
    }
    return undefined;
}

// A scene's line only in a scene shown on both (_shared); a talk line also in our talk with the partner near (_talk).
function mp_st_applies(_key, _shared, _talk) {
    return _shared || (_talk && string_pos(MP_ST_SCENE_KEYS, _key) != 1);
}

// _orig: the line's own text, _repl: the text of its own (or undefined), _pair: "[Ari] and <name>".
function mp_st_text(_mode, _orig, _repl, _pair) {
    if _mode == "pair" { return string_replace_all(_orig, "[Ari]", _pair); }
    return is_string(_repl) ? _repl : _orig;
}

// A rewritten text only in a language that has it (the rest falls back to English, which would sit in the middle of a foreign
// sentence). _table(lang) gives the language's table or undefined.
function mp_st_has_text(_table, _lang, _key) {
    var _t = _table(_lang);
    return is_struct(_t) && is_string(_t[$ _key]) && _t[$ _key] != "";
}

function mp_st_same_spot(_a, _b) {
    if _a == undefined || _b == undefined { return _a == _b; }
    return _a.x == _b.x && _a.y == _b.y && _a.seat == _b.seat && _a[$ "f"] == _b[$ "f"] && _a[$ "walk"] == _b[$ "walk"] && mp_st_same_spot(_a[$ "alt"], _b[$ "alt"]) && mp_st_same_by(_a[$ "by"], _b[$ "by"]);
}

function mp_st_same_by(_a, _b) {
    if _a == undefined || _b == undefined { return _a == _b; }
    if array_length(_a) != array_length(_b) { return false; }
    for (var _i = 0; _i < array_length(_a); _i++) {
        if _a[_i].ax != _b[_i].ax || _a[_i].ay != _b[_i].ay || !mp_st_same_spot(_a[_i].spot, _b[_i].spot) { return false; }
    }
    return true;
}

// A name never carries markup into the text box.
function mp_st_name(_name) {
    return string_replace_all(string_replace_all(string(_name), "[", ""), "]", "");
}

// The game's textbox replaces the tag WORD ("Ari", TextboxMenu.gml filter_text_for_textbox) everywhere in a text, so a partner called
// Ari (or Ariana) would turn into our own name. A text with the partner's name in it names us itself first: no tag is left to find.
function mp_st_own(_text, _own) {
    return is_string(_text) ? string_replace_all(_text, "[Ari]", mp_st_name(_own)) : _text;
}

// She started it, we only watch the answer: our choice is locked while she is in the scene (she left or dropped: free again).
function mp_st_choice_locked(_own, _partner, _sc) {
    return _own == false && is_struct(_partner) && _partner[$ "cs"] == _sc;
}

// ---------------------------------------------------------------- glue (needs the game)

function mp_st_table() {
    if global[$ "mp_st_tbl"] == undefined {
        var _t = undefined;
        try { _t = fiddle_get("mt_scenes"); } catch (_e) { _t = undefined; }
        global.mp_st_tbl = is_struct(_t) ? _t : {};
    }
    return global.mp_st_tbl;
}

function mp_st_spots() {
    if global[$ "mp_st_spots"] == undefined {
        var _t = undefined;
        try { _t = fiddle_get("mt_scene_spots"); } catch (_e) { _t = undefined; }
        global.mp_st_spots = is_struct(_t) ? _t : {};
    }
    return global.mp_st_spots;
}

// The partner's spot in scene _sc here (mp_update_ghost), or undefined.
function mp_st_spot_here(_sc, _host) {
    return mp_st_spot(mp_st_spots(), _sc, location_id_to_string(CURRENT_LOCATION_ID), _host);
}

function mp_st_anim(_name) {
    switch _name {
        case "cheer": return AnimationName.Celebrate;
        case "jump":  return AnimationName.Jump;
        case "tired": return AnimationName.Tired;
        case "sweat": return AnimationName.Sweat;
    }
    return undefined;
}

// Both text tables, read once: { say (hand), auto (generated) }.
function mp_st_say_tables() {
    if global[$ "mp_st_say"] == undefined {
        var _a = undefined;
        try { _a = fiddle_get("mt_say_auto"); } catch (_e) { _a = undefined; }
        global.mp_st_say = { say: mp_st_say_map(mp_st_table()), auto: mp_st_auto_map(_a) };
    }
    return global.mp_st_say;
}

// A talk outside any scene is always ours (hers runs on her game), here with the partner connected and in this room.
function mp_st_talk_shared() {
    if MIST.is_running() { return false; }
    var _p = mp_scene_partner();
    return _p != undefined && mp_scene_partner_in_room(_p);
}

// The scene shown on both machines: the partner's own copy of the scene (her gesture, her place) is in the same state.
// A catch-up replay runs for one player only.
function mp_st_shared() {
    return global.mp_scene.both && mp_scene_id() != "" && !mp_scene_catchup_active() && mp_scene_partner() != undefined;
}

// Heart, date and proposal scenes belong to one player: no staging there. The friendship ones run on both with shared hearts (MpWorld.gml).
function mp_st_personal(_sc) {
    return (mp_scene_is_heart(_sc) && !mp_scene_friend_heart(_sc)) || mp_rom_scene(_sc);
}

// The generic layer (her facing, bark and lifted item copied from Ari) runs now.
function mp_st_generic_here() {
    var _sc = mp_scene_id();
    return mp_st_shared() && !mp_st_personal(_sc) && mp_st_generic_on(mp_st_table(), _sc);
}

// Her figure while it stands beside us in the scene, or undefined.
function mp_st_ghost() {
    var _p = global[$ "mp_partner"];
    var _g = is_struct(_p) ? mp_find_ghost(string(_p[$ "player_id"])) : undefined;
    return (_g != undefined && _g.mp_pair != undefined) ? _g : undefined;
}

// A new line came up in the scene (mp_scene_lockstep_tick): play its cue.
function mp_st_on_line(_sc, _line) {
    var _st = global.mp_scene;
    _st.gest = undefined;
    if !mp_st_shared() || mp_st_personal(_sc) { return; }
    _st.cue_now = false;
    var _tbl = mp_st_table();
    if is_array(mp_st_scene(_tbl, _sc)[$ "cues"]) {
        if _st.cue_sc != _sc { _st.cue_sc = _sc; _st.cue_seen = {}; }
        _st.cue_seen[$ string(_line)] = true;
    }
    var _c = mp_st_cue(_tbl, _sc, _line);
    if _c == undefined { return; }
    var _gs = mp_st_cue_anim(_c);
    _st.cue_now = _gs != undefined || is_string(_c[$ "bark"]) || is_string(_c[$ "say"]); // her gesture is the cue's on this line (mp_st_copy_ari)
    _st.gest = (_gs == undefined) ? undefined : { a: mp_st_anim(_gs.anim), until: _st.f + _gs.frames };
    if is_string(_c[$ "npc"]) && _c[$ "face_partner"] == true { _st.cue_npc = _c.npc; } // turned in her figure's step, after it moved
    if is_string(_c[$ "say"]) && mp_st_has_text(mt_locale_table, local_language(), _c.say) {
        _st.say = { t: string_copy(mt_tr(_c.say, [mp_st_name(ARI.name), mp_st_name(mt_partner_name())]), 1, MP_ST_SAY_MAX_CHARS), until: _st.f + MP_ST_SAY_FRAMES };
    }
    var _g = mp_st_ghost();
    var _sp = mp_st_cue_spot(_c, mp_is_host());
    if _sp != undefined {
        _st.cue_at = { sc: _sc, spot: _sp };
        if _g != undefined { mp_ghost_pref(_g, _sp); }
    }
    var _b = is_string(_c[$ "bark"]) ? try_string_to_bark_id(_c.bark) : undefined;
    if _g != undefined && _b != undefined && BARK_PROTOTYPES[_b] != undefined {
        _g.bark_emitter.emit(_b, (_c[$ "speech"] == true) ? BarkType.Speech : BarkType.Thought, false);
    }
}

// For the ghost, every frame she is paired: the animation to show instead of Ari's, or undefined.
function mp_st_gesture_now() {
    var _g = global.mp_scene[$ "gest"];
    if _g == undefined { return undefined; }
    if global.mp_scene.f >= _g.until || _g.a == undefined || !mp_st_shared() { global.mp_scene.gest = undefined; return undefined; }
    return _g.a;
}

// The scene left (mp_scene_lockstep_tick): its cue lines that never came up are logged once a session (a game update renamed
// them, or another answer branch), and its cue state ends.
function mp_st_scene_end(_sc, _skipped) {
    var _st = global.mp_scene;
    if !_skipped && _st.cue_sc == _sc {
        var _miss = mp_st_cue_missing(mp_st_table(), _sc, _st.cue_seen);
        if global[$ "mp_st_logged"] == undefined { global.mp_st_logged = {}; }
        for (var _i = 0; _i < array_length(_miss); _i++) {
            var _k = _sc + " " + _miss[_i];
            if global.mp_st_logged[$ _k] == true { continue; }
            global.mp_st_logged[$ _k] = true;
            show_debug_message("[MT] scene cue line never shown: " + _k);
        }
    }
    _st.cue_sc = undefined; _st.cue_seen = undefined; _st.cue_at = undefined; _st.cue_npc = undefined; _st.say = undefined; _st.cue_now = false;
}

// The cue's spot for her in the scene running now (mp_update_ghost), or undefined.
function mp_st_cue_spot_now() {
    var _a = global.mp_scene.cue_at;
    return (_a != undefined && _a.sc == mp_scene_id() && mp_st_shared()) ? _a.spot : undefined;
}

// The figure of a scene actor name (Std.gml actor_name_to_object: villager, else cameo) if it is in the room, or undefined.
function mp_st_actor(_name) {
    if !is_string(_name) { return undefined; }
    var _n = try_string_to_npc_id(_name);
    var _o = (_n == undefined) ? undefined : npc_id_to_gm_obj_id(_n);
    if _o == undefined {
        var _c = try_string_to_cameo_id(_name);
        _o = (_c == undefined) ? undefined : cameo_id_to_gm_obj_id(_c);
    }
    return (_o != undefined && instance_exists(_o)) ? _o : undefined;
}

// Her cardinal toward the one speaking now (T2r.gml:1102 requested_speaker), or undefined.
function mp_st_speaker_face(_g) {
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    var _sp = (_tb == undefined) ? undefined : _tb[$ "requested_speaker"];
    var _o = is_struct(_sp) ? mp_st_actor(_sp[$ "identity"]) : undefined;
    return (_o == undefined) ? undefined : mp_st_face_to(_o.x - _g.x, _o.y - _g.y);
}

// Her figure's step in a scene, after it moved: the cue's villager turns to her once (as Std.gml __face does it).
function mp_st_npc_face_due(_g) {
    var _n = global.mp_scene.cue_npc;
    if _n == undefined { return; }
    global.mp_scene.cue_npc = undefined;
    var _o = mp_st_actor(_n);
    var _c = (_o == undefined) ? undefined : mp_st_face_to(_g.x - _o.x, _g.y - _o.y);
    if _c == undefined { return; }
    var _cards = [Cardinal.East, Cardinal.North, Cardinal.West, Cardinal.South];
    _o.fsm.watch_target = undefined;
    _o.me.set_cardinality(_cards[_c]);
}

// "shared", "personal" or "neutral" for a bark name (MP_ST_BARK_SHARED).
function mp_st_bark_kind(_b) {
    if array_contains(MP_ST_BARK_SHARED, _b) { return "shared"; }
    return array_contains(MP_ST_BARK_PERSONAL, _b) ? "personal" : "neutral";
}

// Her shared bark for the effect on the speaker's portrait (t2 line field effect), or undefined: nothing fits.
function mp_st_effect_bark(_e) {
    switch (_e) {
        case "cheery": case "sparkles": case "hearts": return "cute_face";
        case "surprise": case "shock": case "loud":    return "exclamation_mark";
        case "music_notes":                             return "music";
        case "drop": case "sweat": case "sigh":        return "ellipses";
    }
    return undefined;
}

// The bark she shows now, or undefined: Ari's new bark _ari when a bystander shares it, else once a line (_done: she reacted on
// this line already) one that fits the line's effect. Never on a cue's line: the cue player decides there.
function mp_st_react(_ari, _effect, _cue, _done) {
    if _cue { return undefined; }
    if mp_st_bark_kind(_ari) == "shared" { return _ari; }
    return _done ? undefined : mp_st_effect_bark(_effect);
}

// Frames her bark trails, from line and bark (_key): varied, and the same in both games.
function mp_st_react_delay(_key) {
    var _st = { h: 5381 };
    mp_ext_hash_str(_st, _key);
    var _h = _st.h;
    return MP_ST_REACT_MIN + (_h mod (MP_ST_REACT_MAX - MP_ST_REACT_MIN + 1));
}

// Ari's animation as she copies it: movement, sitting and cheering; what the scene does with Ari alone (kiss, handing over, picking
// up, fainting, a tool) she watches standing.
function mp_st_anim_kept(_an) {
    switch (_an) {
        case AnimationName.Idle: case AnimationName.Walk: case AnimationName.Run: case AnimationName.Sit: case AnimationName.Jump:
        case AnimationName.Celebrate: case AnimationName.SitCelebrate: case AnimationName.SwimCelebrate:
        case AnimationName.Swim: case AnimationName.SwimIdle:
        case AnimationName.Ride: case AnimationName.RideWalk: case AnimationName.RideRun: case AnimationName.RideJump:
            return _an;
    }
    return AnimationName.Idle;
}

// The effect on the portrait of the one speaking now (T2r.gml:1132), or undefined.
function mp_st_effect_now() {
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    var _sp = (_tb == undefined) ? undefined : _tb[$ "requested_speaker"];
    return is_struct(_sp) ? _sp[$ "effect"] : undefined;
}

// Her figure's step while the generic layer runs: her reaction (mp_st_react) a few frames later (her own bark from the net is not
// shown then, obj_mp_ghost.gml). What Ari holds over the head only when the scene gives it to both (give_both, set by the scene
// that gives it), else nothing. Her own held item comes back with her next state (mt_pf_snap_apply compares against mp_held_key).
function mp_st_copy_ari(_g) {
    var _st = global.mp_scene;
    var _be = obj_ari.bark_emitter;
    var _bk = (_be.active_bark == undefined) ? undefined : [_be.active_bark.id, _be.bark_type];
    var _new = mt_pf_bark_due(_g.mt_st_abk, _bk) ? bark_id_to_string(_bk[0]) : undefined;
    _g.mt_st_abk = _bk;
    if _st.cue_now { _g.mt_st_bq = undefined; }
    var _r = mp_st_react(_new, mp_st_effect_now(), _st.cue_now, _g.mt_st_ln == _st.line);
    var _id = (_r == undefined) ? undefined : try_string_to_bark_id(_r);
    if _id != undefined {
        _g.mt_st_bq = { b: _id, t: (_r == _new) ? _bk[1] : BarkType.Speech, at: _st.f + mp_st_react_delay(string(_st.line) + "|" + _r) };
        _g.mt_st_ln = _st.line;
    }
    if _g.mt_st_bq != undefined && _st.f >= _g.mt_st_bq.at {
        _g.bark_emitter.emit(_g.mt_st_bq.b, _g.mt_st_bq.t, false); // Ari's bark or the portrait effect already made the sound
        _g.mt_st_bq = undefined;
    }
    var _hs = (_st[$ "give_both"] == true) ? obj_ari.par.held_sprite : undefined;
    if _g.par.held_sprite != _hs { _g.par.held_sprite = _hs; }
    _g.mp_held_key = "mp_st";
}

// Her bubble's offset from the view's centre for her feet _dx, _dy from it: over her head, held inside the view and above the text
// box when the scene's camera looks elsewhere (break_water_seal pans to the priestess, both players stay out of frame).
function mp_st_say_off(_dx, _dy, _vw, _vh) {
    return [clamp(_dx, -_vw / 2 + MP_ST_SAY_EDGE_X, _vw / 2 - MP_ST_SAY_EDGE_X), clamp(_dy + MP_NAMETAG_DY, -_vh / 2 + MP_ST_SAY_EDGE_Y, MP_ST_SAY_LOW)];
}

// Every frame (MpBoot.gml): her speech bubble from a say cue over her figure, never a text box (the scene's lines stay in step).
function mp_st_say_tick() {
    var _rt = __mt_runtime();
    var _t = _rt[$ "st_say"];
    if mp_nametag_stale(_t) { _t = undefined; _rt.st_say = undefined; }
    var _s = global.mp_scene.say;
    if _s != undefined && global.mp_scene.f >= _s.until { _s = undefined; global.mp_scene.say = undefined; }
    var _g = (_s != undefined && mp_st_shared()) ? mp_st_ghost() : undefined;
    if _g == undefined || !_g.visible {
        if _t != undefined && _t.on { _t.canvas.disable(); _t.on = false; }
        return;
    }
    if _t == undefined { _t = mp_nametag_make(); _rt.st_say = _t; }
    mp_nametag_name(_t, _s.t, MP_ST_SAY_MAX_CHARS);
    if !_t.on { _t.canvas.enable(); _t.on = true; }
    var _o = mp_st_say_off(_g.x - CAMERA.cam_pos.x - CAMERA.view_width / 2, _g.y + _g.z - CAMERA.cam_pos.y - CAMERA.view_height / 2, CAMERA.view_width, CAMERA.view_height);
    _t.plate.set_xy(floor(_o[0]), floor(_o[1]));
}

// dialogue.line filter (ConversationDriver.gml deliver_line): _value is the line's text key. A line that names both gets a
// key of ours, which mt_local_missing then answers (mp_st_local). Alone, apart or in a scene of one: the game's key.
function mp_st_line_filter(_value, _ctx) {
    try {
        if !is_string(_value) || !is_struct(_ctx) || !is_struct(_ctx[$ "line"]) || mp_wsc_on() { return _value; }
        var _shared = mp_st_shared();
        if _shared { global.mp_st_last = { line: _ctx.line[$ "line_id"], key: _value, sc: mp_scene_id() }; } // lab: what the game calls the line (mp_lab_intro)
        if !mp_st_applies(_value, _shared, !_shared && mp_st_talk_shared()) { return _value; }
        var _t = mp_st_say_tables();
        var _lang = local_language();
        var _mode = mp_st_mode(_t.say, _t.auto, _value, _lang);
        if _mode == undefined { return _value; }
        if !mp_st_has_text(mt_locale_table, _lang, MP_ST_PAIR_KEY) || (_mode != "pair" && !mp_st_has_text(mt_locale_table, _lang, _mode)) { return _value; }
        global.mp_st_swap = { key: MP_ST_KEY_PREFIX + _value, orig: _value, mode: _mode };
        return MP_ST_KEY_PREFIX + _value;
    } catch (_e) { mp_prog_err("scene_text", _e); }
    return _value;
}

function mp_st_is_key(_key) {
    return is_string(_key) && string_pos(MP_ST_KEY_PREFIX, _key) == 1;
}

// The text for our swapped key (mt_local_missing). Never throws; an unknown key stays unanswered.
function mp_st_local(_key) {
    var _sw = global[$ "mp_st_swap"];
    if _sw == undefined || _sw.key != _key { return undefined; }
    var _orig = mmapi_local_get(_sw.orig);
    var _pair = mt_tr(MP_ST_PAIR_KEY, ["[Ari]", mp_st_name(mt_partner_name())]);
    var _repl = (_sw.mode == "pair") ? undefined : mt_tr(_sw.mode, [mp_st_name(mt_partner_name())]);
    return mp_st_own(mp_st_text(_sw.mode, _orig, _repl, _pair), ARI.name);
}

// Our own hold on the box ends (she left, dropped, or her answer did not fit ours): the box takes our click again (the game
// resets interacted only on a new line, TextboxMenu.gml:1155).
function mp_st_unlock(_tb) {
    if _tb[$ "mp_locked"] == true { _tb.mp_locked = false; _tb.interacted = false; }
}

// Her answer did not fit our box (mp_scene_drain_adv dropped it): this box is ours to answer, the lock stays off until it closes.
function mp_st_free(_tb) {
    mp_st_unlock(_tb);
    _tb.mp_free = true;
}

// The partner started this scene and we are in it too: our boxes with answers do not take our click, the answer comes from her
// (mp_scene_drain_adv still applies it). Every frame from mp_scene_lockstep_tick; says once a question who is choosing, never two
// hints at a time. Only while we hold the box: her answer opens it, but it still asks for a frame when the next line is current.
function mp_st_choice_tick(_sc) {
    var _st = global.mp_scene;
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    if _tb == undefined { return; }
    if _tb.state != TextboxState.Ask { mp_st_unlock(_tb); _tb.mp_free = false; return; }
    if _tb[$ "mp_free"] == true { return; }
    var _toast = ANCHOR.get_menu(Menu.InfoToasts) != undefined;
    if !mp_st_choice_locked(_st.own, global[$ "mp_partner"], _sc) || mp_scene_partner() == undefined { mp_st_unlock(_tb); return; }
    if !_tb.interacted { _tb.interacted = true; _tb.mp_locked = true; }
    if _toast && _tb[$ "mp_locked"] == true && _st.ask_told != _st.n && _st.f - _st.ask_f >= MP_ST_HINT_FRAMES {
        _st.ask_told = _st.n;
        _st.ask_f = _st.f;
        create_notification(ANCHOR.wrap_for_local(mt_tr("scene_choice_wait", [mt_partner_name()])), MP_SCENE_TOAST_DUCK);
    }
}
