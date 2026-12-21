// Own title for Mistria Together (plan S56): a short splash once per start, then the title menu on our own background with our own
// logo. Only pictures and one background node change; the buttons, the Co-op flow (MpTitle.gml) and the game's own intro chain stay.
// The sprites come with the mod (animations/UI/MistriaTogether, made by tools/make_title_art.py). Switch: config key title_art
// (Settings > Co-op, "Custom title screen"); off = the game's title exactly as before.
//
// Contract with MpTitle.gml (docs/v6/s56/spike.md): mt_title_attach calls mt_titleart_attach before start(); mt_title_fit sizes the buttons by the
// logo height set in mt_titleart_main_build. Change either side: run TB1 and TB4 with title_art true (tests/lab/TESTS.md).
//
// Where it hooks (TitleMenu.gml): Setup spawns the menu and then calls start(); the hook ui.menu_opened comes in between, so the two
// methods the title's chain looks up when it runs can be replaced here: setup_background (after the studio logos) and setup_main_screen.

#macro MT_ART_BG            "spr_mt_title_bg"
#macro MT_ART_BG_BLUR       "spr_mt_title_bg_blur"
#macro MT_ART_SPLASH        "spr_mt_title_splash"
#macro MT_ART_LOGO          "spr_mt_title_logo"
#macro MT_ART_SPLASH_US     2500000  // the whole splash, fades included (microseconds)
#macro MT_ART_FADE_US       350000
#macro MT_ART_TOP           4        // canvas rows kept free above the logo
#macro MT_ART_Z_BACK        1100     // behind the title canvas (z 100) and behind the Settings / Load pages (screen canvas 1000 minus one)

// Our picture _name, or the one of the images mod (MistriaTogetherBilder) when it ships one: same name with spr_mtb_ (AP-36 spike). Two mods
// with one sprite name stop the game at start ("both have the same file_name"), so the images mod never reuses ours.
function mt_titleart_asset(_name) {
    return mp_exfg_asset(string_replace(_name, "spr_mt_", "spr_mtb_")) ?? string_to_asset(_name);
}

// Called from mt_title_attach, before the title's start().
function mt_titleart_attach(_menu) {
    if (_menu == undefined || _menu[$ "canvas"] == undefined || !mt_title_art_enabled()) { return; }
    try {
        var _a = { bg: mt_titleart_asset(MT_ART_BG), bg_blur: mt_titleart_asset(MT_ART_BG_BLUR), splash: mt_titleart_asset(MT_ART_SPLASH),
                   logo: mt_titleart_asset(MT_ART_LOGO),
                   canvas: undefined, splash_run: undefined };
        // a sprite the installer left out (or a game update that moved the atlas) must leave the game's own title alone
        if (sprite_get_width(_a.bg) != 1920 || sprite_get_width(_a.bg_blur) != 960 || sprite_get_width(_a.splash) != 1920
                || sprite_get_width(_a.logo) < 100) {
            mmapi_log_warn(MT_MOD, "title art: sprites missing; the game's own title stays");
            mmapi_log_flush(MT_MOD);
            return;
        }
        // a game update that renamed what we replace must leave the game's own title alone, not crash every start
        if (typeof(_menu[$ "setup_background"]) != "method" || typeof(_menu[$ "setup_main_screen"]) != "method"
                || typeof(_menu[$ "on_close"]) != "method" || typeof(_menu[$ "skip_in_progress"]) != "bool") {
            mmapi_log_warn(MT_MOD, "title art: the game's title menu changed; the game's own title stays");
            mmapi_log_flush(MT_MOD);
            return;
        }
        _menu.mt_art = _a;
        _menu.mt_art_bg_orig    = _menu.setup_background;
        _menu.mt_art_main_orig  = _menu.setup_main_screen;
        _menu.mt_art_close_orig = _menu.on_close;
        _menu.setup_background  = method(_menu, mt_titleart_background);
        _menu.setup_main_screen = method(_menu, mt_titleart_main);
        _menu.on_close          = method(_menu, mt_titleart_close);
        mmapi_log_info(MT_MOD, "title art: hooked");
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title art: not used: " + string(_e));
    }
    mmapi_log_flush(MT_MOD);
}

// Scales a sprite node to the screen. The art is 16:9 and the canvas may be wider (21:9, 32:9) or narrower: _cover fills the
// screen and cuts the overhang (on 32:9 half the height), otherwise the whole picture shows and the rest stays to what lies behind.
function mt_titleart_fit(_node, _cover) {
    var _t = ANCHOR.get_true_size();
    var _x = _t.x / _node.spr_width, _y = _t.y / _node.spr_height;
    var _s = _cover ? max(_x, _y) : min(_x, _y);
    _node.set_scale(_s, _s);
    _node.cache_is_dirty = true; // set_scale does not mark it, and the width feeds the alignment
}

function mt_titleart_sprite(_parent, _sprite, _z, _cover) {
    var _n = ANCHOR.sprite(_parent, _z).set_align(Align.Center, Align.Middle).set_sprite(_sprite);
    _n.set_gui_resize_callback(mt_titleart_fit, [_n, _cover]);
    mt_titleart_fit(_n, _cover);
    return _n;
}

// self = the title menu. The background lives on its own canvas, so it stays behind Settings and Load Game too.
function mt_titleart_background() {
    self.mt_art_bg_orig();
    var _a = self.mt_art;
    try {
        var _canvas = ANCHOR.canvas(ANCHOR.screen_canvas, MT_ART_Z_BACK, AnchorLayer.Standard)
            .set_align(Align.Center, Align.Middle)
            .set_size_to_screen();
        mt_titleart_sprite(_canvas, _a.bg_blur, MT_ART_Z_BACK - 1, true); // fills the sides beside the whole picture in front
        mt_titleart_sprite(_canvas, _a.bg, MT_ART_Z_BACK - 2, false);
        _a.canvas = _canvas;
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title art: background not set: " + string(_e)); // no canvas: the splash and the logo stay out too
        mmapi_log_flush(MT_MOD);
    }
}

// self = the title menu. The splash goes in front of the main screen's build, inside the chain; it plays once per start of the game.
function mt_titleart_main() {
    var _rt = __mt_runtime();
    var _a  = self.mt_art;
    if (_rt[$ "art_splash_done"] != true && _a.canvas != undefined) {
        _rt.art_splash_done = true;
        var _any = keyboard_check(vk_anykey) || mouse_check_button(mb_any) || gamepad_check_any();
        _a.splash_run = { black: undefined, image: undefined, t0: get_timer(), down: _any };
        try {
            _a.splash_run.black = ANCHOR.nine_slice(_a.canvas, MT_ART_Z_BACK - 10).set_sprite(spr_pixel).set_size_to_screen().set_color(c_black);
            _a.splash_run.image = mt_titleart_sprite(_a.canvas, _a.splash, MT_ART_Z_BACK - 20, false).set_alpha(0); // whole, black bars
            self.chain.append(LinkId.Await, mt_titleart_splash_wait, [self]);
        } catch (_e) {
            mmapi_log_warn(MT_MOD, "title art: splash not shown: " + string(_e));
            mmapi_log_flush(MT_MOD);
            mt_titleart_splash_end(self);
        }
    }
    self.chain.append(LinkId.Function, mt_titleart_main_build, [self]);
}

// One call per frame until it says true. A key, a click or a pad button ends it at once (a key already held when it starts does
// not count until it was let go); so does the game's own skip (Interact, click, Back), which runs the chain to its end in one go.
function mt_titleart_splash_wait(_menu) {
    var _s = _menu.mt_art.splash_run;
    if (_s == undefined) { return true; }
    try {
        var _us  = get_timer() - _s.t0;
        var _any = keyboard_check(vk_anykey) || mouse_check_button(mb_any) || gamepad_check_any();
        var _skip = (_menu[$ "skip_in_progress"] == true) || (_any && !_s.down) || _us >= MT_ART_SPLASH_US;
        _s.down = _any;
        if (!_skip) {
            _s.image.set_alpha(clamp(min(_us, MT_ART_SPLASH_US - _us) / MT_ART_FADE_US, 0, 1));
            return false;
        }
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title art: splash ended early: " + string(_e));
        mmapi_log_flush(MT_MOD);
    }
    mt_titleart_splash_end(_menu);
    return true;
}

// Takes the splash's two nodes away (each on its own, so one that was never made does not hold the other back).
function mt_titleart_splash_end(_menu) {
    var _s = _menu.mt_art.splash_run;
    _menu.mt_art.splash_run = undefined;
    if (_s == undefined) { return; }
    try { ANCHOR.free_node(_s.image); } catch (_e) {}
    try { ANCHOR.free_node(_s.black); } catch (_e) {}
}

// Link function: the game's main screen, then our logo in the place of the game's. The logo grows upwards into the empty strip over
// it and keeps its bottom edge; the strip it used is gone, so mt_title_fit (MpTitle.gml) closes two rows of the gaps between the buttons.
function mt_titleart_main_build(_menu) {
    _menu.mt_art_main_orig();
    var _a = _menu.mt_art;
    if (_a.canvas == undefined) { return; } // no background was made: the game's logo stays with the game's title
    try {
        var _l   = _menu.logo;
        var _h0  = _l.get_height();
        var _top = (_menu.canvas.get_height() div 2) + _l.get_y() - (_h0 div 2);
        var _up  = (max(_top - MT_ART_TOP, 0) div 2) * 2; // even, so the middle (the game aligns the logo by it) moves by whole rows
        var _h   = _h0 + _up;
        var _s   = _h / sprite_get_height(_a.logo);
        _l.set_sprite(_a.logo).set_scale(_s, _s).add_y(-(_up div 2));
        _l.cache_is_dirty = true;
        // The title's Co-op button is put in during this very frame (MpTitle.gml) and reads the logo's size, which the layout
        // pass would only update at the end of it.
        _l.width  = sprite_get_width(_a.logo) * _s;
        _l.height = _h;
        mmapi_log_info(MT_MOD, "title art: logo " + string(round(_l.width)) + "x" + string(_h) + " (game's " + string(_h0) + " high)");
    } catch (_e) {
        mmapi_log_warn(MT_MOD, "title art: logo not set: " + string(_e));
    }
    mmapi_log_flush(MT_MOD);
}

// self = the title menu, leaving for the game.
function mt_titleart_close() {
    self.mt_art_close_orig();
    if (self.mt_art.canvas != undefined) {
        try { ANCHOR.free_node(self.mt_art.canvas); } catch (_e) { mmapi_log_warn(MT_MOD, "title art: canvas not freed: " + string(_e)); }
        self.mt_art.canvas = undefined;
    }
}
