// Offline tests of the chest lock in mod/gml/MpChests.gml: a chest or shipping bin the partner has open ("cuse" claim, MpSorter.gml)
// does not open here (user 12.12.2026: items vanished when both had the same chest open); both at once: the host keeps it.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const GML = path.join(__dirname, '../../mod/gml/');
const ic = (bin) => ({ interaction_chest: { shipping_bin: bin, belongs_to_ari: true } });
const chest = { object_id: 5, top_left_x: 12, top_left_y: 9, prototype: ic(false) };
const bin   = { object_id: 6, top_left_x: 40, top_left_y: 3, prototype: ic(true) };
const box   = { object_id: 7, top_left_x: 2, top_left_y: 2, prototype: { interaction_chest: { shipping_bin: false, belongs_to_ari: false } } };
const feeder = { object_id: 8, top_left_x: 6, top_left_y: 4, prototype: { object_id: 8 } }; // the auto feeder has no interaction_chest
const NOW = 100000;

function glue() {
    const st = {
        toasts: [], closed: 0,
        Menu: { Storage: 1, InfoToasts: 2 },
        ObjectId: { AutoFeeder: 8 },
        STORAGE_NODES: { items: [], count() { return this.items.length; }, get(i) { return this.items[i]; } },
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined,
        global: { mp_partner: { name: 'Mo' }, mt_claims: {}, mt_sortbox_stale: {} },
        mp_world_apply_pending: () => false, mp_local_only: () => false, mp_joiner_active: () => true,
        mt_str: (k) => k,
        menu: undefined,
        role: 'join',
        mt_role: () => st.role,
        current_time: () => NOW,
        is_real: (v) => typeof v === 'number',
        string_pos: (a, b) => b.indexOf(a) + 1,
        object_id_to_string: (id) => ({ 5: 'chest_wood', 6: 'shipping_bin', 7: 'turn_in_box' })[id],
        mt_tr: (k, a) => k + ':' + a.join(','),
        mt_partner_name: () => 'Mo',
        create_notification: (t) => { st.toasts.push(t); },
    };
    st.global.mp_chests_skip_names = [];
    st.ANCHOR = { get_menu: (k) => k === 1 ? st.menu : k === 2 ? {} : undefined, wrap_for_local: (t) => t };
    // the claims are MpSorter.gml's own functions; their context shares global, current_time and the room with this one
    const so = load(GML + 'MpSorter.gml', st, ['mt_sorter_key', 'mt_sorter_busy', 'mt_sorter_toast', 'mt_sorter_node_key', 'mt_sorter_node_busy', 'mt_sorter_chest_toast_busy']);
    for (const f of ['mt_sorter_node_key', 'mt_sorter_node_busy', 'mt_sorter_chest_toast_busy', 'mt_sorter_toast']) { st[f] = so[f]; }
    const g = load(GML + 'MpChests.gml', st, ['mp_chests_is_chest', 'mp_chest_lock_kind', 'mp_chest_lock_busy', 'mp_chest_lock_frozen',
        'mp_chest_lock_refuse', 'mp_chest_lock_tick', 'mp_chest_lock_menu_node']);
    return { g, st };
}
const claim = (st, n, loc = 3) => { st.global.mt_claims = { [`${loc}.:${n.top_left_x}:${n.top_left_y}`]: NOW + 15000 }; };
const storage = (st, node) => ({ node, close_requested: false, close() { this.close_requested = true; st.closed++; } });

test('chests and the shipping bin are locked, the turn-in box is not', () => {
    const { g } = glue();
    assert.equal(g.mp_chest_lock_kind(chest.prototype), true);
    assert.equal(g.mp_chest_lock_kind(bin.prototype), true);
    assert.equal(g.mp_chest_lock_kind(box.prototype), false);
    assert.equal(g.mp_chest_lock_kind({}), false);
    assert.equal(g.mp_chest_lock_kind(undefined), false);
});

test('a chest the partner claims does not open here and the hint names her', () => {
    const { g, st } = glue();
    claim(st, chest);
    assert.equal(g.mp_chest_lock_refuse(chest), true);
    assert.deepEqual(st.toasts, ['chest_busy:Mo']);
    assert.equal(g.mp_chest_lock_refuse(bin), false); // another chest is free
});

test('the shipping bin she has open does not open either', () => {
    const { g, st } = glue();
    claim(st, bin);
    assert.equal(g.mp_chest_lock_refuse(bin), true);
});

test('the lock falls when her claim ends, is elsewhere, or she is gone or stale', () => {
    const { g, st } = glue();
    st.global.mt_claims = { '3.:12:9': NOW - 1 }; // expired
    assert.equal(g.mp_chest_lock_refuse(chest), false);
    claim(st, chest, 4); // another room
    assert.equal(g.mp_chest_lock_refuse(chest), false);
    claim(st, chest);
    st.global.mp_partner = undefined; // link dropped or state stale (mp_read_state): at once, not after the claim's 15 s
    assert.equal(g.mp_chest_lock_refuse(chest), false);
    st.global.mp_partner = { name: 'Mo' };
    st.role = 'off';
    assert.equal(g.mp_chest_lock_refuse(chest), false);
    assert.equal(st.toasts.length, 0);
});

test('both opened the same chest at once: the joiner closes once with the hint, the host keeps it', () => {
    const { g, st } = glue();
    st.menu = storage(st, chest);
    claim(st, chest);
    g.mp_chest_lock_tick();
    g.mp_chest_lock_tick(); // the close takes a few frames: no second close, no second hint
    assert.equal(st.closed, 1);
    assert.deepEqual(st.toasts, ['chest_busy:Mo']);

    const h = glue();
    h.st.role = 'host';
    h.st.menu = storage(h.st, chest);
    claim(h.st, chest);
    h.g.mp_chest_lock_tick();
    assert.equal(h.st.closed, 0);
    assert.equal(h.st.toasts.length, 0);
});

test('different chests open at the same time stay open, a menu without a chest too', () => {
    const { g, st } = glue();
    claim(st, chest);
    st.menu = storage(st, bin);
    g.mp_chest_lock_tick();
    st.menu = storage(st, undefined); // museum basket, seal tablet
    g.mp_chest_lock_tick();
    assert.equal(st.closed, 0);
});

test('the auto feeder is locked like a chest', () => {
    const { g, st } = glue();
    assert.equal(g.mp_chest_lock_kind(feeder.prototype), true);
    claim(st, feeder);
    assert.equal(g.mp_chest_lock_refuse(feeder), true);
    assert.deepEqual(st.toasts, ['chest_busy:Mo']);
});

test('the feeder menu has no node: it is found by its inventory, so the joiner who opened it at once closes it', () => {
    const { g, st } = glue();
    const inv = {};
    const own = { object_id: 8, inventory: inv, top_left_x: 6, top_left_y: 4, prototype: feeder.prototype };
    st.STORAGE_NODES.items.push({ object_id: 5, inventory: {} }, own);
    claim(st, own);
    const m = { node: undefined, left: inv, close_requested: false, close() { this.close_requested = true; st.closed++; } };
    st.menu = m;
    assert.equal(g.mp_chest_lock_menu_node(m), own);
    g.mp_chest_lock_tick();
    assert.equal(st.closed, 1);
    st.STORAGE_NODES.items.length = 0; // another menu without a node (a shop box): no lock
    assert.equal(g.mp_chest_lock_menu_node({ node: undefined, left: {} }), undefined);
});
