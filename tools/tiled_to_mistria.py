#!/usr/bin/env python3
"""Tiled JSON map (16-px tiles, guide docs/KARTEN-FORMAT-TILED.md) -> MOMI mod folder with a new Mistria room + location.

usage: tiled_to_mistria.py MAP.tmj OUTDIR NAME [--door NAME=DEST[:KEY[:DIR]]]... [--outdoor] [--palette 1=2859,2=2857,...]
Writes OUTDIR/{manifest.json, tiled/rooms/MtArea/rm_NAME.tmx + .meta.toml, momi/locations/NAME.toml}.
Layers: Ground->Level_0_Floor_A, Decor_Below->Level_0_Floor_D_details, Decor_Above->Level_1_Treetop (all exteriors tileset),
Collision (any tile) -> Tiles_Collision 1507, else 1504. Doors rectangles -> obj_roomtransition, Spawn 'start' -> safe_position.
shortcut: only the game's own exteriors tileset (palette maps our tile ids to its gids), own PNG not installed; upgrade after the GmTileset test.
"""
import argparse, hashlib, json, sys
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

def convert(m, name, doors, outdoor, palette):
    w, h = m["width"], m["height"]
    assert m["tilewidth"] == 16 and m["tileheight"] == 16 and not m.get("infinite"), "16-px, finite map required"
    ts = m["tilesets"][0]; first = ts["firstgid"]
    lay = {l["name"]: l for l in m["layers"]}
    for need in ("Ground", "Collision"):
        if need not in lay: sys.exit(f"layer {need} missing")
    def tile_cell(l, mapper):
        d = l["data"] if l else [0] * (w * h)
        return lambda x, y: mapper(d[y * w + x] - first + 1 if d[y * w + x] else 0)
    ground = lay["Ground"]["data"]
    assert all(ground), "Ground has gaps"
    out = [HEADER.format(w=w * 2, h=h * 2, nl=30, no=len(doors) + 2)]
    out += [f' <tileset firstgid="{g}" source="../../{s}"/>\n' for g, s in TILESETS]
    lid = 2
    pal = lambda t: palette.get(t, 0) if t else 0
    def tiles(layers):
        nonlocal lid
        for gname, ours, aid, tid, size in layers:
            out.append(layer_xml(lid, gname, aid, tid, size, w, h, grid8(w, h, tile_cell(lay.get(ours), pal), size))); lid += 1
    def group(name):
        nonlocal lid
        out.append(' <objectgroup draworder="index" id="%d" name="%s"/>\n' % (lid, name)); lid += 1
    tiles(FLOOR_LAYERS); group("Level_0_FloorSprites")
    out.append(layer_xml(lid, "Level_0_Shadows", *SHADOWS, 16, w, h, grid8(w, h, lambda x, y: 0, 16))); lid += 1
    group("Level_0_Assets")
    out.append(layer_xml(lid, "PriorityObjects", "c17a3f663f237941", "6517ec72c0df75c4", 16, w, h, grid8(w, h, lambda x, y: 0, 16))); lid += 1
    tiles(TOP_LAYERS); group("Instances")
    col = lay["Collision"]["data"]
    out.append(layer_xml(lid, "Tiles_Collision", *COLL, 8, w, h, grid8(w, h, lambda x, y: COLL_BLOCK if col[y * w + x] else COLL_FREE, 8), hidden=True)); lid += 1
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
    out.append(' </objectgroup>\n <objectgroup draworder="index" id="%d" name="TrellisPoints"/>\n</map>\n' % lid)
    return "".join(out), spawn or (w * 8, h * 8)

def main():
    a = argparse.ArgumentParser(); a.add_argument("map"); a.add_argument("out"); a.add_argument("name")
    a.add_argument("--door", action="append", default=[]); a.add_argument("--outdoor", action="store_true"); a.add_argument("--palette", default=""); a.add_argument("--map-location", default="farm"); a.add_argument("--title", default="Test Area")
    a = a.parse_args()
    doors = {}
    for d in a.door:
        n, v = d.split("=", 1); p = (v.split(":") + [None, None])[:3]
        doors[n] = (p[0], p[1] or None, int(p[2]) if p[2] else None)
    pal = dict(PALETTE); pal.update({int(k): int(v) for k, v in (s.split("=") for s in a.palette.split(",") if s)})
    tmx, (sx, sy) = convert(json.loads(Path(a.map).read_text()), a.name, doors, a.outdoor, pal)
    o = Path(a.out); rd = o / "tiled/rooms/MtArea"; rd.mkdir(parents=True, exist_ok=True); (o / "momi/locations").mkdir(parents=True, exist_ok=True)
    (rd / f"rm_{a.name}.tmx").write_text(tmx)
    rid = hashlib.sha256(a.name.encode()).hexdigest()[:15]
    (rd / f"rm_{a.name}.meta.toml").write_text(f'[meta_properties]\nid = "{rid}"\nasset_kind = "MistriaRoom"\n\n[asset_properties]\n')
    (o / "momi/locations" / f"{a.name}.toml").write_text(
        f'[{a.name}]\n\tname = "{a.title}"\n\toutdoor = {str(a.outdoor).lower()}\n\tserializable = true\n\tmap_location = "{a.map_location}"\n\tforageables = 0\n\tbugs = 0\n\treset_every_night = true\n\tsafe_position = [{sx}, {sy}]\n')
    mf = o / "manifest.json"
    mf.write_text(json.dumps({"manifestVersion": 1, "name": "MtArea", "author": "MpLab", "version": "0.1.0", "minInstallerVersion": "0.18.0"}, indent=1))
    print(f"wrote {rd / ('rm_' + a.name + '.tmx')} ({w_h(tmx)}), safe_position {sx},{sy}")

def w_h(t): return t.split('width="')[1].split('"')[0] + "x" + t.split('height="')[1].split('"')[0] + " cells"

if __name__ == "__main__": main()
