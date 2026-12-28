// The joiner's figure travels to the host during the session (S49 part 2a, docs/PLAN-HOSTSAVE.md section 5). One section per packet
// (relay packet kind 6, Figure/FigureParts.cs): { v, ep, s, rev, cal, f, d }. She writes a list of parts to momi_mp/fh_out.json, the
// host's relay hands each to the host's game as momi_mp/fh_in.json { key, parts }. Both files follow one rule: the writer writes only
// while the file is absent (tmp, then renamed), the reader takes it and deletes it.
// The host checks every part (epoch, section, version, counter, types, counts, known names) and files only what passed, in memory
// (mt_fh_store); the disk sees it when the host saves (mt_fh_on_saving) and once in the morning (mt_fhn_morn_write).
// A bad part is dropped whole, counts into one diag report and leaves the filed figure as it was.
// mt_fhn_accept is pure (tests/gml/farmhandnet.test.js). Switched by the config key farmhand2 (mt_fh_enabled), on by default.
// Not here: her temporary save and the title flow (S49-2b), migration (S50), applying npc and gold (S27, S30), notices (B6).

#macro MT_FHN_VER 1
#macro MT_FHN_REV_MAX 1000000000000
#macro MT_FHN_REV_STEP 1000000         // a counter may be this far above the last filed one, not further (a jump to the top would freeze the figure)
#macro MT_FHN_FIG_MAX 1048576        // one figure, all sections together (PLAN-HOSTSAVE 1.1)
#macro MT_FHN_PARTS_MAX 32           // parts in one file of the relay
#macro MT_FHN_TICK_US 2000000        // her check beat: one section per beat, so a round over all 14 takes 28 s (under 30)
#macro MT_FHN_MENU_FRAMES 30         // bag and stats are looked at this often while a chest, the bin or a shop is open
#macro MT_FHN_POLL_FRAMES 6          // the host looks for fh_in.json this often (every frame while it waits for her)
#macro MT_FHN_DAY_WAIT_US 5000000    // the host's day end waits this long for her night figure
#macro MT_FHN_SAVE_WAIT_US 2000000   // the host's journal save waits this long for her figure
#macro MT_FHN_MORN_QUIET_US 1500000  // her morning parts are written once none came for this long
#macro MT_FHN_LATE_US 10000000       // a journal save that ran out of time takes her answer this long after it
#macro MT_FHN_MORN_MAX_US 60000000   // her morning figure belongs to the night save until this long after she is ready for that day (mt_fhn_morn_window), later parts are the new day's
#macro MT_FHN_ACK_US 5000000         // parts the host has not counted this long after her last list left are sent again
#macro MT_FHN_AGAIN_MAX 5            // that often per epoch
#macro MT_FHN_NEW_MAX 2              // figures of new players filed per epoch (a partner who changes her id cannot fill the store)
#macro MT_FHN_WHOLE_US 30000000      // a new player's figure is filed without its last sections after this long (a section the check refuses must not keep her out)
#macro MT_FHN_STALE_ASKS 5           // world copies she asks for after the host changed its epoch

function mt_fhn_flags() { return ["", "eod", "morn", "bye", "new"]; }

// "c:" + 16 hex or "s:" + 32 hex: the key the relay files her parts under (never a SteamID).
function mt_fhn_valid_key(_k) {
    if (!is_string(_k)) { return false; }
    var _n = string_length(_k);
    if (!((string_copy(_k, 1, 2) == "c:" && _n == 18) || (string_copy(_k, 1, 2) == "s:" && _n == 34))) { return false; }
    for (var _i = 3; _i <= _n; _i++) {
        if (string_pos(string_char_at(_k, _i), "0123456789abcdef") == 0) { return false; }
    }
    return true;
}

// The host's view of one joiner in one epoch: base is her counter as the save had it, max the last one filed, seen the highest one
// that arrived (also a dropped one: the waits end on it; never a bag alone, which is not filed before its stats), got the parts
// taken (she compares it with what she sent, fhg), srev the counter
// per section, pend a bag waiting for its stats, wait a new player's figure until it is whole (mt_fhn_put).
function mt_fhn_host_new(_ep, _key, _base) {
    return { ep: _ep, key: _key, base: _base, max: _base, seen: _base, srev: {}, pend: undefined, got: 0, bad: 0, why: "", q: 0, size: {}, morn_at: undefined, wait: undefined };
}

// One part against the host's state _h. Pure. Returns { ok, why, s, rev, f, cal, put } and moves _h only when the part passed:
// put is undefined (a bag that waits for its stats) or { <section>: cleaned }. Bag and stats are a pair: "inv" first, then "core"
// with the same counter, filed together, so a purchase and its item go forward or back as one.
// A part that drops a name the game does not know is refused whole: the filed figure must not lose an item silently.
function mt_fhn_accept(_h, _p, _has, _sane) {
    var _r = { ok: false, why: "", s: "", rev: 0, f: "", cal: 0, put: undefined };
    if (!is_struct(_p)) { _r.why = "not a part"; return _r; }
    var _rev = _p[$ "rev"];
    if (_p[$ "v"] != MT_FHN_VER) { _r.why = "version"; return _r; }
    if (!is_string(_p[$ "ep"]) || _p.ep != _h.ep) { _r.why = "epoch"; return _r; }
    // This epoch's counter ends a wait even if the part is refused below. Not the bag: it is filed with its stats, the wait ends there.
    if (_p[$ "s"] != "inv" && mt_fh_isnum(_rev) && _rev >= 1 && _rev <= _h.max + MT_FHN_REV_STEP && _rev > _h.seen) { _h.seen = _rev; }
    var _s = _p[$ "s"];
    if (!is_string(_s) || !array_contains(mt_fh_section_names(), _s)) { _r.why = "section"; return _r; }
    _r.s = _s;
    if (!mt_fh_isnum(_rev) || _rev != floor(_rev) || _rev < 1 || _rev > MT_FHN_REV_MAX || _rev > _h.max + MT_FHN_REV_STEP || _rev < _h.max || _rev <= (_h.srev[$ _s] ?? _h.base)) { _r.why = "counter"; return _r; }
    if (!mt_fh_isnum(_p[$ "cal"]) || _p.cal < 0) { _r.why = "cal"; return _r; }
    if (!is_string(_p[$ "f"]) || !array_contains(mt_fhn_flags(), _p.f)) { _r.why = "flag"; return _r; }
    if (!is_struct(_p[$ "d"])) { _r.why = "type"; return _r; }
    if (_s == "core" && (_h.pend == undefined || _h.pend.rev != _rev)) { _r.why = "pair"; return _r; }
    if (_s == "timed" && mt_fh_timed_tbl().n == 0) { _r.why = "no list"; return _r; } // same as heard: no table, no part
    if (_s == "heard" && array_length(mt_fh_heard_names()) == 0) { _r.why = "no list"; return _r; } // else every name drops as unknown and an empty list is filed over hers
    var _fig = {};
    _fig[$ _s] = _p.d;
    var _chk = mt_fh_check(_fig, _has, _sane);
    if (_chk.bad[$ _s] != undefined) { _r.why = _chk.bad[$ _s]; return _r; }
    for (var _wi = 0; _wi < array_length(_chk.warns); _wi++) { // her hearts verdict may differ from ours: those two names drop, the rest is filed
        if (_chk.warns[_wi] != "unknown fact" && _chk.warns[_wi] != "unknown scene" && _chk.warns[_wi] != "unknown heard") { _r.why = _chk.warns[_wi]; return _r; }
    }
    if (_chk.sec[$ _s] == undefined) { _r.why = "empty"; return _r; }
    _r.ok = true; _r.rev = _rev; _r.f = _p.f; _r.cal = _p.cal;
    _h.srev[$ _s] = _rev; _h.max = _rev; _h.got += 1;
    if (_s == "inv") { _h.pend = { rev: _rev, sec: _chk.sec[$ _s] }; return _r; }
    _r.put = {};
    if (_s == "core") { _r.put[$ "inv"] = _h.pend.sec; _h.pend = undefined; }
    _r.put[$ _s] = _chk.sec[$ _s];
    return _r;
}

// ---------------------------------------------------------------- host

function mt_fhn_entry(_key) {
    var _st = mt_fh_store();
    for (var _i = 0; _i < array_length(_st); _i++) {
        var _en = _st[_i];
        if (is_struct(_en) && is_array(_en[$ "keys"]) && is_struct(_en[$ "sec"]) && array_contains(_en.keys, _key)) { return _en; }
    }
    return undefined;
}

// The state for this key in the epoch that runs now; a load or a New Game (new epoch) or another partner starts it over.
function mt_fhn_host(_key) {
    var _h = global[$ "mp_fhn_h"];
    if (_h == undefined || _h.ep != mt_fh_epoch() || _h.key != _key) {
        var _en = mt_fhn_entry(_key);
        _h = mt_fhn_host_new(mt_fh_epoch(), _key, (_en != undefined && mt_fh_isnum(_en[$ "rev"])) ? _en.rev : 0);
        global.mp_fhn_h = _h;
    }
    return _h;
}

// File what passed. The sections are the checker's rebuilt structs, never what arrived. Returns "" or why not (the caller counts
// that like a bad part, the sections before stay). A new player's figure waits in _h until it has what every later join needs
// (id, look, bag and stats); a figure with less would end each of her joins (mt_fh_snapshot_apply). And until "scenes", which goes out last
// of what every game sends (mt_fhn_round): the file is written once here and next with the host's save. A session that ended before that
// save left 4 of 15 sections as her figure: a new game, old scenes again, her hearts and skills gone (lab 12, 27.12.2026). Ends it before
// she is whole, the host never knew her and she joins as the first time.
function mt_fhn_put(_h, _r) {
    // "id" opens her first round: what an earlier game of hers left half (the host played on) must not make this one whole.
    if (_r.f == "new" && _r.put[$ "id"] != undefined) { _h.wait = undefined; _h.wait_at = undefined; }
    var _en = mt_fhn_entry(_h.key);
    var _newfig = (_en == undefined);
    if (_newfig) {
        var _nw = global[$ "mp_fhn_news"];
        if (array_length(mt_fh_store()) >= MT_FH_FIGS_MAX || (_nw != undefined && _nw.ep == _h.ep && _nw.n >= MT_FHN_NEW_MAX)) { return "store full"; }
        _en = _h.wait ?? { keys: [_h.key], name: "", rev: 0, cal: 0, gv: version_to_string(GAME_VERSION), mv: MT_VERSION, sec: {} };
    }
    // A figure carries only the key it came under: the world copy looks her up by the key bound to her connection (S49 (i)). A second
    // key (her Steam key and her address key) comes only from the host's own choice (mt_fht_ask_answer), never from an id she states.
    var _ks = struct_get_names(_r.put);
    var _total = 0;
    var _have = struct_get_names(_en.sec);
    for (var _a = 0; _a < array_length(_have); _a++) {
        if (_h.size[$ _have[_a]] == undefined) { _h.size[$ _have[_a]] = string_length(json_stringify(_en.sec[$ _have[_a]])); }
    }
    var _new = {};
    for (var _i = 0; _i < array_length(_ks); _i++) { _new[$ _ks[_i]] = string_length(json_stringify(_r.put[$ _ks[_i]])); }
    var _all = struct_get_names(_h.size);
    for (var _j = 0; _j < array_length(_all); _j++) { if (_new[$ _all[_j]] == undefined) { _total += _h.size[$ _all[_j]]; } }
    for (var _k = 0; _k < array_length(_ks); _k++) { _total += _new[$ _ks[_k]]; }
    if (_total > MT_FHN_FIG_MAX) { return "figure too big"; }
    for (var _m = 0; _m < array_length(_ks); _m++) {
        _en.sec[$ _ks[_m]] = _r.put[$ _ks[_m]];
        _h.size[$ _ks[_m]] = _new[$ _ks[_m]];
    }
    if (_r.put[$ "id"] != undefined) { _en.name = _r.put[$ "id"].name; }
    _en.rev = _r.rev; _en.cal = _r.cal; _en.eod = (_r.f == "eod");
    if (!_newfig) { return ""; }
    _h.wait = _en;
    _h.wait_at = _h[$ "wait_at"] ?? get_timer();
    if (_en.sec[$ "scenes"] == undefined && get_timer() - _h.wait_at < MT_FHN_WHOLE_US) { return ""; }
    if (_en.sec[$ "id"] == undefined || _en.sec[$ "look"] == undefined || _en.sec[$ "inv"] == undefined || _en.sec[$ "core"] == undefined) { return ""; }
    _h.wait = undefined;
    array_push(mt_fh_store(), _en);
    mt_fh_migrated(_en); // S50: her first figure on this farm (from a guest save or a New Game) is kept at once (MpFarmhand.gml)
    try { mt_owed_ranks(_en, true); } catch (_re) { mp_prog_err("owed_ranks", _re); } // MpOwed.gml
    var _nw2 = global[$ "mp_fhn_news"];
    global.mp_fhn_news = { ep: _h.ep, n: ((_nw2 != undefined && _nw2.ep == _h.ep) ? _nw2.n : 0) + 1 };
    return "";
}

// mt_fh_snapshot_part: the counter her game starts from after this copy. Never below what the host took in this epoch: a game of
// hers that ended between a bag and its stats left that bag waiting, and a new game that counted on from the filed figure used its
// counter again, so the old bag was filed with her new stats (lab HS4b).
function mt_fhn_copy_rev(_rev) {
    var _h = global[$ "mp_fhn_h"];
    var _r = mt_fh_isnum(_rev) ? _rev : 0;
    return (_h != undefined && _h.ep == mt_fh_epoch()) ? max(_r, _h.max) : _r;
}

function mt_fhn_host_part(_h, _p) {
    var _r = undefined;
    try {
        _r = mt_fhn_accept(_h, _p, mt_fh_has, mt_fh_item_sane_json);
        if (_r.ok) {
            // Her morning figure belongs to the night save only while nothing else of the new day came since: any other part closes
            // that save's file, after what her morning brought so far went in. Parts of her day before (cal) may still be on the way.
            var _sv = global[$ "mp_fhn_saved"];
            var _night = (is_struct(_sv) && _sv.open && _sv.night && _sv.ep == _h.ep && _r.cal >= _sv.cal);
            if (_night && _r.f == "morn" && get_timer() - _sv.t0 < MT_FHN_MORN_MAX_US) { _h.morn_at = get_timer(); }
            else if (_night) { // also a "morn" after the minute: she cannot hold the file open
                if (_h.morn_at != undefined) { mt_fhn_morn_write(); } else { _sv.open = false; }
            }
            var _why = (_r.put != undefined) ? mt_fhn_put(_h, _r) : "";
            if (_why != "") { _r.ok = false; _r.why = _why; _h.got -= array_length(struct_get_names(_r.put)); } // not filed, not counted (fhg)
        }
    } catch (_e) {
        _r = { ok: false, why: "threw", s: "" };
        show_debug_message("[MT] figure part: check failed: " + string(_e));
    }
    if (_r.ok) { return; }
    _h.bad += 1; _h.why = _r.why;
    // No content and no key in the log: the reason is a fixed word or key names of the section.
    show_debug_message("[MT] figure part dropped (" + string(_r.why) + (_r.s == "" ? "" : ", section " + _r.s) + "), the filed figure stays");
    mp_diag_err("figure part", string(_r.why));
}

// Take the relay's file. Returns the number of parts looked at.
function mt_fhn_host_poll() {
    var _path = mp_dir() + "/fh_in.json";
    if (!file_exists(_path)) { return 0; }
    var _d = try_read_json_file(_path, undefined, false);
    file_delete(_path);
    if (!is_struct(_d) || !mt_fhn_valid_key(_d[$ "key"]) || !is_array(_d[$ "parts"])) { return 0; }
    var _h = mt_fhn_host(_d.key);
    var _n = min(array_length(_d.parts), MT_FHN_PARTS_MAX);
    for (var _i = 0; _i < _n; _i++) { mt_fhn_host_part(_h, _d.parts[_i]); }
    return _n;
}

// mp_presence_poll (MpPresence.gml), the host's status from the relay or the net part in the game (AP-06): the key the transport
// bound to her connection (the net part: only over Steam, from her Steam identity and the farm's fh_salt), or none. Without one it
// drops every part of hers, so nothing can arrive and the host waits for nothing; and her figure goes to nobody (mt_fh_verified_key).
// The key stays in memory, never in a log.
function mt_fhn_status(_st) {
    var _k = _st[$ "peer_key"];
    global.mp_fhn_peer = mt_fhn_valid_key(_k) ? _k : undefined;
    global.mp_fhn_bound = (global.mp_fhn_peer != undefined);
}

// The net part makes her Steam key from the farm's salt in the control (mt_write_control), which carries it only from a loaded world:
// a host who started on the title, or loaded another farm, hands it over again.
function mt_fhn_salt_tick() {
    if (!instance_exists(obj_ari)) { return; }
    var _rt = __mt_runtime();
    if (_rt[$ "ctl_salt"] != mt_fh_salt()) { mt_write_control(); }
}

// The partner's state says how far her figure went out (fhr) in which epoch (fhe). Has the host got that far?
function mt_fhn_host_has(_p) {
    var _h = global[$ "mp_fhn_h"];
    if (!is_struct(_p) || !mt_fh_isnum(_p[$ "fhr"]) || _p[$ "fhe"] != mt_fh_epoch()) { return true; } // she sends no figure (switch off, older mod, other epoch)
    if (global[$ "mp_fhn_bound"] != true) { return true; }
    if (_h != undefined && _h.ep == mt_fh_epoch()) { return (_h.seen >= _p.fhr); }
    var _en = mt_fhn_entry(global[$ "mp_fhn_peer"] ?? ""); // nothing came yet in this epoch: what the save holds is what she started from
    return (_p.fhr <= ((_en != undefined && mt_fh_isnum(_en[$ "rev"])) ? _en.rev : 0));
}

// MpDay.gml, mp_partner_lets_day_end: she sleeps; the host's night waits until her figure "before the night" is here, at most 5 s.
function mt_fhn_day_ok() {
    if (!mt_fh_enabled() || !mp_is_host()) { return true; }
    var _w = global[$ "mp_fhn_day"];
    if (mt_fhn_host_has(global.mp_partner)) { global.mp_fhn_day = undefined; return true; }
    if (_w == undefined || _w.cal != CALENDAR.time) { _w = { cal: CALENDAR.time, t0: get_timer() }; global.mp_fhn_day = _w; }
    return (get_timer() - _w.t0 >= MT_FHN_DAY_WAIT_US);
}

// save.game_saving (MpBoot.gml): which file the save went to, in which epoch and on which day. The figure file of exactly this
// save may be replaced once: by her morning figure (the night's save, the autosave) or by her answer to a journal save that ran
// out of time (q). The night's save needs no q: her morning parts carry everything.
function mt_fhn_on_saving(_ctx) {
    if (!mt_fh_enabled() || mt_role() == "join") { return; } // like mt_fh_on_saving: with the switch off a save runs none of this
    try {
        var _id = mt_fh_ident(_ctx.save_path);
        var _night = (string_copy(_id, string_length(_id) - 7, 8) == "autosave");
        global.mp_fhn_saved = { path: _ctx.save_path, ep: mt_fh_epoch(), open: true, night: _night, cal: CALENDAR.time,
            q: _night ? undefined : global[$ "mp_fhn_late"], t0: get_timer(), rl: undefined };
        global.mp_fhn_late = undefined;
        var _b = _night ? mt_fhn_renown_list() : undefined;
        if (_b != undefined && array_length(_b.pending_renown_entries) > 0) { global.mp_fhn_saved.rl = _b.pending_renown_entries; }
        var _h = global[$ "mp_fhn_h"];
        if (_h != undefined) { _h.morn_at = undefined; }
    } catch (_e) { show_debug_message("[MT] figure part: save not noted: " + string(_e)); }
}

// Her renown of the day (gifts to the museum, quests) waits in her figure's list until her new day turns it into the shared number, which reaches the host as
// "p_nd". Her morning figure has the list empty, his night save may have been written without the number: loaded again, it was gone. So the list in her filed
// figure stands for what his number has not got yet: it goes with the number (mt_fhn_renown_in), and what his night save still held stays in that save's file.
function mt_fhn_renown_list() {
    var _h = global[$ "mp_fhn_h"];
    if (_h == undefined || _h.ep != mt_fh_epoch()) { return undefined; }
    var _b = (mt_fhn_entry(_h.key) ?? { sec: {} }).sec[$ "book"];
    return (is_struct(_b) && is_array(_b[$ "pending_renown_entries"])) ? _b : undefined;
}

// Host, her renown has just been added to his (MpProgress.gml mp_prog_on_num_delta).
function mt_fhn_renown_in() {
    var _b = mt_fhn_renown_list();
    if (_b != undefined) { _b.pending_renown_entries = []; }
}

// mt_fh_reset: a load, a New Game, the title. The save written before is not this game's.
function mt_fhn_reset() {
    global.mp_fhn_saved = undefined;
    global.mp_fhn_late = undefined;
}

// The store replaces the newest generation of that save's figure file: same fingerprint, no rotation. Once per save and only in
// the epoch that wrote it. A journal save after the night's is the newer save: her morning figure no longer goes to disk alone.
function mt_fhn_morn_write() {
    var _sv = global[$ "mp_fhn_saved"];
    if (!is_struct(_sv) || !_sv.open) { return false; }
    _sv.open = false;
    var _h = global[$ "mp_fhn_h"];
    if (_h != undefined) { _h.morn_at = undefined; }
    if (_sv.ep != mt_fh_epoch() || mt_role() == "join") { return false; }
    var _path = _sv.path;
    if (!_sv.night && _sv.q == undefined) { return false; }
    var _main = mt_fh_file(_path, 0), _tmp = mt_fh_file(_path, 2);
    var _d = mt_fh_read_file(_main);
    if (_d == undefined) { return false; }
    var _b = (_sv.rl != undefined) ? mt_fhn_renown_list() : undefined, _now = undefined, _err = undefined;
    if (_b != undefined) { _now = _b.pending_renown_entries; _b.pending_renown_entries = _sv.rl; } // for this file only
    try { save_json_file(_tmp, { ver: MT_FH_VER, fp: _d[$ "fp"], figs: mt_owed_saved_figs() }); } catch (_e) { _err = _e; }
    if (_b != undefined) { _b.pending_renown_entries = _now; }
    if (_err != undefined) { throw _err; }
    if (mt_fh_read_file(_tmp) == undefined) { return false; } // never give up the main file for a tmp file that does not read
    file_delete(_main); // a crash here leaves the tmp file, which the next load reads first (mt_fh_load_all)
    file_rename(_tmp, _main);
    show_debug_message("[MT] figure: " + (_sv.night ? "morning state" : "late answer") + " written to the save's file");
    return true;
}

// A journal save ran out of time (mt_fhn_save_ready): her answer to that request replaces the save's figure file when it is in.
function mt_fhn_late_tick() {
    var _sv = global[$ "mp_fhn_saved"];
    if (!is_struct(_sv) || !_sv.open || _sv.q == undefined) { return; }
    var _p = global[$ "mp_partner"];
    if (get_timer() - _sv.t0 >= MT_FHN_LATE_US || !mp_partner_connected() || !is_struct(_p)) { _sv.open = false; return; }
    if (_p[$ "fha"] == _sv.q && mt_fhn_host_has(_p)) { mt_fhn_morn_write(); }
}

// The journal's save runs through LOAD_SEQUENCE.start("misc_local/saving", save) (Interact.gml). Wrapped once per instance: with a
// partner whose figure travels, the host asks for her state (fhq) and the save itself waits behind the curtain until it is here,
// at most 2 s. Without her the original runs untouched.
function mt_fhn_seq_start(_key, _cb, _args, _fade) {
    var _hold = false;
    try { _hold = (_key == "misc_local/saving") && mt_fhn_save_begin(_cb, _args); } catch (_e) { _hold = false; global.mp_fhn_save = undefined; }
    var _c = _hold ? mt_fhn_save_hold : _cb;
    var _a = _hold ? undefined : _args;
    if (_fade == undefined) { return self.__mt_fhn_start(_key, _c, _a); }
    return self.__mt_fhn_start(_key, _c, _a, _fade);
}

function mt_fhn_save_begin(_cb, _args) {
    var _h = global[$ "mp_fhn_h"];
    if (!mt_fh_enabled() || !mp_is_host() || !mp_partner_connected() || _h == undefined || _h.ep != mt_fh_epoch()) { return false; }
    _h.q += 1;
    global.mp_fhn_save = { cb: _cb, args: _args, t0: get_timer(), q: _h.q, held: false };
    __mt_runtime().out_at = 0; // the request rides in the next state, not at the next heartbeat
    return true;
}

function mt_fhn_save_ready(_sv) {
    var _p = global[$ "mp_partner"];
    if (!mp_partner_connected() || !is_struct(_p)) { return true; }
    if (_p[$ "fha"] == _sv.q && mt_fhn_host_has(_p)) { return true; }
    if (get_timer() - _sv.t0 < MT_FHN_SAVE_WAIT_US) { return false; }
    global.mp_fhn_late = _sv.q; // out of time: the save runs with what is filed, her answer may follow (mt_fhn_late_tick)
    return true;
}

// The save itself; a late mark it did not use (the callback saved nothing) does not wait for another save.
function mt_fhn_save_run(_sv) {
    var _done = function_execute_alt(_sv.cb, _sv.args);
    global.mp_fhn_late = undefined;
    return _done;
}

// The sequence's callback in place of the save: run it now when her state is here, else keep the curtain (mt_fhn_tick ends it).
function mt_fhn_save_hold() {
    var _sv = global[$ "mp_fhn_save"];
    if (_sv == undefined) { return true; }
    var _ready = true;
    try { mt_fhn_host_poll(); _ready = mt_fhn_save_ready(_sv); } catch (_e) { _ready = true; }
    if (!_ready) { _sv.held = true; return false; }
    global.mp_fhn_save = undefined;
    return mt_fhn_save_run(_sv);
}

function mt_fhn_save_tick() {
    var _sv = global[$ "mp_fhn_save"];
    if (_sv == undefined || !_sv.held) { return; }
    var _ready = true;
    try { _ready = mt_fhn_save_ready(_sv); } catch (_e) { _ready = true; }
    if (!_ready) { return; }
    global.mp_fhn_save = undefined;
    if (mt_fhn_save_run(_sv)) { LOAD_SEQUENCE.finish(); }
}

// ---------------------------------------------------------------- joiner

function mt_fhn_join() { return global[$ "mp_fhn_j"]; }

// mt_fh_snapshot_apply: a world copy of a new epoch was taken. Her counter goes on above what the host has filed (rev of the copy),
// nothing counts as sent, so the host gets every section once in the first round. _p.state other than "known": the host had no
// figure for her, the first round carries f "new".
function mt_fhn_on_epoch(_p) {
    var _base = mt_fh_isnum(_p[$ "rev"]) ? _p.rev : 0;
    var _pp = global[$ "mp_partner"]; // the host's count of parts as her game starts: what she hands out is measured against it (mt_fhn_lost)
    var _g0 = (is_struct(_pp) && _pp[$ "fhe"] == _p.ep && mt_fh_isnum(_pp[$ "fhg"])) ? _pp.fhg : 0;
    global.mp_fhn_j = { ep: _p.ep, rev: _base, sent: {}, q: [], wrote: [], rr: 0, next: get_timer() + MT_FHN_TICK_US, kick: 0, kick_at: 0, frames: 0, asks: 0, whole: false,
        out: 0, lost: -_g0, again: 0, quiet_at: undefined, base: _g0, held: (_p[$ "state"] == "known"),
        fresh: (_p[$ "state"] != "known") ? {} : undefined, eod_cal: undefined, synced: undefined, fq: undefined, fa: undefined };
}

// The sections of the round, without "core" (the stats ride with the bag) and "timed" (it rides in the beat of heard): 14 beats.
function mt_fhn_round() {
    var _ns = mt_fh_section_names(), _o = [];
    for (var _i = 0; _i < array_length(_ns); _i++) { if (_ns[_i] != "core" && _ns[_i] != "timed") { array_push(_o, _ns[_i]); } } // timed rides in the beat of heard (mt_fhn_emit)
    return _o;
}

function mt_fhn_queue(_j, _s, _d, _f) {
    for (var _i = array_length(_j.q) - 1; _i >= 0; _i--) { if (_j.q[_i].s == _s) { array_delete(_j.q, _i, 1); } } // a newer state of the section replaces the one not yet written
    var _flag = _f;
    if (_j.fresh != undefined && _f == "" && _j.fresh[$ _s] == undefined) { _flag = "new"; _j.fresh[$ _s] = true; }
    array_push(_j.q, { v: MT_FHN_VER, ep: _j.ep, s: _s, rev: _j.rev, cal: int64(CALENDAR.time), f: _flag, d: _d });
}

// The host says in its state (fhf, MpManager.gml) that it files "facts" and "scenes". The version string is the same for older builds.
function mt_fhn_host_files() {
    var _p = global[$ "mp_partner"];
    return is_struct(_p) && _p[$ "fhf"] == true;
}

// The host says in its state (fhh, MpManager.gml) that it files "heard" too (her heard conversation lines).
function mt_fhn_host_heard() {
    var _p = global[$ "mp_partner"];
    return is_struct(_p) && _p[$ "fhh"] == true;
}

// The host says in its state (fht, MpManager.gml) that it files "timed" too (the expiry of her timed conversation lines).
function mt_fhn_host_timed() {
    var _p = global[$ "mp_partner"];
    return is_struct(_p) && _p[$ "fht"] == true;
}

// Read the named sections and queue those that differ from what went out last. Returns how many parts were queued.
function mt_fhn_emit(_j, _names, _f) {
    var _n = 0;
    if (array_contains(_names, "heard")) { _names = array_concat(_names, ["timed"]); } // timed rides in the beat of heard
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _s = _names[_i];
        if (_s == "core") { continue; }
        if ((_s == "facts" || _s == "scenes") && !mt_fhn_host_files()) { continue; } // an older host refuses a section it does not know, on every change
        if (_s == "heard" && !mt_fhn_host_heard()) { continue; }
        if (_s == "timed" && !mt_fhn_host_timed()) { continue; }
        try {
            if (_s == "timed") {
                if (_f == "eod") { global.mt_fh_timed_swept = false; } // a line the hook missed is stamped by the next sweep, once per game day
                mt_fh_timed_step();
            }
            var _d = mt_fh_clone(mt_fh_read_section(_s));
            if ((_s == "heard" || _s == "timed") && _d == undefined) { continue; } // nothing to say yet (no list, or hers is still parked)
            var _t = json_stringify(_d);
            if (_s == "inv") {
                var _c = mt_fh_clone(mt_fh_read_section("core"));
                var _ct = json_stringify(_c);
                if (_t == _j.sent[$ "inv"] && _ct == _j.sent[$ "core"]) { continue; }
                _j.rev += 1;
                mt_fhn_queue(_j, "inv", _d, _f);
                mt_fhn_queue(_j, "core", _c, _f);
                _j.sent[$ "inv"] = _t; _j.sent[$ "core"] = _ct;
                _n += 2;
                continue;
            }
            if (_t == _j.sent[$ _s]) { continue; }
            _j.rev += 1;
            mt_fhn_queue(_j, _s, _d, _f);
            _j.sent[$ _s] = _t;
            _n += 1;
        } catch (_e) {
            show_debug_message("[MT] figure part: section " + _s + " not read: " + string(_e));
        }
    }
    return _n;
}

// Hand the queue to the relay when it took the list before. _force (she leaves): a list the relay has not taken yet is written again
// with the new parts behind it.
function mt_fhn_write(_j, _force = false) {
    if (array_length(_j.q) == 0) { return false; }
    var _path = mp_dir() + "/fh_out.json";
    var _list = _j.q;
    if (file_exists(_path)) {
        if (!_force) { return false; }
        _list = array_concat(_j.wrote, _j.q);
        file_delete(_path);
    }
    var _tmp = _path + ".tmp";
    save_text_file(_tmp, json_stringify(_list));
    file_rename(_tmp, _path);
    _j.wrote = _list;
    _j.out += array_length(_j.q);
    _j.quiet_at = undefined;
    _j.q = [];
    return true;
}

// Her count of parts handed to the relay (out) against the host's count of parts it took (fhg in its state). A gap that is still
// there MT_FHN_ACK_US after her last list left was dropped on the way or refused by the host (she cannot tell which section): every
// section counts as not sent, a few times per epoch. lost is the gap already known; it starts below zero when the host counted
// parts before this game of hers started (mt_fhn_on_epoch, or the first look here). Pure but for _j.
function mt_fhn_lost(_j, _got, _busy, _now) {
    if (_busy || !mt_fh_isnum(_got)) { _j.quiet_at = undefined; return false; }
    if (_j.quiet_at == undefined) { _j.quiet_at = _now; return false; }
    if (_now - _j.quiet_at < MT_FHN_ACK_US) { return false; }
    // held: the host holds a complete bag of hers (known at the join, or it counted every part she handed out and none waits unsent). A gap that
    // stays after the ack time (dropped or refused) withdraws it. Measured against the host's count at her start (base), not the lost ratchet,
    // which gives in to a gap that never closes (mt_fhn_cover_state, MpDay.gml).
    if (_j.out - (_got - _j.base) > 0) { _j.held = false; } else if (array_length(_j.q) == 0) { _j.held = true; }
    var _d = _j.out - _got;
    if (_d <= _j.lost) { _j.lost = _d; return false; }
    _j.lost = _d;
    if (_j.again >= MT_FHN_AGAIN_MAX) { return false; }
    _j.again += 1;
    _j.sent = {};
    return true;
}

function mt_fhn_flush(_j, _f, _force = false) {
    var _t = get_timer();
    var _n = mt_fhn_emit(_j, mt_fhn_round(), _f);
    mt_fhn_write(_j, _force);
    __mt_runtime().out_at = 0; // fhr and fha ride in the next state
    mp_job_done("fh_flush", _t);
    return _n;
}

// The host shows another epoch than hers: it loaded a save while her game ran on (PLAN-HOSTSAVE section 4 step 4, HS17).
function mt_fhn_stale(_mine, _hosts) {
    return (is_string(_hosts) && _hosts != "" && _hosts != _mine);
}

function mt_fhn_host_ep() {
    var _p = global[$ "mp_partner"];
    return is_struct(_p) ? _p[$ "fhe"] : undefined;
}

function mt_fhn_join_ready() {
    var _j = mt_fhn_join();
    return (_j != undefined && mt_fh_enabled() && mt_role() == "join" && _j.ep == global[$ "mp_fh_ep_applied"] && !mt_fhn_stale(_j.ep, mt_fhn_host_ep()));
}

// A chest, the bin, a gift, a purchase, a turn-in (mp_hook_dirty, MpHooks.gml): bag and stats are looked at now and a moment later
// (the change can land a tick after the hook).
function mt_fhn_kick() {
    var _j = mt_fhn_join();
    if (_j != undefined) { _j.kick = 3; _j.kick_at = _j.frames + 1; }
}

// Leaving (mt_set_role, MpMenu.gml), while the link still stands.
function mt_fhn_bye() {
    try {
        if (mt_fhn_join_ready()) { mt_fhn_flush(mt_fhn_join(), "bye", true); }
    } catch (_e) { show_debug_message("[MT] figure part: bye failed: " + string(_e)); }
}

// Her morning: the world she adopted moved from one day to another. Not the first world of a session and not a leave and a
// rejoin (mp_day_forget clears the day, mt_fhn_tick clears hers): a "morn" in the middle of a day is none.
function mt_fhn_new_day(_was, _now) {
    return (_was != undefined && _now != undefined && _was != _now);
}

function mt_fhn_join_tick() {
    var _j = mt_fhn_join();
    // Stale epoch: the host would refuse every part. She stops sending and asks for the world copy that carries the new epoch
    // and her figure of the host's save (MpDay.gml asks again until it is in). A host whose copies never carry it is asked a few
    // times, not for the rest of the session.
    if (_j != undefined && mp_partner_connected() && mt_fhn_stale(_j.ep, mt_fhn_host_ep()) && global.mp_resync_wait <= 0 && _j.asks < MT_FHN_STALE_ASKS) {
        _j.asks += 1;
        if (mp_request_world_resync(false, "stale figure epoch", true)) { global.mp_resync_wait = MP_RESYNC_RETRY_TICKS; }
    }
    // synced: the day of the host's world up to which he heard of everything she did. Gone the moment she can change something he does not have
    // in his next night save: without the link, or with him on another day than hers (not behind the morning's black screen, mp_wake). An open
    // chest or the mine counts; a scene, a line of text or bed does not: a scene that only runs on through the break is still her morning.
    var _hc = global[$ "mp_host_cal"];
    var _apart = (_hc != undefined && _hc != CALENDAR.time);
    if (_j != undefined && (!mp_partner_connected() || (_apart && global[$ "mp_wake"] == undefined))
        && !mp_world_game_is_busy(true, true) && ANCHOR.get_menu(Menu.Textbox) == undefined) { _j.synced = undefined; }
    if (!mt_fhn_join_ready() || !mp_partner_connected()) { return; }
    _j.frames += 1;
    mt_fhn_write(_j);
    // Back with him on the day of her last copy, also already in bed: his night save is still to come and has what she did alone. A day behind
    // him it has not, whatever keeps her there (a menu, the mine, bed): no morning then, her parts go on as those of the day before.
    if (_j.synced == undefined && !_apart && global.mp_synced_cal == CALENDAR.time) { _j.synced = global.mp_synced_cal; }
    // The night is hers alone until the morning state: asleep, and awake in her own new day before the host's world is in
    // (mp_local_only). Parts sent in between would reach the host before her morning and close the night save's file (lab, HS6).
    if (mp_local_only() || mp_world_apply_pending() || global[$ "mp_fade"] != undefined) { return; }
    // The morning: her own day change and the host's new world are in.
    if (mt_fhn_new_day(_j.synced, global.mp_synced_cal)) {
        _j.synced = global.mp_synced_cal;
        mt_fhn_flush(_j, "morn");
        return;
    }
    // A figure the host does not hold yet goes out whole at once: the host files a new figure only when it is whole (mt_fhn_put).
    if (_j.fresh != undefined && !_j.whole) { _j.whole = true; mt_fhn_flush(_j, ""); return; }
    if (_j[$ "all"] == true && !mp_world_game_is_busy()) { _j.all = false; mt_fhn_flush(_j, ""); return; } // a scene gave her something (MpSceneCatchup.gml)
    // The host saves at the journal and asks for her state.
    var _p = global.mp_partner;
    var _q = is_struct(_p) ? _p[$ "fhq"] : undefined;
    if (mt_fh_isnum(_q) && _q != _j.fq) {
        _j.fq = _q;
        mt_fhn_flush(_j, "");
        _j.fa = _q;
        return;
    }
    var _open = (ANCHOR.get_menu(Menu.Storage) != undefined || ANCHOR.get_menu(Menu.Store) != undefined);
    if ((_j.kick > 0 && _j.frames >= _j.kick_at) || (_open && _j.frames % MT_FHN_MENU_FRAMES == 0)) {
        if (_j.kick > 0) { _j.kick -= 1; _j.kick_at = _j.frames + 10; }
        var _t = get_timer();
        if (mt_fhn_emit(_j, ["inv"], "") > 0) { mt_fhn_write(_j); }
        mp_job_done("fh_pair", _t);
        return;
    }
    if (get_timer() < _j.next) { return; }
    _j.next = get_timer() + MT_FHN_TICK_US;
    if (mt_fhn_lost(_j, is_struct(_p) ? _p[$ "fhg"] : undefined, file_exists(mp_dir() + "/fh_out.json"), get_timer())) {
        show_debug_message("[MT] figure part: the host took fewer parts than went out, everything goes out again");
        mt_fhn_flush(_j, "");
        return;
    }
    var _round = mt_fhn_round();
    var _t2 = get_timer();
    mt_fhn_emit(_j, [_round[_j.rr % array_length(_round)]], "");
    _j.rr += 1;
    mt_fhn_write(_j);
    mp_job_done("fh_tick", _t2);
}

// ---------------------------------------------------------------- both

// mp_out_fill (MpManager.gml): what rides in every state. She: how far her figure went out (fhr), in which epoch (fhe), which
// request of the host she answered (fha). The moment she sleeps, everything changed goes out first (f "eod"), so the host's night
// waits for exactly this counter. The host: its request counter (fhq) and how many parts it took in this epoch (fhg, mt_fhn_lost).
function mt_fhn_fill(_s) {
    struct_remove(_s, "fhr"); struct_remove(_s, "fhe"); struct_remove(_s, "fha"); struct_remove(_s, "fhq"); struct_remove(_s, "fhg");
    try {
        if (!mt_fh_enabled()) { return; }
        if (mp_is_host()) {
            var _h = global[$ "mp_fhn_h"];
            var _mine = (_h != undefined && _h.ep == mt_fh_epoch());
            if (_mine && _h.q > 0) { _s.fhq = _h.q; }
            _s.fhg = _mine ? _h.got : 0;
            _s.fhe = mt_fh_epoch(); // she compares it with hers (mt_fhn_stale)
            return;
        }
        if (!mt_fhn_join_ready()) { return; }
        var _j = mt_fhn_join();
        if (_s[$ "zz"] == true && _j.eod_cal != CALENDAR.time) {
            _j.eod_cal = CALENDAR.time;
            mt_fhn_emit(_j, mt_fhn_round(), "eod");
            mt_fhn_write(_j);
        }
        _s.fhr = _j.rev; _s.fhe = _j.ep;
        if (_j.fa != undefined) { _s.fha = _j.fa; }
    } catch (_e) { show_debug_message("[MT] figure part: state fields failed: " + string(_e)); }
}

// The night save's minute (MT_FHN_MORN_MAX_US) stands still until she is ready for that day ("wr" in her state, MpDay.gml mp_wake_ready):
// a birth or wedding, a line she leaves open, the host's own scene before his copy, a broken link take as long as they take (lab fix12
// 22.12.2026: births of 84-98 s, her morning never reached the disk). Nobody waits here: the file only stays open for her.
function mt_fhn_morn_window() {
    var _sv = global[$ "mp_fhn_saved"], _p = global[$ "mp_partner"];
    if (is_struct(_sv) && _sv.open && _sv.night && (!is_struct(_p) || _p[$ "wr"] != _sv.cal)) { _sv.t0 = get_timer(); }
}

function mt_fhn_host_tick() {
    mt_fhn_morn_window();
    var _n = global[$ "mp_fhn_n"] ?? 0;
    global.mp_fhn_n = _n + 1;
    if (_n % MT_FHN_POLL_FRAMES == 0 || mp_asleep()) { mt_fhn_host_poll(); } // every frame on the end-of-day screen: the night waits for her
    var _h = global[$ "mp_fhn_h"];
    if (_h != undefined && _h.morn_at != undefined && get_timer() - _h.morn_at >= MT_FHN_MORN_QUIET_US) { mt_fhn_morn_write(); }
    mt_fhn_late_tick();
    mt_fhn_salt_tick();
}

// Every frame (MpBoot.gml, before the role check). Nothing in here may stop the frame: the save curtain must always end.
function mt_fhn_tick() {
    try {
        if (global[$ "mp_fhn_save"] != undefined) { mt_fhn_host_poll(); mt_fhn_save_tick(); }
        if (!mt_fh_enabled()) { return; }
        if (LOAD_SEQUENCE != undefined && LOAD_SEQUENCE[$ "__mt_fhn_start"] == undefined) {
            LOAD_SEQUENCE.__mt_fhn_start = LOAD_SEQUENCE.start;
            LOAD_SEQUENCE.start = method(LOAD_SEQUENCE, mt_fhn_seq_start);
        }
        var _role = mt_role();
        if (_role == "join") { mt_fhn_join_tick(); return; }
        var _j = mt_fhn_join();
        if (_j != undefined) { _j.synced = undefined; } // she left: the day she comes back to is no morning
        if (_role == "host") { mt_fhn_host_tick(); }
    } catch (_e) {
        show_debug_message("[MT] figure part: tick failed: " + string(_e));
        var _sv = global[$ "mp_fhn_save"];
        if (_sv != undefined && _sv.held) { // never leave the save curtain up
            global.mp_fhn_save = undefined;
            try { if (function_execute_alt(_sv.cb, _sv.args)) { LOAD_SEQUENCE.finish(); } } catch (_e2) { LOAD_SEQUENCE.finish(); }
        }
    }
}
