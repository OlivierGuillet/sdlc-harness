#!/usr/bin/env bash
# Tests for the pre-push hook installed by the three setup scripts.
. "$(dirname "$0")/lib.sh"

# Isolate git from the user's global and system configuration.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

SOURCE="$REPO/templates/githooks/pre-push"
SCRIPTS="ios-setup.sh web-setup.sh android-setup.sh"
STUB="$TMP_ROOT/stub-bin"
mkdir -p "$STUB"
printf '#!/bin/sh\nexit 1\n' > "$STUB/xcrun"
chmod +x "$STUB/xcrun"

setup() { # setup <script name> <project dir>: sets OUT and STATUS
  STATUS=0; OUT="$(PATH="$STUB:$PATH" "$REPO/templates/$1" "$2" </dev/null 2>&1)" || STATUS=$?
}
hooks_path() { git -C "$1" config --get core.hooksPath || true; }
has_backup() { compgen -G "$1/.githooks/pre-push.bak-*" >/dev/null; }

REQ_quality_hooks_4_5_installs_the_hook_and_sets_the_hooks_path() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS: $OUT"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook missing or different"
    [ -x "$p/.githooks/pre-push" ] || fail "$s: hook is not executable"
    [ "$(hooks_path "$p")" = ".githooks" ] || fail "$s: core.hooksPath is '$(hooks_path "$p")'"
  done
}

REQ_quality_hooks_4_5_second_run_changes_nothing() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    setup "$s" "$p"; setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: second run exit status $STATUS"
    has_backup "$p" && fail "$s: second run left a backup"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook changed"
    [ "$(hooks_path "$p")" = ".githooks" ] || fail "$s: core.hooksPath changed"
    printf '%s' "$OUT" | grep -qF "up to date: .githooks/pre-push" || fail "$s: no 'up to date' line: $OUT"
  done
}

REQ_quality_hooks_4_6_leaves_another_hooks_path_alone() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    git -C "$p" config core.hooksPath .husky
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$p/.githooks" ] || fail "$s: .githooks was created"
    [ "$(hooks_path "$p")" = ".husky" ] || fail "$s: core.hooksPath is '$(hooks_path "$p")'"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning"
    printf '%s' "$OUT" | grep -qF "templates/githooks/pre-push" || fail "$s: warning does not name the source"
  done
}

REQ_quality_hooks_4_6_leaves_a_global_hooks_path_alone() {
  local s p g
  g="$TMP_ROOT/global.gitconfig"
  printf '[core]\n\thooksPath = /elsewhere/hooks\n' > "$g"
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    STATUS=0; OUT="$(GIT_CONFIG_GLOBAL="$g" PATH="$STUB:$PATH" "$REPO/templates/$s" "$p" </dev/null 2>&1)" || STATUS=$?
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$p/.githooks" ] || fail "$s: .githooks was created"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning"
    [ -z "$(git -C "$p" config --local --get core.hooksPath || true)" ] || fail "$s: wrote the local configuration"
  done
}

REQ_quality_hooks_4_6_skips_a_subdirectory_of_a_repository() {
  local s r
  for s in $SCRIPTS; do
    r="$(new_project)"; git_repo "$r"; mkdir "$r/app"
    setup "$s" "$r/app"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$r/app/.githooks" ] || fail "$s: .githooks was created"
    [ -z "$(hooks_path "$r/app")" ] || fail "$s: core.hooksPath was set"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning"
  done
}

REQ_quality_hooks_4_7_backs_up_a_different_pre_push() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    mkdir "$p/.githooks"; printf '# mine\n' > "$p/.githooks/pre-push"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    grep -qx '# mine' "$p"/.githooks/pre-push.bak-* || fail "$s: no faithful backup"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not replaced"
    grep -qxF '.githooks/pre-push.bak-*' "$p/.gitignore" || fail "$s: backup not git-ignored"
  done
}

REQ_quality_hooks_4_7_makes_the_replaced_hook_executable() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    mkdir "$p/.githooks"; printf '# mine\n' > "$p/.githooks/pre-push"; chmod -x "$p/.githooks/pre-push"
    setup "$s" "$p"
    [ -x "$p/.githooks/pre-push" ] || fail "$s: hook is not executable"
  done
}

REQ_quality_hooks_4_7_replaces_a_symlink_not_its_target() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    mkdir "$p/.githooks"; printf '# other hook\n' > "$p/.githooks/pre-commit"
    ln -s pre-commit "$p/.githooks/pre-push"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ "$(cat "$p/.githooks/pre-commit")" = "# other hook" ] || fail "$s: the link target was overwritten"
    [ ! -L "$p/.githooks/pre-push" ] || fail "$s: pre-push is still a link"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not installed"
    grep -qx '# other hook' "$p"/.githooks/pre-push.bak-* || fail "$s: the backup lost the content"
  done
}

REQ_quality_hooks_4_7_replaces_a_dangling_symlink() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    mkdir "$p/.githooks"; ln -s missing-target "$p/.githooks/pre-push"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS: $OUT"
    [ ! -L "$p/.githooks/pre-push" ] && cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not installed"
    [ -L "$(ls "$p"/.githooks/pre-push.bak-* | head -n 1)" ] || fail "$s: the link was not kept as backup"
    [ -f "$p/CLAUDE.md" ] || fail "$s: setup stopped before CLAUDE.md"
  done
}

REQ_quality_hooks_4_7_replaces_a_read_only_pre_push() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    mkdir "$p/.githooks"; printf '# mine\n' > "$p/.githooks/pre-push"; chmod 444 "$p/.githooks/pre-push"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS: $OUT"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not installed"
    grep -qx '# mine' "$p"/.githooks/pre-push.bak-* || fail "$s: no backup"
    [ -f "$p/CLAUDE.md" ] || fail "$s: setup stopped before CLAUDE.md"
  done
}

REQ_quality_hooks_4_10_skips_a_repository_git_cannot_read() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    printf '[core\n' > "$p/.git/config"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$p/.githooks" ] || fail "$s: .githooks was created"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning: $OUT"
  done
}

REQ_quality_hooks_4_6_treats_an_empty_hooks_path_as_set() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    git -C "$p" config core.hooksPath ""
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$p/.githooks" ] || fail "$s: .githooks was created"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning: $OUT"
  done
}

REQ_quality_hooks_4_8_installs_the_file_outside_git() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook missing"
    [ -x "$p/.githooks/pre-push" ] || fail "$s: hook is not executable"
    printf '%s' "$OUT" | grep -qF "git config core.hooksPath .githooks" || fail "$s: no next step: $OUT"
  done
}

REQ_quality_hooks_4_10_leaves_existing_git_hooks_alone() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    printf '#!/bin/sh\n' > "$p/.git/hooks/pre-push"; chmod +x "$p/.git/hooks/pre-push"
    setup "$s" "$p"
    [ "$STATUS" = 0 ] || fail "$s: exit status $STATUS"
    [ ! -e "$p/.githooks" ] || fail "$s: .githooks was created"
    [ -z "$(hooks_path "$p")" ] || fail "$s: core.hooksPath was set"
    [ "$(cat "$p/.git/hooks/pre-push")" = '#!/bin/sh' ] || fail "$s: the existing hook changed"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning"
    printf '%s' "$OUT" | grep -qF "templates/githooks/pre-push" || fail "$s: warning does not name the source"
  done
}

REQ_quality_hooks_4_5_ignores_the_sample_hooks() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    printf '#!/bin/sh\n' > "$p/.git/hooks/pre-push.sample"
    setup "$s" "$p"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not installed: $OUT"
    [ "$(hooks_path "$p")" = ".githooks" ] || fail "$s: core.hooksPath not set"
  done
}

REQ_quality_hooks_4_5_installs_without_a_hooks_directory() {
  local s p
  for s in $SCRIPTS; do
    p="$(new_project)"; git_repo "$p"
    rm -rf "$p/.git/hooks"
    setup "$s" "$p"
    cmp -s "$SOURCE" "$p/.githooks/pre-push" || fail "$s: hook not installed: $OUT"
    [ "$(hooks_path "$p")" = ".githooks" ] || fail "$s: core.hooksPath not set"
  done
}

REQ_quality_hooks_4_10_sees_the_shared_hooks_of_a_linked_worktree() {
  local s r w
  for s in $SCRIPTS; do
    r="$(new_project)"; git_repo "$r"
    printf '#!/bin/sh\n' > "$r/.git/hooks/pre-push"; chmod +x "$r/.git/hooks/pre-push"
    w="$r-wt"
    git -C "$r" worktree add -q "$w" -b "wt-$s"
    setup "$s" "$w"
    [ ! -e "$w/.githooks" ] || fail "$s: .githooks was created in the worktree"
    printf '%s' "$OUT" | grep -qF "warning: the pre-push hook" || fail "$s: no warning"
  done
}

for t in $(declare -F | awk '{print $3}' | grep '^REQ_quality_hooks_'); do run_case "$t"; done
finish
