// Offline tests: "Invite a Steam friend" on the host's waiting page of the title (mod/gml/MpInvite.gml, mod/gml/MpTitle.gml).
// The title has no Settings menu (no pilot of it) and no toast menu (Game.gml spawns it in the world only), and mt_frame does not run there.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');

const INVITE = path.join(__dirname, '../../mod/gml/MpInvite.gml');
const TITLE = path.join(__dirname, '../../mod/gml/MpTitle.gml');

function invite({ files = {}, toasts_menu = false } = {}) {
    const s = { rt: {}, now: 1000, toasts: [], popups: [], saved: {} };
    const g = load(INVITE, {
        MP_INVITE_MAX_LIST: 10, MP_INVITE_NAME_CHARS: 16, MP_INVITE_ACK_MS: 5000,
        Menu: { InfoToasts: 'toasts' },
        ANCHOR: { get_menu: (m) => (m === 'toasts' && toasts_menu ? {} : undefined), wrap_for_local: (t) => t },
        string_copy: (t, i, n) => t.substr(i - 1, n),
        real: Number,
        is_array: Array.isArray,
        __mt_runtime: () => s.rt,
        mp_dir: () => '/mp',
        current_time: () => s.now,
        try_read_json_file: (p) => files[p.replace('/mp/', '')],
        save_json_file: (p, d) => { s.saved[p.replace('/mp/', '')] = d; },
        mp_mar_toast: (k, a) => s.toasts.push([k, ...a]),
        mt_tr: (k, a) => `${k}:${a.join(',')}`,
        mt_str: (k) => k,
        ListFromArray: (a) => a,
        create_options_popup: (title, list, fmt, pick, pilot, cols) => s.popups.push({ title, list, fmt, pick, pilot, cols }),
    }, ['mp_invite_name', 'mp_invite_note', 'mp_invite_label', 'mp_invite_open', 'mp_invite_pick', 'mp_invite_ack_tick']);
    return { g, s };
}

const FRIENDS = { rev: 3, friends: [{ name: 'Pia', online: true, playing: false }, { name: 'Ole', online: true, playing: true }] };

test('on the title (no Settings menu) the friend list opens with its own pilot', () => {
    const { g, s } = invite({ files: { 'steam_friends.json': FRIENDS } });
    g.mp_invite_open();
    assert.equal(s.popups.length, 1);
    assert.equal(s.popups[0].pilot, undefined); // create_options_popup makes its own
    assert.deepEqual(plain(s.popups[0].list), ['0', '1']);
});

test('a pick on the title writes the request, and the answer shows on the page, not as a toast', () => {
    const { g, s } = invite({ files: { 'steam_friends.json': FRIENDS } });
    g.mp_invite_open();
    s.popups[0].pick('1');
    assert.deepEqual(plain(s.saved['steam_invite_req.json']), { rev: 3, index: 1, seq: 1000 });
    g.mp_invite_ack_tick(); // no answer yet
    assert.equal(s.rt.inv_note, undefined);
    const { g: g2, s: s2 } = invite({ files: { 'steam_invite_ack.json': { seq: 1000, ok: true, name: 'Ole' } } });
    s2.rt.inv_wait = s.rt.inv_wait;
    g2.mp_invite_ack_tick();
    assert.equal(s2.rt.inv_note, 'invite_sent:Ole');
    assert.deepEqual(s2.toasts, []);
});

test('no Steam on the title: the same words as in the world, on the page', () => {
    const { g, s } = invite();
    g.mp_invite_open();
    assert.equal(s.popups.length, 0);
    assert.equal(s.rt.inv_note, 'invite_no_steam:');
});

test('in the world the answer is still a toast', () => {
    const { g, s } = invite({ toasts_menu: true, files: { 'steam_invite_ack.json': { seq: 5, ok: false, why: 'stale' } } });
    s.rt.inv_wait = { seq: 5, until: 9999, name: 'Pia' };
    g.mp_invite_ack_tick();
    assert.deepEqual(s.toasts, [['invite_stale', 'Pia']]);
    assert.equal(s.rt.inv_note, undefined);
});

function waitPage({ role = 'host', ready = false } = {}) {
    const s = { rt: {}, acks: 0, cancelled: 0, texts: [], unlocked: true };
    const g = load(TITLE, {
        MT_TITLE_POLL_FRAMES: 15,
        __mt_runtime: () => s.rt,
        mt_title_cancel: () => { s.cancelled += 1; },
        mt_status_refresh: () => {},
        mt_title_wait_state: () => ({ text: 'title_wait_host', ready }),
        mt_title_world_tick: () => {},
        mp_invite_ack_tick: () => { s.acks += 1; },
        mt_str: (k) => k,
    }, ['mt_title_wait_tick']);
    const f = {
        role, poll: 1, shown: 'title_wait_host', body_h: 40, stage: 'wait',
        popup: {
            close_requested: false, closed: 0,
            close() { this.closed += 1; },
            canvas: { alpha: 1, is_unlocked: () => s.unlocked, set_alpha(a) { this.alpha = a; } },
            body_text: { set_text: (t) => s.texts.push(t), measure: () => ({ y: 30 }) },
            body: { set_height: () => {} },
            refresh_backplate_height: () => {},
        },
    };
    return { g, s, f };
}

test('the host waiting on the title reads the invite answer and shows it under the waiting text', () => {
    const { g, s, f } = waitPage();
    s.rt.inv_note = 'invite_sent:Ole';
    g.mt_title_wait_tick(f);
    assert.equal(s.acks, 1);
    assert.deepEqual(s.texts, ['title_wait_host\n\ninvite_sent:Ole']);
});

test('the joiner\'s page does not read invite answers', () => {
    const { g, s, f } = waitPage({ role: 'join' });
    g.mt_title_wait_tick(f);
    assert.equal(s.acks, 0);
});

test('while the friend list is open on top, the page is not closed under it when the partner arrives', () => {
    const { g, s, f } = waitPage({ ready: true });
    s.unlocked = false;
    g.mt_title_wait_tick(f);
    assert.equal(f.popup.closed, 0);
    assert.equal(f.stage, 'wait');
    assert.equal(f.popup.canvas.alpha, 0); // out of the list's way (two popups draw interleaved)
    s.unlocked = true;
    f.poll = 1;
    g.mt_title_wait_tick(f);
    assert.equal(f.popup.canvas.alpha, 1);
    assert.equal(f.popup.closed, 1);
    assert.equal(f.stage, 'choose');
});
