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
  # The export starts Xcode when it is closed, then waits only 5 seconds for a
  # connection. The first start can take a minute, so the command fails while
  # Xcode is still starting: try again, Xcode is open by then. Running it again
  # over skills already exported is harmless.
  exported=""
  for try in 1 2 3 4 5 6; do
    # shellcheck disable=SC2086
    if xcrun agent skills export --output-dir "$PROJECT/.claude/skills" $REPLACE; then
      exported=1
      break
    fi
    if [ "$try" -lt 6 ]; then
      echo "Xcode is not ready, trying the skills export again in 10 seconds ($try/6)" >&2
      sleep 10
    fi
  done
  if [ -n "$exported" ]; then
    echo "exported Xcode skills into .claude/skills"
  else
    echo "warning: Xcode skills were not exported; open Xcode, then run: $HERE/ios-setup.sh \"$PROJECT\"" >&2
  fi
else
  echo "warning: 'xcrun agent' not available (requires Xcode 27); skipped skills export" >&2
fi

# 4. Project CLAUDE.md
"$HERE/install-claude-md.sh" "$PROJECT"

echo "done. Commit .harness, CLAUDE.md, .gitignore, .githooks/, .claude/settings.json, .claude/skills/ and docs/ with the project."
echo "Start Claude Code from $PROJECT so the project skills and hooks are loaded."
