// Loads a PURE GML file into Node for offline tests (docs/PLAN-LOBBY.md, section 10). Not the engine: it runs the logic of the
// same source text. Supported: #macro, x[$ key], typeof(), ==/!= (taken strictly, which is narrower than GML), and the builtins
// below. A file tested this way calls no game function, reads no global and has no "==" inside a string.
'use strict';
const fs = require('node:fs');
const vm = require('node:vm');

// JSON null is a pointer in this engine, not undefined (see mp_apply_player_events).
const gmlTypeof = (v) => v === undefined ? 'undefined' : v === null ? 'ptr' : Array.isArray(v) ? 'array'
    : typeof v === 'boolean' ? 'bool' : typeof v === 'object' ? 'struct' : typeof v;

const builtins = {
    gml_typeof: gmlTypeof,
    is_struct: (v) => gmlTypeof(v) === 'struct',
    is_string: (v) => typeof v === 'string',
    array_length: (a) => a.length,
    array_contains: (a, v) => a.includes(v),
    array_push: (a, v) => { a.push(v); },
    string: (v) => String(v),
    struct_get_names: (s) => Object.keys(s),
    string_length: (s) => [...s].length,
    floor: Math.floor,
    max: Math.max,
    mt_is_number: (v) => typeof v === 'number', // MpMenu.gml
};

// _path: one file or an array (they share one context); _stubs: game functions and globals the file calls (the glue files).
function load(_path, _stubs = {}) {
    const ctx = vm.createContext({ ...builtins, ..._stubs });
    for (const path of [].concat(_path)) { run(path, ctx); }
    return ctx;
}

function run(path, ctx) {
    const src = fs.readFileSync(path, 'utf8')
        .replace(/^#macro\s+(\w+)\s+(.*)$/gm, 'var $1 = $2')
        .replace(/\[\$\s*/g, '[')
        .replace(/\btypeof\s*\(/g, 'gml_typeof(')
        .replace(/([^=!<>])==(?!=)/g, '$1===')
        .replace(/!=(?!=)/g, '!==');
    vm.runInContext(src, ctx, { filename: path });
}

// Values built inside the loaded file belong to another realm; compare them through this.
const plain = (v) => v === undefined ? undefined : JSON.parse(JSON.stringify(v));

module.exports = { load, plain };
