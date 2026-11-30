#!/usr/bin/env bash
# Tests for the protect-main PreToolUse hook (Bash matcher).
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/protect-main.sh"

git_init() { # git_init <dir> <branch>: repo with one empty commit
  git init -q -b "$2" "$1"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
}

run_hook() { # run_hook <project dir> <cwd> <command>: prints the hook's stdout
  local json
  json="$(jq -n --arg c "$3" --arg d "$2" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}')"
  printf '%s' "$json" | CLAUDE_PROJECT_DIR="$1" "$HOOK"
}

assert_denied() { # assert_denied <output>
  [ "$(printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision')" = "deny" ] || fail "not denied: $1"
  printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecisionReason' | grep -qF 'feature branch' \
    || fail "reason does not mention a feature branch"
}

assert_silent() { [ -z "$1" ] || fail "unexpected output: $1"; }

denies_commit_on_main() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'git commit -m x')" || fail "hook exited $?"
  assert_denied "$out"
}

denies_commit_on_master() {
  local p out; p="$(new_harness_project)"; git_init "$p" master
  out="$(run_hook "$p" "$p" 'git commit -m x')" || fail "hook exited $?"
  assert_denied "$out"
}

allows_commit_on_feature_branch() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  git -C "$p" switch -q -c feat/x
  out="$(run_hook "$p" "$p" 'git commit -m x')" || fail "hook exited $?"
  assert_silent "$out"
}

denies_cd_then_commit_on_main() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$TMP_ROOT" "cd \"$p\" && git add -A && git commit -m x")" || fail "hook exited $?"
  assert_denied "$out"
}

allows_git_c_on_feature_branch() {
  local p o out; p="$(new_harness_project)"; git_init "$p" main
  o="$(new_project)"; git_init "$o" main; git -C "$o" switch -q -c feat/x
  out="$(run_hook "$p" "$p" "git -C \"$o\" commit -m x")" || fail "hook exited $?"
  assert_silent "$out"
}

denies_git_c_on_main() {
  local p o out; p="$(new_harness_project)"; git_init "$p" main
  o="$(new_project)"; git_init "$o" main
  git -C "$p" switch -q -c feat/x
  out="$(run_hook "$p" "$p" "git -C \"$o\" commit -m x")" || fail "hook exited $?"
  assert_denied "$out"
}

denies_heredoc_commit_message_on_main() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" "$(printf 'git add -A && git commit -m "$(cat <<'"'"'EOF'"'"'\nfix: it'"'"'s done\nEOF\n)"')")" || fail "hook exited $?"
  assert_denied "$out"
}

allows_heredoc_commit_message_on_feature_branch() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  git -C "$p" switch -q -c feat/x
  out="$(run_hook "$p" "$p" "$(printf 'git add -A && git commit -m "$(cat <<'"'"'EOF'"'"'\nfix: it'"'"'s done\nEOF\n)"')")" || fail "hook exited $?"
  assert_silent "$out"
}

denies_commit_message_with_semicolon_on_main() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'git commit -m "fix: handle a; b"')" || fail "hook exited $?"
  assert_denied "$out"
}

denies_multiline_commit_message_on_main() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" "$(printf 'git commit -m "multi\nline"')")" || fail "hook exited $?"
  assert_denied "$out"
}

ignores_git_commit_inside_a_string() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'echo "git commit on main"')" || fail "hook exited $?"
  assert_silent "$out"
}

allows_other_git_commands_on_main() {
  local p out c; p="$(new_harness_project)"; git_init "$p" main
  for c in 'git merge feat/x' 'git push'; do
    out="$(run_hook "$p" "$p" "$c")" || fail "hook exited $?"
    assert_silent "$out"
  done
}

allows_outside_a_git_repo() {
  local p out; p="$(new_harness_project)"
  out="$(run_hook "$p" "$p" 'git commit -m x')" || fail "hook exited $?"
  assert_silent "$out"
}

allows_unbalanced_quotes() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'git -c "a commit -m x')" || fail "hook exited $?"
  assert_silent "$out"
}

denies_switch_and_commit_in_one_command() {
  local p out; p="$(new_harness_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'git switch -c feat/x && git commit -m x')" || fail "hook exited $?"
  assert_denied "$out"
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason' | grep -qF 'separate command' \
    || fail "reason does not say separate command"
}

silent_without_harness() {
  local p out; p="$(new_project)"; git_init "$p" main
  out="$(run_hook "$p" "$p" 'git commit -m x')" || fail "hook exited $?"
  assert_silent "$out"
}

run_case denies_commit_on_main
run_case denies_commit_on_master
run_case allows_commit_on_feature_branch
run_case denies_cd_then_commit_on_main
run_case allows_git_c_on_feature_branch
run_case denies_git_c_on_main
run_case denies_heredoc_commit_message_on_main
run_case allows_heredoc_commit_message_on_feature_branch
run_case denies_commit_message_with_semicolon_on_main
run_case denies_multiline_commit_message_on_main
run_case denies_switch_and_commit_in_one_command
run_case ignores_git_commit_inside_a_string
run_case allows_other_git_commands_on_main
run_case allows_outside_a_git_repo
run_case allows_unbalanced_quotes
run_case silent_without_harness
finish
