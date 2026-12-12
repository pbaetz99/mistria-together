// Offline test: a world copy left by an aborted join session is dropped when the title comes up outside a join (mod/gml/MpTitle.gml).
// Lab 12.12.2026: her solo Continue loaded her backup as a joiner and applied a copy from 08.12., then went back to the title.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

function title(files) {
    const deleted = [];
    const g = load(path.join(__dirname, '../../mod/gml/MpTitle.gml'), {
        mp_dir: () => '/mp',
        file_exists: (p) => files.includes(p),
        file_delete: (p) => { deleted.push(p); },
        show_debug_message: () => {},
    }, ['mt_title_drop_stale_copy']);
    return { g, deleted };
}

test('a leftover world copy is deleted', () => {
    const { g, deleted } = title(['/mp/mp_apply_world']);
    g.mt_title_drop_stale_copy();
    assert.deepEqual(deleted, ['/mp/mp_apply_world']);
});

test('nothing to delete without a copy', () => {
    const { g, deleted } = title([]);
    g.mt_title_drop_stale_copy();
    assert.deepEqual(deleted, []);
});
