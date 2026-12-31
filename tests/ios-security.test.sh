#!/usr/bin/env bash
# Tests of the security checks of iOS projects (ci/), with fake tools. tests/android-security.test.sh
# covers what both platforms share: the reports, the masking of the errors and the installation of the tools.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO/ci/ios-security.sh"
HARDENING="ios_cert_pinning ios_custom_keyboard_disabled ios_detect_reversing ios_jailbreak_detect
  ios_keyboard_cache"
# What finding reports.
FOUND_FILE=App/MainApp.swift FOUND_BY_MOBSFSCAN=ios_keychain_weak_accessibility_value
FOUND_BY_SEMGREP=swift.webview.js-window FOUND_PACKAGE=github.com/apple/swift-nio FOUND_VERSION=2.41.0

XCPROJ="My App.xcodeproj/project.xcproj"
RESOLVED="My App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
REMOTE='"packages": [
    {
      "kind": "remote",
      "repository": "https://github.com/apple/swift-nio.git",
      "version": {
        "version": "2.41.0",
      },
    },
  ],'

MISSING="no Package.resolved of the commit holds these packages of the project"
LOG="See the log of this step."
UNREADABLE="these files name a package without a literal address. Write"

# setup: sets P, a committed project with one remote package, and what fake_security_tools sets
setup() {
  isolate_git
  fake_security_tools
  P="$(new_project)"; git_repo "$P"
  mkdir "$P/App"
  printf 'struct MainApp {}\n' > "$P/App/MainApp.swift"
  printf '# none\n' | tee "$P/.gitleaks.toml" "$P/osv-scanner.toml" "$P/.semgrep-exceptions" > "$P/.mobsf"
  write_xcproj "$REMOTE"; resolve "$RESOLVED" swift-nio
  commit_all "$P" project
}

setup_without_package() { # the same project without its package
  setup
  write_xcproj; git -C "$P" rm -q "$RESOLVED"; commit_all "$P" "no package"
}

write_xcproj() { # write_xcproj [text]: a project file, with the text that Xcode writes for the packages
  mkdir -p "$P/My App.xcodeproj"
  printf '{\n  "configurations": [ "Debug", "Release", ],\n  %s\n  "last-upgrade": "27.0",\n}\n' "${1:-}" > "$P/$XCPROJ"
}

resolve() { # resolve <file> [package ...]: a Package.resolved with these packages
  local file="$P/$1" package pins=""; shift
  for package in "$@"; do
    pins="$pins${pins:+, }{\"identity\": \"$package\", \"kind\": \"remoteSourceControl\",
      \"location\": \"https://github.com/apple/$package.git\", \"state\": {\"revision\": \"0123\", \"version\": \"1.0.0\"}}"
  done
  mkdir -p "$(dirname "$file")"
  printf '{"pins": [%s], "version": 3}\n' "$pins" > "$file"
}

write_manifest() { # write_manifest <file> <dependency>
  mkdir -p "$(dirname "$P/$1")"
  printf '// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(\n    name: "Kit",\n    dependencies: [\n%s\n    ]\n)\n' "$2" > "$P/$1"
}

scanned_files() { # the lockfiles given to OSV-Scanner, relative to the project
  call_of osv-scanner | tr '|' '\n' | sed -n 's|^/.*/commit/||p' | LC_ALL=C sort
}
assert_no_package() { # assert_no_package <what the case did>
  assert_status 0 "$1"; assert_shows "No Swift package"
  [ "$(calls_of osv-scanner)" = 0 ] || fail "$1: OSV-Scanner was called: $(cat "$FAKE/log")"
}
assert_no_log() { # assert_no_log <what the case did>: nothing sends the reader to a log that says no more
  case "$OUT" in *"$LOG"*) fail "$1: nothing is in the log: $OUT" ;; esac
}
assert_not_scanned() { # assert_not_scanned <reason> <what it names> <what the case did>
  assert_could_not_run osv-scanner "$3"; assert_shows "$1"; assert_shows "$2"
  ! grep -qF "No Swift package" "$SUMMARY" || fail "$3: passed too: $(cat "$SUMMARY")"
  assert_no_log "$3"
  [ "$(calls_of osv-scanner)" = 0 ] || fail "$3: OSV-Scanner was called: $(cat "$FAKE/log")"
}

REQ_ios_template_5_3_runs_the_four_tools() {
  setup; check; assert_status 0
  local tool; for tool in $TOOLS; do [ "$(calls_of "$tool")" = 1 ] || fail "$tool: $(cat "$FAKE/log")"; done
  assert_call gitleaks 'gitleaks|git|'
  assert_call mobsfscan 'mobsfscan|--type|ios|--json|'
  assert_call semgrep 'semgrep|scan|--metrics=off|--disable-version-check|--json|--config|p/swift|--config|p/security-audit|'
  assert_call osv-scanner 'osv-scanner|scan|source|--format|json|'
  for tool in $TOOLS; do assert_shows "### $(display_name "$tool")"; done
  [ -z "$(git -C "$P" status --porcelain)" ] || fail "the project changed: $(git -C "$P" status --porcelain)"
  [ -z "$(ls -A "$TMPDIR")" ] || fail "temporary files are left: $(ls -A "$TMPDIR")"
}

REQ_ios_template_5_4_runs_the_other_tools_after_a_failure() {
  setup
  local tool other
  assert_others_ran() {
    for other in $TOOLS; do
      [ "$other" = "$tool" ] || [ "$(calls_of "$other")" = 1 ] || fail "$other after $tool, $1: $(cat "$FAKE/log")"
      [ "$other" = "$tool" ] || ! grep -qF "$(display_name "$other") could not run" "$SUMMARY" || fail "$other after $tool, $1"
    done
  }
  for tool in $TOOLS; do
    finding "$tool"; check; assert_status 1 "$tool, a finding"; assert_others_ran "a finding"
    tool_reports "$tool" 3 ''; check; assert_could_not_run "$tool" "a crash"; assert_others_ran "a crash"
    clean "$tool"
    mv "$FAKE/bin/$tool" "$FAKE/$tool.away"; PATH="$FAKE/bin:/usr/bin:/bin:/usr/sbin:/sbin" check
    assert_could_not_run "$tool" "a missing tool"; assert_others_ran "missing"
    mv "$FAKE/$tool.away" "$FAKE/bin/$tool"
  done
  check; assert_status 0 "every tool runs"
}

REQ_ios_template_5_5_accepts_the_declared_exceptions() {
  setup
  local rule other
  hardening_report; check; assert_status 0 "the default rules"
  for rule in $HARDENING; do
    printf -- '---\n- severity-overrides:\n    %s: WARNING\n' "$rule" > "$P/.mobsf"; commit_all "$P" "$rule"
    check; assert_status 1 "$rule"; assert_shows "| $rule |"
    for other in $HARDENING; do
      [ "$other" = "$rule" ] || ! grep -qF "$other" "$SUMMARY" || fail "$other is reported with $rule"
    done
  done
  finding mobsfscan; check; assert_status 1 "another rule"; assert_shows "| $FOUND_BY_MOBSFSCAN |"; clean mobsfscan

  printf '# A reason\nfirst.rule\n' > "$P/.semgrep-exceptions"
  check; assert_status 0 "the files of exceptions"
  assert_call semgrep '|--exclude-rule|first.rule|'
  assert_call gitleaks "|--config|$(real "$P")/.gitleaks.toml|"
  assert_call osv-scanner "|--config|$(real "$P")/osv-scanner.toml|"
}

REQ_ios_template_5_6_names_the_finding_without_the_secret() {
  setup
  local tool round
  for round in findings failures; do
    for tool in $TOOLS; do
      finding "$tool"
      printf 'error: `key = "a\n%s"` was unexpected\nnear %s\n' "$SECRET" "$SECRET" > "$FAKE/$tool.err"
      [ "$round" = findings ] || echo 3 > "$FAKE/$tool.status"
    done
    check; assert_status 1 "$round"
    assert_shows '| github-pat | App/MainApp.swift | 7 | 0123abcd |'
    assert_shows '| ios_keychain_weak_accessibility_value | INFO | App/MainApp.swift | 8 |'
    assert_shows '| swift.webview.js-window | INFO | App/MainApp.swift | 9 |'
    assert_shows '| github.com/apple/swift-nio | 2.41.0 | GHSA-0000, CVE-1111 |'
    ! grep -qF "$SECRET" "$SUMMARY" || fail "$round: the secret is in the summary"
    case "$OUT" in *"$SECRET"*) fail "$round: the secret is in the output" ;; esac
  done
}

REQ_ios_template_5_6_names_the_log_only_when_it_says_more() {
  setup
  local tool
  for tool in $TOOLS; do
    tool_reports "$tool" 3 ''; check; assert_could_not_run "$tool" "a crash without a word"; assert_no_log "$tool"
    echo "a reason" > "$FAKE/$tool.err"; check; assert_could_not_run "$tool" "a crash"; assert_shows "$LOG"
    case "$OUT" in *"$LOG"$'\n'"a reason"*) ;; *) fail "$tool: no reason in the log: $OUT" ;; esac
    rm "$FAKE/$tool.err"; clean "$tool"
    mv "$FAKE/bin/$tool" "$FAKE/$tool.away"; PATH="$FAKE/bin:/usr/bin:/bin:/usr/sbin:/sbin" check
    assert_could_not_run "$tool" "a missing tool"; assert_no_log "$tool, missing"
    mv "$FAKE/$tool.away" "$FAKE/bin/$tool"
  done
}

REQ_ios_template_5_7_checks_every_resolved_package() {
  setup
  resolve "Packages/Kit été/Package.resolved" swift-log
  resolve Tools/Package.resolved # without a package
  printf 'Hidden export-ignore\n' > "$P/.gitattributes"; resolve Hidden/Package.resolved swift-atomics
  commit_all "$P" packages
  resolve Draft/Package.resolved swift-draft
  check; assert_status 0
  local file; for file in "$RESOLVED" "Packages/Kit été/Package.resolved" Hidden/Package.resolved; do
    scanned_files | grep -qxF "$file" || fail "$file is not scanned: $(cat "$FAKE/log")"
  done
  ! scanned_files | grep -qF Draft || fail "a file that is not committed: $(cat "$FAKE/log")"
  [ "$(grep -o '"identity": "[^"]*"' "$FAKE/lockfiles" | LC_ALL=C sort)" = '"identity": "swift-atomics"
"identity": "swift-log"
"identity": "swift-nio"' ] || fail "$(cat "$FAKE/lockfiles")"
}

# OSV-Scanner says nothing about them. The addresses were tried with it, on a vulnerable version.
REQ_ios_template_5_7_names_the_packages_that_cannot_be_compared() {
  setup_without_package
  local note="OSV-Scanner could not compare these packages with its database" address
  pin() { # pin <address> [version]
    jq -n --arg address "$1" --arg version "${2-2.41.0}" '{pins: [{identity: "swift-nio", location: $address,
      state: {revision: "0123", version: $version}}], version: 3}' > "$P/$RESOLVED"
    commit_all "$P" pin; check; assert_status 0 "$1"; [ "$(calls_of osv-scanner)" = 1 ] || fail "$1 is not scanned"
  }
  mkdir -p "$P/$(dirname "$RESOLVED")"
  for address in https://github.com/apple/swift-nio.git https://github.com/apple/swift-nio \
    http://github.com/apple/swift-nio.git https://gitlab.com/a-group/sub.group/swift_nio.git; do
    pin "$address"; ! grep -qF "$note" "$SUMMARY" || fail "$address is named"
  done
  for address in "https://x:$SECRET@github.com/apple/swift-nio.git" https://user@github.com/apple/swift-nio.git \
    https://www.github.com/apple/swift-nio.git https://github.com:443/apple/swift-nio.git https://github.com/apple/swift-nio/ \
    https://github.com/apple/swift-nio.git/ https://github.com//apple/swift-nio.git https://github.com/apple/./swift-nio \
    https://GitHub.com/apple/swift-nio.git HTTPS://github.com/apple/swift-nio.git https://github.com/apple/swift-nio.GIT \
    "https://github.com/apple/swift-nio.git?x=1" "https://github.com/apple/swift-nio#x" https://github.com/apple/swift%2Dnio \
    git@github.com:apple/swift-nio.git ssh://git@github.com/apple/swift-nio.git git://github.com/apple/swift-nio.git ""; do
    pin "$address"; assert_shows "$note"; assert_shows ": swift-nio"
    case "$OUT" in *"$SECRET"*) fail "the secret is in the output" ;; esac
  done
  pin https://github.com/apple/swift-nio.git ""; assert_shows "$note"
}

REQ_ios_template_5_7_refuses_a_resolved_file_that_cannot_be_read() {
  setup
  local content file=Packages/KIT_v2/Modules/Package.resolved
  # The last one is the form of Swift 5.5 and older: OSV-Scanner finds no package in it.
  for content in '{"pins": [' '' '{}' '[]' '{"pins": {}}' '{"pins": [1]}' '{"object": {"pins": [{"package": "swift-nio"}]}, "version": 1}'; do
    resolve "$file"; printf '%s' "$content" > "$P/$file"; commit_all "$P" content
    check; assert_not_scanned "a current Xcode must write them again" "$file" "$content"
  done
}

REQ_ios_template_5_7_refuses_a_project_file_that_cannot_be_read() {
  setup
  mkdir -p "$P/Packages/KIT_v2"; ln -s nowhere "$P/Packages/KIT_v2/Package.swift"; commit_all "$P" "a broken link"
  check; assert_not_scanned "these project files cannot be read" Packages/KIT_v2/Package.swift "a broken link"
  git -C "$P" rm -q Packages/KIT_v2/Package.swift
  write_manifest $'Kit\nb/Package.swift' '.package(url: "https://github.com/apple/swift-log.git", from: "1.0.0"),'
  commit_all "$P" "a path of two lines"; check; assert_not_scanned "$MISSING" "swift-log in Kit b/Package.swift" "a path of two lines"
}

REQ_ios_template_5_7_refuses_packages_without_versions() {
  setup_without_package
  local text
  # As Xcode writes it, then other forms that it reads.
  for text in "$REMOTE" "${REMOTE/https:\/\/github.com\//git@github.com:}" "${REMOTE/https:*.git/https:\\/\\/github.com\\/apple\\/swift-nio}" \
    "packages: [ { kind: 'remote', /* pinned */ repository: 'https://github.com/apple/swift-nio.git' } ], // end" \
    $'"packages": [\r\n    { "kind": "remote", "repository" :\r\n "https://github.com/apple/swift-nio.git" } ],\r' \
    '"packages": [ { "repository" /* a */ : /* b * // */ "https://github.com/apple/swift-nio.git" } ],' \
    $'"packages": [ { "repository": // the network\n "https://github.com/apple/swift-nio.git" } ],' \
    '"path": "a/*", "packages": [ { "repository": "https://github.com/apple/swift-nio.git" } ], "other": "*/",'; do
    write_xcproj "$text"; commit_all "$P" xcproj
    check; assert_not_scanned "$MISSING" "swift-nio in $XCPROJ" "$text"
  done
  write_xcproj '"packages": [ { "repository": "mona.LinkedList" } ],'; commit_all "$P" registry
  check; assert_not_scanned "$MISSING" "mona.linkedlist in $XCPROJ" "a registry"
  resolve "$RESOLVED"; commit_all "$P" "no pin"; check; assert_not_scanned "$MISSING" "$XCPROJ" "an empty Package.resolved"

  write_xcproj
  printf '\t\tA1 /* XCRemoteSwiftPackageReference "swift-nio" */ = {\n\t\t\tisa = XCRemoteSwiftPackageReference;\n\t\t\trepositoryURL = "https://github.com/apple/swift-nio.git";\n' > "$P/My App.xcodeproj/project.pbxproj"
  commit_all "$P" pbxproj; check; assert_not_scanned "$MISSING" "swift-nio in My App.xcodeproj/project.pbxproj" "the older project file"
  git -C "$P" rm -q "My App.xcodeproj/project.pbxproj"

  local kit="Packages/Kit été/Package.swift"
  for text in '.package(url: "https://github.com/apple/swift-nio.git", exact: "2.41.0"),' \
    '.package(name: "NIO", url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    '.package(name: networkName, url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    $'.package( // the network\n            url: "https://github.com/apple/swift-nio.git",\n from: "2.0.0"),' \
    '.package(/* net */ url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    '.package(name: "a", /* b */ url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    '.package(name: "a/*", url: "https://github.com/apple/swift-nio.git", from: "2.0.0"), // */' \
    '.package(name: "a //b", url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    $'.package(path: "../Other"),\n/*\n// */ .package(url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),'; do
    write_manifest "$kit" "$text"; commit_all "$P" manifest
    check; assert_not_scanned "$MISSING" "swift-nio in $kit" "$text"
  done
  tr '\n' '\r' < "$P/$kit" > "$FAKE/kit"; cp "$FAKE/kit" "$P/$kit"; commit_all "$P" "other line ends"
  check; assert_not_scanned "$MISSING" "swift-nio in $kit" "other line ends"
  # What the script cannot follow is never taken for a project without a package.
  for text in '.package(url: server + "swift-nio.git", from: "2.0.0"),' '.package(url: "", from: "2.0.0"),' \
    '.package(name: "a", other: 1, url: "https://github.com/apple/swift-nio.git"),' \
    '/* .package(url: server + "swift-nio.git", from: "2.0.0"), */'; do
    write_manifest "$kit" "$text"; commit_all "$P" manifest
    check; assert_not_scanned "$UNREADABLE" "$kit" "$text"
    # No Package.resolved would help.
    case "$OUT" in *"$MISSING"*) fail "$text: asks for a Package.resolved: $OUT" ;; esac
  done
  write_xcproj "$REMOTE"; commit_all "$P" "two reasons"
  check; assert_not_scanned "$MISSING" "writes: swift-nio in $XCPROJ" "two reasons"; assert_shows "$UNREADABLE"; assert_shows ": $kit"
  write_xcproj
  write_manifest "$kit" ""
  write_manifest "Packages/Kit été/Package@swift-6.2.swift" '.package(id: "mona.LinkedList", from: "1.0.0"),'
  commit_all "$P" "a manifest for a version of Swift"
  check; assert_not_scanned "$MISSING" "mona.linkedlist in Packages/Kit été/Package@swift-6.2.swift" "a manifest for a version of Swift"
}

# Another Package.resolved of the commit does not replace the one that is missing or outdated.
REQ_ios_template_5_7_refuses_a_package_that_no_resolved_file_holds() {
  setup_without_package
  write_xcproj "$REMOTE"; resolve Packages/Kit/Package.resolved swift-log; commit_all "$P" kit
  printf 'Package.resolved\n' > "$P/.gitignore"; resolve "$RESOLVED" swift-nio; commit_all "$P" "an ignored file"
  check; assert_not_scanned "$MISSING" "swift-nio in $XCPROJ" "a Package.resolved that git ignores"
  resolve "$RESOLVED" swift-log; git -C "$P" add -f "$RESOLVED"; commit_all "$P" outdated
  check; assert_not_scanned "$MISSING" "swift-nio in $XCPROJ" "an outdated Package.resolved"
  ! grep -qF swift-log "$SUMMARY" || fail "a package that is not missing: $(cat "$SUMMARY")"

  local address
  for address in "https://x:$SECRET@github.com/a/private-kit.git?token=$SECRET" "https://x:$SECRET#1@github.com/a/private-kit" \
    "https:\\/\\/x:$SECRET?1@github.com\\/a\\/private-kit.git"; do
    write_xcproj "${REMOTE/https:*.git/$address}"; commit_all "$P" credentials
    check; assert_not_scanned "$MISSING" "private-kit in $XCPROJ" "an address with credentials"
    case "$OUT" in *"$SECRET"*) fail "the secret is in the output" ;; esac
  done
}

REQ_ios_template_5_7_finds_a_named_package_among_the_pins() {
  setup
  local address
  for address in https://github.com/Apple/Swift-NIO.git/ git@github.com:apple/swift-nio.git server:swift-nio.git \
    "https://x:y@github.com/apple/swift-nio?a#b"; do
    write_xcproj "${REMOTE/https:*.git/$address}"; commit_all "$P" "$address"
    check; assert_status 0 "$address"; [ "$(calls_of osv-scanner)" = 1 ] || fail "$address: $(cat "$FAKE/log")"
  done
  # In the file of another folder too, as Xcode writes the packages of a local package.
  write_manifest Packages/Kit/Package.swift '.package(url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),'
  commit_all "$P" kit; check; assert_status 0 "a local package"
}

REQ_ios_template_5_8_passes_without_a_package() {
  setup_without_package; check; assert_no_package "no package"
  resolve "$RESOLVED"; commit_all "$P" "no pin"; check; assert_no_package "an empty Package.resolved"
  # Neither a folder of the repository, nor a comment, nor a binary, which no Package.resolved holds.
  write_xcproj '"packages": [
    { "kind": "local", "path": "Packages/Kit" },
    // { "kind": "remote", "repository": "https://github.com/apple/swift-nio.git" },
  ],'
  write_manifest Packages/Kit/Package.swift '        .package(path: "../Other"),
        .package(name: "Third", /* near */ path: "../Third"),
        // .package(url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),
    ],
    targets: [
        .binaryTarget(name: "Binary", url: "https://example.org/binary.zip", checksum: "0123"),'
  commit_all "$P" "a local package"; check; assert_no_package "a local package"
  # The checkout is not the commit.
  write_xcproj "$REMOTE"; check; assert_no_package "a package that is not committed"
}

run_case REQ_ios_template_5_3_runs_the_four_tools
run_case REQ_ios_template_5_4_runs_the_other_tools_after_a_failure
run_case REQ_ios_template_5_5_accepts_the_declared_exceptions
run_case REQ_ios_template_5_6_names_the_finding_without_the_secret
run_case REQ_ios_template_5_6_names_the_log_only_when_it_says_more
run_case REQ_ios_template_5_7_checks_every_resolved_package
run_case REQ_ios_template_5_7_names_the_packages_that_cannot_be_compared
run_case REQ_ios_template_5_7_refuses_a_resolved_file_that_cannot_be_read
run_case REQ_ios_template_5_7_refuses_a_project_file_that_cannot_be_read
run_case REQ_ios_template_5_7_refuses_packages_without_versions
run_case REQ_ios_template_5_7_refuses_a_package_that_no_resolved_file_holds
run_case REQ_ios_template_5_7_finds_a_named_package_among_the_pins
run_case REQ_ios_template_5_8_passes_without_a_package
finish
