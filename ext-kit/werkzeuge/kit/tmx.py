"""Tiled-Dateien lesen, so wie Tiled sie speichert: .tmx (Karte), .tsx (Kachelsatz), .tiled-project.
Kodierungen: csv, base64 mit/ohne zlib oder gzip. Nicht lesbar (mit deutscher Meldung): zstd, unendliche Karten, isometrische Karten."""
import base64, gzip, json, struct, zlib
import xml.etree.ElementTree as ET
from pathlib import Path

FLAGS = 0xE0000000          # Spiegel-/Dreh-Bits der Kachelnummer
GID_MASK = 0x1FFFFFFF


class TmxFehler(Exception):
    pass


def _props(el):
    """<properties> eines Elements -> dict (Zahlen, Wahrheitswerte und Texte bekommen ihren Typ)."""
    out = {}
    p = el.find("properties")
    if p is None:
        return out
    for pr in p.findall("property"):
        v = pr.get("value")
        if v is None:                      # mehrzeiliger Text steht zwischen den Tags
            v = pr.text or ""
        t = pr.get("type", "string")
        if t == "int":
            v = int(v)
        elif t == "float":
            v = float(v)
        elif t == "bool":
            v = v == "true"
        out[pr.get("name")] = v
    return out


def _vorlage(tmx_pfad, ref):
    """Objektvorlage (.tx), auf die ein Objekt der Karte zeigt: Name, Klasse, Größe, Punkt und Eigenschaften. Die Karte speichert nur, was abweicht."""
    if not ref:
        return {}
    try:
        o = ET.parse(Path(tmx_pfad).parent / ref).getroot().find("object")
    except (ET.ParseError, OSError):
        raise TmxFehler(f"Die Objektvorlage '{ref}' ist nicht lesbar oder fehlt.")
    if o is None:
        return {}
    return {"name": o.get("name"), "class": o.get("class"), "type": o.get("type"), "width": o.get("width"), "height": o.get("height"),
            "point": o.find("point") is not None, "props": _props(o)}


def lies_tsx(path):
    path = Path(path)
    try:
        r = ET.parse(path).getroot()
    except ET.ParseError as e:
        raise TmxFehler(f"Die Kachelsatz-Datei ist nicht lesbar ({e}).")
    img = r.find("image")
    return {
        "name": r.get("name", path.stem), "tilewidth": int(r.get("tilewidth", 0)), "tileheight": int(r.get("tileheight", 0)),
        "tilecount": int(r.get("tilecount", 0)), "columns": int(r.get("columns", 0)), "margin": int(r.get("margin", 0)),
        "spacing": int(r.get("spacing", 0)), "props": _props(r),
        "image": (path.parent / img.get("source")).resolve() if img is not None and img.get("source") else None,
        "image_size": (int(img.get("width", 0)), int(img.get("height", 0))) if img is not None else None,
    }


def _decode_data(d, width, height):
    enc, comp = d.get("encoding"), d.get("compression")
    if enc == "csv" or enc is None and (d.text or "").strip()[:1].isdigit():
        vals = [int(x) for x in (d.text or "").replace("\n", "").split(",") if x.strip()]
    elif enc == "base64":
        raw = base64.b64decode("".join((d.text or "").split()))
        if comp == "zlib":
            raw = zlib.decompress(raw)
        elif comp == "gzip":
            raw = gzip.decompress(raw)
        elif comp == "zstd":
            raise TmxFehler("zstd")
        elif comp:
            raise TmxFehler(f"Unbekannte Kompression {comp}.")
        vals = list(struct.unpack("<%dI" % (len(raw) // 4), raw))
    else:
        raise TmxFehler("Die Kachelebene ist in einer Form gespeichert, die das Werkzeug nicht kennt.")
    if len(vals) != width * height:
        raise TmxFehler(f"Eine Kachelebene hat {len(vals)} statt {width * height} Kacheln.")
    return vals


def lies_tmx(path):
    """-> dict mit width, height, tilewidth, tileheight, orientation, infinite, props, tilesets, layers.
    Ebenen in Gruppen werden mit ihren Namen flach eingereiht (die Anleitung rät von Gruppen ab)."""
    path = Path(path)
    try:
        r = ET.parse(path).getroot()
    except ET.ParseError as e:
        raise TmxFehler(f"Die Kartendatei ist nicht lesbar ({e}).")
    if r.tag != "map":
        raise TmxFehler("Das ist keine Tiled-Karte.")
    m = {"path": path, "width": int(r.get("width")), "height": int(r.get("height")), "tilewidth": int(r.get("tilewidth")),
         "tileheight": int(r.get("tileheight")), "orientation": r.get("orientation"), "infinite": r.get("infinite") == "1",
         "class": r.get("class") or r.get("type") or "", "props": _props(r), "tilesets": [], "layers": []}
    for ts in r.findall("tileset"):
        e = {"firstgid": int(ts.get("firstgid")), "source": None, "embedded": None}
        if ts.get("source"):
            e["source"] = (path.parent / ts.get("source")).resolve()
        else:
            img = ts.find("image")
            e["embedded"] = {"name": ts.get("name"), "tilewidth": int(ts.get("tilewidth", 0)), "tilecount": int(ts.get("tilecount", 0)),
                             "image": img.get("source") if img is not None else None}
        m["tilesets"].append(e)
    if m["infinite"]:
        return m                              # der Prüfer meldet das, Ebenen werden nicht gelesen

    def walk(parent, prefix=""):
        for el in parent:
            if el.tag == "group":
                walk(el, prefix)
            elif el.tag == "layer":
                d = el.find("data")
                try:
                    data = _decode_data(d, int(el.get("width", m["width"])), int(el.get("height", m["height"])))
                except TmxFehler as e:
                    if str(e) == "zstd":
                        data = None
                    else:
                        raise
                m["layers"].append({"name": el.get("name"), "type": "tilelayer", "data": data, "visible": el.get("visible", "1") != "0", "props": _props(el), "id": int(el.get("id", 0))})
            elif el.tag == "objectgroup":
                objs = []
                for o in el.findall("object"):
                    vb = _vorlage(path, o.get("template"))
                    def attr(n, vorgabe=""):
                        return o.get(n) if o.get(n) is not None else vb.get(n, vorgabe)
                    obj = {"id": int(o.get("id", 0)), "name": attr("name") or "", "class": o.get("class") or o.get("type") or vb.get("class") or vb.get("type") or "",
                           "x": float(o.get("x", 0)), "y": float(o.get("y", 0)), "width": float(attr("width", 0) or 0), "height": float(attr("height", 0) or 0),
                           "point": o.find("point") is not None or vb.get("point", False), "props": {**vb.get("props", {}), **_props(o)}, "template": o.get("template"), "gid": o.get("gid")}
                    objs.append(obj)
                m["layers"].append({"name": el.get("name"), "type": "objectgroup", "objects": objs, "props": _props(el), "id": int(el.get("id", 0))})
    walk(r)
    return m


def gid_zu_satz(m, gid):
    """gid einer Karte -> (Kachelsatz-Eintrag, lokale Nummer). Leer = (None, 0). Spiegelbits bleiben beim Aufrufer."""
    g = gid & GID_MASK
    if not g:
        return None, 0
    best = None
    for ts in m["tilesets"]:
        if ts["firstgid"] <= g and (best is None or ts["firstgid"] > best["firstgid"]):
            best = ts
    return best, (g - best["firstgid"] if best else 0)


def lies_projekt(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def klassen_vorgaben(projekt_pfad):
    """Vorgabewerte der Klassen aus der .tiled-project-Datei: {Klasse: {Mitglied: Wert}}. Tiled schreibt unveränderte Werte nicht in die .tmx."""
    out = {}
    try:
        pj = lies_projekt(projekt_pfad)
    except (OSError, ValueError):
        return out
    for t in pj.get("propertyTypes", []):
        if t.get("type") == "class":
            out[t["name"]] = {m["name"]: m.get("value") for m in t.get("members", []) if "value" in m}
    return out
