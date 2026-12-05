// Day end: both players sleep. Whoever reaches the end-of-day screen first waits there ("Next Day"
// locked) until the partner sleeps too or passes out at 2:00. Then each game starts its new day and the
// joiner takes over the host's world. Only if the partner is not connected does nobody wait.
global.mp_partner        = undefined;   // latest state of the other player (remote.json)
global.mp_sleep_locked   = false;       // we locked "Next Day" and have to unlock it
global.mp_sleep_label    = undefined;   // original button text while we show "Waiting..."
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

function mp_asleep() {
    return ANCHOR.get_menu(Menu.Eod) != undefined;
}

// The relay reports a connected peer in mp_status.json.
function mp_partner_connected() {
    var _s = try_read_json_file(mp_dir() + "/mp_status.json", undefined, false);
    return is_struct(_s) && (_s[$ "peers"] ?? 0) > 0;
}

// The new day may start once the partner sleeps too, is already in the new day, or is not connected.
function mp_partner_lets_day_end() {
    if deulo_mp_role() == "off" || !mp_partner_connected() { return true; }
    var _p = global.mp_partner;
    if _p == undefined || _p[$ "zz"] == true { return true; }
    return _p[$ "cal"] != undefined && _p.cal > CALENDAR.time;
}

// Lock "Next Day" on the end-of-day screen until the partner sleeps too.
function mp_sleep_gate_tick() {
    var _eod = ANCHOR.get_menu(Menu.Eod);
    if _eod == undefined { global.mp_sleep_locked = false; global.mp_sleep_label = undefined; return; }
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
    _btn.text_label.set_text(deulo_mp_str("eod_waiting"));
}

// Asleep, or the joiner between her own night and the host's world: what changes now is the game's own
// end-of-day/new-day work on a local copy (growth, weeds, animals). The host does it himself and his
// snapshot replaces hers, so none of it may be sent.
function mp_local_only() {
    if mp_asleep() { return true; }
    if mp_is_host() { return false; }
    return global.mp_resync_wait > 0
        || (global.mp_synced_cal != undefined && CALENDAR.time != global.mp_synced_cal)
        || (global.mp_host_cal != undefined && CALENDAR.time > global.mp_host_cal);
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

// Two players in one double bed: host on the left, joiner on the right. The game shifts sleepers only for a
// spouse (Furniture.gml:1928-1932); without this both would lie on exactly the same spot.
function mp_bed_side_tick() {
    if !instance_exists(obj_ari) || ARI.has_spouse() { return; }
    var _ba = obj_ari.par.base_animation();
    if _ba != AnimationName.SleepLoop && _ba != AnimationName.SleepEnd { return; }
    var _b = ARI.last_bed_used;
    if _b == undefined || _b.location_id != CURRENT_LOCATION_ID { return; }
    var _n = GRID.node_parent[_b.ni];
    if _n == undefined || _n.prototype[$ "bed_kind"] != BedKind.Double { return; }
    var _c = _n.top_left_x * 8 + bed_sleep_offset(_n.object_id).x;
    if abs(obj_ari.x - _c) < 1 { obj_ari.x = _c + (mp_is_host() ? -10 : 10); }
}
