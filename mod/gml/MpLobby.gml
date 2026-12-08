// Lobby, pure part (docs/PLAN-LOBBY.md): the rule table, the check of what the partner sends, and the state machine of the
// waiting room. No game call and no global in this file, and no == across types: tests/gml/lobby.test.js runs it offline
// (node --test tests/gml/). Nothing calls it yet; the title flow, the state and the Co-op tab follow (plan, section 9).

#macro MT_LOBBY_V 1
#macro MT_LOBBY_KICK_CHARS 32  // a player id has 16 (mp_client_id); longer text from the partner is not an id

// The rules the host sets for both players. def: what holds without a block (an older host), so the behaviour from before the
// rule existed. opts: the allowed texts of a choice; a rule without opts is a switch. A later step adds its rule as one line.
function mt_rules_spec() {
    return {
        npc:  { def: true },                              // villagers the same on both screens (the host's config key npc_sync3)
        join: { def: "code", opts: ["code", "partner"] }, // who may join: anyone with the invite code, or the bound partner only
    };
}

function mt_lobby_true(_v) {
    return typeof(_v) == "bool" && _v;
}

// The partner's rules made safe: only keys of the table, each with the right type and an allowed value, else the default.
// Always a new struct.
function mt_rules_clean(_raw) {
    var _spec = mt_rules_spec();
    var _keys = struct_get_names(_spec);
    var _out  = {};
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _k  = _keys[_i];
        var _s  = _spec[$ _k];
        var _v  = is_struct(_raw) ? _raw[$ _k] : undefined;
        var _ok = (_s[$ "opts"] == undefined) ? (typeof(_v) == "bool") : (is_string(_v) && array_contains(_s.opts, _v));
        _out[$ _k] = _ok ? _v : _s.def;
    }
    return _out;
}

// The partner's lobby block from their state, made safe. undefined: there is none this build can read (no block, an older
// build, a phase of a newer one), and the flow of today applies. _from_host: only a host's block carries the phase, the rules
// and a removal; whatever a guest puts into those fields is not read.
function mt_lobby_read(_raw, _from_host) {
    if (!is_struct(_raw) || !mt_is_number(_raw[$ "v"]) || _raw.v < 1) { return undefined; }
    var _rdy = mt_lobby_true(_raw[$ "rdy"]);
    if (!_from_host) {
        return { v: MT_LOBBY_V, rdy: _rdy, seen: mt_is_number(_raw[$ "seen"]) ? floor(_raw.seen) : -1 };
    }
    var _ph = _raw[$ "ph"];
    if (!is_string(_ph) || !array_contains(["open", "start", "run"], _ph)) { return undefined; }
    var _seq  = _raw[$ "seq"];
    var _kick = _raw[$ "kick"];
    return {
        v: MT_LOBBY_V, rdy: _rdy, ph: _ph,
        seq:   (mt_is_number(_seq) && _seq >= 0) ? floor(_seq) : 0,
        rules: mt_rules_clean(_raw[$ "rules"]),
        kick:  (is_string(_kick) && string_length(_kick) <= MT_LOBBY_KICK_CHARS) ? _kick : "",
    };
}

// A fresh lobby for one side (plan, section 2). Host: st alone / gather / start / run, seq = revision of his rules, kick = the
// removed player's id, here = a guest with a block is in the lobby, ok = she is ready on the current rules. Joiner: st seek /
// legacy / gather / start / run / removed, rdy, seen = the revision she saw. why: reason of the last step for the hint line.
function mt_lobby_new(_role) {
    var _host = is_string(_role) && _role == "host";
    return { role: _host ? "host" : "join", st: _host ? "alone" : "seek", seq: 1, kick: "", here: false, ok: false, rdy: false, seen: -1, why: "" };
}

// One event, one new struct; the old one is left alone. Events (_ev.t): peer { here, pid, me, lb } (lb from mt_lobby_read),
// ready { on }, start, back, world, rules, kick { pid }. Anything else changes nothing. here false means the partner is gone
// for real (no peer in the status, or a stale state), never one missed read: it lets a removed guest back in.
function mt_lobby_step(_l, _ev) {
    var _n = { role: _l.role, st: _l.st, seq: _l.seq, kick: _l.kick, here: _l.here, ok: _l.ok, rdy: _l.rdy, seen: _l.seen, why: _l.why };
    if (!is_struct(_ev) || !is_string(_ev[$ "t"])) { return _n; }
    return (_n.role == "host") ? mt_lobby_step_host(_n, _ev) : mt_lobby_step_join(_n, _ev);
}

// _n is the fresh copy from mt_lobby_step.
function mt_lobby_step_host(_n, _ev) {
    var _t = _ev.t;
    if (_t == "peer") {
        var _lb   = _ev[$ "lb"];
        var _here = mt_lobby_true(_ev[$ "here"]);
        var _pid  = _ev[$ "pid"];
        // A removed guest counts as gone until her state was away once; after that she may join again on purpose.
        if (_n.kick != "" && !_here) { _n.kick = ""; }
        _n.here = _here && is_struct(_lb) && !(_n.kick != "" && is_string(_pid) && _pid == _n.kick);
        _n.ok   = _n.here && mt_lobby_true(_lb[$ "rdy"]) && _lb[$ "seen"] == _n.seq;
        if (_n.st == "alone" || _n.st == "gather") { _n.st = _n.here ? "gather" : "alone"; }
        _n.why = "";
    } else if (_t == "start") {
        if (_n.st == "alone" || _n.st == "gather") {
            var _can = mt_lobby_can_start(_n);
            _n.why = _can ? "" : "not_ready";
            if (_can) { _n.st = "start"; }
        }
    } else if (_t == "back") {
        if (_n.st == "start") { _n.st = _n.here ? "gather" : "alone"; _n.why = ""; }
    } else if (_t == "world") {
        if (_n.st == "start") { _n.st = "run"; _n.why = ""; }
    } else if (_t == "rules") {
        _n.seq += 1; // nobody has seen the new rules yet
        _n.ok   = false;
        _n.why  = "";
    } else if (_t == "kick") {
        var _who = _ev[$ "pid"];
        if (is_string(_who) && _who != "") {
            _n.kick = _who;
            _n.here = false;
            _n.ok   = false;
            _n.why  = "";
            if (_n.st == "gather") { _n.st = "alone"; }
        }
    }
    return _n;
}

// _n is the fresh copy from mt_lobby_step.
function mt_lobby_step_join(_n, _ev) {
    if (_n.st == "removed") { return _n; } // final: only a new lobby (Join a farm again) leaves it
    if (_ev.t == "ready") {
        if (_n.st == "gather") { _n.rdy = mt_lobby_true(_ev[$ "on"]); _n.why = ""; }
        return _n;
    }
    if (_ev.t != "peer") { return _n; }
    var _lb = _ev[$ "lb"];
    var _me = _ev[$ "me"];
    _n.why = "";
    if (!mt_lobby_true(_ev[$ "here"]) || !is_struct(_lb) || !is_string(_lb[$ "ph"])) {
        // No host, or a host without a host's block (an older build: the waiting page of today).
        _n.st   = mt_lobby_true(_ev[$ "here"]) ? "legacy" : "seek";
        _n.rdy  = false;
        _n.seen = -1;
        return _n;
    }
    if (_lb.kick != "" && is_string(_me) && _lb.kick == _me) { _n.st = "removed"; _n.rdy = false; return _n; }
    if (_lb.seq != _n.seen) {
        // New rules: nobody starts under rules they have not seen.
        if (_n.rdy) { _n.why = "rules"; }
        _n.rdy  = false;
        _n.seen = _lb.seq;
    }
    _n.st = (_lb.ph == "open") ? "gather" : _lb.ph;
    return _n;
}

// Host: Start is free when nobody else is in the lobby (she can join the running farm later) or the guest is ready on the
// current rules.
function mt_lobby_can_start(_l) {
    return _l.role == "host" && (_l.st == "alone" || (_l.st == "gather" && _l.ok));
}

// Our block for the state we send. undefined: nothing to say (a joiner who has not seen a host's block yet, or was removed),
// and on the title no state is written at all.
function mt_lobby_block(_l, _rules) {
    if (_l.role == "host") {
        return { v: MT_LOBBY_V, rdy: true, ph: (_l.st == "start" || _l.st == "run") ? _l.st : "open", seq: _l.seq, rules: _rules, kick: _l.kick };
    }
    if (_l.st != "gather" && _l.st != "start" && _l.st != "run") { return undefined; }
    return { v: MT_LOBBY_V, rdy: _l.rdy, seen: _l.seen };
}
