// Museum set rewards for the partner (W11). The player who donates the last piece of a set gets the rewards from the game
// (donate_item_to_museum, handle_donation_ui_for_results). The partner only gets the registration (p_mu); this hands her the
// same rewards from the set her own registration just completed. Renown is a shared number and is not touched here.

// Rewards of every set the item (already registered) completed: { wing, set, rewards } per set. Same count the game uses
// (Museum.gml donate_item_to_museum): the n-th completed set of a wing pays reward n.
function mp_museum_set_rewards(_item) {
    var _out = [];
    for (var _w = 0; _w < MuseumWing.LEN; _w++) {
        var _wing = MUSEUM_DATA.data[_w];
        var _keys = _wing.sets.keys();
        var _done = 0;
        var _mine = [];
        for (var _j = 0; _j < array_length(_keys); _j++) {
            var _size = museum_set_size(_w, _keys[_j]);
            if (_size == 0 || museum_set_progress(_w, _keys[_j]) != _size) { continue; }
            _done++;
            if (array_contains(_wing.sets.get(_keys[_j]).items, _item)) { array_push(_mine, _keys[_j]); }
        }
        // the item sits in one set; _done counts the wing's complete sets including it
        if (array_length(_mine) > 0 && _done >= 1 && _done <= _wing.rewards.count()) {
            array_push(_out, { wing: _w, set: _wing.sets.get(_mine[0]), rewards: _wing.rewards.get(_done - 1).entries });
        }
    }
    return _out;
}

// Hand out the rewards to this player. Returns how many stacks she got.
function mp_museum_grant(_item) {
    var _got = 0;
    var _sets = mp_museum_set_rewards(_item);
    for (var _s = 0; _s < array_length(_sets); _s++) {
        var _list = _sets[_s].rewards;
        for (var _r = 0; _r < _list.count(); _r++) {
            var _its = consume_reward(_list.get(_r));
            for (var _i = 0; _i < _its.count(); _i++) {
                var _snap = mp_ql_snap();
                ARI.give_item(_its.get(_i), 1, true, false);
                mp_ql_mark(_snap); // what a full bag drops stays hers
                _got++;
            }
        }
    }
    return _got;
}

// Joiner: both donated the same new piece before they heard of each other. The host's counts; hers comes back and its renown goes. Her list of the day
// tells that she donated it herself (only the game's own donation writes it, Museum.gml). A set reward stays, each player has it once.
// shortcut: once her night has paid the list out nothing is taken back.
function mp_museum_both(_item, _copy = false) {
    var _pe = ARI.pending_renown_entries;
    for (var _i = _pe.count() - 1; _i >= 0; _i--) {
        var _e = _pe.get(_i);
        if (_e.type != RenownEntryType.MuseumDonation || _e.item_id != _item) { continue; }
        _pe.remove(_i);
        if (_copy) { mp_chest_give(_item, 1, true); } else { ARI.give_item(_item, 1, false, false); }
        show_debug_message("[MT] museum: both donated " + item_id_to_string(_item) + ", the host's counts, hers is back");
        return;
    }
}

// The same after a cut (mp_owed_copy, on the new ground): the copy has a piece whose donation by her he had not heard of, so it is his.
// A piece of hers the copy has not got is still on its way to him in her list. The copy set his list as her base (mp_progress_snapshot_apply), so her
// look would tell it a second time, and a second copy close behind, with the piece from her first word, would take that for his own donation.
function mp_museum_copy(_snap) {
    var _q = global.mp_ev_queue, _m = _snap.progress.museum, _base = mp_progress_state().museum;
    for (var _i = 0; _i < array_length(_q); _i++) {
        if (_q[_i].k != "p_mu" || _q[_i].s <= _snap.joiner_ack) { continue; }
        if (array_contains(_m, _q[_i].i)) { mp_museum_both(_q[_i].i, true); }
        else if (_base != undefined) { _base[_q[_i].i] = true; }
    }
}
