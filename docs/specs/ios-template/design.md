# iOS project template and shared CI

Status: requirements waiting for approval. The rest of the design is written
after that.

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

1. The generated project shall configure Dependabot for its Swift packages and its GitHub Actions, with a weekly schedule.

### Requirement 7: Check before a push

#### Acceptance Criteria

1. When a push sends a branch of a generated project, the pre-push hook shall scan the new commits for secrets, then run `scripts/check.sh fast`, and shall refuse the push if one of them fails.

### Requirement 8: Project creation script

#### Acceptance Criteria

1. When `new-project.sh` is run with the platform `ios`, a name, a bundle identifier, a list of features and a target directory, the script shall generate the project from the latest template version, set the harness up with `templates/ios-setup.sh`, and create a git repository whose first commit on `main` holds the result.
2. When the iOS project is ready locally, `new-project.sh` shall create a private GitHub repository and push `main` to it, unless the option to stay local is given.
3. If the platform is not given, then `new-project.sh` shall exit with a non-zero status before it creates anything, and print the two platforms.
4. If an option or a feature that belongs to the other platform is given, then `new-project.sh` shall exit with a non-zero status before it creates anything, and name this option or feature.
5. If a tool that the chosen platform needs is missing, then `new-project.sh` shall exit with a non-zero status before it creates anything, and print what to install or run.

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
- No SonarQube (step 4) and no MobSF on the IPA (step 4).
- No user interface test and no snapshot test.
- No other Apple platform than iOS and iPadOS.

## Constraints

- GitHub Free, private repositories, 2,000 CI minutes a month for all the private
  projects together: no macOS runner in the projects.
- This repository is public, where the standard runners of GitHub are free, macOS
  included. Criterion 9.1 therefore uses no minute of the 2,000.
- A push with `--no-verify` skips the build and the tests, and nothing on GitHub
  sees it. The owner accepted this; the delivery script will run them again.
- `scripts/check.sh fast` is stopped by the harness after 540 seconds.
- This repository is public: no token, private address or personal detail in it.

## Facts established before the requirements (2026-12-30)

- Xcode 27.2 and later create `project.xcproj`, a JSON5 file, instead of
  `project.pbxproj`, and folders whose files join a target without being listed.
  Copier can therefore write the project file, without Tuist or XcodeGen.
- GitHub has a macOS image with Xcode 27, under the label `xcode-27`.
- OSV-Scanner reads `Package.resolved`.
- Dependabot updates `Package.resolved`, but not an exact version written in
  `project.xcproj` ([issue 16998](https://github.com/dependabot/dependabot-core/issues/16998)).
  A version range is not affected. The template has no package, so this only
  concerns packages that a project adds; the README of the project says so.
- swift-format comes with Xcode and with the Swift toolchain for Linux. SwiftLint
  0.65.1 has binaries for macOS and Linux.

## Effect on the Android template

Criterion REQ-android-template-1.2 ("shall offer `android` as the only platform") is
replaced by 1.1 above. It is struck through in its document when the template
changes, with its test. `new-project.sh` needs `--platform android` from then on.
