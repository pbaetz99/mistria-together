#!/usr/bin/env bash
# Veröffentlicht den aktuellen Stand als signiertes Update-Bündel (.mmpu) für ihr Relay (siehe docs/PLAN-AUTOUPDATE.md).
# Reihenfolge: erst `tools/deploy.sh --prod` (Mod im eigenen Spiel testen), dann dieses Skript. Es lädt nichts hoch;
# sein laufendes Relay bietet die Datei in <mpDir>/update/offer ihrem Relay an, sobald beide verbunden sind.
# Aufruf: publish-update.sh [--init] [--dry-run] [--out <ordner>] [--github]
#   --init       einmalig: Signierschlüssel erzeugen (nur auf diesem PC) und den öffentlichen Teil ins Repo schreiben
#   --dry-run    Bündel prüft bei ihr nur alles bis zum Tausch, installiert aber nichts (Probelauf)
#   --out <dir>  statt in den Anbieter-Ordner nur dorthin kopieren (Tests); verbraucht keine Nummer
#   --github     zusätzlich GitHub-Release in pbaetz99/mistria-together (siehe gh_release unten); mit --out nur ein Test-Release
# Umgebung: MISTRIA_UPDATE_KEY (Schlüsseldatei), MISTRIA_MP_DIR (Anbieter-Ordner seines Relays)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="${MISTRIA_UPDATE_KEY:-$HOME/.config/mistria-mp/update-signing.key}"
CONF="$(dirname "$KEY")"
PUB="$ROOT/relay/MistriaTogether.Relay/Update/update-public.key"
MP_DIR="${MISTRIA_MP_DIR:-$HOME/.local/share/FieldsOfMistria/momi_mp}"
INIT=0; DRY=(); OUT=""; GH=0
while (($#)); do
  case "$1" in
    --init) INIT=1 ;;
    --dry-run) DRY=(--dry-run) ;;
    --out) shift; OUT="${1:?--out braucht einen Ordner}" ;;
    --github) GH=1 ;;
    *) echo "unbekannte Option: $1" >&2; exit 2 ;;
  esac; shift
done
die() { echo "publish-update: $*" >&2; exit 1; }
# Ein öffentliches Probelauf-Bündel als "latest" holten alle Relays jede Stunde neu; ein Test-Release ist dagegen immer Probelauf (nie installierbar).
if ((GH)); then [[ -n "$OUT" ]] && DRY=(--dry-run) || ((${#DRY[@]} == 0)) || die "--github geht nicht mit --dry-run (nur mit --out als Test)"; fi

if ((INIT)); then
  [[ -e "$KEY" ]] && die "Schlüssel $KEY gibt es schon, nichts überschrieben"
  dotnet run --project "$ROOT/relay/MistriaTogether.Relay" -c Release -- update-keygen --key "$KEY" --public-out "$PUB"
  echo "Jetzt den öffentlichen Schlüssel einchecken, sonst lehnt jedes Relay alle Updates ab:"
  echo "  git add relay/MistriaTogether.Relay/Update/update-public.key && git commit -m 'chore: update public key'"
  exit 0
fi

[[ -f "$KEY" ]] || die "kein Signierschlüssel unter $KEY (einmalig: tools/publish-update.sh --init)"
# Schritt A (plans/rename-mistria-together.md 3.5): das Bündel trägt nur noch relay/mt-relay.exe, ein 4.x-Relay lehnt es ganz ab.
# Darum nur veröffentlichen, wenn ihr Relay zuletzt als 5.5.x unter dem neuen Exe-Namen gemeldet hat (relay_state im Diagnose-Ordner
# des Hosts). Ein --out-Testbündel geht an niemanden und braucht den Beleg nicht.
if [[ -z "$OUT" ]]; then
  STATE="$(ls -1 "$MP_DIR/diag_reports/"*-joiner-relay_state*.json 2>/dev/null | LC_ALL=C sort | tail -n 1 || true)"
  # Second proof (12.12.2026: her relay sent no relay_state): the host relay logs "Partner: ... relay seq N (V), ..." on every join.
  # A relay from 5.5.8 on only exists under the new names (Setup 5.5.8 and every later bundle ship only mt-relay*.exe).
  HELLO="$(grep -a 'Partner: .*relay seq [0-9]* (' "$MP_DIR/relay.log" 2>/dev/null | tail -n 1 || true)"
  if [[ -n "$STATE" ]] && python3 -I -c 'import json,sys;sys.exit(0 if str(json.load(open(sys.argv[1])).get("sum","")).startswith("exe=new ") else 1)' "$STATE"; then
    echo "Schritt A: ihr Relay meldete zuletzt mt-relay.exe ($(basename "$STATE"))."
  elif [[ -n "$HELLO" ]] && python3 -I -c 'import re,sys;m=re.search(r"relay seq \d+ \((\d+)\.(\d+)\.(\d+)",sys.argv[1]);sys.exit(0 if m and tuple(map(int,m.groups()))>=(5,5,8) else 1)' "$HELLO"; then
    echo "Schritt A: ihr Relay meldete sich zuletzt als ab 5.5.8 (${HELLO##*Partner: })."
  else
    die "Schritt A: kein Beleg, dass ihr Relay schon mt-relay.exe ist (${STATE:-kein relay_state-Bericht}; letzte Partnermeldung: ${HELLO:-keine}). Einmal verbinden, dann erneut."
  fi
fi
git -C "$ROOT" ls-files --error-unmatch relay/MistriaTogether.Relay/Update/update-public.key >/dev/null 2>&1 \
  || die "update-public.key ist nicht eingecheckt (tools/publish-update.sh --init, dann einchecken)"
[[ -z "$(git -C "$ROOT" status --porcelain)" ]] || die "Arbeitsbaum nicht sauber, erst committen"
"$ROOT/tools/gmlcheck.sh" "$ROOT"
(cd "$ROOT/relay" && dotnet test -c Release --nologo -v q)

SEQ=$(( $(cat "$CONF/update-seq" 2>/dev/null || echo 0) + 1 ))
UPDATE_SEQ="$SEQ" "$ROOT/tools/package.sh"

# MOMI-Eintrag aus Common.ps1 lesen: dort steht er für Setup.ps1 schon, eine zweite Kopie gäbe es nur zum Auseinanderlaufen.
read -r MOMI_FILE MOMI_URL MOMI_SHA MOMI_VER < <(python3 -I - "$ROOT/tools/windows/Common.ps1" <<'PY'
import re, sys
t = open(sys.argv[1], encoding="utf-8-sig").read()
g = lambda n: re.search(r"^\$%s\s*=\s*['\"]([^'\"]+)['\"]" % n, t, re.M).group(1)
asset = g("MomiAsset"); url = g("MomiUrl").replace("$MomiAsset", asset)
print(asset, url, g("MomiSha256"), re.search(r"/download/(v[^/]+)/", url).group(1))
PY
)
DIST="$ROOT/dist"; BUNDLE="$DIST/update/bundle.mmpu"
VERSION="$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$ROOT/mod/manifest.json")"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"
mkdir -p "$DIST/update"; rm -f "$BUNDLE"
# package.sh only adds to dist/Multiplayer; pack from a fresh copy so a deleted or renamed mod file cannot ride along.
STAGE="$(mktemp -d)"; cp -a "$ROOT/mod/." "$STAGE/"; trap 'rm -rf "$STAGE"' EXIT
# Die Erweiterung (mod-ext/) fährt als Zip im Mod mit: _pkg/MistriaTogetherExt.zip. Ein Ordner ginge nicht, MOMI liest jeden Ordner unterhalb des Mods
# mit (Spike S1, 10.12.2026), ein Zip übergeht es. Das neue Relay packt es neben den Mod (mods/MistriaTogetherExt); ein 5.5.3-Relay tauscht nur den Mod-Ordner.
# Feste Zeitstempel: gleiche Dateien, gleiche Bytes.
"$ROOT/tools/check-names.sh" text --tree "$ROOT/mod-ext"; "$ROOT/tools/check-names.sh" names --tree "$ROOT/mod-ext"
mkdir -p "$STAGE/_pkg"
python3 -I - "$ROOT/mod-ext" "$STAGE/_pkg/MistriaTogetherExt.zip" <<'PY'
import os, sys, zipfile
src, out = sys.argv[1:3]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, names in sorted(os.walk(src)):
        for name in sorted(names):
            path = os.path.join(root, name)
            info = zipfile.ZipInfo(os.path.relpath(path, src).replace(os.sep, "/"), (1980, 1, 1, 0, 0, 0))
            info.compress_type, info.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
            z.writestr(info, open(path, "rb").read())
PY
RELAY="$DIST/relay-linux/mt-relay"
"$RELAY" update-pack --key "$KEY" --mod "$STAGE" --relay "$DIST/relay-windows/mt-relay.exe" \
  --relay-windowed "$DIST/relay-windows-fenster/mt-relay.exe" --seq "$SEQ" --version "$VERSION" --commit "$COMMIT" \
  --momi-version "$MOMI_VER" --momi-file "$MOMI_FILE" --momi-url "$MOMI_URL" --momi-sha256 "$MOMI_SHA" \
  --out "$BUNDLE" --new-names "${DRY[@]}" >/dev/null
# Names that must not ship: the mod files that went into the bundle, and the bundle itself (the legacy bundle keys are the only allowed strings).
"$ROOT/tools/check-names.sh" text --tree "$STAGE"
"$ROOT/tools/check-names.sh" names --tree "$STAGE"
"$ROOT/tools/check-names.sh" binary "$BUNDLE"
# Mit dem eingebauten Schlüssel prüfen: fängt „Relay mit anderem oder ohne Schlüssel gebaut“, bevor ihr Relay alles ablehnen würde.
INFO="$("$RELAY" update-verify "$BUNDLE")"
ID="$(sed -n 's/.* id=\([0-9a-f]*\) .*/\1/p' <<<"$INFO")"
[[ -n "$ID" ]] || die "update-verify lieferte keine id: $INFO"

DEST="${OUT:-$MP_DIR/update/offer}"
mkdir -p "$DEST"
cp "$BUNDLE" "$DEST/bundle.mmpu.tmp" && mv "$DEST/bundle.mmpu.tmp" "$DEST/bundle.mmpu"

# --github: Release mit Bündel, Angebotsdatei offer.mmph (der signierte Kopf des Bündels, den die Relays stündlich über
# releases/latest/download abfragen) und den zwei Paket-Zips. Ein Test-Release (--out) ist ein Probelauf-Bündel als Vorabversion, nie "latest";
# nach dem Test von Hand löschen (Befehl wird ausgegeben).
gh_release() {
  local tag="$1" head="$DIST/update/offer.mmph" latest=(--latest)
  rm -f "$head"
  python3 -I -c 'import struct,sys;b=open(sys.argv[1],"rb").read(12);n=12+struct.unpack("<I",b[8:12])[0]+64;open(sys.argv[2],"wb").write(open(sys.argv[1],"rb").read(n))' "$BUNDLE" "$head"
  [[ "$tag" == test-* ]] && latest=(--prerelease --latest=false)
  gh release create "$tag" -R pbaetz99/mistria-together --title "Mistria Together $VERSION (update $SEQ)" \
    --notes "Mistria Together $VERSION. Signed update bundle (seq $SEQ) and packages for Windows and Linux." "${latest[@]}" \
    "$BUNDLE" "$head" "$DIST/Mistria-Together-Windows.zip" "$DIST/Mistria-Together-Linux.zip"
  [[ "$tag" == test-* ]] && echo "Test-Release $tag; danach löschen: gh release delete $tag -R pbaetz99/mistria-together --cleanup-tag --yes"
  return 0
}

echo "$INFO"
if [[ -n "$OUT" ]]; then  # ein Testlauf verbraucht keine Nummer und ändert den Stand "zuletzt veröffentlicht" nicht
  ((GH)) && gh_release "test-v$VERSION-seq$SEQ-$(date +%Y%m%d%H%M%S)"
  echo "Nur nach $DEST kopiert (--out): Zähler und last-published.json unverändert, nichts angeboten."; exit 0
fi
mkdir -p "$CONF"
echo "$SEQ" >"$CONF/update-seq.tmp" && mv "$CONF/update-seq.tmp" "$CONF/update-seq"
printf '{"seq":%s,"version":"%s","commit":"%s","id":"%s","dryRun":%s}\n' "$SEQ" "$VERSION" "$COMMIT" "$ID" \
  "$([[ ${#DRY[@]} -gt 0 ]] && echo true || echo false)" >"$CONF/last-published.json"
echo "Veröffentlicht: seq $SEQ, Version $VERSION, nach $DEST. Sie bekommt es, sobald sie das nächste Mal mit dir verbunden ist."
if ((GH)); then  # nach dem Zähler: scheitert der Upload, bleibt die Nummer verbraucht und nur dieser Schritt ist zu wiederholen
  gh_release "v$VERSION-seq$SEQ" || die "GitHub-Release fehlgeschlagen; seq $SEQ ist vergeben, Bündel liegt in $BUNDLE. Release von Hand anlegen."
  echo "GitHub-Release v$VERSION-seq$SEQ angelegt."
fi
