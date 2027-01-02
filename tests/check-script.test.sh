#!/usr/bin/env bash
# Tests for the check script of generated Android projects, with a fake Gradle, JDK and SDK.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/project/android/scripts/check.sh"

fake_jdk() { # fake_jdk <directory> <version>: a directory whose bin/java reports that version
  mkdir -p "$1/bin"
  printf '#!/usr/bin/env bash\necho "Picked up JAVA_TOOL_OPTIONS: -Dx=1" >&2\necho "openjdk version \\"%s\\" 2026-01-01" >&2\n' "$2" \
    > "$1/bin/java"
  chmod +x "$1/bin/java"
}

# new_android_project: sets P (a project with the script and a fake gradlew), JDK, SDK and GRADLE_LOG.
# The fake writes a line per call, "argument|argument|", and what else it received to $GRADLE_LOG.context.
new_android_project() {
  P="$(real "$(new_project)")"
  JDK="$P/../a jdk"; SDK="$P/../an sdk"
  fake_jdk "$JDK" 21.0.13; mkdir "$SDK" "$P/scripts"
  cp -p "$SCRIPT" "$P/scripts/check.sh" || fail "no check script"
  cat > "$P/gradlew" <<'FAKE'
#!/usr/bin/env bash
{ printf '%s|' "$@"; echo; } >> "$GRADLE_LOG"
printf '%s|%s|%s|%s|%s\n' "$PWD" "$JAVA_HOME" "$ANDROID_HOME" "${ANDROID_SDK_ROOT:-}" "$(cat)" > "$GRADLE_LOG.context"
[ -z "${GRADLE_STDERR:-}" ] || printf '%s\n' "$GRADLE_STDERR" >&2
for argument in "$@"; do
  [ -z "${GRADLE_FAIL_ON:-}" ] || [ "$argument" != "${GRADLE_FAIL_ON%=*}" ] || exit "${GRADLE_FAIL_ON#*=}"
done
exit "${GRADLE_EXIT:-0}"
FAKE
  chmod +x "$P/gradlew"
  unset JAVA_HOME ANDROID_HOME ANDROID_SDK_ROOT GITHUB_ACTIONS GRADLE_STDERR GRADLE_EXIT GRADLE_FAIL_ON
  export GRADLE_LOG="$P/../gradle.log" CHECK_JAVA_CANDIDATES="$JDK" CHECK_SDK_CANDIDATES="$SDK"
}

check() { # check [argument ...]: runs the script from the project; sets OUT, ERR and STATUS
  STATUS=0
  OUT="$(cd "$P" && echo typed | ./scripts/check.sh "$@" 2>"$P/../stderr")" || STATUS=$?
  ERR="$(cat "$P/../stderr")"
}

gradle_calls() { if [ -f "$GRADLE_LOG" ]; then cat "$GRADLE_LOG"; fi; }

assert_calls() { # assert_calls [call ...]: Gradle was called with these arguments, in this order
  local want=""
  [ "$#" = 0 ] || want="$(printf -- '--console=plain|%s|\n' "$@")"
  [ "$(gradle_calls)" = "$want" ] || fail "calls: $(gradle_calls)
wanted: $want"
}

assert_success() { [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT $ERR"; }
assert_failure() { [ "$STATUS" != 0 ] || fail "status 0: $OUT $ERR"; }
assert_error() { # assert_error <text>: standard error holds the text
  printf '%s' "$ERR" | grep -qF -e "$1" || fail "no \"$1\" on standard error: $ERR"
}

FAST='spotlessCheck|lintDebug|testDebugUnitTest|--continue'

REQ_android_template_3_1_formats_only_the_given_kotlin_files() {
  new_android_project; touch "$P/a.kt" "$P/b c.kts" "$P/d.xml"
  check format a.kt "b c.kts" d.xml
  assert_success
  assert_calls "spotlessApply|-PspotlessIdeHook=$P/a.kt,$P/b c.kts"
}

REQ_android_template_3_1_finds_the_files_from_any_directory() {
  new_android_project; mkdir "$P/app"; touch "$P/app/a.kt" "$P/app/-b.kt"; ln -s "$P" "$P/../link"
  STATUS=0; (cd "$P/app" && CDPATH=.. "$P/../link/scripts/check.sh" format a.kt -b.kt "$P/../link/app/a.kt") || STATUS=$?
  assert_success
  assert_calls "spotlessApply|-PspotlessIdeHook=$P/app/a.kt,$P/app/-b.kt,$P/app/a.kt"
}

REQ_android_template_3_1_formats_a_file_with_a_comma_or_fails_clearly() {
  new_android_project; touch "$P/a,b.kt" "$P/c.kt"
  check format c.kt "a,b.kt"
  assert_failure; assert_error "a,b.kt"; assert_error "comma"; assert_calls
}

REQ_android_template_3_2_ignores_other_files_without_gradle() {
  new_android_project; touch "$P/README.md"; mkdir "$P/directory.kt"
  export CHECK_JAVA_CANDIDATES="" CHECK_SDK_CANDIDATES=""
  local file
  for file in README.md deleted.kt directory.kt; do
    check format "$file"
    assert_success; assert_calls
    [ -z "$OUT$ERR" ] || fail "$file: output: $OUT $ERR"
  done
}

REQ_android_template_3_3_formats_everything_without_a_file() {
  new_android_project; check format
  assert_success; assert_calls spotlessApply
  export GRADLE_EXIT=1; check format
  assert_failure
}

REQ_android_template_3_4_reports_a_file_that_cannot_be_formatted() {
  new_android_project; touch "$P/a.kt" "$P/b c.kt"
  export GRADLE_EXIT=1
  # The format hook keeps the end of the output: the frames of a stack trace would hide the reason.
  export GRADLE_STDERR=$'Expecting a top level declaration\n\tat java.base@21/a.B$C.d(B.java:1)\n  looked at (a)'
  check format a.kt "b c.kt"
  assert_failure; assert_error "Expecting a top level declaration"; assert_error "$P/a.kt"; assert_error "$P/b c.kt"
  assert_error "looked at (a)"
  ! printf '%s' "$ERR" | grep -qF B.java || fail "a stack trace is printed: $ERR"
  export GRADLE_EXIT=0 GRADLE_STDERR="DID NOT CONVERGE"
  check format a.kt
  assert_failure; assert_error "DID NOT CONVERGE"; assert_error "$P/a.kt"
  export GRADLE_STDERR="IS DIRTY"
  check format a.kt
  assert_success
}

REQ_android_template_3_5_fast_checks_format_lint_and_tests() {
  new_android_project; check fast
  assert_success; assert_calls "$FAST"
  [ "$(cat "$GRADLE_LOG.context")" = "$P|$JDK|$SDK||" ] \
    || fail "directory, JDK, SDK and input of Gradle: $(cat "$GRADLE_LOG.context")"
  export GRADLE_EXIT=1; check fast
  assert_failure
}

REQ_android_template_3_8_full_adds_detekt_and_the_release_build() {
  new_android_project; check full
  assert_success; assert_calls "$FAST" "detekt|--continue" assembleRelease
  ! printf '%s\n' "$OUT$ERR" | grep -q warning || fail "a warning without a finding: $OUT $ERR"
  : > "$GRADLE_LOG"; export GRADLE_FAIL_ON=lintDebug=1; check full
  assert_failure; assert_calls "$FAST"
  export GRADLE_FAIL_ON=assembleRelease=1; check full
  assert_failure
}

REQ_android_template_3_9_detekt_does_not_fail_the_check() {
  new_android_project; export GRADLE_FAIL_ON=detekt=1; check full
  assert_success; assert_calls "$FAST" "detekt|--continue" assembleRelease
  printf '%s\n' "$OUT" | grep -q '^warning:.*detekt' || fail "no warning: $OUT"
  export GITHUB_ACTIONS=true; check full
  assert_success
  printf '%s\n' "$OUT" | grep -q '^::warning::.*detekt' || fail "no GitHub warning: $OUT"
}

REQ_sonar_4_1_full_measures_the_coverage() {
  new_android_project; touch "$P/sonar-project.properties"; check full
  assert_success
  assert_calls "$FAST|-PharnessCoverage" "detekt|--continue|-PharnessCoverage" "assembleRelease|-PharnessCoverage"
}

REQ_sonar_1_3_full_measures_nothing_without_sonar() {
  new_android_project; check full
  assert_success; assert_calls "$FAST" "detekt|--continue" assembleRelease
}

REQ_sonar_4_1_fast_never_measures() {
  new_android_project; touch "$P/sonar-project.properties"; check fast
  assert_success; assert_calls "$FAST"
}

REQ_sonar_4_1_coverage_writes_the_reports() {
  new_android_project; touch "$P/sonar-project.properties"; check coverage
  assert_success; assert_calls "createDebugUnitTestCoverageReport|sonarLibraries|-PharnessCoverage"
  export GRADLE_EXIT=1; check coverage
  assert_failure
  : > "$GRADLE_LOG"; check coverage app/a.kt
  [ "$STATUS" = 2 ] || fail "status with an argument: $STATUS: $OUT $ERR"
  assert_error "coverage takes no argument: app/a.kt"; assert_error "Usage: scripts/check.sh"; assert_calls
  check; assert_error "  coverage "
}

REQ_android_template_3_10_names_what_is_missing() {
  new_android_project; fake_jdk "$P/../jdk 17" 17.0.9; fake_jdk "$P/../jdk 8" 1.8.0_402; touch "$P/a.kt"
  mkdir -p "$P/../stub/bin"; printf '#!/bin/sh\necho "Unable to locate a Java Runtime." >&2\nexit 1\n' > "$P/../stub/bin/java"
  chmod +x "$P/../stub/bin/java"
  local command candidates
  for command in "format a.kt" format fast full coverage env; do
    for candidates in "" "$P/../jdk 17:$P/../jdk 8" "$P/../stub:$P/../none"; do
      export CHECK_JAVA_CANDIDATES="$candidates"
      check $command # unquoted: a command and its argument
      assert_failure; assert_error "JDK 21"; assert_error JAVA_HOME; assert_calls
      ! printf '%s' "$ERR" | grep -qF "Android SDK" || fail "$command: the SDK is not missing: $ERR"
    done
    export CHECK_JAVA_CANDIDATES="$JDK" CHECK_SDK_CANDIDATES="$P/../none"
    check $command
    assert_failure; assert_error "Android SDK"; assert_error ANDROID_HOME; assert_calls
    [ -z "$OUT" ] || fail "$command: output without an SDK: $OUT"
    export CHECK_JAVA_CANDIDATES=""; check $command
    assert_failure; assert_error "JDK 21"; assert_error "Android SDK"
    export CHECK_SDK_CANDIDATES="$SDK"
  done
}

REQ_android_template_3_10_prefers_the_environment_to_the_usual_locations() {
  new_android_project; mkdir "$P/../sdk of the environment"
  fake_jdk "$P/../jdk 25" 25; fake_jdk "$P/../jdk 17" 17.0.9
  export JAVA_HOME="$P/../jdk 25" ANDROID_HOME="$P/../sdk of the environment"
  check env
  assert_success
  [ "$OUT" = "JAVA_HOME=$P/../jdk 25
ANDROID_HOME=$P/../sdk of the environment" ] || fail "output: $OUT"
  # Unusable values are replaced.
  export JAVA_HOME="$P/../jdk 17" ANDROID_HOME="$P/../none"
  export CHECK_JAVA_CANDIDATES="$P/../jdk 17:$JDK" CHECK_SDK_CANDIDATES="$P/../none:$SDK"
  check env
  assert_success
  [ "$OUT" = "JAVA_HOME=$JDK
ANDROID_HOME=$SDK" ] || fail "output: $OUT"
}

# The Android plugin stops when its old variable and ANDROID_HOME name two directories.
REQ_android_template_3_10_gives_gradle_a_single_sdk() {
  new_android_project; export ANDROID_SDK_ROOT="$P/../old sdk"; check fast
  assert_success
  [ "$(cat "$GRADLE_LOG.context")" = "$P|$JDK|$SDK||" ] || fail "context of Gradle: $(cat "$GRADLE_LOG.context")"
}

REQ_android_template_3_10_reads_the_sdk_from_local_properties() {
  new_android_project; export CHECK_SDK_CANDIDATES=""
  local sdk="$P/../path with space" line; mkdir "$sdk"
  for line in "sdk.dir=$sdk" "sdk.dir = $sdk" "sdk.dir=${sdk// /\\ }" "sdk.dir=$sdk"$'\r'; do
    printf '#sdk.dir=/commented\n%s\n' "$line" > "$P/local.properties"
    check env
    assert_success
    printf '%s\n' "$OUT" | grep -qxF "ANDROID_HOME=$sdk" || fail "$line gives: $OUT"
  done
}

REQ_android_template_3_10_reads_local_properties_without_a_final_newline() {
  new_android_project; mkdir "$P/../local sdk"
  printf 'sdk.dir=%s' "$P/../local sdk" > "$P/local.properties"
  check env
  assert_success
  printf '%s\n' "$OUT" | grep -qxF "ANDROID_HOME=$P/../local sdk" || fail "output: $OUT"
}

# As the Android plugin does: env has to name the SDK that the build uses.
REQ_android_template_3_10_prefers_local_properties_to_the_environment() {
  new_android_project; mkdir "$P/../local sdk" "$P/../sdk of the environment"
  export ANDROID_HOME="$P/../sdk of the environment"
  echo "sdk.dir=$P/../local sdk" > "$P/local.properties"
  check env
  assert_success
  printf '%s\n' "$OUT" | grep -qxF "ANDROID_HOME=$P/../local sdk" || fail "output: $OUT"
  echo "sdk.dir=$P/../none" > "$P/local.properties"; check env
  assert_success
  printf '%s\n' "$OUT" | grep -qxF "ANDROID_HOME=$ANDROID_HOME" || fail "output with an unusable sdk.dir: $OUT"
}

REQ_android_template_3_11_prints_its_usage() {
  new_android_project
  check; assert_failure; assert_error "Usage: scripts/check.sh"
  check unknown; assert_failure; assert_error "Usage: scripts/check.sh"; assert_error unknown
  [ -z "$OUT" ] || fail "output: $OUT"
  assert_calls
}

# An argument that is ignored hides a mistake: "fast app/a.kt" would check the whole project.
REQ_android_template_3_12_refuses_an_argument() {
  new_android_project; local command
  # Without tools too: the message is about the argument, not about what is missing.
  export CHECK_JAVA_CANDIDATES="" CHECK_SDK_CANDIDATES=""
  for command in fast full coverage env; do
    check "$command" "app/a b.kt" --info
    [ "$STATUS" = 2 ] || fail "$command: status $STATUS: $OUT $ERR"
    assert_error "$command takes no argument: app/a b.kt --info"; assert_error "Usage: scripts/check.sh"
    ! printf '%s' "$ERR" | grep -qE 'JDK 21|no Android SDK' || fail "$command looks for the tools: $ERR"
    [ -z "$OUT" ] || fail "$command: output: $OUT"
    check "$command" ""
    [ "$STATUS" = 2 ] || fail "$command with an empty argument: status $STATUS: $OUT $ERR"
  done
  export CHECK_JAVA_CANDIDATES="$JDK" CHECK_SDK_CANDIDATES="$SDK"
  for command in fast full coverage env; do
    check "$command" app/a.kt
    [ "$STATUS" = 2 ] || fail "$command with the tools: status $STATUS: $OUT $ERR"
  done
  assert_calls
}

REQ_android_template_3_5_is_executable_in_a_generated_project() {
  local p; p="$(new_project)"; render "$p" || fail "no project"
  [ -x "$p/scripts/check.sh" ] || fail "scripts/check.sh is not executable"
}

run_case REQ_android_template_3_1_formats_only_the_given_kotlin_files
run_case REQ_android_template_3_1_finds_the_files_from_any_directory
run_case REQ_android_template_3_1_formats_a_file_with_a_comma_or_fails_clearly
run_case REQ_android_template_3_2_ignores_other_files_without_gradle
run_case REQ_android_template_3_3_formats_everything_without_a_file
run_case REQ_android_template_3_4_reports_a_file_that_cannot_be_formatted
run_case REQ_android_template_3_5_fast_checks_format_lint_and_tests
run_case REQ_android_template_3_8_full_adds_detekt_and_the_release_build
run_case REQ_android_template_3_9_detekt_does_not_fail_the_check
run_case REQ_sonar_4_1_full_measures_the_coverage
run_case REQ_sonar_1_3_full_measures_nothing_without_sonar
run_case REQ_sonar_4_1_fast_never_measures
run_case REQ_sonar_4_1_coverage_writes_the_reports
run_case REQ_android_template_3_10_names_what_is_missing
run_case REQ_android_template_3_10_prefers_the_environment_to_the_usual_locations
run_case REQ_android_template_3_10_gives_gradle_a_single_sdk
run_case REQ_android_template_3_10_reads_the_sdk_from_local_properties
run_case REQ_android_template_3_10_reads_local_properties_without_a_final_newline
run_case REQ_android_template_3_10_prefers_local_properties_to_the_environment
run_case REQ_android_template_3_11_prints_its_usage
run_case REQ_android_template_3_12_refuses_an_argument
need_copier
run_case REQ_android_template_3_5_is_executable_in_a_generated_project
finish
