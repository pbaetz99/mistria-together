// Own pictures (AP-37, plans/ap36-eigene-bilder.md; docs/SYNC_MATRIX-1.0.md GM-A19). The pictures come from the second mod
// MistriaTogetherBilder that the setup builds from the sprites folder (tools/art_build.py, before MOMI; no sprite_add in this engine).
// Its table fiddle/mt_art.toml "own" merges into ours (mod/fiddle/mt_art.toml, generated from art/katalog.toml):
//   own.mtb_<slot>_<name> { kind "look" }   a wardrobe part; MOMI's cosmetics (1.0.8) or the raw tagged pictures of art_build (1.0.9) registered it (player_assets), we unlock it (E3)
//   own.body_<n> { kind "body", player, prefix }   her body: the five base sprites <prefix>_<slot> instead of the game's
// Kids (fiddle/mt_kids.toml own.<look>, MpChildren.gml mt_kids_sprite) and portraits (fiddle/mt_portraits.toml, AP-33) need no code here.
// E5: a part not installed on this PC is shown as the game's part of its slot (ersatz in mt_art.toml), never bald: on the partner
// figure (mt_looks_partner_app) and on her own figure after the pictures went (the save keeps a record "looks", mt_looks_reconcile).
// Her body is set again whenever the game builds a figure anew (room change rebuilds obj_ari, the wardrobe and save previews):
// the game builds the body from the outfit "base" (1.0.8: player_asset_parts.json, 1.0.9: outfit tags in the sprite metas) once per PlayerAnimationRuntime (PlayerAnimationRuntime.gml:45-57) and no
// cosmetic touches the five base slots, so a check of one slot per frame is enough.

#macro MT_LOOKS_PREFIX  "mtb_"
#macro MT_LOOKS_REC_MAX 16     // own parts in a save's record at most (one per slot is the real number)

// tab: mt_art.toml once; done: unlock and record ran for this game (ari); rec: the save's record [{ n, l }]; said: log lines once;
// body: per player name the body sprites, or -1 for none.
global.mt_lk = { tab: undefined, done: false, ari: undefined, rec: [], said: {}, body: {} };

// ---------------------------------------------------------------- pure

// The wardrobe slot of an own part "mtb_<slot>_<name>", else undefined (the game's parts, or no slot of _slots).
function mt_looks_slot_of(_name, _slots) {
    if !is_string(_name) { return undefined; }
    for (var _i = 0; _i < array_length(_slots); _i++) {
        var _p = MT_LOOKS_PREFIX + _slots[_i] + "_";
        if string_length(_name) > string_length(_p) && string_copy(_name, 1, string_length(_p)) == _p { return _slots[_i]; }
    }
    return undefined;
}

// Worn assets [{ name, lut_index }] as this PC can draw them: an own part that is not installed becomes the game's part of its
// slot (an accessory slot without one just goes). Not ours stays as it is (the game logs and skips an unknown name itself).
// -> { a: the new list, miss: the own names that were not installed }
function mt_looks_fix(_assets, _known, _ersatz) {
    var _slots = struct_get_names(_ersatz), _a = [], _miss = [];
    for (var _i = 0; _i < array_length(_assets); _i++) {
        var _x = _assets[_i], _s = mt_looks_slot_of(_x.name, _slots);
        if _s == undefined || _known(_x.name) { array_push(_a, _x); continue; }
        array_push(_miss, _x.name);
        var _e = _ersatz[$ _s];
        if is_string(_e) && _e != "" && _known(_e) { array_push(_a, { name: _e, lut_index: 1 }); }
    }
    return { a: _a, miss: _miss };
}

// Index of the worn asset in wardrobe slot _slot, or -1.
function mt_looks_find_slot(_worn, _slot, _slot_of) {
    for (var _j = 0; _j < array_length(_worn); _j++) { if _slot_of(_worn[_j].name) == _slot { return _j; } }
    return -1;
}

// Her own figure after a load: the game dropped own parts it does not know (PlayerAnimationAssets.gml deserialize). _rec: what the
// save recorded [{ n, l }]. A missing one gets the game's part of its slot if the slot is empty; an installed one that the stand-in
// replaced is worn again. -> { w: the new worn list or undefined (no change), rec: the records still missing, miss, back }
function mt_looks_reconcile(_worn, _rec, _known, _slot_of, _ersatz) {
    var _w = [], _changed = false, _keep = [], _miss = [], _back = [];
    for (var _i = 0; _i < array_length(_worn); _i++) { array_push(_w, _worn[_i]); }
    for (var _i = 0; _i < array_length(_rec); _i++) {
        var _r = _rec[_i], _s = _slot_of(_r.n);
        if _s == undefined { continue; }
        var _j = mt_looks_find_slot(_w, _s, _slot_of), _e = _ersatz[$ _s] ?? "";
        if _known(_r.n) {
            if _j >= 0 && _w[_j].name == _e && _e != "" { _w[_j] = { name: _r.n, lut_index: _r.l }; _changed = true; array_push(_back, _r.n); }
            continue; // worn as recorded, or she chose another part: her choice stays
        }
        array_push(_keep, _r);
        array_push(_miss, _r.n);
        if _j < 0 && _e != "" && _known(_e) { array_push(_w, { name: _e, lut_index: 1 }); _changed = true; }
    }
    return { w: _changed ? _w : undefined, rec: _keep, miss: _miss, back: _back };
}

// The record for the save: the own parts she wears (installed), then the recorded ones still missing here.
function mt_looks_rec_of(_worn, _rec, _known) {
    var _out = [], _seen = {};
    for (var _i = 0; _i < array_length(_worn); _i++) {
        var _n = _worn[_i].name;
        if string_copy(_n, 1, string_length(MT_LOOKS_PREFIX)) == MT_LOOKS_PREFIX && _known(_n) {
            array_push(_out, { n: _n, l: _worn[_i].lut_index });
            _seen[$ _n] = true;
        }
    }
    for (var _i = 0; _i < array_length(_rec); _i++) {
        var _r = _rec[_i];
        if _seen[$ _r.n] == undefined && !_known(_r.n) && array_length(_out) < MT_LOOKS_REC_MAX { array_push(_out, _r); _seen[$ _r.n] = true; }
    }
    return _out;
}

// A save's record as written by mt_looks_rec_of, else nothing (the file is ours, but never trusted further than its shape).
function mt_looks_rec_clean(_r) {
    var _out = [];
    for (var _i = 0; is_array(_r) && _i < array_length(_r) && _i < MT_LOOKS_REC_MAX; _i++) {
        var _x = _r[_i];
        if (is_struct(_x) && is_string(_x[$ "n"]) && string_copy(_x.n, 1, string_length(MT_LOOKS_PREFIX)) == MT_LOOKS_PREFIX
            && string_length(_x.n) <= 64 && mt_is_number(_x[$ "l"])) { array_push(_out, { n: _x.n, l: _x.l }); }
    }
    return _out;
}

// The body prefix of player _player in the own table, else undefined.
// _partner: a body from the partner's set (rx, AP-38) counts only for the partner's figure, never for her own.
function mt_looks_body_prefix(_own, _player, _partner = true) {
    if !is_struct(_own) { return undefined; }
    var _k = struct_get_names(_own);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _o = _own[$ _k[_i]];
        if is_struct(_o) && _o[$ "kind"] == "body" && _o[$ "player"] == _player && is_string(_o[$ "prefix"]) && (_partner || _o[$ "rx"] != true) { return _o.prefix; }
    }
    return undefined;
}

// The five base sprites "<prefix>_<slot>" as [slot, sprite] in slot order, or undefined when one is missing (no half body).
function mt_looks_body_of(_prefix) {
    var _names = ["base_arm_left", "base_arm_right", "base_chest", "base_head", "base_legs"]; // art/katalog.toml [koerper], same order
    var _slots = [AnimationSlot.BaseArmLeft, AnimationSlot.BaseArmRight, AnimationSlot.BaseChest, AnimationSlot.BaseHead, AnimationSlot.BaseLegs];
    var _out = [];
    for (var _i = 0; _i < 5; _i++) {
        var _s = mp_exfg_asset(_prefix + "_" + _names[_i]);
        if _s == undefined { return undefined; }
        array_push(_out, [_slots[_i], _s]);
    }
    return _out;
}

function mt_looks_body_set(_par, _body) {
    if _body == undefined { return; }
    for (var _i = 0; _i < array_length(_body); _i++) { _par.slots[_body[_i][0]].asset = _body[_i][1]; }
}

// The own wardrobe parts of the table that are installed (to unlock in this save, E3).
function mt_looks_unlock_ids(_own, _known) {
    var _out = [];
    if !is_struct(_own) { return _out; }
    var _k = struct_get_names(_own);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _o = _own[$ _k[_i]];
        if is_struct(_o) && _o[$ "kind"] == "look" && _known(_k[_i]) { array_push(_out, _k[_i]); }
    }
    return _out;
}

// AP-38: what the host's pictures set needs now. _host: our role; _mine: { hash (our set packed for the partner), rx (the partner's
// set built in), got (the set in art_rx.zip, art_rx.sha of the net part), tried (the set the last build took, art_rx.built),
// setup (the loader could not build it: its setup is older than AP-38, momi_mp/art_rx.setup) };
// _peer: the partner's out.json (arh, arx, arq; a build without AP-38 has none). Empty strings for none.
// send: the host's net part sends art_set.zip with the next world copy (not while she has it, built or only received: once);
// hint: tell her once it is here and builds in at the next start; drop: the host has no set, so a set of another host goes.
function mt_art_xfer(_host, _mine, _peer) {
    var _r = { send: false, hint: false, drop: false };
    if !is_struct(_peer) || !is_string(_peer[$ "arh"]) { return _r; }
    var _h = _peer.arh;
    if _host {
        _r.send = _mine.hash != "" && _h != _mine.hash && _peer[$ "arx"] != _mine.hash && _peer[$ "arq"] != _mine.hash;
    } else {
        _r.hint = _h != "" && _mine.got == _h && _mine.rx != _h && _mine.hash != _h && (_mine.tried != _h || _mine.setup);
        _r.drop = _h == "" && _mine.got != "";
    }
    return _r;
}

// ---------------------------------------------------------------- glue (needs the game)

function mt_looks_tab() {
    var _s = global.mt_lk;
    if _s.tab == undefined {
        try { _s.tab = fiddle_get("mt_art"); } catch (_e) { _s.tab = {}; show_debug_message("[MT] looks table: " + string(_e)); }
        if !is_struct(_s.tab) { _s.tab = {}; }
    }
    return _s.tab;
}

// [set] of the pictures mod (tools/art_build.py): { hash, rx }, empty strings without one.
function mt_art_set() {
    var _t = mt_looks_tab()[$ "set"];
    var _h = is_struct(_t) ? _t[$ "hash"] : undefined, _x = is_struct(_t) ? _t[$ "rx"] : undefined;
    return { hash: is_string(_h) ? _h : "", rx: is_string(_x) ? _x : "" };
}

// The first line of a small file in momi_mp (a hash), "" without one. Bounded: 64 hex characters.
function mt_art_hash_file(_name) {
    var _p = mp_dir() + "/" + _name;
    if !file_exists(_p) { return ""; }
    var _b = buffer_load(_p);
    // buffer_load returns a handle (user_data) in this runtime: no comparison with a number (the file exists, checked above)
    var _t = "";
    var _n = min(buffer_get_size(_b), 64);
    for (var _i = 0; _i < _n; _i++) {
        var _c = buffer_read(_b, buffer_u8);
        if !((_c >= 48 && _c <= 57) || (_c >= 97 && _c <= 102)) { break; }
        _t += string_char_at("0123456789abcdef", (_c <= 57) ? _c - 47 : _c - 86);
    }
    buffer_delete(_b);
    return (string_length(_t) == 64) ? _t : "";
}

// What we tell the partner (out.json arq): the set in art_rx.zip, read again every second by mt_art_xfer_tick.
function mt_art_got() { return global.mt_lk[$ "got"] ?? ""; }

// Every second (file_exists, file_delete): the send flag for the net part, the hint once per session, a stale set dropped.
function mt_art_xfer_tick() {
    var _s = global.mt_lk;
    _s.xt = (_s[$ "xt"] ?? 0) + 1;
    if _s.xt < 60 { return; }
    _s.xt = 0;
    var _flag = mp_dir() + "/mp_art_send";
    var _mine = mt_art_set();
    _mine.got = file_exists(mp_dir() + "/art_rx.zip") ? mt_art_hash_file("art_rx.sha") : "";
    _mine.tried = mt_art_hash_file("art_rx.built");
    _mine.setup = file_exists(mp_dir() + "/art_rx.setup");
    _s.got = _mine.got;
    var _r = mt_art_xfer(mp_is_host(), _mine, global[$ "mp_partner"]);
    if _r.send != file_exists(_flag) {
        if _r.send { var _b = buffer_create(1, buffer_fixed, 1); buffer_save(_b, _flag); buffer_delete(_b); } else { file_delete(_flag); }
    }
    if _r.drop { file_delete(mp_dir() + "/art_rx.zip"); file_delete(mp_dir() + "/art_rx.sha"); show_debug_message("[MT] pictures: the host has no set; the received one goes"); }
    if _r.hint && _s[$ "hinted"] != true {
        _s.hinted = true;
        // the loader builds it in: Linux at the start (net/setup.env), Windows when the game has ended (art_helper); else the setup does
        var _loader = file_exists(mp_dir() + "/net/setup.env") || file_exists(mp_dir() + "/art_helper");
        mp_presence_toast_text(mt_str((_loader && !_mine.setup) ? "art_next_start" : "art_run_setup"));
    }
}

function mt_looks_ersatz() { var _e = mt_looks_tab()[$ "ersatz"]; return is_struct(_e) ? _e : {}; }
function mt_looks_own() { var _o = mt_looks_tab()[$ "own"]; return is_struct(_o) ? _o : {}; }
function mt_looks_known(_n) { return is_string(_n) && PLAYER_ANIMATION_DATABASE.player_assets.get(_n) != undefined; }
function mt_looks_worn() { return ARI.animation_assets().assets.to_array(); }

function mt_looks_slot_any(_n) {
    var _s = mt_looks_slot_of(_n, struct_get_names(mt_looks_ersatz()));
    if _s != undefined { return _s; }
    var _m = PLAYER_ANIMATION_DATABASE.player_assets.get(_n);
    return (_m == undefined) ? undefined : _m.ui_slot;
}

function mt_looks_say(_key, _text) {
    if global.mt_lk.said[$ _key] != undefined { return; }
    global.mt_lk.said[$ _key] = true;
    mmapi_log_info(MT_MOD, "own pictures: " + _text);
    mmapi_log_flush(MT_MOD);
}

// The partner's appearance as this PC can draw it (MpManager.gml mp_update_ghost, before the game's deserialize).
function mt_looks_partner_app(_app) {
    var _r = mt_looks_fix(_app.assets, mt_looks_known, mt_looks_ersatz());
    var _slots = struct_get_names(mt_looks_ersatz());
    for (var _i = 0; _i < array_length(_r.miss); _i++) { // per slot, not per name: the names come from the network (a line each would flood the log)
        var _sl = mt_looks_slot_of(_r.miss[_i], _slots);
        mt_looks_say("p:" + _sl, "an own " + _sl + " part of the partner is not installed on this PC, the game's part of its slot instead");
    }
    return { assets: _r.a, skin_tone: _app[$ "skin_tone"], eyes: _app[$ "eyes"] };
}

// The body of player _name, cached (pictures never change while the game runs).
function mt_looks_body_for(_name, _partner = true) {
    var _key = (_partner ? "p|" : "m|") + _name;
    var _c = global.mt_lk.body[$ _key];
    if _c == undefined {
        var _p = mt_looks_body_prefix(mt_looks_own(), _name, _partner);
        if _p == undefined { return undefined; } // no body for this name: nothing cached (the partner's name comes from the network)
        _c = mt_looks_body_of(_p);
        if _c == undefined { mt_looks_say("b:" + _name, "the body of " + _name + " is not installed on this PC, the game's body instead"); }
        global.mt_lk.body[$ _key] = _c ?? -1;
    }
    return (_c == -1) ? undefined : _c;
}

// Sets the body again when the figure was built anew (its legs are not ours).
function mt_looks_body_keep(_par, _body) {
    if _body != undefined && _par.slots[AnimationSlot.BaseLegs].asset != _body[4][1] { mt_looks_body_set(_par, _body); }
}

// Wardrobe and save previews (Anchor.gml create_ari_node): a new figure each time. Her body only in a game (ARI); data with
// mt_who (a caller drawing the partner, AP-33) gets that player's body.
function mt_looks_ari_node(_parent, _data, _x, _y, _scale, _clip) {
    var _n = self.mt_lk_orig(_parent, _data, _x, _y, _scale, _clip);
    try {
        if ARI != undefined { mt_looks_body_set(_n.board_get("__par__"), mt_looks_body_for(_data[$ "mt_who"] ?? string(ARI.name), _data[$ "mt_who"] != undefined)); }
    } catch (_e) { mt_looks_say("node", "preview body failed: " + string(_e)); }
    return _n;
}

function mt_looks_wear(_arr) {
    var _paa = ARI.animation_assets();
    with obj_ari { _paa.assets.for_each(function(_a) { self.par.remove_asset(_a.name); }); }
    _paa.assets = ListFromArray(_arr);
    build_obj_ari_par_from(_paa);
}

// Once per loaded game, in the world: unlock the own parts (E3), put the record right (E5).
function mt_looks_settle() {
    var _ids = mt_looks_unlock_ids(mt_looks_own(), mt_looks_known), _n = 0;
    for (var _i = 0; _i < array_length(_ids); _i++) {
        if !ARI.cosmetic_unlocks.contains(_ids[_i]) { ARI.cosmetic_unlocks.insert(_ids[_i]); _n++; }
    }
    if _n > 0 { mt_looks_say("u:" + string(_n) + ":" + string(ARI.name), string(_n) + " own parts unlocked in this save"); }
    var _r = mt_looks_reconcile(mt_looks_worn(), global.mt_lk.rec, mt_looks_known, mt_looks_slot_any, mt_looks_ersatz());
    global.mt_lk.rec = _r.rec;
    for (var _i = 0; _i < array_length(_r.miss); _i++) { mt_looks_say("m:" + _r.miss[_i], "own part " + _r.miss[_i] + " is not installed, the game's part of its slot instead"); }
    for (var _i = 0; _i < array_length(_r.back); _i++) { mt_looks_say("k:" + _r.back[_i], "own part " + _r.back[_i] + " is installed again and worn"); }
    if _r.w != undefined { mt_looks_wear(_r.w); }
}

// From mt_frame, Solo too.
function mt_looks_tick() {
    if ANCHOR != undefined && ANCHOR[$ "mt_lk_orig"] == undefined {
        ANCHOR.mt_lk_orig = ANCHOR.create_ari_node;
        ANCHOR.create_ari_node = method(ANCHOR, mt_looks_ari_node);
    }
    if !instance_exists(obj_ari) || ARI == undefined { return; }
    mt_art_xfer_tick();
    var _s = global.mt_lk;
    if _s.ari == undefined { _s.ari = ARI; _s.done = false; }                  // the game mt_looks_load was for
    else if _s.ari != ARI { _s.ari = ARI; _s.done = false; _s.rec = []; }      // another game without our file (a New Game)
    if !_s.done { _s.done = true; mt_looks_settle(); }
    mt_looks_body_keep(obj_ari.par, mt_looks_body_for(string(ARI.name), false));
    if instance_exists(obj_mp_ghost) {
        var _b = mt_looks_body_for(mt_partner_name());
        with obj_mp_ghost { mt_looks_body_keep(self.par, _b); }
    }
}

// ---------------------------------------------------------------- per save (MpMenu.gml mt_modsave_data / mt_modsave_load)

function mt_looks_save(_d) {
    if ARI == undefined { return; }
    var _rec = mt_looks_rec_of(mt_looks_worn(), global.mt_lk.rec, mt_looks_known);
    if array_length(_rec) > 0 { _d.looks = _rec; }
}

function mt_looks_load(_data) {
    global.mt_lk.rec = mt_looks_rec_clean(is_struct(_data) ? _data[$ "looks"] : undefined);
    global.mt_lk.ari = undefined; // the next game in the world is this file's
    global.mt_lk.done = false;
}
