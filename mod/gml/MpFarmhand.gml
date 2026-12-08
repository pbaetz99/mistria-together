// The joiner's figure inside the host's save (S49, docs/PLAN-HOSTSAVE.md). Part 1: read, check, apply, per-save file with two
// generations, and the join path through the world copy (key "farmhand"). Switched off by default (mt_fh_enabled).
// Not in part 1: the continuous FigurePart transport, her temporary save, the title flow, sections pet/npc/facts/scenes/stats/photos.
//
// The figure has the shape the game saves in its file "player" (SaveGame.gml), split into sections. mt_fh_check is pure
// (tests/gml/farmhand.test.js): it gets the name lookup as an argument. Everything else needs the running game.

#macro MT_FH_VER 1
#macro MT_FH_SEC_MAX 262144
#macro MT_FH_OBJ_MAX 65536
#macro MT_FH_LIST_MAX 4096
#macro MT_FH_SLOTS_MAX 128
#macro MT_FH_MAIL_MAX 2048
#macro MT_FH_FIGS_MAX 8
#macro MT_FH_NAME_MAX 40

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

// key -> rule, per section. Rules: bool, num, str, any, obj, list, inv, mail, stats, opt:<kind>, names:<kind>, keys:<kind>.
function mt_fh_rules(_sec) {
    switch (_sec) {
        case "id":    return { name: "name", birthday: "num", pronouns: "obj" };
        case "look":  return { presets: "list", preset_index_selected: "num" };
        case "core":  return { stats: "stats" };
        case "inv":   return { inventory: "inv", armor: "inv" };
        case "mail":  return { inbox: "mail" };
        case "day":   return {
            ate_soup: "any", world_fountains: "names:location", used_wishing_well: "any", festival_date_partner: "opt:npc",
            has_seen_treasure_level_today: "bool", has_seen_ritual_level_today: "bool", has_seen_arena_level_today: "bool",
            has_gossiped_today: "bool", used_object_today: "list", has_left_house_today: "bool" };
        case "home":  return { last_bed_used: "obj", save_position: "obj", dir: "any" };
        case "mount": return { mount: "mount" };
        case "book":  return {
            skill_xp: "keys:skill", perks: "names:perk", spells_learned: "names:spell", pinned_spell: "opt:spell",
            items_acquired: "names:item", items_sold: "keys:item", monsters_killed: "keys:monster",
            recipe_unlocks: "names:item", recipes_created: "names:item", morning_recipe_unlocks: "names:item",
            tutorials_seen: "names:tutorial", legendary_fish_caught: "names:season", cosmetic_unlocks: "list",
            seen_cosmetics: "list", annual_item_purchase_bans: "names:item", animal_variant_unlocks: "okeys:animal",
            animal_cosmetic_unlocks: "okeys:animal", pet_cosmetic_sets_unlocked: "list", pet_skin_unlocks: "list",
            date_unlocks: "names:date", date_history: "dhist", song_unlocks: "list", song_overrides: "obj",
            dyn_song_overrides: "obj", bell_sound: "any", quest_artifacts: "obj", crown_cooldown: "optnum",
            pending_renown_entries: "list", renown_reward_inventory: "inv", secret_narrows: "num", secret_beach: "num",
            secret_tower: "num", disable_break_ups: "bool", disable_break_up_letters: "bool" };
    }
    return undefined;
}

function mt_fh_stat_keys() {
    return ["gold", "essence", "mana_current", "mana_max", "health_current", "base_health", "stamina_current", "base_stamina",
            "free_baths", "invulnerable_hits"];
}

function mt_fh_isnum(_v) {
    return is_real(_v) && _v == _v && abs(_v) <= 1000000000000;
}

// One value against one rule. Returns { ok, v } (ok false: structure wrong or over a limit); _w gets warnings (dropped names).
function mt_fh_val(_rule, _v, _has, _sane, _w) {
    if (_rule == "bool") { return { ok: (typeof(_v) == "bool"), v: _v }; }
    if (_rule == "num")  { return { ok: mt_fh_isnum(_v), v: _v }; }
    if (_rule == "name") { return { ok: (is_string(_v) && string_length(_v) <= MT_FH_NAME_MAX && string_pos("\n", _v) == 0), v: _v }; }
    if (_rule == "optnum") { // null in the file means "none"
        if (_v == undefined || typeof(_v) == "ptr") { return { ok: true, v: undefined }; }
        return { ok: mt_fh_isnum(_v), v: _v };
    }
    if (_rule == "str")  { return { ok: (is_string(_v) && string_length(_v) <= 64), v: _v }; }
    if (_rule == "any") {
        var _t = typeof(_v);
        return { ok: (_v == undefined || _t == "bool" || mt_fh_isnum(_v) || (is_string(_v) && string_length(_v) <= 256)), v: _v };
    }
    if (_rule == "obj")  { return { ok: (_v == undefined || (is_struct(_v) && string_length(json_stringify(_v)) <= MT_FH_OBJ_MAX)), v: _v }; }
    if (_rule == "list") {
        return { ok: (is_array(_v) && array_length(_v) <= MT_FH_LIST_MAX && string_length(json_stringify(_v)) <= MT_FH_OBJ_MAX), v: _v };
    }
    if (_rule == "inv")   { return mt_fh_inv(_v, _has, _sane, _w); }
    if (_rule == "mail")  { return mt_fh_mail(_v, _has, _w); }
    if (_rule == "stats") { return mt_fh_stats(_v, _has, _w); }
    if (_rule == "dhist") { return mt_fh_dhist(_v, _has, _w); }
    if (_rule == "mount") { return mt_fh_mount(_v, _has, _w); }
    var _p = string_pos(":", _rule);
    var _kind = string_copy(_rule, _p + 1, string_length(_rule) - _p);
    var _head = string_copy(_rule, 1, _p - 1);
    if (_head == "opt") {
        if (_v == undefined) { return { ok: true, v: undefined }; }
        if (!is_string(_v)) { return { ok: false, v: undefined }; }
        if (!_has(_kind, _v)) { array_push(_w, "unknown " + _kind); return { ok: true, v: undefined }; }
        return { ok: true, v: _v };
    }
    if (_head == "names") {
        if (!is_array(_v) || array_length(_v) > MT_FH_LIST_MAX) { return { ok: false, v: undefined }; }
        var _o = [];
        for (var _i = 0; _i < array_length(_v); _i++) {
            if (!is_string(_v[_i])) { return { ok: false, v: undefined }; }
            if (_has(_kind, _v[_i])) { array_push(_o, _v[_i]); } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _o };
    }
    if (_head == "okeys") { // struct of lists, keys known
        if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return { ok: false, v: undefined }; }
        var _os = {}, _oks = struct_get_names(_v);
        for (var _k = 0; _k < array_length(_oks); _k++) {
            if (!is_array(_v[$ _oks[_k]])) { return { ok: false, v: undefined }; }
            if (_has(_kind, _oks[_k])) { _os[$ _oks[_k]] = _v[$ _oks[_k]]; } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _os };
    }
    if (_head == "keys") {
        if (!is_struct(_v)) { return { ok: false, v: undefined }; }
        var _ks = struct_get_names(_v), _s = {};
        if (array_length(_ks) > MT_FH_LIST_MAX) { return { ok: false, v: undefined }; }
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _n = _v[$ _ks[_j]];
            if (!mt_fh_isnum(_n) || _n < 0) { return { ok: false, v: undefined }; }
            if (_has(_kind, _ks[_j])) { _s[$ _ks[_j]] = _n; } else { array_push(_w, "unknown " + _kind); }
        }
        return { ok: true, v: _s };
    }
    return { ok: false, v: undefined };
}

// Bag or armor: an array of slots { required_tags, item, count } as Inventory.serialize writes it.
function mt_fh_inv(_v, _has, _sane, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_SLOTS_MAX) { return { ok: false, v: undefined }; }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _sl = _v[_i];
        if (!is_struct(_sl) || !is_array(_sl[$ "required_tags"]) || array_length(_sl.required_tags) > 16) { return { ok: false, v: undefined }; }
        var _it = _sl[$ "item"];
        var _n = _sl[$ "count"];
        if (!mt_fh_isnum(_n) || _n < 0 || _n > 999 || floor(_n) != _n) { return { ok: false, v: undefined }; }
        if (_it != undefined) {
            if (!is_struct(_it) || !is_string(_it[$ "item_id"])) { return { ok: false, v: undefined }; }
            if (!_has("item", _it.item_id) || !_sane(_it)) {
                array_push(_w, "unknown item");
                _sl = { required_tags: _sl.required_tags, item: undefined, count: 0 };
            }
        }
        array_push(_o, _sl);
    }
    return { ok: true, v: _o };
}

function mt_fh_mail(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_MAIL_MAX) { return { ok: false, v: undefined }; }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _m = _v[_i];
        if (!is_struct(_m) || !is_string(_m[$ "path"]) || typeof(_m[$ "read"]) != "bool") { return { ok: false, v: undefined }; }
        if (_has("letter", _m.path)) { array_push(_o, _m); } else { array_push(_w, "unknown letter"); }
    }
    return { ok: true, v: _o };
}

function mt_fh_dhist(_v, _has, _w) {
    if (!is_array(_v) || array_length(_v) > MT_FH_LIST_MAX) { return { ok: false, v: undefined }; }
    var _o = [];
    for (var _i = 0; _i < array_length(_v); _i++) {
        var _e = _v[_i];
        if (!is_struct(_e) || !is_string(_e[$ "date"]) || !is_string(_e[$ "npc"]) || !mt_fh_isnum(_e[$ "timestamp"])) { return { ok: false, v: undefined }; }
        if (_has("date", _e.date) && _has("npc", _e.npc)) { array_push(_o, _e); } else { array_push(_w, "unknown date"); }
    }
    return { ok: true, v: _o };
}

// The mount: a known kind and short text, else none (with a warning).
function mt_fh_mount(_v, _has, _w) {
    if (_v == undefined) { return { ok: true, v: undefined }; }
    if (!is_struct(_v) || !is_string(_v[$ "kind"]) || !is_string(_v[$ "sex"]) || !is_string(_v[$ "name"])
        || string_length(_v.name) > MT_FH_NAME_MAX) { return { ok: false, v: undefined }; }
    if (!_has("animal", _v.kind)) { array_push(_w, "unknown animal"); return { ok: true, v: undefined }; }
    return { ok: true, v: _v };
}

function mt_fh_touch(_inv) {
    for (var _i = 0; _i < _inv.size(); _i++) { _inv.slot(_i).updates += 1; }
}

function mt_fh_stats(_v, _has, _w) {
    if (!is_struct(_v) || string_length(json_stringify(_v)) > MT_FH_OBJ_MAX) { return { ok: false, v: undefined }; }
    var _o = {};
    var _ks = mt_fh_stat_keys();
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (!mt_fh_isnum(_v[$ _ks[_i]]) || _v[$ _ks[_i]] < 0) { return { ok: false, v: undefined }; }
        _o[$ _ks[_i]] = _v[$ _ks[_i]];
    }
    var _ai = _v[$ "ancient_inspiration_time"];
    if (_ai != undefined && typeof(_ai) != "ptr") {
        if (!mt_fh_isnum(_ai)) { return { ok: false, v: undefined }; }
        _o.ancient_inspiration_time = _ai;
    }
    var _soup = _v[$ "ate_perpetual_soup_today"];
    if (_soup != undefined) {
        if (typeof(_soup) != "bool") { return { ok: false, v: undefined }; }
        _o.ate_perpetual_soup_today = _soup;
    }
    var _pa = _v[$ "perks_active"];
    if (_pa != undefined) {
        if (!is_struct(_pa)) { return { ok: false, v: undefined }; }
        var _po = {}, _pk = struct_get_names(_pa);
        for (var _j = 0; _j < array_length(_pk); _j++) {
            if (typeof(_pa[$ _pk[_j]]) != "bool") { return { ok: false, v: undefined }; }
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
// _has(kind, name): is this name known to the game. _sane(item): the item's extras are plausible (mp_ql_item_sane).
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
        for (var _j = 0; _j < array_length(_ks); _j++) {
            var _rule = _rules[$ _ks[_j]];
            if (_rule == undefined) { array_push(_res.warns, "unknown key"); continue; }
            var _r = mt_fh_val(_rule, _data[$ _ks[_j]], _has, _sane, _res.warns);
            if (!_r.ok) { _why = (_why == undefined ? "bad " : _why + ",") + _ks[_j]; continue; }
            _clean[$ _ks[_j]] = _r.v;
        }
        if (_why != undefined) { _res.ok = false; _res.bad[$ _sn] = _why; continue; }
        _res.sec[$ _sn] = _clean;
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
        };
        global.mp_fh_names = _c;
    }
    if (_kind == "letter") { return LETTERS.contains_key(_name); }
    var _set = _c[$ _kind];
    return (_set != undefined && _set[$ _name] == true);
}

function mt_fh_check_now(_fig) {
    return mt_fh_check(_fig, mt_fh_has, mp_ql_item_sane_json);
}

// mp_ql_item_sane wants a LiveItem; the figure holds the serialized form, so look at that.
function mp_ql_item_sane_json(_it) {
    var _li = deserialize_live_item(_it);
    return (_li.item_id != ItemId.UnknownItem && mp_ql_item_sane(_li));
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
            ARI.has_seen_treasure_level_today = _d.has_seen_treasure_level_today ?? ARI.has_seen_treasure_level_today;
            ARI.has_seen_ritual_level_today = _d.has_seen_ritual_level_today ?? ARI.has_seen_ritual_level_today;
            ARI.has_seen_arena_level_today = _d.has_seen_arena_level_today ?? ARI.has_seen_arena_level_today;
            ARI.has_gossiped_today = _d.has_gossiped_today ?? ARI.has_gossiped_today;
            ARI.has_left_house_today = _d.has_left_house_today ?? ARI.has_left_house_today;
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

// Check the whole figure, then set it. Returns { ok, applied: [sections], failed: [sections], bad, warns }; nothing is set when the check fails.
function mt_fh_apply(_fig) {
    var _chk = mt_fh_check_now(_fig);
    var _out = { ok: _chk.ok, applied: [], failed: [], bad: _chk.bad, warns: _chk.warns };
    if (!_chk.ok) { return _out; }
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
        }
    }
    return _out;
}

// ---------------------------------------------------------------- store: one file per host save, two generations

// "game-<prefix>-<ident>.sav" -> "<prefix>-<ident>". Empty when the path carries no game ident.
function mt_fh_ident(_save_path) {
    var _p = string(_save_path);
    var _m = string_pos("game-", _p);
    if (_m == 0) { return ""; }
    var _r = string_copy(_p, _m + 5, string_length(_p) - _m - 4);
    var _dot = string_pos(".", _r);
    return (_dot == 0) ? _r : string_copy(_r, 1, _dot - 1);
}

function mt_fh_file(_save_path, _gen) {
    var _id = mt_fh_ident(_save_path);
    if (_id == "") { return ""; }
    return mmapi_mod_data_dir(MT_MOD) + "/saves/" + _id + (_gen == 1 ? ".fh.1.json" : (_gen == 2 ? ".fh.tmp" : ".fh.json"));
}

function mt_fh_fingerprint() {
    return { wcal: int64(CALENDAR.time), wclk: int64(CLOCK.time) };
}


// A file counts when it parses, has a known version and a figs array.
function mt_fh_read_file(_path) {
    if (_path == "" || !file_exists(_path)) { return undefined; }
    var _d = try_read_json_file(_path, undefined, false);
    if (!is_struct(_d) || _d[$ "ver"] != MT_FH_VER || !is_array(_d[$ "figs"])) { return undefined; }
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

// Which generation belongs to the world that was loaded: the first whose calendar time is this world's. None matches
// (the .sav was replaced from outside): the newest, stale. wclk stays in the file for diagnosis; the clock runs on, so it cannot be compared.
function mt_fh_pick(_cands, _wcal) {
    if (array_length(_cands) == 0) { return undefined; }
    for (var _i = 0; _i < array_length(_cands); _i++) {
        var _fp = _cands[_i].file[$ "fp"];
        if (is_struct(_fp) && _fp[$ "wcal"] == _wcal) { return { file: _cands[_i].file, gen: _cands[_i].gen, stale: false }; }
    }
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
    if (global[$ "mp_fh_ep"] == undefined) { global.mp_fh_ep = string(irandom(2147483646)); }
    return global.mp_fh_ep;
}

function mt_fh_store() {
    if (global[$ "mp_fh_figs"] == undefined) { global.mp_fh_figs = []; }
    return global.mp_fh_figs;
}

function mt_fh_key(_cid) { return "c:" + string(_cid); }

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

// save.game_saving: the host's figures go next to the save. Only a host, only when there is something to keep.
function mt_fh_on_saving(_ctx) {
    if (!mt_fh_enabled() || !mp_is_host() || array_length(mt_fh_store()) == 0) { return; }
    try {
        var _t = get_timer();
        mt_fh_write(_ctx.save_path, mt_fh_store());
        global.mp_fh_last_write_us = get_timer() - _t;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "figure file not written: " + string(_e));
    }
}

// save.game_loaded fires at the start of load_game, before it sets calendar and clock: the generations are only read here,
// the choice waits for the first frame after it (mp_tick, MpBoot.gml), when the world is set.
function mt_fh_on_loaded(_ctx) {
    global.mp_fh_ep = undefined;          // a new epoch for every load
    global.mp_fh_figs = [];
    global.mp_fh_cands = undefined;
    global.mp_fh_state = { state: "none", stale: false, gen: -1 };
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
    var _p = mt_fh_pick(_c, int64(CALENDAR.time));
    if (_p == undefined) { return; }
    global.mp_fh_figs = _p.file.figs;
    global.mp_fh_state = { state: "new", stale: _p.stale, gen: _p.gen };
}

// Host: the figure for the joiner in the world copy, or undefined. The key is the joiner's installation id.
function mt_fh_snapshot_part() {
    if (!mt_fh_enabled()) { return undefined; }
    mt_fh_settle();
    var _p = global[$ "mp_partner"];
    var _stt = global[$ "mp_fh_state"] ?? { state: "none", stale: false, gen: -1 };
    var _farm = mmapi_modsave_prefix(Game.last_serde_path ?? "");
    var _part = { farm: _farm, ep: mt_fh_epoch(), state: _stt.state, stale: _stt.stale };
    if (is_struct(_p)) {
        var _key = mt_fh_key(_p[$ "player_id"]);
        var _st = mt_fh_store();
        for (var _i = 0; _i < array_length(_st); _i++) {
            if (array_contains(_st[_i].keys, _key)) { _part.state = "known"; _part.fig = _st[_i].sec; break; }
        }
    }
    return _part;
}

// Joiner: in mp_world_apply, behind the curtain. Once per epoch; only a figure the host knows is set.
// Returns undefined (nothing to do) or the result of mt_fh_apply.
function mt_fh_snapshot_apply(_snap) {
    var _p = is_struct(_snap) ? _snap[$ "farmhand"] : undefined;
    if (!mt_fh_enabled() || !is_struct(_p)) { return undefined; }
    if (global[$ "mp_fh_ep_applied"] == _p[$ "ep"]) { return undefined; }
    global.mp_fh_ep_applied = _p[$ "ep"];
    if (_p[$ "state"] != "known" || !is_struct(_p[$ "fig"])) { return undefined; }
    var _r = mt_fh_apply(_p.fig);
    global.mp_fh_last = _r;
    show_debug_message("[MT] figure from the host: ok=" + string(_r.ok) + " applied=" + string(array_length(_r.applied))
        + " failed=" + string(array_length(_r.failed)) + " warns=" + string(array_length(_r.warns)));
    return _r;
}
