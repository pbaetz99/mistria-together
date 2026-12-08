// Offline tests of the pure part of mod/gml/MpChat.gml (docs/PLAN-CHAT.md: length, characters, rate, history rotation). Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const g = load(path.join(__dirname, '..', '..', 'mod', 'gml', 'MpChat.gml'), {
    is_real: (v) => typeof v === 'number', is_array: Array.isArray,
    ord: (c) => c.codePointAt(0),
    string_char_at: (s, i) => [...s][i - 1] ?? '', string_pos: (n, h) => h.indexOf(n) + 1,
    string_copy: (s, i, n) => [...s].slice(i - 1, i - 1 + n).join(''), string_trim: (s) => s.trim(), string_lower: (s) => s.toLowerCase(),
    array_delete: (a, i, n) => { a.splice(i, n); },
});

// ---------------------------------------------------------------- length and characters (CH2, both sides)

test('a plain message passes', () => {
    assert.equal(g.mt_chat_bad('Hi! Meet me at the mines? :)', g.MT_CHAT_MAX), '');
    assert.equal(g.mt_chat_bad('Grüße, ça va? Łódź, œuvre – “quoted” ’n… €5 • ok', g.MT_CHAT_MAX), '');
});

test('CH2: only characters the toast font can draw pass (Latin, Latin-1, Latin Extended-A, typographic punctuation)', () => {
    const bad = ['早上好', '\u{1F600}', '\u3164', '\u2800', 'e\u0301', '\uFE0F', '\u{E0100}', '\uFFFF', '\uFFFC', '\u0600', '\u{1D173}', 'Ж', 'ǅ', '\u2027'];
    for (const c of bad) { assert.equal(g.mt_chat_bad('a' + c + 'b', g.MT_CHAT_MAX), 'char', JSON.stringify(c)); }
});

test('CH2: not a string, empty or blank is refused', () => {
    for (const v of [undefined, null, 7, {}, [], true]) { assert.equal(g.mt_chat_bad(v, g.MT_CHAT_MAX), 'type'); }
    assert.equal(g.mt_chat_bad('', g.MT_CHAT_MAX), 'empty');
    assert.equal(g.mt_chat_bad('   ', g.MT_CHAT_MAX), 'empty');
});

test('CH2: over the length limit is refused, exactly at it passes (characters, not bytes)', () => {
    assert.equal(g.mt_chat_bad('x'.repeat(g.MT_CHAT_MAX), g.MT_CHAT_MAX), '');
    assert.equal(g.mt_chat_bad('ü'.repeat(g.MT_CHAT_MAX), g.MT_CHAT_MAX), '');
    assert.equal(g.mt_chat_bad('x'.repeat(g.MT_CHAT_MAX + 1), g.MT_CHAT_MAX), 'long');
    assert.equal(g.mt_chat_bad('x'.repeat(10000), g.MT_CHAT_MAX), 'long');
});

test('CH2: control and format characters are refused', () => {
    const bad = ['\n', '\r', '\t', '\0', '\x1b[31m', '\x7f', '\x85', '​', '‎', '‮', ' ', '⁦', '﻿', '￹'];
    for (const c of bad) { assert.equal(g.mt_chat_bad('a' + c + 'b', g.MT_CHAT_MAX), 'char', JSON.stringify(c)); }
});

test('CH2: "</" (a closing tag for the toast text lookup) is refused, other angle brackets pass', () => {
    for (const s of ['a</c>', 'a</', '<c=red>red</c>']) { assert.equal(g.mt_chat_bad(s, g.MT_CHAT_MAX), 'char', s); }
    for (const s of ['<3', 'a < b', 'x>y', '<b>x', 'a< /c>', '[b]bold[/b]', '{} %s #']) { assert.equal(g.mt_chat_bad(s, g.MT_CHAT_MAX), '', s); }
});

test('M3: a name equal to the own name (any case) falls back, so a partner cannot pass as this player', () => {
    assert.equal(g.mt_chat_name('Ari', '?', ['ari']), '?');
    assert.equal(g.mt_chat_name('Mia', '?', ['Ari']), 'Mia');
});

test('a name is checked with the same rules and falls back when bad', () => {
    assert.equal(g.mt_chat_name('Ari', '?'), 'Ari');
    assert.equal(g.mt_chat_name('A\nri', '?'), '?');
    assert.equal(g.mt_chat_name('x'.repeat(g.MT_CHAT_NAME_MAX + 1), '?'), '?');
    assert.equal(g.mt_chat_name(undefined, '?'), '?');
});

// ---------------------------------------------------------------- rate

test('rate: up to n in the window pass, the next is refused, after the window it passes again', () => {
    let t = [];
    for (let i = 0; i < 5; i++) { t = g.mt_chat_rate(t, 1000 + i * 100, 5, 10000); assert.ok(Array.isArray(t), 'msg ' + i); }
    assert.equal(g.mt_chat_rate(t, 1600, 5, 10000), undefined);
    assert.ok(Array.isArray(g.mt_chat_rate(t, 11001, 5, 10000)));
});

test('rate: the list is new and never grows past n', () => {
    const t0 = [1, 2];
    const t1 = g.mt_chat_rate(t0, 3, 5, 10000);
    assert.deepEqual(t0, [1, 2]);
    assert.deepEqual(plain(t1), [1, 2, 3]);
    assert.equal(g.mt_chat_rate([1, 2, 3, 4, 5], 6, 5, 10000), undefined);
});

test('rate: a list that is not a list counts as empty', () => {
    assert.deepEqual(plain(g.mt_chat_rate(undefined, 5, 5, 10000)), [5]);
});

// ---------------------------------------------------------------- history: cap and rotation

test('history: lines go to the current list until the cap, then the full list becomes the old one', () => {
    let cur = [];
    for (let i = 0; i < 3; i++) {
        const r = g.mt_chat_hist_add(cur, { t: i, n: 'Ari', x: 'm' + i }, 3);
        assert.equal(r.old, undefined);
        cur = r.cur;
    }
    const r = g.mt_chat_hist_add(cur, { t: 3, n: 'Ari', x: 'm3' }, 3);
    assert.deepEqual(plain(r.old).map((l) => l.x), ['m0', 'm1', 'm2']);
    assert.deepEqual(plain(r.cur).map((l) => l.x), ['m3']);
    assert.equal(cur.length, 3); // the input list is not changed
});

test('history: a file list is rebuilt from good lines only, keys never kept', () => {
    const raw = [{ t: 1, n: 'Ari', x: 'hi', k: 'c:0123456789abcdef' }, { t: 'x', n: 'A', x: 'y' }, { t: 2, n: 'B\n', x: 'ok' }, 7, { t: 3, n: 'C', x: 'z'.repeat(999) }];
    assert.deepEqual(plain(g.mt_chat_hist_clean(raw, 10)), [{ t: 1, n: 'Ari', x: 'hi' }]);
    assert.deepEqual(plain(g.mt_chat_hist_clean('nope', 10)), []);
});

test('M3: the role field w (0 host, 1 guest) is kept, anything else is left out', () => {
    const raw = [{ t: 1, n: 'Ari', x: 'a', w: 0 }, { t: 2, n: 'Ari', x: 'b', w: 1 }, { t: 3, n: 'Ari', x: 'c', w: 'c:0123' }, { t: 4, n: 'Ari', x: 'd' }];
    assert.deepEqual(plain(g.mt_chat_hist_clean(raw, 10)), [{ t: 1, n: 'Ari', x: 'a', w: 0 }, { t: 2, n: 'Ari', x: 'b', w: 1 }, { t: 3, n: 'Ari', x: 'c' }, { t: 4, n: 'Ari', x: 'd' }]);
});

test('N2: a sender key from the partner is c: plus 16 hex, else c:?', () => {
    assert.equal(g.mt_chat_key('0123456789abcdef'), 'c:0123456789abcdef');
    for (const v of ['0123456789ABCDEF', 'x'.repeat(500), '0123', undefined, 7]) { assert.equal(g.mt_chat_key(v), 'c:?', String(v)); }
});

test('the save ident for the file name keeps letters, digits, - and _ only', () => {
    assert.equal(g.mt_chat_ident('1765180800abc'), '1765180800abc');
    assert.equal(g.mt_chat_ident('../../etc'), '');
    assert.equal(g.mt_chat_ident(''), '');
    assert.equal(g.mt_chat_ident('a'.repeat(65)), '');
});
