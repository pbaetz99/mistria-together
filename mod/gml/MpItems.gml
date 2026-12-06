global.mp_item_ctr    = 0;
global.mp_items_prev  = undefined;
global.mp_recv_pickup = {};
global.mp_picked_up   = {};
global.mp_my_pickups  = {};   // gid -> { items, t }: own recent pickups, for the double-pickup rule
#macro MP_PICKUP_RACE_MS 10000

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
