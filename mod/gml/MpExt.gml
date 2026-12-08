// Extension, shared parts (slice 1). The extension itself is in MpExtDorf.gml (road, gate, quests), MpExtStory.gml (village story),
// MpExtFiguren.gml (figures), MpExtLaden.gml (stands) and MpExtWelt.gml (world spots).
//   ext     "slice1:<LocationId.LEN>" in the state next to mver: capability and size of the location list. A partner with another
//           value is not played with (mp_ext_partner_ok), so no event ever names a location the other game numbers differently.
//   switch  "Extension (test)" (config key ext_test, MpMenu.gml): the host decides and writes the world fact mt_ext_on; the joiner
//           follows it. Mod data (locations, items, stores, map tabs) is installed either way; the runtime parts (letters, gate,
//           figures, day-change world, music, map links, board refill) run only while mp_ext_on() is true. Quests and scenes stay
//           registered always, because a save load drops the ones it does not know.
#macro MP_EXT_ID     "slice1"
#macro MP_EXT_HOME   "zz_mt_dorf"   // the village: figures, stands and world spots
#macro MP_EXT_FACT_ON "mt_ext_on"
#macro MP_EXT_NONE   "-"   // "noted" before any mismatch toast; a partner without the field reads as "", which must differ from it
#macro MP_EXT_POLL   30

global.mp_ext = global[$ "mp_ext"] ?? { f: 0, err: [], noted: MP_EXT_NONE };

// What this game reports as "ext" (mp_lab_ext_fake "" = a build without the extension).
function mp_ext_id() { return global[$ "mp_lab_ext"] ?? (MP_EXT_ID + ":" + string(LocationId.LEN)); }

function mp_ext_log(_what, _e = undefined) {
    var _s = "[MT] ext: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_ext.err) < 4 { array_push(global.mp_ext.err, _s); }
}

// The quest the player is on, if its current stage is complete (every donation box of the stage exists and the requirements hold), else undefined.
function mp_ext_stage_ok(_name) {
    var _a = QUEST_LOG.active.get(_name);
    if _a == undefined { return undefined; }
    var _t = _a.quest.tasks.get(_a.current_stage);
    // the check asserts when a turn-in box of the stage is missing (Requirements.gml:449): look for each box first
    var _bs = mp_prog_stage_boxes(_a, _a.current_stage);
    for (var _b = 0; _b < array_length(_bs); _b++) { if mp_prog_box_node(_bs[_b]) == undefined { return undefined; } }
    return fulfills_all_requirements(_t.requirements, _a.blackboard, QUEST_LOG.blackboard) ? _a : undefined;
}

// Progress a quest the way the game does (progress() always with handle_progress_output(): crash rule).
function mp_ext_progress(_name) {
    var _a = mp_ext_stage_ok(_name);
    if _a == undefined { return false; }
    _a.handle_progress_output(_a.progress());
    mp_ext_log("progressed " + _name);
    return true;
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
    mp_exfg_tick();
    var _x = global.mp_ext;
    if ++_x.f % MP_EXT_POLL != 0 || MIST == undefined || !instance_exists(obj_ari) { return; }
    try { mp_w_tick(); } catch (_e) { mp_ext_log("tick", _e); }
}

