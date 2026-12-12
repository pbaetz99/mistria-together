// Offline test: the sort chest never moves stacks the host cannot send (5.5.14, plans/sort-chest-5.5.md).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load } = require('./gml');

const sent = [];
let ran = 0;
let localOnly = true;
const chest = { object_id: 7, inventory: {}, prototype: {} };
const g = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
    mp_is_host: () => true, is_real: (x) => typeof x === 'number', is_nullish: (x) => x == null,
    mp_chests_is_chest: () => true, mt_sorter_key: (l, d, x, y) => `${l}.:${x}:${y}`,
    mp_local_only: () => localOnly, mp_emit_event: (e) => sent.push(e),
    mt_sortbox_run: () => { ran++; return { n: 1, c: 1, r: 0, b: 0, busy: false }; },
    show_debug_message: () => {},
    global: { mt_sortbox: { '3.:5:6': '1' } },
}, ['mt_sortbox_on_request']);
const grid = { try_node_index_for_cell: () => 0, node_parent: [chest] };
const ev = { k: 'csort', tx: 5, ty: 6, oid: 7, loc: 3 };

test('host asleep (no scans run): nothing moves, she is told busy', () => {
    g.mt_sortbox_on_request(grid, ev);
    assert.equal(ran, 0);
    assert.deepEqual(sent.map((e) => [e.k, e.n, e.busy]), [['csortr', 0, true]]);
});

test('host scanning: the sort runs', () => {
    sent.length = 0; localOnly = false;
    g.mt_sortbox_on_request(grid, ev);
    assert.equal(ran, 1);
    assert.equal(sent[0].busy, false);
});

test('the chest scan runs in the mine too (the host sorts there for her)', () => {
    const src = fs.readFileSync(path.join(__dirname, '../../mod/gml/MpManager.gml'), 'utf8');
    const tick = src.match(/^function mp_tick\(\) \{[\s\S]*?^}/m)[0];
    const mine = tick.match(/if CURRENT_LOCATION_ID != LocationId\.Dungeon \{[\s\S]*?\n        \}/)[0];
    assert.ok(!mine.includes('mp_scan_storage'));
    assert.ok(tick.includes('mp_scan_storage'));
});

test("the host's answer does not lift her reopen lock (the moved slots come after it)", () => {
    const h = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
        mp_is_host: () => false, is_real: (x) => typeof x === 'number', mt_sortbox_toast: () => {},
        global: { mt_sortbox_wait: { n: 1, until: 9 } },
    }, ['mt_sortbox_on_result']);
    h.mt_sortbox_on_result({ k: 'csortr', n: 1, c: 1, r: 0, b: 0, busy: false });
    assert.notEqual(h.global.mt_sortbox_wait, undefined);
});
