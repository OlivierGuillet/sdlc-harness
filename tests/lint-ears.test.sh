#!/usr/bin/env bash
# Tests for the lint-ears PostToolUse hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/lint-ears.sh"

lint() { # lint <criterion line...>: writes a spec with these criteria, runs the hook; prints stderr, returns its status
  local p; p="$(new_harness_project)"
  mkdir -p "$p/docs/specs/login"
  { printf '# Requirements\n\n### Requirement 1\n\n#### Acceptance Criteria\n\n'; printf '%s\n' "$@"; } > "$p/docs/specs/login/requirements.md"
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$p/docs/specs/login/requirements.md" \
    | CLAUDE_PROJECT_DIR="$p" "$HOOK" 2>&1 >/dev/null
}

accepts_ears_criteria() {
  lint "1. When the user taps Login, the app shall show the home screen." \
       "2. The app shall store the token in the Keychain." || fail "valid criteria were rejected"
}

rejects_a_non_ears_criterion() {
  local out
  if out="$(lint "1. Login works.")"; then fail "a non-EARS criterion was accepted"; fi
  printf '%s' "$out" | grep -qF 'line 7: Login works.' || fail "the bad line is not reported: $out"
}

accepts_a_removed_criterion() {
  local out
  out="$(lint "1. When the user taps Login, the app shall show the home screen." \
              "2. ~~The app shall remember the password.~~ (removed)" \
              "3. **~~If the network is down, then the app shall retry.~~** (removed)" \
              "4. ~~The app shall log out after 5 minutes.~~ *(removed)*" \
              "5. ~~The app shall show a banner.~~ (Removed)." \
              "6. ~~The app shall vibrate.~~ _(removed)_")" \
    || fail "a struck-through criterion was rejected: $out"
}

rejects_a_struck_word_that_leaves_no_ears_sentence() {
  if lint "1. ~~The app~~ shows the home screen." >/dev/null; then fail "only part of the line is struck, the rest is not EARS"; fi
}

accepts_a_criterion_with_a_struck_word() {
  lint "1. When the user taps Login, the app shall show the ~~home~~ dashboard screen." || fail "rejected"
}

accepts_a_struck_first_word() {
  lint "1. ~~When~~ If the network is down, then the app shall retry." || fail "rejected"
}

accepts_two_struck_words() {
  lint "1. When the user taps ~~Send~~ Share, the app shall open the ~~mail~~ share sheet." || fail "rejected"
}

checks_explicit_req_lines_too() {
  if lint "- [REQ-login-1.1] Login works." >/dev/null; then fail "a non-EARS REQ line was accepted"; fi
  lint "- [REQ-login-1.2] ~~The app shall remember the password.~~ (removed)" || fail "a removed REQ line was rejected"
}

run_case accepts_ears_criteria
run_case rejects_a_non_ears_criterion
run_case accepts_a_removed_criterion
rejects_text_between_two_struck_parts() {
  local line
  for line in "1. ~~The app~~ Login works ~~badly~~" "1. ~~a~~ Login works ~~b~~ (removed)" "1. ~~a~~~~b~~ (removed)"; do
    if lint "$line" >/dev/null; then fail "accepted: $line"; fi
  done
}

rejects_a_struck_line_without_removed() {
  if lint "1. ~~Login works.~~" >/dev/null; then fail "a struck line without (removed) was accepted"; fi
}

run_case rejects_a_struck_word_that_leaves_no_ears_sentence
run_case rejects_text_between_two_struck_parts
run_case rejects_a_struck_line_without_removed
run_case accepts_a_criterion_with_a_struck_word
run_case accepts_a_struck_first_word
run_case accepts_two_struck_words
run_case checks_explicit_req_lines_too

lint_file() { # lint_file <rel path> <content line>: writes the file, runs the hook; prints stderr, returns its status
  local p; p="$(new_harness_project)"
  mkdir -p "$p/$(dirname "$1")"
  printf '#### Acceptance Criteria\n\n%s\n' "$2" > "$p/$1"
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$p/$1" \
    | CLAUDE_PROJECT_DIR="$p" "$HOOK" 2>&1 >/dev/null
}

checks_criteria_in_design_md() {
  local rc=0
  lint_file docs/specs/x/design.md "1. Login works." >/dev/null || rc=$?
  [ "$rc" = 2 ] || fail "exit $rc, expected 2"
}

ignores_req_lines_in_plan_md() {
  local out
  out="$(lint_file docs/specs/x/plan.md "- [REQ-x-1.1] add the test")" || fail "exit $?"
  [ -z "$out" ] || fail "unexpected output: $out"
}

ignores_nested_ui_design_md() {
  lint_file docs/specs/x/ui/design.md "1. Login works." >/dev/null || fail "nested ui/design.md was linted"
}

run_case checks_criteria_in_design_md
run_case ignores_req_lines_in_plan_md
run_case ignores_nested_ui_design_md
finish
