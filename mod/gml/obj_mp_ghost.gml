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
        self.mp_last_att          = -1;
        self.mp_held_key          = "";
        self.mp_bob               = undefined;  // partner's fishing bobber [x, y, sprite] (mp_update_ghost)
        self.mp_remote_ba         = -1;
        self.mp_pair              = undefined;  // x offset beside the local player in a shared scene
        self.mp_pair_off          = undefined;  // spot picked from it, { x, y } from the local player (mp_pair_offset)
        self.mp_pair_ax           = undefined;  // local player at the last check
        self.mp_pair_ay           = undefined;
        self.mp_pair_n            = 0;
        self.mp_last_evseq        = undefined;
        self.mp_render_broken     = false;
        self.mp_render_fails      = 0;
        self.mp_use_offscreen     = (self.par[$ "render_offscreen"] != undefined);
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

            var cutoff = floor(self.mp_play) - 2;
            while (array_length(self.mp_buf) > 2 && self.mp_buf[0].i < cutoff) {
                array_delete(self.mp_buf, 0, 1);
            }
        }
        if self.mp_pair != undefined && instance_exists(obj_ari) {
            // shared scene: walk beside the local player and copy its facing and pose
            var _po = mp_pair_offset(self);
            self.visible = _po != undefined;
            if _po == undefined { return; }
            var px = obj_ari.x + _po.x;
            var py = obj_ari.y + _po.y;
            moved = abs(px - ox) > 0.5 || abs(py - oy) > 0.5; // against last frame, not the buffered real position (else Walk forever)
            self.x = px;
            self.y = py;
            self.z = obj_ari.z;
            cur_c = obj_ari.cardinal;
            play_anim = obj_ari.par.base_animation();
        } else {
            self.mp_pair_off = undefined;
            self.mp_pair_ax = undefined;
            self.mp_pair_ay = undefined;
        }
        self.depth = get_instance_depth(self.y);

        if instance_exists(obj_ari) {
            self.par_offset           = obj_ari.par_offset;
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
            var new_anim = is_move
                ? (moved ? AnimationName.Walk : AnimationName.Idle)
                : rba;
            if self.mp_kiss_pose { new_anim = AnimationName.Kiss; }
            if self.mp_current_animation != new_anim {
                self.par.set_animation(new_anim);
                self.mp_current_animation = new_anim;
            }
            self.par.animate(obj_ari.par_anim_spd);
        }
    },
    draw: function() {

        if !instance_exists(obj_ari) { return; }

        if self.mp_render_broken { return; }

        try {
            var ratio  = DISPLAY.asset_resize();
            var draw_x = floor((self.x + obj_ari.par_offset.x) * ratio) / ratio;
            var draw_y = floor((self.y + obj_ari.par_offset.y + self.z) * ratio) / ratio;
            if self.mp_use_offscreen {
                self.par.render_offscreen();
                self.par.draw(draw_x, draw_y);
                obj_ari.par.render_offscreen();
            } else {
                self.par.draw(draw_x, draw_y, self.depth);
            }
            self.mp_render_fails = 0;
            if self.mp_bob != undefined {
                // Own try: a sprite id from another build must not count toward switching the ghost off.
                try {
                    var _b = self.mp_bob;
                    draw_sprite(_b[2], (current_time() div 100) mod max(1, sprite_get_number(_b[2])), _b[0], _b[1]);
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
