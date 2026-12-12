// Offline tests for 5.5.12: switchable objects (lamps, fireplaces, windows) and picking up a stack only with the host's yes.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');
const MUT = path.join(__dirname, '../../mod/gml/MpMutations.gml');
const ITEMS = path.join(__dirname, '../../mod/gml/MpItems.gml');

// ---------------------------------------------------------------- lamps

function lamps(host) {
    const s = { evs: [], rebuilt: 0, sounds: [], global: { mp_lon_prev: {} } };
    const node = { object_id: 7, is_on: false, prototype: { interaction_turn_on: { turn_on_sound: 'on', turn_off_sound: 'off' } }, renderer: { x: 1, y: 2 } };
    const grid = {
        try_node_index_for_cell: (x, y) => (x === 10 && y === 20 ? 0 : undefined),
        node_parent: [node],
        initialize_node_renderer: (n) => { s.rebuilt++; n.renderer = { x: 1, y: 2 }; },
    };
    const g = load(MUT, {
        global: s.global,
        mp_emit_event: (e) => s.evs.push(plain(e)),
        mp_is_host: () => host,
        instance_exists: (i) => i !== undefined,
        instance_destroy: () => {},
        TANGO: { play: (snd) => s.sounds.push(snd) },
    }, ['mp_lon_check', 'mp_apply_lon']);
    return { g, s, node, grid };
}

test('a switched lamp is sent once, a lamp seen the first time is not', () => {
    const { g, s, node } = lamps(false);
    const e = { tlx: 10, tly: 20, oid: 7, node };
    g.mp_lon_check(e);
    assert.equal(s.evs.length, 0);
    node.is_on = true;
    g.mp_lon_check(e);
    g.mp_lon_check(e);
    assert.deepEqual(s.evs, [{ k: 'lon', tx: 10, ty: 20, oid: 7, on: true }]);
});

test('the joiner shows the host fireplace on: state, renderer, sound, no echo', () => {
    const { g, s, node, grid } = lamps(false);
    g.mp_apply_lon(grid, { k: 'lon', tx: 10, ty: 20, oid: 7, on: true, loc: 1 }, true);
    assert.equal(node.is_on, true);
    assert.equal(s.rebuilt, 1);
    assert.deepEqual(s.sounds, ['on']);
    assert.equal(s.global.mp_lon_prev['10:20'], true); // her next scan does not send it back
    assert.equal(s.evs.length, 0);
});

test('the host takes her switch and sends its state back as the last word', () => {
    const { g, s, node, grid } = lamps(true);
    node.is_on = true;
    g.mp_apply_lon(grid, { k: 'lon', tx: 10, ty: 20, oid: 7, on: false, loc: 3, di: 5 }, false);
    assert.equal(node.is_on, false);
    assert.equal(s.rebuilt, 0); // another room: data only, the room builds it when entered
    assert.deepEqual(s.evs, [{ k: 'lon', tx: 10, ty: 20, oid: 7, on: false, loc: 3, di: 5 }]);
});

test('a switch for another object on that cell or without a state is ignored', () => {
    const { g, s, node, grid } = lamps(true);
    g.mp_apply_lon(grid, { k: 'lon', tx: 10, ty: 20, oid: 8, on: true, loc: 1 }, true);
    g.mp_apply_lon(grid, { k: 'lon', tx: 10, ty: 20, oid: 7, on: 'yes', loc: 1 }, true);
    g.mp_apply_lon(grid, { k: 'lon', tx: 99, ty: 20, oid: 7, on: true, loc: 1 }, true);
    assert.equal(node.is_on, false);
    assert.equal(s.evs.length, 0);
});

// ---------------------------------------------------------------- pickup with the host's yes

function items(role, connected = true) {
    const s = { now: 1000, evs: [], applied: [], taken: [], chased: 0,
        global: { mp_pick_ask: {}, mp_pick_ok: {}, mp_items_taken: {}, mp_recv_pickup: {} } };
    const g = load(ITEMS, {
        global: s.global,
        current_time: () => s.now,
        mt_role: () => role,
        mp_is_host: () => role === 'host',
        mp_partner_connected: () => connected,
        mp_emit_event: (e) => s.evs.push(plain(e)),
        mp_apply_event: (grid, e, cur) => { s.applied.push([e.k, e.g, cur]); return false; },
        mp_items_take_now: (gid) => s.taken.push(gid),
        struct_remove: (o, k) => { delete o[k]; },
        MP_PICKUP_RACE_MS: 10000,
    }, ['mp_item_chase', 'mp_items_pick_request', 'mp_items_pick_answer', 'mp_items_prune_taken', 'mp_items_new_stack']);
    g.MP_PICK_ASK_MS = 3000;
    const stack = { mp_gid: '1.-1:8:8:1:wood#0', mp_chase0: () => { s.chased++; } };
    return { g, s, stack };
}

test('her magnet waits for the host: one ask, no pickup, asked again only after the wait', () => {
    const { g, s, stack } = items('join');
    g.self = stack;
    g.mp_item_chase(); g.mp_item_chase();
    assert.equal(s.chased, 0);
    assert.deepEqual(s.evs, [{ k: 'ipq', g: stack.mp_gid }]);
    s.now += 3001;
    g.mp_item_chase();
    assert.equal(s.evs.length, 2);
});

test('with the yes, or without a host to ask, her pickup is the game one', () => {
    const a = items('join');
    a.g.self = a.stack;
    a.s.global.mp_pick_ok[a.stack.mp_gid] = true;
    a.g.mp_item_chase();
    assert.equal(a.s.chased, 1);
    const b = items('join', false);
    b.g.self = b.stack;
    b.g.mp_item_chase();
    assert.equal(b.s.chased, 1);
    const h = items('host');
    h.g.self = h.stack;
    h.g.mp_item_chase();
    assert.equal(h.s.chased, 1);
    assert.equal(h.s.evs.length, 0);
});

test('the host gives a free stack once, removes his copy, and says yes again to a repeated ask', () => {
    const { g, s } = items('host');
    g.mp_items_pick_request('G', { k: 'ipq', g: 'x#0', loc: 4 }, true);
    g.mp_items_pick_request('G', { k: 'ipq', g: 'x#0', loc: 4 }, true);
    assert.deepEqual(s.applied, [['ipk', 'x#0', true]]);
    assert.deepEqual(s.evs.map((e) => [e.k, e.g, e.ok]), [['ipa', 'x#0', true], ['ipa', 'x#0', true]]);
});

test('a stack the host picked up himself is not hers', () => {
    const { g, s } = items('host');
    s.global.mp_items_taken['x#0'] = { w: 'h', t: 900 };
    g.mp_items_pick_request('G', { k: 'ipq', g: 'x#0', loc: 4 }, true);
    assert.deepEqual(s.applied, []);
    assert.equal(s.evs[0].ok, false);
    s.now += 20000; // an old pickup of his: the id is free again (the same spot, a new stack)
    g.mp_items_pick_request('G', { k: 'ipq', g: 'x#0', loc: 4 }, true);
    assert.equal(s.evs[1].ok, true);
});

test('her answer: yes takes the stack now, no removes her copy', () => {
    const { g, s } = items('join');
    s.global.mp_pick_ask['a#0'] = 1; s.global.mp_pick_ask['b#0'] = 1;
    g.mp_items_pick_answer('G', { k: 'ipa', g: 'a#0', ok: true }, true);
    g.mp_items_pick_answer('G', { k: 'ipa', g: 'b#0', ok: false }, true);
    assert.deepEqual(s.taken, ['a#0']);
    assert.equal(s.global.mp_pick_ok['a#0'], true);
    assert.deepEqual(s.applied, [['ipk', 'b#0', true]]);
    assert.deepEqual(Object.keys(s.global.mp_pick_ask), []);
    g.mp_items_pick_answer('G', { k: 'ipa', g: 'c#0', ok: 'yes' }, true);
    assert.equal(s.taken.length, 1);
});

test('a new stack under a taken id starts fresh: the host asks again, his old pickup no longer counts', () => {
    const { g, s } = items('join');
    Object.assign(s.global, { mp_pick_ok: { 'x#0': true }, mp_pick_ask: { 'x#0': 1 }, mp_items_taken: { 'x#0': { w: 'h', t: 1 } }, mp_recv_pickup: { 'x#0': true } });
    g.mp_items_new_stack('x#0');
    assert.deepEqual([s.global.mp_pick_ok, s.global.mp_pick_ask, s.global.mp_items_taken, s.global.mp_recv_pickup].map((o) => Object.keys(o).length), [0, 0, 0, 0]);
});

test('a stack in the air gets the id of where it lands, one on the ground of where it lies', () => {
    const g = load(ITEMS, { CURRENT_LOCATION_ID: 32, CURRENT_DYN_INDEX: undefined }, ['mp_item_gid']);
    const one = { count: () => 3, get: () => ({ item_id: 228 }) };
    const inst = { x: 1604.4, y: 620.7, final_x: 1604, final_y: 654, items: one };
    assert.equal(g.mp_item_gid(inst, true), '32.undefined:1604:654:3:228');
    assert.equal(g.mp_item_gid(inst), '32.undefined:1604:620:3:228');
});
