"""'Neu anlegen': legt eine neue Figur, einen Gegenstand, eine Quest, einen Ort ... aus einer Vorlage im Arbeitsordner an und trägt sie dort ein, wo sie hingehört.
Alles Neue trägt das Vorwort der Erweiterung. Es wird nie etwas überschrieben: gibt es den Namen schon, bricht das Werkzeug ab."""
import hashlib, re, shutil
from pathlib import Path

from . import bild
from .arbeit import Arbeit
from .common import Abbruch, ID_RE, lies_text, ok, say, schreibe

import tiled_to_mistria as T  # noqa: E402

FARBEN = [(214, 120, 90), (90, 150, 214), (120, 190, 110), (200, 170, 80), (170, 110, 200), (90, 190, 190)]


def figuren_bilder(ordner, sprite, anzeige):
    """Einfache Platzhalter-Bilder (bunte Figur auf durchsichtigem Grund, keine halbdurchsichtigen Pixel) in der richtigen Größe: 7 Dateien."""
    farbe = FARBEN[int(hashlib.sha1(sprite.encode()).hexdigest(), 16) % len(FARBEN)]
    def zeichne(b, h, rahmen):
        feld = [[(0, 0, 0, 0)] * b for _ in range(h)]
        fw = b // rahmen
        for f in range(rahmen):
            x0 = f * fw
            cx = x0 + fw // 2
            kopf_r = max(6, min(fw, h) // 8)
            for y in range(h):
                for x in range(x0, x0 + fw):
                    if (x - cx) ** 2 + (y - h // 4) ** 2 <= kopf_r ** 2:
                        feld[y][x] = (240, 215, 190, 255)
                    elif h // 4 + kopf_r <= y < int(h * 0.85) and abs(x - cx) <= kopf_r + 4:
                        feld[y][x] = farbe + (255,)
        return T.png_bytes(b, h, feld)
    d = Path(ordner) / "bilder" / "figuren" / sprite
    d.mkdir(parents=True, exist_ok=True)
    for art, (b, h, fr) in {"idle": (80, 80, 1), "walk": (320, 80, 4)}.items():
        for rich in ("south", "north", "east"):
            (d / f"spr_npc_{sprite}_{art}_{rich}.png").write_bytes(zeichne(b, h, fr))
    (d / f"spr_portrait_{sprite}_neutral.png").write_bytes(zeichne(592, 180, 2))


def _anhaengen(pfad, text):
    pfad = Path(pfad)
    alt = lies_text(pfad)[0] if pfad.exists() else ""
    schreibe(pfad, alt.rstrip("\n") + ("\n\n" if alt.strip() else "") + text.strip("\n") + "\n")


def _gibt_es(pfad, name):
    return Path(pfad).exists() and re.search(rf"^\s*\[{re.escape(name)}\]", lies_text(pfad)[0], re.M) is not None


def _stunden_gespraeche(pre, fid):
    out = ""
    for stufe, text in (("h0", "Hallo! Ich bin neu hier. (Platzhalter)"), ("h2", "Schön, dich zu sehen! (Platzhalter)"), ("h4", "Du bist ein guter Freund. (Platzhalter)")):
        out += f"[gespraech {pre}{fid}_talk_{stufe}]\nsprecher: adeline\n(neutral) {text}\nAntwort: Wie geht es dir? -> (happy) Gut, danke! (Platzhalter)\nAntwort: Tschüss. -> (neutral) Bis bald. (Platzhalter)\n\n"
    return out


def neu_figur(o, a, fid, pre):
    name = fid
    pf = o / "tabellen" / "figuren.toml"
    if _gibt_es(pf, fid):
        raise Abbruch(f"Die Figur '{fid}' gibt es schon in tabellen\\figuren.toml.")
    text = lies_text(pf)[0] if pf.exists() else "ids = []\n"
    m = re.search(r"^ids\s*=\s*\[(.*?)\]", text, re.M)
    if not m:
        raise Abbruch("In tabellen\\figuren.toml fehlt die Zeile 'ids = [...]'.")
    ids = [x.strip() for x in m.group(1).split(",") if x.strip()] + [f'"{fid}"']
    text = text[:m.start()] + "ids = [" + ", ".join(ids) + "]" + text[m.end():]
    home = a.home()
    block = (f'[{fid}]\nname = "{fid.capitalize()} (Platzhalter)"\nsprite = "{pre}{fid}"\n'
             f'# Tagesplan: ab = Stunde (6 = 6:00), punkt = ein Punkt deiner Karte (Klasse Punkt in Tiled), innen = true: verschwindet im Haus\n'
             f'plan = [{{ ab = 6, punkt = "figur_{fid}_haus", innen = true }}, {{ ab = 9, punkt = "figur_{fid}_platz" }}, {{ ab = 20, punkt = "figur_{fid}_haus", innen = true }}]\n'
             f'geliebt = ["ore_copper"]\ngemocht = ["basic_wood"]\nungeliebt = ["daffodil"]\n')
    schreibe(pf, text.rstrip("\n") + "\n\n" + block)
    figuren_bilder(o, pre + fid, fid)
    gp = o / "gespraeche" / f"{pre}{fid}.txt"
    inhalt = "# Gespräche von " + fid + ". Pro Block ein Gespräch (siehe vorlagen\\gespraech.txt).\n\n" + _stunden_gespraeche(pre, fid)
    schreibe(gp, inhalt)
    ok(f"Figur '{fid}' angelegt: Tabelle, 7 Platzhalter-Bilder (bilder\\figuren\\{pre}{fid}), 3 Gespräche ({gp.name}).")
    say(f"Als Nächstes in Tiled in der Karte '{home}' zwei Punkte setzen: 'figur_{fid}_haus' und 'figur_{fid}_platz' (Klasse Punkt).\n"
        f"Die Geschenk-Antworten ({pre}gift_loved, {pre}gift_liked, {pre}gift_disliked, {pre}gift_neutral) schreibst du einmal für alle Figuren (3-Pruefen nennt, was fehlt).")


def neu_gegenstand(o, a, iid, pre):
    n = pre + iid
    pf = o / "spieldaten" / "items" / pre.rstrip("_") / "items.toml"
    if _gibt_es(pf, n):
        raise Abbruch(f"Den Gegenstand '{n}' gibt es schon.")
    _anhaengen(pf, f'[{n}]\n\tname = "{iid.capitalize()} (Platzhalter)"\n\tdescription = "Eine Beschreibung. (Platzhalter)"\n\ticon_sprite = "spr_ui_item_crystal"   # Bild aus dem Spiel: Kennung im Katalog nachschlagen\n'
               f'\tvalue = {{ bin = 50, store = 150 }}   # bin = Verkaufspreis in der Kiste, store = Preis im Laden\n\tedible = false\n\ttags = ["material"]')
    ok(f"Gegenstand '{n}' angelegt in {pf.relative_to(o)}. Trage ihn in Läden, Belohnungen oder Geschenklisten ein.")


def neu_quest(o, a, qid, pre):
    n = pre + qid
    pf = o / "spieldaten" / pre.rstrip("_") / "quests.toml"
    if _gibt_es(pf, n):
        raise Abbruch(f"Die Quest '{n}' gibt es schon.")
    _anhaengen(pf, f'[{n}]\n\tname = "Meine Quest (Platzhalter)"\n\tnpc_for_icon = "adeline"\n\tdescription = "Worum es geht. (Platzhalter)"\n\trewards = [{{ gold = 100 }}]\n'
               f'\tstages = [\n\t\t{{ objective_description = "Erste Aufgabe. (Platzhalter)", queries = [{{ manual = true }}] }},\n\t\t{{ objective_description = "Zweite Aufgabe. (Platzhalter)", queries = [{{ manual = true }}] }},\n\t]')
    sp = o / "tabellen" / "story.toml"
    datei = f"{pre.rstrip('_')}/quests"
    t = lies_text(sp)[0] if sp.exists() else ""
    if datei not in t:
        m = re.search(r"^quests_dateien\s*=\s*\[(.*?)\]", t, re.M)
        t = (t[:m.start()] + "quests_dateien = [" + (m.group(1).strip() + ", " if m.group(1).strip() else "") + f'"{datei}"]' + t[m.end():]) if m else f'quests_dateien = ["{datei}"]\n\n' + t
        schreibe(sp, t)
    ok(f"Quest '{n}' angelegt (zwei Stufen). Starten kann sie ein Brief, ein Gespräch oder das Brett (siehe vorlagen\\quest.toml). 3-Pruefen sagt dir, wenn nichts sie startet.")


def neu_ort(o, a, oid, pre, innen):
    n = pre + oid
    ziel = o / "karten" / f"{n}.tmx"
    if ziel.exists():
        raise Abbruch(f"Die Karte '{n}' gibt es schon.")
    quelle = o / "vorlagen" / ("vorlage-innen.tmx" if innen else "vorlage-aussen.tmx")
    if not quelle.exists():
        raise Abbruch(f"Die Kartenvorlage {quelle.name} fehlt im Ordner vorlagen.")
    shutil.copyfile(quelle, ziel)
    ok(f"Karte '{n}' angelegt: karten\\{n}.tmx. Doppelklick auf 0-Tiled-oeffnen, dann die Karte öffnen und zeichnen.")
    say("Eine Tür von deiner Hauptkarte hierher: in Tiled ein Objekt der Klasse Tür setzen und als 'ziel' diesen Ort wählen. Den Rückweg setzt du in dieser Karte.")


def neu_gespraech(o, a, gid, pre):
    n = pre + gid
    pf = o / "gespraeche" / f"{n}.txt"
    if pf.exists():
        raise Abbruch(f"Die Datei gespraeche\\{n}.txt gibt es schon.")
    schreibe(pf, f"[gespraech {n}]\nsprecher: adeline\n(neutral) Hallo, ich habe etwas zu sagen. (Platzhalter)\nAntwort: Erzähl mehr. -> (think) Das ist eine lange Geschichte. (Platzhalter)\nAntwort: Später. -> (neutral) Gut, bis später. (Platzhalter)\n")
    ok(f"Gespräch '{n}' angelegt: gespraeche\\{n}.txt")


def neu_szene(o, a, sid, pre):
    n = pre + sid
    pf = o / "szenen" / f"{n}.txt"
    if pf.exists():
        raise Abbruch(f"Die Datei szenen\\{n}.txt gibt es schon.")
    schreibe(pf, f"[szene {n}]\nort: {a.home()}\nfigur: ari rechts szene_{sid}_ari\nkamera: ari\nsprecher: adeline\n(neutral) Eine Szene. (Platzhalter)\n")
    sp = o / "tabellen" / "story.toml"
    _anhaengen(sp, f'[szenen.{n}]\n\twie = "adeline_quest_board"   # Szene des Spiels als Vorlage (Kennung im Katalog, Liste szenen)')
    ok(f"Szene '{n}' angelegt: szenen\\{n}.txt und ein Eintrag in tabellen\\story.toml. Setze in Tiled den Punkt 'szene_{sid}_ari'.")


def neu_brief(o, a, bid, pre):
    n = pre + bid
    sp = o / "tabellen" / "story.toml"
    if _gibt_es(sp, f"briefe.{n}"):
        raise Abbruch(f"Den Brief '{n}' gibt es schon.")
    _anhaengen(sp, f'[briefe.{n}]\n\tvon = "adeline"\n\tbetreff = "Ein Brief (Platzhalter)"\n\ttext = "Lieber [Ari], ... (Platzhalter)"\n'
               f'\t# startet = "meine_quest"   # eine Quest, die der Brief startet\n\t# gegenstaende = [{{ item = "basic_wood", anzahl = 2 }}]\n\t# bedingung = {{ completed_quest = {{ quest = "meine_quest", days_after = 1 }} }}   # wann der Brief kommt; ohne Zeile: sobald die Erweiterung an ist')
    ok(f"Brief '{n}' angelegt in tabellen\\story.toml. Wann er kommt, stellst du mit 'bedingung' ein (vorlagen\\brief.toml).")


TYPEN = {
    "figur": neu_figur, "gegenstand": neu_gegenstand, "quest": neu_quest, "gespraech": neu_gespraech, "szene": neu_szene, "brief": neu_brief,
    "ort-aussen": lambda o, a, i, p: neu_ort(o, a, i, p, False), "ort-innen": lambda o, a, i, p: neu_ort(o, a, i, p, True),
}
BESCHREIBUNG = {"figur": "eine Dorfbewohnerin mit Tagesplan, Geschenken, Platzhalter-Bildern und Gesprächen", "gegenstand": "ein Gegenstand (Name, Preis, Bild)",
                "quest": "eine Quest mit zwei Stufen", "gespraech": "ein Gespräch", "szene": "eine Szene (Drehbuch)", "brief": "ein Brief, der etwas auslösen kann",
                "ort-aussen": "ein neuer Ort draußen (Karte)", "ort-innen": "ein neuer Ort drinnen (Karte)"}


def neu(o, typ, name):
    if not typ or typ not in TYPEN:
        say("Das kann ich neu anlegen:")
        for t, b in BESCHREIBUNG.items():
            say(f"  {t:<12} {b}")
        say("\nAufruf: 7-Neu-anlegen.bat, dann Art und Namen eingeben (nur a-z, 0-9 und _, ohne Vorwort).")
        return 0 if not typ else 1
    if not name or not ID_RE.match(name) or len(name) > 24:
        raise Abbruch("Der Name darf nur aus kleinen Buchstaben a-z, Ziffern und _ bestehen (höchstens 24 Zeichen) und wird mit deinem Vorwort verbunden. Zum Beispiel: baecker")
    a = Arbeit(o)
    pre = a.prefix()
    if not pre:
        raise Abbruch("In erweiterung.toml fehlt das Vorwort (praefix).")
    TYPEN[typ](o, a, name, pre)
    return 0
