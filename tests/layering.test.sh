#!/usr/bin/env bash
# The plugin and the dotfiles serve every kind of project: they must not name
# the tooling of the project templates.
. "$(dirname "$0")/lib.sh"

references() { # references <repository> <dir>...: lines of its tracked files that name the template tooling
  local status=0 repo="$1"; shift
  git -C "$repo" grep -niE 'copier|project/(ios|android)' -- "$@" || status=$?
  [ "$status" -le 1 ] || echo "git grep failed with status $status in $repo" # 1: nothing found
}

REQ_quality_hooks_6_1_detector_finds_a_planted_reference() {
  isolate_git
  local d; d="$(new_project)"; git_repo "$d"; mkdir "$d/dotfiles" "$d/docs"
  echo 'dotfiles/settings.generated.json' > "$d/.gitignore"
  echo 'run copier update' > "$d/dotfiles/x.md"; echo 'see project/ios/' > "$d/dotfiles/y.sh"
  echo 'copier' > "$d/docs/z.md"                # outside the searched directory
  echo 'copier' > "$d/dotfiles/settings.generated.json"   # personal settings, ignored by git
  git -C "$d" add -A
  [ "$(references "$d" dotfiles | cut -d: -f1 | tr '\n' ' ')" = "dotfiles/x.md dotfiles/y.sh " ] \
    || fail "found: $(references "$d" dotfiles)"
}

REQ_quality_hooks_6_1_plugin_and_dotfiles_do_not_name_the_template() {
  local out; out="$(references "$REPO" plugins dotfiles)"
  [ -z "$out" ] || fail "$out"
}

run_case REQ_quality_hooks_6_1_detector_finds_a_planted_reference
run_case REQ_quality_hooks_6_1_plugin_and_dotfiles_do_not_name_the_template
finish
