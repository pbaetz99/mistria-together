// Offline test of the version lock in mod/gml/MpExt.gml (user 11.12.2026): a partner on another mod version is not played with.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpExt.gml');

function same(partner, labMv) {
    const global = labMv === undefined ? {} : { mp_lab_mv: labMv };
    const g = load(FILE, { global, MT_VERSION: '5.5.8', mp_ext_same: (k) => k === 'none:x' || k === '' }, ['mp_partner_same']);
    return g.mp_partner_same(partner);
}

test('same extension and same version plays together', () => {
    assert.equal(same({ ext: 'none:x', mver: '5.5.8' }), true);
});

test('another mod version is refused', () => {
    assert.equal(same({ ext: 'none:x', mver: '5.5.7' }), false);
    assert.equal(same({ ext: 'none:x' }), false);
});

test('another extension is still refused', () => {
    assert.equal(same({ ext: 'pkg:y', mver: '5.5.8' }), false);
});

test('lab version override is compared, not the build', () => {
    assert.equal(same({ ext: 'none:x', mver: '5.5.7' }, '5.5.7'), true);
});
