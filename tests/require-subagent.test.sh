#!/usr/bin/env bash
# Tests for the require-subagent PreToolUse hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/require-subagent.sh"

run_hook() { # run_hook <project dir> <json>: prints the hook's stdout
  printf '%s' "$2" | CLAUDE_PROJECT_DIR="$1" "$HOOK"
}

denies_main_session_code_edit() {
  local p; p="$(new_harness_project)"
  local out
  out="$(run_hook "$p" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$p/App/Foo.swift\"}}")" || fail "hook exited $?"
  [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision')" = "deny" ] || fail "not denied: $out"
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason' | grep -qF 'subagent-driven-development' \
    || fail "reason does not name subagent-driven-development"
}

allows_subagent_code_edit() {
  local p; p="$(new_harness_project)"
  local out
  out="$(run_hook "$p" "{\"tool_name\":\"Edit\",\"agent_id\":\"a1\",\"agent_type\":\"general-purpose\",\"tool_input\":{\"file_path\":\"$p/App/Foo.swift\"}}")" || fail "hook exited $?"
  [ -z "$out" ] || fail "unexpected output: $out"
}

allows_main_session_doc_edit() {
  local p; p="$(new_harness_project)"
  local out
  out="$(run_hook "$p" "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$p/docs/adr/0001-x.md\"}}")" || fail "hook exited $?"
  [ -z "$out" ] || fail "unexpected output: $out"
}

silent_without_harness() {
  local p; p="$(new_project)"
  local out
  out="$(run_hook "$p" "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$p/App/Foo.swift\"}}")" || fail "hook exited $?"
  [ -z "$out" ] || fail "unexpected output outside a harness project: $out"
}

run_case denies_main_session_code_edit
run_case allows_subagent_code_edit
run_case allows_main_session_doc_edit
run_case silent_without_harness
finish
