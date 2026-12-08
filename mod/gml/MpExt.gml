// Extension PoC (spike/ext-unlock): one quest unlocks the extension. Placeholder texts only.
//   quest   mt_ext_poc_unlock (data: fiddle/deulo_ext/quests.toml) put into QUESTS at runtime with the game's own parser
//   letter  mt_ext_poc_letter inserted into LETTERS: a morning letter starts the quest like a vanilla letter
//   scene   mp_ext_unlock (mist_scripts/, t2/) cloned from a vanilla CUTSCENES entry, requested through the 4.8 gate
//   fact    mt_ext_unlocked, set by the scene; synced as any world fact
//   ext     "poc1" in the state next to mver; the way opens only when both players report it (mp_ext_open)
#macro MP_EXT_ID     "poc1"
#macro MP_EXT_QUEST  "mt_ext_poc_unlock"
#macro MP_EXT_SCENE  "mp_ext_unlock"
#macro MP_EXT_FACT   "mt_ext_unlocked"
#macro MP_EXT_LETTER "mt_ext_poc_letter"
#macro MP_EXT_POLL   30
#macro obj_mp_ext_sign object("obj_mp_ext_sign")

global.mp_ext = global[$ "mp_ext"] ?? { reg: false, f: 0, err: [], sign_ok: false };

// What this game reports as "ext" (mp_lab_ext_fake "" = a build without the extension).
function mp_ext_id() { return global[$ "mp_lab_ext"] ?? MP_EXT_ID; }

function mp_ext_log(_what, _e = undefined) {
    var _s = "[MOMI-MP] ext: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_ext.err) < 4 { array_push(global.mp_ext.err, _s); }
}

// After Setup (QUESTS, CUTSCENES, LETTERS exist), before any save loads: LoadGame.gml:402-419 needs the quest by name.
function mp_ext_register() {
    var _x = global.mp_ext;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined { return; }
    _x.reg = true;
    try {
        quest_parse_file(QUESTS, fiddle_get("deulo_ext/quests"), QuestCategory.Fetch);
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
            requirements: parse_requirements({}),
        });
        mp_ext_log("letter registered");
    } catch (_e) { mp_ext_log("letter", _e); }
}

// Placeholder texts for the keys the quest data and the letter use (deulo_mp_local_missing asks, MpMenu.gml).
function mp_ext_text(_key) {
    switch (_key) {
        case "misc_local/mt_ext_q_name":    return "A Road Beyond (placeholder)";
        case "misc_local/mt_ext_q_desc":    return "Placeholder: Adeline has heard of a road beyond the valley. Help her find out where it leads.";
        case "misc_local/mt_ext_q_st1":     return "Placeholder: Talk to Adeline.";
        case "misc_local/mt_ext_q_st2":     return "Placeholder: Bring 5 Wood to Adeline.";
        case "misc_local/mt_ext_l_subject": return "Placeholder: A road beyond the valley";
        case "misc_local/mt_ext_l_body":    return "Placeholder: Dear [Ari],\n\nI heard of an old road beyond the valley. Come and talk to me, I could use a hand.";
    }
    return undefined;
}

function mp_ext_fact() { return T2R.read(MP_EXT_FACT) == true; }

// Both games report the same ext (solo play: just this one). The fact is set and synced either way; only the way is gated.
function mp_ext_open() {
    if !mp_ext_fact() || mp_ext_id() == "" { return false; }
    if deulo_mp_role() == "off" { return true; }
    return mp_partner_connected() && string(global.mp_partner[$ "ext"] ?? "") == mp_ext_id();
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

// Placeholder way in: a sign at a fixed spot in town, only while the way is open.
function mp_ext_sign_step() {
    if CURRENT_LOCATION_ID != LocationId.Town || !mp_ext_open() || instance_number(obj_mp_ext_sign) > 0 { return; }
    var _p = trellis_point_location_position("town/aqb_ari_board");
    instance_create_layer(_p.pos.x + 40, _p.pos.y, "Instances", obj_mp_ext_sign);
    mp_ext_log("sign placed");
}

function mp_ext_tick() {
    mp_ext_register();
    var _x = global.mp_ext;
    if !_x.reg || ++_x.f % MP_EXT_POLL != 0 || MIST == undefined || !instance_exists(obj_ari) { return; }
    try { mp_ext_scene_step(); mp_ext_sign_step(); } catch (_e) { mp_ext_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

function mp_lab_ext_fake(_v) { global.mp_lab_ext = (_v == undefined || string(_v) == "real") ? undefined : string(_v); return mp_ext_id(); }

function mp_lab_ext(_op = "status") {
    if _op == "start" { QUEST_LOG.start(MP_EXT_QUEST); create_quest_popup(MP_EXT_QUEST); }
    if _op == "mail" { ARI.inbox.on_new_day(); }
    if _op == "inbox" { ANCHOR.spawn_menu(Menu.Inbox); }
    if _op == "fact" { T2R.write(MP_EXT_FACT, true); }
    if _op == "unsee" { MIST.scene_history.remove(MP_EXT_SCENE); T2R.write(MP_EXT_FACT, false); }
    var _q = QUEST_LOG.active.get(MP_EXT_QUEST);
    var _p = (deulo_mp_role() == "off") ? undefined : global.mp_partner;
    return {
        reg: global.mp_ext.reg, err: global.mp_ext.err, quest: QUESTS.contains_key(MP_EXT_QUEST), scene: CUTSCENES.contains_key(MP_EXT_SCENE),
        letter: LETTERS.contains_key(MP_EXT_LETTER), mail: ARI.inbox.contains(MP_EXT_LETTER),
        stage: (_q != undefined) ? _q.current_stage : -1, tasks: QUESTS.contains_key(MP_EXT_QUEST) ? QUESTS.get(MP_EXT_QUEST).tasks.count() : -1, done: QUEST_LOG.completed.contains(MP_EXT_QUEST),
        played: MIST.scene_history.contains(MP_EXT_SCENE), fact: mp_ext_fact(), due: mp_scene_due_find(MP_EXT_SCENE) != undefined,
        mine: mp_ext_id(), partner: (_p != undefined) ? string(_p[$ "ext"] ?? "") : "-", open: mp_ext_open(), sign: instance_number(obj_mp_ext_sign),
    };
}

function mp_ext_lab_register() {
    mmapi_debug_register_fn("mp_lab_ext", mp_lab_ext, { description: "extension PoC: status / start / mail / unsee" });
    mmapi_debug_register_fn("mp_lab_ext_fake", mp_lab_ext_fake, { description: "report another ext to the partner (\"\" = none, \"real\" = back)" });
}
