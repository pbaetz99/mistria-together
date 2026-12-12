// Instant sync (docs/PLAN-REALTIME.md). Game hooks only mark an area dirty (the state's `dirty` and `dfacts`);
// mp_progress_tick runs the same polls it always ran, now also right after a mark, so diff, emit, baseline,
// echo protection, flap limit and the personal-fact filter stay exactly as they were. The timed polls stay as the net.
// A hook never emits, never throws into the game, and does nothing with the role off. A wrapper always calls the
// original with its arguments and passes its return value through; only the mod part sits in try/catch.
// Wrapped objects (QUEST_LOG, T2R, DECOR, each ActiveQuest) are recreated per loaded game (Game.gml:11-45), so every
// wrap carries a marker on the instance and mp_hook_install re-checks the markers each tick (precedent: mp_scene_install).

#macro MP_HOOK_PASSES    2    // polls an area gets after a mark: the change can land a tick after the hook
#macro MP_HOOK_FACT_BULK 200  // more names written in one tick (a new day): left to the sliced scan
#macro MP_HOOK_NPC_NET   15   // frames between NPC polls when the NPC hooks are missing

// ---------------------------------------------------------------- lab probe counters

function mp_probe(_name, _n = 1) {
    var _p = global[$ "mp_probe"];
    if (_p == undefined) { global.mp_probe = {}; _p = global.mp_probe; }
    _p[$ _name] = (_p[$ _name] ?? 0) + _n;
}

// events a job emitted since _s0 (mp_ev_seq at its start); a session change resets the counter, then the delta is negative
function mp_prog_ev_probe(_s0, _label) {
    var _d = global.mp_ev_seq - _s0;
    if (_d > 0) { mp_probe(_label, _d); }
}

// ---------------------------------------------------------------- marks

function mp_hook_dirty(_area, _passes = MP_HOOK_PASSES) {
    try {
        if (mt_role() == "off") { return; }
        mp_progress_state().dirty[$ _area] = _passes;
        if (_area == "subs" || _area == "store") { mp_grid_heat(); } // a use, an interaction or crafting: the grid scan looks every tick for a while
        mp_probe("hook_" + _area);
    } catch (_e) { mp_prog_err("hook_" + _area, _e); }
}

// For a scan outside the progress tick (chests, tables): true once per mark pass, then the mark runs down like a poll's.
function mp_hook_take(_area) {
    var _st = mp_progress_state();
    var _d = _st.dirty[$ _area] ?? 0;
    if (_d <= 0) { return false; }
    _st.dirty[$ _area] = _d - 1;
    return true;
}

// A world fact was written (T2R.write). Quest and museum facts also mark their own area: that is the way
// when the dedicated hook of that area does not exist (museum.donate_item needs a MOMI seam).
function mp_hook_fact(_name) {
    try {
        if (mt_role() == "off" || !is_string(_name)) { return; }
        var _st = mp_progress_state();
        if (string_copy(_name, 1, 6) == "quest_") { _st.dirty.quests = MP_HOOK_PASSES; mp_probe("hook_quest_fact"); }
        else if (string_copy(_name, 1, 15) == "museum_donated_") { _st.dirty.museum = MP_HOOK_PASSES; mp_probe("hook_museum_fact"); }
        if (mp_progress_is_personal_fact(_name) || global[$ "mp_fast_off"] == true) { return; }
        _st.dfacts[$ _name] = true;
        mp_probe("hook_fact");
    } catch (_e) { mp_prog_err("hook_fact", _e); }
}

// The apply of a partner event wrote the fact itself and set its baseline: nothing to look at.
function mp_hook_fact_forget(_name) {
    var _d = mp_progress_state().dfacts;
    if (_d[$ _name] != undefined) { struct_remove(_d, _name); }
}

// ---------------------------------------------------------------- wrappers (self = the wrapped object)

function mp_hook_quest_start(_name, _stage = 0) {
    // start() replaces a running quest by a new ActiveQuest: its counters restart on this side only (a stale board or
    // Tali/Stillwell menu offers it again). In a session the quest runs on, as the other player's copy does.
    if (mt_role() != "off" && self.active.contains_key(_name)) { mp_probe("quest_restart_ignored"); return true; }
    mp_hook_dirty("quests");
    var _r = self.__mp_start(_name, _stage);
    try { mp_hook_wrap_aq(self.active.get(_name)); } catch (_e) { mp_prog_err("hook_wrap_aq", _e); }
    return _r;
}

function mp_hook_quest_complete(_name) {
    mp_hook_dirty("quests");
    return self.__mp_complete(_name);
}

// Quest loot for the other player (p_ql, MpProgress.gml). progress() grants the stage rewards; the final ones come in the
// popup after handle_progress_output. Both are read here, before the game changes anything; this is a one-shot with no state
// to diff, so it emits itself (like a gift). Never throws into the game.
function mp_hook_quest_progress() {
    // another scene's end must not pay a quest whose own scene still waits for the partner (MpIntro.gml)
    if (mp_qhold_vetoes(self)) { mp_probe("qhold_veto"); return ProgressOutput.NextStage; }
    mp_hook_dirty("quests");
    var _its = [], _stage = self.current_stage, _skip = true;
    try {
        _skip = (mt_role() == "off") || mp_prog_personal_quest(self.quest_name);
        if (!_skip) { mp_ql_collect(self.quest.tasks.get(_stage).reward_list, _its); }
    } catch (_e) { mp_prog_err("ql_stage", _e); _skip = true; }
    try { if (!_skip) { mp_prog_qown_note(self); } } catch (_e) { mp_prog_err("qown_note", _e); } // one turn-in (MpProgress.gml)
    var _snap = mp_ql_snap();
    var _r = self.__mp_progress();
    try {
        var _ids = {};
        for (var _k = 0; _k < array_length(_its); _k++) { _ids[$ _its[_k].it.item_id] = true; }
        mp_ql_mark(_snap, _ids); // reward drops only: box surplus stays a shared ground item
        self.__mp_ql = undefined;
        if (!_skip) {
            if (_r == ProgressOutput.Complete) { self.__mp_ql = _its; }  // sent with the final rewards, one event, one key
            else { mp_ql_send(mp_ql_key(self.quest_name, _stage), _its); }
        }
    } catch (_e) { mp_prog_err("ql_send", _e); }
    return _r;
}

function mp_hook_quest_output(_output) {
    try {
        var _its = self[$ "__mp_ql"];
        if (_output == ProgressOutput.Complete && _its != undefined) {
            mp_ql_collect(self.quest.reward_list, _its);
            mp_ql_send(mp_ql_key(self.quest_name, "d"), _its);
        }
        self.__mp_ql = undefined;
    } catch (_e) { mp_prog_err("ql_final", _e); }
    var _n = ANCHOR.popup_awaiters.count();
    var _r = self.__mp_handle_output(_output);
    // The final rewards are granted later, when the queued quest popup runs: wrap that call so the stacks it drops stay private.
    try {
        for (var _i = _n; _i < ANCHOR.popup_awaiters.count(); _i++) {
            var _a = ANCHOR.popup_awaiters.get(_i);
            if (is_array(_a.args) && array_length(_a.args) > 0 && _a.args[0] == self) {
                _a.func = method({ orig: _a.func }, mp_ql_popup_call);
            }
        }
    } catch (_e) { mp_prog_err("ql_mark", _e); }
    return _r;
}

// self = { orig }: the game's queued quest-complete popup, which grants the final rewards.
function mp_ql_popup_call(_aq) {
    var _snap = mp_ql_snap();
    var _r = method_call(self.orig, [_aq]);
    try { mp_ql_mark(_snap); } catch (_e) { mp_prog_err("ql_mark", _e); }
    return _r;
}

function mp_hook_t2_write(_name, _value, _expiration) {
    mp_hook_fact(_name);
    return self.__mp_write(_name, _value, _expiration);
}

function mp_hook_decor_wallpaper(_tileset, _door, _return = true, _infusion = undefined) {
    mp_hook_dirty("home");
    return self.__mp_apply_wallpaper(_tileset, _door, _return, _infusion);
}

function mp_hook_decor_flooring(_tileset, _return = true, _infusion = undefined) {
    mp_hook_dirty("home");
    return self.__mp_apply_flooring(_tileset, _return, _infusion);
}

function mp_hook_decor_upgrade(_grid, _size) {
    mp_hook_dirty("home");
    return self.__mp_apply_house_upgrade(_grid, _size);
}

// Each ActiveQuest has its own progress(); the quest poll sweeps the ones that came from a loaded save.
function mp_hook_wrap_aq(_aq) {
    if (_aq == undefined || _aq[$ "__mp_progress"] != undefined) { return; }
    _aq.__mp_progress = _aq.progress;
    _aq.progress = method(_aq, mp_hook_quest_progress);
    _aq.__mp_handle_output = _aq.handle_progress_output;
    _aq.handle_progress_output = method(_aq, mp_hook_quest_output);
}

function mp_hook_sweep_quests() {
    try { // called from the quest poll: a failure here must not stop that poll
        var _ks = QUEST_LOG.active.keys();
        for (var _i = 0; _i < array_length(_ks); _i++) { mp_hook_wrap_aq(QUEST_LOG.active.get(_ks[_i])); }
    } catch (_e) { mp_prog_err("hook_sweep", _e); }
}

// Every building's Stable has its own register()/deregister() (Stable.gml:32,69); all animal moves go through them
// (purchase, birth, sale, moving between barns: AnimalMenu.gml:411, SellAnimalsMenu.gml:138).
function mp_hook_stable_register(_animal, _move = true) {
    mp_hook_dirty("animals");
    return self.__mp_register(_animal, _move);
}

function mp_hook_stable_deregister(_animal) {
    mp_hook_dirty("animals");
    return self.__mp_deregister(_animal);
}

function mp_hook_wrap_stable(_stable) {
    if (_stable == undefined || _stable[$ "__mp_register"] != undefined) { return; }
    _stable.__mp_register = _stable.register;
    _stable.register = method(_stable, mp_hook_stable_register);
    _stable.__mp_deregister = _stable.deregister;
    _stable.deregister = method(_stable, mp_hook_stable_deregister);
    mp_probe("install_stable");
}

// Once per object instance. Called from every progress tick, cheap when everything is wrapped.
function mp_hook_install() {
    try {
        if (QUEST_LOG != undefined && QUEST_LOG[$ "__mp_start"] == undefined) {
            QUEST_LOG.__mp_start = QUEST_LOG.start;
            QUEST_LOG.start = method(QUEST_LOG, mp_hook_quest_start);
            QUEST_LOG.__mp_complete = QUEST_LOG.complete;
            QUEST_LOG.complete = method(QUEST_LOG, mp_hook_quest_complete);
            mp_hook_sweep_quests();
            mp_probe("install_quest");
        }
        if (T2R != undefined && T2R[$ "__mp_write"] == undefined) {
            T2R.__mp_write = T2R.write;
            T2R.write = method(T2R, mp_hook_t2_write);
            mp_probe("install_t2");
        }
        if (PATHFINDING != undefined && PATHFINDING[$ "__mp_map_path"] == undefined) {
            PATHFINDING.__mp_map_path = PATHFINDING.calculate_map_path;
            PATHFINDING.calculate_map_path = method(PATHFINDING, mp_hook_map_path);
            mp_probe("install_path");
        }
        if (DECOR != undefined && DECOR[$ "__mp_apply_wallpaper"] == undefined) {
            DECOR.__mp_apply_wallpaper = DECOR.apply_wallpaper;
            DECOR.apply_wallpaper = method(DECOR, mp_hook_decor_wallpaper);
            DECOR.__mp_apply_flooring = DECOR.apply_flooring;
            DECOR.apply_flooring = method(DECOR, mp_hook_decor_flooring);
            DECOR.__mp_apply_house_upgrade = DECOR.apply_house_upgrade;
            DECOR.apply_house_upgrade = method(DECOR, mp_hook_decor_upgrade);
            mp_probe("install_decor");
        }
    } catch (_e) { mp_prog_err("hook_install", _e); }
}

// Pathfinding.gml:112 crashes the game when the Rust map graph has no route. The graph has no link from player_home or the
// farm to the town (lab 4.5 F1): a spouse or roommate whose schedule sends her out of the house made the joiner crash at
// 6:10 on every reload. Without a route the villager arrives at once, which is the game's own answer for "no path needed"
// (empty paths, Pathfinding.gml:140; there both ends lie in one place). Across places the item starts at the target, so the
// subtree's start_location check (PathfindingSubTree.gml:35-58) moves the villager there: it jumps, or with an instance in the
// room it fades and teleports. An item from one place to another would hand the target's coordinates to the local path of
// the loaded room (PathfindingUtils.gml:35-43). With the role off the game is untouched.
function mp_hook_map_path(_from, _to) {
    var _none = false;
    try {
        if (mt_role() != "off") {
            hyperpath_calculate_map_path(location_id_to_string(_from.location_id), location_id_to_string(_to.location_id),
                _from.pos.x, _from.pos.y, _to.pos.x, _to.pos.y);
        }
    } catch (_e) { _none = true; }
    if (!_none) { return self.__mp_map_path(_from, _to); }
    mp_probe("map_path_none");
    // The subtree fades an instance in the room through its agent (PathfindingSubTree.gml:50 -> move_along_path): a villager that never walked
    // has no itinerary there (bad object undefined, PathfindingAgent.gml:60), one that did stops on "Database mismatch" (PathfindingUtils.gml:8),
    // because the jump below has moved her data to the target. Her body leaves with her data, so it is removed. Only when the game takes that
    // branch (same test as PathfindingSubTree.gml:35 and :48): a path within one place makes no jump, her body stays.
    if (_from.location_id != _to.location_id && _to.location_id != CURRENT_LOCATION_ID) {
        for (var _i = 0; _i < NpcId.LEN; _i++) {
            if (NPCS[_i].location_position != _from) { continue; }
            var _obj = npc_id_to_gm_obj_id(_i);
            if (instance_exists(_obj)) { mp_npc_drop(_obj); }
            break;
        }
    }
    show_debug_message("[MT] no map route " + location_id_to_string(_from.location_id) + " -> " + location_id_to_string(_to.location_id) + ", arrives at once");
    var _items = List();
    _items.push(new ItineraryItem(_from.location_id == _to.location_id ? _from : _to, _to, 0));
    return new Itinerary(_items);
}

// ---------------------------------------------------------------- MMAPI hooks (registered in MpBoot.gml)

// npc.heart_points is a filter (Npc.gml add_heart_points top): undefined keeps the delta.
function mp_hook_npc_heart(_amount, _npc) {
    mp_hook_dirty("npcs");
    return undefined;
}

// npc.gift_received (par_NPC.receive_gift top)
function mp_hook_npc_gift(_ctx) { mp_hook_dirty("npcs"); }

// museum.donate_item (donate_item_to_museum head, before the item is registered)
function mp_hook_museum(_ctx) { mp_hook_dirty("museum"); }

// animal.heart_points is a filter (Animal.gml add_heart_points top): eating from the manger and petting come through it.
// The manger content is part of the animal poll; the poll does not look at hearts, so petting only costs one poll.
function mp_hook_animal_heart(_amount, _animal) {
    mp_hook_dirty("animals");
    return undefined;
}

// dialogue.conversation_finished: its end actions wrote world facts natively (t2_write_world_fact, not T2R.write) and an
// animal conversation can set the breeding treat. The fact scan starts at once instead of at its next period.
function mp_hook_conversation(_ctx) {
    mp_hook_dirty("animals");
    mp_hook_dirty("fscan", 1); // a flag, not a countdown: it waits for a running scan to end, then one more scan starts
}

// crafting.pay_component_costs is a guard (Recipe.gml:269): it pays from chests in every location, also other rooms.
// The partner may have emptied the shared chest between this player's check and this payment (a menu checks at OK, pays when
// its card closes); the vanilla payment then asserts "Failed to fulfill item component costs!" and the game ends.
// Veto in that case and hand out nothing: no crash, and nobody gets a result that was not paid for.
function mp_hook_craft_guard(_ctx) {
    mp_hook_dirty("store");
    var _comps = ITEM_PROTOTYPES[_ctx.item_id].recipe.components;
    for (var _i = 0; _i < _comps.count(); _i++) {
        var _c = _comps.get(_i);
        if (_c.type == RecipeComponentType.Item && !can_fulfill_component(_c, _ctx.item_id, _ctx.quantity, _ctx.context)) {
            mp_probe("craft_pay_short");
            // The menu hands out its results right after paying: nobody paid, so nothing is handed out (the partner took the ingredient).
            var _menu = ANCHOR.get_menu(Menu.Crafting);
            if (_menu != undefined) { _menu.item_lists.clear(); }
            return false;
        }
    }
    // Paid from a chest the partner may take from at the same moment: mp_chest_slot_race then takes the results back, not the ingredient.
    for (var _i = 0; _i < _comps.count(); _i++) {
        var _c = _comps.get(_i);
        if (_c.type != RecipeComponentType.Item) { continue; }
        var _per = get_modified_component_count(_c, _ctx.context, _ctx.item_id);
        if ARI.inventory.item_id_quantity(_c.item_id) >= _per * _ctx.quantity { continue; } // paid from the bag, no chest slot changes
        global.mp_craft_paid[$ string(_c.item_id)] = { t: current_time(), res: _ctx.item_id, n: _ctx.quantity, per: _per };
    }
    return undefined;
}

// items.use_guard fires at the top of use_item(): putting a thing on a table or shelf happens in that call.
function mp_hook_use_guard(_ctx) {
    mp_hook_dirty("subs");
    return undefined;
}

// ui.menu_closed: what a closed menu may have changed. Storage is the turn-in box, the seal tablet and the museum basket.
function mp_hook_menu_closed(_ctx) {
    try {
        if (mt_role() == "off") { return; }
        var _k = _ctx[$ "kind"];
        mp_probe("menu_closed_" + string(_k));
        if (_k == Menu.QuestLog || _k == Menu.Inbox) {
            mp_hook_dirty("quests");
        } else if (_k == Menu.Storage) {
            mp_grid_heat();
            // Our last slot edits go out now, with or before the `ch` that lets the partner open the chest (MpChests.gml): a hot tick
            // takes chest signatures only every MP_GRID_HOT_SIG_FRAMES, so she could open it on stale slots and overwrite ours.
            if (!mp_local_only() && CURRENT_LOCATION_ID != LocationId.Dungeon) { mp_grid_flush(); }
            mp_hook_dirty("boxes");
            mp_hook_dirty("museum");
            mp_hook_dirty("seals");
        } else if (_k == Menu.Animal || _k == Menu.Adoption || _k == Menu.SellAnimals) {
            mp_hook_dirty("animals");
        } else if (_k == Menu.Crafting || _k == Menu.CraftingSequence) {
            mp_hook_dirty("store");
        }
    } catch (_e) { mp_prog_err("hook_menu_closed", _e); }
}

// true when both NPC hooks exist in this MOMI build; otherwise the NPC poll runs every MP_HOOK_NPC_NET frames.
// Asked on the first tick, not at registration (the seam catalog is loaded by then).
function mp_hook_npc_ok() {
    var _r = global[$ "mp_hook_npc"];
    if (_r == undefined) {
        var _a = undefined;
        var _b = undefined;
        try { _a = mmapi_hook_exists("npc.heart_points"); _b = mmapi_hook_exists("npc.gift_received"); }
        catch (_e) { _a = false; }
        // undefined = the hook catalog is not loaded yet: use the fallback now, ask again next tick
        if (_a == undefined || _b == undefined) { return false; }
        _r = (_a == true) && (_b == true);
        global.mp_hook_npc = _r;
    }
    return _r;
}

// ---------------------------------------------------------------- progress-tick helpers

// A poll runs when it is due (the net), when its area is marked, or when _extra says so (NPC fallback).
function mp_prog_run(_st, _k, _area, _fn, _extra = false) {
    var _d = _st.dirty[$ _area] ?? 0;
    if (_d <= 0 && !_extra && !mp_prog_poll_due(_st, _k)) { return; }
    if (_d > 0) { _st.dirty[$ _area] = _d - 1; }
    var _s0 = global.mp_ev_seq;
    mp_prog_guarded(_area, _fn); // the area is also the job name the lab timing shows
    mp_prog_ev_probe(_s0, ((_d > 0) ? "ev_hook_" : "ev_net_") + _area);
}

function mp_prog_dirty_clear(_st) {
    _st.dirty  = {};
    _st.dfacts = {};
    _st.ffast  = {};
}

// ---------------------------------------------------------------- the fact net (a full scan of the world's facts)

// The scan after a start: the next net is due MP_PROG_FACT_NET_FRAMES from now (any scan is a look at all facts).
function mp_prog_fact_period(_st) {
    var _fc = __mt_runtime().fc;
    _st.fdue  = _fc + MP_PROG_FACT_NET_FRAMES;
    _st.fhard = _fc + MP_PROG_FACT_NET_MAX;
}

// A scan is wanted in _delay frames. A wish that needs no calm moment replaces one that waits for it (and brings its own reason, so
// the net's statistics only count scans the net started); otherwise the earlier of two wishes stays.
function mp_prog_fact_want(_st, _why, _delay = 0, _calm = false) {
    var _at = __mt_runtime().fc + _delay;
    var _w  = _st.fwant;
    if (_w == undefined) { _st.fwant = { why: _why, at: _at, calm: _calm }; return; }
    if (!_calm && _w.calm) { _w.why = _why; _w.at = _at; _w.calm = false; return; }
    if (_calm == _w.calm && _at < _w.at) { _w.at = _at; _w.why = _why; }
}

// The player stood still for MP_PROG_FACT_CALM frames, or the game is paused (a menu, a scene, a loading screen): a 12 ms frame is
// not seen there. mp_samples holds one position per frame.
function mp_prog_calm() {
    if (game_paused()) { return true; }
    var _smp = global.mp_samples;
    var _n   = array_length(_smp);
    if (_n <= MP_PROG_FACT_CALM) { return false; }
    return _smp[_n - 1].x == _smp[_n - 1 - MP_PROG_FACT_CALM].x && _smp[_n - 1].y == _smp[_n - 1 - MP_PROG_FACT_CALM].y;
}

// What starts the next scan, called once per tick while none runs: the wish, if it is time (and calm enough); undefined otherwise.
// Wishes: a baseline when there is none, a conversation that ended (its end actions wrote facts natively), a scene that ended, a
// new day (T2R.update writes natively), a world copy (mp_progress_snapshot_apply), a burst of writes the fast path left alone, and the
// net itself: due MP_PROG_FACT_NET_FRAMES after the last scan, started at a calm moment, at the latest after MP_PROG_FACT_NET_MAX.
function mp_prog_fact_plan(_st) {
    var _fc = __mt_runtime().fc;
    if (_st.fdue == undefined) { mp_prog_fact_period(_st); }
    if (_st.facts == undefined) { mp_prog_fact_want(_st, "base", 90); }
    if ((_st.dirty[$ "fscan"] ?? 0) > 0) {
        _st.dirty.fscan = 0;
        mp_probe("hook_fscan_start");
        mp_prog_fact_want(_st, "conv");
    }
    var _scn = (MIST != undefined && MIST.is_running());
    if (_st.scn && !_scn) { mp_prog_fact_want(_st, "scene", 30); }
    _st.scn = _scn;
    if (_st.cal != CALENDAR.time) {
        if (_st.cal != undefined) { mp_prog_fact_want(_st, "day", 120); }
        _st.cal = CALENDAR.time;
    }
    if (_fc >= _st.fdue) { mp_prog_fact_want(_st, "net", 0, _fc < _st.fhard); }
    var _w = _st.fwant;
    if (_w == undefined || _fc < _w.at) { return undefined; }
    if (_w.calm && !mp_prog_calm()) { return undefined; }
    return _w;
}

// A scan ended (a baseline scan finds nothing by definition): count what it found. For the net itself that is what no hook caught,
// for the others (conversation, scene, day, world) what the game wrote natively as expected. Lab: probes, pf "nf" (MpManager.gml).
function mp_prog_fact_done(_fs) {
    if (_fs.base) { return; }
    var _n = _fs.found;
    mp_probe("fscan_" + _fs.why);
    if (_n > 0) { mp_probe("ffound_" + _fs.why, _n); }
    if (_fs.why == "net") { mp_pf_add("nf", _n); }
    if (_n <= 0) { return; }
    var _nm = global[$ "mp_fnames"];
    if (_nm == undefined) { _nm = []; global.mp_fnames = _nm; }
    for (var _i = 0; _i < array_length(_fs.names_found) && array_length(_nm) < 40; _i++) { array_push(_nm, _fs.why + ":" + string(_fs.names_found[_i])); }
}

// FARM_EXPANDED, house size, upper floor and variant are set directly (obj_ryis_store.gml:110-125, 303-311): no
// method to wrap, so these four are compared every tick. Wallpaper and flooring come through the wrapped apply_*.
function mp_prog_home_scalars(_st) {
    try { // called straight from the tick, not through mp_prog_guarded
        var _hs = string(FARM_EXPANDED) + "|" + string(DECOR.size_upgrade) + "|" + string(DECOR.upper_floor) + "|" + string(DECOR.variant);
        if (_st.hs == _hs) { return; }
        if (_st.hs != undefined) { _st.dirty.home = MP_HOOK_PASSES; mp_probe("hook_home_scalar"); }
        _st.hs = _hs;
    } catch (_e) { mp_prog_err("hook_home_scalar", _e); }
}

// Facts written since the last tick (T2R.write names in dfacts): compare just those with the baseline and send the
// difference as the scan would. Names the sliced scan is about to look at are marked touched, so its older copy of the
// world cannot send the stale value after this one. During a baseline scan nothing is sent: the baseline is being built.
function mp_prog_fact_fast() {
    var _st = mp_progress_state();
    var _names = struct_get_names(_st.dfacts);
    _st.dfacts = {};
    if (array_length(_names) == 0 || _st.facts == undefined) { return; }
    if (_st.fscan != undefined && _st.fscan.base) { return; }
    if (array_length(_names) > MP_HOOK_FACT_BULK) { mp_prog_fact_want(_st, "bulk", 60); return; } // the scan takes them: it looks at all names
    var _chunk = {};
    var _n = 0;
    var _del = [];
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _nm = _names[_i];
        var _v = undefined;
        try { _v = T2R.read(_nm); } catch (_e) { mp_prog_err("fact_fast_read", _e); continue; }
        if (is_nullish(_v)) { _v = undefined; }
        if (_v == undefined) {
            if (_st.facts[$ _nm] == undefined) { continue; }
            struct_remove(_st.facts, _nm);
            if (_st.fscan != undefined) { _st.fscan.touched[$ _nm] = true; }
            if (mp_prog_flap_ok(_nm)) { array_push(_del, _nm); }
            continue;
        }
        var _sig = mp_prog_sig(_v);
        if (_st.facts[$ _nm] == _sig) { continue; }
        _st.facts[$ _nm] = _sig;
        _st.ffast[$ _nm] = true;
        if (_st.fscan != undefined) { _st.fscan.touched[$ _nm] = true; }
        if (!mp_prog_flap_ok(_nm)) { continue; }
        _chunk[$ _nm] = _v;
        _n += 1;
        if (_n >= MP_PROG_FACT_CHUNK) {
            mp_emit_event({ k: "p_fc", f: mp_prog_copy(_chunk), del: [] });
            _chunk = {};
            _n = 0;
        }
    }
    if (_n > 0 || array_length(_del) > 0) { mp_emit_event({ k: "p_fc", f: mp_prog_copy(_chunk), del: _del }); }
}
