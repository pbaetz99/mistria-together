global.mp_item_ctr    = 0;
global.mp_items_prev  = undefined;
global.mp_recv_pickup = {};
global.mp_picked_up   = {};
global.mp_my_pickups  = {};   // gid -> { items, t }: own recent pickups, for the double-pickup rule
#macro MP_PICKUP_RACE_MS 10000
global.mp_my_places   = [];   // { loc, di, x, y, oid, t }: furniture this player put down from the hand, for the double-place rule

function mp_local_pid() {
    return mp_client_id();
}

// From where the stack lies, not final_x: a rebound changes final_x after landing (obj_item.gml:235), and a world copy or a
// room start rebuilds the stack from x/y (mp_world_lost_items, restore_lost_items), so only x/y give both players one id.
function mp_item_gid(inst) {
    return string(CURRENT_LOCATION_ID) + "." + string(CURRENT_DYN_INDEX) + ":"
         + string(floor(inst.x)) + ":"
         + string(floor(inst.y)) + ":"
         + string(inst.items.count()) + ":"
         + (inst.items.count() > 0 ? string(inst.items.get(0).item_id) : "");
}

// Two stacks of the same item on one tile share a base; the #n suffix keeps them apart.
function mp_item_gid_base(g) {
    var h = string_pos("#", g);
    return h > 0 ? string_copy(g, 1, h - 1) : g;
}

function mp_serialize_obj_item(inst) {
    var out = [];
    for (var i = 0; i < inst.items.count(); i++) {
        array_push(out, inst.items.get(i).serialize());
    }
    return out;
}

function mp_scan_items() {
    if !instance_exists(obj_ari) { return; }

    var cur = {};
    var pid = mp_local_pid();

    var taken = {};
    with obj_item {
        if self[$ "mp_gid"] != undefined && is_string(self.mp_gid) { taken[$ self.mp_gid] = true; }
    }

    with obj_item {
        if self[$ "mp_gid"] == undefined && !self.move_x && !self.move_y { // a stack still flying gets its id where it lands
            var base = mp_item_gid(self);
            var n = 0;
            while (taken[$ base + "#" + string(n)] != undefined) { n++; }
            self.mp_gid = base + "#" + string(n);
            taken[$ self.mp_gid] = true;

            if global.mp_picked_up[$ self.mp_gid] != undefined {
                global.mp_picked_up[$ self.mp_gid] = undefined;
                instance_destroy(self);
            } else {
                var its = mp_serialize_obj_item(self);
                mp_emit_event({
                    k:   "isp",
                    g:   self.mp_gid,
                    x:   self.x,
                    y:   self.y,
                    its: its,
                });
                cur[$ self.mp_gid] = self.items;
            }
        } else if (is_string(self[$ "mp_gid"])) { // a stack still flying has no id yet
            cur[$ self.mp_gid] = self.items;
        }
    }

    if global.mp_items_prev != undefined {
        var pkeys = struct_get_names(global.mp_items_prev);
        for (var i = 0; i < array_length(pkeys); i++) {
            var g = pkeys[i];
            if cur[$ g] != undefined { continue; }

            if global.mp_recv_pickup[$ g] != undefined { continue; }
            if !mp_is_host() { global.mp_my_pickups[$ g] = { items: global.mp_items_prev[$ g], t: current_time() }; }
            mp_emit_event({ k: "ipk", g: g });
        }
    }

    global.mp_items_prev = cur;
    mp_items_prune_pickups();
}

// Forget own pickups older than the race window; only a fresh one can collide with the host's.
function mp_items_prune_pickups() {
    var ks = struct_get_names(global.mp_my_pickups);
    for (var i = 0; i < array_length(ks); i++) {
        var e = global.mp_my_pickups[$ ks[i]];
        if e == undefined || current_time() - e.t > MP_PICKUP_RACE_MS { struct_remove(global.mp_my_pickups, ks[i]); }
    }
}

function mp_items_reset_on_location_change() {
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
    global.mp_my_pickups  = {};
}

// Both players picked up the same stack before hearing of the other: the host keeps it,
// the joiner gives her copy back, so nothing is duplicated.
function mp_items_double_pickup(g) {
    var mine = global.mp_my_pickups[$ g];
    if mine == undefined { return; }
    global.mp_my_pickups[$ g] = undefined;
    if mp_is_host() || current_time() - mine.t > MP_PICKUP_RACE_MS { return; }
    var lst = mine.items;
    if lst == undefined || !is_struct(lst) { return; }
    for (var i = 0; i < lst.count(); i++) {
        var it = lst.get(i);
        // Coins never enter the inventory: picking one up adds its gold (use_item.gml:52).
        if it.auto_use { if it[$ "gold_to_gain"] != undefined { ARI.modify_gold(-it.gold_to_gain); } }
        else { ARI.inventory.remove(it.item_id, 1); }
    }
    show_debug_message("[MOMI-MP] host picked up the same stack; gave back " + string(lst.count()) + " item(s)");
}

// Furniture put down from the hand (furniture.place_guard, before the game writes it): kept a short while for mp_items_double_place.
function mp_items_note_place(_c) {
    if !instance_exists(obj_ari) || mp_is_host() || _c.grid != GRID || !_c.grid.is_setup || global.mp_chests_apply { return; } // loads and copies are no hand
    var _it = ARI.held_item();
    if _it == undefined || _it.prototype[$ "object"] != _c.proto.object_id { return; }
    array_push(global.mp_my_places, { loc: _c.grid.location_id, di: _c.grid.dyn_index, x: _c.x, y: _c.y, oid: _c.proto.object_id, t: current_time() });
    if array_length(global.mp_my_places) > 8 { array_delete(global.mp_my_places, 0, 1); }
}

// Both players put the same furniture on the same cell before hearing of the other: one stands, the host's. Like a double
// pickup, the joiner gets her piece back, so neither pays for a piece that is not there.
function mp_items_double_place(_g, _o, _have) {
    var _oid = is_string(_o[$ "object_id"]) ? try_string_to_object_id(_o.object_id) : undefined;
    if mp_is_host() || _oid == undefined || _oid != _have { return; }
    for (var i = array_length(global.mp_my_places) - 1; i >= 0; i--) { // newest first: the same cell can be in the list twice
        var p = global.mp_my_places[i];
        if p.loc != _g.location_id || p.di != _g.dyn_index || p.x != _o.top_left_x || p.y != _o.top_left_y || p.oid != _oid { continue; }
        array_delete(global.mp_my_places, i, 1);
        if current_time() - p.t > MP_PICKUP_RACE_MS { return; }
        var _ip = find_item_prototype(_oid);
        if _ip == undefined { return; }
        ARI.give_item(_ip.item_id, 1, false, false, false);
        show_debug_message("[MOMI-MP] host put the same furniture on the same cell; gave the piece back");
        return;
    }
}

// Both harvested the same crop before hearing of the other (lab 06.12.2026: one tomato with count 1 gave two). The host wins, as with a
// stack picked up twice: the host voids the partner's harvest drops it holds, its scan then sends their pickup and the partner's
// double-pickup rule (mp_items_double_pickup) takes her copy back. Only crops the scan removes; a regrowing crop changes its stage instead.
#macro MP_HARVEST_RACE_MS 3000
global.mp_harvest_cut  = {};  // host: own crop removals, "cx:cy" -> time
global.mp_harvest_drop = [];  // host: the partner's recent drops in this room, { g, x, y, id, t }

function mp_harvest_note(_p) {
    if !mp_is_host() || object_id_to_object_category(_p.oid) != ObjectCategory.Crop { return; }
    global.mp_harvest_cut[$ string(_p.cx) + ":" + string(_p.cy)] = current_time();
}

function mp_harvest_note_drop(_ev) {
    if !mp_is_host() || !is_array(_ev[$ "its"]) || array_length(_ev.its) == 0 { return; }
    var _l = global.mp_harvest_drop;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); }
    var _it = _ev.its[0];
    var _id = is_struct(_it) ? _it[$ "item_id"] : undefined; // LiveItem.serialize (LiveItem.gml:307)
    array_push(_l, { g: _ev.g, x: _ev.x, y: _ev.y, id: is_string(_id) ? _id : "", t: current_time() });
}

// The partner's "gone" for a crop that is already gone here: did we cut it ourselves just now?
function mp_harvest_race(_ev) {
    if !mp_is_host() || !is_real(_ev[$ "oid"]) || object_id_to_object_category(_ev.oid) != ObjectCategory.Crop { return; }
    var _k = string(_ev.cx) + ":" + string(_ev.cy);
    var _t = global.mp_harvest_cut[$ _k];
    if _t == undefined || current_time() - _t > MP_HARVEST_RACE_MS { return; }
    struct_remove(global.mp_harvest_cut, _k);
    var _h = NODE_PROTOTYPES[_ev.oid][$ "harvest"];
    if _h == undefined { return; }
    var _name = item_id_to_string(_h);
    var _l = global.mp_harvest_drop;
    var _n = 0;
    for (var _i = array_length(_l) - 1; _i >= 0; _i--) {
        var _d = _l[_i];
        if _d.id != _name || point_distance(_d.x, _d.y, _ev.cx * 8, _ev.cy * 8) > 48 { continue; }
        var _found = false;
        with obj_item { if self[$ "mp_gid"] == _d.g { instance_destroy(); _found = true; } }
        if _found || global.mp_recv_pickup[$ _d.g] != undefined {
            // Gone here (or she took it): her copy goes, or her double-pickup rule gives it back. Sent here, not by the scan,
            // which never saw a drop that came and went in one batch.
            if is_struct(global.mp_items_prev) { struct_remove(global.mp_items_prev, _d.g); }
            mp_emit_event({ k: "ipk", g: _d.g });
        } else {
            ARI.inventory.remove(_h, 1); // we took her drop already: our own harvest stays
        }
        _n++;
        array_delete(_l, _i, 1);
    }
    show_debug_message("[MOMI-MP] both harvested the crop at " + _k + "; voided " + string(_n) + " of the partner's drops");
}
