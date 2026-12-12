// Lab helpers for the villager sync review (S33a, MpNpc.gml). Registered from MpLab.gml (mp_lab_register); the mod itself never calls them.

function mp_lab_npc2_register() {
    mmapi_debug_register_fn("mp_lab_npc_feed", mp_lab_npc_feed, { description: "S33a joiner: feed one host value as JSON through the real ingest (ns row without q, np row, npe = np row then its following ends, npt event)" });
    mmapi_debug_register_fn("mp_lab_npc_lpath", mp_lab_npc_lpath, { description: "S33a: the game's local path between two room points, and whether their cells are taken" });
    mmapi_debug_register_fn("mp_lab_npc_taken", mp_lab_npc_taken, { description: "S33a: cells of a room rectangle, # taken, . free, blank off the grid" });
    mmapi_debug_register_fn("mp_lab_npc_guards", mp_lab_npc_guards, { description: "S33a: guards and notes of the villager sync by reason; reset zeroes them" });
}

// _kind "ns": _json is a row without its counter [i, loc, x, y, arrived, name, (dyn_index)]; "np": a probe row [i, x, y, cardinal, (anim)]
// of this room; "npe": the same, then the following of that villager ends with a write (as when the host leaves); "npt": an event struct;
// "nps": [i, x1, y1, x2, y2, cardinal]: a sample at 1, one frame of following, a sample at 2, one frame gliding half way, then the following
// ends without a write (her room change, a scene, a new day: S8) and the villager's data stays where the glide put it. Runs like mp_npc_apply / the event apply does, errors count in mp_npc_fail.
function mp_lab_npc_feed(_kind, _json) {
    var _st = mp_npc_st();
    try {
        var _v = json_parse(_json);
        if _kind == "ns" { array_insert(_v, 0, _st.kq + 1); mp_npc_ingest(_st, _st.ktok, [_v]); }
        else if _kind == "np" || _kind == "npe" {
            mp_npc_ingest_p(_st, [_st.ktok, CURRENT_LOCATION_ID, [[_st.kpc + 1, 0, [_v], CURRENT_LOCATION_ID]]]);
            if _kind == "npe" { mp_npc_unfollow(_st, _v[0], true); }
        }
        else if _kind == "nps" {
            var _f = undefined;
            var _t0 = current_time() - 1000; // two samples 1 s apart; play at the first, then half way along the glide (mp_npc_sample_play)
            for (var _k = 0; _k < 2; _k++) {
                mp_npc_ingest_p(_st, [_st.ktok, CURRENT_LOCATION_ID, [[_st.kpc + 1, 0, [[_v[0], _v[1 + 2 * _k], _v[2 + 2 * _k], _v[5]]], CURRENT_LOCATION_ID, _t0 + 1000 * _k]]]);
                _f = _st.fol[_v[0]];
                if _f == undefined { return "sample refused (guard " + mp_npc_g().gwhy + ")"; }
                _st.play = (_k == 0) ? _t0 : (max(_t0, _t0 + 1000 - 2 * MP_NPC_PROBE_MS) + _t0 + 1000) / 2;
                if !mp_npc_do(_st, _v[0], MP_NPC_OP_FOLLOW, _f) { return "follow refused (phase " + string(mp_npc_phase(_st, _v[0])) + ")"; }
            }
            var _p = NPCS[_v[0]].location_position.pos;
            var _at = { x: _p.x, y: _p.y, taken: PATHFINDING.get_local_position_is_taken(_p.x div 8, _p.y div 8) };
            mp_npc_unfollow(_st, _v[0], false);
            return _at;
        }
        else if _kind == "npt" { mp_npc_on_hold(_v, 0); }
        else { return "kind: ns, np, npe, nps or npt"; }
    } catch (_e) { mp_npc_fail(_st, _e); return "fail " + string(_e); }
    return { fails: _st.fails, off: _st.off, kq: _st.kq, kpc: _st.kpc, following: _st.nfol, guard: mp_npc_g().guard, gwhy: mp_npc_g().gwhy };
}

function mp_lab_npc_lpath(_x0, _y0, _x1, _y1) {
    var _p = PATHFINDING.calculate_local_path(_x0, _y0, _x1, _y1, true);
    return { ok: _p != undefined, err: string(PATHFINDING.last_error), taken0: PATHFINDING.get_local_position_is_taken(_x0 div 8, _y0 div 8),
        taken1: PATHFINDING.get_local_position_is_taken(_x1 div 8, _y1 div 8), grid0: GRID.try_node_index_for_room_position(_x0, _y0) != undefined };
}

function mp_lab_npc_taken(_x0, _y0, _x1, _y1) {
    var _rows = [];
    for (var _cy = _y0 div 8; _cy <= _y1 div 8; _cy++) {
        var _r = string(_cy * 8) + " ";
        for (var _cx = _x0 div 8; _cx <= _x1 div 8; _cx++) {
            _r += (GRID.try_node_index_for_room_position(_cx * 8 + 4, _cy * 8 + 4) == undefined) ? " " : (PATHFINDING.get_local_position_is_taken(_cx, _cy) ? "#" : ".");
        }
        array_push(_rows, _r);
    }
    return { x0: (_x0 div 8) * 8, rows: _rows };
}

// Guards (writes left out) and notes (only counted) by reason since the last reset; the stress test fails a run on "partner value the
// game cannot take" (a real host's values always fit).
function mp_lab_npc_guards(_cmd) {
    var _g = mp_npc_g();
    if _cmd == "reset" || _g[$ "gn"] == undefined { _g.gn = {}; }
    return _g.gn;
}
