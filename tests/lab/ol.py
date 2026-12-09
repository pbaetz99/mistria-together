#!/usr/bin/env python3
"""S35 lab cases OL0..OL8 for the place list on the journal map (mod/gml/MpMapList.gml), instance a of a lab.
Run with the lab's env sourced (MISTRIA_LAB), the game running on a save, role off or host (map_list on):
    python3 -I tests/lab/ol.py [case ...] [--shots DIR]
Real mouse input through lab.sh (xdotool); state through the MMAPI probes mp_lab_map_list / mp_lab_map_pad / mp_lab_nodes.
One line per check: PASS or FAIL, name, detail. Exit 1 on any FAIL."""
import json, math, os, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.join(HERE, "..", "..", "tools")
LAB, MM = os.path.join(TOOLS, "lab.sh"), os.path.join(TOOLS, "mmapi.py")
SHOTS = None
fails = 0


def lab(*a):
    return subprocess.run([LAB, a[0], "a", *map(str, a[1:])], capture_output=True, text=True, timeout=60).stdout


def call(fn, *a):
    r = subprocess.run(["python3", "-I", MM, "a", fn, *map(str, a)], capture_output=True, text=True, timeout=60)
    return json.loads(r.stdout).get("result")


def check(name, ok, detail=""):
    global fails
    fails += 0 if ok else 1
    print(("PASS " if ok else "FAIL ") + name + (" - " + str(detail) if detail != "" else ""), flush=True)


def shot(name):
    if SHOTS:
        lab("shot", os.path.join(SHOTS, name + ".png"))


def state():
    s = call("mp_lab_map_list")
    return s if isinstance(s, dict) else {"error": s, "rows": []}


def row(text, kind=None, page=None):
    for r in state()["rows"]:
        k, p, rest = r.split(" ", 2)
        t, cx, cy, en = rest.rsplit(" ", 3)
        if t == text and (kind is None or k == kind) and (page is None or int(p) == page):
            return {"kind": k, "page": int(p), "cx": float(cx), "cy": float(cy), "on": en == "true"}
    return None


TEXEL = int(os.environ.get("OL_TEXEL", "4"))  # window pixels per GUI pixel: 4 at 1920x1080, 3 at 1280x720 (the smallest GUI, 427x240)


def px(v):
    return int(round(v * TEXEL))


def at(gx, gy):
    lab("move", px(gx), px(gy))
    time.sleep(0.4)


def wheel(n, gx, gy, down=True):
    at(gx, gy)
    for _ in range(n):
        subprocess.run(["xdotool", "click", "5" if down else "4"], env={**os.environ, "DISPLAY": open(os.path.join(os.environ["MISTRIA_LAB"], "a/gs.display")).read().strip()})
        time.sleep(0.12)
    time.sleep(0.3)


def open_map(page=None):
    if state().get("error") == "map closed":
        lab("key", "m")
        time.sleep(1.5)
    if page is not None and state().get("page") != page:
        call("mp_lab_map_pad", "page " + str(page))
        time.sleep(0.6)


def close_map():
    if state().get("error") != "map closed":
        lab("key", "m")
        time.sleep(1.5)


def reach(text, kind="place"):
    """Scroll the list with the wheel until the row is inside the viewport; returns the row."""
    for _ in range(40):
        r = row(text, kind)
        h = state().get("host")
        if h is None:
            return None  # no list on the map (the red baseline)
        if r and r["on"] and h[1] + 20 < r["cy"] < h[1] + h[3] - 12:  # the row's middle inside the view, not at its clipped edge
            return r
        wheel(1, h[0] + h[2] / 2, h[1] + 60, down=not (r and r["cy"] < h[1] + 20))
    return row(text, kind)


def click(r):
    lab("click", px(r["cx"]), px(r["cy"]))
    time.sleep(0.6)


def hub_index_of(page, name):
    h = call("mp_lab_map_hubs", page)
    for i, x in enumerate(h["hubs"]):
        if x["t"] == 1 and next((n for n in x["n"] if n != "?"), None) == name:
            return i
    return -1


def grid(n):
    """The game's arrangement of n icons in a hub (MapMenu.gml:199-236), written out here on its own: the slots in child order."""
    box = math.ceil(math.sqrt(n))
    xx, yy, it, out = -5.5 * box, -5.5 * math.ceil(n / max(box, 1)), 0, []
    for _ in range(box):
        if it >= n:
            break
        for _ in range(box):
            if it >= n:
                break
            out.append((xx, yy))
            xx += 11
            it += 1
        xx = -5.5 * min(box, n - it)
        yy += 11
    return out


def slots_ok(page, name):
    """The icons of the hub sit where the game's grid puts them for their own count (the list's arrow takes no slot)."""
    s = call("mp_lab_map_slots", hub_index_of(page, name))
    if not isinstance(s, list):
        return False, s
    want = grid(len(s))
    return len(s) > 0 and all(abs(a[0] - b[0]) < 0.01 and abs(a[1] - b[1]) < 0.01 for a, b in zip(s, want)), "%s want %s" % (s, want)


def ol0():
    """Every named hub of every tab page is a row under its page, every page a header."""
    open_map(32)
    pages = [p for p in call("mp_lab_map_hubs", -1) if str(p) in state()["tabs"]]  # a tab the game leaves out (the Glade without its world mod) has no group
    rows = [r.split(" ", 2) for r in state()["rows"]]
    heads = [int(p) for k, p, _ in rows if k == "page"]
    check("OL0 pages", heads == pages, "headers %s tabs %s" % (heads, pages))
    want, got = [], []
    for p in pages:
        if p == 22 and state()["deep_locked"]:  # the map shows that page locked: its places stay out
            continue
        for x in call("mp_lab_map_hubs", p)["hubs"]:
            if x["t"] == 1:
                n = next((n for n in x["n"] if n != "?"), None)
                if n:
                    want.append((p, n))
    for k, p, rest in rows:
        if k == "place":
            got.append((int(p), rest.rsplit(" ", 3)[0]))
    check("OL0 places", want == got, "%d of %d" % (len(got), len(want)))
    # independent of the list's own rule: every named location of the game (LOCATIONS) that a hub of a tab page holds has a row that reaches it
    locked = state()["deep_locked"]
    miss, nohub, wings = [], [], 0
    for line in call("mp_lab_map_places"):
        i, name, pg, hub, rw = line.split("|")
        pg, hub, rw = int(pg), int(hub), int(rw)
        if str(pg) not in state()["tabs"] or (pg == 22 and locked and int(i) != 22):
            continue
        if hub < 0 and pg != int(i):
            nohub.append(name)  # no hub of the map holds it: the game's map has no spot for it
        elif rw < 0:
            miss.append(name)
        elif pg != int(i) and state()["rows"][rw].split(" ", 2)[2].rsplit(" ", 3)[0] != name:
            wings += 1  # a wing or room of a hub: the hub's row reaches it
    check("OL0 every named place a hub holds has a row", miss == [], "missing %s; %d wings/rooms share their hub's row; no hub on the map for %s" % (miss, wings, nohub))


def ol1():
    """Click Museum in the list: the tab turns to the Narrows and the arrow stands on the museum hub."""
    close_map(); open_map(32)
    shot("ol1-a-before")
    r = reach("Museum")
    check("OL1 row reachable by wheel", bool(r and r["on"]), "" if r else "no list on the map")
    if not r:
        check("OL1 page", False, "no list to click")
        return
    click(r)
    s = state()
    want = "64:%d" % hub_index_of(64, "Museum")
    check("OL1 page", s["page"] == 64, s["page"])
    check("OL1 hub marked", s["hl"] == want and s["pulse"], "%s want %s pulse %s" % (s["hl"], want, s["pulse"]))
    a = s.get("arrow")
    check("OL1 arrow over the hub", bool(a) and abs(a[0] - a[2]) < 10 and 8 < a[3] - a[1] < 40, a)
    shot("ol1-b-after-click")
    ok, d = slots_ok(64, "Museum")
    check("OL1 pins keep their grid while the arrow stands", ok, d)
    at(40, 20)
    time.sleep(3.0)
    check("OL1 blink over", not state()["pulse"] and state()["hl"] == "none")
    ok, d = slots_ok(64, "Museum")
    check("OL1 pins keep their grid after the arrow is gone", ok, d)


def ol2():
    """Over a place: its hub is marked, off it the mark is gone; over a place of another page the tab peeks."""
    close_map(); open_map(84)
    r = reach("Blacksmith's Shop")
    at(r["cx"], r["cy"])
    s = state()
    want = "84:%d" % hub_index_of(84, "Blacksmith's Shop")
    check("OL2 hover marks the hub", s["hl"] == want and not s["pulse"], "%s want %s" % (s["hl"], want))
    shot("ol2-a-hover-hub")
    at(40, 20)
    check("OL2 off the row: mark gone", state()["hl"] == "none")
    r = reach("Museum")
    at(r["cx"], r["cy"])
    s = state()
    check("OL2 other page: tab peeks, no hub mark", s["tab_hl"] == 64 and s["hl"] == "none", "tab %s hl %s" % (s["tab_hl"], s["hl"]))
    shot("ol2-b-hover-other-page")
    at(40, 20)
    check("OL2 tab back", state()["tab_hl"] == -1)


def ol3():
    """The mark of a click blinks for a while, then goes (mouse away); a page name turns to the page without a mark."""
    close_map(); open_map(32)
    click(reach("Tackle Shop"))
    at(40, 20)
    s = state()
    check("OL3 page and blink", s["page"] == 10 and s["pulse"] and s["hl"].startswith("10:"), "%s %s" % (s["page"], s["hl"]))
    time.sleep(3.0)
    s = state()
    check("OL3 blink ends", not s["pulse"] and s["hl"] == "none", "%s %s" % (s["pulse"], s["hl"]))
    click(reach("The Narrows", "page"))
    s = state()
    check("OL3 page name turns the page", s["page"] == 64 and s["hl"] == "none", "%s %s" % (s["page"], s["hl"]))


def ol4():
    """Scrolling: the wheel reaches the last row and comes back; the page's own group starts at the top."""
    close_map(); open_map(32)
    s0 = state()["scroll"]
    last = state()["rows"][-1].split(" ", 2)[2].rsplit(" ", 3)[0]
    r = reach(last, "page")
    check("OL4 wheel reaches the last row", bool(r and r["on"]), last)
    check("OL4 scrolled", state()["scroll"] > s0, "%s -> %s" % (s0, state()["scroll"]))
    wheel(40, state()["host"][0] + 60, state()["host"][1] + 60, down=False)
    check("OL4 and back", state()["scroll"] <= s0 + 1, state()["scroll"])
    call("mp_lab_map_pad", "page 10")
    time.sleep(0.6)
    r = row("The Beach", "page")
    h = state()["host"]
    check("OL4 own group in view after a page change", bool(r) and r["on"] and h[1] < r["cy"] < h[1] + h[3], r)


def ol5():
    """Pad path without a pad: the secondary button opens the pilot, down moves, the tap picks, back returns."""
    close_map(); open_map(32)
    call("mp_lab_map_pad", "gamepad")
    time.sleep(0.3)
    call("mp_lab_map_pad", "key")  # the secondary button on an open, unfocused list: the pilot
    time.sleep(0.4)
    s = state()
    check("OL5 focus", s["focus"], s["focus"])
    for _ in range(3):
        call("mp_lab_map_pad", "down")
        time.sleep(0.3)
    s = state()
    check("OL5 pilot row hovered, mark on its hub or tab", s["hl"] != "none" or s["tab_hl"] != -1, "hl %s tab %s" % (s["hl"], s["tab_hl"]))
    shot("ol5-a-pad-focus")
    idx = [i for i, r in enumerate(state()["rows"]) if r.split(" ", 2)[2].startswith("Museum ")][0]
    call("mp_lab_map_pad", "tap %d" % idx)
    time.sleep(0.6)
    s = state()
    check("OL5 tap picks, focus returns to the map", s["page"] == 64 and not s["focus"] and s["pulse"], "page %s focus %s pulse %s" % (s["page"], s["focus"], s["pulse"]))
    call("mp_lab_map_pad", "kbm")


def ol5k():
    """The keyboard path with real keys: Q takes the list, Down moves, the page stays, E picks, Q again folds, Escape gives it back."""
    close_map(); open_map(32)
    lab("key", "q"); time.sleep(0.5)
    check("OL5k Q: the list has the pilot", state()["focus"])
    for _ in range(3):
        lab("key", "Down"); time.sleep(0.35)
    s = state()
    check("OL5k Down x3: page unchanged, pilot moved", s["page"] == 32 and (s["hl"] != "none" or s["tab_hl"] != -1), "page %s hl %s tab %s" % (s["page"], s["hl"], s["tab_hl"]))
    shot("ol5k-a-keyboard-focus")
    lab("key", "Escape"); time.sleep(0.5)
    lab("key", "q"); time.sleep(0.5)
    lab("key", "Right"); time.sleep(0.4)
    check("OL5k Right jumps to the next page name", state()["tab_hl"] == 84, state()["tab_hl"])
    lab("key", "Left"); time.sleep(0.4)
    check("OL5k Left jumps back to the page's own name", state()["tab_hl"] == -1 and state()["page"] == 32, "tab %s page %s" % (state()["tab_hl"], state()["page"]))
    lab("key", "Escape"); time.sleep(0.5)
    s = state()
    check("OL5k Escape: list gives the pilot back, map stays open", s.get("focus") is False and "rows" in s, s.get("focus"))
    lab("key", "q"); time.sleep(0.4)
    for _ in range(2):
        lab("key", "Down"); time.sleep(0.35)
    lab("key", "e"); time.sleep(0.8)  # row 2 of 0..: the Mistria page name -> its page
    s = state()
    check("OL5k E picks the row under the pilot", s["page"] == 84 and not s["focus"], "page %s focus %s" % (s["page"], s["focus"]))
    lab("key", "q"); time.sleep(0.4)
    lab("key", "q"); time.sleep(0.4)
    check("OL5k Q Q: focus, then fold", not state()["open"], state()["open"])
    lab("key", "q"); time.sleep(0.4)
    check("OL5k Q: open again", state()["open"])


def ol6():
    """Fold and unfold with the bar; the fold lasts over a close and reopen; with map_list false no list."""
    close_map(); open_map(32)
    b = state()["bar"]
    lab("click", px(b[0] + 30), px(b[1] + 6)); time.sleep(0.6)
    s = state()
    check("OL6 fold", not s["open"] and not row("Home", "place")["on"], s["open"])
    shot("ol6-a-folded")
    close_map(); open_map(32)
    check("OL6 fold lasts", not state()["open"])
    b = state()["bar"]
    lab("click", px(b[0] + 30), px(b[1] + 6)); time.sleep(0.6)
    check("OL6 unfold", state()["open"] and row("Home", "place")["on"])
    check("OL6 a mouse unfold does not take the pilot", state()["focus"] is False, state()["focus"])
    lab("key", "Escape"); time.sleep(1.5)
    check("OL6 Escape after a mouse unfold closes the map", state().get("error") == "map closed", state().get("error"))
    open_map(32)
    close_map()
    call("mp_lab_map_switch", "map_list", "false")
    open_map(32)
    check("OL6 map_list false: no list", state().get("error") == "no list", state().get("error"))
    close_map()
    call("mp_lab_map_switch", "map_list", "true")
    open_map(32)
    check("OL6 map_list true again", "rows" in state() and state()["rows"] != [])


def ol7():
    """50 times open and close: the node count after is the node count before."""
    close_map(); time.sleep(1.0)
    n0 = call("mp_lab_nodes")
    for _ in range(50):
        lab("key", "m"); time.sleep(0.5)
        lab("key", "m"); time.sleep(0.5)
    time.sleep(1.5)
    n1 = call("mp_lab_nodes")
    check("OL7 50x open/close, nodes", n1 == n0, "%s -> %s" % (n0, n1))
    open_map(32)
    check("OL7 list still there", state().get("failed") is False and len(state()["rows"]) > 0)


def ol8():
    """The open panel against the page's hubs and page arrows, every tab page: no named place under it; icons and arrows under it are told."""
    close_map(); open_map(32)
    named, occ, arrows, total = 0, 0, 0, 0
    for pg in [int(t) for t in state()["tabs"]]:
        call("mp_lab_map_pad", "page %d" % pg)
        time.sleep(1.0)  # the side is judged again some frames after the page change
        g, h = call("mp_lab_map_geo"), state()["host"]
        cov = [x for x in g["hubs"] if h[0] - 6 < x[0] < h[0] + h[2] + 6 and h[1] - 6 < x[1] < h[1] + h[3] + 6]
        arr = [n for n in ("west_arrow", "east_arrow", "north_arrow", "south_arrow") if g[n][4] > 0 and g[n][0] < h[0] + h[2] and g[n][0] + g[n][2] > h[0] and g[n][1] < h[1] + h[3] and g[n][1] + g[n][3] > h[1]]
        nn, oo = len([x for x in cov if x[2] == 1]), len([x for x in cov if x[3] > 0])
        print("INFO page %d side %s: %d named hubs, %d hubs with icons under the panel (of %d), page arrows under it %s" % (pg, state()["side"], nn, oo, len(g["hubs"]), arr), flush=True)
        named += nn
        occ += oo
        arrows += len(arr)
        total += len([x for x in g["hubs"] if x[2] == 1])
    check("OL8 no named place under the open panel", named == 0, "%d of %d named hubs; %d hubs with icons and %d page arrows under it (fold the list to free them)" % (named, total, occ, arrows))


def ol9():
    """Found with one input: after the page's own tab, each row is in view without scrolling (its middle band, the last page name sits flush with the panel edge) (tab click + row click = two inputs)."""
    close_map(); open_map(32)
    bad, n = [], 0
    names = [(r.split(" ", 2)[0], int(r.split(" ", 2)[1]), r.split(" ", 2)[2].rsplit(" ", 3)[0]) for r in state()["rows"]]
    for kind, pg, name in names:
        call("mp_lab_map_pad", "page %d" % pg)  # the tab's own handler
        time.sleep(0.4)
        r, h = row(name, kind, pg), state()["host"]
        n += 1
        if not (r and r["on"] and r["cy"] - 3 >= h[1] + 13 and r["cy"] + 3 <= h[1] + h[3]):
            bad.append("%s/%s" % (pg, name))
    check("OL9 every row is in view after its page's tab", bad == [], "%d rows, not in view: %s" % (n, bad))


GOLD, GREEN, WHITE = "2666475", "5286436", "16777215"


def pins():
    return call("mp_lab_map_pins")


def tab(p):
    return next(t for t in pins()["tabs"] if t.startswith("%d:" % p)).split(":")[1]


def console(line):
    close_map()
    lab("cmd", line)
    time.sleep(1.0)


def z1():
    """S34 regression with the list present: fixed pins, a quest goal pin, the gold tab tint, the switch (Z1, Z2, Z5, Z7)."""
    close_map(); open_map(64)
    check("Z1 museum pin (fixed)", any("museum" in h for h in pins()["hubs"]), pins()["hubs"])
    close_map(); open_map(84)
    check("Z2 smithy pin (fixed)", any("smith" in h for h in pins()["hubs"]), pins()["hubs"])
    console("quest start museum_donation_wanted")
    open_map(64)
    check("Z1 quest pin at the museum hub", any("quest" in h and "museum" in h for h in pins()["hubs"]), pins()["hubs"])
    shot("z1-a-narrows-quest-pin-with-list")
    r = reach("Museum")
    at(r["cx"], r["cy"])
    ok, d = slots_ok(64, "Museum")
    check("Z1 two pins keep their grid under the arrow", ok, d)
    at(40, 20)
    ok, d = slots_ok(64, "Museum")
    check("Z1 two pins keep their grid after it", ok, d)
    close_map()
    console("quest start unlocking_the_mines_pt_1")
    open_map(64)
    check("Z3 two goals in one hub: one pin, plate with (+1)", any("(+1)" in h and h.count("quest") == 1 for h in pins()["hubs"]), pins()["hubs"])
    shot("z3-narrows-two-goals")
    call("mp_lab_map_pad", "page 32")
    time.sleep(0.6)
    check("Z5 tab of the page with the goal is gold on another page", tab(64) == GOLD, tab(64))
    check("Z5 list unharmed (no failure)", state()["failed"] is False)
    shot("z5-b-farm-gold-tab-with-list")
    close_map()
    call("mp_lab_map_switch", "map_markers", "false")
    open_map(64)
    check("Z7 map_markers false: no pins, list still there", pins()["hubs"] == [] and len(state()["rows"]) > 0, pins()["hubs"])
    call("mp_lab_map_pad", "page 32")
    time.sleep(0.6)
    check("Z7 tab not tinted", tab(64) != GOLD, tab(64))
    close_map()
    call("mp_lab_map_switch", "map_markers", "true")


def z4():
    """The goal villager moves: the pin follows after the map is opened again."""
    close_map(); open_map(84)
    before = [h for h in pins()["hubs"] if "quest" in h]
    close_map()
    call("mp_lab_clock_jump", 19, 0)
    time.sleep(3)
    open_map(84)
    after = [h for h in pins()["hubs"] if "quest" in h]
    check("Z4 villager goal pin moves with the villager", before != after and len(after) > 0, "%s -> %s" % (before, after))


def cost():
    open_map(32)
    r = call("mp_lab_map_cost", 20)
    print("COST", r)
    check("COST attach under 2 ms", r["attach_us"] < 2000 and r["entries_us"] < 2000, r)


CASES = {"z1": z1, "z4": z4, "cost": cost, "ol0": ol0, "ol1": ol1, "ol2": ol2, "ol3": ol3, "ol4": ol4, "ol5": ol5, "ol5k": ol5k, "ol6": ol6, "ol7": ol7, "ol8": ol8, "ol9": ol9}

if __name__ == "__main__":
    args = sys.argv[1:]
    if "--shots" in args:
        i = args.index("--shots")
        SHOTS = args[i + 1]
        os.makedirs(SHOTS, exist_ok=True)
        del args[i:i + 2]
    for c in (args or list(CASES)):
        print("== " + c, flush=True)
        CASES[c.lower()]()
    close_map()
    sys.exit(1 if fails else 0)
