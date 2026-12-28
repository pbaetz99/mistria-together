// A game window of ours that holds what the partner takes away. The game builds such a window from an animal, a stable or a building and asks it
// again at the next click, so her sale, her purchase into the last place or her removal ended our game there (SellAnimalsMenu.gml:138, Stable.gml:36,
// DaycareMenu.gml:50/:135, AnimalMenu.gml:375/:405, obj_farm_plate.gml:32, Interact.gml:388; lab gaps16, 25.12.2026, 17 of 17, both directions).
// Her event waits in front of the window (mp_apply_player_events stops there: the mark stays, so she keeps it and it comes with the next read, after a
// world copy or a cut too) and the window is closed as Back does: nothing is paid or taken before its last click, and its own close lifts its pause.
// Not held without closing: a sale of the animal she has sold would pay twice, and everything of hers after it would wait as long as we read a list.
//
// Windows that hold such a thing (build 27421739), and what covers each:
//   SellAnimalsMenu, DaycareMenu, AdoptionMenu, the journal's animal page (AnimalMenu) and every popup above them   closed here, class 1
//   FarmBuildingSelectionMenu (the stable choice of adoption, daycare return and a move)                            taken back here, every class
//   name plate of a building, building site, their name window, the bell and the big bell (MultipleChoicePopup)      closed here, classes 2 and 3
//   AdoptionMenu and DaycareMenu once more: they show room by the stables that stand                                closed here, class 3
//   the bell's chain, which lets the animals out one by one (obj_farm_bell.gml:104)                                  her sale and her daycare wait for it here
//   StorageMenu on a chest, a feeder or a site's box                                                                mp_erase_object_node (MpMutations.gml)
//   the interior of a removed building                                                                              mp_room_gone_enter (MpMutations.gml)
//   an animal in her hand                                                                                           mp_animal_hold_clear (MpProgress.gml)
//   the animal festival's selection list and its question (AnimalUtils.gml:663)                                     not closed: they read the animal's name,
//                                                                    kind and hearts, nothing of its home; one chosen and gone scores as none (QuestLog.gml:124)
//   the bed's question (Interact.gml:702)                                                                           not closed: its click reads the bed's cell
//                                                                    only, and a bed that is gone is asked for where it is used (AriUtils.gml:291)

#macro MP_WIN_HOLD_MS 8000
#macro MP_WIN_BELL_MS 30000

// What her event takes away: 1 the home of an animal (sold, bought, daycare, another stable), 2 a building site or a bell, 3 a building, 0 nothing
// a window holds. A site goes part by part: whichever part comes first counts, by what stands on its cell in our room.
function mp_win_ev_class(_ev) {
    if (_ev.k == "p_an" || (_ev.k == "p_ag" && _ev[$ "sl"] != true)) { return 1; } // sl: the animal went with her gold before
    if (_ev.k == "p_nd") { return (array_length(mp_prog_sale_ids(_ev)) > 0) ? 1 : 0; }
    var _o = _ev[$ "oid"];
    if (_ev.k != "gone" || !is_real(_o)) { return 0; }
    if (object_id_to_object_category(_o) == ObjectCategory.Building) { return 3; }
    if (_o == ObjectId.BigBell) { return 2; }
    var _n = mp_win_site_at(_ev[$ "cx"], _ev[$ "cy"]);
    return (_n != undefined && _n.object_id == _o) ? 2 : 0;
}

// The part of a building site on this cell of the room we stand in (Blueprints.gml:129-133), else undefined.
function mp_win_site_at(_cx, _cy) {
    if (GRID == undefined || !is_real(_cx) || !is_real(_cy)) { return undefined; }
    var _ni = GRID.try_node_index_for_cell(_cx, _cy);
    var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
    return (_n != undefined && _n[$ "blueprint_id"] != undefined) ? _n : undefined;
}

// A popup button with this label (the game's own windows have no other mark).
function mp_win_has_button(_p, _key) {
    for (var _i = 0; _i < _p.buttons.count(); _i++) {
        var _t = _p.buttons.get(_i)[$ "text_label"];
        if (_t != undefined && _t.local_key == _key) { return true; }
    }
    return false;
}

// Menu _m holds what an event of class _c takes away.
function mp_win_refs(_m, _c) {
    var _t = _m.type;
    // The adoption book and the daycare list offer an animal while a stable of its size has room, as of when the page was built. Without the last
    // such stable the stable choice opens on none and the game ends there (FarmBuildingSelectionMenu.gml:145): they go with a building too.
    if (_t == Menu.Adoption || _t == Menu.Daycare) { return _c != 2; }
    if (_c == 1) { return _t == Menu.SellAnimals || (_t == Menu.Journal && ANCHOR.get_menu(Menu.Animal) != undefined); }
    if (_t != Menu.Popup) { return false; }
    // The name window of a plate or a site. The same window names an animal (journal open), the character and the farm (creator open,
    // CustomizationMenu.gml:182) and is the box above an animal, pet or child naming window (drawn on the top layer, anchor_utils.gml:2596): not those.
    if (_m[$ "name_input"] != undefined) {
        return _m[$ "title"] != undefined && _m.title.local_key == "misc_local/enter_new_name" && ANCHOR.get_menu(Menu.Journal) == undefined
            && ANCHOR.get_menu(Menu.Customization) == undefined && _m.canvas.layer != AnchorLayer.Debug;
    }
    return mp_win_has_button(_m, "misc_local/remove_building") || mp_win_has_button(_m, "misc_local/bell_out");
}

// The stable choice: its stables and the animal it places are from its start. Back, as her own Back key (FarmBuildingSelectionMenu.gml:161); a
// choice she has just made does not count. The menu that opened it hears "none chosen" once she is back in her room and is closed after that.
function mp_win_sel_back(_sel) {
    _sel.output_building_idx = undefined;
    if (_sel.state == FarmBuildingSelectionState.Select) { _sel.return_player(); _sel.state = FarmBuildingSelectionState.End; }
}

// Asks the windows that hold what a class _c event takes away to close, the top one first (a popup below another must not close, PopupMenu.gml:26).
// true: one of them is still in the way.
function mp_win_clear(_c) {
    var _sel = ANCHOR.get_menu(Menu.FarmBuildingSelection);
    if (_sel != undefined && !_sel.close_requested) { mp_win_sel_back(_sel); mp_win_hint(); return true; }
    var _l = ANCHOR.open_menus, _low = undefined;
    for (var _i = 0; _i < _l.count() && _low == undefined; _i++) { if (mp_win_refs(_l.get(_i), _c)) { _low = _i; } }
    if (_low == undefined) { return false; }
    for (var _i = _l.count() - 1; _i >= _low; _i--) {
        var _m = _l.get(_i), _pop = (_m.type == Menu.Popup);
        if (!_pop && !mp_win_refs(_m, _c)) { continue; } // a page of the journal goes with the journal
        if (_m.close_requested) {
            // a name window on its way out with a text: what takes the name may still be due (anchor_utils.gml:821)
            if (_pop && _m[$ "name_input"] != undefined && string_trim(_m.name_input.get_text()) != "") { return true; }
            continue;
        }
        // an option was tapped: its action runs within 20 frames and cannot be taken back (anchor_utils.gml:1731); it finds the thing still there.
        // Not at a site window: its options ask at the click (mp_win_site_tap), so hers goes in first and ours then does nothing, not both.
        if (_pop && !_m.canvas.is_unlocked()) { if (_m[$ "__mt_asks"] == true) { continue; } return true; }
        if (_pop && _m[$ "name_input"] != undefined) { _m.name_input.set_text(""); } // closed with a text it would take the name
        if (!_pop) { mp_win_hint(); }
        _m.close();
    }
    return false;
}

// Once per wait: the list she was reading is no longer true.
function mp_win_hint() {
    if (global[$ "mp_win_said"] == true) { return; }
    global.mp_win_said = true;
    mt_sorter_toast(mt_str("invite_stale"));
}

// The bell lets the animals of its stable out one by one and asks each for its stable's building when its turn comes (obj_farm_bell.gml:104-127):
// one she sold or gave to daycare in between has no stable and ended the game there. Such an event for an animal of a stable whose bell is ringing
// waits for the bell. Her move to another stable does not: the animal has its new stable at once (mp_prog_on_animal_new).
function mp_win_bell_runs(_idx) {
    var _an = is_real(_idx) ? find_animal(_idx, true) : undefined;
    if (_an == undefined || _an.stable == undefined) { return false; }
    var _hit = false;
    with obj_farm_bell {
        if (self.chain != undefined && self[$ "node"] != undefined && self.node[$ "stable"] == _an.stable) { _hit = true; }
    }
    return _hit;
}

// true: her event _ev waits, and all of hers after it.
// shortcut: a window that does not close within MP_WIN_HOLD_MS (a bell within MP_WIN_BELL_MS of running) no longer holds her events back, they go in
// as before this guard; upgrade when the lab shows a window that stays open that long.
// shortcut: while a menu of ours pauses a ringing bell, her sale or daycare of an animal of its stable and all of hers after it wait until the menu
// closes; upgrade by taking the animal's links out of the chain (obj_farm_bell.gml:104, :204) once a lab can prove that.
function mp_win_hold(_ev) {
    var _wait = false, _cap = MP_WIN_HOLD_MS;
    try { // nothing in here may throw: the list would stop at this event with every read
        var _c = mp_win_ev_class(_ev);
        if (_c == 0) { return false; }
        // a wait is this event's: one given up without another look (a world copy, a cut link) or ended by the limit is not her next one's
        if (global[$ "mp_win_s"] != _ev[$ "s"]) { global.mp_win_s = _ev[$ "s"]; global.mp_win_t = undefined; global.mp_win_said = false; }
        _wait = mp_win_clear(_c);
        var _ids = [];
        if (_ev.k == "p_nd") { _ids = mp_prog_sale_ids(_ev); }
        else if (_ev.k == "p_ag") { _ids = [_ev[$ "idx"]]; }
        else if (_ev[$ "bk"] == MP_ANIMAL_DAYCARE && is_struct(_ev[$ "a"])) { _ids = [_ev.a[$ "idx"]]; }
        var _rings = false;
        for (var _i = 0; _i < array_length(_ids); _i++) { _rings = _rings || mp_win_bell_runs(_ids[_i]); }
        // the chain stands while a menu or the window pauses our game (ChainManager.gml:79): the limit counts its running time only
        if (!_wait && _rings) { _wait = true; _cap = MP_WIN_BELL_MS; if (non_cutscene_pause()) { global.mp_win_t = undefined; } }
    } catch (_e) { mp_prog_err("win_hold", _e); _wait = false; }
    if (!_wait) { global.mp_win_t = undefined; global.mp_win_said = false; return false; }
    var _t = global[$ "mp_win_t"];
    if (_t == undefined || current_time() - _t > 2 * _cap) { _t = current_time(); global.mp_win_t = _t; } // a wait long over is not this one
    if (current_time() - _t < _cap) { return true; }
    show_debug_message("[MT] a window stayed in the way of her " + _ev.k + ", it goes in now");
    return false;
}

// ---- the building site's window asks at the click
// The game's window takes the site's corner when it opens and checks nothing when an option is clicked (Interact.gml:339-442). She finished the
// building, we clicked Remove: the finished building and its material were gone. She removed the site, we clicked Remove: a second blueprint
// (lab gaps16, 25.12.2026, 2 of 2 each, both directions). The wait above closes the window in time; this holds when it did not.

// The site a window was opened on still stands: its corner holds a part with its blueprint and its mark (Blueprints.gml:98, one per site laid).
function mp_win_site_stands(_tlx, _tly, _bid, _fp) {
    var _n = mp_win_site_at(_tlx, _tly);
    return _n != undefined && _n.blueprint_id == _bid && _n[$ "blueprint_fingerprint"] == _fp;
}

// Every frame (MpBoot.gml mt_frame): Build and Remove of a site window that has just opened run through mp_win_site_tap. Each popup is looked at once.
function mp_win_site_step() {
    var _l = ANCHOR.open_menus;
    for (var _i = 0; _i < _l.count(); _i++) {
        var _p = _l.get(_i), _s = _p[$ "__mt_name"];
        // the name window Build opened: any close with a name in it builds (Escape, a click outside, the system keyboard, anchor_utils.gml:797-829)
        if (_s != undefined && !mp_win_site_stands(_s[0], _s[1], _s[2], _s[3])) { _p.name_input.set_text(""); if (!_p.close_requested) { mt_sorter_toast(mt_str("site_stale")); _p.close(); } }
        if (_p.type != Menu.Popup || _p[$ "__mt_site"] == true) { continue; }
        _p.__mt_site = true;
        if (!mp_win_has_button(_p, "misc_local/build_building")) { continue; } // only the site window has it
        var _site = undefined;
        for (var _j = 0; _j < _p.buttons.count(); _j++) { // Build carries the site: [its box, corner x, corner y, blueprint, the window] (Interact.gml:411)
            var _b = _p.buttons.get(_j), _t = _b.event_callbacks.tap;
            if (_b.text_label.local_key == "misc_local/build_building" && _t != undefined) { _site = _t.arg_array[1]; }
        }
        if (!is_array(_site) || array_length(_site) < 4 || !is_struct(_site[0])) { continue; }
        _p.__mt_asks = true; // mp_win_clear: a tapped option of this window need not be waited for
        for (var _j = 0; _j < _p.buttons.count(); _j++) {
            var _b = _p.buttons.get(_j), _t = _b.event_callbacks.tap, _k = _b.text_label.local_key;
            if (_t == undefined || (_k != "misc_local/build_building" && _k != "misc_local/remove_building")) { continue; }
            // the game's own tap stays (it closes the window first, anchor_utils.gml:1731); what it runs after that is ours
            _b.set_tap_callback(_t.func, [mp_win_site_tap, [_t.arg_array[0], _t.arg_array[1], _site[1], _site[2], _site[3], _site[0][$ "blueprint_fingerprint"]]], true);
        }
    }
}

// The option's own action _cb(_args), if the site still stands. Build then opens the name window, whose confirm is the click that builds
// (Interact.gml:363-407 reads the site's corner as it was): that click asks again. Enter runs the same tap (the button's glyph, Node.gml:1829).
// Every other way out of the name window (Escape, a click outside; on a console and in Big Picture with a gamepad it has no confirm button and
// closes with the system keyboard, anchor_utils.gml:802) is covered by the look every frame (mp_win_site_step).
function mp_win_site_tap(_cb, _args, _tlx, _tly, _bid, _fp) {
    if (!mp_win_site_stands(_tlx, _tly, _bid, _fp)) { mt_sorter_toast(mt_str("site_stale")); return; }
    function_execute_alt(_cb, _args);
    var _l = ANCHOR.open_menus, _p = (_l.count() > 0) ? _l.get(_l.count() - 1) : undefined;
    if (_p == undefined || _p.type != Menu.Popup || _p.close_requested || _p[$ "name_input"] == undefined) { return; }
    _p.__mt_name = [_tlx, _tly, _bid, _fp];
    if (_p.buttons.count() == 0) { return; }
    var _t = _p.buttons.get(0).event_callbacks.tap;
    if (_t != undefined) { _p.buttons.get(0).set_tap_callback(mp_win_name_tap, [_p, _t.func, _t.arg_array, _tlx, _tly, _bid, _fp], true); }
}

// The name window's confirm: without its site it closes with no name, and an empty name builds nothing (anchor_utils.gml:821).
function mp_win_name_tap(_p, _func, _fargs, _tlx, _tly, _bid, _fp) {
    if (!mp_win_site_stands(_tlx, _tly, _bid, _fp)) { _p.name_input.set_text(""); mt_sorter_toast(mt_str("site_stale")); }
    function_execute_alt(_func, _fargs);
}
