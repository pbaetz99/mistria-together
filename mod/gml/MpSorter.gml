// Item sorter for chests (plans/prod1-sortierer-feste-szenen.md P1, S1-S5). Nothing here is multiplayer-only: Solo gets it too.
//  S1 Sort: the chest menu's own sort button (left ribbon) sorts by category, name, quality; bumper left / "[" presses it.
//  S2 Spread: every chest of this room that already holds an item takes the same item from the bag (the game's own stack button, once per chest).
//  S3 Label: a short name per chest, drawn over it while the mouse is on it (pad: the chest next to the player).
//  S4 Find: the chests of this room that hold an item glow for a few seconds.
//  S2-S4 are in one list ("Chest tools") behind the chest-icon button of the chest menu; bumper right / "]" opens it. The old icon
//  choice is the list's last entry. Only the game's own parts are used: ribbon buttons, MultipleChoicePopup, the text box, toasts.
// Co-op (S5): no new way to move items. Sorting and spreading change slots of the chest's inventory, and the grid scan sends every
// changed slot as "cslot" (MpMutations.gml), as for a hand move. What is new is only keeping the two players apart:
//  - "cuse": a player with a chest open claims it (on / off, repeated while open, a claim dies by itself). A claimed chest is never
//    sorted or spread into by the other, so no slot is written by both. Two sorts of one chest at the same moment cannot disagree
//    either: the order is total (mt_sorter_cmp), so both write the same slots.
//  - "cimap": what a chest icon sorts (sort chests, plans/sort-chest-5.5.md E2) travels as an event, sits in the world copy (cimap) and in the
//    sidecar (cimap); the host's map decides because only the host moves items.
//  - "clabel": a label travels as an event, sits in the world copy (clabels) and in the save's sidecar (modsave, clabels).
// Chest = player chest as mp_chests_is_chest decides (no shipping bin, turn-in box, fridge, stable store).

#macro MT_SORT_CLAIM_MS      15000  // a partner's "chest open" claim lives this long without a refresh
#macro MT_SORT_REFRESH_MS    5000   // how often our own claim is repeated while the chest is open
#macro MT_SORT_GLOW_MS       6000   // how long the chests found by the search glow
#macro MT_SORTBOX_WAIT_MS   15000  // joiner: her sort chest stays shut after closing until the host answers, the link drops, or this long
#macro MT_SORTBOX_GRACE_MS  1000   // ... and this long after the answer (the moved slots follow it by a tick or more)
#macro MT_KINDS_PAGE        6      // kinds per page of the "Icon sorts" popup
#macro MT_LABEL_MAX          20     // characters of a chest name
#macro MT_LABEL_BOX_PX       160    // width of the name box in UI pixels
#macro MT_LABEL_PAD_RANGE    24     // pad: a labelled chest this close to the player shows its name (px)
#macro MT_LABEL_DY           -6     // px above the chest's top edge

global.mt_labels       = {};        // chest key -> name
global.mt_labels_ident = undefined; // the save (Game.unique_identifier) the names belong to
global.mt_claims       = {};        // chest key -> time until which the partner has it open
global.mt_claim_mine   = undefined; // { n, loc, di, at }: the chest we told the partner about
global.mt_glow         = [];        // { n, until }: chests found by the search
global.mt_find_last    = "";        // the last search text, as the box's start text
global.mt_sorter_ok    = false;     // the text box was confirmed (not Esc, not a gamepad back)
global.mt_sortbox      = {};        // chest key -> "1": the sort chests (plans/sort-chest-5.5.md)
global.mt_sortbox_open = undefined; // { n, loc, di }: the sort chest whose menu is open now
global.mt_sortbox_wait = undefined; // joiner: { n, until }: her sort chest until the host's answer (no deposit into slots it is moving)
global.mt_sortbox_dgk = [];         // joiner: the digest keys (c:x:y:id) of those chests, for the partial repair (AP-51)
global.mt_sortbox_stale = {};       // joiner: chest key -> true: a sort chest whose answer was lost, shut until the next world copy (MpChests.gml)
global.mt_icon_map     = {};        // chest icon number -> kind ids the player changed (the rest is the default preset)
global.mt_icon_seen    = undefined; // { n, ic }: the open chest's icon as last told to the partner

// ---------------------------------------------------------------- pure (tests/gml/sorter.test.js)

// Order of two entries { use, name, q, n, id }: category (the game's ItemUse number, as the game's own sort), name (the game's
// comparison), best quality first, item id, bigger stack first. Empty slots (use undefined) last. A total order: two sorts of the
// same content end in the same slots wherever the stacks started.
function mt_sorter_cmp(_a, _b) {
    if (_a.use == undefined || _b.use == undefined) { return (_a.use == undefined) - (_b.use == undefined); }
    if (_a.use != _b.use) { return _a.use - _b.use; }
    var _c = string_alphanumeric_comparison(_a.name, _b.name);
    if (_c != 0) { return _c; }
    if (_a.q != _b.q) { return _b.q - _a.q; }
    if (_a.id != _b.id) { return _a.id - _b.id; }
    return _b.n - _a.n;
}

// One entry per slot, in slot order.
function mt_sorter_entries(_inv) {
    var _out = [];
    for (var _i = 0; _i < _inv.size(); _i++) {
        var _s = _inv.slot(_i);
        if (_s.count == 0 || _s.item == undefined) {
            array_push(_out, { item: undefined, n: 0, use: undefined, name: "", q: 0, id: 0 });
        } else {
            var _p = _s.item.prototype;
            array_push(_out, { item: _s.item, n: _s.count, use: _p.use ?? I32_MAX, name: _s.item.get_display_name(), q: _p.quality, id: _s.item.item_id });
        }
    }
    return _out;
}

// The entries in the new order (a new list).
function mt_sorter_order(_entries) {
    var _out = [];
    for (var _i = 0; _i < array_length(_entries); _i++) { array_push(_out, _entries[_i]); }
    array_sort(_out, mt_sorter_cmp);
    return _out;
}

// Writes the entries into the slots; the update counter is what an open menu redraws a slot by (InventorySubscriber).
function mt_sorter_apply(_inv, _entries) {
    for (var _i = 0; _i < _inv.size(); _i++) {
        var _s = _inv.slot(_i);
        _s.item = _entries[_i].item;
        _s.count = _entries[_i].n;
        _s.updates += 1;
    }
}

// The game's own stack button (StorageBanner.with_stack_button, StorageMenu.gml), pointed at one chest: every stack in _bag whose item
// the chest already holds goes in as far as there is room. Returns how many items moved.
function mt_sorter_spread_into(_bag, _chest) {
    var _moved = 0;
    for (var _i = 0; _i < _bag.size(); _i++) {
        var _slot = _bag.slot(_i);
        if (_slot.count == 0 || _slot.item == undefined || _chest.item_id_quantity(_slot.item.item_id) == 0) { continue; }
        var _n = min(_slot.count, _chest.room_for_item(_slot.item));
        if (_n <= 0) { continue; }
        var _left = _chest.add(_slot.item, _n);
        _slot.remove(_n - _left);
        _moved += _n - _left;
    }
    return _moved;
}

// Does any stack of _inv have _q (lower case) in its name?
function mt_sorter_has(_inv, _q) {
    for (var _i = 0; _i < _inv.size(); _i++) {
        var _s = _inv.slot(_i);
        if (_s.count > 0 && _s.item != undefined && string_pos(_q, string_lower(_s.item.get_display_name())) > 0) { return true; }
    }
    return false;
}

// A chest's place: room, building interior (the dynamic grid's index, "" outside), top-left cell.
function mt_sorter_key(_loc, _di, _tx, _ty) {
    return string(_loc) + "." + (is_real(_di) ? string(_di) : "") + ":" + string(_tx) + ":" + string(_ty);
}

function mt_sorter_busy(_claims, _key, _now) {
    var _t = _claims[$ _key];
    return is_real(_t) && _t > _now;
}

// The claims after a partner's "cuse" event (a new struct); expired ones drop out. Fields that are not numbers change nothing.
function mt_sorter_claims_apply(_claims, _ev, _now) {
    if (!is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) || !is_real(_ev[$ "loc"]) || (_ev[$ "on"] != true && _ev[$ "on"] != false)) { return _claims; }
    var _key = mt_sorter_key(_ev.loc, _ev[$ "di"], _ev.tx, _ev.ty);
    var _out = {};
    var _ks = struct_get_names(_claims);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_claims[$ _ks[_i]] > _now && _ks[_i] != _key) { _out[$ _ks[_i]] = _claims[$ _ks[_i]]; }
    }
    if (_ev.on) { _out[$ _key] = _now + MT_SORT_CLAIM_MS; }
    return _out;
}

// The labels with one changed (a new struct); an empty text removes the label.
function mt_sorter_labels_with(_labels, _key, _text) {
    var _out = {};
    var _ks = struct_get_names(_labels);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_ks[_i] != _key) { _out[$ _ks[_i]] = _labels[$ _ks[_i]]; }
    }
    if (_text != "") { _out[$ _key] = _text; }
    return _out;
}

// A character the toast font draws (allow list, as the chat's, lab 08.12.2026): ASCII, Latin-1, Latin Extended-A, dashes, quotes, euro.
function mt_sorter_char_ok(_c) {
    if (_c >= 32 && _c <= 126) { return true; }
    if (_c >= 160 && _c <= 383 && _c != 173) { return true; }
    if (_c >= 8208 && _c <= 8230) { return true; }
    return (_c == 8364);
}

// Why _s is not a name the box takes, "" when it is: "type", "empty", "long" or "char".
function mt_sorter_label_bad(_s, _max) {
    if (!is_string(_s)) { return "type"; }
    var _n = string_length(_s);
    if (_n > _max) { return "long"; }
    if (string_trim(_s) == "") { return "empty"; }
    if (string_pos("</", _s) > 0) { return "char"; } // the toast's text lookup turns any text with "</" into "MISSING" (lab 08.12.2026)
    for (var _i = 1; _i <= _n; _i++) {
        if (!mt_sorter_char_ok(ord(string_char_at(_s, _i)))) { return "char"; }
    }
    return "";
}

// Labels from a save or the host: only strings the name box would have taken.
function mt_sorter_labels_clean(_raw) {
    var _out = {};
    if (!is_struct(_raw)) { return _out; }
    var _ks = struct_get_names(_raw);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _t = _raw[$ _ks[_i]];
        if (is_string(_t) && mt_sorter_label_bad(_t, MT_LABEL_MAX) == "") { _out[$ _ks[_i]] = _t; }
    }
    return _out;
}

// ---------------------------------------------------------------- sort chest, pure (plans/sort-chest-5.5.md E1, E2)
// A marked chest sorts itself on closing: every stack goes to the chests that already hold that item (same room first, then the
// biggest stack), then to chests whose icon names its kind (E2, same room first). What no chest takes stays. Only the host moves.

// What a chest icon sorts: kinds (a kind is a few item tags of the game's fiddle items, checked against the item data), chosen per icon.
// The default preset covers every icon with a clear kind; the player changes it in the Chest tools list ("Icon sorts"). Seashell,
// Farming, Museum, Gift, Crown, the seasons, Coin, Magic, Mana, Stamina and Health have no clear kind and start empty.
function mt_sortbox_kind_defs() {
    return [
        { id: "crop", tags: ["crop"] }, { id: "flower", tags: ["flower"] }, { id: "fish", tags: ["fishable!wood"] }, { id: "bugs", tags: ["bugs"] },
        { id: "ore", tags: ["ore"] }, { id: "forage", tags: ["forageable"] }, { id: "food", tags: ["food"] }, { id: "feed", tags: ["animal_feed"] },
        { id: "monster", tags: ["monster_part"] }, { id: "smith", tags: ["blacksmithing", "ingot"] }, { id: "archaeo", tags: ["archaeology"] },
        { id: "coffee", tags: ["caffeine"] }, { id: "refined", tags: ["refined_material!wood"] }, { id: "mill", tags: ["milling"] },
        { id: "eggs", tags: ["egg", "feather"] }, { id: "milk", tags: ["milk"] }, { id: "music", tags: ["song_crystal"] }, { id: "gem", tags: ["gem!wood"] },
        { id: "essence", tags: ["essence_stone"] }, { id: "wood", tags: ["wood"] }, { id: "seeds", tags: ["seed"] }, { id: "furniture", tags: ["furniture"] },
        { id: "decor", tags: ["misc_decor", "farm_decor"] }, { id: "rugs", tags: ["small_rug", "medium_rug", "large_rug"] },
        { id: "flooring", tags: ["wood_flooring", "tile_flooring", "misc_flooring", "novelty_flooring", "carpet_flooring"] },
        { id: "wallpaper", tags: ["wallpaper"] }, { id: "lamps", tags: ["floor_lighting", "table_lighting", "wall_lighting"] }
    ];
}

// The default preset: icon -> kind ids.
function mt_sortbox_default_kinds(_icon) {
    switch (_icon) {
        case ChestIcon.Vegetable: case ChestIcon.Fruit: return ["crop"];
        case ChestIcon.Flower: return ["flower"];
        case ChestIcon.Fishing: return ["fish"];
        case ChestIcon.Insects: return ["bugs"];
        case ChestIcon.Mining: return ["ore"];
        case ChestIcon.Forage: return ["forage"];
        case ChestIcon.Hay: return ["feed"];
        case ChestIcon.Monster: return ["monster"];
        case ChestIcon.Blacksmithing: return ["smith"];
        case ChestIcon.Archaeology: return ["archaeo"];
        case ChestIcon.Chicken: return ["eggs"];
        case ChestIcon.Cow: return ["milk"];
        case ChestIcon.Food: return ["food"];
        case ChestIcon.Espresso: return ["coffee"];
        case ChestIcon.Refine: return ["refined"];
        case ChestIcon.Mill: return ["mill"];
        case ChestIcon.Music: return ["music"];
        case ChestIcon.Gem: return ["gem"];
        case ChestIcon.Essence: return ["essence"];
        case ChestIcon.Crafting: return ["wood"];
        case ChestIcon.Furniture: return ["furniture"];
        case ChestIcon.Decor: return ["decor"];
        case ChestIcon.Rugs: return ["rugs"];
        case ChestIcon.Flooring: return ["flooring"];
        case ChestIcon.Wallpaper: return ["wallpaper"];
        case ChestIcon.Lamp: return ["lamps"];
    }
    return [];
}

// The kind ids an icon sorts now: the player's choice (global.mt_icon_map: icon number -> kind ids), else the preset.
function mt_sortbox_kind_ids(_icon, _map) {
    if (!is_real(_icon)) { return []; }
    var _own = _map[$ string(_icon)];
    return is_array(_own) ? _own : mt_sortbox_default_kinds(_icon);
}

// The item tags an icon takes, [] for none or no icon.
function mt_sortbox_icon_tags(_icon) {
    var _ids = mt_sortbox_kind_ids(_icon, global.mt_icon_map);
    var _defs = mt_sortbox_kind_defs();
    var _out = [];
    for (var _i = 0; _i < array_length(_defs); _i++) {
        if (!array_contains(_ids, _defs[_i].id)) { continue; }
        for (var _t = 0; _t < array_length(_defs[_i].tags); _t++) { array_push(_out, _defs[_i].tags[_t]); }
    }
    return _out;
}

// Kind ids cleaned: known ids only, each once, in the order of the kind list.
function mt_sortbox_kinds_clean(_raw) {
    var _out = [];
    if (!is_array(_raw)) { return _out; }
    var _defs = mt_sortbox_kind_defs();
    for (var _i = 0; _i < array_length(_defs); _i++) {
        if (array_contains(_raw, _defs[_i].id)) { array_push(_out, _defs[_i].id); }
    }
    return _out;
}

// A copy of the map with _icon set to _ids; undefined (or the preset itself) removes the entry, so the map holds only changes.
function mt_sortbox_map_with(_map, _icon, _ids) {
    var _out = {};
    var _ks = struct_get_names(_map);
    for (var _i = 0; _i < array_length(_ks); _i++) { if (_ks[_i] != string(_icon)) { _out[$ _ks[_i]] = _map[$ _ks[_i]]; } }
    if (_ids == undefined) { return _out; }
    var _c = mt_sortbox_kinds_clean(_ids);
    var _d = mt_sortbox_default_kinds(_icon);
    var _same = array_length(_c) == array_length(_d);
    for (var _i = 0; _same && _i < array_length(_c); _i++) { _same = array_contains(_d, _c[_i]); }
    if (!_same) { _out[$ string(_icon)] = _c; }
    return _out;
}

// From a save, the host or an event: icon numbers in range with kind ids, nothing else.
function mt_sortbox_map_clean(_raw) {
    var _out = {};
    if (!is_struct(_raw)) { return _out; }
    var _ks = struct_get_names(_raw);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_ks[_i] == "" || string_length(_ks[_i]) > 3 || string_digits(_ks[_i]) != _ks[_i]) { continue; } // real() throws on other text
        var _n = real(_ks[_i]);
        if (is_array(_raw[$ _ks[_i]]) && _n == floor(_n) && _n >= 0 && _n < ChestIcon.LEN) { _out = mt_sortbox_map_with(_out, _n, _raw[$ _ks[_i]]); }
    }
    return _out;
}

// A tag "a!b" takes items tagged a unless they are also tagged b: wood carries fishable, gem and refined_material in the game's data.
function mt_sortbox_takes(_tags, _item) {
    for (var _i = 0; _i < array_length(_tags); _i++) {
        var _p = string_pos("!", _tags[_i]);
        var _tag = (_p > 0) ? string_copy(_tags[_i], 1, _p - 1) : _tags[_i];
        if (!_item.prototype.tags.contains(_tag)) { continue; }
        if (_p > 0 && _item.prototype.tags.contains(string_delete(_tags[_i], 1, _p))) { continue; }
        return true;
    }
    return false;
}

// Indices of _targets ({ inv, same, tags }) that take _item, best first.
function mt_sortbox_targets_for(_targets, _item) {
    var _hold = [];
    var _kind = [];
    for (var _i = 0; _i < array_length(_targets); _i++) {
        var _t = _targets[_i];
        var _q = _t.inv.item_id_quantity(_item.item_id);
        if (_q > 0) { array_push(_hold, { i: _i, same: _t.same, q: _q }); }
        else if (mt_sortbox_takes(_t.tags, _item)) { array_push(_kind, { i: _i, same: _t.same, q: 0, gen: array_contains(_t.tags, "furniture") }); }
    }
    var _cmp = function(_a, _b) {
        if (_a.same != _b.same) { return _a.same ? -1 : 1; }
        if (_a.q != _b.q) { return _b.q - _a.q; }
        return _a.i - _b.i;
    };
    array_sort(_hold, _cmp);
    // "all furniture" is the catch-all (wallpapers, rugs and lamps carry its tag too): a chest for the narrower kind wins
    array_sort(_kind, function(_a, _b) {
        if (_a.gen != _b.gen) { return _a.gen ? 1 : -1; }
        if (_a.same != _b.same) { return _a.same ? -1 : 1; }
        return _a.i - _b.i;
    });
    var _out = [];
    for (var _i = 0; _i < array_length(_hold); _i++) { array_push(_out, _hold[_i].i); }
    for (var _i = 0; _i < array_length(_kind); _i++) { array_push(_out, _kind[_i].i); }
    return _out;
}

// Moves the stacks of _src into _targets (the game's room_for_item / add / remove, as mt_sorter_spread_into). Returns
// { n: items moved, c: chests that took some, r: items left in _src }. A second run on the same data moves nothing.
function mt_sortbox_move(_src, _targets) {
    var _used = array_create(array_length(_targets), false);
    var _n = 0;
    var _r = 0;
    for (var _s = 0; _s < _src.size(); _s++) {
        var _slot = _src.slot(_s);
        if (_slot.count == 0 || _slot.item == undefined) { continue; }
        var _order = mt_sortbox_targets_for(_targets, _slot.item);
        for (var _k = 0; _k < array_length(_order) && _slot.count > 0; _k++) {
            var _inv = _targets[_order[_k]].inv;
            var _want = min(_slot.count, _inv.room_for_item(_slot.item));
            if (_want <= 0) { continue; }
            var _put = _want - _inv.add(_slot.item, _want);
            if (_put <= 0) { continue; }
            _slot.remove(_put);
            _n += _put;
            _used[_order[_k]] = true;
        }
        _r += _slot.count;
    }
    var _c = 0;
    for (var _i = 0; _i < array_length(_used); _i++) { if (_used[_i]) { _c += 1; } }
    return { n: _n, c: _c, r: _r };
}

// Marks from a save or the host: chest key -> "1" (the label helpers keep them, "" removes one).
function mt_sortbox_marks_clean(_raw) {
    var _out = {};
    if (!is_struct(_raw)) { return _out; }
    var _ks = struct_get_names(_raw);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_raw[$ _ks[_i]] == "1") { _out[$ _ks[_i]] = "1"; }
    }
    return _out;
}

// ---------------------------------------------------------------- game side

function mt_sorter_toast(_text) {
    if (ANCHOR.get_menu(Menu.InfoToasts) != undefined) { create_notification(ANCHOR.wrap_for_local(_text)); }
}

function mt_sorter_node_key(_n) {
    return mt_sorter_key(CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _n.top_left_x, _n.top_left_y);
}

function mt_sorter_node_busy(_n) {
    return mt_sorter_busy(global.mt_claims, mt_sorter_node_key(_n), current_time());
}

// The chests (nodes) of the room the player stands in.
function mt_sorter_room_chests() {
    var _out = [];
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i);
        if (!mp_chests_is_chest(_n.prototype)) { continue; }
        var _home = mp_node_home(_n);
        if (_home == undefined || _home.loc != CURRENT_LOCATION_ID || _home[$ "di"] != CURRENT_DYN_INDEX) { continue; }
        array_push(_out, _n);
    }
    return _out;
}

function mt_sorter_chest_toast_busy() {
    mt_sorter_toast(mt_tr("chest_busy", [mt_partner_name()]));
}

// What the chest scan has to find: slots changed in chests of any room (the mark crafting from chests sets, MpHooks.gml; Solo: no-op).
function mt_sorter_changed() {
    mp_hook_dirty("store");
}

// S1: the game's sort (it merges stacks), then our order.
function mt_sorter_sort(_inv) {
    _inv.sort();
    mt_sorter_apply(_inv, mt_sorter_order(mt_sorter_entries(_inv)));
}

function mt_sorter_tap_sort(_m) {
    if (mt_sorter_node_busy(_m.node)) { mt_sorter_chest_toast_busy(); return; }
    mt_sorter_sort(_m.left);
    mt_sorter_changed();
}

// S2
function mt_sorter_spread() {
    var _chests = mt_sorter_room_chests();
    var _used = 0;
    var _busy = 0;
    for (var _i = 0; _i < array_length(_chests); _i++) {
        if (mt_sorter_node_busy(_chests[_i])) { _busy += 1; continue; }
        if (mt_sorter_spread_into(ARI.inventory, _chests[_i].inventory) > 0) { _used += 1; }
    }
    if (_used > 0) { mt_sorter_changed(); }
    if (_used == 1) { mt_sorter_toast(mt_str("spread_one")); }
    else if (_used > 1) { mt_sorter_toast(mt_tr("spread_many", [_used])); }
    else if (_busy > 0) { mt_sorter_chest_toast_busy(); }
    else { mt_sorter_toast(mt_str("spread_none")); }
}

// The text box (as the chat box, MpChat.gml): only the confirm button sends, Esc and the pad's back button leave the old text.
function mt_sorter_ask(_title_key, _start, _done, _args) {
    var _p = mt_text_popup(_title_key, _start, mt_sorter_answer, [_done, _args], MT_LABEL_BOX_PX);
    global.mt_sorter_ok = (_p.buttons.count() == 0); // no button (Steam keyboard): closing it confirms
    if (!global.mt_sorter_ok) { _p.buttons.get(0).set_tap_callback(function(_m) { global.mt_sorter_ok = true; _m.close(); }, [_p]); }
}

function mt_sorter_answer(_text, _done, _args) {
    if (!global.mt_sorter_ok) { return; }
    global.mt_sorter_ok = false;
    _done(string_trim(string(_text)), _args);
}

// S3
function mt_sorter_ask_name(_m) {
    mt_sorter_ask("popup_label", global.mt_labels[$ mt_sorter_node_key(_m.node)] ?? "", mt_sorter_label_done, [_m.node]);
}

function mt_sorter_label_done(_text, _args) {
    if (_text != "" && mt_sorter_label_bad(_text, MT_LABEL_MAX) != "") { mt_sorter_toast(mt_str("label_bad")); return; }
    var _n = _args[0];
    global.mt_labels = mt_sorter_labels_with(global.mt_labels, mt_sorter_node_key(_n), _text);
    if (mt_role() != "off") { mp_emit_event({ k: "clabel", tx: _n.top_left_x, ty: _n.top_left_y, oid: _n.object_id, t: _text }); }
}

// A partner's "clabel" (mp_apply_one_event): checked again, the sender may be another build.
function mt_sorter_on_label(_ev) {
    if (!is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) || !is_real(_ev[$ "loc"]) || !is_string(_ev[$ "t"])) { return; }
    if (_ev.t != "" && mt_sorter_label_bad(_ev.t, MT_LABEL_MAX) != "") { return; }
    global.mt_labels = mt_sorter_labels_with(global.mt_labels, mt_sorter_key(_ev.loc, _ev[$ "di"], _ev.tx, _ev.ty), _ev.t);
}

// S4: the menu closes when something was found, so the glow is seen.
function mt_sorter_ask_find(_m) {
    mt_sorter_ask("popup_find", global.mt_find_last, mt_sorter_find_done, [_m]);
}

function mt_sorter_find_done(_text, _args) {
    global.mt_find_last = _text;
    var _q = string_lower(_text);
    if (_q == "") { return; }
    var _chests = mt_sorter_room_chests();
    var _hits = [];
    for (var _i = 0; _i < array_length(_chests); _i++) {
        if (mt_sorter_has(_chests[_i].inventory, _q)) { array_push(_hits, { n: _chests[_i], until: current_time() + MT_SORT_GLOW_MS }); }
    }
    mt_sorter_glow_end();
    global.mt_glow = _hits;
    if (array_length(_hits) == 0) { mt_sorter_toast(mt_str("find_none")); return; }
    mt_sorter_toast(array_length(_hits) == 1 ? mt_str("find_one") : mt_tr("find_many", [array_length(_hits)]));
    var _menu = _args[0];
    if (_menu != undefined && !_menu.close_requested) { _menu.close(); }
}

function mt_sorter_glow_end() {
    for (var _i = 0; _i < array_length(global.mt_glow); _i++) {
        var _r = global.mt_glow[_i].n[$ "renderer"];
        if (_r != undefined && instance_exists(_r)) { _r.image_blend = c_white; }
    }
    global.mt_glow = [];
}

// Every frame while a search glows: a slow pulse, then back to normal.
function mt_sorter_glow_tick() {
    if (array_length(global.mt_glow) == 0) { return; }
    var _now = current_time();
    var _on = (floor(_now / 350) % 2) == 0;
    var _live = false;
    for (var _i = 0; _i < array_length(global.mt_glow); _i++) {
        var _e = global.mt_glow[_i];
        var _r = _e.n[$ "renderer"];
        if (_r == undefined || !instance_exists(_r)) { continue; }
        if (_now < _e.until) { _live = true; _r.image_blend = _on ? make_color_rgb(255, 235, 120) : c_white; }
    }
    if (!_live) { mt_sorter_glow_end(); }
}

// The list behind the chest-icon button.
function mt_sorter_tap_tools(_m) {
    _m.drop_currently_held_item();
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("tools_title")));
    _mc.option(ANCHOR.wrap_for_local(mt_str("tool_spread")), mt_sorter_spread, []);
    _mc.option(ANCHOR.wrap_for_local(mt_str("tool_find")), mt_sorter_ask_find, [_m]);
    _mc.option(ANCHOR.wrap_for_local(mt_str("tool_name")), mt_sorter_ask_name, [_m]);
    var _sb = global.mt_sortbox[$ mt_sorter_node_key(_m.node)] == "1";
    _mc.option(ANCHOR.wrap_for_local(mt_str(_sb ? "tool_sortbox_off" : "tool_sortbox_on")), mt_sortbox_toggle, [_m]);
    _mc.option(ANCHOR.wrap_for_local(mt_str("tool_icon")), mt_sorter_tap_icon, [_m]);
    _mc.option(ANCHOR.wrap_for_local(mt_str("tool_kinds")), mt_sorter_tap_kinds, [_m]);
    _mc.option("misc_local/close", function() {}); // the game passes the callback on unchecked (Interact.gml:276): never undefined
}

function mt_sorter_tap_icon(_m) {
    _m.left_banner.spawn_icon_selection_popup();
}

// Every frame: a chest menu that was just built gets our buttons (the hook ui.menu_opened comes before the ribbons exist).
function mt_sorter_attach() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    if (_m == undefined || _m[$ "mt_sorter"] == true || _m[$ "left_menu"] == undefined) { return; }
    _m.mt_sorter = true;
    var _n = _m[$ "node"];
    var _b = _m[$ "left_banner"];
    if (_n == undefined || _b == undefined || !mp_chests_is_chest(_n.prototype)) { return; }
    var _sort = _b[$ "sort_icon"];
    var _icon = _b[$ "icon_button"];
    if (_sort != undefined) {
        _sort.set_tap_callback(mt_sorter_tap_sort, [_m], true);
        _sort.add_glyph(InputId.MenuTabLeft, undefined, true);
    }
    if (_icon != undefined) {
        _icon.set_tap_callback(mt_sorter_tap_tools, [_m], true);
        _icon.add_glyph(InputId.MenuTabRight, undefined, true);
    }
}

// S5: tell the partner which chest is open (and when it is not any more).
function mt_sorter_claim_ev(_c, _on) {
    var _ev = { k: "cuse", tx: _c.n.top_left_x, ty: _c.n.top_left_y, oid: _c.n.object_id, loc: _c.loc, on: _on };
    if (_c.di != undefined) { _ev.di = _c.di; }
    mp_emit_event(_ev);
}

function mt_sorter_claim_tick() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    var _n = (_m != undefined && !_m.close_requested && mt_role() != "off" && mp_partner_connected()) ? mp_chest_lock_menu_node(_m) : undefined;
    if (_n != undefined && !mp_chest_lock_kind(_n.prototype)) { _n = undefined; } // the shipping bin too (MpChests.gml chest lock)
    var _mine = global.mt_claim_mine;
    if (_mine != undefined && _mine.n != _n) {
        // Our last slot edits go out before the release: a hot tick takes chest signatures only every MP_GRID_HOT_SIG_FRAMES, so
        // the partner could open the chest on stale slots and overwrite ours (MpChests.gml chest lock).
        if (!mp_local_only() && CURRENT_LOCATION_ID != LocationId.Dungeon && CURRENT_LOCATION_ID == _mine.loc && CURRENT_DYN_INDEX == _mine.di) {
            try { mp_grid_flush(); } catch (_fe) { show_debug_message("[MT] chest flush failed: " + string(_fe)); } // the release must still go out
        }
        mt_sorter_claim_ev(_mine, false);
        global.mt_claim_mine = undefined;
        _mine = undefined;
    }
    if (_n == undefined) { return; }
    if (_mine == undefined || current_time() - _mine.at >= MT_SORT_REFRESH_MS) {
        global.mt_claim_mine = { n: _n, loc: CURRENT_LOCATION_ID, di: CURRENT_DYN_INDEX, at: current_time() };
        mt_sorter_claim_ev(global.mt_claim_mine, true);
    }
}

// S3 on screen: the name plate over the chest the mouse is on (pad: the nearest labelled chest at the player). The plate is the
// partner's name tag recipe (MpPresence.gml): Anchor text in world space on the toast box.
function mt_label_target() {
    if (struct_names_count(global.mt_labels) + struct_names_count(global.mt_sortbox) == 0 || !instance_exists(obj_ari) || GRID == undefined) { return undefined; }
    var _cx = mouse_x() div 8;
    var _cy = mouse_y() div 8;
    var _best = undefined;
    var _bd = 1000000;
    var _pad = (INPUT.active_input_type == InputType.Gamepad);
    var _r = _pad ? ceil(MT_LABEL_PAD_RANGE / 8) : 0;
    if (_pad) { _cx = obj_ari.x div 8; _cy = obj_ari.y div 8; }
    for (var _dx = -_r; _dx <= _r; _dx++) {
        for (var _dy = -_r; _dy <= _r; _dy++) {
            var _ni = GRID.try_node_index_for_cell(_cx + _dx, _cy + _dy);
            var _n = (_ni == undefined) ? undefined : GRID.node_parent[_ni];
            if (_n == undefined || _n[$ "inventory"] == undefined) { continue; }
            if (mt_label_name(_n) == undefined) { continue; }
            var _d = point_distance(obj_ari.x, obj_ari.y, _n.top_left_x * 8, _n.top_left_y * 8);
            if (_pad && _d > MT_LABEL_PAD_RANGE + 8) { continue; }
            if (_d < _bd) { _bd = _d; _best = _n; }
        }
    }
    return _best;
}

// The plate's text: the chest's own name, else "Sort chest" for a sort chest.
function mt_label_name(_n) {
    var _k = mt_sorter_node_key(_n);
    return global.mt_labels[$ _k] ?? ((global.mt_sortbox[$ _k] == "1") ? mt_str("sortbox_plate") : undefined);
}

function mt_label_tick() {
    var _id = mp_ich_save_ident();
    if (_id != global.mt_labels_ident) { // another save: the names of the old one must not follow (New Game fires no load)
        if (global.mt_labels_ident != undefined) { global.mt_labels = {}; global.mt_sortbox = {}; global.mt_icon_map = {}; }
        global.mt_labels_ident = _id;
    }
    var _rt = __mt_runtime();
    var _t  = _rt[$ "lbl"];
    if (_t != undefined && (_t.anchor != ANCHOR || _t.canvas.freed || _t.canvas.marked_for_death)) { _t = undefined; _rt.lbl = undefined; } // never free an old Anchor's node (Anchor.gml:1692)
    var _n = (ANCHOR.get_menu(Menu.Storage) == undefined && !has_flag(PAUSE_STATUS, PauseStatus.CUTSCENE)) ? mt_label_target() : undefined;
    if (_n == undefined) {
        if (_t != undefined && _t.on) { _t.canvas.disable(); _t.on = false; }
        return;
    }
    if (_t == undefined) {
        var _c = ANCHOR.canvas(ANCHOR.screen_canvas, 100, AnchorLayer.WorldSpace).set_align(Align.Center, Align.Middle).set_size_to_screen();
        var _plate = ANCHOR.nine_slice(_c).set_sprite(spr_ui_hud_quest_toast_box).set_align(Align.Center, Align.Middle);
        var _txt = ANCHOR.text(_plate).set_lut(COMMON_LUT).set_align(Align.Center, Align.Middle);
        _t = { anchor: ANCHOR, canvas: _c, plate: _plate, text: _txt, name: undefined, on: true };
        _rt.lbl = _t;
    }
    var _name = mt_label_name(_n);
    if (_t.name != _name) {
        _t.name = _name;
        _t.text.set_text(_name);
        draw_set_font(ANCHOR.get_text_font());
        _t.plate.set_size(string_width(_name) + 10, string_height(_name) + 6);
    }
    if (!_t.on) { _t.canvas.enable(); _t.on = true; }
    _t.plate.set_xy(
        floor(_n.top_left_x * 8 + 8 - CAMERA.cam_pos.x - CAMERA.view_width / 2),
        floor(_n.top_left_y * 8 + MT_LABEL_DY - CAMERA.cam_pos.y - CAMERA.view_height / 2));
}

// Called every frame from mt_frame (MpBoot.gml), Solo too, before the role check.
function mt_sorter_tick() {
    mt_sorter_attach();
    mt_sorter_claim_tick();
    try { mp_chest_lock_tick(); mp_chest_throw_tick(); } catch (_le) { show_debug_message("[MT] chest lock failed: " + string(_le)); } // MpChests.gml; must not stop the sort chest
    mt_sortbox_tick(); // after the claim: her "cuse" off goes out before her "csort"
    mt_sortbox_icon_tick();
    mt_sorter_glow_tick();
    mt_label_tick();
}

// ---------------------------------------------------------------- save, world copy, events

// The sidecar's part (MpMenu.gml mt_modsave_data / mt_modsave_load).
function mt_sorter_save() {
    return (struct_names_count(global.mt_labels) > 0) ? global.mt_labels : undefined;
}

function mt_sorter_load(_data) {
    global.mt_labels_ident = mp_ich_save_ident();
    global.mt_labels = mt_sorter_labels_clean(is_struct(_data) ? _data[$ "clabels"] : undefined);
    global.mt_sortbox = mt_sortbox_marks_clean(is_struct(_data) ? _data[$ "csbox"] : undefined);
    global.mt_icon_map = mt_sortbox_map_clean(is_struct(_data) ? _data[$ "cimap"] : undefined);
    global.mt_claims = {};
}

// World copy: the host's names replace ours, like her rooms (an older host sends none: ours stay).
function mt_sorter_snapshot_build(_snap) {
    _snap.clabels = global.mt_labels;
    _snap.csbox = global.mt_sortbox;
    _snap.cimap = global.mt_icon_map;
}

function mt_sorter_snapshot_apply(_snap) {
    if (is_struct(_snap[$ "clabels"])) { global.mt_labels = mt_sorter_labels_clean(_snap.clabels); }
    if (is_struct(_snap[$ "csbox"])) { global.mt_sortbox = mt_sortbox_marks_clean(_snap.csbox); }
    if (is_struct(_snap[$ "cimap"])) { global.mt_icon_map = mt_sortbox_map_clean(_snap.cimap); }
}

// ---------------------------------------------------------------- sort chest, game side (plans/sort-chest-5.5.md E1, E2)
// Co-op: only the host moves stacks. Her closing sends "csort" after her own slot events (mp_grid_flush), the host sorts and
// answers "csortr" for her toast; the slot changes reach her as "cslot" through the usual chest scans, in any room.

function mt_sortbox_toggle(_m) {
    var _n = _m.node;
    var _on = global.mt_sortbox[$ mt_sorter_node_key(_n)] != "1";
    global.mt_sortbox = mt_sorter_labels_with(global.mt_sortbox, mt_sorter_node_key(_n), _on ? "1" : "");
    if (mt_role() != "off") { mp_emit_event({ k: "csbox", tx: _n.top_left_x, ty: _n.top_left_y, oid: _n.object_id, on: _on }); }
    mt_sorter_toast(mt_str(_on ? "sortbox_on" : "sortbox_off"));
}

// A partner's "csbox" (mp_apply_one_event), checked again.
function mt_sortbox_on_mark(_ev) {
    if (!is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) || !is_real(_ev[$ "loc"]) || (_ev[$ "on"] != true && _ev[$ "on"] != false)) { return; }
    global.mt_sortbox = mt_sorter_labels_with(global.mt_sortbox, mt_sorter_key(_ev.loc, _ev[$ "di"], _ev.tx, _ev.ty), _ev.on ? "1" : "");
}

// The chest a menu has open now (a player chest, the menu not closing), else undefined.
function mt_sortbox_menu_node() {
    var _m = ANCHOR.get_menu(Menu.Storage);
    var _n = (_m != undefined && !_m.close_requested) ? _m[$ "node"] : undefined;
    return (_n != undefined && mp_chests_is_chest(_n.prototype)) ? _n : undefined;
}

// Every frame: a sort chest's menu that was open and is gone now sorts that chest.
function mt_sortbox_tick() {
    var _n = mt_sortbox_menu_node();
    var _w = global.mt_sortbox_wait;
    if (_w != undefined && (current_time() >= _w.until || mt_role() != "join" || !mp_partner_connected())) {
        if (!_w.ans) { // no answer: a late "csort" must not run on slots she edits from now on
            mt_sortbox_drop_queued();
            mt_sorter_toast(mt_str("sortbox_late"));
        }
        // the link is gone (also with the answer in): the host may have moved her items and the slots never come, only a world copy tells (MpChests.gml mp_chest_lock_frozen)
        if (mp_joiner_active() && !mp_partner_connected()) {
            global.mt_sortbox_stale[$ mt_sorter_key(_w.loc, _w.di, _w.n.top_left_x, _w.n.top_left_y)] = true;
            array_push(global.mt_sortbox_dgk, "c:" + string(_w.n.top_left_x) + ":" + string(_w.n.top_left_y) + ":" + string(_w.n[$ "object_id"])); // the digest's key (AP-51)
        }
        global.mt_sortbox_wait = undefined; _w = undefined;
    }
    if (_w != undefined && _n != undefined) { // any chest opened before the host's slots came: her deposit could meet the host's move in one slot
        ANCHOR.get_menu(Menu.Storage).close();
        mt_sorter_toast(mt_str("sortbox_wait"));
        return;
    }
    // the link is back but nothing asks for a copy (a stall, not a relay drop): a partial repair of those chests (AP-51: no full copy in the day),
    // the lost answer's chest opens with it (MpWorld.gml mp_world_apply_part)
    if (struct_names_count(global.mt_sortbox_stale) > 0 && mp_joiner_active() && mp_partner_connected() && !mp_world_apply_pending() && global.mp_dg.want == undefined) {
        mp_dg_ask_chests(global.mt_sortbox_dgk);
    }
    var _o = global.mt_sortbox_open;
    if (_o != undefined && _o.n != _n) {
        global.mt_sortbox_open = undefined;
        if (global.mt_sortbox[$ mt_sorter_key(_o.loc, _o.di, _o.n.top_left_x, _o.n.top_left_y)] == "1") { mt_sortbox_closed(_o); }
    }
    if (_n != undefined && global.mt_sortbox_open == undefined && global.mt_sortbox[$ mt_sorter_node_key(_n)] == "1") {
        global.mt_sortbox_open = { n: _n, loc: CURRENT_LOCATION_ID, di: CURRENT_DYN_INDEX };
    }
}

function mt_sortbox_closed(_o) {
    if (mt_role() == "join") {
        if (!mp_partner_connected()) { mt_sorter_toast(mt_str("sortbox_late")); return; } // nobody to move her items: they stay
        mp_grid_flush(); // her own slot events first: the host must have her items before it sorts
        var _ev = { k: "csort", tx: _o.n.top_left_x, ty: _o.n.top_left_y, oid: _o.n.object_id, loc: _o.loc, ce: mt_cl_tok() };
        if (_o.di != undefined) { _ev.di = _o.di; }
        mp_emit_event(_ev);
        global.mt_sortbox_wait = { n: _o.n, loc: _o.loc, di: _o.di, until: current_time() + MT_SORTBOX_WAIT_MS, ans: false };
        return;
    }
    mt_sortbox_toast(mt_sortbox_run(_o.n, _o.loc, _o.di));
}

// Her still unsent "csort" events leave the event list (they would run on a state she has changed since).
function mt_sortbox_drop_queued() {
    var _keep = [];
    for (var _i = 0; _i < array_length(global.mp_ev_queue); _i++) {
        var _e = global.mp_ev_queue[_i];
        if (_e[$ "k"] != "csort") { array_push(_keep, _e); }
    }
    global.mp_ev_queue = _keep;
}

// The host (or Solo) sorts _src, a sort chest at _loc/_di. A chest the partner (claim) or this player (open menu) has open is no target;
// the sort chest itself open there: nothing moves (busy).
function mt_sortbox_run(_src, _loc, _di) {
    var _mine = mt_sortbox_menu_node();
    var _now = current_time();
    if (_mine == _src || mt_sorter_busy(global.mt_claims, mt_sorter_key(_loc, _di, _src.top_left_x, _src.top_left_y), _now)) {
        return { n: 0, c: 0, r: 0, b: 0, busy: true };
    }
    var _targets = [];
    var _b = 0;
    for (var _i = 0; _i < STORAGE_NODES.count(); _i++) {
        var _n = STORAGE_NODES.get(_i);
        if (_n == _src || !mp_chests_is_chest(_n.prototype)) { continue; }
        var _home = mp_node_home(_n);
        if (_home == undefined) { continue; }
        var _k = mt_sorter_key(_home.loc, _home[$ "di"], _n.top_left_x, _n.top_left_y);
        if (global.mt_sortbox[$ _k] == "1") { continue; } // sort chests do not feed each other
        if (_n == _mine || mt_sorter_busy(global.mt_claims, _k, _now)) { _b += 1; continue; }
        array_push(_targets, { inv: _n.inventory, same: _home.loc == _loc && _home[$ "di"] == _di, tags: mt_sortbox_icon_tags(_n[$ "chest_icon"]) });
    }
    var _r = mt_sortbox_move(_src.inventory, _targets);
    if (_r.n > 0) { mt_sorter_changed(); }
    return { n: _r.n, c: _r.c, r: _r.r, b: _b, busy: false };
}

// One toast for a result (own run or the host's "csortr"); an empty sort chest says nothing.
function mt_sortbox_toast(_r) {
    if (_r[$ "bad"] == true) { mt_sorter_toast(mt_str("sortbox_gone")); return; }
    if (_r[$ "slp"] == true) { mt_sorter_toast(mt_tr("sortbox_asleep", [mt_partner_name()])); return; }
    if (_r.busy) { mt_sorter_chest_toast_busy(); return; }
    if (_r.n == 0 && _r.r == 0) { return; }
    var _n = mt_sortbox_items(_r.n);
    var _rest = mt_sortbox_items(_r.r);
    if (_r.r > 0 && _r.b > 0) { mt_sorter_toast(mt_tr("sortbox_busy", [mt_partner_name(), _rest])); return; }
    if (_r.n == 0) { mt_sorter_toast(mt_str("sortbox_none")); return; }
    if (_r.r > 0) { mt_sorter_toast(mt_tr("sortbox_rest", [_n, _rest])); return; }
    mt_sorter_toast(_r.c == 1 ? mt_tr("sortbox_one", [_n]) : mt_tr("sortbox_done", [_n, _r.c]));
}

function mt_sortbox_items(_k) {
    return (_k == 1) ? mt_str("items_one") : mt_tr("items_many", [_k]);
}

// Host: her "csort" (mp_apply_event, _grid is the sort chest's room). Checked again: the chest must be there and marked.
function mt_sortbox_on_request(_grid, _ev) {
    if (!mp_is_host()) { return; }
    var _bad = { k: "csortr", n: 0, c: 0, r: 0, b: 0, busy: false, bad: true, ce: _ev[$ "ce"] }; // she waits for an answer: a refusal comes at once
    if (!is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"]) || !is_real(_ev[$ "loc"])) { mp_emit_event(_bad); return; }
    var _ni = _grid.try_node_index_for_cell(_ev.tx, _ev.ty);
    var _n = (_ni == undefined) ? undefined : _grid.node_parent[_ni];
    if (_n == undefined || _n.object_id != _ev[$ "oid"] || _n[$ "inventory"] == undefined || !mp_chests_is_chest(_n.prototype)) { mp_emit_event(_bad); return; }
    var _di = is_nullish(_ev[$ "di"]) ? undefined : _ev.di;
    if (global.mt_sortbox[$ mt_sorter_key(_ev.loc, _di, _ev.tx, _ev.ty)] != "1") { mp_emit_event(_bad); return; }
    if (mp_local_only()) { // asleep: no chest scan runs, the moved slots would reach her late or never (the day change re-baselines them)
        mp_emit_event({ k: "csortr", n: 0, c: 0, r: 0, b: 0, busy: true, slp: true, ce: _ev[$ "ce"] });
        return;
    }
    var _r = mt_sortbox_run(_n, _ev.loc, _di);
    show_debug_message("[MT] sort chest for the partner: " + string(_r.n) + " moved, " + string(_r.r) + " left, busy " + string(_r.busy));
    mp_emit_event({ k: "csortr", n: _r.n, c: _r.c, r: _r.r, b: _r.b, busy: _r.busy, ce: _ev[$ "ce"] });
}

// Joiner: the host's answer; one to a "csort" of an earlier claim epoch is ignored (MpClaims.gml).
function mt_sortbox_on_result(_ev) {
    if (mp_is_host() || !mt_cl_answer_ok(_ev, mt_cl_tok()) || !is_real(_ev[$ "n"]) || !is_real(_ev[$ "c"]) || !is_real(_ev[$ "r"]) || !is_real(_ev[$ "b"]) || (_ev[$ "busy"] != true && _ev[$ "busy"] != false)) { return; }
    var _w = global.mt_sortbox_wait;
    if (_w != undefined) { _w.ans = true; _w.until = min(_w.until, current_time() + MT_SORTBOX_GRACE_MS); } // the slots follow this answer
    mt_sortbox_toast(_ev);
}

// E2: the icon a player picks for the open chest goes to the partner (the host sorts by it); the world copy carries it already.
function mt_sortbox_icon_tick() {
    var _n = (mt_role() != "off") ? mt_sortbox_menu_node() : undefined;
    if (_n == undefined) { global.mt_icon_seen = undefined; return; }
    var _seen = global.mt_icon_seen;
    var _ic = _n[$ "chest_icon"];
    if (_seen == undefined || _seen.n != _n) { global.mt_icon_seen = { n: _n, ic: _ic }; return; }
    if (_seen.ic == _ic) { return; }
    _seen.ic = _ic;
    mp_emit_event({ k: "cicon", tx: _n.top_left_x, ty: _n.top_left_y, oid: _n.object_id, ic: _ic ?? -1 });
}

// A partner's "cicon" (mp_apply_event): -1 is no icon.
function mt_sortbox_on_icon(_grid, _ev) {
    var _ic = _ev[$ "ic"];
    if (!is_real(_ic) || _ic != floor(_ic) || _ic < -1 || _ic >= ChestIcon.LEN || !is_real(_ev[$ "tx"]) || !is_real(_ev[$ "ty"])) { return; }
    var _ni = _grid.try_node_index_for_cell(_ev.tx, _ev.ty);
    var _n = (_ni == undefined) ? undefined : _grid.node_parent[_ni];
    if (_n == undefined || _n.object_id != _ev[$ "oid"] || !mp_chests_is_chest(_n.prototype)) { return; }
    _n.chest_icon = (_ic < 0) ? undefined : _ic;
    if (global.mt_icon_seen != undefined && global.mt_icon_seen.n == _n) { global.mt_icon_seen.ic = _n.chest_icon; } // no echo back
}

// "Icon sorts": the kinds of the open chest's icon. A change goes to the partner as "cimap" (ids -1: back to the preset); the host's map decides.
function mt_sorter_tap_kinds(_m) {
    _m.drop_currently_held_item();
    mt_sorter_kinds_popup(_m, 0);
}

// The game's popup has no scrolling (the list would leave the screen): MT_KINDS_PAGE kinds per page, "More" turns the page.
function mt_sorter_kinds_popup(_m, _page) {
    var _ic = _m.node[$ "chest_icon"];
    if (_ic == undefined) { mt_sorter_toast(mt_str("kinds_no_icon")); return; }
    var _ids = mt_sortbox_kind_ids(_ic, global.mt_icon_map);
    var _defs = mt_sortbox_kind_defs();
    var _pages = ceil(array_length(_defs) / MT_KINDS_PAGE);
    _page = _page mod _pages;
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("kinds_title")));
    for (var _i = _page * MT_KINDS_PAGE; _i < min(array_length(_defs), (_page + 1) * MT_KINDS_PAGE); _i++) {
        var _on = array_contains(_ids, _defs[_i].id);
        _mc.option(ANCHOR.wrap_for_local(mt_str(_on ? "kind_on" : "kind_off") + mt_str("kind_" + _defs[_i].id)), mt_sorter_kind_toggle, [_m, _ic, _defs[_i].id, _page]);
    }
    _mc.option(ANCHOR.wrap_for_local(mt_tr("kinds_more", [_page + 1, _pages])), mt_sorter_kinds_popup, [_m, _page + 1]);
    _mc.option(ANCHOR.wrap_for_local(mt_str("kinds_default")), mt_sorter_kinds_reset, [_m, _ic, _page]);
    _mc.option("misc_local/close", function() {});
}

function mt_sorter_kind_toggle(_m, _ic, _id, _page) {
    var _ids = mt_sortbox_kind_ids(_ic, global.mt_icon_map);
    var _next = [];
    for (var _i = 0; _i < array_length(_ids); _i++) { if (_ids[_i] != _id) { array_push(_next, _ids[_i]); } }
    if (!array_contains(_ids, _id)) { array_push(_next, _id); }
    mt_sortbox_map_set(_ic, _next);
    mt_sorter_kinds_popup(_m, _page);
}

function mt_sorter_kinds_reset(_m, _ic, _page) {
    mt_sortbox_map_set(_ic, undefined);
    mt_sorter_kinds_popup(_m, _page);
}

function mt_sortbox_map_set(_ic, _ids) {
    global.mt_icon_map = mt_sortbox_map_with(global.mt_icon_map, _ic, _ids);
    var _own = global.mt_icon_map[$ string(_ic)];
    if (mt_role() != "off") { mp_emit_event({ k: "cimap", ic: _ic, kd: is_array(_own) ? _own : -1 }); }
}

// A partner's "cimap" (mp_apply_one_event), checked again: -1 is the preset.
function mt_sortbox_on_map(_ev) {
    var _ic = _ev[$ "ic"];
    if (!is_real(_ic) || _ic != floor(_ic) || _ic < 0 || _ic >= ChestIcon.LEN) { return; }
    var _kd = _ev[$ "kd"];
    if (!is_array(_kd) && _kd != -1) { return; }
    global.mt_icon_map = mt_sortbox_map_with(global.mt_icon_map, _ic, is_array(_kd) ? _kd : undefined);
}

// A chest left this cell (picked up or broken, found by our grid scan, MpMutations.gml): its sort mark and its name go with it, here and
// at the partner's, so a new chest placed there later starts plain (user 12.12.2026). _key is the scan's "tx:ty:oid".
function mt_sorter_cell_gone(_key) {
    var _p = string_split(_key, ":");
    if (array_length(_p) < 2) { return; }
    var _tx = real(_p[0]), _ty = real(_p[1]), _oid = (array_length(_p) > 2) ? real(_p[2]) : 0;
    var _k = mt_sorter_key(CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _tx, _ty);
    if (global.mt_sortbox[$ _k] == "1") {
        global.mt_sortbox = mt_sorter_labels_with(global.mt_sortbox, _k, "");
        if (mt_role() != "off") { mp_emit_event({ k: "csbox", tx: _tx, ty: _ty, oid: _oid, on: false }); }
    }
    if (global.mt_labels[$ _k] != undefined) {
        global.mt_labels = mt_sorter_labels_with(global.mt_labels, _k, "");
        if (mt_role() != "off") { mp_emit_event({ k: "clabel", tx: _tx, ty: _ty, oid: _oid, t: "" }); }
    }
}
