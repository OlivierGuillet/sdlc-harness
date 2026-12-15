#!/usr/bin/env bash
# Shared helpers for the setup scripts in templates/. Source it:
#   . "$HERE/lib.sh"

# git_ignore <project-dir> <pattern>: add the pattern to the project's
# .gitignore unless it is already there. Used for the backups the scripts leave.
git_ignore() {
  local file="$1/.gitignore" pattern="$2"
  if [ -f "$file" ] && grep -qxF -- "$pattern" "$file"; then
    return 0
  fi
  # Start on a new line when the file does not end with one.
  if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then
    printf '\n' >> "$file"
  fi
  printf '%s\n' "$pattern" >> "$file"
  echo "ignored: $pattern (.gitignore)"
}

# backup_path <file>: prints a free "<file>.bak-<timestamp>" path, so that two
# runs within the same second never overwrite each other's backup.
backup_path() {
  local base n=1 candidate
  base="$1.bak-$(date +%Y%m%d-%H%M%S)"
  candidate="$base"
  while [ -e "$candidate" ] || [ -L "$candidate" ]; do
    n=$((n + 1))
    candidate="$base-$n"
  done
  printf '%s' "$candidate"
}

# merge_settings <project-dir> <template>: deep-merges the template over the
# project's .claude/settings.json. The permission lists are added together. An
# existing file is backed up before it changes, and left alone when it is
# invalid JSON (error) or already holds everything.
merge_settings() {
  local project="$1" template="$2" settings="$1/.claude/settings.json" merged backup
  mkdir -p "$project/.claude"
  if [ -e "$settings" ] && [ ! -f "$settings" ]; then
    echo "error: $settings is not a regular file" >&2
    return 1
  fi
  if [ ! -f "$settings" ]; then
    cp "$template" "$settings"
    echo "created: .claude/settings.json"
    return 0
  fi
  if ! jq -es 'length == 1 and (.[0] | type == "object")' "$settings" >/dev/null 2>&1; then
    echo "error: $settings does not hold one JSON object; it was left untouched" >&2
    return 1
  fi
  if ! merged="$(jq -s '.[0] as $a | .[1] as $b | ($a.permissions.allow // []) as $mine
      | ($a * $b) | .permissions.allow = ($mine + (($b.permissions.allow // []) - $mine))' \
      "$settings" "$template")"; then
    echo "error: cannot merge into $settings; it was left untouched" >&2
    return 1
  fi
  if [ "$(printf '%s' "$merged" | jq -S .)" = "$(jq -S . "$settings")" ]; then
    echo "up to date: .claude/settings.json"
    return 0
  fi
  backup="$(backup_path "$settings")"
  cp "$settings" "$backup"
  printf '%s\n' "$merged" > "$settings"
  echo "merged : .claude/settings.json (backup: $(basename "$backup"))"
  git_ignore "$project" '.claude/settings.json.bak-*'
}

# create_marker_and_docs <project-dir>
create_marker_and_docs() {
  touch "$1/.harness"
  mkdir -p "$1/docs/specs" "$1/docs/adr"
  echo "created: .harness, docs/specs/, docs/adr/"
}

# offer_cc_sdd <project-dir>: asks before installing the cc-sdd skills, unless
# they are already there. cc-sdd writes its own CLAUDE.md, so an existing one is
# backed up first. Returns 1 when the install fails.
offer_cc_sdd() {
  local project="$1" answer backup="" failed=0
  [ ! -d "$project/.claude/skills/kiro-spec-init" ] || return 0
  printf 'Install cc-sdd skills now (npx cc-sdd@latest --claude-skills --kiro-dir docs)? [y/N] '
  read -r answer || answer=""
  case "$answer" in
    y|Y|yes)
      if [ -f "$project/CLAUDE.md" ] \
        && ! cmp -s "$(dirname "${BASH_SOURCE[0]}")/project.CLAUDE.md" "$project/CLAUDE.md"; then
        backup="$(backup_path "$project/CLAUDE.md")"
        cp "$project/CLAUDE.md" "$backup" || return 1
      fi
      (cd "$project" && npx --yes cc-sdd@latest --claude-skills --kiro-dir docs) || failed=1
      if [ -n "$backup" ]; then
        if cmp -s "$backup" "$project/CLAUDE.md"; then
          rm "$backup" # untouched: install-claude-md.sh makes the backup
        else
          echo "backup : $(basename "$backup")"
          git_ignore "$project" 'CLAUDE.md.bak-*'
        fi
      fi
      if [ "$failed" -eq 1 ]; then
        echo "warning: cc-sdd install failed; continuing with the rest of the setup" >&2
        return 1
      fi
      ;;
    *) echo "skipped: run 'npx cc-sdd@latest --claude-skills --kiro-dir docs' in the project later" ;;
  esac
}

# explain_cc_sdd_failure <templates-dir>: how to finish after offer_cc_sdd failed.
explain_cc_sdd_failure() {
  echo "error: cc-sdd was not installed. Fix the cause, then run in the project:" >&2
  echo "  npx cc-sdd@latest --claude-skills --kiro-dir docs && \"$1/install-claude-md.sh\" ." >&2
}
