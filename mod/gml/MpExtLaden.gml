// The two shops of the example village. Data: fiddle/stores.toml (stock, one conditional article, random picks), fiddle/items/zz_mt.
//   zz_mt_kraemer  grocer: own herb + bread, game goods, daily picks, the stew recipe as a scroll   zz_mt_schmied  smith: own crystal, ingot after the road is repaired
// A stand (obj_mp_xf_stand) opens its shop only in the shop's hours and while the merchant is there. Both clocks and the world fact are
// shared, so both players see the same state. Merchant presence = world fact "mt_s1_away_<shop>" (false/unset = there); AP2's figure can write it.
#macro obj_mp_xf_stand object("obj_mp_xf_stand")
#macro MPL_STORE_DEFAULT "zz_mt_kraemer"
#macro MPL_STAND_DX 32   // stands stand this far left/right of the area's point, px
#macro MPL_STAND_DY 56   // and this far below it: the point lies in the blocked house footprint of the test map

// Hours follow the game's in_time_range: from..to inclusive, whole hours.
function mp_xl_shops() {
    static _s = {
        zz_mt_kraemer: { from: 8, to: 18, away: "mt_s1_away_kraemer", dx: -1 },
        zz_mt_schmied: { from: 10, to: 16, away: "mt_s1_away_schmied", dx: 1 },
    };
    return _s;
}

// "open" | "early" | "late" | "away" (away wins: nobody is there at any hour).
function mp_xl_state(_store) {
    var _d = mp_xl_shops()[$ _store];
    if _d == undefined { return "open"; }
    if T2R.read(_d.away) == true { return "away"; }
    if CLOCK.time < hours(_d.from) { return "early"; }
    if CLOCK.time > hours(_d.to) { return "late"; }
    return "open";
}

function mp_xl_hour_text(_h) { return string(_h mod 12 == 0 ? 12 : _h mod 12) + (_h < 12 ? " AM" : " PM"); }

function mp_xl_closed_text(_store, _state) {
    var _from = mp_xl_hour_text(mp_xl_shops()[$ _store].from);
    return _state == "away" ? mt_str("xl_away") : mt_tr(_state == "early" ? "xl_early" : "xl_late", [_from]);
}

function mp_xl_open(_store = MPL_STORE_DEFAULT) { ANCHOR.spawn_menu(Menu.Store, string_to_store(_store)); }

// Interact on a stand: the shop when it is open, else a toast that says why not.
function mp_xl_visit(_store) {
    var _st = mp_xl_state(_store);
    if _st == "open" { mp_xl_open(_store); return; }
    create_notification(ANCHOR.wrap_for_local(mp_xl_closed_text(_store, _st)), 240);
}

// The house: a second location (fiddle-free: momi/locations + tiled/rooms zz_mt_dorf_laden) with a door pair. Its door back is in its own map;
// the door in is the game's obj_roomtransition under the area's point, made here so the area's map stays AP1's. On arrival from the house
// the game found no transition here yet and used the safe position, so the figure is put one step in front of the new door (as MpExt does in town).
#macro MPL_HOUSE "zz_mt_dorf_laden"
#macro MPL_DOOR_DY 40   // the door's centre lies this far below the area's point, px (just under the blocked house footprint)
function mp_xl_door_step(_p, _arrived) {
    static _tr = undefined;
    if _tr != undefined && instance_exists(_tr) { return; }
    _tr = instance_create_layer(_p.x - 16, _p.y + MPL_DOOR_DY - 8, "Instances", object("obj_roomtransition"),
        { destination_id: MPL_HOUSE, player_direction: DirectionAngle.Up, image_xscale: 2, image_yscale: 1 });
    if _arrived && TAXI.location_last == string_to_location_id(MPL_HOUSE) { TAXI.place_player_in_room(Vec2((_tr.bbox_left + _tr.bbox_right) / 2, _tr.bbox_bottom + 8), DirectionAngle.Down); }
}

// The stands and the house door live in the area only, next to its point. Instances go with the room and a room can restart without game.room_changed
// (a new day synced from the host reloads the area under the joiner), so mt_frame polls this instead of waiting for an event: the door every frame
// (it must stand before the player is seen at the safe position for long), the stands twice a second.
function mp_xl_tick() {
    static _f = 0, _was = false, _pt = undefined;
    if !instance_exists(obj_ari) { return; }
    var _in = CURRENT_LOCATION_ID == string_to_location_id(MP_EXT_AREA), _arrived = _in && !_was;
    _was = _in;
    if !_in { return; }
    try {
        _pt ??= trellis_point_location_position(MP_EXT_AREA + "/mt_area_point").pos;
        mp_xl_door_step(_pt, _arrived);
        if ++_f % 30 != 0 { return; }
        var _names = struct_get_names(mp_xl_shops());
        for (var _i = 0; _i < array_length(_names); _i++) {
            var _store = _names[_i], _have = false;
            with obj_mp_xf_stand { if self[$ "store"] == _store { _have = true; } }
            if !_have { instance_create_layer(_pt.x + mp_xl_shops()[$ _store].dx * MPL_STAND_DX, _pt.y + MPL_STAND_DY, "Instances", obj_mp_xf_stand, { store: _store }); }
        }
    } catch (_e) { show_debug_message("[MT] shops: tick FAILED " + string(_e)); }
}

// Lab: the item names of a stock List (categories with .items), per category.
function mp_xl_names(_o) {
    var _out = [];
    for (var _c = 0; _c < _o.count(); _c++) {
        var _l = _o.get(_c).items, _a = [];
        for (var _i = 0; _i < _l.count(); _i++) {
            var _it = _l.get(_i);
            array_push(_a, item_id_to_string(_it.item_id) + (_it.item_id == ItemId.RecipeScroll ? ":" + item_id_to_string(_it.inner_item) : ""));
        }
        array_push(_out, _a);
    }
    return _out;
}

// Lab: a shop's stock as it stands now (seed = world id + day; the joiner rolls with the host's id as mp_store_reroll does for an open menu).
function mp_xl_stock(_store) {
    var _own = Game.unique_identifier, _w = mp_is_host() ? "" : mp_world_id();
    if _w != "" { Game.unique_identifier = real(_w); }
    var _r = mp_xl_names(create_store_stock(string_to_store(_store)));
    Game.unique_identifier = _own;
    return _r;
}

// Lab: open|close|status of a shop menu (open ignores the hours: it tests the menu), state = what a stand would do now, away on|off = the merchant's fact.
function mp_xl_shop(_op = "open", _store = MPL_STORE_DEFAULT, _arg = "") {
    if _op == "state" {
        var _r = { time: CLOCK.time, stands: instance_number(obj_mp_xf_stand), menu: ANCHOR.get_menu(Menu.Store) != undefined };
        var _names = struct_get_names(mp_xl_shops());
        for (var _i = 0; _i < array_length(_names); _i++) { _r[$ _names[_i]] = mp_xl_state(_names[_i]); }
        _r.at = []; with obj_mp_xf_stand { array_push(_r.at, [self[$ "store"], x, y]); }
        _r.me = instance_exists(obj_ari) ? [obj_ari.x, obj_ari.y] : [];
        return _r;
    }
    if _op == "stock" { return mp_xl_stock(_store); }
    if _op == "tp" {   // _store = "x,y" in px: put the player there (lab walk shortcut)
        var _o = array_map(string_split(_store, ","), function(_v) { return real(_v); });
        obj_ari.x = _o[0]; obj_ari.y = _o[1];
        return [obj_ari.x, obj_ari.y];
    }
    if _op == "stash" {   // one of each own item into chest|bin|ground at the player (L1), or "bag" = count in the bag
        var _all = ["zz_mt_kraut", "zz_mt_kristall", "zz_mt_barren", "zz_mt_brot", "zz_mt_eintopf"], _n = 0;
        if _store == "ground" { for (var _i = 0; _i < 5; _i++) { drop_item(new LiveItem(string_to_item_id(_all[_i])), obj_ari.x + _i * 6, obj_ari.y); _n++; } }
        if _store == "chest" {
            var _c = mp_lab_find_chest(60);
            if !is_struct(_c) { return "no chest"; }
            obj_ari.x = _c.cx * 8 + 4; obj_ari.y = (_c.cy + 3) * 8;   // stand next to it, so the other player's photo shows the chest
            for (var _i = 0; _i < 5; _i++) { mp_lab_chest_set(_c.cx, _c.cy, _i, _all[_i], 1); _n++; }
        }
        if _store == "bin" {
            var _bins = shipping_bins();
            for (var _b = 0; _b < _bins.count(); _b++) {
                var _bn = _bins.get(_b), _ni = GRID.try_node_index_for_cell(_bn.top_left_x, _bn.top_left_y);
                if _ni == undefined || GRID.node_parent[_ni] != _bn { continue; }
                obj_ari.x = _bn.top_left_x * 8 + 4; obj_ari.y = (_bn.top_left_y + 3) * 8;
                for (var _i = 0; _i < 5; _i++) { _bn.inventory.slot(_i).add(string_to_item_id(_all[_i]), 1); _n++; }
                break;
            }
        }
        var _bag = {};
        for (var _i = 0; _i < 5; _i++) { _bag[$ _all[_i]] = ARI.inventory.item_id_quantity(string_to_item_id(_all[_i])); }
        return { put: _n, bag: _bag };
    }
    if _op == "cook" {   // the cooking menu without a kitchen object, as the game's debug menu opens it
        var _m = spawn_crafting_menu(COOKING_UI_DATA, obj_ari.x, obj_ari.y, ObjectId.AdeptKitchen);
        _m.object_coordinates.x = obj_ari.x; _m.object_coordinates.y = obj_ari.y;
        return { cooking: true };
    }
    if _op == "recipe" {   // _arg = recipe item name: known? (unlock/created), scrolls in the bag
        var _id = string_to_item_id(_arg == "" ? "zz_mt_eintopf" : _arg);
        return { known: ari_has_recipe_anywhere(_id) == true, unlock: ARI.recipe_unlocks[_id] == true, created: ARI.recipes_created[_id] == true, scrolls: ARI.inventory.item_id_quantity(ItemId.RecipeScroll) };
    }
    if _op == "door" {   // put the player just under the house door (walk up to enter); "inside" = the door of the house to the outside
        if CURRENT_LOCATION_ID == string_to_location_id(MPL_HOUSE) { obj_ari.x = 7 * 16; obj_ari.y = 11 * 16 - 20; return [obj_ari.x, obj_ari.y]; }
        var _p = trellis_point_location_position(MP_EXT_AREA + "/mt_area_point").pos;
        obj_ari.x = _p.x; obj_ari.y = _p.y + MPL_DOOR_DY + 14;
        return [obj_ari.x, obj_ari.y];
    }
    if _op == "away" { T2R.write(mp_xl_shops()[$ _store].away, _arg == "on" || _arg == "1" || _arg == "true"); return mp_xl_state(_store); }
    if _op == "visit" { mp_xl_visit(_store); }
    if _op == "near" {   // _arg "dx,dy" = offset from the stand (default 0,20)
        var _o = _arg == "" ? [0, 20] : array_map(string_split(_arg, ","), function(_v) { return real(_v); });
        with obj_mp_xf_stand { if self[$ "store"] == _store { obj_ari.x = x + _o[0]; obj_ari.y = y + _o[1]; } }
        return [obj_ari.x, obj_ari.y];
    }
    if _op == "open" { mp_xl_open(_store); }
    var _m = ANCHOR.get_menu(Menu.Store);
    if _m == undefined { return { open: false }; }
    if _op == "close" { _m.close(); return { open: false }; }
    return { open: true, cats: _m.categories.count(), items: mp_xl_names(_m.categories) };
}

function mp_xl_lab_register() {
    mmapi_debug_register_fn("mp_xl_shop", mp_xl_shop, { description: "ext shops: open|close|status|visit|state|stock|recipe|stash|tp|cook|door|away|near (op, store zz_mt_kraemer|zz_mt_schmied, away on|off)" });
}
