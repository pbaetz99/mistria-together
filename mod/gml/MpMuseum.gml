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
