#!/usr/bin/env bash
# Plants one defect at a time in a generated project that has the two features, and checks that the right
# tool refuses it and says where it is, then that it accepts the project without the defect. A few changes
# that must be accepted are tried too:
#
#   tests/ios/defects.sh
#
# It needs what tests/ios/combination.sh needs, the tools that ci/install-security-tools.sh installs, on the
# PATH, and access to the Semgrep rules and to the vulnerability database.
. "$(dirname "$0")/../lib.sh"
need_copier
for tool in $TOOLS; do
  command -v "$tool" > /dev/null 2>&1 && continue
  echo "FAIL $(basename "$0"): $tool is not on the PATH. ci/install-security-tools.sh installs it." >&2
  exit 1
done
isolate_git

PROJECT="$TMP_ROOT/my project"
LOG="$TMP_ROOT/output.log" # what the current command wrote

# expect_accepted_without_the_defect <command> ...: the same command, which refused the project
expect_accepted_without_the_defect() {
  restore || fail "the defect could not be removed"
  "$@"
  expect_accepted
}

# expect_reported_only_by <tool> <text>...: as expect_reported, and the other tools found nothing
expect_reported_only_by() {
  local tools; tools="$(awk '/^### / { tool = substr($0, 5) } /^\|---/ { print tool }' "$LOG" | sort -u)"
  [ "$tools" = "$1" ] || fail_with_log "reported by: ${tools:-no tool}" "$LOG"
  expect_reported "$@"
}

add_a_view() { # a new file of the application, that RootView needs, and a new file of the tests
  cat > App/AddedView.swift <<'SWIFT'
import SwiftUI

struct AddedView: View {
    static let name = "added"

    var body: some View {
        MainTabView()
    }
}
SWIFT
  cat > AppTests/AddedViewTests.swift <<'SWIFT'
import Testing

@testable import AppModule

struct AddedViewTests {
    @Test("the added file is compiled")
    func hasItsName() {
        #expect(AddedView.name == "added")
    }
}
SWIFT
  edit App/RootView.swift 's/MainTabView()/AddedView()/'
}

REQ_ios_template_3_1_formats_only_the_given_file() {
  edit App/RootView.swift 's/^    /  /'
  edit App/MainApp.swift 's/^    /  /'
  run_check format App/RootView.swift
  expect_accepted
  [ "$(changed_files)" = App/MainApp.swift ] || fail "different from the last commit: $(changed_files)"
}

# The two tools must agree on the layout. swift-format puts a comma after the last element of a literal on several
# lines, the brace below a condition or a list of protocols on several lines, the parameters of a closure below the
# brace of a long call, and a long name of a function below "func". This name has 108 characters: a shorter one stays
# beside "func", and a longer one passes the limit of 120 characters for a line.
REQ_ios_template_3_5_accepts_what_format_writes() {
  cat > App/Formatted.swift <<'SWIFT'
import UIKit

protocol FirstProtocolWithALongName {}
protocol SecondProtocolWithALongName {}
struct Formatted: FirstProtocolWithALongName, SecondProtocolWithALongName, CustomStringConvertible, Equatable, Hashable {
    let description = "formatted"
    let values = [
        "one",
        "two"
    ]
    func isKnown(_ names: [String]) -> Bool {
        if let first = names.first(where: { $0 == description }), let last = names.last(where: { $0 != description }), first != last { return true }
        return false
    }
}
final class FormattedList {
    var title = ""
    func register() {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, indexPath, item in
            self?.title = "\(cell) \(indexPath) \(item)"
        }
        title = "\(registration)"
    }
    func `a name in backticks that says so much about what the function does that it takes a whole line of a long file`() {}
}
SWIFT
  run_check format App/Formatted.swift
  expect_accepted
  grep -q '"two",$' App/Formatted.swift && grep -q '^{$' App/Formatted.swift &&
    grep -q '^ *\[weak self\]' App/Formatted.swift && grep -q '^ *func$' App/Formatted.swift ||
    fail "swift-format has another layout now: $(cat App/Formatted.swift)"
  run_check lint
  expect_accepted
}

# Without it, a refusal below could have another cause than the defect.
REQ_ios_template_9_3_accepts_a_project_without_a_defect() {
  run_check fast
  expect_accepted
  run_security ios
  expect_accepted
}

REQ_ios_template_9_3_refuses_a_formatting_defect() {
  edit App/RootView.swift 's/^    /  /'
  run_check lint
  expect_refused
  expect_named App/RootView.swift:4: "[Indentation]"
  expect_accepted_without_the_defect run_check lint
}

REQ_ios_template_9_3_refuses_a_lint_defect() {
  cat > App/Defect.swift <<'SWIFT'
func text(_ y: Any) -> String {
    let x = y as! String
    return x
}
SWIFT
  run_check lint
  expect_refused
  expect_named App/Defect.swift:2: "(force_cast)"
  expect_accepted_without_the_defect run_check lint
}

REQ_ios_template_3_8_refuses_a_compiler_warning() {
  cat > App/Defect.swift <<'SWIFT'
func defect() {
    let unused = 1
}
SWIFT
  run_check fast
  expect_refused
  expect_named "the build failed"
  expect_named App/Defect.swift:2: "'unused' was never used"
  expect_accepted_without_the_defect run_check fast
}

REQ_ios_template_9_3_refuses_a_failing_test() {
  edit AppTests/LocalizationTests.swift 's/developmentLocalization == "en"/developmentLocalization == "fr"/'
  run_check fast
  expect_refused
  expect_named "the tests failed"
  expect_named "REQ-ios-template-2.2 shows its texts in French or in English"
  expect_named 'developmentLocalization == "fr"'
  expect_accepted_without_the_defect run_check fast
}

# The tests run inside the application, which opens its store at its start. It cannot read the one of the previous
# run, whose property has another type.
REQ_ios_template_3_6_tests_after_a_change_of_the_model() {
  edit App/Storage/Item.swift 's/^    var title: String$/&\
    var rank = 0/'
  run_check fast
  expect_accepted
  edit App/Storage/Item.swift 's/var rank = 0/var rank = "first"/'
  run_check fast
  expect_accepted
}

REQ_ios_template_1_9_compiles_a_new_file() {
  add_a_view
  run_check fast
  expect_accepted
  ios_test_results . > "$LOG"
  expect_named "Passed the added file is compiled"
  # The project file is not among them.
  [ "$(changed_files)" = "App/RootView.swift
App/AddedView.swift
AppTests/AddedViewTests.swift" ] || fail "different from the last commit: $(changed_files)"
}

# The same files as above, which "fast" accepts when nothing is pushed.
REQ_ios_template_7_2_refuses_an_uncommitted_file() {
  add_a_view
  rm -f .build/check-output.log
  CHECK_PUSHED_COMMITS="$(git rev-parse HEAD)" run_check fast
  expect_refused
  expect_named "the checkout holds files that differ from the pushed commit"
  expect_named "?? App/AddedView.swift"
  [ ! -e .build/check-output.log ] || fail "it was built"
  commit_all . "Add the files"
  CHECK_PUSHED_COMMITS="$(git rev-parse HEAD)" run_check fast
  expect_accepted
}

REQ_ios_template_9_3_refuses_a_vulnerable_package() {
  local directory
  directory="$(echo *.xcodeproj)/project.xcworkspace/xcshareddata/swiftpm"
  mkdir -p "$directory"
  cat > "$directory/Package.resolved" <<'JSON'
{
  "pins" : [
    {
      "identity" : "swift-nio",
      "kind" : "remoteSourceControl",
      "location" : "https://github.com/apple/swift-nio.git",
      "state" : {
        "revision" : "ece5057615d1bee848341eceafdf04ca54d60177",
        "version" : "2.41.0"
      }
    }
  ],
  "version" : 3
}
JSON
  commit_all . "Plant a defect"
  run_security ios
  expect_reported_only_by OSV-Scanner github.com/apple/swift-nio 2.41.0 GHSA-7fj7-39wj-c64f
  expect_accepted_without_the_defect run_security ios
}

REQ_ios_template_9_3_refuses_insecure_code() {
  cat > App/Keychain.swift <<'SWIFT'
import Foundation
import Security

func save(_ data: Data) -> OSStatus {
    let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrAccessible: kSecAttrAccessibleAlways,
        kSecValueData: data,
    ]
    return SecItemAdd(query as CFDictionary, nil)
}
SWIFT
  commit_all . "Plant a defect"
  run_security ios
  expect_reported_only_by mobsfscan ios_keychain_weak_accessibility_value App/Keychain.swift
  expect_accepted_without_the_defect run_security ios
}

REQ_ios_template_9_3_refuses_a_secret() {
  printf 'let token = "%s"\n' "$SECRET" > App/Service.swift
  commit_all . "Plant a defect"
  git rm -q App/Service.swift
  commit_all . "Remove the file, not the secret of the history"
  run_security ios
  # First, so that no message below can show it.
  ! grep -qF -e "${SECRET#gh?_}" "$LOG" || fail "the output holds the secret"
  expect_reported_only_by gitleaks github-pat App/Service.swift
  expect_accepted_without_the_defect run_security ios
}

# try_and_name <function>: try, with the name of the case also before it starts
try_and_name() { echo "...  $1"; try "$1"; }

show_progress
"$REPO/tests/ios/generate.sh" navigation-swiftdata "$PROJECT" || exit 1
FRESH="$(git -C "$PROJECT" rev-parse HEAD)" && cd "$PROJECT" || exit 1

try_and_name REQ_ios_template_3_1_formats_only_the_given_file
try_and_name REQ_ios_template_3_5_accepts_what_format_writes
try_and_name REQ_ios_template_9_3_accepts_a_project_without_a_defect
try_and_name REQ_ios_template_9_3_refuses_a_formatting_defect
try_and_name REQ_ios_template_9_3_refuses_a_lint_defect
try_and_name REQ_ios_template_3_8_refuses_a_compiler_warning
try_and_name REQ_ios_template_9_3_refuses_a_failing_test
try_and_name REQ_ios_template_3_6_tests_after_a_change_of_the_model
try_and_name REQ_ios_template_1_9_compiles_a_new_file
try_and_name REQ_ios_template_7_2_refuses_an_uncommitted_file
try_and_name REQ_ios_template_9_3_refuses_a_vulnerable_package
try_and_name REQ_ios_template_9_3_refuses_insecure_code
try_and_name REQ_ios_template_9_3_refuses_a_secret
finish
