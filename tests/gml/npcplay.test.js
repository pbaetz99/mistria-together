// Offline tests for the joiner's villagers (MpNpc.gml): the playback clock and the schedule taken over while a villager is followed.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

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

// 5.5.13: the end of following must not carry the distance our own walk had covered (lab 10, 12.12.2026: 189 and 482 px jumps 40 ms later).
test('end of following starts the brain\'s walk from the data spot: walked distance is zero', () => {
    const inst = { x: 0, y: 0, position: { x: 0, y: 0 }, pathfinding_agent: { clear_all_reservations: () => {} } };
    const npc = { simulated_distance_traveled: 189, location_position: { pos: { x: 0, y: 0 } }, brain: { ticks_until_run: 9 } };
    const w = load(FILE, { NPCS: [npc], instance_find: () => inst, npc_id_to_gm_obj_id: (i) => i }, ['mp_npc_setpos']);
    w.mp_npc_setpos(0, { bx: 1080, by: 1623 });
    assert.equal(npc.simulated_distance_traveled, 0);
    assert.deepEqual([inst.x, inst.y, npc.location_position.pos.x], [1080, 1623, 1080]);
});

// A villager of hers that stands elsewhere than the host's when following starts glides there instead of jumping.
const GLIDE = { MP_NPC_GLIDE_PX: 4, MP_NPC_GLIDE_MAX_PX: 240, point_distance: (a, b, c, d) => Math.hypot(c - a, d - b), ceil: Math.ceil, lerp: (a, b, t) => a + (b - a) * t,
    GRID: { try_node_index_for_room_position: () => 0, node_collideable: [] } };

test('glide: a gap of one frame\'s walk is exact, a larger one is crossed in steps', () => {
    const w = load(FILE, GLIDE, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(10, 10, 10.5, 10.5)), [10.5, 10.5]);
    let p = [0, 0], n = 0;
    while (p[0] !== 100 && n < 100) { p = plain(w.mp_npc_glide(p[0], p[1], 100, 0)); n++; }
    assert.equal(n, 25);
    assert.deepEqual(p, [100, 0]);
});

test('glide: a gap over the limit is a relocation and is taken at once', () => {
    const w = load(FILE, GLIDE, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 500, 0)), [500, 0]);
});

// R3 (5.5.13): a villager of hers that is still walking to the host's goal gets time to arrive instead of being dropped and placed in her view.
const GRACE = { MP_NPC_GRACE_SHARED_MS: 300, MP_NPC_GRACE_SEEN_MS: 3000, MP_NPC_GRACE_HIDDEN_MS: 6000, MP_NPC_GRACE_WALK_MS: 45000 };

test('walks: only an unfollowed, not arrived villager with its instance and the host\'s schedule', () => {
    const w = load(FILE, {}, ['mp_npc_walks']);
    assert.equal(w.mp_npc_walks(false, 0, false, true), true);
    assert.equal(w.mp_npc_walks(true, 0, false, true), false);
    assert.equal(w.mp_npc_walks(false, 1, false, true), false);
    assert.equal(w.mp_npc_walks(false, 0, true, true), false);
    assert.equal(w.mp_npc_walks(false, 0, false, false), false);
});

test('grace: a walking villager keeps its own way longest, otherwise the host in the room sets at once', () => {
    const w = load(FILE, GRACE, ['mp_npc_grace']);
    assert.equal(w.mp_npc_grace(false, true, true), 45000);
    assert.equal(w.mp_npc_grace(true, true, true), 45000);
    assert.equal(w.mp_npc_grace(false, true, false), 3000);
    assert.equal(w.mp_npc_grace(false, false, false), 6000);
    assert.equal(w.mp_npc_grace(true, true, false), 300);
});

// 5.5.13: the way to the host's spot must be free; a wall (or any spot off the grid) on it means no sliding through, the villager is set at once as before.
test('glide: a blocked way is not slid along, the villager is set at once', () => {
    const wall = (x) => (x >= 48 && x <= 56) ? undefined : 0;
    const w = load(FILE, { ...GLIDE, GRID: { try_node_index_for_room_position: wall, node_collideable: [] } }, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 100, 0)), [100, 0]);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 40, 0)), [4, 0]); // the same room side: still glides
});

// 5.5.15 (lab 10, 12.12.2026: Hemlock slid 230 px through 15 solid samples of the inn): the way must be free of collideable cells too,
// as the game's own check_collision sees it (Collision.gml:12-16). The cells of its own spot and of the host's spot (a chair, a counter) are no wall.
const CELLS = { try_node_index_for_room_position: (x) => Math.floor(x / 8) };
const solidAt = (...cells) => { const c = []; for (const i of cells) { c[i] = true; } return c; };

test('glide: a collideable cell on the way (a wall, furniture) is no way to slide along, the villager is set at once', () => {
    const w = load(FILE, { ...GLIDE, GRID: { ...CELLS, node_collideable: solidAt(6) } }, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 100, 0)), [100, 0]);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 40, 0)), [4, 0]); // the wall is not on this way: still glides
});

test('glide: the cell it stands in and the cell of the host\'s spot do not block (a villager that sits on a chair)', () => {
    const w = load(FILE, { ...GLIDE, GRID: { ...CELLS, node_collideable: solidAt(0, 12) } }, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(2, 0, 98, 0)), [6, 0]);
});

test('glide: a way that was free at the start is not asked again while the host\'s spot moves on', () => {
    const w = load(FILE, { ...GLIDE, GRID: { ...CELLS, node_collideable: solidAt(6) } }, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 100, 0, true)), [4, 0]);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 100, 0, false)), [100, 0]);
});

test('glide step: the way is asked at the first frame only, a corner turned later does not end the glide in a jump', () => {
    const w = load(FILE, { ...GLIDE, GRID: { ...CELLS, node_collideable: solidAt() } }, ['mp_npc_glide_step', 'mp_npc_glide', 'mp_npc_glide_free']);
    const f = { gl: true, glf: false, ax: 0, ay: 0 };
    assert.deepEqual(plain(w.mp_npc_glide_step(f, { x: 100, y: 0 })), [4, 0]);
    assert.equal(f.glf, true);
    w.GRID.node_collideable[6] = true; // the host's villager went round a corner: the straight way is blocked now
    f.ax = 4;
    assert.deepEqual(plain(w.mp_npc_glide_step(f, { x: 100, y: 0 })), [8, 0]);
    assert.equal(f.gl, true);
});

test('glide step: a blocked way at the first frame arrives at once and ends the glide; arriving ends it too', () => {
    const w = load(FILE, { ...GLIDE, GRID: { ...CELLS, node_collideable: solidAt(6) } }, ['mp_npc_glide_step', 'mp_npc_glide', 'mp_npc_glide_free']);
    const f = { gl: true, glf: false, ax: 0, ay: 0 };
    assert.deepEqual(plain(w.mp_npc_glide_step(f, { x: 100, y: 0 })), [100, 0]);
    assert.equal(f.gl, false);
    const g = { gl: true, glf: true, ax: 98, ay: 0 };
    assert.deepEqual(plain(w.mp_npc_glide_step(g, { x: 100, y: 0 })), [100, 0]);
    assert.equal(g.gl, false);
});

test('glide: edge cases, exactly one step and exactly the limit', () => {
    const w = load(FILE, GLIDE, ['mp_npc_glide', 'mp_npc_glide_free']);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 4, 0)), [4, 0]);
    assert.deepEqual(plain(w.mp_npc_glide(0, 0, 240, 0))[0], 4);
    const d = plain(w.mp_npc_glide(0, 0, 30, 40)); // diagonal, gap 50
    assert.ok(Math.abs(Math.hypot(d[0], d[1]) - 4) < 1e-9);
});

// 5.5.13: a place that came out as it was before is not repeated for the same host row (lab 10: 17 sets a second for villagers the game
// does not leave where the host's data has them, e.g. arrived at a point whose room is not the one the host's villager stands in).
test('placed: the same row is set once while her villager stays as the last set left it', () => {
    const npc = { location_position: { location_id: 37, dyn_index: undefined }, arrived: true, name: 'summer_monday' };
    const w = load(FILE, { NPCS: [npc], T2R: { schedule_current_action_has_arrived: () => npc.arrived, schedule_name: () => npc.name } },
        ['mp_npc_state_sig', 'mp_npc_placed_same']);
    const row = {};
    assert.equal(w.mp_npc_placed_same(row, w.mp_npc_state_sig(0)), false); // never set for this row
    row.sig = w.mp_npc_state_sig(0); // set: the game left her villager here
    assert.equal(w.mp_npc_placed_same(row, w.mp_npc_state_sig(0)), true); // same state again: do not set again
    npc.location_position = { location_id: 38, dyn_index: undefined }; // her villager moved on by itself
    assert.equal(w.mp_npc_placed_same(row, w.mp_npc_state_sig(0)), false);
    npc.location_position = { location_id: 37, dyn_index: undefined }; npc.arrived = false; // or has not arrived any more
    assert.equal(w.mp_npc_placed_same(row, w.mp_npc_state_sig(0)), false);
});
