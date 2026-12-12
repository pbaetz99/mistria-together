global.mp_item_ctr    = 0;
global.mp_items_prev  = undefined;
global.mp_recv_pickup = {};
global.mp_picked_up   = {};
global.mp_my_pickups  = {};   // gid -> { items, t }: own recent pickups, for the double-pickup rule
#macro MP_PICKUP_RACE_MS 10000
#macro MP_CRAFT_SLOT_MS 3000 // a craft's payment and the scan that sees the chest slot change lie this close
global.mp_my_places   = [];   // { loc, di, x, y, oid, t }: furniture this player put down from the hand, for the double-place rule
global.mp_pick_ask    = {};   // joiner: gid -> time she asked the host for that stack (mp_item_chase)
global.mp_pick_ok     = {};   // joiner: gid -> true once the host said the stack is hers
global.mp_items_taken = {};   // host: gid -> { w, t }: who took that stack lately, "h" the host, "j" the joiner (mp_items_pick_request)
#macro MP_PICK_ASK_MS 3000    // no answer for this long (a torn write, a reconnect): she asks again

function mp_local_pid() {
    return mp_client_id();
}

// From where the stack lies, not final_x: a rebound changes final_x after landing (obj_item.gml:235), and a world copy or a
// room start rebuilds the stack from x/y (mp_world_lost_items, restore_lost_items), so only x/y give both players one id.
// _fly: a stack still in the air, from where it will land (final_x is floored in setup and x ends on it, obj_item.gml).
function mp_item_gid(inst, _fly = false) {
    return string(CURRENT_LOCATION_ID) + "." + string(CURRENT_DYN_INDEX) + ":"
         + string(floor(_fly ? inst.final_x : inst.x)) + ":"
         + string(floor(_fly ? inst.final_y : inst.y)) + ":"
         + string(inst.items.count()) + ":"
         + (inst.items.count() > 0 ? string(inst.items.get(0).item_id) : "");
}

// The id of a stored ground entry: on the entry (a replayed isp) or on its item list, which the game keeps when it stores
// and restores the stack (Items.gml:687-707), so the id survives a room change where the entry itself is rebuilt.
function mp_lost_gid(e) {
    return e[$ "mp_gid"] ?? e.items[$ "mp_gid"];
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
        if (self.items[$ "mp_private"] ?? false) { self.mp_private = true; } // a private stack the game stored and restored (quest loot)
        // A stack rebuilt from the host's world copy or from her own replayed event keeps the id it came with: it is no new drop.
        if self[$ "mp_gid"] == undefined && is_string(self.items[$ "mp_gid"]) {
            self.mp_gid = self.items.mp_gid;
            // Appears mid-stay with an old id (a demolished building returns its stacks, obj_farm_plate.gml:170-176): the partner never saw it here.
            // A scene's stored stacks are in cur every scan (below), so prev knows their ids even when the scene began before the first scan here; after a room change prev is reset: no event then.
            if global.mp_items_prev != undefined && global.mp_items_prev[$ self.mp_gid] == undefined {
                mp_emit_event({ k: "isp", g: self.mp_gid, x: self.x, y: self.y, its: mp_serialize_obj_item(self) });
            }
        }
        if self[$ "mp_gid"] != undefined && is_string(self.mp_gid) { taken[$ self.mp_gid] = true; mp_item_gate(self); }
    }

    with obj_item {
        var _fly = self.move_x || self.move_y;
        // A stack in the air (thrown, dropped) gets the id of where it lands and goes to the partner at once, not after its flight
        // (lab 12.12.2026: seen 1.3 to 1.6 s after the throw, 1 s of it the flight). One pulled to a player waits: its target moves.
        if self[$ "mp_gid"] == undefined && !(self[$ "mp_private"] ?? false) && (!_fly || (self.chase_player_counter == 0 && self.kill_timer == -1)) {
            var base = mp_item_gid(self, _fly);
            var n = 0;
            while (taken[$ base + "#" + string(n)] != undefined) { n++; }
            self.mp_gid = base + "#" + string(n);
            self.items.mp_gid = self.mp_gid; // a copy of the world taken while the host is elsewhere still carries it
            taken[$ self.mp_gid] = true;
            self.mp_land = _fly ? [floor(self.final_x), floor(self.final_y)] : undefined;
            mp_item_gate(self);
            mp_items_new_stack(self.mp_gid);

            if global.mp_picked_up[$ self.mp_gid] != undefined {
                global.mp_picked_up[$ self.mp_gid] = undefined;
                instance_destroy(self);
            } else {
                var its = mp_serialize_obj_item(self);
                mp_emit_event({
                    k:   "isp",
                    g:   self.mp_gid,
                    x:   _fly ? self.final_x : self.x,
                    y:   _fly ? self.final_y : self.y,
                    its: its,
                });
                cur[$ self.mp_gid] = self.items;
            }
        } else if (is_string(self[$ "mp_gid"])) {
            var _land = self[$ "mp_land"];
            if _land != undefined && !_fly && (floor(self.x) != _land[0] || floor(self.y) != _land[1]) {
                // It bounced off something on the way: gone from where the partner has it, the next scan sends it where it lies.
                mp_emit_event({ k: "ipk", g: self.mp_gid });
                global.mp_recv_pickup[$ self.mp_gid] = true;
                self.mp_gid = undefined;
                self.items.mp_gid = undefined;
                self.mp_land = undefined;
            } else {
                if !_fly { self.mp_land = undefined; }
                cur[$ self.mp_gid] = self.items;
            }
        }
    }

    // Stacks a scene put away on this room's ground are known, neither new nor picked up (also when the scene began before the first scan here).
    for (var _si = 0; _si < GRID.lost_items.count(); _si++) {
        var _se = GRID.lost_items.get(_si), _sg = mp_lost_gid(_se);
        if is_string(_sg) && cur[$ _sg] == undefined { cur[$ _sg] = _se.items; }
    }

    if global.mp_items_prev != undefined {
        var pkeys = struct_get_names(global.mp_items_prev);
        for (var i = 0; i < array_length(pkeys); i++) {
            var g = pkeys[i];
            if cur[$ g] != undefined { continue; }
            struct_remove(global.mp_pick_ok, g); // the id is free for a new stack on this spot
            struct_remove(global.mp_pick_ask, g);
            if global.mp_recv_pickup[$ g] != undefined { continue; }
            if !mp_is_host() { global.mp_my_pickups[$ g] = { items: global.mp_items_prev[$ g], t: current_time() }; }
            else { global.mp_items_taken[$ g] = { w: "h", t: current_time() }; }
            mp_emit_event({ k: "ipk", g: g });
        }
    }

    global.mp_items_prev = cur;
    mp_items_prune_pickups();
    mp_items_prune_taken();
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
    global.mp_pick_ask    = {};
    global.mp_pick_ok     = {};
}

// Joiner: a stack the host also has is hers only once the host says so, so one player gets it, nobody twice and nobody none
// (lab 12.12.2026). The game's magnet (obj_ari player_collect_items) calls chase_player every frame she is near; it waits here.
function mp_item_gate(_inst) {
    if _inst[$ "mp_chase0"] != undefined { return; }
    _inst.mp_chase0 = _inst.chase_player;
    _inst.chase_player = method(_inst, mp_item_chase);
}

function mp_item_chase() {
    var _g = self[$ "mp_gid"];
    if !is_string(_g) || mt_role() != "join" || !mp_partner_connected() || global.mp_pick_ok[$ _g] == true { self.mp_chase0(); return; }
    var _a = global.mp_pick_ask[$ _g];
    if _a != undefined && current_time() - _a < MP_PICK_ASK_MS { return; }
    global.mp_pick_ask[$ _g] = current_time();
    mp_emit_event({ k: "ipq", g: _g });
}

// Host: her ask for stack g (event "ipq"). Hers unless the host picked it up first; it leaves the host's world as by her pickup
// (the "ipk" path, which also keeps the host's scan from sending a pickup of his own). An ask again gets the same yes.
function mp_items_pick_request(grid, ev, is_current) {
    var _g = ev[$ "g"];
    if !mp_is_host() || !is_string(_g) { return false; }
    mp_items_prune_taken();
    var _t = global.mp_items_taken[$ _g];
    var _ok = _t == undefined || _t.w != "h";
    if _t == undefined {
        global.mp_items_taken[$ _g] = { w: "j", t: current_time() };
        mp_apply_event(grid, { k: "ipk", g: _g }, is_current);
    }
    mp_emit_event({ k: "ipa", g: _g, ok: _ok, loc: ev[$ "loc"], di: ev[$ "di"] });
    return false;
}

// Joiner: the host's answer. Yes: the stack goes into her bag now by the game's own pickup. No: the host has it, it leaves her ground.
function mp_items_pick_answer(grid, ev, is_current) {
    var _g = ev[$ "g"];
    if mp_is_host() || !is_string(_g) || typeof(ev[$ "ok"]) != "bool" { return false; }
    struct_remove(global.mp_pick_ask, _g);
    if !ev.ok { mp_apply_event(grid, { k: "ipk", g: _g }, is_current); return false; }
    global.mp_pick_ok[$ _g] = true;
    if is_current { mp_items_take_now(_g); }
    return false;
}

// The game's last step of a pickup (obj_item.gml kill_timer), also when she stepped away meanwhile: the host's copy is gone, so the
// stack must not stay on her ground alone (a world copy would drop it). A full bag leaves it lying, as without the mod.
function mp_items_take_now(_g) {
    if !instance_exists(obj_ari) { return; }
    with obj_item {
        if self[$ "mp_gid"] == _g && self.kill_timer == -1 { self.kill_timer = 5; self.kill_target = obj_ari; }
    }
}

// A new stack under an id a taken one had (same item, count and spot): what was said about the old one does not hold for it.
function mp_items_new_stack(_g) {
    struct_remove(global.mp_items_taken, _g);
    struct_remove(global.mp_pick_ok, _g);
    struct_remove(global.mp_pick_ask, _g);
    struct_remove(global.mp_recv_pickup, _g);
}

// Host pickups older than the race window: an ask comes within the trip there and back; the same id later is a new stack.
function mp_items_prune_taken() {
    var ks = struct_get_names(global.mp_items_taken);
    for (var i = 0; i < array_length(ks); i++) {
        if current_time() - global.mp_items_taken[$ ks[i]].t > MP_PICKUP_RACE_MS { struct_remove(global.mp_items_taken, ks[i]); }
    }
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
    show_debug_message("[MT] host picked up the same stack; gave back " + string(lst.count()) + " item(s)");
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
        show_debug_message("[MT] host put the same furniture on the same cell; gave the piece back");
        return;
    }
}

// Both players took from the same chest slot before hearing of the other (lab 09.12.2026: one stack of 30 ore_copper, both got 30).
// The event names the slot as the sender saw it before its change (fr). When this player changed the same slot just now and both
// only took from it, the slot ends as fr minus both takes. A take that the stack could not cover twice is the joiner's, who gives
// it back, like a stack picked up twice (mp_items_double_pickup). Anything else (a put, another item) stays last-writer-wins.
function mp_chest_slot_race(_cur, _ev) {
    var _t = global.mp_chest_touch[$ string(_ev.tx) + ":" + string(_ev.ty) + ":" + string(_ev.si)];
    if !is_string(_ev[$ "fr"]) || _t == undefined || current_time() - _t > MP_PICKUP_RACE_MS { return _ev.sl; }
    var _f = json_parse(_ev.fr);
    if !is_struct(_f[$ "item"]) { return _ev.sl; }
    var _id = _f.item.item_id;
    var _nt = is_struct(_ev.sl.item) ? (_ev.sl.item.item_id == _id ? _ev.sl.count : -1) : 0;
    var _nc = is_struct(_cur.item) ? (_cur.item.item_id == _id ? _cur.count : -1) : 0;
    if _nt < 0 || _nc < 0 || _nt >= _f.count || _nc >= _f.count { return _ev.sl; } // not two takes of one item
    var _theirs = _f.count - _nt;
    var _left = _nc - _theirs;
    if _left >= 0 {
        if _left == 0 { _cur.item = undefined; }
        _cur.count = _left;
        return _cur;
    }
    if !mp_is_host() {
        var _over = -_left;
        var _iid = string_to_item_id(_id);
        var _cr = global.mp_craft_paid[$ string(_iid)];
        if _cr != undefined && abs(_t - _cr.t) <= MP_CRAFT_SLOT_MS { // her change of the slot was this craft's payment: the ingredient is gone, the results go back
            var _had = ARI.inventory.item_id_quantity(_cr.res);
            ARI.inventory.remove(_cr.res, min(_cr.n, ceil(_over / max(1, _cr.per))));
            var _k = _had - ARI.inventory.item_id_quantity(_cr.res); // what really left the bag (a result she dropped or could not hold is not there)
            _cr.n -= _k; // several slots of one payment each take back only their share
            if _cr.n <= 0 { struct_remove(global.mp_craft_paid, string(_iid)); }
            if _k * _cr.per > _over { ARI.give_item(_iid, _k * _cr.per - _over, false, false, false); } // the last result covered more than was doubled
            _over = max(0, _over - _k * _cr.per); // the rest is taken from hand and bag as the ingredient
        }
        var _menu = ANCHOR.get_menu(Menu.Storage);
        var _hand = (_menu == undefined || _menu[$ "left_menu"] == undefined) ? undefined : _menu.left_menu.hand.slot(0); // the stack she holds on the cursor, between the two clicks
        if _hand != undefined && _hand.item != undefined && _hand.item.item_id == _iid {
            var _h = min(_hand.count, _over);
            _hand.remove(_h);
            _over -= _h;
        }
        if _over > 0 { ARI.inventory.remove(_iid, _over); }
        show_debug_message("[MT] host took the same chest stack; gave back " + string(-_left) + " " + _id);
    }
    _cur.item = undefined;
    _cur.count = 0;
    return _cur;
}

// Both harvested the same crop before hearing of the other (lab 06.12.2026: one tomato with count 1 gave two). The host wins, as with a
// stack picked up twice: the host voids the partner's harvest drops it holds, its scan then sends their pickup and the partner's
// double-pickup rule (mp_items_double_pickup) takes her copy back. A crop the harvest removes sends "gone", a regrowing one "cstate".
#macro MP_HARVEST_RACE_MS 3000
#macro MP_HARVEST_RADIUS 64 // drops scatter up to ~50 px from a bush (lab 07.12.2026: 50.6)
global.mp_harvest_cut  = {};  // host: own crop removals, "cx:cy" -> time
global.mp_harvest_drop = [];  // host: the partner's recent drops in this room, { g, x, y, id, t }
global.mp_harvest_void = [];  // host: contested crops whose partner drops still come, { x, y, id, t, n }

function mp_harvest_note(_p) {
    if !mp_is_host() || object_id_to_object_category(_p.oid) != ObjectCategory.Crop { return; }
    global.mp_harvest_cut[$ string(_p.cx) + ":" + string(_p.cy)] = current_time();
}

function mp_harvest_note_drop(_ev, _inst) {
    if !mp_is_host() || !is_array(_ev[$ "its"]) || array_length(_ev.its) == 0 { return; }
    var _it = _ev.its[0];
    var _id = is_struct(_it) ? _it[$ "item_id"] : undefined; // LiveItem.serialize (LiveItem.gml:307)
    _id = is_string(_id) ? _id : "";
    // Her drop of a crop both of us harvested: it comes after her "gone" (her scan sends the grid first), void it on arrival.
    var _v = global.mp_harvest_void;
    while array_length(_v) > 0 && current_time() - _v[0].t > MP_HARVEST_RACE_MS { array_delete(_v, 0, 1); }
    for (var _i = 0; _i < array_length(_v); _i++) {
        if _v[_i].id != _id || point_distance(_v[_i].x, _v[_i].y, _ev.x, _ev.y) > MP_HARVEST_RADIUS { continue; }
        _v[_i].n -= 1; // only as many as that crop yields: a neighbour she harvests next is hers
        if _v[_i].n <= 0 { array_delete(_v, _i, 1); }
        instance_destroy(_inst);
        mp_emit_event({ k: "ipk", g: _ev.g });
        show_debug_message("[MT] voided the partner's drop of a crop both harvested");
        return;
    }
    var _l = global.mp_harvest_drop;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); }
    array_push(_l, { g: _ev.g, x: _ev.x, y: _ev.y, id: _id, t: current_time() });
}

// A regrowing crop is harvested when its regrow cycle moves on (its node stays): the same note under "r" and its top-left cell.
function mp_harvest_note_regrow(_key, _old_sig, _node) {
    if !mp_is_host() || !is_string(_old_sig) { return; }
    var _parts = string_split(_old_sig, "|");
    if object_id_to_object_category(_node.object_id) == ObjectCategory.Bush { // a bush is picked when its day count drops to 0
        if array_length(_parts) > 1 && _parts[1] != "0" && _node.day_count == 0 { global.mp_harvest_cut[$ "r" + _key] = current_time(); }
        return;
    }
    if array_length(_parts) > 2 && _parts[2] != string(_node[$ "regrow_cycle"]) { global.mp_harvest_cut[$ "r" + _key] = current_time(); }
}

// The partner's harvest of a crop we harvested ourselves just now (her "gone" finds it gone here, her "cstate" finds the same state):
// key _k as noted, crop object _oid, its cell in px _px, _py.
function mp_harvest_race(_k, _oid, _px, _py) {
    if !mp_is_host() || !is_real(_oid) || !mp_is_crop_like(_oid) { return; }
    var _t = global.mp_harvest_cut[$ _k];
    if _t == undefined || current_time() - _t > MP_HARVEST_RACE_MS { return; }
    struct_remove(global.mp_harvest_cut, _k);
    var _h = NODE_PROTOTYPES[_oid][$ "harvest"];
    if _h == undefined { return; }
    var _name = item_id_to_string(_h);
    var _yield = NODE_PROTOTYPES[_oid][$ "count"] ?? 1;
    var _l = global.mp_harvest_drop;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); } // old drops of hers are not this harvest
    var _n = 0;
    for (var _i = array_length(_l) - 1; _i >= 0; _i--) {
        var _d = _l[_i];
        if _n >= _yield || _d.id != _name || point_distance(_d.x, _d.y, _px, _py) > MP_HARVEST_RADIUS { continue; }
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
    if _n < _yield { array_push(global.mp_harvest_void, { x: _px, y: _py, id: _name, t: current_time(), n: _yield - _n }); }
    show_debug_message("[MT] both harvested the crop at " + _k + "; voided " + string(_n) + " of the partner's drops");
}
