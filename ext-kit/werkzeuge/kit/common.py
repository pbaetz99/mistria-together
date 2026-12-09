"""Gemeinsame Teile der Baukasten-Werkzeuge: Ausgabe, Dateien lesen, Meldungen sammeln, Sicherungen.
Nur Standardbibliothek (Python 3.11+, wegen tomllib)."""
import hashlib, json, os, re, shutil, sys, time, zipfile
from pathlib import Path

try:
    import tomllib
except ImportError:  # Python vor 3.11
    sys.exit("Dieses Werkzeug braucht Python 3.11 oder neuer (oder das mitgelieferte Python im Ordner werkzeuge\\python).")

KIT_DIR = Path(__file__).resolve().parent.parent          # werkzeuge/
KIT_ROOT = KIT_DIR.parent                                 # Baukasten-Ordner
# Der Karten-Umwandler liegt im Repo unter tools/ und im gepackten Baukasten neben kit.py (eine Quelle, kein Doppel im Repo).
for _p in (KIT_DIR, KIT_ROOT.parent / "tools"):     # erst der eigene Ordner; ein fremdes tools\ neben dem Baukasten wird nur im Repo gebraucht, nie vorgezogen
    if (_p / "tiled_to_mistria.py").exists():
        sys.path.insert(0, str(_p))
        break
STEAM_APP_ID = "2142790"
EXT_MOD_NAME = "MistriaTogetherExt"
NAME_RE = re.compile(r"^[a-z0-9_]{1,32}$")
ID_RE = re.compile(r"^[a-z0-9_]+$")
MAX_PFAD = 90          # Zeichen des Arbeitsordner-Pfads, darüber meckert Windows bei tiefen Spielpfaden
HEX16 = lambda s: hashlib.sha1(s.encode()).hexdigest()[:16]


def beispiel_pfad():
    """Die mitgelieferte Beispiel-Erweiterung (im gepackten Baukasten 'Beispiel-Erweiterung', im Repo ext-kit/beispiel/Meine-Erweiterung)."""
    for p in (KIT_ROOT / "Beispiel-Erweiterung", KIT_ROOT / "beispiel" / "Meine-Erweiterung"):
        if p.is_dir():
            return p
    raise Abbruch("Die Beispiel-Erweiterung fehlt im Baukasten-Ordner. Entpacke den Baukasten noch einmal ganz.")


def kit_info():
    p = KIT_DIR / "kit.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"kit_format": 1, "mod_min": "0.0.0"}


# ---------- Ausgabe ([OK] / [FEHLT] / [ACHTUNG], nie nur Farbe) ----------
def say(text=""):
    try:
        print(text, flush=True)
    except BrokenPipeError:
        pass

def ok(text): say(f"  [OK] {text}")
def fehlt(text): say(f"  [FEHLT] {text}")
def achtung(text): say(f"  [ACHTUNG] {text}")
def schritt(text): say(f"\n{text}")

class Abbruch(Exception):
    """Ein Werkzeug bricht mit einem verständlichen Satz ab; kit.py zeigt ihn und beendet mit Code 1."""


def version_tuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", str(v))[:4]) or (0,)


# ---------- Dateien lesen ----------
def lies_text(path):
    """-> (text, hinweis). UTF-8 (auch mit BOM), sonst Windows-1252 mit Hinweis."""
    raw = Path(path).read_bytes()
    try:
        return raw.decode("utf-8-sig"), None
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace"), "Die Datei ist nicht als UTF-8 gespeichert (Umlaute können falsch aussehen). Speichere sie im Editor als UTF-8."


TOML_UEBERSETZUNG = [  # (Muster der tomllib-Meldung, deutscher Satz)
    (r"Expected '=' after a key", "Hinter dem Namen fehlt ein Gleichheitszeichen '='."),
    (r"Unterminated string|Illegal character '\\n'", "Ein Text ist nicht mit Anführungszeichen \" beendet."),
    (r"Unclosed array", "Eine eckige Klammer [ ... ] ist nicht geschlossen."),
    (r"Unclosed inline table", "Eine geschweifte Klammer { ... } ist nicht geschlossen."),
    (r"Expected ',' or '\]'|Expected ',' or '}'|Expected ']' at the end", "Zwischen zwei Einträgen fehlt ein Komma."),
    (r"Cannot declare .* twice|Cannot overwrite a value|Duplicate", "Dieser Name steht zweimal in der Datei."),
    (r"Invalid value", "Der Wert ist nicht lesbar. Texte stehen in \"Anführungszeichen\", Zahlen ohne."),
    (r"Invalid statement|Expected newline", "Diese Zeile ist nicht lesbar. Pro Zeile steht nur ein Eintrag (name = wert)."),
    (r"Invalid initial character for a key part", "Ein Name beginnt mit einem Zeichen, das hier nicht erlaubt ist."),
    (r"Unescaped '\\' in a string|Invalid escape", "In einem Text steht ein einzelner Rückwärts-Schrägstrich. Schreibe ihn doppelt (\\\\) oder nimm einen normalen Schrägstrich /."),
    (r"Invalid (hex|octal|binary|date|time)", "Eine Zahl oder ein Datum ist nicht lesbar."),
    (r"Empty key|Invalid key", "Ein Name vor dem '=' fehlt oder ist ungültig."),
]

def uebersetze_toml_fehler(msg):
    m = re.search(r"\(at (?:line (\d+), column (\d+)|end of document)\)", msg)
    zeile = int(m.group(1)) if m and m.group(1) else None
    kern = re.sub(r"\s*\(at .*\)$", "", msg)
    for muster, satz in TOML_UEBERSETZUNG:
        if re.search(muster, kern):
            return zeile, satz
    return zeile, f"Die Zeile ist nicht lesbar ({kern})."

def lies_toml(path):
    """-> (dict, None) oder (None, (zeile, satz)). Der Hinweis zur Kodierung wird als dritter Wert geliefert."""
    text, hinweis = lies_text(path)
    try:
        return tomllib.loads(text), None, hinweis
    except tomllib.TOMLDecodeError as e:
        return None, uebersetze_toml_fehler(str(e)), hinweis


def kanonisch(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def datei_hash(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for blk in iter(lambda: f.read(1 << 20), b""):
            h.update(blk)
    return h.hexdigest()


# ---------- Meldungen ----------
class Bericht:
    """Sammelt Meldungen. FEHLER = ohne Reparatur wird das Paket ungültig oder das Spiel stürzt ab. HINWEIS = sieht unfertig aus, baut trotzdem."""
    def __init__(self, ordner):
        self.ordner = Path(ordner)
        self.fehler, self.hinweise = [], []

    def rel(self, datei):
        try:
            return str(Path(datei).resolve().relative_to(self.ordner.resolve()))
        except Exception:
            return str(datei)

    def _add(self, liste, regel, datei, zeile, was, tun):
        ort = f"{self.rel(datei)}" + (f", Zeile {zeile}" if zeile else "") if datei else ""
        eintrag = {"regel": regel, "ort": ort, "was": was, "tun": tun}
        if eintrag not in liste:                 # dieselbe Meldung nur einmal (zum Beispiel ein Punkt, der im Tagesplan zweimal vorkommt)
            liste.append(eintrag)

    def f(self, regel, datei, was, tun="", zeile=None):
        self._add(self.fehler, regel, datei, zeile, was, tun)

    def h(self, regel, datei, was, tun="", zeile=None):
        self._add(self.hinweise, regel, datei, zeile, was, tun)

    def text(self, limit=10):
        out = []
        def block(titel, liste):
            if not liste:
                return
            out.append(titel)
            for m in liste[:limit]:
                out.append(f"  [{m['regel']}] {m['ort']}" if m["ort"] else f"  [{m['regel']}]")
                out.append(f"      {m['was']}")
                if m["tun"]:
                    out.append(f"      So geht es weiter: {m['tun']}")
            if len(liste) > limit:
                out.append(f"  ... und {len(liste) - limit} weitere, siehe Pruefbericht.txt")
        block("Das muss noch repariert werden:", self.fehler)
        block("Zur Information:", self.hinweise)
        return "\n".join(out)

    def voll(self):
        return self.text(limit=10 ** 6)


# ---------- Sicherungen der eigenen Arbeit (H5) ----------
SICHERUNG_BEHALTEN = 10
AUSGENOMMEN = ("spielinhalte", "spielinhalte.alt", "_bau")

def sichere_arbeit(ordner, ziel):
    """Zip der Arbeit ohne spielinhalte und _bau nach <ziel>/Meine-Erweiterung-<Datum>.zip; die letzten 10 bleiben."""
    ordner, ziel = Path(ordner), Path(ziel)
    ziel.mkdir(parents=True, exist_ok=True)
    zp = ziel / ("Meine-Erweiterung-" + time.strftime("%Y%m%d-%H%M%S") + ".zip")
    with zipfile.ZipFile(zp, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(ordner.rglob("*")):
            rel = p.relative_to(ordner)
            if p.is_file() and rel.parts[0] not in AUSGENOMMEN and ziel not in p.parents and p != zp:   # nie frühere Sicherungen und nicht die eigene Datei (sonst wächst sie ohne Ende)
                z.write(p, str(rel).replace("\\", "/"))
    alle = sorted(ziel.glob("Meine-Erweiterung-*.zip"))
    for alt in alle[:-SICHERUNG_BEHALTEN]:
        alt.unlink()
    return zp


def leeren_ordner(p):
    """Löscht einen Ordner unter _bau o. Ä.; folgt keinen Verknüpfungen (Junctions)."""
    p = Path(p)
    if p.is_symlink() or (os.name == "nt" and p.exists() and bool(os.stat(p, follow_symlinks=False).st_file_attributes & 0x400)):
        p.unlink()
    elif p.exists():
        shutil.rmtree(p)


def schreibe(path, text):
    """Text als UTF-8 mit LF, ohne BOM."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.replace("\r\n", "\n").encode("utf-8"))


def toml_str(s):
    """Maskiert einen Text für eine TOML-Zeichenkette in Anführungszeichen."""
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def xml_attr(s):
    return str(s).replace("&", "&amp;").replace('"', "&quot;").replace("<", "&lt;").replace(">", "&gt;").replace("\n", "&#10;")
