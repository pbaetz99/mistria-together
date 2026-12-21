#!/usr/bin/env bash
# Paket für den zweiten PC nach dist/: Mod-Ordner „Multiplayer“ und das Relay für Windows x64 und Linux x64,
# eigenständig (ohne .NET-Installation). Überschreibt nur, löscht nichts (der Ordner liegt in Proton Drive).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
# The version the mod sends to the partner must be the one in manifest.json, or every pair would see a mismatch.
MANIFEST_V="$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$ROOT/mod/manifest.json")"
grep -q "#macro MT_VERSION \"$MANIFEST_V\"" "$ROOT/mod/gml/MpBoot.gml" \
  || { echo "MT_VERSION in MpBoot.gml passt nicht zu manifest.json ($MANIFEST_V)" >&2; exit 1; }
# The "What's new" window: eng.toml must carry the text for this version (MT_NEWS_QUIET=1 = silent hotfix).
"$ROOT/tools/check-news.sh" "$ROOT"
# PowerShell variables ignore case: a loop variable $ext would overwrite the -Ext switch of Setup.ps1 (Setup.bat then broke in step 3).
! grep -nE '\$ext\b' "$ROOT/tools/windows/Setup.ps1" || { echo "Setup.ps1: Variable \$ext kollidiert mit dem Schalter \$Ext" >&2; exit 1; }
# Zip a package folder; mode bits stay, so the .sh files and mt-relay remain executable on Linux.
zip_dir() {
  python3 -I - "$1" "$1.zip" <<'PY'
import os, sys, zipfile
src, out = sys.argv[1:3]
with zipfile.ZipFile(out + ".tmp", "w", zipfile.ZIP_DEFLATED) as z:
    for root, dirs, names in os.walk(src):
        dirs.sort()
        for name in sorted(names):
            path = os.path.join(root, name)
            info = zipfile.ZipInfo.from_file(path, os.path.join(os.path.basename(src), os.path.relpath(path, src)))
            info.compress_type = zipfile.ZIP_DEFLATED
            with open(path, "rb") as f:
                z.writestr(info, f.read())
os.replace(out + ".tmp", out)
PY
}
# Line 1.0 (plans/prod1-beta1.md 2.2): tools/package.sh --beta <dist folder of the last 5.5 package>
#                                      tools/package.sh --stable <dist folder of the last 5.5 package>
# No relay, no update seq, no upload: these packages never enter the 5.5 update channel. The 5.5 package goes in as zurueck/
# (required for both: "setup off" has something to go back to). Product builds only: the mod comes through
# tools/lab-off (lab files out, stubs in, gate), and the native parts must carry no lab markers.
# --stable builds dist/Mistria-Together-{Windows,Linux}(.zip), the names publish-update.sh --channel stable ships; the 5.5 folders there are replaced
# (the 5.5 dist given as <dist folder> is copied first, so it may be dist/ itself). The scripts of the beta package are the installer: setup.sh / Setup.ps1.
if [[ "${1:-}" == --beta || "${1:-}" == --stable ]]; then
  KIND="${1#--}"; BACK="${2:-}"
  [[ -f "$BACK/Mistria-Together-Linux/setup.sh" && -f "$BACK/Mistria-Together-Windows/Setup.ps1" ]] \
    || { echo "Aufruf: tools/package.sh --beta | --stable <dist-Ordner des 5.5-Pakets> (mit Mistria-Together-Linux/ und -Windows/)" >&2; exit 2; }
  grep -qE '^Mod 5\.5\.[0-9]+,' "$BACK/Mistria-Together-Linux/VERSION.txt" || { echo "$BACK ist kein 5.5-Paket (VERSION.txt)" >&2; exit 1; }
  if [[ "$KIND" == beta ]]; then [[ "$MANIFEST_V" == *-beta* ]] || { echo "Version $MANIFEST_V ist keine Beta" >&2; exit 1; }
  else [[ "$MANIFEST_V" != *-* ]] || { echo "Version $MANIFEST_V ist keine stabile Version (kein Zusatz nach der Nummer)" >&2; exit 1; }; fi
  make -s -C "$ROOT/native/net" libmpnet.so win
  make -s -C "$ROOT/native/shim-spike" libmpshim.so
  make -s -C "$ROOT/native/shim-windows" build/steam_api64.dll
  grep -q "#define MP_NET_VERSION \"$MANIFEST_V\"" "$ROOT/native/net/net_main.c" || { echo "MP_NET_VERSION passt nicht zu $MANIFEST_V" >&2; exit 1; }
  # the Linux loader asks the installed net part to check a staged update; without the export no later update installs
  objdump -T "$ROOT/native/net/libmpnet.so" | grep -qw mpnet_verify_staged || { echo "libmpnet.so ohne mpnet_verify_staged" >&2; exit 1; }
  # product builds only: the lab Steam double and the fake-Steam proxy must never ship
  # (markers checked against the real lab builds libmpnet_lab.so and build/lab/steam_api64.dll: symbols are hidden, strings are not)
  ! grep -qaE 'MT_LAB_STEAM|MP_LAB_FAKE_STEAM|fake steam|MT_LAB_UPDATE_BASE' "$ROOT/native/net/libmpnet.so" "$ROOT/native/shim-spike/libmpshim.so" \
    "$ROOT/native/net/build/win/mpnet.dll" "$ROOT/native/shim-windows/build/steam_api64.dll" || { echo "Laborbau im Paket" >&2; exit 1; }
  # the mod without the lab (tools/lab-off): the lab files out, stubs in, and a gate that fails on any lab code, the old file channel, or an unresolved call
  WORK="$(mktemp -d)"; trap 'find "$WORK" -delete' EXIT
  "$ROOT/tools/lab-off/strip.sh" "$ROOT/mod" "$WORK/Multiplayer"
  "$ROOT/tools/lab-off/gate.sh" "$WORK/Multiplayer" || { echo "Der Mod ohne Labor besteht das Tor nicht" >&2; exit 1; }
  mkdir "$WORK/zw" "$WORK/zl"; cp -a "$BACK/Mistria-Together-Windows/." "$WORK/zw/"; cp -a "$BACK/Mistria-Together-Linux/." "$WORK/zl/"
  # "Channel ..." marks the package for the update channel of its kind
  STAMP="$(printf 'Channel %s, mod %s, build %s, %s' "$KIND" "$MANIFEST_V" "$(git -C "$ROOT" rev-parse --short HEAD)" "$(date '+%Y-%m-%d %H:%M')")"
  if [[ "$KIND" == beta ]]; then BW="$DIST/Mistria-Together-Beta-Windows" BL="$DIST/Mistria-Together-Beta-Linux"
  else BW="$DIST/Mistria-Together-Windows" BL="$DIST/Mistria-Together-Linux"; fi
  rm -rf "$BW" "$BL" "$BW.zip" "$BL.zip"   # own build output only: a stale tree would ship old files
  for d in "$BW" "$BL"; do
    mkdir -p "$d/shim" "$d/Multiplayer"; cp -a "$WORK/Multiplayer/." "$d/Multiplayer/"
    printf '%s\n' "$MANIFEST_V" >"$d/shim/VERSION"
    printf '%s\n' "$STAMP" >"$d/VERSION.txt"
    printf '%s\n' "$KIND" >"$d/CHANNEL"   # tells beta.sh / Beta.ps1 what they install (none = beta)
  done
  cp "$ROOT"/tools/windows/Common.ps1 "$ROOT/native/shim-windows/install/Setup-Shim.ps1" "$BW/"
  cp "$ROOT"/tools/{art_build.py,art_katalog.json} "$BW/"   # own pictures (AP-37, Common.ps1 Build-Images)
  cp "$ROOT/native/shim-windows/build/steam_api64.dll" "$ROOT/native/net/build/win/mpnet.dll" "$ROOT/native/shim-windows/install/known-originals.txt" "$BW/shim/"
  cp "$ROOT"/tools/linux/common.sh "$ROOT/native/expected-imports.txt" "$BL/"
  cp "$ROOT"/tools/{art_build.py,art_katalog.json} "$BL/"   # own pictures (AP-37, common.sh build_images)
  cp "$ROOT/native/shim-spike/libmpshim.so" "$ROOT/native/net/libmpnet.so" "$BL/shim/"
  if [[ "$KIND" == beta ]]; then
    cp "$ROOT"/tools/windows/{Beta.ps1,Beta-Einschalten.bat,Beta-Ausschalten.bat} "$BW/"; cp "$ROOT/docs/LIESMICH-BETA-WINDOWS.txt" "$BW/LIESMICH.txt"
    cp "$ROOT/tools/linux/beta.sh" "$BL/"; cp "$ROOT/docs/LIESMICH-BETA-LINUX.txt" "$BL/LIESMICH.txt"
  else   # the same scripts, under the names of the installer
    cp "$ROOT/tools/windows/Beta.ps1" "$BW/Setup.ps1"; cp "$ROOT/tools/windows/Setup.bat" "$BW/"; cp "$ROOT/docs/LIESMICH-WINDOWS.txt" "$BW/LIESMICH.txt"
    cp "$ROOT/tools/linux/beta.sh" "$BL/setup.sh"; cp "$ROOT/docs/LIESMICH-LINUX.txt" "$BL/LIESMICH.txt"
  fi
  cp -a "$WORK/zw" "$BW/zurueck"; cp -a "$WORK/zl" "$BL/zurueck"
  for d in "$BW" "$BL"; do
    # the packaged mod is the stripped one, and the scripts agree with the channel they were built for
    [[ "$(cat "$d/CHANNEL")" == "$KIND" ]] && diff -rq "$WORK/Multiplayer" "$d/Multiplayer" >&2 || { echo "Paketinhalt in $d passt nicht zum gestrippten Mod" >&2; exit 1; }
    "$ROOT/tools/lab-off/gate.sh" "$d/Multiplayer" || { echo "Tor im Paket $d rot" >&2; exit 1; }
    # nothing private in the zips: no home path, no user name, no key file
    # the public GitHub account (update URL in the net part) contains the user name and is allowed
    ! grep -rlaF -e "$HOME" "$d" && [ -z "$(grep -rhaoE "[[:alnum:]_.-]*$(id -un)[[:alnum:]_.-]*" "$d" | grep -vx pbaetz99)" ] \
      || { echo "Privater Pfad oder Name in $d" >&2; exit 1; }
    ! find "$d" \( -type l -o -name '*.pem' -o -name '*.key' -o -iname '*key*.bin' -o -name 'update-key*' \) | grep -q . || { echo "Symlink oder Schlüsseldatei in $d" >&2; exit 1; }
    KEY="$HOME/.config/mistria-mp/update-signing.key"   # the signing key's content must be in no file (its value is never printed)
    [[ ! -s "$KEY" ]] || ! grep -rqaF -f "$KEY" "$d" || { echo "Signierschlüssel in $d" >&2; exit 1; }
    zip_dir "$d"
  done
  (cd "$DIST" && sha256sum "${BW##*/}.zip" "${BL##*/}.zip")
  exit 0
fi
echo "Aufruf: tools/package.sh --beta | --stable <dist-Ordner des 5.5-Pakets>" >&2; exit 2
