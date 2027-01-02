#!/usr/bin/env bash
# Tests of the analysis of Sonar in the CI (ci/sonar.sh, ci/install-sonar-scanner.sh). The scanner is a stand-in
# that keeps what it received and prints what the case gives it. Nothing contacts a Sonar.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/ci/sonar.sh"
INSTALLER="$REPO/ci/install-sonar-scanner.sh"
TOKEN="$(printf '%s%s%s' sq u_0f1e2d3c4b5a69788 796a5b4c3d2e1f00123)" # fake, assembled here like SECRET
ADDRESS=https://sonar.example.com:9443/quality
NOTHING_SENT="the scanner was started"

# setup <android|ios>: sets P (a project that chose Sonar, with one module or with the files of the stored coverage),
# the connection, and the stand-in, which succeeds
setup() {
  PLATFORM="$1"
  FAKE="$(mktemp -d "$TMP_ROOT/fake.XXXXXX")"; export FAKE
  export TMPDIR="$FAKE/tmp dir"; mkdir "$TMPDIR" "$FAKE/bin"
  cat > "$FAKE/bin/sonar-scanner" <<'SCANNER'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FAKE/arguments"; pwd -P > "$FAKE/directory"; env > "$FAKE/env"
for argument in "$@"; do
  case "$argument" in -Dproject.settings=*) cat "${argument#*=}" > "$FAKE/settings" ;; esac
done
mkdir .scannerwork
[ ! -f "$FAKE/output" ] || cat "$FAKE/output"
if [ -f "$FAKE/hang" ]; then
  sleep 60 & echo "$$ $!" > "$FAKE/processes"; wait
fi
exit "$(cat "$FAKE/status" 2> /dev/null || echo 0)"
SCANNER
  chmod +x "$FAKE/bin/sonar-scanner"; PATH="$FAKE/bin:$PATH"
  export GITHUB_STEP_SUMMARY="$FAKE/summary.md" GITHUB_OUTPUT="$FAKE/outputs" GITHUB_ACTIONS=true
  unset ${!SONAR_@} # those of the case before, and of the person who runs the tests
  export SONAR_TOKEN="$TOKEN" SONAR_PROJECT_KEY=jane_my-app SONAR_PREPARED=success
  P="$(new_project)"; R="$FAKE/the reports"; mkdir "$R"
  if [ "$PLATFORM" = android ]; then
    export SONAR_HOST_URL="$ADDRESS"
    project_settings 'sonar.sources=app/src/main'
    module app /sdk/android.jar /cache/compose.jar
  else
    export SONAR_ORGANIZATION=jane-org
    project_settings 'sonar.sources=App'
    echo '<coverage version="1"/>' > "$R/coverage.xml"; echo '<testExecutions version="1"/>' > "$R/tests.xml"
    : > "$R/missing.txt"
  fi
}
project_settings() { printf '%s\n' "$@" > "$P/sonar-project.properties"; }
module() { # module <directory> [library ...]: the reports of a module of an Android project
  local build="$P/$1/build"; shift
  mkdir -p "$build/reports/coverage/test/debug" "$build/reports/detekt" "$build/test-results/testDebugUnitTest" "$build/sonar"
  touch "$build/reports/coverage/test/debug/report.xml" "$build/reports/detekt/detekt.xml"
  printf '%s\n' "$@" > "$build/sonar/libraries.txt"
}
pull_request() {
  export SONAR_PULL_REQUEST=12 SONAR_PULL_REQUEST_BRANCH='feat/é\b' SONAR_PULL_REQUEST_BASE=main SONAR_REVISION=0123abcd
}
scanner_says() { printf '%s\n' "$2" > "$FAKE/output"; echo "$1" > "$FAKE/status"; } # scanner_says <status> <output>

analyse() {
  rm -f "$FAKE/arguments" "$FAKE/settings"; : > "$GITHUB_STEP_SUMMARY"; : > "$GITHUB_OUTPUT"; STATUS=0
  OUT="$(cd / && "$SCRIPT" "$PLATFORM" "$P" "$R" 2>&1)" || STATUS=$?
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ -z "$(ls -A "$TMPDIR")" ] || fail "left in the temporary directory: $(ls -A "$TMPDIR")"
}
setting() { sed -n "s/^$(printf '%s' "$1" | sed 's/\./\\./g')=//p" "$FAKE/settings" | tail -n 1; } # the last one wins
assert_setting() { # assert_setting <name> <value as it is written>
  [ "$(setting "$1")" = "$2" ] || fail "$1 is \"$(setting "$1")\" instead of \"$2\""
}
assert_no_setting() { ! grep -qF -e "$1" "$FAKE/settings" || fail "$1 is in the settings: $(cat "$FAKE/settings")"; }
# assert_result <result> [text of the summary]: the output also says whether the scanner was started, which the stand-in
# tells by the arguments that it kept
assert_result() {
  local started=""
  [ ! -e "$FAKE/arguments" ] || started=$'scanner=started\n'
  [ "$(cat "$GITHUB_OUTPUT")" = "${started}result=$1" ] || fail "outputs: $(cat "$GITHUB_OUTPUT"), log: $OUT"
  grep -qF -e "${2:-}" "$GITHUB_STEP_SUMMARY" || fail "no \"$2\" in the summary: $(cat "$GITHUB_STEP_SUMMARY")"
}
assert_warning() { # assert_warning <text>: the analysis failed, and the log and the summary say why
  assert_result failed "$1"
  printf '%s\n' "$OUT" | grep '^::warning::' | grep -qF -e "$1" || fail "no warning with \"$1\": $OUT"
}
# assert_hidden <text>...: in no place that GitHub shows. The path of this checkout, which a message of bash can hold, may
# contain one of these words.
assert_hidden() {
  local text
  for text in "$@"; do
    ! printf '%s\n' "${OUT//"$REPO"/}" | cat - "$GITHUB_STEP_SUMMARY" "$GITHUB_OUTPUT" | grep -iF -e "$text" || fail "shown: $text"
  done
}

REQ_sonar_4_1_sends_the_coverage() {
  setup android; analyse; assert_result sent
  assert_setting sonar.coverage.jacoco.xmlReportPaths app/build/reports/coverage/test/debug/report.xml
  assert_setting sonar.sources app/src/main
  assert_setting sonar.projectKey jane_my-app
  assert_no_setting sonar.organization
  grep -qxF -e "-Dsonar.projectBaseDir=$(real "$P")" "$FAKE/arguments" || fail "arguments: $(cat "$FAKE/arguments")"
  [ "$(cat "$FAKE/directory")" = "$(real "$P")" ] || fail "run in $(cat "$FAKE/directory")"
  # It holds the address of the server.
  [ ! -e "$P/.scannerwork" ] || fail "the directory of the scanner is still in the project"

  module "feature/é t" /sdk/android.jar; mkdir -p "$P/core/build/sonar"; echo /cache/b.jar > "$P/core/build/sonar/libraries.txt"
  analyse; assert_result sent
  assert_setting sonar.coverage.jacoco.xmlReportPaths \
    'app/build/reports/coverage/test/debug/report.xml,feature/\u00e9 t/build/reports/coverage/test/debug/report.xml'

  setup ios; analyse; assert_result sent
  assert_setting sonar.coverageReportPaths "$(real "$R")/coverage.xml"
  assert_setting sonar.projectKey jane_my-app
  assert_setting sonar.organization jane-org
  assert_no_setting sonar.coverage.exclusions
}

REQ_sonar_4_3_sends_the_tests() {
  setup android; module core /a.jar; analyse
  assert_setting sonar.junit.reportPaths app/build/test-results/testDebugUnitTest,core/build/test-results/testDebugUnitTest
  setup ios; analyse
  assert_setting sonar.testExecutionReportPaths "$(real "$R")/tests.xml"
}

REQ_sonar_4_5_sends_the_findings_of_detekt() {
  setup android; analyse
  assert_setting sonar.kotlin.detekt.reportPaths app/build/reports/detekt/detekt.xml
  module core /a.jar; analyse
  assert_setting sonar.kotlin.detekt.reportPaths app/build/reports/detekt/detekt.xml,core/build/reports/detekt/detekt.xml
}

REQ_sonar_4_4_sends_the_libraries() {
  setup android; analyse
  assert_setting sonar.java.libraries /sdk/android.jar,/cache/compose.jar
  # Sonar reads the list as a line of CSV.
  module core /sdk/android.jar '/cache/é\=:#, "x".jar' /cache/last.jar; analyse
  assert_setting sonar.java.libraries \
    '/sdk/android.jar,/cache/compose.jar,"/cache/\u00e9\\=:#, ""x"".jar",/cache/last.jar'
}

REQ_sonar_4_2_describes_the_pull_request() {
  setup ios; pull_request; analyse; assert_result sent
  assert_setting sonar.pullrequest.key 12
  assert_setting sonar.pullrequest.branch 'feat/\u00e9\\b'
  assert_setting sonar.pullrequest.base main
  assert_setting sonar.scm.revision 0123abcd
  assert_setting sonar.coverageReportPaths "$(real "$R")/coverage.xml"
  assert_no_setting sonar.testExecutionReportPaths
  setup ios; analyse
  assert_no_setting sonar.pullrequest; assert_no_setting sonar.scm.revision
}

# A file without coverage would count as 0 %. Sonar cannot escape a wildcard: "?" is any character but "/".
REQ_sonar_5_6_leaves_out_the_files_without_coverage() {
  setup ios; project_settings 'sonar.coverage.exclusions = App/É/**, App/\u00c9*View.swift ,'
  printf '%s\n' 'App/é t.swift' 'App/a*b,"c\d.swift' 'App/𝄞=1.swift' > "$R/missing.txt"
  analyse; assert_result sent '3 application files'
  assert_result sent scripts/store-coverage.sh
  assert_setting sonar.coverage.exclusions \
    'App/\u00c9/**, App/\u00c9*View.swift,App/\u00e9 t.swift,App/a?b??c?d.swift,App/\ud834\udd1e=1.swift'
  echo App/A.swift > "$R/missing.txt"; analyse; assert_result sent '1 application file has'

  # Nothing was stored: the analysis is sent without the reports.
  rm "$R/coverage.xml" "$R/tests.xml"; analyse; assert_result sent '1 application file has'
  assert_no_setting sonar.coverageReportPaths; assert_no_setting sonar.testExecutionReportPaths

  setup ios; analyse
  ! grep -q 'application file' "$GITHUB_STEP_SUMMARY" || fail "$(cat "$GITHUB_STEP_SUMMARY")"
}

# The step before failed or was stopped: no file is known to have a coverage, whatever this step left.
REQ_sonar_5_6_ignores_the_reports_of_a_failed_step() {
  local case outcome files file
  for case in "failure coverage.xml tests.xml missing.txt" "failure missing.txt" "cancelled coverage.xml missing.txt" \
    "success coverage.xml tests.xml"; do
    read -r outcome files <<< "$case"
    setup ios; SONAR_PREPARED="$outcome"; R="$FAKE/other reports"; mkdir "$R"
    for file in $files; do : > "$R/$file"; done
    [ "$case" = "failure missing.txt" ] || echo '<coverage version="1"/>' > "$R/coverage.xml"
    analyse; assert_result sent 'stored coverage could not be read'
    assert_setting sonar.coverage.exclusions '**/*'
    assert_no_setting sonar.coverageReportPaths; assert_no_setting sonar.testExecutionReportPaths
  done
  echo App/A.swift > "$R/missing.txt"; SONAR_PREPARED=failure; analyse
  ! grep 'application file' "$GITHUB_STEP_SUMMARY" || fail "the number of files of a failed step"
}

# The scanner only fails on a gate that it waits for.
REQ_sonar_3_1_ignores_the_gate() {
  local platform
  for platform in android ios; do
    setup "$platform"; project_settings 'sonar.qualitygate.wait=true'
    scanner_says 0 '12:00:00.000 WARN  Quality gate: FAILED'; analyse; assert_result sent
    assert_setting sonar.qualitygate.wait false
  done
}

REQ_sonar_3_5_never_waits_for_the_gate() {
  local platform
  for platform in android ios; do
    setup "$platform"; analyse; assert_setting sonar.qualitygate.wait false
    project_settings 'sonar.qualitygate.wait : true' 'sonar.qualitygate.timeout=3000'; analyse
    [ "$(grep qualitygate "$FAKE/settings")" = sonar.qualitygate.wait=false ] || fail "$(cat "$FAKE/settings")"
  done
}

REQ_sonar_3_2_a_failed_analysis_only_warns() {
  setup ios
  scanner_says 1 '12:00:00.000 INFO  a word of the scanner
12:00:01.000 WARN  something is old
12:00:02.000 ERROR Error during SonarScanner Engine execution
12:00:02.000 ERROR The project has `too many` lines
    at com.example.Stack.trace
12:00:03.000 ERROR Re-run SonarScanner CLI using the -X switch'
  analyse; assert_warning "The project has 'too many' lines"
  printf '%s\n' "$OUT" | grep -qxF '12:00:01.000 WARN  something is old' || fail "the warning is not shown: $OUT"
  ! printf '%s\n' "$OUT" | grep -e 'a word' -e Stack || fail "more than the warnings and the errors"

  scanner_says 3 'nothing that is known'; analyse; assert_warning 'status 3'
  rm "$FAKE/bin/sonar-scanner"; PATH="$FAKE/bin:/usr/bin:/bin"; analyse; assert_warning 'not installed'
  PLATFORM=web; analyse; assert_result failed

  # The output of the scanner cannot be written: a directory has its name.
  setup android
  printf '#!/usr/bin/env bash\ndirectory="$(PATH="${PATH#*:}" mktemp "$@")" && mkdir "$directory/output" && echo "$directory"\n' \
    > "$FAKE/bin/mktemp"; chmod +x "$FAKE/bin/mktemp"
  analyse; assert_warning 'output of the scanner cannot be written'
}

REQ_sonar_3_2_sends_nothing_without_a_report_of_android() {
  local file text
  setup android; SONAR_PREPARED=failure; analyse; assert_warning 'reports could not be written'
  [ ! -e "$FAKE/arguments" ] || fail "$NOTHING_SENT"
  while IFS='|' read -r file text; do
    setup android; module core /a.jar
    rm -r "$P/core/build/$file"; analyse; assert_result sent # another module has it
    rm -r "$P/app/build/$file"; analyse; assert_warning "$text"
    [ ! -e "$FAKE/arguments" ] || fail "$file: $NOTHING_SENT"
  done <<'FILES'
reports/coverage/test/debug/report.xml|no report of the coverage
test-results/testDebugUnitTest|no result of the tests
reports/detekt/detekt.xml|no report of detekt
sonar/libraries.txt|no list of the libraries
FILES
  setup android; : > "$P/app/build/sonar/libraries.txt"; analyse; assert_warning 'no list of the libraries'
}

REQ_sonar_3_3_stops_after_ten_minutes() {
  local process before; setup android; touch "$FAKE/hang"
  before="$SECONDS"; SONAR_TIMEOUT=1 analyse; assert_warning 'did not end within 1 second'
  [ "$((SECONDS - before))" -lt 20 ] || fail "stopped after $((SECONDS - before)) seconds"
  for process in $(cat "$FAKE/processes"); do
    ! kill -0 "$process" 2> /dev/null || fail "still running: $(ps -o pid=,command= -p "$process")"
  done
  grep -q 'SONAR_TIMEOUT:-600}' "$SCRIPT" || fail "the limit is not ten minutes"
}

# GitHub sends SIGTERM to a step that reaches its own limit.
REQ_sonar_3_3_stops_the_scanner_when_it_is_stopped() {
  local script process i=0; setup android; touch "$FAKE/hang"
  : > "$GITHUB_OUTPUT"
  "$SCRIPT" android "$P" "$R" > "$FAKE/log" 2>&1 & script=$!
  while [ ! -s "$FAKE/processes" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
  [ -s "$FAKE/processes" ] || fail "the scanner did not start: $(cat "$FAKE/log")"
  kill -TERM "$script"; wait "$script" || fail "status $?"
  [ ! -e "$P/.scannerwork" ] || fail "the directory of the scanner is still in the project"
  for process in $(cat "$FAKE/processes"); do
    ! kill -0 "$process" 2> /dev/null || fail "still running: $(ps -o pid=,command= -p "$process")"
  done
  assert_result failed
}

REQ_sonar_3_4_skips_without_a_connection() {
  local platform name
  for name in android:SONAR_TOKEN android:SONAR_HOST_URL android:SONAR_PROJECT_KEY \
    ios:SONAR_TOKEN ios:SONAR_ORGANIZATION ios:SONAR_PROJECT_KEY; do
    platform="${name%%:*}" name="${name#*:}"
    setup "$platform"; export "$name="; SONAR_PREPARED=failure; analyse
    assert_result skipped "$name"; assert_result skipped connect-sonar.sh
    [ ! -e "$FAKE/arguments" ] || fail "$platform $name: $NOTHING_SENT"
    ! printf '%s\n' "$OUT" | grep '::warning' || fail "$platform $name: a warning"
  done
  setup android; unset SONAR_TOKEN SONAR_HOST_URL SONAR_PROJECT_KEY; analyse
  assert_result skipped 'SONAR_TOKEN, SONAR_PROJECT_KEY, SONAR_HOST_URL'
}

REQ_sonar_2_5_says_where_the_analysis_is() {
  setup ios; analyse; assert_result sent '(https://sonarcloud.io/dashboard?id=jane_my-app&branch=main)'
  pull_request; analyse; assert_result sent '(https://sonarcloud.io/dashboard?id=jane_my-app&pullRequest=12)'
  setup android; analyse; assert_result sent 'sent to your SonarQube server'
  ! grep -q '://' "$GITHUB_STEP_SUMMARY" || fail "an address: $(cat "$GITHUB_STEP_SUMMARY")"
}

REQ_sonar_7_2_never_shows_the_server_or_the_token() {
  local line status
  setup android
  while IFS= read -r line; do
    # An analysis that succeeds shows the same lines.
    for status in 0 1; do
      scanner_says "$status" "12:00:00.000 WARN  $line
12:00:01.000 ERROR $line (end)"
      analyse; assert_hidden "$TOKEN" example.com 9443 203.0.113.7 2001:db8 quality internal.example.net
      [ "$(printf '%s\n' "$OUT" | grep -cE '^12:.*(WARN|ERROR) +[^ ].*(before|after)')" = 2 ] || fail "nothing is left of: $line: $OUT"
      [ "$status" = 0 ] || assert_result failed '(end)'
    done
  done <<LINES
before $ADDRESS after
before [$ADDRESS/api/v2/analysis/version] after
before HTTPS://SONAR.EXAMPLE.COM:9443/Quality after
before sonar.example.com:9443 after
before sonar.example.com after
before Failed to connect to sonar.example.com/203.0.113.7:9443 after
before /203.0.113.7:9443 and [2001:db8::7]:9443 and /2001:db8:0:0:0:0:0:7:9443 after
before redirected to https://login.internal.example.net/start after
before https%3A%2F%2Fsonar.example.com%3A9443%2Fquality after
before the names of the certificate are *.example.com and example.com after
before the token $TOKEN is wrong, at $ADDRESS?token=$TOKEN after
before POST /quality/api/ce/submit after
before sonar.example.com.:9443 after
before sonar.example.com.%3A9443%2Fquality after
before see /quality. And after
before after, see /quality.
LINES

  # White space that came with a value, and the final dot of a complete name, change nothing.
  export SONAR_TOKEN=" $TOKEN"$'\r\n' SONAR_HOST_URL=$' https://sonar.example.com.:9443/quality/ \t\n'
  scanner_says 1 "12:00:00.000 ERROR before $TOKEN at sonar.example.com, sonar.example.com.:9443 and /quality/api after"
  analyse; assert_warning after; assert_hidden "$TOKEN" example 9443 quality
  grep -qxF "SONAR_TOKEN=$TOKEN" "$FAKE/env" || fail "the token keeps its white space"
  grep -qxF SONAR_HOST_URL=https://sonar.example.com.:9443/quality/ "$FAKE/env" || fail "$(grep SONAR_HOST "$FAKE/env")"
  SONAR_TOKEN=$' \n'; analyse; assert_result skipped SONAR_TOKEN

  # Another file than the path of the address.
  setup android; scanner_says 1 '12:00:00.000 ERROR /quality.txt is unreadable'
  analyse; assert_warning '/quality.txt is unreadable'
  # An address without a path hides no other path.
  setup android; SONAR_HOST_URL=https://sonar.example.com/; scanner_says 1 '12:00:00.000 ERROR /tmp/quality/a.kt is unreadable'
  analyse; assert_warning '/tmp/quality/a.kt is unreadable'
  # What is public stays readable, such as a version that looks like an IP address.
  scanner_says 1 '12:00:00.000 ERROR sonar.host.url of SonarQube 26.1 and scanner 8.5.0.16571, see https://docs.sonarsource.com/scanner'
  analyse; assert_warning 'sonar.host.url of SonarQube 26.1 and scanner 8.5.0.16571, see https://docs.sonarsource.com/scanner'

  # The address of the tests is hidden like the other one.
  export SONAR_TEST_ADDRESS=http://127.0.0.1:1; scanner_says 1 '12:00:00.000 ERROR Call to URL [http://127.0.0.1:1/api] failed'
  analyse; assert_warning failed; assert_hidden 127.0.0.1

  setup ios; scanner_says 1 "12:00:00.000 ERROR $TOKEN is unknown at https://sonarcloud.io/api"
  analyse; assert_hidden "$TOKEN"; assert_warning 'is unknown at https://sonarcloud.io/api'
}

# The filter is slow on a very long line. The cut must not leave a part of the address or of the token.
REQ_sonar_7_2_cuts_the_long_lines() {
  local long before; setup android
  long="$(head -c 1960 /dev/zero | tr '\0' a)"
  before="$SECONDS"
  {
    printf '12:00:00.000 WARN  short %s %s %s\n' "$long" "$TOKEN" "$TOKEN"
    printf '12:00:00.000 WARN  short %s sonar.example.com sonar.example.com\n' "$long"
    printf '12:00:00.000 WARN  short '; head -c 1000000 /dev/zero | tr '\0' a
    printf '\n12:00:00.000 ERROR the end\n'
  } > "$FAKE/output"
  echo 1 > "$FAKE/status"; analyse; assert_warning 'the end'
  [ "$((SECONDS - before))" -lt 20 ] || fail "$((SECONDS - before)) seconds"
  assert_hidden sonar.e "$(printf '%s' "$TOKEN" | cut -c1-5)"
  [ "$(printf '%s\n' "$OUT" | grep -c ' short ')" = 3 ] || fail "the start of the lines is not shown"
  [ "$(printf '%s\n' "$OUT" | wc -c)" -lt 7000 ] || fail "the lines are not cut"
}

REQ_sonar_7_2_says_how_to_replace_a_refused_token() {
  local line i
  for line in "Failed to query JRE metadata: GET $ADDRESS/api/v2/analysis/jres failed with HTTP 401 Unauthorized." \
    "You're not authorized to analyze this project or the project doesn't exist"; do
    setup android; scanner_says 1 "12:00:00.000 ERROR $line"; analyse
    assert_warning connect-sonar.sh; assert_hidden example.com
    # Whatever the scanner says afterwards.
    for i in $(seq 1 3000); do echo "12:00:00.000 ERROR number $i, in an output longer than the pipe of a shell"; done >> "$FAKE/output"
    analyse; assert_warning connect-sonar.sh
  done
  scanner_says 1 '12:00:00.000 WARN  401 files
12:00:00.000 ERROR The disk is full'; analyse; assert_warning 'The disk is full'
  ! grep connect-sonar.sh "$GITHUB_STEP_SUMMARY" || fail "the token was not refused"
}

REQ_sonar_7_1_gives_the_token_through_the_environment() {
  local platform address="$ADDRESS"
  for platform in android ios; do
    setup "$platform"; analyse
    grep -qxF "SONAR_TOKEN=$TOKEN" "$FAKE/env" || fail "$platform: no token"
    grep -qxF "SONAR_HOST_URL=$address" "$FAKE/env" || fail "$platform: $(grep SONAR_HOST "$FAKE/env")"
    ! grep -F -e "$TOKEN" -e "$address" "$FAKE/arguments" "$FAKE/settings" || fail "$platform: a value in a file or an argument"
    address=https://sonarcloud.io
  done
  for platform in android ios; do
    setup "$platform"; export SONAR_TEST_ADDRESS=http://127.0.0.1:1; analyse
    grep -qxF SONAR_HOST_URL=http://127.0.0.1:1 "$FAKE/env" || fail "$platform: $(grep SONAR_HOST "$FAKE/env")"
  done
  unset SONAR_HOST_URL; PLATFORM=android; analyse
  [ "$(cat "$GITHUB_OUTPUT")" != result=skipped ] || fail "the address of the tests is enough"
}

REQ_sonar_1_5_ignores_what_would_move_the_analysis() {
  local platform
  for platform in android ios; do
    setup "$platform"
    cat > "$P/sonar-project.properties" <<'SETTINGS'
# sonar.sources=Comment \
! sonar.tests=Comment
sonar.sources = App,\
    Packages/É
  sonar.projectName:My \u00e9 app
sonar.exclusions App/Legacy/**
sonar.host.url = https://other.example.org
sonar.host\.url=https://other.example.org
sonar.\
  host.url=https://other.example.org
\u0073onar.token : other
sonar.token=\
  other
sonar.login=other
sonar.password=other
sonar.organization=other
sonar.region=other
sonar.projectKey=other
sonar.projectBaseDir=other
sonar.working.directory=other
sonar.scanner.apiBaseUrl=https://other.example.org
sonar.scanner.skip=true
sonar.branch.name=other
sonar.pullrequest.key=other
sonar.scm.revision=other
http.proxyHost=other
sonar.token\ =other
sonar.token\t=other
sonar.modules=other
sonar.coverage.exclusions=Ignored/**
sonar.coverage.exclusions = App/A/**, \
  App/B \\ c.swift
SETTINGS
    printf 'sonar.sourceEncoding=UTF-8\r\nsonar.links.ci=a#b\\' >> "$P/sonar-project.properties"
    analyse; assert_result sent
    ! grep -n other "$FAKE/settings" || fail "$platform: a setting of the project moves the analysis"
    ! grep -n Comment "$FAKE/settings" || fail "$platform: a comment became a setting"
    assert_setting sonar.sources 'App,Packages/\u00c9'
    assert_setting sonar.projectName 'My \u00e9 app'
    assert_setting sonar.exclusions 'App/Legacy/**'
    assert_setting sonar.sourceEncoding UTF-8
    assert_setting sonar.links.ci 'a#b'
    assert_setting sonar.projectKey jane_my-app
    assert_setting sonar.coverage.exclusions 'App/A/**, App/B \\ c.swift'
  done
  echo App/C.swift > "$R/missing.txt"; analyse
  assert_setting sonar.coverage.exclusions 'App/A/**, App/B \\ c.swift,App/C.swift'
}

# The scanner replaces ${name} in every value, by a setting or by a variable of the environment: a description, or the
# name of a branch, could publish the token.
REQ_sonar_7_2_lets_no_value_name_the_token() {
  setup android
  project_settings 'sonar.projectDescription=a ${env.SONAR_TOKEN} b $${sonar.token}' 'sonar.projectName=$5 {a}' \
    'sonar.projectVersion=\u0024\u007benv.SONAR_TOKEN}' 'sonar.coverage.exclusions=${sonar.host.url}/**'
  module '${sonar.token}' '/${env.SONAR_TOKEN}.jar'; analyse; assert_result sent
  ! grep -F '${' "$FAKE/settings" || fail "the scanner would replace it"
  assert_setting sonar.projectDescription 'a $ {env.SONAR_TOKEN} b $$ {sonar.token}'
  assert_setting sonar.projectName '$5 {a}'
  setup ios; pull_request; SONAR_PULL_REQUEST_BRANCH='${sonar.token}'; echo 'App/${sonar.token}.swift' > "$R/missing.txt"
  analyse; assert_result sent
  ! grep -F '${' "$FAKE/settings" || fail "the scanner would replace it"
  assert_setting sonar.coverage.exclusions 'App/?{sonar.token}.swift' # still the pattern of this file
}

# fake_download <system> <machine>: sets D. The fake curl writes an archive whose scanner only says its name.
fake_download() {
  FAKE="$(mktemp -d "$TMP_ROOT/fake.XXXXXX")"; export FAKE
  export TMPDIR="$FAKE/tmp dir"; mkdir "$TMPDIR" "$FAKE/bin"
  PATH="${PATH#"${D:+${D%/*}/bin:}"}" # without the stand-ins of the case before
  D="$FAKE/the tools"
  printf '#!/bin/sh\n[ "$1" = -m ] && echo %s || echo %s\n' "$2" "$1" > "$FAKE/bin/uname"
  cat > "$FAKE/bin/curl" <<'CURL'
#!/usr/bin/env bash
for argument in "$@"; do
  [ "${previous:-}" != --output ] || printf 'not the real file' > "$argument"
  case "$argument" in https:*) echo "$argument" >> "$FAKE/urls" ;; esac
  previous="$argument"
done
CURL
  # unzip [option ...] <archive> -d <directory>
  cat > "$FAKE/bin/unzip" <<'UNZIP'
#!/usr/bin/env bash
bin="${*: -1}/sonar-scanner-$(sed 's/.*sonar-scanner-cli-//; s/\.zip$//' "$FAKE/urls" | tail -n 1)/bin"
mkdir -p "$bin"; printf '#!/bin/sh\necho scanner\n' > "$bin/sonar-scanner"; chmod +x "$bin/sonar-scanner"
UNZIP
  chmod +x "$FAKE/bin/"*; PATH="$FAKE/bin:$PATH"
}
install_scanner() { STATUS=0; OUT="$("$INSTALLER" "$D" 2>&1)" || STATUS=$?; }

REQ_sonar_7_3_installs_an_exact_version() {
  local system machine archive sum
  while read -r system machine archive sum; do
    fake_download "$system" "$machine"; install_scanner
    [ "$STATUS" != 0 ] || fail "$system: a wrong checksum is accepted"
    case "$OUT" in *"wrong checksum"*) ;; *) fail "$system: $OUT" ;; esac
    [ ! -e "$D/bin/sonar-scanner" ] || fail "$system: installed in spite of its checksum"

    printf '#!/bin/sh\ncat >> "$FAKE/sums"\n' > "$FAKE/bin/shasum"; chmod +x "$FAKE/bin/shasum"; : > "$FAKE/urls"
    install_scanner; [ "$STATUS" = 0 ] || fail "$system: $OUT"
    [ "$(cat "$FAKE/urls")" = "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-8.5.0.16571-$archive.zip" ] ||
      fail "$system: $(cat "$FAKE/urls")"
    [ "$(cut -d ' ' -f 1 "$FAKE/sums")" = "$sum" ] || fail "$system: $(cat "$FAKE/sums")"
    install_scanner; [ "$STATUS" = 0 ] || fail "$system, second run: $OUT"
    [ "$("$D/bin/sonar-scanner")" = scanner ] || fail "$system: the scanner does not run"
    [ -z "$(ls -A "$TMPDIR")" ] || fail "$system: left in the temporary directory: $(ls -A "$TMPDIR")"
  done <<'PLATFORMS'
Linux x86_64 linux-x64 62a200079f5ed38682e59ce5fb507f75b7a3c8dd672cfaf647be15a2406422cd
Darwin arm64 macosx-aarch64 b4470a59d7705ac6283caf50664afc45f58a3226eb3e5eef3a782c371e63bd57
PLATFORMS
  fake_download Linux aarch64; install_scanner
  [ "$STATUS" = 1 ] && [ ! -e "$FAKE/urls" ] || fail "another machine: status $STATUS, $OUT"
  STATUS=0; "$INSTALLER" > /dev/null 2>&1 || STATUS=$?; [ "$STATUS" = 2 ] || fail "without an argument: status $STATUS"
}

run_case REQ_sonar_4_1_sends_the_coverage
run_case REQ_sonar_4_3_sends_the_tests
run_case REQ_sonar_4_5_sends_the_findings_of_detekt
run_case REQ_sonar_4_4_sends_the_libraries
run_case REQ_sonar_4_2_describes_the_pull_request
run_case REQ_sonar_5_6_leaves_out_the_files_without_coverage
run_case REQ_sonar_5_6_ignores_the_reports_of_a_failed_step
run_case REQ_sonar_3_1_ignores_the_gate
run_case REQ_sonar_3_5_never_waits_for_the_gate
run_case REQ_sonar_3_2_a_failed_analysis_only_warns
run_case REQ_sonar_3_2_sends_nothing_without_a_report_of_android
run_case REQ_sonar_3_3_stops_after_ten_minutes
run_case REQ_sonar_3_3_stops_the_scanner_when_it_is_stopped
run_case REQ_sonar_3_4_skips_without_a_connection
run_case REQ_sonar_2_5_says_where_the_analysis_is
run_case REQ_sonar_7_2_never_shows_the_server_or_the_token
run_case REQ_sonar_7_2_cuts_the_long_lines
run_case REQ_sonar_7_2_lets_no_value_name_the_token
run_case REQ_sonar_7_2_says_how_to_replace_a_refused_token
run_case REQ_sonar_7_1_gives_the_token_through_the_environment
run_case REQ_sonar_1_5_ignores_what_would_move_the_analysis
run_case REQ_sonar_7_3_installs_an_exact_version
finish
