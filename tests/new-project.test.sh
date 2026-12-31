#!/usr/bin/env bash
# Tests for new-project.sh, with the real Copier and git, on a temporary template repository. GitHub, the
# JDK, the Android SDK, Gradle, Xcode and the check script of the iOS projects are fake: nothing is built, and
# no network is used.
. "$(dirname "$0")/lib.sh"
need_copier

ANSWERS=.copier-answers.yml
ID=com.example.myapp

# The commands of the system without the tools that the script checks. Each case adds its own.
SYSTEM_BIN="$TMP_ROOT/system bin"
mkdir "$SYSTEM_BIN"
ln -s /usr/bin/* /bin/* "$SYSTEM_BIN" 2>/dev/null # the names that are in both directories fail
rm -f "$SYSTEM_BIN/"{copier,jq,gh,git,gitleaks}

# The template of the working tree with a fake Gradle and a fake check script for iOS, released as v1.0.0 then v1.1.0, with a later commit.
TEMPLATE="$(
  source="$(template_repository)" && template="$TMP_ROOT/the template" && cp -R "$source" "$template" || exit 1
  cat > "$template/project/android/gradlew" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GRADLE_LOG"
exit "${GRADLE_EXIT:-0}"
FAKE
  fake_check "$template/project/ios"
  isolate_git
  commit_all "$template" "Build nothing" && git -C "$template" tag v1.0.0 || exit 1
  echo "# second version" >> "$template/project/android/lint.xml"
  commit_all "$template" "Second version" && git -C "$template" tag v1.1.0 || exit 1
  echo "# not released" >> "$template/project/android/lint.xml"
  commit_all "$template" "Not released" && printf '%s' "$template"
)" || { echo "FAIL $(basename "$0"): no template"; exit 1; }

fake_tool() { # fake_tool <name>: installs standard input as a command of the case
  { echo '#!/usr/bin/env bash'; cat; } > "$BIN/$1" && chmod +x "$BIN/$1"
}

# For the fake tools: prints "null" when standard input is /dev/null, "caller" when it is the one of the
# script, which a test gives in $TYPED, and "other" for what a tool gives to another one.
cat > "$SYSTEM_BIN/stdin-kind" <<'PERL'
#!/usr/bin/env perl
my @stdin = stat STDIN; my @null = stat "/dev/null"; my @typed = stat($ENV{TYPED} || "");
print -c STDIN && $stdin[6] == $null[6] ? "null" : @typed && $stdin[1] == $typed[1] ? "caller" : "other";
PERL
chmod +x "$SYSTEM_BIN/stdin-kind"

# new_case: sets WORK, the directory where the script runs, whose name has a space; BIN, the directory of
# the tools; CALLS, a line per call of a tool. Everything the script needs is there.
new_case() {
  WORK="$(real "$(new_project)")"; BIN="$WORK/../bin"; mkdir "$BIN" "$WORK/../tmp" "$WORK/../sdk" "$WORK/../remotes"
  export CALLS="$WORK/../calls" GRADLE_LOG="$WORK/../gradle.log" REMOTES="$WORK/../remotes" TMPDIR="$WORK/../tmp"
  : > "$CALLS"
  local tool
  for tool in copier git jq; do
    fake_tool "$tool" <<FAKE
printf '%s|%s|%s\n' "$tool" "\$(stdin-kind)" "\$*" >> "\$CALLS"
exec "$(command -v "$tool")" "\$@"
FAKE
  done
  fake_tool gh <<'FAKE'
printf 'gh|%s|%s\n' "$(stdin-kind)" "$*" >> "$CALLS"
case "$1 $2" in
  "auth status") exit "${GH_AUTH_EXIT:-0}" ;;
  "repo create") ;;
  *) echo "unknown command: $*" >&2; exit 1 ;;
esac
[ -z "${GH_CREATE_ERROR:-}" ] || { echo "$GH_CREATE_ERROR" >&2; exit 1; }
name="$3"; shift 3
while [ "$#" -gt 0 ]; do
  case "$1" in
    --source) source="$2"; shift ;;
    --remote) remote="$2"; shift ;;
    --private) ;;
    *) echo "unknown flag: $1" >&2; exit 1 ;;
  esac
  shift
done
git init -q --bare "$REMOTES/$name.git" && git -C "$source" remote add "$remote" "$REMOTES/$name.git" || exit 1
echo "https://github.com/someone/$name"
FAKE
  mkdir -p "$WORK/../jdk/bin"
  printf '#!/usr/bin/env bash\necho "openjdk version \\"21.0.13\\" 2026-01-01" >&2\n' > "$WORK/../jdk/bin/java"
  chmod +x "$WORK/../jdk/bin/java"
  export CHECK_JAVA_CANDIDATES="$WORK/../jdk" CHECK_SDK_CANDIDATES="$WORK/../sdk"
  export COPIER_SETTINGS_PATH="$WORK/../copier-settings.yml"; echo "{}" > "$COPIER_SETTINGS_PATH"
  isolate_git
  export GIT_CONFIG_GLOBAL="$WORK/../gitconfig"
  git config --global user.name "Test User"; git config --global user.email test@example.com
  unset JAVA_HOME ANDROID_HOME GRADLE_EXIT GH_HOST GH_AUTH_EXIT GH_CREATE_ERROR EMAIL \
    GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL TYPED
  PATH="$BIN:$SYSTEM_BIN"
}

create() { # create <argument> ...: runs the script from $WORK; sets STATUS and OUT, which holds both outputs
  STATUS=0
  OUT="$(cd "$WORK" && "$REPO/new-project.sh" --template "$TEMPLATE" "$@" 2>&1)" || STATUS=$?
}

create_app() { create --platform android --name "My App" --id "$ID" "$@"; } # create_app <argument> ...

create_ios_app() { create --platform ios --name "My App" --id "$ID" "$@"; } # create_ios_app <argument> ...

# new_ios_case: new_case with a fake Xcode, and without what only Android needs. XCODE_VERSION is what
# xcodebuild answers and RUNTIMES what is installed for the simulators. CHECK_LOG gets the calls of the check
# script of the project.
new_ios_case() {
  new_case
  export CHECK_JAVA_CANDIDATES="" CHECK_SDK_CANDIDATES="" CHECK_LOG="$WORK/../check.log" XCODE_VERSION="Xcode 27.3"
  export RUNTIMES='{"runtimes": [{"platform": "iOS", "isAvailable": true, "version": "27.3", "identifier": "iOS-27-3",
    "supportedDeviceTypes": [{"productFamily": "iPhone", "identifier": "iPhone-18"}]}]}'
  unset CHECK_OUTPUT CHECK_SLEEP CHECK_EXIT
  fake_tool xcodebuild <<'FAKE'
printf 'xcodebuild|%s|%s\n' "$(stdin-kind)" "$*" >> "$CALLS"
[ "$*" = -version ] && [ -n "$XCODE_VERSION" ] || { echo "xcodebuild requires Xcode" >&2; exit 1; }
echo "$XCODE_VERSION"
FAKE
  fake_tool xcrun <<'FAKE'
printf 'xcrun|%s|%s\n' "$(stdin-kind)" "$*" >> "$CALLS"
case "$*" in
  "simctl list runtimes --json") printf '%s\n' "$RUNTIMES" ;;
  "--find agent") ;;
  "agent skills export --output-dir "*) mkdir "$5/a skill" && echo "a skill" > "$5/a skill/SKILL.md" ;;
  *) echo "unknown command: $*" >&2; exit 1 ;;
esac
FAKE
}

assert_success() { [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"; }
assert_output() { # assert_output <text>
  printf '%s\n' "$OUT" | grep -qF -e "$1" || fail "no \"$1\" in the output: $OUT"
}
assert_answer() { # assert_answer <project> <line of the answers file>
  grep -qxF -e "$2" "$1/$ANSWERS" || fail "no \"$2\" in the answers: $(cat "$1/$ANSWERS")"
}
assert_committed() { # assert_committed <project>: one commit on main, which holds everything
  [ "$(git -C "$1" symbolic-ref --short HEAD)" = main ] || fail "not on main"
  [ "$(git -C "$1" rev-list --count --all)" = 1 ] || fail "commits: $(git -C "$1" log --all --oneline 2>&1)"
  [ -z "$(git -C "$1" status --porcelain)" ] || fail "not committed: $(git -C "$1" status --porcelain)"
}
assert_pushed() { # assert_pushed <project> <repository>
  [ "$(git --git-dir "$REMOTES/$2.git" rev-parse main)" = "$(git -C "$1" rev-parse main)" ] || fail "main was not pushed: $OUT"
}

printed_commands() { # the commands that the script tells to run
  printf '%s\n' "$OUT" | sed -n 's/^  \([^ ].*\)$/\1/p'
}

REQ_android_template_8_1_creates_a_committed_project() {
  local project file; new_case; project="$WORK/new apps/my app"
  create_app --with navigation,hilt --min-sdk 26 --local "new apps/my app"
  assert_success
  assert_answer "$project" "project_name: My App"; assert_answer "$project" "application_id: $ID"
  assert_answer "$project" "min_sdk: 26"; assert_answer "$project" "navigation: true"
  assert_answer "$project" "hilt: true"; assert_answer "$project" "room: false"
  expect_yaml "$project/$ANSWERS" ._src_path "\"$(real "$TEMPLATE")\""
  for file in .harness CLAUDE.md .claude/settings.json .githooks/pre-push scripts/check.sh app/build.gradle.kts; do
    git -C "$project" cat-file -e "HEAD:$file" || fail "$file is not in the commit"
  done
  [ -x "$project/.githooks/pre-push" ] && [ -x "$project/gradlew" ] || fail "a script is not executable"
  assert_committed "$project"
  [ "$(git -C "$project" config --local core.hooksPath)" = .githooks ] || fail "the hook is not active"
  [ -z "$(ls -d "$TMPDIR"/new-project.* 2>/dev/null)" ] || fail "temporary files are left"
}

REQ_android_template_8_1_uses_the_latest_version() {
  new_case
  create_app --local latest; assert_success; assert_answer "$WORK/latest" "_commit: v1.1.0"
  create_app --template-ref v1.0.0 --local first; assert_success; assert_answer "$WORK/first" "_commit: v1.0.0"
}

REQ_android_template_8_1_takes_the_template_from_github() {
  new_case
  fake_tool copier <<< 'printf "%s\n" "$@" > "$CALLS"; exit 1'
  (cd "$WORK" && "$REPO/new-project.sh" --platform android --name "My App" --id "$ID" --local app >/dev/null 2>&1) && fail "status 0"
  grep -qxF https://github.com/OlivierGuillet/sdlc-harness.git "$CALLS" || fail "copier: $(cat "$CALLS")"
  ! grep -q -e '^--vcs-ref' "$CALLS" || fail "a version is asked for: $(cat "$CALLS")"
}

REQ_android_template_8_1_ignores_the_copier_settings_of_the_user() {
  new_case
  printf 'defaults:\n  room: true\n  min_sdk: 30\n  package_path: wrong\n' > "$COPIER_SETTINGS_PATH"
  create_app --local app
  assert_success; assert_answer "$WORK/app" "min_sdk: 24"; assert_answer "$WORK/app" "room: false"
  [ -d "$WORK/app/app/src/main/kotlin/com/example/myapp" ] || fail "the code is elsewhere: $(cd "$WORK/app" && find app -name '*.kt')"
}

REQ_android_template_8_1_creates_a_repository_inside_another_one() {
  local before; new_case
  git_repo "$WORK"; before="$(git -C "$WORK" rev-parse HEAD)"
  export GIT_DIR="$WORK/.git" GIT_WORK_TREE="$WORK" # as in a git hook
  create_app --local app
  unset GIT_DIR GIT_WORK_TREE
  assert_success; assert_committed "$WORK/app"
  [ "$(git -C "$WORK/app" config --local core.hooksPath)" = .githooks ] || fail "the hook is not active"
  [ "$(git -C "$WORK" rev-parse HEAD)" = "$before" ] || fail "the other repository changed"
}

REQ_android_template_8_1_commits_what_the_user_ignores_elsewhere() {
  new_case
  printf '*.jar\n.claude/\n' > "$WORK/../ignored"; git config --global core.excludesFile "$WORK/../ignored"
  create_app --local app
  assert_success
  local file
  for file in gradle/wrapper/gradle-wrapper.jar .claude/settings.json; do
    git -C "$WORK/app" cat-file -e "HEAD:$file" || fail "$file is not in the commit"
  done
}

REQ_android_template_8_1_prints_its_usage() {
  local option; new_case
  STATUS=0; OUT="$("$REPO/new-project.sh" --help 2>/dev/null)" || STATUS=$?
  assert_success
  for option in platform name id with min-sdk min-ios repo local template template-ref help; do assert_output "--$option"; done
}

REQ_android_template_8_2_creates_a_private_repository_and_pushes() {
  new_case
  create_app my-app
  assert_success; assert_committed "$WORK/my-app"; assert_pushed "$WORK/my-app" my-app
  grep -q '^gh|[a-z]*|repo create my-app .*--private' "$CALLS" || fail "calls: $(grep '^gh' "$CALLS")"
  grep -q spotlessCheck "$GRADLE_LOG" || fail "the pre-push hook did not run the check"
  assert_output minutes
  [ "$(git -C "$WORK/my-app" rev-parse --abbrev-ref '@{upstream}')" = origin/main ] || fail "main follows nothing"

  create_app --repo other_name "$WORK/second"
  assert_success; assert_pushed "$WORK/second" other_name
  # GitHub accepts no space in a name.
  create_app "third app"
  assert_success; assert_pushed "$WORK/third app" third-app
  ! grep -q -e --no-verify "$CALLS" || fail "a hook was bypassed"
}

assert_pushed_with_gh() { # assert_pushed_with_gh <project>: git asked gh, and nothing else, for the credentials
  grep -qF -e "|-C $1 -c credential.helper= -c credential.helper=!gh auth git-credential push -u origin main" "$CALLS" \
    || fail "pushes: $(grep ' push ' "$CALLS")"
}

# The user can be signed in to gh with a token that git does not know.
REQ_android_template_8_2_pushes_with_the_account_of_gh() {
  new_case
  create_app app; assert_success; assert_pushed_with_gh "$WORK/app"
  GRADLE_EXIT=1 create_app "red app"
  assert_output "gh auth setup-git" # for the next pushes, which the user makes
  # GitHub refuses the workflow of the project without this scope. An SSH key can wait for a passphrase.
  assert_output "gh auth refresh -s workflow"; assert_output "ssh-add"
  : > "$CALLS"; resume; assert_pushed_with_gh "$WORK/red app"
}

REQ_android_template_8_3_stays_local() {
  new_case; rm "$BIN/gh"
  export CHECK_JAVA_CANDIDATES="" # nothing is built
  create_app --local app
  assert_success; assert_committed "$WORK/app"
  [ -z "$(git -C "$WORK/app" remote)" ] || fail "remote: $(git -C "$WORK/app" remote -v)"
}

refuses() { # refuses <expected text> <argument> ...: the script creates nothing and says the text
  local text="$1"; shift
  : > "$CALLS"
  create "$@"
  [ "$STATUS" != 0 ] || fail "status 0 instead of \"$text\": $OUT"
  assert_output "$text"
  [ ! -e "$WORK/new" ] || fail "\"$text\": a directory was created"
  [ -z "$(ls -d "$TMPDIR"/new-project.* 2>/dev/null)" ] || fail "\"$text\": temporary files are left"
  ! grep -q '^gh|[a-z]*|repo' "$CALLS" || fail "\"$text\": gh was called: $(cat "$CALLS")"
}

REQ_android_template_8_4_checks_everything_before_creating() {
  local app tool; new_case; app=(--platform android --name "My App" --id "$ID" new/app)
  for tool in copier jq gh git; do
    mv "$BIN/$tool" "$BIN/../away"; refuses "brew install $tool" "${app[@]}"; mv "$BIN/../away" "$BIN/$tool"
  done
  # What is missing is said at once, to be installed at once.
  mkdir "$BIN/../both"; mv "$BIN/jq" "$BIN/copier" "$BIN/../both"
  refuses "brew install jq" "${app[@]}"; assert_output "brew install copier"
  mv "$BIN/../both/"* "$BIN"

  GH_AUTH_EXIT=1 refuses "gh auth login" "${app[@]}"
  CHECK_JAVA_CANDIDATES="" refuses "JAVA_HOME" "${app[@]}"
  CHECK_SDK_CANDIDATES="" refuses "ANDROID_HOME" "${app[@]}"

  # The identity of the repository where the script runs is not the one of the new project.
  git_repo "$WORK"; git -C "$WORK" config user.name local; git -C "$WORK" config user.email local@example.com
  GIT_CONFIG_GLOBAL=/dev/null refuses "git config --global user.email" "${app[@]}"
  GIT_CONFIG_GLOBAL=/dev/null refuses "git config --global user.email" "${app[@]}" --local

  refuses "application_id: use at least two parts" --platform android --name "My App" --id Bad new/app
  refuses "project_name: use letters" --platform android --name "My/App" --id "$ID" new/app
  refuses "min_sdk: use a number from 24 to 37" --platform android --name "My App" --id "$ID" --min-sdk 12 new/app
  refuses "--min-sdk" --platform android --name "My App" --id "$ID" --min-sdk abc new/app
  ! printf '%s\n' "$OUT" | grep -q -e Traceback -e 'File "' || fail "a stack trace is shown: $OUT"
}

REQ_android_template_8_4_accepts_the_name_that_git_finds() {
  # Without user.name, git takes the name of the account, when it has one.
  new_case; git config --global --unset user.name
  if git -C / var GIT_AUTHOR_IDENT >/dev/null 2>&1; then
    create_app --local new/app; assert_success; assert_committed "$WORK/new/app"
  else
    refuses "git config --global user.name" --platform android --name "My App" --id "$ID" --local new/app
  fi
}

REQ_android_template_8_4_refuses_wrong_arguments() {
  local option; new_case
  refuses "--name" --platform android --id "$ID" new/app
  refuses "--id" --platform android --name "My App" new/app
  refuses "directory" --platform android --name "My App" --id "$ID"
  refuses "directory" --platform android --name "My App" --id "$ID" new/app new/other
  refuses "directory" --platform android --name "My App" --id "$ID" ""
  refuses "unknown feature: ktor" --platform android --name "My App" --id "$ID" --with hilt,ktor new/app
  refuses "unknown feature" --platform android --name "My App" --id "$ID" --with hilt, new/app
  refuses "unknown option: --public" --platform android --name "My App" --id "$ID" --public new/app
  for option in --platform --name --id --with --min-sdk --min-ios --repo --template --template-ref; do
    refuses "$option needs a value" new/app "$option"
    refuses "$option needs a value" new/app "$option" --local
    refuses "$option needs a value" new/app "$option" ""
  done
  refuses "--repo" --platform android --name "My App" --id "$ID" --repo "a b" new/app
  refuses "--repo" --platform android --name "My App" --id "$ID" --repo -x new/app
}

REQ_android_template_8_4_keeps_the_reason_of_copier() {
  new_case
  STATUS=0; OUT="$(cd "$WORK" && "$REPO/new-project.sh" --platform android --name "My App" --id "$ID" --template "file://$WORK/nothing.git" --local new/app 2>&1)" || STATUS=$?
  [ "$STATUS" != 0 ] && [ ! -e "$WORK/new" ] || fail "status $STATUS: $OUT"
  assert_output "does not appear to be a git repository"
}

REQ_android_template_8_5_leaves_a_used_directory_alone() {
  new_case
  mkdir "$WORK/used" "$WORK/hidden" "$WORK/empty" "$WORK/closed"; echo mine > "$WORK/used/notes"; touch "$WORK/hidden/.notes" "$WORK/file"
  ln -s "$WORK/nowhere" "$WORK/link"
  chmod a-w "$WORK/closed"
  local target
  for target in used hidden file file/app link closed closed/app; do
    create_app "$target"
    [ "$STATUS" != 0 ] || fail "$target: status 0"
    assert_output "$target"
    ! grep -q '^gh|[a-z]*|repo' "$CALLS" || fail "$target: gh was called"
  done
  chmod u+w "$WORK/closed"
  [ "$(ls -A "$WORK/used")$(cat "$WORK/used/notes")" = notesmine ] || fail "used: $(ls -A "$WORK/used")"
  [ "$(ls -A "$WORK/hidden")" = .notes ] || fail "hidden: $(ls -A "$WORK/hidden")"
  [ -z "$(ls -A "$WORK/closed")" ] && [ ! -e "$WORK/nowhere" ] || fail "something was created"
  create_app --local empty
  assert_success; assert_committed "$WORK/empty"
  (cd "$WORK" && mkdir here && cd here && "$REPO/new-project.sh" --template "$TEMPLATE" --platform android --name "My App" --id "$ID" .) >/dev/null 2>&1 \
    || fail "the current directory is refused"
  assert_pushed "$WORK/here" here
}

REQ_android_template_8_5_leaves_a_directory_used_meanwhile_alone() {
  new_case
  mv "$BIN/copier" "$BIN/real-copier"
  fake_tool copier <<< 'real-copier "$@" && mkdir -p "$TARGET" && echo mine > "$TARGET/README.md"'
  TARGET="$WORK/app" create_app app
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_output "is not empty"
  [ "$(ls -A "$WORK/app")$(cat "$WORK/app/README.md")" = README.mdmine ] || fail "content: $(ls -A "$WORK/app")"
}

resume() { # runs the commands that the script printed, from another directory
  local commands; commands="$(printed_commands)"
  [ -n "$commands" ] || fail "no command to run next: $OUT"
  (cd / && bash -e -c "$commands") >"$WORK/../resumed" 2>&1 || fail "failed: $commands
$(cat "$WORK/../resumed")"
}

REQ_android_template_8_6_keeps_the_project_when_github_fails() {
  new_case
  GH_CREATE_ERROR="Name already exists on this account" create_app "an app"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_output "Name already exists on this account"
  assert_committed "$WORK/an app"
  resume; assert_pushed "$WORK/an app" an-app

  GRADLE_EXIT=1 create_app "red app"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_committed "$WORK/red app"
  ! git --git-dir "$REMOTES/red-app.git" rev-parse -q --verify main >/dev/null || fail "main was pushed"
  ! printed_commands | grep -q 'repo create' || fail "the repository exists already: $OUT"
  resume; assert_pushed "$WORK/red app" red-app
}

REQ_android_template_8_6_keeps_the_project_when_the_commit_fails() {
  new_case
  git config --global commit.gpgSign true; git config --global gpg.program false
  create_app "an app"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  [ -f "$WORK/an app/app/build.gradle.kts" ] || fail "the project is gone"
  ! grep -q '^gh|[a-z]*|repo' "$CALLS" || fail "gh was called"
  git config --global commit.gpgSign false
  resume; assert_committed "$WORK/an app"; assert_pushed "$WORK/an app" an-app
}

REQ_android_template_8_6_keeps_the_project_when_git_or_the_setup_fails() {
  new_case
  mv "$BIN/git" "$BIN/real-git"
  fake_tool git <<< 'case "$*" in *"/my app init "*) echo "no repository today" >&2; exit 1 ;; esac; exec real-git "$@"'
  create_app "my app"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_output "no repository today"
  [ ! -e "$WORK/my app/.git" ] && [ -f "$WORK/my app/gradlew" ] || fail "content: $(ls -A "$WORK/my app")"
  mv "$BIN/real-git" "$BIN/git"
  resume; assert_committed "$WORK/my app"; assert_pushed "$WORK/my app" my-app

  fake_tool touch <<< 'echo "no marker today" >&2; exit 1'
  create_app second
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  assert_output "no marker today"
  ! printed_commands | grep -q ' init ' || fail "the git repository exists already: $OUT"
  rm "$BIN/touch"
  resume; assert_committed "$WORK/second"; assert_pushed "$WORK/second" second
  git -C "$WORK/second" cat-file -e HEAD:.harness || fail "the harness is not in the commit"
}

REQ_android_template_8_6_prints_commands_that_can_be_copied() {
  local utf8; new_case
  utf8="$(locale -a | grep -i 'utf-\{0,1\}8$' | sed -n 1p)" || fail "no UTF-8 locale"
  GH_CREATE_ERROR="no" LC_ALL="$utf8" create_app "Mon École"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  ! printed_commands | LC_ALL=C grep -q '[^ -~]' || fail "not plain ASCII: $(printed_commands)"
  resume; assert_pushed "$WORK/Mon École" Mon-cole
}

REQ_android_template_8_7_never_waits() {
  local pid tries=0; new_case
  export TYPED="$WORK/../typed"
  mkfifo "$TYPED"; exec 9<>"$TYPED" # open for writing too: never at its end
  echo typed >&9
  # What asks its questions on the terminal and not on standard input.
  sed -i.bak 's/^exec /echo "$GIT_TERMINAL_PROMPT $SSH_ASKPASS_REQUIRE $SSH_ASKPASS ${GPG_TTY:-}" >> "$CALLS.prompts"\nexec /' "$BIN/git"
  export GPG_TTY=/dev/ttys000
  (cd "$WORK" && exec "$REPO/new-project.sh" --template "$TEMPLATE" --platform android --name "My App" --id "$ID" app <&9 >"$WORK/../output" 2>&1) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -lt 120 ] || { kill "$pid"; fail "still running: $(cat "$WORK/../output")"; }
    sleep 0.5
  done
  wait "$pid" || fail "status $?: $(cat "$WORK/../output")"
  local call
  for call in 'copier|null|copy ' 'git|null|.* commit ' 'git|null|.* push ' 'gh|null|auth ' 'gh|null|repo '; do
    grep -q "^$call" "$CALLS" || fail "no call: $call"
  done
  # Copier and the hook give git the standard input that it needs.
  ! grep -e '^[a-z]*|caller|' -e '^copier|other|' -e '^gh|other|' "$CALLS" || fail "these calls could read the terminal"
  [ "$(sort -u "$CALLS.prompts")" = "0 force false " ] || fail "prompts: $(sort -u "$CALLS.prompts")"
}

REQ_ios_template_8_1_creates_an_ios_project() {
  local project file; new_ios_case; project="$WORK/new apps/my app"
  create_ios_app --with swiftdata --min-ios 26.1 --local "new apps/my app"
  assert_success; assert_output "in Xcode"
  assert_answer "$project" "platform: ios"; assert_answer "$project" "project_name: My App"
  assert_answer "$project" "bundle_id: $ID"; assert_answer "$project" "min_ios: '26.1'"
  assert_answer "$project" "navigation: false"; assert_answer "$project" "swiftdata: true"
  assert_answer "$project" "_commit: v1.1.0"
  for file in .harness CLAUDE.md .githooks/pre-push ".claude/skills/a skill/SKILL.md" scripts/check.sh \
    "My App.xcodeproj/project.xcproj"; do
    git -C "$project" cat-file -e "HEAD:$file" || fail "$file is not in the commit"
  done
  git -C "$project" show HEAD:.claude/settings.json | cmp - "$REPO/templates/ios.settings.json" || fail "not the settings of iOS"
  assert_committed "$project"
  [ "$(git -C "$project" config --local core.hooksPath)" = .githooks ] || fail "the hook is not active"
}

REQ_ios_template_8_2_pushes_to_a_private_repository() {
  new_ios_case
  create_ios_app --with navigation,swiftdata my-app
  assert_success; assert_committed "$WORK/my-app"; assert_pushed "$WORK/my-app" my-app
  assert_answer "$WORK/my-app" "navigation: true"; assert_answer "$WORK/my-app" "swiftdata: true"
  assert_answer "$WORK/my-app" "min_ios: '18.0'"
  grep -q '^gh|[a-z]*|repo create my-app .*--private' "$CALLS" || fail "calls: $(grep '^gh' "$CALLS")"
  [ "$(cat "$CHECK_LOG")" = "fast||$WORK/my-app" ] || fail "calls of the check: $(cat "$CHECK_LOG")"

  # Nothing is built, so Xcode is not needed either.
  rm "$BIN/gh"; : > "$CALLS"
  XCODE_VERSION="" create_ios_app --local local-app
  assert_success; assert_committed "$WORK/local-app"
  [ -z "$(git -C "$WORK/local-app" remote)" ] || fail "remote: $(git -C "$WORK/local-app" remote -v)"
}

REQ_ios_template_8_2_resumes_with_the_setup_of_ios() {
  new_ios_case
  fake_tool touch <<< 'echo "no marker today" >&2; exit 1'
  create_ios_app "my app"
  [ "$STATUS" != 0 ] || fail "status 0: $OUT"
  rm "$BIN/touch"
  resume; assert_committed "$WORK/my app"; assert_pushed "$WORK/my app" my-app
  git -C "$WORK/my app" show HEAD:.claude/settings.json | cmp - "$REPO/templates/ios.settings.json" || fail "not the settings of iOS"
}

refuses_usage() { # refuses_usage <expected text> <argument> ...: refuses, with status 2 and before any tool is searched
  refuses "$@"
  [ "$STATUS" = 2 ] || fail "\"$1\": status $STATUS"
}

REQ_ios_template_8_3_requires_the_platform() {
  new_ios_case; rm "$BIN"/*
  refuses_usage "--platform" --name "My App" --id "$ID" new/app
  assert_output android; assert_output ios
  refuses_usage "windows" --platform windows --name "My App" --id "$ID" new/app
  assert_output android; assert_output ios
}

REQ_ios_template_8_4_refuses_the_options_of_the_other_platform() {
  local ios android; new_ios_case; rm "$BIN"/*
  ios=(--name "My App" --id "$ID" --platform ios new/app); android=(--name "My App" --id "$ID" --platform android new/app)
  refuses_usage "hilt is a feature of android, not of ios" --with navigation,hilt "${ios[@]}"
  refuses_usage "room is a feature of android, not of ios" "${ios[@]}" --with room
  refuses_usage "--min-sdk is an option of android, not of ios" --min-sdk 26 "${ios[@]}"
  refuses_usage "swiftdata is a feature of ios, not of android" --with swiftdata "${android[@]}"
  refuses_usage "--min-ios is an option of ios, not of android" "${android[@]}" --min-ios 18.0
  refuses_usage "unknown feature: ktor. The features of ios are: navigation, swiftdata" "${ios[@]}" --with ktor
  refuses_usage "unknown feature: ktor. The features of android are: navigation, hilt, room" "${android[@]}" --with ktor
  refuses_usage "unknown feature: hilt room" "${android[@]}" --with "hilt room"
}

REQ_ios_template_8_5_says_what_is_missing() {
  local app; new_ios_case; app=(--platform ios --name "My App" --id "$ID" new/app)
  XCODE_VERSION="" refuses "install Xcode 27.2 or later" "${app[@]}"
  XCODE_VERSION="Xcode 27.1" refuses "install Xcode 27.2 or later" "${app[@]}"
  RUNTIMES='{"runtimes": []}' refuses "xcodebuild -downloadPlatform iOS" "${app[@]}"
  mv "$BIN/copier" "$BIN/../away"; refuses "brew install copier" "${app[@]}"; mv "$BIN/../away" "$BIN/copier"
  refuses "bundle_id: use at least two parts" --platform ios --name "My App" --id bad new/app
  refuses "min_ios: use a version such as" "${app[@]}" --min-ios 20.0
  assert_output "--min-ios"
}

run_case REQ_android_template_8_1_creates_a_committed_project
run_case REQ_android_template_8_1_uses_the_latest_version
run_case REQ_android_template_8_1_takes_the_template_from_github
run_case REQ_android_template_8_1_ignores_the_copier_settings_of_the_user
run_case REQ_android_template_8_1_creates_a_repository_inside_another_one
run_case REQ_android_template_8_1_commits_what_the_user_ignores_elsewhere
run_case REQ_android_template_8_1_prints_its_usage
run_case REQ_android_template_8_2_creates_a_private_repository_and_pushes
run_case REQ_android_template_8_2_pushes_with_the_account_of_gh
run_case REQ_android_template_8_3_stays_local
run_case REQ_android_template_8_4_checks_everything_before_creating
run_case REQ_android_template_8_4_accepts_the_name_that_git_finds
run_case REQ_android_template_8_4_refuses_wrong_arguments
run_case REQ_android_template_8_4_keeps_the_reason_of_copier
run_case REQ_android_template_8_5_leaves_a_used_directory_alone
run_case REQ_android_template_8_5_leaves_a_directory_used_meanwhile_alone
run_case REQ_android_template_8_6_keeps_the_project_when_github_fails
run_case REQ_android_template_8_6_keeps_the_project_when_the_commit_fails
run_case REQ_android_template_8_6_keeps_the_project_when_git_or_the_setup_fails
run_case REQ_android_template_8_6_prints_commands_that_can_be_copied
run_case REQ_android_template_8_7_never_waits
run_case REQ_ios_template_8_1_creates_an_ios_project
run_case REQ_ios_template_8_2_pushes_to_a_private_repository
run_case REQ_ios_template_8_2_resumes_with_the_setup_of_ios
run_case REQ_ios_template_8_3_requires_the_platform
run_case REQ_ios_template_8_4_refuses_the_options_of_the_other_platform
run_case REQ_ios_template_8_5_says_what_is_missing
finish
