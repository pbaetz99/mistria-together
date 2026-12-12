"""Selbsttest des Baukastens. Für jede Prüfregel gibt es ein kaputtes Beispiel, das genau diese Meldung auslösen muss; das gute Beispiel muss grün sein
und gebaut dem Paket der Scheibe 1 entsprechen. Aufruf: python baukasten.py selbsttest [--lab <spielinhalte-Ordner>] [--tiled]
Ohne --lab laufen nur die Tests ohne Spielinhalte; die Kennungsregeln (R04, R15 gegen Spielorte, R26, R34) brauchen geholte Spielinhalte."""
import json, re, shutil, subprocess, sys, tempfile, tomllib
from pathlib import Path

from kit import bauen, bild, common, pruefen, einbau, spiel, tmx
from kit.common import KIT_ROOT, beispiel_pfad, say

BEISPIEL = beispiel_pfad()
ERG = {"ok": 0, "fehl": 0}


def pruefe(name, bedingung, einzel=""):
    ERG["ok" if bedingung else "fehl"] += 1
    say(f"  [{'OK' if bedingung else 'FEHLER'}] {name}" + (f"  ({einzel})" if einzel and not bedingung else ""))


def kopie(tmp, lab=None):
    w = Path(tmp) / "arb"
    shutil.copytree(BEISPIEL, w)
    if lab:
        shutil.copytree(lab, w / "spielinhalte")
    return w


def aendere(w, rel, f):
    p = w / rel
    t = p.read_text(encoding="utf-8")
    n = f(t)
    assert n != t, f"Test-Aufbau: {rel} ließ sich nicht verändern"
    p.write_text(n, encoding="utf-8", newline="\n")


def sub(muster, neu, count=1, flags=re.S):
    return lambda t: re.sub(muster, neu, t, count=count, flags=flags)


def sucht(w, code, fragment, hinweis=False):
    b = pruefen.pruefen(w)
    liste = b.hinweise if hinweis else b.fehler
    return any(m["regel"] == code and fragment in (m["ort"] + " " + m["was"]) for m in liste), b


# Jede Zeile: (Regel, Name, Veränderung, Textstück der Meldung, Hinweis statt Fehler, braucht Spielinhalte)
def fall_liste():
    def anhaengen(rel, text):
        return (rel, lambda t: t + text)
    def datei_ersetzen(rel, data):
        return lambda w: (w / rel).write_bytes(data)
    F = []
    def f(regel, name, edits, frag, hinweis=False, lab=False):
        F.append((regel, name, edits, frag, hinweis, lab))
    f("R01", "Name mit Leerzeichen", [("erweiterung.toml", sub(r'name = "slice1"', 'name = "Mein Dorf"'))], "ist nicht erlaubt")
    for vw in ("s_", "mt_", "mp_", "mt_ext_", "adeline_", "child_0_", "gold_is_", "a_b_", "Mein_dorf_", "mein__dorf_"):
        f("R01", f"Vorwort {vw} ist nicht erlaubt", [("erweiterung.toml", sub(r'praefix = "mt_s1_"', f'praefix = "{vw}"'))], "Vorwort")
    f("R01", "Vorwort ohne Unterstrich", [("erweiterung.toml", sub(r'praefix = "mt_s1_"', 'praefix = "mt_s1"'))], "Vorwort")
    f("R02", "Tabelle mit Syntaxfehler", [("tabellen/figuren.toml", lambda t: t + "\nkaputt = [1, 2\n")], "figuren.toml")
    f("R03", "Doppelte eckige Klammern", [("tabellen/story.toml", lambda t: t + "\n[[x]]\na = 1\n")], "doppelten eckigen Klammern")
    f("R04", "Unbekannter Gegenstand", [("tabellen/figuren.toml", sub(r'geliebt = \["ore_copper"\]', 'geliebt = ["gibt_es_nicht"]'))], "gibt_es_nicht", lab=True)
    f("R05", "Spielinhalte fehlen", [], "Spielinhalte fehlen", hinweis=True)
    f("R06", "Unendliche Karte", [("karten/zz_mt_dorf_laden.tmx", sub(r'infinite="0"', 'infinite="1"'))], "unendlich")
    f("R07", "Lücke im Boden", [("karten/zz_mt_dorf_laden.tmx", sub(r'(<layer id="1" name="Boden".*?<data encoding="csv">\n)207', r"\g<1>0"))], "leere Kacheln")
    f("R08", "Kein Startpunkt", [("karten/zz_mt_dorf_laden.tmx", sub(r'<objectgroup id="21" name="Startpunkt">.*?</objectgroup>', '<objectgroup id="21" name="Startpunkt"></objectgroup>'))], "keinen Startpunkt")
    f("R09", "Kartenname mit Leerzeichen", [("KOPIE", "karten/zz_mt_dorf_laden.tmx", "karten/Mein Laden.tmx")], "nicht erlaubt")
    f("R10", "Tür ohne Ziel", [("karten/zz_mt_dorf_laden.tmx", sub(r'<property name="ziel" value="zz_mt_dorf"/>', '<property name="ziel" value="bitte_waehlen"/>'))], "noch kein Ziel")
    f("R11", "Tür ohne Rückweg", [("karten/zz_mt_dorf_laden.tmx", sub(r'<objectgroup id="20" name="Türen">.*?</objectgroup>', '<objectgroup id="20" name="Türen"></objectgroup>'))], "keine Tür zurück", hinweis=True)
    
    f("R12", "Name doppelt", [("karten/zz_mt_dorf.tmx", sub(r'name="brett"', 'name="platte_1"'))], "mehrfach")
    f("R13", "Kachelsatz fehlt", [("karten/zz_mt_dorf_laden.tmx", sub(r'tile_main_exteriors_spring\.tsx', 'tile_gibt_es_nicht.tsx'))], "Kachelsatz")
    f("R14", "Eine Ebene mit zwei Kachelsätzen", [("karten/zz_mt_dorf_laden.tmx", sub(r'(<layer id="1" name="Boden".*?<data encoding="csv">\n)207', r"\g<1>4097"))], "Ebene")
    f("R15", "Unbekannter Punkt", [("tabellen/figuren.toml", sub(r'punkt = "figur_bau_stand", weg', 'punkt = "gibt_es_nicht", weg'))], "gibt_es_nicht")
    f("R16", "Unbekannter Ort", [("tabellen/tueren.toml", sub(r'ziel = "zz_mt_dorf_laden"', 'ziel = "nirgendwo"'))], "nirgendwo", lab=True)
    f("R18", "Figurenbild falsch groß", [], "es muss 80 x 80 sein")  # wird unten besonders aufgebaut
    f("R19", "Gespräch fehlt", [("DEL", "gespraeche/mt_s1_figuren.txt")], "fehlt", hinweis=True)
    f("R20", "Quest ohne Start", [("spieldaten/mt_s1/quests.toml", lambda t: t + '\n[mt_s1_waise]\n\tname = "Placeholder"\n\tdescription = "x"\n\tstages = [ { objective_description = "x", queries = [{ manual = true }] } ]\n')], "wird von nichts gestartet", hinweis=True)
    f("R21", "Gespräch mit Tippfehler", [("gespraeche/mt_s1_dorf.txt", lambda t: t.replace("(neutral)", "(neutral", 1))], "Zeile")
    f("R22", "Quest ohne Stufen", [("spieldaten/mt_s1/quests.toml", lambda t: t + '\n[mt_s1_leer]\n\tname = "x"\n\tdescription = "x"\n\tstages = []\n')], "keine Stufen")
    f("R24", "Gegenstand ohne Icon", [("spieldaten/items/zz_mt/items.toml", sub(r'\ticon_sprite = "spr_ui_item_crystal"\n', ''))], "icon_sprite")
    f("R25", "Szene ohne Ort", [("szenen/mt_s1_repair.txt", sub(r"ort: zz_mt_dorf\n", ""))], "ort", )
    f("R26", "Spielbild im Paket", [], "stammt aus dem Spiel", lab=True)
    f("R27", "Halbdurchsichtige Pixel", [], "halbdurchsichtig", hinweis=True)
    f("R28", "Datei nicht UTF-8", [("RAW", "gespraeche/mt_s1_dorf.txt")], "UTF-8", hinweis=True)
    f("R29", "Name ohne Vorwort", [("tabellen/story.toml", lambda t: t)], "", hinweis=True)   # unten ersetzt
    f("R30", "Zu langer Pfad", [], "Zeichen lang", hinweis=True)
    f("R31", "Kennung war eingebaut", [("NEU", "_bau/ids-eingebaut.txt", "slice1_alt\nbau\n")], "slice1_alt")
    f("R32", "Zustand ohne Fakt", [("karten/zz_mt_dorf.tmx", sub(r'<property name="fakt" value="mt_s1_road_fixed"/>', '<property name="fakt" value=""/>'))], "keinen Fakt")
    f("R33", "Unbekannter Auslöser", [("spieldaten/mt_s1/dorf.toml", lambda t: t + '\n[mt_s1_x]\n\tname = "x"\n\tdescription = "x"\n\tstages = [ { objective_description = "x", queries = [{ cutscene = "a", location = "zz_mt_dorf", area = "@bereich:zz_mt_dorf/gibt_es_nicht" }] } ]\n')], "gibt_es_nicht")
    f("R34", "Gegenstand schon im Spiel", [("spieldaten/items/zz_mt/items.toml", sub(r"\[zz_mt_kristall\]", "[basic_wood]"))], "gibt es schon im Spiel", lab=True)
    f("R17", "Figur mit halb fehlenden Bildern", [("DELBILD", "bilder/figuren/mt_bau/spr_npc_mt_bau_walk_east.png")], "fehlen 1 von 7")
    f("R24", "Gericht ohne Rezept", [("spieldaten/items/zz_mt/items.toml", sub(r'(\[zz_mt_brot\].*?)\trecipe = \[.*?\n\t\]\n', r"\1"))], "kein Rezept")
    f("R36", "Punktname mit &", [("karten/zz_mt_dorf.tmx", sub(r'name="brett"', 'name="b&amp;rett"'))], "nicht erlaubt")
    f("R36", "Zustand mit Umlaut", [("karten/zz_mt_dorf.tmx", sub(r'<object id="40" name="Road"', '<object id="40" name="Brücke"'))], "Zustands")
    f("R25", "Fakt in der Szene mit Sonderzeichen", [("szenen/mt_s1_repair.txt", lambda t: t.rstrip("\n") + '\nfakt: weg"); calc(\n')], "nicht erlaubt")
    f("R37", "Stunde als Text", [("tabellen/laeden.toml", sub(r"von = 8\b", 'von = "8"'))], "muss eine Zahl")
    f("R37", "Gesprächsregel keine Tabelle", [("tabellen/figuren.toml", sub(r'\{ wenn = \{ fakt = "mt_s1_road_fixed" \}, gespraech = "mt_s1_foreman_idle" \}', "7"))], "geschweiften")
    f("R37", "Unbekannte Bedingung", [("tabellen/musik.toml", sub(r'wenn = \{ fakt = ', 'wenn = { faktum = '))], "kennt das Spiel nicht")
    f("R38", "Sprecher erfunden", [("gespraeche/mt_s1_dorf.txt", sub(r"sprecher: adeline", "sprecher: baeckerin"))], "keine Figur des Spiels", lab=True)
    f("R38", "Sprecher ohne Spielinhalte", [("gespraeche/mt_s1_dorf.txt", sub(r"sprecher: adeline", "sprecher: baeckerin"))], "nicht geprüft werden", hinweis=True)
    f("R39", "Gegenstandsbild ohne spr_", [("NEUBILD", "bilder/gegenstaende/mein_apfel.png")], "mit 'spr_' beginnen")
    f("R34", "Laden des Spiels überschrieben", [("spieldaten/stores.toml", lambda t: t + '\n[balor]\n\tname = "x"\n')], "gibt es schon im Spiel", lab=True)
    f("R34", "Datei des Mods in spieldaten", [("NEU", "spieldaten/mt_locale/eng.toml", '[x]\na = "b"\n')], "gehört dem Mod")
    f("R26", "Spielbild neu gespeichert als Kachelsatz", [("KACHEL_NEUSPEICHERN",)], "Bild des Spiels", lab=True)
    f("R13", "Bild des Kachelsatzes außerhalb", [("karten/zz_mt_dorf.tmx", lambda t: t), ("KACHEL_AUSSEN",)], "nicht im Ordner")
    f("R35", "Figur ohne Tabelle", [("tabellen/figuren.toml", sub(r'ids = \["bau",', 'ids = ["geist", "bau",'))], "geist")
    return F


def laufen(a):
    import os
    lab = Path(a.lab).resolve() if getattr(a, "lab", None) else None
    if lab and not (lab / "ids" / "items.txt").exists():
        say(f"Der Ordner {lab} enthält keine geholten Spielinhalte (ids/items.txt fehlt).")
        return 2
    tmp0 = Path(tempfile.mkdtemp(prefix="kit-selbsttest-"))
    try:
        say("1. Gutes Beispiel")
        w = kopie(tmp0 / "gut", lab) if (tmp0 / "gut").mkdir() is None else None
        b = pruefen.pruefen(w)
        erlaubt = {"R05", "R17", "R30"} if not lab else {"R17", "R30"}
        pruefe("Beispiel besteht die Prüfung", not b.fehler, b.text(3))
        pruefe("Beispiel hat keine unerwarteten Hinweise", all(m["regel"] in erlaubt for m in b.hinweise), b.text(3))
        r = bauen.bauen(w)
        pruefe("Beispiel lässt sich bauen", r["dateien"] > 50, str(r["dateien"]))
        gleich = vergleiche_mit_scheibe1(r["paket"])
        pruefe("Gebautes Paket entspricht dem Paket der Scheibe 1 (Tabellen, Karten, Gespräche)", not gleich, "; ".join(gleich[:3]))
        pruefe("Gebautes Paket enthält nur erlaubte Dateien", not einbau.paket_erlaubt(r["paket"]), "; ".join(einbau.paket_erlaubt(r["paket"])[:2]))
        kopf = tomllib.loads((r["paket"] / "fiddle/mt_ext/paket.toml").read_text(encoding="utf-8"))
        pruefe("paket.toml trägt die Prüfsumme des ganzen Pakets (Mod hängt sie an die Erweiterungs-Kennung)", kopf.get("kennung") == r["pruefsumme"] and bauen.pruefsumme(r["paket"]) == r["pruefsumme"], str(kopf))
        r2 = bauen.bauen(w)
        pruefe("Zweimal bauen gibt dieselbe Kennung und Fassung", (r["pruefsumme"], r["fassung"]) == (r2["pruefsumme"], r2["fassung"]))
        aendere(w, "tabellen/figuren.toml", sub(r'name = "Grocer"', 'name = "Grocer2"'))
        pruefe("Geänderter Inhalt gibt eine andere Kennung und die nächste Fassung", (lambda x: x["pruefsumme"] != r["pruefsumme"] and x["fassung"] == r["fassung"] + 1)(bauen.bauen(w)))
        say("\n1b. Kartenvorlagen (von Tiled gespeichert, mit Objektvorlagen)")
        for vn, erwartet in (("vorlage-aussen", set()), ("vorlage-innen", {"R10"})):
            v = tmp0 / f"v-{vn}"
            v.mkdir()
            wv = kopie(v, lab)
            shutil.copyfile(wv / "vorlagen" / f"{vn}.tmx", wv / "karten" / "mein_ort.tmx")
            bv = pruefen.pruefen(wv)
            pruefe(f"{vn}: als neue Karte kopiert gibt es nur die erwartete Meldung {sorted(erwartet) or 'keine'}", {m["regel"] for m in bv.fehler} == erwartet, bv.text(3))
        say("\n1c. 'Neu anlegen' (jede Art, dann Punkte setzen, dann bauen)")
        from kit import vorlagen
        v = tmp0 / "neu"
        v.mkdir()
        wn = kopie(v, lab)
        for typ, nm in (("figur", "probe"), ("gegenstand", "probe"), ("quest", "probe"), ("gespraech", "dialog"), ("szene", "szene"), ("brief", "post"), ("ort-aussen", "wiese"), ("ort-innen", "haus")):
            vorlagen.neu(wn, typ, nm)
        bn = pruefen.pruefen(wn)
        pruefe("Nach 'neu figur' fehlen genau die beiden Punkte in der Karte", {m["regel"] for m in bn.fehler} == {"R10", "R15"}, bn.text(6))
        aendere(wn, "karten/zz_mt_dorf.tmx", lambda s: s.replace('<objectgroup id="22" name="Punkte">', '<objectgroup id="22" name="Punkte">\n  <object id="901" name="figur_probe_haus" type="Punkt" x="100" y="100"><point/></object>\n  <object id="902" name="figur_probe_platz" type="Punkt" x="120" y="100"><point/></object>\n  <object id="903" name="szene_szene_ari" type="Punkt" x="140" y="100"><point/></object>', 1))
        bn = pruefen.pruefen(wn)
        erwartet = {"R10"}   # die neue Innenkarte hat eine Tür ohne Ziel
        pruefe("Mit gesetzten Punkten bleibt nur die Tür der neuen Innenkarte offen", {m["regel"] for m in bn.fehler} <= erwartet, bn.text(6))
        say("\n1d. Sicherung beim Bauen")
        sicherung_test(tmp0)
        anonym_test()
        praefix_regel_test()
        say("\n2. Je Regel ein kaputtes Beispiel")
        n = 0
        for regel, name, edits, frag, hinweis, braucht_lab in fall_liste():
            if braucht_lab and not lab:
                say(f"  [UEBERSPRUNGEN] {regel} {name} (braucht --lab)")
                continue
            d = tmp0 / f"f{n}"
            d.mkdir()
            n += 1
            w = kopie(d, lab if regel != "R05" and "ohne Spielinhalte" not in name else None)
            try:
                try:
                    w = bau_fall(w, regel, name, edits) or w
                except AssertionError as e:
                    pruefe(f"{regel} {name}", False, str(e))
                    continue
                ok_, b = sucht(w, regel, frag, hinweis)
                pruefe(f"{regel} {name} -> {frag!r}", ok_, b.text(3) or "keine Meldung")
            finally:
                shutil.rmtree(d, ignore_errors=True)      # jede Kopie der Spielinhalte ist bis 300 MB: nicht alle zugleich im Speicher des Rechners halten
        say("\n3. Einbau, Zurückstellen und Schutz (mit Ersatz-MOMI, ohne Spiel)")
        einbau_tests(tmp0)
        kennung_tests(tmp0)
        say("\n3a. Spielinhalte holen: nichts Fremdes überschreiben (Ersatzspiel mit winzigem Archiv)")
        holen_tests(tmp0)
        say("\n3b. Windows-Starter (statische Prüfung, ohne Windows)")
        starter_pruefen(); anleitung_pruefen()
        if getattr(a, "tiled", False):
            say("\n4. Gegenprobe mit Tiled")
            tiled_test(tmp0, lab)
        say(f"\nErgebnis: {ERG['ok']} bestanden, {ERG['fehl']} fehlgeschlagen.")
        return 1 if ERG["fehl"] else 0
    finally:
        shutil.rmtree(tmp0, ignore_errors=True)


def bau_fall(w, regel, name, edits):
    if name == "Spielbild neu gespeichert als Kachelsatz":
        import tiled_to_mistria as T
        png = next(q for q in (w / "spielinhalte" / "animations").rglob("spr_ui_item_*.png") if (bild.kopf(q.read_bytes())["tiefe"], bild.kopf(q.read_bytes())["farbtyp"]) == (8, 6))
        zeilen = bild.pixel_rgba(png.read_bytes())
        k = bild.kopf(png.read_bytes())
        neu = T.png_bytes(k["breite"], k["hoehe"], [[tuple(z[i:i + 4]) for i in range(0, len(z), 4)] for z in zeilen])
        assert neu != png.read_bytes()
        (w / "kachelsaetze" / "sperre.png").write_bytes(neu)
        return
    if name == "Bild des Kachelsatzes außerhalb":
        (w / "bilder").mkdir(exist_ok=True)
        shutil.copyfile(w / "kachelsaetze" / "sperre.png", w / "bilder" / "sperre.png")
        aendere(w, "kachelsaetze/sperre.tsx", lambda t: t.replace('source="sperre.png"', 'source="../bilder/sperre.png"'))
        return
    if regel == "R17" and edits and edits[0][0] == "DELBILD":
        (w / edits[0][1]).unlink()
        return
    if name == "Gegenstandsbild ohne spr_":
        (w / "bilder" / "gegenstaende").mkdir(parents=True, exist_ok=True)
        (w / "bilder" / "gegenstaende" / "mein_apfel.png").write_bytes(bild_png(18, 18))
        return
    if regel == "R26":
        lab = w / "spielinhalte" / "animations"
        png = next(p for p in lab.rglob("spr_ui_item_*.png"))
        (w / "bilder" / "gegenstaende").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(png, w / "bilder" / "gegenstaende" / "mt_s1_x.png")
        return
    if regel == "R27":
        (w / "bilder/figuren/mt_bau/spr_npc_mt_bau_idle_south.png").write_bytes(bild_png(80, 80, alpha=128))
        return
    if regel == "R30":
        tief = w.parent / ("sehr-lang-" * 6) / "arb"
        tief.parent.mkdir(); shutil.move(str(w), str(tief))
        return tief
    if regel == "R18":
        (w / "bilder/figuren/mt_bau/spr_npc_mt_bau_idle_south.png").write_bytes(
            bild_png(16, 16))
        return
    if regel == "R29":
        aendere(w, "gespraeche/mt_s1_dorf.txt", lambda t: t.replace("[gespraech mt_s1_", "[gespraech fremd_", 1))
        return
    if regel == "R26":
        return
    for e in edits:
        if e[0] == "DEL":
            (w / e[1]).unlink()
        elif e[0] == "RAW":
            p = w / e[1]
            p.write_bytes(p.read_text(encoding="utf-8").replace("Placeholder", "Platzhalter-ä").encode("cp1252"))
        elif e[0] == "KOPIE":
            shutil.copyfile(w / e[1], w / e[2])
        elif e[0] == "NEU":
            (w / e[1]).parent.mkdir(parents=True, exist_ok=True)
            (w / e[1]).write_text(e[2], encoding="utf-8")
        else:
            aendere(w, e[0], e[1])


def bild_png(w, h, alpha=255):
    import tiled_to_mistria as T
    return T.png_bytes(w, h, [[(10, 20, 30, alpha)] * w for _ in range(h)])


def vergleiche_mit_scheibe1(paket):
    """Unterschiede zum Paket der Scheibe 1 (mod-ext/ im Repo), ohne die erwartbaren (erzeugte Kennungen, Kopfzeilen, BAUKASTEN.txt)."""
    ref = KIT_ROOT.parent / "mod-ext"
    if not ref.exists():
        return []
    out = []
    for p in sorted(ref.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(ref)
        q = Path(paket) / rel
        if not q.exists():
            out.append(f"fehlt: {rel}")
            continue
        if rel.name in ("manifest.json", "paket.toml") or rel.name.endswith(".meta.toml") and rel.parts[0] == "mist_scripts":
            continue
        if rel.suffix == ".toml" and (rel.parts[0] in ("t2",)):
            if tomllib.loads(p.read_text(encoding="utf-8")) != tomllib.loads(q.read_text(encoding="utf-8")):
                out.append(f"anders: {rel}")
        elif rel.suffix == ".png":
            if bild.inhalt_hash(p.read_bytes()) != bild.inhalt_hash(q.read_bytes()):
                out.append(f"Bild anders: {rel}")
        elif p.read_bytes().replace(b"\r\n", b"\n") != q.read_bytes().replace(b"\r\n", b"\n"):
            if rel.suffix == ".toml" and rel.parts[:2] == ("fiddle", "mt_ext"):
                if tomllib.loads(p.read_text(encoding="utf-8")) == tomllib.loads(q.read_text(encoding="utf-8")):
                    continue
            out.append(f"anders: {rel}")
    for q in Path(paket).rglob("*"):
        if q.is_file() and not (ref / q.relative_to(paket)).exists() and q.name != "BAUKASTEN.txt":
            out.append(f"neu: {q.relative_to(paket)}")
    return out


def png_mit_text(b, text):
    """Dasselbe PNG mit einem tEXt-Block vor IEND."""
    import struct, zlib
    chunk = struct.pack(">I", len(text)) + b"tEXt" + text + struct.pack(">I", zlib.crc32(b"tEXt" + text))
    return b[:-12] + chunk + b[-12:]


def png_mit_kopf(w, h):
    """Ein PNG mit diesen Maßen im Kopf (die Bilddaten sind winzig und gehören nicht dazu: so sieht eine PNG-Bombe aus)."""
    import struct, zlib
    def block(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return bild.SIG + block(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + block(b"IDAT", zlib.compress(b"\0")) + block(b"IEND", b"")


def einbau_tests(tmp0):
    import os
    base = tmp0 / "spiel"
    spielordner, mods, appdir = base / "Fields of Mistria", base / "mods", base / "app"
    for d in (spielordner, mods / "Multiplayer", appdir):
        d.mkdir(parents=True)
    (spielordner / "Maybe.toml").write_text("x\n")
    (mods / "Multiplayer" / "manifest.json").write_text(json.dumps({"version": "9.9.9"}))
    momi = base / "momi.py"
    momi.write_text("import os,sys,pathlib\nm=pathlib.Path(os.environ['TMOD'])\nok=(m/'MistriaTogetherExt'/'fiddle'/'FEHLER.toml').exists()==False\n"
                    f"print('Guessed Location: {spielordner}')\nprint('compile gate: OK' if ok else 'compile gate: FAILED')\nprint('1 mod(s) installed, 0 skipped' if ok else '0 mod(s) installed, 1 skipped')\n")
    sh = base / "momi"
    sh.write_text(f"#!/bin/sh\nexec {sys.executable} {momi}\n")
    sh.chmod(0o755)
    os.environ.update({"TMOD": str(mods), "HOME": str(base / "home"), "MISTRIA_MODS": str(mods), "MISTRIA_GAME": str(spielordner), "MISTRIA_MOMI": str(sh)})
    (base / "home").mkdir()
    saves = Path(os.environ["HOME"]) / ".local/share/FieldsOfMistria/saves"
    saves.mkdir(parents=True)
    (saves / "stand1.json").write_text("{}")
    w = kopie(base / "x") if (base / "x").mkdir() is None else None

    import types
    A = types.SimpleNamespace(spiel=str(spielordner), mods=str(mods), momi=str(sh), ohne_start=True, paket=None)
    # Live-Stand 5.5.2: der Baukasten braucht 5.5.3 und sagt es klar (Einrichten und Einbau)
    mf = mods / "Multiplayer" / "manifest.json"
    mf.write_text(json.dumps({"version": "5.5.2"}))
    import io, contextlib
    puffer = io.StringIO()
    with contextlib.redirect_stdout(puffer):
        einbau.einrichten(A, w)
    pruefe("Einrichten auf Mistria Together 5.5.2: [FEHLT] mit 'braucht Mistria Together 5.5.3'", "[FEHLT]" in puffer.getvalue() and "braucht Mistria Together 5.5.3" in puffer.getvalue(), puffer.getvalue()[-200:])
    try:
        einbau.ausprobieren(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Ausprobieren auf Mistria Together 5.5.2 bricht ab, nichts wird eingebaut", "5.5.3" in text and not (mods / "MistriaTogetherExt").exists(), text[:150])
    mf.write_text(json.dumps({"version": "9.9.9"}))
    gut = einbau.ausprobieren(A, w)
    pruefe("Ausprobieren baut ein (Ersatz-MOMI meldet Erfolg)", gut == 0 and (mods / "MistriaTogetherExt" / "manifest.json").exists())
    sich = list((Path(os.environ["HOME"]) / ".local/share/MistriaMultiplayer/backups").glob("saves-*")) if (Path(os.environ["HOME"]) / ".local/share/MistriaMultiplayer/backups").exists() else []
    pruefe("Spielstände wurden vor dem Einbau gesichert", bool(sich) and (sich[0] / "stand1.json").exists())
    vorher = (mods / "MistriaTogetherExt" / "BAUKASTEN.txt").read_text()
    # Fehlschlag: MOMI meldet einen Fehler, wenn FEHLER im Mod liegt -> alter Stand muss zurück
    aendere(w, "tabellen/figuren.toml", sub(r'name = "Grocer"', 'name = "Grocer3"'))
    import kit.bauen as B
    orig = B.bauen
    def mit_fehler(*a, **k):
        r = orig(*a, **k)
        (r["paket"] / "fiddle" / "FEHLER.toml").write_text("x")
        return r
    EXT = "MistriaTogetherExt"
    einbau.bauen.bauen = mit_fehler
    try:
        try:
            einbau.ausprobieren(A, w)
            fehl = False
        except Exception as e:
            fehl = "nicht geklappt" in str(e)
            if not fehl:
                say(f"    Unerwartet: {e}")
    finally:
        einbau.bauen.bauen = orig
    nachher = (mods / "MistriaTogetherExt" / "BAUKASTEN.txt").read_text() if (mods / "MistriaTogetherExt").exists() else ""
    pruefe("Fehlschlag von MOMI: Meldung auf Deutsch, alter Stand ist zurückgestellt", fehl and nachher == vorher)
    pruefe("Nach dem Fehlschlag liegt nichts Fremdes in mods (MOMI würde es mitbauen)", sorted(p.name for p in mods.iterdir()) == ["MistriaTogetherExt", "Multiplayer"], str(sorted(p.name for p in mods.iterdir())))
    # Weitergeben und Einbau beim Partner
    A.paket = None
    try:
        einbau.weitergeben(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Weitergeben ohne geholte Spielinhalte bricht ab (sonst ließe sich ein Spielbild nicht ausschließen)", "Spielinhalte geholt" in text, text[:150])
    (w / "spielinhalte" / "ids").mkdir(parents=True)
    sums = w / "spielinhalte" / "ids" / "pruefsummen.txt"
    sums.write_text("0" * 40 + "\t" + "1" * 40 + "\tanimations/x.png\n")
    # ein Bild des Paketes steht in der Spielliste (zum Beispiel als neu gespeicherte Kopie): Abbruch, nichts wird gepackt
    pk = bauen.bauen(w)["paket"]
    png = next(pk.rglob("*.png"))
    sums.write_text("0" * 40 + "\t" + bild.inhalt_hash(png.read_bytes()) + "\tanimations/x.png\n")
    try:
        einbau.weitergeben(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Weitergeben bricht ab, wenn ein Bild des Pakets dem Inhalt nach ein Spielbild ist", "aus dem Spiel stammen" in text and not (w / "_weitergabe").exists(), text[:150])
    sums.write_text("0" * 40 + "\t" + "1" * 40 + "\tanimations/x.png\n")
    quell_png = next((w / "bilder").rglob("*.png"))                       # ein Bild mit Angaben des Autors (Text, Pfad), wie Zeichenprogramme sie schreiben
    quell_png.write_bytes(png_mit_text(quell_png.read_bytes(), b"Author\0Anna /home/anna/bilder/x.xcf"))
    einbau.weitergeben(A, w)
    z = next((w / "_weitergabe").glob("*.zip"))
    import zipfile
    namen = zipfile.ZipFile(z).namelist()
    with zipfile.ZipFile(z) as zz:
        pngs = [zz.read(n) for n in namen if n.endswith(".png")]
        pruefe("Weitergabe: Bilder tragen nur IHDR, PLTE, tRNS, IDAT, IEND (keine Angaben des Autors)", bool(pngs) and all({t for t, _ in bild.chunks(b)} <= {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"} for b in pngs) and not any(b"Anna" in b for b in pngs))
        pruefe("Weitergabe: feste Zeitstempel in der .zip (keine Änderungszeit des Autors)", {i.date_time for i in zz.infolist()} == {(2020, 1, 1, 0, 0, 0)}, str({i.date_time for i in zz.infolist()}))
    pruefe("Weitergabe ist eine einzige .zip mit Paket, Prüfsummen und Hinweisen", any(n.endswith("SHA256SUMS.txt") for n in namen) and any(n.endswith("ERWEITERUNG.json") for n in namen))
    pruefe("Weitergabe enthält nichts Ausführbares (keine .bat/.ps1/.sh/.exe/.cmd, kein gml)", not any(n.lower().endswith((".bat", ".ps1", ".sh", ".exe", ".cmd", ".dll", ".gml", ".py")) for n in namen), str([n for n in namen if "/" not in n.split("/", 1)[1]]))
    pruefe("Weitergabe: nur paket/, ERWEITERUNG.json, SHA256SUMS.txt, LIES-MICH.txt", all(n.split("/", 1)[1] in ("ERWEITERUNG.json", "SHA256SUMS.txt", "LIES-MICH.txt") or n.split("/", 1)[1].startswith("paket/MistriaTogetherExt/") for n in namen))
    shutil.rmtree(mods / "MistriaTogetherExt")
    A.paket = str(z)
    pruefe("Einbau beim Partner aus der .zip klappt", einbau.einbauen(A, w) == 0 and (mods / "MistriaTogetherExt" / "manifest.json").exists())
    # MOMI-Fehler beim Einbau eines Pakets: alter Stand kommt zurück
    import hashlib
    def paket_mit(zname, aendere_fn):
        out = Path(tmp0) / zname
        with zipfile.ZipFile(z) as zin, zipfile.ZipFile(out, "w") as zout:
            aendere_fn(zin, zout)
        return str(out)
    def lehnt_ab(zname, fn, erwartet, titel, vorbedingung=None):
        A.paket = paket_mit(zname, fn)
        vor = sorted(p.name for p in mods.iterdir())
        try:
            einbau.einbauen(A, w); text = ""
        except Exception as e:
            text = str(e)
        pruefe(titel, erwartet in text and sorted(p.name for p in mods.iterdir()) == vor, text[:200])
    wurzel_n = namen[0].split("/")[0]
    def zip_kopie(zin, zout, extra=()):
        for n in zin.namelist():
            zout.writestr(n, zin.read(n))
        for n, d in extra:
            zout.writestr(n, d)
    def summen_neu(eintr):
        """Rechnet Paket-Prüfsumme und Kennung nach einer Änderung neu (wie der Baukasten des Absenders): so geht nur noch die Paketprüfung des Einbaus dazwischen."""
        d = Path(tmp0) / "summe-tmp"
        shutil.rmtree(d, ignore_errors=True)
        for n, data in eintr.items():
            rel = n.split("/", 1)[1]
            if rel.startswith("paket/MistriaTogetherExt/"):
                (d / rel[len("paket/MistriaTogetherExt/"):]).parent.mkdir(parents=True, exist_ok=True)
                (d / rel[len("paket/MistriaTogetherExt/"):]).write_bytes(data)
        summe = bauen.pruefsumme(d)
        pt = f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml"
        if pt in eintr:
            eintr[pt] = re.sub(rb'(?m)^kennung = "[0-9a-f]{12}"', b'kennung = "' + summe.encode() + b'"', eintr[pt])
        ej = f"{wurzel_n}/ERWEITERUNG.json"
        try:
            j = json.loads(eintr[ej])
        except ValueError:
            return
        if isinstance(j, dict) and isinstance(j.get("pruefsumme"), str) and re.fullmatch(r"[0-9a-f]{12}", j["pruefsumme"]):
            eintr[ej] = json.dumps({**j, "pruefsumme": summe}).encode()
    def zip_neu(zname, aendern, summe_neu=True):
        """Wie z, aber Einträge verändert (dict Name -> Bytes) und SHA256SUMS.txt neu gerechnet: so geht nur noch die Paketprüfung des Einbaus dazwischen."""
        out = Path(tmp0) / zname
        with zipfile.ZipFile(z) as zin:
            eintr = {n: zin.read(n) for n in zin.namelist()}
        aendern(eintr)
        if summe_neu:
            summen_neu(eintr)
        eintr[f"{wurzel_n}/SHA256SUMS.txt"] = ("\n".join(sorted(f"{hashlib.sha256(d).hexdigest()}  {n.split('/', 1)[1]}" for n, d in eintr.items() if n.split("/", 1)[1].startswith("paket/"))) + "\n").encode()
        with zipfile.ZipFile(out, "w") as zout:
            for n, d in eintr.items():
                zout.writestr(n, d)
        return str(out)
    def ablehnen(titel, zname, aendern, erwartet, summe_neu=True):
        A.paket = zip_neu(zname, aendern, summe_neu)
        vor = sorted(p.name for p in mods.iterdir())
        try:
            einbau.einbauen(A, w); text = ""
        except Exception as e:
            text = str(e)
        pruefe(titel, erwartet in text and "unerwartet" not in text and sorted(p.name for p in mods.iterdir()) == vor, text[:200])
    for vw in (b"s", b"s_", b"mt_", b"mt_ext_", b"adeline_", b"child_0_", b"mein__dorf_"):
        ablehnen(f"praefix = {vw.decode()} wird beim Einbau abgelehnt", "p-" + vw.decode() + ".zip", lambda e, vw=vw: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml", e[f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml"].replace(b'praefix = "mt_s1_"', b'praefix = "' + vw + b'"')), "Vorwort")
    ablehnen("ERWEITERUNG.json als Liste wird mit deutscher Meldung abgelehnt", "j-liste.zip", lambda e: e.__setitem__(f"{wurzel_n}/ERWEITERUNG.json", b"[1, 2]"), "gültigen Namen")
    ablehnen("ERWEITERUNG.json mit Steuerzeichen im Namen wird abgelehnt", "j-name.zip", lambda e: e.__setitem__(f"{wurzel_n}/ERWEITERUNG.json", json.dumps({"name": "a\u001b[31mb", "fassung": 1, "pruefsumme": "0" * 12}).encode()), "gültigen Namen")
    ablehnen("Ein Paket mit anderem Baukasten-Format wird abgelehnt", "j-fmt.zip", lambda e: e.__setitem__(f"{wurzel_n}/ERWEITERUNG.json", json.dumps({**json.loads(e[f"{wurzel_n}/ERWEITERUNG.json"]), "kit_format": 99}).encode()), "Baukasten-Format")
    ablehnen("Ein Paket mit fremdem Mod-Format in paket.toml wird abgelehnt", "j-pt.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml", e[f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml"].replace(b"format = 1", b"format = 2")), "paket.toml passt nicht")
    ablehnen("Ein Paket mit Dateien unter momi/ außerhalb von locations wird abgelehnt", "j-momi.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/momi/boese.toml", b"x = 1"), "nicht erlaubt")
    # ein fremdes manifest.json (anderer Mod, requires_hooks) kommt nicht in mods an: das Werkzeug schreibt es selbst
    A.paket = zip_neu("j-manifest.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/manifest.json", b'{"name": "Multiplayer", "requires_hooks": ["x"], "version": "9"}'))
    einbau.einbauen(A, w)
    mf = json.loads((mods / "MistriaTogetherExt" / "manifest.json").read_text())
    pruefe("Das manifest.json eines Pakets wird beim Einbau vom Werkzeug neu geschrieben", mf.get("name") == "MistriaTogetherExt" and "requires_hooks" not in mf, str(mf))
    s1 = einbau.neuer_sicherungsordner(); s1.mkdir(parents=True)
    pruefe("Zwei Einbauten in derselben Sekunde bekommen verschiedene Sicherungsordner", einbau.neuer_sicherungsordner() != s1)
    A.wiederherstellen = ".."
    try:
        einbau.staende(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Spielstände zurückspielen: '..' als Name wird abgelehnt", "gibt es nicht" in text, text[:100])
    lehnt_ab("bad-bat.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/Einbauen.bat", "@echo off\r\ncalc\r\n")]), "ausführbare", "Ein Paket mit .bat wird abgelehnt")
    lehnt_ab("bad-ps1.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/x.ps1", "x")]), "ausführbare", "Ein Paket mit .ps1 tief im Paket wird abgelehnt")
    lehnt_ab("bad-sh.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/einbauen.sh", "x")]), "ausführbare", "Ein Paket mit .sh wird abgelehnt")
    lehnt_ab("bad-exe.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/paket/MistriaTogetherExt/t2/a.exe", "MZ")]), "ausführbare", "Ein Paket mit .exe wird abgelehnt")
    lehnt_ab("bad-gml.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/paket/MistriaTogetherExt/gml/boese.gml", "x")]), "ausführbare", "Ein Paket mit Programmcode (gml) wird abgelehnt")
    lehnt_ab("bad-pfad.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/../../boese.txt", "x")]), "unerlaubten Pfad", "Ein Paket mit '..' im Pfad wird abgelehnt")
    lehnt_ab("bad-abs.zip", lambda zi, zo: zip_kopie(zi, zo, [("/etc/boese.txt", "x")]), "unerlaubten Pfad", "Ein Paket mit absolutem Pfad wird abgelehnt")
    lehnt_ab("bad-laufwerk.zip", lambda zi, zo: zip_kopie(zi, zo, [(f"{wurzel_n}/C:/boese.txt", "x")]), "unerlaubten Pfad", "Ein Paket mit Laufwerk im Pfad wird abgelehnt")
    def mit_link(zi, zo):
        zip_kopie(zi, zo)
        info = zipfile.ZipInfo(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/link.toml")
        info.create_system = 3
        info.external_attr = 0o120777 << 16
        zo.writestr(info, "/etc/passwd")
    lehnt_ab("bad-link.zip", mit_link, "Verknüpfung", "Ein Paket mit Verknüpfung wird abgelehnt")
    def fremder_ort(zi, zo):
        zip_kopie(zi, zo, [(f"{wurzel_n}/zusatz/daten.txt", "x")])
    lehnt_ab("bad-ort.zip", fremder_ort, "Stelle", "Ein Paket mit Datei an fremdem Ort wird abgelehnt")
    def viele(zi, zo):
        zip_kopie(zi, zo)
        for i in range(einbau.MAX_EINTRAEGE + 1):
            zo.writestr(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/f{i}.toml", "")
    lehnt_ab("bad-viele.zip", viele, "Einträge", "Ein Paket mit zu vielen Einträgen wird abgelehnt")
    def bombe(zi, zo):
        zip_kopie(zi, zo)
        zo.writestr(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/gross.toml", b"\0" * (einbau.MAX_PAKET_BYTES + 2 * 2**20), compress_type=zipfile.ZIP_DEFLATED)
    lehnt_ab("bad-bombe.zip", bombe, "größer", "Ein Paket als Größenbombe (kleine .zip, riesig entpackt) wird abgelehnt")
    pruefe("Nach den Ablehnungen ist nichts in ext-einbau-tmp entpackt worden, was böse wäre", not list((Path(os.environ["HOME"]) / ".local/share/MistriaMultiplayer/ext-einbau-tmp").rglob("boese*")))
    pruefe("Der zuletzt gebaute Stand liegt unverändert in mods", (mods / "MistriaTogetherExt" / "manifest.json").exists())
    # Prüfsumme und Kennung werden beim Einbau neu gerechnet (die Zip-Prüfsummen allein schützen nur vor Übertragungsfehlern)
    ablehnen("Ein Paket mit verändertem Inhalt und alter Prüfsumme/Kennung wird abgelehnt", "k-inhalt.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/zusatz.toml", b"x = 1\n"), "Prüfsumme", summe_neu=False)
    def andere_kennung(e):
        pt = f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/mt_ext/paket.toml"
        e[pt] = re.sub(rb'(?m)^kennung = "[0-9a-f]{12}"', b'kennung = "' + b"a" * 12 + b'"', e[pt])
    ablehnen("Ein Paket mit fremder Kennung in paket.toml wird abgelehnt", "k-kennung.zip", andere_kennung, "Kennung", summe_neu=False)
    ablehnen("Ein Paket mit PNG-Bombe im Kopf (riesige Maße) wird abgelehnt", "k-bombe-png.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/animations/MtItems/riesig.png", png_mit_kopf(60000, 60000)), "zu groß")
    ablehnen("Ein Paket mit einem Bild, das Zusatzdaten trägt (nicht die bereinigte Datei), wird abgelehnt", "k-zusatz.zip",
             lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/animations/MtItems/zusatz.png", png_mit_text(bild_png(4, 4), b"Author\0x")), "Zusatzdaten")
    ablehnen("Ein Paket mit Bild .PNG (Großbuchstaben) und riesigen Maßen wird abgelehnt", "k-bombe-PNG.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/animations/MtItems/riesig2.PNG", png_mit_kopf(60000, 60000)), "zu groß")
    mit_rueck = Path(tmp0) / "k-rueck.zip"
    with zipfile.ZipFile(z) as zin, zipfile.ZipFile(mit_rueck, "w") as zout:
        for n in zin.namelist():
            zout.writestr(n, (zin.read(n) + b"0" * 64 + b"  paket\\..\\..\\x.txt\n") if n.endswith("SHA256SUMS.txt") else zin.read(n))
    A.paket = str(mit_rueck)
    try:
        einbau.einbauen(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("SHA256SUMS mit Rückstrich im Pfad wird abgelehnt", "beschädigt" in text, text[:150])
    gross = Path(tmp0) / "k-gross.zip"
    with open(gross, "wb") as f:
        f.truncate(einbau.MAX_ZIP_BYTES + 1)                       # sparse: kostet keinen Platz
    A.paket = str(gross)
    try:
        einbau.einbauen(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Eine .zip über der Größengrenze wird abgelehnt, bevor sie geöffnet wird", "größer als erlaubt" in text, text[:150])
    # MOMI-Fehler: der Ersatz-MOMI meldet Fehler bei fiddle/FEHLER.toml
    A.paket = paket_mit("momi-fehler.zip", lambda zi, zo: zip_kopie(zi, zo))
    mit_f = zip_neu("momi-fehler.zip", lambda e: e.__setitem__(f"{wurzel_n}/paket/MistriaTogetherExt/fiddle/FEHLER.toml", b"x"))
    A.paket = mit_f
    try:
        einbau.einbauen(A, w); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Einbau eines Pakets: MOMI-Fehler stellt den alten Stand zurück", "nicht geklappt" in text and (mods / "MistriaTogetherExt" / "manifest.json").exists() and not (mods / "MistriaTogetherExt" / "fiddle" / "FEHLER.toml").exists(), text[:200])
    # manipuliertes Paket
    bad = Path(tmp0) / "bad.zip"
    with zipfile.ZipFile(z) as zin, zipfile.ZipFile(bad, "w") as zout:
        for n in zin.namelist():
            zout.writestr(n, zin.read(n))
        zout.writestr(namen[0].split("/")[0] + "/paket/MistriaTogetherExt/gml/boese.gml", "x")
    A.paket = str(bad)
    try:
        einbau.einbauen(A, w); abgelehnt = False
    except Exception as e:
        abgelehnt = "nicht eingebaut" in str(e)
    pruefe("Ein Paket mit Programmcode (gml) wird abgelehnt", abgelehnt)
    bad2 = Path(tmp0) / "bad2.zip"
    with zipfile.ZipFile(z) as zin, zipfile.ZipFile(bad2, "w") as zout:
        for n in zin.namelist():
            zout.writestr(n, zin.read(n) + (b"x" if n.endswith("figuren.toml") else b""))
    A.paket = str(bad2)
    try:
        einbau.einbauen(A, w); abgelehnt = False
    except Exception as e:
        abgelehnt = "beschädigt" in str(e)
    pruefe("Ein verändertes Paket (Prüfsumme) wird abgelehnt", abgelehnt)
    # Spiel läuft nicht? Entfernen
    A.paket = None
    einbau.entfernen(A, w)
    pruefe("Entfernen nimmt die Erweiterung aus mods und hebt sie auf", not (mods / "MistriaTogetherExt").exists() and any((Path(os.environ["HOME"]) / ".local/share/MistriaMultiplayer/ext-sicherung").glob("*/MistriaTogetherExt/manifest.json")))
    pruefe("Spielstände sind nach allem unverändert", (saves / "stand1.json").read_text() == "{}")



def kennung_tests(tmp0):
    """Kennung des Pakets und Schutz vor Entpack-Bomben: die Kennung deckt jedes Byte ab, das ins Spiel geht; fremde Bilder werden nie ohne Grenze entpackt."""
    import struct, time, tracemalloc, zlib
    def block(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    def palette_png(plte, trns=None):
        kopf = struct.pack(">IIBBBBB", 2, 2, 8, 3, 0, 0, 0)
        mitte = block(b"PLTE", plte) + (block(b"tRNS", trns) if trns else b"")
        return bild.SIG + block(b"IHDR", kopf) + mitte + block(b"IDAT", zlib.compress(b"\0\0\1\0\1\0")) + block(b"IEND", b"")
    def summe(name, daten):
        d = Path(tmp0) / "kennung-tmp"
        shutil.rmtree(d, ignore_errors=True)
        (d / "animations/MtItems").mkdir(parents=True)
        (d / "animations/MtItems" / name).write_bytes(daten)
        return bauen.pruefsumme(d)
    say("\n3c. Kennung deckt alles ab, Entpack-Bomben")
    rot, blau = bytes([255, 0, 0, 0, 0, 255]), bytes([0, 255, 0, 0, 0, 255])
    pruefe("Zwei Bilder, die sich nur in der Palette (PLTE) unterscheiden, haben verschiedene Kennungen", summe("a.png", palette_png(rot)) != summe("a.png", palette_png(blau)))
    pruefe("Zwei Bilder, die sich nur in tRNS unterscheiden, haben verschiedene Kennungen", summe("a.png", palette_png(rot, b"\x00\xff")) != summe("a.png", palette_png(rot, b"\xff\xff")))
    pruefe("Endung .PNG zählt wie .png (Palette zählt auch dort)", summe("b.PNG", palette_png(rot)) != summe("b.PNG", palette_png(blau)))
    pruefe("Zusatzdaten in einem Bild mit Endung .PNG ändern die Kennung nicht (die Endung wird ohne Groß/Klein erkannt, das Bild wird bereinigt)", summe("b.PNG", palette_png(rot)) == summe("b.PNG", png_mit_text(palette_png(rot), b"Author\0Anna")))
    pruefe("Zusatzdaten im Bild des Autors ändern die Kennung nicht (gezählt wird die bereinigte Datei, wie sie weitergegeben wird)", summe("a.png", palette_png(rot)) == summe("a.png", png_mit_text(palette_png(rot), b"Author\0Anna")))
    # Bombe: kleiner Kopf (16 x 16), aber die Bilddaten entpacken sich zu 200 MB
    bombe_roh = bytearray(zlib.compress(b"\0" * (200 * 2**20), 9))
    kopf = struct.pack(">IIBBBBB", 16, 16, 8, 6, 0, 0, 0)
    bombe = bild.SIG + block(b"IHDR", kopf) + block(b"IDAT", bytes(bombe_roh)) + block(b"IEND", b"")
    tracemalloc.start()
    t0 = time.time()
    try:
        bild.pixel_rgba(bombe); text = ""
    except bild.PngFehler as e:
        text = str(e)
    h = bild.inhalt_hash(bombe)
    s = summe("bombe.png", bombe)
    spitze = tracemalloc.get_traced_memory()[1]
    tracemalloc.stop()
    pruefe("Bilddaten, die sich zu viel größer entpacken als die Maße sagen, werden mit Meldung abgelehnt", "mehr Daten" in text, text[:120])
    pruefe("Die Prüfsummen eines solchen Bildes entpacken es nicht (Speicherspitze unter 64 MB)", spitze < 64 * 2**20 and len(h) == 40 and len(s) == 12, f"{spitze // 2**20} MB, {time.time() - t0:.1f} s")
    riesig = png_mit_kopf(60000, 60000)
    try:
        bild.pixel_rgba(riesig); text = ""
    except bild.PngFehler as e:
        text = str(e)
    pruefe("Maße über der Grenze werden vor dem Entpacken abgelehnt", "zu groß" in text, text[:120])


def praefix_regel_test():
    """Eine Regel für Kit und Mod: die Sperrliste in common.py und in mod/gml/MpExt.gml (nur im Repo vorhanden) muss dieselbe sein."""
    gml = KIT_ROOT.parent / "mod" / "gml" / "MpExt.gml"
    if not gml.exists():
        return
    m = re.search(r'#macro MP_EXT_RESERVED\s+"([^"]*)"', gml.read_text(encoding="utf-8"))
    pruefe("Sperrliste der Vorwörter in MpExt.gml gleicht der des Baukastens", bool(m) and m.group(1) == "," + ",".join(sorted(common.SPERR_WOERTER)) + ",")


def anonym_test():
    """Der Fehlerbericht verrät den Benutzernamen nicht: auch Python-Meldungen (doppelte Rückstriche), andere Laufwerke, \\\\?\\-Pfade und /run/media."""
    from unittest import mock
    probe = ("FileNotFoundError: [Errno 2] No such file or directory: 'C:\\\\Users\\\\Anna\\\\x'\n"
             "D:\\Spiele\\Anna\\Mistria\n\\\\?\\C:\\Users\\ANNA\\a\n/run/media/anna/Spiele\n/home/Anna/mods\n"
             "E:\\Bib\\anna\n/mnt/spiele/Anna/x\nAnna Karenina bleibt\n")
    with mock.patch.object(Path, "home", classmethod(lambda cls: Path("/home/Anna"))), mock.patch.object(einbau.getpass, "getuser", lambda: "Anna"):
        roh = einbau._anonym(probe)
    rest = roh.replace("Anna Karenina", "").lower()
    pruefe("Fehlerbericht: der Benutzername kommt nirgends mehr vor (doppelte Rückstriche, D:\\, \\\\?\\, /run/media), ein Satz mit demselben Wort bleibt", "anna" not in rest and "Anna Karenina bleibt" in roh, roh[:300])


def sicherung_test(tmp0):
    """Die Sicherung beim Bauen packt weder frühere Sicherungen noch sich selbst ein (sonst wächst sie ohne Ende, bis die Platte voll ist)."""
    import os, zipfile
    from kit.common import sichere_arbeit
    d = tmp0 / "sich"
    d.mkdir()
    w = kopie(d)
    s = w / "Sicherungen"
    s.mkdir()
    (s / "Meine-Erweiterung-20000101-000000.zip").write_bytes(os.urandom(200_000))    # eine frühere Sicherung (nicht zusammendrückbar)
    alt = None
    try:
        import resource                       # nur Linux: eine Rückkehr des Fehlers soll mit einem Schreibfehler enden, nicht die Platte füllen
        alt = resource.getrlimit(resource.RLIMIT_FSIZE)
        resource.setrlimit(resource.RLIMIT_FSIZE, (50 * 2**20, alt[1]))
    except (ImportError, ValueError, OSError):
        alt = None
    try:
        zp = sichere_arbeit(w, s)
        namen = zipfile.ZipFile(zp).namelist()
        pruefe("Sicherung packt keine früheren Sicherungen und nicht sich selbst ein", not any(n.startswith("Sicherungen/") for n in namen), "; ".join(n for n in namen if n.startswith("Sicherungen/"))[:120])
        pruefe("Sicherung enthält die Arbeit (Tabellen)", "tabellen/figuren.toml" in namen)
        pruefe("Sicherung bleibt klein", zp.stat().st_size < 2**20, str(zp.stat().st_size))
    except OSError as e:
        pruefe("Sicherung wächst nicht ohne Ende", False, str(e))
    finally:
        if alt:
            import resource
            resource.setrlimit(resource.RLIMIT_FSIZE, alt)


def holen_tests(tmp0):
    import types, zipfile
    from kit import holen
    g = Path(tmp0) / "ersatzspiel"
    g.mkdir()
    (g / "Maybe.toml").write_text("x\n")
    with zipfile.ZipFile(g / "assets.zip", "w") as z:
        z.writestr("assets/fiddle/items/a.toml", '[apfel]\nname = "x"\nicon_sprite = "spr_a"\n')
    A = types.SimpleNamespace(spiel=str(g), nach=str(Path(tmp0) / "holen-ziel"))
    ziel = Path(tmp0) / "holen-ziel"
    ziel.mkdir()
    (ziel / "meine-arbeit.txt").write_text("wichtig")
    try:
        holen.holen(A, tmp0); text = ""
    except Exception as e:
        text = str(e)
    pruefe("Holen überschreibt keinen Ordner, der nicht vom Werkzeug stammt", "stammt aber nicht von diesem Werkzeug" in text and (ziel / "meine-arbeit.txt").exists(), text[:120])
    (ziel / "meine-arbeit.txt").unlink()
    holen.holen(A, tmp0)
    (ziel / "kartenvorlage-bearbeitet.txt").write_text("meine Änderung in den Spielinhalten")
    holen.holen(A, tmp0)
    pruefe("Holen behält den vorigen Stand einmal als .alt", (Path(str(ziel) + ".alt") / "kartenvorlage-bearbeitet.txt").exists() and (ziel / "stand.txt").exists())


def tiled_test(tmp0, lab=None):
    tiled = shutil.which("tiled")
    if not tiled:
        say("  [UEBERSPRUNGEN] Tiled ist nicht installiert")
        return
    w = Path(tmp0) / "tt"
    shutil.copytree(BEISPIEL, w)
    if lab:
        (w / "spielinhalte").symlink_to(lab)
    for k in sorted((w / "karten").glob("*.tmx")) + sorted((w / "vorlagen").glob("*.tmx")):
        out = tmp0 / (k.stem + ".json")
        p = subprocess.run([tiled, "--resolve-types-and-properties", "--export-map", "json", str(k), str(out)], capture_output=True, text=True, timeout=120,
                           env={"QT_QPA_PLATFORM": "offscreen", "HOME": str(tmp0), "PATH": "/usr/bin:/bin"})
        # Findet Tiled einen Kachelsatz nicht, rechnet es die Nummern der folgenden Sätze neu (firstgid wandert): so erkennt man es ohne Fenster.
        ts = json.loads(out.read_text())["tilesets"] if out.exists() else []
        soll = [int(x) for x in re.findall(r'<tileset firstgid="(\d+)"', k.read_text(encoding="utf-8"))]
        pruefe(f"Tiled liest {k.name} ohne Fehler und findet alle Kachelsätze", p.returncode == 0 and [x["firstgid"] for x in ts] == soll, f"{[x['firstgid'] for x in ts]} statt {soll} {(p.stderr or '')[:100]}")


def anleitung_pruefen():
    """Jede Bedingung für `wenn`, die der Prüfer kennt, steht in Anhang C der Anleitung (die Liste darf nicht veralten); Anhang D nennt das Maß der Figur."""
    from kit.typen import BEDINGUNG
    t = (KIT_ROOT / "ANLEITUNG.md").read_text(encoding="utf-8")
    c = t[t.index("## Anhang C"):]
    fehlt = [k for k in BEDINGUNG if f"`{k}" not in c]
    pruefe(f"Anhang C der Anleitung nennt alle {len(BEDINGUNG)} Bedingungen für 'wenn'", not fehlt, str(fehlt))
    pruefe("Die Anleitung verweist auf keine Datei außerhalb des Baukastens (docs\\, Hauptprojekt)", "docs\\" not in t and "Hauptprojekt" not in t)


def starter_pruefen():
    """Ohne Windows prüfbar: .bat nur ASCII mit CRLF, .ps1 ohne Syntax, die PowerShell 5.1 nicht kennt, ausgewogene Klammern, keine Download-Befehle."""
    dirs = [KIT_ROOT / "starter", KIT_ROOT / "werkzeuge", KIT_ROOT]       # Quelle: starter/, gepacktes Kit: Wurzel (dort liegen die Starter)
    bats = [p for d in dirs if d.is_dir() for p in d.glob("*.bat")]
    pruefe("mindestens 11 .bat-Starter gefunden (im gepackten Kit liegen sie in der Wurzel)", len(bats) >= 11, str(len(bats)))
    pss = [p for d in dirs if d.is_dir() for p in d.glob("*.ps1")]
    pruefe(f"{len(bats)} .bat-Dateien: nur ASCII und Zeilenende CRLF", all(b.read_bytes().isascii() and b"\r\n" in b.read_bytes() and b"\n" not in b.read_bytes().replace(b"\r\n", b"") for b in bats))
    verben = set(re.findall(r'add\("(\w+)"', (KIT_ROOT / "werkzeuge" / "baukasten.py").read_text(encoding="utf-8"))) | {"tiled"}     # tiled öffnet starter.ps1 selbst
    for b in bats:
        t = b.read_bytes().decode("ascii", "replace")
        m = re.search(r'-File "%~dp0werkzeuge\\starter\.ps1" (\w+)\r?$', t, re.M)
        verb = m.group(1) if m else None
        pruefe(f"{b.name}: ruft werkzeuge\\starter.ps1 mit einem Befehl des Baukastens auf ({verb})", verb in verben and (KIT_ROOT / "werkzeuge" / "starter.ps1").exists())
        sh = b.with_name(b.stem.lower() + ".sh")
        if not sh.exists():
            sh = KIT_ROOT / "starter" / (b.stem.lower() + ".sh") if (KIT_ROOT / "starter" / (b.stem.lower() + ".sh")).exists() else sh
        if sh.exists():
            ms = re.search(r'baukasten\.py" (\w+)', sh.read_text(encoding="utf-8"))
            pruefe(f"{b.name} und {sh.name} rufen denselben Befehl auf", bool(ms) and ms.group(1) == verb, f"{verb} / {ms and ms.group(1)}")
    for p in pss:
        s = p.read_text(encoding="utf-8")
        schlecht = [m for m in (" ?? ", " ?. ", "&& ", "|| ", "$ext ", "$ext=") if m in s]
        ok_klammern = all(s.count(a) == s.count(b) for a, b in (("{", "}"), ("(", ")")))
        ok_ascii = p.read_bytes().isascii() or p.read_bytes().startswith(b"\xef\xbb\xbf")
        offen = [z for z in s.splitlines() if re.search(r"\b(Test-Path|Get-Content|Copy-Item|Move-Item|Remove-Item|Get-ChildItem|Get-FileHash|Set-Content)\b", z) and "-LiteralPath" not in z and "-Path" not in z and not z.lstrip().startswith("#") and "$(" not in z]
        pruefe(f"{p.name}: kein Syntax über PowerShell 5.1, Klammern ausgewogen, -LiteralPath, ASCII oder BOM", not schlecht and ok_klammern and ok_ascii and not offen, f"{schlecht} {offen[:2]}")
        pruefe(f"{p.name}: Python-Suche liefert ein Feld (return ,(@($exe) + $arg))", "return ,@(" not in s)
        pruefe(f"{p.name}: kein Download-Befehl", not re.search(r"Invoke-WebRequest|Invoke-RestMethod|DownloadFile|Start-BitsTransfer", s))
    for d in dirs:
        for p in d.glob("*.sh"):
            r = subprocess.run(["bash", "-n", str(p)], capture_output=True, text=True)
            pruefe(f"{p.name}: Bash-Syntax", r.returncode == 0, r.stderr[:100])
