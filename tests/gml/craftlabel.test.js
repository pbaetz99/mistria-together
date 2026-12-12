// Offline test: the partner's crafting scene shows what she does, not "is in a cutscene" (mod/gml/MpPresence.gml, user 12.12.2026).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const g = load(path.join(__dirname, '../../mod/gml/MpPresence.gml'), {}, ['mp_ind_craft_key']);

test('each crafting skill has its own text, anything else says crafting', () => {
    assert.equal(g.mp_ind_craft_key('cooking'), 'ind_craft_cooking');
    assert.equal(g.mp_ind_craft_key('blacksmithing'), 'ind_craft_smithing');
    assert.equal(g.mp_ind_craft_key('woodcrafting'), 'ind_craft_woodworking');
    assert.equal(g.mp_ind_craft_key('none'), 'ind_craft');
    assert.equal(g.mp_ind_craft_key(undefined), 'ind_craft');
});
