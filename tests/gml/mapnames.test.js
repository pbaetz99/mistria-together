// Offline tests of mp_map_names (mod/gml/MpMap.gml): the name plate on a map icon comes from the game's own sprite of that person.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const world = (over = {}) => ({
    NpcId: { LEN: 4 },
    npc_is_unlocked: (i) => i !== 2,
    NPCS: [{ has_met: () => true }, { has_met: () => false }, { has_met: () => true }, { has_met: () => true }],
    NPC_PROTOTYPES: [{ name: 'n0' }, { name: 'n1' }, { name: 'n2' }, { name: 'n3' }],
    get_small_npc_icon: (i) => 100 + i,
    local_get: (k) => 'Name of ' + k,
    spr_ui_generic_icon_npc_small_player: 7,
    ARI: { name: 'Ari', children: [undefined, { name: 'Kid', get_small_icon: () => 300 }] },
    PET: { unlocked: () => true, name: 'Rex', variant: 'v' },
    PET_PROTOTYPE: { variants: { get: () => ({ map_icon: 200 }) } },
    string: String,
    show_debug_message: () => {},
    array_length: (a) => a.length,
    ...over,
});
const names = (over) => plain(load(path.join(__dirname, '../../mod/gml/MpMap.gml'), world(over), ['mp_map_names']).mp_map_names());

test('met and unlocked villagers, the player, the pet and the children get their names', () => {
    assert.deepEqual(names(), { 100: 'Name of n0', 103: 'Name of n3', 7: 'Ari', 200: 'Rex', 300: 'Kid' });
});

test('a villager not met yet stays unnamed (its icon is the shared question mark)', () => {
    assert.equal(names()[101], undefined);
});

test('no pet and no children add nothing', () => {
    const n = names({ PET: { unlocked: () => false }, ARI: { name: 'Ari', children: [undefined, undefined] } });
    assert.deepEqual(n, { 100: 'Name of n0', 103: 'Name of n3', 7: 'Ari' });
});

test('one bad entry does not take the others down', () => {
    const n = names({ get_small_npc_icon: (i) => { if (i === 0) { throw new Error('x'); } return 100 + i; } });
    assert.equal(n[103], 'Name of n3');
    assert.equal(n[7], 'Ari');
});
