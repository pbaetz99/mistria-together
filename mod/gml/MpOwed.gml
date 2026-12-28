// Quest rewards for the player who was not there (user decision 24.12.2026). The partner's items of a turn-in travel as an event (p_ql,
// MpProgress.gml); without her nobody heard it, and her next copy takes the quest book over without rewards. So the host also writes each turn-in
// into every figure of the farm (mt_fh_store): "owed", a list of { n, key, its, hd }, and "on", the number of the newest. Both are saved and loaded with
// the figure, that is together with the quest itself. How far she got is a note of hers (mt_given_quests), filed in the same section as her bag
// ("inv"): items and note reach the host's save together or not at all. No gold and no renown in here: both are shared numbers.
// Her own turn-ins get a number too, when the host hears of them: his save can have the finished quest before it has her bag with the reward. Until
// she hears that number their keys stand beside the note ("qown"), so a bag that has the reward is not given it again.
// "rk" beside them: the number up to which her potions of past town ranks are settled (mt_owed_ranks).
// "gd" beside them: gold she owes the shared purse (MpProgress.gml mp_prog_on_num_delta), "gs": the same as of the last save.

#macro MT_OWED_MAX 256 // turn-ins kept per figure (shortcut: beyond it the oldest is lost for a player who stays away that long, heard ones first)

// ---------------------------------------------------------------- host

// Highest counter ("on") of the figures. "os": the same as of the last save.
function mt_owed_top(_k) {
    var _st = mt_fh_store(), _top = 0;
    for (var _i = 0; _i < array_length(_st); _i++) { if (is_struct(_st[_i])) { _top = max(_top, _st[_i][$ _k] ?? 0); } }
    return _top;
}

// What her filed bag already has goes, by the note. One she turned in herself stays until the note has its number: if the host turned in the same stage,
// her copy settles the two with it (mp_owed_copy). A note above the counter (her morning bag in the file of a night save, mt_owed_saved_figs) is cut to it, or it
// would swallow the next turn-ins.
function mt_owed_trim(_en) {
    var _inv = _en.sec[$ "inv"], _on = _en[$ "on"] ?? 0, _note = is_struct(_inv) ? _inv[$ "owed"] : undefined;
    if (!mt_fh_isnum(_note)) { _note = 0; }
    if (_note > _on) { _inv.owed = _on; _note = _on; }
    var _keep = [], _all = _en[$ "owed"] ?? [];
    for (var _i = 0; _i < array_length(_all); _i++) { if (_all[_i].n > _note) { array_push(_keep, _all[_i]); } }
    _en.on = _on;
    _en.owed = _keep;
}

// One turn-in: the host's own (mp_ql_send), also without items (it settles the same turn-in of hers), or the partner's as he hears of it (_heard, "hd",
// mp_prog_on_quest_loot). One number for all figures. Returns it, undefined when there is nobody to owe anything (no figure on this farm, or this is
// the joiner's game).
function mt_owed_add(_key, _its, _heard = false) {
    if (!mt_fh_enabled() || mt_role() == "join" || string_length(_key) > MT_FH_STR_MAX) { return undefined; }
    mt_fh_settle();
    var _st = mt_fh_store();
    if (array_length(_st) == 0) { return undefined; }
    var _n = mt_owed_top("on") + 1;
    for (var _i = 0; _i < array_length(_st); _i++) {
        var _en = _st[_i];
        if (!is_struct(_en) || !is_struct(_en[$ "sec"])) { continue; }
        mt_owed_trim(_en);
        mt_owed_push(_en, _n, _key, _its, _heard);
    }
    return _n;
}

function mt_owed_push(_en, _n, _key, _its, _heard) {
    _en.on = _n;
    array_push(_en.owed, { n: _n, key: _key, its: _its, hd: _heard });
    if (array_length(_en.owed) > MT_OWED_MAX) {
        var _at = 0; // the oldest heard one, so a partner's claims never push out the host's own; none: the oldest
        for (var _j = 0; _j < array_length(_en.owed); _j++) { if (_en.owed[_j][$ "hd"] == true) { _at = _j; break; } }
        show_debug_message("[MT] owed: more than " + string(MT_OWED_MAX) + " turn-ins wait for a player, " + string(_en.owed[_at].key) + " is dropped");
        array_delete(_en.owed, _at, 1);
    }
}

// The stamina potions of the town ranks (every tenth level) are for both. Those of ranks from before her figure, or that a build before mp_ql_renown_bound
// paid to the host alone, nobody owed her: they go onto the list of this one figure, once. Not when anything in the figure says she had a potion: it may
// have come out of a shared chest and lie in one again, so nobody can tell how many she had. _tell: she is here, she gets them now.
function mt_owed_ranks(_en, _tell = false) {
    var _book = _en.sec[$ "book"], _core = _en.sec[$ "core"], _stats = is_struct(_core) ? _core[$ "stats"] : undefined;
    if (_en[$ "rk"] != undefined) { return; }
    if (!is_struct(_book) || !is_array(_book[$ "items_acquired"]) || !is_struct(_stats) || !mt_fh_isnum(_stats[$ "base_stamina"])) { return; } // not whole: asked again with the next copy
    mt_owed_trim(_en);
    var _known = [];
    for (var _i = 0; _i < array_length(_en.owed); _i++) { array_push(_known, _en.owed[_i].key); }
    var _had = _stats.base_stamina > fiddle_get("misc/ari_stats/base_stamina")
        || string_pos("\"stamina_up\"", json_stringify([_en.sec[$ "inv"], _book.items_acquired, _book[$ "renown_reward_inventory"]])) > 0;
    var _top = _had ? 0 : min(mt_wr_paid_level(), RENOWN.rewards.count());
    for (var _l = 0; _l < _top; _l++) {
        var _its = mp_ql_renown_bound(_l), _key = mp_ql_key("renown", _l);
        if (array_length(_its) != 1 || _its[0].it.item_id != "stamina_up" || array_contains(_known, _key)) { continue; }
        mt_owed_push(_en, mt_owed_top("on") + 1, _key, _its, false);
        if (_tell) { mp_emit_event({ k: "p_ql", key: _key, from: string(ARI.name), its: _its, n: _en.on }); }
    }
    _en.rk = _en.on;
    show_debug_message("[MT] owed: potions of past town ranks settled, " + (_had ? "she had one before" : string(array_length(_en.owed) - array_length(_known)) + " for her"));
}

// The store has just been saved (mt_fh_on_saving).
function mt_owed_saved() {
    var _st = mt_fh_store();
    for (var _i = 0; _i < array_length(_st); _i++) { if (is_struct(_st[_i])) { _st[_i].os = _st[_i][$ "on"] ?? 0; _st[_i].gs = _st[_i][$ "gd"] ?? 0; } }
}

// The figures for a write outside a save (mt_fh_mig_write, mt_fhn_morn_write): that file belongs to the quest book of the last save, which does not
// know the turn-ins since. Copies of the entries; the sections are the store's own. A bag in there that has the reward of such a turn-in says so
// ("qown"): after a load the quest is open again and gets a new number.
function mt_owed_saved_figs() {
    var _st = mt_fh_store(), _out = [];
    for (var _i = 0; _i < array_length(_st); _i++) {
        if (!is_struct(_st[_i])) { continue; } // it would make the whole file unreadable (mt_fh_read_file)
        var _en = {}, _ks = struct_get_names(_st[_i]), _keep = [], _had = [], _all = _st[_i][$ "owed"] ?? [];
        for (var _k = 0; _k < array_length(_ks); _k++) { _en[$ _ks[_k]] = _st[_i][$ _ks[_k]]; }
        _en.on = _en[$ "os"] ?? 0;
        _en.gd = _en[$ "gs"] ?? 0; // that save's purse too
        var _inv = is_struct(_en[$ "sec"]) ? _en.sec[$ "inv"] : undefined, _note = is_struct(_inv) ? _inv[$ "owed"] : undefined;
        for (var _j = 0; _j < array_length(_all); _j++) {
            if (_all[_j].n <= _en.on) { array_push(_keep, _all[_j]); }
            else if (mt_fh_isnum(_note) && _all[_j].n <= _note) { array_push(_had, _all[_j].key); }
        }
        _en.owed = _keep;
        if (array_length(_had) > 0) {
            _en.sec = mt_fh_clone(_en.sec);
            _en.sec.inv.qown = array_concat(_inv[$ "qown"] ?? [], _had);
        }
        array_push(_out, _en);
    }
    return _out;
}

// From the file (mt_fh_read_file): the list rebuilt, ascending numbers up to the counter. The items are checked when they are given (mp_ql_give).
function mt_owed_read(_e) {
    var _on = (mt_fh_isnum(_e[$ "on"]) && _e.on > 0) ? floor(_e.on) : 0, _out = [], _last = 0;
    var _all = is_array(_e[$ "owed"]) ? _e.owed : [];
    for (var _i = 0; _i < array_length(_all) && array_length(_out) < MT_OWED_MAX; _i++) {
        var _o = _all[_i];
        if (!is_struct(_o) || !mt_fh_isnum(_o[$ "n"]) || _o.n != floor(_o.n) || _o.n <= _last || _o.n > _on || !is_string(_o[$ "key"]) || !is_array(_o[$ "its"])) { continue; }
        array_push(_out, { n: _o.n, key: _o.key, its: _o.its, hd: _o[$ "hd"] == true }); // hd: a full list drops the same entry as before the load (mt_owed_add)
        _last = _o.n;
    }
    return { on: _on, owed: _out, rk: (mt_fh_isnum(_e[$ "rk"]) && _e.rk <= _on) ? _e.rk : undefined, // above the counter: written outside a save, its list has none of those potions
        gd: (mt_fh_isnum(_e[$ "gd"]) && _e.gd > 0) ? floor(_e.gd) : 0 };
}

// ---------------------------------------------------------------- joiner

function mp_owed_note() {
    var _n = T2R.read("mt_given_quests");
    return mt_fh_isnum(_n) ? max(0, _n) : 0;
}

// The keys she turned in herself and has heard no number of. In memory: a new game of hers starts from her figure, which has them.
function mp_owed_own() { return global[$ "mp_owed_own"] ?? []; }

function mp_owed_own_note(_key) {
    if (mt_role() == "join" && !array_contains(mp_owed_own(), _key)) { global.mp_owed_own = array_concat(mp_owed_own(), [_key]); }
}

// In the same call as the items. The whole figure goes to the host at the next calm moment (mt_fhn_join_tick). _key: numbered now.
function mp_owed_note_set(_n, _key = undefined) {
    T2R.write("mt_given_quests", _n);
    var _own = mp_owed_own(), _keep = [];
    for (var _i = 0; _i < array_length(_own); _i++) { if (_own[_i] != _key) { array_push(_keep, _own[_i]); } }
    global.mp_owed_own = _keep;
    var _j = mt_fhn_join();
    if (_j != undefined) { _j.all = true; }
}

// No figure and no copy keeps her stacks on the ground of a barn, a coop or the mine (mp_scene_give_drops): there the bag must take all of it.
// Counts a whole slot per stack, so it rather waits once too often.
function mp_owed_must_wait(_its) {
    if (GRID.dyn_index == undefined && GRID.location_id != LocationId.Dungeon) { return false; }
    var _need = 0, _free = 0;
    for (var _i = 0; _i < array_length(_its); _i++) {
        try { _need += ceil(_its[_i].n / max(1, deserialize_live_item(_its[_i].it).prototype.max_stack ?? 1)); } catch (_e) {} // a bad entry is not given either (mp_ql_give)
    }
    for (var _j = 0; _j < ARI.inventory.size(); _j++) { if (ARI.inventory.slot(_j).item == undefined) { _free++; } }
    return _need > _free;
}

// mp_world_apply, on the new ground. _fig: the result of mt_fh_snapshot_apply, undefined when she keeps the bag she has.
// 1. Her own turn-ins the host has not heard of go onto his quest book, or she could turn the same quest in again. Not with a figure from his save:
//    her bag is from before them, she turns in again.
// 2. A stage both turned in while apart: the host's counts, hers is taken back (as mp_prog_qown_settle does with his event).
// 3. Everything above her note, oldest first.
function mp_owed_copy(_snap, _fig) {
    if (mt_role() != "join") { return; }
    var _st = mp_progress_state(), _own = _st[$ "qcut"] ?? {};
    _st.qcut = undefined;
    if (_fig != undefined) {
        _own = {};
        global.mp_ql_seen = undefined; // what she had by event is not in this bag: only its note counts, and what it says she turned in (mp_owed_own)
    } else if (_snap[$ "joiner_sess"] == global.mp_ev_session && is_real(_snap[$ "joiner_ack"])) {
        mp_owed_replay(_snap.joiner_ack);
        try { mp_museum_copy(_snap); } catch (_e) { mp_prog_err("museum_copy", _e); }
    }
    var _p = _snap[$ "farmhand"], _j = mt_fhn_join();
    if (_j == undefined || !is_struct(_p) || _j.ep != _p.ep || !mt_fh_isnum(_p[$ "on"])) { return; }
    if (_p[$ "seen"] != true || _p[$ "state"] == "ask") { // the host did not know who asked: the next copy tells, asked for only if something is open (mt_fh_tick)
        _st.qown = _own;
        if (_p.on > mp_owed_note() && global[$ "mp_fh_retry"] == undefined) { global.mp_fh_retry = { n: 0, due: get_timer() + MT_FH_RETRY_US, ep: _p.ep }; }
        return;
    }
    global.mp_fh_retry = undefined;
    var _all = is_array(_p[$ "owed"]) ? _p.owed : [], _got = 0, _wait = false, _what = "";
    for (var _i = 0; _i < array_length(_all); _i++) {
        var _o = _all[_i], _rec = (_o[$ "hd"] == true) ? undefined : _own[$ _o.key]; // hd: her own turn-in, that one stands
        if (_rec != undefined) {
            struct_remove(_own, _o.key);
            mp_prog_qown_back(_rec, true);
        }
        if (_o.n <= mp_owed_note()) { continue; }
        if (_rec == undefined && !mp_ql_had(_o.key)) {
            if (mp_owed_must_wait(_o.its)) { _wait = true; break; }
            var _g = mp_ql_give(_o.its, true);
            if (_g > 0) { _got += _g; _what = _o.key; }
            mp_ql_had(_o.key, true);
        }
        mp_owed_note_set(_o.n, _o.key);
    }
    _st.qown = _own; // not settled yet: he has not heard of it and may still turn in the same (mp_prog_qown_settle), or a later copy settles it
    if (!_wait && _p.on > mp_owed_note()) { mp_owed_note_set(_p.on); } // from before her first figure
    if (_got > 0) {
        show_debug_message("[MT] owed: " + string(_got) + " quest reward(s) from while she was away");
        mp_ql_notice(mt_partner_name_start(), _what);
    }
}

// Her queued quest steps above _ack: the host applies them from her list, the copy was built without them.
function mp_owed_replay(_ack) {
    var _q = global.mp_ev_queue;
    for (var _i = 0; _i < array_length(_q); _i++) {
        var _ev = _q[_i];
        if (_ev.s <= _ack) { continue; }
        try {
            if (_ev.k == "p_qs") { mp_prog_on_quest_start(mp_prog_copy(_ev)); }
            else if (_ev.k == "p_qg") { mp_prog_on_quest_stage(mp_prog_copy(_ev)); }
            else if (_ev.k == "p_qd") { mp_prog_on_quest_done(mp_prog_copy(_ev)); }
        } catch (_e) { mp_prog_err("owed_replay", _e); }
    }
}
