#!/usr/bin/env bash
# Shared helpers for harness-sdlc hooks. Source it first thing in every hook:
#   . "$(dirname "$0")/lib.sh"
# It reads the hook JSON from stdin into HOOK_INPUT, resolves the project root
# into ROOT, and EXITS 0 SILENTLY when the project has no .harness marker.

set -euo pipefail

HOOK_INPUT="$(cat || true)"

if ! command -v jq >/dev/null 2>&1; then
  # Without jq we cannot parse anything; never block because of a missing tool.
  exit 0
fi

ROOT="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(printf '%s' "$HOOK_INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)"
fi

# The marker gate: no marker, no guardrails.
if [ -z "$ROOT" ] || [ ! -f "$ROOT/.harness" ]; then
  exit 0
fi

# --- helpers -----------------------------------------------------------------

input_field() { # input_field <jq filter>
  printf '%s' "$HOOK_INPUT" | jq -r "$1 // empty" 2>/dev/null || true
}

# Path of the file targeted by Write/Edit/MultiEdit/NotebookEdit, relative to ROOT.
target_rel_path() {
  local p
  p="$(input_field '.tool_input.file_path // .tool_input.notebook_path')"
  [ -n "$p" ] || return 0
  case "$p" in
    "$ROOT"/*) p="${p#"$ROOT"/}" ;;
    /*) ;; # outside the project: keep absolute
  esac
  # A worktree inside the project (Claude Code: .claude/worktrees/<name>/,
  # superpowers: .worktrees/<name>/) holds a full checkout: classify the path
  # as if it were relative to that checkout.
  case "$p" in
    .claude/worktrees/*/*) p="${p#.claude/worktrees/*/}" ;;
    .worktrees/*/*) p="${p#.worktrees/*/}" ;;
  esac
  printf '%s' "$p"
}

# True when the path is production or test code that requires a spec.
is_code_file() {
  local rel="$1" base
  base="$(basename "$rel")"
  case "$rel" in
    /*) return 1 ;;                                   # outside the project
    docs/*|.claude/*|.kiro/*|.github/*|.harness) return 1 ;;
  esac
  case "$base" in
    Package.swift|Podfile|Cartfile|build.gradle|build.gradle.kts|settings.gradle|settings.gradle.kts) return 1 ;;
  esac
  case "$base" in
    *.swift|*.m|*.mm|*.h|*.c|*.cc|*.cpp|*.hpp|*.kt|*.kts|*.java|*.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.mts|*.cts|*.py|*.rb|*.go|*.rs|*.dart|*.cs|*.php|*.scala|*.vue|*.svelte|*.astro|*.html|*.css|*.scss|*.sass|*.less) return 0 ;;
  esac
  return 1
}

# Print "<line>\t<text>" for every EARS-checked line of a spec file:
#  - numbered items under a "#### Acceptance Criteria" heading;
#  - explicit-ID lines, whose first content is "[REQ-...]" after optional
#    indentation, list marker (-, *, +, 1.) and emphasis (** or _). In a file
#    named design.md they count only inside the "## Requirements" section (up to
#    the next "#" or "##" heading) or an Acceptance Criteria block, so design
#    prose that cites an ID is left alone.
# Fenced code blocks (``` and ~~~) are skipped.
spec_criteria() {
  local isdesign=0
  [ "$(basename "$1")" = design.md ] && isdesign=1
  awk -v isdesign="$isdesign" '
    /^[[:space:]]*(```|~~~)/ { infence = !infence; next }
    infence { next }
    /^#{1,6}[[:space:]]/ {
      inac = ($0 ~ /^####[[:space:]]+Acceptance Criteria/)
      if ($0 ~ /^#{1,2}[[:space:]]/) inreq = ($0 ~ /^##[[:space:]]+Requirements[[:space:]]*$/)
      next
    }
    /^[[:space:]]*([-*+]|[0-9]+\.)?[[:space:]]*[*_]*\[REQ-[^]]*\]/ && (isdesign != 1 || inreq || inac) {
      t=$0; sub(/^[^]]*\][[:space:]]*/, "", t); printf "%d\t%s\n", NR, t; next
    }
    inac && /^[[:space:]]*[0-9]+\.[[:space:]]/ { t=$0; sub(/^[[:space:]]*[0-9]+\.[[:space:]]+/, "", t); printf "%d\t%s\n", NR, t }
  ' "$1"
}

# True when a sentence follows an EARS pattern (English keywords, any case).
is_ears() {
  local s
  # A criterion struck through as a whole and marked "(removed)" is a removed
  # one, kept so that the numbering never changes (ears-spec skill). The struck
  # span holds no "~~", so text between two struck parts is still checked.
  printf '%s' "$1" \
    | grep -Eq '^[*_]*~~([^~]|~[^~])+~~[*_]*[[:space:]]*[*_]*\([Rr]emoved\)[*_]*[[:space:]]*\.?[[:space:]]*$' \
    && return 0
  # Drop each struck span on its own (never the text between two of them), then
  # the spaces and markup a struck first word leaves at the start.
  s="$(printf '%s' "$1" | sed -E 's/~~([^~]|~[^~])*~~//g; s/^[[:space:]*_`]+//')"
  printf '%s' "$s" | grep -Eiq '^(when|while|if|where|the)[[:space:],].*[[:space:]]shall([[:space:]]|$|[,.;:])'
}

# True when the project-relative path is a spec file: docs/specs/<feature>/design.md
# or docs/specs/<feature>/requirements.md (legacy), one directory level only.
is_spec_file() { # is_spec_file <rel-path>
  case "$1" in
    docs/specs/*/*/*) return 1 ;;
    docs/specs/*/design.md|docs/specs/*/requirements.md) return 0 ;;
  esac
  return 1
}

# Print the absolute path of every existing spec file (see is_spec_file).
spec_files() {
  local f
  for f in "$ROOT"/docs/specs/*/design.md "$ROOT"/docs/specs/*/requirements.md; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
  return 0
}

deny_tool() { # deny_tool <reason>
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}
