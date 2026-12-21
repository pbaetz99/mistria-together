// An invisible spot at the door inside her house (MpHouse2.gml mt_h2_spot_step): Interact moves her out of the house or back in.
object_create("obj_mt_h2_out", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        visible = false;
        self.interactable_mode = InteractableMode.Circle;
        self.circle_size = fiddle_get("interaction/npcs").circle_size;
        self.register_interaction(InputId.Interact, "misc_local/mt_h2_out", function() { mt_h2_ask(); }, function() { return ari_can_talk() && mt_h2_out() == 0; });
        self.register_interaction(InputId.Interact, "misc_local/mt_h2_in", function() { mt_h2_ask(); }, function() { return ari_can_talk() && mt_h2_out() != 0; });
        depth = get_instance_depth(y);
    },
});
