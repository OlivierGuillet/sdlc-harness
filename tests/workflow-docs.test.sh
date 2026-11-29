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

run_case readme_limits_brainstorming
run_case global_rules_limit_brainstorming
run_case project_template_limits_brainstorming
run_case readme_lists_ui_design
run_case global_rules_list_ui_design
run_case project_template_lists_ui_design
finish
