#!/usr/bin/env bash
# Tests for the pre-push git hook template. Every push goes to a bare repository under $TMP_ROOT.
. "$(dirname "$0")/lib.sh"

SOURCE="$REPO/templates/githooks/pre-push"

new_pair() { # sets P (work repository with the hook enabled) and R (bare remote named origin)
  R="$(mktemp -d "$TMP_ROOT/remote.XXXXXX")/r.git"; git init -q --bare -b main "$R"; git -C "$R" config receive.denyDeleteCurrent ignore
  P="$(new_project)"; git_repo "$P"; git -C "$P" remote add origin "$R"
  mkdir "$P/.githooks"; cp "$SOURCE" "$P/.githooks/pre-push"; chmod +x "$P/.githooks/pre-push"
  git -C "$P" config core.hooksPath .githooks
}
push() { STATUS=0; OUT="$(git -C "$P" push "$@" 2>&1)" || STATUS=$?; }
remote_sha() { git -C "$R" rev-parse -q --verify "refs/heads/$1" 2>/dev/null || true; }
second_commit() { git -C "$P" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two; }
new_log() { export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"; }
assert_bypass_message() {
  printf '%s' "$OUT" | grep -qF 'git push --no-verify' || fail "no bypass hint: $OUT"
}
assert_refused_branch() { # assert_refused_branch <branch>
  [ "$STATUS" != 0 ] || fail "the push was accepted"
  printf '%s' "$OUT" | grep -qF "direct pushes to $1 are refused" || fail "message: $OUT"
  assert_bypass_message
}

REQ_quality_hooks_4_2_allows_the_push_that_creates_main() {
  new_pair; push origin main
  [ "$STATUS" = 0 ] && [ -n "$(remote_sha main)" ] || fail "status $STATUS: $OUT"
}

REQ_quality_hooks_4_1_refuses_an_update_of_main() {
  new_pair; push origin main; local before; before="$(remote_sha main)"
  second_commit; push origin main
  assert_refused_branch main
  [ "$(remote_sha main)" = "$before" ] || fail "main moved on the remote"
}

REQ_quality_hooks_4_1_refuses_an_update_of_master() {
  new_pair; git -C "$P" branch -m master; push origin master; local before; before="$(remote_sha master)"
  [ "$STATUS" = 0 ] && [ -n "$before" ] || fail "creation: status $STATUS: $OUT"
  second_commit; push origin master
  assert_refused_branch master
  [ "$(remote_sha master)" = "$before" ] || fail "master moved on the remote"
}

REQ_quality_hooks_4_1_refuses_a_deletion_of_main() {
  new_pair; push origin main; local before; before="$(remote_sha main)"
  push origin --delete main
  assert_refused_branch main
  [ "$(remote_sha main)" = "$before" ] || fail "main was deleted on the remote"
}

REQ_quality_hooks_4_1_no_verify_bypasses_the_hook() {
  new_pair; push origin main; second_commit; push --no-verify origin main
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(remote_sha main)" = "$(git -C "$P" rev-parse main)" ] || fail "main not updated"
}

REQ_quality_hooks_4_3_runs_the_fast_check_before_a_branch_push() {
  new_log; new_pair; fake_check "$P"; git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$P")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

# A check that passes says nothing, for a minute or more.
ANNOUNCEMENT='pre-push: running scripts/check.sh fast, which can take a while'
REQ_quality_hooks_4_3_says_that_the_check_runs() {
  new_log; export CHECK_OUTPUT="THE CHECK RUNS"
  new_pair; fake_check "$P"; git -C "$P" switch -q -c feat/x
  local sha; sha="$(git -C "$P" rev-parse HEAD)"
  printf 'refs/heads/feat/x %s refs/heads/feat/x %s\n' "$sha" "${sha//?/0}" |
    (cd "$P" && .githooks/pre-push origin "$R") > "$P/../stdout" 2> "$P/../stderr" || fail "status $?"
  [ "$(cat "$P/../stdout")" = "THE CHECK RUNS" ] || fail "standard output: $(cat "$P/../stdout")"
  [ "$(grep -cxF "$ANNOUNCEMENT" "$P/../stderr")" = 1 ] || fail "standard error: $(cat "$P/../stderr")"
  push origin feat/x
  [ "$(printf '%s\n' "$OUT" | grep -xF -e "$ANNOUNCEMENT" -e "THE CHECK RUNS")" = "$ANNOUNCEMENT
THE CHECK RUNS" ] || fail "order: $OUT"
}
assert_no_announcement() { case "$OUT" in *"running scripts/check.sh"*) fail "a check is announced: $OUT" ;; esac; }

REQ_quality_hooks_4_3_refuses_the_push_when_the_check_fails() {
  new_log; export CHECK_EXIT=1
  new_pair; fake_check "$P"; git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" != 0 ] || fail "the push was accepted"
  printf '%s' "$OUT" | grep -qF 'scripts/check.sh fast failed (exit 1)' || fail "message: $OUT"
  assert_bypass_message
  [ -z "$(remote_sha feat/x)" ] || fail "feat/x reached the remote"
}

REQ_quality_hooks_4_4_allows_a_branch_push_without_a_check_script() {
  new_log; new_pair; git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" = 0 ] && [ -n "$(remote_sha feat/x)" ] || fail "status $STATUS: $OUT"
  [ "$(calls)" = 0 ] || fail "ran $(calls) times"
  assert_no_announcement
}

REQ_quality_hooks_4_4_ignores_a_check_script_that_is_not_executable() {
  new_log; new_pair; fake_check "$P"; chmod -x "$P/scripts/check.sh"
  git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" = 0 ] && [ -n "$(remote_sha feat/x)" ] || fail "status $STATUS: $OUT"
  [ "$(calls)" = 0 ] || fail "ran $(calls) times"
  assert_no_announcement
}

REQ_quality_hooks_4_3_does_not_check_a_tag_only_push() {
  new_log; new_pair; fake_check "$P"; git -C "$P" tag v1; push origin v1
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(calls)" = 0 ] || fail "ran $(calls) times"
  assert_no_announcement
}

REQ_quality_hooks_4_3_does_not_check_a_branch_deletion() {
  new_log; new_pair; fake_check "$P"; git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" = 0 ] || fail "creation: status $STATUS: $OUT"
  : > "$CHECK_LOG"
  push origin --delete feat/x
  [ "$STATUS" = 0 ] && [ -z "$(remote_sha feat/x)" ] || fail "status $STATUS: $OUT"
  [ "$(calls)" = 0 ] || fail "ran $(calls) times"
  assert_no_announcement
}

REQ_quality_hooks_4_3_runs_the_check_without_the_git_variables() {
  new_log; new_pair
  local w; w="$TMP_ROOT/linked tree"
  git -C "$P" worktree add -q -b feat/y "$w"
  # core.hooksPath is relative: git runs hooks from the top of the worktree, so the hook must exist there
  mkdir "$w/.githooks"; cp "$SOURCE" "$w/.githooks/pre-push"; chmod +x "$w/.githooks/pre-push"
  mkdir "$w/scripts"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${GIT_DIR:-unset}" >> "$CHECK_LOG"\n' > "$w/scripts/check.sh"
  chmod +x "$w/scripts/check.sh"
  STATUS=0; OUT="$(git -C "$w" push origin feat/y 2>&1)" || STATUS=$?
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG" 2>/dev/null)" = "unset" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}

REQ_quality_hooks_4_1_refuses_before_running_the_check() {
  new_log; new_pair; push origin main; second_commit; fake_check "$P"
  git -C "$P" branch feat/x; push origin feat/x main
  assert_refused_branch main
  [ "$(calls)" = 0 ] || fail "ran $(calls) times"
  [ -z "$(remote_sha feat/x)" ] || fail "feat/x reached the remote"
}

# spy_tools: a fake gitleaks and a check script that write to CHECK_LOG when they run and the commits they receive
spy_tools() {
  new_log; new_pair; mkdir "$P/scripts" "$P/../bin"; export PATH="$P/../bin:$PATH" GITLEAKS_EXIT=0
  printf '#!/usr/bin/env bash\necho "check ${CHECK_PUSHED_COMMITS-absent}" >> "$CHECK_LOG"\n' > "$P/scripts/check.sh"
  printf '#!/usr/bin/env bash\necho "scan ${CHECK_PUSHED_COMMITS-absent}" >> "$CHECK_LOG"\nexit "$GITLEAKS_EXIT"\n' > "$P/../bin/gitleaks"
  chmod +x "$P/scripts/check.sh" "$P/../bin/gitleaks"
}

REQ_ios_template_7_1_scans_then_checks() {
  spy_tools; push origin main:feat/x
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cut -d ' ' -f 1 "$CHECK_LOG" | tr '\n' ' ')" = "scan check " ] || fail "order: $(cat "$CHECK_LOG")"
  : > "$CHECK_LOG"; second_commit; export GITLEAKS_EXIT=42; push origin main:feat/x
  [ "$STATUS" != 0 ] || fail "the push was accepted"
  [ "$(cat "$CHECK_LOG")" = "scan absent" ] || fail "calls after a finding: $(cat "$CHECK_LOG")"
}

REQ_ios_template_7_2_gives_the_pushed_commits() {
  spy_tools; local one two; one="$(git -C "$P" rev-parse HEAD)"; second_commit; two="$(git -C "$P" rev-parse HEAD)"
  push origin main:feat/x main:feat/y
  [ "$STATUS" = 0 ] && [ "$(tail -n 1 "$CHECK_LOG")" = "check $two" ] || fail "status $STATUS, log: $(cat "$CHECK_LOG")"
  git -C "$P" branch old "$one"; git -C "$P" tag v1 "$one"; push origin old:feat/z main:feat/t v1
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  case "$(tail -n 1 "$CHECK_LOG")" in "check $one $two" | "check $two $one") ;; *) fail "log: $(cat "$CHECK_LOG")" ;; esac
  ! grep '^scan ' "$CHECK_LOG" | grep -qvx 'scan absent' || fail "the scan receives the commits: $(cat "$CHECK_LOG")"
  (cd "$P" && ./scripts/check.sh fast); [ "$(tail -n 1 "$CHECK_LOG")" = "check absent" ] || fail "log: $(cat "$CHECK_LOG")"
}

GOES_ON='pre-push: the coverage was not stored, the push goes on'
fake_store() { # fake_store <checkout>: a store script that logs its argument and a setting of git
  cat > "$1/scripts/store-coverage.sh" <<'FAKE'
#!/usr/bin/env bash
echo "store|$*|$(git config harness.test)|$PWD" >> "$CHECK_LOG"
exit "${STORE_EXIT:-0}"
FAKE
  chmod +x "$1/scripts/store-coverage.sh"
}
new_sonar_pair() { new_log; new_pair; fake_check "$P"; fake_store "$P"; touch "$P/sonar-project.properties"; }

REQ_sonar_5_1_stores_after_the_check_with_the_git_environment() {
  new_sonar_pair
  STATUS=0; OUT="$(git -C "$P" -c harness.test=outer push origin main:feat/x 2>&1)" || STATUS=$?
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$P")
store|origin|outer|$(real "$P")" ] || fail "log: $(cat "$CHECK_LOG")"
  case "$OUT" in *"$GOES_ON"*) fail "a warning: $OUT" ;; esac
  push "$R" main:feat/y
  [ "$(tail -n 1 "$CHECK_LOG")" = "store|$R||$(real "$P")" ] || fail "an address: $(cat "$CHECK_LOG")"
}

REQ_sonar_5_2_a_failed_storage_lets_the_push_go_on() {
  new_sonar_pair; export STORE_EXIT=3; push origin main:feat/x
  [ "$STATUS" = 0 ] && [ -n "$(remote_sha feat/x)" ] || fail "status $STATUS: $OUT"
  [ "$(printf '%s\n' "$OUT" | grep -cxF "$GOES_ON")" = 1 ] || fail "message: $OUT"
}

REQ_sonar_5_1_stores_nothing_when_the_check_fails() {
  new_sonar_pair; export CHECK_EXIT=1; push origin main:feat/x
  [ "$STATUS" != 0 ] && [ "$(calls)" = 1 ] || fail "status $STATUS, log: $(cat "$CHECK_LOG")"
}

REQ_sonar_5_1_stores_nothing_for_a_tag() {
  new_sonar_pair; git -C "$P" tag v1; push origin v1
  [ "$STATUS" = 0 ] && [ "$(calls)" = 0 ] || fail "status $STATUS, log: $(cat "$CHECK_LOG")"
}

REQ_sonar_1_3_stores_nothing_without_the_script() {
  new_log; new_pair; fake_check "$P"; touch "$P/sonar-project.properties"; push origin main:feat/x
  [ "$STATUS" = 0 ] && [ "$(calls)" = 1 ] || fail "status $STATUS, log: $(cat "$CHECK_LOG")"
  case "$OUT" in *coverage*) fail "message: $OUT" ;; esac
}

REQ_sonar_1_3_stores_nothing_without_the_settings_of_sonar() {
  new_log; new_pair; fake_check "$P"; fake_store "$P"; push origin main:feat/x
  [ "$STATUS" = 0 ] && [ "$(calls)" = 1 ] || fail "status $STATUS, log: $(cat "$CHECK_LOG")"
}

run_case REQ_quality_hooks_4_2_allows_the_push_that_creates_main
run_case REQ_quality_hooks_4_1_refuses_an_update_of_main
run_case REQ_quality_hooks_4_1_refuses_an_update_of_master
run_case REQ_quality_hooks_4_1_refuses_a_deletion_of_main
run_case REQ_quality_hooks_4_1_no_verify_bypasses_the_hook
run_case REQ_quality_hooks_4_3_runs_the_fast_check_before_a_branch_push
run_case REQ_quality_hooks_4_3_says_that_the_check_runs
run_case REQ_quality_hooks_4_3_refuses_the_push_when_the_check_fails
run_case REQ_quality_hooks_4_4_allows_a_branch_push_without_a_check_script
run_case REQ_quality_hooks_4_4_ignores_a_check_script_that_is_not_executable
run_case REQ_quality_hooks_4_3_does_not_check_a_tag_only_push
run_case REQ_quality_hooks_4_3_does_not_check_a_branch_deletion
run_case REQ_quality_hooks_4_3_runs_the_check_without_the_git_variables
run_case REQ_quality_hooks_4_1_refuses_before_running_the_check
run_case REQ_ios_template_7_1_scans_then_checks
run_case REQ_ios_template_7_2_gives_the_pushed_commits
run_case REQ_sonar_5_1_stores_after_the_check_with_the_git_environment
run_case REQ_sonar_5_1_stores_nothing_when_the_check_fails
run_case REQ_sonar_5_1_stores_nothing_for_a_tag
run_case REQ_sonar_5_2_a_failed_storage_lets_the_push_go_on
run_case REQ_sonar_1_3_stores_nothing_without_the_script
run_case REQ_sonar_1_3_stores_nothing_without_the_settings_of_sonar
finish
