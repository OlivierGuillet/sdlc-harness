# Android project template and shared CI

Status: requirements and design approved on 2026-12-29. Released as `v1.0.0` on
2026-12-30 and validated by a pilot project the same day, together with `v1.0.1`
(see "Release and pilot").

This is step 2 of four. Step 1 (`docs/specs/quality-hooks/`) made the harness
run a project's `scripts/check.sh` at the right moments. Steps 3 and 4 (iOS
template, then Sonar, MobSF and DAST) get their own design and plan.

## Intent

A new Android project should start with its quality checks, its CI and the
harness already in place, and should keep receiving improvements to that
tooling afterwards. Today the starting point is an Android Studio plugin
(`android-generator-plugin`) whose projects have no lint, no CI and no way to be
updated once generated.

This step moves the useful part of that generator into a Copier template in this
repository, adds a CI workflow shared by all projects, and proves both on a
pilot project. The old generator can then be retired.

## Terms

- **Template**: `copier.yml` and the directory `project/android/` of this
  repository. A template version is a `vX.Y.Z` git tag.
- **Features**: Navigation 3, Hilt and Room. Each is chosen on its own, which
  gives eight combinations.
- **Generated project**: the result of the template for one set of answers.
- **Tooling files**: the files of a generated project that the template keeps up
  to date: the check script, the CI and Dependabot configuration, and the
  configuration of the formatter and of the static analysis tools.
- **Project files**: every other generated file, among them the application
  code, its resources and tests, the versions of the libraries, the exceptions
  to the security tools and the README. They belong to the project as soon as it
  is generated. The full list of both kinds is under Design.
- **Shared workflow**: `.github/workflows/android-ci.yml` of this repository,
  which projects call at `@v1`.
- **Security tools**: mobsfscan, Semgrep, gitleaks and OSV-Scanner.
- **Check script**: `scripts/check.sh`, with the contract set in
  `docs/specs/quality-hooks/design.md`.

## Requirements

### Requirement 1: Project generation

#### Acceptance Criteria

1. When the template is copied, the template shall ask for the platform, the project name, the application ID, the minimum SDK and whether to include each of the three features.
2. ~~The template shall offer `android` as the only platform.~~ (removed 2026-12-31: replaced by REQ-ios-template-1.1)
3. If the application ID is not a valid Android application ID, or the minimum SDK is lower than 24, then the template shall refuse the answer and generate no file.
4. When the template is copied, the generated project shall use the application ID as its namespace, its `applicationId` and the package of its sources, and the project name as its application label.
5. The generated project shall contain the dependencies, Gradle plugins and source files of the chosen features and none of those of the other features.
6. When `scripts/check.sh full` is run on a freshly generated project, the check script shall exit with status 0 for each of the eight combinations of features.
7. The generated project shall hold no secret, no absolute path and no reference to the machine that generated it.

### Requirement 2: Application skeleton

#### Acceptance Criteria

1. When the application starts, the application shall display a Compose Material 3 screen, in light or dark colours according to the system setting.
2. Where Navigation 3 is included, when the user selects one of the three destinations, the application shall display the screen of that destination, different from the other two, through a Navigation 3 back stack.
3. Where Navigation 3 is included, when the user goes back from a destination other than the first, the application shall display the first destination.
4. Where Navigation 3 is included, when the activity is recreated, the application shall display the destination that was displayed before.
5. Where Room is included, the application shall provide a database with one sample entity that can be inserted, read by identifier, listed as a `Flow` and deleted.
6. Where Hilt and Room are both included, the application shall provide the sample DAO by injection.
7. The generated project shall include tests of the criteria above that apply to it, and these tests shall run on the JVM without a device or an emulator.

### Requirement 3: Check script

#### Acceptance Criteria

1. When `scripts/check.sh format` is given Kotlin files (`.kt`, `.kts`), the check script shall reformat these files with ktlint and change no other file.
2. When `scripts/check.sh format` is given only files of other types, the check script shall exit with status 0 without starting Gradle.
3. When `scripts/check.sh format` is run without a file, the check script shall reformat every Kotlin file of the checkout.
4. If a given Kotlin file cannot be formatted, then the check script shall exit with a non-zero status and print the name of the file and the reason.
5. When `scripts/check.sh fast` is run, the check script shall check the formatting, run Android Lint and run the unit tests, and shall exit with a non-zero status if one of them fails.
6. If Android Lint reports a warning or an error, other than the notice that a newer version of a dependency or of an SDK exists, then `scripts/check.sh fast` shall fail.
7. When `scripts/check.sh fast` is run, the check script shall modify no file that git does not ignore.
8. When `scripts/check.sh full` is run, the check script shall run everything `fast` runs, then detekt, then build the release APK with R8 enabled.
9. If detekt reports findings or fails to run, then the check script shall print them as a warning and shall not fail for that reason.
10. If the command has to start Gradle and no JDK or no Android SDK is found, then the check script shall exit with a non-zero status and print what is missing.
11. If the check script is called with an unknown command, then the check script shall exit with a non-zero status and print its usage.
12. If `fast`, `full` or `env` is given an argument, then the check script shall exit with a non-zero status without starting Gradle, and print this argument and its usage.

### Requirement 4: Template updates

#### Acceptance Criteria

1. When `copier update` moves a project to a newer template version, the update shall apply the changes made to the tooling files.
2. When `copier update` moves a project to a newer template version, the update shall create, change or delete no project file.
3. If a tooling file was changed both in the project and in the template at the same place, then the update shall leave conflict markers in that file rather than discard one of the two changes.
4. When a project is generated or updated, the project shall record the template version as a `vX.Y.Z` tag in its Copier answers file.
5. When an updated project has kept its own library versions, `scripts/check.sh full` shall still find every Gradle plugin that the updated tooling files need.

### Requirement 5: Shared CI workflow

#### Acceptance Criteria

1. When a pull request to `main` is opened or updated, or a commit reaches `main`, the generated project shall call the shared workflow at `@v1`.
2. When the shared workflow runs, the workflow shall run `scripts/check.sh full` of the calling project on a Linux runner.
3. When the shared workflow runs, the workflow shall run the four security tools on the calling project.
4. If a security tool reports a finding that neither the project nor the default list of the shared workflow accepts as an exception, then the shared workflow shall fail.
5. If one security tool fails, then the shared workflow shall still run the other security tools before it fails.
6. When a security tool reports a finding, the shared workflow shall show the tool, the rule and, when the finding has one, the file in the summary of the run, and shall never show the value of a secret.
7. The shared workflow shall check for known vulnerabilities both the direct and the transitive dependencies of the release application.
8. The generated project shall hold one documented place per security tool to list exceptions.
9. The shared workflow shall pin every third-party action to a full commit SHA, and every tool it installs, with the Python packages this tool needs, to an exact version.
10. The shared workflow shall need no secret and shall request read access to the repository contents only.
11. When a pull request receives a new commit while its previous run is in progress, the generated project shall cancel the previous run.
12. The shared workflow and the workflows of the generated project shall use no macOS or Windows runner.
13. When Gradle downloads a file of the group `org.robolectric` in the shared workflow or in the CI of this repository, the workflow shall take it from Google's mirror of Maven Central first.

### Requirement 6: Dependency updates

#### Acceptance Criteria

1. The generated project shall configure Dependabot for its Gradle dependencies and its GitHub Actions, with a weekly schedule.
2. The Dependabot configuration shall group Kotlin, KSP and the Compose compiler plugin in a single pull request.

### Requirement 7: Secret scan before a push

#### Acceptance Criteria

1. When a push sends a branch and gitleaks is installed, the pre-push hook shall scan with gitleaks the commits that the remote does not have yet, before it runs the check script.
2. If gitleaks reports a secret, then the pre-push hook shall refuse the push, name the file, the commit and the rule, and shall not print the secret.
3. If gitleaks is not installed, then the pre-push hook shall print one line that says the scan was skipped and continue.
4. If gitleaks fails for another reason than a finding, then the pre-push hook shall refuse the push and print its error.
5. When the repository has a gitleaks configuration file, the pre-push hook shall apply its exceptions, as the shared workflow does.

### Requirement 8: Project creation script

#### Acceptance Criteria

1. When `new-project.sh` is run with the platform `android`, a name, an application ID, a list of features and a target directory, the script shall generate the project from the latest template version, set the harness up with `templates/android-setup.sh`, and create a git repository whose first commit on `main` holds the result.
2. When the project is ready locally, `new-project.sh` shall create a private GitHub repository and push `main` to it.
3. Where the option to stay local is given, `new-project.sh` shall create no GitHub repository and shall not need `gh`.
4. If a required tool is missing, or `gh` is needed and not signed in, then `new-project.sh` shall exit with a non-zero status before it creates anything, and print what to install or run.
5. If the target directory exists and is not empty, then `new-project.sh` shall exit with a non-zero status and leave it unchanged.
6. If the GitHub repository cannot be created or the push fails, then `new-project.sh` shall keep the local project, exit with a non-zero status and print the command that resumes from there.
7. The script `new-project.sh` shall never wait for an answer on the terminal.

### Requirement 9: CI of this repository

#### Acceptance Criteria

1. When a pull request to `main` of this repository is opened or updated, the CI shall run the tests of `tests/`.
2. When such a pull request changes the template or the shared workflow, the CI shall generate the eight combinations and run `scripts/check.sh full` on each.
3. When such a pull request changes the template or the shared workflow, the CI shall run the security part of the shared workflow, as changed by the pull request, on a generated project that includes the three features.
4. When such a pull request changes neither the template, the setup of the harness, the shared workflow nor the CI of this repository, the CI shall build no generated project.

## Goals

- One command creates an Android project that is green on its first CI run.
- An improvement to the shared workflow reaches every project without a change in
  those projects; an improvement to the other tooling files reaches them with
  `copier update`.
- The harness stays usable without the template: `plugins/` and `dotfiles/` know
  nothing about it (REQ-quality-hooks-6.1).
- The step is finished when a pilot project, a small new application in a private
  repository, has shown on GitHub:
  - a green run on `main` and on a pull request;
  - a red run for each kind of defect: formatting, lint, failing test, vulnerable
    dependency, insecure code, committed secret (a fake one);
  - a `copier update` between two template versions;
  - the number of CI minutes one run costs, compared with the 2,000 a month.
- After the pilot, nothing in `android-generator-plugin` is needed any more.

## Non-goals

- No support for existing projects: the template only creates new ones.
- No iOS (step 3), and no question about Sonar (step 4, since added by
  `docs/specs/sonar/design.md`).
- No secret is created: nothing in this step needs one. Since step 4,
  `new-project.sh --sonar` and `connect-sonar.sh` create those of Sonar. They are
  optional: without them, the shared workflow passes as described here (REQ-android-template-5.10).
- No signing, no publication to Google Play, no signed release build.
- No test on a device or an emulator, locally or in CI.
- No security scan in `scripts/check.sh`: only the shared workflow and, for
  gitleaks, the pre-push hook run the security tools.
- No blocking detekt while version 2 is an alpha.
- No change to `android-generator-plugin` itself: its owner archives it.

## Constraints

- GitHub Free, private repositories: no branch protection and no code scanning.
  A red run does not prevent a merge, so the security tools fail the run
  themselves and the pre-push hook refuses direct pushes to `main`.
- 2,000 CI minutes a month for all the private projects together.
- `scripts/check.sh fast` runs at the end of each turn and before each push. It is
  meant to take less than 5 minutes; the harness stops it after 540 seconds.
- This repository is public: no token, private address or personal detail in it.
- Every `git` tag of this repository is a template version, and nothing else is
  tagged (ADR 0001).

## Anti-goals

- A template update that overwrites application code or a library version.
- A project whose CI turns red because the harness was changed and not tried on
  a generated project first.
- A generated project that needs this repository, or Copier, to build.
- A check that everyone learns to ignore: what cannot be acted on is listed as
  an exception with its reason, not left as a permanent warning.
- A secret value in a log, in a run summary or in this repository.

## Facts established by the study (2026-12-29)

From the generator:

- Its "Navigation 3" option does not depend on Navigation 3. It shows a
  `NavigationSuiteScaffold` whose three entries all display the same screen.
- Its ProGuard rules contradict each other (`-optimizationpasses` with
  `-dontoptimize`, rules that keep most classes) and never run, because
  minification is off. Its verification depends on a JDK path of one machine and
  writes to a fixed directory in `/tmp`.

Versions published on 2026-12-29:

| Tool | Version | Note |
|---|---|---|
| Kotlin | 2.4.21 | 2.5.0 exists, see "Kotlin version" under Design |
| Gradle | 9.9.4 | AGP 9.5 needs 9.6.0 or later |
| Android Gradle Plugin | 9.5.3 | supports API level 37 |
| KSP | 2.3.16 | independent of the Kotlin version since 2.3 |
| Compose BOM | 2026.12.00 | needs compileSdk 37.1 or later |
| Navigation 3 | 1.2.2 | needs minSdk 23, compileSdk 36 |
| Hilt | 2.61 | built with Kotlin 2.3.21 |
| Room | 2.8.5 | Room 3 is a different artifact, not needed here |
| Robolectric | 4.18.1 | minimum SDK 24; SDK 36 and 37 need Java 21 |
| Spotless | 8.12.0 | default ktlint 1.8.0 |
| detekt | 2.0.0-alpha.8 | built with Kotlin 2.5.0, Gradle 9.9.4, AGP 9.5.3 |
| Copier | 9.19.3 | needs Python 3.11 |
| gitleaks | 8.30.1 | |
| OSV-Scanner | 2.8.1 | |
| Semgrep | 1.190.0 | |
| mobsfscan | 1.2.0 | brings its own Semgrep, 1.172.0 |

From the documentation and the source code of the tools:

- **Copier.** During an update, `_copier_operation` is `update` in the three
  renderings Copier makes, so a path excluded for that operation is left out of
  all of them. Copier then sees the project's own file as one the project added.
  The recorded version is `git describe --tags`: a branch such as `v1` that
  points at the same commit does not appear in it. This answers the question
  ADR 0001 left open.
- **Spotless.** `-PspotlessIdeHook=<absolute paths>` formats only these files. It
  reports on standard error: `IS CLEAN`, `IS DIRTY`, `DID NOT CONVERGE`, nothing
  for a file it does not handle, or the error.
- **OSV-Scanner** reads `gradle.lockfile`, not version catalogs.
- **mobsfscan** exits with a failure on `ERROR`, on `WARNING` with an option, and
  never on `INFO`.
- **gitleaks** exits with status 1 both for a finding and for an error, unless
  `--exit-code` gives findings another status.
- **Semgrep** has no `p/android` rule set. `p/kotlin` holds 10 rules, and few
  rules of the general sets apply to Kotlin. mobsfscan carries most of the
  Android rules.
- **GitHub Actions.** In a reusable workflow, `job.workflow_repository` and
  `job.workflow_sha` give the repository and commit of the workflow itself, which
  makes it possible to check out the scripts that go with it.
- **`gradle/actions` v6.** Its default cache is proprietary and only a free
  preview for private repositories. `cache-provider: basic` is open source and
  free. It restores nothing when a build file has changed.
- **Dependabot** updates version catalogs, the Gradle wrapper and `uses:`
  references to reusable workflows. It would compare `@v1` with the tags of this
  repository, which number the template and not the workflow.

Measured on 2026-12-29 with a throwaway application that holds the three features:

- With Kotlin 2.5.0, Hilt 2.61 fails: "Provided Metadata instance has version 2.5.0,
  while maximum supported version is 2.4.0". With 2.4.21, everything compiles, the
  tests pass on the JVM and R8 builds the release APK.
- detekt's command line runs in full mode on this application, in 7 seconds, and
  finds a `!!` on a nullable value, which it cannot do without types.
- The Gradle configuration that holds detekt must not be consumable. Otherwise Gradle
  gives it to the unit tests in place of the classes of the application, and every
  test fails with `NoClassDefFoundError`.
- `warningsAsErrors` has no effect in `lint.xml`, although the documentation of lint
  announces it. Set on the Android extension, from the applied script, it works.
- `spotlessApply` on one file takes 0.6 seconds with a running Gradle daemon. It exits
  with an error when the file cannot be parsed.
- After a small edit, the three tasks of `fast` take 8 seconds; the release build takes
  30 to 50 seconds.
- On this fresh application Semgrep, gitleaks and OSV-Scanner report nothing. mobsfscan
  reports six missing hardening measures (`INFO`) and one `ERROR`,
  `android_task_hijacking2`, which its own text says is fixed by a target SDK of 29 or
  more. mobsfscan reads the manifest only and does not see that the target is 37.
- Lint reads the code that KSP generates for the tests, but the Android plugin does not make
  it wait for that task. After a change of a resource or of a library version, lint
  crashed in 11 of 17 runs in a new Gradle daemon and in 5 of 54 in a daemon already used.
  `gradle/quality.gradle.kts` sets the order.
- mobsfscan needs its own Semgrep on the `PATH`. Without it, it scans less and only says
  so in the `errors` field of its report.
- `copier update` leaves changed project files as they are, creates no new project
  file, merges the tooling files, leaves conflict markers on a real conflict and records
  the tag.
- When a repository answers with the status 429, Gradle 9.9.4 gives up on a file after 3
  tries, in 3 seconds. Both workflows set `org.gradle.internal.repository.max.tentatives` to
  8 through `GRADLE_OPTS`: 2 minutes per file. Refused metadata stops the build after that,
  but each refused jar waits for its own 2 minutes, so a refusal that lasts can reach the
  time limit of the job. This is accepted: the run would fail anyway, and only the output of
  `combination.sh` is lost. Robolectric 4.18.1, which ignores this setting, turns to Google's
  mirror of Maven Central instead.
- Twice, Maven Central refused `nativeruntime-dist-compat-1.0.20.jar` of Robolectric, 164 MB, to a
  runner. The second time, 8 tries were not enough although almost nothing else was being
  downloaded, and another runner got the file 3 seconds later. Google's mirror serves the same
  file, with the same size and SHA-1.
- The build of the project with the three features downloads 2,132 files, of which 900 MB
  come from Maven Central, 171 MB of them now through Google's mirror. The cache holds 1.2 GB.
  With it, the other combinations still download 5 to 52 files each, at most 7 MB from Maven
  Central. The defects, which try other library versions, download 168 files, 37 MB of them
  from there.

## Approaches

### Where the security tools run

1. **Chosen by the owner: in the shared workflow**, with gitleaks also in the
   pre-push hook. A new tool version or a fix reaches every project at once, and
   nothing has to be installed on the developer's machine. In exchange, findings
   appear only in CI, and a bad change to `v1` affects every project. gitleaks is
   the exception because a secret found in CI is already on GitHub.
2. In each project's `scripts/check.sh full`. Everything can be replayed locally
   and a project cannot be broken from outside. In exchange, four tools to
   install, and each change needs a `copier update` in every project.

### What a template update touches

1. **Chosen: the tooling files only.** The rest is generated once. Application
   code diverges from the first day, and Dependabot already owns the library
   versions: two tools changing the same lines would conflict every time.
2. Every file. Improvements to the skeleton would reach existing projects, where
   they are no longer wanted, as conflicts.

### How the template is written

1. **Chosen: plain files with little templating.** Each feature lives in its own
   files, included or not by their name; conditions inside a file are limited to
   the Gradle files, the activity, the manifest and what depends on the minimum
   SDK (theme, icon). The Kotlin code uses fixed
   names (`AppTheme`, `App`), so that only the package varies.
2. A complete application with every feature, from which a script derives the
   template. It opens in Android Studio, but adds a generator to maintain and
   test on top of Copier.
3. The generator's approach, code inside strings. That is what we are leaving.

### How the quality plugins are configured

1. **Chosen: one script, `gradle/quality.gradle.kts`,** applied by the root build
   file and carrying its own plugin versions. It is a tooling file, so an update
   can change it without touching the project's version catalog
   (REQ-android-template-4.5).
2. In the root build file and the version catalog. More common, but both files
   belong to the project, so tooling changes would never reach it.
3. A convention plugin in an included build. The recommended way for large
   builds; here it compiles a plugin on every cold CI run to configure two tools.

### How detekt runs

Of the 129 rules active by default in 2.0.0-alpha.8, 52 need the types of the code,
among them `UnsafeCallOnNullableType`, `UnreachableCode` and `UnusedVariable`.

1. **Chosen: the detekt command line with type information, started by a Gradle
   task.** All the rules run (`--analysis-mode full`, with the compile classpath of
   the application given by the task), and the alpha stays independent of the Kotlin
   and Android plugins of the project: it cannot stop the build from configuring.
2. The same command line without types. Nothing to feed it, but only 77 of the 129
   rules run.
3. The detekt Gradle plugin. It runs every rule, but must match the Kotlin and AGP
   versions, which Dependabot changes. To reconsider when 2.0 is stable.

## Design

### Layout of this repository

```
copier.yml                          questions, exclusions, _subdirectory
project/android/                    the template
new-project.sh                      creates a project and its GitHub repository
ci/install-security-tools.sh        exact versions and SHA-256 sums
ci/semgrep-requirements.txt         Semgrep and its Python packages, with their sums
ci/mobsfscan-requirements.txt       the same for mobsfscan
ci/android-security.sh              runs the four tools, writes the summary
ci/security-lib.sh                  what this script shares with the one of iOS projects
ci/mobsfscan-accepted.txt           hardening rules accepted by default
ci/release-lockfiles.init.gradle.kts  lists the release dependencies for OSV
ci/robolectric-mirror.init.gradle.kts  takes Robolectric from Google's mirror
.github/workflows/android-ci.yml    the shared workflow
.github/workflows/ci.yml            the CI of this repository
templates/githooks/pre-push         gains the secret scan
tests/                              gains the tests of all the above
tests/android/                      the tests that build generated projects
tests/changed.sh                    says which platforms a pull request changes
```

The files of iOS are described in `docs/specs/ios-template/design.md`.

`plugins/` and `dotfiles/` do not change.

### Questions

| Question | Rule |
|---|---|
| `platform` | `android` or `ios`, without a default. The other questions here are asked for `android` |
| `project_name` | letters, digits, spaces, `-` and `_`; it becomes the label, and the root project name |
| `application_id` | at least two segments of lowercase letters and digits, each starting with a letter, none a Java or Kotlin keyword; it is also the package name |
| `min_sdk` | 24 to 37, default 24 |
| `navigation`, `hilt`, `room` | yes or no, default no |

`compileSdk` is 37.2 and `targetSdk` 37. The build runs on JDK 21 and produces Java
17 bytecode.

### Files of a generated project

| Kind | Files | On `copier update` |
|---|---|---|
| Tooling | `scripts/check.sh`, `gradle/quality.gradle.kts`, `config/detekt.yml`, `lint.xml`, `.editorconfig`, `.github/workflows/ci.yml`, `.github/dependabot.yml`, `.copier-answers.yml` | merged |
| Project | everything else: `app/`, `build.gradle.kts`, `settings.gradle.kts`, `gradle.properties`, `gradle/libs.versions.toml`, the Gradle wrapper, `.gitignore`, `README.md`, `.gitleaks.toml`, `.mobsf`, `.semgrep-exceptions`, `osv-scanner.toml` | never touched |

`copier.yml` lists the project files in `_exclude`, under a condition on
`_copier_operation`. A test compares the two lists with the content of
`project/android/`, so that a new file has to be put in one of them.

The files of the harness (`.harness`, `CLAUDE.md`, `.claude/settings.json`,
`.githooks/`) are not in the template. `templates/android-setup.sh` installs them,
as in any Android project, and running it again updates them.

### Application skeleton

One `app` module, Compose and Material 3, light, dark and dynamic colours.

- **Without Navigation 3**: one screen.
- **Navigation 3**: three destinations in a `NavigationSuiteScaffold`, each with
  its own screen and its own saved back stack, following the "top level
  destinations" recipe of the Navigation 3 documentation. Back from the second or
  third destination returns to the first, and from the first leaves the
  application.
- **Hilt**: the application class and the activity entry point. The module that
  provides the database exists only with Room; there is no empty module.
- **Room**: the generator's entity, DAO and database.
- **Release build**: R8 on, with an empty rules file. The libraries bring their
  own rules.
- **Tests**: Robolectric with Compose, Room and Hilt test support, in
  `app/src/test`. There is no `androidTest` directory.

The names of these tests describe the behaviour and carry no requirement ID: they
belong to projects that do not have this specification. The tests of this
repository map each ID to them, see Tests.

### Kotlin version

Kotlin 2.4.21, because Hilt 2.61 refuses 2.5.0. The library that Hilt uses to read Kotlin
metadata is not forced to a newer version. The Dependabot configuration ignores Kotlin 2.5
and later until a Hilt release supports it. That file is a tooling file: a later template
version lifts the limit in every project.

### Check script

`scripts/check.sh` runs with bash 3.2.

- **Java and SDK.** It uses `JAVA_HOME` when it is a JDK 21 or later, then
  `/usr/libexec/java_home`, then the usual Homebrew and Android Studio locations.
  The SDK comes from `local.properties`, `ANDROID_HOME` or the default location of
  the system, in the order of the Android plugin, so that `env` names the SDK the build
  uses. It stops with a message that names what is missing.
- **`format`** keeps the existing `.kt` and `.kts` files among its arguments, exits
  if none is left, and calls `spotlessApply` with `-PspotlessIdeHook`. It fails
  when Gradle fails, or when Spotless reports a file that did not converge, which is no
  error for Gradle. Without a file, it runs `spotlessApply` on everything.
- **`fast`** runs `spotlessCheck`, `lintDebug` and `testDebugUnitTest` in one
  Gradle call with `--continue`, so that one run shows every failure.
- **`full`** runs `fast`, then the `detekt` task with type information, whose failure becomes a warning,
  then `assembleRelease`.

`gradle/quality.gradle.kts` makes lint treat warnings as errors and points it to
`lint.xml`, which disables the checks that only report a newer version: `GradleDependency`, `NewerVersionAvailable`,
`AndroidGradlePluginVersion`, `OldTargetApi`.

A fourth command, `env`, prints the JDK and the SDK the script would use, or fails like
the others when one is missing. `new-project.sh` and `ci/android-security.sh` use it.

### Shared workflow

One job on `ubuntu-24.04`, limited to 30 minutes. A second job would repeat the
checkout and the Gradle setup, and GitHub rounds each job up to a full minute.

1. Check out the project with its full history, without keeping the credentials.
2. Check out this repository at `job.workflow_sha`, in another directory. A sparse
   checkout takes `ci` only, because the build files of the template would otherwise
   count in the key of the Gradle cache. That key also covers the init scripts of `ci`: an
   edit of one gives each project one cold run.
3. Set up JDK 21, Gradle with the `basic` cache, and a cache for the Android
   images Robolectric downloads outside the Gradle directory. Before Gradle, a link
   `gradle` at the root of the workspace shows the version catalog of the project to
   that cache, which looks for catalogs there only.
   An init script of this repository, `ci/robolectric-mirror.init.gradle.kts`, makes
   Gradle look for the group `org.robolectric` on Google's mirror of Maven Central
   first. A library that the mirror does not have comes from the repositories of the
   project, which has nothing to change (ADR 0008). When the mirror answers 429 or
   5xx until the last try, or cannot be reached, Gradle stops and does not go on to these
   repositories.
4. Run `scripts/check.sh full`.
5. Even if step 4 failed: install the security tools and run
   `ci/android-security.sh`.
6. On failure, keep the lint and test reports for 7 days. They quote lines of the
   source code, so a committed secret could appear in them. This is accepted: whoever
   can download them can read the repository. The reports of the security tools are
   never kept.

The project calls it on pull requests to `main` and on pushes to `main`, with
`contents: read` and a concurrency group that cancels the previous run of the same
pull request.

`ci/android-security.sh <project>` runs every tool, then fails if one of them
reported something or could not run. It reads their JSON reports and writes one
table per tool in the run summary: rule, file and line, or package, version and
vulnerability for OSV-Scanner, never the matched text.

| Tool | Scans | Fails on | Exceptions |
|---|---|---|---|
| gitleaks | the history of the checked commit, `--redact` | any finding | `.gitleaks.toml` |
| mobsfscan | the committed files | any finding, `INFO` included | `.mobsf` |
| Semgrep | the committed files, with `p/kotlin` and `p/security-audit`, metrics off | any finding | `.semgrep-exceptions` |
| OSV-Scanner | the release dependencies | any known vulnerability | `osv-scanner.toml` |

- **Committed files** means an export of the commit, so that build output is not
  scanned.
- **mobsfscan** also reports the absence of hardening: no certificate pinning, no
  root detection, no screenshot protection. These findings have no file. They are
  accepted by default through `ci/mobsfscan-accepted.txt`, in this repository, so
  that a new rule of this kind does not turn every project red. A project asks for
  one of them by naming it under `severity-overrides` in its `.mobsf`. The generated
  `.mobsf` holds one exception, `android_task_hijacking2`, with its reason.
  By itself, mobsfscan skips every path that holds a word such as `spec`, and takes a
  Semgrep that died for one that found nothing. The command that the installer writes
  corrects both.
- **Code that a parser does not know**, such as a guard in a `when`: Semgrep and
  mobsfscan scan the rest of the file. The summary names the file, and this alone does
  not fail the run. Any other error of a tool does.
- **gitleaks** reads only the history that leads to the checked commit. A secret on
  another branch does not turn `main` red.
- **Semgrep** has no file for exceptions by rule. `.semgrep-exceptions` holds one rule
  per line, with a comment for the reason, and the script passes each to
  `--exclude-rule`.
- **OSV-Scanner** gets `osv-scanner.toml` through `--config`, because it would
  otherwise apply only to its own directory. It needs lock files. An init script of this repository makes Gradle
  write them for `releaseRuntimeClasspath`, and for the one of each product flavor,
  during the run. Projects therefore hold
  no lock file to keep up to date.
- The Semgrep rules and the vulnerability database are downloaded at each run:
  they are not pinned, and a run can turn red without a change in the project.

The workflow has one optional input, `artifact`: the name of an archive to check
instead of the calling repository. Only the CI of this repository uses it.

### Dependabot

Weekly, for Gradle and GitHub Actions, at most five open pull requests. One group
holds Kotlin, KSP and the Compose compiler plugin, another the minor and patch
updates of everything else, to save CI minutes. The GitHub Actions entry has nothing
to update until a project adds a workflow of its own. The configuration ignores this repository, because
`v1` moves by itself, and the versions in `gradle/quality.gradle.kts`, which the
template updates.

### Secret scan in the pre-push hook

After the refusal of `main` and before the check script, for each branch the push
sends, the hook runs:

```
gitleaks git --redact --verbose --no-banner --no-color --log-level error \
  --exit-code 42 [--config <top level>/.gitleaks.toml] \
  --log-opts="--no-textconv --text --diff-merges=remerge <local sha> [--not --remotes=<remote>]" \
  <top level>
```

`--config` needs the file, `--not` a named remote. `--text` shows the files that
`.gitattributes` marks as binary, `--diff-merges=remerge` what a merge commit changes
itself; it is left out with a git older than 2.35. The hook also neutralizes the git
settings and replace references that would hide something from gitleaks.

Status 42 is a finding. Any other failure, or an error printed with status 0, is a
failed scan. Both refuse the push. The hook
belongs to every harness project, not only to Android ones: an existing project
gets the scan when its setup script is run again. When a push is refused, the
message says that a secret already pushed elsewhere must be revoked, and names
`.gitleaks.toml` for a false positive.

### Project creation script

```
./new-project.sh --platform android --name "My App" --id com.example.myapp \
    [--with navigation,hilt,room] [--min-sdk 24] [--repo my-app] [--local] <directory>
```

1. Check the arguments, the tools (`git`, `jq`, `copier`, and `gh` signed in unless
   `--local`), the git identity and the target directory. Unless `--local`, check
   also that a JDK 21 and the Android SDK are found, with `check.sh env`: the push of step 4 needs them. Nothing is created before all of this
   passes.
2. Run Copier with the latest `v` tag of this repository on GitHub, in a temporary
   directory, then copy the result: Copier checks the answers, and a refused one leaves
   nothing behind.
3. Create the git repository, run `templates/android-setup.sh`, commit on `main`.
4. Create the private repository with `gh` and push `main`. The pre-push hook allows
   the creation of `main` and runs the fast check, which is the first proof that the
   project builds.

`--repo` defaults to the name of the directory. Every command runs without standard
input, and git without its prompts, so that none can wait for an answer. Options documented as "for tests"
replace the source and version of the template. No secret is handled in this step. With `--sonar`,
which step 4 adds, `connect-sonar.sh` writes those of Sonar in the GitHub repository (`docs/specs/sonar/design.md`).

### CI of this repository

On each pull request to `main`:

- `tests`: every `tests/*.test.sh`, on Linux. They are run on macOS before a merge,
  because the hooks must also work with its bash 3.2 and BSD tools.
- `changes`: runs `tests/changed.sh`, which says for each platform whether the pull request
  touches its files: its directory of `project/`, its shared workflow, its scripts of `ci/`
  and `templates/`, its directory of `tests/`, and what both platforms use, such as
  `copier.yml` or this workflow. The jobs that build depend on it.
- `dependencies`: keeps in a cache the files that a build downloads: libraries, Gradle and
  the Android image of Robolectric, never what a build makes. When there is no cache for
  the versions of the template, it builds the project with the three features and saves
  one; otherwise it ends at once. `combinations`, `defects` and `shared-workflow` wait for
  it, and the first two restore the cache. A cache that cannot be read or saved, or that
  takes too long, fails no job.
- `combinations`: seven generated projects run `scripts/check.sh full`. Most use the
  default minimum SDK, one uses 26 and one 31, because lint refuses version checks
  that the minimum SDK makes useless.
- `archive` and `shared-workflow`: the eighth, with the three features, is generated and
  goes through `android-ci.yml` of the pull request as an archive.
- `defects`: the same project receives one defect at a time, and the script checks
  that the right tool refuses it.
- `result`: always runs, and passes only when `tests` and `changes` succeeded and, for each
  platform, the jobs that build all succeeded, or were all skipped because there is nothing
  to build. Its check, `Result`, is the only one to require on `main`. GitHub accepts a
  skipped check as passed, and a skipped matrix job or call of a shared workflow does
  not have the name it has when it runs, so the others cannot be required.

The jobs of iOS are described in `docs/specs/ios-template/design.md`.

Every job that runs Gradle uses the init script of the shared workflow for Robolectric.

On each push to `main` that changes the files of Android, only `changes`, `dependencies`,
`archive` and `shared-workflow` run. GitHub shares between pull requests only the caches of
the default branch, and the cache of `android-ci.yml` is saved only there. A pull request
that changes a version of the template finds none of them: `dependencies` then downloads
everything once, and `shared-workflow` once more, because its cache is its own.

When the cache of the shared workflow is warm, it may take results from Gradle's build
cache, as in real projects: this is accepted, because the seven combinations and the defects
always build. `setup-gradle` also saves after a failed job, so a refusal of Maven Central
during a cold run on `main` can store an incomplete cache under the final key, where it stays
incomplete. The only effect is more downloads; `gh cache delete <key>` removes it.

## Tests

Three levels, so that most of them stay quick:

1. **Bash tests with fake tools** (`tests/*.test.sh`): arguments, order, exit
   statuses and messages of `check.sh`, `new-project.sh`, `android-security.sh` and
   the pre-push hook. They need no JDK and no network. The cases that need the real
   gitleaks are skipped with a message where it is missing, and never in CI.
2. **Rendering tests** with the real Copier: the questions, the content of the eight
   combinations, updates between two versions of a template in a temporary
   repository. They are skipped with a message where Copier is missing, and never in
   CI.
3. **Build tests** with the real tools, in CI and on demand: `check.sh full` on each
   combination, the defects, and the requirements of the skeleton. For the latter,
   the script reads the JUnit reports of the generated project and checks that the
   test of each requirement ran and passed. The built projects hold the harness, as
   those of `new-project.sh` do.

Every criterion has a test whose name carries its ID. The secret used as a defect is
assembled while the test runs, so that none is stored in this repository.

## Release and pilot

1. Merge the pull request, once the CI of this repository is green.
2. Create the branch `v1` and the tag `v1.0.0` on that commit. As every project runs
   the code of `v1`, protect both branches on GitHub, which is possible because this
   repository is public. `main` requires a pull request and the check `Result`. `v1`
   refuses force pushes and deletion, but requires no pull request, because a release
   pushes `main` to it.
3. Create the pilot with `new-project.sh` and go through the list under Goals. What it
   reveals is fixed here and released as `v1.0.1`, which gives the pilot its
   `copier update`. The pre-push hook refuses most of the planned defects before the
   CI sees them: these pushes need `git push --no-verify`, which Claude uses only when
   the owner asks for it explicitly.
4. Record the measured CI minutes in this document.

The pilot was created on 2026-12-30 with the three features. Its run on `main` and a pull
request without a defect were green, and the six planted defects were refused, each by the
tool meant for it. GitHub rounds each job up to a full minute:

| Run | Time | Minutes |
|---|---|---|
| First run on `main`, without a cache | 538 s | 9 |
| Pull request that finds the cache of `main` | 130 to 199 s | 3 to 4 |
| Pull request that changes a build file or the catalog, so misses the cache | 332 and 429 s | 6 to 8 |

The 2,000 minutes a month therefore pay for about 500 ordinary runs, or for at least 220 runs without
a cache. Dependabot opened its first pull request, a run without a cache, as soon as the
project was pushed.

`copier update` then moved the pilot from `v1.0.0` to `v1.0.1`. It changed `scripts/check.sh`
and `.copier-answers.yml` only, without a conflict, and the pull request that holds this
update was green in 139 s.

Afterwards, a change to the workflow is released by moving `v1` forward, and a change
to the template by a new tag. The README describes both. A change to the workflow that
existing projects could not follow would become `v2`.

Pushes, tags, branch protection and the creation of the pilot repository are done with
the owner's agreement each time.

## What the work needs on the machine

JDK 21, Copier and gitleaks, installed with Homebrew on 2026-12-29; `gh`, signed in, for
the pilot only. The Android SDK is there with platform 37.0; the first build downloads
37.2, whose license is already accepted.

## Left to the builder

- The exact lint, detekt and `.editorconfig` rules beyond what is written above, as long
  as a fresh project passes them.
- The wording of messages, the look of the three screens, the split of the tests into
  files.
- The way `check.sh` groups Gradle calls, if the requirements still hold.

## Decisions

- ADR 0004: Copier template that updates the tooling files only.
- ADR 0005: security tools in the shared workflow, gitleaks also before a push.
- ADR 0006: quality tools configured in one applied script, detekt from its command line.
- ADR 0007: Android stack: Kotlin and SDK levels, Navigation 3, Hilt, Room, tests on the JVM.
- ADR 0008: in CI, Robolectric comes from Google's mirror of Maven Central.
