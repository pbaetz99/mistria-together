#macro obj_mp_pet object("obj_mp_pet")

// Each save owns its PET. The packet carries its current pose, while the
// receiver resolves the art using a separate Pet that has no game instance.
#macro MP_PET_PAT_REACH 56
#macro MP_PET_PAT_RETRY_MS 1000
#macro MP_PET_APART 20 // px: about one pet body

function mp_pet_room_ok() {
    if !instance_exists(obj_ari) || CURRENT_LOCATION_ID == LocationId.Dungeon { return false; }
    return !mp_local_only() && !mp_scene_solo(mp_scene_id());
}

function mp_pet_packet() {
    if !mp_pet_room_ok() || PET == undefined || !instance_exists(obj_pet) || !PET.unlocked() { return undefined; }
    var _p = PET.instance;
    if !instance_exists(_p) || _p.me != PET { return undefined; }
    var _held = _p.fsm.current_state_id() == PetState.Held;
    if !_held && !_p.visible { return undefined; }
    return {
        v: PET.variant, c: PET.cosmetic ?? "", an: PET.animation, cd: PET.cardinality,
        x: round(_p.x * 4) / 4, y: round(_p.y * 4) / 4,
        f: floor(_p.image_index), h: _held, di: CURRENT_DYN_INDEX ?? -1,
        pat: PET.has_been_pat, fed: PET.has_eaten, feed_farm: mp_ich_save_ident(),
        touch: !_held && _p.fsm.current_state_id() != PetState.UsingToy
            && (!PET.job_active || PET.job == PetJob.None),
    };
}

function mp_pet_packet_ok(_p, _di) {
    if !is_struct(_p) { return false; }
    return _p[$ "di"] == _di && typeof(_p[$ "h"]) == "bool" && is_string(_p[$ "v"]) && is_string(_p[$ "an"])
        && is_real(_p[$ "cd"]) && _p.cd >= 0 && _p.cd <= 3 && floor(_p.cd) == _p.cd
        && is_real(_p[$ "x"]) && abs(_p.x) < 1000000 && is_real(_p[$ "y"]) && abs(_p.y) < 1000000
        && is_real(_p[$ "f"]) && _p.f >= 0 && _p.f < 1000;
}

// Both games put their pet on the same native spot (bed, dish, job post, farm door: obj_pet.gml default_initialization),
// so the partner's pet would stand inside the own one: it steps aside, the own pet keeps the spot the game gave it.
function mp_pet_apart(_x, _y, _ox, _oy) {
    if point_distance(_x, _y, _ox, _oy) >= MP_PET_APART { return _x; }
    return _x >= _ox ? _ox + MP_PET_APART : _ox - MP_PET_APART;
}

// The world copy sets the clock (MpWorld mp_world_apply); the pet's day plan still holds the time her own save was left at.
// Forward the game's tick catches up itself (Game.gml pet_update_at_time, job rewards included); backward it never does
// (a save left at night keeps the pet indoors all day): plan it for the new time as loading does (LoadGame.gml:447).
function mp_pet_retime() {
    if PET != undefined && PET.unlocked() && time_to_pet_management(CLOCK.time) < PET.management {
        PET.deserialize(PET.serialize(), CLOCK.time);
    }
}

function mp_pet_clear() {
    with obj_mp_pet { instance_destroy(); }
}

function mp_pet_remote(_s) {
    var _p = is_struct(_s) ? _s[$ "pet"] : undefined;
    if !is_struct(_p) || !mp_pet_room_ok() || _s[$ "location_id"] != CURRENT_LOCATION_ID
        || !mp_pet_packet_ok(_p, CURRENT_DYN_INDEX ?? -1) || PET_PROTOTYPE == undefined
        || !PET_PROTOTYPE.variants.contains_key(_p.v) {
        mp_pet_clear();
        return;
    }

    var _pid = string(_s[$ "player_id"]);
    var _ghost = instance_number(obj_mp_pet) > 0 ? instance_find(obj_mp_pet, 0) : undefined; // instance_find gives undefined, and instance_exists(undefined) throws
    if _ghost != undefined && _ghost.mp_peer != _pid {
        instance_destroy(_ghost);
        _ghost = undefined;
    }
    if _ghost == undefined {
        _ghost = instance_create_depth(_p.x, _p.y, get_instance_depth(_p.y), obj_mp_pet);
        _ghost.mp_peer = _pid;
    }
    _ghost.mp_pose = _p;
}

function mp_pet_can_pat(_ghost) {
    var _p = _ghost.mp_pose;
    return _ghost.visible && is_struct(_p) && _p[$ "touch"] == true && _p[$ "pat"] != true
        && current_time() >= _ghost.mp_pat_retry && mp_pet_room_ok() && mp_scene_id() == ""
        && mp_partner_awake() && ari_can_talk() && ARI.held_animal_id == undefined && !obj_ari.is_mounted();
}

function mp_pet_pat(_ghost) {
    if !mp_pet_can_pat(_ghost) { return; }
    _ghost.mp_pat_retry = current_time() + MP_PET_PAT_RETRY_MS;
    mp_emit_event({ k: "pet_pat", to: _ghost.mp_peer, day: CALENDAR.time });
}

function mp_pet_pat_matches(_ev, _peer, _room, _interior, _day, _x, _y) {
    if (!is_struct(_peer) || _ev[$ "day"] != _day || _peer[$ "location_id"] != _room
        || _ev[$ "loc"] != _room || (_ev[$ "di"] ?? -1) != _interior || (_peer[$ "di"] ?? -1) != _interior
        || !is_real(_peer[$ "x"]) || !is_real(_peer[$ "y"])) { return false; }
    return point_distance(_peer.x, _peer.y, _x, _y) <= MP_PET_PAT_REACH + MP_PET_APART; // her puppet may stand aside (mp_pet_apart)
}

function mp_pet_on_pat(_ev, _pid) {
    if _ev[$ "to"] != mp_client_id() || mp_scene_id() != "" { return; }
    var _pet = mp_pet_packet();
    if _pet == undefined || !_pet.touch || _pet.pat { return; }
    var _peer = global.mp_partner;
    if !is_struct(_peer) || string(_peer[$ "player_id"]) != _pid || _peer[$ "zz"] == true { return; }
    if !mp_pet_pat_matches(_ev, _peer, CURRENT_LOCATION_ID, CURRENT_DYN_INDEX ?? -1, CALENDAR.time, _pet.x, _pet.y) { return; }
    // Same native method the owner's interaction calls. The game sets the
    // day's flag before any second interaction can add hearts again.
    PET.instance.on_pet();
}
