// Offline tests of mp_npcname_beats (mod/gml/MpPresence.gml): which villager the mouse is on.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const beats = load(path.join(__dirname, '../../mod/gml/MpPresence.gml'), { abs: Math.abs, MP_NAMETAG_HOVER_HALF_W: 12, MP_NAMETAG_HOVER_UP: 40, MP_NAMETAG_HOVER_DOWN: 4 }, ['mp_npcname_beats']).mp_npcname_beats;
// Villager's feet at (100, 200); the box is 12 px each side, 40 px up, 4 px down (the partner's tag box).
const on = (mx, my, best = -Infinity) => beats(mx, my, 100, 200, best);

test('the mouse on the body or head counts', () => {
    assert.equal(on(100, 180), true);
    assert.equal(on(112, 160), true);
    assert.equal(on(88, 204), true);
});

test('beside, above the head or below the feet does not', () => {
    assert.equal(on(113, 180), false);
    assert.equal(on(100, 159), false);
    assert.equal(on(100, 205), false);
});

test('of two overlapping villagers the one in front (larger y) wins', () => {
    assert.equal(on(100, 190, 195), true);   // the best so far stands behind: this one beats it
    assert.equal(on(100, 190, 205), false);  // the best so far stands in front
});
