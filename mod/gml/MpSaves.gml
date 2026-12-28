// Co-op in the game's own save screens: Load Game marks co-op saves, the Co-op flow puts the host's cursor on his newest co-op
// save, and the joiner's farm name field is locked (the host decides it). docs/PLAN-TITLE-COOP.md, section "Umsetzung" (implementation).

// The sidecar of the save's farm (read once per pass), or undefined when there is none usable.
function mt_save_sidecar(_data, _cache) {
    var _prefix = mmapi_modsave_prefix(_data.path);
    if (_prefix == "") { return undefined; }
    var _d = _cache[$ _prefix];
    if (_d == undefined) {
        _d = mt_sidecar_read(_prefix);
        _cache[$ _prefix] = is_struct(_d) ? _d : false; // false: looked, none usable
    }
    return is_struct(_d) ? _d : undefined;
}

// A host's emergency save counts as one of his Co-op host saves (Co-op Continue, cursor): the crash happened in his session.
function mt_save_is_host(_data, _tag, _cache) {
    if (_tag == "save_tag_host") { return true; }
    if (_tag != "save_tag_emergency") { return false; }
    var _d = mt_save_sidecar(_data, _cache);
    return is_struct(_d) && !mt_save_adopted(_d) && mt_save_hosted(_d);
}

// The sidecar of a farm the host shares: last played as host, or alone since (role "off", mt_set_role) with a partner's figure filed on it
// (fh.mig, mt_fh_migrated). Playing it alone once took it off the Co-op Continue (lab b16-heart 27.12.2026, hz8).
function mt_save_hosted(_d) {
    var _m = is_struct(_d[$ "fh"]) ? _d.fh[$ "mig"] : undefined;
    return _d[$ "role"] == "host" || (is_struct(_m) && struct_names_count(_m) > 0);
}

// Text key of the tag a Load Game row gets, or undefined for a solo save. _cache: sidecar per farm for this pass.
// The sidecar is the file MMAPI keeps per save (MpMenu mt_modsave_data); a save without one is solo.
function mt_save_tag(_data, _cache) {
    var _id = _data.load_bundle[$ "save_ident"];
    if (_id == string(MT_BACKUP_IDENT_HOST) || _id == string(MT_BACKUP_IDENT_JOIN)) { return "save_tag_backup"; }
    if (_id == string(MT_EMERGENCY_IDENT)) { return "save_tag_emergency"; } // MpCrashSave.gml
    var _d = mt_save_sidecar(_data, _cache);
    if (_d == undefined) { return undefined; }
    if (_d[$ "temp"] == true) { return "save_tag_temp"; } // her temporary save of a host farm (MpFarmhandTitle.gml)
    if (mt_save_adopted(_d)) { return "save_tag_guest"; }
    return mt_save_hosted(_d) ? "save_tag_host" : undefined;
}

// The saves (load_menu_data entries, newest first) that carry the given tag.
function mt_saves_tagged(_tag) {
    var _cache = {};
    var _out   = [];
    for (var _i = 0; _i < Setup.load_menu_data.count(); _i++) {
        var _data = Setup.load_menu_data.get(_i);
        var _t = mt_save_tag(_data, _cache);
        if (_t == _tag || (_tag == "save_tag_host" && mt_save_is_host(_data, _t, _cache))) { array_push(_out, _data); }
    }
    return _out;
}

// Path of the joiner's Co-op guest save of the host's farm _wid (sidecar "wid", MpMenu mt_modsave_data), or of one saved before
// 5.5.9 with his farm name _name and no other host name than _host (MpTitle.gml mt_guest_pick); undefined if none.
function mt_saves_newest_guest(_wid, _name, _host) {
    var _rows = [], _tags = [], _wids = [], _names = [], _hosts = [], _cache = {};
    for (var _i = 0; _i < Setup.load_menu_data.count(); _i++) {
        var _data = Setup.load_menu_data.get(_i);
        array_push(_rows, _data);
        array_push(_tags, mt_save_tag(_data, _cache));
        var _d = _cache[$ mmapi_modsave_prefix(_data.path)];
        array_push(_wids, is_struct(_d) ? string(_d[$ "wid"] ?? "") : "");
        array_push(_names, mp_world_farm_name(_data[$ "farm_name"]) ?? "");
        array_push(_hosts, is_struct(_d) ? string(_d[$ "host"] ?? "") : "");
    }
    var _pick = mt_guest_pick(_rows, _tags, _wids, _names, _hosts, _wid, _name, _host);
    return (_pick == undefined) ? undefined : _pick.path;
}

// The Co-op flow's Load Game list for the host's Continue: the Load menu builds its rows from Setup.load_menu_data
// (LoadMenu.gml:40), so for as long as it shows, that list holds only _only. _off puts the full list back. Everything outside
// the flow sees the game's own list.
function mt_saves_filter_on(_only) {
    var _rt = __mt_runtime();
    if (_rt[$ "saves_all"] == undefined) { _rt.saves_all = Setup.load_menu_data; }
    var _list = List();
    for (var _i = 0; _i < array_length(_only); _i++) { _list.push(_only[_i]); }
    Setup.load_menu_data = _list;
}

// A save deleted in the filtered list is gone from disk but still in the full one: those rows are dropped here.
// Outside the joiner's Co-op flow the list then drops her Co-op guest saves again (MpTitle.gml mt_saves_visible).
function mt_saves_filter_off() {
    var _rt  = __mt_runtime();
    var _all = _rt[$ "saves_all"];
    if (_all != undefined) {
        _rt.saves_all = undefined;
        var _list = List();
        for (var _i = 0; _i < _all.count(); _i++) {
            if (file_exists(_all.get(_i).path)) { _list.push(_all.get(_i)); }
        }
        Setup.load_menu_data = _list;
    }
    var _f = _rt[$ "tflow"];
    if (is_struct(_f) && _f.role == "join") { return; }
    var _rows = [], _tags = [], _cache = {};
    for (var _j = 0; _j < Setup.load_menu_data.count(); _j++) {
        array_push(_rows, Setup.load_menu_data.get(_j));
        array_push(_tags, mt_save_tag(_rows[_j], _cache));
    }
    var _keep = mt_saves_visible(_rows, _tags, false);
    if (array_length(_keep) < array_length(_rows)) { mt_saves_filter_on(_keep); }
}

// Rows are scroller.root.children[i] in the order of Setup.load_menu_data (LoadMenu.gml:40-60). The tag hangs on the name
// text (LoadMenu.gml:94-98: child of the sprite box, itself the row's first child).
// _select: put the cursor on the newest Co-op host row (host in the Co-op flow, first pass only: refresh resets the pilot).
function mt_saves_decorate(_menu, _select) {
    try {
        var _rows  = _menu.scroller.root.children;
        var _cache = {};
        var _flow  = __mt_runtime()[$ "tflow"];
        var _want  = _select && is_struct(_flow) && _flow.role == "host" && _flow.stage == "load";
        for (var _i = 0; _i < min(Setup.load_menu_data.count(), array_length(_rows)); _i++) {
            var _data = Setup.load_menu_data.get(_i);
            var _tag  = mt_save_tag(_data, _cache);
            if (_tag == undefined || array_length(_rows[_i].children) == 0) { continue; }
            var _box = _rows[_i].children[0].children;
            for (var _j = 0; _j < array_length(_box); _j++) {
                if (_box[_j][$ "text"] != _data.name) { continue; } // only TextNode has .text (instanceof is not in this runner)
                ANCHOR.text(_box[_j])
                    .set_align(Align.RightOut, Align.Middle)
                    .set_x(6)
                    .set_text(mt_str(_tag))
                    .set_lut(COMMON_LUT, CommonLutIndex.Header);
                break;
            }
            if (_want && mt_save_is_host(_data, _tag, _cache)) { _want = false; _menu.pilot.try_force_select(_rows[_i]); }
        }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "load menu: could not tag the saves: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// The Load menu rebuilds all rows on delete (LoadMenu.gml:65), so refresh is wrapped like the title's enter_game.
function mt_saves_attach(_menu) {
    if (_menu == undefined || _menu[$ "scroller"] == undefined) { return; }
    if (_menu[$ "mp_refresh"] == undefined) {
        _menu.mp_refresh = _menu.refresh;
        _menu.refresh = method(_menu, function() {
            self.mp_refresh();
            mt_saves_decorate(self, false);
        });
    }
    mt_saves_decorate(_menu, true); // the constructor already built the rows
    // The title's think callback stops while this list covers it: the host's lobby state would go stale and the joiner would read "closed the lobby".
    if (_menu[$ "canvas"] != undefined && _menu[$ "mp_lobby_watch"] == undefined) { _menu.mp_lobby_watch = ANCHOR.positional(_menu.canvas).set_think_callback(mt_saves_lobby_tick, []); }
}

function mt_saves_lobby_tick() {
    if (is_struct(global[$ "mp_lobby_title"])) { mt_lobby_tick(); }
}

// The host decides the farm name: the joiner's field shows his name and a tap does nothing. In creation the name comes from
// the world copy that arrived before she started (header.farm_name); the copy then sets it for good (MpWorld). Later the
// field shows what she already has.
function mt_farm_lock(_menu) {
    try {
        if (mt_role() != "join" || _menu[$ "farm_field"] == undefined) { return; }
        if (_menu.creation_behavior) {
            if (_menu[$ "mp_farm"] == undefined) { // the copy is about 2 MB: read it once
                var _snap = try_read_json_file(mp_dir() + MP_WORLD_SNAPSHOT_FILE, undefined, false);
                var _h    = is_struct(_snap) ? _snap[$ "header"] : undefined;
                _menu.mp_farm = (is_struct(_h) ? mp_world_farm_name(_h[$ "farm_name"]) : undefined) ?? "";
            }
            if (_menu.mp_farm == "") { return; } // the host's name is unknown (older build, unreadable copy): leave the field editable
            _menu.ari.farm_name = _menu.mp_farm;
            _menu.farm_field.text_node.set_text(_menu.mp_farm);
            mt_fht_fill(_menu); // her figure on the host fills and locks the rest (MpFarmhandTitle.gml)
        }
        _menu.farm_field.listen_for_taps(false); // read-only: no pencil, no hover, taps and confirm ignored
        _menu.farm_field.text_node.set_lut(COMMON_LUT, CommonLutIndex.Green);
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "customization: could not lock the farm name: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
}

// The outfit preset change rebuilds the fields (CustomizationMenu.gml:753,778), so set_up_fields is wrapped.
function mt_farm_lock_attach(_menu) {
    if (_menu == undefined || _menu[$ "set_up_fields"] == undefined) { return; }
    if (_menu[$ "mp_set_up_fields"] == undefined) {
        _menu.mp_set_up_fields = _menu.set_up_fields;
        _menu.set_up_fields = method(_menu, function() {
            self.mp_set_up_fields();
            mt_farm_lock(self);
        });
    }
    mt_farm_lock(_menu);
}
