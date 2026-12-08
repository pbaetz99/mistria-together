#!/usr/bin/env bash
# Laborumgebung prüfen (Plan I6): wird von tests/lab/inv.sh --lab mit `source` geladen. lab_guard gibt 0 nur, wenn alles zu einem Labor gehört:
# fünf Variablen gesetzt, das Labor liegt unter $HOME/.cache/mistria-lab*, MISTRIA_LAB_HOME darin, der Spielordner (nach Auflösung von Links)
# darin, der Port eine Zahl und nicht 7777 (Live-Relay). Sonst Meldung auf stderr und 1: assets.zip des echten Spiels wird nie getauscht.
# Test: python3 -I tests/lab/test_inv_check.py
lab_guard() {
  local v lab home game
  for v in MISTRIA_LAB MISTRIA_LAB_HOME MISTRIA_GAME MISTRIA_LAB_PORT MISTRIA_RELAY; do
    [[ -n "${!v:-}" ]] || { echo "Abbruch: $v nicht gesetzt (env.sh des Labors laden)" >&2; return 1; }
  done
  lab="$(realpath -- "$MISTRIA_LAB" 2>/dev/null)" && home="$(realpath -- "$MISTRIA_LAB_HOME" 2>/dev/null)" && game="$(realpath -- "$MISTRIA_GAME" 2>/dev/null)" ||
    { echo "Abbruch: MISTRIA_LAB, MISTRIA_LAB_HOME oder MISTRIA_GAME gibt es nicht" >&2; return 1; }
  [[ "$lab" == "$(realpath -- "$HOME")/.cache/mistria-lab"* && -d "$lab/a" && -d "$lab/b" ]] || { echo "Abbruch: MISTRIA_LAB ist kein Labor (erwartet \$HOME/.cache/mistria-lab*/ mit a und b)" >&2; return 1; }
  [[ "$home/" == "$lab/"* ]] || { echo "Abbruch: MISTRIA_LAB_HOME liegt nicht im Labor" >&2; return 1; }
  [[ "$game/" == "$home/"* ]] || { echo "Abbruch: MISTRIA_GAME liegt nicht im Labor (echtes Spiel?): assets.zip wird nicht angefasst" >&2; return 1; }
  [[ "$MISTRIA_LAB_PORT" =~ ^[0-9]+$ && "$MISTRIA_LAB_PORT" != 7777 ]] || { echo "Abbruch: MISTRIA_LAB_PORT muss eine Zahl und ungleich 7777 (Live-Relay) sein" >&2; return 1; }
  return 0
}
