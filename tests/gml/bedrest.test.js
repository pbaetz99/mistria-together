// Offline test: waiting in bed refills energy and health slowly (mod/gml/MpDay.gml, user 12.12.2026).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const g = load(path.join(__dirname, '../../mod/gml/MpDay.gml'), { min: Math.min, max: Math.max, round: Math.round }, ['mp_bed_rest_step']);

test('a rest step adds 2 % of the maximum, at least 1, capped at the maximum', () => {
    assert.equal(g.mp_bed_rest_step(50, 200), 54);
    assert.equal(g.mp_bed_rest_step(10, 20), 11);
    assert.equal(g.mp_bed_rest_step(198, 200), 200);
    assert.equal(g.mp_bed_rest_step(200, 200), 200);
});
