// Pressure plate of a goal of art "platten" (MpExtStory.gml): only shows a sprite; MpExtStory.gml tells it whether somebody stands on it.
object_create("obj_mp_platte", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        z = 0;
        self.idx = 0;
        self.goal = "";   // the key of the goal in story.toml that made it
        depth = get_instance_depth(y) + 100; // flat on the ground: behind the players
    },
});
