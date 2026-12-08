// The two shops of the example village (scaffold: AP3 sets the stock, the opening hours and the conditions). Data: fiddle/stores.toml.
//   zz_mt_kraemer  grocer: own herb, stew, bread        zz_mt_schmied  smith: own crystal, ingot
#macro obj_mp_xf_stand object("obj_mp_xf_stand")
#macro MPL_STORE_DEFAULT "zz_mt_kraemer"

function mp_xl_open(_store = MPL_STORE_DEFAULT) { ANCHOR.spawn_menu(Menu.Store, string_to_store(_store)); }

// Lab: open|close|status of a shop menu.
function mp_xl_shop(_op = "open", _store = MPL_STORE_DEFAULT) {
    if _op == "open" { mp_xl_open(_store); }
    var _m = ANCHOR.get_menu(Menu.Store);
    if _m == undefined { return { open: false }; }
    if _op == "close" { _m.close(); return { open: false }; }
    return { open: true, cats: array_length(_m.categories ?? []) };
}

function mp_xl_lab_register() {
    mmapi_debug_register_fn("mp_xl_shop", mp_xl_shop, { description: "ext shops: open|close|status (op, store zz_mt_kraemer|zz_mt_schmied)" });
}
