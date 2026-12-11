// Offline tests for fish trap claim and host request validation (MpProgress.gml).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const openInteraction = { local_key: 'misc_local/open', callback: () => 'open' };
const baitInteraction = { local_key: 'misc_local/add_bait', callback: () => 'bait' };
const otherInteraction = { local_key: 'misc_local/other', callback: () => 'other' };
const interactions = [openInteraction, baitInteraction, otherInteraction];
const trap = { interactions: { count: () => interactions.length, get: (i) => interactions[i] } };
const g = load(path.join(__dirname, '../../mod/gml/MpProgress.gml'), {
    global: { mp_ftrap_open_claim: undefined },
    ItemId: { FishBaitCommon: 11, FishBaitUncommon: 12, FishBaitRare: 13 },
    CALENDAR: { time: 123 },
    obj_fish_trap: 1,
    instance_number: () => 1,
    instance_find: () => trap,
    method: (_self, fn) => fn,
    FISH_TRAP_RARITY: undefined,
    FISH_TRAP_TIMESTAMP: undefined,
}, ['mp_prog_ftrap_open_claim', 'mp_prog_ftrap_bait_rarity', 'mp_prog_ftrap_request_bait', 'mp_prog_ftrap_request_ok', 'mp_prog_ftrap_interaction_key', 'mp_prog_ftrap_callback', 'mp_prog_ftrap_install']);

test('host routing wraps both fish trap opening and baiting interactions', () => {
    assert.equal(g.mp_prog_ftrap_interaction_key('misc_local/open'), true);
    assert.equal(g.mp_prog_ftrap_interaction_key('misc_local/add_bait'), true);
    assert.equal(g.mp_prog_ftrap_interaction_key('misc_local/unknown'), false);
});

test('the installer wraps both callbacks once and leaves other interactions alone', () => {
    const originalOpen = openInteraction.callback;
    const originalBait = baitInteraction.callback;
    const originalOther = otherInteraction.callback;

    g.mp_prog_ftrap_install();
    const wrappedOpen = openInteraction.callback;
    const wrappedBait = baitInteraction.callback;
    assert.notEqual(wrappedOpen, originalOpen);
    assert.notEqual(wrappedBait, originalBait);
    assert.strictEqual(openInteraction.__mt_ftrap_original, originalOpen);
    assert.strictEqual(baitInteraction.__mt_ftrap_original, originalBait);
    assert.strictEqual(otherInteraction.callback, originalOther);

    g.mp_prog_ftrap_install();
    assert.strictEqual(openInteraction.__mt_ftrap_original, originalOpen);
    assert.strictEqual(baitInteraction.__mt_ftrap_original, originalBait);
});

test('one host opens a given fish trap state only once', () => {
    assert.equal(g.mp_prog_ftrap_open_claim('rare|1234'), true);
    assert.equal(g.mp_prog_ftrap_open_claim('rare|1234'), false);
    assert.equal(g.mp_prog_ftrap_open_claim('common|5678'), true);
    assert.equal(g.mp_prog_ftrap_open_claim(''), false);
    assert.equal(g.mp_prog_ftrap_open_claim(undefined), false);
});

test('only the three fish bait items map to a trap rarity', () => {
    assert.equal(g.mp_prog_ftrap_bait_rarity(11), 'common');
    assert.equal(g.mp_prog_ftrap_bait_rarity(12), 'uncommon');
    assert.equal(g.mp_prog_ftrap_bait_rarity(13), 'rare');
    assert.equal(g.mp_prog_ftrap_bait_rarity(99), '');
});

test('the host accepts a valid bait once and refuses replacing an occupied trap', () => {
    assert.equal(g.mp_prog_ftrap_request_bait({ b: 12 }), 'uncommon');
    assert.equal(g.FISH_TRAP_RARITY, 'uncommon');
    assert.equal(g.FISH_TRAP_TIMESTAMP, 123);
    assert.equal(g.mp_prog_ftrap_request_bait({ b: 13 }), '');
    assert.equal(g.FISH_TRAP_RARITY, 'uncommon');
});

const peer = { player_id: 7, whost: false, location_id: 31, di: -1 };
const event = { loc: 31, sid: 'session-1', q: 4, s: 4, a: 'open' };
const accepted = (ev = event, p = peer, room = 31, interior = undefined, session = 'session-1') =>
    g.mp_prog_ftrap_request_ok(ev, 7, p, room, interior, session);

test('a current-room joiner request with matching session and event sequence is accepted', () => {
    assert.equal(accepted(), true);
    assert.equal(accepted({ ...event, a: 'bait', b: 12 }), true);
});

test('fish trap requests reject forged identity, location, sequence, action, or session', () => {
    assert.equal(accepted(event, { ...peer, player_id: 8 }), false);
    assert.equal(accepted(event, { ...peer, whost: true }), false);
    assert.equal(accepted(event, { ...peer, location_id: 32 }), false);
    assert.equal(accepted({ ...event, loc: 32 }), false);
    assert.equal(accepted(event, peer, 32), false);
    assert.equal(accepted(event, peer, 31, 0), false);
    assert.equal(accepted(event, peer, 31, undefined, 'session-2'), false);
    assert.equal(accepted({ ...event, q: 5 }), false);
    assert.equal(accepted({ ...event, q: 4.5, s: 4.5 }), false);
    assert.equal(accepted({ ...event, a: 'bait' }), false);
    assert.equal(accepted({ ...event, a: 'bait', b: 99 }), false);
    assert.equal(accepted({ ...event, sid: 4 }), false);
});
