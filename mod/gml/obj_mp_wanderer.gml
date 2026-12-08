// Placeholder figure "Wanderer" (MpExtFull.gml): a mod object, no NpcId. Position comes from the clock (mp_extf_pos); looks come from the own sprites (docs/ext-poc/FIGUREN-FORMAT.md).
object_create("obj_mp_wanderer", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        self.pts = mp_extf_points();
        sprite_index = mp_extf_sprite("walk", "east");
        image_speed = 1;
        var _sc = SHADOW_GRID.caster_create(self);
        _sc.animation = spr_npc_shadow;
        self.register_interaction(InputId.Interact, "misc_local/talk", function() { mp_extf_talk(self); }, function() { return ari_can_talk(); });
        self.register_interaction(InputId.Throw, "misc_local/give_item", function() { mp_extf_gift(); }, function() { return mp_extf_can_gift(); });
        depth = get_instance_depth(y);
    },
    step: function() {
        var _q = mp_extf_pos(self.pts), _x = global.mp_extf, _fc = _x[$ "face"];
        self.x = _q.x; self.y = _q.y;
        var _kind = "walk", _dir = "east", _xs = _q.dir;                               // walks east/west along the path; west = east mirrored
        if _x[$ "in_talk"] { _kind = "idle"; _dir = "south"; _xs = 1; }                // stands and faces the player while talking
        if _fc != undefined { _kind = _fc.kind; _dir = _fc.dir; _xs = (_fc.dir == "west") ? -1 : 1; if _dir == "west" { _dir = "east"; } } // lab: forced pose
        var _s = mp_extf_sprite(_kind, _dir);
        if sprite_index != _s { sprite_index = _s; }
        image_xscale = _xs;
        _x.cur = _kind + "_" + _dir + " x" + string(_xs);
        depth = get_instance_depth(y);
    },
});
