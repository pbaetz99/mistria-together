// Slice 1 AP5: the story of the example village. Example texts (fiddle/mt_s1/dorf.toml, t2/Conversations/mt_s1_dorf.c.toml).
//   hello     letter 2 from the Elder (the day after the road quest, one attachment per inbox) or her talk starts it; talking to Bau, the Grocer and
//             the Elder counts for both players (facts mt_s1_hello_<fid>); the host (or solo) completes it, its reward starts "together"
//   board     herbs + parcel are request board entries (randomly_selected = false); the game's board is global, so the town board lists them too.
//             The village board is the game's obj_noticeboard at the point brett. Without a board object the Elder hands both out (fallback)
//   herbs     3 herbs to the Grocer (turned in in her talk), parcel: Bau gives it (stage reward), Adeline in town takes it (game NPC query)
//   together  two plates at the well: the host decides, one plate each for two, one plate alone when the partner is not here; sets the fact mt_s1_done
//   heart     scene mt_s1_herz_kraemer: Grocer at 2 hearts (either player), 17-20 h, in the village, through MIST.request_scene (the 4.8 gate waits for both)
// Rewards: gold is the shared purse, items and recipes come once per player (MpProgress.gml p_ql), renown is a shared number.
#macro MPS_Q_HELLO    "mt_s1_hello"
#macro MPS_Q_HERBS    "mt_s1_herbs"
#macro MPS_Q_PARCEL   "mt_s1_parcel"
#macro MPS_Q_TOGETHER "mt_s1_together"
#macro MPS_LETTER2    "mt_s1_letter2"
#macro MPS_SCENE_HEART "mt_s1_herz_kraemer"
#macro MPS_SCENE_PROBE "mt_s1_herz_probe"
#macro MPS_POLL       15
#macro MPS_HOLD       4     // polls both plates must stay pressed (about 1 s)
#macro MPS_PLATE_R    22    // px around a plate point
#macro MPS_HEART_PTS  20    // 2 hearts (10 points = 1 heart, MpExtFiguren.gml)
#macro MPS_HEART_FROM 17
#macro MPS_HEART_TO   20
#macro obj_mp_platte  object("obj_mp_platte")

global.mp_exs = global[$ "mp_exs"] ?? { reg: false, board_reg: false, f: 0, err: [], hooked: false, labreg: false, board_ok: false, fallback: false, hold: 0, pl: [-1, -1], shown: -1, pts: {}, topped: 0 };

mmapi_on("game.title_entered", function(_ctx) { mp_exs_register(); });

function mp_exs_log(_what, _e = undefined) {
    var _s = "[MT] exs: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_exs.err) < 8 { array_push(global.mp_exs.err, _s); }
}

function mp_exs_fact(_n) { return T2R.read(_n) == true; }
function mp_exs_active(_q) { return QUEST_LOG.active.contains_key(_q); }
function mp_exs_done(_q) { return QUEST_LOG.completed.contains(_q); }
function mp_exs_has(_q) { return mp_exs_active(_q) || mp_exs_done(_q); }
function mp_exs_stage(_q) { var _a = QUEST_LOG.active.get(_q); return (_a == undefined) ? -1 : _a.current_stage; }
function mp_exs_note(_t) { try { create_notification(ANCHOR.wrap_for_local(_t)); } catch (_e) { mp_exs_log("notify", _e); } }

// stages and top-level rewards each quest has in dorf.toml; the merged mod file arrives twice (arrays doubled), so cut back to this
function mp_exs_quests() {
    return [{ q: MPS_Q_HELLO, st: 1, rw: 3 }, { q: MPS_Q_HERBS, st: 1, rw: 2 }, { q: MPS_Q_PARCEL, st: 2, rw: 2 }, { q: MPS_Q_TOGETHER, st: 1, rw: 3 }];
}

// ---------------------------------------------------------------- registration (title event: after Setup, before any save loads)

// The game's requirement/board/letter parsers check names against CONTENT_REGISTRY.quests (built from the vanilla files), so mod quests are added there.
function mp_exs_known_quests() {
    var _n = [MPD_Q, MPS_Q_HELLO, MPS_Q_HERBS, MPS_Q_PARCEL, MPS_Q_TOGETHER];
    for (var _i = 0; _i < array_length(_n); _i++) { if !array_contains(CONTENT_REGISTRY.quests, _n[_i]) { array_push(CONTENT_REGISTRY.quests, _n[_i]); } }
}

function mp_exs_register() {
    var _x = global.mp_exs;
    if _x.reg || QUESTS == undefined || CUTSCENES == undefined || LETTERS == undefined || QUESTS_BY_CATEGORY == undefined || !QUESTS.contains_key(MPD_Q) { return; } // the road quest first (MpExtDorf.gml)
    _x.reg = true;
    mp_exs_known_quests();
    try { mp_extd_clone_scene(MPS_SCENE_HEART, "repair_the_bridge_pt_2", MPD_LOC + "/szene_ankunft_1", false); mp_exs_log("scene heart registered"); } catch (_e) { mp_exs_log("scene heart", _e); }
    try { mp_extd_clone_scene(MPS_SCENE_PROBE, "repair_the_bridge_pt_2", MPD_LOC + "/szene_ankunft_1", false); mp_exs_log("scene probe registered"); } catch (_e) { mp_exs_log("scene probe", _e); }
    try {
        quest_parse_file(QUESTS, fiddle_get("mt_s1/dorf"), QuestCategory.Fetch);
        var _l = mp_exs_quests();
        for (var _i = 0; _i < array_length(_l); _i++) {
            var _q = QUESTS.get(_l[_i].q);
            array_push(QUESTS_BY_CATEGORY[QuestCategory.Fetch], _l[_i].q);
            while (_q.tasks.count() > _l[_i].st) { _q.tasks.remove(_q.tasks.count() - 1); }
            while (_q.reward_list.count() > _l[_i].rw) { _q.reward_list.remove(_q.reward_list.count() - 1); }
            _q.name = local_wrap(_q.name);
            _q.description = local_wrap(_q.description);
            for (var _t = 0; _t < _q.tasks.count(); _t++) { _q.tasks.get(_t).description = local_wrap(_q.tasks.get(_t).description); }
        }
        mp_exs_log("quests registered");
    } catch (_e) { mp_exs_log("quests", _e); }
    try {
        var _bread = string_to_item_id("zz_mt_brot"), _its = List();
        _its.push({ item: _bread, count: 2, listing: Listing.Item(_bread, undefined, 2) });
        LETTERS.insert(MPS_LETTER2, {
            name: MPS_LETTER2, subject: local_wrap("Welcome to the hamlet"), npc_key: "adeline", npc: try_string_to_npc_id("adeline"),
            body_key: local_wrap("Dear [Ari], thank you for opening the road. Please come by the hamlet and say hello to everyone. I have put two loaves from our oven in with this letter."),
            can_repeat: false, items: _its, quest_to_start: MPS_Q_HELLO, quest_to_progress: undefined,
            requirements: parse_requirements({ completed_quest: { quest: MPD_Q, days_after: 1 }, world_fact_is: { mt_ext_on: true } }),
        });
        mp_exs_log("letter registered");
    } catch (_e) { mp_exs_log("letter", _e); }
}

// The board entries need REQUEST_BOARD_ENTRIES, which Setup fills a little later than the quests exist; the poll retries until it is there.
function mp_exs_board_register() {
    var _x = global.mp_exs;
    if _x.board_reg || REQUEST_BOARD_ENTRIES == undefined || !QUESTS.contains_key(MPD_Q) { return; }
    _x.board_reg = true;
    mp_exs_known_quests();
    var _n = [MPS_Q_HERBS, MPS_Q_PARCEL];
    for (var _i = 0; _i < 2; _i++) { REQUEST_BOARD_ENTRIES.insert(_n[_i], { randomly_selected: false, requirements: parse_requirements({ completed_quest: MPD_Q, world_fact_is: { mt_ext_on: true } }) }); }
    mp_exs_log("board entries registered");
}

// The board is rebuilt every morning; a road finished today puts the jobs on it at once.
function mp_exs_board_topup() {
    if REQUEST_BOARD == undefined || !mp_exs_done(MPD_Q) { return; }
    var _n = [MPS_Q_HERBS, MPS_Q_PARCEL];
    for (var _i = 0; _i < 2; _i++) {
        if !mp_exs_has(_n[_i]) && REQUEST_BOARD.find_lazy(_n[_i]) == undefined { REQUEST_BOARD.push(_n[_i]); global.mp_exs.topped++; mp_exs_log("board top-up " + _n[_i]); }
    }
}

// The scene's speaker is the Grocer (stand-in speaker, own name and portrait).
function mp_exs_speaker(_sp, _ctx) {
    try {
        if _sp == undefined || string_pos("mt_s1_herz", string(_ctx[$ "conversation_name"] ?? "")) == 0 { return undefined; }
        _sp.name_key = function() { return local_wrap(mp_exfg_fig("kraemer").name); };
        if mp_exfg_asset("spr_portrait_mt_kraemer_neutral") != undefined {
            _sp.portrait_assets = function() { return { sprite: mp_exfg_asset("spr_portrait_mt_kraemer_neutral"), override_sound: undefined, baby: undefined, effect: undefined }; };
        }
        return _sp;
    } catch (_e) { mp_exs_log("speaker", _e); return undefined; }
}

// ---------------------------------------------------------------- talks (called from mp_exfg_talk, MpExtFiguren.gml)

function mp_exs_board_ok() { return global.mp_exs.board_ok && !global.mp_exs.fallback; }

// A story conversation instead of the heart-tier talk, or undefined.
function mp_exs_talk_key(_fid) {
    if _fid == "aelteste" {
        if mp_exs_done(MPD_Q) && !mp_exs_has(MPS_Q_HELLO) { return "mt_s1_hello_offer"; }
        if mp_exs_done(MPS_Q_HELLO) && !mp_exs_board_ok() && (!mp_exs_has(MPS_Q_HERBS) || !mp_exs_has(MPS_Q_PARCEL)) { return "mt_s1_jobs_offer"; }
    }
    if _fid == "kraemer" && mp_ext_stage_ok(MPS_Q_HERBS) != undefined { return "mt_s1_herbs_turn_in"; }
    if _fid == "bau" && mp_exs_stage(MPS_Q_PARCEL) == 0 { return "mt_s1_parcel_give"; }
    return undefined;
}

function mp_exs_start(_q) {
    if mp_exs_has(_q) { return; }
    QUEST_LOG.start(_q);
    create_quest_popup(_q);
    mp_prog_board_drop(_q);
}

function mp_exs_hello_count() {
    var _n = 0, _f = ["bau", "kraemer", "aelteste"];
    for (var _i = 0; _i < 3; _i++) { if mp_exs_fact("mt_s1_hello_" + _f[_i]) { _n++; } }
    return _n;
}

// The conversation is over. Turning in happens here, at the one who talked (it is her items), so it can not run twice.
function mp_exs_after_talk(_fid, _key) {
    var _hello = mp_exs_active(MPS_Q_HELLO);
    if _key == "mt_s1_hello_offer" { mp_exs_start(MPS_Q_HELLO); }
    if _key == "mt_s1_jobs_offer" { mp_exs_start(MPS_Q_HERBS); mp_exs_start(MPS_Q_PARCEL); }
    if _key == "mt_s1_herbs_turn_in" { mp_ext_progress(MPS_Q_HERBS); }
    if _key == "mt_s1_parcel_give" { mp_ext_progress(MPS_Q_PARCEL); }
    if _hello && _key != "mt_s1_hello_offer" {
        T2R.write("mt_s1_hello_" + _fid, true);
        mp_exs_note("Greeted " + string(mp_exs_hello_count()) + " of 3");
    }
}

// ---------------------------------------------------------------- the poll

function mp_exs_duo() { return mt_role() != "off" && mp_partner_connected() && is_struct(global[$ "mp_partner"]); }
// Only the host or solo play decides, never the joiner (not even while the host is away: both sides would pay out, or stay stuck at stage 0).
function mp_exs_decider() { return mt_role() != "join" && !mp_world_apply_pending(); }

function mp_exs_pt(_n) {
    var _c = global.mp_exs.pts, _p = _c[$ _n];
    if _p == undefined { var _tp = trellis_point_location_position(MPD_LOC + "/" + _n); _p = { x: floor(_tp.pos.x), y: floor(_tp.pos.y) }; _c[$ _n] = _p; }
    return _p;
}

// Index (0, 1) of the plate a position stands on, or -1.
function mp_exs_plate_at(_x, _y) {
    for (var _i = 0; _i < 2; _i++) {
        var _p = mp_exs_pt("platte_" + string(_i + 1));
        if point_distance(_x, _y, _p.x, _p.y) <= MPS_PLATE_R { return _i; }
    }
    return -1;
}

function mp_exs_plate_inst(_i) {
    for (var _k = 0; _k < instance_number(obj_mp_platte); _k++) { var _o = instance_find(obj_mp_platte, _k); if _o.idx == _i { return _o; } }
    return undefined;
}

function mp_exs_village_step() {
    var _x = global.mp_exs;
    if CURRENT_LOCATION_ID != string_to_location_id(MPD_LOC) { _x.hold = 0; return; }
    var _nb = object("obj_noticeboard");
    if instance_number(_nb) == 0 {
        try { var _b = mp_exs_pt("brett"); instance_create_layer(_b.x, _b.y, "Instances", _nb); mp_exs_log("board placed"); } catch (_e) { mp_exs_log("board", _e); }
    }
    _x.board_ok = instance_number(_nb) > 0;
    var _own = mp_exs_plate_at(obj_ari.x, obj_ari.y), _par = -1, _pp = global[$ "mp_partner"];
    if mp_exs_duo() && is_struct(_pp) && _pp[$ "location_id"] == CURRENT_LOCATION_ID && is_real(_pp[$ "x"]) && is_real(_pp[$ "y"]) { _par = mp_exs_plate_at(_pp.x, _pp.y); }
    _x.pl = [_own, _par];
    for (var _i = 0; _i < 2; _i++) {
        var _o = mp_exs_plate_inst(_i);
        if _o == undefined {
            var _p = mp_exs_pt("platte_" + string(_i + 1));
            _o = instance_create_layer(_p.x, _p.y, "Instances", obj_mp_platte);
            _o.idx = _i;
        }
        var _sp = mp_exfg_asset((_own == _i || _par == _i) ? "spr_prop_empty_plate_wildberry_pie" : "spr_prop_empty_plate_green");
        if _sp != undefined && _o.sprite_index != _sp { _o.sprite_index = _sp; }
    }
    if mp_exs_stage(MPS_Q_TOGETHER) != 0 { _x.hold = 0; _x.shown = -1; return; }
    var _duo = mp_exs_duo(), _on = (_own >= 0 ? 1 : 0) + (_par >= 0 ? 1 : 0), _ok = _duo ? (_own >= 0 && _par >= 0 && _own != _par) : (_own >= 0);
    if _on != _x.shown { if _x.shown >= 0 || _on > 0 { mp_exs_note("Plates pressed: " + string(_on) + " of " + string(_duo ? 2 : 1)); } _x.shown = _on; }
    _x.hold = _ok ? _x.hold + 1 : 0;
    if _x.hold >= MPS_HOLD && mp_exs_decider() {
        _x.hold = 0;
        if mp_ext_progress(MPS_Q_TOGETHER) { T2R.write("mt_s1_done", true); mp_exs_note("The plates click. The old well is open."); }
    }
}

// Both players greeted all three: the host (or solo) completes it, so the reward is paid once.
function mp_exs_hello_step() {
    if mp_exs_active(MPS_Q_HELLO) && mp_exs_hello_count() >= 3 && mp_exs_decider() {
        if mp_ext_progress(MPS_Q_HELLO) { T2R.write("mt_s1_hello_done", true); }
    }
}

// A quest that is done while its fact is missing (the host was away when the joiner finished it, a save from before the fact): the fact only, no second payout.
function mp_exs_catchup() {
    if !mp_exs_decider() { return; }
    if mp_exs_done(MPS_Q_TOGETHER) && !mp_exs_fact("mt_s1_done") { T2R.write("mt_s1_done", true); mp_exs_log("catch-up mt_s1_done"); }
    if mp_exs_done(MPS_Q_HELLO) && !mp_exs_fact("mt_s1_hello_done") { T2R.write("mt_s1_hello_done", true); mp_exs_log("catch-up mt_s1_hello_done"); }
}

function mp_exs_heart_ok() {
    var _h = CLOCK.hour();
    return CURRENT_LOCATION_ID == string_to_location_id(MPD_LOC) && _h >= MPS_HEART_FROM && _h < MPS_HEART_TO && !mp_exs_fact("mt_s1_herz_done")
        && max(mp_exfg_hp("kraemer", "h"), mp_exfg_hp("kraemer", "j")) >= MPS_HEART_PTS;
}

function mp_exs_heart_step() {
    var _s = MPS_SCENE_HEART;
    if mp_exs_heart_ok() && CUTSCENES.contains_key(_s) && !MIST.scene_history.contains(_s) && mp_scene_due_find(_s) == undefined && !MIST.is_running()
        && !mp_world_is_busy() && ANCHOR.get_menu(Menu.Textbox) == undefined && ANCHOR.get_menu(Menu.Popup) == undefined
        && obj_ari.fsm.current_state_id() == PlayerState.Default && CURRENT_LOCATION_ID != LocationId.Dungeon {
        obj_ari.set_idle_simple();
        MIST.request_scene(_s);
        mp_exs_log("heart scene requested");
    }
}

function mp_exs_tick() {
    mp_exs_register();
    var _x = global.mp_exs;
    if !_x.reg || MIST == undefined || !instance_exists(obj_ari) { return; }
    if !_x.labreg { _x.labreg = true; mmapi_debug_register_fn("mp_lab_exs", mp_lab_exs, { description: "slice 1 AP5 village story: status / start / reset / fallback / plate / mail / scene / fact / sprite" }); }
    if !_x.hooked { _x.hooked = true; try { mmapi_filter("dialogue.speaker", mp_exs_speaker); } catch (_e) { mp_exs_log("hook", _e); } }
    if ++_x.f % MPS_POLL != 0 || !mp_ext_on() { return; }
    try { mp_exs_board_register(); mp_exs_board_topup(); mp_exs_village_step(); mp_exs_hello_step(); mp_exs_catchup(); mp_exs_heart_step(); } catch (_e) { mp_exs_log("tick", _e); }
}

// ---------------------------------------------------------------- lab

// ops: status | npc <id> | xy <x,y> | road <days> | start <quest> | done <quest> | reset | fallback <0|1> | plate <1|2> | mail | scene <heart|probe> | fact <name> <0|1> | sprite <name> | board | tp <point>
function mp_lab_exs(_op = "status", _a = "", _b = 0) {
    var _x = global.mp_exs, _r = undefined, _ql = mp_exs_quests();
    try {
        if _op == "start" { QUEST_LOG.start(_a); create_quest_popup(_a); }
        if _op == "fallback" { _x.fallback = (_a == "1" || _a == 1); }
        if _op == "done" { if QUEST_LOG.active.contains_key(_a) { QUEST_LOG.active.remove(_a); } if !QUEST_LOG.completed.contains(_a) { QUEST_LOG.completed.insert(_a); } }
        if _op == "plate" { var _p = mp_exs_pt("platte_" + string(_a)); obj_ari.x = _p.x; obj_ari.y = _p.y; }
        if _op == "tp" { var _t = mp_exs_pt(_a); obj_ari.x = _t.x; obj_ari.y = _t.y; }
        if _op == "mail" { if !ARI.inbox.contains(MPS_LETTER2) { ARI.inbox.push_mail(MPS_LETTER2); } }
        if _op == "scene" { MIST.request_scene(_a == "probe" ? MPS_SCENE_PROBE : MPS_SCENE_HEART); }
        if _op == "fact" { T2R.write(_a, _b == 1); }
        if _op == "road" {                                      // road quest counted as done _a days ago, fixed fact set (no scene)
            if !QUEST_LOG.completed.contains(MPD_Q) { QUEST_LOG.completed.insert(MPD_Q); }
            QUEST_LOG.completion_timestamps.insert(MPD_Q, CALENDAR.time - real(_a == "" ? 0 : _a) * 86400);
            T2R.write(MPD_FACT_FIXED, true);
        }
        if _op == "npc" { var _n = NPCS[string_to_npc_id(_a)]; _r = [_n.location_position.location_id, _n.location_position.pos.x, _n.location_position.pos.y]; }
        if _op == "xy" { var _c = string_split(_a, ","); obj_ari.x = real(_c[0]); obj_ari.y = real(_c[1]); }
        if _op == "sprite" { var _s = mp_exfg_asset(_a); _r = (_s == undefined) ? "none" : [sprite_get_width(_s), sprite_get_height(_s), sprite_get_xoffset(_s), sprite_get_yoffset(_s)]; }
        if _op == "board" { mp_exs_board_topup(); }
        if _op == "reset" {
            for (var _i = 0; _i < array_length(_ql); _i++) {
                if QUEST_LOG.active.contains_key(_ql[_i].q) { QUEST_LOG.active.remove(_ql[_i].q); }
                if QUEST_LOG.completed.contains(_ql[_i].q) { QUEST_LOG.completed.remove(_ql[_i].q); }
            }
            var _sc = [MPS_SCENE_HEART, MPS_SCENE_PROBE];
            for (var _i = 0; _i < 2; _i++) { if MIST.scene_history.contains(_sc[_i]) { MIST.scene_history.remove(_sc[_i]); } }
            var _f = ["mt_s1_hello_bau", "mt_s1_hello_kraemer", "mt_s1_hello_aelteste", "mt_s1_hello_done", "mt_s1_done", "mt_s1_herz_done", "mt_s1_herz_probe_done"];
            for (var _i = 0; _i < array_length(_f); _i++) { T2R.write(_f[_i], false); }
        }
    } catch (_e) { _r = string(_e); }
    var _qs = {}, _bd = [];
    for (var _i = 0; _i < array_length(_ql); _i++) {
        var _n = _ql[_i].q, _q = QUESTS.contains_key(_n) ? QUESTS.get(_n) : undefined;
        _qs[$ _n] = { reg: _q != undefined, tasks: (_q != undefined) ? _q.tasks.count() : -1, rw: (_q != undefined) ? _q.reward_list.count() : -1, act: mp_exs_active(_n), st: mp_exs_stage(_n), done: mp_exs_done(_n) };
    }
    if REQUEST_BOARD != undefined { for (var _i = 0; _i < REQUEST_BOARD.count(); _i++) { array_push(_bd, string(REQUEST_BOARD.get(_i))); } }
    var _pp = global[$ "mp_partner"], _l2 = [0, 0];
    for (var _i = 0; _i < ARI.inbox.contents.count(); _i++) { var _m = ARI.inbox.contents.get(_i); if _m.name == MPS_LETTER2 { _l2[0]++; if _m.items_taken { _l2[1]++; } } }
    return { l2: _l2,
        r: _r, err: _x.err, reg: _x.reg, board_reg: _x.board_reg, board_ok: _x.board_ok, fallback: _x.fallback, q: _qs, board: _bd, topped: _x.topped,
        letter: LETTERS.contains_key(MPS_LETTER2), mail: ARI.inbox.contains(MPS_LETTER2), mails: ARI.inbox.contents.count(),
        hello: mp_exs_hello_count(), done: mp_exs_fact("mt_s1_done"), hello_done: mp_exs_fact("mt_s1_hello_done"), herz: mp_exs_fact("mt_s1_herz_done"),
        scenes: [CUTSCENES.contains_key(MPS_SCENE_HEART), CUTSCENES.contains_key(MPS_SCENE_PROBE)], seen: [MIST.scene_history.contains(MPS_SCENE_HEART), MIST.scene_history.contains(MPS_SCENE_PROBE)],
        plates: instance_number(obj_mp_platte), pl: _x.pl, hold: _x.hold, duo: mp_exs_duo(), decider: mp_exs_decider(),
        px: (is_struct(_pp) ? _pp[$ "x"] : -1), py: (is_struct(_pp) ? _pp[$ "y"] : -1), ploc: (is_struct(_pp) ? _pp[$ "location_id"] : -1),
        hp_k: [mp_exfg_hp("kraemer", "h"), mp_exfg_hp("kraemer", "j")], hour: CLOCK.hour(), loc: CURRENT_LOCATION_ID, day: total_days(), gold: ARI.get_gold(),
        ax: round(obj_ari.x), ay: round(obj_ari.y), role: mt_role(),
        bag: { kraut: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_kraut")), brot: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_brot")), kristall: ARI.inventory.item_id_quantity(string_to_item_id("zz_mt_kristall")) },
    };
}
