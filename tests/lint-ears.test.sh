#!/usr/bin/env bash
# Tests for the lint-ears PostToolUse hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/lint-ears.sh"

lint() { # lint <criterion line...>: writes a spec with these criteria, runs the hook; prints stderr, returns its status
  local p; p="$(new_harness_project)"
  mkdir -p "$p/docs/specs/login"
  { printf '## Requirements\n\n### Requirement 1\n\n#### Acceptance Criteria\n\n'; printf '%s\n' "$@"; } > "$p/docs/specs/login/design.md"
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$p/docs/specs/login/design.md" \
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
accepts_a_removed_criterion_with_a_reason() {
  local out
  out="$(lint "1. ~~The app shall remember the password.~~ (removed 2026-12-24: a skill has one cap, ADR 0015)" \
              "2. ~~The app shall log out.~~ (removed 2026-12-24: one cap (ADR 0015), not two)" \
              "3. ~~The app shall vibrate.~~ (removed: not needed)" \
              "4. **~~The app shall beep.~~** *(Removed 2026-12-24)*." \
              "- [REQ-login-1.5] ~~The app shall blink.~~ (removed 2026-12-24: x)")" \
    || fail "a removed criterion with a reason was rejected: $out"
}

rejects_a_malformed_removal() {
  local line
  for line in "1. ~~Login works.~~ (removed 2026-12-24: x) The app works (now)" \
              "1. ~~Login works.~~ (removed) The app works (now)" \
              "1. ~~Login works.~~ (removedx)" \
              "1. ~~Login works.~~ (removed 2026-12-24: x" \
              "1. ~~The app~~ works (removed: x)" \
              "1. Login works. (removed 2026-12-24: x)" \
              "1. ~~a~~ Login works ~~b~~ (removed: x)"; do
    if lint "$line" >/dev/null; then fail "accepted: $line"; fi
  done
}

shows_both_removal_forms_in_the_message() {
  local out
  out="$(lint "1. Login works.")" || true
  printf '%s' "$out" | grep -qF '~~<old sentence>~~ (removed)' || fail "bare form missing: $out"
  printf '%s' "$out" | grep -qF '~~<old sentence>~~ (removed <reason>)' || fail "reason form missing: $out"
}

run_case accepts_a_removed_criterion_with_a_reason
run_case rejects_a_malformed_removal
run_case shows_both_removal_forms_in_the_message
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

lint_doc() { # lint_doc <rel path> <body on stdin>: writes the file, runs the hook; prints stderr, returns its status
  local p; p="$(new_harness_project)"
  mkdir -p "$p/$(dirname "$1")"
  cat > "$p/$1"
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$p/$1" \
    | CLAUDE_PROJECT_DIR="$p" "$HOOK" 2>&1 >/dev/null
}

ignores_prose_citing_an_id_in_design_section() {
  local out
  out="$(lint_doc docs/specs/x/design.md <<'MD'
## Requirements

### Requirement 1: Login

#### Acceptance Criteria

1. When the user taps Login, the app shall show the home screen.

## Design

The login screen satisfies [REQ-x-1.1] and nothing else.
| ID | Note |
|---|---|
| [REQ-x-1.1] | Login works |
- [REQ-x-1.1] Login works.
MD
)" || fail "design prose was linted: $out"
}

rejects_a_non_ears_req_line_in_requirements_section() {
  local out rc=0
  out="$(lint_doc docs/specs/x/design.md <<'MD'
## Requirements

- [REQ-x-1.1] Login works.

## Design
MD
)" || rc=$?
  [ "$rc" = 2 ] || fail "exit $rc, expected 2: $out"
  printf '%s' "$out" | grep -qF 'line 3: Login works.' || fail "bad line not reported: $out"
}

accepts_marked_req_line_forms() {
  local out
  out="$(lint_doc docs/specs/x/design.md <<'MD'
## Requirements

* [REQ-x-1.1] The app shall work.
1. **[REQ-x-1.2]** The app shall work.
  + _[REQ-x-1.3]_ The app shall work.
MD
)" || fail "valid forms rejected: $out"
  if lint_doc docs/specs/x/design.md <<'MD' >/dev/null
## Requirements

- **[REQ-x-1.1]** Login works.
MD
  then fail "emphasised non-EARS line accepted"; fi
}

ignores_prose_citing_an_id_in_requirements_section() {
  lint_doc docs/specs/x/design.md <<'MD' >/dev/null || fail "prose citation was linted"
## Requirements

See [REQ-x-1.1] for the reason. Login works.
MD
}

ignores_requirements_md() {
  local out
  out="$(lint_doc docs/specs/x/requirements.md <<'MD'
#### Acceptance Criteria

1. Login works.
- [REQ-x-1.1] Login works.
MD
)" || fail "requirements.md was linted: $out"
  [ -z "$out" ] || fail "output for requirements.md: $out"
}

ignores_criteria_inside_a_code_fence() {
  local f out
  for f in '```' '~~~'; do
    out="$(lint_doc docs/specs/x/design.md <<MD
## Requirements

#### Acceptance Criteria

1. When a, the app shall b.

$f markdown
#### Acceptance Criteria
1. Login works.
- [REQ-x-9.9] Login works.
$f
MD
)" || fail "fenced lines were linted ($f): $out"
  done
}

run_case ignores_prose_citing_an_id_in_design_section
run_case rejects_a_non_ears_req_line_in_requirements_section
run_case accepts_marked_req_line_forms
run_case ignores_prose_citing_an_id_in_requirements_section
run_case ignores_requirements_md
run_case ignores_criteria_inside_a_code_fence

bad_after_fence_cases() { # bad_after_fence_cases <name> <fence lines...>: a non-EARS criterion after the lines must be rejected
  local out rc=0
  out="$({ printf '## Requirements\n\n#### Acceptance Criteria\n\n'; printf '%s\n' "$@"; printf '\n1. Login works.\n'; } | lint_doc docs/specs/x/design.md)" || rc=$?
  [ "$rc" = 2 ] || fail "exit $rc, expected 2: $out"
}

rejects_after_an_unclosed_fence() { bad_after_fence_cases x '```markdown' 'text'; }
rejects_after_a_backtick_fence_holding_a_tilde_line() { bad_after_fence_cases x '```' '~~~' '```'; }
rejects_after_a_tilde_fence_holding_a_backtick_line() { bad_after_fence_cases x '~~~' '```' '~~~'; }
rejects_after_a_long_fence_holding_a_short_one() { bad_after_fence_cases x '````' '```' '````'; }
rejects_after_a_one_line_code_span() { bad_after_fence_cases x '```code```'; }

ignores_criteria_in_a_fence_with_crlf_endings() {
  local p out; p="$(new_harness_project)"; mkdir -p "$p/docs/specs/x"
  printf '## Requirements\r\n\r\n```\r\n#### Acceptance Criteria\r\n1. Login works.\r\n```\r\n' > "$p/docs/specs/x/design.md"
  out="$(printf '{"tool_input":{"file_path":"%s/docs/specs/x/design.md"}}' "$p" | CLAUDE_PROJECT_DIR="$p" "$HOOK" 2>&1)" || fail "fenced CRLF lines were linted: $out"
}

run_case rejects_after_an_unclosed_fence
run_case rejects_after_a_backtick_fence_holding_a_tilde_line
run_case rejects_after_a_tilde_fence_holding_a_backtick_line
run_case rejects_after_a_long_fence_holding_a_short_one
run_case rejects_after_a_one_line_code_span
run_case ignores_criteria_in_a_fence_with_crlf_endings
finish
