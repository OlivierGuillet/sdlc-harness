#!/usr/bin/env bash
# Tests for the GitHub workflows: the one that generated projects share, and the rules that all follow.
. "$(dirname "$0")/lib.sh"
SHARED="$REPO/.github/workflows/android-ci.yml"

# In the filters below: the steps of the shared workflow, and those that use an action or run a text.
STEPS='def steps: [.jobs[].steps[]];
  def using($action): steps | map(select((.uses // "") | startswith($action + "@")));
  def running($text): steps | map(select((.run // "") | contains($text)));'

expect_steps() { expect_yaml "$SHARED" "$STEPS $1" "$2"; } # expect_steps <jq filter> <expected compact JSON>

# run_steps <jq filter> <workspace>: runs the scripts of the steps that the filter gives, one after the
# other, as the runner does: with bash -e, in the working directory of the step
run_steps() {
  local step directory
  yaml "$SHARED" "$STEPS $1 | .[]" > "$TMP_ROOT/steps" && [ -s "$TMP_ROOT/steps" ] || fail "no step for: $1"
  while IFS= read -r step; do
    printf '%s\n' "$step" | jq -r .run > "$TMP_ROOT/step.sh"
    directory="$2/$(printf '%s\n' "$step" | jq -r '.["working-directory"] // "."')"
    (cd "$directory" && exec bash -e "$TMP_ROOT/step.sh" </dev/null) || return
  done < "$TMP_ROOT/steps"
}

workflows() { # prints the path of every workflow of this repository and of the template
  find "$REPO/.github/workflows" "$REPO/project/android/.github/workflows" -type f
}

REQ_android_template_5_2_runs_the_full_check_on_linux() {
  local workspace; workspace="$(new_project)"
  expect_yaml "$SHARED" '[.jobs[] | [.["runs-on"], .["timeout-minutes"]]]' '[["ubuntu-24.04",30]]'
  fake_check "$workspace/project"
  export CHECK_LOG="$workspace/check.log"
  run_steps 'running("scripts/check.sh")' "$workspace" || fail "the check failed"
  [ "$(cat "$CHECK_LOG")" = "full||$workspace/project" ] || fail "calls: $(cat "$CHECK_LOG")"
  # The project decides whether a problem fails the check.
  if CHECK_EXIT=3 run_steps 'running("scripts/check.sh")' "$workspace"; then fail "a failed check is hidden"; fi
}

REQ_android_template_5_2_prepares_the_tools_of_the_check() {
  expect_steps 'using("actions/setup-java")[].with' '{"distribution":"temurin","java-version":"21"}'
  expect_steps 'using("gradle/actions/setup-gradle")[].with' '{"cache-provider":"basic"}'
  expect_steps 'using("actions/cache")[].with.path' '"~/.m2/repository/org/robolectric"'
  expect_steps "using(\"actions/cache\")[].with.key | contains(\"hashFiles('project/gradle/libs.versions.toml')\")" true
}

REQ_android_template_5_2_checks_the_calling_project_or_the_one_of_an_artifact() {
  expect_yaml "$SHARED" '.["true"] | keys' '["workflow_call"]'
  expect_yaml "$SHARED" '.["true"].workflow_call | [keys, (.inputs | map_values([.type, .required]))]' \
    '[["inputs"],{"artifact":["string",false]}]'
  # The security checks read the full history.
  expect_steps 'using("actions/checkout")[0] | [.if, .with.path, .with["fetch-depth"], .with.repository, .with.ref]' \
    '["${{ !inputs.artifact }}","project",0,null,null]'
  expect_steps 'using("actions/download-artifact")[] | [.if, .with.name, .with.path]' \
    '["${{ inputs.artifact }}","${{ inputs.artifact }}","${{ runner.temp }}/artifact"]'
  expect_steps 'running("project.tar") | map(.if)' '["${{ inputs.artifact }}"]'
}

REQ_android_template_5_2_unpacks_the_project_of_an_artifact() {
  isolate_git
  local workspace origin; workspace="$(new_project)"; origin="$(new_project)"
  export RUNNER_TEMP="$TMP_ROOT/runner temp"
  git_repo "$origin"
  fake_check "$origin"
  commit_all "$origin" "Add the check"
  mkdir -p "$RUNNER_TEMP/artifact"
  tar -cf "$RUNNER_TEMP/artifact/project.tar" -C "$origin" .
  run_steps 'running("project.tar")' "$workspace" || fail "the step failed"
  [ -x "$workspace/project/scripts/check.sh" ] || fail "the check script is not executable"
  [ "$(git -C "$workspace/project" log --format=%s)" = "Add the check
init" ] || fail "git cannot read the history"
  [ -z "$(git -C "$workspace/project" status --porcelain)" ] || fail "the project has changed"
}

REQ_android_template_5_2_keys_the_gradle_cache_on_the_version_catalog() {
  # The basic cache of setup-gradle looks for gradle/*.versions.toml from the root of the workspace. Without
  # the catalog in its key, the cache would keep the libraries of its first run and never those of an update.
  local workspace; workspace="$(new_project)"
  mkdir -p "$workspace/project/gradle"
  echo catalog > "$workspace/project/gradle/libs.versions.toml"
  run_steps 'running("project/gradle")' "$workspace" || fail "the step failed"
  [ "$(cat "$workspace/gradle/libs.versions.toml")" = catalog ] || fail "setup-gradle cannot find the catalog"
  # The key is computed when setup-gradle starts.
  expect_steps '[steps[] | (.run // .uses) | select(startswith("ln ") or startswith("gradle/actions/setup-gradle@"))
    | split(" ")[0] | split("@")[0]]' '["ln","gradle/actions/setup-gradle"]'
}

REQ_android_template_5_3_runs_the_security_script_of_the_same_commit() {
  local workspace script; workspace="$(new_project)"
  expect_steps 'using("actions/checkout") | length' 2
  expect_steps 'using("actions/checkout")[1] | [.if, .with.repository, .with.ref, .with.path]' \
    '[null,"${{ job.workflow_repository }}","${{ job.workflow_sha }}","harness"]'

  export RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path" CALLS="$workspace/calls"
  mkdir -p "$workspace/project" "$workspace/harness/ci" "$RUNNER_TEMP"
  for script in install-security-tools android-security; do
    [ -x "$REPO/ci/$script.sh" ] || fail "this repository has no ci/$script.sh"
    # shellcheck disable=SC2016
    printf '#!/usr/bin/env bash\necho "%s|$#|$1" >> "$CALLS"\n' "$script" > "$workspace/harness/ci/$script.sh"
    chmod +x "$workspace/harness/ci/$script.sh"
  done
  run_steps 'running("harness/ci/")' "$workspace" || fail "a step failed"
  [ "$(cat "$CALLS")" = "install-security-tools|1|$RUNNER_TEMP/security-tools
android-security|1|project" ] || fail "calls: $(cat "$CALLS")"
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "path: $(cat "$GITHUB_PATH")"
}

REQ_android_template_5_5_checks_security_after_a_failed_check() {
  expect_steps 'running("install-security-tools.sh")[].if' '"${{ !cancelled() }}"'
  expect_steps 'running("android-security.sh")[].if' '"${{ !cancelled() }}"'
  # A failed step still fails the run.
  expect_steps '[.jobs[], steps[] | select(has("continue-on-error"))]' '[]'
}

REQ_android_template_5_5_uses_the_installed_tools_when_one_cannot_be_installed() {
  local workspace; workspace="$(new_project)"
  export RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path"
  mkdir -p "$workspace/harness/ci" "$RUNNER_TEMP"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$workspace/harness/ci/install-security-tools.sh"
  chmod +x "$workspace/harness/ci/install-security-tools.sh"
  if run_steps 'running("install-security-tools.sh")' "$workspace"; then fail "the failure is hidden"; fi
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "the tools are not on the path"
}

REQ_android_template_5_6_keeps_only_the_reports_of_the_check() {
  expect_steps 'using("actions/upload-artifact")[] | [.if, .with["retention-days"], .with["if-no-files-found"]]' \
    '["${{ failure() }}",7,"ignore"]'
  expect_steps 'using("actions/upload-artifact")[].with.path | split("\n") | map(select(. != ""))' \
    '["project/**/build/reports/lint-results-*","project/**/build/reports/tests/"]'
}

REQ_android_template_5_9_pins_every_action() {
  local file references reference count=0
  while IFS= read -r file; do
    references="$(yaml "$file" -r '.jobs[] | .uses, .steps[]?.uses | values')" || fail "cannot read $(basename "$file")"
    while IFS= read -r reference; do
      [ -n "$reference" ] || continue
      count=$((count + 1))
      case "$reference" in ./*) continue ;; esac
      printf '%s\n' "$reference" | grep -qE '^[^@]+@[0-9a-f]{40}$' || fail "$(basename "$file") uses $reference"
    done <<< "$references"
  done < <(find "$REPO/.github/workflows" -type f)
  [ "$count" -gt 0 ] || fail "no action found"
}

REQ_android_template_5_10_needs_no_secret_and_reads_only() {
  expect_yaml "$SHARED" .permissions '{"contents":"read"}'
  expect_yaml "$SHARED" '[.jobs[] | .permissions | values]' '[]'
  if grep -nE 'secrets\b' "$SHARED"; then fail "the workflow uses a secret"; fi
  expect_steps 'using("actions/checkout") | map(.with["persist-credentials"])' '[false,false]'
}

REQ_android_template_5_10_runs_no_text_of_the_caller() {
  # An expression inside a script would run what the caller, or the name of a branch, puts there.
  expect_steps 'steps | map(.run // "" | select(contains("${{")))' '[]'
}

REQ_android_template_5_11_leaves_the_concurrency_to_the_caller() {
  # The group of the caller, used again here, would cancel the run itself.
  expect_yaml "$SHARED" '[., .jobs[] | select(has("concurrency"))]' '[]'
}

REQ_android_template_5_12_uses_linux_runners_only() {
  local file runners runner count=0
  while IFS= read -r file; do
    runners="$(yaml "$file" '.jobs[] | select(has("uses") | not) | .["runs-on"]')" || fail "cannot read $(basename "$file")"
    while IFS= read -r runner; do
      [ -n "$runner" ] || continue
      count=$((count + 1))
      case "$runner" in '"ubuntu-'*) ;; *) fail "$(basename "$file") runs on $runner" ;; esac
    done <<< "$runners"
  done < <(workflows)
  [ "$count" -gt 0 ] || fail "no runner found"
}

run_case REQ_android_template_5_2_runs_the_full_check_on_linux
run_case REQ_android_template_5_2_prepares_the_tools_of_the_check
run_case REQ_android_template_5_2_checks_the_calling_project_or_the_one_of_an_artifact
run_case REQ_android_template_5_2_unpacks_the_project_of_an_artifact
run_case REQ_android_template_5_2_keys_the_gradle_cache_on_the_version_catalog
run_case REQ_android_template_5_3_runs_the_security_script_of_the_same_commit
run_case REQ_android_template_5_5_checks_security_after_a_failed_check
run_case REQ_android_template_5_5_uses_the_installed_tools_when_one_cannot_be_installed
run_case REQ_android_template_5_6_keeps_only_the_reports_of_the_check
run_case REQ_android_template_5_9_pins_every_action
run_case REQ_android_template_5_10_needs_no_secret_and_reads_only
run_case REQ_android_template_5_10_runs_no_text_of_the_caller
run_case REQ_android_template_5_11_leaves_the_concurrency_to_the_caller
run_case REQ_android_template_5_12_uses_linux_runners_only
finish
