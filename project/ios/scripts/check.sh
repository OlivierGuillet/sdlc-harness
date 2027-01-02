#!/usr/bin/env bash
# Formats and checks this project. The hooks of the harness and the CI only call this script.
# It runs with bash 3.2, the version of macOS.
#
# CHECK_TEST_TIMEOUT is the time limit of the tests in seconds, 300 by default. CHECK_PUSHED_COMMITS holds the
# commits that a push sends, separated by spaces: the pre-push hook gives them, and "fast" then refuses a
# checkout that is not exactly these commits.
#
# When the project has sonar-project.properties, the tests of "fast" and "full" also measure the coverage.
# .build/coverage.json then holds the lines of each Swift file, covered or not, and the tests. A measure that fails
# gives a warning and changes no result.
set -uo pipefail
unset CDPATH # it makes cd print the directory

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" || exit 1

SWIFTLINT_VERSION=0.65.1 # with the two checksums of install_swiftlint
TOOLS="$ROOT/.build/tools"
SWIFTLINT="$TOOLS/swiftlint-$SWIFTLINT_VERSION/swiftlint"

SIMULATOR_NAME="Harness tests" # shared by all the projects; the script touches no other simulator
OUTPUT="$ROOT/.build/check-output.log" # what the last tool of Xcode printed

INSTALL_XCODE='install Xcode 27.2 or later, then select it with "sudo xcode-select --switch /Applications/Xcode.app"'

COVERAGE=.build/coverage.json # from ROOT, for scripts/store-coverage.sh

FILES=() # the Swift files that the tools receive
BLOBS="" # the git blob of each of FILES as it was before the build, one per line, when the coverage is measured

XCODE=""     # version of the selected Xcode
PROJECT=""   # the .xcodeproj, whose name is also the one of the scheme
IOS=""       # version of the newest iOS that is installed for the simulators
LOCK=""      # the lock file. It holds a word while tests run, so a word that is still there tells that they were cut short.
SIMULATOR="" # identifier of the simulator, known only while this script holds the lock
CHILD=""     # process that the script waits for, set while it runs. It leads a process group with the same ID.
TIMER=""     # the same for the time limit of CHILD

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/check.sh <command>

  format [file ...]  formats the given Swift files, or all of them
  lint               checks the formatting, then runs SwiftLint
  fast               runs the lint, then builds the application and runs the unit tests on a simulator
  full               the same, then the release build for a device, without signing it
  env                prints the versions of Xcode, of the simulator and of SwiftLint that the other commands use
USAGE
}

error() { printf 'check.sh: %s\n' "$*" >&2; }

# list_files: sets FILES to every Swift file that git does not ignore, and makes ROOT, to which their
# names are relative, the current directory.
list_files() {
  local file
  cd "$ROOT" || return
  # The loop does not see that git fails.
  if ! git --version > /dev/null; then
    error "git cannot be started. On macOS it comes with Xcode: $INSTALL_XCODE."
    return 1
  fi
  if ! git ls-files > /dev/null; then
    error "git cannot list the files of $ROOT. If this project is not in a git repository yet, run \"git init\"."
    return 1
  fi
  while IFS= read -r -d '' file; do
    [ -f "$file" ] || continue # deleted, not committed yet
    case "$file" in -*) file="./$file" ;; esac # not an option
    FILES+=("$file")
  done < <(git ls-files -z --cached --others --exclude-standard -- '*.swift')
}

# on_files <command> <argument> ...: runs the command with FILES as its last arguments, in several times
# if they are too many for one command line. It gives the command no input.
on_files() { printf '%s\0' "${FILES[@]}" | xargs -0 "$@"; }

# swift_format <argument> ...: runs swift-format on FILES. When that fails, it says if swift-format is missing.
swift_format() {
  local status=0
  if [ "$(uname -s)" = Darwin ]; then
    on_files xcrun swift-format "$@" || status=$?
    [ "$status" -eq 0 ] || has_swift_format ||
      error "swift-format was not found. It comes with Xcode: $INSTALL_XCODE."
  else
    on_files swift format "$@" || status=$?
    [ "$status" -eq 0 ] || has_swift_format ||
      error "swift-format was not found. It comes with Swift 6 or later: install it from https://www.swift.org/install/."
  fi
  return "$status"
}

has_swift_format() {
  if [ "$(uname -s)" = Darwin ]; then xcrun --find swift-format; else swift format --version; fi > /dev/null 2>&1 < /dev/null
}

# install_swiftlint: downloads SwiftLint, unless it is there. The last step is a single move, so that an
# interrupted run, or another run at the same time, never leaves half a program.
install_swiftlint() (
  [ ! -x "$SWIFTLINT" ] || exit 0

  # The checksums are those of the release page. A new version needs new ones.
  system="$(uname -s) $(uname -m)"
  case "$system" in
    "Darwin "*)
      archive=portable_swiftlint.zip program=swiftlint
      sha256=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
      ;;
    "Linux x86_64")
      archive=swiftlint_linux_amd64.zip program=swiftlint-static # the other one needs the libraries of Swift
      sha256=caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d
      ;;
    *)
      error "SwiftLint $SWIFTLINT_VERSION cannot be installed on $system, only on macOS and on Linux x86_64."
      exit 1
      ;;
  esac
  for tool in curl unzip shasum; do
    if ! command -v "$tool" > /dev/null; then
      error "$tool is missing. It is needed to install SwiftLint $SWIFTLINT_VERSION: install it, then run this command again."
      exit 1
    fi
  done
  url="https://github.com/realm/SwiftLint/releases/download/$SWIFTLINT_VERSION/$archive"

  mkdir -p "$TOOLS" && work="$(mktemp -d "$TOOLS/download.XXXXXX")" || exit 1
  trap 'rm -rf "$work"' EXIT

  # The speed limit stops a download that is stuck: less than 1 kB per second for 30 seconds. With --retry,
  # the curl of macOS (8.14.1) returns 0 after some failures, such as a refused connection: hence the second test.
  curl --fail --silent --show-error --location --proto '=https' --retry 2 \
    --connect-timeout 15 --speed-limit 1000 --speed-time 30 --output "$work/$archive" "$url" < /dev/null
  if [ "$?" -ne 0 ] || [ ! -s "$work/$archive" ]; then
    error "SwiftLint $SWIFTLINT_VERSION is missing and could not be downloaded from $url. The first run needs the network: connect to it, then run this command again."
    exit 1
  fi
  sum="$(shasum -a 256 < "$work/$archive")" || exit 1
  if [ "${sum%% *}" != "$sha256" ]; then
    error "wrong checksum: $url gives a file with ${sum%% *} instead of $sha256. SwiftLint is not installed."
    exit 1
  fi
  if ! unzip -q "$work/$archive" "$program" -d "$work" < /dev/null; then
    error "cannot unpack $archive. SwiftLint is not installed."
    exit 1
  fi
  chmod +x "$work/$program" && mkdir -p "$(dirname "$SWIFTLINT")" && mv -f "$work/$program" "$SWIFTLINT"
)

format_files() { # format_files <file> ...
  local file missing=""
  for file in "$@"; do
    case "$file" in *.swift) ;; *) continue ;; esac
    # swift-format returns 0 without a word for a file that does not exist.
    if [ ! -f "$file" ]; then error "cannot format $file: no such file"; missing=1; continue; fi
    case "$file" in /*) ;; *) file="$PWD/$file" ;; esac # a name that starts with "-" is not an option
    FILES+=("$file")
  done
  [ -z "$missing" ] || return 1
  [ "${#FILES[@]}" -gt 0 ] || return 0
  swift_format format --in-place && return
  if [ "${#FILES[@]}" -eq 1 ]; then
    error "the formatting failed for: ${FILES[0]}"
  else
    error "the formatting failed for at least one of these files: ${FILES[*]}"
  fi
  return 1
}

format_all() {
  list_files || return
  [ "${#FILES[@]}" -eq 0 ] || swift_format format --in-place
}

lint() {
  local status=0 advice=()
  list_files || return
  [ "${#FILES[@]}" -gt 0 ] || return 0
  if ! swift_format lint --strict; then
    status=1
    ! has_swift_format ||
      advice+=('swift-format refused files. "scripts/check.sh format" corrects the layout; correct by hand what it leaves.')
  fi
  if ! install_swiftlint; then
    status=1
  elif ! on_files "$SWIFTLINT" lint --strict --quiet --disable-sourcekit --config .swiftlint.yml; then
    status=1
    advice+=("SwiftLint refused files. Correct by hand what it reports.")
  fi
  # After the reports of both tools, where it is read.
  [ "${#advice[@]}" -eq 0 ] || printf 'check.sh: %s\n' "${advice[@]}" >&2
  return "$status"
}

# is_pushed_checkout: false when CHECK_PUSHED_COMMITS is set and the checkout is not exactly these commits.
# Xcode compiles every file of a folder, so the check would pass with a file that the push does not send.
is_pushed_checkout() {
  local head changes commit
  [ -n "${CHECK_PUSHED_COMMITS:-}" ] || return 0
  head="$(git rev-parse --verify HEAD)" || return 1
  for commit in $CHECK_PUSHED_COMMITS; do
    [ "$commit" != "$head" ] || continue
    error "the pushed commit $commit is not the one that is checked out, $head. The check would test other files than the pushed ones: check out this commit, then push it alone."
    return 1
  done
  # git status says nothing of these files, whatever happens to them: a small letter or "S" marks them.
  changes="$(git -c core.quotePath=false ls-files -v)" || return 1
  if changes="$(printf '%s\n' "$changes" | LC_ALL=C grep '^[a-zS] ')"; then
    error "git was told not to look at the changes of these files, so they may differ from the pushed commit. Run \"git update-index --no-assume-unchanged <file>\" and \"git update-index --no-skip-worktree <file>\" for each of them, then push again:
$changes"
    return 1
  fi
  # The options replace the settings of the user, which can hide files.
  changes="$(git --no-optional-locks -c core.quotePath=false -c core.fileMode=true status --porcelain --untracked-files=all \
    --no-renames --ignore-submodules=none)" || return 1
  [ -n "$changes" ] || return 0
  error "the checkout holds files that differ from the pushed commit. Commit them or set them aside, then push again:
$changes"
  return 1
}

has_valid_time_limit() {
  case "${CHECK_TEST_TIMEOUT:-300}" in
    0* | *[!0-9]*)
      error "CHECK_TEST_TIMEOUT is \"$CHECK_TEST_TIMEOUT\": use a number of seconds, 1 or more."
      return 1
      ;;
  esac
}

find_xcode() { # sets XCODE
  local output pattern='Xcode ([0-9]+)[.]([0-9]+)[.0-9]*'
  if ! output="$(xcodebuild -version 2>&1 < /dev/null)" || ! [[ "$output" =~ $pattern ]]; then
    error "Xcode 27.2 or later is needed, but xcodebuild cannot be used: $output
To solve it, $INSTALL_XCODE."
    return 1
  fi
  if [ "${BASH_REMATCH[1]}" -lt 27 ] || { [ "${BASH_REMATCH[1]}" -eq 27 ] && [ "${BASH_REMATCH[2]}" -lt 2 ]; }; then
    error "${BASH_REMATCH[0]} is selected, but Xcode 27.2 or later is needed: $INSTALL_XCODE."
    return 1
  fi
  XCODE="${BASH_REMATCH[0]#Xcode }"
}

find_project() { # sets PROJECT
  local projects=() directory
  for directory in *.xcodeproj; do [ ! -d "$directory" ] || projects+=("$directory"); done
  case "${#projects[@]}" in
    1) PROJECT="${projects[0]}" ;;
    0) error "there is no .xcodeproj in $ROOT."; return 1 ;;
    *) error "there are several .xcodeproj in $ROOT, and the one to check is not known: ${projects[*]}"; return 1 ;;
  esac
}

# newest_runtime: prints the version of the newest iOS that is installed for the simulators, its identifier
# and the one of its first type of iPhone, separated by spaces. jq is a part of macOS.
# A version can have a second runtime, for one type of iPhone only: the general one has the shortest identifier.
newest_runtime() {
  local runtimes runtime
  runtimes="$(xcrun simctl list runtimes --json < /dev/null)" || return
  runtime="$(printf '%s\n' "$runtimes" | jq -r '
    [.runtimes[] | select(.platform == "iOS" and .isAvailable)
      | . + {iphone: ([.supportedDeviceTypes[] | select(.productFamily == "iPhone")][0].identifier)}
      | select(.iphone)]
    | sort_by((.version | split(".") | map(tonumber)), -(.identifier | length))
    | last // empty | "\(.version) \(.identifier) \(.iphone)"')" || return
  if [ -z "$runtime" ]; then
    error 'no iOS version is installed for the simulator. Install one with "xcodebuild -downloadPlatform iOS".'
    return 1
  fi
  printf '%s\n' "$runtime"
}

# own_devices <identifier of a runtime>: prints "keep <identifier>" for each simulator of this script that has
# this runtime, and "delete <identifier>" for each other one.
own_devices() {
  local devices
  devices="$(xcrun simctl list devices --json < /dev/null)" || return
  printf '%s\n' "$devices" | jq -r --arg name "$SIMULATOR_NAME" --arg runtime "$1" '
    .devices | to_entries[] | .key as $key | .value[] | select(.name == $name)
    | (if $key == $runtime and .isAvailable then "keep" else "delete" end) + " " + .udid'
}

# start <command> ...: starts the command in the background, as CHILD. A signal to this script interrupts
# "wait", not a command in the foreground. The command does not inherit the lock: what it leaves behind, such
# as the services of Xcode, would keep it.
start() {
  set -m # a process group of its own
  "$@" < /dev/null 9>&- &
  CHILD=$!
  set +m
}

finish() { # waits for CHILD and returns its status
  local status=0
  wait "$CHILD" 2> /dev/null || status=$? # bash reports there a process that was killed
  CHILD=""
  return "$status"
}

run() { start "$@"; finish; }

# finish_within <seconds>: same as finish, but stops CHILD at the limit, and then returns 124 as timeout does
finish_within() {
  local status=0 limit="$1"
  set -m
  # The timer stops CHILD by itself, at the limit or as soon as this script was killed: tests that go on would disturb
  # the next check. It then ends with status 0, and ignores the signal below, because it may still be stopping them.
  (
    SECONDS=0
    while [ "$SECONDS" -le "$limit" ] && kill -0 "$$"; do sleep 1; done
    trap '' TERM
    stop_group "$CHILD"
    exit 0
  ) < /dev/null > /dev/null 2>&1 9>&- &
  TIMER=$!
  set +m
  finish || status=$?
  kill -TERM -- "-$TIMER" 2> /dev/null
  ! wait "$TIMER" 2> /dev/null || status=124
  TIMER=""
  return "$status"
}

stop_group() { # stop_group <process group>: SIGTERM, then SIGKILL after 2 seconds
  local i=0
  kill -TERM -- "-$1" 2> /dev/null || return 0
  while [ "$i" -lt 20 ] && kill -0 -- "-$1" 2> /dev/null; do
    sleep 0.1 9>&-
    i=$((i + 1))
  done
  kill -KILL -- "-$1" 2> /dev/null || true
}

# The shutdown takes 3 seconds. In its own process group, it goes on when the harness, which waits for 5 seconds
# after SIGTERM, kills this script.
start_shutdown() { start xcrun simctl shutdown "$SIMULATOR" > /dev/null 2>&1; }
finish_shutdown() { finish && : > "$LOCK"; }

interrupted() { # interrupted <exit status>
  local child="$CHILD"
  trap - HUP INT TERM # a second signal ends the script at once, so the shutdown begins before any wait
  exec 2> /dev/null   # bash reports there the processes that are stopped
  [ -z "$TIMER" ] || kill -TERM -- "-$TIMER"
  [ -z "$child" ] || kill -TERM -- "-$child"
  [ -z "$SIMULATOR" ] || start_shutdown
  [ -z "$child" ] || stop_group "$child"
  [ -z "$SIMULATOR" ] || finish_shutdown
  exit "$1"
}

# take_lock: waits until no other project of this user uses the simulator: two tests at the same time on one
# simulator block each other. The lock goes with this script, or when it is killed. It is not in TMPDIR, which can
# differ between two sessions of the same user.
take_lock() {
  local status=0 directory
  directory="$(getconf DARWIN_USER_TEMP_DIR 2> /dev/null)" || directory=""
  if [ -z "$directory" ]; then
    error 'cannot find the directory of the lock that keeps two checks from using the simulator at the same time: "getconf DARWIN_USER_TEMP_DIR" gives nothing.'
    return 1
  fi
  LOCK="${directory%/}/harness-ios-check.lock"
  trap 'interrupted 129' HUP
  trap 'interrupted 130' INT
  trap 'interrupted 143' TERM
  if ! exec 9>> "$LOCK"; then
    error "cannot open $LOCK, the lock that keeps two checks from using the simulator at the same time."
    return 1
  fi
  lockf -s -t 0 9 < /dev/null || status=$?
  if [ "$status" -eq 75 ]; then
    error "another check uses the simulator. This one waits until it ends."
    status=0
    set -m
    lockf -s 9 < /dev/null & # like start, but with the lock
    CHILD=$!
    set +m
    finish || status=$?
  fi
  [ "$status" -eq 0 ] || error "cannot lock $LOCK (lockf exit $status)."
  return "$status"
}

find_simulator() { # sets SIMULATOR; creates the simulator, or replaces the one of an older iOS version
  local runtime identifier type devices fate device
  runtime="$(exec 9>&-; newest_runtime)" || return
  read -r IOS identifier type <<< "$runtime"
  devices="$(exec 9>&-; own_devices "$identifier")" || return
  while read -r fate device; do
    case "$fate" in
      keep) SIMULATOR="$device" ;;
      delete) run xcrun simctl delete "$device" || return ;;
    esac
  done <<< "$devices"
  [ -z "$SIMULATOR" ] || return 0
  error "creating the simulator \"$SIMULATOR_NAME\" with iOS $IOS. Its first start takes longer."
  run xcrun simctl create "$SIMULATOR_NAME" "$type" "$identifier" > "$OUTPUT" || return
  SIMULATOR="$(tail -n 1 "$OUTPUT")"
}

# show_output: prints the end of OUTPUT without the commands of the compiler, which have thousands of characters
show_output() {
  LC_ALL=C awk '/^Failed frontend command:$/ { getline; next } { print substr($0, 1, 1000) }' "$OUTPUT" |
    tail -n 200 >&2
}

# xcode <action> <option> ...: runs xcodebuild on the project; its output goes to OUTPUT
xcode() {
  local action="$1"; shift
  start xcodebuild "$action" -project "$PROJECT" -scheme "${PROJECT%.xcodeproj}" "$@" -quiet > "$OUTPUT" 2>&1
}

build() { # build <description> <action> <option> ...
  local description="$1"; shift
  xcode "$@"
  finish && return
  error "$description failed:"
  is_ios_too_old || show_output
  return 1
}

# is_ios_too_old: explains the failure when the application or its tests need a newer iOS than the installed one.
# Only xcodebuild knows the value for each target and configuration. It takes a second, so a run that passes does
# not ask. False when the value cannot be read.
is_ios_too_old() {
  local needed
  needed="$(
    exec 9>&-
    xcodebuild -showBuildSettings build-for-testing -project "$PROJECT" -scheme "${PROJECT%.xcodeproj}" -json \
      < /dev/null 2> /dev/null |
      jq -r --arg installed "$IOS" 'def numbers: split(".") | map(tonumber);
        [.[].buildSettings.IPHONEOS_DEPLOYMENT_TARGET | strings] | max_by(numbers)
        | select(numbers > ($installed | numbers))' 2> /dev/null
  )" || return
  [ -n "$needed" ] || return 1
  error "the project needs iOS $needed, but $IOS is the newest one that is installed for the simulator. Install a newer one with \"xcodebuild -downloadPlatform iOS\", or lower the minimum version in Xcode."
}

show_failed_tests() { # prints the name and the reason of each failed test, or else the output of xcodebuild
  local failures
  failures="$(
    exec 9>&-
    xcrun xcresulttool get test-results summary --path .build/tests.xcresult < /dev/null 2> /dev/null |
      jq -r '.testFailures[] | "\(.testName) [\(.testIdentifierString)]", (.failureText | gsub("(?m)^"; "    "))' 2> /dev/null
  )" || failures=""
  if [ -n "$failures" ]; then printf '%s\n' "$failures" >&2; else is_ios_too_old || show_output; fi
}

# uninstall_applications: the tests run inside the application, which opens its store on a simulator that all the
# projects share. Data of another run, branch or project can stop it before the tests begin. simctl accepts an
# application that is not installed. A failure here does not decide the result: the tests do.
uninstall_applications() {
  local application identifier
  for application in .build/DerivedData/Build/Products/*-iphonesimulator/*.app; do
    [ -d "$application" ] || continue
    identifier="$(exec 9>&-; plutil -extract CFBundleIdentifier raw -o - "$application/Info.plist" < /dev/null)" &&
      run xcrun simctl uninstall "$SIMULATOR" "$identifier" && continue
    error "cannot uninstall ${application##*/} from the simulator. Its tests start with the data of a previous run, which can stop them."
  done
}

run_tests() { # run_tests <option> ...: they have a time limit, because they were seen to block
  local status=0 limit="${CHECK_TEST_TIMEOUT:-300}"
  rm -rf .build/tests.xcresult || return
  echo testing >&9
  xcode test-without-building "$@" -parallel-testing-enabled NO -resultBundlePath .build/tests.xcresult
  finish_within "$limit" || status=$?
  if [ "$status" -eq 124 ]; then
    error "the tests were stopped because they did not end within $limit seconds. CHECK_TEST_TIMEOUT changes this limit. The simulator is shut down, and the next check starts it again."
    start_shutdown
    finish_shutdown
    return 1
  fi
  : > "$LOCK"
  [ "$status" -ne 0 ] || return 0
  error "the tests failed:"
  show_failed_tests
  return 1
}

is_sonar_chosen() { [ -f "$ROOT/sonar-project.properties" ]; }

# identities: for each path on its input, ended by NUL, prints "<device>:<inode> <path>". The stat of GNU can come
# first on the PATH of a Mac too.
identities() {
  if stat -c %i . > /dev/null 2>&1; then xargs -0 stat -c '%d:%i %n'; else xargs -0 stat -f '%d:%i %N'; fi
}

# declarations: prints the lines of FILES that can declare a type or a function, as "<path>\001<line>", without what is
# in their comments and strings, which can hold the same words. Of Swift, it does not know the regular expressions
# between slashes: a quote or the start of a comment in one of them hides the rest of the line, or what follows.
declarations() {
  on_files env LC_ALL=C awk '
    FNR == 1 { comments = 0; closing = "" } # how many comments are open, and the end of the string that is open
    {
      rest = $0; code = ""
      gsub(/\\./, "", rest) # such as a quote inside a string
      while (rest != "") {
        if (comments) {
          if (!match(rest, /\/\*|\*\//)) break
          comments += substr(rest, RSTART, 2) == "/*" ? 1 : -1
          rest = substr(rest, RSTART + 2)
        } else if (closing != "") {
          if (!(start = index(rest, closing))) break
          rest = substr(rest, start + length(closing)); closing = ""
        } else if (match(rest, /`[^`]*`|\/\/|\/\*|#*"""[[:space:]]*$|#*"/)) {
          token = substr(rest, RSTART, RLENGTH)
          code = code substr(rest, 1, RSTART - 1) (token ~ /^`/ ? token : " ")
          rest = substr(rest, RSTART + RLENGTH)
          if (token == "//") break
          if (token == "/*") comments = 1
          else if (token !~ /^`/) {
            sub(/[[:space:]]+$/, "", token)
            hashes = token; gsub(/"/, "", hashes)
            closing = substr(token, length(hashes) + 1) hashes
          }
        } else { code = code rest; break }
      }
      if (closing !~ /^"""/) closing = "" # the other strings end with their line
      if (code ~ /(struct|class|actor|enum|extension|func)[[:space:]]/) print FILENAME "\001" code
    }'
}

# write_coverage: writes COVERAGE from the result of the tests
write_coverage() (
  if [ -z "$BLOBS" ]; then echo "git cannot give the blobs of the Swift files" >&2; exit 1; fi
  work="$(mktemp -d .build/coverage.XXXXXX)" || exit
  trap 'rm -rf "$work"' EXIT
  xcrun xccov view --archive --json .build/tests.xcresult > "$work/lines.json" &&
    xcrun xcresulttool get test-results tests --path .build/tests.xcresult > "$work/tests.json" &&
    jq -j 'keys[] + "\u0000"' "$work/lines.json" > "$work/measured" || exit
  printf '%s\0' "${FILES[@]}" > "$work/files"
  printf '%s\n' "$BLOBS" > "$work/blobs"
  # Xcode and git do not write the path of a file in the same way: the accents, /private and the letter case can
  # differ. So the file itself is compared. Xcode can also name files that are gone, which stat reports.
  cat "$work/files" "$work/measured" | identities > "$work/identities" 2> /dev/null
  declarations > "$work/declarations" || exit

  # Xcode gives the suites and the function of a test, such as "Outer/Inner/works(_:)", but not its file. It is the
  # only one that declares this function in these types. When several do, none is chosen.
  jq -nc --rawfile files "$work/files" --rawfile blobs "$work/blobs" --rawfile identities "$work/identities" \
    --rawfile declarations "$work/declarations" --slurpfile lines "$work/lines.json" --slurpfile tests "$work/tests.json" '
    def names($separators): [scan("(?:`[^`]*`|[^`" + $separators + "])+") | gsub("`"; "")]; # `a.b` is one name
    def declared($kinds): scan("\\b(?:" + $kinds + ")\\s+((?:`[^`]*`|[^\\s`(<:{])+)")[0];
    def shown: ltrimstr("./"); # list_files adds it

    ($files | split("\u0000")[:-1]) as $paths
    | ($blobs | split("\n")[:-1]) as $blobs
    | if ($paths | length) != ($blobs | length) then error("git does not give a blob for each Swift file") else . end
    | ([$paths, $blobs] | transpose | map({key: .[0], value: .[1]}) | from_entries) as $blob
    | ([$identities | split("\n")[] | capture("^(?<value>[^ ]+) (?<key>.+)$")] | from_entries) as $identity
    | ([$paths[] | {key: ($identity[.] // empty), value: .}] | from_entries) as $path

    | ([$lines[0] | to_entries[] | $path[$identity[.key] // ""] as $file | select($file) | {
        key: $file,
        value: [.value[] | select(.isExecutable) | "\(.line):\(if .executionCount > 0 then 1 else 0 end)"] | join(",")
      }] | from_entries) as $covered
    | if $covered == {} then error("Xcode measured none of the Swift files of the project") else . end

    # The types around a function are those of the lines above that are less indented: the lint checks the layout.
    | [foreach ($declarations | split("\n")[] | select(. != "") | split("\u0001")) as [$file, $line] ([];
        ($line | match("^\\s*").length) as $indent
        | map(select(.file == $file and .indent < $indent))
          + [$line | declared("struct|class(?!\\s+func\\b)|actor|enum|extension") | {$file, $indent, names: names(".")}];
        {$file, test: ([.[].names[], ($line | declared("func") | gsub("`"; ""))] | join("/"))})] as $functions
    | (reduce $functions[] as $function ({}; .[$function.test][$function.file] = true)) as $declared

    | [$tests[0].testNodes[] | .. | objects | select(.nodeType? == "Test Case")
        | ($declared[(.nodeIdentifier // "") | names("/(")[:-1] | join("/")] // {} | keys) as $found
        | {file: (if ($found | length) == 1 then $found[0] else null end), name, result,
           ms: ((.durationInSeconds // 0) * 1000 | round)}] as $cases
    | {
        version: 1,
        # Xcode does not name a file without code that runs, such as a protocol: it has nothing to cover.
        files: ([$paths[] | {key: shown, value: {blob: $blob[.], lines: ($covered[.] // "")}}] | from_entries),
        tests: [$cases[] | select(.file) | {file: (.file | shown), blob: $blob[.file], name, result, ms}],
        unplaced: ([$cases[] | select(.file == null)] | length)
      }' > "$work/coverage.json" && mv -f "$work/coverage.json" "$COVERAGE"
)

measure_coverage() { # Sonar only informs: a failure changes no result
  local status=0 reason limit="${CHECK_TEST_TIMEOUT:-300}"
  [ "$limit" -le 60 ] || limit=60 # it takes a second, and the hook that waits for this script has a limit too
  start write_coverage > "$OUTPUT" 2>&1
  finish_within "$limit" || status=$?
  [ "$status" -ne 0 ] || return 0
  rm -rf .build/coverage.* # what was stopped cleans nothing
  if [ "$status" -eq 124 ]; then
    reason="Xcode did not give it within $limit seconds"
  else # the first line with an error, because a warning can come before it, or else the last line
    reason="$(LC_ALL=C awk 'tolower($0) ~ /error/ { last = $0; exit } NF { last = $0 } END { print substr(last, 1, 300) }' "$OUTPUT")"
  fi
  error "the coverage was not measured, so Sonar will not receive it: $reason. To try again, run \"scripts/check.sh fast\"."
}

build_and_test() {
  local options
  find_xcode && find_project && take_lock && mkdir -p "$ROOT/.build" && find_simulator || return 1
  if [ -s "$LOCK" ]; then
    error "the previous check was killed during its tests, which can block the next ones. The simulator is started again."
    start_shutdown
    finish_shutdown
  fi
  options=(-destination "platform=iOS Simulator,id=$SIMULATOR" -derivedDataPath .build/DerivedData)
  rm -rf .build/coverage.* # the one of an earlier run, and what an interrupted measure left
  if is_sonar_chosen; then
    options+=(-enableCodeCoverage YES)
    # Before the build, because a file can change during the tests.
    [ "${#FILES[@]}" -eq 0 ] || BLOBS="$(exec 9>&-; on_files git hash-object -- 2> /dev/null)"
  fi
  build "the build" build-for-testing "${options[@]}" || return
  if ! run xcrun simctl bootstatus "$SIMULATOR" -b > "$OUTPUT" 2>&1; then
    error "the simulator \"$SIMULATOR_NAME\" cannot be started. If this happens again, delete it with 'xcrun simctl delete \"$SIMULATOR_NAME\"': the next check creates a new one."
    show_output
    return 1
  fi
  uninstall_applications
  run_tests "${options[@]}" || return
  ! is_sonar_chosen || measure_coverage # this script still holds the lock: another run would replace the result
}

fast() {
  local status=0
  cd "$ROOT" && is_pushed_checkout && has_valid_time_limit || return 1
  lint || status=1
  build_and_test || status=1
  return "$status"
}

full() { # after fast, this script still holds the lock: two builds at the same time in .build/DerivedData fail
  fast && build "the release build" build -configuration Release -destination generic/platform=iOS \
    -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO
}

print_environment() {
  local status=0 runtime
  if find_xcode; then printf 'XCODE=%s\n' "$XCODE"; else status=1; fi
  if [ "$status" -eq 0 ] && runtime="$(newest_runtime)"; then printf 'SIMULATOR=%s\n' "${runtime%% *}"; else status=1; fi
  printf 'SWIFTLINT=%s\n' "$SWIFTLINT_VERSION"
  return "$status"
}

command="${1:-}"
[ "$#" -eq 0 ] || shift

case "$command" in
  lint | fast | full | env)
    if [ "$#" -gt 0 ]; then
      error "$command takes no argument: $*"
      usage
      exit 2
    fi
    ;;
esac

case "$command" in
  format) if [ "$#" -gt 0 ]; then format_files "$@"; else format_all; fi ;;
  lint) lint ;;
  fast) fast ;;
  full) full ;;
  env) print_environment ;;
  *)
    [ -z "$command" ] || error "unknown command: $command"
    usage
    exit 2
    ;;
esac
