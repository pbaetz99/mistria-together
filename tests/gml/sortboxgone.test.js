// Offline test: a chest that leaves its cell takes its sort mark and name along (mod/gml/MpSorter.gml, user 12.12.2026).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const sent = [];
const g = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
    string_split: (s, d) => s.split(d), real: Number, array_length: (a) => a.length, struct_get_names: Object.keys,
    CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined, is_real: (x) => typeof x === 'number',
    mt_role: () => 'host', mp_emit_event: (e) => sent.push(e),
    global: { mt_sortbox: { '3.:20:30': '1', '3.:40:40': '1' }, mt_labels: { '3.:20:30': 'Fish' } },
}, ['mt_sorter_cell_gone', 'mt_sorter_key', 'mt_sorter_labels_with']);

test('the gone chest loses its mark and name, others keep theirs, the partner is told', () => {
    g.mt_sorter_cell_gone('20:30:417');
    assert.deepEqual({ ...g.global.mt_sortbox }, { '3.:40:40': '1' });
    assert.deepEqual({ ...g.global.mt_labels }, {});
    assert.deepEqual(sent.map((e) => [e.k, e.tx, e.ty]), [['csbox', 20, 30], ['clabel', 20, 30]]);
});

test('a plain object leaving a cell sends nothing', () => {
    sent.length = 0;
    g.mt_sorter_cell_gone('5:5:12');
    assert.equal(sent.length, 0);
});
