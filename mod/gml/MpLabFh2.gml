// Lab helpers for her figure on its way to the host (S49 part 2a, MpFarmhandNet.gml). Registered from MpLab.gml (mp_lab_register);
// the mod itself never calls them. No full key and no figure content leaves through them.

function mp_lab_fh2_register() {
    mmapi_debug_register_fn("mp_lab_fh2_state", mp_lab_fh2_state, { description: "S49-2a: transport state of both roles (counters, drops, waits)" });
    mmapi_debug_register_fn("mp_lab_fh2_dump", mp_lab_fh2_dump, { description: "S49-2a host: write the filed figure of the partner to a path (compare on the joiner with mp_lab_fh_same)" });
    mmapi_debug_register_fn("mp_lab_fh2_forge", mp_lab_fh2_forge, { description: "S49-2a joiner: send a forged part (epoch, rev, jump, section, type, big, item, slots)" });
    mmapi_debug_register_fn("mp_lab_fh2_flush", mp_lab_fh2_flush, { description: "S49-2a joiner: everything changed goes out now, flag as arg (empty, eod, morn, bye)" });
    mmapi_debug_register_fn("mp_lab_fh2_journal", mp_lab_fh2_journal, { description: "S49-2a host: the journal's save as the game runs it (LOAD_SEQUENCE.start), time until the save ran" });
    mmapi_debug_register_fn("mp_lab_fh2_cost", mp_lab_fh2_cost, { description: "S49-2a: read and stringify time (us) and bytes per section, as her beat pays them" });
    mmapi_debug_register_fn("mp_lab_fht_break", mp_lab_fht_break, { description: "S49-2b host: break the stored figure of the partner (struct: no pronouns; item: an unknown item name)" });
    mmapi_debug_register_fn("mp_lab_fht_unbed", mp_lab_fht_unbed, { description: "S49-2b host: take away the bed her stored figure sleeps in" });
    mmapi_debug_register_fn("mp_lab_fht_state", mp_lab_fht_state, { description: "S49-2b: temporary save mark, fill, question, notices said" });
    mmapi_debug_register_fn("mp_lab_fht_checkcost", mp_lab_fht_checkcost, { description: "S49-2b host: time (us) of the check each world copy runs on her stored figure, mean and max of n runs" });
}

// Host: her stored entry (the one key there is when the partner is gone), or undefined.
function mp_lab_fht_entry() {
    var _st = mt_fh_store();
    return (array_length(_st) > 0) ? _st[0] : undefined;
}

function mp_lab_fht_break(_kind) {
    var _en = mp_lab_fht_entry();
    if (_en == undefined) { return { ok: false, why: "no figure" }; }
    if (_kind == "struct") { struct_remove(_en.sec.id, "pronouns"); return { ok: true }; }
    var _inv = _en.sec.inv.inventory;
    for (var _i = 0; _i < array_length(_inv); _i++) {
        if (is_struct(_inv[_i][$ "item"])) { _inv[_i].item.item_id = "mt_lab_no_such_item"; return { ok: true, slot: _i }; }
    }
    return { ok: false, why: "empty bag" };
}

function mp_lab_fht_unbed() {
    var _en = mp_lab_fht_entry();
    var _b = (_en != undefined) ? _en.sec[$ "home"][$ "last_bed_used"] : undefined;
    if (!is_struct(_b)) { return { ok: false, why: "no bed" }; }
    var _g = GRIDS[try_string_to_location_id(_b.location_id)];
    var _n = _g.node_parent[_b.ni];
    if (_n == undefined) { return { ok: false, why: "no object there" }; }
    var _id = _n.object_id;
    return { ok: erase_object_node(_g, _b.ni), was: object_id_to_string(_id), loc: _b.location_id, ni: _b.ni };
}

function mp_lab_fht_checkcost(_n = 20) {
    var _en = mp_lab_fht_entry();
    if (_en == undefined) { return { ok: false, why: "no figure" }; }
    var _sum = 0, _max = 0;
    for (var _i = 0; _i < _n; _i++) {
        var _t = get_timer();
        mt_fh_check_now(_en.sec);
        var _d = get_timer() - _t;
        _sum += _d; _max = max(_max, _d);
    }
    return { ok: true, n: _n, mean_us: _sum / _n, max_us: _max };
}

function mp_lab_fht_state() {
    var _a = global[$ "mp_fht_ask"];
    return { temp: global[$ "mp_fht_temp"], fill: is_struct(global[$ "mp_fht_fill"]), fhblock: global[$ "mp_fht_fhblock"], hint: global[$ "mp_fht_hint"],
             ask: (_a != undefined) ? { open: _a.open, key4: string_copy(_a.key, 1, 4) } : undefined, said: global[$ "mp_fht_said"], said_new: struct_get_names(global[$ "mp_fht_said_new"] ?? {}),
             bed: ARI.last_bed_used, loc: instance_exists(obj_ari) ? location_id_to_string(CURRENT_LOCATION_ID) : undefined,
             x: instance_exists(obj_ari) ? obj_ari.x : undefined, y: instance_exists(obj_ari) ? obj_ari.y : undefined,
             stamina: ARI.get_stamina(), max_stamina: ARI.get_max_stamina(), cal: CALENDAR.time };
}

function mp_lab_fh2_state() {
    var _h = global[$ "mp_fhn_h"], _j = global[$ "mp_fhn_j"], _p = global[$ "mp_partner"];
    var _o = { on: mt_fh_enabled(), role: mt_role(), bound: global[$ "mp_fhn_bound"], save_wait: global[$ "mp_fhn_save"] != undefined, journal: global[$ "mp_lab_fh2_j"],
               saved: (global[$ "mp_fhn_saved"] != undefined) ? mt_fh_ident(global.mp_fhn_saved.path) : undefined, wrapped: (LOAD_SEQUENCE != undefined && LOAD_SEQUENCE[$ "__mt_fhn_start"] != undefined) };
    if (_h != undefined) {
        _o.host = { ep4: string_copy(_h.ep, 1, 4), key6: string_copy(_h.key, 1, 6), base: _h.base, max: _h.max, seen: _h.seen, got: _h.got, bad: _h.bad,
                    why: _h.why, q: _h.q, srev: _h.srev, pend: _h.pend != undefined, morn: _h.morn_at != undefined };
    }
    if (_j != undefined) {
        _o.join = { ep4: string_copy(_j.ep, 1, 4), rev: _j.rev, queued: array_length(_j.q), sent: struct_get_names(_j.sent), fq: _j.fq, fa: _j.fa,
                    fresh: _j.fresh != undefined, eod_cal: _j.eod_cal, kick: _j.kick, ready: mt_fhn_join_ready(), out: _j.out, lost: _j.lost, again: _j.again };
    }
    if (is_struct(_p)) { _o.partner = { fhr: _p[$ "fhr"], fhe4: string_copy(string(_p[$ "fhe"] ?? ""), 1, 4), fha: _p[$ "fha"], fhq: _p[$ "fhq"], fhg: _p[$ "fhg"], zz: _p[$ "zz"] }; }
    return _o;
}

// Host: the partner's filed figure as { <section>: {...} } into _path.
function mp_lab_fh2_dump(_path) {
    var _h = global[$ "mp_fhn_h"], _p = global[$ "mp_partner"];
    var _en = (_h != undefined) ? mt_fhn_entry(_h.key) : undefined;
    if (_en == undefined && is_struct(_p)) { _en = mt_fhn_entry(mt_fh_key(_p[$ "player_id"])); }
    if (_en == undefined) { return { ok: false }; }
    save_text_file(_path, json_stringify(_en.sec));
    return { ok: true, rev: _en.rev, cal: _en.cal, eod: _en[$ "eod"], name: _en.name, secs: struct_get_names(_en.sec), keys: array_length(_en.keys) };
}

// Joiner: one forged part through the real transport (her relay, the host's relay, the host's check). A forged bag travels with her
// honest stats, as the pair rule wants.
function mp_lab_fh2_forge(_kind) {
    var _j = mt_fhn_join();
    if (!mt_fhn_join_ready()) { return { ok: false, why: "no transport" }; }
    var _path = mp_dir() + "/fh_out.json";
    if (file_exists(_path)) { return { ok: false, why: "busy" }; }
    var _rev = _j.rev + 1, _ep = _j.ep, _s = "day";
    var _d = mt_fh_clone(mt_fh_read_section("day"));
    switch (_kind) {
        case "epoch":   _ep = "deadbeef"; break;
        case "rev":     _rev = 1; break;
        case "jump":    _rev = MT_FHN_REV_MAX; break; // a valid part with the highest counter: it must not be filed
        case "section": _s = "pockets"; break;
        case "type":    _d.has_gossiped_today = "yes"; break;
        case "big":
            _d.used_object_today = [];
            for (var _i = 0; _i < 5000; _i++) { array_push(_d.used_object_today, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" + string(_i)); }
            break;
        case "item":
            _s = "inv"; _d = mt_fh_clone(mt_fh_read_section("inv"));
            for (var _k = 0; _k < array_length(_d.inventory); _k++) {
                if (is_struct(_d.inventory[_k][$ "item"])) { _d.inventory[_k].item.item_id = "not_a_real_item"; break; }
            }
            break;
        case "slots":
            _s = "inv"; _d = mt_fh_clone(mt_fh_read_section("inv"));
            while (array_length(_d.inventory) < 500) { array_push(_d.inventory, { required_tags: [], count: 0 }); }
            break;
        default: return { ok: false, why: "unknown kind" };
    }
    if (_kind != "rev" && _kind != "jump") { _j.rev = _rev; }
    var _parts = [{ v: MT_FHN_VER, ep: _ep, s: _s, rev: _rev, cal: int64(CALENDAR.time), f: "", d: _d }];
    if (_s == "inv") { array_push(_parts, { v: MT_FHN_VER, ep: _ep, s: "core", rev: _rev, cal: int64(CALENDAR.time), f: "", d: mt_fh_clone(mt_fh_read_section("core")) }); }
    var _txt = json_stringify(_parts);
    save_text_file(_path + ".tmp", _txt);
    file_rename(_path + ".tmp", _path);
    __mt_runtime().out_at = 0;
    return { ok: true, kind: _kind, rev: _rev, parts: array_length(_parts), bytes: string_byte_length(_txt) };
}

function mp_lab_fh2_flush(_f) {
    if (!mt_fhn_join_ready()) { return { ok: false, why: "no transport" }; }
    var _j = mt_fhn_join();
    var _flag = (_f == undefined) ? "" : string(_f);
    var _t = get_timer();
    var _n = mt_fhn_flush(_j, _flag, _flag == "bye");
    return { ok: true, parts: _n, us: get_timer() - _t, rev: _j.rev, queued: array_length(_j.q) };
}

// Host: what the journal does after "Yes" (Interact.gml:645-668), into the scratch slot 1000000012.
function mp_lab_fh2_journal() {
    global.mp_lab_fh2_j = { t0: get_timer(), us: undefined };
    LOAD_SEQUENCE.start("misc_local/saving", function() {
        ARI.save_position = new LocationPosition(CURRENT_LOCATION_ID, Vec2(obj_ari.x, obj_ari.y));
        save_game(exact_save_path(Game.unique_identifier, true, 1000000012));
        global.mp_lab_fh2_j.us = get_timer() - global.mp_lab_fh2_j.t0;
        return true;
    });
    return { started: true, waits: global[$ "mp_fhn_save"] != undefined };
}

function mp_lab_fh2_cost() {
    var _ns = mt_fh_section_names(), _o = {}, _all = 0;
    for (var _i = 0; _i < array_length(_ns); _i++) {
        var _t = get_timer();
        var _txt = json_stringify(mt_fh_clone(mt_fh_read_section(_ns[_i])));
        var _us = get_timer() - _t;
        _o[$ _ns[_i]] = [_us, string_byte_length(_txt)];
        _all += _us;
    }
    _o.all_us = _all;
    return _o;
}
