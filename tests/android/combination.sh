#!/usr/bin/env bash
# Generates a project, runs its "scripts/check.sh full" and checks the requirements of the template:
#
#   tests/android/combination.sh <combination> [min_sdk]
#
# The combinations are those of tests/android/generate.sh. It needs Copier, a JDK 21 and the Android
# SDK, and takes a few minutes.
#
# At the end, it stops the Gradle daemons, also those of other projects with the same Gradle version and
# Gradle user home. Never run two scripts of this directory at once with the same Gradle user home.
. "$(dirname "$0")/../lib.sh"
need_copier
isolate_git

COMBINATION="${1:-}"
PROJECT="$TMP_ROOT/my project"
LOG="$TMP_ROOT/full.log"
REPORTS="$PROJECT/app/build/test-results/testDebugUnitTest"

included() { # included <feature>
  case "-$COMBINATION-" in *"-$1-"*) return 0 ;; *) return 1 ;; esac
}

expect_passed() { # expect_passed <test class> <test>: the JUnit report says that the test ran and passed
  local report="$REPORTS/TEST-com.example.myapp.$1.xml"
  [ -f "$report" ] || fail "no report of $1"
  # A test that failed or was skipped has an element of its own in its "testcase".
  grep -qF "<testcase name=\"$2\" " "$report" || fail "$1 did not run \"$2\""
  grep -F "<testcase name=\"$2\" " "$report" | grep -q '/>$' || fail "$1: \"$2\" did not pass"
}

REQ_android_template_1_6_full_check_passes() {
  [ "$FULL_STATUS" = 0 ] || fail_with_log "check.sh full: status $FULL_STATUS" "$LOG"
  [ -f "$PROJECT/app/build/outputs/apk/release/app-release-unsigned.apk" ] || fail "no release APK"
}

REQ_android_template_2_1_shows_a_light_or_dark_screen() {
  expect_passed ThemeTest "the application starts on the first screen"
  expect_passed ThemeTest "the background is light by default"
  expect_passed ThemeTest "the background is dark when the system is in dark mode"
  grep -qE '<testsuite .* tests="3" skipped="0" failures="0" errors="0"' \
    "$REPORTS/TEST-com.example.myapp.ThemeTest.xml" || fail "ThemeTest did not run exactly 3 tests"
}

REQ_android_template_2_2_shows_the_selected_destination() {
  expect_passed NavigationTest "each destination shows its own screen"
}

REQ_android_template_2_3_goes_back_to_the_first_destination() {
  expect_passed NavigationTest "back returns to the first destination"
}

REQ_android_template_2_4_keeps_the_destination_of_a_recreated_activity() {
  expect_passed NavigationTest "the destination survives the recreation of the activity"
}

REQ_android_template_2_5_stores_the_sample_entity() {
  expect_passed SampleDaoTest "an inserted sample is read, listed and deleted"
}

REQ_android_template_2_6_injects_the_sample_dao() {
  expect_passed InjectionTest "the sample DAO is injected"
  ! grep -q 'A resource was acquired at attached stack trace but never released' "$REPORTS"/TEST-*.xml ||
    fail "a test leaves its database open"
}

REQ_android_template_2_7_runs_every_test_on_the_jvm() {
  local found expected="ThemeTest"
  found="$(find "$PROJECT" -type d -name androidTest)"
  [ -z "$found" ] || fail "tests for a device: $found"
  ! included navigation || expected="NavigationTest $expected"
  ! included room || expected="SampleDaoTest $expected"
  if included hilt && included room; then expected="InjectionTest $expected"; fi
  found="$(cd "$REPORTS" && find . -name 'TEST-*.xml' | sed -e 's/.*\.\([A-Za-z]*\)\.xml$/\1/' | LC_ALL=C sort)"
  expected="$(printf '%s\n' "$expected" | tr ' ' '\n' | LC_ALL=C sort)"
  [ "$found" = "$expected" ] || fail "testDebugUnitTest ran:" $found
}

REQ_android_template_3_7_leaves_the_checkout_unchanged() {
  local changes; changes="$(git -C "$PROJECT" status --porcelain)" || fail "git status failed"
  [ -z "$changes" ] || fail "$changes"
}

REQ_android_template_3_8_runs_detekt_and_r8() {
  grep -qF '> Task :app:detekt' "$LOG" || fail "detekt did not run"
  # check.sh only warns when detekt fails. A fresh project must give no warning.
  if grep -qF 'detekt reported problems or could not run' "$LOG"; then
    # The output of the release build comes after the reason.
    sed '/detekt reported problems or could not run/q' "$LOG" > "$TMP_ROOT/detekt.log"
    fail_with_log "detekt failed" "$TMP_ROOT/detekt.log"
  fi
  [ -f "$PROJECT/app/build/outputs/mapping/release/mapping.txt" ] || fail "R8 did not run"
}

echo "== $COMBINATION${2:+, minimum SDK $2}"
"$REPO/tests/android/generate.sh" "$COMBINATION" "$PROJECT" ${2:+"$2"} || exit 1
stop_gradle_at_exit "$PROJECT"

# Without the build cache of Gradle, which would give the result of an earlier project. gradlew reads
# this variable.
FULL_STATUS=0
GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.caching=false" "$PROJECT/scripts/check.sh" full > "$LOG" 2>&1 || FULL_STATUS=$?

run_case REQ_android_template_1_6_full_check_passes
run_case REQ_android_template_2_1_shows_a_light_or_dark_screen
if included navigation; then
  run_case REQ_android_template_2_2_shows_the_selected_destination
  run_case REQ_android_template_2_3_goes_back_to_the_first_destination
  run_case REQ_android_template_2_4_keeps_the_destination_of_a_recreated_activity
fi
if included room; then run_case REQ_android_template_2_5_stores_the_sample_entity; fi
if included hilt && included room; then run_case REQ_android_template_2_6_injects_the_sample_dao; fi
run_case REQ_android_template_2_7_runs_every_test_on_the_jvm
run_case REQ_android_template_3_7_leaves_the_checkout_unchanged
run_case REQ_android_template_3_8_runs_detekt_and_r8
finish
