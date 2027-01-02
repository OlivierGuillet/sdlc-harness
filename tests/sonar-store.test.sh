#!/usr/bin/env bash
# Tests of scripts/store-coverage.sh of the iOS projects, alone and behind the real pre-push hook. The check script is
# a stand-in that writes a measure, and every remote is a bare repository under $TMP_ROOT.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/project/ios/scripts/{% if sonar != 'none' %}store-coverage.sh{% endif %}"
HOOK="$REPO/templates/githooks/pre-push"
GOES_ON='pre-push: the coverage was not stored, the push goes on'
MEASURE='{"version":1,"files":{"App/É t.swift":{"blob":"0123","lines":"1:1"}},"tests":[],"unplaced":0}'

# new_pair [settings]: sets P (an iOS project with the hook enabled), R (bare remote named origin) and the log of the
# check. The project chose Sonar, unless another file is given in place of its settings.
new_pair() {
  isolate_git
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM" MEASURE
  R="$(mktemp -d "$TMP_ROOT/remote.XXXXXX")/r.git"; git init -q --bare -b main "$R"
  P="$(new_project)"; git_repo "$P"; git -C "$P" remote add origin "$R"
  mkdir "$P/.githooks" "$P/scripts" "$P/App"
  cp "$HOOK" "$P/.githooks/pre-push"; chmod +x "$P/.githooks/pre-push"
  cp -p "$SCRIPT" "$P/scripts/store-coverage.sh" || fail "no script"
  # MEASURE is empty when the coverage could not be measured.
  cat > "$P/scripts/check.sh" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$CHECK_LOG"
mkdir -p .build
[ -z "$MEASURE" ] || printf '%s' "$MEASURE" > .build/coverage.json
exit "${CHECK_EXIT:-0}"
FAKE
  chmod +x "$P/scripts/check.sh"
  echo .build/ > "$P/.gitignore"; touch "$P/${1:-sonar-project.properties}"; echo "let a = 1" > "$P/App/É t.swift"
  commit_all "$P" files
  git -C "$P" config core.hooksPath .githooks
}
run_git() { STATUS=0; OUT="$(git -C "$P" "$@" 2>&1)" || STATUS=$?; }
push_branch() { run_git push origin main:feat/x; }
store() { STATUS=0; OUT="$(cd / && "$P/scripts/store-coverage.sh" "$@" 2>&1)" || STATUS=$?; } # from any directory
stored() { git -C "$R" for-each-ref --format='%(refname)' refs/harness; }
remote_hook() { # remote_hook <commands>: what the remote does for each reference, whose name is in $1
  printf '#!/usr/bin/env bash\n%s\n' "$1" > "$R/hooks/update"; chmod +x "$R/hooks/update"
}
assert_pushed() {
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(git -C "$R" rev-parse feat/x)" = "$(git -C "$P" rev-parse main)" ] || fail "the branch is not in the remote: $OUT"
}
assert_stored_once() {
  [ "$(stored | wc -l)" -eq 1 ] || fail "stored: $(stored), output: $OUT"
  [ "$(git -C "$R" show "$(stored):coverage.json")" = "$MEASURE" ] || fail "not the measure: $(git -C "$R" show "$(stored)")"
}
assert_named_after() { # assert_named_after <tree>
  case "$(stored)" in *"-$(git -C "$P" rev-parse "$1")") ;; *) fail "not the tree $1: $(stored)" ;; esac
}
assert_warned() { # assert_warned <reason>: the hook says that the push goes on, after one line with the reason
  printf '%s\n' "$OUT" | grep -qxF "$GOES_ON" || fail "no warning: $OUT"
  printf '%s\n' "$OUT" | grep '^store-coverage.sh: ' | grep -qF -e "$1" || fail "no reason with \"$1\": $OUT"
  [ "$(printf '%s\n' "$OUT" | grep -c '^store-coverage.sh: ')" = 1 ] || fail "several reasons: $OUT"
}
assert_goes_on() { # assert_goes_on <reason>: same, the branch is pushed, and nothing is stored
  assert_pushed
  assert_warned "$1"
  [ -z "$(stored)" ] || fail "stored: $(stored)"
}
date_of() { # date_of <seconds since 1970>: in the form of the references
  date -u -r "$1" +%Y%m%dT%H%M%SZ 2> /dev/null || date -u -d "@$1" +%Y%m%dT%H%M%SZ
}

REQ_sonar_5_1_stores_the_coverage_before_the_branch() {
  new_pair; export ORDER="$TMP_ROOT/order"; remote_hook 'echo "$1" >> "$ORDER"'
  local before after date
  before="$(date_of "$(date +%s)")"; push_branch; after="$(date_of "$(date +%s)")"
  assert_pushed; assert_stored_once; assert_named_after 'main^{tree}'
  [ "$(cat "$ORDER")" = "$(stored)
refs/heads/feat/x" ] || fail "order: $(cat "$ORDER")"
  [[ "$(stored)" =~ ^refs/harness/coverage/([0-9]{8}T[0-9]{6}Z)-[0-9a-f]+$ ]] || fail "name: $(stored)"
  date="${BASH_REMATCH[1]}"
  [[ ! "$date" < "$before" && ! "$date" > "$after" ]] || fail "$date is not in $before..$after"
  case "$OUT" in *store-coverage.sh* | *"$GOES_ON"*) fail "a word about a coverage that is stored: $OUT" ;; esac
}

# The ssh of the push is the one of its own -c setting. It answers for a remote that is on this machine.
REQ_sonar_5_1_keeps_the_git_configuration_of_the_push() {
  new_pair; export SSH_LOG="$TMP_ROOT/ssh.log"; mkdir "$TMP_ROOT/the bin"
  cat > "$TMP_ROOT/the bin/ssh" <<'FAKE'
#!/usr/bin/env bash
echo "prompt=${GIT_TERMINAL_PROMPT-unset} askpass=${GIT_ASKPASS-unset} $*" >> "$SSH_LOG"
[ "${3:-}" != -G ] || exit 0
for command in "$@"; do :; done
exec sh -c "$command"
FAKE
  chmod +x "$TMP_ROOT/the bin/ssh"
  run_git -c "core.sshCommand='$TMP_ROOT/the bin/ssh' -o User=jane" push "ssh://host$R" main:feat/x
  assert_pushed; assert_stored_once
  [ "$(wc -l < "$SSH_LOG")" -eq 3 ] || fail "not one call to push, one to list and one to store: $(cat "$SSH_LOG")"
  [ "$(grep -c '^prompt=0 askpass= -o User=jane -o BatchMode=yes ' "$SSH_LOG")" = 2 ] || fail "calls: $(cat "$SSH_LOG")"

  : > "$SSH_LOG"; export GIT_SSH="$TMP_ROOT/the bin/ssh"
  run_git push "ssh://host$R" main:feat/y
  # git first asks this ssh, with -G, which options it knows.
  [ "$STATUS" = 0 ] && [ "$(grep -v -e ' -G ' "$SSH_LOG" | grep -c '^prompt=0 askpass= -o BatchMode=yes ')" = 2 ] || fail "GIT_SSH: $(cat "$SSH_LOG") $OUT"
}

REQ_sonar_5_1_stores_from_a_linked_worktree() {
  new_pair; git -C "$P" worktree add -q -b feat/x "$P/../the linked tree"
  P="$P/../the linked tree"; echo "let b = 2" > "$P/App/b.swift"; commit_all "$P" two
  run_git push origin feat/x
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  assert_stored_once; assert_named_after 'feat/x^{tree}'
}

# A project can read from one repository and push to another.
REQ_sonar_5_1_stores_where_the_push_goes() {
  new_pair; git init -q --bare "$TMP_ROOT/read.git"
  git -C "$P" remote set-url origin "$TMP_ROOT/read.git"; git -C "$P" remote set-url --push origin "$R"
  old_references
  push_branch; assert_pushed
  ! git -C "$R" show-ref --verify -q "$OLD" || fail "still there: $OLD"
  [ -z "$(git -C "$TMP_ROOT/read.git" for-each-ref)" ] || fail "stored where nothing was pushed"
}

REQ_sonar_5_2_an_unreachable_remote_lets_the_push_go_on() {
  new_pair; mv "$R" "$R.away"
  local sha; sha="$(git -C "$P" rev-parse main)"; STATUS=0
  # The hook alone, because the push of the branch fails too.
  OUT="$(cd "$P" && printf 'refs/heads/main %s refs/heads/feat/x %s\n' "$sha" "${sha//?/0}" |
    .githooks/pre-push origin "$R" 2>&1)" || STATUS=$?
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  assert_warned "$R"
  store origin; [ "$STATUS" = 1 ] || fail "by hand: status $STATUS: $OUT"
}

REQ_sonar_5_2_a_refused_reference_lets_the_push_go_on() {
  new_pair; remote_hook 'case "$1" in refs/harness/*) echo "not here" >&2; exit 1 ;; esac'
  push_branch; assert_goes_on "hook declined"
}

REQ_sonar_5_2_a_missing_measure_lets_the_push_go_on() {
  new_pair; export MEASURE=""; push_branch; assert_goes_on "not measured"
}

REQ_sonar_5_2_a_slow_remote_lets_the_push_go_on() {
  new_pair; export STORE_COVERAGE_TIMEOUT=4 SLOW="$TMP_ROOT/slow"
  remote_hook 'case "$1" in refs/harness/*) echo "$$" > "$SLOW"; sleep 60 ;; esac'
  SECONDS=0; push_branch
  [ "$SECONDS" -lt 20 ] || fail "$SECONDS seconds"
  assert_goes_on "within 4 seconds"
  [ -s "$SLOW" ] || fail "the remote was not slow"
  ! kill -0 "$(cat "$SLOW")" 2> /dev/null || fail "what waited was not stopped"
}

# Another Mac stored a coverage of the same files in the same second.
REQ_sonar_5_2_an_existing_reference_lets_the_push_go_on() {
  new_pair; run_git push --no-verify origin main
  local now i tree sha; now="$(date +%s)"; tree="$(git -C "$P" rev-parse 'main^{tree}')"; sha="$(git -C "$R" rev-parse main)"
  for ((i = 0; i < 60; i++)); do echo "create refs/harness/coverage/$(date_of $((now + i)))-$tree $sha"; done |
    git -C "$R" update-ref --stdin || fail "no references"
  push_branch; assert_pushed; assert_warned rejected
  [ "$(git -C "$R" for-each-ref --format='%(objectname)' refs/harness | uniq)" = "$sha" ] || fail "a coverage was replaced"
}

REQ_sonar_5_2_two_pushes_at_the_same_time_go_on() {
  new_pair; git clone -q "$P" "$P 2"
  git -C "$P 2" remote set-url origin "$R"; git -C "$P 2" config core.hooksPath .githooks
  git -C "$P 2" push -q origin main:feat/y > "$TMP_ROOT/second" 2>&1 & local second=$!
  push_branch; assert_pushed
  wait "$second" || fail "the second push: $(cat "$TMP_ROOT/second")"
  git -C "$R" rev-parse -q --verify feat/y > /dev/null || fail "no second branch"
}

REQ_sonar_5_3_names_no_person() {
  new_pair; git -C "$P" config user.name Jane; git -C "$P" config user.email jane@example.com
  git -C "$P" config commit.gpgSign true; git -C "$P" config push.gpgSign true; git -C "$P" config gpg.program false
  (cd "$P" && scripts/check.sh fast)
  export GIT_AUTHOR_NAME=Jane GIT_COMMITTER_EMAIL=jane@example.com GIT_AUTHOR_DATE="2020-01-01 10:00 +0900" TZ=Asia/Tokyo
  store origin
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  assert_stored_once
  local commit identity='harness <harness@localhost> [0-9]+ [+]0000' pattern
  commit="$(git -C "$R" cat-file commit "$(stored)")"
  pattern="^tree [0-9a-f]+
author $identity
committer $identity

Coverage\$"
  [[ "$commit" =~ $pattern ]] || fail "commit: $commit"
  [ "$(git -C "$R" ls-tree -r --name-only "$(stored)")" = coverage.json ] || fail "files: $(git -C "$R" ls-tree -r "$(stored)")"
}

REQ_sonar_5_4_creates_no_branch_and_no_tag() {
  new_pair; git -C "$P" tag v1; push_branch
  assert_pushed; assert_stored_once
  [ "$(git -C "$R" for-each-ref --format='%(refname)' | grep -v '^refs/harness/coverage/')" = refs/heads/feat/x ] ||
    fail "references: $(git -C "$R" for-each-ref)"
  [ "$(cat "$CHECK_LOG")" = fast ] || fail "checks: $(cat "$CHECK_LOG")"
}

# Settings of git that make a push send more, or something else, than the references that it names.
REQ_sonar_5_4_sends_nothing_else() {
  new_pair; export OPTIONS="$TMP_ROOT/options"
  run_git push --no-verify origin main # git only follows the tags of commits that the remote has
  git -C "$P" -c user.name=t -c user.email=t@t tag -a -m one v1
  git -C "$P" config push.followTags true
  run_git push --no-follow-tags origin main:feat/x; assert_pushed; assert_stored_once
  [ -z "$(git -C "$R" tag)" ] || fail "tags: $(git -C "$R" tag)"
  git -C "$R" update-ref -d "$(stored)"

  git -C "$P" config push.recurseSubmodules only; git -C "$P" config push.pushOption merge_request.create
  git -C "$R" config receive.advertisePushOptions true
  printf '#!/usr/bin/env bash\necho "${GIT_PUSH_OPTION_COUNT:-0}" > "$OPTIONS"\n' > "$R/hooks/pre-receive"; chmod +x "$R/hooks/pre-receive"
  store; [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  assert_stored_once
  [ "$(cat "$OPTIONS")" = 0 ] || fail "the options of the pushes of the user are sent"
}

# When the project fetches the coverages, git also writes the one that it pushes, under the name that the project gives
# to them: its objects have to stay.
REQ_sonar_5_4_damages_no_repository_that_fetches_the_coverages() {
  local names kept problems log
  for names in 'refs/harness/*:refs/remotes/origin/harness/*' 'refs/*:refs/remotes/origin/*' \
    'refs/harness/coverage/*:refs/cov/*' 'refs/harness/*:refs/harness/*'; do
    new_pair; git -C "$P" config --add remote.origin.fetch "+$names"
    store; [ "$STATUS" = 0 ] || fail "$names: status $STATUS: $OUT"
    assert_stored_once
    kept="$(git -C "$P" for-each-ref --format='%(refname)' | grep -v '^refs/heads/')"
    [ -n "$kept" ] || fail "$names: no reference in the project, so this proves nothing"
    problems="$(git -C "$P" fsck --no-dangling --no-progress 2>&1)" && [ -z "$problems" ] || fail "$names: fsck: $problems"
    log="$(git -C "$P" log --all --format=%s 2>&1)" || fail "$names: log: $log"
    case "$log" in *Coverage*) ;; *) fail "$names: log: $log" ;; esac
  done
}

# The name holds the tree of the files that were measured, which HEAD does not have yet.
REQ_sonar_5_5_names_the_files_on_the_disk() {
  new_pair; local before head
  echo "let a = 2" > "$P/App/É t.swift"; git -C "$P" add -A; echo "let a = 3" > "$P/App/É t.swift"
  echo "let b = 1" > "$P/App/b.swift"; mv "$P/.githooks" "$P/hooks"
  before="$(git -C "$P" status --porcelain; git -C "$P" ls-files -s)"; head="$(git -C "$P" rev-parse HEAD)"
  store; [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(git -C "$P" status --porcelain; git -C "$P" ls-files -s)" = "$before" ] || fail "the index or the files have changed"
  [ "$(git -C "$P" rev-parse HEAD)" = "$head" ] || fail "HEAD has moved"
  ! git -C "$P" cat-file -e "$(git hash-object "$P/App/b.swift")" 2> /dev/null || fail "the files are in the repository"
  commit_all "$P" two; assert_named_after 'HEAD^{tree}'
}

REQ_sonar_5_6_stores_by_hand() {
  new_pair; store
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  assert_stored_once
  [ "$(cat "$CHECK_LOG")" = fast ] || fail "checks: $(cat "$CHECK_LOG")"
}

REQ_sonar_5_6_stores_nothing_by_hand_when_the_check_fails() {
  new_pair; export CHECK_EXIT=1; store
  [ "$STATUS" = 1 ] && [ -z "$(stored)" ] || fail "status $STATUS, stored: $(stored)"
  [ "$(printf '%s\n' "$OUT" | grep -c '^store-coverage.sh: .*scripts/check.sh fast')" = 1 ] || fail "message: $OUT"
}

REQ_sonar_5_6_stores_the_last_measure_in_a_given_remote() {
  new_pair; git -C "$P" remote rename origin other; (cd "$P" && scripts/check.sh fast); : > "$CHECK_LOG"
  store other; [ "$STATUS" = 0 ] || fail "a name: status $STATUS: $OUT"
  assert_stored_once
  git -C "$R" update-ref -d "$(stored)"
  store "$R"; [ "$STATUS" = 0 ] || fail "an address: status $STATUS: $OUT"
  assert_stored_once
  [ ! -s "$CHECK_LOG" ] || fail "checked again"
}

REQ_sonar_1_3_stores_nothing_by_hand_without_sonar() {
  new_pair other.properties; store
  [ "$STATUS" = 1 ] && [ -z "$(stored)" ] || fail "status $STATUS, stored: $(stored)"
  case "$OUT" in "store-coverage.sh: "*sonar-project.properties*) ;; *) fail "message: $OUT" ;; esac
  [ ! -e "$CHECK_LOG" ] || fail "checked for nothing"
}

old_references() { # creates in the remote what the next storage has to delete, OLD, and to keep, KEPT
  run_git push --no-verify "$R" main
  local now tree name; now="$(date +%s)"; tree="$(git -C "$P" rev-parse 'main^{tree}')"
  OLD="refs/harness/coverage/$(date_of $((now - 91 * 86400)))-$tree"
  KEPT="refs/harness/coverage/$(date_of $((now - 89 * 86400)))-$tree
refs/harness/coverage/20200101-$tree
refs/harness/coverage/20200101T000000Z
refs/harness/coverage/20200199T000000Z-$tree
refs/harness/coverage/old/20200101T000000Z-$tree
refs/harness/other/20200101T000000Z-$tree
refs/heads/refs/harness/coverage/20200101T000000Z-$tree"
  printf '%s\n' "$OLD" "$KEPT" | while IFS= read -r name; do git -C "$R" update-ref "$name" main; done
}
count_references() { git -C "$R" for-each-ref refs/harness refs/heads/refs | wc -l | tr -d ' '; }

REQ_sonar_5_7_deletes_the_old_coverages() {
  new_pair; old_references; local name
  push_branch; assert_pushed
  ! git -C "$R" show-ref --verify -q "$OLD" || fail "still there: $OLD"
  while IFS= read -r name; do git -C "$R" show-ref --verify -q "$name" || fail "deleted: $name"; done <<< "$KEPT"
  [ "$(count_references)" = 8 ] || fail "references: $(git -C "$R" for-each-ref)"
}

REQ_sonar_5_7_stores_when_the_old_ones_stay() {
  new_pair; old_references; remote_hook '[ -n "${3//0/}" ]' # the last argument is the new commit, or zeros
  store; [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  git -C "$R" show-ref --verify -q "$OLD" || fail "deleted: $OLD"
  [ "$(count_references)" = 9 ] || fail "not stored: $OUT"
  case "$OUT" in "store-coverage.sh: "*"90 days"*"hook declined"*) ;; *) fail "message: $OUT" ;; esac
}

run_case REQ_sonar_5_1_stores_the_coverage_before_the_branch
run_case REQ_sonar_5_1_keeps_the_git_configuration_of_the_push
run_case REQ_sonar_5_1_stores_from_a_linked_worktree
run_case REQ_sonar_5_1_stores_where_the_push_goes
run_case REQ_sonar_5_2_an_unreachable_remote_lets_the_push_go_on
run_case REQ_sonar_5_2_a_refused_reference_lets_the_push_go_on
run_case REQ_sonar_5_2_a_missing_measure_lets_the_push_go_on
run_case REQ_sonar_5_2_a_slow_remote_lets_the_push_go_on
run_case REQ_sonar_5_2_an_existing_reference_lets_the_push_go_on
run_case REQ_sonar_5_2_two_pushes_at_the_same_time_go_on
run_case REQ_sonar_5_3_names_no_person
run_case REQ_sonar_5_4_creates_no_branch_and_no_tag
run_case REQ_sonar_5_4_sends_nothing_else
run_case REQ_sonar_5_4_damages_no_repository_that_fetches_the_coverages
run_case REQ_sonar_5_5_names_the_files_on_the_disk
run_case REQ_sonar_5_6_stores_by_hand
run_case REQ_sonar_5_6_stores_nothing_by_hand_when_the_check_fails
run_case REQ_sonar_5_6_stores_the_last_measure_in_a_given_remote
run_case REQ_sonar_5_7_deletes_the_old_coverages
run_case REQ_sonar_5_7_stores_when_the_old_ones_stay
run_case REQ_sonar_1_3_stores_nothing_by_hand_without_sonar
finish
