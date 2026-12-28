#!/usr/bin/env bash
# Tests for the require-spec PreToolUse hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/require-spec.sh"
CRITERION='1. When the user taps Save, the app shall store the scan.'

run_hook() { # run_hook <project dir>: a Write of src/app.ts; prints the hook's stdout
  printf '{"tool_name":"Write","agent_id":"a1","tool_input":{"file_path":"%s/src/app.ts"}}' "$1" \
    | CLAUDE_PROJECT_DIR="$1" "$HOOK"
}

spec_with() { # spec_with <project> <file name> <body>
  mkdir -p "$1/docs/specs/login"
  printf '%s\n' "$3" > "$1/docs/specs/login/$2"
}

is_denied() { [ "$(printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision // empty')" = "deny" ]; }

allows_code_with_ears_criterion_in_design_md() {
  local p out; p="$(new_harness_project)"
  spec_with "$p" design.md "$(printf '#### Acceptance Criteria\n\n%s' "$CRITERION")"
  out="$(run_hook "$p")" || fail "hook exited $?"
  is_denied "$out" && fail "denied: $out"
  return 0
}

denies_code_when_the_only_spec_is_requirements_md() {
  local p out; p="$(new_harness_project)"
  spec_with "$p" requirements.md "$(printf '#### Acceptance Criteria\n\n%s' "$CRITERION")"
  out="$(run_hook "$p")" || fail "hook exited $?"
  is_denied "$out" || fail "not denied: $out"
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason' | grep -qF 'docs/specs/<feature>/design.md' || fail "reason does not name design.md: $out"
}

denies_code_when_criteria_only_in_plan_md() {
  local p out; p="$(new_harness_project)"
  spec_with "$p" plan.md "- [REQ-login-1.1] When the user taps Save, the app shall store the scan."
  out="$(run_hook "$p")" || fail "hook exited $?"
  is_denied "$out" || fail "not denied: $out"
}

deny_message_points_to_design_md() {
  local p out reason; p="$(new_harness_project)"
  out="$(run_hook "$p")" || fail "hook exited $?"
  reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
  printf '%s' "$reason" | grep -qF 'docs/specs/<feature>/design.md' || fail "no design.md path: $reason"
  printf '%s' "$reason" | grep -qiE 'cc-sdd|kiro' && fail "names cc-sdd or kiro: $reason"
  return 0
}

run_case allows_code_with_ears_criterion_in_design_md
run_case denies_code_when_the_only_spec_is_requirements_md
run_case denies_code_when_criteria_only_in_plan_md
run_case deny_message_points_to_design_md
denies_code_when_the_only_criterion_is_in_a_code_fence() {
  local p out; p="$(new_harness_project)"
  spec_with "$p" design.md "$(printf '## Requirements\n\n```\n#### Acceptance Criteria\n\n%s\n- [REQ-login-1.1] %s\n```' "$CRITERION" "$CRITERION")"
  out="$(run_hook "$p")" || fail "hook exited $?"
  is_denied "$out" || fail "not denied: $out"
}

run_case denies_code_when_the_only_criterion_is_in_a_code_fence
finish
