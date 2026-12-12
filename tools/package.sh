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
# The extension package travels in the same folders (extras/): its version must be the mod's, or a stale package would be shipped.
# Since 5.5.5 Setup installs it unless -NoExt / --no-ext is given; the update bundle carries it too (publish-update.sh, as a zip inside the mod).
EXT_V="$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$ROOT/mod-ext/manifest.json")"
[[ "$EXT_V" == "$MANIFEST_V" ]] || { echo "mod-ext/manifest.json ($EXT_V) passt nicht zu mod/manifest.json ($MANIFEST_V)" >&2; exit 1; }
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
# Beta channel (plans/prod1-beta1.md 2.2): tools/package.sh --beta <dist folder of the last 5.5 package>
# No relay, no update seq, no upload: a beta package never enters the 5.5 update channel. The 5.5 package goes in as zurueck/.
if [[ "${1:-}" == --beta ]]; then
  BACK="${2:-}"
  [[ -f "$BACK/Mistria-Together-Linux/setup.sh" && -f "$BACK/Mistria-Together-Windows/Setup.ps1" ]] \
    || { echo "Aufruf: tools/package.sh --beta <dist-Ordner des 5.5-Pakets> (mit Mistria-Together-Linux/ und -Windows/)" >&2; exit 2; }
  grep -qE '^Mod 5\.5\.[0-9]+,' "$BACK/Mistria-Together-Linux/VERSION.txt" || { echo "$BACK ist kein 5.5-Paket (VERSION.txt)" >&2; exit 1; }
  [[ "$MANIFEST_V" == *-beta* ]] || { echo "Version $MANIFEST_V ist keine Beta" >&2; exit 1; }
  make -s -C "$ROOT/native/net" libmpnet.so win
  make -s -C "$ROOT/native/shim-spike" libmpshim.so
  make -s -C "$ROOT/native/shim-windows" build/steam_api64.dll
  # product builds only: the lab Steam double and the fake-Steam proxy must never ship
  # (markers checked against the real lab builds libmpnet_lab.so and build/lab/steam_api64.dll: symbols are hidden, strings are not)
  ! grep -qaE 'MT_LAB_STEAM|MP_LAB_FAKE_STEAM|fake steam' "$ROOT/native/net/libmpnet.so" "$ROOT/native/shim-spike/libmpshim.so" \
    "$ROOT/native/net/build/win/mpnet.dll" "$ROOT/native/shim-windows/build/steam_api64.dll" || { echo "Laborbau im Paket" >&2; exit 1; }
  # "Channel beta" marks the package for the later beta update channel (Beta 2)
  STAMP="$(printf 'Channel beta, mod %s, build %s, %s' "$MANIFEST_V" "$(git -C "$ROOT" rev-parse --short HEAD)" "$(date '+%Y-%m-%d %H:%M')")"
  BW="$DIST/Mistria-Together-Beta-Windows" BL="$DIST/Mistria-Together-Beta-Linux"
  rm -rf "$BW" "$BL" "$BW.zip" "$BL.zip"   # own build output only: a stale tree would ship old files
  for d in "$BW" "$BL"; do
    mkdir -p "$d/shim" "$d/Multiplayer"; cp -a "$ROOT/mod/." "$d/Multiplayer/"
    printf '%s\n' "$MANIFEST_V" >"$d/shim/VERSION"
    printf '%s\n' "$STAMP" >"$d/VERSION.txt"
  done
  cp "$ROOT"/tools/windows/{Beta.ps1,Common.ps1,Beta-Einschalten.bat,Beta-Ausschalten.bat} "$ROOT/native/shim-windows/install/Setup-Shim.ps1" "$BW/"
  cp "$ROOT/native/shim-windows/build/steam_api64.dll" "$ROOT/native/net/build/win/mpnet.dll" "$ROOT/native/shim-windows/install/known-originals.txt" "$BW/shim/"
  cp -a "$BACK/Mistria-Together-Windows" "$BW/zurueck"
  cp "$ROOT/docs/LIESMICH-BETA-WINDOWS.txt" "$BW/LIESMICH.txt"
  cp "$ROOT"/tools/linux/{beta.sh,common.sh} "$ROOT/native/expected-imports.txt" "$BL/"
  cp "$ROOT/native/shim-spike/libmpshim.so" "$ROOT/native/net/libmpnet.so" "$BL/shim/"
  cp -a "$BACK/Mistria-Together-Linux" "$BL/zurueck"
  cp "$ROOT/docs/LIESMICH-BETA-LINUX.txt" "$BL/LIESMICH.txt"
  for d in "$BW" "$BL"; do
    "$ROOT/tools/check-names.sh" text --tree "$d"
    "$ROOT/tools/check-names.sh" names --tree "$d"
    # nothing private in the zips: no home path, no user name, no key file
    ! grep -rlaF -e "$HOME" -e "$(id -un)" "$d" || { echo "Privater Pfad oder Name in $d" >&2; exit 1; }
    ! find "$d" \( -type l -o -name '*.pem' -o -name '*.key' -o -iname '*key*.bin' -o -name 'update-key*' \) | grep -q . || { echo "Symlink oder Schlüsseldatei in $d" >&2; exit 1; }
    KEY="$HOME/.config/mistria-mp/update-signing.key"   # the signing key's content must be in no file (its value is never printed)
    [[ ! -s "$KEY" ]] || ! grep -rqaF -f "$KEY" "$d" || { echo "Signierschlüssel in $d" >&2; exit 1; }
    zip_dir "$d"
  done
  (cd "$DIST" && sha256sum "${BW##*/}.zip" "${BL##*/}.zip")
  exit 0
fi
mkdir -p "$DIST/Multiplayer"
cp -a "$ROOT/mod/." "$DIST/Multiplayer/"
for rid in win-x64 linux-x64; do
  out="$DIST/relay-${rid%-x64}"; winexe=()
  # Windows: no console window (the relay runs from autostart in the background).
  [[ "$rid" == win-x64 ]] && out="$DIST/relay-windows" && winexe=(-p:OutputType=WinExe)
  dotnet publish "$ROOT/relay/MistriaTogether.Relay/MistriaTogether.Relay.csproj" -c Release -r "$rid" --self-contained true \
    -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -p:PathMap="$ROOT=/src" "${winexe[@]}" -o "$out" >/dev/null
  echo "$out: $(ls "$out" | tr '\n' ' ')"
done
# Same relay with a console window (no -p:OutputType=WinExe) to watch it live; only for testing, never autostart.
# Own obj folder, or the apphost of the WinExe build above is reused and this one stays windowless.
dotnet publish "$ROOT/relay/MistriaTogether.Relay/MistriaTogether.Relay.csproj" -c Release -r win-x64 --self-contained true \
  -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -p:PathMap="$ROOT=/src" -p:IntermediateOutputPath=obj/console/ -o "$DIST/relay-windows-fenster" >/dev/null
# Ordner für sie (Windows): Mod, Relay, Setup-Skripte, README, Versionsstand. MOMI lädt Setup.ps1 selbst (über 100 MB).
WIN="$DIST/Mistria-Together-Windows"
mkdir -p "$WIN/Multiplayer"
cp -a "$ROOT/mod/." "$WIN/Multiplayer/"
# The extension package goes NEXT TO the mod (extras/), never into the mods folder by itself; Setup copies it over (not the bundle: publish-update.sh adds its own zip).
mkdir -p "$WIN/extras/MistriaTogetherExt"; cp -a "$ROOT/mod-ext/." "$WIN/extras/MistriaTogetherExt/"
cp "$DIST/relay-windows/mt-relay.exe" "$WIN/"
cp "$DIST/relay-windows-fenster/mt-relay.exe" "$WIN/mt-relay-mit-Fenster.exe"
cp "$ROOT/docs/README-WINDOWS.txt" "$WIN/README.txt"
# One-click setup (Setup.bat) and its undo; MOMI itself is downloaded by the script (over 100 MB).
cp "$ROOT"/tools/windows/{Setup.bat,Setup.ps1,Uninstall.bat,Uninstall.ps1,Common.ps1} "$WIN/"
printf 'Mod %s, build %s, %s\n' "$MANIFEST_V" \
  "$(git -C "$ROOT" rev-parse --short HEAD)" "$(date '+%Y-%m-%d %H:%M')" >"$WIN/VERSION.txt"
# Update counter of the bundle published with this package (publish-update.sh sets it); 0 = none. Setup.ps1 turns it into installed.json.
printf '%s\n' "${UPDATE_SEQ:-0}" >"$WIN/update-seq.txt"
# Ordner für sie (Linux): dasselbe mit setup.sh/uninstall.sh; MOMI lädt setup.sh selbst.
LIN="$DIST/Mistria-Together-Linux"
mkdir -p "$LIN/Multiplayer"
cp -a "$ROOT/mod/." "$LIN/Multiplayer/"
mkdir -p "$LIN/extras/MistriaTogetherExt"; cp -a "$ROOT/mod-ext/." "$LIN/extras/MistriaTogetherExt/"
cp "$DIST/relay-linux/mt-relay" "$LIN/"
cp "$ROOT/docs/README-LINUX.txt" "$LIN/README.txt"
cp "$ROOT"/tools/linux/{setup.sh,uninstall.sh,common.sh} "$LIN/"
cp "$WIN/VERSION.txt" "$WIN/update-seq.txt" "$LIN/"
# cp -a only adds: a dist/ left from an older build keeps files the mod no longer has (rel550, 11.12.2026: 3 stale .gml, MOMI skipped the mod on duplicate functions). Stop instead of shipping them.
for d in "$WIN" "$LIN" "$DIST"; do
  diff -rq "$ROOT/mod" "$d/Multiplayer" >&2 || { echo "Reste von einem älteren Bau in $d/Multiplayer: dist/ erst entfernen und neu bauen" >&2; exit 1; }
done
# Names that must not ship (plan: plans/rename-mistria-together.md): only the legacy strings of the update bridge may be inside the binaries.
"$ROOT/tools/check-names.sh" binary "$WIN/mt-relay.exe" "$WIN/mt-relay-mit-Fenster.exe" "$LIN/mt-relay" "$ROOT"/relay/MistriaTogether.Relay/obj/Release/net10.0/*/mt-relay.dll  # single-file bundles are compressed: the dlls are the real check
# The texts and file names inside the package folders (docs, scripts, mod) too, not only the binaries.
for d in "$WIN" "$LIN"; do
  "$ROOT/tools/check-names.sh" text --tree "$d"
  "$ROOT/tools/check-names.sh" names --tree "$d"
done
# The folders of the 4.x packages are not touched here; say so, so that nobody uploads them next to the new ones by mistake.
for old in "$DIST"/Mistria-M*-Windows "$DIST"/Mistria-M*-Linux; do
  [[ -d "$old" && "$old" != "$WIN" && "$old" != "$LIN" ]] && echo "Hinweis: $old ist ein altes Paket und wird nicht angefasst; nicht mit hochladen." >&2
done
if [[ "${1:-}" == upload ]]; then  # nach Proton Drive /my-files/Mistria-Together-Windows und -Linux (dort teilen)
  for d in "$WIN" "$LIN"; do
    "$HOME/.local/bin/proton-drive" fs upload -t -f create-new-revision -d merge "$d" /my-files
  done
fi
# The zips are public: no build path (it holds the user name) may be in the relay. PathMap above maps it; this checks it.
! grep -laF "$HOME" "$ROOT"/relay/MistriaTogether.Relay/obj/Release/net10.0/*/mt-relay.dll "$ROOT"/relay/MistriaTogether.Relay/obj/console/mt-relay.dll \
  || { echo "Relay enthält einen lokalen Pfad" >&2; exit 1; }
# Zips for the GitHub release (publish-update.sh --github).
for d in "$WIN" "$LIN"; do zip_dir "$d"; done
du -sh "$DIST"/*
