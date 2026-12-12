// Offline tests of mod/gml/MpChannel.gml (S16b): the memory channel is the default, the files are the fallback at the start and
// while the game runs, and the config key chan_file forces them. The loader's channel core (native/common/channel.c) and the net
// part's side of the memory channel (native/net/chan.c) are played here in a few lines; their own tests are in native/.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpChannel.gml');
const MACROS = Object.fromEntries([...fs.readFileSync(FILE, 'utf8').matchAll(/^#macro\s+(MP_CHAN_\w+)\s+(\d+)/gm)].map((m) => [m[1], Number(m[2])]));
const SEP = '\x1e';

// _o.shim: the loader is there; _o.status: what mp_status.json says (undefined = no file); _o.cfg: the mod's config
function world(_o = {}) {
    const s = {
        now: 1000, shim: _o.shim ?? true, status: 'status' in _o ? _o.status : { host: 'inproc', chan: 'mem', mem: true, hb: 1 }, cfg: _o.cfg ?? {},
        files: {}, steamCalls: [], toNet: [], toGame: [], seq: 0, drop: 0, env: undefined, notes: [], rt: {},
        brokenEnv: false, netTakes: true,
    };
    const stubs = {
        ...MACROS,
        global: {},
        MT_MOD: 'mt',
        current_time: () => s.now,
        show_debug_message: () => {},
        mmapi_log_info: (_m, t) => s.notes.push(t), mmapi_log_warn: (_m, t) => s.notes.push("WARN " + t), mmapi_log_flush: () => { s.flushes = (s.flushes ?? 0) + 1; },
        __mt_runtime: () => { s.rt.config = s.cfg; return s.rt; },
        mp_dir: () => '/mp',
        try_read_json_file: (p) => { if (p !== '/mp/mp_status.json' || !s.status) { return undefined; } if (s.live !== false) { s.status.hb++; } return { ...s.status }; },
        save_text_file: (p, t) => { s.files[p] = t; },
        save_json_file: (p, v) => { s.files[p] = JSON.stringify(v); },
        read_text_file: (p) => s.files[p],
        file_exists: (p) => p in s.files,
        file_delete: (p) => { delete s.files[p]; },
        json_stringify: (v) => JSON.stringify(v),
        string_split: (t, d) => t.split(d),
        string_char_at: (t, i) => t.charAt(i - 1),
        string_copy: (t, i, n) => [...t].slice(i - 1, i - 1 + n).join(''),
        string_delete: (t, i, n) => { const a = [...t]; a.splice(i - 1, n); return a.join(''); },
        string_pos: (sub, t) => t.indexOf(sub) + 1,
        string_digits: (t) => t.replace(/[^0-9]/g, ''),
        string_byte_length: (t) => Buffer.byteLength(t, 'utf8'),
        real: Number,
        min: Math.min,
        array_delete: (a, i, n) => { a.splice(i, n); },
        environment_get_variable: () => (s.brokenEnv ? '' : s.env),
        steam_unlock_achievement: (name) => {
            s.steamCalls.push(name);
            if (!s.shim) { return false; }
            const p = name.slice(6);
            if (p.startsWith('!echo ')) { s.toGame.push(...p.slice(6).split(SEP)); s.seq++; }
            else if (p !== '' && s.netTakes) { s.toNet.push(p); s.seq++; }
            const out = s.toGame.splice(0, 8);
            s.env = SEP + `2|${s.seq}|${s.drop}|${out.length}` + out.map((m) => SEP + m).join('');
            return false;
        },
    };
    const g = load(FILE, stubs);
    // the net part: takes the mod's pieces, puts states together, acks the pieces of a long one
    s.net = { states: [], controls: [], acks: [], part: null };
    s.netTick = () => {
        for (const m of s.toNet.splice(0)) {
            if (m[0] === 'a') { s.net.acks.push(m); continue; }
            const [, k, seq, i, n, bytes] = m.match(/^([sc])(\d+)\.(\d+)\/(\d+)\|([\s\S]*)$/);
            if (k === 'c') { s.net.controls.push(JSON.parse(bytes)); continue; }
            if (+i === 0) { s.net.part = { seq, text: '' }; }
            s.net.part.text += bytes;
            if (+n > 1) { s.toGame.push(`a${seq}.${i}`); }
            if (+i === +n - 1) { s.net.states.push(s.net.part.text); }
        }
    };
    s.remote = (text, seq = 1, pieces = 1) => {
        const step = Math.ceil(text.length / pieces);
        for (let i = 0; i < pieces; i++) { s.toGame.push(`r${seq}.${i}/${pieces}|${text.slice(i * step, (i + 1) * step)}`); }
    };
    s.up = () => { g.mp_chan_pump(); s.now += MACROS.MP_CHAN_TEST_EVERY_MS; g.mp_chan_pump(); assert.equal(g.mp_chan_mode(false), 'mem'); };
    return { g, s };
}

test('default: the memory channel; no file is written, the partner side comes from the slot', () => {
    const { g, s } = world();
    s.up();
    g.mp_chan_put_state('{"t":1}');
    s.netTick();
    assert.deepEqual(s.net.states, ['{"t":1}']);
    assert.equal(s.files['/mp/out.json'], undefined);
    s.remote('{"players":[2]}');
    assert.equal(g.mp_chan_remote(), '{"players":[2]}');
    s.remote('', 2); // no partner any more
    assert.equal(g.mp_chan_remote(), undefined);
    assert.ok(s.notes.some((n) => n.includes('channel: memory')));
});

test('a long state goes in pieces of at most 32 660 bytes with a window of 4; a long partner side is put together and acked', () => {
    const { g, s } = world();
    s.up();
    const big = JSON.stringify({ x: 'ä'.repeat(70000) }); // two bytes a character: cuts between characters
    g.mp_chan_put_state(big);
    assert.equal(s.toNet.length, MACROS.MP_CHAN_WINDOW);
    for (const m of s.toNet) { assert.ok(Buffer.byteLength(m.slice(m.indexOf('|') + 1)) <= MACROS.MP_CHAN_ROOM); }
    for (let k = 0; k < 4; k++) { s.netTick(); g.mp_chan_pump(); }
    assert.equal(s.net.states.at(-1), big);
    const side = 'p'.repeat(90000);
    s.remote(side, 9, 3);
    assert.equal(g.mp_chan_remote(), side);
    s.netTick();
    assert.deepEqual(s.net.acks, ['a9.0', 'a9.1', 'a9.2']);
});

test('the control waits for the self-test, then goes again every second and after a drop', () => {
    const { g, s } = world({ status: undefined });
    g.mp_chan_put_control({ mode: 'host', seq: 4 });
    assert.ok(s.files['/mp/mp_control.json']); // undecided: the file, the net part reads both
    assert.ok(!s.steamCalls.some((c) => c.startsWith('mp|io|c'))); // nothing like a control reached Steam before the self-test
    s.status = { host: 'inproc', chan: 'file', mem: true, hb: 1 }; // chan says the channel in use, mem that the memory channel is there
    s.now += MACROS.MP_CHAN_TEST_EVERY_MS; g.mp_chan_pump(); // first look at the live status
    s.now += MACROS.MP_CHAN_TEST_EVERY_MS; g.mp_chan_pump(); // its heartbeat moved: memory
    s.netTick();
    assert.deepEqual(s.net.controls.map((c) => c.seq), [4]);
    assert.equal(s.files['/mp/mp_control.json'], undefined);
    s.now += 100; g.mp_chan_pump(); s.netTick();
    assert.equal(s.net.controls.length, 1);
    s.now += MACROS.MP_CHAN_CTL_EVERY_MS; g.mp_chan_pump(); s.netTick();
    assert.equal(s.net.controls.length, 2);
    s.drop += 1; s.now += 10; g.mp_chan_pump(); g.mp_chan_pump(); s.netTick();
    assert.equal(s.net.controls.length, 3);
});

test('fallback at the start: no loader -> files, one echo only', () => {
    const { g, s } = world({ shim: false });
    g.mp_chan_put_state('{"t":1}');
    g.mp_chan_put_control({ mode: 'join', seq: 1 });
    assert.equal(g.mp_chan_mode(false), 'file');
    assert.equal(s.files['/mp/out.json'], '{"t":1}');
    assert.ok(s.files['/mp/mp_control.json']);
    assert.equal(s.steamCalls.length, 1);
    s.files['/mp/remote.json'] = '{"players":[]}';
    assert.equal(g.mp_chan_remote(), '{"players":[]}');
    g.mp_chan_remote_forget();
    assert.equal(g.mp_chan_remote(), undefined);
    assert.ok(s.notes.some((n) => n.includes('channel: files')));
});

test('fallback at the start: loader there, net part without the memory channel -> files after the wait or at the first state', () => {
    const a = world({ status: { host: 'inproc', chan: 'file', hb: 1 } });
    for (let k = 0; k * MACROS.MP_CHAN_TEST_EVERY_MS < MACROS.MP_CHAN_TEST_MS; k++) { a.g.mp_chan_pump(); a.s.now += MACROS.MP_CHAN_TEST_EVERY_MS; }
    a.g.mp_chan_pump();
    assert.equal(a.g.mp_chan_mode(false), 'file');
    const b = world({ status: { host: 'inproc', chan: 'file', mem: false, hb: 1 } }); // a net part without the memory channel says so
    b.s.up = null;
    b.g.mp_chan_pump(); b.s.now += MACROS.MP_CHAN_TEST_EVERY_MS; b.g.mp_chan_put_state('{"t":1}');
    assert.equal(b.g.mp_chan_mode(false), 'file');
    assert.equal(b.s.files['/mp/out.json'], '{"t":1}');
});

test('the config key chan_file forces the files: no mp| call at all', () => {
    const { g, s } = world({ cfg: { chan_file: true } });
    g.mp_chan_put_state('{"t":1}');
    g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'file');
    assert.equal(s.steamCalls.length, 0);
    assert.ok(s.notes.some((n) => n.includes('forced') && !n.startsWith('WARN'))); // chosen, not a fault
});

test('fallback while running: the slot breaks -> files, state due at once, control into its file, logged', () => {
    const { g, s } = world();
    s.up();
    g.mp_chan_put_control({ mode: 'host', seq: 7 });
    g.mp_chan_put_state('{"t":1}');
    s.rt.out_sig = 'x';
    s.brokenEnv = true;
    g.mp_chan_pump(); g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'mem'); // two bad slots are not yet a broken channel
    g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'file');
    assert.equal(s.rt.out_sig, undefined);
    assert.equal(JSON.parse(s.files['/mp/mp_control.json']).seq, 7);
    assert.ok(s.notes.some((n) => n.startsWith('WARN channel: files') && n.includes('slot')));
    assert.ok(s.flushes > 0); // in the log at once
    g.mp_chan_put_state('{"t":2}');
    assert.equal(s.files['/mp/out.json'], '{"t":2}');
});

test('fallback while running: the net part takes nothing (slot seq stands still) -> files', () => {
    const { g, s } = world();
    s.up();
    g.mp_chan_put_state('{"t":1}');
    s.netTakes = false;
    for (let k = 2; k <= 4; k++) { g.mp_chan_put_state(`{"t":${k}}`); }
    assert.equal(g.mp_chan_mode(false), 'file');
    g.mp_chan_put_state('{"t":5}'); // the state is due again at once (out_sig) and goes into the file
    assert.equal(s.files['/mp/out.json'], '{"t":5}');
});

test('fallback while running: long states get no acks twice -> files', () => {
    const { g, s } = world();
    s.up();
    const big = 'q'.repeat(200000);
    g.mp_chan_put_state(big);
    s.now += MACROS.MP_CHAN_STALL_MS; g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'mem');
    g.mp_chan_put_state(big);
    s.now += MACROS.MP_CHAN_STALL_MS; g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'file');
});

test('a broken message from the net part does not throw and is counted', () => {
    const { g, s } = world();
    s.up();
    s.toGame.push('rX.0/1|{}', 'r1.5/2|x', 'zzz', 'a.');
    assert.equal(g.mp_chan_remote(), undefined);
    assert.ok(g.mp_chan().bad >= 3);
});

test('a status file of an earlier run (heartbeat stands still) is no net part: files after the wait', () => {
    const { g, s } = world();
    s.live = false;
    for (let k = 0; k * MACROS.MP_CHAN_TEST_EVERY_MS <= MACROS.MP_CHAN_TEST_MS; k++) { g.mp_chan_pump(); s.now += MACROS.MP_CHAN_TEST_EVERY_MS; }
    assert.equal(g.mp_chan_mode(false), 'file');
});

test('the first state does not decide before the net part is up: files meanwhile, memory once its status comes', () => {
    const { g, s } = world({ status: undefined });
    g.mp_chan_put_state('{"t":1}');
    assert.equal(s.files['/mp/out.json'], '{"t":1}');
    assert.equal(g.mp_chan().mode, 'test');
    s.status = { host: 'inproc', chan: 'file', mem: true, hb: 3 };
    s.now += MACROS.MP_CHAN_TEST_EVERY_MS; g.mp_chan_pump();
    s.now += MACROS.MP_CHAN_TEST_EVERY_MS; g.mp_chan_pump();
    assert.equal(g.mp_chan_mode(false), 'mem');
    assert.equal(s.files['/mp/out.json'], undefined); // the files of the wait go, so nothing old lies there
    assert.equal(s.files['/mp/mp_control.json'], undefined);
});

test('fallback while running keeps the partner until remote.json comes (at most a moment), and the falling state goes to the file', () => {
    const { g, s } = world();
    s.up();
    s.remote('{"players":[5]}');
    assert.equal(g.mp_chan_remote(), '{"players":[5]}');
    s.files['/mp/remote.json'] = '{"players":["old run"]}';
    s.netTakes = false;
    g.mp_chan_put_state('{"t":1}'); g.mp_chan_put_state('{"t":2}'); g.mp_chan_put_state('{"t":3}');
    assert.equal(g.mp_chan_mode(false), 'file');
    assert.equal(s.files['/mp/out.json'], '{"t":3}');
    assert.equal(g.mp_chan_remote(), '{"players":[5]}'); // the old run's file went, ours is not there yet
    s.files['/mp/remote.json'] = '{"players":[6]}';
    assert.equal(g.mp_chan_remote(), '{"players":[6]}');
    delete s.files['/mp/remote.json'];
    s.now += 5000;
    assert.equal(g.mp_chan_remote(), undefined);
});

test('a long partner side with too many pieces is dropped and counted', () => {
    const { g, s } = world();
    s.up();
    s.toGame.push('r3.0/100000|x');
    assert.equal(g.mp_chan_remote(), undefined);
    assert.equal(g.mp_chan().part, undefined);
});
