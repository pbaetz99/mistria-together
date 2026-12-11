// Each save owns its PET. The packet carries its current pose, while the
// receiver resolves the art using a separate Pet that has no game instance.
function mp_pet_room_ok() {
    if !instance_exists(obj_ari) || CURRENT_LOCATION_ID == LocationId.Dungeon { return false; }
    return !mp_local_only() && !array_contains(MP_SOLO_SCENES, mp_scene_id());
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
    };
}

function mp_pet_packet_ok(_p, _di) {
    if !is_struct(_p) { return false; }
    return _p[$ "di"] == _di && is_string(_p[$ "v"]) && is_string(_p[$ "an"])
        && is_real(_p[$ "cd"]) && _p.cd >= 0 && _p.cd <= 3 && floor(_p.cd) == _p.cd
        && is_real(_p[$ "x"]) && abs(_p.x) < 1000000 && is_real(_p[$ "y"]) && abs(_p.y) < 1000000
        && is_real(_p[$ "f"]) && _p.f >= 0 && _p.f < 1000;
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
    var _ghost = instance_find(obj_mp_pet, 0);
    if instance_exists(_ghost) && _ghost.mp_peer != _pid {
        instance_destroy(_ghost);
        _ghost = noone;
    }
    if !instance_exists(_ghost) {
        _ghost = instance_create_depth(_p.x, _p.y, get_instance_depth(_p.y), obj_mp_pet);
        _ghost.mp_peer = _pid;
    }
    _ghost.mp_pose = _p;
}
