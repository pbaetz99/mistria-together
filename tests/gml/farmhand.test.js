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
    mt_fhn_on_epoch: () => {}, mt_fhn_reset: () => {}, mt_fhn_copy_rev: (r) => r,
    mt_fht_after_apply: () => false, mt_fht_game_tick: () => {}, mt_fht_once: () => {}, mt_fht_host_unknown: () => undefined, // MpFarmhandTitle.gml // MpFarmhandNet.gml: the transport starts with the epoch, not part of these tests
    string: (v) => String(v), irandom: () => 42, global: {}, string_char_at: (s, i) => s.charAt(i - 1), mp_random_hex: () => 'cafe0001',
});
const realSettle = g.mt_fh_settle; // a later test replaces it
const KNOWN = { asset: ['eyes_default'], item: ['axe_worn', 'turnip'], letter: ['hello', 'bye'], perk: ['p1'], skill: ['farming'], location: ['farm'], date: ['d1'], npc: ['n1'], animal: ['mistmare'], infusion: ['sharp'], sex: ['female', 'male'], renown: ['gold', 'museum_donation', 'quest'], quest: ['q1'], song: ['s1'], bell: ['default', 'school_bell'] };
const has = (kind, name) => (KNOWN[kind] ?? []).includes(name);
const sane = (it, n) => (n <= 99 ? 0 : 2); // 0 fine, 1 drops, 2 stack too big
const slot = (id, n = 1) => ({ required_tags: [], item: id ? { item_id: id } : undefined, count: id ? n : 0 });
const bag = (n = 30) => Array.from({ length: n }, () => slot());
const armor = () => Array.from({ length: 5 }, () => slot());
const fig = () => ({
    id: { name: 'Ari', birthday: 5, pronouns: { eng: 'she' } },
    look: { presets: [{ assets: [{ name: 'eyes_default', lut_index: 1 }], skin_tone: 2, eyes: 0 }], preset_index_selected: 0 },
    core: { stats: { gold: 1, essence: 0, mana_current: 1, mana_max: 5, health_current: 10, base_health: 10, stamina_current: 10, base_stamina: 10, free_baths: 0, invulnerable_hits: 0, ancient_inspiration_time: 0, perks_active: {} } },
    inv: { inventory: [slot('axe_worn'), slot(), slot('turnip', 10), ...bag(27)], armor: armor() },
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

// ---------------------------------------------------------------- review findings (H1, H2, H6, M3, M4, H4, H5, H3)

const ITEM_KEYS = ['animal_cosmetic', 'auto_use', 'cosmetic', 'date_photo', 'gold_to_gain', 'infusion', 'inner_item', 'item_id', 'pet_cosmetic_set_name'];

test('H1: a slot is rebuilt field by field: members and other extras never reach the game', () => {
    const f = fig();
    f.inv.inventory[1] = { required_tags: [], item: undefined, count: 0, members: Array.from({ length: 5000 }, () => ({ item_id: 'unknown_thing' })) };
    f.book.renown_reward_inventory = [{ required_tags: [], members: [{ item_id: 'axe_worn' }], extra: 1 }];
    const r = g.mt_fh_check(f, has, sane); // not through plain(): it would drop the keys that are undefined
    assert.equal(r.ok, true);
    assert.deepEqual(Object.keys(r.sec.inv.inventory[1]).sort(), ['count', 'item', 'required_tags']);
    assert.equal(r.sec.inv.inventory[1].count, 0);
    for (const s of r.sec.book.renown_reward_inventory) { assert.deepEqual(Object.keys(s).sort(), ['count', 'item', 'required_tags']); }
});

test('H2: an item is rebuilt with every key the game reads with a dot, so a short item cannot throw there', () => {
    const f = fig();
    const r = g.mt_fh_check(f, has, sane);
    assert.equal(r.ok, true);
    const it = r.sec.inv.inventory[0].item;
    assert.deepEqual(Object.keys(it).sort(), ITEM_KEYS);
    assert.equal(it.item_id, 'axe_worn');
});

test('H2: a check that throws, an unknown infusion and a wrong typed extra do not bring the figure down', () => {
    const f = fig();
    const boom = () => { throw new Error('x'); };
    const r = plain(g.mt_fh_check(f, has, boom));
    assert.equal(r.ok, true);
    assert.ok(r.warns.length >= 2);
    for (const mut of [(it) => { it.infusion = 'nonsense'; }, (it) => { it.animal_cosmetic = { animal: 'nope', cosmetic: 'x' }; }, (it) => { it.inner_item = 'nope'; }]) {
        const g2 = fig(); mut(g2.inv.inventory[0].item);
        const r2 = check(g2);
        assert.equal(r2.ok, true);
        assert.equal(r2.sec.inv.inventory[0].item, undefined);
        assert.equal(r2.warns.length, 1);
    }
    for (const mut of [(it) => { it.infusion = 5; }, (it) => { it.cosmetic = {}; }, (it) => { it.auto_use = 'y'; }, (it) => { it.gold_to_gain = 'a'; }, (it) => { it.animal_cosmetic = 7; }]) {
        const g3 = fig(); mut(g3.inv.inventory[0].item);
        assert.equal(check(g3).ok, false);
    }
});

test('H6: the bag keeps its start size, the armor has exactly five slots, tags are short scalars', () => {
    let f = fig(); f.inv.inventory = []; assert.equal(check(f).ok, false);
    f = fig(); f.inv.inventory = bag(29); assert.equal(check(f).ok, false);
    f = fig(); f.inv.armor = []; assert.equal(check(f).ok, false);
    f = fig(); f.inv.armor = [slot()]; assert.equal(check(f).ok, false);
    f = fig(); f.inv.inventory[0].required_tags = [{}]; assert.equal(check(f).ok, false);
    f = fig(); f.inv.inventory[0].required_tags = Array.from({ length: 17 }, () => 'a'); assert.equal(check(f).ok, false);
});

test('S49-5: a stack over the item maximum makes the figure bad (nothing is dropped quietly), an item with count 0 is bad', () => {
    let f = fig(); f.inv.inventory[0] = slot('axe_worn', 999);
    let r = check(f);
    assert.equal(r.ok, false); assert.match(r.bad.inv, /inventory/);
    f = fig(); f.inv.inventory[0] = { required_tags: [], item: { item_id: 'axe_worn' }, count: 0 };
    assert.equal(check(f).ok, false);
});

test('H6: looks need at least one preset of named parts', () => {
    for (const mut of [(f) => { f.look.presets = []; }, (f) => { f.look.presets[0].assets = [{ lut_index: 1 }]; }, (f) => { f.look.presets[0].assets = 'x'; },
        (f) => { f.look.presets = Array.from({ length: 17 }, () => ({ assets: [], skin_tone: 0, eyes: 0 })); }, (f) => { f.look.presets[0].skin_tone = 'x'; }]) {
        const f = fig(); mut(f);
        assert.equal(check(f).ok, false);
    }
});

test('H6: a letter needs items_taken and is rebuilt with three fields', () => {
    let f = fig(); delete f.mail.inbox[0].items_taken; assert.equal(check(f).ok, false);
    f = fig(); f.mail.inbox[0].extra = 'x';
    const r = check(f);
    assert.deepEqual(Object.keys(r.sec.mail.inbox[0]).sort(), ['items_taken', 'path', 'read']);
});

test('H6: raw lists hold short scalars only, entries of renown are known and rebuilt', () => {
    for (const mut of [(f) => { f.book.cosmetic_unlocks = [5, {}]; }, (f) => { f.book.song_unlocks = [{}]; }, (f) => { f.book.pet_skin_unlocks = ['x'.repeat(65)]; },
        (f) => { f.book.pending_renown_entries = [5]; }, (f) => { f.book.pending_renown_entries = [{ type: 'quest' }]; }, (f) => { f.book.pending_renown_entries = [{ type: 'gold' }]; }]) {
        const f = fig(); mut(f);
        assert.equal(check(f).ok, false);
    }
    const f = fig(); f.book.cosmetic_unlocks = ['hair_pixie']; f.book.pending_renown_entries = [{ type: 'gold', gold: 50, junk: 1 }, { type: 'quest', quest_key: 'q1' }, { type: 'quest', quest_key: 'gone' }];
    const r = check(f);
    assert.equal(r.ok, true);
    assert.equal(r.warns.length, 1);
    assert.deepEqual(r.sec.book.pending_renown_entries, [{ type: 'gold', gold: 50 }, { type: 'quest', quest_key: 'q1' }]);
});

test('H6: values of the core are in range', () => {
    for (const [k, v] of [['essence', 1e12], ['health_current', 1e12], ['mana_max', 1e9], ['free_baths', 1e9], ['gold', 1e12]]) {
        const f = fig(); f.core.stats[k] = v;
        assert.equal(check(f).ok, false, k);
    }
});

test('M5: the mount is checked field by field', () => {
    const m = () => ({ kind: 'mistmare', variant: 1, sex: 'female', name: 'Gus', cosmetic: undefined, mount_mirroring_animal: undefined });
    let f = fig(); f.mount.mount = m();
    let r = check(f);
    assert.equal(r.ok, true);
    assert.equal(r.sec.mount.mount.name, 'Gus');
    for (const mut of [(x) => { x.sex = 'x'; }, (x) => { x.variant = 'v'; }, (x) => { x.cosmetic = {}; }]) {
        f = fig(); f.mount.mount = m(); mut(f.mount.mount);
        assert.equal(check(f).ok, false);
    }
});

test('M4: the file name takes the last "game-" and refuses a path in it', () => {
    assert.equal(g.mt_fh_ident('C:/Users/game-fan/AppData/x/saves/game-123-7.sav'), '123-7');
    assert.equal(g.mt_fh_ident('/x/game-a/b.sav'), '');
    assert.equal(g.mt_fh_ident('/x/game-1-2\\3.sav'), '');
});

test('M3: of two generations of the same calendar day the one nearest to the world clock is chosen', () => {
    const c = (gen, wclk) => ({ gen, file: { fp: { wcal: 20, wclk }, figs: [] } });
    const cands = [c(0, 1000), c(1, 600)];
    assert.equal(plain(g.mt_fh_pick(cands, 20, 1000)).gen, 0);
    assert.equal(plain(g.mt_fh_pick(cands, 20, 620)).gen, 1);
    assert.equal(plain(g.mt_fh_pick(cands, 20, undefined)).gen, 0);
    assert.equal(plain(g.mt_fh_pick(cands, 20, 620)).stale, false);
});

test('H4: reset clears everything the session of a save holds', () => {
    Object.assign(g.global, { mp_fh_figs: [1], mp_fh_ep: 'a', mp_fh_cands: [1], mp_fh_ep_applied: 'a', mp_fh_retry: { n: 1 }, mp_fh_leave: 'x', mp_fh_state: { state: 'new' } });
    g.mt_fh_reset();
    assert.deepEqual(plain(g.global.mp_fh_figs), []);
    for (const k of ['mp_fh_ep', 'mp_fh_cands', 'mp_fh_ep_applied', 'mp_fh_retry', 'mp_fh_leave']) { assert.equal(g.global[k], undefined, k); }
    assert.equal(g.global.mp_fh_state.state, 'none');
});

test('H5: the host writes the file on every save, with or without a figure, also with the role off; the joiner does not', () => {
    const calls = [];
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'off', mt_fh_write: (p, f) => { calls.push([p, f.length]); return true; }, get_timer: () => 0 });
    g.global.mp_fh_figs = [];
    g.mt_fh_on_saving({ save_path: '/s/game-1-autosave.sav' });
    g.global.mp_fh_figs = [{ keys: ['c:x'] }];
    g.mt_fh_on_saving({ save_path: '/s/game-1-autosave.sav' });
    g.mt_role = () => 'join';
    g.mt_fh_on_saving({ save_path: '/s/game-1-autosave.sav' });
    g.mt_role = () => 'host'; g.mt_fh_enabled = () => false;
    g.mt_fh_on_saving({ save_path: '/s/game-1-autosave.sav' });
    assert.deepEqual(calls, [['/s/game-1-autosave.sav', 0], ['/s/game-1-autosave.sav', 1]]);
});

test('H3: a copy whose host did not know who asked is not used up; one it knew is', () => {
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'join', mt_fh_apply: () => ({ ok: true, applied: ['id'], failed: [], bad: {}, warns: [] }), show_debug_message: () => {} });
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e1', state: 'new', seen: false } });
    assert.equal(g.global.mp_fh_ep_applied, undefined);
    assert.equal(plain(g.global.mp_fh_retry).n, 0);
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e1', state: 'known', seen: true, fig: { id: {} } } });
    assert.equal(g.global.mp_fh_ep_applied, 'e1');
    assert.equal(g.global.mp_fh_retry, undefined);
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e1', state: 'known', seen: true, fig: { id: {} } } });
    assert.equal(g.global.mp_fh_leave, undefined);
});

test('S49-2b: ask is not used up (the host still chooses); bad ends the session and starts no transport; a seen copy marks her save a visit', () => {
    let started = 0;
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'join', show_debug_message: () => {}, mt_fhn_on_epoch: () => { started++; } });
    g.mt_fh_reset(); g.global.mp_fht_temp = undefined;
    g.mt_fh_snapshot_apply({ farmhand: { farm: '618', ep: 'e4', state: 'ask', seen: true } });
    assert.equal(g.global.mp_fh_ep_applied, undefined);
    assert.equal(plain(g.global.mp_fh_retry).n, 0);
    assert.equal(g.global.mp_fht_temp, undefined);
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { farm: '618', ep: 'e5', state: 'bad', seen: true } });
    assert.equal(g.global.mp_fh_leave, 'fh_leave');
    assert.equal(started, 0);
    assert.equal(g.global.mp_fht_temp, undefined);
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { farm: '618', ep: 'e6', state: 'new', seen: true } });
    assert.equal(started, 1);
    assert.deepEqual(plain(g.global.mp_fht_temp), { farm: '618' });
    g.mt_fhn_on_epoch = () => {};
});

test('H3: after MT_FH_RETRY_MAX asks without a name the epoch is used up and her own figure stays (HS1T)', () => {
    let asked = 0, now = 0;
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'join', mp_ich_save_ident: () => 'x', mp_world_apply_pending: () => false,
        mp_request_world_resync: () => { asked++; }, get_timer: () => now, show_debug_message: () => {}, MP_RESYNC_RETRY_TICKS: 1200 });
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e9', state: 'none', seen: false } });
    for (let i = 0; i < 6; i++) { now += 7000000; g.mt_fh_tick(); }
    assert.equal(asked, 3);
    assert.equal(g.global.mp_fh_ep_applied, 'e9');
    assert.equal(g.global.mp_fh_retry, undefined);
});

test('H6: a figure that fails the check or has a section that failed ends the session, no half figure runs on', () => {
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'join', show_debug_message: () => {} });
    for (const res of [{ ok: false, applied: [], failed: [], bad: { inv: 'bad' }, warns: [] }, { ok: true, applied: ['id'], failed: ['inv'], bad: {}, warns: [] }]) {
        g.mt_fh_reset(); g.mt_fh_apply = () => res;
        g.mt_fh_snapshot_apply({ farmhand: { ep: 'e2', state: 'known', seen: true, fig: { id: {} } } });
        assert.equal(typeof g.global.mp_fh_leave, 'string');
    }
    g.mt_fh_reset(); g.mt_fh_apply = () => { throw new Error('x'); };
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e3', state: 'known', seen: true, fig: { id: {} } } });
    assert.equal(typeof g.global.mp_fh_leave, 'string');
});

test('H2: on the host a broken entry in the store or the file never throws out of the world copy', () => {
    Object.assign(g, { mt_fh_enabled: () => true, mt_fh_settle: () => {}, Game: { last_serde_path: '/s/game-1-a.sav' }, mmapi_modsave_prefix: () => '1', show_debug_message: () => {}, mp_partner_id: undefined });
    g.mt_fh_reset();
    g.global.mp_fh_figs = [{ name: 'broken' }];                       // no .keys
    g.global.mp_partner = { player_id: '0123456789abcdef' };
    g.global.mp_fh_loaded = true;                                      // a save without a figure file: none (the bridge until S50)
    const r = plain(g.mt_fh_snapshot_part());
    assert.equal(r.seen, true);
    assert.equal(r.state, 'none');
    g.global.mp_partner = { player_id: 'not hex ../' };
    assert.equal(plain(g.mt_fh_snapshot_part()).seen, false);
    g.global.mp_partner = { player_id: '0123456789abcdef' };
    g.global.mp_fh_figs = [{ keys: ['c:0123456789abcdef'], sec: { id: { name: 'A' } }, cal: 7 }];
    const realCheck = g.mt_fh_check_now;
    g.mt_fh_check_now = () => ({ ok: true, warns: [], bad: {} });
    const k = plain(g.mt_fh_snapshot_part());
    assert.equal(k.state, 'known');
    assert.deepEqual(k.fig, { id: { name: 'A' } });
    assert.equal(k.cal, 7);
    g.mt_fh_check_now = () => ({ ok: false, warns: [], bad: { id: 'missing birthday' } }); // HS16: a broken figure is not sent
    const b = plain(g.mt_fh_snapshot_part());
    assert.equal(b.state, 'bad');
    assert.equal(b.fig, undefined);
    g.mt_fh_check_now = realCheck;
    g.global.mp_partner = undefined;                                   // on the title she is only a title state (MpFarmhandTitle.gml)
    g.global.mp_title_peer = { player_id: '0123456789abcdef', ti: 1 };
    assert.equal(plain(g.mt_fh_snapshot_part()).seen, true);
    g.global.mp_title_peer = undefined;
});

test('review 2b F3: a fresh farm (New Game, never loaded) says new, a loaded save without a file says none; the farm is known before the first save', () => {
    Object.assign(g, { mt_fh_enabled: () => true, mt_fh_settle: () => {}, show_debug_message: () => {}, mp_partner_id: undefined,
        mmapi_modsave_prefix: (p) => (/game-(\w+)-/.exec(String(p)) ?? [])[1] ?? '', exact_save_path: (id, m) => `/s/game-${id}-autosave.sav`,
        Game: { last_serde_path: undefined, unique_identifier: 77 }, mp_ich_save_ident: () => '77' });
    const realLoadAll = g.mt_fh_load_all;
    g.mt_fh_reset();                                                   // New Game: no save.game_loaded
    g.global.mp_partner = { player_id: '0123456789abcdef' };
    const n = plain(g.mt_fh_snapshot_part());
    assert.equal(n.state, 'new');
    assert.equal(n.farm, '77');
    g.mt_fh_load_all = () => [];
    g.mt_fh_on_loaded({ save_path: '/s/game-77-autosave.sav' });       // the same farm loaded from a file without figure file
    g.Game.last_serde_path = '/s/game-77-autosave.sav';
    assert.equal(plain(g.mt_fh_snapshot_part()).state, 'none');
    g.global.mp_partner = undefined;
    g.mt_fh_load_all = realLoadAll;
});

test('H2: a figure file with broken entries does not count', () => {
    const files = {};
    Object.assign(g, { file_exists: () => true, try_read_json_file: (p) => files[p] });
    const ok = { ver: 1, figs: [{ keys: ['c:a'], sec: { id: {} } }] };
    files.a = ok; assert.ok(g.mt_fh_read_file('a'));
    for (const bad of [{ ver: 1, figs: [{ sec: {} }] }, { ver: 1, figs: [{ keys: 'c:a', sec: {} }] }, { ver: 1, figs: [{ keys: ['c:a'], sec: [] }] },
        { ver: 1, figs: [5] }, { ver: 1, figs: Array.from({ length: 9 }, () => ({ keys: ['c:a'], sec: {} })) }]) {
        files.b = bad; assert.equal(g.mt_fh_read_file('b'), undefined);
    }
});

test('M2: the epoch comes from the random hex helper', () => {
    g.mp_random_hex = () => 'deadbeef';
    g.global.mp_fh_ep = undefined;
    assert.equal(g.mt_fh_epoch(), 'deadbeef');
});

test('S49-3: a section without a key apply reads is bad; a figure that sets nothing is no figure', () => {
    for (const mut of [(f) => { f.id = {}; }, (f) => { delete f.id.pronouns; }, (f) => { delete f.inv.armor; }, (f) => { delete f.look.preset_index_selected; },
        (f) => { f.core = {}; }, (f) => { f.mail = {}; }, (f) => { f.mount = {}; }]) {
        const f = fig(); mut(f);
        assert.equal(check(f).ok, false);
    }
    for (const f of [{}, { home: { dir: 1 } }, { cheats: { a: 1 } }]) {
        const r = check(f);
        assert.equal(r.ok, false);
        assert.equal(r.bad['*'], 'no section');
    }
    assert.equal(check({ inv: fig().inv }).ok, true); // a partial figure with whole sections still counts
});

test('S49-3: the day section no longer needs the flags apply reads (apply reads them with [$])', () => {
    assert.equal(check({ day: { ate_soup: true }, id: fig().id }).ok, true);
});

test('S49-4: pronouns, songs, the bell and the quest artifacts are checked field by field', () => {
    for (const mut of [(f) => { f.id.pronouns = { eng: 5 }; }, (f) => { f.id.pronouns = []; }, (f) => { f.id.pronouns = { eng: 'x'.repeat(41) }; },
        (f) => { f.book.song_overrides = { farm: 5 }; }, (f) => { f.book.dyn_song_overrides = []; }, (f) => { f.book.bell_sound = 7; },
        (f) => { f.book.quest_artifacts = { a: [1] }; }, (f) => { f.book.quest_artifacts = { a: { b: {} } }; }, (f) => { f.book.quest_artifacts = { ['k'.repeat(65)]: 1 }; }]) {
        const f = fig(); mut(f);
        assert.equal(check(f).ok, false);
    }
    const f = fig();
    f.book.song_overrides = { farm: 's1', nowhere: 's1', ['farm']: 's1' }; f.book.song_overrides.n = 'bad';
    f.book.dyn_song_overrides = { 12: 's1', x: 's1', 13: 'nope' };
    f.book.bell_sound = 'school_bell';
    f.book.quest_artifacts = { festival_small_placeable: { item: 'axe_worn' }, festival_selected_small_animal: 3, festival_cosmetic: null };
    const r = check(f);
    assert.equal(r.ok, true);
    assert.deepEqual(Object.keys(r.sec.book.song_overrides), ['farm']);
    assert.deepEqual(Object.keys(r.sec.book.dyn_song_overrides), ['12']);
    assert.equal(r.sec.book.bell_sound, 'school_bell');
    assert.equal(r.sec.book.quest_artifacts.festival_selected_small_animal, 3);
    assert.deepEqual(r.sec.book.quest_artifacts.festival_small_placeable, { item: 'axe_worn' });
    const u = fig(); u.book.bell_sound = 'gone';
    const ru = check(u);
    assert.equal(ru.ok, true); assert.equal(ru.sec.book.bell_sound, undefined); assert.equal(ru.warns.length, 1);
});

test('S49-4: the bars and their maxima start above 0', () => {
    for (const k of ['health_current', 'base_health', 'base_stamina']) {
        const f = fig(); f.core.stats[k] = 0;
        assert.equal(check(f).ok, false, k);
    }
    const f = fig(); f.core.stats.stamina_current = 0; f.core.stats.mana_max = 0;
    assert.equal(check(f).ok, true);
});

test('S49-5: gold in a pouch above the loot cap, a date photo and a plain stack are kept', () => {
    let f = fig(); f.inv.inventory[0].item.gold_to_gain = 5000; f.inv.inventory[2].item.date_photo = 7;
    let r = check(f);
    assert.equal(r.ok, true); assert.deepEqual(r.warns, []);
    assert.equal(r.sec.inv.inventory[0].item.gold_to_gain, 5000);
    assert.equal(r.sec.inv.inventory[2].item.date_photo, 7);
    for (const v of [1.5, -2, 'x', 1e9]) { f = fig(); f.inv.inventory[0].item.date_photo = v; assert.equal(check(f).ok, false, String(v)); }
    f = fig(); f.inv.inventory[0].item.gold_to_gain = -1; assert.equal(check(f).ok, false);
});

test('S49-2: only a joiner sets the figure: after a leave (role off) the next world copy sets nothing', () => {
    let applied = 0;
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'off', mt_fh_apply: () => { applied++; return { ok: true, applied: ['id'], failed: [], bad: {}, warns: [] }; }, show_debug_message: () => {} });
    g.mt_fh_reset();
    const r = g.mt_fh_snapshot_apply({ farmhand: { ep: 'e5', state: 'known', seen: true, fig: { id: {} } } });
    assert.equal(r, undefined);
    assert.equal(applied, 0);
    assert.equal(g.global.mp_fh_ep_applied, undefined);
});

test('S49-8: a figure file that does not match the save is used but reported, on the host and for the joiner', () => {
    const notes = [];
    Object.assign(g, { mt_fh_enabled: () => true, mt_role: () => 'join', mt_fh_notice: (k) => notes.push(k), show_debug_message: () => {},
        mt_fh_apply: () => ({ ok: true, applied: ['id'], failed: [], bad: {}, warns: [] }) });
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e6', state: 'known', stale: true, seen: true, fig: { id: {} } } });
    assert.deepEqual(notes, ['fh_stale']);
    g.mt_fh_reset();
    g.mt_fh_snapshot_apply({ farmhand: { ep: 'e7', state: 'known', stale: false, seen: true, fig: { id: {} } } });
    assert.deepEqual(notes, ['fh_stale']);
    Object.assign(g, { mmapi_log_warn: () => {}, MT_MOD: 'm', CALENDAR: { time: 5 }, CLOCK: { time: 6 } });
    g.mt_fh_settle = realSettle;
    g.mt_fh_reset();
    g.global.mp_fh_cands = [{ file: { fp: { wcal: 99, wclk: 1 }, figs: [] }, gen: 0 }];
    g.mt_fh_settle();
    assert.deepEqual(notes, ['fh_stale', 'fh_stale']);
});
