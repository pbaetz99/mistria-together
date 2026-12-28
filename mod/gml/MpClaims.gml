// AP-24: one rule for every claim between the two players (plans/prod1-vollrelease.md AP-24, SYNC_MATRIX-1.0 KERN-03, -04, -18).
// A request carries "ce", the asker's claim token (her event session and claim epoch); the answer echoes it and counts only while that
// token is still the asker's: a late answer from an old epoch changes nothing. Every claim ends at the same edges: the link drops or
// comes back, either side starts a new event session, a world copy is built or applied, the role changes; and after its own time limit.
// The kinds keep their records and time limits where they were (MpSorter cuse/csort, MpMutations ahold, MpItems ipq, MpMineMon);
// mt_cl_end lets go of all of them at once. Two kinds differ on purpose: the fish trap ask (MpProgress ftrq) already carries its own
// epoch (her session and q) and ends only when the host's session or her role changes or after MT_FTRAP_CEIL_MS, because the host acts before he answers (an ended "open"
// would lose the catch, an ended "bait" would give back bait he used); the pet treat (MpPetFeed.gml) is a decision ledger kept with the
// save, not a claim. The mine monsters keep their own hand-over epoch and are only released here.
// Lists that only remember (claimed ids, recent touches, "gone" marks, log-once keys) are cut at the same edges and per day, and are
// never longer than MT_LIST_MAX.

#macro MT_LIST_MAX 256
#macro MT_FTRAP_CEIL_MS 150000 // safety ceiling for her fish trap ask: a host that never answers must not lock the trap for good

global.mt_cl_ep  = 0;         // the claim epoch: one up at every edge
global.mt_cl_key = undefined; // the edges as last seen (mt_cl_edge_key)
global.mt_cl_day = undefined; // the day the lists were last cut on

// ---------------------------------------------------------------- pure (tests/gml/claims.test.js)

function mt_cl_token(_sess, _ep) { return string(_sess) + "." + string(_ep); }

// An answer belongs to a request made under token _tok.
function mt_cl_answer_ok(_ev, _tok) { return is_struct(_ev) && is_string(_ev[$ "ce"]) && _ev.ce == _tok; }

function mt_cl_edge_key(_role, _link, _sess, _psess) {
    return string(_role) + "|" + string(_link) + "|" + string(_sess) + "|" + string(_psess);
}

// A remembering list: past _max names it starts over. shortcut: drops all rather than the oldest; only a broken peer gets there.
function mt_list_cap(_s, _max) { return (is_struct(_s) && struct_names_count(_s) <= _max) ? _s : {}; }

// The entries of _s (name -> time of the last touch) younger than _ms, as a new struct.
function mt_list_fresh(_s, _now, _ms) {
    var _out = {};
    if (!is_struct(_s)) { return _out; }
    var _ks = struct_get_names(_s);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _t = _s[$ _ks[_i]];
        if (is_real(_t) && _now - _t <= _ms) { _out[$ _ks[_i]] = _t; }
    }
    return _out;
}

// ---------------------------------------------------------------- game glue

// The token our requests carry now.
function mt_cl_tok() { return mt_cl_token(global.mp_ev_session, global.mt_cl_ep); }

// Every claim ends (see the top). Each kind goes back to "nobody has it"; what is still wanted is asked again under the new token.
function mt_cl_end(_why) {
    global.mt_cl_ep++;
    // chests the partner had open: her next "cuse" (every MT_SORT_REFRESH_MS while open) claims again. Not when the host built a copy:
    // her chest stays open until she applies it, and its claim times out by itself.
    if (_why != "copy built") { global.mt_claims = {}; }
    global.mt_claim_mine = undefined;  // ours: sent again next frame if the menu is still open
    if (global.mt_sortbox_wait != undefined) { global.mt_sortbox_wait.until = 0; } // mt_sortbox_tick ends it as without an answer
    if (mp_is_host()) { mp_animal_claim_release(); }
    var _ks = struct_get_names(global.mp_animal_held); // joiner: still in her arms, the host decides again
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _h = global.mp_animal_held[$ _ks[_i]];
        if (ARI.held_animal_id != _h.an.idx || _h.an.instance == undefined || !instance_exists(_h.an.instance)) { continue; } // gone: mp_animal_drop_frame
        mp_emit_event({ k: "ahold", btlx: _h.bx, btly: _h.by, idx: _h.an.idx, ce: mt_cl_tok() });
    }
    mp_mreq_end(_why == "copy applied"); // a machine give still unanswered: her item comes back (MpMachineReq.gml), a full copy left her room
    global.mp_pick_ask = {};           // joiner: stacks she asked for are asked again; a yes from before counts no more
    global.mp_pick_ok  = {};
    mt_mon_release();
    mt_list_tidy();
    show_debug_message("[MT] claims end (" + _why + "), epoch " + string(global.mt_cl_ep));
}

// The remembering lists, at an edge and once a day.
function mt_list_tidy() {
    // As long as a settlement of the host can still come: after an outage it asks which craft a slot paid (mp_chest_slot_give_back). The
    // race itself looks at the age (mp_chest_slot_race); a list too long keeps just that window.
    var _t = mt_list_fresh(global.mp_chest_touch, current_time(), MP_AWARD_MS);
    if (struct_names_count(_t) > MT_LIST_MAX) { _t = mt_list_fresh(_t, current_time(), MP_PICKUP_RACE_MS); }
    global.mp_chest_touch = mt_list_cap(_t, MT_LIST_MAX);
    global.mp_wayfail_seen = {};
    global.mp_mreq_ended = mt_list_cap(global.mp_mreq_ended, MT_LIST_MAX);
    var _c = global.mt_crit;
    if (_c != undefined) { _c.claimed = {}; _c.bgone = mt_list_cap(_c.bgone, MT_LIST_MAX); _c.fgone = mt_list_cap(_c.fgone, MT_LIST_MAX); }
}

// Every frame (MpBoot.gml), Solo too: an edge ends the claims, a new day cuts the lists.
function mt_cl_frame() {
    var _p = global.mp_partner;
    var _key = mt_cl_edge_key(mt_role(), mp_partner_connected(), global.mp_ev_session, is_struct(_p) ? _p[$ "evsess"] : undefined);
    var _was = global.mt_cl_key;
    global.mt_cl_key = _key; // first: an end that throws must not end again every frame
    if (_was != undefined && _key != _was) { mt_cl_end("edge"); }
    var _day = (CALENDAR != undefined) ? floor(CALENDAR.time / days(1)) : undefined;
    if (_day != global.mt_cl_day) {
        global.mt_cl_day = _day;
        mp_items_day_cut(); // the host's yes to her stacks lives through edges (a re-ask after a drop gets it again); given stacks wait longer
        mt_list_tidy();
    }
    // her fish trap ask: the host keeps his answer (MpProgress.gml mp_ftrap_done), so a drop or his new session does not end it; her role
    // change does (mp_prog_ftrap_end: reserved bait back, an "open" just cleared). Past the ceiling a world copy settles it (mp_prog_ftrap_copy).
    var _f = global.mp_ftrap_pending;
    if (is_struct(_f) && mt_role() != "join") { mp_prog_ftrap_end(); }
    else if (is_struct(_f) && current_time() - _f.at > MT_FTRAP_CEIL_MS) { _f.at = current_time(); mp_request_world_resync(); }
    var _m = global.mp_mreq_pending;
    if (is_struct(_m) && (mt_role() != "join" || current_time() - _m.at > MT_MREQ_MS)) { mp_mreq_end(); }
    if (struct_names_count(global.mp_chest_touch) > MT_LIST_MAX) { mt_list_tidy(); }
}
