// Children (AP-17, B-30; docs/SYNC_MATRIX-1.0.md GM-S14, PF-07). Two kinds, as the players asked (12.12.2026):
// (a) With a villager spouse: the game's own system (Children.gml: the feather, the dream scenes great_bird_0/1, ARI.pending_child,
//     trigger_birth, the delivery scenes) runs in the game of the player who has the spouse. Per player through: the children facts
//     (mt_kids_fact, via MpRomance.gml mp_rom_fact), the dream scenes (MpRomance.gml mp_rom_scene), the delivery scenes (MpIntro.gml
//     MP_OWN_SCENES) and the joiner's children in her figure in the host's save (MpFarmhand.gml section npc: children, pending_child).
//     The partner sees them: each player publishes hers (out.json "kv"), the other game shows them at the farmhouse cradle (obj_mt_child).
// (b) With the partner (married, MpMarriage.gml): ours. One asks ("Wish for a child", Co-op tab) and says who carries it (me, you,
//     the stork, like the game's Utero Ari/Spouse/Stork); the other says yes or no (events mkq, mkr). Only the host writes: the
//     farm's list global.mt_kids { v, l, p } (p: the child on the way, due after MT_KIDS_DUE_DAYS) lives in his per-save file
//     (MpMenu.gml mt_modsave_data) and goes to the joiner in his out.json ("kd"; she takes it as it is). The birth is a step of the
//     host's tick, once (p is cleared in the same step). A child belongs to both (pa: both names) and lives in the host's farmhouse.
// Divorce (AP-13): the children stay on the farm. A player-marriage child is in the farm's list anyway. A villager's children move
// into it (mt_kids_keep_villager): the game's code reads NPCS[ARI.spouse()] for every child (Children.gml set_location,
// NewDay.gml:184), which a divorced player no longer has. The joiner hands hers over in her out.json ("kh") until the host's list
// holds them. No divorce while a child is on the way (mt_kids_divorce_blocked).
// Looks: fiddle/mt_kids.toml (the asset slot): the game's child looks, and own pictures that can be added there later without code.

#macro MT_KIDS_MAX        2     // children of one couple, as the game (child_0, child_1)
#macro MT_KIDS_LIST_MAX   16    // farm list entries at most (a longer list from out.json is not one of ours)
#macro MT_KIDS_DUE_DAYS   13    // as the game (Mist.gml great_bird_1: CALENDAR.time + days(13))
#macro MT_KIDS_ASK_FRAMES 1800  // our wish waits this long for an answer
#macro MT_KIDS_POLL       30
#macro obj_mt_child object("obj_mt_child")

function mt_kids_new() { return { v: 0, l: [], p: undefined, cr: false }; } // cr: the couple got its cradle (once, saved with the list)

// out: our open wish { u, f }; inq: the partner's wish { u, from, f, shown, pop }; hand: our villager children until the host holds them.
function mt_kq_new() { return { out: undefined, inq: undefined, hand: undefined, poll: 0, seen: false, tab: undefined, sprs: {}, nocradle: false }; }

global.mt_kids = mt_kids_new();
global.mt_kq = mt_kq_new();
global.mt_kids_other = []; // the partner's villager children (her out.json "kv")
global.mt_kids_bad = []; // entries of the save that did not check out, as they were: back into the file with every save

// ---------------------------------------------------------------- checks (pure)

function mt_kids_str(_s, _max) { return is_string(_s) && _s != "" && string_length(_s) <= _max; }

// One child as it travels: { k key, n name, c look, t skin tone, b birthday (game time), pa parents' names }. Rebuilt from known fields.
function mt_kid_clean(_k) {
    if !is_struct(_k) { return undefined; }
    var _n = _k[$ "n"], _b = _k[$ "b"];
    if (!mt_kids_str(_k[$ "k"], 64) || !mt_kids_str(_n, 40) || string_pos("\n", _n) != 0 || !mt_kids_str(_k[$ "c"], 40)
        || !mt_kids_str(_k[$ "t"], 16) || !is_real(_b) || _b != _b || abs(_b) > 1000000000000) { return undefined; }
    return mt_kg_clean(_k, { k: _k.k, n: _n, c: _k.c, t: _k.t, b: _b, pa: mt_kids_names(_k[$ "pa"]) }); // AP-41 fields (MpKidsGrow.gml)
}

// The parents: at most two short names.
function mt_kids_names(_src) {
    var _pa = [];
    for (var _i = 0; is_array(_src) && _i < array_length(_src) && array_length(_pa) < 2; _i++) {
        if mt_kids_str(_src[_i], 40) { array_push(_pa, _src[_i]); }
    }
    return _pa;
}

// _bad (only from the save, mt_kids_salvage): a child that does not check out goes there as it is and the others stay; without it the list is dropped whole.
function mt_kids_clean_list(_l, _bad = undefined) {
    if !is_array(_l) || array_length(_l) > MT_KIDS_LIST_MAX { return undefined; }
    var _o = [];
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _c = mt_kid_clean(_l[_i]);
        if _c == undefined {
            if _bad == undefined { return undefined; }
            array_push(_bad, _l[_i]);
            continue;
        }
        array_push(_o, _c);
    }
    return _o;
}

// The host's farm list from his out.json ("kd"); undefined when it is not one (then nothing changes).
function mt_kids_clean(_d) {
    if !is_struct(_d) || !is_real(_d[$ "v"]) { return undefined; }
    var _l = mt_kids_clean_list(_d[$ "l"]);
    if _l == undefined { return undefined; }
    var _o = { v: _d.v, l: _l, p: undefined, cr: _d[$ "cr"] == true };
    var _p = _d[$ "p"];
    if is_struct(_p) {
        if !is_real(_p[$ "due"]) || !mt_kids_str(_p[$ "u"], 40) { return undefined; }
        _o.p = { due: _p.due, u: _p.u, pa: mt_kids_names(_p[$ "pa"]) };
    }
    return _o;
}

// The farm's list from his save: what does not check out never costs the rest. It goes into _bad as it is and stays in the file (kids_bad).
function mt_kids_salvage(_d, _bad) {
    if _d == undefined { return mt_kids_new(); }
    var _o = mt_kids_clean(_d);
    if _o != undefined {
        if _o.v <= 0 && (array_length(_o.l) > 0 || _o.p != undefined) { array_push(_bad, _d); _o.v = 1; } // a list with 0 is not saved (mt_kids_save): the children stay, the damaged entry too
        return _o;
    }
    _o = mt_kids_new();
    var _l = is_struct(_d) ? mt_kids_clean_list(_d[$ "l"], _bad) : undefined;
    if _l == undefined { array_push(_bad, _d); return _o; }
    _o.l = _l;
    _o.cr = _d[$ "cr"] == true;
    _o.v = is_real(_d[$ "v"]) ? max(1, _d.v) : 1; // as above
    var _p = mt_kids_clean({ v: 1, l: [], p: _d[$ "p"] });
    if _p == undefined { array_push(_bad, _d.p); } else { _o.p = _p.p; }
    return _o;
}

function mt_kids_has(_l, _k) {
    for (var _i = 0; _i < array_length(_l); _i++) { if _l[_i].k == _k { return true; } }
    return false;
}

// The game's children facts (Children.gml report_children_facts, the feather talk, the dream scene): each player's with her spouse.
function mt_kids_fact(_name) {
    if (array_contains(["ari_holding_child", "spouse_holding_child", "child_is_held", "ari_has_child", "ari_has_infant", "ari_has_toddler",
        "child_in_utero", "ari_utero", "spouse_utero", "stork_utero", "child_born_today", "spouse_can_carry_child",
        "family_planning_gate", "pending_stork_visit", "utero_choice"], _name)) { return true; }
    return string_pos("child_0_", _name) == 1 || string_pos("child_1_", _name) == 1;
}

// ---------------------------------------------------------------- what travels

// Our villager children in the travelling shape (key per player and look). _all: also the one on our back.
function mt_kids_mine(_all) {
    var _o = [], _l = ARI.children;
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _c = _l[_i];
        if _all != true && _c.location == ChildLocation.WithAri { continue; } // on our back: the partner sees it there, not at the cradle too
        var _look = child_id_to_string(_c.id);
        array_push(_o, { k: "v:" + string(ARI.name) + ":" + _look, n: string(_c.name), c: _look,
                         t: child_skin_tone_to_string(_c.skin_tone), b: _c.birthday, pa: [string(ARI.name)] });
    }
    return _o;
}

// The child on our back as the figure asset the game puts on us (AriUtils.gml handle_child_on_par). It is no part of animation_assets, so the
// appearance does not carry it: it rides as "kb" and the partner's figure wears it (obj_mp_ghost.gml, MpManager.gml mp_update_ghost).
function mt_kids_back_mine() {
    var _c = ARI.held_child();
    return (_c == undefined) ? undefined : _c.get_player_asset();
}

// Only the game's own baby_back assets go onto a figure (an unknown name would break the draw).
function mt_kids_back_ok(_n) {
    if !is_string(_n) { return false; }
    for (var _i = 0; _i < ChildId.LEN; _i++) {
        for (var _t = 0; _t < ChildSkinTone.LEN; _t++) {
            if _n == "baby_back_" + child_id_to_string(_i) + "_" + child_skin_tone_to_string(_t) { return true; }
        }
    }
    return false;
}

// Her figure wears _n (or none). Taking it off asks for a look rebuild, which gives her back gear back.
function mt_kids_back_set(_g, _n) {
    var _want = mt_kids_back_ok(_n) ? _n : "";
    if _g.mt_kb == _want { return; }
    if _g.mt_kb != "" { _g.par.remove_asset(_g.mt_kb); _g.mp_appearance_key = ""; }
    if _want != "" { _g.par.set_asset(_want, 1); }
    _g.mt_kb = _want;
}

// For out.json (MpMarriage.gml mp_bond_publish). kdv: this side knows children (an older partner has none).
function mt_kids_publish(_s) {
    _s.kdv = 1;
    if mp_is_host() { _s.kd = global.mt_kids; }
    _s.kv = mt_kids_mine(false);
    _s.kl = mt_kl_out(); // AP-41: the poses of the children in the host's room (MpKidsLive.gml)
    var _h = global.mt_kq.hand;
    if _h != undefined { _s.kh = _h; }
}

// The partner's out.json, read with every marriage poll. Joiner: the host's list as it is (he decides; his save may be older).
// Host: children she hands over after a villager divorce, once each (key).
function mt_kids_reconcile() {
    var _p = global.mp_partner;
    if !is_struct(_p) { return; }
    global.mt_kids_other = mt_kids_clean_list(_p[$ "kv"]) ?? [];
    var _q = global.mt_kq;
    if mp_is_host() {
        var _h = mt_kids_clean_list(_p[$ "kh"]);
        if _h != undefined { mt_kids_adopt(mt_kids_not_ours(_h, array_concat(mt_kids_mine(true), global.mt_kids.l))); }
        return;
    }
    var _d = mt_kids_clean(_p[$ "kd"]);
    if _d == undefined { return; }
    var _old = global.mt_kids;
    if _q.seen {
        mt_kg_notice(_old.l, _d.l); // a child a stage older (AP-41)
        if _old.p == undefined && _d.p != undefined { mp_mar_toast("kid_due"); }
        for (var _i = 0; _i < array_length(_d.l); _i++) {
            if !mt_kids_has(_old.l, _d.l[_i].k) && _d.l[_i].b >= CALENDAR.time - days(1) { mp_mar_toast("kid_born", [_d.l[_i].n]); }
        }
    }
    _q.seen = true;
    global.mt_kids = _d;
    var _hd = _q.hand;
    if _hd == undefined { return; }
    var _kv = mt_kids_clean_list(_p[$ "kv"]) ?? [];
    if array_length(mt_kids_not_ours(_hd, array_concat(_d.l, _kv))) == 0 { _q.hand = undefined; } // the host holds them now (or they were his)
}

// The children of _h that no child of _ref is (same look and birthday): a copy of the host's own child in her game is not a new one.
function mt_kids_not_ours(_h, _ref) {
    var _o = [];
    for (var _i = 0; _i < array_length(_h); _i++) {
        var _dup = false;
        for (var _j = 0; _j < array_length(_ref); _j++) { if _ref[_j].c == _h[_i].c && _ref[_j].b == _h[_i].b { _dup = true; } }
        if !_dup { array_push(_o, _h[_i]); }
    }
    return _o;
}

// What this game shows at the cradle (obj_mt_child): the farm's list and the partner's villager children. Our own villager
// children the game draws itself.
// The partner's villager children only in the partner's house (AP-34, MpHouse2.gml); the farm's own children in every house.
function mt_kids_shown() {
    var _o = [], _l = global.mt_kids.l, _x = global.mt_kids_other;
    for (var _i = 0; _i < array_length(_l); _i++) { array_push(_o, _l[_i]); }
    if !mt_h2_kid_room(mt_role() != "join", mt_h2_family_here(), mt_h2_is_room(CURRENT_LOCATION_ID)) { return _o; }
    for (var _j = 0; _j < array_length(_x); _j++) { if !mt_kids_has(_o, _x[_j].k) { array_push(_o, _x[_j]); } }
    return _o;
}

// ---------------------------------------------------------------- the wish (player marriage)

function mt_kids_partner_ok() {
    var _p = global.mp_partner;
    return is_struct(_p) && _p[$ "kdv"] != undefined && (mp_is_host() || global.mt_kq.seen);
}

function mt_kids_pair_count() {
    var _n = 0, _l = global.mt_kids.l, _a = string(ARI.name), _b = mt_partner_name();
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _pa = _l[_i].pa;
        if array_length(_pa) == 2 && array_contains(_pa, _a) && array_contains(_pa, _b) { _n++; }
    }
    return _n;
}

// Would a yes to a wish still hold now?
function mt_kids_fits() {
    return mp_bond_married() && mt_kids_partner_ok() && global.mt_kids.p == undefined && mt_kids_pair_count() < MT_KIDS_MAX;
}

function mt_kids_can_wish() {
    return mt_kids_fits() && global.mt_kq.out == undefined && global.mt_kq.inq == undefined;
}

// _u: who carries the child, seen from the one who asks: "me", "you" or "stork".
function mt_kids_wish(_u) {
    if !mt_kids_can_wish() || !array_contains(["me", "you", "stork"], _u) { return false; }
    global.mt_kq.out = { u: _u, f: mp_mar_fc() };
    mp_emit_event({ k: "mkq", to: mp_mar_pid(), u: _u, from: string(ARI.name) });
    return true;
}

// The carrier's name ("stork" stays). _mine: we asked, so "me" is us.
function mt_kids_carrier(_u, _mine) {
    if _u == "stork" { return "stork"; }
    return ((_u == "me") == _mine) ? string(ARI.name) : mt_partner_name();
}

// Host only, once per farm: the vanilla cradle comes by Landen's letter (baby_is_due reads ARI.pending_child, which a player couple never has),
// so the host gets the item itself (bag, else at his feet) and a toast. Not when a cradle stands or was given before.
function mt_kids_cradle_gift() {
    var _d = global.mt_kids;
    if !mp_is_host() || _d.cr == true { return; }
    try {
        if find_cradle() == undefined {
            ARI.give_item(string_to_item_id("baby_cradle"), 1);
            mp_mar_toast("kid_cradle_gift");
        }
        _d.cr = true; // only after the give went through: a throw tries again at the next poll and never aborts the caller
    } catch (_e) { show_debug_message("[MT] kids cradle gift failed: " + string(_e)); }
}

// Host only: the child is on its way. Returns true when it was set.
function mt_kids_conceive(_carrier) {
    if !mp_is_host() || !mt_kids_fits() { return false; } // still married, nothing on the way, room for one more
    var _d = global.mt_kids;
    _d.p = { due: CALENDAR.time + days(MT_KIDS_DUE_DAYS), u: _carrier, pa: [string(ARI.name), mt_partner_name()] };
    _d.v += 1;
    mt_kids_cradle_gift();
    mp_mar_toast("kid_due");
    return true;
}

// A button of the wish window, or a window closed without one (No). Only the host writes the list.
function mt_kids_answer(_y) {
    var _q = global.mt_kq.inq;
    if _q == undefined { return; }
    global.mt_kq.inq = undefined;
    var _ok = _y == true && mt_kids_fits();
    if _ok && mp_is_host() { _ok = mt_kids_conceive(mt_kids_carrier(_q.u, false)); }
    mp_emit_event({ k: "mkr", to: mp_mar_pid(), y: _ok, u: _q.u });
}

// true when _ev was a children event (MpMarriage.gml mp_marriage_on_event passes them here).
function mt_kids_on_event(_ev, _pid) {
    if _ev.k != "mkq" && _ev.k != "mkr" { return false; }
    var _q = global.mt_kq;
    var _u = _ev[$ "u"];
    if !array_contains(["me", "you", "stork"], _u) { return true; }
    if _ev.k == "mkq" {
        if _q.inq != undefined || _q.out != undefined || !mt_kids_fits() {
            mp_emit_event({ k: "mkr", to: string(_pid), y: false, u: _u });
        } else {
            _q.inq = { u: _u, from: mt_kids_str(_ev[$ "from"], 40) ? _ev.from : mt_partner_name(), f: mp_mar_fc(), shown: false, pop: undefined };
        }
        return true;
    }
    if _q.out == undefined || _q.out.u != _u { return true; } // an answer we do not wait for (a copy, or after our timeout)
    _q.out = undefined;
    if _ev[$ "y"] != true { mp_mar_toast("not_ready", [mt_partner_name()]); return true; }
    if mp_is_host() && !mt_kids_conceive(mt_kids_carrier(_u, true)) { mp_mar_toast("not_ready", [mt_partner_name()]); }
    return true;
}

// ---------------------------------------------------------------- birth (host)

// The first look of the table no child of the farm has yet (then from the start again).
function mt_kids_pick_look(_l) {
    var _looks = mt_kids_looks();
    for (var _i = 0; _i < array_length(_looks); _i++) {
        var _used = false;
        for (var _j = 0; _j < array_length(_l); _j++) { if _l[_j].c == _looks[_i] { _used = true; } }
        if !_used { return _looks[_i]; }
    }
    return _looks[0]; // every look taken: the first again (names may repeat then)
}

// Host, every poll: the child on its way is born once its day has come. Returns the new child, else undefined.
function mt_kids_birth_step() {
    var _d = global.mt_kids, _p = _d.p;
    if mp_is_host() && array_length(_d.l) > 0 { mt_kids_cradle_gift(); } // farms with children from before this fix
    if !mp_is_host() || _p == undefined || CALENDAR.time < _p.due || array_length(_d.l) >= MT_KIDS_LIST_MAX { return undefined; }
    var _c = mt_kids_pick_look(_d.l);
    var _key = "p" + string(_d.v + 1) + ":" + _c;
    var _kid = { k: _key, n: mt_kids_look_name(_c), c: _c, t: mt_kids_look_tone(_c), b: CALENDAR.time, pa: _p.pa };
    array_push(_d.l, _kid);
    _d.p = undefined;
    _d.v += 1;
    mt_kids_cradle_gift(); // a farm from before this fix gets it at the birth
    mp_mar_toast("kid_born", [_kid.n]);
    return _kid;
}

// Host: children that stay on the farm (a villager divorce), each key once.
function mt_kids_adopt(_l) {
    var _d = global.mt_kids, _new = false;
    for (var _i = 0; _i < array_length(_l); _i++) {
        if mt_kids_has(_d.l, _l[_i].k) || array_length(_d.l) >= MT_KIDS_LIST_MAX { continue; }
        var _c = _l[_i];
        array_push(_d.l, { k: _c.k, n: _c.n, c: _c.c, t: _c.t, b: _c.b, pa: _c.pa }); // growth and care are the host's (AP-41 mt_kg_upgrade)
        _new = true;
    }
    if _new { _d.v += 1; }
}

// ---------------------------------------------------------------- divorce (MpMarriage.gml)

// _kind "p" the partner, "n" a villager: no divorce while a child of that marriage is on the way.
function mt_kids_divorce_blocked(_kind) {
    if _kind == "p" { return global.mt_kids.p != undefined; }
    return ARI.pending_child != undefined;
}

// Before a villager divorce: her villager children move to the farm's list and leave the game's (see the head of this file).
function mt_kids_keep_villager() {
    var _mine = mt_kids_mine(true);
    if array_length(_mine) == 0 { return; }
    if mp_is_host() { mt_kids_adopt(_mine); } else { global.mt_kq.hand = _mine; } // hers: in out.json until the host holds them
    ARI.children = [];
    report_children_facts();
    mt_kids_rebuild();
}

// A child on her back goes from the figure, as set_location does (Children.gml).
function mt_kids_rebuild() {
    try { build_obj_ari_par_from(ARI.animation_assets()); } catch (_e) { show_debug_message("[MT] kids: figure rebuild failed: " + string(_e)); }
}

// Children without a villager spouse would crash the next new day (NewDay.gml:184 NPCS[spouse]). With romance per player they
// are hers: they go to the farm's list like at a divorce. On a shared-romance farm they are a copy of the host's (his divorce put
// them in the farm's list): only cleared.
// A child on the way goes: its birth and the dream before it ask for spouse() and crash without one (Std.gml:918). The game has no divorce;
// its one path that takes a spouse away clears pending_child too (BuggerInitialize.gml set_spouse).
function mt_kids_orphans() {
    if ARI.spouse() != undefined { return; }
    if ARI.pending_child != undefined || T2R.read("pending_stork_visit") == true {
        show_debug_message("[MT] kids: a child on the way without a spouse dropped");
        ARI.pending_child = undefined;
        T2R.write("pending_stork_visit", undefined);
        T2R.write("utero_choice", undefined);
        report_children_facts();
    }
    if array_length(ARI.children) == 0 { return; }
    if mp_hearts_own() { mt_kids_keep_villager(); return; }
    show_debug_message("[MT] kids: children without a spouse dropped from this game");
    ARI.children = [];
    report_children_facts();
    mt_kids_rebuild();
}

// ---------------------------------------------------------------- looks (fiddle/mt_kids.toml)

function mt_kids_tab() {
    var _q = global.mt_kq;
    if _q.tab == undefined {
        try { _q.tab = fiddle_get("mt_kids"); } catch (_e) { _q.tab = { looks: [] }; show_debug_message("[MT] kids table: " + string(_e)); }
    }
    return _q.tab;
}

function mt_kids_own(_c) {
    var _o = mt_kids_tab()[$ "own"];
    return is_struct(_o) ? _o[$ _c] : undefined;
}

function mt_kids_looks() {
    var _l = mt_kids_tab()[$ "looks"];
    return (is_array(_l) && array_length(_l) > 0) ? _l : ["ellie"];
}

function mt_kids_look_name(_c) {
    var _o = mt_kids_own(_c);
    if is_struct(_o) && is_string(_o[$ "name"]) { return _o.name; }
    try { return local_get(CHILDREN[string_to_child_id(_c)].name); } catch (_e) { return _c; } // as the Child constructor
}

// As trigger_birth: the host's skin tone against the look's threshold.
function mt_kids_look_tone(_c) {
    try {
        var _p = CHILDREN[string_to_child_id(_c)];
        return child_skin_tone_to_string(ARI.animation_assets().skin_tone >= _p.tone_threshold ? ChildSkinTone.Darker : ChildSkinTone.Lighter);
    } catch (_e) { return child_skin_tone_to_string(ChildSkinTone.Lighter); }
}

// The sprite of a child: an own picture of the table, else the game's (Children.gml Child.get_sprite), else none.
function mt_kids_sprite(_kid) {
    var _q = global.mt_kq, _key = _kid.c + "/" + _kid.t, _s = _q.sprs[$ _key];
    if _s != undefined { return _s; }
    _s = -1;
    var _o = mt_kids_own(_kid.c);
    if is_struct(_o) && is_string(_o[$ "sprite"]) { _s = mp_exfg_asset(_o.sprite) ?? -1; }
    if _s == -1 {
        try {
            var _ch = new Child(string_to_child_id(_kid.c), _kid.b, string_to_child_skin_tone(_kid.t));
            _s = _ch.get_sprite("idle_south");
        } catch (_e) { _s = -1; }
    }
    _q.sprs[$ _key] = _s;
    return _s;
}

// ---------------------------------------------------------------- the farmhouse (obj_mt_child)

// The cradle's place in the home room we stand in, or undefined (8 px cells, Grid.gml:78).
function mt_kids_cradle_pos() {
    if !is_home_location(CURRENT_LOCATION_ID) { return undefined; }
    return mt_h2_cradle_here(); // the cradle of this room: find_cradle takes the first home room's, with her house that may be the other one
}

// Where child _j stands: in front of the cradle (3x4 cells of 8 px from its top-left _pos). Inside its sprite a child is hidden behind it.
function mt_kids_spot(_pos, _j) { return { x: _pos.x + 8 + 16 * _j, y: _pos.y + 36 }; }

// One instance per shown child where it is in this room: beside the cradle, or (AP-41, from toddler on) at its place on the farm list
// (MpKidsLive.gml mt_kl_spot); none elsewhere. An instance that is there keeps its own position (it walks).
function mt_kids_spawn_step() {
    var _shown = mt_kids_shown(), _pos = (array_length(_shown) > 0) ? mt_kids_cradle_pos() : undefined;
    var _on = mt_rule_kids_grow() && CURRENT_DYN_INDEX == undefined, _spots = {};
    for (var _j = 0; _j < array_length(_shown); _j++) {
        _spots[$ _shown[_j].k] = mt_kl_spot(_shown[_j], CURRENT_LOCATION_ID, _on, (_pos == undefined) ? undefined : mt_kids_spot(_pos, _j));
    }
    for (var _i = instance_number(obj_mt_child) - 1; _i >= 0; _i--) {
        var _o = instance_find(obj_mt_child, _i);
        if _spots[$ _o.kid.k] == undefined { instance_destroy(_o); }
    }
    if _pos == undefined && array_length(_shown) > 0 && is_home_location(CURRENT_LOCATION_ID) && !global.mt_kq.nocradle {
        global.mt_kq.nocradle = true;
        mp_mar_toast("kid_cradle");
    }
    for (var _j = 0; _j < array_length(_shown); _j++) {
        var _k = _shown[_j], _at = _spots[$ _k.k], _n = undefined;
        if _at == undefined { continue; }
        for (var _m = 0; _m < instance_number(obj_mt_child); _m++) {
            var _x = instance_find(obj_mt_child, _m);
            if _x.kid.k == _k.k { _n = _x; }
        }
        if _n == undefined {
            _n = instance_create_layer(_at.x, _at.y, "Instances", obj_mt_child);
            var _s = mt_kids_sprite(_k);
            if _s != -1 { _n.sprite_index = _s; }
        }
        _n.kid = _k;
        mt_kl_par_sync(_n); // AP-41: the body of its stage, or the baby picture (MpKidsLive.gml)
    }
}

// Interact on a child: its name and age, and a heart.
function mt_kids_greet(_kid) {
    if _kid == undefined { return; }
    var _age = max(0, (CALENDAR.time - _kid.b) div days(1));
    if is_real(_kid[$ "s"]) && is_real(_kid[$ "h"]) && mt_rule_kids_grow() { // AP-41: stage and mood
        mp_mar_toast("kid_hello_grow", [_kid.n, mt_str("kid_stage_" + string(_kid.s)), mt_str(mt_kc_mood_key(_kid.h))]);
        return;
    }
    mp_mar_toast("kid_hello", [_kid.n, _age]);
    obj_ari.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
}

// ---------------------------------------------------------------- windows and tick

// Co-op tab rows (MpMenu.gml), one per way: a game popup spaces two buttons at most (PopupMenu.gml:58-102). Shown while married
// to the partner; a tap says what happened (mt_kids_wish_tap).
function mt_kids_rows(_menu, _row) {
    if !mp_bond_married() { return; }
    _menu.element(ANCHOR.wrap_for_local(mt_str("row_kid_me")), _row, true).set_tap_callback(mt_kids_wish_tap, ["me"]);
    _menu.element(ANCHOR.wrap_for_local(mt_tr("row_kid_you", [mt_partner_name()])), _row, true).set_tap_callback(mt_kids_wish_tap, ["you"]);
    _menu.element(ANCHOR.wrap_for_local(mt_str("row_kid_stork")), _row, true).set_tap_callback(mt_kids_wish_tap, ["stork"]);
}

// Why a wish cannot go out now (a toast key), or undefined.
function mt_kids_why() {
    if !mp_bond_married() { return "kid_why_married"; }
    if !mt_kids_partner_ok() { return "kid_why_partner"; }
    if global.mt_kids.p != undefined { return "kid_why_due"; }
    if mt_kids_pair_count() >= MT_KIDS_MAX { return "kid_why_two"; }
    if global.mt_kq.out != undefined || global.mt_kq.inq != undefined { return "kid_why_open"; }
    return undefined;
}

function mt_kids_wish_tap(_u) {
    if mt_kids_wish(_u) { mp_mar_toast("kid_asked", [mt_partner_name()]); return; }
    mp_mar_toast(mt_kids_why() ?? "kid_why_open", [mt_partner_name()]);
}

function mt_kids_show_wish(_q) {
    _q.shown = true;
    var _who = (_q.u == "stork") ? mt_str("kid_by_stork") : ((_q.u == "me") ? mt_tr("kid_by", [_q.from]) : mt_str("kid_by_you"));
    try {
        var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr("kid_q", [_q.from, _who])));
        _p.create_button("misc_local/no", mt_kids_answer, [false]);
        _p.create_button("misc_local/yes", mt_kids_answer, [true]);
        _p.spawn();
        mp_popup_arm(_p);
        _q.pop = _p;
    } catch (_e) {
        show_debug_message("[MT] kids question failed: " + string(_e));
        mt_kids_answer(false);
    }
}

// From mp_marriage_tick (sync tick, a role on, Ari in the world).
function mt_kids_tick() {
    var _q = global.mt_kq, _fc = mp_mar_fc();
    if _q.inq != undefined {
        var _i = _q.inq;
        if _i.shown {
            if _i.pop != undefined && _i.pop[$ "close_requested"] == true { mt_kids_answer(false); } // closed without a button: No
            else if _fc - _i.f > MT_KIDS_ASK_FRAMES { _q.inq = undefined; mp_mar_close_window(_i); } // the asker gave up: no late yes
        } else if mp_mar_idle() {
            mt_kids_show_wish(_i);
        } else if _fc - _i.f > MP_MAR_SEEN_FRAMES {
            mt_kids_answer(false);
        }
    }
    if _q.out != undefined && _fc - _q.out.f > MT_KIDS_ASK_FRAMES {
        _q.out = undefined;
        mp_mar_toast("no_answer", [mt_partner_name()]);
    }
    if !mp_is_host() { try { mt_kl_take(); } catch (_et) { show_debug_message("[MT] kids poses failed: " + string(_et)); } } // AP-41: the host's poses (MpKidsLive.gml)
    if _fc - _q.poll < MT_KIDS_POLL { return; }
    _q.poll = _fc;
    try { mt_kc_tick(current_time()); } catch (_ec) { show_debug_message("[MT] kids care tick failed: " + string(_ec)); } // AP-41: her ask without an answer gives the item back
    try {
        mt_kids_orphans();
        mt_kids_reconcile();
        mt_kids_birth_step();
        mt_kg_step(); // AP-41: growth and happiness, once per day (MpKidsGrow.gml)
        if mp_is_host() { mt_kl_host_poll(); mt_kt_host_poll(); } // AP-41: places, looks, followers in another room (MpKidsLive.gml)
        mt_kids_spawn_step();
    } catch (_e) { show_debug_message("[MT] kids tick failed: " + string(_e)); }
}

// ---------------------------------------------------------------- per save (host)

// Hers: the villager children she still hands over (mt_kids_keep_villager), so a restart loses none.
function mt_kids_save(_d) {
    if mt_role() != "join" && global.mt_kids.v > 0 { _d.kids = global.mt_kids; } // the host's farm, also saved while he plays solo
    if mt_role() == "join" && global.mt_kq.hand != undefined { _d.kh = global.mt_kq.hand; }
    if array_length(global.mt_kids_bad) > 0 { _d.kids_bad = global.mt_kids_bad; }
}

// Also resets (title, another save). What does not check out is kept aside, never dropped (mt_kids_salvage).
function mt_kids_load(_data) {
    var _bad = is_struct(_data) ? _data[$ "kids_bad"] : undefined;
    _bad = is_array(_bad) ? array_concat([], _bad) : []; // a copy: the same data may be loaded twice (MpLegacy.gml)
    global.mt_kids = mt_kids_salvage(is_struct(_data) ? _data[$ "kids"] : undefined, _bad);
    var _tab = global.mt_kq.tab;
    global.mt_kq = mt_kq_new();
    global.mt_kq.tab = _tab;
    global.mt_kq.hand = mt_kids_clean_list(is_struct(_data) ? _data[$ "kh"] : undefined, _bad);
    global.mt_kids_bad = _bad;
    if array_length(_bad) > 0 { show_debug_message("[MT] kids: " + string(array_length(_bad)) + " damaged entries of the save kept aside (kids_bad)"); }
    global.mt_kids_other = [];
}

// ---------------------------------------------------------------- the joiner's figure (MpFarmhand.gml section npc)

// Her villager children and pregnancy as the game saves them (SaveGame.gml player.children, pending_child).
function mt_kids_fh_read() {
    var _l = [];
    for (var _i = 0; _i < array_length(ARI.children); _i++) {
        var _c = ARI.children[_i];
        array_push(_l, { id: child_id_to_string(_c.id), name: _c.name, skin_tone: child_skin_tone_to_string(_c.skin_tone),
                         location: child_location_to_string(_c.location), stage: child_stage_to_string(_c.stage), birthday: _c.birthday });
    }
    var _p = ARI.pending_child;
    return { children: _l, pending_child: (_p == undefined) ? undefined : { utero: utero_to_string(_p.utero), due_date: _p.due_date },
             kfacts: { fpg: T2R.read("family_planning_gate"), psv: T2R.read("pending_stork_visit"), uch: T2R.read("utero_choice") } };
}

// As LoadGame.gml:217 and :485, after her villager statuses are set (ARI.spouse() is known for set_location).
// A figure from before 1.0 has no children: she has none (what her game held may be the host's). Without a spouse none are set
// (the game's code needs one for every child); one child on her back at most (Ari.gml:947).
function mt_kids_fh_apply(_d) {
    var _o = [], _l = _d[$ "children"] ?? [], _held = false;
    for (var _i = 0; ARI.spouse() != undefined && _i < array_length(_l); _i++) {
        var _v = _l[_i];
        var _c = new Child(string_to_child_id(_v.id), _v.birthday, string_to_child_skin_tone(_v.skin_tone));
        _c.name = _v.name;
        _c.stage = string_to_child_stage(_v.stage);
        var _loc = string_to_child_location(_v.location);
        if _loc == ChildLocation.WithAri { if _held { _loc = ChildLocation.InCradle; } _held = true; }
        _c.set_location(_loc);
        array_push(_o, _c);
    }
    ARI.children = _o;
    var _p = _d[$ "pending_child"];
    ARI.pending_child = (_p == undefined || ARI.spouse() == undefined) ? undefined : { due_date: _p.due_date, utero: string_to_utero(_p.utero) };
    var _f = _d[$ "kfacts"];
    if is_struct(_f) {
        T2R.write("family_planning_gate", _f[$ "fpg"]);
        T2R.write("pending_stork_visit", _f[$ "psv"]);
        T2R.write("utero_choice", _f[$ "uch"]);
    }
    report_children_facts();
}
