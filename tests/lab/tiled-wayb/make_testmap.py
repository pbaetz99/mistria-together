#!/usr/bin/env python3
"""40x30 test map for the Weg-B converter: grass field, pond, rock patch, collision border with a gap (door) on the left, spawn."""
import json
from pathlib import Path
W, H = 40, 30
g = [1] * (W * H); d = [0] * (W * H); c = [0] * (W * H)
def at(x, y): return y * W + x
for x in range(W):
    for y in range(H):
        if 12 <= x < 18 and 10 <= y < 16: g[at(x, y)] = 4; c[at(x, y)] = 7        # pond, blocked
        if 26 <= x < 30 and 5 <= y < 9: g[at(x, y)] = 3                              # rock patch, walkable
        if 20 <= x < 24 and 20 <= y < 24: g[at(x, y)] = 2                            # sand
        if (x + y) % 7 == 0 and g[at(x, y)] == 1: d[at(x, y)] = 5                    # flowers (Decor_Below)
        if x in (0, W - 1) or y in (0, H - 1): c[at(x, y)] = 7                       # border
for y in (13, 14, 15): c[at(0, y)] = 0                                                # door gap
def tl(i, n, data): return {"id": i, "name": n, "type": "tilelayer", "width": W, "height": H, "x": 0, "y": 0, "opacity": 1, "visible": True, "data": data}
ts = json.loads((Path(__file__).parent.parent / "tiled-spike/testmap.json").read_text())["tilesets"]
m = {"compressionlevel": -1, "height": H, "width": W, "infinite": False, "nextlayerid": 7, "nextobjectid": 3, "orientation": "orthogonal", "renderorder": "right-down",
     "tiledversion": "1.10.2", "tileheight": 16, "tilewidth": 16, "type": "map", "version": "1.10", "tilesets": ts,
     "layers": [tl(1, "Ground", g), tl(2, "Decor_Below", d), tl(3, "Decor_Above", [0] * (W * H)), tl(4, "Collision", c),
      {"id": 5, "name": "Doors", "type": "objectgroup", "objects": [{"id": 1, "name": "tuer_farm", "x": 0, "y": 13 * 16, "width": 16, "height": 48, "visible": True}]},
      {"id": 6, "name": "Spawn", "type": "objectgroup", "objects": [{"id": 2, "name": "start", "x": 3 * 16 + 8, "y": 14 * 16 + 8, "point": True, "visible": True}]}]}
Path(__file__).with_name("testgebiet.tmj").write_text(json.dumps(m))
