// Day end: only the host ends the day. The joiner follows the host's new day.
global.mp_host_cal       = undefined;   // latest host calendar/clock seen by the joiner
global.mp_host_clk       = undefined;
global.mp_synced_cal     = undefined;   // host calendar of the last world we adopted
global.mp_day_save_pending = false;
global.mp_resync_wait    = -1;          // ticks until a lost resync is requested again
#macro MP_RESYNC_RETRY_TICKS 1200  // frames, not ticks

function mp_joiner_active() {
    return deulo_mp_role() == "join" && deulo_mp_sync_world_enabled();
}

// True while rebuilding the world or rolling the day would collide with a menu,
// cutscene, room change or the end-of-day sequence.
function mp_world_is_busy() {
    if !instance_exists(obj_ari) { return true; }
    if game_paused() { return true; }
    if TAXI.is_traveling() { return true; }
    if MIST.is_running() { return true; }
    if ARI.end_of_day_sequence != false || LEAVING_EOD { return true; }
    if ANCHOR.get_menu(Menu.Eod) != undefined { return true; }
    // Each player has their own mine; rolling the day or rebuilding the world down there crashes
    // the game (T2r.gml:54). It happens once she is back up or passes out (vanilla).
    if CURRENT_LOCATION_ID == LocationId.Dungeon { return true; }
    return false;
}

// Joiner's bed: show a hint instead of the sleep popup.
function mp_day_bed_interact(_node) {
    if !mp_joiner_active() { return undefined; }
    var _proto = _node[$ "prototype"];
    if _proto == undefined || _proto[$ "bed_kind"] == undefined { return undefined; }
    create_notification("misc_local/mp_host_ends_day", 120);
    return true;
}

function mp_day_remember_host(_s) {
    if _s[$ "cal"] == undefined || _s[$ "clk"] == undefined { return; }
    global.mp_host_cal = _s.cal;
    global.mp_host_clk = _s.clk;
}

function mp_day_forget() {
    global.mp_host_cal    = undefined;
    global.mp_host_clk    = undefined;
    global.mp_synced_cal  = undefined;
    global.mp_resync_wait = -1;
    global.mp_day_save_pending = false;
}

// Called when a world snapshot was adopted.
function mp_day_on_world_applied() {
    global.mp_synced_cal  = CALENDAR.time;
    global.mp_resync_wait = -1;
}

// Joiner autosave: her own character progress goes to her slot.
function mp_joiner_autosave() {
    try {
        ARI.save_position = new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x, obj_ari.y));
        save_game(exact_save_path(Game.unique_identifier, false));
    } catch (_e) {
        show_debug_message("[MOMI-MP] joiner autosave failed: " + string(_e));
    }
}

function mp_joiner_day_tick() {
    if !mp_joiner_active() { return; }

    // The host sells the shared shipping bin (EodMenu.gml:96); her own end of day must not sell the
    // same items again. Her sale runs 240 frames after the menu opens (EodMenu.gml:63).
    if ANCHOR.get_menu(Menu.Eod) != undefined {
        var _bins = shipping_bins();
        for (var _i = 0; _i < _bins.count(); _i++) { _bins.get(_i).inventory.drain(); }
        global.mp_grid_loc  = -1; // re-baseline the chest scans: the emptying is not sent
        global.mp_store_ref = [];
    }

    if global.mp_resync_wait > 0 {
        global.mp_resync_wait -= deulo_mp_sync_interval();
        if global.mp_resync_wait <= 0 {
            mp_request_world_resync();
            global.mp_resync_wait = MP_RESYNC_RETRY_TICKS;
        }
    }

    if global.mp_host_cal == undefined || global.mp_synced_cal == undefined { return; }
    if global.mp_host_cal == global.mp_synced_cal { return; }
    if global.mp_host_cal < CALENDAR.time { return; }   // we are ahead (own pass-out); wait for the host
    if mp_world_is_busy() { return; }

    // Host is a day ahead: roll our own character's day (mail, stamina, perks),
    // then take the host's world and clock.
    if global.mp_host_cal > CALENDAR.time {
        try {
            with par_animal { instance_destroy(); }
            ARI.end_of_day_sequence = true;
            festival_end_day();            // EndDay.gml:8, completes her festival quest
            SATURDAY_MARKET.on_end_day();  // EndDay.gml:7
            new_day();
        } catch (_e) {
            show_debug_message("[MOMI-MP] local new_day failed: " + string(_e));
        }
        ARI.end_of_day_sequence = false;
    }
    CALENDAR.time = global.mp_host_cal;
    CLOCK.time    = global.mp_host_clk;
    mp_client_reset_watered();
    mp_joiner_autosave(); // her rolled day is safe even if the host's snapshot never comes

    global.mp_synced_cal  = global.mp_host_cal;
    global.mp_resync_wait = MP_RESYNC_RETRY_TICKS;
    global.mp_day_save_pending = true;
    mp_request_world_resync();
}
