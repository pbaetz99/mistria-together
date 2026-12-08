// Offline test: the file-driven lab hook of the title (mp_lab_title_poll) does nothing unless the lab flag is set (S51 B2 review F1).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const vm = require('node:vm');

function world(lab, content = '{"op":"role","a":"host"}') {
    const calls = { read: 0, del: 0, role: 0 };
    const rt = { lab };
    // MpLab.gml as a whole is not loadable (engine calls); this test takes only the one function out of the source text.
    const src = fs.readFileSync(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpLab.gml'), 'utf8');
    const at = src.indexOf('function mp_lab_title_poll()');
    const fn = src.slice(at, src.indexOf('\n}\n', at) + 3).replace(/\[\$\s*/g, '[');
    const g = vm.createContext({
        __mt_runtime: () => rt, current_time: () => 5000, mp_dir: () => 'd', mp_lab_brief: (v) => v, mt_role: () => 'off', global: {},
        file_exists: () => true, read_text_file: () => { calls.read++; return content; },
        file_delete: () => { calls.del++; }, json_parse: JSON.parse, json_stringify: JSON.stringify, save_text_file: () => {},
        string: String, mp_lab_role: () => { calls.role++; return 'ok'; },
    });
    vm.runInContext(fn, g);
    return { g, calls };
}

test('without the lab flag the command file is neither read nor run nor deleted', () => {
    const { g, calls } = world(false);
    g.mp_lab_title_poll();
    assert.deepEqual(calls, { read: 0, del: 0, role: 0 });
});

test('with the lab flag the file is deleted before it is parsed, so a broken file does not repeat', () => {
    const { g, calls } = world(true, '{broken');
    assert.throws(() => g.mp_lab_title_poll());
    assert.equal(calls.del, 1);
});

test('with the lab flag a role command runs', () => {
    const { g, calls } = world(true);
    g.mp_lab_title_poll();
    assert.equal(calls.role, 1);
});
