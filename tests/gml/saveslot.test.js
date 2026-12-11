'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

test('companion data follows the save slot and the generation in the archive', () => {
    const files = new Map(), facts = new Map();
    let next = 0;
    const g = load(path.join(__dirname, '../../mod/gml/MpSaveSlot.gml'), {
        MT_MOD: 'mod',
        mmapi_modsave_prefix: (s) => s,
        mmapi_mod_data_dir: () => '/data',
        directory_exists: () => true,
        file_exists: (p) => files.has(p),
        file_delete: (p) => files.delete(p),
        file_rename(from, to) {
            assert.equal(files.has(to), false);
            files.set(to, files.get(from));
            files.delete(from);
        },
        mp_random_hex: () => String(++next),
        save_json_file: (p, value) => files.set(p, plain(value)),
        try_read_json_file: (p) => files.get(p),
        T2R: { write: (fact, id) => facts.set(fact, id) },
    });
    const kind = 'pet-feed', fact = 'generation', slot = 'one';
    assert.equal(g.mp_slot_write(slot, kind, fact, { count: 1 }), true);
    const first = facts.get(fact);
    assert.equal(g.mp_slot_write(slot, kind, fact, { count: 2 }), true);
    const second = facts.get(fact);
    assert.equal(g.mp_slot_write(slot, kind, fact, { count: 3 }), true);
    assert.equal(g.mp_slot_write(slot, kind, fact, { count: 4 }), true);
    const rows = g.mp_slot_generations(slot, kind);
    assert.equal(rows.length, 3);
    assert.deepEqual(g.mp_slot_pick(rows, second), { count: 2 });
    assert.deepEqual(g.mp_slot_pick(rows, facts.get(fact)), { count: 4 });
    assert.equal(g.mp_slot_pick(rows, first), undefined);
    assert.equal(g.mp_slot_pick(g.mp_slot_generations('two', kind), second), undefined);
});
