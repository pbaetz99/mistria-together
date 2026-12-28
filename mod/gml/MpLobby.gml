// Lobby, pure part (docs/PLAN-LOBBY.md): the rule table, the check of what the partner sends, and the state machine of the
// waiting room. No game call and no global in this file, and no == across types: tests/gml/lobby.test.js runs it offline
// (node --test tests/gml/). MpLobbyRun.gml feeds it in the session (state block, Co-op tab); the title flow follows (plan, section 9).

#macro MT_LOBBY_V 1
#macro MT_LOBBY_KICK_CHARS 32  // a player id has 16 (mp_client_id); longer text from the partner is not an id
#macro MT_LOBBY_NUM_MAX 9007199254740992  // 2^53: a number above it (or not finite) would not survive the block we send back

// The rules the host sets for both players. def: what holds without a block (an older host), so the behaviour from before the
// rule existed. hdef: the default of a new host with no config key yet. cfg: the key in his config (none: not configurable yet).
// opts: the allowed texts of a choice; a rule without opts is a switch. A later step adds its rule as one line.
// A rule that is a number needs min and max here and the clamp in mt_rules_clean; it comes with the first such rule.
// join: the net part in the game enforces it (native/net session.c, S17b): code = anyone with the invite code, friends = Steam friends,
// invite = only invited players and the partner who joined last (F8: the default of a new host). def "code": an older host's behaviour.
function mt_rules_spec() {
    return {
        npc:        { def: true,  hdef: true,  cfg: "npc_sync3" },              // villagers the same on both screens
        join:       { def: "code", hdef: "invite", cfg: "join_right", opts: ["code", "friends", "invite"], farm: false }, // who may join this host (his, not the farm's)
        scene_solo: { def: false, hdef: true,  cfg: "scene_solo" },             // "Play alone" as the way out of a scene wait (E15)
        chat:       { def: false, hdef: true,  cfg: "chat" },                   // chat between both players (MpChat.gml, S52); an older host has none
        chests:     { def: true,  hdef: true,  cfg: "chests_anywhere" },        // new chests outside the vanilla rooms (MpChests.gml, 5.5.6)
        unlocks:    { def: true,  hdef: true,  cfg: "share_unlocks" },          // recipes and cosmetics for both (MpUnlocks.gml, 5.5.12)
        // hearts and romance each player's own or shared (MpRomance.gml, U2). when "new": fixed when the farm is made, the config holds
        // the choice for new farms (mt_rule_farm_value)
        hearts:     { def: "own", hdef: "own", cfg: "hearts", opts: ["own", "shared"], when: "new" },
        bed:        { def: false, hdef: false, cfg: "bed" },                    // the married players' bed option (MpDay.gml, B-31): off unless the host turns it on
        // AP-19: rules that were fixed until 1.0, each with that behaviour as its default
        pause:      { def: "any", hdef: "any", cfg: "pause_rule", opts: ["any", "host"] }, // whose Esc menu stops the clock: either player's (5.5.10) or only the host's (MpPause.gml)
        scene_wait: { def: true,  hdef: true,  cfg: "scene_wait" },             // a shared scene waits for both (MpIntro.gml); off: it starts for whoever is there
        scene_tp:   { def: true,  hdef: true,  cfg: "scene_tp" },               // the offer to travel to a waiting partner (MpSceneTp.gml); off: only the hint
        bed_rest:   { def: true,  hdef: true,  cfg: "bed_rest" },               // waiting in bed refills energy and health (MpDay.gml)
        craft_time: { def: true,  hdef: true,  cfg: "craft_time" },             // time passes while cooking and crafting (MpDay.gml); off: no clock moves for either player
        fest:       { def: "competitive", hdef: "competitive", cfg: "fest", opts: ["competitive", "team"] }, // festivals against each other or as a team (AP-20)
        house2:     { def: true,  hdef: true,  cfg: "house2" },                 // the carpenter sells a second house (MpHouse2.gml, AP-34)
        mine_down:  { def: true,  hdef: true,  cfg: "mine_down" },              // a ladder down in the mine needs both players (MpMine.gml); off: whoever uses it takes both
        kids_grow:  { def: true,  hdef: true,  cfg: "kids_grow" },              // the farm's children grow up, need care, help (MpKidsGrow.gml, AP-41)
    };
}

// ---- the rules of one farm (U1): kept in the host's sidecar (MpMenu.gml mt_modsave_data), the config is the choice for new farms ----

// The rules a loaded farm brings: its saved value per rule, else the current one in _cur (a save without rules, from 5.5, or a broken
// value). A rule fixed when the farm was made (when "new", it has its own field) and every rule the host set on the title this time
// (_touched: he chose it in the lobby, the guest saw it) keep _cur, and so does a rule of the host, not of the farm (farm false: join,
// which the net part reads from his control file). Always a new struct.
function mt_rules_farm_load(_saved, _cur, _touched) {
    var _spec = mt_rules_spec();
    var _out  = mt_rules_clean(_cur);
    var _keys = struct_get_names(_spec);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _k = _keys[_i];
        var _v = is_struct(_saved) ? _saved[$ _k] : undefined;
        var _keep = !mt_rule_of_farm(_spec[$ _k]) || (is_struct(_touched) && _touched[$ _k] == true);
        if (!_keep && mt_rule_valid(_spec[$ _k], _v)) { _out[$ _k] = _v; }
    }
    return _out;
}

// The farm keeps this rule in its rules block: not one fixed when the farm was made (it has its own field) nor one of the host's own.
function mt_rule_of_farm(_s) {
    return (_s[$ "when"] ?? "any") != "new" && _s[$ "farm"] != false;
}

// The saved keys this build does not know (a newer build wrote them): never applied, written back as they were, so going back to an
// older build does not drop a choice.
function mt_rules_farm_extra(_saved) {
    var _out = {};
    if (!is_struct(_saved)) { return _out; }
    var _spec = mt_rules_spec();
    var _keys = struct_get_names(_saved);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        if (!is_struct(_spec[$ _keys[_i]])) { _out[$ _keys[_i]] = _saved[$ _keys[_i]]; }
    }
    return _out;
}

// The block for the sidecar: the unknown keys, then the farm's clean rules over them.
function mt_rules_farm_save(_rules, _extra) {
    var _spec = mt_rules_spec();
    var _out  = mt_rules_farm_extra(_extra);
    var _r    = mt_rules_clean(_rules);
    var _keys = struct_get_names(_r);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        if (mt_rule_of_farm(_spec[$ _keys[_i]])) { _out[$ _keys[_i]] = _r[$ _keys[_i]]; }
    }
    return _out;
}

// The rule keys in one fixed order (a GML struct has none: the host's page and the joiner's showed them differently).
function mt_rules_keys() {
    var _k = struct_get_names(mt_rules_spec());
    array_sort(_k, true);
    return _k;
}

// The value of rule _key on a farm: a rule fixed with the farm (when "new") keeps the farm's own value _saved once it has a valid one;
// otherwise (a new farm, or a rule for any time) the current choice _now, or the default of a new host.
function mt_rule_farm_value(_key, _saved, _now) {
    var _s = mt_rules_spec()[$ _key];
    if (!is_struct(_s)) { return undefined; }
    if ((_s[$ "when"] ?? "any") == "new" && mt_rule_valid(_s, _saved)) { return _saved; }
    return mt_rule_valid(_s, _now) ? _now : _s.hdef;
}

function mt_lobby_true(_v) {
    return typeof(_v) == "bool" && _v;
}

// A whole number from the partner, or _bad: not a number, negative, not finite or too large to send back.
function mt_lobby_int(_v, _bad) {
    return (mt_is_number(_v) && _v >= 0 && _v <= MT_LOBBY_NUM_MAX) ? floor(_v) : _bad;
}

// Is _v a value this rule takes: a bool for a switch, one of opts for a choice.
function mt_rule_valid(_s, _v) {
    return (_s[$ "opts"] == undefined) ? (typeof(_v) == "bool") : (is_string(_v) && array_contains(_s.opts, _v));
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
        _out[$ _k] = mt_rule_valid(_s, _v) ? _v : _s.def;
    }
    return _out;
}

// The host's own rules from his flat config: per key the value under its config key if it is valid, else the default of a new host.
// A rule without a config key always has its default. Always a new struct.
function mt_rules_from_config(_src) {
    var _spec = mt_rules_spec();
    var _keys = struct_get_names(_spec);
    var _out  = {};
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _k = _keys[_i];
        var _s = _spec[$ _k];
        var _c = _s[$ "cfg"];
        var _v = (is_string(_c) && is_struct(_src)) ? _src[$ _c] : undefined;
        _out[$ _k] = mt_rule_valid(_s, _v) ? _v : _s.hdef;
    }
    return _out;
}

// The rules as flat config keys, for mmapi_config_write: only rules that have a config key.
function mt_rules_to_config(_rules) {
    var _spec  = mt_rules_spec();
    var _keys  = struct_get_names(_spec);
    var _clean = mt_rules_clean(_rules);
    var _out   = {};
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _c = _spec[$ _keys[_i]][$ "cfg"];
        if (is_string(_c)) { _out[$ _c] = _clean[$ _keys[_i]]; }
    }
    return _out;
}

// The partner's lobby block from their state, made safe. undefined: there is none this build can read (no block, an older
// build, a phase of a newer one, no lobby id), and the flow of today applies. _from_host: only a host's block carries the
// phase, the rules and a removal; whatever a guest puts into those fields is not read. sid: the id of the lobby (host: his own,
// guest: the one she is in).
function mt_lobby_read(_raw, _from_host) {
    if (!is_struct(_raw) || !mt_is_number(_raw[$ "v"]) || _raw.v < 1) { return undefined; }
    var _rdy = mt_lobby_true(_raw[$ "rdy"]);
    if (!_from_host) {
        return { v: MT_LOBBY_V, rdy: _rdy, seen: mt_lobby_int(_raw[$ "seen"], -1), sid: mt_lobby_int(_raw[$ "sid"], 0) };
    }
    var _ph  = _raw[$ "ph"];
    var _sid = mt_lobby_int(_raw[$ "sid"], 0);
    if (!is_string(_ph) || !array_contains(["open", "start", "run"], _ph) || _sid < 1) { return undefined; }
    var _kick = _raw[$ "kick"];
    return {
        v: MT_LOBBY_V, rdy: _rdy, ph: _ph, sid: _sid,
        seq:   mt_lobby_int(_raw[$ "seq"], 0),
        rules: mt_rules_clean(_raw[$ "rules"]),
        kick:  (is_string(_kick) && string_length(_kick) <= MT_LOBBY_KICK_CHARS) ? _kick : "",
    };
}

// A fresh lobby for one side (plan, section 2). Host: st alone / gather / start / run, sid = id of this lobby, seq = revision
// of his rules, kick = the removed player's id, here = a guest with a block is in the lobby, ok = she is ready in this lobby on
// the current rules. Joiner: st seek / legacy / gather / start / run / removed, rdy, sid = the lobby she is in (-1: none),
// seen = the revision she saw. why: reason of the last step for the hint line.
// _seed (host): the wall clock time he opens the lobby as a whole number, so that no two of his lobbies share an id; the
// caller reads the clock, this file stays pure. The id also goes into the head of every world copy (mt_lobby_world_ok).
function mt_lobby_new(_role, _seed) {
    var _host = is_string(_role) && _role == "host";
    var _sid  = _host ? max(1, mt_lobby_int(_seed, 1)) : -1;
    return { role: _host ? "host" : "join", st: _host ? "alone" : "seek", sid: _sid, seq: 1, kick: "", here: false, ok: false, rdy: false, seen: -1, why: "" };
}

// One event, one new struct; the old one is left alone. Events (_ev.t): peer { here, got, pid, me, lb } (lb from
// mt_lobby_read; got: a state of the partner was read, not only "connected" in the status), ready { on }, start, back, world,
// rules, kick { pid }. Anything else changes nothing. here false means the partner is gone for real (no peer in the status, or
// a stale state), never one missed read: it lets a removed guest back in.
function mt_lobby_step(_l, _ev) {
    var _n = { role: _l.role, st: _l.st, sid: _l.sid, seq: _l.seq, kick: _l.kick, here: _l.here, ok: _l.ok, rdy: _l.rdy, seen: _l.seen, why: _l.why };
    if (!is_struct(_ev) || !is_string(_ev[$ "t"])) { return _n; }
    return (_n.role == "host") ? mt_lobby_step_host(_n, _ev) : mt_lobby_step_join(_n, _ev);
}

// _n is the fresh copy from mt_lobby_step.
function mt_lobby_step_host(_n, _ev) {
    var _t = _ev.t;
    if (_t == "peer") {
        var _lb   = mt_lobby_read(_ev[$ "lb"], false); // the step reads the guest's block itself: whoever calls it, only rdy, seen, sid count
        var _here = mt_lobby_true(_ev[$ "here"]);
        var _pid  = _ev[$ "pid"];
        // A removed guest counts as gone until her state was away once; after that she may join again on purpose.
        if (_n.kick != "" && !_here) { _n.kick = ""; }
        // An id that cannot be read keeps her out too: in doubt the removal holds.
        _n.here = _here && is_struct(_lb) && !(_n.kick != "" && (!is_string(_pid) || _pid == _n.kick));
        _n.ok   = _n.here && mt_lobby_true(_lb[$ "rdy"]) && _lb[$ "sid"] == _n.sid && _lb[$ "seen"] == _n.seq;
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
        if (is_string(_who) && _who != "" && string_length(_who) <= MT_LOBBY_KICK_CHARS) { // longer: the reader would drop it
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
    var _lb   = mt_lobby_read(_ev[$ "lb"], true); // the step reads the host's block itself, so no caller can hand it a raw one
    var _me   = _ev[$ "me"];
    var _here = mt_lobby_true(_ev[$ "here"]);
    _n.why = "";
    if (!_here || !is_struct(_lb)) {
        // No host, or no block we can read. Older build (legacy: the waiting page of today, any copy) only once a state of his
        // was read, and only if no host block was read in this connection: a block that turns unreadable later (a newer phase)
        // must not open the sid binding, so she waits (seek, no copy fits). Between "connected" and his first state nothing is
        // known, so seek too. Only a host who is gone for real lets go of the lobby she was in.
        var _old = _here && mt_lobby_true(_ev[$ "got"]) && _n.sid == -1;
        _n.st  = _old ? "legacy" : "seek";
        _n.rdy = false;
        if (!_here) { _n.seen = -1; _n.sid = -1; }
        return _n;
    }
    if (_lb.kick != "" && is_string(_me) && _lb.kick == _me) { _n.st = "removed"; _n.rdy = false; return _n; }
    if (_lb.sid != _n.sid) {
        // Another lobby (he closed and opened again): her ready belonged to the old one.
        _n.sid  = _lb.sid;
        _n.rdy  = false;
        _n.seen = -1;
    }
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

// Joiner: may she start on the world copy whose head carries _sid? Only on one written in the lobby she is in, and only once
// the host has started: a copy left over from an earlier session would put her on an old world. legacy (an older host, no
// id anywhere): any copy, as today.
function mt_lobby_world_ok(_l, _sid) {
    if (_l.role != "join") { return false; }
    if (_l.st == "legacy") { return true; }
    return (_l.st == "start" || _l.st == "run") && mt_is_number(_sid) && _sid == _l.sid;
}

// Our block for the state we send. undefined: nothing to say (a joiner who has not seen a host's block yet, or was removed),
// and on the title no state is written at all.
function mt_lobby_block(_l, _rules) {
    if (_l.role == "host") {
        return { v: MT_LOBBY_V, rdy: true, ph: (_l.st == "start" || _l.st == "run") ? _l.st : "open", sid: _l.sid, seq: _l.seq, rules: mt_rules_clean(_rules), kick: _l.kick };
    }
    if (_l.st != "gather" && _l.st != "start" && _l.st != "run") { return undefined; }
    return { v: MT_LOBBY_V, rdy: _l.rdy, seen: _l.seen, sid: _l.sid };
}

// ---- the channel on the title (package B2; the file side is MpLobbyUi.gml) ----

// A state written on the title screen carries ti = 1 (the number; a text, a bool or a missing field does not count). The reader of the
// session leaves such a state out of the partners: it has no place, clock or calendar (docs/PLAN-LOBBY.md 0.3 and 3.2). Not decided
// by a missing location_id: the minimal state of a sleeping partner has location_id -1 and is a real partner.
function mt_lobby_is_title(_s) {
    return is_struct(_s) && mt_is_number(_s[$ "ti"]) && _s.ti == 1;
}

// The states of remote.json split in two: game (what mp_read_state goes on with: us, and every other player's state of a running
// game) and title (the first title state of the other player, or undefined). Our own state always stays in game.
function mt_lobby_split(_players, _me) {
    var _out = { game: [], title: undefined };
    for (var _i = 0; _i < array_length(_players); _i++) {
        var _s = _players[_i];
        if (is_struct(_s) && string(_s[$ "player_id"]) != _me && mt_lobby_is_title(_s)) {
            if (_out.title == undefined) { _out.title = _s; }
        } else {
            array_push(_out.game, _s);
        }
    }
    return _out;
}

// The state a player writes on the title: only who, which build, a counter that moves with every write, the marker and the block.
// undefined when there is no block to send (mt_lobby_block): then nothing is written.
// _hello_sid: the lobby id from the head of the world copy the relay delivered. The host's relay passes states on only to a session that
// has sent one, so a joiner who has read no block of his yet (seek, or legacy from a leftover state) could never read it. A head with
// a lobby id means the host has the block, so she says hello: a block of a guest who is not ready, in the lobby she names. Not in
// removed, and never over a block of the host she has read.
function mt_lobby_title_state(_l, _rules, _pid, _mver, _t, _hello_sid = -1) {
    var _b = mt_lobby_block(_l, _rules);
    if (!is_struct(_b) && _l.role == "join" && (_l.st == "seek" || _l.st == "legacy") && mt_is_number(_hello_sid) && _hello_sid >= 1 && _hello_sid <= MT_LOBBY_NUM_MAX) {
        _b = { v: MT_LOBBY_V, rdy: false, seen: -1, sid: floor(_hello_sid) };
    }
    if (!is_struct(_b)) { return undefined; }
    return { player_id: _pid, mver: _mver, sv: 2, t: _t, ti: 1, lb: _b };
}

// The event for mt_lobby_step from the other player's state (any kind), or undefined for nobody. The step reads the block itself.
function mt_lobby_peer_ev(_p, _me) {
    var _here = is_struct(_p);
    return { t: "peer", here: _here, got: _here, pid: _here ? string(_p[$ "player_id"]) : "", me: _me, lb: _here ? _p[$ "lb"] : undefined };
}

// What of a block makes a state due at once when it changes: phase, revision, readiness, seen revision and lobby id. "" without a block.
function mt_lobby_sig_of(_b) {
    if (!is_struct(_b)) { return ""; }
    return string(_b[$ "ph"]) + "/" + string(_b[$ "seq"]) + "/" + string(_b[$ "rdy"]) + "/" + string(_b[$ "seen"]) + "/" + string(_b[$ "sid"]);
}

// The other player's state is one of a build that knows no lobby: a state of a running game without a readable block (an older build in the
// world, B1 sends its block in every state). It does not filter "ti", so a title state sent to it would count as a partner there (bed, day
// end and scenes blocked, "progress ghost failed"; plan 1.5). Nobody there is not old.
function mt_lobby_peer_is_old(_p) {
    return is_struct(_p) && !mt_lobby_is_title(_p) && !is_struct(mt_lobby_read(_p[$ "lb"], false));
}
