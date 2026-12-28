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

# Features specified with cc-sdd skip superpowers brainstorming: both produce a
# design document, and two of them drift apart.
limits_brainstorming() { # limits_brainstorming <file>
  grep -F 'brainstorming' "$REPO/$1" | grep -qF 'not covered by a cc-sdd spec' \
    || fail "$1: does not limit brainstorming to work not covered by a cc-sdd spec"
}

readme_limits_brainstorming() { limits_brainstorming README.md; }
global_rules_limit_brainstorming() { limits_brainstorming dotfiles/CLAUDE.md; }
project_template_limits_brainstorming() { limits_brainstorming templates/project.CLAUDE.md; }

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

# The skills and plugin metadata no longer depend on cc-sdd.
ears_skill_has_no_cc_sdd() {
  ! grep -qiE 'cc-sdd|kiro' "$REPO/plugins/harness-sdlc/skills/ears-spec/SKILL.md" || fail "ears-spec skill still names cc-sdd or kiro"
}
ears_skill_names_design_md() {
  grep -qF 'docs/specs/<feature>/design.md' "$REPO/plugins/harness-sdlc/skills/ears-spec/SKILL.md" || fail "ears-spec skill does not name design.md"
}
adr_skill_triggers_at_end_of_brainstorming() {
  grep -qF 'end of brainstorming' "$REPO/plugins/harness-sdlc/skills/adr/SKILL.md" || fail "adr skill has no end-of-brainstorming trigger"
}
plugin_json_has_no_cc_sdd() {
  local j="$REPO/plugins/harness-sdlc/.claude-plugin/plugin.json"
  ! grep -qF 'cc-sdd' "$j" || fail "plugin.json still names cc-sdd"
  [ "$(jq -r .version "$j")" = "0.4.0" ] || fail "plugin.json version is not 0.4.0"
}

run_case readme_limits_brainstorming
run_case global_rules_limit_brainstorming
run_case project_template_limits_brainstorming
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
run_case adr_skill_triggers_at_end_of_brainstorming
run_case plugin_json_has_no_cc_sdd
finish
