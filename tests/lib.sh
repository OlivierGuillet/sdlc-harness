#!/usr/bin/env bash
# Shared helpers for the harness test scripts. Source it first:
#   . "$(dirname "$0")/lib.sh"
# Every case gets a fresh project directory whose name contains a space.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MARKER='<!-- harness-sdlc:project-claude-md -->'
# A fake secret, assembled here, so that no file holds a string that looks like one. It never was one.
SECRET="$(printf '%s%s%s' gh p_q8Zr3LmX7cVb2NtY5w Kd9PsF4hJa6GeU1oTi)"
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

# For the scripts of tests/android and tests/ios, which build a generated project.

# included <feature> [combination]: is it in the combination, $COMBINATION by default? A combination is "base",
# without any feature, or features joined by "-".
included() {
  case "-${2:-$COMBINATION}-" in *"-$1-"*) return 0 ;; *) return 1 ;; esac
}

feature_answers() { # feature_answers <combination> <feature> ...: prints the answer to the question of each feature
  local combination="$1" feature; shift
  for feature in "$@"; do
    if included "$feature" "$combination"; then echo "$feature=true"; else echo "$feature=false"; fi
  done
}

# generate_committed <platform> <directory> [question=value ...]: generates a project from the template of the
# working tree, adds the harness to it as new-project.sh does, and commits it. Nothing is built.
generate_committed() {
  local platform="$1" directory="$2"; shift 2
  if [ -n "$(ls -A "$directory" 2>/dev/null)" ]; then echo "$(basename "$0"): $directory is not empty" >&2; return 1; fi
  command -v copier >/dev/null 2>&1 || { echo "$(basename "$0"): copier is not installed" >&2; return 1; }
  isolate_git
  render "$directory" "platform=$platform" "$@" && git_repo "$directory" &&
    setup_without_xcode_skills "$platform" "$directory" &&
    commit_all "$directory" "Generate the project"
}

# setup_without_xcode_skills <platform> <directory>: runs the setup script of the platform, as it is for Android, without the export of
# the Xcode skills. The tests that build generated projects do not check the skills, and the export opens the
# Xcode application: on the macOS image of GitHub, Xcode never answers and each export loses 90 seconds. The
# setup uses xcrun for nothing else, so a stand-in that fails, first on the PATH of the setup alone, skips the
# export; the check script and the builds that follow get the real xcrun. Of the output of the setup, only the
# warning that xcrun has no agent command is dropped, because it would mislead here; the other lines stay.
setup_without_xcode_skills() {
  local stub="$TMP_ROOT/no-xcrun" status=0
  if [ "$1" != ios ]; then "$REPO/templates/$1-setup.sh" "$2" > /dev/null; return; fi
  mkdir -p "$stub" && printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun" && chmod +x "$stub/xcrun" || return 1
  PATH="$stub:$PATH" "$REPO/templates/$1-setup.sh" "$2" > /dev/null 2> "$TMP_ROOT/setup.err" || status=$?
  grep -vF "'xcrun agent' not available" "$TMP_ROOT/setup.err" >&2 || true
  return "$status"
}

fail_with_log() { # fail_with_log <message> <file>: aborts the current case and shows the end of the output
  fail "$1. The end of the output:
$(tail -n 60 "$2")"
}

# For their defects.sh. They set PROJECT, the current directory; FRESH, its commit without a defect; and LOG,
# which gets what the current command wrote.

restore() { git -C "$PROJECT" reset -q --hard "$FRESH" && git -C "$PROJECT" clean -fdq; } # removes the defect

try() { # try <function>: runs the case, then restores the project
  run_case "$1"
  restore && return
  echo "FAIL $(basename "$0"): the project could not be restored after $1"
  exit 1
}

edit() { # edit <file> <sed expression>: fails when it changes nothing
  sed "$2" "$1" > "$TMP_ROOT/edited" || fail "cannot edit $1"
  ! cmp -s "$1" "$TMP_ROOT/edited" || fail "the defect was not planted in $1"
  cat "$TMP_ROOT/edited" > "$1"
}

changed_files() { git status --porcelain | sed 's/^...//'; }

run_check() { # run_check <argument>...: runs the check script, with its status in STATUS and its output in LOG
  STATUS=0
  scripts/check.sh "$@" > "$LOG" 2>&1 || STATUS=$?
}

# run_security <platform>: runs the security script on the last commit, with its status in STATUS and what it
# wrote in LOG
run_security() {
  STATUS=0
  mkdir -p "$TMP_ROOT/home" # Semgrep writes in the home directory.
  HOME="$TMP_ROOT/home" GITHUB_STEP_SUMMARY="$TMP_ROOT/summary.md" \
    "$REPO/ci/$1-security.sh" . > "$LOG" 2>&1 || STATUS=$?
  cat "$TMP_ROOT/summary.md" >> "$LOG" # the same lines, plus what only the summary would hold
  : > "$TMP_ROOT/summary.md"
}

expect_accepted() { [ "$STATUS" = 0 ] || fail_with_log "refused, with status $STATUS" "$LOG"; }

expect_refused() { [ "$STATUS" != 0 ] || fail_with_log "accepted" "$LOG"; }

expect_named() { # expect_named <text>...: one line of the output holds all of them
  local text lines; lines="$(cat "$LOG")"
  for text in "$@"; do
    lines="$(printf '%s\n' "$lines" | grep -F -e "$text")" || fail_with_log "no line with: $*" "$LOG"
  done
}

expect_reported() { # expect_reported <tool> <text>...: the tool refused the project, in a line with all the texts
  local tool="$1"; shift
  [ "$STATUS" = 1 ] || fail_with_log "status $STATUS instead of 1" "$LOG"
  ! grep -q 'could not run' "$LOG" || fail_with_log "a tool could not run" "$LOG"
  awk -v title="### $tool" '/^##/ { inside = ($0 == title) } inside' "$LOG" > "$TMP_ROOT/section"
  mv "$TMP_ROOT/section" "$LOG"
  expect_named "$@"
}

# For the scripts of tests/android.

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

# For tests/ios.

# running_commands <process>: prints the commands that this script waits for, without the shells between them and
# what they start themselves, for example "/.../xcodebuild test-without-building ...". It leaves out what <process>,
# a child of this script, runs.
running_commands() {
  ps -axo pid=,ppid=,command= | awk -v script="$$" -v self="$1" '
    { pid = $1; parent[pid] = $2; name = $3; sub(/.*\//, "", name)
      shell[pid] = name ~ /^-?(ba|z|da)?sh$/; waits[pid] = name ~ /^\(?sleep\)?$/
      $1 = $2 = ""; command[pid] = substr($0, 3, 160) }
    END {
      for (pid in command) {
        if (shell[pid] || waits[pid]) continue
        above = parent[pid]
        while (shell[above] && above != script && above != self) above = parent[above]
        if (above == script) print command[pid]
      }
    }'
}

# show_progress: until the script ends, prints every minute what is running and the load of the machine. The scripts
# keep the output of a check until its end, so a run that is stopped would not say where it was.
show_progress() {
  (
    trap - EXIT
    self="$(exec sh -c 'echo "$PPID"')"
    # sleep must not keep the output of the script open after its end.
    while sleep "${PROGRESS_INTERVAL:-60}" > /dev/null 2>&1 && kill -0 "$$" 2> /dev/null; do
      running="$(running_commands "$self" | tr '\n' ';')"
      printf '     %s %s (load %s)\n' "$(date +%T)" "${running%;}" "$(uptime | sed 's/.*averages\{0,1\}: *//')"
    done
  ) &
  PROGRESS=$!
  disown "$PROGRESS" # so that bash says nothing when it is stopped
  trap 'kill "$PROGRESS" 2> /dev/null; rm -rf "$TMP_ROOT"' EXIT
}

# ios_test_results <project>: prints the result and the name of each test that the last check of the project
# ran, for example "Passed REQ-ios-template-2.1 shows a light or dark screen", in the order of the names
ios_test_results() {
  xcrun xcresulttool get test-results tests --path "$1/.build/tests.xcresult" < /dev/null |
    jq -r '[.. | objects | select(.nodeType? == "Test Case")] | sort_by(.name)[] | "\(.result) \(.name)"'
}

# For the tests of the security scripts of ci/, with fake tools: a fake writes the report, the errors and
# the status that the case gives it.

TOOLS="gitleaks mobsfscan semgrep osv-scanner"

display_name() {
  case "$1" in semgrep) echo Semgrep ;; osv-scanner) echo OSV-Scanner ;; *) echo "$1" ;; esac
}

# fake_security_tools: sets FAKE (what the fake tools do and what they were called with) and SUMMARY, and
# puts the fake tools, which find nothing, first on the PATH
fake_security_tools() {
  local bin tool
  FAKE="$(mktemp -d "$TMP_ROOT/fake.XXXXXX")"; export FAKE
  SUMMARY="$FAKE/summary.md"; export GITHUB_STEP_SUMMARY="$SUMMARY"
  export TMPDIR="$FAKE/tmp dir"; mkdir "$TMPDIR"
  unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
  bin="$FAKE/bin"; mkdir "$bin"
  cat > "$bin/fake" <<'TOOL'
#!/usr/bin/env bash
tool="$(basename "$0")"; report=/dev/stdout; previous=""
{ printf '%s' "$tool"; printf '|%s' "$@"; printf '|\n'; } >> "$FAKE/log"
find . -type f > "$FAKE/$tool.files"
if [ "$tool" = gitleaks ]; then
  echo "${GITLEAKS_CONFIG-${GITLEAKS_CONFIG_TOML-unset}}" > "$FAKE/gitleaks.config"
  git log -p HEAD > "$FAKE/gitleaks.gitlog"
fi
for argument in "$@"; do
  case "$argument" in */gradle.lockfile | */Package.resolved) cat "$argument" >> "$FAKE/lockfiles" ;; esac
  [ "$previous" != --report-path ] || report="$argument"
  previous="$argument"
done
[ ! -f "$FAKE/$tool.err" ] || cat "$FAKE/$tool.err" >&2
# The fakes do not know where the script put the export: @ROOT@ in a report is the current directory.
[ ! -f "$FAKE/$tool.json" ] || sed "s|@ROOT@|$PWD|g" "$FAKE/$tool.json" > "$report"
[ ! -f "$FAKE/$tool.status" ] || exit "$(cat "$FAKE/$tool.status")"
TOOL
  chmod +x "$bin/fake"
  for tool in $TOOLS; do ln -s fake "$bin/$tool"; clean "$tool"; done
  PATH="$bin:$PATH"
}

tool_reports() { # tool_reports <tool> <status> <report>
  printf '%s' "$2" > "$FAKE/$1.status"; printf '%s' "$3" > "$FAKE/$1.json"
}
clean() { # clean <tool>: the tool finds nothing
  case "$1" in
    gitleaks) tool_reports gitleaks 0 '[]' ;;
    mobsfscan) tool_reports mobsfscan 0 '{"errors": [], "results": {}}' ;;
    semgrep) tool_reports semgrep 0 '{"errors": [], "results": []}' ;;
    osv-scanner) tool_reports osv-scanner 0 '{"results": []}' ;;
  esac
}
# finding <tool>: the tool finds one thing. Every field that can quote the code holds the secret. The test
# script sets FOUND_FILE, FOUND_BY_MOBSFSCAN, FOUND_BY_SEMGREP, FOUND_PACKAGE and FOUND_VERSION.
finding() {
  case "$1" in
    gitleaks) tool_reports gitleaks 42 '[{"RuleID": "github-pat", "Description": "'"$SECRET"'", "StartLine": 7,
      "Match": "'"$SECRET"'", "Secret": "'"$SECRET"'", "File": "'"$FOUND_FILE"'", "Commit": "0123abcd", "Message": "'"$SECRET"'"}]' ;;
    mobsfscan) tool_reports mobsfscan 0 '{"errors": [], "results": {"'"$FOUND_BY_MOBSFSCAN"'": {"metadata": {"severity": "INFO",
      "description": "'"$SECRET"'"}, "files": [{"file_path": "@ROOT@/'"$FOUND_FILE"'", "match_lines": [8, 9], "match_string": "'"$SECRET"'"}]}}}' ;;
    semgrep) tool_reports semgrep 0 '{"errors": [], "results": [{"check_id": "'"$FOUND_BY_SEMGREP"'", "path": "@ROOT@/'"$FOUND_FILE"'",
      "start": {"line": 9}, "extra": {"severity": "INFO", "lines": "'"$SECRET"'", "message": "'"$SECRET"'"}}]}' ;;
    osv-scanner) tool_reports osv-scanner 1 '{"results": [{"source": {"path": "/x/lockfile"}, "packages": [{"package": {"name":
      "'"$FOUND_PACKAGE"'", "version": "'"$FOUND_VERSION"'"}, "vulnerabilities": [{"id": "GHSA-0000", "aliases": ["CVE-1111"], "details": "'"$SECRET"'"}]}]}]}' ;;
  esac
}

hardening_report() { # the report of mobsfscan with the rules of $HARDENING, which have no file
  local rule results=""
  for rule in $HARDENING; do results="$results${results:+, }\"$rule\": {\"metadata\": {\"severity\": \"INFO\"}}"; done
  tool_reports mobsfscan 0 "{\"errors\": [], \"results\": {$results}}"
}

# check: runs $SCRIPT, the script under test, on the project P
check() { STATUS=0; : > "$SUMMARY"; : > "$FAKE/log"; OUT="$("$SCRIPT" "$P" 2>&1)" || STATUS=$?; }
calls_of() { grep -c "^$1|" "$FAKE/log" || true; }
call_of() { grep "^$1|" "$FAKE/log"; }
assert_status() { [ "$STATUS" = "$1" ] || fail "${2:-}: status $STATUS instead of $1: $OUT"; }
assert_shows() { # in the output and in the summary
  printf '%s' "$OUT" | grep -qF -e "$1" || fail "no '$1' in the output: $OUT"
  grep -qF -e "$1" "$SUMMARY" || fail "no '$1' in the summary: $(cat "$SUMMARY")"
}
assert_call() { # assert_call <tool> <text>: the call of the tool holds the text
  case "$(call_of "$1")" in *"$2"*) ;; *) fail "no '$2' in the call: $(cat "$FAKE/log")" ;; esac
}
assert_could_not_run() { # assert_could_not_run <tool> <what the case did>
  assert_status 1 "$1, $2"
  assert_shows "$(display_name "$1") could not run"
}
