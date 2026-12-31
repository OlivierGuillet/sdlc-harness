#!/usr/bin/env bash
# Tests for the check script of generated iOS projects, with fake tools: no Xcode, no network.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/project/ios/scripts/check.sh"
RELEASE=https://github.com/realm/SwiftLint/releases/download/0.65.1
LINT='lint|--strict|--quiet|--disable-sourcekit|--config|.swiftlint.yml'

# new_ios_project: sets P, a git repository that holds the script, with a space and an accent in its path.
# Every fake tool writes a line per call to CALLS, "tool|argument|argument|", and what it is given to type.
# The cases change their answers with the variables exported here.
new_ios_project() {
  isolate_git
  P="$(real "$(new_project)")/été à la mer"
  git init -q -b main "$P"; mkdir "$P/scripts"
  cp -p "$SCRIPT" "$P/scripts/check.sh" || fail "no check script"
  cp "$REPO/project/ios/.gitignore" "$P/.gitignore"
  export FAKES="$P/../fakes" CALLS="$P/../calls"
  export FAKE_SYSTEM=Darwin FAKE_MACHINE=arm64
  export SWIFT_FORMAT_EXIT=0 SWIFT_FORMAT_STDERR="" SWIFT_FORMAT_MISSING="" SWIFTLINT_EXIT=0 CURL_FAILURE="" ARCHIVE=""
  mkdir "$FAKES"; : > "$CALLS"
  export PATH="$FAKES:$PATH"

  cat > "$FAKES/log.inc" <<'FAKE'
log() { { printf '%s|' "$@"; echo; } >> "$CALLS"; }
refuse_input() { local input; input="$(cat)"; [ -z "$input" ] || log input "$input"; }
FAKE
  cat > "$FAKES/uname" <<'FAKE'
#!/usr/bin/env bash
case "${1:-}" in -m) echo "$FAKE_MACHINE" ;; *) echo "$FAKE_SYSTEM" ;; esac
FAKE
  # xcrun swift-format and swift format are the same program.
  cat > "$FAKES/swift-format.inc" <<'FAKE'
. "$FAKES/log.inc"
if [ -n "$SWIFT_FORMAT_MISSING" ]; then echo "unable to find utility" >&2; exit 72; fi
case "$*" in *--find* | *--version*) exit 0 ;; esac # a question, which reads no file
log "$(basename "$0")" "$@"; refuse_input
[ -z "$SWIFT_FORMAT_STDERR" ] || printf '%s\n' "$SWIFT_FORMAT_STDERR" >&2
exit "$SWIFT_FORMAT_EXIT"
FAKE
  printf '#!/usr/bin/env bash\n. "$FAKES/swift-format.inc"\n' | tee "$FAKES/xcrun" > "$FAKES/swift"
  # The downloaded file holds its address, by which the next tools know it.
  cat > "$FAKES/curl" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
log curl "$@"; refuse_input
output="" url=""
while [ "$#" -gt 0 ]; do
  case "$1" in -o | --output) output="$2"; shift ;; https://*) url="$1" ;; esac
  shift
done
case "$CURL_FAILURE" in
  offline) echo "curl: (6) Could not resolve host: github.com" >&2; exit 6 ;;
  refused) echo "curl: (7) Failed to connect to github.com port 443" >&2; exit 0 ;; # curl 8.14.1 with --retry
  cut) echo half > "$output"; echo "curl: (18) transfer closed" >&2; exit 18 ;;
  killed) echo half > "$output"; kill -KILL "$PPID"; exit 1 ;;
esac
printf '%s\n' "${ARCHIVE:-$url}" > "$output"
FAKE
  cat > "$FAKES/shasum" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
log shasum "$@"
[ "$*" = "-a 256" ] || exit 1
case "$(cat)" in
  https://*/portable_swiftlint.zip) sum=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0 ;;
  https://*/swiftlint_linux_amd64.zip) sum=caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d ;;
  *) sum=0000000000000000000000000000000000000000000000000000000000000000 ;;
esac
printf '%s  -\n' "$sum"
FAKE
  # The Linux archive holds two programs. Only the static one runs without a Swift toolchain.
  cat > "$FAKES/unzip" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
log unzip "$@"; refuse_input
archive="" member="" directory=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -d) directory="$2"; shift ;;
    -*) ;;
    *) if [ -z "$archive" ]; then archive="$1"; else member="$1"; fi ;;
  esac
  shift
done
case "$(cat "$archive") $member" in
  *"/portable_swiftlint.zip swiftlint" | *"/swiftlint_linux_amd64.zip swiftlint-static")
    cp "$FAKES/swiftlint.inc" "$directory/$member" ;;
  *) echo "caution: filename not matched: $member" >&2; exit 11 ;;
esac
FAKE
  cat > "$FAKES/swiftlint.inc" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
log swiftlint "$@"; refuse_input
exit "$SWIFTLINT_EXIT"
FAKE
  chmod +x "$FAKES"/*
}

check() { # check [argument ...]: runs the script from the project; sets OUT, ERR and STATUS
  STATUS=0
  OUT="$(cd "$P" && echo typed | ./scripts/check.sh "$@" 2>"$P/../stderr")" || STATUS=$?
  ERR="$(cat "$P/../stderr")"
}

swift_files() { # swift_files <path> ...: creates these files in the project
  local file
  for file in "$@"; do
    mkdir -p "$P/$(dirname -- "$file")"; echo "let value = 1" > "$P/$file"
  done
}

downloads() { grep '^curl|' "$CALLS"; }

# assert_calls [call ...]: these tools were called, in this order. The installation of SwiftLint is not counted.
assert_calls() {
  local want="" got
  got="$(grep -vE '^(curl|shasum|unzip)\|' "$CALLS")"
  [ "$#" = 0 ] || want="$(printf '%s|\n' "$@")"
  [ "$got" = "$want" ] || fail "calls: $got
wanted: $want"
}

assert_success() { [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT $ERR"; }
assert_failure() { [ "$STATUS" != 0 ] || fail "status 0: $OUT $ERR"; }
assert_error() { # assert_error <text>: standard error holds the text
  printf '%s' "$ERR" | grep -qF -e "$1" || fail "no \"$1\" on standard error: $ERR"
}

REQ_ios_template_3_1_formats_the_given_files() {
  new_ios_project; swift_files a.swift "App/é b.swift" -c.swift; touch "$P/d.xml"
  check format a.swift d.xml "App/é b.swift" -c.swift "$P/a.swift"
  assert_success
  assert_calls "xcrun|swift-format|format|--in-place|$P/a.swift|$P/App/é b.swift|$P/-c.swift|$P/a.swift"
}

REQ_ios_template_3_1_finds_the_files_from_any_directory() {
  new_ios_project; swift_files App/a.swift; ln -s "$P" "$P/../link"
  STATUS=0; ERR="$(cd "$P/App" && CDPATH=.. "$P/../link/scripts/check.sh" format a.swift ../App/a.swift 2>&1)" || STATUS=$?
  assert_success
  assert_calls "xcrun|swift-format|format|--in-place|$P/App/a.swift|$P/App/../App/a.swift"
}

REQ_ios_template_3_2_ignores_other_files() {
  new_ios_project; touch "$P/README.md"
  local file
  for file in README.md deleted.md swift ""; do
    check format "$file"
    assert_success; assert_calls
    [ -z "$OUT$ERR" ] || fail "$file: output: $OUT $ERR"
  done
}

REQ_ios_template_3_3_formats_every_file() {
  new_ios_project
  check format
  assert_success; assert_calls
  # Before the first commit, with files that git knows and does not know.
  swift_files App/a.swift "é b.swift" -c.swift .build/ignored.swift; touch "$P/README.md"
  git -C "$P" add App
  check format
  assert_success; assert_calls "xcrun|swift-format|format|--in-place|./-c.swift|é b.swift|App/a.swift"
  commit_all "$P" files; rm "$P/App/a.swift"; swift_files new.swift; : > "$CALLS"
  check format
  assert_success; assert_calls "xcrun|swift-format|format|--in-place|new.swift|./-c.swift|é b.swift"
  export SWIFT_FORMAT_EXIT=1; check format
  assert_failure
}

REQ_ios_template_3_3_works_in_a_git_worktree() {
  new_ios_project; swift_files a.swift; commit_all "$P" files
  git -C "$P" worktree add -q -b other "$P/worktrees/deux é" || fail "no worktree"
  check format
  assert_success; assert_calls "xcrun|swift-format|format|--in-place|a.swift"
  P="$P/worktrees/deux é"; swift_files b.swift; : > "$CALLS"
  check format
  assert_success; assert_calls "xcrun|swift-format|format|--in-place|b.swift|a.swift"
}

REQ_ios_template_3_4_names_a_file_that_cannot_be_formatted() {
  new_ios_project; swift_files a.swift "b é.swift"
  export SWIFT_FORMAT_EXIT=1 SWIFT_FORMAT_STDERR="1:13: error: expected value"
  check format "b é.swift"
  assert_failure; assert_error "expected value"; assert_error "b é.swift"
  ! printf '%s' "$ERR" | grep -qi xcode || fail "Xcode is not missing: $ERR"
  # swift-format returns 0 without a word for a file that does not exist.
  export SWIFT_FORMAT_EXIT=0 SWIFT_FORMAT_STDERR=""; : > "$CALLS"; mkdir "$P/directory.swift"
  check format a.swift "none é.swift" directory.swift
  assert_failure; assert_error "none é.swift"; assert_error directory.swift; assert_error "no such file"; assert_calls
}

REQ_ios_template_3_5_runs_both_linters() {
  new_ios_project
  check lint
  assert_success; assert_calls; [ -z "$(downloads)" ] || fail "SwiftLint is downloaded for no file"
  swift_files App/a.swift "é b.swift" -c.swift .build/ignored.swift
  local files="./-c.swift|App/a.swift|é b.swift" system
  for system in Darwin Linux; do
    export FAKE_SYSTEM="$system" FAKE_MACHINE=x86_64 SWIFT_FORMAT_EXIT=0 SWIFTLINT_EXIT=0
    local swift_format="xcrun|swift-format"; [ "$system" = Darwin ] || swift_format="swift|format"
    rm -rf "$P/.build/tools"; : > "$CALLS"
    check lint
    assert_success; assert_calls "$swift_format|lint|--strict|$files" "swiftlint|$LINT|$files"
    export SWIFT_FORMAT_EXIT=1; : > "$CALLS"; check lint
    assert_failure; assert_calls "$swift_format|lint|--strict|$files" "swiftlint|$LINT|$files"
    export SWIFT_FORMAT_EXIT=0 SWIFTLINT_EXIT=2; : > "$CALLS"; check lint
    assert_failure; assert_calls "$swift_format|lint|--strict|$files" "swiftlint|$LINT|$files"
  done
}

# SwiftLint reads .swiftlint.yml in the current directory.
REQ_ios_template_3_5_lints_the_project_from_any_directory() {
  new_ios_project; swift_files App/a.swift
  STATUS=0; ERR="$(cd "$P/App" && ../scripts/check.sh lint 2>&1)" || STATUS=$?
  assert_success
  assert_calls "xcrun|swift-format|lint|--strict|App/a.swift" "swiftlint|$LINT|App/a.swift"
}

# Without this, a project that is not in a git repository would pass without any check.
REQ_ios_template_3_5_fails_outside_a_git_repository() {
  new_ios_project; swift_files a.swift; rm -rf "$P/.git"
  local command
  for command in lint format; do
    check "$command"
    assert_failure; assert_error "git init"; assert_calls
  done
}

REQ_ios_template_3_6_fast_and_full_run_the_lint() {
  new_ios_project; swift_files a.swift
  local command before; before="$(git -C "$P" status --porcelain)"
  for command in fast full; do
    export SWIFTLINT_EXIT=0; : > "$CALLS"; check "$command"
    assert_success
    grep -q '^xcrun|swift-format|lint|' "$CALLS" && grep -q '^swiftlint|lint|' "$CALLS" || fail "$command: calls: $(cat "$CALLS")"
    export SWIFTLINT_EXIT=2; check "$command"
    assert_failure
  done
  [ "$(git -C "$P" status --porcelain)" = "$before" ] || fail "changed files: $(git -C "$P" status --porcelain)"
}

REQ_ios_template_3_11_says_what_is_missing() {
  new_ios_project; swift_files a.swift
  local failure command
  for failure in offline refused; do
    export CURL_FAILURE="$failure"; : > "$CALLS"; check lint
    assert_failure; assert_error "SwiftLint 0.65.1"; assert_error "$RELEASE/portable_swiftlint.zip"; assert_error network
    assert_calls "xcrun|swift-format|lint|--strict|a.swift"
  done
  export CURL_FAILURE="" SWIFT_FORMAT_MISSING=1
  for command in "format a.swift" format lint; do
    export FAKE_SYSTEM=Darwin; check $command # unquoted: a command and its argument
    assert_failure; assert_error Xcode; assert_error xcode-select
    export FAKE_SYSTEM=Linux FAKE_MACHINE=x86_64; check $command
    assert_failure; assert_error "Swift 6"; assert_error swift.org
    ! printf '%s' "$ERR" | grep -q Xcode || fail "Xcode on Linux: $ERR"
  done
}

# The git of macOS is a part of Xcode too: without Xcode, it fails before swift-format does.
REQ_ios_template_3_11_says_that_git_is_missing() {
  new_ios_project; swift_files a.swift
  printf '#!/bin/sh\necho "xcrun: error: invalid active developer path" >&2\nexit 1\n' > "$FAKES/git"; chmod +x "$FAKES/git"
  local command
  for command in format lint; do
    check "$command"
    assert_failure; assert_error "git cannot be started"; assert_error Xcode; assert_error xcode-select; assert_calls
    ! printf '%s' "$ERR" | grep -qF "git init" || fail "the repository is not the reason: $ERR"
  done
}

# An argument that is ignored hides a mistake: "lint App/a.swift" would check the whole project.
REQ_ios_template_3_12_refuses_a_wrong_call() {
  new_ios_project; swift_files x
  local call
  for call in "" other "lint x" "fast x" "full x" "env x"; do
    check $call # unquoted: a command and its argument, or nothing
    [ "$STATUS" = 2 ] || fail "$call: status $STATUS: $OUT $ERR"
    assert_error "Usage: scripts/check.sh"
    [ -z "$OUT" ] || fail "$call: output: $OUT"
    case "$call" in
      other) assert_error "unknown command: other" ;;
      *x) assert_error "${call% x} takes no argument: x" ;;
    esac
  done
  check lint ""
  [ "$STATUS" = 2 ] || fail "an empty argument: status $STATUS: $OUT $ERR"
  [ ! -s "$CALLS" ] || fail "calls: $(cat "$CALLS")"
}

REQ_ios_template_3_13_pins_swiftlint() {
  new_ios_project; swift_files a.swift
  local system file installed="$P/.build/tools/swiftlint-0.65.1/swiftlint"
  for system in "Darwin arm64 portable_swiftlint.zip" "Darwin x86_64 portable_swiftlint.zip" \
    "Linux x86_64 swiftlint_linux_amd64.zip"; do
    file="${system##* }"; export FAKE_SYSTEM="${system%% *}" FAKE_MACHINE=x86_64
    case "$system" in *arm64*) FAKE_MACHINE=arm64 ;; esac
    rm -rf "$P/.build"; : > "$CALLS"
    check lint
    assert_success; [ -x "$installed" ] || fail "$system: SwiftLint is not installed"
    [ "$(downloads | wc -l | tr -d ' ')" = 1 ] || fail "$system: downloads: $(downloads)"
    downloads | grep -qF "|$RELEASE/$file|" || fail "$system: downloads: $(downloads)"
    local option
    for option in --fail --location --silent --show-error --connect-timeout; do
      downloads | grep -qF -e "|$option|" || fail "no $option: $(downloads)"
    done
    check lint
    assert_success; [ "$(downloads | wc -l | tr -d ' ')" = 1 ] || fail "$system: downloaded again"
    [ "$(ls -A "$P/.build/tools")" = swiftlint-0.65.1 ] || fail "$system: left over: $(ls -A "$P/.build/tools")"
  done
}

REQ_ios_template_3_13_refuses_a_wrong_checksum() {
  new_ios_project; swift_files a.swift; export ARCHIVE="another file"
  check lint
  assert_failure; assert_error checksum; assert_error "$RELEASE/portable_swiftlint.zip"
  ! grep -q '^unzip|' "$CALLS" || fail "the file is unpacked"
  [ -z "$(find "$P/.build/tools" -type f)" ] || fail "left over: $(find "$P/.build/tools" -type f)"
  ! grep -q '^swiftlint|' "$CALLS" || fail "SwiftLint was started"
}

REQ_ios_template_3_13_does_not_use_half_a_download() {
  local failure
  for failure in cut killed; do
    new_ios_project; swift_files a.swift; export CURL_FAILURE="$failure"
    check lint
    assert_failure; ! grep -q '^swiftlint|' "$CALLS" || fail "$failure: SwiftLint was started"
    [ ! -e "$P/.build/tools/swiftlint-0.65.1/swiftlint" ] || fail "$failure: SwiftLint is installed"
    export CURL_FAILURE=""; : > "$CALLS"; check lint
    assert_success; [ -n "$(downloads)" ] || fail "$failure: no new download"
    assert_calls "xcrun|swift-format|lint|--strict|a.swift" "swiftlint|$LINT|a.swift"
  done
}

REQ_ios_template_3_13_refuses_an_unknown_system() {
  new_ios_project; swift_files a.swift; export FAKE_SYSTEM=Linux FAKE_MACHINE=aarch64
  check lint
  assert_failure; assert_error "Linux aarch64"; assert_error SwiftLint; [ -z "$(downloads)" ] || fail "$(downloads)"
}

REQ_ios_template_3_13_env_prints_the_version_of_swiftlint() {
  new_ios_project; check env
  assert_success; printf '%s\n' "$OUT" | grep -qxF SWIFTLINT=0.65.1 || fail "output: $OUT"
  [ -z "$(downloads)" ] && [ ! -e "$P/.build" ] || fail "env installs SwiftLint"
}

REQ_ios_template_3_5_is_executable_in_a_generated_project() {
  local p; p="$(new_project)"; render_ios "$p" || fail "no project"
  [ -x "$p/scripts/check.sh" ] || fail "scripts/check.sh is not executable"
  cmp "$SCRIPT" "$p/scripts/check.sh" || fail "Copier changes the script"
}

run_case REQ_ios_template_3_1_formats_the_given_files
run_case REQ_ios_template_3_1_finds_the_files_from_any_directory
run_case REQ_ios_template_3_2_ignores_other_files
run_case REQ_ios_template_3_3_formats_every_file
run_case REQ_ios_template_3_3_works_in_a_git_worktree
run_case REQ_ios_template_3_4_names_a_file_that_cannot_be_formatted
run_case REQ_ios_template_3_5_runs_both_linters
run_case REQ_ios_template_3_5_lints_the_project_from_any_directory
run_case REQ_ios_template_3_5_fails_outside_a_git_repository
run_case REQ_ios_template_3_6_fast_and_full_run_the_lint
run_case REQ_ios_template_3_11_says_what_is_missing
run_case REQ_ios_template_3_11_says_that_git_is_missing
run_case REQ_ios_template_3_12_refuses_a_wrong_call
run_case REQ_ios_template_3_13_pins_swiftlint
run_case REQ_ios_template_3_13_refuses_a_wrong_checksum
run_case REQ_ios_template_3_13_does_not_use_half_a_download
run_case REQ_ios_template_3_13_refuses_an_unknown_system
run_case REQ_ios_template_3_13_env_prints_the_version_of_swiftlint
need_copier
run_case REQ_ios_template_3_5_is_executable_in_a_generated_project
finish
