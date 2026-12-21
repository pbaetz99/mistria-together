// One outgoing treat at a time. The owner remembers the last decision per
// sender and save. Both keep sending their state until the sender has seen
// an answer. Removing the treat and recording the pending offer belong to
// the same game save, as do the owner's hearts and the decision.
#macro MP_PET_FEED_PEERS 128
#macro MP_PET_FEED_FACT "mt_pet_feed_generation"

function mp_pet_feed_new(_channel = "") {
    return { channel: _channel, seq: 0, pending: undefined, decisions: {}, candidates: undefined };
}
global.mp_pet_feed = global[$ "mp_pet_feed"] ?? mp_pet_feed_new();

function mp_pet_feed_token(_s) {
    if (!is_string(_s) || string_length(_s) < 8 || string_length(_s) > 32) { return false; }
    for (var _i = 1; _i <= string_length(_s); _i++) {
        if (string_pos(string_char_at(_s, _i), "0123456789abcdef") == 0) { return false; }
    }
    return true;
}

function mp_pet_feed_offer_ok(_q) {
    if (!is_struct(_q) || !mp_pet_feed_token(_q[$ "to"]) || !mp_pet_feed_token(_q[$ "channel"])) { return false; }
    return mt_is_number(_q[$ "seq"]) && floor(_q.seq) == _q.seq && _q.seq > 0 && _q.seq < 2147483647
        && mt_is_number(_q[$ "day"]) && mt_is_number(_q[$ "loc"]) && mt_is_number(_q[$ "di"])
        && is_string(_q[$ "farm"]) && string_length(_q.farm) > 0 && string_length(_q.farm) <= 64
        && is_string(_q[$ "item"]) && string_length(_q.item) <= 64;
}

function mp_pet_can_feed(_ghost) {
    var _p = _ghost.mp_pose;
    if (!_ghost.visible || !is_struct(_p) || _p[$ "touch"] != true || _p[$ "fed"] != false || !is_string(_p[$ "feed_farm"])
        || global.mp_pet_feed.pending != undefined || !mp_partner_awake() || !mp_pet_room_ok()
        || mp_scene_id() != "" || !ari_can_talk() || ARI.held_animal_id != undefined || obj_ari.is_mounted()) { return false; }
    var _item = ARI.held_item();
    return _item != undefined && _item.prototype.pet_treat != undefined
        && _item.prototype.pet_treat.pet_kinds[_ghost.mp_pet.pet_kind()];
}

function mp_pet_feed_offer(_ghost) {
    if (!mp_pet_can_feed(_ghost) || !mp_pet_feed_token(_ghost.mp_peer)) { return; }
    var _box = global.mp_pet_feed;
    if (_box.seq >= 2147483646) { return; }
    if (_box.channel == "") { _box.channel = mp_random_hex(12); }
    var _item = ARI.held_item();
    var _offer = { to: _ghost.mp_peer, channel: _box.channel, seq: _box.seq + 1,
        day: CALENDAR.time, loc: CURRENT_LOCATION_ID, di: CURRENT_DYN_INDEX ?? -1,
        farm: _ghost.mp_pose.feed_farm, item: item_id_to_string(_item.item_id) };
    var _refund = _item.serialize();
    if (ARI.inventory.slot(ARI.held_item_index).pop() == undefined) { return; }
    _box.seq = _offer.seq;
    _box.pending = { offer: _offer, item: _refund };
    obj_ari.enter_action_animation(_ghost.x, _ghost.y);
    mp_pet_feed_toast("pet_feed_wait");
}

function mp_pet_feed_toast(_key) {
    if (ANCHOR.get_menu(Menu.InfoToasts) != undefined) { create_notification(ANCHOR.wrap_for_local(mt_str(_key))); }
}

function mp_pet_feed_apply_offer(_offer, _peer) {
    var _pet = mp_pet_packet();
    if (_pet == undefined || !_pet.touch || _pet.fed || !is_struct(_peer) || _peer[$ "zz"] == true || mp_scene_id() != ""
        || !mp_pet_pat_matches(_offer, _peer, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX ?? -1, CALENDAR.time, _pet.x, _pet.y)) {
        return false;
    }
    var _item_id = try_string_to_item_id(_offer.item);
    if (_item_id == undefined) { return false; }
    var _item = new LiveItem(_item_id);
    var _treat = _item.prototype.pet_treat;
    if (_treat == undefined || !_treat.pet_kinds[PET.pet_kind()]) { return false; }
    PET.feed(_item);
    PET.has_eaten = true;
    try {
        var _in = PET.instance;
        _in.bark_emitter.emit(BarkId.Music, BarkType.Thought, true);
        if (SETTINGS.get("sound_animals")) { TANGO.play(PET.positive_react_tango_event_name(), _in.x, _in.y); }
        _in.create_animal_currency_dance(_treat.tier + 1, false);
    } catch (_e) { mp_prog_err("pet_feed_react", _e); }
    return true;
}

function mp_pet_feed_matches_answer(_pending, _pid, _answer, _me) {
    if (!is_struct(_pending) || !is_struct(_answer) || typeof(_answer[$ "ok"]) != "bool") { return false; }
    var _q = _pending.offer;
    return _q.to == _pid && _answer[$ "to"] == _me && _answer[$ "channel"] == _q.channel
        && _answer[$ "seq"] == _q.seq && _answer[$ "farm"] == _q.farm;
}

function mp_pet_feed_item(_raw, _expected) {
    if (!is_struct(_raw) || !is_string(_raw[$ "item_id"]) || _raw.item_id != _expected) { return undefined; }
    var _id = try_string_to_item_id(_expected);
    if (_id == undefined) { return undefined; }
    var _item = undefined;
    try { _item = deserialize_live_item(_raw); } catch (_e) { return undefined; }
    if (_item == undefined || _item.item_id != _id) { return undefined; }
    return _item;
}

function mp_pet_feed_read(_peer) {
    if (!is_struct(_peer) || !instance_exists(obj_ari) || mp_local_only()) { return; }
    var _pid = _peer[$ "player_id"], _wire = _peer[$ "pfed"];
    if (!mp_pet_feed_token(_pid) || !is_struct(_wire) || _wire[$ "v"] != 1) { return; }
    var _box = global.mp_pet_feed, _me = mp_client_id();
    var _answer = _wire[$ "a"];
    if (mp_pet_feed_matches_answer(_box.pending, _pid, _answer, _me)) {
        if (!_answer.ok) {
            var _item = mp_pet_feed_item(_box.pending.item, _box.pending.offer.item);
            if (_item == undefined) { return; }
            ARI.give_item(_item, 1);
        }
        _box.pending = undefined;
        mp_pet_feed_toast(_answer.ok ? "pet_feed_ok" : "pet_feed_back");
    }
    var _offer = _wire[$ "q"];
    if (!mp_pet_feed_offer_ok(_offer) || _offer.to != _me || _offer.farm != mp_ich_save_ident()) { return; }
    var _key = _pid + "/" + _offer.channel;
    var _prior = _box.decisions[$ _key];
    if (_prior != undefined && _prior.seq >= _offer.seq) { return; }
    if (_prior == undefined && array_length(struct_get_names(_box.decisions)) >= MP_PET_FEED_PEERS) { return; }
    var _ok = mp_pet_feed_apply_offer(_offer, _peer);
    _box.decisions[$ _key] = { to: _pid, channel: _offer.channel, seq: _offer.seq, farm: _offer.farm, ok: _ok };
}

function mp_pet_feed_publish(_s) {
    _s.pfed = mp_pet_feed_wire();
}

function mp_pet_feed_wire() {
    var _box = global.mp_pet_feed;
    var _p = global.mp_partner;
    var _pending = _box.pending;
    var _q = _pending != undefined && is_struct(_p) && _pending.offer.to == _p[$ "player_id"] ? _pending.offer : undefined;
    var _their = is_struct(_p) && is_struct(_p[$ "pfed"]) ? _p.pfed[$ "q"] : undefined;
    var _a = undefined;
    if (mp_pet_feed_offer_ok(_their) && _their.to == mp_client_id() && _their.farm == mp_ich_save_ident()
        && mp_pet_feed_token(_p[$ "player_id"])) {
        _a = _box.decisions[$ (_p.player_id + "/" + _their.channel)];
        if (_a == undefined && array_length(struct_get_names(_box.decisions)) >= MP_PET_FEED_PEERS) {
            _a = { to: _p.player_id, channel: _their.channel, seq: _their.seq, farm: _their.farm, ok: false };
        }
    }
    return _q != undefined || _a != undefined ? { v: 1, q: _q, a: _a } : undefined;
}

function mp_pet_feed_save() {
    var _box = global.mp_pet_feed;
    return _box.channel == "" && array_length(struct_get_names(_box.decisions)) == 0 ? undefined
        : json_parse(json_stringify({ channel: _box.channel, seq: _box.seq, pending: _box.pending, decisions: _box.decisions }));
}

function mp_pet_feed_load(_data) {
    var _in = is_struct(_data) ? _data[$ "pet_feed"] : undefined;
    var _box = mp_pet_feed_new();
    if (is_struct(_in)) {
        if (mp_pet_feed_token(_in[$ "channel"]) && mt_is_number(_in[$ "seq"]) && floor(_in.seq) == _in.seq
            && _in.seq >= 0 && _in.seq < 2147483647) {
            _box.channel = _in.channel;
            _box.seq = _in.seq;
            var _pending = _in[$ "pending"];
            if (is_struct(_pending) && mp_pet_feed_offer_ok(_pending[$ "offer"]) && _pending.offer.channel == _box.channel
                && _pending.offer.seq == _box.seq) {
                var _item = mp_pet_feed_item(_pending[$ "item"], _pending.offer.item);
                if (_item != undefined && string_byte_length(json_stringify(_pending.item)) <= 4096) {
                    _box.pending = { offer: _pending.offer, item: _pending.item };
                }
            }
        }
        if (is_struct(_in[$ "decisions"])) {
            var _ids = struct_get_names(_in.decisions);
            for (var _i = 0; _i < min(array_length(_ids), MP_PET_FEED_PEERS); _i++) {
                var _a = _in.decisions[$ _ids[_i]];
                if (!is_struct(_a) || !mp_pet_feed_token(_a[$ "to"]) || !mp_pet_feed_token(_a[$ "channel"])
                    || typeof(_a[$ "ok"]) != "bool" || !mt_is_number(_a[$ "seq"]) || floor(_a.seq) != _a.seq
                    || _a.seq <= 0 || _a.seq >= 2147483647 || _ids[_i] != _a.to + "/" + _a.channel
                    || _a[$ "farm"] != mp_ich_save_ident()) { continue; }
                _box.decisions[$ _ids[_i]] = { to: _a.to, channel: _a.channel, seq: _a.seq, farm: _a.farm, ok: _a.ok };
            }
        }
    }
    global.mp_pet_feed = _box;
}

function mp_pet_feed_on_load(_ctx) {
    mp_pet_feed_load(undefined);
    try { global.mp_pet_feed.candidates = mp_slot_generations(_ctx[$ "save_path"], "petfeed"); }
    catch (_e) { mp_prog_err("pet_feed_load", _e); }
    mp_pet_feed_settle();
}

function mp_pet_feed_settle() {
    var _candidates = global.mp_pet_feed.candidates;
    if (_candidates != undefined) {
        mp_pet_feed_load({ pet_feed: mp_slot_pick(_candidates, T2R.read(MP_PET_FEED_FACT)) });
    }
}

function mp_pet_feed_on_save(_ctx) {
    try {
        mp_pet_feed_settle();
        if (!mp_slot_write(_ctx[$ "save_path"], "petfeed", MP_PET_FEED_FACT, mp_pet_feed_save())) {
            mmapi_log_warn(MT_MOD, "Pet treat status could not be saved.");
        }
    } catch (_e) { mp_prog_err("pet_feed_save", _e); }
}
