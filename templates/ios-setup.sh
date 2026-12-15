#!/usr/bin/env bash
# Add the SDLC harness to an iOS project.
#
#   templates/ios-setup.sh [project-dir] [--replace-skills] [--no-cc-sdd]
#
# - merges templates/ios.settings.json into <project>/.claude/settings.json
#   (existing file backed up as settings.json.bak-<timestamp>, which is added
#   to the project's .gitignore)
# - creates the .harness marker, docs/specs/ and docs/adr/
# - exports Xcode's agent skills into <project>/.claude/skills
#   (xcrun agent skills export)
# - offers to install cc-sdd skills (npx cc-sdd@latest --claude-skills --kiro-dir docs)
# - installs the harness CLAUDE.md (templates/install-claude-md.sh), replacing
#   the one cc-sdd writes (backed up as CLAUDE.md.bak-<timestamp>)

set -euo pipefail

PROJECT="."
REPLACE=""
CC_SDD=1
for arg in "$@"; do
  case "$arg" in
    --replace-skills) REPLACE="--replace-existing" ;;
    --no-cc-sdd) CC_SDD=0 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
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

# 3. Xcode agent skills
if xcrun --find agent >/dev/null 2>&1 || xcrun agent --help >/dev/null 2>&1; then
  mkdir -p "$PROJECT/.claude/skills"
  # shellcheck disable=SC2086
  xcrun agent skills export --output-dir "$PROJECT/.claude/skills" $REPLACE
  echo "exported Xcode skills into .claude/skills"
else
  echo "warning: 'xcrun agent' not available (requires Xcode 27); skipped skills export" >&2
fi

# 4. cc-sdd
cc_sdd_failed=0
if [ "$CC_SDD" -eq 1 ]; then
  offer_cc_sdd "$PROJECT" || cc_sdd_failed=1
fi

# 5. Project CLAUDE.md (after cc-sdd, which writes its own)
"$HERE/install-claude-md.sh" "$PROJECT"

if [ "$cc_sdd_failed" -eq 1 ]; then
  explain_cc_sdd_failure "$HERE"
  exit 1
fi

echo "done. Commit .harness, CLAUDE.md, .gitignore, .claude/settings.json, .claude/skills/ and docs/ with the project."
echo "Start Claude Code from $PROJECT so the project skills and hooks are loaded."
