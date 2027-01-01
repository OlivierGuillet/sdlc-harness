#!/usr/bin/env bash
# Add the SDLC harness to an iOS project.
#
#   templates/ios-setup.sh [project-dir] [--replace-skills]
#
# - merges templates/ios.settings.json into <project>/.claude/settings.json
#   (existing file backed up as settings.json.bak-<timestamp>, which is added
#   to the project's .gitignore)
# - creates the .harness marker, docs/specs/ and docs/adr/
# - exports Xcode's agent skills into <project>/.claude/skills
#   (xcrun agent skills export)
# - installs the harness CLAUDE.md (templates/install-claude-md.sh); an existing
#   one that differs is backed up as CLAUDE.md.bak-<timestamp>
# - installs the pre-push hook as .githooks/pre-push (templates/githooks/pre-push)

set -euo pipefail

PROJECT="."
REPLACE=""
for arg in "$@"; do
  case "$arg" in
    --replace-skills) REPLACE="--replace-existing" ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    -*) echo "error: unknown option: $arg" >&2; exit 1 ;;
    *) PROJECT="$arg" ;;
  esac
done

command -v jq >/dev/null 2>&1 || { echo "error: jq is required" >&2; exit 1; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT="$(cd "$PROJECT" && pwd -P)"
. "$HERE/lib.sh"
echo "project: $PROJECT"

# 1. Project settings
merge_settings "$PROJECT" "$HERE/ios.settings.json"

# 2. Marker and docs folders
create_marker_and_docs "$PROJECT"
install_pre_push "$PROJECT"

# 3. Xcode agent skills
if xcrun --find agent >/dev/null 2>&1 || xcrun agent --help >/dev/null 2>&1; then
  mkdir -p "$PROJECT/.claude/skills"
  # The command starts Xcode when it is closed, and fails when Xcode does not
  # answer, for instance on GitHub's macOS image. The skills are not worth
  # stopping the setup halfway: warn, and go on.
  # shellcheck disable=SC2086
  if xcrun agent skills export --output-dir "$PROJECT/.claude/skills" $REPLACE; then
    echo "exported Xcode skills into .claude/skills"
  else
    command_line="$(LC_ALL=C; printf '%q' "$HERE/ios-setup.sh") $(LC_ALL=C; printf '%q' "$PROJECT")"
    [ -n "$REPLACE" ] && command_line="$command_line --replace-skills"
    echo "warning: the skills of Xcode were not exported; the error is above. If Xcode did not answer, open it and answer what it asks. Then run: $command_line" >&2
  fi
else
  echo "warning: 'xcrun agent' not available (requires Xcode 27); skipped skills export" >&2
fi

# 4. Project CLAUDE.md
"$HERE/install-claude-md.sh" "$PROJECT"

echo "done. Commit .harness, CLAUDE.md, .gitignore, .githooks/, .claude/settings.json, .claude/skills/ and docs/ with the project."
echo "Start Claude Code from $PROJECT so the project skills and hooks are loaded."
