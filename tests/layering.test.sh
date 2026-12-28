#!/usr/bin/env bash
# The plugin and the dotfiles serve every kind of project: they must not name
# the tooling of the project templates.
. "$(dirname "$0")/lib.sh"

references() { # references <dir>: lines that name the template tooling
  grep -rniE 'copier|project/(ios|android)' "$1" 2>/dev/null || true
}

REQ_quality_hooks_6_1_detector_finds_a_planted_reference() {
  local d; d="$(new_project)"; echo 'run copier update' > "$d/x.md"; echo 'see project/ios/' > "$d/y.sh"
  [ "$(references "$d" | wc -l | tr -d ' ')" = 2 ] || fail "the detector missed a reference"
}

REQ_quality_hooks_6_1_plugin_and_dotfiles_do_not_name_the_template() {
  local out; out="$(references "$REPO/plugins"; references "$REPO/dotfiles")"
  [ -z "$out" ] || fail "$out"
}

run_case REQ_quality_hooks_6_1_detector_finds_a_planted_reference
run_case REQ_quality_hooks_6_1_plugin_and_dotfiles_do_not_name_the_template
finish
