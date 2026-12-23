// AP-33: the players' wedding runs as the game's own big wedding scene (wedding.mist), on both screens, with the partner as the spouse.
// Route, chosen from the code: the scene runs unchanged. The game's own wedding without a villager fiance already takes Juniper as the
// spouse (evaluate_wedding_actors, Std.gml:2259-2265; Mist.gml:1013), so she is our stand-in: hidden, with the partner's figure on her
// spot (obj_mp_ghost.gml), her lines replaced by short neutral ones and her name by the partner's (filters dialogue.line and
// dialogue.speaker), and no villager status written at the end (mp_wsc_veto in the T2R.write hook, MpHooks.gml). A copy of wedding.mist
// (6662 lines, 12 spouse branches) or a wrapper around ARI.fiance() would still need a real villager actor, and a copy goes stale with
// every game update.
// - Trigger: ARI.wedding_date = the bond's day while engaged to each other in a session (mp_wsc_date_tick); the game's wake-up starts
//   the scene on both (AriUtils.gml:85-88), both wake together (W10), lockstep keeps the lines together (MpIntro.gml), a player not in it
//   waits behind the own-scene window (mp_own_wait_tick). Solo or without the partner the date goes (or the wake-up runs as usual):
//   the short ceremony of AP-13 (MpMarriageShow.gml) is the fallback, logged.
// - The bond (global.mp_bond) stays the truth: the scene's end marries it (mp_wsc_end), never a villager.
// Limits (kept on purpose): the stand-in's own animations other than the kiss show as stand or walk; gendered words about the spouse
// follow the game's default branch; the wedding photo's title names the stand-in (Dates.gml:398-401); each game decides at its own
// wake-up, so a player whose game does not know the bond yet wakes normally and waits behind the window while the other plays it.

#macro MP_WSC_STAND "juniper"           // the game's own spouse when nobody is the fiance (Std.gml:2262)
#macro MP_WSC_LINES 3                   // wsc_line_0..2 in eng.toml
#macro MP_WSC_KEY   "misc_local/mp_wsc/"
#macro MP_WSC_RING  8
#macro MP_WSC_POLL  60
#macro MP_WSC_WANT_FRAMES 1800  // a start let through that has not begun after 30 s is lost (queued, refused later)

// want: day the scene was let start for us; on: our wedding scene is running; si: the stand-in this frame; k/txt: swapped texts;
// pend: the bond record of a scene that ended with the partner away (false: none): married once that partner is back.
global.mp_wsc = global[$ "mp_wsc"] ?? { want: -1, want_f: 0, tarm: false, tk: undefined, sk: undefined, on: false, si: undefined, k: 0, txt: {}, poll: 0, pend: false, keep: undefined };

// ---------------------------------------------------------------- pure (tests/gml/weddingscene.test.js)

// What a "wedding" request is. _s: { fiance (a villager is the fiance), role, conn, b, wd (the bond), day (today) }.
// "npc": the game's own villager wedding, untouched. "go": ours. Anything else: no scene, the short ceremony stays.
function mp_wsc_kind(_s) {
    if _s.fiance { return "npc"; }
    if _s.role == "off" { return "off"; }
    if !_s.conn { return "away"; }
    if _s.b != "engaged" { return "bond"; }
    if _s.wd != _s.day { return "day"; }
    return "go";
}

// The day for ARI.wedding_date (day number), or undefined.
function mp_wsc_date_for(_b, _villager) {
    if _villager || _b.b != "engaged" || _b.wd < 0 { return undefined; }
    return _b.wd;
}

// A write that would make a villager the spouse while our wedding runs.
function mp_wsc_veto(_name, _value, _on) {
    return _on && _value == "spouse" && is_string(_name) && string_ends_with(_name, "_status");
}

// The texts to replace with the partner's name: the game's [fiance]/[spouse] (MISSING without a villager, TextboxMenu.gml:205-221)
// while bonded to each other (our ARI.wedding_date makes villagers talk of the wedding, T2r.gml:110-125), and in our scene also the stand-in's name. A villager fiance or spouse keeps every text.
function mp_wsc_tokens(_on, _bonded, _villager, _stand) {
    if _villager || (!_on && !_bonded) { return []; }
    return _on ? ["[fiance]", "[spouse]", _stand] : ["[fiance]", "[spouse]"];
}

function mp_wsc_text(_orig, _from, _to) {
    var _t = _orig;
    for (var _i = 0; _i < array_length(_from); _i++) { _t = string_replace_all(_t, _from[_i], _to); }
    return _t;
}

// The neutral line for one of the stand-in's lines: the same line on both screens.
function mp_wsc_line_key(_line_id) {
    return "wsc_line_" + string(string_length(string(_line_id)) % MP_WSC_LINES);
}

// Where the partner's figure stands in our wedding: on the stand-in, her facing, her kiss. undefined: not our wedding, or the spouse is
// not on stage in this room (the figure hides).
function mp_wsc_follow(_on, _si) {
    if !_on || !is_struct(_si) { return undefined; }
    return { x: _si.x, y: _si.y, c: _si.c, pose: mp_wsc_pose(_si[$ "an"]) };
}

// The stand-in's scene animation as a player pose (wedding.mist: kiss, sit, action at the candle; celebrate as Ari's).
// undefined: stand or walk by her moves. A player figure has no wave, hug or dance.
function mp_wsc_pose(_an) {
    switch (_an) {
        case "kiss":      return AnimationName.Kiss;
        case "sit":       return AnimationName.Sit;
        case "action":    return AnimationName.Action;
        case "celebrate": return AnimationName.Celebrate;
    }
    return undefined;
}

// The game picks "_male"/"_female" lines by the villager fiance (wedding_0.c.toml), the "_male" one without one.
// _sel: the partner's English pronoun choice (out.json "pr"); a she/he first choice takes its branch, others keep the game's.
function mp_wsc_gender_key(_key, _sel) {
    if !is_string(_key) || !is_string(_sel) { return _key; }
    var _base = undefined;
    if string_ends_with(_key, "_female") { _base = string_copy(_key, 1, string_length(_key) - 7); }
    else if string_ends_with(_key, "_male") { _base = string_copy(_key, 1, string_length(_key) - 5); }
    if _base == undefined { return _key; }
    if string_pos("she", _sel) == 1 { return _base + "_female"; }
    if string_pos("he", _sel) == 1 { return _base + "_male"; }
    return _key;
}

// local.get, one lookup at a time: the photo popup asks for the wedding title, then for the fiance's name (Dates.gml
// spawn_date_photo). _armed: the last lookup was that title. _ours: no villager wedding with the stand-in.
function mp_wsc_title_step(_armed, _key, _title_key, _stand_key, _ours) {
    return { armed: _key == _title_key, swap: _armed && _ours && _key == _stand_key };
}

function mp_wsc_speaker_mine(_on, _identity) {
    return _on && _identity == MP_WSC_STAND;
}

// The pending wedding belongs to the bond now at hand (the same record, not just any partner).
function mp_wsc_pend_ok(_pend, _bond) {
    return _pend != false && _pend == _bond;
}

// _w: global.mp_wsc. The scene was let start today, runs or waits to marry: no short ceremony.
function mp_wsc_busy_of(_w, _day) {
    return _w.on || _w.pend != false || _w.want == _day;
}

function mp_wsc_want_lost(_want, _want_f, _fc) {
    return _want != -1 && _fc - _want_f > MP_WSC_WANT_FRAMES;
}

// What the date tick does: "sync" in a session; in solo "clear", but "keep" while a saved session role waits for the world to load
// (mt_modsave_load pending_role): that load is a session, its wedding morning must start the scene.
function mp_wsc_date_mode(_solo, _pending) {
    if !_solo { return "sync"; }
    return (_pending != undefined) ? "keep" : "clear";
}

// ---------------------------------------------------------------- glue (needs the game)

function mp_wsc_on() { return global.mp_wsc.on; }

function mp_wsc_partner_name() {
    var _b = mp_bond_shown();
    return mp_st_name((_b.pn != "") ? _b.pn : mt_partner_name());
}

function mp_wsc_stand_name() {
    return local_get(NPC_PROTOTYPES[string_to_npc_id(MP_WSC_STAND)].name);
}

// Every frame, also with the role off (MpBoot.gml, before the role check): ARI.wedding_date holds our day while engaged to each
// other in a session (checked once a second), and nothing in solo play, checked every frame while a date is set: a save loaded alone
// wakes up a few frames after it is read (Taxi.gml:151) and must not wed the stand-in. A villager fiance or spouse owns the date: it is
// never touched then, and in solo play not asked again until it changes (keep).
function mp_wsc_date_tick() {
    var _w = global.mp_wsc;
    if _w.on || !instance_exists(obj_ari) { return; }
    var _mode = mp_wsc_date_mode(mt_role() == "off", __mt_runtime()[$ "pending_role"]);
    if _mode == "keep" { return; }
    var _solo = _mode == "clear";
    if _solo ? (ARI.wedding_date == undefined || ARI.wedding_date == _w[$ "keep"]) : (++_w.poll % MP_WSC_POLL != 0) { return; }
    if _w.pend != false && mp_bond_ready() && mp_wsc_pend_ok(_w.pend, global.mp_bond) { _w.pend = false; mp_wsc_marry(); }
    if ARI.fiance() != undefined || ARI.spouse() != undefined { _w.keep = ARI.wedding_date; return; }
    if !_solo && !mp_bond_ready() { return; } // connecting: leave it, the wake-up asks again (mp_wsc_request)
    var _day = _solo ? undefined : mp_wsc_date_for(global.mp_bond, false);
    var _t = (_day == undefined) ? undefined : days(_day);
    if ARI.wedding_date == _t { return; }
    ARI.wedding_date = _t;
    show_debug_message("[MT] wedding scene: game wedding day " + ((_day == undefined) ? "cleared" : ("set to day " + string(_day))));
}

function mp_wsc_kind_now() {
    var _rdy = mp_bond_ready();
    var _b = _rdy ? global.mp_bond : mp_bond_new();
    return mp_wsc_kind({ fiance: ARI.fiance() != undefined, role: mt_role(), conn: _rdy && mp_partner_connected(), b: _b.b, wd: _b.wd, day: mp_mar_day_of(CALENDAR.time) });
}

// The wake-up asks for "wedding" (mp_scene_request, MpIntro.gml). false: not ours to run; the morning goes on as a normal one.
function mp_wsc_request() {
    if ARI.fiance() != undefined { return true; } // a villager wedding: the game's own
    var _w = global.mp_wsc;
    var _day = mp_mar_day_of(CALENDAR.time);
    var _k = "err";
    try {
        _k = mp_wsc_kind_now();
    } catch (_e) { mp_prog_err("wedding_scene", _e); }
    if _k == "go" {
        _w.want = _day;
        _w.want_f = mp_mar_fc();
        show_debug_message("[MT] wedding scene: ours, the partner is the spouse");
        return true;
    }
    show_debug_message("[MT] wedding scene not started (" + _k + "): the short ceremony stays");
    if CALENDAR.time == ARI.wedding_date { // the request came from the wake-up (AriUtils.gml:85-88): wake up as on any day
        var _d = ARI.wedding_date;
        ARI.wedding_date = undefined;
        try { wake_up_sequence(); } catch (_e2) { mp_prog_err("wedding_wake", _e2); }
        ARI.wedding_date = _d;
    }
    return false;
}

// The stand-in in this room, hidden: { x, y, c, an } or undefined.
function mp_wsc_stand_in() {
    var _o = npc_id_to_gm_obj_id(string_to_npc_id(MP_WSC_STAND));
    if !instance_exists(_o) { return undefined; }
    var _r = undefined;
    with _o {
        self.visible = false;
        if self[$ "shadow_caster"] != undefined { self.shadow_caster.alpha = 0; }
        _r = { x: self.x, y: self.y, c: self.me.cardinality, an: self.me.animation };
    }
    return _r;
}

function mp_wsc_show_stand_in() {
    var _o = npc_id_to_gm_obj_id(string_to_npc_id(MP_WSC_STAND));
    if !instance_exists(_o) { return; }
    with _o { self.visible = true; if self[$ "shadow_caster"] != undefined { self.shadow_caster.alpha = 1; } }
}

// Every frame, also with the role off (MpBoot.gml, before the role check): a scene that outlives the session keeps its veto to the end.
function mp_wsc_frame() {
    var _w = global.mp_wsc;
    var _run = mp_scene_id() == "wedding";
    if !_w.on {
        if mp_wsc_want_lost(_w.want, _w.want_f, mp_mar_fc()) { _w.want = -1; show_debug_message("[MT] wedding scene start lost: the short ceremony stays"); }
        if !_run { return; }
        if _w.want != mp_mar_day_of(CALENDAR.time) { // not let start here: a save loaded on the wedding morning starts it before the scene gate is on (Taxi.gml:151)
            if mp_wsc_kind_now() != "go" { return; }
            mp_scene_mark_both(true, mp_is_host());
        }
        _w.on = true;
        _w.want = -1;
        show_debug_message("[MT] wedding scene runs");
    }
    if !_run { mp_wsc_end(); return; }
    _w.si = mp_wsc_stand_in();
}

// The scene is over (played or skipped): the bond is married now, on both sides with the same counter (as mp_mar_check_wed);
// a partner who missed it takes it from ours (mp_mar_reconcile).
function mp_wsc_end() {
    var _w = global.mp_wsc;
    _w.on = false;
    _w.si = undefined;
    try { mp_wsc_show_stand_in(); } catch (_e) { mp_prog_err("wedding_end", _e); }
    if mp_bond_ready() { mp_wsc_marry(); } else if global.mp_bond.b == "engaged" { _w.pend = global.mp_bond; } // the last active record: hers
    show_debug_message("[MT] wedding scene over, bond " + string(global.mp_bond.b) + (_w.pend != false ? " (married once the partner is back)" : ""));
}

function mp_wsc_marry() {
    if global.mp_bond.b == "engaged" { mp_bond_apply("married", global.mp_bond.wd, global.mp_bond.v + 1); }
}

// The scene was let start, runs or waits to be married: no short ceremony today (MpMarriage.gml mp_mar_ceremony_tick).
function mp_wsc_busy(_day) {
    return mp_wsc_busy_of(global.mp_wsc, _day);
}

// shortcut: a ring of MP_WSC_RING keys, enough for one line and its answers on screen; more at once would reuse a key early.
function mp_wsc_put(_text) {
    var _w = global.mp_wsc;
    var _k = MP_WSC_KEY + string(_w.k);
    _w.k = (_w.k + 1) % MP_WSC_RING;
    _w.txt[$ _k] = _text;
    return _k;
}

function mp_wsc_swap(_key, _from, _to) {
    var _orig = mmapi_local_get(_key);
    if !is_string(_orig) { return _key; }
    var _t = mp_wsc_text(_orig, _from, _to);
    return (_t == _orig) ? _key : mp_wsc_put(mp_st_own(_t, ARI.name)); // the partner's name must not meet the game's [Ari] filter (MpSceneTogether.gml)
}

function mp_wsc_is_key(_key) { return is_string(_key) && string_pos(MP_WSC_KEY, _key) == 1; }

// mt_local_missing (MpMenu.gml): the text behind a swapped key.
function mp_wsc_local(_key) { return global.mp_wsc.txt[$ _key]; }

// dialogue.line filter (ConversationDriver.gml deliver_line; the line's Speaker action ran before it, T2r.gml:1096-1106).
function mp_wsc_line_filter(_value, _ctx) {
    try {
        if !is_string(_value) || !is_struct(_ctx) || !is_struct(_ctx[$ "line"]) || !instance_exists(obj_ari) { return undefined; }
        var _on = mp_wsc_on();
        var _bs = mp_bond_shown().b;
        var _from = mp_wsc_tokens(_on, _bs == "engaged" || _bs == "married", mp_mar_npc_taken(), _on ? mp_wsc_stand_name() : "");
        if array_length(_from) == 0 { return undefined; }
        var _pn = mp_wsc_partner_name();
        var _p = global[$ "mp_partner"];
        _value = mp_wsc_gender_key(_value, is_struct(_p) ? _p[$ "pr"] : undefined);
        var _nb = _ctx.line[$ "next_line_behavior"];
        var _ps = is_struct(_nb) ? _nb[$ "prompts"] : undefined;
        for (var _i = 0; is_array(_ps) && _i < array_length(_ps); _i++) { _ps[_i] = mp_wsc_swap(_ps[_i], _from, _pn); } // Ari's answers
        var _tb = ANCHOR.get_menu(Menu.Textbox);
        var _sp = (_tb != undefined) ? _tb[$ "requested_speaker"] : undefined;
        if mp_wsc_speaker_mine(_on, is_struct(_sp) ? _sp[$ "identity"] : undefined) {
            return mp_wsc_put(mt_str(mp_wsc_line_key(_ctx.line[$ "line_id"])));
        }
        return mp_wsc_swap(_value, _from, _pn);
    } catch (_e) { mp_prog_err("wedding_text", _e); }
    return undefined;
}

// Scene marks (MpIntro.gml mp_scene_mark_both): our wedding runs as one scene on both, steps mirrored by the lockstep; the host
// answers, the joiner's choices wait for his (mp_st_choice_locked), else different answers send the two scenes apart.
function mp_wsc_mark(_ours, _gate, _host) {
    return _ours ? { both: true, own: _host } : { both: _gate == "go", own: true };
}

// mp_scene_solo for our wedding: "wedding" is the wedding date's scene (mp_rom_scene), solo with own hearts, which turned the
// lockstep off and let the two copies run apart (lab 13.12.2026). A villager wedding stays solo.
function mp_wsc_solo(_solo, _sc, _ours) {
    return _solo && !(_ours && _sc == "wedding");
}

// local.get filter, on every lookup (keep it cheap): the wedding photo's title names the partner, not the stand-in.
function mp_wsc_title_filter(_text, _key) {
    var _w = global.mp_wsc;
    if !_w.tarm && _key != _w.tk {
        if _w.tk != undefined { return undefined; }
        try { _w.tk = DATES[Date.Wedding].photo_title; _w.sk = NPC_PROTOTYPES[string_to_npc_id(MP_WSC_STAND)].name; } catch (_e) { return undefined; }
        if _key != _w.tk { return undefined; }
    }
    try {
        var _ours = _w.tarm && _key == _w.sk && instance_exists(obj_ari)
            && (_w.on || mp_bond_shown().b == "married") && ARI.spouse() != string_to_npc_id(MP_WSC_STAND);
        var _st = mp_wsc_title_step(_w.tarm, _key, _w.tk, _w.sk, _ours);
        _w.tarm = _st.armed;
        if _st.swap { global.mp_wpt.ph = mp_mar_fc(); return mp_wsc_partner_name(); } // the photo's face follows (MpWeddingPortrait.gml)
    } catch (_e) { _w.tarm = false; mp_prog_err("wedding_title", _e); }
    return undefined;
}

// dialogue.speaker filter: the stand-in speaks under the partner's name, with the partner's face (MpWeddingPortrait.gml), no heart.
function mp_wsc_speaker(_sp, _ctx) {
    try {
        if !is_struct(_sp) || !mp_wsc_speaker_mine(mp_wsc_on(), _sp[$ "identity"]) { return undefined; }
        _sp.name_key = function() { return local_wrap(mp_wsc_partner_name()); };
        _sp.mp_wsc = true; // her figure goes into the portrait frame (MpWeddingPortrait.gml mp_wpt_textbox)
        _sp.portrait_assets = function() { return { sprite: mp_wpt_portrait_sprite(), override_sound: undefined, baby: undefined, effect: undefined }; };
        _sp.nameplate_sprites = function() { return { backplate: spr_ui_dialogue_namebar_circleinsert, icon: spr_nothing }; };
        _sp.blip_sound = "SoundEffects/NPCs/Vocal/TextBlipGeneric";
        return _sp;
    } catch (_e) { mp_prog_err("wedding_speaker", _e); }
    return undefined;
}
