// Extension slice 1, package AP1: the road to the example village zz_mt_dorf. All texts are placeholders.
//   gate    obj_mp_dorf_gate in town: planks and a message while closed, a moon gate + the game's obj_roomtransition once open.
//           Visible as soon as both games carry the same extension (mp_extd_compat); open once the fact mt_s1_gate_open is set.
//   letter  mt_s1_letter, 3 days after "Repair the Bridge" (the game's own letter comes after 2: letters.toml), starts the quest.
//   quest   mt_s1_road (fiddle/mt_s1/quests.toml): stage 1 scene mt_s1_gate in town (game query), stage 2 donation box at the point
//           zz_mt_dorf/mt_road_box (game writes TurnInBox, the mod syncs it as p_tib), turned in by talking to the foreman.
//   scene   mt_s1_gate writes mt_s1_gate_open; mt_s1_repair (clone of repair_the_bridge_pt_2, refreshes_room_layers) writes
//           mt_s1_road_fixed, then fiddle/world_mod.toml [zz_mt_road] swaps the landslide for dirt and opens the collision.
#macro MPD_Q          "mt_s1_road"
#macro MPD_SCENE_GATE "mt_s1_gate"
#macro MPD_SCENE_FIX  "mt_s1_repair"
#macro MPD_LETTER     "mt_s1_letter"
#macro MPD_FACT_GATE  "mt_s1_gate_open"
#macro MPD_FACT_FIXED "mt_s1_road_fixed"
#macro MPD_LOC        "zz_mt_dorf"
#macro MPD_BOX        "zz_mt_dorf/mt_road_box"
#macro MPD_FOREMAN    "zz_mt_dorf/figur_bauleiterin_baustelle"
#macro MPD_GATE_PT    "town/north_west_routine_entrance"   // gate position: from this town point, px (tuned in the lab)
#macro MPD_GATE_DX    0
#macro MPD_GATE_DY    -40
#macro MPD_TR_W       2    // transition size in 16-px steps
#macro MPD_TR_H       2
#macro MPD_NEED_STONE 20
#macro MPD_NEED_WOOD  20
#macro MPD_STAGES     2
#macro MPD_POLL       15
#macro obj_mp_dorf_gate object("obj_mp_dorf_gate")
#macro obj_mp_foreman   object("obj_mp_foreman")

global.mp_extd = global[$ "mp_extd"] ?? { reg: false, f: 0, err: [], labreg: false, tr: undefined, dx: MPD_GATE_DX, dy: MPD_GATE_DY, seen: "", key: "", hooked: false };

mmapi_on("game.title_entered", function(_ctx) { mp_extd_register(); });

function mp_extd_log(_what, _e = undefined) {
    var _s = "[MT] extd: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_extd.err) < 6 { array_push(global.mp_extd.err, _s); }
}

function mp_extd_fact(_n) { return T2R.read(_n) == true; }
function mp_extd_fixed() { return mp_extd_fact(MPD_FACT_FIXED); }

// The switch is on (MpExt.gml) and both games carry the same extension (solo: yes). A linked partner with another ext is no partner (mp_ext_partner_ok).
function mp_extd_compat() {
    if !mp_ext_on() || mp_ext_id() == "" { return false; }
    if mt_role() == "off" || !mp_partner_connected() { return true; }
    return is_struct(global.mp_partner) && string(global.mp_partner[$ "ext"] ?? "") == mp_ext_id();
}
function mp_extd_open() { return mp_extd_compat() && mp_extd_fact(MPD_FACT_GATE); }

// Placeholder texts for the keys of the gate and the foreman (mt_local_missing asks, MpMenu.gml).
function mp_extd_text(_key) {
    switch (_key) {
        case "misc_local/mt_s1_gate_use": return "Gate (placeholder)";
    }
    return undefined;
}

// ---------------------------------------------------------------- registration

// A copy of a game cutscene under a new id, with our script and conversation. Keeps the game's other fields (has_conversation, ...).
function mp_extd_clone_scene(_id, _base_id, _end_position, _refresh) {
    var _mist = read_mist_file(_id);
    if _mist == undefined { throw "read_mist_file returned undefined " + _id; }
    var _conv = T2R.exact_gameplay_conversation(_id);
    if _conv == undefined { throw "no conversation " + _id; }
    var _base = CUTSCENES.get(_base_id), _c = {}, _n = struct_get_names(_base);
    for (var _i = 0; _i < array_length(_n); _i++) { _c[$ _n[_i]] = _base[$ _n[_i]]; }
    _c.id = _id; _c.mist = _mist; _c.conversation_path = _conv;
    _c.trigger = undefined; _c.quest_to_start = undefined; _c.quest_to_progress = undefined; _c.requires_story_mode = false;
    _c.end_position = _end_position; _c.refreshes_room_layers = _refresh;
    CUTSCENES.insert(_id, _c);
}

// After Setup, before any save loads (LoadGame needs the quest by name). Scenes first: the quest query names the scene.
function mp_extd_register() {
    var _x = global.mp_extd;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined || !mp_ext_pkg() { return; }
    _x.reg = true;
    try { mp_extd_clone_scene(MPD_SCENE_GATE, "adeline_quest_board", undefined, false); mp_extd_log("scene gate registered"); } catch (_e) { mp_extd_log("scene gate", _e); }
    try { mp_extd_clone_scene(MPD_SCENE_FIX, "repair_the_bridge_pt_2", MPD_LOC + "/szene_repair_end", true); mp_extd_log("scene repair registered"); } catch (_e) { mp_extd_log("scene repair", _e); }
    try {
        quest_parse_file(QUESTS, fiddle_get("mt_s1/quests"), QuestCategory.Fetch);
        array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], MPD_Q);
        var _q = QUESTS.get(MPD_Q);
        // fiddle merges the mod file twice (lab 2): arrays arrive doubled; the quest has MPD_STAGES stages and one reward
        while (_q.tasks.count() > MPD_STAGES) { _q.tasks.remove(_q.tasks.count() - 1); }
        while (_q.reward_list.count() > 1) { _q.reward_list.remove(_q.reward_list.count() - 1); }
        _q.name = local_wrap(_q.name);
        _q.description = local_wrap(_q.description);
        for (var _i = 0; _i < _q.tasks.count(); _i++) { _q.tasks.get(_i).description = local_wrap(_q.tasks.get(_i).description); }
        mp_extd_log("quest registered");
    } catch (_e) { mp_extd_log("quest", _e); }
    try {
        LETTERS.insert(MPD_LETTER, {
            name: MPD_LETTER, subject: local_wrap("Placeholder: An old road"), npc_key: "adeline", npc: try_string_to_npc_id("adeline"),
            body_key: local_wrap("Placeholder: Dear [Ari], I found an old road out of town, closed for years. Meet me at the gate at the edge of town."),
            can_repeat: false, items: List(), quest_to_start: MPD_Q, quest_to_progress: undefined,
            requirements: parse_requirements({ completed_quest: { quest: "repair_the_bridge", days_after: 3 }, world_fact_is: { mt_ext_on: true } }),
        });
        mp_extd_log("letter registered");
    } catch (_e) { mp_extd_log("letter", _e); }
    mmapi_on("game.room_changed", mp_extd_on_room);
    if !_x.hooked { _x.hooked = true; try { mmapi_filter("dialogue.speaker", mp_extd_speaker); } catch (_e) { mp_extd_log("speaker hook", _e); } }
}

// The foreman's conversations show the foreman's name (portrait stays the stand-in speaker's).
function mp_extd_speaker(_sp, _ctx) {
    try {
        if _sp == undefined || string_pos("mt_s1_foreman", string(_ctx[$ "conversation_name"] ?? "")) == 0 { return undefined; }
        _sp.name_key = function() { return local_wrap("Foreman"); };
        return _sp;
    } catch (_e) { mp_extd_log("speaker", _e); return undefined; }
}

// ---------------------------------------------------------------- the donation box (the game writes it at the start of stage 2)

function mp_extd_box() {
    var _p = trellis_point_location_position(MPD_BOX);
    return mp_prog_box_node({ loc: _p.location_id, cx: _p.pos.x div 8, cy: _p.pos.y div 8 });
}

function mp_extd_counts() {
    var _b = mp_extd_box();
    if _b == undefined { return undefined; }
    return { stone: _b.node.inventory.item_id_quantity(ItemId.OreStone), wood: _b.node.inventory.item_id_quantity(ItemId.BasicWood) };
}

// ---------------------------------------------------------------- the gate in town

function mp_extd_gate_make() {
    var _x = global.mp_extd, _p = trellis_point_location_position(MPD_GATE_PT);
    var _gx = _p.pos.x + _x.dx, _gy = _p.pos.y + _x.dy;
    instance_create_layer(_gx, _gy, "Instances", obj_mp_dorf_gate);
    mp_extd_log("gate placed " + string(_gx) + "," + string(_gy));
}

// The transition exists only while the gate is open; walking into it or using the gate leads to the village.
function mp_extd_tr_make() {
    var _g = obj_mp_dorf_gate;
    global.mp_extd.tr = instance_create_layer(_g.x - MPD_TR_W * 8, _g.y - MPD_TR_H * 8, "Instances", object("obj_roomtransition"),
        { destination_id: MPD_LOC, player_direction: DirectionAngle.Right, image_xscale: MPD_TR_W, image_yscale: MPD_TR_H });
}

function mp_extd_tr_ok() { var _t = global.mp_extd.tr; return _t != undefined && instance_exists(_t); }

function mp_extd_gate_step() {
    if CURRENT_LOCATION_ID != LocationId.Town { return; }
    var _x = global.mp_extd, _have = instance_number(obj_mp_dorf_gate) > 0, _vis = mp_extd_compat(), _open = mp_extd_open();
    if _vis && !_have { mp_extd_gate_make(); _have = true; }
    if !_vis && _have { instance_destroy(obj_mp_dorf_gate); _have = false; }
    if !_have { if mp_extd_tr_ok() { instance_destroy(_x.tr); } return; }
    var _g = obj_mp_dorf_gate, _want = _open ? spr_decor_moon_gate_v1_spring : string_to_asset("spr_prop_lumber_plank_horizontal_medium_spring");
    if _g.sprite_index != _want { _g.sprite_index = _want; }
    if _open && !mp_extd_tr_ok() { mp_extd_tr_make(); }
    if !_open && mp_extd_tr_ok() { instance_destroy(_x.tr); mp_extd_log("transition removed"); }
}

function mp_extd_gate_use() {
    if mp_extd_open() { if mp_extd_tr_ok() { global.mp_extd.tr.transition(); } return; }
    create_notification(ANCHOR.wrap_for_local("Placeholder: The road is closed. Planks block the gate."));
}

// game.room_changed comes after the game placed the arrival; coming back from the village the player is put one step east of the transition.
function mp_extd_on_room(_ctx) {
    try {
        if CURRENT_LOCATION_ID != LocationId.Town || !mp_extd_compat() { return; }
        if instance_number(obj_mp_dorf_gate) == 0 { mp_extd_gate_make(); }
        if mp_extd_open() && !mp_extd_tr_ok() { mp_extd_tr_make(); }
        if TAXI.location_last == string_to_location_id(MPD_LOC) && mp_extd_tr_ok() && instance_exists(obj_ari) {
            var _t = global.mp_extd.tr;
            TAXI.place_player_in_room(Vec2(_t.bbox_right + 12, (_t.bbox_top + _t.bbox_bottom) / 2), DirectionAngle.Right);
        }
    } catch (_e) { mp_extd_log("room", _e); }
}

// ---------------------------------------------------------------- the foreman at the landslide

function mp_extd_foreman_sprite() { return string_to_asset("spr_npc_seridia_priestess_idle_south"); } // stand-in until AP2/AP7 give her own look

function mp_extd_foreman_step() {
    if CURRENT_LOCATION_ID != string_to_location_id(MPD_LOC) { return; }
    if instance_number(obj_mp_foreman) > 0 { return; }
    var _p = trellis_point_location_position(MPD_FOREMAN);
    instance_create_layer(_p.pos.x, _p.pos.y, "Instances", obj_mp_foreman);
    mp_extd_log("foreman placed");
}

// Talking is also how the stage is turned in: box full -> the game takes the material out of the box (the mod syncs it) and the quest ends.
function mp_extd_talk(_inst) {
    if !ari_can_talk() { return; }
    if _inst != undefined && instance_exists(_inst) { obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, _inst.x, _inst.y)); }
    obj_ari.set_idle_simple();
    var _key = "mt_s1_foreman_closed";
    if mp_extd_fixed() || QUEST_LOG.completed.contains(MPD_Q) { _key = "mt_s1_foreman_idle"; }
    else if QUEST_LOG.active.contains_key(MPD_Q) { _key = (mp_ext_stage_ok(MPD_Q) != undefined) ? "mt_s1_foreman_done" : "mt_s1_foreman_wait"; }
    var _path = T2R.exact_gameplay_conversation(_key);
    if _path == undefined { mp_extd_log("no conversation " + _key); return; }
    global.mp_extd.key = _key;
    play_conversation(NpcId.Adeline, _path, function(_d) {
        try { if global.mp_extd.key == "mt_s1_foreman_done" { mp_ext_progress(MPD_Q); } } catch (_e) { mp_extd_log("progress", _e); }
    });
}

// ---------------------------------------------------------------- story steps (polled)

function mp_extd_step() {
    var _x = global.mp_extd;
    // quest done, fact not yet: every client asks for the scene, the 4.8 gate lets them wait for each other
    if QUEST_LOG.completed.contains(MPD_Q) && !mp_extd_fixed() && CUTSCENES.contains_key(MPD_SCENE_FIX)
        && !MIST.scene_history.contains(MPD_SCENE_FIX) && mp_scene_due_find(MPD_SCENE_FIX) == undefined && !MIST.is_running()
        && !mp_world_is_busy() && ANCHOR.get_menu(Menu.Textbox) == undefined && ANCHOR.get_menu(Menu.Popup) == undefined
        && obj_ari.fsm.current_state_id() == PlayerState.Default && CURRENT_LOCATION_ID != LocationId.Dungeon {
        obj_ari.set_idle_simple();
        MIST.request_scene(MPD_SCENE_FIX);
        mp_extd_log("scene requested");
    }
    // progress display: a toast whenever the box content changes (the box syncs, so both players see the same numbers)
    var _c = mp_extd_counts();
    if _c != undefined {
        var _sig = string(_c.stone) + "/" + string(_c.wood);
        if _x.seen != _sig {
            if _x.seen != "" { create_notification(ANCHOR.wrap_for_local("Placeholder: Road repair, stone " + string(_c.stone) + "/" + string(MPD_NEED_STONE) + ", wood " + string(_c.wood) + "/" + string(MPD_NEED_WOOD))); }
            _x.seen = _sig;
        }
    } else { _x.seen = ""; }
}

function mp_extd_tick() {
    mp_extd_register();
    var _x = global.mp_extd;
    if !_x.reg || MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mmapi_debug_register_fn("mp_lab_dorf", mp_lab_dorf, { description: "slice 1 AP1 village road: status / bridge / mail / q / tp / add / dep / box / gate / scene / reset" }); }
    if ++_x.f % MPD_POLL != 0 { return; }
    try { mp_extd_gate_step(); if mp_ext_on() { mp_extd_foreman_step(); mp_extd_step(); } } catch (_e) { mp_extd_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

function mp_lab_dorf(_op = "status", _a = "", _n = 0) {
    var _r = undefined;
    try {
        if _op == "tp" { var _c = string_split(_a, ","); obj_ari.x = real(_c[0]); obj_ari.y = real(_c[1]); }
        if _op == "bridge" {                                   // "Repair the Bridge" done 4 days ago (letter needs 3)
            if !QUEST_LOG.completed.contains("repair_the_bridge") { QUEST_LOG.completed.insert("repair_the_bridge"); }
            QUEST_LOG.completion_timestamps.insert("repair_the_bridge", CALENDAR.time - 4 * 86400);
        }
        if _op == "mail" { ARI.inbox.on_new_day(); }
        if _op == "pushmail" { if !ARI.inbox.contains(MPD_LETTER) { ARI.inbox.push_mail(MPD_LETTER); } }
        if _op == "inbox" { ANCHOR.spawn_menu(Menu.Inbox); }              // same menu the mailbox opens (Interact.gml:279)
        if _op == "q" { QUEST_LOG.start(MPD_Q); create_quest_popup(MPD_Q); }
        if _op == "add" { ARI.inventory.add(string_to_item_id(_a), _n); }
        if _op == "dep" {                                       // deposit like the donation menu: bag to box
            var _b = mp_extd_box();
            if _b == undefined { _r = "no box"; } else {
                var _id = string_to_item_id(_a), _k = min(ARI.inventory.item_id_quantity(_id), _n);
                ARI.inventory.remove(_id, _k); _b.node.inventory.add(_id, _k); _r = _k;
            }
        }
        if _op == "gate" {                                      // _a "dx,dy": move the gate, rebuilt at the next poll
            var _d = string_split(_a, ",");
            global.mp_extd.dx = real(_d[0]); global.mp_extd.dy = real(_d[1]);
            if mp_extd_tr_ok() { instance_destroy(global.mp_extd.tr); }
            instance_destroy(obj_mp_dorf_gate);
        }
        if _op == "fact" { T2R.write(_a, _n == 1); }
        if _op == "scene" {                                     // same guards as mp_extd_step: a scene forced into an open conversation crashes the driver
            if ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined || obj_ari.fsm.current_state_id() != PlayerState.Default { _r = "scene refused: conversation or menu open"; }
            else { MIST.request_scene(_a == "gate" ? MPD_SCENE_GATE : MPD_SCENE_FIX); }
        }
        if _op == "reset" {
            if QUEST_LOG.active.contains_key(MPD_Q) {
                var _bx = mp_extd_box();
                if _bx != undefined { erase_object_node(_bx.grid, _bx.ni); }
                QUEST_LOG.active.remove(MPD_Q);
            }
            if QUEST_LOG.completed.contains(MPD_Q) { QUEST_LOG.completed.remove(MPD_Q); }
            var _sc = [MPD_SCENE_GATE, MPD_SCENE_FIX];
            for (var _i = 0; _i < 2; _i++) { if MIST.scene_history.contains(_sc[_i]) { MIST.scene_history.remove(_sc[_i]); } }
            T2R.write(MPD_FACT_GATE, false); T2R.write(MPD_FACT_FIXED, false);
        }
        if _op == "k1" {                                        // _a "loc/point": same place on both games? (H3)
            var _lp = trellis_point_location_position(_a == "" ? MPD_BOX : _a);
            _r = [string(_lp.location_id), _lp.pos.x, _lp.pos.y, _lp.pos.x div 8, _lp.pos.y div 8];
        }
    } catch (_e) { _r = string(_e); }
    var _cn = undefined, _q = QUESTS.contains_key(MPD_Q) ? QUESTS.get(MPD_Q) : undefined, _qa = QUEST_LOG.active.get(MPD_Q);
    try { _cn = mp_extd_counts(); } catch (_e2) { _cn = undefined; }
    return {
        r: _r, renown: ARI.renown, loc: CURRENT_LOCATION_ID, ax: round(obj_ari.x), ay: round(obj_ari.y), err: global.mp_extd.err, reg: global.mp_extd.reg,
        letter: LETTERS.contains_key(MPD_LETTER), mail: ARI.inbox.contains(MPD_LETTER),
        qreg: _q != undefined, tasks: (_q != undefined) ? _q.tasks.count() : -1, rewards: (_q != undefined) ? _q.reward_list.count() : -1,
        qa: _qa != undefined, stage: (_qa != undefined) ? _qa.current_stage : -1, qd: QUEST_LOG.completed.contains(MPD_Q),
        scenes: [CUTSCENES.contains_key(MPD_SCENE_GATE), CUTSCENES.contains_key(MPD_SCENE_FIX)],
        seen: [MIST.scene_history.contains(MPD_SCENE_GATE), MIST.scene_history.contains(MPD_SCENE_FIX)],
        gate_open: mp_extd_fact(MPD_FACT_GATE), fixed: mp_extd_fixed(), compat: mp_extd_compat(),
        gate: instance_number(obj_mp_dorf_gate), gate_at: (instance_number(obj_mp_dorf_gate) > 0) ? [obj_mp_dorf_gate.x, obj_mp_dorf_gate.y] : [-1, -1],
        tr: mp_extd_tr_ok(), foreman: instance_number(obj_mp_foreman),
        box: (_cn == undefined) ? "none" : string(_cn.stone) + "/" + string(_cn.wood),
        bag: string(ARI.inventory.item_id_quantity(ItemId.OreStone)) + "/" + string(ARI.inventory.item_id_quantity(ItemId.BasicWood)),
        day: total_days(), gold: ARI.get_gold(),
    };
}
