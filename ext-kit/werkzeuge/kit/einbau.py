"""Einbauen in das Spiel (Ausprobieren), Weitergeben, Entfernen, Spielstände, Fehlerbericht, Einrichten.
Regeln: Spiel muss zu sein; vor jedem Einbau werden die Spielstände gesichert; schlägt MOMI fehl, wird der alte Stand zurückgestellt;
nichts wird gelöscht (das Alte wandert in einen Sicherungsordner außerhalb von mods); kein Download."""
import getpass, hashlib, json, os, re, shutil, stat, subprocess, sys, time, tomllib, zipfile
from pathlib import Path
from tempfile import NamedTemporaryFile

from . import bauen, bild, pruefen, spiel
from .common import EXT_MOD_NAME, KIT_ROOT, NAME_RE, Abbruch, achtung, beispiel_pfad, fehlt, kit_info, ok, praefix_grund, say, schreibe, schritt, version_tuple

ERLAUBTE_ENDUNGEN = {".toml", ".png", ".tmx", ".tsx", ".mist", ".json", ".txt"}
# Orte, die das Bauwerkzeug befüllt (alles andere in einem Paket ist fremd)
ERLAUBTE_PREFIXE = ("animations/MtArea/", "animations/NPCs/", "animations/MtItems/", "animations/MtTiles/", "fiddle/", "mist_scripts/", "momi/locations/",
                    "t2/Conversations/", "t2/Cutscenes/", "tiled/rooms/MtArea/", "tiled/tile_sets/MtTiles/")
ERLAUBTE_DATEIEN = {"manifest.json", "BAUKASTEN.txt"}
MAX_PAKET_BYTES = 200 * 1024 * 1024
MAX_RAND_BYTES = 1024 * 1024          # Platz für ERWEITERUNG.json, Prüfsummen, LIES-MICH
MAX_EINTRAEGE = 5000
MAX_ZIP_BYTES = MAX_PAKET_BYTES + 4 * MAX_RAND_BYTES      # Größe der .zip selbst (Deflate macht Unzusammendrückbares nur minimal größer)
MAX_BILD_PIXEL = bild.MAX_BILD_PIXEL
PAKET_ROOT_DATEIEN = {"ERWEITERUNG.json", "SHA256SUMS.txt", "LIES-MICH.txt"}
# Ausführbares darf in keinem Weitergabe-Paket stecken, egal wo (das Paket besteht nur aus Daten)
AUSFUEHRBAR = {".bat", ".cmd", ".ps1", ".sh", ".exe", ".com", ".vbs", ".js", ".lnk", ".dll", ".msi", ".scr", ".py", ".gml", ".so", ".dylib"}


def _spiel_und_mods(a):
    sp = spiel.finde_spiel(getattr(a, "spiel", None))
    return sp, spiel.mods_ordner(getattr(a, "mods", None))


def sicherungsordner():
    return spiel.app_dir() / "ext-sicherung"


def neuer_sicherungsordner():
    """<ext-sicherung>/<Zeit>, bei gleicher Sekunde mit Zähler (zwei Einbauten hintereinander dürfen sich nicht in die Quere kommen)."""
    basis, n = time.strftime("%Y%m%d-%H%M%S"), 1
    ziel = sicherungsordner() / basis
    while ziel.exists():
        n += 1
        ziel = sicherungsordner() / f"{basis}-{n}"
    return ziel


# ---------- Paket prüfen (Erlaubtliste) ----------
def paket_erlaubt(ordner):
    """Gibt die Gründe zurück, warum ein Paketordner nicht eingebaut werden darf (leer = in Ordnung). Nur Daten, kein Code."""
    ordner = Path(ordner)
    gruende, gesamt = [], 0
    if not (ordner / "manifest.json").is_file():
        gruende.append("manifest.json fehlt")
    for p in ordner.rglob("*"):
        if p.is_symlink():
            gruende.append(f"{p.relative_to(ordner)}: Verknüpfungen sind nicht erlaubt")
            continue
        if p.is_dir():
            continue
        rel = p.relative_to(ordner)
        gesamt += p.stat().st_size
        if len(rel.parts) == 1:
            if rel.name not in ERLAUBTE_DATEIEN:
                gruende.append(f"{rel}: Datei an dieser Stelle nicht erlaubt")
            continue
        if not rel.as_posix().startswith(ERLAUBTE_PREFIXE):
            gruende.append(f"{rel}: Dieser Ort ist in einer Erweiterung nicht erlaubt (Programmcode und fremde Ordner gehören nicht hinein)")
        elif p.suffix.lower() not in ERLAUBTE_ENDUNGEN:
            gruende.append(f"{rel}: Dateityp '{p.suffix}' ist nicht erlaubt")
        elif p.suffix.lower() == ".png":
            try:
                with open(p, "rb") as f:
                    k = bild.kopf(f.read(64))
                if k["breite"] * k["hoehe"] > MAX_BILD_PIXEL:
                    gruende.append(f"{rel}: das Bild ist mit {k['breite']} x {k['hoehe']} Pixeln zu groß (erlaubt: {MAX_BILD_PIXEL // 2**20} Millionen Pixel)")
            except bild.PngFehler:
                gruende.append(f"{rel}: keine gültige PNG-Datei")
    if gesamt > MAX_PAKET_BYTES:
        gruende.append(f"das Paket ist mit {gesamt // 2**20} MB größer als erlaubt ({MAX_PAKET_BYTES // 2**20} MB)")
    return gruende


# ---------- Einbau mit Rückgängig-Machen ----------
def installiere(paket, sp, mods, momi, log=None):
    """Stellt `paket` als mods/MistriaTogetherExt hin und lässt MOMI laufen. Schlägt etwas fehl, kommt der alte Stand zurück.
    -> (Sicherungsordner oder None). Wirft Abbruch bei Fehlern (nach dem Zurückstellen)."""
    mods, paket = Path(mods), Path(paket)
    ziel = mods / EXT_MOD_NAME
    sich = neuer_sicherungsordner()
    alt = ziel.exists()
    log = log or spiel.app_dir() / "momi-log.txt"
    if alt:
        sich.mkdir(parents=True, exist_ok=True)
        shutil.move(str(ziel), str(sich / EXT_MOD_NAME))
    grund = None
    try:
        shutil.copytree(paket, ziel)
        schreibe(ziel / "manifest.json", bauen.manifest_text())      # das Kopfblatt schreibt immer dieses Werkzeug, nie das fremde Paket
        grund = spiel.momi_lauf(momi, sp, log)
    except OSError as e:
        grund = f"Dateien ließen sich nicht kopieren ({e})"
    if grund:
        if ziel.exists():
            shutil.rmtree(ziel)
        if alt:
            shutil.move(str(sich / EXT_MOD_NAME), str(ziel))
        again = spiel.momi_lauf(momi, sp, Path(str(log) + ".zurueck.txt"))   # den alten Stand wieder einbauen lassen
        zusatz = " Der vorherige Stand wurde zurückgestellt und neu eingebaut." if alt and not again else (" Der vorherige Stand wurde zurückgestellt, MOMI meldet dabei aber selbst einen Fehler." if alt else " Es ist nichts eingebaut worden.")
        raise Abbruch(f"Der Einbau hat nicht geklappt: {grund}{zusatz}\n  MOMI-Protokoll: {log}")
    return sich if alt else None


def pruef_vor_einbau(sp, mods, paket_info):
    if spiel.spiel_laeuft(sp):
        raise Abbruch("Fields of Mistria läuft noch. Beende das Spiel ganz und versuche es dann noch einmal.")
    v, mn = spiel.mod_version(mods), paket_info.get("mod_min", "0")
    if version_tuple(v) < version_tuple(mn):
        raise Abbruch(f"Diese Erweiterung braucht Mistria Together ab Fassung {mn}, eingebaut ist {v}. Aktualisiere Mistria Together zuerst (Setup).")


def sichere_und_melde():
    s = spiel.sichere_staende()
    if s:
        ok(f"Spielstände gesichert: {s}")
    else:
        say("  (Keine Spielstände gefunden, nichts zu sichern.)")


def ausprobieren(a, o):
    sp, mods = _spiel_und_mods(a)
    momi = spiel.momi_exe(getattr(a, "momi", None))
    schritt("1/4  Prüfen und bauen")
    b = pruefen.pruefen(o)
    if b.fehler:
        say(b.text())
        raise Abbruch("Gebaut wird erst, wenn die Prüfung keine Fehler mehr meldet.")
    r = bauen.bauen(o)
    ok(f"Gebaut: '{r['name']}', Fassung {r['fassung']}.")
    schritt("2/4  Spielstände sichern")
    pruef_vor_einbau(sp, mods, kit_info())
    sichere_und_melde()
    schritt("3/4  In das Spiel einbauen")
    gruende = paket_erlaubt(r["paket"])
    if gruende:
        raise Abbruch("Das gebaute Paket enthält Unerlaubtes (Fehler im Werkzeug, bitte melden):\n  " + "\n  ".join(gruende[:5]))
    sich = installiere(r["paket"], sp, mods, momi)
    ok("Eingebaut. MOMI hat den Mod übersetzt.")
    if sich:
        say(f"  Der alte Stand der Erweiterung liegt unverändert in: {sich}")
    (o / "_bau" / "ids-eingebaut.txt").write_text("\n".join(r["ids"]) + "\n", encoding="utf-8")
    schritt("4/4  Spiel starten")
    if getattr(a, "ohne_start", False):
        say("  Spielstart übersprungen (--ohne-start). Starte Fields of Mistria selbst über Steam.")
    else:
        try:
            if spiel.IST_WINDOWS:
                os.startfile(f"steam://rungameid/{spiel.STEAM_APP_ID}")   # noqa: S606
            else:
                subprocess.Popen(["xdg-open", f"steam://rungameid/{spiel.STEAM_APP_ID}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            ok("Steam wurde gebeten, das Spiel zu starten.")
        except (OSError, AttributeError):
            achtung("Das Spiel ließ sich nicht automatisch starten. Starte es selbst über Steam.")
    say("\nSo erkennst du, dass es geklappt hat: Im Spiel unter Einstellungen > Co-op den Schalter 'Extension (test)' einschalten (die Beschriftung ist englisch). Danach ist dein neuer Ort im Spiel.")
    return 0


def entfernen(a, o):
    sp, mods = _spiel_und_mods(a)
    momi = spiel.momi_exe(getattr(a, "momi", None))
    if spiel.spiel_laeuft(sp):
        raise Abbruch("Fields of Mistria läuft noch. Beende das Spiel ganz und versuche es dann noch einmal.")
    ziel = mods / EXT_MOD_NAME
    if not ziel.exists():
        say("Die Erweiterung ist gar nicht eingebaut. Nichts zu tun.")
        return 0
    schritt("1/2  Spielstände sichern")
    sichere_und_melde()
    schritt("2/2  Erweiterung aus dem Spiel nehmen")
    sich = neuer_sicherungsordner()
    sich.mkdir(parents=True, exist_ok=True)
    shutil.move(str(ziel), str(sich / EXT_MOD_NAME))
    grund = spiel.momi_lauf(momi, sp, spiel.app_dir() / "momi-log.txt")
    if grund:
        shutil.move(str(sich / EXT_MOD_NAME), str(ziel))
        raise Abbruch(f"MOMI meldet einen Fehler: {grund}\nDie Erweiterung wurde wieder an ihren Platz gestellt.")
    ok(f"Entfernt. Die Erweiterung selbst liegt unverändert in: {sich}")
    achtung("Spielstände, die MIT der Erweiterung gespeichert wurden, lassen sich ohne sie nicht laden. Ältere Stände (vor dem Einbau) laden. "
            "Die Sicherung vor dem Einbau liegt unter 'staende'.")
    return 0


# ---------- Weitergeben ----------
HANDOVER_README = """Erweiterung '{name}', Fassung {fassung} (Paket-Prüfsumme {summe})

Diese Datei enthält nur Daten (Bilder, Karten, Texte), kein Programm. Du baust sie mit DEINEM Baukasten ein, in einem Schritt:
  Windows: Doppelklicke auf 'Erweiterung-vom-Partner-einbauen.bat' im Baukasten-Ordner und wähle diese .zip-Datei aus.
  Linux:   'bash erweiterung-vom-partner-einbauen.sh <Pfad zur .zip>'.
Du brauchst dafür den Mistria-Together-Baukasten (als Werkzeug, nicht zum Bauen) und Python 3.11 oder neuer (Anleitung im Baukasten, Kapitel Voraussetzungen).
Entpacken musst du diese Datei nicht.

Vertrauen: Szenen, Gespräche und Tabellen in diesem Paket können den Spielstand von euch beiden frei ändern: Gold, Gegenstände, Quests, Beziehungen und
Weltfakten. Baue nur Pakete von Menschen ein, denen du vertraust. Vor dem Einbau werden deine Spielstände gesichert.

Was passiert: Das Spiel muss zu sein. Deine Spielstände werden vorher gesichert. Das Werkzeug prüft die Datei (nur erlaubte Daten, Prüfsummen), baut
sie ein (dazu läuft das Programm MOMI wie beim Einrichten von Mistria Together) und stellt den alten Stand zurück, wenn etwas schiefgeht.
Es wird nichts aus dem Internet geladen. Ein Paket mit .bat, .ps1, .sh, .exe oder Programmcode lehnt das Werkzeug ab.

Du brauchst Mistria Together ab Fassung {mod_min}. Beide Mitspielenden müssen genau dieses Paket haben (Prüfsumme {summe}). Sonst meldet das Spiel
'Your mod or game version doesn't match ...' und ihr spielt nicht zusammen.
Wieder entfernen: '6-Erweiterung-entfernen' im Baukasten.
"""


def keine_spielbilder(paket, o):
    """Jedes Bild des Pakets gegen die Bilder des Spiels (Datei und Inhalt): ein Spielbild darf nie weitergegeben werden. Ohne die geholten Spielinhalte lässt sich das nicht prüfen."""
    sums = pruefen.spielbild_summen(o)
    if sums is None:
        raise Abbruch("Zum Weitergeben müssen die Spielinhalte geholt sein: nur so kann das Werkzeug prüfen, dass kein Bild aus dem Spiel in deinem Paket steckt.\nDoppelklick auf '2-Spielinhalte-holen', danach noch einmal.")
    treffer = [str(p.relative_to(paket)) for p in sorted(Path(paket).rglob("*")) if p.is_file() and p.suffix.lower() == ".png" and (lambda d: bild.inhalt_hash(d) in sums or hashlib.sha1(d).hexdigest() in sums)(p.read_bytes())]
    if treffer:
        raise Abbruch("Das Paket enthält Bilder, die aus dem Spiel stammen (auch neu gespeicherte Kopien zählen):\n  " + "\n  ".join(treffer[:6])
                      + "\nSpielbilder werden nicht weitergegeben. Verweise stattdessen per Kennung auf das Spielbild oder zeichne ein eigenes.")


def _eintrag(z, name, daten):
    """Schreibt einen Eintrag mit festem Zeitstempel und festen Rechten: die Änderungszeit der Dateien des Autors gehört nicht ins Paket."""
    info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    z.writestr(info, daten.encode("utf-8") if isinstance(daten, str) else daten)


def erstelle_weitergabe(o: Path) -> Path:
    b = pruefen.pruefen(o)
    if b.fehler:
        raise Abbruch(b.voll() + "\n\nWeitergegeben wird erst, wenn die Prüfung keine Fehler mehr meldet.")
    r = bauen.bauen(o)
    gruende = paket_erlaubt(r["paket"])
    if gruende:
        raise Abbruch("Das gebaute Paket enthält Unerlaubtes:\n  " + "\n  ".join(gruende[:5]))
    keine_spielbilder(r["paket"], o)
    ki = kit_info()
    ordnername = f"Erweiterung-{r['name']}-{r['pruefsumme']}"
    wd = o / "_weitergabe"
    wd.mkdir(exist_ok=True)
    zp = wd / (ordnername + ".zip")
    with NamedTemporaryFile(dir=wd, prefix="._weitergabe-", suffix=".tmp", delete=False) as datei:
        tmp = Path(datei.name)
    try:
        _schreibe_weitergabe(tmp, ordnername, r, ki)
        tmp.replace(zp)
    finally:
        tmp.unlink(missing_ok=True)
    return zp


def _schreibe_weitergabe(datei, ordnername, r, ki):
    summen = []
    with zipfile.ZipFile(datei, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(r["paket"].rglob("*")):
            if p.is_file():
                rel = str(p.relative_to(r["paket"])).replace("\\", "/")
                daten = p.read_bytes()
                if p.suffix.lower() == ".png":
                    try:
                        daten = bild.bereinigt(daten)           # keine Angaben des Autors (Texte, Pfade, Programm) im Paket
                    except bild.PngFehler as e:
                        raise Abbruch(f"Das Bild {rel} lässt sich nicht für die Weitergabe vorbereiten: {e}")
                _eintrag(z, f"{ordnername}/paket/{EXT_MOD_NAME}/{rel}", daten)
                summen.append(f"{hashlib.sha256(daten).hexdigest()}  paket/{EXT_MOD_NAME}/{rel}")
        info = {"name": r["name"], "fassung": r["fassung"], "pruefsumme": r["pruefsumme"], "mod_min": ki.get("mod_min", "0.0.0"), "kit_format": ki.get("kit_format", 1)}
        _eintrag(z, f"{ordnername}/ERWEITERUNG.json", (json.dumps(info, indent=2) + "\n").encode())
        _eintrag(z, f"{ordnername}/SHA256SUMS.txt", ("\n".join(sorted(summen)) + "\n").encode())
        _eintrag(z, f"{ordnername}/LIES-MICH.txt", HANDOVER_README.format(name=r["name"], fassung=r["fassung"], summe=r["pruefsumme"], mod_min=info["mod_min"]))


def weitergeben(a, o):
    zp = erstelle_weitergabe(o)
    ok(f"Fertig: {zp}")
    say("Schicke diese eine Datei (.zip) an deine Mitspielerin. Sie braucht den Baukasten, doppelklickt darauf 'Erweiterung-vom-Partner-einbauen' und wählt die Datei aus. Entpacken muss sie nichts.")
    return 0


def entpacke_sicher(zp, ziel):
    """Entpackt ein Weitergabe-Paket (.zip) nur, wenn es nur erlaubte Daten enthält und die Größengrenzen hält; kein extractall.
    Prüft vor dem Schreiben: Zahl der Einträge, Summe der angegebenen Größen, Pfade (kein '..', kein absoluter Pfad, kein Laufwerk, keine Verknüpfung),
    erlaubte Orte (paket/<Mod>/..., ERWEITERUNG.json, SHA256SUMS.txt, LIES-MICH.txt), keine ausführbare Datei. Beim Schreiben wird die Grenze je Byte erzwungen.
    Gibt den Ordner der Paketwurzel zurück."""
    ziel = Path(ziel)
    if Path(zp).stat().st_size > MAX_ZIP_BYTES:
        raise Abbruch(f"Dieses Paket wird nicht eingebaut: Die Datei ist größer als erlaubt ({MAX_ZIP_BYTES // 2**20} MB).")
    with zipfile.ZipFile(zp) as z:
        infos = z.infolist()
        if len(infos) > MAX_EINTRAEGE:
            raise Abbruch(f"Dieses Paket wird nicht eingebaut: Es enthält {len(infos)} Einträge (erlaubt: {MAX_EINTRAEGE}).")
        if sum(i.file_size for i in infos) > MAX_PAKET_BYTES + MAX_RAND_BYTES:
            raise Abbruch(f"Dieses Paket wird nicht eingebaut: Es ist entpackt größer als erlaubt ({MAX_PAKET_BYTES // 2**20} MB).")
        gruende = []
        namen = [i.filename for i in infos]
        erste = {n.split("/")[0] for n in namen}
        wurzel = (erste.pop() + "/") if len(erste) == 1 and all("/" in n.rstrip("/") or n.endswith("/") for n in namen) else ""
        for i in infos:
            n = i.filename
            teile = n.split("/")
            if n.startswith("/") or "\\" in n or ":" in n or ".." in teile or stat.S_ISLNK(i.external_attr >> 16):
                raise Abbruch(f"Dieses Paket wird nicht eingebaut: Die Datei enthält einen unerlaubten Pfad oder eine Verknüpfung ({n}).")
            if i.is_dir():
                continue
            rel = n[len(wurzel):]
            if Path(rel).suffix.lower() in AUSFUEHRBAR or any(Path(t).suffix.lower() in AUSFUEHRBAR for t in teile):
                gruende.append(f"{rel}: ausführbare Datei oder Programmcode (ein Weitergabe-Paket enthält nur Daten)")
            elif rel not in PAKET_ROOT_DATEIEN and not rel.startswith(f"paket/{EXT_MOD_NAME}/"):
                gruende.append(f"{rel}: liegt an einer Stelle, an der ein Paket nichts haben darf")
        if gruende:
            raise Abbruch("Dieses Paket wird nicht eingebaut:\n  " + "\n  ".join(gruende[:6]))
        gesamt = 0
        for i in infos:
            if i.is_dir():
                continue
            out = ziel / i.filename
            out.parent.mkdir(parents=True, exist_ok=True)
            with z.open(i) as src, open(out, "wb") as dst:
                while True:
                    block = src.read(65536)
                    if not block:
                        break
                    gesamt += len(block)
                    if gesamt > MAX_PAKET_BYTES + MAX_RAND_BYTES:
                        raise Abbruch("Dieses Paket wird nicht eingebaut: Es ist beim Entpacken größer geworden als erlaubt.")
                    dst.write(block)
    return ziel / wurzel.rstrip("/") if wurzel else ziel


def paket_info(wurzel, paket):
    """ERWEITERUNG.json und paket.toml eines Weitergabe-Pakets lesen und streng prüfen (Art der Werte, Format des Baukastens). Wirft Abbruch."""
    def nein(grund):
        return Abbruch(f"Dieses Paket wird nicht eingebaut: {grund}")
    try:
        info = json.loads((wurzel / "ERWEITERUNG.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise nein("ERWEITERUNG.json fehlt oder ist unlesbar.")
    if not isinstance(info, dict) or not isinstance(info.get("name"), str) or not NAME_RE.match(info["name"]) or info["name"] == "none":
        raise nein("ERWEITERUNG.json hat keinen gültigen Namen.")
    if not isinstance(info.get("fassung"), int) or not isinstance(info.get("pruefsumme"), str) or not re.fullmatch(r"[0-9a-f]{12}", info["pruefsumme"]):
        raise nein("ERWEITERUNG.json hat keine gültige Fassung oder Prüfsumme.")
    if not isinstance(info.get("mod_min", "0"), str):
        raise nein("ERWEITERUNG.json hat keine gültige Angabe zur nötigen Mistria-Together-Fassung.")
    mein = kit_info().get("kit_format", 1)
    if info.get("kit_format") != mein:
        raise nein(f"Es wurde mit einem anderen Baukasten-Format gebaut ({info.get('kit_format')}), dein Baukasten kennt {mein}. Beide sollten dieselbe Baukasten-Fassung haben.")
    try:
        kopf = tomllib.loads((paket / "fiddle" / "mt_ext" / "paket.toml").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise nein("fiddle/mt_ext/paket.toml fehlt oder ist unlesbar.")
    if kopf.get("format") != 1 or kopf.get("name") != info["name"]:
        raise nein("paket.toml passt nicht zu ERWEITERUNG.json (Format oder Name).")
    grund = praefix_grund(kopf.get("praefix"))      # das Paket wählt sein Vorwort selbst: kein Vorwort des Spiels oder des Mods
    if grund:
        raise nein(f"Das Vorwort in paket.toml ('{kopf.get('praefix')}') ist nicht erlaubt. {grund}")
    # Beide Angaben werden neu gerechnet: SHA256SUMS.txt liegt im selben Paket und schützt nur vor Übertragungsfehlern. Die Kennung geht ins Spiel
    # (Gleichheitsprüfung der beiden Mitspielenden), ein Paket darf sich also nicht mit fremdem Inhalt unter einer anderen Kennung ausgeben.
    for p in sorted(paket.rglob("*")):
        if p.is_file() and p.suffix.lower() == ".png":
            b = p.read_bytes()
            try:
                sauber = bild.bereinigt(b) == b
            except bild.PngFehler as e:
                raise nein(f"{p.relative_to(paket).as_posix()}: {e}")
            if not sauber:       # die Kennung zählt die bereinigte Datei, eingebaut wird die Datei selbst: beide müssen dasselbe sein
                raise nein(f"Das Bild {p.relative_to(paket).as_posix()} enthält Zusatzdaten (Texte, Blöcke hinter dem Bild). Ein Paket aus dem Baukasten trägt sie nicht.")
    summe = bauen.pruefsumme(paket)
    if info["pruefsumme"] != summe or kopf.get("kennung") != summe:
        raise nein("Der Inhalt passt nicht zur angegebenen Prüfsumme und Kennung (ERWEITERUNG.json, paket.toml). Das Paket wurde nach dem Bauen verändert oder stammt nicht aus diesem Baukasten.")
    return info


def einbauen(a, o):
    """Einbau eines Weitergabe-Pakets (Ordner oder .zip) auf diesem PC, mit denselben Schutzregeln wie das Ausprobieren."""
    quelle = Path(getattr(a, "paket", None) or "")
    if not getattr(a, "paket", None) or not quelle.exists():
        raise Abbruch("Gib mit --paket den Weitergabe-Ordner oder die .zip-Datei an.")
    sp, mods = _spiel_und_mods(a)
    momi = spiel.momi_exe(getattr(a, "momi", None))
    tmp = spiel.app_dir() / "ext-einbau-tmp"
    if tmp.exists():
        shutil.rmtree(tmp)
    tmp.mkdir(parents=True)
    if quelle.is_file():
        wurzel = entpacke_sicher(quelle, tmp)
    else:
        wurzel = quelle
        schlecht = [str(p.relative_to(quelle)) for p in quelle.rglob("*") if p.is_file() and p.suffix.lower() in AUSFUEHRBAR]
        if schlecht:
            raise Abbruch("Dieses Paket wird nicht eingebaut:\n  " + "\n  ".join(f"{r}: ausführbare Datei oder Programmcode" for r in schlecht[:6]))
    paket = wurzel / "paket" / EXT_MOD_NAME
    gruende = paket_erlaubt(paket) if paket.exists() else ["der Ordner paket\\" + EXT_MOD_NAME + " fehlt"]
    if gruende:
        raise Abbruch("Dieses Paket wird nicht eingebaut:\n  " + "\n  ".join(gruende[:6]))
    fehlerhaft, gelistet = [], set()
    sp_datei = wurzel / "SHA256SUMS.txt"
    if not sp_datei.is_file():
        fehlerhaft.append("SHA256SUMS.txt fehlt")
    else:
        for z in sp_datei.read_text(encoding="utf-8").splitlines():
            h, _, rel = z.partition("  ")
            if not rel.startswith("paket/") or ".." in rel.split("/") or "\\" in rel:
                fehlerhaft.append(rel or z)
                continue
            gelistet.add(rel)
            pf = wurzel / rel
            if not pf.is_file() or hashlib.sha256(pf.read_bytes()).hexdigest() != h:
                fehlerhaft.append(rel)
        vorhanden = {p.relative_to(wurzel).as_posix() for p in paket.rglob("*") if p.is_file()}
        fehlerhaft += sorted(vorhanden - gelistet)       # Dateien ohne Prüfsumme sind nicht erlaubt
    if fehlerhaft:
        raise Abbruch("Das Paket ist beschädigt oder verändert worden (Prüfsumme stimmt nicht): " + ", ".join(fehlerhaft[:3]))
    info = paket_info(wurzel, paket)
    pruef_vor_einbau(sp, mods, info)
    sichere_und_melde()
    sich = installiere(paket, sp, mods, momi)
    ok(f"Erweiterung '{info['name']}' (Fassung {info['fassung']}, Paket-Prüfsumme {info['pruefsumme']}) eingebaut.")
    shutil.rmtree(tmp, ignore_errors=True)
    return 0


# ---------- Spielstände ----------
def staende(a, o):
    bk = spiel.app_dir() / "backups"
    alle = sorted(bk.glob("saves-*")) if bk.is_dir() else []
    wh = getattr(a, "wiederherstellen", None)
    if not wh:
        if not alle:
            say("Es gibt noch keine Sicherungen der Spielstände.")
        for p in alle:
            say(f"  {p.name}   ({sum(1 for _ in p.rglob('*') if _.is_file())} Dateien)")
        say("Zurückspielen: Tippe den Namen aus der Liste ein (Linux: 9-spielstaende.sh --wiederherstellen <Name>).")
        return 0
    quelle = bk / wh
    if not re.fullmatch(r"(saves|vor-wiederherstellen)-[0-9A-Za-z.-]+", wh) or ".." in wh or not quelle.is_dir():
        raise Abbruch(f"Die Sicherung '{wh}' gibt es nicht. Tippe den Namen genau so ein, wie er in der Liste steht (er beginnt mit 'saves-').")
    sp = spiel.finde_spiel(getattr(a, "spiel", None))
    if spiel.spiel_laeuft(sp):
        raise Abbruch("Fields of Mistria läuft noch. Beende das Spiel ganz und versuche es dann noch einmal.")
    saves = spiel.save_root() / "saves"
    if saves.exists():                        # den jetzigen Stand nie überschreiben: erst zur Seite legen
        beiseite = bk / ("vor-wiederherstellen-" + time.strftime("%Y%m%d-%H%M%S"))
        shutil.copytree(saves, beiseite)
        ok(f"Der jetzige Stand wurde nach {beiseite.name} kopiert.")
    saves.mkdir(parents=True, exist_ok=True)
    for p in quelle.rglob("*"):
        if p.is_file():
            ziel = saves / p.relative_to(quelle)
            ziel.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, ziel)
    ok(f"Zurückgespielt aus {wh}.")
    return 0


# ---------- Fehlerbericht ----------
def _anonym(text):
    """Heimordner und Benutzername unkenntlich machen: auch in Python-Meldungen (dort stehen Pfade mit doppelten Rückstrichen), auf anderen Laufwerken,
    in \\\\?\\-Pfaden und unter /run/media. Ein Pfadbestandteil, der dem Namen gleicht (Groß/Klein egal), wird zu <Name>."""
    text = text.replace("\\\\", "\\")
    heim = str(Path.home())
    for h in {heim, heim.replace("\\", "/"), heim.replace("/", "\\")}:
        text = re.sub(re.escape(h), "~", text, flags=re.I)
    namen = {n for n in (getpass.getuser(), Path(heim).name) if n and len(n) > 1}
    for n in sorted(namen, key=len, reverse=True):
        text = re.sub(r"(?i)(?<=[\\/])" + re.escape(n) + r"(?=[\\/\s'\"]|$)", "<Name>", text)
    return re.sub(r"(?i)((?:users|home|media)[\\/])[^\\/\s'\"]+", r"\1<Name>", text)


def fehlerbericht(a, o):
    ziel = o / ("Fehlerbericht-" + time.strftime("%Y%m%d-%H%M%S") + ".zip")
    teile = {"Pruefbericht.txt": o / "Pruefbericht.txt", "Werkzeug-Fehler.txt": o / "Werkzeug-Fehler.txt", "kennung.txt": o / "_bau" / "kennung.txt",
             "momi-log.txt": spiel.app_dir() / "momi-log.txt"}
    with zipfile.ZipFile(ziel, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("VERSION.txt", f"Baukasten-Format {kit_info().get('kit_format', 1)}, Python {sys.version.split()[0]}, System {sys.platform}\n")
        for n, p in teile.items():
            if p.exists():
                z.writestr(n, _anonym(p.read_text(encoding="utf-8", errors="replace")))
    ok(f"Fehlerbericht: {ziel}")
    say("Er enthält nur Protokolle und keine Spielstände; Heimordner und Benutzername sind unkenntlich gemacht. Das Protokoll von MOMI nennt aber deinen Spielordner und die Namen deiner anderen Mods: "
        "schau vor dem Versenden kurz in die Datei. Schicke sie an die Person, die dir den Baukasten gegeben hat.")
    return 0


# ---------- Einrichten ----------
def einrichten(a, o):
    if not (o / "erweiterung.toml").exists():
        if o.exists() and any(o.iterdir()):
            raise Abbruch(f"Der Ordner '{o}' ist nicht leer und enthält keine erweiterung.toml. Benenne ihn um, damit nichts überschrieben wird.")
        shutil.copytree(beispiel_pfad(), o, dirs_exist_ok=True)
        ok(f"Dein Arbeitsordner 'Meine-Erweiterung' wurde als Kopie des Beispiels angelegt: {o}")
    else:
        ok("Dein Arbeitsordner 'Meine-Erweiterung' ist schon da (er wird nie überschrieben).")
    schritt("Prüfe diesen PC")
    ok(f"Python {sys.version.split()[0]}")
    tiled = shutil.which("tiled") or shutil.which("Tiled")
    if not tiled and spiel.IST_WINDOWS:
        for p in (r"C:\Program Files\Tiled\tiled.exe", r"C:\Program Files (x86)\Tiled\tiled.exe"):
            if Path(p).exists():
                tiled = p
    (ok if tiled else achtung)("Tiled ist installiert." if tiled else "Tiled wurde nicht gefunden. Hole es von https://www.mapeditor.org (Download-Seite, du lädst es selbst herunter) und installiere es. Zum Bauen ist es nicht nötig, zum Zeichnen schon.")
    try:
        sp = spiel.finde_spiel(getattr(a, "spiel", None))
        ok(f"Spiel gefunden: {sp}")
        mods = spiel.mods_ordner(getattr(a, "mods", None))
        v, mn = spiel.mod_version(mods), kit_info().get("mod_min", "0")
        if version_tuple(v) >= version_tuple(mn):
            ok(f"Mistria Together {v} (nötig ab {mn})")
        else:
            fehlt(f"Mistria Together {v} ist zu alt: der Baukasten braucht Mistria Together {mn} oder neuer. Aktualisiere Mistria Together mit dem Setup und starte dann 1-Einrichten noch einmal.")
        try:
            spiel.momi_exe(getattr(a, "momi", None)); ok("MOMI ist da.")
        except Abbruch as e:
            fehlt(str(e))
    except Abbruch as e:
        fehlt(str(e))
    if len(str(o)) > 90:
        achtung(f"Der Pfad dieses Ordners ist {len(str(o))} Zeichen lang. {pruefen.kurzer_pfad_tipp()}")
    if re.search(r"(?i)onedrive|dropbox|google ?drive|proton", str(o)):
        achtung("Dieser Ordner liegt in einem Cloud-Ordner (OneDrive o. Ä.). Das kann Dateien sperren und Tiled stören. " + pruefen.kurzer_pfad_tipp())
    return 0
