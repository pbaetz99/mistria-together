// AP-41 finds (plans/ap41-kinder-wachsen.md section 5): a toddler set down to play (MpKidsLive.gml "wander") looks for a ripe forage
// plant or a stack on the ground near it, picks it up and brings it to the nearest parent in the room (host or joiner). Only the host
// does it, in his room: the plant goes through the game's harvest (Crops.gml process_crop_harvest), a stack through instance_destroy;
// his scans send both to the joiner as for his own hand. What the child carries is in the farm list (ci, saved), so nothing is lost on
// a restart; the joiner gets her find once as event "kgv" (once-only, MpMutations.gml mp_ev_person_once, and her own id list).

#macro MT_KF_CELLS  10    // cells around the child it looks in
#macro MT_KF_REACH  10    // px: close enough to pick up
#macro MT_KF_GIVE   24    // px: close enough to hand over
#macro MT_KF_LOOK   180   // frames between looks
#macro MT_KF_CARRY  8     // items it carries at most

global.mt_kf = { got: {} }; // joiner: find ids taken this session

// ---------------------------------------------------------------- pure

// What a child carries, from the list (untrusted), or undefined: serialized items (LiveItem.gml serialize) with an item id.
function mt_kf_ci_clean(_c) {
    if (!is_array(_c) || array_length(_c) > MT_KF_CARRY) { return undefined; }
    for (var _i = 0; _i < array_length(_c); _i++) { if (!is_struct(_c[_i]) || !mt_kids_str(_c[_i][$ "item_id"], 64)) { return undefined; } }
    return _c;
}

// May the child look for something now (a toddler playing, finds left today, empty hands)?
function mt_kf_can_find(_k, _today) {
    var _p = _k[$ "pl"], _fd = _k[$ "fd"];
    return (_k[$ "s"] ?? 0) == 1 && is_struct(_p) && _p.m == "wander" && array_length(_k[$ "ci"] ?? []) == 0
        && (!is_struct(_fd) || _fd.d != _today || _fd.n < MT_KG_FINDS);
}

// One more find today.
function mt_kf_count(_k, _today) {
    var _fd = _k[$ "fd"];
    _k.fd = (is_struct(_fd) && _fd.d == _today) ? { d: _today, n: _fd.n + 1 } : { d: _today, n: 1 };
}

// The nearest of _at (parents' places { who, l, d, x, y }, undefined skipped) in room _loc (static) to _x, _y, or undefined.
function mt_kf_nearest(_at, _loc, _x, _y) {
    var _best = undefined, _bd = infinity;
    for (var _i = 0; _i < array_length(_at); _i++) {
        var _a = _at[_i];
        if (_a == undefined || _a.l != _loc || _a.d != -1) { continue; }
        var _d = point_distance(_x, _y, _a.x, _a.y);
        if (_d < _bd) { _bd = _d; _best = _a; }
    }
    return _best;
}

// Joiner: a find the host's child brought her. true when _ev was one.
function mt_kf_on_event(_ev) {
    if (_ev.k != "kgv") { return false; }
    if (mp_is_host()) { return true; } // only the host's children bring things
    var _id = _ev[$ "id"], _its = mt_kf_ci_clean(_ev[$ "its"]);
    if (!mt_kids_str(_id, 120) || _its == undefined || global.mt_kf.got[$ _id] != undefined) { return true; }
    global.mt_kf.got[$ _id] = true;
    for (var _i = 0; _i < array_length(_its); _i++) { mt_kf_give(_its[_i]); }
    mt_kf_toast(_ev[$ "kid"]);
    return true;
}

// ---------------------------------------------------------------- host

function mt_kf_give(_raw) {
    var _it = mt_kf_item(_raw);
    if (_it != undefined) { ARI.give_item(_it, 1); }
}

// A serialized item as a live one of this game, or undefined.
function mt_kf_item(_raw) {
    if (try_string_to_item_id(_raw.item_id) == undefined) { return undefined; }
    try { return deserialize_live_item(_raw); } catch (_e) { return undefined; }
}

function mt_kf_toast(_key) {
    var _k = is_string(_key) ? mt_kc_find(_key) : undefined;
    mp_mar_toast("kid_brought", [(_k == undefined) ? "" : _k.n]);
}

// Something to pick up near _x, _y: a ripe forage plant { ni, node, x, y } or a stack nobody else is taking { inst, x, y }; or undefined.
function mt_kf_look(_x, _y) {
    var _best = undefined, _bd = infinity;
    var _cx = floor(_x / 8), _cy = floor(_y / 8);
    for (var _i = max(0, _cx - MT_KF_CELLS); _i <= min(GRID.dims.x - 1, _cx + MT_KF_CELLS); _i++) {
        for (var _j = max(0, _cy - MT_KF_CELLS); _j <= min(GRID.dims.y - 1, _cy + MT_KF_CELLS); _j++) {
            var _ni = GRID.node_index_for_cell(_i, _j), _oid = GRID.node_object_id[_ni];
            if (_oid == undefined || object_id_to_object_category(_oid) != ObjectCategory.Crop) { continue; }
            var _n = GRID.node_parent[_ni];
            if (_n == undefined || !has_flag(_n.ctx, CropFlag.FORAGEABLE) || !can_interact(_n) || !instance_exists(_n.renderer)) { continue; }
            var _d = point_distance(_x, _y, _n.renderer.x, _n.renderer.y);
            if (_d < _bd) { _bd = _d; _best = { node: _n, ni: _ni, x: _n.renderer.x, y: _n.renderer.y }; }
        }
    }
    with (obj_item) {
        var _d2 = point_distance(_x, _y, self.x, self.y);
        if (_d2 < _bd && _d2 < MT_KF_CELLS * 8 && mt_kf_stack_ok(self)) {
            _bd = _d2; _best = { inst: self, x: self.x, y: self.y };
        }
    }
    return _best;
}

// A stack the child may take: at rest, not private quest loot, not given to someone lately (MpItems.gml), small enough to carry whole.
function mt_kf_stack_ok(_s) {
    var _g = _s[$ "mp_gid"];
    return _s.items.count() > 0 && _s.items.count() <= MT_KF_CARRY && !(_s[$ "mp_private"] ?? false) && (_s[$ "kill_timer"] ?? -1) == -1
        && (_s[$ "chase_player_counter"] ?? 0) == 0 && (_g == undefined || global.mp_items_taken[$ _g] == undefined);
}

// Pick up _f if it is still there: -> the serialized items, or undefined.
function mt_kf_take(_f, _card) {
    if (_f[$ "node"] != undefined) {
        var _n = _f.node;
        // still the plant it saw: a harvested node keeps its struct (only the renderer and the cells go), can_interact alone says yes
        if (GRID.node_parent[_f.ni] != _n || !instance_exists(_n.renderer) || !can_interact(_n) || !has_flag(_n.ctx, CropFlag.FORAGEABLE)) { return undefined; }
        var _out = [];
        for (var _c = max(1, _n.prototype.count); _c > 0; _c--) { array_push(_out, new LiveItem(_n.prototype.harvest).serialize()); }
        mp_harvest_by_hand(_n); // MpItems.gml: with the joiner's pick of the same plant one yield
        process_crop_harvest(_n, _card); // the game's harvest: the plant goes (his grid scan tells the joiner)
        return _out;
    }
    if (!instance_exists(_f.inst) || !mt_kf_stack_ok(_f.inst)) { return undefined; }
    var _a = _f.inst.items.to_array(), _o2 = [];
    for (var _i = 0; _i < array_length(_a) && _i < MT_KF_CARRY; _i++) { array_push(_o2, _a[_i].serialize()); }
    instance_destroy(_f.inst); // his item scan sends the pickup
    return _o2;
}

// The hand-over to parent _at (mt_kl_parent_at plus who): his inventory, or her event. Clears what the child carries in the same step.
function mt_kf_hand(_k, _at) {
    var _ci = _k.ci;
    _k.ci = undefined;
    if (_at.who == string(ARI.name)) {
        for (var _i = 0; _i < array_length(_ci); _i++) { mt_kf_give(_ci[_i]); }
        mt_kf_toast(_k.k);
        return;
    }
    mp_emit_event({ k: "kgv", to: mp_mar_pid(), id: _k.k + ":" + (_k[$ "cg"] ?? "0"), kid: _k.k, its: _ci });
}

// Host, each frame of a toddler at play (MpKidsLive.gml mt_kl_brain): find, pick up, bring. true: this frame belongs to it.
function mt_kf_brain(_o, _k) {
    var _ci = _k[$ "ci"];
    if (is_array(_ci) && array_length(_ci) > 0) {
        var _ats = [];
        for (var _i = 0; _i < array_length(_k.pa); _i++) {
            var _a = mt_kl_parent_at(_k.pa[_i]);
            if (_a != undefined) { _a.who = _k.pa[_i]; }
            array_push(_ats, _a);
        }
        var _at = mt_kf_nearest(_ats, CURRENT_LOCATION_ID, _o.x, _o.y);
        if (_at == undefined) { return false; } // nobody to bring it to here: play on and keep it
        if (point_distance(_o.x, _o.y, _at.x, _at.y) <= MT_KF_GIVE) {
            mt_kf_hand(_k, _at);
            _o.kl_path = [];
            mt_kl_busy(_o, AnimationName.Action, 30);
            return true;
        }
        if (_o.kl_t <= 0) { _o.kl_path = mt_kl_path(_o.x, _o.y, _at.x, _at.y); _o.kl_t = MT_KL_REPATH; }
        return mt_kl_walk(_o, mt_kl_speed(_k.s));
    }
    if (_o.kf == undefined) {
        _o.kf_t -= 1;
        if (_o.kf_t > 0 || !mt_kf_can_find(_k, mt_kg_today())) { return false; }
        _o.kf_t = MT_KF_LOOK;
        _o.kf = mt_kf_look(_o.x, _o.y);
        if (_o.kf == undefined) { return false; }
        _o.kl_path = mt_kl_path(_o.x, _o.y, _o.kf.x, _o.kf.y);
    }
    if (point_distance(_o.x, _o.y, _o.kf.x, _o.kf.y) <= MT_KF_REACH) {
        var _got = mt_kf_take(_o.kf, Cardinal.South);
        _o.kf = undefined;
        _o.kl_path = [];
        if (_got != undefined && array_length(_got) > 0) {
            _k.ci = _got;
            mt_kf_count(_k, mt_kg_today());
            _k.cg = string(_k.fd.d) + "." + string(_k.fd.n); // the find's id, fixed when picked up (handed over maybe a day later)
            mt_kl_busy(_o, AnimationName.Pickup, 30);
        }
        return true;
    }
    if (array_length(_o.kl_path) == 0) { _o.kf = undefined; return false; } // no way there
    return mt_kl_walk(_o, mt_kl_speed(_k.s));
}

// The first carried item's id, for the poses ("" for none).
function mt_kf_shown(_k) {
    var _ci = _k[$ "ci"];
    return (is_array(_ci) && array_length(_ci) > 0) ? _ci[0].item_id : "";
}

// Above its head what it carries: the host's from the list, the joiner's from the host's poses.
function mt_kf_draw_carry(_o, _sc) {
    var _r = global.mt_kl.in[$ _o.kid.k];
    var _it = mp_is_host() ? mt_kf_shown(_o.kid) : ((_r == undefined) ? "" : _r[4]);
    var _id = (_it == "") ? undefined : try_string_to_item_id(_it);
    if (_id != undefined) { draw_sprite(ITEM_PROTOTYPES[_id].icon_sprite, 0, _o.x - 8, _o.y - 40 * _sc - 16); }
}
