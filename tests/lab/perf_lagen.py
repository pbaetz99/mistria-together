#!/usr/bin/env python3
"""Numbers and report of tests/lab/perf-lagen.sh (S06). The shell script drives the game; this file decides and writes.
  perf_lagen.py gate <swap_used_kb> <other_labs> [max_swap_kb] [max_labs]   exit 0 = measure, 3 = abort (reason on stdout)
  perf_lagen.py raised <max_swap_kb> <max_labs>                              exit 1 if the limits are looser than the plan's (0 kB, 2 labs)
  perf_lagen.py report <results.json> <out.md> <comparable 0|1> <why> <labor> [meta]
      exit 4 if a Lage did not measure what it says (not ok, no data, wrong place, dead actions), else 1 if a Lage breaks K3 (mean), else 0
Offline test: python3 -I tests/lab/test_perf_lagen.py"""
import json, sys

K3_MEAN_US = 2000   # plan K3: mean tick of the joiner under 2 ms in every Lage
E21_P99_US = 4000   # proposal E21: 99th percentile under 4 ms ...
E21_MAX_US = 8000   # ... and no tick over 8 ms (Laden and Tageswechsel are Lagen of their own, so nothing is cut out here)
AGGREGATES = ("tick", "frame_dt", "f_all", "tick_hist", "grid_dx_dy_n")  # not jobs of their own: the whole tick, frame, our share of a frame
BOXES = ("t_tick", "t_progress", "t_world", "t_marriage", "read_state", "write_state", "scan_grid")  # jobs that contain other jobs: listed apart, else they fill the top three
MAX_EXEMPT = ("tageswechsel", "beitritt")  # plan E21: "kein Tick über 8 ms außerhalb von Laden und Tageswechsel" (Laden = Weltkopie laden, so beitritt too; reading assumed)
PLAN_MAX_SWAP_KB, PLAN_MAX_LABS = 0, 2


def gate(swap_used_kb, other_labs, max_swap_kb=0, max_labs=2):
    """Messfenster (plan 4.4): no swap and at most two other active labs."""
    if swap_used_kb > max_swap_kb:
        return False, f"Auslagerung {swap_used_kb} kB > {max_swap_kb} kB: Messung auf einem auslagernden Host ist nicht belastbar; Speicher freimachen oder Messfenster ansagen"
    if other_labs > max_labs:
        return False, f"{other_labs} weitere aktive Labore > {max_labs}: Messfenster in der Tafel ansagen (ANSAGEN.md), andere Labore pausieren"
    return True, "ok"


def limits_raised(max_swap_kb, max_labs):
    """True if the abort limits are looser than the plan's: such a run is only a function test."""
    return max_swap_kb > PLAN_MAX_SWAP_KB or max_labs > PLAN_MAX_LABS


def percentile_hist(h, p, width_us=100):
    """Percentile of ticks counted in buckets of width_us (the mod's tick_hist): the upper edge of the bucket that holds the rank;
    the last bucket only says "at least", so its lower edge comes back."""
    n = sum(h)
    if n == 0:
        return None
    need, seen = -(-n * p // 100), 0
    for i, c in enumerate(h):
        seen += c
        if seen >= need:
            return i * width_us if i == len(h) - 1 else (i + 1) * width_us


def row(prof):
    """One instance's mp_lab_prof take -> mean/max/p99 tick (us), longest frame (us), three dearest jobs by total ms; None without data."""
    if not isinstance(prof, dict) or "tick" not in prof:
        return None
    t = prof["tick"]
    jobs = sorted(((k, v) for k, v in prof.items() if k not in AGGREGATES and isinstance(v, list) and len(v) == 4), key=lambda kv: -kv[1][3])
    leaves = [(k, v[0], v[1], v[3]) for k, v in jobs if k not in BOXES]
    boxes = [(k, v[0], v[1], v[3]) for k, v in jobs if k in BOXES]
    return {"mean": t[0], "max": t[1], "n": t[2], "p99": percentile_hist(prof.get("tick_hist", []), 99),
            "frame_max": prof.get("frame_dt", [0, 0])[1], "top": leaves[:3], "boxes": boxes[:2]}


def verdict(r, name=""):
    k3 = "gruen" if r["mean"] < K3_MEAN_US else "rot"
    exempt = name in MAX_EXEMPT
    if r["p99"] is None:
        return {"k3": k3, "e21": "rot (p99 fehlt)"}
    bad = [n for n, ok in (("p99", r["p99"] < E21_P99_US), ("max", exempt or r["max"] < E21_MAX_US)) if not ok]
    return {"k3": k3, "e21": ("gruen (max ausgenommen)" if exempt else "gruen") if not bad else "rot (" + ", ".join(bad) + ")"}


def lage_issues(res):
    """What the shell noted in res["expect"] against what a Lage claims: a Lage that was elsewhere, paused, or whose actions did nothing is no measurement."""
    e = res.get("expect")
    if not isinstance(e, dict):
        return ["Lage ohne Sollwerte (expect fehlt)"]
    out = []
    if e.get("place") and e.get("at_end") is not True:
        out.append(f"Ort {e['place']} am Ende nicht erreicht")
    pe = e.get("pause_end")
    if e.get("pause") == "zero" and pe != 0:
        out.append(f"Dialog oder Menü offen (pause={pe}), die Lage sollte laufen")
    if e.get("pause") == "open" and pe == 0:
        out.append(f"Menü nicht offen (pause={pe})")
    if e.get("min_ok") and e.get("ok", 0) < e["min_ok"]:
        out.append(f"Aktionen wirkungslos: {e.get('ok', 0)} wirksam, {e.get('fail', 0)} fehlgeschlagen (mindestens {e['min_ok']})")
    if res.get("setup_note"):
        out.append(res["setup_note"])
    return out


def _ms(us):
    return "-" if us is None else f"{us / 1000:.2f}"


def _table(results, inst):
    out = ["| Lage | Art | s | Ort / pause / Uhr am Ende | Aktionen wirksam/nicht | Tick Mittel ms | p99 ms | Tick max ms | Bild max ms | Ticks | drei teuerste Jobs (Mittel µs, Summe ms) | Behälter (Summe ms) | K3 | E21 | Befund |",
           "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    red, bad = [], []
    for res in results:
        name = res["name"] + (" *" if res.get("note") and res["status"] == "ok" else "")
        w = res.get("where")
        at = f"{w.get('loc', '?')} / {w.get('pause', '?')} / {w.get('clock', '?')}" if isinstance(w, dict) else f"? ({w})"
        e = res.get("expect") or {}
        acts = f"{e['ok']}/{e['fail']}" if "ok" in e and (e.get("ok") or e.get("fail")) else "-"
        if res["status"] == "offen":
            out.append(f"| {res['name']} | {res['kind']} | - | - | - | - | - | - | - | - | offen: {res.get('note', '')} | - | - | - | offen |")
            continue
        if res["status"] != "ok":
            if inst == "b":
                bad.append(res["name"])
            out.append(f"| {res['name']} | {res['kind']} | - | - | - | - | - | - | - | - | {res['status']}: {res.get('note', '')} | - | - | - | nicht gemessen |")
            continue
        issues = lage_issues(res)
        r = row(res["insts"].get(inst))
        if r is None:
            if inst == "b":
                bad.append(res["name"])
            out.append(f"| {name} | {res['kind']} | {res['secs']} | {at} | {acts} | keine Daten | | | | | | | - | - | keine Daten |")
            continue
        v = verdict(r, res["name"])
        if inst == "b":
            if v["k3"] == "rot":
                red.append(res["name"])
            if issues:
                bad.append(res["name"])
        top = ", ".join(f"{k} ({a}, {s})" for k, a, _m, s in r["top"])
        boxes = ", ".join(f"{k} ({s})" for k, _a, _m, s in r["boxes"])
        out.append(f"| {name} | {res['kind']} | {res['secs']} | {at} | {acts} | {_ms(r['mean'])} | {_ms(r['p99'])} | {_ms(r['max'])} | {_ms(r['frame_max'])} | {r['n']} | {top} | {boxes} | {v['k3']} | {v['e21']} | {'; '.join(issues) if inst == 'b' and issues else '-'} |")
    return out, red, bad


def report(results, comparable, why, labor, meta=""):
    """-> (markdown, red Lagen of b (K3 broken), bad Lagen of b (did not measure what they say))"""
    t, red, bad = _table(results, "b")
    swapped = [r["name"] for r in results if r.get("status") == "ok" and r.get("host") and (r["host"]["swapout"] > 0 or r["host"]["swap_used_kb"] > 0)]
    if swapped and comparable:
        comparable, why = False, f"Auslagerung während der Lagen {', '.join(swapped)} (Messfenster verletzt)"
    kinds = [r["kind"] for r in results]
    n_ex, n_ap, n_op = kinds.count("exakt"), kinds.count("näherung"), kinds.count("offen")
    md = ["# Perf-Lagen (tests/lab/perf-lagen.sh)", ""]
    if meta:
        md += [meta, ""]
    if bad:
        md.append(f"**Ergebnis: UNGÜLTIG.** Diese Lagen haben nicht gemessen, was sie sagen: {', '.join(bad)} (Spalte Befund). Kein Urteil über K3.")
    elif comparable:
        md.append(f"Ergebnis: vergleichbar ({labor}, Messfenster eingehalten: keine Auslagerung, höchstens zwei weitere aktive Labore).")
    if not comparable:
        md.append(f"**Ergebnis: NICHT VERGLEICHBAR** ({labor}). Grund: {why}. Die Zahlen zeigen nur, dass das Skript misst; sie sind keine Grundmessung.")
    md.append(f"Lagen: {len(results)} ({n_ex} exakt, {n_ap} Näherung, {n_op} offen)." + (" Die Messung ist unvollständig: offene Lagen sind nicht gemessen." if n_op else ""))
    md += ["", "Joinerin (b) ist die Messgröße von K3: Mittel unter 2 ms. p99 unter 4 ms und kein Tick über 8 ms sind der Vorschlag E21 (gilt erst nach Tor E21; "
           "Tick max ausgenommen bei tageswechsel und beitritt). "
           "Art: exakt = wie im Plan; näherung = Ersatzaufbau (Stern, Abweichung unter der Tabelle); offen = nicht gebaut. Ort = Ortsnummer des Spiels bei b am Ende der Lage, "
           "pause 0 = Spiel läuft, 4 = Dialog oder Menü offen. Behälter = Jobs, die andere Jobs enthalten (zählen nicht zu den drei teuersten).", ""]
    md += ["## Joinerin (b)", ""] + t
    notes = [f"- * {r['name']}: {r['note']}" for r in results if r.get("note") and r["status"] == "ok"]
    md += ["", "\n".join(notes)] if notes else []
    md += ["", "## Host (a)", ""] + _table(results, "a")[0]
    md += ["", "## Host: Last, Speicher, Auslagerung je Lage", "", "| Lage | Last 1 min | frei MB (verfügbar) | Auslagerung kB | ausgelagerte Seiten in der Lage |", "|---|---|---|---|---|"]
    for res in results:
        h = res.get("host")
        if res["status"] == "ok" and h:
            md.append(f"| {res['name']} | {h['load1']} | {round(h['mem_avail_gb'] * 1024)} | {h['swap_used_kb']} | {h['swapout']} |")
    md += ["", f"Rote Lagen (K3): {', '.join(red) if red else 'keine'}", f"Ungültige Lagen: {', '.join(bad) if bad else 'keine'}"]
    return "\n".join(md) + "\n", red, bad


def main(argv):
    if len(argv) >= 4 and argv[1] == "gate":
        ok, why = gate(int(argv[2]), int(argv[3]), *(int(x) for x in argv[4:6]))
        print(why)
        return 0 if ok else 3
    if len(argv) == 4 and argv[1] == "raised":
        return 1 if limits_raised(int(argv[2]), int(argv[3])) else 0
    if len(argv) in (7, 8) and argv[1] == "report":
        md, red, bad = report(json.load(open(argv[2])), argv[4] == "1", argv[5], argv[6], argv[7] if len(argv) == 8 else "")
        open(argv[3], "w").write(md)
        return 4 if bad else (1 if red else 0)
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
