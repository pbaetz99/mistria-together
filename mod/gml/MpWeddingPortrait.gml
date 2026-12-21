// AP-33 Nachtrag: in the players' wedding the partner shows her own face, never the stand-in's (Juniper).
// Text boxes (MpWeddingScene.gml mp_wsc_speaker) and the wedding photo (Dates.gml spawn_date_photo, opened the morning after):
//   own picture from fiddle/mt_portraits.toml if there is one for her name, else her live figure (the look she sends in out.json,
//   drawn by the game's own ANCHOR.create_ari_node like the customization page), scaled into the frame.
// Own pictures: PNG + .meta.toml in mod/animations/UI/MistriaTogether/Portraits/ (docs/PORTRAETS.md), named in mt_portraits.toml.

// shortcut: the text box figure is not drawn yet: in the lab (13.12.) the box showed no figure on the portrait node, clipped or
// not, nor on its canvas, while the photo popup draws one; the spot stays empty (no stand-in face). Find the box's draw path first.
#macro MP_WPT_TB_SCALE  3
#macro MP_WPT_PH_SCALE  3    // photo (226 x 166): the whole figure
#macro MP_WPT_PH_X      28   // from the photo's centre (its origin, lab 13.12.): she left of it, this player right
#macro MP_WPT_PH_Y      70   // feet just above the bottom edge (166 high)
#macro MP_WPT_PH_FRAMES 120  // the photo popup comes right after its title: an arming older than this is dropped

// tab: mt_portraits.toml (read once); spr: looked-up own pictures by kind and name (-1: none); tb/tbn: the text box and our
// figure in it; bad: the speaker whose figure failed; ph: frame of the title filter's swap (false: no photo due); phm: the popup changed.
global.mp_wpt = global[$ "mp_wpt"] ?? { tab: undefined, spr: {}, tb: undefined, tbn: undefined, bad: undefined, ph: false, phm: undefined };

// The asset name of an own picture: _kind "portrait" or "photo" (a photo without its own picture takes the portrait).
function mp_wpt_pick(_tab, _name, _kind) {
    var _o = is_struct(_tab) ? _tab[$ "own"] : undefined;
    var _p = (is_struct(_o) && is_string(_name)) ? _o[$ _name] : undefined;
    if !is_struct(_p) { return undefined; }
    var _s = _p[$ _kind];
    if _kind == "photo" && !(is_string(_s) && _s != "") { _s = _p[$ "portrait"]; }
    return (is_string(_s) && _s != "") ? _s : undefined;
}

// The photo is due from the title filter's swap (_ph its frame) for a few seconds only.
function mp_wpt_ph_live(_ph, _fc) {
    return _ph != false && _fc - _ph <= MP_WPT_PH_FRAMES;
}

// The photo popup (Dates.gml:398-429): below the header the picture (a sprite node), on it first the stand-in's face.
function mp_wpt_photo_parts(_header) {
    if !is_struct(_header) || !is_array(_header[$ "children"]) { return undefined; }
    var _cs = _header.children;
    for (var _i = 0; _i < array_length(_cs); _i++) {
        var _c = _cs[_i];
        if !is_struct(_c) || _c[$ "sprite"] == undefined || !is_array(_c[$ "children"]) { continue; }
        for (var _j = 0; _j < array_length(_c.children); _j++) {
            var _d = _c.children[_j];
            if is_struct(_d) && _d[$ "sprite"] != undefined { return { photo: _c, face: _d }; }
        }
    }
    return undefined;
}

// ---------------------------------------------------------------- glue (needs the game)

function mp_wpt_tab() {
    var _s = global.mp_wpt;
    if _s.tab == undefined {
        try { _s.tab = fiddle_get("mt_portraits"); } catch (_e) { _s.tab = {}; show_debug_message("[MT] portraits table: " + string(_e)); }
        if !is_struct(_s.tab) { _s.tab = {}; }
    }
    return _s.tab;
}

// The partner's own picture as a sprite, or undefined (none named, or the name is no asset of this install).
// Looked up once per kind and name (asked every frame while she speaks).
function mp_wpt_sprite(_kind) {
    var _pn = mp_wsc_partner_name();
    var _k = _kind + "|" + _pn;
    var _s = global.mp_wpt;
    var _c = _s.spr[$ _k];
    if _c != undefined { return (_c == -1) ? undefined : _c; }
    var _n = mp_wpt_pick(mp_wpt_tab(), _pn, _kind);
    var _a = undefined;
    if _n != undefined {
        try { _a = string_to_asset(_n); } catch (_e) { _a = undefined; }
        if _a == undefined { show_debug_message("[MT] portrait " + _n + " is not in this install: her figure instead"); }
    }
    _s.spr[$ _k] = _a ?? -1;
    return _a;
}

// Her look as the game's animation data (the same the figure in the world wears, MpManager.gml mp_update_ghost).
function mp_wpt_look() {
    var _p = global[$ "mp_partner"];
    var _app = is_struct(_p) ? _p[$ "appearance"] : undefined;
    if !is_struct(_app) || !is_array(_app[$ "assets"]) { return undefined; }
    return player_animation_assets_deserialize(_app);
}

// Speaker filter (mp_wsc_speaker): the text box portrait. Her own picture, else nothing here and her figure from mp_wpt_frame.
function mp_wpt_portrait_sprite() {
    return mp_wpt_sprite("portrait") ?? spr_nothing;
}

function mp_wpt_frame() {
    var _s = global.mp_wpt;
    if _s.ph != false {
        if mp_wpt_ph_live(_s.ph, mp_mar_fc()) { mp_wpt_photo(); } else { _s.ph = false; }
    }
    mp_wpt_textbox();
}

// The morning after: the title filter saw our title, the popup comes in this frame or the next.
function mp_wpt_photo() {
    var _s = global.mp_wpt;
    var _m = ANCHOR.get_menu(Menu.Popup);
    if _m == undefined || _m == _s.phm { return; }
    var _p = mp_wpt_photo_parts(_m[$ "header"]);
    if _p == undefined { return; }
    _s.ph = false;
    _s.phm = _m;
    var _own = mp_wpt_sprite("photo");
    _p.face.set_sprite(_own ?? spr_nothing).set_index(0); // never the stand-in's face, before anything below can throw
    ANCHOR.create_ari_node(_p.photo, ARI.animation_assets(), MP_WPT_PH_X, MP_WPT_PH_Y, MP_WPT_PH_SCALE); // this player beside her: the couple
    if _own != undefined { show_debug_message("[MT] wedding photo: own picture"); return; }
    var _a = mp_wpt_look();
    if _a == undefined { show_debug_message("[MT] wedding photo: no look of the partner"); return; }
    ANCHOR.create_ari_node(_p.photo, _a, -MP_WPT_PH_X, MP_WPT_PH_Y, MP_WPT_PH_SCALE);
    show_debug_message("[MT] wedding photo: both figures");
}

// While our stand-in speaks (her speaker carries mp_wsc): her whole figure in the portrait spot.
function mp_wpt_textbox() {
    var _s = global.mp_wpt;
    var _tb = ANCHOR.get_menu(Menu.Textbox);
    var _sp = (_tb != undefined) ? _tb[$ "current_speaker"] : undefined;
    var _want = is_struct(_sp) && _sp[$ "mp_wsc"] == true && mp_wsc_on() && _sp != _s.bad && mp_wpt_sprite("portrait") == undefined;
    if _s.tbn != undefined && _s.tbn.freed { _s.tbn = undefined; _s.tb = undefined; } // the game freed it with its box
    if _s.tbn != undefined && (!_want || _s.tb != _tb) {
        if _s.tb != undefined && !_s.tbn.freed { ANCHOR.free_node(_s.tbn); }
        _s.tbn = undefined; _s.tb = undefined;
    }
    if !_want || _s.tbn != undefined { return; }
    _s.bad = _sp; // until the figure stands: a throw below is reported once, not every frame
    var _a = mp_wpt_look();
    if _a == undefined { _s.bad = undefined; return; } // no look yet (not a failure): asked again next frame
    _s.tbn = mp_wpt_figure(_tb, _a);
    _s.tb = _tb; _s.bad = undefined;
}

// What create_ari_node (Anchor.gml) needs to stand the figure on its parent's anchor: the node sits at parent + par offset and the figure's feet
// at node - offset * scale, so at scale 1 the offset is right and each scale step more needs one more offset back (F6, lab 16.12.2026).
function mp_wpt_feet(_off, _scale) {
    return { x: _off.x * (_scale - 1), y: _off.y * (_scale - 1) };
}

// Her whole figure with its feet on the text box portrait's bottom anchor.
function mp_wpt_figure(_tb, _look) {
    var _f = mp_wpt_feet(fiddle_deserialize_vec2(fiddle_get("player/par/offset")), MP_WPT_TB_SCALE);
    return ANCHOR.create_ari_node(_tb.portrait, _look, _f.x, _f.y, MP_WPT_TB_SCALE);
}
