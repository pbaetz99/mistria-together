#!/usr/bin/env python3
"""Placeholder map of the example village zz_mt_dorf (slice 1): 60x36 tiles of 16 px -> mt_dorf.tmj.
West: door to town, a walled road with a landslide at columns 10-14 (state Road: Broken/Fixed), donation box point, foreman spot.
East: village square (pond, quarry, four house blocks, two stand spots, board, well with two plates) = place holders for AP2-AP5/AP7.
Convert: tools/tiled_to_mistria.py mt_dorf.tmj OUT zz_mt_dorf --outdoor --door tuer_stadt=town --state Road=zz_mt_dorf:mt_s1_road_fixed:20,32,29,39 --extra-tab zz_mt_area
Palette keys: 1 grass, 2 sand, 3 rock, 4 water, 5 grass, 6 dirt (tools/tiled_to_mistria.py PALETTE)."""
import json
from pathlib import Path
W, H = 60, 36
ROAD_Y0, ROAD_Y1 = 16, 19          # road rows (inclusive)
SLIDE_X0, SLIDE_X1 = 10, 14        # landslide columns (inclusive)
WALL_END = 34                      # walled road ends here, the village opens up
g = [1] * (W * H); c = [0] * (W * H)
def at(x, y): return y * W + x
def fill(x0, y0, x1, y1, tile=None, block=None):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            if tile is not None: g[at(x, y)] = tile
            if block is not None: c[at(x, y)] = block
for x in range(W):
    for y in range(H):
        if x in (0, W - 1) or y in (0, H - 1): c[at(x, y)] = 1                              # border
fill(0, ROAD_Y0 - 2, WALL_END, ROAD_Y1 + 2, tile=3, block=1)                                 # rock walls along the road ...
fill(0, 0, WALL_END, ROAD_Y0 - 3, block=1); fill(0, ROAD_Y1 + 3, WALL_END, H - 1, block=1)  # ... and blocked grass behind them
fill(1, ROAD_Y0, WALL_END, ROAD_Y1, tile=2, block=0)                                         # the road (sand), open
fill(0, ROAD_Y0, 0, ROAD_Y1, block=0)                                                        # door gap
fill(35, 9, 53, 27, tile=2, block=0)                                                         # village square (sand)
fill(36, 10, 52, 26, tile=6)                                                                 # dirt inside
fill(43, 28, 50, 33, tile=4, block=1)                                                        # pond
fill(54, 3, 58, 9, tile=3)                                                                   # quarry (rock, walkable)
fill(44, 17, 45, 18, tile=3, block=1)                                                        # the well
for (x0, y0) in ((37, 11), (44, 11), (37, 22), (47, 22)): fill(x0, y0, x0 + 3, y0 + 2, tile=3, block=1)  # four house blocks
d = [0] * (W * H)                                                                            # Decor_Below stays empty
slide = [0] * (W * H); fixed = [0] * (W * H)
for y in range(ROAD_Y0, ROAD_Y1 + 1):
    for x in range(SLIDE_X0, SLIDE_X1 + 1):
        slide[at(x, y)] = 3; fixed[at(x, y)] = 6; c[at(x, y)] = 1                           # landslide: blocked in the base map, dirt after the repair
nothing = [0] * (W * H)
def tl(i, n, data): return {"id": i, "name": n, "type": "tilelayer", "width": W, "height": H, "x": 0, "y": 0, "opacity": 1, "visible": True, "data": data}
def pt(i, n, tx, ty, **p):
    o = {"id": i, "name": n, "type": "", "x": tx * 16 + 8, "y": ty * 16 + 8, "width": 0, "height": 0, "rotation": 0, "point": True, "visible": True}
    if p: o["properties"] = [{"name": k, "type": "string" if isinstance(v, str) else "int", "value": v} for k, v in p.items()]
    return o
# Points of the village (tile units; the modules read them by name: MpExtFiguren/Laden/Welt = AP2-AP4, MpExtDorf = AP1, MpExtStory = AP5).
# Blocked footprints: houses A (37-40,11-13) B (44-47,11-13) C (37-40,22-24) D (47-50,22-24), well (44-45,17-18), pond. Doors are the tile under a house.
PT = {"mt_road_box": (7, 16), "figur_bauleiterin_baustelle": (8, 18),
      "brett": (40, 17), "platte_1": (43, 20), "platte_2": (46, 20),                                            # board, the two plates at the well
      "laden_kraemer": (36, 15), "laden_schmied": (52, 15), "laden_haus": (38, 23),                              # stands; laden_haus lies in house C, its door 40 px below
      "figur_bau_haus": (45, 15), "figur_bau_stand": (50, 16), "figur_bau_platz": (44, 23), "weg_bau_1": (48, 19),
      "figur_kraemer_haus": (39, 15), "figur_kraemer_stand": (37, 16), "figur_kraemer_teich": (46, 27),
      "figur_aelteste_haus": (48, 26), "figur_aelteste_platz": (45, 26), "figur_aelteste_brett": (41, 18), "weg_aelteste_1": (46, 26),
      "kraut_1": (55, 12), "kraut_2": (56, 14), "kraut_3": (55, 16), "kraut_4": (57, 18), "kraut_5": (55, 20), "kraut_6": (57, 22),
      "erz_1": (55, 6), "erz_2": (57, 7), "monster_1": (56, 30), "monster_2": (53, 32), "vogel_1": (40, 5), "vogel_2": (47, 6),
      "szene_ankunft_1": (36, 18), "szene_herz_ari": (37, 18), "szene_repair_ari": (9, 17), "szene_repair_end": (17, 17)}
points = [pt(10 + i, n, *xy) for i, (n, xy) in enumerate(PT.items())]
ts = json.loads((Path(__file__).resolve().parents[3] / "tests/lab/tiled-spike/testmap.json").read_text())["tilesets"]
m = {"compressionlevel": -1, "height": H, "width": W, "infinite": False, "nextlayerid": 14, "nextobjectid": 80, "orientation": "orthogonal", "renderorder": "right-down",
     "tiledversion": "1.10.2", "tileheight": 16, "tilewidth": 16, "type": "map", "version": "1.10", "tilesets": ts,
     "layers": [tl(1, "Ground", g), tl(2, "Decor_Below", d), tl(3, "Decor_Above", nothing), tl(4, "Collision", c),
      tl(5, "State_Road_Broken", slide), tl(6, "State_Road_Fixed", fixed), tl(7, "StateCol_Road_Fixed", nothing),
      {"id": 8, "name": "Doors", "type": "objectgroup", "objects": [{"id": 1, "name": "tuer_stadt", "x": 0, "y": ROAD_Y0 * 16, "width": 16, "height": (ROAD_Y1 - ROAD_Y0 + 1) * 16, "visible": True}]},
      {"id": 9, "name": "Spawn", "type": "objectgroup", "objects": [pt(2, "start", 3, 17)]},
      {"id": 10, "name": "Triggers", "type": "objectgroup", "objects": points},
      {"id": 11, "name": "MapHubs", "type": "objectgroup", "objects": [pt(70, "", 2, 18), pt(71, "", 41, 21)]}]}
Path(__file__).with_name("mt_dorf.tmj").write_text(json.dumps(m))
print("wrote mt_dorf.tmj", W, "x", H)
