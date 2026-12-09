"""Findet Spiel, Mod-Ordner, MOMI und Spielstände (nur lesen) und läuft MOMI. Nach der Logik von tools/windows/Common.ps1 und tools/linux/common.sh.
Nichts hier lädt etwas aus dem Netz."""
import hashlib, os, re, shutil, subprocess, sys, time
from pathlib import Path

from .common import Abbruch, STEAM_APP_ID, kit_info

IST_WINDOWS = os.name == "nt"
MOMI_NAME = "ModsOfMistriaInstaller-cli.exe" if IST_WINDOWS else "ModsOfMistriaInstaller-cli-linux"
MOMI_SHA256 = {"ModsOfMistriaInstaller-cli.exe": "db3351b49fa60671406f5718d67b3bd3b2348d8907e3c4a1a1a7fff0c39e76a9",
               "ModsOfMistriaInstaller-cli-linux": "69fb6fb0d0a656e3fd31731b0e286bf8a1d27115a799b11270885cd821455e0e"}
MT_MOD = "Multiplayer"


def app_dir():
    if IST_WINDOWS:
        return Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "MistriaMultiplayer"
    return Path.home() / ".local/share/MistriaMultiplayer"


def _steam_wurzeln():
    out = []
    if IST_WINDOWS:
        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as k:
                out.append(Path(winreg.QueryValueEx(k, "SteamPath")[0]))
        except OSError:
            pass
        for p in (r"C:\Program Files (x86)\Steam", r"C:\Program Files\Steam"):
            out.append(Path(p))
    else:
        h = Path.home()
        out += [h / ".local/share/Steam", h / ".steam/steam", h / ".var/app/com.valvesoftware.Steam/.local/share/Steam"]
    return out


def _bibliotheken(wurzel):
    libs = [wurzel]
    vdf = wurzel / "steamapps" / "libraryfolders.vdf"
    if vdf.exists():
        for m in re.finditer(r'"path"\s+"([^"]+)"', vdf.read_text(encoding="utf-8", errors="replace")):
            libs.append(Path(m.group(1).replace("\\\\", "\\")))
    return libs


def finde_spiel(hinweis=None):
    """Spielordner (mit Maybe.toml) oder Abbruch mit deutschem Satz."""
    kand = []
    h = hinweis or os.environ.get("MISTRIA_GAME")
    if h:
        kand.append(Path(h))
    for w in _steam_wurzeln():
        for lib in _bibliotheken(w):
            acf = lib / "steamapps" / f"appmanifest_{STEAM_APP_ID}.acf"
            d = "Fields of Mistria"
            if acf.exists():
                m = re.search(r'"installdir"\s+"([^"\\/]+)"', acf.read_text(encoding="utf-8", errors="replace"))
                d = m.group(1) if m else d
            kand.append(lib / "steamapps" / "common" / d)
    for k in kand:
        if (k / "Maybe.toml").exists():
            GEFUNDEN["spiel"] = k
            return k
    raise Abbruch("Fields of Mistria ist über Steam nicht installiert (oder noch nicht fertig geladen). Installiere es, starte es einmal und versuche es dann noch einmal."
                  + (f"\n(Der angegebene Ordner '{h}' ist kein Spielordner.)" if h else ""))


def buildid(spiel):
    """Steam-Fassung des Spiels (buildid aus dem Manifest), sonst None."""
    p = Path(spiel)
    for acf in (p.parent.parent / f"appmanifest_{STEAM_APP_ID}.acf",):
        if acf.exists():
            m = re.search(r'"buildid"\s+"(\d+)"', acf.read_text(encoding="utf-8", errors="replace"))
            if m:
                return m.group(1)
    return None


def spiel_buildid():
    try:
        return buildid(finde_spiel())
    except Abbruch:
        return None


def mods_ordner(hinweis=None):
    """Ordner, in dem MOMI die Mods liest (enthält den Mod 'Multiplayer')."""
    kand = []
    h = hinweis or os.environ.get("MISTRIA_MODS")
    if h:
        kand.append(Path(h))
    if IST_WINDOWS:
        try:
            kand.append(finde_spiel() / "mods")
        except Abbruch:
            pass
    else:
        kand += [app_dir() / "momi-home" / "mistria-mods", Path.home() / "mistria-mods"]
    for k in kand:
        if (k / MT_MOD / "manifest.json").exists():
            return k
    raise Abbruch("Mistria Together ist auf diesem PC noch nicht eingerichtet (der Mod-Ordner 'Multiplayer' fehlt). "
                  "Richte zuerst Mistria Together mit Setup ein, dann geht es hier weiter.")


def mod_version(mods):
    import json
    return json.loads((Path(mods) / MT_MOD / "manifest.json").read_text(encoding="utf-8-sig")).get("version", "0")


def momi_exe(hinweis=None):
    kand = [h for h in (hinweis, os.environ.get("MISTRIA_MOMI")) if h]
    kand.append(str(app_dir() / "momi" / MOMI_NAME))
    if not IST_WINDOWS:
        kand.append(str(Path.home() / ".local/opt/momi/v0.18.0" / MOMI_NAME))
    for k in kand:
        if Path(k).exists():
            if hinweis is None and Path(k).name in MOMI_SHA256:   # gefundenes Programm gegen die feste Summe prüfen (offizielles v0.18.0)
                h = hashlib.sha256(Path(k).read_bytes()).hexdigest()
                if h != MOMI_SHA256[Path(k).name]:
                    raise Abbruch(f"Das Programm MOMI unter '{k}' ist nicht die erwartete Fassung (Prüfsumme stimmt nicht) und wird deshalb nicht ausgeführt. Richte Mistria Together mit Setup noch einmal ein.")
            return Path(k)
    raise Abbruch("MOMI (das Programm, das Mods ins Spiel einbaut) wurde nicht gefunden. Richte zuerst Mistria Together mit Setup ein. Der Baukasten lädt nichts aus dem Internet.")


GEFUNDEN = {"spiel": None}


def save_root():
    if IST_WINDOWS:
        return Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "FieldsOfMistria"
    fp = Path.home() / ".var/app/com.valvesoftware.Steam"    # Flatpak-Steam: das Spiel sieht dort ein eigenes HOME, die Spielstände liegen darunter
    if GEFUNDEN["spiel"] is not None and fp in Path(GEFUNDEN["spiel"]).parents:
        return fp / ".local/share/FieldsOfMistria"
    return Path.home() / ".local/share/FieldsOfMistria"


def spiel_laeuft(spiel):
    """True, wenn das Spiel aus genau diesem Ordner läuft."""
    spiel = Path(spiel)
    try:
        if IST_WINDOWS:
            out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq FieldsOfMistria.exe", "/NH"], capture_output=True, text=True, timeout=30).stdout
            return "FieldsOfMistria.exe" in out
        for p in Path("/proc").iterdir():
            if p.name.isdigit():
                try:
                    if (p / "exe").resolve() == (spiel / "FieldsOfMistria").resolve():
                        return True
                except OSError:
                    continue
    except (OSError, subprocess.SubprocessError):
        return False
    return False


def momi_grund(text, spiel):
    """None = MOMI hat eingebaut; sonst der deutsche Grund (gleiche Erfolgszeilen wie Setup und deploy.sh)."""
    m = re.search(r"Guessed Location:\s*(.+)", text)
    if m:
        gesehen = m.group(1).strip().rstrip("\\/").replace("\\", "/")
        if gesehen.lower() != str(spiel).rstrip("\\/").replace("\\", "/").lower() and not gesehen.endswith("Fields of Mistria"):
            return f"MOMI hat einen anderen Spielordner gewählt: {gesehen}"
    if "compile gate: OK" not in text:
        if re.search(r"-1073741515|0xC0000135", text):
            return "Das Spiel startet auf diesem PC noch nicht, weil ein Windows-Baustein fehlt. Starte Fields of Mistria einmal über Steam und beende es wieder."
        if not m:
            return "MOMI findet das Spiel nicht. Es sucht nur an den üblichen Steam-Orten."
        return "MOMI meldet keinen erfolgreichen Prüflauf (compile gate). Meist ist die Erweiterung fehlerhaft: schau in Pruefbericht.txt und in das MOMI-Protokoll."
    n = re.search(r"(\d+) mod\(s\) installed(?:, (\d+) skipped)?", text)
    if n and n.group(2) and re.search(r"[1-9]", n.group(2)):
        return "MOMI hat einen Mod ausgelassen, weil er sich nicht übersetzen ließ (die Erweiterung passt nicht zu dieser Spielversion oder enthält einen Fehler)."
    if not n or not re.search(r"[1-9]", n.group(1)):
        return "MOMI meldet keine installierten Mods."
    return None


def momi_lauf(momi, spiel, log):
    """Lässt MOMI laufen (ohne Eingabe, höchstens 10 Minuten). -> Grund oder None. Das Protokoll liegt in `log`."""
    env = dict(os.environ)
    if not IST_WINDOWS:
        mh = app_dir() / "momi-home"
        env["HOME"] = str(mh if mh.exists() else Path.home())
    Path(log).parent.mkdir(parents=True, exist_ok=True)
    with open(log, "wb") as f:
        try:
            subprocess.run([str(momi)], cwd=str(Path(momi).parent), stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT, env=env, timeout=600)
        except subprocess.TimeoutExpired:
            return "MOMI hat nach 10 Minuten nicht geantwortet."
        except OSError as e:
            return f"MOMI ließ sich nicht starten ({e})."
    return momi_grund(Path(log).read_text(encoding="utf-8", errors="replace"), spiel)


def sichere_staende(ziel_wurzel=None):
    """Kopiert den Spielstand-Ordner nach <APP>/backups/saves-<Zeit>, wenn seit der letzten Sicherung etwas neuer ist. -> Pfad oder None (keine Stände)."""
    saves = save_root() / "saves"
    if not saves.is_dir():
        return None
    bk = (Path(ziel_wurzel) if ziel_wurzel else app_dir() / "backups")
    bk.mkdir(parents=True, exist_ok=True)
    neuste = max((p.stat().st_mtime for p in saves.rglob("*") if p.is_file()), default=0)
    alt = sorted(bk.glob("saves-*"))
    if alt and max((p.stat().st_mtime for p in alt[-1].rglob("*") if p.is_file()), default=0) >= neuste:
        return alt[-1]          # seit der letzten Sicherung ist nichts Neues dazugekommen
    ziel = bk / ("saves-" + time.strftime("%Y%m%d-%H%M%S"))
    n = 1
    while ziel.exists():
        n += 1
        ziel = bk / ("saves-" + time.strftime("%Y%m%d-%H%M%S") + f"-{n}")
    shutil.copytree(saves, ziel)
    return ziel
