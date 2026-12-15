#!/usr/bin/env bash
# Add the SDLC harness to a web project. Create the app with its own generator
# (Vite, Next.js, ...) first: most generators want an empty directory.
#
#   templates/web-setup.sh [project-dir] [--no-cc-sdd]
#
# - merges templates/web.settings.json into <project>/.claude/settings.json
#   (existing file backed up as settings.json.bak-<timestamp>, which is added
#   to the project's .gitignore)
# - creates the .harness marker, docs/specs/ and docs/adr/
# - offers to install cc-sdd skills (npx cc-sdd@latest --claude-skills --kiro-dir docs)
# - installs the harness CLAUDE.md (templates/install-claude-md.sh), replacing
#   the one cc-sdd writes (backed up as CLAUDE.md.bak-<timestamp>)

set -euo pipefail

PROJECT="."
CC_SDD=1
for arg in "$@"; do
  case "$arg" in
    --no-cc-sdd) CC_SDD=0 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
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

# 3. cc-sdd
cc_sdd_failed=0
if [ "$CC_SDD" -eq 1 ]; then
  offer_cc_sdd "$PROJECT" || cc_sdd_failed=1
fi

# 4. Project CLAUDE.md (after cc-sdd, which writes its own)
"$HERE/install-claude-md.sh" "$PROJECT"

if [ "$cc_sdd_failed" -eq 1 ]; then
  explain_cc_sdd_failure "$HERE"
  exit 1
fi

echo "done. Commit .harness, CLAUDE.md, .gitignore, .claude/settings.json, .claude/skills/ and docs/ with the project."
echo "Start Claude Code from $PROJECT so the project skills and hooks are loaded."
