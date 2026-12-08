// Extension PoC, lab 2 (spike/ext-full-a): placeholder figure "Wanderer" + 3-quest story. All texts are placeholders.
//   figure  obj_mp_wanderer (own sprites spr_npc_mt_wanderer_*, portrait spr_portrait_mt_wanderer_neutral), spawned in town on every client, walks between two points by the clock
//   talk    T2 conversation mt_full_talk with 3 answers; the answer is written as the world fact mt_full_choice
//   gift    Throw on the figure: own taste table, once a day, own hearts as the fact mt_full_hearts
//   story   letter mt_full_letter -> q1 (talk) -> scene mt_full_scene (4.8 gate) -> q2 (3 wood) -> q3 (gift) -> reward + fact mt_full_done
#macro MPF_Q1      "mt_full_q1"
#macro MPF_Q2      "mt_full_q2"
#macro MPF_Q3      "mt_full_q3"
#macro MPF_SCENE   "mt_full_scene"
#macro MPF_LETTER  "mt_full_letter"
#macro MPF_NAME    "Wanderer"
#macro MPF_POLL    30
#macro obj_mp_wanderer object("obj_mp_wanderer")

global.mp_extf = global[$ "mp_extf"] ?? { reg: false, f: 0, err: [], hooked: false, labreg: false, sprite: -1, own: false, sprs: {} };

function mp_extf_log(_what, _e = undefined) {
    var _s = "[MT] extf: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined { array_push(global.mp_extf.err, _s); }
}

function mp_extf_fact(_n, _d = 0) { var _v = T2R.read(_n); return (_v == undefined || _v == false) ? _d : _v; }

// After Setup, before any save loads (LoadGame needs the quests by name).
function mp_extf_register() {
    var _x = global.mp_extf;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined { return; }
    _x.reg = true;
    try {
        quest_parse_file(QUESTS, fiddle_get("mt_extf/quests"), QuestCategory.Fetch);
        array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], MPF_Q1, MPF_Q2, MPF_Q3);
        mp_extf_wrap_quests();
        mp_extf_log("quests registered");
    } catch (_e) { mp_extf_log("quests", _e); }
    try {
        var _mist = read_mist_file(MPF_SCENE);
        if _mist == undefined { throw "read_mist_file returned undefined"; }
        var _conv = T2R.exact_gameplay_conversation(MPF_SCENE);
        if _conv == undefined { throw "no conversation " + MPF_SCENE; }
        var _base = CUTSCENES.get("adeline_quest_board"), _c = {}, _n = struct_get_names(_base);
        for (var _i = 0; _i < array_length(_n); _i++) { _c[$ _n[_i]] = _base[$ _n[_i]]; }
        _c.id = MPF_SCENE; _c.mist = _mist; _c.conversation_path = _conv;
        _c.trigger = undefined; _c.quest_to_start = undefined; _c.quest_to_progress = undefined; _c.requires_story_mode = false;
        CUTSCENES.insert(MPF_SCENE, _c);
        mp_extf_log("scene registered");
    } catch (_e) { mp_extf_log("scene", _e); }
    try {
        LETTERS.insert(MPF_LETTER, {
            name: MPF_LETTER, subject: local_wrap("Placeholder: A stranger at the square"), npc_key: "adeline", npc: try_string_to_npc_id("adeline"),
            body_key: local_wrap("Placeholder: Dear Ari, a wanderer has arrived in town. Please go and say hello."),
            can_repeat: false, items: List(), quest_to_start: MPF_Q1, quest_to_progress: undefined,
            requirements: parse_requirements({}),
        });
        mp_extf_log("letter registered");
    } catch (_e) { mp_extf_log("letter", _e); }
}

// Registered at the title event (end of Setup, before any save loads: the first load drops unknown quests/letters); the tick stays as fallback.
mmapi_on("game.title_entered", function(_ctx) { mp_extf_register(); });

// dialogue.speaker filter: the stand-in speaker shows the figure's name (hearts shown from our own fact) while our conversations run.
function mp_extf_speaker(_sp, _ctx) {
    try {
        var _cn = string(_ctx[$ "conversation_name"] ?? "");
        if _sp == undefined || (string_pos("mt_full", _cn) == 0 && !global.mp_extf[$ "in_talk"]) { return undefined; }
        _sp.name_key = function() { return local_wrap(MPF_NAME); };
        var _pt = mp_extf_asset("spr_portrait_mt_wanderer_neutral");
        if _pt != undefined { _sp.portrait_assets = function() { return { sprite: mp_extf_asset("spr_portrait_mt_wanderer_neutral"), override_sound: undefined, baby: undefined, effect: undefined }; }; }
        mp_probe("extf_speaker");
        return _sp;
    } catch (_e) { mp_extf_log("speaker", _e); return undefined; }
}

function mp_extf_hook() {
    var _x = global.mp_extf;
    if _x.hooked { return; }
    _x.hooked = true;
    try { mmapi_filter("dialogue.speaker", mp_extf_speaker); mp_extf_log("speaker hook on"); } catch (_e) { mp_extf_log("hook", _e); }
}

// ---------------------------------------------------------------- the figure

// Own sprites (tools/make_figure_sprites.py, installed by MOMI because their meta names an atlas): idle/walk x south/north/east.
function mp_extf_asset(_name) {
    var _s = undefined;
    try { _s = string_to_asset(_name); } catch (_e) { _s = undefined; }
    return (_s == -1) ? undefined : _s;
}

function mp_extf_sprite(_kind, _dir) {
    var _x = global.mp_extf, _k = _kind + "_" + _dir, _s = _x.sprs[$ _k];
    if _s == undefined {
        _s = mp_extf_asset("spr_npc_mt_wanderer_" + _k);
        _x.own = _s != undefined;
        if _s == undefined { _s = string_to_asset("spr_npc_seridia_priestess_idle_south"); } // stand-in while the own sprites are missing
        _x.sprs[$ _k] = _s;
        if _kind == "walk" && _dir == "east" { _x.sprite = _s; }
    }
    return _s;
}

// Two points in town; position is a pure function of the clock, so both clients see her at the same place.
function mp_extf_points() {
    var _p = trellis_point_location_position("town/aqb_ari_board");
    return { ax: _p.pos.x + 80, ay: _p.pos.y - 20, bx: _p.pos.x + 200, by: _p.pos.y - 20 };
}

function mp_extf_pos(_pts) {
    var _m = (CLOCK.hour() * 60 + CLOCK.minute()) mod 60;
    var _t = abs(_m / 30 - 1);              // 0..1..0 over 60 game minutes
    return { x: lerp(_pts.ax, _pts.bx, _t), y: lerp(_pts.ay, _pts.by, _t), dir: (_m < 30) ? -1 : 1 };
}

function mp_extf_figure_step() {
    if CURRENT_LOCATION_ID != LocationId.Town || instance_number(obj_mp_wanderer) > 0 { return; }
    var _q = mp_extf_pos(mp_extf_points());
    instance_create_layer(_q.x, _q.y, "Instances", obj_mp_wanderer);
    mp_extf_log("figure placed");
}

// ---------------------------------------------------------------- talk, gift, hearts

function mp_extf_hearts_add(_n) {
    var _h = mp_extf_fact("mt_full_hearts") + _n;
    T2R.write("mt_full_hearts", _h);
    return _h;
}

function mp_extf_active_stage_ok(_name) {
    var _a = QUEST_LOG.active.get(_name);
    if _a == undefined { return undefined; }
    var _t = _a.quest.tasks.get(_a.current_stage);
    // M7: the check asserts when a turn-in box of the stage is missing (Requirements.gml:449): look for each box first
    var _bs = mp_prog_stage_boxes(_a, _a.current_stage);
    for (var _b = 0; _b < array_length(_bs); _b++) { if mp_prog_box_node(_bs[_b]) == undefined { return undefined; } }
    return fulfills_all_requirements(_t.requirements, _a.blackboard, QUEST_LOG.blackboard) ? _a : undefined;
}

function mp_extf_progress(_name) {
    var _a = mp_extf_active_stage_ok(_name);
    if _a == undefined { return false; }
    _a.handle_progress_output(_a.progress());
    mp_extf_log("progressed " + _name);
    return true;
}

function mp_extf_conv(_key, _cb = undefined) {
    var _path = T2R.exact_gameplay_conversation(_key);
    if _path == undefined { mp_extf_log("no conversation " + _key); return undefined; }
    global.mp_extf.in_talk = true;
    return play_conversation(NpcId.Adeline, _path, _cb);
}

function mp_extf_talk(_inst = undefined) {
    if !ari_can_talk() { return "cannot"; }
    if _inst != undefined && instance_exists(_inst) { obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, _inst.x, _inst.y)); }
    obj_ari.set_idle_simple();
    var _key = "mt_full_talk";
    if mp_extf_fact("mt_full_done") { _key = "mt_full_done_talk"; }
    else if mp_extf_active_stage_ok(MPF_Q2) != undefined { _key = "mt_full_turn_in"; }
    mp_extf_conv(_key, function(_d) {
        global.mp_extf.in_talk = false;
        var _sel = _d.prompt_index_selected;
        if _d.conversation_name != undefined && _sel != undefined { T2R.write("mt_full_choice", _sel + 1); }
        var _h = mp_extf_hearts_add(1);
        T2R.write("mt_full_talks", mp_extf_fact("mt_full_talks") + 1);
        try { mp_extf_progress(MPF_Q1); mp_extf_progress(MPF_Q2); } catch (_e) { mp_extf_log("progress", _e); }
        try { create_notification(ANCHOR.wrap_for_local("Placeholder: " + MPF_NAME + " hearts " + string(_h))); } catch (_e) { mp_extf_log("notify", _e); }
    });
    return _key;
}

// Own taste table; reaction is a conversation, once a day; the item is taken from the hand like a villager's gift.
function mp_extf_taste(_item_name) {
    if _item_name == "daffodil" { return { pts: 3, conv: "mt_full_gift_loved" }; }
    if _item_name == "basic_wood" { return { pts: 1, conv: "mt_full_gift_liked" }; }
    return { pts: 0, conv: "mt_full_gift_other" };
}

function mp_extf_can_gift() {
    if !ari_can_talk() || mp_extf_fact("mt_full_gift_day", -1) == total_days() { return false; }
    var _h = ARI.held_item();
    return _h != undefined && _h.prototype.giftable;
}

function mp_extf_gift() {
    if !mp_extf_can_gift() { return "no"; }
    var _it = ARI.inventory.slot(ARI.held_item_index).pop();
    var _nm = item_id_to_string(_it.prototype.item_id);
    var _t = mp_extf_taste(_nm);
    T2R.write("mt_full_gift_day", total_days());
    T2R.write("mt_full_gift_last", _nm);
    var _h = mp_extf_hearts_add(_t.pts);
    obj_ari.set_idle_simple();
    mp_extf_conv(_t.conv, function(_d) {
        global.mp_extf.in_talk = false;
        create_notification(ANCHOR.wrap_for_local("Placeholder: " + MPF_NAME + " hearts " + string(mp_extf_fact("mt_full_hearts"))));
        mp_extf_progress(MPF_Q3);
    });
    return { item: _nm, pts: _t.pts, hearts: _h };
}

// ---------------------------------------------------------------- story steps (polled)

function mp_extf_story_step() {
    var _solo_or_host = (mt_role() == "off") || mp_is_host();
    // q1 done, scene not seen: request it through the 4.8 gate (waits for the partner, solo starts at once)
    if QUEST_LOG.completed.contains(MPF_Q1) && !mp_extf_fact("mt_full_scene_seen") && CUTSCENES.contains_key(MPF_SCENE)
        && !MIST.scene_history.contains(MPF_SCENE) && mp_scene_due_find(MPF_SCENE) == undefined && !MIST.is_running()
        && !mp_world_is_busy() && ANCHOR.get_menu(Menu.Textbox) == undefined && ANCHOR.get_menu(Menu.Popup) == undefined
        && obj_ari.fsm.current_state_id() == PlayerState.Default && CURRENT_LOCATION_ID != LocationId.Dungeon {
        obj_ari.set_idle_simple();
        MIST.request_scene(MPF_SCENE);
        mp_extf_log("scene requested");
    }
    // scene seen, q2 not yet: the host starts q2
    if mp_extf_fact("mt_full_scene_seen") && _solo_or_host && !QUEST_LOG.active.contains_key(MPF_Q2) && !QUEST_LOG.completed.contains(MPF_Q2) {
        QUEST_LOG.start(MPF_Q2); create_quest_popup(MPF_Q2);
        mp_extf_log("q2 started");
    }
    // q3 done: the final fact
    if QUEST_LOG.completed.contains(MPF_Q3) && !mp_extf_fact("mt_full_done") && _solo_or_host {
        T2R.write("mt_full_done", true);
        mp_extf_log("done fact written");
    }
}

function mp_extf_tick() {
    mp_extf_register();
    var _x = global.mp_extf;
    if !_x.reg || MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mp_extf_lab_register(); }
    mp_extf_hook();
    if ++_x.f % MPF_POLL != 0 { return; }
    try { mp_extf_figure_step(); mp_extf_story_step(); } catch (_e) { mp_extf_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

function mp_lab_extf(_op = "status") {
    var _x = global.mp_extf, _r = undefined;
    if _op == "q1" { QUEST_LOG.start(MPF_Q1); create_quest_popup(MPF_Q1); }
    try {
    if _op == "mail" { if !ARI.inbox.contains(MPF_LETTER) { ARI.inbox.push_mail(MPF_LETTER); } }
    if _op == "inbox" { ANCHOR.spawn_menu(Menu.Inbox); }
    if _op == "talk" { _r = mp_extf_talk(instance_find(obj_mp_wanderer, 0)); }
    if _op == "gift" { _r = mp_extf_gift(); }
    if _op == "face_off" { _x.face = undefined; }
    if string_copy(_op, 1, 5) == "face_" && _op != "face_off" { _x.face = { kind: string_copy(_op, 6, 4), dir: string_delete(_op, 1, 10) }; } // face_walk_south, face_idle_west, ...
    if _op == "tp" && instance_number(obj_mp_wanderer) > 0 { var _w = instance_find(obj_mp_wanderer, 0); obj_ari.x = _w.x - 28; obj_ari.y = _w.y + 2; obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, _w.x, _w.y)); }
    if _op == "skip" { MIST.scene_history.insert("adeline_quest_board"); }
    if _op == "reset" {
        var _n = [MPF_Q1, MPF_Q2, MPF_Q3];
        for (var _i = 0; _i < 3; _i++) { if QUEST_LOG.active.contains_key(_n[_i]) { QUEST_LOG.active.remove(_n[_i]); } if QUEST_LOG.completed.contains(_n[_i]) { QUEST_LOG.completed.remove(_n[_i]); } }
        if MIST.scene_history.contains(MPF_SCENE) { MIST.scene_history.remove(MPF_SCENE); }
        var _f = ["mt_full_hearts", "mt_full_choice", "mt_full_talks", "mt_full_gift_day", "mt_full_scene_seen", "mt_full_done"];
        for (var _i = 0; _i < array_length(_f); _i++) { T2R.write(_f[_i], false); }
    }
    } catch (_e) { _r = string(_e); }
    var _w2 = (instance_number(obj_mp_wanderer) > 0) ? instance_find(obj_mp_wanderer, 0) : undefined;
    return {
        r: _r, reg: _x.reg, err: _x.err, spr: _x.sprite, own: _x.own, cur: _x[$ "cur"], figs: instance_number(obj_mp_wanderer),
        fx: (_w2 != undefined) ? round(_w2.x) : -1, fy: (_w2 != undefined) ? round(_w2.y) : -1,
        ax: round(obj_ari.x), ay: round(obj_ari.y),
        mail: ARI.inbox.contains(MPF_LETTER), q1: QUEST_LOG.active.contains_key(MPF_Q1), q1n: QUESTS.get(MPF_Q1).tasks.count(), q2n: QUESTS.get(MPF_Q2).tasks.count(), q1s: (QUEST_LOG.active.contains_key(MPF_Q1) ? QUEST_LOG.active.get(MPF_Q1).current_stage : -1), q1d: QUEST_LOG.completed.contains(MPF_Q1),
        q2: QUEST_LOG.active.contains_key(MPF_Q2), q2d: QUEST_LOG.completed.contains(MPF_Q2),
        q3: QUEST_LOG.active.contains_key(MPF_Q3), q3d: QUEST_LOG.completed.contains(MPF_Q3),
        scene: mp_extf_fact("mt_full_scene_seen"), done: mp_extf_fact("mt_full_done"), hearts: mp_extf_fact("mt_full_hearts"),
        choice: mp_extf_fact("mt_full_choice"), gift_day: mp_extf_fact("mt_full_gift_day", -1), day: total_days(),
    };
}

function mp_extf_lab_register() {
    mmapi_debug_register_fn("mp_lab_extf", mp_lab_extf, { description: "extension full PoC: status / q1 / mail / talk / gift / tp / reset" });
}


function mp_extf_wrap_quests() {
    var _ids = [MPF_Q1, MPF_Q2, MPF_Q3];
    for (var _i = 0; _i < 3; _i++) {
        var _q = QUESTS.get(_ids[_i]);
        if _q == undefined { continue; }
        // fiddle merges the mod file twice: arrays come out doubled (1 stage -> 2, 2 rewards -> 4); cut back to the written size
        var _want = [0, 2, 3];
        mp_extf_log(_ids[_i] + " parsed tasks " + string(_q.tasks.count()) + " rewards " + string(_q.reward_list.count()));
        while (_q.tasks.count() > 1) { _q.tasks.remove(_q.tasks.count() - 1); }
        while (_q.reward_list.count() > _want[_i]) { _q.reward_list.remove(_q.reward_list.count() - 1); }
        _q.name = local_wrap(_q.name);
        _q.description = local_wrap(_q.description);
        try {
            for (var _t = 0; _t < _q.tasks.count(); _t++) {
                var _k = _q.tasks.get(_t);
                _k.description = local_wrap(_k.description);
            }
        } catch (_e) { mp_extf_log("wrap tasks", _e); }
    }
}
