// Offline tests 5.5.15: the joiner's chests stay shut while her edits cannot reach the host (no world copy yet, or a lost sort answer),
// and the host refuses a sort request for a chest that is gone or no longer marked at once.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const GML = path.join(__dirname, '../../mod/gml/');
const chest = { object_id: 5, top_left_x: 12, top_left_y: 9, prototype: { interaction_chest: { shipping_bin: false, belongs_to_ari: true } } };
const box = { object_id: 7, top_left_x: 2, top_left_y: 2, prototype: { interaction_chest: { shipping_bin: false, belongs_to_ari: false } } };

function glue() {
    const st = {
        toasts: [], closed: 0, role: 'join', pending: false, menu: undefined,
        Menu: { Storage: 1 }, ObjectId: { AutoFeeder: 8 },
        STORAGE_NODES: { count: () => 0, get: () => undefined },
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined,
        global: { mp_partner: { name: 'Mo' }, mt_claims: {}, mt_sortbox_stale: {}, mp_chests_skip_names: [] },
        mt_role: () => st.role, current_time: () => 1000, is_real: (v) => typeof v === 'number',
        string_pos: (a, b) => b.indexOf(a) + 1,
        object_id_to_string: (id) => ({ 5: 'chest_wood', 7: 'turn_in_box' })[id],
        mt_tr: (k, a) => k + ':' + a.join(','), mt_str: (k) => k, mt_partner_name: () => 'Mo',
        mp_world_apply_pending: () => st.pending, mp_local_only: () => st.localOnly === true, mp_joiner_active: () => st.syncOff !== true,
        create_notification: (t) => st.toasts.push(t),
    };
    st.ANCHOR = { get_menu: (k) => (k === 1 ? st.menu : {}), wrap_for_local: (t) => t };
    const so = load(GML + 'MpSorter.gml', st, ['mt_sorter_key', 'mt_sorter_busy', 'mt_sorter_toast', 'mt_sorter_node_key', 'mt_sorter_node_busy', 'mt_sorter_chest_toast_busy']);
    for (const f of ['mt_sorter_node_key', 'mt_sorter_node_busy', 'mt_sorter_chest_toast_busy', 'mt_sorter_toast']) { st[f] = so[f]; }
    const g = load(GML + 'MpChests.gml', st, ['mp_chests_is_chest', 'mp_chest_lock_kind', 'mp_chest_lock_busy', 'mp_chest_lock_frozen',
        'mp_chest_lock_refuse', 'mp_chest_lock_tick', 'mp_chest_lock_menu_node']);
    return { g, st };
}
const storage = (st, node) => ({ node, close_requested: false, close() { this.close_requested = true; st.closed++; } });

test('joiner without the first world copy: chests do not open, with a hint', () => {
    const { g, st } = glue();
    st.pending = true;
    assert.equal(g.mp_chest_lock_refuse(chest), true);
    assert.deepEqual(st.toasts, ['chest_frozen']);
    assert.equal(g.mp_chest_lock_refuse(box), false); // the turn-in box is no chest
    st.pending = false;
    assert.equal(g.mp_chest_lock_refuse(chest), false);
});

test('joiner one day ahead (local only, no copy asked): chests stay shut', () => {
    const { g, st } = glue();
    st.localOnly = true;
    assert.equal(g.mp_chest_lock_refuse(chest), true);
    st.localOnly = false;
    assert.equal(g.mp_chest_lock_refuse(chest), false);
});

test('world sync off: a stale mark no longer locks the chest forever', () => {
    const { g, st } = glue();
    st.global.mt_sortbox_stale = { '3.:12:9': true };
    st.syncOff = true;
    assert.equal(g.mp_chest_lock_refuse(chest), false);
});

test('host and solo are never frozen by a world copy', () => {
    for (const role of ['host', 'off']) {
        const { g, st } = glue();
        st.role = role; st.pending = true;
        assert.equal(g.mp_chest_lock_refuse(chest), false);
    }
});

test('a chest already open when the copy is pending is closed once, with the hint', () => {
    const { g, st } = glue();
    st.pending = true;
    st.menu = storage(st, chest);
    g.mp_chest_lock_tick();
    g.mp_chest_lock_tick();
    assert.equal(st.closed, 1);
    assert.deepEqual(st.toasts, ['chest_frozen']);
});

test('a sort chest with a lost answer stays shut, link or no link, until the copy clears it', () => {
    const { g, st } = glue();
    st.global.mt_sortbox_stale = { '3.:12:9': true };
    st.global.mp_partner = undefined; // link gone
    assert.equal(g.mp_chest_lock_refuse(chest), true);
    assert.equal(g.mp_chest_lock_refuse({ ...chest, top_left_x: 13 }), false);
    const d = load(GML + 'MpDay.gml', { global: st.global, CALENDAR: { time: 1 } }, ['mp_day_on_world_applied']);
    d.mp_day_on_world_applied();
    assert.deepEqual({ ...st.global.mt_sortbox_stale }, {});
    assert.equal(g.mp_chest_lock_refuse(chest), false);
});

function joiner(partner) {
    const st = { now: 1000, partner, toasts: [], asked: 0, pending: false };
    const g = load(GML + 'MpSorter.gml', {
        mt_role: () => 'join', mp_joiner_active: () => true, mp_world_apply_pending: () => st.pending, mp_request_world_resync: () => st.asked++, MP_RESYNC_RETRY_TICKS: 1200, struct_names_count: (o) => Object.keys(o).length, mp_partner_connected: () => st.partner, current_time: () => st.now,
        mt_sorter_toast: (t) => st.toasts.push(t), mt_str: (k) => k,
        mt_sortbox_menu_node: () => undefined, mt_sorter_key: (l, d, x, y) => `${l}.:${x}:${y}`,
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined,
        MT_SORTBOX_WAIT_MS: 15000, MT_SORTBOX_GRACE_MS: 1000,
        Menu: { Storage: 1 }, ANCHOR: { get_menu: () => ({}) },
        global: { mp_resync_wait: -1, mt_sortbox_wait: { n: { top_left_x: 12, top_left_y: 9 }, loc: 3, di: undefined, until: 2000, ans: false }, mt_sortbox_open: undefined,
            mt_sortbox: {}, mt_sortbox_stale: {}, mp_ev_queue: [] },
    }, ['mt_sortbox_tick', 'mt_sortbox_drop_queued']);
    return { g, st };
}

test('no answer and the link is gone: the sort chest is marked stale', () => {
    const { g, st } = joiner(false);
    st.now = 3000; g.mt_sortbox_tick();
    assert.deepEqual({ ...g.global.mt_sortbox_stale }, { '3.:12:9': true });
});

test('answer in, then the link drops inside the grace: stale too', () => {
    const { g, st } = joiner(false);
    g.global.mt_sortbox_wait.ans = true;
    g.mt_sortbox_tick();
    assert.deepEqual({ ...g.global.mt_sortbox_stale }, { '3.:12:9': true });
    assert.deepEqual(st.toasts, []);
});

test('no answer within 15 s but connected: the slots follow as events, no stale lock', () => {
    const { g, st } = joiner(true);
    st.now = 3000; g.mt_sortbox_tick();
    assert.deepEqual({ ...g.global.mt_sortbox_stale }, {});
});

test('host: a request for a gone, unmarked or malformed chest is answered at once', () => {
    const sent = [];
    const node = { object_id: 7, inventory: {}, prototype: {} };
    let found = node;
    const g = load(GML + 'MpSorter.gml', {
        mp_is_host: () => true, is_real: (x) => typeof x === 'number', is_nullish: (x) => x == null,
        mp_chests_is_chest: () => true, mt_sorter_key: (l, d, x, y) => `${l}.:${x}:${y}`,
        mp_local_only: () => false, mp_emit_event: (e) => sent.push(e), mt_sortbox_run: () => ({ n: 1, c: 1, r: 0, b: 0, busy: false }),
        show_debug_message: () => {}, global: { mt_sortbox: { '3.:5:6': '1' } },
    }, ['mt_sortbox_on_request']);
    const grid = { try_node_index_for_cell: () => (found ? 0 : undefined), node_parent: [node] };
    const ev = { k: 'csort', tx: 5, ty: 6, oid: 7, loc: 3 };
    found = undefined; g.mt_sortbox_on_request(grid, ev);
    assert.deepEqual(sent.splice(0).map((s) => [s.k, s.bad]), [['csortr', true]]);
    found = node; g.mt_sortbox_on_request(grid, { ...ev, oid: 99 });
    assert.deepEqual(sent.splice(0).map((s) => [s.k, s.bad]), [['csortr', true]]);
    g.mt_sortbox_on_request(grid, { ...ev, tx: 9 }); // not marked
    assert.deepEqual(sent.splice(0).map((s) => [s.k, s.bad]), [['csortr', true]]);
    g.mt_sortbox_on_request(grid, { k: 'csort' }); // malformed
    assert.deepEqual(sent.splice(0).map((s) => [s.k, s.bad]), [['csortr', true]]);
    g.mt_sortbox_on_request(grid, ev); // fine: the normal answer
    assert.deepEqual(sent.splice(0).map((s) => [s.k, s.bad]), [['csortr', undefined]]);
});

test('her toast for a bad answer says the chest is gone, not busy', () => {
    const t = [];
    const g = load(GML + 'MpSorter.gml', { mt_sorter_toast: (x) => t.push(x), mt_tr: (k) => k, mt_str: (k) => k, mt_partner_name: () => 'Ari' }, ['mt_sortbox_toast']);
    g.mt_sortbox_toast({ n: 0, c: 0, r: 0, b: 0, busy: false, bad: true });
    assert.deepEqual(t, ['sortbox_gone']);
});

test('the stale key is the room she closed it in, not the one she stands in at expiry', () => {
    const { g, st } = joiner(false);
    g.global.mt_sortbox_wait.loc = 4; // CURRENT_LOCATION_ID is 3 in this test
    st.now = 3000; g.mt_sortbox_tick();
    assert.deepEqual({ ...g.global.mt_sortbox_stale }, { '4.:12:9': true });
});

test('stale and the link is back, no copy on its way: one request; none while it is pending', () => {
    const { g, st } = joiner(false);
    st.now = 3000; g.mt_sortbox_tick(); // stale now
    assert.equal(st.asked, 0);
    st.partner = true; g.mt_sortbox_tick();
    assert.equal(st.asked, 1);
    assert.equal(g.global.mp_resync_wait, 1200);
    st.pending = true; g.mt_sortbox_tick();
    assert.equal(st.asked, 1);
});
