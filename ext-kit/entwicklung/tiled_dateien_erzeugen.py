#!/usr/bin/env python3
"""Einmalig: schreibt das Tiled-Projekt, die Objektvorlagen (.tx) und die zwei leeren Kartenvorlagen des Beispiel-Arbeitsordners und lässt sie von
Tiled selbst neu speichern (tiled --export-map tmx), damit alle Dateien genau so aussehen, wie Tiled sie schreibt.
Aufruf: python3 -I ext-kit/entwicklung/tiled_dateien_erzeugen.py"""
import os, shutil, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ext-kit/werkzeuge"))
from kit import tiledprojekt  # noqa: E402

ARB = ROOT / "ext-kit/beispiel/Meine-Erweiterung"
EXT = "../spielinhalte/tiled/tile_sets/_GENERIC/tile_main_exteriors_spring.tsx"
SPERRE = "../kachelsaetze/sperre.tsx"

OBJEKTE = {   # Dateiname: (Name, Klasse, Breite, Höhe, Punkt)
    "tuer": ("tuer", "Tür", 32, 16, False), "startpunkt": ("start", "Startpunkt", 0, 0, True), "punkt": ("punkt", "Punkt", 0, 0, True),
    "ausloeser": ("ausloeser", "Auslöser", 32, 32, False), "kartenpunkt": ("kartenpunkt", "Kartenpunkt", 0, 0, True), "sperrflaeche": ("sperre", "Sperrfläche", 32, 32, False),
    "zustand": ("Zustand", "Zustand", 64, 64, False),
}


def tx(name, klasse, w, h, punkt):
    a = f' width="{w}" height="{h}"' if not punkt else ""
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<template>\n <object name="{name}" type="{klasse}"{a}>\n' + ("  <point/>\n" if punkt else "") + " </object>\n</template>\n"


def karte(breite, hoehe, boden, rand, innen):
    def csv(f):
        return ",\n".join(",".join(str(f(x, y)) for x in range(breite)) for y in range(hoehe))
    leer = csv(lambda x, y: 0)
    if innen:
        b = csv(lambda x, y: rand if x in (0, breite - 1) or y in (0, hoehe - 1) else boden)
    else:
        b = csv(lambda x, y: boden)
    ebenen = "".join(f' <layer id="{i}" name="{n}" width="{breite}" height="{hoehe}">\n  <data encoding="csv">\n{d}\n</data>\n </layer>\n'
                     for i, (n, d) in enumerate([("Boden", b), ("Deko unten", leer), ("Über der Figur", leer), ("Sperrfläche", leer)], 1))
    tuer = (f'  <object id="1" template="objekte/tuer.tx" x="{(breite // 2 - 1) * 16}" y="{(hoehe - 1) * 16}"/>\n' if innen else "")
    start = f'  <object id="2" template="objekte/startpunkt.tx" x="{breite * 8}" y="{(hoehe - 3) * 16 if innen else hoehe * 8}"/>\n'
    return (f'<?xml version="1.0" encoding="UTF-8"?>\n<map version="1.10" tiledversion="1.12.2" class="Ort" orientation="orthogonal" renderorder="right-down" width="{breite}" height="{hoehe}" '
            f'tilewidth="16" tileheight="16" infinite="0" nextlayerid="20" nextobjectid="10">\n <tileset firstgid="1" source="{EXT}"/>\n <tileset firstgid="4097" source="{SPERRE}"/>\n{ebenen}'
            f' <objectgroup id="10" name="Türen">\n{tuer} </objectgroup>\n <objectgroup id="11" name="Startpunkt">\n{start} </objectgroup>\n'
            ' <objectgroup id="12" name="Punkte"/>\n <objectgroup id="13" name="Kartenpunkte"/>\n <objectgroup id="14" name="Auslöser"/>\n <objectgroup id="15" name="Zustände"/>\n</map>\n')


def tiled_speichern(quelle, ziel):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    subprocess.run(["tiled", "--export-map", "tmx", str(quelle), str(ziel)], check=True, env=env, timeout=120)


def main():
    (ARB / "vorlagen/objekte").mkdir(parents=True, exist_ok=True)
    for n, a in OBJEKTE.items():
        (ARB / "vorlagen/objekte" / f"{n}.tx").write_text(tx(*a), encoding="utf-8", newline="\n")
    (ARB / tiledprojekt.PROJEKT).write_text(__import__("json").dumps(tiledprojekt.projekt_dict(["zz_mt_dorf", "zz_mt_dorf_laden"]), indent=4, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    for name, text in (("vorlage-aussen", karte(40, 30, 67, 0, False)), ("vorlage-innen", karte(14, 12, 65, 207, True))):
        (ARB / "vorlagen" / f"{name}.tmx").write_text(text, encoding="utf-8", newline="\n")
    # Tiled schreibt jede Karte noch einmal selbst (so sehen die Dateien aus, als hätte sie jemand in Tiled gespeichert). Dazu braucht es die
    # Kachelsätze des Spiels: eine Wegwerfkopie des Ordners im Scratch bekommt die geholten Spielinhalte (nur dort, nie ins Repo).
    spiel = Path(sys.argv[1]).resolve()
    tmp = Path(sys.argv[2]).resolve() / "arb"
    shutil.rmtree(tmp, ignore_errors=True)
    shutil.copytree(ARB, tmp)
    os.symlink(spiel, tmp / "spielinhalte")
    (tmp / "_neu").mkdir()
    for k in list((tmp / "vorlagen").glob("*.tmx")) + list((tmp / "karten").glob("*.tmx")):
        tiled_speichern(k, tmp / "_neu" / k.name)
        shutil.copyfile(tmp / "_neu" / k.name, ARB / k.relative_to(tmp))
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
