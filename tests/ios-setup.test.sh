#!/usr/bin/env bash
# Tests for templates/ios-setup.sh (Xcode and npx are stubbed out).
. "$(dirname "$0")/lib.sh"

SETUP="$REPO/templates/ios-setup.sh"

installs_harness_claude_md() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin"
  mkdir -p "$stub"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "setup exited $?"
  [ -f "$p/CLAUDE.md" ] || fail "CLAUDE.md was not created"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "first line is not the marker"
}

never_runs_npx() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin-npx"
  mkdir -p "$stub"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  printf '#!/bin/sh\necho "$@" > "%s"\n' "$stub/npx-args" > "$stub/npx"
  chmod +x "$stub/xcrun" "$stub/npx"
  echo y | PATH="$stub:$PATH" "$SETUP" "$p" >/dev/null 2>&1 || fail "setup exited $?"
  [ ! -e "$stub/npx-args" ] || fail "npx was run"
}

accepts_legacy_no_cc_sdd_flag() {
  local p out; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin"
  mkdir -p "$stub"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  out="$(PATH="$stub:$PATH" "$SETUP" "$p" --no-cc-sdd </dev/null 2>&1)" || fail "setup exited $?"
  printf '%s' "$out" | grep -qF -- '--no-cc-sdd is no longer needed' || fail "no note: $out"
}

backs_up_a_foreign_claude_md() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin"
  mkdir -p "$stub"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  echo "# mine" > "$p/CLAUDE.md"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "setup exited $?"
  [ "$(head -n 1 "$p/CLAUDE.md")" = "$MARKER" ] || fail "foreign CLAUDE.md was left in place"
  grep -qx "# mine" "$p"/CLAUDE.md.bak-* || fail "foreign CLAUDE.md was not backed up"
}

git_ignores_the_settings_backup() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin"
  mkdir -p "$stub" "$p/.claude"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  echo '{}' > "$p/.claude/settings.json"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "setup exited $?"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "second setup exited $?"
  [ "$(grep -cxF '.claude/settings.json.bak-*' "$p/.gitignore")" = "1" ] || fail "expected the pattern exactly once in .gitignore"
}

keeps_every_settings_backup() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin-backup"
  mkdir -p "$stub" "$p/.claude"
  printf '#!/bin/sh\nexit 1\n' > "$stub/xcrun"
  printf '#!/bin/sh\necho 20260101-000000\n' > "$stub/date"
  chmod +x "$stub/xcrun" "$stub/date"
  echo '{"env":{"N":"1"}}' > "$p/.claude/settings.json"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "setup exited $?"
  echo '{"env":{"N":"2"}}' > "$p/.claude/settings.json"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "second setup exited $?"
  grep -q '"1"' "$p"/.claude/settings.json.bak-* || fail "the first backup was overwritten"
  grep -q '"2"' "$p"/.claude/settings.json.bak-* || fail "the second backup is missing"
}

installs_ios_permissions_and_xcode_skills() {
  local p; p="$(new_project)"
  local stub="$TMP_ROOT/stub-bin-xcode"
  mkdir -p "$stub"
  printf '#!/bin/sh\necho "$@" >> "%s/xcrun-args"\n' "$stub" > "$stub/xcrun"
  chmod +x "$stub/xcrun"
  PATH="$stub:$PATH" "$SETUP" "$p" </dev/null >/dev/null 2>&1 || fail "setup exited $?"
  jq -e '.permissions.allow | index("Bash(xcodebuild test:*)")' "$p/.claude/settings.json" >/dev/null || fail "iOS permissions are missing"
  grep -qF "agent skills export --output-dir $(cd "$p" && pwd -P)/.claude/skills" "$stub/xcrun-args" || fail "Xcode skills were not exported"
}

run_case installs_harness_claude_md
run_case installs_ios_permissions_and_xcode_skills
run_case keeps_every_settings_backup
run_case never_runs_npx
run_case accepts_legacy_no_cc_sdd_flag
run_case backs_up_a_foreign_claude_md
run_case git_ignores_the_settings_backup
finish
