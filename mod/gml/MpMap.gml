// The partner on the game's map (journal map page, key M). The game has no pixel map: each icon sits in the "hub" that
// MapMenu.find_hub_for picks for a LocationPosition (a position near an outdoor hub, or an interior listed in a hub's locations).
// So the partner gets the game's own answer for her location id and position, and her icon joins that hub's icons the way
// the player's own icon does (MapMenu.gml:189-237): the same sprite, tinted with the partner-here green of the HUD indicator,
// her name on a toast plate while the mouse is on the icon (always on a gamepad, which has no mouse).
// The tab of the page that holds her (LOCATIONS[].map_location, the mine counts as the Narrows) gets its icon tinted a deeper
// green, so the player sees from any page where to look; the tabs die with the menu, so the tint needs no cleanup on close.
// select_location frees every hub node on each tab change, so the marker is rebuilt whenever it is found freed.
// Beside her, fixed pins mark the blacksmith and the museum, and one quest pin per hub marks where an active quest wants the
// player (the scene's room, or where the villager of the stage is now; a counter when several share a hub). The pins are built
// per map page (select_location frees the hubs on every page change) from goals read once when the map opens, so nothing
// is allocated per frame. The tab of another page that holds a quest goal is tinted gold. Quests without a place (gather,
// deliver, "manual" stages) get no pin, and a scene in an open outdoor area only tints its tab; nothing is guessed. These pins work in Solo too; only her marker needs a partner.
// The game's own icons (villagers, the player, the pet, the children) get a name plate on mouse-over too, found by their sprite (the
// game's icons carry no name); a villager not met yet shares one question-mark sprite and stays unnamed. The game has no pad cursor, so
// there is no pad hover (her marker shows its plate always on a pad). In a co-op session only, like her marker.
// Nothing runs outside the map menu.
// The game's own icons (villagers, the player, the pet, the children) get a name plate on mouse-over too, found by their sprite (the
// game's icons carry no name); a villager not met yet shares one question-mark sprite and stays unnamed. The game has no pad cursor, so
// there is no pad hover (her marker shows its plate always on a pad). In a co-op session only, like her marker.

#macro MP_MAP_SLOT 11 // px: one icon slot of a hub (MapMenu.gml:201)
#macro MP_MAP_GOAL_TINT make_color_rgb(235, 175, 40) // tab icon of a page that holds a quest goal (the partner's tab is green)
#macro MP_MAP_QUEST_MAX_CHARS 28 // quest names on a plate (the game's longest is 36, nine in ten fit); her name keeps MP_NAMETAG_MAX_CHARS

// ui.menu_opened for Menu.Map: one watcher node on the map's grid; it lives and dies with the menu.
function mp_map_on_opened(_menu) {
    try { mp_wayb_map_links(_menu); } catch (_e) { show_debug_message("[MT] map links not set: " + string(_e)); } // pages of the extension, also in Solo
    if !is_struct(_menu) || _menu[$ "grid"] == undefined || _menu[$ "find_hub_for"] == undefined { return; }
    try {
        var _coop = mt_role() != "off"; // the name plates of the game's icons only in a co-op session; pins and goal tint in Solo too
        ANCHOR.positional(_menu.grid).set_think_callback(mp_map_think, [_menu, { marker: undefined, plate: undefined, hub_node: undefined, tab_icon: undefined, tab_page: -1, shown: false, failed: false, pos: new LocationPosition(-1, Vec2(0, 0)),
            items: mp_map_items(), pins: [], pins_gen: undefined, pins_failed: false, names: _coop ? mp_map_names() : {}, hover: undefined, hover_failed: !_coop }]);
    } catch (_e) {
        show_debug_message("[MT] map marker not installed: " + string(_e));
    }
    try {
        mp_maplist_attach(_menu); // the place list, MpMapList.gml
    } catch (_e) {
        show_debug_message("[MT] map list not installed: " + string(_e));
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

// The hub of the shown page that holds a place (location id and position), or undefined (it is on another page).
// _lp is the watcher's own LocationPosition, refilled each call, so nothing is allocated while the map is open.
function mp_map_hub_at(_menu, _lp, _loc, _x, _y) {
    var _q = global[$ "mp_map_q"]; // one queue for the whole run (find_hub_for empties it after every call); no static, the mod's GML has none elsewhere
    if _q == undefined { _q = ds_priority_create(); global.mp_map_q = _q; }
    ds_priority_clear(_q); // a call that threw halfway must not leave hubs of another page behind
    _lp.location_id = _loc;
    _lp.pos.x = _x;
    _lp.pos.y = _y;
    var _page = _menu.selected_location_id;
    var _hub = _menu.find_hub_for(MAP_HUBS[_page], _lp, _q, _page);
    return (_hub == 0) ? undefined : _hub;
}

// The hub of the shown page that holds her, or undefined (she is on another page, in the mine, or not here).
function mp_map_hub(_menu, _lp, _p) {
    if _p == undefined { return undefined; }
    return mp_map_hub_at(_menu, _lp, mp_map_loc(_p), _p.x, _p.y);
}

// The game's arrangement of a hub's icons (MapMenu.gml:199-236) for the icons now in it, plus _extra (the marker) last.
function mp_map_layout(_hub_node, _extra) {
    var _icons = [];
    for (var _i = 0; _i < array_length(_hub_node.children); _i++) {
        var _c = _hub_node.children[_i];
        if !_c.marked_for_death && _c != _extra && _c.board_get("mt_list") == undefined { array_push(_icons, _c); } // the place list's arrow takes no slot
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
    _m.board_set("mt_map", "partner");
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
    mp_map_pins_think(_menu, _st);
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

// ---- Fixed places and quest goals -------------------------------------------------------------------------------------

#macro MP_MAP_SMITH "blacksmith_store" // the places that always get a pin (locations.toml ids)
#macro MP_MAP_MUSEUM "museum_entry"

// The local switch for the pins and the goal tint below (not her marker): config key "map_markers", on unless set to false.
function mp_map_pins_enabled() {
    return (__mt_runtime()[$ "map_markers"] != false);
}

// One pin to draw: where (location id, a position for outdoor hubs, the map page of that location), what (sprite, plate text).
// pin false keeps only the goal's page (for the tab tint): the place is known to be on that page, not where.
function mp_map_item(_kind, _sprite, _text, _loc, _x, _y) {
    var _page = LOCATIONS[_loc].map_location;
    return { kind: _kind, sprite: _sprite, text: _text, loc: _loc, x: _x, y: _y, pin: true, page: (is_real(_page) && _page >= 0) ? _page : -1 };
}

// A place a quest's current stage points at, or undefined. A scene is where its room is (the middle of its area when it has
// one; open: it has none); a villager is where the game has him now. Gather, deliver and manual stages have no place and give nothing.
function mp_map_target_place(_t) {
    if _t.type == QuestQueryType.Cutscene {
        var _loc = _t.cutscene_location;
        if !(is_real(_loc) && _loc >= 0 && _loc < LocationId.LEN) { return undefined; } // one bad goal must not end the loop over the quests
        var _a = _t.cutscene_area;
        var _open = (_a[0] == -infinity || _a[1] == -infinity || _a[2] == infinity || _a[3] == infinity);
        return { loc: _loc, open: _open, x: _open ? 0 : (_a[0] + _a[2]) * 4, y: _open ? 0 : (_a[1] + _a[3]) * 4 }; // tiles are 8 px: middle = sum / 2 * 8
    }
    if _t.type == QuestQueryType.Npc && npc_is_unlocked(_t.npc_name) {
        var _lp = NPCS[_t.npc_name].location_position;
        if _lp != undefined && is_real(_lp.location_id) && _lp.location_id >= 0 && _lp.location_id < LocationId.LEN { return { loc: _lp.location_id, open: false, x: _lp.pos.x, y: _lp.pos.y }; }
    }
    return undefined;
}

// Read once when the map opens: the two fixed places, then one item per goal of every active quest's current stage.
function mp_map_items() {
    var _out = [];
    if !mp_map_pins_enabled() { return _out; }
    try {
        var _smith = string_to_location_id(MP_MAP_SMITH);
        var _museum = string_to_location_id(MP_MAP_MUSEUM);
        array_push(_out, mp_map_item("smith", spr_ui_hud_info_building_icon, local_get(LOCATIONS[_smith].name), _smith, 0, 0));
        array_push(_out, mp_map_item("museum", spr_ui_generic_museum_sub_icon, local_get(LOCATIONS[_museum].name), _museum, 0, 0));
        var _names = QUEST_LOG.active.keys();
        for (var _i = 0; _i < array_length(_names); _i++) {
            var _aq = QUEST_LOG.active.get(_names[_i]);
            if _aq.current_stage >= _aq.quest.tasks.count() { continue; }
            var _qt = _aq.quest.tasks.get(_aq.current_stage).query_targets;
            for (var _j = 0; _j < _qt.count(); _j++) {
                var _pl = mp_map_target_place(_qt.get(_j));
                if _pl == undefined { continue; }
                var _it = mp_map_item("quest", spr_ui_hud_quest_toast_icon, string_copy(local_get(_aq.quest.name), 1, MP_MAP_QUEST_MAX_CHARS), _pl.loc, _pl.x, _pl.y);
                // An open area on an outdoor page names no spot, and the hub nearest the page's corner would be a guess: no pin, tint only.
                if _pl.open && _it.page == _pl.loc { _it.pin = false; }
                array_push(_out, _it);
                break; // one place per quest
            }
        }
    } catch (_e) {
        show_debug_message("[MT] map pins not read: " + string(_e));
    }
    return _out;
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

function mp_map_pin_free_all(_st) {
    for (var _i = 0; _i < array_length(_st.pins); _i++) {
        var _n = _st.pins[_i].node;
        if !_n.marked_for_death { ANCHOR.free_node(_n); }
    }
    _st.pins = [];
}

function mp_map_pin_build(_st, _hub_node, _kind, _sprite, _text) {
    var _n = ANCHOR.sprite(_hub_node).set_sprite(_sprite);
    _n.board_set("mt_map", _kind);
    array_push(_st.pins, { node: _n, plate: mp_map_plate(_n, _text), shown: false, hub_node: _hub_node });
}

// The pins of the shown page: built again whenever select_location has freed the hubs (the first hub's node is new then).
// Quest goals in one hub share one pin, named after the first quest, with the number of the others.
function mp_map_pins_build(_menu, _st) {
    mp_map_pin_free_all(_st);
    var _page = _menu.selected_location_id;
    var _quests = [];
    var _hubs_used = [];
    for (var _i = 0; _i < array_length(_st.items); _i++) {
        var _it = _st.items[_i];
        if _it.page != _page || !_it.pin { continue; }
        var _hub = mp_map_hub_at(_menu, _st.pos, _it.loc, _it.x, _it.y);
        if _hub == undefined { continue; }
        array_push(_hubs_used, _hub.node);
        if _it.kind != "quest" {
            mp_map_pin_build(_st, _hub.node, _it.kind, _it.sprite, _it.text);
            continue;
        }
        var _e = undefined;
        for (var _k = 0; _k < array_length(_quests); _k++) { if _quests[_k].hub == _hub { _e = _quests[_k]; break; } }
        if _e == undefined { array_push(_quests, { hub: _hub, it: _it, n: 0 }); } else { _e.n += 1; }
    }
    for (var _k = 0; _k < array_length(_quests); _k++) {
        var _q = _quests[_k];
        mp_map_pin_build(_st, _q.hub.node, "quest", _q.it.sprite, (_q.n == 0) ? _q.it.text : mt_tr("map_quest_more", [_q.it.text, _q.n]));
    }
    for (var _h = 0; _h < array_length(_hubs_used); _h++) { mp_map_layout(_hubs_used[_h], undefined); }
}

// Tab icons of the pages that hold a quest goal, tinted while the page is not the shown one (her tab keeps her colour).
function mp_map_goal_tint(_menu, _st) {
    for (var _i = 0; _i < array_length(_st.items); _i++) {
        var _it = _st.items[_i];
        if _it.kind != "quest" || _it.page < 0 { continue; }
        var _tab = _menu.tab_nodes.get(_it.page);
        var _icon = (_tab == undefined || _tab.marked_for_death) ? undefined : _tab.board_get("icon");
        if _icon == undefined || _icon == _st.tab_icon { continue; }
        var _away = (_it.page != _menu.selected_location_id);
        _icon.set_color(_away ? MP_MAP_GOAL_TINT : c_white);
        if _away { _icon.set_alpha(1); }
    }
}

// Every frame: rebuild the pins when the page changed, show a plate on the pin under the mouse (all of them on a gamepad).
// Its own error stop, so a pin fault never takes down her marker.
function mp_map_pins_think(_menu, _st) {
    if _st.pins_failed || array_length(_st.items) == 0 { return; }
    try {
        var _hubs = MAP_HUBS[_menu.selected_location_id];
        var _gen = (array_length(_hubs) == 0) ? undefined : _hubs[0].node;
        if _gen != _st.pins_gen {
            mp_map_pins_build(_menu, _st);
            _st.pins_gen = _gen;
        }
        mp_map_goal_tint(_menu, _st);
        for (var _i = 0; _i < array_length(_st.pins); _i++) {
            var _pin = _st.pins[_i];
            var _show = ON_GAMEPAD || ANCHOR.point_in_node(_pin.node, MOUSE_GUI_X, MOUSE_GUI_Y);
            if _show != _pin.shown {
                _pin.plate.set_enabled(_show);
                _pin.shown = _show;
            }
        }
    } catch (_e) {
        _st.pins_failed = true;
        show_debug_message("[MT] map pins failed: " + string(_e));
        try { mp_map_pin_free_all(_st); } catch (_e2) { show_debug_message("[MT] map pins not freed: " + string(_e2)); }
    }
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
            if _c.marked_for_death || _c == _st.marker || _c.board_get("mt_map") != undefined { continue; }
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
