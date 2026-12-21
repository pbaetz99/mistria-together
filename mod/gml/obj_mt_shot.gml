// AP-18: a copy of the partner's shot in the shared mine (MpMineShot.gml mt_shot_read): her rows move it, it hurts nothing. Without a
// sprite and with mt_life it is the anchor a hit from the other side is pushed away from (mt_shot_anchor).
object_create("obj_mt_shot", undefined, {
    sprite_index: undefined,
    create: function() {
        self.mt_life = undefined;
        self.mt_kind = -1;
        self.mt_tx = x;
        self.mt_ty = y;
        self.mt_vx = 0;
        self.mt_vy = 0;
        self.mt_n = 0;
        self.mt_ta = undefined; // alpha the owner's shot has (a patch fades, a spirit shot fades in)
        image_speed = 0;
    },
    step: function() {
        if (self.mt_ta != undefined) { image_alpha = lerp(image_alpha, self.mt_ta, MT_SHOT_FADE); }
        if (self.mt_life == undefined || game_paused()) { return; } // its hit waits out a pause too (the receiver drain stops)
        self.mt_life -= 1;
        if (self.mt_life <= 0) { instance_destroy(); }
    },
});
