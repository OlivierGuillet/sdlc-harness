#!/usr/bin/env bash
# Add the SDLC harness to a web project. Create the app with its own generator
# (Vite, Next.js, ...) first: most generators want an empty directory.
#
#   templates/web-setup.sh [project-dir]
#
# - merges templates/web.settings.json into <project>/.claude/settings.json
#   (existing file backed up as settings.json.bak-<timestamp>, which is added
#   to the project's .gitignore)
# - creates the .harness marker, docs/specs/ and docs/adr/
# - installs the harness CLAUDE.md (templates/install-claude-md.sh); an existing
#   one that differs is backed up as CLAUDE.md.bak-<timestamp>
#
# --no-cc-sdd is still accepted and does nothing (nothing to install).

set -euo pipefail

PROJECT="."
for arg in "$@"; do
  case "$arg" in
    --no-cc-sdd) echo "note: --no-cc-sdd is no longer needed (cc-sdd is not installed by the harness)" ;;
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
merge_settings "$PROJECT" "$HERE/web.settings.json"

# 2. Marker and docs folders
create_marker_and_docs "$PROJECT"

# 3. Project CLAUDE.md
"$HERE/install-claude-md.sh" "$PROJECT"

echo "done. Commit .harness, CLAUDE.md, .gitignore, .claude/settings.json, .claude/skills/ and docs/ with the project."
echo "Start Claude Code from $PROJECT so the project skills and hooks are loaded."
