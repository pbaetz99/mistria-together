// Offline tests of the villager sync's checks on host values (mod/gml/MpNpc.gml, S33a F1: B1 cardinal, B2 schedule name, B3 room).
// Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml.js');

const PLACE = 0; // MP_NPC_OP_PLACE
const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpNpc.gml'), {
    is_real: (v) => typeof v === 'number', is_array: Array.isArray,
    NpcId: { LEN: 33 }, Cardinal: { LEN: 4 }, LocationId: { LEN: 120 }, MP_NPC_OP_PLACE: PLACE,
}, ['mp_npc_valid', 'mp_npc_arg_ok', 'mp_npc_probe_ok']);

test('B1: a probe row with a cardinal 0-3 and a text animation passes', () => {
    for (const r of [[0, 100, 200, 0], [32, 0, 0, 3], [5, 790.5, 1154, 2, 'idle'], [5, 1, 2, 1, 'walk', 'more']]) {
        assert.equal(g.mp_npc_probe_ok(r), true, JSON.stringify(r));
    }
});

test('B1: a cardinal outside 0-3 or not a whole number is refused (it stops the game, NpcAnimationHandler.gml:100)', () => {
    for (const c of [4, -1, 3.5, '1', undefined, null, true]) { assert.equal(g.mp_npc_probe_ok([5, 100, 200, c]), false, String(c)); }
});

test('B1: an animation that is no text, a spot that is no number, no villager or too short a row is refused', () => {
    for (const r of [[5, 100, 200, 1, 7], [5, 'a', 200, 1], [5, 100, undefined, 1], [-1, 1, 2, 0], [33, 1, 2, 0], ['5', 1, 2, 0],
        [5, 1, 2], [], undefined, 'x', { 0: 5 }]) {
        assert.equal(g.mp_npc_probe_ok(r), false, JSON.stringify(r));
    }
});

test('B2/B3: a host row with a known room, arrived 0/1 and a text schedule name (or 0, unchanged) passes', () => {
    for (const a of [{ loc: 0, ar: 0, nm: 0 }, { loc: 119, ar: 1, nm: 'olric_summer_1' }]) { assert.equal(g.mp_npc_arg_ok(PLACE, a), true); }
});

test('B2/B3: an unknown room, arrived not 0/1 or a schedule name that is no text is refused', () => {
    for (const a of [{ loc: 120, ar: 0, nm: 0 }, { loc: -1, ar: 0, nm: 0 }, { loc: '3', ar: 0, nm: 0 }, { loc: 3, ar: 2, nm: 0 },
        { loc: 3, ar: 0, nm: 7 }, { loc: 3, ar: 0, nm: undefined }]) {
        assert.equal(g.mp_npc_arg_ok(PLACE, a), false, JSON.stringify(a));
    }
});

test('only a place is checked here: other writes and no row pass (follow samples are checked where they come in)', () => {
    assert.equal(g.mp_npc_arg_ok(PLACE, undefined), true);
    assert.equal(g.mp_npc_arg_ok(1, { loc: -5 }), true);
});
