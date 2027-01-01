# Sonar: coverage and quality measures

Status: requirements approved on 2027-01-01. Design in progress.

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

## Trials

Made on 2027-01-01 on throwaway projects and a throwaway local server, to settle the
design. The rest of the design follows once the trials on iOS are done.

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
- Not tried yet: the analysis of Swift on Linux, which needs an account.
