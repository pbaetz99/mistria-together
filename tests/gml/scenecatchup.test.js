// Offline test of mod/gml/MpSceneCatchup.gml: a catch-up entry carries the field q that the normal scene request reads
// (lab 11.12.2026: the joiner's game stopped with 'no such field "q"' when the game's own trigger fired first).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

function setup(due = []) {
    const global = { mp_due_box: { l: due } };
    const stubs = {
        global, MP_DUE_LOAD_MAX: 8,
        LocationId: { Farm: 32 },
        CUTSCENES: { get: () => ({}) },
        mp_scene_played: () => false,
        mp_scene_id: () => '',
        mp_scene_due_find: (sc) => global.mp_due_box.l.find((d) => d.sc === sc),
    };
    const g = load(path.join(__dirname, '../../mod/gml/MpSceneCatchup.gml'), stubs, ['mp_scene_catchup_room', 'mp_scene_catchup_note']);
    return { g, global };
}

test('a new catch-up entry has a q field, so reading it never fails', () => {
    const { g, global } = setup();
    g.mp_scene_catchup_note('post_earth_seal');
    assert.equal(global.mp_due_box.l.length, 1);
    const e = global.mp_due_box.l[0];
    assert.ok('q' in e);
    assert.equal(e.q, undefined);
    assert.equal(e.replay, true);
});

test('an entry that exists keeps its place and loses its quest', () => {
    const { g, global } = setup([{ sc: 'post_earth_seal', loc: 1, q: 'x', replay: false }]);
    g.mp_scene_catchup_note('post_earth_seal');
    assert.equal(global.mp_due_box.l.length, 1);
    assert.equal(global.mp_due_box.l[0].q, undefined);
    assert.equal(global.mp_due_box.l[0].replay, true);
});
