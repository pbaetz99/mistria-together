// Lobby on the title screen, the channel only (docs/PLAN-LOBBY.md, package B2): write our state while the title is up, read the
// other player's, feed the automaton. No picture yet (B3). On the title the mod tick does not run (MpTitle.gml), so the title tick
// (mt_title_tick) calls mt_lobby_tick. The pure part (what the state is, what the reader of the session leaves out) is MpLobby.gml.

#macro MT_LOBBY_PEER_MS 200  // the title reads remote.json this often; the host's rules and "ready" reach the screen within a quarter second

global.mp_lobby_title = global[$ "mp_lobby_title"];  // the automaton of the title (host or joiner); undefined = nothing is written. B3 sets it, the lab too
global.mp_title_peer  = global[$ "mp_title_peer"];   // the other player's title state in a running game's reader (mp_read_state), for B6; not a partner

// The other player's state from remote.json, fresh ones only; undefined for nobody. Any kind of state: the automaton reads the block.
function mt_lobby_peer() {
    var _file = mp_dir() + "/remote.json";
    if (!file_exists(_file)) { return undefined; }
    var _d = undefined;
    try { _d = json_parse(read_text_file(_file)); } catch (_e) { return undefined; } // caught mid-write: the next round reads it again
    if (!is_struct(_d) || !is_array(_d[$ "players"])) { return undefined; }
    var _me = mp_client_id();
    for (var _i = 0; _i < array_length(_d.players); _i++) {
        var _s = _d.players[_i];
        if (is_struct(_s) && string(_s[$ "player_id"]) != _me && !mp_state_is_stale(_s)) { return _s; }
    }
    return undefined;
}

// Called every frame of the title while global.mp_lobby_title is set: read the other side, step, write our state when it is due.
// Never throws: a title that cannot show the lobby still has to work.
function mt_lobby_tick() {
    var _l = global.mp_lobby_title;
    if (!is_struct(_l)) { return; }
    try {
        if (mt_role() != _l.role) { mt_lobby_title_close(); return; }
        var _rt  = __mt_runtime();
        var _now = current_time();
        var _last = _rt[$ "tl_at"] ?? -MT_LOBBY_PEER_MS;
        if (_now - _last >= MT_LOBBY_PEER_MS || _now < _last) {
            _rt.tl_at = _now;
            _l = mt_lobby_step(_l, mt_lobby_peer_ev(mt_lobby_peer(), mp_client_id()));
            global.mp_lobby_title = _l;
        }
        mt_lobby_write(_l);
    } catch (_e) { mp_prog_err("lobby", _e); }
}

// Our title state into out.json when it is due (a change of the block, else the heartbeat, mp_out_due). No block, nothing written.
// mp_lab_noblock: the lab's older build, which sends none.
function mt_lobby_write(_l) {
    var _nb = global[$ "mp_lab_noblock"];
    var _s  = (_nb != undefined && _nb != false) ? undefined : mt_lobby_title_state(_l, __mt_runtime().rules, mp_client_id(), global[$ "mp_lab_mv"] ?? MT_VERSION, global.mp_out_t + 1);
    if (_s == undefined) { return; }
    var _sig = "ti|" + mt_lobby_sig_of(_s.lb);
    if (mp_out_due(_sig) < 0) { return; }
    global.mp_out_t += 1;
    mp_out_commit(_s, _sig);
    __mt_runtime().tl_out = true;
}

// Leaving the title lobby (role changed, Back, into the game): no more writes, and our title state goes away at once, so the other side
// does not count us as there until the stale time (MP_PARTNER_STALE_MS) is over. The game's own state replaces it after the load.
function mt_lobby_title_close() {
    global.mp_lobby_title = undefined;
    var _rt = __mt_runtime();
    if (_rt[$ "tl_out"] != true) { return; }
    _rt.tl_out = false;
    _rt.out_sig = undefined; // the first state of the game is due at once
    var _f = mp_dir() + "/out.json";
    if (file_exists(_f)) { file_delete(_f); }
}
