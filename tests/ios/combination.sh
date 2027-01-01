#!/usr/bin/env bash
# Generates a project, runs its "scripts/check.sh full" and checks the requirements of the template:
#
#   tests/ios/combination.sh <combination> [min_ios]
#
# The combinations are those of tests/ios/generate.sh. It needs Copier, jq, Xcode 27.2 or later with an iOS
# version for the simulator, and the network, from which the check script downloads SwiftLint. It leaves the
# simulator "Harness tests" running, as the check script does.
. "$(dirname "$0")/../lib.sh"
need_copier
isolate_git

COMBINATION="${1:-}"
MIN_IOS="${2:-18.0}"
PROJECT="$TMP_ROOT/my project"
LOG="$TMP_ROOT/full.log"
RESULTS="$TMP_ROOT/results"
RESULTS_ERRORS="$TMP_ROOT/results-errors.log"
APPLICATION="$PROJECT/.build/DerivedData/Build/Products/Release-iphoneos/My App.app"

expected_tests() { # prints the name of each test that a project with these features has
  echo "REQ-ios-template-2.1 shows a light or dark screen"
  echo "REQ-ios-template-2.2 shows its texts in French or in English"
  if included navigation; then
    echo "REQ-ios-template-2.3 each destination shows its own screen"
    echo "REQ-ios-template-2.4 a destination keeps its state"
    echo "REQ-ios-template-2.5 a destination of another version is left out"
    echo "REQ-ios-template-2.5 the destination is restored"
    echo "REQ-ios-template-2.5 the scene stores the destination"
    echo "REQ-ios-template-2.5 unreadable data gives the first destination"
  fi
  if included swiftdata; then
    echo "REQ-ios-template-2.6 a change that cannot be saved is undone"
    echo "REQ-ios-template-2.6 an item is inserted, read, listed and deleted"
    echo "REQ-ios-template-2.6 items with the same title keep one order"
    echo "REQ-ios-template-2.6 the changes are saved"
  fi
}

expect_results() { # at least one test ran, and its result could be read
  [ -s "$RESULTS" ] || fail_with_log "no result of a test could be read" "$RESULTS_ERRORS"
}

expect_passed() { # expect_passed <criterion>: at least one test has its ID, and all of those that have it passed
  local results; expect_results
  results="$(grep -F -e " REQ-ios-template-$1 " "$RESULTS")" || fail "no test of the criterion $1 ran"
  ! printf '%s\n' "$results" | grep -v '^Passed ' || fail "a test of the criterion $1 did not pass"
}

expect_property() { # expect_property <key> <compact JSON>: a value of the Info.plist of the release application
  local value
  value="$(plutil -convert json -o - "$APPLICATION/Info.plist" | jq -c --arg key "$1" '.[$key]')" ||
    fail "the Info.plist of the application cannot be read"
  [ "$value" = "$2" ] || fail "Info.plist: $1 is $value instead of $2"
}

REQ_ios_template_1_6_full_check_passes() {
  [ "$FULL_STATUS" = 0 ] || fail_with_log "check.sh full: status $FULL_STATUS" "$LOG"
  [ -x "$APPLICATION/My App" ] || fail "no release application for a device"
  expect_property CFBundleSupportedPlatforms '["iPhoneOS"]'
}

REQ_ios_template_1_8_builds_without_another_tool() {
  expect_property CFBundleDisplayName '"My App"'
  expect_property CFBundleIdentifier '"com.example.myapp"'
  expect_property MinimumOSVersion "\"$MIN_IOS\""
  expect_property UIDeviceFamily '[1,2]' # iPhone and iPad
}

REQ_ios_template_2_1_shows_a_light_or_dark_screen() { expect_passed 2.1; }
REQ_ios_template_2_2_shows_its_texts_in_two_languages() { expect_passed 2.2; }
REQ_ios_template_2_3_shows_the_selected_destination() { expect_passed 2.3; }
REQ_ios_template_2_4_keeps_the_state_of_a_destination() { expect_passed 2.4; }
REQ_ios_template_2_5_restores_the_destination() { expect_passed 2.5; }
REQ_ios_template_2_6_stores_the_sample_entity() { expect_passed 2.6; }

REQ_ios_template_2_9_runs_only_the_tests_of_its_features() {
  expect_results
  expected_tests | LC_ALL=C sort > "$TMP_ROOT/expected"
  sed 's/^[^ ]* //' "$RESULTS" | LC_ALL=C sort > "$TMP_ROOT/found"
  diff "$TMP_ROOT/expected" "$TMP_ROOT/found" || fail "the tests that ran (>) are not the expected ones (<)"
}

REQ_ios_template_3_9_leaves_the_checkout_unchanged() {
  local changes; changes="$(git -C "$PROJECT" status --porcelain)" || fail "git status failed"
  [ -z "$changes" ] || fail "$changes"
}

echo "== $COMBINATION, minimum iOS $MIN_IOS"
show_progress
"$REPO/tests/ios/generate.sh" "$COMBINATION" "$PROJECT" ${2:+"$2"} || exit 1

FULL_STATUS=0
"$PROJECT/scripts/check.sh" full > "$LOG" 2>&1 || FULL_STATUS=$?
ios_test_results "$PROJECT" > "$RESULTS" 2> "$RESULTS_ERRORS"

run_case REQ_ios_template_1_6_full_check_passes
run_case REQ_ios_template_1_8_builds_without_another_tool
run_case REQ_ios_template_2_1_shows_a_light_or_dark_screen
run_case REQ_ios_template_2_2_shows_its_texts_in_two_languages
if included navigation; then
  run_case REQ_ios_template_2_3_shows_the_selected_destination
  run_case REQ_ios_template_2_4_keeps_the_state_of_a_destination
  run_case REQ_ios_template_2_5_restores_the_destination
fi
if included swiftdata; then run_case REQ_ios_template_2_6_stores_the_sample_entity; fi
run_case REQ_ios_template_2_9_runs_only_the_tests_of_its_features
run_case REQ_ios_template_3_9_leaves_the_checkout_unchanged
finish
