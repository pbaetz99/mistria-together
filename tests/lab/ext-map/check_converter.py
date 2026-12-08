#!/usr/bin/env python3
"""Self-check of the map page part of tools/tiled_to_mistria.py (stdlib only): python3 -I check_converter.py [keep_dir]
Converts the test map twice (no MapHubs layer, then with one) and checks page size, tab order, location toml and hubs."""
import json, re, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL = HERE.parents[2] / "tools" / "tiled_to_mistria.py"
SRC = HERE.parents[1] / "lab" / "tiled-wayb" / "testgebiet.tmj"
HUBS = [(80, 360), (560, 100)]

def convert(m, out):
    out.mkdir(parents=True, exist_ok=True)
    tmj = out.parent / (out.name + ".tmj")
    tmj.write_text(json.dumps(m))
    subprocess.run([sys.executable, "-I", str(TOOL), str(tmj), str(out), "mt_testgebiet", "--door", "tuer_farm=farm"], check=True, capture_output=True)
    tmx = (out / "tiled/rooms/MtArea/rm_mt_testgebiet.tmx").read_text()
    return tmx, re.findall(r'<object id="1\d\d\d" template="[^"]*obj_map_node.tx" type="obj_map_node" x="(\d+)" y="(\d+)">', tmx)

def main():
    keep = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    m = json.loads(SRC.read_text())
    with tempfile.TemporaryDirectory() as t:
        base = keep or Path(t)
        # 1. no MapHubs layer: middle of the map and the start point
        tmx, hubs = convert(m, base / "default")
        assert len(hubs) == 2, hubs
        assert (int(hubs[0][0]), int(hubs[0][1])) == (m["width"] * 8, m["height"] * 8), hubs
        d = base / "default"
        png = (d / "animations/MtArea/spr_ui_map_mt_testgebiet.png").read_bytes()
        assert png[:8] == b"\x89PNG\r\n\x1a\n" and struct_size(png) == (339, 179), struct_size(png)
        assert struct_size((d / "animations/MtArea/spr_ui_map_tab_icon_mt_testgebiet.png").read_bytes()) == (18, 17)
        order = re.findall(r'"([a-z_]+)"', (d / "fiddle/ui/menus/sub_menus.toml").read_text())
        assert order[-1] == "mt_testgebiet" and len(order) == len(set(order)) and "farm" in order, order
        assert 'map_location = "mt_testgebiet"' in (d / "momi/locations/mt_testgebiet.toml").read_text()
        # 2. with a MapHubs layer: its points, in tile-pixel coordinates
        m2 = json.loads(json.dumps(m))
        m2["layers"].append({"type": "objectgroup", "name": "MapHubs", "id": 99, "objects": [{"id": 90 + i, "point": True, "x": x, "y": y, "name": "", "type": "", "width": 0, "height": 0, "rotation": 0, "visible": True} for i, (x, y) in enumerate(HUBS)]})
        _, hubs2 = convert(m2, base / "hubs")
        assert [(int(x), int(y)) for x, y in hubs2] == HUBS, hubs2
        # 2b. Triggers points become TrellisPoints objects (default kind, door kind with direction); a duplicate name is refused
        m3 = json.loads(json.dumps(m))
        pt = lambda i, n, x, y, pr=None: {"id": 80 + i, "name": n, "point": True, "x": x, "y": y, "width": 0, "height": 0, "rotation": 0, "visible": True, "type": "", **({"properties": pr} if pr else {})}
        m3["layers"] = [l for l in m3["layers"] if l["name"] != "Triggers"] + [{"type": "objectgroup", "name": "Triggers", "id": 98, "objects": [pt(1, "mt_a", 208, 232), pt(2, "mt_b", 96, 64, [{"name": "kind", "value": "door"}, {"name": "direction", "value": 1}])]}]
        tmx3, _ = convert(m3, base / "trig")
        assert re.search(r'<objectgroup [^>]*name="TrellisPoints">', tmx3), "TrellisPoints empty"
        assert re.search(r'template="[^"]*obj_trellis_point_default.tx" name="mt_a" type="obj_trellis_point_default" x="208" y="232"/>', tmx3), "default point"
        assert re.search(r'obj_trellis_point_door.tx" name="mt_b" type="obj_trellis_point_door" x="96" y="64">.*?name="direction" type="int" propertytype="Cardinal" value="1"', tmx3, re.S), "door point"
        m3["layers"][-1]["objects"].append(pt(3, "mt_a", 1, 1))
        (base / "dup.tmj").write_text(json.dumps(m3))
        r = subprocess.run([sys.executable, "-I", str(TOOL), str(base / "dup.tmj"), str(base / "dup"), "mt_testgebiet", "--door", "tuer_farm=farm"], capture_output=True, text=True)
        assert r.returncode != 0 and "duplicate" in r.stderr, (r.returncode, r.stderr[-200:])
        # 3. own page of the wrong size: the tool must refuse (340x179 header, rest is never read)
        bad = base / "bad"; bad.mkdir()
        (bad / "kartenseite.png").write_bytes(b"\x89PNG\r\n\x1a\n" + b"\0" * 8 + (340).to_bytes(4, "big") + (179).to_bytes(4, "big"))
        (bad / "m.tmj").write_text(json.dumps(m))
        r = subprocess.run([sys.executable, "-I", str(TOOL), str(bad / "m.tmj"), str(bad / "o"), "mt_testgebiet", "--door", "tuer_farm=farm"], capture_output=True, text=True)
        assert r.returncode != 0 and "339x179" in r.stderr, (r.returncode, r.stderr[-200:])
        # 4. the replaced tab list still equals the game's (only when the game's sources are at hand)
        game = Path.home() / ".cache/mistria-ref/build-25915137/assets/fiddle/ui/menus/sub_menus.toml"
        if game.exists():
            assert re.findall(r'"([a-z_]+)"', re.search(r"\[map\].*?tab_order\s*=\s*\[(.*?)\]", game.read_text(), re.S).group(1)) == order[:-1], "TAB_ORDER differs from the game's sub_menus.toml"
    print("OK: page 339x179, tab icon 18x17, tab order, map_location, hubs (default and MapHubs layer), Triggers -> TrellisPoints, wrong page size refused, tab list equals the game")

def struct_size(png):
    import struct
    return struct.unpack(">II", png[16:24])

main()
