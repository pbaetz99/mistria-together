// Offline tests for fish trap claim and host request validation (MpProgress.gml).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const g = load(path.join(__dirname, '../../mod/gml/MpProgress.gml'), {
    global: { mp_ftrap_open_claim: undefined },
}, ['mp_prog_ftrap_open_claim', 'mp_prog_ftrap_request_ok']);

test('one host opens a given fish trap state only once', () => {
    assert.equal(g.mp_prog_ftrap_open_claim('rare|1234'), true);
    assert.equal(g.mp_prog_ftrap_open_claim('rare|1234'), false);
    assert.equal(g.mp_prog_ftrap_open_claim('common|5678'), true);
    assert.equal(g.mp_prog_ftrap_open_claim(''), false);
    assert.equal(g.mp_prog_ftrap_open_claim(undefined), false);
});

const peer = { player_id: 7, whost: false, location_id: 31, di: -1 };
const event = { loc: 31, sid: 'session-1', q: 4, s: 4, a: 'open' };
const accepted = (ev = event, p = peer, room = 31, interior = undefined, session = 'session-1') =>
    g.mp_prog_ftrap_request_ok(ev, 7, p, room, interior, session);

test('a current-room joiner request with matching session and event sequence is accepted', () => {
    assert.equal(accepted(), true);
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
    assert.equal(accepted({ ...event, sid: 4 }), false);
});
