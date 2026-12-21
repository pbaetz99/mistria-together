// AP-59: a flame of the partner's dragon's breath on this screen (MpPuppet.gml mt_pf_fire_step). Moves like obj_fire_breath.gml and ends with its
// animation, but is only a picture: no hit area, no burning, no shadow.
object_create("obj_mt_flame", undefined, {
    sprite_index: spr_fx_dragons_breath,
    create: function() {
        self.mt_owner = undefined;
        self.mt_xo = 0;
        self.mt_yo = 0;
        self.mt_mx = 0;
        self.mt_my = 0;
    },
    step: function() {
        self.mt_xo += self.mt_mx;
        self.mt_yo += self.mt_my;
        if (self.mt_owner != undefined && instance_exists(self.mt_owner)) {
            x = self.mt_owner.x + self.mt_xo;
            y = self.mt_owner.y + self.mt_yo;
        } else {
            x += self.mt_mx;
            y += self.mt_my;
        }
        depth = get_instance_depth(y + 10);
    },
    animation_end: function() {
        instance_destroy();
    },
});
