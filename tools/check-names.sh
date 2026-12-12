#!/usr/bin/env bash
# Looks for names that must not appear any more (plan: plans/rename-mistria-together.md, sections 1 and 4.1).
#   check-names.sh text    [--tree] [dir]   sources and docs (git: tracked plus untracked, not ignored; --tree: every file below dir)
#   check-names.sh names   [--tree] [dir]   file and folder names
#   check-names.sh binary  <file>...        exe / .mmpu / archives (plain, UTF-16 and gzip-free byte strings); only the allowed legacy strings pass
#   check-names.sh history [dir]            commits whose message, author or any diff line still carries a name (informational until the history is rewritten)
#   check-names.sh all     [--tree] [dir]   text + names (+ history, informational)
# Exit 0 = no hit outside the exception list. The patterns are written in pieces so that this file does not carry them.
set -euo pipefail

mode="${1:-all}"; shift || true
tree=0; [[ "${1:-}" == --tree ]] && { tree=1; shift; }

A="deu""lo"; B="d3""ulo"; C="ne""xus"
PATTERN="$A|$B|DeU""lo|$C|(Mod|Nummer|mods/|Nexus Mods) ?802|Fields-of-Multiplayer|Momi""Mp"

# Exceptions for the text run: legacy names that exist for the migration (plan section 1, "Alte Namen stehen nach 5.5.0 nur noch hier").
# They fall away with 5.5.1 / 5.5.2. Paths are anchored regexes over the repo-relative path.
TEXT_EXCEPT=(
  '^relay/[^/]+/Legacy/LegacyNames\.cs$'
  '^relay/[^/]+\.Tests/Legacy[A-Za-z]*Tests\.cs$'
  '^relay/[^/]+\.Tests/(UpdateBundle|UpdateInstaller|InstanceLock|DiagReport)[A-Za-z]*Tests\.cs$'
  '^(tools/windows/|zurueck/)?(Common|Beta)\.ps1$'  # also as it lies in a package folder (--tree, beta: zurueck/); they stop relays of the old names
  '^tools/check-names\.sh$'
  '^tools/rename-mt\.sh$'
)
# Strings the binary run lets through: bundle keys of the bridge (5.5.0 packs the old keys) and the legacy exe names.
BINARY_ALLOW='relay/Momi''MpRelay(-mit-Fenster)?\.exe|Momi''MpRelay(-mit-Fenster)?\.exe(\.old|\.new|\.bad)?|Global.Momi''MpRelay-'
# The bare stem (LegacyNames.RelayStem) passes only as a whole name: not as the start of a longer identifier or of a namespace ("<stem>.Update").
BINARY_ALLOW_STEM='Momi''MpRelay(-mit-Fenster)?(?![A-Za-z0-9_]|\.[A-Z]|\.dll)'

dir="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

list_files() {
  if (( tree )); then
    ( cd "$dir" && find . -path ./.git -prune -o -type f -print | sed 's|^\./||' )
  else
    git -C "$dir" ls-files -co --exclude-standard
  fi
}
excepted() { local p; for p in "${TEXT_EXCEPT[@]}"; do [[ $1 =~ $p ]] && return 0; done; return 1; }

run_text() {
  local hits=0 f
  while IFS= read -r f; do
    excepted "$f" && continue
    [[ -f "$dir/$f" ]] || continue
    if grep -qIiE -- "$PATTERN" "$dir/$f" 2>/dev/null; then
      grep -nIiE -o -- ".{0,30}($PATTERN).{0,30}" "$dir/$f" | sed "s|^|$f:|" | head -5
      hits=$((hits + 1))
    fi
  done < <(list_files)
  echo "text: $hits file(s) with a hit outside the exception list"
  return $(( hits > 0 ))
}

run_names() {
  local n
  # Also chat histories (S52): they hold the players' messages and never go into the repo (I8).
  n=$( { list_files | grep -iE -- "$PATTERN" | grep -vE -- '^tools/(check-names|rename-mt)\.sh$'; list_files | grep -E -- '\.chat(\.1)?\.json(\.tmp)?$'; } || true)
  [[ -n $n ]] && echo "$n"
  echo "names: $(grep -c . <<<"$n" || true) path(s) with a hit"
  [[ -z $n ]]
}

run_binary() {
  local f bad=0 out
  for f in "$@"; do
    [[ -f $f ]] || { echo "binary: $f missing" >&2; bad=1; continue; }
    out=$( { strings -a -n 4 "$f"; strings -a -el -n 4 "$f"; } 2>/dev/null | sed -E "s#$BINARY_ALLOW##g" | perl -pe "s/$BINARY_ALLOW_STEM//g" | grep -oiE -- "$PATTERN" | sort | uniq -c || true )
    if [[ -n $out ]]; then echo "binary: $f"; echo "$out"; bad=1; fi
  done
  (( bad )) && return 1
  echo "binary: only allowed legacy strings in $*"
}

run_history() {
  local n
  n=$(git -C "$dir" log --all --format='%an %ae %B' | grep -ciE -- "$PATTERN" || true)
  echo "history: $n line(s) of commit messages/authors with a hit (informational)"
  n=$(git -C "$dir" log --all -i -G"$PATTERN" --format=%h | wc -l)
  echo "history: $n commit(s) change a line with a hit (informational)"
}

case "$mode" in
  text) run_text ;;
  names) run_names ;;
  binary) run_binary "$@" ;;
  history) run_history ;;
  all) rc=0; run_text || rc=1; run_names || rc=1; run_history; exit $rc ;;
  *) echo "text|names|binary|history|all" >&2; exit 2 ;;
esac
