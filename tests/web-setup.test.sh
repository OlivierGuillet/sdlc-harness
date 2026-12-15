#!/usr/bin/env bash
# Tests for templates/web-setup.sh (npx is stubbed out or cc-sdd is skipped).
. "$(dirname "$0")/lib.sh"

SETUP="$REPO/templates/web-setup.sh"

setup_without_cc_sdd() { # setup_without_cc_sdd <project dir>
  "$SETUP" "$1" --no-cc-sdd </dev/null >/dev/null 2>&1
}

stub_npx() { # stub_npx <exit code>: prints a bin dir whose npx logs its arguments
  local stub; stub="$(mktemp -d "$TMP_ROOT/stub.XXXXXX")"
  printf '#!/bin/sh\necho "$@" > npx-args\necho "# cc-sdd workflow" > CLAUDE.md\nexit %s\n' "$1" > "$stub/npx"
  chmod +x "$stub/npx"
  printf '%s' "$stub"
}

sets_up_an_empty_project() {
  local p; p="$(new_project)"
  setup_without_cc_sdd "$p" || fail "setup exited $?"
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
  setup_without_cc_sdd "$p" || fail "setup exited $?"
  jq -e '.env.A == "1" and .permissions.deny == ["Read(.env)"]
    and (.permissions.allow | index("Bash(make:*)") != null and index("Bash(npm test:*)") != null)' \
    "$p/.claude/settings.json" >/dev/null || fail "existing settings were lost"
  cmp -s "$p/original.json" "$p"/.claude/settings.json.bak-* || fail "no faithful backup"
  grep -qxF '.claude/settings.json.bak-*' "$p/.gitignore" || fail "the backup is not git-ignored"
}

second_run_changes_nothing() {
  local p; p="$(new_project)"
  setup_without_cc_sdd "$p" || fail "setup exited $?"
  cp "$p/.claude/settings.json" "$p/first.json"
  setup_without_cc_sdd "$p" || fail "second setup exited $?"
  cmp -s "$p/first.json" "$p/.claude/settings.json" || fail "settings changed"
  ! ls "$p"/.claude/settings.json.* "$p"/CLAUDE.md.bak-* >/dev/null 2>&1 || fail "useless backup or temporary file"
}

leaves_invalid_settings_untouched() {
  local p; p="$(new_project)"
  mkdir -p "$p/.claude"
  echo '{ not json' > "$p/.claude/settings.json"
  ! setup_without_cc_sdd "$p" || fail "setup accepted invalid JSON"
  [ "$(cat "$p/.claude/settings.json")" = '{ not json' ] || fail "settings were modified"
  ! ls "$p"/.claude/settings.json.* >/dev/null 2>&1 || fail "left a backup or temporary file"
}

installs_cc_sdd_then_the_harness_claude_md() {
  local p stub; p="$(new_project)"; stub="$(stub_npx 0)"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  [ "$(cat "$p/npx-args")" = "--yes cc-sdd@latest --claude-skills --kiro-dir docs" ] || fail "wrong npx arguments: $(cat "$p/npx-args")"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "cc-sdd's CLAUDE.md was left in place"
}

reports_a_cc_sdd_failure() {
  local p stub out status=0; p="$(new_project)"; stub="$(stub_npx 1)"
  out="$(echo y | PATH="$stub:$PATH" "$SETUP" "$p" 2>&1)" || status=$?
  [ "$status" != "0" ] || fail "setup hid the cc-sdd failure"
  printf '%s' "$out" | grep -qF 'cc-sdd was not installed' || fail "no explanation: $out"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "the rest of the setup did not run"
}

rejects_an_unknown_option() {
  local p; p="$(new_project)"
  ! "$SETUP" "$p" --nope </dev/null >/dev/null 2>&1 || fail "unknown option accepted"
  [ ! -e "$p/.harness" ] || fail "setup ran anyway"
}

keeps_a_hand_written_claude_md_when_cc_sdd_overwrites_it() {
  local p stub; p="$(new_project)"; stub="$(stub_npx 0)"
  echo "# my own rules" > "$p/CLAUDE.md"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  grep -qx "# my own rules" "$p"/CLAUDE.md.bak-* || fail "the hand-written CLAUDE.md was lost"
  grep -qxF 'CLAUDE.md.bak-*' "$p/.gitignore" || fail "the backup is not git-ignored"
}

does_not_run_npx_unless_asked() {
  local p stub; stub="$(stub_npx 0)"
  p="$(new_project)"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" --no-cc-sdd >/dev/null 2>&1 || fail "setup exited $?"
  [ ! -e "$p/npx-args" ] || fail "--no-cc-sdd was ignored"
  p="$(new_project)"
  echo | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  [ ! -e "$p/npx-args" ] || fail "an empty answer was taken as yes"
  p="$(new_project)"; mkdir -p "$p/.claude/skills/kiro-spec-init"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  [ ! -e "$p/npx-args" ] || fail "cc-sdd was reinstalled"
}

rejects_settings_that_are_not_one_json_object() {
  local p content
  for content in '{"a":1} {"b":2}' '[]'; do
    p="$(new_project)"; mkdir -p "$p/.claude"
    echo "$content" > "$p/.claude/settings.json"
    ! setup_without_cc_sdd "$p" || fail "accepted: $content"
    [ "$(cat "$p/.claude/settings.json")" = "$content" ] || fail "settings were modified"
  done
  p="$(new_project)"; mkdir -p "$p/.claude/settings.json"
  ! setup_without_cc_sdd "$p" || fail "accepted a directory"
}

run_case sets_up_an_empty_project
run_case keeps_a_hand_written_claude_md_when_cc_sdd_overwrites_it
run_case does_not_run_npx_unless_asked
run_case rejects_settings_that_are_not_one_json_object
run_case merges_existing_settings
run_case second_run_changes_nothing
run_case leaves_invalid_settings_untouched
run_case installs_cc_sdd_then_the_harness_claude_md
run_case reports_a_cc_sdd_failure
run_case rejects_an_unknown_option
finish
