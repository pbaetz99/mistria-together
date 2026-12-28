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
global.mp_items_moved = {};   // gid -> the new gid of that stack after it bounced (mp_scan_items): the host's "ipk" of the old one is meant for it
global.mp_items_taken = {};   // host: gid -> { w, t }: who took that stack lately, "h" the host, "j" the joiner (mp_items_pick_request)
global.mp_ipk_hit     = false;  // host: the items of the stack the last "ipk" applied found in his world, else false (mp_items_pick_request)
global.mp_cgive_got   = {};   // joiner: cid -> time she settled that chest race (live or from a copy: once)
global.mp_pick_got    = {};   // joiner: gid -> time she picked up that stack (mp_items_award_apply skips it)
#macro MP_AWARD_MS 1200000    // host: a stack he gave her waits this long for her receipt (any world copy carries it meanwhile)
#macro MP_PICK_ASK_MS 3000    // no answer for this long (a torn write, a reconnect): she asks again

function mp_local_pid() {
    return mp_client_id();
}

// From where the stack lies, not final_x: a rebound changes final_x after landing (obj_item.gml:235), and a world copy or a
// room start rebuilds the stack from x/y (mp_world_lost_items, restore_lost_items), so only x/y give both players one id.
// _fly: a stack still in the air, from where it will land (final_x is floored in setup and x ends on it, obj_item.gml).
function mp_item_gid(inst, _fly = false) {
    return mp_stack_gid(CURRENT_LOCATION_ID, CURRENT_DYN_INDEX, _fly ? inst.final_x : inst.x, _fly ? inst.final_y : inst.y, inst.items);
}

function mp_stack_gid(_loc, _di, _x, _y, _items) {
    return string(_loc) + "." + string(_di) + ":"
         + string(floor(_x)) + ":"
         + string(floor(_y)) + ":"
         + string(_items.count()) + ":"
         + (_items.count() > 0 ? string(_items.get(0).item_id) : "");
}

// The id of a stored ground entry: on the entry (a replayed isp) or on its item list, which the game keeps when it stores
// and restores the stack (Items.gml:687-707), so the id survives a room change where the entry itself is rebuilt.
function mp_lost_gid(e) {
    return e[$ "mp_gid"] ?? e.items[$ "mp_gid"];
}

// Host, before a copy of _grid: a stored stack no scan has seen (a dream's gift that fell at the bed while he stood elsewhere, Mist.gml:1280, an
// animal product of the day roll) gets its id here. Without one each player names it for herself, and a home room moves stacks (Grid.gml:520) or
// the host is in a scene there: her "isp" then laid a second one into his world (lab b12cases c4: one feather, two in her bag).
function mp_lost_name(_grid) {
    var _taken = {};
    var _l = _grid.lost_items;
    for (var _i = 0; _i < _l.count(); _i++) { var _g = mp_lost_gid(_l.get(_i)); if is_string(_g) { _taken[$ _g] = true; } }
    if _grid == GRID { with obj_item { if is_string(self[$ "mp_gid"]) { _taken[$ self.mp_gid] = true; } } }
    for (var _i = 0; _i < _l.count(); _i++) {
        var _e = _l.get(_i);
        if is_string(mp_lost_gid(_e)) || (_e.items[$ "mp_private"] ?? false) { continue; }
        var _base = mp_stack_gid(_grid.location_id, _grid.dyn_index, _e.x, _e.y, _e.items);
        var _n = 0;
        while (_taken[$ _base + "#" + string(_n)] != undefined || global.mp_items_taken[$ _base + "#" + string(_n)] != undefined) { _n++; }
        _e.items.mp_gid = _base + "#" + string(_n);
        _taken[$ _e.items.mp_gid] = true;
    }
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

// What a give_item cannot fit drops at her feet (Ari.gml give_item: a dive or rod catch, any reward). Those stacks are hers like a quest
// reward's (MpProgress.gml mp_ql_snap, mp_ql_mark): shared, the partner next to her would take them (lab 12, 16.12.2026: the diver's fish went
// into the other bag). The filter notes the ground before an overflowing give, the next scan tags what came since, before it announces it.
#macro MT_GIVE_PRIVATE_MS 1000 // a note older than this is no overflow of the give any more
global.mt_give_snap = undefined; // { s: ground before the give, at }

// The photo of the wedding is given once, the morning after (AriUtils.gml wake_up_sequence). Loaded on the wedding morning, that is before the first
// copy of the session, whose figure (his save, from before the wedding) replaces her bag (labs wedday12, b12-night: lost 2 of 2). Noted here,
// given again after that copy unless she has it (mt_photo_after_copy). Only the photo: everything else comes again from what the figure brings back.
global.mt_photo_due = undefined;

function mt_give_overflow(_room, _count) {
    return _room < _count;
}

// Filter items.give (the head of give_item): _ctx.item, _ctx.count. Hands the call on unchanged.
function mt_give_filter(_ctx) {
    try {
        if (mt_role() == "join" && global[$ "mp_fh_ep_applied"] == undefined && _ctx.item[$ "date_photo"] != undefined) { global.mt_photo_due = _ctx.item.clone(); }
        if (mt_role() != "off" && instance_exists(obj_ari) && mt_give_overflow(ARI.inventory.room_for_item(_ctx.item), _ctx.count)) {
            var _g = global.mt_give_snap; // keep an older note: its ground does not yet hold the first drop of this frame
            if _g == undefined || current_time() - _g.at > MT_GIVE_PRIVATE_MS { global.mt_give_snap = { s: mp_ql_snap(), at: current_time() }; }
        }
    } catch (_e) { mp_prog_err("give_snap", _e); }
    return _ctx;
}

function mt_give_flush() {
    var _g = global.mt_give_snap;
    if (_g == undefined) { return; }
    global.mt_give_snap = undefined;
    if (current_time() - _g.at > MT_GIVE_PRIVATE_MS) { return; }
    try { mp_ql_mark(_g.s); } catch (_e) { mp_prog_err("give_mark", _e); }
}

// After a world copy, on the new ground (mp_world_apply). _kept: her private stacks, already there. Into the bag, not by give_item: a drop would
// lie in the room that is left now. It goes to the host as her morning state (MpFarmhandNet.gml), in the bag or on the ground, so his night save has it like after any other wedding.
function mt_photo_after_copy(_kept) {
    var _p = global.mt_photo_due;
    if _p == undefined || global[$ "mp_fh_ep_applied"] == undefined { return; } // her figure still comes with a later copy
    global.mt_photo_due = undefined;
    ARI.quest_artifacts.try_take("wedding_photo_index"); // filed after the wedding, his figure brings the game's note back: a second photo tomorrow
    global.mp_chest_save_due = true; // no day save follows this copy: her file would still hold the note and give the photo again after a load
    for (var _i = 0; _i < ARI.inventory.size(); _i++) {
        var _it = ARI.inventory.slot(_i).item;
        if _it != undefined && _it.item_id == _p.item_id && _it.date_photo == _p.date_photo { return; }
    }
    var _j2 = mt_fhn_join();
    if _j2 != undefined { _j2.synced = CALENDAR.time - days(1); }
    for (var _j = 0; _j < array_length(_kept); _j++) {
        var _k = _kept[_j].items.first();
        if _k != undefined && _k.item_id == _p.item_id && _k.date_photo == _p.date_photo { return; }
    }
    show_debug_message("[MT] the wedding photo from before the copy is given again");
    if ARI.inventory.can_add(_p) {
        ARI.inventory.add(_p);
        return;
    }
    var _l = List();
    _l.push(_p);
    mt_priv_lay(_l);
}

function mp_scan_items() {
    if !instance_exists(obj_ari) { return; }
    mt_give_flush();

    var cur = {};
    var pid = mp_local_pid();

    var taken = {};
    with obj_item {
        // The script's own drop (mist_id) and the big egg (chicken statue): each game's copy of the scene makes one, each player keeps hers.
        if (self[$ "mist_id"] != undefined || self.item_id == ItemId.BigEgg) { self.items.mp_private = true; }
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
            // Host: not the id of a stack taken lately either (as mp_lost_name). Her "ipk" of that one may still be on its way and would take this one.
            while (taken[$ base + "#" + string(n)] != undefined || global.mp_items_taken[$ base + "#" + string(n)] != undefined) { n++; }
            self.mp_gid = base + "#" + string(n);
            self.items.mp_gid = self.mp_gid; // a copy of the world taken while the host is elsewhere still carries it
            taken[$ self.mp_gid] = true;
            self.mp_land = _fly ? [floor(self.final_x), floor(self.final_y)] : undefined;
            mp_item_gate(self);
            mp_items_new_stack(self.mp_gid);
            var _was = self[$ "mp_was"];
            if is_string(_was) { global.mp_items_moved[$ _was] = self.mp_gid; self.mp_was = undefined; }

            if global.mp_picked_up[$ self.mp_gid] != undefined {
                global.mp_picked_up[$ self.mp_gid] = undefined;
                instance_destroy(self);
            } else {
                var its = mp_serialize_obj_item(self);
                var _isp = {
                    k:   "isp",
                    g:   self.mp_gid,
                    x:   _fly ? self.final_x : self.x,
                    y:   _fly ? self.final_y : self.y,
                    its: its,
                };
                if is_string(_was) { _isp.was = _was; } // it bounced: whoever took the stack under the old id has this one too (mp_harvest_note_drop)
                if _fly { _isp.sx = floor(self.x); _isp.sy = floor(self.y); } // where the flight starts: the partner's copy flies too (MpWorldVis.gml), +10 bytes
                mp_emit_event(_isp);
                cur[$ self.mp_gid] = self.items;
            }
        } else if (is_string(self[$ "mp_gid"])) {
            var _land = self[$ "mp_land"];
            if _land != undefined && !_fly && (floor(self.x) != _land[0] || floor(self.y) != _land[1]) {
                // It bounced off something on the way: gone from where the partner has it, the next scan sends it where it lies.
                mp_emit_event({ k: "ipk", g: self.mp_gid });
                global.mp_recv_pickup[$ self.mp_gid] = true;
                self.mp_was = self.mp_gid; // the host's race may still void it by this id (GM-W09, mp_items_moved_ipk)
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
            if !mp_is_host() {
                global.mp_my_pickups[$ g] = { items: global.mp_items_prev[$ g], t: current_time() };
                global.mp_pick_got[$ g] = current_time(); // a copy's award skips it, also when an edge took the yes back since (mt_cl_end)
            }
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
    global.mp_items_moved = {};
}

// Joiner: a stack the host also has is hers only once the host says so, so one player gets it, nobody twice and nobody none
// (lab 12.12.2026). The game's magnet (obj_ari player_collect_items) calls chase_player every frame she is near; it waits here.
// The game's setup floors a stack's final spot; the sender's stack lies where it fell, fractions too, and depth (floor(z - y)) follows y: a copy
// that came to rest up to a pixel higher or lower sat on the other side of a plant (F8, lab 16.12.2026). Call after setup with the sender's spot.
function mp_item_rest_exact(_inst, _x, _y) {
    if !is_real(_x) || !is_real(_y) { return; }
    _inst.final_x = _x;
    _inst.final_y = _y;
}

function mp_item_gate(_inst) {
    if _inst[$ "mp_chase0"] != undefined { return; }
    _inst.mp_chase0 = _inst.chase_player;
    _inst.chase_player = method(_inst, mp_item_chase);
}

function mp_item_chase() {
    var _join = mp_joiner_active(); // "Sync world" off: her world is her own, no copy comes and the host has none of its stacks to give
    // Before the host's morning is in, her room is her own night's copy of it: a stack taken here is still in his world, comes again with his copy
    // (lab b12cases c: one feather, three in her bag) and lies in his night save next to a bag that has it. It waits for the copy; her own private ones do not.
    if _join && mp_partner_connected() && (mp_local_only() || global[$ "mp_fade"] != undefined) && !(self.items[$ "mp_private"] ?? false) { return; }
    var _g = self[$ "mp_gid"];
    if !is_string(_g) && is_string(self[$ "mp_was"]) && _join { return; } // bounced: waits for its new id (next scan), then asks
    if !is_string(_g) || !_join || global.mp_pick_ok[$ _g] == true { self.mp_chase0(); return; }
    if !mp_partner_connected() { return; } // no host to ask: a shared stack waits; taken now, the copy after the reconnect brings it back (AP-24 chaos run)
    // It flies to her as in the game while the host decides (AP-50); only the pickup (kill_timer, obj_item.gml:164) waits for his yes.
    var _k = self.kill_timer;
    self.mp_land = undefined; // pulled to her, not bounced: the scan must not give it a new id where the flight ends
    self.mp_chase0();
    self.kill_timer = _k;
    self.chase_player_counter = min(self.chase_player_counter, 29); // the step lerps by counter/30: above 1 it overshoots her (obj_item.gml:219)
    var _a = global.mp_pick_ask[$ _g];
    if _a != undefined && current_time() - _a < MP_PICK_ASK_MS { return; }
    global.mp_pick_ask[$ _g] = current_time();
    mp_emit_event({ k: "ipq", g: _g, ce: mt_cl_tok() });
}

// Host: her ask for stack g (event "ipq"). Hers unless the host picked it up first; it leaves the host's world as by her pickup
// (the "ipk" path, which also keeps the host's scan from sending a pickup of his own). An ask again gets the same yes.
function mp_items_pick_request(grid, ev, is_current) {
    var _g = ev[$ "g"];
    if !mp_is_host() || !is_string(_g) { return false; }
    mp_items_prune_taken();
    var _t = global.mp_items_taken[$ _g];
    var _ok = _t != undefined && _t.w != "h" && is_array(_t[$ "its"]); // her pickup came back already: the stack she sees is a ghost of a copy
    if _t == undefined {
        // Hers only if it still lies in the host's world: his own pickup may never have reached her (a new session drops his list).
        global.mp_ipk_hit = false;
        mp_apply_event(grid, { k: "ipk", g: _g }, is_current);
        _ok = is_array(global.mp_ipk_hit);
        // its: the stack, kept with her claim until her pickup comes back (mp_items_award_ack); a world copy carries it to her
        if _ok { global.mp_items_taken[$ _g] = { w: "j", t: current_time(), its: global.mp_ipk_hit }; }
    }
    mp_emit_event({ k: "ipa", g: _g, ok: _ok, loc: ev[$ "loc"], di: ev[$ "di"], ce: ev[$ "ce"] });
    return false;
}

// Joiner: the host's answer. Yes: the stack goes into her bag now by the game's own pickup. No: the host has it, it leaves her ground.
// An answer to an ask of an earlier claim epoch is ignored (MpClaims.gml): she asks again; the host's "ipk" took his copy away anyway.
function mp_items_pick_answer(grid, ev, is_current) {
    var _g = ev[$ "g"];
    if mp_is_host() || !is_string(_g) || typeof(ev[$ "ok"]) != "bool" { return false; }
    if !mt_cl_answer_ok(ev, mt_cl_tok()) {
        // A copy built before the host's yes brought the stack back (his "isp" replays after it); she has it already: the ghost goes.
        if ev.ok && global.mp_pick_got[$ _g] != undefined {
            struct_remove(global.mp_my_pickups, _g); // the one in her bag stays: he gave it to her
            mp_apply_event(grid, { k: "ipk", g: _g }, is_current);
        }
        return false;
    }
    struct_remove(global.mp_pick_ask, _g);
    if !ev.ok {
        // The host's world has no such stack (he took it, or never knew it): hers is a ghost and goes (F5: by design, the host's world is the truth).
        mp_probe("pick_refused");
        show_debug_message("[MT] pickup refused: the host has no stack " + _g + ", it leaves her ground");
        mp_apply_event(grid, { k: "ipk", g: _g }, is_current);
        return false;
    }
    global.mp_pick_ok[$ _g] = true;
    if is_current && !mp_local_only() { mp_items_take_now(_g); } // she fell asleep meanwhile: it comes with his copy (mp_items_award_apply), not twice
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

// A partner's new stack in a room not loaded here: known already? A stored one without an id on that spot (an animal product of
// the day roll, Stable.gml:463, that this player's scan never saw) takes the partner's id, or her ask for it finds nothing (AP-50).
function mp_items_lost_known(_llst, _ev) {
    for (var li = 0; li < _llst.count(); li++) {
        var le = _llst.get(li);
        var _lg = mp_lost_gid(le);
        if _lg == _ev.g { return true; }
        if _lg != undefined || floor(le.x) != floor(_ev.x) || floor(le.y) != floor(_ev.y) { continue; }
        // the same item and count too (mp_item_gid): an egg and a milk of the day roll can land on one spot (irandom(16))
        var _n = le.items.count();
        if !string_ends_with(mp_item_gid_base(_ev.g), ":" + string(_n) + ":" + (_n > 0 ? string(le.items.get(0).item_id) : "")) { continue; }
        le.items.mp_gid = _ev.g;
        return true;
    }
    return false;
}

// A new stack under an id a taken one had (same item, count and spot): what was said about the old one does not hold for it.
function mp_items_new_stack(_g) {
    struct_remove(global.mp_items_taken, _g);
    struct_remove(global.mp_pick_ok, _g);
    struct_remove(global.mp_pick_ask, _g);
    struct_remove(global.mp_recv_pickup, _g);
    struct_remove(global.mp_items_moved, _g);
    if !global.mp_ev_replay { struct_remove(global.mp_pick_got, _g); } // her own old drop, replayed onto a copy, is no new stack: that copy may still award it
}

// Joiner: the host's "ipk" of _g (MpMutations.gml). Her stack that bounced left that id (mp_scan_items): the host's race voids her find by the id
// he knows, so it goes under its new id, from her ground or her bag (mp_items_double_pickup), and from his world (GM-W09, lab scenes2a r1/r3).
function mp_items_moved_ipk(grid, _g, is_current) {
    if mp_is_host() { return; }
    with obj_item { if self[$ "mp_gid"] == undefined && self[$ "mp_was"] == _g { instance_destroy(); } } // no new id yet: never sent again
    var _mv = global.mp_items_moved[$ _g];
    if !is_string(_mv) { return; }
    struct_remove(global.mp_items_moved, _g);
    mp_apply_event(grid, { k: "ipk", g: _mv }, is_current);
    mp_emit_event({ k: "ipk", g: _mv });
}

// Host pickups older than the race window: an ask comes within the trip there and back; the same id later is a new stack.
// Her stacks ("j") stay until the day ends (MpClaims.gml): after a link drop she asks again and must get the same yes.
function mp_items_prune_taken() {
    var ks = struct_get_names(global.mp_items_taken);
    for (var i = 0; i < array_length(ks); i++) {
        var _t = global.mp_items_taken[$ ks[i]];
        if _t.w == "h" && current_time() - _t.t > MP_PICKUP_RACE_MS { struct_remove(global.mp_items_taken, ks[i]); }
    }
    if struct_names_count(global.mp_items_taken) <= MT_LIST_MAX { return; }
    // Over the cap: only stacks she has not confirmed stay (a copy carries them, mp_items_award_out), else nothing.
    var _keep = {};
    ks = struct_get_names(global.mp_items_taken);
    for (var i = 0; i < array_length(ks); i++) { var _t = global.mp_items_taken[$ ks[i]]; if is_array(_t[$ "its"]) { _keep[$ ks[i]] = _t; } }
    global.mp_items_taken = mt_list_cap(_keep, MT_LIST_MAX);
}

// The day cut (MpClaims.gml): only stacks he gave her and she has not confirmed stay, for MP_AWARD_MS; her receipts live twice as long.
function mp_items_day_cut() {
    var _keep = {};
    var ks = struct_get_names(global.mp_items_taken);
    for (var i = 0; i < array_length(ks); i++) {
        var _t = global.mp_items_taken[$ ks[i]];
        if is_array(_t[$ "its"]) && current_time() - _t.t <= MP_AWARD_MS { _keep[$ ks[i]] = _t; }
    }
    global.mp_items_taken = _keep;
    global.mp_pick_got = mt_list_cap(mt_list_fresh(global.mp_pick_got, current_time(), 2 * MP_AWARD_MS), 4 * MT_LIST_MAX);
    global.mp_cgive_got = mt_list_cap(mt_list_fresh(global.mp_cgive_got, current_time(), 2 * MP_AWARD_MS), 4 * MT_LIST_MAX);
}

// Host: her pickup of a stack he gave her came back ("ipk" from her): it is hers, no copy needs to carry it any more.
function mp_items_award_ack(_g) {
    var _t = global.mp_items_taken[$ _g];
    if is_struct(_t) && _t.w == "j" { struct_remove(_t, "its"); }
}

// Host, into the world copy: gid -> items of every stack he gave her that she has not confirmed.
function mp_items_award_out() {
    var _out = {};
    var ks = struct_get_names(global.mp_items_taken);
    for (var i = 0; i < array_length(ks); i++) {
        var _t = global.mp_items_taken[$ ks[i]];
        if is_array(_t[$ "its"]) { _out[$ ks[i]] = _t.its; }
    }
    return _out;
}

// Joiner, after a world copy: a stack the host gave her whose yes the copy overtook is in neither world now. It goes to her once
// (into the bag, a full bag drops it at her feet: give_item), unless she picked it up already; her "ipk" tells the host.
// _left: the copy replaced her room, it is entered again right after (mp_copy_lay).
function mp_items_award_apply(_aw, _left = false) {
    if !is_struct(_aw) { return; }
    var ks = struct_get_names(_aw);
    for (var i = 0; i < array_length(ks); i++) {
        var _g = ks[i], _its = _aw[$ _g];
        if global.mp_pick_got[$ _g] != undefined || !is_array(_its) { continue; }
        global.mp_pick_got[$ _g] = current_time();
        with obj_item { if self[$ "mp_gid"] == _g { instance_destroy(); } } // a partial copy keeps her room: the stack still lies there, or flies to her by his yes
        var _rest = undefined;
        for (var k = 0; k < array_length(_its); k++) {
            try {
                var _it = deserialize_live_item(_its[k]);
                if _it.auto_use { if _it[$ "gold_to_gain"] != undefined { ARI.modify_gold(_it.gold_to_gain); } } // a coin is gold (use_item.gml:52)
                else if _left && ARI.inventory.room_for_item(_it) < 1 { _rest = _rest ?? List(); _rest.push(_it); }
                else { ARI.give_item(_it, 1); }
            } catch (_e) { show_debug_message("[MT] awarded stack " + _g + ": an item did not load: " + string(_e)); }
        }
        if _rest != undefined { mp_copy_lay(_rest); }
        mp_emit_event({ k: "ipk", g: _g });
    }
}

// Joiner, inside a copy that replaced her room: what her full bag cannot take lies at her feet on the new ground. give_item would drop it into
// the room that is left now (mp_world_retaxi), gone. Hers (mt_priv_lay); in a barn or coop, where no copy keeps private stacks, a shared one:
// the next scan names it and tells the host.
function mp_copy_lay(_items) {
    if GRID.dyn_index == undefined { mt_priv_lay(_items); return; }
    GRID.lost_items.push({ x: obj_ari.x, y: obj_ari.y, items: _items });
}

// _n of item _iid for her bag, without a toast. _left as in mp_items_award_apply. _bld: the cost of a building that cannot stay (mp_bld_lay).
function mp_chest_give(_iid, _n, _left, _bld = false) {
    var _fit = _left ? min(_n, ARI.inventory.room_for_item(_iid)) : _n;
    if _fit > 0 { ARI.give_item(_iid, _fit, false, false, false); }
    if _fit >= _n { return; }
    var _rest = List();
    for (var i = _fit; i < _n; i++) { _rest.push(new LiveItem(_iid)); }
    if _bld { mp_bld_lay(_rest, true); } else { mp_copy_lay(_rest); }
}

// Both players picked up the same stack before hearing of the other: the host keeps it,
// the joiner gives her copy back, so nothing is duplicated.
function mp_items_double_pickup(g) {
    var mine = global.mp_my_pickups[$ g];
    // Hers by his yes, taken before her scan noted it, then voided by his race (GM-W09 races r5: two finds): a double pickup too.
    if mine == undefined && !mp_is_host() && global.mp_pick_ok[$ g] == true && is_struct(global.mp_items_prev) && global.mp_items_prev[$ g] != undefined {
        var _on = false;
        with obj_item { if (self[$ "mp_gid"] ?? self.items[$ "mp_gid"]) == g { _on = true; } } // still on her ground: the "ipk" handler destroys it
        if !_on { mine = { items: global.mp_items_prev[$ g], t: current_time() }; struct_remove(global.mp_items_prev, g); } // her scan sends no pickup of it
    }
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

// Both players changed one chest slot before hearing of the other (lab 09.12.2026: one stack of 30 ore_copper, both got 30). The event
// names the slot as the sender saw it before its change (fr). Both changes count, per item, as fr + ours + theirs (AP-24 chaos run: a put
// and a take of one stack lost or doubled items as last writer wins). A slot holds one item: two left over keep the host's. What does
// not fit (her item, a take the stack could not cover twice) the host settles once with her ("cgive", mp_chest_give_apply), so her
// bag changes exactly once, whatever she replays. The host counts both always (his slot is the truth, her change comes once); the
// joiner only with a change of hers still on its way (else the host's slot wins). _replay: her own event onto the host's world copy.
function mp_chest_slot_race(_cur, _ev, _replay = false) {
    if !is_string(_ev[$ "fr"]) { return _ev.sl; }
    var _f = json_parse(_ev.fr);
    if !mp_cslot_ok(_f) { return _ev.sl; }
    var _fi = mp_slot_item_id(_f), _ci = mp_slot_item_id(_cur), _si = mp_slot_item_id(_ev.sl);
    if _ci == _fi && (_ci == undefined || _cur.count == _f.count) { return _ev.sl; } // ours is still fr: no race
    if !mp_is_host() && !_replay {
        var _t = global.mp_chest_touch[$ mt_sorter_key(_ev[$ "loc"], _ev[$ "di"], _ev.tx, _ev.ty) + ":" + string(_ev.si)];
        var _pv = (_ev[$ "loc"] == CURRENT_LOCATION_ID && _ev[$ "di"] == CURRENT_DYN_INDEX) ? global.mp_chest_prev[$ string(_ev.tx) + ":" + string(_ev.ty)] : undefined;
        var _unscanned = is_array(_pv) && _ev.si < array_length(_pv) && _pv[_ev.si] != json_stringify(_cur); // changed this frame, before her scan
        if (_t == undefined || current_time() - _t > MP_PICKUP_RACE_MS) && !mp_chest_slot_pending(_ev) && !_unscanned { return _ev.sl; }
    }
    var _n = {}; // item id -> count after both changes
    var _ids = [_fi, _ci, _si];
    for (var i = 0; i < 3; i++) { if _ids[i] != undefined { _n[$ _ids[i]] = 0; } }
    if _fi != undefined { _n[$ _fi] -= _f.count; }
    if _ci != undefined { _n[$ _ci] += _cur.count; }
    if _si != undefined { _n[$ _si] += _ev.sl.count; }
    var _keep = (mp_is_host() || _replay) ? _ci : _si; // the host's item: his own slot, or the slot in his event
    var _ks = struct_get_names(_n);
    if _keep == undefined || _n[$ _keep] <= 0 {
        _keep = undefined;
        for (var i = 0; i < array_length(_ks); i++) { if _n[$ _ks[i]] > 0 { _keep = _ks[i]; break; } }
    }
    var _give = []; // host: [item id, count] for her bag, a negative count she took twice
    for (var i = 0; i < array_length(_ks); i++) { if _ks[i] != _keep && _n[$ _ks[i]] != 0 { array_push(_give, [_ks[i], _n[$ _ks[i]]]); } }
    if mp_is_host() && array_length(_give) > 0 {
        // cid: his session and the seq mp_emit_event gives it next; she settles each once, live or from a copy (mp_cgive_copy)
        mp_emit_event({ k: "cgive", g: _give, ky: mt_sorter_key(_ev[$ "loc"], _ev[$ "di"], _ev.tx, _ev.ty) + ":" + string(_ev.si),
            cid: global.mp_ev_session + "." + string(global.mp_ev_seq + 1) });
        show_debug_message("[MT] chest race settled with the partner: " + json_stringify(_give));
    }
    // the slot's tags stay (AP-52): Inventory.deserialize reads required_tags of every slot (Inventory.gml:234), the serialized form has them
    var _tags = is_struct(_cur) ? _cur[$ "required_tags"] : undefined;
    if _keep == undefined { return { required_tags: _tags, item: undefined, count: 0 }; }
    var _src = (_keep == _si) ? _ev.sl : ((_keep == _ci) ? _cur : _f);
    return { required_tags: _tags, item: _src.item, count: _n[$ _keep] };
}

#macro MP_BLD_COST_MAX 8 // most kinds of item one building costs: its blueprint and the recipe (the game's have 4 at most)

// Joiner: the host settled a chest race ("cgive", a once-only person event): her item back into the bag (a full one drops it at her
// feet), or a stack she took twice given back. _left as in mp_items_award_apply.
function mp_chest_give_apply(_ev, _left = false) {
    var _bk = _ev[$ "bk"]; // the cost of a building of hers that could not stand (MpMutations.gml mp_bld_back)
    if mp_is_host() || !is_array(_ev[$ "g"]) || array_length(_ev.g) > (is_string(_bk) ? MP_BLD_COST_MAX : 3) { return; } // a race leaves at most 3 items
    var _cid = _ev[$ "cid"];
    if is_string(_cid) {
        if global.mp_cgive_got[$ _cid] != undefined { return; }
        global.mp_cgive_got[$ _cid] = current_time();
    }
    if is_string(_bk) {
        if is_real(_ev[$ "bs"]) && (global.mp_bld_off[$ _bk] ?? 0) > _ev.bs { return; } // she took it away again herself since
        mt_sorter_toast(mt_str(array_length(_ev.g) > 0 ? "build_back" : "site_stale")); // no cost: he has it, he removed the site she built on (mp_site_gone)
        mp_bld_empty(_ev, _left);
        _left = _left || CURRENT_LOCATION_ID != LocationId.Farm; // what a full bag cannot take must not drop in her building: the "gone" is next
    }
    for (var i = 0; i < array_length(_ev.g); i++) {
        var _e = _ev.g[i];
        if !is_array(_e) || array_length(_e) != 2 || !is_string(_e[0]) || !is_real(_e[1]) || floor(_e[1]) != _e[1] || abs(_e[1]) > MP_SLOT_COUNT_MAX { continue; }
        if try_string_to_item_id(_e[0]) == undefined { continue; }
        // What she took out of a box and put back lies in no bag when the take is settled: she owes it, and what a site's box brings her pays that first (mp_site_give).
        var _was = global.mp_site_owed[$ _e[0]] ?? 0, _sb = _ev[$ "sb"] == true, _n = _e[1] - (_sb ? _was : 0), _owed = 0;
        if _n > 0 { mp_chest_give(string_to_item_id(_e[0]), _n, _left, is_string(_bk)); }
        else if _n < 0 { _owed = mp_chest_slot_give_back(_e[0], -_n, is_string(_ev[$ "ky"]) ? global.mp_chest_touch[$ _ev.ky] : undefined, _left); } // her craft paid from that slot
        global.mp_site_owed[$ _e[0]] = _sb ? _owed : _was + _owed;
    }
}

// Host, for the world copy: his settlements she has not acked yet (still in his list); a copy can overtake them.
function mp_cgive_out() {
    var _out = [];
    for (var i = 0; i < array_length(global.mp_ev_queue); i++) { if global.mp_ev_queue[i][$ "k"] == "cgive" { array_push(_out, global.mp_ev_queue[i]); } }
    return _out;
}

// Joiner, applying a copy: each settlement it carries, once (mp_chest_give_apply keeps the cid).
function mp_cgive_copy(_cgv, _left = false) {
    if !is_array(_cgv) { return; }
    for (var i = 0; i < min(array_length(_cgv), MT_LIST_MAX); i++) { if is_struct(_cgv[i]) { mp_chest_give_apply(_cgv[i], _left); } }
}

// _base with the change _fr -> _to on top (per item); a slot holds one item: two left keep _to's, a count below 0 is 0.
function mp_slot_add_delta(_base, _fr, _to) {
    var _ids = [mp_slot_item_id(_base), mp_slot_item_id(_fr), mp_slot_item_id(_to)];
    var _src = [_base, _fr, _to], _sg = [1, -1, 1];
    var _n = {};
    for (var i = 0; i < 3; i++) { if _ids[i] != undefined { _n[$ _ids[i]] = (_n[$ _ids[i]] ?? 0) + _sg[i] * _src[i].count; } }
    var _keep = (_ids[2] != undefined && _n[$ _ids[2]] > 0) ? 2 : ((_ids[0] != undefined && _n[$ _ids[0]] > 0) ? 0 : -1);
    var _tags = is_struct(_base) ? _base[$ "required_tags"] : undefined; // the scan's form (AP-52): without it the baseline never matched, the next look sent the slot again
    if _keep < 0 { return { required_tags: _tags, item: undefined, count: 0 }; }
    return { required_tags: _tags, item: _src[_keep].item, count: _n[$ _ids[_keep]] };
}

function mp_slot_item_id(_sl) {
    return (is_struct(_sl) && is_struct(_sl[$ "item"]) && (_sl[$ "count"] ?? 0) > 0) ? _sl.item.item_id : undefined;
}

// Our own change of the slot _ev names is still in our list (the partner has not confirmed it).
function mp_chest_slot_pending(_ev) {
    var _q = global.mp_ev_queue;
    for (var i = array_length(_q) - 1; i >= 0; i--) {
        var _e = _q[i];
        if _e[$ "k"] == "cslot" && _e.si == _ev.si && _e.tx == _ev.tx && _e.ty == _ev.ty && _e[$ "loc"] == _ev[$ "loc"] && _e[$ "di"] == _ev[$ "di"] { return true; }
    }
    return false;
}

// Joiner: _over of _id she took that the host took too; her craft paid with it gives its results back first, then hand and bag.
// Whatever else an undone craft took comes back; if the host held that too, his next settlement finds it in her bag. Returns what she had no more.
function mp_chest_slot_give_back(_id, _over, _t, _left = false) {
    var _iid = string_to_item_id(_id);
    var _cr = global.mp_craft_paid[$ string(_iid)];
    if _cr != undefined && _cr.n > 0 && _t != undefined && abs(_t - _cr.t) <= MP_CRAFT_SLOT_MS { // her change of the slot was this craft's payment: the ingredient is gone, the results go back
        var _per = 1;
        for (var i = 0; i < array_length(_cr.pay); i++) { if _cr.pay[i][0] == _iid { _per = max(1, _cr.pay[i][1]); } }
        var _had = ARI.inventory.item_id_quantity(_cr.res);
        ARI.inventory.remove(_cr.res, min(_cr.n, ceil(_over / _per)));
        var _k = _had - ARI.inventory.item_id_quantity(_cr.res); // what really left the bag (a result she dropped or could not hold is not there)
        _cr.n -= _k; // several slots of one payment each take back only their share
        if _k * _per > _over { mp_chest_give(_iid, _k * _per - _over, _left); } // the last result covered more than was doubled
        _over = max(0, _over - _k * _per); // the rest is taken from hand and bag as the ingredient
        if _k > 0 {
            for (var i = 0; i < array_length(_cr.pay); i++) { if _cr.pay[i][0] != _iid { mp_chest_give(_cr.pay[i][0], _k * _cr.pay[i][1], _left); } }
            if _cr.es > 0 { ARI.modify_essence(_k * _cr.es); }
            mt_sorter_toast(mt_str("craft_back"));
        }
    }
    var _menu = ANCHOR.get_menu(Menu.Storage);
    var _hand = (_menu == undefined || _menu[$ "left_menu"] == undefined) ? undefined : _menu.left_menu.hand.slot(0); // the stack she holds on the cursor, between the two clicks
    if _hand != undefined && _hand.item != undefined && _hand.item.item_id == _iid {
        var _h = min(_hand.count, _over);
        _hand.remove(_h);
        _over -= _h;
    }
    if _over <= 0 { return 0; }
    var _in = ARI.inventory.item_id_quantity(_iid);
    ARI.inventory.remove(_iid, _over);
    return (_over > _in) ? mp_chest_ground_take(_iid, _over - _in) : 0;
}

// _n of _iid off the ground here, from stacks only this player has: what an undone craft gave back to her full bag (mp_chest_give). Returns what was not there.
function mp_chest_ground_take(_iid, _n) {
    with obj_item {
        if self[$ "mp_gid"] != undefined || self.item_id != _iid { continue; }
        while (_n > 0 && !self.items.is_empty()) { self.items.pop(); _n--; }
        if self.items.is_empty() { instance_destroy(); }
    }
    var _l = GRID.lost_items; // inside a copy (mp_copy_lay)
    for (var i = _l.count() - 1; i >= 0; i--) {
        var _s = _l.get(i).items;
        if !(_s[$ "mp_private"] ?? false) || _s.is_empty() || _s.first().item_id != _iid { continue; }
        while (_n > 0 && !_s.is_empty()) { _s.pop(); _n--; }
        if _s.is_empty() { _l.remove(i); }
    }
    return _n;
}

// Both harvested the same crop before hearing of the other (lab 06.12.2026: one tomato with count 1 gave two). The host wins, as with a
// stack picked up twice: the host voids the partner's harvest drops it holds, its scan then sends their pickup and the partner's
// double-pickup rule (mp_items_double_pickup) takes her copy back. A crop the harvest removes sends "gone", a regrowing one "cstate".
#macro MP_HARVEST_RACE_MS 3000
#macro MP_HARVEST_RADIUS 64 // drops scatter up to ~50 px from a bush (lab 07.12.2026: 50.6)
#macro MP_HARVEST_BUNDLE_MAX 8 // most items of one breakable or rock the race gives back (a bundle is random, her count is unknown to the host)
#macro MP_HARVEST_BLD_MAX 200 // most stacks of one removed building: its materials, its blueprint, every slot of the chests in it
#macro MP_HARVEST_SITE_RADIUS 96 // a building site's box drops where it stands, up to 51 px from the site's middle, and scatters 30 (blueprints.toml, drop_item.gml)
global.mp_site_owed    = {};  // joiner: item -> how many of it the settlements of a chest or a site did not find at hers (mp_chest_give_apply)
global.mp_harvest_cut  = {};  // host: own crop removals, mp_harvest_key -> { t, s, h }: time, h: a plant picked by hand, s: the number of the event that tells her of it, until she has heard it; m: see mp_site_note
global.mp_harvest_hand = {};  // mp_harvest_key of a ripe plant this player just picked -> true, until the scan sends it (mp_harvest_by_hand)
global.mp_harvest_drop = [];  // host: the partner's recent drops, { g, x, y, id, t, r, loc, di, c } (r: the room, mp_harvest_key; c: items in the stack)
global.mp_harvest_void = [];  // host: contested crops whose partner drops still come, { x, y, id, t, n, r }; b: larger stacks too; site: n counts items, not stacks (mp_site_void)
global.mp_site_lost    = {};  // host: mp_harvest_key of the corner of a site he took first -> true, until her building on it comes (mp_site_gone)
// The mine: loot there is each one's (E2, MpManager.gml mp_tick runs no item scan there), so her drops never reach the host and the race
// turns round: the joiner notes her own break and gives back her own bundle when the host's "gone" says he broke it too (GM-W05, lab 13).
#macro MP_HARVEST_FRESH_STEPS 180 // a stack made within ~3 s (obj_item wait_time starts at -50 and counts steps, obj_item.gml:51,218)
global.mp_harvest_own = [];   // joiner in the mine: her bundle of a noted break, { k, i, id, n, t }, a poof's item still to come { k, e, id, n, t }

function mp_harvest_key(_grid, _k) {
    return string(_grid.location_id) + "." + string(_grid.dyn_index) + ":" + _k;
}

// The head of the game's interact() (MpDay.gml mp_bed_interact; the sickle and the shovel on a ripe plant call it too): a ripe plant picked by this
// player, or by the host's child (MpKidsTask.gml, MpKidsFind.gml). Its event says so ("hv"). What an animal grazed or a tool destroyed gave no yield:
// it takes none of hers back, and hers grazed costs her no other plant.
function mp_harvest_by_hand(_node) {
    if mt_role() == "off" || !mp_is_crop_like(_node.object_id) || !can_interact(_node) { return; }
    global.mp_harvest_hand[$ mp_harvest_key(GRID, string(_node.top_left_x) + ":" + string(_node.top_left_y))] = true;
}

function mp_harvest_hand_take(_k) {
    var _key = mp_harvest_key(GRID, _k);
    var _h = global.mp_harvest_hand[$ _key] == true;
    struct_remove(global.mp_harvest_hand, _key);
    return _h;
}

// Host: she has applied our events up to _ack. A plant we picked and she had not heard of stays contested however long the link was down (lab pickup13
// 24.12.2026: 14 s, two tomatoes for one plant); her own events from before come with this ack or right after it, so the window starts now.
function mp_harvest_heard(_ack) {
    var _ks = struct_get_names(global.mp_harvest_cut);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _c = global.mp_harvest_cut[$ _ks[_i]];
        if _c.s != undefined && _c.s <= _ack { global.mp_harvest_cut[$ _ks[_i]] = { t: current_time(), s: undefined, h: true, m: _c[$ "m"] }; }
        else if _c.s == undefined && current_time() - _c.t > MP_HARVEST_RACE_MS { struct_remove(global.mp_harvest_cut, _ks[_i]); } // runs with every state of hers: only what counts stays
    }
}

// _s: the number of our event for it when it was picked by hand, else undefined.
function mp_harvest_note(_p, _s = undefined) {
    // a building site one removed and the other removed or built on gave its material and blueprint twice too (lab b16-heart 27.12.2026, pl-6 to pl-8)
    var _site = mp_site_of(_p[$ "node"]);
    if _site != undefined { mp_site_note_put(GRID, "b" + string(_p.cx) + ":" + string(_p.cy), _site); return; }
    var _cat = object_id_to_object_category(_p.oid);
    // a dug site is the same race (GM-W09), so is a barrel, crate or rock (GM-W05: Slash.gml:44, Pick.gml:171 drop their bundle once for whoever breaks it)
    var _mine = CURRENT_LOCATION_ID == LocationId.Dungeon; // there the joiner runs the race (above)
    // a building both removed gave its materials, its blueprint and its chests' contents twice (obj_farm_plate.gml:67-136, lab gaps16 25.12.2026)
    var _bld = _cat == ObjectCategory.Building;
    if mp_is_host() == _mine || (!_bld && _cat != ObjectCategory.Crop && _cat != ObjectCategory.DigSite && _cat != ObjectCategory.Breakable && _cat != ObjectCategory.Rock) { return; }
    if _bld { _s = global.mp_ev_seq; } // our "gone" for it, just sent: it counts until she has heard of it, however slow the link (mp_harvest_heard)
    var _k = string(_p.cx) + ":" + string(_p.cy);
    global.mp_harvest_cut[$ mp_harvest_key(GRID, _k)] = { t: current_time(), s: _s, h: _s != undefined };
    if _mine { mp_harvest_note_own(_k, _p.cx * 8, _p.cy * 8); }
}

// Joiner in the mine: her bundle of the break at cell key _k (px _px, _py) is the newest stacks near it, all made in one step (drop_item makes
// one stack per item: a crate gave wood and glass, lab 13 c1). The scan or the flush before the host's event notes it before the magnet can take it.
// A perk's extra ore comes out of a poof (item_from_critical_poof, Pick.gml:193-205, AriUtils.gml:196-240) whose stacks appear only at its
// image index 4 (obj_animation_effect.gml:31), maybe after this note: its drop_bundle is noted by item, the race settles it later.
// shortcut: a note taken after the poof popped sees the poof's stacks as the newest step and misses the bundle before it; upgrade if a lab shows it.
// A bomb breaks several objects in one step and the scan notes each (lab 12 gaps12b: the race over one rock voided all 11 stacks): a stack
// or poof near two of them belongs to the nearest break only. Field _f ("i" stack, "e" poof) value _v at distance _d from this break: true if
// this break is nearer than its noted one (that note goes) or it is not noted yet.
function mp_harvest_own_take(_l, _f, _v, _d) {
    for (var _j = array_length(_l) - 1; _j >= 0; _j--) {
        if _l[_j][$ _f] != _v { continue; }
        if _l[_j].d <= _d { return false; }
        array_delete(_l, _j, 1);
    }
    return true;
}

function mp_harvest_note_own(_k, _px, _py) {
    var _l = global.mp_harvest_own;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); }
    var _w = MP_HARVEST_FRESH_STEPS - 50;
    with obj_item { if self.wait_time < _w && point_distance(self.x, self.y, _px, _py) <= MP_HARVEST_RADIUS { _w = self.wait_time; } }
    with obj_item { // none if she rolled no drop
        var _d = point_distance(self.x, self.y, _px, _py);
        if self.wait_time == _w && _w < MP_HARVEST_FRESH_STEPS - 50 && _d <= MP_HARVEST_RADIUS && mp_harvest_own_take(_l, "i", self.id, _d) {
            array_push(_l, { k: _k, i: self.id, id: self.item_id, n: self.items.count(), t: current_time(), d: _d });
        }
    }
    with obj_animation_effect {
        var _d = point_distance(self.x, self.y, _px, _py);
        if self.image_idx_func != undefined && is_array(self[$ "drop_bundle"]) && _d <= MP_HARVEST_RADIUS && mp_harvest_own_take(_l, "e", self.id, _d) {
            for (var _j = 0; _j < array_length(self.drop_bundle); _j++) { array_push(_l, { k: _k, e: self.id, id: self.drop_bundle[_j].item_id, n: 1, t: current_time(), d: _d }); }
        }
    }
}

// Joiner in the mine: give back one noted item _e of her bundle at px _px, _py (from the ground, from her bag if she took it; a poof that has not
// popped yet drops nothing).
function mp_harvest_void_own(_e, _px, _py) {
    if _e[$ "e"] == undefined {
        if instance_exists(_e.i) { instance_destroy(_e.i); } else { ARI.inventory.remove(_e.id, _e.n); }
        return;
    }
    if instance_exists(_e.e) && _e.e.image_idx_func != undefined { _e.e.drop_bundle = undefined; return; } // its func drops nothing then (AriUtils.gml:221)
    var _s = undefined, _w = MP_HARVEST_FRESH_STEPS - 50;
    with obj_item {
        if self.item_id == _e.id && self.wait_time < _w && instance_exists(self.id) && point_distance(self.x, self.y, _px, _py) <= MP_HARVEST_RADIUS { _s = self.id; _w = self.wait_time; }
    }
    if _s != undefined { instance_destroy(_s); } else { ARI.inventory.remove(_e.id, _e.n); }
}

// Host: her stack _ev is his already: gone here and at hers, no yes for it (mp_items_pick_request).
function mp_harvest_void_drop(_ev, _inst) {
    if _inst != undefined { instance_destroy(_inst); }
    global.mp_items_taken[$ _ev.g] = { w: "h", t: current_time() };
    mp_emit_event({ k: "ipk", g: _ev.g, loc: _ev[$ "loc"], di: _ev[$ "di"] });
}

// _inst: her stack here, undefined in a room not loaded (_grid). true: it was a contested crop's yield and is gone.
function mp_harvest_note_drop(_ev, _inst, _grid = undefined) {
    if !mp_is_host() { return false; }
    // Bounced at hers (mp_scan_items) after he had taken it, by the race or into his bag. By its old id, never by place and crop: two of her drops can
    // bounce in one scan. mp_items_moved_ipk does the same at hers, but only while no world copy came between.
    var _w = is_string(_ev[$ "was"]) ? global.mp_items_taken[$ _ev.was] : undefined;
    if _w != undefined && _w.w == "h" { mp_harvest_void_drop(_ev, _inst); return true; }
    if !is_array(_ev[$ "its"]) || array_length(_ev.its) < 1 { return false; }
    var _one = array_length(_ev.its) == 1; // a yield falls one item to a stack (drop_item.gml): a larger stack is none, only a removed building gives those
    var _r = mp_harvest_key(_grid ?? GRID, "");
    var _it = _ev.its[0];
    var _id = is_struct(_it) ? _it[$ "item_id"] : undefined; // LiveItem.serialize (LiveItem.gml:307)
    _id = is_string(_id) ? _id : "";
    // Her drop of a crop both of us harvested: it comes after her "gone" (her scan sends the grid first), void it on arrival.
    var _v = global.mp_harvest_void;
    while array_length(_v) > 0 && current_time() - _v[0].t > MP_HARVEST_RACE_MS { array_delete(_v, 0, 1); }
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _site = _v[_i][$ "site"] == true;
        if _v[_i].r != _r || (!_one && _v[_i][$ "b"] != true) || (_v[_i].id != undefined && _v[_i].id != _id) || point_distance(_v[_i].x, _v[_i].y, _ev.x, _ev.y) > (_site ? MP_HARVEST_SITE_RADIUS : MP_HARVEST_RADIUS) { continue; }
        var _rest = _v[_i].n - (_site ? array_length(_ev.its) : 1); // only as many as that crop yields: a neighbour she harvests next is hers
        _v[_i].n = _rest;
        if _rest <= 0 { array_delete(_v, _i, 1); }
        if _rest < 0 { mp_site_give([[_id, -_rest]]); } // a larger stack of her own
        mp_harvest_void_drop(_ev, _inst);
        show_debug_message("[MT] voided the partner's drop of a crop both harvested");
        return true;
    }
    var _l = global.mp_harvest_drop;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); }
    for (var _i = array_length(_l) - 1; _i >= 0; _i--) { if _l[_i].g == _ev[$ "was"] { array_delete(_l, _i, 1); } } // it bounced: one drop, not two
    array_push(_l, { g: _ev.g, x: _ev.x, y: _ev.y, id: _id, t: current_time(), r: _r, loc: _ev[$ "loc"], di: _ev[$ "di"], c: array_length(_ev.its) });
    return false;
}

// A regrowing crop is harvested when its regrow cycle moves on (its node stays): the same note under "r" and its top-left cell.
function mp_harvest_note_regrow(_key, _old_sig, _node, _s = undefined) {
    if !mp_is_host() || !is_string(_old_sig) { return; }
    var _rk = mp_harvest_key(GRID, "r" + _key), _c = { t: current_time(), s: _s, h: _s != undefined }; // _s as in mp_harvest_note
    var _parts = string_split(_old_sig, "|");
    if object_id_to_object_category(_node.object_id) == ObjectCategory.Bush { // a bush is picked when its day count drops to 0
        if array_length(_parts) > 1 && _parts[1] != "0" && _node.day_count == 0 { global.mp_harvest_cut[$ _rk] = _c; }
        return;
    }
    // regrow_cycle is a boolean (Crops.gml:252): his second harvest of a regrowing crop leaves it true, only the day count falls to 0
    // (GM-W03: that was missed and both got the yield). Growing a day raises the day count, never lowers it.
    if array_length(_parts) > 2 && (_parts[2] != string(_node[$ "regrow_cycle"]) || (_node[$ "day_count"] == 0 && _parts[1] != "0")) { global.mp_harvest_cut[$ _rk] = _c; }
    // a managed wild patch (Crops.gml:247, 267) keeps stage and day count; its harvest only starts the regrow timer (GM-W08: both got the yield)
    if array_length(_parts) > 3 && _parts[3] == "undefined" && _node[$ "managed_timer"] != undefined { global.mp_harvest_cut[$ _rk] = _c; }
}

// The partner's harvest of a crop we harvested ourselves just now (her "gone" finds it gone here, her "cstate" finds the same state):
// key _k as noted, crop object _oid, its cell in px _px, _py. _hv: she picked it by hand; _grid: its room, undefined for the one he stands in.
// true: both had it. A plant only if both picked it by hand; what she has not heard of yet counts however old it is, all else for MP_HARVEST_RACE_MS
// (rocks and dig sites: any item counts there, after an outage that would take back what is hers alone).
function mp_harvest_race(_k, _oid, _px, _py, _hv = false, _grid = undefined) {
    _grid = _grid ?? GRID;
    // shortcut: for a dig site any partner drop within MP_HARVEST_RADIUS and MP_HARVEST_RACE_MS counts, newest first, so an unrelated or bonus drop
    // of hers can be taken back instead of her find (the host's own find always stays); upgrade by matching the item to what the site yields (GM-W09, MODLOG).
    // shortcut: a breakable or rock gives back up to MP_HARVEST_BUNDLE_MAX of her drops near it, so a neighbour she breaks within MP_HARVEST_RACE_MS
    // loses its drop too; upgrade by counting the items the host's own break dropped (GM-W05).
    // shortcut: for a removed building every stack she drops within MP_HARVEST_RADIUS of its middle counts until MP_HARVEST_RACE_MS after the race
    // (up to MP_HARVEST_BLD_MAX), also one she throws there or harvests beside it; upgrade by matching her stacks to what the host's own removal gave.
    var _cat = is_real(_oid) ? object_id_to_object_category(_oid) : undefined;
    var _bundle = _cat == ObjectCategory.Breakable || _cat == ObjectCategory.Rock;
    var _bld = _cat == ObjectCategory.Building; // all she dropped at its middle: any item, any stack (mp_harvest_note)
    var _dig = _bundle || _bld || _cat == ObjectCategory.DigSite; // any item, no prototype harvest
    var _mine = _grid == GRID && CURRENT_LOCATION_ID == LocationId.Dungeon;
    if mp_is_host() == _mine || !is_real(_oid) || (!_dig && !mp_is_crop_like(_oid)) { return false; }
    var _ck = mp_harvest_key(_grid, _k);
    var _c = global.mp_harvest_cut[$ _ck];
    if _c == undefined { return false; }
    struct_remove(global.mp_harvest_cut, _ck);
    if !_dig && !(_hv && _c.h) { return false; }
    if _c.s == undefined && current_time() - _c.t > MP_HARVEST_RACE_MS { return false; }
    if _mine { // the joiner: the host's break wins, her own bundle of it goes (from the ground, or from her bag if she took it)
        var _o = global.mp_harvest_own, _v = 0, _j = 0;
        while _j < array_length(_o) { // in noted order: the bundle's stacks go first, a poof's item then finds only its own stack
            if _o[_j].k != _k { _j++; continue; }
            mp_harvest_void_own(_o[_j], _px, _py);
            array_delete(_o, _j, 1);
            _v++;
        }
        if _v > 0 { show_debug_message("[MT] both broke the object at " + _k + " in the mine; voided " + string(_v) + " of my own drops"); return true; }
        var _f = 0; // fresh stacks near it: 0 = she rolled no drop, more = her drop came after the note and stays doubled
        with obj_item { if self.wait_time < MP_HARVEST_FRESH_STEPS - 50 && point_distance(self.x, self.y, _px, _py) <= MP_HARVEST_RADIUS { _f++; } }
        show_debug_message("[MT] both broke the object at " + _k + " in the mine; no drop of mine noted for it, " + string(_f) + " fresh stacks lie near it");
        return true;
    }
    var _h = _dig ? undefined : NODE_PROTOTYPES[_oid][$ "harvest"];
    if !_dig && _h == undefined { return false; }
    var _r = mp_harvest_key(_grid, "");
    var _name = _dig ? undefined : item_id_to_string(_h);
    var _yield = _bld ? MP_HARVEST_BLD_MAX : _bundle ? MP_HARVEST_BUNDLE_MAX : _dig ? 1 : (NODE_PROTOTYPES[_oid][$ "count"] ?? 1);
    if _bld { _px += NODE_PROTOTYPES[_oid].size.x * 4; _py += NODE_PROTOTYPES[_oid].size.y * 4; } // from its corner to its middle, where the game drops it all
    var _l = global.mp_harvest_drop;
    while array_length(_l) > 0 && current_time() - _l[0].t > MP_HARVEST_RACE_MS { array_delete(_l, 0, 1); } // old drops of hers are not this harvest
    var _n = 0;
    for (var _i = array_length(_l) - 1; _i >= 0; _i--) {
        var _d = _l[_i];
        if _n >= _yield || _d.r != _r || (_d.c > 1 && !_bld) || (_name != undefined && _d.id != _name) || point_distance(_d.x, _d.y, _px, _py) > MP_HARVEST_RADIUS { continue; }
        var _found = false;
        if _grid == GRID { with obj_item { if self[$ "mp_gid"] == _d.g { instance_destroy(); _found = true; } } }
        for (var _j = _grid.lost_items.count() - 1; _j >= 0; _j--) { if mp_lost_gid(_grid.lost_items.get(_j)) == _d.g { _grid.lost_items.remove(_j); _found = true; } }
        if _found || global.mp_recv_pickup[$ _d.g] != undefined || global.mp_picked_up[$ _d.g] != undefined {
            // Gone here (or she took it): her copy goes, or her double-pickup rule gives it back. Sent here, not by the scan,
            // which never saw a drop that came and went in one batch.
            if is_struct(global.mp_items_prev) { struct_remove(global.mp_items_prev, _d.g); }
            global.mp_items_taken[$ _d.g] = { w: "h", t: current_time() }; // his now, also what he had said yes to: no copy awards it, no second yes, and it goes if it bounced
            mp_emit_event({ k: "ipk", g: _d.g, loc: _d.loc, di: _d.di });
        } else if !_bld { // shortcut: a building's stack that is neither here nor known as picked up stays (its count is not known); upgrade if a lab shows one
            var _rm = _dig ? try_string_to_item_id(_d.id) : _h; // a find: the item she dug up, by its own name
            if _rm != undefined { ARI.inventory.remove(_rm, 1); } // we took her drop already: our own harvest stays
        }
        _n++;
        array_delete(_l, _i, 1);
    }
    if _n < _yield {
        var _vd = { x: _px, y: _py, id: _name, t: current_time(), n: _yield - _n, r: _r };
        if _bld { _vd.b = true; } // her larger stacks too (mp_harvest_note_drop)
        array_push(global.mp_harvest_void, _vd);
    }
    show_debug_message("[MT] both harvested the crop at " + _k + "; voided " + string(_n) + " of the partner's drops");
    return true;
}

// ---- a building site both act on before hearing of the other: the host's Build or Remove counts, once. What came out of it at hers goes back by item and
// count: she says what lay in her box, so nothing else she drops there is touched. What she changed in that box since is settled with her (mp_site_slot_late).

// _n is the box of a building site: the site's corner cell (tx, ty), its middle in px (x, y), what Build takes (cost: item -> count), its blueprint (bp).
function mp_site_of(_n) {
    if _n == undefined || _n[$ "building_box"] != true { return undefined; }
    var _tx = _n.blueprint_top_left_x, _ty = _n.blueprint_top_left_y, _p = BLUEPRINT_PROTOTYPES[_n.blueprint_id], _cost = {};
    var _ks = struct_get_names(_p.turn_in_box_recipe);
    for (var _i = 0; _i < array_length(_ks); _i++) { _cost[$ item_id_to_string(real(_ks[_i]))] = _p.turn_in_box_recipe[$ _ks[_i]]; } // keys are item ids (Blueprints.gml)
    return { tx: _tx, ty: _ty, x: (_tx + _p.size.x / 2) * 8, y: (_ty + _p.size.y / 2) * 8, cost: _cost, bp: _n[$ "blueprint_spawner"] };
}

// The "gone" _gv of a site's box _p gets bl: a building stands on that corner now, it was built and not removed; bx: what lay in the box before (item -> count).
function mp_site_mark(_gv, _p) {
    var _s = mp_site_of(_p[$ "node"]);
    if _s == undefined { return; }
    var _oid = GRID.node_object_id[GRID.node_index_for_cell(_s.tx, _s.ty)];
    _gv.bl = _oid != undefined && object_id_to_object_category(_oid) == ObjectCategory.Building;
    _gv.bx = mp_site_count(global.mp_chest_prev[$ string(_p.tlx) + ":" + string(_p.tly)] ?? []);
}

function mp_site_count(_sigs) {
    var _n = {};
    for (var _i = 0; _i < array_length(_sigs); _i++) {
        var _sl = json_parse(_sigs[_i]), _id = mp_slot_item_id(_sl);
        if _id != undefined { _n[$ _id] = (_n[$ _id] ?? 0) + _sl.count; }
    }
    return _n;
}

// Host: notes among his harvests, just told her with our last event. "b" and a box's cell: a site he took (mp_site_of); "l" and a corner: her building he
// refused (mp_bld_back). Undefined once she has heard of it and what she did before that is in.
function mp_site_note_put(_grid, _k, _m) {
    if mp_is_host() { global.mp_harvest_cut[$ mp_harvest_key(_grid, _k)] = { t: current_time(), s: global.mp_ev_seq, h: true, m: _m }; }
}

function mp_site_note(_grid, _k) {
    var _c = global.mp_harvest_cut[$ mp_harvest_key(_grid, _k)];
    return (_c == undefined || (_c.s == undefined && current_time() - _c.t > MP_HARVEST_RACE_MS)) ? undefined : _c.m;
}

// Host: _g ([item, count] each) that the game dropped at hers around px _x, _y is his already. Her stacks go, lying here (her drop can come a scan before
// the "gone") or still to come (mp_harvest_note_drop); any stack of that item will do, what one held too much she gets back.
function mp_site_void(_grid, _x, _y, _g) {
    var _r = mp_harvest_key(_grid, ""), _l = global.mp_harvest_drop;
    for (var _i = 0; _i < array_length(_g); _i++) {
        var _id = _g[_i][0], _n = _g[_i][1];
        for (var _j = array_length(_l) - 1; _j >= 0 && _n > 0; _j--) {
            var _d = _l[_j], _inst = undefined, _lies = false;
            if _d.id != _id || _d.r != _r || current_time() - _d.t > MP_HARVEST_RACE_MS || point_distance(_d.x, _d.y, _x, _y) > MP_HARVEST_SITE_RADIUS { continue; }
            if _grid == GRID { with obj_item { if self[$ "mp_gid"] == _d.g { _inst = self; _lies = true; } } }
            for (var _q = _grid.lost_items.count() - 1; _q >= 0; _q--) { if mp_lost_gid(_grid.lost_items.get(_q)) == _d.g { _grid.lost_items.remove(_q); _lies = true; } }
            if !_lies { continue; } // picked up since
            if is_struct(global.mp_items_prev) { struct_remove(global.mp_items_prev, _d.g); }
            mp_harvest_void_drop(_d, _inst);
            array_delete(_l, _j, 1);
            _n -= _d.c;
        }
        if _n < 0 { mp_site_give([[_id, -_n]]); }
        if _n > 0 { array_push(global.mp_harvest_void, { x: _x, y: _y, id: _id, t: current_time(), n: _n, r: _r, b: true, site: true }); }
    }
}

// Host: her "gone" of a site's box. _box: his; undefined: he took that site first, then all that came out at hers goes back, and a building of hers comes right
// behind and cannot stay unless his stands there (mp_bld_back). Else what his box has more (put in before she heard) goes to her, she may owe it from a slot both changed; what it has less he took out.
function mp_site_gone(_grid, _ev, _box) {
    var _k = "b" + string(_ev.cx) + ":" + string(_ev.cy), _s = (_box == undefined) ? mp_site_note(_grid, _k) : mp_site_of(_box);
    if !mp_is_host() || _s == undefined || !is_struct(_ev[$ "bx"]) { return; }
    struct_remove(global.mp_harvest_cut, mp_harvest_key(_grid, _k));
    var _his = (_box == undefined) ? {} : mp_site_count(mp_inventory_sigs(_box.inventory)), _ids = struct_get_names(_his), _hers = struct_get_names(_ev.bx), _g = [];
    for (var _i = 0; _i < array_length(_hers); _i++) { if _his[$ _hers[_i]] == undefined { array_push(_ids, _hers[_i]); } }
    for (var _i = 0; _i < array_length(_ids); _i++) {
        var _id = _ids[_i], _iid = try_string_to_item_id(_id), _n = _ev.bx[$ _id] ?? 0;
        if _iid == undefined || !is_real(_n) || floor(_n) != _n || _n < 0 { continue; }
        var _more = (_his[$ _id] ?? 0) - _n;
        if _more > 0 { mp_site_give([[_id, _more]]); }
        if _more >= 0 { continue; }
        var _out = min(-_more, max(0, _n - (_ev[$ "bl"] == true ? (_s.cost[$ _id] ?? 0) : 0))); // from what fell out at hers, the rest is in his bag
        array_push(_g, [_id, _out]);
        if _box != undefined && -_more > _out { ARI.inventory.remove(_iid, -_more - _out); }
    }
    if _box == undefined {
        if _ev[$ "bl"] == true { global.mp_site_lost[$ mp_harvest_key(_grid, string(_s.tx) + ":" + string(_s.ty))] = true; }
        else if is_string(_s.bp) { array_push(_g, [_s.bp, 1]); }
    }
    mp_site_void(_grid, _s.x, _s.y, _g);
}

// Host: her building _obj stands on such a site. Once: the next one on that corner is an ordinary one.
function mp_site_lost_take(_grid, _obj) {
    var _k = mp_harvest_key(_grid, string(_obj.top_left_x) + ":" + string(_obj.top_left_y));
    var _lost = global.mp_site_lost[$ _k] == true;
    struct_remove(global.mp_site_lost, _k);
    return _lost;
}

// Host: her "gone" of a building he had refused; true: she took it away before she heard. It never stood here, and what the game gave her for it is his already.
function mp_site_refused(_grid, _ev) {
    var _k = "l" + string(_ev.cx) + ":" + string(_ev.cy), _m = mp_site_note(_grid, _k);
    if _m == undefined || _m.oid != _ev[$ "oid"] { return false; }
    struct_remove(global.mp_harvest_cut, mp_harvest_key(_grid, _k));
    mp_site_void(_grid, _m.x, _m.y, _m.g);
    return true;
}

// Host: her change of a slot of a site's box he has emptied by his own Build or Remove (link down: she filled it meanwhile). It counts on top of what his
// box held, and her box is gone or goes back whole (mp_site_gone): her own part is settled with her now, as in a chest race (mp_chest_slot_race).
function mp_site_slot_late(_grid, _ev) {
    if mp_site_note(_grid, "b" + string(_ev[$ "tx"]) + ":" + string(_ev[$ "ty"])) == undefined || !is_string(_ev[$ "fr"]) { return; }
    var _f = json_parse(_ev.fr);
    if !mp_cslot_ok(_f) || !mp_cslot_ok(_ev[$ "sl"]) { return; }
    var _fi = mp_slot_item_id(_f), _si = mp_slot_item_id(_ev.sl), _g = [];
    if _fi == _si { if _fi != undefined && _ev.sl.count != _f.count { array_push(_g, [_fi, _ev.sl.count - _f.count]); } }
    else {
        if _fi != undefined { array_push(_g, [_fi, -_f.count]); }
        if _si != undefined { array_push(_g, [_si, _ev.sl.count]); }
    }
    if array_length(_g) > 0 { mp_site_give(_g, mt_sorter_key(_ev[$ "loc"], _ev[$ "di"], _ev.tx, _ev.ty) + ":" + string(_ev.si)); }
}

// Host: a settlement of a site with her, _g as in mp_chest_give_apply (sb: it pays what she owes first).
function mp_site_give(_g, _ky = undefined) {
    mp_emit_event({ k: "cgive", g: _g, ky: _ky, sb: true, cid: global.mp_ev_session + "." + string(global.mp_ev_seq + 1) });
}
