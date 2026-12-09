#!/usr/bin/env python3
"""One lab case (S37): a quest or a scene from the matrix in one of four constellations, checked by rules.

    fall.py <key> <H|J|B|F> [--frisch] [--paket NAME]      key: q:<quest>, s:<scene>, brett:<quest> or a unique bare id
    fall.py --grund-sichern                                take the current saves of a and b as the base state

H host triggers, the joiner is connected and elsewhere; J the joiner triggers, the host elsewhere; B both in the same room;
F the joiner is not connected (her relay is stopped), the host triggers, she joins afterwards.
Needs MISTRIA_LAB (and the other lab variables, see tools/lab.sh); never runs without it (plan 2.2, it would hit lab 1).
Triggers are the game's own paths: entering the quest area (goto), a cutscene trigger object (mp_lab_trigger),
request_scene as talks/tablets/festivals use it (mp_lab_due), run_scene for dates (mp_lab_due direct). Never `mist run`
(it skips the mod's wait) and never farm_introduction (crashes the original game). No goto between pass-out and new day.
With --paket the result row goes to tests/lab/inventur/ergebnis/<paket>.csv and a red case to tests/lab/funde/<paket>.md.
Exit: 0 gruen, 1 rot, 2 offen or na, 3 lab not usable.
"""
import csv, json, os, re, signal, subprocess, sys, time, tomllib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # python -I leaves the script folder out
from inv_check import ERROR as FEHLER  # S06: the one definition of a new error line (game, mod, relay)
REPO = HERE.parents[1]
INV = HERE / "inventur"
LABSH, MMAPI, LABUP = REPO / "tools/lab.sh", REPO / "tools/mmapi.py", REPO / "tools/lab-up.sh"
REF = Path(os.environ.get("MISTRIA_REF", os.path.expanduser("~/.cache/mistria-ref/build-25915137/assets")))
WARTE_MAX = 60          # s: a wait must show a way out (offer to the partner, "Play alone") within this
SZENE_MAX = 300         # s: one scene case, trigger to end on both sides
FREI_GB = 8             # GB available memory before the games start (swarm rule)
CHOICE_XY = (1360, 690) # last choice of a scene dialogue (measured 08.12.2026, full 1920x1080); a click there also advances
BUSCH = {"wild_berries": (27, 26, 38, 3)}  # item: location, cell x, cell y, yield (TESTS.md, berry bush cases BB1 to BB4)
ANSI = re.compile(r"\x1b\[[0-9;]*m")
# Errors of the original game seen in the lab without a mod cause (reports s05-lab, merge55: vanilla throws); they do not
# make a case red (Fish.gml:411: fish spawner without fish, probe 09.12.2026 march_two_hearts H). shortcut: matched by file:line only, when a mod change starts to cause one of them it hides; S43 rechecks.
VANILLA = re.compile(r"Fish\.gml:(370|411)|Std\.gml:(403|272)|Archaeology\.gml:198|steam\.rs:46")
MODRAHMEN = re.compile(r"mistria_together_multiplayer/(?!MpLab\.gml)")  # a frame of the mod (not the lab helper) in a backtrace
INTERPRETER = re.compile(r"GameplaySystems/Mist/(MistRuntime|Callable)\.gml")  # the scene interpreter of the original game
TICK = re.compile(r"diag tick: .*")  # the mod's own report: a tick above MP_DIAG_TICK_MAX_US (MpDiag.gml), outside room change and new day
JOBMAX = re.compile(r"\w+ \d+/(\d+) us")  # "top f_all 294/1263 us": average/max of the costliest jobs
TICK_MAX_US = 50000  # MP_DIAG_TICK_MAX_US (MpDiag.gml)
NPCID = re.compile(r"Unexpected NpcId: (\w+)")
# Plan traps and scenes of one player's own start: never through a lab helper (farm_introduction crashes the original game);
# they run only in the full playthrough S41. MP_LOCAL_SCENES (MpWorld.gml) with a code start.
SPERRE = {"farm_introduction", "prologue", "day_zero"}
JE_SPIELER = re.compile(r"_(two|four|six)_hearts$|_date$")  # S27/E15(b): these flags and values stay with the one who triggers
GETEILT = re.compile(r"^shooting_star_|_tutorial$|^harvest_festival_dance$")  # S27: shared flags, though each plays alone
KERN = re.compile(r"(\S+\.(?:gml|rs):\d+)\S*\s+--\s+(.*)")
SEITEN = ("a", "b")


def other(s):
    return "b" if s == "a" else "a"


# ---------------------------------------------------------------- rules (pure, tested in test_fall.py)

def mod_ursache(text):
    """A backtrace points at the mod when a mod frame (not the lab helper) lies between the throw and the scene interpreter,
    or when there is no interpreter frame. Mod frames below the interpreter only started the scene (MpIntro.gml:93 hands
    run_scene through); the throw then sits in the original game's own scene steps."""
    m = MODRAHMEN.search(text)
    i = INTERPRETER.search(text)
    return bool(m) and (i is None or m.start() < i.start())


def regel_fehler(neu):
    """No new ERROR line (game or mod) in the log of either side."""
    out = []
    for s in sorted(neu):
        seen = set()
        for ln in (x.strip() for x in neu[s].splitlines() if FEHLER.search(x) and not (VANILLA.search(x) and not mod_ursache(x))):
            k = KERN.search(ln)
            k = k.groups() if k else ln  # gs.out and log.txt carry the same game line in two layouts: once
            if k not in seen:
                seen.add(k)
                out.append(f"{s}: neue Fehlerzeile: {ln}")
    return out


def regel_szene(klasse, ausl, laeufe):
    """Runs per side as the class demands: shared classes once on both, 'allein' once on the trigger side only."""
    soll = {s: (1 if klasse != "allein_je_spieler" or s == ausl else 0) for s in SEITEN}
    return [f"{s}: Szene {laeufe.get(s, 0)}-mal gelaufen, erwartet {soll[s]}" for s in SEITEN if laeufe.get(s, 0) != soll[s]]


def regel_warten(waits):
    out = []
    for w in waits:
        b = w.get("bis_ausweg")
        if b is None:
            out.append(f"Warten {w.get('dauer', 0):.0f} s ohne Ausweg (Grenze {WARTE_MAX} s)")
        elif b > WARTE_MAX:
            out.append(f"Ausweg erst nach {b:.0f} s (Grenze {WARTE_MAX} s)")
    return out


def regel_stand(klasse, ausl, vor, nach, gold=None, etappe=None, ansehen=None):
    """Quest state by class; gold (None: only equal on both; a tuple: one of these, with a gold requirement that may be
    taken) and renown (after a day change) counted once. The purse is shared today (S29 splits it), so gold shows on both."""
    p = other(ausl)
    out = []
    if klasse == "persoenlich":
        if nach[p].get("done") and not vor[p].get("done"):
            out.append(f"{p}: persoenliche Quest auch hier erledigt")
        if not nach[ausl].get("done"):
            out.append(f"{ausl}: persoenliche Quest nicht erledigt")
    else:
        qa, qb = (nach["a"].get("stage"), nach["a"].get("done")), (nach["b"].get("stage"), nach["b"].get("done"))
        if qa != qb:
            out.append(f"Quest-Stand ungleich: a {qa[0]}/{qa[1]}, b {qb[0]}/{qb[1]}")
    dg = {s: nach[s]["gold"] - vor[s]["gold"] for s in SEITEN}
    if gold is None:
        if dg["a"] != dg["b"]:
            out.append(f"Gold ungleich: a {dg['a']:+d}, b {dg['b']:+d}")
    else:
        ok = gold if isinstance(gold, tuple) else (gold,)
        out += [f"{s}: Gold {dg[s]:+d}, erwartet {' oder '.join(f'{g:+d}' for g in ok)}" for s in SEITEN if dg[s] not in ok]
    if etappe is not None:
        out += [f"{s}: Etappe {nach[s].get('stage')}, erwartet {etappe}" for s in SEITEN if nach[s].get("stage") != etappe]
    if ansehen is not None:
        dr = {s: nach[s]["renown"] - vor[s]["renown"] for s in SEITEN}
        out += [f"{s}: Ansehen {dr[s]:+d}, erwartet {ansehen:+d}" for s in SEITEN if dr[s] != ansehen]
    return out


def regel_ernte(gewinn, ertrag):
    n = sum(gewinn.values())
    return [f"Busch gab {n} Stueck, erwartet hoechstens {ertrag}"] if n > ertrag else []


def regel_belohnung(gewinn, n, klasse, ausl):
    soll = {s: (n if klasse != "persoenlich" or s == ausl else 0) for s in SEITEN}
    return [f"{s}: Belohnung {gewinn[s]} Stueck, erwartet {soll[s]}" for s in SEITEN if gewinn[s] != soll[s]]


def regel_tick(neu):
    """Tick maximum in the case: no 'diag tick' report of the mod (its grace after room change and new day) whose costliest
    job reached MP_DIAG_TICK_MAX_US. A report whose jobs all stayed small is a stall outside the mod's work (MX1 c, 416 ms
    with every job near 1 ms) and does not count."""
    out = []
    for s in sorted(neu):
        for m in TICK.finditer(neu[s]):
            jobs = [int(x) for x in JOBMAX.findall(m.group(0).split("top", 1)[-1])]
            if jobs and max(jobs) >= TICK_MAX_US:
                out.append(f"{s}: Tick ueber der Grenze des Mods: {m.group(0).strip()}")
    return out


def merker_soll(sc, klasse, ausl):
    """Flag 'seen' per side after the scene: per player for 'allein' and for the 2/4/6 heart scenes and dates (S27, E15b)."""
    je = klasse == "allein_je_spieler" or bool(JE_SPIELER.search(sc))
    if je and GETEILT.search(sc) and not JE_SPIELER.search(sc):
        return {s: True if s == ausl else None for s in SEITEN}  # her flag follows with the day's sync: either is right
    return {s: (s == ausl) if je else True for s in SEITEN}


def herz_npc(sc):
    m = re.match(r"(\w+?)_(two|four|six)_hearts$", sc)
    return m.group(1) if m else None


def regel_herzen(ausl, vor, nach):
    p = other(ausl)
    return [f"{p}: Herzpunkte {vor[p]} -> {nach[p]}, Zuschauerin bleibt gleich"] if vor[p] != nach[p] else []


def sperre(r):
    return r["id"] in SPERRE or r.get("art") == "debug"


def wurf(text, wegpunkte):
    """A throw when the case starts the scene: (result, reason). A waypoint of the scene that this room lacks means the
    harness chose the room; a frame of the mod (not the lab helper) is a finding; otherwise the original game throws."""
    m = NPCID.search(text)
    kurz = text.split("\\n")[0][:200]
    if m and m.group(1) in wegpunkte:
        return "offen", f"Raum: Wegpunkt {m.group(1)} fehlt im Raum des Laufzeugs ({kurz})"
    if mod_ursache(text):
        return "rot", f"Wurf beim Start im Code des Mods: {kurz}"
    return "offen", f"Originalspiel wirft in den Schritten der Szene (Start ueber den Mod): {kurz}"


def regel_absturz(neu):
    """No crash report written by the mod (momi_mp/crash_reports) on either side during the case."""
    return [f"{s}: Absturzbericht {f}" for s in sorted(neu) for f in neu[s] if f.endswith(".json")]


def regel_beitritt(st, klasse=""):
    keys = ("gold",) if klasse == "persoenlich" else ("gold", "stage", "done", "seen")  # her own quest stays hers
    return [f"nach Wiederbeitritt ungleich: {k} a {st['a'].get(k)}, b {st['b'].get(k)}"
            for k in keys if k in st["a"] and st["a"].get(k) != st["b"].get(k)]


def taste_noetig(o, pause):
    """During the day change e only where something is open: e next to the bed with nothing open sleeps a second night."""
    return bool(o.get("zz") or o.get("pw") or pause)


def braucht_tag(klasse, renown):
    """Renown is paid at the end of the day, so every shared quest with renown ends the day (counter quests always)."""
    return klasse == "gemeinsam_zaehler" or (klasse != "persoenlich" and renown > 0)


# ---------------------------------------------------------------- lab access

class LabFehler(Exception):
    pass


class BeitrittFehler(LabFehler):
    """The joiner does not get back in although the lab was ready: plan rule 'same state after rejoin', a finding."""


class Lab:
    def __init__(self):
        d = os.environ.get("MISTRIA_LAB")
        if not d or not Path(d).is_dir():
            raise LabFehler("MISTRIA_LAB fehlt (Plan 2.2: ohne die Variable trifft alles Labor 1)")
        self.dir = Path(d)
        self.log = []

    def p(self, msg):
        line = time.strftime("%H:%M:%S ") + msg
        self.log.append(line)
        print(line, flush=True)

    def fom(self, s):
        return self.dir / s / "data/FieldsOfMistria"

    def out(self, s):
        for _ in range(10):
            try:
                return json.loads((self.fom(s) / "momi_mp/out.json").read_text())
            except (OSError, ValueError):
                time.sleep(0.2)
        raise LabFehler(f"{s}: out.json nicht lesbar")

    def call(self, s, fn, *args):
        r = subprocess.run([sys.executable, "-I", str(MMAPI), s, fn, *map(str, args)], capture_output=True, text=True, timeout=30)
        if r.returncode != 0:
            raise LabFehler(f"{s}: {fn} ohne Antwort: {r.stderr.strip()[-200:]}")
        d = json.loads(r.stdout)
        if d.get("error"):
            raise LabFehler(f"{s}: {fn} {args}: {d['error']}")
        return d.get("result")

    def sh(self, *args, timeout=120):
        return subprocess.run([str(LABSH), *map(str, args)], capture_output=True, text=True, timeout=timeout).stdout

    def frei(self, s, sek=12, ruhig=3):
        """Close a dialogue or popup of this side (wake text, offers): e, then Escape. Free = `ruhig` checks in a row,
        a second apart (the joiner's wake line shows a moment after she enters a room)."""
        t0, n, k = time.time(), 0, 0
        while time.time() - t0 < sek:
            o, w = self.out(s), self.call(s, "mp_lab_where")
            if o.get("cs"):
                return False  # a scene runs here: weiter() plays it, keys here would skip lines
            pause = w.get("pause") if isinstance(w, dict) else -1
            if not o.get("pw") and pause == 0 and not o.get("cs"):
                n += 1
                if n >= ruhig:
                    return True
            else:
                n, k = 0, k + 1
                self.sh("key", s, "e" if k % 2 else "Escape")  # a text box closes with e, a popup with Escape
            time.sleep(1.0)
        return False

    def cmd(self, s, line):
        self.frei(s, 6, 1)
        self.sh("cmd", s, line)
        time.sleep(1.0)

    def goto(self, s, ort):
        self.cmd(s, f"goto {ort}")
        time.sleep(2.5)
        self.frei(s, 10)  # the joiner's wake line ("overslept") shows in the first room she enters after loading

    # logs: game stdout (mod and engine lines), the game's log.txt and the relay's output of both sides
    def logpfad(self, s, f):
        return self.fom(s) / f if f == "log.txt" else self.dir / s / f

    def marke(self):
        return {s: {f: (self.logpfad(s, f).stat().st_size if self.logpfad(s, f).exists() else 0)
                    for f in ("gs.out", "log.txt", "relay.out")} for s in SEITEN}

    def neu(self, m, dateien=("gs.out", "log.txt", "relay.out")):
        out = {}
        for s in SEITEN:
            t = ""
            for f, n in m[s].items():
                p = self.logpfad(s, f)
                if f not in dateien or not p.exists():
                    continue
                with open(p, "rb") as fh:
                    fh.seek(n if p.stat().st_size >= n else 0)  # a restarted relay writes relay.out anew
                    t += fh.read().decode("utf8", "replace")
            out[s] = ANSI.sub("", t)
        return out

    def laeufe(self, m, sc):
        pat = re.compile(r"Running mist scene: " + re.escape(sc) + r"\.\.\.")
        neu = self.neu(m, ("log.txt",))  # the game's own log, written at once (gs.out is block-buffered)
        return {s: len(pat.findall(neu[s])) for s in SEITEN}

    def stand(self, s, q="", sc=""):
        r = self.call(s, "mp_lab_story", sc, q, "", "")
        return r if isinstance(r, dict) else {}

    def partner(self, s):
        r = self.call(s, "mp_lab_gate", "adeline_quest_board")
        return isinstance(r, dict) and r.get("partner") is True

    def warte_auf(self, pruefung, sek, schritt=1.0):
        t0 = time.time()
        while time.time() - t0 < sek:
            if pruefung():
                return True
            time.sleep(schritt)
        return False

    def weiter(self, sek=SZENE_MAX):
        """Advance running scenes on both sides (e, and a click on the last choice) until no side is in a scene."""
        t0, k = time.time(), 0
        while time.time() - t0 < sek:
            laufend = [s for s in SEITEN if self.out(s).get("cs")]
            if not laufend:
                return time.time() - t0
            for s in laufend:
                self.sh("key", s, "e")
                if k % 3 == 2:
                    self.sh("click", s, *CHOICE_XY)
                elif k % 3 == 1:  # a tutorial window after a scene (full_restore, 09.12.2026) takes no key and no click: tap Next/Close
                    self.call(s, "mp_lab_popup", "yes")
            k += 1
            time.sleep(0.4)
        raise LabFehler(f"Szene nach {sek} s nicht zu Ende")

    # joiner off and on (F): her relay process by its exact PID, never by name
    def trennen(self):
        pf = self.dir / "b/relay.pid"
        if pf.exists():
            pid = int(pf.read_text().strip())
            try:
                cmd = Path(f"/proc/{pid}/cmdline").read_bytes().replace(b"\0", b" ").decode("utf8", "replace")
            except OSError:
                cmd = ""  # gone already
            if "relay" in cmd and str(self.fom("b")) in cmd:  # lab.sh starts it with --dir <lab>/b/.../momi_mp
                os.kill(pid, signal.SIGTERM)  # exact PID, and only when it is this lab's relay (a stale file may name another program)
            elif cmd:
                raise LabFehler(f"relay.pid nennt PID {pid}, die nicht das Relay dieses Labors ist: {cmd[:80]}")
            pf.unlink()
        if not self.warte_auf(lambda: not self.partner("a"), 45, 2):
            raise LabFehler("Host sieht die Joinerin nach 45 s noch")
        self.p("Joinerin getrennt")

    def beitreten(self):
        m = self.marke()
        self.sh("relay", "b", "join")
        if not self.warte_auf(lambda: self.partner("a") and self.partner("b"), 120, 2):
            raise BeitrittFehler("Wiederbeitritt nach 120 s nicht verbunden")
        # the world copy follows the link; its log line sits in block-buffered stdout, so wait for it at most 30 s
        self.warte_auf(lambda: "world applied" in self.neu(m, ("gs.out",))["b"], 30, 2)
        time.sleep(3)
        self.frei("b")
        self.p("Joinerin wieder verbunden, Weltkopie angewendet")

    def tageswechsel(self):
        """Host jumps to 1:55, both pass out, both continue (no goto in between, plan S37)."""
        for s in SEITEN:
            self.frei(s)  # an open "You completed this quest!" popup (Escape) holds the night back
        c0 = self.out("a").get("cal", 0)
        self.cmd("a", "clock jump 25 55")
        szene = lambda: any(self.out(s).get("cs") for s in SEITEN)
        if not self.warte_auf(lambda: (self.out("a").get("zz") and self.out("b").get("zz")) or szene(), 120, 2):
            raise LabFehler("Tagesende: keine Ohnmacht auf beiden")
        ok = False
        for i in range(40):
            time.sleep(3)
            if szene():  # a dream at pass-out (full_restore from the base state, 09.12.2026): play it out, tutorial windows too
                self.weiter()
                continue
            for s in SEITEN:
                try:
                    w = self.call(s, "mp_lab_where")
                except (LabFehler, subprocess.TimeoutExpired):
                    w = {"pause": 1}  # loading the new day: the old loop pressed e here too
                if taste_noetig(self.out(s), w.get("pause") if isinstance(w, dict) else 1):
                    self.sh("key", s, "Escape" if i % 2 else "e")  # the renown "Level Up!" popup closes only with Escape
            oa, ob = self.out("a"), self.out("b")
            if oa.get("cal", 0) > c0 and ob.get("cal", 0) > c0 and not oa.get("zz") and not ob.get("zz"):
                ok = True
                break
        if not ok:
            raise LabFehler("neuer Tag nicht erreicht")
        time.sleep(6)
        for s in SEITEN:
            self.frei(s)
        self.p(f"Tageswechsel: cal {c0} -> {self.out('a').get('cal')}")

    # base state: the saves of both sides, loaded through the title (tools/lab-up.sh)
    def grund_sichern(self):
        for s in SEITEN:
            subprocess.run(["rsync", "-a", "--delete", f"{self.fom(s)}/saves/", f"{self.dir}/s37-grund/{s}/"], check=True)
        self.p(f"Grundstand gesichert: {self.dir}/s37-grund")

    def grund_laden(self, fall_id=""):
        if not (self.dir / "s37-grund/a").is_dir():
            raise LabFehler("kein Grundstand, zuerst fall.py --grund-sichern")
        for s in SEITEN:
            self.sh("stop", s)
        time.sleep(3)
        def frei_gb():
            return int(subprocess.run(["free", "-g"], capture_output=True, text=True).stdout.split("\n")[1].split()[6])
        if not self.warte_auf(lambda: frei_gb() >= FREI_GB, 900, 20):  # swarm rule: wait, other lanes free memory
            raise LabFehler(f"nur {frei_gb()} GB frei nach 15 min, mindestens {FREI_GB}")
        for s in SEITEN:
            subprocess.run(["rsync", "-a", "--delete", f"{self.dir}/s37-grund/{s}/", f"{self.fom(s)}/saves/"], check=True)
        subprocess.run([str(LABUP)], capture_output=True, text=True, timeout=300)
        if not self.warte_auf(lambda: self.partner("a") and self.partner("b"), 90, 3):
            raise LabFehler("nach dem Laden keine Verbindung")
        for s in SEITEN:
            self.frei(s, 20)
            if fall_id != "adeline_quest_board":  # its own case: a seen-then-unseen flag came back from the host's history (J, 09.12.2026)
                self.gesehen(s, "adeline_quest_board")
        self.p("Grundstand geladen, verbunden, Ankunftsszene als gesehen")

    def gesehen(self, s, sc):
        """The town arrival scene of the base state otherwise starts on every entry into town, also in the middle of
        another scene (F-probe-s37-16, review 09.12.2026); szene_fall unsees it again for its own case."""
        self.call(s, "global.__mist.scene_history.insert", sc)
        self.call(s, "mp_lab_fact_write", "cutscene_seen_" + sc, 1, "t2r")

    def bereit(self):
        try:
            return all(self.partner(s) for s in SEITEN)
        except (LabFehler, subprocess.TimeoutExpired):
            return False


# ---------------------------------------------------------------- inventory

def _csv(name):
    with open(INV / name, newline="", encoding="utf8") as f:
        return {r["id"]: r for r in csv.DictReader(f)}


def ref_quest(q):
    for f in sorted((REF / "fiddle/quests").glob("*.toml")):
        d = tomllib.loads(f.read_text(encoding="utf8"))
        if q in d and "stages" in d[q]:
            return d[q]
    return None


_ORTE = {}


def raum(sc, ort):
    """The room a scene plays in: the inventory's place (the trigger location of cutscenes.toml), else the trigger object
    that names the scene (obj_<location>_*.gml). Empty: unknown, the case uses town. Never a room from drops or removed
    objects: that is where the effect lands (goto water_seal crashed the joiner, enter_dungeon.gml:25, probe 09.12.2026).
    shortcut: talks and code starts without such data stay unknown; a waypoint throw then marks the case open (wurf)."""
    if ort:
        return ort
    if not _ORTE:
        _ORTE["locs"] = set(tomllib.loads((REF / "fiddle/locations.toml").read_text(encoding="utf8")))
    locs = _ORTE["locs"]
    for f in sorted((REF / "gml/objects").glob("obj_*.gml")):
        if f'"{sc}"' in f.read_text(encoding="utf8", errors="replace"):
            name = f.stem[4:]
            best = max((l for l in locs if name.startswith(l + "_")), key=len, default="")
            if best:
                return best
    return ""


def ausloeser_platz(sc):
    """Where a player stands to set off a trigger object that names the scene: below the middle of its area, in pixels.
    Only literal numbers in instance_create_layer(x, y, ..., {image_xscale, image_yscale, cutscene}); else None."""
    for f in sorted((REF / "gml/objects").glob("obj_*.gml")):
        m = re.search(r"instance_create_layer\(\s*(\d+),\s*(\d+),[^{]*\{\s*image_xscale:\s*(\d+),\s*image_yscale:\s*(\d+),"
                      r"\s*cutscene:\s*\"" + re.escape(sc) + '"', f.read_text(encoding="utf8", errors="replace"))
        if m:
            x, y, w, h = map(int, m.groups())
            return x + w // 2, y + h + 16
    return None


def wegpunkte(sc):
    """Walk targets in the scene's script: walk(npc, <waypoint>)."""
    f = next(iter(sorted((REF / "mist_scripts").rglob(f"{sc}.mist"))), None)
    return set(re.findall(r"walk\(\s*\w+\s*,\s*(\w+)", f.read_text(encoding="utf8", errors="replace"))) if f else set()


def zeile(key):
    qs, ss = _csv("quests.csv"), _csv("szenen.csv")
    if key.startswith(("q:", "s:", "brett:")):
        typ, i = key.split(":", 1)
        src = ss if typ == "s" else qs
        if i not in src:
            raise SystemExit(f"unbekannt: {key}")
        return typ, src[i]
    hits = [("q", qs[key])] if key in qs else []
    hits += [("s", ss[key])] if key in ss else []
    if len(hits) != 1:
        raise SystemExit(f"{key}: {'unbekannt' if not hits else 'mehrdeutig, q: oder s: davor'}")
    return hits[0]


# ---------------------------------------------------------------- scene flow

def ausloesen(lab, s, sc, ausl, ort):
    """Start the scene on side s through the game's own path for this trigger kind. Returns the location id when the
    mod parks it as a due scene (it then starts on both once both are in that room)."""
    if ausl == "quest_bereich":
        lab.goto(s, ort)  # entering the area is the trigger
        return None
    lab.goto(s, ort or "town")
    if any(lab.out(x).get("cs") not in ("", None, sc) for x in SEITEN):
        # an area scene of the base state fired on arrival (town: adeline_quest_board); a request made during it is
        # adopted by the partner instead of watched (probe 08.12.2026, ryis_two_hearts B): play it out first
        lab.weiter()
        time.sleep(3)
        lab.frei(s)
    platz = ausloeser_platz(sc) if ausl == "code_objekt" else None
    if platz:  # from the room's entry the scene's first walk finds no path (probe 09.12.2026, Std.gml:403)
        lab.p(f"{s} steht am Ausloeseobjekt: {lab.call(s, 'mp_lab_stand', platz[0] // 8, platz[1] // 8 - 2)}")
        time.sleep(1)
    if ausl == "ausloeser_objekt":
        lab.call(s, "mp_lab_trigger", sc)
        return None
    # dates and code starts use run_scene, talks, tablets and festivals request_scene
    r = lab.call(s, "mp_lab_due", sc, *(["direct"] if ausl in ("date", "code_run", "code_objekt") else []))
    due = [d for d in ((r or {}).get("due") or []) if isinstance(d, dict) and d.get("sc") == sc] if isinstance(r, dict) else []
    return due[0].get("loc") if due else None


def szene_ablauf(lab, sc, ausl, ort, klasse, t, konst, verbunden):
    """Trigger sc on side t, resolve waits like a player would (the partner comes over, the joiner rejoins), play to
    the end on both sides. Returns (runs per side, waits, joined_again, mark); runs None and waits (result, reason) when the
    start throws."""
    p = other(t)
    m = lab.marke()
    t0 = time.time()  # the wait limit counts from the trigger (quest_bereich: the goto is the trigger)
    try:
        due_loc = ausloesen(lab, t, sc, ausl, ort)
    except LabFehler as e:
        if "gml:" not in str(e):
            raise
        lab.p(f"Wurf beim Start: {e}")  # the full text, so the sorting can be checked by hand
        return None, wurf(str(e), wegpunkte(sc)), False, m
    waits, wait, geholt, beigetreten = [], None, False, False
    if due_loc is not None:
        wait = {"seit": t0, "bis_ausweg": None}
        waits.append(wait)
        lab.p(f"{t}: Szene faellig in Ort {due_loc}, wartet auf beide")
    while time.time() - t0 < SZENE_MAX:
        if any(lab.out(s).get("cs") for s in SEITEN):
            lab.weiter()
            time.sleep(3)
            if not any(lab.out(s).get("cs") for s in SEITEN):
                break
            continue
        o = {s: lab.out(s) for s in SEITEN}
        if wait is None and (o[t].get("sw") == sc or "waits for the partner" in lab.neu(m, ("gs.out",))[t]):
            wait = {"seit": time.time(), "bis_ausweg": None}
            waits.append(wait)
            lab.p(f"{t} wartet auf die Partnerin")
        if wait is not None and wait["bis_ausweg"] is None and (o[t].get("pw") or o[p].get("pw")):
            wait["bis_ausweg"] = time.time() - wait["seit"]
            lab.p(f"Ausweg nach {wait['bis_ausweg']:.0f} s ({'Fenster bei ' + (t if o[t].get('pw') else p)})")
        if wait is not None and not geholt and (wait["bis_ausweg"] is not None or time.time() - wait["seit"] > WARTE_MAX + 5):
            wait["dauer"] = time.time() - wait["seit"]
            if not verbunden:
                lab.sh("key", t, "Escape")  # "Play alone" window: keep waiting (e would pick "Play alone")
                time.sleep(1)
                lab.beitreten()
                verbunden = beigetreten = True
            lab.frei(p, 8)  # e on her offer is "Go there"
            if not lab.out(p).get("cs") and lab.out(p).get("location_id") != lab.out(t).get("location_id"):
                if due_loc is not None:
                    lab.call(p, "mp_lab_goto", due_loc)
                    time.sleep(3)
                    lab.frei(p, 10)
                else:
                    lab.goto(p, ort or "town")  # the partner comes over herself
            geholt = True
        if sum(lab.laeufe(m, sc).values()) and not any(o[s].get("cs") for s in SEITEN):
            time.sleep(4)
            if not any(lab.out(s).get("cs") for s in SEITEN):
                break
        if wait is None and time.time() - t0 > 30 and not sum(lab.laeufe(m, sc).values()):
            break  # nothing started, nothing waits
        time.sleep(1.0)
    if wait is not None and "dauer" not in wait:
        wait["dauer"] = time.time() - wait["seit"]
    return lab.laeufe(m, sc), waits, beigetreten, m


def szene_fall(lab, r, konst):
    sc, ausl, klasse = r["id"], r["ausloeser"], r["klasse_e15"]
    ort = raum(sc, r.get("ort", ""))
    if sperre(r):
        return "na", ["Plan-Falle oder Debug-Szene: nie per Laborhelfer, nur im Durchlauf S41"], []
    if ausl in ("traum", "unbekannt"):
        return "offen", [f"Ausloeser {ausl}: nur im Tageswechsel oder unbekannt, nicht einzeln ausloesbar"], []
    if ausl == "quest_bereich" and not ort:
        return "offen", ["Quest-Bereich ohne Ort in der Inventur"], []
    t = "b" if konst == "J" else "a"
    p = other(t)
    q = r.get("quest_bereich", "") if ausl == "quest_bereich" else ""
    for s in SEITEN:  # base state: unplayed on both sides
        if lab.stand(s, "", sc).get("seen"):
            lab.call(s, "mp_lab_unsee", sc)
            lab.call(s, "mp_lab_fact_write", "cutscene_seen_" + sc, 0, "t2r")
    if q:
        st = lab.stand("a", q)
        if st.get("done") or st.get("stage") == "none":
            for s in SEITEN:
                lab.call(s, "mp_lab_qreset", q)
            lab.cmd("a", f"quest start {q}")
            time.sleep(3)
        lab.warte_auf(lambda: lab.stand("b", q).get("stage") == lab.stand("a", q).get("stage"), 20, 2)
        for _ in range(8):
            tg = lab.call("a", "mp_lab_qtarget", q)
            if isinstance(tg, dict) and tg.get("sc") == sc:
                break
            lab.cmd("a", f"quest progress {q}")
            time.sleep(2)
        else:
            return "offen", [f"Quest {q} erreicht die Etappe mit {sc} nicht"], []
    anders = "farm" if ort != "farm" else "town"
    if konst in ("H", "J", "F"):
        lab.goto(p, anders)
    if konst == "B":
        lab.goto(p, ort or "town")
    if konst == "F":
        lab.trennen()
    vor = {s: lab.stand(s, q, sc) for s in SEITEN}
    npc = herz_npc(sc)
    h0 = {s: lab.call(s, "mp_lab_npc", npc)["hp"] for s in SEITEN} if npc else {}
    laeufe, waits, beigetreten, m = szene_ablauf(lab, sc, ausl, ort, klasse, t, konst, konst != "F")
    if laeufe is None:
        if konst == "F":
            lab.beitreten()
        return waits[0], [waits[1]], []
    lab.p(f"Laeufe {laeufe}, Warten {[round(w.get('bis_ausweg') or -1) for w in waits]}")
    if not sum(laeufe.values()) and not waits:
        if konst == "F":
            lab.beitreten()
        return "offen", [f"Szene startet nicht ueber den Ausloeser {ausl}"], []
    if konst == "F" and not beigetreten:
        lab.beitreten()
    time.sleep(4)
    nach = {s: lab.stand(s, q, sc) for s in SEITEN}
    neu = lab.neu(m)
    fehler = regel_fehler(neu)
    wp = wegpunkte(sc)
    falscher_raum = [x for x in fehler if (n := NPCID.search(x)) and n.group(1) in wp]
    if falscher_raum:  # the scene walks to a waypoint this room lacks: the harness chose the room, not a finding
        return "offen", [f"Raum: Wegpunkt fehlt im Raum {ort or 'town'} des Laufzeugs: {falscher_raum[0][:200]}"], waits
    g = fehler + regel_tick(neu) + regel_szene(klasse, t, laeufe) + regel_warten(waits)
    g += regel_stand("gemeinsam", t, vor, nach, gold=None) if q else []
    soll_seen = merker_soll(sc, klasse, t)
    g += [f"{s}: Merker gesehen {nach[s].get('seen')}, erwartet {soll_seen[s]}" for s in SEITEN
          if soll_seen[s] is not None and nach[s].get("seen") != soll_seen[s]]
    if npc:
        g += regel_herzen(t, h0, {s: lab.call(s, "mp_lab_npc", npc)["hp"] for s in SEITEN})
    if konst == "F":
        g += regel_beitritt({s: {k: nach[s].get(k) for k in ("gold", "stage", "done")} for s in SEITEN}, klasse)
    return ("rot" if g else "gruen"), g, waits


# ---------------------------------------------------------------- quest flow

def _mengen(v):
    """has_item and friends: "id", {"id": n} or [{"id": n}, ...] -> {"id": n}."""
    if isinstance(v, str):
        return {v: 1}
    if isinstance(v, list):
        return {k: n for d in v for k, n in _mengen(d).items()}
    return dict(v)


def vorbereiten(lab, t, q, reqs, konst, zaehler, ernte):
    """Meet the stage's requirements on side t. Returns a reason when it cannot be done automatically."""
    for k, v in reqs.items():
        if k == "has_item":
            items = _mengen(v)
            for it, n in items.items():
                if it in BUSCH and konst == "B":
                    loc, cx, cy, ertrag = BUSCH[it]
                    for s in SEITEN:
                        lab.call(s, "mp_lab_goto", loc)
                    time.sleep(4)
                    for s, dx in (("a", 2), ("b", -2)):  # both beside the bush: the drops fly to whoever stands near
                        lab.frei(s, 8)
                        lab.call(s, "mp_lab_stand", cx + dx, cy)
                    for _ in range(8):  # one growth step per call, until ripe
                        bi = lab.call("a", "mp_lab_bush", loc, "ripe", cx, cy)
                        if not isinstance(bi, dict) or bi.get("dc", 0) >= bi.get("rd", 99):
                            break
                    time.sleep(3)
                    c0 = {s: lab.call(s, "mp_lab_count", it) for s in SEITEN}
                    lab.call(t, "mp_lab_bush", loc, "pick", cx, cy)  # both pick the same bush, the partner a bit later
                    time.sleep(2)
                    lab.call(other(t), "mp_lab_bush", loc, "pick", cx, cy)
                    time.sleep(8)
                    ernte.update({s: lab.call(s, "mp_lab_count", it) - c0[s] for s in SEITEN}, ertrag=ertrag)
                    lab.p(f"Ernte {it}: {ernte}")
                have = lab.call(t, "mp_lab_count", it)
                if have < n:
                    lab.call(t, "mp_lab_give", it, n - have)
        elif k == "supplied_items":
            for it, n in v["items"].items():
                lab.call(t, "mp_lab_give", it, n)
                r = lab.call(t, "mp_lab_box_put", q, it, n)
                if not isinstance(r, dict):
                    return f"Abgabekiste: {r}"
        elif k == "has_gold":
            pass  # set before the base state is read (quest_fall)
        elif k in ("shipped_tag", "shipped_item", "defeated_monster"):
            for runde in (1, 2) if zaehler else (2,):
                rows = lab.call(t, "mp_lab_qc", q)
                left = sum((x.get("left") or 0) for x in rows.get("rows", [])) if isinstance(rows, dict) else 0
                if not left:
                    break
                if any(x.get("kind") == "tag" for x in rows["rows"]) or len(rows["rows"]) > 1:
                    return "Zaehler nach Kategorie oder mit mehreren Zeilen: mp_lab_qc fuellt nur die erste"
                lab.call(t, "mp_lab_qc", q, left // 2 if runde == 1 else left)
                if runde == 1:
                    lab.tageswechsel()  # counter quests carry over a day change (S39c)
        else:
            return f"Bedingung {k} nicht automatisch"
    return None


def quest_fall(lab, typ, r, konst):
    q, klasse = r["id"], r["klasse_e15"]
    if typ == "brett":
        return "offen", ["Brett-Annahme: kein Laborhelfer fuer das Annehmen vom Brett"], []
    d = ref_quest(q)
    if d is None:
        return "offen", [f"Quest {q} nicht in der Referenz ({REF})"], []
    t = "b" if konst == "J" else "a"
    p = other(t)
    rewards = d.get("rewards", [])
    gold = sum(x.get("gold", 0) for x in rewards)
    renown = sum(x.get("renown", 0) for x in rewards)
    items = {x["item"]: x.get("count", 1) for x in rewards if "item" in x}
    need_gold = max([st.get("requirements", {}).get("has_gold", 0) for st in d["stages"]] + [0])
    for s in SEITEN:
        st = lab.stand(s, q)
        if st.get("done") or st.get("stage") != "none":
            lab.call(s, "mp_lab_qreset", q)
    if need_gold and lab.stand("a").get("gold", 0) < need_gold:
        lab.call("a", "global.__ari.modify_gold", need_gold)
        time.sleep(3)
    lab.goto(t, "town")  # the constellation as in szene_fall: B in the same room, H and J the partner elsewhere
    lab.goto(p, "town" if konst == "B" else "farm")
    if konst == "F":
        lab.trennen()
    vor = {s: lab.stand(s, q) for s in SEITEN}
    c0 = {it: {s: lab.call(s, "mp_lab_count", it) for s in SEITEN} for it in items}  # F too: compared after she rejoins
    m = lab.marke()
    lab.cmd(t, f"quest start {q}")
    time.sleep(4)
    if lab.stand(t, q).get("stage") == "none":
        return "offen", [f"quest start {q} greift nicht"], []
    waits, ernte, tag, g, konsole = [], {}, False, [], False
    zaehler = klasse == "gemeinsam_zaehler" and konst != "F"  # F: no day change while she is away, only at the end
    for si, st in enumerate(d["stages"]):
        cut = [x for x in st.get("queries", []) if "cutscene" in x]
        if cut:
            sc = cut[0]["cutscene"]
            sz = _csv("szenen.csv").get(sc, {})
            laeufe, w, beig, _ = szene_ablauf(lab, sc, "quest_bereich", cut[0].get("location", ""),
                                             sz.get("klasse_e15", "gemeinsam_wartet"), t, konst, konst != "F" or tag)
            if laeufe is None:
                return w[0], [f"Etappe {si}: {w[1]}"], waits
            waits += w
            if not sum(laeufe.values()) and not w:
                return "offen", [f"Etappe {si}: Szene {sc} startet nicht"], waits
            g += regel_szene(sz.get("klasse_e15", "gemeinsam_wartet"), t, laeufe) if konst != "F" else []
            continue
        if any("manual" in x for x in st.get("queries", [])):
            # festival code moves these on; the console does the same step (plan S38a: result is "nur Konsole")
            why = vorbereiten(lab, t, q, st.get("requirements", {}), konst, False, ernte)
            if why and "custom" not in why:
                return "offen", [f"Etappe {si}: {why}"], waits
            lab.cmd(t, f"quest progress {q}")
            konsole = True
            lab.p(f"Etappe {si} (manuell) per Konsole auf {t} weiter: nur Konsole")
            time.sleep(4)
            continue
        why = vorbereiten(lab, t, q, st.get("requirements", {}), konst, zaehler, ernte)
        tag = tag or zaehler
        if why:
            return "offen", [f"Etappe {si}: {why}"], waits
        offen = konst in ("H", "J") and lab.call(p, "mp_lab_qopen", q) not in ("not active", None)  # TR1: her turn-in window is open
        r1 = lab.call(t, "mp_lab_qturnin", q)
        lab.p(f"Etappe {si} abgegeben auf {t}: {r1}")
        if not isinstance(r1, dict):
            return "rot", [f"Etappe {si}: Abgabe auf {t} geht nicht: {r1}"], waits
        time.sleep(4)
        if offen:
            lab.p(f"{p} klickt das alte Abgabefenster: {lab.call(p, 'mp_lab_qclick')}")
            time.sleep(4)
        if konst != "F" and si + 1 < len(d["stages"]):
            nach = {s: lab.stand(s, q) for s in SEITEN}
            g += regel_stand(klasse, t, nach, nach, gold=None, etappe=si + 1) if klasse != "persoenlich" else []
    if konst == "F":
        lab.beitreten()
    if braucht_tag(klasse, renown):
        lab.tageswechsel()  # renown is paid at the end of the day: counted once, on both
        tag = True
    time.sleep(4)
    nach = {s: lab.stand(s, q) for s in SEITEN}
    neu = lab.neu(m)
    g += regel_fehler(neu) + regel_tick(neu) + regel_warten(waits)
    g += regel_stand(klasse, t, vor, nach, gold=(gold, gold - need_gold) if need_gold else gold, ansehen=renown if tag else None)
    if klasse != "persoenlich" and not nach[t].get("done"):
        g.append(f"{t}: Quest nicht erledigt")
    if ernte:
        g += regel_ernte({s: ernte[s] for s in SEITEN}, ernte["ertrag"])
    for it, n in items.items():
        g += regel_belohnung({s: lab.call(s, "mp_lab_count", it) - c0[it][s] for s in SEITEN}, n, klasse, t)
    if konst == "F":
        g += regel_beitritt({s: {k: nach[s].get(k) for k in ("gold", "stage", "done")} for s in SEITEN}, klasse)
    return ("rot" if g else "gruen:nur Konsole" if konsole else "gruen"), g, waits  # S38a: a console step is not a trigger


# ---------------------------------------------------------------- result files

def schreiben(paket, key, konst, ergebnis, gruende, lab):
    erg = INV / "ergebnis" / f"{paket}.csv"
    erg.parent.mkdir(exist_ok=True)
    fund = ""
    if ergebnis == "rot":
        fd = HERE / "funde" / f"{paket}.md"
        fd.parent.mkdir(exist_ok=True)
        alt = fd.read_text(encoding="utf8") if fd.exists() else f"# Funde {paket}\n\nNummern F-{paket}-<n>; Verzeichnis: tests/lab/funde.md\n"
        n = len(re.findall(rf"^## F-{re.escape(paket)}-\d+", alt, re.M)) + 1
        fund = f"F-{paket}-{n}"
        stamp = time.strftime("%Y-%m-%d %H:%M")
        alt += f"\n## {fund} {key} {konst}\n\n- Gefunden {stamp} von tests/lab/fall.py, Stand {git_head()}\n" + \
               "".join(f"- {x}\n" for x in gruende) + "- Status: offen (Triage nach S43)\n"
        fd.write_text(alt, encoding="utf8")
    neu = not erg.exists()
    with open(erg, "a", newline="", encoding="utf8") as f:
        w = csv.writer(f, lineterminator="\n")
        if neu:
            w.writerow(["key", "konst", "ergebnis", "fund", "zeit"])
        w.writerow([key, konst, ergebnis if ergebnis not in ("offen", "na") else f"{ergebnis}:" + (gruende[0] if gruende else ""), fund,
                    time.strftime("%Y-%m-%dT%H:%M")])
    return fund


def git_head():
    r = subprocess.run(["git", "-C", str(REPO), "rev-parse", "--short", "HEAD"], capture_output=True, text=True)
    dirty = subprocess.run(["git", "-C", str(REPO), "status", "--porcelain", "--untracked-files=no", "mod", "tests/lab/fall.py", "tests/lab/paket.sh"],
                           capture_output=True, text=True).stdout  # the mod and the harness itself: a result belongs to a commit
    return r.stdout.strip() + ("+lokal" if dirty.strip() else "")


def main(argv):
    if argv[:1] == ["--grund-sichern"]:
        Lab().grund_sichern()
        return 0
    args = [a for a in argv if not a.startswith("--")]
    frisch = "--frisch" in argv
    paket = next((argv[i + 1] for i, a in enumerate(argv) if a == "--paket" and i + 1 < len(argv)), None)
    args = [a for a in args if a != paket]
    if len(args) != 2 or args[1] not in ("H", "J", "B", "F"):
        print(__doc__, file=sys.stderr)
        return 3
    key, konst = args
    typ, r = zeile(key)
    key = f"{typ}:{r['id']}" if ":" not in key else key
    lab = Lab()
    t0 = time.time()
    berichte = lambda: {s: set(os.listdir(lab.fom(s) / "momi_mp/crash_reports")) if (lab.fom(s) / "momi_mp/crash_reports").is_dir() else set() for s in SEITEN}
    b0 = berichte()
    absturz = lambda: regel_absturz({s: sorted(f for f in berichte()[s] - b0[s]) for s in SEITEN})
    try:
        if frisch or not lab.bereit():
            lab.grund_laden(r["id"])
        lab.p(f"Fall {key} {konst} (Klasse {r['klasse_e15']}, Ausloeser {r.get('ausloeser')})")
        erg, gruende, waits = szene_fall(lab, r, konst) if typ == "s" else quest_fall(lab, typ, r, konst)
    except (LabFehler, subprocess.TimeoutExpired) as e:
        lab.p(f"LABOR: {e}")
        if absturz() or isinstance(e, BeitrittFehler):  # a frozen game or a failed rejoin is a finding, not a lab failure
            erg, gruende = "rot", absturz() + [f"Labor: {e}"]
            fund = schreiben(paket, key, konst, erg, gruende, lab) if paket else ""
            lab.p(f"ERGEBNIS {key} {konst}: {erg} {fund} ({time.time() - t0:.0f} s)" + "".join(f"\n  - {x}" for x in gruende))
            return 1
        if paket:
            schreiben(paket, key, konst, "offen", [f"Labor: {e}"], lab)
        return 3
    except Exception as e:  # a harness bug: a result row all the same (paket.sh runs it again), the games keep running
        lab.p(f"LAUFZEUG: {type(e).__name__}: {e}")
        if paket:
            schreiben(paket, key, konst, "offen", [f"Labor: Laufzeug {type(e).__name__}: {e}"], lab)
        return 3
    if absturz():
        erg, gruende = "rot", gruende + absturz()
    fund = schreiben(paket, key, konst, erg, gruende, lab) if paket else ""
    lab.p(f"ERGEBNIS {key} {konst}: {erg} {fund} ({time.time() - t0:.0f} s)" + "".join(f"\n  - {x}" for x in gruende))
    return {"gruen": 0, "rot": 1}.get(erg, 2)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
