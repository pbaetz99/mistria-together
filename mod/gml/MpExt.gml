// Extension, shared parts (slice 1). The extension itself is in MpExtDorf.gml (road, gate, quests), MpExtStory.gml (village story),
// MpExtFiguren.gml (figures), MpExtLaden.gml (stands) and MpExtWelt.gml (world spots).
//   ext     "slice1:<Location>.<Item>.<Object>.<Store>" (the LEN of each list) in the state next to mver: capability and size of the lists the world copy numbers. A partner with another
//           value is not played with (mp_ext_partner_ok), so no event ever names a location the other game numbers differently.
//           A partner without the field (4.x to 5.5.1) counts as "same" for a game without the package (mp_ext_same).
//   switch  "Extension (test)" (config key ext_test, MpMenu.gml): the host decides and writes the world fact mt_ext_on; the joiner
//           follows it. The data (locations, items, stores, map tabs, rooms, sprites) is the optional package MistriaTogetherExt (mod-ext/),
//           not part of this mod: without it (mp_ext_pkg() false) the switch does nothing and nothing of the extension is registered.
//           With it the data is installed either way; the runtime parts (letters, gate,
//           figures, day-change world, music, map links, board refill) run only while mp_ext_on() is true. Quests and scenes stay
//           registered always, because a save load drops the ones it does not know.
#macro MP_EXT_ID     "slice1"
#macro MP_EXT_HOME   "zz_mt_dorf"   // the village: figures, stands and world spots
#macro MP_EXT_FACT_ON "mt_ext_on"
#macro MP_EXT_NONE   "-"   // "noted" before any mismatch toast; a partner without the field reads as "", which must differ from it
#macro MP_EXT_POLL   30

global.mp_ext_partner_ok = global[$ "mp_ext_partner_ok"];
global.mp_ext = global[$ "mp_ext"] ?? { f: 0, err: [], noted: MP_EXT_NONE, on: false, fresh: false };

// Is the optional extension package (mod folder MistriaTogetherExt, built from mod-ext/) installed? Its figure table is the marker. Decided once Setup is
// through (QUESTS exists); before that "no" is not remembered. Without the package every runtime part of the extension stays dormant (no data, no trace).
function mp_ext_pkg() {
    var _x = global.mp_ext;
    if _x[$ "pkg"] == undefined {
        if QUESTS == undefined { return false; }
        var _t = undefined;
        try { _t = fiddle_get("mt_ext/figuren"); } catch (_e) { _t = undefined; }
        _x.pkg = is_struct(_t);
        mp_ext_log("package " + (_x.pkg ? "found" : "not installed"));
    }
    return _x.pkg;
}

// What this game reports as "ext" (mp_lab_ext_fake "" = a build without the extension). Without the package "none" plus the same lengths: such games
// play together (vanilla numbering), a game with the package is no partner for them and the other way round.
function mp_ext_id() { return global[$ "mp_lab_ext"] ?? ((mp_ext_pkg() ? MP_EXT_ID : "none") + ":" + string(LocationId.LEN) + "." + string(ItemId.LEN) + "." + string(ObjectId.LEN) + "." + string(Store.LEN)); }

// Does a partner's "ext" (read as "" when her state has none: 4.x, 5.5.0, 5.5.1) fit ours? Such a partner numbers the vanilla way, which is what a game
// without the package ("none:...") does too, so they play together. A game with the package is no partner for her.
function mp_ext_same(_k) {
    var _me = mp_ext_id();
    return _k == _me || (_k == "" && string_pos("none:", _me) == 1);
}

function mp_ext_log(_what, _e = undefined) {
    var _s = "[MT] ext: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_ext.err) < 4 { array_push(global.mp_ext.err, _s); }
}

// The switch as the running game sees it: the world fact mt_ext_on, cached at each poll (a script that runs every frame must not ask T2R).
// False while no game is loaded. Every runtime part of the extension asks this; quests and scenes stay registered either way.
function mp_ext_on() { return global.mp_ext.on; }

// Only solo play and the host decide (the config key ext_test, MpMenu.gml) and write the fact, which syncs like any fact;
// the joiner follows it, also in a solo game afterwards, when her own config decides again.
function mp_ext_refresh() {
    var _x = global.mp_ext, _fact = T2R.read(MP_EXT_FACT_ON) == true;
    if mt_role() != "join" && !mp_world_apply_pending() {
        var _want = mt_ext_test_enabled();
        if _fact != _want { T2R.write(MP_EXT_FACT_ON, _want); _fact = _want; mp_ext_log("switch " + (_want ? "on" : "off")); }
    }
    _x.on = _fact && mp_ext_pkg();   // a fact left over from a game with the package means nothing without it
    _x.fresh = true;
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
// The verdict is also kept in global.mp_ext_partner_ok (undefined: no partner state judged yet), for the host's world copy (mp_world_tick).
function mp_ext_partner_ok(_s) {
    var _k = string(_s[$ "ext"] ?? ""), _x = global.mp_ext;
    if mp_ext_same(_k) { _x.noted = MP_EXT_NONE; global.mp_ext_partner_ok = true; return true; }
    var _e = global.mp_seen_t[$ string(_s[$ "player_id"])];
    if _s[$ "t"] != undefined && (_e == undefined || !_e.moved) { return false; }
    global.mp_ext_partner_ok = false;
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
    return is_struct(_h) && mp_ext_same(string(_h[$ "ext"] ?? ""));
}

function mp_ext_tick() {
    var _x = global.mp_ext;
    if MIST == undefined || !instance_exists(obj_ari) { _x.on = false; _x.fresh = false; return; }
    if !_x.fresh || ++_x.f % MP_EXT_POLL == 0 { try { mp_ext_refresh(); } catch (_e) { _x.on = false; _x.fresh = true; mp_ext_log("switch", _e); } }
    if !_x.on { return; }
    mp_exfg_tick();
    if _x.f % MP_EXT_POLL != 0 { return; }
    try { mp_w_tick(); } catch (_e) { mp_ext_log("tick", _e); }
}
