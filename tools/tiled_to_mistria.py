#!/usr/bin/env python3
"""Tiled JSON map (16-px tiles, guide docs/KARTEN-FORMAT-TILED.md) -> MOMI mod folder with a new Mistria room + location.

usage: tiled_to_mistria.py MAP.tmj OUTDIR NAME [--door NAME=DEST[:KEY[:DIR]]]... [--outdoor] [--palette 1=2859,2=2857,...]
Writes OUTDIR/{manifest.json, tiled/rooms/MtArea/rm_NAME.tmx + .meta.toml, momi/locations/NAME.toml}.
Layers: Ground->Level_0_Floor_A, Decor_Below->Level_0_Floor_D_details, Decor_Above->Level_1_Treetop (all exteriors tileset),
Collision (any tile) -> Tiles_Collision 1507, else 1504. Doors rectangles -> obj_roomtransition, Spawn 'start' -> safe_position.
Map page (key M): own tab + page sprite spr_ui_map_<name> (339x179, kartenseite.png next to the map, else a placeholder drawn from Ground),
tab icon, tab_order fiddle patch, hubs (obj_map_node) from the optional point layer MapHubs, else centre + start.
States (slice 1): tile layer State_<Name>_<Broken|Fixed> -> Level_0_Floor_D_details_<Name>_<Variant> (visual swap), tile layer StateCol_<Name>_Fixed (any tile = blocked,
empty = free) -> hidden Tiles_Collision_<Name>_Fixed. --state NAME=location:fact:x0,y0,x1,y1 (8-px cells) writes fiddle/world_mod.toml: while the world fact is true the Fixed
layers show, the Broken ones go and the collision inside the area is replaced by the StateCol layer (setup_room.gml:196-282). --extra-tab keeps other own pages in the tab order.
shortcut: only the game's own exteriors tileset (palette maps our tile ids to its gids), own PNG not installed; upgrade after the GmTileset test.
"""
import argparse, hashlib, json, re, struct, sys, zlib
from pathlib import Path

HEADER = """<?xml version="1.0" encoding="UTF-8"?>
<map version="1.10" tiledversion="1.12.1" orientation="orthogonal" renderorder="right-down" width="{w}" height="{h}" tilewidth="8" tileheight="8" infinite="0" backgroundcolor="#50cf8f" nextlayerid="{nl}" nextobjectid="{no}">
"""
TILESETS = [(1, "__gm_import.tsx"), (1504, "tile_sets/__META/tile_collision_info.tsx"), (1511, "tile_sets/__META/tile_fish_size.tsx"),
 (1516, "tile_sets/tile_footsteps.tsx"), (1660, "tile_sets/__META/tile_forces.tsx"), (1714, "tile_sets/tile_grass_rules.tsx"),
 (1721, "tile_sets/Farm/tile_grassautotile_spring.tsx"), (1769, "tile_sets/_GENERIC/tile_main_exteriors_shadows.tsx"),
 (2793, "tile_sets/_GENERIC/tile_main_exteriors_spring.tsx"), (6889, "tile_sets/_GENERIC/tile_main_exteriors_water_spring.tsx"),
 (28729, "tile_sets/__META/tile_pathfinding.tsx"), (28735, "tile_sets/tile_priority_objects.tsx"), (28903, "tile_sets/__META/tile_rules.tsx"),
 (28923, "tile_sets/Farm/tile_soil_spring.tsx"), (28971, "tile_sets/Farm/tile_soil_wet_spring.tsx")]
EXT = ("8b076fb1615e63dc", "c26b7129b9f84c96")  # exteriors tileset animation + tileset asset id (rm_narrows)
COLL = ("d5b5e9552171fe70", "b29026a2ad0be741")
COLL_FREE, COLL_BLOCK = 1504, 1507
PALETTE = {1: 2859, 2: 2857, 3: 2999, 4: 2869, 5: 2859, 6: 2857}  # spike tileset: grass, sand, rock, water, grass, dirt
# (layer name in the game, our layer name, animation id, tileset id, tile_size, empty gid)
FLOOR_LAYERS = [("Level_0_Floor_A", "Ground") + EXT + (16,), ("Level_0_Floor_D_details", "Decor_Below") + EXT + (16,)]
TOP_LAYERS = [("Level_1_Treetop", "Decor_Above") + EXT + (16,)]
SHADOWS = ("a2ff959ef550efd7", "ea9db02a78ef4409")  # empty layer; the game looks up the depth of Level_0_FloorSprites / Level_0_Shadows (get_floor_depth)
META_LAYERS = [("FootstepTiles", "9b6388374855b54b", "5fc72aa2902dea7", 16, 0),
               ("Tiles_Forces", "f17d1b45bb73e182", "74f9b4b6babbfd35", 16, 0), ("Tiles_Rules", "f525790c1101b1a1", "a3b6ca91b299d4f5", 8, 0),
               ("Pathfinding", "6d2460f008fb99d4", "264fe6c9523400a1", 8, 0)]

PAGE_W, PAGE_H = 339, 179  # spr_ui_map_* of the game (measured), the grid of spr_ui_map_grid is 20 px
TAB_ORDER = ["farm", "town", "narrows", "haydens_farm", "beach", "western_ruins", "summit", "eastern_road", "deep_woods", "dragonsworn_glade"]
BG, GRIDLINE, SAND, RIM = (153, 155, 119), (138, 136, 102), (228, 217, 179), (158, 119, 90)  # colours sampled from spr_ui_map_farm
PAGE_COLORS = {1: (210, 202, 163), 2: SAND, 3: (166, 155, 139), 4: (150, 172, 168), 5: (210, 202, 163), 6: (194, 145, 104)}  # per palette key
PAGE_MARGIN = 14  # px between the island and the page edge

def png_bytes(w, h, px):
    """RGBA PNG from px[y][x] = (r, g, b[, a]); stdlib only."""
    raw = b"".join(b"\0" + b"".join(bytes(c + (255,) if len(c) == 3 else c) for c in row) for row in px)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")

def island_rect(w, h):
    """Where the map lies on the page (x0, y0, iw, ih): fitted, centred, aspect kept."""
    k = min((PAGE_W - 2 * PAGE_MARGIN) / w, (PAGE_H - 2 * PAGE_MARGIN) / h)
    iw, ih = int(w * k), int(h * k)
    return (PAGE_W - iw) // 2, (PAGE_H - ih) // 2, iw, ih

def page_png(m, palette_key):
    """Placeholder page: grid ground like the game's pages, the Ground layer shrunk to an island with a sand ring and a brown rim."""
    w, h = m["width"], m["height"]
    x0, y0, iw, ih = island_rect(w, h)
    g = next(l for l in m["layers"] if l["name"] == "Ground")["data"]
    first = m["tilesets"][0]["firstgid"]
    px = [[GRIDLINE if (x % 20 == 19 or y % 20 == 19) else BG for x in range(PAGE_W)] for y in range(PAGE_H)]
    for y in range(y0 - 3, y0 + ih + 3):
        for x in range(x0 - 3, x0 + iw + 3):
            inside = x0 <= x < x0 + iw and y0 <= y < y0 + ih
            if inside:
                px[y][x] = PAGE_COLORS.get(palette_key(g[((y - y0) * h // ih) * w + (x - x0) * w // iw] - first + 1), PAGE_COLORS[1])
            else:
                edge = x in (x0 - 3, x0 + iw + 2) or y in (y0 - 3, y0 + ih + 2)
                px[y][x] = RIM if edge else SAND
    return png_bytes(PAGE_W, PAGE_H, px)

def tab_icon_png():
    """18x17 tab icon in the game's style (black outline, flat colours): a hill with a sun. Own art, replace by a PNG of the same size."""
    pal = {".": (0, 0, 0, 0), "B": (36, 28, 24, 255), "S": (120, 170, 190, 255), "Y": (240, 205, 90, 255), "G": (110, 160, 80, 255), "D": (80, 120, 60, 255)}
    rows = ["..BBBBBBBBBBBBBB..", ".BSSSSSSSSSSSSSSB.", "BSSSSSSSSSSSSSSSSB", "BSSSSSSSSSSSYYSSSB", "BSSSSSSSSSSSYYSSSB", "BSSSSSSSSSSSSSSSSB",
            "BSSSSSGGGSSSSSSSSB", "BSSSSGGGGGSSSSSSSB", "BSSSGGGGGGGGSSSSSB", "BSSGGGGGGGGGGSSSSB", "BSGGGGGGGGGGGGSSSB", "BGGGGGGGGGGGGGGGGB",
            "BGGDGGGGGGGDGGGGGB", "BGGGGGGGGGGGGGGGGB", "BDGGGGGDGGGGGGGDGB", ".BGGGGGGGGGGGGGGB.", "..BBBBBBBBBBBBBB.."]
    return png_bytes(18, 17, [[pal[c] for c in r] for r in rows])

def sprite_files(out, name, png, w, h):
    """Animation asset spr_<name>.png + .meta.toml (mirrors the game's animations/ layout, atlas UI)."""
    d = out / "animations/MtArea"; d.mkdir(parents=True, exist_ok=True)
    (d / f"spr_{name}.png").write_bytes(png)
    sid = hashlib.sha256(("spr_" + name).encode()).hexdigest()[:16]
    (d / f"spr_{name}.meta.toml").write_text(f'[meta_properties]\nid = "{sid}"\nasset_kind = "Animation"\n\n[asset_properties]\nframe_size = [{w}, {h}]\natlas = "UI"\n')

def png_size(b):
    assert b[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    return struct.unpack(">II", b[16:24])

def map_hubs(m, spawn):
    """Hubs of the map page: points of the optional object layer MapHubs, else the middle of the map and the start point. -> [(room x, room y)]"""
    layer = [l for l in m["layers"] if l["type"] == "objectgroup" and l["name"] == "MapHubs"]
    pts = [(int(o["x"]), int(o["y"])) for l in layer for o in l["objects"] if o.get("point")]
    assert all(0 <= x < m["width"] * 16 and 0 <= y < m["height"] * 16 for x, y in pts), f"MapHubs point outside the map: {pts}"
    if layer and not pts: print("warning: layer MapHubs has no point objects, using the default hubs")
    return pts or [(m["width"] * 8, m["height"] * 8), spawn]

def hubs_xml(m, hubs, lid):
    x0, y0, iw, ih = island_rect(m["width"], m["height"])
    objs = "".join(
        f'  <object id="{1000 + i}" template="../../templates/meta/obj_map_node.tx" type="obj_map_node" x="{x}" y="{y}">\n   <properties>\n'
        f'    <property name="asset_x" type="float" value="{x0 + x * iw // (m["width"] * 16)}"/>\n    <property name="asset_y" type="float" value="{y0 + y * ih // (m["height"] * 16)}"/>\n'
        f'   </properties>\n  </object>\n' for i, (x, y) in enumerate(hubs))
    return f' <objectgroup draworder="index" id="{lid}" name="MapHubs">\n{objs} </objectgroup>\n'

def grid8(w, h, cell, size):
    """CSV rows for a layer on the 8-px grid; cell(tx, ty)->gid in 16-px tiles. size 16: even cells only, size 8: every cell."""
    rows = []
    for y in range(h * 2):
        row = []
        for x in range(w * 2):
            row.append(cell(x // 2, y // 2) if size == 8 or (x % 2 == 0 and y % 2 == 0) else 0)
        rows.append(",".join(map(str, row)))
    return ",\n".join(rows)

def layer_xml(i, name, aid, tid, size, w, h, csv, hidden=False):
    return (f' <layer id="{i}" name="{name}" width="{w * 2}" height="{h * 2}"{" visible=\"0\"" if hidden else ""}>\n  <properties>\n'
            f'   <property name="maybe_animation_id" value="{aid}"/>\n   <property name="maybe_tileset_id" value="{tid}"/>\n'
            f'   <property name="tile_size" type="int" value="{size}"/>\n  </properties>\n  <data encoding="csv">\n{csv}\n</data>\n </layer>\n')

TRELLIS_KINDS = ("default", "door", "camera", "prop", "seat", "chest", "item_display")

def trellis_xml(m, lid):
    """Triggers (point objects with a name) -> TrellisPoints objects, the game's own point type. Optional custom property kind
    (default|door|camera|prop|seat|chest|item_display) picks the template, direction (0-3) the facing. Found in the game by
    trellis_point_location_position("<location>/<name>")."""
    pts = []
    for ol in m["layers"]:
        if ol["type"] != "objectgroup" or ol["name"] != "Triggers": continue
        for o in ol["objects"]:
            if not o.get("name"): sys.exit("Triggers: every point needs a name")
            props = {p["name"]: p["value"] for p in o.get("properties", [])}
            kind = props.get("kind", "default")
            if kind not in TRELLIS_KINDS: sys.exit(f"Triggers {o['name']}: kind {kind} unknown")
            pts.append((o, kind, props.get("direction")))
    names = [o["name"] for o, _, _ in pts]
    if len(names) != len(set(names)): sys.exit("Triggers: duplicate point name")
    body = ""
    for o, kind, d in pts:
        body += (f'  <object id="{o["id"] + 2000}" template="../../templates/meta/obj_trellis_point_{kind}.tx" name="{o["name"]}" type="obj_trellis_point_{kind}" x="{int(o["x"])}" y="{int(o["y"])}"'
                 + (f'>\n   <properties>\n    <property name="direction" type="int" propertytype="Cardinal" value="{int(d)}"/>\n   </properties>\n  </object>\n' if d is not None else "/>\n"))
    return f' <objectgroup draworder="index" id="{lid}" name="TrellisPoints"' + (f'>\n{body} </objectgroup>\n' if body else "/>\n")

STATE_RE = re.compile(r"^State_([A-Za-z0-9]+)_(Broken|Fixed)$")
STATECOL_RE = re.compile(r"^StateCol_([A-Za-z0-9]+)_Fixed$")

def convert(m, name, doors, outdoor, palette, ctx=None):
    """ctx (the extension kit, ext-kit/werkzeuge/kit/karten.py): raw = layer data already holds the game's gids (no palette);
    floor / top = [(game layer, our layer, animation id, tileset id, tile size)]; tilesets = [(firstgid, source)] of the room file."""
    ctx = ctx or {}
    raw = ctx.get("raw")
    floor_layers, top_layers = ctx.get("floor", FLOOR_LAYERS), ctx.get("top", TOP_LAYERS)
    w, h = m["width"], m["height"]
    assert m["tilewidth"] == 16 and m["tileheight"] == 16 and not m.get("infinite"), "16-px, finite map required"
    first = 1 if raw else m["tilesets"][0]["firstgid"]
    lay = {l["name"]: l for l in m["layers"]}
    for need in ("Ground", "Collision"):
        if need not in lay: sys.exit(f"layer {need} missing")
    def tile_cell(l, mapper):
        d = l["data"] if l else [0] * (w * h)
        return lambda x, y: mapper(d[y * w + x] if raw else d[y * w + x] - first + 1 if d[y * w + x] else 0)
    ground = lay["Ground"]["data"]
    assert all(ground), "Ground has gaps"
    out = [HEADER.format(w=w * 2, h=h * 2, nl=30, no=1100)]
    out += [f' <tileset firstgid="{g}" source="../../{s}"/>\n' for g, s in ctx.get("tilesets", TILESETS)]
    lid = 2
    pal = (lambda t: t) if raw else (lambda t: palette.get(t, 0) if t else 0)
    def tiles(layers):
        nonlocal lid
        for gname, ours, aid, tid, size in layers:
            out.append(layer_xml(lid, gname, aid, tid, size, w, h, grid8(w, h, tile_cell(lay.get(ours), pal), size))); lid += 1
    def group(name):
        nonlocal lid
        out.append(' <objectgroup draworder="index" id="%d" name="%s"/>\n' % (lid, name)); lid += 1
    tiles(floor_layers); group("Level_0_FloorSprites")
    out.append(layer_xml(lid, "Level_0_Shadows", *SHADOWS, 16, w, h, grid8(w, h, lambda x, y: 0, 16))); lid += 1
    group("Level_0_Assets")
    out.append(layer_xml(lid, "PriorityObjects", "c17a3f663f237941", "6517ec72c0df75c4", 16, w, h, grid8(w, h, lambda x, y: 0, 16))); lid += 1
    tiles(top_layers); group("Instances")
    for l in m["layers"]:  # state layers: visual swap (visible both in the file, setup_room hides the one that does not apply)
        sm = STATE_RE.match(l["name"])
        if sm and l["type"] == "tilelayer":
            gname = f"Level_0_Floor_D_details_{sm[1]}_{sm[2]}"
            out.append(layer_xml(lid, gname, *ctx.get("state_ids", {}).get(l["name"], EXT), 16, w, h, grid8(w, h, tile_cell(l, pal), 16))); lid += 1
    col = lay["Collision"]["data"]
    out.append(layer_xml(lid, "Tiles_Collision", *COLL, 8, w, h, grid8(w, h, lambda x, y: COLL_BLOCK if col[y * w + x] else COLL_FREE, 8), hidden=True)); lid += 1
    for l in m["layers"]:  # collision of the Fixed state: blocked = 3 (1507), free = 0 (1504), hidden like Tiles_Collision
        cm = STATECOL_RE.match(l["name"])
        if cm and l["type"] == "tilelayer":
            d = l["data"]
            out.append(layer_xml(lid, f"Tiles_Collision_{cm[1]}_Fixed", *COLL, 8, w, h, grid8(w, h, lambda x, y, d=d: COLL_BLOCK if d[y * w + x] else COLL_FREE, 8), hidden=True)); lid += 1
    for gname, aid, tid, size, empty in META_LAYERS:
        out.append(layer_xml(lid, gname, aid, tid, size, w, h, grid8(w, h, lambda x, y: empty, size), hidden=True)); lid += 1
    out.append(f' <objectgroup draworder="index" id="{lid}" name="Meta">\n'); lid += 1
    spawn = None
    for ol in m["layers"]:
        if ol["type"] != "objectgroup": continue
        for o in ol["objects"]:
            if ol["name"] == "Spawn" and o["name"] == "start": spawn = (int(o["x"]), int(o["y"]))
            if ol["name"] == "Doors":
                dest, key, dr = (doors.get(o["name"]) or sys.exit(f"door {o['name']}: no --door"))
                out.append(f'  <object id="{o["id"] + 1}" template="../../templates/obj_roomtransition.tx" type="obj_roomtransition" x="{int(o["x"])}" y="{int(o["y"]) + int(o["height"])}" width="{int(o["width"])}" height="{int(o["height"])}">\n   <properties>\n'
                           f'    <property name="destination_id" propertytype="LocationId" value="{dest}"/>\n'
                           + (f'    <property name="player_direction" type="int" value="{dr}"/>\n' if dr is not None else "")
                           + (f'    <property name="specific_key" value="{key}"/>\n' if key else "") + "   </properties>\n  </object>\n")
    spawn = spawn or (w * 8, h * 8)
    out.append(' </objectgroup>\n')
    hubs = map_hubs(m, spawn)
    out.append(hubs_xml(m, hubs, lid)); lid += 1
    out.append(trellis_xml(m, lid))
    out.append("</map>\n")
    return "".join(out), spawn

def main():
    a = argparse.ArgumentParser(); a.add_argument("map"); a.add_argument("out"); a.add_argument("name")
    a.add_argument("--door", action="append", default=[]); a.add_argument("--outdoor", action="store_true"); a.add_argument("--palette", default=""); a.add_argument("--title", default="Test Area"); a.add_argument("--state", action="append", default=[], help="NAME=location:fact:x0,y0,x1,y1 -> fiddle/world_mod.toml entry zz_mt_<name_lower>"); a.add_argument("--extra-tab", action="append", default=[], help="other own map page kept in the tab order (before this one)"); a.add_argument("--map-location", default=None, help="page of the map menu; default: its own page (tab + kartenseite.png)")
    a = a.parse_args()
    doors = {}
    for d in a.door:
        n, v = d.split("=", 1); p = (v.split(":") + [None, None])[:3]
        doors[n] = (p[0], p[1] or None, int(p[2]) if p[2] else None)
    pal = dict(PALETTE); pal.update({int(k): int(v) for k, v in (s.split("=") for s in a.palette.split(",") if s)})
    m = json.loads(Path(a.map).read_text())
    tmx, (sx, sy) = convert(m, a.name, doors, a.outdoor, pal)
    o = Path(a.out); rd = o / "tiled/rooms/MtArea"; rd.mkdir(parents=True, exist_ok=True); (o / "momi/locations").mkdir(parents=True, exist_ok=True)
    (rd / f"rm_{a.name}.tmx").write_text(tmx)
    rid = hashlib.sha256(a.name.encode()).hexdigest()[:15]
    (rd / f"rm_{a.name}.meta.toml").write_text(f'[meta_properties]\nid = "{rid}"\nasset_kind = "MistriaRoom"\n\n[asset_properties]\n')
    (o / "momi/locations" / f"{a.name}.toml").write_text(
        f'[{a.name}]\n\tname = "{a.title}"\n\toutdoor = {str(a.outdoor).lower()}\n\tserializable = true\n\tmap_location = "{a.map_location or a.name}"\n\tforageables = 0\n\tbugs = 0\n\treset_every_night = true\n\tsafe_position = [{sx}, {sy}]\n')
    if not a.map_location:  # own map page: sprite, tab icon, tab order
        own = Path(a.map).with_name("kartenseite.png")
        page = own.read_bytes() if own.exists() else page_png(m, lambda t: t)
        assert png_size(page) == (PAGE_W, PAGE_H), f"kartenseite.png must be {PAGE_W}x{PAGE_H}, is {png_size(page)}"
        print(f"map page {PAGE_W}x{PAGE_H}: the map (hub points) lies at x,y,w,h = {island_rect(m['width'], m['height'])} on the page; a self-drawn kartenseite.png must put the map there")
        sprite_files(o, "ui_map_" + a.name, page, PAGE_W, PAGE_H)
        sprite_files(o, "ui_map_tab_icon_" + a.name, tab_icon_png(), 18, 17)
        (o / "fiddle/ui/menus").mkdir(parents=True, exist_ok=True)
        (o / "fiddle/ui/menus/sub_menus.toml").write_text("[map]\n\ttab_order = [\n" + "".join(f'\t\t"{t}",\n' for t in TAB_ORDER + a.extra_tab + [a.name]) + "\t]\n")
    if a.state: write_world_mod(o, m, a.state)
    mf = o / "manifest.json"
    mf.write_text(json.dumps({"manifestVersion": 1, "name": "MtArea", "author": "MpLab", "version": "0.1.0", "minInstallerVersion": "0.18.0"}, indent=1))
    print(f"wrote {rd / ('rm_' + a.name + '.tmx')} ({w_h(tmx)}), safe_position {sx},{sy}")

def write_world_mod(o, m, states):
    """One world_mod entry per --state; the layer names must exist in the map (State_<Name>_Broken/Fixed, StateCol_<Name>_Fixed)."""
    names = {l["name"] for l in m["layers"]}
    body = ""
    for st in states:
        nm, rest = st.split("=", 1); loc, fact, area = rest.split(":")
        for need in (f"State_{nm}_Broken", f"State_{nm}_Fixed", f"StateCol_{nm}_Fixed"):
            if need not in names: sys.exit(f"--state {nm}: layer {need} missing in the map")
        v = f"Level_0_Floor_D_details_{nm}_"
        body += (f'[zz_mt_{nm.lower()}]\n\tlocation_id = "{loc}"\n\trequirements.world_fact_is.{fact} = true\n'
                 f'\tcollision_edit = {{ name = "{nm}_Fixed", replacement_area = [{area}] }}\n\tlayer_additions = ["{v}Fixed"]\n\tlayer_removals = ["{v}Broken"]\n\n')
    (o / "fiddle").mkdir(parents=True, exist_ok=True)
    (o / "fiddle/world_mod.toml").write_text(body)

def w_h(t): return t.split('width="')[1].split('"')[0] + "x" + t.split('height="')[1].split('"')[0] + " cells"

if __name__ == "__main__": main()
