global.mp_item_ctr    = 0;
global.mp_items_prev  = undefined;
global.mp_recv_pickup = {};
global.mp_picked_up   = {};
global.mp_my_pickups  = {};   // gid -> { items, t }: own recent pickups, for the double-pickup rule
#macro MP_PICKUP_RACE_MS 10000

function mp_local_pid() {
    return mp_client_id();
}

function mp_item_gid(inst) {
    return string(CURRENT_LOCATION_ID) + ":"
         + string(floor(inst.final_x)) + ":"
         + string(floor(inst.final_y)) + ":"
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
        if self[$ "mp_gid"] == undefined {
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
                    x:   self.final_x,
                    y:   self.final_y,
                    its: its,
                });
                cur[$ self.mp_gid] = self.items;
            }
        } else if (is_string(self.mp_gid)) {
            cur[$ self.mp_gid] = self.items;
        }
    }

    if global.mp_items_prev != undefined {
        var pkeys = struct_get_names(global.mp_items_prev);
        for (var i = 0; i < array_length(pkeys); i++) {
            var g = pkeys[i];
            if cur[$ g] != undefined { continue; }

            if global.mp_recv_pickup[$ g] != undefined { continue; }
            global.mp_my_pickups[$ g] = { items: global.mp_items_prev[$ g], t: current_time() };
            mp_emit_event({ k: "ipk", g: g });
        }
    }

    global.mp_items_prev = cur;
}

function mp_items_reset_on_location_change() {
    global.mp_items_prev  = undefined;
    global.mp_recv_pickup = {};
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
    for (var i = 0; i < lst.count(); i++) { ARI.inventory.remove(lst.get(i).item_id, 1); }
    show_debug_message("[MOMI-MP] host picked up the same stack; gave back " + string(lst.count()) + " item(s)");
}
