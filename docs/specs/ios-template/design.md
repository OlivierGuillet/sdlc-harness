# iOS project template and shared CI

Status: requirements approved on 2026-12-31, with iOS 18.0 as the default minimum
version. Design approved on 2026-12-31. Released as `v1.1.0` and tried in a pilot project on
2027-01-01 (see "Release and pilot"), which led to `v1.1.1`.

This is the first half of step 3 of four. Step 2
(`docs/specs/android-template/`) added the Copier template, the shared workflow
and `new-project.sh` for Android. This document adds iOS to them. The second
half of step 3, the delivery to TestFlight, gets its own design in
`docs/specs/ios-release/`, once the Apple Developer account that it needs exists.

## Intent

A new iOS project should start like a new Android one: one command gives an
application that builds, with its quality checks, its CI and the harness in
place, and `copier update` keeps this tooling up to date.

The two platforms differ on one point. An iOS application only builds on macOS,
and the 2,000 CI minutes a month leave no room for macOS runners in private
repositories. The owner's Mac therefore builds and tests, at the end of each turn
and before each push, and GitHub checks on Linux what needs no Xcode.

## Terms

- **Template**, **project files**, **tooling files**, **security tools** and
  **check script**: as in `docs/specs/android-template/design.md`.
- **Features**: navigation and SwiftData. Each is chosen on its own, which gives
  four combinations.
- **Generated project**: the result of the template for the platform `ios` and one
  set of answers.
- **Shared workflow**: `.github/workflows/ios-quality.yml` of this repository, which
  iOS projects call at `@v1`.
- **Lint**: the check of the formatting with swift-format, then SwiftLint in
  strict mode, where a warning is an error.

## Requirements

### Requirement 1: Project generation

#### Acceptance Criteria

1. When the template is copied, the template shall offer the platforms `android` and `ios`, and shall ask only the questions of the chosen platform.
2. When the platform is `ios`, the template shall ask for the project name, the bundle identifier, the minimum iOS version and whether to include each of the two features.
3. If the bundle identifier is not a valid one, or the minimum iOS version is lower than 18.0, then the template shall refuse the answer and generate no file.
4. When the platform is `ios`, the generated project shall use the project name as the name shown under the icon, the bundle identifier for the application, and the same identifier followed by `.tests` for its tests.
5. The generated project shall contain the source files of the chosen features and none of those of the other feature.
6. When `scripts/check.sh full` is run on a freshly generated project, the check script shall exit with status 0 for each of the four combinations of features.
7. The generated project shall hold no secret, no absolute path, no Apple team identifier and no reference to the machine that generated it.
8. The generated project shall open in Xcode 27.2 or later and build without any other tool to install or to run first.
9. When a source file is added to a folder of the application or of its tests, the generated project shall compile it without a change of the project file.
10. When an Android project is generated or updated with a template version that offers iOS, the result shall hold no iOS file.

### Requirement 2: Application skeleton

#### Acceptance Criteria

1. When the application starts, the application shall display a SwiftUI screen, in light or dark colours according to the system setting.
2. While the preferred language of the user is French, the application shall display its texts in French, and in every other language than French it shall display them in English.
3. Where navigation is included, when the user selects one of the three destinations, the application shall display the screen of that destination, different from the other two.
4. Where navigation is included, when the user leaves a destination and comes back to it, the application shall display that destination in the state in which the user left it.
5. Where navigation is included, when the scene is restored, the application shall display the destination that was displayed before.
6. Where SwiftData is included, the application shall provide a store with one sample entity that can be inserted, read by identifier, listed and deleted.
7. The generated project shall use the Swift 6 language mode and no third-party package.
8. The generated project shall run on iPhone and on iPad.
9. The generated project shall include tests of the criteria above that apply to it, written with Swift Testing, and these tests shall run on a simulator.

### Requirement 3: Check script

#### Acceptance Criteria

1. When `scripts/check.sh format` is given Swift files, the check script shall reformat these files with swift-format and change no other file.
2. When `scripts/check.sh format` is given only files of other types, the check script shall exit with status 0 without starting a tool.
3. When `scripts/check.sh format` is run without a file, the check script shall reformat every Swift file of the checkout that git does not ignore.
4. If a given Swift file cannot be formatted, then the check script shall exit with a non-zero status and print the name of the file and the reason.
5. When `scripts/check.sh lint` is run, the check script shall run the lint on every Swift file of the checkout that git does not ignore, on macOS and on Linux, and shall exit with a non-zero status if it reports something.
6. When `scripts/check.sh fast` is run, the check script shall run the lint, then build the application and run its unit tests on a simulator, and shall exit with a non-zero status if one of them fails.
7. If the lint fails, then `scripts/check.sh fast` shall still run the unit tests before it fails.
8. If the Swift compiler reports a warning in the code of the project, then `scripts/check.sh fast` shall fail.
9. When `scripts/check.sh fast` is run, the check script shall modify no file that git does not ignore.
10. When `scripts/check.sh full` is run, the check script shall run everything `fast` runs, then build the application in its release configuration for a device, without signing it.
11. If a command needs Xcode, a simulator that can run the application, or SwiftLint, and it is missing, then the check script shall exit with a non-zero status and print what is missing and how to install it.
12. If the check script is called with an unknown command, or with an argument that the command does not take, then the check script shall exit with a non-zero status without starting a tool, and print its usage.
13. The check script shall use the same version of SwiftLint on the Mac and in the shared workflow.

### Requirement 4: Template updates

#### Acceptance Criteria

1. When `copier update` moves an iOS project to a newer template version, the update shall apply the changes made to the tooling files.
2. When `copier update` moves an iOS project to a newer template version, the update shall create, change or delete no project file.

### Requirement 5: Shared CI workflow

#### Acceptance Criteria

1. When a pull request to `main` is opened or updated, or a commit reaches `main`, the generated project shall call the shared workflow at `@v1`.
2. When the shared workflow runs, the workflow shall run `scripts/check.sh lint` of the calling project.
3. When the shared workflow runs, the workflow shall run the four security tools on the calling project.
4. If the lint or a security tool fails, then the shared workflow shall still run the other checks before it fails.
5. If a security tool reports a finding that neither the project nor the default list of the shared workflow accepts as an exception, then the shared workflow shall fail.
6. When a security tool reports a finding, the shared workflow shall show the tool, the rule and, when the finding has one, the file in the summary of the run, and shall never show the value of a secret.
7. The shared workflow shall check for known vulnerabilities the direct and the transitive Swift packages of the project.
8. When the project has no Swift package, the shared workflow shall report the check of the vulnerabilities as passed.
9. The generated project shall hold one documented place per security tool to list exceptions.
10. The shared workflow shall pin every third-party action to a full commit SHA, and every tool it installs to an exact version.
11. The shared workflow shall need no secret and shall request read access to the repository contents only.
12. When a pull request receives a new commit while its previous run is in progress, the generated project shall cancel the previous run.
13. The shared workflow and the workflows of the generated project shall use no macOS or Windows runner.
14. The summary of the run shall say that the build and the tests are not part of it and which command runs them.

### Requirement 6: Dependency updates

#### Acceptance Criteria

1. The generated project shall configure Dependabot for its GitHub Actions, with a weekly schedule, and shall hold the same configuration for Swift packages as commented lines, to enable with the first package.

### Requirement 7: Check before a push

#### Acceptance Criteria

1. When a push sends a branch of a generated project, the pre-push hook shall apply the secret scan of REQ-android-template-7.1 to 7.5, then run `scripts/check.sh fast`, and shall refuse the push if one of them fails.
2. If the pushed commit is not the one that is checked out, or the checkout holds changes or new files that git does not ignore and that this commit lacks, then the check before a push of an iOS project shall fail without building, and name the commit or these files.

### Requirement 8: Project creation script

#### Acceptance Criteria

1. When `new-project.sh` is run with the platform `ios`, a name, a bundle identifier, a list of features and a target directory, the script shall generate the project from the latest template version, set the harness up with `templates/ios-setup.sh`, and create a git repository whose first commit on `main` holds the result.
2. When the iOS project is ready locally, `new-project.sh` shall create a private GitHub repository and push `main` to it, unless the option to stay local is given.
3. If the platform is not given, then `new-project.sh` shall exit with a non-zero status before it creates anything, and print the two platforms.
4. If an option or a feature that belongs to the other platform is given, then `new-project.sh` shall exit with a non-zero status before it creates anything, and name this option or feature.
5. If a tool that this run of `new-project.sh` needs for the chosen platform is missing, then `new-project.sh` shall exit with a non-zero status before it creates anything, and print what to install or run.

### Requirement 9: CI of this repository

#### Acceptance Criteria

1. When a pull request to `main` of this repository changes the iOS template or its shared workflow, the CI shall generate the four combinations and run `scripts/check.sh full` on each, on a macOS runner.
2. When such a pull request changes the iOS template or its shared workflow, the CI shall run the shared workflow, as changed by the pull request, on a generated project that includes the two features.
3. When such a pull request changes the iOS template or its shared workflow, the CI shall check that the shared workflow or the check script refuses each kind of defect: formatting, lint, compiler warning, failing test, vulnerable package, insecure code and committed secret.
4. When a pull request changes only what concerns one platform, the CI shall build no generated project of the other platform.

## Goals

- One command creates an iOS project whose push of `main` passes on the Mac and
  whose first CI run is green.
- The harness stays usable without the template: `plugins/` and `dotfiles/` know
  nothing about it (REQ-quality-hooks-6.1).
- Nothing changes for the existing Android projects.
- This half is finished when a pilot project in a private repository has shown a
  green pull request, a refused push or a red run for each kind of defect of
  criterion 9.3, a `copier update` between two versions, and the CI minutes that a
  run costs.

## Non-goals

- No support for existing projects: the template only creates new ones.
- No delivery: no signing, archive, TestFlight or App Store. This is
  `docs/specs/ios-release/`, with `asc` called from `scripts/release.sh`.
- No Xcode Cloud. It can be added later without undoing anything.
- No Sonar and no MobSF on the IPA (step 4). `docs/specs/sonar/design.md` has since
  added Sonar, whose token is optional: without it, the shared workflow needs no secret,
  as REQ-ios-template-5.11 says.
- No user interface test and no snapshot test.
- No other Apple platform than iOS and iPadOS.

## Constraints

- GitHub Free, private repositories, 2,000 CI minutes a month for all the private
  projects together: no macOS runner in the projects.
- This repository is public, where the standard runners of GitHub are free, macOS
  included. Criterion 9.1 therefore uses no minute of the 2,000.
- A push with `--no-verify` skips the build and the tests, and nothing on GitHub
  sees it. The same goes for a change made on GitHub and for a pull request of Dependabot:
  its branch has to be checked out and tested on the Mac before the merge. The summary of
  each run says so. The delivery script will build and test again.
- `scripts/check.sh fast` is stopped by the harness after 540 seconds.
- This repository is public: no token, private address or personal detail in it.

## Facts established by the study (2026-12-30 and 31)

From the documentation and the source code of the tools:

- Xcode 27.2 and later create `project.xcproj`, a JSON5 file, instead of
  `project.pbxproj`, and folders whose files join a target without being listed.
- GitHub has a macOS image with Xcode 27.0 to 27.3, under the label `xcode-27`. Its
  default is 27.1, which cannot be used here. Its Linux image `ubuntu-24.04` holds
  Swift 6.4.3, so swift-format.
- OSV-Scanner reads `Package.resolved`. Without any package file it exits with
  status 128, which is not a finding.
- Dependabot updates `Package.resolved`, but not an exact version written in
  `project.xcproj` ([issue 16998](https://github.com/dependabot/dependabot-core/issues/16998)).
  A version range is not affected. The template has no package, so this only
  concerns packages that a project adds; the README of the project says so.
- No iOS version exists between 18 and 26.

Versions used by the study: Xcode 27.3 with Swift and swift-format 6.4.4, SwiftLint
0.65.1, and the four security tools at the versions the Android workflow uses.

Measured with a throwaway application that holds both features, minimum iOS 18.0:

- Xcode opens a `project.xcproj` of 90 lines written by hand, and builds and tests it.
  Each target needs an `id`. The name of the project can hold spaces and accents.
- With `PRODUCT_MODULE_NAME`, the name of the Swift module does not depend on the name
  of the project, so no Swift file has to be rendered.
- **The state of the simulator decides the duration of the tests.** When it is stopped,
  a run takes 37 to 65 seconds even if nothing changed. When it is already running, and
  the tests do not run in clones (`-parallel-testing-enabled NO`), a run takes 5 to 21
  seconds, except the first one after the start, up to 51 seconds.
- **Two runs at the same time on one simulator block each other.** One failed ("Test
  crashed with signal kill"), the other was still waiting after ten minutes. After it
  was killed, the next run waited for ever too, until the simulator was restarted.
- A simulator created for the tests works like the others, on iOS 27.3 too, for which this
  Mac has no device. Its first start takes 46 seconds. With the build and the tests as two
  commands, a small edit takes 6 seconds to build and 4 to 15 seconds to test.
- The pre-push hook runs `check.sh fast` on the files of the checkout, not on the pushed
  commit. As Xcode compiles every file of a folder, a file that was never added to git
  passes on the Mac and is missing from the commit. On Android the CI builds the commit and
  sees it. Here nothing would.
- `OS=latest` names the newest runtime, even when no device exists for it: on this Mac
  it selects iOS 27.3 and fails. The device has to be chosen by its identifier.
- The compiler refuses an API newer than the minimum version: one that needs iOS 26
  stopped the build.
- `SWIFT_TREAT_WARNINGS_AS_ERRORS` makes each warning fail the build, at every run and
  not only at the first one.
- `xcodebuild -quiet` names a failed test but not the reason. `xcresulttool get
  test-results summary` gives both, with the requirement ID. Each result bundle takes
  about 9 MB.
- The release build for a device, without signing, takes 8 seconds.
- `swift-format format` takes 0.02 second. It fails on code that cannot be parsed, but
  returns 0 without a word for a file that does not exist.
- The formatting of swift-format, with 4 spaces and 120 columns, passes SwiftLint.
- SwiftLint checks the application in less than a second. Of its 102 default rules, one,
  `statement_position`, needs SourceKit. `swiftlint_version` in its configuration makes any
  other version fail.
- mobsfscan reports on the fresh application five missing hardening measures (`INFO`).
  On insecure code it found a weak keychain accessibility, `CC_MD5` and a disabled App
  Transport Security. It missed MD5 through CryptoKit and a minimum of TLS 1.0. Semgrep
  found none of them: `p/swift` holds 7 rules, of which 2 apply to Swift code.
- Both tools understand Swift macros (`#Preview`, `#Predicate`, `#expect`) only in part.
  They report it as a partial scan of the file, which is already handled as a note.

Not verified before the implementation, because this Mac has no Linux: the lint on the
Linux runner. The CI of this repository verifies it.

## Approaches

### Where the application is built and tested

1. **Chosen by the owner: on the Mac**, at the end of each turn and before each push.
   Nothing to set up per project and no paid account. In exchange, a push with
   `--no-verify` escapes the tests.
2. On the Mac, then again in Xcode Cloud for each pull request. An independent check, but
   a first workflow to create by hand in Xcode for each project, and an Apple Developer
   account from the first pull request.

### How the Xcode project is written

1. **Chosen: `project.xcproj` as a file of the template.** Three files depend on the
   name of the project: this one, the scheme and the README. Nothing to install, and the
   project belongs to Xcode from the first day.
2. XcodeGen or Tuist, which generate the project from a description. They were worth it
   when `project.pbxproj` could not be written or merged by hand. They add a tool that has to
   follow the new format, and a step before each opening.
3. A Swift package that holds the code, with a thin application around it. The code
   without Apple frameworks could be tested on Linux. It is a structure to choose for each
   application, not to impose on all.

### Where SwiftLint comes from

1. **Chosen: the check script downloads it** at its first run, with an exact version and
   its SHA-256, into `.build/tools/`, which git ignores. The Mac and the CI have the same
   one, and `copier update` raises it. In exchange, 12 MB per checkout and a first run that
   needs the network.
2. Homebrew. More usual, but it only offers the latest version: the day it changes, the
   Mac and the CI disagree, and every project fails or none is checked in the same way.
3. A Swift package plugin. The version is pinned, but the project gets a dependency,
   and the lint needs a build.

### Which simulator runs the tests

1. **Chosen: a simulator of its own, created by the script and left running.** Three to
   ten times faster than starting one at each turn, and it never disturbs the simulator
   that the owner uses from Xcode, which holds the same application. In exchange, one more
   device in the list of Xcode, and a simulator without a window that stays in memory until
   the Mac restarts or it is shut down.
2. An existing simulator. Nothing to create, but the tests would replace the running
   application, and a blocked test would shut down the owner's device.
3. A simulator stopped after each run. Nothing stays in memory; about one minute per turn.
4. Tests on the Mac itself, as "Designed for iPad". No simulator, but it needs a signed
   application, and does not behave as an iPhone.

### How a push checks what it sends

1. **Chosen by the owner: refuse the push when the checkout is not exactly the pushed commit.** The
   check then really covers what is sent. In exchange, unfinished work has to be committed
   or set aside before a push.
2. Test a clean copy of the commit. Nothing to set aside, but a full build in a new
   directory at each push, a few minutes on a real application.
3. Only warn. A warning is easy to miss, and nothing catches the mistake later.

### How the security script serves two platforms

1. **Chosen: one common file and one script per platform.** `ci/security-lib.sh` holds
   what does not depend on the platform (gitleaks, masking, reports, summary);
   `ci/android-security.sh` keeps its name and its results, `ci/ios-security.sh` is new.
2. A copy for iOS. No risk for Android, but every fix of the masking of secrets would
   have to be made twice.

## Design

### Layout of this repository

```
copier.yml                          gains the platform ios and its questions
project/ios/                        the template
new-project.sh                      gains --platform and --min-ios
ci/security-lib.sh                  what both security scripts share
ci/ios-security.sh                  runs the four tools on an iOS project
ci/mobsfscan-accepted.txt           gains the five rules of iOS
.github/workflows/ios-quality.yml   the shared workflow
.github/workflows/ci.yml            gains the jobs of iOS
tests/ios/                          the tests that build generated projects
```

`plugins/` and `dotfiles/` do not change; `templates/ios-setup.sh` only warns, and goes on, when the export of the
Xcode skills fails. The pre-push hook only
gains the variable described under "`scripts/check.sh`".

### Questions

| Question | Rule |
|---|---|
| `platform` | `android` or `ios`, without a default |
| `project_name` | the rule of Android; it names the project, the targets, the scheme and the application |
| `bundle_id` | at least two segments separated by dots, made of letters, digits and `-`, each starting with a letter and not ending with `-` |
| `min_ios` | `18.x`, `26.x` or `27.x`, default `18.0` |
| `navigation`, `swiftdata` | yes or no, default no |

`application_id`, `min_sdk`, `hilt` and `room` are asked for Android only, `bundle_id`,
`min_ios` and `swiftdata` for iOS only. The answers file of an Android project does not
change. `navigation` serves both, with the help text of its platform.

### Files of a generated project

```
My App.xcodeproj/project.xcproj                          project
My App.xcodeproj/xcshareddata/xcschemes/My App.xcscheme  project
App/MainApp.swift, App/RootView.swift                    project
App/Navigation/, App/Storage/                            project, by feature
App/Resources/Localizable.xcstrings, Assets.xcassets     project
AppTests/                                                project
.gitignore, README.md                                    project
.gitleaks.toml, .mobsf, .semgrep-exceptions, osv-scanner.toml  project
scripts/check.sh, .swift-format, .swiftlint.yml          tooling
.github/workflows/ci.yml, .github/dependabot.yml         tooling
.copier-answers.yml                                      tooling
```

The folders `App` and `AppTests` and the module names `AppModule` and `AppModuleTests` are
the same in every project. A module named `App` would hide the `App` protocol of
SwiftUI.

The harness files come from `templates/ios-setup.sh`, as today. The tests that build generated projects
(`tests/ios/generate.sh`) run it without the export of the Xcode skills, which opens Xcode and checks nothing there.

### The Xcode project

- Two targets, the application and its unit tests hosted by it, both made of
  synchronized folders, and one shared scheme.
- Swift 6 language mode, `MainActor` as the default isolation, approachable concurrency,
  explicit imports of members, warnings as errors, symbols generated from the string
  catalog: the settings of the owner's latest application, plus the warnings.
- iPhone and iPad. No signing team: Xcode asks for it at the first run on a device and
  writes it in the project, which then belongs to the owner.
- An empty application icon and accent colour, to fill in.

### The skeleton

- **Texts** come from the string catalog through generated symbols (`Text(.homeTitle)`),
  in English and French. A missing text is a compiler error. English is the development
  language, so every language without a translation gets it.
- **Navigation**: a `TabView` with the destinations Home, Favorites and Profile, each with
  its own `NavigationStack`. An observable `NavigationState` holds the selected
  destination and the path of each stack. It is saved with `@SceneStorage`, so each window
  of an iPad has its own. The home screen leads to a sample detail screen, which gives
  criterion 2.4 something to keep.
- **SwiftData**: an `Item` model and an `ItemStore` that inserts, reads, lists and deletes. It
  is created in `MainApp`, which hands it to the views. The tests use a store in memory.
- **No dependency injection library**: `MainApp` creates the objects and passes them
  through initializers or the SwiftUI environment.
- Without a feature, its folder is absent. `MainApp.swift` and `RootView.swift` are the only
  Swift files whose content depends on the features.

### `scripts/check.sh`

Written for bash 3.2, with the contract of the other platforms.

| Command | What it runs |
|---|---|
| `format [file ...]` | `swift-format format --in-place` on the given Swift files, or on all of them |
| `lint` | `swift-format lint --strict`, then SwiftLint `--strict`, on macOS and Linux |
| `fast` | `lint`, then the unit tests on a simulator, even when `lint` failed |
| `full` | `fast`, then the release build for a device, without signing |
| `env` | prints the Xcode, the simulator and the SwiftLint that the other commands use |

- "All Swift files" is what `git ls-files` lists, tracked or not, without the ignored ones.
- `format` checks that each file exists, since swift-format does not.
- SwiftLint runs without SourceKit, with `statement_position` disabled, so that the rules
  are the same on both systems. `closure_parameter_position`, `function_name_whitespace`,
  `opening_brace` and `trailing_comma` are disabled too: they refuse what swift-format writes.
- `lint` starts neither Xcode's build system nor a simulator.
- **Simulator**: one device named `Harness tests`, shared by all the projects, on the newest
  iOS version installed, and of the first type of iPhone of that version. The script
  creates it when it is missing, replaces it when a newer iOS version is installed, starts
  it if necessary and leaves it running. It touches no other device. When no iOS version is
  installed, the message gives `xcodebuild -downloadPlatform iOS`.
- **One run at a time**: `lockf`, which macOS has, on `harness-ios-check.lock` in the temporary
  directory that macOS gives to each user (`getconf DARWIN_USER_TEMP_DIR`). `TMPDIR` can differ
  between two sessions of the same user. The script holds the lock from the search of the
  simulator to its end, release build included. A second run waits for the first one, whatever
  the project, and says so. The file also tells that a run was killed during its tests: the next
  one then starts the simulator again.
- **Clean application**: the script uninstalls the application before the tests. They run inside
  it, and its real store stays on the shared simulator: after a change of the SwiftData model,
  in another branch or in another project with the same identifier, it could not open the store
  and stopped before the tests.
- **Time limit**: only the tests have one, 300 seconds by default, because only they were
  seen to block. `CHECK_TEST_TIMEOUT` changes it for a project with long tests. When it is
  reached, the script stops the simulator, so that the next run starts from a clean one,
  and fails with this reason. Waiting and building have no limit of their own: at the end
  of a turn, the harness stops everything after 540 seconds.
- **Interruption**: when it is stopped by a signal while it holds the lock, the script stops
  its `xcodebuild` and the simulator. While it only waits, it stops nothing.
- **Before a push**: the hook gives the pushed commits in the variable `CHECK_PUSHED_COMMITS`.
  When it is set, `fast` first compares them with the checkout, as criterion 7.2 says. The
  other platforms ignore it. An existing iOS project gets the new hook when its setup script
  is run again.
- **Output**: the errors of the compiler, or for each failed test its name and the text of
  the failure, read from the result bundle. The bundle of the previous run is deleted.
- Build products are in `.build/`, in the project. Xcode keeps its own elsewhere, so both
  can work at the same time.
- Xcode 27.2 or later is required. With an older one, or with the command line tools only,
  the message names the version found and `xcode-select`.

### Shared workflow and security

One job on `ubuntu-24.04`, without an input other than the archive that the CI of this
repository uses, as for Android:

1. Check out the project with its history, and the `ci` directory of this repository.
2. `scripts/check.sh lint`, with the swift-format of the image. The Swift version of the
   image moves by itself, like Xcode on the Mac. If they ever format differently, the
   workflow installs a chosen version; the study found no sign of it within 6.4.
3. Install the security tools, then run `ci/ios-security.sh`.
4. Write in the summary that the build and the tests run on the Mac, with
   `scripts/check.sh fast`.

`ci/ios-security.sh` differs from the Android script in three places: mobsfscan with
`--type ios`; Semgrep with `p/swift` and `p/security-audit`; and OSV-Scanner on every
`Package.resolved` of the commit, or "No Swift package" when there is none. Each
remote package that the project names must be in a committed `Package.resolved`, or the
check fails. Xcode leaves out of its own file what only the tests of a local package use:
such a local package commits its own. A package that OSV-Scanner cannot look up, such as one
fetched by SSH, gets a note in the summary.

The value of these two scanners on Swift is limited, as the facts above show. They stay
because they cost seconds; the compiler, the review and later MobSF do the rest.

### Dependabot

`github-actions`, weekly, on `/`. The entry `swift` is there as commented lines: while a project has no
package, the run of Dependabot fails (`dependency_file_not_found`, seen in the pilot). The README of the
project says to enable it with the first package.

### `new-project.sh`

- `--platform android|ios` is required. `--id` is the application ID or the bundle
  identifier. `--with` accepts `navigation`, `swiftdata` for iOS. `--min-ios` replaces
  `--min-sdk`.
- The checks, the setup script and the last message depend on the platform. For iOS,
  `project/ios/scripts/check.sh env` replaces the search for a JDK and an SDK.
  As for Android, `--local` skips it, since nothing is built then.
- gitleaks stays optional, as for Android: the hook says when it skips the scan, and the
  shared workflow scans anyway.
- The rest (temporary copy, first commit, GitHub repository, push, commands to resume)
  is common.

### CI of this repository

- `tests/android/changed.sh` becomes `tests/changed.sh` and answers for each platform. A
  file that both use, such as `copier.yml` or `ci/security-lib.sh`, counts for both.
- On `xcode-27`, with Xcode 27.3 chosen by `DEVELOPER_DIR`: one job generates the four
  combinations and runs `check.sh full` on each, one after the other; another one plants
  the defects of criterion 9.3 one by one and expects each to be refused, by the tool
  meant for it.
- That image holds Xcode 27.3 without iOS 27.3 for the simulator. In that state, earlier versions
  of Xcode refused to build for a device. `tests/ios/install-ios.sh` therefore downloads the iOS
  version of the selected Xcode when it is missing, in two downloads at most.
- The machine has three processors, which the first start of a simulator keeps busy for minutes:
  both jobs set `CHECK_TEST_TIMEOUT` to 600 seconds. Each has 90 minutes, of which 35 at most for the
  download and 45 for the checks: these limits end a step before the job reaches its own. The checks
  print every minute what is running, so that a slow run says where it was stopped.
- On Linux: the shared workflow on the project with both features. As for Android, it also runs
  on a push to `main` that changes the iOS files.
- `Result` also needs these jobs.
- The pull request that adds iOS changes `copier.yml`, so it builds both platforms.

### Tests

- `tests/template.test.sh`, `tests/template-update.test.sh`, `tests/new-project.test.sh` and
  `tests/workflows.test.sh` gain the cases of iOS. The Android cases stay as they are,
  except for `--platform`.
- `tests/check-script-ios.test.sh` runs the check script with fake `xcrun`, `xcodebuild` and
  `swiftlint`, on macOS and Linux: arguments, missing tools, simulator:
  creation and replacement, lock, time limit, interruption, comparison with the pushed commit.
- `tests/ios-security.test.sh` does the same for the security script. The existing Android
  test must pass unchanged after the common file is taken out.
- The tests of the skeleton are in the template itself and carry `REQ-ios-template-2.x`
  in their names.

## Order of the work

1. The common security file, without any change for Android.
2. `copier.yml` and the skeleton, then the features.
3. The check script and the variable of the pre-push hook.
4. The security script, the shared workflow, Dependabot.
5. `new-project.sh`.
6. The CI of this repository and the defects.
7. The documentation.

## Release and pilot

1. Merge the pull request once the CI is green, wait for `main`, move `v1` forward and
   create the tag `v1.1.0`.
2. Create a throwaway pilot with `new-project.sh --platform ios`, with both features, and go
   through the list under Goals. The planted defects need `git push --no-verify`, with the
   owner's explicit agreement.
3. What the pilot reveals is released as `v1.1.1`, which gives it its `copier update`.
4. Record the CI minutes here.

The pilot was created from `v1.1.0` on 2027-01-01 with both features. One command created the
project, built and tested it, and pushed it in 48 seconds. Its run on `main` was green, and so was a pull
request that adds a tab and changes the type of a property of the model, without a change of an
existing test. Each planted defect was refused, by the pre-push hook, by the CI or by both:

| Defect | Pre-push hook | CI |
|---|---|---|
| Formatting, lint, secret, insecure code | refused | refused |
| Vulnerable package | not checked | refused |
| Failing test, compiler warning | refused | not checked, as its summary says |

A run takes 45 to 61 seconds. GitHub rounds each job up to a full minute: 1 or 2 minutes, so at least
1,000 runs for the 2,000 minutes of a month.

Each push, tag and repository is done with the owner's agreement.

## What the work needs on the machine

Xcode 27.3 with an iOS version for the simulator, Copier, gitleaks, `jq` and `gh`: all there. SwiftLint is
downloaded by the check script into each checkout.

## Risks

- **`project.xcproj` is three months old.** Third-party tools follow slowly. The template
  uses none that reads it, except Dependabot. Xcode converts the project back with
  `xcodebuild -convert-project` if necessary.
- **Tests only run on the newest iOS.** The compiler guarantees that the APIs exist on iOS
  18, not that they behave in the same way. An older simulator can be installed by hand
  when a project needs it.
- **The macOS image of GitHub drops old Xcode versions.** Only the CI of this repository
  depends on it. The version is set in one place, `DEVELOPER_DIR` in `ci.yml`; a test expects
  the same value.

## Left to the builder

- The exact rules of `.swiftlint.yml` and `.swift-format` beyond what is written above, as
  long as a fresh project passes them.
- The wording of messages, the look of the screens, the split of the tests into files.
- The way the check script reads the result bundle and applies its time limit, if the
  requirements still hold.

## Effect on the Android template

Criterion REQ-android-template-1.2 ("shall offer `android` as the only platform") is
replaced by 1.1 above. It is struck through in its document when the template
changes, with its test. `new-project.sh` needs `--platform android` from then on, and
REQ-android-template-8.1 says so.

## Decisions

- ADR 0009: iOS projects are built and tested on the Mac, linted and scanned on Linux.
- ADR 0010: iOS stack: iOS 18.0, SwiftUI, Swift 6, SwiftData, no package, an Xcode project
  written by the template.
- ADR 0011: the check script downloads SwiftLint and has its own simulator.
