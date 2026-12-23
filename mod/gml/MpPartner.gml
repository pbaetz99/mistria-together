// Romance between the two players: "Give Item" and "Kiss" on the partner's ghost, as on a villager.
// The acting side sends "mpg" (gift) or "mpk" (kiss) through the event queue; mp_partner_on_event applies them.

#macro MP_KISS_REACH 48 // px: the partner joins the kiss only when standing this close

// Partner still connected (the relay drops a gone player's state) and not asleep: a gift to a sleeper has no
// player object to land in and would be lost at the next world copy.
function mp_partner_awake() {
    var _p = global.mp_partner;
    return _p != undefined && _p[$ "zz"] != true && !mp_presence_state().bye; // a partner who said goodbye is leaving: no greeting, gift or kiss
}

// The game's prompt pick (Interactable.gml:111-115) lets a villager's priority beat only the candidates listed BEFORE it; a ghost made
// after the villagers (room change, then the partner arrives) is listed after them and beats one in reach just by standing closer.
// The ghost gives way when the game's pick without it has a higher priority, so G and E reach the villager. It also gives way to
// anything that takes E (station, door, chest): the ghost has no E prompt of its own, so winning on distance would swallow the press.
// While we ask, the ghost's own prompts answer "gives way" (_busy), which leaves it out of that pick.
function mp_pick_takes_interact(_c) {
    var _l = _c[$ "interactions"];
    if _l == undefined { return false; }
    for (var _i = 0; _i < _l.count(); _i++) {
        var _x = _l.get(_i);
        if _x.input_id == InputId.Interact && _x.can_interact_callback() { return true; }
    }
    return false;
}

function mp_ghost_yields(_g) {
    var _gy = global[$ "mp_gy"];
    if _gy == undefined { _gy = { list: ds_list_create(), busy: false }; global.mp_gy = _gy; }
    if _gy.busy { return true; }
    var _p = undefined;
    _gy.busy = true;
    try { _p = find_nearest_interactable(_gy.list, obj_ari); }
    catch (_e) { show_debug_message("[MT] ghost prompt pick failed: " + string(_e)); }
    _gy.busy = false;
    return _p != undefined && _p.id != _g.id
        && ((_p[$ "selection_priority"] ?? 0) > (_g[$ "selection_priority"] ?? 0) || mp_pick_takes_interact(_p));
}

function mp_partner_can_give(_g) {
    if !_g.visible || !ari_can_talk() || !mp_partner_awake() { return false; }
    var _it = ARI.held_item();
    // The ring is for the proposal (MpMarriage.gml), not a gift.
    return _it != undefined && _it.prototype.giftable && _it.item_id != ItemId.EngagementRing; // par_NPC.gml:1283-1285
}

// The held unit leaves the hand like a villager gift (par_NPC.gml:1266) and goes to the partner.
function mp_partner_give(_g) {
    var _it = ARI.inventory.slot(ARI.held_item_index).pop();
    mp_emit_event({ k: "mpg", to: _g.mp_player_id, from: string(ARI.name), it: _it.serialize() });
    _g.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
    return _it;
}

function mp_partner_can_kiss(_g) {
    return _g.visible && ari_can_talk() && mp_partner_awake();
}

// Walk next to the partner and kiss, as par_NPC.gml:1479-1508 does with a spouse.
function mp_partner_kiss(_g) {
    var _target = Vec2(_g.x, _g.y);
    var _card = Cardinal.West;
    if _g.x < obj_ari.x { _target.x += 16; _card = Cardinal.East; } else { _target.x -= 16; }
    var _walk = try_path_ari_to(_target);
    mp_partner_start_kiss(_g, _card, _walk);
    mp_emit_event({ k: "mpk", to: _g.mp_player_id });
    return _walk;
}

// The game's own kiss sound (AriFsm.gml:1165) plays only while the kisser holds the make-out button; a plain kiss, and the kissed one,
// stay silent. Both games run this start, so each plays it for itself, between the two figures.
function mp_partner_kiss_sound(_g) {
    var _n = "SoundEffects/SpecialEvents/KissStart";
    if TANGO != undefined && TANGO.name_exists(_n) { TANGO.play(_n, (_g.x + obj_ari.x) / 2, (_g.y + obj_ari.y) / 2); }
}

// _card: the way the ghost faces during the kiss. After a walk the Pathfind state ends in Kissing.
function mp_partner_start_kiss(_g, _card, _walk) {
    _g.kissing = true;
    mp_partner_kiss_sound(_g);
    var _old_card = _g.cardinal;
    _g.me.set_cardinality(_card);
    if _walk {
        obj_ari.fsm.blackboard.insert("end_state", PlayerState.Kissing);
    } else {
        obj_ari.fsm.change_state(PlayerState.Kissing);
    }
    obj_ari.fsm.blackboard.insert("cardinal", cardinal_to_inverse(_card));
    obj_ari.fsm.blackboard.insert("partner", _g);
    obj_ari.fsm.blackboard.insert("partner_old_animation", "idle");
    obj_ari.fsm.blackboard.insert("partner_old_cardinal", _old_card);
}

// The partner's kiss reaches us: kiss when standing next to the ghost, a heart over our head otherwise.
// During the wedding ceremony we stand frozen in the Cutscene state (MpMarriageShow.gml) and kiss from there.
function mp_partner_kiss_or_heart(_pid) {
    var _g = mp_find_ghost(_pid);
    var _show = mp_mar_show_active();
    var _st = obj_ari.fsm.current_state_id();
    var _near = _g != undefined && _g.visible
        && point_distance(_g.x, _g.y, obj_ari.x, obj_ari.y) <= MP_KISS_REACH
        && (_st == PlayerState.Default || (_show && _st == PlayerState.Cutscene));
    if _show { global.mp_mar.show.kissed = true; }
    if _near {
        mp_partner_start_kiss(_g, (_g.x < obj_ari.x) ? Cardinal.East : Cardinal.West, false);
    } else {
        obj_ari.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
    }
    return _near;
}

// ---- The held kiss (Q held, AriFsm.gml:1157-1300): the game runs it only for the kisser. The kisser sends its phase once per change
// ("mpkh" ph: 0 over, 1 holding, 2 hearts and sound, as try_create_kissing_fx); the kissed side keeps its own kiss in the peck
// (state_frame under kissing/peck_length) while ph >= 1, stands still as the game does, shows the same particle and sound at ph 2,
// and lets its kiss finish at ph 0.
global.mp_kiss_out = { ph: 0, to: undefined };   // what we sent as the kisser
global.mp_kiss_in = { ph: 0, pid: undefined };   // what the partner sent while kissing us

function mp_partner_kiss_state(_pid) {   // our Kissing state, if its partner is the partner's figure (_pid undefined: any partner figure)
    if (obj_ari.fsm.current_state_id() != PlayerState.Kissing) { return undefined; }
    var _s = obj_ari.fsm.current_state();
    var _g = _s[$ "partner"];
    if (_g == undefined || !instance_exists(_g) || _g[$ "mp_player_id"] == undefined) { return undefined; }
    return (_pid == undefined || _g.mp_player_id == _pid) ? _s : undefined;
}

function mp_partner_kiss_tick() {
    if (!instance_exists(obj_ari)) { return; }
    // kisser: our phase
    var _s = mp_partner_kiss_state(undefined), _ph = 0, _to = global.mp_kiss_out.to;
    if (_s != undefined && global.mp_kiss_in.ph == 0 && _s[$ "inner_state"] == KissSubState.DirectedHold) {
        _ph = (_s[$ "kiss_particle"] != undefined) ? 2 : 1; _to = _s.partner.mp_player_id;
    }
    if (_ph != global.mp_kiss_out.ph && _to != undefined) {
        mp_emit_event({ k: "mpkh", to: _to, ph: _ph });
        global.mp_kiss_out = { ph: _ph, to: (_ph == 0) ? undefined : _to };
    }
    // kissed: hold our kiss while the partner holds
    var _in = global.mp_kiss_in;
    if (_in.ph == 0) { return; }
    if (!mp_partner_connected()) { mp_partner_on_kiss_hold(0, _in.pid); return; }   // the kisser left: its "over" never comes
    var _k = mp_partner_kiss_state(_in.pid);
    if (_k == undefined) { global.mp_kiss_in = { ph: 0, pid: undefined }; return; }
    if (_k[$ "inner_state"] == KissSubState.InitialHold) {
        obj_ari.fsm.state_frame = min(obj_ari.fsm.state_frame, fiddle_get("kissing/peck_length") - 2);
        _k.partner.anim_speed = 0;
        obj_ari.par_anim_spd = 0;
    }
}

// The partner's phase of the held kiss reaches us (only while we kiss its figure; a late phase after our peck ended is dropped).
function mp_partner_on_kiss_hold(_ph, _pid) {
    var _k = mp_partner_kiss_state(_pid);
    if (_k == undefined) { global.mp_kiss_in = { ph: 0, pid: undefined }; return; }
    if (_ph >= 1 && _k[$ "inner_state"] != KissSubState.InitialHold) { return; }
    if (_ph == 2 && _k[$ "kiss_particle"] == undefined) {   // as try_create_kissing_fx
        _k.kiss_sound = TANGO.play("SoundEffects/SpecialEvents/KissStart");
        var _p = instance_create_depth(_k.partner.x + 8 * _k.partner.image_xscale, _k.partner.y, 0, obj_sprite_renderer);
        _p.depth = _k.partner.depth - 1;
        _p.sprite_index = spr_fx_kiss_start;
        event_overwrite(_p, ObjectEvent.AnimationEnd, method(_p, function() { self.sprite_index = spr_fx_kiss_loop; event_overwrite(self, ObjectEvent.AnimationEnd, undefined); }));
        _k.kiss_particle = _p;
    }
    if (_ph == 0) {   // as the DirectedHold release: sound off, particle to its end, the peck runs out to Finish
        if (_k[$ "kiss_sound"] != undefined) { TANGO.request_stop(_k.kiss_sound); }
        _k.kiss_sound = undefined;
        _k.partner.anim_speed = 1;
        obj_ari.par_anim_spd = obj_ari.default_par_anim_spd;
        var _q = _k[$ "kiss_particle"];
        if (_q != undefined && instance_exists(_q)) {
            event_overwrite(_q, ObjectEvent.AnimationEnd, method(_q, function() {
                self.sprite_index = spr_fx_kiss_end;
                event_overwrite(self, ObjectEvent.AnimationEnd, method(self, function() { instance_destroy(self); }));
            }));
        }
        _k.kiss_particle = undefined;
    }
    global.mp_kiss_in = { ph: _ph, pid: (_ph == 0) ? undefined : _pid };
}

// The day of the last daily gift that came in. A personal fact, so it lies in the same save as the bag that holds the gift: the host's own file, for the
// joiner her figure's section "inv" (MpFarmhand.gml). In a file of its own it was ahead of the bag after a load, and the gift was gone (lab fixload 23.12.2026).
function mp_gift_day() {
    return mt_fh_fact_value("mt_given_daily", T2R.read("mt_given_daily")) ?? global.mp_bond[$ "gr"] ?? -1; // gr: a sidecar from before the fact
}

// true when _ev was a romance event (handled or not meant for us).
function mp_partner_on_event(_ev, _pid) {
    if _ev.k != "mpg" && _ev.k != "mpk" && _ev.k != "mpkh" { return false; }
    if _ev[$ "to"] != mp_client_id() { return true; }
    try {
        if _ev.k == "mpkh" {
            if instance_exists(obj_ari) && is_real(_ev[$ "ph"]) { mp_partner_on_kiss_hold(clamp(floor(_ev.ph), 0, 2), _pid); }
            return true;
        }
        if _ev.k == "mpg" {
            var _daily = (_ev[$ "dg"] == true);
            if _daily && !mp_bond_married() { return true; } // the daily gift is for married partners only (MpMarriageShow.gml)
            if _daily {
                // The partner sends it until our state says we have it (mp_mar_gift_tick): never twice a day, and not into a bag his first copy still replaces.
                var _today = mp_mar_day_of(CALENDAR.time);
                if mp_gift_day() == _today || (mt_role() == "join" && global[$ "mp_synced_cal"] == undefined) { return true; }
                T2R.write("mt_given_daily", _today);
            }
            ARI.give_item(deserialize_live_item(_ev.it), 1); // a full inventory drops it at her/his feet
            if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
                create_notification(ANCHOR.wrap_for_local(mt_tr(_daily ? "daily_gift" : "gift_received", [_ev.from])));
            }
        } else if instance_exists(obj_ari) {
            var _near = mp_partner_kiss_or_heart(_pid);
            show_debug_message("[MT] partner kiss: " + (_near ? "kiss" : "heart"));
        }
    } catch (_e) {
        show_debug_message("[MT] partner event " + _ev.k + " failed: " + string(_e));
    }
    return true;
}
