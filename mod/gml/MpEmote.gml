// Co-op emotes (user 21.12.2026, before 1.0; docs/SYNC_MATRIX-1.0.md PF-20). The key B opens the game's own choice popup with a few of its
// barks (fiddle barks.toml); a pick shows the bark bubble over her own figure (obj_ari bark_emitter, BarkEmitter.gml). The partner sees it
// without an event of its own: the bark already rides her look "pl" (MpPuppet.gml mt_pf_look) and obj_mp_ghost shows it once (mt_pf_bark_due).
// Only with a role and a connected partner; never in a cutscene, a textbox, a menu or while she is busy (tool, swim, ride...). B again or Esc closes.
#macro MT_EMOTE_KEY    ord("B")   // free in the game's default bindings (Settings.gml default_bindings_for_input_id) and in the mod (chat is T)
#macro MT_EMOTE_GAP_MS 1000       // one emote per second

global.mt_emote = { last: undefined, pop: undefined }; // time of the last emote; the picker popup that is open

// ---------------------------------------------------------------- pure (tests/gml/emote.test.js)

// The game's own barks offered, in this order (names from barks.toml, each with a spr_ui_bark_icon_<name>).
function mt_emote_names() {
    return ["heart", "exclamation_mark", "question_mark", "cute_face", "ellipses", "sweat_drop", "music", "blush"];
}

// Why no emote now, "" when one may go: "solo", "alone", "busy", and at the pick (_pick) also "rate" or "same" (that bubble still shows:
// her look would not change, so the partner would not see it again). _c: { role, partner, busy, free, menu, now, last, same }.
// At the pick our own popup is still closing, so an open menu counts only for opening.
function mt_emote_why_not(_c, _pick) {
    if (_c.role == "off") { return "solo"; }
    if (!_c.partner) { return "alone"; }
    if (_c.busy || !_c.free || (_c.menu && !_pick)) { return "busy"; }
    if (!_pick) { return ""; }
    if (_c.last != undefined && _c.now - _c.last < MT_EMOTE_GAP_MS) { return "rate"; }
    if (_c.same) { return "same"; }
    return "";
}

// ---------------------------------------------------------------- game glue

// A pick runs while the closing popup still holds the pause flag (AnchorMenu.gml:112): paused is fine then. The mine is shared, emotes work there.
function mt_emote_ctx(_menu, _pick = false) {
    return { role: mt_role(), partner: mp_partner_connected(), busy: mp_world_game_is_busy(_pick, true),
        free: (obj_ari.fsm.current_state_id() == PlayerState.Default), menu: _menu, now: current_time(), last: global.mt_emote.last, same: false };
}

// A pick from the popup: checked again (the popup fades for 20 frames first, anchor_utils.gml MultipleChoicePopup option).
function mt_emote_pick(_name) {
    var _id = is_string(_name) ? try_string_to_bark_id(_name) : undefined;
    if (_id == undefined || !instance_exists(obj_ari)) { return; }
    var _be = obj_ari.bark_emitter;
    var _c = mt_emote_ctx(false, true);
    _c.same = (_be.active_bark != undefined && _be.active_bark.id == _id);
    var _why = mt_emote_why_not(_c, true);
    if (_why == "rate") { mt_chat_toast(mt_str("emote_slow")); }
    if (_why != "") { return; }
    global.mt_emote.last = _c.now;
    _be.emit(_id, BarkType.Speech); // no sound outside a cutscene (BarkEmitter.gml emit), same as the partner's copy
}

function mt_emote_open() {
    var _mc = new MultipleChoicePopup(ANCHOR.wrap_for_local(mt_str("emote_title")));
    var _n = mt_emote_names();
    for (var _i = 0; _i < array_length(_n); _i++) {
        var _id = try_string_to_bark_id(_n[_i]);
        if (_id == undefined) { continue; }
        _mc.option(ANCHOR.wrap_for_local(mt_str("emote_" + _n[_i])), mt_emote_pick, [_n[_i]]);
        // the bubble's own icon left of the label, as the popup title takes an icon (anchor_utils.gml MultipleChoicePopup)
        ANCHOR.sprite(_mc.buttons.get(_mc.buttons.count() - 1)).set_align(Align.LeftIn, Align.Middle).set_x(4).set_sprite(BARK_PROTOTYPES[_id].icon);
    }
    _mc.option("misc_local/close", function() {});
    global.mt_emote.pop = _mc.popup;
}

// Every frame with a role (MpBoot.gml, next to the chat key): B opens the picker, B again closes it (Esc closes it as every game popup).
function mt_emote_tick() {
    if (!keyboard_check_pressed(MT_EMOTE_KEY) || !instance_exists(obj_ari)) { return; }
    var _open = ANCHOR.get_menu(Menu.Popup);
    if (_open != undefined && _open == global.mt_emote.pop) { _open.close(); global.mt_emote.pop = undefined; return; }
    var _bug = global[$ "__bugger"]; // a B typed in the game's debug console is not for us (as mt_chat_tick)
    var _menu = _open != undefined || ANCHOR.get_menu(Menu.Textbox) != undefined || (_bug != undefined && _bug.cli.canvas.get_enabled());
    var _why = mt_emote_why_not(mt_emote_ctx(_menu), false);
    if (_why == "alone") { mt_chat_toast(mt_tr("emote_alone", [mp_presence_name() ?? mt_partner_name_start()])); }
    if (_why != "") { return; }
    mt_emote_open();
}
