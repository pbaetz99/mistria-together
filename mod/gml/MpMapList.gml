// The place list on the journal map (S35). A panel inside the map's grid lists the named places of every page, grouped by
// page in tab order: a click on a place turns to its page and lets an arrow bob over its hub (no teleport); a click on a page
// name turns to the page; the mouse over a place points the arrow at its hub (or lifts the tab of another page). The panel
// takes the game's own scroller (wheel, bar, pad) and its row look, and covers the side of the page with fewer hubs under it
// (a page arrow on that side counts heavily); its title bar folds it away, and the choice lasts for the session.
// Pad and keyboard: the "secondary" input (Q, the pad's north face button) hands the open list the pilot, up/down move it, left/right jump
// from page name to page name, interact picks, back returns to the map, the secondary input again folds the list. A mouse move takes the
// pilot back; a mouse click on the title bar only folds or unfolds. Inputs are taken only while the journal canvas is unlocked (not while
// the book turns a page).
// Everything dies with the menu's nodes; nothing runs outside the map. The local switch is the config key "map_list".

#macro MP_MAPLIST_W 118 // px: panel width (scroll bar included); the widest name is "Blacksmith's Shop", 95 px in the game's font
#macro MP_MAPLIST_BAR 13 // px: title bar
#macro MP_MAPLIST_SB 12 // px: scroll bar (the game's default is 18)
#macro MP_MAPLIST_ROW 12 // px: one place
#macro MP_MAPLIST_HEAD 15 // px: one page name
#macro MP_MAPLIST_TOP 31 // px below the grid's top: under the page name plate
#macro MP_MAPLIST_Z 90 // in front of the name plate (101) and the page arrows (102)
#macro MP_MAPLIST_ARROW_Z 85 // the hub arrow, in front of the map's icons
#macro MP_MAPLIST_SETTLE 6 // frames after a page change until the side is judged again
#macro MP_MAPLIST_PULSE_MS 2500 // how long the arrow blinks after a click

function mp_maplist_enabled() {
    return (__mt_runtime()[$ "map_list"] != false);
}

// One row per page (tab order) and per named hub of it: a hub is named by its first location that has a name (the rest are
// its rooms and wings). A page the map shows locked lists no places. Read once when the map opens.
function mp_maplist_entries(_menu) {
    var _out = [];
    var _tabs = array_map(_menu.data.tab_order, string_to_location_id);
    for (var _t = 0; _t < array_length(_tabs); _t++) {
        var _page = _tabs[_t];
        if _menu.tab_nodes.get(_page) == undefined { continue; }
        var _title = (_page == LocationId.Farm) ? ARI.farm_name : local_get(LOCATIONS[_page].name);
        array_push(_out, { kind: "page", page: _page, hub: -1, text: _title });
        if _page == LocationId.DeepWoods && !world_mod_enabled(WorldMod.ThornyStairs) { continue; }
        var _hubs = MAP_HUBS[_page];
        for (var _i = 0; _i < array_length(_hubs); _i++) {
            if _hubs[_i].type != MapHub.Locations { continue; }
            for (var _k = 0; _k < array_length(_hubs[_i].locations); _k++) {
                var _nm = LOCATIONS[_hubs[_i].locations[_k]].name;
                if is_string(_nm) {
                    array_push(_out, { kind: "place", page: _page, hub: _i, text: local_get(_nm) });
                    break;
                }
            }
        }
    }
    return _out;
}

// The text cut to a pixel width, a leading "The " dropped first (no ellipsis: the game's font may lack the character, S34 learnt that for plates).
function mp_maplist_fit(_text, _w) {
    draw_set_font(ANCHOR.get_text_font());
    if string_width(_text) > _w && string_copy(_text, 1, 4) == "The " { _text = string_delete(_text, 1, 4); } // "The Western Ruins" -> "Western Ruins"
    while (string_length(_text) > 1 && string_width(_text) > _w) { _text = string_copy(_text, 1, string_length(_text) - 1); }
    return _text;
}

function mp_maplist_attach(_menu) {
    if !mp_maplist_enabled() { return; }
    if global[$ "mp_maplist_open"] == undefined { global.mp_maplist_open = true; }
    var _L = { menu: _menu, entries: mp_maplist_entries(_menu), rows: [], open: global.mp_maplist_open, failed: false, side: "", page: -1, focus: false,
        dir_seen: false, host: undefined, bar: undefined, body: undefined, scroller: undefined, pilot: _menu.new_pilot(), caret: undefined,
        arrow: undefined, settle: 0, hl_page: -1, hl_hub: -1, pulse: undefined, tab_hl: undefined, tab_y: 0 };
    global.mp_maplist = _L;
    try { mp_maplist_build(_menu, _L); } catch (_e) { // half a panel is worse than none: the map goes on without the list
        _L.failed = true;
        show_debug_message("[MT] map list not built: " + string(_e));
        mp_maplist_drop(_menu, _L);
    }
}

function mp_maplist_build(_menu, _L) {
    var _gh = _menu.grid.get_height();
    var _bodyh = _gh - MP_MAPLIST_TOP - MP_MAPLIST_BAR - 6;
    _L.host = ANCHOR.positional(_menu.grid, MP_MAPLIST_Z).set_xy(3, MP_MAPLIST_TOP).set_size(MP_MAPLIST_W, MP_MAPLIST_BAR);
    _L.bar = common_slice(_L.host, MP_MAPLIST_W, MP_MAPLIST_BAR).set_tap_callback(mp_maplist_toggle, [_L]);
    ANCHOR.text(_L.bar).set_lut(COMMON_LUT).set_align(Align.LeftIn, Align.Middle).set_x(5).set_text(mt_str("map_places"));
    _L.caret = ANCHOR.sprite(_L.bar).set_align(Align.RightIn, Align.Middle).set_x(-4);
    _L.bar.add_glyph(InputId.SecondaryInteract);
    _L.bar.glyph_node.trigger_taps = false; // the glyph would tap the bar (fold) on the button; the think below has its own three-step use of it
    _L.body = ANCHOR.positional(_L.host).set_y(MP_MAPLIST_BAR).set_size(MP_MAPLIST_W, _bodyh);
    var _cw = MP_MAPLIST_W - MP_MAPLIST_SB;
    _L.scroller = create_scroller_ext(_L.body, Vec2(0, 2), Vec2(_cw, _bodyh), Vec2(Align.LeftIn, Align.TopIn),
        Vec2(_cw - 1, 1), Vec2(MP_MAPLIST_SB, _bodyh + 2), Vec2(Align.LeftIn, Align.TopIn))
        .subscribe_to_pilot(_L.pilot, 2, 2).scroll_with_stick();
    for (var _i = 0; _i < array_length(_L.entries); _i++) { array_push(_L.rows, mp_maplist_row(_L, _i, _cw)); }
    mp_maplist_show(_L);
    _L.host.set_think_callback(mp_maplist_think, [_menu, _L]);
}

function mp_maplist_row(_L, _i, _cw) {
    var _e = _L.entries[_i];
    var _page = (_e.kind == "page");
    var _row = _L.scroller.new_element(_page ? MP_MAPLIST_HEAD : MP_MAPLIST_ROW);
    _row.set_tap_callback(mp_maplist_pick, [_L, _i]).add_to_pilot(_L.pilot, true);
    var _x = _page ? 5 : 8; // the pages are told apart by their pink band; no tab icon: it costs 20 px of the map
    if _page { _row.set_sprites_from_key("spr_ui_generic_box_category"); }
    ANCHOR.text(_row).set_lut(COMMON_LUT).set_align(Align.LeftIn, Align.Middle).set_x(_x).set_text(mp_maplist_fit(_e.text, _cw - _x - 1));
    return _row;
}

// Opens or folds the body, and shows it in the caret.
function mp_maplist_show(_L) {
    _L.body.set_enabled(_L.open);
    _L.caret.set_sprites_from_key(_L.open ? "spr_ui_scroller_arrow_up" : "spr_ui_scroller_arrow_down");
    _L.host.set_size(MP_MAPLIST_W, _L.open ? MP_MAPLIST_BAR + _L.body.get_height() : MP_MAPLIST_BAR);
}

// The bar (a mouse click) and the secondary button's last step: fold or unfold; a fold gives the pilot back. Never takes the pilot
// (a click that unfolded would leave Escape and the arrows to the list instead of the journal).
function mp_maplist_toggle(_L) {
    _L.open = !_L.open;
    global.mp_maplist_open = _L.open;
    mp_maplist_show(_L);
    if !_L.open { mp_maplist_focus(_L, false); }
}

// The secondary button: a folded list opens, an open one takes the pilot, a list with the pilot folds.
function mp_maplist_key(_L) {
    if _L.open && !_L.focus { mp_maplist_focus(_L, true); } else { mp_maplist_toggle(_L); }
}

// Left and right with the pilot: to the next page name after it, or the last one before it (the list is long; one press skips a group).
function mp_maplist_jump(_L, _dir) {
    var _y = _L.pilot.position.y;
    var _to = -1;
    for (var _i = 0; _i < array_length(_L.entries); _i++) {
        if _L.entries[_i].kind != "page" { continue; }
        if _dir > 0 && _i > _y { _to = _i; break; }
        if _dir < 0 && _i < _y { _to = _i; }
    }
    if _to < 0 { return; }
    _L.pilot.set_position(0, _to);
    ANCHOR.try_pilot_hover(false);
}

// The list takes the pad's pilot (on) or gives it back to the map (off), on the page's own row. dir_seen: the control has been
// directional since (a keyboard starts in point control until its first arrow press, which the game turns into directional).
function mp_maplist_focus(_L, _on) {
    if _on == _L.focus { return; }
    if _on && !_L.open { return; }
    _L.focus = _on;
    _L.dir_seen = _on && ANCHOR.in_directional_control();
    if _on {
        var _at = 0;
        for (var _i = 0; _i < array_length(_L.entries); _i++) { if _L.entries[_i].kind == "page" && _L.entries[_i].page == _L.menu.selected_location_id { _at = _i; } }
        _L.pilot.set_position(0, _at);
        ANCHOR.set_active_pilot(_L.pilot);
    } else if ANCHOR.get_active_pilot() == _L.pilot {
        ANCHOR.release_hovered_node();
        ANCHOR.release_active_pilot();
    }
}

// A click or a tap: turn to the page (the game's own tab handler), and for a place start the pointer.
function mp_maplist_pick(_L, _i) {
    var _e = _L.entries[_i];
    if _e.page != _L.menu.selected_location_id { _L.menu.select_location(_e.page); }
    if _e.kind == "place" { _L.pulse = { page: _e.page, hub: _e.hub, until: current_time() + MP_MAPLIST_PULSE_MS }; }
    mp_maplist_focus(_L, false);
}

// The side with less under the panel: a named place counts 3, any other hub 1, a hub with icons in it now (residents, her marker, pins) 5 more,
// and a page arrow on that side weighs like a crowd (the panel would cover it).
function mp_maplist_side(_menu, _L) {
    var _w = _menu.grid.get_width();
    var _hubs = MAP_HUBS[_menu.selected_location_id];
    var _nbr = _menu.location_neighbors.get(_menu.selected_location_id);
    var _left = (_nbr.west != undefined) ? 50 : 0;
    var _right = (_nbr.east != undefined) ? 50 : 0;
    for (var _i = 0; _i < array_length(_hubs); _i++) {
        var _hx = 12 + _hubs[_i].asset_x; // the map node sits at (12, 12) in the grid
        var _wt = (_hubs[_i].type == MapHub.Locations) ? 3 : 1;
        var _kids = _hubs[_i].node.children;
        for (var _c = 0; _c < array_length(_kids); _c++) { if !_kids[_c].marked_for_death && _kids[_c] != _L.arrow { _wt += 5; break; } }
        if _hx < MP_MAPLIST_W + 6 { _left += _wt; }
        if _hx > _w - MP_MAPLIST_W - 6 { _right += _wt; }
    }
    return (_left <= _right) ? "left" : "right";
}

function mp_maplist_move(_menu, _L) {
    _L.side = mp_maplist_side(_menu, _L);
    _L.host.set_x((_L.side == "left") ? 3 : _menu.grid.get_width() - MP_MAPLIST_W - 3);
}

// On every page change: the panel to the better side, the list scrolled so the page's own group starts at the top. The icons of the page
// and the pins are not all there in the first frame, so the side is judged again a few frames later.
function mp_maplist_place(_menu, _L) {
    _L.page = _menu.selected_location_id;
    _L.settle = MP_MAPLIST_SETTLE;
    mp_maplist_move(_menu, _L);
    for (var _i = 0; _i < array_length(_L.entries); _i++) {
        if _L.entries[_i].kind == "page" && _L.entries[_i].page == _L.page {
            _L.scroller.scroll_by_amount(_L.rows[_i].get_y() - _L.scroller.get_current_y() + 1);
            break;
        }
    }
}

// The arrow over a hub (a child of the hub's node, so the game frees it with the page), bobbing; blinking while a click is fresh.
function mp_maplist_point(_menu, _L, _page, _hub, _blink) {
    var _node = MAP_HUBS[_page][_hub].node;
    if _L.arrow == undefined || _L.arrow.marked_for_death || _L.arrow.parent != _node {
        if _L.arrow != undefined && !_L.arrow.marked_for_death { ANCHOR.free_node(_L.arrow); }
        _L.arrow = ANCHOR.sprite(_node, MP_MAPLIST_ARROW_Z).set_sprites_from_key("spr_ui_map_arrow_down").set_unlocked(true).set_x(-8); // unlocked: else the grey "disabled" art
        _L.arrow.board_set("mt_list", true); // mp_map_layout leaves it out of the hub's grid
    }
    _L.hl_page = _page;
    _L.hl_hub = _hub;
    var _icons = 0;
    for (var _i = 0; _i < array_length(_node.children); _i++) { if !_node.children[_i].marked_for_death && _node.children[_i] != _L.arrow { _icons += 1; } }
    var _rows = ceil(_icons / max(ceil(sqrt(_icons)), 1));
    _L.arrow.set_y(-((MP_MAPLIST_ROW - 1) / 2) * _rows - 17 + sin(current_time() / 150) * 1.5);
    _L.arrow.set_alpha((_blink && sin(current_time() / 70) < 0) ? 0.25 : 1);
}

function mp_maplist_unpoint(_L) {
    if _L.arrow != undefined && !_L.arrow.marked_for_death { ANCHOR.free_node(_L.arrow); }
    _L.arrow = undefined;
    _L.hl_page = -1;
    _L.hl_hub = -1;
}

// A page other than the shown one under the mouse: its tab peeks up (the game puts an unselected tab at y -3).
function mp_maplist_peek(_menu, _L, _page) {
    if _page == _L.tab_hl { return; }
    if _L.tab_hl != undefined {
        var _old = _menu.tab_nodes.get(_L.tab_hl);
        if _old != undefined && !_old.marked_for_death && _L.tab_hl != _menu.selected_location_id { _old.set_y(_L.tab_y); }
    }
    _L.tab_hl = _page;
    if _page != undefined {
        var _tab = _menu.tab_nodes.get(_page);
        if _tab != undefined && !_tab.marked_for_death { _L.tab_y = _tab.get_y(); _tab.set_y(_L.tab_y - 3); }
    }
}

// Every frame while the map is open. An error takes the panel down for this visit (the map itself must go on).
function mp_maplist_think(_menu, _L) {
    if _L.failed { return; }
    try {
        if _L.page != _menu.selected_location_id { mp_maplist_place(_menu, _L); }
        if _L.settle > 0 { _L.settle -= 1; if _L.settle == 0 { mp_maplist_move(_menu, _L); } }
        if !_menu.journal.canvas.is_unlocked() { return; } // the book is turning a page: like the page arrows, no input now
        // the secondary button (the bar shows its glyph) opens or folds the list; the pad path while the list holds the pilot
        if INPUT.take_press(InputId.SecondaryInteract) { mp_maplist_key(_L); }
        if _L.focus {
            _L.dir_seen = _L.dir_seen || ANCHOR.in_directional_control();
            if _L.dir_seen && !ANCHOR.in_directional_control() { mp_maplist_focus(_L, false); } // the mouse took over
            else {
                GLYPH_GUIDE.set_input(InputId.MenuBack, "misc_local/back");
                // taken here, ahead of the page arrows (their think runs after: nodes run newest first), so the pad's d-pad moves the list, not the page
                INPUT.take_press(InputId.Up); INPUT.take_press(InputId.Down);
                if INPUT.take_press(InputId.Left) { mp_maplist_jump(_L, -1); }
                if INPUT.take_press(InputId.Right) { mp_maplist_jump(_L, 1); }
                if INPUT.take_press(InputId.MenuBack) { mp_maplist_focus(_L, false); }
            }
        }
        // what the pointer is on: a fresh click first, else the row under the mouse (or the pilot)
        var _page = undefined;
        var _hub = -1;
        var _blink = false;
        if _L.pulse != undefined {
            if current_time() < _L.pulse.until { _page = _L.pulse.page; _hub = _L.pulse.hub; _blink = true; } else { _L.pulse = undefined; }
        }
        if _page == undefined && _L.open {
            for (var _i = 0; _i < array_length(_L.rows); _i++) {
                if _L.rows[_i].is_hovered() { _page = _L.entries[_i].page; _hub = _L.entries[_i].hub; break; }
            }
        }
        if _page == _menu.selected_location_id && _hub >= 0 { mp_maplist_point(_menu, _L, _page, _hub, _blink); } else { mp_maplist_unpoint(_L); }
        mp_maplist_peek(_menu, _L, (_page != undefined && _page != _menu.selected_location_id) ? _page : undefined);
    } catch (_e) {
        _L.failed = true;
        show_debug_message("[MT] map list failed: " + string(_e));
        mp_maplist_drop(_menu, _L);
    }
}

// Takes the panel down: the pilot back to the map, the arrow and the tab lift undone, the nodes freed. Each step on its own, so one failing leaves no rest.
function mp_maplist_drop(_menu, _L) {
    try { mp_maplist_focus(_L, false); } catch (_e) { show_debug_message("[MT] map list pilot not freed: " + string(_e)); }
    try { mp_maplist_unpoint(_L); mp_maplist_peek(_menu, _L, undefined); } catch (_e) { show_debug_message("[MT] map list marks not freed: " + string(_e)); }
    try { if _L.host != undefined && !_L.host.marked_for_death { ANCHOR.free_node(_L.host); } } catch (_e) { show_debug_message("[MT] map list not freed: " + string(_e)); }
}
