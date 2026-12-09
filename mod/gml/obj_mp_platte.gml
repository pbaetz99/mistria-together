// Pressure plate at the village well (MpExtStory.gml): only shows a sprite; MpExtStory.gml tells it whether somebody stands on it.
object_create("obj_mp_platte", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        z = 0;
        self.idx = 0;
        depth = get_instance_depth(y) + 100; // flat on the ground: behind the players
    },
});
