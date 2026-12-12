#!/usr/bin/env python3
"""Volltest-Inventur (S36): liest die Spieldaten der Referenz und schreibt tests/lab/inventur/*.csv.

    python3 -I tools/inventur.py [--check] [--out DIR] [--mod DIR] <Referenz>

<Referenz> ist der Ordner "assets" eines entpackten Spiel-Builds (fiddle/, mist_scripts/, gml/). Die Ausgabe
enthaelt nur Kennungen und Zahlen, keine Texte des Spiels. Die Co-op-Klasse folgt dem Gate aus mod/gml/MpIntro.gml
(mp_scene_gate), dessen Listen hier aus dem Quelltext gelesen werden; --check bricht ab, wenn dieses Gate nicht
mehr die Form hat, die diese Datei nachbildet. Bewusst keine Abhaengigkeit ausser der Standardbibliothek.
"""
import argparse
import csv
import re
import sys
import tomllib
from collections import Counter, OrderedDict
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# Summen aus plans/v6-koop-stardew.md (S36) und die Funde, wo die Daten davon abweichen (siehe SUMMEN).
QUEST_FILES = [  # (Art, Datei)
    ("story", "story_quests.toml"), ("fetch", "fetch_quests.toml"), ("heart", "heart_quests.toml"),
    ("crown", "crown_quests.toml"), ("tali", "tali_challenges.toml"), ("stillwell", "stillwell_challenges.toml"),
]
# Abweichung vom Plan: szenen_mit_trigger ist 60 (Plan: 59), szenen_quest_bereich 59 (Plan: "Quest-Etappe 47"); beides
# nachgezaehlt in den Daten (cutscenes.toml, quests/*.toml).
SUMMEN = {  # Name -> erwarteter Wert
    "quests_story": 57, "etappen_story": 84, "quests_fetch": 226, "quests_heart": 47, "quests_crown": 20,
    "quests_tali": 12, "quests_stillwell": 12, "quests_gesamt": 374,
    "quests_mit_zaehler": 34, "szenen": 189, "mist_dateien": 196, "mist_heart_events": 61, "mist_story_events": 78, "mist_festivals": 37,
    "mist_gameplay_events": 10, "mist_dates": 6, "szenen_mit_trigger": 60, "szenen_quest_bereich": 59, "szenen_trigger_manuell": 30,
    "siegel_mit_szene": 6, "museum_fluegel": 4, "feste": 4, "erfolge": 69,
}
COUNTER_REQ = ("shipped_tag", "shipped_item", "defeated_monster")  # mp_prog_qc_rows: gemeinsame Zaehler (p_qc)
CHEST_REQ = ("supplied_items",)                                    # Abgabekiste, geteilt
# unit_test: nur der Testlauf startet sie; cutscene_basement: Platzhalter-Standard von obj_fire_trigger, jede Instanz ueberschreibt ihn
DEBUG_SZENEN = ("unit_test", "cutscene_basement")
GRUND_UNBEKANNT = {  # Szenen ohne Spur in Daten und Code: warum das hier steht
    "unit_test": "Debug-Szene, nur der Testlauf des Spiels startet sie",
    "big_chicken": "kein Verweis in Daten oder Spielcode; der Name kommt nur als Merker beim Ei-Aufbrechen vor; Start vermutlich "
                   "ein Gespraech (T2-Dateien liegen nicht in der Referenz)",
}
TURN_IN_RE = re.compile(r"_(?:pre_|post_)?turn_in$")
GATE_MARKERS = ("MP_LOCAL_SCENES", "mp_scene_solo(", "MP_OWN_SCENES", "when_sleeping", "manually_activated",
                "mp_scene_quest_hit", "end_of_day_status", "LocationId.Dungeon", '"seen"', '"go"', '"wait"')

K_GEMEINSAM = "gemeinsam_wartet"   # Gate: startet auf beiden, sobald beide im Raum sind
K_ALLEIN = "allein_je_spieler"     # Ausnahme des Gates: jeder Spieler spielt seine eigene
K_ZUSCHAUER = "partnerin_sieht_zu"  # Tor E15 (b): Partnerin wird geholt, Werte und Merker nur bei der Ausloesenden
K_QGEM = "gemeinsam"
K_QCNT = "gemeinsam_zaehler"
K_QKISTE = "gemeinsam_kiste"
K_QFEST = "je_maschine"            # Fest-Quest: jeder Rechner schliesst seine eigene ab (mp_ql_is_festival)
K_QFEST_E15 = "persoenlich"
KLASSEN = {  # erwartete Verteilungen (Stand 08.12.2026); Abweichung = Gate oder MP_*-Listen oder Daten haben sich bewegt
    "szenen_48": {K_ALLEIN: 52, K_GEMEINSAM: 137},
    "szenen_e15": {K_ALLEIN: 52, K_GEMEINSAM: 83, K_ZUSCHAUER: 54},
    "quests_48": {"gemeinsam": 316, "gemeinsam_zaehler": 34, "gemeinsam_kiste": 20, "je_maschine": 4},
}

HEART_RE = re.compile(r"_(two|four|six|eight|ten)_hearts$")
HEART_N = {"two": 2, "four": 4, "six": 6, "eight": 8, "ten": 10}
SCENE_CALL_RE = re.compile(r'\b(request_scene|run_scene|play_out_scene)\(\s*"(\w+)"\s*\)')
SCENE_PROP_RE = re.compile(r'\bcutscene\s*:\s*"(\w+)"')


def as_list(v):
    """Ein Feld, das ein Eintrag oder eine Liste sein darf; "<n/a>" heisst leer."""
    return [x for x in (v if isinstance(v, list) else [v]) if x != "<n/a>"]


def load(path):
    with open(path, "rb") as f:
        return tomllib.load(f)


def fail(msg):
    print("FEHLER: " + msg, file=sys.stderr)
    sys.exit(2)


# ---------------------------------------------------------------- Mod: Listen und Gate

def parse_mod(mod_dir):
    """Listen MP_* (Szenen-IDs) und der Rumpf von mp_scene_gate aus dem Quelltext des Mods."""
    lists, gate = {}, None
    for p in sorted(Path(mod_dir).glob("*.gml")):
        text = p.read_text(encoding="utf8")
        for name, body in re.findall(r"#macro\s+(MP_\w+_SCENES)\s+\[([^\]]*)\]", text):
            lists[name] = re.findall(r'"(\w+)"', body)
        m = re.search(r"function mp_scene_gate\(.*?\n\}\n", text, re.S)
        if m:
            gate = m.group(0)
    for need in ("MP_LOCAL_SCENES", "MP_SOLO_SCENES", "MP_OWN_SCENES", "MP_DIRECT_SCENES"):
        if need not in lists:
            fail("Liste %s fehlt in %s" % (need, mod_dir))
    if gate is None:
        fail("mp_scene_gate nicht gefunden in " + str(mod_dir))
    missing = [m for m in GATE_MARKERS if m not in gate]
    if missing:
        fail("mp_scene_gate hat nicht mehr die nachgebildete Form, es fehlt: " + ", ".join(missing))
    return lists


# ---------------------------------------------------------------- Spieldaten

def read_gml_scene_refs(ref):
    """Szenen, die der Spielcode mit Literal startet: id -> {'request': [Datei], 'run': [Datei], 'objekt': [Datei]}."""
    out = {}
    for p in sorted((ref / "gml").rglob("*.gml")):
        rel = p.relative_to(ref).as_posix()
        if "/Debug/" in rel or "TestSuite" in rel:
            continue
        text = p.read_text(encoding="utf8", errors="replace")
        for fn, sid in SCENE_CALL_RE.findall(text):
            kind = "run" if fn == "run_scene" else "request"
            out.setdefault(sid, {}).setdefault(kind, []).append(rel)
        for sid in SCENE_PROP_RE.findall(text):
            out.setdefault(sid, {}).setdefault("objekt", []).append(rel)
    return out


def string_refs(node, key_hint, hits, path=()):
    """Alle Zeichenfolgen unter einem Schluessel, dessen Name 'cutscene' enthaelt."""
    if isinstance(node, dict):
        for k, v in node.items():
            string_refs(v, k, hits, path + (k,))
    elif isinstance(node, list):
        for v in node:
            string_refs(v, key_hint, hits, path)
    elif isinstance(node, str) and "cutscene" in key_hint and "seen" not in key_hint and "completed" not in key_hint:
        hits.append((node, key_hint))


def read_quests(fid):
    """quests: id -> dict(art, stages, rewards, ...), nach Datei und Reihenfolge der Datei."""
    quests = OrderedDict()
    for art, fname in QUEST_FILES:
        for qid, q in load(fid / "quests" / fname).items():
            quests[qid] = dict(art=art, data=q)
    return quests


def read_scenes(fid):
    d = load(fid / "cutscenes.toml")
    default = d.pop("default")
    return default, d


def mist_index(ref):
    """Szenen-ID -> relativer Pfad der .mist-Datei, dazu die Zaehlung je Ordner."""
    root = ref / "mist_scripts"
    files, per_dir = {}, Counter()
    for p in sorted(root.rglob("*.mist")):
        rel = p.relative_to(root)
        files[p.stem] = (rel.as_posix(), sum(1 for _ in open(p, "rb")))
        per_dir[rel.parts[0] if len(rel.parts) > 1 else "(wurzel)"] += 1
    return files, per_dir


# ---------------------------------------------------------------- Ausloeser der Szenen

def scene_links(fid, ref, scenes, quests):
    """Je Szene alle Wege, auf denen sie startet: list[(art, beleg, detail)]; beleg = daten | name | code."""
    links = {s: [] for s in scenes}

    def add(sid, art, beleg, detail=""):
        if sid in links:
            links[sid].append((art, beleg, detail))

    for sid, c in scenes.items():
        t = c.get("trigger")
        if isinstance(t, dict):
            add(sid, "ausloeser_manuell" if t.get("manually_activated") else "ausloeser_objekt", "daten", t["location"])
        if c.get("when_sleeping"):
            add(sid, "traum", "daten")
    for qid, qd in quests.items():
        for n, st in enumerate(qd["data"].get("stages", [])):
            for qy in st.get("queries", []):
                if "cutscene" in qy:
                    add(qy["cutscene"], "quest_bereich", "daten", "%s:%d:%s" % (qid, n, qy.get("location", "")))
                conv = TURN_IN_RE.sub("", qy.get("npc_conversation", ""))
                if conv in scenes:
                    add(conv, "gespraech", "name", "%s:%d" % (qid, n))
    for fname in sorted(p.name for p in fid.glob("*.toml")) + sorted("npcs/" + p.name for p in (fid / "npcs").glob("*.toml")):
        if fname in ("cutscenes.toml", "requirements.toml", "achievements.toml", "letters.toml", "world_mod.toml"):
            continue
        hits = []
        string_refs(load(fid / fname), "", hits)
        for sid, key in hits:
            art = {"seals.toml": "siegel", "dates.toml": "date", "festivals.toml": "fest"}.get(
                fname, "gespraech" if key == "proposal_cutscene" else "andere_daten")
            add(sid, art, "daten", fname)
    for sid, kinds in read_gml_scene_refs(ref).items():
        for kind, files in kinds.items():
            add(sid, "code_" + kind, "code", files[0])
    return links


# ---------------------------------------------------------------- Co-op-Klasse (Gate 4.8, Tor E15)

PRIO = ["traum", "date", "fest", "siegel", "code_run", "code_request", "code_objekt", "quest_bereich", "gespraech",
        "ausloeser_objekt", "ausloeser_manuell", "andere_daten"]


def classify_scene(sid, c, links, lists, quest_scenes, run_only, date_scenes, dungeon):
    """(klasse_48, grund): dieselbe Reihenfolge wie mp_scene_gate; jeder Zweig nennt seine Zeile im Gate."""
    for name in ("MP_LOCAL_SCENES", "MP_SOLO_SCENES", "MP_OWN_SCENES"):
        if sid in lists[name]:
            return K_ALLEIN, "liste:" + name.lower()
    if sid.endswith("_hearts"):  # mp_scene_solo: Herzen je Spielerin (5.5.8, mp_hearts_own), jede spielt ihre Herz-Szene allein
        return K_ALLEIN, "herz_je_spielerin"
    if sid in DEBUG_SZENEN:
        return K_ALLEIN, "debug"
    if c.get("when_sleeping"):
        return K_ALLEIN, "traum"
    t = c.get("trigger")
    if isinstance(t, dict) and t.get("manually_activated") and sid not in quest_scenes:
        return K_ALLEIN, "manuell_ohne_quest"
    if (isinstance(t, dict) and t.get("location") in dungeon) or any(
            l[2].split(":")[2] in dungeon for l in links if l[0] == "quest_bereich"):
        return K_ALLEIN, "mine"
    if sid in date_scenes:
        return K_ALLEIN, "date_run_scene"
    if sid in run_only and sid not in lists["MP_DIRECT_SCENES"]:
        return K_ALLEIN, "run_scene_ungegatet"
    why = "direkt_gegatet" if sid in lists["MP_DIRECT_SCENES"] else "gate"
    # Gate fragt zur Laufzeit mp_scene_quest_hit: gemeinsam nur in der passenden Quest-Etappe, sonst laeuft sie allein
    if why == "gate" and isinstance(t, dict) and t.get("manually_activated"):
        why = "manuell_mit_quest"
    return K_GEMEINSAM, why


def e15_class(sid, k48, grund):
    """Zielklasse nach Tor E15 (autonom uebernommen: Herz-Szenen holen die Partnerin). Dates: Entscheidung offen."""
    if HEART_RE.search(sid) and k48 == K_GEMEINSAM:
        return K_ZUSCHAUER
    return k48


# ---------------------------------------------------------------- Ausgabe

def scene_rows(fid, ref, lists):
    default, scenes = read_scenes(fid)
    quests = read_quests(fid)
    files, per_dir = mist_index(ref)
    links = scene_links(fid, ref, scenes, quests)
    quest_scenes = {l_sid for l_sid, ls in links.items() if any(l[0] == "quest_bereich" for l in ls)}
    code = read_gml_scene_refs(ref)
    run_only = {s for s, k in code.items() if "run" in k and "request" not in k}
    date_scenes = {s for s, ls in links.items() if any(l[0] == "date" for l in ls)}
    dungeon = {"dungeon"}
    rows, unknown = [], []
    for sid, c in scenes.items():
        ls = links[sid]
        kinds = sorted({l[0] for l in ls}, key=lambda k: PRIO.index(k) if k in PRIO else 99)
        t = c.get("trigger")
        ort = t["location"] if isinstance(t, dict) else ""
        if not ort:
            q = [l[2].split(":")[2] for l in ls if l[0] == "quest_bereich"]
            ort = q[0] if q else ""
        prim = kinds[0] if kinds else ""
        if not kinds:
            unknown.append((sid, GRUND_UNBEKANNT.get(sid, "")))
            prim = "unbekannt"
        elif prim == "andere_daten":
            unknown.append((sid, "nur in anderen Daten genannt: " + ",".join(sorted({l[2] for l in ls}))))
        beleg = sorted({l[1] for l in ls})
        k48, grund = classify_scene(sid, c, ls, lists, quest_scenes, run_only, date_scenes, dungeon)
        k15 = e15_class(sid, k48, grund)
        rel, nlines = files[sid]
        m = HEART_RE.search(sid)
        d = rel.split("/")[0]
        art = {"story_events": "story", "festivals": "fest", "gameplay_events": "spiel", "dates": "date"}.get(d, "debug")
        if d == "heart_events":
            art = "herz" if m else ("familie" if rel.startswith("heart_events/children/") else "romanze")
        qs = sorted({l[2].split(":")[0] for l in ls if l[0] == "quest_bereich"})
        rows.append(OrderedDict(
            id=sid, datei=rel, art=art, herzstufe=HEART_N[m.group(1)] if m else "",
            ausloeser=prim, ausloeser_alle=";".join(kinds) if kinds else "", beleg="+".join(beleg) if beleg else "",
            ort=ort, quest_bereich=";".join(qs),
            quest_start=";".join(as_list(c.get("quest_to_start", "<n/a>"))),
            quest_fortschritt=";".join(as_list(c.get("quest_to_progress", "<n/a>"))),
            wiederholbar=int(bool(c.get("can_repeat"))), tagesende=int(bool(c.get("ends_day"))),
            zeilen=nlines, klasse_48=k48, klasse_e15=k15, grund=grund,
            e15_offen="ja" if grund == "date_run_scene" else ""))
    ctx = dict(per_dir=per_dir, files=files, scenes=scenes, default=default, quests=quests, links=links)
    return rows, unknown, ctx


def quest_rows(fid, ctx, lists):
    scenes, quests = ctx["scenes"], ctx["quests"]
    fest = load(fid / "festivals.toml")
    fest_quests = {v["associated_quest"] for k, v in fest.items() if k != "default" and "associated_quest" in v}
    board = load(fid / "quests" / "request_board.toml")
    board.pop("default", None)
    letters = {q for v in load(fid / "letters.toml").values() if isinstance(v, dict)
               for q in as_list(v.get("quest_to_start", "<n/a>"))}
    registry = {}
    for art, fname in (("crown", "crown_registry.toml"), ("tali", "tali_registry.toml"), ("stillwell", "stillwell_registry.toml")):
        for qid in load(fid / "quests" / fname).get("order", []):
            registry[qid] = art
    scene_start = {}
    scene_prog = {}
    for sid, c in scenes.items():
        for key, tgt in (("quest_to_start", scene_start), ("quest_to_progress", scene_prog)):
            for v in as_list(c.get(key, "<n/a>")):
                tgt.setdefault(v, []).append(sid)
    follow = {}
    for qid, q in quests.items():
        for r in q["data"].get("rewards", []):
            if "quest" in r:
                follow.setdefault(r["quest"], []).append(qid)
    rows = []
    for qid, q in quests.items():
        d = q["data"]
        stages = d.get("stages", [])
        reqs = sorted({k for s in stages for k in s.get("requirements", {})})
        rewards = sorted({k for r in d.get("rewards", []) for k in r} | {k for s in stages for r in s.get("rewards", []) for k in r})
        st_scenes = sorted({qy["cutscene"] for s in stages for qy in s.get("queries", []) if "cutscene" in qy})
        talks = sorted({TURN_IN_RE.sub("", qy["npc_conversation"]) for s in stages for qy in s.get("queries", [])
                        if TURN_IN_RE.sub("", qy.get("npc_conversation", "")) in scenes})
        manual = sum(1 for s in stages for qy in s.get("queries", []) if "manual" in qy)
        ausl = []
        if qid in scene_start:
            ausl.append("szene")
        if qid in board:
            ausl.append("brett")
        if qid in letters:
            ausl.append("brief")
        if qid in follow:
            ausl.append("folgequest")
        if qid in registry:
            ausl.append("register_" + registry[qid])
        grund = ""
        if not ausl:
            ausl = ["unbekannt"]
            grund = ("Start per Gespraech oder Spielcode; Gespraechsdateien liegen nicht in der Referenz, keine Brett-, Brief-, "
                     "Register- oder Folgequest-Spur")
        if qid in fest_quests:
            k48, k15 = K_QFEST, K_QFEST_E15
        elif any(r in COUNTER_REQ for r in reqs):
            k48 = k15 = K_QCNT
        elif any(r in CHEST_REQ for r in reqs):
            k48 = k15 = K_QKISTE
        else:
            k48 = k15 = K_QGEM
        rows.append(OrderedDict(
            id=qid, art=q["art"], etappen=len(stages), bedingungen=";".join(reqs), ausloeser=";".join(ausl),
            ausloeser_ref=";".join(sorted(set(scene_start.get(qid, []) + follow.get(qid, [])))),
            belohnungen=";".join(rewards), szenen_etappen=";".join(st_scenes), szenen_gespraech=";".join(talks),
            szenen_start=";".join(scene_start.get(qid, [])), szenen_fortschritt=";".join(scene_prog.get(qid, [])),
            manuelle_etappen=manual, zaehler=int(any(r in COUNTER_REQ for r in reqs)),
            festquest=int(qid in fest_quests), ausloeser_grund=grund, klasse_48=k48, klasse_e15=k15))
    return rows, fest_quests


def hundert_rows(fid, ctx):
    rows = []

    def add(kat, rid, n, bem=""):
        rows.append(OrderedDict(kategorie=kat, id=rid, anzahl=n, bemerkung=bem))

    for aid in load(fid / "achievements.toml"):
        add("erfolg", aid, 1)
    for p in sorted((fid / "museum_wings").glob("*.toml")):
        w = load(p)
        add("museum_fluegel", p.stem, len(w.get("sets", {})), "sets")
        for sid, s in w.get("sets", {}).items():
            add("museum_set", p.stem + "/" + sid, len(s.get("items", [])), "gegenstaende")
    for sid, s in load(fid / "seals.toml").items():
        add("siegel", sid, 1, "mit_szene" if "cutscene" in s else "ohne_szene")
    ren = load(fid / "renown.toml")
    per = ren["levels_per_rank"]
    for i in range(len(ren["rewards"]) // per):
        add("rang", "rang_%d" % (i + 1), per, "stufen")
    fest = load(fid / "festivals.toml")
    for k, v in fest.items():
        if k != "default":
            add("fest", k, 1, "quest=" + v.get("associated_quest", ""))
    dg = load(fid / "dungeons" / "dungeons.toml")
    ranges = load(fid / "dungeons" / "level_ranges.toml")
    last = max(hi for lo, hi in ranges.values())
    for i, b in enumerate(dg.get("biomes", []), 1):
        add("mine_biom", "biom_%d" % i, b.get("floor", 0), "ab_ebene")
    add("mine_ende", "letzte_ebene_laut_raumliste", last, "level_ranges.toml")
    for p in sorted((fid / "npcs").glob("*.toml")):
        n = load(p)
        if n.get("dateable"):
            add("herz_romanze", p.stem, 10, "stufen; Szenen %s" % ",".join(
                str(HEART_N[w]) for w in HEART_N if (p.stem + "_" + w + "_hearts") in ctx["scenes"]))
    story = [q for q, v in ctx["quests"].items() if v["art"] == "story"]
    add("story", "story_quests", len(story), "etappen=%d" % sum(len(ctx["quests"][q]["data"]["stages"]) for q in story))
    return rows


def write_csv(path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", newline="", encoding="utf8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), lineterminator="\n")
        w.writeheader()
        w.writerows(rows)


# ---------------------------------------------------------------- Selbstpruefung

def sums(fid, ref, scenes_rows, quests_rows, hundert, ctx):
    pd = ctx["per_dir"]
    c = Counter(r["art"] for r in quests_rows)
    default, scenes = ctx["default"], ctx["scenes"]
    seals = load(fid / "seals.toml")
    fest = load(fid / "festivals.toml")
    story_stages = sum(r["etappen"] for r in quests_rows if r["art"] == "story")
    return {
        "quests_story": c["story"], "etappen_story": story_stages, "quests_fetch": c["fetch"],
        "quests_heart": c["heart"], "quests_crown": c["crown"], "quests_tali": c["tali"],
        "quests_stillwell": c["stillwell"], "quests_gesamt": len(quests_rows),
        "szenen": len(scenes_rows), "mist_dateien": sum(pd.values()),
        "mist_heart_events": pd["heart_events"], "mist_story_events": pd["story_events"],
        "mist_festivals": pd["festivals"], "mist_gameplay_events": pd["gameplay_events"], "mist_dates": pd["dates"],
        "quests_mit_zaehler": sum(r["zaehler"] for r in quests_rows),
        "szenen_quest_bereich": sum(1 for r in scenes_rows if "quest_bereich" in r["ausloeser_alle"].split(";")),
        "szenen_mit_trigger": sum(1 for s in scenes.values() if isinstance(s.get("trigger"), dict)),
        "szenen_trigger_manuell": sum(1 for s in scenes.values()
                                      if isinstance(s.get("trigger"), dict) and s["trigger"].get("manually_activated")),
        "siegel_mit_szene": sum(1 for s in seals.values() if "cutscene" in s),
        "museum_fluegel": sum(1 for r in hundert if r["kategorie"] == "museum_fluegel"),
        "feste": sum(1 for k in fest if k != "default"),
        "erfolge": sum(1 for r in hundert if r["kategorie"] == "erfolg"),
    }


def check(fid, ref, scenes_rows, quests_rows, hundert, unknown, ctx):
    got = sums(fid, ref, scenes_rows, quests_rows, hundert, ctx)
    bad = []
    for k, want in SUMMEN.items():
        ok = got[k] == want
        print("%-26s soll %4d  ist %4d  %s" % (k, want, got[k], "ok" if ok else "ABWEICHUNG"))
        if not ok:
            bad.append(k)
    # Jede Szene hat eine Ausloeserart oder steht in der Liste "unbekannt" (die dann begruendet sein muss).
    unk_ids = {u[0] for u in unknown}
    open_ = [r["id"] for r in scenes_rows if not r["ausloeser"]]
    print("Szenen ohne Ausloeserart und ohne Eintrag in 'unbekannt': %d" % len(open_))
    if open_:
        bad.append("ausloeser_leer")
    if any(not u[1].strip() for u in unknown) or any(not q["ausloeser_grund"] for q in quests_rows if q["ausloeser"] == "unbekannt"):
        bad.append("unbekannt_ohne_grund")
    # jede Szene hat genau eine Mist-Datei, die Klassen sind gesetzt
    if any(r["klasse_48"] not in (K_GEMEINSAM, K_ALLEIN) for r in scenes_rows):
        bad.append("klasse_48")
    # Klassen-Summen (Stand der Daten 08.12.2026; Aenderung heisst: Gate oder Daten haben sich bewegt, nachsehen)
    for name, rows, col in (("szenen_48", scenes_rows, "klasse_48"), ("szenen_e15", scenes_rows, "klasse_e15"),
                            ("quests_48", quests_rows, "klasse_48")):
        n = dict(sorted(Counter(r[col] for r in rows).items()))
        ok = n == dict(sorted(KLASSEN[name].items()))
        print("%-26s %s  %s" % (name, n, "ok" if ok else "ABWEICHUNG"))
        if not ok:
            bad.append(name)
    if sum(1 for r in scenes_rows if r["e15_offen"]) != 7:
        bad.append("e15_offen_datum")
    if len({r["id"] for r in scenes_rows}) != len(scenes_rows) or len({r["id"] for r in quests_rows}) != len(quests_rows):
        bad.append("doppelte_ids")
    print("unbekannt: %d Szenen" % len(unk_ids))
    return bad


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ref", help="Ordner assets der Spiel-Referenz")
    ap.add_argument("--check", action="store_true", help="Summen und Gate-Form pruefen, Abweichung = Exit 1")
    ap.add_argument("--out", default=str(REPO / "tests" / "lab" / "inventur"))
    ap.add_argument("--mod", default=str(REPO / "mod" / "gml"))
    a = ap.parse_args(argv)
    ref = Path(a.ref)
    fid = ref / "fiddle"
    if not (fid / "cutscenes.toml").is_file():
        fail("keine Spieldaten unter " + a.ref)
    lists = parse_mod(a.mod)
    scenes_rows, unknown, ctx = scene_rows(fid, ref, lists)
    quests_rows, _ = quest_rows(fid, ctx, lists)
    hundert = hundert_rows(fid, ctx)
    out = Path(a.out)
    write_csv(out / "szenen.csv", scenes_rows)
    write_csv(out / "quests.csv", quests_rows)
    write_csv(out / "hundert.csv", hundert)
    unk = [OrderedDict(typ="szene", id=i, grund=g) for i, g in unknown]
    unk += [OrderedDict(typ="quest", id=q["id"], grund=q["ausloeser_grund"]) for q in quests_rows if q["ausloeser"] == "unbekannt"]
    write_csv(out / "unbekannt.csv", unk)
    print("szenen %d, quests %d, hundert %d, unbekannt %d -> %s" % (len(scenes_rows), len(quests_rows), len(hundert), len(unknown), out))
    if a.check:
        bad = check(fid, ref, scenes_rows, quests_rows, hundert, unknown, ctx)
        if bad:
            print("PRUEFUNG FEHLGESCHLAGEN: " + ", ".join(bad), file=sys.stderr)
            return 1
        print("PRUEFUNG OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
