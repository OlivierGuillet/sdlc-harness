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

run_real_case() { # run_real_case <function name>: run_case; without gitleaks, skips the case, or fails in CI
  if command -v gitleaks >/dev/null 2>&1; then run_case "$1"; return; fi
  if [ -n "${CI:-}" ]; then echo "FAIL $1: gitleaks is not installed"; FAILED=1; return; fi
  echo "skip $1: gitleaks is not installed"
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

yaml() { # yaml <file> <jq arguments>: queries a YAML file. Ruby reads the key "on" as true.
  local file="$1"; shift
  ruby -ryaml -rjson -e 'puts JSON.dump(YAML.load_file(ARGV[0]))' "$file" | jq -c "$@"
}

expect_yaml() { # expect_yaml <file> <jq filter> <expected compact JSON>
  local value; value="$(yaml "$1" "$2")" || fail "cannot read $(basename "$1")"
  [ "$value" = "$3" ] || fail "$(basename "$1"): $2 is $value"
}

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

need_copier() { # call it before the first case that needs Copier: skips the rest of the script, or fails in CI
  command -v copier >/dev/null 2>&1 && return 0
  if [ -n "${CI:-}" ]; then echo "FAIL $(basename "$0"): copier is not installed"; exit 1; fi
  echo "skip $(basename "$0"): copier is not installed"
  exit "$FAILED"
}

# template_repository: prints a temporary repository whose only commit holds the template as it
# is in the working tree, uncommitted files included. It is made once per test script. Call it in a
# subshell, because it isolates git.
template_repository() {
  isolate_git
  local template="$TMP_ROOT/template repository" file
  if [ ! -d "$template" ]; then
    git init -q -b main "$template" || return 1
    git -C "$REPO" ls-files -z --cached --others --exclude-standard -- copier.yml project |
      while IFS= read -r -d '' file; do
        [ -e "$REPO/$file" ] || continue # deleted, not committed yet
        mkdir -p "$template/$(dirname "$file")" && cp -p "$REPO/$file" "$template/$file" || return 1
      done || return 1
    git -C "$template" add -A &&
      git -C "$template" -c user.name=t -c user.email=t@t commit -q --allow-empty -m template || return 1
  fi
  printf '%s' "$template"
}

# isolated_copier <argument>...: runs Copier without the settings and the git configuration of the user
isolated_copier() (
  isolate_git
  export COPIER_SETTINGS_PATH="$TMP_ROOT/copier-settings.yml"
  echo "{}" > "$COPIER_SETTINGS_PATH"
  copier "$@" </dev/null
)

# generate <template> <directory> [question=value ...]: generates a project from the last commit
# of a template and returns Copier's status. The platform is Android unless it is given. The name and
# the identifier have a default value.
generate() (
  template="$1"; directory="$2"; shift 2
  platform=android
  for answer in "$@"; do
    case "$answer" in platform=*) platform="${answer#*=}" ;; esac
  done
  case "$platform" in ios) id=bundle_id ;; *) id=application_id ;; esac
  data=(--data project_name="My App" --data "$id=com.example.myapp" --data "platform=$platform")
  for answer in "$@"; do data+=(--data "$answer"); done
  isolated_copier copy --defaults --quiet --vcs-ref HEAD "${data[@]}" "$template" "$directory"
)

# render <directory> [question=value ...]: same, with the template of the working tree
render() {
  local template; template="$(template_repository)" || return 1
  generate "$template" "$@"
}

# render_ios <directory> [question=value ...]: same, for an iOS project
render_ios() {
  local directory="$1"; shift
  render "$directory" platform=ios "$@"
}

# For the scripts of tests/android, which build a generated project.

# use_build_tools <project>: exports the JDK and the Android SDK that its check script finds, for the
# commands that call Gradle themselves
use_build_tools() {
  local settings; settings="$("$1/scripts/check.sh" env)" || return 1
  JAVA_HOME="$(printf '%s\n' "$settings" | sed -n 's/^JAVA_HOME=//p')"
  ANDROID_HOME="$(printf '%s\n' "$settings" | sed -n 's/^ANDROID_HOME=//p')"
  export JAVA_HOME ANDROID_HOME
  unset ANDROID_SDK_ROOT # deprecated; the Android plugin stops when it differs from ANDROID_HOME
}

# stop_gradle_at_exit <project>: one daemon has not enough memory to build several generated projects,
# and hangs. This stops every daemon of the same Gradle version and Gradle user home.
stop_gradle_at_exit() {
  BUILT_PROJECT="$1"
  trap '(use_build_tools "$BUILT_PROJECT" && cd "$BUILT_PROJECT" && ./gradlew --stop) </dev/null >/dev/null 2>&1; rm -rf "$TMP_ROOT"' EXIT
}

fail_with_log() { # fail_with_log <message> <file>: aborts the current case and shows the end of the output
  fail "$1. The end of the output:
$(tail -n 60 "$2")"
}
