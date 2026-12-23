// The wedding ceremony and the daily gift between married players (MpMarriage.gml). Docs: docs/PLAN-MARRY.md.
// The ceremony runs on both screens, with parts of the game only:
//   fade out -> (black) the host steps next to the partner and the wedding music starts -> fade in -> the kiss
//   (the game's Kissing state brings its own particles, sound and hearts) -> the music plays on a little -> normal.
// Every way out gives everything back (mp_mar_show_end): the fade, the frozen player and the music.

#macro MP_SHOW_FADE_FRAMES FADE_SPEED_TRANSITION  // the game's own fade length (ScreenFaderMenu.gml:1, fiddle misc_menus.toml: 30 frames)
#macro MP_SHOW_IDLE_FRAMES 180   // the player has this long to become free (a menu closing) before the show is skipped
#macro MP_SHOW_STEP_FRAMES 150   // longest wait for one step: a fade, the partner's "ready", the kiss
#macro MP_SHOW_TAIL_FRAMES 300   // the music plays on after the kiss
#macro MP_SHOW_MAX_FRAMES  1500  // the whole show, whatever happens
#macro MP_SHOW_GONE_FRAMES 90    // the partner's state may be missing this long before the show is given up
#macro MP_SHOW_MUSIC       "Music/Events/Joined Light"  // the track of the game's own wedding (wedding.mist:1085)

// The drinks and sweets of the game's spouse anniversary lines (Conversations/General Dialogue/anniversary.c.toml).
// Spouses in the game give nothing every day (hearts only), so this pool is the closest thing it has.
global.mp_gift_pool = ["rose_tea", "jasmine_tea", "cup_of_tea", "iced_coffee", "hot_cocoa", "lemonade",
                       "mixed_fruit_juice", "golden_cookies", "big_cookie"];

// ---------------------------------------------------------------- the ceremony

// Fade and freeze of a show that ended under the game's own screen, still to give back (mp_mar_restore_tick).
// Kept apart from global.mp_mar: a save change replaces that struct, the black screen would stay.
global.mp_mar_restore = undefined;

function mp_mar_show_active() { return global.mp_mar.show != undefined; }

// Both said "I do": the show starts as soon as the player is free (the vow window is still closing).
function mp_mar_show_start() {
    var _m = global.mp_mar;
    if _m.show != undefined { return; }
    global.mp_mar_restore = undefined; // an older show's pending restore must not fade under this one
    var _fc = mp_mar_fc();
    _m.greet = mp_mar_day_of(CALENDAR.time); // no "Good morning" right after the vows
    _m.show = { ph: "wait", f: _fc, t0: _fc, frozen: false, faded: false, music: false, kissed: false, toasted: false, gone: -1 };
}

function mp_mar_show_phase(_s, _ph) {
    _s.ph = _ph;
    _s.f = mp_mar_fc();
}

// The bond is married from the moment of "I do"; the toast belongs to the kiss (once, and at the latest when the show ends).
function mp_mar_show_married(_s) {
    if _s.toasted { return; }
    _s.toasted = true;
    mp_mar_toast("married_now", [mt_partner_name()]);
}

// Something else owns the screen: a scene, travel, the end of day, a menu that pauses the game, the mine.
function mp_mar_show_taken_over() {
    return mp_world_is_busy();
}

// A scene, a trip or the end of day run their own fades and player states (Mist.gml:1113-1117, Taxi.gml:108-111):
// the show must not snap the fade or free the player under them.
function mp_mar_game_owns_screen() {
    return MIST.is_running() || TAXI.is_traveling() || ARI.end_of_day_status != undefined || ANCHOR.get_menu(Menu.Eod) != undefined;
}

// Next to the partner, on the side we already stand on (as mp_partner_kiss). Only where the game's own path finder
// finds a way, so nobody is put into a wall. The move itself is the game's (Std.gml:446-478 __move_instant).
function mp_mar_place_beside() {
    var _pid = mp_mar_pid();
    var _g = (_pid == undefined) ? undefined : mp_find_ghost(_pid);
    if _g == undefined || !_g.visible { return false; }
    var _tx = _g.x + ((obj_ari.x < _g.x) ? -16 : 16);
    if PATHFINDING.calculate_local_path(obj_ari.x, obj_ari.y, _tx, _g.y, true) == undefined { return false; }
    obj_ari.x = _tx;
    obj_ari.y = _g.y;
    obj_ari.z = 0;
    obj_ari.depth = get_instance_depth(obj_ari.y);
    obj_ari.shadow_caster.x = obj_ari.x;
    obj_ari.shadow_caster.y = obj_ari.y;
    obj_ari.shadow_caster.teleport();
    obj_ari.teleport();
    CAMERA.follow_instance_instant(obj_ari); // no glide across the field while the screen fades in (Taxi.gml:253)
    return true;
}

// The location music fades out and the wedding track takes its place (SceneAudioPlayer.gml: stop, then on_step plays
// requested_track once the old one is gone). The game's own refresh() gives the right track back (mp_mar_show_end).
function mp_mar_music_on(_s) {
    try {
        if MUSIC_PLAYER == undefined { return; }
        MUSIC_PLAYER.stop(60);
        MUSIC_PLAYER.requested_track = MP_SHOW_MUSIC;
        _s.music = true;
    } catch (_e) {
        show_debug_message("[MT] ceremony music failed: " + string(_e));
    }
}

// Gives the fade and the frozen player back. _r: { faded, frozen, abrupt } (the show itself or a pending restore).
function mp_mar_restore_screen(_r) {
    try {
        if _r.faded && SCREEN_FADER != undefined && !SCREEN_FADER.is_in() {
            if _r.abrupt { SCREEN_FADER.snap_in(); } else { SCREEN_FADER.fade_in(MP_SHOW_FADE_FRAMES); }
        }
    } catch (_e1) { show_debug_message("[MT] ceremony fade restore failed: " + string(_e1)); }
    try {
        if _r.frozen && instance_exists(obj_ari) && mp_ari_state() == PlayerState.Cutscene {
            obj_ari.fsm.change_state(PlayerState.Default); // as the game ends a scene (Mist.gml:1115-1117)
            obj_ari.par.set_animation(AnimationName.Idle);
            obj_ari.par.set_base_loop();
        }
    } catch (_e2) { show_debug_message("[MT] ceremony freeze restore failed: " + string(_e2)); }
}

// The show ended while a scene, trip or the end of day owned the screen: the fade and the freeze wait here and are
// given back once the game is free (never under the game's own fades). Every sync tick, from mp_mar_show_tick.
// A world apply (instant trip) may swap the room and the player; a fade left black is then the only thing to undo.
function mp_mar_restore_tick() {
    var _r = global.mp_mar_restore;
    if _r == undefined { return; }
    if !instance_exists(obj_ari) { global.mp_mar_restore = undefined; return; }
    if mp_mar_game_owns_screen() { return; }
    global.mp_mar_restore = undefined;
    if _r.faded && SCREEN_FADER != undefined && !SCREEN_FADER.is_out() { _r.faded = false; } // the game faded in itself
    mp_mar_restore_screen(_r);
}

// Gives everything back; safe to call at any time, also twice. _abrupt: no fade (disconnect, a new save).
// Each step has its own try: one failing step must not leave the screen black or the player frozen.
function mp_mar_show_end(_abrupt) {
    var _m = global.mp_mar;
    var _s = _m.show;
    if _s == undefined { return; }
    _m.show = undefined;
    _m.sready = -1;
    var _owned = false;
    try { _owned = instance_exists(obj_ari) && mp_mar_game_owns_screen(); } catch (_e0) { _owned = false; }
    var _r = { faded: _s.faded, frozen: _s.frozen, abrupt: _abrupt };
    if _owned { global.mp_mar_restore = _r; } else { mp_mar_restore_screen(_r); }
    try {
        if _s.music && MUSIC_PLAYER != undefined { MUSIC_PLAYER.refresh(); }
    } catch (_e3) { show_debug_message("[MT] ceremony music restore failed: " + string(_e3)); }
    try {
        if instance_exists(obj_ari) { mp_mar_show_married(_s); }
    } catch (_e4) { show_debug_message("[MT] ceremony toast failed: " + string(_e4)); }
}

// No show possible or finished early: the kiss of before (a heart when we do not stand together), then normal.
function mp_mar_show_fallback() {
    mp_mar_show_end(false); // also shows the "married" toast
    var _pid = mp_mar_pid();
    if _pid != undefined && instance_exists(obj_ari) { mp_partner_kiss_or_heart(_pid); }
}

// Every sync tick (mp_marriage_tick).
function mp_mar_show_tick() {
    var _m = global.mp_mar;
    var _s = _m.show;
    if _s == undefined { mp_mar_restore_tick(); return; }
    var _fc = mp_mar_fc();
    if global.mp_partner == undefined {
        if _s.gone < 0 { _s.gone = _fc; }
    } else {
        _s.gone = -1;
    }
    // Given up: too long, the partner gone, or the screen taken over. The bond stays; only the show ends.
    if !instance_exists(obj_ari) || _fc - _s.t0 > MP_SHOW_MAX_FRAMES
        || (_s.gone >= 0 && _fc - _s.gone > MP_SHOW_GONE_FRAMES)
        || (_s.ph != "wait" && mp_mar_show_taken_over()) {
        mp_mar_show_end(true);
        return;
    }
    // Our fade-in is over: from here on the fader belongs to the game again (a trip or scene starting later must keep its own fade).
    if _s.faded && _s.ph != "wait" && _s.ph != "out" && SCREEN_FADER.is_in() { _s.faded = false; }
    var _age = _fc - _s.f;
    var _pid = mp_mar_pid();
    switch _s.ph {
        case "wait":
            if mp_mar_idle() && !mp_world_apply_pending() { // a world copy on its way would swap room and player under the fade
                obj_ari.fsm.change_state(PlayerState.Cutscene);
                _s.frozen = true;
                SCREEN_FADER.fade_out(MP_SHOW_FADE_FRAMES);
                _s.faded = true;
                mp_mar_show_phase(_s, "out");
            } else if _age > MP_SHOW_IDLE_FRAMES {
                mp_mar_show_fallback();
            }
            break;
        case "out": // black: nobody sees the move
            if SCREEN_FADER.is_out() || _age > MP_SHOW_STEP_FRAMES {
                if mp_is_host() { mp_mar_place_beside(); }
                mp_mar_music_on(_s);
                SCREEN_FADER.fade_in(MP_SHOW_FADE_FRAMES);
                if _pid != undefined { mp_emit_event({ k: "mps", to: _pid }); } // "ready", the host waits for it
                mp_mar_show_phase(_s, "in");
            }
            break;
        case "in":
            if mp_is_host() {
                // The host kisses when the guest is ready too (or after a while); the guest follows the host's kiss.
                var _ready = _m.sready >= 0 && SCREEN_FADER.is_in();
                if _ready || _age > MP_SHOW_STEP_FRAMES * 2 {
                    if _pid != undefined {
                        mp_partner_kiss_or_heart(_pid);
                        mp_emit_event({ k: "mpk", to: _pid });
                    }
                    _s.kissed = true;
                }
            } else if _age > MP_SHOW_STEP_FRAMES * 2 && !_s.kissed {
                mp_mar_show_fallback();  // the host's kiss never came
                break;
            }
            if _s.kissed {
                mp_mar_show_married(_s);
                mp_mar_show_phase(_s, "kiss");
            }
            break;
        case "kiss": // the Kissing state ends itself (AriFsm.gml:1280-1290)
            if (_age > 10 && obj_ari.fsm.current_state_id() != PlayerState.Kissing) || _age > MP_SHOW_STEP_FRAMES * 2 {
                if _s.frozen && mp_ari_state() == PlayerState.Cutscene {
                    obj_ari.fsm.change_state(PlayerState.Default);  // a heart instead of a kiss: free the player now
                }
                _s.frozen = false;
                mp_mar_show_phase(_s, "tail");
            }
            break;
        case "tail":
            if _age > MP_SHOW_TAIL_FRAMES { mp_mar_show_end(false); }
            break;
    }
}

// ---------------------------------------------------------------- the daily gift

// Once a day each married player leaves a small gift for the partner, from the pool of the game's spouse gifts.
// Sent until the partner's state says it is there (mgd, mp_gift_day): a load that took it out of a bag brings it again. The receiver takes one a day.
#macro MP_MAR_GIFT_AGAIN_MS 20000
function mp_mar_gift_tick(_day) {
    var _o = global.mp_bond;
    var _pid = mp_mar_pid();
    if _pid == undefined || global.mp_partner[$ "mgd"] == _day { return; }
    if _o.gd == _day && current_time() - global.mp_mar.gift_at < MP_MAR_GIFT_AGAIN_MS { return; }
    var _pool = global.mp_gift_pool;
    var _id = try_string_to_item_id(_pool[(_day + (mp_is_host() ? 0 : 4)) mod array_length(_pool)]);
    if _id == undefined { return; }
    _o.gd = _day;
    global.mp_mar.gift_at = current_time();
    mp_emit_event({ k: "mpg", to: _pid, from: string(ARI.name), it: new LiveItem(_id).serialize(), dg: true });
}
