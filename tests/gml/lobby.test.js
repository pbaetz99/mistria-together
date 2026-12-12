// Offline tests of mod/gml/MpLobby.gml (docs/PLAN-LOBBY.md). Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpLobby.gml'));
const DEFAULTS = { npc: true, join: 'code', scene_solo: false, chat: false, chests: true, unlocks: true }; // what holds without a block (an older host)
const ME = 'aaaaaaaaaaaaaaaa';
const HER = 'bbbbbbbbbbbbbbbb';
const SID = 1765180800000; // the lobby's id: the time the host opened it

const hostBlock = (over = {}) => g.mt_lobby_read({ v: 1, ph: 'open', sid: SID, seq: 1, rules: {}, kick: '', ...over }, true);
const guestBlock = (over = {}) => g.mt_lobby_read({ v: 1, rdy: false, seen: 1, sid: SID, ...over }, false);
const peer = (lb, over = {}) => ({ t: 'peer', here: true, got: true, pid: HER, me: ME, lb, ...over });
const host = () => g.mt_lobby_new('host', SID);
const run = (l, ...evs) => evs.reduce((s, ev) => g.mt_lobby_step(s, ev), l);

// ---------------------------------------------------------------- rules from the partner

test('rules fall back to the defaults when the partner sends no struct', () => {
    for (const raw of [undefined, null, 7, 'x', [], true]) {
        assert.deepEqual(plain(g.mt_rules_clean(raw)), DEFAULTS);
    }
});

test('rules take a valid switch and a valid choice', () => {
    assert.deepEqual(plain(g.mt_rules_clean({ npc: false, join: 'partner' })), { npc: false, join: 'partner', scene_solo: false, chat: false, chests: true, unlocks: true });
});

test('rules drop keys the table does not know', () => {
    const out = plain(g.mt_rules_clean({ npc: false, admin: true, __proto__x: 1, rules: { npc: true } }));
    assert.deepEqual(out, { npc: false, join: 'code', scene_solo: false, chat: false, chests: true, unlocks: true });
});

test('rules keep the default for a value of the wrong type or outside the choices', () => {
    for (const bad of [1, 0, 'true', null, {}, []]) {
        assert.equal(g.mt_rules_clean({ npc: bad }).npc, true, 'npc ' + JSON.stringify(bad));
    }
    for (const bad of [5, true, null, 'everyone', 'x'.repeat(10000), ['partner']]) {
        assert.equal(g.mt_rules_clean({ join: bad }).join, 'code', 'join ' + JSON.stringify(bad).slice(0, 20));
    }
});

test('rules come back as a new struct every time and leave the input alone', () => {
    const raw = { npc: false, extra: 1 };
    const a = g.mt_rules_clean(raw);
    a.npc = true;
    a.join = 'partner';
    assert.deepEqual(raw, { npc: false, extra: 1 });
    assert.deepEqual(plain(g.mt_rules_clean(undefined)), DEFAULTS);
});

test('scene_solo is a switch that is off without a block and holds the host value when he sends one', () => {
    assert.equal(g.mt_rules_clean(undefined).scene_solo, false);
    assert.equal(g.mt_rules_clean({ scene_solo: true }).scene_solo, true);
    for (const bad of [1, 'true', null, {}, []]) {
        assert.equal(g.mt_rules_clean({ scene_solo: bad }).scene_solo, false, JSON.stringify(bad));
    }
});

// ---------------------------------------------------------------- the host's rules in his own config

test('a host without rule keys in his config gets the default of a new host, which is not the default without a block', () => {
    assert.deepEqual(plain(g.mt_rules_from_config({})), { npc: true, join: 'code', scene_solo: true, chat: true, chests: true, unlocks: true });
    for (const raw of [undefined, null, 5, 'x', []]) {
        assert.deepEqual(plain(g.mt_rules_from_config(raw)), { npc: true, join: 'code', scene_solo: true, chat: true, chests: true, unlocks: true });
    }
});

test('the host config is read per key, a wrong type falls back to the default of a new host', () => {
    assert.deepEqual(plain(g.mt_rules_from_config({ npc_sync3: false, scene_solo: false })), { npc: false, join: 'code', scene_solo: false, chat: true, chests: true, unlocks: true });
    assert.deepEqual(plain(g.mt_rules_from_config({ npc_sync3: 'no', scene_solo: 0 })), { npc: true, join: 'code', scene_solo: true, chat: true, chests: true, unlocks: true });
    assert.equal(g.mt_rules_from_config({ chests_anywhere: false }).chests, false); // 5.5 config key of the host's chest switch
    assert.equal(g.mt_rules_from_config({ share_unlocks: false }).unlocks, false); // 5.5.12 config key of the host's recipes-and-cosmetics switch
});

test('the join right has no config key before the hard join right exists', () => {
    assert.equal(g.mt_rules_from_config({ join: 'partner', join_right: 'partner' }).join, 'code');
});

test('rules go back into the config under their config keys, nothing else', () => {
    assert.deepEqual(plain(g.mt_rules_to_config({ npc: false, join: 'partner', scene_solo: true })), { npc_sync3: false, scene_solo: true, chat: false, chests_anywhere: true, share_unlocks: true });
    assert.deepEqual(plain(g.mt_rules_to_config(undefined)), { npc_sync3: true, scene_solo: false, chat: false, chests_anywhere: true, share_unlocks: true }); // clean rules: the default without a block
});

// ---------------------------------------------------------------- the block from the partner

test('a block without a usable version does not exist', () => {
    for (const raw of [undefined, null, 'lb', 3, [], {}, { v: 0 }, { v: '1' }, { v: null }, { v: true }]) {
        assert.equal(g.mt_lobby_read(raw, true), undefined, JSON.stringify(raw));
        assert.equal(g.mt_lobby_read(raw, false), undefined, JSON.stringify(raw));
    }
});

test('the host block carries phase, rule revision, cleaned rules and the removed player', () => {
    const lb = g.mt_lobby_read({ v: 1, ph: 'start', sid: SID, seq: 4, rules: { npc: false, zz: 1 }, kick: HER, rdy: true }, true);
    assert.deepEqual(plain(lb), { v: 1, rdy: true, ph: 'start', sid: SID, seq: 4, rules: { npc: false, join: 'code', scene_solo: false, chat: false, chests: true, unlocks: true }, kick: HER });
});

test('a host block with a phase this build does not know does not exist', () => {
    for (const ph of [undefined, null, 'paused', 1, '']) {
        assert.equal(g.mt_lobby_read({ v: 1, ph, sid: SID, seq: 1 }, true), undefined, String(ph));
    }
});

test('odd values in a host block become harmless defaults', () => {
    assert.equal(hostBlock({ seq: -3 }).seq, 0);
    assert.equal(hostBlock({ seq: 'x' }).seq, 0);
    assert.equal(hostBlock({ seq: null }).seq, 0);
    assert.equal(hostBlock({ seq: 2.9 }).seq, 2);
    assert.equal(hostBlock({ kick: 5 }).kick, '');
    assert.equal(hostBlock({ kick: null }).kick, '');
    assert.equal(hostBlock({ kick: 'x'.repeat(33) }).kick, '');
    assert.equal(hostBlock({ rdy: 1 }).rdy, false);
    assert.deepEqual(plain(hostBlock({ rules: 'on' }).rules), DEFAULTS);
});

test('a guest block carries only ready and the rule revision she saw', () => {
    const lb = g.mt_lobby_read({ v: 1, rdy: true, seen: 3, sid: SID, ph: 'run', seq: 99, rules: { npc: false }, kick: ME }, false);
    assert.deepEqual(plain(lb), { v: 1, rdy: true, seen: 3, sid: SID });
});

test('a guest block without a usable revision has seen nothing', () => {
    assert.equal(guestBlock({ seen: 'x' }).seen, -1);
    assert.equal(guestBlock({ seen: null }).seen, -1);
    assert.equal(guestBlock({ rdy: 'yes' }).rdy, false);
});

test('numbers that would not survive the way back become harmless defaults', () => {
    for (const bad of [Infinity, -Infinity, NaN, 1e300, -1, '@@nan$$', '@@infinity$$', '@i64@1$i64$']) {
        assert.equal(hostBlock({ seq: bad }).seq, 0, 'seq ' + bad);
        assert.equal(guestBlock({ seen: bad }).seen, -1, 'seen ' + bad);
        assert.equal(guestBlock({ sid: bad }).sid, 0, 'sid ' + bad);
        assert.equal(hostBlock({ sid: bad }), undefined, 'host sid ' + bad);
    }
});

test('a host block without a usable lobby id does not exist', () => {
    for (const sid of [undefined, null, 'x', 0, {}]) {
        assert.equal(hostBlock({ sid }), undefined, String(sid));
    }
    assert.equal(hostBlock({ sid: SID + 0.9 }).sid, SID);
});

// ---------------------------------------------------------------- host

test('the lobby id comes from the caller, the rule revision starts at one', () => {
    const l = host();
    assert.equal(l.sid, SID);
    assert.equal(l.seq, 1);
    for (const bad of [undefined, null, 'x', 0, -5, Infinity, NaN]) {
        assert.equal(g.mt_lobby_new('host', bad).sid, 1, String(bad));
    }
    assert.equal(g.mt_lobby_new('join', SID).sid, -1);
});

test('ready from an earlier lobby does not count in a reopened one', () => {
    const stale = guestBlock({ rdy: true, seen: 1, sid: SID - 5000 });
    const l = run(host(), peer(stale));
    assert.equal(l.st, 'gather');
    assert.equal(g.mt_lobby_can_start(l), false);
    assert.equal(g.mt_lobby_can_start(run(host(), peer(guestBlock({ rdy: true, seen: 1, sid: undefined })))), false);
});

test('a removed guest stays out when the read of her id fails', () => {
    const l = run(host(), peer(guestBlock({ rdy: true })), { t: 'kick', pid: HER });
    for (const pid of [undefined, null, 7]) {
        const still = run(l, peer(guestBlock({ rdy: true }), { pid }));
        assert.equal(still.st, 'alone', String(pid));
        assert.equal(still.here, false, String(pid));
        assert.equal(still.kick, HER, String(pid));
    }
});

test('a host alone may start, his block says the lobby is open', () => {
    const l = host();
    assert.equal(l.st, 'alone');
    assert.equal(g.mt_lobby_can_start(l), true);
    assert.deepEqual(plain(g.mt_lobby_block(l, DEFAULTS)), { v: 1, rdy: true, ph: 'open', sid: SID, seq: 1, rules: DEFAULTS, kick: '' });
});

test('the host block carries only clean rules, like the reader would make them', () => {
    const raw = { npc: 'yes', evil: 1, join: 'anyone' };
    assert.deepEqual(plain(g.mt_lobby_block(host(), raw)).rules, DEFAULTS);
    assert.deepEqual(plain(g.mt_lobby_block(host(), { npc: false, join: 'partner', evil: 1 })).rules, { npc: false, join: 'partner', scene_solo: false, chat: false, chests: true, unlocks: true });
    assert.deepEqual(plain(g.mt_lobby_block(host(), undefined)).rules, DEFAULTS);
});

test('a guest who is not ready locks the start and says why', () => {
    const l = run(host(), peer(guestBlock()));
    assert.equal(l.st, 'gather');
    assert.equal(g.mt_lobby_can_start(l), false);
    const after = run(l, { t: 'start' });
    assert.equal(after.st, 'gather');
    assert.equal(after.why, 'not_ready');
});

test('the host starts once the guest is ready on the current rules', () => {
    const l = run(host(), peer(guestBlock({ rdy: true, seen: 1 })));
    assert.equal(g.mt_lobby_can_start(l), true);
    const after = run(l, { t: 'start' });
    assert.equal(after.st, 'start');
    assert.equal(after.why, '');
    assert.equal(g.mt_lobby_block(after, DEFAULTS).ph, 'start');
});

test('ready on older rules does not count', () => {
    const l = run(host(), { t: 'rules' }, peer(guestBlock({ rdy: true, seen: 1 })));
    assert.equal(l.seq, 2);
    assert.equal(g.mt_lobby_can_start(l), false);
});

test('changing a rule raises the revision and takes the guest back to not ready', () => {
    const l = run(host(), peer(guestBlock({ rdy: true, seen: 1 })), { t: 'rules' });
    assert.equal(l.seq, 2);
    assert.equal(g.mt_lobby_can_start(l), false);
    assert.equal(g.mt_lobby_can_start(run(l, peer(guestBlock({ rdy: true, seen: 2 })))), true);
});

test('a guest who leaves or never had a block leaves the host alone', () => {
    const l = run(host(), peer(guestBlock({ rdy: true })));
    assert.equal(run(l, peer(undefined, { here: false })).st, 'alone');
    assert.equal(run(l, peer(undefined)).st, 'alone');
    assert.equal(run(host(), peer(undefined)).st, 'alone');
});

test('a host block in the guest seat is not a ready guest', () => {
    const l = run(host(), peer(hostBlock({ rdy: true })));
    assert.equal(g.mt_lobby_can_start(l), false);
});

test('a removed guest does not count until her state was gone once', () => {
    const l = run(host(), peer(guestBlock({ rdy: true })), { t: 'kick', pid: HER });
    assert.equal(l.st, 'alone');
    assert.equal(l.kick, HER);
    assert.equal(g.mt_lobby_block(l, DEFAULTS).kick, HER);
    const still = run(l, peer(guestBlock({ rdy: true })));
    assert.equal(still.st, 'alone');
    assert.equal(still.kick, HER);
    const gone = run(still, peer(undefined, { here: false }));
    assert.equal(gone.kick, '');
    assert.equal(run(gone, peer(guestBlock())).st, 'gather');
});

test('removing someone needs an id', () => {
    const l = run(host(), peer(guestBlock()));
    for (const pid of [undefined, '', 7, null]) {
        const after = run(l, { t: 'kick', pid });
        assert.equal(after.st, 'gather');
        assert.equal(after.kick, '');
    }
});

test('a removal the reader would drop is not made: the id is at most 32 characters', () => {
    const l = run(host(), peer(guestBlock()));
    const long = run(l, { t: 'kick', pid: 'x'.repeat(33) });
    assert.equal(long.kick, '');
    assert.equal(long.st, 'gather');
    assert.equal(run(l, { t: 'kick', pid: 'x'.repeat(32) }).kick, 'x'.repeat(32));
});

test('another player is not locked out by a removal', () => {
    const l = run(host(), { t: 'kick', pid: HER });
    assert.equal(run(l, peer(guestBlock(), { pid: 'cccccccccccccccc' })).st, 'gather');
});

test('start leads into the world, back from the save choice reopens the lobby', () => {
    const started = run(host(), { t: 'start' });
    assert.equal(started.st, 'start');
    assert.equal(run(started, { t: 'back' }).st, 'alone');
    const world = run(started, { t: 'world' });
    assert.equal(world.st, 'run');
    assert.equal(g.mt_lobby_block(world, DEFAULTS).ph, 'run');
});

test('back from the save choice with a guest who is not ready keeps the start locked', () => {
    const l = run(host(), peer(guestBlock({ rdy: true })), { t: 'start' }, peer(guestBlock()), { t: 'back' });
    assert.equal(l.st, 'gather');
    assert.equal(g.mt_lobby_can_start(l), false);
});

test('a running session stays running while a guest comes, goes or is removed', () => {
    const world = run(host(), { t: 'start' }, { t: 'world' });
    assert.equal(run(world, peer(guestBlock())).st, 'run');
    assert.equal(run(world, peer(undefined, { here: false })).st, 'run');
    assert.equal(run(world, { t: 'start' }).st, 'run');
    assert.equal(run(world, { t: 'back' }).st, 'run');
    const kicked = run(world, { t: 'kick', pid: HER });
    assert.equal(kicked.st, 'run');
    assert.equal(kicked.kick, HER);
});

test('the world event only counts after start', () => {
    assert.equal(run(host(), { t: 'world' }).st, 'alone');
});

// ---------------------------------------------------------------- joiner

test('a joiner looks for the farm and sends nothing', () => {
    const l = g.mt_lobby_new('join');
    assert.equal(l.st, 'seek');
    assert.equal(g.mt_lobby_block(l, DEFAULTS), undefined);
    assert.equal(g.mt_lobby_can_start(l), false);
});

test('a host without a block means the flow of today', () => {
    const l = run(g.mt_lobby_new('join'), peer(undefined));
    assert.equal(l.st, 'legacy');
    assert.equal(g.mt_lobby_block(l, DEFAULTS), undefined);
    assert.equal(run(l, peer(hostBlock())).st, 'gather');
});

test('connected but no state of the host read yet is still looking, not the flow of today', () => {
    for (const got of [false, undefined, 1, 'yes']) {
        const l = run(g.mt_lobby_new('join'), peer(undefined, { got }));
        assert.equal(l.st, 'seek', String(got));
        assert.equal(g.mt_lobby_world_ok(l, SID), false, String(got));
    }
    const lobby = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true });
    assert.equal(run(lobby, peer(undefined, { got: false })).st, 'seek');
});

test('she starts only on a world copy of the lobby she is in', () => {
    const j = (ph) => run(g.mt_lobby_new('join'), peer(hostBlock({ ph })));
    for (const ph of ['start', 'run']) {
        assert.equal(g.mt_lobby_world_ok(j(ph), SID), true, ph);
        for (const old of [SID - 5000, undefined, null, 0, -1, String(SID)]) {
            assert.equal(g.mt_lobby_world_ok(j(ph), old), false, ph + ' ' + String(old));
        }
    }
    assert.equal(g.mt_lobby_world_ok(j('open'), SID), false);
    assert.equal(g.mt_lobby_world_ok(g.mt_lobby_new('join'), -1), false);
    assert.equal(g.mt_lobby_world_ok(run(j('run'), peer(hostBlock({ kick: ME }))), SID), false);
    assert.equal(g.mt_lobby_world_ok(run(host(), { t: 'start' }, { t: 'world' }), SID), false);
});

test('an older host without a block starts her on any copy, as today', () => {
    const l = run(g.mt_lobby_new('join'), peer(undefined));
    assert.equal(g.mt_lobby_world_ok(l, undefined), true);
});

test('a host state this build cannot read later in the session keeps her from any copy', () => {
    for (const ph of ['open', 'start', 'run']) {
        const l = run(g.mt_lobby_new('join'), peer(hostBlock({ ph })), peer(hostBlock({ ph: 'paused' })));
        assert.equal(l.st, 'seek', ph);
        assert.equal(l.rdy, false, ph);
        assert.equal(g.mt_lobby_world_ok(l, SID), false, ph);
        assert.equal(g.mt_lobby_world_ok(l, undefined), false, ph);
        assert.equal(run(l, peer(hostBlock({ ph }))).st, ph === 'open' ? 'gather' : ph, ph);
    }
});

test('an older host stays the flow of today across states, and after he was gone it is read anew', () => {
    const l = run(g.mt_lobby_new('join'), peer(undefined), peer(undefined));
    assert.equal(l.st, 'legacy');
    assert.equal(run(l, peer(undefined, { here: false })).st, 'seek');
    assert.equal(run(l, peer(undefined, { here: false }), peer(undefined)).st, 'legacy');
});

test('a reopened lobby takes her ready back without blaming the rules', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true }, peer(hostBlock({ sid: SID + 9000 })));
    assert.equal(l.st, 'gather');
    assert.equal(l.rdy, false);
    assert.equal(l.why, '');
    assert.deepEqual(plain(g.mt_lobby_block(l, DEFAULTS)), { v: 1, rdy: false, seen: 1, sid: SID + 9000 });
});

test('a block that is not a host block is no lobby for her', () => {
    const l = run(g.mt_lobby_new('join'), peer(guestBlock({ rdy: true })));
    assert.equal(l.st, 'legacy');
    assert.equal(l.seen, -1);
});

test('the host block opens her lobby, not ready, on his rule revision', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock({ seq: 5 })));
    assert.equal(l.st, 'gather');
    assert.equal(l.rdy, false);
    assert.deepEqual(plain(g.mt_lobby_block(l, DEFAULTS)), { v: 1, rdy: false, seen: 5, sid: SID });
});

test('ready is hers to set and take back, in the lobby only', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true });
    assert.equal(l.rdy, true);
    assert.equal(g.mt_lobby_block(l, DEFAULTS).rdy, true);
    assert.equal(run(l, { t: 'ready', on: false }).rdy, false);
    assert.equal(run(l, { t: 'ready', on: 'yes' }).rdy, false);
    assert.equal(run(g.mt_lobby_new('join'), { t: 'ready', on: true }).rdy, false);
});

test('a rule change takes her ready back and says why', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock({ seq: 1 })), { t: 'ready', on: true }, peer(hostBlock({ seq: 2 })));
    assert.equal(l.rdy, false);
    assert.equal(l.seen, 2);
    assert.equal(l.why, 'rules');
    assert.equal(run(l, peer(hostBlock({ seq: 2 }))).why, '');
});

test('her ready survives the host block when nothing changed', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true }, peer(hostBlock()));
    assert.equal(l.rdy, true);
    assert.equal(l.why, '');
});

test('she follows the phase of the host', () => {
    const lobby = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true });
    const start = run(lobby, peer(hostBlock({ ph: 'start' })));
    assert.equal(start.st, 'start');
    assert.equal(start.rdy, true);
    assert.equal(run(start, peer(hostBlock({ ph: 'run' }))).st, 'run');
    assert.equal(run(start, peer(hostBlock({ ph: 'open' }))).st, 'gather');
});

test('joining a running session lands in the running phase and sends her block', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock({ ph: 'run', seq: 7 })));
    assert.equal(l.st, 'run');
    assert.deepEqual(plain(g.mt_lobby_block(l, DEFAULTS)), { v: 1, rdy: false, seen: 7, sid: SID });
});

test('a host who goes away sends her back to looking, not ready', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true }, peer(undefined, { here: false }));
    assert.equal(l.st, 'seek');
    assert.equal(l.rdy, false);
});

test('removed is final and silent', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()), { t: 'ready', on: true }, peer(hostBlock({ kick: ME })));
    assert.equal(l.st, 'removed');
    assert.equal(l.rdy, false);
    assert.equal(g.mt_lobby_block(l, DEFAULTS), undefined);
    for (const ev of [peer(hostBlock()), peer(undefined, { here: false }), { t: 'ready', on: true }, peer(undefined)]) {
        assert.equal(run(l, ev).st, 'removed');
    }
});

test('a removal of someone else is not hers', () => {
    assert.equal(run(g.mt_lobby_new('join'), peer(hostBlock({ kick: HER }))).st, 'gather');
});

test('host events do nothing for a joiner', () => {
    const l = run(g.mt_lobby_new('join'), peer(hostBlock()));
    for (const ev of [{ t: 'start' }, { t: 'kick', pid: HER }, { t: 'rules' }, { t: 'world' }, { t: 'back' }]) {
        assert.deepEqual(plain(run(l, ev)), plain(l), ev.t);
    }
});

// ---------------------------------------------------------------- the step reads the block itself

test('the host step reads the guest block itself, a raw block counts only as far as it is readable', () => {
    const raw = { rdy: true, sid: SID, seen: 1 }; // no version: not a block
    assert.equal(run(host(), peer(raw)).here, false);
    const ok = run(host(), peer({ v: 1, rdy: true, sid: SID, seen: 1, ph: 'run', kick: 'x', rules: { evil: 1 } }));
    assert.equal(ok.ok, true);
    assert.equal(ok.st, 'gather');
});

test('the join step reads the host block itself, a raw block never throws or opens a phase it does not know', () => {
    assert.equal(run(g.mt_lobby_new('join'), peer({ v: 1, ph: 'start', sid: SID, seq: 1, rules: { evil: 1 } })).st, 'start');
    for (const raw of [{ v: 1, ph: 'paused', sid: SID, seq: 1 }, { v: 0, ph: 'open', sid: SID, seq: 1 }, { v: 1, ph: 'open', seq: 1 }]) {
        assert.equal(run(g.mt_lobby_new('join'), peer(raw)).st, 'legacy', JSON.stringify(raw));
    }
    assert.equal(run(g.mt_lobby_new('join'), peer({ v: 1, ph: 'open', sid: SID, seq: 1, kick: ME })).st, 'removed');
});

// ---------------------------------------------------------------- both

test('a step returns a new struct and leaves the old one alone', () => {
    const l = host();
    const before = plain(l);
    const after = g.mt_lobby_step(l, peer(guestBlock({ rdy: true })));
    assert.notEqual(after, l);
    assert.deepEqual(plain(l), before);
});

test('an event nobody knows changes nothing', () => {
    for (const role of ['host', 'join']) {
        const l = g.mt_lobby_new(role);
        for (const ev of [undefined, null, 5, {}, { t: 'dance' }, { t: 7 }]) {
            assert.deepEqual(plain(g.mt_lobby_step(l, ev)), plain(l));
        }
    }
});

test('anything but host is a joiner', () => {
    for (const role of ['join', 'off', undefined, 3]) {
        assert.equal(g.mt_lobby_new(role).role, 'join');
    }
});
