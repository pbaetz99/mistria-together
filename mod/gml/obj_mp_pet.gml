object_create("obj_mp_pet", object_reserve("par_interactable"), {
    sprite_index: undefined,
    create: function() {
        event_inherit(ObjectEvent.Create);
        mask_index = spr_pet_mask;
        self.mp_peer = "";
        self.mp_pose = undefined;
        self.mp_smp = [];  // her pet's packets as samples (MpPet.gml mp_pet_note)
        self.mp_hold = 0;
        self.mp_still = false; // it stands: a menu pauses its owner's game (MpPause.gml mp_still_legs)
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
        image_speed = 1; // its sprite runs on the local clock (MpPet.gml mp_pet_frame)
        self.mp_sprites = undefined;
        // The player's step calls this for every interactable in reach (obj_ari.gml:1790). The parent's version resets the draw kind to
        // Normal, so the pet lost its colour table (the variant's colour) whenever she stood next to it: paint the way par_animal does.
        function step_highlight() {
            var _lit = self.highlighter.update() && MIST.running == false;
            self.mp_paint(_lit);
            return _lit;
        }
        function mp_paint(_lit) {
            var _s = self.mp_sprites;
            if _s == undefined { return; }
            var _k = mp_pet_paint(_s.lut != undefined, _lit, self.highlighter.strength);
            if _k.animal {
                self.set_lut(_s.lut_texture, 0);
                self.set_draw_kind(DrawKind.Animal, _s.lut_uvs[0], _s.lut_uvs[1], real(_s.lut_index));
            } else {
                self.draw_kind = _k.lit ? DrawKind.Overlay : DrawKind.Normal;
            }
            self.image_blend = _k.lit ? self.highlighter.color : c_white;
            self.image_alpha = _k.alpha;
        }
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

        var _an = _p.an, _cd = _p.cd, _fp = _p.f, _mv = false;
        if _p.h == true {
            x = _x; y = _y;
            depth = _owner.depth - 1;
        } else {
            var _pl = mp_npc_sample_play(self.mp_smp, current_time() - MP_PET_PLAYBACK_MS); // a walk between her packets, not a chase of the newest
            _an = _pl.an; _cd = _pl.c; _fp = _pl.ti;
            _mv = _pl.x != _p.x || _pl.y != _p.y; // still on its way to the newest packet
            x = _pl.x; y = _pl.y;
            if instance_exists(obj_pet) && obj_pet.visible { x = mp_pet_apart(x, y, obj_pet.x, obj_pet.y); }
            depth = get_instance_depth(y);
        }

        var _look = mp_sig_of([_p.v, _p[$ "c"], _an, _cd]);
        if self.mp_look != _look {
            self.mp_look = _look;
            var _pet = self.mp_pet;
            var _variants = PET_PROTOTYPE.variants.get(_p.v).sprites;
            _pet.variant = _p.v;
            _pet.animation = _variants.contains_key(_an) ? _an : "idle";
            _pet.cardinality = _cd;
            var _cosmetic = _p[$ "c"];
            _pet.cosmetic = is_string(_cosmetic) && PET_PROTOTYPE.cosmetics.contains_key(_cosmetic) ? _cosmetic : undefined;
            var _sprites = _pet.active_sprites();
            sprite_index = _sprites.base_sprite;
            self.mp_cosmetic = _sprites.base_cosmetic;
            image_xscale = _cd == Cardinal.West ? -1 : 1;
            image_index = _fp;
            self.mp_sprites = _sprites;
            self.mp_paint(self.highlighter.highlight_this_frame);
        }
        self.mp_still = mp_still_legs(self.mp_still, _mv, mp_pause_partner_menu(global.mp_partner));
        if sprite_index != undefined {
            var _fr = mp_pet_frame(image_index, sprite_get_number(sprite_index), _fp, _p.f, self.mp_still ? MP_PET_HOLD : self.mp_hold);
            image_speed = _fr.run ? 1 : 0;
            if _fr.set != undefined { image_index = _fr.set; }
        }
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
