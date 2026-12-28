#!/usr/bin/env bash
# Tests for the check-fast Stop and SubagentStop hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/check-fast.sh"
ERR="$TMP_ROOT/stderr"

run_hook() { # run_hook <project dir> <cwd> [extra JSON object]: sets OUT (stdout) and STATUS, writes stderr to $ERR
  local extra="${3:-}"; [ -n "$extra" ] || extra='{}'
  STATUS=0
  OUT="$(jq -n --arg d "$2" --argjson x "$extra" '{hook_event_name:"Stop",cwd:$d,stop_hook_active:false} + $x' \
    | CLAUDE_PROJECT_DIR="$1" "$HOOK" 2>"$ERR")" || STATUS=$?
}

state_dir() { printf '%s/harness' "$(git -C "$1" rev-parse --absolute-git-dir)"; }

repo_with_check() { local p; p="$(new_harness_project)"; git_repo "$p"; fake_check "$p"; printf '%s' "$p"; }

assert_silent() { # the hook ended well and wrote nothing at all
  [ "$STATUS" = 0 ] && [ -z "$OUT" ] && [ ! -s "$ERR" ] || fail "status $STATUS, stdout: $OUT, stderr: $(cat "$ERR")"
}

assert_calls() { # assert_calls <n> [context]
  [ "$(calls)" = "$1" ] || fail "ran $(calls) times instead of $1${2:+ ($2)}"
}

assert_only_state_and_log() { # assert_only_state_and_log <checkout>: no temporary file left in the state directory
  local left; left="$(ls -A "$(state_dir "$1")" | LC_ALL=C sort | tr '\n' ' ')"
  [ "$left" = "check-fast.log check-fast.state " ] || fail "state directory holds: $left"
}

assert_pids_gone() { # assert_pids_gone: none of the processes listed in $CHECK_PID is alive
  local pid
  [ -s "$CHECK_PID" ] || fail "the check never started"
  while read -r pid; do ! kill -0 "$pid" 2>/dev/null || fail "process $pid is still running"; done < "$CHECK_PID"
}

wait_for_file() { # wait_for_file <file>: until it has content, 10 seconds at most
  local i=0
  while [ ! -s "$1" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
  [ -s "$1" ] || fail "nothing written to $1"
}

REQ_quality_hooks_3_1_runs_fast_when_the_content_changed() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"; run_hook "$p" "$p"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_3_1_works_before_the_first_commit() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; git init -q -b main "$p"; fake_check "$p"
  run_hook "$p" "$p"; assert_silent
  run_hook "$p" "$p"; assert_silent
  assert_calls 1
}

REQ_quality_hooks_3_1_runs_at_the_end_of_a_subagent() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  run_hook "$p" "$p" '{"hook_event_name":"SubagentStop","agent_id":"a1"}'
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_3_1_follows_a_symlinked_project_path() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p link; p="$(repo_with_check)"; link="$TMP_ROOT/link.$RANDOM$RANDOM"
  ln -s "$p" "$link"
  run_hook "$link" "$link"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_3_1_uses_the_project_root_when_cwd_is_unusable() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  run_hook "$p" "$p/removed"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "missing directory: $(cat "$CHECK_LOG" 2>&1)"
  echo x > "$p/a.txt"; run_hook "$p" ""
  assert_calls 2 "empty cwd"
}

REQ_quality_hooks_3_1_checks_each_project_of_a_shared_repository() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local m d; m="$(new_project)"; git_repo "$m"
  for d in "app a" "app b"; do mkdir "$m/$d"; touch "$m/$d/.harness"; fake_check "$m/$d"; done
  run_hook "$m/app a" "$m/app a"; assert_silent; assert_calls 1 "first project"
  CHECK_EXIT=1 run_hook "$m/app b" "$m/app b"; assert_calls 2 "same content in its sibling"
  printf '%s' "$OUT" | jq -e --arg l "$(state_dir "$m")/app b/check-fast.log" \
    '.decision == "block" and (.reason | endswith("Full log: " + $l))' >/dev/null || fail "output: $OUT"
  run_hook "$m/app a" "$m/app a"; run_hook "$m/app b" "$m/app b"; assert_calls 2 "nothing changed"
  [ -f "$(state_dir "$m")/app a/check-fast.state" ] || fail "no state for the first project"
}

REQ_quality_hooks_3_1_hooks_json_declares_the_fast_check() {
  local e
  for e in Stop SubagentStop; do
    jq -e --arg e "$e" '.hooks[$e][].hooks[] | select(.command | endswith("/check-fast.sh\"")) | .timeout == 600' \
      "$REPO/plugins/harness-sdlc/hooks/hooks.json" >/dev/null || fail "$e: no check-fast.sh entry with timeout 600"
  done
}

REQ_quality_hooks_3_2_blocks_with_the_end_of_the_output_and_the_log_path() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  CHECK_EXIT=1 CHECK_OUTPUT="$(printf 'x%.0s' $(seq 9000))END-MARK" run_hook "$p" "$p"
  [ "$STATUS" = 0 ] || fail "status $STATUS"
  printf '%s' "$OUT" | jq -e --arg l "$(state_dir "$p")/check-fast.log" '.decision == "block"
    and (.reason | contains("scripts/check.sh fast failed (exit 1)") and contains("END-MARK") and contains($l))
    and (.reason | length) <= 8600' >/dev/null || fail "unexpected output: ${OUT:0:300}"
  grep -q 'END-MARK' "$(state_dir "$p")/check-fast.log" || fail "the log does not hold the output"
  [ ! -s "$ERR" ] || fail "stderr: $(cat "$ERR")"
}

REQ_quality_hooks_3_2_words_the_reason_as_specified() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p want; p="$(repo_with_check)"
  CHECK_EXIT=7 CHECK_OUTPUT="a complaint" run_hook "$p" "$p"
  want="harness check: scripts/check.sh fast failed (exit 7). Fix the failures below (in the main session, dispatch a subagent for code changes), or tell the user why they cannot be fixed now.

a complaint

Full log: $(state_dir "$p")/check-fast.log"
  [ "$(printf '%s' "$OUT" | jq -r .reason)" = "$want" ] || fail "reason: $OUT"
}

REQ_quality_hooks_3_2_keeps_the_output_of_overlapping_runs_apart() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p slow quick; p="$(repo_with_check)"
  (CHECK_EXIT=1 CHECK_SLEEP=3 CHECK_OUTPUT="slow complaint" run_hook "$p" "$p"; printf '%s' "$OUT" > "$TMP_ROOT/slow") &
  wait_for_file "$CHECK_PID"
  CHECK_EXIT=1 CHECK_OUTPUT="quick complaint" run_hook "$p" "$p"; quick="$OUT"
  [ ! -e "$TMP_ROOT/slow" ] || fail "the runs did not overlap"
  wait; slow="$(cat "$TMP_ROOT/slow")"
  printf '%s' "$quick" | jq -e '.reason | contains("quick complaint") and (contains("slow") | not)' >/dev/null \
    || fail "quick run: $quick"
  printf '%s' "$slow" | jq -e '.reason | contains("slow complaint") and (contains("quick") | not)' >/dev/null \
    || fail "slow run: $slow"
  [ "$(cat "$(state_dir "$p")/check-fast.log")" = "slow complaint" ] || fail "the log is not the one of the last run"
  assert_only_state_and_log "$p"
}

REQ_quality_hooks_3_2_keeps_valid_json_with_special_characters() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  CHECK_EXIT=1 CHECK_OUTPUT=$'say "hi" \\ back\nline two\ttab' run_hook "$p" "$p"
  printf '%s' "$OUT" | jq -e '.reason | contains("say \"hi\" \\ back\nline two\ttab")' >/dev/null || fail "output: $OUT"
}

REQ_quality_hooks_3_2_reports_a_check_killed_by_a_signal() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  printf '#!/usr/bin/env bash\nkill -KILL "$$"\n' > "$p/scripts/check.sh"
  run_hook "$p" "$p"
  printf '%s' "$OUT" | jq -e '.decision == "block" and (.reason | contains("failed (exit 137)"))' >/dev/null || fail "output: $OUT"
  [ ! -s "$ERR" ] || fail "stderr: $(cat "$ERR")"
}

REQ_quality_hooks_3_3_is_silent_when_fast_passes() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  CHECK_OUTPUT="all good" run_hook "$p" "$p"
  assert_silent; assert_calls 1
}

REQ_quality_hooks_3_4_skips_content_already_checked() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  run_hook "$p" "$p"; run_hook "$p" "$p"
  assert_calls 1
}

REQ_quality_hooks_3_4_reports_a_failing_content_once() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  CHECK_EXIT=1 run_hook "$p" "$p"; CHECK_EXIT=1 run_hook "$p" "$p"
  [ "$(calls)" = 1 ] && [ -z "$OUT" ] || fail "ran $(calls) times, second output: $OUT"
}

REQ_quality_hooks_3_4_runs_again_after_a_change() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  run_hook "$p" "$p"
  echo x > "$p/a.txt"; run_hook "$p" "$p"
  assert_calls 2 "after a new file"
  commit_all "$p" "add a"; run_hook "$p" "$p"
  assert_calls 2 "a commit changes no content"
  rm "$p/a.txt"; run_hook "$p" "$p"
  assert_calls 3 "after a deletion"
}

# git compares file dates with the date of the index to notice an edit that
# keeps the size and falls in the same second: the private index keeps that date.
REQ_quality_hooks_3_4_notices_an_edit_in_the_second_of_the_commit() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  git -C "$p" config core.trustctime false
  echo aaaa > "$p/a.txt"; touch -t 202001010000 "$p/a.txt"
  commit_all "$p" "add a"; touch -t 202001010000 "$p/.git/index"
  run_hook "$p" "$p"
  echo bbbb > "$p/a.txt"; touch -t 202001010000 "$p/a.txt" "$p/.git/index"
  run_hook "$p" "$p"
  assert_calls 2
}

REQ_quality_hooks_3_4_ignores_files_that_git_ignores() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  echo 'build/' > "$p/.gitignore"; run_hook "$p" "$p"
  mkdir "$p/build"; echo x > "$p/build/out"; run_hook "$p" "$p"
  assert_calls 1
}

REQ_quality_hooks_3_4_ignores_changes_outside_the_project() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local m; m="$(new_project)"; git_repo "$m"; mkdir "$m/a"; touch "$m/a/.harness"; fake_check "$m/a"
  run_hook "$m/a" "$m/a"
  echo x > "$m/README"; run_hook "$m/a" "$m/a"; assert_calls 1 "change next to the project"
  echo x > "$m/a/a.txt"; run_hook "$m/a" "$m/a"; assert_calls 2 "change in the project"
}

REQ_quality_hooks_3_4_ignores_worktrees_inside_the_project() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p w ignored n=0
  # The worktree directories are left out whether git ignores them or not.
  for ignored in '' '.claude/' $'.claude/worktrees/\n.worktrees/' '.claude/worktrees/*'; do
    p="$(repo_with_check)"
    [ -z "$ignored" ] || printf '%s\n' "$ignored" > "$p/.gitignore"
    run_hook "$p" "$p"; n=$((n + 1))
    for w in .claude/worktrees/w1 .worktrees/w2; do
      git -C "$p" worktree add -q "$p/$w" -b "$(basename "$w")"
      run_hook "$p" "$p"; assert_calls "$n" "ignored: '$ignored', new worktree $w"
      echo x > "$p/$w/a.txt"; commit_all "$p/$w" "add a"
      run_hook "$p" "$p"; assert_calls "$n" "ignored: '$ignored', commit in $w"
    done
    echo x > "$p/a.txt"
    run_hook "$p" "$p"; n=$((n + 1)); assert_calls "$n" "ignored: '$ignored', change in the project"
  done
}

REQ_quality_hooks_3_5_leaves_the_index_alone() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p before; p="$(repo_with_check)"
  echo a > "$p/a.txt"; echo b > "$p/b.txt"; git -C "$p" add a.txt
  before="$(git -C "$p" status --porcelain)"
  run_hook "$p" "$p"; assert_calls 1
  [ "$(git -C "$p" status --porcelain)" = "$before" ] || fail "status changed: $(git -C "$p" status --porcelain)"
}

REQ_quality_hooks_3_5_keeps_state_and_log_out_of_git_status() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p before; p="$(repo_with_check)"
  before="$(git -C "$p" status --porcelain)"
  run_hook "$p" "$p"
  [ "$(git -C "$p" status --porcelain)" = "$before" ] || fail "status changed: $(git -C "$p" status --porcelain)"
  assert_only_state_and_log "$p"
}

assert_stores_nothing() { # assert_stores_nothing <project> <checkout>: a run leaves the object database as it was
  local before; echo "a secret" > "$2/new.txt"
  before="$(git -C "$2" count-objects -v)"
  run_hook "$1" "$2"; assert_silent; assert_calls 1
  [ "$(git -C "$2" count-objects -v)" = "$before" ] || fail "was: $before, is now: $(git -C "$2" count-objects -v)"
  assert_only_state_and_log "$2"
  run_hook "$1" "$2"; assert_calls 1 "nothing changed"
}

REQ_quality_hooks_3_5_stores_no_object_in_the_repository() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"; commit_all "$p" "add the check"
  assert_stores_nothing "$p" "$p"
}

REQ_quality_hooks_3_5_stores_no_object_from_a_worktree() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p w; p="$(repo_with_check)"; commit_all "$p" "add the check"
  w="$p/.claude/worktrees/w1"; git -C "$p" worktree add -q "$w" -b w1
  assert_stores_nothing "$p" "$w"
}

# The objects directory goes through a variable that separates paths with ":".
REQ_quality_hooks_3_5_reads_a_repository_with_special_characters_in_its_path() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_project)/a:b \"c\" \\d"; mkdir "$p"; touch "$p/.harness"; git_repo "$p"; fake_check "$p"
  commit_all "$p" "add the check"
  assert_stores_nothing "$p" "$p"
}

REQ_quality_hooks_3_5_keeps_the_object_directories_of_the_environment() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p other; p="$(repo_with_check)"; commit_all "$p" "add the check"
  other="$TMP_ROOT/objects.$RANDOM$RANDOM"; mv "$p/.git/objects" "$other"; mkdir "$p/.git/objects"
  export GIT_ALTERNATE_OBJECT_DIRECTORIES="$other"
  assert_stores_nothing "$p" "$p"
}

REQ_quality_hooks_3_5_survives_the_leftovers_of_a_killed_run() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p bin; p="$(repo_with_check)"; bin="$TMP_ROOT/bin.$RANDOM$RANDOM"; mkdir "$bin"
  # A git that kills the hook while its private index exists, and leaves a lock on it.
  cat > "$bin/git" <<'SHIM'
#!/usr/bin/env bash
case " $* " in
  *" write-tree "*) : > "$GIT_INDEX_FILE.lock"; kill -KILL "$(ps -o ppid= -p "$PPID" | tr -d ' ')" "$PPID" ;;
  *) PATH="${PATH#*:}" exec git "$@" ;;
esac
SHIM
  chmod +x "$bin/git"
  PATH="$bin:$PATH" run_hook "$p" "$p"
  [ "$STATUS" = 137 ] || fail "the hook was not killed: status $STATUS"
  [ -n "$(find "$(state_dir "$p")" -name '*.lock')" ] || fail "the killed run left no lock"
  run_hook "$p" "$p"; assert_silent
  run_hook "$p" "$p"; assert_calls 1
  find "$(state_dir "$p")" -name 'check-fast.tmp.*' -exec touch -t 202001010000 {} +
  echo x > "$p/a.txt"; run_hook "$p" "$p"; assert_calls 2
  assert_only_state_and_log "$p"                # old leftovers are removed
}

REQ_quality_hooks_3_6_checks_the_worktree_of_the_session() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p w; p="$(new_harness_project)"; git_repo "$p"
  w="$p/.claude/worktrees/w1"; git -C "$p" worktree add -q "$w" -b w1
  fake_check "$w"; mkdir "$w/sub"               # the project root has no check script
  run_hook "$p" "$w/sub"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$w")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
  [ -f "$(state_dir "$w")/check-fast.state" ] || fail "no state in the git directory of the worktree"
}

REQ_quality_hooks_3_6_never_checks_a_nested_repository() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; git_repo "$p"
  mkdir -p "$p/vendor/lib"; git_repo "$p/vendor/lib"; fake_check "$p/vendor/lib"
  run_hook "$p" "$p/vendor/lib"; assert_silent; assert_calls 0 "the project has no check script"
  fake_check "$p"; run_hook "$p" "$p/vendor/lib"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_3_6_finds_the_worktree_from_a_project_in_a_subdirectory() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local m w; m="$(new_project)"; git_repo "$m"; mkdir "$m/app"; touch "$m/app/.harness"
  w="$m/app/.worktrees/w1"; git -C "$m" worktree add -q "$w" -b w1; fake_check "$w"
  run_hook "$m/app" "$w"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$w")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_3_7_runs_every_turn_outside_git() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; fake_check "$p"
  run_hook "$p" "$p"; assert_silent
  run_hook "$p" "$p"; assert_silent
  assert_calls 2
}

REQ_quality_hooks_3_7_does_not_block_twice_in_a_row_outside_git() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p log; p="$(new_harness_project)"; fake_check "$p"
  export TMPDIR="$TMP_ROOT/tmp.$RANDOM$RANDOM"; mkdir "$TMPDIR"
  CHECK_EXIT=1 CHECK_OUTPUT="a complaint" run_hook "$p" "$p"
  printf '%s' "$OUT" | jq -e '.decision == "block"' >/dev/null || fail "first output: $OUT"
  log="$(printf '%s' "$OUT" | jq -r .reason | sed -n 's/^Full log: //p')"
  grep -q 'a complaint' "$log" || fail "the log does not hold the output: $log"
  CHECK_EXIT=1 run_hook "$p" "$p" '{"stop_hook_active":true}'
  assert_silent; assert_calls 1
}

REQ_quality_hooks_3_7_runs_every_turn_when_the_content_cannot_be_read() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  git -C "$p" config add.ignoreErrors true
  git init -q "$p/nested"                       # git add refuses a nested repository without a commit
  run_hook "$p" "$p"; assert_silent
  run_hook "$p" "$p"; assert_silent
  assert_calls 2
}

REQ_quality_hooks_3_7_runs_every_turn_when_git_ignores_the_project() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local m; m="$(new_project)"; git_repo "$m"; mkdir "$m/a"; touch "$m/a/.harness"; fake_check "$m/a"
  echo 'a/' > "$m/.gitignore"
  run_hook "$m/a" "$m/a"; assert_silent
  run_hook "$m/a" "$m/a"; assert_silent
  assert_calls 2
}

REQ_quality_hooks_3_8_does_nothing_without_the_marker() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"; rm "$p/.harness"
  run_hook "$p" "$p"; assert_silent; assert_calls 0
}

REQ_quality_hooks_3_8_does_nothing_without_a_check_script() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(new_harness_project)"; git_repo "$p"
  run_hook "$p" "$p"; assert_silent
  [ ! -e "$(state_dir "$p")" ] || fail "state written"
}

REQ_quality_hooks_3_8_ignores_a_check_script_that_is_not_executable() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"; chmod -x "$p/scripts/check.sh"
  run_hook "$p" "$p"; assert_silent; assert_calls 0
}

REQ_quality_hooks_3_9_stops_a_check_that_runs_too_long() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p want; p="$(repo_with_check)"
  SECONDS=0
  HARNESS_CHECK_FAST_TIMEOUT=2 CHECK_SLEEP=60 run_hook "$p" "$p"
  [ "$SECONDS" -lt 20 ] || fail "took ${SECONDS}s"
  want="harness check: scripts/check.sh fast was stopped after 2 seconds and did not finish. Log: $(state_dir "$p")/check-fast.log"
  printf '%s' "$OUT" | jq -e --arg w "$want" '. == {systemMessage: $w}' >/dev/null || fail "unexpected output: $OUT"
  [ "$STATUS" = 0 ] && [ ! -s "$ERR" ] || fail "status $STATUS, stderr: $(cat "$ERR")"
  assert_pids_gone; assert_only_state_and_log "$p"
  run_hook "$p" "$p"; assert_calls 1 "the content was not recorded as checked"
}

REQ_quality_hooks_3_9_kills_a_check_that_ignores_the_stop_signal() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p; p="$(repo_with_check)"
  printf '#!/usr/bin/env bash\ntrap "" TERM\necho "$$" > "$CHECK_PID"\nwhile :; do sleep 1; done\n' > "$p/scripts/check.sh"
  SECONDS=0
  HARNESS_CHECK_FAST_TIMEOUT=1 run_hook "$p" "$p"
  [ "$SECONDS" -lt 20 ] || fail "took ${SECONDS}s"
  printf '%s' "$OUT" | jq -e 'has("systemMessage")' >/dev/null || fail "unexpected output: $OUT"
  [ ! -s "$ERR" ] || fail "stderr: $(cat "$ERR")"
  assert_pids_gone
}

REQ_quality_hooks_3_9_leaves_no_timer_behind_a_quick_check() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  local p limit; p="$(repo_with_check)"; limit="54$$"
  SECONDS=0
  HARNESS_CHECK_FAST_TIMEOUT="$limit" run_hook "$p" "$p"
  [ "$SECONDS" -lt 10 ] || fail "took ${SECONDS}s"
  assert_silent; assert_calls 1
  ! pgrep -f "sleep $limit" >/dev/null || fail "the timer is still running"
}

REQ_quality_hooks_3_9_keeps_the_limit_when_the_hook_is_killed() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p hook pid i=0; p="$(repo_with_check)"
  jq -n --arg d "$p" '{hook_event_name:"Stop",cwd:$d}' > "$TMP_ROOT/input"
  HARNESS_CHECK_FAST_TIMEOUT=3 CHECK_SLEEP=60 CLAUDE_PROJECT_DIR="$p" "$HOOK" < "$TMP_ROOT/input" >/dev/null 2>&1 &
  hook=$!
  wait_for_file "$CHECK_PID"
  kill -KILL "$hook"; wait "$hook" 2>/dev/null
  pid="$(head -n 1 "$CHECK_PID")"
  kill -0 "$pid" 2>/dev/null || fail "the check ended with the hook"
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
  sleep 0.2
  (assert_pids_gone) || { while read -r pid; do kill -KILL "$pid" 2>/dev/null; done < "$CHECK_PID"; exit 1; }
}

REQ_quality_hooks_3_9_leaves_alone_what_a_finished_check_started() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p pid alive=1; p="$(repo_with_check)"
  printf '#!/usr/bin/env bash\nsleep 60 &\necho "$!" > "$CHECK_PID"\n' > "$p/scripts/check.sh"
  run_hook "$p" "$p"
  pid="$(cat "$CHECK_PID")"
  kill "$pid" 2>/dev/null || alive=0            # by its PID; fails when it is already gone
  assert_silent
  [ "$alive" = 1 ] || fail "the background process of the check was stopped"
}

REQ_quality_hooks_3_9_uses_the_default_limit_for_an_invalid_value() {
  export SEEN="$TMP_ROOT/seen.$RANDOM$RANDOM"
  local p v want; p="$(new_harness_project)"; mkdir "$p/scripts"   # outside git: runs every time
  # This check prints the command of the timer: a grandchild of the hook, its own parent.
  cat > "$p/scripts/check.sh" <<'CHECK'
#!/usr/bin/env bash
i=0
while [ ! -s "$SEEN" ] && [ "$i" -lt 50 ]; do
  ps -A -o pid=,ppid=,args= | awk -v hook="$PPID" '
    { parent[$1] = $2; args[$1] = $3 " " $4 }
    END { for (p in args) if (parent[parent[p]] == hook && args[p] ~ /^sleep /) print args[p] }' > "$SEEN"
  i=$((i + 1))
done
CHECK
  chmod +x "$p/scripts/check.sh"
  for v in abc 0 -5 1.5 '3 4' 10m '' 77; do
    : > "$SEEN"; want=540; [ "$v" != 77 ] || want=77
    HARNESS_CHECK_FAST_TIMEOUT="$v" run_hook "$p" "$p"
    [ "$(cat "$SEEN")" = "sleep $want" ] || fail "limit '$v': timer is '$(cat "$SEEN")'"
    assert_silent
  done
}

REQ_quality_hooks_3_9_stops_the_check_when_the_hook_is_interrupted() {
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" CHECK_PID="$TMP_ROOT/pid.$RANDOM$RANDOM"
  local p hook; p="$(repo_with_check)"
  jq -n --arg d "$p" '{hook_event_name:"Stop",cwd:$d}' > "$TMP_ROOT/input"
  CHECK_SLEEP=60 CLAUDE_PROJECT_DIR="$p" "$HOOK" < "$TMP_ROOT/input" >/dev/null 2>&1 &
  hook=$!
  wait_for_file "$CHECK_PID"
  kill -TERM "$hook"; wait "$hook" 2>/dev/null
  assert_pids_gone
  [ -z "$(ls -A "$(state_dir "$p")")" ] || fail "left behind: $(ls -A "$(state_dir "$p")")"
  run_hook "$p" "$p"; assert_calls 2 "an interrupted check does not count"
}

run_case REQ_quality_hooks_3_1_runs_fast_when_the_content_changed
run_case REQ_quality_hooks_3_1_works_before_the_first_commit
run_case REQ_quality_hooks_3_1_runs_at_the_end_of_a_subagent
run_case REQ_quality_hooks_3_1_follows_a_symlinked_project_path
run_case REQ_quality_hooks_3_1_uses_the_project_root_when_cwd_is_unusable
run_case REQ_quality_hooks_3_1_checks_each_project_of_a_shared_repository
run_case REQ_quality_hooks_3_1_hooks_json_declares_the_fast_check
run_case REQ_quality_hooks_3_2_blocks_with_the_end_of_the_output_and_the_log_path
run_case REQ_quality_hooks_3_2_words_the_reason_as_specified
run_case REQ_quality_hooks_3_2_keeps_the_output_of_overlapping_runs_apart
run_case REQ_quality_hooks_3_2_keeps_valid_json_with_special_characters
run_case REQ_quality_hooks_3_2_reports_a_check_killed_by_a_signal
run_case REQ_quality_hooks_3_3_is_silent_when_fast_passes
run_case REQ_quality_hooks_3_4_skips_content_already_checked
run_case REQ_quality_hooks_3_4_reports_a_failing_content_once
run_case REQ_quality_hooks_3_4_runs_again_after_a_change
run_case REQ_quality_hooks_3_4_notices_an_edit_in_the_second_of_the_commit
run_case REQ_quality_hooks_3_4_ignores_files_that_git_ignores
run_case REQ_quality_hooks_3_4_ignores_changes_outside_the_project
run_case REQ_quality_hooks_3_4_ignores_worktrees_inside_the_project
run_case REQ_quality_hooks_3_5_leaves_the_index_alone
run_case REQ_quality_hooks_3_5_keeps_state_and_log_out_of_git_status
run_case REQ_quality_hooks_3_5_stores_no_object_in_the_repository
run_case REQ_quality_hooks_3_5_stores_no_object_from_a_worktree
run_case REQ_quality_hooks_3_5_reads_a_repository_with_special_characters_in_its_path
run_case REQ_quality_hooks_3_5_keeps_the_object_directories_of_the_environment
run_case REQ_quality_hooks_3_5_survives_the_leftovers_of_a_killed_run
run_case REQ_quality_hooks_3_6_checks_the_worktree_of_the_session
run_case REQ_quality_hooks_3_6_never_checks_a_nested_repository
run_case REQ_quality_hooks_3_6_finds_the_worktree_from_a_project_in_a_subdirectory
run_case REQ_quality_hooks_3_7_runs_every_turn_outside_git
run_case REQ_quality_hooks_3_7_does_not_block_twice_in_a_row_outside_git
run_case REQ_quality_hooks_3_7_runs_every_turn_when_the_content_cannot_be_read
run_case REQ_quality_hooks_3_7_runs_every_turn_when_git_ignores_the_project
run_case REQ_quality_hooks_3_8_does_nothing_without_the_marker
run_case REQ_quality_hooks_3_8_does_nothing_without_a_check_script
run_case REQ_quality_hooks_3_8_ignores_a_check_script_that_is_not_executable
run_case REQ_quality_hooks_3_9_stops_a_check_that_runs_too_long
run_case REQ_quality_hooks_3_9_kills_a_check_that_ignores_the_stop_signal
run_case REQ_quality_hooks_3_9_leaves_no_timer_behind_a_quick_check
run_case REQ_quality_hooks_3_9_keeps_the_limit_when_the_hook_is_killed
run_case REQ_quality_hooks_3_9_leaves_alone_what_a_finished_check_started
run_case REQ_quality_hooks_3_9_uses_the_default_limit_for_an_invalid_value
run_case REQ_quality_hooks_3_9_stops_the_check_when_the_hook_is_interrupted
finish
