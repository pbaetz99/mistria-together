// Offline tests of the pure part of mod/gml/MpFarmhandTitle.gml (S49-2b, docs/PLAN-HOSTSAVE.md sections 4, 6, 7): which save the
// joiner starts from the title, which of her saves count, when the rest rule runs. Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpFarmhandTitle.gml'), { is_real: (v) => typeof v === 'number' },
    ['mt_fht_pick_saves', 'mt_fht_decide', 'mt_fht_behind']);

const FARM = '61889683';
const row = (path, tag, farm, name = 'Mia') => ({ path, tag, farm, name });
const fig = (name = 'Mia') => ({ id: { name, birthday: 5, pronouns: { eng: 'she' } } });
const part = (state, extra = {}) => ({ farm: FARM, ep: 'e1', state, stale: false, seen: true, ...extra });
const decide = (p, saves) => plain(g.mt_fht_decide(p, saves));
const saves = (rows, farm = FARM) => plain(g.mt_fht_pick_saves(rows, farm));
const NONE = { temp: undefined, guest: undefined };

test('her saves: the temporary save of this farm and the newest unmarked guest save; never a solo farm or a host save', () => {
    const rows = [row('solo', undefined), row('host', 'save_tag_host'), row('t-other', 'save_tag_temp', '999'),
        row('t-this', 'save_tag_temp', FARM), row('t-this-old', 'save_tag_temp', FARM), row('guest', 'save_tag_guest'),
        row('guest-old', 'save_tag_guest'), row('backup', 'save_tag_backup')];
    assert.deepEqual(saves(rows), { temp: { path: 't-this', name: 'Mia' }, guest: 'guest' });
});

test('a temporary save of another farm is never hers here, and none counts without a farm', () => {
    const rows = [row('t-other', 'save_tag_temp', '999'), row('solo', undefined)];
    assert.deepEqual(saves(rows), {});
    assert.deepEqual(saves([row('t', 'save_tag_temp', '')], ''), {});
    assert.deepEqual(plain(g.mt_fht_pick_saves([row('t', 'save_tag_temp', FARM)], undefined)), {}); // plain() drops undefined fields
});

test('known: her temporary save of this farm when it carries the figure\'s name, else New Game filled from the figure', () => {
    const t = { temp: { path: 't', name: 'Mia' }, guest: 'g' };
    assert.deepEqual(decide(part('known', { fig: fig() }), t), { act: 'load', path: 't' });
    assert.deepEqual(decide(part('known', { fig: fig('Other') }), t), { act: 'new', fill: true });
    assert.deepEqual(decide(part('known', { fig: fig() }), { temp: undefined, guest: 'g' }), { act: 'new', fill: true }); // HS2: never the guest save
    assert.deepEqual(decide(part('known', { fig: fig(), stale: true }), t), { act: 'load', path: 't' });
});

test('new: New Game with free creation, also with saves of hers around', () => {
    assert.deepEqual(decide(part('new'), { temp: { path: 't', name: 'Mia' }, guest: 'g' }), { act: 'new', fill: false });
});

test('none: her temporary save of this farm, else her newest guest save, else New Game', () => {
    assert.deepEqual(decide(part('none'), { temp: { path: 't', name: 'X' }, guest: 'g' }), { act: 'load', path: 't' });
    assert.deepEqual(decide(part('none'), { temp: undefined, guest: 'g' }), { act: 'load', path: 'g' });
    assert.deepEqual(decide(part('none'), NONE), { act: 'new', fill: false });
    assert.deepEqual(decide(part('whatever'), NONE), { act: 'new', fill: false });
});

test('the host does not know her yet, or asks, or her figure is broken: she does not start', () => {
    assert.deepEqual(decide(part('known', { seen: false, fig: fig() }), NONE), { act: 'wait' });
    assert.deepEqual(decide({ farm: FARM, ep: 'e1', state: 'none' }, NONE), { act: 'wait' });
    assert.deepEqual(decide(part('ask'), NONE), { act: 'ask' });
    assert.deepEqual(decide(part('bad'), { temp: { path: 't', name: 'Mia' }, guest: 'g' }), { act: 'bad' });
});

test('a copy without the figure part (host without the switch, older build): the start as before', () => {
    assert.deepEqual(decide(undefined, NONE), { act: 'old' });
    assert.deepEqual(decide('x', NONE), { act: 'old' });
});

test('rest rule: once her day lies before the world\'s, not on the same day, not for an unknown day', () => {
    const D = 86400;
    assert.equal(g.mt_fht_behind(3 * D + 100, 6 * D + 5, D), true);
    assert.equal(g.mt_fht_behind(6 * D + 100, 6 * D + 5000, D), false);
    assert.equal(g.mt_fht_behind(7 * D, 6 * D, D), false);
    assert.equal(g.mt_fht_behind(0, 6 * D, D), false);
    assert.equal(g.mt_fht_behind(undefined, 6 * D, D), false);
    assert.equal(g.mt_fht_behind('3', 6 * D, D), false);
});
