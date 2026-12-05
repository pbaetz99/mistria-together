// Marriage between the two players: Ask Out, a proposal with the engagement ring, a wedding day picked in the
// game's calendar, and a short ceremony of our own. Docs: docs/PLAN-MARRY.md.
// - The bond is ours alone: global.mp_bond, kept in the mod's own per-save file (MpMenu.gml, deulo_mp_modsave_data).
//   It never touches ARI.wedding_date, <npc>_status or the wedding scene: a save loaded without the mod would
//   marry Juniper (AriUtils.gml:85-87, Mist.gml:1012-1016).
// - Both games hold the same bond. Every change carries a counter "v" (one more than the old one). A change
//   applies once, only when its v is higher (mp_bond_apply). The counter also rides in out.json (mb, mwd, mv), so a
//   game that missed an event takes the higher one from the partner (mp_mar_reconcile).
// - Questions and answers are events without the "p_" prefix (mpq, mpr, mpb), so they also work before the first
//   snapshot, like gifts and kisses (MpPartner.gml). A question that finds no quiet moment, or no answer, counts as No.

#macro MP_MAR_REACH        96     // px: the ceremony starts when the partners stand this close
#macro MP_MAR_SEEN_FRAMES  600    // how long a question may wait for a quiet moment here (as MP_SCENE_GO_FRAMES)
#macro MP_MAR_ASK_FRAMES   3600   // how long the asker waits for an answer
#macro MP_MAR_POLL_FRAMES  30     // calendar, scroll, ceremony and greeting are checked this often
#macro MP_MAR_NPC_MS       500    // ARI.fiance()/spouse() loop over all villagers: ask at most twice a second
#macro MP_MAR_TOAST_FRAMES 240

function mp_bond_new() { return { b: "none", wd: -1, v: 0, sc: false }; }

function mp_mar_new() {
    return {
        out: undefined,   // our open question: { q, f }
        inq: undefined,   // the partner's question: { q, from, f, shown }
        cal: false,       // calendar still to open after a Yes
        wed: undefined,   // ceremony: { f, me, they }
        cool: -1,         // day of the last ceremony try (No or timeout): the next one is tomorrow
        wtoast: -1,       // day the wedding-day toast was shown
        greet: -1,        // day of the morning greeting
        poll: 0,
        npc_t: -100000, npc_taken: false,
    };
}

global.mp_bond = mp_bond_new();
global.mp_mar  = mp_mar_new();

// ---------------------------------------------------------------- small helpers

function mp_mar_fc() { return __deulo_multiplayer_runtime().fc; }

function mp_mar_day_of(_t) { return real(_t) div real(days(1)); }

function mp_mar_pid() {
    var _p = global.mp_partner;
    return (_p == undefined) ? undefined : string(_p.player_id);
}

function mp_mar_toast(_key, _args) {
    if ANCHOR.get_menu(Menu.InfoToasts) == undefined { return; }
    create_notification(ANCHOR.wrap_for_local(deulo_mp_tr(_key, _args)), MP_MAR_TOAST_FRAMES);
}

// A villager who is engaged or married to us blocks the bond; dating villagers do not (nothing is cancelled).
function mp_mar_npc_taken() {
    var _m = global.mp_mar;
    if current_time - _m.npc_t > MP_MAR_NPC_MS {
        _m.npc_t = current_time;
        _m.npc_taken = (ARI.fiance() != undefined || ARI.spouse() != undefined);
    }
    return _m.npc_taken;
}

// No scene, menu, popup or end-of-day screen, and the player stands free (hud_should_show: Ari/anchor_utils.gml:174).
function mp_mar_idle() {
    return instance_exists(obj_ari) && !mp_world_is_busy() && hud_should_show()
        && obj_ari.fsm.current_state_id() == PlayerState.Default
        && ANCHOR.get_menu(Menu.Popup) == undefined && ANCHOR.get_menu(Menu.Calendar) == undefined
        && ANCHOR.get_menu(Menu.Settings) == undefined;
}

function mp_mar_near() {
    var _pid = mp_mar_pid();
    var _g = (_pid == undefined) ? undefined : mp_find_ghost(_pid);
    return _g != undefined && _g.visible && point_distance(_g.x, _g.y, obj_ari.x, obj_ari.y) <= MP_MAR_REACH;
}

// ---------------------------------------------------------------- the bond

// Applies a bond once, when its counter is higher. Returns true when it changed. Shows the matching toast.
function mp_bond_apply(_b, _wd, _v) {
    if !array_contains(["none", "dating", "engaged", "married"], _b) || !is_real(_v) { return false; }
    var _o = global.mp_bond;
    if _v <= _o.v { return false; }
    var _day = is_real(_wd) ? _wd : -1;
    global.mp_bond = { b: _b, wd: _day, v: _v, sc: _o.sc };
    var _n = deulo_mp_partner_name();
    if _b == "dating" { mp_mar_toast("dating_now", [_n]); }
    if _b == "engaged" && _day >= 0 { mp_mar_toast("wedding_on", [localize_date(days(_day), false)]); }
    if _b == "married" { mp_mar_toast("married_now", [_n]); }
    return true;
}

// The partner's out.json carries mb/mwd/mv; a higher counter wins (a missed event, or a save loaded from before).
function mp_mar_reconcile() {
    var _p = global.mp_partner;
    if _p == undefined || !is_real(_p[$ "mv"]) { return; }
    mp_bond_apply(_p[$ "mb"], _p[$ "mwd"], _p.mv);
}

function mp_bond_text() {
    var _b = global.mp_bond;
    var _n = deulo_mp_partner_name();
    if _b.b == "dating"  { return deulo_mp_tr("bond_dating", [_n]); }
    if _b.b == "engaged" { return deulo_mp_tr("bond_engaged", [_n, localize_date(days(max(_b.wd, 0)), false)]); }
    if _b.b == "married" { return deulo_mp_tr("bond_married", [_n]); }
    return deulo_mp_str("bond_none");
}

// Per-save file (MpMenu.gml): written only once there is something to remember, so solo saves get no new data.
function mp_bond_save() {
    var _b = global.mp_bond;
    if _b.v <= 0 && !_b.sc { return undefined; }
    return { b: _b.b, wd: _b.wd, v: _b.v, sc: _b.sc };
}

// Also resets: a save without the file starts from "not together", whatever the last save left behind.
function mp_bond_load(_data) {
    var _s = is_struct(_data) ? _data[$ "bond"] : undefined;
    var _n = mp_bond_new();
    if is_struct(_s) && array_contains(["none", "dating", "engaged", "married"], _s[$ "b"]) && is_real(_s[$ "v"]) {
        _n = { b: _s.b, wd: is_real(_s[$ "wd"]) ? _s.wd : -1, v: _s.v, sc: _s[$ "sc"] == true };
    }
    global.mp_bond = _n;
    global.mp_mar = mp_mar_new();
}

// ---------------------------------------------------------------- prompts on the partner

function mp_marriage_can_ask_out(_g) {
    return _g.visible && ari_can_talk() && mp_partner_awake() && ARI.held_item() == undefined
        && global.mp_bond.b == "none" && global.mp_mar.out == undefined && !mp_mar_npc_taken();
}

function mp_marriage_can_propose(_g) {
    var _it = ARI.held_item();
    return _g.visible && ari_can_talk() && mp_partner_awake() && _it != undefined && _it.item_id == ItemId.EngagementRing
        && global.mp_bond.b == "dating" && global.mp_mar.out == undefined && !mp_mar_npc_taken();
}

function mp_mar_ask(_q, _g) {
    global.mp_mar.out = { q: _q, f: mp_mar_fc() };
    mp_emit_event({ k: "mpq", q: _q, to: _g.mp_player_id, from: string(ARI.name) });
    _g.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
}

function mp_marriage_ask_out(_g) { mp_mar_ask("a", _g); }
function mp_marriage_propose(_g) { mp_mar_ask("p", _g); }

// ---------------------------------------------------------------- answering

// Would a Yes to _q still be valid right now?
function mp_mar_fits(_q) {
    var _b = global.mp_bond;
    if _q == "a" { return _b.b == "none" && !mp_mar_npc_taken(); }
    if _q == "p" { return _b.b == "dating" && !mp_mar_npc_taken(); }
    return _b.b == "engaged" && _b.wd >= 0 && mp_mar_day_of(CALENDAR.time) >= _b.wd;
}

// A button of the question window (Back = No, Interact = Yes), or an automatic No.
function mp_mar_answer(_q, _y) {
    var _m = global.mp_mar;
    _m.inq = undefined;
    var _ev = { k: "mpr", to: mp_mar_pid(), q: _q, y: false };
    if _y && mp_mar_fits(_q) {
        _ev.y = true;
        if _q == "a" {
            _ev.nb = "dating"; _ev.nwd = -1; _ev.nv = global.mp_bond.v + 1;
            mp_bond_apply(_ev.nb, _ev.nwd, _ev.nv);
        }
        if _q == "w" && _m.wed != undefined { _m.wed.me = true; }
    } else if _q == "w" && _m.wed != undefined {
        _m.wed.me = false;
    }
    if _ev.to != undefined { mp_emit_event(_ev); }
    if _q == "w" { mp_mar_check_wed(); }
}

function mp_mar_show(_q) {
    _q.shown = true;
    var _wed = (_q.q == "w");
    var _key = _wed ? "vow_q" : ((_q.q == "a") ? "ask_out_q" : "propose_q");
    try {
        var _p = popup_creator(ANCHOR.wrap_for_local(deulo_mp_tr(_key, [_q.from])));
        _p.create_button(_wed ? "misc_local/mp_vow_no"  : "misc_local/no",  mp_mar_answer, [_q.q, false]);
        _p.create_button(_wed ? "misc_local/mp_vow_yes" : "misc_local/yes", mp_mar_answer, [_q.q, true]);
        _p.spawn();
        _q.pop = _p;
    } catch (_e) {
        show_debug_message("[MOMI-MP] marriage question failed: " + string(_e));
        mp_mar_answer(_q.q, false);
    }
}

function mp_mar_inq_tick() {
    var _m = global.mp_mar;
    var _q = _m.inq;
    var _age = mp_mar_fc() - _q.f;
    if _q[$ "shown"] == true {
        // A button answers in the same call that closes the window (and clears inq). A window that is closed
        // without it (Back, a click beside it, a scene) would leave the partner waiting: that is a No.
        if _q[$ "pop"] != undefined && _q.pop[$ "close_requested"] == true { mp_mar_answer(_q.q, false); }
        else if _age > MP_MAR_ASK_FRAMES + MP_MAR_SEEN_FRAMES { _m.inq = undefined; }
    } else if mp_mar_idle() {
        mp_mar_show(_q);
    } else if _age > MP_MAR_SEEN_FRAMES {
        mp_mar_answer(_q.q, false);
    }
}

// ---------------------------------------------------------------- wedding day (calendar)

// The game's own filter, with the proposal date set to today just for the call (AriUtils.gml:616 reads it).
function mp_mar_date_ok(_t) {
    var _keep = ARI.proposal_date;
    ARI.proposal_date = CALENDAR.time;
    var _ok = false;
    try { _ok = date_eligible_for_wedding(_t); } catch (_e) { show_debug_message("[MOMI-MP] date filter failed: " + string(_e)); }
    ARI.proposal_date = _keep;
    return _ok;
}

function mp_mar_open_calendar() {
    var _t = CALENDAR.time + days(5);
    for (var _i = 0; _i < 60 && !mp_mar_date_ok(_t); _i++) { _t += days(1); }
    spawn_calendar_ui(_t)
        .with_filter(mp_mar_date_ok)
        .with_today(CALENDAR.time)
        .with_banner("misc_local/select_your_wedding_day")
        .enable_selection(function(_ui) {
            var _p = popup_creator("misc_local/confirmation",
                ANCHOR.wrap_for_local(format(local_get("misc_local/wedding_date_confirmation"), localize_date(_ui.time, false))));
            _p.create_button("misc_local/no");
            _p.create_button("misc_local/yes", mp_mar_set_date, [_ui]);
            _p.spawn();
        })
        .build();
}

// The ring is spent only now, once the day is chosen; the recipe locks again as in the game (AriUtils.gml:641-642).
function mp_mar_set_date(_ui) {
    var _day = mp_mar_day_of(_ui.time);
    _ui.close();
    if global.mp_bond.b != "dating" || ARI.inventory.item_id_quantity(ItemId.EngagementRing) < 1 { return; }
    ARI.inventory.remove(ItemId.EngagementRing, 1);
    ARI.recipe_unlocks[ItemId.EngagementRing] = false;
    var _v = global.mp_bond.v + 1;
    mp_bond_apply("engaged", _day, _v);
    var _pid = mp_mar_pid();
    if _pid != undefined { mp_emit_event({ k: "mpb", to: _pid, b: "engaged", wd: _day, v: _v }); }
}

// ---------------------------------------------------------------- ceremony and married life

// The ceremony ended (No, timeout) while our "I do" window is still open: take it away, an answer would go nowhere.
function mp_mar_drop_vow_window() {
    var _m = global.mp_mar;
    var _i = _m.inq;
    if _i == undefined || _i.q != "w" { return; }
    _m.inq = undefined;
    var _p = _i[$ "pop"];
    if _p != undefined && _p[$ "close_requested"] != true { _p.close(); }
}

function mp_mar_check_wed() {
    var _m = global.mp_mar;
    var _w = _m.wed;
    if _w == undefined { return; }
    if _w.me == false || _w.they == false {
        if _w.they == false { mp_mar_toast("not_ready", [deulo_mp_partner_name()]); }
        _m.wed = undefined;
        _m.cool = mp_mar_day_of(CALENDAR.time);
        mp_mar_drop_vow_window();
    } else if _w.me == true && _w.they == true {
        _m.wed = undefined;
        mp_bond_apply("married", global.mp_bond.wd, global.mp_bond.v + 1); // both count v+1; a difference heals by reconcile
        var _pid = mp_mar_pid();
        if _pid != undefined && instance_exists(obj_ari) { mp_partner_kiss_or_heart(_pid); }
    }
}

// The host starts it; the guest's window comes from the question (mp_marriage_on_event).
function mp_mar_ceremony_tick(_day) {
    var _b = global.mp_bond;
    var _m = global.mp_mar;
    if _m.wed != undefined {
        if mp_mar_fc() - _m.wed.f > MP_MAR_ASK_FRAMES { _m.wed = undefined; _m.cool = _day; mp_mar_drop_vow_window(); }
        return;
    }
    if _b.b != "engaged" || _b.wd < 0 || _day < _b.wd { return; }
    if _m.wtoast != _day {
        _m.wtoast = _day;
        mp_mar_toast("wedding_today", [deulo_mp_partner_name()]);
    }
    if !mp_is_host() || _m.cool == _day || _m.inq != undefined || !mp_partner_awake() || !mp_mar_idle() || !mp_mar_near() { return; }
    _m.wed = { f: mp_mar_fc(), me: undefined, they: undefined };
    _m.inq = { q: "w", from: deulo_mp_partner_name(), f: mp_mar_fc() };
    mp_emit_event({ k: "mpq", q: "w", to: mp_mar_pid(), from: string(ARI.name) });
}

// Each player gets the recipe scroll once per save, from the first moment the bond is "dating" or more.
// Not when the recipe is already known or a scroll is in the bag (a villager's scene gave it).
function mp_mar_scroll_tick() {
    var _b = global.mp_bond;
    if _b.b == "none" || _b.sc || !mp_mar_idle() { return; }
    global.mp_bond.sc = true;
    if ari_has_recipe_anywhere(ItemId.EngagementRing) || ARI.inventory.item_id_quantity(ItemId.EngagementRingRecipeScroll) > 0 { return; }
    ARI.give_item(ItemId.EngagementRingRecipeScroll, 1);
}

// Called with the sync tick (MpBoot.gml), only while a role is on.
function mp_marriage_tick() {
    if !instance_exists(obj_ari) { return; }
    var _m = global.mp_mar;
    var _fc = mp_mar_fc();
    mp_mar_reconcile();
    if _m.out != undefined && _fc - _m.out.f > MP_MAR_ASK_FRAMES {
        _m.out = undefined;
        mp_mar_toast("no_answer", [deulo_mp_partner_name()]);
    }
    if _m.inq != undefined { mp_mar_inq_tick(); }
    if _fc - _m.poll < MP_MAR_POLL_FRAMES { return; }
    _m.poll = _fc;
    if _m.cal && mp_mar_idle() {
        _m.cal = false;
        mp_mar_open_calendar();
    }
    mp_mar_scroll_tick();
    var _day = mp_mar_day_of(CALENDAR.time);
    mp_mar_ceremony_tick(_day);
    if global.mp_bond.b == "married" && _m.greet != _day && mp_partner_awake() && mp_mar_idle() {
        _m.greet = _day;
        mp_mar_toast("morning_greet", [deulo_mp_partner_name()]);
        obj_ari.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
    }
}

// ---------------------------------------------------------------- events

// true when _ev was a marriage event (handled or not meant for us).
function mp_marriage_on_event(_ev, _pid) {
    if _ev.k != "mpq" && _ev.k != "mpr" && _ev.k != "mpb" { return false; }
    if _ev[$ "to"] != mp_client_id() { return true; }
    var _m = global.mp_mar;
    var _q = _ev[$ "q"];
    try {
        if _ev.k == "mpb" {
            mp_bond_apply(_ev[$ "b"], _ev[$ "wd"], _ev[$ "v"]);
        } else if !array_contains(["a", "p", "w"], _q) {
            return true;
        } else if _ev.k == "mpq" {
            var _busy = _m.inq != undefined || (_q != "w" && _m.out != undefined);
            if _busy || !mp_mar_fits(_q) {
                mp_emit_event({ k: "mpr", to: string(_pid), q: _q, y: false });
            } else {
                if _q == "w" { _m.wed = { f: mp_mar_fc(), me: undefined, they: undefined }; }
                _m.inq = { q: _q, from: string(_ev[$ "from"] ?? deulo_mp_partner_name()), f: mp_mar_fc() };
            }
        } else if _q == "w" {
            if _m.wed != undefined { _m.wed.they = (_ev[$ "y"] == true); mp_mar_check_wed(); }
        } else if _m.out != undefined && _m.out.q == _q {
            _m.out = undefined;
            if _ev[$ "y"] == true {
                mp_bond_apply(_ev[$ "nb"], _ev[$ "nwd"], _ev[$ "nv"]);
                if _q == "p" { _m.cal = true; }
            } else {
                mp_mar_toast("not_ready", [deulo_mp_partner_name()]);
            }
        }
    } catch (_e) {
        show_debug_message("[MOMI-MP] marriage event " + _ev.k + " failed: " + string(_e));
    }
    return true;
}
