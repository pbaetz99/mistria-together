// Romance per player (AP-09, B-09; docs/SYNC_MATRIX-1.0.md N07, S11, S13). With hearts per player (the farm's rule "hearts", fixed
// when the farm is made, MpLobby.gml) each player has her own relationship with every villager, like her hearts (mp_hearts_own):
// <npc>_status and the facts the game derives from it (Npc.gml:463-477), the proposal (AriUtils.gml:623), the dates and their scenes
// stay in her game (MpProgress.gml mp_prog_heart_fact, MpIntro.gml mp_scene_solo). The joiner's statuses and wedding day live in the
// host's save with her figure (MpFarmhand.gml section npc, field st). Date photos stay in each player's own save (date_photos file).
// A villager has one partner in the world: whoever dates, is engaged to or married to X owns X. Each player publishes her own
// (out.json "rs", from mp_bond_publish); a status write that would start or move on a romance with the other's villager keeps the old
// value and shows a hint (mp_rom_veto, called by the T2R.write hook in MpHooks.gml). The host reads the joiner's figure while she is
// away, so X stays hers. Both spouses live in the farmhouse (MpDay.gml mp_roommate_reconcile).
// Migration, once per farm on the host (marker and backup "rmig" in the sidecar): a co-op save from before had one shared status per
// villager on both machines. The player with more heart points with X keeps it (ties: the host); the host gives up his before he
// publishes "rs", the joiner gives up hers when the host's "rs" names the same villager (mp_romance_tick; also the tie-break should
// both ever start at once).

global.mp_rom_farm = undefined;   // the loaded farm's rule hearts ("own"/"shared"); undefined: a New Game not fixed yet, or the title
global.mp_rom_hrt  = undefined;   // joiner: the host's farm value from his state, kept over a link drop
global.mp_rom_mig  = undefined;   // host: { v, was } once this farm's shared statuses were split; was = the host's statuses before
global.mp_rom_scenes = undefined; // the date and proposal scenes (cached once the game data is loaded)
global.mp_rom_sp = "";            // the other player's spouses last seen, and the day: a change starts the roommate check
global.mp_rom_day = -1;
global.mp_rom_poll = -1000;

#macro MP_ROM_POLL_FRAMES 60
#macro MP_ROM_NAMES_MAX   64  // more names than villagers in a state: not one of ours

function mp_rom_love(_s) {
    return is_string(_s) && (_s == "dating" || _s == "fiance" || _s == "spouse");
}

// How far a romance went: 0 none, 1 dating, 2 fiance, 3 spouse. Who went less far gives way (mp_rom_yield).
function mp_rom_rank(_s) {
    return (_s == "spouse") ? 3 : ((_s == "fiance") ? 2 : ((_s == "dating") ? 1 : 0));
}

// Facts that follow one player's relationship status (Npc.gml report_relationship, AriUtils.gml process_proposal), and the children
// facts of her villager marriage (MpChildren.gml mt_kids_fact). A shrine's status stays a world fact.
function mp_rom_fact(_name) {
    if (_name == "has_spouse" || _name == "has_fiance" || _name == "proposed_today" || _name == "disabled_break_up_content") { return true; }
    if (mt_kids_fact(_name)) { return true; }
    if (string_ends_with(_name, "_has_child")) { return mt_fh_has("npc", string_copy(_name, 1, string_length(_name) - 10)); }
    var _suf = ["_status", "_is_best_friend", "_is_dating", "_is_fiance", "_is_spouse", "_is_partner", "_is_ex"];
    for (var _i = 0; _i < array_length(_suf); _i++) {
        if (string_ends_with(_name, _suf[_i])) { return mt_fh_has("npc", string_copy(_name, 1, string_length(_name) - string_length(_suf[_i]))); }
    }
    return false;
}

// A date's scene (Dates.gml DATES[].cutscene) or a villager's proposal (Npc.gml proposal_cutscene, else the name): one player's.
function mp_rom_scene(_sc) {
    if (!is_string(_sc)) { return false; }
    if (string_ends_with(_sc, "_proposal") || _sc == "great_bird_0" || _sc == "great_bird_1") { return true; } // the dreams of her spouse's child (MpChildren.gml)
    // the tutorials of her own date and engagement: their text names her partner (TextboxMenu.gml:127-133 crashes without one)
    if (_sc == "elsie_dating_tutorial" || _sc == "engagement_tutorial") { return true; }
    var _c = global.mp_rom_scenes;
    if (_c == undefined) {
        if (DATES == undefined || NPC_PROTOTYPES == undefined) { return false; } // before the game data: asked again later
        _c = {};
        for (var _i = 0; _i < Date.LEN; _i++) {
            var _d = DATES[_i];
            if (is_struct(_d) && is_string(_d[$ "cutscene"])) { _c[$ _d.cutscene] = true; }
        }
        for (var _n = 0; _n < NpcId.LEN; _n++) {
            var _p = NPC_PROTOTYPES[_n][$ "proposal_cutscene"];
            if (is_string(_p)) { _c[$ _p] = true; }
        }
        global.mp_rom_scenes = _c;
    }
    return _c[$ _sc] == true;
}

// The farm's rule hearts: the loaded farm's value, or for a New Game the host's choice for new farms, fixed as soon as the world runs
// (the sidecar keeps it, mp_rom_save).
function mp_rom_farm_hearts() {
    if (global.mp_rom_farm != undefined) { return global.mp_rom_farm; }
    var _v = mt_rule_farm_value("hearts", undefined, mt_rule("hearts"));
    if (instance_exists(obj_ari)) { global.mp_rom_farm = _v; }
    return _v;
}

// Hearts and romance shared on this farm: the host's farm value; the joiner follows his "hrt".
function mp_rom_shared() {
    if (mt_role() != "join") { return mp_rom_farm_hearts() == "shared"; }
    var _p = global.mp_partner;
    if (_p != undefined) { global.mp_rom_hrt = _p[$ "hrt"]; }
    return global.mp_rom_hrt == "shared";
}

// The other player's romances from her state (trust boundary): only villagers the game knows, only a romance. Always a new struct.
function mp_rom_clean(_raw) {
    var _o = {};
    if (!is_struct(_raw)) { return _o; }
    var _ks = struct_get_names(_raw);
    if (array_length(_ks) > MP_ROM_NAMES_MAX) { return _o; }
    var _one = {}; // one spouse and one fiance at most, as the game allows (ARI.spouse(), ARI.fiance())
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _v = _raw[$ _ks[_i]];
        if (!mp_rom_love(_v) || !mt_fh_has("npc", _ks[_i]) || (_v != "dating" && _one[$ _v] == true)) { continue; }
        _one[$ _v] = true;
        _o[$ _ks[_i]] = _v;
    }
    return _o;
}

// The joiner's figure in this save: the newest one with the section npc (a save holds up to MT_FH_FIGS_MAX, old guests too), or undefined.
function mp_rom_fig(_figs) {
    var _best = undefined;
    if (!is_array(_figs)) { return _best; }
    for (var _f = 0; _f < array_length(_figs); _f++) {
        var _en = _figs[_f];
        var _np = (is_struct(_en) && is_struct(_en[$ "sec"]) && is_struct(_en.sec[$ "npc"])) ? _en.sec.npc[$ "npcs"] : undefined;
        if (is_struct(_np) && (_best == undefined || (_en[$ "cal"] ?? -1) > (_best.cal ?? -1))) { _best = { cal: _en[$ "cal"], npcs: _np }; }
    }
    return _best;
}

// Her romances in her figure (MpFarmhand.gml section npc, field st; checked when it came in).
function mp_rom_from_figs(_figs) {
    var _o = {};
    var _fg = mp_rom_fig(_figs);
    if (_fg == undefined) { return _o; }
    var _ks = struct_get_names(_fg.npcs);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _st = is_struct(_fg.npcs[$ _ks[_i]]) ? _fg.npcs[$ _ks[_i]][$ "st"] : undefined;
        if (mp_rom_love(_st)) { _o[$ _ks[_i]] = _st; }
    }
    return mp_rom_clean(_o);
}

// Her heart points per villager from her figure, or undefined without one.
function mp_rom_figs_hp(_figs) {
    var _fg = mp_rom_fig(_figs);
    if (_fg == undefined) { return undefined; }
    var _o = {};
    var _ks = struct_get_names(_fg.npcs);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _hp = is_struct(_fg.npcs[$ _ks[_i]]) ? _fg.npcs[$ _ks[_i]][$ "hp"] : undefined;
        if (is_real(_hp)) { _o[$ _ks[_i]] = _hp; }
    }
    return _o;
}

// The other player's romances: her live state; the host without it (she is away) reads her figure. The joiner only the live host.
function mp_rom_other() {
    var _p = global.mp_partner;
    if (_p != undefined && is_struct(_p[$ "rs"])) { return mp_rom_clean(_p.rs); }
    if (mt_role() == "join") { return {}; }
    return mp_rom_from_figs(mt_fh_store());
}

// Villager _npc (name) is in the other player's romance (_other: mp_rom_other). The host keeps one both claim.
function mp_rom_taken(_npc, _other) {
    if (!mp_hearts_own() || !mp_rom_love(_other[$ _npc])) { return false; }
    return mt_role() == "join" || !mp_rom_love(T2R.read(_npc + "_status"));
}

// The T2R.write hook (MpHooks.gml): no write starts or moves on a romance with a villager the other player holds. A love status
// keeps its old value with a short hint; an ex mark (process_proposal, AriUtils.gml:623) keeps it quietly. Friendship statuses
// (best_friend and the rest) and clearing pass for both.
function mp_rom_veto(_name, _value) {
    if (!is_string(_name)) { return _value; }
    var _cut = 0;
    if (string_ends_with(_name, "_status")) { _cut = mp_rom_love(_value) ? 7 : 0; }
    else if (string_ends_with(_name, "_is_ex")) { _cut = (_value == true) ? 6 : 0; }
    if (_cut == 0) { return _value; }
    var _npc = string_copy(_name, 1, string_length(_name) - _cut);
    // Engaged or married to the other player (MpMarriage.gml, AP-13): no villager engagement or wedding either.
    if (_cut == 7 && (_value == "fiance" || _value == "spouse") && mt_fh_has("npc", _npc) && mp_mar_bonded()) {
        show_debug_message("[MT] romance: bonded with the partner, " + _name + " stays " + string(T2R.read(_name)));
        return T2R.read(_name);
    }
    if (!mt_fh_has("npc", _npc) || !mp_rom_taken(_npc, mp_rom_other())) { return _value; }
    var _old = T2R.read(_name);
    show_debug_message("[MT] romance: " + _npc + " is with the partner, " + _name + " stays " + string(_old));
    if (_cut == 7) { mp_rom_hint(_npc); }
    return _old;
}

// Before any scene: the ring to a villager the other player holds does nothing but the hint. The ring is only used up by the
// proposal scene, so it stays in the inventory. Bound to the interaction (mp_rom_install). The date invitation needs no wrap: its
// prompt asks can_go_on_dates first (par_NPC.gml), which mp_rom_can_date answers.
function mp_rom_npc_call() {
    if (mp_mar_bonded()) { mp_mar_toast("rom_bonded", [mt_partner_name()]); return; } // either-or with the partner (AP-13)
    var _npc = npc_id_to_string(self.__mt_npc);
    if (mp_rom_taken(_npc, mp_rom_other())) { mp_rom_hint(_npc); return; }
    self.__mt_rom();
}

// Npc.can_go_on_dates for a villager the other player holds is false: no invitation prompt, and the calendar's date list
// (npc_date_eligibility, EodMenu.gml) leaves them out as it does any villager one cannot date. Bound to the Npc (mp_rom_install).
function mp_rom_can_date() {
    return self.__mt_cgd() && !mp_rom_taken(npc_id_to_string(self.id), mp_rom_other());
}

// The scene gate (MpIntro.gml mp_scene_request): a heart scene with the romantic choice for a villager the other player holds
// does not start (the choice is the "bouquet": it would make them date). The gate refuses it like a played scene (mp_scene_skip).
function mp_rom_scene_locked(_sc) {
    if (!mp_hearts_own()) { return false; }
    var _c = CUTSCENES.get(_sc);
    var _id = is_struct(_c) ? _c[$ "romantic_choice_warning"] : undefined;
    if (!is_real(_id)) { return false; }
    var _npc = npc_id_to_string(_id);
    if (!mp_rom_taken(_npc, mp_rom_other())) { return false; }
    show_debug_message("[MT] romance: scene " + _sc + " waits, " + _npc + " is with the partner");
    mp_rom_hint(_npc);
    return true;
}

// Each tick, cheap once done: wrap the ring prompt of each villager in the room, and every villager's can_go_on_dates.
function mp_rom_install() {
    for (var _i = 0; _i < array_length(NPCS); _i++) {
        var _n = NPCS[_i];
        if (_n[$ "__mt_cgd"] == undefined) { _n.__mt_cgd = _n.can_go_on_dates; _n.can_go_on_dates = method(_n, mp_rom_can_date); }
    }
    // Instance fields as the fish trap reads them (MpProgress.gml mp_prog_ftrap_install); the mark sits on the interaction struct.
    var _c = instance_number(par_NPC);
    for (var _k = 0; _k < _c; _k++) {
        var _inst = instance_find(par_NPC, _k);
        var _list = (_inst == undefined) ? undefined : _inst[$ "interactions"];
        if (_list == undefined) { continue; } // not created yet: the next tick
        for (var _j = 0; _j < _list.count(); _j++) {
            var _in = _list.get(_j);
            if (_in[$ "local_key"] != "misc_local/propose" || _in[$ "__mt_rom"] != undefined) { continue; }
            _in.__mt_rom = _in.callback;
            _in.__mt_npc = _inst.npc_id;
            _in.callback = method(_in, mp_rom_npc_call);
        }
    }
}

// Our own romances: villager name -> status.
function mp_rom_mine() {
    var _o = {};
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _n = npc_id_to_string(_i);
        var _s = T2R.read(_n + "_status");
        if (mp_rom_love(_s)) { _o[$ _n] = _s; }
    }
    return _o;
}

// Migration: the host's romances from the shared time (_mine) against her heart points (_hp_other) and his (_hp_mine), name -> hp.
// Returns the names the host gives up: where she has more (ties stay with the host).
function mp_rom_migrate_plan(_mine, _hp_mine, _hp_other) {
    var _lose = [];
    var _ks = struct_get_names(_mine);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if ((_hp_other[$ _ks[_i]] ?? 0) > (_hp_mine[$ _ks[_i]] ?? 0)) { array_push(_lose, _ks[_i]); }
    }
    return _lose;
}

// Our romances the other player holds too: we give way where she went further, or as far when we are the joiner (ties: the host).
function mp_rom_yield(_mine, _other, _joiner) {
    var _out = [];
    var _ks = struct_get_names(_mine);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _d = mp_rom_rank(_other[$ _ks[_i]]) - mp_rom_rank(_mine[$ _ks[_i]]);
        if (mp_rom_love(_other[$ _ks[_i]]) && (_d > 0 || (_d == 0 && _joiner))) { array_push(_out, _ks[_i]); }
    }
    return _out;
}

function mp_rom_hint(_npc) {
    try {
        mp_mar_toast("rom_taken", [local_get(NPC_PROTOTYPES[string_to_npc_id(_npc)].name), mt_partner_name()]);
    } catch (_e) { show_debug_message("[MT] romance hint failed: " + string(_e)); }
}

// One romance given up (migration, or the host's win): the villager is as before the first date, a wedding day with them goes.
function mp_rom_clear(_npc) {
    var _k = _npc + "_status";
    if (T2R.read(_k) == "fiance") { ARI.wedding_date = undefined; }
    T2R.write(_k, undefined);
    NPCS[string_to_npc_id(_npc)].report_relationship();
    global.mp_roommate_due = true;
    mt_kids_orphans(); // it was the spouse: born children go to the farm's list, one on the way goes (MpChildren.gml)
}

// Host, once per farm: split the statuses of the shared time by heart points. Her heart points come with her figure on this farm
// (MpFarmhandNet.gml), so it waits for her in the session; without the figure store (farmhand off) the host keeps them all.
function mp_rom_migrate() {
    if (global.mp_rom_mig != undefined) { return; }
    var _mine = mp_rom_mine();
    var _hp = mp_rom_figs_hp(mt_fh_store());
    if (struct_names_count(_mine) > 0 && mt_fh_enabled() && (_hp == undefined || global.mp_partner == undefined)) { return; }
    var _hm = {};
    var _ks = struct_get_names(_mine);
    for (var _i = 0; _i < array_length(_ks); _i++) { _hm[$ _ks[_i]] = NPCS[string_to_npc_id(_ks[_i])].heart_points; }
    var _lose = mp_rom_migrate_plan(_mine, _hm, _hp ?? {});
    global.mp_rom_mig = { v: 1, was: _mine }; // the marker, and the statuses as they were (to undo by hand)
    for (var _l = 0; _l < array_length(_lose); _l++) { mp_rom_clear(_lose[_l]); }
    show_debug_message("[MT] romance: split per player, kept " + string(array_length(_ks) - array_length(_lose)) + ", gave up " + string(_lose));
}

// The other player's spouses (name -> true): they live in the farmhouse too (MpDay.gml mp_roommate_reconcile).
function mp_rom_spouses() {
    var _o = {};
    if (!mp_hearts_own()) { return _o; }
    var _other = mp_rom_other();
    var _ks = struct_get_names(_other);
    for (var _i = 0; _i < array_length(_ks); _i++) { if (_other[$ _ks[_i]] == "spouse") { _o[$ _ks[_i]] = true; } }
    if (_o[$ "juniper"] == true) { _o.dozy = true; }      // their pets move in with them (Npc.gml:633 is_roommate)
    if (_o[$ "hayden"] == true) { _o.henrietta = true; }
    return _o;
}

// Sync tick (MpBoot.gml, a role is on): the host's migration, the joiner's yield, and the other's spouse in the farmhouse once a day.
function mp_romance_tick() {
    if (!instance_exists(obj_ari)) { return; }
    try { mp_rom_install(); } catch (_e) { show_debug_message("[MT] romance install failed: " + string(_e)); }
    if (mp_world_is_busy() || !mp_hearts_own()) { return; }
    var _fc = mp_mar_fc();
    if (_fc - global.mp_rom_poll < MP_ROM_POLL_FRAMES) { return; }
    global.mp_rom_poll = _fc;
    try {
        var _host = (mt_role() == "host");
        if (_host) { mp_rom_migrate(); }
        if (!_host || global.mp_rom_mig != undefined) { // after the split; the host only against her live state
            var _p = global.mp_partner;
            var _y = (_host && (_p == undefined || !is_struct(_p[$ "rs"]))) ? [] : mp_rom_yield(mp_rom_mine(), mp_rom_other(), !_host);
            for (var _i = 0; _i < array_length(_y); _i++) {
                show_debug_message("[MT] romance: " + _y[_i] + " stays with the partner");
                mp_rom_clear(_y[_i]);
                mp_rom_hint(_y[_i]);
            }
        }
        var _spn = struct_get_names(mp_rom_spouses()), _sp = "";
        for (var _s = 0; _s < array_length(_spn); _s++) { _sp += _spn[_s] + ","; }
        var _day = CALENDAR.time div days(1);
        if (_sp != global.mp_rom_sp || _day != global.mp_rom_day) {
            global.mp_rom_sp = _sp;
            global.mp_rom_day = _day;
            if (_sp != "") { global.mp_roommate_due = true; }
        }
        if (_host && global.mp_roommate_due) { // the joiner's own check runs in mp_joiner_day_tick (MpDay.gml)
            global.mp_roommate_due = false;
            mp_roommate_reconcile();
        }
        mp_scene_owed_poll(); // her own heart scenes whose shared quest the partner finished (MpSceneCatchup.gml)
    } catch (_e) { mp_prog_err("romance", _e); }
}

// out.json (from mp_bond_publish): our romances, the host's only once his farm is split, and the host's farm value.
function mp_rom_publish(_s) {
    var _host = (mt_role() == "host");
    _s.rs = (mp_hearts_own() && (!_host || global.mp_rom_mig != undefined)) ? mp_rom_mine() : undefined;
    _s.hrt = _host ? mp_rom_farm_hearts() : undefined;
}

// The sidecar (MpMenu.gml mt_modsave_data): the farm value and the migration marker. The joiner's save follows the host, writes none.
function mp_rom_save(_d) {
    if (mt_role() == "join") { return; }
    _d.hrt = mp_rom_farm_hearts();
    if (global.mp_rom_mig != undefined) { _d.rmig = global.mp_rom_mig; }
}

// From mp_bond_load: a loaded sidecar, or undefined on the title. A farm saved before the rule existed has hearts per player (5.5.8).
function mp_rom_load(_data) {
    global.mp_rom_hrt = undefined;
    global.mp_rom_sp = "";
    global.mp_rom_day = -1;
    if (!is_struct(_data)) { global.mp_rom_farm = undefined; global.mp_rom_mig = undefined; return; }
    global.mp_rom_farm = mt_rule_farm_value("hearts", _data[$ "hrt"] ?? mt_rules_spec().hearts.def, undefined);
    global.mp_rom_mig = is_struct(_data[$ "rmig"]) ? _data.rmig : undefined;
}

// Co-op tab (MpMenu.gml): the host's choice for new farms; the note says what holds on this farm.
function mt_rule_hearts_shared() { return mt_rule("hearts") == "shared"; }
function mt_toggle_hearts_shared() { mt_rule_set("hearts", mt_rule_hearts_shared() ? "own" : "shared"); }
