// The host sells the shared bin (MpDay.gml). The joiner's vanilla receipt is
// built from an empty bin. Transfer the actual receipt and use it for the UI
// only: the pending renown list and the nightly reward sequence stay local.
#macro MP_EOD_WIRE_MAX 98304
#macro MP_EOD_ROWS_MAX 4096
#macro MP_EOD_RENOWN_MAX 256
#macro MP_EOD_GOLD_MAX 999999999
#macro MP_EOD_WAIT_MS 6000

function mp_eod_reset() {
    var _rt = __mt_runtime();
    _rt.eod_receipt = undefined;
    _rt.eod_source = undefined;
}

function mp_eod_publish(_s) {
    if !mp_is_host() { return; }
    _s.eodv = 1;
    var _rt = __mt_runtime();
    var _menu = ANCHOR.get_menu(Menu.Eod);
    if _menu != undefined && _menu != _rt[$ "eod_source"] && _menu[$ "items_sold"] != undefined {
        var _sold = _menu.items_sold.values();
        var _rows = [];
        for (var _i = 0; _i < array_length(_sold); _i++) {
            array_push(_rows, { it: _sold[_i].live_item.serialize(), n: _sold[_i].count });
        }
        var _r = { day: CALENDAR.time, g: _menu.gold_earned, r: _menu.renown_earned, rows: _rows,
            renown: ARI.pending_renown_entries.map_to(serialize_renown_entry).to_array() };
        if string_byte_length(json_stringify(_r)) > MP_EOD_WIRE_MAX {
            _r = { day: CALENDAR.time, unavailable: true };
        }
        _rt.eod_source = _menu;
        _rt.eod_receipt = _r;
    }
    var _last = _rt[$ "eod_receipt"];
    // Keep it through the next morning so the joiner can still read it if the
    // host taps Next Day as soon as the button unlocks.
    _s.eod = is_struct(_last) && CALENDAR.time - _last.day >= 0 && CALENDAR.time - _last.day <= days(1) ? _last : undefined;
}

function mp_eod_receipt_for_day(_peer, _day) {
    if !is_struct(_peer) || _peer[$ "whost"] != true { return undefined; }
    var _r = _peer[$ "eod"];
    if !is_struct(_r) || _r[$ "day"] != _day { return undefined; }
    return _r;
}

// The host's fade finishes after his sleep flag arrives. Keep the receipt on
// screen long enough to show his sale, with a bound if that packet never comes.
function mp_eod_waiting_for_receipt(_menu, _peer, _day, _now) {
    if (_menu == undefined || !is_struct(_peer) || _peer[$ "eodv"] != 1 || _peer[$ "whost"] != true
        || mp_eod_receipt_for_day(_peer, _day) != undefined || _peer[$ "cal"] > _day) { return false; }
    if _menu[$ "mp_eod_wait_at"] == undefined { _menu.mp_eod_wait_at = _now; }
    return _now - _menu.mp_eod_wait_at < MP_EOD_WAIT_MS;
}

// The host's receipt crosses the wire: bounded numbers, known items, a known renown type with its one field each; anything else drops
// the whole receipt (the joiner then keeps her own empty one).
function mp_eod_num_ok(_v, _max) {
    return mt_is_number(_v) && _v >= 0 && _v <= _max;
}

function mp_eod_renown(_v) {
    if !is_array(_v) || array_length(_v) > MP_EOD_RENOWN_MAX { return undefined; }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _e = _v[_i];
        if !is_struct(_e) || !is_string(_e[$ "type"]) { return undefined; }
        if _e.type == "gold" && mp_eod_num_ok(_e[$ "gold"], MP_EOD_GOLD_MAX) { array_push(_o, { type: "gold", gold: _e.gold }); }
        else if _e.type == "museum_donation" && is_string(_e[$ "item"]) && try_string_to_item_id(_e.item) != undefined { array_push(_o, { type: "museum_donation", item: _e.item }); }
        else if _e.type == "quest" && is_string(_e[$ "quest_key"]) && string_length(_e.quest_key) <= 64 { array_push(_o, { type: "quest", quest_key: _e.quest_key }); }
        else { return undefined; }
    }
    return _o;
}

function mp_eod_decode(_r) {
    if !mp_eod_num_ok(_r[$ "g"], MP_EOD_GOLD_MAX) || !mp_eod_num_ok(_r[$ "r"], MP_EOD_GOLD_MAX) { return undefined; }
    var _rows = _r[$ "rows"];
    if !is_array(_rows) || array_length(_rows) > MP_EOD_ROWS_MAX { return undefined; }
    var _re = mp_eod_renown(_r[$ "renown"]);
    if _re == undefined { return undefined; }
    var _sold = Map();
    for (var _i = 0; _i < array_length(_rows); _i++) {
        var _row = _rows[_i];
        if !is_struct(_row) || !mp_eod_num_ok(_row[$ "n"], 1000000) || _row.n < 1 || floor(_row.n) != _row.n { return undefined; }
        var _it = _row[$ "it"];
        if !is_struct(_it) || !is_string(_it[$ "item_id"]) || try_string_to_item_id(_it.item_id) == undefined { return undefined; }
        _sold.insert(string(_i), { live_item: deserialize_live_item(_it), count: _row.n });
    }
    return { day: _r.day, gold: _r.g, renown: _r.r, sold: _sold, entries: ListFromArray(_re).map(deserialize_renown_entry) };
}

// Each currency icon has one text node showing the amount in vanilla
// EodMenu.spawn_menu_nodes. Find it by its sprite, not by child order.
function mp_eod_total(_box, _sprite, _amount) {
    if _box == undefined { return; }
    for (var _i = 0; _i < array_length(_box.children); _i++) {
        var _icon = _box.children[_i];
        if _icon[$ "sprite"] != _sprite { continue; }
        for (var _j = 0; _j < array_length(_icon.children); _j++) {
            var _node = _icon.children[_j];
            if _node.type == NodeId.Text { _node.set_text(_amount); return; }
        }
    }
}

function mp_eod_show_receipt(_menu, _r) {
    if _r.gold == 0 && _r.renown == 0 { // nothing to show, as vanilla (EodMenu.gml:317); built on a page that is off, the frame of its list stayed on the screen
        _menu.receipt_backplate.set_enabled(false);
        return;
    }
    var _sold = _menu.items_sold;
    var _renown = ARI.pending_renown_entries;
    var _pilot = ANCHOR.get_active_pilot();
    _menu.items_sold = _r.sold;
    ARI.pending_renown_entries = _r.entries;
    var _error = undefined;
    try { _menu.build_receipt(); } catch (_e) { _error = _e; }
    ARI.pending_renown_entries = _renown;
    _menu.items_sold = _sold;
    if _pilot == undefined { ANCHOR.release_active_pilot(); } else { ANCHOR.set_active_pilot(_pilot); }
    if _error != undefined { mp_prog_err("eod_receipt", _error); return; }
    _menu.receipt_backplate.set_enabled(true); // her bin was empty: vanilla left the page off
    mp_eod_total(_menu[$ "gold_box"], spr_ui_eod_summary_icon_tesserae, _r.gold);
    mp_eod_total(_menu[$ "renown_box"], spr_ui_eod_summary_icon_renown, _r.renown);
}

function mp_eod_read() {
    if !mp_joiner_active() { return; }
    var _menu = ANCHOR.get_menu(Menu.Eod);
    if _menu == undefined || _menu[$ "next_day_button"] == undefined || _menu[$ "mp_eod_seen"] == true { return; }
    if global.mp_sleep_locked == false && !_menu.next_day_button.unlocked { return; } // the night sequence has already begun
    var _r = mp_eod_receipt_for_day(global.mp_partner, CALENDAR.time);
    if _r == undefined { return; }
    _menu.mp_eod_seen = true;
    if _r[$ "unavailable"] == true { return; }
    var _receipt = mp_eod_decode(_r);
    if _receipt != undefined { mp_eod_show_receipt(_menu, _receipt); }
}
