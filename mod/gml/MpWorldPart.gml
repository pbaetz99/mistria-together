// AP-51 (user 14.12.2026: "only the changes", "full syncs only after sleep"): the partial world copy. The digest (MpDigest.gml) names the
// differing buckets; the host answers her request with only the places, chests, facts and purse behind them, she puts them in place
// without a fade. The full copy (MpWorld.gml) stays for her join and her day change.

#macro MP_EV_GRID_KINDS ["rspawn", "rgone", "csub", "hit", "gone", "spawn", "fspawn", "bspawn", "cslot", "cstate", "estate", "lon", "tgk", "tw", "isp", "ipk", "cicon", "mga", "mgd"]

// AP-51: after a partial copy only the events of what it replaced come again: grid events of its places (not of a building's inside, which
// it never carries), facts, and the purse when it carried that (_r: { locs, any }). Everything else was applied once and would come twice (a
// second sale, a second gift). A slot edit is a difference (mp_chest_slot_race): again only for a chest whose slots are his now, one of its
// "chests" (_r.got) or an object that is new since (not in _r.had), not for one she kept (review 23.12.2026: 0 instead of 8, 32 instead of 16).
// AP-52: a section ({ loc, s, w }) replaced only its chunks: a grid event of that place comes again when its cell lies in one of them
// (shortcut: by the event's cell, an object reaching into a chunk from outside is not counted; the digest asks again if that was wrong).
function mp_ev_redo_skip(_r, _ev) {
    if array_contains(_r.any, _ev.k) { return false; }
    if _ev.k == "cslot" {
        var _n = mp_cslot_home(_ev);
        return _n == undefined || (array_contains(_r.had, _n) && !array_contains(_r.got, _n));
    }
    if _ev.k == "bell" || _ev.k == "ahome" || _ev.k == "p_ag" { return !array_contains(_r.locs, LocationId.Farm); } // only a farm that came whole brought other animals
    if !array_contains(MP_EV_GRID_KINDS, _ev.k) || _ev[$ "di"] != undefined { return true; }
    if array_contains(_r.locs, _ev[$ "loc"]) { return false; }
    var _sc = _r[$ "sect"] ?? [];
    for (var _i = 0; _i < array_length(_sc); _i++) {
        if _sc[_i].loc != _ev[$ "loc"] { continue; }
        var _o = _ev[$ "obj"];
        var _x = _ev[$ "cx"] ?? _ev[$ "tx"] ?? (is_struct(_o) ? _o[$ "top_left_x"] : undefined);
        var _y = _ev[$ "cy"] ?? _ev[$ "ty"] ?? (is_struct(_o) ? _o[$ "top_left_y"] : undefined);
        if !is_real(_x) || !is_real(_y) { return false; } // no cell: as for a whole place
        var _c = _y * _sc[_i].w + _x;
        for (var _j = 0; _j < array_length(_sc[_i].s); _j++) {
            if _c < _sc[_i].s[_j] || _c >= _sc[_i].s[_j] + MP_DG_CHUNK { continue; }
            // A blow is a difference too: never again onto a tree or rock she kept; one that is new since is not in "kept".
            if _ev.k != "hit" || _sc[_i][$ "kept"] == undefined { return false; }
            var _np = GRIDS[_ev.loc].node_parent;
            return _c < array_length(_np) && array_contains(_sc[_i].kept, _np[_c]);
        }
    }
    return true;
}

// AP-52 (review M4: one differing chunk sent the whole place, the farm with its ground ~359 KB): the objects of grid _g that cover a
// cell of the chunks _starts, each once, with a cell of each (top_left is not always one); her turn-in boxes are left out as in the digest.
function mp_sect_nodes(_g, _starts) {
    var _out = { n: [], c: [] };
    var _len = array_length(_g.node_object_id);
    for (var _i = 0; _i < array_length(_starts); _i++) {
        for (var _c = max(0, _starts[_i]); _c < min(_len, _starts[_i] + MP_DG_CHUNK); _c++) {
            var _oi = _g.node_object_id[_c];
            if _oi == undefined || _oi == ObjectId.TurnInBox { continue; }
            var _p = _g.node_parent[_c];
            if is_struct(_p) && !array_contains(_out.n, _p) { array_push(_out.n, _p); array_push(_out.c, _c); }
        }
    }
    return _out;
}

// AP-52: what the digest sees of an object (mp_dg_step): its id, where it stands, which way (its cells) and its state.
function mp_sect_key(_p) {
    return string(_p.object_id) + "@" + string(_p.top_left_x) + "," + string(_p.top_left_y) + "/" + string(_p[$ "cardinal_index"]) + "/" + mp_dg_obj_sig(_p);
}

// AP-52: her keys against his: the indices of hers that go and of his that come; equal objects stay untouched.
function mp_sect_diff(_mine, _his) {
    var _o = { drop: [], add: [] };
    for (var _i = 0; _i < array_length(_mine); _i++) { if !array_contains(_his, _mine[_i]) { array_push(_o.drop, _i); } }
    for (var _j = 0; _j < array_length(_his); _j++) { if !array_contains(_mine, _his[_j]) { array_push(_o.add, _j); } }
    return _o;
}

// AP-52: the rugs covering a cell of the chunks _starts, each once, with a cell of each. They live in node_rug_id, not node_object_id, so a
// section carries them apart (Lab B 14.12.2026 finding E: every farm has the starter path, and "a rug sends the place whole" sent the
// farm with its ground, 580 KB, for one cell next to it).
function mp_sect_rugs(_g, _starts) {
    var _out = { n: [], c: [] };
    var _rp = _g[$ "node_rug_parent"];
    if !is_array(_rp) { return _out; }
    for (var _i = 0; _i < array_length(_starts); _i++) {
        for (var _c = max(0, _starts[_i]); _c < min(array_length(_rp), _starts[_i] + MP_DG_CHUNK); _c++) {
            var _p = _rp[_c];
            if is_struct(_p) && !array_contains(_out.n, _p) { array_push(_out.n, _p); array_push(_out.c, _c); }
        }
    }
    return _out;
}

// AP-51: the partial copy n for her digest ask (_t: mp_dg_part_take): only the places, chests, facts and purse of the differing buckets.
// Same file, same request, same transfer as the full copy; the farm's ground file is removed when the farm is not in it, so the net part
// does not send the old one along. Event marks as in the full copy: she replays what came after it onto the places it replaces.
function mp_world_serialize_part(_t) {
    mp_chest_scan_open(true); // as mp_world_serialize
    var _tb = get_timer();
    var _pl = _t.plan;
    var _locs = [];
    var _sect = [];
    var _terrain = false;
    for (var _i = 0; _i < array_length(_pl.sect); _i++) {
        var _l = _pl.sect[_i].loc;
        if _l < 0 || _l >= LocationId.LEN || _l == LocationId.Dungeon || GRIDS[_l] == undefined || LOCATIONS[_l].serializable == false { continue; }
        if !array_contains(_pl[$ "wl"] ?? [], _l) { array_push(_sect, mp_world_sect_entry(_l, _pl.sect[_i].s)); continue; }
        var _e = mp_world_loc_entry(_l);
        if _e.terrain { _terrain = true; }
        array_push(_locs, _e.entry);
    }
    if !_terrain && file_exists(mp_dir() + MP_WORLD_TERRAIN_FILE) { file_delete(mp_dir() + MP_WORLD_TERRAIN_FILE); }
    var _chests = [];
    for (var _c = 0; _c < STORAGE_NODES.count() && array_length(_pl.chests) > 0; _c++) {
        var _s = STORAGE_NODES.get(_c);
        if !is_struct(_s) || _s[$ "inventory"] == undefined { continue; }
        var _k = "c:" + string(_s.top_left_x) + ":" + string(_s.top_left_y) + ":" + string(_s.object_id); // the digest's key (MpDigest.gml)
        if array_contains(_pl.chests, _k) { array_push(_chests, { k: _k, i: _s.inventory.serialize() }); }
    }
    var _facts = undefined;
    if array_length(_pl.facts) > 0 {
        var _all = T2R.read_world();
        _facts = { f: {}, del: [] }; // the p_fc event's shape: she applies it with mp_prog_on_facts
        for (var _f = 0; _f < array_length(_pl.facts); _f++) {
            var _nm = _pl.facts[_f];
            if mp_progress_is_personal_fact(_nm) { continue; }
            if _all[$ _nm] == undefined { array_push(_facts.del, _nm); } else { _facts.f[$ _nm] = _all[$ _nm]; }
        }
    }
    var _prog = undefined;
    if _pl.prog {
        var _st = mp_progress_state();
        _prog = { gold: ARI.gold - mp_prog_gold_debt(), renown: ARI.renown, acks: { g: mp_prog_copy(_st.num.g.hlast), r: mp_prog_copy(_st.num.r.hlast) }, ep: _st.sid };
    }
    var snapshot = {
        ver:         MP_WORLD_SNAPSHOT_VER,
        part:        _t.n,
        keys:        _pl.keys,
        kv:          mp_dg_key_view(global.mp_dg.hkh, _pl.keys), // what his digest summed of them: named when her repair finds nothing (mp_dg_zero_log)
        host_pid:    mp_client_id(),
        ev_seq:      global.mp_ev_seq,
        ev_sess:     global.mp_ev_session,
        joiner_ack:  mp_world_joiner_mark(),
        joiner_sess: mp_world_joiner_sess(),
        cgv:         mp_cgive_out(),
        iaw:         mp_items_award_out(),
        ftd:         global.mp_ftrap_done,
        header:      { cal: CALENDAR.time, has_farm_terrain: _terrain, ext: mp_ext_id() },
        locations:   _locs,
        sect:        _sect,
        anim:        mp_world_anim_part(_pl.anim),
        chests:      _chests,
        facts:       _facts,
        prog:        _prog,
    };
    mp_ev_hold(snapshot.ev_seq);
    global.mp_snap_jack = snapshot.joiner_ack;
    var _text = json_stringify(snapshot);
    save_text_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, _text);
    mp_job_done("wc_part", _tb);
    show_debug_message("[MT] partial world copy " + _t.n + " written: " + string(array_length(_locs)) + " location(s), " + string(array_length(_sect)) + " section(s), "
        + string(array_length(_pl.anim)) + " animal(s), " + string(array_length(_chests))
        + " chest(s), " + string(array_length(_pl.facts)) + " fact(s), " + string(string_length(_text)) + " bytes, farm_terrain=" + string(_terrain));
}

// AP-52: one place's section for her: the objects covering the chunks _starts (the copy's own object form, Grid.gml:1367, with their
// inventories), their digest keys (k, mp_sect_key) and on the farm the ground of those cells (gk, one array per chunk).
function mp_world_sect_entry(_l, _starts) {
    var _g = GRIDS[_l];
    var _ns = mp_sect_nodes(_g, _starts);
    var _inv = List();
    var _o = [], _k = [];
    for (var _i = 0; _i < array_length(_ns.n); _i++) {
        array_push(_o, create_grid_object_serialization_data(_ns.n[_i], _inv));
        array_push(_k, mp_sect_key(_ns.n[_i]));
    }
    var _invs = _inv.to_array(); // already serialized (as bspawn sends them)
    var _gk = undefined;
    if _l == LocationId.Farm { // the copy carries the ground of the farm only (Grid.gml:1273), so does the digest
        _gk = [];
        var _len = array_length(_g.node_terrain_ground_kind);
        for (var _s = 0; _s < array_length(_starts); _s++) {
            var _n = clamp(_len - _starts[_s], 0, MP_DG_CHUNK);
            var _a = array_create(_n, undefined);
            array_copy(_a, 0, _g.node_terrain_ground_kind, _starts[_s], _n);
            array_push(_gk, _a);
        }
    }
    var _rs = mp_sect_rugs(_g, _starts);
    var _r = [], _rk = [];
    for (var _j = 0; _j < array_length(_rs.n); _j++) {
        array_push(_r, create_grid_object_serialization_data(_rs.n[_j], List())); // as rspawn sends a rug (MpHousing.gml)
        array_push(_rk, mp_sect_key(_rs.n[_j]));
    }
    return { loc: _l, s: _starts, o: _o, i: _invs, k: _k, gk: _gk, r: _r, rk: _rk };
}

// AP-52: the flags of the animals named a:<x>:<y>:<idx>, as absolute astate events (mp_apply_animal_state without a base takes them as they are).
// shortcut: an animal only one side has (bought or sold without its event) is not mended here, the stable is a building and no section
// carries it; the full copy of the next morning does. Upgrade if the lab shows "a:" keys that stay different.
function mp_world_anim_part(_keys) {
    var _out = [];
    if array_length(_keys) == 0 { return _out; }
    var _bs = get_buildings();
    for (var _bi = 0; _bi < _bs.count(); _bi++) {
        var _b = _bs.get(_bi);
        if _b == undefined || _b[$ "stable"] == undefined { continue; }
        for (var _si = 0; _si < _b.stable.stalls.count(); _si++) {
            var _an = _b.stable.stalls.get(_si);
            if _an == undefined || !array_contains(_keys, "a:" + string(_b.top_left_x) + ":" + string(_b.top_left_y) + ":" + string(_an.idx)) { continue; }
            array_push(_out, { k: "astate", btlx: _b.top_left_x, btly: _b.top_left_y, oid: _b.object_id, idx: _an.idx, hpts: _an.heart_points,
                prod: _an[$ "production_days"], pat: _an.has_been_pat, eat: _an.has_eaten, out: _an.has_been_outside, ch: ["pat", "eat", "out"] });
        }
    }
    return _out;
}

// A section never mends a building: its place goes into her next ask whole (mp_dg_want_new, mp_dg_compare).
// shortcut: buildings are matched by mp_sect_key (top_left, rotation), which the digest does not hash; both sides load the same data.
function mp_sect_ask_whole(_l) {
    var _d = global.mp_dg;
    if !is_array(_d[$ "wl"]) { _d.wl = []; }
    if !array_contains(_d.wl, _l) { array_push(_d.wl, _l); }
}

// AP-52: her side of a section: the ground first (tgk's way, write_ground dries the tile), then only the objects that differ go ("gone")
// and come ("fspawn"), the live events' own appliers, so the room needs no new entry; a building never (its inside is no part of a
// section): its place is asked whole once (mp_sect_ask_whole), then the full copy of the next morning brings it.
// Returns { dn: diff lines written, edits }; _redo gets the section for mp_ev_redo_skip.
function mp_world_apply_sect(_e, _dn, _redo) {
    var _r = { dn: _dn, edits: 0 };
    var _l = _e[$ "loc"];
    if !is_real(_l) || _l < 0 || _l >= LocationId.LEN || _l == LocationId.Dungeon || GRIDS[_l] == undefined || !is_array(_e[$ "s"]) || !is_array(_e[$ "k"]) || !is_array(_e[$ "o"]) { return _r; }
    var _g = GRIDS[_l];
    var _sec = { loc: _l, s: _e.s, w: _g.dims.x };
    array_push(_redo, _sec); // before any edit: a throw half way still replays her events of these cells
    var _cur = _g == GRID;
    var _w = _g.dims.x;
    var _gks = _e[$ "gk"];
    for (var _i = 0; is_array(_gks) && _i < min(array_length(_gks), array_length(_e.s)); _i++) {
        for (var _j = 0; is_array(_gks[_i]) && _j < min(array_length(_gks[_i]), MP_DG_CHUNK); _j++) {
            var _c = _e.s[_i] + _j;
            // water and void cells have no ground kind (Grid.gml:23, 1312); JSON brings that back as null, never write it
            if !is_real(_gks[_i][_j]) || _c >= array_length(_g.node_terrain_ground_kind) || _g.node_terrain_ground_kind[_c] == _gks[_i][_j] { continue; }
            _r.dn = mp_dg_diff_log(_r.dn, string(_l) + ":" + string(_c % _w) + "," + string(_c div _w), "ground " + string(_gks[_i][_j]), "ground " + string(_g.node_terrain_ground_kind[_c]));
            var _tev = { k: "tgk", cx: _c % _w, cy: _c div _w, gk: _gks[_i][_j] };
            if (mp_apply_event(_g, _tev, _cur)) { _r.edits++; }
        }
    }
    // rugs as objects: hers that differ go (rgone's way), his that differ come (rspawn's way); rgone first, rspawn refuses a covered cell
    var _rs = mp_sect_rugs(_g, _e.s);
    var _rmk = [];
    for (var _q = 0; _q < array_length(_rs.n); _q++) { array_push(_rmk, mp_sect_key(_rs.n[_q])); }
    var _hrk = is_array(_e[$ "rk"]) ? _e.rk : [];
    var _hr = is_array(_e[$ "r"]) ? _e.r : [];
    var _rd = mp_sect_diff(_rmk, _hrk);
    for (var _q = 0; _q < array_length(_rd.drop); _q++) {
        var _rc = _rs.c[_rd.drop[_q]];
        _r.dn = mp_dg_diff_log(_r.dn, string(_l) + ":" + string(_rc % _w) + "," + string(_rc div _w), "(not rug " + _rmk[_rd.drop[_q]] + ")", "rug " + _rmk[_rd.drop[_q]]);
        var _rev = { k: "rgone", cx: _rc % _w, cy: _rc div _w, oid: _g.node_rug_id[_rc] };
        if (mp_apply_event(_g, _rev, _cur)) { _r.edits++; }
    }
    for (var _q = 0; _q < array_length(_rd.add); _q++) {
        var _ro = (_rd.add[_q] < array_length(_hr)) ? _hr[_rd.add[_q]] : undefined;
        if !is_struct(_ro) || !is_real(_ro[$ "top_left_x"]) || !is_real(_ro[$ "top_left_y"]) { continue; }
        _r.dn = mp_dg_diff_log(_r.dn, string(_l) + ":" + string(_ro.top_left_x) + "," + string(_ro.top_left_y), "rug " + string(_hrk[_rd.add[_q]]), "(not rug " + string(_hrk[_rd.add[_q]]) + ")");
        var _sev = { k: "rspawn", cx: _ro.top_left_x, cy: _ro.top_left_y, obj: _ro };
        if (mp_apply_event(_g, _sev, _cur)) { _r.edits++; }
        else { mp_sect_ask_whole(_l); } // a rug of hers outside the section covers its corner: the place goes whole once, as for a building
    }
    var _ns = mp_sect_nodes(_g, _e.s);
    var _mk = [];
    for (var _m = 0; _m < array_length(_ns.n); _m++) { array_push(_mk, mp_sect_key(_ns.n[_m])); }
    var _d = mp_sect_diff(_mk, _e.k);
    _sec.kept = [];
    for (var _v = 0; _v < array_length(_ns.n); _v++) { if !array_contains(_d.drop, _v) { array_push(_sec.kept, _ns.n[_v]); } }
    for (var _a = 0; _a < array_length(_d.drop); _a++) {
        var _n = _ns.n[_d.drop[_a]];
        var _at = string(_l) + ":" + string(_n.top_left_x) + "," + string(_n.top_left_y);
        if object_id_to_object_category(_n.object_id) == ObjectCategory.Building { mp_sect_ask_whole(_l); show_debug_message("[MT] section " + _at + ": her building differs, the place is asked whole next"); continue; }
        _r.dn = mp_dg_diff_log(_r.dn, _at, "(not " + _mk[_d.drop[_a]] + ")", "object " + _mk[_d.drop[_a]]);
        var _cc = _ns.c[_d.drop[_a]];
        var _gev = { k: "gone", cx: _cc % _w, cy: _cc div _w, oid: _n.object_id };
        if (mp_apply_event(_g, _gev, _cur)) { _r.edits++; }
    }
    var _invs = is_array(_e[$ "i"]) ? _e.i : [];
    for (var _b = 0; _b < array_length(_d.add); _b++) {
        var _hk = _e.k[_d.add[_b]];
        var _ho = (_d.add[_b] < array_length(_e.o)) ? _e.o[_d.add[_b]] : undefined;
        if !is_string(_hk) || !is_struct(_ho) { continue; }
        var _hid = real(string_copy(_hk, 1, string_pos("@", _hk) - 1));
        if object_id_to_object_category(_hid) == ObjectCategory.Building { mp_sect_ask_whole(_l); show_debug_message("[MT] section of " + string(_l) + ": his building " + _hk + " differs, the place is asked whole next"); continue; }
        _r.dn = mp_dg_diff_log(_r.dn, string(_l) + ":" + string(_ho[$ "top_left_x"]) + "," + string(_ho[$ "top_left_y"]), "object " + _hk, "(not " + _hk + ")");
        // fspawn's way (his placed object): its own inventory as index 0
        var _ii = _ho[$ "inventory"];
        var _ev = { k: "fspawn", obj: _ho, invs: [] };
        if is_real(_ii) && _ii >= 0 && _ii < array_length(_invs) && is_array(_invs[_ii]) { _ho.inventory = 0; _ev.invs = [_invs[_ii]]; }
        else if _ii != undefined { struct_remove(_ho, "inventory"); }
        if (mp_apply_event(_g, _ev, _cur)) { _r.edits++; }
    }
    return _r;
}

// AP-51: the apply waiting now is her partial copy (she asked for it, no full copy is on its way): it never locks chests or crafting
// (user 14.12.2026; Beta 2.1 showed "Chests open once the host's farm has arrived" with every repair). MpChests.gml, MpHooks.gml.
function mp_world_part_inbound() {
    var _w = global.mp_dg.want;
    return _w != undefined && _w.asked && global.mp_fade == undefined && global.mp_resync_wait <= 0;
}

// AP-51: her partial copy, in place and without a fade (user 14.12.2026: no black screen in play). Only the places, chests, facts and
// purse it carries are replaced; the room is entered again only when it replaced the one she stands in. What differed is logged per entry
// ("[MT] digest diff", mp_dg_diff_grid), so the change that had no event can be named. A copy she did not ask for (or no longer wants) is dropped.
function mp_world_apply_part(snapshot) {
    var _d = global.mp_dg;
    if !mp_dg_part_wanted(snapshot) {
        show_debug_message("[MT] partial copy " + string(snapshot[$ "part"]) + " dropped: not the one asked for");
        return false;
    }
    if !mp_local_only() { mp_grid_flush("part"); } // her changes no scan has sent yet (a chest just closed) would go under with what the copy replaces
    var _t0 = get_timer();
    var _tp = _t0; // sub-timers wp_*: which step of a partial copy costs (diag reports)
    var _w = _d.want;
    _d.want = undefined;
    var header = snapshot[$ "header"];
    var _ls = is_array(snapshot[$ "locations"]) ? snapshot.locations : [];
    var _locs = [];
    for (var _i = 0; _i < array_length(_ls); _i++) { array_push(_locs, _ls[_i].loc); }
    var _keys = is_array(snapshot[$ "keys"]) ? snapshot.keys : [];
    var _dk = _w.ks; // her keys of those buckets, his in "keys": an entry only one side has is in one of the two lists
    for (var _k = 0; _k < array_length(_keys); _k++) { array_push(_dk, _keys[_k]); }
    var _here = GRID != undefined && GRID.dyn_index == undefined && array_contains(_locs, GRID.location_id);
    var _dn = 0;

    var _had = [], _got = []; // the chests she has now, those of them that take his slots (mp_ev_redo_skip)
    for (var _h = 0; _h < STORAGE_NODES.count(); _h++) { array_push(_had, STORAGE_NODES.get(_h)); }
    var _tib = [];
    try { _tib = mp_collect_turn_in_boxes(_locs); } catch (_te) {}
    try { mp_bld_empty_copy(snapshot[$ "cgv"]); } catch (_bee) { mp_prog_err("bld_empty", _bee); } // before her private stacks are taken up
    var _private = [];
    try { _private = mp_world_keep_private(); } catch (_pe) { show_debug_message("[MT] keep private stacks failed: " + string(_pe)); }
    if _here { mp_animal_hold_clear(); with obj_player_animal { instance_destroy(); } }
    var _fb = undefined;
    if is_struct(header) && header[$ "has_farm_terrain"] == true && file_exists(mp_dir() + MP_WORLD_TERRAIN_FILE) { _fb = buffer_load(mp_dir() + MP_WORLD_TERRAIN_FILE); }
    var _old = [];
    var _has_lost = false;
    for (var _l = 0; _l < array_length(_ls); _l++) {
        var _prev = GRIDS[_ls[_l].loc];
        if !mp_world_load_loc(_ls[_l], header, _fb, _old) { continue; }
        if _ls[_l][$ "lost"] != undefined && _ls[_l].loc == CURRENT_LOCATION_ID { _has_lost = true; }
        try { _dn = mp_dg_diff_grid(_prev, GRIDS[_ls[_l].loc], _ls[_l].loc, _dk, _dn); } catch (_de) { mp_prog_err("digest_diff", _de); }
    }
    if _fb != undefined { buffer_delete(_fb); }
    mp_forget_old_nodes(_old);
    if array_contains(_locs, LocationId.Farm) {
        global.__buildings = undefined;
        mp_prog_sold_out();
        global.mp_bell_due = {}; // as the full copy
        try { setup_expansion_blockers(GRIDS[LocationId.Farm]); } catch (_xe) { show_debug_message("[MT] partial: expansion blockers failed: " + string(_xe)); } // as the full copy (Game.gml:339)
    }
    try { mp_strip_turn_in_boxes(_locs); mp_reinsert_turn_in_boxes(_tib); } catch (_be) { show_debug_message("[MT] partial: turn-in boxes failed: " + string(_be)); }

    mp_job_done("wp_load", _tp); _tp = get_timer();
    // AP-52: sections edit her grids in place (only what differs), animals take his flags
    var _sc = is_array(snapshot[$ "sect"]) ? snapshot.sect : [];
    var _sredo = [];
    for (var _q = 0; _q < array_length(_sc); _q++) {
        if !is_struct(_sc[_q]) { continue; }
        try {
            _dn = mp_world_apply_sect(_sc[_q], _dn, _sredo).dn;
        } catch (_se) { mp_prog_err("part_sect", _se); }
    }
    var _an = is_array(snapshot[$ "anim"]) ? snapshot.anim : [];
    var _ak = [];
    for (var _a = 0; _a < min(array_length(_an), MP_DG_KEYS_MAX); _a++) {
        if !is_struct(_an[_a]) || !is_real(_an[_a][$ "btlx"]) || !is_real(_an[_a][$ "btly"]) || !is_real(_an[_a][$ "idx"]) { continue; }
        array_push(_ak, "a:" + string(_an[_a].btlx) + ":" + string(_an[_a].btly) + ":" + string(_an[_a].idx));
        try { mp_apply_animal_state(_an[_a]); } catch (_ae2) { mp_prog_err("part_anim", _ae2); }
    }

    mp_job_done("wp_sect", _tp); _tp = get_timer();
    // chests by the digest's key, in the order of the storage list on both sides
    var _ch = is_array(snapshot[$ "chests"]) ? snapshot.chests : [];
    var _used = {};
    for (var _c = 0; _c < STORAGE_NODES.count() && array_length(_ch) > 0; _c++) {
        var _s = STORAGE_NODES.get(_c);
        if !is_struct(_s) || _s[$ "inventory"] == undefined { continue; }
        var _ck = "c:" + string(_s.top_left_x) + ":" + string(_s.top_left_y) + ":" + string(_s.object_id);
        var _nth = _used[$ _ck] ?? 0;
        var _seen = 0;
        for (var _j = 0; _j < array_length(_ch); _j++) {
            if _ch[_j][$ "k"] != _ck { continue; }
            if _seen++ != _nth { continue; }
            _used[$ _ck] = _nth + 1;
            try {
                var _mine = mp_dg_chest_txt(_s.inventory);
                var _his = mp_dg_canon(_ch[_j].i);
                if _mine != _his { _dn = mp_dg_diff_log(_dn, _ck, string_copy(_his, 1, 300), string_copy(_mine, 1, 300)); }
                _s.inventory.deserialize(_ch[_j].i);
                array_push(_got, _s);
            } catch (_ce) { mp_prog_err("part_chest", _ce); }
            break;
        }
    }
    mp_job_done("wp_chest", _tp); _tp = get_timer();
    // facts as a p_fc event (baselines included); her facts of those buckets he has not are in its "del" (mp_dg_part_take)
    var _fx = snapshot[$ "facts"];
    var _jl = undefined; // her live facts before the repair (mp_dg_zero_log)
    if is_struct(_fx) && is_struct(_fx[$ "f"]) && is_array(_fx[$ "del"]) {
        var _all = T2R.read_world();
        _jl = _all;
        var _fn = struct_get_names(_fx.f);
        for (var _f = 0; _f < array_length(_fn); _f++) {
            if string(_all[$ _fn[_f]]) != string(_fx.f[$ _fn[_f]]) { _dn = mp_dg_diff_log(_dn, "f:" + _fn[_f], _fx.f[$ _fn[_f]], _all[$ _fn[_f]]); }
        }
        for (var _f = 0; _f < array_length(_fx.del); _f++) {
            if _all[$ _fx.del[_f]] != undefined { _dn = mp_dg_diff_log(_dn, "f:" + string(_fx.del[_f]), "(none)", _all[$ _fx.del[_f]]); }
        }
        try { mp_prog_on_facts(_fx); } catch (_fe) { mp_prog_err("part_facts", _fe); }
    }
    var _pg = snapshot[$ "prog"];
    if is_struct(_pg) {
        if ARI.gold - mp_prog_gold_debt() != _pg.gold { _dn = mp_dg_diff_log(_dn, "p:gold", _pg.gold, ARI.gold - mp_prog_gold_debt()); }
        if ARI.renown != _pg.renown { _dn = mp_dg_diff_log(_dn, "p:renown", _pg.renown, ARI.renown); }
        try { mp_prog_snap_num("g", _pg.gold, _pg.acks.g, _pg[$ "ep"]); } catch (_ge) { mp_prog_err("part_gold", _ge); }
        try { mp_prog_snap_num("r", _pg.renown, _pg.acks.r, _pg[$ "ep"]); } catch (_re) { mp_prog_err("part_renown", _re); }
    }
    mp_job_done("wp_facts", _tp); _tp = get_timer();
    _d.diffs += _dn;
    if _dn == 0 && array_length(_w.b) > 0 { try { mp_dg_zero_log(_w, snapshot, is_struct(_fx) ? _fx[$ "f"] : undefined, _jl); } catch (_ze) { mp_prog_err("digest_zero", _ze); } }
    if _w[$ "sb"] == true { global.mt_sortbox_stale = {}; global.mt_sortbox_dgk = []; } // the lost answers' chests hold the host's slots now

    var _sw = _here ? mp_world_grid_swap() : undefined;
    if _here && _has_lost { with obj_item { instance_destroy(); } }
    try { mp_world_restore_private(_private, _here && _has_lost); } catch (_pse) { show_debug_message("[MT] restore private stacks failed: " + string(_pse)); }
    global.mp_resync_wait = -1;
    global.mp_resync_live = false;
    mp_world_reset_baselines();
    global.mp_store_ref = []; // the chest scan takes the new contents as its base (mp_scan_storage), nothing goes back
    var _redo = { locs: _locs, any: ["p_fc"], sect: _sredo, had: _had, got: _got };
    if is_struct(_pg) { array_push(_redo.any, "p_nd", "p_nb"); }
    var _ja = snapshot[$ "joiner_ack"];
    if snapshot[$ "joiner_sess"] != global.mp_ev_session || !is_real(_ja) { _ja = 0; }
    mp_world_replay_own(_ja, _redo);
    try { mp_cgive_copy(snapshot[$ "cgv"], _here); } catch (_ce2) { show_debug_message("[MT] chest settlements failed: " + string(_ce2)); }
    try { mp_items_award_apply(snapshot[$ "iaw"], _here); } catch (_ae) { show_debug_message("[MT] awarded stacks failed: " + string(_ae)); }
    try { mp_prog_ftrap_copy(snapshot[$ "ftd"], _ja, snapshot[$ "joiner_sess"], _here); } catch (_fe2) { show_debug_message("[MT] fish trap ask failed: " + string(_fe2)); }
    // the host's events after the copy was built come again, but only those of what it replaced (mp_ev_redo_skip)
    var _hp = snapshot[$ "host_pid"];
    if _hp != undefined && is_real(snapshot[$ "ev_seq"]) && global.mp_evsess_by_pid[$ string(_hp)] == snapshot[$ "ev_sess"] {
        var _mark = global.mp_evseq_by_pid[$ string(_hp)];
        if is_real(_mark) && _mark > snapshot.ev_seq {
            _redo.pid = string(_hp);
            _redo.upto = _mark;
            global.mp_ev_redo = _redo;
            global.mp_evseq_by_pid[$ string(_hp)] = snapshot.ev_seq;
        }
    }
    mp_job_done("wp_redo", _tp); _tp = get_timer();
    if _here { mp_world_retaxi(snapshot, _sw); }
    mp_job_done("wp_taxi", _tp);
    show_debug_message("[MT] partial copy " + _w.n + " applied: " + string(array_length(_locs)) + " location(s) " + string(_locs) + ", "
        + string(array_length(_sredo)) + " section place(s), " + string(array_length(_ak)) + " animal(s), "
        + string(array_length(_ch)) + " chest(s), " + string(_dn) + " diff line(s), room " + (_here ? "entered again" : "kept") + ", "
        + string((get_timer() - _t0) div 1000) + " ms");
    return true;
}

