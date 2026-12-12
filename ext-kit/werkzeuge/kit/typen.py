"""Typ- und Namensprüfung der Tabellen (R36, R37). Der Mod rechnet mit den Werten (Stunden, Zähler, Namen): ein Text, wo eine Zahl hingehört, soll hier
auf Deutsch auffallen und nicht erst im Spiel. Die Schlüssel stammen aus den Tabellen, die der Mod liest (docs/ext-kit/mod/TABELLEN.md)."""
import re

from .common import ID_RE

TEXT, ZAHL, TABELLE, LISTE, JANEIN = "ein Text in Anführungszeichen", "eine Zahl ohne Anführungszeichen", "eine Tabelle { ... }", "eine Liste [ ... ]", "true oder false"
TYP_NAME = {str: "Text", int: "Zahl", float: "Zahl", bool: "true/false", dict: "Tabelle", list: "Liste"}

SCHEMA = {   # Tabelle -> {Schlüssel: erwartete Art}
    "tueren": {"ort": TEXT, "punkt": TEXT, "ziel": TEXT, "richtung": TEXT, "ankunft": TEXT, "bild_zu": TEXT, "bild_offen": TEXT, "text_zu": TEXT, "beschriftung": TEXT,
               "breite": ZAHL, "hoehe": ZAHL, "dx": ZAHL, "dy": ZAHL, "sichtbar": TABELLE, "offen": TABELLE},
    "figuren": {"ort": TEXT, "sprite": TEXT, "name": TEXT, "standard": TEXT, "herzen": JANEIN, "plan": LISTE, "geliebt": LISTE, "gemocht": LISTE, "ungeliebt": LISTE, "regeln": LISTE},
    "plan": {"ab": ZAHL, "punkt": TEXT, "ort": TEXT, "innen": JANEIN, "weg": LISTE},
    "regel": {"wenn": TABELLE, "danach": TABELLE, "gespraech": TEXT},
    "laeden": {"von": ZAHL, "bis": ZAHL, "punkt": TEXT, "ort": TEXT, "abwesend": TEXT},
    "welt": {"art": TEXT, "punkte": TEXT, "anzahl": ZAHL, "ort": TEXT, "objekt": TEXT, "monster": TEXT},
    "musik": {"wenn": TABELLE, "spur": TEXT, "ort": TEXT},
}
ID_GROSS_RE = re.compile(r"^[A-Za-z0-9_]+$")
QN = r"[A-Za-z0-9_]+:\d+"          # "quest:stufe" und "figur:punkte"
BEDINGUNG = {"quest_fertig": TEXT, "quest_aktiv": TEXT, "quest_neu": TEXT, "stufe": QN, "stufe_ok": TEXT, "ein_quest_neu": LISTE, "fakt": TEXT, "kein_fakt": TEXT, "ort": TEXT,
             "von_stunde": ZAHL, "bis_stunde": ZAHL, "herzen": QN, "brett_fehlt": JANEIN}
EINTRAG_NAME = {"laeden": "Laden", "welt": "Fundstelle", "musik": "Musikregel"}


def passt(wert, art):
    if art == ZAHL:
        return isinstance(wert, (int, float)) and not isinstance(wert, bool)
    if art == TEXT:
        return isinstance(wert, str)
    if art == TABELLE:
        return isinstance(wert, dict)
    if art == LISTE:
        return isinstance(wert, list)
    if art == JANEIN:
        return isinstance(wert, bool)
    return isinstance(wert, str) and re.fullmatch(art, wert) is not None


def eintrag(p, datei, wo, d, schema):
    for k, art in schema.items():
        if k in d and not passt(d[k], art):
            p.b.f("R37", datei, f"{wo}: '{k}' muss {art} sein, steht aber als {TYP_NAME.get(type(d[k]), 'etwas anderes')} da.", f"Ändere die Zeile mit '{k} = ...'.", zeile=p.suche(datei, f"{k} ="))


def bedingung(p, datei, wo, c):
    if not isinstance(c, dict):
        return
    for k, v in c.items():
        if k not in BEDINGUNG:
            p.b.f("R37", datei, f"{wo}: Die Bedingung '{k}' kennt das Spiel nicht (sie wäre nie wahr). Erlaubt: {', '.join(BEDINGUNG)}.", zeile=p.suche(datei, k))
        elif not passt(v, BEDINGUNG[k]):
            art = "ein Text der Form quest:zahl (zum Beispiel mein_quest:0)" if BEDINGUNG[k] == QN else BEDINGUNG[k]
            p.b.f("R37", datei, f"{wo}: Bei der Bedingung '{k}' muss {art} stehen.", zeile=p.suche(datei, k))


def kennung(p, datei, wo, wert, was="Der Name", gross=False):
    """Namen, die in Karten, Texte oder Weltfakten übernommen werden: nur a-z, 0-9 und _ (sonst entstehen kaputte Dateien)."""
    if isinstance(wert, str) and wert and not (ID_GROSS_RE if gross else ID_RE).match(wert):
        p.b.f("R36", datei, f"{wo}: {was} '{wert}' enthält ein Zeichen, das nicht erlaubt ist. Erlaubt sind nur Buchstaben ohne Umlaute (nur klein, außer bei Zuständen), Ziffern und _.",
              "Benenne ihn um (in Tiled bzw. in der Datei).", zeile=p.suche(datei, wert))
        return False
    return True


def tabellen(p):
    """Typen aller Kit-Tabellen und Bedingungen. Danach laufen die Verweisregeln auf geprüften Werten."""
    T, t = p.a.tab, p.ordner / "tabellen"
    for tid, d in T.get("tueren", {}).items():
        if isinstance(d, dict):
            eintrag(p, t / "tueren.toml", f"Tür '{tid}'", d, SCHEMA["tueren"])
            for k in ("sichtbar", "offen"):
                bedingung(p, t / "tueren.toml", f"Tür '{tid}' ({k})", d.get(k))
    fig, pf = T.get("figuren", {}), t / "figuren.toml"
    for fid in fig.get("ids", []) if isinstance(fig.get("ids"), list) else []:
        f = fig.get(fid)
        if not isinstance(f, dict):
            continue
        eintrag(p, pf, f"Figur '{fid}'", f, SCHEMA["figuren"])
        for art, schema, name in (("plan", "plan", "Tagesplan"), ("regeln", "regel", "Regel")):
            for r in f.get(art, []) if isinstance(f.get(art), list) else []:
                if not isinstance(r, dict):
                    p.b.f("R37", pf, f"Figur '{fid}': Jeder Eintrag in '{art}' muss eine Tabelle in geschweiften Klammern sein.", zeile=p.suche(pf, f"{art} ="))
                    continue
                eintrag(p, pf, f"Figur '{fid}' ({name})", r, SCHEMA[schema])
                bedingung(p, pf, f"Figur '{fid}' ({name})", r.get("wenn"))
    for tab, name in EINTRAG_NAME.items():
        for k, d in T.get(tab, {}).items():
            if isinstance(d, dict):
                eintrag(p, t / f"{tab}.toml", f"{name} '{k}'", d, SCHEMA[tab])
                bedingung(p, t / f"{tab}.toml", f"{name} '{k}'", d.get("wenn"))
    for sid, d in (T.get("story", {}).get("szenen") or {}).items():
        if isinstance(d, dict):
            bedingung(p, t / "story.toml", f"Szene '{sid}'", d.get("ausloeser"))
    b = T.get("story", {}).get("brett")
    if isinstance(b, dict):
        bedingung(p, t / "story.toml", "Brett", b.get("wenn"))
