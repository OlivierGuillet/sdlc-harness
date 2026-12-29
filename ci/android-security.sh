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

# mask_errors: hides what may be a secret in the errors of a tool, which quote the code or the
# configuration: quoted code, the quoted values that follow "=" or ":", the parameters of a URL, and every
# long token that is not made of plain words and version numbers. Such names, Gradle coordinates and paths
# stay readable, to show the reason. When in doubt, it hides.
mask_errors() {
  tail -n 200 | jq -Rrs '
    # Every part is empty, a word in one case or in camel case, a word and a short number, or a number.
    def plain: all(splits("[-_./:]");
      test("^([a-z]{1,19}|[A-Z]{1,19}|[a-z]{0,19}([A-Z][a-z]{1,19})+|[a-z]{4,19}[0-9]{1,2}|[0-9]{1,4})?$"));
    # A token with a "/" may be a key, unless it starts like a path or ends with a file extension.
    def path: test("^[.]?/|[.][a-z]{1,10}(:[0-9]+)*[.:]*$");
    def mask_token: if plain and ((contains("/") | not) or path) then . else "REDACTED" end;
    gsub("\u001b\\[[0-9;]*m"; "")
    | gsub("`(?<text>[^`]*)`"; if .text | test("^[a-z0-9]+([_-][a-z0-9]+)+$") and plain then "`\(.text)`" else "`REDACTED`" end)
    # gitleaks quotes a wrong regular expression, then repeats it without quotes. The next line has the reason.
    | gsub("(?<text>Error parsing )\u0027[^\n]*"; "\(.text)REDACTED")
    # gitleaks gives its reason as error="...": the text inside is still searched.
    | gsub("(?<key>(?<!err)(?<!error)[=:]\\s*)(?<quote>\"\"\"|\u0027\u0027\u0027)(?:.|\\n)*?(?:\\k<quote>|\\z)"; "\(.key)REDACTED")
    | gsub("(?<key>(?<!err)(?<!error)[=:][ \\t]*)(?<quote>[\"\u0027])(?:\\\\.|[^\\\\\\n])*?(?:\\k<quote>|(?=\\n)|\\z)"; "\(.key)REDACTED")
    | gsub("(?<key>[=:]\\s*)\\[\\s*[\"\u0027][^\\]]*\\]?"; "\(.key)[REDACTED]")
    # Line by line, because gsub is slow on a long text with many matches.
    | split("\n") | map(gsub("(?<key>[?&][^=&\\s]+=)[^&\\s\"\u0027]+"; "\(.key)REDACTED")
        | gsub("(?<token>[A-Za-z0-9_+/=.:-]{20,})"; .token | mask_token)) | join("\n")
    | sub("\\n+$"; "")' 2>/dev/null | tail -n 40 || echo "Its errors could not be shown."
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

# read_report <jq filter> [jq option ...]: applies the filter to the report. Fails unless the report is
# a JSON document of the form the filter expects.
read_report() {
  local filter="$1"; shift
  jq -nr --arg root "$commit/" "$@" '
    def cell: if . == null or . == "" then "-" else tostring | gsub("[[:cntrl:]]+"; " ") | gsub("\\|"; "\\|") end;
    def row: "| " + (map(cell) | join(" | ")) + " |";
    def place: if type == "string" then ltrimstr($root) | ltrimstr("./") else . end;
    def expect($type): if type == $type then . else error("unexpected form") end;
    # An error of Semgrep about code it does not understand. It scans the rest of the file.
    def scanned_in_part: type == "object" and (.path | type) == "string"
      and ((.type | if type == "array" then .[0] else . end) as $type
        | any("PartialParsing", "Syntax error", "Lexical error", "Other syntax error", "AST builder error"; . == $type));
    input | '"$filter" "$report" 2>/dev/null
}

write_rows() { # write_rows <jq filter> [jq option ...]: writes a table row per finding of the report
  read_report "$@" > "$rows" || { : > "$rows"; return 1; }
}

# other_errors: adds the errors of a Semgrep report to $errors, except those about code it does not
# understand. False when there is none.
other_errors() {
  local messages
  messages="$(read_report '.errors[] | select(scanned_in_part | not)
    | if type == "object" then [.message, .type] else [.] end
    | map(select(. != null and . != "") | tostring | gsub("[[:cntrl:]]+"; " "))[0] // "an error without a message"')" || messages="unknown error"
  [ -n "$messages" ] && printf '%s\n' "$messages" >> "$errors"
}

note_files_scanned_in_part() { # note_files_scanned_in_part <tool>
  local files
  files="$(read_report '[.errors[] | select(scanned_in_part) | .path | place | cell] | unique | join(", ")')"
  [ -z "$files" ] || say "" "$1 scanned these files only in part, because it does not understand all their code: $files"
}

# conclude <tool> <problem> <columns> <advice>: says what the tool found and, when there is a problem, that
# it could not run
conclude() {
  [ -z "$2" ] || could_not_run "$1" "$2"
  if [ -s "$rows" ]; then
    say "" "| $3 |" "|$(printf '%s' "$3" | sed -e 's/[^|]*/---/g')|" "$(cat "$rows")" "" "$4"
    failed=1
  elif [ -z "$2" ]; then
    say "" "Nothing to report."
  fi
}

run_gitleaks() {
  local tool=gitleaks problem="" setting count=0 config=() git_env=(GIT_NO_REPLACE_OBJECTS=1)
  installed "$tool" gitleaks || return
  if [ "$(git -C "$project" rev-parse --is-shallow-repository 2>/dev/null)" != false ]; then
    could_not_run "$tool" "the project is not a git repository with its full history"
    return
  fi
  # Given explicitly, because the environment would replace it.
  [ ! -f "$project/.gitleaks.toml" ] || config=(--config "$project/.gitleaks.toml")
  # gitleaks reads the output of git log. Other values of these settings hide findings or their commit.
  # Without --no-textconv and --text, the .gitattributes of the project could hide a secret. remerge shows
  # what a merge commit changes itself. The pre-push hook, templates/githooks/pre-push, does the same.
  for setting in color.diff=false format.pretty=medium log.abbrevCommit=false log.date=default \
    log.showRoot=true log.showSignature=false; do
    git_env+=("GIT_CONFIG_KEY_$count=${setting%%=*}" "GIT_CONFIG_VALUE_$count=${setting#*=}")
    count=$((count + 1))
  done
  # In the project, because gitleaks reads .gitleaksignore in the current directory.
  run "$project" env -u GITLEAKS_CONFIG -u GITLEAKS_CONFIG_TOML "${git_env[@]}" GIT_CONFIG_COUNT="$count" \
    gitleaks git --redact --no-banner --no-color --log-level error --exit-code 42 \
    --report-format json --report-path "$work/gitleaks.json" ${config[@]+"${config[@]}"} \
    "--log-opts=--no-textconv --text --diff-merges=remerge HEAD" "$project"
  mv "$work/gitleaks.json" "$report" 2>/dev/null
  write_rows 'expect("array") | .[] | [.RuleID, .File, .StartLine, .Commit] | row' ||
    problem="its report is missing or not valid"
  if [ "$status" != 0 ] && [ "$status" != 42 ]; then
    problem="exit status $status"
  elif [ -z "$problem" ] && [ "$status" = 42 ] && [ ! -s "$rows" ]; then
    problem="it found something that its report does not hold"
  elif [ -z "$problem" ] && [ -s "$errors" ]; then
    problem="the scan is incomplete" # gitleaks does not fail when its git log does
  fi
  conclude "$tool" "$problem" "Rule | File | Line | Commit" \
    'Revoke a real secret, even when a later commit removes it. Declare a false positive in `.gitleaks.toml`.'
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
  local tool=mobsfscan problem=""
  installed "$tool" mobsfscan && exported "$tool" || return
  run "$commit" mobsfscan --type android --json .
  # The status says nothing more: it is 1 for a finding of severity ERROR and for a crash.
  write_rows '(.errors | expect("array")) as $errors | .results | expect("object") | to_entries[]
      | .key as $rule
      | select((($accepted | split("\n")) - ($overridden | split("\n"))) | index($rule) | not)
      | (.value.metadata.severity) as $severity
      | (.value.files // [] | if length == 0 then [{}] else . end)[]
      | [$rule, $severity, (.file_path | place), (.match_lines // [])[0]] | row' \
    --arg accepted "$(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$here/mobsfscan-accepted.txt")" \
    --arg overridden "$(overridden_rules)" ||
    problem="its report is missing or not valid (exit status $status)"
  # It only warns about a file or a .mobsf that it cannot read. A .mobsf without any exception left gives
  # the two warnings that are left out here.
  if [ -z "$problem" ] && other_errors; then
    problem="the scan is incomplete"
  elif [ -z "$problem" ] && grep -vE 'Invalid YAML, ignoring|The value `None` for the config' "$errors" |
    grep -qE 'Failed to |checks failed|Error parsing|Invalid severity|is invalid|not supported'; then
    problem="it could not read a file or its configuration"
  fi
  conclude "$tool" "$problem" "Rule | Severity | File | Line" \
    'Fix them, or declare an exception with its reason in `.mobsf`.'
  note_files_scanned_in_part "$tool"
}

run_semgrep() {
  local tool=Semgrep problem="" line exceptions=()
  installed "$tool" semgrep && exported "$tool" || return
  if [ -f "$project/.semgrep-exceptions" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] || exceptions+=(--exclude-rule "$line")
    done < <(sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$project/.semgrep-exceptions"; echo)
  fi
  run "$commit" semgrep scan --metrics=off --disable-version-check --json \
    --config p/kotlin --config p/security-audit ${exceptions[@]+"${exceptions[@]}"} .
  write_rows '(.errors | expect("array")) as $errors | .results | expect("array") | .[]
      | [.check_id, .extra.severity, (.path | place), .start.line] | row' ||
    problem="its report is missing or not valid"
  if [ "$status" != 0 ]; then
    problem="exit status $status"
  elif [ -z "$problem" ] && other_errors; then
    problem="the scan is incomplete"
  fi
  conclude "$tool" "$problem" "Rule | Severity | File | Line" \
    'Fix them, or name the rule with its reason in `.semgrep-exceptions`.'
  note_files_scanned_in_part "$tool"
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
  local tool=OSV-Scanner problem="" lockfile lockfiles=() config=()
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
  write_rows '[.results | expect("array") | .[].packages[] | .package as $package | .vulnerabilities[]?
      | [$package.name, $package.version, ([.id] + (.aliases // []) | join(", "))]] | unique[] | row' ||
    problem="its report is missing or not valid"
  if [ "$status" != 0 ] && [ "$status" != 1 ]; then
    problem="exit status $status"
  elif [ -z "$problem" ] && [ "$status" = 1 ] && [ ! -s "$rows" ]; then
    problem="it found something that its report does not hold"
  fi
  conclude "$tool" "$problem" "Package | Version | Vulnerability" \
    'Update the library, or the one that brings it, or declare an exception with its reason in `osv-scanner.toml`.'
}

if export_error="$(export_commit 2>&1)"; then export_error=""; else export_error="${export_error:-unknown error}"; fi

say "## Security checks"
if ! command -v jq > /dev/null 2>&1; then
  say "" "**The security checks could not run**: jq is not installed."
  exit 1
fi
say "" "### gitleaks"; run_gitleaks
say "" "### mobsfscan"; run_mobsfscan
say "" "### Semgrep"; run_semgrep
say "" "### OSV-Scanner"; run_osv_scanner
exit "$failed"
