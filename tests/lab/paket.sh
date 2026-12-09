#!/usr/bin/env bash
# Series run of a packet list with resume and report: tests/lab/paket.sh inventur/paket-a1.txt [H J B F]
# Results: inventur/ergebnis/<paket>.csv (one file per packet, so packet lanes run in parallel), findings: funde/<paket>.md.
# A case that already has a result is skipped (resume); a lab failure ("offen:Labor: ...") is run again.
# The base state is loaded fresh for every case: a quest done twice in one session is not a game state (the mod
# rightly refuses its loot a second time), so reusing it gave false alarms (probe run 08.12.2026).
set -euo pipefail
: "${MISTRIA_LAB:?MISTRIA_LAB setzen (Plan 2.2: sonst trifft es Labor 1)}"
here="$(cd "$(dirname "$0")" && pwd)"
liste="$1"; shift; [[ -f "$liste" ]] || liste="$here/$liste"
paket="$(basename "$liste" .txt)"
konst=("${@:-H}"); [[ $# -gt 0 ]] || konst=(H J B F)
erg="$here/inventur/ergebnis/$paket.csv"
log="$MISTRIA_LAB/s37-faelle/$paket.log"; mkdir -p "$(dirname "$log")"
fertig() {  # result present and not a lab failure
  [[ -f "$erg" ]] && grep -E "^$1,$2,\"?(gruen|rot|na|offen)" "$erg" | tail -n 1 | grep -vq ',"\?offen:Labor:' 2>/dev/null  # csv quotes a reason with a comma
}
n=0; while read -r key _; do
  [[ -z "$key" || "$key" == \#* ]] && continue
  for k in "${konst[@]}"; do
    if fertig "$key" "$k"; then continue; fi
    n=$((n + 1))
    flags=(--paket "$paket" --frisch)
    python3 -I "$here/fall.py" "$key" "$k" "${flags[@]}" >>"$log" 2>&1 || true
    tail -n 1 "$erg" 2>/dev/null || true
  done
done <"$liste"
python3 -I "$here/matrix.py" >/dev/null
bericht="$here/runs/$(date +%F)-$paket.md"
python3 -I - "$erg" "$paket" "$n" >"$bericht" <<'PY'
import csv, sys, collections
erg, paket, n = sys.argv[1], sys.argv[2], sys.argv[3]
rows = {}
for r in csv.DictReader(open(erg)) if __import__("os").path.exists(erg) else []:
    rows[(r["key"], r["konst"])] = r
c = collections.Counter(r["ergebnis"].split(":")[0] for r in rows.values())
print(f"# Paketlauf {paket}\n\nFaelle mit Ergebnis: {len(rows)} (in diesem Lauf gestartet: {n}); " + ", ".join(f"{k} {v}" for k, v in sorted(c.items())))
print("\n| Fall | Konstellation | Ergebnis | Fund |\n|---|---|---|---|")
for (k, ko), r in rows.items():
    if not r["ergebnis"].startswith("gruen"):
        print(f"| {k} | {ko} | {r['ergebnis']} | {r['fund']} |")
print(f"\nFunde: tests/lab/funde/{paket}.md; Matrix neu erzeugt: tests/lab/inventur/matrix.csv")
PY
{ echo "# Funde (Verzeichnis)"; echo; echo "Je Paket eine Datei unter tests/lab/funde/, Nummern F-<paket>-<n>. Diese Datei listet nur die Dateien."; echo
  for f in "$here"/funde/*.md; do [[ -f "$f" ]] && echo "- funde/$(basename "$f"): $(grep -c '^## F-' "$f") Funde"; done; } >"$here/funde.md"
echo "Bericht: $bericht"
