"""Gespräche und Szenen aus Textdateien (gespraeche/*.txt, szenen/*.txt) in die Spielformate (.c.toml, .mist).
Form der Gespräche:
    [gespraech mt_s1_hello_offer]
    sprecher: adeline                 (optional: Spielfigur, die als Sprecher dient)
    (happy) Erste Zeile.
    (neutral) Zweite Zeile.
    Antwort: Frage der Spielerin -> (happy) Antwort der Figur       (bis zu 3, gehören zur letzten Zeile)
Form der Szenen:
    [szene mt_s1_repair]
    ort: zz_mt_dorf
    figur: ari rechts szene_repair_ari          (Name, Blickrichtung rechts/links/oben/unten, Punkt der Karte)
    kamera: ari
    sprecher: adeline
    (happy) Text ...
    fakt: mt_s1_road_fixed                      (wird nach der Szene gesetzt, beliebig oft)"""
import re
from .common import toml_str, HEX16, ID_RE

STIMMUNG_RE = re.compile(r"^\((\w+)\)\s*(.+)$")
BLICK = {"rechts": "east", "links": "west", "oben": "north", "unten": "south"}
BLICK_ZURUECK = {v: k for k, v in BLICK.items()}
KOPF_RE = re.compile(r"^\[(gespraech|szene)\s+([a-z0-9_]+)\]\s*$")
STIMMUNGEN_ERPROBT = {"neutral", "happy", "think"}


class TextFehler(Exception):
    def __init__(self, zeile, text):
        super().__init__(text)
        self.zeile, self.text = zeile, text


def lies_bloecke(text, art):
    """-> [{'name', 'zeile', 'kopf': {'sprecher': ..}, 'zeilen': [(stimmung, text)], 'antworten': [(frage, stimmung, text)], 'figuren', 'fakten', 'zeilen_nr'}]"""
    bloecke, cur = [], None
    for nr, raw in enumerate(text.splitlines(), 1):
        z = raw.strip()
        if not z or z.startswith("#"):
            continue
        m = KOPF_RE.match(z)
        if m:
            if m.group(1) != art:
                raise TextFehler(nr, f"Hier steht [{m.group(1)} ...], in diese Datei gehört aber [{art} ...].")
            cur = {"name": m.group(2), "zeile": nr, "kopf": {}, "zeilen": [], "antworten": [], "figuren": [], "fakten": []}
            bloecke.append(cur)
            continue
        if cur is None:
            raise TextFehler(nr, f"Vor der ersten Zeile muss ein Kopf stehen, zum Beispiel [{art} mein_name].")
        m = STIMMUNG_RE.match(z)
        if m:
            if cur["antworten"]:
                raise TextFehler(nr, "Nach 'Antwort:' darf keine weitere Textzeile mehr kommen. Antworten gehören ans Ende des Gesprächs.")
            cur["zeilen"].append((m.group(1), m.group(2).strip()))
            continue
        k, sep, v = z.partition(":")
        k, v = k.strip().lower(), v.strip()
        if not sep:
            raise TextFehler(nr, "Diese Zeile ist nicht lesbar. Textzeilen beginnen mit der Stimmung in Klammern, zum Beispiel: (happy) Hallo!")
        if k == "antwort" and art == "gespraech":
            frage, pfeil, rest = v.partition("->")
            mm = STIMMUNG_RE.match(rest.strip())
            if not pfeil or not frage.strip() or not mm:
                raise TextFehler(nr, "Eine Antwort sieht so aus: Antwort: Was die Spielerin sagt -> (happy) Was die Figur erwidert")
            cur["antworten"].append((frage.strip(), mm.group(1), mm.group(2).strip()))
        elif k == "figur" and art == "szene":
            p = v.split()
            if len(p) != 3 or p[1] not in BLICK:
                raise TextFehler(nr, "Eine Figur in der Szene sieht so aus: figur: ari rechts szene_punkt (Blick: rechts, links, oben oder unten).")
            if not (ID_RE.match(p[0]) and ID_RE.match(p[2])):
                raise TextFehler(nr, "Der Name der Figur und der Punkt dürfen nur Kleinbuchstaben ohne Umlaute, Ziffern und _ enthalten. Das ist nicht erlaubt.")
            cur["figuren"].append((p[0], BLICK[p[1]], p[2]))
        elif k == "fakt" and art == "szene":
            if not ID_RE.match(v):
                raise TextFehler(nr, f"Der Fakt '{v}' ist nicht erlaubt. Erlaubt sind nur Kleinbuchstaben ohne Umlaute, Ziffern und _ (ohne Leerzeichen).")
            cur["fakten"].append(v)
        elif k in ("sprecher", "ort", "kamera"):
            if not ID_RE.match(v):
                raise TextFehler(nr, f"Bei '{k}:' sind nur Kleinbuchstaben ohne Umlaute, Ziffern und _ erlaubt ('{v}' ist nicht erlaubt).")
            cur["kopf"][k] = v
        else:
            raise TextFehler(nr, f"'{k}:' kenne ich hier nicht. Erlaubt sind sprecher, " + ("antwort." if art == "gespraech" else "ort, figur, kamera, fakt."))
    for b in bloecke:
        if not b["zeilen"]:
            raise TextFehler(b["zeile"], f"'{b['name']}' hat keine Textzeile. Eine Zeile sieht so aus: (neutral) Guten Tag!")
        if len(b["antworten"]) > 3:
            raise TextFehler(b["zeile"], f"'{b['name']}' hat mehr als 3 Antworten, das Spiel zeigt höchstens 3.")
    return bloecke


def gespraech_toml(b, kind="gameplay_triggered", sprecher_vorgabe=None):
    """Ein Block -> TOML-Text im Format der Spiel-Gespräche (Kette über next, Antworten als prompts)."""
    n = b["name"]
    sprecher = b["kopf"].get("sprecher", sprecher_vorgabe)
    z = b["zeilen"]
    out = f"[{n}]\nkind = {toml_str(kind)}\n" + (f"speaker = {toml_str(sprecher)}\n" if sprecher else "")
    sub = []
    for i, (st, tx) in enumerate(z):
        letzte = i == len(z) - 1
        head = "" if i == 0 else f"\n[{n}.{i}]\n"
        body = f"portrait = {toml_str(st)}\nlocal = {toml_str(tx)}\n"
        if not letzte:
            body += f"next = {toml_str(str(i + 1))}\n"
        elif b["antworten"]:
            ps = [f'\t{{ local = {toml_str(fr)}, next = "{chr(97 + k)}" }}' for k, (fr, _, _) in enumerate(b["antworten"])]
            body += "prompts = [\n" + ",\n".join(ps) + "\n]\n"
        if i == 0:
            out += body
        else:
            sub.append(head + body)
    for k, (_, st, tx) in enumerate(b["antworten"]):
        sub.append(f"\n[{n}.{chr(97 + k)}]\nportrait = {toml_str(st)}\nlocal = {toml_str(tx)}\n")
    return out + "".join(sub)


def gespraeche_zu_toml(text, kopf):
    return kopf + "\n\n".join(gespraech_toml(b) for b in lies_bloecke(text, "gespraech")) + "\n"


def szene_mist(b):
    ort = b["kopf"].get("ort")
    if not ort:
        raise TextFehler(b["zeile"], f"Die Szene '{b['name']}' braucht eine Zeile 'ort: <ortsname>'.")
    kam = b["kopf"].get("kamera") or (b["figuren"][0][0] if b["figuren"] else None)
    s = f"scene({ort});\n"
    for name, blick, punkt in b["figuren"]:
        s += f"place_actor({name}, {blick}, {punkt});\n"
    if kam:
        s += f"camera_position({kam});\n"
    s += "sim {\n\t{\n\t\twait(0.25);\n\t\tfade_in(2);\n\t}\n\t{\n\t\twait(1.5);\n" + "\t\tnext_line();\n" * len(b["zeilen"]) + "\t}\n}\nclose_textbox();\n"
    for f in b["fakten"]:
        s += f'write_world_fact("{f}", true);\n'
    s += "wait(0.5);\nfade_out(2);\n"
    return s


def szene_meta(name):
    return f'[meta_properties]\n\tid = "{HEX16("mist_" + name)}"\n\tasset_kind = "Mist"\n\n[asset_properties]\n'


def szenen_texte(text, sprecher_vorgabe="adeline"):
    """-> [(name, mist, meta, cutscene_c_toml, ort, figuren)]"""
    out = []
    for b in lies_bloecke(text, "szene"):
        out.append((b["name"], szene_mist(b), szene_meta(b["name"]), gespraech_toml(b, sprecher_vorgabe=sprecher_vorgabe) + "\n", b["kopf"].get("ort"), b))
    return out
