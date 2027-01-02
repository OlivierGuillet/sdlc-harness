#!/usr/bin/env bash
# Tests for the GitHub workflows: those that generated projects share, one per platform, the one of this
# repository, and the rules that all follow.
. "$(dirname "$0")/lib.sh"
SHARED="$REPO/.github/workflows/android-ci.yml"
IOS="$REPO/.github/workflows/ios-quality.yml"
OWN="$REPO/.github/workflows/ci.yml"
WORKFLOW="$SHARED" # the one that expect_steps and run_steps read

# In the filters below: the steps of the workflow, and those that use an action or run a text.
STEPS='def steps: [.jobs[].steps[]?];
  def using($action): steps | map(select((.uses // "") | startswith($action + "@")));
  def running($text): steps | map(select((.run // "") | contains($text)));'

expect_steps() { expect_yaml "$WORKFLOW" "$STEPS $1" "$2"; } # expect_steps <jq filter> <expected compact JSON>

# run_steps <jq filter> <workspace>: runs the scripts of the steps that the filter gives, one after the
# other, as the runner does: with bash -e, in the working directory of the step
run_steps() {
  local step directory
  yaml "$WORKFLOW" "$STEPS $1 | .[]" > "$TMP_ROOT/steps" && [ -s "$TMP_ROOT/steps" ] || fail "no step for: $1"
  while IFS= read -r step; do
    printf '%s\n' "$step" | jq -r .run > "$TMP_ROOT/step.sh"
    directory="$2/$(printf '%s\n' "$step" | jq -r '.["working-directory"] // "."')"
    (cd "$directory" && exec bash -e "$TMP_ROOT/step.sh" </dev/null) || return
  done < "$TMP_ROOT/steps"
}

# What the shared workflows of both platforms do in the same way. These functions read $WORKFLOW.

expect_project_of_the_caller_or_of_an_artifact() {
  expect_yaml "$WORKFLOW" '.["true"] | keys' '["workflow_call"]'
  expect_yaml "$WORKFLOW" '.["true"].workflow_call | [keys, (.inputs.artifact | [.type, .required])]' \
    '[["inputs","outputs","secrets"],["string",false]]'
  # The security checks read the full history.
  expect_steps 'using("actions/checkout")[0] | [.if, .with.path, .with["fetch-depth"], .with.repository, .with.ref]' \
    '["${{ !inputs.artifact }}","project",0,null,null]'
  expect_steps 'using("actions/download-artifact")[] | [.if, .with.name, .with.path]' \
    '["${{ inputs.artifact }}","${{ inputs.artifact }}","${{ runner.temp }}/artifact"]'
  expect_steps 'running("project.tar") | map(.if)' '["${{ inputs.artifact }}"]'
}

expect_unpacked_project() {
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

expect_security_script_of_the_same_commit() { # expect_security_script_of_the_same_commit <name of the script>
  local workspace script security="$1"; workspace="$(new_project)"
  expect_steps 'using("actions/checkout") | length' 2
  expect_steps 'using("actions/checkout")[1] | [.if, .with.repository, .with.ref, .with.path]' \
    '[null,"${{ job.workflow_repository }}","${{ job.workflow_sha }}","harness"]'

  export RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path" CALLS="$workspace/calls"
  mkdir -p "$workspace/project" "$workspace/harness/ci" "$RUNNER_TEMP"
  for script in install-security-tools "$security"; do
    [ -x "$REPO/ci/$script.sh" ] || fail "this repository has no ci/$script.sh"
    # shellcheck disable=SC2016
    printf '#!/usr/bin/env bash\necho "%s|$#|$1" >> "$CALLS"\n' "$script" > "$workspace/harness/ci/$script.sh"
    chmod +x "$workspace/harness/ci/$script.sh"
  done
  run_steps 'running("harness/ci/") | map(select(.run | contains("security")))' "$workspace" || fail "a step failed"
  [ "$(cat "$CALLS")" = "install-security-tools|1|$RUNNER_TEMP/security-tools
$security|1|project" ] || fail "calls: $(cat "$CALLS")"
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "path: $(cat "$GITHUB_PATH")"
}

expect_installed_tools_on_the_path() { # even when one could not be installed
  local workspace; workspace="$(new_project)"
  export RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path"
  mkdir -p "$workspace/harness/ci" "$RUNNER_TEMP"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$workspace/harness/ci/install-security-tools.sh"
  chmod +x "$workspace/harness/ci/install-security-tools.sh"
  if run_steps 'running("install-security-tools.sh")' "$workspace"; then fail "the failure is hidden"; fi
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "the tools are not on the path"
}

# expect_no_secret_and_read_access <JSON>: no secret but in these values of the last step, which sends the analysis to
# Sonar
expect_no_secret_and_read_access() {
  expect_yaml "$WORKFLOW" .permissions '{"contents":"read"}'
  expect_yaml "$WORKFLOW" '[.jobs[] | .permissions | values]' '[]'
  # GitHub ignores the case of a name in an expression.
  expect_steps 'steps[-1].env | with_entries(select(.value | tostring | test("secrets\\b"; "i")))' "$1"
  expect_yaml "$WORKFLOW" 'del(.["true"].workflow_call.secrets, .jobs.check.steps[-1].env)
    | [.. | strings, (objects | keys[]) | select(test("secrets\\b"; "i"))]' '[]'
  expect_steps 'using("actions/checkout") | map(.with["persist-credentials"])' '[false,false]'
}

expect_no_text_of_the_caller() {
  # An expression inside a script would run what the caller, or the name of a branch, puts there.
  expect_steps 'steps | map(.run // "" | select(contains("${{")))' '[]'
}

# generated_workflows: lists the workflows of a project of each platform, without Sonar then with it. Needs Copier.
generated_workflows() {
  local answers project
  for answers in "android none" "android server" "ios none" "ios cloud"; do
    project="$TMP_ROOT/workflows of ${answers% *} with ${answers#* }"
    [ -d "$project" ] || render "$project" "platform=${answers% *}" "sonar=${answers#* }" || return 1
    find "$project/.github/workflows" -type f
  done
}

expect_no_concurrency() {
  # The group of the caller, used again here, would cancel the run itself.
  expect_yaml "$WORKFLOW" '[., .jobs[] | select(has("concurrency"))]' '[]'
}

expect_linux_runners() { # expect_linux_runners <workflow> ...
  local file runners runner count=0
  for file in "$@"; do
    runners="$(yaml "$file" '.jobs[] | select(has("uses") | not) | .["runs-on"]')" || fail "cannot read $(basename "$file")"
    while IFS= read -r runner; do
      [ -n "$runner" ] || continue
      count=$((count + 1))
      case "$runner" in '"ubuntu-'*) ;; *) fail "$(basename "$file") runs on $runner" ;; esac
    done <<< "$runners"
  done
  [ "$count" -gt 0 ] || fail "no runner found"
}

REQ_android_template_5_2_runs_the_full_check_on_linux() {
  local workspace; workspace="$(new_project)"
  expect_yaml "$SHARED" '[.jobs[]["runs-on"]]' '["ubuntu-24.04"]'
  fake_check "$workspace/project"
  export CHECK_LOG="$workspace/check.log"
  run_steps 'running("scripts/check.sh full")' "$workspace" || fail "the check failed"
  [ "$(cat "$CHECK_LOG")" = "full||$workspace/project" ] || fail "calls: $(cat "$CHECK_LOG")"
  # The project decides whether a problem fails the check.
  if CHECK_EXIT=3 run_steps 'running("scripts/check.sh full")' "$workspace"; then fail "a failed check is hidden"; fi
}

REQ_android_template_5_2_prepares_the_tools_of_the_check() {
  expect_steps 'using("actions/setup-java")[].with' '{"distribution":"temurin","java-version":"21"}'
  expect_steps 'using("gradle/actions/setup-gradle")[].with' '{"cache-provider":"basic"}'
  expect_steps 'using("actions/cache")[].with.path' '"~/.m2/repository/org/robolectric"'
  expect_steps "using(\"actions/cache\")[].with.key | contains(\"hashFiles('project/gradle/libs.versions.toml')\")" true
}

# The scripts of iOS run no Gradle.
RUNS_GRADLE='def runs_gradle: (.run // "") | test("(check|android-security|combination|defects)[.]sh|gradlew") and (contains("/ios/") | not);'
# Each step that runs Gradle, with the GRADLE_OPTS that its workflow, its job and itself give it.
GRADLE_STEPS="$RUNS_GRADLE"' . as $workflow | [.jobs[] | . as $job | .steps[]? | select(runs_gradle)
  | [.name, ($workflow.env + $job.env + .env).GRADLE_OPTS]]'

# With an empty cache, a run downloads most files from Maven Central, which sometimes refuses for a while
# with the status 429. By default, Gradle gives up after 3 tries, in 3 seconds. tests/android/defects.sh
# checks that Gradle obeys this setting.
REQ_android_template_5_2_waits_for_a_repository_that_refuses() {
  local options="-Dorg.gradle.internal.repository.max.tentatives=8"
  expect_yaml "$SHARED" "$GRADLE_STEPS" \
    "[[\"Check the project\",\"$options\"],[\"Check the security\",\"$options\"],[\"Prepare the analysis\",\"$options\"]]"
  expect_yaml "$OWN" "$GRADLE_STEPS" \
    "[[\"Download them with a build\",\"$options\"],[\"Generate the project and check it\",\"$options\"],[\"Check that each defect is refused\",\"$options\"]]"
}

# Maven Central refuses the largest file of Robolectric to some runners, for longer than the tries last. Gradle
# runs every init script of this directory. tests/android/defects.sh checks what this one does.
REQ_android_template_5_13_puts_the_mirror_in_place_before_gradle() {
  local workflow workspace checkout jobs job script=robolectric-mirror.init.gradle.kts
  # The steps that run Gradle in a job where no earlier step has put the script in place. The condition of that
  # step, if any, must be the one of the step that runs Gradle.
  for workflow in "$SHARED" "$OWN"; do
    expect_yaml "$workflow" "$RUNS_GRADLE"' [.jobs[] | (.steps // []) as $steps | range($steps | length) as $i | $steps[$i]
      | select(runs_gradle) | .if as $if
      | select(any($steps[:$i][]; (.run // "" | contains("'"$script"'")) and (.if == null or .if == $if)) | not) | .name]' '[]'
  done
  # The step of each job, in a home directory of its own and with the files that the workflow has there: the
  # shared one checks this repository out in "harness".
  for workflow in "$SHARED" "$OWN"; do
    jobs="$(yaml "$workflow" -r '.jobs | to_entries[] | select(any(.value.steps[]?; .run // "" | contains("'"$script"'"))) | .key')"
    [ -n "$jobs" ] || fail "no step in $(basename "$workflow")"
    for job in $jobs; do
      workspace="$(new_project)"
      checkout="$workspace"; [ "$workflow" = "$OWN" ] || checkout="$workspace/harness"
      mkdir -p "$checkout" && cp -R "$REPO/ci" "$checkout/"
      HOME="$workspace/home" WORKFLOW="$workflow" run_steps \
        ".jobs[\"$job\"].steps | map(select(.run // \"\" | contains(\"$script\")))" "$workspace" || fail "$job: the step failed"
      cmp "$REPO/ci/$script" "$workspace/home/.gradle/init.d/$script" || fail "$job: Gradle would not find the script"
    done
  done
}

REQ_android_template_5_13_asks_the_mirror_for_robolectric_only() {
  local script="$REPO/ci/robolectric-mirror.init.gradle.kts"
  [ "$(grep -oE 'https?://[^"]*' "$script")" = https://maven-central.storage-download.googleapis.com/maven2 ] ||
    fail "not the address of the mirror, or not only that one"
  [ "$(grep -oE '(include|exclude)[A-Z][A-Za-z]*\([^)]*\)' "$script")" = 'includeGroup("org.robolectric")' ] ||
    fail "not the group org.robolectric, or not only that one"
}

REQ_android_template_5_2_runs_the_steps_in_order() {
  expect_steps 'steps | map(.name)' "$(jq -nc '["Refuse the test address of Sonar", "Check out the project", "Download the project",
    "Unpack the project",
    "Check out the harness", "Set up the JDK", "Show the version catalog to the Gradle cache", "Set up Gradle",
    "Take Robolectric from the mirror", "Cache the Android images of Robolectric", "Check the project", "Install the security tools",
    "Check the security", "Keep the lint and test reports", "Prepare the analysis", "Install the Sonar scanner",
    "Send the analysis"]')"
}

REQ_android_template_5_2_checks_the_calling_project_or_the_one_of_an_artifact() {
  expect_project_of_the_caller_or_of_an_artifact
}

REQ_android_template_5_2_unpacks_the_project_of_an_artifact() {
  expect_unpacked_project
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
  expect_security_script_of_the_same_commit android-security
  # The template would count in the key of the Gradle cache of every project.
  expect_steps 'using("actions/checkout")[1].with["sparse-checkout"]' '"ci"'
}

REQ_android_template_5_5_checks_security_after_a_failed_check() {
  expect_steps 'running("install-security-tools.sh")[].if' '"${{ !cancelled() }}"'
  expect_steps 'running("android-security.sh")[].if' '"${{ !cancelled() }}"'
  # A failed step still fails the run, except the three of Sonar.
  expect_steps '[.jobs[], steps[:-3][] | select(has("continue-on-error"))]' '[]'
}

REQ_android_template_5_5_uses_the_installed_tools_when_one_cannot_be_installed() {
  expect_installed_tools_on_the_path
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
  expect_no_secret_and_read_access \
    "{\"SONAR_TOKEN\":\"\${{ secrets.SONAR_TOKEN || (inputs.sonar-address && 'none') }}\",\"SONAR_HOST_URL\":\"\${{ secrets.SONAR_HOST_URL }}\"}"
}

REQ_android_template_5_10_runs_no_text_of_the_caller() {
  expect_no_text_of_the_caller
}

REQ_android_template_5_11_leaves_the_concurrency_to_the_caller() {
  expect_no_concurrency
}

REQ_android_template_5_12_uses_linux_runners_only() { # needs Copier
  # Not the CI of this repository: iOS projects are built on macOS there, where these runners are free.
  local files=() file
  generated_workflows > "$TMP_ROOT/generated" || fail "no generated project"
  while IFS= read -r file; do files+=("$file"); done < <(
    find "$REPO/.github/workflows" -type f ! -path "$OWN"; cat "$TMP_ROOT/generated")
  expect_linux_runners "${files[@]}"
}

# The shared workflow of iOS projects.

REQ_ios_template_5_2_runs_the_lint_on_linux() {
  local WORKFLOW="$IOS" workspace; workspace="$(new_project)"
  expect_yaml "$IOS" '.jobs | map_values([.name, .["runs-on"]])' '{"check":["Check","ubuntu-24.04"]}'
  fake_check "$workspace/project"
  export CHECK_LOG="$workspace/check.log"
  run_steps 'steps | map(select(.name == "Check the lint"))' "$workspace" || fail "the check failed"
  [ "$(cat "$CHECK_LOG")" = "lint||$workspace/project" ] || fail "calls: $(cat "$CHECK_LOG")"
  # The project decides whether a problem fails the check.
  if CHECK_EXIT=3 run_steps 'steps | map(select(.name == "Check the lint"))' "$workspace"; then fail "a failed check is hidden"; fi
}

REQ_ios_template_5_2_runs_the_steps_in_order() {
  local WORKFLOW="$IOS"
  expect_steps 'steps | map(.name)' "$(jq -nc '["Refuse the test address of Sonar", "Check out the project", "Download the project",
    "Unpack the project",
    "Check out the harness", "Check the lint", "Install the security tools", "Check the security", "Say what was not checked",
    "Prepare the analysis", "Install the Sonar scanner", "Send the analysis"]')"
}

REQ_ios_template_5_2_checks_the_calling_project_or_the_one_of_an_artifact() {
  local WORKFLOW="$IOS"; expect_project_of_the_caller_or_of_an_artifact
}

REQ_ios_template_5_2_unpacks_the_project_of_an_artifact() {
  local WORKFLOW="$IOS"; expect_unpacked_project
}

REQ_ios_template_5_3_runs_the_security_script_of_the_same_commit() {
  local WORKFLOW="$IOS"; expect_security_script_of_the_same_commit ios-security
  expect_steps 'using("actions/checkout")[1].with["sparse-checkout"]' '"ci"'
  expect_steps 'steps | map(select(.name == "Check the security") | .run)' '["harness/ci/ios-security.sh project"]'
}

REQ_ios_template_5_4_checks_security_after_a_failed_lint() {
  local WORKFLOW="$IOS"
  expect_steps 'running("install-security-tools.sh")[].if' '"${{ !cancelled() }}"'
  expect_steps 'running("ios-security.sh")[].if' '"${{ !cancelled() }}"'
  # A failed step still fails the run, except the three of Sonar.
  expect_steps '[.jobs[], steps[:-3][] | select(has("continue-on-error"))]' '[]'
}

REQ_ios_template_5_4_uses_the_installed_tools_when_one_cannot_be_installed() {
  local WORKFLOW="$IOS"; expect_installed_tools_on_the_path
}

REQ_ios_template_5_10_pins_the_actions_of_the_android_workflow() {
  # With the comment that gives the version.
  actions() { sed -n 's/^ *\(- \)\{0,1\}uses: *//p' "$1" | LC_ALL=C sort -u; }
  local action
  [ -n "$(actions "$IOS")" ] || fail "no action found"
  while IFS= read -r action; do
    printf '%s\n' "$action" | grep -qE '^[^@]+@[0-9a-f]{40} # v[0-9.]+$' || fail "not pinned: $action"
    actions "$SHARED" | grep -qxF -e "$action" || fail "not the same as in android-ci.yml: $action"
  done < <(actions "$IOS")
}

REQ_ios_template_5_11_needs_no_secret_and_reads_only() {
  local WORKFLOW="$IOS"
  expect_no_secret_and_read_access "{\"SONAR_TOKEN\":\"\${{ secrets.SONAR_TOKEN || (inputs.sonar-address && 'none') }}\"}"
}

REQ_ios_template_5_11_runs_no_text_of_the_caller() {
  local WORKFLOW="$IOS"; expect_no_text_of_the_caller
}

REQ_ios_template_5_12_leaves_the_concurrency_to_the_caller() {
  local WORKFLOW="$IOS"; expect_no_concurrency
}

REQ_ios_template_5_13_uses_linux_runners_only() { # needs Copier
  local files=("$IOS") file
  expect_linux_runners "$IOS" # the other files may only call it
  generated_workflows > "$TMP_ROOT/generated" || fail "no generated project"
  while IFS= read -r file; do files+=("$file"); done < "$TMP_ROOT/generated"
  [ "${#files[@]}" -ge 5 ] || fail "not a workflow per platform and choice of Sonar: ${files[*]}"
  expect_linux_runners "${files[@]}"
}

REQ_ios_template_5_14_says_what_was_not_checked() {
  local WORKFLOW="$IOS" step='steps | map(select(.name == "Say what was not checked"))' workspace text
  workspace="$(new_project)"
  expect_steps "$step | map(.if)" '["${{ always() }}"]'
  export GITHUB_STEP_SUMMARY="$workspace/the summary"
  echo before > "$GITHUB_STEP_SUMMARY"
  run_steps "$step" "$workspace" || fail "the step failed"
  # The pre-push hook sees neither the commits of Dependabot nor those made on GitHub.
  for text in before 'neither built nor tested' '`scripts/check.sh fast`' Dependabot 'made on GitHub' '`--no-verify`' \
    'before you merge'; do
    grep -qF -e "$text" "$GITHUB_STEP_SUMMARY" || fail "no '$text' in the summary: $(cat "$GITHUB_STEP_SUMMARY")"
  done
}

# The analysis of Sonar, in the last steps of both shared workflows.

ANALYSIS_STEPS='["Prepare the analysis","Install the Sonar scanner","Send the analysis"]'
KEY=jane_my-app
FAKE_TOKEN="$(printf '%s%s' sq p_0f1e2d3c4b5a6978)" # fake, assembled here like SECRET

# setup_analysis <android|ios>: sets WORKFLOW and W, a workspace whose project chose Sonar. Each script that the steps
# call is a stand-in that writes its name and its arguments in $CALLS, and what it receives in $CALLS.<name>. The one
# that $FAILING names fails.
setup_analysis() {
  local script
  PLATFORM="$1"; WORKFLOW="$SHARED"; [ "$1" = android ] || WORKFLOW="$IOS"
  W="$(new_project)"
  unset GH_TOKEN ${!SONAR_@} # those of the person who runs the tests
  export CALLS="$W/calls" RUNNER_TEMP="$W/runner temp" GITHUB_STEP_SUMMARY="$W/summary" FAILING=""
  mkdir -p "$RUNNER_TEMP" "$W/project/scripts" "$W/harness/ci"
  echo sonar.sources=app > "$W/project/sonar-project.properties"
  for script in project/scripts/check.sh harness/ci/stored-coverage.sh harness/ci/install-sonar-scanner.sh \
    harness/ci/sonar.sh; do
    cat > "$W/$script" <<'FAKE'
#!/usr/bin/env bash
name="$(basename "$0")"
{ printf '%s' "$name"; printf '|%s' "$@"; echo; } >> "$CALLS"
env | grep -E '^(SONAR_[A-Z_]*|GH_TOKEN)=.' | LC_ALL=C sort > "$CALLS.$name"
[ "$name" != "$FAILING" ]
FAKE
    chmod +x "$W/$script"
  done
}

# run_analysis [<name>=<value> ...]: runs the steps of Sonar as GitHub does, with their conditions, their values and
# continue-on-error. Unless a value of an expression says otherwise, the job works on a push to main, its other steps
# have passed, and the caller gives nothing. $W/outcomes gets the time limit of the job, the outcome of each step, then
# the one of the job.
run_analysis() {
  rm -f "$CALLS" "$CALLS".*; : > "$CALLS"
  (cd "$W" && ruby -ryaml - "$WORKFLOW" "$@" > outcomes) <<'RUNNER' || fail "the steps cannot be run"
    values = {
      "success()" => "true", "github.event_name" => "push", "github.ref" => "refs/heads/main",
      "github.token" => "job-token",
      "hashFiles('project/sonar-project.properties')" => File.exist?("project/sonar-project.properties") ? "hash" : ""
    }
    %w[inputs.artifact inputs.sonar-address inputs.sonar-organization inputs.sonar-project-key secrets.SONAR_TOKEN
       secrets.SONAR_HOST_URL github.event.pull_request.number github.event.pull_request.head.ref
       github.event.pull_request.head.sha github.event.pull_request.base.ref].each { |name| values[name] = "" }
    ARGV.drop(1).each do |argument|
      name, value = argument.split("=", 2)
      values.fetch(name)
      values[name] = value
    end
    # The expressions use only operators that Ruby shares with GitHub, where an empty text is false. An unknown name
    # stops the test.
    evaluate = lambda do |text|
      code = text.to_s[/\A\$\{\{(.*)\}\}\z/m, 1]
      next text.to_s unless code
      names = Regexp.union(values.keys.sort_by { |name| -name.size })
      eval(code.gsub(names) { |name| values[name].empty? ? "nil" : values[name].inspect })
    end

    check = YAML.load_file(ARGV[0])["jobs"]["check"]
    puts "limit: #{evaluate.call(check["timeout-minutes"])}"
    steps = check["steps"].select { |step| step["name"] =~ /Sonar|analysis/ }
    abort "no step" if steps.empty?
    job = "success"
    steps.each do |step|
      # As GitHub does for a condition that does not look at the previous steps.
      condition = step["if"].to_s
      condition = "${{ success() && (#{condition[/\{\{(.*)\}\}/m, 1]}) }}" unless condition =~ /(success|failure|cancelled|always)\(\)/
      outcome = "skipped"
      if evaluate.call(condition)
        env = (step["env"] || {}).map { |name, value| [name, evaluate.call(value).to_s] }.to_h
        env["GITHUB_PATH"] = File.expand_path("added")
        env["GITHUB_OUTPUT"] = File.expand_path("output")
        added = File.exist?("added") ? File.readlines("added", chomp: true).reverse : []
        env["PATH"] = (added + [ENV["PATH"]]).join(":")
        File.write("step.sh", step["run"])
        passed = system(env, "bash", "-e", File.expand_path("step.sh"), chdir: step["working-directory"] || ".",
                        in: File::NULL, out: ["log", "a"], err: [:child, :out])
        outcome = passed ? "success" : "failure"
      end
      values["steps.#{step["id"]}.outcome"] = outcome if step["id"]
      if outcome == "failure" && step["continue-on-error"] != true
        job = "failure"
        values["success()"] = ""
      end
      puts "#{step["name"]}: #{outcome}"
    end
    puts "job: #{job}"
RUNNER
}

expect_calls() { # expect_calls [<line> ...]: the scripts that the steps called, and their arguments
  local expected=""
  [ "$#" -eq 0 ] || expected="$(printf '%s\n' "$@")"
  [ "$(cat "$CALLS")" = "$expected" ] || fail "$PLATFORM: calls: $(cat "$CALLS"), steps: $(cat "$W/outcomes")"
}
expect_given() { # expect_given <script> [<name>=<value> ...]: what it received, in alphabetical order
  local script="$1" expected=""; shift
  [ "$#" -eq 0 ] || expected="$(printf '%s\n' "$@")"
  [ "$(cat "$CALLS.$script")" = "$expected" ] || fail "$PLATFORM: $script received $(cat "$CALLS.$script")"
}
expect_outcome() { # expect_outcome <step, "job" or "limit"> <outcome>
  grep -qxF -e "$1: $2" "$W/outcomes" || fail "$PLATFORM: not \"$1: $2\": $(cat "$W/outcomes")"
}
PULL_REQUEST=(github.event_name=pull_request github.ref=refs/pull/12/merge github.event.pull_request.number=12
  github.event.pull_request.head.ref=feat/new github.event.pull_request.head.sha=0123abcd github.event.pull_request.base.ref=main)

expect_analysis() { # the three steps, one after the other
  local prepare='check.sh|coverage'
  [ "$PLATFORM" = android ] || prepare="stored-coverage.sh|project|$RUNNER_TEMP/sonar-reports"
  expect_calls "$prepare" "install-sonar-scanner.sh|$RUNNER_TEMP/sonar-scanner" \
    "sonar.sh|$PLATFORM|project|$RUNNER_TEMP/sonar-reports"
}

REQ_sonar_2_1_analyses_main_after_the_checks() {
  local platform
  for platform in android ios; do
    setup_analysis "$platform"
    expect_steps 'steps[-3:] | map(.name)' "$ANALYSIS_STEPS"
    run_analysis; expect_analysis; expect_outcome job success
    # The scanner is then on the path.
    [ "$(cat "$W/added")" = "$RUNNER_TEMP/sonar-scanner/bin" ] || fail "path: $(cat "$W/added")"
    # Sonar would take any other branch for main.
    run_analysis github.ref=refs/heads/feat/new; expect_calls; expect_outcome job success
    run_analysis github.event_name=schedule; expect_calls
  done
}

REQ_sonar_2_2_analyses_the_pull_requests_of_ios() {
  setup_analysis ios
  run_analysis "${PULL_REQUEST[@]}"; expect_analysis
  # The commit of the branch: the checkout is on a merge commit that Sonar cannot know.
  expect_given sonar.sh SONAR_PREPARED=success SONAR_PULL_REQUEST=12 SONAR_PULL_REQUEST_BASE=main \
    SONAR_PULL_REQUEST_BRANCH=feat/new SONAR_REVISION=0123abcd
  run_analysis; expect_given sonar.sh SONAR_PREPARED=success
}

REQ_sonar_2_3_analyses_no_pull_request_of_android() {
  setup_analysis android
  run_analysis "${PULL_REQUEST[@]}"; expect_calls; expect_outcome job success
}

REQ_sonar_2_4_analyses_nothing_after_a_failed_check() {
  local platform
  for platform in android ios; do
    setup_analysis "$platform"
    run_analysis "success()="; expect_calls
    run_analysis "success()=" inputs.artifact=project inputs.sonar-address=http://127.0.0.1:1; expect_calls
  done
}

REQ_sonar_1_3_does_nothing_without_sonar() {
  local platform
  for platform in android ios; do
    setup_analysis "$platform"; rm "$W/project/sonar-project.properties"
    run_analysis; expect_calls; expect_outcome job success
    expect_outcome limit "$([ "$platform" = android ] && echo 30 || echo 15)"
    run_analysis inputs.artifact=project inputs.sonar-address=http://127.0.0.1:1; expect_calls
  done
}

REQ_sonar_3_2_cannot_fail_the_job() {
  local platform prepare limit
  for platform in android ios; do
    setup_analysis "$platform"
    prepare=check.sh; [ "$platform" = android ] || prepare=stored-coverage.sh
    expect_steps 'steps[-3:] | map([.["continue-on-error"], .["timeout-minutes"]])' '[[true,5],[true,3],[true,11]]'
    # With Sonar, the job has 20 minutes more than without, and these steps take 19: the checks keep their own.
    limit="$([ "$platform" = android ] && echo 50 || echo 35)"
    run_analysis inputs.sonar-project-key=$KEY; expect_outcome limit "$limit"
    run_analysis inputs.artifact=project inputs.sonar-address=http://127.0.0.1:1; expect_outcome limit "$limit"

    # ci/sonar.sh says what is missing: it runs whatever happened to the two others.
    FAILING="$prepare"; run_analysis
    expect_analysis; expect_outcome "Prepare the analysis" failure; expect_outcome job success
    grep -qx SONAR_PREPARED=failure "$CALLS.sonar.sh" || fail "$platform: received $(cat "$CALLS.sonar.sh")"
    FAILING=install-sonar-scanner.sh; run_analysis
    expect_analysis; expect_outcome "Install the Sonar scanner" failure; expect_outcome job success
    grep -qx SONAR_PREPARED=success "$CALLS.sonar.sh" || fail "$platform: received $(cat "$CALLS.sonar.sh")"
    FAILING=sonar.sh; run_analysis
    expect_outcome "Send the analysis" failure; expect_outcome job success
  done
}

REQ_sonar_7_1_gives_the_token_to_one_step() {
  setup_analysis android
  run_analysis secrets.SONAR_TOKEN="$FAKE_TOKEN" secrets.SONAR_HOST_URL=https://sonar.example.com \
    inputs.sonar-project-key=$KEY
  expect_given check.sh; expect_given install-sonar-scanner.sh
  expect_given sonar.sh SONAR_HOST_URL=https://sonar.example.com SONAR_PREPARED=success SONAR_PROJECT_KEY=$KEY \
    SONAR_TOKEN="$FAKE_TOKEN"
  setup_analysis ios
  run_analysis secrets.SONAR_TOKEN="$FAKE_TOKEN" inputs.sonar-project-key=$KEY inputs.sonar-organization=jane-org
  expect_given stored-coverage.sh GH_TOKEN=job-token; expect_given install-sonar-scanner.sh
  expect_given sonar.sh SONAR_ORGANIZATION=jane-org SONAR_PREPARED=success SONAR_PROJECT_KEY=$KEY \
    SONAR_TOKEN="$FAKE_TOKEN"
}

# No new artifact, and no cache of what the scanner keeps.
REQ_sonar_7_2_keeps_no_report_of_sonar() {
  local WORKFLOW="$SHARED"
  expect_steps 'steps | map(.uses // "" | select(test("upload-artifact|cache")) | split("@")[0])' \
    '["actions/cache","actions/upload-artifact"]'
  expect_steps 'steps[-3:] | map(has("uses"))' '[false,false,false]'
  WORKFLOW="$IOS"
  expect_steps 'steps | map(.uses // "" | select(test("upload-artifact|cache")))' '[]'
}

REQ_sonar_7_4_declares_every_secret_optional() {
  expect_yaml "$SHARED" '.["true"].workflow_call.secrets | map_values(.required)' '{"SONAR_TOKEN":false,"SONAR_HOST_URL":false}'
  expect_yaml "$IOS" '.["true"].workflow_call.secrets | map_values(.required)' '{"SONAR_TOKEN":false}'
  expect_yaml "$SHARED" '.["true"].workflow_call.inputs | map_values([.type, .required])' \
    '{"artifact":["string",false],"sonar-project-key":["string",false],"sonar-address":["string",false]}'
  expect_yaml "$IOS" '.["true"].workflow_call.inputs | map_values([.type, .required])' \
    "$(jq -nc '{"artifact": ["string", false], "sonar-project-key": ["string", false],
      "sonar-organization": ["string", false], "sonar-address": ["string", false]}')"
}

# GitHub refuses to start a workflow that gives a value that the shared one does not declare.
REQ_sonar_7_4_declares_what_the_projects_give() { # needs Copier
  local file shared count=0
  generated_workflows > "$TMP_ROOT/generated" || fail "no generated project"
  while IFS= read -r file; do
    shared="$(yaml "$file" -r '[.jobs[].uses | select(contains("/sdlc-harness/"))][0] | split("/")[-1] | split("@")[0]')"
    shared="$REPO/.github/workflows/$shared"
    expect_yaml "$file" "$(yaml "$shared" '.["true"].workflow_call | [(.inputs | keys), (.secrets | keys)]') as \$declared
      | [(.jobs[].with // {} | keys) - \$declared[0], (.jobs[].secrets // {} | keys) - \$declared[1]]" '[[],[]]'
    count=$((count + $(yaml "$file" '[.jobs[].secrets // {} | keys[]] | length')))
  done < "$TMP_ROOT/generated"
  [ "$count" -eq 3 ] || fail "the projects give $count secrets"
}

REQ_sonar_7_5_reads_the_contents_only() {
  local filter='[.. | strings | select(test("github\\.token|github_token"; "i"))] | length'
  expect_yaml "$SHARED" '[.permissions, (.jobs[] | .permissions | values)]' '[{"contents":"read"}]'
  expect_yaml "$IOS" '[.permissions, (.jobs[] | .permissions | values)]' '[{"contents":"read"}]'
  # The token of the job, to fetch the stored coverages.
  expect_yaml "$SHARED" "$filter" 0
  expect_yaml "$IOS" "$filter" 1
  # GitHub knows this repository only, not the project of an artifact.
  setup_analysis ios
  run_analysis inputs.artifact=project; expect_given stored-coverage.sh
}

REQ_sonar_8_3_refuses_the_test_address_without_an_artifact() {
  local platform refusal="Refuse the test address of Sonar"
  for platform in android ios; do
    setup_analysis "$platform"
    expect_steps 'steps[0].name' "\"$refusal\""
    run_analysis inputs.sonar-address=http://127.0.0.1:1 secrets.SONAR_TOKEN="$FAKE_TOKEN"
    expect_calls; expect_outcome "$refusal" failure; expect_outcome job failure
    grep -q '^::error::.*sonar-address.*artifact' "$W/log" || fail "no reason: $(cat "$W/log")"
    run_analysis inputs.sonar-address=http://127.0.0.1:1 inputs.artifact=project
    expect_outcome "$refusal" skipped; expect_outcome job success
    run_analysis; expect_outcome "$refusal" skipped
  done
}

REQ_sonar_8_3_forces_the_analysis_with_the_test_address() {
  local given=(inputs.artifact=project inputs.sonar-address=http://127.0.0.1:1 inputs.sonar-project-key=$KEY)
  setup_analysis android
  run_analysis "${PULL_REQUEST[@]}" "${given[@]}"; expect_analysis
  expect_given sonar.sh SONAR_PREPARED=success SONAR_PROJECT_KEY=$KEY SONAR_TEST_ADDRESS=http://127.0.0.1:1 SONAR_TOKEN=none
  setup_analysis ios
  run_analysis github.ref=refs/heads/feat/new "${given[@]}"; expect_analysis
  expect_given sonar.sh SONAR_ORGANIZATION=none SONAR_PREPARED=success SONAR_PROJECT_KEY=$KEY \
    SONAR_TEST_ADDRESS=http://127.0.0.1:1 SONAR_TOKEN=none
}

# real_scripts: replaces the stand-ins of the harness by its own scripts, and the scanner by one that reaches nothing
real_scripts() {
  isolate_git
  export GIT_ALLOW_PROTOCOL=file # nothing contacts GitHub, whatever the workflow gives
  rm "$W/harness/ci/"*; cp "$REPO/ci/"*sonar* "$REPO/ci/stored-coverage.sh" "$W/harness/ci/"
  cat > "$W/harness/ci/install-sonar-scanner.sh" <<'FAKE'
#!/usr/bin/env bash
mkdir -p "$1/bin"
printf '#!/usr/bin/env bash\necho "$SONAR_HOST_URL" > "$CALLS.scanner"; echo "ERROR Connection refused"; exit 1\n' > "$1/bin/sonar-scanner"
chmod +x "$1/bin/sonar-scanner"
FAKE
  cat > "$W/project/scripts/check.sh" <<'FAKE'
#!/usr/bin/env bash
mkdir -p app/build/reports/coverage/test/debug app/build/reports/detekt app/build/test-results/testDebugUnitTest app/build/sonar
touch app/build/reports/coverage/test/debug/report.xml app/build/reports/detekt/detekt.xml
echo /sdk/android.jar > app/build/sonar/libraries.txt
FAKE
  git_repo "$W/project"
}

REQ_sonar_8_3_fails_at_an_address_that_does_not_answer() {
  local platform
  for platform in android ios; do
    setup_analysis "$platform"; real_scripts
    run_analysis "${PULL_REQUEST[@]}" inputs.artifact=project inputs.sonar-address=http://127.0.0.1:1 \
      inputs.sonar-project-key=$KEY
    [ "$(cat "$W/output")" = "scanner=started
result=failed" ] || fail "$platform: $(cat "$W/output" "$W/log")"
    [ "$(cat "$CALLS.scanner")" = http://127.0.0.1:1 ] || fail "$platform: the scanner was sent to $(cat "$CALLS.scanner")"
    grep -q 'The analysis failed: .*Connection refused' "$GITHUB_STEP_SUMMARY" || fail "summary: $(cat "$GITHUB_STEP_SUMMARY")"
    expect_outcome "Prepare the analysis" success; expect_outcome job success
  done
}

REQ_sonar_7_4_passes_without_a_connection() {
  local platform
  for platform in android ios; do
    setup_analysis "$platform"; real_scripts
    # Without the token of the job, which would contact GitHub.
    run_analysis github.token=
    [ "$(cat "$W/output")" = result=skipped ] || fail "$platform: $(cat "$W/output" "$W/log")"
    [ ! -e "$CALLS.scanner" ] || fail "$platform: the scanner was started"
    expect_outcome job success
  done
}

REQ_sonar_8_3_gives_the_result_to_the_caller() {
  local WORKFLOW
  for WORKFLOW in "$SHARED" "$IOS"; do
    expect_yaml "$WORKFLOW" '.["true"].workflow_call.outputs | map_values(.value)' \
      '{"sonar":"${{ jobs.check.outputs.sonar }}","sonar-scanner":"${{ jobs.check.outputs.sonar-scanner }}"}'
    expect_yaml "$WORKFLOW" .jobs.check.outputs \
      '{"sonar":"${{ steps.sonar.outputs.result }}","sonar-scanner":"${{ steps.sonar.outputs.scanner }}"}'
    expect_steps 'steps | map(select(.id == "sonar") | .name)' '["Send the analysis"]'
  done
}

# The CI of this repository.

# The jobs that build the projects of a platform. The names of those of iOS start with "ios-".
BUILDS='def builds($ios): .jobs | del(.tests, .changes, .result) | with_entries(select((.key | startswith("ios-")) == $ios));
  def android: builds(false); def ios: builds(true);'

expect_builds() { expect_yaml "$OWN" "$BUILDS $1" "$2"; } # expect_builds <jq filter> <expected compact JSON>

# fake_script <file> <exit status>: a script that writes its name and its arguments in $CALLS
fake_script() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'FAKE'
#!/usr/bin/env bash
{ printf '%s' "$(basename "$0")"; [ "$#" = 0 ] || printf '|%s' "$@"; echo; } >> "$CALLS"
FAKE
  echo "exit $2" >> "$1"
  chmod +x "$1"
}

RUN_THE_TESTS='.jobs.tests.steps | map(select(.name == "Run the tests"))'

REQ_android_template_9_1_runs_the_tests_on_pull_requests() {
  local WORKFLOW="$OWN" workspace; workspace="$(new_project)"
  expect_yaml "$OWN" '.["true"].pull_request' '{"branches":["main"]}'
  expect_yaml "$OWN" .jobs.tests.needs null
  export CALLS="$workspace/calls"
  fake_script "$workspace/tests/a.test.sh" 0
  fake_script "$workspace/tests/b.test.sh" 1
  fake_script "$workspace/tests/c.test.sh" 0
  fake_script "$workspace/tests/lib.sh" 1
  fake_script "$workspace/tests/android/defects.sh" 1
  # A file that fails does not stop the following ones, and the job fails at the end.
  if run_steps "$RUN_THE_TESTS" "$workspace"; then fail "a failed test is hidden"; fi
  [ "$(tr '\n' ' ' < "$CALLS")" = "a.test.sh b.test.sh c.test.sh " ] || fail "calls: $(cat "$CALLS")"
  fake_script "$workspace/tests/b.test.sh" 0
  run_steps "$RUN_THE_TESTS" "$workspace" || fail "the step fails, and every test passes"
}

# A test updates a project from the last version of the template before iOS. A checkout has one commit by default.
REQ_ios_template_1_10_gives_the_history_to_the_tests() {
  local WORKFLOW="$OWN"
  expect_yaml "$OWN" '.jobs.tests.steps | map(select(.uses // "" | startswith("actions/checkout@")) | .with["fetch-depth"])' '[0]'
}

REQ_android_template_9_1_installs_the_tools_of_the_tests() {
  local WORKFLOW="$OWN" workspace; workspace="$(new_project)"
  expect_yaml "$OWN" .env.COPIER_VERSION '"9.19.3"'
  expect_yaml "$OWN" '.jobs.tests.steps[-1].name' '"Run the tests"'
  export CALLS="$workspace/calls" RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path"
  export COPIER_VERSION=9.19.3
  fake_script "$workspace/ci/install-security-tools.sh" 0
  fake_script "$workspace/ci/install-sonar-scanner.sh" 0
  fake_script "$RUNNER_TEMP/sonar-scanner/bin/sonar-scanner" 0
  fake_script "$workspace/bin/pipx" 0
  PATH="$workspace/bin:$PATH" run_steps '.jobs.tests.steps[:-1] | map(select(.run))' "$workspace" || fail "a step failed"
  # The first one brings gitleaks, with the version and the checksum of the shared workflow.
  [ "$(LC_ALL=C sort "$CALLS")" = "install-security-tools.sh|$RUNNER_TEMP/security-tools
install-sonar-scanner.sh|$RUNNER_TEMP/sonar-scanner
pipx|install|copier==9.19.3
sonar-scanner|--version" ] || fail "calls: $(cat "$CALLS")"
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "path: $(cat "$GITHUB_PATH")"
}

# On a machine without a tool, the cases that need it are skipped. In CI, nobody would notice.
REQ_android_template_9_1_a_missing_tool_fails_the_tests_in_ci() {
  local directory call out; directory="$(new_project)"
  cp "$REPO/tests/lib.sh" "$directory/lib.sh"
  for call in "run_real_case true" need_copier; do
    printf '#!/usr/bin/env bash\n. "$(dirname "$0")/lib.sh"\n%s\nfinish\n' "$call" > "$directory/x.test.sh"
    if out="$(CI=true PATH=/usr/bin:/bin bash "$directory/x.test.sh" 2>&1)"; then fail "$call passes in CI: $out"; fi
    case "$out" in FAIL*"is not installed") ;; *) fail "$call, in CI: $out" ;; esac
    out="$(CI='' PATH=/usr/bin:/bin bash "$directory/x.test.sh" 2>&1)" || fail "$call fails outside CI: $out"
    case "$out" in skip*"is not installed") ;; *) fail "$call, outside CI: $out" ;; esac
  done
}

# A pull request can come from a fork, with any code and any branch name.
REQ_android_template_9_1_gives_nothing_to_a_pull_request() {
  local WORKFLOW="$OWN"
  expect_yaml "$OWN" .permissions '{"contents":"read"}'
  expect_yaml "$OWN" '[.jobs[] | .permissions, .secrets | values]' '[]'
  if grep -nE 'secrets\b' "$OWN"; then fail "the workflow uses a secret"; fi
  expect_steps 'using("actions/checkout") | map(.with["persist-credentials"]) | unique' '[false]'
  expect_steps 'steps | map(.run // "" | select(contains("${{")))' '[]'
}

REQ_android_template_9_1_cancels_the_previous_run_of_the_pull_request() { # needs Copier
  local file
  expect_yaml "$OWN" '.concurrency["cancel-in-progress"]' true
  # Each commit on main has its own group.
  expect_yaml "$OWN" .concurrency.group '"sdlc-harness-${{ github.event.pull_request.number || github.sha }}"'
  expect_yaml "$OWN" '[.jobs[] | select(has("concurrency"))]' '[]'
  # The workflow of a generated project, which also calls the shared workflow, has another group.
  generated_workflows > "$TMP_ROOT/generated" || fail "no generated project"
  while IFS= read -r file; do
    expect_yaml "$file" '.concurrency.group | startswith("sdlc-harness-")' false
  done < "$TMP_ROOT/generated"
}

REQ_android_template_9_2_builds_the_eight_combinations() {
  local WORKFLOW="$OWN" workspace step='.jobs.combinations.steps | map(select(.run // "" | contains("combination.sh")))'
  workspace="$(new_project)"
  expect_yaml "$OWN" '.jobs.combinations.strategy | [.["fail-fast"], (.matrix | keys)]' '[false,["include"]]'
  expect_yaml "$OWN" '.jobs.combinations.strategy.matrix.include | map([.combination, .min_sdk] | map(values))' \
    '[["base"],["navigation"],["hilt",26],["room",31],["navigation-hilt"],["navigation-room"],["hilt-room"]]'
  # The eighth is the one that the shared workflow checks.
  expect_yaml "$OWN" '[.jobs.archive.steps[].run // "" | scan("generate[.]sh ([^ ]+)")[0]]' '["navigation-hilt-room"]'

  expect_yaml "$OWN" "$step | map(.env)" \
    '[{"COMBINATION":"${{ matrix.combination }}","MIN_SDK":"${{ matrix.min_sdk }}","SONAR":"${{ matrix.sonar }}"}]'
  export CALLS="$workspace/calls"
  fake_script "$workspace/tests/android/combination.sh" 0
  COMBINATION=hilt MIN_SDK=26 run_steps "$step" "$workspace" || fail "the step failed"
  COMBINATION=base MIN_SDK='' run_steps "$step" "$workspace" || fail "the step failed"
  [ "$(cat "$CALLS")" = "combination.sh|hilt|26
combination.sh|base|" ] || fail "calls: $(cat "$CALLS")"
}

REQ_android_template_9_2_prepares_the_tools_of_the_builds() {
  local WORKFLOW="$OWN"
  expect_yaml "$OWN" "$BUILDS"' [(.jobs | {tests}) + android | to_entries[] | select([.value.steps[]?.run // ""]
    | any(contains("pipx install \"copier==$COPIER_VERSION\""))) | .key]' '["tests","dependencies","combinations","archive","defects"]'
  expect_yaml "$OWN" '[.jobs | to_entries[] | select([.value.steps[]?.uses // ""]
    | any(startswith("actions/setup-java@"))) | .key]' '["dependencies","combinations","defects"]'
  expect_steps 'using("actions/setup-java") | map(.with) | unique' '[{"distribution":"temurin","java-version":"21"}]'
}

REQ_android_template_9_3_runs_the_shared_workflow_of_the_pull_request() {
  expect_builds '[android[] | select(has("uses")) | [.uses, .with.artifact, .needs]]' \
    '[["./.github/workflows/android-ci.yml","generated-project",["changes","dependencies","archive"]]]'
  expect_builds "[android[] | .steps[]? | select(.uses // \"\" | startswith(\"actions/upload-artifact@\"))
    | .with | [.name, .path, .[\"if-no-files-found\"]]]" '[["generated-project","${{ runner.temp }}/project.tar","error"]]'
  expect_builds '[android[] | .steps[]?.run // "" | select(contains("defects.sh"))]' '["tests/android/defects.sh"]'
}

REQ_android_template_9_3_archives_a_project_with_the_three_features() { # needs Copier
  local workspace feature file; workspace="$(new_project)"
  export RUNNER_TEMP="$TMP_ROOT/runner temp"; mkdir -p "$RUNNER_TEMP/artifact"
  WORKFLOW="$OWN" run_steps '.jobs.archive.steps | map(select(.name == "Generate the project"))' "$REPO" || fail "the archive could not be made"
  # What the shared workflow does with it.
  mv "$RUNNER_TEMP/project.tar" "$RUNNER_TEMP/artifact/"
  run_steps 'running("project.tar")' "$workspace" || fail "the archive could not be unpacked"
  for feature in navigation hilt room; do
    grep -qxF "$feature: true" "$workspace/project/.copier-answers.yml" || fail "no $feature"
  done
  # A real project holds the harness, which the security tools scan too.
  for file in .harness .githooks/pre-push CLAUDE.md .claude/settings.json; do
    git -C "$workspace/project" cat-file -e "HEAD:$file" || fail "$file is not in the commit"
  done
  [ -x "$workspace/project/scripts/check.sh" ] || fail "the check script is not executable"
  [ "$(git -C "$workspace/project" status --porcelain 2>&1)" = "" ] || fail "the project is not a clean repository"
}

changed() { # changed <directory> <base> <head>: prints the platforms whose projects have to be built
  local out; out="$(cd "$1" && "$REPO/tests/changed.sh" "$2" "$3")" || return
  case "$out" in
    "android=true
ios=true") echo both ;;
    "android=true
ios=false") echo android ;;
    "android=false
ios=true") echo ios ;;
    "android=false
ios=false") echo none ;;
    *) echo "not an output of the job: $out" ;;
  esac
}

# expect_changed <android|ios|both|none> <repository> <file>: the answer for a pull request that adds the file
expect_changed() {
  local value
  git -C "$2" switch -q -c "feat/$RANDOM$RANDOM" main
  mkdir -p "$(dirname "$2/$3")"; echo change > "$2/$3"; commit_all "$2" "Add $3"
  value="$(changed "$2" main HEAD)" || fail "$3: changed.sh failed"
  [ "$value" = "$1" ] || fail "$3: $value"
}

REQ_android_template_9_4_builds_nothing_for_other_changes() {
  isolate_git
  local file repository; repository="$(new_project)"; git_repo "$repository"
  for file in project/android/lint.xml "project/android/a b/é.kt" ci/android-security.sh \
    ci/robolectric-mirror.init.gradle.kts .github/workflows/android-ci.yml tests/android/defects.sh \
    templates/android-setup.sh templates/android.settings.json; do
    expect_changed android "$repository" "$file"
  done
  for file in copier.yml tests/lib.sh templates/project.CLAUDE.md templates/githooks/pre-push; do
    expect_changed both "$repository" "$file"
  done
  for file in plugins/x.sh plugins/project/x.sh plugins/templates/x.sh docs/copier.yml README.md dotfiles/x.sh \
    tests/x.test.sh tests/x/lib.sh projects/x copier.yml.bak .github/dependabot.yml; do
    expect_changed none "$repository" "$file"
  done
  expect_builds 'android | keys' '["archive","combinations","defects","dependencies","shared-workflow"]'
  expect_builds '[android[] | [.needs] | flatten | index("changes") | type] | unique' '["number"]'
}

REQ_android_template_9_4_reads_only_what_the_pull_request_changes() {
  isolate_git
  local repository; repository="$(new_project)"; git_repo "$repository"
  mkdir -p "$repository/project/android" "$repository/docs"
  echo a > "$repository/project/android/a"; commit_all "$repository" "Add a file"
  git -C "$repository" switch -q -c feat/x
  echo b > "$repository/docs/b"; commit_all "$repository" "Change the documentation"
  git -C "$repository" switch -q main
  echo b > "$repository/project/android/b"; commit_all "$repository" "Change the template on main"
  [ "$(changed "$repository" main feat/x)" = none ] || fail "a change of main counts"
  git -C "$repository" switch -q feat/x
  git -C "$repository" mv project/android/a docs/a; commit_all "$repository" "Move a file"
  [ "$(changed "$repository/docs" main feat/x)" = android ] || fail "a file that leaves the template does not count"
}

# GitHub counts a skipped job as passed: when the comparison fails, the builds must run.
REQ_android_template_9_4_builds_when_the_changes_are_unknown() {
  isolate_git
  local WORKFLOW="$OWN" none=0000000000000000000000000000000000000000 step='.jobs.changes.steps | map(select(.run))'
  local workspace base head out; workspace="$(new_project)"; git_repo "$workspace"
  mkdir -p "$workspace/tests"; cp "$REPO/tests/changed.sh" "$workspace/tests/"
  base="$(git -C "$workspace" rev-parse HEAD)"
  commit_all "$workspace" "Change the tests"
  head="$(git -C "$workspace" rev-parse HEAD)"

  export GITHUB_OUTPUT="$workspace/output"
  BASE_SHA="$base" HEAD_SHA="$head" run_steps "$step" "$workspace" || fail "the step failed"
  [ "$(cat "$GITHUB_OUTPUT")" = "android=true
ios=true" ] || fail "output: $(cat "$GITHUB_OUTPUT")"
  for out in "$none|$head" "$base|$none" "|$head" "$base|"; do
    : > "$GITHUB_OUTPUT"
    if BASE_SHA="${out%|*}" HEAD_SHA="${out#*|}" run_steps "$step" "$workspace" 2>/dev/null; then fail "accepted: $out"; fi
    [ ! -s "$GITHUB_OUTPUT" ] || fail "output for $out: $(cat "$GITHUB_OUTPUT")"
  done

  expect_yaml "$OWN" '.jobs.changes.steps[] | select(.run) | [.id, .env]' \
    '["changes",{"BASE_SHA":"${{ github.event.pull_request.base.sha || github.event.before }}","HEAD_SHA":"${{ github.event.pull_request.head.sha || github.sha }}"}]'
  expect_yaml "$OWN" .jobs.changes.outputs \
    '{"android":"${{ steps.changes.outputs.android }}","ios":"${{ steps.changes.outputs.ios }}"}'
  # The two commits and their common ancestor must be there.
  expect_yaml "$OWN" '.jobs.changes.steps[0].with["fetch-depth"]' 0
  expect_builds "[android[] | .if | startswith(\"\${{ !cancelled() && needs.changes.outputs.android != 'false'\")] | unique" '[true]'
}

# expect_jobs <event> <output "android" of "changes"> <output "ios"> <the jobs that run, in alphabetical order>
expect_jobs() {
  # The conditions of the workflow use only operators that Ruby shares with GitHub.
  local condition name found=""
  yaml "$OWN" -r '.jobs | to_entries[] | "\(.key) \(.value.if // "true")"' | LC_ALL=C sort > "$TMP_ROOT/conditions"
  while read -r name condition; do
    condition="$(printf '%s\n' "$condition" | sed -e 's/^\${{ *//' -e 's/ *}}$//' -e "s/github\.event_name/'$1'/g" \
      -e "s/needs\.changes\.outputs\.android/'$2'/g" -e "s/needs\.changes\.outputs\.ios/'$3'/g" -e 's/cancelled()/false/g' -e 's/always()/true/g')"
    case "$(ruby -e 'p eval(ARGV[0])' "$condition" 2>&1)" in
      true) found="$found $name" ;;
      false) ;;
      *) fail "$name: cannot evaluate $condition" ;;
    esac
  done < "$TMP_ROOT/conditions"
  [ "$found" = " $4" ] || fail "$1, android=$2, ios=$3:$found"
}

# GitHub shares between pull requests only the caches of main: a commit there that changes the template
# saves them, and does nothing else.
REQ_android_template_9_4_builds_on_main_only_what_saves_a_cache() {
  expect_yaml "$OWN" '.["true"] | [keys, .push]' '[["pull_request","push"],{"branches":["main"]}]'
  local value
  for value in true ""; do
    expect_jobs pull_request "$value" false "archive changes combinations defects dependencies result shared-workflow tests"
    expect_jobs push "$value" false "archive changes dependencies shared-workflow"
  done
  expect_jobs pull_request false false "changes result tests"
  expect_jobs push false false changes
}

# The downloaded files that the jobs share. Without the cache, all of them ask Maven Central at once for
# every dependency, and it refuses some.
REQ_android_template_9_2_downloads_the_dependencies_once() {
  local WORKFLOW="$OWN" file
  expect_yaml "$OWN" '.jobs | [.dependencies, .combinations, .defects | .needs]' \
    '["changes",["changes","dependencies"],["changes","dependencies"]]'
  # It holds what was downloaded, and nothing that was built: every job must build. The files left out belong
  # to a running Gradle: its documentation asks not to copy them.
  expect_yaml "$OWN" '.env.DEPENDENCIES | split("\n") | map(select(. != ""))' "$(jq -nc '["~/.gradle/caches/modules-2/*",
    "!~/.gradle/caches/modules-2/*.lock", "!~/.gradle/caches/modules-2/gc.properties", "~/.gradle/wrapper/dists",
    "~/.m2/repository/org/robolectric"]')"
  expect_yaml "$OWN" '[.jobs | to_entries[] | .key as $job | .value.steps[]? | (.uses // "")
    | select(startswith("actions/cache")) | [$job, split("@")[0]]]' "$(jq -nc '[["dependencies", "actions/cache/restore"],
      ["dependencies", "actions/cache/save"], ["combinations", "actions/cache/restore"], ["defects", "actions/cache/restore"]]')"
  # GitHub finds a cache only with the same paths and the same key.
  expect_steps 'steps | map(select((.uses // "") | startswith("actions/cache")) | .with.path) | unique' '["${{ env.DEPENDENCIES }}"]'
  expect_steps 'using("actions/cache/restore") | map(.with.key) | unique' \
    "[\"android-dependencies-\${{ hashFiles('project/android/**/*.gradle.kts*', 'project/android/gradle/**') }}\"]"
  expect_steps 'using("actions/cache/save") | map(.with.key)' '["${{ steps.cache.outputs.cache-primary-key }}"]'
  # The versions, the plugins, the SDK and the Gradle version are all in these files.
  for file in app/build.gradle.kts.jinja build.gradle.kts.jinja settings.gradle.kts.jinja gradle/quality.gradle.kts \
    gradle/libs.versions.toml.jinja gradle/wrapper/gradle-wrapper.properties; do
    [ -f "$REPO/project/android/$file" ] || fail "no $file: correct the key of the cache"
  done
}

REQ_android_template_9_2_builds_to_fill_the_cache_only_when_it_is_missing() {
  local WORKFLOW="$OWN" workspace; workspace="$(new_project)"
  expect_yaml "$OWN" '.jobs.dependencies.steps | map([.name, .id, .if])' "$(jq -nc --arg missing \
    "\${{ steps.cache.outputs.cache-hit != 'true' }}" '[["Check out the repository", null, null],
      ["Look for the downloaded files", "cache", null], ["Set up the JDK", null, $missing], ["Install Copier", null, $missing],
      ["Take Robolectric from the mirror", null, $missing], ["Download them with a build", null, $missing], ["Save them", null, $missing]]')"
  expect_yaml "$OWN" '.jobs.dependencies.steps[1].with["lookup-only"]' true
  export CALLS="$workspace/calls"
  fake_script "$workspace/tests/android/combination.sh" 0
  run_steps '.jobs.dependencies.steps | map(select(.name == "Download them with a build"))' "$workspace" || fail "the step failed"
  [ "$(cat "$CALLS")" = "combination.sh|navigation-hilt-room" ] || fail "calls: $(cat "$CALLS")"
}

# A cache only saves time: the jobs do the same without it. Every other failure must show.
REQ_android_template_9_2_a_cache_never_fails_a_job() {
  local WORKFLOW="$OWN"
  expect_steps 'steps | map(select(((.uses // "") | startswith("actions/cache")) != (.["continue-on-error"] == true)) | .name)' '[]'
  expect_steps 'steps | map(.with["fail-on-cache-miss"] // empty)' '[]'
  # "continue-on-error" does not stop a step that hangs, which would take the job to its time limit.
  expect_steps 'using("actions/cache/restore") | map(.["timeout-minutes"])' '[5,5,5]'
  expect_steps 'using("actions/cache/save") | map(.["timeout-minutes"])' '[10]'
  expect_yaml "$OWN" '[.jobs[] | select(has("continue-on-error"))]' '[]'
}

# result_of <tests> <changes> <android> <the five jobs of Android>... [<ios> <the four jobs of iOS>...]: runs the job
# "result" on these results. Without the last five, a pull request that changes nothing for iOS. A shared workflow that
# ran says what became of the analysis, $ANDROID_SONAR and $IOS_SONAR, "failed" by default, and whether the scanner was
# started, $ANDROID_SCANNER and $IOS_SCANNER, "started" by default.
result_of() {
  local needs
  [ "$#" -gt 8 ] || set -- "$@" false skipped skipped skipped skipped
  needs="$(jq -nc --arg android "${ANDROID_SONAR-failed}" --arg ios "${IOS_SONAR-failed}" \
    --arg android_scanner "${ANDROID_SCANNER-started}" --arg ios_scanner "${IOS_SCANNER-started}" '$ARGS.positional as $r
    # GitHub gives no output of a job that was skipped.
    | def shared($result; $sonar; $scanner):
        {$result, outputs: (if $result == "skipped" then {} else {$sonar, "sonar-scanner": $scanner} end)};
    {tests: {result: $r[0], outputs: {}},
    changes: {result: $r[1], outputs: ({android: $r[2], ios: $r[8]} | with_entries(select(.value != "")))},
    dependencies: {result: $r[3], outputs: {}}, combinations: {result: $r[4], outputs: {}},
    archive: {result: $r[5], outputs: {}}, "shared-workflow": shared($r[6]; $android; $android_scanner),
    defects: {result: $r[7], outputs: {}}, "ios-combinations": {result: $r[9], outputs: {}},
    "ios-defects": {result: $r[10], outputs: {}}, "ios-archive": {result: $r[11], outputs: {}},
    "ios-shared-workflow": shared($r[12]; $ios; $ios_scanner)}' --args "$@")"
  NEEDS="$needs" WORKFLOW="$OWN" run_steps .jobs.result.steps "$TMP_ROOT" > "$TMP_ROOT/result" 2>&1
}

# The only check that main requires. The name of a skipped matrix job or of a skipped call is not the one it
# has when it runs, and GitHub accepts a skipped check as passed.
REQ_android_template_9_4_gives_a_single_result_to_require() {
  local ok=success no=skipped results bad job
  expect_yaml "$OWN" '.jobs.result | [.name, .if]' "[\"Result\",\"\${{ always() && github.event_name == 'pull_request' }}\"]"
  expect_yaml "$OWN" '(.jobs | keys - ["result"]) - .jobs.result.needs' '[]' # a job left out could fail unseen
  expect_yaml "$OWN" '.jobs.result.steps | map([.uses, .env])' '[[null,{"NEEDS":"${{ toJSON(needs) }}"}]]'

  result_of $ok $ok true $ok $ok $ok $ok $ok || fail "refused when every job succeeded: $(cat "$TMP_ROOT/result")"
  for job in tests changes dependencies combinations archive shared-workflow defects; do
    grep -qxF "$job: success" "$TMP_ROOT/result" || fail "no result of $job: $(cat "$TMP_ROOT/result")"
  done
  result_of $ok $ok false $no $no $no $no $no || fail "refused when nothing had to be built: $(cat "$TMP_ROOT/result")"
  while read -r results; do
    # shellcheck disable=SC2086
    if result_of $results; then fail "accepted: $results"; fi
    grep -q '^defects: ' "$TMP_ROOT/result" || fail "$results: refused without the results: $(cat "$TMP_ROOT/result")"
  done <<< "$ok $ok true $no $no $no $no $no
$ok $ok unknown $no $no $no $no $no
$ok $ok false $no $no $no $no $ok
$ok $ok false $ok $no $no $no $no
$ok $ok true $no $ok $ok $ok $ok
$ok $ok true $ok $ok $ok $no $ok"
  for bad in failure cancelled skipped; do
    for results in "$bad $ok true $ok $ok $ok $ok $ok" "$ok $bad true $ok $ok $ok $ok $ok" \
      "$bad $ok false $no $no $no $no $no" "$ok $bad false $no $no $no $no $no" "$ok $ok true $bad $ok $ok $ok $ok" \
      "$ok $ok true $ok $bad $ok $ok $ok" "$ok $ok true $ok $ok $bad $ok $ok" "$ok $ok true $ok $ok $ok $bad $ok" \
      "$ok $ok true $ok $ok $ok $ok $bad"; do
      # shellcheck disable=SC2086
      if result_of $results; then fail "accepted: $results"; fi
    done
  done
  # "changes" gave no answer.
  if result_of $ok $ok "" $no $no $no $no $no; then fail "accepted without the answer of changes"; fi
  if NEEDS='' WORKFLOW="$OWN" run_steps .jobs.result.steps "$TMP_ROOT" > /dev/null 2>&1; then fail "accepted without results"; fi
}

# The jobs of iOS. They use the functions above.

IOS_ON_A_MAC='ios | with_entries(select(.value["runs-on"] == "xcode-27"))'

REQ_ios_template_9_1_builds_the_four_combinations() {
  local WORKFLOW="$OWN" workspace step='.jobs["ios-combinations"].steps | map(select(.run // "" | contains("combination.sh")))'
  workspace="$(new_project)"
  export CALLS="$workspace/calls"
  fake_script "$workspace/tests/ios/combination.sh" 0
  run_steps "$step" "$workspace" || fail "the step fails, and every combination passes"
  [ "$(cat "$CALLS")" = "combination.sh|base
combination.sh|navigation
combination.sh|swiftdata
combination.sh|navigation-swiftdata" ] || fail "calls: $(cat "$CALLS")"
}

REQ_ios_template_9_1_builds_the_next_combinations_after_a_failure() {
  local WORKFLOW="$OWN" workspace failing step='.jobs["ios-combinations"].steps | map(select(.run // "" | contains("combination.sh")))'
  workspace="$(new_project)"
  export CALLS="$workspace/calls"
  for failing in base swiftdata navigation-swiftdata; do
    : > "$CALLS"
    fake_script "$workspace/tests/ios/combination.sh" "\$([ \"\$1\" != $failing ]; echo \$?)"
    if run_steps "$step" "$workspace"; then fail "the failure of $failing is hidden"; fi
    [ "$(wc -l < "$CALLS" | tr -d ' ')" = 4 ] || fail "after the failure of $failing: $(cat "$CALLS")"
  done
}

REQ_ios_template_9_1_uses_xcode_27_3_on_a_mac() {
  expect_builds 'ios | map_values([.["runs-on"], .["timeout-minutes"]])' "$(jq -nc '{"ios-combinations": ["xcode-27", 90],
    "ios-defects": ["xcode-27", 90], "ios-archive": ["ubuntu-24.04", 10], "ios-shared-workflow": [null, null]}')"
  # In one place. The jobs on Linux do not read it.
  expect_yaml "$OWN" .env.DEVELOPER_DIR '"/Applications/Xcode_27.3.app/Contents/Developer"'
  # A new simulator is slow on this machine, with three processors.
  expect_builds "[$IOS_ON_A_MAC | .[].env] | unique" '[{"CHECK_TEST_TIMEOUT":600}]'
}

# GitHub may keep no log of a job that reaches its own limit: the limits of the long steps must come first, with ten
# minutes for the other steps.
REQ_ios_template_9_1_a_long_step_stops_before_its_job() {
  expect_builds "$IOS_ON_A_MAC | map_values([.steps[] | select(has(\"timeout-minutes\")) | [.name, .[\"timeout-minutes\"]]])" \
    "$(jq -nc '{"ios-combinations": [["Install the iOS version of Xcode", 35], ["Generate the projects and check them", 45]],
      "ios-defects": [["Install the iOS version of Xcode", 35], ["Check that each defect is refused", 45]]}')"
  expect_builds "[$IOS_ON_A_MAC | .[] | .[\"timeout-minutes\"] - ([.steps[][\"timeout-minutes\"] // 0] | add)]" '[10,10]'
}

# The scripts keep the output of a check until it ends. Without this, a run that is stopped would not say where it was.
REQ_ios_template_9_1_shows_what_is_running() {
  local directory script out; directory="$(new_project)"
  for script in combination defects; do
    grep -qx 'show_progress' "$REPO/tests/ios/$script.sh" || fail "$script.sh does not show its progress"
  done
  cp "$REPO/tests/lib.sh" "$directory/lib.sh"
  cat > "$directory/x.sh" <<'SCRIPT'
#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
show_progress
echo "$TMP_ROOT"
bash -c 'tail -f /dev/null & sleep 3; kill $!' > /dev/null 2>&1
SCRIPT
  # The pipe would stay open for 60 seconds if something were left behind.
  SECONDS=0
  out="$(PROGRESS_INTERVAL=1 bash "$directory/x.sh" 2>&1 | cat)" || fail "status of the script: $out"
  [ "$SECONDS" -lt 20 ] || fail "ended after $SECONDS seconds"
  printf '%s\n' "$out" | grep -qE '^ +[0-9:]{8} tail -f /dev/null \(load [0-9]' || fail "no line for the running command: $out"
  ! printf '%s\n' "$out" | sed 1d | grep -vE '^ +[0-9:]{8} ' || fail "another line: $out"
  [ ! -e "$(printf '%s\n' "$out" | sed -n 1p)" ] || fail "the temporary directory is still there"
}

REQ_ios_template_9_1_prepares_the_tools_of_the_builds() {
  local WORKFLOW="$OWN" workspace job; workspace="$(new_project)"
  expect_builds '.jobs["ios-combinations"].steps | map(.name)' "$(jq -nc '["Check out the repository", "Install Copier",
    "Install the iOS version of Xcode", "Show the versions", "Generate the projects and check them"]')"
  expect_builds '.jobs["ios-defects"].steps | map(.name)' "$(jq -nc '["Check out the repository", "Set up Python", "Install Copier",
    "Install the security tools", "Install the iOS version of Xcode", "Show the versions", "Check that each defect is refused"]')"
  # The default Python of the image is too new for ci/install-security-tools.sh.
  expect_builds '[ios[] | .steps[]? | select(.uses // "" | startswith("actions/setup-python@")) | .with]' '[{"python-version":"3.12"}]'

  export CALLS="$workspace/calls" RUNNER_TEMP="$TMP_ROOT/runner temp" GITHUB_PATH="$workspace/github path" COPIER_VERSION=9.19.3
  fake_script "$workspace/ci/install-security-tools.sh" 0
  fake_script "$workspace/tests/ios/install-ios.sh" 0
  fake_script "$workspace/project/ios/scripts/check.sh" 0
  fake_script "$workspace/bin/pipx" 0
  for job in ios-combinations ios-defects; do
    PATH="$workspace/bin:$PATH" run_steps ".jobs[\"$job\"].steps[:-1] | map(select(.run))" "$workspace" || fail "$job: a step failed"
  done
  [ "$(cat "$CALLS")" = "pipx|install|copier==9.19.3
install-ios.sh
check.sh|env
pipx|install|copier==9.19.3
install-security-tools.sh|$RUNNER_TEMP/security-tools
install-ios.sh
check.sh|env" ] || fail "calls: $(cat "$CALLS")"
  [ "$(cat "$GITHUB_PATH")" = "$RUNNER_TEMP/security-tools/bin" ] || fail "path: $(cat "$GITHUB_PATH")"
}

# install_ios <versions that are there> <versions that the first download adds> <the second one>: runs install-ios.sh with an
# Xcode that has the SDK of iOS 27.3. DOWNLOADS is then the number of downloads, and OUT the output. "late" at the end of a
# version: the simulators only see it when the script has waited three times. IOS_SIMCTL replaces the answer of simctl.
install_ios() {
  local workspace status=0; workspace="$(new_project)"
  export IOS_STATE="$workspace"
  printf '%s\n' "$1" > "$workspace/0"; printf '%s\n' "$2" > "$workspace/1"; printf '%s\n' "$3" > "$workspace/2"
  echo 0 > "$workspace/downloads"; : > "$workspace/waits"
  mkdir "$workspace/bin"
  cat > "$workspace/bin/xcrun" <<'FAKE'
#!/usr/bin/env bash
case "$*" in
  "--sdk iphoneos --show-sdk-version") echo 27.3 ;;
  "simctl list runtimes --json")
    if [ -n "${IOS_SIMCTL:-}" ]; then eval "$IOS_SIMCTL"; exit; fi
    late="$([ "$(wc -l < "$IOS_STATE/waits")" -ge 3 ] || echo yes)"
    i=0
    while [ "$i" -le "$(cat "$IOS_STATE/downloads")" ]; do [ ! -f "$IOS_STATE/$i" ] || cat "$IOS_STATE/$i"; i=$((i + 1)); done |
      jq -Rn --arg late "$late" '{runtimes: [inputs | select(. != "") | split(" ") | select(.[2] != "late" or $late == "")
        | {platform: .[0], version: .[1], isAvailable: (.[2] != "unavailable")}]}' ;;
  *) echo "unexpected: xcrun $*" >&2; exit 64 ;;
esac
FAKE
  cat > "$workspace/bin/xcodebuild" <<'FAKE'
#!/usr/bin/env bash
[ "$*" = "-downloadPlatform iOS" ] || { echo "unexpected: xcodebuild $*" >&2; exit 64; }
echo $(($(cat "$IOS_STATE/downloads") + 1)) > "$IOS_STATE/downloads"
[ -n "$(cat "$IOS_STATE/$(cat "$IOS_STATE/downloads")")" ]
FAKE
  printf '#!/usr/bin/env bash\necho "$1" >> "$IOS_STATE/waits"\n' > "$workspace/bin/sleep"
  chmod +x "$workspace/bin/"*
  PATH="$workspace/bin:$PATH" "$REPO/tests/ios/install-ios.sh" > "$workspace/output" 2>&1 || status=$?
  DOWNLOADS="$(cat "$workspace/downloads")"
  WAITED="$(awk '{ s += $1 } END { print s + 0 }' "$workspace/waits")"
  OUT="$(cat "$workspace/output")"
  return "$status"
}

expect_said() { case "$OUT" in *"$1"*) ;; *) fail "the output does not say \"$1\": $OUT" ;; esac; }

# Xcode builds an application for a device only when the iOS version of its SDK is installed for the simulator too.
REQ_ios_template_9_1_installs_the_ios_version_of_xcode() {
  local there
  for there in "iOS 27.3" "iOS 27.3.1" "iOS 27.2
iOS 27.3"; do
    install_ios "$there" "" "" || fail "with $there: $OUT"
    [ "$DOWNLOADS" = 0 ] || fail "with $there: $DOWNLOADS downloads"
  done
  for there in "" "iOS 27.2" "tvOS 27.3" "iOS 27.30" "iOS 27.3 unavailable"; do
    install_ios "$there" "iOS 27.3" "" || fail "with $there: $OUT"
    [ "$DOWNLOADS" = 1 ] || fail "with $there: $DOWNLOADS downloads"
  done
}

REQ_ios_template_9_1_waits_for_the_simulators_to_see_a_download() {
  install_ios "iOS 27.2" "iOS 27.3 late" "" || fail "refused: $OUT"
  [ "$DOWNLOADS" = 1 ] || fail "$DOWNLOADS downloads"
}

REQ_ios_template_9_1_tries_a_second_download() {
  install_ios "iOS 27.2" "" "iOS 27.3" || fail "after a failed download: $OUT"
  [ "$DOWNLOADS|$WAITED" = "2|0" ] || fail "after a failed download: $DOWNLOADS downloads, waited $WAITED seconds"
  install_ios "iOS 27.2" "tvOS 27.3" "iOS 27.3" || fail "after a download that the simulators do not see: $OUT"
  [ "$DOWNLOADS" = 2 ] || fail "after a download that the simulators do not see: $DOWNLOADS downloads"
  if install_ios "iOS 27.2" "tvOS 27.3" "tvOS 27.3"; then fail "accepted without iOS 27.3"; fi
  expect_said "iOS 27.3 could not be installed"
  # Two downloads of 15 minutes and these waits must end within the 35 minutes of the step.
  [ "$DOWNLOADS" = 2 ] && [ "$WAITED" -ge 60 ] && [ "$WAITED" -le 300 ] || fail "$DOWNLOADS downloads, waited $WAITED seconds"
}

# Not knowing what is installed is no reason to download gigabytes.
REQ_ios_template_9_1_downloads_nothing_when_the_versions_are_unknown() {
  local answer directory
  for answer in "echo broken service >&2; exit 1" "echo not JSON" "echo '{}'" true; do
    if IOS_SIMCTL="$answer" install_ios "iOS 27.3" "iOS 27.3" ""; then fail "accepted: $answer"; fi
    [ "$DOWNLOADS" = 0 ] || fail "$answer: $DOWNLOADS downloads"
    expect_said "cannot list the iOS versions"
  done
  if IOS_SIMCTL="echo broken service >&2; exit 1" install_ios "" "" ""; then fail "accepted"; fi
  expect_said "broken service"
  # Without jq.
  directory="$(new_project)"; fake_script "$directory/xcrun" 0; ln -s "$(command -v bash)" "$directory/bash"
  if OUT="$(CALLS="$directory/calls" PATH="$directory" "$BASH" "$REPO/tests/ios/install-ios.sh" 2>&1)"; then fail "accepted without jq"; fi
  expect_said "jq is missing"
}

REQ_ios_template_9_2_runs_the_shared_workflow_of_the_pull_request() {
  expect_builds '[ios[] | select(has("uses")) | [.uses, .with.artifact, .needs]]' \
    '[["./.github/workflows/ios-quality.yml","generated-ios-project",["changes","ios-archive"]]]'
  # Two artifacts of one run cannot have the same name.
  expect_builds "[ios[] | .steps[]? | select(.uses // \"\" | startswith(\"actions/upload-artifact@\"))
    | .with | [.name, .path, .[\"if-no-files-found\"]]]" '[["generated-ios-project","${{ runner.temp }}/project.tar","error"]]'
}

REQ_ios_template_9_2_archives_a_project_with_the_two_features() { # needs Copier
  local workspace feature file; workspace="$(new_project)"
  export RUNNER_TEMP="$TMP_ROOT/runner temp of ios"; mkdir -p "$RUNNER_TEMP/artifact"
  WORKFLOW="$OWN" run_steps '.jobs["ios-archive"].steps | map(select(.name == "Generate the project"))' "$REPO" ||
    fail "the archive could not be made"
  # What the shared workflow does with it.
  mv "$RUNNER_TEMP/project.tar" "$RUNNER_TEMP/artifact/"
  WORKFLOW="$IOS" run_steps 'running("project.tar")' "$workspace" || fail "the archive could not be unpacked"
  for feature in "platform: ios" "navigation: true" "swiftdata: true"; do
    grep -qxF "$feature" "$workspace/project/.copier-answers.yml" || fail "no $feature"
  done
  for file in .harness .githooks/pre-push CLAUDE.md .claude/settings.json; do
    git -C "$workspace/project" cat-file -e "HEAD:$file" || fail "$file is not in the commit"
  done
  [ -x "$workspace/project/scripts/check.sh" ] || fail "the check script is not executable"
  [ "$(git -C "$workspace/project" status --porcelain 2>&1)" = "" ] || fail "the project is not a clean repository"
}

REQ_ios_template_9_3_plants_the_defects() {
  expect_builds '.jobs["ios-defects"].steps[-1].run' '"tests/ios/defects.sh"'
  expect_builds '[ios[] | ., .steps[]? | select(has("continue-on-error"))]' '[]'
}

REQ_ios_template_9_4_builds_only_the_platform_that_changes() {
  isolate_git
  local file repository value; repository="$(new_project)"; git_repo "$repository"
  for file in project/ios/README.md.jinja "project/ios/a b/é.swift" ci/ios-security.sh .github/workflows/ios-quality.yml \
    templates/ios-setup.sh templates/ios.settings.json tests/ios/defects.sh \
    ci/stored-coverage.sh; do
    expect_changed ios "$repository" "$file"
  done
  for file in ci/security-lib.sh ci/install-security-tools.sh ci/mobsfscan-accepted.txt .github/workflows/ci.yml \
    templates/lib.sh templates/install-claude-md.sh tests/changed.sh ci/sonar.sh ci/sonar-settings.jq \
    ci/install-sonar-scanner.sh; do
    expect_changed both "$repository" "$file"
  done
  for file in templates/web-setup.sh templates/web.settings.json tests/changed.sh.bak tests/ios-setup.test.sh \
    docs/project/ios/x x/ci/y; do
    expect_changed none "$repository" "$file"
  done
  # Two files, one for each platform.
  git -C "$repository" switch -q -c feat/both main
  mkdir -p "$repository/project/ios" "$repository/project/android"
  echo a > "$repository/project/ios/a"; echo a > "$repository/project/android/a"; commit_all "$repository" "Change both"
  value="$(changed "$repository" main HEAD)"
  [ "$value" = both ] || fail "a file for each platform: $value"

  expect_builds 'ios | keys' '["ios-archive","ios-combinations","ios-defects","ios-shared-workflow"]'
  expect_yaml "$OWN" '.jobs | keys | map(select(startswith("ios-") | not))' \
    '["archive","changes","combinations","defects","dependencies","result","shared-workflow","tests"]'
  expect_builds '[ios[] | [.needs] | flatten | index("changes") | type] | unique' '["number"]'
}

REQ_ios_template_9_4_builds_when_the_changes_are_unknown() {
  expect_builds "[ios[] | .if | startswith(\"\${{ !cancelled() && needs.changes.outputs.ios != 'false'\")] | unique" '[true]'
  local value
  for value in true ""; do
    expect_jobs pull_request false "$value" "changes ios-archive ios-combinations ios-defects ios-shared-workflow result tests"
    # As for Android, a commit on main runs the shared workflow only.
    expect_jobs push false "$value" "changes ios-archive ios-shared-workflow"
  done
  expect_jobs pull_request true true "archive changes combinations defects dependencies ios-archive ios-combinations ios-defects ios-shared-workflow result shared-workflow tests"
}

REQ_ios_template_9_4_gives_a_single_result_for_both_platforms() {
  local ok=success no=skipped results bad job android_built android_skipped
  android_built="$ok $ok true $ok $ok $ok $ok $ok"; android_skipped="$ok $ok false $no $no $no $no $no"
  # shellcheck disable=SC2086
  for results in "$android_built true $ok $ok $ok $ok" "$android_skipped true $ok $ok $ok $ok" \
    "$android_built false $no $no $no $no" "$android_skipped false $no $no $no $no"; do
    result_of $results || fail "refused: $results: $(cat "$TMP_ROOT/result")"
    for job in ios-combinations ios-defects ios-archive ios-shared-workflow; do
      grep -q "^$job: " "$TMP_ROOT/result" || fail "no result of $job: $(cat "$TMP_ROOT/result")"
    done
  done
  for bad in failure cancelled skipped; do
    for results in "true $bad $ok $ok $ok" "true $ok $bad $ok $ok" "true $ok $ok $bad $ok" "true $ok $ok $ok $bad" \
      "false $ok $no $no $no" "false $bad $no $no $ok" "true $no $no $no $no" "unknown $no $no $no $no"; do
      # shellcheck disable=SC2086
      if result_of $android_built $results; then fail "accepted: $android_built $results"; fi
      # shellcheck disable=SC2086
      if result_of $android_skipped $results; then fail "accepted: $android_skipped $results"; fi
    done
  done
  # The jobs of Android were skipped, and only iOS did not change.
  # shellcheck disable=SC2086
  if result_of $ok $ok true $no $no $no $no $no false $no $no $no $no; then fail "accepted without the jobs of Android"; fi
  # "changes" gave no answer for iOS.
  # shellcheck disable=SC2086
  if result_of $android_built "" $no $no $no $no; then fail "accepted without the answer for iOS"; fi
}

# Sonar in the CI of this repository.

# fake_combination <workspace> <platform>: a script that writes the combination and $SONAR in $CALLS
fake_combination() {
  mkdir -p "$1/tests/$2"
  printf '#!/usr/bin/env bash\necho "$1|${SONAR:-}" >> "$CALLS"\n' > "$1/tests/$2/combination.sh"
  chmod +x "$1/tests/$2/combination.sh"
}

# In a project, a scanner that cannot be installed only gives a warning. The analysis then ends with "failed", which is
# what the job "Result" waits for: it could not tell.
REQ_sonar_7_3_installs_and_starts_the_real_scanner() {
  local WORKFLOW="$OWN" workspace scanner step='.jobs.tests.steps | map(select(.name == "Install the Sonar scanner"))'
  workspace="$(new_project)"
  export CALLS="$workspace/calls" RUNNER_TEMP="$workspace/runner temp"
  scanner="$RUNNER_TEMP/sonar-scanner/bin/sonar-scanner"
  expect_yaml "$OWN" "$step | map(.[\"continue-on-error\"])" '[null]'
  fake_script "$workspace/ci/install-sonar-scanner.sh" 0; fake_script "$scanner" 0
  run_steps "$step" "$workspace" || fail "the step failed"
  [ "$(cat "$CALLS")" = "install-sonar-scanner.sh|$RUNNER_TEMP/sonar-scanner
sonar-scanner|--version" ] || fail "calls: $(cat "$CALLS")"
  fake_script "$scanner" 1
  if run_steps "$step" "$workspace"; then fail "accepted a scanner that does not start"; fi
  fake_script "$workspace/ci/install-sonar-scanner.sh" 1; fake_script "$scanner" 0
  if run_steps "$step" "$workspace"; then fail "accepted a scanner that was not installed"; fi
}

# The coverage needs libraries that a build without Sonar does not download.
REQ_android_template_9_2_downloads_what_the_coverage_needs() {
  local WORKFLOW="$OWN" workspace; workspace="$(new_project)"
  export CALLS="$workspace/calls"
  fake_combination "$workspace" android
  run_steps '.jobs.dependencies.steps | map(select(.name == "Download them with a build"))' "$workspace" || fail "the step failed"
  [ "$(cat "$CALLS")" = "navigation-hilt-room|server" ] || fail "calls: $(cat "$CALLS")"
}

REQ_sonar_8_2_builds_projects_with_sonar() {
  local WORKFLOW="$OWN" workspace; workspace="$(new_project)"
  expect_yaml "$OWN" '.jobs.combinations.strategy.matrix.include | map(select(.sonar) | [.combination, .sonar])' \
    '[["navigation-room","server"]]'
  # The step of Android gives $SONAR to the script: see REQ_android_template_9_2_builds_the_eight_combinations.
  export CALLS="$workspace/calls"
  fake_combination "$workspace" ios
  run_steps '.jobs["ios-combinations"].steps | map(select(.run // "" | contains("combination.sh")))' "$workspace" ||
    fail "the step failed"
  [ "$(cat "$CALLS")" = "base|
navigation|
swiftdata|
navigation-swiftdata|cloud" ] || fail "calls: $(cat "$CALLS")"
}

REQ_sonar_8_3_checks_a_sonar_that_does_not_answer() {
  local ok=success no=skipped value android_built ios_built
  expect_yaml "$OWN" '[.jobs[] | select(has("uses")) | .with | [.["sonar-address"], .["sonar-project-key"]]]' \
    '[["http://127.0.0.1:1","example_my-app"],["http://127.0.0.1:1","example_my-app"]]'

  android_built="$ok $ok true $ok $ok $ok $ok $ok"; ios_built="$ok $ok false $no $no $no $no $no true $ok $ok $ok $ok"
  # "sent" is impossible. The two others tell that the analysis was not tried.
  # shellcheck disable=SC2086
  for value in "" skipped sent; do
    if ANDROID_SONAR="$value" result_of $android_built; then fail "Android: accepted with \"$value\""; fi
    grep -q "^shared-workflow: .*Sonar.*\"$value\"" "$TMP_ROOT/result" || fail "Android, \"$value\": $(cat "$TMP_ROOT/result")"
    if IOS_SONAR="$value" result_of $ios_built; then fail "iOS: accepted with \"$value\""; fi
    grep -q "^ios-shared-workflow: .*Sonar.*\"$value\"" "$TMP_ROOT/result" || fail "iOS, \"$value\": $(cat "$TMP_ROOT/result")"
    # A platform that does not change has no analysis.
    IOS_SONAR="$value" result_of $android_built || fail "refused for the analysis of iOS, which was skipped"
    ANDROID_SONAR="$value" result_of $ios_built || fail "refused for the analysis of Android, which was skipped"
  done
  # "failed" without the scanner: the reports are missing, for example, which a project would not see either.
  # shellcheck disable=SC2086
  {
    if ANDROID_SCANNER="" result_of $android_built; then fail "Android: accepted without the scanner"; fi
    grep -q '^shared-workflow: .*scanner' "$TMP_ROOT/result" || fail "Android: $(cat "$TMP_ROOT/result")"
    if IOS_SCANNER="" result_of $ios_built; then fail "iOS: accepted without the scanner"; fi
    grep -q '^ios-shared-workflow: .*scanner' "$TMP_ROOT/result" || fail "iOS: $(cat "$TMP_ROOT/result")"
    IOS_SCANNER="" result_of $android_built || fail "refused for the scanner of iOS, which was skipped"
    ANDROID_SCANNER="" result_of $ios_built || fail "refused for the scanner of Android, which was skipped"
  }
}

REQ_sonar_8_3_archives_projects_with_sonar() { # needs Copier
  local platform job answer project
  for platform in android ios; do
    case "$platform" in android) job=archive answer=server ;; ios) job=ios-archive answer=cloud ;; esac
    export RUNNER_TEMP="$TMP_ROOT/runner temp of sonar $platform"; mkdir -p "$RUNNER_TEMP"
    WORKFLOW="$OWN" run_steps ".jobs[\"$job\"].steps | map(select(.name == \"Generate the project\"))" "$REPO" ||
      fail "$platform: the archive could not be made"
    project="$RUNNER_TEMP/project"
    grep -qxF "sonar: $answer" "$project/.copier-answers.yml" || fail "$platform: no Sonar in the answers"
    git -C "$project" cat-file -e HEAD:sonar-project.properties || fail "$platform: Sonar is not chosen"
  done
}

run_case REQ_android_template_5_2_runs_the_full_check_on_linux
run_case REQ_android_template_5_2_prepares_the_tools_of_the_check
run_case REQ_android_template_5_2_waits_for_a_repository_that_refuses
run_case REQ_android_template_5_2_runs_the_steps_in_order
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
run_case REQ_android_template_5_13_puts_the_mirror_in_place_before_gradle
run_case REQ_android_template_5_13_asks_the_mirror_for_robolectric_only
run_case REQ_ios_template_5_2_runs_the_lint_on_linux
run_case REQ_ios_template_5_2_runs_the_steps_in_order
run_case REQ_ios_template_5_2_checks_the_calling_project_or_the_one_of_an_artifact
run_case REQ_ios_template_5_2_unpacks_the_project_of_an_artifact
run_case REQ_ios_template_5_3_runs_the_security_script_of_the_same_commit
run_case REQ_ios_template_5_4_checks_security_after_a_failed_lint
run_case REQ_ios_template_5_4_uses_the_installed_tools_when_one_cannot_be_installed
run_case REQ_ios_template_5_10_pins_the_actions_of_the_android_workflow
run_case REQ_ios_template_5_11_needs_no_secret_and_reads_only
run_case REQ_ios_template_5_11_runs_no_text_of_the_caller
run_case REQ_ios_template_5_12_leaves_the_concurrency_to_the_caller
run_case REQ_ios_template_5_14_says_what_was_not_checked
run_case REQ_sonar_2_1_analyses_main_after_the_checks
run_case REQ_sonar_2_2_analyses_the_pull_requests_of_ios
run_case REQ_sonar_2_3_analyses_no_pull_request_of_android
run_case REQ_sonar_2_4_analyses_nothing_after_a_failed_check
run_case REQ_sonar_1_3_does_nothing_without_sonar
run_case REQ_sonar_3_2_cannot_fail_the_job
run_case REQ_sonar_7_1_gives_the_token_to_one_step
run_case REQ_sonar_7_2_keeps_no_report_of_sonar
run_case REQ_sonar_7_4_declares_every_secret_optional
run_case REQ_sonar_7_5_reads_the_contents_only
run_case REQ_sonar_8_3_refuses_the_test_address_without_an_artifact
run_case REQ_sonar_8_3_forces_the_analysis_with_the_test_address
run_case REQ_sonar_8_3_fails_at_an_address_that_does_not_answer
run_case REQ_sonar_7_4_passes_without_a_connection
run_case REQ_sonar_8_3_gives_the_result_to_the_caller
run_case REQ_ios_template_1_10_gives_the_history_to_the_tests
run_case REQ_android_template_9_1_runs_the_tests_on_pull_requests
run_case REQ_android_template_9_1_installs_the_tools_of_the_tests
run_case REQ_android_template_9_1_a_missing_tool_fails_the_tests_in_ci
run_case REQ_android_template_9_1_gives_nothing_to_a_pull_request
run_case REQ_android_template_9_2_builds_the_eight_combinations
run_case REQ_android_template_9_2_prepares_the_tools_of_the_builds
run_case REQ_android_template_9_2_downloads_the_dependencies_once
run_case REQ_android_template_9_2_builds_to_fill_the_cache_only_when_it_is_missing
run_case REQ_android_template_9_2_a_cache_never_fails_a_job
run_case REQ_android_template_9_3_runs_the_shared_workflow_of_the_pull_request
run_case REQ_android_template_9_4_builds_nothing_for_other_changes
run_case REQ_android_template_9_4_reads_only_what_the_pull_request_changes
run_case REQ_android_template_9_4_builds_when_the_changes_are_unknown
run_case REQ_android_template_9_4_builds_on_main_only_what_saves_a_cache
run_case REQ_android_template_9_4_gives_a_single_result_to_require
run_case REQ_ios_template_9_1_builds_the_four_combinations
run_case REQ_ios_template_9_1_builds_the_next_combinations_after_a_failure
run_case REQ_ios_template_9_1_uses_xcode_27_3_on_a_mac
run_case REQ_ios_template_9_1_prepares_the_tools_of_the_builds
run_case REQ_ios_template_9_1_installs_the_ios_version_of_xcode
run_case REQ_ios_template_9_1_waits_for_the_simulators_to_see_a_download
run_case REQ_ios_template_9_1_tries_a_second_download
run_case REQ_ios_template_9_1_downloads_nothing_when_the_versions_are_unknown
run_case REQ_ios_template_9_1_a_long_step_stops_before_its_job
run_case REQ_ios_template_9_1_shows_what_is_running
run_case REQ_ios_template_9_2_runs_the_shared_workflow_of_the_pull_request
run_case REQ_ios_template_9_3_plants_the_defects
run_case REQ_ios_template_9_4_builds_only_the_platform_that_changes
run_case REQ_ios_template_9_4_builds_when_the_changes_are_unknown
run_case REQ_ios_template_9_4_gives_a_single_result_for_both_platforms
run_case REQ_sonar_7_3_installs_and_starts_the_real_scanner
run_case REQ_android_template_9_2_downloads_what_the_coverage_needs
run_case REQ_sonar_8_2_builds_projects_with_sonar
run_case REQ_sonar_8_3_checks_a_sonar_that_does_not_answer
need_copier
run_case REQ_android_template_5_12_uses_linux_runners_only
run_case REQ_ios_template_5_13_uses_linux_runners_only
run_case REQ_sonar_7_4_declares_what_the_projects_give
run_case REQ_android_template_9_1_cancels_the_previous_run_of_the_pull_request
run_case REQ_android_template_9_3_archives_a_project_with_the_three_features
run_case REQ_ios_template_9_2_archives_a_project_with_the_two_features
run_case REQ_sonar_8_3_archives_projects_with_sonar
finish
