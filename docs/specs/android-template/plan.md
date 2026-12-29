# Android Project Template and Shared CI: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One command creates an Android project with its quality checks and CI, and `copier update` keeps that tooling current.

**Architecture:** A Copier template (`copier.yml`, `project/android/`) generates the application once and keeps eight tooling files up to date. A reusable workflow, called at `@v1`, runs the project's `scripts/check.sh full`, then four security tools through a bash script of this repository. `new-project.sh` ties generation, harness setup and the private GitHub repository together.

**Tech Stack:** bash 3.2, `jq`, `git`, Copier 9.19.3, Gradle 9.9.4, AGP 9.5.3, Kotlin 2.4.21, GitHub Actions, gitleaks, OSV-Scanner, Semgrep, mobsfscan.

**Spec:** `docs/specs/android-template/design.md` (60 criteria, IDs `REQ-android-template-<N>.<M>`). ADRs 0004 to 0007 in `docs/adr/`.

**Reference application:** `.superpowers/sdd/android-template/spike/` in this worktree (git-ignored). It is a working application, package `com.example.spike`, with the three features, the applied quality script, the tests and the lint configuration. Everything in it was built and tested on 2026-12-29. Copy from it wherever a task says "from the reference".

## Global Constraints

- Scripts run with bash 3.2: no associative array, no `mapfile`, no `${var,,}`, no `timeout`, no `realpath`. Every path may contain a space.
- Versions, exactly: AGP 9.5.3, Gradle 9.9.4, Kotlin 2.4.21, KSP 2.3.16, Compose BOM 2026.12.00, Navigation 3 1.2.2, Hilt 2.61, Room 2.8.5, Robolectric 4.18.1, Spotless 8.12.0, ktlint 1.8.0, detekt 2.0.0-alpha.8, Copier 9.19.3, gitleaks 8.30.1, OSV-Scanner 2.8.1, Semgrep 1.190.0, mobsfscan 1.2.0. SDK: `minSdk` 24 by default, `compileSdk` 37.2, `targetSdk` 37. JDK 21.
- `plugins/` and `dotfiles/` do not change and never mention Copier or `project/android` (`tests/layering.test.sh`).
- The repository is public: no token, no private address, no machine-specific path, and no string that looks like a secret, in any versioned file. Tests assemble fake secrets while they run.
- No secret value ever reaches a log, a summary or a report that is kept.
- External commands never wait for an answer: non-interactive flags, standard input from `/dev/null`.
- No git tag is created by any task or test in this repository (every tag is a template release). Tests that need tags use a temporary repository.
- Tests come first. A test function is named `REQ_android_template_<N>_<M>_<what>`. Bash tests use `tests/lib.sh`; run one with `tests/<name>.test.sh`.
- The quick tests (`tests/*.test.sh`) need no JDK, no Android SDK and no network. The tests that build are in `tests/android/` and are not run by the loop over `tests/*.test.sh`.
- Tests that need Copier call `need_copier` (Task 1): skip with a message, or fail when `CI` is set.
- Builds on this machine use the environment file the controller gives (JDK 21, SDK, a `GRADLE_USER_HOME` outside the home directory). Never write to `~/.gradle`, `~/.m2`, `~/Library/Android` or `~/.claude`. Never use `pkill` or `killall`; stop Gradle with `./gradlew --stop`.
- Commit messages are plain imperative sentences in English, with no prefix. Commit on `feat/android-template` only; never push, merge or tag.
- The pre-commit hook of this repository is fixed, not bypassed, when it refuses a commit.

## Review Focus

Conditions the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. A security tool crashes or writes a report that is not JSON: the run fails and says the tool could not run; it is never read as "no finding" (Task 6).
2. The project lives in a directory whose name has a space, and `format` receives a file with a space or a comma in its name (Task 3).
3. The first push of a repository, or a push to a URL instead of a named remote: no remote-tracking reference exists, and the secret scan covers the whole history (Task 5).
4. The owner deleted a tooling file, for example `dependabot.yml`, or a project file: an update does not bring it back (Task 4).
5. A push that only deletes a branch or only sends a tag starts neither the secret scan nor the check script (Task 5).

## File Structure

| File | Responsibility |
|---|---|
| `copier.yml` | Questions, validation, computed values, exclusions on update |
| `project/android/` | The template. Only files that need it end in `.jinja` |
| `project/android/scripts/check.sh` | The check script, a plain file with no templating |
| `project/android/gradle/quality.gradle.kts` | Spotless, strict lint, detekt |
| `templates/githooks/pre-push` | Gains the secret scan |
| `ci/install-security-tools.sh` | Installs exact versions of the four tools in a directory |
| `ci/android-security.sh` | Runs the four tools on a project, writes the summary, decides the exit status |
| `ci/mobsfscan-accepted.txt` | Hardening rules accepted by default |
| `ci/release-lockfiles.init.gradle.kts` | Makes Gradle list the release dependencies |
| `.github/workflows/android-ci.yml` | The shared workflow |
| `.github/workflows/ci.yml` | The CI of this repository |
| `new-project.sh` | Creates a project and its GitHub repository |
| `tests/template.test.sh`, `tests/template-update.test.sh`, `tests/check-script.test.sh`, `tests/secret-scan.test.sh`, `tests/android-security.test.sh`, `tests/workflows.test.sh`, `tests/new-project.test.sh` | Quick tests |
| `tests/android/generate.sh`, `combination.sh`, `defects.sh` | Tests that build |

---

### Task 1: Template without features

**Files:**
- Create: `copier.yml`, everything under `project/android/` except `scripts/check.sh`, `.github/` and the feature files
- Modify: `tests/lib.sh` (add `need_copier`, `render`)
- Test: `tests/template.test.sh`

**Interfaces:**
- Produces, in `copier.yml`: questions `platform`, `project_name`, `application_id`, `min_sdk`, `navigation`, `hilt`, `room` as in the design table; computed values with `when: false`: `package_path` (`application_id` with `/` for `.`). `_subdirectory: "project/{{ platform }}"`, `_min_copier_version: "9.10.0"`.
- Produces, in `tests/lib.sh`: `need_copier` ; `render <directory> [question=value …]`, which copies the working tree's template (`copier copy --defaults --quiet --vcs-ref HEAD`, from a temporary clone so that uncommitted files are included) with `project_name="My App"` and `application_id=com.example.myapp` unless given, and returns Copier's status.
- Kotlin names used by later tasks: `MainActivity`, `ui/MainScreen.kt` with `@Composable fun MainScreen()`, `ui/theme/Theme.kt` with `@Composable fun AppTheme(darkTheme: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit)`.

Template files of this task: `settings.gradle.kts.jinja`, `build.gradle.kts.jinja`, `gradle.properties`, `gradle/libs.versions.toml.jinja`, `gradle/quality.gradle.kts`, the Gradle wrapper, `config/detekt.yml`, `lint.xml`, `.editorconfig`, `.gitignore`, `.gitleaks.toml`, `.mobsf`, `.semgrep-exceptions`, `osv-scanner.toml`, `README.md.jinja`, `{{ _copier_conf.answers_file }}.jinja`, `app/build.gradle.kts.jinja`, `app/proguard-rules.pro`, the manifest, `res/`, `MainActivity`, `MainScreen`, the theme, and one test, `ThemeTest`.

- [ ] **Step 1: Write the failing rendering tests** in `tests/template.test.sh`:

| Test | Asserts |
|---|---|
| `REQ_android_template_1_1_asks_for_the_seven_questions` | the top-level keys of `copier.yml` that do not start with `_` and are not computed are exactly the seven names |
| `REQ_android_template_1_2_offers_android_only` | `platform=ios` makes `render` fail; `platform=android` passes |
| `REQ_android_template_1_3_refuses_an_invalid_application_id` | for each of `myapp`, `com.1app`, `com.my-app.x`, `com..x`, `com.example.`, `Com.example.app`, `com.example.class`, `com.example.fun`: status not 0 and no file in the target |
| `REQ_android_template_1_3_refuses_a_minimum_sdk_out_of_range` | `23` and `38` refused, `24` and `37` accepted |
| `REQ_android_template_1_3_refuses_a_project_name_with_other_characters` | `My "App"`, `A/B` and the empty name refused; `Été 2027` and `my-app_1` accepted |
| `REQ_android_template_1_4_uses_the_application_id_and_the_name` | `namespace` and `applicationId` are the ID; `MainActivity.kt` is under `app/src/main/kotlin/com/example/myapp/` and declares that package; `app_name` is `My App` |
| `REQ_android_template_1_7_holds_no_path_of_the_machine` | no generated file contains `$HOME`, `/Users/`, `/home/`, the temporary directory or the output of `hostname`, except `_src_path` in the answers file |
| `REQ_android_template_5_8_has_one_exception_file_per_security_tool` | the four files exist and the README names each one |

- [ ] **Step 2: Run them.** `tests/template.test.sh` fails: `copier.yml` is missing.
- [ ] **Step 3: Write `copier.yml` and the files**, from the reference, without the feature parts. Points that the reference does not settle:
  - Names are fixed in the Kotlin code (`AppTheme`, `App`, `Theme.App`); only `package` and `import` lines vary.
  - Without Navigation 3, `MainScreen` shows the string `home_screen`, "Hello Android!", centred.
  - The dynamic colour test on `SDK_INT` is rendered only when `min_sdk` is below 31, and the icon directory is `mipmap-anydpi-v26` only when `min_sdk` is below 26: lint refuses both otherwise.
  - The manifest carries `allowBackup="false"`, `dataExtractionRules` and `fullBackupContent="false"`.
  - `gradle/quality.gradle.kts` applies the same block to `com.android.application` and `com.android.library` modules.
  - `.mobsf` ignores `android_task_hijacking2`, with the reason: the target SDK is 37 and Android fixes it from 29. The other three exception files hold only a commented example.
  - The README covers: requirements, the three commands of `check.sh`, a table of the exception files, `copier update`, and `git config core.hooksPath .githooks` for a new clone.
- [ ] **Step 4: Run the tests.** All pass.
- [ ] **Step 5: Write `ThemeTest`** in the template: `AppTheme` gives a background with a luminance above 0.5 by default and below 0.5 with `@Config(qualifiers = "+night")`; `the application starts on the first screen` displays "Hello Android!".
- [ ] **Step 6: Build the generated project** in a temporary directory:
  `./gradlew spotlessCheck lintDebug testDebugUnitTest detekt assembleRelease` exits 0. Repeat `lintDebug` with `min_sdk` 26, then 31.
- [ ] **Step 7: Commit** "Add the Android template without optional features".

### Task 2: Navigation 3, Hilt and Room

**Files:**
- Modify: `project/android/build.gradle.kts.jinja`, `gradle/libs.versions.toml.jinja`, `app/build.gradle.kts.jinja`, the manifest, `MainActivity.kt.jinja`, `strings.xml.jinja`
- Create: the feature files, each included by its name (`{% if room %}…{% endif %}`)
- Test: `tests/template.test.sh`

**Interfaces:**
- Consumes: `render` and the names of Task 1.
- Produces test classes that Task 8 reads by name: `NavigationTest` (``each destination shows its own screen``, ``back returns to the first destination``, ``the destination survives the recreation of the activity``), `SampleDaoTest` (``an inserted sample is read, listed and deleted``), `InjectionTest` (``the sample DAO is injected``).

| Feature | Files, relative to the package | Only with |
|---|---|---|
| `navigation` | `ui/navigation/Destination.kt`, `ui/navigation/NavigationState.kt`, another `ui/MainScreen.kt`, three icons, `NavigationTest` | |
| `hilt` | `App.kt`, `@AndroidEntryPoint` on `MainActivity`, `android:name` in the manifest | |
| `room` | `data/SampleEntity.kt`, `data/SampleDao.kt`, `data/AppDatabase.kt`, `SampleDaoTest` | |
| both | `di/DatabaseModule.kt`, `InjectionTest`, `hilt-android-testing` | `hilt` and `room` |

- [ ] **Step 1: Write the failing test** `REQ_android_template_1_5_contains_the_chosen_features_only`. For each of the eight combinations, it renders and checks presence and absence of: the files above; `navigation3`, `kotlinx-serialization`, `com.google.dagger`, `androidx.room`, `ksp` in the catalog (`ksp` with Hilt or Room); the matching plugins in both build files. It also checks that every alias of the catalog is used in a build file, and that no generated file contains `{%`, `{{` (except `${{` in workflows) or two consecutive blank lines in a `.kt` or `.kts` file.
- [ ] **Step 2: Run it.** It fails on the first feature.
- [ ] **Step 3: Add the features** from the reference.
- [ ] **Step 4: Run `tests/template.test.sh`.** All pass.
- [ ] **Step 5: Build** the combinations `navigation`, `hilt`, `room` and all three with the command of Task 1, Step 6. Each exits 0, and the JUnit reports show the tests above.
- [ ] **Step 6: Commit** "Add Navigation 3, Hilt and Room to the Android template".

### Task 3: Check script

**Files:**
- Create: `project/android/scripts/check.sh` (executable)
- Test: `tests/check-script.test.sh`

**Interfaces:**
- Produces: `scripts/check.sh format [file…] | fast | full | env`. `env` prints `JAVA_HOME=<path>` and `ANDROID_HOME=<path>` on two lines.
- For tests, in the environment: `CHECK_JAVA_CANDIDATES` and `CHECK_SDK_CANDIDATES`, lists of directories separated by `:` that replace the built-in ones.

The tests copy the script into a project directory with a space in its name and a fake `gradlew` that logs its arguments, one call per line, prints `$GRADLE_STDERR` on standard error and exits with `$GRADLE_EXIT`, or with the status that `$GRADLE_FAIL_ON` gives for a task name.

- [ ] **Step 1: Write the failing tests**:

| Test | Asserts |
|---|---|
| `REQ_android_template_3_1_formats_only_the_given_kotlin_files` | `format a.kt "b c.kts" d.xml` makes one call, `spotlessApply` with `-PspotlessIdeHook=<physical root>/a.kt,<physical root>/b c.kts` |
| `REQ_android_template_3_1_formats_a_file_with_a_comma_or_fails_clearly` | `format "a,b.kt"` exits non-zero and names the file, with no Gradle call |
| `REQ_android_template_3_2_ignores_other_files_without_gradle` | `format README.md` exits 0 with no call, also when no JDK is found; so does a file that no longer exists |
| `REQ_android_template_3_3_formats_everything_without_a_file` | `format` calls `spotlessApply` without the property |
| `REQ_android_template_3_4_reports_a_file_that_cannot_be_formatted` | Gradle exits 1 with an error on standard error: status not 0, the error is printed. `DID NOT CONVERGE` with status 0: status not 0 |
| `REQ_android_template_3_5_fast_checks_format_lint_and_tests` | one call with `spotlessCheck lintDebug testDebugUnitTest --continue`; a failure gives a non-zero status |
| `REQ_android_template_3_8_full_adds_detekt_and_the_release_build` | calls in order: those of `fast`, `detekt`, `assembleRelease`; a failure of `fast` stops there |
| `REQ_android_template_3_9_detekt_does_not_fail_the_check` | `detekt` fails: `assembleRelease` still runs, status 0, a line starts with `warning:`, or with `::warning::` when `GITHUB_ACTIONS` is `true` |
| `REQ_android_template_3_10_names_what_is_missing` | without a JDK: non-zero, `JDK 21` in the message; with a JDK 17 only: the same; without an SDK: `Android SDK` and `ANDROID_HOME`; for `fast`, `full` and `env` |
| `REQ_android_template_3_10_reads_the_sdk_from_local_properties` | `sdk.dir=/path with space` is used when `ANDROID_HOME` is unset |
| `REQ_android_template_3_11_prints_its_usage` | no command and an unknown one: non-zero, usage on standard error |

- [ ] **Step 2: Run them.** They fail: the script is missing.
- [ ] **Step 3: Write the script.** A JDK is accepted when its `bin/java -version` reports 21 or more; `/usr/bin/java` on macOS is a stub that exists without a JDK, so existence proves nothing. The script exports both variables for Gradle and passes `--console=plain`.
- [ ] **Step 4: Run the tests.** All pass. Also run them with `/bin/bash` on macOS.
- [ ] **Step 5: Try it for real** on a project of Task 2: `format` on one badly spaced file, `fast`, then `git status --short` prints nothing (REQ-android-template-3.7).
- [ ] **Step 6: Commit** "Add the check script of Android projects".

### Task 4: CI call, Dependabot and updates

**Files:**
- Create: `project/android/.github/workflows/ci.yml`, `project/android/.github/dependabot.yml`
- Modify: `copier.yml` (`_exclude`)
- Test: `tests/template-update.test.sh`, `tests/template.test.sh`

**Interfaces:**
- Consumes: the shared workflow by name, `OlivierGuillet/sdlc-harness/.github/workflows/android-ci.yml@v1` (Task 7).
- Produces: `_exclude` entries of the form `"{% if _copier_operation == 'update' %}/app/{% endif %}"`, one per project file or directory of the design table.

- [ ] **Step 1: Write the failing tests.** The update tests build a temporary repository from the working tree's `copier.yml` and `project/`, tag it `v1.0.0`, generate a project, commit it, change the template, tag `v1.1.0`, and run `copier update --defaults` with an absolute `_src_path`.

| Test | Asserts |
|---|---|
| `REQ_android_template_4_1_applies_tooling_changes` | a line added to each tooling file of the template is in the project |
| `REQ_android_template_4_2_touches_no_project_file` | every project file changed in the template, one added and one removed there: the project has the same content for all of them |
| `REQ_android_template_4_2_does_not_bring_back_a_deleted_file` | `dependabot.yml` and `ThemeTest.kt` deleted in the project stay deleted |
| `REQ_android_template_4_2_every_template_file_is_classified` | each file of a rendered project with the three features is either one of the eight tooling files or matched by an exclusion, never both |
| `REQ_android_template_4_3_leaves_conflict_markers` | the same line of `check.sh` changed on both sides: both versions are in the file, between markers |
| `REQ_android_template_4_4_records_the_tag` | `_commit` is `v1.0.0`, then `v1.1.0`, with a branch `v1` on the same commit |
| `REQ_android_template_4_5_quality_plugins_are_not_in_the_catalog` | the catalog and the build files name neither Spotless, ktlint nor detekt; `quality.gradle.kts` names the three with a version |
| `REQ_android_template_5_1_calls_the_shared_workflow` | triggers are `pull_request` and `push`, both on `main`; the only job uses the reference above |
| `REQ_android_template_5_10_requests_read_access_only` | `permissions` is `contents: read`, and no `secrets` key exists |
| `REQ_android_template_5_11_cancels_the_previous_run_of_a_pull_request` | the concurrency group uses the pull request number, or the commit on `main`; `cancel-in-progress` is `true` |
| `REQ_android_template_6_1_updates_gradle_and_actions_weekly` | both ecosystems, `weekly`, at most 5 open pull requests |
| `REQ_android_template_6_2_groups_kotlin_ksp_and_compose` | one group whose patterns match `org.jetbrains.kotlin.android`, `org.jetbrains.kotlin.plugin.compose`, `org.jetbrains.kotlin.plugin.serialization` and `com.google.devtools.ksp` |
| `REQ_android_template_6_1_ignores_what_the_template_updates` | ignored: `org.jetbrains.kotlin*` from `2.5`, `com.diffplug.spotless*`, `dev.detekt*`, `OlivierGuillet/sdlc-harness*` |

  YAML is read in tests with `ruby -ryaml -rjson -e 'puts JSON.dump(YAML.load_file(ARGV[0]))'` piped to `jq`: Ruby is on macOS and on the GitHub runners. The key `on` is read as `true`.
- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the two files and the exclusions.** The second Dependabot group, `libraries`, takes the minor and patch updates of everything else.
- [ ] **Step 4: Run both test files.** All pass.
- [ ] **Step 5: Commit** "Keep only the tooling of generated projects up to date".

### Task 5: Secret scan before a push

**Files:**
- Modify: `templates/githooks/pre-push`, `README.md` (section on the pre-push hook)
- Test: `tests/secret-scan.test.sh`; `tests/pre-push.test.sh` keeps passing unchanged

**Interfaces:**
- Consumes: git gives the hook the remote name in `$1` and one line per reference on standard input.
- Produces: the order refusal of `main`, secret scan, check script.

- [ ] **Step 1: Write the failing tests.** Most use a fake `gitleaks` on the `PATH` that logs its arguments and exits with `$GITLEAKS_EXIT`; the two marked "real" are skipped with a message when gitleaks is missing. The fake secret is assembled in the test from two halves.

| Test | Asserts |
|---|---|
| `REQ_android_template_7_1_scans_the_commits_the_remote_does_not_have` | one call per pushed branch, with `--redact`, `--exit-code 42` and `--log-opts=<sha> --not --remotes=origin`; it comes before the check script |
| `REQ_android_template_7_1_scans_everything_without_a_known_remote` | first push, and push to a path instead of a remote name: a secret in the first of two commits is found (real) |
| `REQ_android_template_7_1_does_not_scan_a_deletion_or_a_tag` | no call |
| `REQ_android_template_7_2_refuses_a_secret_without_showing_it` | real: push refused; output has the file, the commit and the rule; it does not have the secret |
| `REQ_android_template_7_2_does_not_run_the_check_after_a_finding` | status 42: the check script is not called |
| `REQ_android_template_7_3_continues_without_gitleaks` | exactly one line, with `gitleaks` and `skipped`; the check script runs |
| `REQ_android_template_7_4_refuses_when_gitleaks_fails` | status 1: refused, the message differs from the one of a finding and holds gitleaks' output |
| `REQ_android_template_7_5_applies_the_project_configuration` | real: the same secret passes with an allowlist in `.gitleaks.toml` |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Change the hook.** Collect the local commits while reading standard input, then scan. Remove the git variables from the environment of gitleaks, as for the check script. Each refusal names the `--no-verify` bypass, as today, and the message for a finding says to revoke a secret that was already pushed elsewhere and names `.gitleaks.toml`.
- [ ] **Step 4: Run** `tests/secret-scan.test.sh`, `tests/pre-push.test.sh` and `tests/git-hooks-setup.test.sh`. All pass.
- [ ] **Step 5: Commit** "Scan pushed commits for secrets in the pre-push hook".

### Task 6: Security tools

**Files:**
- Create: `ci/install-security-tools.sh`, `ci/android-security.sh`, `ci/mobsfscan-accepted.txt`, `ci/release-lockfiles.init.gradle.kts`
- Test: `tests/android-security.test.sh`

**Interfaces:**
- `ci/install-security-tools.sh <directory>`: puts `gitleaks`, `osv-scanner`, `semgrep` and `mobsfscan` in `<directory>/bin`, for Linux x64 and macOS arm64. Each Python tool has its own virtual environment. `bin/mobsfscan` is a wrapper that puts its own environment first on the `PATH`, because mobsfscan needs its Semgrep 1.172.0 and not 1.190.0.
- `ci/android-security.sh <project>`: expects the four tools on the `PATH`. Exit 0 when nothing is reported, 1 otherwise. Writes Markdown to `$GITHUB_STEP_SUMMARY` when set, and to standard output always.
- `ci/release-lockfiles.init.gradle.kts`: adds the task `writeReleaseLockfile` to every module. From `.superpowers/sdd/android-template/locks.init.gradle.kts`.

SHA-256 of the binaries, from the release pages:

| File | SHA-256 |
|---|---|
| `gitleaks_8.30.1_linux_x64.tar.gz` | `551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb` |
| `gitleaks_8.30.1_darwin_arm64.tar.gz` | `b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5` |
| `osv-scanner_linux_amd64` (2.8.1) | `57f5f728d1d2e5fe74c38e9e900d3ce707316b206360cfc3a798eb997d183b1f` |
| `osv-scanner_darwin_arm64` (2.8.1) | `93c32a5854767fe0d99a5065ee082d9d9f62a20499b3dae2d0d7d21e62d84fe5` |

How each tool runs, on the project or on an export of its `HEAD` (`git archive`) in a temporary directory:

| Tool | Command | A finding is | Could not run |
|---|---|---|---|
| gitleaks | `git --redact --no-banner --exit-code 42 --report-format json --log-opts=HEAD`, on the project | each entry: `RuleID`, `File`, `StartLine`, `Commit` | a status other than 0 and 42 |
| mobsfscan | `--type android --json`, on the export | each rule of `results` that is not accepted; its `files` may be missing | `errors` is not empty, or no valid report |
| Semgrep | `scan --metrics=off --disable-version-check --json --config p/kotlin --config p/security-audit`, plus `--exclude-rule` per exception, on the export | each entry of `results` | a non-zero status |
| OSV-Scanner | `scan source --format json --config <project>/osv-scanner.toml`, with `-L` for each `gradle.lockfile`, after `gradlew --no-configuration-cache -I <init script> writeReleaseLockfile --write-locks` | each vulnerability: package, version, identifiers | a status other than 0 and 1, a failed Gradle call, or no lock file |

`ci/mobsfscan-accepted.txt` holds `android_certificate_transparency`, `android_prevent_screenshot`, `android_root_detection`, `android_safetynet`, `android_ssl_pinning` and `android_tapjacking`, one per line, with `#` comments. A rule named under `severity-overrides` in the project's `.mobsf` is not accepted by default.

- [ ] **Step 1: Write the failing tests**, with fake tools that write the report given by the test:

| Test | Asserts |
|---|---|
| `REQ_android_template_5_3_runs_the_four_tools` | each fake tool is called once with the arguments above; with no finding the status is 0 |
| `REQ_android_template_5_3_scans_committed_files_only` | an ignored file of `build/` is not in the directory given to mobsfscan and Semgrep |
| `REQ_android_template_5_4_fails_on_any_finding` | one finding of each tool in turn, `INFO` included: status 1 |
| `REQ_android_template_5_4_accepts_the_default_hardening_rules` | the six rules alone: status 0; one of them under `severity-overrides`: status 1 |
| `REQ_android_template_5_4_passes_semgrep_exceptions` | two rules with comments and a blank line: two `--exclude-rule` |
| `REQ_android_template_5_5_runs_every_tool_after_a_failure` | the first tool fails: the three others are called, status 1 |
| `REQ_android_template_5_5_a_tool_that_cannot_run_fails_the_check` | for each tool: a crash, a report that is not JSON, a missing tool; for OSV-Scanner also no lock file: status 1 and `could not run` with the tool's name |
| `REQ_android_template_5_6_shows_the_tool_the_rule_and_the_file` | the summary has one table per tool with findings; paths are relative to the project; a finding without a file shows `-`; `\|` in a value is escaped |
| `REQ_android_template_5_6_never_shows_a_secret` | the fake reports hold a matched text in every field that can carry one (`Match`, `Secret`, `match_string`, `extra.lines`): it is in neither the summary nor the output |
| `REQ_android_template_5_7_lists_the_release_dependencies` | Gradle is called with the init script; every `gradle.lockfile` of two modules is passed |
| `REQ_android_template_5_9_installs_exact_versions` | the installer has one version and one SHA-256 per binary and `==` for each Python package; a wrong checksum stops it before anything is made executable |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the four files.**
- [ ] **Step 4: Run the tests.** All pass.
- [ ] **Step 5: Try it for real**: install in a temporary directory, run on the three-feature project of Task 2 after a commit. Status 0. The lock file lists transitive dependencies (REQ-android-template-5.7).
- [ ] **Step 6: Commit** "Add the security checks of Android projects".

### Task 7: Shared workflow

**Files:**
- Create: `.github/workflows/android-ci.yml`
- Test: `tests/workflows.test.sh`

**Interfaces:**
- Consumes: Task 6 scripts, `scripts/check.sh full`.
- Produces: `on: workflow_call` with one optional string input, `artifact`, the name of an artifact that holds `project.tar`, a project with its `.git` directory.

Actions, pinned to these commits with the version in a comment:

| Action | Version | Commit |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/setup-java` | v6.3.0 | `d1374f8ac74474200d16ef8ecee22c7ae7a51880` |
| `gradle/actions/setup-gradle` | v6.5.0 | `e8fca55a592a1b6a1217db26eec54c8faaf5aceb` |
| `actions/cache` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| `actions/download-artifact` | v8.0.2 | `9000827ccba6bdab643e8b6fd33ac0654aef8333` |

- [ ] **Step 1: Write the failing tests**, on the YAML converted as in Task 4:

| Test | Asserts |
|---|---|
| `REQ_android_template_5_2_runs_the_full_check_on_linux` | one job, `ubuntu-24.04`, 30 minutes; a step runs `scripts/check.sh full` |
| `REQ_android_template_5_3_runs_the_security_script_of_the_same_commit` | the second checkout uses `job.workflow_repository` and `job.workflow_sha`; the security step runs `ci/android-security.sh` from it |
| `REQ_android_template_5_5_checks_security_after_a_failed_check` | the install and security steps have `!cancelled()` |
| `REQ_android_template_5_9_pins_every_action` | in every workflow of `.github/workflows/`, each `uses:` is a local path or ends with 40 hexadecimal digits |
| `REQ_android_template_5_10_needs_no_secret_and_reads_only` | `permissions` is `contents: read`; the text has no `secrets.`; both checkouts have `persist-credentials: false` |
| `REQ_android_template_5_12_uses_linux_runners_only` | every `runs-on` of every workflow, here and in the template, starts with `ubuntu-` |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the workflow** with the steps of the design: project (checkout with `fetch-depth: 0`, or the artifact), harness, JDK 21 `temurin`, Gradle with `cache-provider: basic`, cache of `~/.m2/repository/org/robolectric` keyed on the version catalog, check, security tools, security script, reports kept 7 days on failure. The project and the harness are in two sibling directories. Values from the `github` and `inputs` contexts reach scripts through `env`, never inside `run`.
- [ ] **Step 4: Run the tests.** All pass.
- [ ] **Step 5: Commit** "Add the shared Android workflow".

### Task 8: Tests that build

**Files:**
- Create: `tests/android/generate.sh`, `tests/android/combination.sh`, `tests/android/defects.sh`

**Interfaces:**
- `tests/android/generate.sh <combination> <directory> [min_sdk]`: renders from the working tree and commits the project. A combination is `base`, or features joined by `-` in the order `navigation-hilt-room`.
- `tests/android/combination.sh <combination> [min_sdk]`: generates, runs `scripts/check.sh full`, and checks the requirements below. Prints `ok` or `FAIL` lines with the requirement ID.
- `tests/android/defects.sh`: generates the three-feature project, installs the security tools, applies one defect at a time and restores the project with `git` after each.

- [ ] **Step 1: Write `combination.sh`** with these checks:

| ID | Check |
|---|---|
| 1.6 | `check.sh full` exits 0 and `app-release-unsigned.apk` exists |
| 2.1 | `ThemeTest` ran, 3 tests, none skipped or failed |
| 2.2, 2.3, 2.4 | the three tests of `NavigationTest`, when included |
| 2.5 | `SampleDaoTest`, when Room is included |
| 2.6 | `InjectionTest`, when Hilt and Room are included |
| 2.7 | no `androidTest` directory; every test above ran in `testDebugUnitTest` |
| 3.7 | `git status --porcelain` is empty after `full` |
| 3.8 | R8 ran: `app/build/outputs/mapping/release/mapping.txt` exists |

- [ ] **Step 2: Write `defects.sh`**. Each defect must be refused, and the output must name what is given here:

| ID | Defect | Refused by | Names |
|---|---|---|---|
| 3.1, 3.3 | badly spaced Kotlin file | `check.sh format <file>`, then `format`, repair it and change nothing else | |
| 3.4 | Kotlin file that does not parse | `check.sh format <file>` | the file |
| 3.5 | badly spaced Kotlin file | `check.sh fast` | the file |
| 3.5 | failing unit test | `check.sh fast` | the test |
| 3.6 | unused string (a lint warning) | `check.sh fast` | `UnusedResources` |
| 3.6 | library version older than the latest | nothing: `check.sh fast` passes | |
| 3.9 | `!!` on a nullable value | nothing: `check.sh full` passes | `warning:`, `UnsafeCallOnNullableType` |
| 4.5 | version catalog with other library versions | nothing: `./gradlew help` passes | |
| 5.4 | committed fake secret, assembled at run time | `android-security.sh` | gitleaks, the file, not the secret |
| 5.4 | `onReceivedSslError` that calls `proceed()` | `android-security.sh` | mobsfscan, the file |
| 5.4 | Kotlin code that a rule of `p/kotlin` refuses | `android-security.sh` | Semgrep, the file |
| 5.7 | release dependency whose vulnerable library is transitive | `android-security.sh` | OSV-Scanner, the transitive library |

- [ ] **Step 3: Run** `combination.sh` for the eight combinations, `hilt` with `min_sdk` 26 and `room` with 31, then `defects.sh`. A failure is a defect of an earlier task: fix it there, with its quick test.
- [ ] **Step 4: Commit** "Build every combination of the template and try its defects".

### Task 9: CI of this repository

**Files:**
- Create: `.github/workflows/ci.yml`
- Test: `tests/workflows.test.sh`

**Interfaces:**
- Consumes: `tests/android/*.sh`, the `artifact` input of Task 7.
- Produces: `tests/android/changed.sh <base> <head>`, which prints `true` when the difference touches `copier.yml`, `project/`, `ci/`, `.github/workflows/` or `tests/android/`, `false` otherwise.

- [ ] **Step 1: Write the failing tests**:

| Test | Asserts |
|---|---|
| `REQ_android_template_9_1_runs_the_tests_on_pull_requests` | trigger `pull_request` on `main`; the job `tests` installs Copier 9.19.3 and gitleaks and runs every `tests/*.test.sh` |
| `REQ_android_template_9_2_builds_the_eight_combinations` | the matrix has seven different combinations, and the archive given to the shared workflow is the eighth; `hilt` uses 26 and `room` 31 |
| `REQ_android_template_9_3_runs_the_shared_workflow_of_the_pull_request` | one job uses `./.github/workflows/android-ci.yml` with `artifact` |
| `REQ_android_template_9_4_builds_nothing_for_other_changes` | `changed.sh` in a temporary repository: `true` for each path above, `false` for `plugins/`, `templates/`, `docs/`, `README.md` and `dotfiles/`; every other job than `tests` and `changes` depends on it |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the workflow and the script.** Jobs `tests`, `changes`, `combinations`, `archive`, `shared-workflow`, `defects`. A test file that fails does not stop the following ones, and the job fails at the end.
- [ ] **Step 4: Check that the quick tests do not depend on macOS**: read each `tests/*.test.sh` and the scripts they run for `sed -i ''`, `stat -f`, `date -v`, `shasum` and `md5`, and correct what would fail on Ubuntu.
- [ ] **Step 5: Run the tests.** All pass. Commit "Test the harness and the template on pull requests".

### Task 10: Project creation script

**Files:**
- Create: `new-project.sh` (executable)
- Test: `tests/new-project.test.sh`

**Interfaces:**
- `./new-project.sh --name <name> --id <application id> [--with navigation,hilt,room] [--min-sdk <n>] [--repo <name>] [--local] <directory>`; for tests: `--template <source>` and `--template-ref <ref>`. Default source `https://github.com/OlivierGuillet/sdlc-harness.git`, latest tag.
- Consumes: `project/android/scripts/check.sh env`, `templates/android-setup.sh <directory>`.

- [ ] **Step 1: Write the failing tests**, with the real Copier on a temporary tagged repository, and a fake `gh` that logs its arguments and, on `repo create`, creates a bare repository as the remote:

| Test | Asserts |
|---|---|
| `REQ_android_template_8_1_creates_a_committed_project` | the answers match the arguments; `.harness`, `CLAUDE.md`, `.claude/settings.json` and `.githooks/pre-push` exist; one commit on `main`; `git status --porcelain` is empty; `core.hooksPath` is `.githooks` |
| `REQ_android_template_8_1_uses_the_latest_version` | tags `v1.0.0` and `v1.1.0`: `_commit` is `v1.1.0` |
| `REQ_android_template_8_2_creates_a_private_repository_and_pushes` | `gh repo create` has `--private` and the directory's name, or that of `--repo`; the remote `main` is the local commit |
| `REQ_android_template_8_3_stays_local` | `--local` works without `gh` on the `PATH` and creates no remote |
| `REQ_android_template_8_4_checks_everything_before_creating` | in turn: no `copier`, no `jq`, no `gh`, `gh` not signed in, no JDK, no git identity, an invalid application ID, an unknown feature, no `--name`: non-zero, a message that says what to do, no directory created, no call to `gh repo create` |
| `REQ_android_template_8_5_leaves_a_used_directory_alone` | a directory with one file: non-zero, same content; an empty directory is accepted |
| `REQ_android_template_8_6_keeps_the_project_when_github_fails` | `gh repo create` fails, then the push fails: non-zero, the commit is there, the output holds the command to run next |
| `REQ_android_template_8_7_never_waits` | with standard input on a pipe that stays open, the script ends; Copier, git and gh get `/dev/null` |

- [ ] **Step 2: Run them.** They fail.
- [ ] **Step 3: Write the script.** The application ID, the name and the minimum SDK are validated by a first rendering in a temporary directory, so that the rules live in `copier.yml` only.
- [ ] **Step 4: Run the tests.** All pass. Then run it for real with `--local` from a temporary tagged copy of this repository, and `scripts/check.sh fast` in the result.
- [ ] **Step 5: Commit** "Add the script that creates a project".

### Task 11: Documentation

**Files:**
- Modify: `README.md`, `docs/specs/android-template/design.md` (status), `docs/specs/quality-hooks/design.md` (status: merged in pull request 1 on 2026-12-29)
- Test: `tests/workflow-docs.test.sh`, `tests/layering.test.sh`

- [ ] **Step 1: Write the failing test** `docs_describe_the_android_template`: the README has the sections "Create an Android project", "The shared Android workflow" and "Release", names every option of `new-project.sh --help`, and gives `copier update`.
- [ ] **Step 2: Run it.** It fails.
- [ ] **Step 3: Write the sections.** "Release" gives, for the template, a new `vX.Y.Z` tag on `main` and, for the workflow, `git push origin main:v1`; it says that no other tag may exist and that `main` and `v1` are protected on GitHub. The section on the harness still says first that it works without any template.
- [ ] **Step 4: Run every quick test**, and the coverage check of the `harness-sdlc:ears-spec` skill for `android-template` over `tests/`: no uncovered ID.
- [ ] **Step 5: Commit** "Document the Android template and its release".

---

## After the last task

These steps need the owner's agreement one by one and are not dispatched to a subagent:

1. Whole-branch review, then a pull request. Its CI is the first run of Tasks 7 and 9 on GitHub.
2. After the merge: branch `v1`, tag `v1.0.0`, protection of `main` and `v1`.
3. Install `gh` and sign in. Create the pilot with `new-project.sh` and go through the Goals of the design. A pull request that carries the fake secret is closed and its branch deleted.
4. Fix what the pilot shows, release `v1.0.1`, run `copier update` in the pilot, record the CI minutes in the design.
5. The owner archives `android-generator-plugin`.
