// Offline tests of the pure part of mod/gml/MpFarmhandTitle.gml (S49-2b, docs/PLAN-HOSTSAVE.md sections 4, 6, 7): which save the
// joiner starts from the title, which of her saves count, when the rest rule runs. Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpFarmhandTitle.gml'), { is_real: (v) => typeof v === 'number' },
    ['mt_fht_pick_saves', 'mt_fht_decide', 'mt_fht_behind']);

const FARM = '61889683';
const row = (path, tag, farm, name = 'Mia') => ({ path, tag, farm, name });
const fig = (name = 'Mia') => ({ id: { name, birthday: 5, pronouns: { eng: 'she' } } });
const part = (state, extra = {}) => ({ farm: FARM, ep: 'e1', state, stale: false, seen: true, ...extra });
const decide = (p, saves) => plain(g.mt_fht_decide(p, saves));
const saves = (rows, farm = FARM) => plain(g.mt_fht_pick_saves(rows, farm));
const NONE = { temp: undefined, guest: undefined };

test('her saves: the temporary save of this farm and the newest unmarked guest save; never a solo farm or a host save', () => {
    const rows = [row('solo', undefined), row('host', 'save_tag_host'), row('t-other', 'save_tag_temp', '999'),
        row('t-this', 'save_tag_temp', FARM), row('t-this-old', 'save_tag_temp', FARM), row('guest', 'save_tag_guest'),
        row('guest-old', 'save_tag_guest'), row('backup', 'save_tag_backup')];
    assert.deepEqual(saves(rows), { temp: { path: 't-this', name: 'Mia' }, guest: 'guest' });
});

test('a temporary save of another farm is never hers here; without a farm (the start as before) her newest temporary save is her guest save', () => {
    const rows = [row('t-other', 'save_tag_temp', '999'), row('solo', undefined)];
    assert.deepEqual(saves(rows), {});
    assert.deepEqual(plain(g.mt_fht_pick_saves([row('t', 'save_tag_temp', FARM), row('g', 'save_tag_guest')], undefined)), { guest: 't' }); // plain() drops undefined fields
    assert.deepEqual(plain(g.mt_fht_pick_saves([row('solo', undefined), row('t', 'save_tag_temp', '')], '')), { guest: 't' });
});

test('known: her temporary save of this farm when it carries the figure\'s name, else New Game filled from the figure', () => {
    const t = { temp: { path: 't', name: 'Mia' }, guest: 'g' };
    assert.deepEqual(decide(part('known', { fig: fig() }), t), { act: 'load', path: 't' });
    assert.deepEqual(decide(part('known', { fig: fig('Other') }), t), { act: 'new', fill: true });
    assert.deepEqual(decide(part('known', { fig: fig() }), { temp: undefined, guest: 'g' }), { act: 'new', fill: true }); // HS2: never the guest save
    assert.deepEqual(decide(part('known', { fig: fig(), stale: true }), t), { act: 'load', path: 't' });
});

test('new: New Game with free creation, also with saves of hers around', () => {
    assert.deepEqual(decide(part('new'), { temp: { path: 't', name: 'Mia' }, guest: 'g' }), { act: 'new', fill: false });
});

test('none: her temporary save of this farm, else her newest guest save, else New Game', () => {
    assert.deepEqual(decide(part('none'), { temp: { path: 't', name: 'X' }, guest: 'g' }), { act: 'load', path: 't' });
    assert.deepEqual(decide(part('none'), { temp: undefined, guest: 'g' }), { act: 'load', path: 'g' });
    assert.deepEqual(decide(part('none'), NONE), { act: 'new', fill: false });
    assert.deepEqual(decide(part('whatever'), NONE), { act: 'new', fill: false });
});

test('the host does not know her yet, or asks, or her figure is broken: she does not start', () => {
    assert.deepEqual(decide(part('known', { seen: false, fig: fig() }), NONE), { act: 'wait' });
    assert.deepEqual(decide({ farm: FARM, ep: 'e1', state: 'none' }, NONE), { act: 'wait' });
    assert.deepEqual(decide(part('ask'), NONE), { act: 'ask' });
    assert.deepEqual(decide(part('bad'), { temp: { path: 't', name: 'Mia' }, guest: 'g' }), { act: 'bad' });
});

test('a copy without the figure part (host without the switch, older build): the start as before', () => {
    assert.deepEqual(decide(undefined, NONE), { act: 'old' });
    assert.deepEqual(decide('x', NONE), { act: 'old' });
});

test('rest rule: once her day lies before the world\'s, not on the same day, not for an unknown day', () => {
    const D = 86400;
    assert.equal(g.mt_fht_behind(3 * D + 100, 6 * D + 5, D), true);
    assert.equal(g.mt_fht_behind(6 * D + 100, 6 * D + 5000, D), false);
    assert.equal(g.mt_fht_behind(7 * D, 6 * D, D), false);
    assert.equal(g.mt_fht_behind(0, 6 * D, D), false);
    assert.equal(g.mt_fht_behind(undefined, 6 * D, D), false);
    assert.equal(g.mt_fht_behind('3', 6 * D, D), false);
});

// ---------------------------------------------------------------- the glue (review 2b, F5 to F7): the whole file with stubs for the game
const glue = () => {
    const c = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpFarmhandTitle.gml'), {
        global: {}, is_real: (v) => typeof v === 'number', is_array: Array.isArray, show_debug_message: () => {}, mmapi_log_info: () => {},
        mmapi_log_flush: () => {}, mmapi_log_warn: () => {}, MT_MOD: 'mt', MT_TITLE_POLL_FRAMES: 15, PauseStatus: { CUTSCENE: 1, MENU: 4 },
        PAUSE_STATUS: 0, has_flag: (v, f) => (v & f) !== 0, hud_should_show: () => true, obj_ari: 1, instance_exists: () => true,
        ANCHOR: { popup_is_open: () => false, wrap_for_local: (t) => t }, mt_str: (k) => k, mt_role: () => 'host', mt_fh_enabled: () => true,
        __mt_runtime: () => ({}), mt_fh_store: () => [],
    });
    c.opened = 0;
    c.MultipleChoicePopup = function () { c.opened += 1; this.popup = { close_requested: false }; this.option = () => {}; };
    return c;
};

test('F7: her save carries temp and farm, the host\'s save the block fh; a joiner without a temporary save writes neither', () => {
    const c = glue();
    const d1 = {}; c.global.mp_fht_temp = { farm: FARM }; c.mt_fht_side(d1);
    assert.deepEqual(plain(d1), { temp: true, farm: FARM });
    const d2 = {}; c.global.mp_fht_temp = undefined; c.mt_fht_side(d2);
    assert.deepEqual(plain(d2), { fh: { v: 1 } });
    const d3 = {}; c.mt_role = () => 'join'; c.mt_fht_side(d3);
    assert.deepEqual(plain(d3), {});
    const d4 = {}; c.mt_role = () => 'host'; c.mt_fh_enabled = () => false; c.mt_fht_side(d4);
    assert.deepEqual(plain(d4), {});
});

test('F7: loading her temporary save alone sets the notice; inside the Co-op flow of the title it does not', () => {
    const c = glue();
    c.mt_fht_side_load({ temp: true, farm: FARM, fh: { v: 1 } });
    assert.deepEqual(plain(c.global.mp_fht_temp), { farm: FARM });
    assert.equal(c.global.mp_fht_hint, true);
    assert.equal(c.global.mp_fht_fhblock, true);
    c.__mt_runtime = () => ({ tflow: { role: 'join' } });
    c.mt_fht_side_load({ temp: true, farm: FARM });
    assert.equal(c.global.mp_fht_hint, false);
    c.mt_fht_side_load(undefined);
    assert.equal(c.global.mp_fht_temp, undefined);
    assert.equal(c.global.mp_fht_fhblock, false);
    c.mt_fht_side_load({ temp: true }); // no farm: not a visit save
    assert.equal(c.global.mp_fht_temp, undefined);
});

test('F7: the host asks only when a stored figure waits; "a new character" is remembered per key, a picked figure gets the key once', () => {
    const c = glue();
    assert.equal(c.mt_fht_host_unknown('c:aa'), undefined);                 // nothing stored: a first join
    const st = [{ name: 'Mia', keys: ['c:old'] }];
    c.mt_fh_store = () => st;
    assert.equal(c.mt_fht_host_unknown('c:aa'), 'ask');
    assert.equal(c.global.mp_fht_ask.key, 'c:aa');
    c.mt_fht_ask_answer(0);
    assert.deepEqual(plain(st[0].keys), ['c:old', 'c:aa']);
    assert.equal(c.global.mp_fht_ask, undefined);
    c.mt_fht_ask_answer(0);                                                   // no question open: nothing
    assert.deepEqual(plain(st[0].keys), ['c:old', 'c:aa']);
    c.mt_fht_host_unknown('c:bb'); c.mt_fht_ask_answer(-1);
    assert.equal(c.mt_fht_host_unknown('c:bb'), undefined);
    st[0].keys = Array.from({ length: 8 }, (_, i) => `c:${i}`);               // a full key list takes no ninth key
    c.mt_fht_host_unknown('c:cc'); c.mt_fht_ask_answer(0);
    assert.equal(st[0].keys.length, 8);
});

test('F5: the host\'s question waits for a scene, a talk or a menu to end; she asks again only every 30 s', () => {
    const c = glue();
    c.mt_fh_store = () => [{ name: 'Mia', keys: [] }];
    c.global.mp_fht_ask = { key: 'c:aa', open: false, popup: undefined };
    c.PAUSE_STATUS = 1; c.mt_fht_ask_tick(); assert.equal(c.opened, 0);      // scene
    c.PAUSE_STATUS = 4; c.mt_fht_ask_tick(); assert.equal(c.opened, 0);      // menu
    c.PAUSE_STATUS = 0; c.hud_should_show = () => false; c.mt_fht_ask_tick(); assert.equal(c.opened, 0); // talk (Mist runs)
    c.hud_should_show = () => true; c.mt_fht_ask_tick(); assert.equal(c.opened, 1);
    assert.ok(c.MT_FHT_ASK_AGAIN >= 1800);
});

test('F6: the host gone while she waits for her character: back to the waiting page, no start', () => {
    const c = glue();
    let closed = 0, refreshed = 0;
    c.mt_status_refresh = () => { refreshed += 1; };
    const f = { stage: 'fh', popup: { close_requested: false, close: () => { closed += 1; } }, fht: { done: false, d: { act: 'wait' }, fc: 0, asked: false, tries: 0 } };
    c.__mt_runtime = () => ({ status_data: { state: 'connected', peers: 1 } });
    c.mt_fht_hello = () => {}; c.mp_dir = () => '/x'; c.file_exists = () => false; c.file_delete = () => {}; c.save_json_file = () => {};
    c.mt_fht_tick(f);
    assert.equal(f.stage, 'fh');
    for (const sd of [undefined, { state: 'error', detail: 'unreachable' }, { state: 'listening', peers: 0 }]) {
        f.fht.poll = 1; c.__mt_runtime = () => ({ status_data: sd });
        c.mt_fht_tick(f);
        assert.equal(f.stage, 'route');
        assert.equal(f.fht, undefined);
        f.stage = 'fh'; f.fht = { done: false, d: { act: 'wait' }, fc: 0, asked: false, tries: 0 };
    }
    assert.equal(closed, 3);
    assert.ok(refreshed >= 4);
    assert.equal(c.mt_fht_linked({ state: 'listening', peers: 2 }), true);
});

test('F7: after her figure is set the rest rule runs once when her day lies behind; a failing bed does not stop it', () => {
    const c = glue();
    let rests = 0;
    Object.assign(c, { CALENDAR: { time: 6 * 86400 }, days: (n) => n * 86400, ARI: { last_bed_used: undefined } });
    c.mt_fht_rest = () => { rests += 1; };
    c.mt_fht_bed = () => { throw new Error('no grid'); };
    assert.equal(c.mt_fht_after_apply({ cal: 3 * 86400, fig: { home: {} } }), true);
    assert.equal(c.mt_fht_after_apply({ cal: 6 * 86400 + 5, fig: { home: {} } }), false);
    assert.equal(rests, 1);
});
