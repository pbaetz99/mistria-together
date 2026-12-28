// Pause in co-op. Since 12.12.2026 (user): a menu that holds the shared clock never stops the other player's figure (mp_pause_wanted is off, its code
// stays so a held flag is still given back). Since 27.12.2026 (user): the world around that figure stands still then (mp_still_tick below).
// What holds the clock for both: every menu of the host that pauses his game (Esc, chest, shop, dialogue: his clock stops, hers follows it,
// mp_read_state) and the joiner's Esc menu (`pz`, not under the host's rule pause = "host"). Her chest, shop or dialogue pauses only her own game.
// On the wire: `pz` = the Esc menu is open (the HUD dot says "pause", MpPresence.gml), `ps` = any menu pauses the sender's game.
// shortcut: a menu of our own still stops our local figure (the game ties the figure to PAUSE_STATUS, so it cannot be lifted without
// letting it walk in the book); revisit if players ask for a world that keeps running behind their menu.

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

// ---- the world stands still while a partner's menu holds the shared clock (user 27.12.2026) ---------------------------------------------
// Villagers, animals and pets of our room stop the way the game's own menu pause stops them (par_NPC.gml and par_animal.gml step, step_end): the
// state machine's step and end_step and the animation wait, the brains get no tick. Position, path and state stay as they are, so
// it is safe in the middle of a path or a door, and they go on from there. What follows the partner's game (mp_npc_follow_one,
// mp_animal_pose_frame) first plays its last steps, then stands (mp_still_legs). Monsters, shots, bugs and fish are not held: nobody gets
// defenceless monsters by a partner's menu.

#macro MP_STILL_TAIL_MS 600 // after the pause a follower stands on until it moves again, this long at most (lists every 100 ms, played up to 240 ms late)

// A menu pauses our own game: `ps` in our state. Not a scene, and not a lost window focus (lifted again in the same frame, mt_unfocus_tick).
function mp_pause_menu_any() {
    return has_flag(PAUSE_STATUS, PauseStatus.MENU) && !has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE);
}

// A menu pauses the partner's game, so what it runs (its pet, its monsters) stands. A build without `ps` only tells of its Esc menu.
function mp_pause_partner_menu(_p) {
    return is_struct(_p) && (_p[$ "ps"] == true || _p[$ "pz"] == true);
}

// The world here is held right now.
function mp_pause_still() {
    return global[$ "mp_still"] == true;
}

// Should it be? Only by a partner who is really there, on our day, and never in a scene, asleep or while a world copy comes in.
function mp_still_want(_p) {
    if (mt_role() == "off" || !instance_exists(obj_ari) || !is_struct(_p) || _p[$ "zz"] == true || mp_state_is_stale(_p)) { return false; }
    if (mp_asleep() || mp_local_only() || mp_npc_scene()) { return false; }
    if (mp_is_host()) { return mp_pause_partner_says(_p); }
    return _p[$ "whost"] == true && _p[$ "cal"] == CALENDAR.time && mp_pause_partner_menu(_p);
}

// Does something that follows the partner's game stand (sprite too)? _was: it did in the last frame, _moved: it moved in this one, _held: the
// pause that stops it is on. After the pause it waits for its first step, so it does not walk on the spot until the first new list is played.
function mp_still_legs(_was, _moved, _held) {
    return !_moved && (_held || (_was && current_time() - (global[$ "mp_ps_at"] ?? 0) < MP_STILL_TAIL_MS));
}

function mp_still_none() {}

function mp_still_fsm(_f) {
    if (_f[$ "__mp_animal_pose_original_step"] == undefined) { _f.step = mp_still_none; } // else its walk waits already (mp_animal_pose_lock)
    _f.end_step = mp_still_none; // a villager's end_step alone would go on with its last speed
    _f.__mt_still = true;
}

function mp_still_fsm_free(_f) {
    if (_f[$ "__mt_still"] != true) { return; }
    _f.__mt_still = false;
    if (_f[$ "__mp_animal_pose_original_step"] == undefined) { struct_remove(_f, "step"); } // the machine's own static ones again (StateMachine.gml)
    struct_remove(_f, "end_step");
}

// The sprite of _o stands on its frame, or runs again at the speed it had. While a menu of ours is open the game keeps the speed to give back in
// image_speed_backup (par_monster.gml, obj_player_animal.gml): then it goes there, or the sprite would stand for good.
function mp_still_sprite(_o, _on) {
    if (_on) {
        if (_o[$ "__mt_isp"] == undefined) { _o.__mt_isp = _o[$ "image_speed_backup"] ?? _o.image_speed; }
        _o.image_speed = 0;
        return;
    }
    if (_o[$ "__mt_isp"] == undefined) { return; }
    if (_o[$ "image_speed_backup"] != undefined) { _o.image_speed_backup = _o.__mt_isp; } else { _o.image_speed = _o.__mt_isp; }
    _o.__mt_isp = undefined;
}

// A kiss goes on: the player's own state runs both. A followed villager's animation is mp_npc_legs' (not in Dummy: nobody follows it there).
function mp_still_npc(_in, _on) {
    var _hold = _on && _in[$ "kissing"] != true;
    if (_hold) { mp_still_fsm(_in.fsm); } else { mp_still_fsm_free(_in.fsm); }
    var _st = global[$ "mp_npc"];
    var _own = _st == undefined || _st.fol[_in.npc_id] == undefined || _in.fsm.current_state_id() == NpcState.Dummy;
    if (_hold && _own) { _in.anim_speed = 0; _in.__mt_still = true; } // every frame: the game's step_end sets it again for a walking one
    else if (_in[$ "__mt_still"] == true) { _in.anim_speed = 1; _in.__mt_still = false; }
}

// An animal in our arms goes on with our figure. A followed one's sprite is mp_animal_pose_frame's.
function mp_still_animal(_in, _on) {
    var _f = _in[$ "fsm"];
    if (!is_struct(_f)) { return; }
    var _s = _f.current_state_id();
    if (!_on || _s == ((_in.object_index == obj_pet) ? PetState.Held : AnimalState.Held)) { mp_still_fsm_free(_f); mp_still_sprite(_in, false); return; }
    mp_still_fsm(_f);
    if (_s == ((_in.object_index == obj_pet) ? PetState.UsingToy : AnimalState.UsingToy)) { _f.current_state().toy.renderer.image_speed = 0; } // its step starts the toy again
    if (!mt_pf_held_tracked(_in)) { mp_still_sprite(_in, true); }
}

// Every frame before the villagers and animals (MpBoot.gml), also with the role off: then, and whenever the partner is gone, everything runs again.
function mp_still_tick() {
    var _p = global[$ "mp_partner"];
    if (mp_pause_partner_menu(_p)) { global.mp_ps_at = current_time(); }
    if (global[$ "mp_still_bad"] == true || !mp_still_want(_p)) {
        if (mp_pause_still()) { mp_still_release(); }
        return;
    }
    var _new = !mp_pause_still();
    global.mp_still = true;
    for (var _i = 0; _i < instance_number(par_NPC); _i++) { mp_still_npc(instance_find(par_NPC, _i), true); }
    for (var _i = 0; _i < instance_number(par_animal); _i++) { mp_still_animal(instance_find(par_animal, _i), true); }
    if (NPCS == undefined) { return; }
    // no brain tick, also in other rooms; each keeps its own count, or all would think in the same frame after the pause and from then on
    if (_new || global[$ "mp_still_ticks"] == undefined) { global.mp_still_ticks = []; for (var _i = 0; _i < NpcId.LEN; _i++) { array_push(global.mp_still_ticks, max(NPCS[_i].brain.ticks_until_run, 1)); } }
    for (var _i = 0; _i < NpcId.LEN; _i++) { NPCS[_i].brain.ticks_until_run = global.mp_still_ticks[_i]; }
}

// Everything runs again. One instance that throws does not keep the others.
function mp_still_release() {
    global.mp_still = false;
    for (var _i = 0; _i < instance_number(par_NPC); _i++) { try { mp_still_npc(instance_find(par_NPC, _i), false); } catch (_e) { mp_prog_err("still", _e); } }
    for (var _i = 0; _i < instance_number(par_animal); _i++) { try { mp_still_animal(instance_find(par_animal, _i), false); } catch (_e) { mp_prog_err("still", _e); } }
}

// The tick threw: let go, and hold nothing any more in this run of the game.
function mp_still_fail(_e) {
    global.mp_still_bad = true;
    mp_prog_err("still", _e);
    mp_still_release();
}

// A copy that stood behind a menu of our own while the partner's game went on (_r.mt_gl set): one frame of its way from (_ox, _oy) to where it is now
// (mp_npc_glide without the check of the way: animals, bugs, fish and monsters).
function mp_still_glide(_r, _ox, _oy, _x, _y) {
    if (_r[$ "mt_gl"] != true) { return [_x, _y]; }
    var _g = mp_npc_glide(_ox, _oy, _x, _y, true);
    if (_g[0] == _x && _g[1] == _y) { _r.mt_gl = false; }
    return _g;
}
