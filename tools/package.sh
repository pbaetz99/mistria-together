#!/usr/bin/env bash
# Paket für den zweiten PC nach dist/: Mod-Ordner „Multiplayer“ und das Relay für Windows x64 und Linux x64,
# eigenständig (ohne .NET-Installation). Überschreibt nur, löscht nichts (der Ordner liegt in Proton Drive).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
mkdir -p "$DIST/Multiplayer"
cp -a "$ROOT/mod/." "$DIST/Multiplayer/"
for rid in win-x64 linux-x64; do
  out="$DIST/relay-${rid%-x64}"; winexe=()
  # Windows: no console window (the relay runs from autostart in the background).
  [[ "$rid" == win-x64 ]] && out="$DIST/relay-windows" && winexe=(-p:OutputType=WinExe)
  dotnet publish "$ROOT/relay/MomiMpRelay/MomiMpRelay.csproj" -c Release -r "$rid" --self-contained true \
    -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none "${winexe[@]}" -o "$out" >/dev/null
  echo "$out: $(ls "$out" | tr '\n' ' ')"
done
cp "$ROOT/ANLEITUNG.md" "$DIST/"
# Ordner für sie (Windows): Mod, Relay, Kurzanleitung, Versionsstand. MOMI lädt sie selbst (über 100 MB).
WIN="$DIST/Mistria-Multiplayer-Windows"
mkdir -p "$WIN/Multiplayer"
cp -a "$ROOT/mod/." "$WIN/Multiplayer/"
cp "$DIST/relay-windows/MomiMpRelay.exe" "$WIN/"
cp "$ROOT/docs/LIES-MICH-WINDOWS.txt" "$WIN/LIES-MICH.txt"
printf 'Mod %s, Stand %s vom %s\n' "$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$ROOT/mod/manifest.json")" \
  "$(git -C "$ROOT" rev-parse --short HEAD)" "$(date '+%d.%m.%Y %H:%M')" >"$WIN/VERSION.txt"
if [[ "${1:-}" == upload ]]; then  # nach Proton Drive /my-files/Mistria-Multiplayer-Windows (dort teilen)
  "$HOME/.local/bin/proton-drive" fs upload -t -f create-new-revision -d merge "$WIN" /my-files
fi
du -sh "$DIST"/*
