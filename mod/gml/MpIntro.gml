// Scenes together. Each player watches a scene in their own game; the mod keeps both games in step.
// - Lockstep (any scene both run, from the prologue on): whoever advances a line advances it for both, a choice
//   counts for both, a skip skips both. An event applies only on the same scene, on the line before it (own
//   counter n-1) and while the textbox waits for input; anything else is dropped, no queue. Whoever is behind
//   reads at their own pace and is carried along again once the other one waits.
// - Gate: while the partner is connected, a scene from a trigger object does not start for one player alone. It
//   waits ("Waiting for {}...") with its trigger re-armed, and starts on both once the partner is here. Any other
//   start (quest area, talk, seal, statue) cannot wait safely; it still pulls in the partner when she is here.
// - Hold: on the joiner, a scene the host runs too leaves the shared changes (quest progress, purse, hearts) to
//   the host's copy, which syncs them; doing them twice would count them twice.
// Character creation (between prologue and day_zero) runs outside any scene, so it stays per player.

#macro MP_SOLO_SCENES      ["pet_dream", "pet_arrival", "bathhouse"]  // own pet choice; a paid bath
#macro MP_SCENE_GO_FRAMES  600   // how long a remote start may wait for a menu to close here
#macro MP_SCENE_TOAST_DUCK 600   // the same waiting toast at most every 10 s (InfoToastsMenu.gml:20-25)

function mp_scene_new_state() {
    return {
        f: 0, conn_f: 0, conn: false,
        sc: "", line: undefined, n: 0, ask: false, skipped: false, want_skip: false,
        wait: "", wait_loc: -1,
        go: undefined,
        hold: undefined,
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

// Partner state while the relay reports a peer (checked twice a second, it reads a file).
function mp_scene_partner() {
    var _st = global.mp_scene;
    if _st.f >= _st.conn_f { _st.conn_f = _st.f + 30; _st.conn = mp_partner_connected(); }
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
    show_debug_message("[MOMI-MP] scene gate on (request_scene wrapped)");
}

// Never throws into the game's caller: a failing gate lets the scene start as usual.
function mp_scene_request(_scene) {
    var _gate = "";
    var _q = undefined;
    try {
        _gate = mp_scene_gate(_scene);
        if _gate == "wait" { mp_scene_wait(_scene); return false; }
        if _gate == "go" { _q = mp_scene_quest(_scene); }
    } catch (_e) {
        _gate = "";
        mp_prog_err("scene_gate", _e);
    }
    var _ok = MIST.__mp_request_scene(_scene);
    if _gate == "go" {
        mp_emit_event({ k: "sgo", sc: _scene, q: _q });
        show_debug_message("[MOMI-MP] scene " + _scene + " starts on both");
    }
    return _ok;
}

// "" = start as usual, "go" = start on both (partner is here), "wait" = hold back until the partner comes.
function mp_scene_gate(_sc) {
    if deulo_mp_role() == "off" || MIST.is_running() || !instance_exists(obj_ari) { return ""; } // running: queued chain, both have it
    if array_contains(MP_LOCAL_SCENES, _sc) || array_contains(MP_SOLO_SCENES, _sc) { return ""; }
    var _c = CUTSCENES.get(_sc);
    if _c == undefined || _c.can_repeat || _c.when_sleeping || _c.ends_day { return ""; }
    if _c.trigger != undefined && _c.trigger.manually_activated { return ""; } // festival results: never re-spawned
    if ARI.end_of_day_status != undefined || CURRENT_LOCATION_ID == LocationId.Dungeon { return ""; }
    var _p = mp_scene_partner();
    if _p == undefined { return ""; } // alone: plays as usual
    var _pcs = _p[$ "cs"] ?? "";
    if _p[$ "location_id"] == CURRENT_LOCATION_ID && _p[$ "zz"] != true && (_pcs == "" || _pcs == _sc) { return "go"; }
    // Only a trigger object can wait: a held quest area would freeze the player (AriFsm.gml:157-159 returns
    // every frame it asks), a talk leaves its NPC frozen (T2r.gml:1075-1079), a seal or statue has already paid.
    return mp_scene_trigger_here(_sc) ? "wait" : "";
}

function mp_scene_trigger_here(_sc) {
    var _hit = false;
    with obj_cutscene_trigger { if self.cutscene == _sc { _hit = true; } }
    return _hit;
}

// Quest whose current task starts _sc on entering an area here (obj_ari.gml:1236-1281), or undefined.
function mp_scene_quest(_sc) {
    var _names = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _qd = QUEST_LOG.active.get(_names[_i]);
        var _qt = _qd.quest.tasks.get(_qd.current_stage).query_targets;
        for (var _j = 0; _j < _qt.count(); _j++) {
            var _t = _qt.get(_j);
            if _t.type == QuestQueryType.Cutscene && _t.cutscene == _sc && _t.cutscene_location == CURRENT_LOCATION_ID {
                return _names[_i];
            }
        }
    }
    return undefined;
}

// Blocked: nothing is marked seen (that happens in clean_up_scene, Mist.gml:609-610). The trigger destroys
// itself after asking (obj_cutscene_trigger.gml:22-24); mp_scene_rearm puts it back.
function mp_scene_wait(_sc) {
    var _st = global.mp_scene;
    if _st.wait != _sc || _st.wait_loc != CURRENT_LOCATION_ID {
        _st.wait = _sc;
        _st.wait_loc = CURRENT_LOCATION_ID;
        show_debug_message("[MOMI-MP] scene " + _sc + " waits for the partner");
    }
    if ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        var _name = (global.mp_partner != undefined) ? string(global.mp_partner[$ "name"] ?? "") : "";
        create_notification(ANCHOR.wrap_for_local(deulo_mp_tr("scene_waiting", [_name])), MP_SCENE_TOAST_DUCK);
    }
}

// A held trigger scene is armed again once the player steps out of its area, or at once when the partner is here.
// Leaving the room drops it: the room start spawns the trigger again (Mist.gml:446-455).
function mp_scene_rearm() {
    var _st = global.mp_scene;
    if _st.wait == "" || _st.f % 30 != 0 { return; }
    if !instance_exists(obj_ari) || CURRENT_LOCATION_ID != _st.wait_loc || mp_scene_id() == _st.wait
        || MIST.scene_history.contains(_st.wait) { _st.wait = ""; return; }
    if MIST.is_running() { return; }
    var _tr = CUTSCENES.get(_st.wait).trigger;
    if _tr == undefined || mp_scene_trigger_here(_st.wait) { return; }
    var _b = _tr[$ "bbox"] ?? [0, 0, room_width() div 8, room_height() div 8];
    var _inside = point_in_rectangle(obj_ari.x, obj_ari.y, _b[0] * 8, _b[1] * 8, _b[2] * 8, _b[3] * 8);
    // still inside: only once the partner is here, or gone (then it plays alone)
    if _inside && mp_scene_partner() != undefined && mp_scene_gate(_st.wait) != "go" { return; }
    if MIST.check_cutscene_eligible(_st.wait) { MIST.spawn_trigger(_st.wait); }
}

function mp_intro_on_go(_ev) {
    global.mp_scene.go = { sc: _ev.sc, loc: _ev[$ "loc"], q: _ev[$ "q"], t: MP_SCENE_GO_FRAMES };
}

// The partner started a scene here: start it too, as soon as no menu, talk or room change is in the way.
function mp_scene_go_tick() {
    var _st = global.mp_scene;
    var _g = _st.go;
    if _g == undefined { return; }
    _g.t -= 1;
    if _g.t <= 0 || mp_scene_id() == _g.sc || (instance_exists(obj_ari) && CURRENT_LOCATION_ID != _g.loc) {
        _st.go = undefined;
        return;
    }
    if mp_world_is_busy() || ANCHOR.get_menu(Menu.Textbox) != undefined { return; }
    _st.go = undefined;
    var _c = CUTSCENES.get(_g.sc);
    if _c == undefined || (MIST.scene_history.contains(_g.sc) && !_c.can_repeat) { return; }
    with obj_cutscene_trigger { if self.cutscene == _g.sc { instance_destroy(); } } // would play it again afterwards
    obj_ari.set_idle_simple();
    MIST.__mp_request_scene(_g.sc);
    // a quest-area scene progresses its quest when it ends (obj_ari.gml:1276-1278, Mist.gml:518-523)
    var _q = is_string(_g.q) ? QUEST_LOG.active.get(_g.q) : undefined;
    if _q != undefined && MIST.arbitrary_quest_to_progress == undefined { MIST.arbitrary_quest_to_progress = _q; }
    show_debug_message("[MOMI-MP] scene " + _g.sc + " started with the partner");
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
    if _sc == "" || array_contains(MP_SOLO_SCENES, _sc) { _st.sc = ""; return; }
    if _st.sc != _sc { _st.sc = _sc; _st.line = undefined; _st.n = 0; _st.ask = false; _st.skipped = false; _st.want_skip = false; }
    if MIST.skip_in_progress {
        if !_st.skipped { _st.skipped = true; mp_emit_event({ k: "iskip", sc: _sc }); }
        return;
    }
    if _st.want_skip && mp_scene_can_skip() { _st.skipped = true; skip_current_cutscene(); return; }
    var _drv = mp_scene_driver();
    var _line = (_drv != undefined) ? _drv[$ "current_line"] : undefined;
    if _line == undefined || _line.line_id == _st.line { return; }
    _st.line = _line.line_id; // T2r.gml:590-592
    _st.n += 1;
    // the choice belongs to the line just left, if that one asked (ConversationDriver.gml:56-64)
    mp_emit_event({ k: "iadv", sc: _sc, n: _st.n, p: _st.ask ? _drv.prompt_index_selected : undefined });
    _st.ask = _line.next_line_behavior.type == NextLineBehaviorId.Prompts;
}

function mp_intro_on_adv(_ev) {
    try { mp_scene_apply_adv(_ev); } catch (_e) { mp_prog_err("scene_adv", _e); }
}

function mp_scene_apply_adv(_ev) {
    var _st = global.mp_scene;
    if _st.sc == "" || _ev[$ "sc"] != _st.sc || _ev[$ "n"] != _st.n + 1 { return; }
    if MIST.skip_in_progress || MIST.skip_popup != undefined { return; }
    // the game's own tap rules (TextboxMenu.gml:474-476, 505-520): settled box, not answered yet
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    if _tb == undefined || _tb.interacted || _tb.chain != undefined { return; }
    if _tb.state == TextboxState.Ask {
        var _p = _ev[$ "p"];
        if !is_numeric(_p) || _p < 0 || _p >= _tb.option_count { return; }
        var _boxes = [_tb.prompt_one, _tb.prompt_two, _tb.prompt_three];
        var _box = _boxes[_p];
        if !_box.unlocked || _box.soft_locked { return; }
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
    if _st.hold == undefined {
        if mp_is_host() || _sc == "" || array_contains(MP_SOLO_SCENES, _sc) { return; }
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
    global.mp_scene.hold = { hp0: _hp, hp: {} };
    show_debug_message("[MOMI-MP] scene " + mp_scene_id() + " runs on both: shared changes come from the host");
}

// The running scene without its quest progress (Mist.gml:495-506); a copy, CUTSCENES itself stays untouched.
function mp_scene_hold_copy() {
    var _c = MIST.active_cutscene;
    var _cp = {};
    var _ks = struct_get_names(_c);
    for (var _k = 0; _k < array_length(_ks); _k++) { _cp[$ _ks[_k]] = _c[$ _ks[_k]]; }
    _cp.quest_to_progress = undefined;
    _cp.mp_held = true;
    MIST.active_cutscene = _cp;
}

// Hearts back to what she had or what the host sent meanwhile (T2 heart points ran in both games,
// T2r.gml:1034-1039); her scene gold stays unsent, the host's next balance replaces it (mp_prog_on_num_balance).
function mp_scene_hold_end() {
    var _h = global.mp_scene.hold;
    global.mp_scene.hold = undefined;
    var _st = mp_progress_state();
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _want = max(_h.hp0[_i], _h.hp[$ string(_i)] ?? _h.hp0[_i]);
        if NPCS[_i].heart_points != _want { NPCS[_i].heart_points = _want; NPCS[_i].report_hearts(); }
        _st.npcs[$ string(_i)] = json_stringify(mp_prog_npc_data(_i));
    }
    if _st.num.g.last != undefined { _st.num.g.last = ARI.gold; }
    if _st.num.r.last != undefined { _st.num.r.last = ARI.renown; }
    show_debug_message("[MOMI-MP] scene hold released");
}

// ---------------------------------------------------------------- tick

// Every frame (MpBoot.gml): a line or a skip must not slip between two sync ticks.
function mp_intro_tick() {
    if MIST == undefined { return; }
    try {
        mp_scene_install();
        var _st = global.mp_scene;
        _st.f += 1;
        mp_scene_rearm();
        mp_scene_go_tick();
        mp_scene_lockstep_tick();
        mp_scene_hold_tick();
    } catch (_e) { mp_prog_err("scene_tick", _e); } // the sync ticks after this one must still run
}
