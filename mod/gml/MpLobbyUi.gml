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

// Open the lobby of the title for a role ("host" or "join"). A remote.json left from the last session must not be taken for the other
// player's state of now (it would make an older host out of a new one), so it goes first; the relay writes a fresh one.
function mt_lobby_title_open(_role) {
    var _rt = __mt_runtime();
    _rt.tl_hdr = undefined;
    _rt.tl_hdr_read = false;
    _rt.tl_quiet_until = current_time() + MT_LOBBY_QUIET_MS; // a partner of an older build may be there; the first read of remote.json tells
    var _f = mp_dir() + "/remote.json";
    if (file_exists(_f)) { file_delete(_f); }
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
            _l = mt_lobby_step(_l, mt_lobby_peer_ev(_p, mp_client_id()));
            global.mp_lobby_title = _l;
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
    var _f = mp_dir() + "/out.json";
    if (file_exists(_f)) { file_delete(_f); }
}
