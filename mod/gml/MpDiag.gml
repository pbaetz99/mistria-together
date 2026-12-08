// Diag reports: the mod notices slow frames, slow mod ticks and its own errors and hands one report to the relay as
// momi_mp/diag_out.json (a list); the relay adds log tails and versions, removes private data, saves it and (joiner) sends it to the host.
// No new per-frame check: mp_perf_due (MpManager.gml) calls mp_diag_feed every >= MP_BEAT_MS with the figures it takes anyway,
// and mp_job_done puts every timed job into them. Nothing here may ever stop the sync: everything runs in try/catch.
// The file never holds the join code, an address or a path (the relay removes them from the logs it adds).
#macro MP_DIAG_WIN_MS         5000    // window for the frame and tick averages
#macro MP_DIAG_FRAME_MS       22      // window average of the frame time above this (ms) ...
#macro MP_DIAG_FRAME_BASE     1.25    // ... and above this factor times the session's own usual figure
#macro MP_DIAG_HITCH_MS       250     // one frame (the longest of a take) above this
#macro MP_DIAG_TICK_US        5000    // window average of the mod tick above this (us)
#macro MP_DIAG_TICK_MAX_US    50000   // or one tick above this
#macro MP_DIAG_KIND_MS        120000  // at most one report per kind in this time
#macro MP_DIAG_GRACE_MS       60000   // quiet after the role came on
#macro MP_DIAG_ROOM_GRACE_MS  10000   // quiet after a room change or a new day and while the load fade runs
#macro MP_DIAG_OUT_MAX        3       // reports held in diag_out.json until the relay takes it
#macro MP_DIAG_OUT_CHARS      28000   // and at most this many characters in it (the relay drops a file over 32 KB whole)
#macro MP_DIAG_RING           12      // pf takes kept for the report (about 6 s)
#macro MP_DIAG_MIN_JOB_US     300     // jobs whose max stays below this are left out of the report

function mp_diag_state() {
    var _rt = __mt_runtime();
    if (_rt[$ "diag"] == undefined) { _rt.diag = { ring: [], base: 0, seq: 0, run: floor(date_current_datetime() * 86400), last: {}, start: undefined, loc: undefined, loc_at: 0 }; }
    return _rt.diag;
}

// Pure: which kinds the take ring shows at _now. _ring entries are { ms, pf }, _base the usual frame time (ms, 0 = unknown yet).
// Returns { kinds, fa, fm, ta, tm, n, span } (the window figures); kinds is empty with too few takes.
function mp_diag_eval(_ring, _base, _now) {
    var _r = { kinds: [], fa: 0, fm: 0, ta: 0, tm: 0, n: 0, span: 0 };
    var _n = array_length(_ring);
    if (_n == 0) { return _r; }
    var _fs = 0; var _ts = 0; var _first = _now;
    for (var _i = 0; _i < _n; _i++) {
        var _e = _ring[_i];
        if (_e.ms < _now - MP_DIAG_WIN_MS) { continue; }
        _r.n++; _fs += _e.pf.fa; _ts += _e.pf.ta;
        _r.fm = max(_r.fm, _e.pf.fm); _r.tm = max(_r.tm, _e.pf.tm);
        _first = min(_first, _e.ms);
    }
    var _last = _ring[_n - 1];
    if (_r.fm > MP_DIAG_HITCH_MS) { array_push(_r.kinds, "hitch"); }
    if (_r.n >= 8 && _last.ms - _first >= 3500) {
        _r.span = _last.ms - _first;
        _r.fa = _fs / _r.n; _r.ta = _ts / _r.n;
        if (_r.fa > MP_DIAG_FRAME_MS && _r.fa > MP_DIAG_FRAME_BASE * _base) { array_push(_r.kinds, "frame"); }
    }
    if ((_r.n >= 8 && _r.ta > MP_DIAG_TICK_US) || _r.tm > MP_DIAG_TICK_MAX_US) { array_push(_r.kinds, "tick"); }
    return _r;
}

// [average, max, n] per job of one take, only the ones that mattered (the raw pf_x entries are [sum, n, max]).
function mp_diag_jobs(_x) {
    var _o = {};
    var _k = struct_get_names(_x);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _e = _x[$ _k[_i]];
        if (_k[_i] == "by" || _k[_i] == "nb" || _k[_i] == "nr" || _k[_i] == "nd" || _k[_i] == "nf") { continue; } // byte and item counters, not times
        if (is_array(_e) && array_length(_e) == 3 && _e[1] > 0 && _e[2] >= MP_DIAG_MIN_JOB_US) { _o[$ _k[_i]] = [round(_e[0] / _e[1]), _e[2], _e[1]]; }
    }
    return _o;
}

// "name avg/max" of the two most expensive jobs (sum over the take) for the one-line summary.
function mp_diag_top(_jobs) {
    var _k = struct_get_names(_jobs);
    var _a = ""; var _b = ""; var _av = 0; var _bv = 0;
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _j = _jobs[$ _k[_i]]; var _v = _j[0] * _j[2];
        var _t = _k[_i] + " " + string(_j[0]) + "/" + string(_j[1]) + " us";
        if (_v > _av) { _b = _a; _bv = _av; _a = _t; _av = _v; } else if (_v > _bv) { _b = _t; _bv = _v; }
    }
    return (_a == "") ? "" : ("; top " + _a + ((_b == "") ? "" : (", " + _b)));
}

// Called by mp_perf_due with the figures it took (_pf: out.json "pf", _x: the raw running figures, which it resets right after).
function mp_diag_feed(_pf, _x) {
    try {
        if (!mt_diag_enabled()) { return; }
        var _d   = mp_diag_state();
        var _now = current_time();
        if (_d.start == undefined) { _d.start = _now; }
        if (_d.loc != CURRENT_LOCATION_ID) { _d.loc = CURRENT_LOCATION_ID; _d.loc_at = _now; }
        // A new day (the end-of-day save and the day-start work stall for ~1.5 s, before the player's room changes) is as quiet as a room change.
        if (_d[$ "cal"] != CALENDAR.time) { _d.cal = CALENDAR.time; _d.loc_at = _now; }
        array_push(_d.ring, { ms: _now, loc: CURRENT_LOCATION_ID, pf: _pf, x: mp_diag_jobs(_x) });
        if (array_length(_d.ring) > MP_DIAG_RING) { array_delete(_d.ring, 0, 1); }
        if (_now - _d.start < MP_DIAG_GRACE_MS || _now - _d.loc_at < MP_DIAG_ROOM_GRACE_MS || global[$ "mp_fade"] != undefined) { return; }
        var _ev = mp_diag_eval(_d.ring, _d.base, _now);
        var _fired = array_length(_ev.kinds) > 0;
        var _b0 = _d.base; // the usual figure as it was before this window
        if (_ev.n >= 8 && _ev.fa > 0 && _ev.fa <= MP_DIAG_FRAME_MS && !_fired) {
            // Only quiet windows teach the usual figure (slowly), so a gradual slowdown cannot become the new normal.
            _d.base = (_d.base == 0) ? _ev.fa : (_d.base * 0.98 + _ev.fa * 0.02);
        }
        if (!_fired) { return; }
        var _ok = [];
        for (var _i = 0; _i < array_length(_ev.kinds); _i++) { if (mp_diag_kind_due(_ev.kinds[_i], _now)) { array_push(_ok, _ev.kinds[_i]); } }
        if (array_length(_ok) == 0) { return; }
        var _kind = _ok[0];
        array_delete(_ok, 0, 1);
        var _sum = "frame avg " + string(round(_ev.fa * 10) / 10) + " ms/" + string(MP_DIAG_WIN_MS div 1000) + " s (usual " + string(round(_b0 * 10) / 10)
            + "), max " + string(_ev.fm) + " ms; tick avg " + string(round(_ev.ta)) + " us, max " + string(_ev.tm) + " us" + mp_diag_top(_d.ring[array_length(_d.ring) - 1].x);
        mp_diag_emit(_kind, _ok, _sum, undefined, _ev, _b0);
    } catch (_e) { show_debug_message("[MT] diag feed failed: " + string(_e)); }
}

function mp_diag_kind_due(_kind, _now) {
    var _d = mp_diag_state();
    var _l = _d.last[$ _kind];
    return (_l == undefined || _now - _l >= MP_DIAG_KIND_MS || _now < _l);
}

// Writes the report for the relay (file momi_mp/diag_out.json) and one mod log line. _ev: window figures or undefined.
function mp_diag_emit(_kind, _also, _sum, _err, _ev, _b0 = 0) {
    try {
        var _d = mp_diag_state();
        _d.last[$ _kind] = current_time();
        _d.seq++;
        var _rep = { v: 1, run: _d.run, seq: _d.seq, kind: _kind, also: _also, sum: string_copy(_sum, 1, 200),
            role: mp_is_host() ? "host" : "join", up_s: floor(current_time() / 1000) };
        _rep[$ "mod"] = MT_VERSION; // "mod" is a GML keyword
        if (_err != undefined) { _rep.err = _err; }
        try { _rep.game = { cal: CALENDAR.time, clk: CLOCK.time, loc: CURRENT_LOCATION_ID }; } catch (_e1) { }
        try {
            var _rt = __mt_runtime();
            _rep.state = { si: mt_sync_interval(), scene: mp_scene_id(), coop_menu: _rt[$ "menu"] != undefined, ps: PAUSE_STATUS,
                eod: mp_asleep(), bed_wait: global[$ "mp_bed_wait"] != undefined, local_only: mp_local_only(), fade: global[$ "mp_fade"] != undefined,
                apply_pending: mp_world_apply_pending(), npc_sync: mt_npc_sync_enabled(), partner: mp_partner_connected() };
        } catch (_e2) { _rep.state_err = string_copy(string(_e2), 1, 200); }
        if (_ev != undefined) {
            _rep.win = { fa: _ev.fa, fm: _ev.fm, ta: round(_ev.ta), tm: _ev.tm, base_fa: _b0, n: _ev.n, span_ms: _ev.span };
        }
        _rep.pf = _d.ring;
        try { _rep.ppf = (global[$ "mp_partner"] ?? {})[$ "pf"]; } catch (_e3) { }
        _rep.errs  = mp_progress_state().errs;
        _rep.probe = global[$ "mp_probe"];
        // A list: the relay takes the whole file and deletes it, so a second report within its 3 s poll no longer overwrites the first.
        // The entries are finished texts: a report that stays an object would show the ring, errs and probe of a later moment.
        // File gone = taken, start a new list. At most MP_DIAG_OUT_MAX and MP_DIAG_OUT_CHARS in it, the oldest goes first.
        var _out = mp_dir() + "/diag_out.json";
        if (!file_exists(_out) || _d[$ "out"] == undefined) { _d.out = []; }
        array_push(_d.out, json_stringify(_rep));
        while (array_length(_d.out) > 1) {
            var _len = 0;
            for (var _i = 0; _i < array_length(_d.out); _i++) { _len += string_length(_d.out[_i]); }
            if (array_length(_d.out) <= MP_DIAG_OUT_MAX && _len <= MP_DIAG_OUT_CHARS) { break; }
            array_delete(_d.out, 0, 1);
        }
        var _txt = _d.out[0]; // one report stays an object: an older relay reads that
        if (array_length(_d.out) > 1) {
            _txt = "[" + _d.out[0];
            for (var _j = 1; _j < array_length(_d.out); _j++) { _txt += "," + _d.out[_j]; }
            _txt += "]";
        }
        save_text_file(_out, _txt);
        mmapi_log_info(MT_MOD, "diag " + _kind + ": " + string_copy(_sum, 1, 200));
        mmapi_log_flush(MT_MOD);
    } catch (_e) { show_debug_message("[MT] diag emit failed: " + string(_e)); }
}

// A mod error (mp_prog_err). The per-kind rate check comes first, so an error that repeats every tick costs one lookup.
function mp_diag_err(_where, _e) {
    try {
        if (!mt_diag_enabled() || !mp_diag_kind_due("mod_error", current_time())) { return; }
        var _txt = string_copy(_where + ": " + string(_e), 1, 500);
        mp_diag_emit("mod_error", [], "mod error in " + _txt, _txt, undefined);
    } catch (_e2) { }
}

// Lab only (tests/lab DG1): what mp_diag_eval says about artificial takes 500 ms apart. _a is "fa,ta,fm,n,base" (frame avg ms, tick avg/max us,
// frame max ms of the last take, number of takes, usual frame ms); one string because the debug agent passes few arguments.
function mp_lab_diag_eval(_a) {
    var _p = string_split(string(_a), ",");
    var _fa = real(_p[0]); var _ta = real(_p[1]); var _fm = real(_p[2]); var _n = real(_p[3]); var _base = real(_p[4]);
    var _now = current_time(); var _ring = [];
    for (var _i = 0; _i < _n; _i++) {
        array_push(_ring, { ms: _now - (_n - 1 - _i) * 500, pf: { fa: _fa, ta: _ta, fm: (_i == _n - 1) ? _fm : _fa, tm: _ta } });
    }
    var _r = mp_diag_eval(_ring, _base, _now);
    return { kinds: _r.kinds, n: _r.n };
}

// Lab only: the diag state (switch, base, report counter, last emit per kind, takes held).
function mp_lab_diag() {
    var _d = mp_diag_state();
    return { on: mt_diag_enabled(), base: _d.base, seq: _d.seq, last: _d.last, ring: array_length(_d.ring), now: current_time(), start: _d.start };
}

// Lab only: what the ring holds, summed up: takes, mean frame and tick time, and per job [mean us, max us, runs per second] (jobs whose max stays under the report floor are left out).
function mp_lab_diag_jobs() {
    var _ring = mp_diag_state().ring;
    var _n = array_length(_ring);
    if (_n < 2) { return { takes: _n }; }
    var _fa = 0; var _ta = 0; var _sum = {}; var _mx = {}; var _cnt = {};
    for (var _i = 0; _i < _n; _i++) {
        var _e = _ring[_i];
        _fa += _e.pf[$ "fa"] ?? 0; _ta += _e.pf[$ "ta"] ?? 0;
        var _k = struct_get_names(_e.x);
        for (var _j = 0; _j < array_length(_k); _j++) {
            var _v = _e.x[$ _k[_j]];
            _sum[$ _k[_j]] = (_sum[$ _k[_j]] ?? 0) + _v[0] * _v[2];
            _cnt[$ _k[_j]] = (_cnt[$ _k[_j]] ?? 0) + _v[2];
            _mx[$ _k[_j]] = max(_mx[$ _k[_j]] ?? 0, _v[1]);
        }
    }
    var _span = (_ring[_n - 1].ms - _ring[0].ms) / 1000;
    var _o = {};
    var _names = struct_get_names(_sum);
    for (var _j = 0; _j < array_length(_names); _j++) { _o[$ _names[_j]] = [round(_sum[$ _names[_j]] / _cnt[$ _names[_j]]), _mx[$ _names[_j]], round(10 * _cnt[$ _names[_j]] / _span) / 10]; }
    return { takes: _n, span_s: _span, fa: _fa / _n, ta: _ta / _n, jobs: _o };
}

// Lab only (DG4): one line into the game log at "warn" or "error" (the relay's game_warn / game_error reports), or "mod" = mp_prog_err("lab", _txt).
function mp_lab_diag_log(_lvl, _txt) {
    if (_lvl == "error") { error(_txt); } else if (_lvl == "warn") { warn(_txt); } else { mp_prog_err("lab", _txt); }
    return _lvl;
}
