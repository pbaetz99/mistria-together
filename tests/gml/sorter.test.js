// Offline tests of the pure part of mod/gml/MpSorter.gml (plans/prod1-sortierer-feste-szenen.md P1, S1-S5): the sort order, the spread into
// chests, the "partner has this chest open" claims and the labels. Run: node --test tests/gml/
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml.js');

const root = path.join(__dirname, '..', '..', 'mod', 'gml');
const g = load(path.join(root, 'MpSorter.gml'), {
    I32_MAX: 2147483647, MT_SORT_CLAIM_MS: 15000, MT_LABEL_MAX: 20,
    is_real: (v) => typeof v === 'number', is_string: (v) => typeof v === 'string', is_struct: (v) => v !== null && typeof v === 'object' && !Array.isArray(v),
    min: Math.min, ChestIcon: { Vegetable: 2, Fruit: 3, Flower: 4, Fishing: 5, Insects: 6, Mining: 7, Seashell: 13, Forage: 11 }, array_sort: (a, f) => { a.sort(f); }, array_create: (n, v) => Array(n).fill(v),
    string_alphanumeric_comparison: (a, b) => a.localeCompare(b, 'en', { numeric: true }),
    string_pos: (n, h) => h.indexOf(n) + 1, string_lower: (s) => s.toLowerCase(), string_trim: (s) => s.trim(),
    ord: (c) => c.codePointAt(0), string_char_at: (s, i) => [...s][i - 1] ?? '', struct_remove: (s, k) => { delete s[k]; },
}, ['mt_sorter_cmp', 'mt_sorter_entries', 'mt_sorter_order', 'mt_sorter_apply', 'mt_sorter_key', 'mt_sorter_busy', 'mt_sorter_claims_apply',
    'mt_sorter_spread_into', 'mt_sorter_has', 'mt_sorter_labels_with', 'mt_sorter_labels_clean', 'mt_sorter_char_ok', 'mt_sorter_label_bad',
    'mt_sortbox_targets_for', 'mt_sortbox_move', 'mt_sortbox_icon_tag', 'mt_sortbox_marks_clean']);

// A slot, an inventory and an item as far as the sorter uses them (Inventory.gml, InventorySlot in the game).
const MAX = 10;
const item = (id, name, use = 5, q = 0, tags = []) => ({ item_id: id, prototype: { use, quality: q, tags: { contains: (t) => tags.includes(t) } }, get_display_name: () => name });
class Slot {
    constructor(inv) { this.inv = inv; this.item = undefined; this.count = 0; this.updates = 0; }
    remove(n) { this.updates++; this.count -= n; if (this.count <= 0) { this.count = 0; this.item = undefined; } }
}
class Inv {
    constructor(n, stacks = []) {
        this.slots = Array.from({ length: n }, () => new Slot(this));
        stacks.forEach(([it, c], i) => { this.slots[i].item = it; this.slots[i].count = c; });
    }
    size() { return this.slots.length; }
    slot(i) { return this.slots[i]; }
    item_id_quantity(id) { return this.slots.reduce((a, s) => a + (s.item && s.item.item_id === id ? s.count : 0), 0); }
    room_for_item(it) { return this.slots.reduce((a, s) => a + (s.count === 0 ? MAX : (s.item.item_id === it.item_id ? MAX - s.count : 0)), 0); }
    add(it, n) {
        let left = n;
        for (const s of this.slots) {
            if (left <= 0) { break; }
            if (s.count > 0 && s.item.item_id !== it.item_id) { continue; }
            const put = Math.min(left, MAX - s.count);
            if (put > 0) { s.item = it; s.count += put; s.updates++; left -= put; }
        }
        return left;
    }
    total(id) { return this.item_id_quantity(id); }
}
const view = (inv) => inv.slots.map((s) => (s.item ? `${s.item.get_display_name()}x${s.count}` : '-'));

// ---------------------------------------------------------------- S1 order

test('S1: category first, then name, then best quality first, then the bigger stack; empty slots last', () => {
    const entries = [
        { use: undefined, name: '', q: 0, n: 0, id: 0 },
        { use: 9, name: 'Carrot', q: 0, n: 3, id: 1 },
        { use: 3, name: 'Seeds', q: 0, n: 4, id: 2 },
        { use: 9, name: 'Carrot', q: 2, n: 1, id: 3 }, // same name, better quality: before the plain one
        { use: 9, name: 'Apple', q: 0, n: 1, id: 4 },
        { use: 9, name: 'Carrot', q: 0, n: 8, id: 1 }, // the same item as the first Carrot stack: the bigger one first
    ];
    assert.deepEqual(plain(g.mt_sorter_order(entries)).map((e) => [e.id, e.n]), [[2, 4], [4, 1], [3, 1], [1, 8], [1, 3], [0, 0]]);
});

test('S1: the order does not depend on where the slots started (two sorts of the same content end the same)', () => {
    const base = [
        { use: 9, name: 'Carrot', q: 0, n: 3, id: 1 }, { use: 9, name: 'Carrot', q: 0, n: 3, id: 7 }, { use: 3, name: 'Carrot', q: 0, n: 3, id: 2 },
        { use: 9, name: 'Item 10', q: 0, n: 1, id: 8 }, { use: 9, name: 'Item 2', q: 0, n: 1, id: 9 }, { use: undefined, name: '', q: 0, n: 0, id: 0 },
    ];
    const want = plain(g.mt_sorter_order(base)).map((e) => e.id);
    for (let k = 0; k < 20; k++) {
        const shuffled = [...base].sort(() => Math.random() - 0.5);
        assert.deepEqual(plain(g.mt_sorter_order(shuffled)).map((e) => e.id), want);
    }
    assert.equal(want[want.length - 1], 0);
    assert.ok(want.indexOf(9) < want.indexOf(8), 'numbers inside a name sort by value (the game comparison)');
});

test('S1: sorting does not change the input list', () => {
    const e = [{ use: 2, name: 'B', q: 0, n: 1, id: 1 }, { use: 1, name: 'A', q: 0, n: 1, id: 2 }];
    g.mt_sorter_order(e);
    assert.deepEqual(plain(e).map((x) => x.id), [1, 2]);
});

test('S1: entries and apply put the stacks back slot for slot and move each slot update counter', () => {
    const a = item(1, 'Zinc', 4), b = item(2, 'Apple', 9), c = item(3, 'Copper', 4);
    const inv = new Inv(5, [[b, 3], [a, 7], [undefined, 0], [c, 2]]);
    const sorted = g.mt_sorter_order(g.mt_sorter_entries(inv));
    const before = inv.slots.map((s) => s.updates);
    g.mt_sorter_apply(inv, sorted);
    assert.deepEqual(view(inv), ['Copperx2', 'Zincx7', 'Applex3', '-', '-']);
    inv.slots.forEach((s, i) => assert.equal(s.updates, before[i] + 1));
    assert.equal(inv.total(1) + inv.total(2) + inv.total(3), 12);
});

// ---------------------------------------------------------------- S2 spread

test('S2: only what the chest already holds goes in; a stack that does not fit moves as far as there is room', () => {
    const carrot = item(1, 'Carrot'), stone = item(2, 'Stone'), fish = item(3, 'Fish');
    const bag = new Inv(6, [[carrot, 9], [stone, 4], [fish, 2]]);
    const chest = new Inv(2, [[carrot, 8], [fish, 10]]); // carrots: room for 2 more; fish: a full stack and no free slot after it
    const moved = g.mt_sorter_spread_into(bag, chest);
    assert.equal(moved, 2);
    assert.equal(chest.total(1), 10);
    assert.equal(bag.total(1), 7);
    assert.equal(bag.total(2), 4, 'stone is not in the chest: stays');
    assert.equal(bag.total(3), 2, 'a full chest takes nothing');
});

test('S2: nothing is lost or made: bag plus chests hold the same number before and after, for any chests', () => {
    const ids = [1, 2, 3, 4];
    const its = ids.map((i) => item(i, 'I' + i));
    for (let round = 0; round < 50; round++) {
        const rnd = (n) => Math.floor(Math.random() * n);
        const bag = new Inv(8, its.map((it) => [it, 1 + rnd(MAX)]));
        const chests = [0, 1, 2].map(() => new Inv(4, its.filter(() => rnd(2)).map((it) => [it, rnd(MAX) + 1])));
        const sum = () => ids.map((id) => bag.total(id) + chests.reduce((a, c) => a + c.total(id), 0));
        const before = sum();
        chests.forEach((c) => g.mt_sorter_spread_into(bag, c));
        assert.deepEqual(sum(), before);
    }
});

test('S2: a second spread right after the first moves nothing (no double move)', () => {
    const carrot = item(1, 'Carrot');
    const bag = new Inv(3, [[carrot, 5]]);
    const chest = new Inv(2, [[carrot, 1]]);
    assert.equal(g.mt_sorter_spread_into(bag, chest), 5);
    assert.equal(g.mt_sorter_spread_into(bag, chest), 0);
    assert.equal(chest.total(1), 6);
});

// ---------------------------------------------------------------- S3 / S4 label and search

test('S4: search matches a part of the name in any case; empty slots and other items do not match', () => {
    const inv = new Inv(3, [[item(1, 'Copper Ore'), 2], [item(2, 'Apple'), 1]]);
    assert.equal(g.mt_sorter_has(inv, 'ore'), true);
    assert.equal(g.mt_sorter_has(inv, 'appl'), true);
    assert.equal(g.mt_sorter_has(inv, 'iron'), false);
    assert.equal(g.mt_sorter_has(new Inv(3), 'a'), false);
});

test('S3: a label is kept per chest key, an empty one removes it, the old list is untouched', () => {
    const k = g.mt_sorter_key(4, undefined, 10, 12);
    const one = g.mt_sorter_labels_with({}, k, 'Ores');
    assert.deepEqual(plain(one), { [k]: 'Ores' });
    const two = g.mt_sorter_labels_with(one, g.mt_sorter_key(4, 2, 10, 12), 'Fish');
    assert.equal(Object.keys(two).length, 2);
    assert.equal(Object.keys(one).length, 1);
    assert.deepEqual(plain(g.mt_sorter_labels_with(two, k, '')), { [g.mt_sorter_key(4, 2, 10, 12)]: 'Fish' });
    assert.notEqual(k, g.mt_sorter_key(4, 0, 10, 12), 'a building interior is another place than the room it is in');
});

test('S3/S5: labels from a save or the host are cleaned: empty, too long, foreign-character and non-string texts go', () => {
    const clean = plain(g.mt_sorter_labels_clean({ '4.:1:2': 'Ores', '4.:1:3': '', '4.:1:4': 'x'.repeat(21), '4.:1:5': 7, '4.:1:6': 'a</b', '4.:1:7': '早上好', '4.:1:8': 'Fish' }));
    assert.deepEqual(clean, { '4.:1:2': 'Ores', '4.:1:8': 'Fish' });
    assert.deepEqual(plain(g.mt_sorter_labels_clean(undefined)), {});
    assert.deepEqual(plain(g.mt_sorter_labels_clean([1])), {});
});

// ---------------------------------------------------------------- S5 two players at one chest

const ev = (o) => ({ k: 'cuse', tx: 10, ty: 12, oid: 77, loc: 4, on: true, ...o });

test('S5: a chest the partner has open is busy; closing, another chest or another room free it', () => {
    let claims = g.mt_sorter_claims_apply({}, ev({}), 1000);
    const mine = g.mt_sorter_key(4, undefined, 10, 12);
    assert.equal(g.mt_sorter_busy(claims, mine, 1000), true);
    assert.equal(g.mt_sorter_busy(claims, g.mt_sorter_key(4, undefined, 12, 12), 1000), false);
    assert.equal(g.mt_sorter_busy(claims, g.mt_sorter_key(5, undefined, 10, 12), 1000), false);
    assert.equal(g.mt_sorter_busy(claims, g.mt_sorter_key(4, 3, 10, 12), 1000), false);
    claims = g.mt_sorter_claims_apply(claims, ev({ on: false }), 1500);
    assert.equal(g.mt_sorter_busy(claims, mine, 1500), false);
});

test('S5: a claim runs out when the partner stops refreshing it (crash, lost link) and never blocks for good', () => {
    const claims = g.mt_sorter_claims_apply({}, ev({}), 1000);
    const k = g.mt_sorter_key(4, undefined, 10, 12);
    assert.equal(g.mt_sorter_busy(claims, k, 1000 + 14999), true);
    assert.equal(g.mt_sorter_busy(claims, k, 1000 + 15000), false);
    const again = g.mt_sorter_claims_apply(claims, ev({}), 1000 + 10000); // refreshed
    assert.equal(g.mt_sorter_busy(again, k, 1000 + 20000), true);
});

test('S5: a claim with missing or foreign fields is ignored, expired ones are dropped on the way', () => {
    const base = g.mt_sorter_claims_apply({}, ev({}), 1000);
    for (const bad of [ev({ tx: 'a' }), ev({ loc: undefined }), ev({ on: undefined }), ev({ ty: undefined })]) {
        assert.deepEqual(plain(g.mt_sorter_claims_apply(base, bad, 1001)), plain(base));
    }
    const later = g.mt_sorter_claims_apply(base, ev({ tx: 20 }), 1000 + 16000);
    assert.equal(Object.keys(later).length, 1, 'the expired claim is gone');
});

test('S5: both open the same chest and sort at once: both orders are the same, so the slot events of one overwrite the other with equal data', () => {
    const its = [item(1, 'Zinc', 4), item(2, 'Apple', 9), item(3, 'Copper', 4), item(4, 'Bread', 9)];
    const slots = [[its[1], 3], [its[0], 7], [its[2], 2], [its[3], 5]];
    const a = new Inv(6, slots), b = new Inv(6, [...slots].reverse()); // the partner's copy may have another order of the same stacks
    g.mt_sorter_apply(a, g.mt_sorter_order(g.mt_sorter_entries(a)));
    g.mt_sorter_apply(b, g.mt_sorter_order(g.mt_sorter_entries(b)));
    assert.deepEqual(view(a), view(b));
    for (const id of [1, 2, 3, 4]) { assert.equal(a.total(id), b.total(id)); }
});

test('S5: she sorts while I hold the chest: her sort is refused for the claim, nothing moves (no double, no loss)', () => {
    const claims = g.mt_sorter_claims_apply({}, ev({}), 0); // my claim as she hears it
    const k = g.mt_sorter_key(4, undefined, 10, 12);
    const chest = new Inv(4, [[item(1, 'Zinc', 4), 5], [item(2, 'Apple', 9), 2]]);
    const was = view(chest);
    if (!g.mt_sorter_busy(claims, k, 100)) { g.mt_sorter_apply(chest, g.mt_sorter_order(g.mt_sorter_entries(chest))); }
    assert.deepEqual(view(chest), was);
});

test('S5: both spread into the same chest at once: the one who sees the claim skips it, the bag keeps its stack', () => {
    const carrot = item(1, 'Carrot');
    const chest = new Inv(2, [[carrot, 2]]);
    const mine = new Inv(3, [[carrot, 4]]), hers = new Inv(3, [[carrot, 5]]);
    const claims = g.mt_sorter_claims_apply({}, ev({}), 0); // I spread first and hold the chest
    const k = g.mt_sorter_key(4, undefined, 10, 12);
    g.mt_sorter_spread_into(mine, chest);
    if (!g.mt_sorter_busy(claims, k, 100)) { g.mt_sorter_spread_into(hers, chest); }
    assert.equal(chest.total(1), 6);
    assert.equal(hers.total(1), 5);
    assert.equal(mine.total(1) + hers.total(1) + chest.total(1), 4 + 5 + 2);
});

// ---------------------------------------------------------------- sort chest (plans/sort-chest-5.5.md E1, E2)

const ore = item(10, 'Copper Ore', 4, 0, ['ore']), carp = item(11, 'Carp', 6, 0, ['fishable']), rock = item(12, 'Stone', 4, 0, ['material']);
const tgt = (inv, same = true, tag = undefined) => ({ inv, same, tag });

test('E1: an item goes to the chest that already holds it; nothing new is made, nothing is lost', () => {
    const src = new Inv(4, [[ore, 5], [carp, 2]]);
    const ores = new Inv(4, [[ore, 1]]), fish = new Inv(4, [[carp, 1]]);
    const r = plain(g.mt_sortbox_move(src, [tgt(ores), tgt(fish)]));
    assert.deepEqual(r, { n: 7, c: 2, r: 0 });
    assert.equal(ores.total(10), 6);
    assert.equal(fish.total(11), 3);
    assert.equal(src.total(10) + src.total(11), 0);
});

test('E1: same room first, then the biggest stack; a full chest passes the rest to the next one', () => {
    const src = new Inv(2, [[ore, 10], [ore, 5]]);
    const far = new Inv(1, [[ore, 9]]), near = new Inv(1, [[ore, 2]]), nearBig = new Inv(1, [[ore, 5]]);
    assert.deepEqual(plain(g.mt_sortbox_targets_for([tgt(far, false), tgt(near), tgt(nearBig)], ore)), [2, 1, 0]);
    const r = plain(g.mt_sortbox_move(src, [tgt(far, false), tgt(near), tgt(nearBig)]));
    assert.equal(nearBig.total(10), 10, 'the bigger stack in this room fills first');
    assert.equal(near.total(10), 10);
    assert.equal(far.total(10), 10, 'the other room takes what is left');
    assert.deepEqual(r, { n: 14, c: 3, r: 1 });
    for (const t of [far, near, nearBig]) { assert.ok(t.total(10) <= 10 * t.size()); }
});

test('E1: what no chest takes stays in the sort chest, counted as the rest', () => {
    const src = new Inv(3, [[ore, 4], [rock, 3]]);
    const full = new Inv(1, [[ore, 10]]);
    const r = plain(g.mt_sortbox_move(src, [tgt(full)]));
    assert.deepEqual(r, { n: 0, c: 0, r: 7 });
    assert.equal(src.total(10), 4);
    assert.equal(src.total(12), 3);
});

test('E1: an empty sort chest or no chests at all moves nothing', () => {
    assert.deepEqual(plain(g.mt_sortbox_move(new Inv(3), [tgt(new Inv(2, [[ore, 1]]))])), { n: 0, c: 0, r: 0 });
    assert.deepEqual(plain(g.mt_sortbox_move(new Inv(2, [[ore, 2]]), [])), { n: 0, c: 0, r: 2 });
});

test('E1: sorting twice is harmless: the second run finds nothing to move (a repeated csort)', () => {
    const src = new Inv(2, [[ore, 3]]), ores = new Inv(2, [[ore, 1]]);
    g.mt_sortbox_move(src, [tgt(ores)]);
    assert.deepEqual(plain(g.mt_sortbox_move(src, [tgt(ores)])), { n: 0, c: 0, r: 0 });
    assert.equal(ores.total(10), 4);
});

test('E2: a chest icon takes items of its kind no chest holds yet; a chest that holds the item comes first', () => {
    const src = new Inv(2, [[carp, 2], [ore, 1]]);
    const fishBox = new Inv(2), oreBox = new Inv(2, [[ore, 1]]), mining = new Inv(2);
    const r = plain(g.mt_sortbox_move(src, [tgt(mining, true, 'ore'), tgt(fishBox, false, 'fishable'), tgt(oreBox, false)]));
    assert.equal(fishBox.total(11), 2, 'the fishing chest in another room takes the new fish');
    assert.equal(oreBox.total(10), 2, 'the chest that holds ore wins over the mining icon');
    assert.equal(mining.total(10), 0);
    assert.deepEqual(r, { n: 3, c: 2, r: 0 });
});

test('E2: icon to item tag: known icons map, others (and no icon) take nothing', () => {
    assert.equal(g.mt_sortbox_icon_tag(5), 'fishable');
    assert.equal(g.mt_sortbox_icon_tag(6), 'bugs');
    assert.equal(g.mt_sortbox_icon_tag(11), 'forageable');
    assert.equal(g.mt_sortbox_icon_tag(2), 'crop');
    assert.equal(g.mt_sortbox_icon_tag(7), 'ore');
    assert.equal(g.mt_sortbox_icon_tag(13), undefined);
    assert.equal(g.mt_sortbox_icon_tag(undefined), undefined);
});

test('E1: sort chest marks from a save or the host keep only the mark value', () => {
    assert.deepEqual(plain(g.mt_sortbox_marks_clean({ '4.:1:2': '1', '4.:1:3': 'x', '4.:1:4': 1, '4.:1:5': '' })), { '4.:1:2': '1' });
    assert.deepEqual(plain(g.mt_sortbox_marks_clean(undefined)), {});
});
