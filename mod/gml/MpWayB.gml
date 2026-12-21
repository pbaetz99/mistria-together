// Map links of the extension's map pages; runs from the map hook (MpMap.gml).

// Map menu (key M): the game hard-codes the paging neighbours (MapMenu.gml location_neighbors), so every tab of an added area gets its links here,
// when the menu opens: the area lies north of the town (while the town has no north neighbour), the way back is south. Vanilla tabs already have an entry and are skipped.
function mp_wayb_map_links(_menu) {
    if !mp_ext_pkg() || !is_struct(_menu) || _menu[$ "location_neighbors"] == undefined || _menu[$ "tab_nodes"] == undefined { return; }
    // Switch off: the data adds the village's tab to the page list anyway, so the tab leaves and no arrow leads there. Standing in the
    // village (the switch went off meanwhile), its page stays and gets a way back only: every arrow reads the page's entry each frame (crash3).
    // The menu dies with the page, so nothing needs undoing.
    var _off = !mp_ext_on(), _home = string_to_location_id(mp_ext_home());
    if _off && CURRENT_LOCATION_ID != _home {
        if _menu.tab_nodes.contains_key(_home) { ANCHOR.free_node(_menu.tab_nodes.get(_home)); _menu.tab_nodes.remove(_home); }
        return;
    }
    var _nb = _menu.location_neighbors;
    var _ids = _menu.tab_nodes.keys(), _new = [];
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _id = real(_ids[_i]);
        if _nb.contains_key(_id) { continue; } // contains_key: the game's Map has no try_get (crash3)
        _nb.insert(_id, { north: undefined, south: LocationId.Town, west: undefined, east: undefined });
        if _id == string_to_location_id(mp_ext_home()) { array_insert(_new, 0, _id); } else { array_push(_new, _id); }
    }
    // The village is north of the town (slice 1 AP6: with two added tabs the first by number took the arrow and the village was out of reach);
    // any other added tab hangs east of the one before it.
    var _town = _nb.get(LocationId.Town);
    if !_off && array_length(_new) > 0 && _town.north == undefined { _town.north = _new[0]; }
    for (var _k = 1; _k < array_length(_new); _k++) { _nb.get(_new[_k - 1]).east = _new[_k]; _nb.get(_new[_k]).west = _new[_k - 1]; }
}
