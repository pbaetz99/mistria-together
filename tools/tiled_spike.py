#!/usr/bin/env python3
"""Spike helper (tiled-room). gen: write the hand-made test map (Tiled JSON) and its tileset PNG.
pack <outdir>: copy the map to <outdir>/area.json and turn the tileset PNG into <outdir>/tileset.txt, the game's
animation_decompress format (base64 of zlib-deflated RGBA, found by trial in the lab)."""
import base64, json, sys, zlib
from pathlib import Path
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent.parent / "tests/lab/tiled-spike"
W = H = 18  # tiles of 16 px = 288 px = 36 grid cells of 8 px: the size of rm_clinic_b1, the shell room
# gid 1 grass, 2 path, 3 wall, 4 water, 5 flowers, 6 wood, 7 collision marker (never drawn)
COLORS = [(76, 140, 62), (190, 160, 110), (96, 96, 110), (50, 110, 200), (76, 140, 62), (150, 100, 60), (255, 0, 0)]

def png():
    im = Image.new("RGBA", (16 * len(COLORS), 16))
    d = ImageDraw.Draw(im)
    for i, c in enumerate(COLORS):
        x = i * 16
        d.rectangle([x, 0, x + 15, 15], fill=c + (255,))
        d.rectangle([x, 0, x + 15, 15], outline=tuple(max(0, v - 40) for v in c) + (255,))
        if i == 4:
            for px, py in ((4, 4), (10, 6), (6, 11)):
                d.rectangle([x + px, py, x + px + 2, py + 2], fill=(240, 220, 60, 255))
        if i == 6:
            im.paste((255, 0, 0, 110), [x, 0, x + 15, 15])
    return im

def layers():
    g = [1] * (W * H); c = [0] * (W * H)
    for y in range(H):
        for x in range(W):
            i = y * W + x
            if x in (0, W - 1) or y in (0, H - 1): g[i] = 3; c[i] = 7
            elif x in (8, 9): g[i] = 2
            elif 3 <= x <= 5 and 6 <= y <= 8: g[i] = 4; c[i] = 7
            elif 12 <= x <= 15 and 11 <= y <= 14: g[i] = 6
            elif (x * 7 + y * 3) % 11 == 0: g[i] = 5
    return g, c

def gen():
    HERE.mkdir(parents=True, exist_ok=True)
    png().save(HERE / "tileset.png")
    g, c = layers()
    lay = lambda i, n, d: {"data": d, "height": H, "id": i, "name": n, "opacity": 1, "type": "tilelayer", "visible": True, "width": W, "x": 0, "y": 0}
    m = {"compressionlevel": -1, "height": H, "infinite": False, "layers": [lay(1, "Ground", g), lay(2, "Collision", c)],
         "nextlayerid": 3, "nextobjectid": 1, "orientation": "orthogonal", "renderorder": "right-down", "tiledversion": "1.10.2",
         "tileheight": 16, "tilesets": [{"columns": len(COLORS), "firstgid": 1, "image": "tileset.png", "imageheight": 16,
         "imagewidth": 16 * len(COLORS), "margin": 0, "name": "spike", "spacing": 0, "tilecount": len(COLORS), "tileheight": 16, "tilewidth": 16}],
         "tilewidth": 16, "type": "map", "version": "1.10", "width": W}
    (HERE / "testmap.json").write_text(json.dumps(m))

def pack(out):
    out = Path(out); out.mkdir(parents=True, exist_ok=True)
    (out / "area.json").write_text((HERE / "testmap.json").read_text())
    im = Image.open(HERE / "tileset.png").convert("RGBA")
    (out / "tileset.txt").write_text(base64.b64encode(zlib.compress(im.tobytes())).decode())

if __name__ == "__main__":
    {"gen": gen, "pack": lambda: pack(sys.argv[2])}[sys.argv[1]]()
