"""Tiled-Karte (.tmx, von Tiled gespeichert) -> Ort im Spiel. Nutzt die Hilfen und den Raum-Schreiber aus tiled_to_mistria.py
(dasselbe Werkzeug wie Scheibe 1), liest aber .tmx direkt, kennt mehrere Kachelsätze und alle Objekt-Klassen des Baukastens."""
import hashlib, re, struct, sys, unicodedata, zlib
from pathlib import Path

from . import tmx
from .common import HEX16, NAME_RE, toml_str, schreibe

import tiled_to_mistria as T   # noqa: E402  (liegt im Baukasten neben kit/)

NFC = lambda s: unicodedata.normalize("NFC", s or "")

# Ebenen des Baukastens (Anzeigenamen in Tiled) -> Ebene im Spiel. Die Reihenfolge ist die Zeichenreihenfolge im Raum.
EBENEN = [  # (Baukasten-Name, Name in der Konverter-Karte, Ebene im Spiel)
    ("Boden", "Ground", "Level_0_Floor_A"), ("Boden 2", "Ground2", "Level_0_Floor_B"), ("Boden 3", "Ground3", "Level_0_Floor_C"),
    ("Deko unten", "Decor_Below", "Level_0_Floor_D_details"),
]
EBENE_OBEN = ("Über der Figur", "Decor_Above", "Level_1_Treetop")
SPERR_EBENE = "Sperrfläche"
EBENEN_NAMEN = [NFC(e[0]) for e in EBENEN] + [NFC(EBENE_OBEN[0]), NFC(SPERR_EBENE)]
ZUSTAND_RE = re.compile(r"^Zustand (\w+) (kaputt|repariert|Sperre)$")
ZUSTAND_OBJ_EBENE = "Zustände"
OBJEKT_EBENEN = {"Türen", "Startpunkt", "Punkte", "Kartenpunkte", "Auslöser", "Sperrflächen", ZUSTAND_OBJ_EBENE}
RICHTUNG = {"rechts": 0, "oben": 90, "links": 180, "unten": 270}
CARDINAL = {"rechts": 0, "oben": 1, "links": 2, "unten": 3}           # Trellis-Punkte (East North West South)
PUNKT_ART = {"normal": "default", "tuer": "door", "kamera": "camera", "objekt": "prop", "sitz": "seat", "kiste": "chest", "vitrine": "item_display"}

EXT_SRC = "tile_sets/_GENERIC/tile_main_exteriors_spring.tsx"
BEKANNT = {EXT_SRC: T.EXT}                     # Kachelsätze, deren Kennungen fest bekannt sind (Beispielkarte braucht dann keine geholten Dateien)
FESTE_SAETZE = {s: g for g, s in T.TILESETS}   # Quelle -> firstgid im Raum
LETZTE_FIRSTGID = 29019                         # hinter tile_soil_wet_spring.tsx (28971 + 48)


PROJEKT = "Baukasten.tiled-project"
BASIS_VORGABEN = {"Tür": {"ziel": "bitte_waehlen", "blick": "bitte_waehlen", "schluessel": ""}, "Punkt": {"art": "normal", "blick": "bitte_waehlen"},
                  "Zustand": {"fakt": ""}, "Ort": {"draussen": True, "kartenseite": "eigene"}}   # Rückfall, falls die Projektdatei fehlt


class KartenFehler(Exception):
    pass


def ort_name(pfad):
    return Path(pfad).stem


def satz_art(ordner, ts):
    """-> ('spiel', relativer Pfad unter tiled/) | ('eigen', Pfad) | ('eingebettet', None) | ('fremd', Pfad)."""
    if ts["source"] is None:
        return "eingebettet", None
    src = Path(ts["source"])
    sp = (Path(ordner) / "spielinhalte" / "tiled").resolve()
    try:
        return "spiel", str(src.relative_to(sp)).replace("\\", "/")
    except ValueError:
        pass
    try:
        src.relative_to((Path(ordner) / "kachelsaetze").resolve())
        return "eigen", src
    except ValueError:
        return "fremd", src


def tsx_ids(ordner, rel):
    """Kennungen (Animation, Kachelsatz) und Kachelzahl eines Spiel-Kachelsatzes aus der geholten .tsx."""
    p = Path(ordner) / "spielinhalte" / "tiled" / rel
    if p.exists():
        t = tmx.lies_tsx(p)
        return (t["props"].get("maybe_animation_id"), t["props"].get("maybe_tileset_id")), t
    return BEKANNT.get(rel), None


def eigene_kennungen(name):
    return HEX16("spr_kachel_" + name), HEX16("tile_kachel_" + name)


def karte_lesen(ordner, tmx_pfad):
    """Liest die Karte und liefert (m, probleme): m im Format des Konverters, probleme = [(regel, text, tun)]."""
    ordner = Path(ordner)
    t = tmx.lies_tmx(tmx_pfad)
    vg = {NFC(c): v for c, v in {**BASIS_VORGABEN, **tmx.klassen_vorgaben(ordner / PROJEKT)}.items()}
    for k, v in vg.get(NFC(t["class"]) or "Ort", {}).items():
        t["props"].setdefault(k, v)
    for lay in t["layers"]:
        for o in lay.get("objects", []):
            for k, v in vg.get(NFC(o["class"]), {}).items():
                o["props"].setdefault(k, v)
    pb = []
    name = ort_name(tmx_pfad)
    if t["infinite"]:
        pb.append(("R06", "Die Karte ist unendlich.", "Lege die Karte über Datei > Speichern unter aus der Vorlage 'vorlage-aussen' oder 'vorlage-innen' an, nicht über 'Neue Karte'."))
        return None, pb
    if t["orientation"] != "orthogonal" or (t["tilewidth"], t["tileheight"]) != (16, 16):
        pb.append(("R06", f"Die Karte ist {t['orientation']} mit Kacheln {t['tilewidth']}x{t['tileheight']}. Erlaubt ist nur 'orthogonal' mit 16 x 16.", "Lege die Karte aus der Vorlage 'vorlage-aussen' oder 'vorlage-innen' an."))
        return None, pb
    for k in ("kraeuter", "kaefer", "voegel_min", "voegel_max"):
        try:
            int(t["props"].get(k, 0))
        except (TypeError, ValueError):
            pb.append(("R37", f"Die Karteneigenschaft '{k}' muss eine ganze Zahl sein, steht aber als '{t['props'].get(k)}' da.", "Stelle sie in Tiled unter 'Karte > Karteneigenschaften' auf eine Zahl."))
    for lay in t["layers"]:
        if lay["type"] == "tilelayer" and lay["data"] is None:
            pb.append(("R06", f"Die Ebene '{lay['name']}' ist mit zstd gespeichert, das das Werkzeug nicht lesen kann.", "Mache die Karte aus der Vorlage (Datei, Speichern unter), nicht über 'Neue Karte'. Dort ist die Ebenenform richtig eingestellt."))
    if pb:
        return None, pb
    w, h = t["width"], t["height"]
    by = {NFC(l["name"]): l for l in t["layers"]}
    # Kachelsätze je Ebene bestimmen und Nummern ins Spiel übersetzen
    saetze, layer_ids, state_ids, firstgids = {}, {}, {}, {}   # Quelle -> (art, info)
    nextgid = [LETZTE_FIRSTGID]
    def raum_satz(ts):
        art, src = satz_art(ordner, ts)
        if art == "spiel":
            ids, tsxinfo = tsx_ids(ordner, src)
            if src in FESTE_SAETZE:
                fg = FESTE_SAETZE[src]
            elif src in firstgids:
                fg = firstgids[src]
            else:
                if tsxinfo is None:
                    raise KartenFehler(f"Der Kachelsatz '{src}' ist nicht geholt. Doppelklick auf '2-Spielinhalte-holen', dann noch einmal.")
                fg = nextgid[0]; nextgid[0] += tsxinfo["tilecount"]
            firstgids[src] = fg
            if ids is None or ids[0] is None:
                raise KartenFehler(f"Der Kachelsatz '{src}' hat keine Spiel-Kennung (maybe_animation_id).")
            return fg, src, ids
        if art == "eigen":
            n = Path(src).stem
            key = "MtTiles/" + n + ".tsx"
            ti = tmx.lies_tsx(src)
            kd = (Path(ordner) / "kachelsaetze").resolve()
            if ti["image"] is None or kd not in ti["image"].parents:
                raise KartenFehler(f"Das Bild des Kachelsatzes '{n}' liegt nicht im Ordner kachelsaetze. Eigene Kachelbilder gehören dorthin (neben die .tsx-Datei), sonst werden sie nicht geprüft und nicht mitgegeben.")
            if key in firstgids:
                fg = firstgids[key]
            else:
                fg = nextgid[0]; nextgid[0] += ti["tilecount"]; firstgids[key] = fg
            return fg, key, eigene_kennungen(n)
        raise KartenFehler("Ein Kachelsatz ist weder aus den geholten Spielinhalten noch aus dem Ordner 'kachelsaetze'" + (" (eingebettet in die Karte)." if art == "eingebettet" else f" ({src})."))
    def uebersetze(layer, hinweisname):
        data = layer["data"]; out = []; used = {}
        for g in data:
            if not (g & tmx.GID_MASK):
                out.append(0); continue
            ts, lokal = tmx.gid_zu_satz(t, g)
            key = id(ts)
            if key not in used:
                used[key] = raum_satz(ts)
            fg = used[key][0]
            out.append(fg + lokal | (g & tmx.FLAGS))
        if len({u[1] for u in used.values()}) > 1:
            raise KartenFehler(f"Die Ebene '{hinweisname}' benutzt Kacheln aus {len({u[1] for u in used.values()})} verschiedenen Kachelsätzen. Pro Ebene ist nur einer erlaubt: verteile sie auf 'Boden', 'Boden 2' und 'Boden 3'.")
        ids = next(iter(used.values()))[2] if used else T.EXT
        return out, ids
    layers = []
    floor, top = [], []
    for bk, ours, game in EBENEN:
        l = by.get(NFC(bk))
        if l is None or l["type"] != "tilelayer":
            if bk == "Boden":
                pb.append(("R07", "Die Ebene 'Boden' fehlt.", "Lege in Tiled eine Kachelebene mit dem Namen 'Boden' an (am besten starten, indem du die Vorlage kopierst)."))
            continue
        data, ids = uebersetze(l, bk)
        layers.append({"name": ours, "type": "tilelayer", "data": data})
        floor.append((game, ours, ids[0], ids[1], 16))
    if "Ground" in {l["name"] for l in layers} and not all(layers[0]["data"]):
        luecken = [i for i, g in enumerate(layers[0]["data"]) if not g]
        pb.append(("R07", f"Die Ebene 'Boden' hat {len(luecken)} leere Kacheln, zum Beispiel bei Kachel ({luecken[0] % w}, {luecken[0] // w}). Kachel (x, y) steht unten in Tiled in der Statusleiste.", "Male über die leeren Stellen."))
    l = by.get(NFC(EBENE_OBEN[0]))
    if l is not None and l["type"] == "tilelayer":
        data, ids = uebersetze(l, EBENE_OBEN[0])
        layers.append({"name": EBENE_OBEN[1], "type": "tilelayer", "data": data})
        top.append((EBENE_OBEN[2], EBENE_OBEN[1], ids[0], ids[1], 16))
    # Zustände (Aussehen nach einem Weltfakt)
    zustaende = {}
    for l in t["layers"]:
        mm = ZUSTAND_RE.match(NFC(l["name"])) if l["type"] == "tilelayer" else None
        if not mm:
            continue
        nm, art = mm.group(1), mm.group(2)
        if art == "Sperre":
            layers.append({"name": f"StateCol_{nm}_Fixed", "type": "tilelayer", "data": [1 if g else 0 for g in l["data"]]})
        else:
            data, ids = uebersetze(l, l["name"])
            lname = f"State_{nm}_{'Broken' if art == 'kaputt' else 'Fixed'}"
            layers.append({"name": lname, "type": "tilelayer", "data": data})
            state_ids[lname] = ids
        zustaende.setdefault(nm, {})
    # Sperrfläche: Kachelebene (jede Kachel sperrt) plus Rechtecke
    col = [0] * (w * h)
    sp = by.get(NFC(SPERR_EBENE))
    if sp is not None and sp["type"] == "tilelayer":
        col = [1 if g else 0 for g in sp["data"]]
    objs = {"Türen": [], "Startpunkt": [], "Punkte": [], "Kartenpunkte": [], "Auslöser": [], "Sperrflächen": [], ZUSTAND_OBJ_EBENE: []}
    for l in t["layers"]:
        if l["type"] != "objectgroup":
            continue
        for o in l["objects"]:
            c = NFC(o["class"])
            k = {"Tuer": "Türen", "Tür": "Türen", "Startpunkt": "Startpunkt", "Punkt": "Punkte", "Kartenpunkt": "Kartenpunkte",
                 "Ausloeser": "Auslöser", "Auslöser": "Auslöser", "Sperrflaeche": "Sperrflächen", "Sperrfläche": "Sperrflächen", "Zustand": ZUSTAND_OBJ_EBENE}.get(c)
            if k:
                objs[k].append(o)
    for o in objs["Sperrflächen"]:
        for y in range(int(o["y"] // 16), min(h, int(-(-(o["y"] + o["height"]) // 16)))):
            for x in range(int(o["x"] // 16), min(w, int(-(-(o["x"] + o["width"]) // 16)))):
                col[y * w + x] = 1
    layers.append({"name": "Collision", "type": "tilelayer", "data": col})
    doors, door_objs = {}, []
    for o in objs["Türen"]:
        ziel, blick = o["props"].get("ziel", ""), o["props"].get("blick")
        doors[o["name"]] = (ziel, o["props"].get("schluessel") or None, RICHTUNG.get(blick) if blick else None)
        door_objs.append({"id": o["id"], "name": o["name"], "x": o["x"], "y": o["y"], "width": o["width"], "height": o["height"]})
    layers.append({"name": "Doors", "type": "objectgroup", "objects": door_objs})
    layers.append({"name": "Spawn", "type": "objectgroup", "objects": [{"id": o["id"], "name": o["name"], "x": o["x"], "y": o["y"], "point": True} for o in objs["Startpunkt"]]})
    pts = []
    for o in objs["Punkte"]:
        pr = []
        art = PUNKT_ART.get(o["props"].get("art", "normal"), "default")
        if art != "default":
            pr.append({"name": "kind", "value": art})
        if o["props"].get("blick") in CARDINAL and (art != "default" or o["props"].get("blick") != "rechts"):
            pr.append({"name": "direction", "value": CARDINAL[o["props"]["blick"]]})
        pts.append({"id": o["id"], "name": o["name"], "x": o["x"], "y": o["y"], "point": True, "properties": pr})
    layers.append({"name": "Triggers", "type": "objectgroup", "objects": pts})
    if objs["Kartenpunkte"]:
        layers.append({"name": "MapHubs", "type": "objectgroup", "objects": [{"id": o["id"], "name": o["name"], "x": o["x"], "y": o["y"], "point": True} for o in objs["Kartenpunkte"]]})
    bereiche = {o["name"]: [int(o["x"] // 8), int(o["y"] // 8), int(-(-(o["x"] + o["width"]) // 8)) - 1, int(-(-(o["y"] + o["height"]) // 8)) - 1] for o in objs["Auslöser"]}
    zst = []
    for o in objs[ZUSTAND_OBJ_EBENE]:
        zst.append((o["name"], o["props"].get("fakt", ""), [int(o["x"] // 8), int(o["y"] // 8), int(-(-(o["x"] + o["width"]) // 8)) - 1, int(-(-(o["y"] + o["height"]) // 8)) - 1]))
    m = {"width": w, "height": h, "tilewidth": 16, "tileheight": 16, "infinite": False, "layers": layers, "tilesets": []}
    tilesets = list(T.TILESETS) + [(fg, s) for s, fg in firstgids.items() if s not in FESTE_SAETZE]
    tilesets.sort()
    info = {"floor": floor, "top": top, "tilesets": tilesets, "state_ids": state_ids, "doors": doors, "zustaende": zst, "bereiche": bereiche,
            "eigene_saetze": sorted(k for k in firstgids if k.startswith("MtTiles/")), "props": t["props"], "name": name,
            "punkte": [o["name"] for o in objs["Punkte"]], "start": [o["name"] for o in objs["Startpunkt"]]}
    return (m, info), pb


def ort_toml(name, props, safe, outdoor_default=True):
    titel = props.get("anzeigename") or name
    out = props.get("draussen", outdoor_default)
    seite = props.get("kartenseite", "eigene")
    ml = name if seite in ("eigene", "", None) else seite
    s = f"[{name}]\n\tname = {toml_str(titel)}\n\toutdoor = {str(bool(out)).lower()}\n\tserializable = true\n\tmap_location = {toml_str(ml)}\n\tforageables = {int(props.get('kraeuter', 0))}\n\tbugs = {int(props.get('kaefer', 0))}\n"
    if int(props.get("kaefer", 0)) > 0:
        s += f"\tbug_tag = [{toml_str(props.get('kaefer_art') or 'standard')}]\n"
    if int(props.get("voegel_max", 0)) > 0:
        s += f"\tbird_count = [{int(props.get('voegel_min', 0))}, {int(props.get('voegel_max'))}]\n"
    if props.get("musik"):
        s += f"\tmusic = {toml_str(props['musik'])}\n"
    s += f"\treset_every_night = true\n\tsafe_position = [{safe[0]}, {safe[1]}]\n"
    return s, ml


def karte_schreiben(ordner, tmx_pfad, out, seiten_png=None, symbol_png=None):
    """Schreibt Raum, Raum-meta, Ort und (bei eigener Kartenseite) Seite und Reiter-Symbol nach out. -> info (mit 'ort_toml', 'seite')."""
    res, pb = karte_lesen(ordner, tmx_pfad)
    if pb or res is None:
        raise KartenFehler(pb[0][1] if pb else "Karte nicht lesbar")
    m, info = res
    name = info["name"]
    ctx = {"raw": True, "floor": info["floor"], "top": info["top"], "tilesets": info["tilesets"], "state_ids": info["state_ids"]}
    tmx_text, (sx, sy) = T.convert(m, name, info["doors"], True, {}, ctx)
    out = Path(out)
    rd = out / "tiled/rooms/MtArea"
    schreibe(rd / f"rm_{name}.tmx", tmx_text)
    rid = hashlib.sha256(name.encode()).hexdigest()[:15]
    schreibe(rd / f"rm_{name}.meta.toml", f'[meta_properties]\nid = "{rid}"\nasset_kind = "MistriaRoom"\n\n[asset_properties]\n')
    toml, ml = ort_toml(name, info["props"], (sx, sy))
    schreibe(out / "momi/locations" / f"{name}.toml", toml)
    info["ort_toml"] = toml
    info["eigene_seite"] = ml == name
    if info["eigene_seite"]:
        page = seiten_png if seiten_png else T.page_png({"width": m["width"], "height": m["height"], "tilewidth": 16, "tilesets": [{"firstgid": 1}],
                                                      "layers": [{"name": "Ground", "data": m["layers"][0]["data"]}]}, lambda t: 1)
        if T.png_size(page) != (T.PAGE_W, T.PAGE_H):
            raise KartenFehler(f"Die Kartenseite für '{name}' muss {T.PAGE_W} x {T.PAGE_H} Pixel groß sein, ist aber {T.png_size(page)}.")
        T.sprite_files(out, "ui_map_" + name, page, T.PAGE_W, T.PAGE_H)
        T.sprite_files(out, "ui_map_tab_icon_" + name, symbol_png or T.tab_icon_png(), 18, 17)
    # Zustände: Aussehen und Sperre je Weltfakt (world_mod.toml des Spiels)
    wm = ""
    namen = {l["name"] for l in m["layers"]}
    for nm, fakt, a in info["zustaende"]:
        for need in (f"State_{nm}_Broken", f"State_{nm}_Fixed", f"StateCol_{nm}_Fixed"):
            if need not in namen:
                raise KartenFehler(f"Der Zustand '{nm}' braucht die Ebenen 'Zustand {nm} kaputt', 'Zustand {nm} repariert' und 'Zustand {nm} Sperre'. Es fehlt die Ebene für {need.split('_')[0].replace('StateCol', 'Sperre').replace('State', 'kaputt/repariert')}.")
        v = f"Level_0_Floor_D_details_{nm}_"
        wm += (f'[zz_mt_{nm.lower()}]\n\tlocation_id = "{name}"\n\trequirements.world_fact_is.{fakt} = true\n'
               f'\tcollision_edit = {{ name = "{nm}_Fixed", replacement_area = [{",".join(map(str, a))}] }}\n\tlayer_additions = ["{v}Fixed"]\n\tlayer_removals = ["{v}Broken"]\n\n')
    info["world_mod"] = wm
    info["spawn"] = (sx, sy)
    return info


def eigene_kachelsaetze(ordner, namen, out):
    """Eigene Kachelsätze (PNG im Ordner 'kachelsaetze') als Spiel-Kachelsatz anlegen, nach dem Format der Spiel-Kachelsätze
    (GmTileset + Animation). Im Spiel noch nicht ausprobiert (Test GmTileset steht aus)."""
    out = Path(out)
    for key in namen:
        n = key.split("/")[1][:-4]
        tsx = Path(ordner) / "kachelsaetze" / (n + ".tsx")
        ti = tmx.lies_tsx(tsx)
        aid, tid = eigene_kennungen(n)
        png = ti["image"].read_bytes()
        pw, ph = T.png_size(png)
        sprite = f"spr_kachel_{n}"
        d = out / "animations/MtTiles"; d.mkdir(parents=True, exist_ok=True)
        (d / f"{sprite}.png").write_bytes(png)
        schreibe(d / f"{sprite}.meta.toml", f'[meta_properties]\nid = "{aid}"\nasset_kind = "Animation"\n\n[asset_properties]\nframe_size = [{pw}, {ph}]\natlas = "Default"\n')
        d = out / "tiled/tile_sets/MtTiles"
        schreibe(d / f"{n}.tsx", f'<?xml version="1.0" encoding="UTF-8"?>\n<tileset version="1.10" tiledversion="1.11.2" name="{n}" tilewidth="16" tileheight="16" tilecount="{ti["tilecount"]}" columns="{ti["columns"]}">\n'
                 f' <properties>\n  <property name="maybe_animation_id" value="{aid}"/>\n  <property name="maybe_tileset_id" value="{tid}"/>\n </properties>\n'
                 f' <image source="../../../animations/MtTiles/{sprite}.png" width="{pw}" height="{ph}"/>\n</tileset>\n')
        schreibe(d / f"{n}.meta.toml", f'[meta_properties]\nid = "{tid}"\nasset_kind = "GmTileset"\n\n[asset_properties]\nsize = 16\ntarget_animation = "{aid}"\n')
