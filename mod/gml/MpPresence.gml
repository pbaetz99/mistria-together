// The partner as a person: a name tag over the figure, toasts when the partner comes, goes or drops out,
// and a clean way out (the host is asked before closing the farm, the guest is told when it was closed).
// All text goes through the game's own toasts, popups and toast plate; nothing here draws every frame
// except moving the tag.
#macro MP_PRESENCE_UP_US      1000000   // a connect must hold this long (microseconds) before it counts
#macro MP_PRESENCE_DOWN_US    1500000   // a drop must hold this long: relay reconnects and flapping stay quiet
#macro MP_PRESENCE_LOST_MAX_US 60000000  // a drop this long is a leave: the guest is told, the host hears "left"
#macro MP_PRESENCE_BYE_US     20000000  // a goodbye with no drop this long after it: the partner came straight back (Solo, then Join)
#macro MP_PRESENCE_NAME_US    2000000   // a toast waits this long for the partner's name before using the stand-in
#macro MP_PRESENCE_QUEUE_US   10000000  // a toast the game could not show yet is dropped after this long
#macro MP_PRESENCE_TOAST_DUCK 120       // frames the same toast text is not shown twice
#macro MP_PRESENCE_EXIT_FRAMES 60       // frames between "I am leaving" and the fade, so the relay can deliver it
#macro MP_NAMETAG_DY          -48       // px above the figure's feet, over the head (DingalingMenu.gml:84 uses -40)
#macro MP_NAMETAG_MAX_CHARS   16
#macro MP_NAMETAG_SHOW_MS     3000      // the name stays this long when the partner first shows up at our place
#macro MP_NAMETAG_HOVER_HALF_W 12       // px each side of the figure's feet that count as "the mouse is on her"
#macro MP_NAMETAG_HOVER_UP    40        // px above the feet (head), the mouse still counts
#macro MP_NAMETAG_HOVER_DOWN  4         // px below the feet
#macro MP_NAMETAG_NEAR        64        // px: a gamepad player only gets the interact check for a partner this close
#macro MP_IND_DY              22        // px between the gold plate and the indicator under it: the "+gold" text rests there, 8 to 20 px down (InfoHudMenu.gml GoldAnimator)
#macro MP_IND_TEXT_X          15        // px from the plate's left edge to the text (the dot sits in the first 10)

// Presence state of the current role and relay session (role|join code, the same key that restarts the relay and resets the
// event list). A new session starts over, so a stale status file from the session before can neither toast nor count as a
// drop; a rewrite of the control file with unchanged settings (address, port, Steam box) keeps the state.
function mp_presence_state() {
    var _rt = __mt_runtime();
    var _s  = _rt[$ "pres"];
    var _role = mt_role();
    if (_s == undefined || _s.role != _role || _s.key != _rt[$ "control_key"]) {
        var _name = (_s == undefined) ? undefined : _s.name;
        _s = {
            role: _role, key: _rt[$ "control_key"],
            cur: (_role == "host") ? 0 : undefined, // host: nobody is here when the farm opens, so the first join toasts
            cand: undefined, cand_t: 0,
            hb: undefined, hb_same: 0,
            lost: false,    // "Lost connection" was shown and "Back with" is owed
            lost_at: 0,     // when the drop was shown (get_timer), for the give-up after MP_PRESENCE_LOST_MAX_US
            gone: false,    // guest only: the popup is for a partner who never came back, not for a closed farm
            gone_popup: undefined, // guest only: that popup while it is open, closed when she comes back after all
            bye: false,     // the partner said goodbye: the drop that follows is no surprise
            bye_at: 0,
            closed: false,  // guest only: the host closed the farm, the popup is still to be shown
            err: undefined, // relay error detail already toasted (wrong_code, unreachable, ...), so each reason toasts once
            name: _name,
            queue: [],
        };
        _rt.pres = _s;
        _rt.quit_at = undefined; // a leave still pending belonged to the old session
        _rt.quit_desktop = false;
    }
    return _s;
}

// The partner's name once it has arrived (remote.json), remembered for toasts after the data is gone.
function mp_presence_name() {
    var _s = mp_presence_state();
    var _p = global[$ "mp_partner"];
    var _n = is_struct(_p) ? _p[$ "name"] : undefined;
    if (is_string(_n) && _n != "") { _s.name = _n; }
    return _s.name;
}

// Queue a toast: _key is an eng.toml key with "{}" for the name, _lead true when the name starts the sentence.
function mp_presence_toast(_key, _lead) {
    array_push(mp_presence_state().queue, { key: _key, lead: _lead, text: undefined, t: get_timer() });
    mp_presence_flush();
}

// Queue a finished text (no name to wait for).
function mp_presence_toast_text(_text) {
    array_push(mp_presence_state().queue, { key: undefined, lead: false, text: _text, t: get_timer() });
    mp_presence_flush();
}

// Show what is queued as soon as the game can: the toast menu exists and the name is known (or has waited long enough).
function mp_presence_flush() {
    var _q = mp_presence_state().queue;
    if (array_length(_q) == 0) { return; }
    if (!instance_exists(obj_ari)) { array_resize(_q, 0); return; } // never on the title screen
    var _now = get_timer();
    var _keep = [];
    for (var _i = 0; _i < array_length(_q); _i++) {
        var _e = _q[_i];
        var _age = _now - _e.t;
        var _name = mp_presence_name();
        var _ready = ANCHOR.get_menu(Menu.InfoToasts) != undefined && (_e.text != undefined || _name != undefined || _age >= MP_PRESENCE_NAME_US);
        if (_ready) {
            if (_name == undefined) { _name = mt_str(_e.lead ? "partner_unknown_cap" : "partner_unknown"); }
            create_notification(ANCHOR.wrap_for_local(_e.text ?? mt_tr(_e.key, [_name])), MP_PRESENCE_TOAST_DUCK);
        } else if (_age < MP_PRESENCE_QUEUE_US) {
            array_push(_keep, _e);
        }
    }
    mp_presence_state().queue = _keep;
}

// A relay error gets its own toast, except "can't reach" for a link that was up: "Lost connection" says that already (AP-43, one
// message per situation; the user counted two toasts for one drop).
function mp_presence_err_says(_err, _s) {
    if (_err == undefined) { return false; }
    return !((_err == "unreachable" || _err == "unreachable_steam") && (_s.cur == 1 || _s.lost));
}

// Every 30 frames (MpBoot): quit timer, connection changes, the guest's "farm closed" popup.
function mp_presence_poll() {
    mp_diag_arm_tick(); // the consent question asked from the Co-op tab (MpDiag.gml)
    var _rt = __mt_runtime();
    if (_rt[$ "quit_at"] != undefined && _rt.fc >= _rt.quit_at) {
        _rt.quit_at = undefined;
        if (_rt[$ "quit_desktop"] == true) { _rt.quit_desktop = false; game_end(); return; }
        if (_rt[$ "quit_solo"] == true) { mt_set_role("off"); _rt.quit_solo = false; return; } // Solo from the Co-op tab, after the goodbye
        mt_title_exit();
        return;
    }
    if (!instance_exists(obj_ari)) { return; }
    var _s = mp_presence_state();
    mp_presence_flush();
    mp_presence_closed_popup(_s);
    mp_invite_ack_tick(); // MpInvite.gml
    mp_scene_tp_tick(); // MpSceneTp.gml
    try { mp_scene_wait_ind_tick(); } catch (_e) { mp_prog_err("scene_wait_ind", _e); } // MpSceneTp.gml
    try { mp_scene_solo_tick(); } catch (_e) { mp_prog_err("scene_solo", _e); } // MpSceneTp.gml

    var _st = try_read_json_file(mp_dir() + "/mp_status.json", undefined, false);
    // Another role's status (relay not caught up yet) says nothing about this session.
    if (!is_struct(_st) || _st[$ "role"] != _s.role) { return; }
    mt_fhn_status(_st); // has the relay bound a key to her figure (MpFarmhandNet.gml)
    // Why the relay cannot connect (wrong code, unreachable, full, Steam): the menu's own status text, once per reason.
    var _err = (_st[$ "state"] == "error") ? string(_st[$ "detail"] ?? "") : undefined;
    // After a drop our own old link holds the guest seat until the host's timeout (5 s): that is a reconnect, not a full farm.
    if (_err == "session_full" && (_s.lost || _s.cur == 1)) { _err = undefined; }
    if (_err != _s.err) {
        _s.err = _err;
        if (mp_presence_err_says(_err, _s)) { mp_presence_toast_text(mt_status_format(_st)); }
    }
    var _hb = _st[$ "hb"];
    var _hb_prev = _s.hb;
    _s.hb_same = (_hb == _s.hb) ? _s.hb_same + 1 : 0;
    _s.hb = _hb;
    // Guest before her first state: a status file left from the last session (relay not up yet) still says "connected".
    // Decide only on a beating file or a stale one, else she hears "Lost connection" and "Back with" for her own join.
    if (_s.cur == undefined && (_hb_prev == undefined || _hb == _hb_prev) && _s.hb_same < MT_STATUS_STALE_MAX) { return; }
    // A relay that stopped writing counts as gone (same limit as the menu's status line). So does a partner whose game
    // stopped writing its state (mp_read_state drops global.mp_partner after MP_PARTNER_STALE_MS) while the relay link
    // itself is still up, e.g. a frozen or crashed game on the other side.
    var _n = (_s.hb_same < MT_STATUS_STALE_MAX && (_st[$ "peers"] ?? 0) > 0 && is_struct(global[$ "mp_partner"])) ? 1 : 0;

    var _now = get_timer();
    // Nobody comes back after a minute: the guest gets the farm-closed popup (with its own title), the host hears "left".
    if (_s.lost && _now - _s.lost_at >= MP_PRESENCE_LOST_MAX_US) {
        _s.lost = false;
        if (_s.role == "join") { _s.closed = true; _s.gone = true; }
        else { mp_presence_toast("toast_left", true); }
    }
    if (_s.bye && _s.cur == 1 && _n == 1 && _now - _s.bye_at >= MP_PRESENCE_BYE_US) {
        _s.bye = false; // else the next real drop stays silent
        if (_s.role == "host") { mp_presence_toast("toast_joined", true); }
    }
    if (_n != _s.cand) { _s.cand = _n; _s.cand_t = _now; }
    if (_n == _s.cur || _now - _s.cand_t < ((_n == 1) ? MP_PRESENCE_UP_US : MP_PRESENCE_DOWN_US)) { return; }

    var _was = _s.cur;
    _s.cur = _n;
    if (_was == undefined) { return; }  // guest: the first state seen is her own join, no toast
    if (_n == 1) {
        // Back after the minute: the "can't reach" popup, pending behind a menu or open, no longer applies.
        var _gone = _s.gone || _s.gone_popup != undefined;
        if (_gone) {
            _s.closed = false;
            _s.gone = false;
            if (_s.gone_popup != undefined) { _s.gone_popup.close(); _s.gone_popup = undefined; }
        }
        if (_s.lost || _gone) { mp_presence_toast("toast_back", false); }
        else if (_s.role == "host") { mp_presence_toast("toast_joined", true); }
        _s.lost = false;
        _s.bye  = false;
    } else if (!_s.bye) {
        _s.lost = true;
        _s.lost_at = _now;
        mp_presence_toast("toast_lost", false);
    }
}

// ---------------------------------------------------------------- leaving the farm

// The partner said goodbye (event "mpbye", MpMutations): h = it was the host closing the farm.
function mp_presence_on_bye(_ev) {
    var _s = mp_presence_state();
    _s.bye = true;
    _s.bye_at = get_timer();
    if (_ev[$ "h"] == true) { if (_s.role == "join") { _s.closed = true; } }
    else if (_s.role == "host") { mp_presence_toast("toast_left", true); }
}

// Something (menu, scene, mine, sleep, another popup) is in the way of a window of ours.
function mp_presence_blocked(_mine_ok = false) {
    return mp_world_is_busy(_mine_ok) || mp_scene_id() != "" || global.mp_bed_wait != undefined || ANCHOR.get_menu(Menu.Popup) != undefined;
}

// Guest: the host closed the farm. Waits until nothing else is in the way.
function mp_presence_closed_popup(_s) {
    if (!_s.closed || mp_presence_blocked()) { return; }
    _s.closed = false;
    var _gone = _s.gone;
    _s.gone = false;
    mmapi_log_info(MT_MOD, "presence: farm-closed popup (" + (_gone ? "host gone a minute" : "host said goodbye") + ")");
    // Her copy of his farm is not played alone (user 12.12.2026): every close goes to the title (MpTitle.gml mt_guest_leave).
    var _p = popup_creator(
        ANCHOR.wrap_for_local(mt_tr(_gone ? "gone_title" : "closed_title", [mp_presence_name() ?? mt_str("partner_unknown_cap")])),
        ANCHOR.wrap_for_local(mt_str("closed_body")));
    _p.create_button(ANCHOR.wrap_for_local(mt_str("closed_back")));
    _p.close_callback = mt_guest_leave;
    _p.spawn();
    if (_gone) { _s.gone_popup = _p; }
}

// Two-button popup. The game spaces the buttons 80 px apart, which overlaps once both labels are wider than that:
// then widen the plate and place the buttons by their real widths.
function mp_presence_popup(_title, _body, _l, _lcb, _largs, _r, _rcb, _rargs) {
    var _p = popup_creator();
    var _wl = max(60, ANCHOR.width_for_text_container(_l, 18));
    var _wr = max(60, ANCHOR.width_for_text_container(_r, 18));
    var _wide = (_wl + _wr + 12 > 160);
    if (_wide) { _p.backplate.set_width(max(180, _wl + _wr + 36)); }
    _p.add_title(ANCHOR.wrap_for_local(_title));
    _p.add_description(ANCHOR.wrap_for_local(_body));
    var _bl = _p.create_button(ANCHOR.wrap_for_local(_l), _lcb, _largs);
    var _br = _p.create_button(ANCHOR.wrap_for_local(_r), _rcb, _rargs);
    if (_wide) {
        var _half = (_wl + _wr + 6) / 2;
        _bl.set_x(floor(_wl / 2 - _half));
        _br.set_x(floor(_half - _wr / 2));
    }
    _p.spawn();
    return _p;
}

#macro MP_POPUP_ARM_US 500000   // the right button of a window nobody asked for takes nothing until E and the mouse rested this long

// For a window that comes up mid-play: its right button sits on Interact and the game takes that press from the first frame on, so an E
// meant for the ladder went "Go there" (lab 12, 27.12.2026: 10 of 10). Locked until E and the mouse were left alone for a moment; until then
// E / A, the left mouse button (her tool) and Back (B jumps on a gamepad) are swallowed too: left to the game they are a click beside the window
// (Anchor.gml take_tap), the left button or a close, and each is an unread No. Call it after spawn(): nodes think newest first, so ours sees the press before all others.
// _own: the window locks its button itself (MpInvite.gml, MpDiag.gml), the keys are only swallowed.
function mp_popup_arm(_p, _own = false) {
    var _yes = _own ? undefined : _p.buttons.last();
    if (_yes != undefined) { _yes.lock(); }
    ANCHOR.positional(_p.canvas).set_think_callback(mp_popup_arm_think, [_p, _yes, { at: get_timer() + MP_POPUP_ARM_US, done: false }]);
}

function mp_popup_arm_think(_p, _yes, _st) {
    if (_st.done) { return; }
    var _now = get_timer();
    // canvas locked: closing, or another window on top; an unlock would open the button under it (Node.gml set_unlocked)
    if (!_p.canvas.is_unlocked() || INPUT.check(InputId.Interact) || INPUT.pressed(InputId.Interact) || INPUT.check(InputId.LeftMouse) || INPUT.pressed(InputId.LeftMouse)) {
        _st.at = _now + MP_POPUP_ARM_US;
    }
    if (_now < _st.at) { // each lasts for this frame (Input.gml begin_frame)
        INPUT.override_input(InputId.Interact); INPUT.override_input(InputId.LeftMouse); INPUT.override_input(InputId.MenuBack);
        return;
    }
    _st.done = true;
    if (_yes != undefined) { _yes.unlock(); }
}

// The game's own way to the title (SettingsMenu.gml:1183-1196).
function mt_title_exit() {
    SCREEN_FADER.fade_out(FADE_SPEED_TRANSITION, function() {
        Game.exit_to_menu();
    });
}

// Tell the partner, then leave once the relay had time to deliver it (the title screen switches the relay off).
function mp_presence_say_bye(_host) {
    var _rt = __mt_runtime();
    if (_rt[$ "quit_at"] != undefined) { return; }
    if (!_host) { mt_fhn_bye(); try { mp_chest_save_tick(true); } catch (_ce) { show_debug_message("[MT] chest save on leave failed: " + string(_ce)); } } // her chest edit still waiting for her own file (MpDay.gml); her figure as she leaves, while the link still stands (MpFarmhandNet.gml)
    mp_emit_event({ k: "mpbye", h: _host });
    _rt.quit_at = _rt.fc + max(MP_PRESENCE_EXIT_FRAMES, mt_sync_interval() * 3);
}

// "Back to title" in the Settings menu while the partner is connected.
function mp_presence_title_tap() {
    if (mt_role() == "off" || !mp_partner_connected()) { mt_title_exit(); return; }
    if (mt_role() != "host") { mp_presence_say_bye(false); return; }
    mp_presence_popup(
        mt_str("quit_title"), mt_tr("quit_body", [mt_partner_name()]),
        mt_str("quit_keep"), undefined, undefined,
        mt_str("quit_close"), mp_presence_say_bye, [true]);
}

// Settings menu: the exit page builds its rows through a callback that is a local function of the menu.
// Swap that callback for one that puts our row in place of "Back to title" while a partner is connected;
// otherwise it runs the game's own, so Solo is untouched. Quit to desktop says goodbye first, then ends the game.
function mp_presence_hook_exit(_menu) {
    try {
        var _el = _menu[$ "categories"][$ "exit_cat"];
        var _cb = (_el == undefined) ? undefined : _el.event_callbacks.tap;
        if (_cb == undefined || _menu[$ "mp_exit_hooked"] == true || array_length(_cb.arg_array) < 2) { return; }
        _menu.mp_exit_hooked  = true;
        _menu.mp_vanilla_exit = _cb.arg_array[1];
        _el.set_tap_callback(_cb.func, [_cb.arg_array[0], method(_menu, mp_presence_exit_rows)], true);
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "could not hook the exit page: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// Runs with self = the Settings menu (method() above).
function mp_presence_exit_rows() {
    if (mt_role() == "off" || !is_world_room(room()) || !mp_partner_connected()) { self.mp_vanilla_exit(); return; }
    self.element("misc_local/return_to_main_menu").set_tap_callback(mp_presence_title_tap);
    self.element("misc_local/exit_to_desktop").set_tap_callback(mp_presence_desktop_tap);
}

// "Quit to desktop" while the partner is connected: tell them (mpbye), the poll ends the game once the relay had its turn.
function mp_presence_desktop_tap() {
    if (mt_role() == "off" || !mp_partner_connected()) { game_end(); return; }
    __mt_runtime().quit_desktop = true;
    mp_presence_say_bye(mt_role() == "host");
}

// ---------------------------------------------------------------- name tag

// Role off: nothing of ours stays on screen, no leave is pending.
function mp_presence_off() {
    var _rt = __mt_runtime();
    _rt.quit_at = undefined;
    _rt.quit_desktop = false;
    _rt.quit_solo = false;
    _rt.pres = undefined; // Solo ends the session: the poll does not run here, so only this keeps a re-join from starting as "connected" with a "Lost connection" toast
    _rt.tag_seen = false;
    mp_invite_off_tick(); // MpInvite.gml: Steam invites while playing solo
    mp_diag_arm_tick();   // the consent question's yes opens after a moment (MpDiag.gml)
    mp_indicator_hide(_rt);
    var _t  = _rt[$ "tag"];
    if (_t == undefined) { return; }
    _rt.tag = undefined;
    if (_t.anchor == ANCHOR && !_t.canvas.freed && !_t.canvas.marked_for_death) { ANCHOR.free_node(_t.canvas); }
}

// Should the name show now: the mouse is on her figure; a gamepad player has her as the interact target (the game's own pick,
// Interactable.gml); or she has just shown up at our place (_rt.tag_until).
function mp_nametag_wanted(_rt, _g) {
    if current_time() < (_rt[$ "tag_until"] ?? 0) { return true; }
    if game_paused() { return false; }
    if ON_GAMEPAD {
        if point_distance(_g.x, _g.y, obj_ari.x, obj_ari.y) > MP_NAMETAG_NEAR { return false; }
        var _l = _rt[$ "tag_list"];
        if _l == undefined { _l = ds_list_create(); _rt.tag_list = _l; } // our own list: the game keeps its collision_list
        var _pick = find_nearest_interactable(_l, obj_ari);
        return _pick != undefined && _pick.id == _g.id;
    }
    var _dx = mouse_x() - _g.x;
    var _dy = mouse_y() - (_g.y + _g.z);
    return abs(_dx) <= MP_NAMETAG_HOVER_HALF_W && _dy >= -MP_NAMETAG_HOVER_UP && _dy <= MP_NAMETAG_HOVER_DOWN;
}

// Every frame while a role is on: keep the tag over the partner's figure, hidden when it would sit on scene UI.
// Anchor text is the only text the game draws in the world (DingalingMenu.gml does the same for level-ups);
// the plate is the toast box, the text its own font and palette (InfoToastsMenu.gml:41-57).
function mp_nametag_tick() {
    var _rt = __mt_runtime();
    var _t  = _rt[$ "tag"];
    if (mp_nametag_stale(_t)) { _t = undefined; _rt.tag = undefined; }
    var _g  = undefined;
    var _name = undefined;
    if (instance_exists(obj_ari) && instance_exists(obj_mp_ghost) && is_struct(global[$ "mp_partner"])
        && mp_scene_id() == "" && ANCHOR.get_menu(Menu.Eod) == undefined) {
        _g = mp_find_ghost(string(global.mp_partner[$ "player_id"]));
        _name = mp_presence_name();
    }
    var _here = (_g != undefined && _g.visible == true && _name != undefined);
    if (_here && !(_rt[$ "tag_seen"] ?? false)) { _rt.tag_until = current_time() + MP_NAMETAG_SHOW_MS; } // she just appeared in our place
    _rt.tag_seen = _here;
    if (!_here || !mp_nametag_wanted(_rt, _g)) {
        if (_t != undefined && _t.on) { _t.canvas.disable(); _t.on = false; }
        return;
    }
    if (_t == undefined) { _t = mp_nametag_make(); _rt.tag = _t; }
    mp_nametag_name(_t, _name);
    if (!_t.on) { _t.canvas.enable(); _t.on = true; }
    mp_nametag_at(_t, _g.x, _g.y + _g.z);
}

// The tag nodes: toast box, own font, centred; kept by mp_nametag_tick (the partner) and mp_npcname_tick (villager under the mouse).
function mp_nametag_make() {
    var _c = ANCHOR.canvas(ANCHOR.screen_canvas, 100, AnchorLayer.WorldSpace)
        .set_align(Align.Center, Align.Middle)
        .set_size_to_screen();
    var _plate = ANCHOR.nine_slice(_c)
        .set_sprite(spr_ui_hud_quest_toast_box)
        .set_align(Align.Center, Align.Middle);
    var _txt = ANCHOR.text(_plate)
        .set_lut(COMMON_LUT)
        .set_align(Align.Center, Align.Middle);
    return { anchor: ANCHOR, canvas: _c, plate: _plate, text: _txt, name: undefined, on: true };
}

// Text and size only when the name changed (also her speech bubble, MpSceneTogether.gml mp_st_say_tick, with its own _max).
function mp_nametag_name(_t, _name, _max = MP_NAMETAG_MAX_CHARS) {
    if (_t.name == _name) { return; }
    _t.name = _name;
    var _shown = string_copy(_name, 1, _max);
    _t.text.set_text(_shown);
    // Sized as the game sizes its toasts (InfoToastsMenu.gml:33-37): the font's own string size, not a node measured before its first layout.
    draw_set_font(ANCHOR.get_text_font());
    _t.plate.set_size(string_width(_shown) + 10, string_height(_shown) + 6);
}

// Over the feet at world _x, _y.
function mp_nametag_at(_t, _x, _y) {
    _t.plate.set_xy(
        floor(_x - CAMERA.cam_pos.x - CAMERA.view_width / 2),
        floor(_y - CAMERA.cam_pos.y - CAMERA.view_height / 2 + MP_NAMETAG_DY));
}

// A tag left over from before the Anchor was rebuilt: drop it, never free it (freeing an unknown node crashes, Anchor.gml:1692).
function mp_nametag_stale(_t) {
    return _t != undefined && (_t.anchor != ANCHOR || _t.canvas.freed || _t.canvas.marked_for_death);
}

// ---------------------------------------------------------------- villager name under the mouse

// Is the villager at _x, _y (feet) under the mouse _mx, _my, and in front of the best so far (_best_y)? Same box as the partner's tag.
function mp_npcname_beats(_mx, _my, _x, _y, _best_y) {
    var _dy = _my - _y;
    return abs(_mx - _x) <= MP_NAMETAG_HOVER_HALF_W && _dy >= -MP_NAMETAG_HOVER_UP && _dy <= MP_NAMETAG_HOVER_DOWN && _y > _best_y;
}

function mp_npcname_safe() {
    try { mp_npcname_tick(); } catch (_e) { show_debug_message("[MT] villager name failed: " + string(_e)); }
}

// Every frame, Solo too: the name of the villager the mouse is on (the game's own localised name), over his head.
// Not in a pause (menu, dialogue, cutscene), not in a shared scene, and never together with the partner's tag.
function mp_npcname_tick() {
    var _rt = __mt_runtime();
    var _t  = _rt[$ "ntag"];
    if (mp_nametag_stale(_t)) { _t = undefined; _rt.ntag = undefined; }
    var _hit = undefined;
    var _ptag = _rt[$ "tag"];
    if (instance_exists(obj_ari) && !ON_GAMEPAD && !game_paused() && mp_scene_id() == "" && !(_ptag != undefined && _ptag.on)) {
        var _mx = mouse_x();
        var _my = mouse_y();
        var _by = -infinity;
        with (par_NPC) {
            if (self.visible && mp_npcname_beats(_mx, _my, self.x, self.y, _by)) { _by = self.y; _hit = self; }
        }
    }
    if (_hit == undefined) {
        if (_t != undefined && _t.on) { _t.canvas.disable(); _t.on = false; }
        return;
    }
    if (_t == undefined) { _t = mp_nametag_make(); _rt.ntag = _t; }
    mp_nametag_name(_t, local_get(NPC_PROTOTYPES[_hit.npc_id].name));
    if (!_t.on) { _t.canvas.enable(); _t.on = true; }
    mp_nametag_at(_t, _hit.x, _hit.y);
}

// ---------------------------------------------------------------- connection indicator

// A dot and a few words under the gold in the HUD: is the partner here. It hangs on the game's own info HUD, so scale,
// resolution, fades and every HUD hide (menus, journal, end of day, cutscenes, loading) apply without a check of ours,
// and its nodes are freed together with that menu (room change, title). We never free them ourselves (Anchor.gml:1692).
// Looks: the toast plate of the name tag, its font and palette; dot colours are the game's own.

// "up" partner here, "bed" partner lies in bed waiting for us, "scene" partner is in a cutscene, "error" the relay cannot connect, "lost" connection dropped,
// "wait" host without a guest, "look" guest without a farm, "" show nothing. Reads the state the poll above keeps up (no file read here).
function mp_indicator_kind() {
    if (!mt_indicator_enabled() || !instance_exists(obj_ari) || has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE)) { return ""; }
    var _s = mp_presence_state();
    var _w = global[$ "mp_scene_tp"];
    // a scene waits for the partner (MpSceneTp.gml), also while she is away; the red and gold connection states stay
    if (_s.err == undefined && !_s.lost && is_struct(_w) && is_string(_w[$ "ind"]) && _w.ind != "") { return _w.ind; }
    if (_s.cur == 1) {
        var _m = global[$ "mt_mine"]; // a ladder down in the mine waits for one of us (MpMine.gml mt_mine_down_tick)
        if (is_struct(_m) && is_string(_m[$ "ind"]) && _m.ind != "") { return _m.ind; }
        var _p = global[$ "mp_partner"];
        // In bed waiting, or already on the end-of-day screen (passed out, or sent home from the clinic): she waits for us.
        if (is_struct(_p) && (_p[$ "zw"] == true || _p[$ "zz"] == true)) { return "bed"; }
        if (mp_pause_host_says(_p) || mp_pause_partner_says(_p)) { return "pause"; } // either Esc menu stops both clocks (MpPause.gml)
        // In a cutscene: her figure stands still meanwhile, so say why (cs is the scene id she is in, "" otherwise). Crafting (cooking,
        // smithing, woodworking) is a cutscene too, but says what she does (csk = the skill, user 12.12.2026).
        if (!is_struct(_p) || !is_string(_p[$ "cs"]) || _p.cs == "") { return "up"; }
        return is_string(_p[$ "csk"]) ? "craft" : "scene";
    }
    if (_s.err != undefined) { return "error"; }
    if (_s.lost) { return "lost"; }
    return (_s.role == "host") ? "wait" : "look";
}

function mp_indicator_color(_kind) {
    if (_kind == "up" || _kind == "bed" || _kind == "scene" || _kind == "pause" || string_pos("ind_craft", _kind) == 1) { return make_color_rgb(92, 201, 123); }  // stamina flash, fiddle/misc.toml perk_vfx
    if (_kind == "lost" || string_pos("scene_waiting", _kind) == 1) { return make_color_rgb(255, 206, 74); }  // gold gained, InfoHudMenu.gml:362
    if (_kind == "error") { return make_color_rgb(255, 82, 72); }  // gold lost, InfoHudMenu.gml:363
    return make_color_rgb(145, 121, 138);                          // settings divider, SettingsMenu.gml:94
}

function mp_indicator_build(_hud) {
    var _plate = ANCHOR.nine_slice(_hud.bottom_backplate)
        .set_sprite(spr_ui_hud_quest_toast_box)
        .set_align(Align.RightIn, Align.BottomOut)
        .set_y(MP_IND_DY)
        .set_alpha(0);
    // A round dot out of two bars (no art of its own).
    var _dh = ANCHOR.nine_slice(_plate).set_sprite(spr_pixel_nine_slice).set_size(5, 3).set_align(Align.LeftIn, Align.Middle).set_x(5);
    var _dv = ANCHOR.nine_slice(_plate).set_sprite(spr_pixel_nine_slice).set_size(3, 5).set_align(Align.LeftIn, Align.Middle).set_x(6);
    var _txt = ANCHOR.text(_plate)
        .set_lut(COMMON_LUT)
        .set_align(Align.LeftIn, Align.Middle)
        .set_x(MP_IND_TEXT_X);
    return { anchor: ANCHOR, hud: _hud, plate: _plate, dot_h: _dh, dot_v: _dv, text: _txt, kind: undefined, name: undefined };
}

// Every frame while a role is on; builds and changes text only when kind, name or HUD changed.
function mp_indicator_tick() {
    var _rt   = __mt_runtime();
    var _ind  = _rt[$ "ind"];
    var _kind = mp_indicator_kind();
    if (_ind == undefined && _kind == "") { return; }
    var _hud = ANCHOR.get_menu(Menu.InfoHud);
    // Left over from a HUD that is gone (freed with its children) or an Anchor that was rebuilt: drop it, never free it.
    if (_ind != undefined && (_ind.anchor != ANCHOR || _ind.hud != _hud || _ind.plate.freed || _ind.plate.marked_for_death)) {
        _ind = undefined;
        _rt.ind = undefined;
    }
    if (_hud == undefined || _hud[$ "bottom_backplate"] == undefined) { return; }
    if (_ind == undefined) {
        if (_kind == "") { return; }
        _ind = mp_indicator_build(_hud);
        _rt.ind = _ind;
    }
    var _name = (_kind == "up" || _kind == "bed" || _kind == "scene" || _kind == "craft" || _kind == "pause" || string_pos("scene_waiting", _kind) == 1) ? (mp_presence_name() ?? "") : ""; // as received: no string is built while nothing changed
    if (_kind == "craft") { _kind = mp_ind_craft_key(global.mp_partner[$ "csk"]); } // one text per skill, so a new skill redraws
    if (_ind.kind == _kind && _ind.name == _name) { return; }
    _ind.kind = _kind;
    _ind.name = _name;
    if (_kind == "") { _ind.plate.set_alpha(0); return; }
    var _shown = string_copy((_name != "") ? _name : mt_str("ind_partner"), 1, MP_NAMETAG_MAX_CHARS);
    if (_kind == "up")       { _ind.text.set_text(_shown); }
    else if (_kind == "bed") { _ind.text.set_text(mt_tr("ind_bed", [_shown])); }
    else if (_kind == "scene") { _ind.text.set_text(mt_tr("ind_scene", [_shown])); }
    else if (string_pos("ind_craft", _kind) == 1 || string_pos("scene_waiting", _kind) == 1) { _ind.text.set_text(mt_tr(_kind, [_shown])); }
    else if (_kind == "pause") { _ind.text.set_text(mt_tr("ind_pause", [_shown])); }
    else                     { _ind.text.set_text(mt_str("ind_" + _kind)); }
    var _c = mp_indicator_color(_kind);
    _ind.dot_h.set_color(_c);
    _ind.dot_v.set_color(_c);
    var _m = _ind.text.measure();
    _ind.plate.set_size(MP_IND_TEXT_X + _m.x + 7, _m.y + 6);
    _ind.plate.set_alpha(1);
}

// Role off or the setting turned off: nothing stays visible. The nodes stay in the HUD (freed with it) for the next time.
function mp_indicator_hide(_rt) {
    var _ind = _rt[$ "ind"];
    if (_ind == undefined || _ind.kind == "" || _ind.kind == undefined) { return; }
    _ind.kind = "";
    if (_ind.anchor == ANCHOR && !_ind.plate.freed && !_ind.plate.marked_for_death) { _ind.plate.set_alpha(0); }
}

// ---------------------------------------------------------------- update popups

#macro MP_UPDATE_POLL_US 2000000   // microseconds between reads of mp_update.json (its own clock: Solo has no frame counter)
#macro MP_UPDATE_REMIND_US 1800000000 // AP-53: "Update ready" again at most every 30 minutes (and at each visit of the title)

// Reads what the relay says about its updates (mp_update.json) and shows each (state, seq) once as a popup, Solo included.
// "Seen" lives in update_seen.json, which only the mod writes: { staged: seq, installing: seq, installed: seq, failed: seq }.
function mp_update_tick() {
    var _rt  = __mt_runtime();
    var _now = get_timer();
    if (_now - (_rt[$ "upd_t"] ?? -MP_UPDATE_POLL_US) < MP_UPDATE_POLL_US) { return; }
    _rt.upd_t = _now;
    // Never over a menu, scene, dialogue, loading fade or another popup: the next poll tries again.
    if (!instance_exists(obj_ari) || mp_presence_blocked()) { return; }
    var _u = try_read_json_file(mp_dir() + "/mp_update.json", undefined, false);
    if (!is_struct(_u)) { return; }
    var _state = _u[$ "state"];
    var _seq   = _u[$ "seq"];
    if (!is_string(_state) || !is_real(_seq)) { return; }
    var _key = undefined;
    var _arg = "";
    if (_state == "downloading") { return; } // AP-56: no toasts while it downloads, the one window says it once it is ready
    if (_state == "staged") {
        if (!mt_updates_enabled()) { return; } // switched off in the menu: the net part takes the bundle back within a second
        if (_u[$ "version"] == MT_VERSION) { return; } // already running it (a stale file after the Windows 2.1 helper)
        if (_rt[$ "upd_pop_at"] == undefined) { _rt.upd_pop_at = _now; } // shown in an earlier run and no title visit yet: the 30 minutes start now
        if (mp_update_remind_due(_seq, mp_update_seen(_rt)[$ "staged"], _rt[$ "upd_pop_at"], _now, false)) { mp_update_ready_popup(_u, _seq, false); }
        return;
    }
    if (_state == "needs_setup") { _key = mp_update_why_key(_u); }
    else if (_state == "failed") { _key = "update_failed"; }
    else if (_state == "installing") { _key = "update_busy"; }
    else if (_state == "installed") {
        // Only a new mod is news, and only once it really runs; a game started during the install still has the old one.
        if (_u[$ "mod_changed"] != true) { _key = ""; }
        else if (_u[$ "version"] == MT_VERSION) { _key = "update_done"; _arg = MT_VERSION; }
        else if (_u[$ "game_started_during"] == true) { _key = "update_busy"; _state = "installing"; }
    }
    if (_key == undefined) { return; }
    if (mp_update_seen(_rt)[$ _state] == _seq) { return; }
    if (_key == "update_done" && mt_changelog_seen() == MT_VERSION) { _key = ""; } // "What's new" said it already
    if (_key != "") {
        var _p = popup_creator(ANCHOR.wrap_for_local(mt_str(_key + "_title")), ANCHOR.wrap_for_local(mt_tr(_key + "_body", [_arg])));
        _p.create_button("misc_local/ok");
        _p.spawn();
    }
    mp_update_seen_put(_rt, _state, _seq);
}

// needs_setup with a reason the player can act on (native updater, harness.c/install.sh: the loader file is write-protected); undefined = no own message
function mp_update_why_key(_u) {
    if (_u[$ "state"] == "needs_setup" && is_string(_u[$ "why"]) && _u.why == "loader_read_only") { return "update_loader_ro"; }
    return undefined;
}

// update_seen.json, read once per run
function mp_update_seen(_rt) {
    if (_rt[$ "upd_seen"] == undefined) {
        var _seen = try_read_json_file(mp_dir() + "/update_seen.json", undefined, false);
        _rt.upd_seen = is_struct(_seen) ? _seen : {};
    }
    return _rt.upd_seen;
}

function mp_update_seen_put(_rt, _state, _seq) {
    var _seen = mp_update_seen(_rt);
    _seen[$ _state] = _seq;
    try { save_text_file(mp_dir() + "/update_seen.json", json_stringify(_seen)); }
    catch (_e) { show_debug_message("[MT] could not save update_seen.json: " + string(_e)); }
}

// "Update ready" is due: a version not shown yet, each new visit of the title (_title_new), else 30 minutes after it was last
// shown in this run (none yet: not before the title showed it). All times in get_timer() microseconds. Pure.
function mp_update_remind_due(_seq, _seen_seq, _last_us, _now_us, _title_new) {
    if (_seen_seq != _seq || _title_new) { return true; }
    return _last_us != undefined && _now_us - _last_us >= MP_UPDATE_REMIND_US;
}

// AP-56: the one "Update ready" window (user 14.12.2026: a popup plus a corner line, "nobody gets it like this"). The version in its
// title, that both need it; on the title one click updates ("Update now"), in the world only OK: a session never ends without its
// save and goodbye. Pure but for mt_tr/mt_str.
function mp_update_ready_text(_ver, _title) {
    var _t = { title: mt_tr("update_ready_title", [is_string(_ver) ? _ver : ""]), body: mt_str("update_ready_body"), left: mt_str("update_ok"), right: undefined };
    if (_title) {
        _t.body += " " + mt_str("update_ready_title_hint");
        _t.left = mt_str("update_later");
        _t.right = mt_str("update_now");
    } else {
        _t.body += " " + mt_str("update_ready_world_hint");
    }
    return _t;
}

function mp_update_ready_popup(_u, _seq, _title) {
    var _rt = __mt_runtime();
    var _t = mp_update_ready_text(_u[$ "version"], _title);
    if (_title) {
        mp_popup_arm(mp_presence_popup(_t.title, _t.body, _t.left, undefined, undefined, _t.right, mp_update_now, []));
    } else {
        var _p = popup_creator(ANCHOR.wrap_for_local(_t.title), ANCHOR.wrap_for_local(_t.body));
        _p.create_button(ANCHOR.wrap_for_local(_t.left));
        _p.spawn();
    }
    _rt.upd_pop_at = get_timer();
    mp_update_seen_put(_rt, "staged", _seq);
}

// "Update now" on the title: the loader sees update_now at the game's end and has the game start again, updated (Linux: the
// same program once this one ended, the install runs before its main; Windows: the install helper, then Steam). No marker, no
// way back: say so instead of quitting.
function mp_update_now() {
    try { save_text_file(mp_dir() + "/update_now", "1"); }
    catch (_e) {
        show_debug_message("[MT] could not write update_now: " + string(_e));
        var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("update_fallback_title")), ANCHOR.wrap_for_local(mt_str("update_fallback_body")));
        _p.create_button(ANCHOR.wrap_for_local(mt_str("update_ok")));
        _p.spawn();
        return;
    }
    game_end();
}

// The indicator text for the partner's crafting scene by its skill (the game's skill_to_string, CraftingMenu.gml:959). Pure.
function mp_ind_craft_key(_skill) {
    if (_skill == "cooking")       { return "ind_craft_cooking"; }
    if (_skill == "blacksmithing") { return "ind_craft_smithing"; }
    if (_skill == "woodcrafting")  { return "ind_craft_woodworking"; }
    return "ind_craft";
}
