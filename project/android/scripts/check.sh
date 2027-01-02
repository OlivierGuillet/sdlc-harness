#!/usr/bin/env bash
# Formats and checks this project. The hooks of the harness and the CI only call this script.
# It runs with bash 3.2, the version of macOS.
#
# For its tests, CHECK_JAVA_CANDIDATES and CHECK_SDK_CANDIDATES, lists of directories separated
# by ":", replace the usual locations of the JDK and of the Android SDK.
set -uo pipefail
unset CDPATH # it makes cd print the directory
unset ANDROID_SDK_ROOT # deprecated; the Android plugin stops when it differs from ANDROID_HOME

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" || exit 1

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/check.sh <command>

  format [file ...]  formats the given Kotlin files, or all of them
  fast               checks the formatting, runs Android Lint and the unit tests
  full               the same, then detekt, which only warns, then the release build
  coverage           writes what Sonar needs: the coverage of each module and its libraries
  env                prints the JDK and the Android SDK that the other commands use
USAGE
}

error() { printf 'check.sh: %s\n' "$*" >&2; }

java_candidates() { # prints a directory per line, JDK 21 first
  if [ -n "${CHECK_JAVA_CANDIDATES+set}" ]; then
    printf '%s\n' "$CHECK_JAVA_CANDIDATES" | tr ':' '\n'
    return
  fi
  if [ -x /usr/libexec/java_home ]; then
    /usr/libexec/java_home -v 21 2>/dev/null
    /usr/libexec/java_home -v 21+ 2>/dev/null
  fi
  printf '%s\n' \
    "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home" \
    "/usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home" \
    "/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
    "${HOME:-}/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
    "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home" \
    "/usr/local/opt/openjdk/libexec/openjdk.jdk/Contents/Home"
}

sdk_candidates() { # prints a directory per line, local.properties first as the Android plugin does
  # A properties file: spaces around "=" are ignored and "\" escapes the next character.
  # printf ends the value with a newline, which the last line of the file may lack.
  [ ! -f "$ROOT/local.properties" ] ||
    printf '%s\n' "$(sed -n 's/^[[:space:]]*sdk\.dir[[:space:]]*[=:][[:space:]]*//p' "$ROOT/local.properties" |
      tr -d '\r' | sed 's/\\\(.\)/\1/g')"
  printf '%s\n' "${ANDROID_HOME:-}"
  if [ -n "${CHECK_SDK_CANDIDATES+set}" ]; then
    printf '%s\n' "$CHECK_SDK_CANDIDATES" | tr ':' '\n'
  else
    printf '%s\n' "${HOME:-}/Library/Android/sdk" "${HOME:-}/Android/Sdk"
  fi
}

# The version is asked, because macOS has a /usr/bin/java that exists without any JDK.
is_jdk_21() { # is_jdk_21 <directory>: status 0 for version 21 or later
  local output pattern='version "([0-9]+)'
  [ -n "$1" ] && [ -x "$1/bin/java" ] || return 1
  output="$("$1/bin/java" -version 2>&1 </dev/null)" || return 1
  [[ "$output" =~ $pattern ]] && [ "${BASH_REMATCH[1]}" -ge 21 ]
}

find_jdk() { # sets JAVA_HOME
  local directory
  while IFS= read -r directory; do
    if is_jdk_21 "$directory"; then export JAVA_HOME="$directory"; return 0; fi
  done < <(printf '%s\n' "${JAVA_HOME:-}"; java_candidates)
  error 'no JDK 21 or later was found. Install one, for example with "brew install openjdk@21", or set JAVA_HOME to its directory.'
  return 1
}

find_sdk() { # sets ANDROID_HOME
  local directory
  while IFS= read -r directory; do
    if [ -n "$directory" ] && [ -d "$directory" ]; then export ANDROID_HOME="$directory"; return 0; fi
  done < <(sdk_candidates)
  error 'no Android SDK was found. Install it with Android Studio, or set ANDROID_HOME to its directory.'
  return 1
}

require_tools() { # exits unless there is a JDK and an Android SDK, after naming all that is missing
  local missing=""
  find_jdk || missing=1
  find_sdk || missing=1
  [ -z "$missing" ] || exit 1
}

gradle() { (cd "$ROOT" && ./gradlew --console=plain "$@" </dev/null); }

format_files() { # format_files <file> ...
  local file directory paths="" output status=0
  for file in "$@"; do
    case "$file" in *.kt|*.kts) ;; *) continue ;; esac
    [ -f "$file" ] || continue
    # Spotless compares physical, absolute paths.
    directory="$(cd -- "$(dirname -- "$file")" && pwd -P)" || exit 1
    file="$directory/$(basename -- "$file")"
    case "$file" in
      *,*)
        error "cannot format $file: Spotless does not accept a comma in a path. Rename it, or format the whole project with \"scripts/check.sh format\"."
        exit 1
        ;;
    esac
    paths="${paths:+$paths,}$file"
  done
  [ -n "$paths" ] || return 0

  require_tools
  output="$(gradle spotlessApply "-PspotlessIdeHook=$paths" 2>&1)" || status=$?
  # Spotless reports a file that changes at each run without failing.
  case "$output" in *"DID NOT CONVERGE"*) [ "$status" -ne 0 ] || status=1 ;; esac
  if [ "$status" -ne 0 ]; then
    # The hook only shows the end of the output: without the frames of the stack trace, it holds the reason.
    printf '%s\n' "$output" | sed '/^[[:space:]]*at [^ ]*(.*)$/d' >&2
    error "the formatting failed for: $paths"
    return "$status"
  fi
  printf '%s\n' "$output"
}

MEASURE=-PharnessCoverage # read by gradle/quality.gradle.kts

fast() { gradle spotlessCheck lintDebug testDebugUnitTest --continue "$@"; } # fast [option of Gradle]

full() {
  local prefix="warning: "
  set --
  # Only when Sonar is chosen.
  [ ! -f "$ROOT/sonar-project.properties" ] || set -- "$MEASURE"
  fast "$@" || return
  if ! gradle detekt --continue "$@"; then
    [ "${GITHUB_ACTIONS:-}" != true ] || prefix="::warning::"
    printf '%s\n' "${prefix}detekt reported problems or could not run, see its output above. The check goes on."
  fi
  gradle assembleRelease "$@"
}

# Does not run the tests again after "full".
coverage() { gradle createDebugUnitTestCoverageReport sonarLibraries "$MEASURE"; }

command="${1:-}"
[ "$#" -eq 0 ] || shift

case "$command" in
  fast | full | coverage | env)
    if [ "$#" -gt 0 ]; then
      error "$command takes no argument: $*"
      usage
      exit 2
    fi
    ;;
esac

case "$command" in
  format)
    if [ "$#" -gt 0 ]; then
      format_files "$@"
    else
      require_tools
      gradle spotlessApply
    fi
    ;;
  fast) require_tools; fast ;;
  full) require_tools; full ;;
  coverage) require_tools; coverage ;;
  env)
    require_tools
    printf 'JAVA_HOME=%s\nANDROID_HOME=%s\n' "$JAVA_HOME" "$ANDROID_HOME"
    ;;
  *)
    [ -z "$command" ] || error "unknown command: $command"
    usage
    exit 2
    ;;
esac
