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
    docs/*|.claude/*|.github/*|.harness) return 1 ;;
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
#    indentation, list marker (-, *, +, 1.) and emphasis (** or _). They count
#    only inside the "## Requirements" section (up to the next "#" or "##"
#    heading) or an Acceptance Criteria block, so design prose that cites an ID
#    is left alone.
# Fenced code blocks are skipped: a fence opens on 3+ backticks or tildes (a
# backtick fence has no backtick in its info string) and closes on a line of the
# same character, at least as long, with nothing else. An opening with no
# closing line is plain text, so an unclosed fence never hides what follows.
spec_criteria() {
  awk '
    function run(s, c,   n) { n = 0; while (substr(s, n + 1, 1) == c) n++; return n }
    function opens(s,   c, n) { # fence character and length when s opens a fence
      sub(/^[ \t]+/, "", s); c = substr(s, 1, 1)
      if (c != "`" && c != "~") return 0
      n = run(s, c)
      if (n < 3) return 0
      if (c == "`" && index(substr(s, n + 1), "`")) return 0
      FC = c; return n
    }
    function closes(s, c, n,   m) {
      sub(/^[ \t]+/, "", s); m = run(s, c)
      return m >= n && substr(s, m + 1) ~ /^[[:space:]]*$/
    }
    { L[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        if (n = opens(L[i])) {
          c = FC
          for (j = i + 1; j <= NR && !closes(L[j], c, n); j++) ;
          if (j <= NR) { i = j; continue }
        }
        l = L[i]
        if (l ~ /^#{1,6}[[:space:]]/) {
          inac = (l ~ /^####[[:space:]]+Acceptance Criteria/)
          if (l ~ /^#{1,2}[[:space:]]/) inreq = (l ~ /^##[[:space:]]+Requirements[[:space:]]*$/)
        } else if (l ~ /^[[:space:]]*([-*+]|[0-9]+\.)?[[:space:]]*[*_]*\[REQ-[^]]*\]/ && (inreq || inac)) {
          t = l; sub(/^[^]]*\][[:space:]]*/, "", t); printf "%d\t%s\n", i, t
        } else if (inac && l ~ /^[[:space:]]*[0-9]+\.[[:space:]]/) {
          t = l; sub(/^[[:space:]]*[0-9]+\.[[:space:]]+/, "", t); printf "%d\t%s\n", i, t
        }
      }
    }
  ' "$1"
}

# True when a sentence follows an EARS pattern (English keywords, any case).
is_ears() {
  local s
  # A criterion struck through as a whole and marked "(removed)" or
  # "(removed <reason>)" is a removed one, kept so that the numbering never
  # changes (ears-spec skill). The reason follows a space or a colon and may
  # hold parentheses, balanced and one level deep. The struck span holds no
  # "~~", so text between two struck parts is still checked.
  printf '%s' "$1" \
    | grep -Eq '^[*_]*~~([^~]|~[^~])+~~[*_]*[[:space:]]*[*_]*\([Rr]emoved([[:space:]:]([^()]|\([^()]*\))*)?\)[*_]*[[:space:]]*\.?[[:space:]]*$' \
    && return 0
  # Drop each struck span on its own (never the text between two of them), then
  # the spaces and markup a struck first word leaves at the start.
  s="$(printf '%s' "$1" | sed -E 's/~~([^~]|~[^~])*~~//g; s/^[[:space:]*_`]+//')"
  printf '%s' "$s" | grep -Eiq '^(when|while|if|where|the)[[:space:],].*[[:space:]]shall([[:space:]]|$|[,.;:])'
}

# True when the project-relative path is a spec file: docs/specs/<feature>/design.md,
# one directory level only.
is_spec_file() { # is_spec_file <rel-path>
  case "$1" in
    docs/specs/*/*/*) return 1 ;;
    docs/specs/*/design.md) return 0 ;;
  esac
  return 1
}

# Print the absolute path of every existing spec file (see is_spec_file).
spec_files() {
  local f
  for f in "$ROOT"/docs/specs/*/design.md; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
  return 0
}

deny_tool() { # deny_tool <reason>
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

# Physical absolute path of an existing directory; prints nothing and returns 1 otherwise.
real_dir() { # real_dir <dir>
  [ -d "$1" ] || return 1
  (cd "$1" 2>/dev/null && pwd -P) || return 1
}

# Physical git directory shared by a repository and all its worktrees; prints
# nothing and returns 1 outside a repository.
git_common_dir() { # git_common_dir <dir>
  local common
  common="$(git -C "$1" rev-parse --git-common-dir 2>/dev/null)" || return 1
  case "$common" in /*) ;; *) common="$1/$common" ;; esac # relative to <dir>
  real_dir "$common"
}

# Physical root of the checkout that holds <dir>: the project root, or the git
# worktree of the project's own repository that lies inside it. Another
# repository nested in the project (vendored code, a submodule) is not a
# checkout: the project root stands for it.
checkout_root() { # checkout_root <dir>
  local proot top common
  proot="$(real_dir "$ROOT")" || return 1
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || top=""
  case "$top" in
    "$proot"/*)
      if common="$(git_common_dir "$proot")" && [ "$common" = "$(git_common_dir "$top")" ]; then
        printf '%s' "$top"
        return 0
      fi
      ;;
  esac
  printf '%s' "$proot"
}

# Directory of the files the hooks keep for a project or checkout:
# <git dir>/harness, or <git dir>/harness/<path> when it is the subdirectory
# <path> of its repository. Prints nothing and returns 1 outside a repository.
harness_state_dir() { # harness_state_dir <dir>
  local git_dir prefix
  git_dir="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  prefix="$(git -C "$1" rev-parse --show-prefix 2>/dev/null)" || return 1
  printf '%s' "$git_dir/harness${prefix:+/${prefix%/}}"
}

# Status 0 when <checkout>/scripts/check.sh is a regular, executable file.
check_script() { # check_script <checkout>
  [ -f "$1/scripts/check.sh" ] && [ -x "$1/scripts/check.sh" ]
}

# Copy the last <n> characters of standard input to standard output.
tail_chars() { # tail_chars <n>
  local s len
  s="$(cat)"
  len=${#s}
  if [ "$len" -le "$1" ]; then printf '%s' "$s"; else printf '%s' "${s:$((len - $1))}"; fi
}
