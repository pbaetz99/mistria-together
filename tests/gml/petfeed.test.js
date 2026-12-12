'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load, plain } = require('./gml');
const file = path.join(__dirname, '../../mod/gml/MpPetFeed.gml');
const OWNER = 'aabbccddeeff0001';
const GUEST = 'aabbccddeeff0002';
const CHANNEL = 'abcdef123456';
const offer = { to: OWNER, farm: '12345', channel: CHANNEL, seq: 1, item: 'cheese', day: 3, loc: 4, di: -1 };

function install(client, accepts = true) {
    let consumed = 0;
    const refunded = [];
    const global = {};
    const g = load(file, {
        global,
        obj_ari: {},
        instance_exists: Boolean,
        mp_local_only: () => false,
        mp_client_id: () => client,
        mp_ich_save_ident: () => '12345',
        min: Math.min,
        mt_is_number: Number.isFinite,
        MP_PET_FEED_PEERS: 2,
        MP_PET_FEED_FACT: 'mt_pet_feed_generation',
        string_pos: (needle, haystack) => haystack.indexOf(needle) + 1,
        string_char_at: (s, i) => s.at(i - 1),
        json_stringify: JSON.stringify,
        json_parse: JSON.parse,
        string_byte_length: (s) => Buffer.byteLength(s),
        try_string_to_item_id: (v) => v === 'cheese' ? 'cheese' : undefined,
        deserialize_live_item: (v) => ({ ...v, prototype: { pet_treat: { tier: 0 } } }),
        ARI: { give_item: (item, count) => refunded.push([item.item_id, count]) },
        mp_slot_generations: () => [],
        mp_slot_pick: () => undefined,
        T2R: { read: () => undefined },
        mp_prog_err: () => {},
        mp_pet_feed_toast: () => {},
        mp_pet_feed_apply_offer() { consumed++; return accepts; },
    }, ['mp_pet_feed_new', 'mp_pet_feed_token', 'mp_pet_feed_offer_ok', 'mp_pet_feed_matches_answer',
        'mp_pet_feed_item', 'mp_pet_feed_read', 'mp_pet_feed_publish', 'mp_pet_feed_wire', 'mp_pet_feed_save', 'mp_pet_feed_load',
        'mp_pet_feed_on_load', 'mp_pet_feed_settle']);
    g.mp_pet_feed_load(undefined);
    return { g, global, refunded, consumed: () => consumed };
}

test('a saved owner receipt answers a renewed offer without applying the food twice', () => {
    const a = install(OWNER);
    const peer = { player_id: GUEST, pfed: { v: 1, q: offer } };
    a.g.mp_pet_feed_read({ ...peer, pfed: { v: 1, q: { ...offer, farm: 'another save' } } });
    assert.equal(a.consumed(), 0);
    a.g.mp_pet_feed_read(peer);
    a.g.mp_pet_feed_read(peer);
    assert.equal(a.consumed(), 1);
    const reload = install(OWNER);
    reload.g.mp_pet_feed_load({ pet_feed: a.g.mp_pet_feed_save() });
    reload.g.mp_pet_feed_read(peer);
    reload.global.mp_partner = peer;
    const packet = {};
    reload.g.mp_pet_feed_publish(packet);
    assert.equal(packet.pfed.a.ok, true);
    assert.equal(packet.pfed.a.farm, offer.farm);
    assert.equal(reload.consumed(), 0);
});

test('a saved pending offer ignores unrelated replies and returns a rejected treat once', () => {
    const giver = install(GUEST);
    const pending = { offer, item: { item_id: offer.item } };
    giver.g.mp_pet_feed_load({ pet_feed: { channel: CHANNEL, seq: 1, pending } });
    giver.g.mp_pet_feed_read(undefined);
    assert.deepEqual(plain(giver.global.mp_pet_feed.pending), pending);

    const owner = install(OWNER, false);
    owner.global.mp_partner = { player_id: GUEST, pfed: { v: 1, q: offer } };
    owner.g.mp_pet_feed_read(owner.global.mp_partner);
    const wire = { player_id: OWNER };
    owner.g.mp_pet_feed_publish(wire);

    giver.g.mp_pet_feed_read({ ...wire, player_id: GUEST });
    giver.g.mp_pet_feed_read({ ...wire, pfed: { v: 1, a: { ...wire.pfed.a, farm: 'another save' } } });
    assert.equal(giver.refunded.length, 0);
    giver.g.mp_pet_feed_read(wire);
    giver.g.mp_pet_feed_read(wire);
    assert.deepEqual(giver.refunded, [[offer.item, 1]]);
    assert.equal(giver.global.mp_pet_feed.pending, undefined);
});

test('load selects the receipt generation recorded in the current save before sync starts', () => {
    const owner = install(OWNER);
    const saved = { channel: CHANNEL, seq: 1, pending: undefined,
        decisions: { [`${GUEST}/${CHANNEL}`]: { to: GUEST, channel: CHANNEL, seq: 1, farm: '12345', ok: true } } };
    owner.g.mp_slot_generations = (savePath, kind) => {
        assert.equal(savePath, '/save/main');
        assert.equal(kind, 'petfeed');
        return [{ id: 'generation-1', data: saved }];
    };
    owner.g.T2R.read = (fact) => { assert.equal(fact, 'mt_pet_feed_generation'); return 'generation-1'; };
    owner.g.mp_slot_pick = (rows, id) => rows.find((row) => row.id === id)?.data;

    owner.g.mp_pet_feed_on_load({ save_path: '/save/main' });

    assert.deepEqual(plain(owner.global.mp_pet_feed.decisions), saved.decisions);
    assert.equal(owner.global.mp_pet_feed.candidates, undefined);
});

test('pending item restoration rejects unknown item ids and mismatched serialized identities', () => {
    const owner = install(OWNER);
    assert.equal(owner.g.mp_pet_feed_item({ item_id: 'unknown' }, 'unknown'), undefined);
    assert.equal(owner.g.mp_pet_feed_item({ item_id: 'cheese' }, 'milk'), undefined);
    assert.equal(owner.g.mp_pet_feed_item({ item_id: 'cheese' }, 'cheese').item_id, 'cheese');
});

test('new game reset drops the previous save receipt and pending item reservation', () => {
    const owner = install(OWNER);
    owner.global.mp_pet_feed = {
        channel: CHANNEL, seq: 1,
        pending: { offer, item: { item_id: 'cheese' } },
        decisions: { [`${GUEST}/${CHANNEL}`]: { to: GUEST, channel: CHANNEL, seq: 1, farm: '12345', ok: true } },
    };

    owner.g.mp_pet_feed_load(undefined);

    assert.equal(owner.global.mp_pet_feed.channel, '');
    assert.equal(owner.global.mp_pet_feed.seq, 0);
    assert.equal(owner.global.mp_pet_feed.pending, undefined);
    assert.deepEqual(plain(owner.global.mp_pet_feed.decisions), {});
});

test('the owner applies a supported treat once and refuses requests from a sleeping partner', () => {
    const feeds = [];
    const pet = {
        pet_kind: () => 'cat',
        feed: (item) => feeds.push(item.item_id),
        instance: { bark_emitter: { emit: () => {} }, create_animal_currency_dance: () => {} },
        positive_react_tango_event_name: () => 'pet-reaction',
    };
    const g = load(file, {
        mp_pet_packet: () => ({ touch: true, fed: false, x: 10, y: 20 }),
        mp_scene_id: () => '',
        mp_pet_pat_matches: () => true,
        try_string_to_item_id: (item) => item === 'cheese' ? 77 : undefined,
        LiveItem: function(item) { this.item_id = item; this.prototype = { pet_treat: { tier: 1, pet_kinds: { cat: true } } }; },
        PET: pet,
        CURRENT_LOCATION_ID: 4,
        CURRENT_DYN_INDEX: undefined,
        CALENDAR: { time: 3 },
        BarkId: { Music: 1 }, BarkType: { Thought: 2 },
        SETTINGS: { get: () => false }, TANGO: { play: () => {} }, mp_prog_err: () => {},
    }, ['mp_pet_feed_apply_offer']);
    const request = { to: OWNER, farm: '12345', channel: CHANNEL, seq: 1, item: 'cheese', day: 3, loc: 4, di: -1 };

    assert.equal(g.mp_pet_feed_apply_offer(request, { zz: true }), false);
    assert.equal(g.mp_pet_feed_apply_offer(request, { zz: false }), true);
    assert.deepEqual(feeds, [77]);
    assert.equal(pet.has_eaten, true);
    assert.equal(g.mp_pet_feed_apply_offer({ ...request, item: 'unknown' }, { zz: false }), false);
    assert.deepEqual(feeds, [77]);
});
