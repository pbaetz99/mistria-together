// Placeholder foreman at the landslide of the example village (MpExtDorf.gml): stands still, talks, takes the repair in.
object_create("obj_mp_foreman", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        sprite_index = mp_extd_foreman_sprite();
        var _sc = SHADOW_GRID.caster_create(self);
        _sc.animation = spr_npc_shadow;
        self.register_interaction(InputId.Interact, "misc_local/talk", function() { mp_extd_talk(self); }, function() { return ari_can_talk(); });
        depth = get_instance_depth(y);
    },
});
