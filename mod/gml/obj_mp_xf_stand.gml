// Shop stand (MpExtShops.gml): interact opens the Store named in .store (default: the table's "standard") that fiddle/stores.toml adds, or says why it is shut.
object_create("obj_mp_xf_stand", object_reserve("par_interactable"), {
    sprite_index: spr_town_signpost_spring,
    create: function() {
        event_inherit(ObjectEvent.Create);
        SHADOW_GRID.caster_create(self);
        self.register_interaction(InputId.Interact, "misc_local/shop", function() {
            obj_ari.face_dir(point_direction(obj_ari.x, obj_ari.y, self.x, self.y));
            obj_ari.set_idle_simple();
            mp_xl_visit(self[$ "store"] ?? mp_xl_default());
        });
        depth = get_instance_depth(y);
    },
});
