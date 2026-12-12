"""Liest den Arbeitsordner einmal ein (alle Tabellen, Texte, Karten) und sammelt dabei die Lesefehler. Prüfer und Bauer arbeiten darauf."""
import re
from pathlib import Path

from . import karten, texte
from .common import Bericht, lies_text, lies_toml, ID_RE, NAME_RE

KIT_TABELLEN = ["figuren", "tueren", "laeden", "welt", "musik", "story"]   # Tabellen, die der Mod liest (fiddle/mt_ext/)
IDS_DATEIEN = {"gegenstaende": "items", "orte": "orte", "figuren": "npcs", "quests": "quests", "monster": "monster", "sprites": "sprites",
               "fische": "fische", "objekte": "objekte", "kachelsaetze": "kachelsaetze", "lichter": "lichter", "szenen": "szenen", "laeden": "laeden"}
IDS_UMGEKEHRT = {v: k for k, v in IDS_DATEIEN.items()}   # Dateiname -> Name in der Prüfung


def lade_ids(ordner):
    """spielinhalte/ids/<liste>.txt -> {liste: set}. Fehlen sie (nicht geholt), ist das Ergebnis leer."""
    d = Path(ordner) / "spielinhalte" / "ids"
    out = {}
    if d.is_dir():
        for p in d.glob("*.txt"):
            out[IDS_UMGEKEHRT.get(p.stem, p.stem)] = {z.split("\t")[0].strip() for z in p.read_text(encoding="utf-8").splitlines() if z.strip() and not z.startswith("#")}
    return out


class Arbeit:
    def __init__(self, ordner, bericht=None):
        self.ordner = Path(ordner)
        self.b = bericht or Bericht(self.ordner)
        self.cfg = {}
        self.tab = {}                 # Kit-Tabellen
        self.spiel = {}               # relativer Pfad unter spieldaten -> dict
        self.toml_pfade = {}          # alle gelesenen TOML-Dateien: Pfad -> dict
        self.dialoge, self.szenen = {}, {}      # Dateiname -> Blöcke
        self.dialog_raw = {}          # *.c.toml: Pfad -> dict
        self.karten = {}              # ortsname -> (m, info) | None
        self.karten_pfade = {}
        self.ids = lade_ids(self.ordner)
        self._lese_alles()

    # ---- Hilfen ----
    def _toml(self, pfad, regel="R02"):
        d, fehler, hinweis = lies_toml(pfad)
        if hinweis:
            self.b.h("R28", pfad, hinweis)
        if fehler:
            self.b.f(regel, pfad, fehler[1], "Öffne die Datei im Editor und gehe zu dieser Zeile.", zeile=fehler[0])
            return None
        self.toml_pfade[Path(pfad)] = d
        return d

    def _doppelte_arrays(self, pfad):
        text, _ = lies_text(pfad)
        for nr, z in enumerate(text.splitlines(), 1):
            if re.match(r"^\s*\[\[", z):
                self.b.f("R03", pfad, "Hier beginnt eine Tabellenliste mit doppelten eckigen Klammern [[...]]. Das Spiel liest solche Listen doppelt ein.",
                         "Schreibe die Liste in eckigen Klammern in einer Zeile: name = [ { ... }, { ... } ]", zeile=nr)
                return

    def _lese_alles(self):
        o = self.ordner
        p = o / "erweiterung.toml"
        if not p.exists():
            self.b.f("R01", p, "Die Datei erweiterung.toml fehlt. In ihr stehen der Name der Erweiterung und das Vorwort der Namen.", "Kopiere sie aus dem Ordner 'vorlagen'.")
        else:
            self.cfg = self._toml(p) or {}
        for n in KIT_TABELLEN:
            tp = o / "tabellen" / f"{n}.toml"
            if tp.exists():
                d = self._toml(tp)
                if d is not None:
                    self.tab[n] = d
                self._doppelte_arrays(tp)
        if (o / "tabellen").is_dir():
            for tp in sorted((o / "tabellen").glob("*.toml")):
                if tp.stem not in KIT_TABELLEN:
                    self.b.h("R02", tp, f"Die Tabelle '{tp.stem}' gibt es nicht. Erlaubt sind: {', '.join(KIT_TABELLEN)}.", "Die Datei wird nicht gebaut.")
        if (o / "spieldaten").is_dir():
            for sp in sorted((o / "spieldaten").rglob("*.toml")):
                d = self._toml(sp)
                if d is not None:
                    self.spiel[str(sp.relative_to(o / "spieldaten")).replace("\\", "/")] = d
        for q in self.quest_dateien():
            qp = o / "spieldaten" / (q + ".toml")
            if qp.exists():
                self._doppelte_arrays(qp)
        for tp in sorted((o / "gespraeche").glob("*")) if (o / "gespraeche").is_dir() else []:
            if tp.name.endswith(".c.toml"):
                d = self._toml(tp)
                if d is not None:
                    self.dialog_raw[tp] = d
            elif tp.suffix == ".txt":
                self._text(tp, "gespraech", self.dialoge)
        for tp in sorted((o / "szenen").glob("*.txt")) if (o / "szenen").is_dir() else []:
            self._text(tp, "szene", self.szenen)
        for tp in sorted((o / "karten").glob("*.tmx")) if (o / "karten").is_dir() else []:
            name = karten.ort_name(tp)
            self.karten_pfade[name] = tp
            try:
                res, pb = karten.karte_lesen(o, tp)
            except karten.KartenFehler as e:
                self.b.f("R14" if "Ebene" in str(e) else "R13", tp, str(e))
                res, pb = None, []
            except Exception as e:                       # kaputte Karte: eine Meldung, kein Absturz
                self.b.f("R06", tp, f"Die Karte lässt sich nicht lesen ({e}).", "Öffne sie in Tiled und speichere sie neu; sonst nimm die Vorlage 'vorlage-aussen' als Ausgangspunkt.")
                res, pb = None, []
            for regel, was, tun in pb:
                self.b.f(regel, tp, was, tun)
            self.karten[name] = res

    def _text(self, pfad, art, ziel):
        text, hinweis = lies_text(pfad)
        if hinweis:
            self.b.h("R28", pfad, hinweis)
        try:
            ziel[pfad.name] = texte.lies_bloecke(text, art)
        except texte.TextFehler as e:
            self.b.f("R25" if art == "szene" else "R21", pfad, e.text, "Öffne die Datei im Editor und gehe zu dieser Zeile.", zeile=e.zeile)

    # ---- Auskünfte ----
    def prefix(self):
        return str(self.cfg.get("praefix", ""))

    def home(self):
        return str(self.cfg.get("home", ""))

    def quest_dateien(self):
        return list((self.tab.get("story") or {}).get("quests_dateien", []))

    def eigene_orte(self):
        return set(self.karten_pfade)

    def alle_gespraech_namen(self):
        n = set()
        for bl in self.dialoge.values():
            n |= {b["name"] for b in bl}
        for d in self.dialog_raw.values():
            n |= {k for k in d if isinstance(d[k], dict)}
        for bl in self.szenen.values():
            n |= {b["name"] for b in bl}
        return n

    def spiel_tabellen(self, startet=None):
        """(Datei, Name, dict) aller obersten Tabellen in spieldaten/**."""
        for pfad, d in self.spiel.items():
            if startet and not pfad.startswith(startet):
                continue
            for k, v in d.items():
                if isinstance(v, dict):
                    yield pfad, k, v

    def eigene_ids(self):
        """Alle Kennungen, die dieser Ordner neu in das Spiel bringt (für die Liste 'schon eingebaut')."""
        ids = set()
        for pfad, k, v in self.spiel_tabellen():
            if pfad.startswith(("items/", "mt_", "quests/")) or "quest" in pfad or pfad in ("stores.toml", "fish.toml", "lights.toml") or pfad.startswith(("monsters/", "object_prototypes/")):
                ids.add(k)
        ids |= self.eigene_orte()
        ids |= set(self.tab.get("figuren", {}).get("ids", []))
        return ids
