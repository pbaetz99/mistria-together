// Placeholder shop stand (MpExtFull.gml): interact opens the Store "mt_xf_stand" that fiddle/stores.toml adds.
object_create("obj_mp_xf_stand", object_reserve("par_interactable"), {
    sprite_index: spr_town_signpost_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.register_interaction(InputId.Interact, "misc_local/shop", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            obj_ari.set_idle_simple();
            mp_xf_shop_open();
        });
        depth = get_instance_depth(y);
    },
});
