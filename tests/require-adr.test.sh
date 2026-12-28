#!/usr/bin/env bash
# Tests for the require-adr Stop hook, alone and beside the fast check: Claude
# Code sets stop_hook_active whichever Stop hook blocked.
. "$(dirname "$0")/lib.sh"

SCRIPTS="$REPO/plugins/harness-sdlc/hooks/scripts"

run_stop() { # run_stop <hook> <project dir> <stop_hook_active>: sets OUT, fails on another status than 0
  OUT="$(jq -n --arg d "$2" --argjson a "$3" '{hook_event_name:"Stop",cwd:$d,stop_hook_active:$a}' \
    | CLAUDE_PROJECT_DIR="$2" "$SCRIPTS/$1.sh" 2>&1)" || fail "$1 exited $?: $OUT"
}

assert_blocks() { # assert_blocks <project dir> <stop_hook_active> <manifests> [context]
  run_stop require-adr "$1" "$2"
  printf '%s' "$OUT" | jq -e --arg m "($3)" '.decision == "block" and (.reason | contains($m))' >/dev/null \
    || fail "did not block for $3${4:+ ($4)}: $OUT"
}

assert_lets_go() { # assert_lets_go <project dir> <stop_hook_active> [context]
  run_stop require-adr "$1" "$2"
  [ -z "$OUT" ] || fail "did not let the turn end${3:+ ($3)}: $OUT"
}

repo_with_manifest() { # a harness repository with a committed package.json
  local p; p="$(new_harness_project)"; git_repo "$p"
  echo '{}' > "$p/package.json"; commit_all "$p" "add the manifest"
  printf '%s' "$p"
}

change_manifest() { echo ' ' >> "$1/package.json"; }
add_adr() { mkdir -p "$1/docs/adr"; echo '# ADR' > "$1/docs/adr/0001-x.md"; }

REQ_quality_hooks_3_2_adr_guard_blocks_once_per_turn() {
  isolate_git
  local p; p="$(repo_with_manifest)"
  assert_lets_go "$p" false "nothing changed"
  change_manifest "$p"
  assert_blocks "$p" false package.json
  assert_lets_go "$p" true "second stop"
  assert_lets_go "$p" true "third stop"
  assert_blocks "$p" false package.json "a later turn"
}

REQ_quality_hooks_3_2_adr_guard_holds_after_a_failed_fast_check() {
  isolate_git
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_manifest)"; fake_check "$p"
  assert_lets_go "$p" false "no manifest changed yet"
  CHECK_EXIT=1 run_stop check-fast "$p" false
  printf '%s' "$OUT" | jq -e '.decision == "block"' >/dev/null || fail "the fast check did not block: $OUT"
  change_manifest "$p"                          # the fix
  assert_blocks "$p" true package.json
  run_stop check-fast "$p" true; [ -z "$OUT" ] || fail "the fast check blocked again: $OUT"
  assert_lets_go "$p" true "after its own block"
}

REQ_quality_hooks_3_2_adr_guard_names_a_manifest_added_after_its_block() {
  isolate_git
  local p; p="$(repo_with_manifest)"; change_manifest "$p"
  assert_blocks "$p" false package.json
  echo x > "$p/Podfile"
  assert_blocks "$p" true "package.json, Podfile"
  assert_lets_go "$p" true
}

REQ_quality_hooks_3_2_adr_guard_accepts_an_added_adr() {
  isolate_git
  local p; p="$(repo_with_manifest)"; change_manifest "$p"
  assert_blocks "$p" false package.json
  add_adr "$p"
  assert_lets_go "$p" true "same turn"
  assert_lets_go "$p" false "later turn"
}

REQ_quality_hooks_3_2_adr_guard_forgets_the_block_of_an_earlier_turn() {
  isolate_git
  local p; p="$(repo_with_manifest)"; change_manifest "$p"
  assert_blocks "$p" false package.json; assert_lets_go "$p" true
  commit_all "$p" "change the manifest"
  assert_lets_go "$p" false "a later turn, nothing changed"
  change_manifest "$p"                          # after another hook blocked that turn
  assert_blocks "$p" true package.json
}

REQ_quality_hooks_3_2_adr_guard_keeps_its_record_out_of_git_status() {
  isolate_git
  local p before; p="$(repo_with_manifest)"; change_manifest "$p"
  before="$(git -C "$p" status --porcelain)"
  assert_blocks "$p" false package.json
  [ -f "$p/.git/harness/require-adr.state" ] || fail "no record in the git directory"
  [ "$(git -C "$p" status --porcelain)" = "$before" ] || fail "status changed: $(git -C "$p" status --porcelain)"
  add_adr "$p"; assert_lets_go "$p" false
  [ ! -e "$p/.git/harness/require-adr.state" ] || fail "the record stayed"
}

REQ_quality_hooks_3_2_adr_guard_never_loops_without_a_record() {
  isolate_git
  local p; p="$(repo_with_manifest)"; change_manifest "$p"
  touch "$p/.git/harness"                       # a file: nothing can be written below it
  assert_blocks "$p" false package.json
  assert_lets_go "$p" true
}

REQ_quality_hooks_3_2_adr_guard_is_silent_outside_a_git_repository() {
  isolate_git
  local p; p="$(new_harness_project)"; echo '{}' > "$p/package.json"
  assert_lets_go "$p" false; assert_lets_go "$p" true
}

run_case REQ_quality_hooks_3_2_adr_guard_blocks_once_per_turn
run_case REQ_quality_hooks_3_2_adr_guard_holds_after_a_failed_fast_check
run_case REQ_quality_hooks_3_2_adr_guard_names_a_manifest_added_after_its_block
run_case REQ_quality_hooks_3_2_adr_guard_accepts_an_added_adr
run_case REQ_quality_hooks_3_2_adr_guard_forgets_the_block_of_an_earlier_turn
run_case REQ_quality_hooks_3_2_adr_guard_keeps_its_record_out_of_git_status
run_case REQ_quality_hooks_3_2_adr_guard_never_loops_without_a_record
run_case REQ_quality_hooks_3_2_adr_guard_is_silent_outside_a_git_repository
finish
