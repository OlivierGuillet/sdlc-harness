#!/usr/bin/env bash
# Formats and checks this project. The hooks of the harness and the CI only call this script.
# It runs with bash 3.2, the version of macOS.
set -uo pipefail
unset CDPATH # it makes cd print the directory

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" || exit 1

SWIFTLINT_VERSION=0.65.1 # with the two checksums of install_swiftlint
TOOLS="$ROOT/.build/tools"
SWIFTLINT="$TOOLS/swiftlint-$SWIFTLINT_VERSION/swiftlint"

INSTALL_XCODE='install Xcode 27.2 or later, then select it with "sudo xcode-select --switch /Applications/Xcode.app"'

FILES=() # the Swift files that the tools receive

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/check.sh <command>

  format [file ...]  formats the given Swift files, or all of them
  lint               checks the formatting, then runs SwiftLint
  fast               runs the lint
  full               runs the lint
  env                prints the version of SwiftLint that the other commands use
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
    [ "$status" -eq 0 ] || xcrun --find swift-format > /dev/null 2>&1 < /dev/null ||
      error "swift-format was not found. It comes with Xcode: $INSTALL_XCODE."
  else
    on_files swift format "$@" || status=$?
    [ "$status" -eq 0 ] || swift format --version > /dev/null 2>&1 < /dev/null ||
      error "swift-format was not found. It comes with Swift 6 or later: install it from https://www.swift.org/install/."
  fi
  return "$status"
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
  swift_format format --in-place || {
    error "the formatting failed for: ${FILES[*]}"
    return 1
  }
}

format_all() {
  list_files || return
  [ "${#FILES[@]}" -eq 0 ] || swift_format format --in-place
}

lint() {
  local status=0
  list_files || return
  [ "${#FILES[@]}" -gt 0 ] || return 0
  swift_format lint --strict || status=1
  install_swiftlint &&
    on_files "$SWIFTLINT" lint --strict --quiet --disable-sourcekit --config .swiftlint.yml || status=1
  return "$status"
}

fast() { lint; }

full() { fast; }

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
  env) printf 'SWIFTLINT=%s\n' "$SWIFTLINT_VERSION" ;;
  *)
    [ -z "$command" ] || error "unknown command: $command"
    usage
    exit 2
    ;;
esac
