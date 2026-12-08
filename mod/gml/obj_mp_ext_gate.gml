// Gate to the extension area (MpExt.gml): a vanilla sprite that reads as a passage, with a prompt like a door.
object_create("obj_mp_ext_gate", object_reserve("par_interactable"), {
    sprite_index: spr_decor_moon_gate_v1_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.register_interaction(InputId.Interact, "misc_local/mt_ext_enter", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            mp_ext_gate_use();
        });
        depth = get_instance_depth(y);
    },
});
