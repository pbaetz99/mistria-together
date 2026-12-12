// Offline test of the shared unlocks in mod/gml/MpUnlocks.gml (5.5.12, user 12.12.2026): recipes and cosmetics learned by one
// player reach the other while the host's switch is on; sets are only ever joined, never cut.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const stubs = {
    string_char_at: (s, i) => s.charAt(i - 1),
    string_copy: (s, i, n) => s.substr(i - 1, n),
    string_delete: (s, i, n) => s.slice(0, i - 1) + s.slice(i - 1 + n),
    string_pos: (sub, s) => s.indexOf(sub) + 1,
    string_digits: (s) => s.replace(/\D/g, ''),
    real: Number,
    is_array: Array.isArray,
    min: Math.min,
    MP_UNL_MAX_KEYS: 4096, // macros of the file (the loader takes only the functions)
    MP_UNL_MAX_LEN: 128,
};
const g = load(path.join(__dirname, '../../mod/gml/MpUnlocks.gml'), stubs, ['mp_unl_new', 'mp_unl_split', 'mp_unl_rule', 'mp_unl_take']);

test('only keys the baseline lacks are new; without a baseline all are', () => {
    assert.deepEqual(plain(g.mp_unl_new({ r1: true, c_hat: true }, { r1: true })), ['c_hat']);
    assert.deepEqual(plain(g.mp_unl_new({ r1: true }, { r1: true, r2: true })), []);
    assert.deepEqual(plain(g.mp_unl_new({ r1: true, r2: true }, undefined)).sort(), ['r1', 'r2']);
});

test('keys split into kind, animal kind and name; malformed keys are refused', () => {
    assert.deepEqual(plain(g.mp_unl_split('r12')), { t: 'r', kd: -1, n: '12' });
    assert.deepEqual(plain(g.mp_unl_split('chead_flower')), { t: 'c', kd: -1, n: 'head_flower' });
    assert.deepEqual(plain(g.mp_unl_split('a3:bow:red')), { t: 'a', kd: 3, n: 'bow:red' });
    assert.equal(g.mp_unl_split('rx'), undefined);      // recipe id must be a number
    assert.equal(g.mp_unl_split('a:bow'), undefined);   // animal kind missing
    assert.equal(g.mp_unl_split('ax:bow'), undefined);
    assert.equal(g.mp_unl_split('a3:'), undefined);
    assert.equal(g.mp_unl_split('zfoo'), undefined);    // unknown kind
    assert.equal(g.mp_unl_split('c'), undefined);
    assert.equal(g.mp_unl_split(7), undefined);
    assert.equal(g.mp_unl_split('c' + 'x'.repeat(200)), undefined);
});

test('the host decides: his switch counts, the joiner follows his "shu", a host without the field counts as on', () => {
    assert.equal(g.mp_unl_rule('host', undefined, true), true);
    assert.equal(g.mp_unl_rule('host', { shu: false }, false), false);
    assert.equal(g.mp_unl_rule('off', undefined, false), false);
    assert.equal(g.mp_unl_rule('join', { shu: false }, true), false);
    assert.equal(g.mp_unl_rule('join', { shu: true }, false), true);
    assert.equal(g.mp_unl_rule('join', {}, false), true);
    assert.equal(g.mp_unl_rule('join', undefined, false), true);
});

test('taking a partner list adds what is valid, marks it in the baseline and skips the rest', () => {
    const added = [];
    const base = { r1: true };
    const n = g.mp_unl_take(['r1', 'r2', 'bad', 7, 'chat'], base, (s) => { added.push(s.t + s.n); return s.n !== 'hat'; });
    assert.equal(n, 2);                           // r1 (already known locally is still "true") and r2; chat refused by the game check
    assert.deepEqual(added, ['r1', 'r2', 'chat']);
    assert.deepEqual(plain(base), { r1: true, r2: true });
});

test('taking without a baseline (switch was off) still adds, and a non-list adds nothing', () => {
    const added = [];
    assert.equal(g.mp_unl_take(['r5'], undefined, (s) => { added.push(s.n); return true; }), 1);
    assert.deepEqual(added, ['5']);
    assert.equal(g.mp_unl_take('r5', {}, () => true), 0);
});
