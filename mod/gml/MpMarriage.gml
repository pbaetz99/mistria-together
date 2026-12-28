// Marriage between the two players: Ask Out, a proposal with the engagement ring, a wedding day picked in the
// game's calendar, and a short ceremony of our own (MpMarriageShow.gml). Docs: docs/PLAN-MARRY.md.
// - The bond is ours alone: a record in global.mp_bonds, kept in the mod's own per-save file (MpMenu.gml,
//   mt_modsave_data). It never writes <npc>_status. The wedding day runs the game's own wedding scene with the partner as the
//   spouse (AP-33, MpWeddingScene.gml: ARI.wedding_date only while engaged in a session, so a save played alone weds nobody);
//   the short ceremony below stays as the fallback.
// - A record belongs to one partner: the partner's character name (pn) and the host's save id (wid). Only the
//   record that matches the partner we are connected to is active (global.mp_bond); any other stays untouched.
// - Both games hold the same bond. Every change carries a counter "v" (one more than the old one). A change
//   applies once, only when its v is higher (mp_bond_apply). A married record takes only a divorce ("none", AP-13): the host
//   decides it (mp_divorce_player_do), so it happens once and lands on both sides through the counter.
//   The counter also rides in out.json (mb, mwd, mv, with mpn and wid), so a game that missed an event takes the
//   higher one from the partner (mp_mar_reconcile).
// - Questions and answers are events without the "p_" prefix (mpq, mpr, mpb, mps), so they also work before the
//   first snapshot, like gifts and kisses (MpPartner.gml). A question that finds no quiet moment is answered
//   "busy", one that finds no answer times out; neither counts as a No.

#macro MP_MAR_REACH        96     // px: the ceremony starts when the partners stand this close
#macro MP_MAR_SEEN_FRAMES  600    // how long a question may wait for a quiet moment here (as MP_SCENE_GO_FRAMES)
#macro MP_MAR_ASK_FRAMES   3600   // how long the asker waits for an answer
#macro MP_MAR_RETRY_FRAMES 5400   // after a timeout or "busy" the ceremony is asked again, the same day, after this
#macro MP_MAR_POLL_FRAMES  30     // calendar, scroll, ceremony and greeting are checked this often
#macro MP_MAR_NPC_MS       500    // ARI.fiance()/spouse() loop over all villagers: ask at most twice a second
#macro MP_MAR_TOAST_FRAMES 240

// gd: day our daily gift last went out (this session only), gr: day the partner's came in, only from older files (mp_gift_day, MpPartner.gml).
function mp_bond_new() { return { pn: "", wid: "", b: "none", wd: -1, v: 0, sc: false, gd: -1, gr: -1 }; }

function mp_mar_new() {
    return {
        out: undefined,   // our open question: { q, f }
        inq: undefined,   // the partner's question: { q, from, f, shown, pop }
        cal: false,       // calendar still to open after a Yes
        wed: undefined,   // ceremony agreement: { f, me, they }
        show: undefined,  // the ceremony itself (MpMarriageShow.gml)
        sready: -1,       // frame the partner reported "ready" for the ceremony kiss
        cool: -1,         // day of the last explicit No to the ceremony: the next try is tomorrow
        retry: -1,        // frame before which a ceremony that timed out or met a busy partner is not asked again
        wtoast: -1,       // day the wedding-day toast was shown
        greet: -1,        // day of the morning greeting
        gift_at: 0,       // when our daily gift last went out (mp_mar_gift_tick)
        poll: 0,
        npc_t: -100000, npc_taken: false,
    };
}

global.mp_bonds = [];                 // every bond this save holds, one record per partner (pn + wid)
global.mp_bond  = mp_bond_new();      // the record for the partner we are connected to (or an empty one)
global.mp_mar  = mp_mar_new();

// ---------------------------------------------------------------- small helpers

function mp_mar_fc() { return __mt_runtime().fc; }

function mp_mar_day_of(_t) { return real(_t) div real(days(1)); }

function mp_mar_pid() {
    var _p = global.mp_partner;
    return (_p == undefined) ? undefined : string(_p.player_id);
}

function mp_mar_toast(_key, _args) {
    if ANCHOR.get_menu(Menu.InfoToasts) == undefined { return; }
    create_notification(ANCHOR.wrap_for_local(mt_tr(_key, _args)), MP_MAR_TOAST_FRAMES);
}

// A villager who is engaged or married to us blocks the bond; dating villagers do not (nothing is cancelled).
function mp_mar_npc_taken() {
    var _m = global.mp_mar;
    if current_time() - _m.npc_t > MP_MAR_NPC_MS {
        _m.npc_t = current_time();
        _m.npc_taken = (ARI.fiance() != undefined || ARI.spouse() != undefined);
    }
    return _m.npc_taken;
}

// No scene, menu, popup or end-of-day screen, and the player stands free (hud_should_show: Ari/anchor_utils.gml:174).
function mp_mar_idle(_mine_ok = false) {
    return instance_exists(obj_ari) && !mp_world_is_busy(_mine_ok) && hud_should_show()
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

// The host's save id: the world both players share. The guest takes it from the host's out.json (wid).
function mp_world_id() {
    if mp_is_host() {
        try { return instance_exists(Game) ? string(Game.unique_identifier) : ""; } catch (_e) { return ""; }
    }
    var _p = global.mp_partner;
    return (is_struct(_p) && _p[$ "whost"] == true && is_string(_p[$ "wid"])) ? _p.wid : "";
}

function mp_bond_stored(_r) {
    var _l = global.mp_bonds;
    for (var _i = 0; _i < array_length(_l); _i++) { if _l[_i] == _r { return true; } }
    return false;
}

// Makes the record for the partner we are connected to the active one (an empty record when there is none yet;
// it is stored with its first change). A record of another partner or farm is never touched. false while the
// partner's name or the host's save id is not known yet.
function mp_bond_ready() {
    var _p = global.mp_partner;
    var _n = is_struct(_p) ? _p[$ "name"] : undefined;
    var _w = mp_world_id();
    if !is_string(_n) || _n == "" || _w == "" { return false; }
    var _o = global.mp_bond;
    if _o.pn == _n && _o.wid == _w { return true; }
    var _l = global.mp_bonds;
    for (var _i = 0; _i < array_length(_l); _i++) {
        if _l[_i].pn == _n && _l[_i].wid == _w { global.mp_bond = _l[_i]; return true; }
    }
    var _new = mp_bond_new();
    _new.pn = _n; _new.wid = _w;
    global.mp_bond = _new;
    return true;
}

function mp_bond_married() { return mp_bond_ready() && global.mp_bond.b == "married"; }

// Applies a bond once, when its counter is higher; a married record takes no change. Returns true when it changed.
// _quiet: no toast (the ceremony shows "married" itself, MpMarriageShow.gml).
function mp_bond_apply(_b, _wd, _v, _quiet) {
    if !array_contains(["none", "dating", "engaged", "married"], _b) || !is_real(_v) || !mp_bond_ready() { return false; }
    var _o = global.mp_bond;
    if _v <= _o.v { return false; }
    // Married stays married, but its counter follows: below hers, his divorce was no news to her, and her state then married him again (lab 11, 16.12.2026).
    if _o.b == "married" && _b != "none" { _o.v = _v; return false; }
    mp_bond_set(_o, _b, _wd, _v, _quiet);
    return true;
}

// Writes a checked change into record _o (the active one, or the stored one of an absent partner: mp_divorce_player_do).
function mp_bond_set(_o, _b, _wd, _v, _quiet) {
    var _day = is_real(_wd) ? _wd : -1;
    var _was = _o.b;
    _o.b = _b; _o.wd = _day; _o.v = _v;
    if !mp_bond_stored(_o) { array_push(global.mp_bonds, _o); }
    var _end = _b == "none" && (_was == "married" || _was == "engaged");
    if _end { // divorced or engagement ended: no ceremony left running, and the ring scroll comes again with the next dating
        _o.sc = false;
        mp_mar_show_end(true);
    }
    if _quiet == true { return; }
    var _n = (_o.pn != "") ? _o.pn : mt_partner_name();
    if _end { mp_mar_toast((_was == "married") ? "divorced_now" : "unengaged_now", [_n]); }
    if _b == "dating" { mp_mar_toast("dating_now", [_n]); }
    if _b == "engaged" && _day >= 0 { mp_mar_toast("wedding_on", [localize_date(days(_day), false)]); }
    if _b == "married" { mp_mar_toast("married_now", [_n]); }
}

// The partner's out.json carries mb/mwd/mv; a higher counter wins (a missed event, or a save loaded from before).
// Only a bond the partner holds with us (mpn) in this farm (wid) counts; any other is ignored.
function mp_mar_reconcile() {
    var _p = global.mp_partner;
    if !is_struct(_p) || !is_real(_p[$ "mv"]) || !mp_bond_ready() { return; }
    if _p[$ "mpn"] != string(ARI.name) || _p[$ "wid"] != global.mp_bond.wid { return; }
    mp_bond_apply(_p[$ "mb"], _p[$ "mwd"], _p.mv);
}

// For out.json (MpManager.gml): our bond with the partner, and whose bond and which farm it is.
function mp_bond_publish(_s) {
    var _o = global.mp_bond;
    _s.mb = _o.b; _s.mwd = _o.wd; _s.mv = _o.v; _s.mpn = _o.pn; _s.wid = mp_world_id();
    if _o.b == "married" { _s.mgd = mp_gift_day(); } // the partner's daily gift is in our bag
    mp_rom_publish(_s); // our romances with villagers (rs) and the farm's rule hearts (hrt), MpRomance.gml
    mt_kids_publish(_s); // the farm's children (kd), ours with a villager (kv), MpChildren.gml
}

// Connected: the active record. Not connected: the one bond this save holds, so the menu never claims
// "Not together" for a married pair whose partner is just away.
function mp_bond_shown() {
    if mp_bond_ready() || array_length(global.mp_bonds) != 1 { return global.mp_bond; }
    return global.mp_bonds[0];
}

function mp_bond_text() {
    var _b = mp_bond_shown();
    var _n = (_b.pn != "") ? _b.pn : mt_partner_name();
    if _b.b == "dating"  { return mt_tr("bond_dating", [_n]); }
    if _b.b == "engaged" { return mt_tr("bond_engaged", [_n, localize_date(days(max(_b.wd, 0)), false)]); }
    if _b.b == "married" { return mt_tr("bond_married", [_n]); }
    return mt_str("bond_none");
}

// Per-save file (MpMenu.gml): written only once there is something to remember, so solo saves get no new data.
function mp_bond_save() {
    var _out = [];
    var _l = global.mp_bonds;
    for (var _i = 0; _i < array_length(_l); _i++) {
        var _r = _l[_i];
        if _r.v > 0 || _r.sc { array_push(_out, { pn: _r.pn, wid: _r.wid, b: _r.b, wd: _r.wd, v: _r.v, sc: _r.sc, gr: _r[$ "gr"] ?? -1 }); }
    }
    return array_length(_out) > 0 ? _out : undefined;
}

// Also resets: a save without the file starts from "not together", whatever the last save left behind.
// A ceremony still running ends first, so its fade, freeze and music are given back.
function mp_bond_load(_data) {
    mp_rom_load(_data); // the romance's farm value and migration marker come with the same sidecar (MpRomance.gml)
    mt_kids_load(_data); // the farm's children too (MpChildren.gml)
    mp_mar_show_end(true);
    var _list = [];
    var _src = is_struct(_data) ? _data[$ "bonds"] : undefined;
    for (var _i = 0; is_array(_src) && _i < array_length(_src); _i++) {
        var _s = _src[_i];
        if !is_struct(_s) || !is_string(_s[$ "pn"]) || _s.pn == "" || !is_string(_s[$ "wid"]) || _s.wid == "" { continue; }
        if !array_contains(["none", "dating", "engaged", "married"], _s[$ "b"]) || !is_real(_s[$ "v"]) { continue; }
        var _dup = false;
        for (var _j = 0; _j < array_length(_list); _j++) { if _list[_j].pn == _s.pn && _list[_j].wid == _s.wid { _dup = true; } }
        if _dup { continue; }
        array_push(_list, { pn: _s.pn, wid: _s.wid, b: _s.b, wd: is_real(_s[$ "wd"]) ? _s.wd : -1, v: _s.v,
                            sc: _s[$ "sc"] == true, gd: -1, gr: is_real(_s[$ "gr"]) ? _s.gr : -1 });
    }
    global.mp_bonds = _list;
    global.mp_bond = mp_bond_new();
    global.mp_mar = mp_mar_new();
}

// ---------------------------------------------------------------- either-or with a villager marriage (AP-13)

// The partner is engaged or married to a villager (her romances, MpRomance.gml): no question to her (her own game says no too).
function mp_mar_other_taken() {
    if !mp_hearts_own() { return false; } // shared romance: her villager is ours too (mp_mar_npc_taken)
    var _o = mp_rom_other();
    var _ks = struct_get_names(_o);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if _o[$ _ks[_i]] == "fiance" || _o[$ _ks[_i]] == "spouse" { return true; }
    }
    return false;
}

// We are engaged or married to the partner: no villager proposal and no villager wedding (MpRomance.gml mp_rom_npc_call, mp_rom_veto).
function mp_mar_bonded() {
    var _b = mp_bond_shown();
    return _b.b == "engaged" || _b.b == "married";
}

// ---------------------------------------------------------------- prompts on the partner

function mp_marriage_can_ask_out(_g) {
    return _g.visible && ari_can_talk() && mp_partner_awake() && ARI.held_item() == undefined && mp_bond_ready()
        && global.mp_bond.b == "none" && global.mp_mar.out == undefined && !mp_mar_npc_taken() && !mp_mar_other_taken();
}

function mp_marriage_can_propose(_g) {
    var _it = ARI.held_item();
    return _g.visible && ari_can_talk() && mp_partner_awake() && _it != undefined && _it.item_id == ItemId.EngagementRing
        && mp_bond_ready() && global.mp_bond.b == "dating" && global.mp_mar.out == undefined && !mp_mar_npc_taken()
        && !mp_mar_other_taken();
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
    if !mp_bond_ready() { return false; }
    var _b = global.mp_bond;
    if _q == "a" { return _b.b == "none" && !mp_mar_npc_taken(); }
    if _q == "p" { return _b.b == "dating" && !mp_mar_npc_taken(); }
    return _b.b == "engaged" && _b.wd >= 0 && mp_mar_day_of(CALENDAR.time) >= _b.wd;
}

// A button of the question window (Back = No, Interact = Yes), or an automatic "busy" (_bz): no quiet moment here.
function mp_mar_answer(_q, _y, _bz) {
    var _m = global.mp_mar;
    _m.inq = undefined;
    var _ev = { k: "mpr", to: mp_mar_pid(), q: _q, y: false };
    if _bz == true {
        _ev.bz = true;
        if _q == "w" && _m.wed != undefined { _m.wed = undefined; _m.retry = mp_mar_fc() + MP_MAR_RETRY_FRAMES; }
    } else if _y && mp_mar_fits(_q) {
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
        var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr(_key, [_q.from])));
        _p.create_button(_wed ? "misc_local/mp_vow_no"  : "misc_local/no",  mp_mar_answer, [_q.q, false]);
        _p.create_button(_wed ? "misc_local/mp_vow_yes" : "misc_local/yes", mp_mar_answer, [_q.q, true]);
        _p.spawn();
        mp_popup_arm(_p);
        _q.pop = _p;
    } catch (_e) {
        show_debug_message("[MT] marriage question failed: " + string(_e));
        mp_mar_answer(_q.q, false);
    }
}

// Takes a question window of ours off the screen unless it is already closing.
function mp_mar_close_window(_q) {
    var _p = _q[$ "pop"];
    if _p != undefined && _p[$ "close_requested"] != true { _p.close(); }
}

function mp_mar_inq_tick() {
    var _m = global.mp_mar;
    var _q = _m.inq;
    var _age = mp_mar_fc() - _q.f;
    if _q[$ "shown"] == true {
        // A button answers in the same call that closes the window (and clears inq). A window that is closed
        // without it (Back, a click beside it, a scene) would leave the partner waiting: that is a No.
        if _q[$ "pop"] != undefined && _q.pop[$ "close_requested"] == true { mp_mar_answer(_q.q, false); }
        else if _age > MP_MAR_ASK_FRAMES + MP_MAR_SEEN_FRAMES { _m.inq = undefined; mp_mar_close_window(_q); }
    } else if mp_mar_idle() {
        mp_mar_show(_q);
    } else if _age > MP_MAR_SEEN_FRAMES {
        mp_mar_answer(_q.q, false, true); // a menu or scene was open the whole time: "busy", not "No"
    }
}

// ---------------------------------------------------------------- villager proposal: one wedding day

// process_proposal (AriUtils.gml:623) opens "Select Your Wedding Day" on both sides at the end of the shared scene. The date is
// the host world's (ARI.wedding_date, the villager's status), so only the host picks: the joiner's calendar closes and she takes
// the day the host's calendar ends with (event wdd). The day is kept until her own process_proposal has run, so an early or
// resent wdd still lands; birthdays differ per player, so the first free day alone may differ by a day.
global.mp_wed_own = false;   // mp_mar_open_calendar is spawning (the player-to-player wedding, MpMarriage.gml)
global.mp_wed_cal = undefined; // the calendar seen open that may be the villager one
global.mp_wed_wdd = undefined;  // joiner: { d: wedding day from the host, t: CALENDAR.time it arrived on }

// ui.menu_opened for Menu.Calendar: the hook comes before with_banner, so the next tick decides what it is.
function mp_wed_cal_opened(_menu) {
    global.mp_wed_cal = (global.mp_wed_own || mt_role() == "off") ? undefined : { menu: _menu, mine: false };
}

// Every sync tick. A calendar with the wedding banner and no own spawn is the villager's.
function mp_wed_cal_tick() {
    mp_wed_apply_date();
    var _w = global.mp_wed_cal;
    if _w == undefined || _w.mine { return; }
    var _m = _w.menu;
    if ANCHOR.get_menu(Menu.Calendar) != _m { global.mp_wed_cal = undefined; return; }
    if _m.text_for_banner != "misc_local/select_your_wedding_day" { global.mp_wed_cal = undefined; return; } // the journal's calendar
    _w.mine = true;
    // a 5.5.2 host sends no wdd: she keeps her own calendar; so does she with romance per player (her proposal, her day: MpRomance.gml)
    if mt_role() == "join" && mp_partner_connected() && mp_npc_partner_ok() && !mp_hearts_own() { _m.close(); }
}

// ui.menu_closed for Menu.Calendar: the host's calendar is done (confirmed day, or Escape on the first free day).
function mp_wed_cal_closed() {
    var _w = global.mp_wed_cal;
    if _w == undefined || !_w.mine { return; }
    global.mp_wed_cal = undefined;
    if mt_role() == "host" && mp_npc_partner_ok() && !mp_hearts_own() { mp_emit_event({ k: "wdd", d: ARI.wedding_date }); }
}

// Joiner: the host's wedding day, kept and applied as soon as she proposed today (her process_proposal has run), so it lands
// whether wdd came before or after it. A copy from another day is dropped.
function mp_wed_on_date(_ev) {
    if mt_role() != "join" || !is_real(_ev[$ "d"]) { return; }
    global.mp_wed_wdd = { d: _ev.d, t: CALENDAR.time };
    mp_wed_apply_date();
}

function mp_wed_apply_date() {
    var _p = global.mp_wed_wdd;
    if _p == undefined { return; }
    if _p.t != CALENDAR.time { global.mp_wed_wdd = undefined; return; }
    if ARI.proposal_date != CALENDAR.time { return; }
    ARI.wedding_date = _p.d;
    global.mp_wed_wdd = undefined;
}

// ---------------------------------------------------------------- wedding day (calendar)

// The game's own filter, with the proposal date set to today just for the call (AriUtils.gml:616 reads it).
function mp_mar_date_ok(_t) {
    var _keep = ARI.proposal_date;
    ARI.proposal_date = CALENDAR.time;
    var _ok = false;
    try { _ok = date_eligible_for_wedding(_t); } catch (_e) { show_debug_message("[MT] date filter failed: " + string(_e)); }
    ARI.proposal_date = _keep;
    return _ok;
}

function mp_mar_open_calendar() {
    var _t = CALENDAR.time + days(5);
    for (var _i = 0; _i < 60 && !mp_mar_date_ok(_t); _i++) { _t += days(1); }
    global.mp_wed_own = true; // ui.menu_opened fires inside spawn_calendar_ui: this one is ours, not a villager's
    try {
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
    } catch (_e) {
        global.mp_wed_own = false; // the build threw: a stuck flag would leave later villager calendars unsynced
        throw _e;
    }
    global.mp_wed_own = false;
}

// The ring is spent only now, once the day is chosen; the recipe locks again as in the game (AriUtils.gml:641-642).
function mp_mar_set_date(_ui) {
    var _day = mp_mar_day_of(_ui.time);
    _ui.close();
    if !mp_bond_ready() || global.mp_bond.b != "dating" || ARI.inventory.item_id_quantity(ItemId.EngagementRing) < 1 { return; }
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
    mp_mar_close_window(_i);
}

function mp_mar_check_wed() {
    var _m = global.mp_mar;
    var _w = _m.wed;
    if _w == undefined { return; }
    if _w.me == false || _w.they == false {
        if _w.they == false { mp_mar_toast("not_ready", [mt_partner_name_start()]); }
        _m.wed = undefined;
        _m.cool = mp_mar_day_of(CALENDAR.time); // a clear No: the next try is tomorrow
        mp_mar_drop_vow_window();
    } else if _w.me == true && _w.they == true {
        _m.wed = undefined;
        if global.mp_bond.b != "engaged" { mp_mar_drop_vow_window(); return; } // the engagement ended meanwhile (mp_divorce_player_do)
        // Both sides count v+1 (the same number); a difference heals by reconcile. The toast comes with the kiss.
        mp_bond_apply("married", global.mp_bond.wd, global.mp_bond.v + 1, true);
        mp_mar_show_start();
    }
}

// The host starts it; the guest's window comes from the question (mp_marriage_on_event).
function mp_mar_ceremony_tick(_day) {
    var _b = global.mp_bond;
    var _m = global.mp_mar;
    var _fc = mp_mar_fc();
    if _m.wed != undefined {
        // No answer in time: ask again later today, after a short break (not tomorrow).
        if _fc - _m.wed.f > MP_MAR_ASK_FRAMES { _m.wed = undefined; _m.retry = _fc + MP_MAR_RETRY_FRAMES; mp_mar_drop_vow_window(); }
        return;
    }
    if _b.b != "engaged" || _b.wd < 0 || _day < _b.wd || mp_wsc_busy(_day) { return; } // the wedding scene (MpWeddingScene.gml)
    if _m.wtoast != _day {
        _m.wtoast = _day;
        mp_mar_toast("wedding_today", [mt_partner_name()]);
    }
    if !mp_is_host() || _m.cool == _day || _fc < _m.retry || _m.inq != undefined || _m.show != undefined
        || !mp_partner_awake() || !mp_mar_idle() || !mp_mar_near() { return; }
    show_debug_message("[MT] wedding: short ceremony, the wedding scene did not run");
    _m.wed = { f: _fc, me: undefined, they: undefined };
    _m.inq = { q: "w", from: mt_partner_name(), f: _fc };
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
    mp_wed_cal_tick();
    mt_kids_tick(); // children (MpChildren.gml)
    var _m = global.mp_mar;
    var _fc = mp_mar_fc();
    try { mp_mar_show_tick(); } catch (_es) { // a failing step must never leave the screen black or the player frozen
        show_debug_message("[MT] ceremony tick failed: " + string(_es));
        mp_mar_show_end(true);
    }
    var _ready = mp_bond_ready();
    mp_mar_reconcile();
    if _m.out != undefined && _fc - _m.out.f > MP_MAR_ASK_FRAMES {
        _m.out = undefined;
        mp_mar_toast("no_answer", [mt_partner_name_start()]);
    }
    if _m.inq != undefined { mp_mar_inq_tick(); }
    if _fc - _m.poll < MP_MAR_POLL_FRAMES { return; }
    _m.poll = _fc;
    if !_ready { return; }
    if _m.cal && mp_mar_idle() {
        _m.cal = false;
        mp_mar_open_calendar();
    }
    mp_mar_scroll_tick();
    var _day = mp_mar_day_of(CALENDAR.time);
    mp_mar_ceremony_tick(_day);
    if global.mp_bond.b == "married" && _m.show == undefined && mp_partner_awake() && mp_mar_idle() {
        if _m.greet != _day {
            _m.greet = _day;
            mp_mar_toast("morning_greet", [mt_partner_name()]);
            obj_ari.bark_emitter.emit(BarkId.Heart, BarkType.Speech);
        }
        mp_mar_gift_tick(_day);
    }
}

// ---------------------------------------------------------------- divorce (AP-13, B-29)

// What this player could end now (a marriage or an engagement): "p" the partner, "n" a villager, or undefined. The host may also end
// the bond of an absent joiner (the one stored record); she takes it on her next join (mp_mar_reconcile, counter v).
function mp_divorce_kind() {
    var _b = (mp_bond_ready() || mp_is_host()) ? mp_bond_shown().b : "none";
    if _b == "married" || _b == "engaged" { return "p"; }
    if ARI == undefined { return undefined; } // title screen: no player yet (Co-op tab with role join/host crashed there)
    if ARI.spouse() != undefined || ARI.fiance() != undefined { return "n"; }
    return undefined;
}

// "Divorce", or "End engagement" while engaged (Co-op tab row and its question).
function mp_divorce_engaged() {
    var _b = mp_bond_shown().b;
    return _b == "engaged" || (_b != "married" && ARI.spouse() == undefined && ARI.fiance() != undefined);
}

// Co-op tab row "Divorce" (MpMenu.gml): asks once more, No first.
function mp_divorce_open() {
    var _k = mp_divorce_kind();
    if _k == undefined || ANCHOR.get_menu(Menu.Popup) != undefined { return; } // over another window (the wedding photo) its Yes is lost
    if mt_kids_divorce_blocked(_k) { mp_mar_toast("kid_no_divorce"); return; } // not while a child is on the way (MpChildren.gml)
    var _sb = mp_bond_shown();
    var _n = (_k == "p") ? ((_sb.pn != "") ? _sb.pn : mt_partner_name()) : local_get(NPC_PROTOTYPES[ARI.spouse() ?? ARI.fiance()].name);
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_tr(mp_divorce_engaged() ? "unengage_q" : "divorce_q", [_n])));
    _p.create_button("misc_local/no");
    _p.create_button("misc_local/yes", mp_divorce, [_k]);
    _p.spawn();
}

// The host divorces at once; the joiner asks the host (event mdv). A villager marriage on a farm with romance per player is the
// player's own; on a shared-romance farm it is the host's world, so the joiner asks him.
function mp_divorce(_kind) {
    if _kind == "p" {
        if mp_is_host() { mp_divorce_player_do(); }
        else { mp_emit_event({ k: "mdv", to: mp_mar_pid() }); }
    } else if _kind == "n" {
        if mt_role() == "join" && !mp_hearts_own() { mp_emit_event({ k: "mdv", to: mp_mar_pid(), n: true }); }
        else { mp_divorce_npc_do(); }
    }
}

// Host only: the bond (married or engaged) goes to "none" with the next counter. A connected joiner gets it at once (mpb), an absent
// one from the host's state on her next join (mp_mar_reconcile). A second request finds nothing to end.
function mp_divorce_player_do() {
    if !mp_is_host() { return false; }
    var _ready = mp_bond_ready();
    var _o = mp_bond_shown();
    if (_o.b != "married" && _o.b != "engaged") || mt_kids_divorce_blocked("p") { return false; }
    var _v = _o.v + 1;
    mp_bond_set(_o, "none", -1, _v, false);
    var _pid = _ready ? mp_mar_pid() : undefined;
    if _pid != undefined { mp_emit_event({ k: "mpb", to: _pid, b: "none", wd: -1, v: _v }); }
    return true;
}

// The game has no divorce, only break-ups (AriUtils.gml:623-633): the spouse becomes an ex best friend, the wedding day goes, and
// the roommate check runs (the ex-spouse leaves the farmhouse with the next day's schedule). Children stay (AP-17, mt_kids_keep_villager).
function mp_divorce_npc_do() {
    var _wed = ARI.spouse() != undefined;
    var _s = ARI.spouse() ?? ARI.fiance(); // an engagement ends the same way
    if _s == undefined || mt_kids_divorce_blocked("n") { return false; }
    mt_kids_keep_villager(); // her children stay on the farm (MpChildren.gml)
    var _n = npc_id_to_string(_s);
    T2R.write(_n + "_status", "best_friend");
    T2R.write(_n + "_is_ex", true);
    ARI.wedding_date = undefined;
    NPCS[_s].report_relationship();
    global.mp_roommate_due = true;
    global.mp_mar.npc_t = -100000; // mp_mar_npc_taken reads the villagers again now
    mp_mar_toast(_wed ? "divorced_now" : "unengaged_now", [local_get(NPC_PROTOTYPES[_s].name)]);
    return true;
}

// Host's rule "bed" (MpLobby.gml, default off): the married players' bed option (MpDay.gml). Row in the Co-op tab.
function mt_rule_bed() { return mt_rule("bed") == true; }
function mt_toggle_bed() { mt_rule_set("bed", !mt_rule_bed()); }

// ---------------------------------------------------------------- events

// true when _ev was a marriage event (handled or not meant for us).
function mp_marriage_on_event(_ev, _pid) {
    if !array_contains(["mpq", "mpr", "mpb", "mps", "mdv", "mbq", "mbr", "mkq", "mkr", "kcq", "kcr", "kgv", "kta"], _ev.k) { return false; }
    if _ev[$ "to"] != mp_client_id() { return true; }
    if _ev.k == "kcq" || _ev.k == "kcr" || _ev.k == "kgv" || _ev.k == "kta" { // care of a child, a find it brings (MpKidsCare.gml, MpKidsFind.gml, AP-41)
        try { if !mt_kf_on_event(_ev) && !mt_kt_on_event(_ev) { mt_kc_on_event(_ev, _pid); } } catch (_ec) { show_debug_message("[MT] kids care event failed: " + string(_ec)); }
        return true;
    }
    if _ev.k == "mkq" || _ev.k == "mkr" { // the wish for a child (MpChildren.gml)
        try { mt_kids_on_event(_ev, _pid); } catch (_ek) { show_debug_message("[MT] kids event failed: " + string(_ek)); }
        return true;
    }
    var _m = global.mp_mar;
    var _q = _ev[$ "q"];
    try {
        if _ev.k == "mdv" { // the joiner asks for a divorce; only the host decides (mp_divorce)
            if _ev[$ "n"] == true { if mp_is_host() && !mp_hearts_own() { mp_divorce_npc_do(); } } else { mp_divorce_player_do(); }
        } else if _ev.k == "mbq" {
            mp_bed_love_on_ask(); // the bed option (MpDay.gml)
        } else if _ev.k == "mbr" {
            mp_bed_love_on_reply(_ev[$ "y"] == true);
        } else if _ev.k == "mps" {
            _m.sready = mp_mar_fc(); // the partner stands ready for the ceremony kiss (MpMarriageShow.gml)
        } else if _ev.k == "mpb" {
            mp_bond_apply(_ev[$ "b"], _ev[$ "wd"], _ev[$ "v"]);
        } else if !array_contains(["a", "p", "w"], _q) {
            return true;
        } else if _ev.k == "mpq" {
            var _busy = _m.inq != undefined || _m.show != undefined || (_q != "w" && _m.out != undefined);
            if _busy {
                mp_emit_event({ k: "mpr", to: string(_pid), q: _q, y: false, bz: true });
            } else if !mp_mar_fits(_q) {
                mp_emit_event({ k: "mpr", to: string(_pid), q: _q, y: false });
            } else {
                if _q == "w" { _m.wed = { f: mp_mar_fc(), me: undefined, they: undefined }; }
                _m.inq = { q: _q, from: string(_ev[$ "from"] ?? ((_q == "w") ? mt_partner_name() : mt_partner_name_start())),
                           f: mp_mar_fc() };
            }
        } else if _q == "w" {
            if _m.wed != undefined {
                if _ev[$ "bz"] == true {
                    // The partner had a menu or scene open: not a No. Try again later today.
                    _m.wed = undefined;
                    _m.retry = mp_mar_fc() + MP_MAR_RETRY_FRAMES;
                    mp_mar_drop_vow_window();
                    mp_mar_toast("busy", [mt_partner_name_start()]);
                } else {
                    _m.wed.they = (_ev[$ "y"] == true);
                    mp_mar_check_wed();
                }
            }
        } else if _m.out != undefined && _m.out.q == _q {
            _m.out = undefined;
            if _ev[$ "y"] == true {
                mp_bond_apply(_ev[$ "nb"], _ev[$ "nwd"], _ev[$ "nv"]);
                if _q == "p" { _m.cal = true; }
            } else {
                mp_mar_toast(_ev[$ "bz"] == true ? "busy" : "not_ready", [mt_partner_name_start()]);
            }
        }
    } catch (_e) {
        show_debug_message("[MT] marriage event " + _ev.k + " failed: " + string(_e));
    }
    _m.poll = mp_mar_fc() - MP_MAR_POLL_FRAMES; // the 30-frame block (calendar, ceremony) runs in this same tick, right after the apply
    return true;
}
