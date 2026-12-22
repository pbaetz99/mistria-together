// Extension (kit), shared parts. The extension is the optional package MistriaTogetherExt (mod-ext/, made with the kit): data only, read from tables
// under fiddle/mt_ext/. This mod knows no name, point or id of a package; it reads them:
//   paket    marker and header: format, name, home (the default location of figures, shops and world spots), praefix (of the facts and conversations the
//            package owns), probe (one entry; two would mean fiddle doubles inline arrays, see mp_ext_arr)
//   tueren   doors between locations (MpExtDoors.gml)       figuren  villagers, hearts, talk rules (MpExtFigures.gml)    laeden  shops (MpExtShops.gml)
//   welt     herbs, ore, monsters, birds (MpExtWorld.gml)     musik    music by fact (MpExtWorld.gml)                        story   quests, letters, scenes, board, goals (MpExtStory.gml)
//   ext     "<name>:<Location>.<Item>.<Object>.<Store>.<hash>" in the state next to mver: capability, size of the lists the world copy numbers, and a hash of every
//           kit table: a partner with another value is not played with (mp_ext_partner_ok), so no event names a location the other game numbers differently, and
//           no two different tables play together. A partner without the field (4.x to 5.5.1) counts as "same" for a game without the package (mp_ext_same).
//   switch  "Extension (test)" (config key ext_test, MpMenu.gml): the host decides and writes the world fact mt_ext_on; the joiner follows it. Without the package
//           (mp_ext_pkg() false) the switch does nothing and nothing of the extension is registered. With it the data is installed either way; the runtime parts
//           (letters, doors, figures, day-change world, music, map links, board refill) run only while mp_ext_on() is true. Quests and scenes stay registered
//           always, because a save load drops the ones it does not know.
//   format  a package with another format (or no usable header) stays dormant, tells so once, and still counts in the id ("bad:..."), so it never plays with a good one.
#macro MP_EXT_FORMAT  1
#macro MP_EXT_FACT_ON "mt_ext_on"
#macro MP_EXT_NONE   "-"   // "noted" before any mismatch toast; a partner without the field reads as "", which must differ from it
#macro MP_EXT_POLL   30

global.mp_ext_partner_ok = global[$ "mp_ext_partner_ok"];
global.mp_ext = global[$ "mp_ext"] ?? { f: 0, err: [], noted: MP_EXT_NONE, on: false, fresh: false, tabs: {}, paket: undefined, ok: false, idc: undefined, why: "", badnote: false, unk: {}, mhook: false };

// The kit tables the mod reads, in the order they go into the id (a missing table counts as empty).
function mp_ext_table_names() { return ["paket", "tueren", "figuren", "laeden", "welt", "musik", "story"]; }

// Is the optional extension package (mod folder MistriaTogetherExt, made with the kit) installed? Its header table is the marker. Decided once Setup is
// through (QUESTS exists); before that "no" is not remembered. Without a usable package every runtime part of the extension stays dormant (no data, no trace).
function mp_ext_installed() {
    var _x = global.mp_ext;
    if _x[$ "pkg"] == undefined {
        if QUESTS == undefined { return false; }
        var _t = undefined;
        try { _t = fiddle_get("mt_ext/paket"); } catch (_e) { _t = undefined; }
        _x.pkg = is_struct(_t);
        _x.paket = _x.pkg ? _t : undefined;
        _x.ok = _x.pkg && mp_ext_header_ok(_t);
        mp_ext_log("package " + (_x.pkg ? (_x.ok ? "found" : "found, unusable: " + _x.why) : "not installed"));
    }
    return _x.pkg;
}

// The package picks its own prefix, and the prefix decides which facts it sets and which quests it starts: it must not hit the game's or the mod's. Same rule and
// list as the kit (ext-kit/werkzeuge/kit/common.py praefix_grund; the kit self-test compares the list): words, each followed by "_", at least 4 characters, and
// neither a start of the mod's own fact (mt_ext_on) nor a first word that the game uses for its facts, quests and villagers.
#macro MP_EXT_PRAEFIX_MIN 4
#macro MP_EXT_RESERVED ",a,abandoned,acquired,adeline,adelines,aldaria,all,an,animal,apiaries,aquatic,ari,baby,balor,balors,batch,bathhouse,beach,becoming,beet,bell,bird,blacksmith,breaking,broke,caldarus,celine,celines,chief,child,chocolate,clinic,closed,collect,complete,completed,cop,crafting,creating,crispy,crown,crystal,custom,cutscene,darcy,date,deep,default,defeated,delivering,dell,dells,disabled,do,donated,dozy,dragon,dragonsworn,dungeon,earned,earth,eastern,eiland,eilands,eligible,elsie,elsies,enchantern,end,errol,errols,essence,extra,farm,festival,find,fire,flame,flying,for,friday,gave,general,gift,gold,golden,good,gossip,green,greet,gryphon,harvest,has,hayden,haydens,health,held,hemlock,henrietta,herb,holt,horsing,in,incredibly,inn,invert,is,jo,jos,josephine,juniper,landen,landens,large,lava,lemonade,life,lost,louis,luc,lucs,malicious,mana,manor,many,maple,maples,march,medium,meet,merri,met,mill,mines,mini,most,mp,museum,mushroom,narrows,next,nora,olric,omelet,opened,or,pending,perk,pie,player,potions,priestess,procuring,proposed,quest,reach,reached,read,real,received,reina,reinas,renown,repair,repaired,replenishing,request,rice,rjt,rock,rubber,ruins,ryis,s,saturday,scene,seen,seridia,seridias,shield,shipped,shooting,shopping,sleep,slept,small,somethings,speak,spouse,spring,staggering,stamina,stillwell,stinky,stone,stork,summit,sunken,supplied,surprise,tag,taliferro,tall,tea,terithia,terithias,the,tide,town,unlocked,unlocking,upgrade,upper,use,utero,valen,veggie,vera,void,water,weather,wedding,western,whatever,wheedle,working,world,zorel,"
function mp_ext_prefix_ok(_p) {
    if !is_string(_p) || string_length(_p) < MP_EXT_PRAEFIX_MIN || string_char_at(_p, string_length(_p)) != "_" { return false; }
    var _w = 0;   // letters/digits of the current word; a word starts with a letter in the first position only
    for (var _i = 1; _i <= string_length(_p); _i++) {
        var _c = ord(string_char_at(_p, _i)), _l = (_c >= 97 && _c <= 122), _d = (_c >= 48 && _c <= 57);
        if _c == 95 { if _w == 0 { return false; } _w = 0; }
        else if _l || (_d && _i > 1) { _w++; }
        else { return false; }
    }
    return string_pos(_p, MP_EXT_FACT_ON) != 1 && string_pos("," + string_copy(_p, 1, string_pos("_", _p) - 1) + ",", MP_EXT_RESERVED) == 0;
}

// Usable: header of this kit format, a name of [a-z0-9_] up to 32 characters (not "none"), a home location, a prefix the package may own.
function mp_ext_header_ok(_t) {
    var _x = global.mp_ext, _n = string(_t[$ "name"] ?? "");
    if _t[$ "format"] != MP_EXT_FORMAT { _x.why = "format " + string(_t[$ "format"]) + ", this mod reads " + string(MP_EXT_FORMAT); return false; }
    var _len = string_length(_n);
    if _len < 1 || _len > 32 || _n == "none" { _x.why = "name"; return false; }
    for (var _i = 1; _i <= _len; _i++) {
        var _c = ord(string_char_at(_n, _i));
        if !((_c >= 97 && _c <= 122) || (_c >= 48 && _c <= 57) || _c == 95) { _x.why = "name has other characters than a-z 0-9 _"; return false; }
    }
    if !is_string(_t[$ "home"]) || _t.home == "" || !is_string(_t[$ "praefix"]) { _x.why = "home or praefix missing"; return false; }
    if !mp_ext_prefix_ok(_t.praefix) { _x.why = "praefix not allowed: " + _t.praefix; return false; }
    return true;
}

// The package is installed and usable.
function mp_ext_pkg() { return mp_ext_installed() && global.mp_ext.ok; }

function mp_ext_paket() { return mp_ext_pkg() ? global.mp_ext.paket : undefined; }
function mp_ext_home() { return mp_ext_paket().home; }
function mp_ext_prefix() { return mp_ext_paket().praefix; }

// A table of the package (fiddle/mt_ext/<name>.toml), or undefined. Read once.
function mp_ext_tab(_n) {
    if !mp_ext_pkg() { return undefined; }
    var _c = global.mp_ext.tabs, _t = _c[$ _n];
    if _t == undefined {
        try { _t = fiddle_get("mt_ext/" + _n); } catch (_e) { _t = undefined; }
        _t = is_struct(_t) ? _t : false;
        _c[$ _n] = _t;
    }
    return is_struct(_t) ? _t : undefined;
}

// fiddle merges a mod file twice: a [[table]] array arrives doubled (lab 9: inline arrays "a = [..]" did not, the probe below says 1). The kit tables use inline arrays only;
// the header's "probe" array stays as a guard: if a game version ever doubles inline arrays too, it reads 2 and every array is cut back to the first copy.
function mp_ext_dbl() {
    var _p = global.mp_ext.paket;
    if !is_struct(_p) || !is_array(_p[$ "probe"]) { return 1; }
    return max(1, array_length(_p.probe));
}

// An array of a table as the author wrote it (cut back to the first copy). Anything that is not an array reads as empty.
// Only for an array that hangs on a key of a table (that is what fiddle doubles). An array INSIDE an element of an array (a plan row's "weg", a rule's "starte") is not doubled:
// read that one with mp_ext_list, where a doubled copy would not matter anyway (sets of names).
function mp_ext_arr(_a) {
    if !is_array(_a) { return []; }
    var _f = mp_ext_dbl(), _n = array_length(_a), _r = [];
    if _f > 1 && _n mod _f == 0 { _n = _n div _f; }
    for (var _i = 0; _i < _n; _i++) { array_push(_r, _a[_i]); }
    return _r;
}

function mp_ext_list(_a) { return is_array(_a) ? _a : []; }

// Feeds a value into a hash: structs by sorted key (the order the engine keeps keys in must not matter), arrays in order. Per token, so no long string is ever indexed.
function mp_ext_hash_add(_st, _v) {
    if is_struct(_v) {
        var _n = struct_get_names(_v);
        array_sort(_n, true);
        mp_ext_hash_str(_st, "{");
        for (var _i = 0; _i < array_length(_n); _i++) { mp_ext_hash_str(_st, _n[_i] + ":"); mp_ext_hash_add(_st, _v[$ _n[_i]]); }
        mp_ext_hash_str(_st, "}");
    } else if is_array(_v) {
        mp_ext_hash_str(_st, "[");
        for (var _i = 0; _i < array_length(_v); _i++) { mp_ext_hash_add(_st, _v[_i]); }
        mp_ext_hash_str(_st, "]");
    } else { mp_ext_hash_str(_st, string(_v) + ","); }
}

function mp_ext_hash_str(_st, _s) {
    var _h = _st.h, _n = string_length(_s);
    for (var _i = 1; _i <= _n; _i++) { _h = (_h * 33 + ord(string_char_at(_s, _i))) mod 4294967291; }
    _st.h = _h;
}

// Hash of every kit table and of the quest files the story table names (what the mod reads, the quests being what both games must progress alike).
function mp_ext_hash() {
    var _st = { h: 5381 }, _names = mp_ext_table_names();
    if !global.mp_ext.ok { mp_ext_hash_add(_st, global.mp_ext.paket); } // an unusable package: its header is all there is to tell two of them apart
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _t = mp_ext_tab(_names[_i]);
        mp_ext_hash_str(_st, _names[_i] + "=");
        mp_ext_hash_add(_st, _t == undefined ? "-" : _t);
    }
    var _s = mp_ext_tab("story"), _q = (_s == undefined) ? [] : mp_ext_arr(_s[$ "quests_dateien"]);
    for (var _i = 0; _i < array_length(_q); _i++) {
        var _f = undefined;
        try { _f = fiddle_get(string(_q[_i])); } catch (_e) { _f = undefined; }
        mp_ext_hash_add(_st, _f ?? "-");
    }
    return string(_st.h);
}

// What this game reports as "ext" (mp_lab_ext_fake "" = a build without the extension). Without the package "none" plus the same lengths: such games
// play together (vanilla numbering), a game with the package is no partner for them and the other way round.
function mp_ext_id() {
    var _o = global[$ "mp_lab_ext"];
    if _o != undefined { return _o; }
    var _x = global.mp_ext, _lens = ":" + string(LocationId.LEN) + "." + string(ItemId.LEN) + "." + string(ObjectId.LEN) + "." + string(Store.LEN);
    if !mp_ext_installed() { return "none" + _lens; }
    if _x.idc == undefined {
        var _k = (_x.ok && is_string(_x.paket[$ "kennung"])) ? "." + _x.paket.kennung : ""; // the kit's checksum of the whole package (images, maps, texts), not only of the tables
        _x.idc = (_x.ok ? string(_x.paket.name) : "bad") + _lens + "." + mp_ext_hash() + _k; mp_ext_log("id " + _x.idc);
    }
    return _x.idc;
}

// Does a partner's "ext" (read as "" when her state has none: 4.x, 5.5.0, 5.5.1) fit ours? Such a partner numbers the vanilla way, which is what a game
// without the package ("none:...") does too, so they play together. A game with the package is no partner for her.
// Same extension and same mod version (user 11.12.2026: other versions do not play together; the relay still links, so updates reach her).
function mp_partner_same(_s) {
    return mp_ext_same(string(_s[$ "ext"] ?? "")) && string(_s[$ "mver"] ?? "") == (global[$ "mp_lab_mv"] ?? MT_VERSION);
}

// "<name>:<Location>.<Item>.<Object>.<Store>.<hash>..." as [name, the four list sizes, the rest]; a value without ":" is all name.
function mp_ext_parts(_k) {
    var _p = string_pos(":", _k);
    if (_p == 0) { return [_k, "", ""]; }
    var _f = string_split(string_copy(_k, _p + 1, string_length(_k) - _p), ".");
    var _n = array_length(_f), _rest = "";
    for (var _i = 4; _i < _n; _i++) { _rest += "." + _f[_i]; }
    return [string_copy(_k, 1, _p - 1), (_n >= 4) ? _f[0] + "." + _f[1] + "." + _f[2] + "." + _f[3] : "", _rest];
}

// A package name for the player: none and bad in words, the partner's cut.
function mp_ext_pkg_word(_n) {
    if (_n == "none") { return mt_str("ext_pkg_none"); }
    return (_n == "bad") ? mt_str("ext_pkg_bad") : string_copy(_n, 1, 24);
}

// What differs from a partner mp_partner_same refused, in plain words (AP-42b): the mod version (both), else the extension package (both
// names; it changes the list sizes too), else the game (same package and copy, other list sizes), else another copy of the same package
// (a newer copy may add items, so its sizes differ too). _name: hers, "" unknown. Her text is cut: it is the partner's.
function mp_mismatch_text(_s, _name) {
    var _who = (_name == "") ? mt_str("partner_unknown") : string_copy(_name, 1, 24);
    var _mv = string(_s[$ "mver"] ?? ""), _my = global[$ "mp_lab_mv"] ?? MT_VERSION;
    if (_mv != _my) { return mt_tr("ext_mismatch_mod", [_my, _who, (_mv == "") ? mt_str("ext_mv_old") : string_copy(_mv, 1, 24)]); }
    var _k = string(_s[$ "ext"] ?? "");
    var _a = mp_ext_parts(mp_ext_id()), _b = mp_ext_parts((_k == "") ? "none" : _k); // no field: an older build, never with a package
    if (_a[0] != _b[0]) { return mt_tr("ext_mismatch_pkg", [mp_ext_pkg_word(_a[0]), _who, mp_ext_pkg_word(_b[0])]); }
    if (_b[1] != "" && _a[1] != _b[1] && _a[2] == _b[2]) { return mt_str("ext_mismatch_game"); }
    return mt_tr("ext_mismatch_copy", [mp_ext_pkg_word(_a[0])]);
}

// Both full values in the log, for a report (the toast says only what differs).
function mp_mismatch_log(_s, _where) {
    show_debug_message("[MT] " + _where + ": ext/version mismatch: partner '" + string(_s[$ "ext"] ?? "") + "|" + string(_s[$ "mver"] ?? "") + "', ours '" + mp_ext_id() + "|" + (global[$ "mp_lab_mv"] ?? MT_VERSION) + "'");
}

function mp_ext_same(_k) {
    var _me = mp_ext_id();
    return _k == _me || (_k == "" && string_pos("none:", _me) == 1);
}

function mp_ext_log(_what, _e = undefined) {
    var _s = "[MT] ext: " + _what + ((_e != undefined) ? " FAILED " + string(_e) : "");
    show_debug_message(_s);
    if _e != undefined && array_length(global.mp_ext.err) < 4 { array_push(global.mp_ext.err, _s); }
}

// The switch as the running game sees it: the world fact mt_ext_on, cached at each poll (a script that runs every frame must not ask T2R).
// False while no game is loaded. Every runtime part of the extension asks this; quests and scenes stay registered either way.
function mp_ext_on() { return global.mp_ext.on; }

// Only solo play and the host decide (the config key ext_test, MpMenu.gml) and write the fact, which syncs like any fact;
// the joiner follows it, also in a solo game afterwards, when her own config decides again.
function mp_ext_refresh() {
    var _x = global.mp_ext, _fact = T2R.read(MP_EXT_FACT_ON) == true;
    if mt_role() != "join" && !mp_world_apply_pending() {
        var _want = mt_ext_test_enabled();
        if _fact != _want { T2R.write(MP_EXT_FACT_ON, _want); _fact = _want; mp_ext_log("switch " + (_want ? "on" : "off")); }
    }
    _x.on = _fact && mp_ext_pkg();   // a fact left over from a game with the package means nothing without it
    _x.fresh = true;
}

// The quest the player is on, if its current stage is complete (every donation box of the stage exists and the requirements hold), else undefined.
function mp_ext_stage_ok(_name) {
    var _a = QUEST_LOG.active.get(_name);
    if _a == undefined { return undefined; }
    var _t = _a.quest.tasks.get(_a.current_stage);
    // the check asserts when a turn-in box of the stage is missing (Requirements.gml:449): look for each box first
    var _bs = mp_prog_stage_boxes(_a, _a.current_stage);
    for (var _b = 0; _b < array_length(_bs); _b++) { if mp_prog_box_node(_bs[_b]) == undefined { return undefined; } }
    return fulfills_all_requirements(_t.requirements, _a.blackboard, QUEST_LOG.blackboard) ? _a : undefined;
}

// Progress a quest the way the game does (progress() always with handle_progress_output(): crash rule).
function mp_ext_progress(_name) {
    if string_pos(mp_ext_prefix(), string(_name)) != 1 { mp_ext_log("quest outside the package prefix not progressed: " + string(_name)); return false; }
    var _a = mp_ext_stage_ok(_name);
    if _a == undefined { return false; }
    _a.handle_progress_output(_a.progress());
    mp_ext_log("progressed " + _name);
    return true;
}

// Another extension (other package, or another location list, so other LocationId numbers) is no partner: events carry location
// numbers. The joiner leaves the session with the toast every time she is in one (AP-43: a second join, e.g. his next invitation, stayed
// connected to a host who ignored her, and the link went round in circles); the host just ignores the state, told once per partner value.
// A state that is still the file of the last session (its counter has not moved yet, see mp_version_check) is ignored without a verdict.
// The verdict is also kept in global.mp_ext_partner_ok (undefined: no partner state judged yet), for the host's world copy (mp_world_tick).
function mp_ext_partner_ok(_s) {
    var _k = string(_s[$ "ext"] ?? "") + "|" + string(_s[$ "mver"] ?? ""), _x = global.mp_ext;
    if mp_partner_same(_s) { _x.noted = MP_EXT_NONE; global.mp_ext_partner_ok = true; return true; }
    var _e = global.mp_seen_t[$ string(_s[$ "player_id"])];
    if _s[$ "t"] != undefined && (_e == undefined || !_e.moved) { return false; }
    global.mp_ext_partner_ok = false;
    if (_x.noted != _k || mt_role() == "join") && ANCHOR.get_menu(Menu.InfoToasts) != undefined {
        _x.noted = _k;
        mp_mismatch_log(_s, "world");
        create_notification(ANCHOR.wrap_for_local(mp_mismatch_text(_s, string(_s[$ "name"] ?? ""))));
    }
    if mt_role() == "join" { mt_set_role("off"); } // also before the toast menu exists: she never stays with this host
    return false;
}

// A world copy names locations by number: one from a host with another ext (or none) is not applied (mp_world_tick).
function mp_ext_snapshot_ok(_snap) {
    var _h = _snap[$ "header"];
    return is_struct(_h) && mp_ext_same(string(_h[$ "ext"] ?? ""));
}

function mp_ext_tick() {
    var _x = global.mp_ext;
    if MIST == undefined || !instance_exists(obj_ari) { _x.on = false; _x.fresh = false; return; }
    if mp_ext_installed() && !_x.ok && !_x.badnote && ANCHOR.get_menu(Menu.InfoToasts) != undefined { // a package that is not of this kit format: said once, and again at the next start
        _x.badnote = true;
        create_notification(ANCHOR.wrap_for_local(mt_str("ext_bad_format")));
    }
    if !_x.mhook { _x.mhook = true; try { mmapi_filter("audio.music_selector", mp_ext_music); } catch (_e) { mp_ext_log("music hook", _e); } }
    if !_x.fresh || ++_x.f % MP_EXT_POLL == 0 { try { mp_ext_refresh(); } catch (_e) { _x.on = false; _x.fresh = true; mp_ext_log("switch", _e); } }
    if !_x.on { return; }
    mp_exfg_tick();
    if _x.f % MP_EXT_POLL != 0 { return; }
    try { mp_w_tick(); } catch (_e) { mp_ext_log("tick", _e); }
}

// ---------------------------------------------------------------- conditions
// One small language for "when" in every table (doors, talk rules, scenes, board, music, goals): a table of tests that must all hold.
//   quest_fertig = "q"   completed       quest_aktiv = "q"    active          quest_neu = "q"       neither active nor completed
//   stufe = "q:n"        active, stage n (from 0)                              stufe_ok = "q"        active and its stage is complete (boxes full, requirements met)
//   ein_quest_neu = ["a", "b"]   at least one of them neither active nor completed
//   fakt = "f" / kein_fakt = "f"   world fact set / not set                    ort = "loc"           the player is in that location
//   von_stunde = n / bis_stunde = n   game hour from n (inclusive) / until n (exclusive)
//   herzen = "fid:pts"   the figure has at least pts heart points with either player                 brett_fehlt = true   the village board object is not there
// An unknown test counts as false (and is logged once), so a typo never opens something.
function mp_ext_cond(_c) {
    if !is_struct(_c) { return true; }
    var _k = struct_get_names(_c);
    for (var _i = 0; _i < array_length(_k); _i++) {
        var _ok = false;
        try { _ok = mp_ext_cond1(_k[_i], _c[$ _k[_i]]); } catch (_e) { // a value of the wrong type (a text for an hour, a number for a name): counts as false, said once
            var _u = global.mp_ext.unk;
            if _u[$ "bad:" + _k[_i]] == undefined { _u[$ "bad:" + _k[_i]] = true; mp_ext_log("condition " + _k[_i] + " has an unusable value", _e); }
        }
        if !_ok { return false; }
    }
    return true;
}

// A table problem seen while the player acts (not in a poll): said once in the log, once on screen per session.
function mp_ext_bad_note(_what, _e) {
    mp_ext_log(_what, _e);
    var _x = global.mp_ext;
    if !(_x[$ "badtoast"] ?? false) && ANCHOR.get_menu(Menu.InfoToasts) != undefined { _x.badtoast = true; create_notification(ANCHOR.wrap_for_local(mt_str("ext_table_bad"))); }
}

function mp_ext_cond1(_key, _v) {
    switch (_key) {
        case "quest_fertig": return QUEST_LOG.completed.contains(_v);
        case "quest_aktiv": return QUEST_LOG.active.contains_key(_v);
        case "quest_neu": return !QUEST_LOG.active.contains_key(_v) && !QUEST_LOG.completed.contains(_v);
        case "stufe": { var _p = string_split(string(_v), ":"); return array_length(_p) == 2 && mp_exs_stage(_p[0]) == real(_p[1]); }
        case "stufe_ok": return mp_ext_stage_ok(_v) != undefined;
        case "ein_quest_neu": { var _a = mp_ext_list(_v); for (var _i = 0; _i < array_length(_a); _i++) { if !mp_exs_has(_a[_i]) { return true; } } return false; }
        case "fakt": return T2R.read(_v) == true;
        case "kein_fakt": return T2R.read(_v) != true;
        case "ort": return CURRENT_LOCATION_ID == string_to_location_id(_v);
        case "von_stunde": return CLOCK.hour() >= _v;
        case "bis_stunde": return CLOCK.hour() < _v;
        case "herzen": { var _h = string_split(string(_v), ":"); return array_length(_h) == 2 && max(mp_exfg_hp(_h[0], "h"), mp_exfg_hp(_h[0], "j")) >= real(_h[1]); }
        case "brett_fehlt": return (_v == true) != mp_exs_board_ok();
    }
    var _u = global.mp_ext.unk;
    if _u[$ _key] == undefined { _u[$ _key] = true; mp_ext_log("unknown condition " + _key); }
    return false;
}
