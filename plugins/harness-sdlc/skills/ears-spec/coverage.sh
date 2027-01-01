#!/usr/bin/env bash
# Lists the acceptance criteria of docs/specs/<feature>/design.md that no test mentions.
# Usage, at the root of the project: coverage.sh <feature> [directory ...]
# Prints "uncovered: <ID>" for each one. Exit status: 0 when the check could be made, 2 for a
# missing argument, specification or directory.
# An ID is covered by REQ-<feature>-<n>.<m> or REQ_<feature>_<n>_<m>, as long as no digit follows:
# REQ-a-1.1 is not in REQ-a-1.10, and REQ_a_1_1_does_this is in REQ_a_1_1.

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
    if (l ~ /^### Requirement [0-9]+/) { match(l, /[0-9]+/); r = substr(l, RSTART, RLENGTH) }
    if (l ~ /^#### Acceptance Criteria/) { a = 1; continue }
    if (l ~ /^#/) a = 0
    # A removed criterion, struck through as a whole, needs no test (the same rule as the lint).
    if (a && l ~ /^[0-9]+\.[ \t]+[*_]*~~.*~~[*_]*[ \t]*[*_]*\([Rr]emoved/) continue
    if (a && l ~ /^[0-9]+\./) { split(l, p, "."); print "REQ-" f "-" r "." p[1] }
  } }' "$spec")"

[ -n "$ids" ] || exit 0
[ ${#dirs[@]} -gt 0 ] || { printf '%s\n' "$ids" | sed 's/^/uncovered: /'; exit 0; }

escape() { sed 's/[][\.*^$+?(){}|/]/\\&/g'; }

printf '%s\n' "$ids" | while IFS= read -r id; do
  dashed="$(printf '%s' "$id" | escape)"
  underscored="$(printf '%s' "$id" | tr '.-' '__')"
  grep -rIqE -e "(${dashed}|${underscored})([^0-9]|\$)" -- "${dirs[@]}" 2>/dev/null || echo "uncovered: $id"
done
exit 0
