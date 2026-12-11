// Offline test of the hearts per player in mod/gml/MpProgress.gml (5.5.8): which facts stay per player, the one-time
// start value of the joiner (migration) and that villager hearts are no longer sent to a partner that keeps her own.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpProgress.gml');
const FNS = ['mp_hearts_own', 'mp_scene_is_heart', 'mp_prog_heart_fact', 'mp_progress_is_personal_fact', 'mp_prog_snap_hearts', 'mp_prog_npc_poll'];

function setup(partner) {
    const global = { mp_partner: partner, mp_hearts_migrate: false };
    const applied = [];
    const sent = [];
    const npcs = [{ heart_points: 10 }, { heart_points: 20 }];
    const state = { npcs: {}, nphp: {} };
    const stubs = {
        global,
        string_ends_with: (s, e) => s.endsWith(e),
        string_copy: (s, i, n) => s.substr(i - 1, n),
        string_delete: (s, i, n) => s.slice(0, i - 1) + s.slice(i - 1 + n),
        matches: (v, ...xs) => xs.includes(v),
        is_array: Array.isArray,
        show_debug_message: () => {},
        json_stringify: JSON.stringify,
        mp_prog_personal_rule: (n) => n === 'gold',
        mp_prog_npc_apply: (d, exact) => { applied.push([d.n, exact]); },
        mp_scene_holding: () => false,
        mp_progress_state: () => state,
        mp_prog_npc_data: (i) => ({ n: i, hp: npcs[i].heart_points }),
        mp_emit_event: (e) => { sent.push(e); },
        NpcId: { LEN: 2 },
        CALENDAR: { time: 5 },
    };
    const g = load(FILE, stubs, FNS);
    return { g, global, applied, sent, npcs };
}

test('hearts are per player with a 5.5.8 partner or none, shared with an older partner', () => {
    assert.equal(setup(undefined).g.mp_hearts_own(), true);
    assert.equal(setup({ hpp: true }).g.mp_hearts_own(), true);
    assert.equal(setup({ mver: '5.5.7' }).g.mp_hearts_own(), false);
});

test('heart scenes are the <npc>_<n>_hearts ones only', () => {
    const { g } = setup(undefined);
    assert.equal(g.mp_scene_is_heart('valen_two_hearts'), true);
    assert.equal(g.mp_scene_is_heart('adeline_ten_hearts'), true);
    assert.equal(g.mp_scene_is_heart('wedding'), false);
    assert.equal(g.mp_scene_is_heart('a_heartfelt_apology'), false);
    assert.equal(g.mp_scene_is_heart(undefined), false);
});

test('heart facts stay per player in own mode and are shared again with an older partner', () => {
    const own = setup({ hpp: true });
    for (const f of ['juniper_heart_level', 'juniper_day_start_heart_level', 'most_liked_npc', 'most_liked_dateable',
        'most_special_human', 'cutscene_seen_juniper_two_hearts']) {
        assert.equal(own.g.mp_progress_is_personal_fact(f), true, f);
    }
    // romance status and story scenes stay shared world facts
    assert.equal(own.g.mp_progress_is_personal_fact('juniper_status'), false);
    assert.equal(own.g.mp_progress_is_personal_fact('cutscene_seen_repair_haydens_barn_pt_1'), false);
    assert.equal(own.g.mp_progress_is_personal_fact('gold'), true);
    // the cache must not freeze the mode: the same name is shared once an older partner shows up
    own.global.mp_partner = { mver: '5.5.7' };
    assert.equal(own.g.mp_progress_is_personal_fact('juniper_heart_level'), false);
    assert.equal(own.g.mp_progress_is_personal_fact('gold'), true);
});

test('a link drop keeps the last verdict, so an older partner does not flip to own and back', () => {
    const { g, global } = setup({ mver: '5.5.7' });
    assert.equal(g.mp_hearts_own(), false);
    global.mp_partner = undefined;
    assert.equal(g.mp_hearts_own(), false);
    global.mp_partner = { hpp: true };
    assert.equal(g.mp_hearts_own(), true);
});

test('a joiner who still waits for her migration takes the shared hearts once, then keeps her own', () => {
    const { g, global, applied } = setup({ hpp: true });
    global.mp_hearts_migrate = true;
    const snap = [{ n: 0, hp: 50 }, { n: 1, hp: 60 }];
    g.mp_prog_snap_hearts(snap);
    assert.deepEqual(applied, [[0, false], [1, false]]); // the larger value wins
    assert.equal(global.mp_hearts_migrate, false);
    g.mp_prog_snap_hearts(snap); // the next join: the host's hearts are his, hers stay
    assert.equal(applied.length, 2);
});

test('with an older host the snapshot hearts apply as before and the migration still waits', () => {
    const { g, global, applied } = setup({ mver: '5.5.7' });
    global.mp_hearts_migrate = true;
    g.mp_prog_snap_hearts([{ n: 0, hp: 50 }]);
    assert.deepEqual(applied, [[0, true]]);
    assert.equal(global.mp_hearts_migrate, true);
});

test('a snapshot without villagers (broken or foreign) changes nothing', () => {
    const { g, global, applied } = setup({ hpp: true });
    global.mp_hearts_migrate = true;
    g.mp_prog_snap_hearts(undefined);
    assert.equal(applied.length, 0);
    assert.equal(global.mp_hearts_migrate, true);
});

test('a gift in own mode sends no villager hearts, with an older partner it does', () => {
    const own = setup({ hpp: true });
    own.g.mp_prog_npc_poll();
    own.npcs[0].heart_points = 30;
    own.g.mp_prog_npc_poll();
    assert.equal(own.sent.length, 0);

    const old = setup({ mver: '5.5.7' });
    old.g.mp_prog_npc_poll();
    old.npcs[0].heart_points = 30;
    old.g.mp_prog_npc_poll();
    assert.equal(old.sent.length, 1);
    assert.equal(old.sent[0].k, 'p_np');
    assert.equal(old.sent[0].hp, 30);
});
