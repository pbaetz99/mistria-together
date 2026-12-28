// Festivals for two (AP-20, plans/prod1-vollrelease.md, matrix GM-S15). The game's festivals (Festivals.gml, fiddle festivals.toml):
// - spring (spring 17) and harvest (fall 10): gather contest. The morning scene counts what a player brought in (the quest's gather
//   stage, QuestLog.gml:160-179); its tier picks the placement scene in town (Festivals.gml:222), the decor, the stand and the prizes.
// - animal (winter 10): judging of one small and one large animal chosen at the stand. The turn-in plays the_animal_festival, which
//   reads the choice (Std.gml:235-258); then the quest scores it and pays the prize (QuestLog.gml:122-158).
// - shooting_star (summer 28): no contest; each player's own date or solo scene (Festivals.gml:226-250) stays as it is.
// The host's rule fest (MpLobby.gml, mt_rule_fest_team):
// - competitive (default): each player enters herself. The higher score keeps its tier and prize; the other gets what the game gives a
//   loser: tier 0 ("no place", no prize). A tie keeps both (nobody lost).
// - team: one entry for the farm. Gather: both counts add up, both see the farm's placement. Its prizes are furniture for the farm, so
//   they come once (with the host); she keeps the personal ones (player cosmetics, spring's flower crown). Animal: the farm enters its
//   better animal per size (a tie: the host's); the prize is that animal's (statue, animal cosmetic, plushies), once, with its owner.
// The farm's chests and ground items are the host's copy of the farm: the host's count holds them, the joiner's count is her pockets.
// Entries go to the host ("fen"), the host judges and sends the joiner her tiers ("fvd"), both once (MpMutations.gml mp_ev_person_once).
// A placement waits ("Waiting for ...") for the verdict and for the partner in the festival's room ("Play alone" frees it). The joiner
// waits for a connected host however late he counts; a host gone for MT_FEST_WAIT_MS leaves her the game's own result.

#macro MT_FEST_WAIT_MS  30000  // how long an entry waits for the partner's entry (host) or a dropped host (joiner)
#macro MT_FEST_RESEND_MS 10000 // joiner without a verdict: her entry again (a verdict lost to a restart)
#macro MT_FEST_TIER_MAX 9      // the game's tier lists have 4 or 5 tiers; a partner's number above this is cut
#macro MT_FEST_ANIMAL_SEL ["festival_selected_small_animal", "festival_selected_large_animal"] // AnimalSize order (AnimalUtils.gml:62)

global.mt_fest = global[$ "mt_fest"] ?? { d: -1, f: "" };

// The contest of a festival (festival_id_to_string), or undefined: none.
function mt_fest_spec(_f) {
    if (_f == "spring")  { return { kind: "gather", q: "the_spring_festival",  key: "spring_festival",  n: 1 }; }
    if (_f == "harvest") { return { kind: "gather", q: "the_harvest_festival", key: "harvest_festival", n: 1 }; }
    if (_f == "animal")  { return { kind: "animal", q: "the_animal_festival",  key: "",                 n: 2 }; }
    return undefined;
}

// me: her entry, an array of { s: score, t: the tier her own game gives it } per slot; t0: when it was made. pa: the joiner's entry (host),
// paf: hers is final. fz: her own entry is final. vd/ve: the joiner's tiers and the entry they judged (sent by the host / received).
// vh: the host's entry with the verdict (joiner). ht: the tiers the host applied to himself. tm: team. ap: her result is settled (applied,
// or none comes). r: the role it was made for.
function mt_fest_new(_d, _f) {
    return { d: _d, f: _f, r: mt_role(), me: undefined, t0: 0, pa: undefined, paf: false, fz: false, vd: undefined, ve: undefined, vh: undefined,
             vs: "", ht: undefined, tm: false, ap: false };
}

// Today's state; a new day, another festival or another role (a new session) starts a clean one.
function mt_fest_state() {
    var _i = todays_festival();
    var _f = (_i == undefined) ? "" : festival_id_to_string(_i);
    var _d = total_days();
    var _r = mt_role(); // a moment of "off" (a drop) keeps the day's entries
    if (global.mt_fest.d != _d || global.mt_fest.f != _f || (_r != "off" && global.mt_fest[$ "r"] != _r)) { global.mt_fest = mt_fest_new(_d, _f); }
    return global.mt_fest;
}

// Pure. _h, _j: the host's and the joiner's entry (or undefined: none). _tt: the tier of the summed score (team gather). Returns
// { h, j }: the tier each one keeps per slot.
function mt_fest_judge(_kind, _team, _h, _j, _tt) {
    var _n = is_array(_h) ? array_length(_h) : (is_array(_j) ? array_length(_j) : 0);
    var _rh = [], _rj = [];
    for (var _i = 0; _i < _n; _i++) {
        var _a = is_array(_h) ? _h[_i] : undefined;
        var _b = is_array(_j) ? _j[_i] : undefined;
        var _th = (_a != undefined) ? _a.t : 0;
        var _tj = (_b != undefined) ? _b.t : 0;
        if (_a != undefined && _b != undefined) {
            if (_team && _kind == "gather") { _th = _tt; _tj = _tt; }
            else if (_a.s > _b.s || (_team && _a.s == _b.s)) { _tj = 0; }
            else if (_b.s > _a.s) { _th = 0; }
        }
        if (is_array(_h)) { array_push(_rh, _th); }
        if (is_array(_j)) { array_push(_rj, _tj); }
    }
    return { h: _rh, j: _rj };
}

// The partner's entry checked: _n slots of { s >= 0, t in 0..MT_FEST_TIER_MAX }, else undefined.
function mt_fest_entry_ok(_e, _n) {
    if (!is_array(_e) || array_length(_e) != _n) { return undefined; }
    var _out = [];
    for (var _i = 0; _i < _n; _i++) {
        var _x = _e[_i];
        if (!is_struct(_x) || !mt_is_number(_x[$ "s"]) || !mt_is_number(_x[$ "t"])) { return undefined; }
        array_push(_out, { s: max(0, floor(_x.s)), t: clamp(floor(_x.t), 0, MT_FEST_TIER_MAX) });
    }
    return _out;
}

// Entries or tiers alike. Not by json_stringify: the game's runtime prints a floored 12 as 12.0 and a game value as 12 (lab 13.12.2026).
function mt_fest_same(_a, _b) {
    if (!is_array(_a) || !is_array(_b) || array_length(_a) != array_length(_b)) { return false; }
    for (var _i = 0; _i < array_length(_a); _i++) {
        var _x = _a[_i], _y = _b[_i];
        if (is_struct(_x)) {
            if (!is_struct(_y) || _x.s != _y.s || _x.t != _y.t) { return false; }
        } else if (_x != _y) { return false; }
    }
    return true;
}

function mt_fest_tiers_ok(_r, _n) {
    if (!is_array(_r) || array_length(_r) != _n) { return undefined; }
    var _out = [];
    for (var _i = 0; _i < _n; _i++) {
        if (!mt_is_number(_r[_i])) { return undefined; }
        array_push(_out, clamp(floor(_r[_i]), 0, MT_FEST_TIER_MAX));
    }
    return _out;
}

// The tier the game gives _score in this contest (score_to_tier_reward_index, QuestUtils.gml:131; gather counts her best so far).
function mt_fest_tier(_sp, _score) {
    var _rl = QUESTS.get(_sp.q).reward_list;
    for (var _i = 0; _i < _rl.count(); _i++) {
        var _r = _rl.get(_i);
        if (_r.type == QuestRewardType.Tiers) { return score_to_tier_reward_index(_r, _score, (_sp.kind == "gather") ? ARI : undefined); }
    }
    return 0;
}

function mt_fest_count(_slots, _id) {
    var _n = 0;
    for (var _i = 0; _i < _slots.count(); _i++) {
        var _s = _slots.get(_i);
        if (_s.item != undefined && _s.item.item_id == _id) { _n += _s.count; }
    }
    return _n;
}

// Her choice at the stand per size, scored as the judging scene does; none chosen: 0.
function mt_fest_animal_entry(_sp) {
    var _out = [], _keys = MT_FEST_ANIMAL_SEL;
    for (var _i = 0; _i < 2; _i++) {
        var _idx = ARI.quest_artifacts.get(_keys[_i]);
        var _an = (_idx == undefined) ? undefined : find_animal(_idx, true);
        var _s = (_an == undefined) ? 0 : animal_festival_score(_an.tier(), points_to_animal_heart_level(_an.heart_points));
        array_push(_out, { s: _s, t: (_an == undefined) ? 0 : mt_fest_tier(_sp, _s) });
    }
    return _out;
}

// A new entry of hers; the joiner sends it.
function mt_fest_set_entry(_st, _e) {
    if (mt_fest_same(_e, _st.me)) { return; }
    _st.me = _e;
    _st.t0 = current_time();
    if (mt_role() == "join") { mp_emit_event({ k: "fen", f: _st.f, d: _st.d, e: _e, fin: _st.fz }); }
}

function mt_fest_verdict(_st, _sp) {
    var _tt = 0;
    if (_st.tm && _sp.kind == "gather" && _st.me != undefined && _st.pa != undefined) { _tt = mt_fest_tier(_sp, _st.me[0].s + _st.pa[0].s); }
    return mt_fest_judge(_sp.kind, _st.tm, _st.me, _st.pa, _tt);
}

// Every sync tick with a role (MpManager.gml mp_tick).
function mt_fest_tick() {
    var _st = mt_fest_state();
    var _sp = mt_fest_spec(_st.f);
    if (_sp == undefined) { return; }
    if (_sp.kind == "animal" && !_st.fz && QUEST_LOG.active.contains_key(_sp.q)) { mt_fest_set_entry(_st, mt_fest_animal_entry(_sp)); }
    if (_sp.kind == "gather") { mt_fest_rearm(_sp); }
    if (!mp_is_host()) {
        // a connected host is one of ours (version lock): his verdict decides, however late he counts; a host who is gone: the game's own result
        if (mp_partner_connected()) { _st.dc = undefined; } else if (_st[$ "dc"] == undefined) { _st.dc = current_time(); } // a short drop settles nothing
        if (_sp.kind == "gather" && _st.me != undefined && !_st.ap && _st[$ "dc"] != undefined && current_time() - _st.dc >= MT_FEST_WAIT_MS) { _st.ap = true; }
        // still no verdict (lost to a restart): her entry again, the host answers again (mt_fest_on_event)
        if (_sp.kind == "gather" && _st.me != undefined && !_st.ap && _st[$ "dc"] == undefined && current_time() - (_st[$ "rs"] ?? _st.t0) >= MT_FEST_RESEND_MS) {
            _st.rs = current_time();
            mp_emit_event({ k: "fen", f: _st.f, d: _st.d, e: _st.me, fin: _st.fz });
        }
        return;
    }
    if (_st.me == undefined) { return; }
    if (!_st.fz) { _st.tm = mt_rule_fest_team(); }
    var _open = QUEST_LOG.active.contains_key(_sp.q); // gather: his placement has not played yet, his result can still change
    if (_sp.kind == "gather" && (_st.ap || _st.pa != undefined || !mp_partner_connected() || current_time() - _st.t0 >= MT_FEST_WAIT_MS)) {
        _st.fz = true;
        _st.ap = true;
        var _own = mt_fest_verdict(_st, _sp).h;
        if (_open && (_st.ht == undefined || !mt_fest_same(_own, _st.ht))) { // her late entry judges him again while he has not played it
            _st.ht = _own;
            mt_fest_apply(_sp, _own);
            mt_fest_tell(_st, _own, _st.pa);
        }
    }
    if (_st.pa == undefined) { return; }
    var _r = mt_fest_verdict(_st, _sp).j;
    if (_sp.kind == "gather" && !_open && _st.ht != undefined) { // his placement played: his result stands, one winner
        if (_st.tm) { _r = _st.ht; }
        else if (_st.ht[0] > 0 && _r[0] > 0 && _st.pa[0].s > _st.me[0].s) { _r = [0]; }
    }
    var _sig = json_stringify(_r) + json_stringify(_st.pa) + json_stringify(_st.me) + string(_st.tm);
    if (_sig == _st.vs) { return; }
    _st.vs = _sig;
    mp_emit_event({ k: "fvd", f: _st.f, d: _st.d, r: _r, e: _st.pa, he: _st.me, tm: _st.tm });
}

// Her tiers. Gather: the artifact the placement scene, the decor, the stand and the prizes read (only while the quest is open). Animal:
// a lost size's choice is withdrawn before the judging scene, so it scores none (the game's "no place", no prize).
// _other: the partner's entry; a lost animal is one a partner's real entry beat (a verdict of 0 against nothing withdraws nothing).
function mt_fest_apply(_sp, _tiers, _other) {
    global.mt_fest.ap = true;
    if (_sp.kind == "gather") {
        if (!QUEST_LOG.active.contains_key(_sp.q)) { return; }
        var _res = FESTIVALS[todays_festival()].prototype.challenges[0].tier_results;
        var _t = clamp(_tiers[0], 0, array_length(_res) - 1); // the game indexes its lists with it (Festivals.gml:222)
        var _a = ARI.ensure_quest_artifact(_sp.key);
        if (_a.last_tier == _t) { return; }
        _a.last_tier = _t;
        mt_fest_fix_trigger(_sp);
        return;
    }
    var _keys = MT_FEST_ANIMAL_SEL;
    for (var _i = 0; _i < array_length(_tiers); _i++) {
        if (_tiers[_i] == 0 && is_array(_other) && _other[_i].s > 0) { ARI.quest_artifacts.try_take(_keys[_i]); }
    }
}

// Won: a higher score somewhere and nowhere lower or cut; lost: lower or cut somewhere and nowhere higher; else (a tie) nothing.
function mt_fest_tell(_st, _tiers, _other) {
    if (!is_array(_other)) { return; } // judged alone: nothing to tell
    if (_st.tm) { mt_sorter_toast(mt_tr("fest_team", [mt_partner_name()])); return; }
    var _lo = false, _hi = false;
    for (var _i = 0; _i < array_length(_tiers); _i++) {
        if (_tiers[_i] < _st.me[_i].t || _st.me[_i].s < _other[_i].s) { _lo = true; }
        else if (_st.me[_i].s > _other[_i].s) { _hi = true; }
    }
    if (_lo && !_hi) { mt_sorter_toast(mt_tr("fest_lost", [mt_partner_name()])); }
    else if (_hi && !_lo) { mt_sorter_toast(mt_tr("fest_won", [mt_partner_name()])); }
}

// true: the event was ours (MpMutations.gml mp_apply_one_event). Only today's festival and only from the partner: the host takes her
// entry, the joiner the verdict of the host she plays with, and only for the entry she has.
function mt_fest_on_event(_ev, _pid) {
    var _k = _ev[$ "k"];
    if (_k != "fen" && _k != "fvd") { return false; }
    var _p = global.mp_partner;
    if (!is_struct(_p) || _p[$ "player_id"] != _pid) { return true; }
    var _st = mt_fest_state();
    var _sp = mt_fest_spec(_st.f);
    if (_sp == undefined || _ev[$ "f"] != _st.f || _ev[$ "d"] != _st.d) { return true; }
    if (_k == "fen") {
        if (!mp_is_host()) { return true; }
        _st.vs = ""; // she asks again: the verdict goes out again (mt_fest_tick)
        if (_st.paf) { return true; }
        var _e = mt_fest_entry_ok(_ev[$ "e"], _sp.n);
        if (_e == undefined) { return true; }
        _st.pa = _e;
        if (_ev[$ "fin"] == true) { _st.paf = true; _st.fz = true; } // her judging ran with the host's entry as it is now
        return true;
    }
    if (mp_is_host() || _p[$ "whost"] != true) { return true; }
    var _r = mt_fest_tiers_ok(_ev[$ "r"], _sp.n);
    var _je = mt_fest_entry_ok(_ev[$ "e"], _sp.n);
    var _he = mt_fest_entry_ok(_ev[$ "he"], _sp.n);
    if (_r == undefined || _je == undefined || _he == undefined) { return true; }
    _st.vd = _r;
    _st.ve = _je;
    _st.vh = _he;
    _st.tm = _ev[$ "tm"] == true;
    if (_sp.kind == "gather" && mt_fest_same(_je, _st.me)) {
        var _was = ARI.ensure_quest_artifact(_sp.key).last_tier;
        var _ap = _st.ap;
        mt_fest_apply(_sp, _r, _he);
        if (!_ap || _was != ARI.ensure_quest_artifact(_sp.key).last_tier) { mt_fest_tell(_st, _r, _he); }
    }
    return true;
}

// MpIntro.gml mp_scene_gate, in a session: "wait" holds a placement back, "" lets the gate go on. The judging scene is her turn-in.
function mt_fest_gate(_sc) {
    var _st = mt_fest_state();
    var _sp = mt_fest_spec(_st.f);
    if (_sp == undefined) { return ""; }
    if (_sp.kind == "animal") {
        if (_sc == "the_animal_festival") { mt_fest_turn_in(_st, _sp); }
        return "";
    }
    if (!mt_fest_is_result(_sc)) { return ""; }
    if (_st.me != undefined && !_st.ap && !mp_scene_solo_is(_sc)) { return "wait"; } // mt_fest_tick ends it; "Play alone" or the host rule frees it
    var _p = mp_scene_partner();
    if (_p != undefined && _p[$ "location_id"] != CURRENT_LOCATION_ID && !mp_scene_solo_is(_sc)) { return "wait"; }
    return "";
}

// Her turn-in: her entry is final. The host judges now with her last entry; the joiner takes the host's verdict for exactly this entry,
// else (an older host, a choice the host has not seen) the game's own judging.
function mt_fest_turn_in(_st, _sp) {
    if (_st.ap) { return; } // asked again for the same turn-in
    if (!_st.fz) { mt_fest_set_entry(_st, mt_fest_animal_entry(_sp)); }
    _st.fz = true;
    if (_st.me == undefined) { _st.ap = true; return; }
    if (mp_is_host()) { // after her final entry his choice counts as it was then (one winner); a later swap does not reopen it
        var _own = mt_fest_verdict(_st, _sp).h;
        mt_fest_apply(_sp, _own, _st.pa);
        mt_fest_tell(_st, _own, _st.pa);
        return;
    }
    mp_emit_event({ k: "fen", f: _st.f, d: _st.d, e: _st.me, fin: true });
    // shortcut: a choice changed in the last tick before her turn-in has no verdict yet and keeps the game's own judging (both can win);
    // waiting here would need the turn-in chain held (QuestLogMenu.gml:689-712)
    if (_st.vd != undefined && mt_fest_same(_st.ve, _st.me)) {
        mt_fest_apply(_sp, _st.vd, _st.vh);
        mt_fest_tell(_st, _st.vd, _st.vh);
    } else {
        _st.ap = true;
    }
}

// A placement scene of today's festival (its challenge tier results).
function mt_fest_is_result(_sc) {
    var _i = todays_festival();
    if (_i == undefined) { return false; }
    var _ch = FESTIVALS[_i].prototype.challenges;
    if (!is_array(_ch)) { return false; }
    for (var _c = 0; _c < array_length(_ch); _c++) {
        var _res = _ch[_c].tier_results;
        for (var _t = 0; _t < array_length(_res); _t++) { if (_res[_t].cutscene == _sc) { return true; } }
    }
    return false;
}

// Two placement scenes of today's festival (each player's own tier) stand together like one shared scene: both put Ari on the
// same spot, so the partner at her real place stood hidden behind Ari (lab 13.12.2026). MpManager.gml mp_update_ghost.
function mt_fest_pair(_cs, _pcs) {
    if (!is_string(_cs) || !is_string(_pcs) || _cs == "") { return false; }
    return _cs == _pcs || (mt_fest_is_result(_cs) && mt_fest_is_result(_pcs));
}

// In the festival's room: the trigger of her tier's placement and no other (the room start spawned one from the tier it had then,
// Festivals.gml:222). The decor of the tier comes with the next room start.
function mt_fest_fix_trigger(_sp) {
    var _fe = FESTIVALS[todays_festival()].prototype;
    if (CURRENT_LOCATION_ID != _fe.location || MIST.is_running() || !QUEST_LOG.active.contains_key(_sp.q)) { return; }
    var _res = _fe.challenges[0].tier_results;
    for (var _i = 0; _i < array_length(_res); _i++) { if (MIST.scenes_played_today.contains(_res[_i].cutscene)) { return; } } // seen: the tier is the prize only
    var _want = _res[clamp(ARI.ensure_quest_artifact(_sp.key).last_tier, 0, array_length(_res) - 1)].cutscene;
    with (obj_cutscene_trigger) { if (self.cutscene != _want && mt_fest_is_result(self.cutscene)) { instance_destroy(); } }
    if (!mp_scene_trigger_here(_want)) { MIST.spawn_trigger(_want); }
    if (mt_fest_is_result(global.mp_scene.wait)) { global.mp_scene.wait = ""; }
}

// A placement held back by the gate comes back once the gate lets it (MpIntro.gml mp_scene_rearm waits for "go", which a player's own
// placement never gets while she stands in the square).
function mt_fest_rearm(_sp) {
    var _w = global.mp_scene.wait;
    if (_w == "" || !mt_fest_is_result(_w) || MIST.is_running() || mp_scene_trigger_here(_w) || mt_fest_gate(_w) != "") { return; }
    mt_fest_fix_trigger(_sp);
}

// The morning's gather stage (MpHooks.gml mp_hook_quest_progress), before the game counts: what she carries, her best so far.
function mt_fest_gather_pre(_aq) {
    if (mt_role() == "off") { return undefined; }
    var _sp = mt_fest_spec(mt_fest_state().f);
    if (_sp == undefined || _sp.kind != "gather" || _aq.quest_name != _sp.q || _aq.current_stage >= _aq.quest.tasks.count()) { return undefined; }
    var _rq = _aq.quest.tasks.get(_aq.current_stage).requirements[Requirement.Custom];
    if (!is_struct(_rq) || _rq[$ "gather"] == undefined) { return undefined; }
    var _id = string_to_item_id(_rq.gather.item);
    // Joiner: the chests are her copy of the host's; the game drains them with her count (Ari.gml remove_item_from_world) and the chest
    // sync would empty his before his own count. Kept here, put back in mt_fest_gather_post in the same frame (the sync never sees it).
    var _kept = [];
    for (var _i = 0; !mp_is_host() && _i < STORAGE_NODES.count(); _i++) {
        var _sl = STORAGE_NODES.get(_i).inventory.slots;
        for (var _k = 0; _k < _sl.count(); _k++) {
            var _s = _sl.get(_k);
            if (_s.item != undefined && _s.item.item_id == _id && _s.count > 0) { array_push(_kept, [_s, _s.count, _s.item]); }
        }
    }
    // Her ground stacks and lost and found go too: the item scan would send them to the host as picked up (MpItems.gml "ipk").
    var _lost = [], _gnd = [];
    if (!mp_is_host()) {
        var _gs = [];
        for (var _i = 0; _i < array_length(GRIDS); _i++) { if (GRIDS[_i] != undefined) { array_push(_gs, GRIDS[_i]); } }
        for (var _i = 0; _i < DYNAMIC_GRIDS.count(); _i++) { if (DYNAMIC_GRIDS.get(_i) != undefined) { array_push(_gs, DYNAMIC_GRIDS.get(_i)); } }
        for (var _i = 0; _i < array_length(_gs); _i++) {
            var _ll = _gs[_i].lost_items;
            for (var _k = 0; _k < _ll.count(); _k++) { if (_ll.get(_k).items.first().item_id == _id) { array_push(_lost, [_ll, _ll.get(_k)]); } }
        }
        _gnd = mt_fest_ground_keep(_id);
    }
    return { sp: _sp, stage: _aq.current_stage, own: mt_fest_count(ARI.inventory.slots, _id) + mt_fest_count(ARI.armor.slots, _id),
             max: ARI.ensure_quest_artifact(_sp.key).max_score, kept: _kept, lost: _lost, gnd: _gnd };
}

// Her ground stacks of item _id in this room, to put back after the count (the game destroys them all).
function mt_fest_ground_keep(_id) {
    var _o = [];
    with (obj_item) {
        if (self.item_id == _id) { array_push(_o, { id: self.id, x: self.x, y: self.y, fx: self.final_x, fy: self.final_y, g: self[$ "mp_gid"], items: self.items }); }
    }
    return _o;
}

// As the partner's stack comes (MpMutations.gml "isp"): same place, same id, so the item scan sees no change.
function mt_fest_ground_put(_recs) {
    for (var _i = 0; _i < array_length(_recs); _i++) {
        var _r = _recs[_i];
        if (instance_exists(_r.id)) { continue; }
        var _inst = instance_create_layer(_r.x, _r.y, "Instances", obj_item);
        _inst.mp_gid = _r.g;
        _inst.final_x = _r.fx;
        _inst.final_y = _r.fy;
        _inst.setup(_r.items);
        mp_item_gate(_inst);
    }
}

// After it: the host's entry is the game's count (his pockets and the farm); hers is her pockets, set into her artifact until the verdict.
function mt_fest_gather_post(_aq, _pre) {
    if (_pre == undefined) { return; }
    for (var _i = 0; _i < array_length(_pre.kept); _i++) {
        var _s = _pre.kept[_i][0];
        if (_s.item == undefined) { _s.add(_pre.kept[_i][2], _pre.kept[_i][1]); } // the same item struct (quality and all)
    }
    for (var _i = 0; _i < array_length(_pre.lost); _i++) {
        var _ll = _pre.lost[_i][0], _in = false;
        for (var _k = 0; _k < _ll.count() && !_in; _k++) { _in = _ll.get(_k) == _pre.lost[_i][1]; }
        if (!_in) { _ll.push(_pre.lost[_i][1]); }
    }
    mt_fest_ground_put(_pre.gnd);
    if (_aq.current_stage == _pre.stage) { return; }
    var _a = ARI.ensure_quest_artifact(_pre.sp.key);
    if (!mp_is_host()) {
        _a.max_score = _pre.max; // the top tier asks for her best before today (QuestUtils.gml:138-143)
        _a.last_tier = mt_fest_tier(_pre.sp, _pre.own);
        _a.last_score = _pre.own;
        _a.max_score = max(_pre.max, _pre.own);
    }
    mt_fest_set_entry(global.mt_fest, [{ s: _a.last_score, t: _a.last_tier }]);
}

// The clothes in the tiers up to _t that this player still has to get, as items; the rule "both get theirs, once" (user 24.12.2026). The game asks every
// chest and the ground of every place (ari_has_cosmetic_anywhere), where the other's piece lies, and gives none then: we give it, unless this player has
// it (mp_ql_has_clothes, MpProgress.gml) or had it before, a year ago, and it lies in a chest. That note is a number in the contest's artifact, which
// travels with her figure and stands in his save. _game: the game's own grant follows and gives what lies nowhere.
// shortcut: a piece of her own from before the note, unworn in a chest, is taken for the other's, so she gets one more, once.
function mt_fest_clothes(_q, _a, _t, _game) {
    var _out = [], _rl = QUESTS.get(_q).reward_list;
    for (var _i = 0; _i < _rl.count(); _i++) {
        var _rw = _rl.get(_i);
        if (_rw.type != QuestRewardType.Tiers) { continue; }
        for (var _j = 0; _j <= _t && _j < array_length(_rw.tiers); _j++) {
            if (_j != _t && !_rw.cumulative) { continue; }
            var _l = _rw.tiers[_j].rewards;
            for (var _k = 0; _k < _l.count(); _k++) {
                var _x = _l.get(_k);
                if (_x.type != QuestRewardType.PlayerCosmetic) { continue; }
                var _it = new LiveItem(ItemId.Cosmetic), _note = "mt_had_" + string(_x.cosmetic);
                _it.cosmetic = _x.cosmetic;
                if (ari_has_cosmetic_anywhere(_x.cosmetic) ? (_a[$ _note] != 1 && !mp_ql_has_clothes(_it)) : !_game) { array_push(_out, _it); }
                _a[$ _note] = 1;
            }
        }
    }
    return _out;
}

// The quest's final prize (MpHooks.gml mp_ql_popup_call). Team gather, joiner: the farm's prize came with the host; she gets tier 0
// (nothing) and the player cosmetics up to the farm's tier, which are hers.
function mt_fest_grant(_aq, _orig) {
    var _st = global.mt_fest;
    var _sp = mt_fest_spec(_st.f);
    if (_sp == undefined || _sp.kind != "gather" || _aq.quest_name != _sp.q) { return method_call(_orig, [_aq]); }
    // no verdict came: the host's rule as she has it, if he is here to have taken the prize (else rather twice than never)
    var _team = mt_role() == "join" && ((_st.vd != undefined) ? _st.tm : (mt_rule_fest_team() && mp_partner_connected()));
    var _a = ARI.ensure_quest_artifact(_sp.key);
    var _t = _a.last_tier;
    var _wear = mt_fest_clothes(_sp.q, _a, _t, !_team); // before the game's grant: a full bag drops the game's piece at the feet, that is not a missing one
    if (_team) { _a.last_tier = 0; }
    var _r = undefined;
    try { _r = method_call(_orig, [_aq]); } catch (_e) { _a.last_tier = _t; throw _e; }
    _a.last_tier = _t;
    for (var _i = 0; _i < array_length(_wear); _i++) { ARI.give_item(_wear[_i]); }
    return _r;
}

// ---------------------------------------------------------------- the day's state in the mod file (MpMenu.gml mt_modsave_data / _load)
// A restart on the festival day (a crash save in the day) keeps entries and verdict: nothing waits again, nothing is sent twice.
// _live false (a write outside a game save): what the last game save held.
function mt_fest_save(_d, _live = true) {
    if (_live) {
        var _st = global.mt_fest;
        global.mt_fest_saved = (_st[$ "me"] != undefined || _st[$ "pa"] != undefined)
            ? { d: _st.d, f: _st.f, r: _st.r, me: _st.me, pa: _st.pa, paf: _st.paf, fz: _st.fz, vd: _st.vd, ve: _st.ve, vh: _st.vh,
                vs: _st.vs, ht: _st.ht, tm: _st.tm, ap: _st.ap }
            : undefined;
    }
    var _sv = global[$ "mt_fest_saved"];
    if (is_struct(_sv)) { _d.fest = _sv; }
}

// Only today's festival with a contest, every field checked; anything else starts clean.
function mt_fest_load(_data) {
    global.mt_fest = { d: -1, f: "" };
    global.mt_fest_saved = undefined;
    var _x = is_struct(_data) ? _data[$ "fest"] : undefined;
    if (!is_struct(_x) || !mt_is_number(_x[$ "d"]) || !is_string(_x[$ "f"])) { return; }
    var _sp = mt_fest_spec(_x.f);
    if (_sp == undefined) { return; }
    var _st = mt_fest_new(_x.d, _x.f);
    _st.r = is_string(_x[$ "r"]) ? _x.r : _st.r;
    var _ok = true;
    var _ent = ["me", "pa", "ve", "vh"];
    for (var _i = 0; _i < array_length(_ent); _i++) {
        var _v = _x[$ _ent[_i]];
        if (is_nullish(_v)) { continue; } // the game reads a saved null back as pointer_null
        var _e = mt_fest_entry_ok(_v, _sp.n);
        if (_e == undefined) { _ok = false; } else { _st[$ _ent[_i]] = _e; }
    }
    var _tie = ["vd", "ht"];
    for (var _i = 0; _i < array_length(_tie); _i++) {
        var _v = _x[$ _tie[_i]];
        if (is_nullish(_v)) { continue; } // the game reads a saved null back as pointer_null
        var _t = mt_fest_tiers_ok(_v, _sp.n);
        if (_t == undefined) { _ok = false; } else { _st[$ _tie[_i]] = _t; }
    }
    if (!_ok) { return; }
    _st.paf = _x[$ "paf"] == true; _st.fz = _x[$ "fz"] == true; _st.tm = _x[$ "tm"] == true; _st.ap = _x[$ "ap"] == true;
    _st.vs = is_string(_x[$ "vs"]) ? _x.vs : "";
    _st.t0 = current_time();
    global.mt_fest = _st;
    mt_fest_save({}); // what the file holds from now on: the checked state
}
