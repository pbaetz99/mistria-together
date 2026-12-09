#!/usr/bin/env python3
"""Stresslauf Herz-Szenen mit Holen der Partnerin (tests/lab/TESTS.md, Fälle HH1a bis HH7; Spur s27a, Auflage aus Tor E15).

Voraussetzung: Labor läuft (tools/lab-up.sh: a = Host, b = Joinerin, Debug-Agent an, Bewohner-Sync an) und die Laborumgebung ist geladen
(MISTRIA_LAB, MISTRIA_LAB_HOME, MISTRIA_GAME, MISTRIA_LAB_PORT, MISTRIA_RELAY; labguard.sh prüft sie). Das Labor vorher sichern, danach zurückspielen.
Aufruf:  tests/lab/hh.py <Fall> [Wiederholungen]      z. B. hh.py HH1a 5      Fälle: HH1a HH1b HH2a HH2b HH3a HH3b HH4 HH5 HH6 HH7
Umgebung: OUT (Ordner für die Ergebniszeilen hh.jsonl), PHOTOS (Ordner für Fotos der ersten Wiederholung je Fall).
Je Wiederholung: Herz-Stufe (`npc set_heart_level`), Quest (`quest start`), Szene und Quest zurücksetzen, die Wartende betritt den Quest-Bereich
(`goto <raum>`, der echte Auslöser des Spiels), die Partnerin steht je Fall woanders; Annahme, Ablehnen oder „Play alone“; die Szene wird bis zum
Ende durchgeklickt. Ergebnis je Wiederholung PASS oder FAIL(Grund); Abbruch des Laufs, sobald ein Spiel stirbt (Logs werden gesichert).
"""
import json, os, re, subprocess, sys, time

LAB = os.environ["MISTRIA_LAB"]
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
T = os.path.join(ROOT, "tools", "lab.sh")
OUT = os.environ.get("OUT", os.path.join(LAB, "s27a-out"))
PHOTOS = os.environ.get("PHOTOS", "")
BENIGN = ("steam.rs:46",  # the lab has no Steam: every start logs this line
          "Fish.gml:370")  # the game's own fish spawner (HH2b 5 at 7:55pm, HH3a 3 at 12:00pm); the same line stands in tests/lab/runs/2026-12-06-spiel-mine.md:127 without the mod involved
# After S27 (Tor E15 b) values and flags change only for the triggering player (the waiting one): HH_RULE=s27 expects exactly that. "heute" = both sides alike.
RULE = os.environ.get("HH_RULE", "heute")
BAD = re.compile(r"ERROR|panic|assert|crash|Location database mismatch|lost our path|unhandled|runtime error", re.I)
NPCS = {  # tier -> (npc, quest, room, scene)
    2: [("hayden", "a_get_together", "haydens_house", "hayden_two_hearts"),
        ("celine", "the_unusual_seed", "celines_room", "celine_two_hearts"),
        ("reina", "pie_in_the_sky", "inn", "reina_two_hearts")],
    4: [("adeline", "a_rewarding_choice", "adelines_office", "adeline_four_hearts"),
        ("celine", "water_and_soil", "celines_room", "celine_four_hearts"),
        ("reina", "shopping_buddy", "general_store_store", "reina_four_hearts")],
    6: [("celine", "a_change_of_greenery", "celines_room", "celine_six_hearts"),
        ("reina", "farm_fresh_sous_chef", "inn", "reina_six_hearts"),
        ("hayden", "real_fine_day", "general_store_store", "hayden_six_hearts")],
}
# case -> (tier, who waits: a, b or alt, where the partner stands, what happens with the offer)
CASES = {
    "HH1a": (2, "a", "farm", "accept"), "HH1b": (2, "b", "farm", "accept"),
    "HH2a": (4, "a", "farm", "accept"), "HH2b": (4, "b", "farm", "accept"),
    "HH3a": (6, "a", "farm", "accept"), "HH3b": (6, "b", "farm", "accept"),
    "HH4": (4, "alt", "mine", "accept"), "HH5": (2, "alt", "menu", "accept"),
    "HH6": (6, "alt", "farm", "later"), "HH7": (4, "alt", "farm", "alone"),
}


class Fail(Exception):
    pass


def sh(*a, timeout=30):
    return subprocess.run(a, capture_output=True, text=True, timeout=timeout)


def call(inst, fn, *args):
    """MMAPI debug agent (as tools/mmapi.py): the result of fn, 'ERR:..' on an error, None without an answer."""
    d = os.path.join(LAB, inst, "data/FieldsOfMistria/mod_data/mmapi")
    ctl, st = os.path.join(d, "control.json"), os.path.join(d, "state.json")
    rev = (json.load(open(ctl)).get("rev", 0) + 1) if os.path.exists(ctl) else 1
    conv = [True if v == "true" else False if v == "false" else v for v in args]
    json.dump({"rev": rev, "emit": True, "commands": [{"op": "call", "fn": fn, "args": conv}]}, open(ctl + ".tmp", "w"))
    os.replace(ctl + ".tmp", ctl)
    for _ in range(80):
        time.sleep(0.1)
        try:
            s = json.load(open(st))
        except (OSError, ValueError):
            continue
        if s.get("applied_rev", 0) >= rev:
            lc = s.get("last_call") or {}
            return lc.get("result") if "result" in lc else "ERR:" + str(lc.get("error"))[:120]
    return None


def key(inst, *k):
    sh(T, "key", inst, *k)


def cmd(inst, line):
    sh(T, "cmd", inst, line)
    time.sleep(0.8)


def log_path(inst):
    return os.path.join(LAB, inst, "data/FieldsOfMistria/log.txt")


def log_len(inst):
    with open(log_path(inst), "rb") as f:
        return len(f.read())


def log_since(inst, off):
    with open(log_path(inst), "rb") as f:
        f.seek(off)
        return f.read().decode("utf-8", "replace").splitlines()


def alive():
    return all(sh(T, "win", i).stdout.strip() for i in "ab")


def snap(i, npc, quest, sc):
    """What a scene can change: hearts of the villager, gold, renown, bag, scene and quest flags, and the villager sync counters."""
    r = {"hp": (call(i, "mp_lab_npc", npc) or {}).get("hp"), "bag": sorted(call(i, "mp_lab_bag") or [])}
    r.update({k: v for k, v in (call(i, "mp_lab_story", sc, quest, "", "") or {}).items() if k in ("gold", "renown", "seen", "done")})
    r["st"] = {k: v for k, v in (call(i, "mp_lab_npc_stats") or {}).items() if k in ("ok", "fails", "adoptions", "resets", "walked_out")}
    return r


def where(i):
    r = call(i, "mp_lab_where")
    return r if isinstance(r, dict) else {}


def intro(i):
    r = call(i, "mp_lab_intro")
    return r if isinstance(r, dict) else {}


def pres(i):
    r = call(i, "mp_lab_presence")
    return (r or {}).get("tp", {}) if isinstance(r, dict) else {}


def clock_h(i):
    m = re.match(r"(\d+):(\d+)(am|pm)", str(where(i).get("clock", "")))
    if not m:
        return None
    h = int(m.group(1)) % 12 + (12 if m.group(3) == "pm" else 0)
    return h + int(m.group(2)) / 60


def settle(i):
    """Close what a scene's end leaves open (reward popup, menu, a talk the e key opened next to a villager)."""
    for k in range(40):
        if where(i).get("pause", 0) == 0:
            return True
        key(i, "Escape")
        time.sleep(1)
        if k % 3 == 2:
            for x in ("1122", "962"):  # the tutorial popup of the first mine visit (several pages, "Next") ignores Escape and e
                sh(T, "click", i, x, "898")
                time.sleep(0.7)
        if k >= 1:
            key(i, "e")
            time.sleep(0.5)
    return where(i).get("pause", 0) == 0


def go(i, place):
    call(i, "mp_lab_goto_name", place)
    for _ in range(30):
        time.sleep(0.5)
        r = call(i, "mp_lab_at", place)
        if isinstance(r, dict) and r.get("at"):
            time.sleep(1)
            return True
    return False


def out_json(i):
    try:
        return json.load(open(os.path.join(LAB, i, "data/FieldsOfMistria/momi_mp/out.json")))
    except (OSError, ValueError):
        return {}


def next_day():
    c0 = out_json("a").get("cal", 0)
    cmd("a", "clock jump 25 55")
    for _ in range(45):
        time.sleep(2)
        if out_json("a").get("zz") and out_json("b").get("zz"):
            break
    else:
        raise Fail("Tageswechsel: kein Umfallen")
    for _ in range(30):
        time.sleep(3)
        key("a", "e"), key("b", "e")
        if out_json("a").get("cal", 0) > c0 and out_json("b").get("cal", 0) > c0 and not out_json("a").get("zz") and not out_json("b").get("zz"):
            break
    time.sleep(6)
    key("a", "e"), key("b", "e")
    time.sleep(2)
    for i in "ab":
        settle(i)
    cmd("a", "clock jump 9 0")
    time.sleep(3)


def photo(tag, *insts):
    if not PHOTOS:
        return
    os.makedirs(PHOTOS, exist_ok=True)
    for i in insts:
        png = os.path.join(PHOTOS, tag + "-" + i + ".png")
        if sh(T, "shot", i, png).returncode == 0:
            sh("magick", png, "-quality", "72", png[:-4] + ".jpg")
            os.remove(png)


def poll(fn, secs, step=1.0):
    t0 = time.time()
    while time.time() - t0 < secs:
        v = fn()
        if v:
            return time.time() - t0
        time.sleep(step)
    return None


def scene_end(sc, solo_side=None, limit=420):
    """Click through the lines until no scene runs on either side. Hang = no line counter change on a running side for 60 s."""
    t0, last, tn = time.time(), None, time.time()
    while time.time() - t0 < limit:
        ia, ib = intro("a"), intro("b")
        if not ia.get("sc") and not ib.get("sc"):
            time.sleep(3)
            ia, ib = intro("a"), intro("b")
            if not ia.get("sc") and not ib.get("sc"):
                return time.time() - t0
        cur = (ia.get("n"), ib.get("n"), ia.get("sc"), ib.get("sc"))
        if cur != last:
            last, tn = cur, time.time()
        elif time.time() - tn > 60:
            raise Fail("Hänger: kein Fortschritt der Szene über 60 s (%s)" % (cur,))
        if solo_side:  # only the player who plays alone gets keys; the other side must stay idle
            sh(T, "click", solo_side, "1360", "576")
            key(solo_side, "e")
        else:
            sh(T, "click", "a", "1360", "576")
            sh(T, "click", "b", "1360", "576")
            key("a", "e"), key("b", "e")
        time.sleep(1)
    raise Fail("Szene endet nicht in %d s" % limit)


def run_rep(case, n, ctx):
    tier, side, ppos, act = CASES[case]
    npc, quest, room, sc = NPCS[tier][n % 3]
    w = side if side in "ab" else "ab"[n % 2]  # the waiting player
    p = "b" if w == "a" else "a"  # the partner who is fetched
    res = {"case": case, "rep": n + 1, "npc": npc, "tier": tier, "scene": sc, "room": room, "waits": w, "partner_at": ppos, "act": act}
    offs = {i: log_len(i) for i in "ab"}
    tp = ""
    try:
        if not alive():
            raise Fail("Spiel weg vor der Wiederholung")
        h = clock_h("a")
        if h is not None and (h >= 20 or h < 6.5):
            # never jump the clock through a running scene: the day ends under it and the game dies in Std.gml:496 (seen 09.12.2026 on b after a red rep left a scene open)
            if poll(lambda: not intro("a").get("sc") and not intro("b").get("sc"), 90) is None:
                res["abort"] = True
                raise Fail("Szene läuft noch vor dem Tageswechsel (kein Uhrsprung)")
            next_day()
        # reset: both on the farm, scene and quest forgotten, hearts and quest set up
        for i in "ab":
            if not settle(i):
                raise Fail("Menü bleibt offen bei " + i)
            call(i, "mp_lab_god", "false")
            if not go(i, "farm"):
                raise Fail("Hof nicht erreicht bei " + i)
            call(i, "mp_lab_unsee", sc)
            call(i, "mp_lab_fact_write", "cutscene_seen_" + sc, 0, "native")  # a stale 1 hides the arrival of the fact the partner adopts the scene from
            for q in sorted({x[1] for t in NPCS.values() for x in t if x[0] == npc}):  # a quest of another tier left active by an aborted rep would fire its own scene in the same room
                call(i, "mp_lab_qreset", q)
        for i in "ab":
            cmd(i, "npc set_heart_level %s %d" % (npc, tier))
        cmd("a", "quest start " + quest)
        for _ in range(10):
            if all((call(i, "mp_lab_qstat", quest) or {}).get("active") for i in "ab"):
                break
            time.sleep(1)
        else:
            raise Fail("Quest nicht aktiv auf beiden")
        before = {i: snap(i, npc, quest, sc) for i in "ab"}
        res["hearts"] = [before[i]["hp"] for i in "ab"]
        # the partner's place
        if ppos == "mine":
            call(p, "mp_lab_mine_enter"), call(p, "mp_lab_god", "true")
            time.sleep(6)
            res["partner_loc_mine"] = where(p).get("loc")
        elif ppos == "menu":
            key(p, "Escape")
            time.sleep(1.5)
            res["menu_pause"] = where(p).get("pause")
        # trigger: the waiting player enters the quest area
        t0 = time.time()
        cmd(w, "goto " + room)
        tp_w = lambda: (intro(w).get("qh") or intro(w).get("wait") or intro(w).get("sw")) and True
        t_hold = poll(tp_w, 25)
        res["t_hold_s"] = None if t_hold is None else round(t_hold + 0.8, 1)
        if t_hold is None:
            raise Fail("Wartende hält die Szene nicht (kein qh, wait oder sw)")
        loc_p0 = where(p).get("loc")
        if ppos == "mine":
            time.sleep(12)
            tp = pres(p)
            res["offer_in_mine"] = {"shown": tp.get("shown"), "open": tp.get("open")}
            res["partner_loc_after"] = where(p).get("loc")
            res["mine_pause"] = where(p).get("pause")  # != 0: the first-visit tutorial popup of the mine is open and holds the offer back like any menu
            if res["partner_loc_after"] != loc_p0:
                res["note"] = "Partnerin wurde in der Mine bewegt"
            photo("%s-mine-%d" % (case, n + 1), p) if res["mine_pause"] else None
            settle(p)
            call(p, "mp_lab_god", "false")
            if not go(p, "farm"):
                raise Fail("Partnerin kommt nicht aus der Mine")
        elif ppos == "menu":
            time.sleep(12)
            tp = pres(p)
            res["offer_with_menu_open"] = {"shown": tp.get("shown"), "open": tp.get("open")}
            if tp.get("open"):
                res["note"] = "Angebot trotz offenem Menü"
            key(p, "Escape")
            time.sleep(1)
        t_off = poll(lambda: (pres(p).get("open")), 30)
        res["t_offer_s"] = None if t_off is None else round(t_off, 1)
        if t_off is None:
            t_late = poll(lambda: pres(p).get("open"), 90)  # does it come at all? (a hang is no offer for 120 s)
            res["late_offer_s"] = None if t_late is None else round(30 + t_late)
            raise Fail("kein Angebot bei der Partnerin in 30 s (%s)" % ("kommt nach %s s" % res["late_offer_s"] if t_late is not None else "auch nach 120 s nicht"))
        if ctx["first"]:
            photo("%s-angebot" % case, p, w)
        if act == "accept":
            loc_w = where(w).get("loc")
            key(p, "e")
        elif act == "later":
            key(p, "Escape")
            time.sleep(10)
            if intro("a").get("sc") or intro("b").get("sc"):
                raise Fail("Szene startete trotz Ablehnen")
            if where(p).get("loc") != loc_p0 and loc_p0 is not None:
                raise Fail("Partnerin sprang trotz Ablehnen")
            if not (intro(w).get("qh") or intro(w).get("wait") or intro(w).get("sw")):
                raise Fail("Wartende wartet nach Ablehnen nicht mehr")
            cmd(p, "goto " + room)
        else:  # alone: the waiting player's window "Play this scene alone?" comes after about 15 s
            t_pop = poll(lambda: intro(w).get("solo_pop"), 45)
            if t_pop is None:
                raise Fail("kein Fenster Play alone bei der Wartenden in 45 s")
            res["t_popup_s"] = round(t_pop, 1)
            if ctx["first"]:
                photo("%s-popup" % case, w)
            sh(T, "click", w, "1140", "690")  # the "Play alone" button (the focus order of the keys varies with the input mode)
            time.sleep(2)
            if not intro(w).get("solo") and not intro(w).get("sc") and intro(w).get("solo_pop"):
                key(w, "Right"), time.sleep(0.5), key(w, "e"), time.sleep(2)
            if not intro(w).get("solo") and not intro(w).get("sc"):
                raise Fail("Play alone nicht gewählt (solo leer)")
        # start on both (or only on the waiting player)
        want = [w] if act == "alone" else ["a", "b"]
        t_st = poll(lambda: all(intro(i).get("sc") for i in want), 40)
        if t_st is None:
            seen_at40 = {i: intro(i).get("sc") for i in "ab"}
            t_late = poll(lambda: all(intro(i).get("sc") for i in want), 80)  # does the waiting side start later, or is it stuck (hang = 120 s)?
            res["late_start_s"] = None if t_late is None else round(40 + t_late)
            raise Fail("Szene startet nicht in 40 s (%s; %s)" % (seen_at40, "später nach %s s" % res["late_start_s"] if t_late is not None else "auch nach 120 s nicht"))
        res["t_start_s"] = round(t_st, 1)
        if act != "alone":
            wa, wp = where(w), where(p)
            res["same_room"] = wa.get("loc") == wp.get("loc")
            res["arrival_cells"] = [wa.get("tx"), wa.get("ty"), wp.get("tx"), wp.get("ty")]
            if not res["same_room"]:
                raise Fail("Partnerin nicht im Raum der Wartenden")
        if ctx["first"]:
            time.sleep(3)
            photo("%s-szene" % case, "a", "b")
        res["t_scene_s"] = round(scene_end(sc, w if act == "alone" else None), 1)
        for i in "ab":
            settle(i)
        # result: seen and quest done where the rule says, the scene ran once where it should, nothing new in the logs
        mine = {w} if RULE == "s27" else {"a", "b"}  # who must have seen the scene and finished the quest
        for i in "ab":
            for _ in range(15):  # the scene reaches the other side as a fact: allow the next send interval
                s = call(i, "mp_lab_story", sc, quest, "", "") or {}
                if bool(s.get("seen")) == (i in mine):
                    break
                time.sleep(1)
            if bool(s.get("seen")) != (i in mine):
                raise Fail("Szene bei %s %sgesehen gebucht" % (i, "nicht " if i in mine else ""))
            if i in mine and not s.get("done"):
                raise Fail("Quest nicht erledigt bei " + i)
        time.sleep(8)  # hearts and gold reach the other side with the next send interval
        after = {i: snap(i, npc, quest, sc) for i in "ab"}
        res["delta"] = {i: {"hp": after[i]["hp"] - before[i]["hp"], "gold": after[i]["gold"] - before[i]["gold"],
                            "bag": [x for x in after[i]["bag"] if x not in before[i]["bag"]] + ["-" + x for x in before[i]["bag"] if x not in after[i]["bag"]]} for i in "ab"}
        res["npc_st"] = {i: [before[i]["st"], after[i]["st"]] for i in "ab"}
        if RULE == "s27" and res["delta"][p]["hp"] != 0:
            raise Fail("Herzpunkte der Partnerin änderten sich nach S27-Regel: %s" % res["delta"][p]["hp"])
        if RULE != "s27" and after["a"]["hp"] != after["b"]["hp"]:
            res.setdefault("note", "Herzpunkte beider Seiten verschieden: %s/%s" % (after["a"]["hp"], after["b"]["hp"]))
        runs = {i: sum(1 for l in log_since(i, offs[i]) if "Running mist scene: " + sc in l) for i in "ab"}
        res["runs"] = runs
        exp = {w: 1, p: 0} if act == "alone" else {"a": 1, "b": 1}
        if runs != exp:
            raise Fail("Szenenläufe %s statt %s" % (runs, exp))
        for i in "ab":
            for l in log_since(i, offs[i]):
                if BAD.search(l) and not any(b in l for b in BENIGN):
                    res.setdefault("log_hits", []).append("%s: %s" % (i, l.strip()[:200]))
        if res.get("log_hits"):
            raise Fail("neue Fehlerzeilen im Log")
        for i in "ab":  # the villager sync must not have failed during the scene (fails is a counter of failed rows)
            if (after[i]["st"].get("fails") or 0) > (before[i]["st"].get("fails") or 0):
                raise Fail("Bewohner-Sync fails gestiegen bei %s: %s -> %s" % (i, before[i]["st"].get("fails"), after[i]["st"].get("fails")))
        if not alive():
            raise Fail("Spiel weg nach der Wiederholung")
        res["result"] = "PASS"
    except Fail as e:
        res["result"] = "FAIL"
        res["why"] = str(e)
        res["alive"] = alive()
        for i in "ab":
            res["intro_" + i] = {k: v for k, v in intro(i).items() if v not in (None, "", False)}
            res["tp_" + i] = pres(i)
        for i in "ab":
            res.setdefault("log_tail_" + i, [l.strip()[:200] for l in log_since(i, offs[i]) if l.strip()][-8:])
        photo("%s-rot-%d" % (case, n + 1), "a", "b")
    return res


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in CASES:
        sys.exit(__doc__)
    case, reps = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 5
    os.makedirs(OUT, exist_ok=True)
    for n in range(reps):
        t0 = time.time()
        r = run_rep(case, n, {"first": n == 0})
        r["secs"] = round(time.time() - t0)
        with open(os.path.join(OUT, "hh.jsonl"), "a") as f:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(case, n + 1, r["result"], r.get("why", ""), "t_offer=%s t_scene=%s" % (r.get("t_offer_s"), r.get("t_scene_s")), flush=True)
        if r["result"] == "FAIL" and not r.get("alive", True):
            print("Spiel gestorben: Lauf abgebrochen", flush=True)
            sys.exit(3)
        if r.get("abort"):
            print("Szene offen: Lauf abgebrochen (Labor neu starten)", flush=True)
            sys.exit(4)


if __name__ == "__main__":
    main()
