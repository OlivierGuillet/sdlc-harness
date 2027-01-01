#!/usr/bin/env bash
# Runs the four security tools on an Android project: gitleaks, mobsfscan, Semgrep and OSV-Scanner.
# The shared workflow calls it, after ci/install-security-tools.sh has put the tools on the PATH.
#
#   ci/android-security.sh <project>
#
# <project> is the root of a git repository with its full history. Every tool runs, then the status is
# 0 when none of them reported something, 1 when one did or could not run. The findings go to the
# standard output and to $GITHUB_STEP_SUMMARY. They name the rule and the place, never the code found
# there, which may be a secret.
#
# Exceptions of the project: .gitleaks.toml, .mobsf, .semgrep-exceptions, osv-scanner.toml.
set -uo pipefail
unset CDPATH

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
. "$here/security-lib.sh" || exit 1
security_setup "$@"

# list_release_dependencies: writes a gradle.lockfile per module under $work/lockfiles, and what Gradle says
# in $errors. It runs in the project and not on the exported files, because a build may read its git history
# or files that git ignores.
list_release_dependencies() {
  local settings
  settings="$("$project/scripts/check.sh" env 2> "$errors" < /dev/null)" || return 1
  (
    cd "$project" || exit 1
    unset ANDROID_SDK_ROOT # deprecated; the Android plugin stops when it differs from ANDROID_HOME
    export RELEASE_LOCKFILES="$work/lockfiles"
    JAVA_HOME="$(printf '%s\n' "$settings" | sed -n 's/^JAVA_HOME=//p')"; export JAVA_HOME
    ANDROID_HOME="$(printf '%s\n' "$settings" | sed -n 's/^ANDROID_HOME=//p')"; export ANDROID_HOME
    ./gradlew --console=plain --no-configuration-cache -I "$here/release-lockfiles.init.gradle.kts" \
      writeReleaseLockfile --write-locks
  ) > "$errors" 2>&1 < /dev/null
}

run_osv_scanner() {
  local tool=OSV-Scanner lockfile lockfiles=()
  installed "$tool" osv-scanner || return
  if ! list_release_dependencies; then
    could_not_run "$tool" "Gradle could not list the release dependencies"
    return
  fi
  while IFS= read -r lockfile; do
    lockfiles+=("$lockfile")
  done < <(find "$work/lockfiles" -name gradle.lockfile 2>/dev/null | LC_ALL=C sort)
  if [ "${#lockfiles[@]}" -eq 0 ]; then
    could_not_run "$tool" "Gradle listed no release dependency"
    return
  fi
  scan_lockfiles "${lockfiles[@]}"
}

say "## Security checks"
require_jq
say "" "### gitleaks"; run_gitleaks
say "" "### mobsfscan"; run_mobsfscan android
say "" "### Semgrep"; run_semgrep p/kotlin p/security-audit
say "" "### OSV-Scanner"; run_osv_scanner
exit "$failed"
