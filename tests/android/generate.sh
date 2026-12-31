#!/usr/bin/env bash
# Generates a project from the template of the working tree, adds the harness to it as new-project.sh does,
# and commits it:
#
#   tests/android/generate.sh <combination> <directory> [min_sdk]
#
# A combination is "base", without any feature, or features joined by "-" in the order
# navigation-hilt-room. The directory must be empty or not exist yet. Nothing is built.
. "$(dirname "$0")/../lib.sh"

combination="${1:-}"; directory="${2:-}"; min_sdk="${3:-}"
case "$combination" in
  base | navigation | hilt | room | navigation-hilt | navigation-room | hilt-room | navigation-hilt-room) ;;
  *) directory="" ;;
esac
if [ -z "$directory" ]; then
  echo "Usage: tests/android/generate.sh <base, or features in the order navigation-hilt-room> <directory> [min_sdk]" >&2
  exit 2
fi
if [ -n "$(ls -A "$directory" 2>/dev/null)" ]; then echo "generate.sh: $directory is not empty" >&2; exit 1; fi
command -v copier >/dev/null 2>&1 || { echo "generate.sh: copier is not installed" >&2; exit 1; }

isolate_git
answers=(platform=android)
for feature in navigation hilt room; do
  case "-$combination-" in
    *"-$feature-"*) answers+=("$feature=true") ;;
    *) answers+=("$feature=false") ;;
  esac
done
[ -z "$min_sdk" ] || answers+=("min_sdk=$min_sdk")

render "$directory" "${answers[@]}" && git_repo "$directory" &&
  "$REPO/templates/android-setup.sh" "$directory" > /dev/null &&
  commit_all "$directory" "Generate the project"
