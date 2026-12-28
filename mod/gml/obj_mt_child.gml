// A child at the farmhouse cradle (MpChildren.gml mt_kids_spawn_step): the farm's children and the partner's villager children,
// which the game does not draw here. Placed beside the cradle, it stands still; Interact shows its name and age.
// AP-41: from toddler on a small player body (par, MpKidsLive.gml) that walks; babies keep the picture (sprite_index).
object_create("obj_mt_child", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        self.interactable_mode = InteractableMode.Circle; // like obj_mt_figure: a circle around it, not the small foot mask
        self.circle_size = fiddle_get("interaction/npcs").circle_size;
        self.kid = { k: "" };
        self.par = undefined;     // AP-41 the body (mt_kl_par_sync), undefined: the picture
        self.kl_key = undefined;
        self.kl_an = AnimationName.Idle;
        self.kl_c = 3;            // facing as the path's "c": south
        self.kl_path = [];
        self.kl_t = 0;
        self.kl_busy = 0;         // frames of a held animation (mt_kl_busy)
        self.kl_busy_an = AnimationName.Idle;
        self.kf = undefined;      // what it walks to pick up (MpKidsFind.gml)
        self.kf_t = 0;
        self.kt = undefined;      // the target of its task (MpKidsTask.gml)
        self.kt_a = undefined;    // the chore that target belongs to (the row may change on the way)
        self.kt_t = 0;
        self.kt_skip = {};        // targets it could not reach today
        self.kt_miss = 0;         // looks in a row that found nothing (the wait grows with it)
        self.register_interaction(InputId.Interact, "misc_local/talk", function() { mt_kids_greet(self.kid); }, function() { return ari_can_talk() && !mt_rule_kids_grow(); });
        // AP-41 care (MpKidsCare.gml): play (and hear how it is), hug, food or a gift from the hand
        self.bark_emitter = new BarkEmitter(self, 0, -24);
        self.register_interaction(InputId.Interact, "misc_local/mt_kid_play", function() { mt_kids_greet(self.kid); mt_kc_do(self, "play"); },
            function() { return ari_can_talk() && mt_rule_kids_grow(); });
        self.register_interaction(InputId.SecondaryInteract, "misc_local/mt_kid_hug", function() { mt_kc_do(self, "hug"); },
            function() { return ari_can_talk() && mt_rule_kids_grow() && !mt_kw_can(self); }, false);
        // once hugged today the same button changes the clothes (MpKidsWear.gml); a baby or a child without a body only hugs
        self.register_interaction(InputId.SecondaryInteract, "misc_local/mt_kid_wear", function() { mt_kw_open(self); },
            function() { return ari_can_talk() && mt_rule_kids_grow() && mt_kw_can(self); });
        self.register_interaction(InputId.Throw, "misc_local/feed", function() { mt_kc_do(self, "give"); },
            function() { var _i = ARI.held_item(); return ari_can_talk() && mt_rule_kids_grow() && _i != undefined && _i.prototype.edible; });
        self.register_interaction(InputId.Throw, "misc_local/give_item", function() { mt_kc_do(self, "give"); },
            function() { var _i = ARI.held_item(); return ari_can_talk() && mt_rule_kids_grow() && _i != undefined && !_i.prototype.edible && _i.prototype.giftable; });
        self.register_interaction(InputId.Throw, "misc_local/mt_kid_come", function() { mt_kc_do(self, "order"); },
            function() { return ari_can_talk() && mt_kl_can_order(self.kid) && mt_kl_order_kind(self.kid) == "come"; });
        self.register_interaction(InputId.Throw, "misc_local/mt_kid_stay", function() { mt_kc_do(self, "order"); },
            function() { return ari_can_talk() && mt_kl_can_order(self.kid) && mt_kl_order_kind(self.kid) == "stay"; });
        depth = get_instance_depth(y);
    },
    step: function() {
        self.bark_emitter.on_step(self.z);
        if self.par != undefined && !non_cutscene_pause() && !mp_pause_still() { try { mt_kl_step(self); } catch (_e) { show_debug_message("[MT] child step failed: " + string(_e)); self.par = undefined; } }
    },
    draw: function() {
        if self.par == undefined || !instance_exists(obj_ari) { draw_self(); return; }
        try { // as obj_mp_ghost.gml draws the partner; the offset scaled so the feet stay on the spot
            var _sc = self.par.scale, _r = DISPLAY.asset_resize(), _off = obj_ari.default_par_offset;
            var _dx = floor((self.x + _off.x * _sc) * _r) / _r, _dy = floor((self.y + (_off.y + self.z) * _sc) * _r) / _r;
            if self.par[$ "render_offscreen"] != undefined {
                self.par.render_offscreen();
                self.par.draw(_dx, _dy);
                obj_ari.par.render_offscreen();
            } else {
                self.par.draw(_dx, _dy, self.depth);
            }
            mt_kf_draw_carry(self, _sc);
        } catch (_e) {
            try { surface_set_target(SurfaceId.Screen); } catch (_e3) {}
            try { obj_ari.par.render_offscreen(); } catch (_e2) {}
            show_debug_message("[MT] child render failed: " + string(_e));
            self.par = undefined; // the picture from now on
        }
    },
});
