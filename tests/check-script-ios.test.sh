#!/usr/bin/env bash
# Tests for the check script of generated iOS projects, with fake tools: no Xcode, no network.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/project/ios/scripts/check.sh"
RELEASE=https://github.com/realm/SwiftLint/releases/download/0.65.1
LINT='lint|--strict|--quiet|--disable-sourcekit|--config|.swiftlint.yml'

# new_ios_project: sets P, a git repository that holds the script, with a space and an accent in its path.
# Every fake tool writes a line per call to CALLS, "tool|argument|argument|", and what it is given to type.
# The calls that only ask something, such as "simctl list", are not written.
# The cases change their answers with the variables exported here.
new_ios_project() {
  isolate_git
  P="$(real "$(new_project)")/été à la mer"
  git init -q -b main "$P"; mkdir "$P/scripts"
  cp -p "$SCRIPT" "$P/scripts/check.sh" || fail "no check script"
  cp "$REPO/project/ios/.gitignore" "$P/.gitignore"
  mkdir "$P/Été 1.xcodeproj"; touch "$P/Été 1.xcodeproj/project.xcproj"
  export FAKES="$P/../fakes" CALLS="$P/../calls"
  export FAKE_SYSTEM=Darwin FAKE_MACHINE=arm64
  export SWIFT_FORMAT_EXIT=0 SWIFT_FORMAT_STDERR="" SWIFT_FORMAT_MISSING="" SWIFTLINT_EXIT=0 CURL_FAILURE="" ARCHIVE=""
  export BAD_TOOL="" BAD_FILE="" XCODE_VERSION=$'Xcode 27.3\nBuild version 27C47' XCODE_EXIT=0
  export BUILD_EXIT=0 BUILD_OUTPUT="" RELEASE_EXIT=0 TEST_EXIT=0 TEST_OUTPUT="" TEST_MODE=""
  export BOOT_EXIT=0 DEPLOYMENT_TARGETS="18.0 18.0" UNINSTALL_EXIT=0 UNINSTALL_MODE=""
  export APPLICATIONS="" # what a build for the tests makes, "<name>|<bundle identifier>" on each line
  export XCCOV_MODE="" # "fails", "ends" (without the word error), "text" (something else than JSON) or "blocks"
  export USER_TEMP="$P/../user temp/" # it holds the lock, never the one of the real checks
  unset CHECK_TEST_TIMEOUT CHECK_PUSHED_COMMITS
  mkdir -p "$FAKES" "$USER_TEMP"; : > "$CALLS"
  export PATH="$FAKES:$PATH"

  cat > "$FAKES/log.inc" <<'FAKE'
log() { { printf '%s|' "$@"; echo; } >> "$CALLS"; }
refuse_input() { local input; input="$(cat)"; [ -z "$input" ] || log input "$input"; }
refuse_lock() { ! { : >&9; } 2> /dev/null || log "the lock is given to" "$@"; }
FAKE
  cat > "$FAKES/uname" <<'FAKE'
#!/usr/bin/env bash
case "${1:-}" in -m) echo "$FAKE_MACHINE" ;; *) echo "$FAKE_SYSTEM" ;; esac
FAKE
  cat > "$FAKES/getconf" <<'FAKE'
#!/usr/bin/env bash
[ "$*" = DARWIN_USER_TEMP_DIR ] && [ "$USER_TEMP" != missing ] || { echo "getconf: no such configuration parameter" >&2; exit 64; }
printf '%s\n' "$USER_TEMP"
FAKE
  # xcrun swift-format and swift format are the same program.
  cat > "$FAKES/swift-format.inc" <<'FAKE'
. "$FAKES/log.inc"
if [ -n "$SWIFT_FORMAT_MISSING" ]; then echo "unable to find utility" >&2; exit 72; fi
case "$*" in *--find* | *--version*) exit 0 ;; esac # a question, which reads no file
log "$(basename "$0")" "$@"; refuse_input
case "$BAD_TOOL|$*" in "swift-format|"*"$BAD_FILE"*) exit 1 ;; esac
[ -z "$SWIFT_FORMAT_STDERR" ] || printf '%s\n' "$SWIFT_FORMAT_STDERR" >&2
exit "$SWIFT_FORMAT_EXIT"
FAKE
  printf '#!/usr/bin/env bash\n. "$FAKES/swift-format.inc"\n' > "$FAKES/swift"
  cat > "$FAKES/xcrun" <<'FAKE'
#!/usr/bin/env bash
case "${1:-}" in simctl | xcresulttool | xccov) tool="$1"; shift; . "$FAKES/$tool.inc" ;; *) . "$FAKES/swift-format.inc" ;; esac
FAKE
  # plutil is a tool of macOS. The Info.plist of a fake application holds only its identifier.
  cat > "$FAKES/plutil" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
refuse_input; refuse_lock plutil
[ "$#" = 6 ] && [ "$1 $2 $3 $4 $5" = "-extract CFBundleIdentifier raw -o -" ] && cat "$6"
FAKE
  # The devices are in a file that the calls change, as the real ones do.
  cat > "$FAKES/simctl.inc" <<'FAKE'
. "$FAKES/log.inc"
case "$*" in "list runtimes --json" | "list devices --json") cat "$FAKES/$2.json"; exit ;; esac
log simctl "$@"; refuse_input
change_devices() { jq "$@" "$FAKES/devices.json" > "$FAKES/devices.new" && mv "$FAKES/devices.new" "$FAKES/devices.json"; }
case "$1" in
  create) change_devices --arg name "$2" --arg runtime "$4" \
    '.devices[$runtime] += [{name: $name, udid: "CREATED", isAvailable: true}]' && echo CREATED ;;
  bootstatus) exit "$BOOT_EXIT" ;;
  shutdown) # the file tells that the tests were still running
    if [ -s "$FAKES/pids" ] && kill -0 "$(head -n 1 "$FAKES/pids")" 2> /dev/null; then touch "$FAKES/shutdown-first"; fi ;;
  uninstall) refuse_lock simctl uninstall
    if [ "$UNINSTALL_MODE" = blocks ]; then sleep 60 & printf '%s\n' "$$" "$!" > "$FAKES/pids"; wait; fi
    [ "$UNINSTALL_EXIT" = 0 ] || echo "the simulator refuses" >&2
    exit "$UNINSTALL_EXIT" ;;
  delete) change_devices --arg id "$2" '.devices[] |= map(select(.udid != $id))' ;;
esac
FAKE
  cat > "$FAKES/xcresulttool.inc" <<'FAKE'
[ -d .build/tests.xcresult ] || exit 1
case "$*" in
  "get test-results summary --path .build/tests.xcresult") cat "$FAKES/summary.json" ;;
  "get test-results tests --path .build/tests.xcresult") . "$FAKES/log.inc"; refuse_lock xcresulttool; cat "$FAKES/results.json" ;;
  *) exit 1 ;;
esac
FAKE
  # The real one writes accents as a letter and a mark, and the paths of macOS without /private. Linux takes these
  # two forms for two files.
  cat > "$FAKES/xccov.inc" <<'FAKE'
. "$FAKES/log.inc"
log xccov "$@"; refuse_input; refuse_lock xccov
[ "$*" = "view --archive --json .build/tests.xcresult" ] && [ -d .build/tests.xcresult ] || exit 1
case "$XCCOV_MODE" in
  fails) printf '%s\n' "warning: harmless" "Error: Failed to load coverage archive" "second line" >&2; exit 1 ;;
  ends) printf '%s\n' "warning: harmless" "Cannot open the archive" "" >&2; exit 1 ;;
  text) echo "no result"; exit ;;
  blocks) trap '' TERM; sleep 60 & printf '%s\n' "$$" "$!" > "$FAKES/pids"; wait ;;
esac
root="${XCCOV_ROOT:-$PWD}"
jq --arg root "${root#/private}" 'with_entries(if .key[:1] == "/" then . else .key |= "\($root)/\(.)" end)' "$FAKES/coverage.json" |
  if [ "$(/usr/bin/uname -s 2> /dev/null)" = Darwin ]; then
    PATH="${PATH#"$FAKES:"}" ruby -e 'print STDIN.read.force_encoding("UTF-8").unicode_normalize(:nfd)' # it starts xcrun
  else
    cat
  fi
FAKE
  echo '{}' > "$FAKES/coverage.json"; echo '{"testNodes": []}' > "$FAKES/results.json"
  set_runtimes "iOS 27.3"; set_devices "iOS 27.3|Harness tests|HARNESS"
  # TEST_MODE: "blocks" never ends; "deaf" does not either and ignores SIGTERM, nor does "readonly", which makes
  # .build read-only; "waits" ends when the file released exists; "leaves" leaves a process behind. All but
  # "waits" write their processes to the file pids.
  cat > "$FAKES/xcodebuild" <<'FAKE'
#!/usr/bin/env bash
. "$FAKES/log.inc"
if [ "$*" = -version ]; then printf '%s\n' "$XCODE_VERSION"; exit "$XCODE_EXIT"; fi
case "$*" in "-showBuildSettings build-for-testing -project "*" -scheme "*" -json")
  [ -n "$DEPLOYMENT_TARGETS" ] || { echo "xcodebuild: error: unknown" >&2; exit 74; }
  printf '%s\n' $DEPLOYMENT_TARGETS | jq -R '{target: "T", buildSettings: {IPHONEOS_DEPLOYMENT_TARGET: .}}' | jq -s .; exit ;;
esac
log xcodebuild "$@"; refuse_input
case "$1" in
  build-for-testing)
    while IFS='|' read -r name identifier; do
      [ -n "$name" ] || continue
      mkdir -p ".build/DerivedData/Build/Products/Debug-iphonesimulator/$name.app"
      echo "$identifier" > ".build/DerivedData/Build/Products/Debug-iphonesimulator/$name.app/Info.plist"
    done <<< "$APPLICATIONS"
    printf '%s\n' "$BUILD_OUTPUT"; exit "$BUILD_EXIT" ;;
  build) printf '%s\n' "$BUILD_OUTPUT"; exit "$RELEASE_EXIT" ;;
esac
if [ -e .build/tests.xcresult ]; then echo "Existing file at -resultBundlePath"; exit 64; fi
mkdir .build/tests.xcresult
printf '%s\n' "$TEST_OUTPUT"
case "$TEST_MODE" in
  blocks | deaf | readonly)
    [ "$TEST_MODE" != deaf ] || trap '' TERM
    [ "$TEST_MODE" != readonly ] || chmod 555 .build
    sleep 60 & printf '%s\n' "$$" "$!" > "$FAKES/pids"; wait ;;
  waits) : > "$FAKES/started"; i=0 # not for ever after a failed case
    until [ -e "$FAKES/released" ] || [ "$i" -gt 600 ]; do sleep 0.1; i=$((i + 1)); done ;;
  leaves) sleep 60 & echo "$!" > "$FAKES/pids" ;;
esac
exit "$TEST_EXIT"
FAKE
  # lockf is a tool of macOS. With a descriptor, flock of Linux locks in the same way.
  command -v lockf > /dev/null || cat > "$FAKES/lockf" <<'FAKE'
#!/usr/bin/env bash
case "$*" in "-s -t 0 9") exec flock -n -E 75 9 ;; "-s 9") exec flock 9 ;; *) exit 64 ;; esac
FAKE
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
case "$BAD_TOOL|$*" in "swiftlint|"*"$BAD_FILE"*) exit 2 ;; esac
exit "$SWIFTLINT_EXIT"
FAKE
  chmod +x "$FAKES"/*
}

# set_runtimes "<platform> <version>[|<suffix of the identifier>|<unavailable>]" ...: the runtimes of the Mac,
# each with an iPad, then two iPhones
set_runtimes() {
  local runtime
  for runtime in "$@"; do printf '%s\n' "$runtime"; done | jq -R 'split("|") as $r | ($r[0] | split(" ")) as [$platform, $version] | {
    name: $r[0], platform: $platform, version: $version, isAvailable: ($r[2] == null),
    identifier: ("runtime." + ($r[0] | gsub("[ .]"; "-")) + ($r[1] // "")),
    supportedDeviceTypes: (if $platform == "iOS" then ["iPad A", "iPhone B", "iPhone C"] else ["TV"] end | map({
      name: ., identifier: ("type." + gsub(" "; "-")), productFamily: split(" ")[0]}))
  }' | jq -s '{runtimes: .}' > "$FAKES/runtimes.json"
}

set_devices() { # set_devices "<runtime>|<name>|<identifier>" ...
  local device
  for device in "$@"; do printf '%s\n' "$device"; done | jq -R 'split("|")' | jq -s 'reduce .[] as [$runtime, $name, $id]
    ({devices: {}}; .devices["runtime." + ($runtime | gsub("[ .]"; "-"))] += [{name: $name, udid: $id, isAvailable: true}])
  ' > "$FAKES/devices.json"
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

# use_sonar: the project chose Sonar, and has an application file with an accent and a test file
use_sonar() {
  touch "$P/sonar-project.properties"
  swift_files "App/É t.swift"
  printf 'import Testing\n\nstruct ItemTests {\n    @Test("adds an item")\n    func adds() {}\n}\n' > "$P/ItemTests.swift"
  echo '{"App/É t.swift": [{"line": 1, "isExecutable": false}, {"line": 8, "isExecutable": true, "executionCount": 3},
    {"line": 9, "isExecutable": true, "executionCount": 0}]}' > "$FAKES/coverage.json"
  set_results "Passed|ItemTests/adds()|adds an item|0.0412"
}

set_results() { # set_results "<result>|<identifier>|<name>|<seconds, or nothing>" ...: the tests that Xcode ran
  local test
  for test in "$@"; do printf '%s\n' "$test"; done | jq -R 'split("|") | {
    nodeType: "Test Case", result: .[0], nodeIdentifier: .[1], name: .[2], children: [{nodeType: "Arguments", name: "1", result: "Passed"}]
  } + if .[3] == "" then {} else {durationInSeconds: (.[3] | tonumber), duration: "0,01s"} end' |
    jq -s '{devices: [{deviceName: "Mac of Jane", deviceId: "JANE"}], testNodes: [{nodeType: "Test Plan", name: "P", result: "Passed",
      children: [{nodeType: "Unit test bundle", name: "B", result: "Passed", children: [{nodeType: "Test Suite", name: "S", children: .}]}]}]}' \
      > "$FAKES/results.json"
}

blob() { git -C "$P" hash-object -- "$P/$1"; }

assert_coverage() { # assert_coverage <jq filter> <expected compact JSON>: what the file of the coverage holds
  local value; value="$(jq -Sc "$1" "$P/.build/coverage.json" 2>&1)" || fail "no coverage: $value $ERR"
  [ "$value" = "$2" ] || fail "$1 is $value
wanted: $2"
}
assert_no_coverage() {
  local left; left="$(cd "$P" && ls -d .build/coverage* 2> /dev/null)"; [ -z "$left" ] || fail "left: $left"
}
assert_placed() { # assert_placed <unplaced> ["<file>|<name>" ...]: the tests that the coverage holds, in their files
  local unplaced="$1" got; shift
  got="$(jq -r '.tests[] | "\(.file)|\(.name)"' "$P/.build/coverage.json")" || fail "no coverage: $ERR"
  [ "$got" = "$(printf '%s\n' "$@")" ] || fail "tests: $got"
  assert_coverage .unplaced "$unplaced"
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

# assert_builds [call ...]: Xcode and the simulators received these calls, in this order
assert_builds() {
  local want="" got; got="$(grep -E '^(xcodebuild|simctl)\|' "$CALLS")"
  [ "$#" = 0 ] || want="$(printf '%s|\n' "$@")"
  [ "$got" = "$want" ] || fail "calls: $got
wanted: $want"
}
use_calls() { # use_calls <identifier of the simulator> [project]: sets BUILD, BOOT, TEST and RELEASE_BUILD
  local options="-project|${2:-Été 1}.xcodeproj|-scheme|${2:-Été 1}"
  local simulator="$options|-destination|platform=iOS Simulator,id=$1|-derivedDataPath|.build/DerivedData"
  BUILD="xcodebuild|build-for-testing|$simulator|-quiet"
  BOOT="simctl|bootstatus|$1|-b"
  TEST="xcodebuild|test-without-building|$simulator|-parallel-testing-enabled|NO|-resultBundlePath|.build/tests.xcresult|-quiet"
  RELEASE_BUILD="xcodebuild|build|$options|-configuration|Release|-destination|generic/platform=iOS|-derivedDataPath|.build/DerivedData|CODE_SIGNING_ALLOWED=NO|-quiet"
}

start_check() { # start_check [argument ...]: runs the script in the background, in a process group; sets CHECK
  set -m; (cd "$P" && exec ./scripts/check.sh "$@") < /dev/null > /dev/null 2> "$P/../stderr" & CHECK=$!; set +m
}
end_check() { # end_check: waits for the script of start_check; sets ERR and STATUS
  STATUS=0; wait "$CHECK" 2> /dev/null || STATUS=$?; OUT=""; ERR="$(cat "$P/../stderr")"
}
wait_until() { # wait_until <command> ...: until the command succeeds, a minute at most: the runners of the CI are slow
  local i=0
  until "$@" 2> /dev/null; do [ "$i" -lt 600 ] || fail "waited too long for: $*"; sleep 0.1; i=$((i + 1)); done
}
assert_no_process() { # none of the processes written to the file pids is alive
  local pid; [ -s "$FAKES/pids" ] || fail "the tests never started"
  while read -r pid; do ! kill -0 "$pid" 2> /dev/null || fail "process $pid is still running"; done < "$FAKES/pids"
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
  check format a.swift "b é.swift"
  assert_failure; assert_error "failed for at least one of these files: $P/a.swift $P/b é.swift"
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

REQ_ios_template_3_5_says_what_corrects_the_lint() {
  new_ios_project; swift_files a.swift
  local layout='check.sh: swift-format refused files. "scripts/check.sh format" corrects the layout; correct by hand what it leaves.'
  local rules='check.sh: SwiftLint refused files. Correct by hand what it reports.'
  check lint; assert_success; [ -z "$OUT$ERR" ] || fail "output: $OUT $ERR"
  export SWIFT_FORMAT_EXIT=1 SWIFT_FORMAT_STDERR="a.swift:1:1: error: [Indentation]"; check lint
  assert_failure; [ "$ERR" = "$SWIFT_FORMAT_STDERR
$layout" ] || fail "swift-format: $ERR"
  export SWIFTLINT_EXIT=2; check lint
  assert_failure; [ "$ERR" = "$SWIFT_FORMAT_STDERR
$layout
$rules" ] || fail "both: $ERR"
  export SWIFT_FORMAT_EXIT=0 SWIFT_FORMAT_STDERR=""; check lint
  assert_failure; [ "$ERR" = "$rules" ] || fail "SwiftLint: $ERR"
  check fast
  assert_failure; [ "$ERR" = "$rules" ] || fail "fast: $ERR"
  # A tool that is missing refused nothing.
  rm -rf "$P/.build/tools"; export SWIFT_FORMAT_MISSING=1 CURL_FAILURE=offline; check lint
  assert_failure; assert_error "swift-format was not found"; assert_error "could not be downloaded"
  case "$ERR" in *"refused files"*) fail "missing tools: $ERR" ;; esac
}

# With thousands of files, xargs starts a tool several times: the last status is not the only one that counts.
REQ_ios_template_3_5_keeps_the_failure_of_the_first_files() {
  new_ios_project; (cd "$P" && touch a-long-enough-name-to-fill-a-command-line-{10000..16000}.swift)
  export BAD_FILE=line-10000.swift
  for BAD_TOOL in swift-format swiftlint; do
    export BAD_TOOL; : > "$CALLS"; check lint
    assert_failure
    [ "$(grep -cE "(^|\|)$BAD_TOOL\|lint\|" "$CALLS")" -gt 1 ] || fail "$BAD_TOOL was started only once"
    ! grep -E "(^|\|)$BAD_TOOL\|lint\|" "$CALLS" | tail -n 1 | grep -qF "$BAD_FILE" || fail "the last call has the file"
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

REQ_ios_template_3_6_builds_and_tests_on_the_simulator() {
  new_ios_project; use_calls HARNESS
  check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"; [ -z "$OUT$ERR" ] || fail "output: $OUT $ERR"
  # The bundle of the previous run is replaced.
  : > "$CALLS"; export TEST_EXIT=65; check fast
  assert_failure; assert_builds "$BUILD" "$BOOT" "$TEST"
  : > "$CALLS"; export TEST_EXIT=0 BUILD_EXIT=65; check fast
  assert_failure; assert_builds "$BUILD"
}

# The output is the one of Xcode 27.3 for an error, with the command shortened.
REQ_ios_template_3_6_shows_the_errors_of_the_compiler() {
  new_ios_project; export BUILD_EXIT=65
  BUILD_OUTPUT="$P/App/a.swift:3:12: error: cannot find 'nothing' in scope
3 |     nothing()
Failed frontend command:
/Applications/Xcode.app/swift-frontend -frontend $(printf 'x%.0s' {1..3000})
ld: symbol(s) not found for architecture arm64"
  check fast
  assert_failure; assert_error "$P/App/a.swift:3:12: error: cannot find 'nothing' in scope"; assert_error "3 |     nothing()"
  assert_error "symbol(s) not found"
  case "$ERR" in *frontend*) fail "the command of the compiler is shown: $ERR" ;; esac
}

REQ_ios_template_3_6_shows_the_reason_of_a_failed_test() {
  new_ios_project; export TEST_EXIT=65 TEST_OUTPUT="** TEST EXECUTE FAILED **"
  cat > "$FAKES/summary.json" <<'JSON'
{"result": "Failed", "testFailures": [
  {"testName": "REQ-x-1.1 adds", "testIdentifierString": "SumTests/adds()", "failureText": "Expectation failed: 1 + 1 == 3\nthe sum is \\ wrong"},
  {"testName": "two()", "testIdentifierString": "SumTests/two()", "failureText": "Caught error: é"}
]}
JSON
  check fast
  assert_failure
  local text
  for text in "REQ-x-1.1 adds" "SumTests/adds()" "Expectation failed: 1 + 1 == 3" 'the sum is \ wrong' "SumTests/two()" "Caught error: é"; do
    assert_error "$text"
  done
  echo '{"testFailures": []}' > "$FAKES/summary.json"; check fast
  assert_failure; assert_error "** TEST EXECUTE FAILED **"
  rm "$FAKES/summary.json"; check fast
  assert_failure; assert_error "** TEST EXECUTE FAILED **"
}

REQ_ios_template_3_6_needs_one_xcode_project() {
  new_ios_project; mkdir "$P/Other.xcodeproj"; check fast
  assert_failure; assert_error "Été 1.xcodeproj"; assert_error "Other.xcodeproj"; assert_builds
  rm -r "$P/Other.xcodeproj" "$P/Été 1.xcodeproj"; check fast
  assert_failure; assert_error "no .xcodeproj"; assert_error "$P"; assert_builds
}

REQ_ios_template_3_6_runs_one_check_at_a_time() {
  new_ios_project; export TEST_MODE=waits
  start_check fast; wait_until [ -e "$FAKES/started" ]
  local first="$CHECK" first_error="$P/../stderr" first_calls
  first_calls="$(cat "$CALLS")"
  # Another project, in a session that has another TMPDIR.
  mkdir "$P/../../other"; cp -R "$P" "$P/../../other/Autre"
  local P="$P/../../other/Autre"; mv "$P/Été 1.xcodeproj" "$P/Other.xcodeproj"
  mkdir "$P/../tmp"; TMPDIR="$P/../tmp" start_check fast; wait_until grep -qi wait "$P/../stderr"; sleep 0.5
  [ "$(cat "$CALLS")" = "$first_calls" ] || fail "started before the end of the first one: $(cat "$CALLS")"
  touch "$FAKES/released"; end_check; assert_success
  STATUS=0; wait "$first" || STATUS=$?; ERR="$(cat "$first_error")"; assert_success; [ -z "$ERR" ] || fail "$ERR"
  use_calls HARNESS; first_calls="$BUILD|
$BOOT|
$TEST"; use_calls HARNESS Other
  assert_builds "$first_calls" "$BUILD" "$BOOT" "$TEST"
}

# The tests run inside the application. The one of another run, branch or project left its data on the simulator, and
# the application that cannot read them stops before the tests begin.
REQ_ios_template_3_6_tests_without_the_data_of_a_previous_run() {
  new_ios_project; use_calls HARNESS; export APPLICATIONS="Été 1|com.example.été
-1 app|com.example.other"
  mkdir -p "$P/.build/DerivedData/Build/Products/Release-iphoneos/Été 1.app"
  local clean="simctl|uninstall|HARNESS|com.example.other|
simctl|uninstall|HARNESS|com.example.été"
  check fast
  assert_success; assert_calls "$BUILD" "$BOOT" "$clean" "$TEST"; [ -z "$OUT$ERR" ] || fail "output: $OUT $ERR"
}

REQ_ios_template_3_6_keeps_the_result_when_the_data_stay() {
  new_ios_project; use_calls HARNESS; export APPLICATIONS="Été 1|com.example.app"
  local clean="simctl|uninstall|HARNESS|com.example.app"
  echo '{"testFailures": [{"testName": "adds", "testIdentifierString": "adds()", "failureText": "wrong"}]}' > "$FAKES/summary.json"
  export UNINSTALL_EXIT=1; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$clean" "$TEST"
  assert_error "the simulator refuses"; assert_error "Été 1.app"
  export TEST_EXIT=65; check fast
  assert_failure; assert_error "Été 1.app"; assert_error "adds [adds()]"
  # An application whose Info.plist cannot be read.
  export UNINSTALL_EXIT=0 TEST_EXIT=0; rm "$FAKES/plutil"; printf '#!/bin/sh\nexit 1\n' > "$FAKES/plutil"; chmod +x "$FAKES/plutil"
  : > "$CALLS"; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"; assert_error "Été 1.app"
}

# Xcode starts services that stay. A script that is killed cannot stop its own processes either.
REQ_ios_template_3_6_gives_the_lock_to_no_other_process() {
  new_ios_project; export TEST_MODE=leaves; check fast
  assert_success; local left; left="$(cat "$FAKES/pids")"; kill -0 "$left" || fail "no process was left"
  export TEST_MODE=; check fast
  kill "$left"; assert_success; [ -z "$ERR" ] || fail "waited for a process that was left: $ERR"
}

# The tests of a script that was killed would disturb the next run: they end long before their time limit. The
# simulator that they leave blocks the next tests until it is started again.
REQ_ios_template_3_6_is_not_disturbed_by_a_killed_run() {
  new_ios_project; use_calls HARNESS; export TEST_MODE=blocks
  start_check fast; wait_until [ -s "$FAKES/pids" ]; kill -KILL "$CHECK"; end_check
  SECONDS=0; : > "$CALLS"; export TEST_MODE=waits CHECK_TEST_TIMEOUT=60
  start_check fast; wait_until [ -e "$FAKES/started" ]; wait_until assert_no_process_quietly
  touch "$FAKES/released"; end_check
  [ "$SECONDS" -lt 50 ] || fail "the tests of the killed script went on for $SECONDS seconds"
  assert_success; assert_error "started again"
  case "$ERR" in *waits*) fail "waited for a script that was killed: $ERR" ;; esac
  assert_builds "simctl|shutdown|HARNESS" "$BUILD" "$BOOT" "$TEST"
  : > "$CALLS"; export TEST_MODE= TEST_EXIT=65; check fast; check fast # tests that failed have ended
  assert_builds "$BUILD" "$BOOT" "$TEST" "$BUILD" "$BOOT" "$TEST"
}
assert_no_process_quietly() (assert_no_process > /dev/null)

REQ_ios_template_3_6_stops_blocked_tests() {
  new_ios_project; use_calls HARNESS; export CHECK_TEST_TIMEOUT=3
  for TEST_MODE in blocks deaf readonly; do
    export TEST_MODE; rm -f "$FAKES/pids"; : > "$CALLS"; SECONDS=0; check fast; chmod 755 "$P/.build"
    [ "$SECONDS" -lt 30 ] || fail "$TEST_MODE: stopped after $SECONDS seconds"
    assert_failure; assert_error "3 seconds"; assert_error CHECK_TEST_TIMEOUT
    assert_builds "$BUILD" "$BOOT" "$TEST" "simctl|shutdown|HARNESS"; assert_no_process
  done
  export TEST_MODE=; unset CHECK_TEST_TIMEOUT; : > "$CALLS"; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"
  local value
  for value in abc 0 -5 1.5 "1 2"; do
    export CHECK_TEST_TIMEOUT="$value"; : > "$CALLS"; check fast
    assert_failure; assert_error CHECK_TEST_TIMEOUT; assert_error "$value"; assert_calls
  done
}

# The harness stops the whole process group of the script, and a person may stop only the script.
REQ_ios_template_3_6_cleans_up_when_interrupted() {
  new_ios_project; use_calls HARNESS; export TEST_MODE=blocks
  local target
  for target in script group; do
    rm -f "$FAKES/pids"; : > "$CALLS"
    start_check fast; wait_until [ -s "$FAKES/pids" ]
    if [ "$target" = group ]; then kill -TERM -- "-$CHECK"; else kill -TERM "$CHECK"; fi
    end_check
    [ "$STATUS" = 143 ] && [ -z "$ERR" ] || fail "$target: status $STATUS: $ERR"
    assert_no_process; assert_builds "$BUILD" "$BOOT" "$TEST" "simctl|shutdown|HARNESS"
  done
  # A terminal that closes sends a second signal, which ends the script at once. The shutdown must have begun, so
  # it does not wait for the end of the tests.
  export TEST_MODE=deaf; rm -f "$FAKES/pids" "$FAKES/shutdown-first"; : > "$CALLS"
  start_check fast; wait_until [ -s "$FAKES/pids" ]; kill -TERM "$CHECK"
  wait_until [ -e "$FAKES/shutdown-first" ]; kill -HUP "$CHECK" 2> /dev/null; end_check
  xargs kill -KILL < "$FAKES/pids" 2> /dev/null
  assert_builds "$BUILD" "$BOOT" "$TEST" "simctl|shutdown|HARNESS"
  export TEST_MODE=; check fast; assert_success # it may start the simulator again, as after a killed run
  # Before the tests, while the application is uninstalled.
  export UNINSTALL_MODE=blocks APPLICATIONS="Été 1|com.example.app"; rm -f "$FAKES/pids"; : > "$CALLS"
  start_check fast; wait_until [ -s "$FAKES/pids" ]; kill -TERM "$CHECK"; end_check
  [ "$STATUS" = 143 ] && [ -z "$ERR" ] || fail "uninstall: status $STATUS: $ERR"
  assert_no_process; assert_builds "$BUILD" "$BOOT" "simctl|uninstall|HARNESS|com.example.app" "simctl|shutdown|HARNESS"
  rm -r "$P/.build/DerivedData"; export UNINSTALL_MODE="" APPLICATIONS=""
  export TEST_MODE=blocks
  # While it waits for the lock, the simulator is the one of the other run.
  rm -f "$FAKES/pids"; : > "$CALLS"; start_check fast; wait_until [ -s "$FAKES/pids" ]
  local first="$CHECK"
  start_check fast; wait_until grep -qi wait "$P/../stderr"; kill -TERM "$CHECK"; end_check
  [ "$STATUS" = 143 ] || fail "waiting: status $STATUS: $ERR"
  assert_builds "$BUILD" "$BOOT" "$TEST"
  while read -r target; do kill -0 "$target" || fail "the tests of the other run were stopped"; done < "$FAKES/pids"
  CHECK="$first"; kill -TERM "$CHECK"; end_check
  export TEST_MODE=; : > "$CALLS"; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"
}

REQ_ios_template_3_6_needs_the_directory_of_the_lock() {
  new_ios_project
  for USER_TEMP in "" missing "$P/absent/"; do
    export USER_TEMP; check fast
    assert_failure; assert_builds
    case "$USER_TEMP" in "$P"*) assert_error "cannot open $P/absent/harness-ios-check.lock" ;; *) assert_error "getconf DARWIN_USER_TEMP_DIR" ;; esac
  done
}

REQ_ios_template_3_7_tests_even_when_the_lint_fails() {
  new_ios_project; swift_files a.swift; use_calls HARNESS; export SWIFTLINT_EXIT=2
  check fast
  assert_failure; assert_builds "$BUILD" "$BOOT" "$TEST"
}

REQ_ios_template_3_10_builds_the_release() {
  new_ios_project; swift_files a.swift; use_calls HARNESS
  check full
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST" "$RELEASE_BUILD"
  export RELEASE_EXIT=65 BUILD_OUTPUT="error: only in the release"; : > "$CALLS"; check full
  assert_failure; assert_error "only in the release"
  export RELEASE_EXIT=0 TEST_EXIT=65; : > "$CALLS"; check full
  assert_failure; assert_builds "$BUILD" "$BOOT" "$TEST"
  export TEST_EXIT=0 SWIFTLINT_EXIT=2; : > "$CALLS"; check full
  assert_failure; assert_builds "$BUILD" "$BOOT" "$TEST"
}

REQ_ios_template_3_11_creates_its_simulator() {
  new_ios_project
  set_runtimes "iOS 27.9" "iOS 27.10|-iPhone19-4" "iOS 27.10" "iOS 28.0||unavailable" "tvOS 28.1" "iOS 27.2"
  local mine="iOS 27.10|Mine|MINE" create="simctl|create|Harness tests|type.iPhone-B|runtime.iOS-27-10"
  set_devices "$mine" "iOS 27.9|iPhone B|OTHER"
  use_calls CREATED; check fast
  assert_success; assert_builds "$create" "$BUILD" "$BOOT" "$TEST"
  : > "$CALLS"; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"
  # An older one, and one of an iOS version that is not installed any more, which has no runtime.
  set_devices "$mine" "iOS 27.9|Harness tests|OLD" "iOS 18.0|Harness tests|OLDER"
  : > "$CALLS"; check fast
  assert_success; assert_builds "simctl|delete|OLD" "simctl|delete|OLDER" "$create" "$BUILD" "$BOOT" "$TEST"
  jq -e '[.devices[][].udid] | sort == ["CREATED", "MINE"]' "$FAKES/devices.json" > /dev/null || fail "$(cat "$FAKES/devices.json")"
}

REQ_ios_template_3_11_says_which_xcode_is_missing() {
  new_ios_project
  local output version command
  export XCODE_EXIT=1
  for output in "xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools)" \
    "xcode-select: error: tool 'xcodebuild' requires Xcode, but active developer directory is a command line tools instance"; do
    export XCODE_VERSION="$output"
    for command in fast full env; do
      check "$command"
      assert_failure; assert_error "$output"; assert_error "Xcode 27.2 or later"; assert_error "xcode-select --switch"; assert_builds
    done
  done
  export XCODE_EXIT=0
  for version in 27.1 26.10 9.4.1; do
    export XCODE_VERSION="Xcode $version"
    for command in fast env; do
      check "$command"
      assert_failure; assert_error "Xcode $version is selected"; assert_error "Xcode 27.2 or later"; assert_error "xcode-select --switch"
      assert_builds
    done
  done
  for version in 27.2 27.10 28.0 100.1.2; do
    export XCODE_VERSION="Xcode $version"; check fast; assert_success
  done
  : > "$CALLS"; set_runtimes "tvOS 27.3" "iOS 27.3||unavailable"
  for command in fast env; do
    check "$command"
    assert_failure; assert_error "xcodebuild -downloadPlatform iOS"; assert_builds
  done
}

REQ_ios_template_3_11_says_how_to_replace_a_damaged_simulator() {
  new_ios_project; use_calls HARNESS; export BOOT_EXIT=1; check fast
  assert_failure; assert_error 'xcrun simctl delete "Harness tests"'; assert_builds "$BUILD" "$BOOT"
}

# When the application needs a newer iOS, xcodebuild refuses to build it. When only the tests do, they fail.
REQ_ios_template_3_11_says_that_the_installed_ios_is_too_old() {
  new_ios_project; echo '{"testFailures": []}' > "$FAKES/summary.json"
  export BUILD_OUTPUT="error: from the build" TEST_OUTPUT="error: from the tests"
  local step
  for step in BUILD_EXIT TEST_EXIT; do
    export BUILD_EXIT=0 TEST_EXIT=0; export "$step=70"
    for DEPLOYMENT_TARGETS in "18.0 27.10" "28 18.0"; do
      export DEPLOYMENT_TARGETS; check fast
      assert_failure; assert_error "needs iOS $(echo ${DEPLOYMENT_TARGETS//18.0/})"; assert_error "27.3"
      assert_error "xcodebuild -downloadPlatform iOS"
    done
    for DEPLOYMENT_TARGETS in "18.0 27.3" "" '$(OTHER)'; do
      export DEPLOYMENT_TARGETS; check fast
      assert_failure; assert_error "error: from the"
      case "$ERR" in *downloadPlatform*) fail "$DEPLOYMENT_TARGETS is not too new: $ERR" ;; esac
    done
  done
  export BUILD_EXIT=0 TEST_EXIT=0 DEPLOYMENT_TARGETS=""; check fast; assert_success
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

REQ_ios_template_3_11_says_which_tool_is_missing() {
  new_ios_project; swift_files a.swift
  local tool missing path; path="$PATH"; mkdir "$P/../bin"
  for tool in bash env git xargs cat grep sed dirname basename mkdir mktemp rm cp chmod mv; do
    ln -s "$(type -P "$tool")" "$P/../bin/$tool"
  done
  for missing in curl unzip shasum; do
    mv "$FAKES/$missing" "$P/../kept"; : > "$CALLS"
    PATH="$FAKES:$P/../bin"; check lint; PATH="$path"
    mv "$P/../kept" "$FAKES/$missing"
    assert_failure; assert_error "SwiftLint 0.65.1"; assert_error "$missing is missing"; [ -z "$(downloads)" ] || fail "$(downloads)"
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

REQ_ios_template_3_13_env_prints_what_the_other_commands_use() {
  new_ios_project; set_runtimes "iOS 27.9" "iOS 27.10"; set_devices; check env
  assert_success; [ "$OUT" = "XCODE=27.3
SIMULATOR=27.10
SWIFTLINT=0.65.1" ] || fail "output: $OUT"
  assert_calls; [ ! -e "$P/.build" ] && [ -z "$(ls -A "$USER_TEMP")" ] || fail "env creates something"
}

REQ_ios_template_7_2_refuses_what_is_not_pushed() {
  new_ios_project; swift_files App/a.swift "App/é b.swift"; commit_all "$P" one
  local old head; old="$(git -C "$P" rev-parse HEAD)"
  git -C "$P" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two; head="$(git -C "$P" rev-parse HEAD)"
  export CHECK_PUSHED_COMMITS
  for CHECK_PUSHED_COMMITS in "$old" "$head $old" "$old $head"; do
    check fast; assert_failure; assert_error "$old"; assert_calls; [ -z "$(downloads)" ] || fail "$(downloads)"
  done
  CHECK_PUSHED_COMMITS="$head"
  # Whatever the settings of the user hide.
  git -C "$P" config status.showUntrackedFiles no; git -C "$P" config core.quotePath true
  echo "let value = 2" > "$P/App/é b.swift"; check fast
  assert_failure; assert_error "App/é b.swift"; assert_calls
  git -C "$P" add -A; check fast
  assert_failure; assert_error "App/é b.swift"; assert_calls
  git -C "$P" reset -q --hard; mkdir "$P/App/New"; echo x > "$P/App/New/c.swift"; check fast
  assert_failure; assert_error "App/New/c.swift"; assert_calls
  rm -r "$P/App/New"
  git -C "$P" config core.fileMode false; chmod +x "$P/App/a.swift"; check fast
  assert_failure; assert_error "App/a.swift"; assert_calls
  chmod -x "$P/App/a.swift"
  local option
  for option in assume-unchanged skip-worktree; do
    git -C "$P" update-index "--$option" "App/é b.swift"; check fast
    assert_failure; assert_error "App/é b.swift"; assert_error "--no-$option"; assert_calls
    git -C "$P" update-index "--no-$option" "App/é b.swift"
  done
  mkdir "$P/App/New"; echo x > "$P/App/New/c.swift"
  CHECK_PUSHED_COMMITS=""; check fast; assert_success # not a push
  unset CHECK_PUSHED_COMMITS; check fast; assert_success
  rm -r "$P/App/New"; swift_files .build/ignored.swift; use_calls HARNESS; : > "$CALLS"
  export CHECK_PUSHED_COMMITS="$head"; check fast
  assert_success; assert_builds "$BUILD" "$BOOT" "$TEST"
  git -C "$P" checkout -q --detach; check full; assert_success
  printf 'broken' > "$P/.git/index"; check fast
  assert_failure # git cannot tell
}

REQ_sonar_5_1_measures_the_coverage_of_the_tests() {
  new_ios_project; use_sonar; commit_all "$P" files
  # Without code that runs, so that Xcode does not name it. New, ignored, generated, and outside the project under the same name.
  swift_files -Protocol.swift App/New.swift .build/Generated.swift "../other/App/É t.swift"; echo Ignored.swift >> "$P/.gitignore"; swift_files Ignored.swift
  jq --arg other "$P/../other/App/É t.swift" '. + {
    "App/New.swift": [{line: 1, isExecutable: true, executionCount: 1, subranges: []}], "ItemTests.swift": [{line: 1, isExecutable: false}],
    ".build/Generated.swift": ., "Ignored.swift": ., ($other): [{line: 5, isExecutable: true, executionCount: 1}],
    "/gone.swift": [{line: 5, isExecutable: true, executionCount: 1}]}' "$FAKES/coverage.json" > "$FAKES/new.json"
  mv "$FAKES/new.json" "$FAKES/coverage.json"
  local command files
  files="$(jq -nSc --arg a "$(blob "App/É t.swift")" --arg b "$(blob App/New.swift)" --arg c "$(blob ItemTests.swift)" --arg d "$(blob -Protocol.swift)" '
    {"App/É t.swift": {blob: $a, lines: "8:1,9:0"}, "App/New.swift": {blob: $b, lines: "1:1"}, "ItemTests.swift": {blob: $c, lines: ""},
      "-Protocol.swift": {blob: $d, lines: ""}}')"
  for command in fast full; do
    rm -rf "$P/.build/coverage.json"; : > "$CALLS"; check "$command"
    assert_success; [ -z "$ERR" ] || fail "$command: standard error: $ERR"
    use_calls HARNESS
    local options=(); [ "$command" = fast ] || options=("$RELEASE_BUILD") # the release build does not measure
    assert_builds "${BUILD%|-quiet}|-enableCodeCoverage|YES|-quiet" "$BOOT" \
      "${TEST/|-parallel/|-enableCodeCoverage|YES|-parallel}" ${options[@]+"${options[@]}"}
    assert_coverage keys '["files","tests","unplaced","version"]'
    assert_coverage .version 1
    assert_coverage .files "$files"
    assert_coverage .tests "$(jq -nSc --arg blob "$(blob ItemTests.swift)" \
      '[{file: "ItemTests.swift", blob: $blob, name: "adds an item", result: "Passed", ms: 41}]')"
    assert_coverage .unplaced 0
    ! grep -q 'the lock is given to' "$CALLS" || fail "calls: $(cat "$CALLS")"
    rm "$P/.build/coverage.json"; assert_no_coverage # no other file is left
  done
  [ -z "$(git -C "$P" status --porcelain -- .build)" ] || fail "git sees the coverage"
}

REQ_sonar_5_1_gives_each_result_and_duration() {
  new_ios_project; use_sonar
  set_results "Passed|ItemTests/adds()|a|0.00002" "Skipped|ItemTests/adds()|b|" "Expected Failure|ItemTests/adds()|c|1.9996" "Failed|ItemTests/adds()|d|2"
  check fast
  assert_success
  assert_coverage '[.tests[] | [.name, .result, .ms]]' '[["a","Passed",0],["b","Skipped",0],["c","Expected Failure",2000],["d","Failed",2000]]'
}

REQ_sonar_1_3_measures_nothing_without_sonar() {
  new_ios_project; use_sonar; rm "$P/sonar-project.properties"
  check full
  assert_success; [ -z "$OUT$ERR" ] || fail "output: $OUT $ERR"
  use_calls HARNESS; assert_builds "$BUILD" "$BOOT" "$TEST" "$RELEASE_BUILD"
  ! grep -q '^xccov' "$CALLS" || fail "calls: $(cat "$CALLS")"
  assert_no_coverage
}

REQ_sonar_5_2_a_failed_measure_only_warns() {
  new_ios_project; use_sonar
  local mode reason
  while IFS='|' read -r mode reason; do
    export XCCOV_MODE="$mode"; check fast
    assert_success; assert_no_coverage
    [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] || fail "$mode: not one line: $ERR"
    assert_error "the coverage was not measured"; assert_error "$reason"; assert_error "scripts/check.sh fast"
  done <<< "fails|: Error: Failed to load coverage archive. To
ends|: Cannot open the archive. To
text|Invalid"
  export XCCOV_MODE=blocks CHECK_TEST_TIMEOUT=2; SECONDS=0; check fast
  [ "$SECONDS" -lt 30 ] || fail "stopped after $SECONDS seconds"
  assert_success; assert_no_coverage; assert_no_process; assert_error "the coverage was not measured"; assert_error "2 seconds"
  ! grep -q '|shutdown|' "$CALLS" || fail "the simulator is shut down"
  unset CHECK_TEST_TIMEOUT
  # The results of the tests, then a coverage without any file of the project.
  export XCCOV_MODE=""; echo "no result" > "$FAKES/results.json"; check fast
  assert_success; assert_no_coverage; assert_error "the coverage was not measured"
  use_sonar; echo '{"/elsewhere/a.swift": []}' > "$FAKES/coverage.json"; check fast
  assert_success; assert_no_coverage; assert_error "none of the Swift files"
}

REQ_sonar_5_3_holds_no_path_of_the_mac_and_no_code() {
  new_ios_project; use_sonar; ln -s "$P" "$P/../the link"
  local physical="$P" text link
  for link in "$P" "$P/../the link"; do
    # Xcode may name the files by the link or by the directory.
    for XCCOV_ROOT in "$physical" "$physical/../the link"; do
      export XCCOV_ROOT; rm -f "$physical/.build/coverage.json"
      P="$link"; check fast; P="$physical"
      assert_success
      assert_coverage '.files | map_values(.lines)' '{"App/É t.swift":"8:1,9:0","ItemTests.swift":""}'
      assert_coverage '[.. | strings, (objects | keys[]) | select(startswith("/"))]' '[]'
      for text in "$TMP_ROOT" "the link" "à la mer" "$HOME" "$(id -un)" "$(uname -n)" Jane "let value" "@Test"; do
        ! grep -qF -e "$text" "$P/.build/coverage.json" || fail "the coverage holds $text"
      done
    done
  done
}

REQ_sonar_5_5_gives_the_content_that_was_tested() {
  new_ios_project; use_sonar
  local tested; tested="$(blob "App/É t.swift")"
  export TEST_MODE=waits; start_check fast; wait_until test -e "$FAKES/started"
  echo "let value = 2" > "$P/App/É t.swift"; touch "$FAKES/released"; end_check
  assert_success
  assert_coverage '.files["App/É t.swift"].blob' "\"$tested\""
}

REQ_sonar_4_3_places_each_test_in_its_file() {
  new_ios_project; use_sonar; mkdir "$P/Tests é"
  cat > "$P/Tests é/a.swift" <<'SWIFT'
@Suite("A name") struct Plain { @Test func works() {} }
@MainActor final class ClassSuite {
    /// A struct or func of a comment is not one.
    @Test("REQ-1", arguments: [1, 2])
    func works(_ value: Int) {}
    class func make() {}
}
actor ActorSuite: Sendable { @Test func works() async {} }
enum Outer {
    struct Inner {
        struct First {}
        @Test func works() {}
    }
    @Test func last() {}
}
struct Extended {}
struct Generic<Value> { @Test func holds<T>(_ value: T) {} }
struct `A / raw (suite)` { @Test func `is / raw (too)`() {} }
struct CommentedSuite { // the class under test
    @Test("each class has a name") func inlineName() {}
/* The class above /* and the enum below */
struct Commented { func inComment() {} }
*/  @Test func afterComment() {}
    let text = #"""
struct Text {
  func inText() {} """
"""#
    @Test func afterText() {}
    let quotes = [#"a "struct b" \"#, "", "\"func c", "/*", #"""#] // it's "one
    /* struct a */ @Test func afterQuotes() {}
}
@Suite("Every enum value") struct NamedSuite { /* class a */
    @Test("func `a`, // \"b\"", .tags(.a)) func named() {}
}
SWIFT
  cat > "$P/Tests é/b.swift" <<'SWIFT'
extension Extended { @Test func works() {} }
extension Outer.Inner { @Test func works2() {} }
struct Other { struct Inner { @Test func works() {} } }
@Test func free() {}
@Test func `default`() {}
SWIFT
  set_results "Passed|Plain/works()|plain|1" "Passed|ClassSuite/works(_:)|class|1" "Passed|ClassSuite/make()|class method|1" \
    "Passed|ActorSuite/works()|actor|1" "Passed|Outer/Inner/works()|nested|1" "Passed|Outer/last()|after a nested type|1" "Passed|Generic/holds(_:)|generic|1" \
    'Passed|`A / raw (suite)`/`is / raw (too)`()|raw|1' "Passed|Extended/works()|extension|1" \
    "Passed|CommentedSuite/inlineName()|inline|1" "Passed|CommentedSuite/afterComment()|comment|1" \
    "Passed|CommentedSuite/afterText()|text|1" "Passed|CommentedSuite/afterQuotes()|quotes|1" "Passed|NamedSuite/named()|name|1" \
    "Passed|Outer/Inner/works2()|nested extension|1" \
    "Passed|Other/Inner/works()|other nested|1" "Passed|free()|free|1" 'Passed|`default`()|keyword|1' "Passed|default()|keyword 2|1"
  check fast
  assert_success
  assert_placed 0 "Tests é/a.swift|plain" "Tests é/a.swift|class" "Tests é/a.swift|class method" "Tests é/a.swift|actor" \
    "Tests é/a.swift|nested" "Tests é/a.swift|after a nested type" "Tests é/a.swift|generic" "Tests é/a.swift|raw" "Tests é/b.swift|extension" \
    "Tests é/a.swift|inline" "Tests é/a.swift|comment" "Tests é/a.swift|text" "Tests é/a.swift|quotes" "Tests é/a.swift|name" \
    "Tests é/b.swift|nested extension" \
    "Tests é/b.swift|other nested" "Tests é/b.swift|free" "Tests é/b.swift|keyword" "Tests é/b.swift|keyword 2"
  assert_coverage '[.tests[].blob] | unique | length' 2

  # A free function is not a method of the same name. Two files that hold the same suite, and a test that no file holds.
  cp "$P/Tests é/b.swift" "$P/copy.swift"; printf '@Test("A name")\nfunc holds() {}\n' > "$P/free.swift"
  set_results "Passed|holds()|free|1" "Passed|free()|twice|1" "Passed|Other/Inner/works()|twice|1" "Passed|Plain/works()|plain|1" \
    "Passed|Plain/missing()|missing|1"
  check fast
  assert_success
  assert_placed 3 "free.swift|free" "Tests é/a.swift|plain"
}

REQ_sonar_5_1_leaves_no_coverage_of_an_earlier_run() {
  new_ios_project; use_sonar
  local variable
  for variable in TEST_EXIT BUILD_EXIT; do
    check fast; assert_success; assert_coverage .version 1
    mkdir "$P/.build/coverage.AbCdEf" # an interrupted measure
    : > "$CALLS"; export "$variable=65"; check fast; export "$variable=0"
    assert_failure; assert_no_coverage
    ! grep -q '^xccov' "$CALLS" || fail "$variable: failed tests are measured"
  done
}

# The export of the skills opens the Xcode application, and the tests that build generated projects do not
# check the skills: tests/ios/generate.sh must not ask for it.
generate_does_not_export_the_xcode_skills() {
  local stub="$TMP_ROOT/stub-xcrun" p
  mkdir -p "$stub"
  printf '#!/bin/sh\necho "$@" >> "%s/calls"\nexit 0\n' "$stub" > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  : > "$stub/calls"
  p="$TMP_ROOT/generated project"
  PATH="$stub:$PATH" "$REPO/tests/ios/generate.sh" base "$p" > "$TMP_ROOT/generate.log" 2>&1 ||
    fail_with_log "generate.sh failed" "$TMP_ROOT/generate.log"
  [ -f "$p/CLAUDE.md" ] || fail "the harness was not added to the project"
  ! grep -qF "agent skills export" "$stub/calls" || fail "the skills were exported: $(cat "$stub/calls")"
}

setup_without_xcode_skills_returns_the_status_and_shows_the_errors() {
  local fake="$TMP_ROOT/fake-repo" status=0 err
  mkdir -p "$fake/templates"
  printf '#!/bin/sh\necho "setup stdout"\necho "setup failed" >&2\necho "%s" >&2\nexit 7\n' "'xcrun agent' not available" > "$fake/templates/ios-setup.sh"
  chmod +x "$fake/templates/ios-setup.sh"
  err="$( (REPO="$fake"; setup_without_xcode_skills ios "$TMP_ROOT/fake-project") 2>&1 >/dev/null)" || status=$?
  [ "$status" = "7" ] || fail "status $status instead of 7"
  printf '%s' "$err" | grep -qF "setup failed" || fail "stderr not shown: $err"
  ! printf '%s' "$err" | grep -qF "'xcrun agent' not available" || fail "the xcrun warning was not dropped: $err"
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
run_case REQ_ios_template_3_5_says_what_corrects_the_lint
run_case REQ_ios_template_3_5_keeps_the_failure_of_the_first_files
run_case REQ_ios_template_3_5_lints_the_project_from_any_directory
run_case REQ_ios_template_3_5_fails_outside_a_git_repository
run_case REQ_ios_template_3_6_fast_and_full_run_the_lint
run_case REQ_ios_template_3_6_builds_and_tests_on_the_simulator
run_case REQ_ios_template_3_6_shows_the_errors_of_the_compiler
run_case REQ_ios_template_3_6_shows_the_reason_of_a_failed_test
run_case REQ_ios_template_3_6_needs_one_xcode_project
run_case REQ_ios_template_3_6_runs_one_check_at_a_time
run_case REQ_ios_template_3_6_tests_without_the_data_of_a_previous_run
run_case REQ_ios_template_3_6_keeps_the_result_when_the_data_stay
run_case REQ_ios_template_3_6_gives_the_lock_to_no_other_process
run_case REQ_ios_template_3_6_is_not_disturbed_by_a_killed_run
run_case REQ_ios_template_3_6_stops_blocked_tests
run_case REQ_ios_template_3_6_cleans_up_when_interrupted
run_case REQ_ios_template_3_6_needs_the_directory_of_the_lock
run_case REQ_ios_template_3_7_tests_even_when_the_lint_fails
run_case REQ_ios_template_3_10_builds_the_release
run_case REQ_ios_template_3_11_creates_its_simulator
run_case REQ_ios_template_3_11_says_which_xcode_is_missing
run_case REQ_ios_template_3_11_says_how_to_replace_a_damaged_simulator
run_case REQ_ios_template_3_11_says_that_the_installed_ios_is_too_old
run_case REQ_ios_template_3_11_says_what_is_missing
run_case REQ_ios_template_3_11_says_which_tool_is_missing
run_case REQ_ios_template_3_11_says_that_git_is_missing
run_case REQ_ios_template_3_12_refuses_a_wrong_call
run_case REQ_ios_template_3_13_pins_swiftlint
run_case REQ_ios_template_3_13_refuses_a_wrong_checksum
run_case REQ_ios_template_3_13_does_not_use_half_a_download
run_case REQ_ios_template_3_13_refuses_an_unknown_system
run_case REQ_ios_template_3_13_env_prints_what_the_other_commands_use
run_case REQ_ios_template_7_2_refuses_what_is_not_pushed
run_case REQ_sonar_5_1_measures_the_coverage_of_the_tests
run_case REQ_sonar_5_1_gives_each_result_and_duration
run_case REQ_sonar_1_3_measures_nothing_without_sonar
run_case REQ_sonar_5_2_a_failed_measure_only_warns
run_case REQ_sonar_5_3_holds_no_path_of_the_mac_and_no_code
run_case REQ_sonar_5_5_gives_the_content_that_was_tested
run_case REQ_sonar_4_3_places_each_test_in_its_file
run_case REQ_sonar_5_1_leaves_no_coverage_of_an_earlier_run
need_copier
run_case REQ_ios_template_3_5_is_executable_in_a_generated_project
run_case generate_does_not_export_the_xcode_skills
run_case setup_without_xcode_skills_returns_the_status_and_shows_the_errors
finish
