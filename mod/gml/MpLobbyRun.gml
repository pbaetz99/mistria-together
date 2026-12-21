// Lobby in the session (docs/PLAN-LOBBY.md, package B1): the host's rules travel in the block "lb" of every state, the joiner
// takes them over (global.mp_rules, read through mt_rule in MpMenu.gml). The title screen part is MpLobbyUi.gml.
// The pure logic is MpLobby.gml; this file only holds the one automaton of the session and feeds it.

global.mp_lobby_run = global[$ "mp_lobby_run"];  // the automaton of this session (host or joiner), undefined with the role off
global.mp_rules     = global[$ "mp_rules"];      // joiner: the rules of the host's last readable block, undefined = none yet

// The automaton for the current role. A host who reaches the world without a lobby screen gets a fresh lobby that is
// already running (plan, section 2: events start and world); a role change makes a new one (mt_lobby_run_reset).
function mt_lobby_run() {
    var _role = mt_role();
    if (_role != "host" && _role != "join") { global.mp_lobby_run = undefined; return undefined; }
    var _l = global.mp_lobby_run;
    if (is_struct(_l) && _l.role == _role) { return _l; }
    var _t = global[$ "mp_lobby_title"];
    if (is_struct(_t) && _t.role == _role) {
        // The lobby of the title goes on in the world: the same id, so her ready and the head of his world copies still match (MpLobbyUi.gml).
        _l = mt_lobby_step(_t, { t: "world" });
        if (_role == "host") { _l.st = "run"; } // the step's own fresh copy; a host is in the world whatever the title left
        mt_lobby_title_close();
    } else {
        _l = mt_lobby_new(_role, floor(date_current_datetime() * 86400)); // wall clock seconds: the lobby id of this host session
        if (_role == "host") { _l = mt_lobby_step(mt_lobby_step(_l, { t: "start" }), { t: "world" }); }
    }
    global.mp_lobby_run = _l;
    return _l;
}

function mt_lobby_run_step(_ev) {
    var _l = mt_lobby_run();
    if (_l != undefined) { global.mp_lobby_run = mt_lobby_step(_l, _ev); }
}

// Role changed or session over: nothing of the old lobby, and no rules of an old host, may stay.
function mt_lobby_run_reset() {
    global.mp_lobby_run = undefined;
    global.mp_rules     = undefined;
}

// The host changed a rule: nobody has seen the new revision yet.
function mt_lobby_run_rules_changed() {
    var _t = global[$ "mp_lobby_title"];
    if (is_struct(_t) && _t.role == "host") { global.mp_lobby_title = mt_lobby_step(_t, { t: "rules" }); return; } // on the title (Farm rules of the lobby)
    mt_lobby_run_step({ t: "rules" });
}

// Every read of the partner's state (mp_read_state). The joiner takes the rules of the host's block, or the defaults without one (an
// older host: none read). No partner (gone, stale, file missing): her last rules stay, so "Play alone" still works while the host is away; a
// joiner who never read a block (Continue without the host) has none, so the defaults ("Play alone" off), docs/PLAN-LOBBY.md 4.2.
function mt_lobby_run_peer() {
    try {
        var _l = mt_lobby_run();
        if (_l == undefined) { return; }
        var _p    = global.mp_partner;
        var _here = (_p != undefined);
        mt_lobby_run_step(mt_lobby_peer_ev(_p, mp_client_id()));
        if (_l.role != "join" || !_here) { return; }
        var _hb = mt_lobby_read(_p[$ "lb"], true);
        global.mp_rules = is_struct(_hb) ? _hb.rules : undefined; // an older host: none read, mt_rule gives the defaults
    } catch (_e) { mp_prog_err("lobby", _e); } // never stops the read of the villagers and the clock that follows
}

// The head of a world copy carries the rules (the joiner has them before her first tick in the world). undefined: lab, an older build.
function mt_lobby_run_head() {
    if (global[$ "mp_lab_noblock"] == true) { return undefined; }
    var _l = mt_lobby_run();
    return { rules: mt_rules_clean(__mt_runtime().rules), sid: (_l != undefined) ? _l.sid : -1 };
}

// The joiner applies the rules of a world copy. A head without rules (an older host) leaves hers alone, and so does a copy of
// another lobby than the one whose block she reads (an old copy left over); before her first block (sid -1) any copy counts.
function mt_lobby_run_head_apply(_head) {
    if (mt_role() != "join" || !is_struct(_head) || !is_struct(_head[$ "rules"]) || !mt_is_number(_head[$ "sid"])) { return; }
    var _l = mt_lobby_run();
    if (_l == undefined || (_l.sid != -1 && _l.sid != _head.sid)) { return; }
    global.mp_rules = mt_rules_clean(_head.rules);
    show_debug_message("[MT] rules from the world copy: npc=" + string(global.mp_rules.npc) + " scene_solo=" + string(global.mp_rules.scene_solo));
}

// Our block for the state we send, or undefined. mp_lab_lb_fake and mp_lab_noblock are lab switches (MpLab.gml): a hostile block,
// and an older build that sends none.
function mt_lobby_run_block() {
    var _fake = global[$ "mp_lab_lb_fake"];
    if (_fake != undefined) { return _fake; }
    if (global[$ "mp_lab_noblock"] != undefined && global.mp_lab_noblock != false) { return undefined; }
    try {
        var _l = mt_lobby_run();
        return (_l == undefined) ? undefined : mt_lobby_block(_l, __mt_runtime().rules);
    } catch (_e) { mp_prog_err("lobby", _e); return undefined; } // no block, but the state still goes out
}

// What of the block makes a state due at once: a change of phase, revision, readiness or lobby id (the rules ride with the revision).
function mt_lobby_run_sig() {
    return mt_lobby_sig_of(mt_lobby_run_block());
}
