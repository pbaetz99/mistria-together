// A door with a body (MpExtTueren.gml, kit table mt_ext/tueren): planks or a gate you can talk to while it is shut, a gate once it is open. .door is its table key.
object_create("obj_mp_tuer", object_reserve("par_interactable"), {
    sprite_index: spr_decor_moon_gate_v1_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.door = "";
        self.register_interaction(InputId.Interact, "misc_local/mt_ext_door", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            mp_extd_use(self.door);
        });
        depth = get_instance_depth(y);
    },
});
