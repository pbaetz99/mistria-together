#!/usr/bin/env python3
"""Offline self-check of the slice 1 figure kit (stdlib only): python3 -I check_figuren.py [day <step_min>]
Checks the table (mod/fiddle/mt_ext/figuren.toml) against the test map, the conversations and the sprite sets, and mirrors the clock-driven
position function of MpExtFiguren.gml (mp_exfg_state) so lab positions can be compared with `day` output: mp_lab_exfg day <step_min>."""
import json, math, sys, tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OFF = (12, -13)  # tmx point -> game position, measured in the lab (AP0)
SAMPLES = (10 * 60, 14 * 60, 18 * 60 + 15)  # F1 times: every figure is visible and standing somewhere else


def load():
    tab = tomllib.loads((ROOT / "mod/fiddle/mt_ext/figuren.toml").read_text())
    m = json.loads((ROOT / "tests/lab/tiled-wayb/testgebiet.tmj").read_text())
    pts = {o["name"]: (o["x"] + OFF[0], o["y"] + OFF[1]) for l in m["layers"] if l["name"] == "Triggers" for o in l["objects"]}
    raw = {o["name"]: (o["x"], o["y"]) for l in m["layers"] if l["name"] == "Triggers" for o in l["objects"]}
    col = next(l for l in m["layers"] if l["name"] == "Collision")
    return tab, pts, raw, col["data"], m["width"], m["tilewidth"]


def state(tab, pts, f, mn):
    pl = f["plan"]; n = len(pl); wm = tab["walk_min"]
    i = max([k for k in range(n) if pl[k]["ab"] * 60 <= mn], default=-1)
    cur = pl[max(i, 0)]; to = pts[cur["punkt"]]
    r = {"x": math.floor(to[0]), "y": math.floor(to[1]), "hidden": bool(cur.get("innen")), "moving": False}
    if i < 0 or mn - cur["ab"] * 60 >= wm: return r
    v = [pts[pl[(i - 1) % n]["punkt"]]] + [pts[w] for w in cur.get("weg", [])] + [to]
    ln = sum(math.dist(v[k - 1], v[k]) for k in range(1, len(v)))
    if ln < 1: return r
    d = ln * (mn - cur["ab"] * 60) / wm
    for k in range(1, len(v)):
        a, b = v[k - 1], v[k]; l = math.dist(a, b)
        if d > l and k < len(v) - 1: d -= l; continue
        t = min(max(d / l, 0), 1) if l > 0 else 1
        r.update(x=math.floor(a[0] + (b[0] - a[0]) * t), y=math.floor(a[1] + (b[1] - a[1]) * t)); break
    r.update(moving=True, hidden=False)
    return r


def main():
    tab, pts, raw, cdata, w, tw = load()
    blocked = lambda x, y: cdata[int(y // tw) * w + int(x // tw)] != 0 if 0 <= x < w * tw and 0 <= y < (len(cdata) // w) * tw else True
    ids = tab["ids"]
    assert len(ids) == 3 and len(set(ids)) == 3, ids
    conv = tomllib.loads((ROOT / "mod/t2/Conversations/mt_s1_figuren.c.toml").read_text())
    for k in ("loved", "liked", "neutral", "disliked"): assert f"mt_s1_gift_{k}" in conv, k
    names = set()
    for fid in ids:
        f = tab[fid]
        assert f["name"] not in names; names.add(f["name"])
        for t in ("h0", "h2", "h4"):
            c = conv[f"mt_s1_{fid}_talk_{t}"]; assert len(c["prompts"]) == 3 and all(p["next"] in c for p in c["prompts"]), (fid, t)
        assert len({conv[f"mt_s1_{fid}_talk_{t}"]["local"] for t in ("h0", "h2", "h4")}) == 3, f"{fid}: tiers must differ"
        d = ROOT / "mod/animations/NPCs" / ("Mt" + {"mt_bau": "Bau", "mt_kraemer": "Kraemer", "mt_aelteste": "Aelteste"}[f["sprite"]])
        for k in ("idle", "walk"):
            for dr in ("south", "north", "east"):
                for e in ("png", "meta.toml"): assert (d / f"spr_npc_{f['sprite']}_{k}_{dr}.{e}").exists(), (fid, k, dr, e)
        for e in ("png", "meta.toml"): assert (d / f"spr_portrait_{f['sprite']}_neutral.{e}").exists()
        assert 'atlas = "PortraitsMisc"' in (d / f"spr_portrait_{f['sprite']}_neutral.meta.toml").read_text()
        assert 'atlas = "Default"' in (d / f"spr_npc_{f['sprite']}_walk_east.meta.toml").read_text()
        pl = f["plan"]
        assert [p["ab"] for p in pl] == sorted(p["ab"] for p in pl) and pl[-1]["ab"] < 24, fid
        assert len(set(f["geliebt"] + f["gemocht"] + f["ungeliebt"])) == 3, fid
        for p in pl:
            for n in [p["punkt"]] + p.get("weg", []): assert n in pts, (fid, n)
            assert not blocked(*raw[p["punkt"]]) and not blocked(*pts[p["punkt"]]), (fid, p["punkt"], "stands in a collision cell")
        # every minute of the day: the figure is not inside a collision cell while it walks (raw and game-offset position)
        for mn in range(360, 1561):
            s = state(tab, pts, f, mn)
            if not s["hidden"]: assert not blocked(s["x"] - OFF[0], s["y"] - OFF[1]) and not blocked(s["x"], s["y"]), (fid, mn, s)
    for mn in SAMPLES:
        st = [state(tab, pts, tab[i], mn) for i in ids]
        assert not any(s["hidden"] for s in st), (mn, st)
        assert len({(s["x"] // 16, s["y"] // 16) for s in st}) == 3, (mn, st)
    print("OK: table, points, legs outside collision (all 1201 minutes), conversations, sprite sets, F1 sample times", [f"{m // 60}:{m % 60:02d}" for m in SAMPLES])
    if len(sys.argv) > 2 and sys.argv[1] == "day":
        for mn in range(360, 1561, int(sys.argv[2])):
            print(mn, *[f"{i}={s['x']},{s['y']}{'H' if s['hidden'] else ''}" for i in ids for s in [state(tab, pts, tab[i], mn)]])


if __name__ == "__main__":
    main()
