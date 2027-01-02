# Sonar: coverage and quality measures

Status: requirements approved on 2027-01-01. Design approved on 2027-01-01.

This is the first of the three parts of step 4. The static analysis of the
Android APK with MobSF and the weekly dynamic test of Android each get their own
design afterwards.

## Intent

The owner wants one place that shows, for each project, how much of the code the
tests cover and how its quality evolves. Sonar is that place. It informs and
never blocks: the lint, the tests and the security tools already decide what can
be merged.

Android projects go to the owner's SonarQube Community server, which analyses
Kotlin but not Swift, and only the `main` branch. iOS projects go to the Free plan
of SonarQube Cloud, which analyses Swift, `main` and the pull requests to `main`.

The tests of an iOS application only run on the owner's Mac. Their coverage is
therefore measured there, before a push, and stored in the GitHub repository of the
project, from which the CI sends it to Sonar.

## Terms

- **Generated project**, **project files**, **tooling files**, **security tools**,
  **check script** and **shared workflow**: as in
  `docs/specs/android-template/design.md` and `docs/specs/ios-template/design.md`.
  There is one shared workflow per platform.
- **Sonar**: the SonarQube Community server for an Android project, SonarQube Cloud
  for an iOS project.
- **Connection**: what the CI of a project needs to reach Sonar: a token, and the
  address of the server or the organization of SonarQube Cloud.
- **Analysis**: one run of the Sonar scanner on a project, and the sending of its
  result.
- **Stored coverage**: the coverage of an iOS project, measured on the Mac and kept in
  its GitHub repository outside the branches and the tags.

## Requirements

### Requirement 1: Choice of Sonar

#### Acceptance Criteria

1. When the platform is `android`, the template shall ask where to send the analysis, with the choices `server` and `none`, and when it is `ios`, with the choices `cloud` and `none`.
2. When no answer is given to this question, the template shall use `none`.
3. Where Sonar is not chosen, the generated project shall hold no Sonar setting, and its CI and its pre-push hook shall behave as they did before this feature.
4. The generated project shall hold no token, no address of the SonarQube server and no name of an organization of SonarQube Cloud.
5. Where Sonar is chosen, the generated project shall hold one documented place for its Sonar settings, such as the files to exclude, which `copier update` leaves to the project.

### Requirement 2: Analysis in the CI

#### Acceptance Criteria

1. Where Sonar is chosen, when a commit reaches `main` and the checks of the shared workflow pass, the shared workflow shall send an analysis of `main` to Sonar.
2. Where Sonar is chosen, when a pull request to `main` of an iOS project is opened or updated and the checks of the shared workflow pass, the shared workflow shall send an analysis of this pull request to SonarQube Cloud.
3. When a pull request of an Android project is opened or updated, the shared workflow shall send no analysis.
4. If a check of the shared workflow fails, then the shared workflow shall send no analysis.
5. When an analysis is sent, the summary of the run shall hold a link to SonarQube Cloud for an iOS project, and shall say that the analysis is on the server, without its address, for an Android project.

### Requirement 3: Sonar never blocks

#### Acceptance Criteria

1. When Sonar reports issues or a failed quality gate, the shared workflow shall end with the same result as without Sonar.
2. If the analysis fails, or Sonar cannot be reached, then the shared workflow shall show a warning with the reason and end with the same result as without Sonar.
3. If the analysis takes more than 10 minutes, then the shared workflow shall stop it and treat it as a failed analysis.
4. If the connection is missing, as it is for a pull request of Dependabot, then the shared workflow shall skip the analysis and say so in the summary of the run.
5. The shared workflow shall not wait for the result of the quality gate.

### Requirement 4: What Sonar shows

#### Acceptance Criteria

1. When `main` is analysed, Sonar shall show the line coverage of the application code by the unit tests.
2. When a pull request of an iOS project is analysed, SonarQube Cloud shall show the coverage of the lines that it changes.
3. When `main` is analysed, Sonar shall show the number of unit tests, their failures and their duration.
4. When `main` is analysed, Sonar shall show its own measures of the application code: issues, duplication, complexity and size.
5. When `main` of an Android project is analysed, Sonar shall show the findings of detekt.
6. The analysis shall count the code of the tests as test code, and shall leave out generated code.
7. The measure of the coverage shall leave the release build unchanged.

### Requirement 5: Coverage of iOS projects

#### Acceptance Criteria

1. Where Sonar is chosen, when the check before a push of an iOS project passes, the pre-push hook shall store the coverage and the test results of this check in the remote repository before the branch is sent.
2. If the coverage cannot be measured or stored, then the pre-push hook shall print a warning with the reason and let the push go on.
3. The stored coverage shall hold paths relative to the project, line numbers, and the names, results and durations of the tests, and shall hold no source code, no absolute path and no name of a person or of a computer.
4. When the pre-push hook stores a coverage, the remote repository shall get no new branch and no new tag, and shall start no workflow for it.
5. When the shared workflow analyses an iOS project, the workflow shall use the stored coverage of a file only if it was measured on the same content of this file.
6. If application files have no usable stored coverage, then the shared workflow shall still send the analysis, and the summary of the run shall give their number and say how to measure it.
7. When the pre-push hook stores a coverage, it shall delete from the remote repository the stored coverages that are more than 90 days old.

### Requirement 6: Connection of a project

#### Acceptance Criteria

1. When `new-project.sh` is run with the option that chooses Sonar, the script shall create the project in Sonar and its connection in the GitHub repository before it pushes `main`.
2. When the connection command is run in an existing generated project where Sonar is chosen, the command shall create its project in Sonar if it does not exist, and create or replace its connection.
3. The two scripts shall read the token, the address of the server and the organization from the keychain of the Mac.
4. If one of these values is missing from the keychain, then the script shall exit with a non-zero status before it creates anything, and print the command that stores this value without showing it.
5. If Sonar refuses the token or cannot be reached, then the script shall exit with a non-zero status before it creates anything, and print the reason.
6. The two scripts shall never print the token or the address of the server, never write them to a file, and never pass them as an argument of a command.
7. When `new-project.sh` is run with both the option that chooses Sonar and the one that stays local, the script shall exit with a non-zero status before it creates anything, and print why.

### Requirement 7: Security of the CI

#### Acceptance Criteria

1. The shared workflow shall give the token only to the step that sends the analysis.
2. The shared workflow shall never show the token or the address of the server in its logs, its summary or its artifacts.
3. The shared workflow shall install the Sonar scanner in an exact version.
4. When a project calls the shared workflow without a connection, the shared workflow shall pass as it did before this feature.
5. The shared workflow shall request read access to the repository contents only.

### Requirement 8: Updates and CI of this repository

#### Acceptance Criteria

1. When `copier update` moves a project to the version that adds Sonar, without an answer to the new question, the update shall keep Sonar off.
2. When a pull request to `main` of this repository changes a template, a shared workflow or what Sonar needs, the CI shall check, on a generated project where Sonar is chosen, that the coverage report holds covered and uncovered lines of the application.
3. When such a pull request is checked, the CI shall check that a generated project whose Sonar cannot be reached still passes.

## Goals

- One option at the creation of a project gives a dashboard that fills by itself.
- A project without Sonar sees no difference, existing ones included.
- This part is finished when both pilots show in Sonar what requirement 4 lists, when
  a run with Sonar stopped has stayed green, and when the added CI time is known.

## Non-goals

- Sonar blocks nothing and replaces no other check.
- No comment of Sonar in the pull requests. It needs the GitHub application of Sonar on
  each repository; the summary of the run gives the link instead.
- No analysis of the Android pull requests. SonarQube Community only analyses `main`. An unofficial
  plugin adds the pull requests, but replaces a part of the server and has to follow each of its
  versions. The owner chose to do without it.
- No Android project on SonarQube Cloud and no iOS project on the server. The plugin
  sonar-apple was studied for the server: it brings no rule of its own, knows Swift 5
  only, and its code has not changed since June 2025.
- No report of SwiftLint, ktlint, Android Lint or the security tools: they block before the
  merge, so their lists would always be empty.
- No coverage of tests that run on a device.
- No change of a setting of the organization or of the server, beyond the project itself.

## Constraints

- The Free plan of SonarQube Cloud accepts 50,000 lines for all the private projects
  together. Beyond, it refuses the analysis, which only gives a warning here.
- SonarQube Cloud receives the source code of the iOS projects.
- The token of SonarQube Cloud cannot be limited to one project on the Free plan: each iOS
  repository holds a token with the rights of the owner. It lasts at most one year, and is
  deleted after 60 days without use when it has no end date.
- 2,000 CI minutes a month: the analysis is a few steps of the existing job, not another job,
  which GitHub would round up to a full minute.
- This repository is public: no token, private address or personal detail in it.

## Facts established by the trials

Made on 2027-01-01, on throwaway projects, a throwaway local server and the private iOS
pilot, whose trial branch, coverage and secrets were then deleted.

Android, with SonarQube Community Build 26.12, SonarScanner CLI 8.5.0 and a generated
project with the three features:

- The Android plugin measures the coverage by itself: `enableUnitTestCoverage` on
  the debug build type, and the task `createDebugUnitTestCoverageReport`, whose XML
  report is `app/build/reports/coverage/test/debug/report.xml`. Both can be set from
  `gradle/quality.gradle.kts`, a tooling file, so that no project file changes.
- Robolectric gives a coverage of 0 % unless `isIncludeNoLocationClasses` is set. The
  setting has an effect only inside `plugins.withId("jacoco")`, because the Android
  plugin applies JaCoCo late.
- The coverage adds about 2 seconds to the tests. The release APK is identical,
  byte for byte, with and without it.
- The command-line scanner is enough: Sonar received the coverage, the tests, the
  findings of detekt and its own measures in 12 seconds. The token can therefore stay out
  of Gradle, which runs the code of the project and of its plugins.
- Without the list of the libraries of the application (`sonar.java.libraries`), the
  Kotlin rules that need types report nothing, and nothing says so.
- detekt has to write a Checkstyle report with paths relative to the root of the
  project (`--base-path`), or Sonar cannot find the files.
- On this server, the default profile, "Sonar way core", holds 54 of the 145 Kotlin
  rules and leaves out most of the maintainability ones. "Sonar way comprehensive" holds 129.
- The server of the owner has version 26.1. The same trial, repeated with this version, gave the same
  results, and the same calls of its API work. It has a single Kotlin profile, "Sonar way", with
  130 rules. The small default profile therefore comes with a later update of the server.
- A project created without a `visibility` is public on the server.
- A project token is refused for another project. The errors of the scanner quote the
  address of the server: its output has to be filtered (REQ-sonar-7.2).
- With an unreachable server, the scanner fails after 3 seconds.

iOS, on a generated project with Xcode 27.3:

- The coverage adds no measurable time to the tests: 17 seconds with and without it.
- `xcrun xccov view --archive --json` gives the result of each line, with absolute paths.
- The coverage was stored in the private pilot as a commit without parent, under
  `refs/harness/coverage/<date>-<tree>`. GitHub accepts it in one second, lists no new
  branch or tag, starts no workflow, and lets the reference be deleted. The file is 3 kB
  for 12 Swift files and names no person, computer or absolute path.
- A job on Linux, with read access only, fetched it and used it for each file whose
  git blob is the one that was measured. A file changed after the measure was left out.
- `xcrun xcresulttool get test-results tests` names the suite of each test, not its
  file, which Sonar needs: the file has to be found from the declaration of the suite.
- **SonarQube Cloud analyses Swift from a Linux machine**, without Xcode and without a
  build, an actor and `async` code included. The analysis of `main` took about 30 seconds,
  the one of a pull request 20. Both showed the coverage, and the one of the pull request
  named two planted defects and gave 21 % of coverage for the new lines, which makes its
  gate fail.
- Cloud took the 12 tests and their duration from a generic test report.
- **A file without coverage counts as 0 %.** With one file missing, the coverage of the
  project fell from 97 % to 78 %.
- A project created through the API has `master` as its main branch. It can be renamed.
- The Free plan refuses to give a project another profile than the default one of the
  organization. "Sonar way core", the default, holds 28 Swift rules; "Sonar way
  comprehensive" holds 65. Whether the default can be changed was not tried.

## Approaches

### How the coverage of iOS reaches Sonar

1. **Chosen by the owner: the Mac stores it in the GitHub repository, and the CI sends it.**
   Nothing to start by hand, and the Mac needs no access to Sonar. In exchange, a commit that
   no Mac has tested comes without coverage.
2. The Mac runs the whole analysis. More direct, but it needs the scanner and a token on
   each Mac, lengthens each push, and has to run again after each merge.
3. macOS runners of GitHub. They would use up the 2,000 minutes.

### Which scanner

1. **Chosen: the command-line scanner, on both platforms.** One script serves both, and
   the token never reaches Gradle. In exchange, the list of the libraries has to be given to it.
2. The Gradle plugin of Sonar for Android. It finds the libraries by itself, but runs
   inside the build of the project, with the token, and adds a plugin that has to follow
   the Gradle and Android versions.

### What a file without usable coverage becomes

1. **Chosen: it is left out of the measure of the coverage**, and the summary of the run counts
   it. The percentage stays true for what was measured.
2. It counts as 0 %, as Sonar does by default. One merge of Dependabot would make the
   coverage fall without any change of the tests.

### Which token the CI receives

1. **Chosen: the narrowest one that exists.** On the server, `connect-sonar.sh` uses the
   token of the owner to create one that only analyses this project. On Cloud, it is the
   token of the keychain itself.
2. The token of the keychain everywhere. Simpler, but a leak in one Android project would
   open the whole server.

## Design

### Layout of this repository

```
copier.yml                                    gains the question sonar
new-project.sh                                gains --sonar
connect-sonar.sh                              connects a project to Sonar
ci/install-sonar-scanner.sh                   installs the scanner, for Linux x64 and macOS arm64
ci/stored-coverage.sh                         turns the stored coverages of iOS into the reports that Sonar reads
ci/sonar.sh                                   sends the analysis, for both platforms
ci/sonar-settings.jq                          reads sonar-project.properties, for these two scripts
.github/workflows/android-ci.yml, ios-quality.yml   gain the steps of the analysis
templates/githooks/pre-push                   calls scripts/store-coverage.sh when it exists
project/<platform>/sonar-project.properties   settings of Sonar, only when it is chosen
project/<platform>/scripts/check.sh           measures the coverage
project/<platform>/.github/workflows/ci.yml   hands the connection over, only when it is chosen
project/android/gradle/quality.gradle.kts     coverage, report of detekt, list of libraries
project/ios/scripts/store-coverage.sh         stores the coverage, only when Sonar is chosen
```

### Choice in the template

The question `sonar` offers `server` and `none` for Android, `cloud` and `none` for iOS,
with the default `none`. **The file `sonar-project.properties` is what tells every other part
that Sonar is chosen.** It holds the source and test directories, the encoding and the
exclusions. It belongs to the project: an update creates it when the answer changes from
`none`, and never touches it afterwards. An update brings it back if the project deleted it: Sonar is
turned off with `copier update --data sonar=none`, which removes it. The paths of the reports are
not in it, `ci/sonar.sh` adds them.

To add Sonar to an existing project: `copier update --data sonar=cloud` (or `server`), the
setup script of the platform for the new pre-push hook, then `connect-sonar.sh`.

### Connection

| Name in GitHub | Kind | Content |
|---|---|---|
| `SONAR_TOKEN` | secret | the token of the project on the server, or the one of Cloud |
| `SONAR_HOST_URL` | secret | the address of the server, Android only |
| `SONAR_ORGANIZATION` | variable | the organization of Cloud, iOS only |
| `SONAR_PROJECT_KEY` | variable | `<owner>_<repository>`, as Sonar knows the project |

The organization and the key are variables because GitHub hides the value of a secret
everywhere, which would break the link of the summary. The `ci.yml` of the project hands the
four values to the shared workflow, which declares them all as optional.

The owner stores these values once in the keychain, each with a command that asks for it
without showing it:

```
security add-generic-password -U -a "$USER" -s harness-sonar-cloud-token -w
```

The other entries are `harness-sonar-cloud-organization`, `harness-sonar-server-url` and
`harness-sonar-server-token`. The last one is a user token of an administrator of the server.
The server has to be reachable from the machines of GitHub, with a certificate that they trust.

`connect-sonar.sh <directory>` reads them, then:

1. checks that the project has `sonar-project.properties` and a GitHub repository, that
   Sonar accepts the token, that this token has the rights that the next steps need, and that the
   address starts with `https://`, or with `http://` for `127.0.0.1` and `localhost` only;
2. creates the project if it does not exist: private, and the last 30 days as the definition of
   new code;
3. as long as Sonar has never analysed the project, gives it `main` as its main branch, and on
   the server the definition of new code and the Kotlin profile "Sonar way comprehensive". A
   server that does not have it, as in version 26.1, keeps its default one, and the script says
   to choose this profile after an update of the server. The first analysis ends this: a run that
   was interrupted is finished by the next one, and the settings of a project in use belong to
   the owner;
4. on the server, creates the token of the project, under a new name;
5. writes the secrets and the variables with `gh`, the secrets through its standard input;
6. on the server, revokes the previous token that this command created, only now, so that a
   failure never leaves the project with a revoked token;
7. warns when the pre-push hook of an iOS project is older than this feature.

`connect-sonar.sh --check <platform>` does step 1 without a project. `new-project.sh --sonar`
calls it with its other checks, before it creates anything, then connects the project between
the creation of the repository and the push of `main`. Values go to `curl` through its
standard input: an argument could be read by every process of the Mac.

### Coverage on Android

`gradle/quality.gradle.kts` turns the coverage on when Gradle receives the property
`harnessCoverage`, with the setting that Robolectric needs. `scripts/check.sh full` gives this
property when the project has `sonar-project.properties`; `fast` never does, so the end of a turn
costs nothing more. A new command, `scripts/check.sh coverage`, writes the coverage report of each
module and the list of the libraries. After `full`, it does not run the tests again. detekt writes
its report at each run, with paths from the root of the project.

### Coverage on iOS

**Measure.** When the project has `sonar-project.properties`, `scripts/check.sh fast` runs the
tests with the coverage, then writes `.build/coverage.json`: for each Swift file, its path, its
git blob and its executable lines, covered or not; and for each test, its file, its name, its
result and its duration. The blob is the one of the file on disk. The file of a test is found from
the declaration of its suite; a test whose file is not found is left out and counted. A
failure here gives a warning, never a failed check.

**Storage.** `scripts/store-coverage.sh` puts this file in a commit without parent, whose
author is `harness`, and pushes it to `refs/harness/coverage/<UTC date and time>-<tree>`. The same
push deletes the references whose date is more than 90 days old. The pre-push hook calls
it after the check has passed, with the remote of the push, and ignores its status. Unlike the
check script, it keeps the git configuration of the push: at the first push, `new-project.sh`
gives there the sign-in to GitHub. It asks no question and gives up after
30 seconds. Its own push runs the hook again, which leaves at once since no branch is sent.
Run by hand without an argument, it first runs `scripts/check.sh fast`: this is the command that
the summary gives for a commit that no Mac has tested.

**Use.** The shared workflow fetches these references with the read access of the job. It
ranks the stored coverages by the number of files that are identical to those of the
checkout, then by date, so that the coverage of the very same commit comes first. Each
file takes its coverage from the first one that measured the same blob. A file that finds none is
added to the `sonar.coverage.exclusions` of the project, and counted unless the project already
excludes it. The test results come from the first one only, for the
test files that are identical.

### Analysis in the shared workflows

After all the other steps, when every check has passed and `sonar-project.properties` exists:

| Step | Android | iOS | Token |
|---|---|---|---|
| Prepare | on a push to `main`: `scripts/check.sh coverage` | fetch and convert the stored coverage | GitHub, read only, iOS |
| Install the scanner | exact version, checksum verified | the same | none |
| Analyse | `ci/sonar.sh` | `ci/sonar.sh` | Sonar |

- `ci/sonar.sh` writes the final settings in a temporary file: those of the project, without
  the ones that name a server, an organization, a token or a wait for the gate, then
  those of the harness. The exclusions of both are added up.
- On Android, if the first step fails or a report is missing, nothing is sent and the summary
  says why: without the coverage or the libraries, Sonar would show false progress. On iOS the
  analysis is sent all the same, as criterion 5.6 says.
- It stops the scanner after 10 minutes. It always ends with status 0, and the three steps
  have `continue-on-error`. Each step has its own time limit: 5 minutes, 3 minutes, and 11 for the
  analysis. The limit of the job grows by 20 minutes, so that Sonar never makes the job reach it, but only
  when the workflow receives the key of a project or a test address: a project without Sonar keeps its limit.
- It keeps the output of the scanner in a file and shows only its warnings and errors, in which
  the address of the server, its host name and the token are replaced.
- The summary says one of: the link to the analysis on Cloud; "sent to your SonarQube server";
  skipped, because the connection is missing; or failed, with the reason and, for a refused
  token, the command `connect-sonar.sh`. For iOS it adds the number of files without coverage.
- A pull request of iOS is given to Cloud with its number, its branch and its base.

### Profiles on SonarQube Cloud

The owner chooses "Sonar way comprehensive" as the default Swift profile of the
organization, once, in its settings. The scripts do not: it concerns every project of the
organization. Without it, everything works with 28 rules instead of 65.

## Tests

- **Quick tests**, with stand-ins for `curl`, `security`, `gh`, `git push` targets and the scanner:
  - each answer to the question, on both platforms, and that `none` gives the same files as
    before this feature; the updates from `none` to `none` and from `none` to a choice;
  - `connect-sonar.sh` and `new-project.sh --sonar`: each missing value, a refused token, an
    unreachable server, an existing project, and that no value appears in the output, in a
    file or in the arguments of a command;
  - `ci/sonar.sh`: success, failed analysis, time limit, missing connection, settings of the project
    that try to change the server, and that the address and the token are never shown;
  - the choice of the stored coverage: same commit, changed file, several candidates, none;
  - `store-coverage.sh` on a local repository: content, references, deletion after 90 days,
    unreachable remote; and the hook that lets the push go on.
- **On generated projects**, in the CI of this repository: one Android and one iOS project with
  Sonar, whose reports must hold covered and uncovered lines; and both shared workflows with a
  Sonar that does not answer, which must pass and whose summary must say that the analysis
  failed. For this, the shared workflows gain an input that gives the address of Sonar and
  forces the analysis. It is refused without the input `artifact`, which only this repository uses.
  "Failed" is not enough for the job `Result`: the analysis also fails when the reports of Android are missing, and a broken
  `scripts/check.sh coverage` would stay unseen. `ci/sonar.sh` therefore gives a second output, `scanner=started`, which
  the shared workflows give back as `sonar-scanner`. `Result` requires both, for each shared workflow that ran. Nothing
  else depends on it.
- `tests/workflows.test.sh` refuses any use of secrets today. It will accept the optional ones above and
  no other.
- What only a real Sonar can show is checked in the pilots.

## Release and pilot

Template `v1.2.0`. The branch `v1` moves before the tag, because the new `ci.yml` of the projects
needs the new shared workflows. The iOS pilot is updated with `sonar=cloud`, the Android one with
`sonar=server`. Each then shows its first analysis, a run with a wrong token that stays green, and
the CI time it adds. The iOS pilot also shows a pull request with new uncovered lines, its merge,
and a commit made on GitHub.

## What the work needs from the owner

- The four values in the keychain, before the pilots.
- The default Swift profile of the organization.

## Left to the builder

- The exact text of the messages, and the form of `.build/coverage.json`.
- How Copier is told to create `sonar-project.properties` once and then leave it alone.
- How the fetch of the stored coverage receives the GitHub token without writing it in the
  git configuration.

## Decisions

- ADR 0012: Sonar informs without blocking, on the server for Android and on Cloud for iOS.
- ADR 0013: the coverage of iOS is stored in git references of the project.
- ADR 0014: both platforms use the command-line scanner of Sonar.
