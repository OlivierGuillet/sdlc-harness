# iOS Project Template and Shared CI: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `new-project.sh --platform ios` creates an iOS project with its checks and CI, and `copier update` keeps that tooling current, without a change for Android projects.

**Architecture:** The Copier template gains `project/ios/`, an Xcode project written as plain files. Its `scripts/check.sh` lints on any system and builds and tests on the Mac, in a simulator of its own. A reusable workflow, `ios-quality.yml`, lints and runs the four security tools on Linux; the code of the security script that does not depend on the platform moves to a common file.

**Tech Stack:** bash 3.2, `jq`, `git`, Copier 9.19.3, Xcode 27.3 (Swift and swift-format 6.4.4), SwiftLint 0.65.1, SwiftUI, SwiftData, Swift Testing, GitHub Actions, gitleaks, OSV-Scanner, Semgrep, mobsfscan.

**Spec:** `docs/specs/ios-template/design.md` (IDs `REQ-ios-template-<N>.<M>`). ADRs 0009 to 0011 in `docs/adr/`.

**Reference application:** `.superpowers/sdd/ios-template/spike/` in this worktree (git-ignored): an application named "My App" with both features, that Xcode 27.3 built and tested. Take from it the Xcode project, the scheme, the string catalog, the assets and the SwiftData code. Its navigation is a first draft: Task 3 says what it must become.

## Global Constraints

- Scripts run with bash 3.2: no associative array, no `mapfile`, no `${var,,}`, no `timeout`, no `realpath`. Every path may contain a space or an accent.
- Versions, exactly: SwiftLint 0.65.1; Copier 9.19.3; gitleaks 8.30.1, OSV-Scanner 2.8.1, Semgrep 1.190.0, mobsfscan 1.2.0, as `ci/install-security-tools.sh` already installs them. Xcode 27.2 is the minimum of a generated project, 27.3 the version of the CI. Minimum iOS 18.0 by default.
- SHA-256 of SwiftLint 0.65.1: `portable_swiftlint.zip` `c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0`; `swiftlint_linux_amd64.zip` `caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d`.
- `plugins/`, `dotfiles/` and `templates/ios-setup.sh` do not change. The first two never mention Copier or `project/ios` (`tests/layering.test.sh`).
- An Android project is generated, checked and updated as before. Existing Android tests keep their assertions, except those that this plan names.
- The repository is public: no token, no private address, no Apple team identifier, no machine-specific path, and no string that looks like a secret, in any versioned file. Tests assemble fake secrets while they run.
- No secret value ever reaches a log, a summary or a report that is kept.
- External commands never wait for an answer: non-interactive flags, standard input from `/dev/null`.
- No git tag is created by any task or test in this repository. Tests that need tags use a temporary repository.
- Tests come first. A bash test function is named `REQ_ios_template_<N>_<M>_<what>`; a Swift test is `@Test("REQ-ios-template-<N>.<M> <what>")`.
- The quick tests (`tests/*.test.sh`) need no Xcode, no simulator and no network, and pass on macOS and Linux. The tests that build are in `tests/ios/`.
- Tests that need Copier call `need_copier`.
- Work on this Mac touches no simulator other than `Harness tests`, and deletes the one it created at the end of a task. Never use `pkill` or `killall`. Never write to `~/.gradle`, `~/.m2`, `~/Library/Android` or `~/.claude`.
- Commit messages are plain imperative sentences in English, with no prefix. Commit on `feat/ios-template` only; never push, merge or tag.
- The pre-commit hook of this repository is fixed, not bypassed, when it refuses a commit.

## Review Focus

Conditions the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. The processes that the check script starts inherit its lock and outlive it: the next run would wait for ever. They must not hold the lock (Task 5).
2. A download of SwiftLint is cut in the middle, or two runs download at once: the next run must not find half a tool (Task 4).
3. The project has no commit yet, or `git` lists a Swift file that was deleted but not committed: `format` and `lint` go on without it (Task 4).
4. The project is in a worktree or its name has an accent and a space: every command works (Tasks 4 and 5).
5. A project adds a package: Xcode writes `Package.resolved` deep inside `My App.xcodeproj`, and the vulnerability check finds it (Task 6).

## File Structure

| File | Responsibility |
|---|---|
| `copier.yml` | Gains `ios`, its questions and its exclusions |
| `project/ios/` | The template. Only the Xcode project, the scheme, the README, `MainApp`, `RootView`, the catalog and the answers file end in `.jinja` |
| `project/ios/scripts/check.sh` | The check script, a plain file |
| `ci/security-lib.sh` | What both security scripts share. Sourced, never run |
| `ci/android-security.sh`, `ci/ios-security.sh` | What each platform scans, and with which rules |
| `ci/mobsfscan-accepted.txt` | Gains the hardening rules of iOS |
| `.github/workflows/ios-quality.yml` | The shared workflow |
| `.github/workflows/ci.yml`, `tests/changed.sh` | The CI of this repository |
| `templates/githooks/pre-push` | Gains `CHECK_PUSHED_COMMITS` |
| `new-project.sh` | Gains `--platform` and `--min-ios` |
| `tests/check-script-ios.test.sh`, `tests/ios-security.test.sh` | New quick tests |
| `tests/ios/generate.sh`, `combination.sh`, `defects.sh` | Tests that build |

---

### Task 1: Common part of the security scripts

**Files:**
- Create: `ci/security-lib.sh`
- Modify: `ci/android-security.sh`
- Test: `tests/android-security.test.sh` (unchanged), `tests/workflows.test.sh` if it lists the files of `ci/`

**Interfaces:**
- Produces `ci/security-lib.sh`, sourced by a script that has set `here` and calls:
  - `security_setup <project>`: checks the argument, sets `project`, `work`, `commit`, `report`, `errors`, `rows`, `failed=0`, the exit trap, and exports the commit.
  - `run_gitleaks`; `run_mobsfscan <type>`; `run_semgrep <rule set> ...`; `scan_lockfiles <lockfile> ...`, the end of today's `run_osv_scanner`, from the configuration on.
  - `say`, `could_not_run <tool> <reason>`, `installed`, `run`, `write_rows`, `conclude`, `mask_errors`, as today.
  - `require_jq`: exits 1 after today's message without `jq`.
- `ci/android-security.sh` keeps its usage, its order, `list_release_dependencies`, and the call of `scan_lockfiles`.

- [ ] **Step 1: Run `tests/android-security.test.sh`** and keep its output: it is the reference.
- [ ] **Step 2: Move the functions** without changing their text, except for the parameters above. The usage message keeps the name of the script that was called.
- [ ] **Step 3: Run the same test, unchanged.** Same cases, all pass. Run `shellcheck` on both files if it is installed.
- [ ] **Step 4: Commit** "Move the platform-neutral security checks to a common file".

### Task 2: iOS template without features

**Files:**
- Modify: `copier.yml`, `tests/lib.sh`, `tests/template.test.sh`, `tests/android/generate.sh`, `docs/specs/android-template/design.md` (criterion 1.2 struck through: `(removed 2026-12-31: replaced by REQ-ios-template-1.1)`)
- Create: everything under `project/ios/` except `scripts/`, `.github/` and the feature files
- Test: `tests/template.test.sh`

**Interfaces:**
- `copier.yml`: `platform` has the choices `android` and `ios` and no default. `bundle_id`, `min_ios` (text, default `"18.0"`) and `swiftdata` have `when: "{{ platform == 'ios' }}"`; `application_id`, `min_sdk`, `hilt` and `room` have the opposite; `navigation` has no condition and a help text for each platform. The computed `package_path` must not fail for iOS.
- `tests/lib.sh`: `generate` gives `platform=android` unless `platform=` is among its arguments, and with `platform=ios` the default ID is `bundle_id=com.example.myapp`. `render_ios <directory> [question=value ...]` is `render` with `platform=ios`.
- Names for later tasks: folders `App/` and `AppTests/`; modules `AppModule` and `AppModuleTests`; `App/MainApp.swift` with `struct MainApp: App`; `App/RootView.swift` with `struct RootView: View`; target, scheme and product `<project_name>`, tests `<project_name>Tests`.

Template files: `{{ project_name }}.xcodeproj/project.xcproj.jinja` and `xcshareddata/xcschemes/{{ project_name }}.xcscheme.jinja`, `App/MainApp.swift.jinja`, `App/RootView.swift.jinja`, `App/Resources/Localizable.xcstrings.jinja`, `App/Resources/Assets.xcassets`, `AppTests/RootViewTests.swift`, `AppTests/LocalizationTests.swift`, `.swift-format`, `.swiftlint.yml`, `.gitignore`, `.gitleaks.toml`, `.mobsf`, `.semgrep-exceptions`, `osv-scanner.toml`, `README.md.jinja`, `{{ _copier_conf.answers_file }}.jinja`.

- [ ] **Step 1: Write the failing rendering tests** in `tests/template.test.sh`. `REQ_android_template_1_2_offers_android_only` is deleted; the others stay.

| Test | Asserts |
|---|---|
| `REQ_ios_template_1_1_asks_the_questions_of_the_platform` | the choices are `android` and `ios`, `platform` has no default and Copier fails without it; the answers file of an Android project holds exactly the keys it had (`application_id`, `hilt`, `min_sdk`, `navigation`, `platform`, `project_name`, `room`), that of an iOS project `bundle_id`, `min_ios`, `navigation`, `platform`, `project_name`, `swiftdata` |
| `REQ_ios_template_1_3_refuses_an_invalid_bundle_identifier` | `myapp`, `com..x`, `com.example.`, `com.1app`, `com.my_app`, `com.app-`, `com.ex ample` refused with no file written; `com.example.my-app` and `com.Example.App` accepted |
| `REQ_ios_template_1_3_refuses_a_minimum_version_out_of_range` | `17.0`, `19.0`, `25.4`, `28.0`, `18` and `latest` refused; `18.0`, `18.6`, `26.0` and `27.2` accepted; `18.0` without an answer |
| `REQ_ios_template_1_4_uses_the_name_and_the_identifier` | with `project_name="Été 2-b"`: the paths and names of the project, the scheme and the targets; `INFOPLIST_KEY_CFBundleDisplayName`; `PRODUCT_BUNDLE_IDENTIFIER` is the ID, then the ID with `.tests`; `IPHONEOS_DEPLOYMENT_TARGET` is the answer |
| `REQ_ios_template_1_7_holds_no_path_nor_team` | the assertions of Android 1.7, and no `DEVELOPMENT_TEAM` |
| `REQ_ios_template_1_9_uses_synchronized_folders` | the two folders are of kind `folder` with one target each, and no `.swift` file is named in the project |
| `REQ_ios_template_1_10_leaves_android_projects_alone` | an Android project with the three features has no `.swift`, `.xcodeproj`, `.swiftlint.yml` or `.swift-format` |
| `REQ_ios_template_2_7_uses_swift_6_and_no_package` | `SWIFT_VERSION` is `6.0`, `SWIFT_TREAT_WARNINGS_AS_ERRORS` is `YES`, and the project names no package |
| `REQ_ios_template_2_8_supports_iphone_and_ipad` | `TARGETED_DEVICE_FAMILY` is `1,2` |
| `REQ_ios_template_5_9_has_one_exception_file_per_security_tool` | the four files exist and the README names each one |

  `project.xcproj` is JSON with trailing commas: the tests remove them with `sed`, then use `jq`.
- [ ] **Step 2: Run them.** They fail: the platform `ios` is refused.
- [ ] **Step 3: Write the questions and the files** from the reference. What the reference does not settle:
  - Without navigation, `RootView` shows the text `homeGreeting`, "Hello, world!" and "Bonjour !", centred on the background colour of the system.
  - Build settings: those of the reference, with `ALWAYS_SEARCH_USER_PATHS` set to `NO`.
  - `.swift-format`: version 1, 120 columns, 4 spaces. `.swiftlint.yml`: the default rules, `disabled_rules: [statement_position]`, `excluded: [.build]`.
  - `.gitignore`: `.build/`, `DerivedData/`, `xcuserdata/`, `.DS_Store`, `*.xcresult`.
  - The README covers: requirements (Xcode 27.2, an iOS simulator runtime), the commands of `check.sh`, the simulator `Harness tests` and how to remove it, what GitHub does not check, signing for a device, the table of exception files, packages and the limit of Dependabot, `copier update`, `git config core.hooksPath .githooks` for a new clone.
- [ ] **Step 4: Write the Swift tests.** `RootViewTests`: `REQ-ios-template-2.1 shows a light or dark screen` puts `RootView` in a window with each interface style and compares the luminance of its rendered background with 0.5. `LocalizationTests`: `REQ-ios-template-2.2 shows its texts in French or in English` resolves each key of the catalog for `fr`, `en` and `de`: the German value is the English one, the French one differs.
- [ ] **Step 5: Run `tests/template.test.sh`.** All pass, Android cases included.
- [ ] **Step 6: Build and test** a generated project on this Mac with the commands of Task 5, Step 3, on a simulator created for it. Both Swift tests pass, with "My App" and with "Été 2-b".
- [ ] **Step 7: Commit** "Add the iOS template without optional features".

### Task 3: Navigation and SwiftData

**Files:**
- Modify: `project/ios/App/MainApp.swift.jinja`, `RootView.swift.jinja`, `App/Resources/Localizable.xcstrings.jinja`
- Create: the feature files, each included by its name
- Test: `tests/template.test.sh`

**Interfaces:**

| Feature | Files |
|---|---|
| `navigation` | `App/Navigation/Destination.swift`, `App/Navigation/NavigationState.swift`, `App/Navigation/MainTabView.swift`, `App/Navigation/HomeDetailView.swift`, `AppTests/NavigationTests.swift` |
| `swiftdata` | `App/Storage/Item.swift`, `App/Storage/ItemStore.swift`, `AppTests/ItemStoreTests.swift` |

- `enum Destination: String, CaseIterable, Codable, Identifiable { case home, favorites, profile }`, with `title: LocalizedStringResource` and `symbol: String`.
- `@Observable final class NavigationState` with `var selected: Destination`, `var paths: [Destination: [String]]`, `init(restoring data: Data?)` that falls back to `.home` and empty paths on `nil` or unreadable data, and `var restorationData: Data`.
- `struct ItemStore { init(context: ModelContext); func insert(_ item: Item) throws; func item(id: UUID) throws -> Item?; func items() throws -> [Item]; func delete(_ item: Item) throws }`. `items()` sorts by title.

- [ ] **Step 1: Write the failing test** `REQ_ios_template_1_5_contains_the_chosen_features_only`: for each of the four combinations, presence and absence of the files above, of `SwiftData` in `MainApp.swift` and of each text of the catalog; each text of the catalog is used in a Swift file; the catalog is valid JSON; no `{%`, no `{{` outside `${{`, no double blank line in a Swift file.
- [ ] **Step 2: Run it.** It fails on the first feature.
- [ ] **Step 3: Write the Swift tests.**
  - `REQ-ios-template-2.3 each destination shows its own screen`: the three titles differ, and `MainTabView` hosted in a window with each selection shows the title of that destination.
  - `REQ-ios-template-2.4 a destination keeps its state`: a path set for `home` is the same after `favorites` was selected and left.
  - `REQ-ios-template-2.5 the destination is restored`: `NavigationState(restoring: state.restorationData)` has the same selection and paths; `nil` and `Data("x".utf8)` give `.home`. A hosted `MainTabView` writes its scene storage when the selection changes.
  - `REQ-ios-template-2.6 an item is inserted, read, listed and deleted`, with a store in memory.
- [ ] **Step 4: Write the feature files.** `MainTabView` has one `NavigationStack` per destination, bound to its path, and saves `restorationData` with `@SceneStorage("navigation")`. The home screen links to `HomeDetailView`. `Tab(_:systemImage:value:)` with a `LocalizedStringResource` needs iOS 26: use `Tab(value:content:label:)`. `MainApp` creates the container and passes an `ItemStore` to `RootView` through the environment.
- [ ] **Step 5: Run `tests/template.test.sh`**, then build and test the four combinations as in Task 2, Step 6. All pass.
- [ ] **Step 6: Commit** "Add navigation and SwiftData to the iOS template".

### Task 4: Check script: format and lint

**Files:**
- Create: `project/ios/scripts/check.sh` (executable)
- Test: `tests/check-script-ios.test.sh`

**Interfaces:**
- Produces: `scripts/check.sh format [file ...] | lint | fast | full | env`. Status 2 and the usage for a wrong command or argument. In this task `fast` and `full` run `lint` only.
- SwiftLint is at `.build/tools/swiftlint-0.65.1/swiftlint`. `swift_format <argument> ...` calls `xcrun swift-format` on macOS and `swift format` on Linux.

The tests copy the script into a git repository with a space and an accent in its name, with fake `uname`, `xcrun`, `swift`, `curl`, `shasum`, `unzip` and `lockf` at the front of the `PATH`, which log their arguments. The fake `unzip` installs a fake `swiftlint`.

- [ ] **Step 1: Write the failing tests.**

| Test | Asserts |
|---|---|
| `REQ_ios_template_3_1_formats_the_given_files` | one call with `format --in-place` and only the `.swift` files, also when a name has a space, an accent or starts with `-` |
| `REQ_ios_template_3_2_ignores_other_files` | `format README.md`: status 0 and no call |
| `REQ_ios_template_3_3_formats_every_file` | without an argument: tracked and new Swift files, not the ignored ones, nor one deleted without a commit; in a repository without a commit too |
| `REQ_ios_template_3_4_names_a_file_that_cannot_be_formatted` | swift-format fails: its status is not 0, and the name and the reason are on standard error; a file that does not exist is named and refused |
| `REQ_ios_template_3_5_runs_both_linters` | `lint` calls `lint --strict` of swift-format, then SwiftLint with `lint --strict --quiet --disable-sourcekit --config .swiftlint.yml` and the files; both run when the first fails; status not 0 if one fails; same calls with `uname` saying `Linux`; without any Swift file, status 0 |
| `REQ_ios_template_3_12_refuses_a_wrong_call` | no command, `other`, `lint x`, `fast x`, `full x`, `env x`: status 2, the usage, no call |
| `REQ_ios_template_3_13_pins_swiftlint` | the URL holds `0.65.1` and the file of the system; the checksum is the one of the Global Constraints; a wrong checksum fails, says so and installs nothing; a second run downloads nothing; a download that stops in the middle leaves nothing that the next run would use; an unknown system is refused |
| `REQ_ios_template_3_11_says_what_is_missing` | no network: the message names SwiftLint and its address; no `xcrun swift-format`: names Xcode |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the script.** The download goes to a directory made with `mktemp -d` inside `.build/tools`, is checked, unpacked there, then moved into place with one `mv`; the Linux archive holds `swiftlint-static`, which is installed as `swiftlint`. File lists come from `git ls-files -z --cached --others --exclude-standard -- '*.swift'` and go through `xargs -0`.
- [ ] **Step 4: Run the tests,** then `format`, `lint` and a lint defect with the real tools in a generated project. A fresh project of each combination passes `lint`.
- [ ] **Step 5: Commit** "Add formatting and lint to the check script of iOS projects".

### Task 5: Check script: build, tests and push

**Files:**
- Modify: `project/ios/scripts/check.sh`, `templates/githooks/pre-push`
- Test: `tests/check-script-ios.test.sh`, `tests/pre-push.test.sh`

**Interfaces:**
- Consumes: Task 4.
- Produces: `env` prints `XCODE=<version>`, `SIMULATOR=<iOS version>` and `SWIFTLINT=<version>` and creates nothing. `CHECK_TEST_TIMEOUT` in seconds, default 300. `CHECK_PUSHED_COMMITS`, commit identifiers separated by spaces, given by the pre-push hook to `check.sh fast` on every platform.
- The simulator is named `Harness tests`. The lock is `harness-ios-check.lock` in the directory that `getconf DARWIN_USER_TEMP_DIR` gives, the same for every session of the user. Results are in `.build/tests.xcresult`, products in `.build/DerivedData`.

- [ ] **Step 1: Write the failing tests**, with a fake `xcodebuild` and an `xcrun` that answers `simctl` and `xcresulttool` from JSON files of the case. The fake `lockf` uses `flock` on Linux.

| Test | Asserts |
|---|---|
| `REQ_ios_template_3_6_builds_and_tests_on_the_simulator` | the two commands of Step 3, in this order, with the identifier of `Harness tests`; status not 0 when either fails; the tests do not run after a failed build |
| `REQ_ios_template_3_6_shows_the_reason_of_a_failed_test` | the name and the text of each failure of the result bundle; when the bundle cannot be read, the output of `xcodebuild` |
| `REQ_ios_template_3_7_tests_even_when_the_lint_fails` | both run, status not 0 |
| `REQ_ios_template_3_10_builds_the_release` | `full` adds the release command of Step 3; not after a failure of `fast` |
| `REQ_ios_template_3_11_creates_its_simulator` | missing: created on the newest available iOS runtime, `27.10` after `27.9`, with the first iPhone of its supported types; present: kept; on an older runtime than the newest: deleted and created again; other devices never named in a call that creates, starts, stops or deletes |
| `REQ_ios_template_3_11_says_which_xcode_is_missing` | no Xcode, command line tools only, Xcode 27.1, no iOS runtime: status not 0 and the message with the version found, `xcode-select` or `xcodebuild -downloadPlatform iOS` |
| `REQ_ios_template_3_6_runs_one_check_at_a_time` | a second run says that it waits, starts nothing before the first one ends, then passes; a process left behind by a run does not keep the lock |
| `REQ_ios_template_3_6_stops_blocked_tests` | with `CHECK_TEST_TIMEOUT=1` and tests that sleep: status not 0, the reason, the simulator shut down, the process gone; a value that is not a number is refused |
| `REQ_ios_template_3_6_cleans_up_when_interrupted` | `TERM` during the tests: `xcodebuild` stopped and the simulator shut down; `TERM` while it waits for the lock: neither |
| `REQ_ios_template_7_2_refuses_what_is_not_pushed` | with `CHECK_PUSHED_COMMITS`: another commit than `HEAD`, a changed file, a staged file, a new file: status not 0, the commit or the files named, no call; a clean checkout, or only ignored files: the check runs; without the variable, a new file is accepted |

  In `tests/pre-push.test.sh`: `REQ_ios_template_7_1_scans_then_checks` (the scan first, the check not run after a finding) and `REQ_ios_template_7_2_gives_the_pushed_commits` (the variable holds each pushed commit once, and is absent from a call by another way).
- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the commands.** `P` is the only `*.xcodeproj` at the root, `S` its name without the extension; none or several is an error that says so.
  - `xcodebuild build-for-testing -project P -scheme S -destination "platform=iOS Simulator,id=U" -derivedDataPath .build/DerivedData -quiet`
  - `xcodebuild test-without-building` with the same options, `-parallel-testing-enabled NO -resultBundlePath .build/tests.xcresult`, after deleting the old bundle
  - `xcrun xcresulttool get test-results summary --path .build/tests.xcresult`, field `testFailures[]`
  - `xcodebuild build -project P -scheme S -configuration Release -destination generic/platform=iOS -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO -quiet`
  - `xcrun simctl bootstatus U -b` starts the simulator and waits for it.
  - The lock is `lockf` on a file descriptor, closed for every child (`9>&-`).
  - The time limit follows the pattern of `plugins/harness-sdlc/hooks/scripts/check-fast.sh`: a process group and a timer.
- [ ] **Step 4: Run the quick tests**, on this Mac, with `/bin/bash`.
- [ ] **Step 5: Try the real script** on a generated project with both features: `env`; `full` cold, then `fast` twice, with their durations in the report; two `fast` at once, from two projects; `kill -TERM` during the tests, then `fast` again passes; a compiler warning and a failing test are refused with their reason; `git status` is empty after each (REQ-ios-template-3.8 and 3.9 are automated in Task 8).
- [ ] **Step 6: Run `tests/check-fast.test.sh`, `tests/pre-push.test.sh`, `tests/secret-scan.test.sh`** and `tests/check-script.test.sh`: the other platforms are not affected.
- [ ] **Step 7: Commit** "Build and test iOS projects on a simulator, and check what a push sends".

### Task 6: Security checks of iOS projects

**Files:**
- Create: `ci/ios-security.sh` (executable)
- Modify: `ci/mobsfscan-accepted.txt`, `ci/install-security-tools.sh` (comments only)
- Test: `tests/ios-security.test.sh`

**Interfaces:**
- Consumes: `ci/security-lib.sh` (Task 1).
- Produces: `ci/ios-security.sh <project>`, with the status, the output and the summary of the Android script.

- [ ] **Step 1: Write the failing tests**, with fake tools as in `tests/android-security.test.sh`. Helpers that both files need move to `tests/lib.sh`.

| Test | Asserts |
|---|---|
| `REQ_ios_template_5_3_runs_the_four_tools` | each called once; `mobsfscan --type ios`; Semgrep with `p/swift` and `p/security-audit` |
| `REQ_ios_template_5_4_runs_the_other_tools_after_a_failure` | for each tool that fails or is missing, the three others run and the status is 1 |
| `REQ_ios_template_5_5_accepts_the_declared_exceptions` | `ios_cert_pinning`, `ios_custom_keyboard_disabled`, `ios_detect_reversing`, `ios_jailbreak_detect` and `ios_keyboard_cache` accepted, reported again when `.mobsf` names them; another rule refused; `.semgrep-exceptions`, `.gitleaks.toml` and `osv-scanner.toml` given to their tool |
| `REQ_ios_template_5_6_names_the_finding_without_the_secret` | tool, rule and file in the summary; the assembled secret nowhere |
| `REQ_ios_template_5_7_checks_every_resolved_package` | each `Package.resolved` of the commit is given, also the one inside `My App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm`; one that is not committed is not |
| `REQ_ios_template_5_8_passes_without_a_package` | no `Package.resolved` and no package in the project: "No Swift package", status 0, OSV-Scanner not called; a `Package.resolved` whose `pins` is empty: the same |
| `REQ_ios_template_5_7_refuses_packages_without_versions` | `project.xcproj` or a `Package.swift` names a remote package and there is no `Package.resolved`: "could not run", status 1 |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the script.** A remote package is a `"repository"` key with an address in `project.xcproj`, or `.package(url:` in a `Package.swift`.
- [ ] **Step 4: Run both security test files,** then the real tools (installed in a temporary directory; Python 3.10 to 3.14 is given by the controller) on: a fresh project with both features, status 0; the same with SwiftNIO 2.41.0 in `Package.resolved`, status 1 with `GHSA-7fj7-39wj-c64f`; with `kSecAttrAccessibleAlways` in a Swift file, status 1 with `ios_keychain_weak_accessibility_value`.
- [ ] **Step 5: Commit** "Run the four security tools on iOS projects".

### Task 7: Shared workflow, CI call, Dependabot and updates

**Files:**
- Create: `.github/workflows/ios-quality.yml`, `project/ios/.github/workflows/ci.yml`, `project/ios/.github/dependabot.yml`
- Modify: `copier.yml` (`_exclude`)
- Test: `tests/workflows.test.sh`, `tests/template.test.sh`, `tests/template-update.test.sh`

**Interfaces:**
- Consumes: `scripts/check.sh lint`, `ci/install-security-tools.sh`, `ci/ios-security.sh`.
- Produces: the reusable workflow with the optional input `artifact`, as in `android-ci.yml`; its only job is `check`, named `Check`, on `ubuntu-24.04`, 15 minutes at most.

- [ ] **Step 1: Write the failing tests.** Each case of `tests/workflows.test.sh` and of the two template tests that applies to iOS gets its twin, with the ID of the iOS criterion:

| Criteria | Asserts |
|---|---|
| 5.1, 5.11, 5.12 | the call at `@v1`, on `pull_request` and `push` to `main`; read access only and no secret; the concurrency group of Android |
| 5.2, 5.3, 5.4 | the steps "Check the lint" and "Check the security" run these scripts; the second runs when the first failed |
| 5.10 | every action has a full SHA, the same as in `android-ci.yml` |
| 5.13 | no workflow of `project/` nor `ios-quality.yml` names a macOS or Windows runner. The Android case that covers every workflow of this repository leaves out `ci.yml` |
| 5.14 | the summary says that the application was neither built nor tested and names `scripts/check.sh fast`, also after a failure |
| 6.1 | Dependabot: `swift` and `github-actions`, weekly, directory `/`, at most 5 pull requests, `OlivierGuillet/sdlc-harness*` ignored |
| 4.1, 4.2 | the update tests of Android on the tooling files `scripts/check.sh`, `.swift-format`, `.swiftlint.yml`, `.github/workflows/ci.yml`, `.github/dependabot.yml`, `.copier-answers.yml`, and on every other file; a deleted `dependabot.yml` stays deleted; every file is of one kind; the project named "Été 2-b" too |
| 1.10 | an Android project generated from the template at commit `302ac1c`, then updated to the working tree: only `.copier-answers.yml` differs, and nothing is added. The case is skipped when the clone does not hold this commit, except when `CI` is set, where the checkout of the job `tests` gets the full history |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the files.** Steps of the job: check out or unpack the project, check out `ci` of this repository, lint, install the tools, security, summary. The exclusions gain `/App/`, `/AppTests/` and `/*.xcodeproj/`.
- [ ] **Step 4: Run the three test files.** All pass.
- [ ] **Step 5: Commit** "Add the shared workflow of iOS projects".

### Task 8: Tests that build

**Files:**
- Create: `tests/ios/generate.sh`, `tests/ios/combination.sh`, `tests/ios/defects.sh`
- Modify: `tests/lib.sh` (what they share with `tests/android/`)

**Interfaces:**
- `generate.sh <base | navigation | swiftdata | navigation-swiftdata> <directory> [min_ios]`: generates, runs `templates/ios-setup.sh`, commits.
- `combination.sh <combination> [min_ios]`: runs `check.sh full` and checks the results.
- `defects.sh`: needs Xcode, the tools of `ci/install-security-tools.sh` and the network.

- [ ] **Step 1: Write `combination.sh`** with these cases, read from `.build/tests.xcresult` and the output:

| Test | Asserts |
|---|---|
| `REQ_ios_template_1_6_full_check_passes` | status 0 and a release application for `iphoneos` |
| `REQ_ios_template_1_8_builds_without_another_tool` | `Info.plist` of the application: name, identifier, `MinimumOSVersion`, both device families |
| `REQ_ios_template_2_1` to `2_6` | the Swift test with this ID ran and passed, for the features included |
| `REQ_ios_template_2_9_runs_only_the_tests_of_its_features` | exactly these tests ran |
| `REQ_ios_template_3_9_leaves_the_checkout_unchanged` | `git status --porcelain` is empty |

- [ ] **Step 2: Write `defects.sh`**, with the helpers of the Android one (`try`, `edit`, `expect_refused`, `expect_named`):

| Test | Defect, then who refuses it |
|---|---|
| `REQ_ios_template_9_3_refuses_a_formatting_defect` | indentation of 2 spaces; `lint`, rule `Indentation` |
| `REQ_ios_template_9_3_refuses_a_lint_defect` | `let x = y as! String`; `lint`, rule `force_cast` |
| `REQ_ios_template_3_8_refuses_a_compiler_warning` | an unused constant; `fast`, with the file |
| `REQ_ios_template_9_3_refuses_a_failing_test` | a changed expectation; `fast`, with the ID of the test |
| `REQ_ios_template_9_3_refuses_a_vulnerable_package` | SwiftNIO 2.41.0 in `Package.resolved`; OSV-Scanner |
| `REQ_ios_template_9_3_refuses_insecure_code` | `kSecAttrAccessibleAlways`; mobsfscan |
| `REQ_ios_template_9_3_refuses_a_secret` | the assembled token, committed then removed; gitleaks, value absent |
| `REQ_ios_template_1_9_compiles_a_new_file` | a new Swift file used by `RootView`; `fast` accepts |
| `REQ_ios_template_7_2_refuses_an_uncommitted_file` | the same new file, with `CHECK_PUSHED_COMMITS` set to `HEAD`; `fast` refuses |
| `REQ_ios_template_3_1_formats_only_the_given_file` | as for Android |

- [ ] **Step 3: Run the four combinations** at 18.0, and `base` at 27.2, then `defects.sh`. All pass. Fix the template where they do not. Write the durations in the report.
- [ ] **Step 4: Commit** "Build the four iOS combinations and plant defects in them".

### Task 9: Project creation script

**Files:**
- Modify: `new-project.sh`, `docs/specs/android-template/design.md` (8.1 names the platform)
- Test: `tests/new-project.test.sh`

**Interfaces:**
- Consumes: `check.sh env` of each platform, `templates/{android,ios}-setup.sh`.
- Produces: `./new-project.sh --platform <android|ios> --name <name> --id <identifier> [--with <features>] [--min-sdk <n> | --min-ios <version>] [--repo <name>] [--local] <directory>`.

- [ ] **Step 1: Give `--platform android` to the existing cases** and write the failing ones:

| Test | Asserts |
|---|---|
| `REQ_ios_template_8_1_creates_an_ios_project` | `platform`, `bundle_id`, `min_ios` and each feature in the answers; files of `ios-setup.sh`; one commit on `main` that holds everything |
| `REQ_ios_template_8_2_pushes_to_a_private_repository` | as Android; with `--local`, `gh` is not called |
| `REQ_ios_template_8_3_requires_the_platform` | none, or `windows`: status 2, both names, nothing created |
| `REQ_ios_template_8_4_refuses_the_options_of_the_other_platform` | `--with hilt`, `--with room` and `--min-sdk` with iOS; `--with swiftdata` and `--min-ios` with Android: status 2 and the name |
| `REQ_ios_template_8_5_says_what_is_missing` | without Xcode, and without an iOS runtime: nothing created, the message of `check.sh env` |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Change the script.** The last line says "in Xcode" for iOS. The commands to resume name the setup script of the platform.
- [ ] **Step 4: Run the test file,** then create a real iOS project with `--local` and run its `check.sh fast`.
- [ ] **Step 5: Commit** "Create iOS projects with new-project.sh".

### Task 10: CI of this repository

**Files:**
- Modify: `.github/workflows/ci.yml`
- Rename: `tests/android/changed.sh` to `tests/changed.sh`
- Test: `tests/workflows.test.sh`

**Interfaces:**
- `tests/changed.sh <base> <head>` prints `android=<true|false>` and `ios=<true|false>`, in the form of `GITHUB_OUTPUT`. Outputs of the job `changes`: `android`, `ios`.

| Changed | Platforms |
|---|---|
| `project/android`, `ci/android-security.sh`, `ci/*.init.gradle.kts`, `android-ci.yml`, `templates/android*`, `tests/android` | Android |
| `project/ios`, `ci/ios-security.sh`, `ios-quality.yml`, `templates/ios*`, `tests/ios` | iOS |
| `copier.yml`, the rest of `ci/`, `ci.yml`, the rest of `templates/` except `web*`, `tests/lib.sh`, `tests/changed.sh` | both |
| anything else | none |

- [ ] **Step 1: Write the failing tests** `REQ_ios_template_9_1` to `9_4` in the forms of their Android twins (`expect_changed`, `expect_jobs`, `result_of`), one per line of the table. `Result` fails when a job of a changed platform failed, was cancelled or was skipped, and passes when only those of the other platform were skipped.
- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Change the workflow.** New jobs, on pull requests except the third one, which also runs on `main`:
  - `ios-combinations`, on `xcode-27`, 60 minutes: `DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer`, then `combination.sh` for each of the four, all of them even after a failure.
  - `ios-defects`, on the same image, 45 minutes.
  - `ios-archive` and `ios-shared-workflow`, on Linux, as for Android.
  - The job `tests` checks out the full history.
- [ ] **Step 4: Run `tests/workflows.test.sh`** and every quick test.
- [ ] **Step 5: Commit** "Build generated iOS projects in the CI of this repository".

### Task 11: Documentation

**Files:**
- Modify: `README.md`, `docs/specs/android-template/design.md` (layout, names that changed)
- Test: `tests/workflow-docs.test.sh`

- [ ] **Step 1: Write the failing test** `docs_describe_the_ios_template`: the README names `--platform ios`, each iOS option, `ios-quality.yml`, the simulator `Harness tests`, `CHECK_TEST_TIMEOUT`, and says that GitHub does not build iOS projects.
- [ ] **Step 2: Run it.** It fails.
- [ ] **Step 3: Write the documentation**: creating an iOS project, what runs where, the refusal of a push whose checkout is not clean, updating the pre-push hook of an existing project, raising the version of SwiftLint, the release steps. The existing README and its order stay.
- [ ] **Step 4: Run every quick test**, and the coverage check of the `harness-sdlc:ears-spec` skill for `ios-template` over `tests/` and `project/ios/`: no uncovered ID.
- [ ] **Step 5: Commit** "Document the iOS template".

---

## After the last task

These steps need the owner's agreement one by one and are not dispatched to a subagent:

1. Whole-branch review, then a pull request. Its CI is the first run of the lint on Linux and of the macOS jobs.
2. After the merge and a green `main`: `v1` forward, tag `v1.1.0`.
3. A throwaway pilot in a private repository, through the Goals of the design, with the behaviour of Dependabot without a package.
4. `v1.1.1` if the pilot shows something, `copier update` in the pilot, CI minutes in the design.

---

## Version 1.1.1: what the pilot showed

The owner approved this content, and the change of criterion 6.1, on 2027-01-01. The Global Constraints above apply.

### Task 12: Corrections of the template

**Files:** `project/ios/.github/dependabot.yml`, `project/ios/README.md.jinja`, `project/ios/scripts/check.sh`, `templates/githooks/pre-push`, `tests/ios/defects.sh`, `README.md`, and the quick tests that cover them.

- [ ] **Step 1: Write the failing tests**

| Test | Asserts |
|---|---|
| `REQ_ios_template_6_1_...` in `tests/template.test.sh`, changed | the only active entry is `github-actions`, weekly; removing the comment signs of the block gives the entries `swift` and `github-actions` as in `v1.1.0` |
| `tests/check-script-ios.test.sh` | when swift-format refuses a file, the last lines say that `scripts/check.sh format` corrects the layout; when only SwiftLint refuses, they name SwiftLint and do not promise that; a successful lint says nothing new |
| the tests of the pre-push hook | one line on stderr before `scripts/check.sh fast` runs; none when there is no check script or only a tag is pushed |
| `tests/template.test.sh` | the README of a project with `swiftdata` has the section on changing the stored data, and the one without has not; the README says to enable the Swift entry with the first package |
| `tests/workflow-docs.test.sh` | the README no longer says that Copier refuses `--platform ios` until a tag exists |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Make the changes.** The section on the stored data says: what SwiftData migrates by itself, and what needs a `VersionedSchema` and a `SchemaMigrationPlan`; that an application that cannot open its store stops at its start; that `scripts/check.sh` removes the application before the tests, so it does not see this; how to try an update (install the published version, then the new one over it). Check these statements against the documentation of Apple.
- [ ] **Step 4: Replace the insecure code of `tests/ios/defects.sh`** by code that compiles without a warning, so that only the security tool refuses it, and assert that the lint accepts it.
- [ ] **Step 5: Run the quick tests, `tests/ios/defects.sh` and `tests/ios/combination.sh navigation-swiftdata`**, then commit.

### Task 13: Coverage command of the skill `ears-spec`

**Files:** create `plugins/harness-sdlc/skills/ears-spec/coverage.sh`; change `SKILL.md` beside it and the version in `plugins/harness-sdlc/.claude-plugin/plugin.json` (0.6.1); test `tests/ears-coverage.test.sh`.

**Interface:** `coverage.sh <feature> [directory ...]`, run at the root of the project: prints `uncovered: <ID>` for each criterion of `docs/specs/<feature>/design.md` whose ID is in no file of the directories, in either form (`REQ-a-b-1.2`, `REQ_a_b_1_2`). Exit 0 when the check could be made, 2 for a missing argument, specification or directory. Without directories: those that exist among `Tests`, `tests`, `src`, `AppTests`, `app/src`.

- [ ] **Step 1: Write the failing tests**: an ID found in each default directory; an uncovered ID; `1.1` is not covered by `1.10`; criteria inside a code block are ignored; removed criteria as the present command treats them; given directories replace the default ones; the three errors.
- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Move the command of `SKILL.md` to the script.** In the skill, `$0` was replaced when the skill was called with arguments. The skill gives the command with the base directory of the skill.
- [ ] **Step 4: Run the tests, then the script on `ios-template` over `tests` and `project/ios`**: no uncovered ID. Commit.

Then, each with the owner's agreement: pull request, merge, `v1` forward if the shared workflow changed, tag `v1.1.1`, `copier update` in the pilot.
