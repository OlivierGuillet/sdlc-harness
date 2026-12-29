#!/usr/bin/env bash
# Tests for the secret scan of the pre-push git hook template. Every push goes to a bare
# repository under $TMP_ROOT. Most cases use a fake gitleaks; those that need the real one are
# skipped when it is not installed.
. "$(dirname "$0")/lib.sh"

SOURCE="$REPO/templates/githooks/pre-push"
# Assembled here, so that this file holds no string that looks like a secret. It never was one.
SECRET="$(printf '%s%s%s' gh p_q8Zr3LmX7cVb2NtY5w Kd9PsF4hJa6GeU1oTi)"

new_pair() { # sets P (work repository with the hook and a check script), R (bare remote named origin) and the log
  isolate_git
  export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"
  R="$(mktemp -d "$TMP_ROOT/remote.XXXXXX")/r.git"; git init -q --bare -b main "$R"
  P="$(new_project)"; git_repo "$P"; git -C "$P" remote add origin "$R"
  mkdir "$P/.githooks"; cp "$SOURCE" "$P/.githooks/pre-push"; chmod +x "$P/.githooks/pre-push"
  git -C "$P" config core.hooksPath .githooks
  fake_check "$P"
}
fake_gitleaks() { # puts first on the PATH a gitleaks that logs its calls in the log of the check script
  local bin="$TMP_ROOT/fake bin"
  mkdir -p "$bin"
  cat > "$bin/gitleaks" <<'FAKE'
#!/usr/bin/env bash
{ printf 'gitleaks'; printf '|%s' "$@"; printf '|GIT_DIR=%s\n' "${GIT_DIR:-unset}"; } >> "$CHECK_LOG"
[ -z "${GITLEAKS_OUTPUT:-}" ] || printf '%s\n' "$GITLEAKS_OUTPUT"
[ -z "${GITLEAKS_ERROR:-}" ] || printf '%s\n' "$GITLEAKS_ERROR" >&2
exit "${GITLEAKS_EXIT:-0}"
FAKE
  chmod +x "$bin/gitleaks"
  PATH="$bin:$PATH"
}
without_gitleaks() { # takes the directories that hold a gitleaks out of the PATH
  local dir path='' IFS=:
  for dir in $PATH; do [ -x "$dir/gitleaks" ] || path="$path${path:+:}$dir"; done
  PATH="$path"
}
push() { STATUS=0; OUT="$(git -C "$P" push "$@" 2>&1)" || STATUS=$?; }
sha() { git -C "$P" rev-parse "$1"; }
new_branch() { # new_branch <name>: a branch from main with one commit of its own
  git -C "$P" switch -q -c "$1" main
  git -C "$P" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$1"
}
commit_secret() { # commits the secret in "my config.txt", then removes it; sets LEAK to the first commit
  printf 'token = "%s"\n' "$SECRET" > "$P/my config.txt"; commit_all "$P" one; LEAK="$(sha HEAD)"
  git -C "$P" rm -q "my config.txt"; commit_all "$P" two
}
logged() { [ -f "$CHECK_LOG" ] || : > "$CHECK_LOG"; grep -c "^$1|" "$CHECK_LOG" || true; }
scans() { logged gitleaks; }
checks() { logged fast; }
output_has() { printf '%s' "$OUT" | grep -qF -e "$1" || fail "no '$1' in: $OUT"; }
assert_accepted() { [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"; }
assert_refused() { # the push stopped before the check script
  [ "$STATUS" != 0 ] || fail "the push was accepted: $OUT"
  [ -z "$(git -C "$R" branch --list)" ] || fail "a branch reached the remote"
  output_has 'git push --no-verify'
  [ "$(checks)" = 0 ] || fail "the check script ran"
}
assert_secret_hidden() {
  case "$OUT" in *"$SECRET"*) fail "the secret is in the output" ;; esac
}

REQ_android_template_7_1_scans_the_commits_the_remote_does_not_have() {
  fake_gitleaks; new_pair; push origin main; assert_accepted; : > "$CHECK_LOG"
  new_branch feat/x; new_branch feat/y; push origin feat/x feat/y
  assert_accepted
  [ "$(scans)" = 2 ] || fail "log: $(cat "$CHECK_LOG")"
  local branch line
  for branch in feat/x feat/y; do
    line="$(grep -F "|--log-opts=--no-textconv --text --diff-merges=remerge $(sha $branch) --not --remotes=origin|" "$CHECK_LOG")" || fail "$branch: $(cat "$CHECK_LOG")"
    case "$line" in *'|--redact|'*) ;; *) fail "not redacted: $line" ;; esac
    case "$line" in *'|--exit-code|42|'*) ;; *) fail "exit code: $line" ;; esac
    case "$line" in *"|$(real "$P")|GIT_DIR=unset") ;; *) fail "repository: $line" ;; esac
  done
  [ "$(checks)" = 1 ] && [ "$(tail -n 1 "$CHECK_LOG")" = "fast||$(real "$P")" ] || fail "order: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_1_scans_a_commit_pushed_twice_once() {
  fake_gitleaks; new_pair; push origin main:feat/x main:feat/y
  assert_accepted
  [ "$(scans)" = 1 ] || fail "log: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_1_accepts_a_branch_the_remote_already_has() { # real
  new_pair; push origin main; assert_accepted; push origin main:feat/x
  assert_accepted
}

REQ_android_template_7_1_scans_without_the_git_variables() { # git sets GIT_DIR in a linked worktree
  fake_gitleaks; new_pair
  local w="$TMP_ROOT/linked tree"
  git -C "$P" worktree add -q -b feat/x "$w"
  cp -R "$P/.githooks" "$w/.githooks"
  P="$w"; push origin feat/x
  assert_accepted
  grep -qF "|$(real "$w")|GIT_DIR=unset" "$CHECK_LOG" || fail "log: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_1_scans_everything_without_a_known_remote() { # real
  local remote
  for remote in origin path; do
    new_pair; commit_secret
    [ "$remote" = origin ] || {
      remote="$R"
      # The hook must not take these references for what the path has.
      git -C "$P" update-ref refs/remotes/origin/main HEAD
    }
    push "$remote" main
    assert_refused; output_has "$LEAK"
  done
}

REQ_android_template_7_1_a_remote_name_adds_no_option() {
  fake_gitleaks; new_pair
  local name
  for name in 'x --max-count=0' 'x*' "$R"; do
    : > "$CHECK_LOG"
    git -C "$P" config "remote.$name.url" "$R"
    push "$name" "main:feat/$RANDOM$RANDOM"
    assert_accepted
    grep -qF "|--log-opts=--no-textconv --text --diff-merges=remerge $(sha main)|" "$CHECK_LOG" || fail "$name: $(cat "$CHECK_LOG")"
  done
}

REQ_android_template_7_1_finds_a_secret_whatever_the_git_configuration() { # real
  local setting
  for setting in color.ui=always color.diff=always log.showRoot=false format.pretty=oneline \
    log.date=relative log.abbrevCommit=true; do
    new_pair
    # The secret is in the first commit of the repository, which log.showRoot can hide.
    printf 'token = "%s"\n' "$SECRET" > "$P/my config.txt"; git -C "$P" add -A
    git -C "$P" -c user.name=t -c user.email=t@t commit -q --amend -m one
    git -C "$P" config "${setting%%=*}" "${setting#*=}"
    push origin main
    [ "$STATUS" != 0 ] || fail "$setting hides the secret"
    output_has "$(sha HEAD)"
  done
}

REQ_android_template_7_1_accepts_a_signed_commit_when_git_shows_signatures() { # real
  new_pair
  local key="$TMP_ROOT/signing key"
  ssh-keygen -q -t ed25519 -N '' -C test -f "$key" </dev/null || fail "no signing key"
  git -C "$P" -c user.name=t -c user.email=t@t -c gpg.format=ssh -c user.signingKey="$key.pub" \
    commit -q --allow-empty -S -m signed || fail "the commit was not signed"
  # Without gpg.ssh.allowedSignersFile, git log then prints an error.
  git -C "$P" config log.showSignature true
  push origin main
  assert_accepted
}

REQ_android_template_7_1_finds_a_secret_behind_a_textconv_filter() { # real
  new_pair; commit_secret
  echo '*.txt diff=hidden' > "$P/.gitattributes"; git -C "$P" config diff.hidden.textconv true
  push origin main
  assert_refused; output_has "$LEAK"
}

REQ_android_template_7_1_finds_a_secret_in_a_file_marked_as_binary() { # real
  local attribute
  for attribute in binary -diff; do
    new_pair; commit_secret
    echo "*.txt $attribute" > "$P/.gitattributes"
    push origin main
    assert_refused; output_has "$LEAK"; assert_secret_hidden
  done
}

merge_with_secret() { # merge_with_secret <text of the branch>: a merge commit whose own change holds the secret
  local text="my text.txt"
  printf 'one\n' > "$P/$text"; commit_all "$P" base
  git -C "$P" switch -q -c side; printf '%s\n' "$1" > "$P/$text"; commit_all "$P" side
  git -C "$P" switch -q main; printf 'main\n' > "$P/other.txt"; [ "$1" != conflict ] || printf 'two\n' > "$P/$text"
  commit_all "$P" main
  git -C "$P" -c user.name=t -c user.email=t@t merge -q --no-commit side > /dev/null 2>&1
  printf 'token = "%s"\n' "$SECRET" > "$P/$text"; commit_all "$P" merge
  [ "$(git -C "$P" rev-list --merges --count HEAD)" = 1 ] || fail "no merge commit"
}

REQ_android_template_7_1_finds_a_secret_that_only_a_merge_commit_adds() { # real
  local text
  for text in side conflict; do
    new_pair; merge_with_secret "$text"; push origin main
    assert_refused; output_has "$(sha HEAD)"; output_has 'my text.txt'
  done
}

REQ_android_template_7_1_accepts_binary_files_and_merges_without_a_secret() { # real
  new_pair
  head -c 200000 /dev/urandom > "$P/image.png"; cp "$REPO/project/android/gradle/wrapper/gradle-wrapper.jar" "$P/"; commit_all "$P" binary
  git -C "$P" switch -q -c side; echo a > "$P/a"; commit_all "$P" side; git -C "$P" switch -q main; echo b > "$P/b"; commit_all "$P" main
  git -C "$P" -c user.name=t -c user.email=t@t merge -q -m merge side
  push origin main
  assert_accepted
}

# git knows remerge since 2.35. The hook goes on without it, because it is installed on every machine.
REQ_android_template_7_1_scans_with_an_older_git() {
  fake_gitleaks; new_pair
  local bin="$TMP_ROOT/old git"; mkdir "$bin"
  printf '#!/usr/bin/env bash\ncase "$*" in *--diff-merges=remerge*) exit 128 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" > "$bin/git"
  chmod +x "$bin/git"
  # Called directly, because git puts itself first on the PATH of its hooks.
  STATUS=0; OUT="$(cd "$P" && printf 'refs/heads/main %s refs/heads/main %s\n' "$(sha main)" 0000000000000000000000000000000000000000 |
    PATH="$bin:$PATH" .githooks/pre-push origin "$R" 2>&1)" || STATUS=$?
  assert_accepted
  grep -qF "|--log-opts=--no-textconv --text $(sha main) --not --remotes=origin|" "$CHECK_LOG" || fail "$(cat "$CHECK_LOG")"
}

REQ_android_template_7_1_scans_the_pushed_commit_not_its_replacement() { # real
  new_pair; commit_secret
  local clean
  clean="$(git -C "$P" -c user.name=t -c user.email=t@t commit-tree -p "$LEAK^" -m clean "$LEAK^^{tree}")"
  git -C "$P" replace "$LEAK" "$clean"
  push origin main
  assert_refused; output_has "$LEAK"
}

REQ_android_template_7_1_says_that_nothing_is_scanned_without_a_working_tree() {
  fake_gitleaks; new_pair
  local bare="$TMP_ROOT/no working tree.git"
  git clone -q --bare "$P" "$bare"
  git -C "$bare" config core.hooksPath "$P/.githooks"
  P="$bare"; push "$R" main
  assert_accepted
  [ "$(printf '%s\n' "$OUT" | grep -c 'pre-push:.*secret scan skipped')" = 1 ] || fail "message: $OUT"
  [ "$(scans)" = 0 ] || fail "log: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_1_does_not_scan_a_deletion_or_a_tag() {
  fake_gitleaks; new_pair; push origin main:feat/x; assert_accepted; : > "$CHECK_LOG"
  git -C "$P" tag v1; push origin v1; assert_accepted
  push origin --delete feat/x; assert_accepted
  [ ! -s "$CHECK_LOG" ] || fail "log: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_2_refuses_a_secret_without_showing_it() { # real
  new_pair; commit_secret; push origin main
  assert_refused; assert_secret_hidden
  output_has 'my config.txt'; output_has "$LEAK"; output_has github-pat
  output_has revoke; output_has .gitleaks.toml
}

REQ_android_template_7_2_shows_nothing_of_the_report_but_the_place() {
  fake_gitleaks; new_pair
  export GITLEAKS_EXIT=42 GITLEAKS_ERROR="log $SECRET" GITLEAKS_OUTPUT="Finding:     token = $SECRET
Secret:      $SECRET
Fingerprint: $(sha main):a:b.txt:some-rule:7"
  push origin main
  assert_refused; assert_secret_hidden
  output_has a:b.txt:7; output_has some-rule; output_has "$(sha main)"
}

REQ_android_template_7_2_says_how_to_find_a_place_it_cannot_read() { # real: a line break in the file name
  new_pair; printf 'token = "%s"\n' "$SECRET" > "$P/$(printf 'my\nconfig')"; commit_all "$P" one
  push origin main
  assert_refused; assert_secret_hidden
  output_has "gitleaks git --redact --verbose --log-opts=\"--no-textconv --text --diff-merges=remerge $(sha HEAD) --not --remotes=origin\""
  case "$OUT" in *Fingerprint*) fail "the report is shown: $OUT" ;; esac
}

REQ_android_template_7_2_does_not_run_the_check_after_a_finding() {
  export GITLEAKS_EXIT=42
  fake_gitleaks; new_pair; push origin main
  assert_refused
  [ "$(scans)" = 1 ] || fail "log: $(cat "$CHECK_LOG")"
}

REQ_android_template_7_3_continues_without_gitleaks() {
  without_gitleaks; new_pair; push origin main main:feat/x
  assert_accepted
  [ "$(printf '%s\n' "$OUT" | grep -c 'pre-push:')" = 1 ] || fail "not one line: $OUT"
  printf '%s\n' "$OUT" | grep 'pre-push:.*gitleaks' | grep -q skipped || fail "message: $OUT"
  [ "$(checks)" = 1 ] || fail "the check script did not run"
}

REQ_android_template_7_4_refuses_when_gitleaks_fails() {
  export GITLEAKS_EXIT=1 GITLEAKS_ERROR='FTL the reason'
  fake_gitleaks; new_pair; push origin main
  assert_refused; output_has 'the reason'; output_has 'exit 1'
  case "$OUT" in *revoke*) fail "same message as for a finding: $OUT" ;; esac
}

REQ_android_template_7_4_refuses_when_gitleaks_could_not_read_the_history() { # real
  # gitleaks stops at the first message of git, finds nothing and exits with status 0
  new_pair; commit_secret; echo '!negative' > "$P/.gitattributes"; push origin main
  assert_refused; output_has 'Negative patterns are ignored'
  case "$OUT" in *revoke*) fail "same message as for a finding: $OUT" ;; esac
}

REQ_android_template_7_4_hides_a_secret_quoted_in_an_error() { # real
  local config
  for config in "regex = '''($SECRET'''" "id = ['$SECRET']" "id = 'x'
entropy = '$SECRET'"; do
    new_pair; printf '[[rules]]\n%s\n' "$config" > "$P/.gitleaks.toml"; push origin main
    assert_refused; assert_secret_hidden; output_has REDACTED
  done
}

REQ_android_template_7_5_applies_the_project_configuration() { # real
  new_pair; commit_secret; push origin main:feat/x
  assert_refused
  printf "[extend]\nuseDefault = true\n[[allowlists]]\npaths = ['''my config\\\\.txt''']\n" > "$P/.gitleaks.toml"
  push origin main:feat/x
  assert_accepted
  # A configuration of the user does not replace the one of the project.
  printf '[extend]\nuseDefault = true\n' > "$TMP_ROOT/user.toml"; export GITLEAKS_CONFIG="$TMP_ROOT/user.toml"
  push "$R" main:feat/y
  assert_accepted
}

run_case REQ_android_template_7_1_scans_the_commits_the_remote_does_not_have
run_case REQ_android_template_7_1_scans_a_commit_pushed_twice_once
run_real_case REQ_android_template_7_1_accepts_a_branch_the_remote_already_has
run_case REQ_android_template_7_1_scans_without_the_git_variables
run_real_case REQ_android_template_7_1_scans_everything_without_a_known_remote
run_case REQ_android_template_7_1_a_remote_name_adds_no_option
run_real_case REQ_android_template_7_1_finds_a_secret_whatever_the_git_configuration
run_real_case REQ_android_template_7_1_accepts_a_signed_commit_when_git_shows_signatures
run_real_case REQ_android_template_7_1_finds_a_secret_behind_a_textconv_filter
run_real_case REQ_android_template_7_1_finds_a_secret_in_a_file_marked_as_binary
run_real_case REQ_android_template_7_1_finds_a_secret_that_only_a_merge_commit_adds
run_real_case REQ_android_template_7_1_accepts_binary_files_and_merges_without_a_secret
run_case REQ_android_template_7_1_scans_with_an_older_git
run_real_case REQ_android_template_7_1_scans_the_pushed_commit_not_its_replacement
run_case REQ_android_template_7_1_says_that_nothing_is_scanned_without_a_working_tree
run_case REQ_android_template_7_1_does_not_scan_a_deletion_or_a_tag
run_real_case REQ_android_template_7_2_refuses_a_secret_without_showing_it
run_case REQ_android_template_7_2_shows_nothing_of_the_report_but_the_place
run_real_case REQ_android_template_7_2_says_how_to_find_a_place_it_cannot_read
run_case REQ_android_template_7_2_does_not_run_the_check_after_a_finding
run_case REQ_android_template_7_3_continues_without_gitleaks
run_case REQ_android_template_7_4_refuses_when_gitleaks_fails
run_real_case REQ_android_template_7_4_refuses_when_gitleaks_could_not_read_the_history
run_real_case REQ_android_template_7_4_hides_a_secret_quoted_in_an_error
run_real_case REQ_android_template_7_5_applies_the_project_configuration
finish
