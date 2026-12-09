// The joiner's figure inside the host's save (S49, docs/PLAN-HOSTSAVE.md). Part 1: read, check, apply, per-save file with two
// generations, and the join path through the world copy (key "farmhand"). Switched off by default (mt_fh_enabled).
// Not in part 1: the continuous FigurePart transport, her temporary save, the title flow, sections pet/npc/facts/scenes/stats/photos.
//
// The figure has the shape the game saves in its file "player" (SaveGame.gml), split into sections. mt_fh_check is pure
// (tests/gml/farmhand.test.js): it gets the name lookup as an argument and REBUILDS every struct it lets through from known,
// type-checked fields, so nothing the file carries beyond them (extra keys, "members" in a slot) ever reaches the game.
// Everything else needs the running game.

#macro MT_FH_VER 1
#macro MT_FH_SEC_MAX 262144
#macro MT_FH_OBJ_MAX 65536
#macro MT_FH_LIST_MAX 4096
#macro MT_FH_SLOTS_MAX 128
#macro MT_FH_MAIL_MAX 2048
#macro MT_FH_FIGS_MAX 8
#macro MT_FH_NAME_MAX 40
#macro MT_FH_STR_MAX 64
#macro MT_FH_TAGS_MAX 16
#macro MT_FH_PRESETS_MAX 16
#macro MT_FH_ASSETS_MAX 64
#macro MT_FH_RENOWN_MAX 256
#macro MT_FH_COUNT_MAX 100000000
#macro MT_FH_RETRY_US 6000000
#macro MT_FH_RETRY_MAX 3
#macro MT_FH_IDENT_CHARS "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"

function mt_fh_enabled() {
    var _rt = __mt_runtime();
    mt_config_ensure_loaded();
    return (_rt[$ "farmhand"] == true);
}

function mt_fh_section_names() {
    return ["id", "look", "core", "inv", "mail", "book", "day", "home", "mount"];
}

// Part 1 sets these sections on the joiner; "home" (bed, save position) is stored but not applied.
function mt_fh_applied_sections() {
    return ["id", "look", "core", "inv", "mail", "book", "day", "mount"];
}

// key -> rule, per section. Rules: bool, num, name, optnum, str, any, bed, lpos, presets, bag, armor, inv, slist, renown, mail, stats,
// dhist, mount, opt:<kind>, names:<kind>, okeys:<kind>, keys:<kind>.
function mt_fh_rules(_sec) {
    switch (_sec) {
        case "id":    return { name: "name", birthday: "num", pronouns: "pron" };
        case "look":  return { presets: "presets", preset_index_selected: "num" };
        case "core":  return { stats: "stats" };
        case "inv":   return { inventory: "bag", armor: "armor" };
        case "mail":  return { inbox: "mail" };
        case "day":   return {
            ate_soup: "any", world_fountains: "names:location", used_wishing_well: "any", festival_date_partner: "opt:npc",
            has_seen_treasure_level_today: "bool", has_seen_ritual_level_today: "bool", has_seen_arena_level_today: "bool",
            has_gossiped_today: "bool", used_object_today: "slist", has_left_house_today: "bool" };
        case "home":  return { last_bed_used: "bed", save_position: "lpos", dir: "optnum" };
        case "mount": return { mount: "mount" };
        case "book":  return {
            skill_xp: "keys:skill", perks: "names:perk", spells_learned: "names:spell", pinned_spell: "opt:spell",
            items_acquired: "names:item", items_sold: "keys:item", monsters_killed: "keys:monster",
            recipe_unlocks: "names:item", recipes_created: "names:item", morning_recipe_unlocks: "names:item",
            tutorials_seen: "names:tutorial", legendary_fish_caught: "names:season", cosmetic_unlocks: "slist",
            seen_cosmetics: "slist", annual_item_purchase_bans: "names:item", animal_variant_unlocks: "okeys:animal",
            animal_cosmetic_unlocks: "okeys:animal", pet_cosmetic_sets_unlocked: "slist", pet_skin_unlocks: "slist",
            date_unlocks: "names:date", date_history: "dhist", song_unlocks: "slist", song_overrides: "songs:location",
            dyn_song_overrides: "songs:index", bell_sound: "opt:bell", quest_artifacts: "qart", crown_cooldown: "optnum",
            pending_renown_entries: "renown", renown_reward_inventory: "inv", secret_narrows: "num", secret_beach: "num",
            secret_tower: "num", disable_break_ups: "bool", disable_break_up_letters: "bool" };
    }
    return undefined;
}

// Keys a section must carry: apply reads them with a dot, so a section without one is bad, not half set.
function mt_fh_required(_sec) {
    switch (_sec) {
        case "id":    return ["name", "birthday", "pronouns"];
        case "look":  return ["presets", "preset_index_selected"];
        case "core":  return ["stats"];
        case "inv":   return ["inventory", "armor"];
        case "mail":  return ["inbox"];
        case "mount": return ["mount"];
    }
    return [];
}

function mt_fh_stat_keys() {
    return ["gold", "essence", "mana_current", "mana_max", "health_current", "base_health", "stamina_current", "base_stamina",
            "free_baths", "invulnerable_hits"];
}

// Generous upper bounds: far above anything the game reaches, far below what breaks a bar or a counter.
function mt_fh_stat_max(_key) {
    return (_key == "gold") ? 999999999 : 1000000;
}

// The bars and their maxima start above 0 (a figure with 0 health or no stamina bar is not one the game saves).
function mt_fh_stat_min(_key) {
    return (_key == "health_current" || _key == "base_health" || _key == "base_stamina") ? 1 : 0;
}

function mt_fh_isnum(_v) {
    return is_real(_v) && _v == _v && abs(_v) <= 1000000000000;
}

// JSON null reads as a pointer in this engine.
function mt_fh_nullish(_v) {
    return (_v == undefined || typeof(_v) == "ptr");
}

// A short string or a number: what the file may carry in a free list.
function mt_fh_scalar(_v) {
    return (is_string(_v) && string_length(_v) <= MT_FH_STR_MAX) || mt_fh_isnum(_v);
}

function mt_fh_bad() { return { ok: false, v: undefined }; }

// One value against one rule. Returns { ok, v } (ok false: structure wrong or over a limit); _w gets warnings (dropped names).
function mt_fh_val(_rule, _v, _has, _sane, _w) {
    if (_rule == "bool") { return { ok: (typeof(_v) == "bool"), v: _v }; }
    if (_rule == "num")  { return { ok: mt_fh_isnum(_v), v: _v }; }
    if (_rule == "name") { return { ok: (is_string(_v) && string_length(_v) <= MT_FH_NAME_MAX && string_pos("\n", _v) == 0), v: _v }; }
    if (_rule == "optnum") { // null in the file means "none"
        if (mt_fh_nullish(_v)) { return { ok: true, v: undefined }; }
        return { ok: mt_fh_isnum(_v), v: _v };
    }
    if (_rule == "str")  { return { ok: (is_string(_v) && string_length(_v) <= MT_FH_STR_MAX), v: _v }; }
    if (_rule == "any") {
        var _t = typeof(_v);
        return { ok: (_v == undefined || _t == "bool" || mt_fh_isnum(_v) || (is_string(_v) && string_length(_v) <= 256)), v: _v };
    }
    if (_rule == "bed" || _rule == "lpos") { return mt_fh_place(_v, _rule, _has, _w); }
    if (_rule == "slist")   { return mt_fh_slist(_v); }
    if (_rule == "pron")    { return mt_fh_pron(_v); }
    if (_rule == "qart")    { return mt_fh_qart(_v); }
    if (_rule == "presets") { return mt_fh_presets(_v, _has, _w); }
    if (_rule == "bag" || _rule == "armor" || _rule == "inv") { return mt_fh_inv(_v, _rule, _has, _sane, _w); }
    if (_rule == "renown") { return mt_fh_renown(_v, _has, _w); }
    if (_rule == "mail")  { return mt_fh_mail(_v, _has, _w); }
    if (_rule == "stats") { return mt_fh_stats(_v, _has, _w); }
    if (_rule == "dhist") { return mt_fh_dhist(_v, _has, _w); }
    if (_rule == "mount") { return mt_fh_mount(_v, _has, _w); }
    var _p = string_pos(":", _rule);
    var _kind = string_copy(_rule, _p + 1, string_length(_rule) - _p);
    var _head = string_copy(_rule, 1, _p - 1);
    if (_head == "opt") {
        if (_v == undefined) { return { ok: true, v: undefined }; }
        if (!is_string(_v)) { return mt_fh_bad(); }
        if (!_has(_kind, _v)) { array_push(_w, "unknown " + _kind); return { ok: true, v: undefined }; }
        return { ok: true, v: _v };
    }
    if (_head == "names") {
        if (!is_array(_v) || array_length(_v) > MT_FH_LIST_MAX) { return mt_fh_bad(); }
        var _o = [];
        for (var _i = 0; _i < array_length(_v); _i++) {
            if (!is_string(_v[_i])) { return mt_fh_bad(); }
            if (_has(_kind, _v[_i])) { array_push(_o, _v[_i]); } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _o };
    }
    if (_head == "okeys") { // struct of lists, keys known
        if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return mt_fh_bad(); }
        var _os = {}, _oks = struct_get_names(_v);
        for (var _k = 0; _k < array_length(_oks); _k++) {
            var _l = mt_fh_slist(_v[$ _oks[_k]]);
            if (!_l.ok) { return mt_fh_bad(); }
            if (_has(_kind, _oks[_k])) { _os[$ _oks[_k]] = _l.v; } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _os };
    }
    if (_head == "songs") { return mt_fh_songs(_v, _kind, _has, _w); }
    if (_head == "keys") {
        if (!is_struct(_v)) { return mt_fh_bad(); }
        var _ks = struct_get_names(_v), _s = {};
        if (array_length(_ks) > MT_FH_LIST_MAX) { return mt_fh_bad(); }
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _n = _v[$ _ks[_j]];
            if (!mt_fh_isnum(_n) || _n < 0 || _n > MT_FH_COUNT_MAX) { return mt_fh_bad(); }
            if (_has(_kind, _ks[_j])) { _s[$ _ks[_j]] = _n; } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _s };
    }
    return mt_fh_bad();
}

// Pronouns: language -> short selection. The game swaps a selection it does not know for its default (deserialize_pronouns).
// Bed and save position ("home"): rebuilt from the fields the game writes, never the struct that came; the place is one the game knows.
function mt_fh_place(_v, _rule, _has, _w) {
    if (mt_fh_nullish(_v)) { return { ok: true, v: undefined }; }
    if (!is_struct(_v) || !is_string(_v[$ "location_id"])) { return mt_fh_bad(); }
    if (!_has("location", _v.location_id)) { array_push(_w, "unknown location"); return { ok: true, v: undefined }; }
    if (_rule == "bed") { return { ok: mt_fh_isnum(_v[$ "ni"]), v: { location_id: _v.location_id, ni: _v[$ "ni"] } }; }
    var _p = _v[$ "pos"], _dyn = _v[$ "dyn_index"];
    if (!is_struct(_p) || !mt_fh_isnum(_p[$ "x"]) || !mt_fh_isnum(_p[$ "y"]) || !(mt_fh_nullish(_dyn) || mt_fh_isnum(_dyn))) { return mt_fh_bad(); }
    return { ok: true, v: { location_id: _v.location_id, dyn_index: mt_fh_nullish(_dyn) ? undefined : _dyn, pos: { x: _p.x, y: _p.y } } };
}

function mt_fh_pron(_v) {
    if (!is_struct(_v)) { return mt_fh_bad(); }
    var _ks = struct_get_names(_v), _o = {};
    if (array_length(_ks) > MT_FH_TAGS_MAX) { return mt_fh_bad(); }
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _x = _v[$ _ks[_i]];
        if (string_length(_ks[_i]) > MT_FH_TAGS_MAX || !is_string(_x) || string_length(_x) > MT_FH_NAME_MAX) { return mt_fh_bad(); }
        _o[$ _ks[_i]] = _x;
    }
    return { ok: true, v: _o };
}

// key -> song override. The keys are known places (kind "location") or the index of a dynamic place (kind "index", digits); the value
// is a known song or none. The game reads the song with BELL_SOUNDS/SONGS[...] without a check, so an unknown one must not get in.
function mt_fh_songs(_v, _kind, _has, _w) {
    if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return mt_fh_bad(); }
    var _o = {}, _ks = struct_get_names(_v);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _s = _v[$ _ks[_i]];
        if (!mt_fh_nullish(_s) && !is_string(_s)) { return mt_fh_bad(); }
        var _kok = (_kind == "index") ? mt_fh_digits(_ks[_i]) : _has(_kind, _ks[_i]);
        if (_kok && (mt_fh_nullish(_s) || _has("song", _s))) { _o[$ _ks[_i]] = mt_fh_nullish(_s) ? undefined : _s; } else { array_push(_w, "unknown song"); }
    }
    return { ok: true, v: _o };
}

function mt_fh_digits(_s) {
    if (!is_string(_s) || string_length(_s) < 1 || string_length(_s) > 6) { return false; }
    for (var _i = 1; _i <= string_length(_s); _i++) {
        if (string_pos(string_char_at(_s, _i), "0123456789") == 0) { return false; }
    }
    return true;
}

// Quest artifacts: key -> none, a short scalar, or a flat struct of those (a score, a prize { item } / { animal, animal_cosmetic }).
function mt_fh_qart(_v) {
    if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return mt_fh_bad(); }
    var _ks = struct_get_names(_v), _o = {};
    if (array_length(_ks) > MT_FH_RENOWN_MAX) { return mt_fh_bad(); }
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _x = _v[$ _ks[_i]];
        if (string_length(_ks[_i]) > MT_FH_STR_MAX) { return mt_fh_bad(); }
        if (mt_fh_nullish(_x)) { _o[$ _ks[_i]] = undefined; continue; }
        if (mt_fh_scalar(_x)) { _o[$ _ks[_i]] = _x; continue; }
        if (!is_struct(_x)) { return mt_fh_bad(); }
        var _in = struct_get_names(_x), _c = {};
        if (array_length(_in) > MT_FH_TAGS_MAX) { return mt_fh_bad(); }
        for (var _j = 0; _j < array_length(_in); _j++) {
            var _y = _x[$ _in[_j]];
            if (string_length(_in[_j]) > MT_FH_STR_MAX || !(mt_fh_nullish(_y) || mt_fh_scalar(_y))) { return mt_fh_bad(); }
            _c[$ _in[_j]] = mt_fh_nullish(_y) ? undefined : _y;
        }
        _o[$ _ks[_i]] = _c;
    }
    return { ok: true, v: _o };
}

// A free list of short strings and numbers (cosmetics, songs, used objects): copied, nothing else gets through.
function mt_fh_slist(_v) {
    if (!is_array(_v) || array_length(_v) > MT_FH_LIST_MAX) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        if (!mt_fh_scalar(_v[_i])) { return mt_fh_bad(); }
        array_push(_o, _v[_i]);
    }
    return { ok: true, v: _o };
}

// The looks: 1 to 16 presets { assets: [{ name, lut_index }], skin_tone, eyes }. An asset the game does not know drops (the game adds defaults).
function mt_fh_presets(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) < 1 || array_length(_v) > MT_FH_PRESETS_MAX) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _pr = _v[_i];
        if (!is_struct(_pr) || !is_array(_pr[$ "assets"]) || array_length(_pr.assets) > MT_FH_ASSETS_MAX
            || !mt_fh_isnum(_pr[$ "skin_tone"]) || !mt_fh_isnum(_pr[$ "eyes"])) { return mt_fh_bad(); }
        var _as = [];
        for (var _j = 0; _j < array_length(_pr.assets); _j++) {
            var _a = _pr.assets[_j];
            if (!is_struct(_a) || !is_string(_a[$ "name"]) || string_length(_a.name) > MT_FH_STR_MAX
                || !mt_fh_isnum(_a[$ "lut_index"]) || _a.lut_index < 0) { return mt_fh_bad(); }
            if (_has("asset", _a.name)) { array_push(_as, { name: _a.name, lut_index: _a.lut_index }); } else { array_push(_w, "unknown asset"); }
        }
        array_push(_o, { assets: _as, skin_tone: _pr.skin_tone, eyes: _pr.eyes });
    }
    return { ok: true, v: _o };
}

function mt_fh_size_ok(_mode, _n) {
    if (_mode == "bag") { return (_n >= 10 && _n <= 100 && _n % 10 == 0); } // starts with 10, grows by 10 with each bag expansion
    if (_mode == "armor") { return (_n == 5); }
    return (_n <= MT_FH_SLOTS_MAX);
}

// Bag, armor (or the renown reward box): an array of slots { required_tags, item, count } as Inventory.serialize writes it.
// Each slot is rebuilt: a "members" list or any other extra the file carries is gone.
function mt_fh_inv(_v, _mode, _has, _sane, _w) {
    if (!is_array(_v) || !mt_fh_size_ok(_mode, array_length(_v))) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _r = mt_fh_slot(_v[_i], _has, _sane, _w);
        if (!_r.ok) { return mt_fh_bad(); }
        array_push(_o, _r.v);
    }
    return { ok: true, v: _o };
}

function mt_fh_slot(_sl, _has, _sane, _w) {
    if (!is_struct(_sl)) { return mt_fh_bad(); }
    var _tags = _sl[$ "required_tags"];
    if (!is_array(_tags) || array_length(_tags) > MT_FH_TAGS_MAX) { return mt_fh_bad(); }
    var _tg = [];
    for (var _t = 0; _t < array_length(_tags); _t++) {
        if (!mt_fh_scalar(_tags[_t])) { return mt_fh_bad(); }
        array_push(_tg, _tags[_t]);
    }
    var _out = { required_tags: _tg, item: undefined, count: 0 };
    var _it = _sl[$ "item"];
    if (mt_fh_nullish(_it)) { return { ok: true, v: _out }; } // an empty slot has count 0, whatever the file says
    var _n = _sl[$ "count"];
    if (!mt_fh_isnum(_n) || _n < 1 || _n > 999 || floor(_n) != _n) { return mt_fh_bad(); }
    var _r = mt_fh_item(_it, _has, _w);
    if (!_r.ok) { return mt_fh_bad(); }
    if (_r.v == undefined) { return { ok: true, v: _out }; }
    var _good = 1;
    try { _good = _sane(_r.v, _n); } catch (_e) { _good = 1; }
    if (_good == 2) { return mt_fh_bad(); } // more than a stack holds: the figure is wrong, not one item (nothing is thrown away quietly)
    if (_good != 0) { array_push(_w, "unknown item"); return { ok: true, v: _out }; }
    _out.item = _r.v;
    _out.count = _n;
    return { ok: true, v: _out };
}

// A serialized item (LiveItem.serialize) rebuilt with ALL nine keys, so deserialize_live_item (which reads them with a dot) cannot throw.
// ok false: wrong types. v undefined with ok true: a name the game does not know (the item drops, one warning).
function mt_fh_item(_it, _has, _w) {
    if (!is_struct(_it) || !is_string(_it[$ "item_id"]) || string_length(_it.item_id) > MT_FH_STR_MAX) { return mt_fh_bad(); }
    var _o = { item_id: _it.item_id, inner_item: undefined, gold_to_gain: undefined, cosmetic: undefined, animal_cosmetic: undefined,
               infusion: undefined, auto_use: undefined, pet_cosmetic_set_name: undefined, date_photo: undefined };
    var _drop = !_has("item", _it.item_id);
    var _v = _it[$ "inner_item"];
    if (!mt_fh_nullish(_v)) {
        if (!is_string(_v) || string_length(_v) > MT_FH_STR_MAX) { return mt_fh_bad(); }
        if (_has("item", _v)) { _o.inner_item = _v; } else { _drop = true; }
    }
    _v = _it[$ "gold_to_gain"];
    if (!mt_fh_nullish(_v)) { if (!mt_fh_isnum(_v) || _v < 0 || _v > mt_fh_stat_max("gold")) { return mt_fh_bad(); } _o.gold_to_gain = _v; }
    _v = _it[$ "cosmetic"];
    if (!mt_fh_nullish(_v)) { if (!mt_fh_scalar(_v)) { return mt_fh_bad(); } _o.cosmetic = _v; }
    _v = _it[$ "animal_cosmetic"];
    if (!mt_fh_nullish(_v)) {
        if (!is_struct(_v) || !is_string(_v[$ "animal"]) || !mt_fh_scalar(_v[$ "cosmetic"])) { return mt_fh_bad(); }
        if (_has("animal", _v.animal)) { _o.animal_cosmetic = { animal: _v.animal, cosmetic: _v.cosmetic }; } else { _drop = true; }
    }
    _v = _it[$ "infusion"];
    if (!mt_fh_nullish(_v)) {
        if (!is_string(_v)) { return mt_fh_bad(); }
        if (_has("infusion", _v)) { _o.infusion = _v; } else { _drop = true; }
    }
    _v = _it[$ "auto_use"];
    if (!mt_fh_nullish(_v)) { if (typeof(_v) != "bool") { return mt_fh_bad(); } _o.auto_use = _v; }
    _v = _it[$ "pet_cosmetic_set_name"];
    if (!mt_fh_nullish(_v)) { if (!is_string(_v) || string_length(_v) > MT_FH_STR_MAX) { return mt_fh_bad(); } _o.pet_cosmetic_set_name = _v; }
    _v = _it[$ "date_photo"]; // a photo index into the host's photos; the game shows a blank card for one it does not have (spawn_date_photo)
    if (!mt_fh_nullish(_v)) { if (!mt_fh_isnum(_v) || floor(_v) != _v || _v < -1 || _v > MT_FH_COUNT_MAX) { return mt_fh_bad(); } _o.date_photo = _v; }
    if (_drop) { array_push(_w, "unknown item"); return { ok: true, v: undefined }; }
    return { ok: true, v: _o };
}

// The queued renown entries: a known type and its one field each; an entry the game does not know drops.
function mt_fh_renown(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_RENOWN_MAX) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _e = _v[_i];
        if (!is_struct(_e) || !is_string(_e[$ "type"])) { return mt_fh_bad(); }
        if (!_has("renown", _e.type)) { array_push(_w, "unknown renown"); continue; }
        if (_e.type == "gold") {
            if (!mt_fh_isnum(_e[$ "gold"]) || _e.gold < 0) { return mt_fh_bad(); }
            array_push(_o, { type: "gold", gold: _e.gold });
        } else if (_e.type == "museum_donation") {
            if (!is_string(_e[$ "item"])) { return mt_fh_bad(); }
            if (_has("item", _e.item)) { array_push(_o, { type: "museum_donation", item: _e.item }); } else { array_push(_w, "unknown item"); }
        } else if (_e.type == "quest") {
            if (!is_string(_e[$ "quest_key"]) || string_length(_e.quest_key) > MT_FH_STR_MAX) { return mt_fh_bad(); }
            if (_has("quest", _e.quest_key)) { array_push(_o, { type: "quest", quest_key: _e.quest_key }); } else { array_push(_w, "unknown quest"); }
        } else { array_push(_w, "unknown renown"); }
    }
    return { ok: true, v: _o };
}

// A letter is { path, read, items_taken } and nothing else.
function mt_fh_mail(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_MAIL_MAX) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _m = _v[_i];
        if (!is_struct(_m) || !is_string(_m[$ "path"]) || typeof(_m[$ "read"]) != "bool" || typeof(_m[$ "items_taken"]) != "bool") { return mt_fh_bad(); }
        if (_has("letter", _m.path)) { array_push(_o, { path: _m.path, read: _m.read, items_taken: _m.items_taken }); } else { array_push(_w, "unknown letter"); }
    }
    return { ok: true, v: _o };
}

function mt_fh_dhist(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_LIST_MAX) { return mt_fh_bad(); }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _e = _v[_i];
        if (!is_struct(_e) || !is_string(_e[$ "date"]) || !is_string(_e[$ "npc"]) || !mt_fh_isnum(_e[$ "timestamp"])) { return mt_fh_bad(); }
        if (_has("date", _e.date) && _has("npc", _e.npc)) { array_push(_o, { date: _e.date, npc: _e.npc, timestamp: _e.timestamp }); } else { array_push(_w, "unknown date"); }
    }
    return { ok: true, v: _o };
}

// The mount, field by field: a known kind (else none, with a warning) and a known sex, short text, numbers where numbers belong.
function mt_fh_mount(_v, _has, _w) {
    if (mt_fh_nullish(_v)) { return { ok: true, v: undefined }; }
    if (!is_struct(_v) || !is_string(_v[$ "kind"]) || !is_string(_v[$ "sex"]) || !is_string(_v[$ "name"])
        || string_length(_v.name) > MT_FH_NAME_MAX || string_pos("\n", _v.name) != 0 || !mt_fh_isnum(_v[$ "variant"])
        || !_has("sex", _v.sex)) { return mt_fh_bad(); }
    var _cos = _v[$ "cosmetic"], _mir = _v[$ "mount_mirroring_animal"];
    if (!mt_fh_nullish(_cos) && !mt_fh_scalar(_cos)) { return mt_fh_bad(); }
    if (!mt_fh_nullish(_mir) && !mt_fh_isnum(_mir)) { return mt_fh_bad(); }
    if (!_has("animal", _v.kind)) { array_push(_w, "unknown animal"); return { ok: true, v: undefined }; }
    return { ok: true, v: { kind: _v.kind, variant: _v.variant, sex: _v.sex, name: _v.name,
                            cosmetic: mt_fh_nullish(_cos) ? undefined : _cos, mount_mirroring_animal: mt_fh_nullish(_mir) ? undefined : _mir } };
}

function mt_fh_touch(_inv) {
    for (var _i = 0; _i < _inv.size(); _i++) { _inv.slot(_i).updates += 1; }
}

function mt_fh_stats(_v, _has, _w) {
    if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return mt_fh_bad(); }
    var _o = {};
    var _ks = mt_fh_stat_keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        var _x = _v[$ _ks[_i]];
        if (!mt_fh_isnum(_x) || _x < mt_fh_stat_min(_ks[_i]) || _x > mt_fh_stat_max(_ks[_i])) { return mt_fh_bad(); }
        _o[$ _ks[_i]] = _x;
    }
    var _ai = _v[$ "ancient_inspiration_time"];
    if (!mt_fh_nullish(_ai)) {
        if (!mt_fh_isnum(_ai)) { return mt_fh_bad(); }
        _o.ancient_inspiration_time = _ai;
    }
    var _soup = _v[$ "ate_perpetual_soup_today"];
    if (_soup != undefined) {
        if (typeof(_soup) != "bool") { return mt_fh_bad(); }
        _o.ate_perpetual_soup_today = _soup;
    }
    var _pa = _v[$ "perks_active"];
    if (_pa != undefined) {
        if (!is_struct(_pa)) { return mt_fh_bad(); }
        var _po = {}, _pk = struct_get_names(_pa);
        for (var _j = 0; _j < array_length(_pk); _j++) {
            if (typeof(_pa[$ _pk[_j]]) != "bool") { return mt_fh_bad(); }
            if (_has("perk", _pk[_j])) { _po[$ _pk[_j]] = _pa[$ _pk[_j]]; } else { array_push(_w, "unknown perk"); }
        }
        _o.perks_active = _po;
    }
    // status_effects and end_of_day_status are this day's state, not the figure's: apply keeps the player's own.
    return { ok: true, v: _o };
}

// The whole figure { <section>: { <key>: value } } before anything is set. Returns
//   { ok, bad: { <section>: why }, sec: { <section>: cleaned }, warns: [..] }
// ok is false when any section is wrong or over a limit. Unknown sections and unknown keys are dropped with a warning.
// _has(kind, name): is this name known to the game. _sane(item, count): 0 the item is fine, 1 it drops, 2 the stack is too big (bad).
// A rule that throws counts as a bad section, never as an error out of here.
function mt_fh_check(_fig, _has, _sane) {
    var _res = { ok: true, bad: {}, sec: {}, warns: [] };
    if (!is_struct(_fig)) { _res.ok = false; _res.bad[$ "*"] = "not a figure"; return _res; }
    var _names = struct_get_names(_fig);
    for (var _i = 0; _i < array_length(_names); _i++) {
        var _sn = _names[_i];
        var _rules = mt_fh_rules(_sn);
        if (_rules == undefined) { array_push(_res.warns, "unknown section"); continue; }
        var _data = _fig[$ _sn];
        if (!is_struct(_data)) { _res.ok = false; _res.bad[$ _sn] = "not a struct"; continue; }
        if (string_length(json_stringify(_data)) > MT_FH_SEC_MAX) { _res.ok = false; _res.bad[$ _sn] = "too big"; continue; }
        var _clean = {}, _why = undefined;
        var _ks = struct_get_names(_data);
        var _req = mt_fh_required(_sn);
        for (var _q = 0; _q < array_length(_req); _q++) {
            if (!array_contains(_ks, _req[_q])) { _why = (_why == undefined ? "missing " : _why + ",") + _req[_q]; }
        }
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _rule = _rules[$ _ks[_j]];
            if (_rule == undefined) { array_push(_res.warns, "unknown key"); continue; }
            var _r = undefined;
            try { _r = mt_fh_val(_rule, _data[$ _ks[_j]], _has, _sane, _res.warns); } catch (_e) { _r = mt_fh_bad(); }
            if (!_r.ok) { _why = (_why == undefined ? "bad " : _why + ",") + _ks[_j]; continue; }
            _clean[$ _ks[_j]] = _r.v;
        }
        if (_why != undefined) { _res.ok = false; _res.bad[$ _sn] = _why; continue; }
        _res.sec[$ _sn] = _clean;
    }
    if (_res.ok) { // a figure that sets nothing (an empty one, only unknown sections) is no figure
        var _ap = mt_fh_applied_sections(), _any = false;
        for (var _a = 0; _a < array_length(_ap); _a++) { if (_res.sec[$ _ap[_a]] != undefined) { _any = true; } }
        if (!_any) { _res.ok = false; _res.bad[$ "*"] = "no section"; }
    }
    return _res;
}

// ---------------------------------------------------------------- names known to the game (cached once)

function mt_fh_name_set(_to_string, _len) {
    var _s = {};
    for (var _i = 0; _i < _len; _i++) { _s[$ string(_to_string(_i))] = true; }
    return _s;
}

function mt_fh_has(_kind, _name) {
    var _c = global[$ "mp_fh_names"];
    if (_c == undefined) {
        _c = {
            item: mt_fh_name_set(item_id_to_string, ItemId.LEN),
            perk: mt_fh_name_set(perk_to_string, Perk.LEN),
            spell: mt_fh_name_set(spell_to_string, Spell.LEN),
            tutorial: mt_fh_name_set(tutorial_to_string, Tutorial.LEN),
            season: mt_fh_name_set(season_to_string, Season.LEN),
            date: mt_fh_name_set(date_to_string, Date.LEN),
            monster: mt_fh_name_set(monster_id_to_string, MonsterId.LEN),
            skill: mt_fh_name_set(skill_to_string, Skill.LEN),
            location: mt_fh_name_set(location_id_to_string, LocationId.LEN),
            npc: mt_fh_name_set(npc_id_to_string, NpcId.LEN),
            animal: mt_fh_name_set(animal_kind_to_string, AnimalKind.LEN),
            infusion: mt_fh_name_set(infusion_to_string, Infusion.LEN),
            sex: mt_fh_name_set(sex_to_string, Sex.LEN),
            renown: mt_fh_name_set(function(_i) { return renown_entry_type_to_string(_i); }, RenownEntryType.LEN), // only ever called in the game: not as a value
        };
        global.mp_fh_names = _c;
    }
    if (_kind == "letter") { return LETTERS.contains_key(_name); }
    if (_kind == "quest") { return QUESTS.contains_key(_name); }
    if (_kind == "song") { return (is_struct(SONGS) && struct_exists(SONGS, _name)); }
    if (_kind == "bell") { return (is_struct(BELL_SOUNDS) && struct_exists(BELL_SOUNDS, _name)); }
    if (_kind == "asset") { return (PLAYER_ANIMATION_DATABASE.player_assets.get(_name) != undefined); }
    var _set = _c[$ _kind];
    return (_set != undefined && _set[$ _name] == true);
}

function mt_fh_check_now(_fig) {
    return mt_fh_check(_fig, mt_fh_has, mt_fh_item_sane_json);
}

// The item's plausibility for the figure (the extras are typed in mt_fh_item; the quest-loot rule of mp_ql_item_sane is for loot, not
// for what a player legitimately carries). 0 fine, 1 the item drops (the game does not know it), 2 the stack is above the item's maximum.
function mt_fh_item_sane_json(_it, _n) {
    var _li = deserialize_live_item(_it);
    if (_li.item_id == ItemId.UnknownItem) { return 1; }
    if ((_li.item_id == ItemId.RecipeScroll || _li.item_id == ItemId.CraftingScroll) && _li[$ "inner_item"] == ItemId.UnknownItem) { return 1; }
    return (_n <= (_li.prototype.max_stack ?? 999)) ? 0 : 2;
}

// ---------------------------------------------------------------- read (mirror of SaveGame.gml "player")

// JSON null is a pointer in this engine: back to undefined. Deep copy, so the figure never shares a live struct with the game.
function mt_fh_clone(_v) {
    if (is_array(_v)) {
        var _a = [];
        for (var _i = 0; _i < array_length(_v); _i++) { array_push(_a, mt_fh_clone(_v[_i])); }
        return _a;
    }
    if (is_struct(_v)) {
        var _s = {};
        var _ks = struct_get_names(_v);
        for (var _j = 0; _j < array_length(_ks); _j++) { _s[$ _ks[_j]] = mt_fh_clone(_v[$ _ks[_j]]); }
        return _s;
    }
    if (typeof(_v) == "ptr") { return undefined; }
    return _v;
}

// Only entries above 0 (the game writes every item id).
function mt_fh_nonzero(_s) {
    var _o = {};
    var _ks = struct_get_names(_s);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_s[$ _ks[_i]] > 0) { _o[$ _ks[_i]] = _s[$ _ks[_i]]; }
    }
    return _o;
}

function mt_fh_read_section(_sn) {
    switch (_sn) {
        case "id":    return { name: ARI.name, birthday: ARI.birthday, pronouns: ARI.pronouns };
        case "look":  return { presets: apply_func(ARI.presets.to_array(), function(e) { return e.serialize(); }),
                               preset_index_selected: ARI.preset_index_selected };
        case "core": {
            var _st = ARI.serialize_stats();
            struct_remove(_st, "renown"); // shared (number sync "r")
            return { stats: _st };
        }
        case "inv":   return { inventory: ARI.inventory.serialize(), armor: ARI.armor.serialize() };
        case "mail":  return { inbox: ARI.inbox.serialize() };
        case "home":  return { last_bed_used: opt_and_then(ARI.last_bed_used, function(v) {
                                   return { location_id: location_id_to_string(v.location_id), ni: v.ni };
                               }),
                               save_position: serialize_location_position(ARI.save_position),
                               dir: instance_exists(obj_ari) ? obj_ari.dir : undefined };
        case "mount": return { mount: opt_and_then(ARI.mount, function(mount) {
                                   return { kind: animal_kind_to_string(mount.kind), variant: mount.variant,
                                            sex: sex_to_string(mount.sex), name: mount.name, cosmetic: mount.cosmetic,
                                            mount_mirroring_animal: ARI.mount_mirroring_animal };
                               }) };
        case "day": return {
            ate_soup: ATE_SOUP,
            world_fountains: serialize_array_bool(WORLD_FOUNTAINS, location_id_to_string),
            used_wishing_well: USED_WISHING_WELL,
            festival_date_partner: opt_and_then(ARI.festival_date_partner, npc_id_to_string),
            has_seen_treasure_level_today: ARI.has_seen_treasure_level_today,
            has_seen_ritual_level_today: ARI.has_seen_ritual_level_today,
            has_seen_arena_level_today: ARI.has_seen_arena_level_today,
            has_gossiped_today: ARI.has_gossiped_today,
            used_object_today: serialize_array_bool(ARI.used_object_today, object_id_to_string),
            has_left_house_today: ARI.has_left_house_today,
        };
        case "book": return {
            skill_xp: array_to_struct(ARI.skill_xp, skill_to_string),
            perks: serialize_array_bool(ARI.perks, perk_to_string),
            spells_learned: serialize_array_bool(ARI.spells_learned, spell_to_string),
            pinned_spell: opt_and_then(ARI.pinned_spell, spell_to_string),
            items_acquired: serialize_array_bool(ARI.items_acquired, item_id_to_string),
            items_sold: mt_fh_nonzero(array_to_struct(ARI.items_sold, item_id_to_string)),
            monsters_killed: mt_fh_nonzero(array_to_struct(ARI.monsters_killed, monster_id_to_string)),
            recipe_unlocks: serialize_array_bool(ARI.recipe_unlocks, item_id_to_string),
            recipes_created: serialize_array_bool(ARI.recipes_created, item_id_to_string),
            morning_recipe_unlocks: serialize_array_bool(ARI.morning_recipe_unlocks, item_id_to_string),
            tutorials_seen: serialize_array_bool(ARI.tutorials_seen, tutorial_to_string),
            legendary_fish_caught: serialize_array_bool(ARI.legendary_fish_caught, season_to_string),
            cosmetic_unlocks: ARI.cosmetic_unlocks.keys(),
            seen_cosmetics: ARI.seen_cosmetics.keys(),
            annual_item_purchase_bans: serialize_array_bool(ARI.annual_item_purchase_bans, item_id_to_string),
            animal_variant_unlocks: apply_func(array_to_struct(ARI.animal_variant_unlocks, animal_kind_to_string),
                function(hash) { return hash.keys(); }),
            animal_cosmetic_unlocks: apply_func(array_to_struct(ARI.animal_cosmetic_unlocks, animal_kind_to_string),
                function(hash) { return hash.keys(); }),
            pet_cosmetic_sets_unlocked: ARI.pet_cosmetic_sets_unlocked,
            pet_skin_unlocks: ARI.pet_skin_unlocks,
            date_unlocks: serialize_array_bool(ARI.date_unlocks, date_to_string),
            date_history: apply_func(clone_value(ARI.date_history), function(v) {
                return { date: date_to_string(v.date), npc: npc_id_to_string(v.npc), timestamp: v.timestamp };
            }),
            song_unlocks: ARI.song_unlocks,
            song_overrides: array_to_struct(ARI.song_overrides, location_id_to_string),
            dyn_song_overrides: ARI.dyn_song_overrides,
            bell_sound: ARI.bell_sound,
            quest_artifacts: ARI.quest_artifacts.inner,
            crown_cooldown: ARI.crown_cooldown,
            pending_renown_entries: ARI.pending_renown_entries.map_to(serialize_renown_entry).to_array(),
            renown_reward_inventory: RENOWN_REWARD_INVENTORY.serialize(),
            secret_narrows: SECRET_NARROWS, secret_beach: SECRET_BEACH, secret_tower: SECRET_TOWER,
            disable_break_ups: ARI.disable_break_ups, disable_break_up_letters: ARI.disable_break_up_letters,
        };
    }
    return undefined;
}

// This player's figure now, as { <section>: {...} }. A section that cannot be read is left out and logged.
function mt_fh_read() {
    var _fig = {};
    var _ns = mt_fh_section_names();
    for (var _i = 0; _i < array_length(_ns); _i++) {
        try {
            _fig[$ _ns[_i]] = mt_fh_clone(mt_fh_read_section(_ns[_i]));
        } catch (_e) {
            show_debug_message("[MT] figure: section " + _ns[_i] + " not readable: " + string(_e));
        }
    }
    return _fig;
}

// ---------------------------------------------------------------- apply (mirror of the player part of LoadGame.gml)

function mt_fh_apply_section(_sn, _d) {
    switch (_sn) {
        case "id":
            ARI.name = _d.name;
            ARI.birthday = _d.birthday;
            ARI.deserialize_pronouns(_d.pronouns);
            break;
        case "look":
            ARI.presets = ListFromArray(apply_func(_d.presets, player_animation_assets_deserialize));
            ARI.preset_index_selected = clamp(_d.preset_index_selected, 0, max(0, ARI.presets.count() - 1));
            if (instance_exists(obj_ari)) { obj_ari.change_preset(ARI.preset_index_selected); }
            break;
        case "core": {
            var _st = _d.stats;
            var _own = ARI.serialize_stats();
            _st.gold = _own.gold;       // the shared purse (until S30) and the shared renown stay as they are
            _st.renown = _own.renown;
            _st.status_effects = _own.status_effects;
            _st.end_of_day_status = _own.end_of_day_status;
            if (_st[$ "ancient_inspiration_time"] == undefined) { _st.ancient_inspiration_time = _own.ancient_inspiration_time; }
            ARI.deserialize_stats(_st);
            break;
        }
        case "inv":
            ARI.inventory.deserialize(_d.inventory);
            ARI.armor.deserialize(_d.armor);
            mt_fh_touch(ARI.inventory);   // deserialize does not bump slot.updates, and the hotbar and armor menus only redraw on that
            mt_fh_touch(ARI.armor);
            break;
        case "mail":
            ARI.inbox.contents.clear();
            ARI.inbox.deserialize(_d.inbox);
            break;
        case "mount": {
            var _m = _d.mount;
            if (_m == undefined) { ARI.mount = undefined; break; }
            ARI.mount = create_default_mount("mistmare");
            ARI.mount.kind = string_to_animal_kind(_m.kind);
            ARI.mount.variant = _m.variant;
            ARI.mount.sex = string_to_sex(_m.sex);
            ARI.mount.name = _m.name;
            ARI.mount.cosmetic = _m.cosmetic;
            ARI.mount.mount_mirroring_animal = _m[$ "mount_mirroring_animal"];
            ARI.mount.prototype = ANIMAL_PROTOTYPES[ARI.mount.kind];
            break;
        }
        case "day":
            if (_d[$ "ate_soup"] != undefined) { ATE_SOUP = _d.ate_soup; }
            if (_d[$ "used_wishing_well"] != undefined) { USED_WISHING_WELL = _d.used_wishing_well; }
            if (_d[$ "world_fountains"] != undefined) {
                WORLD_FOUNTAINS = deserialize_array_bool(_d.world_fountains, try_string_to_location_id, LocationId.LEN);
            }
            if (_d[$ "used_object_today"] != undefined) {
                ARI.used_object_today = deserialize_array_bool(_d.used_object_today, function(_n) { return try_string_to_object_id(_n); }, ObjectId.LEN);
            }
            ARI.festival_date_partner = opt_and_then(_d[$ "festival_date_partner"], string_to_npc_id);
            ARI.has_seen_treasure_level_today = _d[$ "has_seen_treasure_level_today"] ?? ARI.has_seen_treasure_level_today;
            ARI.has_seen_ritual_level_today = _d[$ "has_seen_ritual_level_today"] ?? ARI.has_seen_ritual_level_today;
            ARI.has_seen_arena_level_today = _d[$ "has_seen_arena_level_today"] ?? ARI.has_seen_arena_level_today;
            ARI.has_gossiped_today = _d[$ "has_gossiped_today"] ?? ARI.has_gossiped_today;
            ARI.has_left_house_today = _d[$ "has_left_house_today"] ?? ARI.has_left_house_today;
            break;
        case "book":
            mt_fh_apply_book(_d);
            break;
    }
}

function mt_fh_apply_book(_d) {
    if (_d[$ "skill_xp"] != undefined) {
        apply_struct_to_array(ARI.skill_xp, _d.skill_xp, string_to_skill);
        for (var _i = 0; _i < Skill.LEN; _i++) { ARI.skill_xp[_i] = clamp(ARI.skill_xp[_i], 0, MAX_SKILL_LEVEL_COSTS[_i]); }
    }
    if (_d[$ "perks"] != undefined) { ARI.perks = deserialize_array_bool(_d.perks, try_string_to_perk, Perk.LEN); }
    if (_d[$ "spells_learned"] != undefined) { ARI.spells_learned = deserialize_array_bool(_d.spells_learned, try_string_to_spell, Spell.LEN); }
    if (_d[$ "pinned_spell"] != undefined || _d[$ "spells_learned"] != undefined) {
        ARI.set_pinned_spell(opt_and_then(_d[$ "pinned_spell"], try_string_to_spell));
    }
    if (_d[$ "items_acquired"] != undefined) {
        ARI.items_acquired = deserialize_array_bool(_d.items_acquired, try_string_to_item_id, ItemId.LEN);
        ARI.build_almanac_items_remaining();
    }
    if (_d[$ "items_sold"] != undefined) { apply_struct_to_array(ARI.items_sold, _d.items_sold, try_string_to_item_id); }
    if (_d[$ "monsters_killed"] != undefined) { apply_struct_to_array(ARI.monsters_killed, _d.monsters_killed, try_string_to_monster_id); }
    if (_d[$ "recipe_unlocks"] != undefined) { ARI.recipe_unlocks = deserialize_array_bool(_d.recipe_unlocks, try_string_to_item_id, ItemId.LEN); }
    if (_d[$ "recipes_created"] != undefined) { ARI.recipes_created = deserialize_array_bool(_d.recipes_created, try_string_to_item_id, ItemId.LEN); }
    if (_d[$ "morning_recipe_unlocks"] != undefined) {
        ARI.morning_recipe_unlocks = deserialize_array_bool(_d.morning_recipe_unlocks, try_string_to_item_id, ItemId.LEN);
    }
    if (_d[$ "tutorials_seen"] != undefined) { ARI.tutorials_seen = deserialize_array_bool(_d.tutorials_seen, string_to_tutorial, Tutorial.LEN); }
    if (_d[$ "legendary_fish_caught"] != undefined) {
        ARI.legendary_fish_caught = deserialize_array_bool(_d.legendary_fish_caught, string_to_season, Season.LEN);
    }
    if (_d[$ "cosmetic_unlocks"] != undefined) { ARI.cosmetic_unlocks = HashSetFromArray(_d.cosmetic_unlocks); }
    if (_d[$ "seen_cosmetics"] != undefined) { ARI.seen_cosmetics = HashSetFromArray(_d.seen_cosmetics); }
    if (_d[$ "annual_item_purchase_bans"] != undefined) {
        ARI.annual_item_purchase_bans = deserialize_array_bool(_d.annual_item_purchase_bans, try_string_to_item_id, ItemId.LEN);
    }
    if (_d[$ "animal_variant_unlocks"] != undefined) {
        apply_struct_to_array(ARI.animal_variant_unlocks, _d.animal_variant_unlocks, string_to_animal_kind, HashSetFromArray);
    }
    if (_d[$ "animal_cosmetic_unlocks"] != undefined) {
        apply_struct_to_array(ARI.animal_cosmetic_unlocks, _d.animal_cosmetic_unlocks, string_to_animal_kind, HashSetFromArray);
    }
    if (_d[$ "pet_cosmetic_sets_unlocked"] != undefined) { ARI.pet_cosmetic_sets_unlocked = _d.pet_cosmetic_sets_unlocked; }
    if (_d[$ "pet_skin_unlocks"] != undefined) { ARI.pet_skin_unlocks = _d.pet_skin_unlocks; }
    if (_d[$ "date_unlocks"] != undefined) { ARI.date_unlocks = deserialize_array_bool(_d.date_unlocks, string_to_date, Date.LEN); }
    if (_d[$ "date_history"] != undefined) {
        ARI.date_history = apply_func(_d.date_history, function(v) {
            v.date = string_to_date(v.date);
            v.npc = string_to_npc_id(v.npc);
            return v;
        });
    }
    if (_d[$ "song_unlocks"] != undefined) { ARI.song_unlocks = _d.song_unlocks; }
    if (_d[$ "song_overrides"] != undefined) {
        var _ks = struct_get_names(_d.song_overrides);
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _lid = try_string_to_location_id(_ks[_j]);
            if (_lid != undefined) { ARI.song_overrides[_lid] = _d.song_overrides[$ _ks[_j]]; }
        }
    }
    if (_d[$ "dyn_song_overrides"] != undefined) { ARI.dyn_song_overrides = _d.dyn_song_overrides; }
    if (_d[$ "bell_sound"] != undefined) { ARI.bell_sound = _d.bell_sound; }
    if (_d[$ "quest_artifacts"] != undefined) { ARI.quest_artifacts = MapWrap(_d.quest_artifacts); }
    ARI.crown_cooldown = _d[$ "crown_cooldown"]; // undefined means none, as in load_game
    if (_d[$ "pending_renown_entries"] != undefined) {
        ARI.pending_renown_entries = ListFromArray(_d.pending_renown_entries).map(deserialize_renown_entry);
    }
    if (_d[$ "renown_reward_inventory"] != undefined) { RENOWN_REWARD_INVENTORY.deserialize(_d.renown_reward_inventory); }
    if (_d[$ "secret_narrows"] != undefined) { SECRET_NARROWS = _d.secret_narrows; }
    if (_d[$ "secret_beach"] != undefined) { SECRET_BEACH = _d.secret_beach; }
    if (_d[$ "secret_tower"] != undefined) { SECRET_TOWER = _d.secret_tower; }
    if (_d[$ "disable_break_ups"] != undefined) { ARI.disable_break_ups = _d.disable_break_ups; }
    if (_d[$ "disable_break_up_letters"] != undefined) { ARI.disable_break_up_letters = _d.disable_break_up_letters; }
}

// Check the whole figure, then set it. Returns { ok, applied: [sections], failed: [sections], undone, bad, warns }; nothing is set when
// the check fails. When a section fails half way, the sections already set (and the failed one) are put back from her own figure
// read before, so no mix of old and new figure stays (undone: whether that worked).
function mt_fh_apply(_fig) {
    var _chk = mt_fh_check_now(_fig);
    var _out = { ok: _chk.ok, applied: [], failed: [], undone: false, bad: _chk.bad, warns: _chk.warns };
    if (!_chk.ok) { return _out; }
    var _own = mt_fh_read();
    var _clean = mt_fh_clone(_chk.sec); // loading mutates the structs it gets (as the game's own load does)
    var _ns = mt_fh_applied_sections();
    for (var _i = 0; _i < array_length(_ns); _i++) {
        var _sn = _ns[_i];
        if (_clean[$ _sn] == undefined) { continue; }
        try {
            mt_fh_apply_section(_sn, _clean[$ _sn]);
            array_push(_out.applied, _sn);
        } catch (_e) {
            array_push(_out.failed, _sn);
            show_debug_message("[MT] figure: section " + _sn + " not set: " + string(_e));
            break; // the rest would sit on a half figure
        }
    }
    if (array_length(_out.failed) > 0) { _out.undone = mt_fh_undo(_own, _out.applied, _out.failed); }
    return _out;
}

// Put her own sections back (best effort, each in its own try).
function mt_fh_undo(_own, _applied, _failed) {
    var _all = true;
    var _ns = mt_fh_applied_sections();
    for (var _i = 0; _i < array_length(_ns); _i++) {
        var _sn = _ns[_i];
        if (!array_contains(_applied, _sn) && !array_contains(_failed, _sn)) { continue; }
        if (_own[$ _sn] == undefined) { _all = false; continue; }
        try { mt_fh_apply_section(_sn, mt_fh_clone(_own[$ _sn])); } catch (_e) { _all = false; show_debug_message("[MT] figure: section " + _sn + " not put back: " + string(_e)); }
    }
    return _all;
}

// ---------------------------------------------------------------- store: one file per host save, two generations

// "<dir>/game-<prefix>-<ident>.sav" -> "<prefix>-<ident>". The file name only (after the last / or \), letters, digits, - and _ only;
// empty when the path carries no game ident, so a path can never end up in the figure file's name.
function mt_fh_ident(_save_path) {
    var _p = string(_save_path);
    var _b = 0;
    for (var _i = string_length(_p); _i >= 1; _i--) {
        var _c = string_char_at(_p, _i);
        if (_c == "/" || _c == "\\") { _b = _i; break; }
    }
    var _name = string_copy(_p, _b + 1, string_length(_p) - _b);
    if (string_copy(_name, 1, 5) != "game-") { return ""; }
    var _r = string_copy(_name, 6, string_length(_name) - 5);
    var _dot = string_pos(".", _r);
    if (_dot > 0) { _r = string_copy(_r, 1, _dot - 1); }
    if (string_length(_r) > MT_FH_STR_MAX) { return ""; }
    for (var _k = 1; _k <= string_length(_r); _k++) {
        if (string_pos(string_char_at(_r, _k), MT_FH_IDENT_CHARS) == 0) { return ""; }
    }
    return _r;
}

function mt_fh_file(_save_path, _gen) {
    var _id = mt_fh_ident(_save_path);
    if (_id == "") { return ""; }
    return mmapi_mod_data_dir(MT_MOD) + "/saves/" + _id + (_gen == 1 ? ".fh.1.json" : (_gen == 2 ? ".fh.tmp" : ".fh.json"));
}

function mt_fh_fingerprint() {
    return { wcal: int64(CALENDAR.time), wclk: int64(CLOCK.time) };
}

// A file counts when it parses, has a known version, and every figure in it has keys and sections of the right shape.
// The entries are rebuilt, so the store never holds anything the code does not expect (the sections themselves are checked on apply).
function mt_fh_read_file(_path) {
    if (_path == "" || !file_exists(_path)) { return undefined; }
    var _d = try_read_json_file(_path, undefined, false);
    if (!is_struct(_d) || _d[$ "ver"] != MT_FH_VER || !is_array(_d[$ "figs"]) || array_length(_d.figs) > MT_FH_FIGS_MAX) { return undefined; }
    var _figs = [];
    for (var _i = 0; _i < array_length(_d.figs); _i++) {
        var _e = _d.figs[_i];
        if (!is_struct(_e) || !is_array(_e[$ "keys"]) || array_length(_e.keys) < 1 || array_length(_e.keys) > 8 || !is_struct(_e[$ "sec"])) { return undefined; }
        var _keys = [];
        for (var _k = 0; _k < array_length(_e.keys); _k++) {
            if (!is_string(_e.keys[_k]) || string_length(_e.keys[_k]) > MT_FH_STR_MAX) { return undefined; }
            array_push(_keys, _e.keys[_k]);
        }
        array_push(_figs, { keys: _keys, name: is_string(_e[$ "name"]) ? _e.name : "", rev: mt_fh_isnum(_e[$ "rev"]) ? _e.rev : 1,
                            cal: mt_fh_isnum(_e[$ "cal"]) ? _e.cal : 0, gv: is_string(_e[$ "gv"]) ? _e.gv : "", mv: is_string(_e[$ "mv"]) ? _e.mv : "",
                            sec: _e.sec });
    }
    _d.figs = _figs;
    return _d;
}

// Every generation of a host save that parses, newest first: the tmp file (a crash between the steps leaves it), then 0, then 1.
function mt_fh_load_all(_save_path) {
    var _out = [], _order = [2, 0, 1];
    for (var _i = 0; _i < 3; _i++) {
        var _d = mt_fh_read_file(mt_fh_file(_save_path, _order[_i]));
        if (_d != undefined) { array_push(_out, { file: _d, gen: _order[_i] }); }
    }
    return _out;
}

// Which generation belongs to the world that was loaded: of those whose calendar time is this world's, the one whose clock is nearest
// to the world's clock now (two saves of one day differ in the clock; the first listed wins a tie and when the clock is unknown).
// None matches (the .sav was replaced from outside): the newest, stale.
function mt_fh_pick(_cands, _wcal, _wclk) {
    if (array_length(_cands) == 0) { return undefined; }
    var _best = -1, _bd = 0;
    for (var _i = 0; _i < array_length(_cands); _i++) {
        var _fp = _cands[_i].file[$ "fp"];
        if (!is_struct(_fp) || _fp[$ "wcal"] != _wcal) { continue; }
        var _d = (mt_fh_isnum(_wclk) && mt_fh_isnum(_fp[$ "wclk"])) ? abs(_fp.wclk - _wclk) : 0;
        if (_best < 0 || _d < _bd) { _best = _i; _bd = _d; }
    }
    if (_best >= 0) { return { file: _cands[_best].file, gen: _cands[_best].gen, stale: false }; }
    return { file: _cands[0].file, gen: _cands[0].gen, stale: true };
}

// New generation: tmp, then the old newest becomes generation 1. A crash between the steps leaves a parsing generation.
function mt_fh_write(_save_path, _figs) {
    var _main = mt_fh_file(_save_path, 0);
    if (_main == "") { return false; }
    var _dir = mmapi_mod_data_dir(MT_MOD) + "/saves";
    if (!directory_exists(_dir)) { directory_create(_dir); }
    var _tmp = mt_fh_file(_save_path, 2), _g1 = mt_fh_file(_save_path, 1);
    save_json_file(_tmp, { ver: MT_FH_VER, fp: mt_fh_fingerprint(), figs: _figs });
    if (file_exists(_main)) {
        if (file_exists(_g1)) { file_delete(_g1); }
        file_rename(_main, _g1);
    }
    file_rename(_tmp, _main);
    return true;
}

// ---------------------------------------------------------------- host: the figures it holds, saved and loaded with its game

function mt_fh_epoch() {
    if (global[$ "mp_fh_ep"] == undefined) { global.mp_fh_ep = mp_random_hex(8); }
    return global.mp_fh_ep;
}

function mt_fh_store() {
    if (global[$ "mp_fh_figs"] == undefined) { global.mp_fh_figs = []; }
    return global.mp_fh_figs;
}

function mt_fh_key(_cid) { return "c:" + string(_cid); }

// An installation id as mp_client_id makes it: 16 hex characters.
function mt_fh_valid_cid(_c) {
    if (!is_string(_c) || string_length(_c) != 16) { return false; }
    for (var _i = 1; _i <= 16; _i++) {
        if (string_pos(string_char_at(_c, _i), "0123456789abcdef") == 0) { return false; }
    }
    return true;
}

// Put or replace one figure of the store. _sec are the sections that passed the check; sections that failed keep their old state.
function mt_fh_put(_cid, _name, _sec, _cal) {
    var _st = mt_fh_store();
    var _key = mt_fh_key(_cid);
    for (var _i = 0; _i < array_length(_st); _i++) {
        if (array_contains(_st[_i].keys, _key)) {
            var _old = _st[_i].sec, _ks = struct_get_names(_sec);
            for (var _j = 0; _j < array_length(_ks); _j++) { _old[$ _ks[_j]] = _sec[$ _ks[_j]]; }
            _st[_i].name = _name; _st[_i].cal = _cal; _st[_i].rev += 1;
            return true;
        }
    }
    if (array_length(_st) >= MT_FH_FIGS_MAX) { return false; }
    array_push(_st, { keys: [_key], name: _name, rev: 1, cal: _cal, gv: GAME_VERSION, mv: MT_VERSION, sec: _sec });
    return true;
}

// Everything a loaded save, a New Game or the title leaves behind. The figure store belongs to one save; the next must not inherit it.
function mt_fh_reset() {
    global.mp_fh_figs = [];
    global.mp_fh_ep = undefined;
    global.mp_fh_cands = undefined;
    global.mp_fh_ep_applied = undefined;
    global.mp_fh_retry = undefined;
    global.mp_fh_leave = undefined;
    global.mp_fh_ident = undefined;
    global.mp_fh_state = { state: "none", stale: false, gen: -1 };
    global.mp_fh_loaded = false;       // the running game came from a save file (mt_fh_on_loaded); a New Game did not
    global.mp_fht_ask = undefined;     // the host's question and its answers belong to this save (MpFarmhandTitle.gml)
    global.mp_fht_said_new = {};
    global.mp_fht_said = {};
    mt_fhn_reset(); // which save her morning figure belongs to (MpFarmhandNet.gml)
}

// save.game_saving: the host's figures go next to the save, also when there are none (a host in Solo play, an empty store): the
// file then says "no figures" for this save instead of an older one speaking for it. Not for a joiner (her game is a copy).
function mt_fh_on_saving(_ctx) {
    if (!mt_fh_enabled() || mt_role() == "join") { return; }
    try {
        if (global[$ "mp_fh_cands"] != undefined) { mt_fh_settle(); } // a save on the very first frame must not replace the file with an empty store
        var _t = get_timer();
        mt_fh_write(_ctx.save_path, mt_fh_store());
        global.mp_fh_last_write_us = get_timer() - _t;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "figure file not written: " + string(_e));
    }
}

// save.game_loaded fires at the start of load_game, before it sets calendar and clock: the generations are only read here,
// the choice waits for the first frame after it (mt_fh_tick, MpBoot.gml), when the world is set.
function mt_fh_on_loaded(_ctx) {
    mt_fh_reset();                        // a new epoch and an empty store for every load
    global.mp_fh_ident = mp_ich_save_ident();
    global.mp_fh_loaded = true;
    if (!mt_fh_enabled()) { return; }
    try {
        var _c = mt_fh_load_all(_ctx.save_path);
        if (array_length(_c) > 0) { global.mp_fh_cands = _c; }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "figure file not read: " + string(_e));
    }
}

// The choice of the generation, once per load, as soon as the world is set (game.room_changed does not fire for the first room).
function mt_fh_settle() {
    var _c = global[$ "mp_fh_cands"];
    if (_c == undefined) { return; }
    global.mp_fh_cands = undefined;
    var _p = mt_fh_pick(_c, int64(CALENDAR.time), int64(CLOCK.time));
    if (_p == undefined) { return; }
    global.mp_fh_figs = _p.file.figs;
    global.mp_fh_state = { state: "new", stale: _p.stale, gen: _p.gen };
    if (_p.stale) { mmapi_log_warn(MT_MOD, "figure file does not match this save, newest generation used"); mt_fh_notice("fh_stale"); }
}

function mt_fh_notice(_k) {
    try { create_notification(ANCHOR.wrap_for_local(mt_tr(_k, []))); } catch (_e) { show_debug_message("[MT] figure: notice not shown: " + string(_e)); }
}

// Every frame (MpBoot.gml, before the role check): the generation choice, a New Game (no load event: the save's identifier changed),
// the leave after a bad figure, and the retry of a copy the host made before it knew who asked.
function mt_fh_tick() {
    if (!mt_fh_enabled()) { return; }
    mt_fht_game_tick(); // her temporary save loaded alone, the host's question (MpFarmhandTitle.gml)
    var _id = mp_ich_save_ident();
    var _was = global[$ "mp_fh_ident"];
    if (_was != undefined && _id != undefined && _id != _was) { mt_fh_reset(); }
    if (global[$ "mp_fh_cands"] != undefined) { mt_fh_settle(); }
    var _k = global[$ "mp_fh_leave"];
    if (_k != undefined) {
        global.mp_fh_leave = undefined;
        global.mp_fh_retry = undefined;
        if (mt_role() != "off") { mt_set_role("off"); }
        mt_fh_notice(_k);
        return;
    }
    var _r = global[$ "mp_fh_retry"];
    if (_r == undefined) { return; }
    if (mt_role() != "join") { global.mp_fh_retry = undefined; return; }
    if (get_timer() < _r.due || mp_world_apply_pending()) { return; }
    if (_r.n >= MT_FH_RETRY_MAX) { // the host never learned who she is: stay with her own figure, do not ask again for this epoch
        global.mp_fh_ep_applied = _r.ep;
        global.mp_fh_retry = undefined;
        show_debug_message("[MT] figure: the host did not know who asked, own figure kept");
        return;
    }
    _r.n += 1;
    _r.due = get_timer() + MT_FH_RETRY_US;
    mp_request_world_resync();
    global.mp_resync_wait = MP_RESYNC_RETRY_TICKS;
}

// Host: the figure for the joiner in the world copy, or undefined. The key is the joiner's installation id; seen says the host knew
// who asked (after a join through the title it does not yet: the session binds to her id with the first state packets).
// Nothing in here may throw into the world copy: a broken store entry is skipped, a failure leaves the key out.
function mt_fh_snapshot_part() {
    if (!mt_fh_enabled()) { return undefined; }
    var _part = undefined;
    try {
        mt_fh_settle();
        var _p = global[$ "mp_partner"] ?? global[$ "mp_title_peer"]; // on the title she says who she is with a title state (MpFarmhandTitle.gml)
        var _stt = global[$ "mp_fh_state"] ?? { state: "none", stale: false, gen: -1 };
        // A New Game has no save path yet: the farm is the save it will be written to (SerdeUtils.gml exact_save_path).
        _part = { farm: mmapi_modsave_prefix(Game.last_serde_path ?? exact_save_path(Game.unique_identifier, false)), ep: mt_fh_epoch(), state: _stt.state, stale: _stt.stale, seen: false };
        if (_part.state == "none" && global[$ "mp_fh_loaded"] != true) { _part.state = "new"; } // a fresh farm: nothing of hers to carry over
        var _cid = is_struct(_p) ? _p[$ "player_id"] : undefined;
        if (mt_fh_valid_cid(_cid)) {
            _part.seen = true;
            var _key = mt_fh_key(_cid);
            var _st = mt_fh_store();
            var _found = false;
            for (var _i = 0; _i < array_length(_st); _i++) {
                var _en = _st[_i];
                if (is_struct(_en) && is_array(_en[$ "keys"]) && is_struct(_en[$ "sec"]) && array_contains(_en.keys, _key)) {
                    _found = true;
                    // Checked here too: a broken figure starts no session, and the host learns why (HS16). Unknown names only warn.
                    var _chk = mt_fh_check_now(_en.sec);
                    if (!_chk.ok) {
                        _part.state = "bad";
                        mt_fht_once("fh_bad_host");
                        break;
                    }
                    if (array_length(_chk.warns) > 0) { mt_fht_once("fh_warn_host"); }
                    _part.state = "known";
                    _part.fig = _en.sec;
                    _part.cal = _en[$ "cal"]; // her day, for the rest rule (MpFarmhandTitle.gml)
                    _part.rev = _en[$ "rev"]; // her counter goes on above this (MpFarmhandNet.gml)
                    break;
                }
            }
            if (!_found) { _part.state = mt_fht_host_unknown(_key) ?? _part.state; } // a stored figure nobody plays: the host is asked
            if (_part.state == "none" && global[$ "mp_fht_fhblock"] == true) { mt_fht_once("fh_none_host"); } // the file of this save is gone
            _part.rev = mt_fhn_copy_rev(_part[$ "rev"]); // and above every part the host took in this epoch
        }
    } catch (_ex) {
        show_debug_message("[MT] figure: not added to the world copy: " + string(_ex));
        return undefined;
    }
    return _part;
}

// Joiner: in mp_world_apply, behind the curtain. Once per epoch; only a figure the host knows is set. A copy the host made without
// knowing who asked (seen is not true) does not use the epoch up: a new copy is asked for (mt_fh_tick). A figure that fails the
// check, or a section that fails to set (put back from her own figure), ends the session (mt_fh_tick) instead of running on.
// Returns undefined (nothing to do) or the result of mt_fh_apply.
function mt_fh_snapshot_apply(_snap) {
    var _p = is_struct(_snap) ? _snap[$ "farmhand"] : undefined;
    if (!mt_fh_enabled() || mt_role() != "join" || !is_struct(_p) || !is_string(_p[$ "ep"])) { return undefined; } // a joiner only: the fade runs on after a leave
    var _ep = _p.ep;
    if (global[$ "mp_fh_ep_applied"] == _ep) { return undefined; }
    if (_p[$ "seen"] != true || _p[$ "state"] == "ask") { // ask: the host still chooses which figure is hers; the next copy tells
        if (global[$ "mp_fh_retry"] == undefined) { global.mp_fh_retry = { n: 0, due: get_timer() + MT_FH_RETRY_US, ep: _ep }; }
        return undefined;
    }
    global.mp_fh_retry = undefined;
    global.mp_fh_ep_applied = _ep;
    // Her figure travels to the host (MpFarmhandNet.gml) only once this epoch's figure is hers: after a failed apply the leave that
    // follows (mt_fhn_bye) would send her own figure over the one the host holds.
    global.mp_fhn_j = undefined;
    if (_p[$ "state"] == "bad") { global.mp_fh_leave = "fh_leave"; return undefined; } // broken at the host: she sends nothing over it
    if (is_string(_p[$ "farm"]) && _p.farm != "" && string_length(_p.farm) <= MT_FH_STR_MAX) { global.mp_fht_temp = { farm: _p.farm }; } // her save is now a visit
    if (_p[$ "state"] != "known") { mt_fhn_on_epoch(_p); return undefined; } // the host holds none: hers is the first
    if (!is_struct(_p[$ "fig"])) { return undefined; }
    var _r = undefined;
    try {
        _r = mt_fh_apply(_p.fig);
    } catch (_e) {
        show_debug_message("[MT] figure: apply failed: " + string(_e));
        _r = { ok: false, applied: [], failed: [], undone: false, bad: { all: "threw" }, warns: [] };
    }
    global.mp_fh_last = _r;
    show_debug_message("[MT] figure from the host: ok=" + string(_r.ok) + " applied=" + string(array_length(_r.applied))
        + " failed=" + string(array_length(_r.failed)) + " warns=" + string(array_length(_r.warns)));
    if (!_r.ok || array_length(_r.failed) > 0) { global.mp_fh_leave = "fh_leave"; return _r; }
    if (array_length(_r.warns) > 0) { mt_fht_once("fh_warn"); }
    mt_fht_after_apply(_p); // rest rule and her bed (MpFarmhandTitle.gml)
    mt_fhn_on_epoch(_p);
    if (_p[$ "stale"] == true) { mt_fh_notice("fh_stale"); }
    return _r;
}
