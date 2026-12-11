// The partner on the game's map (journal map page, key M). The game has no pixel map: each icon sits in the "hub" that
// MapMenu.find_hub_for picks for a LocationPosition (a position near an outdoor hub, or an interior listed in a hub's locations).
// So the partner gets the game's own answer for her location id and position, and her icon joins that hub's icons the way
// the player's own icon does (MapMenu.gml:189-237): the same sprite, tinted with the partner-here green of the HUD indicator,
// her name on a toast plate while the mouse is on the icon (always on a gamepad, which has no mouse).
// The tab of the page that holds her (LOCATIONS[].map_location, the mine counts as the Narrows) gets its icon tinted a deeper
// green, so the player sees from any page where to look; the tabs die with the menu, so the tint needs no cleanup on close.
// select_location frees every hub node on each tab change, so the marker is rebuilt whenever it is found freed.
// The game's own icons (villagers, the player, the pet, the children) get a name plate on mouse-over too, found by their sprite (the
// game's icons carry no name); a villager not met yet shares one question-mark sprite and stays unnamed. The game has no pad cursor, so
// there is no pad hover (her marker shows its plate always on a pad). In a co-op session only, like her marker.
// Nothing is created in Solo (role off) and nothing runs outside the map menu.

#macro MP_MAP_SLOT 11 // px: one icon slot of a hub (MapMenu.gml:201)

// ui.menu_opened for Menu.Map: one watcher node on the map's grid; it lives and dies with the menu.
function mp_map_on_opened(_menu) {
    try { mp_wayb_map_links(_menu); } catch (_e) { show_debug_message("[MT] map links not set: " + string(_e)); } // pages of the extension, also in Solo
    if mt_role() == "off" || !is_struct(_menu) || _menu[$ "grid"] == undefined || _menu[$ "find_hub_for"] == undefined { return; }
    try {
        ANCHOR.positional(_menu.grid).set_think_callback(mp_map_think, [_menu, { marker: undefined, plate: undefined, hub_node: undefined, tab_icon: undefined, tab_page: -1, shown: false, failed: false, names: mp_map_names(), hover: undefined, hover_failed: false, pos: new LocationPosition(-1, Vec2(0, 0)) }]);
    } catch (_e) {
        show_debug_message("[MT] map marker not installed: " + string(_e));
    }
}

// The partner's state while she is connected, else undefined (remote.json keeps no state of a gone player; the presence state is debounced).
function mp_map_partner() {
    if mt_role() == "off" { return undefined; }
    var _p = global[$ "mp_partner"];
    // is_real: the fields come from the other player's build over the relay; JSON null is not undefined here, and a string in point_distance throws.
    if !is_struct(_p) || !is_real(_p[$ "x"]) || !is_real(_p[$ "y"]) || mp_presence_state().cur != 1 { return undefined; }
    return _p;
}

// Her location id as the game's tables can index it, else -1 (find_hub_for then matches no hub).
function mp_map_loc(_p) {
    var _l = _p[$ "location_id"];
    return (is_real(_l) && _l >= 0 && _l < LocationId.LEN) ? _l : -1;
}

// The hub of the shown page that holds her, or undefined (she is on another page, in the mine, or not here).
// _lp is the watcher's own LocationPosition, refilled each frame, so nothing is allocated while the map is open.
function mp_map_hub(_menu, _lp, _p) {
    if _p == undefined { return undefined; }
    var _q = global[$ "mp_map_q"]; // one queue for the whole run (find_hub_for empties it after every call); no static, the mod's GML has none elsewhere
    if _q == undefined { _q = ds_priority_create(); global.mp_map_q = _q; }
    ds_priority_clear(_q); // a call that threw halfway must not leave hubs of another page behind
    _lp.location_id = mp_map_loc(_p);
    _lp.pos.x = _p.x;
    _lp.pos.y = _p.y;
    var _loc = _menu.selected_location_id;
    var _hub = _menu.find_hub_for(MAP_HUBS[_loc], _lp, _q, _loc);
    return (_hub == 0) ? undefined : _hub;
}

// The game's arrangement of a hub's icons (MapMenu.gml:199-236) for the icons now in it, plus _extra (the marker) last.
function mp_map_layout(_hub_node, _extra) {
    var _icons = [];
    for (var _i = 0; _i < array_length(_hub_node.children); _i++) {
        var _c = _hub_node.children[_i];
        if !_c.marked_for_death && _c != _extra { array_push(_icons, _c); }
    }
    if _extra != undefined { array_push(_icons, _extra); }
    var _count = array_length(_icons);
    var _box = ceil(sqrt(_count));
    var _xx = -((MP_MAP_SLOT / 2) * _box);
    var _yy = -((MP_MAP_SLOT / 2) * ceil(_count / max(_box, 1)));
    var _iter = 0;
    for (var _j = 0; _j < _box && _iter < _count; _j++) {
        for (var _k = 0; _k < _box && _iter < _count; _k++) {
            _icons[_iter].set_xy(_xx, _yy);
            _xx += MP_MAP_SLOT;
            _iter += 1;
        }
        _xx = -((MP_MAP_SLOT / 2) * min(_box, _count - _iter));
        _yy += MP_MAP_SLOT;
    }
}

// The name plate as the world name tag builds it (MpPresence.gml mp_nametag_tick): toast box over an icon, own font, sized from the font.
function mp_map_plate(_icon, _text) {
    var _plate = ANCHOR.nine_slice(_icon)
        .set_sprite(spr_ui_hud_quest_toast_box)
        .set_align(Align.Center, Align.TopOut);
    ANCHOR.text(_plate)
        .set_lut(COMMON_LUT)
        .set_align(Align.Center, Align.Middle)
        .set_text(_text);
    draw_set_font(ANCHOR.get_text_font());
    _plate.set_size(string_width(_text) + 10, string_height(_text) + 6);
    _plate.disable();
    return _plate;
}

function mp_map_marker_build(_st, _hub_node) {
    var _name = string_copy(mt_partner_name(), 1, MP_NAMETAG_MAX_CHARS);
    var _m = ANCHOR.sprite(_hub_node)
        .set_sprite(spr_ui_generic_icon_npc_small_player)
        .set_speed(1)
        .set_color(mp_indicator_color("up"));
    var _plate = mp_map_plate(_m, _name);
    _st.marker = _m;
    _st.plate = _plate;
    _st.hub_node = _hub_node;
    _st.shown = false;
    mp_map_layout(_hub_node, _m);
}

// Frees the marker (if the game has not freed it with its hub) and closes the gap it left in the hub's grid.
function mp_map_marker_free(_st) {
    if _st.marker != undefined && !_st.marker.marked_for_death {
        ANCHOR.free_node(_st.marker);
        mp_map_layout(_st.hub_node, undefined);
    }
    _st.marker = undefined;
    _st.hub_node = undefined;
}

// Tints the icon of the tab whose page holds her, untints the one tinted before; set_color only when the tab changes.
// The tinted icon stays at full opacity (re-set each frame: select_location dims a tab it leaves), because at the game's
// half opacity of an unselected tab no tint shows on an icon that is green itself (the Narrows; lab, 06.12.2026).
function mp_map_tab_tint(_menu, _st, _p) {
    var _loc = (_p == undefined) ? -1 : mp_map_loc(_p);
    var _page = (_loc < 0) ? -1 : LOCATIONS[_loc].map_location;
    var _tab = (_page < 0) ? undefined : _menu.tab_nodes.get(_page); // no tab for the Dungeon page itself or a disabled Glade
    var _icon = (_tab == undefined || _tab.marked_for_death) ? undefined : _tab.board_get("icon");
    if _icon == _st.tab_icon {
        if _icon != undefined { _icon.set_alpha(1); }
        return;
    }
    if _st.tab_icon != undefined && !_st.tab_icon.marked_for_death {
        _st.tab_icon.set_color(c_white);
        _st.tab_icon.set_alpha((_menu.selected_location_id == _st.tab_page) ? 1 : 0.5); // as select_location leaves it
    }
    if _icon != undefined { _icon.set_color(make_color_rgb(36, 170, 80)); } // deeper than the HUD green, so the tint reads on a green icon too
    _st.tab_icon = _icon;
    _st.tab_page = _page;
}

// Every frame while the map is open: keep the marker in the hub that holds her, show the name on hover.
// An error stops the marker for this map visit (it must never stop the map itself) and takes the marker down with it,
// so the map does not keep showing her at a stale hub.
function mp_map_think(_menu, _st) {
    mp_map_hover_think(_menu, _st);
    if _st.failed { return; }
    try {
        var _p = mp_map_partner();
        var _hub = mp_map_hub(_menu, _st.pos, _p);
        var _node = (_hub == undefined) ? undefined : _hub.node;
        var _alive = _st.marker != undefined && !_st.marker.marked_for_death;
        if !_alive || _node != _st.hub_node {
            mp_map_marker_free(_st);
            if _node != undefined { mp_map_marker_build(_st, _node); }
        }
        mp_map_tab_tint(_menu, _st, _p);
        if _st.marker != undefined {
            var _show = ON_GAMEPAD || ANCHOR.point_in_node(_st.marker, MOUSE_GUI_X, MOUSE_GUI_Y);
            if _show != _st.shown {
                _st.plate.set_enabled(_show);
                _st.shown = _show;
            }
        }
    } catch (_e) {
        _st.failed = true;
        show_debug_message("[MT] map marker failed: " + string(_e));
        try { mp_map_marker_free(_st); mp_map_tab_tint(_menu, _st, undefined); } catch (_e2) { show_debug_message("[MT] map marker not freed: " + string(_e2)); }
    }
}

// ---- Names of the game's icons ----------------------------------------------------------------------------------------

// The text of every icon the game puts on the map, by its sprite (string key), read once when the map opens. Villagers: only those
// unlocked and met, as the game draws them (MapMenu.gml:98-107, 205-216).
function mp_map_names() {
    var _out = {};
    try {
        for (var _i = 0; _i < NpcId.LEN; _i++) {
            try { if npc_is_unlocked(_i) && NPCS[_i].has_met() { _out[$ string(get_small_npc_icon(_i))] = local_get(NPC_PROTOTYPES[_i].name); } } catch (_e) { show_debug_message("[MT] map name skipped: " + string(_e)); }
        }
        _out[$ string(spr_ui_generic_icon_npc_small_player)] = string(ARI.name);
        if PET.unlocked() { _out[$ string(PET_PROTOTYPE.variants.get(PET.variant).map_icon)] = string(PET.name); }
        for (var _c = 0; _c < array_length(ARI.children); _c++) {
            var _kid = ARI.children[_c];
            if _kid != undefined { _out[$ string(_kid.get_small_icon())] = string(_kid.name); }
        }
    } catch (_e2) {
        show_debug_message("[MT] map names incomplete: " + string(_e2));
    }
    return _out;
}

function mp_map_hover_free(_st) {
    var _h = _st.hover;
    _st.hover = undefined;
    if _h != undefined && !_h.plate.marked_for_death { ANCHOR.free_node(_h.plate); }
}

// The game's icon of the shown page under the mouse that has a name, or undefined. Her marker and our pins (tagged mt_map) have their own plates.
function mp_map_icon_under_mouse(_menu, _st) {
    var _hubs = MAP_HUBS[_menu.selected_location_id];
    for (var _h = 0; _h < array_length(_hubs); _h++) {
        var _node = _hubs[_h].node;
        if _node == undefined { continue; }
        for (var _k = 0; _k < array_length(_node.children); _k++) {
            var _c = _node.children[_k];
            if _c.marked_for_death || _c == _st.marker { continue; }
            if _st.names[$ string(_c.get_sprite())] != undefined && ANCHOR.point_in_node(_c, MOUSE_GUI_X, MOUSE_GUI_Y) { return _c; }
        }
    }
    return undefined;
}

// Every frame: one plate on the named icon under the mouse; built when the mouse arrives, freed when it leaves (or the page changed).
// Its own error stop, like the pins.
function mp_map_hover_think(_menu, _st) {
    if _st.hover_failed { return; }
    try {
        if ON_GAMEPAD { mp_map_hover_free(_st); return; }
        var _h = _st.hover;
        if _h != undefined && !_h.icon.marked_for_death && !_h.icon.freed && !_h.plate.marked_for_death && ANCHOR.point_in_node(_h.icon, MOUSE_GUI_X, MOUSE_GUI_Y) { return; }
        mp_map_hover_free(_st);
        var _icon = mp_map_icon_under_mouse(_menu, _st);
        if _icon == undefined { return; }
        _st.hover = { icon: _icon, plate: mp_map_plate(_icon, string_copy(_st.names[$ string(_icon.get_sprite())], 1, MP_NAMETAG_MAX_CHARS)) };
        _st.hover.plate.set_enabled(true);
    } catch (_e) {
        _st.hover_failed = true;
        show_debug_message("[MT] map hover failed: " + string(_e));
        try { mp_map_hover_free(_st); } catch (_e2) { show_debug_message("[MT] map hover not freed: " + string(_e2)); }
    }
}
