#!/usr/bin/env bash
# The workflow is described in several files. Check that each of them lists the
# UI design step between requirements and design, so they do not drift apart.
. "$(dirname "$0")/lib.sh"

row() { grep -n "$2" "$1" | head -n 1 | cut -d: -f1; } # row <file> <regex>: line number

ui_design_between() { # ui_design_between <file>
  local f="$REPO/$1" req ui des
  req="$(row "$f" '^| Requirements')"
  ui="$(row "$f" '^| UI design')"
  des="$(row "$f" '^| Design')"
  [ -n "$req" ] && [ -n "$des" ] || fail "$1: requirements or design row not found"
  [ -n "$ui" ] || fail "$1: no UI design row"
  [ "$req" -lt "$ui" ] && [ "$ui" -lt "$des" ] || fail "$1: UI design row is not between requirements and design"
  grep -qF 'docs/specs/<feature>/ui/' "$f" || fail "$1: does not say where the screens are kept"
}

readme_lists_ui_design() { ui_design_between README.md; }
global_rules_list_ui_design() { ui_design_between dotfiles/CLAUDE.md; }
project_template_lists_ui_design() { ui_design_between templates/project.CLAUDE.md; }

# Documents never go under superpowers' own directory.
forbids_superpowers_dir() { # forbids_superpowers_dir <file>
  grep -F 'docs/superpowers/' "$REPO/$1" | grep -qi 'never' \
    || fail "$1: does not forbid docs/superpowers/"
}
project_template_forbids_superpowers_dir() { forbids_superpowers_dir templates/project.CLAUDE.md; }
readme_forbids_superpowers_dir() { forbids_superpowers_dir README.md; }
global_rules_forbid_superpowers_dir() { forbids_superpowers_dir dotfiles/CLAUDE.md; }

names_spec_paths() { # names_spec_paths <file>
  local p
  for p in 'docs/specs/<feature>/design.md' 'docs/specs/<feature>/plan.md' 'docs/specs/<feature>/ui/'; do
    grep -qF "$p" "$REPO/$1" || fail "$1: does not name $p"
  done
}
readme_names_spec_paths() { names_spec_paths README.md; }
global_rules_name_spec_paths() { names_spec_paths dotfiles/CLAUDE.md; }

# The ADR rule sits at the end of brainstorming, on a prose line (not a table row).
requires_adr_at_end_of_brainstorming() { # requires_adr_at_end_of_brainstorming <file>
  grep -v '^|' "$REPO/$1" | grep -F 'end of brainstorming' | grep -qF 'ADR' \
    || fail "$1: does not put the ADR rule at the end of brainstorming"
}
readme_requires_adr_at_end_of_brainstorming() { requires_adr_at_end_of_brainstorming README.md; }
global_rules_require_adr_at_end_of_brainstorming() { requires_adr_at_end_of_brainstorming dotfiles/CLAUDE.md; }

has_no_cc_sdd() { # has_no_cc_sdd <file>
  ! grep -qiE 'cc-sdd|kiro|requirements\.md|tasks\.md' "$REPO/$1" || fail "$1: still names cc-sdd, kiro, requirements.md or tasks.md"
}
readme_has_no_cc_sdd() { has_no_cc_sdd README.md; }
global_rules_have_no_cc_sdd() { has_no_cc_sdd dotfiles/CLAUDE.md; }
project_template_has_no_cc_sdd() { has_no_cc_sdd templates/project.CLAUDE.md; }

repo_claude_md_has_no_cc_sdd() {
  ! grep -q 'cc-sdd' "$REPO/CLAUDE.md" || fail "repo CLAUDE.md still names cc-sdd"
}

# docs/steering/ holds project-specific guidance and is read in every project.
project_template_reads_steering_everywhere() {
  local f="$REPO/templates/project.CLAUDE.md"
  grep -F 'docs/steering/' "$f" | grep -qi 'relevant' \
    || fail "project template: no general rule to load relevant docs/steering/ files"
  sed '/^## Paths/,/^## Language/!d' "$f" | grep -qF 'docs/steering/' \
    || fail "project template: Paths does not list docs/steering/"
  grep -F 'visual language' "$f" | grep -qF 'docs/steering/' \
    || fail "project template: UI rule does not record the shared visual language in docs/steering/"
  return 0
}

# Execution goes through subagents only: no inline executing-plans, the main
# session plans and dispatches, and commits happen on a feature branch.
no_executing_plans() { # no_executing_plans <file>
  ! grep -qF 'executing-plans' "$REPO/$1" || fail "$1: still mentions executing-plans"
}

requires_subagents() { # requires_subagents <file>
  grep -qF 'subagent-driven-development' "$REPO/$1" || fail "$1: does not name subagent-driven-development"
  grep -qF 'main session' "$REPO/$1" || fail "$1: does not say what the main session does"
}

feature_branch_commits() { # feature_branch_commits <file>
  grep -F 'feature branch' "$REPO/$1" | grep -qF 'commit'     || fail "$1: does not allow commits on a feature branch"
}

no_executing_plans_README() { no_executing_plans README.md; }
no_executing_plans_global_rules() { no_executing_plans dotfiles/CLAUDE.md; }
no_executing_plans_project_template() { no_executing_plans templates/project.CLAUDE.md; }
requires_subagents_README() { requires_subagents README.md; }
requires_subagents_global_rules() { requires_subagents dotfiles/CLAUDE.md; }
requires_subagents_project_template() { requires_subagents templates/project.CLAUDE.md; }
feature_branch_commits_README() { feature_branch_commits README.md; }
feature_branch_commits_global_rules() { feature_branch_commits dotfiles/CLAUDE.md; }
feature_branch_commits_project_template() { feature_branch_commits templates/project.CLAUDE.md; }

# The skills and plugin metadata do not name cc-sdd.
ears_skill_has_no_cc_sdd() {
  ! grep -qiE 'cc-sdd|kiro|legacy|requirements\.md' "$REPO/plugins/harness-sdlc/skills/ears-spec/SKILL.md" || fail "ears-spec skill still names cc-sdd, kiro, legacy or requirements.md"
}
ears_skill_names_design_md() {
  grep -qF 'docs/specs/<feature>/design.md' "$REPO/plugins/harness-sdlc/skills/ears-spec/SKILL.md" || fail "ears-spec skill does not name design.md"
}
adr_template_names_design_md() {
  local t="$REPO/plugins/harness-sdlc/skills/adr/template.md"
  grep -qF 'docs/specs/<feature>/design.md' "$t" || fail "adr template does not name design.md"
  ! grep -qF 'requirements.md' "$t" || fail "adr template still names requirements.md"
}
adr_skill_triggers_at_end_of_brainstorming() {
  grep -qF 'end of brainstorming' "$REPO/plugins/harness-sdlc/skills/adr/SKILL.md" || fail "adr skill has no end-of-brainstorming trigger"
}
plugin_json_has_no_cc_sdd() {
  local j="$REPO/plugins/harness-sdlc/.claude-plugin/plugin.json"
  ! grep -qF 'cc-sdd' "$j" || fail "plugin.json still names cc-sdd"
}
plugin_version_is_0_6_1() {
  [ "$(jq -r .version "$REPO/plugins/harness-sdlc/.claude-plugin/plugin.json")" = "0.6.1" ] \
    || fail "plugin.json version is not 0.6.1"
}

# The check script, the pre-push hook and the GitHub marketplace.
readme_documents_the_check_script() {
  local s; for s in 'scripts/check.sh format' 'scripts/check.sh fast' 'scripts/check.sh full' \
    'format-file.sh' 'check-fast.sh' 'templates/android-setup.sh' '.githooks/pre-push' \
    'claude plugin marketplace add OlivierGuillet/sdlc-harness' 'claude --plugin-dir plugins/harness-sdlc'; do
    grep -qF "$s" "$REPO/README.md" || fail "README does not name: $s"
  done
  ! grep -qF 'HARNESS_ROOT' "$REPO/README.md" || fail "README still names HARNESS_ROOT"
}
rules_name_the_check_script_and_the_push_rule() { # rules_name_the_check_script_and_the_push_rule <file>
  grep -qF 'scripts/check.sh' "$REPO/$1" || fail "$1: no check script rule"
  grep -F -- '--no-verify' "$REPO/$1" | grep -qi 'never' || fail "$1: no rule against --no-verify"
  grep -qi 'pull request' "$REPO/$1" || fail "$1: does not send main through pull requests"
}
global_rules_name_the_check_script_and_the_push_rule() { rules_name_the_check_script_and_the_push_rule dotfiles/CLAUDE.md; }
project_template_names_the_check_script_and_the_push_rule() { rules_name_the_check_script_and_the_push_rule templates/project.CLAUDE.md; }

# The Android template and its release. No pipe from readme_section to "grep -q", which leaves at the first match: awk would
# fail when it still has something to write, and the pipe with it.
README="$REPO/README.md" # a case gives another one
readme_section() { # readme_section <title>: the lines under this heading, up to the next one of its level or above
  awk -v title="$1" '
    /^##+ / { level = index($0, " ") - 1
      if (inside && level <= inside) inside = 0
      if (substr($0, level + 2) == title) inside = level }
    inside' "$README"
}
docs_describe_the_android_template() {
  local title option options text section
  for title in 'Create an Android project' 'The shared Android workflow' 'Release'; do
    [ -n "$(readme_section "$title")" ] || fail "README has no section: $title"
  done
  options="$("$REPO/new-project.sh" --help | sed -n 's/^  \(--[a-z-]*\).*/\1/p')"
  printf '%s\n' "$options" | grep -qxF -e '--name' || fail "cannot read the options of new-project.sh: $options"
  section="$(readme_section 'Create an Android project')"
  for option in $options; do
    grep -qE -e "$option([^a-z-]|\$)" <<< "$section" || fail "README does not name the option $option"
  done
  grep -qF 'copier update' <<< "$section" || fail "README does not say how to update a project"
  section="$(readme_section 'Release')"
  for text in 'vX.Y.Z' 'git push origin main:v1' 'no other tag' 'Protect `main`' 'Protect `v1`' \
    'do not require a pull request' 'first release'; do
    grep -qiF -e "$text" <<< "$section" || fail "README, Release: does not say: $text"
  done
}

# The iOS template. The options and the scripts are read from the code, so that a new one must be documented.
section_says() { # section_says <title> <text> ...: the section holds each text
  local title="$1" text section; shift
  section="$(readme_section "$title")"
  [ -n "$section" ] || fail "README has no section: $title"
  for text in "$@"; do
    grep -qF -e "$text" <<< "$section" || fail "README, $title: does not say: $text"
  done
}
# In a section larger than the buffer of a pipe: a reader that leaves at the first match would stop awk, and "pipefail"
# would then refuse a text that is there.
finds_a_text_at_the_start_of_a_long_section() {
  README="$TMP_ROOT/long.md"
  { printf '## Long\n\nthe text\n'; seq 1 100000; printf '\n## Next\n\nanother text\n'; } > "$README"
  section_says 'Long' 'the text' '100000'
  if (section_says 'Long' 'another text') > /dev/null; then fail "found a text of another section"; fi
}
docs_describe_the_ios_template() {
  local option options file script
  options="$("$REPO/new-project.sh" --help | sed -n 's/^  \(--[a-z-]*\).*/\1/p')"
  printf '%s\n' "$options" | grep -qxF -e '--min-ios' || fail "cannot read the options of new-project.sh: $options"
  for option in $options; do
    case "$option" in --min-sdk | --template | --template-ref | --help) continue ;; esac # not of iOS, or for tests
    section_says 'Create an iOS project' "\`$option"
  done
  section_says 'Create an iOS project' '--platform ios' '`navigation`' '`swiftdata`' 'xcodebuild -downloadPlatform iOS'
  # v1.1.0 offers iOS.
  ! grep -qF -e 'Until that tag exists' -e 'Copier refuses `--platform ios`' "$REPO/README.md" ||
    fail "README says that the template does not offer iOS yet"
  section_says 'What runs where' '`Harness tests`' 'CHECK_TEST_TIMEOUT' 'GitHub does not build' 'Dependabot' \
    '--no-verify' 'scripts/check.sh fast' 'not exactly the pushed commit' 'git config core.hooksPath .githooks'
  section_says 'Update an iOS project' 'copier update' 'templates/ios-setup.sh' 'pre-push hook' \
    'before v1.1.1' 'Swift package' 'into comments' 'without a conflict'
  for file in scripts/check.sh .swift-format .swiftlint.yml .github/workflows/ci.yml .github/dependabot.yml .copier-answers.yml; do
    section_says 'Update an iOS project' "\`$file\`"
  done
  section_says 'The shared iOS workflow' 'ios-quality.yml' '@v1' 'scripts/check.sh lint'
  section_says 'The pre-push hook' 'CHECK_PUSHED_COMMITS'
  for script in "$REPO"/tests/ios/*.sh; do section_says 'Tests' "tests/ios/${script##*/}"; done
  section_says 'Raise the version of SwiftLint' 'SWIFTLINT_VERSION' 'project/ios/scripts/check.sh' 'tests/ios/combination.sh'
  section_says 'Raise the version of Xcode in the CI' 'DEVELOPER_DIR' '.github/workflows/ci.yml'
  section_says 'Release' 'project/ios/' 'ios-quality.yml'
}

# Sonar. The commands of the keychain and the settings that the CI ignores are read from the code.
docs_describe_sonar() {
  local command commands name names
  section_says 'Sonar' connect-sonar.sh 'never blocks' SonarQube\ Cloud 'pull request' 'copier update --defaults --data sonar='
  section_says 'What each platform shows' 'each commit on `main`' 'each pull request to `main`' detekt 'Not analysed' \
    duplication complexity '`refs/harness/coverage/`'
  section_says 'Prepare Sonar once' 'user token' administrator 'reach' certificate 'the key of your organization' \
    'Sonar way comprehensive' '50,000 lines' 'the whole organization' 'one year' '--check' \
    'signed in with GitHub' '"Custom"' 'expiration'
  commands="$("$REPO/connect-sonar.sh" --help | sed -n 's/^ *\(security add-generic-password .*\)/\1/p')"
  [ "$(printf '%s\n' "$commands" | grep -c .)" = 4 ] || fail "cannot read the commands of connect-sonar.sh: $commands"
  while IFS= read -r command; do section_says 'Prepare Sonar once' "$command"; done <<< "$commands"
  section_says 'Connect a project' '--sonar' 'copier update --defaults --data sonar=server' 'sonar=cloud' \
    'templates/ios-setup.sh .' 'connect-sonar.sh .' '9.12' 'first analysis' 'the last 30 days' \
    'gh auth login' '`--local`' 'gh repo create' 'CLAUDE.md.bak-'
  section_says 'Read the result of a run' 'quality gate' '10 minutes' 'Dependabot' 'scripts/store-coverage.sh' \
    'The stored coverage could not be read'
  section_says 'The coverage of an iOS project' 'scripts/store-coverage.sh' '90 days' 'git push --dry-run' '--no-verify' '0 %'
  section_says 'Settings of a project' sonar-project.properties sonar.exclusions sonar.coverage.exclusions '`${…}`'
  names="$(sed -n '/def moves_the_analysis:/,/;$/p' "$REPO/ci/sonar.sh" |
    sed -n -e 's/.*sonar\\\\\.(//' -e '/host/,$p' | tr '|()' '\n' | tr -d ' \\' | grep -E '^[a-z][A-Za-z.]*$')"
  printf '%s\n' "$names" | grep -qxF qualitygate && printf '%s\n' "$names" | grep -qxF host.url ||
    fail "cannot read the settings that ci/sonar.sh ignores: $names"
  for name in $names; do section_says 'Settings of a project' "\`sonar.$name"; done
  section_says 'Settings of a project' '`http.*`' '`https.*`'
  section_says 'Replace a token' ./connect-sonar.sh harness-sonar-cloud-token revoke 'The administrator token of the server' 'expire'
  section_says 'Turn Sonar off' 'copier update --defaults --data sonar=none' 'gh secret delete SONAR_TOKEN'
  section_says 'Raise the version of the Sonar scanner' ci/install-sonar-scanner.sh SONAR_SCANNER .sha256 tests/sonar-analysis.test.sh
  section_says 'The pre-push hook' scripts/store-coverage.sh
  section_says 'Update an iOS project' '`scripts/store-coverage.sh`'
  section_says 'Tests' 'SONAR=server' 'SONAR=cloud'
  ! grep -qF 'The workflow needs no secret and' "$REPO/README.md" || fail "README says that the workflow needs no secret"
}

# The command of "Turn Sonar off" that deletes the stored coverages, run on a local repository.
docs_delete_the_stored_coverages() {
  local command remote="$TMP_ROOT/remote.git" project="$TMP_ROOT/clone" name references
  isolate_git; export GIT_ALLOW_PROTOCOL=file
  command="$(readme_section 'Turn Sonar off' | grep '^git ls-remote .*refs/harness/coverage')" || fail "README has no such command"
  git init -q --bare -b main "$remote"; git_repo "$project"
  git -C "$project" remote add origin "$remote"
  mkdir "$project/.githooks"; cp "$REPO/templates/githooks/pre-push" "$project/.githooks/"
  git -C "$project" config core.hooksPath .githooks
  # git ls-remote looks for its pattern at the end of the names: it also lists the branch and the tag named like ours.
  for name in heads/main tags/v1 heads/refs/harness/coverage/x tags/refs/harness/coverage/x \
    harness/coverage/20270101T000000Z-aa harness/coverage/20270102T000000Z-bb; do
    git -C "$remote" fetch -q "$project" "main:refs/$name"
  done
  # Twice: the second time, there is none. Without "pipefail", as in a terminal: grep then finds nothing.
  for name in first second; do
    (set +o pipefail; cd "$project" && eval "$command") > "$TMP_ROOT/log" 2>&1 < /dev/null || fail "$name time: $(cat "$TMP_ROOT/log")"
    references="$(git -C "$remote" for-each-ref --format='%(refname)')"
    [ "$references" = "refs/heads/main
refs/heads/refs/harness/coverage/x
refs/tags/refs/harness/coverage/x
refs/tags/v1" ] || fail "$name time: $references, $(cat "$TMP_ROOT/log")"
  done
  [ ! -s "$TMP_ROOT/log" ] || fail "without a coverage: $(cat "$TMP_ROOT/log")"
}

run_case project_template_forbids_superpowers_dir
run_case readme_forbids_superpowers_dir
run_case global_rules_forbid_superpowers_dir
run_case readme_names_spec_paths
run_case global_rules_name_spec_paths
run_case readme_requires_adr_at_end_of_brainstorming
run_case global_rules_require_adr_at_end_of_brainstorming
run_case readme_has_no_cc_sdd
run_case global_rules_have_no_cc_sdd
run_case project_template_has_no_cc_sdd
run_case repo_claude_md_has_no_cc_sdd
run_case project_template_reads_steering_everywhere
run_case readme_lists_ui_design
run_case global_rules_list_ui_design
run_case project_template_lists_ui_design
run_case no_executing_plans_README
run_case no_executing_plans_global_rules
run_case no_executing_plans_project_template
run_case requires_subagents_README
run_case requires_subagents_global_rules
run_case requires_subagents_project_template
run_case feature_branch_commits_README
run_case feature_branch_commits_global_rules
run_case feature_branch_commits_project_template
run_case ears_skill_has_no_cc_sdd
run_case ears_skill_names_design_md
run_case adr_template_names_design_md
run_case adr_skill_triggers_at_end_of_brainstorming
run_case plugin_json_has_no_cc_sdd
run_case plugin_version_is_0_6_1
run_case readme_documents_the_check_script
run_case global_rules_name_the_check_script_and_the_push_rule
run_case project_template_names_the_check_script_and_the_push_rule
run_case finds_a_text_at_the_start_of_a_long_section
run_case docs_describe_the_android_template
run_case docs_describe_the_ios_template
run_case docs_describe_sonar
run_case docs_delete_the_stored_coverages
finish
