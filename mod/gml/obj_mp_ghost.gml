// Parent par_interactable like obj_void_ari, so the partner gets the villager prompts (MpPartner.gml).
object_create("obj_mp_ghost", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        self.par = new PlayerAnimationRuntime();
        self.par.cardinal = Cardinal.South;

        self.par.set_animation(AnimationName.Idle);
        self.par_offset           = obj_ari.par_offset;
        self.default_par_offset   = obj_ari.default_par_offset;
        self.default_par_anim_spd = obj_ari.default_par_anim_spd;
        self.par_anim_spd         = self.default_par_anim_spd;
        self.cardinal             = Cardinal.South;
        self.mp_player_id         = "";
        self.mp_appearance_key    = "";
        self.mp_applied_assets    = [];
        self.mp_current_animation = AnimationName.Idle;
        self.mp_last_update       = 0;

        self.mp_buf               = [];
        self.mp_last_i            = -1;
        self.mp_play              = -1;

        self.mp_last_ma           = -1;
        self.mp_last_mb           = -1;         // her second modifier (a blink under a carried item, MpPuppet.gml mt_pf_mod_apply)
        self.mp_last_att          = -1;
        self.mp_held_key          = "";
        self.mp_bob               = undefined;  // partner's fishing bobber [x, y, sprite] (mp_update_ghost)
        self.mt_fa_spr            = undefined;  // the bobber sprite we show, its age in game frames, and where the path puts it (MpPuppet.gml mt_pf_ex_*)
        self.mt_fa_age            = 0;
        self.mt_fa_pos            = undefined;
        self.mt_fa_e              = false;      // her base animation holds its last frame (the cast), and how often she set a held one again
        self.mt_fa_rs             = 0;
        self.mp_remote_ba         = -1;
        self.mp_pair              = undefined;  // x offset beside the local player in a shared scene
        self.mp_pair_pref         = undefined;  // spot the scene table asks for, { x, y, seat, f, alt } from the local player (mp_st_spot)
        self.mp_pair_now          = undefined;  // the part of it that counts where Ari stands (mp_st_spot_by)
        self.mp_pair_gl           = undefined;  // her offset [x, y] on the way to it (mp_st_glide)
        self.mp_ari_depth         = undefined;  // Ari's depth when last drawn (mp_st_ghost_depth)
        self.mp_pair_off          = undefined;  // spot picked from it, { x, y, seat, pref } from the local player (mp_pair_offset)
        self.mp_pair_blk          = undefined;  // current_time() since the table spot is blocked (mp_pair_offset)
        self.mp_pair_ax           = undefined;  // local player at the last check
        self.mp_pair_ay           = undefined;
        self.mp_pair_n            = 0;
        self.mp_last_evseq        = undefined;
        self.mp_render_broken     = false;
        self.mp_render_fails      = 0;
        self.mp_use_offscreen     = (self.par[$ "render_offscreen"] != undefined);
        self.mt_pf                = undefined;  // her look: state, flash, outline, bark, mount (MpPuppet.gml mt_pf_look_read)
        self.mt_pf_key            = "";         // her "pl" as text, read again only when it changes
        self.mt_sbuf              = [];         // her states waiting for this figure's clock (MpPuppet.gml mt_pf_snap_push)
        self.mt_sk                = "";         // the newest of them as text
        self.mt_fb                = false;      // her dragon's breath runs: flames drawn on her figure (mt_pf_fire_step)
        self.mt_fire_n            = 0;
        self.mt_fire_dir          = 0;
        self.mt_flames            = [];
        self.mt_pf_bk             = undefined;  // the bark of hers we showed last
        self.mt_st_abk            = undefined;  // in a shared scene: Ari's bark seen last, and the copy of it due (MpSceneTogether.gml mp_st_copy_ari)
        self.mt_st_bq             = undefined;
        self.mt_st_ln             = undefined;  // the scene line she last reacted on
        self.mt_pf_held_inst      = undefined;  // the livestock animal in her arms (mt_pf_held_set)
        self.mt_pf_mount          = undefined;  // her mount's four renderables while she rides (mt_pf_mount_step)
        self.mt_kb                = "";         // the baby_back asset she wears (MpChildren.gml mt_kids_back_set)
        self.mt_pf_shadow         = undefined;  // her shadow caster (mt_pf_shadow_step)
        depth = get_instance_depth(self.y);

        // Prompts as on a villager (par_NPC.gml:1263, 1476); the Kissing state treats the ghost as its partner
        // and calls partner.me.set_animation/set_cardinality, kissing, anim_speed, bark_emitter (AriFsm.gml:1180-1272).
        self.bark_emitter = new BarkEmitter(self, 0, -38);
        self.kissing      = false;
        self.anim_speed   = 1;
        self.mp_kiss_pose = false;
        self.mp_kiss_card = Cardinal.South;
        self.me           = self;
        function set_animation(_name) { self.mp_kiss_pose = (_name == "kiss"); }
        function set_cardinality(_c) {
            self.mp_kiss_card = _c;
            self.image_xscale = (_c == Cardinal.West) ? -1 : 1; // kiss particle side, as par_NPC.gml:604
        }
        self.register_interaction(InputId.Throw, "misc_local/give_item",
            function() { mp_partner_give(self); },
            function() { return mp_partner_can_give(self) && !mp_ghost_yields(self); });
        self.register_interaction(InputId.SecondaryInteract, "misc_local/kiss",
            function() { mp_partner_kiss(self); },
            function() { return mp_partner_can_kiss(self) && !mp_ghost_yields(self); },
            false);
        // Marriage (MpMarriage.gml): the conditions never meet give_item's (empty hand / ring in hand).
        self.register_interaction(InputId.Throw, "misc_local/mp_ask_out",
            function() { mp_marriage_ask_out(self); },
            function() { return mp_marriage_can_ask_out(self) && !mp_ghost_yields(self); });
        self.register_interaction(InputId.Throw, "misc_local/propose",
            function() { mp_marriage_propose(self); },
            function() { return mp_marriage_can_propose(self) && !mp_ghost_yields(self); });
    },
    step: function() {

        self.mp_last_update++;
        if self.mp_last_update > 180 {
            instance_destroy();
            return;
        }
        self.bark_emitter.on_step(self.z);

        var moved = false;
        var ox = self.x, oy = self.y; // last frame's position: in a shared scene the buffer below moves us to the partner's real spot first
        var cur_c = self.cardinal;
        var play_anim = undefined;
        var _ex = undefined; // her held/frozen animation and bobber at the playback point (MpPuppet.gml)
        var _pm = undefined; // her mount's frame and seat offset at the playback point (MpPuppet.gml)
        var _gen = false;    // the scene's generic layer runs: her bark is Ari's, not her own from the net (MpSceneTogether.gml)
        var n = array_length(self.mp_buf);

        if n > 0 {
            var latest_i = self.mp_buf[n - 1].i;
            var oldest_i = self.mp_buf[0].i;

            if self.mp_play < 0 {
                self.mp_play = latest_i - MP_TARGET_LAG;
                if self.mp_play < oldest_i { self.mp_play = oldest_i; }
            }

            var lag  = latest_i - self.mp_play;
            var rate = 1 + clamp((lag - MP_TARGET_LAG) * 0.02, -0.2, 0.2);
            self.mp_play += rate;
            if self.mp_play > latest_i { self.mp_play = latest_i; }
            if self.mp_play < oldest_i { self.mp_play = oldest_i; }

            var a = self.mp_buf[0];
            var b = self.mp_buf[n - 1];
            for (var k = 0; k < n - 1; k++) {
                if self.mp_buf[k].i <= self.mp_play && self.mp_buf[k + 1].i >= self.mp_play {
                    a = self.mp_buf[k];
                    b = self.mp_buf[k + 1];
                    break;
                }
            }
            var span = b.i - a.i;
            var t = (span > 0) ? (self.mp_play - a.i) / span : 0;

            var nx = lerp(a.x, b.x, t);
            var ny = lerp(a.y, b.y, t);
            var nz = lerp(a.z, b.z, t);
            if abs(nx - self.x) > 0.5 || abs(ny - self.y) > 0.5 { moved = true; }
            self.x = nx;
            self.y = ny;
            self.z = nz;
            cur_c  = (t < 0.5) ? a.c : b.c;
            play_anim = (t < 0.5) ? a[$ "an"] : b[$ "an"];
            _ex = mt_pf_ex_at(a, b, t);
            _pm = (t < 0.5) ? a[$ "mt"] : b[$ "mt"];

            var cutoff = floor(self.mp_play) - 2;
            while (array_length(self.mp_buf) > 2 && self.mp_buf[0].i < cutoff) {
                array_delete(self.mp_buf, 0, 1);
            }
        }
        // What came with her packets plays when this figure's clock reaches it: her state, her sounds, effects, chips, trees, rain (AP-59)
        mt_pf_snap_step(self);
        try { mp_tool_sound_release(self); } catch (_er) { mp_prog_err("pf_release", _er); }
        var _wf = mp_wsc_follow(mp_wsc_on(), global.mp_wsc.si); // the players' wedding: she is the spouse (MpWeddingScene.gml)
        if _wf != undefined {
            moved = abs(_wf.x - ox) > 0.5 || abs(_wf.y - oy) > 0.5;
            self.x = _wf.x;
            self.y = _wf.y;
            self.z = 0;
            self.visible = true;
            cur_c = _wf.c;
            play_anim = _wf.pose ?? AnimationName.Idle; // her scene pose where a player figure has it (MpWeddingScene.gml mp_wsc_pose), else stand or walk
        } else if self.mp_pair != undefined && instance_exists(obj_ari) {
            if mp_wsc_on() { self.visible = false; return; } // the spouse is not on stage in this room
            // shared scene: walk beside the local player and copy its facing and pose
            var _po = mp_pair_offset(self);
            self.visible = _po != undefined;
            if _po == undefined { return; }
            var _of = mp_st_glide(self, _po);
            var px = obj_ari.x + _of[0];
            var py = obj_ari.y + _of[1];
            // a walk cue to her spot: a step a frame from where she stood (shortcut: straight line, no path around things)
            var _walk = _po[$ "pref"] == true && self.mp_pair_pref[$ "walk"] == true;
            if _walk { var _ws = mp_st_walk_step(ox, oy, px, py, MP_ST_WALK_SPD); px = _ws[0]; py = _ws[1]; }
            moved = abs(px - ox) > 0.5 || abs(py - oy) > 0.5; // against last frame, not the buffered real position (else Walk forever)
            self.x = px;
            self.y = py;
            self.z = obj_ari.z;
            var _an = obj_ari.par.base_animation();
            _gen = mp_st_generic_here();
            var _still = _an == AnimationName.Idle || _an == AnimationName.Sit;
            // walking to a cue spot or a station she looks where she goes; on a chair the chair's way; else the speaker while Ari stands or
            // sits, the table's facing, Ari's
            _walk = _walk || _of[0] != _po.x || _of[1] != _po.y;
            cur_c = (_walk && moved) ? mp_st_face_to(px - ox, py - oy) : _po[$ "f"];
            if cur_c == undefined && _gen && _still { try { cur_c = mp_st_speaker_face(self); } catch (_esp) { mp_prog_err("scene_face", _esp); } }
            cur_c = cur_c ?? mp_st_face_now(self.mp_pair_now, _an) ?? obj_ari.cardinal;
            play_anim = mp_st_gesture_now() ?? mp_st_pose(_po, _gen ? mp_st_anim_kept(_an) : _an);          // the cue's gesture on its line, else her pose (MpSceneTogether.gml)
            try {
                if _gen { mp_st_copy_ari(self); }
                mp_st_npc_face_due(self);
            } catch (_est) { mp_prog_err("scene_stage", _est); }
        } else {
            self.mp_pair_off = undefined;
            self.mp_pair_gl = undefined;
            self.mp_pair_ax = undefined;
            self.mp_pair_ay = undefined;
        }
        self.depth = mp_st_ghost_depth(get_instance_depth(self.y), (self.mp_pair == undefined) ? undefined : self.mp_ari_depth, instance_exists(obj_ari) && self.y > obj_ari.y, FIRE_SEAL_BLACK_OVERLAY_DEPTH);

        if instance_exists(obj_ari) {
            self.par_offset           = mt_pf_shake(self.mt_pf, obj_ari.default_par_offset); // hers, not ours: riding shifts it (mt_pf_mount_step), a shock shakes it
            self.default_par_offset   = obj_ari.default_par_offset;
            self.default_par_anim_spd = obj_ari.default_par_anim_spd;

            var ci = floor(cur_c);
            var card = Cardinal.East;
            if ci == 1 { card = Cardinal.North; }
            if ci == 2 { card = Cardinal.West;  }
            if ci == 3 { card = Cardinal.South; }
            if self.mp_kiss_pose { card = self.mp_kiss_card; } // a local Kissing state holds the pose
            if self.cardinal != card {
                self.cardinal = card;
                self.par.set_cardinal(card);
            }

            var rba = play_anim;
            if (rba == undefined) { rba = self.mp_remote_ba; }
            var is_move = (rba == -1
                        || rba == undefined
                        || rba == AnimationName.Idle
                        || rba == AnimationName.Walk
                        || rba == AnimationName.Run);
            var new_anim = is_move ? mt_pf_move_anim(rba, moved) : rba;
            if self.mp_kiss_pose { new_anim = AnimationName.Kiss; }
            // Her animation as her game runs it: frozen while she aims (par_anim_spd 0), a base animation held on its last frame, one set
            // again (a second bite) from the start. In a shared scene the ghost copies our figure, so it keeps our speed there.
            if _wf != undefined || self.mp_pair != undefined { _ex = undefined; }
            var _hold = _ex != undefined && _ex.h;
            var _hl   = _ex != undefined && _ex.e;
            var _rs   = (_ex == undefined) ? 0 : _ex.rs;
            if _hl != self.mt_fa_e {
                self.mt_fa_e = _hl;
                if _hl { self.par.set_base_hold_on_last_frame(); } else { self.par.set_base_loop(); }
            }
            if self.mp_current_animation != new_anim || _rs > self.mt_fa_rs {
                self.par.set_animation(new_anim);
                self.mp_current_animation = new_anim;
            }
            self.mt_fa_rs = _rs;
            self.par.animate((_wf != undefined || self.mp_pair != undefined) ? obj_ari.par_anim_spd : (_hold ? 0 : self.default_par_anim_spd));
            if self.mp_bob != undefined { // her bobber: the path's place, the sprite's own clock
                if self.mp_bob[2] != self.mt_fa_spr { self.mt_fa_spr = self.mp_bob[2]; self.mt_fa_age = 0; } else { self.mt_fa_age += 1; }
                self.mt_fa_pos = (_ex != undefined && _ex.bx != undefined) ? [_ex.bx, _ex.by] : undefined;
            } else { self.mt_fa_spr = undefined; self.mt_fa_pos = undefined; }
            try { mt_pf_mount_step(self, new_anim, _pm); } catch (_em) { mp_prog_err("pf_mount", _em); }
            var _bk = (self.mt_pf == undefined) ? undefined : self.mt_pf.bk;
            if !_gen && mt_pf_bark_due(self.mt_pf_bk, _bk) { try { self.bark_emitter.emit(_bk[0], _bk[1]); } catch (_eb) { mp_prog_err("pf_bark", _eb); } }
            self.mt_pf_bk = _bk;
            try { mt_pf_fire_step(self); } catch (_ef) { mp_prog_err("pf_fire", _ef); }
        }
    },
    step_end: function() {
        try { mt_pf_shadow_step(self); } catch (_es) { mp_prog_err("pf_shadow", _es); }
    },
    cleanup: function() {
        try { mt_pf_held_set(self, undefined); } catch (_eh) {} // the animal she carried (partner gone for good) stands where she was last seen, walks on
        if self.mt_pf_shadow != undefined { self.mt_pf_shadow.free(); self.mt_pf_shadow = undefined; }
        if self.mt_pf_mount != undefined { for (var _k = 0; _k < 4; _k++) { self.mt_pf_mount[_k].free(); } self.mt_pf_mount = undefined; }
    },
    draw: function() {

        if !instance_exists(obj_ari) { return; }
        self.mp_ari_depth = obj_ari.depth; // a vision raises Ari in its renderer's step_end, after every step: here it is this frame's

        if self.mp_render_broken || mt_pf_hidden(self.mt_pf) { return; }

        try {
            var ratio  = DISPLAY.asset_resize();
            var draw_x = floor((self.x + self.par_offset.x) * ratio) / ratio;
            var draw_y = floor((self.y + self.par_offset.y + self.z) * ratio) / ratio;
            if self.mp_use_offscreen {
                self.par.render_offscreen();
                self.par.draw(draw_x, draw_y);
                obj_ari.par.render_offscreen();
            } else {
                self.par.draw(draw_x, draw_y, self.depth);
            }
            self.mp_render_fails = 0;
            var _sfx = (self.mt_pf == undefined || self.mt_pf.st != PlayerState.Spell) ? undefined : mt_pf_spell_fx(self.mp_current_animation, self.mt_pf.sp);
            if _sfx != undefined { draw_sprite(_sfx, self.par.base_current_frame_index(), self.x, self.y + self.z); } // her cast glow (AriFsm.gml Spell)
            if self.mp_bob != undefined {
                // Own try: a sprite id from another build must not count toward switching the ghost off.
                try {
                    var _b = self.mp_bob;
                    var _bp = self.mt_fa_pos ?? _b; // an older partner sends no place on the path: the newest one we have
                    draw_sprite(_b[2], mt_pf_bob_frame(_b[2], self.mt_fa_age), _bp[0], _bp[1]);
                } catch (_eb) { self.mp_bob = undefined; }
            }
        } catch (_e) {
            // Back to the screen the way the game does it (Display.gml:43); surface_reset_target is a GameMaker name this
            // engine never uses, it was only vouched for by an installed copy of this very file.
            try { surface_set_target(SurfaceId.Screen); } catch (_e3) {}
            if self.mp_use_offscreen { try { obj_ari.par.render_offscreen(); } catch (_e2) {} }
            self.mp_render_fails += 1;
            if self.mp_render_fails == 1 {
                show_debug_message("[MT] ghost render failed: " + string(_e));
            }
            if self.mp_render_fails >= 10 {
                self.mp_render_broken = true;
                show_debug_message("[MT] ghost rendering disabled this session.");
            }
        }
    },
});
