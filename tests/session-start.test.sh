#!/usr/bin/env bash
# Tests for the SessionStart hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/session-start.sh"
ADR_WARNING='no ADR records'

context() { # context <project dir>: the additionalContext the hook injects
  echo '{}' | CLAUDE_PROJECT_DIR="$1" "$HOOK" | jq -r '.hookSpecificOutput.additionalContext'
}

warns_when_claude_md_lacks_marker() {
  local p; p="$(new_project)"
  touch "$p/.harness"; echo "# cc-sdd" > "$p/CLAUDE.md"
  local ctx; ctx="$(context "$p")"
  printf '%s' "$ctx" | grep -qF 'install-claude-md.sh' || fail "no warning about CLAUDE.md"
  ! printf '%s' "$ctx" | grep 'install-claude-md.sh' | grep -qi 'kiro' || fail "CLAUDE.md warning mentions kiro"
}

warns_when_claude_md_missing() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -qF 'install-claude-md.sh' || fail "no warning about CLAUDE.md"
}

silent_about_claude_md_when_marker_present() {
  local p; p="$(new_project)"
  touch "$p/.harness"; printf '%s\n# Project\n' "$MARKER" > "$p/CLAUDE.md"
  local ctx; ctx="$(context "$p")"
  [ -n "$ctx" ] || fail "hook produced no context"
  ! printf '%s' "$ctx" | grep -qF 'install-claude-md.sh' || fail "unexpected warning"
}

silent_without_harness_marker() {
  local p; p="$(new_project)"
  echo "# cc-sdd" > "$p/CLAUDE.md"
  local out; out="$(echo '{}' | CLAUDE_PROJECT_DIR="$p" "$HOOK")" || fail "hook exited $?"
  [ -z "$out" ] || fail "hook printed output outside a harness project"
}

workflow_names_spec_paths() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  local ctx; ctx="$(context "$p")"
  printf '%s' "$ctx" | grep -qF 'docs/specs/<feature>/design.md' || fail "workflow does not name design.md"
  printf '%s' "$ctx" | grep -qF 'docs/specs/<feature>/plan.md' || fail "workflow does not name plan.md"
  printf '%s' "$ctx" | grep -qF 'docs/specs/<feature>/ui/' || fail "workflow does not name ui/"
}

workflow_has_no_cc_sdd_commands() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  local ctx; ctx="$(context "$p")"
  ! printf '%s' "$ctx" | grep -qiE 'cc-sdd|kiro|legacy|requirements\.md|tasks\.md' || fail "context mentions a removed name: $(printf '%s' "$ctx" | grep -iE 'cc-sdd|kiro|legacy|requirements\.md|tasks\.md')"
}

workflow_requires_adr_at_end_of_brainstorming() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -Eq 'end of brainstorming.*ADR' \
    || fail "workflow does not ask for ADRs at the end of brainstorming"
}

silent_about_the_current_template() {
  local p ctx; p="$(new_project)"
  touch "$p/.harness"; cp "$REPO/templates/project.CLAUDE.md" "$p/CLAUDE.md"
  ctx="$(context "$p")"
  [ -n "$ctx" ] || fail "hook produced no context"
  ! printf '%s' "$ctx" | grep -qF 'install-claude-md.sh' || fail "the current template was reported outdated"
}

counts_criteria_from_design_md() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  cat > "$p/docs/specs/login/design.md" <<'MD'
## Requirements
#### Acceptance Criteria
1. When the user submits valid credentials, the system shall open a session.
2. If the password is wrong, then the system shall show an error.
MD
  context "$p" | grep -qF 'login (2 criteria)' || fail "criteria not counted from design.md"
}

counts_design_md_only() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  cat > "$p/docs/specs/login/requirements.md" <<'MD'
#### Acceptance Criteria
1. When a, the system shall b.
2. When c, the system shall d.
3. When e, the system shall f.
MD
  cat > "$p/docs/specs/login/design.md" <<'MD'
#### Acceptance Criteria
1. When g, the system shall h.
MD
  context "$p" | grep -qF 'login (1 criteria)' || fail "count not taken from design.md only"
}

counts_nothing_from_requirements_md() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  cat > "$p/docs/specs/login/requirements.md" <<'MD'
#### Acceptance Criteria
1. When a, the system shall b.
MD
  context "$p" | grep -qF 'login (0 criteria)' || fail "requirements.md was counted"
}

warns_when_new_design_exists_without_adr() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  echo "# Design" > "$p/docs/specs/login/design.md"
  context "$p" | grep -F "$ADR_WARNING" | grep -qF 'design.md' || fail "warning does not name design.md"
}

silent_about_superpowers_dir() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/superpowers/specs"
  echo "# Design" > "$p/docs/superpowers/specs/2026-01-01-x-design.md"
  local ctx; ctx="$(context "$p")"
  ! printf '%s' "$ctx" | grep -qF "$ADR_WARNING" || fail "unexpected ADR warning"
  printf '%s' "$ctx" | grep -qF 'Current specs: none yet' || fail "docs/superpowers counted as specs"
}

workflow_names_subagent_execution() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  local ctx; ctx="$(context "$p")"
  printf '%s' "$ctx" | grep -qF 'subagent-driven-development' || fail "workflow does not name subagent-driven-development"
  ! printf '%s' "$ctx" | grep -qF 'executing-plans' || fail "workflow still mentions executing-plans"
}

blocking_rules_list_main_session_and_main_branch() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  local ctx; ctx="$(context "$p")"
  printf '%s' "$ctx" | grep -qF 'main session' || fail "blocking rules do not mention the main session"
  printf '%s' "$ctx" | grep -qF 'main or master' || fail "blocking rules do not mention main or master"
}

silent_about_adrs_with_only_a_roadmap_or_a_brief() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/steering" "$p/docs/specs/login" "$p/docs/adr"
  echo "# Roadmap" > "$p/docs/steering/roadmap.md"
  echo "# Brief" > "$p/docs/specs/login/brief.md"
  context "$p" | grep -qF "$ADR_WARNING" && fail "unexpected ADR warning"
  return 0
}

warns_when_design_exists_without_adr() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/my feature"
  echo "# Design" > "$p/docs/specs/my feature/design.md"
  context "$p" | grep -qF "$ADR_WARNING" || fail "no warning about missing ADRs"
}

silent_about_adrs_when_one_exists() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login" "$p/docs/adr"
  echo "# Design" > "$p/docs/specs/login/design.md"
  echo "# ADR" > "$p/docs/adr/0001-native-only.md"
  local ctx; ctx="$(context "$p")"
  [ -n "$ctx" ] || fail "hook produced no context"
  ! printf '%s' "$ctx" | grep -qF "$ADR_WARNING" || fail "unexpected warning"
}

silent_about_adrs_before_any_decision_document() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs" "$p/docs/adr"
  local ctx; ctx="$(context "$p")"
  [ -n "$ctx" ] || fail "hook produced no context"
  ! printf '%s' "$ctx" | grep -qF "$ADR_WARNING" || fail "unexpected warning"
}

run_case workflow_names_spec_paths
run_case workflow_has_no_cc_sdd_commands
run_case workflow_requires_adr_at_end_of_brainstorming
run_case counts_criteria_from_design_md
run_case counts_design_md_only
run_case counts_nothing_from_requirements_md
run_case warns_when_new_design_exists_without_adr
run_case silent_about_superpowers_dir
run_case workflow_names_subagent_execution
run_case blocking_rules_list_main_session_and_main_branch
run_case silent_about_adrs_with_only_a_roadmap_or_a_brief
run_case warns_when_design_exists_without_adr
run_case silent_about_adrs_when_one_exists
run_case silent_about_adrs_before_any_decision_document
run_case warns_when_claude_md_lacks_marker
run_case warns_when_claude_md_missing
run_case silent_about_the_current_template
run_case silent_about_claude_md_when_marker_present
run_case silent_without_harness_marker
counts_only_real_criteria_in_design_md() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  cat > "$p/docs/specs/login/design.md" <<'MD'
## Requirements

#### Acceptance Criteria

1. When a, the system shall b.

## Design

The screen satisfies [REQ-login-1.1].
| [REQ-login-1.1] | note |
- [REQ-login-1.1] A list item in the design.

```markdown
#### Acceptance Criteria
1. When fenced, the system shall not count.
```
MD
  context "$p" | grep -qF 'login (1 criteria)' || fail "wrong count: $(context "$p" | grep 'Current specs')"
}

counts_a_marked_req_line_in_requirements_section() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/login"
  printf '## Requirements\n\n- [REQ-login-1.1] The system shall work.\n' > "$p/docs/specs/login/design.md"
  context "$p" | grep -qF 'login (1 criteria)' || fail "marked line not counted"
}

run_case counts_only_real_criteria_in_design_md
run_case counts_a_marked_req_line_in_requirements_section

pre_push_project() { # a harness git repository with a .githooks/pre-push file
  local p; p="$(new_harness_project)"; git_repo "$p"
  mkdir "$p/.githooks"; touch "$p/.githooks/pre-push"
  printf '%s' "$p"
}

pre_push_warning() { context "$1" | grep -F '.githooks/pre-push is not active'; } # the warning line, if any

assert_warns_about_other_hooks() { # assert_warns_about_other_hooks <project> <the hooks in use>
  local w; w="$(pre_push_warning "$1")" || fail "no warning"
  printf '%s' "$w" | grep -qF "$2" || fail "does not name $2: $w"
  printf '%s' "$w" | grep -qF 'git config core.hooksPath .githooks' || fail "does not name the command: $w"
  printf '%s' "$w" | grep -qF 'turns those hooks off' || fail "does not say what the command does: $w"
  printf '%s' "$w" | grep -qF 'call .githooks/pre-push from' || fail "gives no other way: $w"
}

REQ_quality_hooks_4_9_warns_when_the_hooks_path_is_not_set() {
  isolate_git
  local p want; p="$(pre_push_project)"         # git init leaves only .sample files
  mkdir -p "$p/.git/hooks/lib"; touch "$p/.git/hooks/pre-commit.sample"
  want='- .githooks/pre-push is not active in this clone: tell the user to run `git config core.hooksPath .githooks`.'
  [ "$(pre_push_warning "$p")" = "$want" ] || fail "warning: $(pre_push_warning "$p")"
}

REQ_quality_hooks_4_9_says_when_another_hooks_path_is_in_use() {
  isolate_git
  local p; p="$(pre_push_project)"
  git -C "$p" config core.hooksPath .husky/_
  assert_warns_about_other_hooks "$p" "core.hooksPath is '.husky/_'"
  git -C "$p" config core.hooksPath ""
  assert_warns_about_other_hooks "$p" "core.hooksPath is ''"
}

REQ_quality_hooks_4_9_says_when_the_repository_has_active_hooks() {
  isolate_git
  local p; p="$(pre_push_project)"
  mkdir -p "$p/.git/hooks"; touch "$p/.git/hooks/post-commit"
  assert_warns_about_other_hooks "$p" "$p/.git/hooks"
}

REQ_quality_hooks_4_9_is_silent_when_the_hooks_path_resolves_to_githooks() {
  isolate_git
  local p v; p="$(pre_push_project)"
  ln -s "$p" "$TMP_ROOT/link.$$"
  for v in ./.githooks .githooks/ "$p/.githooks" "$TMP_ROOT/link.$$/.githooks"; do
    git -C "$p" config core.hooksPath "$v"
    ! context "$p" | grep -qF 'core.hooksPath' || fail "unexpected warning for $v"
  done
}

REQ_quality_hooks_4_9_is_silent_when_the_hooks_path_is_set() {
  isolate_git
  local p; p="$(pre_push_project)"
  git -C "$p" config core.hooksPath .githooks
  ! context "$p" | grep -qF 'core.hooksPath' || fail "unexpected warning"
}

REQ_quality_hooks_4_9_is_silent_without_a_pre_push_file() {
  isolate_git
  local p; p="$(new_harness_project)"; git_repo "$p"
  ! context "$p" | grep -qF 'core.hooksPath' || fail "unexpected warning"
}

REQ_quality_hooks_4_9_is_silent_outside_a_git_repository() {
  isolate_git
  local p; p="$(new_harness_project)"
  mkdir "$p/.githooks"; touch "$p/.githooks/pre-push"
  ! context "$p" | grep -qF 'core.hooksPath' || fail "unexpected warning"
}

REQ_quality_hooks_4_9_names_the_check_script_when_it_exists() {
  isolate_git
  local p; p="$(new_harness_project)"
  ! context "$p" | grep -qF 'scripts/check.sh fast' || fail "check script named without one"
  fake_check "$p"
  context "$p" | grep -qF 'scripts/check.sh fast' || fail "check script not named"
}

run_case REQ_quality_hooks_4_9_warns_when_the_hooks_path_is_not_set
run_case REQ_quality_hooks_4_9_says_when_another_hooks_path_is_in_use
run_case REQ_quality_hooks_4_9_says_when_the_repository_has_active_hooks
run_case REQ_quality_hooks_4_9_is_silent_when_the_hooks_path_resolves_to_githooks
run_case REQ_quality_hooks_4_9_is_silent_when_the_hooks_path_is_set
run_case REQ_quality_hooks_4_9_is_silent_without_a_pre_push_file
run_case REQ_quality_hooks_4_9_is_silent_outside_a_git_repository
run_case REQ_quality_hooks_4_9_names_the_check_script_when_it_exists
finish
