"""Vorschaubilder für den Katalog (nur lokal, aus den geholten Spielinhalten, nie im Paket): ein Pixel je Kachel, die Farbe ist der Mittelwert der Kachel.
Sie zeigen Form und Farbe eines Ortes, keine Einzelheiten."""
import re, struct, zlib
from pathlib import Path

from . import bild, tmx

GROESSE = 128          # kürzeste Seite des Vorschaubildes in Pixeln mindestens (ganzzahlig vergrößert)
UEBERSPRINGEN = ("__META", "__gm_import")      # Kachelsätze ohne Bild im Spiel (Kollision, Regeln)


def _png(w, h, zeilen):
    raw = b"".join(b"\0" + z for z in zeilen)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")


def satz_mittel(tsx_pfad, cache):
    """Kachelsatz -> Liste (r, g, b, a) je lokale Kachelnummer (None: nicht lesbar). Jeder Satz wird nur einmal gelesen."""
    key = str(tsx_pfad)
    if key in cache:
        return cache[key]
    cache[key] = None
    if any(s in key for s in UEBERSPRINGEN):
        return None
    d = tmx.lies_tsx(tsx_pfad)
    if not d["image"] or not d["image"].exists() or not d["columns"] or not d["tilewidth"]:
        return None
    rows = bild.pixel_rgba(d["image"].read_bytes())
    if rows is None:
        return None
    tw, th, sp, mg = d["tilewidth"], d["tileheight"], d["spacing"], d["margin"]
    out = []
    for n in range(d["tilecount"]):
        x0, y0 = mg + (n % d["columns"]) * (tw + sp), mg + (n // d["columns"]) * (th + sp)
        r = g = b = a = 0
        for y in range(y0, min(y0 + th, len(rows))):
            z = rows[y]
            for x in range(x0 * 4, min((x0 + tw) * 4, len(z)), 4):
                al = z[x + 3]
                if al:
                    r += z[x] * al; g += z[x + 1] * al; b += z[x + 2] * al; a += al
        out.append((r // a, g // a, b // a, a // (tw * th)) if a else (0, 0, 0, 0))
    cache[key] = out
    return out


def ort_vorschau(tmx_pfad, cache):
    """PNG-Bytes der Vorschau einer Karte oder None (Karte ohne lesbare Kacheln)."""
    m = tmx.lies_tmx(tmx_pfad)
    w, h = m["width"], m["height"]
    if m["infinite"] or w < 1 or h < 1:
        return None
    hg = re.search(r'backgroundcolor="#([0-9a-fA-F]{6})"', Path(tmx_pfad).read_text(encoding="utf-8", errors="replace")[:1500])
    bg = tuple(int(hg.group(1)[i:i + 2], 16) for i in (0, 2, 4)) if hg else (60, 60, 60)
    R, G, B = [bg[0]] * (w * h), [bg[1]] * (w * h), [bg[2]] * (w * h)
    gezeichnet = 0
    for ebene in m["layers"]:
        if ebene["type"] != "tilelayer" or not ebene["data"] or not ebene["visible"]:
            continue
        farbe = {}                                           # gid -> (r, g, b, a) für diese Ebene
        for i, gid in enumerate(ebene["data"]):
            if not gid:
                continue
            g = gid & tmx.GID_MASK
            c = farbe.get(g)
            if c is None:
                ts, nr = tmx.gid_zu_satz(m, g)
                mit = satz_mittel(ts["source"], cache) if ts and ts["source"] else None
                c = farbe[g] = mit[nr] if mit and nr < len(mit) else (0, 0, 0, 0)
            if c[3]:
                a = c[3]
                R[i] = (c[0] * a + R[i] * (255 - a)) // 255; G[i] = (c[1] * a + G[i] * (255 - a)) // 255; B[i] = (c[2] * a + B[i] * (255 - a)) // 255
                gezeichnet += 1
    if not gezeichnet:
        return None
    k = max(1, GROESSE // min(w, h))
    zeilen = []
    for y in range(h):
        z = b"".join(bytes((R[y * w + x], G[y * w + x], B[y * w + x], 255)) * k for x in range(w))
        zeilen.extend([z] * k)
    return _png(w * k, h * k, zeilen)
