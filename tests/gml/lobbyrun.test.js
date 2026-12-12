// Offline tests of the glue mod/gml/MpLobbyRun.gml with stubs for the game (S51 B1): who may set what, what the host's block
// changes, what a role change drops. The pure part is tests in lobby.test.js. Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const dir = path.join(__dirname, '..', '..', 'mod', 'gml');
const SID = 1765180800000;
const ME = 'aaaaaaaaaaaaaaaa';
const HER = 'bbbbbbbbbbbbbbbb';

// A fresh game: role, own rules (host), the partner's state (global.mp_partner), logs.
function game(role, rules = { npc: true, join: 'code', scene_solo: true }) {
    const env = { role, rules, errs: [], logs: [] };
    env.g = load([path.join(dir, 'MpLobby.gml'), path.join(dir, 'MpLobbyRun.gml')], {
        global: { mp_partner: undefined },
        mt_role: () => env.role,
        __mt_runtime: () => ({ rules: env.rules }),
        mp_client_id: () => ME,
        date_current_datetime: () => SID / 86400,
        show_debug_message: (m) => env.logs.push(m),
        mp_prog_err: (what, e) => env.errs.push(what),
        string: (v) => String(v),
    });
    return env;
}
const hostBlock = (rules, over = {}) => ({ v: 1, ph: 'open', sid: SID, seq: 3, rules, kick: '', rdy: true, ...over });
const partner = (lb) => ({ player_id: HER, lb });
const rulesOf = (env) => plain(env.g.global.mp_rules);

test('the joiner takes the rules of the host block, only as far as they are valid', () => {
    const env = game('join');
    env.g.global.mp_partner = partner(hostBlock({ npc: false, scene_solo: 'yes', admin: true }));
    env.g.mt_lobby_run_peer();
    assert.deepEqual(rulesOf(env), { npc: false, join: 'code', scene_solo: false, chat: false, chests: true, unlocks: true });
});

test('a host without a block leaves the joiner with no rules read (mt_rule then gives the defaults)', () => {
    const env = game('join');
    env.g.global.mp_partner = partner(hostBlock({ npc: false })); // she had a block before
    env.g.mt_lobby_run_peer();
    env.g.global.mp_partner = partner(undefined);
    env.g.mt_lobby_run_peer();
    assert.equal(env.g.global.mp_rules, undefined);
});

test('when the host is gone the joiner keeps the rules of his last block, and has none before the first', () => {
    const env = game('join');
    env.g.mt_lobby_run_peer(); // never saw a host
    assert.equal(env.g.global.mp_rules, undefined);
    env.g.global.mp_partner = partner(hostBlock({ scene_solo: true }));
    env.g.mt_lobby_run_peer();
    env.g.global.mp_partner = undefined;
    env.g.mt_lobby_run_peer();
    assert.equal(env.g.global.mp_rules.scene_solo, true);
});

test('a host reads nothing of the rules from a guest block in his own form', () => {
    const env = game('host');
    env.g.mt_lobby_run(); // the host lobby
    const before = plain(env.g.global.mp_lobby_run);
    env.g.global.mp_partner = partner({ v: 1, ph: 'run', sid: 7, seq: 99, rules: { npc: false }, kick: ME, rdy: true, seen: 1 });
    env.g.mt_lobby_run_peer();
    const after = plain(env.g.global.mp_lobby_run);
    assert.equal(after.seq, before.seq);
    assert.equal(after.st === 'run', before.st === 'run');
    assert.equal(env.g.global.mp_rules, undefined);
});

test('a role change drops the lobby and the copied rules', () => {
    const env = game('join');
    env.g.global.mp_partner = partner(hostBlock({ npc: false }));
    env.g.mt_lobby_run_peer();
    assert.equal(env.g.global.mp_rules.npc, false);
    env.g.mt_lobby_run_reset();
    assert.equal(env.g.global.mp_rules, undefined);
    assert.equal(env.g.global.mp_lobby_run, undefined);
    env.role = 'off';
    assert.equal(env.g.mt_lobby_run(), undefined);
    assert.equal(env.g.mt_lobby_run_block(), undefined); // solo: no block, nothing sent
});

test('the head of a world copy: only a joiner takes its rules, and only from the lobby she is in', () => {
    const env = game('host');
    env.g.mt_lobby_run_head_apply({ rules: { npc: false }, sid: SID });
    assert.equal(env.g.global.mp_rules, undefined); // a host ignores it
    const j = game('join');
    j.g.mt_lobby_run_head_apply({ rules: { npc: false, scene_solo: true }, sid: SID });
    assert.deepEqual(rulesOf(j), { npc: false, join: 'code', scene_solo: true, chat: false, chests: true, unlocks: true }); // before her first tick: no lobby id yet
    j.g.global.mp_partner = partner(hostBlock({ npc: true, scene_solo: false }, { sid: SID }));
    j.g.mt_lobby_run_peer();
    j.g.mt_lobby_run_head_apply({ rules: { npc: false, scene_solo: true }, sid: SID - 1000 }); // an older copy
    assert.equal(j.g.global.mp_rules.scene_solo, false);
    j.g.mt_lobby_run_head_apply({ rules: { npc: false, scene_solo: true } }); // no id at all
    assert.equal(j.g.global.mp_rules.scene_solo, false);
    j.g.mt_lobby_run_head_apply({ rules: { npc: true, scene_solo: true }, sid: SID }); // the same lobby
    assert.equal(j.g.global.mp_rules.scene_solo, true);
});

test('the head carries the host rules and the lobby id; the lab switch leaves it out', () => {
    const env = game('host', { npc: false, join: 'code', scene_solo: true });
    assert.deepEqual(plain(env.g.mt_lobby_run_head()), { rules: { npc: false, join: 'code', scene_solo: true, chat: false, chests: true, unlocks: true }, sid: SID });
    env.g.global.mp_lab_noblock = true;
    assert.equal(env.g.mt_lobby_run_head(), undefined);
});

test('a throw inside the lobby glue never reaches the tick: no block, an empty signature, one error line', () => {
    const env = game('host');
    env.rules = undefined; // __mt_runtime().rules missing: mt_rules_clean(undefined) is fine, so break the lobby itself
    env.g.mt_lobby_block = () => { throw new Error('boom'); };
    assert.equal(env.g.mt_lobby_run_block(), undefined);
    assert.equal(env.g.mt_lobby_run_sig(), '');
    env.g.mt_lobby_step = () => { throw new Error('boom'); };
    assert.doesNotThrow(() => env.g.mt_lobby_run_peer());
    assert.ok(env.errs.length >= 2);
});

test('the signature of the block changes with the revision', () => {
    const env = game('host');
    const a = env.g.mt_lobby_run_sig();
    env.g.mt_lobby_run_rules_changed();
    assert.notEqual(env.g.mt_lobby_run_sig(), a);
});
