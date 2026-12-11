// Offline tests of the interior kept alive while its building is removed under the player (mod/gml/MpMutations.gml).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const g = load(path.join(__dirname, '../../mod/gml/MpMutations.gml'), {}, ['mp_room_gone_split']);

test('an interior we still stand in is kept, the others are dropped', () => {
    const a = { idx: 3, grid: 'g3' };
    const b = { idx: 5, grid: 'g5' };
    assert.deepEqual(plain(g.mp_room_gone_split([a, b], 3, undefined)), { keep: [a], drop: [b] });
});

test('once we are out nothing is kept', () => {
    const a = { idx: 3, grid: 'g3' };
    assert.deepEqual(plain(g.mp_room_gone_split([a], undefined, undefined)), { keep: [], drop: [a] });
    assert.deepEqual(plain(g.mp_room_gone_split([a], 2, undefined)), { keep: [], drop: [a] });
});

test('an empty list stays empty', () => {
    assert.deepEqual(plain(g.mp_room_gone_split([], 3, undefined)), { keep: [], drop: [] });
});

test('an interior we are on the way into is kept too', () => {
    const a = { idx: 3, grid: 'g3' };
    assert.deepEqual(plain(g.mp_room_gone_split([a], undefined, 3)), { keep: [a], drop: [] });
});
