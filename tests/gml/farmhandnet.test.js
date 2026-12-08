// Offline tests of the host's part check in mod/gml/MpFarmhandNet.gml (docs/PLAN-HOSTSAVE.md section 5, HS10, HS17). Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const dir = path.join(__dirname, '..', '..', 'mod', 'gml');
const g = load([path.join(dir, 'MpFarmhand.gml'), path.join(dir, 'MpFarmhandNet.gml')]);
Object.assign(g, {
    is_real: (v) => typeof v === 'number', is_array: Array.isArray, abs: Math.abs,
    json_stringify: JSON.stringify, string_pos: (n, h) => h.indexOf(n) + 1, array_push: (a, v) => a.push(v),
    string_copy: (s, i, n) => s.substr(i - 1, n), string: (v) => String(v), string_char_at: (s, i) => s.charAt(i - 1), global: {},
});
const KNOWN = { item: ['axe_worn', 'turnip'], location: ['farm'], npc: ['n1'] };
const has = (kind, name) => (KNOWN[kind] ?? []).includes(name);
const sane = (it, n) => (n <= 99 ? 0 : 2);
const slot = (id, n = 1) => ({ required_tags: [], item: id ? { item_id: id } : undefined, count: id ? n : 0 });
const bag = (n = 30) => Array.from({ length: n }, () => slot());
const inv = () => ({ inventory: [slot('axe_worn'), slot('turnip', 10), ...bag(28)], armor: Array.from({ length: 5 }, () => slot()) });
const core = () => ({ stats: { gold: 1, essence: 0, mana_current: 1, mana_max: 5, health_current: 10, base_health: 10, stamina_current: 10, base_stamina: 10, free_baths: 0, invulnerable_hits: 0, ancient_inspiration_time: 0, perks_active: {} } });
const day = () => ({ has_gossiped_today: false, ate_soup: false });
const EP = 'cafe0001';
const part = (s, rev, d, more = {}) => ({ v: 1, ep: EP, s, rev, cal: 86400, f: '', d, ...more });
const host = (base = 0) => g.mt_fhn_host_new(EP, 'c:0123456789abcdef', base);
const accept = (h, p) => plain(g.mt_fhn_accept(h, p, has, sane));
// Everything of the host's state that decides what is filed (seen only ends a wait).
const filed = (h) => { const { seen, ...rest } = plain(h); return rest; };

test('a good part passes and carries the cleaned section', () => {
    const h = host();
    const r = accept(h, part('day', 1, day()));
    assert.equal(r.ok, true);
    assert.deepEqual(r.put, { day: day() });
    assert.equal(h.max, 1);
    assert.equal(h.srev.day, 1);
});

test('bag and stats are a pair: the bag waits, the stats with the same counter file both', () => {
    const h = host();
    const a = accept(h, part('inv', 1, inv()));
    assert.equal(a.ok, true);
    assert.equal(a.put, undefined);
    const b = accept(h, part('core', 1, core()));
    assert.equal(b.ok, true);
    assert.deepEqual(Object.keys(b.put).sort(), ['core', 'inv']);
    assert.equal(h.pend, undefined);
});

test('stats without their bag, or with another counter, are refused', () => {
    const h = host();
    assert.equal(accept(h, part('core', 1, core())).why, 'pair');
    accept(h, part('inv', 2, inv()));
    assert.equal(accept(h, part('core', 3, core())).why, 'pair');
});

test('HS10: a falling or repeated counter is refused and nothing moves', () => {
    const h = host(5);
    assert.equal(accept(h, part('day', 5, day())).why, 'counter'); // not above what the save held
    assert.equal(accept(h, part('day', 7, day())).ok, true);
    const before = filed(h);
    assert.equal(accept(h, part('day', 7, day())).why, 'counter');  // the same part again
    assert.equal(accept(h, part('home', 6, { dir: 1 })).why, 'counter'); // older than the newest filed
    assert.equal(accept(h, part('day', 1.5, day())).why, 'counter');
    assert.equal(accept(h, part('day', 'x', day())).why, 'counter');
    assert.equal(accept(h, part('day', 1e13, day())).why, 'counter');
    assert.deepEqual(filed(h), before);
});

test('HS17: a part of another epoch is refused', () => {
    const h = host();
    assert.equal(accept(h, part('day', 1, day(), { ep: 'deadbeef' })).why, 'epoch');
    assert.equal(accept(h, part('day', 1, day(), { ep: undefined })).why, 'epoch');
    assert.equal(h.max, 0);
    // Counters of another epoch are another numbering: they must not end a wait of this one (seen in the lab: 50 against 46).
    accept(h, part('day', 50, day(), { ep: 'deadbeef' }));
    assert.equal(h.seen, 0);
});

test('HS10: an unknown section is refused', () => {
    const h = host();
    assert.equal(accept(h, part('pockets', 1, day())).why, 'section');
    assert.equal(accept(h, part(7, 1, day())).why, 'section');
    assert.equal(h.max, 0);
});

test('HS10: a wrong type is refused, in the part and inside the section', () => {
    const h = host();
    assert.equal(accept(h, 'x').why, 'not a part');
    assert.equal(accept(h, part('day', 1, [1, 2])).why, 'type');
    assert.equal(accept(h, part('day', 1, 'text')).why, 'type');
    assert.match(accept(h, part('day', 1, { has_gossiped_today: 'yes' })).why, /bad has_gossiped_today/);
    assert.equal(accept(h, part('day', 1, day(), { v: 2 })).why, 'version');
    assert.equal(accept(h, part('day', 1, day(), { f: 'now' })).why, 'flag');
    assert.equal(accept(h, part('day', 1, day(), { cal: -1 })).why, 'cal');
    assert.equal(h.max, 0);
    assert.equal(h.got, 0);
});

test('HS10: 500 slots, an unknown item and a section over the limit are refused whole', () => {
    const h = host();
    const many = inv(); many.inventory = bag(500);
    assert.match(accept(h, part('inv', 1, many)).why, /bad inventory/);
    const odd = inv(); odd.inventory[2] = slot('not_a_real_item', 3);
    assert.equal(accept(h, part('inv', 2, odd)).why, 'unknown item'); // no silent loss of an item in the filed figure
    const big = day(); big.used_object_today = Array.from({ length: 4096 }, (_, i) => 'x'.repeat(60) + i);
    assert.match(accept(h, part('day', 3, big)).why, /too big|bad/);
    assert.equal(h.pend, undefined);
    assert.equal(h.max, 0);
});

test('a bad part between good ones leaves what was filed as it was; the waits still see its counter', () => {
    const h = host();
    accept(h, part('inv', 1, inv()));
    accept(h, part('core', 1, core()));
    const before = filed(h);
    assert.equal(accept(h, part('inv', 2, { inventory: 'none', armor: [] })).ok, false);
    assert.equal(accept(h, part('core', 2, core())).why, 'pair'); // the stats of the refused bag do not go in alone
    assert.deepEqual(filed(h), before);
    assert.equal(h.seen, 2);
    assert.equal(accept(h, part('inv', 3, inv())).ok, true);
});

test('the key is the installation id or the Steam key, nothing else', () => {
    assert.equal(g.mt_fhn_valid_key('c:0123456789abcdef'), true);
    assert.equal(g.mt_fhn_valid_key('s:00112233445566778899aabbccddeeff'), true);
    assert.equal(g.mt_fhn_valid_key('c:0123456789ABCDEF'), false);
    assert.equal(g.mt_fhn_valid_key('c:0123'), false);
    assert.equal(g.mt_fhn_valid_key('x:0123456789abcdef'), false);
    assert.equal(g.mt_fhn_valid_key(76561198000000042), false);
});

test('HS17: her epoch is stale once the host shows another one; no host epoch yet is not stale', () => {
    assert.equal(g.mt_fhn_stale(EP, 'beef0002'), true);
    assert.equal(g.mt_fhn_stale(EP, EP), false);
    assert.equal(g.mt_fhn_stale(EP, undefined), false); // an older host, or the host has not said yet
    assert.equal(g.mt_fhn_stale(EP, ''), false);
    assert.equal(g.mt_fhn_stale(EP, 7), false);
});
