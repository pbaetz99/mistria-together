// Offline tests of the pure part of mod/gml/MpFarmhand.gml (docs/PLAN-HOSTSAVE.md, HS10 / HS19 / HS16). Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpFarmhand.gml'));
Object.assign(g, {
    is_real: (v) => typeof v === 'number', is_array: Array.isArray, abs: Math.abs,
    json_stringify: JSON.stringify, string_pos: (n, h) => h.indexOf(n) + 1, array_push: (a, v) => a.push(v),
    string_copy: (s, i, n) => s.substr(i - 1, n), struct_remove: (s, k) => delete s[k], int64: (v) => v,
    GAME_VERSION: '1', MT_VERSION: '5.5.0',
    string: (v) => String(v), irandom: () => 42, global: {},
});
const KNOWN = { item: ['axe_worn', 'turnip'], letter: ['hello', 'bye'], perk: ['p1'], skill: ['farming'], location: ['farm'], date: ['d1'], npc: ['n1'], animal: ['mistmare'] };
const has = (kind, name) => (KNOWN[kind] ?? []).includes(name);
const sane = () => true;
const slot = (id, n = 1) => ({ required_tags: [], item: id ? { item_id: id } : undefined, count: id ? n : 0 });
const fig = () => ({
    id: { name: 'Ari', birthday: 5, pronouns: { eng: 'she' } },
    look: { presets: [{ a: 1 }], preset_index_selected: 0 },
    core: { stats: { gold: 1, essence: 0, mana_current: 1, mana_max: 5, health_current: 10, base_health: 10, stamina_current: 10, base_stamina: 10, free_baths: 0, invulnerable_hits: 0, ancient_inspiration_time: 0, perks_active: {} } },
    inv: { inventory: [slot('axe_worn'), slot(), slot('turnip', 10)], armor: [slot(), slot()] },
    mail: { inbox: [{ path: 'hello', read: true, items_taken: false }] },
    book: { skill_xp: { farming: 4 }, perks: ['p1'], items_acquired: ['axe_worn'], items_sold: { turnip: 3 }, crown_cooldown: 0 },
    day: { has_gossiped_today: false, ate_soup: false },
    home: { dir: 1 },
    mount: { mount: undefined },
});
const check = (f) => plain(g.mt_fh_check(f, has, sane));

test('a good figure passes whole and stays the same', () => {
    const r = check(fig());
    assert.equal(r.ok, true);
    assert.deepEqual(r.bad, {});
    assert.deepEqual(r.warns, []);
    assert.deepEqual(Object.keys(r.sec).sort(), Object.keys(fig()).sort());
    assert.deepEqual(r.sec.inv, plain(fig().inv));
});

test('HS10: a section over the size limit is bad, the rest passes', () => {
    const f = fig(); f.book.cosmetic_unlocks = Array.from({ length: 4096 }, (_, i) => 'x'.repeat(100) + i);
    const r = check(f);
    assert.equal(r.ok, false);
    assert.match(r.bad.book, /too big/);
    assert.ok(r.sec.id && r.sec.inv && !r.sec.book);
});

test('HS10: an unknown item drops out of its slot with a warning, the session still runs', () => {
    const f = fig(); f.inv.inventory[1] = slot('not_a_real_item', 3);
    const r = check(f);
    assert.equal(r.ok, true);
    assert.equal(r.warns.length, 1);
    assert.deepEqual(r.sec.inv.inventory[1], { required_tags: [], count: 0 });
});

test('HS10: a wrong type is bad', () => {
    for (const mut of [(f) => { f.id.name = 7; }, (f) => { f.core.stats.gold = 'x'; }, (f) => { f.inv.inventory = {}; },
        (f) => { f.mail.inbox[0].read = 'yes'; }, (f) => { f.book.perks = 'p1'; }, (f) => { f.id = []; }]) {
        const f = fig(); mut(f);
        assert.equal(check(f).ok, false);
    }
});

test('HS10: 500 bag slots are bad', () => {
    const f = fig(); f.inv.inventory = Array.from({ length: 500 }, () => slot());
    assert.equal(check(f).ok, false);
});

test('HS10: an unknown section and an unknown key are dropped with a warning', () => {
    const f = fig(); f.cheats = { gold: 99999 }; f.id.evil = 1;
    const r = check(f);
    assert.equal(r.ok, true);
    assert.equal(r.warns.length, 2);
    assert.equal(r.sec.cheats, undefined);
    assert.equal(r.sec.id.evil, undefined);
});

test('HS10: numbers outside the range or not numbers are bad', () => {
    for (const bad of [-1, NaN, 1e15, Infinity]) {
        const f = fig(); f.core.stats.essence = bad;
        assert.equal(check(f).ok, false, String(bad));
    }
});

test('HS10: an item count above a stack or fractional is bad', () => {
    for (const n of [1000, 1.5, -1]) {
        const f = fig(); f.inv.inventory[0] = slot('axe_worn', n);
        assert.equal(check(f).ok, false, String(n));
    }
});

test('HS19: 2049 letters are bad, 2048 pass', () => {
    const f = fig(); f.mail.inbox = Array.from({ length: 2049 }, () => ({ path: 'hello', read: false, items_taken: false }));
    assert.equal(check(f).ok, false);
    f.mail.inbox.pop();
    assert.equal(check(f).ok, true);
});

test('HS16: an unknown letter, perk or skill name drops with a warning', () => {
    const f = fig(); f.mail.inbox.push({ path: 'gone', read: false, items_taken: false }); f.book.perks.push('zz'); f.book.skill_xp.zz = 1;
    const r = check(f);
    assert.equal(r.ok, true);
    assert.equal(r.warns.length, 3);
    assert.equal(r.sec.mail.inbox.length, 1);
    assert.deepEqual(r.sec.book.perks, ['p1']);
    assert.deepEqual(r.sec.book.skill_xp, { farming: 4 });
});

test('HS16: a name longer than 40 characters or with a line break is bad', () => {
    for (const n of ['x'.repeat(41), 'a\nb']) { const f = fig(); f.id.name = n; assert.equal(check(f).ok, false); }
});

test('a figure that is not a struct is bad', () => {
    for (const f of [undefined, null, 5, 'x', []]) { assert.equal(check(f).ok, false); }
});

test('the figure store keeps one entry per key and merges sections', () => {
    g.mp_fh_figs = [];
    assert.equal(g.mt_fh_put('abc', 'Ari', { id: { name: 'Ari' }, inv: { x: 1 } }, 10), true);
    assert.equal(g.mt_fh_put('abc', 'Ari2', { inv: { x: 2 } }, 11), true);
    const st = plain(g.mt_fh_store());
    assert.equal(st.length, 1);
    assert.deepEqual(st[0].sec, { id: { name: 'Ari' }, inv: { x: 2 } });
    assert.equal(st[0].rev, 2);
    for (let i = 0; i < 20; i++) { g.mt_fh_put('k' + i, 'n', {}, 1); }
    assert.equal(plain(g.mt_fh_store()).length, 8);
});

test('the file name comes from the save path, per save', () => {
    assert.equal(g.mt_fh_ident('/x/saves/game-61889683-1000000001.sav'), '61889683-1000000001');
    assert.equal(g.mt_fh_ident('/x/saves/game-61889683-autosave.sav'), '61889683-autosave');
    assert.equal(g.mt_fh_ident('/x/other.sav'), '');
});

test('HS9: the generation whose calendar time is this world is chosen, else the newest one is stale', () => {
    const c = (gen, wcal) => ({ gen, file: { fp: { wcal, wclk: 5 }, figs: [gen] } });
    const cands = [c(2, 30), c(0, 20), c(1, 10)];
    let r = plain(g.mt_fh_pick(cands, 10));
    assert.equal(r.gen, 1); assert.equal(r.stale, false);
    r = plain(g.mt_fh_pick(cands, 20));
    assert.equal(r.gen, 0); assert.equal(r.stale, false);
    r = plain(g.mt_fh_pick(cands, 99));
    assert.equal(r.gen, 2); assert.equal(r.stale, true);
    assert.equal(g.mt_fh_pick([], 10), undefined);
});
