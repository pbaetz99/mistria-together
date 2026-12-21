// Pause in co-op. Since 12.12.2026 (user): an Esc menu stops time for both, but nobody else's figure (mp_pause_wanted is off;
// the host holds his clock on her pz in mp_read_state, her clock follows his). Before: the host's menu paused both; her own menus
// pause nothing shared (her clock follows the host's, MpManager.gml, and nothing of hers is sent). The host sends `pz` in his state
// while the book is open; the joiner sets the game's own menu pause while it is, so her world and her figure stop as in his
// game, and the HUD dot says why ("pause", MpPresence.gml). Shops, chests and popups of the host pause only himself, as before.
// shortcut: her own menu still stops her local figure (the game ties the figure to PAUSE_STATUS, so it cannot be lifted without
// letting her walk in the book); revisit if players ask for a world that keeps running behind her menu.

// Host: his Esc menu is open (not during a scene, which has its own pause).
function mp_pause_host_menu() {
    return mt_role() == "host" && mp_pause_menu_open();
}

// Our Esc menu is open (not during a scene): sent as `pz` by either player, so the other game stops the clock (user 12.12.2026).
function mp_pause_menu_open() {
    return ANCHOR.get_menu(Menu.Journal) != undefined && !has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE);
}

// Host: the joiner's state says her Esc menu is open, so his clock stops while both can still walk (mp_clk_hold). Not under the
// host's rule pause = "host" (MpLobby.gml): then only his own menu stops time; a switch releases a held clock with the next read.
function mp_pause_partner_says(_p) {
    return mt_rule("pause") != "host" && is_struct(_p) && _p[$ "whost"] != true && _p[$ "pz"] == true;
}

// The partner's state is the host's and says he paused.
function mp_pause_host_says(_p) {
    return is_struct(_p) && _p[$ "whost"] == true && _p[$ "pz"] == true;
}

// A partner's pause holds the shared clock while both can still walk: the host's pz always, hers unless the host rule is "host".
function mp_pause_time_held(_p) {
    return mp_pause_host_says(_p) || mp_pause_partner_says(_p);
}

// The pause status the joiner should have: _want = the host is paused, _held = we set the menu flag earlier, _own = a menu of hers
// pauses by itself. Pure; returns { status, held }.
function mp_pause_next(_status, _want, _held, _own) {
    if (_want) { return { status: set_flag(_status, PauseStatus.MENU), held: true }; }
    if (!_held) { return { status: _status, held: false }; }
    return { status: _own ? _status : remove_flag(_status, PauseStatus.MENU), held: false };
}

// One of her open menus pauses the game by itself.
function mp_pause_own_menu() {
    for (var _i = 0; _i < ANCHOR.open_menus.count(); _i++) {
        if (ANCHOR.open_menus.get(_i).data.pause == PauseStatus.MENU) { return true; }
    }
    return false;
}

// The host is paused and she should stand still with him: connected, in the world, not in a scene, not at the end of the day.
function mp_pause_wanted() {
    return false; // user 12.12.2026: the host's pause must not freeze her too; the rest stays so a held flag is still given back
    if (mt_role() != "join" || !instance_exists(obj_ari) || !is_world_room(room())) { return false; }
    if (!mp_pause_host_says(global[$ "mp_partner"]) || mp_presence_state().cur != 1) { return false; }
    // Not while her world copy is still on its way (a frozen game would stall it), nor in the end-of-day sequence.
    return !has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE) && ANCHOR.get_menu(Menu.Eod) == undefined && !mp_asleep()
        && !mp_world_apply_pending() && ARI.end_of_day_sequence == false && !LEAVING_EOD;
}

// Every frame, also with the role off (the flag must go then). Joiner: follows the host's pause. Cheap when nothing is held.
function mp_pause_tick() {
    var _held = global[$ "mp_pz_held"] == true;
    if (!_held && mt_role() != "join") { return; }
    var _want = mp_pause_wanted();
    if (!_want && !_held) { return; }
    var _r = mp_pause_next(PAUSE_STATUS, _want, _held, _held && !_want && mp_pause_own_menu());
    PAUSE_STATUS = _r.status;
    global.mp_pz_held = _r.held;
}

// Fail-safe when the tick threw: give the flag back, never hold a pause nobody can end.
function mp_pause_release() {
    if global[$ "mp_pz_held"] != true { return; }
    global.mp_pz_held = false;
    var _own = false;
    try { _own = mp_pause_own_menu(); } catch (_e) { _own = false; }
    if (!_own) { PAUSE_STATUS = remove_flag(PAUSE_STATUS, PauseStatus.MENU); }
}
