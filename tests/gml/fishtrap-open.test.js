// Offline test of the host's claim for her fish trap opening (MpProgress.gml, lab 11.12.2026: catch must drop at her feet).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

function host(time, rarity, stamp) {
    const env = {
        global: { mp_ftrap_open_claim: undefined },
        CALENDAR: { time },
        days: (n) => n * 100,
        FISH_TRAP_RARITY: rarity,
        FISH_TRAP_TIMESTAMP: stamp,
    };
    const g = load(path.join(__dirname, '../../mod/gml/MpProgress.gml'), env,
        ['mp_prog_ftrap_sig', 'mp_prog_ftrap_open_claim', 'mp_prog_ftrap_request_open']);
    return { g, env };
}

test('a ready trap is claimed once and cleared, the rarity goes to her', () => {
    const { g } = host(500, 'rare', 300);
    assert.equal(g.mp_prog_ftrap_request_open(), 'rare');
    assert.equal(g.FISH_TRAP_TIMESTAMP, undefined);
    assert.equal(g.FISH_TRAP_RARITY, undefined);
    assert.equal(g.mp_prog_ftrap_request_open(), undefined);
});

test('a trap baited less than a day ago is not opened', () => {
    const { g } = host(350, 'common', 300);
    assert.equal(g.mp_prog_ftrap_request_open(), undefined);
    assert.equal(g.FISH_TRAP_TIMESTAMP, 300);
});

test('an empty trap is not opened', () => {
    assert.equal(host(500, undefined, undefined).g.mp_prog_ftrap_request_open(), undefined);
});
