// Day end: both players sleep. Whoever reaches the end-of-day screen first waits there ("Next Day"
// locked) until the partner sleeps too or passes out at 2:00. Then each game starts its new day and the
// joiner takes over the host's world. Only if the partner is not connected does nobody wait.
global.mp_partner        = undefined;   // latest state of the other player (remote.json)
global.mp_sleep_locked   = false;       // we locked "Next Day" and have to unlock it
global.mp_sleep_label    = undefined;   // original button text while we show "Waiting for ..."
global.mp_host_cal       = undefined;   // latest host calendar/clock seen by the joiner
global.mp_host_clk       = undefined;
global.mp_clk_held       = false;       // her clock stands for the host's (mp_clk_hold, MpManager.gml)
global.mp_synced_cal     = undefined;   // host calendar of the last world we adopted
global.mp_day_save_pending = false;
global.mp_chest_save_last = undefined;  // current_time of her last autosave (mp_joiner_autosave)
global.mp_chest_save_due = false;      // she moved items in or out of a chest: her own save follows once the host has them
global.mp_resync_wait    = -1;          // ticks until a lost resync is requested again
global.mp_resync_inbound = 0;           // retry ticks in a row that saw a copy arriving (a .part a host left behind must not block asking forever)
global.mp_resync_joins   = 0;           // join asks mp_resync_retry_tick made before any copy came (capped at MT_JOIN_ASKS)
global.mp_resync_live    = false;       // the pending copy was asked for in the day (mp_ev_ask_copy): she keeps sending, her events are replayed onto it
global.mp_roommate_done = {};          // villager -> day of the last reconcile
global.mp_roommate_due = false;         // a status fact or a world copy arrived: check the roommate schedules once (an event, not a timer: is_roommate() is native reads for every villager)
#macro MP_RESYNC_RETRY_TICKS 1200  // frames, not ticks
#macro MT_INBOUND_TICKS_MAX 6      // retry ticks (20 s each) a copy may look arriving before she asks anyway
#macro MT_JOIN_ASKS 5              // join asks again before she stops: a host who skips her copy (other extension) is not asked every 20 s forever

function mp_joiner_active() {
    return mt_role() == "join" && mt_sync_world_enabled();
}

global.mp_eod_left_at = undefined; // current_time of the last frame she was in the night screen (mp_eod_stamp, every frame)
#macro MT_WAKE_GRACE_MS 3000 // heuristic: the wake chain is 30 frames, the wake animation (seconds) and the status line; end_of_day_status covers the rest

// True while rebuilding the world or rolling the day would collide with a menu,
// cutscene, room change or the end-of-day sequence.
// _mine_ok: a mine floor alone is no reason (nothing of the day or the world is touched).
function mp_world_is_busy(_mine_ok = false) {
    return global.mp_fade != undefined || mp_world_game_is_busy(false, _mine_ok); // our own fade and room swap (MpWorld.gml)
}

// Same without our own fade: the game itself is in the way (checked again when the screen is black).
function mp_world_game_is_busy(_paused_ok = false, _mine_ok = false) {
    if !instance_exists(obj_ari) { return true; }
    if game_paused() && !_paused_ok { return true; }
    if TAXI.is_traveling() { return true; }
    if MIST.is_running() { return true; }
    if ANCHOR.get_menu(Menu.Customization) != undefined { return true; } // character creator, no fade there
    // The wake chain (AriUtils.gml wake_up_sequence: Timer 30, then update_depth_items(obj_ari)) runs after the night screen ends; a copy's room
    // swap in between removed obj_ari under it (AriFsm.gml:4629, lab 16.12.2026): busy for MT_WAKE_GRACE_MS after the last frame of the night.
    if ARI.end_of_day_sequence != false || LEAVING_EOD { mp_eod_stamp(); return true; }
    if ARI.end_of_day_status != undefined { return true; } // the chain's last link clears it (AriUtils.gml:196)
    if global.mp_eod_left_at != undefined && current_time() - global.mp_eod_left_at < MT_WAKE_GRACE_MS { return true; }
    if ANCHOR.get_menu(Menu.Eod) != undefined { return true; }
    // Each player has their own mine; rolling the day or rebuilding the world down there crashes
    // the game (T2r.gml:54). It happens once she is back up or passes out (vanilla).
    if CURRENT_LOCATION_ID == LocationId.Dungeon && !_mine_ok { return true; }
    return false;
}

// The game takes her to the clinic, the night screen or her bed: health 0, or its own mark of death, passing out and sleep (obj_ari.gml:1391
// and 1436, Mist.gml:927). After the mark it only fades and starts its scene later (obj_ari.gml:1456-1461): no scene runs and no taxi
// travels yet, so nothing of ours may move her to another room or floor now (lab newfarm16, 25.12.2026: "dying" never ended).
function mp_ari_leaving() {
    return ARI.end_of_day_status != undefined || ARI.get_health() <= 0;
}

// Every frame (mp_sleep_gate_tick): the early returns above must not skip the stamp, or it ages while nobody asks.
function mp_eod_stamp() {
    if ARI.end_of_day_sequence != false || LEAVING_EOD { global.mp_eod_left_at = current_time(); }
}

function mp_asleep() {
    return ANCHOR.get_menu(Menu.Eod) != undefined;
}

// A partner is here: the state mp_presence_poll keeps up from mp_status.json (role and heartbeat checked, debounced).
// No file read of its own: callers run every few frames, and a relay that stopped writing leaves a file that still says "peer".
function mp_partner_connected() {
    return mp_presence_state().cur == 1;
}

// The new day may start once the partner sleeps the same night too, is already in the new day, or is not
// connected. A partner still asleep in an earlier night does not count, or a player who woke first could
// sleep through several days while the other one sits on the end-of-day screen.
function mp_partner_lets_day_end() {
    if mt_role() == "off" || !mp_partner_connected() { return true; }
    var _p = global.mp_partner;
    if _p == undefined { return true; }
    if _p[$ "cal"] == undefined { return _p[$ "zz"] == true; }
    if !(_p.cal > CALENDAR.time || (_p[$ "zz"] == true && _p.cal == CALENDAR.time)) { return false; }
    if mp_joiner_active() && mp_eod_waiting_for_receipt(ANCHOR.get_menu(Menu.Eod), _p, CALENDAR.time, current_time()) { return false; }
    return mt_fhn_day_ok(); // the host also waits for her figure "before the night", at most 5 s (MpFarmhandNet.gml)
}

// Lock "Next Day" on the end-of-day screen until the partner sleeps too.
function mp_sleep_gate_tick() {
    mp_eod_stamp();
    var _eod = ANCHOR.get_menu(Menu.Eod);
    if _eod == undefined {
        global.mp_sleep_locked = false; global.mp_sleep_label = undefined;
        mp_wake_hold_tick();
        return;
    }
    mp_eod_hold_tick(_eod);
    var _btn = _eod[$ "next_day_button"];
    if _btn == undefined { return; }
    if mp_partner_lets_day_end() {
        if global.mp_sleep_locked {
            _btn.unlock();
            if global.mp_sleep_label != undefined { _btn.text_label.set_text(global.mp_sleep_label); }
            global.mp_sleep_locked = false;
        }
        return;
    }
    if global.mp_sleep_locked || !_btn.unlocked { return; }  // locked by the game itself = already tapped
    _btn.lock();
    global.mp_sleep_locked = true;
    global.mp_sleep_label  = _btn.text_label.text;
    _btn.text_label.set_text(mt_tr("eod_waiting", [mt_partner_name()]));
}

// Wake together: each game's end-of-day chain ends in EodMenu.end_sequence (new_day, save, wake up), but the chains differ in
// length (the host plays the renown sequence for what he sold, a rename popup takes as long as it takes). Whoever is early waits
// on the black screen until the partner reached the same step ("ew" in the state). After that both stay behind a black
// "Waiting for ..." screen until the morning is ready on both sides ("wr" in the state): the host's new day, and for the joiner
// the host's world copy of that day (before 5.5.12 she woke into her own copy and swapped worlds a few seconds later, while
// the host already played). No time limit while the partner is connected; a lost connection ends the wait at once.
global.mp_wake = undefined;   // { c: the black overlay, at: start (ms), ran: end_sequence ran }

function mp_eod_must_wait(_peer, _day) {
    return is_struct(_peer) && _peer[$ "zz"] == true && _peer[$ "cal"] == _day && _peer[$ "ew"] != true;
}

// The hold after the night ends when both are ready for the same day, or at once without a partner. A partner whose day is over already (a
// wedding with a villager plays at wake-up and ends the day, Mist.gml:926) lies in the night screen of this very day and is never "ready" for
// it, and that night waits for us: no wait for her, the day is ours until we sleep too.
function mp_wake_hold_done(_own_ready, _peer, _day, _connected) {
    if !_connected { return true; }
    return _own_ready && is_struct(_peer) && (_peer[$ "wr"] == _day || mp_eod_must_wait(_peer, _day));
}

// The joiner's morning is ready once the host's copy of this day is applied (mp_joiner_day_tick asks for it, mp_world_apply clears
// mp_day_save_pending, the fade has ended).
function mp_wake_ready_joiner(_synced, _day, _save_pending, _apply_pending) {
    return _synced == _day && !_save_pending && !_apply_pending;
}

// "wr" in our state: the day whose morning we are ready to play (MpManager.gml mp_out_fill).
function mp_wake_ready() {
    if mp_asleep() || LEAVING_EOD || ARI.end_of_day_sequence != false { return false; }
    if mp_is_host() || !mp_joiner_active() { return true; } // without "Sync world" no copy comes
    if global.mp_synced_cal != CALENDAR.time { return false; } // cheap first: the file check below runs at every state write
    return mp_wake_ready_joiner(global.mp_synced_cal, CALENDAR.time, global.mp_day_save_pending, mp_world_apply_pending());
}

// We reached the last step of the chain (kept in the state as "ew", MpManager.gml). Not while the partner is still up in this day: her morning
// screen ends on a partner who sleeps and is not there yet (mp_wake_hold_done).
function mp_eod_reached() {
    var _m = ANCHOR.get_menu(Menu.Eod);
    return _m != undefined && _m[$ "mp_end_at"] != undefined && (_m[$ "mp_end_ran"] == true || mp_partner_lets_day_end());
}

// The last step waits for the partner's, and for her to go to bed at all: "Next Day" is locked by a tick (mp_sleep_gate_tick), a key in the frames
// before it goes through (after our own wedding the screen opens at once; lab b12-night n: she was in the next day alone).
function mp_eod_held() {
    return mt_role() != "off" && mp_partner_connected() && (mp_eod_must_wait(global.mp_partner, CALENDAR.time) || !mp_partner_lets_day_end());
}

// What she put into the bin after his own sale (his day ended first, she played on) is sold before his new day, not a night later (lab b12-night m).
// shortcut: gold and renown only, neither night screen lists it; the receipt was drawn when his opened.
function mp_eod_run_end(_eod) {
    try {
        var _late = shipping_bins().any(function(_b) { return !_b.inventory.is_empty(); });
        if mp_is_host() && _late {
            show_debug_message("[MT] night: late goods in the shipping bin sold for " + string(sell_shipping_bin_items().gold_earned));
        }
    } catch (_e) { mp_prog_err("late_sale", _e); }
    _eod.mp_end_ran = true; // the new day starts while this screen still closes: "ew" stays
    _eod.mp_end_orig();
}

// Black screen with "Waiting for ...", above the game's own fader (the load text and the wake-up run beneath it).
function mp_wake_hold_start() {
    mp_wake_hold_free(); // a hold left from the last night (she went to bed again behind it) must not block this one
    var _c = undefined;
    try {
        _c = ANCHOR.canvas(ANCHOR.screen_canvas).set_layer(AnchorLayer.AboveFader).set_align(Align.Center, Align.Middle).set_size_to_screen();
        ANCHOR.nine_slice(_c).set_sprite(spr_pixel).set_size_to_screen().set_color(c_black);
        ANCHOR.text(_c, _c.z - 2).set_text(mt_tr("eod_waiting", [mt_partner_name()])).set_align(Align.Center, Align.Middle).set_lut(COMMON_LUT);
    } catch (_e) {
        show_debug_message("[MT] morning: overlay failed: " + string(_e)); // the wait still holds the end sequence, only unseen
    }
    global.mp_wake = { c: _c, at: current_time(), ran: false };
}

// The player stands still behind the black screen, as in the bed wait (mp_bed_wait_start): only a free player is held,
// never one a remark or scene owns, and only the hold that locked her lets her go.
function mp_wake_lock_due(_show, _st, _default) {
    return !_show && _st == _default;
}

function mp_wake_unlock_due(_locked, _st, _dummy) {
    return _locked && _st == _dummy;
}

// The state she is in or about to be in: change_state only notes it, it holds from her next step on, later still while the game is paused
// (StateMachine.gml next_state). Who gives her back must see a lock that has not landed yet, or it lands afterwards and nobody opens it (lab
// b12-night w5: the first copy's room swap made a new figure, the hold locked it and ended in the same pass; she could not move all day).
function mp_ari_state() {
    var _n = obj_ari.fsm.next_state;
    return (_n == undefined) ? obj_ari.fsm.current_state_id() : _n.state_id;
}

function mp_wake_hold_free() {
    var _w = global.mp_wake;
    if _w == undefined { return; }
    global.mp_wake = undefined;
    try { GLYPH_GUIDE.canvas.enable(); } catch (_ge) {}
    if instance_exists(obj_ari) && mp_wake_unlock_due(_w[$ "lk"] == true, mp_ari_state(), PlayerState.Dummy) {
        obj_ari.fsm.change_state(PlayerState.Default);
    }
    if _w.c == undefined { return; }
    try { ANCHOR.free_node(_w.c); } catch (_e) { show_debug_message("[MT] morning: overlay free failed: " + string(_e)); }
}

// Replaces end_sequence of the end-of-day menu (self = the menu).
function mp_eod_end_hook() {
    self.mp_end_at = current_time();
    if mt_role() == "off" || !mp_partner_connected() {
        mp_eod_run_end(self);
        return;
    }
    mp_wake_hold_start();
    if !mp_eod_held() {
        global.mp_wake.ran = true;
        mp_eod_run_end(self);
        return;
    }
    show_debug_message("[MT] night: at the end of the sequence, waiting for the partner");
}

// Every frame on the end-of-day screen: install the hook once, run the end sequence once the partner is there too.
function mp_eod_hold_tick(_eod) {
    if _eod[$ "mp_end_orig"] == undefined {
        mp_wake_hold_free(); // our own wedding ended the day behind the last night's hold: its black screen must not lie over this one
        _eod.mp_end_orig = _eod.end_sequence;
        _eod.end_sequence = method(_eod, mp_eod_end_hook);
    }
    var _w = global.mp_wake;
    if _w == undefined || _w.ran { return; }
    if mp_eod_held() { return; }
    show_debug_message("[MT] night: both at the end of the sequence after " + string(current_time() - _eod.mp_end_at) + " ms");
    _w.ran = true;
    mp_eod_run_end(_eod);
}

// After the end-of-day menu closed: keep the black screen until both mornings are ready.
function mp_wake_hold_tick() {
    var _w = global.mp_wake;
    if _w == undefined { return; }
    // Menu closed without its end (left the game), alone now, or no partner state we play with (another extension: no copy comes).
    var _free = !_w.ran || mt_role() == "off" || !mp_partner_connected() || global.mp_partner == undefined;
    if !_free {
        if LEAVING_EOD || ARI.end_of_day_sequence != false { return; } // the game's own way back to bed
        // The game wants us (the remark after fainting, a scene, the Esc menu): show it, never answer it blind; the black screen
        // comes back after it until both are ready (her copy waits for it anyway, mp_world_game_is_busy).
        var _show = game_paused() || MIST.is_running();
        if _w.c != undefined { if _show { _w.c.disable(); } else { _w.c.enable(); } }
        try { if _show { GLYPH_GUIDE.canvas.enable(); } else { GLYPH_GUIDE.canvas.disable(); } } catch (_ge) {} // "E Sleep" sat on the black screen
        if instance_exists(obj_ari) && mp_wake_lock_due(_show, mp_ari_state(), PlayerState.Default) {
            obj_ari.set_animation(AnimationName.Idle);
            obj_ari.fsm.change_state(PlayerState.Dummy);
            _w.lk = true;
        }
        _free = !instance_exists(obj_ari) || mp_wake_hold_done(mp_wake_ready(), global.mp_partner, CALENDAR.time, true);
    }
    if !_free { return; }
    show_debug_message("[MT] morning: hold ended after " + string(current_time() - _w.at) + " ms (partner wr "
        + string(global.mp_partner == undefined ? undefined : global.mp_partner[$ "wr"]) + ", day " + string(CALENDAR.time) + ")");
    mp_wake_hold_free();
}

// Asleep, or the joiner between her own night and the host's world: what changes now is the game's own
// end-of-day/new-day work on a local copy (growth, weeds, animals). The host does it himself and his
// snapshot replaces hers, so none of it may be sent. A copy asked for in the day is no such wait: her play goes on to the host
// and onto the copy (mp_world_replay_own), else her drops and chops vanish under it (AP-45).
function mp_local_only() {
    if mp_asleep() { return true; }
    if mp_is_host() { return false; }
    return (global.mp_resync_wait > 0 && !global.mp_resync_live)
        || (global.mp_synced_cal != undefined && CALENDAR.time != global.mp_synced_cal)
        || (global.mp_host_cal != undefined && CALENDAR.time > global.mp_host_cal);
}

function mp_day_remember_host(_s) {
    if _s[$ "cal"] == undefined || _s[$ "clk"] == undefined { return; }
    global.mp_host_cal = _s.cal;
    global.mp_host_clk = _s.clk;
}

function mp_day_forget() {
    mp_eod_reset();
    global.mp_host_cal    = undefined;
    global.mp_host_clk    = undefined;
    global.mp_synced_cal  = undefined;
    global.mp_resync_wait = -1;
    global.mp_resync_joins = 0;
    global.mp_resync_inbound = 0;
    global.mp_resync_live = false;
    global.mp_day_save_pending = false;
}

// Called when a world snapshot was adopted.
function mp_day_on_world_applied() {
    global.mp_copy_in = true; // a guest save is played only with this (MpTitle.gml mt_guest_off_tick)
    global.mp_synced_cal  = CALENDAR.time;
    global.mp_resync_wait = -1;
    global.mp_resync_live = false;
    global.mt_sortbox_stale = {};
    global.mt_sortbox_dgk = []; // the copy holds the host's chests: the sort chests with a lost answer open again (MpChests.gml)
    try { mt_cl_end("copy applied"); } catch (_ce) { mp_prog_err("claims", _ce); } // MpClaims.gml
}

// Where a save the mod writes starts: here only in a house, like the journal (Interact.gml:641-656), else at the bed like the
// end of day (EodMenu.gml:950). Continue enters the save's room before the game exists (Setup.gml:349-366): outside the house a
// room object reads CALENDAR there and the game crashes (obj_wishing_well.gml:65 on eastern_road).
function mp_save_position() {
    if is_home_location(CURRENT_LOCATION_ID) { return new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x, obj_ari.y), CURRENT_DYN_INDEX); }
    return player_wake_position();
}

// Joiner autosave: her own character progress goes to her slot.
function mp_joiner_autosave() {
    try {
        ARI.save_position = mp_save_position();
        save_game(exact_save_path(Game.unique_identifier, false));
        global.mp_chest_save_last = current_time();
        if !mp_chest_slot_queued() { global.mp_chest_save_due = false; } // her bag is in her file: a chest save that waited has nothing left to do
    } catch (_e) {
        show_debug_message("[MT] joiner autosave failed: " + string(_e));
    }
}

// A chest is shared, her bag is in her own save. Items she took out (or put in) must reach her save as soon as the host holds
// the slot change, or quitting without saving gives the host's chest and her old bag two different histories (items lost, or
// doubled). Waits for the chest menu to close and for the host's ack of every cslot (the list is cut by acks, mp_ev_trim).
function mp_chest_save_tick(_now = false) {
    if !global.mp_chest_save_due { return; }
    if !mp_joiner_active() || global.mp_partner == undefined { return; }
    // save_game writes every place: 0.6 s on a real farm (diag reports 15.12.2026, t_world with no copy in play). Her bag is at the host as
    // well (mt_fhn_kick sends it with every chest edit, MpFarmhandNet.gml) and a rejoin takes it from there, so this save only has to
    // reach her own file before an orderly end (_now: mp_presence_say_bye; the day save and mt_guest_leave save too). It runs with the
    // journal open (the world stands still; save_game reads no menu or pause state) or a dark screen after a room change, never in plain
    // view while the host holds her bag (KERN-19 run 14: 9 of 14 such saves froze 336-394 ms in view; save_game has no partial save).
    // Without a figure at the host (farmhand2 off, no key, stale epoch: "none") her file is the only copy: no waiting. While the host builds her
    // bag ("building") the first edit saves at once and follow-ups wait MP_CHEST_SAVE_UNCOVERED_MS (17.12.2026: 8 of 8 long frames were this save).
    var _hide = _now || mp_chest_save_hidden();
    var _cv = mt_fhn_cover_state();
    var _ago = (global.mp_chest_save_last == undefined) ? infinity : current_time() - global.mp_chest_save_last;
    if !_hide && _cv == "held" { return; }
    if !_hide && _cv == "building" && _ago < MP_CHEST_SAVE_UNCOVERED_MS { return; }
    if global.mp_fade != undefined || mp_world_game_is_busy(_hide) { return; }
    if mp_chest_slot_queued() { return; }
    global.mp_chest_save_due = false;
    var _t = get_timer();
    // save_game empties this room's ground list (SaveGame.gml:45), as in the day-start save (MpWorld.gml)
    var _items = ListFromArray(GRID.lost_items.to_array());
    var _why = _now ? "leave" : (_hide ? ("hidden, fade " + string(SCREEN_FADER == undefined ? 0 : SCREEN_FADER.fade_alpha) + ", pause " + string(PAUSE_STATUS)) : "in view");
    mp_joiner_autosave();
    GRID.lost_items = _items;
    mp_job_done("chest_save", _t);
    show_debug_message("[MT] chest save " + string(round((get_timer() - _t) / 1000)) + " ms (" + _why + ", scene " + (MIST.is_running() ? mp_scene_id() : "none") + ")"); // once per chest edit: when it ran, and its cost
}

// A slot edit of hers the host has not acked yet: her bag and his chest would both hold the item, so no save of hers now.
function mp_chest_slot_queued() {
    var _q = global.mp_ev_queue;
    for (var _i = 0; _i < array_length(_q); _i++) {
        if _q[_i][$ "k"] == "cslot" { return true; }
    }
    return false;
}

// What the host holds of her bag (MpFarmhandNet.gml mt_fhn_lost sets _j.held): "none" = no figure can exist there (farmhand2 off, no transport,
// stale epoch): her file is the only copy. "building" = the host has no complete bag of hers, or took fewer parts than she handed out
// (new figure still on its way, refused, lost). "held" = it holds a complete bag: it knew her at the join, or counted every part since.
// Parts of the kick after this chest edit may still be in flight in "held": the host's bag is then one step old, which the chest save
// accepts (it runs only hidden or at an orderly end, both later than their trip); a gap that stays after the ack time is "building" again.
function mt_fhn_cover_state() {
    var _j = mt_fhn_join();
    if (!mt_fhn_join_ready()) { return "none"; }
    return _j.held ? "held" : "building";
}

#macro MP_CHEST_SAVE_DARK 0.5 // fade alpha from which the screen counts as dark (ScreenFaderMenu.gml fade_alpha, 1 = black)
#macro MP_CHEST_SAVE_UNCOVERED_MS 60000 // while the host builds her bag: the first edit saves at once, follow-ups at most this often

// Only the journal is open (nothing else pauses, no chest, shop or popup): a freeze of the save is not seen in a paused world.
// Or the screen is mostly black: the fade-in after a room change (Taxi.gml arrive: 30 frames, travel already over) sits right after the
// room load's own hitch. The fade-out before the swap is still travel (mp_world_game_is_busy). KERN-19 run 11: all 12 ran in plain view.
function mp_chest_save_hidden() {
    // only an unpaused world: a cutscene or menu fade to black must never save (scenes never save)
    if PAUSE_STATUS == PauseStatus.EMPTY && SCREEN_FADER != undefined && SCREEN_FADER.fade_alpha >= MP_CHEST_SAVE_DARK { return true; }
    return PAUSE_STATUS == PauseStatus.MENU && ANCHOR.get_menu(Menu.Journal) != undefined
        && ANCHOR.get_menu(Menu.Storage) == undefined && ANCHOR.get_menu(Menu.Store) == undefined && ANCHOR.get_menu(Menu.Popup) == undefined;
}

// A villager who is the joiner's spouse or roommate but still walks a normal schedule (the host's status fact came after her own
// day roll: npcs_on_new_day, NpcDatabase.gml:321, chose by the status of that moment). Her instance then stands on the roommate spot
// while the schedule sends her to town, and the path search throws (Pathfinding.gml:135). Start her on the roommate schedule as the
// next new day would. With romance per player (MpRomance.gml) the other player's spouse lives in the farmhouse too: the game
// knows only the own one (is_roommate), so hers runs this every day on both machines (the host's world, and hers).
function mp_roommate_reconcile() {
    var _theirs = mp_rom_spouses();
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _n = NPCS[_i];
        var _own = _n.is_roommate();
        if !_own && _theirs[$ npc_id_to_string(_i)] != true { continue; }
        var _cur = T2R.schedule_name(_i);
        if is_string(_cur) && string_pos("roommate_schedule", _cur) > 0 { continue; }
        var _day = CALENDAR.time div days(1);
        if global.mp_roommate_done[$ string(_i)] == _day { continue; } // once a day: a schedule that is meant to differ is not forced again
        global.mp_roommate_done[$ string(_i)] = _day;
        var _nm = "Schedules/roommate_schedule";
        if CALENDAR.day_type() == Day.Friday { _nm = "Schedules/roommate_schedule_friday"; }
        else if todays_festival() != undefined { _nm = "Schedules/roommate_schedule_festival"; }
        var _obj = npc_id_to_gm_obj_id(_i);
        if instance_exists(_obj) { mp_npc_drop(_obj); }
        if global[$ "mp_npc"] != undefined { mp_npc_forget(global.mp_npc, _i); } // as mp_npc_do_place: drop, forget the following, place
        interrupt_npc(_n);
        var _sel = T2R.schedule_start(_i, _nm);
        _n.location_position = trellis_point_location_position(_sel.point);
        for (var _k = 0; _k < array_length(_sel.actions); _k++) { process_t2_action(_sel.actions[_k], _i); }
        if _own { roommate_to_sleep(_n); }
        else { // roommate_to_sleep knows only the own spouse and Dozy/Henrietta (NpcUtils.gml:206): her house (AP-34), else a free spot in the shared farmhouse
            var _hp = mt_h2_spouse_pos();
            if _hp != undefined { _n.location_position = _hp; }
            else {
                var _wl = mt_h2_other_home(player_wake_position().location_id, LocationId.PlayerHome);
                _n.location_position = new LocationPosition(_wl, player_home_random_position(_wl));
            }
        }
        if _n.is_spouse() || !_own { _n.brain_dead = false; }
        show_debug_message("[MT] villager " + string(_i) + " is a roommate: started " + _nm + " (was " + string(_cur) + ")");
    }
}

// The sleep scene walks our spouse to the bed and waits for the end of that walk (sleep.mist, std.mist walk). A square belongs to the
// villager who stepped on it last (Pathfinding.gml:190). A walker whose own square is another one's is "blocked by a villager" on every
// step; the game skips that square because it is her own, finds the same path again and stands, without a log line, for good
// (par_NPC.gml:410-481). With both couples in the farmhouse the two spouses share the roommate spots: whoever's spouse came to the spot
// first never saw the end of the scene (lab fest16, 25.12.2026, 2 of 2). So while it runs our spouse holds her own square and no other
// villager in the room holds one: she walks through them, as the game lets a blocked villager do in the end. Every frame (MpIntro.gml
// mp_scene_due_tick): the host's pose may put one on her square while the scene runs. The room start of the morning clears all squares.
function mp_sleep_walk_free() {
    if mp_scene_id() != "sleep" { return; }
    with par_NPC {
        if self.me.is_spouse() { self.pathfinding_agent.reserve_new_square(self); }
        else { self.pathfinding_agent.clear_all_reservations(); }
    }
}

// A copy she asked for that has not come is asked for again (every sync tick of mp_joiner_day_tick).
function mp_resync_retry_tick() {
    if global.mp_resync_wait <= 0 { return; }
    global.mp_resync_wait -= mt_sync_interval();
    if global.mp_resync_wait > 0 { return; }
    // A copy that is on its way or waits to be applied, or a scene that holds the apply back, is no lost request:
    // asking again makes the host serialize the whole world again (1.75 MB) for nothing.
    var _again = true;
    // No copy since her join (mp_synced_cal is set by the first): still her join's ask, never put off to the next day change
    // (real PCs 17.12.2026: in her guest save the lost first copy was never asked for again)
    var _join = global.mp_synced_cal == undefined;
    var _in = mp_world_inbound();
    global.mp_resync_inbound = _in ? global.mp_resync_inbound + 1 : 0;
    if _in && global.mp_resync_inbound > MT_INBOUND_TICKS_MAX { _in = false; global.mp_resync_inbound = 0; }
    if !_in && mp_scene_id() == "" && !mp_scene_holding() {
        if _join && global.mp_resync_joins >= MT_JOIN_ASKS {
            show_debug_message("[MT] no world copy after " + string(MT_JOIN_ASKS) + " asks; not asked again in this join");
            _again = false;
        } else {
            _again = mp_request_world_resync(false, "the copy did not come", _join);
            if _join && _again { global.mp_resync_joins++; }
        }
    }
    global.mp_resync_wait = _again ? MP_RESYNC_RETRY_TICKS : -1;
}

// The shared shipping bin is the host's to sell (EodMenu.gml:96), also while the link is down: his bin holds what she had put in before, and what came after
// reaches him with her slot events, as a difference (mp_chest_slot_race). If both slept alone, both sold what both had seen (lab 14, 23.12.2026: gold and renown
// twice). So in the host's world her night screen finds no bin; the goods stay in it until his copy comes, nothing goes unpaid. Called as the screen opens
// (MpMenu.gml): its sale runs 240 frames later (EodMenu.gml:63), at once on a black screen (after a dream; lab b12cases a). In her own farm she sells as in solo.
global.mp_bin_held = []; // the interaction_chest prototypes that are no shipping bin for the length of her sale
function mp_bin_leave_to_host() {
    if !mp_joiner_active() || !global.mp_world_adopted { return; }
    var _bins = shipping_bins();
    for (var _i = 0; _i < _bins.count(); _i++) {
        var _c = _bins.get(_i).prototype.interaction_chest;
        _c.shipping_bin = false;
        array_push(global.mp_bin_held, _c);
    }
}

// Every tick, and on the title: her sale is over (the night screen has its list) or the screen is gone.
function mp_bin_hold_end() {
    if array_length(global.mp_bin_held) == 0 { return; }
    var _eod = ANCHOR.get_menu(Menu.Eod);
    if _eod != undefined && _eod[$ "items_sold"] == undefined { return; }
    for (var _i = 0; _i < array_length(global.mp_bin_held); _i++) { global.mp_bin_held[_i].shipping_bin = true; }
    global.mp_bin_held = [];
}

function mp_joiner_day_tick() {
    mp_bin_hold_end();
    if !mp_joiner_active() { return; }
    if global.mp_roommate_due && !mp_world_is_busy() {
        global.mp_roommate_due = false;
        mp_roommate_reconcile();
    }

    mp_resync_retry_tick();

    // A rejoin with her save of the host's world (B14): the days the host slept since are missed days too.
    var _synced = global.mp_synced_cal ?? (global.mp_world_adopted ? CALENDAR.time : undefined);
    if global.mp_host_cal == undefined || _synced == undefined { return; }
    if global.mp_host_cal == _synced { return; }
    // We are ahead of the host: our own pass-out (his day is not older than the world we took) means wait for him; his day older
    // than our last copy means he loaded an earlier save in this session, his world is the truth, so we go back with him.
    var _rewound = global.mp_synced_cal != undefined && global.mp_host_cal < global.mp_synced_cal;
    if global.mp_host_cal < CALENDAR.time && !_rewound { return; }
    if mp_world_is_busy() { return; }
    // His day ended while she was only waking up into it (his wedding): his clock stands at 2:00 and would make her faint at once.
    var _own_clk = global.mp_host_cal == CALENDAR.time && mp_eod_must_wait(global.mp_partner, CALENDAR.time);

    // Host is a day (or, after she slept several nights alone, several days) ahead: roll our own character's day
    // (mail, stamina, perks) once per missed day, then take the host's world and clock. Capped at a week so a
    // joiner who was away long does not roll hundreds of days behind a loading screen.
    if global.mp_host_cal > CALENDAR.time {
        try {
            mp_animal_hold_clear();
            with par_animal { instance_destroy(); }
            ARI.end_of_day_sequence = true;
            var _n = clamp((global.mp_host_cal - CALENDAR.time) div days(1), 1, 7); // CALENDAR.time counts seconds (Calendar.gml:36)
            repeat (_n) {
                festival_end_day();            // EndDay.gml:8, completes her festival quest
                SATURDAY_MARKET.on_end_day();  // EndDay.gml:7
                // the villagers' day ends first as at bedtime (EodMenu.gml:73-77); new_day skips it while end_of_day_sequence
                // is set (NewDay.gml:32), and T2R then logs "schedule ended prematurely" for every villager
                if CLOCK.time < hours(26) { var _t = CLOCK.time; CLOCK.time = hours(26); npcs_time_jump(hours(26), _t, true); }
                new_day();
            }
            npcs_on_room_start(); // the time jump took the villagers out of this room (the console's new_day does the same)
            show_debug_message("[MT] rolled " + string(_n) + " missed day(s) before the host's world");
        } catch (_e) {
            show_debug_message("[MT] local new_day failed: " + string(_e));
        }
        ARI.end_of_day_sequence = false;
    }
    CALENDAR.time = global.mp_host_cal;
    if !_own_clk { CLOCK.time = global.mp_host_clk; }
    mp_client_reset_watered();
    if !_rewound { mp_joiner_autosave(); } // her rolled day is safe even if the host's snapshot never comes (a rewind rolled none)

    global.mp_synced_cal  = global.mp_host_cal;
    global.mp_resync_wait = MP_RESYNC_RETRY_TICKS;
    global.mp_resync_live = false; // her rolled day is local until the host's world is in
    global.mp_day_save_pending = true;
    // A copy that came while she slept is from before this day and would be skipped behind a fade of its own (AP-46: the copy is
    // read only once the screen is black); the one asked for here replaces it.
    var _old = mp_dir() + "/mp_apply_world";
    if file_exists(_old) { file_delete(_old); }
    mp_request_world_resync();
}

// Two players in one bed: host on the left, joiner on the right, as far apart as the game puts a spouse (Furniture.gml:1928-1932:
// 10 px in a double bed, 6 in a single one). The game shifts sleepers only for a spouse; without this both lie on the same spot.
function mp_bed_side_tick() {
    if !instance_exists(obj_ari) { return; }
    var _ba = obj_ari.par.base_animation();
    if _ba != AnimationName.SleepLoop && _ba != AnimationName.SleepEnd { return; }
    if ARI.has_spouse() { return; }
    var _b = ARI.last_bed_used;
    if _b == undefined || _b.location_id != CURRENT_LOCATION_ID { return; }
    var _n = GRID.node_parent[_b.ni];
    if _n == undefined || _n.prototype[$ "bed_kind"] == undefined { return; }
    var _c = _n.top_left_x * 8 + bed_sleep_offset(_n.object_id).x;
    var _off = (_n.prototype.bed_kind == BedKind.Double) ? 10 : 6;
    if abs(obj_ari.x - _c) < 1 { obj_ari.x = _c + (mp_is_host() ? -_off : _off); }
}

// Abort sleep: in multiplayer the bed first only lays you down. The real sleep (end of day) starts once the
// partner lies down too, sleeps or is gone, or at 1:50 so waiting never ends in fainting. E or moving gets you up.
#macro MP_BED_GRACE_FRAMES 30
global.mp_bed_wait     = undefined;   // { node, f, seen } while lying in bed and waiting
global.mp_sleep_go     = false;       // lets one bed interaction through to the game's own sleep popup
global.mp_partner_zw   = false;       // partner was in bed or asleep last frame (for the toast)

function mp_partner_lets_bed_go() {
    if !mp_partner_connected() { return true; }
    var _p = global.mp_partner;
    return _p == undefined || _p[$ "zw"] == true || _p[$ "zz"] == true
        || (_p[$ "cal"] != undefined && _p.cal > CALENDAR.time);
}

// object.interact override: beds while the partner is up, and a chest the partner has open (mp_chest_lock_refuse).
function mp_bed_interact(_node) {
    mp_hook_dirty("subs"); // every grid interaction passes here: taking a thing off a table is one (MpHooks.gml)
    if mp_chest_lock_refuse(_node) { return true; } // the partner has this chest open (MpChests.gml)
    mp_harvest_by_hand(_node); // MpItems.gml
    var _proto = _node[$ "prototype"];
    if _proto == undefined || _proto[$ "bed_kind"] == undefined { return undefined; }
    if global.mp_sleep_go || mt_role() == "off" || !is_home_location(CURRENT_LOCATION_ID) { return undefined; }
    if mp_bed_love_offer() { // the partner lies in bed: sleep, or ask her to cuddle up (B-31)
        var _pl = popup_creator("misc_local/bed", "misc_local/go_to_sleep"); // as the game's: Cancel on Back, then Sleep
        _pl.create_button("misc_local/cancel");
        _pl.create_button("misc_local/sleep", mp_bed_love_choose, [_node]);
        _pl.spawn();
        return true;
    }
    if mp_partner_lets_bed_go() { return undefined; }
    var _p = popup_creator("misc_local/bed", "misc_local/mp_bed_wait");
    _p.create_button("misc_local/cancel");
    _p.create_button("misc_local/sleep", mp_bed_wait_start, [_node]);
    _p.spawn();
    return true;
}

function mp_bed_wait_start(_node) {
    ARI.last_bed_used = { location_id: CURRENT_LOCATION_ID, ni: GRID.node_index_for_cell(_node.top_left_x, _node.top_left_y) };
    var _wp = player_wake_position();
    obj_ari.x = _wp.pos.x;
    obj_ari.y = _wp.pos.y;
    obj_ari.fsm.change_state(PlayerState.Dummy);  // lying like after waking (AriUtils.gml:113-117)
    obj_ari.cardinal = Cardinal.South;
    obj_ari.par.set_cardinal(Cardinal.South);
    obj_ari.set_animation(AnimationName.SleepLoop);
    update_depth_items(obj_ari);
    global.mp_bed_wait = { node: _node, f: 0, seen: false };
    create_notification("misc_local/mp_bed_waiting", 240);
}

function mp_bed_wait_end() {
    global.mp_bed_wait = undefined;
    mp_bed_love_clear(); // got up or fell asleep: an open question goes nowhere
    if !instance_exists(obj_ari) || mp_ari_state() != PlayerState.Dummy { return; }  // a scene may own the player now
    // Back to the wake spot beside the bed: mp_bed_side_tick moved her onto the mattress, and standing up there leaves her wedged in it.
    var _wp = player_wake_position();
    if _wp.location_id == CURRENT_LOCATION_ID { // no bed node: the fallback spot may lie in another room
        obj_ari.x = _wp.pos.x;
        obj_ari.y = _wp.pos.y;
    }
    obj_ari.set_animation(AnimationName.Idle);
    obj_ari.fsm.change_state(PlayerState.Default);
}

// Every frame: get up, or go to sleep for real once the partner is in bed too.
#macro MP_BED_REST_FRAMES 120 // every 2 s in bed: +2 % of max energy and health, full in under 2 minutes (user 12.12.2026, like Stardew)

// One rest step: 2 % of the maximum, at least 1, never above the maximum. Pure.
function mp_bed_rest_step(_cur, _max) {
    return min(_max, _cur + max(1, round(_max * 0.02)));
}

// Lying in bed waiting for the partner slowly refills energy and health. Written directly, not via set_stamina/set_health,
// so no heal flash and sound every two seconds under the blanket (Ari.gml:178, :206); the vitals bar is updated the same way.
function mp_bed_rest() {
    if mt_rule("bed_rest") == false { return; } // the host's rule (MpLobby.gml)
    var _ms = ARI.get_max_stamina(), _mh = ARI.get_max_health();
    if ARI.stamina_current >= _ms && ARI.health_current >= _mh { return; }
    ARI.stamina_current = max(ARI.stamina_current, mp_bed_rest_step(ARI.stamina_current, _ms));
    ARI.health_current  = max(ARI.health_current,  mp_bed_rest_step(ARI.health_current, _mh));
    var _menu = ANCHOR.get_menu(Menu.Vitals);
    if _menu != undefined {
        _menu.set_stamina(ARI.stamina_current, _ms);
        _menu.set_health(ARI.health_current, _mh);
    }
}

function mp_bed_wait_tick() {
    var _pzw = global.mp_partner != undefined && (global.mp_partner[$ "zw"] == true || global.mp_partner[$ "zz"] == true);
    var _was = global.mp_partner_zw;
    global.mp_partner_zw = _pzw;
    // Not while we lie there too (the night starts anyway), sit on our own end-of-day screen, or at 2:00, when the partner
    // fainted (her clock can run a few seconds behind his).
    if _pzw && !_was && global.mp_bed_wait == undefined && !mp_asleep()
        && CLOCK != undefined && CLOCK.time < hours(25) + minutes(59) {
        mp_presence_toast("toast_went_to_bed", true);
    }

    var _w = global.mp_bed_wait;
    if _w == undefined { return; }
    if !instance_exists(obj_ari) { global.mp_bed_wait = undefined; mp_bed_love_clear(); return; }
    // A scripted scene took over the player: stop waiting without touching its state. The Dummy state set in
    // mp_bed_wait_start only lands once the bed popup has closed and the game runs again, so only a state
    // that was Dummy and no longer is counts, and get-up input is ignored until Dummy has landed (else the wait
    // would end while the state is still Default and the late Dummy would lock the player in bed).
    if obj_ari.fsm.current_state_id() == PlayerState.Dummy { _w.seen = true; }
    else if _w.seen { global.mp_bed_wait = undefined; mp_bed_love_clear(); return; }
    _w.f += 1;
    if _w.seen && _w.f > MP_BED_GRACE_FRAMES && global.mp_bed_love == undefined && (INPUT.take_press(InputId.Interact) || INPUT.pressed(InputId.Up)
        || INPUT.pressed(InputId.Down) || INPUT.pressed(InputId.Left) || INPUT.pressed(InputId.Right)) {
        mp_bed_wait_end();
        return;
    }
    if game_paused() || MIST.is_running() || _w.f % 10 != 0 { return; }
    // no rest while a partner's pause holds the clock: waiting in bed must not refill energy for free (user 15.12.2026)
    if _w.seen && _w.f % MP_BED_REST_FRAMES == 0 && !mp_pause_time_held(global[$ "mp_partner"]) { mp_bed_rest(); }
    if CLOCK.time < hours(25) + minutes(50) && mp_bed_love_holds() { return; } // the bed question is open, or the heart still shows
    if mp_partner_lets_bed_go() || CLOCK.time >= hours(25) + minutes(50) {
        mp_bed_love_clear();
        if ANCHOR.get_menu(Menu.Popup) != undefined { return; } // a closing window is still listed: the Sleep tap below must hit the game's
        var _node = _w.node;
        mp_bed_wait_end();
        global.mp_sleep_go = true;
        interact(_node);                                   // the game's own bed popup (Interact.gml:695)
        global.mp_sleep_go = false;
        var _pop = ANCHOR.get_menu(Menu.Popup);
        if _pop != undefined { ANCHOR.tap_node(_pop.buttons.get(1)); }  // "Sleep", as StoryExecutor.gml:204 does
        return;
    }
    if _w.f % 600 == 0 { create_notification("misc_local/mp_bed_waiting", 240); }
}

// Bed option for married players (B-31, user 12.12.2026): only a fade-out, never explicit. Host rule "bed" (MpLobby.gml),
// default off. The one who comes to bed second asks (event mbq), the one lying there answers (mbr); with two Yes both get a
// heart, then the game's own night (sleep scene: black, end of day, morning). A No, the rule off or no answer: a normal night.
#macro MP_BED_LOVE_ASK_FRAMES   1200 // longest wait for the answer
#macro MP_BED_LOVE_HEART_FRAMES 90   // the heart shows this long before the night starts
global.mp_bed_love = undefined;      // { st: "ask" (we asked) / "asked" (we were asked) / "yes", f }

function mp_bed_love_ok() {
    return mt_rule("bed") == true && mp_bond_married() && mp_partner_connected();
}

// Offered at the bed while the partner lies in it awake and nothing is asked yet.
function mp_bed_love_offer() {
    var _p = global.mp_partner;
    return global.mp_bed_love == undefined && is_struct(_p) && _p[$ "zw"] == true && mp_bed_love_ok();
}

// After Sleep: cuddle up or only sleep (two buttons at most, PopupMenu.gml; Back or No is a normal night).
function mp_bed_love_choose(_node) {
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr("bed_love_ask", [mt_partner_name()])));
    _p.create_button("misc_local/no", mp_bed_wait_start, [_node]); // the wait sees her in bed and sleeps at once
    _p.create_button(ANCHOR.wrap_for_local(mt_str("bed_love")), mp_bed_love_invite, [_node]);
    _p.spawn();
}

function mp_bed_love_invite(_node) {
    mp_bed_wait_start(_node);
    global.mp_bed_love = { st: "ask", f: mp_mar_fc() };
    mp_emit_event({ k: "mbq", to: mp_mar_pid() });
}

// The partner asks: only while we lie in bed waiting and the rule holds here too, else at once No.
function mp_bed_love_on_ask() {
    if !mp_bed_love_ok() || global.mp_bed_wait == undefined || global.mp_bed_love != undefined {
        mp_emit_event({ k: "mbr", to: mp_mar_pid(), y: false });
        return;
    }
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr("bed_love_q", [mt_partner_name()])));
    _p.create_button("misc_local/no", mp_bed_love_reply, [false]);
    _p.create_button("misc_local/yes", mp_bed_love_reply, [true]);
    _p.spawn();
    mp_popup_arm(_p);
    global.mp_bed_love = { st: "asked", f: mp_mar_fc(), pop: _p };
}

// Drops the bed question; our answer window goes too, or the night's own Sleep tap could land on it (mp_bed_wait_tick).
function mp_bed_love_clear() {
    var _l = global.mp_bed_love;
    global.mp_bed_love = undefined;
    var _p = is_struct(_l) ? _l[$ "pop"] : undefined;
    if _p != undefined && _p[$ "close_requested"] != true { _p.close(); }
}

function mp_bed_love_reply(_y) {
    var _ok = _y && global.mp_bed_wait != undefined && mp_bed_love_ok();
    mp_emit_event({ k: "mbr", to: mp_mar_pid(), y: _ok });
    mp_bed_love_set(_ok);
}

function mp_bed_love_on_reply(_y) {
    var _l = global.mp_bed_love;
    if _l == undefined || _l.st != "ask" { return; }
    mp_bed_love_set(_y);
    if !_y { mp_mar_toast("bed_love_no", [mt_partner_name_start()]); }
}

function mp_bed_love_set(_y) {
    if !_y { mp_bed_love_clear(); return; }
    global.mp_bed_love = { st: "yes", f: mp_mar_fc() };
    obj_ari.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
    var _g = mp_find_ghost(mp_mar_pid());
    if _g != undefined { _g.bark_emitter.emit(BarkId.Heart, BarkType.Speech); }
}

// true: the night waits (question open, or the heart still shows). An expired wait is dropped.
function mp_bed_love_holds() {
    var _l = global.mp_bed_love;
    if _l == undefined { return false; }
    var _lim = (_l.st == "yes") ? MP_BED_LOVE_HEART_FRAMES : MP_BED_LOVE_ASK_FRAMES;
    // our answer window closed without a button (Back, a click beside it), or the partner is gone: a No
    var _gone = _l.st == "asked" && _l[$ "pop"] != undefined && _l.pop[$ "close_requested"] == true;
    if _gone || !mp_partner_connected() || mp_mar_fc() - _l.f > _lim {
        if _gone { mp_emit_event({ k: "mbr", to: mp_mar_pid(), y: false }); }
        mp_bed_love_clear();
        return false;
    }
    return true;
}

// A death or pass-out wakes you at 10:00 (wake_up_sequence, AriUtils.gml:129). The clock is shared (she follows his), so the host's
// penalty cost her the morning too, while her own jump was overwritten by his clock (nobody lost it). With a partner connected the
// jump is dropped for both; health, stamina and the villager's remark stay. new_day builds a new Clock every day (NewDay.gml:49),
// so the guard goes on again every frame it is missing.
function mp_clock_guard_tick() {
    if CLOCK == undefined || CLOCK[$ "mp_jump_orig"] != undefined { return; }
    CLOCK.mp_jump_orig = CLOCK.jump;
    CLOCK.jump = method(CLOCK, mp_clock_jump);
}

function mp_clock_jump(_time) { // self = CLOCK
    // A recipe's time (host rule craft_time): on, her jump goes to the host (mp_cook_jump_request), her clock follows his
    // (mp_read_state); off, nobody's clock moves. Solo the game runs as normal.
    var _mode = mp_craft_jump_mode(global.mp_craft_jump, mt_rule("craft_time"), mp_is_host(), mt_role() != "off" && mp_partner_connected());
    if _mode == "ask" {
        mp_emit_event({ k: "cjmp", t: _time, cal: CALENDAR.time });
        show_debug_message("[MT] crafting: asked the host to move the clock to " + string(_time));
        return;
    }
    if _mode == "drop" {
        show_debug_message("[MT] crafting: the host's rule keeps the clock still");
        return;
    }
    if _time == OVERSLEEP_TIME_TARGET && ARI.end_of_day_status != undefined && mp_partner_connected() {
        show_debug_message("[MT] oversleep penalty: the clock stays, it is shared with " + mt_partner_name());
        return;
    }
    self.mp_jump_orig(_time);
}

// A jump removes every villager of the room (NpcDatabase.gml npcs_time_jump), in a scene for good: its next line for one of them ends the
// game (lab 25.12.2026, Std.gml:496). A conversation or a window opened at a villager goes on by the villager removed (par_NPC.gml).
function mp_clock_busy() {
    return mp_world_game_is_busy(true, true) || ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined;
}

// The partner's time for our clock: at once, or when the scene (a jump: also the conversation) here is over (mp_clock_due_tick,
// every frame). The latest time counts. Kept on CLOCK: a new day or a load brings a new one, so an owed time never outlives its day.
function mp_clock_to(_t) {
    var _d = CLOCK[$ "mp_due"];
    if _d == undefined || _d.cal != CALENDAR.time || _d.t < _t { CLOCK.mp_due = { t: _t, cal: CALENDAR.time }; }
    mp_clock_due_tick();
}

function mp_clock_due_tick() {
    var _d = (CLOCK != undefined) ? CLOCK[$ "mp_due"] : undefined;
    if _d == undefined { return; }
    // The host jumped (console, scene end, recipe): jump as the game does (Clock.gml:15, npcs_time_jump). Set directly, her
    // villagers' brains walk the missed entries in a few frames and one spawned at a door walks a path from next door
    // (lab 5, 07.12.2026: holt store -> town -> store, 'Location database mismatch', joiner crash).
    // A small step removes nobody and rests only in a scene: 20 s of held steps in a conversation would add up to a jump at its end.
    var _jump = mp_is_host() || _d.t > CLOCK.time + MP_CLOCK_JUMP;
    if (_jump ? mp_clock_busy() : MIST.is_running()) { return; }
    CLOCK.mp_due = undefined; // before the jump: once only, whatever it throws
    if _d.cal != CALENDAR.time || _d.t <= CLOCK.time { return; } // she went back to the host's earlier day, or our clock is past it
    if _jump { CLOCK.jump(_d.t); } else { CLOCK.time = _d.t; }
}

// Crafting lets time pass (Recipe.gml pay_component_costs: CLOCK.jump for a Duration component, run from
// CraftingMenu.run_post_sequence, every RecipeContext: cooking, smithing, woodcrafting, milling, refining). The only other
// CLOCK.jump callers are sleep/pass-out, cutscenes, story scripts and debug tools, not ours.
global.mp_craft_jump = false;   // true while the crafting menu pays a recipe

// What a jump does: "ask" (the host moves the clock for her), "drop" (rule off: no clock moves), "game" (as the game does).
function mp_craft_jump_mode(_crafting, _rule, _host, _partner) {
    if !_crafting || !_partner { return "game"; }
    if _rule == false { return "drop"; }
    return _host ? "game" : "ask";
}

function mp_cook_hook_tick() {
    var _m = ANCHOR.get_menu(Menu.Crafting);
    if _m == undefined || _m[$ "mp_post_orig"] != undefined { return; }
    _m.mp_post_orig = _m.run_post_sequence;
    _m.run_post_sequence = method(_m, mp_cook_post);
}

function mp_cook_post() { // self = the crafting menu
    global.mp_craft_jump = true;
    try { self.mp_post_orig(); } catch (_e) { global.mp_craft_jump = false; throw _e; }
    global.mp_craft_jump = false;
}

// The joiner's request "cjmp" { t: clock target, cal: her day }: taken for today and forward only, so a repeated or late
// request does nothing (the event list delivers it until acked; the host's clock in his state is her receipt).
function mp_cook_jump_target(_ev, _cal, _clk) {
    var _t = _ev[$ "t"];
    if !mt_is_number(_t) || _ev[$ "cal"] != _cal { return undefined; }
    _t = min(_t, hours(26)); // Clock.set_time stops at 2:00 too
    return _t > _clk ? _t : undefined;
}

function mp_cook_jump_request(_ev) {
    if !mp_is_host() || mp_asleep() || mt_rule("craft_time") == false { return; } // off: also an old request that was already on its way
    var _t = mp_cook_jump_target(_ev, CALENDAR.time, CLOCK.time);
    if _t == undefined {
        show_debug_message("[MT] cooking: jump to " + string(_ev[$ "t"]) + " for day " + string(_ev[$ "cal"]) + " not taken (clock " + string(CLOCK.time) + ")");
        return;
    }
    show_debug_message("[MT] cooking: " + mt_partner_name() + " cooked, clock " + string(CLOCK.time) + " -> " + string(_t));
    mp_clock_to(_t);
}
