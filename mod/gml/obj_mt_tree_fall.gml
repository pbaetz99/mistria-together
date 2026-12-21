// AP-21: the partner's tree falling on this screen (MpPuppet.gml mt_pf_tree_make). Drawn like obj_falling_tree.gml, but it drops no
// wood and gives no essence (those are hers) and it ends when the game's one turns see-through.
object_create("obj_mt_tree_fall", undefined, {
    sprite_index: undefined,
    create: function() {
        self.mt_proto = undefined;
        self.mt_variant = 0;
        self.mt_stage = 2;
        self.mt_dir = 1;
        self.mt_c = 0;
        self.mt_bounced = false;
    },
    step: function() {
        self.mt_c += 1 / 110;
        if (self.mt_c >= MT_PF_TREE_END) { instance_destroy(); return; }
        var _p = mt_pf_tree_pose(self.mt_c, self.mt_dir);
        image_angle = _p[0];
        x += _p[1];
        image_alpha = _p[2];
        if (!self.mt_bounced && abs(_p[0]) >= 89.5) {
            self.mt_bounced = true;
            if (self.mt_proto != undefined) { create_tree_debris_raw(self.mt_proto, self.mt_variant, self.mt_stage, x, y, depth); }
        }
    },
});
