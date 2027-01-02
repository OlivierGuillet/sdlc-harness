#!/usr/bin/env bash
# Sends the analysis of a project to Sonar: to the SonarQube server of the owner for Android, to SonarQube Cloud for
# iOS. The shared workflows call it, after ci/install-sonar-scanner.sh has put the scanner on the PATH.
#
#   ci/sonar.sh <android|ios> <project> <reports>
#
# <reports> is the directory that ci/stored-coverage.sh filled for iOS: coverage.xml, tests.xml and missing.txt, the
# files without coverage. The reports of Android are in the "build" directories of the project.
#
# Sonar informs and never blocks: the status is always 0. What happened goes to $GITHUB_STEP_SUMMARY, and
# result=sent, skipped or failed to $GITHUB_OUTPUT. Neither they nor the log hold the token or the address of the
# server: the scanner receives both in its environment, and its output is filtered.
#
# Environment: SONAR_TOKEN, SONAR_PROJECT_KEY, SONAR_HOST_URL (Android) or SONAR_ORGANIZATION (iOS), and
# SONAR_PREPARED, the outcome of the step that wrote the reports. For a pull request of iOS: SONAR_PULL_REQUEST (its
# number), SONAR_PULL_REQUEST_BRANCH, SONAR_PULL_REQUEST_BASE and SONAR_REVISION. For the tests: SONAR_TEST_ADDRESS
# replaces the address of both platforms, and SONAR_TIMEOUT is the time limit in seconds, 600 by default.
set -uo pipefail
unset CDPATH

CLOUD=https://sonarcloud.io

RESULT="" # what this script wrote in $GITHUB_OUTPUT
WORK=""   # temporary directory
CHILD=""  # the scanner while it runs. It leads a process group with the same ID.
project=""

summarize() { # summarize <line> ...: in the summary of the run
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n' "$@" >> "$GITHUB_STEP_SUMMARY"
}

conclude() { # conclude <sent|skipped|failed> <text>: says what happened, then ends the script
  RESULT="$1"
  if [ "$1" = failed ] && [ "${GITHUB_ACTIONS:-}" = true ]; then
    printf '::warning::Sonar: %s\n' "${2//\%/%25}" # GitHub reads %0A as the end of a line, for example
  else
    printf 'Sonar: %s\n' "$2"
  fi
  summarize "## Sonar" "" "$2"
  [ -z "${GITHUB_OUTPUT:-}" ] || printf 'result=%s\n' "$1" >> "$GITHUB_OUTPUT"
  exit 0
}
fail() { conclude failed "The analysis failed: $*"; }

clean_up() {
  trap - EXIT HUP INT TERM
  [ -z "$CHILD" ] || stop_group "$CHILD"
  [ -z "$WORK" ] || rm -rf "${WORK:?}"
  [ -z "$project" ] || rm -rf "${project:?}/.scannerwork" # the scanner writes the address of the server there
  # After a signal, or an error of this script.
  [ -n "$RESULT" ] || (fail "ci/sonar.sh was stopped before its end.")
  exit 0
}

stop_group() { # stop_group <process group>: SIGTERM, then SIGKILL after 3 seconds
  local i=0
  kill -TERM -- "-$1" 2> /dev/null || return 0
  while [ "$i" -lt 30 ] && kill -0 -- "-$1" 2> /dev/null; do sleep 0.1; i=$((i + 1)); done
  kill -KILL -- "-$1" 2> /dev/null || true
}

# trim_connection: removes the white space around the values, such as the line end of a secret that was pasted. With it,
# the filter of the output would not recognize the token or the address.
trim_connection() {
  local name value
  for name in SONAR_TOKEN SONAR_PROJECT_KEY SONAR_HOST_URL SONAR_ORGANIZATION SONAR_TEST_ADDRESS; do
    value="${!name:-}"
    value="${value#"${value%%[![:space:]]*}"}"
    export "$name=${value%"${value##*[![:space:]]}"}"
  done
}

# require_connection: ends the script, without a warning, when a value is missing. Only its name is shown.
require_connection() {
  local name missing=""
  for name in SONAR_TOKEN SONAR_PROJECT_KEY "$@"; do
    [ -n "${!name:-}" ] || missing="$missing${missing:+, }$name"
  done
  [ -z "$missing" ] || conclude skipped "The analysis was skipped, because the connection to Sonar is missing: $missing. \
This is normal for a pull request of Dependabot. Otherwise, run \`connect-sonar.sh <directory of the project>\` in \
the sdlc-harness repository."
}

# find_reports <f|d> <path>: prints the files or directories with this path in the build directory of each module,
# from the root of the project
find_reports() {
  (cd "$project" && find . -name .git -prune -o -type "$1" -path "*/build/$2" -print) | sed 's|^\./||' | LC_ALL=C sort
}

# find_android_reports: writes in $WORK a list for each kind of report. Without the coverage or the libraries, Sonar
# would show fewer issues or a lower coverage and not say why: a missing report stops the analysis. A module without
# tests has no report of its own.
find_android_reports() {
  local missing=" in the \"build\" directories of the project. See the step that prepares the analysis."
  find_reports f reports/coverage/test/debug/report.xml > "$WORK/coverage"
  [ -s "$WORK/coverage" ] || fail "there is no report of the coverage$missing"
  find_reports d test-results/testDebugUnitTest > "$WORK/tests"
  [ -s "$WORK/tests" ] || fail "there is no result of the tests$missing"
  find_reports f reports/detekt/detekt.xml > "$WORK/detekt"
  [ -s "$WORK/detekt" ] || fail "there is no report of detekt$missing"
  # In the order of the modules, each library once.
  find_reports f sonar/libraries.txt | while IFS= read -r list; do cat "$project/$list"; done |
    awk 'NF && !seen[$0]++' > "$WORK/libraries"
  [ -s "$WORK/libraries" ] || fail "there is no list of the libraries$missing"
}

# write_settings: prints the settings of the project, without those that would move the analysis to another place or
# wait for the gate, then those of the harness. Both are in the format of Java properties: when a name comes twice,
# the last one wins. The result is plain ASCII, because the scanner and this script may not read a file in the same
# encoding. sonar.coverage.exclusions holds what the project and the harness exclude.
# The scanner replaces ${name} in every value by a setting or a variable of the environment, such as the token, which a
# description or the name of a branch would then publish. It has no escape: a space after "$" keeps the text as it is.
write_settings() {
  jq -nrj --rawfile project "$project/sonar-project.properties" --arg platform "$platform" \
    --arg key "$SONAR_PROJECT_KEY" --arg organization "${SONAR_ORGANIZATION:-}" \
    --rawfile coverage "$WORK/coverage" --rawfile tests "$WORK/tests" --rawfile detekt "$WORK/detekt" \
    --rawfile libraries "$WORK/libraries" --rawfile excluded "$WORK/excluded" \
    --arg pull_request "${SONAR_PULL_REQUEST:-}" --arg branch "${SONAR_PULL_REQUEST_BRANCH:-}" \
    --arg base "${SONAR_PULL_REQUEST_BASE:-}" --arg revision "${SONAR_REVISION:-}" '
    def hexadecimal: [(. / 4096 | floor), (. / 256 | floor) % 16, (. / 16 | floor) % 16, . % 16]
      | map("0123456789abcdef"[.:. + 1]) | "\\u" + join("");
    # Writes a list of code points. A character beyond 65535 takes two \u.
    def write(plain):
      map(if . == 92 then "\\\\" elif plain then [.] | implode
          elif . > 65535 then . - 65536 | (55296 + (. / 1024 | floor) | hexadecimal) + (56320 + . % 1024 | hexadecimal)
          else hexadecimal end) | join("");
    def write_value: write(. >= 32 and . < 127) | sub("^ "; "\\u0020");
    def write_name: write([.] | implode | test("^[A-Za-z0-9._-]$"));

    # Reads the escapes of a name or a value, as a list of code points.
    def read: [scan("\\\\u[0-9A-Fa-f]{4}|\\\\[^u]|[^\\\\]+")
      | if test("^\\\\u") then [reduce (.[2:] | ascii_downcase | explode[]) as $digit
          (0; . * 16 + $digit - (if $digit > 57 then 87 else 48 end))]
        elif test("^\\\\") then .[1:] as $letter | {t: "\t", n: "\n", r: "\r", f: "\f"}[$letter] // $letter | explode
        else explode end] | add // [];
    # A line that ends with an odd number of "\" goes on with the next one. A comment does not.
    def logical_lines:
      reduce (gsub("\r\n?"; "\n") | split("\n")[] | sub("^[ \t\f]+"; "")) as $line ({lines: [], start: null};
        if .start == null and ($line | test("^([#!]|$)")) then .
        elif $line | match("\\\\*$").length % 2 == 1 then .start = (.start // "") + $line[:-1]
        else .lines += [(.start // "") + $line] | .start = null end)
      | .lines[], (.start // empty);
    def settings: [logical_lines
      | capture("^(?<name>([^\\\\ \t\f=:]|\\\\.)*)[ \t\f]*[=:]?[ \t\f]*(?<value>.*)$")
      | {name: (.name | read | write_name), value: (.value | read | write_value)}];
    # The address, the identity and the subject of the analysis, and how the scanner connects, which
    # includes sonar.scanner.skip. Sonar ignores the white space around a name. With sonar.modules, the scanner would
    # read other files of settings, as they are: a module named "sonar" can set all of these.
    def moves_the_analysis: gsub("^(\\\\u00([01].|20))+|(\\\\u00([01].|20))+$"; "")
      | test("^(sonar\\.(host\\.url|token|login|password|organization|region|projectKey|projectBaseDir|scm\\.revision
          |working\\.directory|modules|(scanner|qualitygate|branch|pullrequest)\\..*)|https?\\..*)$"; "x");

    def lines: split("\n") | map(select(. != ""));
    # Sonar reads a list as a line of CSV.
    def list: lines | map(if test("[,\"]|^\\s|\\s$") then "\"" + gsub("\""; "\"\"") + "\"" else . end)
      | join(",") | explode | write_value;
    # A pattern of Sonar has no escape. "?" is any character but "/".
    def patterns: lines | map(if . == "**/*" then . else gsub("[*\\\\,\"$]|^\\s|\\s$"; "?") end)
      | join(",") | explode | write_value;
    def setting($name; value): value | select(. != "") | {name: $name, value: .};
    def text: explode | write_value;

    ($project | settings | map(select(.name | moves_the_analysis | not))) as $own
    | ([$own[] | select(.name == "sonar.coverage.exclusions") | .value | sub("[ ,]+$"; "")] | last // "") as $exclusions
    | ($own[] | select(.name != "sonar.coverage.exclusions")),
      setting("sonar.coverage.exclusions"; [$exclusions, ($excluded | patterns)] | map(select(. != "")) | join(",")),
      setting("sonar.projectKey"; $key | text),
      setting("sonar.qualitygate.wait"; "false"),
      if $platform == "android" then
        setting("sonar.coverage.jacoco.xmlReportPaths"; $coverage | list),
        setting("sonar.junit.reportPaths"; $tests | list),
        setting("sonar.kotlin.detekt.reportPaths"; $detekt | list),
        setting("sonar.java.libraries"; $libraries | list)
      else
        setting("sonar.organization"; $organization | text),
        setting("sonar.coverageReportPaths"; $coverage | list),
        if $pull_request == "" then setting("sonar.testExecutionReportPaths"; $tests | list)
        else
          setting("sonar.pullrequest.key"; $pull_request | text),
          setting("sonar.pullrequest.branch"; $branch | text),
          setting("sonar.pullrequest.base"; $base | text),
          setting("sonar.scm.revision"; $revision | text)
        end
      end
    | "\(.name)=\(.value | gsub("\\$\\{"; "$ {"))\n"'
}

# run_scanner: its output goes to $WORK/output. False when it fails, with its status in $status, and $timed_out is
# true when it was stopped at the time limit.
run_scanner() {
  local limit="${SONAR_TIMEOUT:-600}"
  set -m # a process group of its own, which includes what the scanner starts
  (cd "$project" && SONAR_HOST_URL="$address" exec sonar-scanner "-Dproject.settings=$WORK/settings.properties" \
    "-Dsonar.projectBaseDir=$project") > "$WORK/output" 2>&1 < /dev/null &
  CHILD=$!
  set +m
  SECONDS=0
  while kill -0 "$CHILD" 2> /dev/null; do
    if [ "$SECONDS" -ge "$limit" ]; then
      timed_out=true
      stop_group "$CHILD"
      break
    fi
    sleep 0.2
  done
  status=0
  wait "$CHILD" 2> /dev/null || status=$?
  CHILD=""
  [ "$status" -eq 0 ]
}

# messages: prints the warnings and the errors of the scanner, without the token and without what tells where the
# server is: its address, every other name of its domain, every IP address, and every other URL, since a proxy may
# redirect to one. The address of Cloud is public. A line stops after 2,000 characters, at the end of a word: the
# filter is slow on a long line, and would not recognize a part of an address.
messages() {
  local hidden="$address"
  grep -aE '^([0-9][0-9:.]* +)?(WARN|ERROR)([ :]|$)' "$WORK/output" > "$WORK/messages"
  [ "$address" != "$CLOUD" ] || hidden=""
  HIDDEN="$hidden" jq -Rr '
    def literally: gsub("(?<sign>[][\\\\.*+?^${}()|/-])"; "\\\(.sign)");
    # What can follow the name of a host: a port and a path, which another URL may hold in its encoded form.
    def rest: "((:|%3A)[0-9]+)?((/|%2F)[^\\s\"\u0027<>()\\]]*)?";
    def hide_server($address):
      ($address | sub("^[A-Za-z][A-Za-z0-9+.-]*://"; "")) as $place
      | ($place | sub("[/?#].*$"; "") | sub("^.*@"; "") | sub(":[0-9]*$"; "") | sub("\\.$"; "")) as $host
      | ($place | sub("^[^/?#]*"; "") | sub("[?#].*$"; "") | sub("/+$"; "")) as $path
      | (if $host | test("^[0-9.]+$|^\\[") then $host else $host | split(".") | .[-2:] | join(".") end) as $domain
      | gsub("(?<url>[a-z][a-z0-9+.-]*://[^\\s\"\u0027<>()\\]]+)";
          if .url | test("^https://([a-z0-9-]+\\.)*(sonarsource\\.com|sonarcloud\\.io)(/|$)"; "i") then .url else "[server]" end; "i")
      | gsub("[a-z0-9_.*%-]*" + ($domain | literally) + "(?![a-z0-9-])(\\.(?=[:/]))?" + rest; "[server]"; "i")
      | (if $path == "" then . else gsub("(?<![a-z0-9_.%-])" + ($path | literally) + "(?![a-z0-9_.%-])"; "[server]"; "i") end)
      | gsub("/?(?<![0-9.])([0-9]{1,3}\\.){3}[0-9]{1,3}(?![0-9]|\\.[0-9])" + rest; "[server]"; "i")
      | gsub("/?\\[?(?<![0-9a-z:])(([0-9a-f]{1,4}:){7}[0-9a-f]{1,4}(:[0-9]+)?|(?=[0-9a-f:]*::)[0-9a-f:]{3,39})(?![0-9a-z:])(%[a-z0-9]+)?\\]?"
          + rest; "[server]"; "i");
    split($ENV.SONAR_TOKEN) | join("[token]")
    | if length > 2000 then .[:2000] | sub("[^\\s]*$"; "...") else . end
    | if $ENV.HIDDEN == "" then . else hide_server($ENV.HIDDEN) end' "$WORK/messages" 2> /dev/null ||
    echo "ERROR Its messages could not be shown."
}

# reason: prints the first error that says something, as code: Markdown would change the other forms
reason() {
  awk 'sub(/^([0-9][0-9:.]* +)?ERROR:? */, "") && NF && !/^Error during / && !/^Re-run / {
    gsub(/`/, "\047"); print "`" substr($0, 1, 300) "`"; exit }' "$WORK/shown"
}

# uncovered: prints a sentence about the files of the iOS project without coverage, if there are some
uncovered() {
  local count have="files have" them=them
  if [ "$stored" = false ]; then
    printf ' The stored coverage could not be read, so this analysis has none: see the step that prepares it.'
    return
  fi
  count="$(grep -c . "$reports/missing.txt")"
  [ "$count" -gt 0 ] || return 0
  [ "$count" -gt 1 ] || have="file has" them=it
  printf ' %s application %s no usable stored coverage, and the measure leaves %s out. To measure %s, run ' \
    "$count" "$have" "$them" "$them"
  printf '`scripts/store-coverage.sh` on a Mac, on this commit, then run this workflow again.'
}

trap clean_up EXIT
trap 'exit 0' HUP INT TERM

[ "$#" -eq 3 ] || fail "usage: ci/sonar.sh <android|ios> <project> <reports>"
platform="$1"
project="$(cd -- "$2" 2> /dev/null && pwd -P)" || fail "there is no project to analyse."
reports="$(cd -- "$3" 2> /dev/null && pwd -P)" || reports=/nonexistent
trim_connection
case "$platform" in
  android) address="${SONAR_TEST_ADDRESS:-${SONAR_HOST_URL:-}}" ;;
  ios) address="${SONAR_TEST_ADDRESS:-$CLOUD}" ;;
  *) fail "usage: ci/sonar.sh <android|ios> <project> <reports>" ;;
esac
if [ "$platform" = ios ]; then require_connection SONAR_ORGANIZATION
elif [ -z "$address" ]; then require_connection SONAR_HOST_URL
else require_connection; fi
for tool in jq sonar-scanner; do
  command -v "$tool" > /dev/null 2>&1 || fail "$tool is not installed."
done

WORK="$(mktemp -d)" || fail "no temporary directory can be created."
for list in coverage tests detekt libraries excluded; do : > "$WORK/$list"; done
stored=false # true when the reports of iOS say which files have a coverage
if [ "$platform" = android ]; then
  [ "${SONAR_PREPARED:-}" = success ] ||
    fail "the reports could not be written. See the step that prepares the analysis."
  find_android_reports
elif [ "${SONAR_PREPARED:-}" = success ] && [ -f "$reports/missing.txt" ]; then
  stored=true
  cat "$reports/missing.txt" > "$WORK/excluded"
  [ ! -s "$reports/coverage.xml" ] || printf '%s\n' "$reports/coverage.xml" > "$WORK/coverage"
  [ ! -s "$reports/tests.xml" ] || printf '%s\n' "$reports/tests.xml" > "$WORK/tests"
else
  # The step before failed or was stopped. Sonar would count as 0 % every file of which it has no coverage.
  echo '**/*' > "$WORK/excluded"
fi
write_settings > "$WORK/settings.properties" 2> /dev/null || fail "sonar-project.properties could not be read."

timed_out=false
run_scanner && succeeded=true || succeeded=false
messages > "$WORK/shown"
cat "$WORK/shown"

if [ "$timed_out" = true ]; then
  fail "it did not end within ${SONAR_TIMEOUT:-600} seconds, and was stopped."
elif [ "$succeeded" = false ]; then
  ! grep -qiE '^([0-9:.]* +)?ERROR.*(HTTP 40[13]|not authorized|unauthorized)' "$WORK/shown" ||
    fail "Sonar refused the token of this project ($(reason)). Replace it with" \
      '`connect-sonar.sh <directory of the project>`, in the sdlc-harness repository.'
  why="$(reason)"
  fail "${why:-the scanner stopped with the status $status.}"
elif [ "$platform" = android ]; then
  conclude sent "The analysis was sent to your SonarQube server."
fi
link="$CLOUD/dashboard?id=$(jq -nr --arg key "$SONAR_PROJECT_KEY" '$key | @uri')"
if [ -n "${SONAR_PULL_REQUEST:-}" ]; then link="$link&pullRequest=$SONAR_PULL_REQUEST"; else link="$link&branch=main"; fi
conclude sent "The analysis was sent: [see it on SonarQube Cloud]($link).$(uncovered)"
