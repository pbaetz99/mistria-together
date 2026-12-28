// AP-34: her own house. Three static home locations (mod/momi/locations/zz_mt_haus2.toml: living room, bedroom, nursery, building
// "player_home"), so the game's own bed, wake, spouse and cradle scans (AriUtils.gml all_player_beds, NpcUtils.gml spouse_wake_position,
// Children.gml find_cradle) see them. On the farm it stands as a building (mod/fiddle/object_prototypes/building.toml zz_mt_haus2), built
// like a barn: the carpenter sells the blueprint (mod/fiddle/items/zz_mt_haus2, blueprints.toml), materials go into the site's box,
// "Build" puts it up (Interact.gml StableCraftingTable); the grid sync carries site, box and building (MpHousing.gml, MpMutations.gml).
// Its door would lead to the building's dyn copy (Buildings.gml create_building_renderer), so it is pointed at the static hub here
// (obj_roomtransition.gml: dyn_index undefined = goto_location_id). Both players may enter and furnish it. Host rule "house2" (MpLobby.gml).

#macro obj_mt_h2_out object("obj_mt_h2_out")
#macro MT_H2_ITEM "zz_mt_haus2_blueprint"
#macro MT_H2_BP   "zz_mt_haus2_in_progress"

// The house rooms [hub, bedroom, nursery] (location ids), or [] in a build without them.
function mt_h2_locs() {
    var _l = global[$ "mt_h2_ls"];
    if (_l == undefined) {
        _l = [];
        var _n = ["zz_mt_haus2", "zz_mt_haus2_schlaf", "zz_mt_haus2_kind"];
        for (var _i = 0; _i < array_length(_n); _i++) {
            var _id = try_string_to_location_id(_n[_i]);
            if (_id == undefined) { _l = []; break; }
            array_push(_l, _id);
        }
        global.mt_h2_ls = _l;
    }
    return _l;
}

// The hub (the room behind the farm door), or undefined in a build without the house.
function mt_h2_loc() { var _l = mt_h2_locs(); return (array_length(_l) > 0) ? _l[0] : undefined; }

function mt_h2_is_room(_loc) { return array_contains(mt_h2_locs(), _loc); }

// Doors (obj_roomtransition) to the house lose their dyn index. Returns how many changed.
function mt_h2_fix_doors(_doors, _loc) {
    var _n = 0;
    for (var _i = 0; _i < array_length(_doors); _i++) {
        var _d = _doors[_i];
        if (_d.destination_id == _loc && _d.dyn_index != undefined) { _d.dyn_index = undefined; _n++; }
    }
    return _n;
}

// A save from before the house has no decor keys for it (LoadGame.gml replaces DECOR.wallpapers/floorings), and entering would read
// them (Decor.gml setup_room). Fills the defaults Decor() gives a home location; true when something was missing. The door mould stays
// undefined: Decor.gml serialize_wallpapers puts its default asset in (a name string there broke the host's world snapshot, lab 5).
function mt_h2_decor_fill(_wp, _fl, _key) {
    var _set = false;
    if (!is_struct(_wp[$ _key])) { _wp[$ _key] = { wallpaper: "default_v1", door_mold_sprite: undefined, infusion: undefined }; _set = true; }
    if (!is_struct(_fl[$ _key])) { _fl[$ _key] = { flooring: "default_v1", infusion: undefined }; _set = true; }
    return _set;
}

// ---- the carpenter ----

// The blueprint is for sale: the host's rule is on (an older farm without it: on) and the farm has no house, no site and neither
// player carries a blueprint yet (_have: how many we carry; _theirs: the other player's mark, mt_h2_bp_step).
function mt_h2_offer(_rule, _built, _site, _have, _theirs) { return _rule != false && !_built && !_site && _have <= 0 && _theirs != 1; }

// World facts "mt_h2_bp_h" / "mt_h2_bp_j" (1, else 0 or none): the host / the joiner carries the blueprint. The carpenter looked only
// into the bag in front of him, so both could buy one and build two houses (lab fest16, find 4). Each side writes only its own mark
// from its own bag, on a change; it travels like any fact. A blueprint already bought stays in its bag and can be built.
// shortcut: bags only; a blueprint put into a chest is not counted, and building is not refused while a house stands.
function mt_h2_bp_key(_join) { return _join ? "mt_h2_bp_j" : "mt_h2_bp_h"; }

function mt_h2_bp_step() {
    var _item = try_string_to_item_id(MT_H2_ITEM), _join = (mt_role() == "join");
    // Before this session's copy of the host's world her bag and facts are her save's (mp_world_adopted is true from the load on for a
    // returning joiner), and the bag stays her save's while the host has not told who she is (mp_fh_retry, MpFarmhand.gml mt_fh_snapshot_apply).
    if (_item == undefined || (_join && (global[$ "mp_copy_in"] != true || global[$ "mp_fh_retry"] != undefined))) { return; }
    var _k = mt_h2_bp_key(_join), _v = (ARI.inventory.item_id_quantity(_item) > 0) ? 1 : 0;
    if (((T2R.read(_k) == 1) ? 1 : 0) != _v) { T2R.write(_k, _v); }
}

// Puts _item into the store category whose icon is _icon (Stores.gml create_store_stock: { icon, items }), when _offer.
function mt_h2_store_add(_cats, _icon, _item, _offer) {
    if (!_offer) { return _cats; }
    for (var _i = 0; _i < array_length(_cats); _i++) {
        if (_cats[_i].icon == _icon) { _cats[_i].items.push(_item); break; }
    }
    return _cats;
}

// The house on the farm (get_buildings keeps its own cache, BuildingUtils.gml).
function mt_h2_built() {
    var _oid = try_string_to_object_id("zz_mt_haus2");
    if (_oid == undefined || GRIDS == undefined || GRIDS[LocationId.Farm] == undefined) { return false; }
    var _b = get_buildings();
    for (var _i = 0; _i < _b.count(); _i++) { if (_b.get(_i).object_id == _oid) { return true; } }
    return false;
}

// Its construction site on the farm: a building box of the house blueprint.
function mt_h2_site() {
    var _bp = global[$ "mt_h2_bp"];
    if (_bp == undefined) { // no tolerant converter for blueprints: the same name scan as MOMI's save tolerance
        _bp = -1;
        for (var _b = 0; _b < Blueprint.LEN; _b++) { if (blueprint_to_string(_b) == MT_H2_BP) { _bp = _b; break; } }
        global.mt_h2_bp = _bp;
    }
    if (_bp == -1) { _bp = undefined; }
    var _g = (GRIDS == undefined) ? undefined : GRIDS[LocationId.Farm];
    if (_bp == undefined || _g == undefined) { return false; }
    for (var _ni = 0; _ni < _g.node_len; _ni++) {
        if (_g.node_object_id[_ni] != ObjectId.TurnInBox) { continue; }
        var _p = _g.node_parent[_ni];
        if (_p != undefined && _p[$ "building_box"] == true && _p[$ "blueprint_id"] == _bp) { return true; }
    }
    return false;
}

// MMAPI filter store.stock, after the joiner's host roll (MpWorldRolls.gml mt_wr_store_stock).
function mt_h2_store(_stock, _store) {
    if (_store != Store.Carpenter || mt_h2_loc() == undefined) { return _stock; }
    var _item = try_string_to_item_id(MT_H2_ITEM);
    if (_item == undefined) { return _stock; }
    var _offer = mt_h2_offer(mt_rule("house2"), mt_h2_built(), mt_h2_site(), ARI.inventory.item_id_quantity(_item), T2R.read(mt_h2_bp_key(mt_role() != "join")));
    var _cats = [];
    for (var _i = 0; _i < _stock.count(); _i++) { array_push(_cats, _stock.get(_i)); }
    mt_h2_store_add(_cats, spr_ui_store_category_icon_buildings, new LiveItem(_item), _offer);
    return _stock;
}

// ---- where she lives (AP-58) ----

// World fact "mt_h2_out" (a game fact: it is in the host's save, in the world copy and travels to her like any fact; only the host writes it):
// 0 or none = she lives in her house with her family, 1 = she moved out into the farmhouse, spouse and children stay in the house,
// 2 = she moved out and they came along. The house stays up either way (a villager spouse and the children may keep living there).
#macro MT_H2_OUT "mt_h2_out"

function mt_h2_out_clean(_v) { return (_v == 1 || _v == 2) ? _v : 0; }

function mt_h2_out() { return mt_h2_out_clean(T2R.read(MT_H2_OUT)); }

// She lives in the house / her spouse and children live there. Before AP-58 both were just "the house stands".
function mt_h2_lives(_built, _out) { return _built && _out == 0; }
function mt_h2_fam_in(_built, _out) { return _built && _out != 2; }
function mt_h2_family_here() { return mt_h2_fam_in(mt_h2_built(), mt_h2_out()); }

// The host takes her choice only for a standing house and a known state; undefined: ignore it.
function mt_h2_move_ok(_o, _built) { return (_built && (_o == 0 || _o == 1 || _o == 2)) ? _o : undefined; }

// ---- her spouse and the children ----

// Villager children of _joiner_kids's parent show in this room: while her family lives in her house (mt_h2_fam_in), hers there and the
// host's elsewhere; otherwise everybody's in the farmhouse.
function mt_h2_kid_room(_joiner_kids, _fam_in, _here_h2) { return _fam_in ? (_joiner_kids == _here_h2) : !_here_h2; }

// Where her spouse sleeps on the host's side: at the first bed of her house (_beds: { l, x, y } spots), else at _fallback.
function mt_h2_bed_spot(_beds, _fallback) { return (array_length(_beds) > 0) ? _beds[0] : _fallback; }

// The host's place for her villager spouse in the evening (MpDay.gml mp_roommate_reconcile), or undefined without her house: beside the
// first bed in her house, as spouse_wake_position does for her own bed (NpcUtils.gml); no bed: a free spot in her bedroom.
// shortcut: the first bed of her house, not the one she last slept in (that is on her machine); she sleeps in her own bed once it stands.
function mt_h2_spouse_pos() {
    var _ls = mt_h2_locs();
    // on her machine the other spouse is the host's: he stays in the farmhouse
    if (mt_role() != "host" || array_length(_ls) == 0 || !mt_h2_family_here()) { return undefined; }
    var _spots = [];
    var _beds = all_player_beds();
    for (var _i = 0; _i < _beds.count(); _i++) {
        var _b = _beds.get(_i);
        if (!array_contains(_ls, _b.location_id)) { continue; }
        var _node = GRIDS[_b.location_id].node_parent[_b.ni];
        var _off = bed_sleep_offset(_node.object_id, true);
        array_push(_spots, { l: _b.location_id, x: _node.top_left_x * 8 + _off.x, y: _node.top_left_y * 8 + _off.y });
    }
    var _sp = LOCATIONS[_ls[1]].safe_position;
    var _s = mt_h2_bed_spot(_spots, { l: _ls[1], x: _sp[0], y: _sp[1] });
    return new LocationPosition(_s.l, Vec2(_s.x, _s.y));
}

// Where the other spouse goes when ours is not hers: her wake room may be in her house (she sleeps there), his home is the farmhouse
// (_home). Her rooms are no place for player_home_random_position either: it ends in impossible() for them (AriUtils.gml:328-355).
function mt_h2_other_home(_wl, _home) { return mt_h2_is_room(_wl) ? _home : _wl; }

// The game draws our own children in every cradle (obj_node_renderer.gml BabyCradle); in a house that is not theirs they stay away.
function mt_h2_cradles_step() {
    if (!is_home_location(CURRENT_LOCATION_ID) || GRID == undefined) { return; }
    if (mt_h2_kid_room(mt_role() == "join", mt_h2_family_here(), mt_h2_is_room(CURRENT_LOCATION_ID))) { return; }
    for (var _ni = 0; _ni < GRID.node_len; _ni++) {
        if (GRID.node_object_id[_ni] != ObjectId.BabyCradle) { continue; }
        var _r = GRID.node_parent[_ni].renderer;
        if (_r != undefined && instance_exists(_r) && _r.baby_renderable != undefined) { _r.baby_renderable.animation = undefined; }
    }
}

// The cradle in the room we stand in (cells of 8 px), or undefined. Children.gml find_cradle takes the first of all home rooms.
function mt_h2_cradle_here() {
    if (GRID == undefined) { return undefined; }
    for (var _ni = 0; _ni < GRID.node_len; _ni++) {
        if (GRID.node_object_id[_ni] == ObjectId.BabyCradle) { return { x: (_ni mod GRID.dims.x) * 8, y: (_ni div GRID.dims.x) * 8 }; }
    }
    return undefined;
}

// ---- "Unstuck" (Settings) in her house ----

// The game's confirmation (SettingsMenu.gml "stuck"), fully built and not taken over yet.
function mt_h2_is_move_popup(_p) {
    return _p[$ "__mt_h2"] != true && _p[$ "title"] != undefined && _p.title.local_key == "misc_local/move_title" && _p.buttons.count() == 2;
}

// Its "yes" would ask player_home_safe_position about her room, which knows only the farmhouse (impossible(), AriUtils.gml:328-355):
// here it goes to the room's safe position (mod/momi/locations).
function mt_h2_unstuck_tap(_p) {
    _p.close();
    var _sp = LOCATIONS[CURRENT_LOCATION_ID].safe_position;
    if (instance_exists(obj_ari) && _sp != undefined) { obj_ari.x = _sp[0]; obj_ari.y = _sp[1]; }
}

function mt_h2_unstuck_step() {
    var _p = ANCHOR.get_menu(Menu.Popup);
    if (_p == undefined || !mt_h2_is_move_popup(_p)) { return; }
    _p.__mt_h2 = true;
    _p.buttons.last().set_tap_callback(mt_h2_unstuck_tap, [_p], true);
}

// Every frame, Solo too (MpBoot.gml mt_frame).
function mt_h2_frame() {
    var _ls = mt_h2_locs();
    if (array_length(_ls) == 0 || GRIDS == undefined || DECOR == undefined) { return; }
    for (var _i = 0; _i < array_length(_ls); _i++) {
        mt_h2_decor_fill(DECOR.wallpapers, DECOR.floorings, location_id_to_string(_ls[_i]));
        // no neighbours: an NPC routine in the house must not walk into the farmhouse rooms (ActivitiesAndRoutines.gml:449 reads this list)
        if (PLAYER_LOCATION_NEIGHBORS[_ls[_i]] == undefined) { PLAYER_LOCATION_NEIGHBORS[_ls[_i]] = []; }
    }
    if (GRID == undefined) { return; }
    if (mt_h2_is_room(CURRENT_LOCATION_ID)) { mt_h2_unstuck_step(); }
    if (global[$ "mt_h2_t"] == undefined || current_time() - global.mt_h2_t > 500) { // a few times a second: get_buildings copies a list
        global.mt_h2_t = current_time();
        mt_h2_cradles_step();
        mt_h2_wake_step();
        mt_h2_spot_step();
        mt_h2_bp_step();
    }
    if (CURRENT_LOCATION_ID != LocationId.Farm) { return; }
    var _doors = [];
    for (var _i = 0; _i < instance_number(obj_roomtransition); _i++) { array_push(_doors, instance_find(obj_roomtransition, _i)); }
    if (mt_h2_fix_doors(_doors, _ls[0]) == 0 || !mt_h2_is_room(TAXI.location_last) || !instance_exists(obj_ari)) { return; }
    // The farm was just loaded and we come out of the house: the game looked for the door before it led here (Taxi.gml:202, it
    // still had the dyn index) and dropped us at the farm's safe position. Put us in front of the door as Taxi.gml:213-218 does.
    for (var _i = 0; _i < array_length(_doors); _i++) {
        if (_doors[_i].destination_id != _ls[0]) { continue; }
        var _p = mt_h2_door_spot(_doors[_i]);
        obj_ari.x = _p.x;
        obj_ari.y = _p.y;
        break;
    }
}

// Where the game puts a player who comes in through door _d (Taxi.gml:213-218): beside it, facing away.
function mt_h2_door_spot(_d) {
    var _f = (_d.player_direction + 180) % 360, _w = (_d.bbox_right - _d.bbox_left) / 2, _h = (_d.bbox_bottom - _d.bbox_top) / 2;
    return { x: _d.x + _w + lengthdir_x(_w + 8, _f), y: _d.y + _h + lengthdir_y(_h + 8, _f) };
}

// ---- moving out and back in (AP-58) ----

// The beds (List of { location_id, ni }) as an array: her wake bed is the first one in her house (_in) or outside it.
function mt_h2_wake_pick(_beds, _rooms, _in) {
    for (var _i = 0; _i < array_length(_beds); _i++) {
        if (array_contains(_rooms, _beds[_i].location_id) == _in) { return _beds[_i]; }
    }
    return undefined;
}

// player_wake_position and spouse_wake_position read ARI.last_bed_used (AriUtils.gml:289-318): set it to a bed of the state she is in now.
function mt_h2_wake_apply(_out) {
    var _all = all_player_beds(), _arr = [];
    for (var _i = 0; _i < _all.count(); _i++) { array_push(_arr, _all.get(_i)); }
    var _b = mt_h2_wake_pick(_arr, mt_h2_locs(), _out == 0);
    if (_b != undefined) { ARI.last_bed_used = { location_id: _b.location_id, ni: _b.ni }; }
}

// What the step does: _seen is the state last looked at (undefined: first look, nothing to tell), _o the state now, _bed_in whether
// her wake bed is in the house, _here_in whether she stands in it (she may sleep there until she leaves).
function mt_h2_wake_decide(_seen, _o, _bed_in, _here_in) {
    if (_seen != _o) { return { remember: true, apply: _seen != undefined, toast: _seen != undefined }; }
    return { remember: false, apply: _o != 0 && _bed_in && !_here_in, toast: false };
}

// Her machine, a few times a second: the host's answer arrives as the fact. A change moves her wake bed (and tells her); out of the
// house with a bed of the house still marked, it goes back to the farmhouse (she slept there once, or the save is older).
function mt_h2_wake_step() {
    if (mt_role() != "join" || !mt_h2_built()) { return; }
    var _o = mt_h2_out(), _lb = ARI.last_bed_used;
    var _d = mt_h2_wake_decide(global[$ "mt_h2_seen"], _o, _lb != undefined && mt_h2_is_room(_lb.location_id), mt_h2_is_room(CURRENT_LOCATION_ID));
    if (_d.remember) { global.mt_h2_seen = _o; }
    if (_d.apply) { mt_h2_wake_apply(_o); }
    if (_d.toast) { mt_sorter_toast(mt_str(_o == 0 ? "h2_in_done" : "h2_out_done")); }
}

// The choices when moving out: with a spouse or children, "they stay" (1) or "they come along" (2); alone just 2 (a child born later
// then grows up in the farmhouse).
function mt_h2_choices(_has_family) { return _has_family ? [1, 2] : [2]; }

// Her choice goes to the host (event "h2m"); the answer is the fact (mt_h2_wake_step).
function mt_h2_move(_o) {
    if (mt_role() != "join" || !mp_partner_connected()) { mt_sorter_toast(mt_tr("h2_need_host", [mt_partner_name()])); return; }
    mp_emit_event({ k: "h2m", o: _o });
}

// Host: the event of her choice (MpMutations.gml mp_apply_one_event). True when it was one.
function mt_h2_on_event(_ev, _pid) {
    if (_ev[$ "k"] != "h2m") { return false; }
    var _p = global.mp_partner;
    if (!mp_is_host() || !is_struct(_p) || _p[$ "player_id"] != _pid) { return true; }
    var _o = mt_h2_move_ok(_ev[$ "o"], mt_h2_built());
    if (_o != undefined && _o != mt_h2_out()) {
        T2R.write(MT_H2_OUT, _o);
        show_debug_message("[MT] house2: she lives " + ((_o == 0) ? "in her house" : ((_o == 1) ? "in the farmhouse, the family stays" : "in the farmhouse with her family")));
    }
    return true;
}

// The interaction in the hub: "Move out" while she lives there (the question), "Move back in" after.
function mt_h2_ask() {
    if (mt_h2_out() != 0) {
        var _mi = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("h2_in_title")), undefined);
        _mi.option(ANCHOR.wrap_for_local(mt_str("h2_in_go")), mt_h2_move, [0]);
        _mi.option("misc_local/close", function() {}); // the game passes the callback on unchecked (Interact.gml:276): never undefined
        return;
    }
    var _fam = ARI.spouse() != undefined || array_length(ARI.children) > 0, _c = mt_h2_choices(_fam);
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("h2_out_title")), undefined);
    var _w = 97; // the game's width of these buttons (anchor_utils.gml MultipleChoicePopup), too narrow for "Family comes along"; the popup has 180
    for (var _i = 0; _i < array_length(_c); _i++) {
        var _t = mt_str(_c[_i] == 1 ? "h2_out_stay" : (_fam ? "h2_out_along" : "h2_out_go"));
        _w = max(_w, ANCHOR.width_for_text_container(_t, 18)); // the padding of the game's own buttons (PopupMenu.gml create_button)
        _mc.option(ANCHOR.wrap_for_local(_t), mt_h2_move, [_c[_i]]);
    }
    _mc.option("misc_local/close", function() {});
    for (var _j = 0; _j < _mc.buttons.count(); _j++) { _mc.buttons.get(_j).set_width(_w); }
}

// Interaction labels (MpMenu.gml mt_local_missing): undefined for any other key.
function mt_h2_label(_key) {
    if (_key == "misc_local/mt_h2_out") { return mt_str("h2_label_out"); }
    if (_key == "misc_local/mt_h2_in") { return mt_str("h2_label_in"); }
    return undefined;
}

// One interactable inside the hub for her, at the room's safe position (where the door leaves her); none elsewhere.
function mt_h2_spot_step() {
    var _want = mt_role() == "join" && mt_h2_built() && mt_h2_loc() != undefined && CURRENT_LOCATION_ID == mt_h2_loc();
    for (var _i = instance_number(obj_mt_h2_out) - 1; _i >= 0; _i--) { if (!_want) { instance_destroy(instance_find(obj_mt_h2_out, _i)); } }
    if (_want && instance_number(obj_mt_h2_out) == 0) {
        var _sp = LOCATIONS[CURRENT_LOCATION_ID].safe_position;
        if (_sp != undefined) { instance_create_layer(_sp[0], _sp[1], "Instances", obj_mt_h2_out); }
    }
}
