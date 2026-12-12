// Offline tests for the host's livestock positions (MpMutations.gml): what the host sends, and how the joiner plays it back.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const npc = load(path.join(__dirname, '../../mod/gml/MpNpc.gml'), {
    MP_NPC_PROBE_MS: 100, MP_NPC_PLAYBACK_ROWS: 8, MP_NPC_SNAP_PX: 40,
    array_delete: (a, i, n) => { a.splice(i, n); },
    point_distance: (x1, y1, x2, y2) => Math.hypot(x2 - x1, y2 - y1),
    lerp: (a, b, t) => a + (b - a) * t,
}, ['mp_npc_sample_add', 'mp_npc_sample_play']);

const list = (items) => ({ count: () => items.length, get: (i) => items[i] });
const State = { Idle: 0, Wander: 1, Pathfinding: 2, Animate: 3, Eat: 4, Held: 5, UsingToy: 6, MoveDirected: 7 };

// One stable at (8, 12) with one cow outside, the same objects on both screens (only one game in this test).
function world() {
    // step is a static of the game's StateMachine: on the prototype, not the machine itself.
    const fsm = Object.assign(Object.create({ step() { this.ran++; }, current_state_id() { return this.state; }, change_state(st) { this.state = st; } }), { state: State.Wander, ran: 0 });
    const inst = { x: 100, y: 50, move: { x: 0, y: 0 }, fsm, freed: 0, pathfinding_agent: { clear_all_reservations() { inst.freed++; } }, set_sprites(a) { cow.animation = a; }, update_bark_offset() {} };
    const cow = {
        idx: 7, animation: 'walk', cardinality: 2, instance: inst, is_home: () => false,
        set_cardinality(c) { this.cardinality = c; }, prototype: { animations: { contains_key: (a) => ['walk', 'idle', 'eat'].includes(a) } },
    };
    const toy = { animal_count: 0, cardinal_index: 0, top_left_x: 10, top_left_y: 20, prototype: { animal_toy: { active_animation: 'swing' }, cardinal_data: [{ sprite: 'rest' }] },
        renderer: { image_index: 0, image_speed: 1, sprite: 'rest', get sprite_index() { return this.sprite; }, set_sprite(s) { this.sprite = s; } } };
    return { toy, fsm, inst, cow, buildings: list([{ top_left_x: 8, top_left_y: 12, stable: { stalls: list([cow]) } }]) };
}

function game(w, role, playback = 240) {
    const g = load(path.join(__dirname, '../../mod/gml/MpMutations.gml'), {
        mp_npc_sample_add: npc.mp_npc_sample_add, mp_npc_sample_play: npc.mp_npc_sample_play,
        MP_NPC_PROBE_MS: 100, MP_ANIMAL_PLAYBACK_MS: playback, MP_ANIMAL_DROP_MS: 3000, MP_ANIMAL_CLAIM_GRACE_MS: 3000, MP_ANIMAL_DROP_PX: 12,
        point_distance: (x1, y1, x2, y2) => Math.hypot(x2 - x1, y2 - y1), clamp: (v, lo, hi) => Math.min(hi, Math.max(lo, v)),
        obj_ari: { par: {} }, PET_ID: 'pet', room_width: () => 2000, room_height: () => 1000, mp_emit_event: (e) => { g.events.push({ ...e, loc: 3 }); }, mp_npc_spot_ok: (x, y) => x < 5000,
        Cardinal: { North: 0, South: 1, East: 2, West: 3 }, AnimalState: State, LocationId: { Farm: 3 },
        CURRENT_LOCATION_ID: 3, CURRENT_DYN_INDEX: undefined, GRIDS: { 3: {} }, ARI: { held_animal_id: undefined },
        abs: Math.abs, round: Math.round, json_stringify: JSON.stringify, is_array: Array.isArray,
        instance_exists: (i) => i !== undefined, method: (s, f) => () => { const prev = g.self; g.self = s; try { return f.call(s); } finally { g.self = prev; } }, struct_remove: (v, k) => { delete v[k]; },
        get_buildings: () => w.buildings, mp_local_only: () => false,
        mp_is_host: () => role === 'host', mt_role: () => role,
        __mt_runtime: () => g.rt, current_time: () => g.now,
        global: { mp_animal_claim: {}, mp_animal_pose_recv: {}, mp_animal_pose_t: undefined, mp_animal_pose_off: undefined, mp_animal_pose_lt: undefined, mp_animal_pose_st: undefined, mp_animal_held: {}, mp_animal_dropped: {}, mp_animal_toys: {}, mp_world_adopted: true,
            mp_partner: { location_id: 3, di: -1, whost: role === 'join' } },
    }, ['mp_animal_pose_valid', 'mp_animal_pose_out', 'mp_animal_pose_local_ai', 'mp_animal_pose_local_action',
        'mp_animal_pose_remote_step', 'mp_animal_pose_lock', 'mp_animal_pose_unlock', 'mp_animal_pose_drop', 'mp_animal_pose_release',
        'mp_animal_pose_read', 'mp_animal_pose_frame', 'mp_animal_find', 'mp_animal_note_held', 'mp_animal_drop_frame', 'mp_apply_animal_drop', 'mp_animal_toys_show',
        'mp_animal_ev_ok', 'mp_animal_hold_clear', 'mp_animal_claim_frame', 'mp_animal_claim_drop', 'mp_animal_claim_release', 'mp_apply_animal_hold', 'mp_apply_animal_hold_answer']);
    g.rt = {};
    g.events = [];
    g.GRID = { try_node_index_for_cell: (x, y) => (x === 10 && y === 20) ? 0 : undefined, node_parent: [w.toy] };
    g.now = 1000;
    return g;
}

test('a livestock pose needs bounded whole-number keys, coordinates and a known direction', () => {
    const g = game(world(), 'join');
    const pose = { idx: 123, bx: 8, by: 12, x: 345.25, y: 170, a: 'walk', c: 2 };
    assert.equal(g.mp_animal_pose_valid(pose), true);
    assert.equal(g.mp_animal_pose_valid({ ...pose, idx: -1 }), false);
    assert.equal(g.mp_animal_pose_valid({ ...pose, x: 1000000 }), false);
    assert.equal(g.mp_animal_pose_valid({ ...pose, c: 9 }), false);
    assert.equal(g.mp_animal_pose_valid({ ...pose, a: 'x'.repeat(33) }), false);
    assert.equal(g.mp_animal_pose_valid(undefined), false);
});

test('the host sends a new list only when an animal moved, at most every probe interval', () => {
    const w = world();
    const host = game(w, 'host');
    const first = host.mp_animal_pose_out();
    assert.deepEqual(plain(first), { t: 1000, p: [{ idx: 7, bx: 8, by: 12, x: 100, y: 50, a: 'walk', c: 2 }] });
    w.inst.x = 101;
    host.now = 1050;
    assert.strictEqual(host.mp_animal_pose_out(), first, 'within the interval: the same list');
    w.inst.x = 100;
    host.now = 1200;
    assert.strictEqual(host.mp_animal_pose_out(), first, 'nothing changed: the same list, so out.json does not change');
    w.inst.x = 104;
    host.now = 1300;
    assert.deepEqual(plain(host.mp_animal_pose_out()), { t: 1300, p: [{ idx: 7, bx: 8, by: 12, x: 104, y: 50, a: 'walk', c: 2 }] });
    host.global.mp_partner.location_id = 5; // she went into town
    assert.equal(host.mp_animal_pose_out(), undefined);
});

test('the joiner plays the host walk back smoothly and pauses her own walking meanwhile', () => {
    const w = world();
    const join = game(w, 'join');
    const peer = join.global.mp_partner;
    const send = (t, x, a = 'walk') => { peer.anp = { t, p: [{ idx: 7, bx: 8, by: 12, x, y: 50, a, c: 3 }] }; join.mp_animal_pose_read(peer); };

    send(5000, 200);
    join.now += 100; send(5100, 210);
    join.now += 100; send(5200, 220, 'idle');
    assert.equal(w.inst.freed, 1, 'her reserved squares are freed once, when the host takes the animal');

    const xs = [];
    for (let t = 1240; t <= 1440; t += 20) { join.now = t; join.mp_animal_pose_frame(); xs.push(w.inst.x); }
    assert.deepEqual(xs, [200, 202, 204, 206, 208, 210, 212, 214, 216, 218, 220], 'one sample interval of host walk per 100 ms, no jump');
    assert.equal(w.cow.animation, 'idle');
    assert.equal(w.cow.cardinality, 3);
    w.fsm.step();
    assert.equal(w.fsm.ran, 0, 'Wander is the host\'s now');
    w.fsm.state = State.Animate;
    w.fsm.step();
    assert.equal(w.fsm.ran, 1, 'her petting reaction still runs');

    join.mp_animal_pose_read(peer); // the same list again: no new sample
    assert.equal(join.global.mp_animal_pose_recv['8:12:7'].samples.length, 1);
});

test('the joiner hands an animal back to its own AI when she holds it, or the host lists it no more', () => {
    const w = world();
    const join = game(w, 'join');
    const own = w.fsm.step;
    const peer = join.global.mp_partner;
    peer.anp = { t: 1, p: [{ idx: 7, bx: 8, by: 12, x: 200, y: 50, a: 'walk', c: 2 }] };
    join.mp_animal_pose_read(peer);
    join.mp_animal_pose_frame();
    assert.notStrictEqual(w.fsm.step, own);

    join.ARI.held_animal_id = 7;
    join.mp_animal_pose_frame();
    assert.strictEqual(w.fsm.step, own);
    assert.equal(Object.hasOwn(w.fsm, 'step'), false, 'the static step again, no copy left on the machine');
    assert.deepEqual(Object.keys(join.global.mp_animal_pose_recv), []);

    join.ARI.held_animal_id = undefined; // put down: the host's unchanged list takes it again
    join.mp_animal_pose_read(peer);
    join.mp_animal_pose_frame();
    assert.notStrictEqual(w.fsm.step, own);
    peer.anp = { t: 3, p: [] }; // the cow went home on the host
    join.mp_animal_pose_read(peer);
    assert.strictEqual(w.fsm.step, own);

    peer.anp = { t: 4, p: [{ idx: 7, bx: 8, by: 12, x: 200, y: 50, a: 'walk', c: 2 }] };
    join.mp_animal_pose_read(peer);
    join.mp_animal_pose_frame();
    join.mp_animal_pose_read(undefined); // partner gone
    assert.strictEqual(w.fsm.step, own);
    assert.equal(join.global.mp_animal_pose_t, undefined);
});

test('late and bunched arrivals do not make the animal stop: lists sit on the host clock, not on their arrival', () => {
    const w = world();
    const join = game(w, 'join');
    const peer = join.global.mp_partner;
    const send = (t, x) => { peer.anp = { t, p: [{ idx: 7, bx: 8, by: 12, x, y: 50, a: 'walk', c: 2 }] }; join.mp_animal_pose_read(peer); };
    const at = (now) => { join.now = now; join.mp_animal_pose_frame(); return w.inst.x; };
    // host lists at 5000, 5100, 5200 (10 px each); the one for 5100 comes 130 ms late, straight before the next one.
    join.now = 1000; send(5000, 200);
    join.now = 1100; at(1100);
    assert.equal(at(1240), 200, 'play time 1000: the first list');
    join.now = 1330; send(5100, 210);              // 130 ms late; play time is already 1090
    assert.ok(at(1330) > 200 && at(1330) < 210, 'it picks up where the host was, no stand-still gap beyond the buffer');
    join.now = 1335; send(5200, 220);
    assert.ok(Math.abs(at(1340) - 210) < 1.5 && Math.abs(at(1440) - 220) < 1.5, 'and then follows the host walk on time');
});

test('an animal she puts down is sent to the host with its spot and stays there until his list shows it', () => {
    const w = world();
    const join = game(w, 'join');
    const peer = join.global.mp_partner;
    peer.anp = { t: 1, p: [{ idx: 7, bx: 8, by: 12, x: 200, y: 50, a: 'walk', c: 2 }] };
    join.mp_animal_pose_read(peer);
    join.mp_animal_pose_frame();
    join.ARI.held_animal_id = 7;
    join.mp_animal_pose_frame(); // in her arms
    assert.deepEqual(plain(join.events), [{ k: 'ahold', btlx: 8, btly: 12, idx: 7, loc: 3 }]);
    join.events.length = 0;
    join.ARI.held_animal_id = undefined;
    w.inst.x = 300; w.inst.y = 90;
    join.mp_animal_pose_frame();
    assert.deepEqual(plain(join.events), [{ k: 'adrop', btlx: 8, btly: 12, idx: 7, x: 300, y: 90, c: 2, loc: 3 }]);
    join.mp_animal_pose_frame();
    assert.equal(join.events.length, 1, 'reported once');
    // the host's old list still has it at 200: she keeps it at 300 until a list agrees.
    peer.anp = { t: 2, p: [{ idx: 7, bx: 8, by: 12, x: 200, y: 50, a: 'walk', c: 2 }] };
    join.now = 1100; join.mp_animal_pose_read(peer);
    join.now = 1400; join.mp_animal_pose_frame();
    assert.equal(w.inst.x, 300);
    peer.anp = { t: 3, p: [{ idx: 7, bx: 8, by: 12, x: 302, y: 90, a: 'walk', c: 2 }] };
    join.now = 1500; join.mp_animal_pose_read(peer);
    assert.deepEqual(Object.keys(join.global.mp_animal_dropped), [], 'his list agrees: follow it again');
});

test('the host puts the animal where she set it down, and ignores a bad or late report', () => {
    const w = world();
    const host = game(w, 'host');
    host.CURRENT_LOCATION_ID = 3;
    const ev = { k: 'adrop', btlx: 8, btly: 12, idx: 7, x: 300, y: 90, c: 3, loc: 3 };
    host.mp_apply_animal_drop(ev);
    assert.deepEqual([w.inst.x, w.inst.y, w.cow.cardinality, w.fsm.state], [300, 90, 3, State.Wander]);
    assert.equal(w.inst.freed, 1);
    host.mp_apply_animal_drop({ ...ev, x: 1e9 });
    host.mp_apply_animal_drop({ ...ev, x: 6000 }); // off the walkable spots
    host.mp_apply_animal_drop({ ...ev, loc: 5, x: 5 }); // put down in another room
    host.mp_apply_animal_drop({ ...ev, idx: 99, x: 5 });
    assert.equal(w.inst.x, 300);
    w.fsm.state = State.Held;
    host.mp_apply_animal_drop({ ...ev, x: 10 });
    assert.equal(w.inst.x, 300, 'he holds it himself');
});

test('a toy the host\'s animal plays on swings on the joiner\'s screen on his frame, and rests when he leaves it', () => {
    const w = world();
    const host = game(w, 'host');
    w.fsm.state = State.UsingToy;
    w.fsm.current_state = () => ({ toy: w.toy });
    w.toy.renderer.image_index = 3.6;
    const out = plain(host.mp_animal_pose_out());
    assert.deepEqual([out.p[0].tx, out.p[0].ty, out.p[0].ti], [10, 20, 3]);

    const join = game(w, 'join');
    const peer = join.global.mp_partner;
    peer.anp = { t: 1, p: out.p };
    join.mp_animal_pose_read(peer);
    join.now = 1300;
    join.mp_animal_pose_frame();
    assert.deepEqual([w.toy.renderer.sprite, w.toy.renderer.image_index, w.toy.renderer.image_speed, w.toy.animal_count], ['swing', 3, 0, 1]);
    w.toy.renderer.sprite = 'rest'; w.toy.animal_count = 0; // a stop of her own animal on it, a tick later
    join.now = 1310; join.mp_animal_pose_frame();
    assert.deepEqual([w.toy.renderer.sprite, w.toy.animal_count], ['swing', 1], 'set again every frame');
    peer.anp = { t: 2, p: [{ ...out.p[0], tx: undefined, ty: undefined, ti: undefined }] };
    join.now = 1500; join.mp_animal_pose_read(peer);
    join.now = 1800; join.mp_animal_pose_frame();
    assert.deepEqual([w.toy.renderer.sprite, w.toy.renderer.image_speed, w.toy.animal_count], ['rest', 1, 0]);
});

// A host walk of 10 px per 100 ms list (1.6 px per 16 ms frame), lists arriving 0..130 ms late at random: the smallest and largest step per frame.
function frameSteps(playbackMs, stampOnArrival) {
    const w = world();
    const join = game(w, 'join', playbackMs);
    const peer = join.global.mp_partner;
    let seed = 12345;
    const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
    const arrivals = [];
    for (let k = 0; k < 60; k++) arrivals.push({ k, at: 1000 + k * 100 + Math.floor(rnd() * 130) });
    arrivals.sort((x, y) => x.at - y.at);
    const steps = [];
    let prevX, next = 0;
    for (let now = 1000; now < 6900; now += 16) {
        while (next < arrivals.length && arrivals[next].at <= now) {
            const k = arrivals[next++].k;
            join.now = arrivals[next - 1].at;
            peer.anp = { t: 5000 + k * 100, p: [{ idx: 7, bx: 8, by: 12, x: 200 + k * 10, y: 50, a: 'walk', c: 2 }] };
            join.mp_animal_pose_read(peer);
            if (stampOnArrival) { const s = join.global.mp_animal_pose_recv['8:12:7'].samples; s[s.length - 1].t = join.now; }
        }
        join.now = now;
        join.mp_animal_pose_frame();
        if (now > 2500 && now < 6000) steps.push(Math.abs(w.inst.x - prevX));
        prevX = w.inst.x;
    }
    return { min: Math.min(...steps), max: Math.max(...steps) };
}

test('with lists up to 130 ms late the animal walks evenly: steps stay near 1.6 px per frame (5.5.7 way: 0.9 to 11 px)', () => {
    const now = frameSteps(240, false);
    assert.ok(now.min > 1.3 && now.max < 2, JSON.stringify(now));
    const old = frameSteps(160, true); // 5.5.7: stamped on arrival, 160 ms behind
    assert.ok(old.min < 1.1 && old.max > 6, JSON.stringify(old));
});

test('her pick-up goes to the host once; he claims it, hides his copy and leaves it out of his list', () => {
    const w = world();
    const join = game(w, 'join');
    const peer = join.global.mp_partner;
    peer.anp = { t: 1, p: [{ idx: 7, bx: 8, by: 12, x: 200, y: 50, a: 'walk', c: 2 }] };
    join.mp_animal_pose_read(peer);
    join.mp_animal_pose_frame();
    join.ARI.held_animal_id = 7;
    join.mp_animal_pose_frame();
    join.mp_animal_pose_frame();
    assert.deepEqual(plain(join.events), [{ k: 'ahold', btlx: 8, btly: 12, idx: 7, loc: 3 }], 'asked once');

    const host = game(w, 'host');
    host.mp_apply_animal_hold(join.events[0]);
    assert.deepEqual(plain(host.events), [{ k: 'ahans', btlx: 8, btly: 12, idx: 7, ok: true, loc: 3 }]);
    host.mp_apply_animal_hold(join.events[0]);
    assert.equal(host.events[1].ok, true, 'asked again: the same yes');
    w.inst.x = 100; w.inst.y = 50;
    host.mp_animal_claim_frame();
    assert.ok(w.inst.x < 0 && w.inst.y < 0, 'his copy is parked off screen');
    host.mp_animal_pose_read(host.global.mp_partner); // the host's own tick runs the joiner's reader: it must not end his claims
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), ['8:12:7']);
    host.now = 5000; host.rt = {};
    assert.deepEqual(plain(host.mp_animal_pose_out().p), [], 'not in his list');
});

test('he holds it first: she is told no and must put it down without reporting a drop', () => {
    const w = world();
    const host = game(w, 'host');
    host.ARI.held_animal_id = 7;
    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    assert.equal(host.events[0].ok, false);
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), []);

    const join = game(w, 'join');
    join.global.mp_animal_held['8:12:7'] = { bx: 8, by: 12, an: w.cow };
    join.ARI.held_animal_id = 7; w.fsm.state = State.Held;
    join.mp_apply_animal_hold_answer({ k: 'ahans', btlx: 8, btly: 12, idx: 7, ok: false });
    assert.equal(join.ARI.held_animal_id, undefined);
    assert.equal(w.fsm.state, State.Wander);
    join.mp_animal_pose_frame();
    assert.deepEqual(join.events, [], 'no adrop');
});

test('he picks it up in the same moment her claim stands: his, she is told no', () => {
    const w = world();
    const host = game(w, 'host');
    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    host.ARI.held_animal_id = 7;
    host.mp_animal_claim_frame();
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), []);
    assert.equal(host.events.at(-1).ok, false);
});

test('her put-down, or the partner leaving, ends the claim', () => {
    const w = world();
    const host = game(w, 'host');
    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    host.mp_animal_claim_frame();
    host.mp_apply_animal_drop({ k: 'adrop', btlx: 8, btly: 12, idx: 7, x: 300, y: 90, c: 3, loc: 3 });
    assert.deepEqual([w.inst.x, w.inst.y], [300, 90]);
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), []);

    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    host.mp_animal_claim_frame();
    host.mp_apply_animal_drop({ k: 'adrop', btlx: 8, btly: 12, idx: 7, x: 6000, y: 90, c: 3, loc: 3 }); // refused spot
    assert.deepEqual([w.inst.x, w.inst.y], [300, 90], 'his animal is not left off screen');
    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    host.mp_animal_claim_frame();
    host.global.mp_partner = undefined; // connection gone
    host.mp_animal_pose_out();
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), []);
    assert.deepEqual([w.inst.x, w.inst.y], [300, 90], 'his animal is back where it was');
    assert.equal(w.fsm.__mp_animal_pose_original_step, undefined, 'and walks on its own');
});

test('an animal in her arms is let go of before its instance is destroyed (world copy), so no draw callback outlives it', () => {
    const w = world();
    const join = game(w, 'join');
    join.obj_ari.par.held_animal_render_callback = () => {};
    join.ARI.held_animal_id = 7;
    join.mp_animal_hold_clear();
    assert.equal(join.ARI.held_animal_id, undefined);
    assert.equal(join.obj_ari.par.held_animal_render_callback, undefined);
});

test('a claim ends when her state no longer shows the animal in her arms, and stands while it does', () => {
    const w = world();
    const host = game(w, 'host');
    host.mp_apply_animal_hold({ k: 'ahold', btlx: 8, btly: 12, idx: 7 });
    host.now = 1000 + 2000;
    host.mp_animal_claim_frame();
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), ['8:12:7'], 'state not there yet: grace');
    host.now = 1000 + 4000;
    host.global.mp_partner.ah = 7;
    host.mp_animal_claim_frame();
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), ['8:12:7'], 'she holds it');
    host.global.mp_partner.ah = undefined; // the world copy took it out of her arms
    host.mp_animal_claim_frame();
    assert.deepEqual(Object.keys(host.global.mp_animal_claim), []);
    assert.deepEqual([w.inst.x, w.inst.y], [100, 50], 'his animal is back where it stood');
});
