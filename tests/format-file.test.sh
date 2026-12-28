#!/usr/bin/env bash
# Tests for the format-file PostToolUse hook (Write|Edit|MultiEdit matcher).
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/format-file.sh"

run_hook() { # run_hook <project dir> <file path>: sets OUT (stdout and stderr) and STATUS
  STATUS=0
  OUT="$(jq -n --arg f "$2" '{tool_name:"Edit",tool_input:{file_path:$f}}' \
    | CLAUDE_PROJECT_DIR="$1" "$HOOK" 2>&1)" || STATUS=$?
}

assert_nothing_happened() {
  [ "$STATUS" = 0 ] && [ -z "$OUT" ] && [ "$(calls)" = 0 ] \
    || fail "status $STATUS, output: $OUT, calls: $(calls)"
}

REQ_quality_hooks_2_1_runs_format_from_the_checkout_root() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"; mkdir -p "$p/src"; echo x > "$p/src/a b.kt"
  run_hook "$p" "$p/src/a b.kt"
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG")" = "format|src/a b.kt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG")"
}

REQ_quality_hooks_2_1_follows_a_symlinked_project_path() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"; echo x > "$p/a.kt"
  ln -s "$p" "$TMP_ROOT/link.$$"
  run_hook "$TMP_ROOT/link.$$" "$TMP_ROOT/link.$$/a.kt"
  [ "$(cat "$CHECK_LOG")" = "format|a.kt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_2_1_hooks_json_declares_the_format_hook() {
  jq -e '.hooks.PostToolUse[] | select(.matcher == "Write|Edit|MultiEdit") | .hooks[]
    | select(.command | endswith("/format-file.sh\"")) | .timeout == 120' \
    "$REPO/plugins/harness-sdlc/hooks/hooks.json" >/dev/null || fail "no format-file.sh entry with timeout 120"
}

REQ_quality_hooks_2_2_uses_the_worktree_of_the_file() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p w; p="$(new_harness_project)"; git_repo "$p"
  w="$p/.claude/worktrees/w1"; git -C "$p" worktree add -q "$w" -b w1
  fake_check "$w"; echo x > "$w/x.txt"          # the project root has no check script
  run_hook "$p" "$w/x.txt"
  [ "$(cat "$CHECK_LOG")" = "format|x.txt|$(real "$w")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

nested_check() { # nested_check <project>: a vendored repository with a check script of its own
  mkdir -p "$1/vendor/lib"; git_repo "$1/vendor/lib"; fake_check "$1/vendor/lib"; echo x > "$1/vendor/lib/a.txt"
}

REQ_quality_hooks_2_2_never_runs_the_script_of_a_nested_repository() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; git_repo "$p"; nested_check "$p"
  run_hook "$p" "$p/vendor/lib/a.txt"           # the project has no check script
  assert_nothing_happened
  fake_check "$p"; run_hook "$p" "$p/vendor/lib/a.txt"
  [ "$(cat "$CHECK_LOG")" = "format|vendor/lib/a.txt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_2_2_uses_the_project_root_outside_git() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"; nested_check "$p"
  run_hook "$p" "$p/vendor/lib/a.txt"
  [ "$(cat "$CHECK_LOG")" = "format|vendor/lib/a.txt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_2_3_is_silent_when_format_succeeds() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  [ "$STATUS" = 0 ] && [ -z "$OUT" ] || fail "status $STATUS, output: $OUT"
  [ "$(calls)" = 1 ] || fail "check script not called once: $(calls)"
}

REQ_quality_hooks_2_4_reports_a_failure_with_status_2() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  export CHECK_EXIT=3
  CHECK_OUTPUT="$(head -c 9000 /dev/zero | tr '\0' x)END-MARK"; export CHECK_OUTPUT
  local p; p="$(new_harness_project)"; fake_check "$p"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  [ "$STATUS" = 2 ] || fail "status $STATUS"
  printf '%s\n' "$OUT" | head -n 1 | grep -qF 'scripts/check.sh format a.kt failed (exit 3)' || fail "first line"
  printf '%s' "$OUT" | grep -q 'END-MARK$' || fail "end of the output is missing"
  [ "${#OUT}" -le 8200 ] || fail "output too long: ${#OUT}"
}

REQ_quality_hooks_2_4_keeps_a_short_output_whole() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  export CHECK_EXIT=1 CHECK_OUTPUT="short complaint"
  local p; p="$(new_harness_project)"; fake_check "$p"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  [ "$STATUS" = 2 ] || fail "status $STATUS"
  printf '%s' "$OUT" | grep -qF 'short complaint' || fail "short output lost: $OUT"
}

REQ_quality_hooks_2_5_does_nothing_without_the_marker() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_project)"; fake_check "$p"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  assert_nothing_happened
}

REQ_quality_hooks_2_5_does_nothing_without_a_check_script() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  assert_nothing_happened
}

REQ_quality_hooks_2_5_does_nothing_for_a_file_outside_the_project() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p q; p="$(new_harness_project)"; fake_check "$p"
  q="$(new_project)"; fake_check "$q"; echo x > "$q/a.kt"
  run_hook "$p" "$q/a.kt"
  assert_nothing_happened
}

REQ_quality_hooks_2_5_does_nothing_for_a_missing_file() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"
  run_hook "$p" "$p/missing.kt"
  assert_nothing_happened
}

REQ_quality_hooks_2_5_ignores_a_check_script_that_is_not_executable() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"; chmod -x "$p/scripts/check.sh"; echo x > "$p/a.kt"
  run_hook "$p" "$p/a.kt"
  assert_nothing_happened
}

run_case REQ_quality_hooks_2_1_runs_format_from_the_checkout_root
run_case REQ_quality_hooks_2_1_follows_a_symlinked_project_path
run_case REQ_quality_hooks_2_1_hooks_json_declares_the_format_hook
run_case REQ_quality_hooks_2_2_uses_the_worktree_of_the_file
run_case REQ_quality_hooks_2_2_never_runs_the_script_of_a_nested_repository
run_case REQ_quality_hooks_2_2_uses_the_project_root_outside_git
run_case REQ_quality_hooks_2_3_is_silent_when_format_succeeds
run_case REQ_quality_hooks_2_4_reports_a_failure_with_status_2
run_case REQ_quality_hooks_2_4_keeps_a_short_output_whole
run_case REQ_quality_hooks_2_5_does_nothing_without_the_marker
run_case REQ_quality_hooks_2_5_does_nothing_without_a_check_script
run_case REQ_quality_hooks_2_5_does_nothing_for_a_file_outside_the_project
run_case REQ_quality_hooks_2_5_does_nothing_for_a_missing_file
run_case REQ_quality_hooks_2_5_ignores_a_check_script_that_is_not_executable
finish
