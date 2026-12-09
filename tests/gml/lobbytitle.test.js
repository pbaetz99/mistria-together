// Offline tests of the lobby channel on the title (S51 B2): what the title state looks like, and that the reader of the
// session (mp_read_state) does not count it as a partner. The pure part is MpLobby.gml. Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpLobby.gml'));
const SID = 1765180800000;
const ME = 'aaaaaaaaaaaaaaaa';
const HER = 'bbbbbbbbbbbbbbbb';
const RULES = { npc: true, join: 'code', scene_solo: true };

// A joiner in the lobby of a host who runs (she has read his block).
function joiner(st = 'run') {
    const l = g.mt_lobby_new('join', 0);
    return { ...plain(l), st, sid: SID, seen: 3, rdy: true };
}
const titleOf = (l, t = 7) => plain(g.mt_lobby_title_state(l, RULES, HER, '1.0.0', t));
const full = (id, extra = {}) => ({ player_id: id, location_id: 5, x: 1, y: 2, cal: 10, clk: 20, whost: true, ...extra });

test('only the number 1 in "ti" marks a title state; a missing field, a text or a bool does not', () => {
    assert.equal(g.mt_lobby_is_title({ ti: 1 }), true);
    for (const bad of [undefined, 0, 2, '1', true, null, [1], { v: 1 }, 1.5]) {
        assert.equal(g.mt_lobby_is_title({ ti: bad }), false, String(bad));
    }
    assert.equal(g.mt_lobby_is_title({ player_id: HER }), false);
    assert.equal(g.mt_lobby_is_title(undefined), false);
    assert.equal(g.mt_lobby_is_title('ti'), false);
    // the minimal state of a sleeping partner has no place either, and it is a real partner
    assert.equal(g.mt_lobby_is_title({ player_id: HER, location_id: -1, x: 0, y: 0, path: [], zz: true }), false);
});

test('the title state is small, has the marker and nothing of a place, a clock or a calendar', () => {
    const s = titleOf(joiner());
    assert.deepEqual(Object.keys(s).sort(), ['lb', 'mver', 'player_id', 'sv', 't', 'ti']);
    assert.equal(s.ti, 1);
    assert.equal(s.player_id, HER);
    assert.equal(s.t, 7);
    assert.deepEqual(s.lb, { v: 1, rdy: true, seen: 3, sid: SID });
    assert.ok(JSON.stringify(s).length < 200, 'under 200 bytes');
    for (const k of ['location_id', 'whost', 'cal', 'clk', 'x', 'y', 'path']) { assert.equal(k in s, false, k); }
});

test('no block, no title state: a joiner who has not read a host block, an older host, or one who was removed writes nothing', () => {
    for (const st of ['seek', 'legacy', 'removed']) {
        assert.equal(g.mt_lobby_title_state(joiner(st), RULES, HER, '1.0.0', 1), undefined, st);
    }
});

test('the host writes a title state too (his lobby on the title), with phase and rules', () => {
    const h = plain(g.mt_lobby_new('host', SID));
    const s = plain(g.mt_lobby_title_state(h, RULES, ME, '1.0.0', 2));
    assert.equal(s.ti, 1);
    assert.equal(s.lb.ph, 'open');
    assert.equal(s.lb.sid, SID);
});

test('the filter: a title state of the other player is not a partner, a real state stays', () => {
    const mine = full(ME);
    const sp = plain(g.mt_lobby_split([mine, titleOf(joiner())], ME));
    assert.deepEqual(sp.game.map((s) => s.player_id), [ME]);
    assert.equal(sp.title.player_id, HER);
    // the other way round: a joiner with a real state in the world is a partner, no title peer
    const sp2 = plain(g.mt_lobby_split([mine, full(HER)], ME));
    assert.deepEqual(sp2.game.map((s) => s.player_id), [ME, HER]);
    assert.equal(sp2.title, undefined);
    // nobody else
    assert.deepEqual(plain(g.mt_lobby_split([], ME)), { game: [] });
});

test('the filter leaves our own state alone, even when it carries the marker', () => {
    const sp = plain(g.mt_lobby_split([{ player_id: ME, ti: 1 }], ME));
    assert.equal(sp.game.length, 1);
    assert.equal(sp.title, undefined);
});

test('with the title state of the other player gone from the game list, nobody counts as partner for the day end (LB8)', () => {
    // mp_read_state takes the first other player of "game" as global.mp_partner
    const partnerOf = (list) => list.find((s) => s.player_id !== ME);
    const list = [full(ME), titleOf(joiner())];
    assert.notEqual(partnerOf(list), undefined, 'without the filter she is the partner');
    assert.equal(partnerOf(plain(g.mt_lobby_split(list, ME)).game), undefined);
});

test('the hostile title state: the marker alone does not make a block; garbage in the block is read safely', () => {
    const bad = { player_id: HER, ti: 1, lb: { v: 1, rdy: 'yes', seen: 'x', sid: 1e999 } };
    const sp = plain(g.mt_lobby_split([bad], ME));
    assert.equal(sp.game.length, 0);
    const ev = plain(g.mt_lobby_peer_ev(sp.title, ME));
    assert.equal(ev.here, true);
    assert.deepEqual(plain(g.mt_lobby_read(ev.lb, false)), { v: 1, rdy: false, seen: -1, sid: 0 });
});

test('a foreign lobby id in a title state is a guest in the lobby, but never a ready one (the host reads the state himself)', () => {
    const host = (sid) => plain(g.mt_lobby_new('host', sid));
    const peer = (l, state) => plain(g.mt_lobby_step(l, g.mt_lobby_peer_ev(state, ME)));
    const mine = peer(host(SID), titleOf({ ...joiner(), sid: SID, seen: 1 }));
    assert.equal(mine.here, true);
    assert.equal(mine.ok, true, 'ready in this lobby on the current rules');
    const foreign = peer(host(SID), titleOf({ ...joiner(), sid: SID + 1, seen: 1 }));
    assert.equal(foreign.here, true);
    assert.equal(foreign.ok, false);
    const old = peer(host(SID), titleOf({ ...joiner(), sid: SID, seen: 0 }));
    assert.equal(old.ok, false, 'she has not seen the current rules');
});

test('no other player: no peer', () => {
    const ev = plain(g.mt_lobby_peer_ev(undefined, ME));
    assert.deepEqual(ev, { t: 'peer', here: false, got: false, pid: '', me: ME });
});

test('a joiner who has read no host block yet says hello once she knows the lobby id from the head of the world copy (the host pushes states only to a session that has sent one)', () => {
    const hello = (st, sid, role = 'join') => plain(g.mt_lobby_title_state({ ...joiner(st), role }, RULES, HER, '1.0.0', 4, sid));
    for (const st of ['seek', 'legacy']) {
        assert.deepEqual(hello(st, SID).lb, { v: 1, rdy: false, seen: -1, sid: SID }, st);
        assert.equal(hello(st, SID).ti, 1);
    }
    for (const bad of [-1, 0, undefined, NaN, Infinity, '5', 1e300]) { assert.equal(hello('seek', bad), undefined, String(bad)); }
    assert.equal(hello('removed', SID), undefined, 'removed stays silent');
    // with a block of the host read, the block of the automaton goes out, never the hello
    assert.deepEqual(hello('run', 99).lb, { v: 1, rdy: true, seen: 3, sid: SID });
    // the hello is only for the joiner
    assert.equal(g.mt_lobby_title_state(plain(g.mt_lobby_new('host', SID)), RULES, ME, '1.0.0', 1, 5).lb.ph, 'open');
});

test('the host takes her hello as a guest in the lobby who is not ready', () => {
    const s = plain(g.mt_lobby_title_state(joiner('seek'), RULES, HER, '1.0.0', 4, SID));
    const h = plain(g.mt_lobby_step(plain(g.mt_lobby_new('host', SID)), g.mt_lobby_peer_ev(s, ME)));
    assert.equal(h.here, true);
    assert.equal(h.ok, false);
});

test('a peer who knows no lobby (a game state without a block: an older build in the world) is "old": the title state stays unsent while one is there', () => {
    assert.equal(g.mt_lobby_peer_is_old(full(HER)), true, 'a state of the game, no block');
    assert.equal(g.mt_lobby_peer_is_old(full(HER, { lb: { v: 1, rdy: true, seen: 3, sid: SID } })), false, 'a new build in the world sends its block');
    assert.equal(g.mt_lobby_peer_is_old(titleOf(joiner())), false, 'a title state is of a new build');
    assert.equal(g.mt_lobby_peer_is_old(full(HER, { lb: { v: 'x' } })), true, 'an unreadable block is none');
    assert.equal(g.mt_lobby_peer_is_old(undefined), false, 'nobody is not old');
});
