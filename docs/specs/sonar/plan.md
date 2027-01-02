# Sonar Analysis: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A project created with `new-project.sh --sonar`, or connected later, shows its coverage and its quality measures in Sonar after each CI run, and nothing that Sonar does changes the result of this run.

**Architecture:** The template gains a question whose answer creates `sonar-project.properties`; this file switches everything else on. The check scripts measure the coverage. On iOS, the pre-push hook stores it in git references of the project. The shared workflows end with three steps that prepare the reports, install the command-line scanner and send the analysis. `connect-sonar.sh` creates the project in Sonar and its connection in GitHub from values kept in the keychain.

**Tech Stack:** bash 3.2, `jq`, `git`, `curl`, `gh`, Copier 9.19.3, SonarScanner CLI 8.5.0.16571, SonarQube Community Build 26.1 (the server of the owner) and 26.12, SonarQube Cloud, JaCoCo through the Android Gradle plugin 9.5.3, `xccov` and `xcresulttool` of Xcode 27.3, GitHub Actions.

**Spec:** `docs/specs/sonar/design.md` (IDs `REQ-sonar-<N>.<M>`). ADRs 0012 to 0014 in `docs/adr/`.

**Trial code:** `.superpowers/sdd/sonar/trial/` in this worktree (git-ignored): the Gradle script that gave a correct coverage (`quality.trial.kts`), and the iOS scripts that stored, read and sent one. They show what works. They are not written to the standard of this repository.

## Global Constraints

- Scripts run with bash 3.2: no associative array, no `mapfile`, no `${var,,}`, no `realpath`. No `timeout` on macOS; the scripts of `ci/` may use it on Linux. Every path may contain a space or an accent.
- Versions, exactly: SonarScanner CLI 8.5.0.16571. SHA-256 of `sonar-scanner-cli-8.5.0.16571-linux-x64.zip`: `62a200079f5ed38682e59ce5fb507f75b7a3c8dd672cfaf647be15a2406422cd`; of `sonar-scanner-cli-8.5.0.16571-macosx-aarch64.zip`: `b4470a59d7705ac6283caf50664afc45f58a3226eb3e5eef3a782c371e63bd57`. Both come from `https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/`.
- `sonar-project.properties` at the root of a project is the only sign that Sonar is chosen. Without it, every script, hook and workflow behaves as before this feature.
- Sonar never changes a result: what measures, stores or sends ends with a warning, never with a failed check, push or job.
- The token and the address of the server never appear in an output, a file of the Mac, a summary, an artifact or an argument of a command. On the Mac, `curl` receives them through its standard input (`--config -`), `gh secret set` too. A bash builtin such as `printf` may hold them.
- Names in GitHub: secrets `SONAR_TOKEN` and `SONAR_HOST_URL`, variables `SONAR_ORGANIZATION` and `SONAR_PROJECT_KEY`. The key is `<owner>_<repository>`.
- Names in the keychain: `harness-sonar-server-url`, `harness-sonar-server-token`, `harness-sonar-cloud-organization`, `harness-sonar-cloud-token`, all with the account `$USER`.
- References: `refs/harness/coverage/<YYYYMMDDTHHMMSSZ>-<tree>`, in UTC, kept 90 days.
- `plugins/` and `dotfiles/` do not change.
- The repository is public: no token, no private address, no organization name, no machine-specific path, and no string that looks like a secret, in any versioned file. Tests assemble fake secrets while they run.
- External commands never wait for an answer: non-interactive flags, standard input from `/dev/null` unless it carries a value.
- No git tag is created in this repository. Tests use temporary repositories, a stand-in for `security`, `gh` and `curl`, and contact neither Sonar nor GitHub. They never read the real keychain.
- Tests come first. A bash test function is named `REQ_sonar_<N>_<M>_<what>`. The quick tests (`tests/*.test.sh`) need no Xcode, no Gradle, no simulator and no network, and pass on macOS and Linux. Tests that need Copier call `need_copier`.
- Existing tests keep their assertions, except those that a task names.
- Work on this Mac touches no simulator other than `Harness tests`. Never use `pkill` or `killall`. Never write to `~/.gradle`, `~/.m2`, `~/Library/Android` or `~/.claude`. Android builds first source `.superpowers/sdd/sonar/build-env.sh`.
- Commit messages are plain imperative sentences in English, with no prefix. Commit on `feat/sonar` only; never push, merge or tag.

## Review Focus

Conditions the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. The scanner prints the address of the server in an error, whole, as a host name or inside a longer URL: none of these reaches the log or the summary (Task 5).
2. Two Macs or two branches push at the same time, or the remote already has the reference: the push of the branch goes on (Task 4).
3. A test suite is nested, is declared in an extension, or is a free function: the test is placed in the right file, or left out and counted (Task 3).
4. The project sets `sonar.coverage.exclusions`, `sonar.host.url` or `sonar.token` in its file, on several lines or with spaces around `=`: the first is kept and completed, the two others are ignored (Task 5).
5. The repository was renamed or transferred after its connection: the project key stays the one of the variable, and a new connection updates it (Task 8).

## File Structure

| File | Responsibility |
|---|---|
| `copier.yml` | The question `sonar`, and the file that an update creates once |
| `project/<platform>/{% if sonar … %}sonar-project.properties` | Settings that belong to the project |
| `project/<platform>/.github/workflows/ci.yml.jinja` | Hands the connection over when Sonar is chosen |
| `project/android/gradle/quality.gradle.kts`, `scripts/check.sh` | Coverage, detekt report, libraries |
| `project/ios/scripts/check.sh` | Writes `.build/coverage.json` |
| `project/ios/scripts/{% if sonar … %}store-coverage.sh` | Stores that file in the remote |
| `templates/githooks/pre-push` | Calls `store-coverage.sh` when it exists |
| `ci/install-sonar-scanner.sh` | Installs the scanner |
| `ci/stored-coverage.sh` | Turns the stored coverage into the reports of Sonar |
| `ci/sonar.sh` | Sends the analysis, and says what happened |
| `connect-sonar.sh` | Creates the project and the connection |
| `new-project.sh` | `--sonar` |
| `tests/sonar-*.test.sh` | New quick tests, one file per script above |

---

### Task 1: Choice in the template

**Files:**
- Modify: `copier.yml`
- Create: the two conditional `sonar-project.properties`
- Rename: `project/<platform>/.github/workflows/ci.yml` to `ci.yml.jinja`
- Test: `tests/template.test.sh`, `tests/template-update.test.sh`

**Interfaces:**
- Produces the question `sonar`: `server` or `none` for Android, `cloud` or `none` for iOS, default `none`.
- Produces `sonar-project.properties`, with a comment that says what belongs there and which settings the CI sets or ignores:
  - Android: `sonar.sources=app/src/main`, `sonar.tests=app/src/test`, `sonar.sourceEncoding=UTF-8`; iOS: `App`, `AppTests`, the same encoding.
- The job of `ci.yml`, when Sonar is chosen:

```yaml
    with:
      sonar-project-key: ${{ vars.SONAR_PROJECT_KEY }}
      sonar-organization: ${{ vars.SONAR_ORGANIZATION }} # iOS only
    secrets:
      SONAR_TOKEN: ${{ secrets.SONAR_TOKEN }}
      SONAR_HOST_URL: ${{ secrets.SONAR_HOST_URL }} # Android only
```

- [ ] **Step 1: Write the failing tests**
  - `REQ_sonar_1_1_offers_the_destination_of_the_platform`: each platform accepts its two values and refuses the one of the other.
  - `REQ_sonar_1_2_keeps_sonar_off_by_default`.
  - `REQ_sonar_1_3_changes_nothing_without_sonar`: for both platforms, a project rendered with `sonar=none` equals one rendered from the template at `v1.1.1`, except `.copier-answers.yml` and the files that later tasks change on purpose, which the test lists.
  - `REQ_sonar_1_4_names_no_server_and_no_organization`: no value after `sonar.host.url`, `sonar.organization`, `sonar.token`, nor `sonar.projectKey`.
  - `REQ_sonar_1_5_leaves_the_settings_to_the_project`: an update keeps an edited `sonar-project.properties`.
  - `REQ_sonar_4_6_separates_tests_from_sources`: the two directories exist in the generated project, and no generated directory is among them.
  - `REQ_sonar_8_1_an_update_keeps_sonar_off`: a project of `v1.1.1` updated with `--defaults` has no such file and `sonar: none` in its answers; updated with `--data sonar=<choice>` it has the file and the new `ci.yml`; then with `--data sonar=none` it has lost both changes.
- [ ] **Step 2: Run both test files.** Expected: the new tests fail, the others pass.
- [ ] **Step 3: Add the question and the files.** `_skip_if_exists` holds `sonar-project.properties`: an update creates it once and never changes it. In `ci.yml.jinja`, the expressions of GitHub are in `{% raw %}`. The comment at the top of `ci.yml` does not change without Sonar.
- [ ] **Step 4: Classify the new files** in the lists of `tests/template-update.test.sh`, and add the question to the tests that count them (`REQ_android_template_1_1…`, the iOS one).
- [ ] **Step 5: Run both test files and `tests/workflows.test.sh`.** Expected: all pass.
- [ ] **Step 6: Commit** "Ask where to send the Sonar analysis".

### Task 2: Coverage on Android

**Files:**
- Modify: `project/android/gradle/quality.gradle.kts`, `project/android/scripts/check.sh`
- Test: `tests/check-script.test.sh`

**Interfaces:**
- Consumes `sonar-project.properties` (Task 1).
- Produces the Gradle property `harnessCoverage`. With it: `enableUnitTestCoverage` on the debug build type of each module, and for its tests `isIncludeNoLocationClasses = true` and `excludes = listOf("jdk.internal.*")`, inside `plugins.withId("jacoco")`.
- Produces the Gradle task `sonarLibraries` of each module, which writes `build/sonar/libraries.txt`: the libraries that detekt receives, one per line, and an empty file when there is none. Same source as `detektArguments.libraries`.
- detekt always writes `build/reports/detekt/detekt.xml` (`--report checkstyle:<path>`), with `--base-path` at the root of the project.
- `scripts/check.sh full` passes `-PharnessCoverage` to each of its Gradle calls when the project has `sonar-project.properties`. `fast` never does.
- Produces `scripts/check.sh coverage`: runs `createDebugUnitTestCoverageReport sonarLibraries` with the property. The reports are `*/build/reports/coverage/test/debug/report.xml`.

- [ ] **Step 1: Write the failing tests**, with the stand-in for Gradle of this file:
  - `REQ_sonar_4_1_full_measures_the_coverage`, `REQ_sonar_1_3_full_measures_nothing_without_sonar`, `REQ_sonar_4_1_fast_never_measures`.
  - `REQ_sonar_4_1_coverage_writes_the_reports`: the exact Gradle arguments; an argument after `coverage` is refused with status 2, as for the other commands.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement both files.** The usage text names `coverage`.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Verify on a generated project** with the three features and `sonar=server`: `check.sh full`, then `check.sh coverage`. The report holds covered and uncovered lines of `MainActivity.kt` and `Theme.kt`; `coverage` runs no test again (`testDebugUnitTest UP-TO-DATE`); `libraries.txt` lists existing files; a planted detekt finding has the path `app/src/main/…`. Put the output in the report.
- [ ] **Step 6: Commit** "Measure the coverage of Android projects".

### Task 3: Coverage on iOS

**Files:**
- Modify: `project/ios/scripts/check.sh`
- Test: `tests/check-script-ios.test.sh`

**Interfaces:**
- Produces `.build/coverage.json`, written by `fast` and `full` after the tests have passed, when the project has `sonar-project.properties`. The previous one is deleted before the tests.

```json
{"version": 1,
 "files": {"App/MainApp.swift": {"blob": "<git blob>", "lines": "8:1,9:0"}},
 "tests": [{"file": "AppTests/ItemStoreTests.swift", "blob": "<git blob>", "name": "…", "result": "Passed", "ms": 41}],
 "unplaced": 0}
```

- `lines` holds the executable lines only, `1` when at least one execution was counted. `blob` comes from `git hash-object` on the file of the disk. Only the files that `git ls-files --cached --others --exclude-standard` lists are in it.
- `tests` holds the test cases of `xcrun xcresulttool get test-results tests`; `result` is `Passed`, `Failed`, `Skipped` or `Expected Failure`. `unplaced` counts the tests whose file was not found.

- [ ] **Step 1: Write the failing tests**, with the stand-ins of this file for `xcodebuild` and `xcrun`:
  - `REQ_sonar_5_1_measures_the_coverage_of_the_tests`: `-enableCodeCoverage YES` is passed, and the file has the form above.
  - `REQ_sonar_1_3_measures_nothing_without_sonar`: no option, no call of `xccov`, no file.
  - `REQ_sonar_5_2_a_failed_measure_only_warns`: `xccov` fails, or prints something else than JSON: status 0, one warning with the reason, no file.
  - `REQ_sonar_5_3_holds_no_path_of_the_mac_and_no_code`: the checkout is in a directory with a space, reached through a symbolic link, as `/tmp` is on macOS; no value starts with `/`, and the file holds neither the directory, nor the account, nor the host name.
  - `REQ_sonar_4_3_places_each_test_in_its_file`: a suite declared with `struct`, `final class` or `actor`, a nested one, one in an `extension`, a free function, and two files that hold the same name, which is counted as unplaced.
  - `REQ_sonar_5_1_leaves_no_coverage_of_an_earlier_run`: failed tests leave no file.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement.** The measure runs while the script still holds its lock: another run would replace the result bundle.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Verify on a generated project** with both features and `sonar=cloud`: time of `fast` with and without the file, and the content of `coverage.json`.
- [ ] **Step 6: Commit** "Measure the coverage of iOS projects".

### Task 4: Storage of the coverage

**Files:**
- Create: the conditional `project/ios/scripts/store-coverage.sh`
- Modify: `templates/githooks/pre-push`
- Test: `tests/sonar-store.test.sh` (new), `tests/pre-push.test.sh`

**Interfaces:**
- Consumes `.build/coverage.json` (Task 3).
- Produces `scripts/store-coverage.sh [remote]`. With a remote, a name or an address, it stores the last measure. Without one, it first runs `scripts/check.sh fast`, then stores to `origin`. Status 0 when it is stored, 1 otherwise, with one line `store-coverage.sh: <reason>`.
- The reference points to a commit without parent, whose tree holds `coverage.json` alone. Author and committer are `harness <harness@localhost>`, the message is `Coverage`, and it is never signed.
- The hook calls it after `check.sh fast` has passed, with the remote of the push and the git environment of the push, and ignores its status after its message: `pre-push: the coverage was not stored, the push goes on`.

- [ ] **Step 1: Write the failing tests**, on local repositories:
  - `REQ_sonar_5_1_stores_the_coverage_before_the_branch`: an `update` hook of the remote records the order.
  - `REQ_sonar_5_2_an_unreachable_remote_lets_the_push_go_on`, and the same when the reference is refused, when there is no measure, and when the command takes more than 30 seconds (the limit is a variable for the test).
  - `REQ_sonar_5_3_names_no_person`: identity and time zone of the commit.
  - `REQ_sonar_5_4_creates_no_branch_and_no_tag`, and no second check: `check.sh` is called once.
  - `REQ_sonar_5_7_deletes_the_old_coverages`: references of 89 and 91 days, one with an unreadable name, which stays.
  - `REQ_sonar_5_1_keeps_the_git_configuration_of_the_push`: a `-c` setting of the outer push is seen by the inner one.
  - `REQ_sonar_1_3_stores_nothing_without_the_script`.
  - `REQ_sonar_5_6_stores_by_hand`: without an argument, it checks first, and stores nothing when the check fails.
- [ ] **Step 2: Run both files.** Expected: these fail.
- [ ] **Step 3: Implement.** One `git ls-remote`, then one `git push` with the new reference and the deletions. `GIT_TERMINAL_PROMPT=0`, and ssh in batch mode. macOS has no `timeout`: the script ends its own child.
- [ ] **Step 4: Run both files.** Expected: all pass.
- [ ] **Step 5: Commit** "Store the coverage of iOS projects before a push".

### Task 5: Scanner and analysis

**Files:**
- Create: `ci/install-sonar-scanner.sh`, `ci/sonar.sh`
- Test: `tests/sonar-analysis.test.sh` (new)

**Interfaces:**
- `ci/install-sonar-scanner.sh <directory>`: puts `sonar-scanner` in `<directory>/bin`, as `ci/install-security-tools.sh` does for its tools.
- `ci/sonar.sh <android|ios> <project> <reports>`, where `<reports>` is the directory that the step before filled. Always status 0. It writes `result=sent`, `skipped` or `failed` to `GITHUB_OUTPUT`, and its text to `GITHUB_STEP_SUMMARY`.
- It reads from the environment: `SONAR_TOKEN`, `SONAR_HOST_URL` (Android), `SONAR_ORGANIZATION` (iOS), `SONAR_PROJECT_KEY`, `SONAR_PREPARED` (outcome of the step before), `SONAR_TEST_ADDRESS` (replaces the address on both platforms), and for a pull request `SONAR_PULL_REQUEST`, `SONAR_PULL_REQUEST_BRANCH`, `SONAR_PULL_REQUEST_BASE`, `SONAR_REVISION`.
- Settings that it adds:

| Setting | Android | iOS |
|---|---|---|
| `sonar.coverage.jacoco.xmlReportPaths` | every `*/build/reports/coverage/test/debug/report.xml` | |
| `sonar.junit.reportPaths` | every `*/build/test-results/testDebugUnitTest` | |
| `sonar.kotlin.detekt.reportPaths` | every `*/build/reports/detekt/detekt.xml` | |
| `sonar.java.libraries` | the union of every `*/build/sonar/libraries.txt` | |
| `sonar.coverageReportPaths` | | `<reports>/coverage.xml` |
| `sonar.testExecutionReportPaths` | | `<reports>/tests.xml`, not for a pull request |
| `sonar.coverage.exclusions` | of the project | of the project, then each line of `<reports>/missing.txt` |
| `sonar.pullrequest.key`, `.branch`, `.base`, `sonar.scm.revision` | | for a pull request |
| `sonar.projectKey`, `sonar.qualitygate.wait=false` | yes | yes |
| `sonar.organization` | | yes |

- [ ] **Step 1: Write the failing tests**, with a stand-in `sonar-scanner` that records its arguments, its settings file and its environment:
  - `REQ_sonar_4_1_sends_the_coverage`, `REQ_sonar_4_3_sends_the_tests`, `REQ_sonar_4_5_sends_the_findings_of_detekt`, `REQ_sonar_4_4_sends_the_libraries`: the table above, with one and with two modules.
  - `REQ_sonar_4_2_describes_the_pull_request`.
  - `REQ_sonar_3_1_ignores_the_gate`, `REQ_sonar_3_5_never_waits_for_the_gate`: also when the project asks for it.
  - `REQ_sonar_3_2_a_failed_analysis_only_warns`; for Android, a failed preparation or a missing report or list sends nothing, and the summary says which.
  - `REQ_sonar_3_3_stops_after_ten_minutes`: the limit is a variable for the test; the child of the scanner is stopped too.
  - `REQ_sonar_3_4_skips_without_a_connection`: each missing value in turn.
  - `REQ_sonar_2_5_says_where_the_analysis_is`: the link `https://sonarcloud.io/dashboard?id=<key>` with `&pullRequest=<n>` or `&branch=main`; for Android, no address.
  - `REQ_sonar_7_2_never_shows_the_server_or_the_token`: an error that holds the address, its host and port, the host alone, the address with a path, and the token. None is in the log, the summary or the outputs. A 401 gives the command `connect-sonar.sh`.
  - `REQ_sonar_7_1_gives_the_token_through_the_environment`: in neither the arguments nor the settings file.
  - `REQ_sonar_1_5_ignores_what_would_move_the_analysis`: the cases of the fourth point of the review focus.
  - `REQ_sonar_7_3_installs_an_exact_version`: a wrong checksum installs nothing.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement.** The settings go to a temporary file given with `-Dproject.settings`; `sonar.projectBaseDir` is the project. The names of files in `missing.txt` are escaped for the patterns of Sonar. Only the lines `WARN` and `ERROR` of the scanner are shown.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Install the real scanner** on this Mac in a temporary directory, and run `ci/sonar.sh android` against `http://127.0.0.1:1` on any directory: `failed`, status 0, no address shown.
- [ ] **Step 6: Commit** "Send the analysis of a project to Sonar".

### Task 6: Use of the stored coverage

**Files:**
- Create: `ci/stored-coverage.sh`
- Test: `tests/sonar-stored-coverage.test.sh` (new)

**Interfaces:**
- Consumes the references of Task 4 and the form of Task 3.
- `ci/stored-coverage.sh <project> <reports>`, with `GH_TOKEN` and `GITHUB_REPOSITORY` when the references have to be fetched. Without `GH_TOKEN`, it reads the references that the repository already has. It writes `coverage.xml` and `tests.xml` in the generic formats of Sonar, and `missing.txt`, one path per line: the Swift files under `sonar.sources` for which no stored coverage fits, without those that the `sonar.coverage.exclusions` of the project match. Status 0 even without any coverage; 1 when the references cannot be fetched, after writing the three files all the same.

- [ ] **Step 1: Write the failing tests:**
  - `REQ_sonar_5_5_uses_the_coverage_of_an_identical_file`, `…_ignores_a_changed_file`, `…_prefers_the_same_commit` (an older coverage that matches every file wins over a newer one that matches fewer), `…_completes_with_another_one`, `…_follows_a_file_that_moved_only_with_its_path` (same blob under another path is not used).
  - `REQ_sonar_5_6_lists_the_files_without_coverage`.
  - `REQ_sonar_4_3_gives_the_tests_of_the_best_coverage`: a changed test file is left out; `Failed` and `Skipped` have their element; a name with `<`, `"` and `&` stays valid XML, which the test parses.
  - `REQ_sonar_5_5_survives_an_unreadable_coverage`: bad JSON, another version, a reference without the file.
  - `REQ_sonar_7_1_writes_no_token_in_the_git_configuration`.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement.** Read all the reports in one call of `jq`: three months can hold hundreds.
- [ ] **Step 4: Run the tests**, then time the script with 500 references: less than 30 seconds.
- [ ] **Step 5: Commit** "Read the stored coverage in the CI".

### Task 7: Shared workflows

**Files:**
- Modify: `.github/workflows/android-ci.yml`, `.github/workflows/ios-quality.yml`
- Test: `tests/workflows.test.sh`

**Interfaces:**
- Consumes `check.sh coverage` (Task 2) and the scripts of Tasks 5 and 6.
- Inputs, all optional: `sonar-project-key`, `sonar-organization` (iOS), `sonar-address`, described as reserved to the CI of this repository. Secrets, all optional: `SONAR_TOKEN`, `SONAR_HOST_URL` (Android).
- Output `sonar`: `sent`, `skipped`, `failed`, or empty when no analysis was due.
- Three steps after all the others: "Prepare the analysis" (5 minutes), "Install the Sonar scanner" (3), "Send the analysis" (11), each with `continue-on-error: true`. The limit of the job goes from 30 to 50 minutes for Android, from 15 to 35 for iOS.
- Condition of the three: every previous step has passed, `project/sonar-project.properties` exists, and for Android a push to `main` or `sonar-address`. The last step runs also when one of the two others failed.

- [ ] **Step 1: Write the failing tests:**
  - `REQ_sonar_2_1_analyses_main_after_the_checks`, `REQ_sonar_2_2_analyses_the_pull_requests_of_ios`, `REQ_sonar_2_3_analyses_no_pull_request_of_android`, `REQ_sonar_2_4_analyses_nothing_after_a_failed_check`: the conditions and the order of the steps.
  - `REQ_sonar_3_2_cannot_fail_the_job`: `continue-on-error`, and limits whose sum is lower than what the job gained.
  - `REQ_sonar_7_1_gives_the_token_to_one_step`, `REQ_sonar_7_4_declares_every_secret_optional`, `REQ_sonar_7_5_reads_the_contents_only`.
  - `REQ_sonar_7_2_keeps_no_report_of_sonar`: no new artifact.
  - `REQ_sonar_8_3_refuses_the_test_address_without_an_artifact`.
- [ ] **Step 2: Change the existing tests that this feature contradicts**, and only these: `expect_no_secret_and_read_access` accepts the secrets above in the last step and refuses any other; the two limits of the jobs; the tests that list the steps. Each keeps its name.
- [ ] **Step 3: Run the tests.** Expected: the new ones fail.
- [ ] **Step 4: Implement.** No expression inside a `run`: values go through `env`. With `sonar-address`, the token is the word `none` when no secret is given.
- [ ] **Step 5: Run the tests.** Expected: all pass.
- [ ] **Step 6: Commit** "Add the Sonar analysis to the shared workflows".

### Task 8: Connection script

**Files:**
- Create: `connect-sonar.sh`
- Test: `tests/sonar-connect.test.sh` (new)

**Interfaces:**
- `./connect-sonar.sh <directory>` connects, or connects again, a project. `./connect-sonar.sh --check <android|ios>` checks the keychain and the access to Sonar only. `--help`.
- The platform of a project comes from `.copier-answers.yml`; its GitHub repository from `gh repo view --json nameWithOwner` run in it.
- Calls, each tried on 2027-01-01. On the server: `GET api/users/current` (401 for a wrong token; `.permissions.global` must hold `admin`), `GET api/components/show?component=<key>` (404 when absent), `POST api/projects/create` (`project`, `name`, `visibility=private`, `mainBranch=main`), `POST api/new_code_periods/set` (`project`, `branch=main`, `type=NUMBER_OF_DAYS`, `value=30`), `POST api/qualityprofiles/add_project` (`language=kotlin`, `project`, `qualityProfile=Sonar way comprehensive`; 404 when the profile is absent), `POST api/user_tokens/generate` (`type=PROJECT_ANALYSIS_TOKEN`, `projectKey`, `name=harness-<key>-<UTC date and time>`), `GET api/user_tokens/search`, `POST api/user_tokens/revoke` (`name`).
- On Cloud, `https://sonarcloud.io/api`: `GET authentication/validate` (`.valid`), `GET organizations/search?organizations=<organization>` (`.organizations[0].actions.provision`), `GET components/show`, `POST projects/create` (`organization`, `project`, `name`, `visibility=private`, `newCodeDefinitionType=days`, `newCodeDefinitionValue=30`), `POST project_branches/rename` (`project`, `name=main`), needed since a new project has `master`.
- The profile, the new code period and the branch name are set as long as `components/show` gives no `.component.analysisDate`, which means that Sonar has never analysed the project: afterwards they belong to the owner.
- `SONAR_CLOUD_ADDRESS` replaces the address of Cloud in tests. `http://` is accepted for `127.0.0.1` and `localhost` only.

- [ ] **Step 1: Write the failing tests**, with stand-ins for `security`, `gh` and `curl` that record their arguments and their standard input:
  - `REQ_sonar_6_2_creates_the_project_and_its_connection` and `…_replaces_an_existing_connection`, on both platforms: the exact calls, secrets and variables.
  - `REQ_sonar_6_3_reads_the_keychain`.
  - `REQ_sonar_6_4_says_how_to_store_a_missing_value`: each of the four; the printed command ends with `-w`, and nothing was created.
  - `REQ_sonar_6_5_stops_when_sonar_refuses`: wrong token, missing right, unknown organization, unreachable server, `http://` address.
  - `REQ_sonar_6_6_never_shows_a_value`: output, arguments of every command, and files of the temporary and project directories, in every case above, with `bash -x` refused by the script or harmless.
  - `REQ_sonar_6_2_revokes_the_previous_token_last`: a failure of `gh` leaves the previous token valid and names the command to run again; tokens of other projects stay.
  - `REQ_sonar_6_2_refuses_a_project_without_sonar`: names `copier update --data sonar=<choice>`.
  - `REQ_sonar_6_2_warns_about_an_old_hook`: an iOS project whose `.githooks/pre-push` does not call `store-coverage.sh`.
  - `REQ_sonar_6_2_goes_on_without_the_profile`: a server of version 26.1 has only "Sonar way". One line says to choose "Sonar way comprehensive" for this project after an update of the server.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement.** Messages follow those of `new-project.sh`: one line, the cause, then the command.
- [ ] **Step 4: Run the tests.** Expected: all pass.
- [ ] **Step 5: Commit** "Connect a project to Sonar".

### Task 9: Project creation script

**Files:**
- Modify: `new-project.sh`
- Test: `tests/new-project.test.sh`

**Interfaces:**
- Consumes `connect-sonar.sh` (Task 8) and the question of Task 1.
- `--sonar`, without a value: `server` for Android, `cloud` for iOS. Without it, `sonar=none` is given to Copier. With `--local`, refused with status 2.

- [ ] **Step 1: Write the failing tests:**
  - `REQ_sonar_6_1_connects_the_project_before_the_push`: order of the calls, both platforms.
  - `REQ_sonar_6_4_checks_sonar_before_creating`: a failed `--check` leaves no directory and no repository.
  - `REQ_sonar_6_1_resumes_after_a_failed_connection`: the printed commands hold `connect-sonar.sh <directory>` between the creation of the repository and the push, and can be run as they are.
  - `REQ_sonar_6_7_refuses_sonar_with_local`.
  - `REQ_sonar_1_2_creates_a_project_without_sonar`.
- [ ] **Step 2: Run the tests.** Expected: these fail.
- [ ] **Step 3: Implement**, with one more step in `stop`.
- [ ] **Step 4: Run the tests.** Expected: all pass, the existing ones unchanged.
- [ ] **Step 5: Commit** "Let new-project.sh connect a project to Sonar".

### Task 10: CI of this repository

**Files:**
- Modify: `tests/android/generate.sh`, `tests/android/combination.sh`, `tests/ios/generate.sh`, `tests/ios/combination.sh`, `.github/workflows/ci.yml`, `tests/changed.sh`
- Test: `tests/workflows.test.sh`

**Interfaces:**
- The environment variable `SONAR`, `server` or `cloud`, gives the answer to the question in both `generate.sh`. Empty means `none`.
- `combination.sh` with `SONAR` runs `scripts/check.sh full`, then for Android `scripts/check.sh coverage`, and adds the cases below.

- [ ] **Step 1: Write the failing tests and cases:**
  - In the combinations: `REQ_sonar_8_2_reports_covered_and_uncovered_lines`, which reads the report and requires at least one of each in a file of the application; `REQ_sonar_4_7_leaves_the_release_build_without_coverage`: no `jacoco` in the `.dex` files of the APK, no `__llvm_prf` section in the release binary of iOS; `REQ_sonar_4_3_places_every_test`: `unplaced` is 0.
  - In `tests/workflows.test.sh`: `REQ_sonar_8_2_builds_projects_with_sonar`, `REQ_sonar_8_3_checks_a_sonar_that_does_not_answer`, and `tests/changed.sh` says both platforms for `ci/sonar.sh`, and iOS only for `ci/stored-coverage.sh`.
- [ ] **Step 2: Implement.** `navigation-room` for Android and `navigation-swiftdata` for iOS are built with Sonar. The two archives of the shared workflows are generated with Sonar; their jobs get `sonar-address: http://127.0.0.1:1` and a key, and "Result" requires the output `sonar` to be `failed` in each that ran.
- [ ] **Step 3: Run `tests/workflows.test.sh`**, then `SONAR=server tests/android/combination.sh navigation-room`, `SONAR=cloud tests/ios/combination.sh navigation-swiftdata`, and one combination of each platform without `SONAR`. Expected: all pass.
- [ ] **Step 4: Commit** "Check projects with Sonar in the CI".

### Task 11: Documentation

**Files:**
- Modify: `README.md`, `project/android/README.md.jinja`, `project/ios/README.md.jinja`, `docs/specs/android-template/design.md`, `docs/specs/ios-template/design.md`
- Test: `tests/workflow-docs.test.sh`

- [ ] **Step 1: Write the failing test** `docs_describe_sonar`: the README has a section "Sonar" that names `connect-sonar.sh`, `--sonar`, the four keychain entries with their command, `copier update --data sonar=`, `store-coverage.sh`, `sonar-project.properties`, and what each platform shows and when.
- [ ] **Step 2: Write the section.** It also says: what to prepare once (administrator token of the server, reachable from GitHub with a trusted certificate; organization, token and default Swift profile on Cloud); that the gate of Cloud can be red without blocking; that the Cloud token opens the whole organization, lasts one year at most, and how to replace it; the 50,000 lines; how to connect a project that exists; how to turn Sonar off; how to raise the version of the scanner.
- [ ] **Step 3: The README of a project** gets a short section, only when Sonar is chosen: where the results are, what the exclusions do, and for iOS the command `scripts/store-coverage.sh` for a commit that no Mac has tested.
- [ ] **Step 4: Correct the two earlier designs** where they say that no secret is used or that Sonar comes later, without changing a criterion.
- [ ] **Step 5: Run every quick test.** Expected: all pass. Run the coverage command of the skill `ears-spec` for `sonar`: no criterion without a test.
- [ ] **Step 6: Commit** "Document the Sonar analysis".

---

## After the tasks

Whole-branch review, then, each on the word of the owner: push and pull request; move `v1`; tag `v1.2.0`; the two pilots, as "Release and pilot" of the design says. The Android pilot needs the SonarQube server of the owner and its four keychain entries.
