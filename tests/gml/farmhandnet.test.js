// Offline tests of the host's part check in mod/gml/MpFarmhandNet.gml (docs/PLAN-HOSTSAVE.md section 5, HS10, HS17). Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const dir = path.join(__dirname, '..', '..', 'mod', 'gml');
const g = load([path.join(dir, 'MpFarmhand.gml'), path.join(dir, 'MpFarmhandNet.gml')]);
Object.assign(g, {
    mt_fht_after_apply: () => false, mt_fht_game_tick: () => {}, mt_fht_once: () => {}, mt_fht_host_unknown: () => undefined, // MpFarmhandTitle.gml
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
    assert.equal(g.mt_fhn_valid_key(Number('7656119' + '8000000042')), false); // built at run time: no id literal in the repo
});

test('HS17: her epoch is stale once the host shows another one; no host epoch yet is not stale', () => {
    assert.equal(g.mt_fhn_stale(EP, 'beef0002'), true);
    assert.equal(g.mt_fhn_stale(EP, EP), false);
    assert.equal(g.mt_fhn_stale(EP, undefined), false); // an older host, or the host has not said yet
    assert.equal(g.mt_fhn_stale(EP, ''), false);
    assert.equal(g.mt_fhn_stale(EP, 7), false);
});

// ---------------------------------------------------------------- review follow-up (2026-12-08): the host's files and store

// One host (or joiner) with a disk in memory and a clock of its own.
function world(role = 'host') {
    const fs = new Map();
    const w = { fs, now: 0, role, connected: true };
    const g2 = load([path.join(dir, 'MpFarmhand.gml'), path.join(dir, 'MpFarmhandNet.gml')]);
    Object.assign(g2, {
        mt_fht_after_apply: () => false, mt_fht_game_tick: () => {}, mt_fht_once: () => {}, mt_fht_host_unknown: () => undefined, // MpFarmhandTitle.gml
        is_real: (v) => typeof v === 'number', is_array: Array.isArray, abs: Math.abs, min: Math.min,
        json_stringify: JSON.stringify, string_pos: (n, h) => h.indexOf(n) + 1, array_push: (a, v) => a.push(v),
        string_copy: (s, i, n) => s.substr(i - 1, n), string: (v) => String(v), string_char_at: (s, i) => s.charAt(i - 1), global: {},
        get_timer: () => w.now, show_debug_message: () => {}, mp_diag_err: () => {}, GAME_VERSION: 'g', MT_VERSION: 'm', MT_MOD: 'mt',
        mmapi_mod_data_dir: () => '/data', mt_role: () => w.role, mp_is_host: () => w.role === 'host', mp_random_hex: () => EP,
        mp_partner_connected: () => w.connected, mp_asleep: () => false,
        file_exists: (p) => fs.has(p), file_delete: (p) => fs.delete(p), file_rename: (a, b) => { fs.set(b, fs.get(a)); fs.delete(a); },
        try_read_json_file: (p) => JSON.parse(fs.get(p)), save_json_file: (p, d) => fs.set(p, JSON.stringify(d)),
        mp_dir: () => '/mp', CALENDAR: { time: 86400 },
        mmapi_modsave_prefix: () => 'farmA', Game: { last_serde_path: '' }, struct_remove: (s, k) => { delete s[k]; }, save_text_file: (p, s) => fs.set(p, s), array_concat: (a, b) => a.concat(b),
    });
    g2.mt_fh_has = () => true;
    g2.mt_fh_item_sane_json = () => 0;
    g2.mt_fh_enabled = () => true;
    g2.mt_fh_notice = () => {};
    g2.mt_fhn_status?.({ peer_key: 'c:aaaaaaaaaaaaaaaa' }); // the relay has bound her key (mp_status.json)
    w.g = g2;
    w.feed = (key, parts) => { fs.set('/mp/fh_in.json', JSON.stringify({ key, parts })); return g2.mt_fhn_host_poll(); };
    w.tick = (us) => { w.now += us; g2.mt_fhn_host_tick(); };
    return w;
}
const KA = 'c:aaaaaaaaaaaaaaaa';
const SAV = '/saves/game-farmA-autosave.sav', FILE = '/data/saves/farmA-autosave.fh.json';
const ident = () => ({ name: 'Mia', birthday: 5, pronouns: { eng: 'she' } });
const looks = () => ({ presets: [{ assets: [{ name: 'eyes_default', lut_index: 1 }], skin_tone: 2, eyes: 0 }], preset_index_selected: 0 });
const whole = (rev, f = '') => [part('id', rev, ident(), { f }), part('look', rev + 1, looks(), { f }), part('inv', rev + 2, inv(), { f }), part('core', rev + 2, core(), { f })];
// A night save with her figure as filed so far.
const nightSave = (w) => {
    w.fs.set(FILE, JSON.stringify({ ver: 1, fp: { wcal: 86400, wclk: 21600 }, figs: plain(w.g.mt_fh_store()) }));
    w.g.mt_fhn_on_saving({ save_path: SAV });
    return w.fs.get(FILE);
};
const stoneBag = () => { const b = inv(); b.inventory[5] = slot('turnip', 2); return b; };

test('review A-F1: a figure that fails to apply starts no transport, so her own figure never goes over the host\'s', () => {
    const w = world('join'); const { g: j } = w;
    j.mt_fh_apply = () => ({ ok: false, applied: [], failed: ['inv'], undone: true, bad: {}, warns: [] });
    j.mt_fh_snapshot_apply({ farmhand: { ep: 'e1', state: 'known', seen: true, rev: 40, fig: { id: {} } } });
    assert.equal(j.global.mp_fh_leave, 'fh_leave');
    assert.equal(j.global.mp_fhn_j, undefined);
    assert.equal(j.mt_fhn_join_ready(), false); // mt_fhn_bye (the leave that follows) sends nothing
    j.mt_fh_reset();
    j.mt_fh_apply = () => ({ ok: true, applied: ['inv'], failed: [], undone: false, bad: {}, warns: [] });
    j.mt_fh_snapshot_apply({ farmhand: { ep: 'e2', state: 'known', seen: true, rev: 40, fig: { id: {} } } });
    assert.equal(j.global.mp_fhn_j.ep, 'e2');
    assert.equal(j.global.mp_fhn_j.rev, 40);
    j.mt_fh_reset();
    j.mt_fh_snapshot_apply({ farmhand: { ep: 'e3', state: 'known', seen: true, rev: 40 } }); // known, but no figure in the copy
    assert.equal(j.global.mp_fhn_j, undefined);
    j.mt_fh_reset();
    j.mt_fh_snapshot_apply({ farmhand: { ep: 'e4', state: 'new', seen: true } }); // the host has none: hers travels
    assert.equal(j.global.mp_fhn_j.ep, 'e4');
});

test('review A-F2: the bag alone does not end a wait; the pair does once it is filed', () => {
    const h = host();
    assert.equal(accept(h, part('inv', 7, inv(), { f: 'eod' })).put, undefined);
    assert.equal(h.seen, 0);
    assert.notEqual(accept(h, part('core', 7, core(), { f: 'eod' })).put, undefined);
    assert.equal(h.seen, 7);
});

test('review A-F3: a journal save that ran out of time takes her answer once, and only for a while', () => {
    for (const late of [false, true]) {
        const w = world(); const { g: h } = w;
        w.feed(KA, whole(1));
        h.global.mp_partner = { player_id: 'aaaaaaaaaaaaaaaa', fhr: 9, fhe: EP, fha: undefined };
        const sv = { q: 1, t0: w.now };
        assert.equal(h.mt_fhn_save_ready(sv), false);
        w.now += 2000001;
        assert.equal(h.mt_fhn_save_ready(sv), true); // out of time
        w.fs.set('/data/saves/farmA-7.fh.json', JSON.stringify({ ver: 1, fp: { wcal: 86400, wclk: 21600 }, figs: plain(h.mt_fh_store()) }));
        h.mt_fhn_on_saving({ save_path: '/saves/game-farmA-7.sav' });
        if (late) { w.tick(10000001); }
        h.global.mp_partner.fha = 1;
        w.feed(KA, [part('inv', 9, stoneBag()), part('core', 9, core())]);
        w.tick(1000);
        const after = JSON.parse(w.fs.get('/data/saves/farmA-7.fh.json'));
        assert.equal(after.figs[0].sec.inv.inventory[5].count, late ? 0 : 2);
        assert.deepEqual(after.fp, { wcal: 86400, wclk: 21600 });
        const once = w.fs.get('/data/saves/farmA-7.fh.json');
        w.feed(KA, [part('inv', 10, inv()), part('core', 10, core())]);
        h.global.mp_partner.fhr = 10;
        w.tick(1000);
        assert.equal(w.fs.get('/data/saves/farmA-7.fh.json'), once);
    }
});

test('review A-F3: a save that had her answer in time opens no late write', () => {
    const w = world(); const { g: h } = w;
    w.feed(KA, whole(1));
    h.global.mp_partner = { player_id: 'aaaaaaaaaaaaaaaa', fhr: 3, fhe: EP, fha: 1 };
    assert.equal(h.mt_fhn_save_ready({ q: 1, t0: w.now }), true);
    const night = nightSave(w);
    w.feed(KA, [part('inv', 9, stoneBag()), part('core', 9, core())]);
    h.global.mp_partner.fhr = 9;
    w.tick(1000);
    assert.equal(w.fs.get(FILE), night);
});

test('review B-F1: her morning figure replaces the night save\'s file once', () => {
    const w = world(); const { g: h } = w;
    w.feed(KA, whole(1, 'eod'));
    const night = nightSave(w);
    w.feed(KA, [part('inv', 5, stoneBag(), { f: 'morn' }), part('core', 5, core(), { f: 'morn' })]);
    assert.equal(w.fs.get(FILE), night);
    w.tick(1500001);
    const morn = w.fs.get(FILE);
    assert.equal(JSON.parse(morn).figs[0].sec.inv.inventory[5].count, 2);
    w.feed(KA, [part('day', 6, day(), { f: 'morn' })]); // a second morning for the same save
    w.tick(1500001);
    assert.equal(w.fs.get(FILE), morn);
});

test('lab HS6: parts of her day before that arrive after the night save do not close its file', () => {
    const w = world();
    w.feed(KA, whole(1, 'eod'));
    nightSave(w);
    w.feed(KA, [part('day', 5, { ...day(), has_gossiped_today: true }, { cal: 0, f: 'eod' }), part('mount', 6, { mount: undefined }, { cal: 0 })]);
    w.feed(KA, [part('inv', 7, stoneBag(), { f: 'morn' }), part('core', 7, core(), { f: 'morn' })]);
    w.tick(1500001);
    assert.equal(JSON.parse(w.fs.get(FILE)).figs[0].sec.inv.inventory[5].count, 2);
});

test('review B-F1: a part flagged "morn" after other parts came since the save puts nothing on disk', () => {
    const w = world(); const { g: h } = w;
    w.feed(KA, whole(1, 'eod'));
    const night = nightSave(w);
    w.now += 3600e6;
    w.feed(KA, [part('inv', 5, stoneBag()), part('core', 5, core())]); // she takes two turnips out of a chest, hours after the save
    w.feed(KA, [part('day', 6, day(), { f: 'morn' })]);
    w.tick(1500001);
    assert.equal(w.fs.get(FILE), night);
    assert.equal(h.global.mp_fhn_h.morn_at, undefined);
});

test('review B-F1: a change right after her morning parts does not ride into the night save\'s file', () => {
    const w = world();
    w.feed(KA, whole(1, 'eod'));
    nightSave(w);
    w.feed(KA, [part('day', 5, { ...day(), has_gossiped_today: true }, { f: 'morn' })]);
    w.feed(KA, [part('inv', 6, stoneBag()), part('core', 6, core())]); // before the quiet time is over
    w.tick(1500001);
    const disk = JSON.parse(w.fs.get(FILE));
    assert.equal(disk.figs[0].sec.day.has_gossiped_today, true); // the morning went in
    assert.equal(disk.figs[0].sec.inv.inventory[5].count, 0);    // the later change did not
});

test('review B-F1b: after another save was loaded, nothing is written into the first save\'s file', () => {
    const w = world(); const { g: h } = w;
    w.feed(KA, whole(1, 'eod'));
    const night = nightSave(w);
    h.mt_fh_reset(); // title, then another farm: empty store
    assert.equal(h.global.mp_fhn_saved, undefined);
    w.feed(KA, [part('day', 1, day(), { f: 'morn' })]);
    w.tick(1500001);
    assert.equal(w.fs.get(FILE), night);
});

test('review B-F1: she sends "morn" only for a day change, not for a leave and a rejoin', () => {
    assert.equal(g.mt_fhn_new_day(86400, 172800), true);
    assert.equal(g.mt_fhn_new_day(undefined, 172800), false);
    assert.equal(g.mt_fhn_new_day(86400, undefined), false);
    assert.equal(g.mt_fhn_new_day(86400, 86400), false);
});

test('review B-F2: "home" is rebuilt field by field, never the struct that arrived', () => {
    const h = host();
    const pos = { dyn_index: null, location_id: 'farm', pos: { x: 1, y: 2, z: { deep: 'x'.repeat(1000) } }, extra: [1, 2] };
    const r = g.mt_fhn_accept(h, part('home', 1, { save_position: pos, last_bed_used: { location_id: 'farm', ni: 688, more: {} }, dir: 0 }), has, sane);
    assert.equal(r.ok, true);
    assert.notEqual(r.put.home.save_position, pos);
    assert.deepEqual(plain(r.put.home), { save_position: { location_id: 'farm', pos: { x: 1, y: 2 } }, last_bed_used: { location_id: 'farm', ni: 688 }, dir: 0 });
    const bad = (d) => accept(host(), part('home', 1, d)).ok;
    assert.equal(bad({ save_position: { location_id: 'farm', pos: { x: 'a', y: 2 } } }), false);
    assert.equal(bad({ save_position: { location_id: 'nowhere', pos: { x: 1, y: 2 } } }), false);
    assert.equal(bad({ last_bed_used: { location_id: 'farm', ni: {} } }), false);
    assert.equal(bad({ dir: 'x'.repeat(200) }), false);
    assert.equal(bad({ dir: 1 }), true);
});

test('review B-F3: a new figure is filed once it is whole; a partner with changing ids cannot fill the store', () => {
    const w = world(); const { g: h } = w;
    for (let i = 0; i < 8; i++) { w.feed('c:' + String(i).repeat(16), [part('mail', 1, { inbox: [] })]); }
    assert.equal(h.mt_fh_store().length, 0); // a figure with only "mail" or "home" would end every later join of this key
    w.feed(KA, whole(1).slice(0, 2));
    assert.equal(h.mt_fhn_entry(KA), undefined);
    w.feed(KA, whole(1).slice(2));
    assert.deepEqual(Object.keys(h.mt_fhn_entry(KA).sec).sort(), ['core', 'id', 'inv', 'look']);
    assert.equal(h.mt_fhn_entry(KA).name, 'Mia');
    // Whole figures under other ids: two new ones per epoch, then "store full" and the filed ones stay.
    w.feed('c:' + '1'.repeat(16), whole(1));
    w.feed('c:' + '2'.repeat(16), whole(1));
    assert.equal(h.mt_fh_store().length, 2);
    assert.equal(h.global.mp_fhn_h.why, 'store full');
    w.feed(KA, [part('day', 9, day())]); // the filed one goes on
    assert.deepEqual(plain(h.mt_fhn_entry(KA).sec.day), day());
});

test('review B-F4: an installation id another figure carries is not bound to a second one', () => {
    const w = world(); const { g: h } = w;
    const VICTIM = 'bbbbbbbbbbbbbbbb', S = 's:' + '0'.repeat(32);
    h.global.mp_partner = { player_id: VICTIM };
    w.feed('c:' + VICTIM, whole(1));
    w.feed(S, whole(1)); // a Steam key that states the victim's id
    assert.equal(h.global.mp_fhn_h.why, 'key');
    assert.equal(h.mt_fh_store().length, 1);
    assert.deepEqual(plain(h.mt_fh_store()[0].keys), ['c:' + VICTIM]);
});

// ---------------------------------------------------------------- second review follow-up (2026-12-08)

test('review2 B-1: a counter far above the last filed one is refused; it neither freezes the figure nor ends a wait', () => {
    const h = host(5);
    assert.equal(accept(h, part('day', 1e12, day())).why, 'counter');
    assert.equal(h.max, 5);
    assert.equal(h.seen, 5); // a wait of the host does not end on it either
    assert.equal(accept(h, part('day', 6, day())).ok, true); // her honest next part still passes
    assert.equal(accept(h, part('day', 6 + 1000000, day())).ok, true); // the step itself is allowed
    assert.equal(accept(h, part('day', 6 + 1000000 + 1000001, day())).why, 'counter');
});

test('review2 B-2: her morning figure goes into the night save\'s file only for a minute after that save', () => {
    const w = world(); const { g: h } = w;
    w.feed(KA, whole(1, 'eod'));
    const night = nightSave(w);
    w.now += 60e6;
    w.feed(KA, [part('inv', 5, stoneBag(), { f: 'morn' }), part('core', 5, core(), { f: 'morn' })]);
    w.tick(1500001);
    assert.equal(w.fs.get(FILE), night);
    assert.equal(h.global.mp_fhn_saved.open, false);
});

test('review2 B-2: parts flagged "morn" that keep coming do not hold the file open past the minute', () => {
    const w = world();
    w.feed(KA, whole(1, 'eod'));
    nightSave(w);
    w.now += 1e6;
    w.feed(KA, [part('day', 5, { ...day(), has_gossiped_today: true }, { f: 'morn' })]);
    for (let i = 0; i < 58; i++) { w.tick(1e6); w.feed(KA, [part('day', 6 + i, { ...day(), has_gossiped_today: true, ate_soup: i % 2 === 0 }, { f: 'morn' })]); }
    w.tick(1e6); // 60 s after the save
    w.feed(KA, [part('inv', 100, stoneBag(), { f: 'morn' }), part('core', 100, core(), { f: 'morn' })]);
    w.tick(1500001);
    const disk = JSON.parse(w.fs.get(FILE));
    assert.equal(disk.figs[0].sec.day.has_gossiped_today, true); // what came in time went in
    assert.equal(disk.figs[0].sec.inv.inventory[5].count, 0);    // what came after the minute did not
});

test('review2 A-3: without a key bound by the relay (Steam without salt) the host waits for nothing', () => {
    const w = world(); const { g: h } = w;
    h.global.mp_partner = { player_id: 'aaaaaaaaaaaaaaaa', fhr: 9, fhe: EP };
    assert.equal(h.mt_fhn_day_ok(), false); // bound: the night waits for her figure
    w.now += 5000001;
    assert.equal(h.mt_fhn_day_ok(), true);
    h.mt_fhn_status({ role: 'host' });      // no peer_key: her parts are dropped by the relay, nothing can arrive
    h.global.mp_fhn_day = undefined;
    assert.equal(h.mt_fhn_day_ok(), true); // (the journal's save is not held either: mt_fhn_save_begin wants a part of this epoch)
    h.mt_fhn_status({ role: 'host', peer_key: 7 });
    assert.equal(h.mt_fhn_day_ok(), true);
});

test('review2 A-2: the host says how many parts it took; a refused part and a figure that is not filed do not count', () => {
    const w = world(); const { g: h } = w;
    const said = () => { const s = { fhg: 'old' }; h.mt_fhn_fill(s); return s.fhg; };
    assert.equal(said(), 0);
    w.feed(KA, whole(1));
    assert.equal(said(), 4);
    w.feed(KA, [part('day', 9, { has_gossiped_today: 'yes' })]); // refused by the check
    assert.equal(said(), 4);
    w.feed(KA, [part('inv', 10, inv())]); // a bag whose stats never come is not filed, she sees one part missing
    assert.equal(said(), 5);
    for (const k of ['1', '2', '3']) { w.feed('c:' + k.repeat(16), whole(1)); } // the third new figure: store full, pair not filed
    assert.equal(h.global.mp_fhn_h.why, 'store full');
    assert.equal(said(), 0); // nothing of a figure that finds no place counts
});

test('review2 A-2: she counts the parts she hands to the relay, and sends everything again when the host took fewer', () => {
    const w = world('join'); const { g: j } = w;
    j.mt_fhn_on_epoch({ ep: EP, state: 'known', rev: 40 });
    const s = j.global.mp_fhn_j;
    s.q.push(part('inv', 41, inv()), part('core', 41, core()));
    s.sent.inv = 'x'; s.sent.core = 'y';
    assert.equal(j.mt_fhn_write(s), true);
    assert.equal(s.out, 2);
    s.q.push(part('day', 42, day()));
    assert.equal(j.mt_fhn_write(s), false); // the relay has not taken the list before
    assert.equal(s.out, 2);
    w.fs.delete('/mp/fh_out.json'); // taken, and lost on the way
    assert.equal(j.mt_fhn_write(s), true);
    assert.equal(s.out, 3);
    const lost = (got, busy = false) => j.mt_fhn_lost(s, got, busy, w.now);
    assert.equal(lost(1, true), false);          // a list still lies there: not yet
    assert.equal(lost(1), false);                // quiet from here
    w.now += 4e6;
    assert.equal(lost(1), false);
    w.now += 1000001;
    assert.equal(lost(undefined), false);        // an older host says nothing: never
    assert.equal(lost(1), false);                // quiet starts over
    w.now += 5000001;
    assert.equal(lost(1), true);                 // 3 handed out, 1 taken, 5 s of quiet
    assert.deepEqual(plain(s.sent), {});         // every section goes out once more
    assert.equal(s.again, 1);
    const wrote = (n) => { s.out += n; s.quiet_at = undefined; }; // as mt_fhn_write leaves it
    wrote(3);                                    // the three again, all taken this time
    lost(4); w.now += 5000001;
    assert.equal(lost(4), false);                // the old gap is known, nothing new is missing
    for (let i = 0; i < 6; i++) { wrote(1); lost(4); w.now += 5000001; lost(4); }
    assert.equal(s.again, 5);                    // a host that keeps refusing is not sent to for ever
});

test('review2 A-2: what the host counted before her game started is no gap', () => {
    const w = world('join'); const { g: j } = w;
    j.mt_fhn_on_epoch({ ep: EP, state: 'known', rev: 40 });
    const s = j.global.mp_fhn_j;
    j.mt_fhn_lost(s, 30, false, 0);
    assert.equal(j.mt_fhn_lost(s, 30, false, 5000001), false);
    s.out = 2; s.quiet_at = undefined; // a pair went out and never arrived
    assert.equal(j.mt_fhn_lost(s, 30, false, 6000000), false);
    assert.equal(j.mt_fhn_lost(s, 30, false, 12000000), true);
});

test('review2 B-3: an id she states later is not hung on a figure that came under an installation key', () => {
    const w = world(); const { g: h } = w;
    h.global.mp_partner = { player_id: 'aaaaaaaaaaaaaaaa' };
    w.feed(KA, whole(1));
    h.global.mp_partner = { player_id: 'bbbbbbbbbbbbbbbb' };
    w.feed(KA, [part('day', 9, day())]);
    assert.deepEqual(plain(h.mt_fhn_entry(KA).keys), [KA]);
    assert.equal(h.mt_fhn_entry('c:bbbbbbbbbbbbbbbb'), undefined);
});

test('review2 B-4: with the switch off, and for a joiner, a save leaves the transport alone and cannot throw', () => {
    const w = world(); const { g: h } = w;
    h.mt_fh_enabled = () => false;
    h.mt_fhn_on_saving({ save_path: SAV });
    assert.equal(h.global.mp_fhn_saved, undefined);
    h.mt_fh_enabled = () => true;
    w.role = 'join';
    h.mt_fhn_on_saving({ save_path: SAV });
    assert.equal(h.global.mp_fhn_saved, undefined);
    w.role = 'host';
    h.mt_fhn_on_saving(undefined);
    assert.equal(h.global.mp_fhn_saved, undefined);
});

test('lab HS4b: a bag left waiting by a game of hers that ended is never filed with the stats of her next game', () => {
    const w = world(); const { g: h } = w;
    h.global.mp_partner = { player_id: 'aaaaaaaaaaaaaaaa' };
    w.feed(KA, whole(1));                     // filed up to counter 3
    w.feed(KA, [part('inv', 4, stoneBag())]); // her game ends between the bag and its stats (kill 0.3 s after a quick stack)
    const copy = plain(h.mt_fh_snapshot_part());
    assert.equal(copy.state, 'known');
    const r = copy.rev + 1;                   // her next game counts on from the copy (mt_fhn_on_epoch)
    w.feed(KA, [part('inv', r, inv()), part('core', r, core())]);
    assert.equal(h.global.mp_fhn_h.bad, 0);
    assert.equal(h.mt_fhn_entry(KA).sec.inv.inventory[5].count, 0); // the bag of her new game, not the one left waiting
});

test('lab HS4b: a part of her first list that the host did not take is seen as missing', () => {
    const w = world('join'); const { g: j } = w;
    j.global.mp_partner = { fhe: EP, fhg: 39 }; // the host's count as her game starts
    j.mt_fhn_on_epoch({ ep: EP, state: 'known', rev: 35 });
    const s = j.global.mp_fhn_j;
    s.out = 9;
    j.mt_fhn_lost(s, 47, false, 0);
    assert.equal(j.mt_fhn_lost(s, 47, false, 5000001), true); // 9 went out, the host took 8
});
