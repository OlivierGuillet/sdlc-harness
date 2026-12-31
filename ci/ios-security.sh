#!/usr/bin/env bash
# Runs the four security tools on an iOS project: gitleaks, mobsfscan, Semgrep and OSV-Scanner. The
# shared workflow calls it, after ci/install-security-tools.sh has put the tools on the PATH.
#
#   ci/ios-security.sh <project>
#
# <project> is the root of a git repository with its full history. Every tool runs, then the status is
# 0 when none of them reported something, 1 when one did or could not run. The findings go to the
# standard output and to $GITHUB_STEP_SUMMARY. They name the rule and the place, never the code found
# there, which may be a secret. It builds nothing and needs no Xcode.
#
# Exceptions of the project: .gitleaks.toml, .mobsf, .semgrep-exceptions, osv-scanner.toml.
set -uo pipefail
unset CDPATH

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" || exit 1
. "$here/security-lib.sh" || exit 1
security_setup "$@"

# count_pins <Package.resolved>: prints the number of packages. Fails unless the file has the form that
# OSV-Scanner reads: in the one of Swift 5.5 and older, it finds no package and says nothing.
count_pins() {
  jq -rs 'if length == 1 and (.[0].pins | type) == "array" then .[0].pins | length else error("unexpected form") end' \
    "$1" 2>/dev/null
}

# names_remote_package <file>: whether a project file of Xcode or a Package.swift names a package that is
# not a folder of the repository. The project file is JSON5, which jq cannot read. A comment after "//"
# does not count, except in an address.
names_remote_package() {
  local pattern text
  case "$1" in
    *.xcproj) pattern="(^|[^A-Za-z0-9_-])[\"']?repository[\"']?[[:space:]]*:[[:space:]]*[\"'][^\"']" ;;
    *.pbxproj) pattern='XCRemoteSwiftPackageReference' ;;
    *) pattern='[.]package[[:space:]]*[(]([[:space:]]*name[[:space:]]*:[^,]*,)?[[:space:]]*(url|id)[[:space:]]*:' ;;
  esac
  text="$(LC_ALL=C sed -E 's#(^|[[:space:],({[])//.*#\1#' "$1" 2>/dev/null | LC_ALL=C tr '\n' ' ')"
  LC_ALL=C grep -qE -e "$pattern" <<< "$text"
}

# note_packages_not_compared <Package.resolved> ...: names the packages that OSV-Scanner leaves out or never
# finds in its database, which knows the versions of a package by its https address
note_packages_not_compared() {
  local packages
  packages="$(jq -rs '[.[].pins[] | select((.state.version // "") == "" or ((.location // "") | startswith("https://") | not))
    | .identity | tostring | gsub("[[:cntrl:]]+"; " ")] | unique | join(", ")' "$@" 2>/dev/null)" || packages="unknown"
  [ -z "$packages" ] ||
    say "" "OSV-Scanner could not compare these packages with its database, because they have no version or no https address: $packages"
}

run_osv_scanner() {
  local tool=OSV-Scanner file count lockfiles=() unreadable="" remote=""
  installed "$tool" osv-scanner && exported "$tool" || return
  while IFS= read -r file; do
    if ! count="$(count_pins "$file")"; then
      unreadable="$unreadable${file#"$commit/"}"$'\n'
    elif [ "$count" -gt 0 ]; then
      lockfiles+=("$file")
    fi
  done < <(find "$commit" -name Package.resolved | LC_ALL=C sort)
  if [ -n "$unreadable" ]; then
    printf '%s' "$unreadable" > "$errors"
    could_not_run "$tool" "a Package.resolved cannot be read"
    return
  fi
  if [ "${#lockfiles[@]}" -gt 0 ]; then
    scan_lockfiles "${lockfiles[@]}"
    note_packages_not_compared "${lockfiles[@]}"
    return
  fi
  while IFS= read -r file; do
    ! names_remote_package "$file" || remote="$remote${file#"$commit/"}"$'\n'
  done < <(find "$commit" \( -name project.xcproj -o -name project.pbxproj -o -name Package.swift \
    -o -name 'Package@swift-*.swift' \) | LC_ALL=C sort)
  if [ -n "$remote" ]; then
    printf '%s' "$remote" > "$errors"
    could_not_run "$tool" "the project names Swift packages, but no Package.resolved gives their versions"
    return
  fi
  say "" "No Swift package."
}

say "## Security checks"
require_jq
say "" "### gitleaks"; run_gitleaks
say "" "### mobsfscan"; run_mobsfscan ios
say "" "### Semgrep"; run_semgrep p/swift p/security-audit
say "" "### OSV-Scanner"; run_osv_scanner
exit "$failed"
