// Offline test: the sort chest never moves stacks the host cannot send (5.5.14, plans/sort-chest-5.5.md).
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load } = require('./gml');

const sent = [];
let ran = 0;
let localOnly = true;
const chest = { object_id: 7, inventory: {}, prototype: {} };
const g = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
    mp_is_host: () => true, is_real: (x) => typeof x === 'number', is_nullish: (x) => x == null,
    mp_chests_is_chest: () => true, mt_sorter_key: (l, d, x, y) => `${l}.:${x}:${y}`,
    mp_local_only: () => localOnly, mp_emit_event: (e) => sent.push(e),
    mt_sortbox_run: () => { ran++; return { n: 1, c: 1, r: 0, b: 0, busy: false }; },
    show_debug_message: () => {},
    global: { mt_sortbox: { '3.:5:6': '1' } },
}, ['mt_sortbox_on_request']);
const grid = { try_node_index_for_cell: () => 0, node_parent: [chest] };
const ev = { k: 'csort', tx: 5, ty: 6, oid: 7, loc: 3 };

test('host asleep (no scans run): nothing moves, she is told busy', () => {
    g.mt_sortbox_on_request(grid, ev);
    assert.equal(ran, 0);
    assert.deepEqual(sent.map((e) => [e.k, e.n, e.busy]), [['csortr', 0, true]]);
});

test('host scanning: the sort runs', () => {
    sent.length = 0; localOnly = false;
    g.mt_sortbox_on_request(grid, ev);
    assert.equal(ran, 1);
    assert.equal(sent[0].busy, false);
});

test('the chest scan runs in the mine too (the host sorts there for her)', () => {
    const src = fs.readFileSync(path.join(__dirname, '../../mod/gml/MpManager.gml'), 'utf8');
    const tick = src.match(/^function mp_tick\(\) \{[\s\S]*?^}/m)[0];
    const mine = tick.match(/if CURRENT_LOCATION_ID != LocationId\.Dungeon \{[\s\S]*?\n        \}/)[0];
    assert.ok(!mine.includes('mp_scan_storage'));
    assert.ok(tick.includes('mp_scan_storage'));
});

test("the host's answer does not lift her reopen lock (the moved slots come after it)", () => {
    const h = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
        mp_is_host: () => false, is_real: (x) => typeof x === 'number', mt_sortbox_toast: () => {},
        min: Math.min, current_time: () => 5, MT_SORTBOX_GRACE_MS: 1000,
        global: { mt_sortbox_wait: { n: 1, until: 9000, ans: false } },
    }, ['mt_sortbox_on_result']);
    h.mt_sortbox_on_result({ k: 'csortr', n: 1, c: 1, r: 0, b: 0, busy: false });
    assert.notEqual(h.global.mt_sortbox_wait, undefined);
});

// ---- a late "csort" (link drop, lag): her lock holds until the host answers, loss or 15 s; nothing queued survives it
function joiner(over = {}) {
    const st = { toasts: [], sent: [], now: 1000, partner: true, role: 'join', menu: undefined };
    const g2 = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
        mt_role: () => st.role, mp_joiner_active: () => st.role === 'join', mp_world_apply_pending: () => false,
        mp_request_world_resync: () => {}, MP_RESYNC_RETRY_TICKS: 1200, struct_names_count: (o) => Object.keys(o).length, mp_partner_connected: () => st.partner, current_time: () => st.now,
        mp_grid_flush: () => {}, mp_emit_event: (e) => { st.sent.push(e); global2.mp_ev_queue.push(e); },
        mt_sorter_toast: (t) => st.toasts.push(t), mt_str: (k) => k, mt_tr: (k) => k,
        mt_sortbox_menu_node: () => st.menu, mt_sorter_key: () => 'k', mp_is_host: () => false,
        is_real: (x) => typeof x === 'number', mt_sortbox_toast: (e) => st.toasts.push(e.slp ? 'asleep' : 'result'),
        MT_SORTBOX_WAIT_MS: 15000, MT_SORTBOX_GRACE_MS: 1000, min: Math.min,
        Menu: { Storage: 1 }, ANCHOR: { get_menu: () => ({ close: () => st.toasts.push('closed') }) },
        global: { mt_sortbox_wait: undefined, mt_sortbox_open: undefined, mt_sortbox: {}, mt_sortbox_stale: {}, mp_ev_queue: [], ...over },
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined,
    }, ['mt_sortbox_tick', 'mt_sortbox_closed', 'mt_sortbox_on_result', 'mt_sortbox_drop_queued']);
    const global2 = g2.global;
    return { g2, st, global2 };
}
const node = { top_left_x: 1, top_left_y: 2, object_id: 7 };
const opened = { n: node, loc: 3, di: undefined };

test('no partner connected: no csort is sent, she is told', () => {
    const { g2, st, global2 } = joiner();
    st.partner = false;
    g2.mt_sortbox_closed(opened);
    assert.equal(st.sent.length, 0);
    assert.equal(global2.mt_sortbox_wait, undefined);
    assert.deepEqual(st.toasts, ['sortbox_late']);
});

test('partner lost while waiting: lock ends, the queued csort is dropped, she is told', () => {
    const { g2, st, global2 } = joiner();
    g2.mt_sortbox_closed(opened);
    assert.equal(global2.mt_sortbox_wait.until, 16000);
    st.partner = false;
    g2.mt_sortbox_tick();
    assert.equal(global2.mt_sortbox_wait, undefined);
    assert.equal(global2.mp_ev_queue.filter((e) => e.k === 'csort').length, 0);
    assert.deepEqual(st.toasts, ['sortbox_late']);
});

test('no answer within 15 s: lock ends, csort dropped, she is told; lock holds before that', () => {
    const { g2, st, global2 } = joiner();
    g2.mt_sortbox_closed(opened);
    st.now = 12000; g2.mt_sortbox_tick();
    assert.notEqual(global2.mt_sortbox_wait, undefined);
    st.now = 16000; g2.mt_sortbox_tick();
    assert.equal(global2.mt_sortbox_wait, undefined);
    assert.equal(global2.mp_ev_queue.length, 0);
    assert.deepEqual(st.toasts, ['sortbox_late']);
});

test('the answer shortens the lock to a short grace, which ends without a hint', () => {
    const { g2, st, global2 } = joiner();
    g2.mt_sortbox_closed(opened);
    st.now = 2000;
    g2.mt_sortbox_on_result({ n: 1, c: 1, r: 0, b: 0, busy: false });
    assert.equal(global2.mt_sortbox_wait.until, 3000);
    st.toasts.length = 0; st.now = 3500; g2.mt_sortbox_tick();
    assert.equal(global2.mt_sortbox_wait, undefined);
    assert.deepEqual(st.toasts, []);
});

test('asleep host: its own hint key, not the chest-open one', () => {
    const t = [];
    const h = load(path.join(__dirname, '../../mod/gml/MpSorter.gml'), {
        mt_sorter_toast: (x) => t.push(x), mt_tr: (k) => k, mt_str: (k) => k, mt_partner_name: () => 'Ari',
        mt_sorter_chest_toast_busy: () => t.push('chest_busy'),
    }, ['mt_sortbox_toast']);
    h.mt_sortbox_toast({ n: 0, c: 0, r: 0, b: 0, busy: true, slp: true });
    assert.deepEqual(t, ['sortbox_asleep']);
});

test('while she waits, no chest opens (a second sort chest cannot overwrite the lock)', () => {
    const { g2, st, global2 } = joiner();
    g2.mt_sortbox_closed(opened);
    st.menu = { top_left_x: 9, top_left_y: 9, object_id: 7 };
    st.toasts.length = 0;
    g2.mt_sortbox_tick();
    assert.deepEqual(st.toasts, ['closed', 'sortbox_wait']);
    assert.notEqual(global2.mt_sortbox_wait, undefined);
});
