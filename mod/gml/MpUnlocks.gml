// Shared unlocks (5.5.12, user 12.12.2026): learned recipes, the player's cosmetics, animal cosmetics and variants, pet cosmetics and
// skins, songs. They live in each player's own ARI (each save), the world copy does not carry them. While the host's switch is on
// (MpMenu.gml mt_rule_share_unlocks, "shu" in out.json) what one learns the other gets; sets are only joined, never cut.
// Not shared: hearts, skills, perks, spells, dates (per player since 5.5.8) and the engagement ring recipe (it locks again after a
// proposal, AriUtils.gml:642). The game's own "has it anywhere" checks then keep a known recipe or cosmetic from dropping twice.
// Keys: "r<item id>", "c<cosmetic>", "a<animal kind>:<cosmetic>", "v<animal kind>:<variant>", "p<pet set>", "k<pet skin>", "m<song>".
// Flow: the host's world copy carries his keys (mp_progress_snapshot_build), the joiner joins them and keeps them as her baseline, so
// her own extras go out with her next poll (p_ul). After that each side sends what is new against its baseline (mp_unl_poll).

#macro MP_UNL_MAX_KEYS 4096
#macro MP_UNL_MAX_LEN  128
#macro MP_UNL_MAX_SKINS 256

// Keys in _cur that _base lacks; without a baseline (switch was off) all of them.
function mp_unl_new(_cur, _base) {
    var _out = [];
    var _ks = struct_get_names(_cur);
    for (var _i = 0; _i < array_length(_ks); _i++) {
        if (_base == undefined || _base[$ _ks[_i]] == undefined) { array_push(_out, _ks[_i]); }
    }
    return _out;
}

// { t, kd, n } of a key, undefined when it is malformed. kd is the animal kind for "a" and "v", else -1.
function mp_unl_split(_key) {
    if (!is_string(_key) || string_length(_key) < 2 || string_length(_key) > MP_UNL_MAX_LEN) { return undefined; }
    var _t = string_char_at(_key, 1);
    var _n = string_delete(_key, 1, 1);
    if (_t == "r") { return (string_digits(_n) == _n) ? { t: _t, kd: -1, n: _n } : undefined; }
    if (_t == "a" || _t == "v") {
        var _p = string_pos(":", _n);
        if (_p < 2 || _p == string_length(_n)) { return undefined; }
        var _kd = string_copy(_n, 1, _p - 1);
        if (string_digits(_kd) != _kd) { return undefined; }
        return { t: _t, kd: real(_kd), n: string_delete(_n, 1, _p) };
    }
    if (_t == "c" || _t == "p" || _t == "k" || _t == "m") { return { t: _t, kd: -1, n: _n }; }
    return undefined;
}

// The host's switch counts for both; the joiner follows his "shu", a host without the field counts as on (like "cha").
function mp_unl_rule(_role, _partner, _mine) {
    if (_role == "join") { return !(is_struct(_partner) && _partner[$ "shu"] == false); }
    return _mine;
}

// What the host's switch says in out.json ("shu"); only the host sends it.
function mp_unl_rule_out() { return mp_is_host() ? mt_rule_share_unlocks() : undefined; }

// Adds the partner's keys through _add (the game check, true = known now) and marks them in _base. Returns how many were taken.
function mp_unl_take(_keys, _base, _add) {
    if (!is_array(_keys)) { return 0; }
    var _got = 0;
    var _n = min(array_length(_keys), MP_UNL_MAX_KEYS);
    for (var _i = 0; _i < _n; _i++) {
        var _s = mp_unl_split(_keys[_i]);
        if (_s == undefined || !_add(_s)) { continue; }
        if (_base != undefined) { _base[$ _keys[_i]] = true; }
        _got++;
    }
    return _got;
}

// ---------------------------------------------------------------- game side

function mp_unl_keys() {
    var _o = {};
    for (var _i = 0; _i < ItemId.LEN; _i++) {
        if (ARI.recipe_unlocks[_i] && _i != ItemId.EngagementRing) { _o[$ "r" + string(_i)] = true; }
    }
    var _c = ARI.cosmetic_unlocks.keys();
    for (var _j = 0; _j < array_length(_c); _j++) { _o[$ "c" + _c[_j]] = true; }
    for (var _k = 0; _k < AnimalKind.LEN; _k++) {
        var _a = ARI.animal_cosmetic_unlocks[_k].keys();
        for (var _j = 0; _j < array_length(_a); _j++) { _o[$ "a" + string(_k) + ":" + _a[_j]] = true; }
        var _v = ARI.animal_variant_unlocks[_k].keys();
        for (var _j = 0; _j < array_length(_v); _j++) { _o[$ "v" + string(_k) + ":" + _v[_j]] = true; }
    }
    for (var _j = 0; _j < array_length(ARI.pet_cosmetic_sets_unlocked); _j++) { _o[$ "p" + ARI.pet_cosmetic_sets_unlocked[_j]] = true; }
    for (var _j = 0; _j < array_length(ARI.pet_skin_unlocks); _j++) { _o[$ "k" + ARI.pet_skin_unlocks[_j]] = true; }
    for (var _j = 0; _j < array_length(ARI.song_unlocks); _j++) { _o[$ "m" + ARI.song_unlocks[_j]] = true; }
    return _o;
}

// One partner key into ARI, checked against the game's data. true = we know it now.
function mp_unl_add(_s) {
    var _n = _s.n;
    if (_s.t == "r") {
        var _id = real(_n);
        if (_id >= ItemId.LEN || _id == ItemId.EngagementRing) { return false; }
        ARI.recipe_unlocks[_id] = true;
        return true;
    }
    if (_s.t == "c") {
        if (!PLAYER_ANIMATION_DATABASE.player_assets.contains_key(_n)) { return false; }
        ARI.cosmetic_unlocks.insert(_n);
        return true;
    }
    if (_s.t == "a" || _s.t == "v") {
        if (_s.kd >= AnimalKind.LEN) { return false; }
        var _proto = ANIMAL_PROTOTYPES[_s.kd];
        if (_s.t == "a") {
            if (!_proto.cosmetics.contains_key(_n)) { return false; }
            ARI.animal_cosmetic_unlocks[_s.kd].insert(_n);
        } else {
            if (!_proto.variants.contains_key(_n)) { return false; }
            ARI.animal_variant_unlocks[_s.kd].insert(_n);
        }
        return true;
    }
    if (_s.t == "p") {
        if (!PET_PROTOTYPE.cosmetic_sets.contains_key(_n)) { return false; }
        if (!array_contains(ARI.pet_cosmetic_sets_unlocked, _n)) { array_push(ARI.pet_cosmetic_sets_unlocked, _n); }
        return true;
    }
    if (_s.t == "m") {
        if (!struct_exists(SONGS, _n)) { return false; }
        if (!array_contains(ARI.song_unlocks, _n)) { array_push(ARI.song_unlocks, _n); }
        return true;
    }
    // "k": pet skin keys are free-form in the pet data (Pet.gml:560); an unknown one unlocks nothing, the cap keeps a bad partner from
    // bloating the save
    if (array_length(ARI.pet_skin_unlocks) >= MP_UNL_MAX_SKINS) { return false; }
    if (!array_contains(ARI.pet_skin_unlocks, _n)) { array_push(ARI.pet_skin_unlocks, _n); }
    return true;
}

// Progress poll (MpProgress.gml). Without a partner the baseline stays: what she learns meanwhile goes out after the reconnect
// (a world copy sets her baseline anew).
function mp_unl_poll() {
    var _st = mp_progress_state();
    if (!mt_rule_share_unlocks()) { _st.unl = undefined; return; }
    if (global.mp_partner == undefined && _st.unl != undefined) { return; }
    var _cur = mp_unl_keys();
    if (global.mp_partner != undefined) {
        var _add = mp_unl_new(_cur, _st.unl);
        if (array_length(_add) > 0) { mp_emit_event({ k: "p_ul", add: _add }); }
    }
    _st.unl = _cur;
}

function mp_unl_on(_ev) {
    var _got = mp_unl_take(_ev[$ "add"], mp_progress_state().unl, mp_unl_add);
    if (_got > 0) { mp_probe("unl_got", _got); }
}

// The host's keys for the world copy, undefined while his switch is off.
function mp_unl_snapshot() {
    return mt_rule_share_unlocks() ? struct_get_names(mp_unl_keys()) : undefined;
}

// Joiner: join the host's keys; they are her baseline (her extras go out with the next poll). undefined: switch off.
function mp_unl_snapshot_apply(_keys) {
    if (!is_array(_keys)) { return undefined; }
    var _base = {};
    mp_unl_take(_keys, _base, mp_unl_add);
    return _base;
}
