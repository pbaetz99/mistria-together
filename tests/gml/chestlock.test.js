// Offline tests of the chest lock in mod/gml/MpChests.gml: a chest or shipping bin the partner has open does not open here
// (user 12.12.2026: items vanished when both had the same chest open), both at once: the host keeps it.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpChests.gml');
const TURN_IN_BOX = 77;
const chest = { object_id: 5, top_left_x: 12, top_left_y: 9, prototype: { interaction_chest: { shipping_bin: false } } };
const bin   = { object_id: 6, top_left_x: 40, top_left_y: 3, prototype: { interaction_chest: { shipping_bin: true } } };

function glue(over = {}) {
    const st = {
        toasts: [], closed: 0,
        ObjectId: { TurnInBox: TURN_IN_BOX },
        Menu: { Storage: 1, InfoToasts: 2 },
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined,
        global: { mp_partner: undefined },
        menu: undefined,
        role: 'join',
        mt_role: () => st.role,
        mp_is_host: () => st.role === 'host',
        mt_tr: (k, a) => k + ':' + a.join(','),
        mt_partner_name_start: () => 'Mo',
        create_notification: (t) => { st.toasts.push(t); },
        ...over,
    };
    st.ANCHOR = {
        get_menu: (k) => k === 1 ? st.menu : k === 2 ? {} : undefined,
        wrap_for_local: (t) => t,
    };
    const g = load(FILE, st, ['mp_chest_lock_key', 'mp_chest_lock_held', 'mp_chest_lock_yields', 'mp_chest_lock_mine',
        'mp_chest_lock_toast', 'mp_chest_lock_refuse', 'mp_chest_lock_tick']);
    return { g, st };
}
const storage = (st, node) => ({ node, close_requested: false, close() { this.close_requested = true; st.closed++; } });

test('a chest and the shipping bin get a key from room and cell, the turn-in box and other things none', () => {
    const { g } = glue();
    assert.equal(g.mp_chest_lock_key(3, -1, chest), '3:-1:12:9');
    assert.equal(g.mp_chest_lock_key(3, 2, bin), '3:2:40:3');
    assert.equal(g.mp_chest_lock_key(3, -1, { ...chest, object_id: TURN_IN_BOX }), '');
    assert.equal(g.mp_chest_lock_key(3, -1, { object_id: 9, prototype: {} }), '');
    assert.equal(g.mp_chest_lock_key(3, -1, undefined), '');
});

test('the partner\'s open chest does not open here and the hint names her', () => {
    const { g, st } = glue();
    st.global.mp_partner = { name: 'Mo', ch: '3:-1:12:9' };
    assert.equal(g.mp_chest_lock_refuse(chest), true);
    assert.deepEqual(st.toasts, ['chest_busy:Mo']);
    assert.equal(g.mp_chest_lock_refuse(bin), false); // another chest is free
});

test('the lock falls when she closes, leaves, drops out or goes stale', () => {
    const { g, st } = glue();
    for (const p of [{ ch: '' }, { ch: '4:-1:12:9' }, {}, undefined]) { // closed, other room, older build, gone or stale (mp_read_state)
        st.global.mp_partner = p;
        assert.equal(g.mp_chest_lock_refuse(chest), false);
    }
    st.role = 'off';
    st.global.mp_partner = { ch: '3:-1:12:9' };
    assert.equal(g.mp_chest_lock_refuse(chest), false);
    assert.equal(st.toasts.length, 0);
});

test('our open chest menu is sent as its key, nothing without a menu', () => {
    const { g, st } = glue();
    assert.equal(g.mp_chest_lock_mine(), '');
    st.menu = storage(st, chest);
    assert.equal(g.mp_chest_lock_mine(), '3:-1:12:9');
    st.menu = storage(st, undefined); // museum basket, seal tablet: no node
    assert.equal(g.mp_chest_lock_mine(), '');
});

test('both opened the same chest at once: the joiner closes once with the hint, the host keeps it', () => {
    const { g, st } = glue();
    st.menu = storage(st, chest);
    st.global.mp_partner = { ch: '3:-1:12:9' };
    g.mp_chest_lock_tick();
    g.mp_chest_lock_tick(); // the close takes a few frames: no second close, no second hint
    assert.equal(st.closed, 1);
    assert.deepEqual(st.toasts, ['chest_busy:Mo']);

    const h = glue();
    h.st.role = 'host';
    h.st.menu = storage(h.st, chest);
    h.st.global.mp_partner = { ch: '3:-1:12:9' };
    h.g.mp_chest_lock_tick();
    assert.equal(h.st.closed, 0);
    assert.equal(h.st.toasts.length, 0);
});

test('different chests open at the same time stay open', () => {
    const { g, st } = glue();
    st.menu = storage(st, bin);
    st.global.mp_partner = { ch: '3:-1:12:9' };
    g.mp_chest_lock_tick();
    assert.equal(st.closed, 0);
});
