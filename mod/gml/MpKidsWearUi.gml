// AP-41 change clothes, the game side (the checks and the data: MpKidsWear.gml). The game's own customisation menu is opened on a copy of
// the child's look (the way the wedding outfit does, Std.gml "customization"): with a preset override the player's own look, presets and
// slot are never written (CustomizationMenu.gml active_index is undefined). Name, pronouns and farm fields would edit her own ARI: locked
// here, and the menu is shut again when they cannot be. Chosen clothes go to the host (kcq "wear", MpKidsCare.gml), who keeps them.
// The menu is the same on game 1.0.8 and 1.0.9 (checked line by line); not opened in a world on 1.0.9 yet.

global.mt_kw = undefined; // the wardrobe that is open: { key, paa, worn (GAME_STATS.cosmetic_worn as it was), pre (the clothes it began with) }

// The wardrobe slots that are clothing (ParUiSlot, CustomizationMenu.gml).
function mt_kw_clothing() { return [ParUiSlot.FaceGear, ParUiSlot.HeadGear, ParUiSlot.Top, ParUiSlot.Back, ParUiSlot.Bottom, ParUiSlot.Feet]; }

// A part of the game's database, or undefined. This is what the host trusts.
function mt_kw_info(_name) {
    var _m = is_string(_name) ? PLAYER_ANIMATION_DATABASE.player_assets.get(_name) : undefined;
    if (_m == undefined) { return undefined; }
    return { slot: _m.ui_slot, locks: get_slot_locks_for_asset(_name), colors: (_m.lut_sprite == undefined) ? undefined : sprite_get_width(_m.lut_sprite) };
}

// For drawing: also an own part (MpLooks.gml) that is not installed here, by its slot, so the stand-in the game shows (E5) does not come on top of
// the chosen part.
function mt_kw_info_look(_name) {
    var _i = mt_kw_info(_name);
    if (_i != undefined || !is_string(_name)) { return _i; }
    var _s = mt_looks_slot_of(_name, struct_get_names(mt_looks_ersatz()));
    var _p = { hair: ParUiSlot.Hair, eyes: ParUiSlot.Eyes, top: ParUiSlot.Top, bottom: ParUiSlot.Bottom, feet: ParUiSlot.Feet,
               head_gear: ParUiSlot.HeadGear, face_gear: ParUiSlot.FaceGear, back: ParUiSlot.Back };
    var _n = (_s == undefined) ? undefined : _p[$ _s];
    return (_n == undefined) ? undefined : { slot: _n, locks: [_n], colors: undefined };
}

// The acting player is the host: his own unlocks.
function mt_kw_own_has(_n) { return is_string(_n) && ARI.cosmetic_unlocks.contains(_n); }

// The acting player is the joiner (host side): the shared sets are joined, so his set counts while they are shared; else (and also)
// the cosmetics of her figure that the host filed (MpFarmhandNet.gml), never what her ask says.
function mt_kw_partner_has(_n) {
    if (!is_string(_n)) { return false; }
    if (mt_rule_share_unlocks() && ARI.cosmetic_unlocks.contains(_n)) { return true; }
    var _en = mt_fhn_entry(global[$ "mp_fhn_peer"] ?? "");
    var _sec = is_struct(_en) ? _en[$ "sec"] : undefined;
    var _book = is_struct(_sec) ? _sec[$ "book"] : undefined;
    var _l = is_struct(_book) ? _book[$ "cosmetic_unlocks"] : undefined;
    return is_array(_l) && array_contains(_l, _n);
}

// The child instance _inst shows "Change clothes" (instead of "Hug"): hugged today, from toddler on, with a body.
function mt_kw_can(_inst) {
    var _k = _inst.kid;
    return _inst.par != undefined && (_k[$ "s"] ?? 0) >= 1 && is_struct(_k[$ "ap"]) && mt_kw_hugged(_k, mt_kg_today());
}

// ---------------------------------------------------------------- the wardrobe

// The wardrobe that was left without Continue (host gone, a scene, a world copy) is over: put back what it touched.
function mt_kw_stale() {
    var _w = global.mt_kw;
    if (_w == undefined || ANCHOR.get_menu(Menu.Customization) != undefined) { return false; }
    mt_kw_restore(_w);
    return true;
}

function mt_kw_restore(_w) {
    global.mt_kw = undefined;
    try { GAME_STATS.cosmetic_worn = _w.worn; } catch (_e) { show_debug_message("[MT] clothes: could not put the worn list back: " + string(_e)); }
}

// Interaction: open the wardrobe of the child at instance _inst.
function mt_kw_open(_inst) {
    var _k = mt_kc_find(_inst.kid.k);
    if (_k == undefined || !mt_kw_can(_inst)) { return; }
    mt_kw_stale();
    if (global.mt_kw != undefined) { return; }
    if (!mp_is_host() && !mp_partner_connected()) { mt_kc_said(_k.k, "wear", "host"); return; }
    if (global.mt_kc.pend != undefined) { mt_kc_said(_k.k, "wear", "wait"); return; }
    var _clothing = mt_kw_clothing();
    var _paa = player_animation_assets_deserialize(mt_looks_partner_app(mt_kw_look(_k.ap, _k[$ "cl"], mt_kw_info_look, _clothing)));
    _paa.mt_who = "kid"; // MpLooks.gml mt_looks_ari_node: no body of hers on the preview
    var _worn = {}, _ks = struct_get_names(GAME_STATS.cosmetic_worn); // the menu marks what it puts on as worn; put back at the end
    for (var _i = 0; _i < array_length(_ks); _i++) { _worn[$ _ks[_i]] = GAME_STATS.cosmetic_worn[$ _ks[_i]]; }
    global.mt_kw = { key: _k.k, paa: _paa, worn: _worn, pre: mt_kw_pick(_paa.serialize(), mt_kw_info, _clothing) };
    var _menu = undefined;
    try {
        _menu = start_character_creation(_paa, mt_kw_done, false);
        _menu.continue_button.text_label.set_key("misc_local/continue");
        mt_kw_lock(_menu, _k.n);
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "clothes: could not open the wardrobe: " + string(_e));
        mmapi_log_flush(MT_MOD);
        try { if (_menu != undefined) { _menu.close(); ANCHOR.free_node(_menu.continue_button); } } catch (_e2) {}
        mt_kw_restore(global.mt_kw);
    }
}

// Name, pronouns and farm are her own (a tap would write them to ARI): read-only. The four slots of the look that is not clothing
// do nothing. A failure of the first three throws (mt_kw_open shuts the menu); one of the slots is only cosmetic, the host ignores it.
function mt_kw_lock(_menu, _name) {
    _menu.name_field.text_node.set_text(_name);
    _menu.name_field.listen_for_taps(false);
    _menu.pronoun_field.listen_for_taps(false);
    _menu.farm_field.listen_for_taps(false);
    var _no = [ParUiSlot.Skin, ParUiSlot.Eyes, ParUiSlot.Hair, ParUiSlot.FacialHair];
    for (var _i = 0; _i < array_length(_no); _i++) {
        try {
            _menu.slots[_no[_i]].set_tap_callback(function() {});
            _menu.slots[_no[_i]].set_soft_locked(true);
        } catch (_e) { show_debug_message("[MT] clothes: could not lock slot " + string(_no[_i]) + ": " + string(_e)); }
    }
}

// Continue was tapped: what the menu holds is the new look. Only the clothing is sent, and only when it changed.
function mt_kw_done() {
    var _w = global.mt_kw;
    if (_w == undefined) { return; }
    mt_kw_restore(_w);
    var _list = mt_kw_pick(_w.paa.serialize(), mt_kw_info, mt_kw_clothing());
    if (mt_kw_same(_list, _w.pre)) { return; }
    mt_kw_send(_w.key, _list);
}

// The host decides at once; the joiner asks (one ask at a time, under her claim token, the answer or 15 s ends it: MpKidsCare.gml).
function mt_kw_send(_key, _list) {
    if (mp_is_host()) { mt_kc_said(_key, "wear", mt_kw_decide(_key, _list, mt_kw_own_has, mt_kw_info)); return; }
    if (!mp_partner_connected()) { mt_kc_said(_key, "wear", "host"); return; }
    if (global.mt_kc.pend != undefined) { mt_kc_said(_key, "wear", "wait"); return; }
    global.mt_kc.seq += 1;
    var _p = { id: global.mt_kc.seq, kid: _key, a: "wear", ce: mt_cl_tok(), item: undefined, it: undefined, t: current_time() };
    global.mt_kc.pend = _p;
    mp_emit_event({ k: "kcq", to: mp_mar_pid(), id: _p.id, kid: _key, a: "wear", cl: _list, ce: _p.ce });
}
