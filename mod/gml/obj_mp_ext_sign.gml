// Placeholder sign "Road to the extension" (MpExt.gml). Reads like a signpost; no new area yet.
object_create("obj_mp_ext_sign", object_reserve("par_interactable"), {
    sprite_index: spr_town_signpost_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.register_interaction(InputId.Interact, "misc_local/read", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            obj_ari.set_idle_simple();
            create_notification(ANCHOR.wrap_for_local("Placeholder sign: Road to the extension"));
        });
        depth = get_instance_depth(y);
    },
});
