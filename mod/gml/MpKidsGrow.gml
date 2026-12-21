// AP-41 (plans/ap41-kinder-wachsen.md): the farm's children (MpChildren.gml global.mt_kids.l) grow up and need care. Host rule "kids_grow"
// (MpLobby.gml, default on; off: AP-17, a child stands at the cradle and does not age). Only the host settles: once per game day, the
// child's day field dd says which day it got to, so a restart or a second tick does nothing twice. The joiner takes the list as it is.
// Fields of a child beside AP-17's { k n c t b pa }: g growth (days), s stage (from g), h happiness 0-100, sk sulking (refuses tasks),
// dd the last settled day, cd care done today { d feed play hug gift }, tk the task { a n d }, fd today's finds { d n };
// pl its place, ap its look, pd the day of its place (MpKidsLive.gml), cl its chosen clothes (MpKidsWear.gml).

#macro MT_KG_STAGE_DAYS 28   // one season per stage
#macro MT_KG_ADULT      4    // baby 0, toddler 1, child 2, teen 3, adult 4
#macro MT_KG_START_H    60
#macro MT_KG_DECAY      25   // strict: a day without care costs this much
#macro MT_KG_HAPPY      50   // at or above: a full day of growth, and a sulking child is ready again
#macro MT_KG_LOW        25   // below: neglected (no growth, sulks)
#macro MT_KG_FINDS      5    // a toddler's finds per day at most
#macro MT_KG_TASK_MAX   100  // cells or things one task does per day at most

// ---------------------------------------------------------------- pure

function mt_kg_stage_of(_g) { return min(MT_KG_ADULT, floor(_g / MT_KG_STAGE_DAYS)); }

function mt_kg_today() { var _t = CALENDAR.time, _dl = days(1); return _t div _dl; }

function mt_kg_care_kinds() { return { feed: 15, play: 15, hug: 10, gift: 10 }; }

function mt_kg_tasks() { return ["none", "water", "animals", "harvest", "wood", "stone", "forage"]; }

function mt_kg_int(_v, _lo, _hi) { return is_real(_v) && floor(_v) == _v && _v >= _lo && _v <= _hi; }

// The AP-41 fields of a saved or sent child _src checked one by one onto _o (a bad one is left out; the child stays). Returns _o.
function mt_kg_clean(_src, _o) {
    var _g = _src[$ "g"];
    if (is_real(_g) && _g >= 0 && _g <= 100000) { _o.g = _g; _o.s = mt_kg_stage_of(_g); }
    if (mt_kg_int(_src[$ "h"], 0, 100)) { _o.h = _src.h; }
    if (mt_kg_int(_src[$ "dd"], 0, 100000000)) { _o.dd = _src.dd; }
    if (typeof(_src[$ "sk"]) == "bool") { _o.sk = _src.sk; }
    var _cd = _src[$ "cd"];
    if (is_struct(_cd) && mt_kg_int(_cd[$ "d"], 0, 100000000)) {
        var _c = { d: _cd.d }, _ks = struct_get_names(mt_kg_care_kinds());
        for (var _i = 0; _i < array_length(_ks); _i++) { _c[$ _ks[_i]] = (_cd[$ _ks[_i]] == 1) ? 1 : 0; }
        _o.cd = _c;
    }
    var _tk = _src[$ "tk"];
    if (is_struct(_tk) && array_contains(mt_kg_tasks(), _tk[$ "a"]) && mt_kg_int(_tk[$ "n"], 0, MT_KG_TASK_MAX) && mt_kg_int(_tk[$ "d"], 0, 100000000)) {
        _o.tk = { a: _tk.a, n: _tk.n, d: _tk.d };
    }
    var _fd = _src[$ "fd"];
    if (is_struct(_fd) && mt_kg_int(_fd[$ "d"], 0, 100000000) && mt_kg_int(_fd[$ "n"], 0, MT_KG_FINDS)) { _o.fd = { d: _fd.d, n: _fd.n }; }
    if (mt_kg_int(_src[$ "pd"], 0, 100000000)) { _o.pd = _src.pd; }
    var _pl = (_src[$ "pl"] == undefined) ? undefined : mt_kl_pl_clean(_src.pl); // place and look (MpKidsLive.gml)
    if (_pl != undefined) { _o.pl = _pl; }
    var _ap = (_src[$ "ap"] == undefined) ? undefined : mt_kl_ap_clean(_src.ap);
    if (_ap != undefined) { _o.ap = _ap; }
    var _cl = (_src[$ "cl"] == undefined) ? undefined : mt_kw_clean(_src.cl); // chosen clothes (MpKidsWear.gml)
    if (_cl != undefined) { _o.cl = _cl; }
    var _ci = (_src[$ "ci"] == undefined) ? undefined : mt_kf_ci_clean(_src.ci); // what it carries (MpKidsFind.gml)
    if (_ci != undefined && array_length(_ci) > 0) { _o.ci = _ci; }
    if (mt_kids_str(_src[$ "cg"], 32)) { _o.cg = _src.cg; }
    return _o;
}

// Sulking starts below MT_KG_LOW and ends only at MT_KG_HAPPY.
function mt_kg_mood(_k) {
    if (_k.h < MT_KG_LOW) { _k.sk = true; } else if (_k.h >= MT_KG_HAPPY) { _k.sk = false; }
}

function mt_kg_willing(_k) { return _k[$ "sk"] != true; }

// A child from before AP-41 (or just born): its age as growth, held below the first step, so a load never jumps a stage. A field
// that mt_kg_clean dropped (a damaged save) is set again. -> something was set
function mt_kg_upgrade(_k, _today) {
    var _set = false;
    if (_k[$ "g"] == undefined) {
        var _age = CALENDAR.time - _k.b, _dl = days(1);
        _k.g = clamp(_age div _dl, 0, MT_KG_STAGE_DAYS - 1);
        _k.s = mt_kg_stage_of(_k.g);
        _set = true;
    }
    if (_k[$ "h"] == undefined) { _k.h = MT_KG_START_H; _set = true; }
    if (_k[$ "dd"] == undefined) { _k.dd = _today; _set = true; }
    return _set;
}

// The days since dd, each once (a season at most): growth by that day's happiness, then the strict decay. -> stage changed
function mt_kg_settle(_k, _today) {
    var _s = _k.s, _n = 0;
    while (_k.dd < _today && _n < MT_KG_STAGE_DAYS) {
        _k.g += (_k.h >= MT_KG_HAPPY) ? 1 : ((_k.h >= MT_KG_LOW) ? 0.5 : 0);
        _k.h = max(0, _k.h - MT_KG_DECAY);
        mt_kg_mood(_k);
        _k.dd += 1;
        _n++;
    }
    _k.dd = max(_k.dd, _today);
    _k.s = mt_kg_stage_of(_k.g);
    return _k.s != _s;
}

// Care of kind _a on day _today (either parent, the host applies it): once per kind and day. _fav: a favourite gift counts double.
function mt_kg_care(_k, _a, _today, _fav) {
    var _val = mt_kg_care_kinds()[$ _a];
    if (_val == undefined) { return false; }
    if (!is_struct(_k[$ "cd"]) || _k.cd.d != _today) { _k.cd = { d: _today, feed: 0, play: 0, hug: 0, gift: 0 }; }
    if (_k.cd[$ _a] == 1) { return false; }
    _k.cd[$ _a] = 1;
    if (_a == "gift" && _fav == true) { _val *= 2; }
    _k.h = min(100, (_k[$ "h"] ?? MT_KG_START_H) + _val);
    mt_kg_mood(_k);
    return true;
}

// ---------------------------------------------------------------- host step, joiner notice

// Host, every kids poll (MpChildren.gml mt_kids_tick): new children get their fields, past days are settled once.
function mt_kg_step() {
    if (!mp_is_host()) { return; }
    var _d = global.mt_kids, _today = mt_kg_today(), _on = mt_rule("kids_grow") != false, _ch = false;
    for (var _i = 0; _i < array_length(_d.l); _i++) {
        var _k = _d.l[_i];
        if (mt_kg_upgrade(_k, _today)) { _ch = true; }
        if (_k.dd >= _today) { continue; }
        _ch = true;
        if (!_on) { _k.dd = _today; continue; } // off: frozen, the days off do not come back
        if (mt_kg_settle(_k, _today)) { mt_kg_toast_grew(_k); }
    }
    if (_ch) { _d.v += 1; }
}

function mt_kg_toast_grew(_k) { mp_mar_toast("kid_grew", [_k.n, mt_str("kid_stage_" + string(_k.s))]); }

// Joiner, a new list of the host (MpChildren.gml mt_kids_reconcile): a child that is a stage older is told.
function mt_kg_notice(_old, _new) {
    for (var _i = 0; _i < array_length(_new); _i++) {
        var _n = _new[_i];
        for (var _j = 0; _j < array_length(_old); _j++) {
            var _o = _old[_j];
            if (_o.k == _n.k && is_real(_o[$ "s"]) && is_real(_n[$ "s"]) && _n.s > _o.s) { mt_kg_toast_grew(_n); }
        }
    }
}
