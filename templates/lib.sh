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
# project's .claude/settings.json. The permission lists are added together, and
# the harness marketplace source is replaced as a whole by the template's. An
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
      | ($a * $b) | .permissions.allow = ($mine + (($b.permissions.allow // []) - $mine))
      | if $b.extraKnownMarketplaces.harness.source then
          .extraKnownMarketplaces.harness.source = $b.extraKnownMarketplaces.harness.source
        else . end' \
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

# install_pre_push <project-dir>: installs templates/githooks/pre-push as
# <project>/.githooks/pre-push and sets core.hooksPath to .githooks. It installs
# nothing, and warns, when the project does not own the repository, or when
# another hooks path or an active hook of the repository would be shadowed.
# Always returns 0.
install_pre_push() {
  local project="$1" source dest top current hooks_dir entry
  source="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/githooks/pre-push"
  dest="$project/.githooks/pre-push"

  top="$(git -C "$project" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "$top" ] && { [ -e "$project/.git" ] || [ -L "$project/.git" ]; }; then
    _pre_push_warning "$source" "git cannot read the repository in $project/.git"
    return 0
  fi
  if [ -n "$top" ]; then
    if [ "$(cd "$top" && pwd -P)" != "$(cd "$project" && pwd -P)" ]; then
      _pre_push_warning "$source" "$project is inside the repository $top, not at its top level"
      return 0
    fi
    if current="$(git -C "$project" config --get core.hooksPath)"; then
      if [ "$current" != ".githooks" ]; then
        _pre_push_warning "$source" "core.hooksPath is already set to '$current'"
        return 0
      fi
    else
      hooks_dir="$(git -C "$project" rev-parse --git-path hooks 2>/dev/null || true)"
      case "$hooks_dir" in
        '' | /*) ;;
        *) hooks_dir="$project/$hooks_dir" ;;
      esac
      if [ -n "$hooks_dir" ] && [ -d "$hooks_dir" ]; then
        for entry in "$hooks_dir"/*; do
          if [ -f "$entry" ]; then
            case "$entry" in
              *.sample) ;;
              *)
                _pre_push_warning "$source" "the repository already has the hook $entry"
                return 0
                ;;
            esac
          fi
        done
      fi
    fi
    _pre_push_copy "$project" "$source" "$dest"
    git -C "$project" config core.hooksPath .githooks
    return 0
  fi

  _pre_push_copy "$project" "$source" "$dest"
  echo "next: git init, then git config core.hooksPath .githooks"
  return 0
}

_pre_push_warning() { # _pre_push_warning <source> <reason>
  echo "warning: the pre-push hook was not installed: $2. Copy $1 next to your hooks and call it from your pre-push hook." >&2
}

_pre_push_copy() { # _pre_push_copy <project-dir> <source> <dest>
  local project="$1" source="$2" dest="$3" backup
  mkdir -p "$project/.githooks"
  if [ -f "$dest" ] && [ ! -L "$dest" ] && cmp -s "$source" "$dest"; then
    echo "up to date: .githooks/pre-push"
  else
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      backup="$(backup_path "$dest")"
      # A working link keeps its content readable; a dangling one is kept as a link.
      if [ -e "$dest" ]; then cp -p "$dest" "$backup"; else cp -P "$dest" "$backup"; fi
      rm -f "$dest"
      git_ignore "$project" '.githooks/pre-push.bak-*'
      echo "backed up: .githooks/pre-push ($(basename "$backup"))"
    fi
    cp "$source" "$dest"
    echo "installed: .githooks/pre-push"
  fi
  chmod +x "$dest"
}
