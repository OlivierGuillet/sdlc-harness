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

# The identity that SwiftPM gives to a package: the last part of its address, in lower case. The user, the
# password and the parameters of the address are removed first, so it can be shown. JSON may write "/" as "\/".
IDENTITY='def identity: ascii_downcase | gsub("\\\\/"; "/") | sub("^[a-z][a-z0-9+.-]*://[^/]*"; "")
  | sub("[?#].*"; "") | sub("/+$"; "") | sub(".*[/:@]"; "") | sub("[.]git$"; "");'

# read_pins <Package.resolved>: prints a line of JSON per package. Fails unless the file has the form that
# OSV-Scanner reads: in the one of Swift 5.5 and older, it finds no package and says nothing.
read_pins() {
  jq -cs "$IDENTITY"'
    if length == 1 and (.[0].pins | type) == "array" then .[0].pins[] else error("unexpected form") end
    | {identity: (.identity | identity), address: (.location // ""), version: (.state.version // "")}' "$1" 2>/dev/null
}

# read_named_packages <file> <name to show>: prints a line of JSON per package that a project file of Xcode or
# a Package.swift names, except the folders given by a path. Neither file can be parsed here: this looks for
# the words that start a package, then for its address. When in doubt it finds a package too many, which
# fails the check, never one too few: the text of a block comment counts, and an address that it cannot
# follow gives an identity null. Only the lines that start with "//" are left out.
read_named_packages() {
  jq -Rsc --arg file "$2" "$IDENTITY"'
    def gap: "(?>(?:\\s|//[^\\n]*|/\\*(?:(?!\\*/)[\\s\\S])*\\*/)*)"; # spaces and comments
    def string: "(?:\"(?:[^\"\\\\]|\\\\.)*\"|\u0027(?:[^\u0027\\\\]|\\\\.)*\u0027)";
    def package:
      if $file | endswith(".xcproj") then
        "(?<![A-Za-z0-9_-])repository[\"\u0027]?" + gap + ":" + "(?:" + gap + "(?<address>" + string + "))?"
      elif $file | endswith(".pbxproj") then
        "repositoryURL(?:" + gap + "=" + gap + "(?<address>" + string + "|[^\\s\";]+))?"
      else # .package(name: ..., url: ...), where the name is optional
        "[.]" + gap + "package" + gap + "[(]"
        + "(?:" + gap + "(?:name" + gap + ":" + gap + "(?:" + string + "|[^,\"()/]*)" + gap + "," + gap + ")?"
        + "(?:(?<path>path)" + gap + ":|(?:url|id)" + gap + ":" + gap + "(?<address>" + string + ")))?"
      end;
    split("\r") | join("\n")
    | split("\n") | map(select((test("^\\s*//") and (contains("*/") | not)) | not)) | join("\n")
    | capture(package; "g") | select(.path == null)
    | {identity: ((.address // "") | gsub("^[\"\u0027]|[\"\u0027]$"; "") | identity | if . == "" then null else . end),
      file: $file}' "$1" 2>/dev/null
}

# missing_packages: prints the packages of $work/named.json that $work/pins.json does not hold
missing_packages() {
  jq -nr --slurpfile pins "$work/pins.json" --slurpfile named "$work/named.json" '
    [$named[] | select(.identity != null and (.identity | IN($pins[].identity) | not))
      | "\(.identity) in \(.file)" | gsub("[[:cntrl:]]+"; " ")] | unique | join(", ")'
}

# files_without_address: prints the files of $work/named.json with a package whose address could not be read
files_without_address() {
  jq -rs '[.[] | select(.identity == null) | .file | gsub("[[:cntrl:]]+"; " ")] | unique | join(", ")' "$work/named.json"
}

# note_packages_not_compared: names the packages for which OSV-Scanner finds nothing, whatever their version.
# It removes http:// or https:// and .git from the address, and the rest has to be the one of its database,
# such as github.com/apple/swift-nio. A user, a port, "www." or a final "/", for example, are enough to find
# nothing. One case is not seen here: the path of the database keeps its capitals, so an address that writes
# them in another way, such as github.com/Apple/swift-nio, looks right and gives nothing either.
note_packages_not_compared() {
  local packages
  packages="$(jq -rs '
    def compared: sub("^https?://"; "") | sub("[.]git$"; "")
      | test("^(?!www[.])[a-z0-9-]+([.][a-z0-9-]+)+(/[A-Za-z0-9_-][A-Za-z0-9._-]*)+\\z") and (test("[.]git\\z"; "i") | not);
    [.[] | select(.version == "" or (.address | compared | not)) | .identity | gsub("[[:cntrl:]]+"; " ")]
    | unique | join(", ")' "$work/pins.json")" || packages="unknown"
  [ -z "$packages" ] || say "" "OSV-Scanner could not compare these packages with its database, because they have \
no version or because the database does not use this form of their address: $packages"
}

# add <text> <path>: prints the text, a list of paths, with this one, on one line
add() { printf '%s%s' "${1:+$1, }" "$(printf '%s' "$2" | tr '[:cntrl:]' ' ')"; }

run_osv_scanner() {
  local tool=OSV-Scanner file name found lockfiles=() unreadable="" without_address
  installed "$tool" osv-scanner && exported "$tool" || return
  : > "$work/pins.json"; : > "$work/named.json"

  while IFS= read -r -d '' file; do
    name="${file#"$commit/"}"
    if ! found="$(read_pins "$file")"; then
      unreadable="$(add "$unreadable" "$name")"
    elif [ -n "$found" ]; then
      lockfiles+=("$file"); printf '%s\n' "$found" >> "$work/pins.json"
    fi
  done < <(find "$commit" -name Package.resolved -print0)
  if [ -n "$unreadable" ]; then
    could_not_run "$tool" "these files do not have the form that it reads, a current Xcode must write them again: $unreadable"
    return
  fi

  while IFS= read -r -d '' file; do
    name="${file#"$commit/"}"
    if ! found="$(read_named_packages "$file" "$name")"; then
      unreadable="$(add "$unreadable" "$name")"
    elif [ -n "$found" ]; then
      printf '%s\n' "$found" >> "$work/named.json"
    fi
  done < <(find "$commit" \( -name project.xcproj -o -name project.pbxproj -o -name Package.swift \
    -o -name 'Package@swift-*.swift' \) -print0)
  if [ -n "$unreadable" ]; then
    could_not_run "$tool" "these project files cannot be read: $unreadable"
    return
  fi

  without_address="$(files_without_address)" || without_address="unknown"
  if [ -n "$without_address" ]; then
    could_not_run "$tool" "these files name a package without a literal address, write one or, if the package \
is commented out, remove it: $without_address"
  fi
  found="$(missing_packages)" || found="unknown"
  if [ -n "$found" ]; then
    could_not_run "$tool" "no Package.resolved of the commit holds these packages of the project, commit \
the one that Xcode or, for a local package, \"swift package resolve\" writes: $found"
  fi
  if [ -n "$without_address$found" ]; then
    return
  elif [ "${#lockfiles[@]}" -eq 0 ]; then
    say "" "No Swift package."
  else
    scan_lockfiles "${lockfiles[@]}"
    note_packages_not_compared
  fi
}

say "## Security checks"
require_jq
say "" "### gitleaks"; run_gitleaks
say "" "### mobsfscan"; run_mobsfscan ios
say "" "### Semgrep"; run_semgrep p/swift p/security-audit
say "" "### OSV-Scanner"; run_osv_scanner
exit "$failed"
