// The shops of the package (kit table fiddle/mt_ext/laeden.toml); the stock itself is the game's store format (fiddle/stores.toml, fiddle/items/...).
//   table   standard = the shop a stand opens when it is not told which; one key per shop (= the store id of stores.toml): punkt (trellis point of the stand), ort (location,
//           default: home of paket.toml), von / bis (opening hours, whole game hours, bis inclusive), abwesend (world fact: true while the merchant is not there).
// A stand (obj_mp_xf_stand) opens its shop only in the shop's hours and while the merchant is there. Both clocks and the world fact are
// shared, so both players see the same state. Merchant presence = the world fact "abwesend" (false/unset = there); a figure's talk rule can write it.
#macro obj_mp_xf_stand object("obj_mp_xf_stand")

// The shops of the table: store id -> {from, to, away, pt, ort}. Hours follow the game's in_time_range: from..to inclusive, whole hours.
function mp_xl_shops() {
    static _s = undefined;
    if _s != undefined { return _s; }
    var _t = mp_ext_tab("laeden");
    if _t == undefined { return {}; }
    var _o = {}, _n = struct_get_names(_t);
    for (var _i = 0; _i < array_length(_n); _i++) {
        var _d = _t[$ _n[_i]];
        if !is_struct(_d) { continue; }
        var _from = _d[$ "von"] ?? 0, _to = _d[$ "bis"] ?? 24;
        if !is_real(_from) || !is_real(_to) { mp_ext_log("shop " + _n[_i] + ": von/bis must be numbers, using 0 and 24"); if !is_real(_from) { _from = 0; } if !is_real(_to) { _to = 24; } }
        _o[$ _n[_i]] = { from: _from, to: _to, away: string(_d[$ "abwesend"] ?? ""), pt: string(_d[$ "punkt"] ?? ""), ort: string(_d[$ "ort"] ?? mp_ext_home()) };
    }
    _s = _o;
    return _o;
}

function mp_xl_default() {
    var _t = mp_ext_tab("laeden"), _n = struct_get_names(mp_xl_shops());
    return string(_t[$ "standard"] ?? (array_length(_n) > 0 ? _n[0] : ""));
}

// "open" | "early" | "late" | "away" (away wins: nobody is there at any hour).
function mp_xl_state(_store) {
    var _d = mp_xl_shops()[$ _store];
    if _d == undefined { return "open"; }
    if _d.away != "" && T2R.read(_d.away) == true { return "away"; }
    if CLOCK.time < hours(_d.from) { return "early"; }
    if CLOCK.time > hours(_d.to) { return "late"; }
    return "open";
}

function mp_xl_hour_text(_h) { return string(_h mod 12 == 0 ? 12 : _h mod 12) + (_h < 12 ? " AM" : " PM"); }

function mp_xl_closed_text(_store, _state) {
    var _from = mp_xl_hour_text(mp_xl_shops()[$ _store].from);
    return _state == "away" ? mt_str("xl_away") : mt_tr(_state == "early" ? "xl_early" : "xl_late", [_from]);
}

function mp_xl_open(_store = mp_xl_default()) { ANCHOR.spawn_menu(Menu.Store, string_to_store(_store)); }

// Interact on a stand: the shop when it is open, else a toast that says why not.
function mp_xl_visit(_store) {
    try {
        var _st = mp_xl_state(_store);
        if _st == "open" { mp_xl_open(_store); return; }
        create_notification(ANCHOR.wrap_for_local(mp_xl_closed_text(_store, _st)), 240);
    } catch (_e) { mp_ext_bad_note("shop " + string(_store), _e); }
}

// The stands live in their shop's location only (the house door is a door of fiddle/mt_ext/tueren.toml, MpExtTueren.gml). Instances go with the room
// and a room can restart without game.room_changed (a new day synced from the host reloads the area under the joiner), so mt_frame polls this instead of waiting for an event.
function mp_xl_pt(_shop) { var _d = mp_xl_shops()[$ _shop]; return trellis_point_location_position(_d.ort + "/" + _d.pt).pos; }

function mp_xl_tick() {
    static _f = 0;
    if !instance_exists(obj_ari) || !mp_ext_on() { return; }
    try {
        if ++_f % 30 != 0 { return; }
        var _names = struct_get_names(mp_xl_shops());
        for (var _i = 0; _i < array_length(_names); _i++) {
            var _store = _names[_i], _have = false;
            if string_to_location_id(mp_xl_shops()[$ _store].ort) != CURRENT_LOCATION_ID { continue; }
            with obj_mp_xf_stand { if self[$ "store"] == _store { _have = true; } }
            if !_have { var _sp = mp_xl_pt(_store); instance_create_layer(_sp.x, _sp.y, "Instances", obj_mp_xf_stand, { store: _store }); }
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
function mp_xl_shop(_op = "open", _store = mp_xl_default(), _arg = "") {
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
    if _op == "door" { return mp_extt_to(_store == mp_xl_default() ? "haus" : _store, 0, 14); }   // under a door of the table (default: the house door; arg = door id)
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
