// AP-59 world-6: the picture of a stack the partner picked up, flying from where it lay to her hands (MpWorldVis.gml mt_wv_ipk_fly).
// Not an obj_item: nothing here can be collected, saved, scanned or sent. It lives about a third of a second.
object_create("obj_mt_item_fly", undefined, {
    sprite_index: undefined,
    create: function() {
        self.mt_c = 0;
    },
    step: function() {
        self.mt_c += 1;
        if (self.mt_c > MT_WV_FLY_FRAMES) { instance_destroy(); return; }
        var _g = mt_wv_ghost();
        if (_g != undefined) {
            x = lerp(x, _g.x, 0.3);
            y = lerp(y, _g.y - 10, 0.3);
        }
        image_xscale = max(1 - self.mt_c / MT_WV_FLY_FRAMES, 0.1);
        image_yscale = image_xscale;
    },
});
