// Placeholder figure "Wanderer" (MpExtFull.gml): a mod object, no NpcId. Position comes from the clock (mp_extf_pos).
object_create("obj_mp_wanderer", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        self.pts = mp_extf_points();
        var _s = -1;
        try { _s = string_to_asset("spr_mt_wanderer"); } catch (_e) { _s = -1; } // throws while MOMI does not install the custom PNG (see report)
        global.mp_extf.sprite = _s;
        if _s == undefined || _s == -1 { _s = string_to_asset("spr_npc_seridia_priestess_idle_south"); }
        if _s != undefined && _s != -1 { sprite_index = _s; image_speed = 1; }
        var _sc = SHADOW_GRID.caster_create(self);
        _sc.animation = spr_npc_shadow;
        self.register_interaction(InputId.Interact, "misc_local/talk", function() { mp_extf_talk(self); }, function() { return ari_can_talk(); });
        self.register_interaction(InputId.Throw, "misc_local/give_item", function() { mp_extf_gift(); }, function() { return mp_extf_can_gift(); });
        depth = get_instance_depth(y);
    },
    step: function() {
        var _q = mp_extf_pos(self.pts);
        self.x = _q.x; self.y = _q.y;
        image_xscale = _q.dir;
        depth = get_instance_depth(y);
    },
});
