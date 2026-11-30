#!/usr/bin/env bash
# Tests for the CLAUDE.md warning of the SessionStart hook.
. "$(dirname "$0")/lib.sh"

HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/session-start.sh"

context() { # context <project dir>: the additionalContext the hook injects
  echo '{}' | CLAUDE_PROJECT_DIR="$1" "$HOOK" | jq -r '.hookSpecificOutput.additionalContext'
}

warns_when_claude_md_lacks_marker() {
  local p; p="$(new_project)"
  touch "$p/.harness"; echo "# cc-sdd" > "$p/CLAUDE.md"
  context "$p" | grep -qF 'install-claude-md.sh' || fail "no warning about CLAUDE.md"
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

workflow_names_discovery() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -qF '/kiro-discovery' || fail "workflow does not mention /kiro-discovery"
}

workflow_requires_adr_after_discovery_and_design() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -Eq 'after /kiro-discovery and after each /kiro-spec-design.*ADR' \
    || fail "workflow does not ask for ADRs after discovery and design"
}

workflow_places_ui_design_before_technical_design() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -Eq 'UI design.*after .*requirements.*before /kiro-spec-design' \
    || fail "workflow does not place UI design between requirements and design"
}

workflow_limits_brainstorming_to_work_without_a_spec() {
  local p; p="$(new_project)"
  touch "$p/.harness"
  context "$p" | grep -F 'brainstorming' | grep -qF 'not covered by a cc-sdd spec' \
    || fail "workflow does not limit brainstorming to work not covered by a cc-sdd spec"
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

ADR_WARNING='no ADR records'

warns_when_roadmap_exists_without_adr() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/steering" "$p/docs/adr"
  echo "# Roadmap" > "$p/docs/steering/roadmap.md"
  context "$p" | grep -qF "$ADR_WARNING" || fail "no warning about missing ADRs"
}

warns_when_design_exists_without_adr() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/specs/my feature"
  echo "# Design" > "$p/docs/specs/my feature/design.md"
  context "$p" | grep -qF "$ADR_WARNING" || fail "no warning about missing ADRs"
}

silent_about_adrs_when_one_exists() {
  local p; p="$(new_project)"
  touch "$p/.harness"; mkdir -p "$p/docs/steering" "$p/docs/adr"
  echo "# Roadmap" > "$p/docs/steering/roadmap.md"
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

run_case workflow_names_discovery
run_case workflow_places_ui_design_before_technical_design
run_case workflow_limits_brainstorming_to_work_without_a_spec
run_case workflow_names_subagent_execution
run_case blocking_rules_list_main_session_and_main_branch
run_case workflow_requires_adr_after_discovery_and_design
run_case warns_when_roadmap_exists_without_adr
run_case warns_when_design_exists_without_adr
run_case silent_about_adrs_when_one_exists
run_case silent_about_adrs_before_any_decision_document
run_case warns_when_claude_md_lacks_marker
run_case warns_when_claude_md_missing
run_case silent_about_claude_md_when_marker_present
run_case silent_without_harness_marker
finish
