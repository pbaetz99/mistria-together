// AP-41 care (plans/ap41-kinder-wachsen.md section 2): play, hug, feed, gift at a child (obj_mt_child) from either parent. The host
// decides (MpKidsGrow.gml mt_kg_care: each kind once per child and day). The joiner asks with "kcq" under her claim token (AP-24,
// MpClaims.gml) and holds the item she gives until the answer "kcr"; a no, a new claim epoch or no answer in MT_KC_WAIT_MS gives it back.
// shortcut: an answer lost after the host said yes and before she heard it gives the item back as well (one food item twice); a
// decision ledger like the pet treat's (MpPetFeed.gml) would close that, if the lab ever shows it.

#macro MT_KC_WAIT_MS 15000

global.mt_kc = { pend: undefined, seq: 0 }; // joiner: the one open ask { id, kid, a, ce, item, t }

// ---------------------------------------------------------------- pure

function mt_kc_find(_key) {
    var _l = global.mt_kids.l;
    for (var _i = 0; _i < array_length(_l); _i++) { if (_l[_i].k == _key) { return _l[_i]; } }
    return undefined;
}

// Host: care _a for the child _key. _edible: the given item is food (feed only); _gift: it may be given (gift only, as the game's
// gifts: prototype.giftable); _fav: a favourite (gift only).
// -> "ok", or why not: "off" (rule), "gone" (no such child), "food" (feed without food), "done" (already today), "kind"
function mt_kc_decide(_key, _a, _edible, _fav, _gift) {
    if (mt_rule("kids_grow") == false) { return "off"; }
    if (!is_string(_a) || mt_kg_care_kinds()[$ _a] == undefined) { return "kind"; }
    var _k = mt_kc_find(_key);
    if (_k == undefined) { return "gone"; }
    if (_a == "feed" && _edible != true) { return "food"; }
    if (_a == "gift" && _gift != true) { return "kind"; }
    var _today = mt_kg_today();
    mt_kg_upgrade(_k, _today);
    mt_kg_settle(_k, _today); // past days first, so the day's decay does not eat this care (mt_kg_step may not have run yet)
    if (!mt_kg_care(_k, _a, _today, _a == "gift" && _fav == true)) { return "done"; }
    global.mt_kids.v += 1;
    return "ok";
}

// The mood words of happiness _h.
function mt_kc_mood_key(_h) {
    if (_h >= 75) { return "kid_mood_great"; }
    if (_h >= MT_KG_HAPPY) { return "kid_mood_good"; }
    if (_h >= MT_KG_LOW) { return "kid_mood_low"; }
    return "kid_mood_sad";
}

// A care event (MpMarriage.gml mp_marriage_on_event routes kcq and kcr here). Returns true when it was one.
function mt_kc_on_event(_ev, _pid) {
    if (_ev.k == "kcq") {
        if (!mp_is_host()) { return true; }
        var _it = _ev[$ "it"];
        var _why = (is_string(_ev[$ "kid"]) && is_string(_ev[$ "a"]))
            ? (_ev.a == "wear" ? mt_kw_decide(_ev.kid, _ev[$ "cl"], mt_kw_partner_has, mt_kw_info) : (array_contains(["come", "stay"], _ev.a) ? mt_kc_order(_ev.kid, _ev.a, mt_partner_name()) : mt_kc_decide(_ev.kid, _ev.a, is_string(_it) && mt_kc_item_is(_it, "edible"), is_string(_it) && mt_kc_item_fav(_it), is_string(_it) && mt_kc_item_is(_it, "giftable")))) : "kind";
        mp_emit_event({ k: "kcr", to: string(_pid), id: _ev[$ "id"], kid: _ev[$ "kid"], a: _ev[$ "a"], w: _why, ce: _ev[$ "ce"] });
        if (_why == "ok" && !array_contains(["come", "stay", "wear"], _ev.a)) { mt_kc_cheer(_ev.kid, _ev.a); }
        return true;
    }
    if (_ev.k != "kcr") { return false; }
    var _p = global.mt_kc.pend;
    if (_p == undefined || !mt_cl_answer_ok(_ev, _p.ce) || _ev[$ "id"] != _p.id) { return true; } // not ours, or too late
    global.mt_kc.pend = undefined;
    var _w = is_string(_ev[$ "w"]) ? _ev.w : "kind";
    if (_w != "ok") { mt_kc_refund(_p); } else if (!array_contains(["come", "stay", "wear"], _p.a)) { mt_kc_cheer(_p.kid, _p.a); }
    mt_kc_said(_p.kid, _p.a, _w, _p[$ "it"]);
    return true;
}

// Joiner, every kids poll: an ask from an older claim epoch or without an answer ends, the item comes back.
function mt_kc_tick(_now) {
    var _p = global.mt_kc.pend;
    if (_p == undefined || (_p.ce == mt_cl_tok() && _now - _p.t < MT_KC_WAIT_MS)) { return; }
    global.mt_kc.pend = undefined;
    mt_kc_refund(_p);
    mt_kc_said(_p.kid, _p.a, "wait");
}

// ---------------------------------------------------------------- the player's side

// Host: a parent _who tells the child _key to come along or to play here (MpKidsLive.gml mt_kl_order), at the parent's place.
function mt_kc_order(_key, _a, _who) {
    if (mt_rule("kids_grow") == false) { return "off"; }
    var _k = mt_kc_find(_key);
    if (_k == undefined) { return "gone"; }
    var _at = mt_kl_parent_at(_who);
    if (_at == undefined || _at.d != -1) { return "kind"; }
    return mt_kl_order(_k, _a, _who, _at.l, _at.x, _at.y);
}

// Interaction at a child instance _inst: care _a ("play", "hug", "give": feed or gift by the item in hand), or "order": come along or
// play here (MpKidsLive.gml).
function mt_kc_do(_inst, _a) {
    var _kid = _inst.kid;
    if (mt_kc_find(_kid.k) == undefined) { return; }
    if (_a == "order") { _a = mt_kl_order_kind(_kid); }
    var _it = undefined, _raw = undefined, _gift = false;
    if (_a == "give") {
        var _item = ARI.held_item();
        if (_item == undefined) { return; }
        _it = item_id_to_string(_item.item_id);
        _a = _item.prototype.edible ? "feed" : "gift";
        _raw = _item.serialize();
        _gift = _item.prototype.giftable == true;
    }
    if (mp_is_host() && (_a == "come" || _a == "stay")) { mt_kc_said(_kid.k, _a, mt_kc_order(_kid.k, _a, string(ARI.name))); return; }
    if (mp_is_host()) {
        if (_raw != undefined && ARI.inventory.slot(ARI.held_item_index).pop() == undefined) { return; } // taken first, given back on a no
        var _w = mt_kc_decide(_kid.k, _a, _a == "feed", _it != undefined && mt_kc_item_fav(_it), _gift);
        if (_w != "ok" && _raw != undefined) { mt_kc_refund({ item: _raw, it: _it }); }
        if (_w == "ok") { mt_kc_cheer(_kid.k, _a); }
        mt_kc_said(_kid.k, _a, _w, _it);
        return;
    }
    if (!mp_partner_connected()) { mt_kc_said(_kid.k, _a, "host"); return; }
    if (global.mt_kc.pend != undefined) { mt_kc_said(_kid.k, _a, "wait"); return; }
    if (_raw != undefined && ARI.inventory.slot(ARI.held_item_index).pop() == undefined) { return; }
    global.mt_kc.seq += 1;
    var _p = { id: global.mt_kc.seq, kid: _kid.k, a: _a, ce: mt_cl_tok(), item: _raw, it: _it, t: current_time() };
    global.mt_kc.pend = _p;
    mp_emit_event({ k: "kcq", to: mp_mar_pid(), id: _p.id, kid: _p.kid, a: _a, it: _it, ce: _p.ce });
}

// The item _it (its id as text) has the true prototype flag _flag ("edible", "giftable").
function mt_kc_item_is(_it, _flag) {
    var _id = try_string_to_item_id(_it);
    return _id != undefined && ITEM_PROTOTYPES[_id][$ _flag] == true;
}

// A favourite gift: an item of the table's "favs" (fiddle/mt_kids.toml).
function mt_kc_item_fav(_it) {
    var _f = mt_kids_tab()[$ "favs"];
    return is_array(_f) && array_contains(_f, _it);
}

function mt_kc_refund(_p) {
    if (_p.item == undefined) { return; }
    var _item = mp_pet_feed_item(_p.item, _p.it); // checks and rebuilds the held item (MpPetFeed.gml)
    if (_item != undefined) { ARI.give_item(_item, 1); }
}

// What the player hears back: the child's mood after a yes, else why not. _it: the gift's item id (a favourite is the only one it "loves").
function mt_kc_said(_key, _a, _w, _it = undefined) {
    var _k = mt_kc_find(_key);
    var _n = (_k == undefined) ? "" : _k.n;
    if (_w == "ok") { mp_mar_toast("kid_cared_" + _a + ((_a == "gift" && is_string(_it) && mt_kc_item_fav(_it)) ? "_fav" : ""), [_n]); return; }
    mp_mar_toast("kid_no_" + _w, [_n]);
}

// The child shows its joy where it stands (both screens see the bark through the instance of their own game).
function mt_kc_cheer(_key, _a) {
    for (var _i = 0; _i < instance_number(obj_mt_child); _i++) {
        var _o = instance_find(obj_mt_child, _i);
        if (_o.kid.k == _key) { try { _o.bark_emitter.emit(BarkId.Heart, BarkType.Speech); } catch (_e) {} }
    }
}
