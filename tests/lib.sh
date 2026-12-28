#!/usr/bin/env bash
# Shared helpers for the harness test scripts. Source it first:
#   . "$(dirname "$0")/lib.sh"
# Every case gets a fresh project directory whose name contains a space.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MARKER='<!-- harness-sdlc:project-claude-md -->'
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT
FAILED=0

new_project() { # prints the path of a fresh "my project" directory
  local dir
  dir="$(mktemp -d "$TMP_ROOT/case.XXXXXX")/my project"
  mkdir -p "$dir"
  printf '%s' "$dir"
}

new_harness_project() { # same, opted in to the harness
  local dir
  dir="$(new_project)"
  touch "$dir/.harness"
  printf '%s' "$dir"
}

run_case() { # run_case <function name>; the case runs in a subshell
  local out
  if out="$("$1" 2>&1)"; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    [ -n "$out" ] && printf '     %s\n' "$out"
    FAILED=1
  fi
}

fail() { echo "$*"; exit 1; } # aborts the current case

finish() { exit "$FAILED"; }

fake_check() { # fake_check <checkout>: installs a scripts/check.sh that logs its calls
  mkdir -p "$1/scripts"
  cat > "$1/scripts/check.sh" <<'FAKE'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "${1:-}" "${2:-}" "$PWD" >> "$CHECK_LOG"
[ -z "${CHECK_OUTPUT:-}" ] || printf '%s\n' "$CHECK_OUTPUT"
if [ -n "${CHECK_SLEEP:-}" ]; then
  sleep "$CHECK_SLEEP" & printf '%s\n%s\n' "$$" "$!" > "$CHECK_PID"; wait
fi
exit "${CHECK_EXIT:-0}"
FAKE
  chmod +x "$1/scripts/check.sh"
}

# isolate_git: the current case ignores the global and system git configuration
isolate_git() { export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1; }

git_repo() { # git_repo <dir>: repository on main with one empty commit
  git init -q -b main "$1"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
}

commit_all() { # commit_all <dir> <message>
  git -C "$1" add -A
  git -C "$1" -c user.name=t -c user.email=t@t commit -q -m "$2"
}

real() { # real <dir>: physical path
  (cd "$1" && pwd -P)
}

calls() { # number of calls logged by the fake check script
  if [ -f "${CHECK_LOG:-}" ]; then wc -l < "$CHECK_LOG" | tr -d ' '; else echo 0; fi
}
