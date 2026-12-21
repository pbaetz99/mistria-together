#macro MT_LOCALE_DIR "mt_locale/"

function __mt_locale() {
    if (global[$ "__mt_locale"] == undefined) {
        global.__mt_locale = { tables: {} };
    }
    return global.__mt_locale;
}

function mt_locale_table(_lang) {
    if (!is_string(_lang) || _lang == "") { return undefined; }
    var _L = __mt_locale();
    var _cached = _L.tables[$ _lang];
    if (_cached != undefined) { return (_cached == false) ? undefined : _cached; }

    var _t = undefined;
    try { _t = fiddle_get(MT_LOCALE_DIR + _lang); } catch (_e) { _t = undefined; }
    _L.tables[$ _lang] = is_struct(_t) ? _t : false;
    return is_struct(_t) ? _t : undefined;
}

function mt_resolve(_key) {
    var _lang = "eng";
    try { _lang = local_language(); } catch (_e) { _lang = "eng"; }

    var _out = undefined;

    var _tbl = mt_locale_table(_lang);
    if (_tbl != undefined) {
        var _v = _tbl[$ _key];
        if (is_string(_v) && _v != "") { _out = _v; }
    }
    if (_out == undefined && _lang != "eng") {
        var _en = mt_locale_table("eng");
        if (_en != undefined) {
            var _b = _en[$ _key];
            if (is_string(_b)) { _out = _b; }
        }
    }
    if (_out == undefined) { _out = _key; }
    return _out;
}

function mt_sfmt(_template, _args) {
    if (!is_string(_template)) { return string(_template); }
    if (!is_array(_args)) { _args = (_args == undefined) ? [] : [_args]; }
    var _out = "";
    var _ai  = 0;
    var _n   = string_length(_template);
    var _i   = 1;
    while (_i <= _n) {
        var _ch = string_char_at(_template, _i);
        if (_ch == "{" && _i < _n && string_char_at(_template, _i + 1) == "}") {
            if (_ai < array_length(_args)) { _out += string(_args[_ai]); _ai += 1; }
            _i += 2;
        } else {
            _out += _ch;
            _i += 1;
        }
    }
    return _out;
}

function mt_str(_key) {
    return mt_resolve(_key);
}

function mt_tr(_key, _args) {
    return mt_sfmt(mt_resolve(_key), _args);
}
