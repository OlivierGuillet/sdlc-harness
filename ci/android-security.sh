#!/usr/bin/env bash
# Runs the four security tools on an Android project: gitleaks, mobsfscan, Semgrep and OSV-Scanner.
# The shared workflow calls it, after ci/install-security-tools.sh has put the tools on the PATH.
#
#   ci/android-security.sh <project>
#
# <project> is the root of a git repository with its full history. Every tool runs, then the status is
# 0 when none of them reported something, 1 when one did or could not run. The findings go to the
# standard output and to $GITHUB_STEP_SUMMARY. They name the rule and the place, never the code found
# there, which may be a secret.
#
# Exceptions of the project: .gitleaks.toml, .mobsf, .semgrep-exceptions, osv-scanner.toml.
set -uo pipefail
unset CDPATH

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
if [ "$#" -ne 1 ] || ! project="$(cd -- "$1" 2>/dev/null && pwd -P)"; then
  echo "Usage: ci/android-security.sh <project>" >&2
  exit 1
fi
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)" || exit 1
commit="$work/commit" # the files of the commit
report="$work/report.json"
errors="$work/errors.txt" # what the current tool, or Gradle, wrote on its standard error
rows="$work/rows.md"
failed=0

say() { # say <line> ...: on the standard output and in the summary of the run
  printf '%s\n' "$@"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n' "$@" >> "$GITHUB_STEP_SUMMARY"
}

# Hides what may be a secret in the errors of a tool, which quote the code or the configuration.
# A quotation may hold line breaks, so they are replaced while it is searched.
mask_errors() {
  LC_ALL=C tr '\n' '\001' | LC_ALL=C sed -E -e 's/`[^`]*`/`REDACTED`/g' -e 's/[A-Za-z0-9_+=-]{20,}/REDACTED/g' |
    LC_ALL=C tr '\001' '\n' | tail -n 40
}

could_not_run() { # could_not_run <tool> <reason>
  say "" "**$1 could not run**: $2. See the log of this step."
  mask_errors < "$errors"
  failed=1
}

# run <directory> <command> ...: runs a tool with its report in $report, its errors in $errors and
# its status in $status. gitleaks writes the report itself.
run() {
  local directory="$1"; shift
  : > "$report"; : > "$errors"; status=0
  (cd "$directory" && "$@") > "$report" 2> "$errors" < /dev/null || status=$?
}

installed() { # installed <tool> <command>: false, after saying so, without the command
  : > "$errors"
  command -v "$2" > /dev/null 2>&1 || { could_not_run "$1" "it is not installed"; return 1; }
}

# write_rows <jq filter> [jq option ...]: writes a table row per finding of the report. Fails unless the
# report is a JSON document of the expected form.
write_rows() {
  local filter="$1"; shift
  jq -nr --arg root "$commit/" "$@" '
    def cell: if . == null or . == "" then "-" else tostring | gsub("[[:cntrl:]]+"; " ") | gsub("\\|"; "\\|") end;
    def row: "| " + (map(cell) | join(" | ")) + " |";
    def place: if type == "string" then ltrimstr($root) | ltrimstr("./") else . end;
    def expect($type): if type == $type then . else error("unexpected form") end;
    input | '"$filter" "$report" > "$rows" 2>/dev/null
}

unread_files() { # prints the files whose code the tool did not understand, according to its report
  write_rows '[.errors[] | objects | .path // empty | place | cell] | unique | select(length > 0) | join(", ")' && cat "$rows"
}

show_rows() { # show_rows <columns> <advice>
  if [ ! -s "$rows" ]; then say "" "Nothing to report."; return; fi
  say "" "| $1 |" "|$(printf '%s' "$1" | sed -e 's/[^|]*/---/g')|" "$(cat "$rows")" "" "$2"
  failed=1
}

run_gitleaks() {
  local tool=gitleaks setting count=0 config=() git_env=(GIT_NO_REPLACE_OBJECTS=1)
  installed "$tool" gitleaks || return
  if [ "$(git -C "$project" rev-parse --is-shallow-repository 2>/dev/null)" != false ]; then
    could_not_run "$tool" "the project is not a git repository with its full history"
    return
  fi
  # Given explicitly, because the environment would replace it.
  [ ! -f "$project/.gitleaks.toml" ] || config=(--config "$project/.gitleaks.toml")
  # gitleaks reads the output of git log. Other values of these settings hide findings or their commit.
  # The pre-push hook, templates/githooks/pre-push, does the same.
  for setting in color.diff=false format.pretty=medium log.abbrevCommit=false log.date=default \
    log.showRoot=true log.showSignature=false; do
    git_env+=("GIT_CONFIG_KEY_$count=${setting%%=*}" "GIT_CONFIG_VALUE_$count=${setting#*=}")
    count=$((count + 1))
  done
  # In the project, because gitleaks reads .gitleaksignore in the current directory.
  run "$project" env -u GITLEAKS_CONFIG -u GITLEAKS_CONFIG_TOML "${git_env[@]}" GIT_CONFIG_COUNT="$count" \
    gitleaks git --redact --no-banner --no-color --log-level error --exit-code 42 \
    --report-format json --report-path "$work/gitleaks.json" ${config[@]+"${config[@]}"} \
    "--log-opts=--no-textconv HEAD" "$project"
  mv "$work/gitleaks.json" "$report" 2>/dev/null
  if [ "$status" != 0 ] && [ "$status" != 42 ]; then
    could_not_run "$tool" "exit status $status"
  elif ! write_rows 'expect("array") | .[] | [.RuleID, .File, .StartLine, .Commit] | row'; then
    could_not_run "$tool" "its report is missing or not valid"
  elif [ "$status" = 42 ] && [ ! -s "$rows" ]; then
    could_not_run "$tool" "it found something that its report does not hold"
  elif [ "$status" = 0 ] && [ -s "$errors" ]; then
    could_not_run "$tool" "the scan is incomplete" # gitleaks exits with 0 when its git log fails
  else
    show_rows "Rule | File | Line | Commit" \
      'Revoke a real secret, even when a later commit removes it. Declare a false positive in `.gitleaks.toml`.'
  fi
}

# export_commit: writes the files of the commit in $commit, without what git ignores or does not know.
# git archive would leave out the files that .gitattributes marks export-ignore.
export_commit() {
  mkdir "$commit" &&
    GIT_INDEX_FILE="$work/index" git -C "$project" read-tree HEAD &&
    GIT_INDEX_FILE="$work/index" git -C "$project" checkout-index --all --prefix="$commit/" || return 1
  # Without this file, Semgrep ignores every directory named build, test or vendor, packages included.
  [ -e "$commit/.semgrepignore" ] || : > "$commit/.semgrepignore"
}

exported() { # exported <tool>: false, after saying so, without the files of the commit
  [ -z "$export_error" ] && return
  printf '%s\n' "$export_error" > "$errors"
  could_not_run "$1" "the files of the commit could not be read"
  return 1
}

# overridden_rules: prints the words found under severity-overrides in .mobsf, among them its rules
overridden_rules() {
  [ -f "$commit/.mobsf" ] || return 0
  awk '
    { sub(/\r$/, ""); sub(/(^|[ \t])#.*/, "") }
    /^[ \t]*$/ { next }
    { match($0, /[^ \t-]/); column = RSTART } # the key of "- key:" starts after the hyphen
    inside && column <= start { inside = 0 }
    inside { print; next }
    { at = index($0, "severity-overrides") }
    at { inside = 1; start = column; print substr($0, at + length("severity-overrides")) }
  ' "$commit/.mobsf" | tr -c 'A-Za-z0-9_' '\n'
}

run_mobsfscan() {
  local tool=mobsfscan scan_errors files
  installed "$tool" mobsfscan && exported "$tool" || return
  run "$commit" mobsfscan --type android --json .
  # The status says nothing more: it is 1 for a finding of severity ERROR and for a crash.
  if ! write_rows '(.errors | expect("array")) as $errors | .results | expect("object") | to_entries[]
      | .key as $rule
      | select((($accepted | split("\n")) - ($overridden | split("\n"))) | index($rule) | not)
      | (.value.metadata.severity) as $severity
      | (.value.files // [] | if length == 0 then [{}] else . end)[]
      | [$rule, $severity, (.file_path | place), (.match_lines // [])[0]] | row' \
    --arg accepted "$(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$here/mobsfscan-accepted.txt")" \
    --arg overridden "$(overridden_rules)"; then
    could_not_run "$tool" "its report is missing or not valid (exit status $status)"
    return
  fi
  scan_errors="$(jq -r '.errors[] | if type == "object" then .message // .type else . end | tostring | gsub("[[:cntrl:]]+"; " ")' "$report" 2>/dev/null)" ||
    scan_errors="unknown error"
  if [ -n "$scan_errors" ]; then
    printf '%s\n' "$scan_errors" >> "$errors"
    files="$(unread_files)"
    could_not_run "$tool" "the scan is incomplete${files:+, it did not understand all the code of: $files}"
  # It only warns about a file or a .mobsf that it cannot read.
  elif grep -qE 'Failed to |checks failed|[Ii]nvalid |not supported' "$errors"; then
    could_not_run "$tool" "it could not read a file or its configuration"
  else
    show_rows "Rule | Severity | File | Line" 'Fix them, or declare an exception with its reason in `.mobsf`.'
  fi
}

run_semgrep() {
  local tool=Semgrep line files exceptions=()
  installed "$tool" semgrep && exported "$tool" || return
  if [ -f "$project/.semgrep-exceptions" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] || exceptions+=(--exclude-rule "$line")
    done < <(sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$project/.semgrep-exceptions"; echo)
  fi
  run "$commit" semgrep scan --metrics=off --disable-version-check --json \
    --config p/kotlin --config p/security-audit ${exceptions[@]+"${exceptions[@]}"} .
  if [ "$status" != 0 ]; then
    could_not_run "$tool" "exit status $status"
  elif ! write_rows '.results | expect("array") | .[]
      | [.check_id, .extra.severity, (.path | place), .start.line] | row'; then
    could_not_run "$tool" "its report is missing or not valid"
  else
    show_rows "Rule | Severity | File | Line" 'Fix them, or name the rule with its reason in `.semgrep-exceptions`.'
    # Its parser may not know a recent syntax. The rest of the file is scanned.
    files="$(unread_files)"
    [ -z "$files" ] || say "" "$tool did not understand all the code of: $files."
  fi
}

# list_release_dependencies: writes a gradle.lockfile per module under $work/lockfiles. It runs in the
# project and not on the exported files, because a build may read its git history or files that git ignores.
list_release_dependencies() {
  local settings
  settings="$("$project/scripts/check.sh" env 2> "$errors" < /dev/null)" || return 1
  (
    cd "$project" || exit 1
    unset ANDROID_SDK_ROOT # deprecated; the Android plugin stops when it differs from ANDROID_HOME
    export RELEASE_LOCKFILES="$work/lockfiles"
    JAVA_HOME="$(printf '%s\n' "$settings" | sed -n 's/^JAVA_HOME=//p')"; export JAVA_HOME
    ANDROID_HOME="$(printf '%s\n' "$settings" | sed -n 's/^ANDROID_HOME=//p')"; export ANDROID_HOME
    ./gradlew --console=plain --no-configuration-cache -I "$here/release-lockfiles.init.gradle.kts" \
      writeReleaseLockfile --write-locks
  ) > "$errors" 2>&1 < /dev/null
}

run_osv_scanner() {
  local tool=OSV-Scanner lockfile lockfiles=() config=()
  installed "$tool" osv-scanner || return
  if ! list_release_dependencies; then
    could_not_run "$tool" "Gradle could not list the release dependencies"
    return
  fi
  while IFS= read -r lockfile; do
    lockfiles+=(-L "$lockfile")
  done < <(find "$work/lockfiles" -name gradle.lockfile 2>/dev/null | LC_ALL=C sort)
  if [ "${#lockfiles[@]}" -eq 0 ]; then
    could_not_run "$tool" "Gradle listed no release dependency"
    return
  fi
  [ ! -f "$project/osv-scanner.toml" ] || config=(--config "$project/osv-scanner.toml")
  run "$work" osv-scanner scan source --format json ${config[@]+"${config[@]}"} "${lockfiles[@]}"
  if [ "$status" != 0 ] && [ "$status" != 1 ]; then
    could_not_run "$tool" "exit status $status"
  elif ! write_rows '[.results | expect("array") | .[].packages[] | .package as $package | .vulnerabilities[]?
      | [$package.name, $package.version, ([.id] + (.aliases // []) | join(", "))]] | unique[] | row'; then
    could_not_run "$tool" "its report is missing or not valid"
  elif [ "$status" = 1 ] && [ ! -s "$rows" ]; then
    could_not_run "$tool" "it found something that its report does not hold"
  else
    show_rows "Package | Version | Vulnerability" \
      'Update the library, or the one that brings it, or declare an exception with its reason in `osv-scanner.toml`.'
  fi
}

if export_error="$(export_commit 2>&1)"; then export_error=""; else export_error="${export_error:-unknown error}"; fi

say "## Security checks"
say "" "### gitleaks"; run_gitleaks
say "" "### mobsfscan"; run_mobsfscan
say "" "### Semgrep"; run_semgrep
say "" "### OSV-Scanner"; run_osv_scanner
exit "$failed"
