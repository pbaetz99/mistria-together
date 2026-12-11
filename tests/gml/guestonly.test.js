// Offline test of the guest-save rule in mod/gml/MpTitle.gml (user 12.12.2026): her copy of the host's farm is played only with him.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpTitle.gml');
const g = load(FILE, { MT_GUEST_COPY_FRAMES: 100 }, ['mt_saves_visible', 'mt_guest_load_ok', 'mt_guest_stays', 'mt_guest_pick']);

const rows = [{ n: 'guest new' }, { n: 'solo' }, { n: 'host' }, { n: 'guest old' }];
const tags = ['save_tag_guest', undefined, 'save_tag_host', 'save_tag_guest'];

test('outside Join a farm the list has no guest saves, newest first', () => {
    assert.deepEqual(plain(g.mt_saves_visible(rows, tags, false)).map((r) => r.n), ['solo', 'host']);
});

test('Continue takes the newest solo farm when the newest save is a guest save', () => {
    assert.equal(g.mt_saves_visible(rows, tags, false)[0].n, 'solo');
});

test('only guest saves: nothing to continue', () => {
    assert.equal(g.mt_saves_visible([rows[0]], [tags[0]], false).length, 0);
});

test('Join a farm sees every save', () => {
    assert.equal(g.mt_saves_visible(rows, tags, true).length, 4);
});

test('a guest save loads only in the joiner flow', () => {
    assert.equal(g.mt_guest_load_ok('save_tag_guest', undefined), false);
    assert.equal(g.mt_guest_load_ok('save_tag_guest', { role: 'host' }), false);
    assert.equal(g.mt_guest_load_ok('save_tag_guest', { role: 'join' }), true);
    assert.equal(g.mt_guest_load_ok(undefined, undefined), true);
    assert.equal(g.mt_guest_load_ok('save_tag_host', undefined), true);
});

test('in the world a guest save without a join session goes back to the title', () => {
    assert.equal(g.mt_guest_stays(true, 'off', true, 0), false);
    assert.equal(g.mt_guest_stays(true, 'host', true, 0), false);
    assert.equal(g.mt_guest_stays(true, 'join', true, 500), true);
    assert.equal(g.mt_guest_stays(false, 'off', false, 0), true);
});

test('a guest save without the connected host\'s world copy goes back once the wait is over', () => {
    assert.equal(g.mt_guest_stays(true, 'join', false, 100), true);  // copy still on its way
    assert.equal(g.mt_guest_stays(true, 'join', false, 101), false); // no world from him (12.12.2026: host wrote no snapshot)
    assert.equal(g.mt_guest_stays(false, 'join', false, 999), true); // New Game: her own fresh farm until the copy is in
});

test('the joiner starts only the guest save of the connected host\'s farm', () => {
    const wids = ['old', '', '', 'new'];
    assert.equal(g.mt_guest_pick(rows, tags, wids, 'new').n, 'guest old');
    assert.equal(g.mt_guest_pick(rows, tags, wids, 'other'), undefined); // another farm: New Game
    assert.equal(g.mt_guest_pick(rows, tags, wids, ''), undefined);      // host's farm unknown
    assert.equal(g.mt_guest_pick(rows, tags, ['', '', '', ''], ''), undefined); // saves from before 5.5.9 name no farm
});
