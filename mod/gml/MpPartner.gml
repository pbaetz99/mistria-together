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

// _card: the way the ghost faces during the kiss. After a walk the Pathfind state ends in Kissing.
function mp_partner_start_kiss(_g, _card, _walk) {
    _g.kissing = true;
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

// true when _ev was a romance event (handled or not meant for us).
function mp_partner_on_event(_ev, _pid) {
    if _ev.k != "mpg" && _ev.k != "mpk" { return false; }
    if _ev[$ "to"] != mp_client_id() { return true; }
    try {
        if _ev.k == "mpg" {
            var _daily = (_ev[$ "dg"] == true);
            if _daily && !mp_bond_married() { return true; } // the daily gift is for married partners only (MpMarriageShow.gml)
            if _daily {
                // The sender repeats its event list until acked; a restart or a replayed list must not hand the gift out twice.
                var _today = mp_mar_day_of(CALENDAR.time);
                if global.mp_bond[$ "gr"] == _today { return true; }
                global.mp_bond.gr = _today;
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
