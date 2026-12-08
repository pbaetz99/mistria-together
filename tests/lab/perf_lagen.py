#!/usr/bin/env python3
"""Numbers and report of tests/lab/perf-lagen.sh (S06). The shell script drives the game; this file decides and writes.
  perf_lagen.py gate <swap_used_kb> <other_labs> [max_swap_kb] [max_labs]   exit 0 = measure, 3 = abort (reason on stdout)
  perf_lagen.py report <results.json> <out.md> <comparable 0|1> <why> <labor>   exit 1 if a Lage breaks K3 (mean), else 0
Offline test: python3 -I tests/lab/test_perf_lagen.py"""
import json, sys

K3_MEAN_US = 2000   # plan K3: mean tick of the joiner under 2 ms in every Lage
E21_P99_US = 4000   # proposal E21: 99th percentile under 4 ms ...
E21_MAX_US = 8000   # ... and no tick over 8 ms (Laden and Tageswechsel are Lagen of their own, so nothing is cut out here)
AGGREGATES = ("tick", "frame_dt", "f_all", "tick_hist", "grid_dx_dy_n")  # not jobs of their own: the whole tick, frame, our share of a frame


def gate(swap_used_kb, other_labs, max_swap_kb=0, max_labs=2):
    """Messfenster (plan 4.4): no swap and at most two other active labs."""
    if swap_used_kb > max_swap_kb:
        return False, f"Auslagerung {swap_used_kb} kB > {max_swap_kb} kB: Messung auf einem auslagernden Host ist nicht belastbar; Speicher freimachen oder Messfenster ansagen"
    if other_labs > max_labs:
        return False, f"{other_labs} weitere aktive Labore > {max_labs}: Messfenster in der Tafel ansagen (ANSAGEN.md), andere Labore pausieren"
    return True, "ok"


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
    return {"mean": t[0], "max": t[1], "n": t[2], "p99": percentile_hist(prof.get("tick_hist", []), 99),
            "frame_max": prof.get("frame_dt", [0, 0])[1], "top": [(k, v[0], v[1], v[3]) for k, v in jobs[:3]]}


def verdict(r):
    k3 = "gruen" if r["mean"] < K3_MEAN_US else "rot"
    bad = [n for n, ok in (("p99", r["p99"] is None or r["p99"] < E21_P99_US), ("max", r["max"] < E21_MAX_US)) if not ok]
    return {"k3": k3, "e21": "gruen" if not bad else "rot (" + ", ".join(bad) + ")"}


def _ms(us):
    return "-" if us is None else f"{us / 1000:.2f}"


def _table(results, inst):
    out = ["| Lage | Art | s | Ort / pause am Ende | Tick Mittel ms | p99 ms | Tick max ms | Bild max ms | Ticks | drei teuerste Jobs (Mittel µs, Summe ms) | K3 | E21 |", "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    red = []
    for res in results:
        name = res["name"] + (" *" if res.get("note") and res["status"] == "ok" else "")
        w = res.get("where")
        at = f"{w.get('loc', '?')} / {w.get('pause', '?')}" if isinstance(w, dict) else f"? ({w})"
        if res["status"] != "ok":
            out.append(f"| {res['name']} | {res['kind']} | - | - | - | - | - | - | - | {res['status']}: {res.get('note', '')} | - | - |")
            continue
        r = row(res["insts"].get(inst))
        if r is None:
            out.append(f"| {name} | {res['kind']} | {res['secs']} | {at} | keine Daten | | | | | | - | - |")
            continue
        v = verdict(r)
        if inst == "b" and v["k3"] == "rot":
            red.append(res["name"])
        top = ", ".join(f"{k} ({a}, {s})" for k, a, _m, s in r["top"])
        out.append(f"| {name} | {res['kind']} | {res['secs']} | {at} | {_ms(r['mean'])} | {_ms(r['p99'])} | {_ms(r['max'])} | {_ms(r['frame_max'])} | {r['n']} | {top} | {v['k3']} | {v['e21']} |")
    return out, red


def report(results, comparable, why, labor):
    md = ["# Perf-Lagen (tests/lab/perf-lagen.sh)", ""]
    if comparable:
        md.append(f"Ergebnis: vergleichbar ({labor}, Messfenster eingehalten: keine Auslagerung, höchstens zwei weitere Labore).")
    else:
        md.append(f"**Ergebnis: NICHT VERGLEICHBAR** ({labor}). Grund: {why}. Die Zahlen zeigen nur, dass das Skript misst; sie sind keine Grundmessung.")
    md += ["", "Joinerin (b) ist die Messgröße von K3: Mittel unter 2 ms. p99 unter 4 ms und kein Tick über 8 ms sind der Vorschlag E21 (gilt erst nach Tor E21). "
           "Art: exakt = wie im Plan; näherung = Ersatzaufbau (Stern, Abweichung unter der Tabelle); offen = nicht gebaut. Ort = Ortsnummer des Spiels bei b am Ende der Lage, pause 0 = Spiel läuft, 4 = Dialog oder Menü offen.", ""]
    t, red = _table(results, "b")
    md += ["## Joinerin (b)", ""] + t
    notes = [f"- * {r['name']}: {r['note']}" for r in results if r.get("note") and r["status"] == "ok"]
    md += ["", "\n".join(notes)] if notes else []
    md += ["", "## Host (a)", ""] + _table(results, "a")[0]
    md += ["", "## Host: Last, Speicher, Auslagerung je Lage", "", "| Lage | Last 1 min | frei MB (verfügbar) | Auslagerung kB | ausgelagerte Seiten in der Lage |", "|---|---|---|---|---|"]
    for res in results:
        h = res.get("host")
        if res["status"] == "ok" and h:
            md.append(f"| {res['name']} | {h['load1']} | {round(h['mem_avail_gb'] * 1024)} | {h['swap_used_kb']} | {h['swapout']} |")
    md += ["", f"Rote Lagen (K3): {', '.join(red) if red else 'keine'}"]
    return "\n".join(md) + "\n", red


def main(argv):
    if len(argv) >= 4 and argv[1] == "gate":
        ok, why = gate(int(argv[2]), int(argv[3]), *(int(x) for x in argv[4:6]))
        print(why)
        return 0 if ok else 3
    if len(argv) == 7 and argv[1] == "report":
        md, red = report(json.load(open(argv[2])), argv[4] == "1", argv[5], argv[6])
        open(argv[3], "w").write(md)
        return 1 if red else 0
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
