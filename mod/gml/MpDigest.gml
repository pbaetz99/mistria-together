// Divergence detection (audit B-04, SYN-08, X05; invariants I-06, I-15). Events plus the day's world copy are the repair, but nothing
// said when the two farms had drifted apart. The host sums up the shared world into 256 buckets every MP_DG_EVERY_MS and puts the sums in
// his state ("dg": round number r, buckets b as 256 x 4 hex digits). The joiner sums up her world the same way after each new round of his,
// and when the same bucket differs with the same values for MP_DG_PERSIST_MS (a change still on its way settles before) she asks for a world copy
// the way a gap in her event list does (mp_ev_ask_copy, MpMutations.gml: one request per MP_EV_DIVERGE_MS, not while one is on its way).
// What goes in (only what the world copy carries): the farm's terrain, object ids and rugs of each saved static location in chunks of MP_DG_CHUNK cells with the plants' stage, the lamps' is_on and
// what stands on tables (the same signatures the scans watch), chests (fields in name order), livestock flags, purse and renown,
// shared world facts (mp_prog_fact_sigs leaves the personal ones out). Not in: the mine (per player), her figure, hearts, the cells' watered
// flag (reset by each side's own new day), where animals stand. The hash of an item's key picks its bucket, so an entry that
// differs lies in the same bucket on both sides (lab 13, 23.12.2026: it hung on the value, too, and his copy lacked the chest she asked for);
// bits 8-23 of the hash of key and value are added into it, so the sum does not depend on the order (shortcut: 16 bit per bucket and a plain polynomial hash, a clash
// hides one change in 65536; a plant sig or a table sig that one side builds differently only costs one copy, then `stuck`; the game has no md5/crc builtin, only ord and string_char_at are proven, tools/gmlcalls.py).
// The work is budgeted: MP_DG_STEP units per tick (a cell counts 2, a character 1; one item may overrun it), so a farm of several hundred
// thousand cells takes a round of some seconds, never one pass over the arrays. Nothing here changes the world: a failed round only counts
// (mp_prog_err) and starts over.
#macro MP_DG_BUCKETS  256
#macro MP_DG_EVERY_MS 15000  // host: least time from the end of one round to the next (a round takes ~3 s on a real farm, detection ~35 s); 2000 kept both games summing all the time (AP-46: 47 ms/s on her laptop)
#macro MP_DG_STEP     24000  // units summed up per tick (lab 13.12.2026: 600 made a round of 1.1 M units 1900 ticks, 80 to 100 s)
#macro MP_DG_CHUNK    256    // cells per grid item
#macro MP_DG_MOD      2147483647 // 2^31 - 1: h * 48271 stays below 2^53, so the figures are exact in a real
#macro MP_DG_KEYS_MAX 40     // keys named in a dump
#macro MP_DG_PERSIST_MS 15000 // a bucket counts once it differed with the same values this long: longer than the slowest net (grid cross-check 10 s, AP-45)

#macro MP_DG_PART_MAX 32     // more buckets than this differ: a full copy (AP-51)
#macro MP_DG_PART_FACTS 64   // her fact names sent with a partial ask: the host deletes what he lacks (AP-51)
#macro MP_DG_PART_WAIT_MS 30000 // her partial ask is dropped when its copy has not come by then (AP-51)
#macro MP_DG_DL_MAX 24      // entries of the diag report's "dl" (15.12.2026: the real PCs named buckets, never the entry)
#macro MP_DG_DL_CELLS 8     // ... of which at most this many are cells
#macro MP_DG_DL_LEN 48      // characters of a value in it
#macro MP_DG_DIFF_LOG 40     // "digest diff" lines per repair; each entry once per session (AP-51)
#macro MP_DG_ZERO_MAX 8      // keys named when a repair wrote no "digest diff" line (KERN-19 run 9)
#macro MP_DG_STEP_US  2500   // and a tick stops after this long (us), whichever comes first (measured: 800 us = about 6000 units)
// asked_b: divergences ("bucket:difference of the sums") a copy was asked for this session (never asked again); known: those logged as staying different.
// The difference, not the two sums: what changes alike on both sides in the same bucket leaves it as it is.
// hkh: host, hash per key of his last round (mp_dg_key_view)
// prev: bucket -> { v: its divergence, t: first seen } of the buckets that differed in the last round; a bucket counts once v stayed MP_DG_PERSIST_MS
// AP-51 partial repair: want (joiner: {n, b, f, ks, asked}), wn (her counter), part_b (divergences a partial repair was asked for this session),
// parts/fulls (asks of each kind), why (reason of the last full copy); hks (host: keys per bucket of his last round), hw (her ask as he sees it),
// wseen (the n he echoes as "dgr"), served (the n he built a partial copy for); logged (diff lines already written), diffs (their count);
// due (joiner: why a full copy waits for the next day change, MpWorld.gml mp_request_world_resync)
global.mp_dg = { run: undefined, pub: undefined, pub_t: -999999, rounds: 0, seen: undefined, prev: {}, asked_b: [], known: {}, asked: 0, found: 0, stuck: 0, last: undefined, ticks: 0,
    want: undefined, wn: 0, part_b: [], parts: 0, fulls: 0, why: undefined, hks: undefined, hkh: undefined, hw: undefined, wseen: undefined, served: undefined, logged: {}, due: undefined, diffs: 0, wl: [], dl: [] };

function mp_dg_hex4(_v) {
    var _d = "0123456789abcdef";
    return string_char_at(_d, floor(_v / 4096) % 16 + 1) + string_char_at(_d, floor(_v / 256) % 16 + 1)
         + string_char_at(_d, floor(_v / 16) % 16 + 1) + string_char_at(_d, _v % 16 + 1);
}

function mp_dg_unhex4(_t) {
    var _v = 0;
    for (var _i = 1; _i <= 4; _i++) { _v = _v * 16 + string_pos(string_char_at(_t, _i), "0123456789abcdef") - 1; }
    return _v;
}

function mp_dg_round(_keys) { // _keys: keep the key names (the joiner's dump)
    return { keys: _keys, locs: [], only: undefined, t: 0, skip: false, ph: 0, loc: 0, pos: 0, b: array_create(MP_DG_BUCKETS, 0), ks: array_create(MP_DG_BUCKETS, undefined), kh: {}, host: undefined, f: undefined, fn: [] };
}

// _h continued over the characters of _s.
function mp_dg_str(_h, _s) {
    var _n = string_length(_s);
    for (var _i = 1; _i <= _n; _i++) { _h = (_h * 31 + ord(string_char_at(_s, _i))) % MP_DG_MOD; }
    return _h;
}

// The item _key goes into the bucket of _kh, the hash of its key; _h: the hash made over its key and value.
function mp_dg_add(_r, _key, _kh, _h) {
    _h = (_h * 48271) % MP_DG_MOD;
    var _lo = _h % 65536;
    _h = (_h + _lo * _lo) % MP_DG_MOD; // squared: else 40 -> 39 and 39 -> 38 move the sum by the same amount, and two divergences look like one
    var _i = (_kh * 48271) % MP_DG_MOD % 256;
    _r.b[_i] = (_r.b[_i] + floor(_h / 256) % 65536) % 65536;
    if (_r.keys) {
        if (_r.ks[_i] == undefined) { _r.ks[_i] = []; }
        array_push(_r.ks[_i], _key);
        _r.kh[$ _key] = ((_r.kh[$ _key] ?? 0) + _h) % MP_DG_MOD; // per key (two chests can share one): for the zero-line log
        if (global[$ "mp_dg_dumps"] != undefined) { global.mp_dg_dumps[$ _key] = _h; } // lab only (mp_lab_dg_dump)
    }
}

function mp_dg_put(_r, _key, _val) {
    var _kh = mp_dg_str(7, _key + "=");
    mp_dg_add(_r, _key, _kh, mp_dg_str(_kh, _val));
}

// The value as text with the fields of every struct in name order: both sides build a slot's fields in the order their own code did.
function mp_dg_canon(_v) {
    var _t = "";
    if (is_struct(_v)) {
        var _k = struct_get_names(_v);
        array_sort(_k, true);
        for (var _i = 0; _i < array_length(_k); _i++) { _t += _k[_i] + ":" + mp_dg_canon(_v[$ _k[_i]]) + ","; }
        return "{" + _t + "}";
    }
    if (is_array(_v)) {
        for (var _j = 0; _j < array_length(_v); _j++) { _t += mp_dg_canon(_v[_j]) + ","; }
        return "[" + _t + "]";
    }
    return string(_v);
}

// A chest as the copy carries it (JSON there and back): the host's live slots hold fields JSON drops or changes (KERN-19 lab 7,
// 15.12.2026: chest c:79:30 equal in items and counts, its hash different on the two sides for 50 minutes, and no copy cured it).
function mp_dg_chest_txt(_inv) { return mp_dg_canon(json_parse(json_stringify(_inv.serialize()))); }

// The buckets as one string, 4 hex digits each.
function mp_dg_text(_r) {
    var _t = "";
    for (var _i = 0; _i < MP_DG_BUCKETS; _i++) { _t += mp_dg_hex4(_r.b[_i]); }
    return _t;
}

// Sums up about _n more units of round _r (and not for longer than MP_DG_STEP_US); true when the round is over (_r.skip: dropped).
function mp_dg_step(_r, _n) {
    var _t0 = get_timer();
    _r.t++;
    while (_n > 0 && get_timer() - _t0 < MP_DG_STEP_US) {
        if (_r.ph == 0) { // terrain and objects: LocationId.LEN locations, a chunk of cells each
            if (_r.loc >= LocationId.LEN) { _r.ph = 1; _r.pos = 0; continue; }
            var _g = GRIDS[_r.loc];
            // only what the world copy carries (mp_world_serialize): a difference it cannot cure would ask for one copy after another (AP-45)
            if (_g == undefined || _r.loc == LocationId.Dungeon || LOCATIONS[_r.loc].serializable == false || _r.pos >= array_length(_g.node_terrain_ground_kind)) { _r.loc++; _r.pos = 0; continue; }
            // a place the game built on one side only would be in no copy and differ for good: she sums up only the places the host summed
            // up ("dg".l). Defensive: both games build every saved place at load (LoadGame.gml:285-306); Beta 2.1's "g:4 … g:64" were bucket numbers
            if (_r.only != undefined && !array_contains(_r.only, _r.loc)) { _r.loc++; _r.pos = 0; continue; }
            if (_r.pos == 0) { array_push(_r.locs, _r.loc); }
            var _farm = (_r.loc == LocationId.Farm); // the copy carries the ground of the farm only (Grid.gml:1273 create_grid_serialization_data)
            var _gk = _g.node_terrain_ground_kind;
            var _oi = _g.node_object_id;
            var _rg = _g[$ "node_rug_id"];
            var _pa = _g.node_parent;
            var _w  = _g.dims.x;
            var _to = min(array_length(_gk), _r.pos + MP_DG_CHUNK);
            var _key = "g:" + string(_r.loc) + ":" + string(_r.pos);
            var _kh = mp_dg_str(7, _key + "=");
            var _h = _kh;
            for (var _c = _r.pos; _c < _to; _c++) {
                if (_farm) { _h = (_h * 31 + ((_gk[_c] == undefined) ? 0 : _gk[_c] + 1)) % MP_DG_MOD; }
                // her own turn-in boxes stay through every copy (MpWorld.gml mp_reinsert_turn_in_boxes): such a cell counts as empty (Beta 2.1)
                var _oc = (_oi[_c] == ObjectId.TurnInBox) ? undefined : _oi[_c];
                _h = (_h * 31 + ((_oc == undefined) ? 0 : _oc + 1)) % MP_DG_MOD;
                if (_rg != undefined && _rg[_c] != undefined) { _h = (_h * 31 + _rg[_c] + 1) % MP_DG_MOD; } // rugs (MpHousing.gml)
                if (_oc != undefined) { // the object whose top-left cell this is: plant stage, lamp, what stands on a table
                    var _p = _pa[_c];
                    // once per object: at its first cell in reading order (not by top_left, which is not always a cell of the object)
                    if (is_struct(_p) && (_c % _w == 0 || _pa[_c - 1] != _p) && (_c < _w || _pa[_c - _w] != _p)) {
                        var _os = mp_dg_obj_sig(_p);
                        _h = mp_dg_str(_h, _os);
                        _n -= string_length(_os);
                    }
                }
            }
            mp_dg_add(_r, _key, _kh, _h);
            _n -= 2 * (_to - _r.pos);
            _r.pos = _to;
        } else if (_r.ph == 1) { // chests, one per item
            if (_r.pos >= STORAGE_NODES.count()) { _r.ph = 2; _r.pos = 0; continue; }
            var _s = STORAGE_NODES.get(_r.pos);
            if (is_struct(_s) && _s[$ "inventory"] != undefined && _s[$ "object_id"] != ObjectId.TurnInBox) { // her boxes stay through a copy (above)
                var _sent = mp_chest_sent(_s); // a stack on the cursor: what the partner knows of the chest, not what lies in it now
                var _txt = (_sent == undefined) ? mp_dg_chest_txt(_s.inventory) : mp_dg_canon(_sent);
                mp_dg_put(_r, "c:" + string(_s.top_left_x) + ":" + string(_s.top_left_y) + ":" + string(_s.object_id), _txt);
                _n -= string_length(_txt);
            }
            _r.pos++;
        } else if (_r.ph == 2) { // livestock, the flags the events carry (not where they stand), and the purse
            var _bs = get_buildings();
            for (var _bi = 0; _bi < _bs.count(); _bi++) {
                var _b = _bs.get(_bi);
                if (_b == undefined || _b[$ "stable"] == undefined) { continue; }
                for (var _si = 0; _si < _b.stable.stalls.count(); _si++) {
                    var _an = _b.stable.stalls.get(_si);
                    if (_an != undefined) { mp_dg_put(_r, "a:" + string(_b.top_left_x) + ":" + string(_b.top_left_y) + ":" + string(_an.idx), mp_animal_sig(_an)); }
                }
            }
            mp_dg_put(_r, "p:gold", string(ARI.gold - mp_prog_gold_debt())); // the joiner's purse is set to the balance less the host's debt (MpProgress.gml)
            mp_dg_put(_r, "p:renown", string(ARI.renown));
            _r.ph = 3;
            _n -= 100;
        } else if (_r.ph == 3) { // shared facts, read once, summed up in slices
            // The baseline of the shared facts the fact scan keeps (personal ones are not in it): no second read of the world's facts.
            // While the scan builds it anew (a base scan) it is half empty: the round is dropped.
            var _st = mp_progress_state();
            if (_r.f == undefined) {
                if (_st.facts == undefined || (_st.fscan != undefined && _st.fscan.base)) { _r.skip = true; return true; }
                _r.f = _st.facts; _r.fn = struct_get_names(_r.f); _r.pos = 0;
            }
            if (_r.pos >= array_length(_r.fn)) { return true; }
            var _nm = _r.fn[_r.pos];
            if (_st.vol[$ _nm] != true && !mp_dg_fact_skip(_nm)) {
                var _sg = string(_r.f[$ _nm]);
                mp_dg_put(_r, "f:" + _nm, _sg);
                _n -= string_length(_nm) + string_length(_sg);
            }
            _r.pos++;
        }
    }
    return false;
}

// What the digest reads of an object beyond its id: the plant's stage, the lamp's is_on, what stands on a table.
function mp_dg_obj_sig(_p) {
    if (mp_is_crop_like(_p.object_id)) { return mp_crop_sig(_p); }
    if (_p.prototype[$ "interaction_turn_on"] != undefined) { return (_p[$ "is_on"] == true) ? "1" : "0"; }
    if (_p[$ "child_grid"] != undefined) { return mp_housing_sub_sig(_p); }
    return "";
}

// Facts the two sides hold differently for good or for a moment without any change lost on the way (lab 13.12.2026: the world copy never
// cured them, a copy was asked for every few minutes): the mod's own switch (only the joiner keeps it), the time the last quest was started
// (each player's own start), and the villagers' travel facts (each machine runs the schedule).
function mp_dg_fact_skip(_nm) {
    return _nm == "mt_ext_on" || _nm == "quest_last_started_at_time" || string_pos("_is_traveling", _nm) > 0
        || string_ends_with(_nm, "_is_at") || string_ends_with(_nm, "_is_inside");
}

// Nothing to compare while a copy is on its way or her world is not the host's yet, nor when there is no partner.
function mp_dg_quiet() {
    return global.mp_partner == undefined || mp_local_only() || mp_world_apply_pending() || mp_world_inbound() || (!mp_is_host() && (!global.mp_world_adopted || global.mp_dg.want != undefined));
}

// Every tick. The host sums up his world and publishes it (global.mp_dg.pub, out.json "dg"); the joiner compares hers with each new publication.
function mp_dg_tick() {
    var _d = global.mp_dg;
    try { mp_dg_wire(_d, global.mp_partner); } catch (_we) { mp_prog_err("digest_wire", _we); }
    if (mp_dg_quiet()) {
        _d.run = undefined; _d.prev = {};
        if (mp_is_host()) { _d.pub = undefined; } // no sums from before the day change or from before she came
        return;
    }
    try {
        if (mp_is_host()) { mp_dg_host(_d); } else { mp_dg_joiner(_d, global.mp_partner); }
    } catch (_e) { _d.run = undefined; mp_prog_err("digest", _e); }
}

function mp_dg_host(_d) {
    if (_d.run == undefined) {
        if (current_time() - _d.pub_t < MP_DG_EVERY_MS) { return; }
        _d.run = mp_dg_round(true); // keys kept: a partial repair names his entries of the buckets she asks for (AP-51)
        _d.pub_t = current_time(); // a round that throws waits a full period, too
    }
    if (mp_dg_step(_d.run, MP_DG_STEP)) {
        if (!_d.run.skip) {
            _d.rounds++;
            _d.ticks = _d.run.t;
            _d.pub_t = current_time(); // the period counts from the end of a round: a slow round does not start the next at once
            _d.pub = { r: _d.rounds, b: mp_dg_text(_d.run), l: _d.run.locs };
            _d.hks = _d.run.ks;
            _d.hkh = _d.run.kh;
        }
        _d.run = undefined;
    }
}

function mp_dg_joiner(_d, _p) {
    if (_d.run == undefined) {
        var _h = _p[$ "dg"];
        if (_p[$ "whost"] != true || !is_struct(_h) || !is_string(_h[$ "b"]) || string_length(_h.b) != MP_DG_BUCKETS * 4 || _h[$ "r"] == _d.seen) { return; }
        _d.seen = _h.r;
        _d.run = mp_dg_round(true);
        _d.run.host = _h.b;
        if (is_array(_h[$ "l"])) { _d.run.only = _h.l; }
    }
    if (mp_dg_step(_d.run, MP_DG_STEP)) {
        var _r = _d.run;
        _d.run = undefined;
        if (_r.skip) { _d.prev = {}; return; }
        _d.rounds++;
        _d.ticks = _r.t;
        mp_dg_compare(_d, _r, _p);
    }
}

// The buckets that differ with the same values for MP_DG_PERSIST_MS: a change on its way (an event, a slow net) settles before.
function mp_dg_compare(_d, _r, _p) {
    var _mine = mp_dg_text(_r);
    var _diff = {};
    var _both = [];
    for (var _i = 0; _i < MP_DG_BUCKETS; _i++) {
        var _m = string_copy(_mine, _i * 4 + 1, 4);
        var _h = string_copy(_r.host, _i * 4 + 1, 4);
        if (_m == _h) { continue; }
        // a change that keeps coming (play, or her round reaching a chunk after his) moves the difference of the two sums; a divergence leaves it,
        // and for longer than a change on its way takes (a slow net, AP-45): the time it was first seen stays with it
        var _v = string(_i) + ":" + string((mp_dg_unhex4(_h) - _r.b[_i] + 65536) % 65536);
        var _pv = _d.prev[$ string(_i)];
        var _t0 = (is_struct(_pv) && _pv.v == _v) ? _pv.t : current_time();
        _diff[$ string(_i)] = { v: _v, t: _t0 };
        if (current_time() - _t0 >= MP_DG_PERSIST_MS) { array_push(_both, _i); }
    }
    _d.prev = _diff;
    if (array_length(_both) == 0) { return; }
    _d.found++;
    var _keys = [];
    for (var _j = 0; _j < array_length(_both) && array_length(_keys) < MP_DG_KEYS_MAX; _j++) {
        var _ks = _r.ks[_both[_j]];
        for (var _k = 0; _ks != undefined && _k < array_length(_ks) && array_length(_keys) < MP_DG_KEYS_MAX; _k++) { array_push(_keys, _ks[_k]); }
    }
    _d.last = { r: _d.seen, buckets: _both, keys: _keys };
    show_debug_message("[MT] digest: " + string(array_length(_both)) + " bucket(s) differ from the host's: " + string(_both));
    mp_diag_digest(_d.last);
    // divergences a copy was asked for are not worth another one for the rest of the session, even when they were equal for a round between
    // (Beta 2.1, 14.12.2026: her game wrote the grid back after the copy, a copy every ~80 s); they must not hide a new divergence
    var _new = 0;
    var _again = 0;
    for (var _a = 0; _a < array_length(_both); _a++) {
        var _dv = _diff[$ string(_both[_a])].v;
        if (!array_contains(_d.asked_b, _dv)) {
            _new++;
            if (array_contains(_d.part_b, _dv)) { _again++; }
            continue;
        }
        if (_d.known[$ _dv] == true) { continue; }
        _d.known[$ _dv] = true;
        show_debug_message("[MT] digest: bucket " + string(_both[_a]) + " stays different after a copy, not asked again: " + string(_r.ks[_both[_a]] ?? []));
    }
    if (_new == 0) { _d.stuck++; return; }
    // AP-51: only the entries of the differing buckets travel; the whole farm only when a partial repair did not cure them or too much differs
    var _why = undefined;
    // a section that could not mend a building (wl) gets one more partial ask with that place whole, before the full copy of the morning
    if (_again > 0 && array_length(_d[$ "wl"] ?? []) == 0) { _why = "digest: a partial repair did not cure " + string(_again) + " bucket(s)"; }
    else if (array_length(_both) > MP_DG_PART_MAX) { _why = "digest: " + string(array_length(_both)) + " buckets differ"; }
    var _t = global.mp_ev_div_t;
    if (_why == undefined) { mp_ev_ask_copy(_p, "digest", mp_dg_want_new(_d, _r, _both)); } else { mp_ev_ask_copy(_p, _why); }
    if (global.mp_ev_div_t != _t) { // asked (not held back by the rate limit, which looks again at the next round)
        _d.asked++;
        if (_why == undefined) { _d.wl = []; } // its places went with this ask
        var _list = (_why == undefined) ? _d.part_b : _d.asked_b;
        for (var _w = 0; _w < array_length(_both); _w++) {
            var _dw = _diff[$ string(_both[_w])].v;
            if (!array_contains(_list, _dw)) { array_push(_list, _dw); }
        }
        _d.prev = {};
    }
}

// ---------------------------------------------------------------- AP-51 partial repair
// User 14.12.2026: "only the changes". The joiner names the differing buckets in her state ("dgw": n, b, f), the host echoes n ("dgr"),
// only then she asks for a copy (mp_request_world_resync(true)): the host's answer to that request is the partial copy n, built from his
// keys of those buckets (mp_dg_part_plan, MpWorld.gml mp_world_serialize_part). No new message on the wire: the same request, the same files.

// Her ask: an id unique per her session, the buckets, her fact names in them (the host deletes those he lacks), her keys (kept here, for the diff log).
function mp_dg_want_new(_d, _r, _both) {
    _d.wn++;
    var _f = [];
    var _ks = [];
    for (var _i = 0; _i < array_length(_both); _i++) {
        var _l = _r.ks[_both[_i]] ?? [];
        for (var _k = 0; _k < array_length(_l); _k++) {
            array_push(_ks, _l[_k]);
            if (string_copy(_l[_k], 1, 2) == "f:" && array_length(_f) < MP_DG_PART_FACTS) { array_push(_f, string_copy(_l[_k], 3, string_length(_l[_k]) - 2)); }
        }
    }
    var _wl = []; // places a section could not mend (a building differs, mp_world_apply_sect): asked whole; cleared once the ask went out
    var _src = _d[$ "wl"] ?? [];
    for (var _q = 0; _q < array_length(_src); _q++) { array_push(_wl, _src[_q]); }
    return { n: string(global.mp_ev_session) + ":" + string(_d.wn), b: _both, f: _f, ks: _ks, asked: false, w: _wl, kv: mp_dg_key_view(_r[$ "kh"], _ks) };
}

// The digest's own view of _keys for the zero-line log (mp_dg_zero_log): h the hash each had in the round (_kh), v for a fact its value
// in the fact scan's baseline, which is what the digest sums (not the live world the repair compares).
function mp_dg_key_view(_kh, _keys) {
    var _o = { h: {}, v: {} };
    var _fs = undefined;
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _k = _keys[_i];
        if (!is_string(_k)) { continue; }
        if (is_struct(_kh) && _kh[$ _k] != undefined) { _o.h[$ _k] = _kh[$ _k]; }
        if (string_copy(_k, 1, 2) != "f:") { continue; }
        if (_fs == undefined) { _fs = mp_progress_state().facts ?? {}; }
        var _nm = string_delete(_k, 1, 2);
        if (_fs[$ _nm] != undefined) { _o.v[$ _k] = string_copy(string(_fs[$ _nm]), 1, MP_DG_DL_LEN); }
    }
    return _o;
}

// The keys of the asked buckets whose hash differs between his round (_hv, from his copy) and hers (_jv), at most MP_DG_ZERO_MAX, each as
// { e, h, j }: a fact with its baseline value and the live one (_hl his, _jl hers before the repair), anything else its hash; "(none)":
// not in those buckets on that side.
function mp_dg_zero_keys(_hv, _jv, _hl, _jl) {
    var _out = [];
    var _ks = struct_get_names(_hv.h);
    var _js = struct_get_names(_jv.h);
    for (var _i = 0; _i < array_length(_js); _i++) { if (_hv.h[$ _js[_i]] == undefined) { array_push(_ks, _js[_i]); } }
    array_sort(_ks, true);
    for (var _j = 0; _j < array_length(_ks) && array_length(_out) < MP_DG_ZERO_MAX; _j++) {
        var _k = _ks[_j];
        if (_hv.h[$ _k] == _jv.h[$ _k]) { continue; }
        array_push(_out, { e: string_copy(_k, 1, MP_DG_DL_LEN), h: mp_dg_zero_val(_k, _hv, _hl), j: mp_dg_zero_val(_k, _jv, _jl) });
    }
    return _out;
}

function mp_dg_zero_val(_k, _v, _live) {
    var _h = _v.h[$ _k];
    if (_h == undefined) { return "(none)"; }
    if (string_copy(_k, 1, 2) != "f:") { return string_copy("#" + mp_dg_zero_txt(_h), 1, MP_DG_DL_LEN); }
    var _t = "base " + ((_v.v[$ _k] == undefined) ? "(none)" : mp_dg_zero_txt(_v.v[$ _k]));
    if (is_struct(_live)) { var _l = _live[$ string_delete(_k, 1, 2)]; _t += " live " + (is_struct(_l) || is_array(_l) ? "(?)" : string(_l)); }
    return string_copy(_t, 1, MP_DG_DL_LEN);
}

// A value of his copy (a trust boundary) as text: a number or a string, anything else "(?)".
function mp_dg_zero_txt(_x) { return (is_real(_x) || is_string(_x)) ? string(_x) : "(?)"; }

// A repair that wrote no "digest diff" line (KERN-19 run 9, 16.12.2026: buckets [51, 194], "0 diff line(s)"): the repair compares the live
// world, while the digest sums facts from the fact scan's baseline, animal flags without a diff line, and names each entry once a session.
// One line and the diag report's "dl" (kind "key") name the keys whose hashes differed, so the next run shows which and why.
function mp_dg_zero_log(_w, _snap, _hl, _jl) {
    var _hv = _snap[$ "kv"];
    var _jv = _w[$ "kv"];
    if (!is_struct(_hv) || !is_struct(_hv[$ "h"]) || !is_struct(_hv[$ "v"]) || !is_struct(_jv)) { show_debug_message("[MT] digest: repair " + string(_w.n) + " found 0 diff lines, no key hashes to compare"); return; }
    var _z = mp_dg_zero_keys(_hv, _jv, _hl, _jl);
    var _t = "";
    var _dl = global.mp_dg.dl;
    for (var _i = 0; _i < array_length(_z); _i++) {
        _t += " " + _z[_i].e + " host=" + _z[_i].h + " joiner=" + _z[_i].j + ";";
        if (array_length(_dl) < MP_DG_DL_MAX) { array_push(_dl, { e: _z[_i].e, h: _z[_i].h, j: _z[_i].j, t: "key" }); }
    }
    show_debug_message("[MT] digest: repair " + string(_w.n) + " found 0 diff lines, " + string(array_length(_z)) + " key(s) differ:" + _t);
}

// A partial repair of the sort chests whose answer was lost (MpSorter.gml): no bucket, just their keys; their lock ends with it.
function mp_dg_ask_chests(_keys) {
    var _d = global.mp_dg;
    _d.wn++;
    _d.parts++;
    _d.want = { n: string(global.mp_ev_session) + ":" + string(_d.wn), b: [], f: [], c: _keys, ks: [], asked: false, t: current_time(), sb: true };
    show_debug_message("[MT] partial repair " + _d.want.n + " asked: sort chests " + string(_keys));
}

// out.json "dgw" (joiner): what the host needs of her ask.
function mp_dg_want_out() {
    var _w = global.mp_dg.want;
    return (_w == undefined) ? undefined : { n: _w.n, b: _w.b, f: _w.f, c: _w[$ "c"], w: _w[$ "w"] };
}

// Every tick, also while a copy is on its way: the host takes note of her ask, the joiner asks for the copy once he echoed it.
function mp_dg_wire(_d, _p) {
    if (!is_struct(_p)) { return; }
    if (mp_is_host()) {
        var _w = _p[$ "dgw"];
        _d.hw = (is_struct(_w) && is_string(_w[$ "n"]) && is_array(_w[$ "b"])) ? _w : undefined;
        if (_d.hw != undefined) { _d.wseen = _d.hw.n; }
        return;
    }
    var _x = _d.want;
    if (_x != undefined && current_time() - _x.t > MP_DG_PART_WAIT_MS && !mp_world_inbound()) { // not while its copy waits behind a busy game // no echo or no copy: its buckets ask for a full copy next time (deferred to the day change)
        show_debug_message("[MT] partial repair " + _x.n + " not answered");
        _d.want = undefined;
        return;
    }
    if (_x != undefined && !_x.asked && _p[$ "dgr"] == _x.n) {
        _x.asked = true;
        mp_request_world_resync(true);
    }
}

// Host, when a copy is asked for: her partial ask if he echoed it and has not served it, else undefined (a full copy).
// Her state is a trust boundary: only whole bucket numbers, only fact names of reasonable length.
function mp_dg_part_take() {
    var _d = global.mp_dg;
    var _w = _d.hw;
    if (_w == undefined || _w.n == _d.served || _w.n != _d.wseen) { return undefined; }
    _d.served = _w.n;
    var _b = [];
    for (var _i = 0; _i < min(array_length(_w.b), MP_DG_PART_MAX); _i++) {
        var _v = _w.b[_i];
        if (is_real(_v) && _v >= 0 && _v < MP_DG_BUCKETS && _v == floor(_v) && !array_contains(_b, _v)) { array_push(_b, _v); }
    }
    var _plan = mp_dg_part_plan(_d.hks ?? array_create(MP_DG_BUCKETS, undefined), _b); // no round of his yet: an empty partial copy, never a full one in the day
    var _cs = _w[$ "c"]; // her sort chests' keys (mp_dg_ask_chests)
    for (var _c = 0; is_array(_cs) && _c < min(array_length(_cs), 16); _c++) {
        if (is_string(_cs[_c]) && string_length(_cs[_c]) <= 40 && string_copy(_cs[_c], 1, 2) == "c:" && !array_contains(_plan.chests, _cs[_c])) { array_push(_plan.chests, _cs[_c]); }
    }
    _plan.wl = [];
    var _wl = _w[$ "w"]; // places she asks whole: only whole numbers, at most 8; only a place with a differing section of his goes whole
    for (var _q = 0; is_array(_wl) && _q < min(array_length(_wl), 64) && array_length(_plan.wl) < 8; _q++) {
        var _v = _wl[_q];
        if (is_real(_v) && _v >= 0 && _v == floor(_v) && !array_contains(_plan.wl, _v)) { array_push(_plan.wl, _v); }
    }
    var _f = _w[$ "f"];
    for (var _j = 0; is_array(_f) && _j < min(array_length(_f), MP_DG_PART_FACTS); _j++) {
        if (is_string(_f[_j]) && string_length(_f[_j]) <= 200 && !array_contains(_plan.facts, _f[_j])) { array_push(_plan.facts, _f[_j]); }
    }
    return { n: _w.n, plan: _plan };
}

// The parts of the world behind keys _ks[b] of the buckets _b: g:<loc>:<cell> a section of a place (AP-52: its MP_DG_CHUNK cells, not the
// place), c:<x>:<y>:<id> a chest, a:<x>:<y>:<idx> an animal's flags (AP-52: not the farm), p:… purse and renown, f:<name> a fact.
// locs (whole places) is filled by the host's build when a section cannot go alone (MpWorldPart.gml mp_world_serialize_part).
function mp_dg_part_plan(_ks, _b) {
    var _o = { b: _b, keys: [], locs: [], sect: [], anim: [], chests: [], facts: [], prog: false };
    for (var _i = 0; _i < array_length(_b); _i++) {
        var _l = _ks[_b[_i]];
        if (!is_array(_l)) { continue; }
        for (var _k = 0; _k < array_length(_l); _k++) {
            var _key = _l[_k];
            array_push(_o.keys, _key);
            var _t = string_copy(_key, 1, 2);
            if (_t == "g:") { var _sp = string_split(_key, ":"); mp_dg_sect_add(_o.sect, real(_sp[1]), real(_sp[2])); }
            else if (_t == "a:") { array_push(_o.anim, _key); }
            else if (_t == "c:") { array_push(_o.chests, _key); }
            else if (_t == "p:") { _o.prog = true; }
            else if (_t == "f:") { array_push(_o.facts, string_copy(_key, 3, string_length(_key) - 2)); }
        }
    }
    return _o;
}

// AP-52: chunk _s of place _loc into the plan's sections ({ loc, s: [first cells] }, one per place).
function mp_dg_sect_add(_sect, _loc, _s) {
    for (var _i = 0; _i < array_length(_sect); _i++) {
        if (_sect[_i].loc != _loc) { continue; }
        if (!array_contains(_sect[_i].s, _s)) { array_push(_sect[_i].s, _s); }
        return;
    }
    array_push(_sect, { loc: _loc, s: [_s] });
}

// Joiner: the partial copy _snap is the one she asked for, and nothing since wants the whole farm (a day change, a gap).
function mp_dg_part_wanted(_snap) {
    var _w = global.mp_dg.want;
    return _w != undefined && _w.asked && _snap[$ "part"] == _w.n && global.mp_world_adopted && !global.mp_day_save_pending;
}

// "[MT] digest diff: <entry> host=<his> joiner=<hers>" (user 14.12.2026), once per entry and session, at most MP_DG_DIFF_LOG per repair
// (_n: lines written in this repair). _key: <loc>:<x>,<y> for a cell, else the digest's key (c:…, f:…, p:…).
function mp_dg_diff_log(_n, _key, _host, _joiner) {
    var _d = global.mp_dg;
    if (_n >= MP_DG_DIFF_LOG || _d.logged[$ _key] == true) { return _n; }
    _d.logged[$ _key] = true;
    show_debug_message("[MT] digest diff: " + _key + " host=" + string(_host) + " joiner=" + string(_joiner));
    // the same line for the diag report (MpDiag.gml): the entry, both values and its kind; values are numbers, flags, ids and chest slots, no names or chat
    // cells only fill the first MP_DG_DL_CELLS places: the first repair can name 40 of them and must not crowd out a later fact or chest
    var _k2 = string_copy(_key, 1, 2);
    var _kind = (_k2 == "f:") ? "fact" : (_k2 == "c:") ? "chest" : (_k2 == "p:") ? "purse" : "cell";
    if (array_length(_d.dl) < ((_kind == "cell") ? MP_DG_DL_CELLS : MP_DG_DL_MAX)) {
        array_push(_d.dl, { e: string_copy(_key, 1, 60), h: string_copy(string(_host), 1, MP_DG_DL_LEN), j: string_copy(string(_joiner), 1, MP_DG_DL_LEN), t: _kind });
    }
    return _n + 1;
}

// The cells of place _loc in the chunks named by _keys (g:<loc>:<first cell>) that differ between her old grid _old and the host's _new:
// ground (farm only, as summed), object id, rug, the object's state (mp_dg_obj_sig). Returns the lines written.
function mp_dg_diff_grid(_old, _new, _loc, _keys, _n) {
    if (_old == undefined || _new == undefined) { return _n; }
    var _farm = (_loc == LocationId.Farm);
    var _len = min(array_length(_old.node_object_id), array_length(_new.node_object_id));
    var _w = _new.dims.x;
    var _pre = "g:" + string(_loc) + ":";
    for (var _k = 0; _k < array_length(_keys); _k++) {
        if (string_copy(_keys[_k], 1, string_length(_pre)) != _pre) { continue; }
        var _from = real(string_copy(_keys[_k], string_length(_pre) + 1, 12));
        for (var _c = _from; _c < min(_len, _from + MP_DG_CHUNK); _c++) {
            var _at = string(_loc) + ":" + string(_c % _w) + "," + string(_c div _w);
            if (_farm && _old.node_terrain_ground_kind[_c] != _new.node_terrain_ground_kind[_c]) { _n = mp_dg_diff_log(_n, _at, "ground " + string(_new.node_terrain_ground_kind[_c]), "ground " + string(_old.node_terrain_ground_kind[_c])); }
            var _ho = (_new.node_object_id[_c] == ObjectId.TurnInBox) ? undefined : _new.node_object_id[_c]; // boxes: as summed (mp_dg_step)
            var _jo = (_old.node_object_id[_c] == ObjectId.TurnInBox) ? undefined : _old.node_object_id[_c];
            if (_ho != _jo) { _n = mp_dg_diff_log(_n, _at, "object " + string(_ho), "object " + string(_jo)); continue; }
            var _hr = _new[$ "node_rug_id"];
            var _jr = _old[$ "node_rug_id"];
            if (_hr != undefined && _jr != undefined && _hr[_c] != _jr[_c]) { _n = mp_dg_diff_log(_n, _at, "rug " + string(_hr[_c]), "rug " + string(_jr[_c])); }
            var _hp = _new.node_parent[_c];
            var _jp = _old.node_parent[_c];
            if (_ho != undefined && is_struct(_hp) && is_struct(_jp) && _hp.top_left_x == _c % _w && _hp.top_left_y == _c div _w) {
                var _hs = mp_dg_obj_sig(_hp);
                var _js = mp_dg_obj_sig(_jp);
                if (_hs != _js) { _n = mp_dg_diff_log(_n, _at, "object " + string(_ho) + " " + _hs, "object " + string(_ho) + " " + _js); }
            }
        }
    }
    return _n;
}

// For the diag report (MpDiag.gml): what the digest did this session.
function mp_dg_report() {
    var _d = global.mp_dg;
    return { rounds: _d.rounds, ticks: _d.ticks, found: _d.found, asked: _d.asked, stuck: _d.stuck, last: _d.last, parts: _d.parts, fulls: _d.fulls, why: _d.why, due: _d.due, diffs: _d.diffs, dl: _d.dl };
}
