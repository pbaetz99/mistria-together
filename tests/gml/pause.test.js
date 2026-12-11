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
const g = load(path.join(__dirname, '../../mod/gml/MpPause.gml'), stubs, ['mp_pause_host_says', 'mp_pause_next']);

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
