// Offline test: every skipped version gets its own "What's new" window, oldest first (mod/gml/MpTitle.gml, user 12.12.2026).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const g = load(path.join(__dirname, '../../mod/gml/MpTitle.gml'), {
    string_split: (s, d) => s.split(d), string_trim: (s) => s.trim(), string_digits: (s) => s.replace(/\D/g, ''),
    real: Number, max: Math.max, array_delete: (a, i, n) => { a.splice(i, n); },
}, ['mt_changelog_missed', 'mt_ver_newer']);
const past = ['5.5.6', '5.5.7', '5.5.8', '5.5.9', '5.5.10'];

test('version order is numeric, not text', () => {
    assert.equal(g.mt_ver_newer('5.5.10', '5.5.9'), true);
    assert.equal(g.mt_ver_newer('5.5.9', '5.5.10'), false);
    assert.equal(g.mt_ver_newer('5.5.9', '5.5.9'), false);
    assert.equal(g.mt_ver_newer('5.6', '5.5.11'), true);
});

test('skipped versions come oldest first, current last', () => {
    assert.deepEqual([...g.mt_changelog_missed('5.5.8', past, '5.5.11', 5)], ['5.5.9', '5.5.10', '5.5.11']);
    assert.deepEqual([...g.mt_changelog_missed('5.5.10', past, '5.5.11', 5)], ['5.5.11']);
});

test('no marker shows only the current one, a long break only the newest few', () => {
    assert.deepEqual([...g.mt_changelog_missed(undefined, past, '5.5.11', 5)], ['5.5.11']);
    assert.deepEqual([...g.mt_changelog_missed('5.5.1', past, '5.5.11', 3)], ['5.5.9', '5.5.10', '5.5.11']);
});

test('the 1.0 line is newer than every 5.5.x, also as a pre-release', () => {
    assert.equal(g.mt_ver_newer('1.0.0-dev', '5.5.12'), true);
    assert.equal(g.mt_ver_newer('1.0.0', '5.5.12'), true);
    assert.equal(g.mt_ver_newer('5.5.12', '1.0.0-dev'), false);
    assert.equal(g.mt_ver_newer('1.0.1', '1.0.0'), true);
    assert.equal(g.mt_ver_newer('1.0.0-beta1', '5.5.15'), true);
    assert.equal(g.mt_ver_newer('5.5.15', '1.0.0-beta1'), false);
    assert.deepEqual([...g.mt_changelog_missed('5.5.15', [], '1.0.0-beta1', 5)], ['1.0.0-beta1']);
    assert.deepEqual([...g.mt_changelog_missed('5.5.12', [], '1.0.0-dev', 5)], ['1.0.0-dev']);
});
