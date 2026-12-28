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

// _grid false: the mark comes from the partner's event (no grid write here, MpProgress.gml mp_prog_qc).
function mp_hook_dirty(_area, _passes = MP_HOOK_PASSES, _grid = true) {
    try {
        if (mt_role() == "off") { return; }
        mp_progress_state().dirty[$ _area] = _passes;
        // only areas with a write path into the grid: a use or interaction (subs), crafting (store), a quest step (QuestLog.gml:117 erases
        // objects), an animal (grazing erases grass), home decor (floor, upgrade). Museum, seals, boxes: no grid write; the chest menu marks itself.
        if (_grid && (_area == "subs" || _area == "store" || _area == "quests" || _area == "animals" || _area == "home")) { mp_grid_mark(_area); }
        mp_probe("hook_" + _area);
        mt_fhn_kick(); // something may have changed hands: her bag and stats go to the host now (MpFarmhandNet.gml)
    } catch (_e) { mp_prog_err("hook_" + _area, _e); }
}

// The grid may change now (S24a): the grid scan runs every tick for a while (mp_grid_heat), the only way it runs between the day's
// cross-checks (MpMutations.gml mp_grid_scan_due). _why names the hook in the probes (grid_mark_<why>). Lab: mp_grid_mute drops it (RH1 red).
function mp_grid_mark(_why) {
    var _m = global.mp_grid_mute; // lab: true mutes all, a string "tool,subs" the named hooks
    if (_m == true || (is_string(_m) && string_pos("," + _why + ",", "," + _m + ",") > 0)) { return; }
    mp_grid_heat();
    mp_probe("grid_mark_" + _why);
}

// tool.targets is a filter in the Tool state (AriFsm.gml): every frame of a charge and at the swing that hoes, waters, chops, picks or digs.
// A charge can outlast the heat of the use that started it (items.use_guard); undefined keeps the cells.
function mp_hook_tool_targets(_targets, _ctx) {
    try { if (mt_role() != "off") { mp_grid_mark("tool"); } } catch (_e) { mp_prog_err("hook_tool", _e); }
    return undefined;
}

// player.sword_swing_guard: each swing of a combo (grass, weeds, breakables). Only a real false vetoes.
function mp_hook_sword(_ctx) {
    try { if (mt_role() != "off") { mp_grid_mark("sword"); } } catch (_e) { mp_prog_err("hook_sword", _e); }
    return undefined;
}

// combat.tarball_grid: each frame a tar ball or bomb can hurt (obj_damage_tarball.gml), before it picks, chops or slashes the grid without a
// swing (GM-W05: unmarked, a break by both at once doubled its drop, MpItems.gml mp_harvest_race). A shot that cannot touch the grid stays cold.
function mp_hook_tarball(_t, _ctx) {
    try {
        if (mt_role() != "off" && (_t[$ "can_pick_grid_objects"] == true || _t[$ "can_chop_grid_objects"] == true || _t[$ "can_destroy_grid_objects"] == true)) { mp_grid_mark("bomb"); }
    } catch (_e) { mp_prog_err("hook_tarball", _e); }
    return undefined;
}

// resource.node_picked (Pick.gml pick_node, rock or dig site, any caller): the Resonance perk breaks a rock after a monster death (MonsterUtils.gml).
function mp_hook_node_picked(_ctx) {
    try { if (mt_role() != "off") { mp_grid_mark("pick"); } } catch (_e) { mp_prog_err("hook_pick", _e); }
}

// spells.cast_done (Spells.gml cast_spell end, also the pinned-spell key without a menu): Growth levels crops, grass, trees and bushes
// around, SummonRain waters the whole grid (Weather.gml water_all). FireBreath mows while fire_breath_time (frames) runs: heated that long too.
function mp_hook_spell(_spell) {
    try {
        if (mt_role() == "off") { return; }
        mp_grid_mark("spell");
        mt_pf_rain(_spell); // her storm on the partner's screen too (MpPuppet.gml)
        if (_spell == Spell.FireBreath && !(global.mp_grid_mute == true)) {
            global.mp_grid_hot_to = max(global.mp_grid_hot_to, __mt_runtime().fc + max(0, ARI.fire_breath_time) + MP_GRID_HOT_FRAMES);
        }
    } catch (_e) { mp_prog_err("hook_spell", _e); }
}

// game.room_transition_pre (Taxi.gml taxi_player, still in the old room): a full scan sends what changed here since the last one, so a
// change no hook marked is not lost with the room's baseline; on a cold grid each hit counts as a find (mp_grid_found "leave").
// What the animals of the farm eat after it goes out from the next room (MpMutations.gml mp_grid_grazed).
function mp_hook_room_leave(_ctx) {
    try {
        if (mt_role() == "off" || mp_local_only() || CURRENT_LOCATION_ID == LocationId.Dungeon || !mp_grid_hooks_on()) { return; }
        mp_grid_flush("leave");
    } catch (_e) { mp_prog_err("hook_room_leave", _e); }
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
    // a turn-in popup holds the object from when it opened; if the partner moved the quest on meanwhile, the object is no longer
    // the live one. Paying it would double the rewards or finish the quest again, so it does nothing (S25).
    if (QUEST_LOG.active.get(self.quest_name) != self) {
        mp_probe("quest_stale");
        if (ANCHOR.get_menu(Menu.InfoToasts) != undefined) { create_notification(ANCHOR.wrap_for_local(mt_tr("quest_stale"))); }
        return ProgressOutput.NextStage;
    }
    // another scene's end must not pay a quest whose own scene still waits for the partner (MpIntro.gml)
    if (mp_qhold_vetoes(self)) { mp_probe("qhold_veto"); return ProgressOutput.NextStage; }
    mp_hook_dirty("quests");
    var _its = [], _stage = self.current_stage, _skip = true;
    try {
        _skip = (mt_role() == "off" && array_length(mt_fh_store()) == 0) || mp_prog_personal_quest(self.quest_name); // Solo on a farm with a stored figure: she is owed it (MpOwed.gml)
        if (!_skip) { mp_ql_collect(self.quest.tasks.get(_stage).reward_list, _its); }
    } catch (_e) { mp_prog_err("ql_stage", _e); _skip = true; }
    try { if (!_skip) { mp_prog_qown_note(self); } } catch (_e) { mp_prog_err("qown_note", _e); } // one turn-in (MpProgress.gml)
    var _fg = undefined;
    try { _fg = mt_fest_gather_pre(self); } catch (_e) { mp_prog_err("fest_pre", _e); } // a festival's morning count (MpFest.gml)
    var _snap = mp_ql_snap();
    var _r;
    try { _r = self.__mp_progress(); } catch (_pe) { try { mt_fest_gather_post(self, _fg); } catch (_e) {} throw _pe; } // her chest copy back even then
    try { mt_fest_gather_post(self, _fg); } catch (_e) { mp_prog_err("fest_post", _e); }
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
    var _r = mt_fest_grant(_aq, self.orig); // the game's grant; a team festival's prize once (MpFest.gml)
    try { mp_ql_mark(_snap); } catch (_e) { mp_prog_err("ql_mark", _e); }
    return _r;
}

function mp_hook_t2_write(_name, _value, _expiration) {
    _value = mp_rom_veto(_name, _value); // no romance with the other player's villager (MpRomance.gml)
    if (mp_wsc_veto(_name, _value, mp_wsc_on())) { show_debug_message("[MT] wedding scene: " + _name + " stays"); _value = T2R.read(_name); } // the players' wedding weds no villager (MpWeddingScene.gml)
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
    if (mt_role() != "off") { mp_progress_state().dereg[$ string(_animal.idx)] = _animal; } // sold? mp_prog_sales_take looks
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

function mp_hook_install_quests() {
    if (QUEST_LOG == undefined || QUEST_LOG[$ "__mp_start"] != undefined) { return; }
    QUEST_LOG.__mp_start = QUEST_LOG.start;
    QUEST_LOG.start = method(QUEST_LOG, mp_hook_quest_start);
    QUEST_LOG.__mp_complete = QUEST_LOG.complete;
    QUEST_LOG.complete = method(QUEST_LOG, mp_hook_quest_complete);
    mp_hook_sweep_quests();
    mp_probe("install_quest");
}

// Every frame (MpBoot.gml): the host plays a shared farm in Solo. Only the quest hooks and the scene gate, only with a figure in the save:
// what he turns in is owed to her, and her heart scenes are not his (MpIntro.gml mp_scene_gate).
function mp_hook_solo_quests() {
    try {
        if (mt_role() == "off" && array_length(mt_fh_store()) > 0) {
            mp_hook_install_quests();
            if (MIST != undefined) { mp_scene_install(); }
        }
    } catch (_e) { mp_prog_err("hook_solo", _e); }
}

// Once per object instance. Called from every progress tick, cheap when everything is wrapped.
function mp_hook_install() {
    try {
        mp_hook_install_quests();
        if (T2R != undefined && T2R[$ "__mp_write"] == undefined) {
            T2R.__mp_write = T2R.write;
            T2R.write = method(T2R, mp_hook_t2_write);
            mp_probe("install_t2");
        }
        if (T2R != undefined && T2R[$ "__mp_conv_start"] == undefined) { // the name of the line that starts, for the figure's timed lines (MpFarmhand.gml)
            T2R.__mp_conv_start = T2R.conversation_start;
            T2R.conversation_start = method(T2R, mp_hook_conv_start);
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
        mt_wr_install(); // props sent right away, the renown reward once per farm (MpWorldRolls.gml)
    } catch (_e) { mp_prog_err("hook_install", _e); }
}

// Pathfinding.gml:112 crashes the game when the Rust map graph has no route. The graph has no link from player_home or the
// farm to the town (lab 4.5 F1), and it refuses blocked or off-grid cells: a villager sent there made the game stop, on the
// joiner's screen (S07 failures 1 to 3: "cannot get to their destination", "bad object undefined").
// Without a route the villager does not walk (K4, docs/v6-hooks-spike.md): in the room the player stands in it stays where
// it is (itinerary item start, start, 0; the schedule counts it as arrived, the next schedule step or the host's rows put it
// right), outside the room it is simply there (item end, end, 0: no instance sees the jump; an item from one place to
// another would hand the target's coordinates to the local path of the loaded room, PathfindingUtils.gml:35-43).
// This also covers the wedding-day crash of stab/5.5 (a villager standing in the room, her target in another place, no map route):
// she stays, no jump, no fade, no agent call (lab 08.12.2026: fresh body and one that walked before, both without "bad object" and
// "Database mismatch"; tests/lab/runs/2026-12-08-merge55b.md). In a scene (MIST) the game's own path runs, except in the time jump
// at its end. With the role off the game is untouched. Logged once per villager and day.
function mp_hook_map_path(_from, _to) {
    // A scene's own walks use the game's path; but the time jump at the end of a scene (clean_up_scene, Mist.gml:947) runs while MIST is
    // still running and walks every villager through this function: that one is ours (IN_NPC_TIME_JUMP).
    if (MIST != undefined && MIST.is_running() && !IN_NPC_TIME_JUMP) { return self.__mp_map_path(_from, _to); }
    var _none = false;
    try {
        if (mt_role() != "off") {
            hyperpath_calculate_map_path(location_id_to_string(_from.location_id), location_id_to_string(_to.location_id),
                _from.pos.x, _from.pos.y, _to.pos.x, _to.pos.y);
        }
    } catch (_e) { _none = true; }
    if (!_none) { return self.__mp_map_path(_from, _to); }
    var _here = _from.location_id == CURRENT_LOCATION_ID;
    mp_probe(_here ? "map_path_stay" : "map_path_none");
    try { // the log and the name search must not end the game from inside the shell; the answer below does not depend on them
        var _who = "?";
        for (var _i = 0; _i < NpcId.LEN; _i++) { if (NPCS[_i].location_position == _from) { _who = string(_i); break; } }
        var _seen = global[$ "mp_wayfail_seen"] ?? {};
        var _key = _who + "@" + string(CALENDAR.time);
        if (_seen[$ _key] == undefined) {
            global.mp_wayfail_seen = _seen;
            _seen[$ _key] = true;
            show_debug_message("[MT] no map route " + location_id_to_string(_from.location_id) + " -> " + location_id_to_string(_to.location_id)
                + " (villager " + _who + ", " + (_here ? "stays" : "arrives at once") + ")");
        }
    } catch (_e2) { show_debug_message("[MT] no map route log failed: " + string(_e2)); }
    var _at = _here ? _from : _to;
    var _items = List();
    _items.push(new ItineraryItem(_at, _at, 0));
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
// Grazing comes through it too (Animal.feed, then AnimalFsm.gml cleanup_food erases the grass or crop): mp_hook_dirty marks the grid.
function mp_hook_animal_heart(_amount, _animal) {
    mp_hook_dirty("animals");
    return undefined;
}

// T2R.conversation_start (wrapped in mp_hook_install): the path of the line that starts is its fact name; the finished hook below reads it
// (MpFarmhand.gml mt_fh_timed_heard), because the hook's own context carries only the event name.
function mp_hook_conv_start(_npc_id, _name) {
    global.mt_conv_name = _name;
    if (global[$ "mp_lab_conv_log"] != undefined) { array_push(global.mp_lab_conv_log, { s: _name }); } // lab only (MpLab.gml mp_lab_conv_log): which talks name their line
    return self.__mp_conv_start(_npc_id, _name);
}

// dialogue.conversation_finished: its end actions wrote world facts natively (t2_write_world_fact, not T2R.write) and an
// animal conversation can set the breeding treat. The fact scan starts at once instead of at its next period.
function mp_hook_conversation(_ctx) {
    if (global[$ "mp_lab_conv_log"] != undefined) { array_push(global.mp_lab_conv_log, { f: global[$ "mt_conv_name"] }); } // lab only
    try { mt_fh_timed_heard(global[$ "mt_conv_name"]); } catch (_e) { show_debug_message("[MT] timed line not noted: " + string(_e)); }
    global.mt_conv_name = undefined;
    global.mt_fh_heard_dirty = true; // a line may have been recorded for good: the figure part "heard" reads again (MpFarmhand.gml)
    mp_hook_dirty("animals");
    mp_hook_dirty("fscan", 1); // a flag, not a countdown: it waits for a running scan to end, then one more scan starts
}

// Her chests stay shut until the first world copy is in (MpChests.gml mp_chest_lock_frozen); paying a recipe from a chest is the same edit.
function mp_craft_chests_frozen() {
    return mt_role() == "join" && ((mp_world_apply_pending() && !mp_world_part_inbound()) || mp_local_only()); // her partial repair never locks (AP-51)
}

// crafting.pay_component_costs is a guard (Recipe.gml:269): it pays from chests in every location, also other rooms.
// The partner may have emptied the shared chest between this player's check and this payment (a menu checks at OK, pays when
// its card closes); the vanilla payment then asserts "Failed to fulfill item component costs!" and the game ends.
// Veto in that case and hand out nothing: no crash, and nobody gets a result that was not paid for.
function mp_hook_craft_guard(_ctx) {
    mp_hook_dirty("store");
    var _comps = ITEM_PROTOTYPES[_ctx.item_id].recipe.components;
    var _bagOnly = mp_craft_chests_frozen();
    for (var _i = 0; _i < _comps.count(); _i++) {
        var _c = _comps.get(_i);
        if (_c.type != RecipeComponentType.Item) { continue; }
        var _fine = can_fulfill_component(_c, _ctx.item_id, _ctx.quantity, _ctx.context);
        if (!_fine || (_bagOnly && ARI.inventory.item_id_quantity(_c.item_id) < get_modified_component_count(_c, _ctx.context, _ctx.item_id) * _ctx.quantity)) {
            mp_probe("craft_pay_short");
            if (_fine) { mt_sorter_toast(mt_str("craft_frozen")); } // only the missing world copy kept the chests out, not the partner's take
            // The menu hands out its results right after paying: nobody paid, so nothing is handed out (the partner took the ingredient).
            var _menu = ANCHOR.get_menu(Menu.Crafting);
            if (_menu != undefined) { _menu.item_lists.clear(); }
            return false;
        }
    }
    // Paid from a chest the partner may take from at the same moment: mp_chest_slot_give_back then takes the results back, not the ingredient.
    var _cr = { t: current_time(), res: _ctx.item_id, n: _ctx.quantity, pay: [], es: 0 }; // one for all ingredients of the craft: pay [item id, count per result], es essence per result
    for (var _i = 0; _i < _comps.count(); _i++) {
        var _c = _comps.get(_i);
        if (_c.type == RecipeComponentType.Essence) { _cr.es = _c.count; }
        if (_c.type != RecipeComponentType.Item) { continue; }
        var _per = get_modified_component_count(_c, _ctx.context, _ctx.item_id);
        array_push(_cr.pay, [_c.item_id, _per]);
        if ARI.inventory.item_id_quantity(_c.item_id) >= _per * _ctx.quantity { continue; } // paid from the bag, no chest slot changes
        global.mp_craft_paid[$ string(_c.item_id)] = _cr;
    }
    return undefined;
}

// input.take_press fires when a key is pressed at a thing in the room, before the game reads its callback. A room built again (entered, a world copy)
// has the game's own callbacks until the next sync tick wraps them: a press in that gap gave twice (lab money16, masch4, 26.12.2026). So wrap here too.
function mp_hook_press(_ctx) {
    if (mt_role() == "off") { return undefined; }
    var _fns = [mp_mreq_install, mp_prog_ftrap_install, mp_chest_throw_install, mt_lf_install, mp_rom_install];
    for (var _i = 0; _i < array_length(_fns); _i++) {
        var _fn = _fns[_i];
        try { _fn(); } catch (_e) { mp_prog_err("hook_press", _e); }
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
            mp_grid_mark("storage"); // slots moved in a chest: the last look comes within a few ticks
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
