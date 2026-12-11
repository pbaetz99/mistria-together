'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');
const file = path.join(__dirname, '../../mod/gml/MpPet.gml');

function install(stubs = {}) {
    const apart = Number(require('node:fs').readFileSync(file, 'utf8').match(/#macro MP_PET_APART (\d+)/)[1]);
    return load(file, { point_distance: (x1, y1, x2, y2) => Math.hypot(x2 - x1, y2 - y1), MP_PET_APART: apart, ...stubs }, ['mp_pet_apart', 'mp_pet_retime']);
}

test('the partner pet steps aside when both games put their pet on the same native spot', () => {
    const g = install();
    // bed, dish, job post and farm door are one spot in both games (obj_pet.gml default_initialization)
    const x = g.mp_pet_apart(400, 300, 400, 300);
    assert.ok(Math.abs(x - 400) >= g.MP_PET_APART);
    assert.ok(Math.abs(g.mp_pet_apart(405, 302, 400, 300) - 400) >= g.MP_PET_APART);
    assert.ok(Math.abs(g.mp_pet_apart(395, 302, 400, 300) - 400) >= g.MP_PET_APART);
    // lab 10 in the rain: the two cats 10 px across and 13 px down from each other, half inside each other
    assert.ok(Math.abs(g.mp_pet_apart(245, 232, 255, 219) - 255) >= g.MP_PET_APART);
});

test('a partner pet away from the own pet keeps its place', () => {
    const g = install();
    assert.equal(g.mp_pet_apart(460, 300, 400, 300), 460);
    assert.equal(g.mp_pet_apart(400, 340, 400, 300), 400);
});

test('after the world copy moves the clock, the pet plans its day for the new time as on load', () => {
    const calls = [];
    const pet = { unlocked: () => true, serialize: () => ({ variant: 'cat_tabby' }), deserialize: (d, t) => calls.push([d.variant, t]) };
    const g = install({ PET: pet, CLOCK: { time: 24026 } });
    g.mp_pet_retime();
    assert.deepEqual(calls, [['cat_tabby', 24026]]);
    const none = install({ PET: undefined, CLOCK: { time: 1 } });
    none.mp_pet_retime(); // no pet yet: nothing to plan
    const locked = install({ PET: { ...pet, unlocked: () => false }, CLOCK: { time: 1 } });
    locked.mp_pet_retime();
    assert.equal(calls.length, 1);
});
