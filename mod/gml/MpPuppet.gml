// AP-21 partner figure: what her game draws on her beyond the path's animation (MpManager.gml mp_sample "an", "ma", "att", "held"):
// the player state, spell, tool effect, the hurt flash and blink (tint, alpha, blend, outline), her bark bubble and her mount.
// Sent as "pl" with her state, only when it changed (sig in mp_write_state); obj_mp_ghost.gml draws it. Her sounds, animation
// effects and falling trees ride the transient list of MpToolSound.gml; her rain spell is an event ("rspl", AP-03 event core).
#macro MT_PF_FX_NEAR 64      // px around her: an animation effect this close is hers (the game makes them at her feet)
#macro MT_PF_FX_NEAR_TOOL 160 // ... while her state is Tool: a charged hoe, can or axe makes its effects 80 to 140 px away (RangePattern ThreeBySix, SixByNine)
#macro MT_PF_SNAP_MAX 16     // her states kept for her figure's clock (mt_pf_snap_push); each one is the whole state, so dropping the oldest loses nothing
#macro MT_PF_TREE_END 0.7    // obj_falling_tree is see-through from 0.65 on; the copy ends there (the real one gives essence at 1)
#macro obj_mt_tree_fall object("obj_mt_tree_fall")
#macro obj_mt_flame object("obj_mt_flame")

// Her look as a list: [state, spell, tool effect, tool effect drawn, tint, alpha, blend, outline, bark, mount]; -1 for none
// (JSON null is a pointer in this engine). Alpha values in tenths: the burn pulse (obj_ari.gml, 0.04 a frame) must not write every frame.
function mt_pf_look_of(_par, _st, _sp, _bk, _mt) {
    var _bl = _par.blend;
    return [_st, _sp ?? -1, _par.tool_effect, _par.render_tool_effect ? 1 : 0, _par.tint, round(_par.alpha * 10) / 10,
        is_struct(_bl) ? [_bl.src_mode, _bl.dest_mode, _bl.color, round(_bl.alpha * 10) / 10] : -1,
        _par.perform_outline ?? -1, _bk ?? -1, _mt ?? -1];
}

// Her mount (obj_ari.gml mount_per_frame): the four sprites, palette sprite and column, the frame, her seat offset and its shadow sprite.
function mt_pf_mount_of(_s, _f, _dx, _dy) {
    return [_s[$ "base_sprite"] ?? -1, _s[$ "base_cosmetic"] ?? -1, _s[$ "top_sprite"] ?? -1, _s[$ "top_cosmetic"] ?? -1,
        _s[$ "lut"] ?? -1, real(_s[$ "lut_index"] ?? 0), _f, _dx, _dy, _s[$ "shadow"] ?? -1];
}

function mt_pf_arr_ok(_a, _n) {
    if (!is_array(_a) || array_length(_a) != _n) { return false; }
    for (var _i = 0; _i < _n; _i++) { if (!is_real(_a[_i])) { return false; } }
    return true;
}

// The partner's "pl" read back, or undefined for anything else (another build, a torn write): a bad tool effect would end the
// game in PlayerAnimationRuntime's impossible(), so every field is checked here.
function mt_pf_look_read(_pl) {
    if (!is_array(_pl) || array_length(_pl) != 10) { return undefined; }
    var _st = _pl[0], _te = _pl[2], _al = _pl[5], _bl = _pl[6], _ol = _pl[7], _bk = _pl[8], _mt = _pl[9];
    if (!is_real(_st) || floor(_st) != _st || _st < 0 || _st >= PlayerState.LEN || !is_real(_pl[1])) { return undefined; }
    if (!is_real(_te) || floor(_te) != _te || _te < 0 || _te > ToolEffect.Venom || !is_real(_pl[3]) || !is_real(_pl[4])) { return undefined; }
    if (!is_real(_al) || _al < 0 || _al > 1) { return undefined; }
    // only the modes the game sets on her (obj_ari.gml, AriFsm.gml, the seal renderers): they go straight into the gpu
    if (_bl != -1 && (!mt_pf_arr_ok(_bl, 4) || _bl[3] < 0 || _bl[3] > 1 || _bl[0] != bm_src_alpha || (_bl[1] != bm_one && _bl[1] != bm_inv_src_alpha))) { return undefined; }
    if (_ol != -1 && !is_real(_ol) && typeof(_ol) != "bool") { return undefined; }
    // BarkEmitter indexes its tables by type and id every frame
    if (_bk != -1 && (!mt_pf_arr_ok(_bk, 2) || (_bk[1] != BarkType.Thought && _bk[1] != BarkType.Speech) || floor(_bk[0]) != _bk[0]
        || _bk[0] < 0 || _bk[0] >= array_length(BARK_PROTOTYPES) || BARK_PROTOTYPES[_bk[0]] == undefined)) { return undefined; }
    // 9 fields from a build before the mount shadow, 10 with it
    if (_mt != -1 && !mt_pf_arr_ok(_mt, 10) && !mt_pf_arr_ok(_mt, 9)) { return undefined; }
    return {
        st: _st, sp: _pl[1], te: _te, rte: _pl[3] == 1, tint: _pl[4], al: _al,
        bl: (_bl == -1) ? undefined : { src_mode: _bl[0], dest_mode: _bl[1], color: _bl[2], alpha: _bl[3] },
        ol: (_ol == -1) ? undefined : _ol, bk: (_bk == -1) ? undefined : _bk, mt: (_mt == -1) ? undefined : _mt,
    };
}

// The look onto the figure's PlayerAnimationRuntime; none (an older build) draws it plain.
function mt_pf_par_apply(_par, _lk) {
    _par.tool_effect        = (_lk == undefined) ? 0 : _lk.te;
    _par.render_tool_effect = (_lk == undefined) ? true : _lk.rte;
    _par.tint               = (_lk == undefined) ? 16777215 : _lk.tint; // c_white
    _par.alpha              = (_lk == undefined) ? 1 : _lk.al;
    _par.blend              = (_lk == undefined) ? undefined : _lk.bl;
    _par.perform_outline    = (_lk == undefined) ? undefined : _lk.ol;
}

// Under water and in a whirlpool her game unsets every animation (AriFsm.gml Underwater, WhirlPool start): nothing of her is drawn.
function mt_pf_hidden(_lk) {
    return _lk != undefined && (_lk.st == PlayerState.Underwater || _lk.st == PlayerState.WhirlPool);
}

// Idle, Walk and Run are one group on her figure: it stands when she did not move, else it runs when her game runs (her "an" says Run), else walks.
function mt_pf_move_anim(_rba, _moved) {
    if !_moved { return AnimationName.Idle; }
    return (_rba == AnimationName.Run) ? AnimationName.Run : AnimationName.Walk;
}

// Electrocute: her game shakes the figure with noise on the offset every frame (AriFsm.gml Electrocute step). It depends on the clock only,
// so her figure shakes the same way here without a byte on the wire. _def: her default offset; never changed, a new one comes back.
function mt_pf_shake(_lk, _def) {
    if _lk == undefined || _lk.st != PlayerState.Electrocute { return _def; }
    return { x: _def.x + perlin_noise_get(0) * sign(perlin_noise_get(50) * 2.0 - 1.0), y: _def.y + perlin_noise_get(1) * sign(perlin_noise_get(100) * 2.0 - 1.0) };
}

// Her dragon's breath: the flame direction trails her facing by at most 5 degrees a frame (obj_ari.gml emit_fire lagged_dir).
function mt_pf_fire_dir(_cur, _target) {
    var _d = angle_difference(_target, _cur);
    return (_cur + min(abs(_d), 5) * sign(_d)) % 360;
}

// Modifier names she shows, as [first, second] with -1 for none (her game can run two at once: carrying an item over the head and a blink):
// the ones to switch off and on to get from _old to _new, the ones in both stay as they are.
function mt_pf_mod_diff(_old, _new) {
    var _off = [], _on = [];
    for (var _k = 0; _k < 2; _k++) {
        if _old[_k] != -1 && _old[_k] != _new[0] && _old[_k] != _new[1] { array_push(_off, _old[_k]); }
        if _new[_k] != -1 && _new[_k] != _old[0] && _new[_k] != _old[1] { array_push(_on, _new[_k]); }
    }
    return { off: _off, on: _on };
}

// The debris kind of an obj_debris of hers: 1 floating (leaves: sway), 2 rock (spin 18, default chips spin 10), else 0 (ParticleBundle).
function mt_pf_deb_kind_of(_sway, _angle_inc) {
    if _sway == true { return 1; }
    return (abs(_angle_inc) >= 15) ? 2 : 0;
}

// What comes in the packet: a kind we do not know is a default chip.
function mt_pf_deb_kind_in(_k) {
    return (_k == 1 || _k == 2) ? _k : 0;
}

// The glow her Spell state draws at her feet per phase (AriFsm.gml Spell step, extra_vfx_renderable).
function mt_pf_spell_fx(_an, _sp) {
    var _fire = (_sp == Spell.FireBreath);
    if (_an == AnimationName.SpellcastStart) { return _fire ? spr_fx_player_spellcast_fire_spellcast_start_s : spr_fx_player_spellcast_spellcast_start_s; }
    if (_an == AnimationName.SpellcastLoop) { return _fire ? spr_fx_player_spellcast_fire_spellcast_loop_s : spr_fx_player_spellcast_spellcast_loop_s; }
    if (_an == AnimationName.SpellcastEnd) { return _fire ? spr_fx_player_spellcast_fire_spellcast_end_s : spr_fx_player_spellcast_spellcast_end_s; }
    return undefined;
}

function mt_pf_bark_due(_old, _new) {
    return _new != undefined && (_old == undefined || _old[0] != _new[0] || _old[1] != _new[1]);
}

// obj_falling_tree.gml step at counter _c: [image_angle, x step this frame, image_alpha].
function mt_pf_tree_pose(_c, _dir) {
    var _a = (_c >= 0.3) ? 1 - ((_c - 0.3) / 0.7) * 2 : 1;
    return [ease_out_bounce(_c, 0, 90, 1) * _dir, -_dir * (1 - _c) * 0.25, clamp(_a, 0, 1)];
}

// Her mount's frame as her game shows it: the mount sprite's own (mount_per_frame), not the rider's, which is clamped to the one frame of Ride.
function mt_pf_mount_frame() {
    var _mm = obj_ari[$ "mount_main"];
    var _f  = (_mm == undefined) ? undefined : _mm[$ "animation_frame"];
    return is_real(_f) ? _f : obj_ari.par.base_current_frame_index();
}

// Path sample element "mt" while she rides: [frame, seat offset x, y] (offsets in halves). About 10 bytes a sample, none otherwise.
function mt_pf_mt_of(_f, _dx, _dy) {
    return [floor(_f), round(_dx * 2) / 2, round(_dy * 2) / 2];
}

// Sender, every frame (mp_sample).
function mt_pf_mt_now() {
    if !obj_ari.is_mounted() || ARI.mount == undefined { return undefined; }
    return mt_pf_mt_of(mt_pf_mount_frame(), obj_ari.par_offset.x - obj_ari.default_par_offset.x, obj_ari.par_offset.y - obj_ari.default_par_offset.y);
}

// Receiver: { f, dx, dy } or undefined (an older build sends none; a damaged or foreign one is refused).
function mt_pf_mt_read(_a) {
    if !is_array(_a) || array_length(_a) != 3 { return undefined; }
    for (var _i = 0; _i < 3; _i++) { if !is_real(_a[_i]) { return undefined; } }
    if floor(_a[0]) != _a[0] || _a[0] < 0 || _a[0] > 255 || abs(_a[1]) > 64 || abs(_a[2]) > 64 { return undefined; }
    return { f: _a[0], dx: _a[1], dy: _a[2] };
}

// Her "pl" as the write signature sees it: the mount's frame and seat offset ride the path now (mt_pf_mt_now) and must not start a write
// of their own on every frame change.
function mt_pf_sig(_pl) {
    if !is_array(_pl) || array_length(_pl) != 10 || !is_array(_pl[9]) { return _pl; }
    var _c = [], _m = [];
    for (var _i = 0; _i < 9; _i++) { array_push(_c, _pl[_i]); }
    for (var _i = 0; _i < array_length(_pl[9]); _i++) { array_push(_m, (_i >= 6 && _i <= 8) ? 0 : _pl[9][_i]); }
    array_push(_c, _m);
    return _c;
}

// Sender: our look for "pl" (mp_write_state).
function mt_pf_look() {
    var _fsm = obj_ari.fsm;
    var _st  = _fsm.current_state_id();
    var _sp  = (_st == PlayerState.Spell) ? _fsm.current_state()[$ "spell"] : undefined;
    var _be  = obj_ari.bark_emitter;
    var _bk  = (_be.active_bark == undefined) ? undefined : [_be.active_bark.id, _be.bark_type];
    var _mt  = undefined;
    if (obj_ari.is_mounted() && ARI.mount != undefined) {
        _mt = mt_pf_mount_of(ARI.mount.active_sprites(), mt_pf_mount_frame(),
            obj_ari.par_offset.x - obj_ari.default_par_offset.x, obj_ari.par_offset.y - obj_ari.default_par_offset.y);
    }
    return mt_pf_look_of(obj_ari.par, _st, _sp, _bk, _mt);
}

// One effect of hers onto the transient list (sprite, spot, depth, scale; _fo: it follows her figure).
function mt_pf_fx_push(_i, _ad, _ay, _fo) {
    mp_tool_sound_push({ f: _i.sprite_index, x: _i.x, y: _i.y, d: _i.depth - _ad, ay: _ay, xs: _i.image_xscale, ys: _i.image_yscale, an: _i.image_angle,
        fo: (_fo == undefined) ? 0 : 1, xo: _i[$ "x_offset"] ?? 0, yo: _i[$ "y_offset"] ?? 0, lf: _i[$ "lifetime_frames"] ?? 0 });
}

// Sender, every frame: her new animation effects near her and her falling trees go onto the transient list (MpToolSound.gml).
// The copies we make of the partner's are marked 2 and never go back.
function mt_pf_fx_scan() {
    if (!instance_exists(obj_ari)) { return; }
    var _send = mt_role() != "off" && global.mp_partner != undefined && mp_tool_sound_room();
    var _ax = obj_ari.x, _ay = obj_ari.y, _ad = obj_ari.depth;
    // only while she acts (tool, sword, hurt, swim, spell...): standing still, an effect near her is an animal's sparkle or one the
    // partner's own action made here, and it must not go back to him
    var _st = obj_ari.fsm.current_state_id();
    var _busy = _st != PlayerState.Default;
    var _near = (_st == PlayerState.Tool) ? MT_PF_FX_NEAR_TOOL : MT_PF_FX_NEAR;
    with (obj_animation_effect) {
        if (self[$ "__mt"] == undefined) {
            self.__mt = 1;
            var _fo = self.following_object;
            // a monster's or the bobber's follows them: not hers
            // The summon poofs come out of Default (AriFsm.gml, a frame before the state turns to MountDefault, in which order the scan sees it is not
            // readable from the code): this sprite counts as hers in Default too. The only other sprite both games make by themselves near her
            // is the livestock treat sparkle.
            // shortcut: a sprite-name filter beyond these two needs a lab list
            var _hers = _busy || sprite_index == spr_fx_poof1_essence_once;
            if (_send && sprite_index != undefined && sprite_index != spr_part_sparkle_item_icon && (_fo == obj_ari || (_hers && _fo == undefined && point_distance(x, y, _ax, _ay) <= _near))) {
                mt_pf_fx_push(self, _ad, _ay, _fo);
            }
        }
    }
    // the white flash at the hit point of her axe and pickaxe (AriFsm.gml): the same kind of one-shot picture
    with (obj_impact) {
        if (self[$ "__mt"] == undefined) {
            self.__mt = 1;
            if (_send && _busy && sprite_index != undefined && point_distance(x, y, _ax, _ay) <= _near) { mt_pf_fx_push(self, _ad, _ay, undefined); }
        }
    }
    // her chips (leaves, stump pieces) of the hit: one entry per sprite, kind and frame; chips of our own copies carry 2 and stay here
    // the dirt of a ladder in the mine is made on both sides (DungeonRunner.gml, mt_mine_ladder_tick)
    var _chips = {}, _mine = CURRENT_LOCATION_ID == LocationId.Dungeon;
    with (obj_debris) {
        if (self[$ "__mt"] == undefined) {
            self.__mt = 1;
            if (_send && _busy && sprite_index != undefined && !(_mine && sprite_index == spr_part_rundirt) && point_distance(x, y, _ax, _ay) <= _near + 32) {
                var _kd = mt_pf_deb_kind_of(self[$ "sway"], self[$ "angle_inc"] ?? 0);
                var _k = string(sprite_index) + "|" + string(_kd);
                var _c = _chips[$ _k];
                if (_c == undefined) {
                    _c = { db: sprite_index, n: 1, x: x, y: y, d: depth - _ad };
                    if (_kd != 0) { _c.k = _kd; }
                    _chips[$ _k] = _c;
                }
                else if (_c.n < 8) { _c.n += 1; }
            }
        }
    }
    var _ks = struct_get_names(_chips);
    for (var _i = 0; _i < array_length(_ks); _i++) { mp_tool_sound_push(_chips[$ _ks[_i]]); }
    with (obj_falling_tree) {
        if (self[$ "__mt"] == undefined) {
            self.__mt = 1;
            if (_send && self.prototype != undefined) {
                mp_tool_sound_push({ t: [sprite_index, self.prototype.object_id, self.variant_idx, self.stage, self.falling_direction], x: x, y: y, d: depth - get_instance_depth(y) });
            }
        }
    }
}

// Receiver: the partner's effect (checked by mt_pf_fx_ok), on her figure when it followed her.
function mt_pf_fx_make(_e) {
    var _g = (_e[$ "fo"] == 1) ? mp_find_ghost(string(global.mp_partner[$ "player_id"])) : undefined;
    var _i = (_g != undefined)
        ? create_animation_effect_on_object(_g, _e.f, _e.d, _e[$ "yo"] ?? 0, _e[$ "xo"] ?? 0)
        : create_animation_effect(_e.x, _e.y, get_instance_depth(_e.ay) + _e.d, _e.f);
    _i.__mt = 2;
    _i.image_xscale = _e.xs;
    _i.image_yscale = _e.ys;
    _i.image_angle  = _e.an;
    _i.lifetime_frames = mt_pf_fx_life(_e); // undefined: it ends with its animation, as the game's does
}

// Receiver: her wood chips (checked by mt_pf_deb_ok): the game's own bundle of the kind she sent (default chips, floating leaves, spinning
// rock), a few pixels apart, marked ours.
function mt_pf_deb_make(_e) {
    static _B = [new ParticleBundle().set_instances_range(1, 1), new ParticleFloatingBundle().set_instances_range(1, 1), new ParticleRockBundle().set_instances_range(1, 1)];
    var _b = _B[mt_pf_deb_kind_in(_e[$ "k"])];
    repeat (_e.n) {
        var _i = create_debris(_e.x + random_range(-6, 6), _e.y + random_range(-6, 6), get_instance_depth(_e.y) + _e.d, _e.db, _b);
        _i.__mt = 2;
    }
}

// Receiver: her tree falls here too, drawn only (the game's obj_falling_tree drops wood and gives essence to whoever sees it).
function mt_pf_tree_make(_e) {
    var _proto = NODE_PROTOTYPES[_e.t[1]]; // checked by mt_pf_tree_ok; looked up before the instance, so a throw leaves none behind
    var _i = instance_create_depth(_e.x, _e.y, get_instance_depth(_e.y) + _e.d, obj_mt_tree_fall);
    _i.sprite_index = _e.t[0];
    _i.mt_proto     = _proto;
    _i.mt_variant   = _e.t[2];
    _i.mt_stage     = _e.t[3];
    _i.mt_dir       = _e.t[4];
}

// Sender: our rain spell ends in cast_spell (MpHooks.gml mp_hook_spell): the partner in this room gets the same storm.
function mt_pf_rain(_spell) {
    if (_spell == Spell.SummonRain) { mp_emit_event({ k: "rspl" }); }
}

// Receiver: event "rspl" (MpMutations.gml mp_apply_one_event). True when it was one. The storm waits for her figure like her sounds do
// (the event itself is taken at once: only this picture is held, the world is untouched).
function mt_pf_on_event(_ev) {
    if (_ev.k != "rspl") { return false; }
    // the mine's floors and cats belong to AP-18: no storm there
    if (_ev[$ "loc"] == CURRENT_LOCATION_ID && CURRENT_LOCATION_ID != LocationId.Dungeon && (_ev[$ "di"] ?? undefined) == CURRENT_DYN_INDEX) {
        var _g = (global.mp_partner == undefined) ? undefined : mp_find_ghost(string(global.mp_partner[$ "player_id"]));
        mp_tool_sound_defer({ rn: 1, loc: _ev.loc, di: CURRENT_DYN_INDEX ?? -1, q: (_g == undefined) ? undefined : _g.mp_last_i }, _g);
    }
    return true;
}

// Spells.gml cast_spell SummonRain, without the mine's cats (AP-18): the spell's storm in this room, ended by the next room start.
function mt_pf_rain_here() {
    if (WEATHER == undefined) { return; }
    WEATHER.under_spell = true;
    if (LOCATIONS[CURRENT_LOCATION_ID].outdoor == false && is_rain_spell_target(CURRENT_LOCATION_ID)) {
        WEATHER.spell_timer = fiddle_get("spells/summon_rain").indoor_duration;
    }
    WEATHER.set_weather(Weather.HeavyInclement, Atmosphere.Storm);
}

// Receiver, every frame after the livestock poses (MpBoot.gml): an animal in her arms waits off screen and still, her figure draws
// it (the game parks a held animal the same way, obj_player_animal.gml Held step; the host's claim too, mp_animal_claim_frame).
function mt_pf_held_park() {
    with (obj_mp_ghost) {
        var _i = self[$ "mt_pf_held_inst"];
        if (_i != undefined && instance_exists(_i)) { mt_pf_held_park_one(_i); }
    }
}

// One animal in her arms: its AI locked, the idle sprite the game's Held start sets (not the host's walking or grazing frames),
// still and off screen. The instance stays "visible" here (the game's step_end only hides a Held one), so it must not stand at her hands.
function mt_pf_held_park_one(_i) {
    mp_animal_pose_lock(_i.fsm);
    if (_i.me.animation != "idle") { _i.set_sprites("idle"); }
    _i.x = -room_width(); _i.y = -room_height(); _i.move.x = 0; _i.move.y = 0;
}

// Her figure's draw moved the animal and its parts to her hands (teleport): back off screen, so its own draw is not a second copy.
function mt_pf_held_off(_o) {
    var _x = -room_width(), _y = -room_height();
    _o.x = _x; _o.y = _y; _o.teleport();
    _o.cosmetic_renderable.x = _x; _o.cosmetic_renderable.y = _y; _o.cosmetic_renderable.teleport();
    _o.top.x = _x; _o.top.y = _y; _o.top.teleport();
    _o.top_cosmetic_renderable.x = _x; _o.top_cosmetic_renderable.y = _y; _o.top_cosmetic_renderable.teleport();
}

// The figure's held_animal_render_callback (obj_player_animal.gml AnimalState.Held), bound to { owner: the animal }.
function mt_pf_held_draw(_xx, _yy, _flipper, _yscale, _rev) {
    if (!instance_exists(self.owner)) { return; }
    if (_rev) { gpu_disable_stencil(); }
    self.owner.image_xscale = _flipper;
    self.owner.x = _xx;
    self.owner.y = _yy;
    self.owner.teleport();
    self.owner.cosmetic_renderable.x = _xx;
    self.owner.cosmetic_renderable.y = _yy;
    self.owner.cosmetic_renderable.teleport();
    self.owner.top.x = _xx;
    self.owner.top.y = _yy;
    self.owner.top.teleport();
    self.owner.top_cosmetic_renderable.x = _xx;
    self.owner.top_cosmetic_renderable.y = _yy;
    self.owner.top_cosmetic_renderable.teleport();
    with (self.owner) {
        draw_self();
        self.cosmetic_renderable.draw(c_white, 0.0, 1.0);
        self.top.draw(c_white, 0.0, 1.0);
        self.top_cosmetic_renderable.draw(c_white, 0.0, 1.0);
    }
    mt_pf_held_off(self.owner);
    if (_rev) { // the stencil back for the rest of her parts and the hurt overlay (obj_player_animal.gml, PlayerAnimationRuntime.gml)
        gpu_set_stencil_test(cmpfunc_equal, self.par.last_stencil - 1);
        gpu_set_stencil_operation(StencilOperation.Increment);
    }
}

// Receiver: the livestock animal in her arms ("ah", MpManager.gml) onto her figure, or off it (also when she left the room).
// Never an expired instance in the callback (lab 12.12.2026: "expired instance" when an animal in arms lost its instance).
function mt_pf_held_set(_g, _ah) {
    var _i = undefined;
    if (is_real(_ah)) {
        var _an = find_animal(_ah, false);
        if (_an != undefined && _an[$ "instance"] != undefined && instance_exists(_an.instance)) { _i = _an.instance; }
    }
    var _old = _g.mt_pf_held_inst;
    if (_i == _old) { return; }
    if (_old != undefined && instance_exists(_old)) { mt_pf_held_put(_old, _g.x, _g.y); }
    _g.mt_pf_held_inst = _i;
    _g.par.held_animal_render_callback = (_i == undefined) ? undefined : method({ owner: _i, par: _g.par }, mt_pf_held_draw);
}

// She let go: the animal stands at her feet and walks on, as after the game's put_down, unless the host's claim (his copy, put
// back by her "adrop" or the claim's end) owns it; the joiner's pose track (the host's walk) keeps the lock but gets the spot.
function mt_pf_held_put(_i, _x, _y) {
    if (mt_pf_held_owned(_i)) { return; }
    if (_i.x < 0) { _i.x = _x; _i.y = _y; } // also under a pose track: it unlocks without a spot of its own when she goes (mp_animal_pose_release)
    _i.move.x = 0;
    _i.move.y = 0;
    _i.pathfinding_agent.clear_all_reservations();
    if (!mt_pf_held_tracked(_i)) { mp_animal_pose_unlock(_i.fsm); }
}

function mt_pf_held_owned(_i) {
    var _k = struct_get_names(global.mp_animal_claim);
    for (var _n = 0; _n < array_length(_k); _n++) { if (global.mp_animal_claim[$ _k[_n]].idx == _i.me.idx) { return true; } }
    return false;
}

function mt_pf_held_tracked(_i) {
    var _k = struct_get_names(global.mp_animal_pose_recv);
    for (var _n = 0; _n < array_length(_k); _n++) { if (global.mp_animal_pose_recv[$ _k[_n]][$ "inst"] == _i) { return true; } }
    return false;
}

// Receiver, every frame after her step: her shadow on the ground as obj_ari.gml casts ours (spr_npc_shadow; her mount's own while she
// rides, obj_ari.gml mount_per_frame). The ghost never had one. Gone with her figure (underwater, off stage) and as faint as her blink.
function mt_pf_shadow_step(_g) {
    if (_g[$ "mt_pf_shadow"] == undefined) {
        _g.mt_pf_shadow = SHADOW_GRID.caster_create(_g);
        if (_g.mt_pf_shadow == undefined) { return; }
        _g.mt_pf_shadow.animation = spr_npc_shadow;
    }
    var _sc = _g.mt_pf_shadow;
    var _lk = _g.mt_pf;
    var _mt = (_lk == undefined) ? undefined : _lk.mt;
    var _sp = (_mt != undefined && array_length(_mt) > 9 && _mt[9] != -1) ? _mt[9] : spr_npc_shadow;
    if (_sc.animation != _sp) { _sc.animation = _sp; }
    _sc.x = _g.x;
    _sc.y = _g.y;
    // her game also unsets it while she swims or is in a whirlpool (AriFsm.gml Swim, WhirlPool)
    var _gone = mt_pf_hidden(_lk) || (_lk != undefined && (_lk.st == PlayerState.Swim || _lk.st == PlayerState.WhirlPool));
    _sc.alpha = (_g.visible && !_gone) ? _g.par.alpha : 0;
}

// Receiver, each figure step: her mount drawn under and over her as obj_ari.gml mount_per_frame does, her seat offset, her frame.
// _pm: frame and seat offset of the path sample the figure plays now ({ f, dx, dy }, mt_pf_mt_read), so they move with her position and
// animation; undefined (an older partner, or no sample yet): the ones of her last packet.
function mt_pf_mount_step(_g, _an, _pm) {
    var _lk = _g.mt_pf;
    var _mt = (_lk == undefined || !_g.visible) ? undefined : _lk.mt;
    if (_mt == undefined) {
        if (_g.mt_pf_mount != undefined) { for (var _k = 0; _k < 4; _k++) { _g.mt_pf_mount[_k].free(); } _g.mt_pf_mount = undefined; }
        return;
    }
    if (_g.mt_pf_mount == undefined) {
        _g.mt_pf_mount = [_g.create_renderable(), _g.create_renderable(), _g.create_renderable(), _g.create_renderable()];
        for (var _k = 0; _k < 4; _k++) { _g.mt_pf_mount[_k].x = _g.x; _g.mt_pf_mount[_k].y = _g.y; _g.mt_pf_mount[_k].teleport(); }
    }
    var _mf = (_pm == undefined) ? _mt[6] : _pm.f;
    _g.par_offset = { x: _g.default_par_offset.x + ((_pm == undefined) ? _mt[7] : _pm.dx), y: _g.default_par_offset.y + ((_pm == undefined) ? _mt[8] : _pm.dy) };
    if (_an != undefined) { _g.par.base_to_frame(_an, _mf); } // clamped to the animation's length: the one frame of Ride, four of the walk
    var _sub = [65, 64, -64, -65]; // main, its cosmetic, top, its cosmetic (depth_sub_offset as in mount_per_frame)
    for (var _k = 0; _k < 4; _k++) {
        var _r = _g.mt_pf_mount[_k];
        var _lut = (_k == 0 || _k == 2) && _mt[4] != -1;
        if (_lut) {
            var _uv = sprite_get_uvs(_mt[4], 0);
            _r.set_lut(_mt[4], 0);
            _r.set_draw_kind(DrawKind.Animal, _uv[0], _uv[1], _mt[5]);
            _r.alpha = 0.0;
        } else {
            _r.draw_kind = DrawKind.Normal;
            _r.alpha = 1.0;
        }
        _r.animation = (_mt[_k] == -1) ? undefined : _mt[_k];
        _r.animation_frame = _mf;
        _r.x = _g.x;
        _r.y = _g.y + _g.z;
        _r.x_scale = (_g.cardinal == Cardinal.West) ? -1 : 1;
        _r.depth = _g.depth;
        _r.depth_sub_offset = _sub[_k];
    }
}

// --- Her state on her figure's clock (AP-59) ---
// Position and animation play MP_TARGET_LAG samples behind the newest one (obj_mp_ghost.gml), so her state (hurt flash, outline, hidden under
// water, the held item, the tool in her hand) arrived about 0.1 s before the animation it belongs to. A packet's state is kept with the
// newest path index the packet carried (nothing extra on the wire) and shown when her figure's playback reaches it.

// Snapshots at the front of _buf (each { i }) the playback index _play has reached; all of them while there is no playback yet (_play < 0).
function mt_pf_due_count(_buf, _play) {
    var _n = 0;
    while (_n < array_length(_buf) && (_play < 0 || _buf[_n].i <= _play)) { _n++; }
    return _n;
}

// A packet's state; fields she does not send (an older build) stay undefined.
function mt_pf_snap_of(_st, _i) {
    return { i: _i, ma: _st[$ "ma"], mb: is_real(_st[$ "mb"]) ? _st.mb : -1, att: mp_attachment_ok(_st[$ "att"]) ? _st.att : undefined, held: _st[$ "held"], pl: _st[$ "pl"], fb: _st[$ "fb"], hm: mt_pf_path_has_mt(_st[$ "path"]) };
}

// Does one of the packet's path samples carry "mt" (list form element 7 or struct form)? Only then the mount frame and seat offset in "pl"
// are not needed to follow her; a partner without it (an older build) sends them only in "pl".
function mt_pf_path_has_mt(_path) {
    if !is_array(_path) { return false; }
    for (var _i = 0; _i < array_length(_path); _i++) {
        var _s = _path[_i];
        if is_array(_s) { if array_length(_s) > 7 && _s[7] != undefined { return true; } }
        else if is_struct(_s) && _s[$ "mt"] != undefined { return true; }
    }
    return false;
}

function mt_pf_snap_key(_s) {
    var _h = _s.held;
    var _hk = is_struct(_h) ? mp_sig_of([_h[$ "on"], _h[$ "s"], _h[$ "idx"], _h[$ "fl"], _h[$ "xo"], _h[$ "yo"], _h[$ "fxo"]]) : "";
    return mp_sig_of([_s.ma, _s.mb, _s.att, _hk, (_s.hm ? mt_pf_sig(_s.pl) : _s.pl), _s.fb]);
}

// The packet's state onto her figure's queue, or at once when it has no playback yet (a new figure, a standing one).
function mt_pf_snap_push(_g, _st) {
    var _s = mt_pf_snap_of(_st, _g.mp_last_i);
    var _k = mt_pf_snap_key(_s);
    if _k == _g.mt_sk { return; }
    _g.mt_sk = _k;
    array_push(_g.mt_sbuf, _s);
    if array_length(_g.mt_sbuf) > MT_PF_SNAP_MAX { array_delete(_g.mt_sbuf, 0, 1); }
    mt_pf_snap_step(_g);
}

// Her figure's step: the states its playback has reached, oldest first.
function mt_pf_snap_step(_g) {
    var _n = mt_pf_due_count(_g.mt_sbuf, _g.mp_play);
    for (var _k = 0; _k < _n; _k++) {
        var _s = _g.mt_sbuf[0];
        array_delete(_g.mt_sbuf, 0, 1);
        try { mt_pf_snap_apply(_g, _s); } catch (_e) { mp_prog_err("pf_snap", _e); }
    }
}

// Her modifiers (two at most: mb is the second, the eyes' blink under a carried item) onto the figure.
function mt_pf_mod_apply(_g, _ma, _mb) {
    var _d = mt_pf_mod_diff([_g.mp_last_ma, _g.mp_last_mb], [_ma, _mb]);
    for (var _i = 0; _i < array_length(_d.off); _i++) { _g.par.unset_modifier(_d.off[_i]); }
    for (var _i = 0; _i < array_length(_d.on); _i++) { _g.par.set_animation(_d.on[_i]); }
    _g.mp_last_ma = _ma;
    _g.mp_last_mb = _mb;
}

function mt_pf_snap_apply(_g, _s) {
    if _s.ma != undefined { mt_pf_mod_apply(_g, _s.ma, _s.mb); }
    if _s.att != undefined && _s.att != _g.mp_last_att {
        if _s.att == -1 { _g.par.remove_attachment(); } else { _g.par.set_attachment(_s.att); }
        _g.mp_last_att = _s.att;
    }
    if is_struct(_s.held) {
        var _h = _s.held;
        var _key = _h.on ? (string(_h.s) + "|" + string(_h.idx) + "|" + string(_h.fl)) : "";
        if _key != _g.mp_held_key {
            if !_h.on { _g.par.remove_held_sprite(); } else { _g.par.set_held_sprite(_h.s, _h.idx, _h.xo, _h.yo, _h.fxo, _h.fl); }
            _g.mp_held_key = _key;
        }
    }
    var _lkey = mp_sig_of([_s.pl]); // her state, flash, outline, bark, mount, read again only when it changed
    if _lkey != _g.mt_pf_key { _g.mt_pf_key = _lkey; _g.mt_pf = mt_pf_look_read(_s.pl); mt_pf_par_apply(_g.par, _g.mt_pf); }
    _g.mt_fb = (_s.fb == 1);
}

// The states of hers whose step calls emit_fire (AriFsm.gml): only there the game counts the breath down and makes flames.
function mt_pf_fire_state(_st) {
    return _st == PlayerState.Default || _st == PlayerState.Spell || _st == PlayerState.Cutscene || _st == PlayerState.Pathfind || _st == PlayerState.Jump
        || _st == PlayerState.DownSmash || _st == PlayerState.Swim || _st == PlayerState.Sword || _st == PlayerState.MountDefault || _st == PlayerState.MountJump;
}

// Receiver, each figure step: her dragon's breath ("fb": her fire_breath_time runs) as flames drawn on her figure, the way emit_fire makes them
// (rate, count, spread, speed from the game's own table), but picture only: no burning, no damage. Sounds came with her sound list.
function mt_pf_fire_step(_g) {
    if !_g.mt_fb || !_g.visible || mt_pf_hidden(_g.mt_pf) || (_g.mt_pf != undefined && !mt_pf_fire_state(_g.mt_pf.st)) { _g.mt_fire_n = 0; return; }
    var _pd = fiddle_get("player");
    var _tg = cardinal_to_angle(_g.cardinal);
    _g.mt_fire_dir = (_g.mt_fire_n == 0) ? _tg : mt_pf_fire_dir(_g.mt_fire_dir, _tg);
    _g.mt_fire_n += 1;
    var _live = [];
    for (var _i = 0; _i < array_length(_g.mt_flames); _i++) { if instance_exists(_g.mt_flames[_i]) { array_push(_live, _g.mt_flames[_i]); } }
    _g.mt_flames = _live;
    if _g.mt_fire_n % _pd.fire_effect_fire_rate != 0 || array_length(_live) > _pd.fire_effect_count { return; } // the game's test is (len - 1) < count
    var _a  = _g.mt_fire_dir + ((_g.mt_fire_n % 2 == 0) ? -5 : 5);
    var _xo = lengthdir_x(_pd.fire_effect_offset, _a);
    var _yo = lengthdir_y(_pd.fire_effect_offset, _a) - 12;
    var _f  = instance_create_layer(_g.x + _xo, _g.y + _yo, "Instances", obj_mt_flame);
    _f.mt_owner = _g;
    _f.mt_xo = _xo; _f.mt_yo = _yo;
    _f.mt_mx = lengthdir_x(_pd.fire_effect_speed, _a); _f.mt_my = lengthdir_y(_pd.fire_effect_speed, _a);
    array_push(_g.mt_flames, _f);
}

// Held and frozen animations and the bobber (fishing, charged tools, cutscene freezes). The path's "an" is only the animation's name; the
// game also freezes it (par_anim_spd 0: the windup holds the first frame), lets its base animation stay on the last frame
// (set_base_hold_on_last_frame: the cast, FishBite, FishReel) and sets a held one again (a second bite). Without these the partner's
// figure swung while she still aimed, and looped the cast. They ride in the path frame as "ex" (list element 6): [h, e, rs] or
// [h, e, rs, bx, by]. h: frozen, e: holds its last frame, rs: how often a held animation was set again, bx/by: her bobber, so its
// arcs run on the path's clock like her figure. Absent while all is plain (a walking figure costs no bytes).
function mt_pf_ex_of(_h, _e, _rs, _bx, _by) {
    if !_h && !_e && _rs == 0 && _bx == undefined { return undefined; }
    var _o = [_h ? 1 : 0, _e ? 1 : 0, _rs];
    if _bx != undefined { array_push(_o, round(_bx)); array_push(_o, round(_by)); }
    return _o;
}

// Sender, every frame (mp_sample): the "ex" of the local figure.
function mt_pf_ex_now() {
    var _p  = obj_ari.par;
    var _rt = __mt_runtime();
    var _st = _rt[$ "pfex"];
    if _st == undefined { _st = { fi: -1, rs: 0 }; _rt.pfex = _st; }
    var _e  = _p.slots[0].base[$ "end_behavior"] == PlayerAnimationEndBehavior.HoldLastFrame;
    var _fi = -1;
    if _e { // a held animation set again goes back to its first frame (a looping one wraps, so only while it holds)
        for (var _i = 0; _i < AnimationSlot.LEN; _i++) { _fi = max(_fi, _p.slots[_i].base[$ "current_frame_index"] ?? -1); }
        if _fi < _st.fi { _st.rs += 1; }
    }
    _st.fi = _fi;
    var _h = obj_ari.par_anim_spd == 0 || (non_cutscene_pause() && ANCHOR.get_menu(Menu.Textbox) == undefined); // a menu stops her swing, as in obj_ari.gml step_begin
    if !_h && !_e { _st.rs = 0; }
    var _b = instance_exists(obj_bobber);
    return mt_pf_ex_of(_h, _e, _st.rs, _b ? obj_bobber.x : undefined, _b ? obj_bobber.y : undefined);
}

// Receiver: { h, e, rs, bx, by } or undefined (an older build sends none; a damaged or foreign one is refused).
function mt_pf_ex_read(_a) {
    if !is_array(_a) { return undefined; }
    var _n = array_length(_a);
    if _n != 3 && _n != 5 { return undefined; }
    for (var _i = 0; _i < _n; _i++) { if !is_real(_a[_i]) { return undefined; } }
    return { h: _a[0] == 1, e: _a[1] == 1, rs: _a[2], bx: (_n == 5) ? _a[3] : undefined, by: (_n == 5) ? _a[4] : undefined };
}

// The ghost at playback point _t between her path frames _a and _b: the nearer frame's flags (as "an"), her bobber in between.
function mt_pf_ex_at(_a, _b, _t) {
    var _ea = _a[$ "ex"];
    var _eb = _b[$ "ex"];
    var _n  = (_t < 0.5) ? _ea : _eb;
    if _n == undefined { return undefined; }
    var _o = { h: _n.h, e: _n.e, rs: _n.rs, bx: _n.bx, by: _n.by };
    if _ea != undefined && _eb != undefined && _ea.bx != undefined && _eb.bx != undefined {
        _o.bx = lerp(_ea.bx, _eb.bx, _t);
        _o.by = lerp(_ea.by, _eb.by, _t);
    }
    return _o;
}

// Frame of a sprite after _age game frames, from the game's own frame lengths (FrameTimings.gml, _tm = create_frame_timings_data);
// a one-shot (_loop false) stays on its last frame.
function mt_pf_frame_at(_tm, _age, _loop) {
    var _n = array_length(_tm);
    if _n == 0 { return 0; }
    var _i = game_frame_to_frame_timings_image_index(_loop ? (_age % max(1, _tm[_n - 1])) : _age, _tm);
    return (_i == undefined) ? _n - 1 : _i;
}

// Her bobber's frame: obj_bobber.gml animation_end moves these four on to the next sprite by itself (the sender then sends the next one),
// every other bobber sprite loops.
function mt_pf_bob_frame(_spr, _age) {
    var _c  = __mt_runtime();
    var _tc = _c[$ "pfbt"];
    if _tc == undefined { _tc = {}; _c.pfbt = _tc; }
    var _tm = _tc[$ string(_spr)];
    if _tm == undefined { _tm = create_frame_timings_data(_spr); _tc[$ string(_spr)] = _tm; }
    var _once = _spr == spr_tool_lure_old_water_land || _spr == spr_tool_lure_old_water_nibble_med
             || _spr == spr_tool_lure_old_bite_start || _spr == spr_tool_lure_old_bite_end;
    return mt_pf_frame_at(_tm, _age, !_once);
}
