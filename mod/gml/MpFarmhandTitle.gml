// S49 part 2b (docs/PLAN-HOSTSAVE.md sections 4, 6, 7): the joiner starts only her temporary save of this host farm or a New Game whose
// creation is filled from her figure on the host; never a lasting co-op save, never her solo farm. Her save is marked temp and farm in the
// sidecar, the Load list tags it, loading it alone shows a notice once. The host is asked when a figure nobody plays waits and an unknown
// player joins (ask). The rest rule runs once when her figure's day lies before the world's. The mod never deletes a save.
// Hooks only elsewhere: MpTitle.gml (stage "fh"), MpSaves.gml (tag, newest guest, creation), MpMenu.gml (sidecar), MpFarmhand.gml.

#macro MT_FHT_HELLO_FRAMES 60    // her title state needs about this long to reach the host before she asks for a copy (title tick: every frame)
#macro MT_FHT_COPY_FRAMES 1500   // a copy that has not come this long after the ask is asked for again (his relay waits 20 s for his game)
#macro MT_FHT_TRIES 4            // copies she asks for while the host does not know her; then the start as before the figure file (mt_fh_tick asks on)
#macro MT_FHT_ASK_AGAIN 1800     // while the host chooses (ask), a new copy every 30 s (each one costs him a world copy and a check)

global.mp_fht_temp = global[$ "mp_fht_temp"];       // { farm } while the running game is her temporary save of that host farm
global.mp_fht_fill = global[$ "mp_fht_fill"];       // { id, look } of her figure for the creation of a New Game, set by the title
global.mp_fht_fhblock = global[$ "mp_fht_fhblock"]; // the loaded save's sidecar has the block fh: a missing figure file is a loss, not an old save

// ---------------------------------------------------------------- pure

// Her saves for a start, newest first: { path, tag (mt_save_tag), farm (sidecar), name (header), wid (sidecar: the host farm a guest save
// holds) }. The temporary save of this farm and her newest unmarked guest save; a temporary save of another farm, a guest save of another
// host farm (_wid), a solo farm, a host save, a backup never. No farm (the start as before the figure file, e.g. the switch off on her side):
// a temporary save counts as the guest save it was before it was marked. mig: her newest unmarked guest save of exactly this host farm,
// the one her figure moves from (S50); a guest save without a farm id (before 5.5.9) never moves.
function mt_fht_pick_saves(_rows, _farm, _wid = "") {
    var _out = { temp: undefined, guest: undefined, mig: undefined };
    var _here = is_string(_farm) && _farm != "";
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _r = _rows[_i];
        var _rw = _r[$ "wid"] ?? "";
        if (_r.tag == "save_tag_temp" && _here) {
            if (_out.temp == undefined && _r.farm == _farm) { _out.temp = { path: _r.path, name: _r.name }; }
        } else if ((_r.tag == "save_tag_guest" || _r.tag == "save_tag_temp") && (_wid == "" || _rw == "" || _rw == _wid)) {
            if (_out.guest == undefined) { _out.guest = _r.path; }
            if (_out.mig == undefined && _r.tag == "save_tag_guest" && _wid != "" && _rw == _wid) { _out.mig = _r.path; }
        }
    }
    return _out;
}

// The joiner's start from the copy's figure part _p and her saves (mt_fht_pick_saves). act: old (no part: as before), wait (the host does
// not know her yet), ask (the host is asked), bad (no start), load (path), new (fill: creation filled from the figure and locked).
function mt_fht_decide(_p, _saves) {
    if (!is_struct(_p)) { return { act: "old" }; }
    if (_p[$ "seen"] != true) { return { act: "wait" }; }
    var _st = _p[$ "state"];
    if (_st == "ask") { return { act: "ask" }; }
    if (_st == "bad") { return { act: "bad" }; }
    var _t = _saves.temp;
    if (_st == "known") {
        var _id = is_struct(_p[$ "fig"]) ? _p.fig[$ "id"] : undefined;
        var _name = is_struct(_id) ? _id[$ "name"] : undefined;
        if (_t != undefined && is_string(_name) && _t.name == _name) { return { act: "load", path: _t.path }; }
        return { act: "new", fill: true };
    }
    if (_st == "new") { // her first figure on this farm: from her guest save of it while the host never held one of hers (S50)
        if (_p[$ "mig"] != true && _saves[$ "mig"] != undefined) { return { act: "load", path: _saves.mig, mig: true }; }
        // the host holds no figure of hers in this save (link lost before it was filed, an older save of the farm): her visit save of
        // this farm, never a blank one; blank only when the host chose a new character for her (S49 (l))
        if (_p[$ "blank"] != true && _saves[$ "temp"] != undefined) { return { act: "load", path: _saves.temp.path }; }
        return { act: "new", fill: false };
    }
    if (_t != undefined) { return { act: "load", path: _t.path }; } // none: what counted before the figure file
    if (_saves.guest != undefined) { return { act: "load", path: _saves.guest }; }
    return { act: "new", fill: false };
}

// Her figure's day lies before the world's (one rest however many days). A day of 0 or none is unknown: no rest.
function mt_fht_behind(_cal, _wcal, _day) {
    if (!is_real(_cal) || !is_real(_wcal) || _cal <= 0) { return false; }
    return floor(_cal / _day) < floor(_wcal / _day);
}

// ---------------------------------------------------------------- her saves

function mt_fht_saves(_farm, _wid) {
    var _cache = {}, _rows = [];
    for (var _i = 0; _i < Setup.load_menu_data.count(); _i++) {
        var _data = Setup.load_menu_data.get(_i);
        var _tag = mt_save_tag(_data, _cache);
        var _d = (_tag == "save_tag_temp" || _tag == "save_tag_guest") ? mt_save_sidecar(_data, _cache) : undefined;
        array_push(_rows, { path: _data.path, tag: _tag, farm: is_struct(_d) ? _d[$ "farm"] : undefined, name: _data[$ "name"],
                            wid: is_struct(_d) ? string(_d[$ "wid"] ?? "") : "" });
    }
    return mt_fht_pick_saves(_rows, _farm, is_string(_wid) ? _wid : "");
}

// MpMenu mt_modsave_data: her save holds a host farm's world for a visit (temp, farm); a host's save says it has figure files (fh).
function mt_fht_side(_d) {
    var _t = global.mp_fht_temp;
    if (is_struct(_t)) { _d.temp = true; _d.farm = _t.farm; return; }
    if (mt_fh_enabled() && mt_role() != "join") { var _b = mt_fh_block(); _d.fh = { v: 1, mig: _b.mig, salt: mt_fh_salt() }; }
}

// MpMenu mt_modsave_load: a temporary save loaded outside the Co-op flow of the title gets a notice once (nothing in it counts).
function mt_fht_side_load(_data) {
    var _temp = is_struct(_data) && _data[$ "temp"] == true && is_string(_data[$ "farm"]);
    global.mp_fht_temp = _temp ? { farm: _data.farm } : undefined;
    global.mp_fht_fhblock = is_struct(_data) && is_struct(_data[$ "fh"]);
    mt_fh_block_load(is_struct(_data) ? _data[$ "fh"] : undefined); // the host's marks and salt (MpFarmhand.gml)
    var _f = __mt_runtime()[$ "tflow"];
    global.mp_fht_hint = _temp && !(is_struct(_f) && _f.role == "join");
}

// The title: nothing of the last game is hers any more.
function mt_fht_reset() {
    global.mp_fht_temp = undefined;
    global.mp_fht_fill = undefined;
    global.mp_fht_fhblock = false;
    global.mp_fht_hint = false;
    global.mp_fht_moved = false;
    global.mp_fh_block = undefined;
}

// ---------------------------------------------------------------- the title (joiner)

function mt_fht_copy_part() {
    var _snap = try_read_json_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, undefined, false);
    return is_struct(_snap) ? _snap[$ "farmhand"] : undefined;
}

// MpTitle mt_title_choose, joiner before her start: true while this file holds the flow (stage "fh"). Once decided, _f.fht.path is the save
// to load (undefined: New Game).
function mt_fht_hold(_f) {
    if (!mt_fh_enabled()) { return false; }
    var _h = _f[$ "fht"];
    if (is_struct(_h)) { return !_h.done; }
    var _p = mt_fht_copy_part();
    var _d = mt_fht_decide(_p, mt_fht_saves(is_struct(_p) ? _p[$ "farm"] : undefined, _f[$ "host_wid"]));
    if (_d.act == "old") { return false; }
    _h = { done: false, p: _p, d: _d, fc: 0, asked: false, tries: 0, path: undefined, shown: "" };
    _f.fht = _h;
    if (mt_fht_settled(_f, _d)) { return false; }
    _f.popup = popup_creator(ANCHOR.wrap_for_local(mt_str("title_coop")), ANCHOR.wrap_for_local(mt_fht_text(_d)));
    _f.popup.create_button(ANCHOR.wrap_for_local(mt_str("title_back")));
    _f.popup.spawn();
    _h.shown = mt_fht_text(_d);
    _f.stage = "fh";
    mt_fht_show(_f, _d);
    return true;
}

function mt_fht_text(_d, _f = undefined) {
    if (is_struct(_f) && _f[$ "eod"] == true) { return mt_title_eod_text(_f); }
    if (_d.act == "ask") { return mt_str("title_fh_ask"); }
    if (_d.act == "bad") { return mt_str("title_fh_bad"); }
    return mt_str("title_fh_wait");
}

// load or new: the start is decided. bad: no start, the reason stays until she goes back; she sends nothing (role off).
function mt_fht_settled(_f, _d) {
    var _h = _f.fht;
    if (_d.act == "load" || _d.act == "new") {
        _h.done = true;
        _h.path = (_d.act == "load") ? _d.path : undefined;
        var _hp  = is_struct(_h.p) ? _h.p : {}; // no figure part in the copy (a host without one, e.g. the native net part): the fallback start has none
        var _fig = _hp[$ "fig"];
        global.mp_fht_fill = (_d.act == "new" && _d[$ "fill"] == true && is_struct(_fig)) ? { id: _fig[$ "id"], look: _fig[$ "look"] } : undefined;
        if (_d[$ "mig"] == true) { global.mp_fht_moved = mt_fht_backup(_d.path); } // S50: her guest save stays as it is, a copy beside it
        mmapi_log_info(MT_MOD, "title: her figure on the host is " + string(_hp[$ "state"]) + ", start " + _d.act);
        mmapi_log_flush(MT_MOD);
        return true;
    }
    if (_d.act == "bad" && mt_role() != "off") { mt_set_role("off"); }
    return false;
}

function mt_fht_show(_f, _d) {
    var _t = mt_fht_text(_d, _f);
    if (_t == _f.fht.shown) { return; }
    _f.fht.shown = _t;
    _f.popup.body_text.set_text(_t);
    _f.popup.body.set_height(max(_f.popup.body.get_height(), _f.popup.body_text.measure().y + 12));
    _f.popup.refresh_backplate_height();
}

// Who she is, for the host's figure lookup before she starts: a title state (ti 1, no place), which his reader never counts as a partner
// (mt_lobby_split). Not while the lobby of the title writes its own.
function mt_fht_hello() {
    if (global[$ "mp_lobby_title"] != undefined) { return; }
    var _sig = "fht|hello";
    if (mp_out_due(_sig) < 0) { return; }
    global.mp_out_t += 1;
    mp_out_commit({ player_id: mp_client_id(), mver: global[$ "mp_lab_mv"] ?? MT_VERSION, sv: 2, t: global.mp_out_t, ti: 1 }, _sig);
}

// The relay's last status (MpMenu mt_status_refresh) says the host is there: what the waiting page counts as linked (mt_title_wait_state).
function mt_fht_linked(_d) {
    if (!is_struct(_d)) { return false; }
    var _st = _d[$ "state"], _peers = _d[$ "peers"];
    return _st == "connected" || (_st == "listening" && mt_is_number(_peers) && _peers > 0);
}

// Stage "fh" (MpTitle mt_title_tick): say who she is, ask for a new copy, read it, decide. A copy is asked for only once the last ask has
// been answered (the mark mp_apply_world comes back) or timed out: a queued ask would bring a copy after she has started.
function mt_fht_tick(_f) {
    var _h = _f.fht;
    if (_f.popup.close_requested) { mt_title_cancel(); return; }
    if (_h.d.act == "bad") { return; }
    _h.poll = (_h[$ "poll"] ?? 0) - 1;
    if (_h.poll <= 0) { // the host gone: back to the waiting page, never a start without him
        _h.poll = MT_TITLE_POLL_FRAMES;
        mt_status_refresh();
        mt_title_host_verdict(_f); // keeps host_state (zz) current in this stage
        if (!mt_fht_linked(__mt_runtime()[$ "status_data"])) {
            mmapi_log_info(MT_MOD, "title: the link to the host was lost while getting her character, back to waiting");
            _f.popup.close();
            _f.fht = undefined;
            _f.eod = false; _f.zz_was = false; _f.host_state = undefined;
            _f.stage = "route"; // mt_title_route sets the role again and opens the waiting page (code and address are known)
            return;
        }
    }
    mt_fht_hello();
    _h.fc += 1;
    var _mark = mp_dir() + "/mp_apply_world";
    // Host at his end of day (no world copy possible): no ask, no try; when he leaves it, ask at once (MpTitle.gml mt_title_eod_gate)
    var _zz = mt_host_at_eod(_f[$ "host_state"]);
    var _g = mt_title_eod_gate(_f[$ "zz_was"], _zz);
    _f.zz_was = _zz;
    _f.eod = _zz;
    if (_h.asked) { mt_fht_show(_f, _h.d); } // an ask in flight runs on, but the text follows zz at once (lab 16.12.2026: 30 s of the old text)
    if (!_h.asked) {
        if (_g == "hold") { mt_fht_show(_f, _h.d); return; }
        if (_g == "now") { mt_fht_show(_f, _h.d); _h.fc = max(MT_FHT_HELLO_FRAMES, MT_FHT_ASK_AGAIN); }
        if (_h.fc < ((_h.d.act == "ask") ? MT_FHT_ASK_AGAIN : MT_FHT_HELLO_FRAMES)) { return; }
        if (_h.d.act == "wait" && _h.tries >= MT_FHT_TRIES) { // the host never learned who she is: the start as before the figure file
            mmapi_log_warn(MT_MOD, "title: the host did not know her after " + string(_h.tries) + " copies, start as before");
            var _p = is_struct(_h.p) ? _h.p : {};
            mt_fht_finish(_f, mt_fht_decide({ seen: true, state: "none" }, mt_fht_saves(_p[$ "farm"], _f[$ "host_wid"])));
            return;
        }
        if (file_exists(_mark)) { file_delete(_mark); }
        save_json_file(mp_dir() + "/mp_resync", {});
        _h.asked = true;
        _h.fc = 0;
        if (_h.d.act == "wait") { _h.tries += 1; }
        return;
    }
    if (!file_exists(_mark)) {
        if (_h.fc > MT_FHT_COPY_FRAMES) { _h.asked = false; _h.fc = MT_FHT_ASK_AGAIN; }
        return;
    }
    _h.asked = false;
    _h.fc = 0;
    _h.p = mt_fht_copy_part();
    var _d = mt_fht_decide(_h.p, mt_fht_saves(is_struct(_h.p) ? _h.p[$ "farm"] : undefined, _f[$ "host_wid"]));
    if (_d.act == "old") { _d = mt_fht_decide({ seen: true, state: "none" }, mt_fht_saves(undefined, _f[$ "host_wid"])); }
    mt_fht_finish(_f, _d);
}

function mt_fht_finish(_f, _d) {
    _f.fht.d = _d;
    if (mt_fht_settled(_f, _d)) {
        _f.popup.close();
        _f.stage = "choose"; // mt_title_choose starts her (mt_fht_hold says done)
        return;
    }
    mt_fht_show(_f, _d);
}

// S50: before her figure moves into the host's save, her guest save is copied beside it once (<save>.mt-move.bak); the copy is never
// replaced, so it keeps the save as it was before the first move. Her game goes on writing the save itself as her visit (temp).
function mt_fht_backup(_path) {
    try {
        var _bak = _path + ".mt-move.bak";
        if (file_exists(_bak)) { return true; }
        var _buf = buffer_load(_path);
        // buffer_load returns a handle (user_data) in this runtime: no comparison with a number; a failed load throws at buffer_get_size, into the catch
        var _n = buffer_get_size(_buf);
        buffer_save(_buf, _bak + ".tmp"); // tmp first: a half copy must never count as the backup
        buffer_delete(_buf);
        var _chk = buffer_load(_bak + ".tmp");
        var _ok = (buffer_get_size(_chk) == _n);
        buffer_delete(_chk);
        if (!_ok) { file_delete(_bak + ".tmp"); return false; }
        file_rename(_bak + ".tmp", _bak);
        mmapi_log_info(MT_MOD, "title: her guest save was copied before her character moves to the host's save");
        return file_exists(_bak);
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title: her guest save could not be copied: " + string(_e));
        return false;
    }
}

// ---------------------------------------------------------------- creation filled from her figure (New Game, state known)

// MpSaves mt_farm_lock, joiner in creation: name, birthday, pronouns and look come from her figure on the host and cannot be changed
// (the host's figure wins on joining anyway). set_up_fields runs again inside setup_left_page and comes back here for the locks.
function mt_fht_fill(_menu) {
    var _fig = global.mp_fht_fill;
    if (!is_struct(_fig) || !_menu.creation_behavior) { return; }
    try {
        if (_menu[$ "mp_fht"] == undefined) {
            _menu.mp_fht = false;
            var _chk = mt_fh_check_now({ id: _fig.id, look: _fig.look });
            if (!_chk.ok || !is_struct(_chk.sec[$ "id"]) || !is_struct(_chk.sec[$ "look"])) {
                mmapi_log_warn(MT_MOD, "creation: her figure did not pass the check, creation left free");
                mmapi_log_flush(MT_MOD);
                return;
            }
            mt_fh_apply_section("id", mt_fh_clone(_chk.sec.id));
            mt_fh_apply_section("look", mt_fh_clone(_chk.sec.look));
            local_set_pronouns(ARI.pronouns);
            _menu.mp_fht = true;
            if (_menu.preset_override != undefined) { _menu.preset_override = ARI.presets.get(ARI.preset_index_selected); }
            _menu.setup_left_page(ARI.preset_index_selected); // rebuilds the figure, the slots and the fields (then the locks below)
            return;
        }
        if (_menu.mp_fht != true) { return; }
        var _fields = [_menu.name_field, _menu.pronoun_field, _menu.birthday_field];
        for (var _i = 0; _i < array_length(_fields); _i++) {
            _fields[_i].listen_for_taps(false);
            _fields[_i].text_node.set_lut(COMMON_LUT, CommonLutIndex.Green);
        }
        _menu.preset_button.set_soft_locked();
        for (var _j = 0; _j < array_length(_menu.slots); _j++) {
            if (_menu.slots[_j] != undefined) { _menu.slots[_j].set_soft_locked(); }
        }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "creation: could not fill from her figure: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// ---------------------------------------------------------------- in the game

// mt_fh_tick: the notice for a temporary save loaded alone, the host's question.
function mt_fht_game_tick() {
    if (global[$ "mp_fht_hint"] == true && instance_exists(obj_ari)) {
        global.mp_fht_hint = false;
        mt_fh_notice("fh_temp_alone");
    }
    if (global[$ "mp_fht_moved"] == true && instance_exists(obj_ari)) {
        global.mp_fht_moved = false;
        mt_fh_notice("fh_moved");
    }
    mt_fht_ask_tick();
}

// A notice once per epoch and kind (host and joiner).
function mt_fht_once(_k) {
    var _said = global[$ "mp_fht_said"];
    if (!is_struct(_said)) { _said = {}; global.mp_fht_said = _said; }
    if (_said[$ _k] == true) { return; }
    _said[$ _k] = true;
    mt_fh_notice(_k);
}

// Host, mt_fh_snapshot_part: her key carries no figure. With a figure in the store that nobody plays (two players: every one), he is asked
// once which it is; until he answers, the copy says ask. Answered "new character" (or no figure at all): a first join.
function mt_fht_host_unknown(_key) {
    var _new = global[$ "mp_fht_said_new"];
    if (array_length(mt_fh_store()) == 0 || (is_struct(_new) && _new[$ _key] == true)) { return undefined; }
    if (global[$ "mp_fht_ask"] == undefined) { global.mp_fht_ask = { key: _key, open: false, popup: undefined }; }
    return "ask";
}

// The host chose "a new character" for this key (mt_fht_ask_answer).
function mt_fht_said_new(_key) {
    var _new = global[$ "mp_fht_said_new"];
    return is_struct(_new) && _new[$ _key] == true;
}

// Host, mt_fh_snapshot_part: her figure in this save is damaged (S49 (l)). He is asked once whether she starts with a new character;
// her damaged figure is then replaced part by part by the one she brings (the previous generation of the file keeps the old one).
function mt_fht_host_bad(_key) {
    if (global[$ "mp_fht_ask"] == undefined) { global.mp_fht_ask = { key: _key, open: false, popup: undefined, bad: true }; }
}

function mt_fht_ask_tick() {
    var _a = global[$ "mp_fht_ask"];
    if (_a == undefined) { return; }
    if (_a.open) {
        if (_a.popup.close_requested) { global.mp_fht_ask = undefined; } // closed without a choice: asked again with the next copy
        return;
    }
    if (mt_role() != "host" || !instance_exists(obj_ari) || ANCHOR.popup_is_open()) { return; }
    // Not over a scene, a talk or a menu (Pause.gml, anchor_utils.gml hud_should_show): it waits until he is free.
    if (!hud_should_show() || has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE) || has_flag(PAUSE_STATUS, PauseStatus.MENU)) { return; }
    _a.open = true;
    if (_a[$ "bad"] == true) { // her figure is damaged: a new character, or not now (asked again with her next join)
        var _mb = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("fh_bad_ask_title")), undefined);
        _mb.option(ANCHOR.wrap_for_local(mt_str("fh_ask_new")), mt_fht_ask_answer, [-1]);
        _mb.option(ANCHOR.wrap_for_local(mt_str("fh_ask_later")), mt_fht_ask_answer, [-2]);
        _a.popup = _mb.popup;
        return;
    }
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("fh_ask_title")), undefined);
    var _st = mt_fh_store();
    for (var _i = 0; _i < array_length(_st); _i++) {
        var _n = is_string(_st[_i][$ "name"]) && _st[_i].name != "" ? _st[_i].name : "?";
        _mc.option(ANCHOR.wrap_for_local(_n), mt_fht_ask_answer, [_i]);
    }
    _mc.option(ANCHOR.wrap_for_local(mt_str("fh_ask_new")), mt_fht_ask_answer, [-1]);
    _a.popup = _mc.popup;
}

// The host's answer: her key joins that figure's keys (it travels to her with the next copy), or she starts a new one.
function mt_fht_ask_answer(_i) {
    var _a = global[$ "mp_fht_ask"];
    global.mp_fht_ask = undefined;
    if (_a == undefined) { return; }
    if (_i == -2) { return; } // not now
    var _st = mt_fh_store();
    if (_i >= 0 && _i < array_length(_st) && is_array(_st[_i][$ "keys"]) && array_length(_st[_i].keys) < 8) {
        if (!array_contains(_st[_i].keys, _a.key)) { array_push(_st[_i].keys, _a.key); }
        show_debug_message("[MT] figure: the host gave a stored figure to a new key");
        return;
    }
    if (_a[$ "bad"] == true) {
        mt_fh_keep_bad(); // the damaged figure is kept once beside the file before hers replaces it
        var _en = mt_fhn_entry(_a.key);
        if (_en != undefined) { _en.rk = _en[$ "rk"] ?? (_en[$ "on"] ?? 0); } // the old figure may have had its rank potions and nobody can tell: none twice (mt_owed_ranks)
    }
    if (!is_struct(global[$ "mp_fht_said_new"])) { global.mp_fht_said_new = {}; }
    global.mp_fht_said_new[$ _a.key] = true;
}

// Joiner, after her figure from the host was set (mt_fh_snapshot_apply, state known): the rest rule when its day lies before the world's
// (section 7; the villagers' part comes with S27), and her bed when it still stands. Returns whether the rest ran.
function mt_fht_after_apply(_p) {
    var _rest = false;
    try {
        _rest = mt_fht_behind(_p[$ "cal"], CALENDAR.time, days(1));
        if (_rest) { mt_fht_rest(); }
        // same-day rejoin while her filed figure lay dead: wake her like the game after a faint (AriUtils.gml:128), never at 0
        else if (ARI.get_health() <= 0) { ARI.set_health(ARI.get_max_health() * 0.75, false, true); }
        mt_fht_bed(_p.fig[$ "home"]);
    } catch (_e) {
        show_debug_message("[MT] figure: rest or bed failed: " + string(_e));
    }
    show_debug_message("[MT] figure: rest " + string(_rest) + ", bed " + string(ARI.last_bed_used != undefined));
    return _rest;
}

// The day flags a night clears for her figure (NewDay.gml:59, 192-220). A whole night cannot run for her alone: it changes the world.
function mt_fht_rest() {
    ARI.on_new_day();
    ARI.inbox.on_new_day();
    ATE_SOUP = false;
    USED_WISHING_WELL = false;
    for (var _i = 0; _i < LocationId.LEN; _i++) { WORLD_FOUNTAINS[_i] = false; }
    ARI.has_left_house_today = false;
    ARI.set_stamina(ARI.get_max_stamina(), true, true);
    ARI.set_health(ARI.get_max_health(), false, true);
}

// Her bed from her figure when the house still has a bed there; then she stands at the bed she wakes in, if that is this room of the house.
function mt_fht_bed(_home) {
    var _b = is_struct(_home) ? _home[$ "last_bed_used"] : undefined;
    if (is_struct(_b) && is_string(_b[$ "location_id"]) && is_real(_b[$ "ni"])) {
        var _loc = try_string_to_location_id(_b.location_id);
        var _g = (_loc != undefined) ? GRIDS[_loc] : undefined;
        if (_g != undefined && _b.ni >= 0 && _b.ni < array_length(_g.node_parent)) {
            var _n = _g.node_parent[_b.ni];
            if (_n != undefined && _n.prototype[$ "bed_kind"] != undefined) { ARI.last_bed_used = { location_id: _loc, ni: _b.ni }; }
        }
    }
    if (!instance_exists(obj_ari) || !is_home_location(CURRENT_LOCATION_ID)) { return; }
    var _w = player_wake_position();
    if (_w.location_id == CURRENT_LOCATION_ID) { obj_ari.x = _w.pos.x; obj_ari.y = _w.pos.y; }
}
