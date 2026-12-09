// Lab helpers for the grid hooks (S24a, RH1). Registered from MpLab.gml (mp_lab_register); the mod itself never calls them.

function mp_lab_grid_register() {
    mmapi_debug_register_fn("mp_lab_grid_check", mp_lab_grid_check, { description: "S24a grid hooks: state | now (cross-check if cold) | mute true/false/hook list | reset" });
    mmapi_debug_register_fn("mp_lab_cast", mp_lab_cast, { description: "S24a: cast_spell growth | rain | breath | restore (as the pinned-spell key, no cost check)" });
}

// state: hot, closing scan pending, hooks switch, mute, unmarked finds (count and the first 40 "why:kind@x,y"), marks per hook.
// now: the cross-check at once when the grid is cold (else "busy"). mute: true, false or a list of hook names ("tool,subs"): those marks
// stop heating (RH1 red without hooks, or one hook alone). reset: zero all.
function mp_lab_grid_check(_cmd = "state", _arg = undefined) {
    if !mp_lab_ready() { return "not ready"; }
    if _cmd == "mute" { global.mp_grid_mute = (_arg == true || _arg == "true") ? true : ((_arg == false || _arg == "false" || _arg == undefined) ? false : string(_arg)); }
    if _cmd == "reset" {
        global.mp_grid_unmarked = [];
        var _p = global[$ "mp_probe"] ?? {};
        var _ns = struct_get_names(_p);
        for (var _i = 0; _i < array_length(_ns); _i++) { if string_copy(_ns[_i], 1, 5) == "grid_" { struct_remove(_p, _ns[_i]); } }
    }
    if _cmd == "now" {
        if mp_grid_is_hot() || global.mp_grid_was_hot { return "busy"; }
        mp_grid_check();
    }
    var _pr = global[$ "mp_probe"] ?? {};
    var _marks = {};
    var _ns2 = struct_get_names(_pr);
    for (var _j = 0; _j < array_length(_ns2); _j++) { if string_copy(_ns2[_j], 1, 10) == "grid_mark_" { _marks[$ string_delete(_ns2[_j], 1, 10)] = _pr[$ _ns2[_j]]; } }
    return {
        hot: mp_grid_is_hot(), closing: global.mp_grid_was_hot, hooks: mp_grid_hooks_on(), mute: global.mp_grid_mute,
        unmarked: _pr[$ "grid_unmarked"] ?? 0, checks: _pr[$ "grid_check"] ?? 0, close_scans: _pr[$ "grid_close_scan"] ?? 0,
        hot_scans: _pr[$ "grid_hot_scan"] ?? 0, net_scans: _pr[$ "grid_net_scan"] ?? 0, list: global[$ "mp_grid_unmarked"] ?? [], marks: _marks,
        leave_scans: _pr[$ "grid_leave"] ?? 0, next_check_in: global.mp_grid_chk_fc - __mt_runtime().fc, day: CALENDAR.time, clock: CLOCK.time,
    };
}

// The pinned-spell key ends in cast_spell (AriFsm.gml PlayerState.Spell); this calls it directly, so spells.cast_done fires as in play.
function mp_lab_cast(_name = "growth") {
    if !mp_lab_ready() { return "not ready"; }
    var _sp;
    switch (_name) {
        case "growth": _sp = Spell.Growth; break;
        case "rain": _sp = Spell.SummonRain; break;
        case "breath": _sp = Spell.FireBreath; break;
        case "restore": _sp = Spell.FullRestore; break;
        default: return "unknown spell";
    }
    cast_spell(_sp);
    return { cast: _name, breath: ARI.fire_breath_time, weather: WEATHER.is_inclement() };
}
