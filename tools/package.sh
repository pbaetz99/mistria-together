#!/usr/bin/env bash
# Paket für den zweiten PC nach dist/: Mod-Ordner „Multiplayer“ und das Relay für Windows x64 und Linux x64,
# eigenständig (ohne .NET-Installation). Überschreibt nur, löscht nichts (der Ordner liegt in Proton Drive).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
mkdir -p "$DIST/Multiplayer"
cp -a "$ROOT/mod/." "$DIST/Multiplayer/"
for rid in win-x64 linux-x64; do
  out="$DIST/relay-${rid%-x64}"; [[ "$rid" == win-x64 ]] && out="$DIST/relay-windows"
  dotnet publish "$ROOT/relay/MomiMpRelay/MomiMpRelay.csproj" -c Release -r "$rid" --self-contained true \
    -p:PublishSingleFile=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o "$out" >/dev/null
  echo "$out: $(ls "$out" | tr '\n' ' ')"
done
cp "$ROOT/ANLEITUNG.md" "$DIST/"
du -sh "$DIST"/*
