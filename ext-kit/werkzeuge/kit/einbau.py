"""Einbauen in das Spiel (Ausprobieren), Weitergeben, Entfernen, Spielstände, Fehlerbericht, Einrichten.
Regeln: Spiel muss zu sein; vor jedem Einbau werden die Spielstände gesichert; schlägt MOMI fehl, wird der alte Stand zurückgestellt;
nichts wird gelöscht (das Alte wandert in einen Sicherungsordner außerhalb von mods); kein Download."""
import hashlib, json, os, re, shutil, subprocess, sys, time, zipfile
from pathlib import Path

from . import bauen, pruefen, spiel
from .common import EXT_MOD_NAME, KIT_ROOT, Abbruch, achtung, beispiel_pfad, fehlt, kit_info, ok, say, schreibe, schritt, version_tuple

ERLAUBTE_ENDUNGEN = {".toml", ".png", ".tmx", ".tsx", ".mist", ".json", ".txt"}
ERLAUBTE_WURZELN = {"animations", "fiddle", "mist_scripts", "momi", "t2", "tiled"}
ERLAUBTE_DATEIEN = {"manifest.json", "BAUKASTEN.txt"}
MAX_PAKET_BYTES = 200 * 1024 * 1024


def _spiel_und_mods(a):
    sp = spiel.finde_spiel(getattr(a, "spiel", None))
    return sp, spiel.mods_ordner(getattr(a, "mods", None))


def sicherungsordner():
    return spiel.app_dir() / "ext-sicherung"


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
        if rel.parts[0] not in ERLAUBTE_WURZELN:
            gruende.append(f"{rel}: Ordner '{rel.parts[0]}' ist nicht erlaubt (erlaubt: {', '.join(sorted(ERLAUBTE_WURZELN))}; Programmcode gehört nicht in eine Erweiterung)")
        elif p.suffix.lower() not in ERLAUBTE_ENDUNGEN:
            gruende.append(f"{rel}: Dateityp '{p.suffix}' ist nicht erlaubt")
    if gesamt > MAX_PAKET_BYTES:
        gruende.append(f"das Paket ist mit {gesamt // 2**20} MB größer als erlaubt ({MAX_PAKET_BYTES // 2**20} MB)")
    return gruende


# ---------- Einbau mit Rückgängig-Machen ----------
def installiere(paket, sp, mods, momi, log=None):
    """Stellt `paket` als mods/MistriaTogetherExt hin und lässt MOMI laufen. Schlägt etwas fehl, kommt der alte Stand zurück.
    -> (Sicherungsordner oder None). Wirft Abbruch bei Fehlern (nach dem Zurückstellen)."""
    mods, paket = Path(mods), Path(paket)
    ziel = mods / EXT_MOD_NAME
    sich = sicherungsordner() / time.strftime("%Y%m%d-%H%M%S")
    alt = ziel.exists()
    log = log or spiel.app_dir() / "momi-log.txt"
    if alt:
        sich.mkdir(parents=True, exist_ok=True)
        shutil.move(str(ziel), str(sich / EXT_MOD_NAME))
    grund = None
    try:
        shutil.copytree(paket, ziel)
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
    say("\nSo erkennst du, dass es geklappt hat: Im Spiel unter Mistria Together den Schalter 'Erweiterung (Test)' einschalten, danach liegt der neue Ort im Spiel.")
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
    sich = sicherungsordner() / time.strftime("%Y%m%d-%H%M%S")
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
HANDOVER_README = """Erweiterung '{name}', Fassung {fassung} (Kennung {summe})

So baust du sie ein (ein Schritt):
  Windows: Doppelklick auf 'Einbauen.bat'.
  Linux:   in diesem Ordner 'bash einbauen.sh' ausführen.

Was passiert: Das Spiel muss zu sein. Deine Spielstände werden vorher gesichert. Die Erweiterung wird in das Spiel eingebaut (dazu
läuft das Programm MOMI wie beim Einrichten von Mistria Together). Es werden nur Daten (Bilder, Karten, Texte) eingebaut, kein Programmcode.
Geht etwas schief, wird der alte Stand zurückgestellt. Es wird nichts aus dem Internet geladen.

Du brauchst Mistria Together ab Fassung {mod_min}. Beide Mitspielenden müssen dieselbe Kennung ({summe}) haben, sonst meldet das Spiel 'ext mismatch'.
Wieder entfernen: dieselbe Datei mit dem Zusatz 'entfernen' ('Einbauen.bat entfernen').
"""


def weitergeben(a, o):
    b = pruefen.pruefen(o)
    if b.fehler:
        say(b.text())
        raise Abbruch("Weitergegeben wird erst, wenn die Prüfung keine Fehler mehr meldet.")
    r = bauen.bauen(o)
    gruende = paket_erlaubt(r["paket"])
    if gruende:
        raise Abbruch("Das gebaute Paket enthält Unerlaubtes:\n  " + "\n  ".join(gruende[:5]))
    ki = kit_info()
    ordnername = f"Erweiterung-{r['name']}-{r['pruefsumme']}"
    wd = o / "_weitergabe"
    wd.mkdir(exist_ok=True)
    zp = wd / (ordnername + ".zip")
    vorl = KIT_ROOT / "werkzeuge" / "weitergabe"
    summen = []
    with zipfile.ZipFile(zp, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(r["paket"].rglob("*")):
            if p.is_file():
                rel = f"{ordnername}/paket/{EXT_MOD_NAME}/" + str(p.relative_to(r["paket"])).replace("\\", "/")
                z.write(p, rel)
                summen.append(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  paket/{EXT_MOD_NAME}/" + str(p.relative_to(r["paket"])).replace("\\", "/"))
        info = {"name": r["name"], "fassung": r["fassung"], "pruefsumme": r["pruefsumme"], "mod_min": ki.get("mod_min", "0.0.0"), "kit_format": ki.get("kit_format", 1)}
        z.writestr(f"{ordnername}/ERWEITERUNG.json", json.dumps(info, indent=2) + "\n")
        z.writestr(f"{ordnername}/SHA256SUMS.txt", "\n".join(sorted(summen)) + "\n")
        z.writestr(f"{ordnername}/LIES-MICH.txt", HANDOVER_README.format(name=r["name"], fassung=r["fassung"], summe=r["pruefsumme"], mod_min=info["mod_min"]))
        for n in ("Einbauen.bat", "einbauen.ps1", "einbauen.sh"):
            if (vorl / n).exists():
                z.write(vorl / n, f"{ordnername}/{n}")
    ok(f"Fertig: {zp}")
    say("Schicke diese eine Datei (.zip) an deine Mitspielerin. Sie entpackt sie und macht einen Doppelklick auf 'Einbauen.bat'.")
    return 0


def einbauen(a, o):
    """Einbau eines Weitergabe-Pakets (Ordner oder .zip) auf diesem PC, mit denselben Schutzregeln wie das Ausprobieren."""
    quelle = Path(getattr(a, "paket", None) or "")
    if not quelle.exists():
        raise Abbruch("Gib mit --paket den Weitergabe-Ordner oder die .zip-Datei an.")
    sp, mods = _spiel_und_mods(a)
    momi = spiel.momi_exe(getattr(a, "momi", None))
    tmp = spiel.app_dir() / "ext-einbau-tmp"
    if tmp.exists():
        shutil.rmtree(tmp)
    tmp.mkdir(parents=True)
    if quelle.is_file():
        with zipfile.ZipFile(quelle) as z:
            for n in z.namelist():
                parts = Path(n).parts
                if n.startswith("/") or ".." in parts or ":" in n:
                    raise Abbruch(f"Die Datei enthält einen unerlaubten Pfad ({n}) und wird nicht eingebaut.")
            z.extractall(tmp)
        kinder = [p for p in tmp.iterdir() if p.is_dir()]
        wurzel = kinder[0] if len(kinder) == 1 and not (tmp / "ERWEITERUNG.json").exists() else tmp
    else:
        wurzel = quelle
    paket = wurzel / "paket" / EXT_MOD_NAME
    gruende = paket_erlaubt(paket) if paket.exists() else ["der Ordner paket\\" + EXT_MOD_NAME + " fehlt"]
    if gruende:
        raise Abbruch("Dieses Paket wird nicht eingebaut:\n  " + "\n  ".join(gruende[:6]))
    fehlerhaft = []
    for z in (wurzel / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines() if (wurzel / "SHA256SUMS.txt").exists() else ["x"]:
        if z == "x":
            fehlerhaft.append("SHA256SUMS.txt fehlt")
            break
        h, _, rel = z.partition("  ")
        pf = wurzel / rel
        if not pf.is_file() or hashlib.sha256(pf.read_bytes()).hexdigest() != h:
            fehlerhaft.append(rel)
    if fehlerhaft:
        raise Abbruch("Das Paket ist beschädigt oder verändert worden (Prüfsumme stimmt nicht): " + ", ".join(fehlerhaft[:3]))
    info = json.loads((wurzel / "ERWEITERUNG.json").read_text(encoding="utf-8"))
    pruef_vor_einbau(sp, mods, info)
    sichere_und_melde()
    sich = installiere(paket, sp, mods, momi)
    ok(f"Erweiterung '{info['name']}' (Fassung {info['fassung']}, Kennung {info['pruefsumme']}) eingebaut.")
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
        say("Zurückspielen: staende --wiederherstellen <Name aus der Liste>")
        return 0
    quelle = bk / wh
    if not quelle.is_dir() or quelle.parent != bk:
        raise Abbruch(f"Die Sicherung '{wh}' gibt es nicht.")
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
    h = str(Path.home())
    text = text.replace(h, "~").replace(h.replace("\\", "/"), "~")
    return re.sub(r"(?i)(users[\\/])[^\\/\s]+", r"\1<Name>", text)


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
    say("Er enthält nur Protokolle und keine Spielstände; Benutzername und Pfade sind unkenntlich gemacht. Schicke die Datei an die Entwicklerin.")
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
        (ok if version_tuple(v) >= version_tuple(mn) else fehlt)(f"Mistria Together {v} (nötig ab {mn})")
        try:
            spiel.momi_exe(getattr(a, "momi", None)); ok("MOMI ist da.")
        except Abbruch as e:
            fehlt(str(e))
    except Abbruch as e:
        fehlt(str(e))
    if len(str(o)) > 90:
        achtung(f"Der Pfad dieses Ordners ist {len(str(o))} Zeichen lang. Verschiebe den ganzen Baukasten-Ordner nach C:\\Mistria-Baukasten (kurzer Pfad).")
    if re.search(r"(?i)onedrive|dropbox|google ?drive|proton", str(o)):
        achtung("Dieser Ordner liegt in einem Cloud-Ordner (OneDrive o. Ä.). Das kann Dateien sperren und Tiled stören. Besser: C:\\Mistria-Baukasten.")
    return 0
