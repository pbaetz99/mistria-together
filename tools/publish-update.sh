#!/usr/bin/env bash
# Veröffentlicht den aktuellen Stand als signiertes Update-Bündel (.mmpu) für ihr Relay (siehe docs/PLAN-AUTOUPDATE.md).
# Reihenfolge: erst `tools/deploy.sh --prod` (Mod im eigenen Spiel testen), dann dieses Skript. Es lädt nichts hoch;
# sein laufendes Relay bietet die Datei in <mpDir>/update/offer ihrem Relay an, sobald beide verbunden sind.
# Aufruf: publish-update.sh [--init] [--dry-run] [--out <ordner>]
#   --init       einmalig: Signierschlüssel erzeugen (nur auf diesem PC) und den öffentlichen Teil ins Repo schreiben
#   --dry-run    Bündel prüft bei ihr nur alles bis zum Tausch, installiert aber nichts (Probelauf)
#   --out <dir>  statt in den Anbieter-Ordner nur dorthin kopieren (Tests)
# Umgebung: MISTRIA_UPDATE_KEY (Schlüsseldatei), MISTRIA_MP_DIR (Anbieter-Ordner seines Relays)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="${MISTRIA_UPDATE_KEY:-$HOME/.config/mistria-mp/update-signing.key}"
CONF="$(dirname "$KEY")"
PUB="$ROOT/relay/MistriaTogether.Relay/Update/update-public.key"
MP_DIR="${MISTRIA_MP_DIR:-$HOME/.local/share/FieldsOfMistria/momi_mp}"
INIT=0; DRY=(); OUT=""
while (($#)); do
  case "$1" in
    --init) INIT=1 ;;
    --dry-run) DRY=(--dry-run) ;;
    --out) shift; OUT="${1:?--out braucht einen Ordner}" ;;
    *) echo "unbekannte Option: $1" >&2; exit 2 ;;
  esac; shift
done
die() { echo "publish-update: $*" >&2; exit 1; }

if ((INIT)); then
  [[ -e "$KEY" ]] && die "Schlüssel $KEY gibt es schon, nichts überschrieben"
  dotnet run --project "$ROOT/relay/MistriaTogether.Relay" -c Release -- update-keygen --key "$KEY" --public-out "$PUB"
  echo "Jetzt den öffentlichen Schlüssel einchecken, sonst lehnt jedes Relay alle Updates ab:"
  echo "  git add relay/MistriaTogether.Relay/Update/update-public.key && git commit -m 'chore: update public key'"
  exit 0
fi

[[ -f "$KEY" ]] || die "kein Signierschlüssel unter $KEY (einmalig: tools/publish-update.sh --init)"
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
RELAY="$DIST/relay-linux/mt-relay"
"$RELAY" update-pack --key "$KEY" --mod "$STAGE" --relay "$DIST/relay-windows/mt-relay.exe" \
  --relay-windowed "$DIST/relay-windows-fenster/mt-relay.exe" --seq "$SEQ" --version "$VERSION" --commit "$COMMIT" \
  --momi-version "$MOMI_VER" --momi-file "$MOMI_FILE" --momi-url "$MOMI_URL" --momi-sha256 "$MOMI_SHA" \
  --out "$BUNDLE" "${DRY[@]}" >/dev/null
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

mkdir -p "$CONF"
echo "$SEQ" >"$CONF/update-seq.tmp" && mv "$CONF/update-seq.tmp" "$CONF/update-seq"
printf '{"seq":%s,"version":"%s","commit":"%s","id":"%s","dryRun":%s}\n' "$SEQ" "$VERSION" "$COMMIT" "$ID" \
  "$([[ ${#DRY[@]} -gt 0 ]] && echo true || echo false)" >"$CONF/last-published.json"
echo "$INFO"
echo "Veröffentlicht: seq $SEQ, Version $VERSION, nach $DEST. Sie bekommt es, sobald sie das nächste Mal mit dir verbunden ist."
