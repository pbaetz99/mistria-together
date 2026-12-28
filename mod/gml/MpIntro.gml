// Scenes together. Each player watches a scene in their own game; the mod keeps both games in step.
// - Lockstep (any scene both run, from the prologue on): whoever advances a line advances it for both, a choice
//   counts for both, a skip skips both. An event applies only on the same scene, on the line before it (own
//   counter n-1) and while the textbox waits for input; a step that is early waits in a short queue (mp_scene_apply_adv), a
//   step of another scene or a line she has passed is dropped. Whoever is behind
//   reads at their own pace and is carried along again once the other one waits.
// - Gate: in a co-op session (role host or join) no scene starts for one player alone, connected or not. It waits
//   ("Waiting for {}...", or "{} is not connected...") and starts on both once the partner stands in the room. The
//   player is not held: she walks on, and walking away is the way out (the only window with no way out is the one for the partner's
//   own wedding or birth, mp_own_wait_tick). Three ways to wait, one gate:
//   a trigger object is re-armed; a quest area is switched off for the quest check meanwhile (mp_qhold_*); any other
//   start (talk, seal, statue, key door) cannot be asked for again, so it is remembered as a due scene and started
//   by the mod (mp_scene_due_*). Left alone (docs/PLAN-SCENES-TOGETHER.md): solo play, the intro and the own pet,
//   bed, pass-out and dreams (the bed rule covers the night), the own wedding and child, own festival results and
//   dates, own heart scenes, the mine, and what the game starts with run_scene outside MP_DIRECT_SCENES.
// - Hold: on the joiner, a scene the host runs too leaves the shared changes (quest progress, purse, hearts) to
//   the host's copy, which syncs them; doing them twice would count them twice.
// Character creation (between prologue and day_zero) runs outside any scene, so it stays per player.

#macro MP_SOLO_SCENES      ["pet_dream", "pet_arrival", "bathhouse", "crafting_tutorial"]  // own pet choice; a paid bath; the crafting tutorial (Jo's cooking class is shared, 22.12.2026)
// bed, pass-out, own wedding morning, own child, own animal judging: the bed, the wake-up and the turn-in start them and go on only
// when they ran (the judging reads the turner's own animal, each player turns in her own)
#macro MP_OWN_SCENES       ["sleep", "dying", "wedding", "player_delivery", "spouse_delivery", "stork_delivery", "the_animal_festival"]
// the long ones among them (minutes, the partner's figure and the clock stand still): the other player waits behind a window
#macro MP_OWN_WAIT_SCENES  ["wedding", "player_delivery", "spouse_delivery", "stork_delivery", "the_animal_festival"]
#macro MP_OWN_WAIT_FRAMES  72000 // 20 minutes: a partner's scene that never ends must not keep her behind the window for good
// story scenes the game starts with run_scene, past request_scene (obj_pq_door, obj_pq_dragon_forge, obj_fire_trigger)
#macro MP_DIRECT_SCENES    ["priestess_quarters_pt_2", "unlock_pq_ne", "destroy_vines_eastern_road", "narrows_secret", "beach_secret"]
#macro MP_SCENE_PEND_MAX   64    // queued partner steps of one scene at most
#macro MP_SCENE_GO_FRAMES  600   // how long a remote start may wait for a menu to close here
#macro MP_SCENE_TOAST_DUCK 600   // the same waiting toast at most every 10 s (InfoToastsMenu.gml:20-25)
#macro MP_HEART_SETTLE_FRAMES 120 // the joiner asks this long before her private heart scene starts: a start of the host's made meanwhile has reached her
#macro MP_HEART_SETTLE_MAX    600 // an older first ask counts as new (she walked off and came back)

// In own-hearts mode (MpProgress.gml mp_hearts_own) her heart, date and proposal scenes (MpRomance.gml) are hers.
function mp_scene_heart_own(_sc) {
    return (mp_scene_is_heart(_sc) || mp_rom_scene(_sc)) && mp_hearts_own();
}

// Played by one player alone: the list, and her own heart scenes.
function mp_scene_solo(_sc) {
    return array_contains(MP_SOLO_SCENES, _sc) || mp_scene_private(_sc);
}

// A heart scene one player sees alone: with own hearts every one of them, 2 to 10 hearts (user 26.12.2026; before, 2, 4 and 6 hearts were
// watched together). Shared hearts: it counts for both and runs on both. Never the players' own wedding, let start or running
// (MpWeddingScene.gml): it runs on both.
function mp_scene_private(_sc) {
    return is_string(_sc) && _sc != "" && mp_wsc_solo(mp_scene_heart_own(_sc), _sc, mp_wsc_on() || global.mp_wsc.want != -1);
}

// Hers to see now: her own hearts reach the level in its name (the game's letters and board ask for the same one; points never fall,
// Npc.gml add_heart_points) and she has not seen it. The quest book is shared, so the partner's quest asks for the scene here too.
// Ten hearts (the ring), dates and proposals have no such level and may come again.
function mp_scene_hers(_sc) {
    var _w = MP_HEART_FRIEND_WORDS;
    for (var _i = 0; _i < array_length(_w); _i++) {
        if !string_ends_with(_sc, "_" + _w[_i] + "_hearts") { continue; }
        var _n = try_string_to_npc_id(string_split(_sc, "_")[0]);
        return _n == undefined || (!mp_scene_played(_sc) && NPCS[_n].heart_level() >= 2 * (_i + 1));
    }
    return true;
}

// The partner's scene _psc has _sc's villager: the same scene, or a heart scene of the same villager (<npc>_<n>_hearts).
function mp_scene_same_npc(_sc, _psc) {
    if !is_string(_psc) || _psc == "" { return false; }
    return _psc == _sc || (mp_scene_is_heart(_sc) && mp_scene_is_heart(_psc) && string_split(_sc, "_")[0] == string_split(_psc, "_")[0]);
}

// Her villager is in the partner's scene, or (host only) the partner waits for its scene. Lab 22.12.2026: scenes2a balor_eight_hearts, both
// played their own copy at once and saw each other in it; scenes2b valen_eight_hearts, the joiner's crashed (Std.gml:440, no valen in her room).
function mp_scene_npc_busy(_sc) {
    var _p = mp_scene_partner();
    if _p == undefined { return false; }
    return mp_scene_same_npc(_sc, _p[$ "cs"]) || (mp_is_host() && mp_scene_same_npc(_sc, _p[$ "sw"]));
}

// Both may ask at once: the host defers to her wait (sw, published while held), she to his start only and asks MP_HEART_SETTLE_FRAMES first.
function mp_scene_settled(_sc) {
    if mp_is_host() { return true; }
    var _st = global.mp_scene;
    var _s = _st.hset;
    if _s == undefined || _s.sc != _sc || _st.f - _s.f > MP_HEART_SETTLE_MAX { _st.hset = { sc: _sc, f: _st.f }; return false; }
    return _st.f - _s.f >= MP_HEART_SETTLE_FRAMES;
}

// A private heart scene starts alone once its villager is free; without a partner at once. "seen": not hers (now), nothing starts.
function mp_scene_private_gate(_sc) {
    if !mp_scene_hers(_sc) { return "seen"; }
    if mp_scene_partner() == undefined { return ""; }
    return (mp_scene_npc_busy(_sc) || !mp_scene_settled(_sc)) ? "wait" : "";
}

function mp_scene_new_state() {
    return {
        f: 0, conn_f: 0, conn: false,
        sc: "", line: undefined, n: 0, ask: false, skipped: false, want_skip: false, pend: [],
        wait: "", wait_loc: -1,
        solo: "", solo_loc: -1, // "Play alone" chosen by the waiting player (MpSceneTp.gml): this scene, this room, starts for her alone
        in_req: false,
        both: false, both_f: 0, own: undefined, gest: undefined, ask_told: -1, ask_f: -9999, // MpSceneTogether.gml: runs on both, she started it (true) or the partner did (false), her gesture, the last choice hint (line, frame)
        cue_sc: undefined, cue_seen: undefined, cue_at: undefined, cue_npc: undefined, say: undefined, cue_now: false, // MpSceneTogether.gml cue player
        go: undefined,
        late: undefined,
        hold: undefined,
        skip_f: -9999,
        fail: false, // the last mp_scene_start_raw threw and was undone
        hset: undefined, // { sc, f }: the joiner's first ask of a private heart scene (mp_scene_settled)
    };
}
global.mp_scene = mp_scene_new_state();

function mp_scene_holding() {
    return global.mp_scene.hold != undefined;
}

// The scene's dialogue driver (Mist.gml:376, Std.gml:169-195), or undefined.
function mp_scene_driver() {
    if MIST == undefined || !MIST.is_running() || MIST.runtime == undefined { return undefined; }
    return MIST.runtime.blackboard.get("driver");
}

// Partner state while the relay reports a peer (checked twice a second). A goodbye (Solo, Back to title) counts at
// once: the relay keeps the peer for about 18 s, and a scene must not start "on both" with someone who has left.
function mp_scene_partner() {
    var _st = global.mp_scene;
    if _st.f >= _st.conn_f { _st.conn_f = _st.f + 30; _st.conn = mp_partner_connected() && !mp_presence_state().bye; }
    return _st.conn ? global.mp_partner : undefined;
}

// ---------------------------------------------------------------- gate

// Wrap MIST.request_scene once per Mist (Game.gml:11 makes a new one per loaded game); a new game also
// starts with a clean state, so nothing held from the last one leaks into it.
function mp_scene_install() {
    if MIST[$ "__mp_request_scene"] != undefined { return; }
    global.mp_scene = mp_scene_new_state();
    MIST.__mp_request_scene = MIST.request_scene;
    MIST.request_scene = method(MIST, mp_scene_request);
    MIST.__mp_run_scene = MIST.run_scene;
    MIST.run_scene = method(MIST, mp_scene_run);
    MIST.__mp_mark_played = MIST.mark_scene_has_played;
    MIST.mark_scene_has_played = method(MIST, mp_scene_mark_played);
    MIST.__mp_clean_up = MIST.clean_up_scene;
    MIST.clean_up_scene = method(MIST, mp_scene_clean_up);
    show_debug_message("[MT] scene gate on (request_scene wrapped)");
}

// The game's own request_scene; in_req lets its run_scene pass mp_scene_run. A throw (a scene whose actors are not in
// this room, lab F2 beach_secret: no_available_path) is caught here: undone, logged once, fail set, false returned. The game
// would have thrown the same into its caller (obj_cutscene_trigger.gml:23); callers check fail before they tell the partner.
function mp_scene_start_raw(_sc) {
    var _st = global.mp_scene;
    _st.in_req = true;
    _st.fail = false;
    var _ok = false;
    var _fire = mp_scene_fire_note();
    try { _ok = MIST.__mp_request_scene(_sc); } catch (_e) { _st.in_req = false; mp_scene_start_failed(_sc, _e); mp_scene_fire_undo(_fire); return false; }
    _st.in_req = false;
    return _ok;
}

// beach_secret's script starts the player's fire breath first (Std.gml:1651) and then throws on its path: take back what it set.
function mp_scene_fire_note() {
    try { return { t: ARI.fire_breath_time, o: obj_ari.breathe_fire_in_other_states, e: ARI.status_effects.get_effect_value(StatusEffectId.FlameBreath) != undefined }; } catch (_e) { return undefined; }
}

function mp_scene_fire_undo(_n) {
    if _n == undefined { return; }
    try {
        ARI.fire_breath_time = _n.t;
        obj_ari.breathe_fire_in_other_states = _n.o;
        if !_n.e { ARI.status_effects.cancel(StatusEffectId.FlameBreath); }
    } catch (_e) { show_debug_message("[MT] scene undo fire: " + string(_e)); }
}

function mp_scene_start_failed(_sc, _e) {
    global.mp_scene.fail = true;
    mp_scene_mark_both(false, undefined);
    try { mp_scene_start_abort(true); } catch (_e2) { show_debug_message("[MT] scene start undo failed: " + string(_e2)); }
    var _msg = is_struct(_e) ? string(_e[$ "message"]) : string(_e); // a game error thrown from Rust shows only as <user_data>: its text is the WARN line above
    show_debug_message("[MT] scene start failed: " + _sc + ": " + _msg);
}

// run_scene, called by the game directly: the named story scenes take the gate, everything else passes
// (request_scene's own call, a queued chain, dates, intro, arena, crafting, pass-out). A scene that may start
// starts through the game's run_scene as before (no queue); a failing gate lets it start.
function mp_scene_run(_scene) {
    if global.mp_scene.in_req || !array_contains(MP_DIRECT_SCENES, _scene) { return MIST.__mp_run_scene(_scene); }
    var _gate = "";
    try {
        _gate = mp_scene_gate(_scene);
        if _gate == "wait" { mp_scene_wait(_scene); return; }
    } catch (_e) {
        _gate = "";
        mp_prog_err("scene_gate", _e);
    }
    var _fresh = !mp_scene_played(_scene); // the host's word: new for the host, whatever the joiner has in her history
    mp_scene_mark_both(_gate == "go", true);
    MIST.__mp_run_scene(_scene);
    show_debug_message("[scene] start " + _scene + (_gate == "go" ? " both" : " alone"));
    if _gate == "go" { mp_emit_event({ k: "sgo", sc: _scene, fresh: _fresh }); }
}

// Never throws into the game's caller: a failing gate lets the scene start as usual.
function mp_scene_request(_scene) {
    if mp_scene_tp_underway() { return false; } // she is leaving by "Go there": the room's trigger comes back with the room (MpSceneTp.gml)
    // Sleep tapped twice on the closing bed window: one night. The game would queue the second and play it after the night (lab fest16 m6).
    if _scene == "sleep" && mp_scene_id() == "sleep" { return false; }
    if _scene == "wedding" { // the players' wedding or the short ceremony (MpWeddingScene.gml)
        var _wgo = true;
        try { _wgo = mp_wsc_request(); } catch (_e) { mp_prog_err("wedding_req", _e); }
        if !_wgo { mp_scene_due_drop(_scene); return false; } // a due one (Beta 11 saves) would be asked for every second for good
    }
    // MpRomance.gml; a quest area is held, not asked each frame. A due copy leaves the queue unmarked (one hint, not one per poll; lab
    // fixrep 22.12.2026): the partner's romance from her 8-heart scene took the villager, the scene may come again once it ends.
    try { if mp_rom_scene_locked(_scene) { mp_scene_due_drop(_scene); mp_scene_skip(_scene); return false; } } catch (_e) { mp_prog_err("rom_lock", _e); }
    var _gate = "";
    var _q = undefined;
    try {
        _gate = mp_scene_gate(_scene);
        if _gate == "wait" { mp_scene_wait(_scene); return false; }
        if _gate == "seen" { mp_scene_skip(_scene); return false; }
        if _gate == "go" { _q = mp_scene_quest_hit(_scene); }
    } catch (_e) {
        _gate = "";
        mp_qhold_release(); // a half-made hold must not outlive the failed gate
        mp_prog_err("scene_gate", _e);
    }
    var _fresh = !mp_scene_played(_scene);
    var _a0 = MIST.arbitrary_quest_to_progress; // what it was before this request: a late start sends the quest only if it changed meanwhile
    if mp_scene_id() == "" { // only queued behind a running scene: that one keeps its marks
        var _mk = mp_wsc_mark(_scene == "wedding" && global.mp_wsc.want != -1, _gate, mp_is_host());
        mp_scene_mark_both(_mk.both, _mk.own);
    }
    var _ok = mp_scene_start_raw(_scene);
    if global.mp_scene.fail { mp_qhold_release(); return false; } // nothing started: no "sgo" to the partner, no late quest
    show_debug_message("[scene] " + (_ok ? "start " : "queue ") + _scene + (_gate == "go" ? " both" : " alone"));
    if _gate == "go" {
        var _due = mp_scene_due_find(_scene); // a due scene carries the quest its first request named
        var _qn = (_q != undefined) ? _q.name : ((_due != undefined) ? _due.q : undefined);
        // A joiner's seal offering names its quest only after this call returns (obj_seal_tablet.gml:87-88), and her hold drops it
        // (mp_scene_hold_tick): the host, whose world is the truth, has to progress it, so the start goes out one tick later with it.
        if _qn == undefined && !mp_is_host() { global.mp_scene.late = { sc: _scene, fresh: _fresh, a0: _a0 }; }
        else { mp_emit_event({ k: "sgo", sc: _scene, fresh: _fresh, q: _qn }); }
        show_debug_message("[MT] scene " + _scene + " starts on both");
    }
    return _ok;
}

// The scene about to start runs on both (_both) and was started here (_own) or by the partner; MpSceneTogether.gml reads it
// for the shared texts, her gesture and the answer. Anything else resets it.
function mp_scene_mark_both(_both, _own) {
    var _st = global.mp_scene;
    _st.both = _both;
    _st.both_f = _st.f;
    _st.own = _both ? _own : undefined;
    _st.gest = undefined;
}

// She chose "Play alone" for this scene here (mp_scene_solo_go): the gate lets it start for her alone. The host's rule scene_wait off
// (MpLobby.gml) counts as that choice for every scene: nothing waits, a partner in the room still starts it on both.
function mp_scene_solo_is(_sc) {
    return mt_rule("scene_wait") == false || global.mp_scene.solo == _sc && global.mp_scene.solo_loc == CURRENT_LOCATION_ID;
}

// Every frame, before the hold: the start held back by mp_scene_request goes out with the quest the game named meanwhile.
function mp_scene_late_tick() {
    var _l = global.mp_scene.late;
    if _l == undefined { return; }
    global.mp_scene.late = undefined;
    var _a = MIST.arbitrary_quest_to_progress;
    mp_emit_event({ k: "sgo", sc: _l.sc, fresh: _l.fresh, q: (_a != undefined && _a != _l.a0) ? _a.quest_name : undefined });
}

// "" = start as usual, "go" = start on both (partner is here), "wait" = hold back until the partner is here,
// "seen" = played already or a heart scene that is not hers, nothing starts. In a session there is no start for one player alone: a partner who is
// away or not connected means "wait" (mp_scene_wait picks how).
function mp_scene_gate(_sc) {
    if MIST.is_running() || !instance_exists(obj_ari) { return ""; } // running: queued chain, both have it
    // Solo starts every scene as the game does, but on a shared farm (a figure in the save) the partner's heart quests are in the book too.
    if mt_role() == "off" { return (array_length(mt_fh_store()) > 0 && mp_scene_private(_sc) && !mp_scene_hers(_sc)) ? "seen" : ""; }
    var _fw = mt_fest_gate(_sc); // festivals (MpFest.gml): a placement waits for the verdict, the judging scene is the turn-in
    if _fw != "" { return _fw; }
    var _c = CUTSCENES.get(_sc);
    // dreams: the night starts with both in bed, each game plays its own. Before the private gate: her dream of a child (great_bird_0/1)
    // settled there, became due and came by day (lab fix12 22.12.2026).
    if _c != undefined && _c.when_sleeping { return ""; }
    if mp_scene_private(_sc) { return mp_scene_private_gate(_sc); }
    if array_contains(MP_LOCAL_SCENES, _sc) || mp_scene_solo(_sc) || array_contains(MP_OWN_SCENES, _sc) { return ""; }
    if _c == undefined { return ""; }
    // A festival result or festival date: every player has an own one, spawned by hand and never again
    // (Festivals.gml:222-250). With a quest area it is a story scene (repair_haydens_barn_pt_1) and waits.
    if _c.trigger != undefined && _c.trigger.manually_activated && mp_scene_quest_hit(_sc) == undefined { return ""; }
    // The mine is shared since AP-18 (both on one floor): a story scene waits like anywhere else. Per player only while the mine is not shared (asleep, other day).
    if ARI.end_of_day_status != undefined || (CURRENT_LOCATION_ID == LocationId.Dungeon && mt_mine_local()) { return ""; }
    // Played here already: a late quest check or a stale trigger must not start it again. The game's quest check
    // asks without looking at the history (obj_ari.gml:1237-1281), and the joiner's quest stays on this task until
    // the host's progress arrives. A talk is left alone (its NPC would stay frozen).
    if mp_scene_played(_sc) && (mp_scene_trigger_here(_sc) || mp_scene_quest_free(_sc)) { return "seen"; }
    var _p = mp_scene_partner();
    if (_p != undefined && mp_scene_partner_here(_p, _sc)) {
        // She waits here for this quest-area scene and we do not: hers, her start ("sgo") brings it here. Our own area check
        // came first and took it (lab gaps13b/c 21.12.2026); the skip holds our area.
        if _p[$ "sw"] == _sc && mp_scene_tp_waiting() != _sc && mp_scene_quest_hit(_sc) != undefined { return "seen"; }
        return "go"; // she came after the click: both start
    }
    // her own choice, never a timer; but not while she stands in the room behind a window of hers (the scene starts on both when it closes)
    return (mp_scene_solo_is(_sc) && !(_p != undefined && mp_scene_partner_window_here(_p))) ? "" : "wait";
}

// Played for good, or (a scene that repeats, like a festival morning) played today (Mist.gml:288-292).
function mp_scene_played(_sc) {
    var _c = CUTSCENES.get(_sc);
    return (_c != undefined && _c.can_repeat) ? MIST.scenes_played_today.contains(_sc) : MIST.scene_history.contains(_sc);
}

// A menu, popup or talk of this player is open (the game is paused outside a scene): no scene starts here until it closes.
function mp_scene_blocked() {
    return instance_exists(obj_ari) && !MIST.is_running() && non_cutscene_pause();
}

// Partner is in this room, awake, and either free outside a scene (no window open: her start would wait, then time out in
// mp_scene_go_tick) or in this one.
// Same room; in the mine also the same floor of the same run (MpMine.gml), else a floor apart counts as away.
function mp_scene_partner_in_room(_p) {
    return _p[$ "location_id"] == CURRENT_LOCATION_ID && (CURRENT_LOCATION_ID != LocationId.Dungeon || mt_mine_ghost_ok(_p));
}

// "" outside the mine; in it the run and floor we stand on. A wait, hold or due scene made there ends with the floor or the run (MpMine.gml).
function mp_scene_mine_tag() {
    return (CURRENT_LOCATION_ID == LocationId.Dungeon && mt_mine_here()) ? (string(mt_mine_st().run) + ":" + string(DUNGEON_RUNNER.current_floor)) : "";
}

function mp_scene_partner_here(_p, _sc) {
    var _pcs = _p[$ "cs"] ?? "";
    return mp_scene_partner_in_room(_p) && _p[$ "zz"] != true && ((_pcs == "" && _p[$ "pw"] != true) || _pcs == _sc);
}

// Partner is in this room, awake, with a window of hers open (not yet "here" for a start, but not away either: no "Play alone").
function mp_scene_partner_window_here(_p) {
    return mp_scene_partner_in_room(_p) && _p[$ "zz"] != true && _p[$ "pw"] == true && (_p[$ "cs"] ?? "") == "";
}

function mp_scene_trigger_here(_sc) {
    var _hit = false;
    with obj_cutscene_trigger { if self.cutscene == _sc { _hit = true; } }
    return _hit;
}

// Quest whose current task starts _sc on entering an area here (obj_ari.gml:1236-1281): { name, t } with t the
// query target (shared with the quest database, never saved: SaveGame.gml:237-243 writes name, stage, blackboard).
function mp_scene_quest_hit(_sc) {
    var _names = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _qd = QUEST_LOG.active.get(_names[_i]);
        if _qd.current_stage >= _qd.quest.tasks.count() { continue; }
        var _qt = _qd.quest.tasks.get(_qd.current_stage).query_targets;
        for (var _j = 0; _j < _qt.count(); _j++) {
            var _t = _qt.get(_j);
            if _t.type == QuestQueryType.Cutscene && _t.cutscene == _sc && _t.cutscene_location == CURRENT_LOCATION_ID {
                return { name: _names[_i], t: _t };
            }
        }
    }
    return undefined;
}

function mp_scene_in_area(_t) {
    var _a = _t.cutscene_area;
    return point_in_rectangle(obj_ari.x, obj_ari.y, _a[0] * 8, _a[1] * 8, _a[2] * 8, _a[3] * 8);
}

// Only the quest check itself may be held: the player stands free inside the area (the check runs in these two
// states, AriFsm.gml:157, 4233) with no talk open. A scene that has just ended does not matter any more: the game
// sets arbitrary_quest_to_progress even when the scene was refused (obj_ari.gml:1273) and Mist.gml:518-523 would
// pay it out with that scene's end, which mp_qhold_vetoes stops.
function mp_scene_quest_wait(_sc) {
    if mp_scene_quest_hit(_sc) == undefined || ANCHOR.get_menu(Menu.Textbox) != undefined { return false; }
    return mp_scene_quest_free(_sc);
}

// The quest check is what asks: its task names _sc here and the player stands free inside the area.
function mp_scene_quest_free(_sc) {
    var _hit = mp_scene_quest_hit(_sc);
    if _hit == undefined { return false; }
    var _s = obj_ari.fsm.current_state_id();
    return (_s == PlayerState.Default || _s == PlayerState.MountDefault) && mp_scene_in_area(_hit.t);
}

// Blocked: nothing is marked seen (that happens in clean_up_scene, Mist.gml:609-610). The trigger destroys
// itself after asking (obj_cutscene_trigger.gml:22-24); mp_scene_rearm puts it back.
function mp_scene_wait(_sc) {
    var _st = global.mp_scene;
    if mp_scene_trigger_here(_sc) {
        if _st.wait != _sc || _st.wait_loc != CURRENT_LOCATION_ID || (_st[$ "wait_mt"] ?? "") != mp_scene_mine_tag() {
            _st.wait = _sc;
            _st.wait_loc = CURRENT_LOCATION_ID;
            _st.wait_mt = mp_scene_mine_tag();
            show_debug_message("[MT] scene " + _sc + " waits for the partner");
        }
    } else if mp_scene_quest_wait(_sc) {
        mp_qhold_begin(mp_scene_quest_hit(_sc), _sc);
        show_debug_message("[MT] scene " + _sc + " waits for the partner (quest area held)");
    } else {
        mp_scene_due_add(_sc);
    }
    if !mp_scene_private(_sc) { mp_scene_wait_toast(); } // a private one waits for its villager, not for her
}

// The same text at most every 10 s. Not connected: the scene waits all the same, the text says why.
function mp_scene_wait_toast() {
    if ANCHOR.get_menu(Menu.InfoToasts) == undefined { return; }
    var _p = mp_scene_partner();
    var _text = (_p == undefined)
        ? mt_tr("scene_waiting_off", [mp_presence_name() ?? mt_partner_name_start()]) // the name is remembered after a drop
        : mt_tr(mp_scene_partner_window_here(_p) ? "scene_waiting_window" : "scene_waiting", [mt_partner_name()]);
    create_notification(ANCHOR.wrap_for_local(_text), MP_SCENE_TOAST_DUCK);
}

// Refused, played already or not hers: nothing starts. A quest area is switched off for the quest check like a wait, so the
// player stays free (the check would freeze her every frame, AriFsm.gml:157) until the quest moves on or she leaves. After a
// turn-in talk the villager walks on (mp_scene_due_fresh).
function mp_scene_skip(_sc) {
    var _st = global.mp_scene;
    var _hit = mp_scene_trigger_here(_sc) ? undefined : mp_scene_quest_hit(_sc);
    if _hit != undefined { mp_qhold_begin(_hit, _sc, true); }
    var _n = mp_scene_talk_npc();
    if _n >= 0 { global.mp_due_box.fresh = { d: {}, npc: _n }; }
    if _st.f - _st.skip_f > 300 { show_debug_message("[scene] skip " + _sc + (mp_scene_played(_sc) ? " already played here" : " not ours now")); }
    _st.skip_f = _st.f;
}

// A held trigger scene is armed again once the player steps out of its area (walking in again asks again), or at
// once when the partner is here.
// Leaving the room drops it: the room start spawns the trigger again (Mist.gml:446-455).
function mp_scene_rearm() {
    var _st = global.mp_scene;
    if _st.wait == "" || _st.f % 30 != 0 { return; }
    if !instance_exists(obj_ari) || CURRENT_LOCATION_ID != _st.wait_loc || (_st[$ "wait_mt"] ?? "") != mp_scene_mine_tag() || mp_scene_id() == _st.wait
        || mp_scene_played(_st.wait) { _st.wait = ""; return; }
    if MIST.is_running() { return; }
    var _tr = CUTSCENES.get(_st.wait).trigger;
    if _tr == undefined || mp_scene_trigger_here(_st.wait) { return; }
    var _b = _tr[$ "bbox"] ?? [0, 0, room_width() div 8, room_height() div 8];
    var _inside = point_in_rectangle(obj_ari.x, obj_ari.y, _b[0] * 8, _b[1] * 8, _b[2] * 8, _b[3] * 8);
    // still inside: only once the partner is here (or she chose to play alone)
    var _gate = mp_scene_gate(_st.wait); // "" = nothing holds it any more (the mine turned local): arm it as well
    if _inside && _gate != "go" && _gate != "" && !mp_scene_solo_is(_st.wait) { return; }
    if MIST.check_cutscene_eligible(_st.wait) { MIST.spawn_trigger(_st.wait); }
}

function mp_intro_on_go(_ev) {
    // only the host's word lifts the "played here" guard: a joiner who triggers a scene the host missed must not make him replay it
    // Trust boundary: a scene the gate would never hold back is never started by the partner either (and a non-string would throw every frame).
    var _sc = _ev[$ "sc"];
    if !is_string(_sc) || array_contains(MP_LOCAL_SCENES, _sc) || mp_scene_solo(_sc) || array_contains(MP_OWN_SCENES, _sc) { return; }
    var _c = CUTSCENES.get(_sc);
    if _c == undefined || _c.when_sleeping { return; }
    global.mp_scene.go = { sc: _ev.sc, loc: _ev[$ "loc"], run: _ev[$ "run"], mf: _ev[$ "mf"], q: _ev[$ "q"], fresh: _ev[$ "fresh"] == true && !mp_is_host(), t: MP_SCENE_GO_FRAMES, pin: false };
}

// Both started _sc at once: each gate said "go" before the other start ("sgo") arrived, so both owned it (lab scenes2g 22.12.2026).
// The host's word: the joiner's running copy counts as started by him, as if his start had come first. Nothing waits
// for this: without his start (lost link, he left) hers stays hers. A copy of hers that has run longer is no crossing.
function mp_scene_start_crossed(_sc) {
    var _st = global.mp_scene;
    if mp_is_host() || _st.own != true || _st.f - _st.both_f > MP_HEART_SETTLE_FRAMES { return; }
    _st.own = false;
    show_debug_message("[MT] scene " + _sc + " started on both sides at once: the partner's");
}

// The partner started a scene here: start it too, as soon as no menu, talk or room change is in the way.
function mp_scene_go_tick() {
    var _st = global.mp_scene;
    var _g = _st.go;
    if _g == undefined { return; }
    // A window of hers keeps the start waiting without using up its time (it closes when she decides); but a partner who is
    // gone (dropped, left the game) or has been in the scene and left it leaves nothing to join: starting would play it alone.
    var _p = mp_scene_partner();
    if _p != undefined && _p[$ "cs"] == _g.sc { _g.pin = true; }
    var _gone = _p == undefined || (_g.pin && _p[$ "cs"] != _g.sc);
    if !mp_scene_blocked() { _g.t -= 1; }
    if (_gone || _g.t <= 0 || mp_scene_id() == _g.sc || (instance_exists(obj_ari) && (CURRENT_LOCATION_ID != _g.loc
        || (CURRENT_LOCATION_ID == LocationId.Dungeon && !(mt_mine_here() && mt_mine_ev_here(_g, mt_mine_st().run, DUNGEON_RUNNER.current_floor, true)))))) { // the mine: same run and floor
        if !_gone && mp_scene_id() == _g.sc { mp_scene_start_crossed(_g.sc); }
        show_debug_message("[scene] skip " + _g.sc + " partner start, " + (_gone ? "partner left it" : (_g.t <= 0 ? "timed out" : (mp_scene_id() == _g.sc ? "running here" : "other room"))));
        _st.go = undefined;
        return;
    }
    if mp_world_is_busy() || ANCHOR.get_menu(Menu.Textbox) != undefined { return; }
    _st.go = undefined;
    var _c = CUTSCENES.get(_g.sc);
    // Played here already, but the start is new for the partner (her game went back to an earlier save): host's world is the truth, play it with her.
    if _c == undefined || (mp_scene_played(_g.sc) && !_g.fresh) {
        show_debug_message("[scene] skip " + _g.sc + " partner start, already played here");
        return;
    }
    with obj_cutscene_trigger { if self.cutscene == _g.sc { instance_destroy(); } } // would play it again afterwards
    mp_qhold_release(); // the partner's start replaces our own wait for this scene
    obj_ari.set_idle_simple();
    // The scene walks her from where she stands; without a way to the partner (beach_secret's islet, lab scenes18 22.12.2026) that walk throws
    // and she only gets the seen mark: she starts beside the partner, as after "Go there".
    if mp_scene_partner_in_room(_p) && mp_scene_tp_can_go(_p) && PATHFINDING.calculate_local_path(obj_ari.x, obj_ari.y, _p.x, _p.y, true) == undefined {
        mp_scene_tp_arrive(_p.x, _p.y);
    }
    mp_scene_mark_both(true, false);
    mp_scene_start_raw(_g.sc);
    if _st.fail { return; }
    show_debug_message("[scene] start " + _g.sc + " partner");
    // a quest-area scene progresses its quest when it ends (obj_ari.gml:1276-1278, Mist.gml:518-523)
    var _q = is_string(_g.q) ? QUEST_LOG.active.get(_g.q) : undefined;
    if _q != undefined && MIST.arbitrary_quest_to_progress == undefined { MIST.arbitrary_quest_to_progress = _q; }
    show_debug_message("[MT] scene " + _g.sc + " started with the partner");
}

// ---------------------------------------------------------------- quest-area hold

// A quest-area scene waits for the partner by pointing its query target at a location that does not exist
// (obj_ari.gml:1248 compares cutscene_location with CURRENT_LOCATION_ID), so the quest check skips it and the
// player moves on. The target lives in QUESTS (Setup.gml:185, once per process, longer than any Mist), so the
// change must never survive its reason: mp_qhold_begin and mp_qhold_release are the only two writers, the box
// outlives mp_scene's resets, and mp_qhold_tick (every frame, even with role off) ends the hold when the
// partner is here, the player leaves the area or room, any scene runs, the task moved on, the role is off (but for a
// heart scene that is not hers, mp_scene_gate) or the title is back. A partner who is not connected ends nothing: the scene waits. When the partner is here the
// release hands over to the game's own check on the next frame, which asks the gate again, now "go": no second
// start logic, the quest's requirements still apply. Several quests can be held at once (hs), one entry per
// target: a held target is not found again by mp_scene_quest_hit, so no entry is made twice.
#macro MP_QHOLD_LOC -7777        // no LocationId
#macro MP_QHOLD_POLL_FRAMES 30   // partner, area and task are looked at twice a second

global.mp_qhold_box = global[$ "mp_qhold_box"] ?? { hs: [] }; // kept on a script reload: it still names targets to restore
if !is_array(global.mp_qhold_box[$ "hs"]) { // a box from before the list: its one hold moves over
    var _mp_old = global.mp_qhold_box[$ "h"];
    global.mp_qhold_box = { hs: (_mp_old != undefined) ? [_mp_old] : [] };
}

// _seen: held because the scene was played here already or is not hers (mp_scene_skip), not because it waits.
function mp_qhold_begin(_hit, _sc, _seen = false) {
    array_push(global.mp_qhold_box.hs, { sc: _sc, name: _hit.name, t: _hit.t, loc: _hit.t.cutscene_location, mt: mp_scene_mine_tag(), f: 0, seen: _seen });
    _hit.t.cutscene_location = MP_QHOLD_LOC;
}

// One hold, or all of them (_h undefined).
function mp_qhold_release(_h = undefined) {
    var _hs = global.mp_qhold_box.hs;
    for (var _i = array_length(_hs) - 1; _i >= 0; _i--) {
        if _h != undefined && _hs[_i] != _h { continue; }
        _hs[_i].t.cutscene_location = _hs[_i].loc;
        array_delete(_hs, _i, 1);
        show_debug_message("[MT] quest area scene released");
    }
}

// A waiting quest must not be paid by another scene's end: the game names the quest even when its scene was
// refused (obj_ari.gml:1273) and Mist.gml:518-523 then runs its progress(). Asked by the progress wrapper
// (MpHooks.gml mp_hook_quest_progress). A hold for a scene played here (seen) never vetoes: that payout is the real one; one
// that is not hers does (the partner's heart quest).
function mp_qhold_vetoes(_aq) {
    if (MIST == undefined || MIST.last_cutscene == undefined || MIST.arbitrary_quest_to_progress != _aq
        || mp_ql_is_festival(_aq.quest_name)) { return false; } // a festival quest is run in a loop until it completes (Festivals.gml:309)
    var _hs = global.mp_qhold_box.hs;
    for (var _i = 0; _i < array_length(_hs); _i++) {
        if _hs[_i].name == _aq.quest_name && !(_hs[_i].seen && mp_scene_played(_hs[_i].sc)) { return true; }
    }
    return false;
}

// The held quest still has this target as its current task.
function mp_qhold_current(_h) {
    var _aq = QUEST_LOG.active.get(_h.name);
    if _aq == undefined || _aq.current_stage >= _aq.quest.tasks.count() { return false; }
    var _qt = _aq.quest.tasks.get(_aq.current_stage).query_targets;
    for (var _j = 0; _j < _qt.count(); _j++) { if _qt.get(_j) == _h.t { return true; } }
    return false;
}

// Every frame (MpBoot.gml, before the role check). Any failure ends all holds.
function mp_qhold_tick() {
    var _hs = global.mp_qhold_box.hs;
    if array_length(_hs) == 0 { return; }
    try {
        for (var _i = array_length(_hs) - 1; _i >= 0; _i--) {
            if _i < array_length(_hs) { mp_qhold_step(_hs[_i]); } // a step may release all
        }
    } catch (_e) { mp_qhold_release(); mp_prog_err("qhold", _e); }
}

function mp_qhold_step(_h) {
    if (MIST == undefined || !instance_exists(obj_ari) || MIST.is_running() || (mt_role() == "off" && mp_scene_gate(_h.sc) != "seen")
        || CURRENT_LOCATION_ID != _h.loc || (_h[$ "mt"] ?? "") != mp_scene_mine_tag()) { mp_qhold_release(); return; }
    // the refused check still named its quest (obj_ari.gml:1273); a scene ending now would pay it (Mist.gml:518)
    var _a = MIST.arbitrary_quest_to_progress;
    if _a != undefined && _a.quest_name == _h.name { MIST.arbitrary_quest_to_progress = undefined; }
    _h.f += 1;
    if _h.f % MP_QHOLD_POLL_FRAMES != 0 { return; }
    var _p = mp_scene_partner();
    // a scene played here or not hers is held until the quest moves on (the host's progress) or she leaves, whoever is here
    var _go = mp_scene_private(_h.sc) ? (!_h.seen && mp_qhold_private(_h))
        : !mp_scene_played(_h.sc) && ((_p != undefined && mp_scene_partner_here(_p, _h.sc)) || mp_scene_solo_is(_h.sc));
    if _go || ARI.end_of_day_status != undefined || !mp_qhold_current(_h) || !mp_scene_in_area(_h.t) { mp_qhold_release(_h); }
}

// A held private heart scene (mp_scene_private_gate): let go once its villager is free. The partner's copy finishing the shared heart quest
// moves the task on, yet her own scene is still owed here: the due list starts it once the villager is free.
function mp_qhold_private(_h) {
    if mp_scene_played(_h.sc) { return false; }
    if !mp_qhold_current(_h) { mp_scene_due_add(_h.sc); }
    return !mp_scene_npc_busy(_h.sc);
}

// ---------------------------------------------------------------- due scenes

// A start the game cannot ask for again (the last action of a talk, a seal offering already made, a key already
// used, fire on the vines) waits as a due scene: remembered with its room, kept in the save's side file
// (MpMenu.gml mt_modsave_data), and started here once both players stand in that room. Solo play (role
// off) starts it as soon as she is there, so a refused scene is never lost.
#macro MP_DUE_POLL_FRAMES 30
#macro MP_DUE_LOAD_MAX    64

global.mp_due_box = global[$ "mp_due_box"] ?? { l: [], fresh: undefined, told: "", f: 0, saved: undefined };

function mp_scene_due_find(_sc) {
    var _l = global.mp_due_box.l;
    for (var _i = 0; _i < array_length(_l); _i++) { if _l[_i].sc == _sc { return _l[_i]; } }
    return undefined;
}

// Undo what the game's run_scene set before the scene script threw (Mist.gml:321-335): running, the pause flag, the player's
// state. Without _hard only while the scene's runtime was not built yet (one that exists ends the scene its own way); _hard
// (a start that threw: its runtime is half-run and nothing ends it) also drops runtime, scene, figure lists and camera flag
// and does not mark the scene played (Mist.clean_up_scene would, and grant its rewards).
function mp_scene_start_abort(_hard = false) {
    if !MIST.is_running() || (MIST.runtime != undefined && !_hard) { return; }
    MIST.running = false;
    if _hard {
        MIST.runtime = undefined;
        MIST.active_cutscene = undefined;
        MIST.npcs.clear();
        MIST.cameos.clear();
        if MIST.restore_no_asymptote { MIST.restore_no_asymptote = false; CAMERA.asymptote = false; }
        mp_scene_start_undo_world();
    }
    PAUSE_STATUS = remove_flag(PAUSE_STATUS, PauseStatus.CUTSCENE);
    if instance_exists(obj_ari) { obj_ari.fsm.change_state(PlayerState.Default); }
}

// What START_SCENE did to the room before the throw, as Mist.clean_up_scene gives it back (Mist.gml:1099-1103, 1180) but without
// marking the scene played: loose items, the held animal, the scene's figures, borrowed portraits, the skip prompt. Each step alone.
function mp_scene_start_undo_world() {
    try { restore_lost_items(GRID.lost_items); } catch (_e) { show_debug_message("[MT] scene undo items: " + string(_e)); }
    try {
        ARI.held_animal_id = MIST.previously_held_animal;
        MIST.previously_held_animal = undefined;
    } catch (_e) { show_debug_message("[MT] scene undo animal: " + string(_e)); }
    try { with par_NPC { instance_destroy(); } with obj_cameo { instance_destroy(); } } catch (_e) { show_debug_message("[MT] scene undo figures: " + string(_e)); }
    // Villagers come back by the game's own spawner, as after Mist.clean_up_scene (Mist.gml:1182); the room's animals need the call.
    try { npas_room_start(); } catch (_e) { show_debug_message("[MT] scene undo animals: " + string(_e)); }
    try { MIST.return_portrait_atlases(); } catch (_e) { show_debug_message("[MT] scene undo portraits: " + string(_e)); }
    try { if MIST.skip_popup != undefined { if MIST.skip_popup[$ "close_requested"] != true { MIST.skip_popup.close(); } MIST.skip_popup = undefined; } } catch (_e) { show_debug_message("[MT] scene undo prompt: " + string(_e)); }
}

function mp_scene_due_drop(_sc) {
    var _l = global.mp_due_box.l;
    for (var _i = array_length(_l) - 1; _i >= 0; _i--) { if _l[_i].sc == _sc { array_delete(_l, _i, 1); } }
}

// Its start threw. An owed heart scene (mp_scene_owed_poll) would be listed again at once: it waits for her next visit instead.
function mp_scene_due_fail(_d) {
    if _d[$ "owed"] == true { _d.failed = true; } else { mp_scene_due_drop(_d.sc); }
}

// The due scene of this room, or undefined.
function mp_scene_due_here() {
    var _l = global.mp_due_box.l;
    var _ready = undefined;
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _d = _l[_i];
        if _d.loc != CURRENT_LOCATION_ID || (_d[$ "mt"] ?? "") != mp_scene_mine_tag() { _d.failed = false; continue; }
        if _ready == undefined && _d[$ "failed"] != true { _ready = _d; }
    }
    return _ready;
}

// The villager of an open talk, else -1: only that one the game freezes for the scene it asked for (T2r.gml:1075-1079).
function mp_scene_talk_npc() {
    var _m = ANCHOR.get_menu(Menu.Textbox);
    return (_m != undefined && _m.driver != undefined && mp_npc_valid(_m.driver.npc_owner)) ? _m.driver.npc_owner : -1;
}

function mp_scene_due_add(_sc) {
    var _b = global.mp_due_box;
    if mp_scene_due_find(_sc) != undefined { return; }
    var _d = { sc: _sc, loc: CURRENT_LOCATION_ID, mt: mp_scene_mine_tag(), q: undefined };
    array_push(_b.l, _d);
    _b.told = _sc;
    // What the game does right after the refused request is put right on the next frame (mp_scene_due_fresh).
    _b.fresh = { d: _d, npc: mp_scene_talk_npc() };
    show_debug_message("[MT] scene " + _sc + " waits for the partner (due)");
}

// One frame after the refused start: the quest the game named for the scene's end (obj_seal_tablet.gml:87-88) is kept
// for the real start, and the villager frozen for the scene walks on (as MpNpc.gml mp_npc_release does), unless the npc sync
// holds it or it is not the game's own Dummy there (mp_npc_phase: only SPIEL).
function mp_scene_due_fresh(_b) {
    var _f = _b.fresh;
    _b.fresh = undefined;
    var _a = MIST.arbitrary_quest_to_progress;
    if _a != undefined && !MIST.is_running() {
        _f.d.q = _a.quest_name;
        MIST.arbitrary_quest_to_progress = undefined;
    }
    if _f.npc >= 0 && mp_npc_phase(mp_npc_st(), _f.npc) == MP_NPC_SPIEL {
        var _in = instance_find(npc_id_to_gm_obj_id(_f.npc), 0);
        _in.fsm.change_state(_in.me.itinerary != undefined ? NpcState.Pathfinding : NpcState.Default);
    }
}

// Every frame (MpBoot.gml, before the role check: solo play starts a due scene too).
function mp_scene_due_tick() {
    try { mp_sleep_walk_free(); } catch (_e) { mp_prog_err("sleep_walk", _e); } // MpDay.gml: the sleep scene's walk, every frame, solo too
    var _b = global.mp_due_box;
    if (mp_scene_catchup_active() && MIST != undefined && !MIST.is_running() && MIST.last_cutscene == undefined) {
        global.mp_scene.replay = undefined;
    }
    if (array_length(_b.l) == 0 && _b.fresh == undefined) || MIST == undefined || !instance_exists(obj_ari) { return; }
    try {
        if _b.fresh != undefined { mp_scene_due_fresh(_b); }
        _b.f += 1;
        if _b.f % MP_DUE_POLL_FRAMES == 0 { mp_scene_due_step(_b); }
    } catch (_e) { mp_prog_err("scene_due", _e); }
}

function mp_scene_due_step(_b) {
    for (var _i = array_length(_b.l) - 1; _i >= 0; _i--) { // played meanwhile: with the partner, or counted from hers
        if mp_scene_played(_b.l[_i].sc) { array_delete(_b.l, _i, 1); }
    }
    var _d = mp_scene_due_here();
    if _d == undefined { _b.told = ""; return; }
    if (mp_world_is_busy() || MIST.last_cutscene != undefined || ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined
        || obj_ari.fsm.current_state_id() != PlayerState.Default) { return; }
    if _d[$ "replay"] == true {
        obj_ari.set_idle_simple();
        if !mp_scene_catchup_start(_d.sc) { _d.failed = true; }
        return;
    }
    var _gate = mp_scene_gate(_d.sc);
    if _gate == "" && mt_role() == "off" { _gate = "go"; }
    if _gate == "seen" { // not hers (a turn-in talk from before Beta 16): mp_scene_owed_poll lists it once her hearts reach it
        if mp_scene_private(_d.sc) { mp_scene_due_drop(_d.sc); }
        return;
    }
    // a private heart scene: only the gate, "Play alone" or scene_wait off must not start it while its villager is in the partner's scene
    if _gate != "go" && !(mp_scene_private(_d.sc) ? _gate == "" : mp_scene_solo_is(_d.sc)) {
        if _gate == "wait" && _b.told != _d.sc { _b.told = _d.sc; if !mp_scene_private(_d.sc) { mp_scene_wait_toast(); } } // once per visit
        return;
    }
    obj_ari.set_idle_simple();
    var _started = false;
    try { _started = MIST.request_scene(_d.sc); } // through the gate: "go" tells the partner
    catch (_e) {
        // It would throw again every poll and hold the player in a scene that never runs: drop it, undo the half start.
        mp_scene_due_fail(_d);
        mp_scene_start_abort();
        mp_prog_err("scene_due_start", _e);
        return;
    }
    if global.mp_scene.fail { mp_scene_due_fail(_d); return; } // the start threw inside the wrapper (caught there): it would throw again every poll
    if !_started { return; }
    var _q = is_string(_d.q) ? QUEST_LOG.active.get(_d.q) : undefined;
    if _q != undefined && MIST.arbitrary_quest_to_progress == undefined { MIST.arbitrary_quest_to_progress = _q; }
    show_debug_message("[MT] due scene " + _d.sc + " started");
}

// The due scenes as plain values, undefined when nothing is due.
function mp_scene_due_list() {
    var _l = global.mp_due_box.l;
    if array_length(_l) == 0 { return undefined; }
    var _out = [];
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _d = _l[_i];
        array_push(_out, { sc: _d.sc, loc: _d.loc, q: _d[$ "q"], replay: _d[$ "replay"] == true });
    }
    return _out;
}

// The save's side file (MpMenu.gml). _live (a game save) takes the list as it is; not live (a write on a role change) gives the
// list of the last save or load, so the file is never ahead of the game's save (as mp_ich_data does for the chests).
function mp_scene_due_save(_live) {
    if _live { global.mp_due_box.saved = mp_scene_due_list(); }
    return global.mp_due_box.saved;
}

// Every load, also without a file (then nothing is due): only known scenes and plain values are taken.
function mp_scene_due_load(_data) {
    var _l = [];
    var _in = is_struct(_data) ? _data[$ "due"] : undefined;
    if is_array(_in) && CUTSCENES != undefined {
        for (var _i = 0; _i < min(array_length(_in), MP_DUE_LOAD_MAX); _i++) {
            var _e = _in[_i];
            if !is_struct(_e) || !is_string(_e[$ "sc"]) || !CUTSCENES.contains_key(_e.sc) || !mt_is_number(_e[$ "loc"]) { continue; }
            var _replay = _e[$ "replay"] == true;
            if _replay && mp_scene_catchup_room(_e.sc) != _e.loc { continue; }
            array_push(_l, { sc: _e.sc, loc: _e.loc, q: is_string(_e[$ "q"]) ? _e.q : undefined, replay: _replay });
        }
    }
    global.mp_due_box = { l: _l, fresh: undefined, told: "", f: 0, saved: undefined };
    mp_scene_due_save(true); // what the file holds now
}

// ---------------------------------------------------------------- lockstep

function mp_scene_can_skip() {
    // the game's own skip conditions (Mist.gml:528-549)
    return MIST.runtime != undefined && !MIST.skip_forbidden && !MIST.skip_in_progress
        && !TAXI.is_traveling() && MIST.blackboard.get("block_skip") != true;
}

function mp_scene_lockstep_tick() {
    var _st = global.mp_scene;
    var _sc = mp_scene_id();
    if mp_scene_catchup_active() { _st.sc = ""; _st.pend = []; return; }
    // a scene that ended (not skipped) was closed by a tap past its last line, which is no line change: send it as one
    // more step, so the partner's box on the last line closes too (it waits in pend behind any steps she is still reading)
    if _st.sc != "" && _st.sc != _sc && _st.n > 0 && !_st.skipped { mp_emit_event({ k: "iadv", sc: _st.sc, n: _st.n + 1 }); }
    if _st.sc != "" && _st.sc != _sc { mp_st_scene_end(_st.sc, _st.skipped); }
    if _sc == "" || mp_scene_solo(_sc) {
        _st.sc = ""; _st.pend = [];
        if _sc == "" && _st.f - _st.both_f > 5 && _st.both { _st.both = false; _st.own = undefined; _st.gest = undefined; } // the frames cover a start that is still being set up
        return;
    }
    if _st.sc != _sc { _st.sc = _sc; _st.line = undefined; _st.n = 0; _st.ask = false; _st.ask_told = -1; _st.skipped = false; _st.want_skip = false; _st.pend = []; }
    if MIST.skip_in_progress {
        if !_st.skipped { _st.skipped = true; mp_emit_event({ k: "iskip", sc: _sc }); }
        return;
    }
    if _st.want_skip && mp_scene_can_skip() {
        _st.skipped = true;
        // her own Skip? popup goes first: its Yes would start a second skip, and the game's second fade_out runs the first
        // one's clean-up (runtime undefined) before its own callback ends the scene on nothing (Mist.gml:1239)
        if MIST.skip_popup != undefined { MIST.skip_popup.close(); MIST.skip_popup = undefined; }
        skip_current_cutscene();
        return;
    }
    var _drv = mp_scene_driver();
    var _line = (_drv != undefined) ? _drv[$ "current_line"] : undefined;
    if _line != undefined && _line.line_id != _st.line {
        _st.line = _line.line_id; // T2r.gml:590-592
        _st.n += 1;
        // the choice belongs to the line just left, if that one asked (ConversationDriver.gml:56-64)
        mp_emit_event({ k: "iadv", sc: _sc, n: _st.n, p: _st.ask ? _drv.prompt_index_selected : undefined });
        _st.ask = _line.next_line_behavior.type == NextLineBehaviorId.Prompts;
        mp_st_on_line(_sc, _line.line_id);
    }
    mp_st_choice_tick(_sc);
    // after n is current: a step queued for the line just reached must not skip it; a throwing head is dropped, else it throws every frame
    try { mp_scene_drain_adv(); } catch (_e) { array_delete(_st.pend, 0, 1); mp_prog_err("scene_drain", _e); }
}

function mp_intro_on_adv(_ev) {
    try { mp_scene_apply_adv(_ev); } catch (_e) { mp_prog_err("scene_adv", _e); }
}

// Steps of the partner's scene wait here until each one fits (after a reconnect the host's missed steps come in one burst,
// while a box only takes a tap once it has settled): applied at arrival only, all but the first of a burst were lost.
function mp_scene_apply_adv(_ev) {
    var _st = global.mp_scene;
    // a step beyond the queue's reach (or no number: NaN fails both tests) would stay at its head and hold every real step of the scene
    if _st.sc == "" || _ev[$ "sc"] != _st.sc || !is_numeric(_ev[$ "n"]) || !(_ev.n > _st.n && _ev.n <= _st.n + MP_SCENE_PEND_MAX) { return; }
    if array_length(_st.pend) >= MP_SCENE_PEND_MAX { show_debug_message("[MT] scene pend full, step " + string(_ev.n) + " dropped"); return; }
    array_push(_st.pend, _ev);
}

function mp_scene_drain_adv() {
    var _st = global.mp_scene;
    while array_length(_st.pend) > 0 && _st.pend[0].n <= _st.n { array_delete(_st.pend, 0, 1); } // she got there herself
    if array_length(_st.pend) == 0 || _st.pend[0].n != _st.n + 1 { return; }
    if MIST.skip_in_progress || MIST.skip_popup != undefined { return; }
    // the game's own tap rules (TextboxMenu.gml:474-476, 505-520): settled box, not answered yet
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    if _tb == undefined || (_tb.interacted && _tb[$ "mp_locked"] != true) || _tb.chain != undefined { return; }
    var _ev = _st.pend[0];
    if _tb.state == TextboxState.Ask {
        var _p = _ev[$ "p"];
        if !is_numeric(_p) || _p < 0 || _p >= _tb.option_count { array_delete(_st.pend, 0, 1); mp_st_free(_tb); return; }
        var _boxes = [_tb.prompt_one, _tb.prompt_two, _tb.prompt_three];
        var _box = _boxes[_p];
        if !_box.unlocked || _box.soft_locked { array_delete(_st.pend, 0, 1); mp_st_free(_tb); return; }
        _tb.mp_locked = false; // her choice (mp_st_choice_tick held ours)
        _tb.interacted = false;
        _tb.select_prompt_option(_p);
    } else if _tb.state == TextboxState.Say || _tb.state == TextboxState.Info {
        _tb.interact(); // advances even while the text still types (TextboxMenu.gml:1279-1287)
    }
}

function mp_intro_on_skip(_ev) {
    var _st = global.mp_scene;
    if _st.sc != "" && _ev[$ "sc"] == _st.sc && !_st.skipped { _st.want_skip = true; }
}

// ---------------------------------------------------------------- hold (joiner)

function mp_scene_hold_tick() {
    var _st = global.mp_scene;
    var _sc = mp_scene_id();
    if mp_scene_solo(_sc) {
        if _st.hold != undefined { mp_scene_hold_end(); }
        return;
    }
    if _st.hold == undefined {
        if mp_is_host() || _sc == "" { return; }
        var _p = global.mp_partner;
        if _p == undefined || _p[$ "cs"] != _sc { return; }
        mp_scene_hold_begin();
    }
    if _sc != "" {
        if MIST.active_cutscene[$ "mp_held"] != true { mp_scene_hold_copy(); }
        MIST.arbitrary_quest_to_progress = undefined;
        return;
    }
    // after clean-up the next MIST.on_step still runs the scene's quest work (Mist.gml:477-525)
    if MIST.last_cutscene != undefined { MIST.arbitrary_quest_to_progress = undefined; return; }
    mp_scene_hold_end();
}

function mp_scene_hold_begin() {
    var _hp = array_create(NpcId.LEN, 0);
    for (var _i = 0; _i < NpcId.LEN; _i++) { _hp[_i] = NPCS[_i].heart_points; }
    if mp_progress_state().ready { mp_prog_num_tick("g"); mp_prog_num_tick("r"); } // earned before the scene (the night's renown): unsent once the hold is on
    global.mp_scene.hold = { hp0: _hp, hp: {} };
    show_debug_message("[MT] scene " + mp_scene_id() + " runs on both: shared changes come from the host");
}

// The running scene without its quest progress (Mist.gml:495-506); a copy, CUTSCENES itself stays untouched.
function mp_scene_hold_copy() {
    var _c = MIST.active_cutscene;
    var _cp = {};
    var _ks = struct_get_names(_c);
    for (var _k = 0; _k < array_length(_ks); _k++) { _cp[$ _ks[_k]] = _c[$ _ks[_k]]; }
    // A personal quest is outside the shared book, so her scene still advances it.
    if !mp_prog_personal_quest(_c[$ "quest_to_progress"]) { _cp.quest_to_progress = undefined; }
    _cp.mp_held = true;
    MIST.active_cutscene = _cp;
}

// Hearts back to what she had or what the host sent meanwhile (T2 heart points ran in both games,
// T2r.gml:1034-1039); her scene gold stays unsent, the host's next balance replaces it (mp_prog_on_num_balance).
function mp_scene_hold_end() {
    var _h = global.mp_scene.hold;
    global.mp_scene.hold = undefined;
    var _st = mp_progress_state();
    for (var _i = 0; _i < NpcId.LEN && !mp_hearts_own(); _i++) { // own hearts: her scene hearts are hers to keep
        var _want = max(_h.hp0[_i], _h.hp[$ string(_i)] ?? _h.hp0[_i]);
        if NPCS[_i].heart_points != _want { NPCS[_i].heart_points = _want; NPCS[_i].report_hearts(); }
        _st.npcs[$ string(_i)] = json_stringify(mp_prog_npc_data(_i));
    }
    if _st.num.g.last != undefined { _st.num.g.last = ARI.gold; }
    if _st.num.r.last != undefined { _st.num.r.last = ARI.renown; }
    show_debug_message("[MT] scene hold released");
}

// ---------------------------------------------------------------- partner's own scene

// The partner's own wedding, birth or animal judging plays in her game alone (MP_OWN_SCENES: it is hers, her wake-up starts it and her game holds
// the people for it). Scenes are never played next to a player who walks about, so this one stands behind a window with no button
// until the scene ends: the clock stands still for it anyway (mp_clk_hold). It ends with the partner's scene, her leaving or
// dropping, a scene of our own, or when MP_OWN_WAIT_FRAMES of the day are used up; then it does not open again that day.
global.mp_own_wait = global[$ "mp_own_wait"] ?? { p: undefined, f: 0, sc: "", day: -1 };

function mp_own_wait_tick() {
    var _w = global.mp_own_wait;
    var _pa = mp_scene_partner();
    var _sc = (_pa != undefined) ? string(_pa[$ "cs"] ?? "") : "";
    // The budget is per day, not per scene: a partner whose scene state flips would otherwise reopen the window for good.
    if _w.day != CALENDAR.time { _w.day = CALENDAR.time; _w.f = 0; }
    _w.sc = _sc;
    var _on = array_contains(MP_OWN_WAIT_SCENES, _sc) && mt_role() != "off" && instance_exists(obj_ari)
        && mp_scene_id() == "" && _w.f <= MP_OWN_WAIT_FRAMES;
    if _w.p != undefined {
        _w.f += 1;
        if !_on || _w.p.close_requested {
            if !_w.p.close_requested { _w.p.close(); }
            _w.p = undefined;
            show_debug_message("[scene] own-scene wait over (" + _w.sc + ")");
        }
        return;
    }
    if !_on || mp_world_is_busy() || ANCHOR.get_menu(Menu.Popup) != undefined { return; }
    _w.f += 1;
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr("own_wait_title", [mt_partner_name()])), ANCHOR.wrap_for_local(mt_tr("own_wait_body", [mt_partner_name_start()])));
    _p.manual_exit_listening = false; // no Esc and no click away: it closes with the scene
    _p.spawn();
    _w.p = _p;
    show_debug_message("[scene] own-scene wait for " + _sc);
}

// ---------------------------------------------------------------- tick

// Every frame (MpBoot.gml): a line or a skip must not slip between two sync ticks.
function mp_intro_tick() {
    if MIST == undefined { return; }
    try {
        mp_scene_install();
        var _st = global.mp_scene;
        _st.f += 1;
        var _ti = get_timer();
        mp_scene_rearm();
        mp_scene_late_tick();
        mp_scene_go_tick();
        mp_job_done("i_rearm_go", _ti); _ti = get_timer();
        mp_scene_lockstep_tick();
        mp_job_done("i_lockstep", _ti); _ti = get_timer();
        mp_scene_hold_tick();
        mp_own_wait_tick();
        mp_job_done("i_hold", _ti);
    } catch (_e) { mp_prog_err("scene_tick", _e); } // the sync ticks after this one must still run
}
