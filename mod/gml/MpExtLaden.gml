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
