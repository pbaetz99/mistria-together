#!/usr/bin/env python3
"""Test matrix (S37): one row per quest and per scene from the S36 inventory, four result columns (H, J, B, F).

    python3 -I tests/lab/matrix.py [--inv DIR]     writes DIR/matrix.csv, DIR/paket-*.txt and DIR/../funde.md, prints empty cells

Results come only from DIR/ergebnis/<paket>.csv (written by tests/lab/paket.sh, one file per packet so packet lanes run
in parallel); matrix.csv is generated, never edited by hand. The newest row (column zeit) for the same case wins, across packet files (resume, rerun).
Cell values: gruen | rot:<F-number> | na:<reason> (not applicable, with reason) | offen:<reason> (not run automatically).
"""
import argparse, csv
from pathlib import Path

INV = Path(__file__).resolve().parent / "inventur"
KONST = ["H", "J", "B", "F"]
ERGEBNIS_KOPF = ["key", "konst", "ergebnis", "fund", "zeit"]
FETCH_A = 113  # plan S39a: fetch quests 1 to 113 in file order, the rest S39b


def _read(p):
    with open(p, newline="", encoding="utf8") as f:
        return list(csv.DictReader(f))


def zeilen(inv=INV):
    """All matrix rows in inventory order with their packet (plan S38a to S40b)."""
    qs, ss = _read(inv / "quests.csv"), _read(inv / "szenen.csv")
    mine_q, seal_q = set(), set()
    for s in ss:
        refs = {s.get(k, "") for k in ("quest_bereich", "quest_start", "quest_fortschritt")} - {""}
        if "/mines/" in s["datei"]:
            mine_q |= refs
        if s["ausloeser"] == "siegel":
            seal_q |= refs
    rows, nfetch = [], 0
    for q in qs:
        art, k = q["art"], q["klasse_e15"]
        if k == "persoenlich":
            p = "paket-c2"
        elif art == "fetch":
            nfetch += 1
            p = "paket-b1" if nfetch <= FETCH_A else "paket-b2"
        elif art in ("crown", "tali", "stillwell"):
            p = "paket-b3"
        elif art == "heart":
            p = "paket-c1"
        elif "museum" in q["id"] or q["id"] in seal_q:
            p = "paket-a2"
        elif q["id"] in mine_q:
            p = "paket-a3"
        else:
            p = "paket-a1"
        rows.append({"key": "q:" + q["id"], "typ": "quest", "id": q["id"], "art": art, "klasse": k,
                     "ausloeser": q.get("ausloeser", ""), "paket": p})
    for s in ss:
        art = s["art"]
        if art in ("herz", "date", "romanze", "familie"):
            p = "paket-c1"
        elif art == "fest":
            p = "paket-c2"
        elif s["ausloeser"] == "siegel" or "museum" in s["id"]:
            p = "paket-a2"
        elif "/mines/" in s["datei"]:
            p = "paket-a3"
        else:
            p = "paket-a1"
        rows.append({"key": "s:" + s["id"], "typ": "szene", "id": s["id"], "art": art, "klasse": s["klasse_e15"],
                     "ausloeser": s["ausloeser"], "paket": p})
    return rows


def mit_ergebnis(rows, inv=INV):
    res = {}
    for f in sorted((inv / "ergebnis").glob("*.csv")):
        for r in _read(f):
            k = (r["key"], r["konst"])
            if r.get("konst") in KONST and r.get("zeit", "") >= res.get(k, ("", ""))[0]:  # the newest run wins, in any file
                res[k] = (r.get("zeit", ""), r["ergebnis"] + (":" + r["fund"] if r.get("fund") else ""))
    res = {k: v[1] for k, v in res.items()}
    return [dict(r, **{k: res.get((r["key"], k), "") for k in KONST}) for r in rows]


def leere_zellen(rows):
    return sum(1 for r in rows for k in KONST if not r[k])


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--inv", type=Path, default=INV)
    a = ap.parse_args(argv)
    (a.inv / "ergebnis").mkdir(exist_ok=True)
    rows = mit_ergebnis(zeilen(a.inv), a.inv)
    kopf = ["key", "typ", "id", "art", "klasse", "ausloeser", "paket"] + KONST
    with open(a.inv / "matrix.csv", "w", newline="", encoding="utf8") as f:
        w = csv.DictWriter(f, kopf, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    pakete = sorted({r["paket"] for r in rows})
    for p in pakete:
        (a.inv / f"{p}.txt").write_text("".join(r["key"] + "\n" for r in rows if r["paket"] == p), encoding="utf8")
    # S39d checks the request board rule, not rows of its own: a sample of 30 board quests, spread over the file
    brett = [r["id"] for r in rows if r["typ"] == "quest" and "brett" in r["ausloeser"]]
    (a.inv / "paket-b4.txt").write_text("".join(f"brett:{q}\n" for q in brett[::max(1, len(brett) // 30)][:30]), encoding="utf8")
    funde = sorted((a.inv.parent / "funde").glob("*.md"))
    (a.inv.parent / "funde.md").write_text(
        "# Funde (Verzeichnis)\n\nJe Paket eine Datei unter tests/lab/funde/, Nummern F-<paket>-<n>. Diese Datei listet nur die Dateien;"
        " sie entsteht wie matrix.csv mit tests/lab/matrix.py nach dem Merge.\n\n"
        + "".join(f"- funde/{f.name}: {f.read_text(encoding='utf8').count(chr(10) + '## F-')} Funde\n" for f in funde), encoding="utf8")
    print(f"matrix.csv: {len(rows)} Zeilen, {leere_zellen(rows)} leere Zellen; "
          + ", ".join(f"{p} {sum(r['paket'] == p for r in rows)}" for p in pakete))


if __name__ == "__main__":
    main()
