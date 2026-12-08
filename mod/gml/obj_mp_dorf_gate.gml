// Gate of the example village (MpExtDorf.gml): planks while the road is closed, a moon gate once Adeline opened it.
object_create("obj_mp_dorf_gate", object_reserve("par_interactable"), {
    sprite_index: spr_decor_moon_gate_v1_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.register_interaction(InputId.Interact, "misc_local/mt_s1_gate_use", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            mp_extd_gate_use();
        });
        depth = get_instance_depth(y);
    },
});
