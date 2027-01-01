#!/usr/bin/env bash
# Tests for plugins/harness-sdlc/skills/ears-spec/coverage.sh.
. "$(dirname "$0")/lib.sh"

COVERAGE="$REPO/plugins/harness-sdlc/skills/ears-spec/coverage.sh"

project_with_spec() { # prints a project whose feature "demo" has criteria 1.1, 1.2, 2.1, 10.1 and 1.10
  local p; p="$(new_project)"
  mkdir -p "$p/docs/specs/demo"
  cat > "$p/docs/specs/demo/design.md" <<'SPEC'
## Requirements

### Requirement 1: First

#### Acceptance Criteria

1. The app shall do one.
2. The app shall do two.
3. ~~The app shall do three.~~ (removed 2027-01-01: no longer wanted)
4. The app shall do four.
5. The app shall do five.
6. The app shall do six.
7. The app shall do seven.
8. The app shall do eight.
9. The app shall do nine.
10. The app shall do ten.

### Requirement 2: Second

#### Acceptance Criteria

1. The app shall do twenty-one.

```markdown
#### Acceptance Criteria

1. The app shall be an example in a code block.
```
SPEC
  printf '%s' "$p"
}

run_coverage() { # run_coverage <project> <argument>...: output in OUT, status in STATUS
  local p="$1"; shift
  STATUS=0
  OUT="$(cd "$p" && "$COVERAGE" "$@" 2>&1)" || STATUS=$?
}

covers_each_default_directory() {
  local p dir id; p="$(project_with_spec)"
  for dir in Tests tests src AppTests app/src; do mkdir -p "$p/$dir"; done
  printf '// REQ-demo-1.1\n' > "$p/Tests/one.txt"
  printf '// REQ_demo_1_2\n' > "$p/tests/two.txt"
  printf '// REQ-demo-1.4\n' > "$p/src/a.txt"
  printf '// REQ-demo-1.5\n' > "$p/AppTests/a.txt"
  printf '// REQ-demo-2.1\n' > "$p/app/src/a.txt"
  run_coverage "$p" demo
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  for id in 1.1 1.2 1.4 1.5 2.1; do
    ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-$id" || fail "$id is reported: $OUT"
  done
  printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.6" || fail "1.6 is not reported: $OUT"
}

reports_an_uncovered_id() {
  local p; p="$(project_with_spec)"
  mkdir "$p/tests"; printf 'REQ-demo-1.1\n' > "$p/tests/a.txt"
  run_coverage "$p" demo
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.2" || fail "1.2 is not reported: $OUT"
  ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.1" || fail "1.1 is reported: $OUT"
}

an_id_followed_by_a_digit_is_another_id() {
  local p form; p="$(project_with_spec)"
  mkdir "$p/tests"
  # Only 1.10 and 11.1 are in the tests: 1.1 is not covered, in either form.
  for form in 'REQ-demo-1.10 REQ-demo-11.1' 'REQ_demo_1_10 REQ_demo_11_1'; do
    printf '%s\n' "$form" > "$p/tests/a.txt"
    run_coverage "$p" demo
    printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.1" || fail "1.1 is covered by '$form': $OUT"
  done
  printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-2.1" || fail "2.1 should be uncovered: $OUT"
  ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.10" || fail "1.10 is not covered by REQ_demo_1_10: $OUT"
}

a_letter_or_underscore_may_follow_an_id() {
  local p; p="$(project_with_spec)"
  mkdir "$p/tests"
  printf 'func test_REQ_demo_1_1_does_this()\nREQ-demo-1.2: text\nREQ-demo-2.1x\nREQ-demo-1.4\n' > "$p/tests/a.txt"
  run_coverage "$p" demo
  for id in 1.1 1.2 2.1 1.4; do
    ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-$id" || fail "$id is reported: $OUT"
  done
}

ignores_criteria_in_a_code_block_and_removed_ones() {
  local p; p="$(project_with_spec)"
  mkdir "$p/tests"; : > "$p/tests/a.txt"
  run_coverage "$p" demo
  # 10 criteria in requirement 1 minus the removed 3, plus 2.1; the code block adds none.
  [ "$(printf '%s\n' "$OUT" | grep -c '^uncovered: ')" = 10 ] || fail "expected 10 uncovered IDs: $OUT"
  ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.3" || fail "a removed criterion is reported: $OUT"
  printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.10" || fail "1.10 is not reported: $OUT"
}

given_directories_replace_the_default_ones() {
  local p; p="$(project_with_spec)"
  mkdir -p "$p/tests" "$p/other dir"
  printf 'REQ-demo-1.1\n' > "$p/tests/a.txt"
  printf 'REQ-demo-1.2\n' > "$p/other dir/a.txt"
  run_coverage "$p" demo "other dir"
  printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.1" || fail "a default directory was read: $OUT"
  ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-1.2" || fail "the given directory was not read: $OUT"
}

a_dashed_id_may_have_an_underscore_between_its_numbers() {
  local p id; p="$(project_with_spec)"
  mkdir "$p/tests"
  # The form for a Kotlin function name, which cannot hold a dot.
  printf 'fun `REQ-demo-2_1 locks account`()\nfun `REQ-demo-1_2`()\nREQ-demo-1_10\nREQ-demo-1x4\n' > "$p/tests/a.kt"
  run_coverage "$p" demo
  for id in 2.1 1.2 1.10; do
    ! printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-$id" || fail "$id is reported: $OUT"
  done
  for id in 1.1 1.4; do
    printf '%s\n' "$OUT" | grep -qxF "uncovered: REQ-demo-$id" || fail "$id is not reported: $OUT"
  done
}

only_a_criterion_struck_through_as_a_whole_is_removed() {
  local p; p="$(new_project)"
  mkdir -p "$p/docs/specs/demo" "$p/tests"
  cat > "$p/docs/specs/demo/design.md" <<'SPEC'
## Requirements

### Requirement 1: First

#### Acceptance Criteria

1. ~~The app shall~~ The app shall do one ~~at once~~ (removed the delay)
2. ~~The app shall do two.~~ (removed) The app shall do two again.
3. ~~The app shall do three.~~ (removed)
4. **~~The app shall do four.~~** (Removed: see ADR (0003)).
5. ~~The app shall do five.~~
SPEC
  run_coverage "$p" demo
  [ "$OUT" = "$(printf 'uncovered: REQ-demo-%s\n' 1.1 1.2 1.5)" ] || fail "expected 1.1, 1.2 and 1.5: $OUT"
}

lists_every_criterion_that_the_lint_reads() {
  local p; p="$(new_project)"
  mkdir -p "$p/docs/specs/demo" "$p/tests"
  cat > "$p/docs/specs/demo/design.md" <<'SPEC'
## Overview

- [REQ-demo-9.1] is cited in the text, outside the requirements.

## Requirements

- [REQ-demo-7.1] The app shall do seven.
- **[REQ-demo-7.2]** The app shall do seven again.
- [REQ-demo-7.3] ~~The app shall do no more.~~ (removed)

### Requirement 1: First

#### Acceptance Criteria

  1. The app shall do one.
	2.	The app shall do two.
3. [REQ-demo-1.3] The app shall do three.
4. [REQ-demo-8.4] The app shall do four.

## Design

- [REQ-demo-9.2] is cited in the design.
1. A step of the design.
SPEC
  printf 'REQ_demo_7_2\n' > "$p/tests/a.txt"
  run_coverage "$p" demo
  [ "$OUT" = "$(printf 'uncovered: REQ-demo-%s\n' 7.1 1.1 1.2 1.3 8.4)" ] || fail "expected 7.1, 1.1, 1.2, 1.3 and 8.4: $OUT"
}

says_when_there_is_no_directory_to_read() {
  local p out; p="$(project_with_spec)"
  mkdir "$p/MyAppTests"; printf 'REQ-demo-1.1\n' > "$p/MyAppTests/a.txt"
  out="$(cd "$p" && "$COVERAGE" demo 2> "$TMP_ROOT/errors")" || fail "status $?"
  [ "$(printf '%s\n' "$out" | grep -c '^uncovered: REQ-demo-')" = 10 ] || fail "expected 10 uncovered IDs: $out"
  [ "$(wc -l < "$TMP_ROOT/errors")" -eq 1 ] && grep -qF 'no test directory' "$TMP_ROOT/errors" ||
    fail "expected one line on stderr: $(cat "$TMP_ROOT/errors")"
  mkdir "$p/tests"
  (cd "$p" && "$COVERAGE" demo 2>&1 > /dev/null) | grep -q . && fail "a line on stderr although tests exists"
  return 0
}

refuses_a_missing_argument_specification_or_directory() {
  local p; p="$(project_with_spec)"
  run_coverage "$p"
  [ "$STATUS" = 2 ] || fail "no argument: status $STATUS"
  run_coverage "$p" nothing
  [ "$STATUS" = 2 ] || fail "no specification: status $STATUS"
  run_coverage "$p" demo missing
  [ "$STATUS" = 2 ] || fail "no directory: status $STATUS"
}

run_case covers_each_default_directory
run_case reports_an_uncovered_id
run_case an_id_followed_by_a_digit_is_another_id
run_case a_letter_or_underscore_may_follow_an_id
run_case ignores_criteria_in_a_code_block_and_removed_ones
run_case given_directories_replace_the_default_ones
run_case a_dashed_id_may_have_an_underscore_between_its_numbers
run_case only_a_criterion_struck_through_as_a_whole_is_removed
run_case lists_every_criterion_that_the_lint_reads
run_case says_when_there_is_no_directory_to_read
run_case refuses_a_missing_argument_specification_or_directory
finish
