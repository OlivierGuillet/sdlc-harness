#!/usr/bin/env bash
# Tests for templates/android-setup.sh.
. "$(dirname "$0")/lib.sh"

SETUP="$REPO/templates/android-setup.sh"

run_setup() { # run_setup <project dir>
  "$SETUP" "$1" </dev/null >/dev/null 2>&1
}

REQ_quality_hooks_1_1_merges_the_android_settings() {
  local p; p="$(new_project)"
  mkdir -p "$p/.claude"
  echo '{"env":{"A":"1"},"permissions":{"allow":["Bash(make:*)"],"deny":["Read(.env)"]}}' > "$p/.claude/settings.json"
  run_setup "$p" || fail "setup exited $?"
  jq -e '.env.A == "1" and .permissions.deny == ["Read(.env)"]
    and (.permissions.allow | index("Bash(make:*)") != null and index("Bash(./gradlew test:*)") != null)
    and .enabledPlugins["android-skills@android-skills"] and .enabledPlugins["android-cli@android-cli-plugin"]
    and .enabledPlugins["harness-sdlc@harness"]' "$p/.claude/settings.json" >/dev/null || fail "merge lost or missed keys"
}

REQ_quality_hooks_1_2_creates_the_marker_the_docs_and_claude_md() {
  local p; p="$(new_project)"
  run_setup "$p" || fail "setup exited $?"
  [ -f "$p/.harness" ] || fail ".harness was not created"
  [ -d "$p/docs/specs" ] && [ -d "$p/docs/adr" ] || fail "docs folders were not created"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "CLAUDE.md is not the harness one"
}

REQ_quality_hooks_1_3_backs_up_changed_settings() {
  local p; p="$(new_project)"
  mkdir -p "$p/.claude"
  echo '{"env":{"A":"1"}}' > "$p/.claude/settings.json"
  cp "$p/.claude/settings.json" "$p/original.json"
  run_setup "$p" || fail "setup exited $?"
  cmp -s "$p/original.json" "$p"/.claude/settings.json.bak-* || fail "no faithful backup"
  grep -qxF '.claude/settings.json.bak-*' "$p/.gitignore" || fail "the backup is not git-ignored"
}

REQ_quality_hooks_1_4_rejects_an_unknown_option() {
  local flag order p out status
  for flag in --typo --no-cc-sdd; do
    for order in after before; do
      p="$(new_project)"
      status=0
      if [ "$order" = after ]; then set -- "$p" "$flag"; else set -- "$flag" "$p"; fi
      out="$("$SETUP" "$@" </dev/null 2>&1)" || status=$?
      [ "$status" = "1" ] || fail "$flag $order the directory: exit status $status, expected 1"
      printf '%s' "$out" | grep -qF "error: unknown option: $flag" || fail "$flag $order the directory: no error message: $out"
      [ -z "$(ls -A "$p")" ] || fail "$flag $order the directory: the project directory is not empty"
    done
  done
}

REQ_quality_hooks_1_5_second_run_changes_nothing() {
  local p; p="$(new_project)"
  run_setup "$p" || fail "setup exited $?"
  cp "$p/.claude/settings.json" "$p/first.json"
  cp "$p/CLAUDE.md" "$p/first.md"
  run_setup "$p" || fail "second setup exited $?"
  cmp -s "$p/first.json" "$p/.claude/settings.json" || fail "settings changed"
  cmp -s "$p/first.md" "$p/CLAUDE.md" || fail "CLAUDE.md changed"
  [ -z "$(find "$p" -name '*.bak-*')" ] || fail "useless backup file"
}

REQ_quality_hooks_1_1_help_prints_the_header_only() {
  local out last flag
  for flag in --help -h; do
    out="$("$SETUP" "$flag")" || fail "$flag exited $?"
    last="$(printf '%s\n' "$out" | tail -n 1)"
    ! printf '%s\n' "$out" | grep -q '^set -' || fail "$flag prints code"
    [ "$last" = "$(awk 'NR>1 && /^#/ {l=$0} NR>1 && !/^#/ {exit} END {print l}' "$SETUP")" ] || fail "last line is not the last header comment line: $last"
  done
}

run_case REQ_quality_hooks_1_1_merges_the_android_settings
run_case REQ_quality_hooks_1_2_creates_the_marker_the_docs_and_claude_md
run_case REQ_quality_hooks_1_3_backs_up_changed_settings
run_case REQ_quality_hooks_1_4_rejects_an_unknown_option
run_case REQ_quality_hooks_1_5_second_run_changes_nothing
run_case REQ_quality_hooks_1_1_help_prints_the_header_only
finish
