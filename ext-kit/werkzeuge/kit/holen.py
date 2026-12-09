"""'Spielinhalte holen': entpackt aus der eigenen Spielinstallation Kachelsätze (.tsx mit PNG), Kartenvorlagen, Objektvorlagen, einen Katalog mit
Vorschaubildern und Kennungslisten in einen Ordner auf diesem PC. Das Archiv wird nur gelesen. Diese Dateien bleiben lokal: sie gehören nie ins
Repo, ins Baukasten-Paket oder in ein Weitergabe-Paket."""
import hashlib, html, posixpath, re, shutil, sys, time, tomllib, zipfile
from pathlib import Path

from . import bild as png, spiel, vorschau
from .pruefen import kurzer_pfad_tipp as pruefen_tipp
from .common import Abbruch, achtung, leeren_ordner, ok, say, schritt, schreibe, MAX_PFAD

import tiled_to_mistria as T  # noqa: E402  (png_bytes für Ersatzbilder)

MIN_FREI = 1_000_000_000
WINDOWS_MAX = 258
LIES_MICH = """Spielinhalte aus deiner Spielinstallation (Stand: {stand})

Diese Dateien gehören dem Spiel, nicht dir. Sie bleiben auf diesem PC. Sie werden nie in eine Erweiterung, die du weitergibst, hineingepackt:
Dort stehen nur die Namen (Kennungen), und jeder Mitspielende benutzt seine eigenen Spieldateien.

  tiled\\       Tiled-Projekt des Spiels: Kachelsätze (.tsx), Spielkarten (rooms), Objektvorlagen (templates)
  animations\\  die Bilder dazu
  katalog\\     index.html: alle Gegenstände, Objekte, Kachelsätze, Figuren und Orte mit Bild und Kennung (im Browser öffnen)
  ids\\         Listen aller Kennungen (eine je Zeile); damit prüft '3-Pruefen', ob ein Name im Spiel existiert
  stand.txt    Spielversion und Zahlen; nach einem Spielupdate '2-Spielinhalte-holen' noch einmal ausführen

Dieser Ordner darf jederzeit gelöscht werden, '2-Spielinhalte-holen' legt ihn neu an.
"""


def sicherer_pfad(name):
    n = posixpath.normpath(name)
    if n.startswith(("/", "..")) or "/../" in "/" + n or ":" in n.split("/")[0]:
        return None
    return n


def archiv_oeffnen(spielordner):
    for n in ("assets.bak.zip", "assets.zip"):
        p = Path(spielordner) / n
        if p.exists():
            return zipfile.ZipFile(p), p
    raise Abbruch("Im Spielordner liegt weder 'assets.bak.zip' noch 'assets.zip'. Ist das Spiel fertig installiert und hast du es einmal gestartet?")


def toml_zu(z, name):
    try:
        return tomllib.loads(z.read(name).decode("utf-8-sig"))
    except (KeyError, tomllib.TOMLDecodeError, UnicodeDecodeError):
        return {}


def tabellen(z, namen):
    """Alle obersten Tabellen (außer 'default') der genannten TOML-Dateien."""
    out = {}
    for n in namen:
        for k, v in toml_zu(z, n).items():
            if isinstance(v, dict) and k != "default":
                out[k] = v
    return out


def png_frame(grösse):
    return f"width:{grösse[0]}px;height:{grösse[1]}px"


def holen(a, ordner):
    t0 = time.time()
    spielordner = spiel.finde_spiel(getattr(a, "spiel", None))
    z, zpfad = archiv_oeffnen(spielordner)
    ziel = Path(a.nach).resolve() if getattr(a, "nach", None) else Path(ordner) / "spielinhalte"
    infos = {i.filename: i for i in z.infolist() if not i.filename.endswith("/")}
    lang = max(len(n) for n in infos)
    if len(str(ziel)) + lang > WINDOWS_MAX and (spiel.IST_WINDOWS or len(str(ziel)) > MAX_PFAD):
        raise Abbruch(f"Der Pfad '{ziel}' ist zu lang: Die Spielinhalte haben Dateipfade mit bis zu {lang} Zeichen, Windows erlaubt etwa {WINDOWS_MAX} insgesamt. "
                      + pruefen_tipp())
    if ziel.exists() and any(ziel.iterdir()) and not (ziel / "stand.txt").exists():
        raise Abbruch(f"Der Ordner '{ziel}' existiert schon, stammt aber nicht von diesem Werkzeug (es fehlt stand.txt). Es wird nichts überschrieben. Benenne ihn um oder verschiebe ihn und starte noch einmal.")
    ziel.parent.mkdir(parents=True, exist_ok=True)
    frei = shutil.disk_usage(ziel.parent).free
    if frei < MIN_FREI:
        raise Abbruch(f"Auf dem Laufwerk sind nur {frei // 2**20} MB frei, es werden etwa 300 MB gebraucht.")
    neu = ziel.parent / (ziel.name + ".neu")
    leeren_ordner(neu)
    neu.mkdir(parents=True)
    schritt(f"Spielinhalte holen aus {zpfad.name} ({len(infos)} Dateien) ...")
    meldungen = []

    # 1. Auspacken: tiled/** und alle PNG unter animations/
    z_tiled = z_png = 0
    prueffsummen = []
    bytes_gesamt = 0
    for i, (name, inf) in enumerate(sorted(infos.items())):
        if not name.startswith("assets/"):
            continue
        rel = sicherer_pfad(name[len("assets/"):])
        if rel is None:
            meldungen.append(f"unsicherer Pfad übersprungen: {name}")
            continue
        if not (rel.startswith("tiled/") or (rel.startswith("animations/") and rel.endswith(".png"))):
            continue
        ziel_datei = neu / rel
        ziel_datei.parent.mkdir(parents=True, exist_ok=True)
        data = z.read(name)
        ziel_datei.write_bytes(data)
        bytes_gesamt += len(data)
        if rel.endswith(".png"):
            z_png += 1
            prueffsummen.append(hashlib.sha1(data).hexdigest() + "\t" + png.inhalt_hash(data) + "\t" + rel)   # Datei- und Bildinhaltssumme: auch eine neu gespeicherte Kopie fällt auf
        else:
            z_tiled += 1
        if (z_tiled + z_png) % 5000 == 0:
            say(f"  ... {z_tiled + z_png} Dateien")
    ok(f"{z_tiled} Tiled-Dateien und {z_png} Bilder entpackt ({bytes_gesamt // 2**20} MB).")

    # 2. Fehlende Bilder, auf die Kachelsätze zeigen, durch durchsichtige ersetzen (das Spiel selbst hat ein Bild nicht mitgeliefert)
    ersetzt = []
    tsx_liste = sorted((neu / "tiled").rglob("*.tsx"))
    for p in tsx_liste:
        text = p.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r'<image source="([^"]+)"(?:[^>]*?width="(\d+)")?(?:[^>]*?height="(\d+)")?', text):
            ref = (p.parent / html.unescape(m.group(1)))
            try:
                ref = Path(posixpath.normpath(ref.as_posix()))
            except ValueError:
                continue
            if not ref.exists() and ref.suffix == ".png" and neu in ref.parents:
                w, h = int(m.group(2) or 16), int(m.group(3) or 16)
                ref.parent.mkdir(parents=True, exist_ok=True)
                ref.write_bytes(T.png_bytes(w, h, [[(0, 0, 0, 0)] * w for _ in range(h)]))
                ersetzt.append(ref.name)
    if ersetzt:
        meldungen.append(f"{len(ersetzt)} Bild(er), das(die) das Spiel selbst nicht mitliefert, durch durchsichtige ersetzt: {', '.join(sorted(set(ersetzt))[:3])}")

    # 3. Listen
    schritt("Listen und Katalog bauen ...")
    namen_in = lambda pre, end: [n for n in infos if n.startswith(pre) and n.endswith(end)]
    items = tabellen(z, namen_in("assets/fiddle/items/", ".toml"))
    laeden = tabellen(z, ["assets/fiddle/stores.toml"])
    fische = tabellen(z, ["assets/fiddle/fish.toml"])
    lichter = tabellen(z, ["assets/fiddle/lights.toml"])
    lieder = tabellen(z, ["assets/fiddle/songs.toml"])
    monster = tabellen(z, namen_in("assets/fiddle/monsters/", ".toml"))
    protos = tabellen(z, namen_in("assets/fiddle/object_prototypes/", ".toml"))
    quests = tabellen(z, namen_in("assets/fiddle/quests/", ".toml"))
    briefe = tabellen(z, ["assets/fiddle/letters.toml"])
    orte = tabellen(z, ["assets/fiddle/locations.toml"])
    szenen = tabellen(z, ["assets/fiddle/cutscenes.toml"])
    figuren = {Path(n).stem: toml_zu(z, n) for n in namen_in("assets/fiddle/npcs/", ".toml")}
    mist = {Path(n).stem for n in namen_in("assets/mist_scripts/", ".mist")}
    sprites = {}
    for r in (s.split("\t")[2] for s in prueffsummen):
        sprites.setdefault(Path(r).stem, r)
    raeume = {}
    for n in namen_in("assets/tiled/rooms/", ".tmx"):
        raeume[Path(n).stem[3:] if Path(n).stem.startswith("rm_") else Path(n).stem] = n
    objekte = set(protos) | {Path(n).stem for n in namen_in("assets/tiled/templates/", ".tx") if Path(n).stem.startswith("obj_")}
    kachelsaetze = {p.relative_to(neu / "tiled").as_posix() for p in tsx_liste if p.name != "__gm_import.tsx"}
    punkte = {}
    for ort, n in raeume.items():
        text = z.read(n).decode("utf-8", "replace")
        ps = []
        for blk in re.finditer(r'<objectgroup[^>]*name="TrellisPoints[^"]*"[^>]*>(.*?)</objectgroup>', text, re.S):
            ps += [html.unescape(m) for m in re.findall(r'<object [^>]*?name="([^"]*)"', blk.group(1)) if m]
        punkte[ort] = sorted(set(ps))
    listen = {"items": sorted(items), "laeden": sorted(laeden), "fische": sorted(fische), "lichter": sorted(lichter), "lieder": sorted(lieder), "monster": sorted(monster),
              "objekte": sorted(objekte), "quests": sorted(quests), "briefe": sorted(briefe), "orte": sorted(set(orte) | set(raeume)), "szenen": sorted(set(szenen) | mist),
              "npcs": sorted(figuren), "sprites": sorted(sprites), "kachelsaetze": sorted(kachelsaetze)}
    d = neu / "ids"
    for n, werte in listen.items():
        schreibe(d / f"{n}.txt", "\n".join(werte) + "\n")
    for ort, ps in punkte.items():
        schreibe(d / f"punkte-{ort}.txt", "\n".join(ps) + "\n")
    schreibe(d / "pruefsummen.txt", "\n".join(sorted(prueffsummen)) + "\n")

    # 4. Katalog (HTML ohne Netz, Bilder lokal, erster Rahmen per CSS)
    k = neu / "katalog"
    def meta_rahmen(sprite):
        r = sprites.get(sprite)
        if not r:
            return None
        try:
            m = tomllib.loads(z.read("assets/" + r[:-4] + ".meta.toml").decode())
            fs = m.get("asset_properties", {}).get("frame_size")
            return r, tuple(fs) if fs else None
        except (KeyError, tomllib.TOMLDecodeError):
            return r, None
    def bild(sprite, rel_von="katalog"):
        mr = meta_rahmen(sprite)
        if not mr:
            return '<span class="leer"></span>'
        r, fs = mr
        stil = f"width:{fs[0]}px;height:{fs[1]}px;" if fs else "max-width:64px;max-height:64px;"
        return f'<span class="bild" style="{stil}"><img loading="lazy" src="../{html.escape(r)}" alt=""></span>'
    def seite(dateiname, titel, zeilen):
        koerper = "".join(f'<tr data-s="{html.escape((i + " " + t).lower())}"><td>{b}</td><td><code>{html.escape(i)}</code></td><td>{html.escape(t)}</td></tr>' for i, t, b in zeilen)
        schreibe(k / dateiname, f'<!doctype html><meta charset="utf-8"><title>{titel}</title><style>body{{font:15px sans-serif;margin:1.5em}}td{{padding:2px 8px;vertical-align:middle}}'
                 f'.bild{{display:inline-block;overflow:hidden}}.bild img{{display:block}}tr:hover{{background:#eef}}input{{font-size:1.1em;padding:4px;width:24em}}</style>'
                 f'<h1>{titel}</h1><p><a href="index.html">zurück</a> · <input id="s" placeholder="suchen ..." autofocus></p><p>Die Kennung (die Spalte mit der Schrift) trägst du in deine Tabellen ein.</p>'
                 f'<table>{koerper}</table><script>s.oninput=()=>{{const q=s.value.toLowerCase();for(const r of document.querySelectorAll("tr"))r.hidden=q&&!r.dataset.s.includes(q)}}</script>')
    seite("gegenstaende.html", f"Gegenstände ({len(items)})", [(i, str(v.get("name", "")), bild(v.get("icon_sprite", ""))) for i, v in sorted(items.items())])
    def figur_bild(i):      # Figur von vorn (kürzester Name mit idle_south, die Jahreszeit steht im Namen) und ein Porträt
        vorn = sorted((n for n in sprites if n.startswith(f"spr_npc_{i}_") and n.endswith("_idle_south")), key=lambda n: (len(n), n))
        port = sorted((n for n in sprites if n.startswith(f"spr_portrait_{i}_") and n.endswith("_neutral")), key=lambda n: (len(n), n))
        return (bild(vorn[0]) if vorn else "") + (bild(port[0]) if port else "") or bild(f"spr_portrait_{i}_neutral")
    seite("figuren.html", f"Figuren ({len(figuren)})", [(i, str(v.get("name", "")), figur_bild(i)) for i, v in sorted(figuren.items())])
    vorschauen, t1 = {}, time.time()
    sage_vorschau = bool(raeume)
    if sage_vorschau:
        say(f"  Vorschaubilder der Orte werden erstellt ({len(raeume)} Karten) ...")
    satz_cache = {}
    for o, n in sorted(raeume.items()):
        try:
            b = vorschau.ort_vorschau(neu / n[len("assets/"):], satz_cache)
        except Exception:
            b = None                                   # eine Karte ohne Vorschau ist kein Fehler
        if b:
            (k / "orte").mkdir(parents=True, exist_ok=True)
            (k / "orte" / f"{o}.png").write_bytes(b)
            vorschauen[o] = f'<span class="bild"><img loading="lazy" style="max-width:240px;image-rendering:pixelated" src="orte/{html.escape(o)}.png" alt=""></span> '
    if sage_vorschau:
        ok(f"{len(vorschauen)} Vorschaubilder der Orte in {int(time.time() - t1)} Sekunden.")
    seite("orte.html", f"Orte ({len(listen['orte'])})", [(o, str(orte.get(o, {}).get("name", "")), vorschauen.get(o, "") + (f'<a href="../tiled/{html.escape(raeume[o][len("assets/tiled/"):])}">Karte</a>' if o in raeume else "")) for o in listen["orte"]])
    seite("objekte.html", f"Objekte ({len(objekte)})", [(o, "", bild(o.replace("obj_", "spr_"))) for o in sorted(objekte)])
    def satz_bild(rel):
        p = neu / "tiled" / rel
        m = re.search(r'<image source="([^"]+)"', p.read_text(encoding="utf-8", errors="replace"))
        if not m:
            return ""
        ziel_rel = posixpath.normpath(posixpath.join(posixpath.dirname("tiled/" + rel), html.unescape(m.group(1))))
        return f'<span class="bild"><img loading="lazy" style="max-width:240px" src="../{html.escape(ziel_rel)}" alt=""></span>'
    seite("kachelsaetze.html", f"Kachelsätze ({len(kachelsaetze)})", [(r, "", satz_bild(r)) for r in sorted(kachelsaetze)])
    schreibe(k / "index.html", '<!doctype html><meta charset="utf-8"><title>Katalog</title><body style="font:16px sans-serif;margin:1.5em"><h1>Katalog der Spielinhalte</h1><ul>'
             + "".join(f'<li><a href="{f}">{t}</a></li>' for f, t in (("gegenstaende.html", "Gegenstände"), ("figuren.html", "Figuren"), ("orte.html", "Orte (mit Spielkarten)"),
                                                               ("objekte.html", "Objekte"), ("kachelsaetze.html", "Kachelsätze"))) + "</ul>")

    # 5. Stand und Lies-mich, dann den alten Ordner ersetzen
    stand = (f"buildid={spiel.buildid(spielordner) or ''}\narchiv={zpfad.name}\ngroesse={zpfad.stat().st_size}\ngeholt={time.strftime('%Y-%m-%d %H:%M')}\n"
             f"tile_sets={len(kachelsaetze)}\nobjekte={len(objekte)}\ngegenstaende={len(items)}\nkarten={len(raeume)}\nbilder={z_png}\ndauer_s={int(time.time() - t0)}\n")
    schreibe(neu / "stand.txt", stand)
    schreibe(neu / "LIES-MICH.txt", LIES_MICH.format(stand=time.strftime("%d.%m.%Y")))
    alt = ziel.parent / (ziel.name + ".alt")      # der vorige Stand bleibt einmal erhalten (falls du in spielinhalte\\ etwas gespeichert hattest)
    leeren_ordner(alt)
    if ziel.exists():
        ziel.rename(alt)
    neu.rename(ziel)
    z.close()
    for m in meldungen:
        achtung(m)
    ok(f"Fertig in {int(time.time() - t0)} Sekunden: {len(kachelsaetze)} Kachelsätze, {len(objekte)} Objekte, {len(items)} Gegenstände, {len(raeume)} Spielkarten, {z_png} Bilder.")
    say(f"Die Spielinhalte liegen in: {ziel}\nÖffne katalog\\index.html im Browser, um nach Kennungen zu suchen.")
    return 0
