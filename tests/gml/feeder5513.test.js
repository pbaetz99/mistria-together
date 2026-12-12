// Offline tests for 5.5.13: the auto feeder's slots reach the partner (cslot with sub, the ocarina statue's way: tx/ty/oid name the platform).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');
const MUT = path.join(__dirname, '../../mod/gml/MpMutations.gml');

const FEEDER = 8, PLATFORM = 9;
const inv = (slots) => ({ slots, serialize() { return this.slots.map((s) => s ? { ...s } : null); },
    deserialize(a) { this.slots = a.map((s) => s ? { ...s } : null); }, slot(i) { const o = this; return { get item() { return o.slots[i]; }, count: 1, updates: 0 }; } });
const feederNode = (slots) => ({ object_id: FEEDER, inventory: inv(slots) });
const platform = (child) => ({ object_id: PLATFORM, top_left_x: 38, top_left_y: 38, child_grid: { node_parent: [undefined, child] } });

function glue() {
    const s = { evs: [], global: { mp_chest_prev: {}, mp_chest_touch: {}, mp_store_ref: [], mp_store_sig: [] } };
    const g = load(MUT, {
        global: s.global, ObjectId: { AutoFeeder: FEEDER }, current_time: () => 5,
        mp_emit_event: (e) => s.evs.push(plain(e)),
        mp_chest_slot_race: (cur, ev) => ev.sl,
        show_debug_message: () => {}, json_stringify: (v) => JSON.stringify(v), array_create: (n, v) => Array(n).fill(v),
    }, ['mp_slot_sigs', 'mp_inventory_sigs', 'mp_chest_scan', 'mp_feeder_child', 'mp_apply_cslot']);
    return { g, s };
}

test('feeder: the first look sends nothing, a slot put in goes as cslot with sub on the platform cell', () => {
    const { g, s } = glue();
    const f = feederNode([null, null]);
    g.mp_chest_scan(38, 38, PLATFORM, f, true);
    assert.equal(s.evs.length, 0);
    f.inventory.slots[1] = { id: 'hay', n: 7 };
    g.mp_chest_scan(38, 38, PLATFORM, f, true);
    assert.deepEqual(s.evs, [{ k: 'cslot', tx: 38, ty: 38, oid: PLATFORM, si: 1, sl: { id: 'hay', n: 7 }, fr: 'null', sub: true }]);
});

test('a chest slot carries no sub', () => {
    const { g, s } = glue();
    const c = feederNode([null]);
    g.mp_chest_scan(5, 6, 3, c, false);
    c.inventory.slots[0] = { id: 'wood', n: 1 };
    g.mp_chest_scan(5, 6, 3, c, false);
    assert.equal(s.evs[0].sub, undefined);
});

test('the partner takes a sub cslot into the feeder on the platform, not into another node', () => {
    const { g, s } = glue();
    const f = feederNode([null, null]);
    const grid = { try_node_index_for_cell: (x, y) => (x === 38 && y === 38 ? 0 : undefined), node_parent: [platform(f)] };
    g.mp_apply_cslot(grid, { k: 'cslot', tx: 38, ty: 38, oid: PLATFORM, si: 1, sl: { id: 'hay', n: 7 }, sub: true }, false);
    assert.deepEqual(plain(f.inventory.slots), [null, { id: 'hay', n: 7 }]);
    assert.equal(s.evs.length, 0);
});

test('a sub cslot on a platform without feeder, or with the wrong oid, changes nothing', () => {
    const { g } = glue();
    const grid = { try_node_index_for_cell: () => 0, node_parent: [{ object_id: PLATFORM, child_grid: { node_parent: [] } }] };
    assert.equal(g.mp_apply_cslot(grid, { tx: 1, ty: 1, oid: PLATFORM, si: 0, sl: {}, sub: true }, false), false);
    const f = feederNode([null]);
    const grid2 = { try_node_index_for_cell: () => 0, node_parent: [platform(f)] };
    g.mp_apply_cslot(grid2, { tx: 1, ty: 1, oid: 77, si: 0, sl: { id: 'x' }, sub: true }, false);
    assert.deepEqual(plain(f.inventory.slots), [null]);
});
