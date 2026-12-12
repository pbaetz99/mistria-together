object_create("obj_mp_pet", object_reserve("par_interactable"), {
    sprite_index: undefined,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_pet_mask;
        self.mp_peer = "";
        self.mp_pose = undefined;
        self.mp_pet = new Pet();
        self.mp_look = "";
        self.mp_cosmetic = undefined;
        self.mp_pat_retry = 0;
        self.mp_was_pat = undefined;
        self.mp_bark = new BarkEmitter(self, 0, -22);
        self.register_interaction(InputId.SecondaryInteract, "misc_local/pet",
            function() { mp_pet_pat(self); },
            function() { return mp_pet_can_pat(self) && !mp_ghost_yields(self); });
        self.register_interaction(InputId.Interact, "misc_local/feed",
            function() { mp_pet_feed_offer(self); },
            function() { return mp_pet_can_feed(self) && !mp_ghost_yields(self); });
        image_speed = 0;
    },
    step: function() {
        var _p = self.mp_pose;
        if _p == undefined { return; }
        var _x = _p.x, _y = _p.y, _owner = undefined;
        if _p.h == true {
            _owner = mp_find_ghost(self.mp_peer);
            visible = instance_exists(_owner) && _owner.visible;
            if !visible { return; }
            _x = _owner.x + (_owner.cardinal == Cardinal.West ? -9 : 9);
            _y = _owner.y - 16 + _owner.z;
        } else {
            visible = true;
            if instance_exists(obj_pet) && obj_pet.visible { _x = mp_pet_apart(_x, _y, obj_pet.x, obj_pet.y); }
        }

        var _snap = point_distance(x, y, _x, _y) > 48 || _p.h == true;
        x = _snap ? _x : lerp(x, _x, 0.35);
        y = _snap ? _y : lerp(y, _y, 0.35);
        depth = _p.h == true ? _owner.depth - 1 : get_instance_depth(y);

        var _look = mp_sig_of([_p.v, _p[$ "c"], _p.an, _p.cd]);
        if self.mp_look != _look {
            self.mp_look = _look;
            var _pet = self.mp_pet;
            var _variants = PET_PROTOTYPE.variants.get(_p.v).sprites;
            _pet.variant = _p.v;
            _pet.animation = _variants.contains_key(_p.an) ? _p.an : "idle";
            _pet.cardinality = _p.cd;
            var _cosmetic = _p[$ "c"];
            _pet.cosmetic = is_string(_cosmetic) && PET_PROTOTYPE.cosmetics.contains_key(_cosmetic) ? _cosmetic : undefined;
            var _sprites = _pet.active_sprites();
            sprite_index = _sprites.base_sprite;
            self.mp_cosmetic = _sprites.base_cosmetic;
            image_xscale = _p.cd == Cardinal.West ? -1 : 1;
            if _sprites.lut != undefined {
                self.set_lut(_sprites.lut_texture, 0);
                self.set_draw_kind(DrawKind.Animal, _sprites.lut_uvs[0], _sprites.lut_uvs[1], real(_sprites.lut_index));
                image_alpha = 0;
            } else {
                draw_kind = DrawKind.Normal;
                image_alpha = 1;
            }
        }
        image_index = _p.f;
        self.mp_bark.on_step(0);
        if self.mp_was_pat == false && _p[$ "pat"] == true {
            self.mp_bark.emit(BarkId.Heart, BarkType.Thought);
            if SETTINGS.get("sound_animals") { TANGO.play(self.mp_pet.positive_react_tango_event_name(), x, y); }
        }
        self.mp_was_pat = _p[$ "pat"];
    },
    draw: function() {
        if sprite_index == undefined { return; }
        draw_self();
        if self.mp_cosmetic != undefined {
            draw_sprite_ext(self.mp_cosmetic, image_index, x, y, image_xscale, 1, 0, c_white, 1);
        }
    },
});
