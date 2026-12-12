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

test('a guest save goes back unless the host\'s copy is in and he was seen, counted from the end of loading', () => {
    assert.equal(g.mt_guest_stays(true, 'join', false, 100), true);  // copy or host still on the way
    assert.equal(g.mt_guest_stays(true, 'join', false, 101), false); // no world from him (12.12.2026: host wrote no snapshot)
    assert.equal(g.mt_guest_stays(true, 'join', true, 101), true);   // copy in and host seen: presence handles later drops
    assert.equal(g.mt_guest_stays(false, 'join', false, 999), true); // New Game: her own fresh farm until the copy is in
});

test('the joiner starts only the guest save of the connected host\'s farm', () => {
    const wids = ['old', '', '', 'new'];
    const names = ['A', 'B', 'C', 'D'];
    const hs = ['', '', '', ''];
    assert.equal(g.mt_guest_pick(rows, tags, wids, names, hs, 'new', 'X', '').n, 'guest old');
    assert.equal(g.mt_guest_pick(rows, tags, wids, names, hs, 'other', 'X', ''), undefined); // another farm: New Game
    assert.equal(g.mt_guest_pick(rows, tags, wids, names, hs, '', '', ''), undefined);      // host's farm unknown
});

test('a guest save from before 5.5.9 (no farm id) starts when its farm name is the host\'s', () => {
    const t = ['save_tag_guest', 'save_tag_guest', 'save_tag_guest'];
    const r = [{ n: 'new other' }, { n: 'new same' }, { n: 'old same' }];
    assert.equal(g.mt_guest_pick(r, t, ['', '', ''], ['Elsewhere', 'Mistgrove', 'Mistgrove'], ['', '', ''], 'w1', 'Mistgrove', 'Ari').n, 'new same');
    assert.equal(g.mt_guest_pick(r, t, ['', '', ''], ['Elsewhere', 'Mistgrove', 'Mistgrove'], ['', '', ''], 'w1', 'Other', 'Ari'), undefined);
    assert.equal(g.mt_guest_pick(r, t, ['w9', '', ''], ['Mistgrove', 'Elsewhere', 'Elsewhere'], ['', '', ''], 'w1', 'Mistgrove', 'Ari'), undefined); // its id says another farm
    assert.equal(g.mt_guest_pick(r, t, ['', 'w1', ''], ['Mistgrove', 'Other', 'Mistgrove'], ['', '', ''], 'w1', 'Mistgrove', 'Ari').n, 'new same'); // the id wins
    assert.equal(g.mt_guest_pick(r, t, ['', '', ''], ['Mistgrove', 'Mistgrove', 'Mistgrove'], ['', '', ''], 'w1', '', 'Ari'), undefined); // host's farm name unknown
    // same default farm name, but the save names another host: not his farm
    assert.equal(g.mt_guest_pick(r, t, ['', '', ''], ['Mistgrove', 'Mistgrove', 'Mistgrove'], ['Bo', '', 'Ari'], 'w1', 'Mistgrove', 'Ari').n, 'new same');
});
