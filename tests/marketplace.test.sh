#!/usr/bin/env bash
# Tests for the GitHub marketplace source (dotfiles/ and templates/).
. "$(dirname "$0")/lib.sh"

GITHUB='{"source":"github","repo":"OlivierGuillet/sdlc-harness"}'

is_github() { jq -e --argjson g "$GITHUB" '.extraKnownMarketplaces.harness.source == $g' "$1" >/dev/null; }

# sandbox: sets H (a copy of the harness holding only dotfiles/) and C (a Claude
# config directory). install.sh relinks the Claude config, so it only ever runs
# from this copy, with HOME and CLAUDE_CONFIG_DIR inside TMP_ROOT.
sandbox() {
  H="$(mktemp -d "$TMP_ROOT/harness.XXXXXX")"
  cp -R "$REPO/dotfiles" "$H/dotfiles"
  rm -f "$H/dotfiles/settings.generated.json"
  C="$(mktemp -d "$TMP_ROOT/claude.XXXXXX")"
  mkdir -p "$TMP_ROOT/home"
  case "$C" in "$TMP_ROOT"/*) ;; *) fail "the Claude config directory is outside the sandbox: $C" ;; esac
}

run_install() {
  STATUS=0
  OUT="$(HOME="$TMP_ROOT/home" CLAUDE_CONFIG_DIR="$C" "$H/dotfiles/install.sh" 2>&1)" || STATUS=$?
}

REQ_quality_hooks_5_1_global_template_uses_the_github_source() {
  is_github "$REPO/dotfiles/settings.json" || fail "not the github source"
  ! grep -qE 'HARNESS_ROOT|/Users/|/home/' "$REPO/dotfiles/settings.json" || fail "holds a path"
}

REQ_quality_hooks_5_2_replaces_a_directory_source() {
  sandbox
  echo '{"model":"x","extraKnownMarketplaces":{"harness":{"source":{"source":"directory","path":"/old/clone"}},"other":{"source":{"source":"github","repo":"a/b"}}},"enabledPlugins":{"mine@other":true}}' > "$C/settings.json"
  run_install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  is_github "$C/settings.json" || fail "source: $(jq -c .extraKnownMarketplaces.harness "$C/settings.json")"
  jq -e '.model == "x" and .extraKnownMarketplaces.other.source.repo == "a/b"
    and .enabledPlugins["mine@other"] and .enabledPlugins["harness-sdlc@harness"]' "$C/settings.json" >/dev/null \
    || fail "personal keys were lost"
}

REQ_quality_hooks_5_2_keeps_the_other_keys_of_the_entry() {
  sandbox
  echo '{"extraKnownMarketplaces":{"harness":{"autoUpdate":true,"source":{"source":"directory","path":"/old/clone"}}}}' > "$C/settings.json"
  run_install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  is_github "$C/settings.json" || fail "source not replaced"
  jq -e '.extraKnownMarketplaces.harness.autoUpdate == true' "$C/settings.json" >/dev/null || fail "autoUpdate was lost"
  jq -e '.extraKnownMarketplaces.harness.source | has("path") | not' "$C/settings.json" >/dev/null || fail "the old path stayed"
}

REQ_quality_hooks_5_2_second_run_changes_nothing() {
  sandbox
  echo '{"extraKnownMarketplaces":{"harness":{"source":{"source":"directory","path":"/old/clone"}}}}' > "$C/settings.json"
  run_install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  cp "$H/dotfiles/settings.generated.json" "$TMP_ROOT/first.json"
  run_install; [ "$STATUS" = 0 ] || fail "second install exited $STATUS: $OUT"
  cmp -s "$TMP_ROOT/first.json" "$H/dotfiles/settings.generated.json" || fail "the second run changed the settings"
}

REQ_quality_hooks_5_2_replaces_a_directory_source_in_an_already_linked_file() {
  sandbox
  local g="$H/dotfiles/settings.generated.json"
  echo '{"model":"x","extraKnownMarketplaces":{"harness":{"source":{"source":"directory","path":"/old/clone"}}}}' > "$g"
  ln -s "$g" "$C/settings.json"
  run_install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  [ "$(readlink "$C/settings.json")" = "$(real "$H")/dotfiles/settings.generated.json" ] || fail "link: $(readlink "$C/settings.json")"
  is_github "$C/settings.json" || fail "source: $(jq -c .extraKnownMarketplaces.harness "$C/settings.json")"
  jq -e '.model == "x"' "$C/settings.json" >/dev/null || fail "personal keys were lost"
}

REQ_quality_hooks_5_3_project_templates_use_the_github_source() {
  local t; for t in ios android web; do is_github "$REPO/templates/$t.settings.json" || fail "$t"; done
}

REQ_quality_hooks_5_3_setup_replaces_a_directory_source_in_a_project() {
  local p; p="$(new_project)"; mkdir -p "$p/.claude"
  echo '{"extraKnownMarketplaces":{"harness":{"autoUpdate":true,"source":{"source":"directory","path":"/old"}}}}' > "$p/.claude/settings.json"
  "$REPO/templates/web-setup.sh" "$p" </dev/null >/dev/null 2>&1 || fail "web-setup exited $?"
  is_github "$p/.claude/settings.json" || fail "source: $(jq -c .extraKnownMarketplaces.harness "$p/.claude/settings.json")"
  jq -e '.extraKnownMarketplaces.harness.autoUpdate == true' "$p/.claude/settings.json" >/dev/null || fail "autoUpdate was lost"
}

REQ_quality_hooks_5_3_project_templates_allow_the_check_script() {
  local t; for t in ios android web; do
    jq -e '.permissions.allow | index("Bash(scripts/check.sh:*)") != null and index("Bash(./scripts/check.sh:*)") != null' \
      "$REPO/templates/$t.settings.json" >/dev/null || fail "$t"
  done
}

REQ_quality_hooks_5_4_prints_the_migration_commands() {
  sandbox; run_install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  local c; for c in 'claude plugin marketplace add OlivierGuillet/sdlc-harness' \
    'claude plugin update harness-sdlc@harness' 'claude plugin install harness-sdlc@harness' \
    'claude plugin install superpowers@claude-plugins-official'; do
    printf '%s' "$OUT" | grep -qF "$c" || fail "missing: $c"
  done
  # The first uninstalls the plugins, the second keeps reading the old folder.
  for c in 'marketplace remove' 'marketplace update'; do
    ! printf '%s' "$OUT" | grep -qF "$c" || fail "unexpected: $c"
  done
}

run_case REQ_quality_hooks_5_1_global_template_uses_the_github_source
run_case REQ_quality_hooks_5_2_replaces_a_directory_source
run_case REQ_quality_hooks_5_2_keeps_the_other_keys_of_the_entry
run_case REQ_quality_hooks_5_2_second_run_changes_nothing
run_case REQ_quality_hooks_5_2_replaces_a_directory_source_in_an_already_linked_file
run_case REQ_quality_hooks_5_3_project_templates_use_the_github_source
run_case REQ_quality_hooks_5_3_setup_replaces_a_directory_source_in_a_project
run_case REQ_quality_hooks_5_3_project_templates_allow_the_check_script
run_case REQ_quality_hooks_5_4_prints_the_migration_commands
finish
