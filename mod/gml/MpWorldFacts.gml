// World facts outside the world copy (AP-16, docs/RECON-B13.md). Shrine, void, secret passages, boards and the world rebuild
// are facts or quests and travel as p_fc / quest sync and in the copy (MpProgress.gml, MpWorld.gml); nothing to add there.
// Here: the lost and found (GM-E13). The game keeps it in each player's file (SaveGame.gml:137) and fills it on Mondays from the
// shared ground lists (NewDay.gml:64-123), so both games swept the same items into two boxes. Now the host's box is the one box:
//  - "lfs": the host's contents when they change (and "lf" in the world copy); the joiner's box is a copy of it.
//  - "lfq": she presses open; the host says yes when nobody has it open ("lfa" with the contents), the box is hers until
//    "lfc" (her close) or until she is gone. Meanwhile the host's own box does not open, as with a chest (MpChests.gml).
//  - What she moves goes item by item: "lfo" { id, o: take/put, it, n }, sent again until the host's "lfk" { id, g } confirms
//    (g: how many it could take or put). The host applies each id once, also after a new session or a long gap; her bag gives
//    back what the host no longer had or could not fit. So the host's own changes meanwhile (a Monday sweep) stay too.
//    The host's applied ids and her unconfirmed steps live in the mod file of each save (MpMenu.gml mt_modsave_data), so a
//    restart or a quit before the confirmation changes nothing: the save holds the box and the ids, or neither.

#macro MT_LF_POLL_MS 1000   // the host looks at its box this often
#macro MT_LF_ASK_MS  5000   // no answer for this long: she may ask again (the host takes the same player's new ask)
#macro MT_LF_MENU_MS 2000   // her menu did not show within this long after the yes: the box goes back
#macro MT_LF_RESEND_MS 3000 // her operation is not confirmed after this long: it goes again (the host applies each id once)
#macro MT_LF_DONE_DAYS 28   // host: applied step ids are kept in its save this many game days (her saved steps come with her next join)
#macro MT_LF_DONE_MAX 1000  // ... and at most this many, the newest
#macro MT_LF_GONE_MS 60000  // host: she holds the box but has been gone this long: it is the host's again (a short drop keeps it)

global.mt_lf_claim   = undefined; // host: { pid, sid, q, gone } of the joiner who has the box open
global.mt_lf_pending = undefined; // joiner: { sid, q, at } of her open request
global.mt_lf_open    = undefined; // joiner: { sid, q, at, seen } while her menu on the host's contents is open
global.mt_lf_sig     = undefined; // host: the box at the last look
global.mt_lf_last    = undefined; // host: { sid, q } of the newest request it answered: an older one (a replay) is refused
global.mt_lf_poll_at = -MT_LF_POLL_MS;
global.mt_lf_base    = undefined; // joiner: { key: { it, n } } of the box as her last operations left it
global.mt_lf_ops     = [];        // joiner: her operations the host has not confirmed yet { id, o, it, n, at }
global.mt_lf_opn     = 0;         // joiner: counter for the operation ids
global.mt_lf_done    = {};        // host: operation id -> [g, CALENDAR.time]: what it did, so a resend is applied once (saved, mt_wf_save)

// A box sent by the partner: the same size as ours, every slot a valid one (mp_cslot_ok) with its tag list.
function mt_lf_slots_ok(_sl) {
    if (!is_array(_sl) || array_length(_sl) != LOST_AND_FOUND.size()) { return false; }
    for (var _i = 0; _i < array_length(_sl); _i++) {
        // "members" would take Inventory.deserialize's other branch, past this check
        if (!mp_cslot_ok(_sl[_i]) || !is_array(_sl[_i][$ "required_tags"]) || _sl[_i][$ "members"] != undefined) { return false; }
    }
    return true;
}

// The Storage menu on the lost and found, if open.
function mt_lf_menu() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    if (_m == undefined || _m[$ "close_requested"] == true || _m[$ "left"] != LOST_AND_FOUND) { return undefined; }
    return _m;
}

function mt_lf_toast_busy() { mt_sorter_toast(mt_tr("lf_busy", [mt_partner_name()])); }

// The box's "open" interaction (obj_lost_and_found.gml:40), wrapped once per instance like the fish trap (MpProgress.gml).
function mt_lf_callback() {
    if (mt_role() == "join") {
        // her box is a copy: without the host it never opens (what she took would stay in the host's box too)
        if (!is_struct(global.mp_partner) || global.mp_partner[$ "whost"] != true || mp_local_only() || mp_world_apply_pending()) { mt_lf_toast_busy(); return; }
        if (global.mt_lf_open != undefined) { return; }
        if (global.mt_lf_pending != undefined && current_time() - global.mt_lf_pending.at < MT_LF_ASK_MS) { return; }
        var _q = global.mp_ev_seq + 1;
        global.mt_lf_pending = { sid: global.mp_ev_session, q: _q, at: current_time() };
        mp_emit_event({ k: "lfq", sid: global.mp_ev_session, q: _q });
        return;
    }
    if (mp_is_host() && global.mt_lf_claim != undefined) { mt_lf_toast_busy(); return; }
    self[$ "__mt_lf_original"]();
}

// The joiner's Monday sweep (NewDay.gml:64-107) asks the box for each stack on the ground: one only she has (mp_private) stays lying there, as in any
// other night. In her box it was gone: the host never had it, and his copy brings his box (mt_wf_snapshot_apply; lab 13, 25.12.2026, bau8m).
// shortcut: looks through every stack on the ground for each one asked about; fine once a week behind the night screen.
function mt_lf_can_add(_item, _count = 1) { // self = LOST_AND_FOUND
    if (mt_role() == "join" && is_struct(_item)) {
        try { // inside the game's own new day: an error here must not end it
            var _l = mp_world_keep_private();
            for (var _i = 0; _i < array_length(_l); _i++) { if (_l[_i].items.first() == _item) { return false; } }
        } catch (_e) { mp_prog_err("lost_found", _e); }
    }
    return method(self, self.__mt_can_add)(_item, _count); // a static of Inventory: bound to this box, as mp_animal_pose_remote_step
}

function mt_lf_install() {
    if (LOST_AND_FOUND[$ "__mt_can_add"] == undefined) { // a loaded or new game makes a new box (Game.gml:40)
        LOST_AND_FOUND.__mt_can_add = LOST_AND_FOUND.can_add;
        LOST_AND_FOUND.can_add = method(LOST_AND_FOUND, mt_lf_can_add);
    }
    var _n = instance_number(obj_lost_and_found);
    for (var _i = 0; _i < _n; _i++) {
        var _box = instance_find(obj_lost_and_found, _i);
        if (_box == undefined || _box[$ "interactions"] == undefined) { continue; }
        for (var _j = 0; _j < _box.interactions.count(); _j++) {
            var _it = _box.interactions.get(_j);
            if (_it[$ "local_key"] != "misc_local/open" || _it[$ "__mt_lf_original"] != undefined) { continue; }
            _it.__mt_lf_original = _it.callback;
            _it.callback = method(_it, mt_lf_callback);
        }
    }
}

// Joiner: the game's own opening on the contents the host sent.
function mt_lf_open_local() {
    if (instance_number(obj_lost_and_found) < 1) { return false; }
    var _box = instance_find(obj_lost_and_found, 0);
    for (var _j = 0; _box != undefined && _box[$ "interactions"] != undefined && _j < _box.interactions.count(); _j++) {
        var _it = _box.interactions.get(_j);
        if (_it[$ "__mt_lf_original"] != undefined) { _it.__mt_lf_original(); return true; }
    }
    return false;
}

// Host: her request. Yes when nobody else has it open; her own new ask (a lost answer) takes the box again.
function mt_lf_on_request(_ev, _pid) {
    var _p = global.mp_partner;
    var _ok = is_struct(_p) && _p[$ "player_id"] == _pid && _p[$ "whost"] != true
        && is_string(_ev[$ "sid"]) && _ev.sid == global.mp_evsess_by_pid[$ _pid]
        && mt_is_number(_ev[$ "q"]) && _ev.q == _ev[$ "s"]
        && mt_lf_menu() == undefined
        && (global.mt_lf_claim == undefined || global.mt_lf_claim.pid == _pid)
        && (global.mt_lf_last == undefined || global.mt_lf_last.sid != _ev.sid || _ev.q > global.mt_lf_last.q);
    var _sl = _ok ? LOST_AND_FOUND.serialize() : undefined;
    if (_ok) { global.mt_lf_claim = { pid: _pid, sid: _ev.sid, q: _ev.q, gone: undefined }; global.mt_lf_last = { sid: _ev.sid, q: _ev.q }; }
    mp_emit_event({ k: "lfa", to: _pid, sid: _ev[$ "sid"], q: _ev[$ "q"], ok: _ok, sl: _sl });
}

// Joiner: the host's answer to her request.
function mt_lf_on_answer(_ev, _pid) {
    var _p = global.mp_partner, _w = global.mt_lf_pending;
    if (!is_struct(_p) || _p[$ "player_id"] != _pid || _p[$ "whost"] != true || _ev[$ "to"] != mp_client_id()
        || _w == undefined || _ev[$ "sid"] != _w.sid || _ev[$ "q"] != _w.q) { return; }
    global.mt_lf_pending = undefined;
    if (_ev[$ "ok"] != true) { mt_lf_toast_busy(); return; }
    global.mt_lf_open = { sid: _w.sid, q: _w.q, at: current_time(), seen: false };
    // a broken answer or the box not here any more: give it back at once, unchanged
    if (!mt_lf_slots_ok(_ev[$ "sl"])) { mp_probe("lf_bad"); mt_lf_release(); return; } // nothing of hers goes to the host
    LOST_AND_FOUND.deserialize(_ev.sl);
    global.mt_lf_base = mt_lf_box_counts(); // the same form the later looks take
    if (!mt_lf_open_local()) { mt_lf_release(); }
}

// Joiner: her menu closed; the box is the host's again (her moves went as operations).
function mt_lf_release() {
    var _o = global.mt_lf_open;
    global.mt_lf_open = undefined;
    global.mt_lf_base = undefined;
    mp_emit_event({ k: "lfc", sid: _o.sid, q: _o.q });
}

// Host: her close; the box is the host's again. A late or replayed close (no claim, another request) changes nothing.
function mt_lf_on_close(_ev, _pid) {
    var _c = global.mt_lf_claim;
    if (_c == undefined || _c.pid != _pid || _ev[$ "sid"] != _c.sid || _ev[$ "q"] != _c.q) { return; }
    global.mt_lf_claim = undefined;
    global.mt_lf_sig = undefined; // the next look sends the box to her: her copy matches the host's again
}

// The box by item: { key: { it, n } }, the key is the serialized item (same item, same key on one machine).
function mt_lf_counts(_sl) {
    var _out = {};
    for (var _i = 0; _i < array_length(_sl); _i++) {
        var _it = _sl[_i][$ "item"];
        if (!is_struct(_it) || _sl[_i].count <= 0) { continue; }
        var _k = json_stringify(_it);
        if (_out[$ _k] == undefined) { _out[$ _k] = { it: _it, n: 0 }; }
        _out[$ _k].n += _sl[_i].count;
    }
    return _out;
}

// The sides of the open Storage menu whose hand holds a stack picked from the box (InventoryMenu.gml create_hand_node).
function mt_lf_hands() {
    var _m = ANCHOR.get_menu(Menu.Storage), _out = [];
    if (_m == undefined || _m[$ "left"] != LOST_AND_FOUND) { return _out; }
    var _sides = [_m[$ "left_menu"], _m[$ "right_menu"]];
    for (var _i = 0; _i < 2; _i++) {
        var _sd = _sides[_i];
        if (is_struct(_sd) && is_struct(_sd[$ "hand_node"]) && _sd.hand_node[$ "source_inventory"] == LOST_AND_FOUND && _sd[$ "hand"] != undefined) { array_push(_out, _sd); }
    }
    return _out;
}

// The box as she sees it: a stack in the menu hand that came from the box is still the box's. Back drains the hand into its
// source (InventoryMenu.gml:101-114), so holding and putting back is no step; only where it lands counts.
function mt_lf_box_counts() {
    var _sl = LOST_AND_FOUND.serialize();
    var _h = mt_lf_hands();
    for (var _i = 0; _i < array_length(_h); _i++) {
        var _hs = _h[_i].hand.serialize();
        for (var _j = 0; _j < array_length(_hs); _j++) { array_push(_sl, _hs[_j]); }
    }
    return mt_lf_counts(_sl);
}

// Joiner: what she moved since the last look becomes operations (box has less: take, more: put).
function mt_lf_diff() {
    var _now = mt_lf_box_counts();
    var _was = global.mt_lf_base;
    global.mt_lf_base = _now;
    if (_was == undefined) { return; }
    var _ks = struct_get_names(_was);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _d = (_now[$ _ks[_i]] == undefined ? 0 : _now[$ _ks[_i]].n) - _was[$ _ks[_i]].n;
        if (_d < 0) { mt_lf_op("take", _was[$ _ks[_i]].it, -_d); }
    }
    _ks = struct_get_names(_now);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _d = _now[$ _ks[_i]].n - (_was[$ _ks[_i]] == undefined ? 0 : _was[$ _ks[_i]].n);
        if (_d > 0) { mt_lf_op("put", _now[$ _ks[_i]].it, _d); }
    }
}

function mt_lf_op(_o, _it, _n) {
    global.mt_lf_opn += 1;
    array_push(global.mt_lf_ops, { id: string(mp_client_id()) + ":" + string(global.mp_ev_session) + ":" + string(global.mt_lf_opn),
                                   o: _o, it: _it, n: _n, at: undefined });
}

// Joiner: her unconfirmed operations go out, again after MT_LF_RESEND_MS, only while the host is here.
function mt_lf_send_ops() {
    var _p = global.mp_partner;
    if (!is_struct(_p) || _p[$ "whost"] != true) { return; }
    // he started again (or she did): his copy may replace her bag, and with it these steps (mp_world_open_drop)
    if (mt_fh_enabled() && mt_fhn_stale(global[$ "mp_fh_ep_applied"], mt_fhn_host_ep())) { return; }
    for (var _i = 0; _i < array_length(global.mt_lf_ops); _i++) {
        var _op = global.mt_lf_ops[_i];
        if (_op.at != undefined && current_time() - _op.at < MT_LF_RESEND_MS) { continue; }
        _op.at = current_time();
        mp_emit_event({ k: "lfo", id: _op.id, o: _op.o, it: _op.it, n: _op.n, ep: global[$ "mp_fh_ep_applied"] });
    }
}

// Host: one operation of hers, once per id. take: from slots with this item (the same serialized item first, then the same
// item id); put: the game's own add (stacks, room). Confirms with what it did.
function mt_lf_on_op(_ev, _pid) {
    var _p = global.mp_partner;
    if (!is_struct(_p) || _p[$ "player_id"] != _pid || _p[$ "whost"] == true || !is_string(_ev[$ "id"])) { return; }
    if (is_string(_ev[$ "ep"]) && _ev.ep != mt_fh_epoch()) { return; } // sent to his previous start, as "he" of the purse (mp_prog_on_num_delta)
    var _n = _ev[$ "n"];
    if (!mt_is_number(_n) || floor(_n) != _n || _n <= 0 || (_ev[$ "o"] != "take" && _ev[$ "o"] != "put")
        || !mp_cslot_ok({ item: _ev[$ "it"], count: _n }) || !is_struct(_ev[$ "it"])) { mp_probe("lf_bad"); return; }
    var _dn = global.mt_lf_done[$ _ev.id];
    var _g = is_array(_dn) ? _dn[0] : undefined;
    if (_g == undefined) {
        try { _g = (_ev.o == "take") ? mt_lf_take(_ev.it, _n) : _n - LOST_AND_FOUND.add(deserialize_live_item(_ev.it), _n); }
        catch (_e) { _g = 0; mp_probe("lf_bad"); } // a broken item: confirmed as nothing done, so she does not send it forever
        global.mt_lf_done[$ _ev.id] = [_g, CALENDAR.time];
    }
    mp_emit_event({ k: "lfk", to: _pid, id: _ev.id, g: _g });
}

function mt_lf_take(_it, _n) {
    var _sl = LOST_AND_FOUND.serialize();
    var _key = json_stringify(_it);
    var _left = _n;
    for (var _pass = 0; _pass < 2; _pass++) {
        for (var _i = 0; _i < array_length(_sl) && _left > 0; _i++) {
            var _s = _sl[_i], _si = _s[$ "item"];
            if (!is_struct(_si) || _s.count <= 0) { continue; }
            if (_pass == 0 ? json_stringify(_si) != _key : _si[$ "item_id"] != _it.item_id) { continue; }
            var _t = min(_s.count, _left);
            _s.count -= _t;
            _left -= _t;
            if (_s.count == 0) { _s.item = undefined; }
        }
    }
    if (_left < _n) { LOST_AND_FOUND.deserialize(_sl); }
    return _n - _left;
}

// Joiner: the host's confirmation. Her bag gives back what the host could not take, and gets back what did not fit.
function mt_lf_on_ack(_ev, _pid) {
    var _p = global.mp_partner;
    if (!is_struct(_p) || _p[$ "player_id"] != _pid || _p[$ "whost"] != true || _ev[$ "to"] != mp_client_id()) { return; }
    for (var _i = 0; _i < array_length(global.mt_lf_ops); _i++) {
        var _op = global.mt_lf_ops[_i];
        if (_op.id != _ev[$ "id"]) { continue; }
        array_delete(global.mt_lf_ops, _i, 1);
        var _g = mt_is_number(_ev[$ "g"]) ? clamp(_ev.g, 0, _op.n) : 0;
        if (_g == _op.n) { return; }
        if (_op.o == "take") { ARI.inventory.remove(try_string_to_item_id(_op.it.item_id), _op.n - _g); return; } // shortcut: if she already used it, it stays hers
        var _item = deserialize_live_item(_op.it);
        var _back = ARI.inventory.add(_item, _op.n - _g);
        if (_back > 0) { drop_item(_item, obj_ari.x, obj_ari.y); } // shortcut: one stack at her feet, count as the game drops it
        return;
    }
}

// Joiner: the host's box. Not while she asks or has it open: the answer brings the contents, her close sends hers.
function mt_lf_on_state(_ev, _pid) {
    var _p = global.mp_partner;
    if (mt_role() != "join" || !is_struct(_p) || _p[$ "player_id"] != _pid || _p[$ "whost"] != true) { return; }
    if (global.mt_lf_open != undefined || global.mt_lf_pending != undefined || !mt_lf_slots_ok(_ev[$ "sl"])) { return; }
    LOST_AND_FOUND.deserialize(_ev.sl);
}

// true: the event was ours (MpMutations.gml mp_apply_one_event).
function mt_wf_on_event(_ev, _pid) {
    var _k = _ev[$ "k"];
    if (_k == "lfq") { if (mp_is_host()) { mt_lf_on_request(_ev, _pid); } return true; }
    if (_k == "lfa") { mt_lf_on_answer(_ev, _pid); return true; }
    if (_k == "lfc") { if (mp_is_host()) { mt_lf_on_close(_ev, _pid); } return true; }
    if (_k == "lfs") { mt_lf_on_state(_ev, _pid); return true; }
    if (_k == "lfo") { if (mp_is_host()) { mt_lf_on_op(_ev, _pid); } return true; }
    if (_k == "lfk") { mt_lf_on_ack(_ev, _pid); return true; }
    return false;
}

// Every sync tick with a role (MpManager.gml mp_tick).
function mt_wf_tick() {
    if (LOST_AND_FOUND == undefined) { return; }
    mt_lf_install();
    if (mp_is_host()) {
        var _c = global.mt_lf_claim, _p = global.mp_partner;
        if (_c != undefined) {
            // a short drop keeps her claim (her close is still on its way); a new session of hers or a long absence ends it
            var _here = is_struct(_p) && _p[$ "player_id"] == _c.pid;
            if (_here) { _c.gone = undefined; } else if (_c.gone == undefined) { _c.gone = current_time(); }
            var _sess = global.mp_evsess_by_pid[$ _c.pid];
            if ((_here && _sess != undefined && _sess != _c.sid) || (_c.gone != undefined && current_time() - _c.gone >= MT_LF_GONE_MS)) { global.mt_lf_claim = undefined; }
        }
        if (global.mt_lf_claim != undefined || current_time() - global.mt_lf_poll_at < MT_LF_POLL_MS) { return; }
        global.mt_lf_poll_at = current_time();
        var _sl = LOST_AND_FOUND.serialize();
        var _sig = json_stringify(_sl);
        if (global.mt_lf_sig != _sig) { mp_emit_event({ k: "lfs", sl: _sl }); } // also the first look and the one after her close
        global.mt_lf_sig = _sig;
        return;
    }
    var _o = global.mt_lf_open;
    if (_o != undefined) {
        var _m = mt_lf_menu();
        mt_lf_diff(); // also the last moves before the close
        if (_m != undefined) {
            _o.seen = true;
            if (!is_struct(global.mp_partner)) { // the host is gone: close it, her close goes out (and waits in the list) next tick
                var _held = false, _h = mt_lf_hands();
                for (var _i = 0; _i < array_length(_h); _i++) { _held = _held || _h[_i].hand_node.get_enabled(); }
                if (_held) { _m.drop_currently_held_item(); } else { _m.close(); } // a held stack goes back into the box first
            }
        } else if (_o.seen || current_time() - _o.at >= MT_LF_MENU_MS) { mt_lf_release(); }
    }
    mt_lf_send_ops();
}

function mt_wf_snapshot_build(_snap) {
    if (mp_is_host() && LOST_AND_FOUND != undefined) { _snap.lf = LOST_AND_FOUND.serialize(); }
}

function mt_wf_snapshot_apply(_snap) {
    if (mp_is_host() || global.mt_lf_open != undefined || !mt_lf_slots_ok(_snap[$ "lf"])) { return; }
    LOST_AND_FOUND.deserialize(_snap.lf);
}

// ---------------------------------------------------------------- save (MpMenu.gml mt_modsave_data / mt_modsave_load)

function mt_lf_step_ok(_op) {
    return is_struct(_op) && is_string(_op[$ "id"]) && (_op[$ "o"] == "take" || _op[$ "o"] == "put") && is_struct(_op[$ "it"])
        && mt_is_number(_op[$ "n"]) && floor(_op.n) == _op.n && _op.n > 0 && mp_cslot_ok({ item: _op.it, count: _op.n });
}

// _live false (the mod file written outside a game save, MpMenu.gml mt_modsave_write): what the last game save held, so the
// file never says a step was applied or made while the game's save still has the box or bag from before it.
function mt_wf_save(_d, _live = true) {
    if (!_live) {
        var _sv = global[$ "mt_lf_saved"];
        if (is_struct(_sv)) { var _sk = struct_get_names(_sv); for (var _i = 0; _i < array_length(_sk); _i++) { _d[$ _sk[_i]] = _sv[$ _sk[_i]]; } }
        return;
    }
    var _saved = {};
    var _ks = struct_get_names(global.mt_lf_done);
    if (array_length(_ks) > 0) {
        var _cut = CALENDAR.time - days(MT_LF_DONE_DAYS);
        var _keep = [];
        for (var _i = 0; _i < array_length(_ks); _i++) {
            var _e = global.mt_lf_done[$ _ks[_i]];
            if (_e[1] >= _cut) { array_push(_keep, [_ks[_i], _e]); }
        }
        array_sort(_keep, function(_a, _b) { return _b[1][1] - _a[1][1]; }); // newest first
        var _out = {};
        for (var _i = 0; _i < min(array_length(_keep), MT_LF_DONE_MAX); _i++) { _out[$ _keep[_i][0]] = _keep[_i][1]; }
        global.mt_lf_done = _out;
        if (array_length(struct_get_names(_out)) > 0) { _saved.lfdone = _out; }
    }
    if (array_length(global.mt_lf_ops) > 0) {
        var _ops = [];
        for (var _i = 0; _i < array_length(global.mt_lf_ops); _i++) {
            var _op = global.mt_lf_ops[_i];
            array_push(_ops, { id: _op.id, o: _op.o, it: _op.it, n: _op.n });
        }
        _saved.lfops = _ops;
        _saved.lfopn = global.mt_lf_opn;
    }
    global.mt_lf_saved = _saved;
    var _sk2 = struct_get_names(_saved);
    for (var _i = 0; _i < array_length(_sk2); _i++) { _d[$ _sk2[_i]] = _saved[$ _sk2[_i]]; }
}

function mt_wf_load(_data) {
    global.mt_lf_claim = undefined; global.mt_lf_pending = undefined; global.mt_lf_open = undefined; global.mt_lf_base = undefined;
    global.mt_lf_sig = undefined; global.mt_lf_last = undefined;
    global.mt_lf_done = {}; global.mt_lf_ops = []; global.mt_lf_opn = 0; global.mt_lf_saved = {};
    if (!is_struct(_data)) { return; }
    var _dn = _data[$ "lfdone"];
    if (is_struct(_dn)) {
        var _ks = struct_get_names(_dn);
        for (var _i = 0; _i < array_length(_ks); _i++) {
            var _e = _dn[$ _ks[_i]];
            if (is_array(_e) && array_length(_e) == 2 && mt_is_number(_e[0]) && mt_is_number(_e[1])) { global.mt_lf_done[$ _ks[_i]] = _e; }
        }
    }
    var _ops = _data[$ "lfops"];
    for (var _i = 0; is_array(_ops) && _i < array_length(_ops); _i++) {
        if (mt_lf_step_ok(_ops[_i])) { array_push(global.mt_lf_ops, { id: _ops[_i].id, o: _ops[_i].o, it: _ops[_i].it, n: _ops[_i].n, at: undefined }); }
    }
    if (mt_is_number(_data[$ "lfopn"])) { global.mt_lf_opn = _data.lfopn; }
    global.mt_lf_saved = undefined;
    mt_wf_save({}); // what this file holds is what the game's save holds
}
