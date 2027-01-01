#!/usr/bin/env bash
# Lists the acceptance criteria of docs/specs/<feature>/design.md that no test mentions.
# Usage, at the root of the project: coverage.sh <feature> [directory ...]
# Prints "uncovered: <ID>" for each one. Exit status: 0 when the check could be made, 2 for a
# missing argument, specification or directory.
# An ID is covered by REQ-<feature>-<n>.<m>, REQ-<feature>-<n>_<m> or REQ_<feature>_<n>_<m>, as long
# as no digit follows: REQ-a-1.10 does not cover REQ-a-1.1, and REQ_a_1_1_does_this does.

set -uo pipefail

[ $# -ge 1 ] && [ -n "$1" ] || { echo "usage: coverage.sh <feature> [directory ...]" >&2; exit 2; }
feature="$1"; shift
spec="docs/specs/$feature/design.md"
[ -f "$spec" ] || { echo "coverage.sh: no specification at $spec" >&2; exit 2; }

dirs=()
if [ $# -gt 0 ]; then
  for d in "$@"; do
    [ -d "$d" ] || { echo "coverage.sh: $d is not a directory" >&2; exit 2; }
    dirs+=("$d")
  done
else
  for d in Tests tests src AppTests app/src; do
    [ -d "$d" ] && dirs+=("$d")
  done
fi

# The criteria are the lines that the lint-ears hook checks, and the removed ones those that it accepts
# as removed: same rules as spec_criteria and is_ears in hooks/scripts/lib.sh.
ids="$(awk -v f="$feature" '
  function run(s, c,   n) { n = 0; while (substr(s, n + 1, 1) == c) n++; return n }
  function opens(s,   c, n) { sub(/^[ \t]+/, "", s); c = substr(s, 1, 1)
    if (c != "`" && c != "~") return 0
    n = run(s, c); if (n < 3) return 0
    if (c == "`" && index(substr(s, n + 1), "`")) return 0
    FC = c; return n }
  function closes(s, c, n,   m) { sub(/^[ \t]+/, "", s); m = run(s, c)
    return m >= n && substr(s, m + 1) ~ /^[[:space:]]*$/ }
  { L[NR] = $0 }
  END { for (i = 1; i <= NR; i++) {
    if (n = opens(L[i])) { c = FC; for (j = i + 1; j <= NR && !closes(L[j], c, n); j++) ; if (j <= NR) { i = j; continue } }
    l = L[i]
    if (l ~ /^##?#?#?#?#?[[:space:]]/) {
      inac = (l ~ /^####[[:space:]]+Acceptance Criteria/)
      if (l ~ /^##?[[:space:]]/) inreq = (l ~ /^##[[:space:]]+Requirements[[:space:]]*$/)
      if (l ~ /^###[[:space:]]+Requirement[[:space:]]+[0-9]/) { match(l, /[0-9]+/); r = substr(l, RSTART, RLENGTH) }
      continue
    }
    if (l ~ /^[[:space:]]*([-*+]|[0-9]+\.)?[[:space:]]*[*_]*\[REQ-[^]]*\]/ && (inreq || inac)) {
      match(l, /\[REQ-[^]]*\]/); id = substr(l, RSTART + 1, RLENGTH - 2)
      sub(/^[^]]*\][[:space:]]*/, "", l)
    } else if (inac && l ~ /^[[:space:]]*[0-9]+\.[[:space:]]/) {
      match(l, /[0-9]+/); id = "REQ-" f "-" r "." substr(l, RSTART, RLENGTH)
      sub(/^[[:space:]]*[0-9]+\.[[:space:]]+/, "", l)
    } else continue
    if (l ~ /^[*_]*~~([^~]|~[^~])+~~[*_]*[[:space:]]*[*_]*\([Rr]emoved([[:space:]:]([^()]|\([^()]*\))*)?\)[*_]*[[:space:]]*\.?[[:space:]]*$/) continue
    if (!seen[id]++) print id
  } }' "$spec")"

[ -n "$ids" ] || exit 0
[ ${#dirs[@]} -gt 0 ] || {
  echo "coverage.sh: no test directory found, give one: coverage.sh $feature <directory>" >&2
  printf '%s\n' "$ids" | sed 's/^/uncovered: /'; exit 0
}

escape() { sed 's/[][\.*^$+?(){}|/]/\\&/g'; }

printf '%s\n' "$ids" | while IFS= read -r id; do
  # A "_" may stand for the last dot: the name of a Kotlin function holds no dot.
  dashed="$(printf '%s' "$id" | escape | sed 's/\\\.\([0-9]*\)$/[._]\1/')"
  underscored="$(printf '%s' "$id" | tr '.-' '__' | escape)"
  grep -rIqE -e "(${dashed}|${underscored})([^0-9]|\$)" -- "${dirs[@]}" 2>/dev/null || echo "uncovered: $id"
done
exit 0
