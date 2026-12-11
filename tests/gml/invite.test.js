// Offline tests of mod/gml/MpInvite.gml: a Steam invitation joins only after she taps "Join" on purpose.
// The game binds a popup's right button to Interact (E / A) and taps the button under the mouse on a click
// (PopupMenu.gml create_button, Anchor.gml take_tap), so a press meant for the world or the click that brings the window back must not join.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const { load } = require('./gml');

const FILE = path.join(__dirname, '../../mod/gml/MpInvite.gml');
// The file's own macros (load with a function list leaves them out).
const MACROS = Object.fromEntries([...fs.readFileSync(FILE, 'utf8').matchAll(/^#macro\s+(MP_INVITE_\w+)\s+(\d+)/gm)].map((m) => [m[1], Number(m[2])]));
const ARM = MACROS.MP_INVITE_ARM_MS;

function world() {
    const s = { now: 1000, focus: true, rt: {}, joined: [], popups: [] };
    const btn = () => ({ locked: false, glyph: true, marked_for_death: false, lock() { this.locked = true; }, unlock() { this.locked = false; }, remove_glyph() { this.glyph = false; } });
    const stubs = {
        ...MACROS,
        string_copy: (t, i, n) => t.substr(i - 1, n),
        __mt_runtime: () => s.rt,
        mt_steam_enabled: () => true,
        mp_dir: () => '/mp',
        mp_mar_toast: () => {},
        file_delete: () => {},
        mt_text_popup: () => {},
        mp_alive_tick: () => {},
        current_time: () => s.now,
        window_has_focus: () => s.focus,
        instance_exists: () => true,
        obj_ari: 1,
        mp_presence_blocked: () => false,
        try_read_json_file: () => ({ seq: 7, from: 'Pia', token: true }),
        mt_tr: (k) => k,
        mt_str: (k) => k,
        mt_set_role: (r) => s.joined.push(r),
        mp_presence_popup: (t, b, l, lcb, la, r, rcb, ra) => {
            const p = { canvas: { open: true, is_unlocked: () => p.canvas.open }, yes: btn(), no: btn(), tap_yes: () => { if (!p.yes.locked) { rcb(...ra); } } };
            p.buttons = { last: () => p.yes };
            s.popups.push(p);
            return p;
        },
    };
    const g = load(FILE, stubs,
        ['mp_invite_name', 'mp_invite_off_tick', 'mp_invite_arm_at', 'mp_invite_arm_tick', 'mp_invite_accept', 'mp_invite_decline', 'mp_invite_ask_code']);
    s.tick = (ms = 16) => { s.now += ms; g.mp_invite_off_tick(); };
    return { g, s };
}

test('Join is locked when the invitation appears, so a stray E or click on it joins nobody', () => {
    const { s } = world();
    s.tick();
    assert.equal(s.popups.length, 1);
    const p = s.popups[0];
    assert.equal(p.yes.locked, true);
    assert.equal(p.yes.glyph, false); // E / A never tap Join
    p.tap_yes();
    assert.deepEqual(s.joined, []);
});

test('Join opens once the window had focus for a moment, then a tap joins', () => {
    const { s } = world();
    s.tick();
    const p = s.popups[0];
    for (let t = 0; t < ARM - 100; t += 50) { s.tick(50); }
    assert.equal(p.yes.locked, true);
    s.tick(200);
    assert.equal(p.yes.locked, false);
    p.tap_yes();
    assert.deepEqual(s.joined, ['join']);
});

test('without window focus Join stays locked, and the time counts again from her return', () => {
    const { s } = world();
    s.tick();
    const p = s.popups[0];
    s.focus = false;
    s.tick(ARM * 5); // she is in the Steam window
    assert.equal(p.yes.locked, true);
    s.focus = true;
    s.tick(16); // the click that brings the game back
    assert.equal(p.yes.locked, true);
    p.tap_yes();
    assert.deepEqual(s.joined, []);
    for (let t = 0; t < ARM; t += 50) { s.tick(50); }
    assert.equal(p.yes.locked, false);
});

test('a long gap between frames counts as time away, so the frame that comes back does not open Join', () => {
    const { s } = world();
    s.tick();
    s.tick(ARM * 5); // minimised: no frames, focus reads true again on return
    assert.equal(s.popups[0].yes.locked, true);
});

test('while the popup is closing or covered Join stays locked', () => {
    const { s } = world();
    s.tick();
    const p = s.popups[0];
    p.canvas.open = false;
    for (let t = 0; t < ARM * 2; t += 50) { s.tick(50); }
    assert.equal(p.yes.locked, true);
    p.canvas.open = true;
    s.tick(50);
    assert.equal(p.yes.locked, false);
});

test('a popup that is gone is let go without touching it', () => {
    const { s } = world();
    s.tick();
    s.popups[0].yes.marked_for_death = true;
    s.tick(100000);
    assert.equal(s.rt.inv_arm, undefined);
    assert.equal(s.popups[0].yes.locked, true); // a dead node is not unlocked
});
