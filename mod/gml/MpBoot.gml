#macro obj_mp_ghost object("obj_mp_ghost")
#macro MT_VERSION "1.0.0-beta17"  // same as manifest.json "version" (tools/package.sh checks); sent as "mver" with every state ("mv" is the marriage bond counter)

function __mt_runtime() {
    if (global[$ "__mt"] == undefined) {
        global.__mt = {
            registered:    undefined,
            hooks:         undefined,
            installed:     undefined,
            fc:            0,
            role:          "off",
            config:        undefined,
            config_loaded: false,
            host_ip:       "127.0.0.1",
            port:          7777,
            control_seq:   0,
            instance_id:   "",
            dir_cache:      undefined,
            dir_cache_id:   undefined,
            menu:          undefined,
            status_text:   undefined,
            status_prev_hb: undefined,
            status_stale:  0,
            status_fc:     0,
            status_data:   undefined,
            tflow:         undefined,
        };
    }
    return global.__mt;
}

function mt_register() {
    var _rt = __mt_runtime();
    if (_rt.registered != undefined) { return; }
    _rt.registered = true;
    mmapi_register(mt_frame);
}

function mt_install() {
    var _rt = __mt_runtime();
    if (_rt.installed != undefined) { return; }
    _rt.installed = true;
    mt_config_ensure_loaded();
    mt_write_control();
    mp_crash_register(); // emergency save on an unhandled error (MpCrashSave.gml)
}

function mt_frame() {
    var _rt = __mt_runtime();
    var _now_us = get_timer();
    var _dt_us  = _now_us - (_rt[$ "pf_last"] ?? _now_us); // frame time for the "pf" figures (mp_perf_due)
    _rt.pf_last = _now_us;
    var _t = _now_us; // the "f_*" job timers below show where a frame's own cost goes (mp_lab_prof)
    if (_rt[$ "prof"] != undefined) { mp_prof_add("frame_dt", _dt_us); }
    if (_rt[$ "clkp"] != undefined) { mp_lab_clk_frame(_rt.clkp, _dt_us); }
    if (global[$ "mp_lab_rec"] != undefined) { mp_lab_rec_frame(); }
    if (global[$ "mp_lab_arec"] != undefined) { mp_lab_arec_frame(); }
    try { mp_chan_pump(); } catch (_ce0) { show_debug_message("[MT] channel pump failed: " + string(_ce0)); } // the memory channel to the net part (MpChannel.gml): empty it every frame, also in Solo
    mp_job_done("f_chan", _t); _t = get_timer(); // its own figure: f_chests held it (AP-46)
    try { mt_sorter_tick(); } catch (_se) { show_debug_message("[MT] sorter tick failed: " + string(_se)); } // chest sorter, labels, search (MpSorter.gml): Solo too
    try { mt_h2_frame(); } catch (_h2e) { show_debug_message("[MT] house2 frame failed: " + string(_h2e)); } // AP-34 spike: her house door and decor keys (MpHouse2.gml), Solo too
    try { mp_chests_tick(); } catch (_ce) { show_debug_message("[MT] chests tick failed: " + string(_ce)); } // chests anywhere (MpChests.gml): Solo too, before the role check; an error must never stop the sync below
    mp_job_done("f_chests", _t); _t = get_timer();
    mp_update_tick(); // update popups (MpPresence.gml): Solo too, before the role check, self-throttled
    mp_qhold_tick(); // a held quest-area scene (MpIntro.gml) must end with role off or leaving, so before the role check
    mp_ext_tick(); // extension (MpExt.gml): figures and world day step, Solo too
    mp_extt_step(); // extension doors (MpExtDoors.gml), every frame, Solo too
    mp_exs_tick(); // extension story (MpExtStory.gml): registration, board, goals, scenes, donation boxes, Solo too
    mp_xl_tick(); // extension shop stands (MpExtShops.gml), Solo too
    mp_scene_due_tick(); // a due scene (MpIntro.gml) starts in solo play too, so before the role check
    try { mp_wsc_date_tick(); } catch (_we) { mp_prog_err("wedding_date", _we); } // the game's wedding day for the players' wedding, gone in solo play (MpWeddingScene.gml)
    try { mp_wsc_frame(); } catch (_we) { mp_prog_err("wedding_scene", _we); } // the players' wedding scene, also after a switch to Solo: its veto to the end
    try { mp_wpt_frame(); } catch (_we) { mp_prog_err("wedding_face", _we); } // the partner's own face in that scene and on its photo (MpWeddingPortrait.gml)
    mp_letter_purses_tick(); // a letter's purse pays once in a session (MpProgress.gml), so Solo restores it here
    mt_text_popup_tick(); // Esc on the Co-op tab's text boxes (MpMenu.gml), Solo too
    mt_fhn_tick(); // her figure on its way to the host, the host's journal save waiting for it (MpFarmhandNet.gml)
    try { mt_looks_tick(); } catch (_lke) { show_debug_message("[MT] looks tick failed: " + string(_lke)); } // own pictures (MpLooks.gml): body, unlock, stand-ins; Solo too
    mt_fh_tick(); // the figure file of the loaded save once the load is done, a New Game, a bad figure's leave, the retry (MpFarmhand.gml)
    mp_hook_solo_quests(); // Solo on a shared farm: turn-ins are noted for her (MpHooks.gml)
    mp_job_done("f_pre", _t); _t = get_timer();
    if (instance_exists(obj_ari)) { mt_restore_role(); mt_backup_due(); }
    mt_menu_redraw_tick();
    try { mp_pause_tick(); } catch (_pe) { show_debug_message("[MT] pause tick failed: " + string(_pe)); try { mp_pause_release(); } catch (_pe2) {} } // the host's Esc menu pauses her too (MpPause.gml); also with the role off, to give the flag back
    try { mp_still_tick(); } catch (_ste) { mp_still_fail(_ste); } // villagers and animals stand while a partner's menu holds the clock (MpPause.gml); before the role check: Solo holds nothing
    mp_world_fade_tick(); // also after a role switch to off: never leave the screen black
    mp_job_done("f_role", _t);
    try { mt_cl_frame(); } catch (_ce) { mp_prog_err("claims", _ce); } // claims end at the same edges, lists stay short (MpClaims.gml); before the role check: a switch to off is an edge
    mt_guest_off_tick(); // a guest save outside a join session (Solo, Host, version lock) goes to the title (MpTitle.gml)
    if (mt_role() == "off") { mp_wake_hold_free(); mp_npcname_safe(); mp_pet_clear(); mp_animal_pose_release(); mt_crit_release(); mt_crit_frame(); mt_mon_release(); mt_shot_clear(); mp_clk_hold(false); mp_npc_off(); mp_presence_off(); mp_mar_show_end(true); mp_mar_restore_tick(); return; } // Solo in the middle of a ceremony: give the screen back
    mp_tool_sound_install();
    mp_alive_tick(); // MpInvite.gml: keeps the relay's Steam up on the title screen (it let go after 90 s there)

    _rt.pf_fs = (_rt[$ "pf_fs"] ?? 0) + _dt_us;
    _rt.pf_fn = (_rt[$ "pf_fn"] ?? 0) + 1;
    _rt.pf_fm = max(_rt[$ "pf_fm"] ?? 0, _dt_us);
    if (_dt_us > MP_DIAG_LONG_US) { mp_diag_long(_dt_us, _rt[$ "pf_x"] ?? {}); } // a freeze of seconds is always reported (MpDiag.gml); Solo writes none (role-off return above)
    _rt.lab_fm = max(_rt[$ "lab_fm"] ?? 0, _dt_us); // longest frame since the lab last asked (mp_lab_session)
    _t = get_timer();
    try { mt_chat_tick(); } catch (_che) { show_debug_message("[MT] chat tick failed"); } // MpChat.gml: key T, waiting toasts; no exception text (it could quote a line)
    try { mt_emote_tick(); } catch (_eme) { mp_prog_err("emote", _eme); } // MpEmote.gml: key B, the emote picker
    try { mp_win_site_step(); } catch (_wse) { mp_prog_err("win_site", _wse); } // MpWindows.gml: a building site's window asks at the click
    mp_collide_tick(); // before mp_sample: the partner never gets the step that was undone
    mp_job_done("f_collide", _t); _t = get_timer();
    mp_sample();
    try { mt_pf_fx_scan(); } catch (_e) { mp_prog_err("pf_fx_scan", _e); } // her new animation effects and falling trees (MpPuppet.gml)
    mp_job_done("f_sample", _t); _t = get_timer();
    mp_bed_side_tick();
    mp_bed_wait_tick();
    mp_clock_guard_tick();
    mp_clock_due_tick(); // the partner's time that waited for a scene or conversation (MpDay.gml)
    mp_cook_hook_tick();
    mp_job_done("f_bed", _t); _t = get_timer();
    mp_nametag_tick();
    try { mp_st_say_tick(); } catch (_e) { mp_prog_err("scene_say", _e); } // her speech bubble in a shared scene (MpSceneTogether.gml)
    mp_npcname_safe(); // after the partner's tag: it wins when the mouse is on both
    mp_indicator_tick();
    mp_job_done("f_tags", _t);
    _rt.fc += 1;
    _t = get_timer();
    mp_npc_frame(); // villagers the same on both screens (MpNpc.gml), every frame
    try { mp_animal_pose_frame(); } catch (_e) { mp_animal_pose_release(); mp_prog_err("animal_pose", _e); } // livestock outside on the host's walk (MpMutations.gml), every frame
    mt_pf_held_park(); // after the poses: an animal in the partner's arms waits off screen, her figure draws it (MpPuppet.gml)
    try { mt_crit_frame(); } catch (_e) { mt_crit_release(); mp_prog_err("critters", _e); } // bugs and fish of the shared room (MpCritters.gml), every frame
    try { mt_mine_frame(); } catch (_e) { mt_mon_release(); mt_shot_clear(); mp_prog_err("mine", _e); } // ladder and monster copies of the shared mine floor (MpMine.gml)
    mp_job_done("f_npc", _t); _t = get_timer();
    if (global[$ "mp_lab_nrec"] != undefined) { mp_lab_npc_rec_frame(); } // lab villager record (MpLab.gml, set only by the debug agent)
    if (global[$ "mp_lab_hop"] != undefined) { mp_lab_npc_hop_frame(); } // lab room-change loop (MpLab.gml, set only by the debug agent)
    mp_intro_tick(); // scenes together (MpIntro.gml), every frame
    try { mt_wv_frame(); } catch (_e) { mp_prog_err("world_vis", _e); } // doors, grass and birds react to her figure (MpWorldVis.gml)
    mp_job_done("f_intro", _t);
    if (_rt.fc % mt_sync_interval() == 0) {
        var _t0 = get_timer();
        mp_progress_tick(); // MP_PROGRESS_HOOK
        mp_job_done("t_progress", _t0); _t = get_timer();
        mp_tick();
        mp_job_done("t_tick", _t); _t = get_timer();
        mp_world_tick();
        mp_chest_save_tick();
        mp_job_done("t_world", _t); _t = get_timer();
        mp_marriage_tick();
        mp_romance_tick(); // MpRomance.gml: migration, the joiner's yield, the other's spouse in the farmhouse
        try { mp_partner_kiss_tick(); } catch (_ke) { show_debug_message("[MT] kiss hold failed: " + string(_ke)); } // MpPartner.gml: the held kiss on both sides
        mp_job_done("t_marriage", _t);
        // cost of this tick in microseconds, for the lab (mp_lab_session reads and resets max/sum)
        var _us = get_timer() - _t0;
        _rt.tick_us     = _us;
        _rt.tick_us_max = max(_rt[$ "tick_us_max"] ?? 0, _us);
        _rt.tick_us_sum = (_rt[$ "tick_us_sum"] ?? 0) + _us;
        _rt.tick_n      = (_rt[$ "tick_n"] ?? 0) + 1;
        _rt.pf_ts       = (_rt[$ "pf_ts"] ?? 0) + _us; // the same cost, summed since the last pf figures (mp_perf_due)
        _rt.pf_tn       = (_rt[$ "pf_tn"] ?? 0) + 1;
        _rt.pf_tm       = max(_rt[$ "pf_tm"] ?? 0, _us);
        if (_rt[$ "prof"] != undefined) { mp_prof_add("tick", _us); mp_prof_tick(_us); } // the whole tick for mp_lab_prof: average, max, count and every value
    }
    // Phase 7, not 0: the status-file read must not land on a frame that also runs a tick (frames at multiples of the interval).
    var _chk = _rt.fc % MT_UNFOCUS_FRAMES == 7;
    var _tu  = _chk ? get_timer() : 0;
    mt_unfocus_tick(_chk);
    if (_chk) { mp_presence_poll(); mp_job_done("partner_up", _tu); } // the one read of the status file; mp_partner_connected uses its state
    mp_job_done("f_all", _now_us); // our whole share of this frame (from the first line; the game's own work is frame_dt minus this)
}

function mt_register_callbacks() {
    var _rt = __mt_runtime();
    if (_rt.hooks != undefined) { return; }
    _rt.hooks = true;

    mmapi_filter("local.missing", mt_local_missing);
    mmapi_override("object.interact", mp_bed_interact);
    mmapi_guard("furniture.place_guard", mp_chests_guard);
    mmapi_on("ui.menu_opened", mt_on_menu_opened);
    mmapi_on("ui.menu_closed", mt_on_menu_closed);
    // Instant sync (MpHooks.gml): they only mark an area dirty. Not in requires_hooks: an older MOMI lacks them, the polls stay as the net.
    mmapi_filter("npc.heart_points", mp_hook_npc_heart);  // Npc.gml add_heart_points top
    mmapi_on("npc.gift_received", mp_hook_npc_gift);      // par_NPC.gml receive_gift top
    mmapi_on("museum.donate_item", mp_hook_museum);       // Museum.gml donate_item_to_museum head
    mmapi_filter("animal.heart_points", mp_hook_animal_heart);       // Animal.gml add_heart_points top (feed, pet)
    mmapi_on("dialogue.conversation_finished", mp_hook_conversation); // ConversationDriver.finish_conversation end
    mmapi_filter("store.stock", mt_wr_store_stock);                   // Stores.gml create_store_stock: the joiner rolls with the host id (MpWorldRolls.gml)
    mmapi_filter("gossip.selections", mt_wr_gossip);                  // GossipMenu.gml get_gossip_selections: the same
    mmapi_filter("dialogue.line", mp_st_line_filter);                 // ConversationDriver.deliver_line: a line that names both (MpSceneTogether.gml)
    mmapi_filter("dialogue.line", mp_wsc_line_filter);                // the same: the partner's name and lines in the players' wedding (MpWeddingScene.gml)
    mmapi_filter("dialogue.speaker", mp_wsc_speaker);                 // T2 Speaker action: the stand-in spouse speaks as the partner (MpWeddingScene.gml)
    mmapi_filter("local.get", mp_wsc_title_filter);                   // the wedding photo's title names the partner (MpWeddingScene.gml)
    mmapi_guard("crafting.pay_component_costs", mp_hook_craft_guard); // Recipe.gml pay_component_costs top
    mmapi_guard("input.take_press", mp_hook_press);                   // par_interactable.gml attempt_interact, before it reads the callback
    mmapi_guard("items.use_guard", mp_hook_use_guard);                // use_item() top
    mmapi_filter("items.give", mt_give_filter);                       // Ari.gml give_item head: what a full bag drops stays hers (MpItems.gml)
    mmapi_filter("tool.targets", mp_hook_tool_targets);               // AriFsm.gml Tool state: charge and swing (S24a grid hooks)
    mmapi_guard("player.sword_swing_guard", mp_hook_sword);           // AriFsm.gml Sword state next_swing() top
    mmapi_filter("combat.tarball_grid", mp_hook_tarball);             // obj_damage_tarball.gml: a tar ball or bomb breaks grid objects (GM-W05)
    mmapi_on("resource.node_picked", mp_hook_node_picked);            // Pick.gml pick_node: a rock broken without a swing (Resonance, GM-W05)
    mmapi_on("spells.cast_done", mp_hook_spell);                     // Spells.gml cast_spell end (S24a grid hooks)
    mmapi_on("game.room_transition_pre", mp_hook_room_leave);         // Taxi.gml taxi_player, before the room changes (S24a)
    // The mine together (MpMine.gml, MpMineMon.gml)
    mmapi_on("dungeon.runner_created", mt_mine_on_runner);            // enter_dungeon.gml: the host's run, the joiner on his floor
    mmapi_on("dungeon.room_build_begin", mt_mine_on_build_begin);    // enter_dungeon.gml: her build makes no monsters on a shared floor
    mmapi_on("dungeon.floor_built", mt_mine_on_floor_built);          // enter_dungeon.gml on_dungeon_enter, after build_dungeon_room
    mmapi_guard("dungeon.ladder_spawn", mt_mine_ladder_spawn_guard);  // DungeonRunner.spawn_ladder: only the host rolls the ladder
    mmapi_guard("interact.ladder_down_action", mt_mine_ladder_down_guard); // par_ladder.gml: a ladder down needs both (rule mine_down)
    mmapi_filter("monster.spawn", mt_mon_spawn_filter);               // Monsters.gml spawn_monster: her floor's monsters come from his list
    mmapi_filter("combat.damage", mt_mon_damage_filter);              // obj_damage_receiver.gml: a hit on a copy goes to its owner
    mmapi_on("monster.death", mt_mon_on_death);                       // MonsterUtils.gml monster_death_poof: the owner says so
    mmapi_on("dungeon.treasure_chest", mt_mine_on_chest);             // Breakables.gml: a chest opened here opens at the partner too (her roll)
    mmapi_modsave_register(MT_MOD, mt_modsave_data, mt_modsave_load);
    mmapi_on("save.game_loaded", mt_legacy_on_game_loaded); // MpLegacy.gml
    mmapi_on("save.game_saving", mt_fh_on_saving);  // MpFarmhand.gml: the joiner's figure next to the host's save
    mmapi_on("save.game_loaded", mt_fh_on_loaded);
    mmapi_on("save.game_saving", mt_fhn_on_saving); // MpFarmhandNet.gml: which save her morning figure belongs to
    mmapi_on("save.game_loaded", mp_pet_feed_on_load);
    mmapi_on("save.game_saving", mp_pet_feed_on_save);
    mmapi_register(mt_install);
    mp_lab_register();
}

mmapi_mod_declare(MT_MOD, MT_VERSION);
mt_register();
mt_register_callbacks();
