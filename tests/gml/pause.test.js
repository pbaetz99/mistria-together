// Offline tests of mod/gml/MpPause.gml: the host's Esc menu pauses the joiner too, her own menus pause nothing shared.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const MENU = 4;
const stubs = {
    PauseStatus: { MENU, CUTSCENE: 1 },
    set_flag: (v, f) => v | f,
    remove_flag: (v, f) => v & ~f,
};
const g = load(path.join(__dirname, '../../mod/gml/MpPause.gml'), stubs, ['mp_pause_host_says', 'mp_pause_next', 'mp_pause_partner_says']);

test('only the host\'s own pz counts as a pause', () => {
    assert.equal(g.mp_pause_host_says({ whost: true, pz: true }), true);
    assert.equal(g.mp_pause_host_says({ whost: true, pz: false }), false);
    assert.equal(g.mp_pause_host_says({ whost: true }), false);
    assert.equal(g.mp_pause_host_says({ whost: false, pz: true }), false); // a guest's pz is never read
    assert.equal(g.mp_pause_host_says({ whost: true, pz: 1 }), false);
    assert.equal(g.mp_pause_host_says(undefined), false);
});

test('the host\'s pause sets the menu flag and remembers that it did', () => {
    const r = g.mp_pause_next(0, true, false, false);
    assert.deepEqual([r.status, r.held], [MENU, true]);
});

test('the end of the host\'s pause takes the flag back only if we set it', () => {
    assert.deepEqual(plain(g.mp_pause_next(MENU, false, true, false)), { status: 0, held: false });
    assert.equal(g.mp_pause_next(MENU, false, false, false).status, MENU); // her own menu's flag is not ours to remove
});

test('the end of the host\'s pause keeps the flag while her own menu is open', () => {
    assert.deepEqual(plain(g.mp_pause_next(MENU, false, true, true)), { status: MENU, held: false });
});

test('other flags stay as they are', () => {
    assert.equal(g.mp_pause_next(1, true, false, false).status, 1 | MENU);
    assert.equal(g.mp_pause_next(1 | MENU, false, true, false).status, 1);
});

test('the error release keeps a pause owned by the joiner\'s open menu', () => {
    const state = {
        global: { mp_pz_held: true },
        PAUSE_STATUS: MENU,
        PauseStatus: { MENU },
        remove_flag: (value, flag) => value & ~flag,
        mp_pause_own_menu: () => true,
    };
    const release = load(path.join(__dirname, '../../mod/gml/MpPause.gml'), state, ['mp_pause_release']);
    release.mp_pause_release();
    assert.equal(state.global.mp_pz_held, false);
    assert.equal(release.PAUSE_STATUS, MENU);
});

test('the error release removes the host pause when the joiner has no pausing menu', () => {
    const state = {
        global: { mp_pz_held: true },
        PAUSE_STATUS: MENU,
        PauseStatus: { MENU },
        remove_flag: (value, flag) => value & ~flag,
        mp_pause_own_menu: () => false,
    };
    const release = load(path.join(__dirname, '../../mod/gml/MpPause.gml'), state, ['mp_pause_release']);
    release.mp_pause_release();
    assert.equal(state.global.mp_pz_held, false);
    assert.equal(release.PAUSE_STATUS, 0);
});

test('the host stops his clock only on the joiner\'s own pz', () => {
    assert.equal(g.mp_pause_partner_says({ whost: false, pz: true }), true);
    assert.equal(g.mp_pause_partner_says({ pz: true }), true);
    assert.equal(g.mp_pause_partner_says({ whost: true, pz: true }), false); // never his own state
    assert.equal(g.mp_pause_partner_says({ whost: false, pz: false }), false);
    assert.equal(g.mp_pause_partner_says(undefined), false);
});

// The HUD dot (mp_indicator_kind, MpPresence.gml) says "paused" on both sides: her Esc menu stops his clock too (lab 5.5.11).
const ind = load(path.join(__dirname, '../../mod/gml/MpPresence.gml'), {
    mt_indicator_enabled: () => true, instance_exists: () => true, obj_ari: 1, has_flag: () => false, PAUSE_STATUS: 0, PauseStatus: { CUTSCENE: 1 },
    mp_presence_state: () => ({ cur: 1 }), global: {},
    mp_pause_host_says: g.mp_pause_host_says, mp_pause_partner_says: g.mp_pause_partner_says,
}, ['mp_indicator_kind']);
const kind = (p) => { ind.global.mp_partner = p; return ind.mp_indicator_kind(); };

test('the dot says paused when either player has the Esc menu open', () => {
    assert.equal(kind({ whost: true, pz: true }), 'pause');  // she sees his pause
    assert.equal(kind({ whost: false, pz: true }), 'pause'); // he sees hers
    assert.equal(kind({ whost: false, pz: false }), 'up');
});
