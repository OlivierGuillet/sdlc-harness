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
