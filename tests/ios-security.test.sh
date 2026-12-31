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
assert_not_scanned() { # assert_not_scanned <reason> <file> <what the case did>
  assert_could_not_run osv-scanner "$3"; assert_shows "$1"
  printf '%s' "$OUT" | grep -qF -e "$2" || fail "$3: $2 is not named: $OUT"
  ! grep -qF "No Swift package" "$SUMMARY" || fail "$3: passed too: $(cat "$SUMMARY")"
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

# OSV-Scanner says nothing about them.
REQ_ios_template_5_7_names_the_packages_that_cannot_be_compared() {
  setup; check; assert_status 0
  ! grep -qF "could not compare" "$SUMMARY" || fail "$(cat "$SUMMARY")"
  cat > "$P/$RESOLVED" <<JSON
{"pins": [
  {"identity": "swift-nio", "location": "https://github.com/apple/swift-nio.git", "state": {"version": "2.41.0"}},
  {"identity": "on-a-branch", "location": "https://x:$SECRET@github.com/a/on-a-branch", "state": {"branch": "main", "revision": "0123"}},
  {"identity": "over-ssh", "location": "git@github.com:a/over-ssh.git", "state": {"version": "1.0.0"}},
  {"identity": "mona.registry", "kind": "registry", "location": "", "state": {"version": "1.0.0"}}
], "version": 3}
JSON
  commit_all "$P" pins; check; assert_status 0
  assert_shows "OSV-Scanner could not compare these packages with its database, because they have no version or no https address: mona.registry, on-a-branch, over-ssh"
  case "$OUT" in *"$SECRET"*) fail "the secret is in the output" ;; esac
}

REQ_ios_template_5_7_refuses_a_resolved_file_that_cannot_be_read() {
  setup
  local content
  # The last one is the form of Swift 5.5 and older: OSV-Scanner finds no package in it.
  for content in '{"pins": [' '' '{}' '[]' '{"pins": {}}' '{"object": {"pins": [{"package": "swift-nio"}]}, "version": 1}'; do
    printf '%s' "$content" > "$P/$RESOLVED"; resolve Kit/Package.resolved swift-log; commit_all "$P" content
    check; assert_not_scanned "Package.resolved cannot be read" "$RESOLVED" "$content"
  done
}

REQ_ios_template_5_7_refuses_packages_without_versions() {
  setup_without_package
  local reason="no Package.resolved gives their versions" text
  # As Xcode writes it, then other forms that it reads.
  for text in "$REMOTE" "${REMOTE/https:\/\/github.com\//git@github.com:}" "${REMOTE/https:*.git/mona.LinkedList}" \
    "packages: [ { kind: 'remote', /* pinned */ repository: 'https://github.com/apple/swift-nio.git' } ], // end" \
    $'"packages": [\r\n    { "kind": "remote", "repository" :\r\n "https://github.com/apple/swift-nio.git" } ],\r'; do
    write_xcproj "$text"; commit_all "$P" xcproj
    check; assert_not_scanned "$reason" "$XCPROJ" "$text"
  done
  resolve "$RESOLVED"; commit_all "$P" "no pin"; check; assert_not_scanned "$reason" "$XCPROJ" "an empty Package.resolved"
  git -C "$P" rm -q "$RESOLVED"; commit_all "$P" "no Package.resolved"
  resolve "$RESOLVED" swift-nio; check; assert_not_scanned "$reason" "$XCPROJ" "a Package.resolved that is not committed"
  git -C "$P" clean -fdq

  write_xcproj
  printf '\t\tA1 /* XCRemoteSwiftPackageReference "swift-nio" */ = {\n\t\t\tisa = XCRemoteSwiftPackageReference;\n' > "$P/My App.xcodeproj/project.pbxproj"
  commit_all "$P" pbxproj; check; assert_not_scanned "$reason" "My App.xcodeproj/project.pbxproj" "the older project file"
  git -C "$P" rm -q "My App.xcodeproj/project.pbxproj"

  for text in '.package(url: "https://github.com/apple/swift-nio.git", exact: "2.41.0"),' \
    '.package(name: "swift-nio", url: "https://github.com/apple/swift-nio.git", from: "2.0.0"),' \
    $'.package( // the network\n            url: "https://github.com/apple/swift-nio.git",\n from: "2.0.0"),' \
    '.package(id: "mona.LinkedList", from: "1.0.0"),'; do
    write_manifest "Packages/Kit été/Package.swift" "$text"; commit_all "$P" manifest
    check; assert_not_scanned "$reason" "Packages/Kit été/Package.swift" "$text"
  done
  write_manifest "Packages/Kit été/Package.swift" ""
  write_manifest "Packages/Kit été/Package@swift-6.2.swift" "$text"; commit_all "$P" "a manifest for a version of Swift"
  check; assert_not_scanned "$reason" "Package@swift-6.2.swift" "a manifest for a version of Swift"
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
run_case REQ_ios_template_5_7_checks_every_resolved_package
run_case REQ_ios_template_5_7_names_the_packages_that_cannot_be_compared
run_case REQ_ios_template_5_7_refuses_a_resolved_file_that_cannot_be_read
run_case REQ_ios_template_5_7_refuses_packages_without_versions
run_case REQ_ios_template_5_8_passes_without_a_package
finish
