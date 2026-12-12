// Offline tests for the joiner's villagers (MpNpc.gml): the playback clock and the schedule taken over while a villager is followed.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpNpc.gml');
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

test('playback clock moves evenly when the frames come unevenly (33 ms, 3 ms, ...)', () => {
    const npc = load(FILE, { clamp, lerp: (a, b, t) => a + (b - a) * t, abs: Math.abs, MP_NPC_PLAYBACK_MS: 160, MP_NPC_PLAY_SNAP_MS: 120, MP_NPC_PLAY_PULL_MS: 2, MP_NPC_PLAY_EASE: 0.1, MP_NPC_PLAY_FRAME_MS: 16.7 }, ['mp_npc_play_tick']);
    const st = { play: undefined, pnow: undefined, pdt: undefined, poffset: 1000 };
    let now = 10000;
    const steps = [];
    for (let k = 0; k < 600; k++) {
        now += (k % 2) ? 3 : 33; // lab 10, 12.12.2026: the step clock of a 60 fps game
        const before = st.play;
        npc.mp_npc_play_tick(st, now);
        if (k > 0) { steps.push(st.play - before); } // from the second frame on: no slow start (review)
    }
    assert.ok(Math.min(...steps) > 12, `no frame stands still: ${Math.min(...steps)}`);
    assert.ok(Math.max(...steps) < 24, `no frame jumps double: ${Math.max(...steps)}`);
    assert.ok(Math.abs(st.play - (now - 1000 - 160)) < 40, 'stays with the wall clock');
});

test('playback clock never runs back and catches up a long stop at once', () => {
    const npc = load(FILE, { clamp, lerp: (a, b, t) => a + (b - a) * t, abs: Math.abs, MP_NPC_PLAYBACK_MS: 160, MP_NPC_PLAY_SNAP_MS: 120, MP_NPC_PLAY_PULL_MS: 2, MP_NPC_PLAY_EASE: 0.1, MP_NPC_PLAY_FRAME_MS: 16.7 }, ['mp_npc_play_tick']);
    const st = { play: undefined, pnow: undefined, pdt: undefined, poffset: 0 };
    npc.mp_npc_play_tick(st, 1000);
    assert.equal(st.play, 840);
    npc.mp_npc_play_tick(st, 3000); // a hitch of two seconds
    assert.equal(st.play, 2840);
    st.poffset = 500; // the host's clock seen later: target goes back
    const p = st.play;
    npc.mp_npc_play_tick(st, 3017);
    assert.ok(st.play >= p);
});

// A followed villager in her room (RAUM): the host's schedule is taken over as state only, whether its villager stands or walks.
function placeWorld() {
    const calls = { reload: [], drop: 0, place: 0 };
    const stubs = {
        MP_NPC_HALT: 4, MP_NPC_SPIEL: 5, MP_NPC_RAUM: 3, MP_NPC_RAUS: 1, MP_NPC_REIN: 2, MP_NPC_WEG: 0, MP_NPC_WAIT_FRAMES: 150,
        CURRENT_LOCATION_ID: 84, CLOCK: { time: 54600 },
        T2R: { schedule_reload: (...a) => { calls.reload.push(a); return {}; }, schedule_name: () => 'summer_monday' },
        mp_npc_held: () => false, mp_npc_drop: () => { calls.drop++; }, mp_npc_forget: () => {}, mp_npc_place: () => { calls.place++; },
        npc_id_to_gm_obj_id: (i) => i,
    };
    return { npc: load(FILE, stubs, ['mp_npc_do_place']), calls };
}

test('a followed villager takes over the host schedule of a walking host villager without being placed', () => {
    const { npc, calls } = placeWorld();
    const st = { fol: [] }; st.fol[13] = {};
    const ok = npc.mp_npc_do_place(st, { wait: [], fr: 0 }, 13, 3, { ar: 0, loc: 84, nm: 'rain_monday' });
    assert.equal(ok, true);
    assert.deepEqual(calls.reload, [[13, 'rain_monday', 54600, false]]);
    assert.equal(calls.drop + calls.place, 0);
});

test('a followed villager takes over an arrived host villager as before', () => {
    const { npc, calls } = placeWorld();
    const st = { fol: [] }; st.fol[13] = {};
    assert.equal(npc.mp_npc_do_place(st, { wait: [], fr: 0 }, 13, 3, { ar: 1, loc: 84, nm: 0 }), true);
    assert.deepEqual(calls.reload, [[13, 'summer_monday', 54600, true]]);
});

// Host: a villager it sent before and cannot send any more (into a door's walk, out of the room) makes the next probe a full one, so the
// joiner lets hers go at once instead of leaving it on the last spot before the door until the next full probe (up to 4 s, lab 10).
test('a villager no longer in the probe set makes the probe full', () => {
    const npc = load(FILE, { array_create: (n, v) => Array(n).fill(v), NpcId: { LEN: 4 } }, ['mp_npc_probe_gone']);
    const plast = [undefined, { x: 1 }, { x: 2 }, undefined];
    assert.equal(npc.mp_npc_probe_gone(plast, [1, 2]), false);
    assert.equal(npc.mp_npc_probe_gone(plast, [1, 2, 3]), false);
    assert.equal(npc.mp_npc_probe_gone(plast, [1]), true);
});
