// Lobby on the title screen, the channel only (docs/PLAN-LOBBY.md, package B2): write our state while the title is up, read the
// other player's, feed the automaton. No picture yet (B3). On the title the mod tick does not run (MpTitle.gml), so the title tick
// (mt_title_tick) calls mt_lobby_tick. The pure part (what the state is, what the reader of the session leaves out) is MpLobby.gml.

#macro MT_LOBBY_PEER_MS 200  // the title reads remote.json this often; the host's rules and "ready" reach the screen within a quarter second
#macro MT_LOBBY_QUIET_MS 1500 // no title state goes out for this long after the lobby opens (remote.json is gone until the relay writes it again) and after the last old peer was seen

global.mp_lobby_title = global[$ "mp_lobby_title"];  // the automaton of the title (host or joiner); undefined = nothing is written. B3 sets it, the lab too
global.mp_title_peer  = global[$ "mp_title_peer"];   // the other player's title state in a running game's reader (mp_read_state), for B6; not a partner. Raw
                                                      // partner data: B6 reads the block only through mt_lobby_read and never shows player_id or mver as they are

// The other player's state from remote.json, fresh ones only; undefined for nobody. Any kind of state: the automaton reads the block.
function mt_lobby_peer() {
    var _d = undefined, _raw = undefined;
    try { _raw = mp_chan_remote(); } catch (_e) { return undefined; }
    if (_raw == undefined) { return undefined; }
    try { _d = json_parse(_raw); } catch (_e) { return undefined; } // caught mid-write: the next round reads it again
    if (!is_struct(_d) || !is_array(_d[$ "players"])) { return undefined; }
    var _me = mp_client_id();
    for (var _i = 0; _i < array_length(_d.players); _i++) {
        var _s = _d.players[_i];
        if (is_struct(_s) && string(_s[$ "player_id"]) != _me && !mp_state_is_stale(_s)) { return _s; }
    }
    return undefined;
}

// Open the lobby of the title for a role ("host" or "join"). A remote.json left from the last session must not be taken for the other
// player's state of now (it would make an older host out of a new one), so it goes first; the relay writes a fresh one.
function mt_lobby_title_open(_role) {
    var _rt = __mt_runtime();
    _rt.tl_hdr = undefined;
    _rt.tl_hdr_read = false;
    _rt.tl_quiet_until = current_time() + MT_LOBBY_QUIET_MS; // a partner of an older build may be there; the first read of remote.json tells
    _rt.tl_pid   = "";        // the other player's id (removal)
    _rt.tl_rules = undefined; // joiner: the rules of the host's last block (the page)
    _rt.tl_note  = undefined; // "rules": the host changed them while she was ready; "closed": the host left the lobby
    _rt.tl_bad   = undefined; // host: what differs in her mod or extension (mp_mismatch_text), undefined = nothing
    mp_chan_remote_forget();
    global.mp_lobby_title = mt_lobby_new(_role, floor(date_current_datetime() * 86400));
    return global.mp_lobby_title;
}

// The lobby id in the head of the world copy the relay delivered (mp_apply_world marks a complete copy), or -1. The copy is big, so it is
// read once per copy: the mark goes away when the copy is used, and the next one is read again.
function mt_lobby_copy_sid() {
    var _rt   = __mt_runtime();
    var _mark = file_exists(mp_dir() + "/mp_apply_world");
    if (!_mark) { _rt.tl_hdr_read = false; return -1; }
    if (_rt[$ "tl_hdr_read"] == true) { return _rt[$ "tl_hdr"] ?? -1; }
    _rt.tl_hdr_read = true;
    _rt.tl_hdr = -1;
    var _t0 = get_timer();
    try {
        var _d = json_parse(read_text_file(mp_dir() + "/world_snapshot.json"));
        var _h = is_struct(_d) ? _d[$ "header"] : undefined;
        _rt.tl_hdr = is_struct(_h) ? mt_lobby_int(_h[$ "sid"], -1) : -1;
    } catch (_e) { _rt.tl_hdr = -1; }
    show_debug_message("[MT] lobby: head of the world copy read in " + string(get_timer() - _t0) + " us, lobby id " + string(_rt.tl_hdr));
    return _rt.tl_hdr;
}

// Called every frame of the title while global.mp_lobby_title is set: read the other side, step, write our state when it is due.
// Never throws: a title that cannot show the lobby still has to work.
function mt_lobby_tick() {
    try {
        mp_lab_title_poll(); // lab only (MpLab.gml): the title has no debug agent
        mt_lobby_kick_tick(); // a Remove waits a moment before it locks (the notice goes first)
        var _l = global.mp_lobby_title;
        if (!is_struct(_l)) { return; }
        if (mt_role() != _l.role) { mt_lobby_title_close(); return; }
        var _rt  = __mt_runtime();
        var _now = current_time();
        var _last = _rt[$ "tl_at"] ?? -MT_LOBBY_PEER_MS;
        if (_now - _last >= MT_LOBBY_PEER_MS || _now < _last) {
            _rt.tl_at = _now;
            var _p = mt_lobby_peer();
            if (mt_lobby_peer_is_old(_p)) { _rt.tl_quiet_until = _now + MT_LOBBY_QUIET_MS; }
            var _was = _l.st;
            _l = mt_lobby_step(_l, mt_lobby_peer_ev(_p, mp_client_id()));
            global.mp_lobby_title = _l;
            _rt.tl_pid = is_struct(_p) ? string(_p[$ "player_id"]) : "";
            if (_l.role == "host") { // her title state carries mver and ext: say on his page what differs (she reads it on hers, MpTitle.gml)
                var _bad = (is_struct(_p) && !mp_partner_same(_p)) ? mp_mismatch_text(_p, "") : undefined;
                if (_bad != undefined && _bad != _rt[$ "tl_bad"]) { mp_mismatch_log(_p, "lobby"); }
                _rt.tl_bad = _bad;
            }
            if (_l.role == "join") {
                var _hb = is_struct(_p) ? mt_lobby_read(_p[$ "lb"], true) : undefined;
                if (is_struct(_hb)) { _rt.tl_rules = _hb.rules; }
                // The why of one step lasts one read; the page keeps it until she acts (ready) or the lobby changes.
                if (_l.why == "rules") { _rt.tl_note = "rules"; }
                else if (_l.st == "seek" && (_was == "gather" || _was == "start")) { _rt.tl_note = "closed"; }
                else if (_l.st == "gather" && _rt[$ "tl_note"] == "closed") { _rt.tl_note = undefined; }
            }
        }
        mt_lobby_write(_l);
    } catch (_e) { mp_prog_err("lobby", _e); }
}

// Our title state into out.json when it is due (a change of the block, else the heartbeat, mp_out_due). No block, nothing written; nothing
// either while the quiet time runs (opening, or a peer of an older build seen: it would count our title state as a partner).
// mp_lab_noblock: the lab's older build, which sends none.
function mt_lobby_write(_l) {
    if (current_time() < (__mt_runtime()[$ "tl_quiet_until"] ?? 0)) { return; }
    var _nb = global[$ "mp_lab_noblock"];
    var _hello = (_l.role == "join" && (_l.st == "seek" || _l.st == "legacy")) ? mt_lobby_copy_sid() : -1;
    var _s  = (_nb != undefined && _nb != false) ? undefined : mt_lobby_title_state(_l, __mt_runtime().rules, mp_client_id(), global[$ "mp_lab_mv"] ?? MT_VERSION, global.mp_out_t + 1, _hello);
    if (_s == undefined) { return; }
    _s.ext = mp_ext_id(); // the partner's extension check (MpExt.gml mp_ext_partner_ok) runs before the title filter in mp_read_state
    var _sig = "ti|" + mt_lobby_sig_of(_s.lb);
    if (mp_out_due(_sig) < 0) { return; }
    global.mp_out_t += 1;
    mp_out_commit(_s, _sig);
    __mt_runtime().tl_out = true;
}

// Leaving the title lobby (role changed, Back, into the game): no more writes, and out.json goes, so the game's own state is due at once
// after the load. The relay keeps our last title state for the other side until its stale time (MP_PARTNER_STALE_MS); the filter
// (mp_read_state) makes that harmless, and a B3 that wants us gone sooner must write a state for it.
function mt_lobby_title_close() {
    global.mp_lobby_title = undefined;
    var _rt = __mt_runtime();
    if (_rt[$ "tl_out"] != true) { return; }
    _rt.tl_out = false;
    _rt.out_sig = undefined; // the first state of the game is due at once
    mp_chan_drop_state();
}

// ---------------------------------------------------------------- the lobby page (plan B3-B5): the waiting page of the title with the
// two players and one hint line, the farm rules behind the Rules button (AP-42); host: Back, Rules, Options, Start game; joiner: Back,
// Rules, I'm ready. The game's own popups only (no new sprites or colours); state in words, never by colour alone. MpTitle.gml mt_title_route builds the page, mt_title_wait_tick feeds it.

// A rule's name: the row of the Co-op tab where it has one, else rule_<key> (a later rule adds that text with its line in mt_rules_spec).
function mt_rule_label(_k) {
    var _rows = { npc: "row_npc_sync", scene_solo: "row_scene_solo", chat: "row_chat", chests: "row_chests_anywhere", unlocks: "row_share_unlocks", bed: "row_bed",
        scene_wait: "row_scene_wait", scene_tp: "row_scene_tp", bed_rest: "row_bed_rest", house2: "row_house2", craft_time: "row_craft_time", kids_grow: "row_kids_grow", mine_down: "row_mine_down" };
    return mt_str(_rows[$ _k] ?? ("rule_" + _k));
}

function mt_rule_value_text(_k, _v) {
    if (typeof(_v) == "bool") { return mt_str(_v ? "rule_on" : "rule_off"); }
    return mt_str("rule_" + _k + "_" + string(_v));
}

// The page text: who is who, then one hint (AP-42: the rules are a list of their own, mt_lobby_rules_open). _note: joiner "rules",
// "closed" or ""; host "saved" (Rules saved, mt_lobby_rules_pick).
function mt_lobby_page(_l, _note) {
    var _host = (_l.role == "host");
    var _ready = mt_str("lobby_ready");
    var _not   = mt_str("lobby_not_ready");
    var _t = _host
        ? mt_str("lobby_you_host") + "\n" + mt_tr("lobby_partner", [!_l.here ? mt_str("lobby_partner_away") : (_l.ok ? _ready : _not)])
        : mt_tr("lobby_you", [_l.rdy ? _ready : _not]) + "\n" + mt_str("lobby_their_host");
    var _hint = "lobby_hint_you";
    if (_host) { _hint = !_l.here ? "lobby_hint_alone" : (_l.ok ? "lobby_hint_all_ready" : "lobby_hint_wait_ready"); }
    else if (_l.st == "start") { _hint = "lobby_starting"; }
    else if (_l.st == "run") { _hint = "lobby_running"; }
    else if (_note == "rules") { _hint = "lobby_hint_rules_changed"; }
    else if (_l.rdy) { _hint = "lobby_hint_wait_start"; }
    _t += "\n\n" + mt_str(_hint);
    return (_host && _note == "saved") ? _t + "\n" + mt_str("lobby_rules_saved") : _t;
}

// What the page shows for the lobby _l: { text, start (host: Start may go), removed (joiner), rdy }.
function mt_lobby_page_state(_l) {
    var _rt = __mt_runtime();
    var _note = (_l.role == "host") ? ((current_time() < (_rt[$ "rules_saved_until"] ?? 0)) ? "saved" : "") : (_rt[$ "tl_note"] ?? "");
    return { text: mt_lobby_page(_l, _note), start: mt_lobby_can_start(_l), removed: (_l.st == "removed"), rdy: _l.rdy };
}

// Joiner: may she start on the world copy that is here? Only on one of this lobby once the host started (mt_lobby_world_ok); an older host
// (legacy) or no lobby on this page: any copy, as before. A copy of another lobby is dropped, so the next one (one read per copy) is read.
// In seek the copy stays: its head is her hello.
function mt_lobby_copy_ok(_l) {
    if (!is_struct(_l) || _l.st == "legacy") { return true; }
    var _sid = mt_lobby_copy_sid();
    if (mt_lobby_world_ok(_l, _sid)) { return true; }
    var _mark = mp_dir() + "/mp_apply_world";
    if (_l.st != "seek" && _sid != _l.sid && file_exists(_mark)) {
        file_delete(_mark);
        __mt_runtime().tl_hdr_read = false; // the next copy has its own head; the cached one would drop it for ever (lab 13.12.)
        show_debug_message("[MT] lobby: world copy of lobby " + string(_sid) + " dropped, this lobby is " + string(_l.sid));
    }
    return false;
}

// Host: "Start game". Only when the lobby lets him (she is ready on the current rules, or nobody is there); then his choice of save.
function mt_lobby_start_tap() {
    var _l = global[$ "mp_lobby_title"];
    var _f = __mt_runtime()[$ "tflow"];
    if (!is_struct(_l) || _f == undefined) { return; }
    _l = mt_lobby_step(_l, { t: "start" });
    global.mp_lobby_title = _l;
    if (_l.st != "start") { return; }
    _f.popup.close();
    _f.stage = "choose";
}

// Joiner: "I'm ready" / "Not ready".
function mt_lobby_ready_tap() {
    var _l = global[$ "mp_lobby_title"];
    if (!is_struct(_l)) { return; }
    global.mp_lobby_title = mt_lobby_step(_l, { t: "ready", on: !_l.rdy });
    __mt_runtime().tl_note = undefined;
}

// Buttons of the page next to Back: Rules for both; host Options and Start game (Interact), joiner I'm ready (Interact). They do not
// close the page. The action that moves on stays last (right), as in the game's own popups.
function mt_lobby_buttons(_f, _p, _back) {
    _f.btn_rules = _p.create_button(ANCHOR.wrap_for_local(mt_str("lobby_btn_rules")), mt_lobby_rules_open, [], undefined, undefined, false, false);
    if (_f.role == "host") {
        _f.btn_start = _p.create_button(ANCHOR.wrap_for_local(mt_str("lobby_btn_start")), mt_lobby_start_tap, [], undefined, undefined, false, false);
        var _opt = _p.create_button(ANCHOR.wrap_for_local(mt_str("lobby_btn_options")), mt_lobby_options_open, [], undefined, undefined, false, false);
        mt_lobby_row(_p, [_back, _f.btn_rules, _opt, _f.btn_start]);
    } else {
        _f.btn_ready = _p.create_button(ANCHOR.wrap_for_local(mt_str("lobby_btn_ready")), mt_lobby_ready_tap, [], undefined, undefined, false, false);
        _f.btn_rdy_lab = false;
        mt_lobby_row(_p, [_back, _f.btn_rules, _f.btn_ready]);
    }
}

#macro MT_LOBBY_PAGE_W 320 // popup width in game pixels (the screen is 480 wide): the status lines fit, the relay's long ones wrap; the rules have their own list

// The page wider than the game's 180 px popup, so its lines do not wrap.
function mt_lobby_widen(_p) {
    _p.backplate.set_width(MT_LOBBY_PAGE_W);
    _p.header.set_width(MT_LOBBY_PAGE_W - 30);
    _p.body.set_width(MT_LOBBY_PAGE_W - 20);
}

// Buttons side by side by their real widths (the game spaces only two, 80 px apart, which overlaps labels this long); x is the centre.
function mt_lobby_row(_p, _btns) {
    var _gap = 8;
    var _w = _gap * (array_length(_btns) - 1);
    for (var _i = 0; _i < array_length(_btns); _i++) { _w += _btns[_i].get_width(); }
    var _x = -_w / 2;
    for (var _j = 0; _j < array_length(_btns); _j++) {
        var _bw = _btns[_j].get_width();
        _btns[_j].set_x(floor(_x + _bw / 2));
        _x += _bw + _gap;
    }
    _p.backplate.set_width(max(_p.backplate.get_width(), _w + 24));
}

// Every poll of the page while it is on top (a lock change under another popup would make a button tappable there): Start open only when
// it may go, Ready only in the gathering phase and labelled with what a tap does.
function mt_lobby_buttons_tick(_f, _l, _ps) {
    try {
        // Her Rules list shows the host's rules: none read yet, it would show the defaults as his.
        var _br = _f[$ "btn_rules"];
        if (_br != undefined && _f.role == "join") { if (is_struct(__mt_runtime()[$ "tl_rules"])) { _br.unlock(); } else { _br.lock(); } }
        var _b = (_f.role == "host") ? _f[$ "btn_start"] : _f[$ "btn_ready"];
        if (_b == undefined) { return; }
        if ((_f.role == "host") ? _ps.start : (_l.st == "gather")) { _b.unlock(); } else { _b.lock(); }
        if (_f.role == "join" && _f.btn_rdy_lab != _l.rdy) {
            _f.btn_rdy_lab = _l.rdy;
            _b.text_label.set_key(ANCHOR.wrap_for_local(mt_str(_l.rdy ? "lobby_not_ready" : "lobby_btn_ready")));
        }
    } catch (_e) { mp_prog_err("lobby buttons", _e); } // the page still works: the text says the state
}

// Joiner: the host removed her. Solo, the page goes, a notice; she joins again only on purpose.
function mt_lobby_removed() {
    mt_title_cancel();
    var _p = popup_creator(ANCHOR.wrap_for_local(mt_str("lobby_removed_title")), ANCHOR.wrap_for_local(mt_str("lobby_removed_body")));
    _p.create_button(ANCHOR.wrap_for_local(mt_str("lobby_ok")));
    _p.spawn();
}

// Host: Options (plan 5.3), the game's list popup, one column.
function mt_lobby_options_open() {
    var _l = global[$ "mp_lobby_title"];
    if (!is_struct(_l)) { return; }
    var _items = []; // the rules have their own button on the page (AP-42)
    if (mt_steam_enabled()) { array_push(_items, "invite"); }
    if (_l.here) { array_push(_items, "remove"); }
    array_push(_items, "code");
    array_push(_items, "back");
    create_options_popup(ANCHOR.wrap_for_local(mt_str("lobby_btn_options")), ListFromArray(_items), mt_lobby_options_label, mt_lobby_options_pick, undefined, 1);
}

function mt_lobby_options_label(_v) {
    if (_v == "invite") { return mt_str("row_invite_friend"); }
    if (_v == "remove") { return mt_str("lobby_remove"); }
    if (_v == "code")   { return mt_str("row_new_code"); }
    return mt_str("title_back");
}

function mt_lobby_options_pick(_v) {
    if (_v == "invite") { mp_invite_open(); }
    else if (_v == "remove") {
        mp_presence_popup(mt_str("lobby_remove_title"), mt_str("lobby_remove_body"), mt_str("lobby_remove_no"), undefined, [], mt_str("lobby_remove_yes"), mt_lobby_kick, []);
    }
    else if (_v == "code") { mt_text_popup("popup_join_code_host", mt_new_code(), mt_apply_join_code); } // a new code ends every connection (hard lock, plan 1.3)
}

// Farm rules (plan 5.4, AP-42), every rule of the table on its own row with its value. Host: a pick switches it or goes to the next value
// (mt_rule_set writes it at once: his choice for new farms, and the farm's with its next save), then the list opens again; Save closes it
// with "Rules saved" on the page. Joiner: the host's rules, read-only, under "set by the host"; any pick closes the list.
function mt_lobby_rules_open() {
    var _host  = (mt_role() == "host");
    var _items = mt_rules_keys();
    array_push(_items, _host ? "save" : "back");
    var _p = create_options_popup(ANCHOR.wrap_for_local(mt_str(_host ? "lobby_rules" : "lobby_rules_by_host")), ListFromArray(_items), mt_lobby_rules_label, _host ? mt_lobby_rules_pick : mt_lobby_rules_none, undefined, 2); // 10 rows in one column are taller than the screen: the popup sits off-screen and the mouse areas shift
    var _f = __mt_runtime()[$ "tflow"];
    if (!_host && is_struct(_f)) { _f.rules = _p; } // the page under it goes on with the join and closes it (MpTitle.gml mt_title_wait_tick)
}

function mt_lobby_rules_none(_k) {}

function mt_lobby_rules_label(_k) {
    if (_k == "back") { return mt_str("title_back"); }
    if (_k == "save") { return mt_str("lobby_rules_save"); }
    var _rt = __mt_runtime();
    var _rules = (mt_role() == "host") ? _rt.rules : mt_rules_clean(_rt[$ "tl_rules"]);
    return mt_rule_label(_k) + ": " + mt_rule_value_text(_k, _rules[$ _k]);
}

#macro MT_LOBBY_SAVED_MS 4000 // "Rules saved" stays this long on the host's page

function mt_lobby_rules_pick(_k) {
    var _s = mt_rules_spec()[$ _k];
    if (_k == "save") { __mt_runtime().rules_saved_until = current_time() + MT_LOBBY_SAVED_MS; return; } // each pick was written already
    if (!is_struct(_s)) { return; }
    var _v = __mt_runtime().rules[$ _k];
    var _o = _s[$ "opts"];
    if (_o == undefined) {
        mt_rule_set(_k, !(_v == true));
    } else {
        var _i = 0;
        while (_i < array_length(_o) && _o[_i] != _v) { _i += 1; }
        mt_rule_set(_k, _o[(_i + 1 < array_length(_o)) ? _i + 1 : 0]);
    }
    if (_k == "join") { mt_write_control(); } // the net part enforces the join right from the control file at once
    __mt_runtime().rules_saved_until = current_time() + MT_LOBBY_SAVED_MS; // written already: the note also shows when he leaves the list with Esc
    mt_lobby_rules_open();
}

#macro MT_LOBBY_KICK_MS 1500 // the removal block (kick) is sent first; the net part cuts her off only after this, or she never reads "removed"

// Host: remove the guest (after the question). The block with her id goes out now; the lock (net part: pin, tokens, session) follows
// MT_LOBBY_KICK_MS later (mt_lobby_kick_tick), so she reads the notice instead of a lost host.
function mt_lobby_kick() {
    var _l = global[$ "mp_lobby_title"];
    if (!is_struct(_l)) { return; }
    var _rt = __mt_runtime();
    global.mp_lobby_title = mt_lobby_step(_l, { t: "kick", pid: _rt[$ "tl_pid"] });
    _rt.kick_due = current_time() + MT_LOBBY_KICK_MS;
}

// The lock itself: a real one, the net part sends her away and voids the partner pin and every invitation (session.c host_forget);
// under code or friends she knew the code, so it changes too (the new code also writes the control).
function mt_lobby_kick_tick() {
    var _rt = __mt_runtime();
    var _due = _rt[$ "kick_due"];
    if (_due == undefined || current_time() < _due) { return; }
    _rt.kick_due = undefined;
    _rt.lobby_forget = (_rt[$ "lobby_forget"] ?? 0) + 1;
    if (mt_rule("join") != "invite") { mt_apply_join_code(mt_new_code()); } else { mt_write_control(); }
}
