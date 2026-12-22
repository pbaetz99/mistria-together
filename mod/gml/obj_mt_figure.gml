// Generic figure of the kit (MpExtFigures.gml): a mod object without NpcId. Which figure it is comes from `fid`, set right after creation;
// position and looks follow the table and the clock in every step (docs/ext-poc/FIGUREN-FORMAT.md for the sprite format).
object_create("obj_mt_figure", object_reserve("par_interactable"), {
    sprite_index: spr_npc_mask,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_npc_mask;
        z = 0;
        self.interactable_mode = InteractableMode.Circle;                  // like vanilla villagers: a circle around the figure, not the small foot mask
        self.circle_size = fiddle_get("interaction/npcs").circle_size;
        image_speed = 1;
        self.fid = "";
        var _sc = SHADOW_GRID.caster_create(self);
        _sc.animation = spr_npc_shadow;
        self.register_interaction(InputId.Interact, "misc_local/talk", function() { mp_exfg_talk(self.fid, self); }, function() { return ari_can_talk(); });
        self.register_interaction(InputId.Throw, "misc_local/give_item", function() { mp_exfg_gift(self.fid, self); }, function() { return mp_exfg_can_gift(self.fid); });
        depth = get_instance_depth(y);
    },
    step: function() {
        try {
            var _f = mp_exfg_fig(self.fid);
            if _f == undefined { return; }
            var _s = mp_exfg_state(_f, mp_exfg_now()), _x = global.mp_exfg;
            if _s.hidden { return; }   // gone (inside, or in another location): the spawn step takes the instance away
            self.x = _s.x; self.y = _s.y;
            var _kind = _s.moving ? "walk" : "idle", _dir = _s.dir;
            if _x.talk != undefined && _x.talk.fid == self.fid { _kind = "idle"; _dir = "south"; } // stands and faces the player while talking
            var _xs = (_dir == "west") ? -1 : 1;
            if _dir == "west" { _dir = "east"; }                                                      // west = east mirrored
            var _sp = mp_exfg_sprite(_f, _kind, _dir);
            if sprite_index != _sp { sprite_index = _sp; }
            image_xscale = _xs;
            depth = get_instance_depth(y);
        } catch (_e) { mp_exfg_off(self.fid, _e); }   // an unusable table row: this figure is switched off, no error every frame
    },
});
