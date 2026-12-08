// Scenery of the broken road (MpExtRoad.gml): a mod object that only shows a sprite of the game. Blocking is done by mp_extr_collide.
object_create("obj_mp_roadblock", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        z = 0;
        depth = get_instance_depth(y);
    },
});
