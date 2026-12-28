// Machine requests (GM-W16): a factory node (apiary, terrarium...) wants one item (production_request); giving it pops the item, drops a
// reward and clears the request (Furniture.gml give_item). The host decides, like the fish trap and item pickup: her give is an ask
// ("mgq", claim token ce plus a number of its own), the host rolls the reward, clears his node and answers ("mga"); the item she popped is held until then and
// goes back on a no, a drop of the link or a world copy (mt_cl_end). His own give tells her node ("mgd"). The request itself comes with the
// world copy (create_grid_serialization_data: production_request, production_tier, every grid), so a new day and a rejoin carry it.
// An ask that ended before his yes (item back) is kept: the yes, when it comes, takes the item again and pays the reward, once (mp_mreq_late).
// shortcut: no such item in her bag by then (sold, given away, on the ground): the reward goes unclaimed; the request is gone for both, never doubled.

#macro MT_MREQ_MS 30000 // an ask without an answer ends here (MpClaims.gml mt_cl_frame)

global.mp_mreq_pending = undefined; // joiner: { tok, tx, ty, oid, req, item, at }
global.mp_mreq_ended = {}; // joiner: tok -> item id of her asks that ended without his answer (mp_mreq_late)
global.mp_mreq_n = 0; // joiner: her asks so far. A partial copy ends no claim, so the claim token alone is the same for two asks

function mp_mreq_toast(_key) { mp_prog_ftrap_toast(_key); }

// The machine the event names, or undefined when it is not a factory node of that object (trust boundary: partner data).
function mp_mreq_node(_grid, _ev) {
    if (!is_struct(_ev) || !mt_is_number(_ev[$ "tx"]) || !mt_is_number(_ev[$ "ty"]) || !mt_is_number(_ev[$ "oid"])) { return undefined; }
    if (floor(_ev.tx) != _ev.tx || floor(_ev.ty) != _ev.ty) { return undefined; }
    var _ni = _grid.try_node_index_for_cell(_ev.tx, _ev.ty);
    if (_ni == undefined) { return undefined; }
    var _node = _grid.node_parent[_ni];
    if (_node == undefined || _node.object_id != _ev.oid || !is_struct(_node[$ "prototype"]) || !is_struct(_node.prototype[$ "factory"])) { return undefined; }
    return _node;
}

// What the game's give_item sets at the end; the bubble and the interaction follow the node (obj_node_renderer.gml, the interaction's condition).
function mp_mreq_clear(_node) {
    _node.production_request = undefined;
    _node.day_count = 0;
    var _r = _node[$ "renderer"];
    if (_r != undefined && instance_exists(_r)) { _r.sprite_index = _node.prototype.factory.bounce_sprite; }
}

// Host: her ask. The request must still be there and the one she gave; the first ask or give clears it, so the reward comes once.
function mp_mreq_request(_grid, _ev) {
    if (!mp_is_host()) { return false; }
    var _node = mp_mreq_node(_grid, _ev);
    var _ok = _node != undefined && _node[$ "production_request"] != undefined && _node.production_request == _ev[$ "req"];
    var _rw = undefined, _hc = false;
    if (_ok) {
        try {
            var _arr = _node.prototype.factory.rewards_map[_node.production_tier];
            _rw = _arr[irandom(array_length(_arr) - 1)];
            _hc = _node.prototype.object_id == ObjectId.Apiary && chance_percent(15);
        } catch (_e) { _ok = false; mp_prog_err("machine_reward", _e); }
    }
    if (_ok) { mp_mreq_clear(_node); }
    mp_emit_event({ k: "mga", ok: _ok, rw: _rw, hc: _hc, req: _ev[$ "req"], tx: _ev[$ "tx"], ty: _ev[$ "ty"], oid: _ev[$ "oid"], loc: _ev[$ "loc"], di: _ev[$ "di"], ce: _ev[$ "ce"] });
    return false;
}

// Joiner: the host's answer. Yes: the item is spent, the reward he rolled drops at the machine. No: the item comes back.
// A yes to an ask that ended meanwhile (a world copy built before it): the wish he cleared goes here too, and mp_mreq_late pays it.
// It comes again after a copy built before it (no once-only event, MpMutations.gml mp_ev_person_once; lab masch3): the first time settled the ask, so only the wish goes.
function mp_mreq_answer(_grid, _ev) {
    var _p = global.mp_mreq_pending;
    if (mp_is_host() || typeof(_ev[$ "ok"]) != "bool") { return false; }
    if (!is_struct(_p) || !mt_cl_answer_ok(_ev, _p.tok) || _ev[$ "tx"] != _p.tx || _ev[$ "ty"] != _p.ty || _ev[$ "oid"] != _p.oid) {
        var _old = _ev.ok ? mp_mreq_node(_grid, _ev) : undefined;
        if (_old != undefined && _old[$ "production_request"] != undefined && _old.production_request == _ev[$ "req"]) { mp_mreq_clear(_old); }
        mp_mreq_late(_ev);
        return false;
    }
    global.mp_mreq_pending = undefined;
    if (!mp_mreq_paid(_ev)) { mp_prog_ftrap_refund(_p); mp_mreq_late(_p[$ "late"]); mp_mreq_toast("machine_not_ready"); return false; }
    _p.item = undefined;
    var _node = mp_mreq_node(_grid, _ev);
    var _r = (_node != undefined) ? _node[$ "renderer"] : undefined;
    if (_node != undefined) { mp_mreq_clear(_node); }
    var _x = (_r != undefined && instance_exists(_r)) ? _r.x : obj_ari.x; // she walked off: it drops at her feet
    var _y = (_r != undefined && instance_exists(_r)) ? _r.y : obj_ari.y;
    drop_item(_ev.rw, _x, _y);
    if (_ev[$ "hc"] == true) { drop_item(ItemId.Honeycomb, _x, _y); }
    TANGO.play("SoundEffects/Inventory/RewardDropAddition");
    mp_mreq_late(_p[$ "late"]);
    return false;
}

// A yes with a reward the game has (trust boundary: partner data).
function mp_mreq_paid(_ev) {
    return _ev[$ "ok"] == true && mt_is_number(_ev[$ "rw"]) && _ev.rw >= 0 && _ev.rw < array_length(ITEM_PROTOTYPES);
}

// Joiner: his answer to an ask that has ended. A yes is paid now: her item is taken again, the reward goes into her bag. Also for a yes the
// copy's mark has passed (MpMutations.gml mp_apply_player_events). The entry goes with it, so it counts once. _left as in mp_prog_ftrap_refund.
function mp_mreq_late(_ev, _left = false) {
    if (mp_is_host() || !is_struct(_ev) || !is_string(_ev[$ "ce"]) || !instance_exists(obj_ari)) { return; }
    var _req = global.mp_mreq_ended[$ _ev.ce];
    if (_req == undefined) { return; }
    var _has = ARI.inventory.item_id_quantity(_req) > 0;
    var _p = global.mp_mreq_pending;
    if (!_has && is_struct(_p) && _p.req == _req) { _p.late = _ev; return; } // her last one is held for a second ask: when that ends
    struct_remove(global.mp_mreq_ended, _ev.ce);
    if (!_has || !mp_mreq_paid(_ev)) { return; }
    ARI.inventory.remove(_req, 1);
    mp_chest_give(_ev.rw, 1, _left);
    if (_ev[$ "hc"] == true) { mp_chest_give(ItemId.Honeycomb, 1, _left); }
    TANGO.play("SoundEffects/Inventory/RewardDropAddition");
}

// Joiner: the host gave it himself. Her node follows; a give of hers in flight then gets a no and the item back.
function mp_mreq_done(_grid, _ev) {
    if (mt_role() != "join") { return false; }
    var _node = mp_mreq_node(_grid, _ev);
    if (_node != undefined && _node[$ "production_request"] != undefined) { mp_mreq_clear(_node); }
    return false;
}

// The ask ends without an answer (MpClaims.gml): the item comes back. No player yet: next frame.
function mp_mreq_end(_left = false) { // _left as in mp_prog_ftrap_refund
    var _p = global.mp_mreq_pending;
    if (!is_struct(_p) || !instance_exists(obj_ari)) { return; }
    mp_prog_ftrap_refund(_p, _left);
    global.mp_mreq_pending = undefined;
    global.mp_mreq_ended[$ _p.tok] = _p.req;
    mp_mreq_late(_p[$ "late"], _left);
}

// The registered "misc_local/give_item" callback, bound to its interaction (mp_mreq_install).
function mp_mreq_callback() {
    var _node = self[$ "__mt_node"];
    var _orig = self[$ "__mt_mreq_original"];
    if (_node == undefined || _orig == undefined) { return; }
    if (mt_role() != "join") {
        if (_node[$ "production_request"] == undefined) { return; } // her give was answered a moment ago
        try { _orig(); } catch (_e) { mp_prog_err("machine_give", _e); return; }
        if (mt_role() == "host" && _node[$ "production_request"] == undefined) { mp_emit_event({ k: "mgd", tx: _node.top_left_x, ty: _node.top_left_y, oid: _node.object_id }); }
        return;
    }
    if (is_struct(global.mp_mreq_pending)) { return; } // one ask at a time
    var _held = ARI.held_item();
    if (!is_struct(global.mp_partner) || global.mp_partner[$ "whost"] != true || mp_local_only() || _held == undefined
        || _node[$ "production_request"] == undefined || _held.item_id != _node.production_request) { mp_mreq_toast("machine_not_ready"); return; } // without the host her own give would pay twice
    var _slot = ARI.inventory.slot(ARI.held_item_index);
    if (_slot.item == undefined || _slot.item.item_id != _held.item_id || _slot.count <= 0) { return; }
    var _tok = mt_cl_tok() + "." + string(++global.mp_mreq_n); // the host only echoes it
    global.mp_mreq_pending = { tok: _tok, tx: _node.top_left_x, ty: _node.top_left_y, oid: _node.object_id, req: _held.item_id, item: _slot.pop(), at: current_time() };
    mp_emit_event({ k: "mgq", tx: _node.top_left_x, ty: _node.top_left_y, oid: _node.object_id, req: _held.item_id, ce: _tok });
    mp_mreq_toast("machine_wait");
}

// Wraps the give interaction of every machine that has one (it exists while the node has a request), once.
function mp_mreq_install() {
    for (var _i = 0; _i < FACTORIES.count(); _i++) {
        var _node = FACTORIES.get(_i);
        var _r = _node[$ "renderer"];
        if (_r == undefined || !instance_exists(_r) || _r[$ "interactions"] == undefined) { continue; }
        for (var _j = 0; _j < _r.interactions.count(); _j++) {
            var _it = _r.interactions.get(_j);
            if (_it[$ "local_key"] != "misc_local/give_item" || _it[$ "__mt_mreq_original"] != undefined) { continue; }
            _it.__mt_node = _node;
            _it.__mt_mreq_original = _it.callback;
            _it.callback = method(_it, mp_mreq_callback);
        }
    }
}
