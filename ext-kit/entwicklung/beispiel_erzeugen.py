#!/usr/bin/env python3
"""Einmalig: macht aus dem Erweiterungspaket der Scheibe 1 (mod-ext/) und den Quellkarten (art/, tests/lab/) die Beispiel-Erweiterung in Autorenform
unter ext-kit/beispiel/Meine-Erweiterung/. Danach pflegt man dort von Hand; dieses Skript liegt nur als Herkunftsnachweis da.
Aufruf: python3 -I ext-kit/entwicklung/beispiel_erzeugen.py"""
import json, re, shutil, sys, tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ext-kit/werkzeuge"))
from kit import texte  # noqa: E402

SRC = ROOT / "mod-ext"
DST = ROOT / "ext-kit/beispiel/Meine-Erweiterung"
EXT_SRC = "../spielinhalte/tiled/tile_sets/_GENERIC/tile_main_exteriors_spring.tsx"
EXT_FIRST = 2793
PALETTE = {1: 2859, 2: 2857, 3: 2999, 4: 2869, 5: 2859, 6: 2857}   # tools/tiled_to_mistria.py
SPERRE_TSX = "../kachelsaetze/sperre.tsx"


def w(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


# ---------- Gespräche zurück in Textform ----------
def gespraeche_text(toml_text):
    d = tomllib.loads(toml_text)
    out = []
    for name, v in d.items():
        if not isinstance(v, dict) or "kind" not in v:
            continue
        zeilen, node, i = [], v, 0
        while True:
            zeilen.append(f"({node['portrait']}) {node['local']}")
            if "prompts" in node:
                for p in node["prompts"]:
                    a = v[p["next"]]
                    zeilen.append(f"Antwort: {p['local']} -> ({a['portrait']}) {a['local']}")
                break
            if "next" not in node:
                break
            node = v[node["next"]]
        kopf = f"[gespraech {name}]\n" + (f"sprecher: {v['speaker']}\n" if "speaker" in v else "")
        out.append(kopf + "\n".join(zeilen))
    return "\n\n".join(out) + "\n"


def szene_text(name):
    mist = (SRC / f"mist_scripts/{name}.mist").read_text()
    conv = tomllib.loads((SRC / f"t2/Cutscenes/Extension/{name}.c.toml").read_text())[name]
    ort = re.search(r"scene\((\w+)\)", mist).group(1)
    s = f"[szene {name}]\nort: {ort}\n"
    for a, r, p in re.findall(r"place_actor\((\w+), (\w+), (\w+)\)", mist):
        s += f"figur: {a} {texte.BLICK_ZURUECK[r]} {p}\n"
    s += f"kamera: {re.search(r'camera_position[(](\w+)[)]', mist).group(1)}\nsprecher: {conv['speaker']}\n"
    node = conv
    while True:
        s += f"({node['portrait']}) {node['local']}\n"
        if "next" not in node:
            break
        node = conv[node["next"]]
    for f in re.findall(r'write_world_fact\("(\w+)", true\)', mist):
        s += f"fakt: {f}\n"
    return s


# ---------- Karten: tmj (Spike-Kacheln) -> Tiled-.tmx mit Spielkacheln ----------
def prop(k, v, typ=None, pt=None):
    t = {bool: "bool", int: "int", float: "float"}.get(type(v))
    v = "true" if v is True else "false" if v is False else v
    return f'   <property name="{k}"' + (f' type="{typ or t}"' if (typ or t) else "") + (f' propertytype="{pt}"' if pt else "") + f' value="{v}"/>\n'


def tmx_text(m, name, ort_props, doors, zustand):
    W, H = m["width"], m["height"]
    lay = {l["name"]: l for l in m["layers"]}
    nid = [100]
    def csv(data):
        g = [(1 + PALETTE.get(t, 0) - EXT_FIRST) if t else 0 for t in data]
        return ",\n".join(",".join(map(str, g[y * W:(y + 1) * W])) for y in range(H))
    def sperre(data):
        return ",\n".join(",".join("4097" if data[y * W + x] else "0" for x in range(W)) for y in range(H))
    out = ['<?xml version="1.0" encoding="UTF-8"?>\n',
           f'<map version="1.10" tiledversion="1.12.2" class="Ort" orientation="orthogonal" renderorder="right-down" width="{W}" height="{H}" tilewidth="16" tileheight="16" infinite="0" nextlayerid="40" nextobjectid="400">\n',
           " <properties>\n" + "".join(prop(k, v) for k, v in ort_props.items()) + " </properties>\n",
           f' <tileset firstgid="1" source="{EXT_SRC}"/>\n <tileset firstgid="4097" source="{SPERRE_TSX}"/>\n']
    layers = [("Boden", "Ground", csv), ("Deko unten", "Decor_Below", csv), ("Über der Figur", "Decor_Above", csv)]
    if "State_Road_Broken" in lay:
        layers += [("Zustand Road kaputt", "State_Road_Broken", csv), ("Zustand Road repariert", "State_Road_Fixed", csv), ("Zustand Road Sperre", "StateCol_Road_Fixed", sperre)]
    layers += [("Sperrfläche", "Collision", sperre)]
    for i, (an, tn, f) in enumerate(layers, 1):
        out.append(f' <layer id="{i}" name="{an}" width="{W}" height="{H}">\n  <data encoding="csv">\n{f(lay[tn]["data"])}\n</data>\n </layer>\n')
    oid = [1]
    def obj(name, kl, x, y, w=0, h=0, props=(), point=False, ident=None):
        o = f'  <object id="{ident or oid[0]}" name="{name}" class="{kl}" x="{x}" y="{y}"' + (f' width="{w}" height="{h}"' if not point else "")
        oid[0] += 1
        body = "".join(props)
        if point:
            o += f'>\n{"   <properties>\n" + body + "   </properties>\n" if body else ""}   <point/>\n  </object>\n'
        elif body:
            o += f'>\n   <properties>\n{body}   </properties>\n  </object>\n'
        else:
            o += "/>\n"
        return o
    def group(i, nm, body):
        return f' <objectgroup id="{i}" name="{nm}">\n{body} </objectgroup>\n'
    out.append(group(20, "Türen", "".join(obj(d["name"], "Tür", d["x"], d["y"], d["width"], d["height"],
                     [prop("ziel", z, "string", "Ziel"), prop("blick", b, "string", "Richtung")], ident=d["id"]) for d, (z, b) in doors)))
    sp = next(o for l in m["layers"] if l["name"] == "Spawn" for o in l["objects"])
    out.append(group(21, "Startpunkt", obj("start", "Startpunkt", sp["x"], sp["y"], point=True, ident=sp["id"])))
    tr = next(l for l in m["layers"] if l["name"] == "Triggers")["objects"]
    out.append(group(22, "Punkte", "".join(obj(o["name"], "Punkt", o["x"], o["y"], point=True, ident=o["id"]) for o in tr)))
    hubs = [l for l in m["layers"] if l["name"] == "MapHubs"]
    if hubs:
        out.append(group(23, "Kartenpunkte", "".join(obj("", "Kartenpunkt", o["x"], o["y"], point=True, ident=o["id"]) for o in hubs[0]["objects"])))
    if zustand:
        nm, fakt, (x0, y0, x1, y1) = zustand
        out.append(group(24, "Zustände", obj(nm, "Zustand", x0 * 8, y0 * 8, (x1 + 1 - x0) * 8, (y1 + 1 - y0) * 8, [prop("fakt", fakt)])))
    out.append("</map>\n")
    return "".join(out)


def main():
    if DST.exists():
        shutil.rmtree(DST)
    # Tabellen und Spieldaten
    (DST / "tabellen").mkdir(parents=True)
    for n in ("figuren", "tueren", "laeden", "welt", "musik", "story"):
        shutil.copyfile(SRC / f"fiddle/mt_ext/{n}.toml", DST / "tabellen" / f"{n}.toml")
    for p in (SRC / "fiddle").rglob("*.toml"):
        rel = p.relative_to(SRC / "fiddle")
        if rel.parts[0] in ("mt_ext", "ui") or rel.name == "world_mod.toml":
            continue
        (DST / "spieldaten" / rel).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(p, DST / "spieldaten" / rel)
    # Gespräche, Szenen
    for p in sorted((SRC / "t2/Conversations").glob("*.c.toml")):
        w(DST / "gespraeche" / (p.name[:-7] + ".txt"), "# Gespräche der Beispiel-Erweiterung. Pro Block ein Gespräch (siehe vorlagen\\gespraech.txt).\n\n" + gespraeche_text(p.read_text()))
    for p in sorted((SRC / "mist_scripts").glob("*.mist")):
        w(DST / "szenen" / (p.stem + ".txt"), "# Szene der Beispiel-Erweiterung (siehe vorlagen\\szene.txt).\n\n" + szene_text(p.stem))
    # Bilder
    for d in (SRC / "animations/NPCs").iterdir():
        sprite = re.sub(r"(?<!^)([A-Z])", r"_\1", d.name).lower()
        for f in d.glob("*.png"):
            (DST / "bilder/figuren" / sprite).mkdir(parents=True, exist_ok=True)
            shutil.copyfile(f, DST / "bilder/figuren" / sprite / f.name)
    (DST / "bilder/kartenseiten").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SRC / "animations/MtArea/spr_ui_map_zz_mt_dorf.png", DST / "bilder/kartenseiten/zz_mt_dorf.png")
    # Karten
    dorf = json.loads((ROOT / "art/gebiete/mt_dorf/mt_dorf.tmj").read_text())
    laden = json.loads((ROOT / "tests/lab/tiled-wayb/dorf_laden.tmj").read_text())
    w(DST / "karten/zz_mt_dorf.tmx", tmx_text(dorf, "zz_mt_dorf", {"anzeigename": "Example Village", "musik": "Music/Location Tracks/Bathhouse", "kaefer": 4, "voegel_min": 2, "voegel_max": 3},
                                              [(dorf["layers"][7]["objects"][0], ("town", "links"))], ("Road", "mt_s1_road_fixed", (20, 32, 29, 39))))
    w(DST / "karten/zz_mt_dorf_laden.tmx", tmx_text(laden, "zz_mt_dorf_laden", {"anzeigename": "Placeholder Shop", "draussen": False, "kartenseite": "zz_mt_dorf"},
                                                    [(laden["layers"][4]["objects"][0], ("zz_mt_dorf", "unten"))], None))
    # Sperr-Marke: eine rote Kachel zum Malen der Ebene "Sperrfläche" (eigenes Bild, kein Spielinhalt)
    sys.path.insert(0, str(ROOT / "tools"))
    import tiled_to_mistria as T
    (DST / "kachelsaetze").mkdir(parents=True)
    (DST / "kachelsaetze/sperre.png").write_bytes(T.png_bytes(16, 16, [[(220, 40, 40, 180)] * 16 for _ in range(16)]))
    w(DST / "kachelsaetze/sperre.tsx", '<?xml version="1.0" encoding="UTF-8"?>\n<tileset version="1.10" tiledversion="1.12.2" name="sperre" tilewidth="16" tileheight="16" tilecount="1" columns="1">\n <image source="sperre.png" width="16" height="16"/>\n</tileset>\n')
    w(DST / "erweiterung.toml", '# Wer bin ich? Name (a-z, 0-9, _; höchstens 32 Zeichen), Vorwort der Gespräche und Fakten, Standardort der Tabellen.\nname = "slice1"\npraefix = "mt_s1_"\nhome = "zz_mt_dorf"\n')


if __name__ == "__main__":
    main()
