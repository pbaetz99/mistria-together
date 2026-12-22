#!/usr/bin/env bash
# The mod folder for a product package (1.0): the lab files out, the do-nothing stubs of MpLabOff.gml in.
# Usage: strip.sh <mod folder to copy> <target folder>   (target must not exist)
# Lab files are MpLab*.gml and MpExtLab*.gml. The runtime files call a few of their functions behind switches that only the lab sets;
# MpLabOff.gml answers those calls with nothing. Whatever else the runtime files call from a lab file is caught by tools/gmlcalls.py (package gate).
set -euo pipefail
SRC="${1:?Usage: strip.sh <mod> <target>}" DST="${2:?Usage: strip.sh <mod> <target>}"
[[ ! -e "$DST" ]] || { echo "strip.sh: $DST exists already" >&2; exit 1; }
mkdir -p "$DST" && cp -a "$SRC/." "$DST/"
find "$DST/gml" -maxdepth 1 \( -name 'MpLab*.gml' -o -name 'MpExtLab*.gml' \) -type f -delete
cp "$(dirname "$0")/MpLabOff.gml" "$DST/gml/MpLabOff.gml"
