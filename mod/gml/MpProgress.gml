// Shared progress (purse, renown, quests, turn-in boxes, museum, seals, world facts,
// NPC relationships, animals). Host is authoritative; every event kind starts with "p_".
// Entry points (hooked from other files, see MP_PROGRESS_HOOK): mp_progress_tick,
// mp_progress_apply_event, mp_progress_snapshot_build, mp_progress_snapshot_apply,
// mp_progress_is_personal_fact.

// periods in frames, turned into ticks by mp_ticks()
#macro MP_PROG_POLL_EVERY  60
#macro MP_PROG_FACT_NET_FRAMES 3000  // the fact net (a full scan) is due this long after the last scan (frames, not ticks) ...
#macro MP_PROG_FACT_NET_MAX    18000 // ... and then waits for a calm moment; at the latest this long after the last scan it runs anyway
#macro MP_PROG_FACT_CALM       30    // calm: the player has stood still for this many frames, or the game is paused (menu, scene)
#macro MP_PROG_FACT_SCAN_FRAMES 60 // a fact scan is spread over this many frames
#macro MP_PROG_BCAST_EVERY 900
#macro MP_PROG_FACT_CHUNK  40
#macro MP_PROG_FLAP_LIMIT  6
#macro MP_PROG_FLAP_WINDOW 1800
#macro MP_FTRAP_INTERACTION_REACH 96

global.mp_ftrap_open_claim = undefined;
global.mp_ftrap_pending = undefined;
global.mp_ftrap_done = {};  // host: "sid.q" of her ask -> { a, ok, r, t }, his answer to it: the same ask again gets it again, the world copy carries it

function mp_prog_new_state() {
    return {
        role:   mt_role(),
        tc:     0,
        ready:  false,
        sid:    string(irandom(2147483646)),
        num:    { g: mp_prog_num_new(), r: mp_prog_num_new() },
        quests: undefined,
        museum: undefined,
        seals:  undefined,
        unl:    undefined,  // shared unlocks at the last poll, undefined while the switch is off (MpUnlocks.gml)
        ftrap:  undefined,  // fish trap signature at the last poll
        tib:    {},
        tibb:   {},   // joiner: turn-in box "<quest>:<box>" -> { st, a } the box as last shared with the host (base of her delta)
        qc:     {},   // counted quest requirements: "<quest>:<stage>:<key>" -> { left } (host) or { cur } (joiner)
        qown:   {},   // joiner: turn-in key (mp_ql_key) -> her own turn-in since the last copy (mp_prog_qown_note)
        qcut:   undefined, // joiner: the same while a copy is applied (mp_owed_copy)
        npcs:   {},
        nphp:   {},   // villager id -> {hp, cd}: hearts last sent or applied, and the day (the base of a heart delta)
        facts:  undefined,
        fscan:  undefined,
        fwant:  undefined,  // a fact scan that waits to start: { why, at (frame), calm } (MpHooks.gml mp_prog_fact_plan)
        fgo:    "net",      // why the running scan started
        fdue:   undefined,  // frame the fact net becomes due
        fhard:  0,          // frame from which it runs without waiting for a calm moment
        scn:    false,      // a scene was running at the last tick
        cal:    undefined,  // calendar day at the last tick
        flap:   {},
        flap_t: 0,
        vol:    {},
        animals: undefined,
        astat:  {},
        apend:  {},   // animal idx -> current_time() its p_an went out (mp_prog_adoption_yields)
        dereg:  {},   // animal idx -> the animal, taken out of a stable since the last look at the purse (mp_prog_sales_take)
        sold:   {},   // animal idx -> true: sold by either of us, no world copy and no late move of the other brings it back
        manger: {},
        home:   undefined,
        bought: {}, // size purchases made here (mp_prog_home_bought), until the partner's p_hm names the same one
        hs:     undefined,  // home scalars (MpHooks.gml)
        dirty:  {},         // area -> polls still owed after a game hook (MpHooks.gml)
        dfacts: {},         // fact names T2R.write touched since the last tick
        ffast:  {},         // names the fast path sent since the last scan began (probe: scan must not find them different)
        errs:   {},
        errm:   {},         // where -> last error text (lab: mp_lab_ver, to find what failed, e.g. p_fc in the mine)
    };
}

function mp_progress_state() {
    if (global[$ "mp_prog"] == undefined) { global.mp_prog = mp_prog_new_state(); }
    return global.mp_prog;
}

function mp_prog_num_new() {
    return { last: undefined, seq: 0, pend: [], hlast: {}, bsig: "", cut: {} }; // cut: host, joiner session id -> gold of her debits the purse could not cover (without a figure)
}

function mp_prog_copy(_v) {
    return json_parse(json_stringify(_v));
}

function mp_prog_err(_where, _e) {
    var _st = mp_progress_state();
    var _n = (_st.errs[$ _where] == undefined) ? 0 : _st.errs[$ _where];
    _st.errs[$ _where] = _n + 1;
    _st.errm[$ _where] = string_copy(string(_e), 1, 300);
    mp_diag_err(_where, _e); // MpDiag.gml, after the count so the report's "errs" includes this error
    if (_n < 3) { show_debug_message("[MT] progress " + _where + " failed: " + string(_e)); }
}

function mp_prog_sig(_v) {
    if (_v == undefined) { return "undefined"; }
    if (is_struct(_v) || is_array(_v)) { return json_stringify(_v); }
    return string(_v);
}

// ---------------------------------------------------------------- personal-fact filter

// true = stays per player / per machine, never synced. Everything else is shared world state.
// Remembered per name: the fact poll asks for every world fact and the rule below is ~30 string calls.
// The class is remembered (0 shared, 1 personal, 2 hearts), not the answer: hearts are personal only in own mode.
function mp_progress_is_personal_fact(_name) {
    if (global[$ "mp_prog_personal"] == undefined) { global.mp_prog_personal = {}; }
    var _hit = global.mp_prog_personal[$ _name];
    if (_hit == undefined) {
        _hit = mp_prog_heart_fact(_name) ? 2 : (mp_prog_personal_rule(_name) ? 1 : 0);
        // a scene name before the game data (MpRomance.gml mp_rom_scene) is asked again later
        if (global[$ "mp_rom_scenes"] != undefined || string_copy(_name, 1, 14) != "cutscene_seen_") { global.mp_prog_personal[$ _name] = _hit; }
    }
    return _hit == 1 || (_hit == 2 && mp_hearts_own());
}

// ---------------------------------------------------------------- hearts per player (5.5.8)
// Each player has her own hearts with every villager, as in Stardew: talk, gifts (gift_flag, talk_flag, times_spoken_today,
// gifts_given, known_gift_preferences), scene heart points and the heart scenes (<npc>_<n>_hearts) are hers. They live in
// each player's own game save (NPCS), the joiner's included, so they never travel. Since 1.0 the romance too: <npc>_status,
// its derived facts, dates and proposals are each player's (MpRomance.gml), a villager in the other's romance is locked there.
// Shared stays: quest and story facts, the history of the other scenes. A farm made with the rule hearts "shared" (MpLobby.gml,
// fixed with the farm) and a partner without "hpp" in out.json (5.5.7 or older) keep the old shared hearts on both sides.
// A link drop keeps the last verdict: flipping to own and back would drop the heart facts at an older partner (fact net del)
// and send stale p_np. Until the first partner of this save is read: own.
function mp_hearts_own() {
    if (mp_rom_shared()) { return false; }
    var _p = global.mp_partner;
    if (_p != undefined) { global.mp_hearts_last = (_p[$ "hpp"] == true); }
    return global[$ "mp_hearts_last"] ?? true;
}

function mp_scene_is_heart(_sc) {
    return is_string(_sc) && string_ends_with(_sc, "_hearts");
}

// Facts the game derives from the own hearts (Npc.gml report_hearts, T2r.gml write_most_liked_npc), the heart, date and proposal
// scenes seen, and the relationship status with its facts (MpRomance.gml mp_rom_fact).
function mp_prog_heart_fact(_name) {
    if (string_copy(_name, 1, 14) == "cutscene_seen_") {
        var _sc = string_delete(_name, 1, 14);
        return mp_scene_is_heart(_sc) || mp_rom_scene(_sc);
    }
    // her last talk (a clock, t2 writes it at each talk), her gift counters and flags: each player's own action (KERN-19 run 3: caldarus_was_last_spoken_to)
    return string_ends_with(_name, "_heart_level") || string_ends_with(_name, "_was_last_spoken_to") || string_ends_with(_name, "_good_birthday_gift")
        || matches(_name, "most_liked_npc", "most_liked_dateable", "most_special_human", "good_gifts_given", "has_given_any_hated_gift")
        || mp_rom_fact(_name);
}

// The host's villagers from a snapshot: with an older partner as before (his values win). In own mode only once, as
// the start value of a joiner whose co-op save comes from before 5.5.8 (mt_modsave_load sets mp_hearts_migrate).
function mp_prog_snap_hearts(_npcs) {
    if (!is_array(_npcs)) { return; }
    var _own = mp_hearts_own();
    if (_own && global.mp_hearts_migrate != true) { return; }
    // migration takes the larger value (live path): hearts she gained alone before the first join stay
    for (var _n = 0; _n < array_length(_npcs); _n++) { mp_prog_npc_apply(_npcs[_n], !_own); }
    if (_own) {
        global.mp_hearts_migrate = false;
        show_debug_message("[MT] hearts: the shared hearts are her start value, from now on each player keeps her own");
    }
}

global.mp_hearts_migrate = false;

// AP-52: what the villagers' schedules write (assets/t2/Schedules/**/*.s.toml: start_writes, end_writes, on_arrival_writes,
// on_departure_writes; game build 25915137, without rjt_*, *_zone, *_drinking, which the rule below has, and without dragon_market and
// summer_tuesday_progress, which the story cutscene dragon_tablet_pt_4 writes too). Each machine runs the schedules,
// so each writes these itself; inn_counter is "+= 1" on each villager's arrival (lab 13.12.2026: inn_counter stayed different for good).
// shortcut: a fixed list, a game update that adds a schedule write needs it here (the digest then names it as "f:<name>").
// (In the function, not a macro: the answer is kept per name by mp_progress_is_personal_fact, so the list is built rarely.)

function mp_prog_personal_rule(_name) {
    if (mp_prog_fest_fact(_name)) { return true; }
    if (matches(_name, "gold", "essence", "health", "health_percent", "mana", "mana_percent",
                "stamina", "stamina_percent", "held_item", "slept_last_minute", "date", "date_time",
                "day_time", "ari_birthday", "ari_name", "is_ari_birthday", "gift_given", "gift_desire",
                "has_ever_fainted", "location", "year_time", "quest_last_started_at_time", "npc", "building", "is_inside")) { return true; } // location, building, is_inside: where she stands; year_time: the clock, read a frame apart (KERN-19 run 2)
    // npc: no table declares it (t2.meta.toml) and no GML writes it; the engine sets it to the villager of the last T2R.request_conversation,
    // which each machine calls for the villagers near its own player (par_NPC.gml update_talk_status, obj_dragonshrine.gml): lobby join f:npc
    if (string_copy(_name, 1, 4) == "rjt_" || string_copy(_name, 1, 9) == "mt_given_") { return true; } // mt_given_: a scene's items she had (MpSceneCatchup.gml)
    // A heard line: the engine writes the conversation's own path when it plays (its "refresh" timer), not through T2R.write. No quest, scene
    // or schedule of the game's tables reads one, so each player hears the villagers for herself (KERN-19 run 4).
    if (string_copy(_name, 1, 14) == "Conversations/") { return true; }
    // update_daily writes these from the player's own items_acquired, perks and skills (T2r.gml); the figure part keeps all three per player
    if (string_copy(_name, 1, 9) == "had_item_" || string_copy(_name, 1, 14) == "perk_unlocked_" || _name == "perk_count"
        || matches(_name, "archaeology_level", "blacksmithing_level", "combat_level", "cooking_level", "farming_level", "fishing_level", "mining_level", "ranching_level", "woodcrafting_level")) { return true; }
    // each player judges her own animal: the name and kind the festival stand wrote are hers
    if (string_ends_with(_name, "_animal_festival_name") || string_ends_with(_name, "_animal_festival_type")) { return true; }
    if (string_copy(_name, 1, 14) == "cutscene_seen_") {
        return mp_scene_completion_is_personal(string_delete(_name, 1, 14));
    }
    // A personal quest's start and completion facts belong to the same player as its log.
    if (string_copy(_name, 1, 6) == "quest_") {
        if (string_ends_with(_name, "_in_progress")) { return mp_prog_personal_quest(string_copy(_name, 7, string_length(_name) - 18)); }
        if (string_ends_with(_name, "_complete")) { return mp_prog_personal_quest(string_copy(_name, 7, string_length(_name) - 15)); }
    }
    // NPC schedule simulation runs on each machine; do not overwrite it (_building: the schedule's own <npc>_building, AP-52 lab 13.12.2026 reina_building)
    if (array_contains(["adeline_business_review", "adeline_inn_work", "adeline_playing_poker", "animal_festival_today", "archaeology_discussion_inn", "archaeology_discussion_museum", "baked_goods_taste_test", "baked_goods_taste_test_day", "balor_playing_poker", "balor_taste_test", "bathhouse_counter", "blacksmith_business", "brewing_supplies", "caldarus_counter", "caldarus_market_count", "carpenter_business", "celine_new_tools", "celine_playing_poker", "clinic_counter", "dell_taste_test", "dozy_checkup", "dragonguard_business", "eiland_dig_day_er", "eiland_dig_day_n", "eiland_dig_day_wr", "elsie_has_performed", "elsie_performance", "elsie_performance_night", "errol_dig_day_er", "errol_dig_day_n", "errol_dig_day_wr", "errol_museum_day", "farm_groceries", "fountain_play", "general_store_business", "girls_night", "group_one_beach_day", "group_three_beach_day", "group_two_beach_day", "hayden_house_dinner", "hayden_inn_breakfast_farm_work", "hayden_town_work_day", "hemlock_made_tea", "hemlock_playing_poker", "hemlock_taste_test", "hemlock_tired_after_performance", "hide_and_go_seek", "inn_business", "inn_counter", "jh_date_night", "jo_and_hem_performance", "jo_and_hem_performance_night", "josephine_taste_test", "juniper_babysits", "kids_beach_day", "landen_museum_visit", "luc_taste_test", "manor_dinner_argument", "manor_dinner_eeea", "maple_shadowing_adeline", "maple_taste_test", "march_forge_work_day", "march_is_in_bed", "march_taking_orders", "market_is_back", "na_work_date", "nh_date_night", "olric_forge_work_day", "olric_workout", "rain_counter", "rain_group_0", "rain_group_1", "rain_group_2", "rained_yesterday", "rainy_inn_night", "rainy_soup", "reina_playing_poker", "ryis_carpenter_business", "ryis_injured_day", "ryis_town_work_day", "seridia_casting_spells", "seridia_counter", "seridia_market_count", "shooting_star_festival_day", "swing_play", "taste_testing_day", "terithia_playing_poker", "terithia_story_time", "valen_babysits", "valen_outdoor_work", "wall_inspection"], _name)) { return true; }
    return string_ends_with(_name, "_building")
        || string_ends_with(_name, "_eating")
        || string_ends_with(_name, "_drinking")
        || string_ends_with(_name, "_can_drink")
        || string_ends_with(_name, "_zone")
        || string_ends_with(_name, "_routine")
        || string_ends_with(_name, "_activity")
        || string_ends_with(_name, "_activity_object")
        || string_ends_with(_name, "_animation")
        || string_ends_with(_name, "_location");
}

// Whom a player asked to a festival and went with (par_NPC.gml, Festivals.gml, the t2 lines of the harvest dance and the shooting star): each player
// asks for herself, on every farm. The dance scene reads harvest_festival_dance_partner; the other player's, arriving in the fade before it, gave her
// the wrong partner. harvest_festival_attended is the festival's own scene, seen by both: shared.
function mp_prog_fest_fact(_name) {
    return matches(_name, "harvest_festival_dance_partner", "shooting_star_date_status") || string_ends_with(_name, "_date_partner")
        || (string_copy(_name, 1, 14) == "shooting_star_" && string_ends_with(_name, "_attended")) || string_copy(_name, 1, 12) == "has_been_to_";
}

// B1 (docs/PLAN-HOSTSAVE.md): the personal facts that travel in the joiner's figure (section "facts"): what only her own play writes and
// nothing re-derives. Not here: the derived ones (levels, had_item_*, perks, quest_*_in_progress/_complete: the game rewrites them from her
// save every morning), schedule and transient facts. The heard lines (Conversations/*) travel in their own section "heard" (MpFarmhand.gml,
// the generated list mod/fiddle/mt_heard.toml), not here.
// shortcut: a fixed list; a new personal fact of a game update needs one line here.
// Names: has_ever_fainted (Patches.gml), quest_last_started_at_time (QuestLog.gml), <size>_animal_festival_name/type (AnimalUtils.gml, sizes
// small and large), good_gifts_given, has_given_any_hated_gift, gave_<npc>_good_birthday_gift (Npc.gml), <npc>_was_last_spoken_to (t2),
// shooting_star_<npc>_attended (t2), has_been_to_shooting_star_festival_with_<npc> (Festivals.gml, the brooch at home). Not the other facts of
// mp_prog_fest_fact: they run out, and their expiry does not travel.
function mp_prog_kept_fixed() {
    return ["has_ever_fainted", "quest_last_started_at_time", "small_animal_festival_name", "small_animal_festival_type",
            "large_animal_festival_name", "large_animal_festival_type", "good_gifts_given", "has_given_any_hated_gift"];
}

// The list comes first and the memo of mp_progress_is_personal_fact last: a name a peer made up never reaches the memo. The name must then
// also be personal (hearts names only in own-hearts mode), so a joiner can neither store nor write a fact of the world.
function mp_prog_fact_kept(_name) {
    var _ok = array_contains(mp_prog_kept_fixed(), _name) || string_copy(_name, 1, 9) == "mt_given_";
    var _last = "_was_last_spoken_to", _gift = "_good_birthday_gift";
    if (!_ok && string_ends_with(_name, _last)) {
        _ok = mt_fh_has("npc", string_copy(_name, 1, string_length(_name) - string_length(_last)));
    } else if (!_ok && string_copy(_name, 1, 5) == "gave_" && string_ends_with(_name, _gift)) {
        _ok = mt_fh_has("npc", string_copy(_name, 6, string_length(_name) - 5 - string_length(_gift)));
    } else if (!_ok && string_copy(_name, 1, 14) == "shooting_star_" && string_ends_with(_name, "_attended")) {
        _ok = mt_fh_has("npc", string_copy(_name, 15, string_length(_name) - 23));
    } else if (!_ok && string_copy(_name, 1, 40) == "has_been_to_shooting_star_festival_with_") {
        _ok = mt_fh_has("npc", string_delete(_name, 1, 40));
    }
    return _ok && mp_progress_is_personal_fact(_name);
}

// ---------------------------------------------------------------- purse + renown

function mp_prog_num_get(_k) { return (_k == "g") ? ARI.gold : ARI.renown; }

// The game's purse never goes below 0 (Ari.gml:362 set_gold). Two players who each buy against the same purse before they hear
// of each other (F4) leave the host short: the shortfall is a debt the next gold pays off first (host tick), and the balance
// she sends the joiner is the purse minus the debt.
function mp_prog_gold_debt() { return mp_progress_state().num.g[$ "debt"] ?? 0; }

// A joiner's debit never takes the host's purse below 0 (no debt to be run up from outside). Returns what the purse could not cover:
// it comes off her own next income (mp_prog_on_num_delta), so a payment taken back later gives back only what it took.
function mp_prog_num_host_add(_k, _d) {
    if (_k != "g") { ARI.modify_renown(_d); return 0; }
    var _cut = max(0, -_d - ARI.gold);
    if (_cut > 0) {
        if (current_time() - (global[$ "mp_num_cut_log"] ?? -MP_NUM_CUT_LOG_MS) >= MP_NUM_CUT_LOG_MS) { // one line a minute, a flood of debits cannot fill the log
            global.mp_num_cut_log = current_time();
            show_debug_message("[MT] progress: a debit of " + string(-_d) + " gold is cut to the purse of " + string(ARI.gold));
        }
    }
    ARI.modify_gold(_d + _cut);
    return _cut;
}

function mp_prog_num_client_set(_k, _v) {
    if (_k == "g") { ARI.set_gold(_v); } else { ARI.set_renown(_v); }
}

function mp_prog_pend_sum(_n) {
    var _s = 0;
    for (var _i = 0; _i < array_length(_n.pend); _i++) { _s += _n.pend[_i].d; }
    return _s;
}

function mp_prog_pend_ack(_n, _ack) {
    var _keep = [];
    for (var _i = 0; _i < array_length(_n.pend); _i++) {
        if (_n.pend[_i].q > _ack) { array_push(_keep, _n.pend[_i]); }
    }
    _n.pend = _keep;
}

function mp_prog_num_emit_client(_k) {
    var _st = mp_progress_state();
    var _ev = { k: "p_nd", n: _k, sid: _st.sid, it: mp_prog_copy(_st.num[$ _k].pend) };
    var _he = _st.num[$ _k][$ "hep"];
    if (is_string(_he)) { _ev.he = _he; } // the host start she knows: another one counts none of these (mp_prog_on_num_delta)
    mp_emit_event(_ev);
}

// The animals the game sold since the last look: out of their stable, in no other and not in daycare (SellAnimalsMenu.gml:137 pays in the same call;
// a move and daycare place the animal in theirs). Returns [idx, value] each.
function mp_prog_sales_take(_st) {
    var _out = [], _ks = struct_get_names(_st.dereg);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _an = _st.dereg[$ _ks[_i]];
        if (_an.stable != undefined || _an.in_daycare()) { continue; }
        _st.sold[$ _ks[_i]] = true;
        array_push(_out, [_an.idx, _an.sell_value()]);
    }
    if (array_length(_ks) > 0) { _st.dereg = {}; }
    return _out;
}

function mp_prog_num_tick(_k) {
    var _st = mp_progress_state();
    var _n = _st.num[$ _k];
    var _cur = mp_prog_num_get(_k);
    if (mp_is_host()) {
        if (_k == "g") { mp_prog_sales_take(_st); }
        var _debt = (_k == "g") ? mp_prog_gold_debt() : 0;
        if (_debt > 0 && _cur > 0) { // new gold pays the debt first
            var _pay = min(_debt, _cur);
            ARI.modify_gold(-_pay);
            _n.debt = _debt - _pay;
            _debt -= _pay;
            _cur = ARI.gold;
        }
        _cur -= _debt;
        var _sig = string(_cur) + "|" + json_stringify(_n.hlast);
        if (_sig != _n.bsig || _st.tc % mp_ticks(MP_PROG_BCAST_EVERY) == 0) {
            _n.bsig = _sig;
            mp_emit_event({ k: "p_nb", n: _k, b: _cur, ak: mp_prog_copy(_n.hlast), ep: _st.sid });
        }
        return;
    }
    if (_n.last == undefined) { _n.last = _cur; return; }
    if (mp_scene_holding()) { _n.last = _cur; return; } // the host's copy of a shared scene pays (MpIntro.gml)
    var _sales = (_k == "g") ? mp_prog_sales_take(_st) : [];
    if (_cur != _n.last || array_length(_sales) > 0) {
        _n.seq += 1;
        var _it = { q: _n.seq, d: _cur - _n.last };
        if (array_length(_sales) > 0) { _it.an = _sales; } // the animals travel with their money: the host counts both or neither
        array_push(_n.pend, _it);
        _n.last = _cur;
        mp_prog_num_emit_client(_k);
    } else if (array_length(_n.pend) > 0 && _st.tc % mp_ticks(MP_PROG_BCAST_EVERY) == 0) {
        mp_prog_num_emit_client(_k);
    }
}

#macro MP_NUM_SEQ_MAX 2147483647 // sequence numbers count from 1; a huge one would shut out every later delta of the session
#macro MP_NUM_SESSIONS_MAX 64 // joiner session ids the host keeps a last sequence number for
#macro MP_NUM_ITEMS_MAX 64 // entries per p_nd (one tick's worth, mp_prog_num_emit_client)
#macro MP_NUM_DELTA_MAX 10000000 // one gold delta (one tick's sum), either sign; above any real sale or purchase
#macro MP_NUM_RENOWN_DELTA_MAX 100000 // the same for renown
#macro MP_NUM_CUT_LOG_MS 60000 // a cut debit is logged at most this often

// A delta entry from the joiner: a whole sequence number and a whole amount in range. NaN fails both comparisons, text is no real.
function mp_prog_delta_ok(_it, _k) {
    return is_struct(_it) && is_real(_it[$ "q"]) && is_real(_it[$ "d"]) && floor(_it.q) == _it.q && floor(_it.d) == _it.d
        && _it.q > 0 && _it.q <= MP_NUM_SEQ_MAX && abs(_it.d) <= (_k == "g" ? MP_NUM_DELTA_MAX : MP_NUM_RENOWN_DELTA_MAX);
}

// The animals she sold with this event that stand here (MpWindows.gml: a window of ours that holds one closes first).
function mp_prog_sale_ids(_ev) {
    var _out = [], _its = is_array(_ev[$ "it"]) ? _ev.it : [];
    for (var _i = 0; _i < array_length(_its); _i++) {
        var _all = is_struct(_its[_i]) ? _its[_i][$ "an"] : undefined;
        if (!is_array(_all)) { continue; }
        for (var _j = 0; _j < array_length(_all); _j++) {
            var _s = _all[_j];
            if (is_array(_s) && array_length(_s) == 2 && mp_prog_animal_id_ok(_s[0]) && find_animal(_s[0], true) != undefined) { array_push(_out, _s[0]); }
        }
    }
    return _out;
}

// host: the animals she sold with this amount leave here too. One that is gone already (the host sold it, both at once or apart) is paid for: returns
// the gold of those, which does not count. Its balance then corrects her purse.
// shortcut: one the host never had is refused as well (she bought and sold it while her world copy was on its way); upgrade when a lab shows it.
function mp_prog_sales_in(_it) {
    var _no = 0, _all = is_array(_it[$ "an"]) ? _it.an : [];
    for (var _i = 0; _i < array_length(_all); _i++) {
        var _s = _all[_i];
        if (!is_array(_s) || array_length(_s) != 2 || !mp_prog_animal_id_ok(_s[0]) || !is_real(_s[1]) || !(_s[1] >= 0 && _s[1] <= MP_NUM_DELTA_MAX) || floor(_s[1]) != _s[1]) { continue; }
        if (find_animal(_s[0], true) == undefined) {
            _no += _s[1];
            mp_probe("sale_twice");
            show_debug_message("[MT] progress: she sold animal " + string(_s[0]) + " too, its " + string(_s[1]) + " gold do not count again");
            continue;
        }
        mp_prog_on_animal_gone({ idx: _s[0] });
        mp_progress_state().sold[$ string(_s[0])] = true;
    }
    return _no;
}

// A world copy built before the host knew of her sale has the animal again.
function mp_prog_sold_out() {
    var _ks = struct_get_names(mp_progress_state().sold);
    for (var _i = 0; _i < array_length(_ks); _i++) { mp_prog_on_animal_gone({ idx: real(_ks[_i]) }); }
}

// host: apply joiner deltas once (per session id + sequence number); what does not fit is dropped here, at the trust boundary
function mp_prog_on_num_delta(_ev) {
    if (!mp_is_host()) { return; }
    if (!is_string(_ev[$ "n"]) || !is_string(_ev[$ "sid"]) || !is_array(_ev[$ "it"])) { return; }
    if (string_length(_ev.sid) > 24 || array_length(_ev.it) > MP_NUM_ITEMS_MAX) { return; }
    if (_ev[$ "he"] != undefined && (!is_string(_ev.he) || _ev.he != mp_progress_state().sid)) { return; } // sent for the host's previous start: its purse has them already or lost them
    var _n = mp_progress_state().num[$ _ev.n];
    if (_n == undefined) { return; }
    if (_n.hlast[$ _ev.sid] == undefined && array_length(struct_get_names(_n.hlast)) >= MP_NUM_SESSIONS_MAX) { return; } // hlast goes out with every balance
    var _last = (_n.hlast[$ _ev.sid] == undefined) ? 0 : _n.hlast[$ _ev.sid];
    // What she owes stands in her figure ("gd", MpOwed.gml): her restart, his Solo play and his saved game keep it. Before her first figure by session.
    var _en = (_ev.n == "g") ? mt_fhn_entry(global[$ "mp_fhn_peer"] ?? "") : undefined, _short = 0;
    if (_en != undefined) { _en.gd = (_en[$ "gd"] ?? 0) + (_n.cut[$ _ev.sid] ?? 0); struct_remove(_n.cut, _ev.sid); }
    for (var _i = 0; _i < array_length(_ev.it); _i++) {
        var _it = _ev.it[_i];
        if (!mp_prog_delta_ok(_it, _ev.n)) { // refused, but acknowledged when its number is sound: she then shows the host's balance, not one with it in
            if (is_struct(_it) && is_real(_it[$ "q"]) && floor(_it.q) == _it.q && _it.q > _last && _it.q <= MP_NUM_SEQ_MAX) { _last = _it.q; }
            continue;
        }
        if (_it.q <= _last) { continue; }
        var _d = (_ev.n == "g") ? _it.d - mp_prog_sales_in(_it) : _it.d;
        var _owed = (_en != undefined) ? _en.gd : (_n.cut[$ _ev.sid] ?? 0), _pay = max(0, min(_d, _owed));
        var _cut = mp_prog_num_host_add(_ev.n, _d - _pay);
        if (_en != undefined) { _en.gd = _owed - _pay + _cut; } else { _n.cut[$ _ev.sid] = _owed - _pay + _cut; }
        _short += _cut;
        if (_ev.n == "r") { mt_fhn_renown_in(); } // MpFarmhandNet.gml
        _last = _it.q;
    }
    _n.hlast[$ _ev.sid] = _last;
    if (_short > 0) { mp_emit_event({ k: "p_nc", sid: _ev.sid, d: _short }); }
}

// Joiner: both bought before they heard of each other, the purse did not cover hers. She hears that the rest comes off her next earnings.
function mp_prog_on_num_short(_ev) {
    if (mp_is_host() || _ev[$ "sid"] != mp_progress_state().sid || !is_real(_ev[$ "d"]) || ANCHOR.get_menu(Menu.InfoToasts) == undefined) { return; }
    create_notification(ANCHOR.wrap_for_local(mt_tr("purse_short", [string(floor(_ev.d))])));
}

// The host's session id changes with every start of its game, and its acknowledgements (hlast) start empty. Deltas she still holds
// from before were counted into its saved purse or lost with it: sent again they would count twice, so they are dropped.
function mp_prog_num_epoch(_n, _ep) {
    if (!is_string(_ep)) { return; }
    if (is_string(_n[$ "hep"]) && _n.hep != _ep) {
        global.mp_ql_seen = undefined; // the same request can be turned in again on the same day (mp_ql_key)
        // His save tells which animals he has: a sale it does not know is undone with its gold. One her animal poll has not looked at yet (it stands while
        // a copy is awaited) leaves the poll's list too: without the mark it would take the animal from him, for no gold, when that copy never comes.
        var _st = mp_progress_state(), _ks = struct_get_names(_st.sold);
        for (var _i = 0; _i < array_length(_ks); _i++) { if (_st.animals != undefined) { struct_remove(_st.animals, _ks[_i]); } }
        _st.sold = {};
    }
    if (is_string(_n[$ "hep"]) && _n.hep != _ep && array_length(_n.pend) > 0) {
        show_debug_message("[MT] progress: the host started again, " + string(array_length(_n.pend)) + " unacknowledged deltas of hers are dropped");
        _n.pend = [];
    }
    _n.hep = _ep;
}

// joiner: host balance plus the deltas the host has not acknowledged yet
function mp_prog_on_num_balance(_ev) {
    if (mp_is_host()) { return; }
    var _st = mp_progress_state();
    var _n = _st.num[$ _ev.n];
    if (_n == undefined) { return; }
    mp_prog_num_tick(_ev.n); // what she earned since her last tick goes out first, or his number replaces it (the night's renown: no tick while no player object is there)
    mp_prog_num_epoch(_n, _ev[$ "ep"]);
    var _ack = (_ev.ak[$ _st.sid] == undefined) ? 0 : _ev.ak[$ _st.sid];
    mp_prog_pend_ack(_n, _ack);
    var _total = _ev.b + mp_prog_pend_sum(_n);
    if (_total != mp_prog_num_get(_ev.n)) { mp_prog_num_client_set(_ev.n, _total); }
    _n.last = mp_prog_num_get(_ev.n);
}

// ---------------------------------------------------------------- quests + turn-in boxes

function mp_prog_quest_state() {
    var _out = { active: {}, done: {} };
    var _ks = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _q = _ks[_i];
        if (!mp_prog_personal_quest(_q)) { _out.active[$ _q] = QUEST_LOG.active.get(_q).current_stage; }
    }
    var _ds = QUEST_LOG.completed.keys();
    for (var _j = 0; _j < array_length(_ds); _j++) {
        if (!mp_prog_personal_quest(_ds[_j])) { _out.done[$ _ds[_j]] = true; }
    }
    return _out;
}

// Both inboxes get the same quest letter (Inbox.gml:106); the second copy must not start or advance
// the shared quest again (InboxMenu.gml:155-166). Its attachment stays claimable.
function mp_prog_mark_quest_letters() {
    var _c = ARI.inbox.contents;
    for (var _i = 0; _i < _c.count(); _i++) {
        var _e = _c.get(_i);
        var _l = LETTERS.get(_e.name);
        if (_e.read || _l == undefined) { continue; }
        var _qs = _l.quest_to_start;
        if (_qs != undefined && (QUEST_LOG.active.contains_key(_qs) || QUEST_LOG.completed.contains(_qs))) { _e.read = true; }
        var _qp = _l.quest_to_progress; // only procuring_the_sealing_scroll: stage 0 waits for the letter
        if (_qp != undefined) {
            var _aq = QUEST_LOG.active.get(_qp);
            if (QUEST_LOG.completed.contains(_qp) || (_aq != undefined && _aq.current_stage > 0)) { _e.read = true; }
        }
    }
}

// A letter's purse (only the museum letter) pays into the one shared purse. Both inboxes get the letter (Inbox.gml:106) and each
// player takes her own attachment (InboxMenu.gml:50-66, 260-272), so the gold would come twice. The host's copy pays; while she
// is a joiner the letter lists only its other items. The full lists return when the role changes. Runs every frame, Solo too.
function mp_letter_purses_tick() {
    if (LETTERS == undefined) { return; }
    var _cut = global[$ "mp_letter_items"];
    var _join = (mt_role() == "join");
    if (_join && _cut == undefined) { global.mp_letter_items = mp_letter_purses_cut(); }
    if (!_join && _cut != undefined) { mp_letter_purses_back(_cut); global.mp_letter_items = undefined; }
}

function mp_letter_purses_back(_cut) {
    var _ns = struct_get_names(_cut);
    for (var _i = 0; _i < array_length(_ns); _i++) { LETTERS.get(_ns[_i]).items = _cut[$ _ns[_i]]; }
}

// Replaces each letter's item list that holds a purse by one without it; returns the original lists by letter name.
function mp_letter_purses_cut() {
    var _cut = {};
    var _ks = LETTERS.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _l = LETTERS.get(_ks[_i]);
        var _kept = List();
        for (var _j = 0; _j < _l.items.count(); _j++) {
            var _e = _l.items.get(_j);
            if (!(is_struct(_e[$ "item"]) && _e.item.item_id == ItemId.Purse)) { _kept.push(_e); }
        }
        if (_kept.count() != _l.items.count()) { _cut[$ _ks[_i]] = _l.items; _l.items = _kept; }
    }
    return _cut;
}

// The farm's bin sells in the host's night and only his game counts what was shipped (EodMenu.gml items_sold), so the letters with a recipe for a
// shipped crop come only to him. Their only requirement is the crop: his copy names them, she gets those she has not had. Her own count stays as it
// is, it feeds the shipping quests both work on (mp_prog_qc_poll).
function mp_prog_ship_letter(_name) {
    var _l = is_string(_name) ? LETTERS.get(_name) : undefined;
    return _l != undefined && _l.requirements[Requirement.ShippedItem] != undefined;
}

function mp_prog_ship_letters() {
    var _out = [], _c = ARI.inbox.contents;
    for (var _i = 0; _i < _c.count(); _i++) { if (mp_prog_ship_letter(_c.get(_i).name)) { array_push(_out, _c.get(_i).name); } }
    return _out;
}

function mp_prog_ship_letters_take(_names) {
    if (!is_array(_names)) { return; } // a host build without it
    for (var _i = 0; _i < array_length(_names); _i++) {
        if (mp_prog_ship_letter(_names[_i]) && !ARI.inbox.contains(_names[_i])) { ARI.inbox.push_mail(_names[_i]); }
    }
}

function mp_prog_quest_poll() {
    mp_prog_mark_quest_letters();
    mp_hook_sweep_quests(); // quests that came from a save have their own unwrapped progress()
    mp_prog_qc_poll();
    var _st = mp_progress_state();
    var _cur = mp_prog_quest_state();
    var _prev = _st.quests;
    _st.quests = _cur;
    if (_prev == undefined) { return; }
    var _names = struct_get_names(_cur.active);
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _q = _names[_i];
        var _old = _prev.active[$ _q];
        if (_old == undefined) {
            mp_emit_event({ k: "p_qs", q: _q, st: _cur.active[$ _q] });
        } else if (_cur.active[$ _q] > _old) {
            mp_emit_event({ k: "p_qg", q: _q, st: _cur.active[$ _q] });
        }
    }
    var _dn = struct_get_names(_cur.done);
    for (var _j = 0; _j < array_length(_dn); _j++) {
        if (_prev.done[$ _dn[_j]] == undefined) { mp_emit_event({ k: "p_qd", q: _dn[_j] }); }
    }
}

// chest points of one quest stage that are turn-in boxes: [{loc, cx, cy}]
function mp_prog_stage_boxes(_aq, _stage) {
    var _out = [];
    if (_stage >= _aq.quest.tasks.count()) { return _out; }
    var _req = _aq.quest.tasks.get(_stage).requirements[Requirement.SuppliedItems];
    if (_req == undefined) { return _out; }
    for (var _j = 0; _j < array_length(_req); _j++) {
        if (_req[_j].type != SupplyType.Chest) { continue; }
        var _p = trellis_point_location_position(_req[_j].point);
        array_push(_out, { loc: _p.location_id, cx: _p.pos.x div 8, cy: _p.pos.y div 8 });
    }
    return _out;
}

function mp_prog_box_node(_b) {
    var _g = GRIDS[_b.loc];
    if (_g == undefined) { return undefined; }
    var _ni = _g.try_node_index_for_cell(_b.cx, _b.cy);
    if (_ni == undefined || _g.node_object_id[_ni] != ObjectId.TurnInBox) { return undefined; }
    return { grid: _g, ni: _ni, node: _g.node_parent[_ni] };
}

function mp_prog_erase_stage_boxes(_aq, _from, _to) {
    for (var _s = _from; _s < _to; _s++) {
        var _bs = mp_prog_stage_boxes(_aq, _s);
        for (var _b = 0; _b < array_length(_bs); _b++) {
            var _r = mp_prog_box_node(_bs[_b]);
            if (_r == undefined) { continue; }
            // what she put in since the last poll goes to the host first (it gives it back: the stage is over there)
            if (mp_tibd_with_host() && _r.node[$ "inventory"] != undefined) {
                var _qn = string(_aq.quest_name), _tk = _qn + ":" + string(_b);
                mp_prog_tib_flush(mp_progress_state(), _tk, _qn, _b, _s, _r.node.inventory);
            }
            // the stage's turn-in consumed these on the other side; erasing a full box drops them (GridUtils.gml:287)
            if (_r.node[$ "inventory"] != undefined) { _r.node.inventory.drain(); }
            mp_erase_object_node(_r.grid, _r.ni);
        }
    }
}

// An accepted request leaves the board (Mist.gml:487-490), or accepting it here would restart it.
function mp_prog_board_drop(_q) {
    var _rb = (REQUEST_BOARD != undefined) ? REQUEST_BOARD.find_lazy(_q) : undefined;
    if (_rb != undefined) { REQUEST_BOARD.remove(_rb); }
    mp_prog_board_menu_refresh(_q);
}

// A board menu open on this side lists the request just dropped, and its Accept callback removes it from the board
// unchecked (QuestLogMenu.gml:385: List.remove(-1) aborts) and restarts the quest: rebuild the list like the game's own accept does.
function mp_prog_board_menu_refresh(_q) {
    var _m = ANCHOR.get_menu(Menu.QuestLog);
    if (_m == undefined || _m.context == QuestLogContext.Journal || _m.left_scroller == undefined) { return; }
    if (_m.active_quest == _q) { _m.reset_right_page(); _m.right_scroller = undefined; _m.active_quest = undefined; }
    _m.setup_left_page(_m.left_scroller.get_current_y());
}

function mp_prog_on_quest_start(_ev) {
    if (mp_prog_personal_quest(_ev.q)) { return; } // a 4.7 peer still sends them
    if (QUEST_LOG.completed.contains(_ev.q) || QUEST_LOG.active.contains_key(_ev.q)) { return; }
    QUEST_LOG.start(_ev.q, 0);
    // The board's accept button sets the crown cooldown (QuestLogMenu.gml:388): both players wait, the host's board rolls the requests.
    var _qd = QUESTS.get(_ev.q);
    if (_qd != undefined && _qd.category == QuestCategory.Crown) { ARI.crown_cooldown = 7; }
    mp_prog_board_drop(_ev.q);
    var _st = mp_progress_state();
    if (_st.quests != undefined) { _st.quests.active[$ _ev.q] = 0; }
    if (_ev.st > 0) { mp_prog_on_quest_stage({ q: _ev.q, st: _ev.st }); }
    return true;
}

// advance without rewards: the player who turned in already got them
function mp_prog_on_quest_stage(_ev) {
    if (mp_prog_personal_quest(_ev.q)) { return; }
    mp_prog_qown_settle(_ev.q, _ev.st - 1);
    var _aq = QUEST_LOG.active.get(_ev.q);
    if (_aq == undefined) {
        if (QUEST_LOG.completed.contains(_ev.q)) { return; }
        mp_prog_on_quest_start({ q: _ev.q, st: 0 });
        _aq = QUEST_LOG.active.get(_ev.q);
        if (_aq == undefined) { return; }
    }
    // st comes from the network: a whole number inside the quest's stages, or nothing happens
    if (!is_numeric(_ev.st) || _ev.st != floor(_ev.st) || _ev.st < 1 || _ev.st > _aq.quest.tasks.count()) { return; }
    if (_aq.current_stage >= _ev.st) { return; }
    mp_prog_erase_stage_boxes(_aq, _aq.current_stage, _ev.st);
    // a new object, never a changed one: an open turn-in popup still holds the old one and mp_hook_quest_progress rejects it
    var _old = _aq;
    _aq = new ActiveQuest(_old.quest, _old.quest_name, _ev.st);
    _aq.blackboard = _old.blackboard; // counters carry over
    QUEST_LOG.active.insert(_ev.q, _aq);
    mp_hook_wrap_aq(_aq);
    if (_ev.st < _aq.quest.tasks.count()) { _aq.initialize_requirements_on_task(_ev.st); }
    var _st = mp_progress_state();
    if (_st.quests != undefined) { _st.quests.active[$ _ev.q] = _ev.st; }
    return true;
}

// complete without rewards and without a renown entry (renown is synced as a number)
function mp_prog_on_quest_done(_ev) {
    var _q = _ev.q;
    if (mp_prog_personal_quest(_q)) { return; }
    var _qd = QUESTS.get(_q);
    if (_qd != undefined) { mp_prog_qown_settle(_q, _qd.tasks.count() - 1); }
    if (QUEST_LOG.completed.contains(_q)) { return; }
    var _aq = QUEST_LOG.active.get(_q);
    if (_aq != undefined) {
        mp_prog_erase_stage_boxes(_aq, _aq.current_stage, _aq.quest.tasks.count());
        QUEST_LOG.active.remove(_q);
    }
    T2R.write("quest_" + string(_q) + "_in_progress", false);
    T2R.write("quest_" + string(_q) + "_complete", true);
    mp_hook_fact_forget("quest_" + string(_q) + "_in_progress");
    mp_hook_fact_forget("quest_" + string(_q) + "_complete");
    QUEST_LOG.completed.insert(_q);
    QUEST_LOG.completion_timestamps.insert(_q, CALENDAR.time);
    REQUEST_BOARD_READ_ENTRIES.remove(_q);
    refresh_achievements([Requirement.CompletedQuest, Requirement.CompletedQuestsInCategory]);
    var _st = mp_progress_state();
    if (_st.quests != undefined) {
        struct_remove(_st.quests.active, _q);
        _st.quests.done[$ _q] = true;
    }
    return true;
}

// ---------------------------------------------------------------- quests together: toasts, shared counters, one turn-in

// The partner took on, moved on or finished a shared quest. Only from her live events: the world copy and the join
// Apply the quest book without a word. Personal quests do not produce a partner toast.
function mp_prog_quest_toast(_key, _q) {
    var _qd = QUESTS.get(_q);
    if (_qd == undefined || mp_prog_personal_quest(_q) || ANCHOR.get_menu(Menu.InfoToasts) == undefined) { return; }
    // "finished" right after "You get the rewards too!" (p_ql) would say the same thing twice
    if (_key == "quest_partner_done" && get_timer() - (global[$ "mp_ql_toast_t"] ?? -MP_QOWN_US) < 5000000) { return; }
    create_notification(ANCHOR.wrap_for_local(mt_tr(_key, [mt_partner_name_start(), local_get(_qd.name)])));
}

// Counted requirements (sell N, defeat N) belong to both players. The game counts per player: a stage stores
// "<key>_needed" = that player's counter + N (QuestLog.gml:254-277) and is done at counter >= needed (:283-318).
// Shared: what is left is one number, the host's. The joiner sends what she added (d), the host takes it off his
// needed and sends what is left; she sets needed = her counter + left. The quest book then shows the shared count by
// itself (QuestLogMenu.gml:555-584). Sold goods are counted by the host alone (he sells the shared bin), so for
// those she only receives. A d sent just before a world copy can count late, never twice: left only goes down.
#macro MP_QC_MAX_D 999

// The counted requirements of the running stage: [{ key (blackboard), kind, id, cur (this player's counter), n }].
function mp_prog_qc_rows(_aq) {
    var _out = [];
    if (_aq.current_stage >= _aq.quest.tasks.count()) { return _out; }
    var _rq = _aq.quest.tasks.get(_aq.current_stage).requirements;
    var _r = _rq[Requirement.ShippedTag];
    for (var _j = 0; _r != undefined && _j < array_length(_r); _j++) {
        array_push(_out, { key: format("{}_needed", _r[_j][0]), kind: "tag", id: _r[_j][0], cur: ARI.times_item_tag_sold(_r[_j][0]), n: _r[_j][1] });
    }
    _r = _rq[Requirement.ShippedItem];
    for (var _j = 0; _r != undefined && _j < array_length(_r); _j++) {
        array_push(_out, { key: format("{ItemId}_needed", _r[_j][0]), kind: "item", id: _r[_j][0], cur: ARI.items_sold[_r[_j][0]], n: _r[_j][1] });
    }
    _r = _rq[Requirement.DefeatedMonster];
    for (var _j = 0; _r != undefined && _j < array_length(_r); _j++) {
        array_push(_out, { key: format("{MonsterId}_needed", _r[_j][0]), kind: "mon", id: _r[_j][0], cur: ARI.monsters_killed[_r[_j][0]], n: _r[_j][1] });
    }
    return _out;
}

// Part of the quest poll. Host: what is left, when it changed. Joiner: what her own counter gained.
function mp_prog_qc_poll() {
    var _st = mp_progress_state();
    var _host = mp_is_host();
    var _live = {};
    var _ks = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (mp_prog_personal_quest(_ks[_i])) { continue; }
        var _aq = QUEST_LOG.active.get(_ks[_i]);
        var _rows = mp_prog_qc_rows(_aq);
        for (var _j = 0; _j < array_length(_rows); _j++) {
            var _row = _rows[_j];
            var _need = _aq.blackboard.get(_row.key);
            if (_need == undefined) { continue; }
            var _id = string(_ks[_i]) + ":" + string(_aq.current_stage) + ":" + _row.key;
            var _b = _st.qc[$ _id];
            if (_host) {
                var _left = max(0, _need - _row.cur);
                _live[$ _id] = { left: _left };
                if (_b == undefined || _b.left != _left) { mp_emit_event({ k: "p_qc", q: _ks[_i], st: _aq.current_stage, key: _row.key, left: _left }); }
            } else {
                _live[$ _id] = { cur: _row.cur };
                if (_b != undefined && _row.cur > _b.cur) { mp_emit_event({ k: "p_qc", q: _ks[_i], st: _aq.current_stage, key: _row.key, d: _row.cur - _b.cur }); }
            }
        }
    }
    _st.qc = _live; // stages that ended drop out
}

// Joiner: needed = her counter + what is left for both (never more than the stage asks for).
function mp_prog_qc_set_left(_aq, _row, _left) {
    if (!is_real(_left) || !(_left >= 0)) { return; } // not NaN
    _aq.blackboard.insert(_row.key, _row.cur + min(floor(_left), _row.n));
}

// Trust boundary: only a counted requirement of the stage that runs here, bounded numbers.
function mp_prog_on_quest_count(_ev) {
    var _aq = is_string(_ev[$ "q"]) ? QUEST_LOG.active.get(_ev.q) : undefined;
    if (_aq == undefined || _ev[$ "st"] != _aq.current_stage || mp_prog_personal_quest(_ev.q)) { return; }
    var _rows = mp_prog_qc_rows(_aq);
    for (var _j = 0; _j < array_length(_rows); _j++) {
        var _row = _rows[_j];
        if (_row.key != _ev[$ "key"]) { continue; }
        if (!mp_is_host()) { mp_prog_qc_set_left(_aq, _row, _ev[$ "left"]); return; }
        var _d = _ev[$ "d"];
        var _need = _aq.blackboard.get(_row.key);
        if (!is_real(_d) || !(_d >= 1) || _need == undefined) { return; } // not NaN
        _aq.blackboard.insert(_row.key, max(_row.cur, _need - min(floor(_d), MP_QC_MAX_D))); // left never below 0
        mp_hook_dirty("quests", MP_HOOK_PASSES, false); // the next poll sends what is left now; the partner's step wrote no grid here
        return;
    }
}

// Host snapshot: quest -> { key: left }. Her world copy starts her quest book afresh (needed = her counter + N).
function mp_prog_qc_left_all() {
    var _out = {};
    var _ks = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _aq = QUEST_LOG.active.get(_ks[_i]);
        var _rows = mp_prog_personal_quest(_ks[_i]) ? [] : mp_prog_qc_rows(_aq);
        if (array_length(_rows) == 0) { continue; }
        var _o = {};
        for (var _j = 0; _j < array_length(_rows); _j++) {
            var _need = _aq.blackboard.get(_rows[_j].key);
            if (_need != undefined) { _o[$ _rows[_j].key] = max(0, _need - _rows[_j].cur); }
        }
        _out[$ _ks[_i]] = _o;
    }
    return _out;
}

function mp_prog_qc_apply_left(_ql) {
    if (!is_struct(_ql)) { return; } // a host build without it: her count starts afresh, as before
    var _qs = struct_get_names(_ql);
    for (var _i = 0; _i < array_length(_qs); _i++) {
        var _aq = QUEST_LOG.active.get(_qs[_i]);
        if (_aq == undefined || !is_struct(_ql[$ _qs[_i]]) || mp_prog_personal_quest(_qs[_i])) { continue; }
        var _rows = mp_prog_qc_rows(_aq);
        for (var _j = 0; _j < array_length(_rows); _j++) { mp_prog_qc_set_left(_aq, _rows[_j], _ql[$ _qs[_i]][$ _rows[_j].key]); }
    }
}

// One turn-in. Both players can turn in the same stage before they hear of each other: both pay, both are paid, the
// shared purse gets the gold twice. The host's turn-in is the one that counts. The joiner notes her own turn-in
// before the game runs it (mp_hook_quest_progress); when the host's event for the same stage arrives, or his copy names
// it (mp_owed_copy), she takes hers back: her items and gold return, the gold the stage paid her goes back, her renown
// goes. Reward items stay, each player has them once (p_ql drops the second copy by its key). However long they were
// apart, as long as her bag is of the host's running game; without a figure to tell that, within MP_QOWN_US.
#macro MP_QOWN_US 60000000

function mp_prog_reward_gold(_list) {
    var _g = 0;
    for (var _i = 0; _i < _list.count(); _i++) {
        if (_list.get(_i).type == QuestRewardType.Gold) { _g += _list.get(_i).amount; }
    }
    return _g;
}

// gold > 0: she gets it back (what she paid minus what she was paid).
function mp_prog_qown_note(_aq) {
    if (mt_role() != "join" || _aq.current_stage >= _aq.quest.tasks.count()) { return; }
    var _task = _aq.quest.tasks.get(_aq.current_stage);
    var _last = _aq.current_stage + 1 >= _aq.quest.tasks.count();
    var _rec = { q: _aq.quest_name, st: _aq.current_stage, t: get_timer(), ep: global[$ "mp_fh_ep_applied"], items: [], last: _last,
        gold: (_task.requirements[Requirement.HasGold] ?? 0) - mp_prog_reward_gold(_task.reward_list)
            - (_last ? mp_prog_reward_gold(_aq.quest.reward_list) : 0) };
    var _hi = _task.requirements[Requirement.HasItem];
    for (var _j = 0; _hi != undefined && _j < array_length(_hi); _j++) { array_push(_rec.items, [_hi[_j][0], _hi[_j][1]]); }
    mp_progress_state().qown[$ mp_ql_key(_aq.quest_name, _last ? "d" : _aq.current_stage)] = _rec;
}

// The host turned in stage _stage of _q (his p_qg or p_qd arrived).
function mp_prog_qown_settle(_q, _stage) {
    var _st = mp_progress_state(), _qd = is_string(_q) ? QUESTS.get(_q) : undefined;
    if (_qd == undefined || mp_is_host()) { return; }
    var _key = mp_ql_key(_q, _stage >= _qd.tasks.count() - 1 ? "d" : _stage), _rec = _st.qown[$ _key];
    if (_rec == undefined) { return; }
    struct_remove(_st.qown, _key);
    var _same = _rec.ep != undefined && _rec.ep == global[$ "mp_fh_ep_applied"] && !mt_fhn_stale(_rec.ep, mt_fhn_host_ep()); // he did not load a save since
    if (!_same && get_timer() - _rec.t > MP_QOWN_US) { return; }
    mp_prog_qown_back(_rec);
}

// _copy: inside a world copy, a full bag's rest goes onto the new ground (mp_chest_give).
function mp_prog_qown_back(_rec, _copy = false) {
    var _q = _rec.q;
    for (var _i = 0; _i < array_length(_rec.items); _i++) {
        if (_copy) { mp_chest_give(_rec.items[_i][0], _rec.items[_i][1], true); } else { ARI.give_item(_rec.items[_i][0], _rec.items[_i][1]); }
    }
    if (_rec.gold != 0) { ARI.modify_gold(_rec.gold); }
    if (_rec.last) { // the quest's renown is counted from the host's entry
        var _pe = ARI.pending_renown_entries, _open = false;
        for (var _j = _pe.count() - 1; _j >= 0; _j--) {
            if (_pe.get(_j).type == RenownEntryType.Quest && _pe.get(_j).quest_key == _q) { _pe.remove(_j); _open = true; break; }
        }
        if (!_open) { // a night apart has paid it out already (Ari.gml on_new_day)
            var _rl = QUESTS.get(_q).reward_list;
            for (var _r = 0; _r < _rl.count(); _r++) { if (_rl.get(_r).type == QuestRewardType.Renown) { ARI.modify_renown(-_rl.get(_r).value); } }
        }
    }
    mp_probe("qown_settle");
    show_debug_message("[MT] quest " + _q + " stage " + string(_rec.st) + " turned in by both: the host's counts, hers is taken back");
    // the notice promises items and gold back: a stage without either (a scene or a letter both ran) has nothing to say
    if ((array_length(_rec.items) > 0 || _rec.gold != 0) && ANCHOR.get_menu(Menu.InfoToasts) != undefined) {
        create_notification(ANCHOR.wrap_for_local(mt_tr("quest_both", [mt_partner_name_start()])));
    }
}

// Turn-in boxes: the host's box is the truth. A joiner whose host says "tibd" sends only what she added or took since the last state
// they shared (p_tibd), the host applies it and sends the whole box back (p_tib); anything else (an older build on either side)
// still sends the whole box (last writer wins, the old way).
#macro MP_TIB_MAX_ENTRIES 48    // item kinds per delta
#macro MP_TIB_MAX_AMOUNT  9999  // per entry

function mp_tibd_mine() { return global[$ "mp_lab_notibd"] != true; }

// Both sides know p_tibd: our own build says so, and the host's state carries "tibd" (a build from before sends none).
function mp_tibd_with_host() {
    var _p = global.mp_partner;
    return mp_tibd_mine() && !mp_is_host() && _p != undefined && (_p[$ "tibd"] ?? 0) >= 1;
}

// item sig -> { it (serialized item), n } for the slots of a serialized inventory
function mp_prog_tib_counts(_arr) {
    var _m = {};
    for (var _i = 0; _i < array_length(_arr); _i++) {
        var _s = _arr[_i];
        if (_s.item == undefined || _s.count <= 0) { continue; }
        var _k = json_stringify(_s.item);
        var _e = _m[$ _k];
        if (_e == undefined) { _m[$ _k] = { it: _s.item, n: _s.count }; } else { _e.n += _s.count; }
    }
    return _m;
}

function mp_prog_tib_delta(_old, _new) {
    var _o = mp_prog_tib_counts(_old), _n = mp_prog_tib_counts(_new), _out = [];
    var _ks = struct_get_names(_n);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _d = _n[$ _ks[_i]].n - (_o[$ _ks[_i]] != undefined ? _o[$ _ks[_i]].n : 0);
        if (_d != 0) { array_push(_out, { it: _n[$ _ks[_i]].it, n: _d }); }
    }
    _ks = struct_get_names(_o);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_n[$ _ks[_i]] == undefined) { array_push(_out, { it: _o[$ _ks[_i]].it, n: -_o[$ _ks[_i]].n }); }
    }
    return _out;
}

// Joiner: send what changed since the base as one delta and make the box the new base.
function mp_prog_tib_flush(_st, _key, _q, _j, _stage, _inv) {
    var _cur = _inv.serialize();
    var _base = _st.tibb[$ _key];
    _st.tibb[$ _key] = { st: _stage, a: _cur };
    if (_base == undefined || _base.st != _stage) { return; }
    var _d = mp_prog_tib_delta(_base.a, _cur);
    if (array_length(_d) > 0) { mp_emit_event({ k: "p_tibd", q: _q, j: _j, st: _stage, d: _d }); mp_probe("tibd_sent"); }
}

function mp_prog_tib_poll() {
    var _st = mp_progress_state();
    var _ks = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _aq = QUEST_LOG.active.get(_ks[_i]);
        var _bs = mp_prog_stage_boxes(_aq, _aq.current_stage);
        for (var _b = 0; _b < array_length(_bs); _b++) {
            var _r = mp_prog_box_node(_bs[_b]);
            if (_r == undefined || _r.node[$ "inventory"] == undefined) { continue; }
            var _key = string(_ks[_i]) + ":" + string(_b);
            var _sig = mp_inventory_sig(_r.node.inventory);
            if (_st.tib[$ _key] == undefined) {
                _st.tib[$ _key] = _sig;
                _st.tibb[$ _key] = { st: _aq.current_stage, a: _r.node.inventory.serialize() };
            } else if (_st.tib[$ _key] != _sig) {
                _st.tib[$ _key] = _sig;
                if (mp_tibd_with_host()) {
                    mp_prog_tib_flush(_st, _key, _ks[_i], _b, _aq.current_stage, _r.node.inventory);
                } else {
                    _st.tibb[$ _key] = { st: _aq.current_stage, a: _r.node.inventory.serialize() };
                    mp_emit_event({ k: "p_tib", q: _ks[_i], j: _b, inv: _r.node.inventory.serialize() });
                }
            }
        }
    }
}

// ---------------------------------------------------------------- quest loot for both (p_ql)
// The player who turns in a quest gets the rewards from the game (grant_quest_rewards, QuestLog.gml:333); the other one gets the
// same items from this event. Her own appliers (p_qg, p_qd) grant nothing, so nothing is granted twice. Gold and renown are
// shared numbers (p_nd, p_nb), a follow-up quest starts through p_qs, a LookupKey prize (festival animals) stays with the turner.
// A full inventory: ARI.give_item drops what does not fit at the player's feet, on either side. What the joiner does not hear waits in her figure (MpOwed.gml).
#macro MP_QL_MAX_ITEMS  24    // entries per event (a quest has a handful)
#macro MP_QL_MAX_AMOUNT 99    // stack size per entry (the game's largest quest amount is 10)
#macro MP_QL_MAX_TOTAL  200   // items per event, all entries together

// Festival quests are completed by every machine in its own end-of-day (Festivals.gml:307), so each side already has them.
function mp_ql_is_festival(_q) {
    for (var _i = 0; _i < FestivalId.LEN; _i++) {
        if (FESTIVALS[_i].prototype.associated_quest == _q) { return true; }
    }
    return false;
}

// jos_cooking_class is shared since 22.12.2026: its recipe scroll reaches both through p_ql and shared unlocks (MpUnlocks.gml)
#macro MP_LEARNING_QUESTS ["crafting_tutorial"]

function mp_prog_personal_quest(_q) {
    return is_string(_q) && (array_contains(MP_LEARNING_QUESTS, _q) || mp_ql_is_festival(_q));
}

// What grant_quest_rewards would hand out as items: appends { it: serialized LiveItem, n: amount } to _out.
function mp_ql_collect(_list, _out) {
    for (var _i = 0; _i < _list.count(); _i++) {
        var _r = _list.get(_i);
        var _it = undefined;
        var _n = 1;
        switch (_r.type) {
            case QuestRewardType.Item:           _it = is_struct(_r.item) ? _r.item : new LiveItem(_r.item); _n = _r.amount; break;
            case QuestRewardType.RecipeScroll:   _it = new LiveItem(ItemId.RecipeScroll, _r.item); break;
            case QuestRewardType.CraftingScroll: _it = new LiveItem(ItemId.CraftingScroll, _r.item); break;
            case QuestRewardType.AnimalCosmetic:
                _it = new LiveItem(ItemId.AnimalCosmetic);
                _it.animal_cosmetic = { animal: _r.animal, cosmetic: _r.cosmetic };
                break;
            case QuestRewardType.PlayerCosmetic:
                _it = new LiveItem(ItemId.Cosmetic);
                _it.cosmetic = _r.cosmetic;
                break;
            case QuestRewardType.Tiers:
                var _a = ARI.ensure_quest_artifact(_r.artifact_key);
                var _tier = (_a == undefined) ? 0 : _a.last_tier;
                for (var _j = 0; _j <= _tier; _j++) {
                    if (_tier == _j || _r.cumulative) { mp_ql_collect(_r.tiers[_j].rewards, _out); }
                }
                break;
        }
        if (_it != undefined) { array_push(_out, { it: _it.serialize(), n: _n }); }
    }
}

// A full bag drops the rest of a reward at the player's feet (ARI.give_item). Those stacks are that player's: the item list is
// tagged private (mp_private), the item sync (MpItems.gml, MpWorld.gml) leaves them out, so the partner standing next to them
// cannot pick them up. The tag sits on the list, so it survives the game storing the stack as a lost item when the room ends;
// the joiner's world copy puts such stacks back (mp_world_keep_private). _ids (item id strings) limits it to reward items.
function mp_ql_snap() {
    var _s = { lost: [] };
    with obj_item { _s[$ string(id)] = true; }
    if (GRIDS != undefined) { for (var _i = 0; _i < LocationId.LEN; _i++) { array_push(_s.lost, GRIDS[_i] == undefined ? 0 : GRIDS[_i].lost_items.count()); } }
    return _s;
}
function mp_ql_mark(_s, _ids = undefined) {
    with obj_item {
        if (_s[$ string(id)] == undefined && (_ids == undefined || _ids[$ item_id_to_string(self.item_id)] != undefined)) {
            self.mp_private = true;
            self.items.mp_private = true;
        }
    }
    for (var _i = 0; _i < array_length(_s.lost); _i++) { // the fallback when she has no body (asleep, loading): the home's ground list
        var _g = GRIDS[_i];
        if (_g == undefined) { continue; }
        for (var _j = _s.lost[_i]; _j < _g.lost_items.count(); _j++) { _g.lost_items.get(_j).items.mp_private = true; }
    }
}

// key = quest and stage (or "d" for the final rewards): the same turn-in seen on both sides is granted once. No day in it: no quest is offered again
// once it is done (RequestBoard.gml), and two who turn it in apart may do so on two days. A load forgets what was had (mt_fh_reset, mp_owed_copy).
function mp_ql_key(_q, _stage) { return string(_q) + ":" + string(_stage); }

// Did this player have the reward of that turn-in since the game was loaded, or in the bag of her figure (mp_owed_own)? _mark: now yes.
function mp_ql_had(_key, _mark = false) {
    if (global[$ "mp_ql_seen"] == undefined) { global.mp_ql_seen = {}; }
    if (_mark) { global.mp_ql_seen[$ _key] = true; }
    return global.mp_ql_seen[$ _key] != undefined || array_contains(mp_owed_own(), _key);
}

// Trust boundary: the items of a turn-in from OUR quest data, as the sender's hooks collect them (MpHooks.gml): a stage's own rewards, for ":d" the last
// stage's and the final ones. undefined: no quest or stage of this game, or a personal quest.
// shortcut: Tiers takes our own tier. The game has Tiers only in festival quests, which are never sent; an extension's quest would need the sender's.
function mp_ql_of_key(_key) {
    if (string_copy(_key, 1, 7) == "renown:") { return mp_ql_renown(string_delete(_key, 1, 7)); }
    var _q = string_copy(_key, 1, string_pos(":", _key) - 1), _qd = (_q == "") ? undefined : QUESTS.get(_q);
    if (_qd == undefined || mp_prog_personal_quest(_q)) { return undefined; }
    var _out = [], _last = _qd.tasks.count() - 1;
    for (var _i = 0; _i <= _last; _i++) {
        if (_key != mp_ql_key(_q, _i == _last ? "d" : _i)) { continue; }
        mp_ql_collect(_qd.tasks.get(_i).reward_list, _out);
        if (_i == _last) { mp_ql_collect(_qd.reward_list, _out); }
        return array_concat(_out, mp_ql_talk(_key));
    }
    return undefined;
}

// Items the hand-in talk itself gives (T2r.gml process_t2_action): it runs only at the one who turns in, so they go along for the other.
// shortcut: the game's only such talk (both builds, t2/Cutscenes); a game update that adds one needs a line here.
function mp_ql_talk(_key) {
    if (_key != "replenishing_mistrias_food_reserves_1:d") { return []; }
    var _it = new LiveItem(string_to_item_id("seed_turnip"));
    return [{ it: _it.serialize(), n: 10 }];
}

// The reward of a town rank level comes once for the farm, into the host's chest (MpWorldRolls.gml mt_wr_set_renown). What is bound to a player (the
// stamina potion, a cosmetic) he cannot hand over, so the other gets one too, as a quest reward with the key "renown:<level>". _level: text, at her from
// the network. The host takes no such claim (undefined): only his own game raises the farm's rank.
function mp_ql_renown(_level) {
    if (mt_role() == "host" || _level == "" || string_digits(_level) != _level || real(_level) >= RENOWN.rewards.count()) { return undefined; }
    return mp_ql_renown_bound(real(_level));
}

// Not what pays gold, though it is bound too: the purse (user decision 27.12.2026) and the golden box of levels 96 and 98 (coins, AriFsm.gml:2520-2560).
// The gold goes into the one purse of the farm, so a second one would pay the farm twice.
function mp_ql_renown_bound(_level) {
    var _out = [], _list = consume_reward(RENOWN.rewards.get(_level));
    for (var _i = 0; _i < _list.count(); _i++) {
        var _it = _list.get(_i);
        if (_it.prototype.soulbind != undefined && !matches(_it.item_id, ItemId.Purse, ItemId.TreasureBoxGold)) { array_push(_out, { it: _it.serialize(), n: 1 }); }
    }
    return _out;
}

function mp_ql_send(_key, _its) {
    _its = array_concat(_its, mp_ql_talk(_key));
    var _n = mt_owed_add(_key, _its); // MpOwed.gml, the host's only, also in Solo
    if (mt_role() == "off" || (array_length(_its) == 0 && _n == undefined)) { return; }
    mp_ql_had(_key, true);
    mp_owed_own_note(_key);
    var _ev = { k: "p_ql", key: _key, from: string(ARI.name), its: _its };
    if (_n != undefined) { _ev.n = _n; }
    mp_emit_event(_ev);
    mp_probe("ql_sent");
}

// Only what a quest can give: a modified partner must not put strings or huge gold into a bag item.
function mp_ql_item_sane(_li) {
    var _g = _li[$ "gold_to_gain"], _c = _li[$ "cosmetic"], _p = _li[$ "pet_cosmetic_set_name"], _a = _li[$ "auto_use"];
    if (_g != undefined && !(is_real(_g) && _g >= 0 && _g <= 1000)) { return false; }
    if (_c != undefined && !is_string(_c) && !is_real(_c)) { return false; }
    var _ac = _li[$ "animal_cosmetic"];
    if (_ac != undefined && !(is_struct(_ac) && _ac[$ "animal"] != undefined && _ac[$ "cosmetic"] != undefined)) { return false; }
    if (_p != undefined && !is_string(_p)) { return false; }
    if (_a != undefined && typeof(_a) != "bool") { return false; }
    if ((_li.item_id == ItemId.RecipeScroll || _li.item_id == ItemId.CraftingScroll) && _li[$ "inner_item"] == ItemId.UnknownItem) { return false; }
    return true;
}

// The partner turned in: the same items for us. A number on it (_ev.n) is the host's owed entry: only the one after her note counts, a gap or a full bag
// in a barn waits for the copy that brings the list (mp_owed_copy).
function mp_prog_on_quest_loot(_ev) {
    var _its = _ev[$ "its"];
    var _key = _ev[$ "key"];
    var _own = is_string(_key) ? mp_ql_of_key(_key) : undefined;
    if (!is_array(_its) || _own == undefined) { return; }
    if (array_length(_its) == 0 && mt_role() != "join") { return; } // only the host sends one without items; filed here, it would stand in for his own turn-in
    _its = (array_length(_its) == 0) ? [] : _own; // what the event lists is never read, only that it lists something: the host's number reply does not
    var _n = (mt_role() == "join" && mt_fhn_join() != undefined) ? _ev[$ "n"] : undefined, _had = mp_ql_had(_key); // we turned the same in ourselves, or the event came twice
    if (_n != undefined && (_n != mp_owed_note() + 1 || (!_had && mp_owed_must_wait(_its)))) { mp_probe("ql_wait"); return; }
    if (_had) { mp_probe("ql_dup"); }
    else {
        mp_ql_had(_key, true);
        if (mp_ql_give(_its) > 0) { mp_ql_notice(string(_ev[$ "from"] ?? ""), _key); }
        var _an = mt_owed_add(_key, _its, true); // the host: hers gets its number, she hears it
        if (_an != undefined) { mp_emit_event({ k: "p_ql", key: _key, from: string(ARI.name), its: [], n: _an }); }
    }
    if (_n != undefined) { mp_owed_note_set(_n, _key); }
}

// The items of a turn-in, rebuilt (trust boundary: known item ids, known fields only, sane amounts, bounded list).
function mp_ql_clean(_its) {
    var _out = [], _total = 0;
    if (array_length(_its) > MP_QL_MAX_ITEMS) { return _out; }
    for (var _i = 0; _i < array_length(_its); _i++) {
        try {
            var _e = _its[_i], _n = is_struct(_e) ? _e[$ "n"] : undefined;
            if (!is_real(_n) || !(_n >= 1 && _n <= MP_QL_MAX_AMOUNT)) { continue; } // NaN too
            var _it = mt_fh_item(_e[$ "it"], mt_fh_has, []).v;
            if (_it == undefined || !mp_ql_item_sane(deserialize_live_item(_it))) { continue; }
            _total += floor(_n);
            if (_total > MP_QL_MAX_TOTAL) { break; }
            array_push(_out, { it: _it, n: floor(_n) });
        } catch (_e2) { mp_prog_err("ql_item", _e2); }
    }
    return _out;
}

// A cosmetic (also an animal's) this player has unlocked or has in the bag. Not the game's ari_has_cosmetic_anywhere or purchasable(): they search every
// chest and the ground of every place too, where the partner's lies, and she would never get hers.
function mp_ql_has_clothes(_li) {
    var _a = _li[$ "animal_cosmetic"];
    if (_li.cosmetic == undefined && _a == undefined) { return false; }
    for (var _i = 0; _i < ARI.inventory.size(); _i++) {
        var _it = ARI.inventory.slot(_i).item;
        if (_it != undefined && _it.partial_eq(_li)) { return true; }
    }
    return (_a == undefined) ? ARI.cosmetic_unlocks.contains(_li.cosmetic) : ARI.animal_cosmetic_unlocks[_a.animal].contains(_a.cosmetic);
}

// Give the items of a turn-in. _copy: inside a world copy, what a full bag cannot take goes onto the new ground (mp_copy_lay). Returns how many entries
// she got.
function mp_ql_give(_its, _copy = false) {
    _its = mp_ql_clean(_its); // the list of a file or a copy comes here unchecked
    var _got = 0;
    for (var _i = 0; _i < array_length(_its); _i++) {
        try {
            var _e = _its[_i], _n = _e.n, _li = deserialize_live_item(_e.it);
            if (mp_ql_has_clothes(_li)) { continue; }
            // A recipe she knows or a pet/skin/song unlock she already has (perhaps shared, MpUnlocks.gml) is no second reward. For a scroll
            // not purchasable(): that also says no for one she only saw, the partner's (recipes_created, obj_item.gml:66).
            if (_li.prototype.use == ItemUse.LearnRecipe && _li[$ "inner_item"] != undefined) { if (ARI.recipe_unlocks[_li.inner_item]) { continue; } }
            else if (matches(_li.prototype.use, ItemUse.LearnRecipe, ItemUse.UnlockPetCosmetic, ItemUse.UnlockPetSkin, ItemUse.UnlockSong)
                && !_li.purchasable()) { continue; }
            var _fit = _copy ? min(_n, ARI.inventory.room_for_item(_li)) : _n;
            if (_fit > 0) {
                var _snap = mp_ql_snap();
                ARI.give_item(_li, _fit);
                mp_ql_mark(_snap);
            }
            if (_fit < _n) {
                var _rest = List();
                for (var _r = _fit; _r < _n; _r++) { _rest.push(deserialize_live_item(_e.it)); }
                mp_copy_lay(_rest);
            }
            _got++;
        } catch (_e2) { mp_prog_err("ql_item", _e2); }
    }
    if (_got > 0) { mp_probe("ql_got", _got); }
    return _got;
}

function mp_ql_notice(_from, _key) {
    if (ANCHOR.get_menu(Menu.InfoToasts) == undefined) { return; }
    create_notification(ANCHOR.wrap_for_local(mt_tr(string_copy(_key, 1, 7) == "renown:" ? "rank_loot" : "quest_loot", [_from])));
    global.mp_ql_toast_t = get_timer();
}

function mp_prog_on_tib(_ev) {
    var _aq = QUEST_LOG.active.get(_ev.q);
    if (_aq == undefined) { return; }
    var _bs = mp_prog_stage_boxes(_aq, _aq.current_stage);
    if (_ev.j >= array_length(_bs)) { return; }
    var _r = mp_prog_box_node(_bs[_ev.j]);
    if (_r == undefined || _r.node[$ "inventory"] == undefined) { return; }
    var _st = mp_progress_state();
    var _key = string(_ev.q) + ":" + string(_ev.j);
    // her own change since the last poll goes to the host before the host's box replaces hers
    if (mp_tibd_with_host()) { mp_prog_tib_flush(_st, _key, _ev.q, _ev.j, _aq.current_stage, _r.node.inventory); }
    _r.node.inventory.deserialize(_ev.inv);
    for (var _si = 0; _si < _r.node.inventory.size(); _si++) {
        var _sl = _r.node.inventory.slot(_si);
        if (_sl.item == undefined) { _sl.count = 0; }
        _sl.updates += 1; // deserialize leaves it: an open box menu redraws a slot only when its counter moves (InventorySubscriber)
    }
    _st.tib[$ _key] = mp_inventory_sig(_r.node.inventory);
    _st.tibb[$ _key] = { st: _aq.current_stage, a: _r.node.inventory.serialize() };
}

// Host: apply the joiner's delta to the box, give back what does not fit (or the stage is over), send the box. Nothing is lost on the way.
function mp_prog_on_tibd(_ev) {
    var _its = _ev[$ "d"];
    if (!mp_is_host() || !mp_tibd_mine() || !is_string(_ev[$ "q"]) || !is_real(_ev[$ "j"]) || !is_real(_ev[$ "st"])
        || !is_array(_its) || array_length(_its) > MP_TIB_MAX_ENTRIES) { return; }
    var _aq = QUEST_LOG.active.get(_ev.q), _r = undefined, _back = [];
    if (_aq != undefined && _aq.current_stage == _ev.st) {
        var _bs = mp_prog_stage_boxes(_aq, _aq.current_stage);
        if (_ev.j >= 0 && _ev.j < array_length(_bs)) { _r = mp_prog_box_node(_bs[_ev.j]); }
    }
    var _inv = (_r != undefined) ? _r.node[$ "inventory"] : undefined;
    for (var _i = 0; _i < array_length(_its); _i++) {
        try {
            var _e = _its[_i], _n = _e[$ "n"];
            if (!is_struct(_e[$ "it"]) || !is_string(_e.it[$ "item_id"]) || !is_real(_n) || _n == 0 || abs(_n) > MP_TIB_MAX_AMOUNT) { continue; }
            _n = floor(_n);
            if (_n > 0) {
                var _li = deserialize_live_item(_e.it);
                if (_li.item_id == ItemId.UnknownItem || !mp_ql_item_sane(_li)) { continue; }
                var _rest = (_inv != undefined) ? _inv.add(_li, _n) : _n;
                if (_rest > 0) { array_push(_back, { it: _e.it, n: _rest }); }
            } else if (_inv != undefined) {
                var _k = json_stringify(_e.it), _left = -_n; // an item the host took out meanwhile is not there to take: nothing to do
                for (var _si = 0; _si < _inv.size() && _left > 0; _si++) {
                    var _sl = _inv.slot(_si);
                    if (_sl.item == undefined || _sl.count <= 0 || json_stringify(_sl.item.serialize()) != _k) { continue; }
                    var _t = min(_sl.count, _left);
                    _sl.remove(_t);
                    _left -= _t;
                }
            }
        } catch (_e2) { mp_prog_err("tibd_item", _e2); }
    }
    if (array_length(_back) > 0) { mp_emit_event({ k: "p_tibr", its: _back }); mp_probe("tibd_back", array_length(_back)); }
    if (_inv != undefined) {
        var _st = mp_progress_state();
        _st.tib[$ (string(_ev.q) + ":" + string(_ev.j))] = mp_inventory_sig(_inv);
        mp_emit_event({ k: "p_tib", q: _ev.q, j: _ev.j, inv: _inv.serialize() }); // always: her box shows the host's result
    }
    mp_probe("tibd_applied");
}

// Joiner: what the host's box could not take comes back to her bag (the bag drops what does not fit at her feet).
function mp_prog_on_tibr(_ev) {
    var _its = _ev[$ "its"];
    if (!is_array(_its) || array_length(_its) > MP_TIB_MAX_ENTRIES) { return; }
    for (var _i = 0; _i < array_length(_its); _i++) {
        try {
            var _e = _its[_i], _n = _e[$ "n"];
            if (!is_struct(_e[$ "it"]) || !is_string(_e.it[$ "item_id"]) || !is_real(_n) || _n < 1 || _n > MP_TIB_MAX_AMOUNT) { continue; }
            var _li = deserialize_live_item(_e.it);
            if (_li.item_id == ItemId.UnknownItem || !mp_ql_item_sane(_li)) { continue; }
            ARI.give_item(_li, floor(_n));
        } catch (_e2) { mp_prog_err("tibr_item", _e2); }
    }
    mp_probe("tibr_got");
    show_debug_message("[MT] turn-in box: the host's box could not take part of what she put in, it is back in her bag");
}

// ---------------------------------------------------------------- museum + seals

function mp_prog_museum_copy() {
    var _a = array_create(array_length(MUSEUM_PROGRESS), false);
    for (var _i = 0; _i < array_length(_a); _i++) { _a[_i] = (MUSEUM_PROGRESS[_i] == true); }
    return _a;
}

function mp_prog_museum_poll() {
    var _st = mp_progress_state();
    var _cur = mp_prog_museum_copy();
    if (_st.museum != undefined) {
        for (var _i = 0; _i < array_length(_cur); _i++) {
            if (_cur[_i] && !_st.museum[_i]) { mp_emit_event({ k: "p_mu", i: _i, from: string(ARI.name) }); }
        }
    }
    _st.museum = _cur;
}

function mp_prog_on_museum(_ev) {
    var _had = (MUSEUM_PROGRESS[_ev.i] == true);
    if (!_had) {
        register_item_to_museum(_ev.i);
        // a set the partner completed pays us too (MpMuseum.gml); a replayed event finds the piece registered and pays nothing
        try {
            if (mp_museum_grant(_ev.i) > 0 && ANCHOR.get_menu(Menu.InfoToasts) != undefined) {
                create_notification(ANCHOR.wrap_for_local(mt_tr("museum_loot", [string(_ev[$ "from"] ?? "")])));
            }
        } catch (_eg) { mp_prog_err("museum_loot", _eg); }
    } else if (!mp_is_host()) { mp_museum_both(_ev.i); }
    // An open donation basket took its limits when it opened (MuseumDonationMenu.gml:2-8); donating the item
    // from it again would pay the set reward twice. Block it there and hand it back. Recipe menus also limit.
    var _m = ANCHOR.get_menu(Menu.Storage);
    if (_m != undefined && _m[$ "recipe"] == undefined && _m.left.maximum_item_counts[_ev.i] == 1) {
        _m.left.maximum_item_counts[_ev.i] = 0;
        var _n = _m.left.item_id_quantity(_ev.i);
        if (_n > 0) { _m.left.remove(_ev.i, _n); ARI.give_item(_ev.i, _n, false, false); }
    }
    // The host had it already: maybe his own donation of this moment, which his look (mp_prog_museum_poll) has not told her yet. Marked here it
    // never would, and her piece and her renown would not come back (mp_museum_both at hers). A piece he has told her of is marked already.
    var _st = mp_progress_state();
    if (_st.museum != undefined && !(_had && mp_is_host())) { _st.museum[_ev.i] = true; }
}

// Seal offerings only grow (obj_seal_tablet.gml:79). Each side sends what it added since its baseline and
// the other adds it, so offerings made at the same moment on both sides both survive.
// Per seal: { "<item id>": count }.
function mp_prog_seal_counts() {
    var _a = array_create(Seal.LEN, undefined);
    for (var _i = 0; _i < Seal.LEN; _i++) {
        var _c = {};
        var _inv = SEAL_INVENTORIES[_i];
        for (var _j = 0; _j < _inv.size(); _j++) {
            var _sl = _inv.slot(_j);
            if (_sl.item != undefined) { var _k = string(_sl.item.item_id); _c[$ _k] = (_c[$ _k] ?? 0) + _sl.count; }
        }
        _a[_i] = _c;
    }
    return _a;
}

function mp_prog_seal_poll() {
    var _st = mp_progress_state();
    var _cur = mp_prog_seal_counts();
    if (_st.seals != undefined) {
        for (var _i = 0; _i < Seal.LEN; _i++) {
            var _add = {};
            var _any = false;
            var _ks = struct_get_names(_cur[_i]);
            for (var _j = 0; _j < array_length(_ks); _j++) {
                var _d = _cur[_i][$ _ks[_j]] - (_st.seals[_i][$ _ks[_j]] ?? 0);
                if (_d > 0) { _add[$ _ks[_j]] = _d; _any = true; }
            }
            // "s" is taken by the event sequence number (mp_emit_event).
            if (_any) { mp_emit_event({ k: "p_sl", sx: _i, add: _add }); }
        }
    }
    _st.seals = _cur;
    mp_prog_seal_ready(_st);
}

// The seal's recipe as its tablet reads it (obj_seal_tablet.gml:29-45): { "<item id>": count }, also with no tablet in this room.
function mp_prog_seal_recipe(_sx) {
    var _out = {};
    var _qd = QUESTS.get(fiddle_get("seals/" + seal_to_string(_sx)).quest);
    for (var _i = 0; _i < _qd.tasks.count(); _i++) {
        var _req = _qd.tasks.get(_i).requirements[Requirement.SuppliedItems];
        if (_req == undefined || array_length(_req) == 0) { continue; }
        for (var _j = 0; _j < ItemId.LEN; _j++) { if (_req[0].items[_j] != 0) { _out[$ string(_j)] = _req[0].items[_j]; } }
    }
    return _out;
}

// Only up to the recipe: the game completes a seal at exactly the recipe's sum (obj_seal_tablet.gml:48-68), so the same
// item offered on both sides at once would leave it one over and never complete. Both sides drop the overflow; the joiner
// gets it back (as mp_prog_on_museum), so of the two copies offered exactly one is used up.
function mp_prog_on_seal(_ev) {
    var _sx = _ev[$ "sx"];
    if (!is_numeric(_sx) || _sx != floor(_sx) || _sx < 0 || _sx >= Seal.LEN || !is_struct(_ev[$ "add"])) { return; }
    var _st = mp_progress_state();
    var _rc = mp_prog_seal_recipe(_sx);
    var _inv = SEAL_INVENTORIES[_sx];
    var _ks = struct_get_names(_ev.add);
    for (var _j = 0; _j < array_length(_ks); _j++) {
        var _a = _ev.add[$ _ks[_j]];
        if (!is_numeric(_a) || !(_a > 0)) { continue; }
        var _rq = _rc[$ _ks[_j]] ?? 0;
        var _n = min(_a, _rq - _inv.item_id_quantity(real(_ks[_j])));
        // only a recipe item can have been offered (the Offer press takes nothing else), at most the recipe's count
        if (!mp_is_host() && _rq > 0) { var _back = floor(min(_a, _rq) - max(_n, 0)); if (_back > 0) { ARI.give_item(real(_ks[_j]), _back, false, false); } }
        if (!(_n > 0)) { continue; }
        _inv.add(real(_ks[_j]), _n);
        // Baseline moves by the received amount only: a local offering not yet polled is still sent.
        if (_st.seals != undefined) { _st.seals[_sx][$ _ks[_j]] = (_st.seals[_sx][$ _ks[_j]] ?? 0) + _n; }
    }
}

// The game checks a seal only when its Offer button is pressed (obj_seal_tablet.gml:84-90): a seal the partner's offering
// (p_sl) completed, or both offering at once, never broke. The tablet in this room asks for its scene the same way, once the
// seal has been complete for MP_SEAL_READY_FRAMES (a start of the partner's, sgo, comes first then). The host asks; she only
// while he is not in the room (the gate then keeps it as a due scene until he comes, MpIntro.gml).
#macro MP_SEAL_READY_FRAMES 120
function mp_prog_seal_ready(_st) {
    var _f = global.mp_scene.f;
    var _p = mp_scene_partner();
    var _hit = undefined;
    if (instance_exists(obj_ari) && !MIST.is_running() && !mp_scene_blocked() && global.mp_scene.go == undefined
        && (mp_is_host() || _p == undefined || !mp_scene_partner_in_room(_p))) {
        with obj_seal_tablet {
            if (self[$ "mp_asked"] != true && self.quest_at_donation_stage() && self.can_be_completed() && (self.cutscene == undefined || (!mp_scene_played(self.cutscene)
                && mp_scene_due_find(self.cutscene) == undefined && (_p == undefined || _p[$ "cs"] != self.cutscene)))) { _hit = self; }
        }
    }
    if (_hit == undefined) { _st.seal_f = undefined; return; }
    if (_st[$ "seal_f"] == undefined || _f < _st.seal_f) { _st.seal_f = _f; }
    if (_f - _st.seal_f < MP_SEAL_READY_FRAMES) { return; }
    _st.seal_f = undefined;
    show_debug_message("[MT] seal " + string(_hit.cutscene ?? _hit.quest) + " complete from the partner's offering");
    if (_hit.cutscene == "dragon_tablet_pt_4") { // the final seal: the game asks first (obj_seal_tablet.gml:128-135); "not yet" holds until the next visit
        _hit.mp_asked = true;
        var _q = popup_creator("misc_local/turn_in_items", "misc_local/final_seal_confirmation");
        _q.create_button("misc_local/not_yet");
        _q.create_button("misc_local/yes", mp_prog_seal_break, [_hit]);
        _q.spawn();
        return;
    }
    mp_prog_seal_break(_hit);
}

// What the game's Offer press does with a full seal (obj_seal_tablet.gml:84-95).
function mp_prog_seal_break(_tab) {
    if (!_tab.quest_at_donation_stage()) { return; } // the partner's step came while the question was open
    if (_tab.cutscene == undefined) { // the priestess tablet: no scene, one seed for the farm on the shared ground
        QUEST_LOG.active.get(_tab.quest).progress();
        drop_item(ItemId.SeedMagicKey, obj_ari.x, obj_ari.y);
        return;
    }
    MIST.request_scene(_tab.cutscene);
    MIST.arbitrary_quest_to_progress = QUEST_LOG.active.get(_tab.quest);
}

// ---------------------------------------------------------------- fish trap (W9)
// The beach has one fish trap whose state is two globals (obj_fish_trap.gml): neither the world copy nor a mutation event carried
// it, so each player baited and emptied her own trap. It travels as { r: rarity or "", t: bait time or -1 }; the last change wins.

function mp_prog_ftrap_sig(_r, _t) { return string(_r ?? "") + "|" + string(_t ?? -1); }

// The event's trap state, or undefined when it is not one the game could have made (trust boundary).
function mp_prog_ftrap_parse(_ev) {
    var _r = _ev[$ "r"], _t = _ev[$ "t"];
    if (!is_string(_r) || !is_real(_t) || _t > 1000000000) { return undefined; }
    if ((_r == "") != (_t < 0)) { return undefined; } // the game writes both together: opening an unbaited trap would throw
    if (_r != "" && _r != "common" && _r != "uncommon" && _r != "rare") { return undefined; }
    return { r: (_r == "") ? undefined : _r, t: (_t < 0) ? undefined : _t };
}

function mp_prog_ftrap_poll() {
    var _st = mp_progress_state();
    var _sig = mp_prog_ftrap_sig(FISH_TRAP_RARITY, FISH_TRAP_TIMESTAMP);
    if (_st.ftrap != undefined && _st.ftrap != _sig) { mp_emit_event({ k: "p_ft", r: FISH_TRAP_RARITY ?? "", t: FISH_TRAP_TIMESTAMP ?? -1 }); }
    _st.ftrap = _sig;
}

function mp_prog_on_ftrap(_ev) {
    var _v = mp_prog_ftrap_parse(_ev);
    if (_v == undefined) { return; }
    FISH_TRAP_RARITY = _v.r;
    FISH_TRAP_TIMESTAMP = _v.t;
    mp_progress_state().ftrap = mp_prog_ftrap_sig(_v.r, _v.t); // what we adopted is not ours to send back
}

function mp_prog_ftrap_open_claim(_sig) {
    if (!is_string(_sig) || _sig == "" || _sig == "|" || global.mp_ftrap_open_claim == _sig) { return false; }
    global.mp_ftrap_open_claim = _sig;
    return true;
}

function mp_prog_ftrap_bait_rarity(_item) {
    switch (_item) {
        case ItemId.FishBaitCommon: return "common";
        case ItemId.FishBaitUncommon: return "uncommon";
        case ItemId.FishBaitRare: return "rare";
    }
    return "";
}

// _left: inside a copy that replaced her room (as mp_items_award_apply), so what her full bag cannot take lies on the new ground.
function mp_prog_ftrap_refund(_pending, _left = false) {
    if (!is_struct(_pending) || _pending[$ "item"] == undefined) { return; }
    if (ARI.inventory.add(_pending.item, 1) > 0) {
        if (_left) {
            var _rest = List();
            _rest.push(_pending.item);
            mp_copy_lay(_rest);
        } else { drop_item(_pending.item, obj_ari.x, obj_ari.y); }
    }
    _pending.item = undefined;
}

// Her ask ends without an answer (MpClaims.gml: the host's session changed, his list with the answer is gone): the reserved bait comes
// back, a late "ftra" finds no ask with its q and changes nothing.
function mp_prog_ftrap_end(_left = false) {
    if (!is_struct(global.mp_ftrap_pending) || !instance_exists(obj_ari)) { return; } // no player to give the bait to: next frame
    mp_prog_ftrap_refund(global.mp_ftrap_pending, _left);
    global.mp_ftrap_pending = undefined;
}

function mp_prog_ftrap_callback() {
    var _key = self[$ "local_key"];
    if (mt_role() == "join" && is_struct(global.mp_ftrap_pending)) { return; } // one ask at a time: the host's answer or the world copy ends it (MpClaims.gml)
    if (_key == "misc_local/open" && mt_role() == "join" && is_struct(global.mp_partner)
        && global.mp_partner[$ "whost"] == true && !mp_local_only()) {
        var _sid = global.mp_ev_session;
        var _seq = global.mp_ev_seq + 1;
        global.mp_ftrap_pending = { sid: _sid, q: _seq, at: current_time(), a: "open", f: method({}, self[$ "__mt_ftrap_original"]) }; // f: the roll outlives the trap's room
        mp_emit_event({ k: "ftrq", a: "open", sid: _sid, q: _seq });
        mp_prog_ftrap_toast("fish_trap_wait");
        return;
    }
    if (_key == "misc_local/add_bait" && mt_role() == "join" && is_struct(global.mp_partner)
        && global.mp_partner[$ "whost"] == true && !mp_local_only()) {
        var _bait = ARI.held_item();
        if (_bait == undefined) { return; }
        var _rarity = mp_prog_ftrap_bait_rarity(_bait.item_id);
        if (_rarity == "") { return; }
        var _slot = ARI.inventory.slot(ARI.held_item_index);
        if (_slot.item == undefined || _slot.item.item_id != _bait.item_id || _slot.count <= 0) { return; }
        var _reserved = _slot.pop();
        var _sid = global.mp_ev_session;
        var _seq = global.mp_ev_seq + 1;
        global.mp_ftrap_pending = { sid: _sid, q: _seq, at: current_time(), a: "bait", b: _bait.item_id, item: _reserved };
        mp_emit_event({ k: "ftrq", a: "bait", b: _bait.item_id, sid: _sid, q: _seq });
        mp_prog_ftrap_toast("fish_trap_wait");
        return;
    }
    if (mt_role() == "join") { mp_prog_ftrap_toast("fish_trap_not_ready"); return; } // without the host (link down, no copy yet): her own trap would bait or empty twice
    if (_key == "misc_local/open") {
        if (FISH_TRAP_TIMESTAMP == undefined || CALENDAR.time - FISH_TRAP_TIMESTAMP < days(1)) { return; }
        if (!mp_prog_ftrap_open_claim(mp_prog_ftrap_sig(FISH_TRAP_RARITY, FISH_TRAP_TIMESTAMP))) { return; }
    }
    try { self[$ "__mt_ftrap_original"](); }
    catch (_e) { mp_prog_err("ftrap_interaction", _e); }
}

function mp_prog_ftrap_interaction_key(_key) {
    return _key == "misc_local/open" || _key == "misc_local/add_bait";
}

function mp_prog_ftrap_install() {
    var _n = instance_number(obj_fish_trap);
    for (var _i = 0; _i < _n; _i++) {
        var _trap = instance_find(obj_fish_trap, _i);
        if (_trap == undefined || _trap[$ "interactions"] == undefined) { continue; }
        var _interactions = _trap.interactions;
        for (var _j = 0; _j < _interactions.count(); _j++) {
            var _interaction = _interactions.get(_j);
            if (!mp_prog_ftrap_interaction_key(_interaction[$ "local_key"]) || _interaction[$ "__mt_ftrap_original"] != undefined) { continue; }
            _interaction.__mt_ftrap_original = _interaction.callback;
            _interaction.callback = method(_interaction, mp_prog_ftrap_callback);
        }
    }
}

function mp_prog_ftrap_toast(_key) {
    if (ANCHOR.get_menu(Menu.InfoToasts) != undefined) { create_notification(ANCHOR.wrap_for_local(mt_tr(_key))); }
}

function mp_prog_ftrap_request_ok(_ev, _pid, _peer, _room, _interior, _session) {
    return is_struct(_peer) && _peer[$ "player_id"] == _pid && _peer[$ "whost"] != true
        && _peer[$ "location_id"] == _room && _ev[$ "loc"] == _room
        && is_string(_ev[$ "sid"]) && _ev.sid == _session
        && mt_is_number(_ev[$ "q"]) && floor(_ev.q) == _ev.q && _ev.q == _ev[$ "s"]
        && (_ev[$ "a"] == "open" || (_ev[$ "a"] == "bait" && mp_prog_ftrap_bait_rarity(_ev[$ "b"]) != ""))
        && _interior == undefined
        && (_peer[$ "di"] == undefined || _peer.di == -1);
}

function mp_prog_ftrap_request_bait(_ev) {
    var _rarity = mp_prog_ftrap_bait_rarity(_ev[$ "b"]);
    if (_rarity == "" || FISH_TRAP_TIMESTAMP != undefined) { return ""; }
    FISH_TRAP_RARITY = _rarity;
    FISH_TRAP_TIMESTAMP = CALENDAR.time;
    return _rarity;
}

// Host: claim a ready trap for her (the trap's own guard and claim, as a host opening). Clears the shared state and
// returns the rarity she rolls her catch with, or undefined. The catch is rolled in her game, at her feet (lab 11.12.2026:
// the host's game dropped it at the host's feet).
function mp_prog_ftrap_request_open() {
    if (FISH_TRAP_TIMESTAMP == undefined || CALENDAR.time - FISH_TRAP_TIMESTAMP < days(1)) { return undefined; }
    if (!mp_prog_ftrap_open_claim(mp_prog_ftrap_sig(FISH_TRAP_RARITY, FISH_TRAP_TIMESTAMP))) { return undefined; }
    var _r = FISH_TRAP_RARITY;
    FISH_TRAP_RARITY = undefined;
    FISH_TRAP_TIMESTAMP = undefined;
    return _r ?? "common";
}

// The host may be anywhere: the trap state is two globals, so only her place is checked (the beach, outdoors, and her
// reach to the trap when the host's game has the trap loaded).
function mp_prog_ftrap_request(_ev, _pid) {
    var _dk = string(_ev[$ "sid"]) + "." + string(_ev[$ "q"]);
    var _d = global.mp_ftrap_done[$ _dk];
    if (is_struct(_d)) { // her ask again (his new session replays her list): the same answer, the trap untouched
        mp_emit_event({ k: "ftra", to: _pid, sid: _ev[$ "sid"], q: _ev[$ "q"], a: _d.a, ok: _d.ok, r: _d[$ "r"] });
        return;
    }
    var _ok = false, _r = undefined;
    var _peer = global.mp_partner;
    if (mp_is_host() && mp_prog_ftrap_request_ok(_ev, _pid, _peer, LocationId.Beach, undefined, global.mp_evsess_by_pid[$ _pid])) {
        var _trap = (CURRENT_LOCATION_ID == LocationId.Beach) ? instance_find(obj_fish_trap, 0) : undefined;
        if (_trap == undefined || point_distance(_peer.x, _peer.y, _trap.x, _trap.y) <= MP_FTRAP_INTERACTION_REACH) {
            if (_ev.a == "bait") {
                _ok = mp_prog_ftrap_request_bait(_ev) != "";
            } else {
                _r = mp_prog_ftrap_request_open();
                _ok = _r != undefined;
            }
        }
    }
    mp_emit_event({ k: "ftra", to: _pid, sid: _ev[$ "sid"], q: _ev[$ "q"], a: _ev[$ "a"], ok: _ok, r: _r });
    var _keep = {}; // bounded: answers older than MP_AWARD_MS go (an answer or a world copy settled her ask long before)
    var _ks = struct_get_names(global.mp_ftrap_done);
    for (var _i = 0; _i < array_length(_ks) && array_length(_ks) < MT_LIST_MAX; _i++) { // shortcut: past MT_LIST_MAX asks in 20 min all go, never seen in play
        var _e = global.mp_ftrap_done[$ _ks[_i]];
        if (current_time() - _e.t <= MP_AWARD_MS) { _keep[$ _ks[_i]] = _e; }
    }
    _keep[$ _dk] = { a: _ev[$ "a"], ok: _ok, r: _r, t: current_time() };
    global.mp_ftrap_done = _keep;
}

// Joiner, after a world copy (MpWorld.gml): her open ask settles by the host's kept answer; without one it comes back when it can never
// reach him (her list was reset, he has seen up to it, or it was cut from her list); else it is still on its way and she waits.
function mp_prog_ftrap_copy(_done, _ja, _jsess, _left = false) {
    var _p = global.mp_ftrap_pending;
    if (!is_struct(_p)) { return; }
    var _d = is_struct(_done) ? _done[$ string(_p.sid) + "." + string(_p.q)] : undefined;
    if (is_struct(_d) && typeof(_d[$ "ok"]) == "bool") { global.mp_ftrap_pending = undefined; mp_prog_ftrap_resolve(_p, _d, _left); return; }
    var _in = false;
    for (var _i = 0; _i < array_length(global.mp_ev_queue); _i++) {
        if (global.mp_ev_queue[_i].s == _p.q && global.mp_ev_queue[_i][$ "k"] == "ftrq") { _in = true; break; }
    }
    if (_p.sid != global.mp_ev_session || (_jsess == _p.sid && is_real(_ja) && _ja >= _p.q) || !_in) { mp_prog_ftrap_end(_left); }
}

// Her side of a granted opening: the trap's own callback (_roll, kept with her ask: it reads no trap, and she may have left the beach) with the
// host's rarity, so the catch drops at her feet. _left as in mp_prog_ftrap_refund: from there into the bag, or it is gone with the room.
function mp_prog_ftrap_open_local(_r, _roll, _left) {
    var _s = mp_ql_snap();
    FISH_TRAP_RARITY = _r;
    FISH_TRAP_TIMESTAMP = CALENDAR.time - days(1);
    try { _roll(); } catch (_e) { mp_prog_err("ftrap_open_local", _e); }
    FISH_TRAP_RARITY = undefined;
    FISH_TRAP_TIMESTAMP = undefined;
    mp_progress_state().ftrap = mp_prog_ftrap_sig(undefined, undefined); // the host cleared it already: nothing to send back
    if (!_left) { return; }
    with obj_item {
        if (_s[$ string(self.id)] == undefined) {
            var _it = self.items.first(); // the trap drops each item alone
            if (ARI.inventory.room_for_item(_it) > 0) { ARI.give_item(_it, 1); } else { mp_copy_lay(self.items); }
            instance_destroy();
        }
    }
}

function mp_prog_ftrap_answer(_ev, _pid) {
    var _peer = global.mp_partner;
    var _pending = global.mp_ftrap_pending;
    if (mt_role() != "join" || !is_struct(_peer) || _peer[$ "player_id"] != _pid || _peer[$ "whost"] != true
        || _ev[$ "to"] != mp_client_id() || !is_struct(_pending) || _ev[$ "sid"] != _pending.sid || _ev[$ "q"] != _pending.q
        || _ev[$ "a"] != _pending.a || typeof(_ev[$ "ok"]) != "bool") { return; }
    global.mp_ftrap_pending = undefined;
    mp_prog_ftrap_resolve(_pending, _ev);
}

// Her ask settled by the host's answer (_ev: a, ok, r): bait used or back, an opening rolls its catch here.
function mp_prog_ftrap_resolve(_pending, _ev, _left = false) {
    if (_pending.a == "bait") {
        if (!_ev.ok) { mp_prog_ftrap_refund(_pending, _left); }
        else { _pending.item = undefined; TANGO.play("SoundEffects/Tools/SaplingPlant"); }
    }
    if (_pending.a == "open" && _ev.ok && array_contains(["common", "uncommon", "rare"], _ev[$ "r"])) { mp_prog_ftrap_open_local(_ev.r, _pending.f, _left); } // any other rarity ends in the trap's impossible()
    var _toast = _pending.a == "bait" ? (_ev.ok ? "fish_trap_baited" : "fish_trap_not_ready")
        : (_ev.ok ? "fish_trap_done" : "fish_trap_not_ready");
    mp_prog_ftrap_toast(_toast);
}

// ---------------------------------------------------------------- live world facts

function mp_prog_fact_sigs() {
    var _facts = T2R.read_world();
    var _out = { vals: {}, sigs: {} };
    var _ks = struct_get_names(_facts);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (mp_progress_is_personal_fact(_ks[_i])) { continue; }
        _out.vals[$ _ks[_i]] = _facts[$ _ks[_i]];
        _out.sigs[$ _ks[_i]] = mp_prog_sig(_facts[$ _ks[_i]]);
    }
    return _out;
}

// Host, full copy: the copy carries _facts, so that is what she has. The baseline takes them, a scan under way (it read an older
// world) is dropped. KERN-19 lab 7, 15.12.2026: a fact set between the copy and his baseline scan was in his baseline, never sent
// (a baseline scan sends nothing), and only the digest's repair brought it ("digest diff: f:jcc host=1 joiner=0").
function mp_prog_fact_base_from(_facts) {
    var _st = mp_progress_state();
    var _sigs = {};
    var _ks = struct_get_names(_facts);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (mp_progress_is_personal_fact(_ks[_i])) { continue; }
        _sigs[$ _ks[_i]] = mp_prog_sig(_facts[$ _ks[_i]]);
    }
    // a fact he deleted that she may still have (the copy writes, never removes): it stays, so the next scan sends its del
    var _old = is_struct(_st.facts) ? struct_get_names(_st.facts) : [];
    for (var _j = 0; _j < array_length(_old); _j++) { if (_sigs[$ _old[_j]] == undefined) { _sigs[$ _old[_j]] = _st.facts[$ _old[_j]]; } }
    _st.facts = _sigs;
    _st.fscan = undefined;
    _st.ffast = {};
}

function mp_prog_flap_ok(_name) {
    var _st = mp_progress_state();
    if (_st.vol[$ _name] == true) { return false; }
    var _c = (_st.flap[$ _name] == undefined) ? 0 : _st.flap[$ _name];
    _st.flap[$ _name] = _c + 1;
    if (_c + 1 > MP_PROG_FLAP_LIMIT) {
        _st.vol[$ _name] = true;
        show_debug_message("[MT] progress: fact '" + string(_name) + "' changes too often, no longer synced");
        return false;
    }
    return true;
}

// The fact poll is spread over the ticks of one second (MP_PROG_FACT_SCAN_FRAMES): mp_prog_fact_begin takes the
// world's facts once (one native call), mp_prog_fact_step then looks at a slice per tick and, after the last slice,
// at the names that vanished. Same diff, same p_fc events as the one-shot poll; only the events come out one slice at
// a time. Facts that arrive as events while a scan runs are "touched": that scan leaves them alone, the next
// one compares them with the fresh value (as the one-shot poll did, the event had already set the baseline).
function mp_prog_fact_abort(_st) {
    if (_st.fscan == undefined) { return; }
    if (_st.fscan.base) { _st.facts = undefined; } // half a baseline would send every unscanned fact as new
    _st.fscan = undefined;
}

function mp_prog_fact_begin() {
    var _st = mp_progress_state();
    var _t0 = get_timer();
    var _fs = { src: undefined, parsed: false, names: [], pos: 0, step: 1, seen: {}, touched: {}, del: undefined,
                base: (_st.facts == undefined), why: _st.fgo, found: 0, names_found: [] };
    mp_prog_fact_period(_st);
    // The raw answer is parsed fact by fact in the slices (T2R.read_world does it all at once, parse_t2_output).
    try {
        var _raw = t2_read_world();
        if (string_to_t2_output_id(_raw.type) == T2OutputId.World) { _fs.src = _raw.content; }
    } catch (_e) { _fs.src = undefined; }
    if (_fs.src == undefined) { _fs.src = T2R.read_world(); _fs.parsed = true; }
    _fs.names = struct_get_names(_fs.src);
    _fs.ff = _st.ffast; // what the fast path sent before this scan: the scan must find the same signature
    _st.ffast = {};
    mp_job_done("fact_read", _t0);
    var _w = max(1, mp_ticks(MP_PROG_FACT_SCAN_FRAMES));
    _fs.step = max(1, ceil(array_length(_fs.names) / max(1, _w - _w div 4))); // a quarter of the window is left for the vanished names
    if (_fs.base) { _st.facts = {}; }
    else if (_st.tc - _st.flap_t >= mp_ticks(MP_PROG_FLAP_WINDOW)) { _st.flap = {}; _st.flap_t = _st.tc; }
    _st.fscan = _fs;
}

function mp_prog_fact_step() {
    var _st  = mp_progress_state();
    var _fs  = _st.fscan;
    var _len = array_length(_fs.names);
    var _from = _fs.pos;
    var _end  = min(_from + _fs.step, _len);
    _fs.pos   = _end; // moved first: a slice that throws is not run again, its rest is looked at by the next scan
    if (_fs.del == undefined) {
        var _chunk = {};
        var _n = 0;
        for (var _i = _from; _i < _end; _i++) {
            var _nm = _fs.names[_i];
            if (mp_progress_is_personal_fact(_nm)) { continue; }
            _fs.seen[$ _nm] = true;
            if (_fs.touched[$ _nm] != undefined) { continue; }
            var _v = _fs.parsed ? _fs.src[$ _nm] : parse_t2_world_fact(_fs.src[$ _nm]);
            var _sig = mp_prog_sig(_v);
            if (_st.facts[$ _nm] == _sig) { continue; }
            if (_fs.ff[$ _nm] != undefined) { // T2R.read and the scan disagree on the form: rewrites of one value would look like changes
                mp_probe("fact_sig_mismatch");
                global.mp_fast_off = true; // facts go back to the scan alone (MpHooks.gml mp_hook_fact)
            }
            _st.facts[$ _nm] = _sig;
            if (_fs.base || !mp_prog_flap_ok(_nm)) { continue; }
            _fs.found += 1; // changed, and neither a hook (the baseline would match) nor a partner event had set it
            array_push(_fs.names_found, _nm);
            _chunk[$ _nm] = _v;
            _n += 1;
            if (_n >= MP_PROG_FACT_CHUNK) {
                mp_emit_event({ k: "p_fc", f: mp_prog_copy(_chunk), del: [] });
                _chunk = {};
                _n = 0;
            }
        }
        if (_n > 0) { mp_emit_event({ k: "p_fc", f: mp_prog_copy(_chunk), del: [] }); }
        if (_end < _len) { return; }
        if (_fs.base) { _st.fscan = undefined; mp_prog_fact_done(_fs); return; }
        _fs.names = struct_get_names(_st.facts);
        _fs.pos   = 0;
        _fs.step  = _fs.step * 3; // names that vanished: a lookup each, no parsing
        _fs.del   = [];
        return;
    }
    for (var _d = _from; _d < _end; _d++) {
        var _gn = _fs.names[_d];
        if (_st.facts[$ _gn] == undefined || _fs.seen[$ _gn] != undefined || _fs.touched[$ _gn] != undefined) { continue; }
        struct_remove(_st.facts, _gn);
        if (mp_progress_is_personal_fact(_gn)) { continue; } // became personal (hearts mode), not gone: no del to the partner
        if (mp_prog_flap_ok(_gn)) { array_push(_fs.del, _gn); array_push(_fs.names_found, _gn); }
    }
    if (_end < array_length(_fs.names)) { return; }
    if (array_length(_fs.del) > 0) { mp_emit_event({ k: "p_fc", f: {}, del: _fs.del }); }
    _fs.found += array_length(_fs.del);
    _st.fscan = undefined;
    mp_prog_fact_done(_fs);
}

// One fact of the partner's p_fc (mp_prog_on_facts).
function mp_prog_on_fact(_st, _nm, _v) {
    if (mp_progress_is_personal_fact(_nm)) { return; }
    if (is_nullish(_v)) { _v = undefined; }
    T2R.write(_nm, _v);
    mp_hook_fact_forget(_nm);
    if (string_ends_with(_nm, "_status")) { global.mp_roommate_due = true; }
    if (_st.fscan != undefined) { _st.fscan.touched[$ _nm] = true; }
    // the other player watched a scene (Mist.gml:1222 writes 1.0): live scene history both ways. A 0 is a reset, not a played scene:
    // adopted, it dropped her waiting seal scene for good (mp_scene_due_step, GM-S09).
    if (string_copy(_nm, 1, 14) == "cutscene_seen_" && (mt_is_number(_v) ? _v != 0 : _v == true)) {
        var _sc = string_delete(_nm, 1, 14);
        // live; a world copy, which adopts the host's whole history at every join, asks her notes (mp_scene_drops_settle)
        if (mp_adopt_scene(_sc, true) == true && T2R.read("mt_given_" + _sc) != true) { mp_scene_give_drops(_sc); }
    }
    // She proposed (AriUtils.gml:624): only the host wakes up into the wedding (AriUtils.gml:85), so it takes a date.
    if (mp_is_host() && string_ends_with(_nm, "_status") && is_string(_v) && _v == "fiance") {
        if (ARI.wedding_date == undefined || ARI.wedding_date < CALENDAR.time) {
            ARI.proposal_date = CALENDAR.time;
            ARI.wedding_date = CALENDAR.time;
            while (!date_eligible_for_wedding(ARI.wedding_date)) { ARI.wedding_date += days(1); }
        }
        // also a day kept from an earlier engagement (still ahead): the joiner takes the host's day either way, birthdays differ per player
        if mp_npc_partner_ok() { mp_emit_event({ k: "wdd", d: ARI.wedding_date }); }
    }
    if (_st.facts != undefined) { _st.facts[$ _nm] = mp_prog_sig(_v); }
}

function mp_prog_on_facts(_ev) {
    var _st = mp_progress_state();
    var _names = struct_get_names(_ev.f);
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _nm = _names[_i];
        try { mp_prog_on_fact(_st, _nm, _ev.f[$ _nm]); } catch (_e) { mp_prog_err("p_fc", _nm + ": " + string(_e)); } // one bad fact does not stop the rest
    }
    for (var _d = 0; _d < array_length(_ev.del); _d++) {
        if (mp_progress_is_personal_fact(_ev.del[_d])) { continue; }
        T2R.write(_ev.del[_d], undefined);
        mp_hook_fact_forget(_ev.del[_d]);
        if (_st.fscan != undefined) { _st.fscan.touched[$ _ev.del[_d]] = true; }
        if (_st.facts != undefined) { struct_remove(_st.facts, _ev.del[_d]); }
    }
}

// ---------------------------------------------------------------- NPC relationships

function mp_prog_npc_data(_i) {
    var _n = NPCS[_i];
    return {
        n:  _i,
        hp: _n.heart_points,
        gf: _n.gift_flag,
        ts: _n.times_spoken_today,
        tf: _n.talk_flag,
        gg: _n.gifts_given.keys(),
        kp: _n.known_gift_preferences.keys(),
    };
}

function mp_prog_npc_poll() {
    if (mp_hearts_own() || mp_scene_holding()) { return; } // own hearts never travel; in a held shared scene they come from the host (MpIntro.gml)
    var _st = mp_progress_state();
    for (var _i = 0; _i < NpcId.LEN; _i++) {
        var _d = mp_prog_npc_data(_i);
        var _sig = json_stringify(_d);
        var _old = _st.npcs[$ string(_i)];
        _st.npcs[$ string(_i)] = _sig;
        var _bh = _st.nphp[$ string(_i)];
        _st.nphp[$ string(_i)] = { hp: _d.hp, cd: CALENDAR.time };
        if (_old != undefined && _old != _sig) {
            _d.k = "p_np";
            _d.cd = CALENDAR.time; // the day these flags belong to
            // Hearts gained today since the last send: both gifted within the sync delay, each side adds the other's gain (F3).
            // A day change is no gain (both machines run it), so it carries no delta and the max rule stays.
            if (_bh != undefined && _bh.cd == CALENDAR.time && _d.hp > _bh.hp) { _d.bh = _bh.hp; }
            mp_emit_event(_d);
        }
    }
}

// exact = snapshot (host value wins); live = hearts only grow, flags last writer
function mp_prog_npc_apply(_d, _exact) {
    var _n = NPCS[_d.n];
    var _old_hp = _n.heart_points;
    if (!_exact && mp_scene_holding()) { // kept when the scene's own hearts are rolled back
        var _hh = global.mp_scene.hold.hp;
        _hh[$ string(_d.n)] = max(_hh[$ string(_d.n)] ?? _d.hp, _d.hp);
    }
    if (_exact) { _n.heart_points = _d.hp; }
    else if (_d[$ "bh"] != undefined && _d[$ "cd"] == CALENDAR.time && _n.heart_points != _d.bh) { _n.heart_points += _d.hp - _d.bh; } // she gained on a base we do not have: both gained
    else { _n.heart_points = max(_n.heart_points, _d.hp); }
    // Daily flags count only on the day they were set: a partner still on the old day (mine, own pass-out) must not
    // hand us yesterday's spent gift, and our new day must not hand her today's fresh one (Villagers T3).
    if (_exact || _d[$ "cd"] == undefined || _d.cd == CALENDAR.time) {
        _n.gift_flag = _d.gf;
        _n.times_spoken_today = _d.ts;
        _n.talk_flag = _d.tf;
    }
    for (var _a = 0; _a < array_length(_d.gg); _a++) { _n.gifts_given.insert(real(_d.gg[_a])); }
    for (var _b = 0; _b < array_length(_d.kp); _b++) { _n.known_gift_preferences.insert(real(_d.kp[_b])); }
    if (_n.heart_points != _old_hp) { _n.report_hearts(); }
    mp_progress_state().npcs[$ string(_d.n)] = json_stringify(mp_prog_npc_data(_d.n));
    mp_progress_state().nphp[$ string(_d.n)] = { hp: _n.heart_points, cd: CALENDAR.time };
}

// ---------------------------------------------------------------- animals (purchase, birth, care stats)

function mp_prog_stalls() {
    var _out = [];
    var _bl = get_buildings();
    for (var _bi = 0; _bi < _bl.count(); _bi++) {
        var _b = _bl.get(_bi);
        if (_b == undefined || _b[$ "stable"] == undefined) { continue; }
        array_push(_out, _b);
    }
    return _out;
}

function mp_prog_bkey(_b) {
    return string(_b.top_left_x) + ":" + string(_b.top_left_y) + ":" + string(_b.object_id);
}

function mp_prog_find_building(_bk) {
    var _bs = mp_prog_stalls();
    for (var _i = 0; _i < array_length(_bs); _i++) {
        if (mp_prog_bkey(_bs[_i]) == _bk) { return _bs[_i]; }
    }
    return undefined;
}

function mp_prog_animal_care(_an) {
    return {
        idx: _an.idx, nm: _an.name, cs: _an.cosmetic, ud: _an.unhappy_days,
        ab: _an.ate_breeding_treat, bw: _an.breeding_with, ft: _an.festival_tier,
    };
}

#macro MP_ANIMAL_DAYCARE "daycare"
#macro MP_DAYCARE_MAX 4096

function mp_prog_animal_record(_st, _seen, _an, _home) {
    var _key = string(_an.idx);
    _seen[$ _key] = _home;
    var _care = json_stringify(mp_prog_animal_care(_an));
    if (_st.animals != undefined && _st.animals[$ _key] != _home) {
        mp_emit_event({ k: "p_an", bk: _home, a: _an.serialize() });
        _st.apend[$ _key] = current_time();
    } else if (_st.astat[$ _key] != undefined && _st.astat[$ _key] != _care) {
        var _c = mp_prog_animal_care(_an);
        _c.k = "p_as";
        mp_emit_event(_c);
    }
    _st.astat[$ _key] = _care;
}

function mp_prog_manger_ser(_stable) {
    var _f = function(_arr) {
        var _o = array_create(array_length(_arr), undefined);
        for (var _i = 0; _i < array_length(_arr); _i++) {
            if (_arr[_i] != undefined) { _o[_i] = _arr[_i].serialize(); }
        }
        return _o;
    };
    if (_stable.building.prototype.double_manger) {
        return { l: _f(_stable.left_inventory), r: _f(_stable.right_inventory) };
    }
    return { i: _f(_stable.inventory) };
}

function mp_prog_manger_load(_arr) {
    var _o = array_create(array_length(_arr), undefined);
    for (var _i = 0; _i < array_length(_arr); _i++) {
        if (!is_nullish(_arr[_i])) { _o[_i] = deserialize_live_item(_arr[_i]); }
    }
    return _o;
}

// The room's manger objects hold these arrays by reference (Stable.gml:189-198): fill them in place.
function mp_prog_manger_into(_dst, _arr) {
    var _src = mp_prog_manger_load(_arr);
    if (array_length(_dst) != array_length(_src)) { return _src; }
    array_copy(_dst, 0, _src, 0, array_length(_src));
    return _dst;
}

function mp_prog_animal_poll() {
    // GM-T06: her own night runs new_day on her copy and hatches the egg there; the host hatched his own, his world replaces hers.
    // The tick's gate (mp_progress_tick) opens as soon as the host's day equals hers, which is before her copy is in.
    if (!mp_is_host() && mp_local_only()) { return; }
    var _st = mp_progress_state();
    var _seen = {};
    var _bs = mp_prog_stalls();
    for (var _bi = 0; _bi < array_length(_bs); _bi++) {
        var _b = _bs[_bi];
        var _bk = mp_prog_bkey(_b);
        mp_hook_wrap_stable(_b.stable); // a barn built or loaded since the last poll gets its register/deregister hooks now
        for (var _si = 0; _si < _b.stable.stalls.count(); _si++) {
            var _an = _b.stable.stalls.get(_si);
            if (_an != undefined) { mp_prog_animal_record(_st, _seen, _an, _bk); }
        }
        var _msig = json_stringify(mp_prog_manger_ser(_b.stable));
        if (_st.manger[$ _bk] != undefined && _st.manger[$ _bk] != _msig) {
            var _m = mp_prog_manger_ser(_b.stable);
            _m.k = "p_am";
            _m.bk = _bk;
            mp_emit_event(_m);
        }
        _st.manger[$ _bk] = _msig;
    }
    for (var _i = 0; _i < DAYCARE.count(); _i++) {
        mp_prog_animal_record(_st, _seen, DAYCARE.get(_i), MP_ANIMAL_DAYCARE);
    }
    if (_st.animals != undefined) {
        var _old = struct_get_names(_st.animals);
        for (var _i = 0; _i < array_length(_old); _i++) {
            if (_seen[$ _old[_i]] == undefined) {
                var _ev = { k: "p_ag", idx: real(_old[_i]), dc: false };
                if (!mp_is_host() && _st.sold[$ _old[_i]] == true) { _ev.sl = true; } // it goes with its gold (mp_prog_sales_in); a partner build without that takes this
                mp_emit_event(_ev);
                struct_remove(_st.astat, _old[_i]);
                struct_remove(_st.apend, _old[_i]);
            }
        }
    }
    _st.animals = _seen;
}

// Both players adopted into the last free place of one stable at once: each side dropped the other's animal and both paid.
// The host's world is the truth, so the joiner takes back her own purchase (a moved or born animal is never undone) and gets
// the price back. Her animal counts as "at once" while the host has not seen it: not sent yet, or sent within the last 15 s.
function mp_prog_adoption_yields(_b) {
    if (mp_is_host()) { return false; }
    var _st = mp_progress_state();
    if (_st.animals == undefined) { return false; }
    for (var _si = 0; _si < _b.stable.stalls.count(); _si++) {
        var _an = _b.stable.stalls.get(_si);
        if (_an == undefined) { continue; }
        var _key = string(_an.idx);
        var _sent = _st.apend[$ _key];
        if (_st.animals[$ _key] == mp_prog_bkey(_b) && (_sent == undefined || current_time() - _sent > 15000)) { continue; }
        for (var _gi = 0; _gi < array_length(GAME_STATS.animals); _gi++) {
            var _g = GAME_STATS.animals[_gi];
            if (_g[$ "source"] != "adoption" || _g[$ "idx"] != _an.idx || _g[$ "day"] != total_days()) { continue; }
            if (ARI.held_animal_id == _an.idx) { mp_animal_hold_clear(); }
            if (_an.instance != undefined) { instance_destroy(_an.instance); }
            _b.stable.deregister(_an);
            struct_remove(_st.dereg, _key); // no sale
            array_delete(GAME_STATS.animals, _gi, 1);
            ARI.modify_gold(_g[$ "cost"] ?? 0);
            struct_remove(_st.animals, _key);
            struct_remove(_st.astat, _key);
            struct_remove(_st.apend, _key);
            if (mt_has_tallies()) { global.__tallies.animals_acquired = max(0, (global.__tallies[$ "animals_acquired"] ?? 0) - 1); } // 1.0.9 counts acquired animals in TALLIES (AdoptionMenu.gml:192); last, so a broken struct cannot half-undo
            mp_probe("adoption_yield");
            show_debug_message("[MT] the host's animal took the last place; my adoption of " + _an.name + " is undone, " + string(_g[$ "cost"] ?? 0) + " back");
            return true;
        }
    }
    return false;
}

function mp_prog_animal_id_ok(_id) {
    return mt_is_number(_id) && _id >= 0 && _id <= 2147483647 && floor(_id) == _id;
}

function mp_prog_animal_make(_data) {
    if (!is_struct(_data) || !mp_prog_animal_id_ok(_data[$ "idx"]) || !is_string(_data[$ "kind"])
        || !is_string(_data[$ "variant"]) || !is_string(_data[$ "sex"])) { return undefined; }
    var _kind = string_to_animal_kind(_data.kind);
    var _proto = ANIMAL_PROTOTYPES[_kind];
    if (_proto == undefined || !_proto.variants.contains_key(_data.variant)) { return undefined; }
    var _animal = new PlayerAnimal(_kind, _data.variant, string_to_sex(_data.sex), true);
    _animal.deserialize(_data);
    return _animal;
}

function mp_prog_animal_apply_daycare(_rows) {
    if (!is_array(_rows) || array_length(_rows) > MP_DAYCARE_MAX) { return; }
    var _next = List();
    var _ids = {};
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _an = mp_prog_animal_make(_rows[_i]);
        if (_an == undefined || _ids[$ string(_an.idx)] != undefined || find_animal(_an.idx, false) != undefined) { return; }
        _ids[$ string(_an.idx)] = true;
        _next.push(_an);
    }
    DAYCARE = _next;
}

// The originating action already accounts for any refunded breeding treat.
// Removing the replica from its old stall must not create another drop.
function mp_prog_animal_unlink(_an) {
    if (_an.in_daycare()) {
        DAYCARE.remove(DAYCARE.find_lazy(_an));
    } else if (_an.stable != undefined) {
        var _mate = _an.breeding_with == undefined ? undefined : find_animal(_an.breeding_with, false);
        if (_mate != undefined && !_mate.is_pet && _mate.breeding_with == _an.idx) { _mate.breeding_with = undefined; }
        _an.breeding_with = undefined;
        _an.ate_breeding_treat = false;
        _an.stable.deregister(_an);
        struct_remove(mp_progress_state().dereg, string(_an.idx)); // the partner's doing, not a sale of ours
    }
}

function mp_prog_on_animal_new(_ev) {
    if (!is_struct(_ev[$ "a"]) || !mp_prog_animal_id_ok(_ev.a[$ "idx"])) { return; }
    if (mp_progress_state().sold[$ string(_ev.a.idx)] == true) { return; } // moved or given to daycare there before the sale was known
    var _dc = _ev.bk == MP_ANIMAL_DAYCARE;
    var _b = _dc ? undefined : mp_prog_find_building(_ev.bk);
    if (!_dc && _b == undefined) { return; }
    var _have = find_animal(_ev.a.idx, true);
    if (_have != undefined) {
        if (_have.in_daycare() ? _dc : (_have.stable != undefined && mp_prog_bkey(_have.stable.building) == _ev.bk)) { return; }
    } else {
        _have = mp_prog_animal_make(_ev.a);
        if (_have == undefined) { return; }
    }
    if (!_dc && _b.stable.availability() <= 0 && !mp_prog_adoption_yields(_b)) { return; }
    mp_prog_animal_unlink(_have);
    if (_dc) {
        if (_have.instance != undefined) { instance_destroy(_have.instance); }
        if (ARI.held_animal_id == _have.idx) { mp_animal_hold_clear(); }
        DAYCARE.push(_have);
    } else {
        _b.stable.register(_have, true);
    }
    var _st = mp_progress_state();
    if (_st.animals != undefined) { _st.animals[$ string(_have.idx)] = _ev.bk; }
    _st.astat[$ string(_have.idx)] = json_stringify(mp_prog_animal_care(_have));
}

function mp_prog_on_animal_gone(_ev) {
    if (!mp_prog_animal_id_ok(_ev[$ "idx"]) || (_ev[$ "sl"] == true && mp_is_host())) { return; } // sl: it leaves with its gold (mp_prog_sales_in)
    var _an = find_animal(_ev.idx, true);
    if (_an == undefined || (_ev[$ "dc"] == true && _an.in_daycare())) { return; }
    if (_an.instance != undefined) { instance_destroy(_an.instance); }
    if (ARI.held_animal_id == _an.idx) { mp_animal_hold_clear(); }
    mp_prog_animal_unlink(_an);
    if (_ev[$ "dc"] == true) { DAYCARE.push(_an); }
    var _st = mp_progress_state();
    if (_st.animals != undefined) {
        if (_ev[$ "dc"] == true) { _st.animals[$ string(_ev.idx)] = MP_ANIMAL_DAYCARE; }
        else { struct_remove(_st.animals, string(_ev.idx)); }
    }
    struct_remove(_st.astat, string(_ev.idx));
}

function mp_prog_on_animal_care(_ev) {
    if (!mp_prog_animal_id_ok(_ev[$ "idx"])) { return; }
    var _an = find_animal(_ev.idx, true);
    if (_an == undefined) { return; }
    _an.name = _ev.nm;
    _an.cosmetic = is_nullish(_ev.cs) ? undefined : _ev.cs;
    _an.unhappy_days = _ev.ud;
    _an.ate_breeding_treat = _ev.ab;
    _an.breeding_with = is_nullish(_ev.bw) ? undefined : _ev.bw;
    _an.festival_tier = is_nullish(_ev.ft) ? undefined : _ev.ft;
    mp_progress_state().astat[$ string(_ev.idx)] = json_stringify(mp_prog_animal_care(_an));
}

function mp_prog_on_manger(_ev) {
    var _b = mp_prog_find_building(_ev.bk);
    if (_b == undefined) { return; }
    var _s = _b.stable;
    if (_s.building.prototype.double_manger) {
        if (_ev[$ "l"] == undefined || _ev[$ "r"] == undefined) { return; }
        _s.left_inventory = mp_prog_manger_into(_s.left_inventory, _ev.l);
        _s.right_inventory = mp_prog_manger_into(_s.right_inventory, _ev.r);
    } else {
        if (_ev[$ "i"] == undefined) { return; }
        _s.inventory = mp_prog_manger_into(_s.inventory, _ev.i);
    }
    mp_progress_state().manger[$ _ev.bk] = json_stringify(mp_prog_manger_ser(_s));
}

// ---------------------------------------------------------------- farm expansion, house upgrades, decor

// Bought at Ryis (obj_ryis_store.gml:110-125, 303-311) or placed (Decor.gml): no grid object the scan sees.
// _pre: before her first world copy her look (variant, wallpapers, floorings) is her old save's, sessions behind the host: only
// the size changes (fx, hu, uf) go out then, the look is absolute and would reset the host's newer one.
function mp_prog_home_state(_pre = false) {
    var _s = { fx: FARM_EXPANDED == true, hu: DECOR.size_upgrade, uf: DECOR.upper_floor == true };
    if (!_pre) {
        _s.vr = DECOR.variant;
        _s.wp = DECOR.serialize_wallpapers();
        _s.fl = DECOR.serialize_floorings();
    }
    return _s;
}

// Which purchases turned _a into _b: "fx" (farm), "uf" (upper floor), "hu<level>" (house size). The same names travel as bx in p_hm.
function mp_prog_home_bought(_a, _b) {
    var _out = [];
    if (_b.fx && !_a.fx) { array_push(_out, "fx"); }
    if (_b.uf && !_a.uf) { array_push(_out, "uf"); }
    if (_b.hu > _a.hu) { array_push(_out, "hu" + string(_b.hu)); }
    return _out;
}

// SYN-22: the partner's p_hm names purchases (bx) this player made at the same moment. The upgrade itself is applied once (levels are absolute,
// on_home only raises), but both paid. The joiner is refunded, the host keeps hers; a look change later has no bx and refunds nothing.
function mp_prog_home_dupes(_mine, _ev, _host) {
    var _out = [];
    var _bx = _ev[$ "bx"];
    if (_host || !is_array(_bx)) { return _out; }
    for (var _i = 0; _i < array_length(_bx); _i++) {
        var _k = _bx[_i];
        if (is_string(_k) && _mine[$ _k] == true && !array_contains(_out, _k)) { array_push(_out, _k); } // once per key, whatever the list says
    }
    return _out;
}

// p_hm as the partner sent it: whole house level in range, the two flags real booleans. The look (wp, fl) is the game's own data.
function mp_prog_home_ok(_ev) {
    return is_real(_ev[$ "hu"]) && floor(_ev.hu) == _ev.hu && _ev.hu >= -1 && _ev.hu <= HomeUpgrade.LargeWestEast
        && typeof(_ev[$ "fx"]) == "bool" && typeof(_ev[$ "uf"]) == "bool";
}

// Gives back what the double purchase took (obj_ryis_store.gml:101-117 and 303-311): the gold and the items. It counts as the partner's from here
// on, so she gets her scroll as from his (MpHousing.gml): the ledger closed second drops none once the other's scroll was seen (:332-339).
function mp_prog_home_refund(_key) {
    var _cost = (_key == "fx") ? { gold: EXPANSION_COST.gold, items: EXPANSION_COST.items, q: "count" }
        : (_key == "uf") ? { gold: DECOR.upper_floor_sell_data.gold_cost, items: DECOR.upper_floor_sell_data.requirements, q: "quantity" }
        : { gold: DECOR.sell_data[real(string_delete(_key, 1, 2))].gold_cost, items: DECOR.sell_data[real(string_delete(_key, 1, 2))].requirements, q: "quantity" };
    ARI.modify_gold(_cost.gold);
    for (var _i = 0; _i < _cost.items.count(); _i++) {
        var _d = _cost.items.get(_i);
        ARI.give_item(_d.item_id, _d[$ _cost.q], false, false, false);
    }
    mp_housing_toast("home_refund");
    if (_key == "fx") { mp_housing_give_recipe(ItemId.FarmBridge); }
    if (_key == "uf") { mp_housing_give_recipe(ItemId.Stairs); }
}

function mp_prog_home_poll(_pre = false) {
    var _st = mp_progress_state();
    var _sig = json_stringify(mp_prog_home_state(_pre));
    if (_st.home != undefined && _st.home != _sig) {
        var _h = mp_prog_home_state(_pre);
        _h.k = "p_hm";
        var _bx = mp_prog_home_bought(json_parse(_st.home), _h);
        if (array_length(_bx) > 0) {
            _h.bx = _bx;
            for (var _i = 0; _i < array_length(_bx); _i++) { _st.bought[$ _bx[_i]] = true; }
        }
        mp_emit_event(_h);
    }
    _st.home = _sig;
}

function mp_prog_home_poll_pre() { mp_prog_home_poll(true); } // GML closures do not capture arguments

// The house polls on their own for the ticks the other polls wait (her world copy not applied yet, her rolled day). A baseline is
// taken at once: a change before the first due poll would be the baseline.
function mp_prog_home_tick(_st, _pre = false) {
    mp_prog_home_scalars(_st);
    var _fn = _pre ? mp_prog_home_poll_pre : mp_prog_home_poll;
    if (_st.home == undefined) { mp_prog_guarded("home", _fn); return; }
    mp_prog_run(_st, 6, "home", _fn);
}

// _own: her own event, replayed onto a world copy (mp_world_replay_own): the data only, she saw it happen when she bought it.
function mp_prog_on_home(_ev, _own = false) {
    if !mp_prog_home_ok(_ev) { return; }
    var _was = mp_prog_home_state(); // for the toast and the new look (MpHousing.gml)
    if (_ev.fx && FARM_EXPANDED != true) {
        expand_farm();
        if (CURRENT_LOCATION_ID == LocationId.Farm) { CAMERA.room_view_bound_width = room_width(); }
    }
    if (_ev.hu > DECOR.size_upgrade) { DECOR.apply_house_upgrade(GRIDS[LocationId.PlayerHome], _ev.hu); }
    if (_ev.uf) { DECOR.upper_floor = true; }
    if (_ev[$ "vr"] != undefined) { DECOR.variant = _ev.vr; } // the outside is drawn at the next room entry (Decor.gml:458)
    if (_ev[$ "wp"] != undefined) { DECOR.wallpapers = deserialize_wallpapers(_ev.wp); } // absent: a size-only event (_pre)
    if (_ev[$ "fl"] != undefined) { DECOR.floorings = deserialize_floorings(_ev.fl); }
    if !_own {
        var _dup = mp_prog_home_dupes(mp_progress_state().bought, _ev, mp_is_host());
        for (var _d = 0; _d < array_length(_dup); _d++) { mp_prog_home_refund(_dup[_d]); struct_remove(mp_progress_state().bought, _dup[_d]); }
    }
    if !_own { mp_housing_on_home(_was, _ev); } // toast, recipe scroll, wallpaper and flooring of the room you stand in
    mp_progress_state().home = json_stringify(mp_prog_home_state(!mp_progress_state().ready)); // same shape as the poll that compares it
}

// ---------------------------------------------------------------- snapshot (host build / joiner apply)

function mp_progress_snapshot_build(_snap) {
    try {
        var _st = mp_progress_state();
        // Her fact baseline after the copy is his world; his own lags behind it by what the game wrote without a hook until the
        // net scan (50 s to 5 min). The digest found that after every copy and asked for the next one (AP-45): he looks now.
        mp_prog_fact_want(_st, "copy");
        var _qs = mp_prog_quest_state();
        var _ts = {};
        var _dn = struct_get_names(_qs.done);
        for (var _i = 0; _i < array_length(_dn); _i++) {
            _ts[$ _dn[_i]] = QUEST_LOG.completion_timestamps.get(_dn[_i]);
        }
        var _mus = [];
        for (var _m = 0; _m < array_length(MUSEUM_PROGRESS); _m++) {
            if (MUSEUM_PROGRESS[_m] == true) { array_push(_mus, _m); }
        }
        var _seals = [];
        for (var _s = 0; _s < Seal.LEN; _s++) { array_push(_seals, SEAL_INVENTORIES[_s].serialize()); }
        var _npcs = [];
        for (var _n = 0; _n < NpcId.LEN; _n++) { array_push(_npcs, mp_prog_npc_data(_n)); }
        var _mail = undefined; // on its own: an error in it (a letter the game no longer knows) costs her the letters, not the whole part
        try { _mail = mp_prog_ship_letters(); } catch (_em) { mp_prog_err("snapshot_mail", _em); }
        _snap.progress = {
            ver:     1,
            gold:    ARI.gold - mp_prog_gold_debt(),
            renown:  ARI.renown,
            acks:    { g: mp_prog_copy(_st.num.g.hlast), r: mp_prog_copy(_st.num.r.hlast) },
            ep:      _st.sid, // this start of the host game (mp_prog_num_epoch)
            active:  _qs.active,
            done:    struct_get_names(_qs.done),
            done_ts: _ts,
            museum:  _mus,
            seals:   _seals,
            ftrap:   { r: FISH_TRAP_RARITY ?? "", t: FISH_TRAP_TIMESTAMP ?? -1 },
            boxes:   mp_collect_turn_in_boxes(),
            mail:    _mail, // undefined: she takes none, as from a host build without it (mp_prog_ship_letters_take)
            qleft:   mp_prog_qc_left_all(),
            npcs:    _npcs,
            unl:     mp_unl_snapshot(), // MpUnlocks.gml, undefined while the switch is off
            board:   (REQUEST_BOARD != undefined) ? REQUEST_BOARD.to_array() : undefined, // one board for both, like one farm (NewDay.gml:195 rolls it per save)
        };
    } catch (_e) { mp_prog_err("snapshot_build", _e); }
}

function mp_prog_snap_num(_k, _bal, _acks, _ep = undefined) {
    var _st = mp_progress_state();
    var _n = _st.num[$ _k];
    mp_prog_num_tick(_k); // as in mp_prog_on_num_balance
    mp_prog_num_epoch(_n, _ep);
    var _ack = _acks[$ _st.sid];
    if (_ack != undefined) { mp_prog_pend_ack(_n, _ack); } // no acknowledgement of hers yet: her deltas are still on their way, keep them
    mp_prog_num_client_set(_k, _bal + mp_prog_pend_sum(_n));
    _n.last = mp_prog_num_get(_k);
}

// Her own quests (running objects, finished ones with their time), taken out of the quest book before the host's copy replaces it.
function mp_prog_personal_quests_keep() {
    var _out = { active: [], done: [] };
    var _ks = QUEST_LOG.active.keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (mp_prog_personal_quest(_ks[_i])) { array_push(_out.active, { q: _ks[_i], aq: QUEST_LOG.active.get(_ks[_i]) }); }
    }
    var _ds = QUEST_LOG.completed.keys();
    for (var _j = 0; _j < array_length(_ds); _j++) {
        if (mp_prog_personal_quest(_ds[_j])) { array_push(_out.done, { q: _ds[_j], ts: QUEST_LOG.completion_timestamps.get(_ds[_j]) }); }
    }
    return _out;
}

function mp_prog_personal_quests_restore(_own) {
    for (var _i = 0; _i < array_length(_own.active); _i++) { QUEST_LOG.active.insert(_own.active[_i].q, _own.active[_i].aq); }
    for (var _j = 0; _j < array_length(_own.done); _j++) {
        QUEST_LOG.completed.insert(_own.done[_j].q);
        QUEST_LOG.completion_timestamps.insert(_own.done[_j].q, _own.done[_j].ts);
    }
}

function mp_prog_shared_board(_board) {
    var _out = List();
    for (var _i = 0; _i < array_length(_board); _i++) {
        if (!mp_prog_personal_quest(_board[_i])) { _out.push(_board[_i]); }
    }
    var _learning = MP_LEARNING_QUESTS;
    for (var _i = 0; _i < array_length(_learning); _i++) {
        var _q = _learning[_i];
        if (QUEST_LOG.active.contains_key(_q) || QUEST_LOG.completed.contains(_q)) { continue; }
        var _entry = REQUEST_BOARD_ENTRIES.get(_q);
        if ((_entry != undefined && requirements_pass(_entry.requirements))
            || (REQUEST_BOARD != undefined && REQUEST_BOARD.find_lazy(_q) != undefined)) { _out.push(_q); }
    }
    return _out;
}

function mp_progress_snapshot_apply(_snap) {
    var _p = _snap[$ "progress"];
    if (_p == undefined || mp_is_host()) { return; }
    var _st = mp_progress_state();
    try { mp_prog_snap_num("g", _p.gold, _p.acks.g, _p[$ "ep"]); } catch (_e1) { mp_prog_err("snap_gold", _e1); }
    try { mp_prog_snap_num("r", _p.renown, _p.acks.r, _p[$ "ep"]); } catch (_e2) { mp_prog_err("snap_renown", _e2); }
    try {
        mp_strip_turn_in_boxes(); // before start(): stale boxes would trip initialize_requirements_on_task asserts
        var _own = mp_prog_personal_quests_keep(); // each player's own quests survive application of the host's book
        QUEST_LOG.active.clear();
        QUEST_LOG.completed.clear();
        QUEST_LOG.completion_timestamps.clear();
        mp_prog_personal_quests_restore(_own); // right after the clears: a broken snapshot must not cost personal quests
        for (var _d = 0; _d < array_length(_p.done); _d++) {
            if (mp_prog_personal_quest(_p.done[_d])) { continue; }
            QUEST_LOG.completed.insert(_p.done[_d]);
            QUEST_LOG.completion_timestamps.insert(_p.done[_d], _p.done_ts[$ _p.done[_d]]);
        }
        var _an = struct_get_names(_p.active);
        for (var _a = 0; _a < array_length(_an); _a++) {
            if (mp_prog_personal_quest(_an[_a])) { continue; }
            try { QUEST_LOG.start(_an[_a], _p.active[$ _an[_a]]); }
            catch (_qe) { mp_prog_err("snap_quest_start", _qe); }
        }
        mp_prog_qc_apply_left(_p[$ "qleft"]);
        // her board was rolled on its own (NewDay.gml:195): take the host's; a host build without it leaves hers
        if (is_array(_p[$ "board"])) { REQUEST_BOARD = mp_prog_shared_board(_p.board); }
        for (var _b = 0; _b < array_length(_an); _b++) { mp_prog_board_drop(_an[_b]); }
        for (var _b = 0; _b < array_length(_p.done); _b++) { mp_prog_board_drop(_p.done[_b]); }
        mp_strip_turn_in_boxes();
        mp_reinsert_turn_in_boxes(_p.boxes);
    } catch (_e3) { mp_prog_err("snap_quests", _e3); }
    try {
        for (var _m = 0; _m < array_length(_p.museum); _m++) {
            if (MUSEUM_PROGRESS[_p.museum[_m]] != true) { register_item_to_museum(_p.museum[_m]); }
        }
        for (var _s = 0; _s < Seal.LEN; _s++) { SEAL_INVENTORIES[_s].deserialize(_p.seals[_s]); }
        if (is_struct(_p[$ "ftrap"])) { mp_prog_on_ftrap(_p.ftrap); }
    } catch (_e4) { mp_prog_err("snap_museum_seals", _e4); }
    try {
        mp_prog_snap_hearts(_p[$ "npcs"]);
    } catch (_e5) { mp_prog_err("snap_npcs", _e5); }
    var _unl = undefined;
    try { _unl = mp_unl_snapshot_apply(_p[$ "unl"]); } catch (_e7) { mp_prog_err("snap_unl", _e7); }

    try { mp_prog_ship_letters_take(_p[$ "mail"]); } catch (_e8) { mp_prog_err("snap_mail", _e8); }

    // rebuild baselines so nothing adopted here is echoed back. Museum baseline = host list only,
    // so donations the joiner already had are sent to the host on the next poll (union).
    global.__buildings = undefined;
    try {
        _st.quests = mp_prog_quest_state();
        var _hm = array_create(array_length(MUSEUM_PROGRESS), false);
        for (var _h = 0; _h < array_length(_p.museum); _h++) { _hm[_p.museum[_h]] = true; }
        _st.museum = _hm;
        _st.seals = mp_prog_seal_counts();
        _st.unl = _unl; // host keys only: her extras go out with the next poll (union)
        _st.tib = {};
        _st.tibb = {};
        _st.qc = {};   // her counters may have come with the copy: the next poll only sets the base
        _st.qcut = _st.qown; // for mp_owed_copy, when the new ground is there
        _st.qown = {};
        _st.fscan = undefined; // a scan under way compares with the old world
        _st.facts = mp_prog_fact_sigs().sigs;
        _st.animals = undefined;
        _st.ftrap = undefined;
        _st.astat = {};
        _st.manger = {};
        _st.home = undefined;
        _st.hs = undefined;
        mp_prog_dirty_clear(_st); // the apply's own start()/write() calls marked areas; the baselines above already hold them
        _st.fwant = undefined;
        _st.cal = CALENDAR.time; // the copy's day is not a day change
        mp_prog_fact_want(_st, "world", 180); // facts the load wrote natively after the baseline read
        mp_prog_sold_out();
        mp_prog_animal_poll();
    } catch (_e6) { mp_prog_err("snap_baseline", _e6); }
    _st.ready = true;
}

// ---------------------------------------------------------------- events + tick

function mp_progress_apply_event(_ev) {
    var _k = _ev[$ "k"];
    if (!is_string(_k) || string_copy(_k, 1, 2) != "p_") { return false; }
    var _st = mp_progress_state();
    if (mp_is_host()) { _st.ready = true; }
    if (!_st.ready) { return true; }
    try {
        if      (_k == "p_nd")  { mp_prog_on_num_delta(_ev); }
        else if (_k == "p_nb")  { mp_prog_on_num_balance(_ev); }
        else if (_k == "p_nc")  { mp_prog_on_num_short(_ev); }
        else if (_k == "p_qs")  { if (mp_prog_on_quest_start(_ev) == true) { mp_prog_quest_toast("quest_partner_start", _ev.q); } }
        else if (_k == "p_qg")  { if (mp_prog_on_quest_stage(_ev) == true) { mp_prog_quest_toast("quest_partner_step", _ev.q); } }
        else if (_k == "p_qd")  { if (mp_prog_on_quest_done(_ev) == true) { mp_prog_quest_toast("quest_partner_done", _ev.q); } }
        else if (_k == "p_qc")  { mp_prog_on_quest_count(_ev); }
        else if (_k == "p_ql")  { mp_prog_on_quest_loot(_ev); }
        else if (_k == "p_tib") { mp_prog_on_tib(_ev); }
        else if (_k == "p_tibd") { mp_prog_on_tibd(_ev); }
        else if (_k == "p_tibr") { mp_prog_on_tibr(_ev); }
        else if (_k == "p_mu")  { mp_prog_on_museum(_ev); }
        else if (_k == "p_sl")  { mp_prog_on_seal(_ev); }
        else if (_k == "p_ul")  { mp_unl_on(_ev); }
        else if (_k == "p_ft")  { mp_prog_on_ftrap(_ev); }
        else if (_k == "p_fc")  { mp_prog_on_facts(_ev); }
        else if (_k == "p_np")  { if (!mp_hearts_own()) { mp_prog_npc_apply(_ev, false); } } // a 5.5.8 partner keeps her own
        else if (_k == "p_an")  { mp_prog_on_animal_new(_ev); }
        else if (_k == "p_ag")  { mp_prog_on_animal_gone(_ev); }
        else if (_k == "p_as")  { mp_prog_on_animal_care(_ev); }
        else if (_k == "p_am")  { mp_prog_on_manger(_ev); }
        else if (_k == "p_hm")  { mp_prog_on_home(_ev); }
    } catch (_e) { mp_prog_err(_k, _e); }
    return true;
}

function mp_prog_guarded(_name, _fn) {
    var _t0 = get_timer();
    try { _fn(); } catch (_e) { mp_prog_err(_name, _e); }
    mp_job_done(_name, _t0);
}

// The 7 polls run once per MP_PROG_POLL_EVERY, each on its own tick (k-th seventh of the period), not all on one.
function mp_prog_poll_due(_st, _k) {
    var _pe = mp_ticks(MP_PROG_POLL_EVERY);
    return _st.tc % _pe == (_k * _pe) div 7;
}

function mp_progress_tick() {
    var _st = mp_progress_state();
    if (_st.role != mt_role()) {
        global.mp_prog = undefined;
        _st = mp_progress_state();
    }
    if (!instance_exists(obj_ari) || QUEST_LOG == undefined || NPCS == undefined
        || T2R == undefined || GRIDS == undefined) { return; }
    var _tp = get_timer();
    mp_hook_install(); // per object instance, see MpHooks.gml
    mp_prog_ftrap_install();
    mp_mreq_install();
    mp_chest_throw_install();
    mp_job_done("p_install", _tp);
    if (mp_is_host()) { _st.ready = true; }
    if (!_st.ready) {
        // Her save already holds the host's world: a house change before her copy is applied (menus open) goes out now, or the
        // copy's re-baseline (mp_progress_snapshot_apply) takes it as the host's state and it never leaves her.
        // Her gold too: the store takes it at once and the copy's balance would hand it back (mp_prog_snap_num).
        if (global.mp_world_adopted) {
            _st.tc += 1;
            var _bs = mp_prog_stalls(); // no animal poll yet that wraps them: an animal she sells now is known too (mp_prog_sales_take)
            for (var _i = 0; _i < array_length(_bs); _i++) { mp_hook_wrap_stable(_bs[_i].stable); }
            mp_prog_guarded("gold", function() { mp_prog_num_tick("g"); });
            mp_prog_home_tick(_st, true);
        }
        return;
    }
    _st.tc += 1;
    mp_prog_guarded("gold", function() { mp_prog_num_tick("g"); });
    mp_prog_guarded("renown", function() { mp_prog_num_tick("r"); });
    // Her rolled day (MpDay.gml:85) or own pass-out waits for the host world: its newborns, mangers and
    // facts are local guesses and must not reach the host. The snapshot apply re-baselines all polls.
    if (!mp_is_host() && (global.mp_resync_wait > 0 || (global.mp_host_cal != undefined && CALENDAR.time > global.mp_host_cal))) {
        mp_prog_home_tick(_st); // her house is not a local guess: a purchase now must reach the host
        mp_prog_fact_abort(_st);
        mp_prog_dirty_clear(_st);
        return;
    }
    // Each poll runs when it is due (the net) or when a game hook marked its area (MpHooks.gml).
    _tp = get_timer();
    mp_prog_home_scalars(_st);
    mp_job_done("p_home_sc", _tp);
    mp_prog_run(_st, 0, "quests", mp_prog_quest_poll);
    mp_prog_run(_st, 1, "boxes", mp_prog_tib_poll);
    mp_prog_run(_st, 2, "museum", mp_prog_museum_poll);
    mp_prog_run(_st, 2, "unlocks", mp_unl_poll); // a few thousand reads: shares the museum's slot
    mp_prog_run(_st, 3, "seals", mp_prog_seal_poll);
    mp_prog_run(_st, 3, "ftrap", mp_prog_ftrap_poll); // cheap string compare: shares the seals' slot
    // Without the NPC hooks (older MOMI) the NPC poll alone runs every MP_HOOK_NPC_NET frames.
    mp_prog_run(_st, 4, "npcs", mp_prog_npc_poll, !mp_hook_npc_ok() && _st.tc % mp_ticks(MP_HOOK_NPC_NET) == 0);
    mp_prog_run(_st, 5, "animals", mp_prog_animal_poll);
    mp_prog_run(_st, 6, "home", mp_prog_home_poll);
    if (array_length(struct_get_names(_st.dfacts)) > 0) { // variable_struct_names_count does not exist in this engine
        var _s1 = global.mp_ev_seq;
        mp_prog_guarded("facts_fast", mp_prog_fact_fast);
        mp_prog_ev_probe(_s1, "ev_hook_facts");
    }
    var _s0 = global.mp_ev_seq;
    if (_st.fscan != undefined) { mp_prog_guarded("facts", mp_prog_fact_step); mp_prog_ev_probe(_s0, "ev_net_facts"); return; }
    // The full read of the world's facts (one native call, about 12 ms) is the net for facts written natively, which T2R.write does not
    // see. It starts when something that writes natively just ended (conversation, scene, new day, world copy) or, rarely, by itself
    // at a calm moment (MpHooks.gml mp_prog_fact_plan).
    _tp = get_timer();
    var _w = mp_prog_fact_plan(_st);
    mp_job_done("p_fact_plan", _tp);
    if (_w != undefined && mp_heavy_try()) {
        _st.fwant = undefined;
        _st.fgo = _w.why;
        mp_prog_guarded("facts", mp_prog_fact_begin);
    }
}
