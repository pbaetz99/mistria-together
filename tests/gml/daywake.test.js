// Offline tests of mod/gml/MpDay.gml: both players see the new morning together, a cooking jump is asked of the host.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const H = 3600;
const g = load(path.join(__dirname, '../../mod/gml/MpDay.gml'), { hours: (n) => n * H, min: Math.min },
    ['mp_eod_must_wait', 'mp_wake_hold_done', 'mp_wake_ready_joiner', 'mp_cook_jump_target', 'mp_wake_lock_due', 'mp_wake_unlock_due']);

const DAY = 86400 * 5;

test('the first at the end of the night waits for a sleeping partner without a time limit', () => {
    assert.equal(g.mp_eod_must_wait({ zz: true, cal: DAY }, DAY), true);
    assert.equal(g.mp_eod_must_wait({ zz: true, cal: DAY }, DAY, 10 * 60 * 1000), true); // no 180 s timeout any more
});

test('no wait once the partner reached the end, is awake or already in the next day', () => {
    assert.equal(g.mp_eod_must_wait({ zz: true, cal: DAY, ew: true }, DAY), false);
    assert.equal(g.mp_eod_must_wait({ zz: false, cal: DAY }, DAY), false);
    assert.equal(g.mp_eod_must_wait({ zz: true, cal: DAY + 86400 }, DAY), false);
    assert.equal(g.mp_eod_must_wait(undefined, DAY), false);
});

test('the morning hold ends only when both are ready for the same day', () => {
    assert.equal(g.mp_wake_hold_done(true, { wr: DAY }, DAY, true), true);
    assert.equal(g.mp_wake_hold_done(false, { wr: DAY }, DAY, true), false); // her copy is not in yet
    assert.equal(g.mp_wake_hold_done(true, { wr: DAY - 86400 }, DAY, true), false); // partner still on yesterday's flag
    assert.equal(g.mp_wake_hold_done(true, {}, DAY, true), false);
    assert.equal(g.mp_wake_hold_done(true, undefined, DAY, true), false);
});

test('a lost connection ends the morning hold at once', () => {
    assert.equal(g.mp_wake_hold_done(false, undefined, DAY, false), true);
    assert.equal(g.mp_wake_hold_done(false, { wr: 0 }, DAY, false), true);
});

test('the joiner is ready only with the host\'s morning copy applied', () => {
    assert.equal(g.mp_wake_ready_joiner(DAY, DAY, false, false), true);
    assert.equal(g.mp_wake_ready_joiner(DAY - 86400, DAY, false, false), false); // her own new day, no copy asked yet
    assert.equal(g.mp_wake_ready_joiner(DAY, DAY, true, false), false);           // asked, not applied
    assert.equal(g.mp_wake_ready_joiner(DAY, DAY, false, true), false);           // fading in
    assert.equal(g.mp_wake_ready_joiner(undefined, DAY, false, false), false);
});

test('the host jumps for her cooking request of today, forward only', () => {
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', t: 10 * H, cal: DAY }, DAY, 9 * H), 10 * H);
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', t: 10 * H, cal: DAY - 86400 }, DAY, 9 * H), undefined); // yesterday's request
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', t: 8 * H, cal: DAY }, DAY, 9 * H), undefined);           // never back
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', t: 'x', cal: DAY }, DAY, 9 * H), undefined);
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', cal: DAY }, DAY, 9 * H), undefined);
    assert.equal(g.mp_cook_jump_target({ k: 'cjmp', t: 40 * H, cal: DAY }, DAY, 9 * H), 26 * H);           // 2:00 at most
});

test('the same request twice jumps once (idempotent)', () => {
    const ev = { k: 'cjmp', t: 11 * H, cal: DAY };
    let clk = 9 * H;
    const t1 = g.mp_cook_jump_target(ev, DAY, clk);
    if (t1 !== undefined) { clk = t1; }
    assert.equal(g.mp_cook_jump_target(ev, DAY, clk), undefined);
    assert.equal(clk, 11 * H);
});

const DEFAULT = 0, DUMMY = 7;
test('behind the morning screen a free player is held like in the bed wait', () => {
    assert.equal(g.mp_wake_lock_due(false, DEFAULT, DEFAULT), true);
    assert.equal(g.mp_wake_lock_due(true, DEFAULT, DEFAULT), false); // a remark or scene owns the player
    assert.equal(g.mp_wake_lock_due(false, DUMMY, DEFAULT), false);  // already lying (wake-up) or held
});

test('only a hold that locked the player lets her go, and only from Dummy', () => {
    assert.equal(g.mp_wake_unlock_due(true, DUMMY, DUMMY), true);
    assert.equal(g.mp_wake_unlock_due(false, DUMMY, DUMMY), false); // the game's own wake-up Dummy is not ours
    assert.equal(g.mp_wake_unlock_due(true, 3, DUMMY), false);      // a scene took over since
});
