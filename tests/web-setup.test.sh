#!/usr/bin/env bash
# Tests for templates/web-setup.sh (npx is stubbed out).
. "$(dirname "$0")/lib.sh"

SETUP="$REPO/templates/web-setup.sh"

run_setup() { # run_setup <project dir>
  "$SETUP" "$1" </dev/null >/dev/null 2>&1
}

stub_npx() { # stub_npx: prints a bin dir whose npx logs its arguments
  local stub; stub="$(mktemp -d "$TMP_ROOT/stub.XXXXXX")"
  printf '#!/bin/sh\necho "$@" > "%s"\n' "$stub/npx-args" > "$stub/npx"
  chmod +x "$stub/npx"
  printf '%s' "$stub"
}

sets_up_an_empty_project() {
  local p; p="$(new_project)"
  run_setup "$p" || fail "setup exited $?"
  [ -f "$p/.harness" ] || fail ".harness was not created"
  [ -d "$p/docs/specs" ] && [ -d "$p/docs/adr" ] || fail "docs folders were not created"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "CLAUDE.md is not the harness one"
  jq -e '.enabledPlugins["harness-sdlc@harness"] and .enabledPlugins["superpowers@claude-plugins-official"]' \
    "$p/.claude/settings.json" >/dev/null || fail "plugins are not enabled"
  jq -e '.permissions.allow | index("Bash(npm test:*)") and index("Bash(npm run build:*)")' \
    "$p/.claude/settings.json" >/dev/null || fail "npm permissions are missing"
}

merges_existing_settings() {
  local p; p="$(new_project)"
  mkdir -p "$p/.claude"
  echo '{"env":{"A":"1"},"permissions":{"allow":["Bash(make:*)"],"deny":["Read(.env)"]}}' > "$p/.claude/settings.json"
  cp "$p/.claude/settings.json" "$p/original.json"
  run_setup "$p" || fail "setup exited $?"
  jq -e '.env.A == "1" and .permissions.deny == ["Read(.env)"]
    and (.permissions.allow | index("Bash(make:*)") != null and index("Bash(npm test:*)") != null)' \
    "$p/.claude/settings.json" >/dev/null || fail "existing settings were lost"
  cmp -s "$p/original.json" "$p"/.claude/settings.json.bak-* || fail "no faithful backup"
  grep -qxF '.claude/settings.json.bak-*' "$p/.gitignore" || fail "the backup is not git-ignored"
}

second_run_changes_nothing() {
  local p; p="$(new_project)"
  run_setup "$p" || fail "setup exited $?"
  cp "$p/.claude/settings.json" "$p/first.json"
  run_setup "$p" || fail "second setup exited $?"
  cmp -s "$p/first.json" "$p/.claude/settings.json" || fail "settings changed"
  ! ls "$p"/.claude/settings.json.* "$p"/CLAUDE.md.bak-* >/dev/null 2>&1 || fail "useless backup or temporary file"
}

leaves_invalid_settings_untouched() {
  local p; p="$(new_project)"
  mkdir -p "$p/.claude"
  echo '{ not json' > "$p/.claude/settings.json"
  ! run_setup "$p" || fail "setup accepted invalid JSON"
  [ "$(cat "$p/.claude/settings.json")" = '{ not json' ] || fail "settings were modified"
  ! ls "$p"/.claude/settings.json.* >/dev/null 2>&1 || fail "left a backup or temporary file"
}

rejects_an_unknown_option() {
  local flag order p out status
  for flag in --no-cc-sdd --typo; do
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

help_prints_the_header_only() {
  local out last
  out="$("$SETUP" --help)" || fail "--help exited $?"
  last="$(printf '%s\n' "$out" | tail -n 1)"
  ! printf '%s\n' "$out" | grep -q '^set -' || fail "--help prints code"
  [ "$last" = "$(awk 'NR>1 && /^#/ {l=$0} NR>1 && !/^#/ {exit} END {print l}' "$SETUP")" ] || fail "last line is not the last header comment line: $last"
}

never_runs_npx() {
  local p stub; stub="$(stub_npx)"; p="$(new_project)"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  [ ! -e "$stub/npx-args" ] || fail "npx was run"
}

backs_up_a_foreign_claude_md() {
  local p; p="$(new_project)"
  echo "# mine" > "$p/CLAUDE.md"
  run_setup "$p" || fail "setup exited $?"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "foreign CLAUDE.md was left in place"
  grep -qx "# mine" "$p"/CLAUDE.md.bak-* || fail "foreign CLAUDE.md was not backed up"
}

rejects_settings_that_are_not_one_json_object() {
  local p content
  for content in '{"a":1} {"b":2}' '[]'; do
    p="$(new_project)"; mkdir -p "$p/.claude"
    echo "$content" > "$p/.claude/settings.json"
    ! run_setup "$p" || fail "accepted: $content"
    [ "$(cat "$p/.claude/settings.json")" = "$content" ] || fail "settings were modified"
  done
  p="$(new_project)"; mkdir -p "$p/.claude/settings.json"
  ! run_setup "$p" || fail "accepted a directory"
}

run_case sets_up_an_empty_project
run_case rejects_settings_that_are_not_one_json_object
run_case merges_existing_settings
run_case second_run_changes_nothing
run_case leaves_invalid_settings_untouched
run_case rejects_an_unknown_option
run_case never_runs_npx
run_case help_prints_the_header_only
run_case backs_up_a_foreign_claude_md
finish
