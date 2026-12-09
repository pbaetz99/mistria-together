"""PNG-Hilfen ohne Zusatzprogramme: Kopf lesen, Alpha prüfen, inhaltsgleiche Prüfsumme (unabhängig von der Kompression)."""
import hashlib, struct, zlib

SIG = b"\x89PNG\r\n\x1a\n"
MAX_BILD_PIXEL = 64 * 2**20     # 8192 x 8192: ein PNG mit größeren Maßen im Kopf lässt MOMI oder das Spiel hängen


class PngFehler(Exception):
    pass


def chunks(b):
    if b[:8] != SIG:
        raise PngFehler("Das ist keine PNG-Datei.")
    i = 8
    while i + 8 <= len(b):
        n, t = struct.unpack(">I4s", b[i:i + 8])
        yield t, b[i + 8:i + 8 + n]
        i += 12 + n


BEHALTEN = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"}


def bereinigt(b):
    """Dasselbe Bild ohne Zusatzdaten: nur IHDR, PLTE, tRNS, IDAT, IEND (Texte, EXIF, Pfade und Programmnamen des Autors fallen weg, ebenso alles hinter IEND)."""
    if b[:8] != SIG:
        raise PngFehler("Das ist keine PNG-Datei.")
    out, i = [SIG], 8
    while i + 12 <= len(b):
        n, t = struct.unpack(">I4s", b[i:i + 8])
        if i + 12 + n > len(b):
            raise PngFehler("Die PNG-Datei ist abgeschnitten.")
        if t in BEHALTEN:
            out.append(b[i:i + 12 + n])
        i += 12 + n
        if t == b"IEND":
            return b"".join(out)
    raise PngFehler("Der Abschluss (IEND) der PNG-Datei fehlt.")


def kopf(b):
    """-> dict(breite, hoehe, tiefe, farbtyp, interlace)"""
    for t, d in chunks(b):
        if t == b"IHDR":
            w, h, bd, ct, _, _, il = struct.unpack(">IIBBBBB", d[:13])
            return {"breite": w, "hoehe": h, "tiefe": bd, "farbtyp": ct, "interlace": il}
    raise PngFehler("Der Kopf der PNG-Datei fehlt.")


KANAELE = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))   # x0, y0, dx, dy


def entpackte_groesse(k):
    """Größe der Bilddaten nach dem Entpacken, wie Breite, Höhe, Tiefe und Farbtyp sie vorgeben (je Zeile ein Filterbyte)."""
    bits = KANAELE.get(k["farbtyp"], 4) * k["tiefe"]
    zeile = lambda breite: (breite * bits + 7) // 8 + 1
    if not k["interlace"]:
        return zeile(k["breite"]) * k["hoehe"]
    gesamt = 0
    for x0, y0, dx, dy in ADAM7:
        bw, bh = (k["breite"] - x0 + dx - 1) // dx, (k["hoehe"] - y0 + dy - 1) // dy
        if bw > 0 and bh > 0:
            gesamt += zeile(bw) * bh
    return gesamt


def entpackt(b):
    """Die entpackten Bilddaten (IDAT) eines PNG, nie mehr als die Maße im Kopf erlauben: eine Entpack-Bombe aus fremdem Paket wird abgebrochen, bevor sie Speicher frisst.
    Die Pixelgrenze gilt zuerst, sie hält auch die Größe (höchstens 8 Byte je Pixel) in Grenzen."""
    k = kopf(b)
    if k["breite"] * k["hoehe"] > MAX_BILD_PIXEL:
        raise PngFehler(f"Das Bild ist mit {k['breite']} x {k['hoehe']} Pixeln zu groß (erlaubt: {MAX_BILD_PIXEL // 2**20} Millionen Pixel).")
    soll = entpackte_groesse(k)
    try:
        raw = zlib.decompressobj().decompress(b"".join(d for t, d in chunks(b) if t == b"IDAT"), soll + 1)
    except zlib.error:
        raise PngFehler("Die Bilddaten der PNG-Datei sind beschädigt.")
    if len(raw) > soll:
        raise PngFehler("Die Bilddaten der PNG-Datei entpacken sich zu mehr Daten, als ihre Maße zulassen.")
    return raw


def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else (b if pb <= pc else c)


def pixel_rgba(b):
    """Zeilen aus (r, g, b, a) für 8-Bit-RGBA ohne Interlace; sonst None."""
    k = kopf(b)
    if (k["tiefe"], k["farbtyp"], k["interlace"]) != (8, 6, 0):
        return None
    raw = entpackt(b)
    w, h, bpp = k["breite"], k["hoehe"], 4
    stride = w * bpp
    rows, prev = [], bytearray(stride)
    pos = 0
    for _ in range(h):
        f = raw[pos]; line = bytearray(raw[pos + 1:pos + 1 + stride]); pos += 1 + stride
        if f == 1:
            for i in range(bpp, stride): line[i] = (line[i] + line[i - bpp]) & 255
        elif f == 2:
            for i in range(stride): line[i] = (line[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride): line[i] = (line[i] + ((line[i - bpp] if i >= bpp else 0) + prev[i]) // 2) & 255
        elif f == 4:
            for i in range(stride): line[i] = (line[i] + _paeth(line[i - bpp] if i >= bpp else 0, prev[i], prev[i - bpp] if i >= bpp else 0)) & 255
        rows.append(line); prev = line
    return rows


def halbtransparent(b):
    """Anzahl der Pixel, deren Alpha weder 0 noch 255 ist (None, wenn das Format nicht gelesen werden kann)."""
    rows = pixel_rgba(b)
    if rows is None:
        return None
    return sum(1 for line in rows for a in line[3::4] if 0 < a < 255)


PIXEL_GRENZE = 16384   # Pixel: bis zu dieser Größe (128 x 128) zählt der reine Bildinhalt, egal wie das Bild gespeichert wurde (Filter, Kompression); größere Bilder zählen mit ihren entpackten Daten


def inhalt_hash(b):
    """Prüfsumme über den Bildinhalt: gleich für dasselbe Bild, egal wie stark es komprimiert oder neu gespeichert wurde (kleine RGBA-Bilder: über die Pixel)."""
    h = hashlib.sha1()
    try:
        k = kopf(b)
        if k["breite"] * k["hoehe"] <= PIXEL_GRENZE:
            rows = pixel_rgba(b)
            if rows is not None:
                h.update(b"px%d,%d:" % (k["breite"], k["hoehe"]))
                for r in rows:
                    h.update(r)
                return h.hexdigest()
        for t, d in chunks(b):
            if t == b"IHDR":
                h.update(d)
        h.update(entpackt(b))
    except Exception:
        h.update(b)
    return h.hexdigest()
