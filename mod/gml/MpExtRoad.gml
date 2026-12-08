// Extension PoC, lab 5 (spike/ext-road): a broken road at the west edge of town, repaired by donations. All texts are placeholders.
//   quest   mt_road_q: stage with supplied_items at the town point "north_west_routine_entrance" (the game's own donation box, TurnInBox;
//           the mod already syncs it as p_tib, MpProgress.gml). Letter mt_road_letter starts it.
//   barrier while the quest runs (or is done but the scene not yet seen) and the fact mt_ext_road_fixed is off: boulders in the road,
//           the player is stopped at the rectangle (like MpCollide.gml). The host (or solo) finishes the stage once the box is full.
//   scene   mt_road_scene (4.8 gate: both wait) writes the fact mt_ext_road_fixed; then the barrier is gone and a plank stays.
#macro MPR_Q          "mt_road_q"
#macro MPR_SCENE      "mt_road_scene"
#macro MPR_LETTER     "mt_road_letter"
#macro MPR_FACT       "mt_ext_road_fixed"
#macro MPR_POINT      "town/north_west_routine_entrance"
#macro MPR_NEED_STONE 20
#macro MPR_NEED_WOOD  20
#macro MPR_POLL       15
// Blocked rectangle (town pixels): east of the exit to the Narrows (x about 90), across the road (y about 1015 to 1121).
#macro MPR_X0 104
#macro MPR_X1 120
#macro MPR_Y0 1008
#macro MPR_Y1 1128
#macro obj_mp_roadblock object("obj_mp_roadblock")

global.mp_extr = global[$ "mp_extr"] ?? { reg: false, f: 0, err: [], labreg: false, px: undefined, py: undefined, seen: "", shown: "" };

// The frame tick only runs once a Game exists, i.e. after the first save load of a session, and that load already drops an unknown
// quest or letter (Inbox.gml:139). The title event comes at the end of Setup, before any load: register there (the tick stays as fallback).
mmapi_on("game.title_entered", function(_ctx) { mp_extr_register("title"); });

function mp_extr_log(_what, _e = undefined) {
    var _s = "[MT] extr: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined { array_push(global.mp_extr.err, _s); }
}

function mp_extr_fixed() { var _v = T2R.read(MPR_FACT); return !(_v == undefined || _v == false); }

// The barrier stands from the start of the quest until the scene wrote the fact.
function mp_extr_blocked() {
    return !mp_extr_fixed() && (QUEST_LOG.active.contains_key(MPR_Q) || QUEST_LOG.completed.contains(MPR_Q));
}

// After Setup, before any save loads (LoadGame needs the quest by name).
function mp_extr_register(_how = "tick") {
    var _x = global.mp_extr;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined { return; }
    _x.reg = true; _x.how = _how;
    try {
        quest_parse_file(QUESTS, fiddle_get("mt_road/quests"), QuestCategory.Fetch);
        array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], MPR_Q);
        var _q = QUESTS.get(MPR_Q);
        // fiddle merges the mod file twice (lab 2): the stage array arrives doubled; the quest has one stage
        while (_q.tasks.count() > 1) { _q.tasks.remove(_q.tasks.count() - 1); }
        _q.name = local_wrap(_q.name);
        _q.description = local_wrap(_q.description);
        _q.tasks.get(0).description = local_wrap(_q.tasks.get(0).description);
        mp_extr_log("quest registered");
    } catch (_e) { mp_extr_log("quest", _e); }
    try {
        var _mist = read_mist_file(MPR_SCENE);
        if _mist == undefined { throw "read_mist_file returned undefined"; }
        var _conv = T2R.exact_gameplay_conversation(MPR_SCENE);
        if _conv == undefined { throw "no conversation " + MPR_SCENE; }
        var _base = CUTSCENES.get("adeline_quest_board"), _c = {}, _n = struct_get_names(_base);
        for (var _i = 0; _i < array_length(_n); _i++) { _c[$ _n[_i]] = _base[$ _n[_i]]; }
        _c.id = MPR_SCENE; _c.mist = _mist; _c.conversation_path = _conv;
        _c.trigger = undefined; _c.quest_to_start = undefined; _c.quest_to_progress = undefined; _c.requires_story_mode = false;
        CUTSCENES.insert(MPR_SCENE, _c);
        mp_extr_log("scene registered");
    } catch (_e) { mp_extr_log("scene", _e); }
    try {
        LETTERS.insert(MPR_LETTER, {
            name: MPR_LETTER, subject: local_wrap("Placeholder: The road is broken"), npc_key: "adeline", npc: try_string_to_npc_id("adeline"),
            body_key: local_wrap("Placeholder: Dear Ari, the road west of town has collapsed. Please bring stone and wood to the donation box there."),
            can_repeat: false, items: List(), quest_to_start: MPR_Q, quest_to_progress: undefined,
            requirements: parse_requirements({ world_fact_is: { mt_lab_poc_mail: true } }),  // lab only: never true in a real game
        });
        mp_extr_log("letter registered");
    } catch (_e) { mp_extr_log("letter", _e); }
}

// The donation box the game wrote for the stage (undefined while the quest does not run or the grid is not loaded).
function mp_extr_box() {
    var _p = trellis_point_location_position(MPR_POINT);
    return mp_prog_box_node({ loc: _p.location_id, cx: _p.pos.x div 8, cy: _p.pos.y div 8 });
}

function mp_extr_counts() {
    var _b = mp_extr_box();
    if _b == undefined { return undefined; }
    return { stone: _b.node.inventory.item_id_quantity(ItemId.OreStone), wood: _b.node.inventory.item_id_quantity(ItemId.BasicWood) };
}

// ---------------------------------------------------------------- the barrier

function mp_extr_inside(_x, _y) { return _x > MPR_X0 - 6 && _x < MPR_X1 + 6 && _y > MPR_Y0 && _y < MPR_Y1; }

// Every frame: a step into the rectangle is undone per axis (the player slides along it); a placement inside is pushed out east.
function mp_extr_collide() {
    var _x = global.mp_extr;
    var _nx = obj_ari.x, _ny = obj_ari.y, _px = _x.px, _py = _x.py;
    _x.px = _nx; _x.py = _ny;
    if CURRENT_LOCATION_ID != LocationId.Town || !mp_extr_blocked() { _x.px = undefined; return; }
    if MIST.is_running() || TAXI.is_traveling() || !mp_extr_inside(_nx, _ny) { return; }
    if _px == undefined || mp_extr_inside(_px, _py) { obj_ari.x = MPR_X1 + 8; _x.px = obj_ari.x; return; }
    if !mp_extr_inside(_px, _ny) { obj_ari.x = _px; }
    else if !mp_extr_inside(_nx, _py) { obj_ari.y = _py; }
    else { obj_ari.x = _px; obj_ari.y = _py; }
    _x.px = obj_ari.x; _x.py = obj_ari.y;
}

// Wanted scenery: boulders and a stump while blocked, one plank after the repair (placeholder for "road open").
function mp_extr_scenery_want() {
    if mp_extr_blocked() {
        return [["spr_rock_boulder_spring", 112, 1040], ["spr_rock_boulder_spring", 112, 1092], ["spr_farm_stump_big_spring", 112, 1124]];
    }
    if mp_extr_fixed() { return [["spr_prop_lumber_plank_horizontal_medium_spring", 112, 1068]]; }
    return [];
}

function mp_extr_scenery() {
    var _x = global.mp_extr;
    if CURRENT_LOCATION_ID != LocationId.Town { _x.shown = ""; return; }
    var _want = mp_extr_scenery_want();
    var _sig = string(array_length(_want)) + ":" + string(instance_number(obj_mp_roadblock));
    if _x.shown == _sig && instance_number(obj_mp_roadblock) == array_length(_want) { return; }
    with obj_mp_roadblock { instance_destroy(); }
    for (var _i = 0; _i < array_length(_want); _i++) {
        var _s = -1;
        try { _s = string_to_asset(_want[_i][0]); } catch (_e) { _s = -1; mp_extr_log("sprite " + _want[_i][0], _e); }
        var _o = instance_create_layer(_want[_i][1], _want[_i][2], "Instances", obj_mp_roadblock);
        if _s != -1 && _s != undefined { _o.sprite_index = _s; }
    }
    _x.shown = string(array_length(_want)) + ":" + string(array_length(_want));
    mp_extr_log("scenery " + string(array_length(_want)));
}

// ---------------------------------------------------------------- story steps (polled)

function mp_extr_step() {
    var _x = global.mp_extr;
    var _solo_or_host = (mt_role() == "off") || mp_is_host();
    // the box is full: the host (or solo) turns the stage in; the game takes the items out and removes the box (the mod syncs both)
    if _solo_or_host && QUEST_LOG.active.contains_key(MPR_Q) && mp_extr_box() != undefined && mp_extf_active_stage_ok(MPR_Q) != undefined {
        mp_extf_progress(MPR_Q);
    }
    // quest done, fact not yet: every client asks for the scene, the 4.8 gate lets them wait for each other
    if QUEST_LOG.completed.contains(MPR_Q) && !mp_extr_fixed() && CUTSCENES.contains_key(MPR_SCENE)
        && !MIST.scene_history.contains(MPR_SCENE) && mp_scene_due_find(MPR_SCENE) == undefined && !MIST.is_running()
        && !mp_world_is_busy() && ANCHOR.get_menu(Menu.Textbox) == undefined && ANCHOR.get_menu(Menu.Popup) == undefined
        && obj_ari.fsm.current_state_id() == PlayerState.Default && CURRENT_LOCATION_ID != LocationId.Dungeon {
        obj_ari.set_idle_simple();
        MIST.request_scene(MPR_SCENE);
        mp_extr_log("scene requested");
    }
    // progress display: a toast whenever the box content changes (the box syncs, so both players see the same numbers)
    var _c = mp_extr_counts();
    if _c != undefined {
        var _sig = string(_c.stone) + "/" + string(_c.wood);
        if _x.seen != _sig {
            if _x.seen != "" { create_notification(ANCHOR.wrap_for_local("Placeholder: Road repair, stone " + string(_c.stone) + "/" + string(MPR_NEED_STONE) + ", wood " + string(_c.wood) + "/" + string(MPR_NEED_WOOD))); }
            _x.seen = _sig;
        }
    } else { _x.seen = ""; }
}

function mp_extr_tick() {
    mp_extr_register();
    var _x = global.mp_extr;
    if !_x.reg || MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mmapi_debug_register_fn("mp_lab_road", mp_lab_road, { description: "extension road PoC: status / mail / q / add / dep / tp / reset" }); }
    try { mp_extr_collide(); } catch (_e) { mp_extr_log("collide", _e); }
    if ++_x.f % MPR_POLL != 0 { return; }
    try { mp_extr_scenery(); mp_extr_step(); } catch (_e) { mp_extr_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

function mp_lab_road(_op = "status", _a = "", _n = 0) {
    var _r = undefined;
    try {
        if _op == "tp" { var _c = string_split(_a, ","); obj_ari.x = real(_c[0]); obj_ari.y = real(_c[1]); }
        if _op == "mail" { if !ARI.inbox.contains(MPR_LETTER) { ARI.inbox.push_mail(MPR_LETTER); } }
        if _op == "q" { QUEST_LOG.start(MPR_Q); create_quest_popup(MPR_Q); }
        if _op == "add" { ARI.inventory.add(string_to_item_id(_a), _n); }                       // _a item name, _n count
        if _op == "dep" {                                                                       // deposit like the donation menu: bag to box
            var _b = mp_extr_box();
            if _b == undefined { _r = "no box"; } else {
                var _id = string_to_item_id(_a), _have = ARI.inventory.item_id_quantity(_id), _k = min(_have, _n);
                ARI.inventory.remove(_id, _k); _b.node.inventory.add(_id, _k); _r = _k;
            }
        }
        if _op == "reset" {
            if QUEST_LOG.active.contains_key(MPR_Q) {
                var _bx = mp_extr_box();
                if _bx != undefined { erase_object_node(_bx.grid, _bx.ni); }
                QUEST_LOG.active.remove(MPR_Q);
            }
            if QUEST_LOG.completed.contains(MPR_Q) { QUEST_LOG.completed.remove(MPR_Q); }
            if MIST.scene_history.contains(MPR_SCENE) { MIST.scene_history.remove(MPR_SCENE); }
            T2R.write(MPR_FACT, false);
        }
        if _op == "k1" {                                                                        // _a "loc/point": same place on both games? (H3)
            var _lp = trellis_point_location_position(_a == "" ? "zz_mt_area/mt_area_point" : _a);
            _r = [string(_lp.location_id), _lp.pos.x, _lp.pos.y, _lp.pos.x div 8, _lp.pos.y div 8];
        }
        if _op == "free" {                                                                      // M7: is the box point a forage spot or occupied?
            var _bp = trellis_point_location_position(MPR_POINT), _cand = FORAGEABLES.candidate_positions[_bp.location_id], _hit = false;
            var _cx = _bp.pos.x div 8, _cy = _bp.pos.y div 8;
            for (var _i = 0; _cand != undefined && _i < _cand.count(); _i++) { var _q = _cand.get(_i); if _q.x == _cx && _q.y == _cy { _hit = true; } }
            var _g = GRIDS[_bp.location_id], _ni = (_g == undefined) ? undefined : _g.try_node_index_for_cell(_cx, _cy);
            _r = { cell: [_cx, _cy], forage_spot: _hit, ncand: (_cand == undefined) ? -1 : _cand.count(), node: (_ni == undefined) ? "none" : string(_g.node_object_id[_ni]) };
        }
        if _op == "rect" { _r = [sprite_get_xoffset(string_to_asset("spr_rock_boulder_spring")), sprite_get_yoffset(string_to_asset("spr_rock_boulder_spring")), sprite_get_width(string_to_asset("spr_rock_boulder_spring")), sprite_get_height(string_to_asset("spr_rock_boulder_spring"))]; }
    } catch (_e) { _r = string(_e); }
    var _c2 = mp_extr_counts();
    return {
        r: _r, loc: CURRENT_LOCATION_ID, ax: round(obj_ari.x), ay: round(obj_ari.y), err: global.mp_extr.err, reg: global.mp_extr.reg, how: global.mp_extr[$ "how"],
        mail: ARI.inbox.contains(MPR_LETTER), qa: QUEST_LOG.active.contains_key(MPR_Q), qd: QUEST_LOG.completed.contains(MPR_Q),
        fixed: mp_extr_fixed(), blocked: mp_extr_blocked(), objs: instance_number(obj_mp_roadblock),
        box: (_c2 == undefined) ? "none" : string(_c2.stone) + "/" + string(_c2.wood),
        scene: MIST.scene_history.contains(MPR_SCENE), day: total_days(), gold: ARI.get_gold(),
        bag: string(ARI.inventory.item_id_quantity(ItemId.OreStone)) + "/" + string(ARI.inventory.item_id_quantity(ItemId.BasicWood)),
    };
}
