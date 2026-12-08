// Extension PoC (spike/ext-unlock): one quest unlocks the extension. Placeholder texts only.
//   quest   mt_ext_poc_unlock (data: fiddle/mt_ext/quests.toml) put into QUESTS at runtime with the game's own parser
//   letter  mt_ext_poc_letter inserted into LETTERS: a morning letter starts the quest like a vanilla letter
//   scene   mp_ext_unlock (mist_scripts/, t2/) cloned from a vanilla CUTSCENES entry, requested through the 4.8 gate
//   fact    mt_ext_unlocked, set by the scene; synced as any world fact
//   ext     "slice1:<LocationId.LEN>" in the state next to mver: capability and size of the location list. A partner with another
//           value is not played with (mp_ext_partner_ok), so no event ever names a location the other game numbers differently.
//   area    zz_mt_area (momi/locations + tiled/rooms): sorts last in LocationId, so no vanilla location number moves
//   way     obj_mp_ext_gate in town (a gate sprite + the game's own obj_roomtransition pair with the area's door), only while open
#macro MP_EXT_ID     "slice1"
#macro MP_EXT_AREA   "zz_mt_area"
#macro MP_EXT_HOME   "zz_mt_dorf"   // slice 1 AP7: the village holds the figures, stands and world spots (the test area keeps the PoC)
#macro MP_EXT_QUEST  "mt_ext_poc_unlock"
#macro MP_EXT_SCENE  "mp_ext_unlock"
#macro MP_EXT_FACT   "mt_ext_unlocked"
#macro MP_EXT_LETTER "mt_ext_poc_letter"
#macro MP_EXT_NONE   "-"   // "noted" before any mismatch toast; a partner without the field reads as "", which must differ from it
#macro MP_EXT_POLL   30
#macro MP_EXT_GATE_DX 40   // gate position: from the quest board point in town, px (tuned in the lab)
#macro MP_EXT_GATE_DY 0
#macro MP_EXT_TR_W    2    // transition width in 16-px steps (image scale of spr_transition): 32 px = the opening of the arch (furniture.toml moon_gate_v1)
#macro MP_EXT_TR_H    2
#macro obj_mp_ext_gate object("obj_mp_ext_gate")

global.mp_ext = global[$ "mp_ext"] ?? { reg: false, f: 0, err: [], noted: MP_EXT_NONE, tr: undefined };

// What this game reports as "ext" (mp_lab_ext_fake "" = a build without the extension).
function mp_ext_id() { return global[$ "mp_lab_ext"] ?? (MP_EXT_ID + ":" + string(LocationId.LEN)); }

function mp_ext_log(_what, _e = undefined) {
    var _s = "[MT] ext: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_ext.err) < 4 { array_push(global.mp_ext.err, _s); }
}

// After Setup (QUESTS, CUTSCENES, LETTERS exist), before any save loads: LoadGame.gml:402-419 needs the quest by name.
function mp_ext_register() {
    var _x = global.mp_ext;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined { return; }
    _x.reg = true;
    mmapi_on("game.room_changed", mp_ext_on_room);
    try {
        quest_parse_file(QUESTS, fiddle_get("mt_ext/quests"), QuestCategory.Fetch);
        array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], MP_EXT_QUEST);
        mp_ext_log("quest registered");
    } catch (_e) { mp_ext_log("quest", _e); }
    try {
        var _mist = read_mist_file(MP_EXT_SCENE);
        if _mist == undefined { throw "read_mist_file returned undefined"; }
        var _conv = T2R.exact_gameplay_conversation(MP_EXT_SCENE);
        if _conv == undefined { throw "no conversation " + MP_EXT_SCENE; }
        var _base = CUTSCENES.get("adeline_quest_board"), _c = {}, _n = struct_get_names(_base);
        for (var _i = 0; _i < array_length(_n); _i++) { _c[$ _n[_i]] = _base[$ _n[_i]]; }
        _c.id = MP_EXT_SCENE; _c.mist = _mist; _c.conversation_path = _conv;
        _c.trigger = undefined; _c.quest_to_start = undefined; _c.quest_to_progress = undefined; _c.requires_story_mode = false;
        CUTSCENES.insert(MP_EXT_SCENE, _c);
        mp_ext_log("scene registered");
    } catch (_e) { mp_ext_log("scene", _e); }
    try {
        LETTERS.insert(MP_EXT_LETTER, {
            name: MP_EXT_LETTER, subject: "misc_local/mt_ext_l_subject", npc_key: "adeline", npc: try_string_to_npc_id("adeline"),
            body_key: "misc_local/mt_ext_l_body",
            can_repeat: false, items: List(), quest_to_start: MP_EXT_QUEST, quest_to_progress: undefined,
            requirements: parse_requirements({ world_fact_is: { mt_lab_poc_mail: true } }),  // lab only: never true in a real game
        });
        mp_ext_log("letter registered");
    } catch (_e) { mp_ext_log("letter", _e); }
}

// Registered at the title event (end of Setup, before any save loads: the first load drops unknown quests/letters); the tick stays as fallback.
mmapi_on("game.title_entered", function(_ctx) { mp_ext_register(); });

// Placeholder texts for the keys the quest data and the letter use (mt_local_missing asks, MpMenu.gml).
function mp_ext_text(_key) {
    switch (_key) {
        case "misc_local/mt_ext_q_name":    return "A Road Beyond (placeholder)";
        case "misc_local/mt_ext_q_desc":    return "Placeholder: Adeline has heard of a road beyond the valley. Help her find out where it leads.";
        case "misc_local/mt_ext_q_st1":     return "Placeholder: Talk to Adeline.";
        case "misc_local/mt_ext_q_st2":     return "Placeholder: Bring 5 Wood to Adeline.";
        case "misc_local/mt_ext_enter":     return "Take the road (placeholder)";
        case "misc_local/mt_ext_l_subject": return "Placeholder: A road beyond the valley";
        case "misc_local/mt_ext_l_body":    return "Placeholder: Dear [Ari],\n\nI heard of an old road beyond the valley. Come and talk to me, I could use a hand.";
    }
    return undefined;
}

function mp_ext_fact() { return T2R.read(MP_EXT_FACT) == true; }

// Both games report the same ext (solo play, or a host nobody is connected to: just this one). The fact is set and synced either way;
// only the way is gated. A linked partner whose state is ignored (other ext) keeps it shut: our states would name a location it lacks.
function mp_ext_open() {
    if !mp_ext_fact() || mp_ext_id() == "" { return false; }
    if mt_role() == "off" || !mp_partner_connected() { return true; }
    return is_struct(global.mp_partner) && string(global.mp_partner[$ "ext"] ?? "") == mp_ext_id();
}

// Quest done, scene not seen: ask for it through the game's request_scene (the 4.8 gate waits for the partner, or starts at once solo).
function mp_ext_scene_step() {
    if !CUTSCENES.contains_key(MP_EXT_SCENE) || !QUEST_LOG.completed.contains(MP_EXT_QUEST) || mp_ext_fact()
        || MIST.scene_history.contains(MP_EXT_SCENE) || mp_scene_due_find(MP_EXT_SCENE) != undefined || MIST.is_running() { return; }
    if mp_world_is_busy() || ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined
        || obj_ari.fsm.current_state_id() != PlayerState.Default || CURRENT_LOCATION_ID == LocationId.Dungeon { return; }
    obj_ari.set_idle_simple();
    MIST.request_scene(MP_EXT_SCENE);
    mp_ext_log("scene requested");
}

// The way in: a gate in town while the way is open, and under its opening the game's own obj_roomtransition (walk in, or use the gate).
// The area's door leads back to town; arriving there the game (Taxi.resolve_player_position) looks for the transition whose
// destination is the place we came from and puts us one step in front of it, so this one must exist before the arrival is placed.
function mp_ext_gate_make() {
    var _p = trellis_point_location_position("town/aqb_ari_board");
    var _x = _p.pos.x + MP_EXT_GATE_DX, _y = _p.pos.y + MP_EXT_GATE_DY;
    instance_create_layer(_x, _y, "Instances", obj_mp_ext_gate);
    global.mp_ext.tr = instance_create_layer(_x - MP_EXT_TR_W * 8, _y - MP_EXT_TR_H * 8, "Instances", object("obj_roomtransition"),
        { destination_id: MP_EXT_AREA, player_direction: DirectionAngle.Up, image_xscale: MP_EXT_TR_W, image_yscale: MP_EXT_TR_H });
    mp_ext_log("gate placed");
}

function mp_ext_tr_ok() { var _t = global.mp_ext.tr; return _t != undefined && instance_exists(_t); }

function mp_ext_gate_step() {
    if CURRENT_LOCATION_ID != LocationId.Town { return; }
    var _have = instance_number(obj_mp_ext_gate) > 0, _open = mp_ext_open();
    if _open && !_have { mp_ext_gate_make(); }
    if !_open && _have {
        instance_destroy(obj_mp_ext_gate);
        if mp_ext_tr_ok() { instance_destroy(global.mp_ext.tr); }
        mp_ext_log("gate removed");
    }
}

// game.room_changed comes after the game placed the arrival (Taxi.resolve_player_position found no transition here and used the
// safe position), so the town's transition is made now and the figure is put where the game's rule puts it: one step in front
// of the transition, facing away from it (center of its box, 8 px below the box).
function mp_ext_on_room(_ctx) {
    try {
        if CURRENT_LOCATION_ID != LocationId.Town || !mp_ext_open() { return; }
        if instance_number(obj_mp_ext_gate) == 0 { mp_ext_gate_make(); }
        if TAXI.location_last == string_to_location_id(MP_EXT_AREA) && mp_ext_tr_ok() && instance_exists(obj_ari) {
            var _t = global.mp_ext.tr;
            TAXI.place_player_in_room(Vec2((_t.bbox_left + _t.bbox_right) / 2, _t.bbox_bottom + 8), DirectionAngle.Down);
        }
    } catch (_e) { mp_ext_log("room", _e); }
}

// Go through the transition under the gate (the same call the game makes when the player walks onto it).
function mp_ext_gate_use() {
    var _t = global.mp_ext.tr;
    if mp_ext_tr_ok() { _t.transition(); }
}

// Another extension (other package, or another location list, so other LocationId numbers) is no partner: events carry location
// numbers. The toast comes once per partner value, the joiner leaves the session, the host just ignores the state. A state that is
// still the file of the last session (its counter has not moved yet, see mp_version_check) is ignored without a verdict.
function mp_ext_partner_ok(_s) {
    var _k = string(_s[$ "ext"] ?? ""), _x = global.mp_ext;
    if _k == mp_ext_id() { _x.noted = MP_EXT_NONE; return true; }
    var _e = global.mp_seen_t[$ string(_s[$ "player_id"])];
    if _s[$ "t"] != undefined && (_e == undefined || !_e.moved) { return false; }
    if _x.noted != _k && ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        _x.noted = _k;
        show_debug_message("[MT] ext mismatch: partner '" + _k + "', ours '" + mp_ext_id() + "'");
        var _n = string(_s[$ "name"] ?? "");
        create_notification(ANCHOR.wrap_for_local(mt_tr("ext_mismatch", [_n == "" ? mt_str("partner_unknown") : _n])));
        if mt_role() == "join" { mt_set_role("off"); }
    }
    return false;
}

// A world copy names locations by number: one from a host with another ext (or none) is not applied (mp_world_tick).
function mp_ext_snapshot_ok(_snap) {
    var _h = _snap[$ "header"];
    return is_struct(_h) && string(_h[$ "ext"] ?? "") == mp_ext_id();
}

function mp_ext_tick() {
    mp_ext_register();
    mp_exfg_tick();
    var _x = global.mp_ext;
    if !_x.reg || ++_x.f % MP_EXT_POLL != 0 || MIST == undefined || !instance_exists(obj_ari) { return; }
    try { mp_ext_scene_step(); mp_ext_gate_step(); mp_w_tick(); } catch (_e) { mp_ext_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

function mp_lab_ext_fake(_v) { global.mp_lab_ext = (_v == undefined || string(_v) == "real") ? undefined : string(_v); return mp_ext_id(); }

function mp_lab_ext(_op = "status") {
    if _op == "start" { QUEST_LOG.start(MP_EXT_QUEST); create_quest_popup(MP_EXT_QUEST); }
    if _op == "mail" { ARI.inbox.on_new_day(); }
    if _op == "inbox" { ANCHOR.spawn_menu(Menu.Inbox); }
    if _op == "fact" { T2R.write(MP_EXT_FACT, true); }
    if _op == "near" && instance_number(obj_mp_ext_gate) > 0 { obj_ari.x = obj_mp_ext_gate.x; obj_ari.y = obj_mp_ext_gate.y + 24; }
    if _op == "unsee" { MIST.scene_history.remove(MP_EXT_SCENE); T2R.write(MP_EXT_FACT, false); }
    var _q = QUEST_LOG.active.get(MP_EXT_QUEST);
    var _p = (mt_role() == "off") ? undefined : global.mp_partner;
    return {
        reg: global.mp_ext.reg, err: global.mp_ext.err, quest: QUESTS.contains_key(MP_EXT_QUEST), scene: CUTSCENES.contains_key(MP_EXT_SCENE),
        letter: LETTERS.contains_key(MP_EXT_LETTER), mail: ARI.inbox.contains(MP_EXT_LETTER),
        stage: (_q != undefined) ? _q.current_stage : -1, tasks: QUESTS.contains_key(MP_EXT_QUEST) ? QUESTS.get(MP_EXT_QUEST).tasks.count() : -1, done: QUEST_LOG.completed.contains(MP_EXT_QUEST),
        played: MIST.scene_history.contains(MP_EXT_SCENE), fact: mp_ext_fact(), due: mp_scene_due_find(MP_EXT_SCENE) != undefined,
        mine: mp_ext_id(), partner: (_p != undefined) ? string(_p[$ "ext"] ?? "") : "-", open: mp_ext_open(), gate: instance_number(obj_mp_ext_gate),
        at: [instance_number(obj_mp_ext_gate) > 0 ? obj_mp_ext_gate.x : -1, instance_number(obj_mp_ext_gate) > 0 ? obj_mp_ext_gate.y : -1,
            mp_ext_tr_ok() ? global.mp_ext.tr.bbox_left : -1, mp_ext_tr_ok() ? global.mp_ext.tr.bbox_top : -1,
            mp_ext_tr_ok() ? global.mp_ext.tr.bbox_right : -1, mp_ext_tr_ok() ? global.mp_ext.tr.bbox_bottom : -1,
            instance_exists(obj_ari) ? obj_ari.x : -1, instance_exists(obj_ari) ? obj_ari.y : -1],
    };
}

function mp_ext_lab_register() {
    mmapi_debug_register_fn("mp_lab_ext", mp_lab_ext, { description: "extension PoC: status / start / mail / unsee" });
    mmapi_debug_register_fn("mp_lab_ext_fake", mp_lab_ext_fake, { description: "report another ext to the partner (\"\" = none, \"real\" = back)" });
}
