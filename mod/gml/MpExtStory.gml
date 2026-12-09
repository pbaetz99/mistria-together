// The story of the package, from ONE kit table (fiddle/mt_ext/story.toml) plus the talk rules of figuren.toml. The mod knows no quest, letter, scene, fact or point name.
//   quests_dateien   fiddle tables in the game's own quest format (quests.toml style) that are registered with the game's quest_parse_file
//   szenen.<id>      a cutscene made from a game cutscene (wie) with our script mist_scripts/<id>.mist and conversation <id> (T2); ende = "ort/punkt" the player stands at after it,
//                    ebenen_neu = the scene changes the map layers; sprecher = figure whose name and portrait the scene's conversations show;
//                    ausloeser = condition (MpExt.gml) under which every client asks for the scene (the 4.8 gate lets them wait for each other)
//   briefe.<id>      a letter: von (game NPC), betreff, text, startet (quest), gegenstaende ([{ item, anzahl }]), bedingung (the game's requirement syntax; mt_ext_on is added)
//   brett            the request board: quests = [...] offered on the game's board, wenn = condition (quest_fertig / fakt), ort + punkt = where the village's own board object stands
//                    (the game's obj_noticeboard; without one the talk rules can hand the jobs out: condition brett_fehlt)
//   kisten.<id>      a donation box the quest stage writes at a point: ort, punkt, bedarf = { item = amount }, titel, anzeige = { item = shown name }; a toast on every change
//   ziele.<id>       two kinds of goal the mod watches: art "begruessen" (quest, figuren = [...], fakt = prefix of the "greeted" facts, fertig_fakt, text) and
//                    art "platten" (quest, ort, punkte = prefix of two points, radius, halten, bild_an, bild_aus, fertig_fakt, text_platten, text_fertig)
//   Talk rules (figuren.toml, key regeln): [{ wenn = condition, gespraech = conversation, danach = { starte = [quests], weiter = quest, fakt = [facts] } }], the first that holds wins.
// Rewards: gold is the shared purse, items and recipes come once per player (MpProgress.gml p_ql), renown is a shared number.
// Only the host (or a solo player) decides what is shared: completing a goal, writing its fact. Quests and scenes are registered always (a save load drops the ones it does not know);
// the runtime parts run only while mp_ext_on().
#macro MPS_POLL       15
#macro obj_mp_platte  object("obj_mp_platte")

global.mp_exs = global[$ "mp_exs"] ?? { reg: false, board_reg: false, f: 0, err: [], hooked: false, labreg: false, board_ok: false, fallback: false, pts: {}, gs: {}, topped: 0, seen: {}, boxseen: {}, quests: [], dead: {} };

mmapi_on("game.title_entered", function(_ctx) { mp_exs_register(); });

function mp_exs_log(_what, _e = undefined) {
    var _s = "[MT] exs: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_exs.err) < 8 { array_push(global.mp_exs.err, _s); }
}

function mp_exs_fact(_n) { return T2R.read(_n) == true; }
// A package sets only facts of its own prefix: a partner's package must not be able to set the game's world facts (or another package's).
function mp_exs_set_fact(_n) {
    _n = string(_n);
    if string_pos(mp_ext_prefix(), _n) != 1 { mp_exs_log("fact outside the package prefix ignored: " + _n); return; }
    T2R.write(_n, true);
}
function mp_exs_active(_q) { return QUEST_LOG.active.contains_key(_q); }
function mp_exs_done(_q) { return QUEST_LOG.completed.contains(_q); }
function mp_exs_has(_q) { return mp_exs_active(_q) || mp_exs_done(_q); }
function mp_exs_stage(_q) { var _a = QUEST_LOG.active.get(_q); return (_a == undefined) ? -1 : _a.current_stage; }
function mp_exs_note(_t) { try { create_notification(ANCHOR.wrap_for_local(_t)); } catch (_e) { mp_exs_log("notify", _e); } }

function mp_exs_tab() { return mp_ext_tab("story"); }
// A sub-table of story.toml ({} when missing) and its keys in a fixed order.
function mp_exs_sub(_k) { var _t = mp_exs_tab(); return (_t != undefined && is_struct(_t[$ _k])) ? _t[$ _k] : {}; }
function mp_exs_keys(_s) { var _n = struct_get_names(_s); array_sort(_n, true); return _n; }
function mp_exs_ort(_d) { return string(_d[$ "ort"] ?? mp_ext_home()); }
function mp_exs_text(_t, _n, _max) { return string_replace_all(string_replace_all(string(_t), "{n}", string(_n)), "{max}", string(_max)); }

// A requirement table in the game's syntax with the switch fact added (a copy: the table of the package is never changed).
function mp_exs_req(_b) {
    var _o = {}, _wf = {};
    if is_struct(_b) {
        var _n = struct_get_names(_b);
        for (var _i = 0; _i < array_length(_n); _i++) { _o[$ _n[_i]] = _b[$ _n[_i]]; }
        if is_struct(_b[$ "world_fact_is"]) { var _w = struct_get_names(_b.world_fact_is); for (var _i = 0; _i < array_length(_w); _i++) { _wf[$ _w[_i]] = _b.world_fact_is[$ _w[_i]]; } }
    }
    _wf[$ MP_EXT_FACT_ON] = true;
    _o.world_fact_is = _wf;
    return _o;
}

// The game's requirement syntax for the two tests the board can state (quest_fertig, fakt).
function mp_exs_cond_req(_c) {
    var _o = {};
    if !is_struct(_c) { return _o; }
    if _c[$ "quest_fertig"] != undefined { _o.completed_quest = _c.quest_fertig; }
    if _c[$ "fakt"] != undefined { _o.world_fact_is = {}; _o.world_fact_is[$ _c.fakt] = true; }
    return _o;
}

// ---------------------------------------------------------------- registration (title event: after Setup, before any save loads)

// A copy of a game cutscene under a new id, with our script and conversation. Keeps the game's other fields (has_conversation, ...).
function mp_exs_clone_scene(_id, _base_id, _end_position, _refresh) {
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

// The game's requirement/board/letter parsers check names against CONTENT_REGISTRY.quests (built from the vanilla files), so mod quests are added there first.
function mp_exs_known_quests(_names) {
    for (var _i = 0; _i < array_length(_names); _i++) { if !array_contains(CONTENT_REGISTRY.quests, _names[_i]) { array_push(CONTENT_REGISTRY.quests, _names[_i]); } }
}

// Scenes first (the quest query names the scene), then the quest files, then the letters.
function mp_exs_register() {
    var _x = global.mp_exs;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined || !mp_ext_pkg() || mp_exs_tab() == undefined { return; }
    _x.reg = true;
    var _files = mp_ext_arr(mp_exs_tab()[$ "quests_dateien"]), _raw = [], _names = [];
    for (var _i = 0; _i < array_length(_files); _i++) {
        try { var _tb = fiddle_get(string(_files[_i])); array_push(_raw, _tb); _names = array_concat(_names, struct_get_names(_tb)); } catch (_e) { mp_exs_log("quest file " + string(_files[_i]), _e); }
    }
    mp_exs_known_quests(_names);
    _x.quests = _names;
    var _sc = mp_exs_sub("szenen"), _sk = mp_exs_keys(_sc);
    for (var _i = 0; _i < array_length(_sk); _i++) {
        var _d = _sc[$ _sk[_i]];
        try { mp_exs_clone_scene(_sk[_i], string(_d.wie), _d[$ "ende"], _d[$ "ebenen_neu"] == true); mp_exs_log("scene " + _sk[_i] + " registered"); } catch (_e) { mp_exs_log("scene " + _sk[_i], _e); }
    }
    for (var _r = 0; _r < array_length(_raw); _r++) {
        try {
            quest_parse_file(QUESTS, _raw[_r], QuestCategory.Fetch);
            var _qn = struct_get_names(_raw[_r]);
            for (var _i = 0; _i < array_length(_qn); _i++) {
                // fiddle merges the mod file twice (lab 2): arrays arrive doubled, so the quest is cut back to what the file says
                var _q = QUESTS.get(_qn[_i]), _st = array_length(mp_ext_arr(_raw[_r][$ _qn[_i]][$ "stages"])), _rw = array_length(mp_ext_arr(_raw[_r][$ _qn[_i]][$ "rewards"]));
                array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], _qn[_i]);
                while (_q.tasks.count() > _st) { _q.tasks.remove(_q.tasks.count() - 1); }
                while (_q.reward_list.count() > _rw) { _q.reward_list.remove(_q.reward_list.count() - 1); }
                _q.name = local_wrap(_q.name);
                _q.description = local_wrap(_q.description);
                for (var _t = 0; _t < _q.tasks.count(); _t++) { _q.tasks.get(_t).description = local_wrap(_q.tasks.get(_t).description); }
            }
            mp_exs_log("quests registered " + string(_files[_r]));
        } catch (_e) { mp_exs_log("quests " + string(_files[_r]), _e); }
    }
    var _lt = mp_exs_sub("briefe"), _lk = mp_exs_keys(_lt);
    for (var _i = 0; _i < array_length(_lk); _i++) {
        try {
            var _b = _lt[$ _lk[_i]], _its = List(), _gi = mp_ext_arr(_b[$ "gegenstaende"]);
            for (var _g = 0; _g < array_length(_gi); _g++) {
                var _it = string_to_item_id(string(_gi[_g].item)), _cnt = clamp(floor(real(_gi[_g][$ "anzahl"] ?? 1)), 1, 99); // a package cannot hand out a thousand of an item
                _its.push({ item: _it, count: _cnt, listing: Listing.Item(_it, undefined, _cnt) });
            }
            LETTERS.insert(_lk[_i], {
                name: _lk[_i], subject: local_wrap(string(_b.betreff)), npc_key: string(_b.von), npc: try_string_to_npc_id(string(_b.von)),
                body_key: local_wrap(string(_b.text)),
                can_repeat: false, items: _its, quest_to_start: (_b[$ "startet"] != undefined && mp_exs_own_quest(_b.startet)) ? _b.startet : undefined, quest_to_progress: undefined,
                requirements: parse_requirements(mp_exs_req(_b[$ "bedingung"])),
            });
            mp_exs_log("letter " + _lk[_i] + " registered");
        } catch (_e) { mp_exs_log("letter " + _lk[_i], _e); }
    }
}

// The board entries need REQUEST_BOARD_ENTRIES, which Setup fills a little later than the quests exist; the poll retries until it is there.
function mp_exs_board_register() {
    var _x = global.mp_exs, _b = mp_exs_sub("brett");
    if _x.board_reg || !_x.reg || REQUEST_BOARD_ENTRIES == undefined { return; }
    _x.board_reg = true;
    var _q = mp_ext_arr(_b[$ "quests"]);
    for (var _i = 0; _i < array_length(_q); _i++) { if !mp_exs_own_quest(_q[_i]) { continue; } REQUEST_BOARD_ENTRIES.insert(_q[_i], { randomly_selected: false, requirements: parse_requirements(mp_exs_req(mp_exs_cond_req(_b[$ "wenn"]))) }); }
    mp_exs_log("board entries registered");
}

// The board is rebuilt every morning; a condition that came true today puts the jobs on it at once.
function mp_exs_board_topup() {
    var _b = mp_exs_sub("brett");
    if REQUEST_BOARD == undefined || !mp_ext_cond(_b[$ "wenn"]) { return; }
    var _n = mp_ext_arr(_b[$ "quests"]);
    for (var _i = 0; _i < array_length(_n); _i++) {
        if mp_exs_own_quest(_n[_i]) && !mp_exs_has(_n[_i]) && REQUEST_BOARD.find_lazy(_n[_i]) == undefined { REQUEST_BOARD.push(_n[_i]); global.mp_exs.topped++; mp_exs_log("board top-up " + _n[_i]); }
    }
}

// The conversations of a scene with a "sprecher" show that figure's name and portrait (the speaker itself is a stand-in).
function mp_exs_speaker(_sp, _ctx) {
    try {
        var _sc = mp_exs_sub("szenen"), _cn = string(_ctx[$ "conversation_name"] ?? "");
        if _sp == undefined || _cn == "" { return undefined; }
        var _k = struct_get_names(_sc);
        for (var _i = 0; _i < array_length(_k); _i++) {
            var _fid = _sc[$ _k[_i]][$ "sprecher"];
            if _fid == undefined || string_pos(_k[_i], _cn) != 1 { continue; }
            global.mp_exs.last = string(_fid);
            _sp.name_key = function() { return local_wrap(mp_exfg_fig(global.mp_exs.last).name); };
            if mp_exfg_asset("spr_portrait_" + mp_exfg_fig(global.mp_exs.last).sprite + "_neutral") != undefined {
                _sp.portrait_assets = function() { return { sprite: mp_exfg_asset("spr_portrait_" + mp_exfg_fig(global.mp_exs.last).sprite + "_neutral"), override_sound: undefined, baby: undefined, effect: undefined }; };
            }
            return _sp;
        }
        return undefined;
    } catch (_e) { mp_exs_log("speaker", _e); return undefined; }
}

// ---------------------------------------------------------------- talks (called from mp_exfg_talk, MpExtFiguren.gml)

function mp_exs_board_ok() { return global.mp_exs.board_ok && !global.mp_exs.fallback; }

// A package starts only quests of its own prefix (the game's quests and other packages' are not its to start); same for a letter's quest.
function mp_exs_own_quest(_q) { return string_pos(mp_ext_prefix(), string(_q)) == 1; }

function mp_exs_start(_q) {
    if !mp_exs_own_quest(_q) { mp_exs_log("quest outside the package prefix not started: " + string(_q)); return; }
    if mp_exs_has(_q) { return; }
    QUEST_LOG.start(_q);
    create_quest_popup(_q);
    mp_prog_board_drop(_q);
}

// Goals of art "begruessen" whose quest is active, with this figure among their figures: taken BEFORE the talk (the talk itself may start the quest).
function mp_exs_talk_pre(_fid) {
    var _g = mp_exs_sub("ziele"), _k = mp_exs_keys(_g), _out = [];
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _d = _g[$ _k[_i]];
        if _d[$ "art"] == "begruessen" && mp_exs_active(string(_d.quest)) && array_contains(mp_ext_arr(_d.figuren), _fid) { array_push(_out, _k[_i]); }
    }
    return _out;
}

function mp_exs_hello_count(_d) {
    var _n = 0, _f = mp_ext_arr(_d.figuren);
    for (var _i = 0; _i < array_length(_f); _i++) { if mp_exs_fact(string(_d.fakt) + _f[_i]) { _n++; } }
    return _n;
}

// The conversation is over. What a rule asks for happens here, at the one who talked (it is her items), so it can not run twice.
function mp_exs_after_talk(_fid, _rule, _pre) {
    var _a = (_rule == undefined) ? undefined : _rule[$ "danach"];
    if is_struct(_a) {
        var _s = mp_ext_list(_a[$ "starte"]), _f = mp_ext_list(_a[$ "fakt"]);
        for (var _i = 0; _i < array_length(_s); _i++) { mp_exs_start(_s[_i]); }
        if _a[$ "weiter"] != undefined { mp_ext_progress(_a.weiter); }
        for (var _i = 0; _i < array_length(_f); _i++) { mp_exs_set_fact(_f[_i]); }
    }
    var _g = mp_exs_sub("ziele");
    for (var _i = 0; _i < array_length(_pre); _i++) {
        var _d = _g[$ _pre[_i]];
        mp_exs_set_fact(string(_d.fakt) + _fid);
        mp_exs_note(mp_exs_text(_d[$ "text"] ?? "{n} of {max}", mp_exs_hello_count(_d), array_length(mp_ext_arr(_d.figuren))));
    }
}

// ---------------------------------------------------------------- the poll

function mp_exs_duo() { return mt_role() != "off" && mp_partner_connected() && is_struct(global[$ "mp_partner"]); }
// Only the host or solo play decides, never the joiner (not even while the host is away: both sides would pay out, or stay stuck at stage 0).
function mp_exs_decider() { return mt_role() != "join" && !mp_world_apply_pending(); }

function mp_exs_pt(_ort, _n) {
    var _c = global.mp_exs.pts, _k = _ort + "/" + _n, _p = _c[$ _k];
    if _p == undefined { var _tp = trellis_point_location_position(_k); _p = { x: floor(_tp.pos.x), y: floor(_tp.pos.y) }; _c[$ _k] = _p; }
    return _p;
}

// The village's own board object, where the table says (the fallback of the talk rules asks mp_exs_board_ok).
function mp_exs_board_step() {
    var _b = mp_exs_sub("brett");
    if _b[$ "punkt"] == undefined || string_to_location_id(mp_exs_ort(_b)) != CURRENT_LOCATION_ID { return; }
    var _nb = object("obj_noticeboard");
    if instance_number(_nb) == 0 {
        try { var _p = mp_exs_pt(mp_exs_ort(_b), string(_b.punkt)); instance_create_layer(_p.x, _p.y, "Instances", _nb); mp_exs_log("board placed"); } catch (_e) { mp_exs_log("board", _e); }
    }
    global.mp_exs.board_ok = instance_number(_nb) > 0;
}

// ---- goal "platten": two plates, pressed together (solo: one is enough)

// Index (0, 1) of the plate a position stands on, or -1.
function mp_exs_plate_at(_d, _x, _y) {
    for (var _i = 0; _i < 2; _i++) {
        var _p = mp_exs_pt(mp_exs_ort(_d), string(_d.punkte) + string(_i + 1));
        if point_distance(_x, _y, _p.x, _p.y) <= (_d[$ "radius"] ?? 22) { return _i; }
    }
    return -1;
}

function mp_exs_plate_inst(_k, _i) {
    for (var _n = 0; _n < instance_number(obj_mp_platte); _n++) { var _o = instance_find(obj_mp_platte, _n); if _o.idx == _i && _o.goal == _k { return _o; } }
    return undefined;
}

function mp_exs_plates_step(_k, _d) {
    var _x = global.mp_exs, _s = _x.gs[$ _k];
    if _s == undefined { _s = { hold: 0, pl: [-1, -1], shown: -1 }; _x.gs[$ _k] = _s; }
    if string_to_location_id(mp_exs_ort(_d)) != CURRENT_LOCATION_ID { _s.hold = 0; return; }
    var _own = mp_exs_plate_at(_d, obj_ari.x, obj_ari.y), _par = -1, _pp = global[$ "mp_partner"], _q = string(_d.quest);
    if mp_exs_duo() && is_struct(_pp) && _pp[$ "location_id"] == CURRENT_LOCATION_ID && is_real(_pp[$ "x"]) && is_real(_pp[$ "y"]) { _par = mp_exs_plate_at(_d, _pp.x, _pp.y); }
    _s.pl = [_own, _par];
    for (var _i = 0; _i < 2; _i++) {
        var _o = mp_exs_plate_inst(_k, _i);
        if _o == undefined {
            var _p = mp_exs_pt(mp_exs_ort(_d), string(_d.punkte) + string(_i + 1));
            _o = instance_create_layer(_p.x, _p.y, "Instances", obj_mp_platte);
            _o.idx = _i; _o.goal = _k;
        }
        var _sp = mp_exfg_asset(string((_own == _i || _par == _i) ? _d.bild_an : _d.bild_aus));
        if _sp != undefined && _o.sprite_index != _sp { _o.sprite_index = _sp; }
    }
    if mp_exs_stage(_q) != 0 { _s.hold = 0; _s.shown = -1; return; }
    var _duo = mp_exs_duo(), _on = (_own >= 0 ? 1 : 0) + (_par >= 0 ? 1 : 0), _ok = _duo ? (_own >= 0 && _par >= 0 && _own != _par) : (_own >= 0);
    if _on != _s.shown { if _s.shown >= 0 || _on > 0 { mp_exs_note(mp_exs_text(_d[$ "text_platten"] ?? "{n} of {max}", _on, _duo ? 2 : 1)); } _s.shown = _on; }
    _s.hold = _ok ? _s.hold + 1 : 0;
    if _s.hold >= (_d[$ "halten"] ?? 4) && mp_exs_decider() {
        _s.hold = 0;
        if mp_ext_progress(_q) { mp_exs_set_fact(_d.fertig_fakt); mp_exs_note(string(_d[$ "text_fertig"] ?? "")); }
    }
}

// ---- goal "begruessen": every figure of the list greeted by either player: the host (or solo) completes it, so the reward is paid once.
function mp_exs_hello_step(_d) {
    var _q = string(_d.quest);
    if mp_exs_active(_q) && mp_exs_hello_count(_d) >= array_length(mp_ext_arr(_d.figuren)) && mp_exs_decider() {
        if mp_ext_progress(_q) { mp_exs_set_fact(_d.fertig_fakt); }
    }
}

// A quest that is done while its fact is missing (the host was away when the joiner finished it, a save from before the fact): the fact only, no second payout.
function mp_exs_catchup(_d) {
    if mp_exs_decider() && mp_exs_done(string(_d.quest)) && !mp_exs_fact(string(_d.fertig_fakt)) { mp_exs_set_fact(_d.fertig_fakt); mp_exs_log("catch-up " + string(_d.fertig_fakt)); }
}

function mp_exs_goals_step() {
    var _g = mp_exs_sub("ziele"), _k = mp_exs_keys(_g), _x = global.mp_exs;
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _d = _g[$ _k[_i]];
        if _x.dead[$ _k[_i]] { continue; }
        try {
            if _d[$ "art"] == "platten" { mp_exs_plates_step(_k[_i], _d); } else if _d[$ "art"] == "begruessen" { mp_exs_hello_step(_d); }
            if _d[$ "fertig_fakt"] != undefined { mp_exs_catchup(_d); }
        } catch (_e) { _x.dead[$ _k[_i]] = true; mp_exs_log("goal " + _k[_i] + " switched off", _e); } // one unusable goal row stops neither the others nor the steps after it
    }
}

// ---- scenes with an "ausloeser": when it holds and nothing else is going on, every client asks for the scene.
function mp_exs_scene_step() {
    var _sc = mp_exs_sub("szenen"), _k = mp_exs_keys(_sc);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _s = _k[_i], _a = _sc[$ _s][$ "ausloeser"];
        if !is_struct(_a) || !mp_ext_cond(_a) || !CUTSCENES.contains_key(_s) || MIST.scene_history.contains(_s) || mp_scene_due_find(_s) != undefined || MIST.is_running()
            || mp_world_is_busy() || ANCHOR.get_menu(Menu.Textbox) != undefined || ANCHOR.get_menu(Menu.Popup) != undefined
            || obj_ari.fsm.current_state_id() != PlayerState.Default || CURRENT_LOCATION_ID == LocationId.Dungeon { continue; }
        obj_ari.set_idle_simple();
        MIST.request_scene(_s);
        mp_exs_log("scene requested " + _s);
        return;
    }
}

// ---- donation boxes: a toast whenever the content changes (the box syncs, so both players see the same numbers)
function mp_exs_box(_d) {
    var _p = trellis_point_location_position(mp_exs_ort(_d) + "/" + string(_d.punkt));
    return mp_prog_box_node({ loc: _p.location_id, cx: _p.pos.x div 8, cy: _p.pos.y div 8 });
}

function mp_exs_box_counts(_d) {
    var _b = mp_exs_box(_d);
    if _b == undefined { return undefined; }
    var _need = _d.bedarf, _k = mp_exs_keys(_need), _o = {};
    for (var _i = 0; _i < array_length(_k); _i++) { _o[$ _k[_i]] = _b.node.inventory.item_id_quantity(string_to_item_id(_k[_i])); }
    return _o;
}

function mp_exs_boxes_step() {
    var _x = global.mp_exs, _g = mp_exs_sub("kisten"), _k = mp_exs_keys(_g);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _d = _g[$ _k[_i]], _c = mp_exs_box_counts(_d);
        if _c == undefined { _x.boxseen[$ _k[_i]] = ""; continue; }
        var _items = mp_exs_keys(_d.bedarf), _sig = "", _txt = "";
        for (var _j = 0; _j < array_length(_items); _j++) {
            var _nm = string((_d[$ "anzeige"] ?? {})[$ _items[_j]] ?? _items[_j]);
            _sig += string(_c[$ _items[_j]]) + "/";
            _txt += ", " + _nm + " " + string(_c[$ _items[_j]]) + "/" + string(_d.bedarf[$ _items[_j]]);
        }
        var _old = _x.boxseen[$ _k[_i]] ?? "";
        if _old != _sig {
            if _old != "" { mp_exs_note(string(_d[$ "titel"] ?? "") + _txt); }
            _x.boxseen[$ _k[_i]] = _sig;
        }
    }
}

function mp_exs_tick() {
    mp_exs_register();
    var _x = global.mp_exs;
    if !_x.reg || MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mp_exs_lab_register(); }
    if !_x.hooked { _x.hooked = true; try { mmapi_filter("dialogue.speaker", mp_exs_speaker); } catch (_e) { mp_exs_log("hook", _e); } }
    if ++_x.f % MPS_POLL != 0 || !mp_ext_on() { return; }
    try { mp_exs_board_register(); mp_exs_board_topup(); mp_exs_board_step(); } catch (_e) { mp_exs_log("board", _e); }
    try { mp_exs_goals_step(); } catch (_e) { mp_exs_log("goals", _e); }
    try { mp_exs_scene_step(); } catch (_e) { mp_exs_log("scene", _e); }
    try { mp_exs_boxes_step(); } catch (_e) { mp_exs_log("boxes", _e); }
}
