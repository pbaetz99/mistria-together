"""Baut aus dem Arbeitsordner den Mod-Ordner MistriaTogetherExt (nach _bau/paket/). Tabellen und Texte werden übernommen, Karten, Gespräche und
Szenen umgewandelt, Bilder mit Meta-Dateien versehen. Nichts davon fasst das Spiel an."""
import hashlib, json, re, shutil
from pathlib import Path

from . import bild, karten, texte, tmx
from .arbeit import Arbeit
from .common import EXT_MOD_NAME, Abbruch, HEX16, kit_info, leeren_ordner, lies_text, schreibe, sichere_arbeit, toml_str

import tiled_to_mistria as T  # noqa: E402

BEREICH_RE = re.compile(r'"@bereich:([a-z0-9_]+)/([^"]+)"')
FIGUR_TEILE = [(f"{art}_{rich}", rich, art) for art in ("idle", "walk") for rich in ("south", "north", "east")]
PLATZHALTER_TEXT = "(noch kein Text)"
TAGES_STUFEN = ("h0", "h2", "h4")
GESCHENK_ARTEN = ("loved", "liked", "disliked", "neutral")


def camel(sprite):
    return "".join(p.capitalize() for p in sprite.split("_"))


def text_kopie(src, dst):
    t = Path(src).read_bytes()
    try:
        s = t.decode("utf-8-sig")
    except UnicodeDecodeError:
        s = t.decode("cp1252")
    schreibe(dst, s)


def meta_anim(name, groesse, frames=None, dauer=None, offset=None, atlas=None):
    s = f'[meta_properties]\nid = "{HEX16(name)}"\nasset_kind = "Animation"\n\n[asset_properties]\nframe_size = [{groesse[0]}, {groesse[1]}]\n'
    if frames:
        s += f"frame_len = {frames}\n"
    if dauer:
        s += f"duration = {dauer}\n"
    if atlas:
        s += f'atlas = "{atlas}"\n'
    if offset == "mitte":
        s += '\n[asset_properties.offset]\nhorizontal = "Middle"\nvertical = "Middle"\n'
    elif offset:
        s += f"\n[asset_properties.offset]\nhorizontal = {offset[0]:.1f}\nvertical = {offset[1]:.1f}\n"
    return s


def figuren_dateien(ordner, sprite, out):
    """bilder/figuren/<sprite>/spr_*.png -> animations/NPCs/<Name>/ mit Meta-Dateien. -> Anzahl der geschriebenen Bilder."""
    src = Path(ordner) / "bilder" / "figuren" / sprite
    dst = Path(out) / "animations" / "NPCs" / camel(sprite)
    n = 0
    teile = [(f"spr_npc_{sprite}_{t}", (80, 80), 4 if t.startswith("walk") else None, 0.15 if t.startswith("walk") else None, (40, 54), "Default") for t, _, _ in FIGUR_TEILE]
    teile.append((f"spr_portrait_{sprite}_neutral", (296, 180), 2, 0.2, None, "PortraitsMisc"))
    for name, gr, fr, du, off, atlas in teile:
        p = src / (name + ".png")
        if not p.exists():
            continue
        dst.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(p, dst / p.name)
        schreibe(dst / (name + ".meta.toml"), meta_anim(name, gr, fr, du, off, atlas))
        n += 1
    return n


def baue_geprueft(ordner: Path, geloescht_ok: bool = False):
    from . import pruefen

    bericht = pruefen.pruefen(ordner, geloescht_ok)
    if bericht.fehler:
        raise Abbruch(bericht.voll() + "\n\nGebaut wird erst, wenn die Prüfung keine Fehler mehr meldet.")
    sichere_arbeit(ordner, ordner / "Sicherungen")
    return bauen(ordner)


def bauen(ordner, out_root=None, fassung_zaehlen=True):
    ordner = Path(ordner)
    a = Arbeit(ordner)
    if a.b.fehler:
        raise Abbruch("Der Ordner hat noch Fehler, die ein Bauen unmöglich machen (erst 3-Pruefen laufen lassen):\n" + a.b.text(5))
    cfg = a.cfg
    name = str(cfg.get("name", ""))
    out_root = Path(out_root) if out_root else ordner / "_bau" / "paket"
    out = out_root / EXT_MOD_NAME
    leeren_ordner(out_root)
    out.mkdir(parents=True)
    ki = kit_info()
    bereiche = {}

    # 1. Tabellen (fiddle/mt_ext) und Paketkopf
    for n in karten_tabellen():
        p = ordner / "tabellen" / f"{n}.toml"
        if p.exists():
            text_kopie(p, out / "fiddle" / "mt_ext" / f"{n}.toml")
    schreibe(out / "fiddle/mt_ext/paket.toml",
             f'format = 1\nname = {toml_str(name)}\nhome = {toml_str(cfg.get("home", ""))}\npraefix = {toml_str(cfg.get("praefix", ""))}\nprobe = [1]\n')

    # 2. Karten -> Orte
    sub_tabs, wm, eigene_saetze = [], "", set()
    for ort in sorted(a.karten):
        res = a.karten[ort]
        if res is None:
            continue
        seiten = ordner / "bilder" / "kartenseiten"
        sp = (seiten / f"{ort}.png").read_bytes() if (seiten / f"{ort}.png").exists() else None
        sy = (seiten / f"{ort}-symbol.png").read_bytes() if (seiten / f"{ort}-symbol.png").exists() else None
        info = karten.karte_schreiben(ordner, a.karten_pfade[ort], out, sp, sy)
        wm += info["world_mod"]
        eigene_saetze |= set(info["eigene_saetze"])
        for bn, rect in info["bereiche"].items():
            bereiche[(ort, bn)] = rect
        if info["eigene_seite"]:
            sub_tabs.append(ort)
    if eigene_saetze:
        karten.eigene_kachelsaetze(ordner, eigene_saetze, out)
    if sub_tabs:
        schreibe(out / "fiddle/ui/menus/sub_menus.toml", "[map]\n\ttab_order = [\n" + "".join(f'\t\t"{t}",\n' for t in T.TAB_ORDER + sub_tabs) + "\t]\n")

    # 3. Spieldaten (fiddle/): Gegenstände, Läden, Fische, Quests ... ; @bereich:<ort>/<name> wird zu den Zahlen des Auslösers
    sd = ordner / "spieldaten"
    spiel_world = ""
    if sd.is_dir():
        for p in sorted(sd.rglob("*")):
            if not p.is_file() or p.suffix != ".toml":
                continue
            rel = p.relative_to(sd)
            text = lies_text(p)[0]
            text = BEREICH_RE.sub(lambda m: "[" + ", ".join(map(str, bereiche.get((m.group(1), m.group(2)), [0, 0, 0, 0]))) + "]", text)
            if str(rel).replace("\\", "/") == "world_mod.toml":
                spiel_world = text
                continue
            schreibe(out / "fiddle" / rel, text)
    if wm or spiel_world:
        schreibe(out / "fiddle/world_mod.toml", spiel_world + (("\n" if spiel_world and not spiel_world.endswith("\n\n") else "") + wm if wm else ""))

    # 4. Gespräche und Szenen
    gesamt = set()
    for dn, bloecke in sorted(a.dialoge.items()):
        text = f"# Gebaut aus gespraeche/{dn}. Änderungen gehören in die .txt-Datei.\n" + "\n\n".join(texte.gespraech_toml(b) for b in bloecke) + "\n"
        schreibe(out / "t2/Conversations" / (Path(dn).stem + ".c.toml"), text)
        gesamt |= {b["name"] for b in bloecke}
    for p in sorted(a.dialog_raw):
        text_kopie(p, out / "t2/Conversations" / p.name)
        gesamt |= {k for k, v in a.dialog_raw[p].items() if isinstance(v, dict)}
    for sn, bloecke in sorted(a.szenen.items()):
        for b in bloecke:
            schreibe(out / "mist_scripts" / f"{b['name']}.mist", texte.szene_mist(b))
            schreibe(out / "mist_scripts" / f"{b['name']}.meta.toml", texte.szene_meta(b["name"]))
            schreibe(out / "t2/Cutscenes/Extension" / f"{b['name']}.c.toml", texte.gespraech_toml(b, sprecher_vorgabe="adeline") + "\n")
            gesamt.add(b["name"])
    fehlende = fehlende_gespraeche(a, gesamt)
    if fehlende:
        schreibe(out / "t2/Conversations/zz_platzhalter.c.toml", "# Platzhalter für Gespräche, die noch fehlen (3-Pruefen nennt sie).\n" + "\n".join(
            f'[{n}]\nkind = "gameplay_triggered"\nspeaker = "adeline"\nportrait = "neutral"\nlocal = {toml_str(PLATZHALTER_TEXT)}\n' for n in sorted(fehlende)))

    # 5. Bilder
    figs = (a.tab.get("figuren") or {})
    for fid in figs.get("ids", []):
        sprite = (figs.get(fid) or {}).get("sprite")
        if sprite:
            figuren_dateien(ordner, sprite, out)
    gi = ordner / "bilder" / "gegenstaende"
    for p in sorted(gi.glob("*.png")) if gi.is_dir() else []:
        d = out / "animations/MtItems"; d.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(p, d / p.name)
        b = p.read_bytes()
        k = bild.kopf(b)
        schreibe(d / (p.stem + ".meta.toml"), meta_anim(p.stem, (k["breite"], k["hoehe"]), atlas="UI", offset="mitte"))

    # 6. Manifest, Marker und Fassung
    schreibe(out / "manifest.json", manifest_text())
    ausgabe_lesbar(out)
    summe = pruefsumme(out)
    pt = out / "fiddle/mt_ext/paket.toml"
    pt.write_bytes(pt.read_bytes() + f'kennung = "{summe}"\n'.encode())    # der Mod hängt sie an die Erweiterungs-Kennung: auch ein anderes Bild oder eine andere Karte gilt als andere Erweiterung
    fp = ordner / "_bau" / "fassung.txt"
    sp = ordner / "_bau" / "pruefsumme.txt"
    fassung = int(fp.read_text().strip()) if fp.exists() else 0
    alt = sp.read_text().strip() if sp.exists() else ""
    if fassung_zaehlen and alt != summe:
        fassung += 1
    fp.parent.mkdir(parents=True, exist_ok=True)
    fp.write_text(str(fassung)); sp.write_text(summe)
    schreibe(out / "BAUKASTEN.txt", f"Erweiterung {name}, Fassung {fassung}, Prüfsumme {summe}\nGebaut mit dem Mistria-Together-Baukasten (Format {ki.get('kit_format', 1)}).\n")
    (ordner / "_bau" / "kennung.txt").write_text(f"{name} Fassung {fassung} {summe}\n")
    return {"paket": out, "name": name, "fassung": fassung, "pruefsumme": summe, "ids": sorted(a.eigene_ids()), "dateien": sum(1 for p in out.rglob("*") if p.is_file())}


def manifest_text():
    return json.dumps({"name": EXT_MOD_NAME, "author": "Mistria Together", "version": kit_info().get("mod_min", "0.0.0"), "minInstallerVersion": "0.18.0", "manifestVersion": 1}, indent=4) + "\n"


def ausgabe_lesbar(out):
    """Letzte Sicherung: jede erzeugte .toml, .tmx und .tsx muss sich wieder lesen lassen. Sonst hätte ein Wert, den die Prüfung nicht kannte, das Paket zerstört."""
    import xml.etree.ElementTree as ET, tomllib
    for p in sorted(Path(out).rglob("*")):
        try:
            if p.suffix == ".toml":
                tomllib.loads(p.read_text(encoding="utf-8"))
            elif p.suffix in (".tmx", ".tsx"):
                ET.parse(p)
        except (tomllib.TOMLDecodeError, ET.ParseError, UnicodeDecodeError) as e:
            raise Abbruch(f"Beim Bauen ist eine ungültige Datei entstanden: {p.relative_to(out)} ({e}). Das ist ein Fehler im Werkzeug oder ein Wert, den die Prüfung nicht erkannt hat. "
                          "Schicke den Fehlerbericht (8-Fehlerbericht) an die Person, die dir den Baukasten gegeben hat.")


def karten_tabellen():
    from .arbeit import KIT_TABELLEN
    return KIT_TABELLEN


def fehlende_gespraeche(a, vorhanden):
    """Gespräche, die die Tabellen oder der Mod verlangen und die der Autor noch nicht geschrieben hat."""
    pre = a.prefix()
    soll = set()
    figs = a.tab.get("figuren") or {}
    for fid in figs.get("ids", []):
        f = figs.get(fid) or {}
        if f.get("herzen", True) is not False:
            soll |= {f"{pre}{fid}_talk_{t}" for t in TAGES_STUFEN}
        elif f.get("standard"):
            soll.add(f["standard"])
        for r in f.get("regeln", []):
            if r.get("gespraech"):
                soll.add(r["gespraech"])
    if any((figs.get(fid) or {}).get("herzen", True) is not False for fid in figs.get("ids", [])):
        soll |= {f"{pre}gift_{k}" for k in GESCHENK_ARTEN}
    for z in (a.tab.get("story") or {}).get("szenen", {}):
        soll.add(z)
    return {n for n in soll if n not in vorhanden}


def pruefsumme(paket):
    """Kennung des Pakets (ohne BAUKASTEN.txt und ohne die Zeile 'kennung' in paket.toml): je Datei Pfad und genau die Bytes, die eingebaut werden.
    Text mit LF; PNG als bereinigte Datei (IHDR, PLTE, tRNS, IDAT, IEND), so wie die Weitergabe sie schreibt. Gleich auf Windows und Linux, beim Bauen und beim Einbau."""
    h = hashlib.sha1()
    for p in sorted(Path(paket).rglob("*")):
        if not p.is_file() or p.name == "BAUKASTEN.txt":
            continue
        rel = str(p.relative_to(paket)).replace("\\", "/")
        h.update(rel.encode() + b"\0")
        b = p.read_bytes()
        if p.name == "paket.toml":
            b = b"".join(z for z in b.replace(b"\r\n", b"\n").splitlines(True) if not z.startswith(b"kennung"))
        if p.suffix.lower() == ".png":
            try:
                h.update(bild.bereinigt(b))
            except bild.PngFehler as e:
                raise Abbruch(f"Das Bild {rel} ist kein vollständiges PNG: {e}")
        else:
            h.update(b.replace(b"\r\n", b"\n"))
    return h.hexdigest()[:12]
