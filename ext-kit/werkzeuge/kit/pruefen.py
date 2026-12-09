"""Prüft den Arbeitsordner, bevor etwas ins Spiel geht. Meldungen auf Deutsch, mit Datei und (wo es geht) Zeile.
FEHLER ("Das muss noch repariert werden") = ohne Reparatur wird das Paket ungültig oder das Spiel stürzt ab.
HINWEIS ("Zur Information") = sieht unfertig aus, wird aber gebaut (fehlende Texte werden mit einem Platzhalter gefüllt)."""
import hashlib, os, re
from pathlib import Path

from . import bild, karten, tmx, typen
from .arbeit import Arbeit, KIT_TABELLEN
from .bauen import GESCHENK_ARTEN, TAGES_STUFEN, fehlende_gespraeche, FIGUR_TEILE
from .common import Bericht, NAME_RE, ID_RE, MAX_PFAD, lies_text

REGELN = {  # Kennung -> Kurzbeschreibung (Selbsttest und Anleitung)
    "R01": "erweiterung.toml fehlt oder ist unvollständig", "R02": "Datei ist nicht lesbar (TOML)", "R03": "Liste mit doppelten eckigen Klammern",
    "R04": "Verweis auf eine unbekannte Kennung", "R05": "Spielinhalte fehlen oder sind veraltet", "R06": "Karte hat das falsche Format",
    "R07": "Ebene 'Boden' fehlt oder hat Lücken", "R08": "Startpunkt fehlt oder doppelt", "R09": "Ortsname ungültig oder schon vergeben",
    "R10": "Tür ohne Ziel oder Blickrichtung", "R11": "Tür ohne Rückweg", "R12": "Name in der Karte doppelt", "R13": "Kachelsatz oder Bild nicht gefunden",
    "R14": "Eine Ebene benutzt mehrere Kachelsätze", "R15": "Verweis auf einen Punkt, den es nicht gibt", "R16": "Verweis auf einen Ort, den es nicht gibt",
    "R17": "Figuren-Bilder fehlen", "R18": "Figuren-Bild hat die falsche Größe", "R19": "Gespräch fehlt", "R20": "Quest ohne Start",
    "R21": "Gespräch nicht lesbar", "R22": "Quest unvollständig", "R24": "Gegenstand unvollständig", "R25": "Szene nicht lesbar oder unvollständig",
    "R26": "Bild stammt aus dem Spiel", "R27": "Bildformat oder halbdurchsichtige Pixel", "R28": "Datei nicht als UTF-8 gespeichert",
    "R29": "Name ohne Vorwort", "R30": "Pfad zu lang", "R31": "Kennung war schon eingebaut und fehlt jetzt", "R32": "Zustand unvollständig",
    "R33": "Auslöser unbekannt", "R34": "Kennung doppelt vergeben", "R35": "Tabelle verweist auf etwas, das fehlt",
    "R36": "Name mit unerlaubten Zeichen", "R37": "Wert mit falscher Art (Text statt Zahl o. Ä.)", "R38": "Sprecher ist keine Figur des Spiels",
    "R39": "Gegenstandsbild falsch benannt", "R40": "Mehrere Tore mit eigener Beschriftung im selben Ort",
}
FIGUR_GROESSEN = {"idle": (80, 80), "walk": (320, 80), "portrait": (592, 180)}


def spielbild_summen(ordner):
    """Prüfsummen der Spielbilder (Datei und Bildinhalt) aus den geholten Spielinhalten, sonst None."""
    sp = Path(ordner) / "spielinhalte" / "ids" / "pruefsummen.txt"
    if not sp.exists():
        return None
    return {w for z in sp.read_text(encoding="utf-8").splitlines() for w in z.split("\t")[:2] if z}


def hashlib_sha1(b):
    return hashlib.sha1(b).hexdigest()


def spiel_liste(pfad):
    """Welche Kennungsliste des Spiels gehört zu einer Datei unter spieldaten\\ (None: keine bekannte)."""
    for pre, liste in (("items/", "gegenstaende"), ("stores.toml", "laeden"), ("fish.toml", "fische"), ("lights.toml", "lichter"), ("locations.toml", "orte"),
                       ("monsters/", "monster"), ("object_prototypes/", "objekte")):
        if pfad.startswith(pre):
            return liste
    return "quests" if "quest" in pfad else None


def kurzer_pfad_tipp():
    return "Verschiebe den Baukasten-Ordner (nicht kopieren) nach C:\\Mistria-Baukasten." if os.name == "nt" else "Verschiebe den Baukasten-Ordner (nicht kopieren) an eine Stelle mit kurzem Pfad, zum Beispiel ~/Mistria-Baukasten."


def suche_zeile(pfad, nadel):
    try:
        text, _ = lies_text(pfad)
    except OSError:
        return None
    for nr, z in enumerate(text.splitlines(), 1):
        if nadel in z:
            return nr
    return None


class Pruefer:
    def __init__(self, ordner, trotzdem_geloescht=False):
        self.ordner = Path(ordner)
        self.a = Arbeit(self.ordner)
        self.b = self.a.b
        self.ids = self.a.ids
        self.trotzdem = trotzdem_geloescht
        self.eigen_items, self.eigen_quests, self.eigen_sprites = set(), set(), set()
        self.eigen_orte = self.a.eigene_orte()
        self.punkte = {n: set(res[1]["punkte"]) | set(res[1]["start"]) for n, res in self.a.karten.items() if res}

    # ---- Hilfen ----
    suche = staticmethod(suche_zeile)

    def bekannt(self, art, wert):
        """True/False; None, wenn die Spielinhalte nicht geholt sind (dann kann man nicht prüfen)."""
        gl = self.ids.get(art)
        eigen = {"gegenstaende": self.eigen_items, "quests": self.eigen_quests, "orte": self.eigen_orte, "sprites": self.eigen_sprites}.get(art, set())
        if wert in eigen:
            return True
        return None if gl is None else wert in gl

    def verweis(self, art, wert, datei, wo, tun="", regel="R04"):
        r = self.bekannt(art, wert)
        if r is False:
            self.b.f(regel, datei, f"{wo}: '{wert}' gibt es weder im Spiel noch in deiner Erweiterung.",
                     tun or "Schlage die Kennung im Katalog nach (spielinhalte\\katalog\\index.html) oder lege sie selbst an.", zeile=suche_zeile(datei, wert))
        return r

    # ---- Ablauf ----
    def laufen(self):
        self.config()
        self.sammle_eigenes()
        self.stand()
        self.karten_regeln()
        self.rueckwege()
        vorher = len(self.b.fehler)
        typen.tabellen(self)
        typfehler = len(self.b.fehler) > vorher          # erst die falschen Werte reparieren; die Verweisregeln rechnen mit ihnen und folgen im nächsten Lauf
        if not typfehler:
            self.tabellen_regeln()
        self.spieldaten_regeln()
        self.bilder_regeln()
        if not typfehler:
            self.texte_regeln()
        self.geloeschte_ids()
        self.pfad()
        return self.b

    def config(self):
        c, p = self.a.cfg, self.ordner / "erweiterung.toml"
        if not c:
            return
        n = str(c.get("name", ""))
        if not NAME_RE.match(n) or n == "none":
            self.b.f("R01", p, f"Der Name '{n}' ist nicht erlaubt. Erlaubt sind Kleinbuchstaben, Ziffern und _, höchstens 32 Zeichen, nicht 'none'.", "Ändere die Zeile name = ... in erweiterung.toml.", zeile=suche_zeile(p, "name"))
        pre = str(c.get("praefix", ""))
        if not re.match(r"^[a-z][a-z0-9]*(_[a-z0-9]+)*_$", pre):
            self.b.f("R01", p, f"Das Vorwort '{pre}' ist nicht erlaubt. Es besteht aus Kleinbuchstaben und endet mit einem Unterstrich, zum Beispiel mein_dorf_.", "Ändere die Zeile praefix = ... in erweiterung.toml.", zeile=suche_zeile(p, "praefix"))
        h = str(c.get("home", ""))
        if h and h not in self.eigen_orte and self.bekannt("orte", h) is False:
            self.b.f("R16", p, f"Der Standardort '{h}' (home) ist weder eine deiner Karten noch ein Ort des Spiels.", "Nimm den Namen einer Karte aus dem Ordner karten (ohne .tmx).", zeile=suche_zeile(p, "home"))
        elif not h:
            self.b.f("R01", p, "Es fehlt die Zeile home = ... (der Standardort der Tabellen).", "Schreibe den Namen deiner Hauptkarte ohne .tmx hinein.")

    def sammle_eigenes(self):
        for pfad, name, v in self.a.spiel_tabellen("items/"):
            self.eigen_items.add(name)
        for pfad, name, v in self.a.spiel_tabellen():
            if "quest" in pfad or pfad.startswith("mt_") or "stages" in v:
                self.eigen_quests.add(name)
        gi = self.ordner / "bilder" / "gegenstaende"
        self.eigen_sprites |= {p.stem for p in gi.glob("*.png")} if gi.is_dir() else set()
        # Doppelte Kennungen in zwei Dateien und Namen, die das Spiel oder der Mod schon vergeben hat (spieldaten\ darf nichts überschreiben)
        gesehen = {}
        for pfad, name, v in self.a.spiel_tabellen():
            datei = self.ordner / "spieldaten" / pfad
            if pfad.startswith(("mt_locale/", "mt_ext/")):
                self.b.f("R34", datei, "Diese Datei gehört dem Mod Mistria Together. Eigene Texte stehen in tabellen\\ und gespraeche\\.", "Lösche die Datei aus spieldaten\\.")
                continue
            art = spiel_liste(pfad)
            if art and (art, name) in gesehen and gesehen[(art, name)] != pfad:
                self.b.f("R34", datei, f"'{name}' steht auch in {gesehen[(art, name)]}.", "Jede Kennung darf nur einmal vergeben werden.", zeile=suche_zeile(datei, f"[{name}]"))
            gesehen[(art, name)] = pfad
            liste = self.ids.get(art)
            if liste is not None and name in liste:
                self.b.f("R34", datei, f"'{name}' gibt es schon im Spiel. Mit dieser Datei würdest du es überschreiben, auch bei ausgeschalteter Erweiterung.", "Nimm eine andere Kennung mit deinem Vorwort.", zeile=suche_zeile(datei, f"[{name}]"))

    def stand(self):
        s = self.ordner / "spielinhalte" / "stand.txt"
        if not s.exists():
            self.b.h("R05", None, "Die Spielinhalte fehlen. Kennungen, Kachelsätze und Bilder des Spiels werden deshalb nicht geprüft.", "Doppelklick auf '2-Spielinhalte-holen' (dauert ein paar Minuten).")
            return
        try:
            from . import spiel
            alt = dict(z.split("=", 1) for z in s.read_text(encoding="utf-8").splitlines() if "=" in z).get("buildid")
            neu = spiel.spiel_buildid()
        except Exception:
            alt = neu = None
        if alt and neu and alt != neu:
            self.b.h("R05", s, "Das Spiel wurde aktualisiert, die geholten Spielinhalte sind von der alten Fassung.", "Doppelklick auf '2-Spielinhalte-holen'.")

    # ---- Karten ----
    def karten_regeln(self):
        game_orte = self.ids.get("orte")
        for name, res in self.a.karten.items():
            p = self.a.karten_pfade[name]
            if not NAME_RE.match(name):
                self.b.f("R09", p, f"Der Dateiname '{name}' ist nicht erlaubt. Erlaubt sind Kleinbuchstaben, Ziffern und _.", "Benenne die Datei um (ohne Leerzeichen und Umlaute).")
            elif game_orte and name in game_orte:
                self.b.f("R09", p, f"Einen Ort '{name}' gibt es schon im Spiel.", "Nimm einen anderen Dateinamen, am besten mit deinem Vorwort.")
            if res is None:
                continue
            m, info = res
            if len(info["start"]) != 1:
                self.b.f("R08", p, ("Es gibt keinen Startpunkt." if not info["start"] else f"Es gibt {len(info['start'])} Startpunkte."),
                         "Setze in Tiled genau ein Objekt der Klasse 'Startpunkt' (Name 'start') auf ein freies Feld nahe dem Eingang.")
            namen = [o for o in info["punkte"]] + list(info["start"]) + [n for n in info["doors"]] + list(info["bereiche"])
            for n in sorted(set(namen)):
                typen.kennung(self, p, "Karte", n, "Der Name eines Punkts, einer Tür oder eines Auslösers")
            doppelt = sorted({n for n in namen if namen.count(n) > 1 and n})
            for n in doppelt:
                self.b.f("R12", p, f"Der Name '{n}' kommt in der Karte mehrfach vor.", "Jeder Punkt, jede Tür und jeder Auslöser braucht einen eigenen Namen.")
            for tname, (ziel, key, d) in info["doors"].items():
                if not ziel or ziel == "bitte_waehlen":
                    self.b.f("R10", p, f"Die Tür '{tname}' hat noch kein Ziel.", "Wähle die Tür in Tiled und stelle rechts unter 'ziel' den Ort ein (Auswahlliste nach '3-Pruefen' neu laden: Tiled neu starten).")
                    continue
                typen.kennung(self, p, f"Tür '{tname}'", ziel, "Das Ziel")
                typen.kennung(self, p, f"Tür '{tname}'", key, "Der Schlüssel")
                if ziel not in self.eigen_orte and self.bekannt("orte", ziel) is False:
                    self.b.f("R16", p, f"Die Tür '{tname}' führt nach '{ziel}'. Diesen Ort gibt es nicht.", "Wähle in Tiled ein Ziel aus der Liste.")
                if d is None:
                    self.b.f("R10", p, f"Die Tür '{tname}' hat noch keine Blickrichtung.", "Stelle unter 'blick' ein, wohin man nach dem Durchgehen schaut. Ohne sie steht die Spielfigur nach dem Durchgehen in einer Wand.")
            for nm, fakt, a in info["zustaende"]:
                typen.kennung(self, p, "Zustand", nm, "Der Name des Zustands", gross=True)
                typen.kennung(self, p, f"Zustand '{nm}'", fakt, "Der Fakt")
                if not fakt:
                    self.b.f("R32", p, f"Der Zustand '{nm}' hat keinen Fakt (Eigenschaft 'fakt'): Er weiß nicht, wann er sich ändert.", "Trage den Fakt ein, zum Beispiel mein_dorf_bruecke_fertig.")
                for need, was in ((f"Zustand {nm} kaputt", "kaputt"), (f"Zustand {nm} repariert", "repariert"), (f"Zustand {nm} Sperre", "Sperre")):
                    if not any(l["name"] == (f"State_{nm}_Broken" if was == "kaputt" else f"State_{nm}_Fixed" if was == "repariert" else f"StateCol_{nm}_Fixed") for l in m["layers"]):
                        self.b.f("R32", p, f"Der Zustand '{nm}' braucht die Ebene '{need}'.", "Lege sie in Tiled an (Kachelebene).")

    def rueckwege(self):
        """Jede Tür von einem eigenen Ort in einen anderen eigenen Ort braucht einen Weg zurück (Tür in der Karte oder Eintrag in tueren.toml)."""
        kanten = {}
        for name, res in self.a.karten.items():
            for tname, (ziel, key, d) in (res[1]["doors"].items() if res else []):
                if ziel and ziel != "bitte_waehlen":
                    kanten[(name, ziel)] = self.a.karten_pfade[name]
        for tid, d in (self.a.tab.get("tueren") or {}).items():
            if isinstance(d, dict) and d.get("ort") and d.get("ziel"):
                kanten.setdefault((d["ort"], d["ziel"]), self.ordner / "tabellen" / "tueren.toml")
        for (von, nach), pf in sorted(kanten.items()):
            if von in self.eigen_orte and nach in self.eigen_orte and von != nach and (nach, von) not in kanten:
                self.b.h("R11", pf, f"Von '{von}' führt eine Tür nach '{nach}', aber in '{nach}' gibt es keine Tür zurück.", f"Setze in '{nach}' eine Tür mit Ziel '{von}' (Karte oder tueren.toml).")

    # ---- Tabellen ----
    def ort_punkt_ok(self, ort, punkt, datei, wo):
        ort = ort or self.a.home()
        if ort in self.punkte:
            if punkt not in self.punkte[ort]:
                self.b.f("R15", datei, f"{wo}: Den Punkt '{punkt}' gibt es in der Karte '{ort}' nicht.", "Setze in Tiled ein Objekt der Klasse 'Punkt' mit diesem Namen oder ändere den Namen in der Tabelle.", zeile=suche_zeile(datei, punkt))
        elif ort in self.ids.get("orte", set()):
            pl = self.ids.get("punkte-" + ort)
            if pl is not None and punkt not in pl:
                self.b.f("R15", datei, f"{wo}: Den Punkt '{punkt}' gibt es im Ort '{ort}' des Spiels nicht.", f"Die Punkte stehen in spielinhalte\\ids\\punkte-{ort}.txt.", zeile=suche_zeile(datei, punkt))
        elif self.ids.get("orte") is not None or ort not in self.eigen_orte:
            if ort and (self.bekannt("orte", ort) is False):
                self.b.f("R16", datei, f"{wo}: Den Ort '{ort}' gibt es nicht.", "Nimm den Namen einer deiner Karten (ohne .tmx) oder einen Ort des Spiels.", zeile=suche_zeile(datei, ort))

    def tabellen_regeln(self):
        T = self.a.tab
        t = self.ordner / "tabellen"
        tue = T.get("tueren", {}); fig = T.get("figuren", {}); lad = T.get("laeden", {}); wel = T.get("welt", {}); mus = T.get("musik", {}); sto = T.get("story", {})
        for tid, d in tue.items():
            if not isinstance(d, dict):
                continue
            pf = t / "tueren.toml"
            self.ort_punkt_ok(d.get("ort"), d.get("punkt", ""), pf, f"Tür '{tid}'")
            if d.get("ziel") not in self.eigen_orte and self.bekannt("orte", d.get("ziel")) is False:
                self.b.f("R16", pf, f"Tür '{tid}': Das Ziel '{d.get('ziel')}' gibt es nicht.", "", zeile=suche_zeile(pf, str(d.get("ziel"))))
            for k in ("bild_zu", "bild_offen"):
                if d.get(k):
                    self.verweis("sprites", d[k], pf, f"Tür '{tid}' ({k})")
        beschr = {}
        for tid, d in tue.items():
            if isinstance(d, dict) and d.get("bild_zu") and d.get("beschriftung"):
                beschr.setdefault(d.get("ort") or self.a.home(), {})[tid] = d["beschriftung"]
        for ort, bs in beschr.items():
            if len(set(bs.values())) > 1:
                self.b.h("R40", t / "tueren.toml", f"Im Ort '{ort}' haben mehrere Tore eine eigene Beschriftung ({', '.join(bs)}). Das Spiel zeigt für alle Tore des Ortes nur die erste.", "Nimm dieselbe Beschriftung oder lass sie bei den anderen weg.", zeile=suche_zeile(t / "tueren.toml", "beschriftung"))
        for fid in fig.get("ids", []):
            f = fig.get(fid)
            pf = t / "figuren.toml"
            if not isinstance(f, dict):
                self.b.f("R35", pf, f"In 'ids' steht '{fid}', aber es gibt keine Tabelle [{fid}] für diese Figur.", f"Lege mit 'Neu-anlegen' eine Figur an oder streiche '{fid}' aus 'ids'.", zeile=suche_zeile(pf, fid))
                continue
            for r in f.get("plan", []):
                self.ort_punkt_ok(r.get("ort") or f.get("ort"), r.get("punkt", ""), pf, f"Figur '{fid}' (Tagesplan)")
                for wp in r.get("weg", []):
                    self.ort_punkt_ok(r.get("ort") or f.get("ort"), wp, pf, f"Figur '{fid}' (Weg)")
            if f.get("ort"):
                self.ort_punkt_ok(f["ort"], f["plan"][0]["punkt"] if f.get("plan") else "", pf, f"Figur '{fid}'") if f.get("plan") is None else None
            for k in ("geliebt", "gemocht", "ungeliebt"):
                for it in f.get(k, []):
                    self.verweis("gegenstaende", it, pf, f"Figur '{fid}' ({k})")
            for r in f.get("regeln", []):
                self.regel_quests(pf, f"Figur '{fid}' (Regel)", r.get("wenn", {}), r.get("danach", {}))
        for lid, d in lad.items():
            if not isinstance(d, dict):
                continue
            pf = t / "laeden.toml"
            if d.get("punkt"):
                self.ort_punkt_ok(d.get("ort"), d["punkt"], pf, f"Laden '{lid}'")
            if not self.ladenname_bekannt(lid):
                self.b.f("R35", pf, f"Der Laden '{lid}' hat keine Warenliste.", f"Lege in spieldaten\\stores.toml eine Tabelle [{lid}] an.", zeile=suche_zeile(pf, lid))
        if lad.get("standard") and not self.ladenname_bekannt(lad["standard"]):
            self.b.f("R35", t / "laeden.toml", f"Der Standardladen '{lad['standard']}' hat keine Warenliste in spieldaten\\stores.toml.", "", zeile=suche_zeile(t / "laeden.toml", "standard"))
        for wid, d in wel.items():
            if not isinstance(d, dict):
                continue
            pf = t / "welt.toml"
            for i in range(1, int(d.get("anzahl", 0)) + 1):
                self.ort_punkt_ok(d.get("ort"), f"{d.get('punkte', '')}{i}", pf, f"Fundstelle '{wid}'")
            if d.get("objekt") and self.ids.get("objekte") is not None:
                if d["objekt"] not in self.ids["objekte"] and not any(k == d["objekt"] for _, k, _v in self.a.spiel_tabellen("object_prototypes/")):
                    self.b.f("R04", pf, f"Fundstelle '{wid}': Das Objekt '{d['objekt']}' gibt es nicht.", "", zeile=suche_zeile(pf, d["objekt"]))
        self.story_regeln(sto, t / "story.toml")

    def ladenname_bekannt(self, name):
        if any(k == name for _, k, _v in self.a.spiel_tabellen("stores.toml")):
            return True
        g = self.ids.get("laeden")
        return bool(g) and name in g

    def regel_quests(self, pf, wo, wenn, danach):
        for k in ("quest_fertig", "quest_aktiv", "quest_neu"):
            if wenn.get(k):
                self.verweis("quests", wenn[k], pf, wo)
        if isinstance(wenn.get("stufe"), str):
            self.verweis("quests", wenn["stufe"].split(":")[0], pf, wo)
        for q in list(danach.get("starte", [])) + ([danach["weiter"]] if danach.get("weiter") else []):
            self.verweis("quests", q, pf, wo)

    def story_regeln(self, sto, pf):
        if not sto:
            return
        for qf in sto.get("quests_dateien", []):
            if not (self.ordner / "spieldaten" / (qf + ".toml")).exists():
                self.b.f("R35", pf, f"Die Questdatei '{qf}' (quests_dateien) gibt es nicht.", f"Lege spieldaten\\{qf.replace('/', chr(92))}.toml an.", zeile=suche_zeile(pf, qf))
        for sid, d in sto.get("szenen", {}).items():
            if not (self.ordner / "szenen" / f"{sid}.txt").exists() and sid not in {b["name"] for bl in self.a.szenen.values() for b in bl}:
                self.b.f("R25", pf, f"Die Szene '{sid}' hat kein Drehbuch.", f"Schreibe szenen\\{sid}.txt (Vorlage: vorlagen\\szene.txt).", zeile=suche_zeile(pf, sid))
            if d.get("wie") and self.ids.get("szenen") is not None and d["wie"] not in self.ids["szenen"]:
                self.b.f("R04", pf, f"Szene '{sid}': Die Spielszene '{d['wie']}' (wie) gibt es nicht.", "", zeile=suche_zeile(pf, d["wie"]))
            if d.get("ende") and "/" in d["ende"]:
                o, p = d["ende"].split("/", 1)
                self.ort_punkt_ok(o, p, pf, f"Szene '{sid}' (ende)")
            if isinstance(d.get("ausloeser"), dict):
                self.regel_quests(pf, f"Szene '{sid}'", d["ausloeser"], {})
        for kid, d in sto.get("kisten", {}).items():
            self.ort_punkt_ok(d.get("ort"), d.get("punkt", ""), pf, f"Kiste '{kid}'")
            for it in d.get("bedarf", {}):
                self.verweis("gegenstaende", it, pf, f"Kiste '{kid}'")
        for zid, d in sto.get("ziele", {}).items():
            if d.get("art") == "platten":
                for i in (1, 2):
                    self.ort_punkt_ok(d.get("ort"), f"{d.get('punkte', '')}{i}", pf, f"Ziel '{zid}'")
            if d.get("quest"):
                self.verweis("quests", d["quest"], pf, f"Ziel '{zid}'")
        b = sto.get("brett")
        if b:
            if b.get("punkt"):
                self.ort_punkt_ok(b.get("ort"), b["punkt"], pf, "Brett")
            for q in b.get("quests", []):
                self.verweis("quests", q, pf, "Brett")
        for bid, d in sto.get("briefe", {}).items():
            if d.get("startet"):
                self.verweis("quests", d["startet"], pf, f"Brief '{bid}'")
            for g in d.get("gegenstaende", []):
                self.verweis("gegenstaende", g.get("item", ""), pf, f"Brief '{bid}'")
        # Quests ohne Start
        gestartet = set()
        for d in sto.get("briefe", {}).values():
            gestartet.add(d.get("startet"))
        gestartet |= set((sto.get("brett") or {}).get("quests", []))
        for f in self.a.tab.get("figuren", {}).values():
            if isinstance(f, dict):
                for r in f.get("regeln", []):
                    gestartet |= set(r.get("danach", {}).get("starte", []))
        for _, q, v in self.a.spiel_tabellen():
            for rw in v.get("rewards", []) if isinstance(v.get("rewards"), list) else []:
                if isinstance(rw, dict) and rw.get("quest"):
                    gestartet.add(rw["quest"])
        for z in sto.get("ziele", {}).values():
            gestartet.add(z.get("quest"))
        for pfad, q, v in self.a.spiel_tabellen():
            if "stages" in v and q not in gestartet and not self.quest_von_aussen(q):
                self.b.h("R20", self.ordner / "spieldaten" / pfad, f"Die Quest '{q}' wird von nichts gestartet (kein Brief, kein Gespräch, kein Brett, keine andere Quest).",
                         "Trage sie in story.toml bei einem Brief (startet), einer Gesprächsregel (starte) oder dem Brett ein. Zum Ausprobieren ist das nicht nötig.", zeile=suche_zeile(self.ordner / "spieldaten" / pfad, f"[{q}]"))

    def quest_von_aussen(self, q):
        return False

    # ---- Spieldaten (fiddle) ----
    def spieldaten_regeln(self):
        sd = self.ordner / "spieldaten"
        pre = self.a.prefix()
        for pfad, name, v in self.a.spiel_tabellen():
            datei = sd / pfad
            if pfad.startswith("items/"):
                for need in ("name", "icon_sprite"):
                    if need not in v:
                        self.b.f("R24", datei, f"Dem Gegenstand '{name}' fehlt '{need}'.", f"Ergänze die Zeile {need} = ... (Vorlage: vorlagen\\gegenstand.toml).", zeile=suche_zeile(datei, f"[{name}]"))
                if v.get("icon_sprite"):
                    self.verweis("sprites", v["icon_sprite"], datei, f"Gegenstand '{name}' (icon_sprite)")
                if (v.get("restore") == "dish" or "baked_dish" in (v.get("tags") or [])) and not v.get("recipe"):
                    self.b.f("R24", datei, f"Der Gegenstand '{name}' ist ein Gericht (restore = \"dish\"), hat aber kein Rezept (recipe). Das Spiel bricht dann beim Start ab.",
                             "Ergänze das Rezept wie in vorlagen\\gegenstand.toml, oder nimm restore und die Tags eines Gegenstands ohne Rezept.", zeile=suche_zeile(datei, f"[{name}]"))
                for r in v.get("recipe", []):
                    if isinstance(r, dict) and r.get("item"):
                        self.verweis("gegenstaende", r["item"], datei, f"Rezept von '{name}'")
            if "stages" in v:
                st = v["stages"]
                if not isinstance(st, list) or not st:
                    self.b.f("R22", datei, f"Die Quest '{name}' hat keine Stufen (stages).", "Eine Quest braucht mindestens eine Stufe mit objective_description und queries.", zeile=suche_zeile(datei, f"[{name}]"))
                else:
                    for i, s in enumerate(st):
                        if not isinstance(s, dict) or not s.get("objective_description"):
                            self.b.f("R22", datei, f"Stufe {i + 1} der Quest '{name}' hat keine objective_description (den Text im Questbuch).", "", zeile=suche_zeile(datei, f"[{name}]"))
                for k in ("name", "description"):
                    if not v.get(k):
                        self.b.f("R22", datei, f"Der Quest '{name}' fehlt '{k}'.", "", zeile=suche_zeile(datei, f"[{name}]"))
                if pre and not name.startswith(pre):
                    self.b.h("R29", datei, f"Die Quest '{name}' beginnt nicht mit deinem Vorwort '{pre}'. Das kann mit Namen des Spiels oder anderer Erweiterungen kollidieren.", zeile=suche_zeile(datei, f"[{name}]"))
            for rw in v.get("rewards", []) if isinstance(v.get("rewards"), list) else []:
                if isinstance(rw, dict) and rw.get("item"):
                    self.verweis("gegenstaende", rw["item"], datei, f"Belohnung von '{name}'")
            if pfad == "stores.toml":
                for cat in v.get("categories", []):
                    for key in ("constant_stock", "random_stock"):
                        for e in cat.get(key, []):
                            it = e if isinstance(e, str) else e.get("item") or e.get("recipe_scroll")
                            if it:
                                self.verweis("gegenstaende", it, datei, f"Laden '{name}'")
            if pfad.startswith("monsters/"):
                for dr in v.get("drops", []):
                    self.verweis("gegenstaende", dr.get("item", ""), datei, f"Monster '{name}' (drops)")
                for gr in v.get("sprites", {}).values():
                    for sp in gr.values() if isinstance(gr, dict) else [gr]:
                        if isinstance(sp, str):
                            self.verweis("sprites", sp, datei, f"Monster '{name}' (sprites)")
            if pfad.startswith("object_prototypes/"):
                for dr in v.get("drops", []):
                    self.verweis("gegenstaende", dr.get("item", ""), datei, f"Objekt '{name}' (drops)")
        # @bereich:ort/name
        for p in sd.rglob("*.toml") if sd.is_dir() else []:
            text, _ = lies_text(p)
            for m in re.finditer(r'"@bereich:([a-z0-9_]+)/([^"]+)"', text):
                res = self.a.karten.get(m.group(1))
                if not res or m.group(2) not in res[1]["bereiche"]:
                    self.b.f("R33", p, f"Den Auslöser '{m.group(2)}' gibt es in der Karte '{m.group(1)}' nicht.", "Setze in Tiled ein Rechteck der Klasse 'Auslöser' mit diesem Namen.", zeile=suche_zeile(p, m.group(0)))

    # ---- Bilder ----
    def bilder_regeln(self):
        sums = spielbild_summen(self.ordner)
        sprites = self.ids.get("sprites")
        fig = self.a.tab.get("figuren", {})
        for fid in fig.get("ids", []):
            f = fig.get(fid)
            if not isinstance(f, dict) or not f.get("sprite"):
                continue
            sprite, d = f["sprite"], self.ordner / "bilder" / "figuren" / f["sprite"]
            fehlt = []
            teile = [(f"spr_npc_{sprite}_{t}", FIGUR_GROESSEN[t.split("_")[0]]) for t, _, _ in FIGUR_TEILE] + [(f"spr_portrait_{sprite}_neutral", FIGUR_GROESSEN["portrait"])]
            for n, gr in teile:
                p = d / (n + ".png")
                if not p.exists():
                    if not (sprites and n in sprites):       # ein Bild, das das Spiel selbst hat, darf fehlen (Figur benutzt das Spielbild)
                        fehlt.append(n)
                    continue
                try:
                    k = bild.kopf(p.read_bytes())
                except bild.PngFehler as e:
                    self.b.f("R27", p, f"{e}", "Speichere das Bild als PNG.")
                    continue
                if (k["breite"], k["hoehe"]) != gr:
                    self.b.f("R18", p, f"Das Bild ist {k['breite']} x {k['hoehe']} Pixel groß, es muss {gr[0]} x {gr[1]} sein.", "Ändere die Bildgröße im Zeichenprogramm (Leinwandgröße, nicht Skalieren).")
            if fehlt:
                pf = self.ordner / "tabellen" / "figuren.toml"
                if len(fehlt) == len(teile):      # gar keine eigenen Bilder: das Spiel zeigt die Ersatzfigur, das ist gewollt möglich
                    self.b.h("R17", pf, f"Die Figur '{fid}' hat noch keine eigenen Bilder (bilder\\figuren\\{sprite}). Im Spiel steht dafür eine Ersatzfigur.", "Für eigene Bilder: '7-Neu-anlegen' (Art figur) legt Platzhalter an.", zeile=suche_zeile(pf, f"[{fid}]"))
                else:                              # halb fertig: einzelne Bilder fehlen, die Figur würde beim Gehen oder im Porträt aussehen wie ein Fehler
                    self.b.f("R17", pf, f"Der Figur '{fid}' fehlen {len(fehlt)} von {len(teile)} Bildern im Ordner bilder\\figuren\\{sprite}, zum Beispiel {fehlt[0]}.png.", "Lege die fehlenden Bilder an (alle sieben, Größen siehe Kapitel Figuren) oder lösche den Ordner, dann steht eine Ersatzfigur da.", zeile=suche_zeile(pf, f"[{fid}]"))
        bilder = [p for w in ("bilder", "kachelsaetze") for p in sorted((self.ordner / w).rglob("*.png"))] if (self.ordner / "bilder").is_dir() or (self.ordner / "kachelsaetze").is_dir() else []
        for p in bilder:
            b = p.read_bytes()
            try:
                k = bild.kopf(b)
            except bild.PngFehler as e:
                self.b.f("R27", p, str(e), "Speichere das Bild als PNG.")
                continue
            if (k["tiefe"], k["farbtyp"]) != (8, 6):
                self.b.h("R27", p, "Das Bild hat kein RGBA-Format mit 8 Bit. Das Spiel erwartet Bilder mit Transparenz (RGBA).", "Speichere es im Zeichenprogramm als PNG mit Alphakanal.")
            elif "figuren" in p.parts:
                n = bild.halbtransparent(b)
                if n:
                    self.b.h("R27", p, f"{n} Pixel sind halbdurchsichtig. Figuren sind Pixelgrafik: jedes Pixel ganz durchsichtig oder ganz deckend.", "Benutze keinen weichen Pinsel, kein Weichzeichnen und keine Verläufe.")
            if sums is not None and (bild.inhalt_hash(b) in sums or hashlib_sha1(b) in sums):
                self.b.f("R26", p, "Dieses Bild stammt aus dem Spiel (gleicher Bildinhalt wie ein Bild des Spiels, auch wenn es neu gespeichert wurde). Spielbilder gehören nicht in eine Erweiterung, die du weitergibst.",
                         "Verweise stattdessen per Kennung auf das Spielbild oder zeichne ein eigenes.")
        kd = self.ordner / "kachelsaetze"
        for tp in sorted(kd.glob("*.tsx")) if kd.is_dir() else []:
            try:
                bildpfad = tmx.lies_tsx(tp)["image"]
            except tmx.TmxFehler as e:
                self.b.f("R13", tp, str(e), "Öffne den Kachelsatz in Tiled und speichere ihn neu.")
                continue
            if bildpfad is None or kd.resolve() not in bildpfad.parents:
                self.b.f("R13", tp, "Das Bild dieses Kachelsatzes liegt nicht im Ordner kachelsaetze. Dort muss es liegen (neben der .tsx-Datei), sonst wird es nicht geprüft und nicht mitgegeben.", "Verschiebe das Bild in den Ordner kachelsaetze und stelle den Kachelsatz in Tiled neu ein.")
        gi = self.ordner / "bilder" / "gegenstaende"
        for p in sorted(gi.glob("*.png")) if gi.is_dir() else []:
            if p.stem.endswith("_outline"):
                continue
            if not p.stem.startswith("spr_"):
                self.b.f("R39", p, f"Ein eigenes Gegenstandsbild muss mit 'spr_' beginnen, sonst fehlt es im Spiel und das Spiel bricht beim Start ab. Das Bild heißt '{p.stem}'.",
                         f"Benenne die Datei in spr_{p.stem}.png um und trage dasselbe bei icon_sprite ein.")
            elif not (gi / (p.stem + "_outline.png")).exists():
                self.b.h("R39", p, f"Zu '{p.stem}' fehlt '{p.stem}_outline.png' (der Rand um den Gegenstand in der Hand). Das Spiel läuft auch ohne, schreibt aber eine Warnung.", "Speichere eine Kopie mit weißem Umriss als _outline.png.")

    # ---- Texte ----
    def texte_regeln(self):
        pre = self.a.prefix()
        gesamt = self.a.alle_gespraech_namen()
        for n in sorted(fehlende_gespraeche(self.a, gesamt)):
            self.b.h("R19", None, f"Das Gespräch '{n}' fehlt. Es wird mit dem Text '(noch kein Text)' gefüllt, damit du ausprobieren kannst.", f"Schreibe es in gespraeche\\ (Block [gespraech {n}]).")
        for dn, bl in self.a.dialoge.items():
            for b in bl:
                if pre and not b["name"].startswith(pre):
                    self.b.h("R29", self.ordner / "gespraeche" / dn, f"Das Gespräch '{b['name']}' beginnt nicht mit deinem Vorwort '{pre}'.", zeile=b["zeile"])
                for st, _ in b["zeilen"]:
                    if st not in texte_stimmungen():
                        self.b.h("R21", self.ordner / "gespraeche" / dn, f"Die Stimmung '{st}' im Gespräch '{b['name']}' ist nicht erprobt (erprobt: neutral, happy, think). Das Spiel zeigt sonst kein Porträt.", zeile=b["zeile"])
        for dn, bl in list(self.a.dialoge.items()) + list(self.a.szenen.items()):
            for b in bl:
                self.sprecher(self.ordner / ("gespraeche" if dn in self.a.dialoge else "szenen") / dn, b["name"], b["kopf"].get("sprecher"), b["zeile"])
        for tp, d in self.a.dialog_raw.items():
            for k, v in d.items():
                if isinstance(v, dict) and "speaker" in v:
                    self.sprecher(tp, k, v["speaker"], suche_zeile(tp, f"[{k}]"))
        for sn, bl in self.a.szenen.items():
            for b in bl:
                pf = self.ordner / "szenen" / sn
                ort = b["kopf"].get("ort")
                if not ort:
                    self.b.f("R25", pf, f"Die Szene '{b['name']}' hat keine Zeile 'ort: ...'.", zeile=b["zeile"])
                    continue
                if ort not in self.eigen_orte and self.bekannt("orte", ort) is False:
                    self.b.f("R16", pf, f"Die Szene '{b['name']}' spielt im Ort '{ort}'. Den gibt es nicht.", zeile=b["zeile"])
                for fn, bl2, punkt in b["figuren"]:
                    self.ort_punkt_ok(ort, punkt, pf, f"Szene '{b['name']}' (figur {fn})")

    def sprecher(self, datei, name, wer, zeile):
        """Sprecher im Gespräch: nur Figuren des Spiels (die Sprecherliste des Spiels kennt keine eigenen)."""
        if not wer:
            return
        npcs = self.ids.get("figuren")
        if npcs is not None and wer not in npcs:
            self.b.f("R38", datei, f"'{name}': Der Sprecher '{wer}' ist keine Figur des Spiels. Nur Spielfiguren (zum Beispiel adeline) können sprechen, sonst bricht das Spiel ab.",
                     "Nimm eine Figur aus dem Katalog (Seite Figuren) oder lass die Zeile 'sprecher:' weg.", zeile=zeile)
        elif npcs is None and wer != "adeline":
            self.b.h("R38", datei, f"'{name}': Ob '{wer}' eine Figur des Spiels ist, kann ohne die Spielinhalte nicht geprüft werden. Eine erfundene Figur lässt das Spiel abstürzen.", "Doppelklick auf '2-Spielinhalte-holen'.", zeile=zeile)

    def geloeschte_ids(self):
        f = self.ordner / "_bau" / "ids-eingebaut.txt"
        if not f.exists():
            return
        alt = {z.strip() for z in f.read_text(encoding="utf-8").splitlines() if z.strip()}
        fehlen = sorted(alt - self.a.eigene_ids())
        if fehlen and not self.trotzdem:
            self.b.f("R31", f, f"Diese Kennungen waren schon im Spiel eingebaut und fehlen jetzt: {', '.join(fehlen[:6])}{' ...' if len(fehlen) > 6 else ''}. "
                     "Spielstände, in denen sie vorkommen, lassen sich dann wahrscheinlich nicht mehr laden.", "Spiele nach so einem Umbau in einem neuen Teststand. Wenn das gewollt ist: '3-Pruefen' mit dem Zusatz --geloescht-ok aufrufen oder die Datei _bau\\ids-eingebaut.txt löschen.")

    def pfad(self):
        if len(str(self.ordner.resolve())) > MAX_PFAD - 30:
            self.b.h("R30", None, f"Der Pfad des Arbeitsordners ist {len(str(self.ordner.resolve()))} Zeichen lang. Windows verträgt nur etwa 260 Zeichen für den ganzen Pfad, die Spielinhalte sind schon tief verschachtelt.",
                     kurzer_pfad_tipp())


def texte_stimmungen():
    from .texte import STIMMUNGEN_ERPROBT
    return STIMMUNGEN_ERPROBT


def pruefen(ordner, trotzdem_geloescht=False):
    return Pruefer(ordner, trotzdem_geloescht).laufen()
