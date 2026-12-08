#!/usr/bin/env python3
"""Arrival check for the rooms of the extension package (stdlib only): python3 -I check_arrival.py [mod-ext dir]
Where does the game put a player who comes through a room's obj_roomtransition (Taxi.resolve_player_position)? Standing 8 px beyond the
transition, on the side opposite player_direction (default Up = 90). That spot must be free in every Tiles_Collision* layer, else the
player arrives inside a wall and no key moves him (lab 09.12.2026: village at x=8, y=327). Tiled's y of a template object is its bottom edge."""
import math, re, sys
from pathlib import Path

ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[3] / "mod-ext"

def arrival(x, y, w, h, direction):
    face = math.radians((direction + 180) % 360)
    hw, hh, top = w / 2, h / 2, y - h
    return (x + hw + (hw + 8) * math.cos(face), top + hh - (hh + 8) * math.sin(face))   # GameMaker lengthdir_y points down for 270

def collision_layers(tmx):
    free = int(re.search(r'firstgid="(\d+)" source="[^"]*tile_collision_info\.tsx"', tmx).group(1))
    width = int(re.search(r'<map [^>]*\bwidth="(\d+)"', tmx).group(1))
    for m in re.finditer(r'<layer id="\d+" name="(Tiles_Collision[^"]*)".*?<data encoding="csv">(.*?)</data>', tmx, re.S):
        yield m.group(1), free, width, [int(v) for v in re.findall(r"\d+", m.group(2))]

def check(path):
    tmx, bad, n = path.read_text(), [], 0
    for m in re.finditer(r'<object id="\d+" template="[^"]*obj_roomtransition\.tx"[^>]* x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)">(.*?)</object>', tmx, re.S):
        x, y, w, h = (int(m.group(i)) for i in range(1, 5))
        d = re.search(r'name="player_direction" type="int" value="(\d+)"', m.group(5))
        ax, ay = arrival(x, y, w, h, int(d.group(1)) if d else 90)
        n += 1
        for name, free, width, cells in collision_layers(tmx):
            if cells[int(ay // 8) * width + int(ax // 8)] != free:
                bad.append(f"{path.name}: transition at ({x},{y}) arrives at ({ax:.0f},{ay:.0f}) inside a wall of {name}")
    return n, bad

def main():
    total, bad = 0, []
    for p in sorted(ROOT.glob("tiled/rooms/*/*.tmx")):
        n, b = check(p); total += n; bad += b
    for b in bad: print("FAIL", b)
    assert total > 0, "no transitions found"
    assert not bad, f"{len(bad)} arrival(s) inside a wall"
    print(f"OK arrival: {total} transition(s) arrive on free ground")

main()
